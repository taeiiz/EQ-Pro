import XCTest
@testable import EQApp

final class LimiterCoreTests: XCTestCase {
    private let sr = TestDSP.sampleRate

    private func makeLimiter(ceilingDB: Float = -1, releaseMS: Float = 80) -> LookaheadLimiterCore {
        let core = LookaheadLimiterCore()
        core.prepare(sampleRate: sr)
        core.setParams(ceilingLinear: DynamicsMath.dbToLinear(ceilingDB),
                       releaseCoef: DynamicsMath.smoothingCoefficient(ms: releaseMS, sampleRate: sr))
        return core
    }

    private func run(_ core: LookaheadLimiterCore, _ input: [Float], blockSize: Int = 512) -> [Float] {
        TestDSP.process(input, blockSize: blockSize) { ch, count, frames in
            core.process(channels: ch, channelCount: count, frames: frames)
        }
    }

    func testLatencyIsFiveMilliseconds() {
        XCTAssertEqual(makeLimiter().latencySamples, Int(0.005 * sr))
    }

    /// เกณฑ์ผ่านเฟส 4: boost +12 dB จาก -1 dBFS (peak ≈ 3.5) แล้วต้องไม่เกิน ceiling
    func testNoSampleExceedsCeilingAfterTwelveDBBoost() {
        let ceiling = DynamicsMath.dbToLinear(-1)
        let boosted = TestDSP.sine(freq: 440, amplitude: 0.891 * 3.981, count: 48_000)   // −1 dBFS + 12 dB
        let out = run(makeLimiter(ceilingDB: -1), boosted)
        XCTAssertLessThanOrEqual(TestDSP.peak(out), ceiling + 1e-6)
        XCTAssertGreaterThan(TestDSP.peak(out.suffix(24_000).map { $0 }), ceiling * 0.9, "ต้องไม่เงียบเกินไป")
    }

    func testSingleHugeSpikeIsCaught() {
        var x = TestDSP.sine(freq: 300, amplitude: 0.2, count: 24_000)
        x[12_000] = 12                       // transient ใหญ่
        x[12_001] = -12
        let ceiling = DynamicsMath.dbToLinear(-3)
        let out = run(makeLimiter(ceilingDB: -3), x)
        XCTAssertLessThanOrEqual(TestDSP.peak(out), ceiling + 1e-6)
    }

    func testQuietSignalPassesUnchangedAfterLatency() {
        let core = makeLimiter()
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.1, count: 12_000)
        let out = run(core, x)
        let l = core.latencySamples
        for n in 0..<(x.count - l) {
            XCTAssertEqual(out[n + l], x[n], accuracy: 1e-6)
        }
        XCTAssertEqual(core.blockReductionDB, 0, accuracy: 1e-3)
    }

    func testGainRecoversAfterLoudSection() {
        let core = makeLimiter(ceilingDB: -1, releaseMS: 50)
        var x = TestDSP.sine(freq: 440, amplitude: 4, count: 4_800)                 // ดัง 100 ms
        x += TestDSP.sine(freq: 440, amplitude: 0.1, count: 48_000)                 // เบา 1 s
        let out = run(core, x)
        let tail = TestDSP.rms(out.suffix(4_800))
        let expected = TestDSP.rms(x.suffix(4_800))
        XCTAssertEqual(tail, expected, accuracy: expected * 0.02, "gain ต้องกลับมาที่ 1 หลัง release")
    }

    func testBlockSizeDoesNotChangeOutput() {
        let x = TestDSP.sine(freq: 220, amplitude: 3, count: 9_600)
        let a = run(makeLimiter(), x, blockSize: 512)
        let b = run(makeLimiter(), x, blockSize: 37)
        XCTAssertEqual(a.count, b.count)
        for i in 0..<a.count { XCTAssertEqual(a[i], b[i], accuracy: 1e-6) }
    }

    func testDisabledLimiterDoesNotAlterSignalExceptDelay() {
        let core = LookaheadLimiterCore()
        core.prepare(sampleRate: sr)
        core.setParams(ceilingLinear: 1_000, releaseCoef: 0.9)    // = ปิด limiter
        let x = TestDSP.sine(freq: 500, amplitude: 5, count: 6_000)
        let out = run(core, x)
        let l = core.latencySamples
        for n in 0..<(x.count - l) { XCTAssertEqual(out[n + l], x[n], accuracy: 1e-5) }
    }
}
