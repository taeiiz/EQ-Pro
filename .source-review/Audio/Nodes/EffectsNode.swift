import AVFoundation
import Combine

/// Effects: โมดูลที่เขียนเอง (AUv3) + Pitch/Time-stretch (AVAudioUnitTimePitch)
/// สาย: ... → Dynamics → Effects (AUv3) → TimePitch → Limiter
@MainActor
final class EffectsNode: ObservableObject {
    let effectUnit: AVAudioUnitEffect
    let timePitchUnit = AVAudioUnitTimePitch()
    private let kernel: EffectsKernel?
    let isDSPAvailable: Bool

    @Published private(set) var settings = EffectsSettings()
    private let store: DebouncedStore<EffectsSettings>

    init(defaults: UserDefaults = .standard) {
        DynamicsRegistration.ensureRegistered()
        let unit = AVAudioUnitEffect(audioComponentDescription: DynamicsRegistration.effectsDescription)
        effectUnit = unit
        let au = unit.auAudioUnit as? EffectsAudioUnit
        kernel = au?.kernel
        isDSPAvailable = au != nil
        store = DebouncedStore(key: "effects.settings", defaults: defaults)
        if let saved = store.load() { settings = saved.clamped() }
        kernel?.update(settings: settings)
        pushTimePitch()
    }

    /// แก้ค่า (clamp อัตโนมัติ แล้วส่งให้ audio thread)
    func update(_ change: (inout EffectsSettings) -> Void) {
        var s = settings
        change(&s)
        s = s.clamped()
        guard s != settings else { return }
        let timePitchChanged = s.timePitch != settings.timePitch
        settings = s
        kernel?.update(settings: s)
        if timePitchChanged { pushTimePitch() }
        store.schedule { [weak self] in self?.settings ?? EffectsSettings() }
    }

    /// ย้ายลำดับโมดูลในสาย
    func moveModule(from source: IndexSet, to destination: Int) {
        update { $0.order.move(fromOffsets: source, toOffset: destination) }
    }

    func resetOrder() { update { $0.order = EffectsSettings.defaultOrder } }

    func resetAll() { update { $0 = EffectsSettings() } }

    /// ใช้ค่าเอฟเฟกต์ที่ฝังมากับ preset (ถ้ามี) เช่น Headphone Crossfeed
    func apply(preset: Preset) {
        guard let effects = preset.effects else { return }
        update { $0 = effects }
    }

    private func pushTimePitch() {
        let t = settings.timePitch
        timePitchUnit.rate = t.rate
        timePitchUnit.pitch = t.pitchCents
        timePitchUnit.bypass = !t.isEnabled || t.isNeutral
    }
}
