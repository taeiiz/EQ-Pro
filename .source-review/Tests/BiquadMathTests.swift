import XCTest
@testable import EQApp

/// ทดสอบ BiquadMath เทียบกับค่าอ้างอิงที่คำนวณแยกอิสระ (RBJ Audio EQ Cookbook, fs = 48 kHz)
final class BiquadMathTests: XCTestCase {
    private let fs = 48_000.0

    private func assertCoeffs(_ c: BiquadCoefficients, _ ref: [Double],
                              file: StaticString = #filePath, line: UInt = #line) {
        let got = [c.b0, c.b1, c.b2, c.a1, c.a2]
        for (g, r) in zip(got, ref) {
            XCTAssertEqual(g, r, accuracy: 1e-9, file: file, line: line)
        }
    }

    // MARK: ค่าอ้างอิงสัมประสิทธิ์ [b0, b1, b2, a1, a2]

    func testPeakReference() {
        let c = BiquadMath.coefficients(type: .peak, frequency: 1000, gainDB: 6, q: 1.0, sampleRate: fs)
        assertCoeffs(c, [1.043953086990e+00, -1.895320723937e+00, 8.677222847599e-01,
                         -1.895320723937e+00, 9.116753717502e-01])
    }

    func testLowShelfReference() {
        let c = BiquadMath.coefficients(type: .lowShelf, frequency: 200, gainDB: 6, q: 0.7071, sampleRate: fs)
        assertCoeffs(c, [1.006445637577e+00, -1.968612062787e+00, 9.631197088732e-01,
                         -1.968849817817e+00, 9.693275914196e-01])
    }

    func testHighShelfReference() {
        let c = BiquadMath.coefficients(type: .highShelf, frequency: 8000, gainDB: -4, q: 0.7071, sampleRate: fs)
        assertCoeffs(c, [7.396659159309e-01, -3.675621234861e-01, 1.594452874215e-01,
                         -7.379964264561e-01, 2.695455063224e-01])
    }

    func testLowPassReference() {
        let c = BiquadMath.coefficients(type: .lowPass, frequency: 5000, gainDB: 0, q: 0.7071, sampleRate: fs)
        assertCoeffs(c, [7.223066687518e-02, 1.444613337504e-01, 7.223066687518e-02,
                         -1.109225591503e+00, 3.981482590036e-01])
    }

    func testHighPassReference() {
        let c = BiquadMath.coefficients(type: .highPass, frequency: 100, gainDB: 0, q: 1.0, sampleRate: fs)
        assertCoeffs(c, [9.934552003913e-01, -1.986910400783e+00, 9.934552003913e-01,
                         -1.986825285419e+00, 9.869955161458e-01])
    }

    func testNotchReference() {
        let c = BiquadMath.coefficients(type: .notch, frequency: 1000, gainDB: 0, q: 4.0, sampleRate: fs)
        assertCoeffs(c, [9.839461568496e-01, -1.951056722154e+00, 9.839461568496e-01,
                         -1.951056722154e+00, 9.678923136992e-01])
    }

    func testBandPassReference() {
        let c = BiquadMath.coefficients(type: .bandPass, frequency: 2000, gainDB: 0, q: 1.0, sampleRate: fs)
        assertCoeffs(c, [1.145815755643e-01, 0.0, -1.145815755643e-01,
                         -1.710497046469e+00, 7.708368488714e-01])
    }

    func testAllPassReference() {
        let c = BiquadMath.coefficients(type: .allPass, frequency: 1000, gainDB: 0, q: 0.7071, sampleRate: fs)
        assertCoeffs(c, [8.310041056112e-01, -1.815339611663e+00, 1.0,
                         -1.815339611663e+00, 8.310041056112e-01])
    }

    // MARK: คุณสมบัติของ response

    func testPeakGainAtCenter() {
        for gain in [-12.0, -3.0, 6.0, 18.0] {
            let c = BiquadMath.coefficients(type: .peak, frequency: 1000, gainDB: gain, q: 2, sampleRate: fs)
            XCTAssertEqual(BiquadMath.magnitudeDB(c, frequency: 1000, sampleRate: fs), gain, accuracy: 1e-6)
        }
    }

    func testShelvesAsymptotesAndMidpoint() {
        let low = BiquadMath.coefficients(type: .lowShelf, frequency: 200, gainDB: 6, q: 0.7071, sampleRate: fs)
        XCTAssertEqual(BiquadMath.magnitudeDB(low, frequency: 1, sampleRate: fs), 6, accuracy: 1e-3)
        XCTAssertEqual(BiquadMath.magnitudeDB(low, frequency: 200, sampleRate: fs), 3, accuracy: 0.01)
        XCTAssertEqual(BiquadMath.magnitudeDB(low, frequency: 20_000, sampleRate: fs), 0, accuracy: 0.05)

        let high = BiquadMath.coefficients(type: .highShelf, frequency: 8000, gainDB: -4, q: 0.7071, sampleRate: fs)
        XCTAssertEqual(BiquadMath.magnitudeDB(high, frequency: 1, sampleRate: fs), 0, accuracy: 1e-3)
        XCTAssertEqual(BiquadMath.magnitudeDB(high, frequency: 8000, sampleRate: fs), -2, accuracy: 0.01)
        XCTAssertEqual(BiquadMath.magnitudeDB(high, frequency: 23_000, sampleRate: fs), -4, accuracy: 0.05)
    }

    func testButterworthCutoffIsMinus3dB() {
        for type in [FilterType.lowPass, .highPass] {
            let c = BiquadMath.coefficients(type: type, frequency: 3000, gainDB: 0, q: 0.70710678, sampleRate: fs)
            XCTAssertEqual(BiquadMath.magnitudeDB(c, frequency: 3000, sampleRate: fs), -3.0103, accuracy: 0.01)
        }
    }

    func testNotchIsDeepAtCenter() {
        let c = BiquadMath.coefficients(type: .notch, frequency: 1000, gainDB: 0, q: 4, sampleRate: fs)
        XCTAssertLessThan(BiquadMath.magnitudeDB(c, frequency: 1000, sampleRate: fs), -80)
        XCTAssertEqual(BiquadMath.magnitudeDB(c, frequency: 20, sampleRate: fs), 0, accuracy: 0.05)
    }

    func testBandPassUnityAtCenter() {
        let c = BiquadMath.coefficients(type: .bandPass, frequency: 2000, gainDB: 0, q: 1, sampleRate: fs)
        XCTAssertEqual(BiquadMath.magnitudeDB(c, frequency: 2000, sampleRate: fs), 0, accuracy: 1e-6)
    }

    func testAllPassIsFlat() {
        let c = BiquadMath.coefficients(type: .allPass, frequency: 1000, gainDB: 0, q: 0.7071, sampleRate: fs)
        for f in [20.0, 333, 1000, 5000, 18_000] {
            XCTAssertEqual(BiquadMath.magnitudeDB(c, frequency: f, sampleRate: fs), 0, accuracy: 1e-6)
        }
    }

    // MARK: Slope / cascade

    func testButterworthQValues() {
        let two = BiquadMath.butterworthQs(sections: 2)
        XCTAssertEqual(two[0], 0.5411961, accuracy: 1e-6)
        XCTAssertEqual(two[1], 1.3065630, accuracy: 1e-6)
        XCTAssertEqual(BiquadMath.butterworthQs(sections: 1)[0], 0.70710678, accuracy: 1e-6)
    }

    func testSlopeSectionCounts() {
        for slope in Slope.allCases {
            let band = BandConfig(type: .highPass, frequency: 100, slope: slope)
            XCTAssertEqual(BiquadMath.sections(for: band, sampleRate: fs).count, slope.sectionCount)
        }
    }

    func testSlopeAttenuation() {
        // Butterworth อันดับ N: |H|² = 1/(1+r^2N) โดย r = tan(w/2)/tan(w0/2) (prewarp ของ bilinear)
        for slope in [Slope.db24, .db48] {
            let band = BandConfig(type: .lowPass, frequency: 1000, slope: slope)
            let order = Double(slope.rawValue / 6)
            let r = tan(Double.pi * 2000 / fs) / tan(Double.pi * 1000 / fs)
            let expected = -10 * log10(1 + pow(r, 2 * order))
            let atCutoff = BiquadMath.totalResponseDB(bands: [band], frequency: 1000, sampleRate: fs)
            let atDouble = BiquadMath.totalResponseDB(bands: [band], frequency: 2000, sampleRate: fs)
            XCTAssertEqual(atCutoff, -3.0103, accuracy: 0.01)
            XCTAssertEqual(atDouble, expected, accuracy: 0.01)
        }
    }

    // MARK: รวมแบนด์ / กรณีขอบ

    func testTotalResponseIsSumOfBands() {
        let a = BandConfig(type: .peak, frequency: 500, gainDB: 5, q: 1)
        let b = BandConfig(type: .highShelf, frequency: 6000, gainDB: -3, q: 0.707)
        let f = 1234.0
        let sum = BiquadMath.totalResponseDB(bands: [a], frequency: f, sampleRate: fs)
            + BiquadMath.totalResponseDB(bands: [b], frequency: f, sampleRate: fs)
        XCTAssertEqual(BiquadMath.totalResponseDB(bands: [a, b], frequency: f, sampleRate: fs), sum, accuracy: 1e-9)
    }

    func testDisabledAndZeroGainBandsHaveNoSections() {
        XCTAssertTrue(BiquadMath.sections(for: BandConfig(type: .peak, gainDB: 0), sampleRate: fs).isEmpty)
        XCTAssertTrue(BiquadMath.sections(for: BandConfig(type: .peak, gainDB: 6, isEnabled: false), sampleRate: fs).isEmpty)
    }

    func testExtremeInputsStayFinite() {
        for type in FilterType.allCases {
            let c = BiquadMath.coefficients(type: type, frequency: 1e9, gainDB: 100, q: 0, sampleRate: fs)
            for v in [c.b0, c.b1, c.b2, c.a1, c.a2] { XCTAssertTrue(v.isFinite) }
        }
        XCTAssertEqual(BiquadMath.coefficients(type: .peak, frequency: 1000, gainDB: 3, q: 1, sampleRate: 0),
                       .identity)
    }

    func testStabilityOfAllTypes() {
        // เสถียรภาพ: |a2| < 1 และ |a1| < 1 + a2
        for type in FilterType.allCases {
            for f in [20.0, 200, 2000, 15_000] {
                for q in [0.1, 0.707, 5, 18] {
                    let c = BiquadMath.coefficients(type: type, frequency: f, gainDB: 12, q: q, sampleRate: fs)
                    XCTAssertLessThan(abs(c.a2), 1, "\(type) f=\(f) q=\(q)")
                    XCTAssertLessThan(abs(c.a1), 1 + c.a2, "\(type) f=\(f) q=\(q)")
                }
            }
        }
    }

    func testLogFrequencies() {
        let f = BiquadMath.logFrequencies(count: 100)
        XCTAssertEqual(f.first ?? 0, 20, accuracy: 1e-9)
        XCTAssertEqual(f.last ?? 0, 20_000, accuracy: 1e-6)
        XCTAssertEqual(f.count, 100)
    }
}
