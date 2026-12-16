import Foundation

enum LevelMath {
    static let floorDB: Float = -120

    @inline(__always)
    static func db(_ linear: Float) -> Float { max(20 * log10f(max(linear, 1e-9)), floorDB) }
}

// MARK: - K-weighting (ITU-R BS.1770-4)

/// ฟิลเตอร์ K-weighting 2 ขั้น: high-shelf (pre-filter) + high-pass RLB
/// ใช้สูตรที่ได้สัมประสิทธิ์ตรงกับตารางมาตรฐานที่ 48 kHz และคำนวณใหม่ได้ทุก sample rate
enum KWeighting {
    static func shelf(sampleRate: Double) -> BiquadCoefficients {
        let f0 = 1681.974450955533, gainDB = 3.999843853973347, q = 0.7071752369554196
        let k = tan(Double.pi * f0 / sampleRate)
        let vh = pow(10, gainDB / 20)
        let vb = pow(vh, 0.4996667741545416)
        let a0 = 1 + k / q + k * k
        return BiquadCoefficients(b0: (vh + vb * k / q + k * k) / a0,
                                  b1: 2 * (k * k - vh) / a0,
                                  b2: (vh - vb * k / q + k * k) / a0,
                                  a1: 2 * (k * k - 1) / a0,
                                  a2: (1 - k / q + k * k) / a0)
    }

    static func highPass(sampleRate: Double) -> BiquadCoefficients {
        let f0 = 38.13547087602444, q = 0.5003270373238773
        let k = tan(Double.pi * f0 / sampleRate)
        let a0 = 1 + k / q + k * k
        return BiquadCoefficients(b0: 1, b1: -2, b2: 1,
                                  a1: 2 * (k * k - 1) / a0,
                                  a2: (1 - k / q + k * k) / a0)
    }
}

// MARK: - Loudness (LUFS)

/// วัดความดังตาม ITU-R BS.1770 / EBU R128
/// - Momentary: หน้าต่าง 400 ms · Short-term: 3 s (ใช้เท่าที่มีจนครบ) · Integrated: gating (−70 LUFS สัมบูรณ์ และ −10 LU สัมพัทธ์)
/// - ช่อง 1–2 น้ำหนัก 1.0 (mono = ช่องเดียว)
struct LoudnessMeter {
    static let silence = -200.0

    private(set) var momentary = silence
    private(set) var shortTerm = silence
    private(set) var integrated = silence

    private let sampleRate: Double
    private let subBlockSize: Int                  // 100 ms
    private var shelf = [BiquadFilter](repeating: BiquadFilter(), count: 2)
    private var highPass = [BiquadFilter](repeating: BiquadFilter(), count: 2)
    private var subSum = [0.0, 0.0]
    private var subCount = 0
    private var history = [Double](repeating: 0, count: 30)
    private var historyCount = 0
    private var historyPos = 0
    private static let binCount = 751              // −70 … +5 LUFS ทีละ 0.1
    private var binCounts = [Int](repeating: 0, count: binCount)
    private var binEnergy = [Double](repeating: 0, count: binCount)

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        subBlockSize = max(Int(sampleRate * 0.1), 1)
        let s = KWeighting.shelf(sampleRate: sampleRate)
        let h = KWeighting.highPass(sampleRate: sampleRate)
        for c in 0..<2 { shelf[c].set(s); highPass[c].set(h) }
    }

    static func loudness(ofEnergy energy: Double) -> Double {
        energy > 0 ? -0.691 + 10 * log10(energy) : silence
    }

    /// ล้างค่า integrated/short-term/momentary ทั้งหมด
    mutating func reset() {
        self = LoudnessMeter(sampleRate: sampleRate)
    }

    mutating func process(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, frames: Int) {
        for i in 0..<frames {
            let y0 = highPass[0].process(shelf[0].process(Double(left[i])))
            subSum[0] += y0 * y0
            if let right {
                let y1 = highPass[1].process(shelf[1].process(Double(right[i])))
                subSum[1] += y1 * y1
            }
            subCount += 1
            if subCount == subBlockSize { finishSubBlock() }
        }
    }

    private func meanEnergy(last n: Int) -> Double {
        var sum = 0.0
        for j in 0..<n { sum += history[(historyPos - 1 - j + 60) % 30] }
        return sum / Double(n)
    }

    private mutating func finishSubBlock() {
        let energy = (subSum[0] + subSum[1]) / Double(subBlockSize)
        subSum[0] = 0; subSum[1] = 0; subCount = 0

        history[historyPos] = energy
        historyPos = (historyPos + 1) % 30
        historyCount = min(historyCount + 1, 30)
        guard historyCount >= 4 else { return }

        let blockEnergy = meanEnergy(last: 4)
        momentary = Self.loudness(ofEnergy: blockEnergy)
        shortTerm = Self.loudness(ofEnergy: meanEnergy(last: historyCount))

        // gating แบบ histogram: เก็บเฉพาะ block ที่ผ่าน absolute gate (−70 LUFS)
        if momentary >= -70 {
            let bin = min(max(Int(floor((momentary + 70) * 10)), 0), Self.binCount - 1)
            binCounts[bin] += 1
            binEnergy[bin] += blockEnergy
            updateIntegrated()
        }
    }

    private mutating func updateIntegrated() {
        var totalCount = 0
        var totalEnergy = 0.0
        for b in 0..<Self.binCount { totalCount += binCounts[b]; totalEnergy += binEnergy[b] }
        guard totalCount > 0 else { return }

        // relative gate = loudness เฉลี่ย (หลัง absolute gate) − 10 LU
        let relativeGate = Self.loudness(ofEnergy: totalEnergy / Double(totalCount)) - 10
        let firstBin = min(max(Int(ceil((relativeGate + 70) * 10)), 0), Self.binCount - 1)
        var count = 0
        var energy = 0.0
        for b in firstBin..<Self.binCount { count += binCounts[b]; energy += binEnergy[b] }
        if count > 0 { integrated = Self.loudness(ofEnergy: energy / Double(count)) }
    }
}

// MARK: - True-peak

/// ตรวจ true-peak (inter-sample peak) ด้วย oversampling 4× แบบ polyphase (windowed-sinc 48 tap, Blackman)
/// ความคลาดเคลื่อนปกติ < 0.2 dB สำหรับสัญญาณเพลง
struct TruePeakDetector {
    private static let factor = 4
    private static let tapsPerPhase = 12
    private static let coefficients: [Float] = {
        let length = factor * tapsPerPhase
        let center = Double(length - 1) / 2
        return (0..<length).map { n in
            let x = (Double(n) - center) / Double(factor)
            let sinc = x == 0 ? 1.0 : sin(Double.pi * x) / (Double.pi * x)
            let w = 0.42 - 0.5 * cos(2 * Double.pi * Double(n) / Double(length - 1))
                + 0.08 * cos(4 * Double.pi * Double(n) / Double(length - 1))
            return Float(sinc * w)             // ผลรวมแต่ละ phase ≈ 1 (gain หน่วย)
        }
    }()

    private var ring = [Float](repeating: 0, count: 16)
    private var writeIndex = 0

    mutating func reset() {
        for i in 0..<ring.count { ring[i] = 0 }
        writeIndex = 0
    }

    /// คืนค่าสัมบูรณ์สูงสุดของสัญญาณที่ oversample แล้ว (เชิงเส้น)
    mutating func process(_ x: UnsafePointer<Float>, frames: Int) -> Float {
        var peak: Float = 0
        let h = Self.coefficients
        for n in 0..<frames {
            ring[writeIndex] = x[n]
            for p in 0..<Self.factor {
                var y: Float = 0
                for k in 0..<Self.tapsPerPhase {
                    y += h[p + Self.factor * k] * ring[(writeIndex - k) & 15]
                }
                peak = max(peak, abs(y))
            }
            writeIndex = (writeIndex + 1) & 15
        }
        return peak
    }
}

// MARK: - รวมเครื่องวัดระดับ

struct LevelReading {
    var peakL = LevelMath.floorDB, peakR = LevelMath.floorDB          // sample peak (dBFS) ลดลงช้า ๆ
    var holdL = LevelMath.floorDB, holdR = LevelMath.floorDB          // peak hold 1.5 วินาที
    var rmsL = LevelMath.floorDB, rmsR = LevelMath.floorDB            // RMS หน้าต่าง ~300 ms (dBFS)
    var truePeak = LevelMath.floorDB                                  // true-peak ล่าสุด (dBTP)
    var truePeakMax = LevelMath.floorDB                               // สูงสุดตั้งแต่รีเซ็ต
    var correlation: Float = 0                                        // −1 … +1
    var clipped = false
    var momentary = LoudnessMeter.silence
    var shortTerm = LoudnessMeter.silence
    var integrated = LoudnessMeter.silence
}

/// Peak / RMS / True-peak / Correlation / LUFS — เรียกทีละ block จาก tap
final class LevelMeter {
    private(set) var sampleRate: Double
    private var loudness: LoudnessMeter
    private var truePeakL = TruePeakDetector()
    private var truePeakR = TruePeakDetector()

    private var peakDBL = LevelMath.floorDB, peakDBR = LevelMath.floorDB
    private var holdDBL = LevelMath.floorDB, holdDBR = LevelMath.floorDB
    private var holdAgeL: Float = 0, holdAgeR: Float = 0
    private var msL = 0.0, msR = 0.0
    private var truePeakDB = LevelMath.floorDB
    private var truePeakMaxDB = LevelMath.floorDB
    private var correlation: Float = 0
    private var clipped = false

    private static let peakDecayDBPerSecond: Float = 24
    private static let holdSeconds: Float = 1.5

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        loudness = LoudnessMeter(sampleRate: sampleRate)
    }

    func resetPeaks() {
        peakDBL = LevelMath.floorDB; peakDBR = LevelMath.floorDB
        holdDBL = LevelMath.floorDB; holdDBR = LevelMath.floorDB
        truePeakDB = LevelMath.floorDB; truePeakMaxDB = LevelMath.floorDB
        clipped = false
    }

    func resetLoudness() { loudness.reset() }

    func process(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, frames: Int) {
        guard frames > 0 else { return }
        let dt = Float(Double(frames) / sampleRate)
        let r = right ?? left                                   // mono: แสดงสองช่องเหมือนกัน

        var peakL: Float = 0, peakR: Float = 0
        var sumL = 0.0, sumR = 0.0, sumLR = 0.0
        for i in 0..<frames {
            let l = left[i], rr = r[i]
            peakL = max(peakL, abs(l)); peakR = max(peakR, abs(rr))
            sumL += Double(l) * Double(l)
            sumR += Double(rr) * Double(rr)
            sumLR += Double(l) * Double(rr)
        }

        // Peak (ลดลงช้า ๆ) + hold
        let decay = Self.peakDecayDBPerSecond * dt
        let blockL = LevelMath.db(peakL), blockR = LevelMath.db(peakR)
        peakDBL = max(blockL, peakDBL - decay)
        peakDBR = max(blockR, peakDBR - decay)
        updateHold(&holdDBL, &holdAgeL, block: blockL, peak: peakDBL, decay: decay, dt: dt)
        updateHold(&holdDBR, &holdAgeR, block: blockR, peak: peakDBR, decay: decay, dt: dt)
        if peakL >= 0.9999 || peakR >= 0.9999 { clipped = true }

        // RMS (exponential window ~300 ms)
        let a = exp(-Double(dt) / 0.3)
        msL = msL * a + (sumL / Double(frames)) * (1 - a)
        msR = msR * a + (sumR / Double(frames)) * (1 - a)

        // Correlation (−1 … +1) ปรับให้นิ่งเล็กน้อย
        let denom = (sumL * sumR).squareRoot()
        if denom > 1e-12 {
            let c = Float(sumLR / denom)
            correlation += (c - correlation) * 0.3
        } else {
            correlation += (0 - correlation) * 0.1
        }

        // True-peak
        var tp = truePeakL.process(left, frames: frames)
        if right != nil { tp = max(tp, truePeakR.process(r, frames: frames)) }
        truePeakDB = max(LevelMath.db(tp), truePeakDB - decay)
        truePeakMaxDB = max(truePeakMaxDB, LevelMath.db(tp))

        loudness.process(left: left, right: right, frames: frames)
    }

    private func updateHold(_ hold: inout Float, _ age: inout Float, block: Float, peak: Float,
                            decay: Float, dt: Float) {
        if block >= hold {
            hold = block
            age = 0
        } else {
            age += dt
            if age > Self.holdSeconds { hold = max(peak, hold - decay) }
        }
    }

    var reading: LevelReading {
        var r = LevelReading()
        r.peakL = peakDBL; r.peakR = peakDBR
        r.holdL = holdDBL; r.holdR = holdDBR
        r.rmsL = Float(10 * log10(max(msL, 1e-12))).clamped(to: LevelMath.floorDB...0)
        r.rmsR = Float(10 * log10(max(msR, 1e-12))).clamped(to: LevelMath.floorDB...0)
        r.truePeak = truePeakDB
        r.truePeakMax = truePeakMaxDB
        r.correlation = correlation
        r.clipped = clipped
        r.momentary = loudness.momentary
        r.shortTerm = loudness.shortTerm
        r.integrated = loudness.integrated
        return r
    }
}

extension Float {
    func clamped(to range: ClosedRange<Float>) -> Float { min(max(self, range.lowerBound), range.upperBound) }
}
