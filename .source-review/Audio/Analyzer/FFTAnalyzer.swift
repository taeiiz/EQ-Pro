import Accelerate
import Foundation

/// Spectrum analyzer ด้วย vDSP (real FFT) + หน้าต่าง Hann
/// - เก็บตัวอย่างล่าสุด N ตัว (ring) แล้วคำนวณสเปกตรัมเป็น dBFS ต่อ bin (sine แอมพลิจูด 1.0 = 0 dBFS)
/// - ไม่ thread-safe: ให้เรียกจาก thread เดียว (tap)
final class FFTAnalyzer {
    let size: Int
    var binCount: Int { size / 2 }
    /// true เมื่อมีตัวอย่างครบ N ตัวแล้ว
    private(set) var isPrimed = false

    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let window: UnsafeMutablePointer<Float>
    private let ring: UnsafeMutablePointer<Float>
    private let windowed: UnsafeMutablePointer<Float>
    private let realPart: UnsafeMutablePointer<Float>
    private let imagPart: UnsafeMutablePointer<Float>
    private let spectrum: UnsafeMutablePointer<Float>
    private var ringPosition = 0
    private var received = 0

    /// size ต้องเป็นกำลังสอง (เช่น 4096, 8192)
    init?(size: Int) {
        guard size >= 16, size & (size - 1) == 0 else { return nil }
        let n = vDSP_Length(size.trailingZeroBitCount)
        guard let setup = vDSP_create_fftsetup(n, FFTRadix(kFFTRadix2)) else { return nil }
        self.size = size
        self.log2n = n
        self.setup = setup
        window = .allocate(capacity: size)
        ring = .allocate(capacity: size)
        windowed = .allocate(capacity: size)
        realPart = .allocate(capacity: size / 2)
        imagPart = .allocate(capacity: size / 2)
        spectrum = .allocate(capacity: size / 2)
        ring.initialize(repeating: 0, count: size)
        windowed.initialize(repeating: 0, count: size)
        realPart.initialize(repeating: 0, count: size / 2)
        imagPart.initialize(repeating: 0, count: size / 2)
        spectrum.initialize(repeating: LevelMath.floorDB, count: size / 2)
        for i in 0..<size {                          // Hann แบบ periodic: ผลรวม = N/2 (coherent gain 0.5)
            window[i] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(size)))
        }
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        window.deallocate(); ring.deallocate(); windowed.deallocate()
        realPart.deallocate(); imagPart.deallocate(); spectrum.deallocate()
    }

    func reset() {
        ring.update(repeating: 0, count: size)
        ringPosition = 0
        received = 0
        isPrimed = false
    }

    func push(_ samples: UnsafePointer<Float>, count: Int) {
        for i in 0..<count {
            ring[ringPosition] = samples[i]
            ringPosition += 1
            if ringPosition == size { ringPosition = 0 }
        }
        received = min(received + count, size)
        if received >= size { isPrimed = true }
    }

    /// สเปกตรัม dBFS ของ bin 0 ..< N/2 (ชี้ไปยัง buffer ภายใน ใช้ก่อนเรียก compute ครั้งถัดไป)
    func computeSpectrum() -> UnsafePointer<Float> {
        // เรียงตัวอย่างตามเวลา (เก่าสุดก่อน) แล้วคูณหน้าต่าง
        for i in 0..<size {
            var idx = ringPosition + i
            if idx >= size { idx -= size }
            windowed[i] = ring[idx] * window[i]
        }

        var split = DSPSplitComplex(realp: realPart, imagp: imagPart)
        windowed.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) {
            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(size / 2))
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))

        // vDSP real FFT ให้ค่า 2× ของ DFT จริง → แอมพลิจูด = |X| / (N × coherentGain 0.5)
        let scale = 1 / (Float(size) * 0.5)
        for k in 1..<(size / 2) {
            let re = realPart[k], im = imagPart[k]
            let amplitude = (re * re + im * im).squareRoot() * scale
            spectrum[k] = LevelMath.db(amplitude)
        }
        spectrum[0] = spectrum[1]
        return UnsafePointer(spectrum)
    }
}

/// แปลง bin เชิงเส้นของ FFT → จุดแสดงผลแบบ log (20 Hz … 20 kHz)
/// - ช่วงที่แคบกว่า 1 bin ใช้การ interpolate · ช่วงกว้างใช้ค่าสูงสุดของ bin ในช่วงนั้น
struct SpectrumMapper {
    let points: Int
    private var lowBin: [Int]
    private var highBin: [Int]
    private var fraction: [Float]
    private var interpolate: [Bool]

    init(fftSize: Int, sampleRate: Double, points: Int = 160,
         minFrequency: Double = 20, maxFrequency: Double = 20_000) {
        self.points = points
        lowBin = Array(repeating: 1, count: points)
        highBin = Array(repeating: 1, count: points)
        fraction = Array(repeating: 0, count: points)
        interpolate = Array(repeating: true, count: points)

        let top = min(maxFrequency, sampleRate / 2 * 0.98)
        let ratio = top / minFrequency
        let binHz = sampleRate / Double(fftSize)
        let lastBin = fftSize / 2 - 1
        for i in 0..<points {
            let f0 = minFrequency * pow(ratio, Double(i) / Double(points))
            let f1 = minFrequency * pow(ratio, Double(i + 1) / Double(points))
            let b0 = f0 / binHz, b1 = f1 / binHz
            if b1 - b0 < 1 {
                let center = (b0 + b1) / 2
                let lo = min(max(Int(floor(center)), 1), lastBin - 1)
                lowBin[i] = lo
                highBin[i] = lo + 1
                fraction[i] = Float(min(max(center - Double(lo), 0), 1))
                interpolate[i] = true
            } else {
                lowBin[i] = min(max(Int(ceil(b0)), 1), lastBin)
                highBin[i] = min(max(Int(floor(b1)), lowBin[i]), lastBin)
                interpolate[i] = false
            }
        }
    }

    func map(_ bins: UnsafePointer<Float>, into out: inout [Float]) {
        if out.count != points { out = [Float](repeating: LevelMath.floorDB, count: points) }
        for i in 0..<points {
            if interpolate[i] {
                out[i] = bins[lowBin[i]] * (1 - fraction[i]) + bins[highBin[i]] * fraction[i]
            } else {
                var m = bins[lowBin[i]]
                var k = lowBin[i] + 1
                while k <= highBin[i] { m = max(m, bins[k]); k += 1 }
                out[i] = m
            }
        }
    }

    /// ความถี่กลางของจุดแสดงผล (Hz) ใช้ในเทสต์/วาดป้ายกำกับ
    static func frequency(ofPoint i: Int, points: Int, sampleRate: Double,
                          minFrequency: Double = 20, maxFrequency: Double = 20_000) -> Double {
        let top = min(maxFrequency, sampleRate / 2 * 0.98)
        return minFrequency * pow(top / minFrequency, (Double(i) + 0.5) / Double(points))
    }
}
