import AVFoundation
import Combine

/// ส่วนที่มีมิเตอร์ gain reduction
enum DynamicsMeter {
    case gate, deesser, compressor
    case band(Int)

    var index: Int {
        switch self {
        case .gate: return 0
        case .deesser: return 1
        case .compressor: return 2
        case .band(let i): return 3 + min(max(i, 0), 4)
        }
    }
}

/// Dynamics: Gate → De-esser → Compressor → Multiband (AUv3 ที่เขียนเอง)
@MainActor
final class DynamicsNode: ObservableObject {
    let effectUnit: AVAudioUnitEffect
    private let kernel: DynamicsKernel?
    let isDSPAvailable: Bool

    @Published private(set) var settings = DynamicsSettings()
    private let store: DebouncedStore<DynamicsSettings>

    init(defaults: UserDefaults = .standard) {
        DynamicsRegistration.ensureRegistered()
        let unit = AVAudioUnitEffect(audioComponentDescription: DynamicsRegistration.dynamicsDescription)
        effectUnit = unit
        let au = unit.auAudioUnit as? DynamicsAudioUnit
        kernel = au?.kernel
        isDSPAvailable = au != nil
        store = DebouncedStore(key: "dynamics.settings", defaults: defaults)
        if let saved = store.load() { settings = saved.clamped() }
        kernel?.update(settings: settings)
    }

    /// แก้ค่า (clamp อัตโนมัติ แล้วส่งให้ audio thread)
    func update(_ change: (inout DynamicsSettings) -> Void) {
        var s = settings
        change(&s)
        s = s.clamped()
        guard s != settings else { return }
        settings = s
        kernel?.update(settings: s)
        store.schedule { [weak self] in self?.settings ?? DynamicsSettings() }
    }

    /// เปลี่ยนจำนวนย่าน Multiband (รีเซ็ต crossover เป็นค่าแนะนำของจำนวนย่านนั้น)
    func setBandCount(_ count: Int) {
        update {
            $0.multiband.bandCount = count
            $0.multiband.crossovers = MultibandSettings.defaultCrossovers(bandCount: count)
        }
    }

    func resetAll() {
        let enabledBypass = settings.isBypassed
        update { $0 = DynamicsSettings(); $0.isBypassed = enabledBypass }
    }

    /// gain reduction (dB, ≥ 0) ของส่วนนั้น สำหรับวาดมิเตอร์
    func reductionDB(_ meter: DynamicsMeter) -> Float {
        kernel?.meter(meter.index) ?? 0
    }
}

/// Limiter ท้ายสาย
@MainActor
final class LimiterNode: ObservableObject {
    let effectUnit: AVAudioUnitEffect
    private let kernel: LimiterKernel?
    let isDSPAvailable: Bool
    /// ความหน่วงของ lookahead (ms)
    static let latencyMS = LookaheadLimiterCore.lookaheadMS

    @Published private(set) var settings = LimiterSettings()
    private let store: DebouncedStore<LimiterSettings>

    init(defaults: UserDefaults = .standard) {
        DynamicsRegistration.ensureRegistered()
        let unit = AVAudioUnitEffect(audioComponentDescription: DynamicsRegistration.limiterDescription)
        effectUnit = unit
        let au = unit.auAudioUnit as? LimiterAudioUnit
        kernel = au?.kernel
        isDSPAvailable = au != nil
        store = DebouncedStore(key: "dynamics.limiter", defaults: defaults)
        if let saved = store.load() { settings = saved.clamped() }
        kernel?.update(settings: settings)
    }

    func update(_ change: (inout LimiterSettings) -> Void) {
        var s = settings
        change(&s)
        s = s.clamped()
        guard s != settings else { return }
        settings = s
        kernel?.update(settings: s)
        store.schedule { [weak self] in self?.settings ?? LimiterSettings() }
    }

    var reductionDB: Float { kernel?.gainReductionDB ?? 0 }
}
