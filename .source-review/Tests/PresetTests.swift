import XCTest
@testable import EQApp

final class PresetTests: XCTestCase {

    func testBuiltInPresetsAreValid() {
        let names = Preset.builtIn.map { $0.name }
        XCTAssertEqual(Set(names).count, names.count, "ชื่อต้องไม่ซ้ำ")
        XCTAssertTrue(names.contains("Flat"))
        for p in Preset.builtIn {
            XCTAssertEqual(p.bandGains.count, GraphicEQSpec.bandCount, p.name)
            XCTAssertTrue(p.isBuiltIn)
            for g in p.bandGains { XCTAssertTrue(GraphicEQSpec.gainRange.contains(g), p.name) }
            XCTAssertTrue(GraphicEQSpec.preampRange.contains(p.preampDB), p.name)
        }
        XCTAssertTrue(Preset.flat.bandGains.allSatisfy { $0 == 0 })
    }

    func testCodableRoundTrip() throws {
        let original = Preset(name: "Test", preampDB: -2.5,
                              bandGains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Preset.self, from: data)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.name, "Test")
        XCTAssertEqual(decoded.preampDB, -2.5)
        XCTAssertEqual(decoded.bandGains, original.bandGains)
        XCTAssertFalse(decoded.isBuiltIn)
    }

    func testIsBuiltInIsNotEncoded() throws {
        let data = try JSONEncoder().encode(Preset.flat)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("isBuiltIn"))
        XCTAssertFalse(try JSONDecoder().decode(Preset.self, from: data).isBuiltIn)
    }

    func testDecodeWithoutOptionalFields() throws {
        let json = #"{"name":"Min","bandGains":[1,2,3]}"#.data(using: .utf8) ?? Data()
        let p = try JSONDecoder().decode(Preset.self, from: json)
        XCTAssertEqual(p.version, 1)
        XCTAssertEqual(p.preampDB, 0)
    }

    func testSanitizedPadsAndClamps() {
        let raw = Preset(name: "  x  ", preampDB: 99, bandGains: [100, -100, .nan])
        let s = raw.sanitized()
        XCTAssertEqual(s.name, "x")
        XCTAssertEqual(s.bandGains.count, GraphicEQSpec.bandCount)
        XCTAssertEqual(s.bandGains[0], GraphicEQSpec.gainRange.upperBound)
        XCTAssertEqual(s.bandGains[1], GraphicEQSpec.gainRange.lowerBound)
        XCTAssertEqual(s.bandGains[2], 0)
        XCTAssertEqual(s.bandGains[9], 0)
        XCTAssertEqual(s.preampDB, GraphicEQSpec.preampRange.upperBound)
    }

    func testFrequencyLabels() {
        XCTAssertEqual(GraphicEQSpec.label(for: 31.25), "31")
        XCTAssertEqual(GraphicEQSpec.label(for: 62.5), "63")
        XCTAssertEqual(GraphicEQSpec.label(for: 1000), "1k")
        XCTAssertEqual(GraphicEQSpec.label(for: 16000), "16k")
    }
}
