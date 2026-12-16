import Foundation

/// Brickwall limiter แบบ lookahead (sample-peak) — ท้ายสายเสมอ
///
/// อัลกอริทึม (รับประกันไม่เกิน ceiling):
/// 1. need[n]  = min(1, ceiling / peak[n])  (peak ข้ามทุกช่อง = stereo link)
/// 2. W[n]     = ค่าต่ำสุดของ need ในหน้าต่าง L+1 ตัวอย่างล่าสุด
/// 3. G[n]     = ค่าเฉลี่ยเคลื่อนที่ของ W ยาว L+1  → attack เป็นทางลาดยาว L ตัวอย่าง
/// 4. release  = one-pole (ไม่ปล่อยให้ gain ขึ้นเร็วกว่ากำหนด; ตอนลดลงใช้ค่า G ทันที)
/// 5. เสียงออก = เสียงที่ delay L ตัวอย่าง × gain แล้ว clamp ที่ ±ceiling เป็นด่านสุดท้าย
/// หน่วง L = 5 ms (รายงานผ่าน `latencySamples`) ไม่ allocate ใน process
final class LookaheadLimiterCore {
    static let maxChannels = 8
    static let lookaheadMS = 5.0
    private static let capacity = 4096            // ต้องเป็นกำลังสอง
    private static let mask = capacity - 1

    private let delay: UnsafeMutablePointer<Float>
    private let dqIdx: UnsafeMutablePointer<Int>
    private let dqVal: UnsafeMutablePointer<Float>
    private let avgRing: UnsafeMutablePointer<Float>

    private(set) var lookahead = 240
    private var pos = 0
    private var avgPos = 0
    private var sampleIndex = 0
    private var dqHead = 0
    private var dqCount = 0
    private var avgSum = 0.0
    private var gain: Float = 1
    private var ceiling: Float = 0.891
    private var releaseCoef: Float = 0.999

    /// การลด gain สูงสุดใน block ล่าสุด (dB, ค่าบวก)
    private(set) var blockReductionDB: Float = 0

    var latencySamples: Int { lookahead }

    init() {
        let cap = Self.capacity
        delay = .allocate(capacity: cap * Self.maxChannels)
        dqIdx = .allocate(capacity: cap)
        dqVal = .allocate(capacity: cap)
        avgRing = .allocate(capacity: cap)
        delay.initialize(repeating: 0, count: cap * Self.maxChannels)
        dqIdx.initialize(repeating: 0, count: cap)
        dqVal.initialize(repeating: 1, count: cap)
        avgRing.initialize(repeating: 1, count: cap)
        prepare(sampleRate: 48_000)
    }

    deinit {
        delay.deallocate(); dqIdx.deallocate(); dqVal.deallocate(); avgRing.deallocate()
    }

    func prepare(sampleRate: Double) {
        let l = Int(Self.lookaheadMS * 0.001 * sampleRate)
        lookahead = min(max(l, 1), Self.capacity - 2)
        reset()
    }

    func reset() {
        let cap = Self.capacity
        delay.update(repeating: 0, count: cap * Self.maxChannels)
        avgRing.update(repeating: 1, count: cap)
        pos = 0; avgPos = 0; sampleIndex = 0; dqHead = 0; dqCount = 0
        avgSum = Double(lookahead + 1)
        gain = 1
        blockReductionDB = 0
    }

    func setParams(ceilingLinear: Float, releaseCoef: Float) {
        ceiling = max(ceilingLinear, 1e-6)
        self.releaseCoef = min(max(releaseCoef, 0), 0.999_999)
    }

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        let cap = Self.capacity
        let mask = Self.mask
        let l = lookahead
        let avgLen = l + 1
        let ch = min(channelCount, Self.maxChannels)
        var minGain: Float = 1

        for i in 0..<frames {
            // 1) peak ขาเข้า + เขียนลง delay line
            var peak: Float = 0
            for c in 0..<ch {
                let x = channels[c][i]
                delay[c * cap + pos] = x
                let a = abs(x)
                if a > peak { peak = a }
            }
            let need: Float = peak > ceiling ? ceiling / peak : 1

            // 2) sliding minimum (monotonic deque)
            while dqCount > 0 {
                let back = (dqHead + dqCount - 1) & mask
                if dqVal[back] >= need { dqCount -= 1 } else { break }
            }
            let tail = (dqHead + dqCount) & mask
            dqIdx[tail] = sampleIndex
            dqVal[tail] = need
            dqCount += 1
            while dqIdx[dqHead] < sampleIndex - l {
                dqHead = (dqHead + 1) & mask
                dqCount -= 1
            }
            let w = dqVal[dqHead]

            // 3) moving average ของ W
            avgSum += Double(w) - Double(avgRing[avgPos])
            avgRing[avgPos] = w
            avgPos += 1
            if avgPos == avgLen { avgPos = 0 }
            if sampleIndex & 0xFFFF == 0 {                   // กัน error สะสม
                var s = 0.0
                for k in 0..<avgLen { s += Double(avgRing[k]) }
                avgSum = s
            }
            let gAvg = Float(avgSum / Double(avgLen))

            // 4) release
            gain = gAvg < gain ? gAvg : gAvg + releaseCoef * (gain - gAvg)
            if gain < minGain { minGain = gain }

            // 5) อ่านเสียงที่ delay แล้วคูณ gain + clamp
            let readPos = (pos - l + cap) & mask
            for c in 0..<ch {
                let y = delay[c * cap + readPos] * gain
                channels[c][i] = min(max(y, -ceiling), ceiling)
            }
            pos = (pos + 1) & mask
            sampleIndex += 1
        }
        blockReductionDB = -DynamicsMath.linearToDB(minGain)
    }
}
