import Foundation

/// Additional analysis, editing and stereo-buffer operations for AdvancedDSPToolkit.
extension AdvancedDSPToolkit {
    static func minimum(_ x: [Float]) -> Float { x.filter(\.isFinite).min() ?? 0 }
    static func maximum(_ x: [Float]) -> Float { x.filter(\.isFinite).max() ?? 0 }
    static func meanAbsolute(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        return x.reduce(Float.zero) { $0 + abs($1.isFinite ? $1 : 0) } / Float(x.count)
    }
    static func peakDB(_ x: [Float]) -> Float { linearToDB(peak(x)) }
    static func rmsDB(_ x: [Float]) -> Float { linearToDB(rms(x)) }
    static func crestFactorLinear(_ x: [Float]) -> Float { peak(x) / max(rms(x), 1e-9) }
    static func dynamicRangeDB(_ x: [Float], windowSize: Int = 2_048) -> Float {
        let values = rmsByWindows(x, windowSize: windowSize).filter { $0 > 1e-9 }.map { linearToDB($0) }
        guard let lo = values.min(), let hi = values.max() else { return 0 }
        return hi - lo
    }
    static func zeroCrossingCount(_ x: [Float]) -> Int {
        guard x.count > 1 else { return 0 }
        return (1..<x.count).reduce(0) { count, i in
            count + (((x[i - 1] < 0 && x[i] >= 0) || (x[i - 1] >= 0 && x[i] < 0)) ? 1 : 0)
        }
    }
    static func sampleDuration(sampleCount: Int, sampleRate: Double) -> Double {
        sampleRate.isFinite && sampleRate > 0 ? Double(max(0, sampleCount)) / sampleRate : 0
    }
    static func frameCount(interleavedSampleCount: Int, channels: Int) -> Int {
        let c = max(1, channels)
        return max(0, interleavedSampleCount) / c
    }
    static func isSilent(_ x: [Float], thresholdDB: Float = -80) -> Bool {
        peak(x) <= dbToLinear(clamp(thresholdDB, -120, 0))
    }
    static func silenceRanges(_ x: [Float], thresholdDB: Float = -60, minimumSamples: Int = 1) -> [Range<Int>] {
        let threshold = dbToLinear(clamp(thresholdDB, -120, 0)), minCount = max(1, minimumSamples)
        var result = [Range<Int>](), start: Int?
        for i in 0...x.count {
            let silent = i < x.count && (!x[i].isFinite || abs(x[i]) <= threshold)
            if silent && start == nil { start = i }
            if !silent, let s = start {
                if i - s >= minCount { result.append(s..<i) }
                start = nil
            }
        }
        return result
    }
    static func trimLeadingSilence(_ x: [Float], thresholdDB: Float = -60) -> [Float] {
        let t = dbToLinear(clamp(thresholdDB, -120, 0))
        guard let i = x.firstIndex(where: { $0.isFinite && abs($0) > t }) else { return [] }
        return Array(x[i...])
    }
    static func trimTrailingSilence(_ x: [Float], thresholdDB: Float = -60) -> [Float] {
        let t = dbToLinear(clamp(thresholdDB, -120, 0))
        guard let i = x.lastIndex(where: { $0.isFinite && abs($0) > t }) else { return [] }
        return Array(x[...i])
    }
    static func trimSilence(_ x: [Float], thresholdDB: Float = -60) -> [Float] {
        trimTrailingSilence(trimLeadingSilence(x, thresholdDB: thresholdDB), thresholdDB: thresholdDB)
    }
    static func normalizeRMS(_ x: [Float], targetDBFS: Float = -18) -> [Float] {
        let current = rms(x)
        guard current > 1e-9 else { return x.map { $0.isFinite ? $0 : 0 } }
        return applyGain(x, db: clamp(targetDBFS, -60, -3) - linearToDB(current))
    }
    static func normalizeLoudnessApprox(_ x: [Float], targetLUFS: Float = -16) -> [Float] {
        let current = calculateLUFSApprox(rmsValue: rms(x))
        guard current > -119 else { return x.map { $0.isFinite ? $0 : 0 } }
        return applyGain(x, db: clamp(targetLUFS, -30, -5) - current)
    }
    static func envelopeFollower(_ x: [Float], attackMS: Float, releaseMS: Float, sampleRate: Float) -> [Float] {
        guard sampleRate.isFinite, sampleRate > 0 else { return [] }
        let attack = exp(-1 / max(1, sampleRate * clamp(attackMS, 0.01, 2_000) / 1_000))
        let release = exp(-1 / max(1, sampleRate * clamp(releaseMS, 0.01, 5_000) / 1_000))
        var env: Float = 0
        return x.map { sample in
            let level = abs(sample.isFinite ? sample : 0)
            env = level > env ? attack * env + (1 - attack) * level : release * env + (1 - release) * level
            return env
        }
    }
    static func movingAverage(_ x: [Float], windowSize: Int) -> [Float] {
        let w = max(1, windowSize)
        var sum: Float = 0
        return x.indices.map { i in
            sum += x[i].isFinite ? x[i] : 0
            if i >= w { sum -= x[i - w].isFinite ? x[i - w] : 0 }
            return sum / Float(min(i + 1, w))
        }
    }
    static func movingRMS(_ x: [Float], windowSize: Int) -> [Float] {
        let w = max(1, windowSize)
        var sum: Float = 0
        return x.indices.map { i in
            let v = x[i].isFinite ? x[i] : 0
            sum += v * v
            if i >= w { let old = x[i - w].isFinite ? x[i - w] : 0; sum -= old * old }
            return sqrt(max(0, sum / Float(min(i + 1, w))))
        }
    }
    static func movingPeak(_ x: [Float], windowSize: Int) -> [Float] {
        let w = max(1, windowSize)
        return x.indices.map { i in
            let start = max(0, i - w + 1)
            return x[start...i].reduce(Float.zero) { max($0, abs($1.isFinite ? $1 : 0)) }
        }
    }
    static func rmsByWindows(_ x: [Float], windowSize: Int) -> [Float] {
        guard windowSize > 0 else { return [] }
        return stride(from: 0, to: x.count, by: windowSize).map { start in
            rms(Array(x[start..<min(x.count, start + windowSize)]))
        }
    }
    static func peakByWindows(_ x: [Float], windowSize: Int) -> [Float] {
        guard windowSize > 0 else { return [] }
        return stride(from: 0, to: x.count, by: windowSize).map { start in
            peak(Array(x[start..<min(x.count, start + windowSize)]))
        }
    }
    static func downsample(_ x: [Float], factor: Int) -> [Float] {
        let f = max(1, factor)
        return stride(from: 0, to: x.count, by: f).map { x[$0] }
    }
    static func upsampleHold(_ x: [Float], factor: Int) -> [Float] {
        let f = min(max(1, factor), 64)
        return x.flatMap { Array(repeating: $0, count: f) }
    }
    static func resampleLinear(_ x: [Float], outputCount: Int) -> [Float] {
        guard outputCount > 0, !x.isEmpty else { return [] }
        if x.count == 1 { return Array(repeating: x[0], count: outputCount) }
        if outputCount == 1 { return [x[0]] }
        let scale = Double(x.count - 1) / Double(outputCount - 1)
        return (0..<outputCount).map { i in
            let pos = Double(i) * scale, lo = Int(pos), hi = min(lo + 1, x.count - 1)
            let t = Float(pos - Double(lo))
            return x[lo] * (1 - t) + x[hi] * t
        }
    }
    static func resampleNearest(_ x: [Float], outputCount: Int) -> [Float] {
        guard outputCount > 0, !x.isEmpty else { return [] }
        return (0..<outputCount).map { x[min(x.count - 1, Int(Double($0) * Double(x.count) / Double(outputCount)))] }
    }
    static func crossfade(_ a: [Float], _ b: [Float], fadeSamples: Int) -> [Float] {
        let n = min(max(0, fadeSamples), min(a.count, b.count))
        guard n > 0 else { return a + b }
        var out = Array(a.dropLast(n))
        for i in 0..<n {
            let t = Float(i + 1) / Float(n + 1)
            out.append(a[a.count - n + i] * cos(t * .pi / 2) + b[i] * sin(t * .pi / 2))
        }
        out += b.dropFirst(n)
        return out
    }
    static func repeatBuffer(_ x: [Float], times: Int) -> [Float] {
        guard times > 0, !x.isEmpty else { return [] }
        return Array(repeating: x, count: min(times, 1_000)).flatMap { $0 }
    }
    static func fadeIn(_ x: [Float], samples: Int) -> [Float] { fade(x, fadeInSamples: samples, fadeOutSamples: 0) }
    static func fadeOut(_ x: [Float], samples: Int) -> [Float] { fade(x, fadeInSamples: 0, fadeOutSamples: samples) }
    static func applyHannWindow(_ x: [Float]) -> [Float] { applyWindow(x, window: windowHann(count: x.count)) }
    static func windowHamming(count: Int) -> [Float] {
        guard count > 1 else { return count == 1 ? [1] : [] }
        return (0..<count).map { 0.54 - 0.46 * cos(2 * .pi * Float($0) / Float(count - 1)) }
    }
    static func windowBlackman(count: Int) -> [Float] {
        guard count > 1 else { return count == 1 ? [1] : [] }
        return (0..<count).map { i in
            let p = 2 * .pi * Float(i) / Float(count - 1)
            return 0.42 - 0.5 * cos(p) + 0.08 * cos(2 * p)
        }
    }
    static func applyHammingWindow(_ x: [Float]) -> [Float] { applyWindow(x, window: windowHamming(count: x.count)) }
    static func applyBlackmanWindow(_ x: [Float]) -> [Float] { applyWindow(x, window: windowBlackman(count: x.count)) }
    static func difference(_ a: [Float], _ b: [Float]) -> [Float] {
        (0..<min(a.count, b.count)).map { a[$0] - b[$0] }
    }
    static func sum(_ a: [Float], _ b: [Float]) -> [Float] {
        (0..<min(a.count, b.count)).map { clamp(a[$0] + b[$0], -8, 8) }
    }
    static func multiply(_ a: [Float], _ b: [Float]) -> [Float] {
        (0..<min(a.count, b.count)).map { clamp(a[$0] * b[$0], -8, 8) }
    }
    static func scaleRange(_ x: [Float], from: ClosedRange<Float>, to: ClosedRange<Float>) -> [Float] {
        let width = from.upperBound - from.lowerBound
        guard width.isFinite, abs(width) > 1e-9 else { return Array(repeating: to.lowerBound, count: x.count) }
        return x.map { to.lowerBound + (clamp($0, from.lowerBound, from.upperBound) - from.lowerBound) / width * (to.upperBound - to.lowerBound) }
    }
    static func rectify(_ x: [Float]) -> [Float] { x.map { abs($0.isFinite ? $0 : 0) } }
    static func foldbackClip(_ x: [Float], threshold: Float = 1) -> [Float] {
        let t = clamp(threshold, 0.05, 1)
        return x.map { value in
            let v = (value.isFinite ? value : 0) / t
            let folded = abs((v + 1).truncatingRemainder(dividingBy: 4) - 2) - 1
            return folded * t
        }
    }
    static func normalizeStereoLinked(left: [Float], right: [Float], targetDB: Float = -1) -> (left: [Float], right: [Float]) {
        let p = max(peak(left), peak(right))
        guard p > 1e-9 else { return (left, right) }
        let gain = dbToLinear(clamp(targetDB, -24, 0)) / p
        return (left.map { clamp($0 * gain, -8, 8) }, right.map { clamp($0 * gain, -8, 8) })
    }
    static func balanceStereo(left: [Float], right: [Float], pan: Float) -> (left: [Float], right: [Float]) {
        let g = panGains(pan)
        return (left.map { $0 * g.left }, right.map { $0 * g.right })
    }
    static func channelEnergyDB(_ channels: [[Float]]) -> [Float] { channels.map { rmsDB($0) } }
    static func stereoWidthMeasure(left: [Float], right: [Float]) -> Float {
        let m = mono(left: left, right: right)
        let side = midSide(left: left, right: right).side
        return rms(side) / max(rms(m), 1e-9)
    }
    static func clippingRuns(_ x: [Float], ceiling: Float = 0.999) -> [Range<Int>] {
        let c = clamp(ceiling, 0.01, 1)
        var runs = [Range<Int>](), start: Int?
        for i in 0...x.count {
            let clipped = i < x.count && x[i].isFinite && abs(x[i]) >= c
            if clipped && start == nil { start = i }
            if !clipped, let s = start { runs.append(s..<i); start = nil }
        }
        return runs
    }
    static func localPeakIndices(_ x: [Float], minimumDistance: Int = 1) -> [Int] {
        guard x.count > 2 else { return [] }
        let d = max(1, minimumDistance)
        var result = [Int](), last = -d
        for i in 1..<(x.count - 1) where abs(x[i]) >= abs(x[i - 1]) && abs(x[i]) > abs(x[i + 1]) {
            if i - last >= d { result.append(i); last = i }
        }
        return result
    }
    static func zeroCrossingIndices(_ x: [Float]) -> [Int] {
        guard x.count > 1 else { return [] }
        return (1..<x.count).filter { (x[$0 - 1] < 0 && x[$0] >= 0) || (x[$0 - 1] >= 0 && x[$0] < 0) }
    }
    static func pcm16(_ x: [Float]) -> [Int16] {
        x.map { Int16((clamp($0, -1, 1) * 32767).rounded()) }
    }
    static func floatFromPCM16(_ x: [Int16]) -> [Float] { x.map { Float($0) / 32768 } }
    static func signalToNoiseDB(signal: [Float], noise: [Float]) -> Float {
        let s = rms(signal), n = rms(noise)
        return n > 1e-9 ? linearToDB(s / n) : (s > 1e-9 ? 120 : 0)
    }
}
