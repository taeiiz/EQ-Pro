import AudioToolbox
import AVFoundation
import os

/// แกน DSP ของ Parametric EQ (ทำงานใน audio render thread)
///
/// หลักการ real-time safety
/// - ใน `render`: ไม่ allocate, ไม่เรียก Swift/ObjC runtime หนัก ๆ ใช้ pointer ที่จองไว้ล่วงหน้าทั้งหมด
/// - รับค่าจาก main thread ด้วย **try-lock** (`os_unfair_lock_trylock`) ซึ่งไม่เคยรอ:
///   ถ้า main thread กำลังเขียนอยู่ ก็ใช้ค่าเดิมต่อไปอีก 1 buffer แล้วลองใหม่รอบหน้า
/// - เปลี่ยนสัมประสิทธิ์แบบ ramp (linear interpolation ทุก 32 เฟรม) กัน zipper noise
///   (interpolate ใน (a1,a2) ของฟิลเตอร์เสถียรสองตัว ยังเสถียรเสมอ เพราะสามเหลี่ยมเสถียรภาพเป็น convex)
final class ParametricEQKernel {

    static let maxSections = BandConfig.maxBands * 4   // 16 แบนด์ × 48 dB/oct
    static let maxChannels = 8
    /// 2 ชุดสัมประสิทธิ์: bank 0 = ช่องซ้าย (และช่องอื่นนอกจาก 1), bank 1 = ช่องขวา
    static let banks = 2
    static var totalSections: Int { maxSections * banks }
    private static let chunk = 32
    private static let rampFrames = 1_024               // ~21 ms @48 kHz
    private static let coeffStride = 5                  // b0 b1 b2 a1 a2

    // MARK: ส่วนที่ใช้ร่วมกับ main thread (ป้องกันด้วย lock)
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let pending: UnsafeMutablePointer<Double>
    private let pendingDirty: UnsafeMutablePointer<Bool>
    private var sampleRate: Double = 48_000
    private var lastBands: [BandConfig] = []
    private var lastBypassed = false

    // MARK: ส่วนของ render thread เท่านั้น
    private let current: UnsafeMutablePointer<Double>
    private let target: UnsafeMutablePointer<Double>
    private let step: UnsafeMutablePointer<Double>
    private let state: UnsafeMutablePointer<Double>     // [channel][section][2]
    private let activeIndex: UnsafeMutablePointer<Int>
    private let wasActive: UnsafeMutablePointer<Bool>
    private var rampRemaining = 0

    // buffer ขาเข้า (จองตอน allocateRenderResources)
    private var inputBuffer: AVAudioPCMBuffer?
    private var inputABL: UnsafeMutablePointer<AudioBufferList>?
    private var maxFrames = 0

    init() {
        let coeffCount = Self.totalSections * Self.coeffStride
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        pending = .allocate(capacity: coeffCount)
        pendingDirty = .allocate(capacity: 1)
        pendingDirty.initialize(to: false)
        current = .allocate(capacity: coeffCount)
        target = .allocate(capacity: coeffCount)
        step = .allocate(capacity: coeffCount)
        let stateCount = Self.maxChannels * Self.totalSections * 2
        state = .allocate(capacity: stateCount)
        state.initialize(repeating: 0, count: stateCount)
        activeIndex = .allocate(capacity: Self.totalSections)
        activeIndex.initialize(repeating: 0, count: Self.totalSections)
        wasActive = .allocate(capacity: Self.totalSections)
        wasActive.initialize(repeating: false, count: Self.totalSections)

        for i in 0..<Self.totalSections {
            Self.writeIdentity(pending, section: i)
            Self.writeIdentity(current, section: i)
            Self.writeIdentity(target, section: i)
            for k in 0..<Self.coeffStride { step[i * Self.coeffStride + k] = 0 }
        }
    }

    deinit {
        lock.deallocate()
        pending.deallocate()
        pendingDirty.deallocate()
        current.deallocate()
        target.deallocate()
        step.deallocate()
        state.deallocate()
        activeIndex.deallocate()
        wasActive.deallocate()
    }

    // MARK: - เรียกจาก main / engine thread

    /// ตั้งค่าแบนด์ใหม่ (คำนวณสัมประสิทธิ์ตาม sample rate ปัจจุบัน แล้วส่งให้ render thread)
    func update(bands: [BandConfig], bypassed: Bool) {
        os_unfair_lock_lock(lock)
        lastBands = bands
        lastBypassed = bypassed
        let sr = sampleRate
        os_unfair_lock_unlock(lock)
        publish(bands: bands, bypassed: bypassed, sampleRate: sr)
    }

    /// จองทรัพยากร (จาก allocateRenderResources) และคำนวณสัมประสิทธิ์ใหม่ตาม sample rate
    func prepare(format: AVAudioFormat, maxFrames: Int) throws {
        guard Int(format.channelCount) <= Self.maxChannels else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(maxFrames, 1))) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FailedInitialization))
        }
        inputBuffer = buffer
        inputABL = buffer.mutableAudioBufferList
        self.maxFrames = maxFrames

        os_unfair_lock_lock(lock)
        sampleRate = format.sampleRate
        let bands = lastBands
        let bypassed = lastBypassed
        os_unfair_lock_unlock(lock)
        publish(bands: bands, bypassed: bypassed, sampleRate: format.sampleRate)
    }

    func release() {
        inputABL = nil
        inputBuffer = nil
        maxFrames = 0
    }

    private func publish(bands: [BandConfig], bypassed: Bool, sampleRate: Double) {
        let stride = Self.coeffStride
        var flat = [[Double]](repeating: [], count: Self.banks)
        var counts = [Int](repeating: 0, count: Self.banks)
        if !bypassed {
            for band in bands {
                let sections = BiquadMath.sections(for: band, sampleRate: sampleRate)
                for bank in 0..<Self.banks {
                    let applies = bank == 0 ? band.channel.affectsLeft() : band.channel.affectsRight()
                    guard applies else { continue }
                    for c in sections where counts[bank] < Self.maxSections {
                        flat[bank].append(contentsOf: [c.b0, c.b1, c.b2, c.a1, c.a2])
                        counts[bank] += 1
                    }
                }
            }
        }
        os_unfair_lock_lock(lock)
        for bank in 0..<Self.banks {
            for i in 0..<Self.maxSections {
                let g = bank * Self.maxSections + i
                if i < counts[bank] {
                    for k in 0..<stride { pending[g * stride + k] = flat[bank][i * stride + k] }
                } else {
                    Self.writeIdentity(pending, section: g)
                }
            }
        }
        pendingDirty.pointee = true
        os_unfair_lock_unlock(lock)
    }

    private static func writeIdentity(_ p: UnsafeMutablePointer<Double>, section i: Int) {
        let o = i * coeffStride
        p[o] = 1; p[o + 1] = 0; p[o + 2] = 0; p[o + 3] = 0; p[o + 4] = 0
    }

    // MARK: - Render (audio thread)

    func render(actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                timestamp: UnsafePointer<AudioTimeStamp>,
                frameCount: AUAudioFrameCount,
                outputData: UnsafeMutablePointer<AudioBufferList>,
                pullInput: AURenderPullInputBlock?) -> AUAudioUnitStatus {

        guard let pullInput, let inABL = inputABL else { return kAudioUnitErr_NoConnection }
        let frames = Int(frameCount)
        guard frames <= maxFrames else { return kAudioUnitErr_TooManyFramesToProcess }

        // 1) ดึงเสียงเข้า
        let inList = UnsafeMutableAudioBufferListPointer(inABL)
        let byteSize = UInt32(frames * MemoryLayout<Float>.size)
        for i in 0..<inList.count { inList[i].mDataByteSize = byteSize }
        let status = pullInput(actionFlags, timestamp, frameCount, 0, inABL)
        guard status == noErr else { return status }

        // 2) เตรียมขาออก (ถ้า host ไม่ให้ buffer ก็ใช้ของขาเข้าแบบ in-place)
        let outList = UnsafeMutableAudioBufferListPointer(outputData)
        let channels = min(inList.count, outList.count)
        for c in 0..<channels {
            if outList[c].mData == nil { outList[c].mData = inList[c].mData }
            outList[c].mDataByteSize = byteSize
        }

        // 3) รับค่าใหม่จาก main thread (non-blocking)
        adoptPendingIfAny()

        // 4) ประมวลผลทีละ 32 เฟรม
        var offset = 0
        while offset < frames {
            let len = min(Self.chunk, frames - offset)
            let active = advanceRampAndCollectActive(frames: len)   // (bank0, bank1)

            for c in 0..<channels {
                guard let srcRaw = inList[c].mData, let dstRaw = outList[c].mData else { continue }
                let src = srcRaw.assumingMemoryBound(to: Float.self) + offset
                let dst = dstRaw.assumingMemoryBound(to: Float.self) + offset
                let bank = c == 1 ? 1 : 0
                let count = bank == 0 ? active.0 : active.1
                if c < Self.maxChannels && count > 0 {
                    process(channel: c, bank: bank, src: src, dst: dst, length: len, active: count)
                } else if src != dst {
                    dst.update(from: src, count: len)
                }
            }
            offset += len
        }
        return noErr
    }

    private func adoptPendingIfAny() {
        guard os_unfair_lock_trylock(lock) else { return }   // ไม่รอ: ใช้ค่าเดิมไปก่อน
        if pendingDirty.pointee {
            let n = Self.totalSections * Self.coeffStride
            for i in 0..<n {
                target[i] = pending[i]
                step[i] = (pending[i] - current[i]) / Double(Self.rampFrames)
            }
            rampRemaining = Self.rampFrames
            pendingDirty.pointee = false
        }
        os_unfair_lock_unlock(lock)
    }

    /// เดิน ramp ไป `frames` เฟรม แล้วสร้างรายการ section ที่ต้องประมวลผล คืนจำนวน
    private func advanceRampAndCollectActive(frames: Int) -> (Int, Int) {
        let stride = Self.coeffStride
        if rampRemaining > 0 {
            let adv = min(frames, rampRemaining)
            let n = Self.totalSections * stride
            for i in 0..<n { current[i] += step[i] * Double(adv) }
            rampRemaining -= adv
            if rampRemaining == 0 {
                for i in 0..<n { current[i] = target[i] }   // ลงเป้าพอดี
            }
        }

        var counts = (0, 0)
        for bank in 0..<Self.banks {
            var count = 0
            for i in 0..<Self.maxSections {
                let s = bank * Self.maxSections + i
                let o = s * stride
                let curIdentity = current[o] == 1 && current[o + 1] == 0 && current[o + 2] == 0
                    && current[o + 3] == 0 && current[o + 4] == 0
                let tgtIdentity = target[o] == 1 && target[o + 1] == 0 && target[o + 2] == 0
                    && target[o + 3] == 0 && target[o + 4] == 0
                if curIdentity && tgtIdentity {
                    if wasActive[s] {                        // เพิ่งเลิกใช้ → ล้าง state
                        for c in 0..<Self.maxChannels {
                            let z = state + (c * Self.totalSections + s) * 2
                            z[0] = 0; z[1] = 0
                        }
                        wasActive[s] = false
                    }
                } else {
                    activeIndex[bank * Self.maxSections + count] = s
                    count += 1
                    wasActive[s] = true
                }
            }
            if bank == 0 { counts.0 = count } else { counts.1 = count }
        }
        return counts
    }

    /// Direct Form II Transposed ด้วย Double
    private func process(channel c: Int,
                         bank: Int,
                         src: UnsafePointer<Float>,
                         dst: UnsafeMutablePointer<Float>,
                         length: Int,
                         active: Int) {
        let channelState = state + c * Self.totalSections * 2
        let list = activeIndex + bank * Self.maxSections
        let stride = Self.coeffStride

        for n in 0..<length {
            var x = Double(src[n])
            for k in 0..<active {
                let s = list[k]
                let cf = current + s * stride
                let z = channelState + s * 2
                let y = cf[0] * x + z[0]
                z[0] = cf[1] * x - cf[3] * y + z[1]
                z[1] = cf[2] * x - cf[4] * y
                x = y
            }
            dst[n] = Float(x)
        }

        // กัน denormal: state ที่เล็กมากให้เป็น 0
        for k in 0..<active {
            let z = channelState + list[k] * 2
            if abs(z[0]) < 1e-30 { z[0] = 0 }
            if abs(z[1]) < 1e-30 { z[1] = 0 }
        }
    }
}
