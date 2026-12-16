import AVFoundation
import os

/// Kernel ของ Dynamics (Gate/De-esser/Compressor/Multiband) สำหรับ AUv3
final class DynamicsKernel: AudioProcessor {
    private let core = DynamicsCore()
    private let mailbox = ParamMailbox(initial: DynamicsParams.neutral)
    private let stateLock: UnsafeMutablePointer<os_unfair_lock>
    private var sampleRate = 48_000.0
    private var lastSettings = DynamicsSettings()

    init() {
        stateLock = .allocate(capacity: 1)
        stateLock.initialize(to: os_unfair_lock())
    }

    deinit { stateLock.deallocate() }

    /// main thread
    func update(settings: DynamicsSettings) {
        os_unfair_lock_lock(stateLock)
        lastSettings = settings
        let sr = sampleRate
        os_unfair_lock_unlock(stateLock)
        mailbox.post(DynamicsParams.make(from: settings, sampleRate: sr))
    }

    /// อ่านมิเตอร์ gain reduction (dB) — index ดู DynamicsCore.meterCount
    func meter(_ index: Int) -> Float {
        guard (0..<DynamicsCore.meterCount).contains(index) else { return 0 }
        return core.meters[index]
    }

    func prepare(format: AVAudioFormat, maxFrames: Int) throws {
        os_unfair_lock_lock(stateLock)
        sampleRate = format.sampleRate
        let settings = lastSettings
        os_unfair_lock_unlock(stateLock)
        core.prepare(sampleRate: format.sampleRate)
        mailbox.post(DynamicsParams.make(from: settings, sampleRate: format.sampleRate))
    }

    func release() {}

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        var p = DynamicsParams.neutral
        if mailbox.fetch(into: &p) { core.apply(p) }
        core.process(channels: channels, channelCount: channelCount, frames: frames)
    }
}

struct LimiterParams {
    var ceilingLinear: Float = 0.891
    var releaseCoef: Float = 0.999

    static func make(from settings: LimiterSettings, sampleRate: Double) -> LimiterParams {
        let s = settings.clamped()
        // ปิด limiter = ยก ceiling สูงมาก (คง latency เท่าเดิม ไม่มีเสียงคลิกตอนสลับ)
        let ceiling: Float = s.isEnabled ? DynamicsMath.dbToLinear(s.ceilingDB) : 1_000
        return LimiterParams(ceilingLinear: ceiling,
                             releaseCoef: DynamicsMath.smoothingCoefficient(ms: s.releaseMS, sampleRate: sampleRate))
    }
}

/// Kernel ของ Limiter (ท้ายสายเสมอ)
final class LimiterKernel: AudioProcessor {
    private let core = LookaheadLimiterCore()
    private let mailbox = ParamMailbox(initial: LimiterParams())
    private let stateLock: UnsafeMutablePointer<os_unfair_lock>
    private var sampleRate = 48_000.0
    private var lastSettings = LimiterSettings()
    private let meterPointer: UnsafeMutablePointer<Float>

    init() {
        stateLock = .allocate(capacity: 1)
        stateLock.initialize(to: os_unfair_lock())
        meterPointer = .allocate(capacity: 1)
        meterPointer.initialize(to: 0)
    }

    deinit {
        stateLock.deallocate()
        meterPointer.deallocate()
    }

    func update(settings: LimiterSettings) {
        os_unfair_lock_lock(stateLock)
        lastSettings = settings
        let sr = sampleRate
        os_unfair_lock_unlock(stateLock)
        mailbox.post(LimiterParams.make(from: settings, sampleRate: sr))
    }

    /// gain reduction (dB, บวก)
    var gainReductionDB: Float { meterPointer.pointee }

    func prepare(format: AVAudioFormat, maxFrames: Int) throws {
        os_unfair_lock_lock(stateLock)
        sampleRate = format.sampleRate
        let settings = lastSettings
        os_unfair_lock_unlock(stateLock)
        core.prepare(sampleRate: format.sampleRate)
        mailbox.post(LimiterParams.make(from: settings, sampleRate: format.sampleRate))
    }

    func release() {}

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        var p = LimiterParams()
        if mailbox.fetch(into: &p) { core.setParams(ceilingLinear: p.ceilingLinear, releaseCoef: p.releaseCoef) }
        core.process(channels: channels, channelCount: channelCount, frames: frames)
        // มิเตอร์: ค่าสูงสุดของ block แล้วลดลงช้า ๆ
        let decay = Float(frames) / Float(sampleRate) * 60
        meterPointer.pointee = max(core.blockReductionDB, meterPointer.pointee - decay)
    }
}
