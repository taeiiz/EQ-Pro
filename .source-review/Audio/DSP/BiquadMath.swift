import Foundation

/// สัมประสิทธิ์ biquad แบบ normalize แล้ว (a0 = 1)
/// y[n] = b0·x[n] + b1·x[n-1] + b2·x[n-2] − a1·y[n-1] − a2·y[n-2]
struct BiquadCoefficients: Equatable {
    var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double

    static let identity = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
}

/// คณิตศาสตร์ฟิลเตอร์ตาม "Audio EQ Cookbook" ของ Robert Bristow-Johnson (RBJ)
/// ใช้ชุดเดียวกันทั้งตอนประมวลผลเสียง (AudioUnit) และตอนวาดกราฟ → กราฟตรงกับเสียงที่ได้ยิน
enum BiquadMath {

    // MARK: - สัมประสิทธิ์ของ 1 section

    static func coefficients(type: FilterType,
                             frequency: Double,
                             gainDB: Double,
                             q: Double,
                             sampleRate: Double) -> BiquadCoefficients {
        guard sampleRate > 0 else { return .identity }
        let f0 = min(max(frequency, 1), sampleRate * 0.49)
        let qv = min(max(q, 0.05), 40)
        let w0 = 2 * Double.pi * f0 / sampleRate
        let cosW = cos(w0)
        let sinW = sin(w0)
        let alpha = sinW / (2 * qv)
        let A = pow(10, gainDB / 40)

        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0

        switch type {
        case .peak:
            b0 = 1 + alpha * A;  b1 = -2 * cosW;  b2 = 1 - alpha * A
            a0 = 1 + alpha / A;  a1 = -2 * cosW;  a2 = 1 - alpha / A

        case .lowShelf:
            let beta = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) - (A - 1) * cosW + beta)
            b1 = 2 * A * ((A - 1) - (A + 1) * cosW)
            b2 = A * ((A + 1) - (A - 1) * cosW - beta)
            a0 = (A + 1) + (A - 1) * cosW + beta
            a1 = -2 * ((A - 1) + (A + 1) * cosW)
            a2 = (A + 1) + (A - 1) * cosW - beta

        case .highShelf:
            let beta = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) + (A - 1) * cosW + beta)
            b1 = -2 * A * ((A - 1) + (A + 1) * cosW)
            b2 = A * ((A + 1) + (A - 1) * cosW - beta)
            a0 = (A + 1) - (A - 1) * cosW + beta
            a1 = 2 * ((A - 1) - (A + 1) * cosW)
            a2 = (A + 1) - (A - 1) * cosW - beta

        case .lowPass:
            b0 = (1 - cosW) / 2;  b1 = 1 - cosW;  b2 = (1 - cosW) / 2
            a0 = 1 + alpha;       a1 = -2 * cosW; a2 = 1 - alpha

        case .highPass:
            b0 = (1 + cosW) / 2;  b1 = -(1 + cosW);  b2 = (1 + cosW) / 2
            a0 = 1 + alpha;       a1 = -2 * cosW;    a2 = 1 - alpha

        case .bandPass:   // constant 0 dB peak gain
            b0 = alpha;  b1 = 0;  b2 = -alpha
            a0 = 1 + alpha;  a1 = -2 * cosW;  a2 = 1 - alpha

        case .notch:
            b0 = 1;  b1 = -2 * cosW;  b2 = 1
            a0 = 1 + alpha;  a1 = -2 * cosW;  a2 = 1 - alpha

        case .allPass:
            b0 = 1 - alpha;  b1 = -2 * cosW;  b2 = 1 + alpha
            a0 = 1 + alpha;  a1 = -2 * cosW;  a2 = 1 - alpha
        }

        guard a0 != 0, a0.isFinite else { return .identity }
        let result = BiquadCoefficients(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
        // ไม่ใช้ array เพราะอาจถูกเรียกใน audio thread
        let finite = result.b0.isFinite && result.b1.isFinite && result.b2.isFinite
            && result.a1.isFinite && result.a2.isFinite
        return finite ? result : .identity
    }

    // MARK: - ทั้งแบนด์ (รวม slope แบบ cascade)

    /// Q ของแต่ละ section ของ Butterworth อันดับ N = 2·sections
    static func butterworthQs(sections: Int) -> [Double] {
        let order = Double(2 * sections)
        return (0..<sections).map { k in
            1 / (2 * cos(Double.pi * Double(2 * k + 1) / (2 * order)))
        }
    }

    /// รายการ biquad ของ 1 แบนด์ (ว่าง = ไม่มีผล)
    /// - HPF/LPF 12 dB ใช้ Q ของแบนด์; 24/48 dB ใช้ Butterworth cascade (ไม่ใช้ Q)
    static func sections(for band: BandConfig, sampleRate: Double) -> [BiquadCoefficients] {
        guard band.isEnabled else { return [] }
        let b = band.clamped()
        let f = Double(b.frequency)

        switch b.type {
        case .peak, .lowShelf, .highShelf:
            guard abs(b.gainDB) >= 0.001 else { return [] }   // 0 dB = ไม่มีผล ข้ามได้
            return [coefficients(type: b.type, frequency: f, gainDB: Double(b.gainDB),
                                 q: Double(b.q), sampleRate: sampleRate)]

        case .lowPass, .highPass:
            if b.slope == .db12 {
                return [coefficients(type: b.type, frequency: f, gainDB: 0,
                                     q: Double(b.q), sampleRate: sampleRate)]
            }
            return butterworthQs(sections: b.slope.sectionCount).map {
                coefficients(type: b.type, frequency: f, gainDB: 0, q: $0, sampleRate: sampleRate)
            }

        case .notch, .bandPass, .allPass:
            return [coefficients(type: b.type, frequency: f, gainDB: 0,
                                 q: Double(b.q), sampleRate: sampleRate)]
        }
    }

    // MARK: - Frequency response

    /// ขนาดของ response (dB) ที่ความถี่ f
    static func magnitudeDB(_ c: BiquadCoefficients, frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        let c1 = cos(w), s1 = sin(w)          // z⁻¹ = e^{-jw}
        let c2 = cos(2 * w), s2 = sin(2 * w)  // z⁻² = e^{-2jw}

        let numRe = c.b0 + c.b1 * c1 + c.b2 * c2
        let numIm = -(c.b1 * s1 + c.b2 * s2)
        let denRe = 1 + c.a1 * c1 + c.a2 * c2
        let denIm = -(c.a1 * s1 + c.a2 * s2)

        let num = numRe * numRe + numIm * numIm
        let den = denRe * denRe + denIm * denIm
        guard den > 0, num > 0 else { return -300 }
        return 10 * log10(num / den)
    }

    /// response รวมของหลายแบนด์ที่ความถี่ f (dB)
    static func totalResponseDB(bands: [BandConfig], frequency: Double, sampleRate: Double) -> Double {
        var total = 0.0
        for band in bands {
            for section in sections(for: band, sampleRate: sampleRate) {
                total += magnitudeDB(section, frequency: frequency, sampleRate: sampleRate)
            }
        }
        return total
    }

    /// จุดความถี่แบบ log-spaced สำหรับวาดกราฟ
    static func logFrequencies(count: Int, from low: Double = 20, to high: Double = 20_000) -> [Double] {
        guard count > 1 else { return [low] }
        let ratio = high / low
        return (0..<count).map { low * pow(ratio, Double($0) / Double(count - 1)) }
    }
}
