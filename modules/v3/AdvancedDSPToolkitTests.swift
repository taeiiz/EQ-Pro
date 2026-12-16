import XCTest
@testable import EQApp

final class AdvancedDSPToolkitTests: XCTestCase {
    func testGainConversionsAndNormalization() {
        XCTAssertEqual(AdvancedDSPToolkit.dbToLinear(0), 1, accuracy: 0.0001)
        XCTAssertEqual(AdvancedDSPToolkit.linearToDB(1), 0, accuracy: 0.0001)
        let result = AdvancedDSPToolkit.normalizePeak([0.25, -0.5], targetDB: -6)
        XCTAssertEqual(AdvancedDSPToolkit.peak(result), AdvancedDSPToolkit.dbToLinear(-6), accuracy: 0.001)
    }
    func testStereoOperations() {
        XCTAssertEqual(AdvancedDSPToolkit.mono(left: [1, -1], right: [-1, 1]), [0, 0])
        let swapped = AdvancedDSPToolkit.swapChannels(left: [1], right: [2])
        XCTAssertEqual(swapped.left, [2]); XCTAssertEqual(swapped.right, [1])
        XCTAssertEqual(AdvancedDSPToolkit.stereoCorrelation(left: [1, 2, 3], right: [1, 2, 3]), 1, accuracy: 0.0001)
    }
    func testFrequencyAndTimingConversions() {
        XCTAssertEqual(AdvancedDSPToolkit.frequencyToMIDI(440), 69, accuracy: 0.0001)
        XCTAssertEqual(AdvancedDSPToolkit.midiToFrequency(69), 440, accuracy: 0.001)
        XCTAssertEqual(AdvancedDSPToolkit.samples(forMilliseconds: 100, sampleRate: 48_000), 4_800)
        XCTAssertEqual(AdvancedDSPToolkit.beatDuration(secondsPerMinute: 120), 0.5, accuracy: 0.0001)
    }
    func testDynamicsAndFiltersStayFinite() {
        XCTAssertTrue(AdvancedDSPToolkit.compressorGain(levelDB: 6, thresholdDB: -12, ratio: 4).isFinite)
        XCTAssertLessThanOrEqual(AdvancedDSPToolkit.limiterGain(peakDB: 3, ceilingDB: -1), 1)
        let filtered = AdvancedDSPToolkit.onePoleLowPass([0, 1, 0, -1], cutoffHz: 1000, sampleRate: 48_000)
        XCTAssertEqual(filtered.count, 4)
        XCTAssertTrue(filtered.allSatisfy(\.isFinite))
    }
    func testBufferAndQuantizationUtilities() {
        XCTAssertEqual(AdvancedDSPToolkit.trim([0, 1, 2, 3], start: 1, end: 3), [1, 2])
        XCTAssertEqual(AdvancedDSPToolkit.deinterleave([1, 10, 2, 20], channelCount: 2), [[1, 2], [10, 20]])
        XCTAssertEqual(AdvancedDSPToolkit.interleave([[1, 2], [10, 20]]), [1, 10, 2, 20])
        XCTAssertTrue(AdvancedDSPToolkit.quantize([0.2, -0.2], bitDepth: 16).allSatisfy(\.isFinite))
    }
}
