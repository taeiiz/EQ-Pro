import Foundation

private func clampValue(_ v: Float, _ lo: Float, _ hi: Float, fallback: Float) -> Float {
    v.isFinite ? min(max(v, lo), hi) : fallback
}

/// โมดูลเอฟเฟกต์ใน EffectsCore (ค่า rawValue = ตำแหน่งตามลำดับเริ่มต้น)
enum EffectModuleID: Int, CaseIterable, Identifiable {
    case bass, stereo, crossfeed, chorus, flanger, phaser, delay, reverb

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .bass: return "Bass Enhancer"
        case .stereo: return "Stereo / Mid-Side"
        case .crossfeed: return "Crossfeed"
        case .chorus: return "Chorus"
        case .flanger: return "Flanger"
        case .phaser: return "Phaser"
        case .delay: return "Delay / Echo"
        case .reverb: return "Reverb"
        }
    }
}

/// Bass enhancer / harmonic exciter
struct BassEnhancerSettings: Codable, Hashable {
    var isEnabled = false
    var frequencyHz: Float = 80      // 40...200
    var drive: Float = 0.5           // 0...1
    var amount: Float = 0.5          // 0...1

    func clamped() -> BassEnhancerSettings {
        var s = self
        s.frequencyHz = clampValue(frequencyHz, 40, 200, fallback: 80)
        s.drive = clampValue(drive, 0, 1, fallback: 0.5)
        s.amount = clampValue(amount, 0, 1, fallback: 0.5)
        return s
    }
}

/// Stereo widener + Mid/Side
struct StereoToolsSettings: Codable, Hashable {
    var isEnabled = false
    var widthPercent: Float = 100    // 0 (mono) ... 200
    var midGainDB: Float = 0         // -12...12
    var sideGainDB: Float = 0        // -12...12

    func clamped() -> StereoToolsSettings {
        var s = self
        s.widthPercent = clampValue(widthPercent, 0, 200, fallback: 100)
        s.midGainDB = clampValue(midGainDB, -12, 12, fallback: 0)
        s.sideGainDB = clampValue(sideGainDB, -12, 12, fallback: 0)
        return s
    }
}

/// Crossfeed สำหรับหูฟัง
struct CrossfeedSettings: Codable, Hashable {
    var isEnabled = false
    var cutoffHz: Float = 700        // 300...1500
    var feedDB: Float = -6           // -15...0

    func clamped() -> CrossfeedSettings {
        var s = self
        s.cutoffHz = clampValue(cutoffHz, 300, 1_500, fallback: 700)
        s.feedDB = clampValue(feedDB, -15, 0, fallback: -6)
        return s
    }
}

struct ChorusSettings: Codable, Hashable {
    var isEnabled = false
    var rateHz: Float = 0.8          // 0.05...5
    var delayMS: Float = 20          // 10...40
    var depthMS: Float = 3           // 0...10
    var mix: Float = 0.5             // 0...1

    func clamped() -> ChorusSettings {
        var s = self
        s.rateHz = clampValue(rateHz, 0.05, 5, fallback: 0.8)
        s.delayMS = clampValue(delayMS, 10, 40, fallback: 20)
        s.depthMS = clampValue(depthMS, 0, 10, fallback: 3)
        s.mix = clampValue(mix, 0, 1, fallback: 0.5)
        return s
    }
}

struct FlangerSettings: Codable, Hashable {
    var isEnabled = false
    var rateHz: Float = 0.25         // 0.05...5
    var delayMS: Float = 3           // 0.5...10
    var depthMS: Float = 2           // 0...5
    var feedback: Float = 0.5        // -0.95...0.95
    var mix: Float = 0.5             // 0...1

    func clamped() -> FlangerSettings {
        var s = self
        s.rateHz = clampValue(rateHz, 0.05, 5, fallback: 0.25)
        s.delayMS = clampValue(delayMS, 0.5, 10, fallback: 3)
        s.depthMS = clampValue(depthMS, 0, 5, fallback: 2)
        s.feedback = clampValue(feedback, -0.95, 0.95, fallback: 0.5)
        s.mix = clampValue(mix, 0, 1, fallback: 0.5)
        return s
    }
}

struct PhaserSettings: Codable, Hashable {
    var isEnabled = false
    var rateHz: Float = 0.5          // 0.05...5
    var depth: Float = 0.7           // 0...1
    var centerHz: Float = 700        // 100...4000
    var feedback: Float = 0.4        // -0.9...0.9
    var mix: Float = 0.5             // 0...1

    func clamped() -> PhaserSettings {
        var s = self
        s.rateHz = clampValue(rateHz, 0.05, 5, fallback: 0.5)
        s.depth = clampValue(depth, 0, 1, fallback: 0.7)
        s.centerHz = clampValue(centerHz, 100, 4_000, fallback: 700)
        s.feedback = clampValue(feedback, -0.9, 0.9, fallback: 0.4)
        s.mix = clampValue(mix, 0, 1, fallback: 0.5)
        return s
    }
}

struct DelaySettings: Codable, Hashable {
    var isEnabled = false
    var timeMS: Float = 350          // 1...2000
    var feedback: Float = 0.35       // 0...0.95
    var lowpassHz: Float = 5_000     // 500...16000 (ใน feedback)
    var mix: Float = 0.3             // 0...1

    func clamped() -> DelaySettings {
        var s = self
        s.timeMS = clampValue(timeMS, 1, 2_000, fallback: 350)
        s.feedback = clampValue(feedback, 0, 0.95, fallback: 0.35)
        s.lowpassHz = clampValue(lowpassHz, 500, 16_000, fallback: 5_000)
        s.mix = clampValue(mix, 0, 1, fallback: 0.3)
        return s
    }
}

struct ReverbSettings: Codable, Hashable {
    var isEnabled = false
    var roomSize: Float = 0.5        // 0...1
    var damping: Float = 0.5         // 0...1
    var preDelayMS: Float = 20       // 0...200
    var mix: Float = 0.25            // 0...1

    func clamped() -> ReverbSettings {
        var s = self
        s.roomSize = clampValue(roomSize, 0, 1, fallback: 0.5)
        s.damping = clampValue(damping, 0, 1, fallback: 0.5)
        s.preDelayMS = clampValue(preDelayMS, 0, 200, fallback: 20)
        s.mix = clampValue(mix, 0, 1, fallback: 0.25)
        return s
    }
}

/// Pitch shift / Time-stretch (AVAudioUnitTimePitch)
struct TimePitchSettings: Codable, Hashable {
    var isEnabled = false
    var rate: Float = 1              // 0.5...2
    var pitchCents: Float = 0        // -2400...2400

    func clamped() -> TimePitchSettings {
        var s = self
        s.rate = clampValue(rate, 0.5, 2, fallback: 1)
        s.pitchCents = clampValue(pitchCents, -2_400, 2_400, fallback: 0)
        return s
    }

    /// ค่ากลาง (ไม่ทำอะไร) → ข้ามหน่วยประมวลผลได้
    var isNeutral: Bool { rate == 1 && pitchCents == 0 }
}

struct EffectsSettings: Codable, Hashable {
    var bass = BassEnhancerSettings()
    var stereo = StereoToolsSettings()
    var crossfeed = CrossfeedSettings()
    var chorus = ChorusSettings()
    var flanger = FlangerSettings()
    var phaser = PhaserSettings()
    var delay = DelaySettings()
    var reverb = ReverbSettings()
    var timePitch = TimePitchSettings()
    /// ลำดับการประมวลผลของโมดูล (ค่า EffectModuleID.rawValue ครบ 8 ตัว ไม่ซ้ำ)
    var order: [Int] = EffectsSettings.defaultOrder

    static let defaultOrder = Array(0..<EffectModuleID.allCases.count)

    /// ลำดับที่ใช้ได้เสมอ: ถ้าไม่ใช่การสลับที่สมบูรณ์ของ 0..7 ให้กลับเป็นค่าเริ่มต้น
    static func validOrder(_ order: [Int]) -> [Int] {
        order.count == defaultOrder.count && Set(order) == Set(defaultOrder) ? order : defaultOrder
    }

    func clamped() -> EffectsSettings {
        var s = self
        s.bass = bass.clamped()
        s.stereo = stereo.clamped()
        s.crossfeed = crossfeed.clamped()
        s.chorus = chorus.clamped()
        s.flanger = flanger.clamped()
        s.phaser = phaser.clamped()
        s.delay = delay.clamped()
        s.reverb = reverb.clamped()
        s.timePitch = timePitch.clamped()
        s.order = Self.validOrder(order)
        return s
    }

    /// ค่าของ preset "Headphone Crossfeed"
    static var headphoneCrossfeed: EffectsSettings {
        var s = EffectsSettings()
        s.crossfeed = CrossfeedSettings(isEnabled: true, cutoffHz: 700, feedDB: -6)
        return s
    }
}
