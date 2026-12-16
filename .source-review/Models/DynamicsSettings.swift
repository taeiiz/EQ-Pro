import Foundation

private func clampF(_ v: Float, _ lo: Float, _ hi: Float, fallback: Float) -> Float {
    v.isFinite ? min(max(v, lo), hi) : fallback
}

/// Gate / Downward expander
struct GateSettings: Codable, Equatable {
    var isEnabled = false
    var thresholdDB: Float = -50     // -80...0
    var ratio: Float = 4             // 1...20 (ค่าสูง ≈ gate)
    var attackMS: Float = 1          // 0.1...100
    var holdMS: Float = 50           // 0...500
    var releaseMS: Float = 150       // 5...2000
    var rangeDB: Float = 40          // 0...80 (ลดสูงสุด)

    func clamped() -> GateSettings {
        var s = self
        s.thresholdDB = clampF(thresholdDB, -80, 0, fallback: -50)
        s.ratio = clampF(ratio, 1, 20, fallback: 4)
        s.attackMS = clampF(attackMS, 0.1, 100, fallback: 1)
        s.holdMS = clampF(holdMS, 0, 500, fallback: 50)
        s.releaseMS = clampF(releaseMS, 5, 2000, fallback: 150)
        s.rangeDB = clampF(rangeDB, 0, 80, fallback: 40)
        return s
    }
}

/// De-esser (ลดเฉพาะย่านเสียงเสียดแทรกรอบ frequency)
struct DeEsserSettings: Codable, Equatable {
    var isEnabled = false
    var frequencyHz: Float = 6_500   // 2000...12000
    var thresholdDB: Float = -30     // -60...0
    var ratio: Float = 4             // 1...20

    func clamped() -> DeEsserSettings {
        var s = self
        s.frequencyHz = clampF(frequencyHz, 2_000, 12_000, fallback: 6_500)
        s.thresholdDB = clampF(thresholdDB, -60, 0, fallback: -30)
        s.ratio = clampF(ratio, 1, 20, fallback: 4)
        return s
    }
}

struct CompressorSettings: Codable, Equatable {
    var isEnabled = false
    var thresholdDB: Float = -18     // -60...0
    var ratio: Float = 4             // 1...20
    var attackMS: Float = 10         // 0.1...200
    var releaseMS: Float = 100       // 5...2000
    var kneeDB: Float = 6            // 0...24
    var makeupDB: Float = 0          // 0...24
    var useRMS = false               // false = peak

    func clamped() -> CompressorSettings {
        var s = self
        s.thresholdDB = clampF(thresholdDB, -60, 0, fallback: -18)
        s.ratio = clampF(ratio, 1, 20, fallback: 4)
        s.attackMS = clampF(attackMS, 0.1, 200, fallback: 10)
        s.releaseMS = clampF(releaseMS, 5, 2000, fallback: 100)
        s.kneeDB = clampF(kneeDB, 0, 24, fallback: 6)
        s.makeupDB = clampF(makeupDB, 0, 24, fallback: 0)
        return s
    }
}

struct BandDynamicsSettings: Codable, Equatable {
    var thresholdDB: Float = -24     // -60...0
    var ratio: Float = 3             // 1...20
    var attackMS: Float = 15         // 0.5...200
    var releaseMS: Float = 150       // 5...2000
    var makeupDB: Float = 0          // -12...12
    var isBypassed = false

    func clamped() -> BandDynamicsSettings {
        var s = self
        s.thresholdDB = clampF(thresholdDB, -60, 0, fallback: -24)
        s.ratio = clampF(ratio, 1, 20, fallback: 3)
        s.attackMS = clampF(attackMS, 0.5, 200, fallback: 15)
        s.releaseMS = clampF(releaseMS, 5, 2000, fallback: 150)
        s.makeupDB = clampF(makeupDB, -12, 12, fallback: 0)
        return s
    }
}

/// Multiband compressor 3–5 ย่าน (LR4 crossover)
struct MultibandSettings: Codable, Equatable {
    var isEnabled = false
    var bandCount = 3
    /// crossover 4 ค่า (ใช้ bandCount−1 ค่าแรก) เรียงจากต่ำไปสูง
    var crossovers: [Float] = MultibandSettings.defaultCrossovers(bandCount: 3)
    /// 5 ช่องเสมอ (ใช้ bandCount ช่องแรก)
    var bands: [BandDynamicsSettings] = Array(repeating: BandDynamicsSettings(), count: 5)

    static let crossoverRange: ClosedRange<Float> = 40...16_000

    static func defaultCrossovers(bandCount: Int) -> [Float] {
        switch bandCount {
        case 3: return [200, 2_500, 6_000, 10_000]
        case 4: return [150, 800, 4_000, 10_000]
        default: return [100, 500, 2_000, 7_000]
        }
    }

    func clamped() -> MultibandSettings {
        var s = self
        s.bandCount = min(max(bandCount, 3), 5)
        var xo = crossovers
        while xo.count < 4 { xo.append(MultibandSettings.defaultCrossovers(bandCount: s.bandCount)[xo.count]) }
        xo = Array(xo.prefix(4))
        // เรียงจากต่ำไปสูงและเว้นระยะอย่างน้อย ~1.2 เท่า (กัน crossover ซ้อนกัน)
        var prev: Float = 0
        for i in 0..<(s.bandCount - 1) {
            var f = clampF(xo[i], Self.crossoverRange.lowerBound, Self.crossoverRange.upperBound, fallback: 1_000)
            if f < prev * 1.2 { f = min(prev * 1.2, Self.crossoverRange.upperBound) }
            xo[i] = f
            prev = f
        }
        s.crossovers = xo
        var b = bands.map { $0.clamped() }
        while b.count < 5 { b.append(BandDynamicsSettings()) }
        s.bands = Array(b.prefix(5))
        return s
    }
}

struct DynamicsSettings: Codable, Equatable {
    var isBypassed = false
    var gate = GateSettings()
    var deesser = DeEsserSettings()
    var compressor = CompressorSettings()
    var multiband = MultibandSettings()

    func clamped() -> DynamicsSettings {
        var s = self
        s.gate = gate.clamped()
        s.deesser = deesser.clamped()
        s.compressor = compressor.clamped()
        s.multiband = multiband.clamped()
        return s
    }
}

/// Limiter ท้ายสาย
struct LimiterSettings: Codable, Equatable {
    var isEnabled = true
    var ceilingDB: Float = -1        // -12...0 dBFS
    var releaseMS: Float = 80        // 10...1000

    func clamped() -> LimiterSettings {
        var s = self
        s.ceilingDB = clampF(ceilingDB, -12, 0, fallback: -1)
        s.releaseMS = clampF(releaseMS, 10, 1000, fallback: 80)
        return s
    }
}
