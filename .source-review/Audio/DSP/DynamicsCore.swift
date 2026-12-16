import Foundation

/// พารามิเตอร์ของ DynamicsCore แบบ POD (ไม่มี array/class) คัดลอกใน audio thread ได้โดยไม่ allocate
/// ค่าเวลาถูกแปลงเป็น coefficient ไว้ล่วงหน้าที่ main thread (ดู `make`)
struct BandParams {
    var thresholdDB: Float = -24
    var ratio: Float = 3
    var makeupDB: Float = 0
    var attackCoef: Float = 0
    var releaseCoef: Float = 0
    var bypass = false
}

struct DynamicsParams {
    var bypass = false

    var gateOn = false
    var gateThresholdDB: Float = -50
    var gateRatio: Float = 4
    var gateRangeDB: Float = 40
    var gateAttackCoef: Float = 0
    var gateReleaseCoef: Float = 0
    var gateHoldSamples = 0

    var deessOn = false
    var deessFrequency: Float = 6_500
    var deessThresholdDB: Float = -30
    var deessRatio: Float = 4
    var deessAttackCoef: Float = 0
    var deessReleaseCoef: Float = 0

    var compOn = false
    var compThresholdDB: Float = -18
    var compRatio: Float = 4
    var compKneeDB: Float = 6
    var compMakeupDB: Float = 0
    var compAttackCoef: Float = 0
    var compReleaseCoef: Float = 0
    var compRMS = false
    var rmsCoef: Float = 0

    var mbOn = false
    var mbBandCount = 3
    var mbCrossovers: (Float, Float, Float, Float) = (200, 2_500, 6_000, 10_000)
    var mb0 = BandParams()
    var mb1 = BandParams()
    var mb2 = BandParams()
    var mb3 = BandParams()
    var mb4 = BandParams()

    static let neutral = DynamicsParams()

    @inline(__always)
    func band(_ i: Int) -> BandParams {
        switch i {
        case 0: return mb0
        case 1: return mb1
        case 2: return mb2
        case 3: return mb3
        default: return mb4
        }
    }

    /// แปลง Settings (ฝั่ง UI) → Params (ฝั่ง audio) ที่ sample rate หนึ่ง ๆ — เรียกจาก main thread
    static func make(from settings: DynamicsSettings, sampleRate: Double) -> DynamicsParams {
        let s = settings.clamped()
        func coef(_ ms: Float) -> Float { DynamicsMath.smoothingCoefficient(ms: ms, sampleRate: sampleRate) }
        func band(_ b: BandDynamicsSettings) -> BandParams {
            BandParams(thresholdDB: b.thresholdDB, ratio: b.ratio, makeupDB: b.makeupDB,
                       attackCoef: coef(b.attackMS), releaseCoef: coef(b.releaseMS), bypass: b.isBypassed)
        }

        var p = DynamicsParams()
        p.bypass = s.isBypassed

        p.gateOn = s.gate.isEnabled
        p.gateThresholdDB = s.gate.thresholdDB
        p.gateRatio = s.gate.ratio
        p.gateRangeDB = s.gate.rangeDB
        p.gateAttackCoef = coef(s.gate.attackMS)
        p.gateReleaseCoef = coef(s.gate.releaseMS)
        p.gateHoldSamples = Int(Double(s.gate.holdMS) * 0.001 * sampleRate)

        p.deessOn = s.deesser.isEnabled
        p.deessFrequency = s.deesser.frequencyHz
        p.deessThresholdDB = s.deesser.thresholdDB
        p.deessRatio = s.deesser.ratio
        p.deessAttackCoef = coef(1)       // 1 ms
        p.deessReleaseCoef = coef(50)     // 50 ms

        p.compOn = s.compressor.isEnabled
        p.compThresholdDB = s.compressor.thresholdDB
        p.compRatio = s.compressor.ratio
        p.compKneeDB = s.compressor.kneeDB
        p.compMakeupDB = s.compressor.makeupDB
        p.compAttackCoef = coef(s.compressor.attackMS)
        p.compReleaseCoef = coef(s.compressor.releaseMS)
        p.compRMS = s.compressor.useRMS
        p.rmsCoef = coef(10)              // หน้าต่าง RMS ~10 ms

        p.mbOn = s.multiband.isEnabled
        p.mbBandCount = s.multiband.bandCount
        let x = s.multiband.crossovers
        p.mbCrossovers = (x[0], x[1], x[2], x[3])
        p.mb0 = band(s.multiband.bands[0])
        p.mb1 = band(s.multiband.bands[1])
        p.mb2 = band(s.multiband.bands[2])
        p.mb3 = band(s.multiband.bands[3])
        p.mb4 = band(s.multiband.bands[4])
        return p
    }
}

/// แกน DSP ของ Dynamics: Gate → De-esser → Compressor → Multiband (ทุกตัว stereo-linked)
/// ใช้ได้ทั้งใน AudioUnit และเทสต์ offline ไม่ allocate ใน `process`
final class DynamicsCore {
    static let maxChannels = 8
    /// 0 gate, 1 de-esser, 2 compressor, 3...7 multiband band 0...4
    static let meterCount = 8
    private static let meterDecayDBPerSecond: Float = 60

    /// ค่า gain reduction (dB, บวก) ของแต่ละส่วน อ่านได้จาก thread อื่นเพื่อวาดมิเตอร์
    let meters: UnsafeMutablePointer<Float>

    private var params = DynamicsParams()
    private var sampleRate = 48_000.0
    private var forceFilterRefresh = true

    private var gateSmoother = GainSmoother()
    private var gateHold = 0
    private var deessSmoother = GainSmoother()
    private var compSmoother = GainSmoother()
    private var rmsState: Float = 0
    private let mbSmoothers: UnsafeMutablePointer<GainSmoother>
    private let splitter = MultibandSplitter()
    private let deessFilters: UnsafeMutablePointer<BiquadFilter>
    private var lastDeessFrequency: Float = -1

    private let xs: UnsafeMutablePointer<Float>
    private let sidechain: UnsafeMutablePointer<Double>
    private let bandBuf: UnsafeMutablePointer<Double>
    private let bandGain: UnsafeMutablePointer<Float>

    init() {
        meters = .allocate(capacity: Self.meterCount)
        meters.initialize(repeating: 0, count: Self.meterCount)
        mbSmoothers = .allocate(capacity: 5)
        mbSmoothers.initialize(repeating: GainSmoother(), count: 5)
        deessFilters = .allocate(capacity: Self.maxChannels)
        deessFilters.initialize(repeating: BiquadFilter(), count: Self.maxChannels)
        xs = .allocate(capacity: Self.maxChannels)
        xs.initialize(repeating: 0, count: Self.maxChannels)
        sidechain = .allocate(capacity: Self.maxChannels)
        sidechain.initialize(repeating: 0, count: Self.maxChannels)
        bandBuf = .allocate(capacity: Self.maxChannels * 5)
        bandBuf.initialize(repeating: 0, count: Self.maxChannels * 5)
        bandGain = .allocate(capacity: 5)
        bandGain.initialize(repeating: 1, count: 5)
    }

    deinit {
        meters.deallocate()
        mbSmoothers.deallocate()
        deessFilters.deallocate()
        xs.deallocate()
        sidechain.deallocate()
        bandBuf.deallocate()
        bandGain.deallocate()
    }

    /// เรียกนอก render thread ตอนเริ่ม/เปลี่ยน sample rate
    func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        forceFilterRefresh = true
        reset()
    }

    func reset() {
        gateSmoother.reset(); gateHold = 0
        deessSmoother.reset(); compSmoother.reset(); rmsState = 0
        for i in 0..<5 { mbSmoothers[i].reset() }
        for c in 0..<Self.maxChannels { deessFilters[c].reset() }
        splitter.resetState()
        for i in 0..<Self.meterCount { meters[i] = 0 }
    }

    /// รับพารามิเตอร์ใหม่ (เรียกใน audio thread ได้: ไม่ allocate)
    func apply(_ p: DynamicsParams) {
        params = p
        if p.deessOn && (forceFilterRefresh || p.deessFrequency != lastDeessFrequency) {
            let c = BiquadMath.coefficients(type: .bandPass, frequency: Double(p.deessFrequency),
                                            gainDB: 0, q: 1.2, sampleRate: sampleRate)
            for ch in 0..<Self.maxChannels { deessFilters[ch].set(c) }
            lastDeessFrequency = p.deessFrequency
        }
        if p.mbOn {
            splitter.configure(bandCount: p.mbBandCount, crossovers: p.mbCrossovers, sampleRate: sampleRate)
        }
        forceFilterRefresh = false
    }

    // MARK: - Process

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        let p = params
        let ch = min(channelCount, Self.maxChannels)
        guard ch > 0, frames > 0 else { return }

        let active = !p.bypass && (p.gateOn || p.deessOn || p.compOn || p.mbOn)
        let decay = Float(frames) / Float(sampleRate) * Self.meterDecayDBPerSecond
        guard active else {
            for i in 0..<Self.meterCount { meters[i] = max(meters[i] - decay, 0) }
            return
        }

        var gateMax: Float = 0, deessMax: Float = 0, compMax: Float = 0
        let bandCount = p.mbBandCount
        var mbMax0: Float = 0, mbMax1: Float = 0, mbMax2: Float = 0, mbMax3: Float = 0, mbMax4: Float = 0

        for i in 0..<frames {
            for c in 0..<ch { xs[c] = channels[c][i] }

            // ---- Gate / Expander ----
            if p.gateOn {
                var level: Float = 0
                for c in 0..<ch { level = max(level, abs(xs[c])) }
                let levelDB = DynamicsMath.linearToDB(level)
                var target: Float = 0
                if levelDB >= p.gateThresholdDB {
                    gateHold = p.gateHoldSamples
                } else if gateHold > 0 {
                    gateHold -= 1
                } else {
                    target = DynamicsMath.expanderReductionDB(levelDB: levelDB, thresholdDB: p.gateThresholdDB,
                                                              ratio: p.gateRatio, rangeDB: p.gateRangeDB)
                }
                // ปิด gate (reduction เพิ่ม) = release, เปิด (reduction ลด) = attack
                let red = gateSmoother.step(target: target, attack: p.gateReleaseCoef, release: p.gateAttackCoef)
                let g = DynamicsMath.dbToLinear(-red)
                for c in 0..<ch { xs[c] *= g }
                gateMax = max(gateMax, red)
            }

            // ---- De-esser: ลดเฉพาะย่านรอบ frequency ----
            if p.deessOn {
                var sc: Float = 0
                for c in 0..<ch {
                    let b = deessFilters[c].process(Double(xs[c]))
                    sidechain[c] = b
                    sc = max(sc, abs(Float(b)))
                }
                let target = max(0, (DynamicsMath.linearToDB(sc) - p.deessThresholdDB) * (1 - 1 / max(p.deessRatio, 1)))
                let red = deessSmoother.step(target: target, attack: p.deessAttackCoef, release: p.deessReleaseCoef)
                let cut = 1 - DynamicsMath.dbToLinear(-red)
                for c in 0..<ch { xs[c] -= Float(sidechain[c]) * cut }
                deessMax = max(deessMax, red)
            }

            // ---- Compressor ----
            if p.compOn {
                var level: Float = 0
                for c in 0..<ch { level = max(level, abs(xs[c])) }
                var detected = level
                if p.compRMS {
                    rmsState = p.rmsCoef * rmsState + (1 - p.rmsCoef) * level * level
                    detected = rmsState.squareRoot()
                }
                let target = DynamicsMath.compressorReductionDB(levelDB: DynamicsMath.linearToDB(detected),
                                                                thresholdDB: p.compThresholdDB,
                                                                ratio: p.compRatio, kneeDB: p.compKneeDB)
                let red = compSmoother.step(target: target, attack: p.compAttackCoef, release: p.compReleaseCoef)
                let g = DynamicsMath.dbToLinear(-red + p.compMakeupDB)
                for c in 0..<ch { xs[c] *= g }
                compMax = max(compMax, red)
            }

            // ---- Multiband ----
            if p.mbOn {
                for c in 0..<ch {
                    splitter.split(channel: c, input: Double(xs[c]), bands: bandBuf + c * 5)
                }
                for b in 0..<bandCount {
                    let bp = p.band(b)
                    var level: Float = 0
                    for c in 0..<ch { level = max(level, abs(Float(bandBuf[c * 5 + b]))) }
                    let target = bp.bypass ? 0 : DynamicsMath.compressorReductionDB(
                        levelDB: DynamicsMath.linearToDB(level), thresholdDB: bp.thresholdDB,
                        ratio: bp.ratio, kneeDB: 4)
                    let red = mbSmoothers[b].step(target: target, attack: bp.attackCoef, release: bp.releaseCoef)
                    bandGain[b] = DynamicsMath.dbToLinear(-red + (bp.bypass ? 0 : bp.makeupDB))
                    switch b {
                    case 0: mbMax0 = max(mbMax0, red)
                    case 1: mbMax1 = max(mbMax1, red)
                    case 2: mbMax2 = max(mbMax2, red)
                    case 3: mbMax3 = max(mbMax3, red)
                    default: mbMax4 = max(mbMax4, red)
                    }
                }
                for c in 0..<ch {
                    var sum = 0.0
                    for b in 0..<bandCount { sum += bandBuf[c * 5 + b] * Double(bandGain[b]) }
                    xs[c] = Float(sum)
                }
            }

            for c in 0..<ch { channels[c][i] = xs[c] }
        }

        // กัน denormal ของฟิลเตอร์
        if p.deessOn { for c in 0..<Self.maxChannels { deessFilters[c].flushDenormals() } }
        if p.mbOn { splitter.flushDenormals() }

        // มิเตอร์: ค่าสูงสุดใน block แล้วค่อย ๆ ลดลง
        meters[0] = max(gateMax, meters[0] - decay)
        meters[1] = max(deessMax, meters[1] - decay)
        meters[2] = max(compMax, meters[2] - decay)
        meters[3] = max(mbMax0, meters[3] - decay)
        meters[4] = max(mbMax1, meters[4] - decay)
        meters[5] = max(mbMax2, meters[5] - decay)
        meters[6] = max(mbMax3, meters[6] - decay)
        meters[7] = max(mbMax4, meters[7] - decay)
    }
}
