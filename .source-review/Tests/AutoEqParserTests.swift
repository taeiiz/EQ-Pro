import XCTest
@testable import EQApp

final class AutoEqParserTests: XCTestCase {

    func testParametricParsesFiltersAndPreamp() throws {
        let text = """
        Preamp: -6.2 dB
        Filter 1: ON PK Fc 21 Hz Gain 2.7 dB Q 1.12
        Filter 2: ON LSC Fc 105 Hz Gain 3.5 dB Q 0.70
        Filter 3: ON HSC Fc 10000 Hz Gain -2.0 dB Q 0.70
        Filter 4: OFF PK Fc 3000 Hz Gain 1.0 dB Q 2.0
        """
        let r = try XCTUnwrap(AutoEqParser.parseParametric(text))
        XCTAssertEqual(r.preampDB, -6.2, accuracy: 0.001)
        XCTAssertEqual(r.bands.count, 4)
        XCTAssertEqual(r.bands[0].type, .peak)
        XCTAssertEqual(r.bands[1].type, .lowShelf)
        XCTAssertEqual(r.bands[2].type, .highShelf)
        XCTAssertEqual(r.bands[2].gainDB, -2.0, accuracy: 0.001)
        XCTAssertFalse(r.bands[3].isEnabled)
    }

    func testParametricRejectsGarbage() {
        XCTAssertNil(AutoEqParser.parseParametric("hello"))
    }

    func testIndexParsing() {
        let md = """
        # Index
        - [Sennheiser HD 650](./oratory1990/over-ear/Sennheiser%20HD%20650) by oratory1990 on over-ear
        - [Apple AirPods Pro](./Rtings/in-ear/Apple%20AirPods%20Pro) by Rtings on in-ear
        not a list line
        """
        let list = AutoEqParser.parseIndex(md)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].path, "oratory1990/over-ear/Sennheiser HD 650")
        XCTAssertEqual(list[1].form, "in-ear")
        let url = AutoEqParser.fileURL(for: list[0], suffix: "ParametricEQ.txt")?.absoluteString
        XCTAssertEqual(url, AutoEqParser.rawBase + "oratory1990/over-ear/Sennheiser%20HD%20650/Sennheiser%20HD%20650%20ParametricEQ.txt")
    }

    func testGraphicGainsInterpolateAndClamp() throws {
        let text = "GraphicEQ: 20 20; 20000 20\nPreamp: -3.0 dB"
        let r = try XCTUnwrap(AutoEqParser.graphicGains(from: text))
        XCTAssertEqual(r.gains.count, GraphicEQSpec.bandCount)
        XCTAssertTrue(r.gains.allSatisfy { $0 == GraphicEQSpec.gainRange.upperBound })
        XCTAssertEqual(r.preamp, -3.0, accuracy: 0.001)
    }
}
