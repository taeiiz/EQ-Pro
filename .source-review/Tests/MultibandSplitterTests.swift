import XCTest
@testable import EQApp

final class MultibandSplitterTests: XCTestCase {
    private let sr = TestDSP.sampleRate

    private func makeSplitter(bands: Int) -> MultibandSplitter {
        let s = MultibandSplitter()
        s.configure(bandCount: bands, crossovers: (150, 800, 4_000, 10_000), sampleRate: sr)
        return s
    }

    /// คืน (ผลรวมทุกย่าน, ผลลัพธ์รายย่าน)
    private func split(_ splitter: MultibandSplitter, _ x: [Float]) -> (sum: [Float], bands: [[Float]]) {
        let n = splitter.bandCount
        let buf = UnsafeMutablePointer<Double>.allocate(capacity: 5)
        defer { buf.deallocate() }
        var sum = [Float](), bands = [[Float]](repeating: [], count: n)
        for v in x {
            splitter.split(channel: 0, input: Double(v), bands: buf)
            var acc = 0.0
            for b in 0..<n { acc += buf[b]; bands[b].append(Float(buf[b])) }
            sum.append(Float(acc))
        }
        return (sum, bands)
    }

    /// ผลรวมของ LR4 ที่ชดเชยเฟสแล้วต้องราบ (all-pass): แอมพลิจูดเท่าเดิมทุกความถี่
    func testSumIsFlatForAllBandCounts() {
        for bands in 3...5 {
            for f in [40.0, 100, 150, 400, 800, 2_000, 4_000, 7_000, 10_000, 15_000] {
                let x = TestDSP.sine(freq: f, amplitude: 0.5, count: 48_000)
                let result = split(makeSplitter(bands: bands), x)
                let gain = TestDSP.db(TestDSP.rms(result.sum.suffix(9_600)) / TestDSP.rms(x.suffix(9_600)))
                XCTAssertEqual(gain, 0, accuracy: 0.1, "bands=\(bands) f=\(f)")
            }
        }
    }

    func testBandsSeparateFrequencies() {
        // 3 ย่าน: crossover 150 / 800
        let tone = { (f: Double) in TestDSP.sine(freq: f, amplitude: 0.5, count: 48_000) }
        let low = split(makeSplitter(bands: 3), tone(40)).bands
        let high = split(makeSplitter(bands: 3), tone(10_000)).bands

        func level(_ x: [Float]) -> Float { TestDSP.rms(x.suffix(9_600)) }
        let ref = TestDSP.rms(tone(40).suffix(9_600))
        XCTAssertGreaterThan(level(low[0]), ref * 0.9)           // เสียงต่ำอยู่ย่าน 0
        XCTAssertLessThan(TestDSP.db(level(low[2]) / ref), -40)  // ไม่รั่วไปย่านสูง
        XCTAssertGreaterThan(level(high[2]), TestDSP.rms(tone(10_000).suffix(9_600)) * 0.9)
        XCTAssertLessThan(TestDSP.db(level(high[0]) / TestDSP.rms(tone(10_000).suffix(9_600))), -40)
    }

    func testChannelsAreIndependent() {
        let s = makeSplitter(bands: 3)
        let buf = UnsafeMutablePointer<Double>.allocate(capacity: 5)
        defer { buf.deallocate() }
        for i in 0..<2_000 {
            s.split(channel: 0, input: sin(Double(i) * 0.05), bands: buf)
        }
        // ช่อง 1 ยังไม่เคยมีสัญญาณ → ป้อน 0 ต้องได้ 0 ทุกย่าน
        s.split(channel: 1, input: 0, bands: buf)
        for b in 0..<3 { XCTAssertEqual(buf[b], 0, accuracy: 1e-12) }
    }
}
