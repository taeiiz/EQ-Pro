import XCTest
@testable import EQApp

final class DynamicsCoreTests: XCTestCase {
    private let n = 96_000      // 2 วินาที

    func testAllOffIsTransparent() {
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.7, count: 9_600)
        let out = TestDSP.runDynamics(DynamicsSettings(), input: x)
        XCTAssertEqual(out, x)
    }

    func testBypassFlagIsTransparent() {
        var s = DynamicsSettings()
        s.isBypassed = true
        s.compressor.isEnabled = true
        s.compressor.thresholdDB = -50
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.7, count: 9_600)
        XCTAssertEqual(TestDSP.runDynamics(s, input: x), x)
    }

    // MARK: Compressor

    func testCompressorSteadyStateMatchesStaticCurve() {
        var s = DynamicsSettings()
        s.compressor = CompressorSettings(isEnabled: true, thresholdDB: -20, ratio: 4,
                                          attackMS: 1, releaseMS: 50, kneeDB: 0, makeupDB: 0, useRMS: false)
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.5, count: n)     // peak −6.02 dB
        let out = TestDSP.runDynamics(s, input: x)
        let expectedGR = DynamicsMath.compressorReductionDB(levelDB: -6.0206, thresholdDB: -20, ratio: 4, kneeDB: 0)
        XCTAssertEqual(TestDSP.tailGainDB(input: x, output: out), -expectedGR, accuracy: 0.8)
    }

    func testCompressorLeavesQuietSignalAlone() {
        var s = DynamicsSettings()
        s.compressor.isEnabled = true
        s.compressor.thresholdDB = -10
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.05, count: n)    // −26 dB
        let out = TestDSP.runDynamics(s, input: x)
        XCTAssertEqual(TestDSP.tailGainDB(input: x, output: out), 0, accuracy: 0.05)
    }

    func testMakeupGainApplies() {
        var s = DynamicsSettings()
        s.compressor = CompressorSettings(isEnabled: true, thresholdDB: 0, ratio: 2, attackMS: 1,
                                          releaseMS: 50, kneeDB: 0, makeupDB: 6, useRMS: false)
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.25, count: n)
        let out = TestDSP.runDynamics(s, input: x)
        XCTAssertEqual(TestDSP.tailGainDB(input: x, output: out), 6, accuracy: 0.1)
    }

    func testAttackIsFasterThanRelease() {
        var s = DynamicsSettings()
        s.compressor = CompressorSettings(isEnabled: true, thresholdDB: -30, ratio: 10,
                                          attackMS: 1, releaseMS: 500, kneeDB: 0, makeupDB: 0, useRMS: false)
        // เงียบ 0.2 s → ดัง 0.2 s → เงียบ(เบา) 0.2 s
        var x = TestDSP.sine(freq: 1_000, amplitude: 0.01, count: 9_600)
        x += TestDSP.sine(freq: 1_000, amplitude: 0.8, count: 9_600)
        x += TestDSP.sine(freq: 1_000, amplitude: 0.01, count: 9_600)
        let core = DynamicsCore()
        core.prepare(sampleRate: TestDSP.sampleRate)
        core.apply(DynamicsParams.make(from: s, sampleRate: TestDSP.sampleRate))
        var meterAfterLoud: Float = 0, meterAfterQuiet: Float = 0
        var processed = 0
        _ = TestDSP.process(x, blockSize: 480) { ch, count, frames in
            core.process(channels: ch, channelCount: count, frames: frames)
            processed += frames
            if processed == 19_200 { meterAfterLoud = core.meters[2] }
            if processed == 28_800 { meterAfterQuiet = core.meters[2] }
        }
        XCTAssertGreaterThan(meterAfterLoud, 15, "ต้องลด gain มากหลังช่วงดัง")
        XCTAssertGreaterThan(meterAfterQuiet, 0.5, "release ช้า: ยังมี GR ค้างอยู่ช่วงเงียบ")
        XCTAssertLessThan(meterAfterQuiet, meterAfterLoud)
    }

    // MARK: Gate

    func testGateAttenuatesBelowThresholdAndPassesAbove() {
        var s = DynamicsSettings()
        s.gate = GateSettings(isEnabled: true, thresholdDB: -40, ratio: 20, attackMS: 1,
                              holdMS: 0, releaseMS: 20, rangeDB: 40)
        let quiet = TestDSP.sine(freq: 1_000, amplitude: 0.001, count: n)   // −60 dB
        let loud = TestDSP.sine(freq: 1_000, amplitude: 0.5, count: n)
        XCTAssertLessThan(TestDSP.tailGainDB(input: quiet, output: TestDSP.runDynamics(s, input: quiet)), -35)
        XCTAssertEqual(TestDSP.tailGainDB(input: loud, output: TestDSP.runDynamics(s, input: loud)), 0, accuracy: 0.1)
    }

    func testGateHoldKeepsGateOpenBriefly() {
        var s = DynamicsSettings()
        s.gate = GateSettings(isEnabled: true, thresholdDB: -30, ratio: 20, attackMS: 1,
                              holdMS: 200, releaseMS: 5, rangeDB: 60)
        // 0.1 s ดัง แล้วเบามาก 0.1 s (ยังอยู่ในช่วง hold 200 ms) → ต้องยังไม่ปิด
        var x = TestDSP.sine(freq: 1_000, amplitude: 0.5, count: 4_800)
        x += TestDSP.sine(freq: 1_000, amplitude: 0.002, count: 4_800)
        let out = TestDSP.runDynamics(s, input: x)
        let held = TestDSP.rms(out[5_000..<9_600]) / TestDSP.rms(x[5_000..<9_600])
        XCTAssertEqual(TestDSP.db(held), 0, accuracy: 0.5)
    }

    // MARK: De-esser

    func testDeEsserReducesSibilanceBandOnly() {
        var s = DynamicsSettings()
        s.deesser = DeEsserSettings(isEnabled: true, frequencyHz: 6_500, thresholdDB: -40, ratio: 10)
        let sibilant = TestDSP.sine(freq: 7_000, amplitude: 0.3, count: n)
        let bass = TestDSP.sine(freq: 200, amplitude: 0.3, count: n)
        XCTAssertLessThan(TestDSP.tailGainDB(input: sibilant, output: TestDSP.runDynamics(s, input: sibilant)), -8)
        XCTAssertEqual(TestDSP.tailGainDB(input: bass, output: TestDSP.runDynamics(s, input: bass)), 0, accuracy: 0.5)
    }

    // MARK: Multiband

    func testMultibandWithNoCompressionIsFlat() {
        var s = DynamicsSettings()
        s.multiband.isEnabled = true
        s.multiband.bandCount = 3
        for i in 0..<5 { s.multiband.bands[i].thresholdDB = 0; s.multiband.bands[i].ratio = 1 }
        for f in [100.0, 1_000, 8_000] {
            let x = TestDSP.sine(freq: f, amplitude: 0.3, count: n)
            let out = TestDSP.runDynamics(s, input: x)
            XCTAssertEqual(TestDSP.tailGainDB(input: x, output: out), 0, accuracy: 0.15, "f=\(f)")
        }
    }

    func testMultibandCompressesOnlyTheTargetBand() {
        var s = DynamicsSettings()
        s.multiband.isEnabled = true
        s.multiband.bandCount = 3                // crossover เริ่มต้น 200 / 2500
        s.multiband.bands[0].thresholdDB = 0
        s.multiband.bands[1].thresholdDB = 0
        s.multiband.bands[2].thresholdDB = -40
        s.multiband.bands[2].ratio = 10
        s.multiband.bands[2].attackMS = 1
        let low = TestDSP.sine(freq: 100, amplitude: 0.3, count: n)
        let high = TestDSP.sine(freq: 8_000, amplitude: 0.3, count: n)
        XCTAssertEqual(TestDSP.tailGainDB(input: low, output: TestDSP.runDynamics(s, input: low)), 0, accuracy: 0.3)
        XCTAssertLessThan(TestDSP.tailGainDB(input: high, output: TestDSP.runDynamics(s, input: high)), -6)
    }

    func testMeterReportsReductionAndDecays() {
        var s = DynamicsSettings()
        s.compressor = CompressorSettings(isEnabled: true, thresholdDB: -30, ratio: 10,
                                          attackMS: 0.5, releaseMS: 20, kneeDB: 0, makeupDB: 0, useRMS: false)
        let core = DynamicsCore()
        core.prepare(sampleRate: TestDSP.sampleRate)
        core.apply(DynamicsParams.make(from: s, sampleRate: TestDSP.sampleRate))
        let loud = TestDSP.sine(freq: 1_000, amplitude: 0.8, count: 9_600)
        _ = TestDSP.process(loud) { ch, c, f in core.process(channels: ch, channelCount: c, frames: f) }
        let during = core.meters[2]
        XCTAssertGreaterThan(during, 10)
        let silence = [Float](repeating: 0, count: 48_000)
        _ = TestDSP.process(silence) { ch, c, f in core.process(channels: ch, channelCount: c, frames: f) }
        XCTAssertLessThan(core.meters[2], 0.01, "มิเตอร์ต้องลดลงเป็น 0 เมื่อเงียบ")
    }

    func testMonoAndMultichannelDoNotCrash() {
        var s = DynamicsSettings()
        s.compressor.isEnabled = true
        s.gate.isEnabled = true
        s.deesser.isEnabled = true
        s.multiband.isEnabled = true
        let x = TestDSP.sine(freq: 500, amplitude: 0.5, count: 4_800)
        for channels in [1, 2, 6, 8] {
            let core = DynamicsCore()
            core.prepare(sampleRate: TestDSP.sampleRate)
            core.apply(DynamicsParams.make(from: s, sampleRate: TestDSP.sampleRate))
            let out = TestDSP.process(x, channelCount: channels) { ch, c, f in
                core.process(channels: ch, channelCount: c, frames: f)
            }
            XCTAssertEqual(out.count, x.count)
            XCTAssertTrue(out.allSatisfy { $0.isFinite })
        }
    }
}
