import AVFoundation
import Foundation

/// ผลการวิเคราะห์ล่าสุด (UI อ่านได้ทุกเฟรม)
struct AnalyzerSnapshot {
    /// สเปกตรัม dBFS แบบ log 20 Hz–20 kHz (ว่าง = ยังไม่มีข้อมูล)
    var spectrum: [Float] = []
    var sampleRate: Double = 48_000
    var level = LevelReading()

    static let empty = AnalyzerSnapshot()
}

enum SpectrumDisplayMode: String, CaseIterable, Identifiable {
    case bars = "Bar"
    case line = "Line"
    var id: String { rawValue }
}

/// ตัวประมวลผลที่ทำงานใน tap ของ mixer: สเปกตรัม + มิเตอร์ระดับ + LUFS
/// - รันบน thread ของ tap (ไม่ใช่ render thread) จึงไม่กระทบ latency ของเสียงหลัก
/// - ส่งผลให้ UI ผ่าน snapshot ที่ป้องกันด้วย lock
final class AnalyzerEngine {
    static let displayPoints = 160

    private let lock = NSLock()
    private var snapshotValue = AnalyzerSnapshot.empty

    // ค่าตั้ง/คำสั่งจาก main thread (ป้องกันด้วย lock)
    private var requestedFFTSize = 4096
    private var smoothing: Float = 0.6
    private var spectrumEnabled = true
    private var resetLoudnessRequested = false
    private var resetPeaksRequested = false
    private var clearRequested = false

    // state ของ thread ที่ประมวลผล
    private var sampleRate = 0.0
    private var levelMeter: LevelMeter?
    private var fft: FFTAnalyzer?
    private var mapper: SpectrumMapper?
    private var smoothed = [Float](repeating: LevelMath.floorDB, count: AnalyzerEngine.displayPoints)
    private var mono = [Float](repeating: 0, count: 8_192)

    // MARK: - เรียกจาก main thread

    func setFFTSize(_ size: Int) { locked { requestedFFTSize = size } }
    func setSmoothing(_ value: Float) { locked { smoothing = min(max(value, 0), 0.97) } }
    func setSpectrumEnabled(_ on: Bool) { locked { spectrumEnabled = on } }
    func requestResetLoudness() { locked { resetLoudnessRequested = true } }
    func requestResetPeaks() { locked { resetPeaksRequested = true } }
    /// ล้างหน้าจอ (เมื่อหยุดเล่น) แต่เก็บค่า Integrated LUFS ไว้
    func requestClearDisplay() { locked { clearRequested = true; applyClearLocked() } }

    func snapshot() -> AnalyzerSnapshot {
        lock.lock(); defer { lock.unlock() }
        return snapshotValue
    }

    private func locked(_ body: () -> Void) {
        lock.lock(); body(); lock.unlock()
    }

    private func applyClearLocked() {
        var s = snapshotValue
        s.spectrum = []
        let keepIntegrated = s.level.integrated
        s.level = LevelReading()
        s.level.integrated = keepIntegrated
        snapshotValue = s
    }

    // MARK: - เรียกจาก tap

    func process(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        guard frames > 0, channels > 0 else { return }
        process(left: UnsafePointer(data[0]),
                right: channels > 1 ? UnsafePointer(data[1]) : nil,
                frames: frames,
                sampleRate: buffer.format.sampleRate)
    }

    /// แกนประมวลผล (แยกจาก AVAudioPCMBuffer เพื่อเทสต์ได้)
    func process(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, frames: Int, sampleRate sr: Double) {
        lock.lock()
        let fftSize = requestedFFTSize
        let smoothingValue = smoothing
        let wantSpectrum = spectrumEnabled
        let doResetLoudness = resetLoudnessRequested
        let doResetPeaks = resetPeaksRequested
        resetLoudnessRequested = false
        resetPeaksRequested = false
        clearRequested = false
        lock.unlock()

        if sr != sampleRate || levelMeter == nil {
            sampleRate = sr
            levelMeter = LevelMeter(sampleRate: sr)
            mapper = nil
            fft = nil
        }
        guard let meter = levelMeter else { return }
        if doResetLoudness { meter.resetLoudness() }
        if doResetPeaks { meter.resetPeaks() }
        meter.process(left: left, right: right, frames: frames)

        var spectrum: [Float] = []
        if wantSpectrum {
            if fft?.size != fftSize || mapper == nil {
                fft = FFTAnalyzer(size: fftSize)
                mapper = SpectrumMapper(fftSize: fftSize, sampleRate: sr, points: Self.displayPoints)
            }
            if mono.count < frames { mono = [Float](repeating: 0, count: frames) }
            for i in 0..<frames {
                mono[i] = right.map { (left[i] + $0[i]) * 0.5 } ?? left[i]
            }
            if let fft, let mapper {
                mono.withUnsafeBufferPointer { fft.push($0.baseAddress ?? UnsafePointer(left), count: frames) }
                if fft.isPrimed {
                    var raw = [Float](repeating: LevelMath.floorDB, count: mapper.points)
                    mapper.map(fft.computeSpectrum(), into: &raw)
                    // attack เร็ว / release ตาม smoothing
                    for i in 0..<raw.count {
                        let prev = smoothed[i]
                        smoothed[i] = raw[i] > prev
                            ? prev + (raw[i] - prev) * 0.7
                            : prev * smoothingValue + raw[i] * (1 - smoothingValue)
                    }
                    spectrum = smoothed
                }
            }
        }

        var snap = AnalyzerSnapshot()
        snap.spectrum = spectrum
        snap.sampleRate = sr
        snap.level = meter.reading
        lock.lock()
        if !clearRequested { snapshotValue = snap }
        lock.unlock()
    }
}
