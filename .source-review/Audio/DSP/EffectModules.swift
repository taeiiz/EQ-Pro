import Foundation

/// ค่าที่ไหลเข้าหาเป้าหมายทีละตัวอย่าง (กัน zipper noise เวลาปรับพารามิเตอร์)
struct Slew {
    var current: Float = 0
    var target: Float = 0

    mutating func snap(_ v: Float) { current = v; target = v }

    @inline(__always)
    mutating func next(_ coef: Float) -> Float {
        current += (target - current) * coef
        return current
    }
}

/// buffer Float ที่จองครั้งเดียวตอน prepare (ห้ามจองใน render)
final class FloatBuffer {
    let pointer: UnsafeMutablePointer<Float>
    let count: Int

    init(count: Int) {
        self.count = max(count, 1)
        pointer = .allocate(capacity: self.count)
        pointer.initialize(repeating: 0, count: self.count)
    }

    deinit { pointer.deallocate() }

    func clear() { pointer.update(repeating: 0, count: count) }
}

private func nextPowerOfTwo(_ n: Int) -> Int {
    var p = 1
    while p < n { p <<= 1 }
    return p
}

// MARK: - Base

/// โมดูลเอฟเฟกต์ stereo (L/R) ประมวลผลทีละ block
/// เปิด/ปิดแบบ crossfade 10 ms (ไม่คลิก) และล้าง state เมื่อเริ่มทำงานใหม่ (ไม่มีหางเก่าค้าง)
class EffectModule {
    /// เป้าหมายเปิด/ปิด
    var enabled = false
    /// true หลัง prepare จนกว่าจะ apply ค่าครั้งแรก (ให้ค่า slew กระโดดไปเป้าทันที)
    var needsSnap = true
    private(set) var fade: Float = 0
    private(set) var sampleRate = 48_000.0
    private(set) var slewCoef: Float = 0.002
    private var fadeCoef: Float = 0.002
    private var wasActive = false
    private var dryL = FloatBuffer(count: 1)
    private var dryR = FloatBuffer(count: 1)

    var isActive: Bool { enabled || fade > 0.0001 }

    static func coefficient(ms: Double, sampleRate: Double) -> Float {
        guard ms > 0, sampleRate > 0 else { return 1 }
        return Float(1 - exp(-1.0 / (ms * 0.001 * sampleRate)))
    }

    func prepare(sampleRate: Double, maxFrames: Int) {
        self.sampleRate = sampleRate
        slewCoef = Self.coefficient(ms: 20, sampleRate: sampleRate)
        fadeCoef = Self.coefficient(ms: 10, sampleRate: sampleRate)
        dryL = FloatBuffer(count: maxFrames)
        dryR = FloatBuffer(count: maxFrames)
        fade = 0
        wasActive = false
        needsSnap = true
    }

    /// ตั้งเป้าของ Slew (ถ้ายังไม่เคย apply หลัง prepare จะกระโดดไปเลย)
    final func set(_ s: inout Slew, _ value: Float) {
        if needsSnap { s.snap(value) } else { s.target = value }
    }

    func clear() {}
    func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {}

    final func run(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        guard isActive, frames <= dryL.count else { wasActive = false; return }
        if !wasActive { clear(); wasActive = true }

        let d1 = dryL.pointer, d2 = dryR.pointer
        d1.update(from: l, count: frames)
        d2.update(from: r, count: frames)

        processBlock(l, r, frames: frames)

        let target: Float = enabled ? 1 : 0
        for i in 0..<frames {
            fade += (target - fade) * fadeCoef
            if abs(target - fade) < 1e-4 { fade = target }
            l[i] = d1[i] + (l[i] - d1[i]) * fade
            r[i] = d2[i] + (r[i] - d2[i]) * fade
        }
    }
}

// MARK: - Bass enhancer (harmonic exciter)

final class BassEnhancerModule: EffectModule {
    private var lpL = BiquadFilter(), lpR = BiquadFilter()
    private var hpL = BiquadFilter(), hpR = BiquadFilter()
    private var drive = Slew(), amount = Slew()
    private var lastFrequency: Float = -1

    func apply(frequency: Float, drive d: Float, amount a: Float) {
        set(&drive, d)
        set(&amount, a)
        guard frequency != lastFrequency else { return }
        lastFrequency = frequency
        let lp = BiquadMath.coefficients(type: .lowPass, frequency: Double(frequency), gainDB: 0,
                                         q: 0.707, sampleRate: sampleRate)
        // ตัดความถี่หลักออก เหลือแต่ฮาร์มอนิก (3f, 5f, …)
        let hp = BiquadMath.coefficients(type: .highPass, frequency: Double(frequency) * 1.5, gainDB: 0,
                                         q: 0.707, sampleRate: sampleRate)
        lpL.set(lp); lpR.set(lp); hpL.set(hp); hpR.set(hp)
    }

    override func prepare(sampleRate: Double, maxFrames: Int) {
        super.prepare(sampleRate: sampleRate, maxFrames: maxFrames)
        lastFrequency = -1
    }

    override func clear() {
        lpL.reset(); lpR.reset(); hpL.reset(); hpR.reset()
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        for i in 0..<frames {
            let g = 1 + 9 * drive.next(slewCoef)
            let a = amount.next(slewCoef)
            let xl = l[i], xr = r[i]
            let lowL = Float(lpL.process(Double(xl)))
            let lowR = Float(lpR.process(Double(xr)))
            let hl = Float(hpL.process(Double(tanhf(g * lowL))))
            let hr = Float(hpR.process(Double(tanhf(g * lowR))))
            l[i] = xl + a * hl
            r[i] = xr + a * hr
        }
        lpL.flushDenormals(); lpR.flushDenormals(); hpL.flushDenormals(); hpR.flushDenormals()
    }
}

// MARK: - Stereo widener + Mid/Side

final class StereoToolsModule: EffectModule {
    private var width = Slew(), mid = Slew(), side = Slew()

    func apply(width w: Float, midGain m: Float, sideGain s: Float) {
        set(&width, w); set(&mid, m); set(&side, s)
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        for i in 0..<frames {
            let w = width.next(slewCoef), m = mid.next(slewCoef), s = side.next(slewCoef)
            let midSignal = (l[i] + r[i]) * 0.5 * m
            let sideSignal = (l[i] - r[i]) * 0.5 * s * w
            l[i] = midSignal + sideSignal
            r[i] = midSignal - sideSignal
        }
    }
}

// MARK: - Crossfeed

/// ผสมเสียงช่องตรงข้าม (low-pass + หน่วง ~0.3 ms) เลียนแบบการฟังลำโพง ลดความรู้สึก "เสียงอยู่ในหัว" ของหูฟัง
/// เสียง mono ที่ความถี่ต่ำยังคงระดับเดิม (direct = 1/(1+k), cross = k/(1+k))
final class CrossfeedModule: EffectModule {
    private static let size = 128
    private static let mask = size - 1
    private var delayL = FloatBuffer(count: size)
    private var delayR = FloatBuffer(count: size)
    private var position = 0
    private var delaySamples = 14
    private var lpL: Float = 0, lpR: Float = 0
    private var lpCoef: Float = 0.08
    private var level = Slew()

    func apply(cutoffHz: Float, feedDB: Float) {
        lpCoef = Float(1 - exp(-2 * Double.pi * Double(cutoffHz) / sampleRate))
        set(&level, DynamicsMath.dbToLinear(feedDB))
    }

    override func prepare(sampleRate: Double, maxFrames: Int) {
        super.prepare(sampleRate: sampleRate, maxFrames: maxFrames)
        delaySamples = min(max(Int(0.0003 * sampleRate), 1), Self.size - 2)
    }

    override func clear() {
        delayL.clear(); delayR.clear()
        lpL = 0; lpR = 0; position = 0
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        let bl = delayL.pointer, br = delayR.pointer
        for i in 0..<frames {
            let k = level.next(slewCoef)
            let direct = 1 / (1 + k), cross = k / (1 + k)
            let xl = l[i], xr = r[i]
            lpL += lpCoef * (xl - lpL)
            lpR += lpCoef * (xr - lpR)
            bl[position] = lpL
            br[position] = lpR
            let rd = (position - delaySamples) & Self.mask
            l[i] = xl * direct + br[rd] * cross
            r[i] = xr * direct + bl[rd] * cross
            position = (position + 1) & Self.mask
        }
    }
}

// MARK: - Chorus / Flanger (modulated delay)

/// delay line ที่ถูกมอดูเลตด้วย LFO (ใช้ทั้ง Chorus และ Flanger ต่างกันที่ค่าพารามิเตอร์)
/// ผสมแบบ dry×(1−mix/2) + wet×(mix/2) → mix = 0 คือเสียงเดิม, mix = 1 คือผสม 50/50 แบบคลาสสิก
final class ModDelayModule: EffectModule {
    private var bufL = FloatBuffer(count: 8)
    private var bufR = FloatBuffer(count: 8)
    private var mask = 7
    private var writePos = 0
    private var phase: Float = 0
    private let phaseOffset: Float
    private var rate: Float = 0.5
    private var base = Slew(), depth = Slew(), feedback = Slew(), mix = Slew()

    init(phaseOffset: Float = 0.25) {
        self.phaseOffset = phaseOffset
        super.init()
    }

    func apply(rateHz: Float, baseMS: Float, depthMS: Float, feedback fb: Float, mix m: Float) {
        rate = rateHz
        set(&base, baseMS); set(&depth, depthMS); set(&feedback, fb); set(&mix, m)
    }

    override func prepare(sampleRate: Double, maxFrames: Int) {
        super.prepare(sampleRate: sampleRate, maxFrames: maxFrames)
        let capacity = nextPowerOfTwo(Int(sampleRate * 0.1) + 4)
        bufL = FloatBuffer(count: capacity)
        bufR = FloatBuffer(count: capacity)
        mask = capacity - 1
        writePos = 0
    }

    override func clear() {
        bufL.clear(); bufR.clear(); writePos = 0
    }

    @inline(__always)
    private func read(_ buffer: UnsafeMutablePointer<Float>, delay: Float) -> Float {
        let position = Float(writePos) - delay
        let floored = floorf(position)
        let frac = position - floored
        let i0 = Int(floored) & mask
        let i1 = (Int(floored) + 1) & mask
        return buffer[i0] * (1 - frac) + buffer[i1] * frac
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        let sr = Float(sampleRate)
        let maxDelay = Float(mask - 2)
        let bl = bufL.pointer, br = bufR.pointer
        let twoPi = 2 * Float.pi
        for i in 0..<frames {
            phase += rate / sr
            if phase >= 1 { phase -= 1 }
            let b = base.next(slewCoef), d = depth.next(slewCoef)
            let fb = min(max(feedback.next(slewCoef), -0.95), 0.95)
            let m = mix.next(slewCoef)
            let delayL = min(max((b + d * sinf(twoPi * phase)) * 0.001 * sr, 1), maxDelay)
            let delayR = min(max((b + d * sinf(twoPi * (phase + phaseOffset))) * 0.001 * sr, 1), maxDelay)
            let wetL = read(bl, delay: delayL)
            let wetR = read(br, delay: delayR)
            bl[writePos] = l[i] + fb * wetL
            br[writePos] = r[i] + fb * wetR
            l[i] = l[i] * (1 - 0.5 * m) + wetL * 0.5 * m
            r[i] = r[i] * (1 - 0.5 * m) + wetR * 0.5 * m
            writePos = (writePos + 1) & mask
        }
    }
}

// MARK: - Phaser

/// all-pass อันดับ 1 จำนวน 6 ขั้น กวาดความถี่กลางด้วย LFO (ช่อง R เลื่อนเฟส 90°)
final class PhaserModule: EffectModule {
    private static let stages = 6
    private var zL = FloatBuffer(count: stages)
    private var zR = FloatBuffer(count: stages)
    private var lastL: Float = 0, lastR: Float = 0
    private var phase: Float = 0
    private var rate: Float = 0.5
    private var depth = Slew(), center = Slew(), feedback = Slew(), mix = Slew()

    func apply(rateHz: Float, depth d: Float, centerHz: Float, feedback fb: Float, mix m: Float) {
        rate = rateHz
        set(&depth, d); set(&center, centerHz); set(&feedback, fb); set(&mix, m)
    }

    override func clear() {
        zL.clear(); zR.clear(); lastL = 0; lastR = 0
    }

    @inline(__always)
    private func allpassCoefficient(frequency: Float, sampleRate: Float) -> Float {
        let f = min(max(frequency, 20), sampleRate * 0.45)
        let t = tanf(Float.pi * f / sampleRate)
        return (t - 1) / (t + 1)
    }

    @inline(__always)
    private func allpassChain(_ x: Float, coefficient a: Float, state z: UnsafeMutablePointer<Float>,
                     last: inout Float, feedback fb: Float) -> Float {
        var v = x + fb * last
        for s in 0..<Self.stages {
            let y = a * v + z[s]
            z[s] = v - a * y
            v = y
        }
        last = v
        return v
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        let sr = Float(sampleRate)
        let twoPi = 2 * Float.pi
        for i in 0..<frames {
            phase += rate / sr
            if phase >= 1 { phase -= 1 }
            let d = depth.next(slewCoef), c = center.next(slewCoef)
            let fb = min(max(feedback.next(slewCoef), -0.9), 0.9)
            let m = mix.next(slewCoef)
            let fL = c * exp2f(d * 2 * sinf(twoPi * phase))
            let fR = c * exp2f(d * 2 * sinf(twoPi * (phase + 0.25)))
            let aL = allpassCoefficient(frequency: fL, sampleRate: sr)
            let aR = allpassCoefficient(frequency: fR, sampleRate: sr)
            let wetL = allpassChain(l[i], coefficient: aL, state: zL.pointer, last: &lastL, feedback: fb)
            let wetR = allpassChain(r[i], coefficient: aR, state: zR.pointer, last: &lastR, feedback: fb)
            l[i] = l[i] * (1 - 0.5 * m) + wetL * 0.5 * m
            r[i] = r[i] * (1 - 0.5 * m) + wetR * 0.5 * m
        }
        for s in 0..<Self.stages {
            if abs(zL.pointer[s]) < 1e-20 { zL.pointer[s] = 0 }
            if abs(zR.pointer[s]) < 1e-20 { zR.pointer[s] = 0 }
        }
    }
}

// MARK: - Delay / Echo

/// Delay สเตอริโอสูงสุด 2 วินาที: feedback มี low-pass (ทำให้เสียงสะท้อนนุ่มลงเรื่อย ๆ)
/// เปลี่ยน time ขณะเล่นจะไหลช้า ๆ (ได้เสียงแบบเทป) ไม่คลิก
final class DelayModule: EffectModule {
    private var bufL = FloatBuffer(count: 8)
    private var bufR = FloatBuffer(count: 8)
    private var mask = 7
    private var writePos = 0
    private var time = Slew(), feedback = Slew(), mix = Slew()
    private var lpCoef: Float = 0.5
    private var lpL: Float = 0, lpR: Float = 0
    private var timeCoef: Float = 0.0005

    func apply(timeMS: Float, feedback fb: Float, lowpassHz: Float, mix m: Float) {
        set(&time, timeMS * 0.001 * Float(sampleRate))
        set(&feedback, fb)
        set(&mix, m)
        lpCoef = Float(1 - exp(-2 * Double.pi * Double(lowpassHz) / sampleRate))
    }

    override func prepare(sampleRate: Double, maxFrames: Int) {
        super.prepare(sampleRate: sampleRate, maxFrames: maxFrames)
        let capacity = nextPowerOfTwo(Int(sampleRate * 2.05) + 4)
        bufL = FloatBuffer(count: capacity)
        bufR = FloatBuffer(count: capacity)
        mask = capacity - 1
        writePos = 0
        timeCoef = Self.coefficient(ms: 150, sampleRate: sampleRate)
    }

    override func clear() {
        bufL.clear(); bufR.clear(); writePos = 0; lpL = 0; lpR = 0
    }

    @inline(__always)
    private func read(_ buffer: UnsafeMutablePointer<Float>, delay: Float) -> Float {
        let position = Float(writePos) - delay
        let floored = floorf(position)
        let frac = position - floored
        let i0 = Int(floored) & mask
        let i1 = (Int(floored) + 1) & mask
        return buffer[i0] * (1 - frac) + buffer[i1] * frac
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        let bl = bufL.pointer, br = bufR.pointer
        let maxDelay = Float(mask - 2)
        for i in 0..<frames {
            let t = min(max(time.next(timeCoef), 1), maxDelay)
            let fb = min(max(feedback.next(slewCoef), 0), 0.95)
            let m = mix.next(slewCoef)
            let wetL = read(bl, delay: t)
            let wetR = read(br, delay: t)
            lpL += lpCoef * (wetL - lpL)
            lpR += lpCoef * (wetR - lpR)
            bl[writePos] = l[i] + fb * lpL
            br[writePos] = r[i] + fb * lpR
            l[i] += m * wetL
            r[i] += m * wetR
            writePos = (writePos + 1) & mask
        }
        if abs(lpL) < 1e-20 { lpL = 0 }
        if abs(lpR) < 1e-20 { lpR = 0 }
    }
}

// MARK: - Reverb (Schroeder/Freeverb: comb 8 + all-pass 4 ต่อช่อง)

/// Reverb เขียนเอง (แทน AVAudioUnitReverb) เพื่อให้มี pre-delay, ปรับ room/damping/mix ต่อเนื่อง และเทสต์ offline ได้
final class ReverbModule: EffectModule {
    private static let combTunings = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
    private static let allpassTunings = [556, 441, 341, 225]
    private static let stereoSpread = 23
    private static let maxPreDelaySeconds = 0.25

    private var pool = FloatBuffer(count: 1)
    private let combLen = UnsafeMutablePointer<Int>.allocate(capacity: 16)
    private let combOffset = UnsafeMutablePointer<Int>.allocate(capacity: 16)
    private let combIndex = UnsafeMutablePointer<Int>.allocate(capacity: 16)
    private let combStore = UnsafeMutablePointer<Float>.allocate(capacity: 16)
    private let allpassLen = UnsafeMutablePointer<Int>.allocate(capacity: 8)
    private let allpassOffset = UnsafeMutablePointer<Int>.allocate(capacity: 8)
    private let allpassIndex = UnsafeMutablePointer<Int>.allocate(capacity: 8)
    private var preBuffer = FloatBuffer(count: 1)
    private var preIndex = 0
    private var preDelaySamples = 0

    private var feedback: Float = 0.84
    private var damp1: Float = 0.2
    private var damp2: Float = 0.8
    private var wetScale: Float = 1.5
    private var mix = Slew()

    override init() {
        combLen.initialize(repeating: 1, count: 16)
        combOffset.initialize(repeating: 0, count: 16)
        combIndex.initialize(repeating: 0, count: 16)
        combStore.initialize(repeating: 0, count: 16)
        allpassLen.initialize(repeating: 1, count: 8)
        allpassOffset.initialize(repeating: 0, count: 8)
        allpassIndex.initialize(repeating: 0, count: 8)
        super.init()
    }

    deinit {
        combLen.deallocate(); combOffset.deallocate(); combIndex.deallocate(); combStore.deallocate()
        allpassLen.deallocate(); allpassOffset.deallocate(); allpassIndex.deallocate()
    }

    func apply(roomSize: Float, damping: Float, preDelayMS: Float, mix m: Float) {
        feedback = 0.7 + 0.28 * roomSize
        damp1 = damping * 0.4
        damp2 = 1 - damp1
        wetScale = 3 / (1 + 2 * roomSize)          // ชดเชยให้ระดับ wet ใกล้เคียงกันทุกขนาดห้อง
        preDelaySamples = min(max(Int(Double(preDelayMS) * 0.001 * sampleRate), 0), preBuffer.count - 1)
        set(&mix, m)
    }

    override func prepare(sampleRate: Double, maxFrames: Int) {
        super.prepare(sampleRate: sampleRate, maxFrames: maxFrames)
        let scale = sampleRate / 44_100
        var total = 0
        for ch in 0..<2 {
            for k in 0..<8 {
                let i = ch * 8 + k
                combLen[i] = max(Int(Double(Self.combTunings[k] + ch * Self.stereoSpread) * scale), 8)
                combOffset[i] = total
                total += combLen[i]
            }
            for k in 0..<4 {
                let i = ch * 4 + k
                allpassLen[i] = max(Int(Double(Self.allpassTunings[k] + ch * Self.stereoSpread) * scale), 8)
                allpassOffset[i] = total
                total += allpassLen[i]
            }
        }
        pool = FloatBuffer(count: total)
        preBuffer = FloatBuffer(count: Int(sampleRate * Self.maxPreDelaySeconds) + 2)
        clear()
    }

    override func clear() {
        pool.clear()
        preBuffer.clear()
        for i in 0..<16 { combIndex[i] = 0; combStore[i] = 0 }
        for i in 0..<8 { allpassIndex[i] = 0 }
        preIndex = 0
    }

    override func processBlock(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, frames: Int) {
        let data = pool.pointer
        let pre = preBuffer.pointer
        let preCount = preBuffer.count
        for i in 0..<frames {
            let m = mix.next(slewCoef)

            // pre-delay (ป้อน mono sum)
            pre[preIndex] = (l[i] + r[i]) * 0.5
            var readIndex = preIndex - preDelaySamples
            if readIndex < 0 { readIndex += preCount }
            let input = pre[readIndex] * 0.015 + 1e-18      // 1e-18 กัน denormal
            preIndex += 1
            if preIndex == preCount { preIndex = 0 }

            var wet0: Float = 0, wet1: Float = 0
            for ch in 0..<2 {
                var out: Float = 0
                for k in 0..<8 {
                    let ci = ch * 8 + k
                    let idx = combIndex[ci]
                    let pos = combOffset[ci] + idx
                    let b = data[pos]
                    out += b
                    combStore[ci] = b * damp2 + combStore[ci] * damp1
                    data[pos] = input + combStore[ci] * feedback
                    combIndex[ci] = idx + 1 == combLen[ci] ? 0 : idx + 1
                }
                for k in 0..<4 {
                    let ai = ch * 4 + k
                    let idx = allpassIndex[ai]
                    let pos = allpassOffset[ai] + idx
                    let b = data[pos]
                    let y = -out + b
                    data[pos] = out + b * 0.5
                    out = y
                    allpassIndex[ai] = idx + 1 == allpassLen[ai] ? 0 : idx + 1
                }
                if ch == 0 { wet0 = out } else { wet1 = out }
            }
            l[i] = l[i] * (1 - m) + wet0 * wetScale * m
            r[i] = r[i] * (1 - m) + wet1 * wetScale * m
        }
    }
}
