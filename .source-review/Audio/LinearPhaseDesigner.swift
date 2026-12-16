import Foundation

/// ออกแบบ FIR เฟสเชิงเส้น (symmetric) จาก magnitude response ของ Parametric EQ
/// ใช้ inverse DFT พร้อม fractional-delay phase factor และ Hann window
/// เป็น Type-II FIR จึงบังคับ Nyquist gain เป็นศูนย์ตามข้อจำกัดทางคณิตศาสตร์ของ even-length symmetric FIR
enum LinearPhaseDesigner {
    /// จำนวน tap ที่รองรับ (กำลังสอง)
    static func design(bands: [BandConfig], sampleRate: Double, taps n: Int) -> [Float] {
        guard n >= 16, n & (n - 1) == 0,
              sampleRate.isFinite, sampleRate > 0 else { return [] }
        let half = n / 2
        let groupDelay = Double(n - 1) / 2

        // Type-II linear-phase FIR (even tap count) มี Nyquist gain = 0 โดยนิยาม
        // จึงบังคับ bin Nyquist เป็นศูนย์เพื่อให้ impulse response สมมาตรจริง
        var amplitude = [Double](repeating: 1, count: half + 1)
        for k in 0..<half {
            let f = max(Double(k) * sampleRate / Double(n), 1)
            let db = BiquadMath.totalResponseDB(bands: bands, frequency: min(f, sampleRate * 0.499), sampleRate: sampleRate)
            amplitude[k] = pow(10, min(max(db, -80), 60) / 20)
        }
        amplitude[half] = 0

        // Inverse DFT พร้อม fractional-delay phase factor e^(-jω(N-1)/2).
        // ใช้ cosine sum เพื่อให้ผลเป็น real และสมมาตรรอบ (N-1)/2.
        var taps = [Float](repeating: 0, count: n)
        let windowDenominator = Double(n - 1)
        for i in 0..<n {
            let offset = Double(i) - groupDelay
            var sum = amplitude[0]
            if half > 1 {
                for k in 1..<half {
                    let phase = 2 * Double.pi * Double(k) * offset / Double(n)
                    sum += 2 * amplitude[k] * cos(phase)
                }
            }
            let window = 0.5 - 0.5 * cos(2 * Double.pi * Double(i) / windowDenominator)
            taps[i] = Float((sum / Double(n)) * window)
        }
        return taps
    }

    /// response (dB) ของ FIR ที่ความถี่ f (DFT โดยตรง ใช้ในเทสต์/ตรวจสอบ)
    static func responseDB(taps: [Float], frequency: Double, sampleRate: Double) -> Double {
        guard sampleRate.isFinite, sampleRate > 0, frequency.isFinite,
              !taps.isEmpty, taps.allSatisfy(\.isFinite) else { return -200 }
        let w = 2 * Double.pi * frequency / sampleRate
        var re = 0.0, im = 0.0
        for (n, h) in taps.enumerated() {
            re += Double(h) * cos(w * Double(n))
            im -= Double(h) * sin(w * Double(n))
        }
        return 10 * log10(max(re * re + im * im, 1e-30))
    }
}

/// โหมดเฟสของ Parametric EQ
enum EQPhaseMode: String, Codable, CaseIterable, Identifiable {
    case minimum, linear2048, linear4096

    var id: String { rawValue }

    /// จำนวน tap ของ FIR (nil = ใช้ biquad แบบ minimum-phase)
    var taps: Int? {
        switch self {
        case .minimum: return nil
        case .linear2048: return 2_048
        case .linear4096: return 4_096
        }
    }

    var title: String {
        switch self {
        case .minimum: return "Minimum-phase"
        case .linear2048: return "Linear-phase 2048"
        case .linear4096: return "Linear-phase 4096"
        }
    }

    /// ความหน่วงรวม (ms): block latency 512 samples + FIR group delay (taps−1)/2
    func latencyMS(sampleRate: Double) -> Double {
        guard let taps, sampleRate.isFinite, sampleRate > 0 else { return 0 }
        return (512 + Double(taps - 1) / 2) / sampleRate * 1_000
    }
}
