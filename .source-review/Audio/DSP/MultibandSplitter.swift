import Foundation

/// ตัวแบ่งย่านความถี่ 2–5 ย่านด้วย Linkwitz-Riley 4th-order (LR4 = Butterworth 2 ตัวต่อกัน)
///
/// แบ่งแบบอนุกรม: lowⱼ = LR4-LP(rⱼ), rⱼ₊₁ = LR4-HP(rⱼ)
/// ผลรวมของ LR4 LP+HP เป็น all-pass อันดับ 2 (Q = 1/√2) จึงต้องชดเชยเฟสให้ย่านล่าง ๆ
/// ด้วย all-pass ของ crossover ที่อยู่สูงกว่า ผลรวมทุกย่านจึงได้ response ราบ (แต่เฟสหมุน)
final class MultibandSplitter {
    static let maxBands = 5
    static let maxChannels = 8
    /// 4 crossover × (lp1, lp2, hp1, hp2) = 16 + all-pass ชดเชย 4×4 = 16
    private static let perChannel = 32
    private static let butterworthQ = 0.707_106_78

    private let filters: UnsafeMutablePointer<BiquadFilter>
    private(set) var bandCount = 3

    init() {
        let n = Self.maxChannels * Self.perChannel
        filters = .allocate(capacity: n)
        filters.initialize(repeating: BiquadFilter(), count: n)
    }

    deinit {
        filters.deinitialize(count: Self.maxChannels * Self.perChannel)
        filters.deallocate()
    }

    @inline(__always) private func crossoverIndex(_ j: Int, _ k: Int) -> Int { j * 4 + k }
    @inline(__always) private func allpassIndex(_ j: Int, _ m: Int) -> Int { 16 + j * 4 + m }

    private static func pick(_ t: (Float, Float, Float, Float), _ i: Int) -> Float {
        switch i {
        case 0: return t.0
        case 1: return t.1
        case 2: return t.2
        default: return t.3
        }
    }

    /// ตั้งค่า crossover (ไม่ allocate จึงเรียกใน audio thread ได้) state ของฟิลเตอร์คงเดิม
    /// ยกเว้นเมื่อจำนวนย่านเปลี่ยน (ล้าง state)
    func configure(bandCount newCount: Int,
                   crossovers: (Float, Float, Float, Float),
                   sampleRate: Double) {
        let count = min(max(newCount, 2), Self.maxBands)
        let changed = count != bandCount
        bandCount = count

        for j in 0..<4 {
            let f = Double(Self.pick(crossovers, j))
            let lp = BiquadMath.coefficients(type: .lowPass, frequency: f, gainDB: 0,
                                             q: Self.butterworthQ, sampleRate: sampleRate)
            let hp = BiquadMath.coefficients(type: .highPass, frequency: f, gainDB: 0,
                                             q: Self.butterworthQ, sampleRate: sampleRate)
            let ap = BiquadMath.coefficients(type: .allPass, frequency: f, gainDB: 0,
                                             q: Self.butterworthQ, sampleRate: sampleRate)
            for c in 0..<Self.maxChannels {
                let base = filters + c * Self.perChannel
                base[crossoverIndex(j, 0)].set(lp)
                base[crossoverIndex(j, 1)].set(lp)
                base[crossoverIndex(j, 2)].set(hp)
                base[crossoverIndex(j, 3)].set(hp)
                for jj in 0..<4 { base[allpassIndex(jj, j)].set(ap) }   // AP ของ crossover j ใช้โดยย่านล่าง ๆ
            }
        }
        if changed { resetState() }
    }

    func resetState() {
        for i in 0..<(Self.maxChannels * Self.perChannel) { filters[i].reset() }
    }

    func flushDenormals() {
        for i in 0..<(Self.maxChannels * Self.perChannel) { filters[i].flushDenormals() }
    }

    /// แบ่ง 1 sample ของช่องสัญญาณ c ออกเป็นย่าน เขียนลง out[0..<bandCount]
    @inline(__always)
    func split(channel c: Int, input x: Double, bands out: UnsafeMutablePointer<Double>) {
        let base = filters + c * Self.perChannel
        let lastBand = bandCount - 1
        var r = x
        for j in 0..<lastBand {
            var lo = base[crossoverIndex(j, 0)].process(r)
            lo = base[crossoverIndex(j, 1)].process(lo)
            var hi = base[crossoverIndex(j, 2)].process(r)
            hi = base[crossoverIndex(j, 3)].process(hi)
            out[j] = lo
            r = hi
        }
        out[lastBand] = r

        // ชดเชยเฟส: ย่าน j ผ่าน all-pass ของ crossover ที่สูงกว่าทุกตัว
        for j in 0..<lastBand {
            var v = out[j]
            var m = j + 1
            while m < lastBand {
                v = base[allpassIndex(j, m)].process(v)
                m += 1
            }
            out[j] = v
        }
    }
}
