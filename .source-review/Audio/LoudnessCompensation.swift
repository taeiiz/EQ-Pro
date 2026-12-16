import Foundation

/// เส้นโค้งความดังเท่ากันตาม ISO 226:2003 (ตารางพารามิเตอร์มาตรฐาน 29 ความถี่ 20 Hz–12.5 kHz)
enum ISO226 {
    private static let frequencies: [Double] = [20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630,
                                                800, 1_000, 1_250, 1_600, 2_000, 2_500, 3_150, 4_000, 5_000, 6_300, 8_000, 10_000, 12_500]
    private static let alpha: [Double] = [0.532, 0.506, 0.480, 0.455, 0.432, 0.409, 0.387, 0.367, 0.349, 0.330, 0.315, 0.301, 0.288,
                                          0.276, 0.267, 0.259, 0.253, 0.250, 0.246, 0.244, 0.243, 0.243, 0.243, 0.242, 0.242, 0.245,
                                          0.254, 0.271, 0.301]
    private static let lu: [Double] = [-31.6, -27.2, -23.0, -19.1, -15.9, -13.0, -10.3, -8.1, -6.2, -4.5, -3.1, -2.0, -1.1, -0.4,
                                       0.0, 0.3, 0.5, 0.0, -2.7, -4.1, -1.0, 1.7, 2.5, 1.2, -2.1, -7.1, -11.2, -10.7, -3.1]
    private static let tf: [Double] = [78.5, 68.7, 59.5, 51.1, 44.0, 37.5, 31.5, 26.5, 22.1, 17.9, 14.4, 11.4, 8.6, 6.2, 4.4,
                                       3.0, 2.2, 2.4, 3.5, 1.7, -1.3, -4.2, -6.0, -5.4, -1.5, 6.0, 12.6, 13.9, 12.3]

    /// ระดับ SPL (dB) ที่ฟังแล้วดังเท่า `phon` ที่ความถี่ตารางลำดับที่ i
    static func spl(tableIndex i: Int, phon: Double) -> Double {
        let af = 4.47e-3 * (pow(10, 0.025 * phon) - 1.15) + pow(0.4 * pow(10, (tf[i] + lu[i]) / 10 - 9), alpha[i])
        return 10 / alpha[i] * log10(af) - lu[i] + 94
    }

    /// SPL ที่ความถี่ใดก็ได้ (interpolate เชิงเส้นบนแกน log-frequency ระหว่างจุดตาราง)
    static func spl(frequency: Double, phon: Double) -> Double {
        let f = min(max(frequency, frequencies[0]), frequencies[frequencies.count - 1])
        var i = 0
        while i < frequencies.count - 2 && frequencies[i + 1] < f { i += 1 }
        let t = log(f / frequencies[i]) / log(frequencies[i + 1] / frequencies[i])
        let a = spl(tableIndex: i, phon: phon), b = spl(tableIndex: i + 1, phon: phon)
        return a + (b - a) * min(max(t, 0), 1)
    }

    /// gain (dB) ที่ต้องเพิ่มเพื่อให้รูปร่างความไวของหูที่ระดับฟัง `listening` ใกล้เคียงระดับอ้างอิง `reference`
    /// (ปรับให้ที่ 1 kHz = 0 dB)
    static func compensationDB(frequency: Double, listeningPhon: Double, referencePhon: Double = 80) -> Double {
        let atListening = spl(frequency: frequency, phon: listeningPhon) - spl(frequency: 1_000, phon: listeningPhon)
        let atReference = spl(frequency: frequency, phon: referencePhon) - spl(frequency: 1_000, phon: referencePhon)
        return atListening - atReference
    }
}

enum LoudnessCompensationFit {
    static let centers: [Float] = GraphicEQSpec.frequencies
    static let q: Float = 1.4

    /// ความถี่ที่ใช้ประเมินความพอดีของการ fit (log-spaced 25 Hz–16 kHz)
    static let evaluationFrequencies = BiquadMath.logFrequencies(count: 60, from: 25, to: 16_000)

    static func targetCurve(listeningPhon: Double, strength: Double) -> [Double] {
        evaluationFrequencies.map {
            min(max(strength * ISO226.compensationDB(frequency: $0, listeningPhon: listeningPhon), -6), 18)
        }
    }

    /// หา gain ของ peak filter 10 ตัว (octave) ให้ผลรวม (หน่วย dB บวกกันตรง ๆ เพราะ cascade) ใกล้เส้นโค้งเป้าหมาย
    /// วิธีวนปรับแบบ Jacobi หน่วง 0.6 (ตรวจใน Python แล้ว: RMS error ≈ 0.6 dB ที่ 60 phon, ≈ 1.1 dB ที่ 40 phon)
    static func bands(listeningPhon: Double, strength: Double, sampleRate: Double = 48_000) -> [BandConfig] {
        let frequencies = evaluationFrequencies
        let target = targetCurve(listeningPhon: listeningPhon, strength: strength)
        var bands = centers.map { BandConfig(type: .peak, frequency: $0, gainDB: 0, q: q) }

        for _ in 0..<60 {
            let current = frequencies.map { BiquadMath.totalResponseDB(bands: bands, frequency: $0, sampleRate: sampleRate) }
            var updated = bands
            var maxError = 0.0
            for i in bands.indices {
                var num = 0.0, den = 0.0
                for (j, f) in frequencies.enumerated() {
                    let weight = exp(-pow(log2(f / Double(bands[i].frequency)), 2) * 2)
                    num += weight * (target[j] - current[j])
                    den += weight
                }
                let err = den > 0 ? num / den : 0
                maxError = max(maxError, abs(err))
                updated[i].gainDB = Float(min(max(Double(bands[i].gainDB) + 0.6 * err, -12), 24))
            }
            bands = updated
            if maxError < 0.02 { break }
        }
        return bands
    }

    /// RMS ของความคลาดเคลื่อน (dB) ระหว่างเส้นโค้งที่ fit ได้กับเป้าหมาย
    static func fitError(bands: [BandConfig], listeningPhon: Double, strength: Double, sampleRate: Double = 48_000) -> Double {
        let target = targetCurve(listeningPhon: listeningPhon, strength: strength)
        let errors = zip(evaluationFrequencies, target).map { f, t in
            BiquadMath.totalResponseDB(bands: bands, frequency: f, sampleRate: sampleRate) - t
        }
        return (errors.reduce(0) { $0 + $1 * $1 } / Double(errors.count)).squareRoot()
    }
}
