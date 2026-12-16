import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// สเปคของ Graphic EQ 10 band (ไม่ผูกกับ actor ใด ๆ ใช้ได้ทุกที่)
enum GraphicEQSpec {
    static let bandCount = 10
    /// ความถี่กลางของแต่ละแบนด์ (Hz)
    static let frequencies: [Float] = [31.25, 62.5, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    /// ช่วง gain ต่อแบนด์ (dB)
    static let gainRange: ClosedRange<Float> = -12...12
    /// ช่วง preamp (dB)
    static let preampRange: ClosedRange<Float> = -24...12
    /// ความกว้างของแต่ละแบนด์ (octave)
    static let bandwidth: Float = 1.0

    static func label(for frequency: Float) -> String {
        frequency >= 1_000
            ? String(format: "%gk", frequency / 1_000)
            : String(Int(frequency.rounded()))
    }
}

/// พรีเซ็ต EQ (บันทึกเป็น JSON ได้ แชร์/นำเข้าได้)
struct Preset: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var preampDB: Float
    var bandGains: [Float]
    var version: Int
    /// เอฟเฟกต์ที่ฝังมากับ preset (nil = ไม่แตะเอฟเฟกต์) เช่น Headphone Crossfeed
    var effects: EffectsSettings?
    /// ไม่ถูกเข้ารหัส: preset จากไฟล์ที่นำเข้าจะไม่ใช่ built-in เสมอ
    var isBuiltIn: Bool = false

    static let currentVersion = 1

    enum CodingKeys: String, CodingKey { case id, name, preampDB, bandGains, version, effects }

    init(id: UUID = UUID(), name: String, preampDB: Float = 0,
         bandGains: [Float], version: Int = Preset.currentVersion,
         effects: EffectsSettings? = nil, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.preampDB = preampDB
        self.bandGains = bandGains
        self.version = version
        self.effects = effects
        self.isBuiltIn = isBuiltIn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        preampDB = try c.decodeIfPresent(Float.self, forKey: .preampDB) ?? 0
        bandGains = try c.decode([Float].self, forKey: .bandGains)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        effects = try c.decodeIfPresent(EffectsSettings.self, forKey: .effects)
        isBuiltIn = false
    }

    /// ปรับให้อยู่ในช่วงที่ปลอดภัย: ครบ 10 แบนด์, clamp ค่า, ตัดชื่อ
    func sanitized() -> Preset {
        var copy = self
        copy.bandGains = (0..<GraphicEQSpec.bandCount).map { i in
            let g = i < bandGains.count ? bandGains[i] : 0
            return g.isFinite ? min(max(g, GraphicEQSpec.gainRange.lowerBound), GraphicEQSpec.gainRange.upperBound) : 0
        }
        copy.effects = effects?.clamped()
        copy.preampDB = preampDB.isFinite
            ? min(max(preampDB, GraphicEQSpec.preampRange.lowerBound), GraphicEQSpec.preampRange.upperBound)
            : 0
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = trimmed.isEmpty ? "Preset" : String(trimmed.prefix(60))
        return copy
    }

    /// เขียนไฟล์ JSON ชั่วคราวสำหรับแชร์
    func writeExportFile() throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let safeName = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).eqpreset.json")
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// ให้ ShareLink แชร์ preset เป็นไฟล์ JSON ได้
struct PresetFile: Transferable {
    let preset: Preset

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            SentTransferredFile(try file.preset.writeExportFile())
        }
    }
}

// MARK: - Preset สำเร็จรูป
extension Preset {
    /// ลำดับ: 31, 63, 125, 250, 500, 1k, 2k, 4k, 8k, 16k
    /// preamp ติดลบเล็กน้อยในพรีเซ็ตที่ boost เพื่อกัน clip (จนกว่าจะมี Limiter ในเฟส 4)
    static let builtIn: [Preset] = [
        make(1, "Flat", 0, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        make(2, "Bass Boost", -4, [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        make(3, "Treble Boost", -4, [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        make(4, "Vocal", -3, [-3, -2, -1, 1, 3, 4, 3, 1, -1, -2]),
        make(5, "Rock", -4, [5, 4, 2, -1, -2, -1, 2, 4, 5, 5]),
        make(6, "Pop", -3, [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2]),
        make(7, "Jazz", -2, [3, 2, 1, 2, -2, -2, 0, 1, 2, 3]),
        make(8, "Classical", -2, [3, 2, 2, 1, -1, -1, 0, 1, 2, 3]),
        make(9, "Electronic", -4, [5, 4, 1, 0, -2, 2, 1, 1, 4, 5]),
        make(10, "Late Night", 0, [-4, -3, -1, 0, 1, 2, 1, 0, -2, -3]),
        make(11, "Headphone Crossfeed", 0, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
             effects: EffectsSettings.headphoneCrossfeed)
    ]

    static var flat: Preset { builtIn[0] }

    private static func make(_ n: Int, _ name: String, _ preamp: Float, _ gains: [Float],
                             effects: EffectsSettings? = nil) -> Preset {
        let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n)) ?? UUID()
        return Preset(id: id, name: name, preampDB: preamp, bandGains: gains, effects: effects, isBuiltIn: true)
    }
}
