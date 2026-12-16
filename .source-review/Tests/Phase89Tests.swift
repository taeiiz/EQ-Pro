import XCTest
@testable import EQApp

final class Phase89Tests: XCTestCase {
    func testNormalizationGainAndClippingProtection() {
        let result = LoudnessResult(integratedLUFS: -20, samplePeakDB: -2, analyzedSeconds: 180)
        XCTAssertEqual(NormalizationMath.gainDB(for: result, targetLUFS: -14, preventClipping: false), 6, accuracy: 1e-9)
        XCTAssertEqual(NormalizationMath.gainDB(for: result, targetLUFS: -14, preventClipping: true), 1, accuracy: 1e-9)
    }

    func testNormalizationSilenceDoesNotAmplify() {
        let silent = LoudnessResult(integratedLUFS: -200, samplePeakDB: -200, analyzedSeconds: 10)
        XCTAssertEqual(NormalizationMath.gainDB(for: silent, targetLUFS: -14, preventClipping: false), 0)
    }

    func testISO226CompensationIsZeroAtOneKilohertz() {
        for phon in [40.0, 60.0, 80.0] {
            XCTAssertEqual(ISO226.compensationDB(frequency: 1_000, listeningPhon: phon), 0, accuracy: 1e-9)
        }
    }

    func testISO226AddsBassAtQuietListeningLevel() {
        XCTAssertGreaterThan(ISO226.compensationDB(frequency: 40, listeningPhon: 40), 0)
    }

    func testLinearPhaseFlatFilterIsSymmetricAndUnityGain() {
        let taps = LinearPhaseDesigner.design(bands: [], sampleRate: 48_000, taps: 2_048)
        XCTAssertEqual(taps.count, 2_048)
        for i in 0..<taps.count {
            XCTAssertEqual(taps[i], taps[taps.count - 1 - i], accuracy: 1e-6)
        }
        XCTAssertEqual(LinearPhaseDesigner.responseDB(taps: taps, frequency: 1_000, sampleRate: 48_000), 0, accuracy: 0.05)
        XCTAssertLessThan(LinearPhaseDesigner.responseDB(taps: taps, frequency: 24_000, sampleRate: 48_000), -80)
    }

    func testLinearPhasePeakResponseTracksParametricEQ() {
        let band = BandConfig(type: .peak, frequency: 1_000, gainDB: 6, q: 1)
        let taps = LinearPhaseDesigner.design(bands: [band], sampleRate: 48_000, taps: 4_096)
        XCTAssertEqual(taps.count, 4_096)

        for frequency in [100.0, 500, 1_000, 1_500, 3_000, 10_000] {
            let expected = BiquadMath.totalResponseDB(bands: [band], frequency: frequency, sampleRate: 48_000)
            let actual = LinearPhaseDesigner.responseDB(taps: taps, frequency: frequency, sampleRate: 48_000)
            XCTAssertEqual(actual, expected, accuracy: 0.05, "FIR response mismatch at \(frequency) Hz")
        }
    }

    func testLinearPhaseRejectsInvalidDesignInputs() {
        XCTAssertTrue(LinearPhaseDesigner.design(bands: [], sampleRate: .infinity, taps: 2_048).isEmpty)
        XCTAssertTrue(LinearPhaseDesigner.design(bands: [], sampleRate: 48_000, taps: 1_000).isEmpty)
        XCTAssertEqual(LinearPhaseDesigner.responseDB(taps: [], frequency: 1_000, sampleRate: 48_000), -200)
        XCTAssertEqual(EQPhaseMode.linear2048.latencyMS(sampleRate: .infinity), 0)
    }

    func testLinearPhaseModesReportExpectedLatency() {
        XCTAssertEqual(EQPhaseMode.minimum.latencyMS(sampleRate: 48_000), 0)
        XCTAssertEqual(EQPhaseMode.linear2048.latencyMS(sampleRate: 48_000), 31.9896, accuracy: 0.01)
        XCTAssertEqual(EQPhaseMode.linear4096.latencyMS(sampleRate: 48_000), 53.3229, accuracy: 0.01)
    }

    func testTrackStableKeyIsDeterministicAndDistinctAcrossProviders() {
        let a = Track(title: "Song", artist: "Artist", duration: 120, sourceID: "jamendo", externalID: "123")
        let b = Track(title: "Different title", artist: "Artist", duration: 90, sourceID: "jamendo", externalID: "123")
        let c = Track(title: "Song", artist: "Artist", duration: 120, sourceID: "archive", externalID: "123")
        XCTAssertEqual(a.stableKey, b.stableKey)
        XCTAssertNotEqual(a.stableKey, c.stableKey)
    }

    func testSleepFadeIsUnityUntilFinalWindowAndEndsAtZero() {
        XCTAssertEqual(SleepFade.gain(remaining: 20, duration: 10), 1)
        XCTAssertEqual(SleepFade.gain(remaining: 0, duration: 10), 0)
        XCTAssertGreaterThan(SleepFade.gain(remaining: 5, duration: 10), 0)
        XCTAssertLessThan(SleepFade.gain(remaining: 5, duration: 10), 1)
    }
}
