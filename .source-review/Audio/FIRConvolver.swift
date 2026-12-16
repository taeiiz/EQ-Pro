import Accelerate
import Foundation
import os

/// Convolution ด้วย FIR ยาวแบบ Uniformly-Partitioned Overlap-Save (FFT ด้วย vDSP)
/// - แบ่งฟิลเตอร์เป็น K ส่วน ส่วนละ P ตัวอย่าง (FFT ขนาด 2P) → ต้นทุนต่อ block = FFT 1 ครั้ง + คูณสะสม K ส่วน + IFFT 1 ครั้ง
/// - หน่วงเวลาที่เกิดจาก block = P ตัวอย่าง (+ group delay ของฟิลเตอร์เอง)
/// - เปลี่ยนฟิลเตอร์ขณะเล่น: เตรียม spectrum ฝั่ง main thread แล้วสลับ pointer ใน audio thread แบบ try-lock
///   พร้อม crossfade 1 block (ไม่คลิก) · ไม่ allocate ใน `process`
/// - ค่า scale ของ FFT ถูก "สอบเทียบเอง" ตอน init (ไม่พึ่งการจำค่าคงที่ของ vDSP)
final class FIRConvolver {
    static let maxChannels = 8

    let partitionSize: Int
    let partitionCount: Int
    var filterLength: Int { partitionSize * partitionCount }
    /// ความหน่วงจากการแบ่ง block (ตัวอย่าง) — ยังไม่รวม group delay ของฟิลเตอร์
    var blockLatency: Int { partitionSize }

    private let fftSize: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private var scale: Float = 1

    // spectrum ของฟิลเตอร์ 3 ชุดหมุนเวียน (active / pending / previous) ชุดละ K×F float (real P | imag P ต่อส่วน)
    private let storage: [UnsafeMutablePointer<Float>]
    private var active: UnsafeMutablePointer<Float>
    private var pending: UnsafeMutablePointer<Float>
    private var previous: UnsafeMutablePointer<Float>
    private var crossfadePending = false
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let dirty: UnsafeMutablePointer<Bool>

    // ฝั่งออกแบบ (ป้องกันด้วย designLock)
    private let designLock = NSLock()
    private let designSpectra: UnsafeMutablePointer<Float>
    private let designTime: UnsafeMutablePointer<Float>

    // state ต่อช่องสัญญาณ
    private let fdl: UnsafeMutablePointer<Float>        // [ch][K][F]
    private let inBuf: UnsafeMutablePointer<Float>      // [ch][F]  (ครึ่งแรก = block ก่อนหน้า, ครึ่งหลัง = block ปัจจุบัน)
    private let outBuf: UnsafeMutablePointer<Float>     // [ch][P]
    private var fdlHead = 0
    private var fill = 0

    private let accNew: UnsafeMutablePointer<Float>
    private let accOld: UnsafeMutablePointer<Float>
    private let timeNew: UnsafeMutablePointer<Float>
    private let timeOld: UnsafeMutablePointer<Float>

    init?(partitionSize: Int, partitionCount: Int) {
        guard partitionSize >= 16, partitionSize & (partitionSize - 1) == 0, partitionCount >= 1 else { return nil }
        let f = partitionSize * 2
        let n = vDSP_Length(f.trailingZeroBitCount)
        guard let setup = vDSP_create_fftsetup(n, FFTRadix(kFFTRadix2)) else { return nil }
        self.partitionSize = partitionSize
        self.partitionCount = partitionCount
        self.fftSize = f
        self.log2n = n
        self.setup = setup

        func make(_ count: Int) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: count)
            p.initialize(repeating: 0, count: count)
            return p
        }
        let spectraCount = partitionCount * f
        storage = [make(spectraCount), make(spectraCount), make(spectraCount)]
        active = storage[0]; pending = storage[1]; previous = storage[2]
        designSpectra = make(spectraCount)
        designTime = make(f)
        fdl = make(Self.maxChannels * spectraCount)
        inBuf = make(Self.maxChannels * f)
        outBuf = make(Self.maxChannels * partitionSize)
        accNew = make(f); accOld = make(f); timeNew = make(f); timeOld = make(f)

        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        dirty = .allocate(capacity: 1)
        dirty.initialize(to: false)

        calibrate()
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        storage.forEach { $0.deallocate() }
        designSpectra.deallocate(); designTime.deallocate()
        fdl.deallocate(); inBuf.deallocate(); outBuf.deallocate()
        accNew.deallocate(); accOld.deallocate(); timeNew.deallocate(); timeOld.deallocate()
        lock.deallocate(); dirty.deallocate()
    }

    // MARK: - FFT helpers

    private func forwardFFT(time: UnsafeMutablePointer<Float>, into spectrum: UnsafeMutablePointer<Float>) {
        var split = DSPSplitComplex(realp: spectrum, imagp: spectrum + partitionSize)
        time.withMemoryRebound(to: DSPComplex.self, capacity: partitionSize) {
            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(partitionSize))
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
    }

    private func inverseFFT(spectrum: UnsafeMutablePointer<Float>, into time: UnsafeMutablePointer<Float>) {
        var split = DSPSplitComplex(realp: spectrum, imagp: spectrum + partitionSize)
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_INVERSE))
        time.withMemoryRebound(to: DSPComplex.self, capacity: partitionSize) {
            vDSP_ztoc(&split, 1, $0, 2, vDSP_Length(partitionSize))
        }
    }

    /// แปลง taps → spectrum ของแต่ละ partition (ต้องถือ designLock หรืออยู่ใน init)
    private func writeSpectra(_ taps: [Float], into destination: UnsafeMutablePointer<Float>) {
        for p in 0..<partitionCount {
            designTime.update(repeating: 0, count: fftSize)
            let start = p * partitionSize
            if start < taps.count {
                let n = min(partitionSize, taps.count - start)
                for i in 0..<n { designTime[i] = taps[start + i] }
            }
            forwardFFT(time: designTime, into: destination + p * fftSize)
        }
    }

    private func centerImpulse() -> [Float] {
        var taps = [Float](repeating: 0, count: filterLength)
        taps[filterLength / 2] = 1                      // flat linear-phase = delay ล้วน
        return taps
    }

    // MARK: - Calibration

    /// ใช้ impulse filter + impulse input เพื่อหาค่าคงที่ของ FFT/IFFT เอง
    private func calibrate() {
        var impulse = [Float](repeating: 0, count: filterLength)
        impulse[0] = 1
        writeSpectra(impulse, into: active)
        reset()
        inBuf[partitionSize] = 1                         // x[P] = 1 (block ใหม่ตัวแรก)
        fdlHead = 0
        convolve(channel: 0, filter: active, crossfade: false, rawOutput: true)
        let raw = timeNew[partitionSize]
        scale = raw.isFinite && abs(raw) > 1e-12 ? 1 / raw : 1
        writeSpectra(centerImpulse(), into: active)
        reset()
    }

    // MARK: - ใช้งาน

    /// ล้าง state ทั้งหมด (เรียกใน audio thread ได้)
    func reset() {
        fdl.update(repeating: 0, count: Self.maxChannels * partitionCount * fftSize)
        inBuf.update(repeating: 0, count: Self.maxChannels * fftSize)
        outBuf.update(repeating: 0, count: Self.maxChannels * partitionSize)
        fdlHead = 0
        fill = 0
        crossfadePending = false
    }

    /// ตั้งฟิลเตอร์ใหม่ (เรียกจาก thread ใดก็ได้ที่ไม่ใช่ audio thread)
    func setFilter(_ taps: [Float]) {
        designLock.lock()
        writeSpectra(taps, into: designSpectra)
        os_unfair_lock_lock(lock)
        pending.update(from: designSpectra, count: partitionCount * fftSize)
        dirty.pointee = true
        os_unfair_lock_unlock(lock)
        designLock.unlock()
    }

    private func adoptPendingIfAny() {
        guard os_unfair_lock_trylock(lock) else { return }     // ไม่รอ: ใช้ฟิลเตอร์เดิมต่อไปอีก block
        if dirty.pointee {
            let old = active
            active = pending
            pending = previous
            previous = old
            crossfadePending = true
            dirty.pointee = false
        }
        os_unfair_lock_unlock(lock)
    }

    /// ประมวลผลในที่เดิม (เอาต์พุตช้ากว่าอินพุต `blockLatency` ตัวอย่าง + group delay ของฟิลเตอร์)
    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>, channelCount: Int, frames: Int) {
        adoptPendingIfAny()
        let ch = min(channelCount, Self.maxChannels)
        let p = partitionSize
        for i in 0..<frames {
            for c in 0..<ch {
                inBuf[c * fftSize + p + fill] = channels[c][i]
                channels[c][i] = outBuf[c * p + fill]
            }
            fill += 1
            if fill == p {
                fill = 0
                let crossfade = crossfadePending
                crossfadePending = false
                fdlHead = (fdlHead + partitionCount - 1) % partitionCount
                for c in 0..<ch { convolve(channel: c, filter: active, crossfade: crossfade, rawOutput: false) }
            }
        }
    }

    // MARK: - แกน convolution

    private func accumulate(ring: UnsafeMutablePointer<Float>, filter: UnsafeMutablePointer<Float>,
                            into acc: UnsafeMutablePointer<Float>) {
        let p = partitionSize
        acc.update(repeating: 0, count: fftSize)
        let accR = acc, accI = acc + p
        for age in 0..<partitionCount {
            let x = ring + ((fdlHead + age) % partitionCount) * fftSize
            let h = filter + age * fftSize
            let xr = x, xi = x + p, hr = h, hi = h + p
            accR[0] += xr[0] * hr[0]                  // DC (จริง)
            accI[0] += xi[0] * hi[0]                  // Nyquist (จริง, เก็บใน imag[0])
            for k in 1..<p {
                accR[k] += xr[k] * hr[k] - xi[k] * hi[k]
                accI[k] += xr[k] * hi[k] + xi[k] * hr[k]
            }
        }
    }

    /// คำนวณ 1 block ของช่อง c: ผลลัพธ์ดิบอยู่ใน timeNew (ครึ่งหลังคือเอาต์พุตที่ใช้ได้)
    private func convolve(channel c: Int, filter: UnsafeMutablePointer<Float>, crossfade: Bool, rawOutput: Bool) {
        let p = partitionSize
        let input = inBuf + c * fftSize
        let ring = fdl + c * partitionCount * fftSize

        forwardFFT(time: input, into: ring + fdlHead * fftSize)
        accumulate(ring: ring, filter: filter, into: accNew)
        inverseFFT(spectrum: accNew, into: timeNew)

        if rawOutput { return }

        let out = outBuf + c * p
        if crossfade {
            accumulate(ring: ring, filter: previous, into: accOld)
            inverseFFT(spectrum: accOld, into: timeOld)
            for i in 0..<p {
                let t = (Float(i) + 0.5) / Float(p)
                out[i] = (timeOld[p + i] * (1 - t) + timeNew[p + i] * t) * scale
            }
        } else {
            for i in 0..<p { out[i] = timeNew[p + i] * scale }
        }
        // block ใหม่กลายเป็น "block ก่อนหน้า" ของรอบถัดไป
        for i in 0..<p { input[i] = input[p + i] }
    }
}
