import Foundation

/// ฟังก์ชันคณิตศาสตร์ของ Dynamics (ล้วน ๆ ไม่มี state เทสต์ง่าย ใช้ได้ใน audio thread)
enum DynamicsMath {
    private static let log2Of10Over20: Float = 0.166_096_4

    @inline(__always)
    static func dbToLinear(_ db: Float) -> Float { exp2f(db * log2Of10Over20) }

    /// พื้นที่ −180 dB กัน log(0)
    @inline(__always)
    static func linearToDB(_ linear: Float) -> Float { 20 * log10f(max(linear, 1e-9)) }

    /// ค่าคงที่ one-pole จากเวลา (ms): ค่าใหม่ = เป้า + coef × (ค่าเก่า − เป้า)
    static func smoothingCoefficient(ms: Float, sampleRate: Double) -> Float {
        guard ms > 0, sampleRate > 0 else { return 0 }
        return Float(exp(-1.0 / (Double(ms) * 0.001 * sampleRate)))
    }

    /// Compressor: จำนวน dB ที่ต้องลด (≥ 0) ตามเส้นโค้งสถิต พร้อม soft knee
    static func compressorReductionDB(levelDB: Float, thresholdDB: Float,
                                      ratio: Float, kneeDB: Float) -> Float {
        let slope = 1 - 1 / max(ratio, 1)
        let over = levelDB - thresholdDB
        let knee = max(kneeDB, 0)
        if over <= -knee / 2 { return 0 }
        if knee > 0 && over < knee / 2 {
            let t = over + knee / 2
            return slope * t * t / (2 * knee)
        }
        return slope * over
    }

    /// Gate/Expander (downward): จำนวน dB ที่ต้องลดเมื่อระดับต่ำกว่า threshold (≥ 0, ไม่เกิน range)
    static func expanderReductionDB(levelDB: Float, thresholdDB: Float,
                                    ratio: Float, rangeDB: Float) -> Float {
        let under = thresholdDB - levelDB
        guard under > 0 else { return 0 }
        return min(under * (max(ratio, 1) - 1), max(rangeDB, 0))
    }
}

/// ตัวทำให้ค่าลด gain (dB) เรียบ: ใช้ attack เมื่อเป้า > ค่าปัจจุบัน, ไม่งั้นใช้ release
struct GainSmoother {
    var value: Float = 0

    @inline(__always)
    mutating func step(target: Float, attack: Float, release: Float) -> Float {
        let coef = target > value ? attack : release
        value = target + coef * (value - target)
        return value
    }

    mutating func reset() { value = 0 }
}

/// Biquad แบบ Direct Form II Transposed (Double) สำหรับใช้ใน DSP core
struct BiquadFilter {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    var z1 = 0.0, z2 = 0.0

    mutating func set(_ c: BiquadCoefficients) {
        b0 = c.b0; b1 = c.b1; b2 = c.b2; a1 = c.a1; a2 = c.a2
    }

    mutating func reset() { z1 = 0; z2 = 0 }

    mutating func flushDenormals() {
        if abs(z1) < 1e-30 { z1 = 0 }
        if abs(z2) < 1e-30 { z2 = 0 }
    }

    @inline(__always)
    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}
