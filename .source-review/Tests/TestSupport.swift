import Foundation
@testable import EQApp

/// ตัวช่วยสร้างสัญญาณ/ประมวลผลแบบ offline สำหรับเทสต์ DSP
enum TestDSP {
    static let sampleRate = 48_000.0

    static func sine(freq: Double, amplitude: Float, count: Int, sampleRate: Double = TestDSP.sampleRate) -> [Float] {
        (0..<count).map { amplitude * Float(sin(2 * Double.pi * freq * Double($0) / sampleRate)) }
    }

    static func rms(_ x: ArraySlice<Float>) -> Float {
        guard !x.isEmpty else { return 0 }
        let sum = x.reduce(0.0) { $0 + Double($1) * Double($1) }
        return Float((sum / Double(x.count)).squareRoot())
    }

    static func peak(_ x: [Float]) -> Float { x.map { abs($0) }.max() ?? 0 }

    static func db(_ ratio: Float) -> Float { 20 * log10f(max(ratio, 1e-12)) }

    /// ป้อนสัญญาณเดียวกันเข้าทุกช่อง ประมวลผลเป็นบล็อก แล้วคืนช่องที่ 0
    static func process(_ input: [Float], channelCount: Int = 2, blockSize: Int = 512,
                        body: (UnsafeMutablePointer<UnsafeMutablePointer<Float>>, Int, Int) -> Void) -> [Float] {
        let buffers = (0..<channelCount).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: blockSize) }
        let table = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: channelCount)
        for c in 0..<channelCount { table[c] = buffers[c] }
        defer {
            buffers.forEach { $0.deallocate() }
            table.deallocate()
        }

        var output = [Float]()
        output.reserveCapacity(input.count)
        var offset = 0
        while offset < input.count {
            let n = min(blockSize, input.count - offset)
            for c in 0..<channelCount {
                for i in 0..<n { buffers[c][i] = input[offset + i] }
            }
            body(table, channelCount, n)
            for i in 0..<n { output.append(buffers[0][i]) }
            offset += n
        }
        return output
    }

    /// รัน DynamicsCore ด้วย settings ที่กำหนด
    static func runDynamics(_ settings: DynamicsSettings, input: [Float]) -> [Float] {
        let core = DynamicsCore()
        core.prepare(sampleRate: sampleRate)
        core.apply(DynamicsParams.make(from: settings, sampleRate: sampleRate))
        return process(input) { ch, count, frames in
            core.process(channels: ch, channelCount: count, frames: frames)
        }
    }

    /// อัตราส่วนระดับ (dB) ของ 0.2 วินาทีสุดท้าย: output เทียบ input
    static func tailGainDB(input: [Float], output: [Float]) -> Float {
        let n = Int(sampleRate * 0.2)
        let a = rms(input.suffix(n))
        let b = rms(output.suffix(n))
        return db(b / max(a, 1e-12))
    }
}

extension TestDSP {
    /// สัญญาณรบกวนแบบกำหนดผลได้ (LCG) ช่วง ±amplitude
    static func noise(count: Int, amplitude: Float, seed: UInt32 = 12_345) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return (Float(state >> 8) / Float(1 << 24) * 2 - 1) * amplitude
        }
    }

    /// แอมพลิจูดของความถี่ freq ในสัญญาณ (Goertzel)
    static func amplitude(of x: ArraySlice<Float>, atFrequency freq: Double,
                          sampleRate: Double = TestDSP.sampleRate) -> Float {
        let w = 2 * Double.pi * freq / sampleRate
        var re = 0.0, im = 0.0
        for (n, v) in x.enumerated() {
            re += Double(v) * cos(w * Double(n))
            im -= Double(v) * sin(w * Double(n))
        }
        return Float(2 * (re * re + im * im).squareRoot() / Double(max(x.count, 1)))
    }

    /// ป้อน L/R แยกกัน ประมวลผลเป็นบล็อก แล้วคืน (L, R)
    static func processStereo(left: [Float], right: [Float], blockSize: Int = 512,
                              body: (UnsafeMutablePointer<UnsafeMutablePointer<Float>>, Int, Int) -> Void)
        -> (left: [Float], right: [Float]) {
        let bufL = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
        let bufR = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
        let table = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: 2)
        table[0] = bufL; table[1] = bufR
        defer { bufL.deallocate(); bufR.deallocate(); table.deallocate() }

        var outL = [Float](), outR = [Float]()
        var offset = 0
        let total = min(left.count, right.count)
        while offset < total {
            let n = min(blockSize, total - offset)
            for i in 0..<n { bufL[i] = left[offset + i]; bufR[i] = right[offset + i] }
            body(table, 2, n)
            for i in 0..<n { outL.append(bufL[i]); outR.append(bufR[i]) }
            offset += n
        }
        return (outL, outR)
    }

    /// รัน EffectsCore ด้วย settings ที่กำหนด (stereo)
    static func runEffects(_ settings: EffectsSettings, left: [Float], right: [Float],
                           blockSize: Int = 512) -> (left: [Float], right: [Float]) {
        let core = EffectsCore()
        core.prepare(sampleRate: sampleRate, maxFrames: blockSize)
        core.apply(EffectsParams.make(from: settings))
        return processStereo(left: left, right: right, blockSize: blockSize) { ch, count, frames in
            core.process(channels: ch, channelCount: count, frames: frames)
        }
    }
}
