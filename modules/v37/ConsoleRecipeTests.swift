import XCTest
@testable import EQApp

final class ConsoleRecipeTests: XCTestCase {
    func testRoundTripKeepsEQValues() throws {
        let recipe = ConsoleRecipe(name: "Test", bands: 10,
                                   gl: Array(repeating: 4, count: 10),
                                   gr: Array(repeating: -6, count: 10),
                                   pre: -2.5, dyn: nil, lim: nil, fx: nil, mx: nil)
        let code = try recipe.encoded()
        XCTAssertTrue(code.hasPrefix(ConsoleRecipe.prefix))
        let decoded = try ConsoleRecipe.decode(from: "สูตรของฉัน: \(code) ขอบคุณครับ")
        XCTAssertEqual(decoded.bands, 10)
        XCTAssertEqual(decoded.gl, Array(repeating: 4, count: 10))
        XCTAssertEqual(decoded.gr, Array(repeating: -6, count: 10))
        XCTAssertEqual(decoded.pre, -2.5, accuracy: 0.001)
    }

    func testDSPBlocksSurviveRoundTrip() throws {
        var dynamics = DynamicsSettings()
        dynamics.compressor.isEnabled = true
        dynamics.compressor.ratio = 6
        let recipe = ConsoleRecipe(name: "DSP", bands: 30,
                                   gl: Array(repeating: 0, count: 30), gr: Array(repeating: 0, count: 30),
                                   pre: 0, dyn: dynamics, lim: nil, fx: nil, mx: nil)
        let decoded = try ConsoleRecipe.decode(from: try recipe.encoded())
        XCTAssertEqual(decoded.dyn?.compressor.ratio, 6)
        XCTAssertEqual(decoded.dyn?.compressor.isEnabled, true)
    }

    func testRejectsGarbageAndUnsupportedBands() throws {
        XCTAssertThrowsError(try ConsoleRecipe.decode(from: "hello"))
        XCTAssertThrowsError(try ConsoleRecipe.decode(from: "EQAPP1.!!!"))
        let bad = ConsoleRecipe(name: "Bad", bands: 11, gl: [], gr: [], pre: 0, dyn: nil, lim: nil, fx: nil, mx: nil)
        XCTAssertThrowsError(try ConsoleRecipe.decode(from: try bad.encoded()))
    }

    func testValuesAreClampedOnDecode() throws {
        let wild = ConsoleRecipe(name: "Wild", bands: 5, gl: [99, -99, 0, 0, 0], gr: [], pre: 500,
                                 dyn: nil, lim: nil, fx: nil, mx: nil)
        let decoded = try ConsoleRecipe.decode(from: try wild.encoded())
        XCTAssertEqual(decoded.gl.first, 24)
        XCTAssertEqual(decoded.gl[1], -24)
        XCTAssertEqual(decoded.gr.count, 5)
        XCTAssertEqual(decoded.pre, 12, accuracy: 0.001)
    }

    func testBassShapePeaksNearCenters() {
        let atBass = ConsoleBassShape.gain(at: 90, sub: 0, bass: 4, lowMid: 0)
        let farAway = ConsoleBassShape.gain(at: 5_000, sub: 0, bass: 4, lowMid: 0)
        XCTAssertEqual(atBass, 4, accuracy: 0.01)
        XCTAssertLessThan(abs(farAway), 0.01)
    }
}
