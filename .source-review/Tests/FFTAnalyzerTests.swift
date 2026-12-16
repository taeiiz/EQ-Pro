import AVFoundation
import XCTest
@testable import EQApp

final class FFTAnalyzerTests: XCTestCase {
    private let sr = TestDSP.sampleRate

    private func push(_ fft: FFTAnalyzer, _ x: [Float], chunk: Int? = nil) {
        x.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            let step = chunk ?? x.count
            var offset = 0
            while offset < x.count {
                let n = min(step, x.count - offset)
                fft.push(base + offset, count: n)
                offset += n
            }
        }
    }

    func testRejectsNonPowerOfTwoSizes() {
        XCTAssertNil(FFTAnalyzer(size: 1_000))
        XCTAssertNil(FFTAnalyzer(size: 8))
        XCTAssertNotNil(FFTAnalyzer(size: 4_096))
    }

    /// sine ที่ตรงกลาง bin พอดี: ต้องได้แอมพลิจูดถูกต้อง (0.5 → −6.02 dBFS) และอยู่ที่ bin เดียวกับความถี่
    func testBinCenteredSineHasCorrectAmplitudeAndBin() throws {
        for size in [4_096, 8_192] {
            let fft = try XCTUnwrap(FFTAnalyzer(size: size))
            let k = 200
            let freq = Double(k) * sr / Double(size)
            push(fft, TestDSP.sine(freq: freq, amplitude: 0.5, count: size))
            XCTAssertTrue(fft.isPrimed)
            let bins = fft.computeSpectrum()

            var peakIndex = 1
            for i in 1..<fft.binCount where bins[i] > bins[peakIndex] { peakIndex = i }
            XCTAssertEqual(peakIndex, k, "size=\(size)")
            XCTAssertEqual(bins[k], -6.02, accuracy: 0.05, "size=\(size)")
            XCTAssertEqual(bins[k + 1], -12.04, accuracy: 0.15, "Hann: bin ข้าง ๆ ต่ำกว่า 6 dB (แอมพลิจูด)")
            XCTAssertLessThan(bins[k + 50], -85, "sidelobe ของ Hann ต้องต่ำมาก")
        }
    }

    func testAmplitudeScalesWithLevel() throws {
        let fft = try XCTUnwrap(FFTAnalyzer(size: 4_096))
        let freq = 100 * sr / 4_096
        push(fft, TestDSP.sine(freq: freq, amplitude: 1.0, count: 4_096))
        XCTAssertEqual(fft.computeSpectrum()[100], 0, accuracy: 0.05)          // full-scale sine = 0 dBFS
        push(fft, TestDSP.sine(freq: freq, amplitude: 0.1, count: 4_096))
        XCTAssertEqual(fft.computeSpectrum()[100], -20, accuracy: 0.1)
    }

    func testNotPrimedUntilEnoughSamplesAndChunkingDoesNotMatter() throws {
        let a = try XCTUnwrap(FFTAnalyzer(size: 4_096))
        let b = try XCTUnwrap(FFTAnalyzer(size: 4_096))
        let x = TestDSP.sine(freq: 1_234, amplitude: 0.4, count: 4_096)
        push(a, Array(x.prefix(4_000)))
        XCTAssertFalse(a.isPrimed)
        push(a, Array(x.suffix(96)))
        XCTAssertTrue(a.isPrimed)

        push(b, x, chunk: 1_024)
        let sa = a.computeSpectrum(), sb = b.computeSpectrum()
        for i in 0..<2_048 { XCTAssertEqual(sa[i], sb[i], accuracy: 1e-3) }
    }

    func testSilenceStaysAtFloor() throws {
        let fft = try XCTUnwrap(FFTAnalyzer(size: 4_096))
        push(fft, [Float](repeating: 0, count: 4_096))
        let bins = fft.computeSpectrum()
        for i in 0..<fft.binCount { XCTAssertLessThanOrEqual(bins[i], -110) }
    }

    func testResetClearsState() throws {
        let fft = try XCTUnwrap(FFTAnalyzer(size: 4_096))
        push(fft, TestDSP.sine(freq: 1_000, amplitude: 0.5, count: 4_096))
        fft.reset()
        XCTAssertFalse(fft.isPrimed)
    }

    // MARK: Mapper

    func testMapperFindsTheRightDisplayPoint() throws {
        let fft = try XCTUnwrap(FFTAnalyzer(size: 4_096))
        push(fft, TestDSP.sine(freq: 1_000, amplitude: 0.5, count: 4_096))
        let mapper = SpectrumMapper(fftSize: 4_096, sampleRate: sr, points: 160)
        var out = [Float]()
        mapper.map(fft.computeSpectrum(), into: &out)
        XCTAssertEqual(out.count, 160)
        let best = out.indices.max { out[$0] < out[$1] } ?? 0
        let f = SpectrumMapper.frequency(ofPoint: best, points: 160, sampleRate: sr)
        XCTAssertEqual(f, 1_000, accuracy: 100)
        XCTAssertGreaterThan(out[best], -9)                       // ไม่หายไปในการแปลง
    }

    func testMapperKeepsNarrowPeaksInWideBands() {
        // ที่ความถี่สูง 1 จุดแสดงผลครอบคลุมหลาย bin → ต้องเก็บ "ค่าสูงสุด" ไม่ใช่ค่าเฉลี่ย
        let size = 4_096
        var bins = [Float](repeating: -100, count: size / 2)
        let k = Int(5_000.0 / (sr / Double(size)))
        bins[k] = 0
        let mapper = SpectrumMapper(fftSize: size, sampleRate: sr, points: 160)
        var out = [Float]()
        bins.withUnsafeBufferPointer { mapper.map($0.baseAddress!, into: &out) }
        XCTAssertEqual(out.max() ?? -999, 0, accuracy: 0.001)
        let best = out.indices.max { out[$0] < out[$1] } ?? 0
        XCTAssertEqual(SpectrumMapper.frequency(ofPoint: best, points: 160, sampleRate: sr), 5_000, accuracy: 500)
    }

    func testMapperHandlesLowSampleRate() {
        let mapper = SpectrumMapper(fftSize: 4_096, sampleRate: 22_050, points: 160)
        let bins = [Float](repeating: -50, count: 2_048)
        var out = [Float]()
        bins.withUnsafeBufferPointer { mapper.map($0.baseAddress!, into: &out) }
        XCTAssertEqual(out.count, 160)
        XCTAssertTrue(out.allSatisfy { $0 == -50 })
    }

    // MARK: AnalyzerEngine (ครบวงจรเหมือนที่ tap เรียก)

    private func feed(_ engine: AnalyzerEngine, left: [Float], right: [Float]?, block: Int = 1_024) {
        var offset = 0
        while offset < left.count {
            let n = min(block, left.count - offset)
            let l = Array(left[offset..<(offset + n)])
            let r = right.map { Array($0[offset..<(offset + n)]) }
            l.withUnsafeBufferPointer { lp in
                guard let lBase = lp.baseAddress else { return }
                if let r {
                    r.withUnsafeBufferPointer { rp in
                        engine.process(left: lBase, right: rp.baseAddress, frames: n, sampleRate: sr)
                    }
                } else {
                    engine.process(left: lBase, right: nil, frames: n, sampleRate: sr)
                }
            }
            offset += n
        }
    }

    func testEngineProducesSpectrumAndLevels() {
        let engine = AnalyzerEngine()
        let x = TestDSP.sine(freq: 1_000, amplitude: 0.5, count: 48_000)
        feed(engine, left: x, right: x)
        let snap = engine.snapshot()
        XCTAssertEqual(snap.spectrum.count, AnalyzerEngine.displayPoints)
        let best = snap.spectrum.indices.max { snap.spectrum[$0] < snap.spectrum[$1] } ?? 0
        XCTAssertEqual(SpectrumMapper.frequency(ofPoint: best, points: snap.spectrum.count, sampleRate: sr), 1_000, accuracy: 100)
        XCTAssertEqual(snap.level.peakL, -6.02, accuracy: 0.3)
        XCTAssertEqual(snap.level.momentary, -6.0, accuracy: 0.3)
        XCTAssertEqual(snap.level.correlation, 1, accuracy: 0.05)
    }

    func testEngineSettingsAndCommands() {
        let engine = AnalyzerEngine()
        let x = TestDSP.sine(freq: 440, amplitude: 0.5, count: 48_000)
        feed(engine, left: x, right: x)

        engine.setSpectrumEnabled(false)
        feed(engine, left: x, right: x, block: 2_048)
        XCTAssertTrue(engine.snapshot().spectrum.isEmpty)

        engine.setSpectrumEnabled(true)
        engine.setFFTSize(8_192)
        feed(engine, left: x, right: x)
        XCTAssertEqual(engine.snapshot().spectrum.count, AnalyzerEngine.displayPoints)

        engine.requestResetLoudness()
        feed(engine, left: Array(x.prefix(1_024)), right: Array(x.prefix(1_024)))
        XCTAssertEqual(engine.snapshot().level.integrated, LoudnessMeter.silence)

        engine.requestClearDisplay()
        XCTAssertTrue(engine.snapshot().spectrum.isEmpty)
    }

    func testEngineAcceptsAVAudioPCMBufferAndMono() throws {
        let engine = AnalyzerEngine()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
        buffer.frameLength = 1_024
        let tone = TestDSP.sine(freq: 2_000, amplitude: 0.5, count: 1_024)
        for c in 0..<2 {
            let p = try XCTUnwrap(buffer.floatChannelData?[c])
            for i in 0..<1_024 { p[i] = tone[i] }
        }
        for _ in 0..<10 { engine.process(buffer) }
        XCTAssertEqual(engine.snapshot().level.peakR, -6.02, accuracy: 0.3)

        // mono
        let monoFormat = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1))
        let monoBuffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: 512))
        monoBuffer.frameLength = 512
        engine.process(monoBuffer)         // ต้องไม่ crash
    }
}
