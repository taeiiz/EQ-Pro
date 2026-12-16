import XCTest
@testable import EQApp

final class LevelMeterTests: XCTestCase {
    private let sr = TestDSP.sampleRate

    private func loudness(left: [Float], right: [Float]?) -> LoudnessMeter {
        var meter = LoudnessMeter(sampleRate: sr)
        left.withUnsafeBufferPointer { lp in
            guard let l = lp.baseAddress else { return }
            if let right {
                right.withUnsafeBufferPointer { rp in
                    meter.process(left: l, right: rp.baseAddress, frames: left.count)
                }
            } else {
                meter.process(left: l, right: nil, frames: left.count)
            }
        }
        return meter
    }

    private func feed(_ meter: LevelMeter, left: [Float], right: [Float]?, block: Int = 1_024) {
        var offset = 0
        while offset < left.count {
            let n = min(block, left.count - offset)
            let l = Array(left[offset..<(offset + n)])
            let r = right.map { Array($0[offset..<(offset + n)]) }
            l.withUnsafeBufferPointer { lp in
                guard let lBase = lp.baseAddress else { return }
                if let r {
                    r.withUnsafeBufferPointer { rp in meter.process(left: lBase, right: rp.baseAddress, frames: n) }
                } else {
                    meter.process(left: lBase, right: nil, frames: n)
                }
            }
            offset += n
        }
    }

    // MARK: K-weighting / LUFS

    func testKWeightingMatchesStandardCoefficientsAt48k() {
        let s = KWeighting.shelf(sampleRate: 48_000)
        XCTAssertEqual(s.b0, 1.53512485958697, accuracy: 1e-9)
        XCTAssertEqual(s.b1, -2.69169618940638, accuracy: 1e-9)
        XCTAssertEqual(s.b2, 1.19839281085285, accuracy: 1e-9)
        XCTAssertEqual(s.a1, -1.69065929318241, accuracy: 1e-9)
        XCTAssertEqual(s.a2, 0.73248077421585, accuracy: 1e-9)
        let h = KWeighting.highPass(sampleRate: 48_000)
        XCTAssertEqual(h.a1, -1.99004745483398, accuracy: 1e-9)
        XCTAssertEqual(h.a2, 0.99007225036621, accuracy: 1e-9)
        XCTAssertEqual(h.b0, 1); XCTAssertEqual(h.b1, -2); XCTAssertEqual(h.b2, 1)
    }

    func testKWeightingFrequencyResponse() {
        // ที่ ~1 kHz เกน ≈ +0.69 dB (นี่คือเหตุผลของค่าคงที่ −0.691 ในสูตร LUFS)
        func gain(_ f: Double) -> Double {
            let s = KWeighting.shelf(sampleRate: sr), h = KWeighting.highPass(sampleRate: sr)
            return BiquadMath.magnitudeDB(s, frequency: f, sampleRate: sr) + BiquadMath.magnitudeDB(h, frequency: f, sampleRate: sr)
        }
        XCTAssertEqual(gain(997), 0.691, accuracy: 0.01)
        XCTAssertEqual(gain(10_000), 4.04, accuracy: 0.05)       // high-shelf ยกย่านสูง ~+4 dB
        XCTAssertLessThan(gain(50), -0.5)                         // RLB high-pass ลดเบสต่ำมาก
    }

    /// จุดอ้างอิงของ EBU: sine 997 Hz ที่ −23 dBFS ทั้งสองช่อง = −23.0 LUFS
    func testLoudnessReferenceMinus23() {
        let x = TestDSP.sine(freq: 997, amplitude: DynamicsMath.dbToLinear(-23), count: 48_000 * 5)
        let m = loudness(left: x, right: x)
        XCTAssertEqual(m.momentary, -23.0, accuracy: 0.1)
        XCTAssertEqual(m.shortTerm, -23.0, accuracy: 0.1)
        XCTAssertEqual(m.integrated, -23.0, accuracy: 0.1)
    }

    func testMonoIsThreeDBLowerAndLevelStepsAreLinear() {
        let a = DynamicsMath.dbToLinear(-23)
        let stereo = loudness(left: TestDSP.sine(freq: 997, amplitude: a, count: 48_000 * 2),
                              right: TestDSP.sine(freq: 997, amplitude: a, count: 48_000 * 2))
        let mono = loudness(left: TestDSP.sine(freq: 997, amplitude: a, count: 48_000 * 2), right: nil)
        XCTAssertEqual(stereo.momentary - mono.momentary, 3.01, accuracy: 0.05)

        let louder = loudness(left: TestDSP.sine(freq: 997, amplitude: a * 2, count: 48_000 * 2),
                              right: TestDSP.sine(freq: 997, amplitude: a * 2, count: 48_000 * 2))
        XCTAssertEqual(louder.momentary - stereo.momentary, 6.02, accuracy: 0.05)
    }

    func testSilenceAndShortSignalsReportNoLoudness() {
        let silent = loudness(left: [Float](repeating: 0, count: 48_000), right: nil)
        XCTAssertEqual(silent.momentary, LoudnessMeter.silence)
        XCTAssertEqual(silent.integrated, LoudnessMeter.silence)
        let tooShort = loudness(left: TestDSP.sine(freq: 997, amplitude: 0.1, count: 10_000), right: nil)
        XCTAssertEqual(tooShort.momentary, LoudnessMeter.silence, "ยังไม่ครบ 400 ms")
    }

    func testIntegratedGatingIgnoresSilenceAndMuchQuieterParts() {
        let loud = TestDSP.sine(freq: 997, amplitude: DynamicsMath.dbToLinear(-23), count: 48_000 * 5)
        let silence = [Float](repeating: 0, count: 48_000 * 5)
        let quiet = TestDSP.sine(freq: 997, amplitude: DynamicsMath.dbToLinear(-53), count: 48_000 * 5)

        let withSilence = loudness(left: loud + silence, right: loud + silence)
        XCTAssertEqual(withSilence.integrated, -23.0, accuracy: 0.15)       // absolute gate −70 LUFS

        let withQuiet = loudness(left: loud + quiet, right: loud + quiet)
        XCTAssertEqual(withQuiet.integrated, -23.0, accuracy: 0.2)          // relative gate −10 LU
        XCTAssertLessThan(withQuiet.momentary, -45, "momentary ตามสัญญาณปัจจุบัน (เบา)")
    }

    func testLoudnessResetClearsEverything() {
        let x = TestDSP.sine(freq: 997, amplitude: 0.1, count: 48_000 * 2)
        var m = loudness(left: x, right: x)
        XCTAssertGreaterThan(m.integrated, -100)
        m.reset()
        XCTAssertEqual(m.integrated, LoudnessMeter.silence)
        XCTAssertEqual(m.momentary, LoudnessMeter.silence)
    }

    // MARK: Peak / RMS / True-peak

    func testSamplePeakAndRMS() {
        let meter = LevelMeter(sampleRate: sr)
        let x = TestDSP.sine(freq: 440, amplitude: 0.5, count: 48_000 * 2)
        feed(meter, left: x, right: x)
        let r = meter.reading
        XCTAssertEqual(r.peakL, -6.02, accuracy: 0.05)
        XCTAssertEqual(r.rmsL, -9.03, accuracy: 0.2)            // RMS ของ sine = A/√2
        XCTAssertEqual(r.rmsR, r.rmsL, accuracy: 0.001)
        XCTAssertFalse(r.clipped)
    }

    /// sine ที่ fs/4 เฟส 45°: ตัวอย่างอยู่ที่ ±0.7071 เสมอ แต่ค่าจริงระหว่างตัวอย่างถึง 1.0
    func testTruePeakFindsInterSamplePeaks() {
        let x = (0..<4_800).map { Float(sin(Double.pi * Double($0) / 2 + Double.pi / 4)) }
        let meter = LevelMeter(sampleRate: sr)
        feed(meter, left: x, right: x)
        let r = meter.reading
        XCTAssertEqual(r.peakL, -3.01, accuracy: 0.05)                     // sample peak ต่ำกว่าจริง
        XCTAssertGreaterThan(r.truePeakMax, -0.5)                          // true-peak ใกล้ 0 dBTP
        XCTAssertLessThan(r.truePeakMax, 0.1)
        XCTAssertGreaterThan(r.truePeakMax, r.peakL + 2)
    }

    func testTruePeakEqualsSamplePeakForLowFrequency() {
        let x = TestDSP.sine(freq: 100, amplitude: 0.8, count: 48_000)
        let meter = LevelMeter(sampleRate: sr)
        feed(meter, left: x, right: x)
        XCTAssertEqual(meter.reading.truePeakMax, meter.reading.peakL, accuracy: 0.2)
    }

    func testClipLatchAndReset() {
        let meter = LevelMeter(sampleRate: sr)
        var x = [Float](repeating: 0.1, count: 2_048)
        x[500] = 1.0
        feed(meter, left: x, right: x)
        XCTAssertTrue(meter.reading.clipped)
        meter.resetPeaks()
        XCTAssertFalse(meter.reading.clipped)
        XCTAssertLessThanOrEqual(meter.reading.truePeakMax, LevelMath.floorDB + 0.01)
    }

    func testPeakHoldThenFall() {
        let meter = LevelMeter(sampleRate: sr)
        feed(meter, left: TestDSP.sine(freq: 440, amplitude: 0.9, count: 1_024), right: nil)
        let initial = meter.reading.holdL
        XCTAssertEqual(initial, -0.92, accuracy: 0.2)

        feed(meter, left: [Float](repeating: 0, count: 48_000), right: nil)           // เงียบ 1 วินาที
        XCTAssertEqual(meter.reading.holdL, initial, accuracy: 0.2, "ยังอยู่ในช่วง hold 1.5 วินาที")
        XCTAssertLessThan(meter.reading.peakL, initial - 15, "peak หลักตกเร็วกว่า hold")

        feed(meter, left: [Float](repeating: 0, count: 48_000 * 2), right: nil)       // รวมเงียบ 3 วินาที
        XCTAssertLessThan(meter.reading.holdL, -20)
        XCTAssertLessThan(meter.reading.peakL, -40)
    }

    func testCorrelation() {
        let a = TestDSP.noise(count: 48_000, amplitude: 0.5, seed: 1)
        let b = TestDSP.noise(count: 48_000, amplitude: 0.5, seed: 777)

        let same = LevelMeter(sampleRate: sr); feed(same, left: a, right: a)
        XCTAssertGreaterThan(same.reading.correlation, 0.95)

        let inverted = LevelMeter(sampleRate: sr); feed(inverted, left: a, right: a.map { -$0 })
        XCTAssertLessThan(inverted.reading.correlation, -0.95)

        let independent = LevelMeter(sampleRate: sr); feed(independent, left: a, right: b)
        XCTAssertLessThan(abs(independent.reading.correlation), 0.2)
    }

    func testMonoInputMirrorsToBothChannels() {
        let meter = LevelMeter(sampleRate: sr)
        feed(meter, left: TestDSP.sine(freq: 440, amplitude: 0.5, count: 9_600), right: nil)
        let r = meter.reading
        XCTAssertEqual(r.peakL, r.peakR, accuracy: 0.001)
        XCTAssertEqual(r.correlation, 1, accuracy: 0.05)
    }

    func testSilenceDoesNotProduceNaN() {
        let meter = LevelMeter(sampleRate: sr)
        feed(meter, left: [Float](repeating: 0, count: 9_600), right: [Float](repeating: 0, count: 9_600))
        let r = meter.reading
        for v in [r.peakL, r.rmsL, r.truePeak, r.truePeakMax, r.correlation] { XCTAssertTrue(v.isFinite) }
        XCTAssertEqual(r.peakL, LevelMath.floorDB, accuracy: 0.01)
    }
}
