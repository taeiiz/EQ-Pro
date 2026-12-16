import AVFoundation
import Combine

/// เชื่อม AnalyzerEngine เข้ากับ AVAudioEngine ผ่าน tap ที่ mainMixerNode
///
/// ประหยัดพลังงาน: tap ถูกติดตั้งเฉพาะเมื่อ "หน้าจอ Analyzer แสดงอยู่" และ "แอพอยู่ foreground"
/// (ถอด tap ทันทีเมื่อไม่ใช่ → ไม่มีการคำนวณใด ๆ) · ค่า Integrated LUFS จึงวัดเฉพาะช่วงที่ Analyzer ทำงาน
@MainActor
final class AnalyzerNode: ObservableObject {
    @Published var fftSize: Int { didSet { core.setFFTSize(fftSize); defaults.set(fftSize, forKey: Keys.fftSize) } }
    @Published var smoothing: Float { didSet { core.setSmoothing(smoothing); defaults.set(smoothing, forKey: Keys.smoothing) } }
    @Published var displayMode: SpectrumDisplayMode {
        didSet { defaults.set(displayMode.rawValue, forKey: Keys.mode) }
    }
    @Published private(set) var isRunning = false

    static let fftSizes = [4096, 8192]
    private let core = AnalyzerEngine()
    private weak var engine: AVAudioEngine?
    private var viewing = false
    private var foreground = true
    private let defaults: UserDefaults

    private enum Keys {
        static let fftSize = "analyzer.fftSize"
        static let smoothing = "analyzer.smoothing"
        static let mode = "analyzer.mode"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedSize = defaults.integer(forKey: Keys.fftSize)
        let size = Self.fftSizes.contains(storedSize) ? storedSize : 4096
        let storedSmoothing = defaults.object(forKey: Keys.smoothing) as? Float
        let smooth = min(max(storedSmoothing ?? 0.6, 0), 0.95)
        fftSize = size
        smoothing = smooth
        displayMode = SpectrumDisplayMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .bars
        core.setFFTSize(size)
        core.setSmoothing(smooth)
    }

    // MARK: - ผูกกับ engine

    func attach(engine: AVAudioEngine) {
        self.engine = engine
        updateRunning(forceReinstall: false)
    }

    /// เรียกหลังประกอบสายเสียงใหม่/engine เปลี่ยนค่า เพื่อให้ tap ยังอยู่
    func refreshTap() {
        guard isRunning else { return }
        updateRunning(forceReinstall: true)
    }

    // MARK: - สถานะการมองเห็น

    func setViewing(_ value: Bool) {
        viewing = value
        updateRunning(forceReinstall: false)
    }

    func setForeground(_ value: Bool) {
        foreground = value
        updateRunning(forceReinstall: false)
    }

    // MARK: - ข้อมูล / คำสั่ง

    func snapshot() -> AnalyzerSnapshot { core.snapshot() }
    func resetLoudness() { core.requestResetLoudness() }
    func resetPeaks() { core.requestResetPeaks() }
    func clearDisplay() { core.requestClearDisplay() }

    // MARK: - Tap

    private func updateRunning(forceReinstall: Bool) {
        let shouldRun = viewing && foreground
        guard let engine else { isRunning = false; return }
        if shouldRun {
            if !isRunning || forceReinstall {
                let mixer = engine.mainMixerNode
                mixer.removeTap(onBus: 0)
                let core = self.core
                mixer.installTap(onBus: 0, bufferSize: 1_024, format: nil) { buffer, _ in
                    core.process(buffer)
                }
                isRunning = true
            }
        } else if isRunning {
            engine.mainMixerNode.removeTap(onBus: 0)
            isRunning = false
            core.requestClearDisplay()
        }
    }
}
