import Foundation

/// Pure, allocation-conscious audio utilities used by EQApp's advanced tools.
/// All functions sanitize non-finite input and keep sample output bounded where appropriate.
enum AdvancedDSPToolkit {
    static func clamp(_ x: Float, _ lo: Float, _ hi: Float) -> Float {
        x.isFinite ? min(max(x, lo), hi) : 0
    }
    static func dbToLinear(_ db: Float) -> Float { pow(10, clamp(db, -120, 24) / 20) }
    static func linearToDB(_ value: Float, floorDB: Float = -120) -> Float {
        guard value.isFinite, value > 0 else { return floorDB }
        return max(floorDB, 20 * log10(value))
    }
    static func peak(_ x: [Float]) -> Float { x.reduce(Float.zero) { max($0, abs($1.isFinite ? $1 : 0)) } }
    static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        return sqrt(x.reduce(Float.zero) { $0 + (($1.isFinite ? $1 : 0) * ($1.isFinite ? $1 : 0)) } / Float(x.count))
    }
    static func crestFactorDB(_ x: [Float]) -> Float { linearToDB(peak(x) / max(rms(x), 1e-9)) }
    static func dcOffset(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        return x.reduce(Float.zero) { $0 + ($1.isFinite ? $1 : 0) } / Float(x.count)
    }
    static func zeroCrossingRate(_ x: [Float]) -> Float {
        guard x.count > 1 else { return 0 }
        var crossings = 0
        for i in 1..<x.count where (x[i - 1] < 0 && x[i] >= 0) || (x[i - 1] >= 0 && x[i] < 0) { crossings += 1 }
        return Float(crossings) / Float(x.count - 1)
    }
    static func clippedSampleCount(_ x: [Float], ceiling: Float = 0.999) -> Int {
        let c = clamp(ceiling, 0.01, 1)
        return x.reduce(0) { $0 + (($1.isFinite && abs($1) >= c) ? 1 : 0) }
    }
    static func headroomDB(_ x: [Float]) -> Float { linearToDB(max(0, 1 - peak(x))) }
    static func applyGain(_ x: [Float], db: Float) -> [Float] {
        let g = dbToLinear(db)
        return x.map { clamp(($0.isFinite ? $0 : 0) * g, -8, 8) }
    }
    static func normalizePeak(_ x: [Float], targetDB: Float = -1) -> [Float] {
        let p = peak(x)
        guard p > 1e-9 else { return x.map { $0.isFinite ? $0 : 0 } }
        return applyGain(x, db: clamp(targetDB, -24, 0) - linearToDB(p))
    }
    static func hardClip(_ x: [Float], ceiling: Float = 1) -> [Float] {
        let c = clamp(ceiling, 0.05, 1)
        return x.map { clamp($0, -c, c) }
    }
    static func softClip(_ x: [Float], drive: Float = 1) -> [Float] {
        let d = clamp(drive, 0.1, 12)
        let norm = tanh(d)
        return x.map { tanh(($0.isFinite ? $0 : 0) * d) / norm }
    }
    static func removeDC(_ x: [Float]) -> [Float] {
        let dc = dcOffset(x)
        return x.map { clamp(($0.isFinite ? $0 : 0) - dc, -8, 8) }
    }
    static func fade(_ x: [Float], fadeInSamples: Int, fadeOutSamples: Int) -> [Float] {
        guard !x.isEmpty else { return [] }
        let n = x.count
        return x.enumerated().map { i, sample in
            var gain: Float = 1
            if fadeInSamples > 1 && i < fadeInSamples { gain = min(gain, Float(i) / Float(fadeInSamples - 1)) }
            if fadeOutSamples > 1 && i >= n - fadeOutSamples {
                gain = min(gain, Float(n - 1 - i) / Float(fadeOutSamples - 1))
            }
            return (sample.isFinite ? sample : 0) * gain
        }
    }
    static func mix(_ a: [Float], _ b: [Float], amount: Float = 0.5) -> [Float] {
        let n = min(a.count, b.count), t = clamp(amount, 0, 1)
        return (0..<n).map { clamp((a[$0].isFinite ? a[$0] : 0) * (1 - t) + (b[$0].isFinite ? b[$0] : 0) * t, -8, 8) }
    }
    static func mono(left: [Float], right: [Float]) -> [Float] {
        let n = min(left.count, right.count)
        return (0..<n).map { (left[$0] + right[$0]) * 0.5 }
    }
    static func swapChannels(left: [Float], right: [Float]) -> (left: [Float], right: [Float]) { (right, left) }
    static func invertPolarity(_ x: [Float]) -> [Float] { x.map { -$0 } }
    static func balance(left: [Float], right: [Float], value: Float) -> (left: [Float], right: [Float]) {
        let gains = panGains(clamp(value, -1, 1))
        return (left.map { clamp($0 * gains.left, -8, 8) }, right.map { clamp($0 * gains.right, -8, 8) })
    }
    static func stereoWidth(left: [Float], right: [Float], percent: Float) -> (left: [Float], right: [Float]) {
        let n = min(left.count, right.count), w = clamp(percent, 0, 200) / 100
        var l = [Float](), r = [Float](); l.reserveCapacity(n); r.reserveCapacity(n)
        for i in 0..<n {
            let m = (left[i] + right[i]) * 0.5, s = (left[i] - right[i]) * 0.5 * w
            l.append(m + s); r.append(m - s)
        }
        return (l, r)
    }
    static func midSide(left: [Float], right: [Float]) -> (mid: [Float], side: [Float]) {
        let n = min(left.count, right.count)
        return ((0..<n).map { (left[$0] + right[$0]) * 0.5 },
                (0..<n).map { (left[$0] - right[$0]) * 0.5 })
    }
    static func panGains(_ pan: Float) -> (left: Float, right: Float) {
        let p = (clamp(pan, -1, 1) + 1) * .pi / 4
        return (cos(p), sin(p))
    }
    static func stereoCorrelation(left: [Float], right: [Float]) -> Float {
        let n = min(left.count, right.count)
        guard n > 1 else { return 0 }
        let l = Array(left.prefix(n)), r = Array(right.prefix(n))
        let lm = dcOffset(l), rm = dcOffset(r)
        var cross: Float = 0, ll: Float = 0, rr: Float = 0
        for i in 0..<n {
            let a = l[i] - lm, b = r[i] - rm
            cross += a * b; ll += a * a; rr += b * b
        }
        let den = sqrt(ll * rr)
        return den > 1e-12 ? clamp(cross / den, -1, 1) : 0
    }
    static func frequencyToMIDI(_ hz: Float) -> Float {
        guard hz.isFinite, hz > 0 else { return 0 }
        return 69 + 12 * log2(hz / 440)
    }
    static func midiToFrequency(_ note: Float) -> Float { 440 * pow(2, (clamp(note, -24, 160) - 69) / 12) }
    static func centsToRatio(_ cents: Float) -> Float { pow(2, clamp(cents, -9600, 9600) / 1200) }
    static func ratioToCents(_ ratio: Float) -> Float { ratio.isFinite && ratio > 0 ? 1200 * log2(ratio) : 0 }
    static func samples(forMilliseconds ms: Float, sampleRate: Double) -> Int {
        guard sampleRate.isFinite, sampleRate > 0 else { return 0 }
        return max(0, Int((Double(clamp(ms, 0, 60_000)) * sampleRate / 1000).rounded()))
    }
    static func beatDuration(secondsPerMinute bpm: Float, subdivision: Float = 1) -> Float {
        guard bpm.isFinite, bpm > 0 else { return 0 }
        return 60 / clamp(bpm, 20, 400) / clamp(subdivision, 0.125, 16)
    }
    static func onePoleCoefficient(cutoffHz: Float, sampleRate: Float) -> Float {
        guard cutoffHz.isFinite, sampleRate.isFinite, sampleRate > 0 else { return 0 }
        return exp(-2 * .pi * min(max(cutoffHz, 0), sampleRate * 0.49) / sampleRate)
    }
    static func onePoleLowPass(_ x: [Float], cutoffHz: Float, sampleRate: Float) -> [Float] {
        let a = onePoleCoefficient(cutoffHz: cutoffHz, sampleRate: sampleRate)
        var y = [Float](); y.reserveCapacity(x.count); var state: Float = 0
        for v in x { state = (1 - a) * (v.isFinite ? v : 0) + a * state; y.append(state) }
        return y
    }
    static func onePoleHighPass(_ x: [Float], cutoffHz: Float, sampleRate: Float) -> [Float] {
        let low = onePoleLowPass(x, cutoffHz: cutoffHz, sampleRate: sampleRate)
        return zip(x, low).map { ($0.isFinite ? $0 : 0) - $1 }
    }
    static func gateGain(levelDB: Float, thresholdDB: Float, floorDB: Float = -60) -> Float {
        dbToLinear(levelDB >= thresholdDB ? 0 : clamp(floorDB, -120, 0))
    }
    static func expanderGain(levelDB: Float, thresholdDB: Float, ratio: Float) -> Float {
        guard levelDB < thresholdDB else { return 1 }
        let r = clamp(ratio, 1, 20)
        return dbToLinear((levelDB - thresholdDB) * (r - 1))
    }
    static func compressorGain(levelDB: Float, thresholdDB: Float, ratio: Float, kneeDB: Float = 0) -> Float {
        let r = clamp(ratio, 1, 20), k = clamp(kneeDB, 0, 24)
        let over = levelDB - thresholdDB
        let reduction: Float
        if k > 0 && abs(over) <= k * 0.5 {
            let x = over + k * 0.5
            reduction = (1 / r - 1) * x * x / (2 * k)
        } else if over > k * 0.5 {
            reduction = (1 / r - 1) * over
        } else { reduction = 0 }
        return dbToLinear(reduction)
    }
    static func limiterGain(peakDB: Float, ceilingDB: Float = -1) -> Float {
        peakDB > ceilingDB ? dbToLinear(ceilingDB - peakDB) : 1
    }
    static func calculateLUFSApprox(rmsValue: Float) -> Float {
        rmsValue > 0 && rmsValue.isFinite ? -0.691 + 20 * log10(rmsValue) : -120
    }
    static func estimateBitrate(sampleRate: Int, bitDepth: Int, channels: Int) -> Int {
        max(0, sampleRate) * max(0, bitDepth) * max(0, channels)
    }
    static func quantize(_ x: [Float], bitDepth: Int) -> [Float] {
        let bits = min(max(bitDepth, 2), 24)
        let levels = Float((1 << (bits - 1)) - 1)
        return x.map { (clamp($0, -1, 1) * levels).rounded() / levels }
    }
    static func dither(_ x: [Float], bitDepth: Int, seed: UInt64 = 0xECAA2026) -> [Float] {
        let bits = min(max(bitDepth, 2), 24), levels = Float((1 << (bits - 1)) - 1)
        var state = seed
        func random() -> Float {
            state = 2862933555777941757 &* state &+ 3037000493
            return Float((state >> 33) & 0x7fffffff) / Float(0x7fffffff)
        }
        let lsb = 1 / levels
        return x.map { (clamp($0, -1, 1) + (random() - random()) * lsb) .rounded() / levels }
    }
    static func reverse(_ x: [Float]) -> [Float] { Array(x.reversed()) }
    static func trim(_ x: [Float], start: Int, end: Int) -> [Float] {
        let lo = min(max(start, 0), x.count), hi = min(max(end, lo), x.count)
        return Array(x[lo..<hi])
    }
    static func pad(_ x: [Float], to count: Int, value: Float = 0) -> [Float] {
        guard count > x.count else { return Array(x.prefix(max(0, count))) }
        return x + Array(repeating: value.isFinite ? value : 0, count: count - x.count)
    }
    static func downmixToMono(_ channels: [[Float]]) -> [Float] {
        guard let first = channels.first else { return [] }
        let n = channels.map(\.count).min() ?? 0
        guard n > 0 else { return [] }
        let active = channels.filter { !$0.isEmpty }
        return (0..<n).map { i in active.reduce(Float.zero) { $0 + $1[i] } / Float(max(1, active.count)) }
    }
    static func interleave(_ channels: [[Float]]) -> [Float] {
        guard let n = channels.map(\.count).min(), n > 0 else { return [] }
        var result = [Float](); result.reserveCapacity(n * channels.count)
        for i in 0..<n { for channel in channels { result.append(channel[i]) } }
        return result
    }
    static func deinterleave(_ samples: [Float], channelCount: Int) -> [[Float]] {
        let c = min(max(channelCount, 1), 32), frames = samples.count / c
        var result = Array(repeating: [Float](), count: c)
        for channel in 0..<c { result[channel].reserveCapacity(frames) }
        for frame in 0..<frames { for channel in 0..<c { result[channel].append(samples[frame * c + channel]) } }
        return result
    }
    static func windowHann(count: Int) -> [Float] {
        guard count > 1 else { return count == 1 ? [1] : [] }
        return (0..<count).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(count - 1)) }
    }
    static func applyWindow(_ samples: [Float], window: [Float]) -> [Float] {
        let n = min(samples.count, window.count)
        return (0..<n).map { samples[$0] * window[$0] }
    }
}
