import XCTest
@testable import EQApp

final class DynamicsMathTests: XCTestCase {

    func testDecibelConversions() {
        XCTAssertEqual(DynamicsMath.dbToLinear(0), 1, accuracy: 1e-5)
        XCTAssertEqual(DynamicsMath.dbToLinear(-6.0206), 0.5, accuracy: 1e-4)
        XCTAssertEqual(DynamicsMath.dbToLinear(20), 10, accuracy: 1e-3)
        XCTAssertEqual(DynamicsMath.linearToDB(0.5), -6.0206, accuracy: 1e-3)
        XCTAssertEqual(DynamicsMath.linearToDB(0), -180, accuracy: 0.01)
    }

    func testCompressorStaticCurveHardKnee() {
        // threshold -20, ratio 4: เข้า -8 dB (เกิน 12) → ลด 12×(1−1/4) = 9 dB
        let gr = DynamicsMath.compressorReductionDB(levelDB: -8, thresholdDB: -20, ratio: 4, kneeDB: 0)
        XCTAssertEqual(gr, 9, accuracy: 1e-5)
        XCTAssertEqual(DynamicsMath.compressorReductionDB(levelDB: -30, thresholdDB: -20, ratio: 4, kneeDB: 0), 0)
        // ratio 1 = ไม่บีบ
        XCTAssertEqual(DynamicsMath.compressorReductionDB(levelDB: 0, thresholdDB: -20, ratio: 1, kneeDB: 0), 0, accuracy: 1e-6)
    }

    func testSoftKneeIsContinuousAndMonotonic() {
        let t: Float = -20, r: Float = 4, k: Float = 10
        var last: Float = -1
        for level in stride(from: Float(-40), through: 0, by: 0.25) {
            let gr = DynamicsMath.compressorReductionDB(levelDB: level, thresholdDB: t, ratio: r, kneeDB: k)
            XCTAssertGreaterThanOrEqual(gr, last - 1e-5)
            XCTAssertGreaterThanOrEqual(gr, 0)
            last = gr
        }
        // ที่ขอบ knee ต้องต่อเนื่องกับเส้นตรง
        let edgeBelow = DynamicsMath.compressorReductionDB(levelDB: t + k / 2 - 0.001, thresholdDB: t, ratio: r, kneeDB: k)
        let edgeAbove = DynamicsMath.compressorReductionDB(levelDB: t + k / 2 + 0.001, thresholdDB: t, ratio: r, kneeDB: k)
        XCTAssertEqual(edgeBelow, edgeAbove, accuracy: 0.01)
        // ที่ threshold พอดี soft knee ลดไปแล้วบางส่วน
        XCTAssertGreaterThan(DynamicsMath.compressorReductionDB(levelDB: t, thresholdDB: t, ratio: r, kneeDB: k), 0)
    }

    func testExpanderCurve() {
        // threshold -40, ratio 2: ต่ำกว่า 10 dB → ลดเพิ่ม 10×(2−1) = 10 dB
        XCTAssertEqual(DynamicsMath.expanderReductionDB(levelDB: -50, thresholdDB: -40, ratio: 2, rangeDB: 60), 10, accuracy: 1e-5)
        XCTAssertEqual(DynamicsMath.expanderReductionDB(levelDB: -30, thresholdDB: -40, ratio: 2, rangeDB: 60), 0)
        // range จำกัดการลดสูงสุด
        XCTAssertEqual(DynamicsMath.expanderReductionDB(levelDB: -80, thresholdDB: -40, ratio: 10, rangeDB: 25), 25, accuracy: 1e-5)
    }

    func testSmoothingCoefficient() {
        let c = DynamicsMath.smoothingCoefficient(ms: 10, sampleRate: 48_000)
        // หลังผ่านไป 1 time constant (480 ตัวอย่าง) ต้องเหลือ ~36.8%
        XCTAssertEqual(powf(c, 480), expf(-1), accuracy: 1e-3)
        XCTAssertEqual(DynamicsMath.smoothingCoefficient(ms: 0, sampleRate: 48_000), 0)
    }

    func testGainSmootherAttackAndRelease() {
        var s = GainSmoother()
        let attack: Float = 0.5, release: Float = 0.9
        XCTAssertEqual(s.step(target: 10, attack: attack, release: release), 5, accuracy: 1e-5)     // ใช้ attack
        _ = s.step(target: 10, attack: attack, release: release)
        let before = s.value
        let after = s.step(target: 0, attack: attack, release: release)                              // ใช้ release
        XCTAssertEqual(after, before * release, accuracy: 1e-5)
    }

    func testSettingsClampAndOrderCrossovers() {
        var s = DynamicsSettings()
        s.compressor.ratio = 999
        s.compressor.thresholdDB = .nan
        s.multiband.bandCount = 9
        s.multiband.crossovers = [5_000, 100, 70_000, -3]
        let c = s.clamped()
        XCTAssertEqual(c.compressor.ratio, 20)
        XCTAssertEqual(c.compressor.thresholdDB, -18)
        XCTAssertEqual(c.multiband.bandCount, 5)
        let xo = c.multiband.crossovers
        for i in 1..<4 { XCTAssertGreaterThanOrEqual(xo[i], xo[i - 1] * 1.19) }
        XCTAssertEqual(c.multiband.bands.count, 5)
    }

    func testSettingsCodableRoundTrip() throws {
        var s = DynamicsSettings()
        s.compressor.isEnabled = true
        s.multiband.bands[2].thresholdDB = -33
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(DynamicsSettings.self, from: data), s)
        XCTAssertEqual(LimiterSettings().clamped(), LimiterSettings())
    }
}
