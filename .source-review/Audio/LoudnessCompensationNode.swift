import AVFoundation

struct CompensationSettings: Codable, Equatable {
    var isEnabled = false
    /// true = ประมาณระดับการฟังจากระดับเสียงของเครื่อง (heuristic) · false = ใช้ค่าที่ตั้งเอง
    var isAuto = false
    var manualPhon: Double = 60        // 40...85
    var strength: Double = 1           // 0...1

    func clamped() -> CompensationSettings {
        var s = self
        s.manualPhon = min(max(manualPhon.isFinite ? manualPhon : 60, 40), 85)
        s.strength = min(max(strength.isFinite ? strength : 1, 0), 1)
        return s
    }
}

/// Loudness compensation ตาม ISO 226: ที่ระดับฟังเบา ๆ หูไวต่อเบส/แหลมน้อยลง → เสริมย่านนั้นให้
/// ใช้ biquad AU ตัวเดียวกับ Parametric EQ (peak 10 ตัว) จึงตรงกับกราฟที่คำนวณ
@MainActor
final class LoudnessCompensationNode: ObservableObject {
    let effectUnit: AVAudioUnitEffect
    private let kernel: ParametricEQKernel?
    let isDSPAvailable: Bool

    @Published private(set) var settings = CompensationSettings()
    /// ระดับการฟัง (phon) ที่ใช้คำนวณอยู่ตอนนี้
    @Published private(set) var effectivePhon: Double = 60

    private let store: DebouncedStore<CompensationSettings>
    private var volumeObservation: NSKeyValueObservation?
    private var fitTask: Task<Void, Never>?
    private var sampleRate = 48_000.0

    init(defaults: UserDefaults = .standard) {
        ParametricEQRegistration.ensureRegistered()
        let unit = AVAudioUnitEffect(audioComponentDescription: ParametricEQRegistration.description)
        effectUnit = unit
        let au = unit.auAudioUnit as? ParametricEQAudioUnit
        kernel = au?.kernel
        isDSPAvailable = au != nil
        store = DebouncedStore(key: "compensation.settings", defaults: defaults)
        if let saved = store.load() { settings = saved.clamped() }

        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                if self?.settings.isAuto == true { self?.apply() }
            }
        }
        apply()
    }

    /// ประมาณระดับฟังจากระดับเสียงเครื่อง (0…1 → 40…80 phon) — ค่าประมาณ เพราะแอพวัดความดังจริงของลำโพง/หูฟังไม่ได้
    static func phon(forVolume volume: Float) -> Double {
        40 + 40 * Double(min(max(volume, 0), 1))
    }

    func noteSampleRate(_ rate: Double) {
        guard rate.isFinite, rate > 0, rate != sampleRate else { return }
        sampleRate = rate
        if settings.isEnabled { apply() }
    }

    func update(_ change: (inout CompensationSettings) -> Void) {
        var s = settings
        change(&s)
        s = s.clamped()
        guard s != settings else { return }
        settings = s
        apply()
        store.schedule { [weak self] in self?.settings ?? CompensationSettings() }
    }

    private func apply() {
        let s = settings
        effectivePhon = s.isAuto ? Self.phon(forVolume: AVAudioSession.sharedInstance().outputVolume) : s.manualPhon
        fitTask?.cancel()
        guard s.isEnabled else {
            kernel?.update(bands: [], bypassed: true)
            return
        }
        let phon = effectivePhon, strength = s.strength, rate = sampleRate
        let kernel = kernel
        // fit บน background (หน่วง 30 ms กันคำนวณถี่ขณะลากสไลเดอร์)
        fitTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 30_000_000)
            if Task.isCancelled { return }
            let bands = LoudnessCompensationFit.bands(listeningPhon: phon, strength: strength, sampleRate: rate)
            if Task.isCancelled { return }
            kernel?.update(bands: bands, bypassed: false)
        }
    }
}
