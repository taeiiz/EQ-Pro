import Foundation

/// ชนิดฟิลเตอร์ของ Parametric EQ
enum FilterType: String, Codable, CaseIterable, Identifiable {
    case peak, lowShelf, highShelf, lowPass, highPass, notch, bandPass, allPass

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .peak: return "Peak"
        case .lowShelf: return "Low Shelf"
        case .highShelf: return "High Shelf"
        case .lowPass: return "Low-pass (LPF)"
        case .highPass: return "High-pass (HPF)"
        case .notch: return "Notch"
        case .bandPass: return "Band-pass"
        case .allPass: return "All-pass"
        }
    }

    /// ชนิดที่ใช้ค่า gain
    var usesGain: Bool { self == .peak || self == .lowShelf || self == .highShelf }
    /// ชนิดที่เลือก slope ได้
    var usesSlope: Bool { self == .lowPass || self == .highPass }

    /// ค่า Q เริ่มต้นของแต่ละชนิด
    var defaultQ: Float {
        switch self {
        case .peak, .bandPass: return 1.0
        case .notch: return 4.0
        case .lowShelf, .highShelf, .lowPass, .highPass, .allPass: return 0.707
        }
    }
}

/// ความชันของ HPF/LPF (dB/octave) = จำนวน biquad × 12
enum Slope: Int, Codable, CaseIterable, Identifiable {
    case db12 = 12, db24 = 24, db48 = 48

    var id: Int { rawValue }
    var sectionCount: Int { rawValue / 12 }
    var label: String { "\(rawValue) dB/oct" }
}

/// ช่องสัญญาณที่แบนด์นี้ทำงาน (ซ้าย/ขวา/ทั้งสอง)
enum ChannelMode: String, Codable, CaseIterable, Identifiable {
    case both, left, right

    var id: String { rawValue }
    var label: String {
        switch self {
        case .both: return "L+R"
        case .left: return "L"
        case .right: return "R"
        }
    }
    var displayName: String {
        switch self {
        case .both: return "ทั้งสองข้าง (L+R)"
        case .left: return "ซ้าย (L)"
        case .right: return "ขวา (R)"
        }
    }
    func affectsLeft() -> Bool { self != .right }
    func affectsRight() -> Bool { self != .left }
}

/// ค่าของ 1 แบนด์ใน Parametric EQ
struct BandConfig: Identifiable, Codable, Hashable {
    var id: UUID
    var type: FilterType
    var frequency: Float     // Hz
    var gainDB: Float        // dB (ใช้เฉพาะ peak/shelf)
    var q: Float
    var slope: Slope
    var isEnabled: Bool
    /// ช่องที่ใช้ (ค่าเริ่มต้น both ไฟล์ preset เก่าที่ไม่มีฟิลด์นี้อ่านได้ตามปกติ)
    var channel: ChannelMode

    private enum CodingKeys: String, CodingKey {
        case id, type, frequency, gainDB, q, slope, isEnabled, channel
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        type = try c.decode(FilterType.self, forKey: .type)
        frequency = try c.decode(Float.self, forKey: .frequency)
        gainDB = try c.decode(Float.self, forKey: .gainDB)
        q = try c.decode(Float.self, forKey: .q)
        slope = try c.decode(Slope.self, forKey: .slope)
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled)
        channel = try c.decodeIfPresent(ChannelMode.self, forKey: .channel) ?? .both
    }

    // ช่วงค่าตามสเปค
    static let frequencyRange: ClosedRange<Float> = 20...20_000
    static let gainRange: ClosedRange<Float> = -24...24
    static let qRange: ClosedRange<Float> = 0.1...18
    static let maxBands = 16

    init(id: UUID = UUID(), type: FilterType = .peak, frequency: Float = 1_000,
         gainDB: Float = 0, q: Float? = nil, slope: Slope = .db12, isEnabled: Bool = true,
         channel: ChannelMode = .both) {
        self.channel = channel
        self.id = id
        self.type = type
        self.frequency = frequency
        self.gainDB = gainDB
        self.q = q ?? type.defaultQ
        self.slope = slope
        self.isEnabled = isEnabled
    }

    /// จำกัดค่าให้อยู่ในช่วงที่ปลอดภัย (รวมกัน NaN/Inf)
    func clamped() -> BandConfig {
        var c = self
        func clamp(_ v: Float, _ r: ClosedRange<Float>, fallback: Float) -> Float {
            v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : fallback
        }
        c.frequency = clamp(frequency, Self.frequencyRange, fallback: 1_000)
        c.gainDB = clamp(gainDB, Self.gainRange, fallback: 0)
        c.q = clamp(q, Self.qRange, fallback: type.defaultQ)
        return c
    }

    /// 8 แบนด์เริ่มต้น (flat): Low shelf + 6 Peak + High shelf
    static func defaultBands() -> [BandConfig] {
        [
            BandConfig(type: .lowShelf, frequency: 80),
            BandConfig(type: .peak, frequency: 200),
            BandConfig(type: .peak, frequency: 500),
            BandConfig(type: .peak, frequency: 1_000),
            BandConfig(type: .peak, frequency: 2_500),
            BandConfig(type: .peak, frequency: 5_000),
            BandConfig(type: .peak, frequency: 10_000),
            BandConfig(type: .highShelf, frequency: 14_000)
        ]
    }

    /// Layout 11-band inspired by ReEQ: one low shelf, nine peaking filters, one high shelf.
    /// The frequencies are adapted to EQApp's 20 Hz–20 kHz safe range.
    static func reEQBands() -> [BandConfig] {
        let frequencies: [Float] = [20, 40, 80, 160, 320, 640, 1_280, 2_580, 5_120, 10_240, 16_000]
        return frequencies.enumerated().map { index, frequency in
            let type: FilterType = index == 0 ? .lowShelf : (index == frequencies.count - 1 ? .highShelf : .peak)
            return BandConfig(type: type, frequency: frequency, gainDB: 0, q: 1)
        }
    }
}
