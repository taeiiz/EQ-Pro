import XCTest
@testable import EQApp

final class AdvancedDSPAnalysisTests: XCTestCase {
    func testSilenceAndTrimTools() {
        let x: [Float] = [0, 0, 0.5, -0.5, 0, 0]
        XCTAssertEqual(AdvancedDSPToolkit.trimSilence(x, thresholdDB: -40), [0.5, -0.5])
        XCTAssertEqual(AdvancedDSPToolkit.silenceRanges(x, thresholdDB: -40), [0..<2, 4..<6])
        XCTAssertTrue(AdvancedDSPToolkit.isSilent([0, 0, 0]))
    }
    func testWindowAndMovingMeters() {
        let x: [Float] = [1, 1, 0, 0]
        XCTAssertEqual(AdvancedDSPToolkit.movingAverage(x, windowSize: 2), [1, 1, 0.5, 0])
        XCTAssertEqual(AdvancedDSPToolkit.rmsByWindows(x, windowSize: 2).count, 2)
        XCTAssertEqual(AdvancedDSPToolkit.windowBlackman(count: 8).count, 8)
        XCTAssertEqual(AdvancedDSPToolkit.applyHannWindow(x).count, x.count)
    }
    func testResamplingAndCrossfade() {
        XCTAssertEqual(AdvancedDSPToolkit.resampleLinear([0, 1], outputCount: 3), [0, 0.5, 1])
        XCTAssertEqual(AdvancedDSPToolkit.downsample([0, 1, 2, 3], factor: 2), [0, 2])
        XCTAssertEqual(AdvancedDSPToolkit.upsampleHold([1, 2], factor: 2), [1, 1, 2, 2])
        XCTAssertEqual(AdvancedDSPToolkit.crossfade([1, 1], [0, 0], fadeSamples: 1).count, 3)
    }
    func testStereoLinkedGainAndPCM() {
        let out = AdvancedDSPToolkit.normalizeStereoLinked(left: [0.5], right: [1], targetDB: -6)
        XCTAssertEqual(AdvancedDSPToolkit.peak(out.right), AdvancedDSPToolkit.dbToLinear(-6), accuracy: 0.001)
        XCTAssertEqual(AdvancedDSPToolkit.floatFromPCM16(AdvancedDSPToolkit.pcm16([0, 0.5, -0.5])).count, 3)
        XCTAssertEqual(AdvancedDSPToolkit.signalToNoiseDB(signal: [1, 1], noise: [0.1, 0.1]), 20, accuracy: 0.01)
    }
    func testEnvelopeAndClippingDiagnostics() {
        let env = AdvancedDSPToolkit.envelopeFollower([0, 1, 0], attackMS: 1, releaseMS: 100, sampleRate: 48_000)
        XCTAssertEqual(env.count, 3)
        XCTAssertFalse(AdvancedDSPToolkit.clippingRuns([0, 0.5, 1, 1, 0]).isEmpty)
        XCTAssertEqual(AdvancedDSPToolkit.zeroCrossingIndices([-1, 1, -1]), [1, 2])
    }
}
