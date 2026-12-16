import AVFoundation
import os

/// Kernel ของ Effects สำหรับ AUv3 (รับค่าจาก main thread ผ่าน ParamMailbox แบบ try-lock)
final class EffectsKernel: AudioProcessor {
    private let core = EffectsCore()
    private let mailbox = ParamMailbox(initial: EffectsParams.neutral)
    private let stateLock: UnsafeMutablePointer<os_unfair_lock>
    private var lastSettings = EffectsSettings()

    init() {
        stateLock = .allocate(capacity: 1)
        stateLock.initialize(to: os_unfair_lock())
    }

    deinit { stateLock.deallocate() }

    /// main thread
    func update(settings: EffectsSettings) {
        os_unfair_lock_lock(stateLock)
        lastSettings = settings
        os_unfair_lock_unlock(stateLock)
        mailbox.post(EffectsParams.make(from: settings))
    }

    func prepare(format: AVAudioFormat, maxFrames: Int) throws {
        core.prepare(sampleRate: format.sampleRate, maxFrames: max(maxFrames, 1))
        os_unfair_lock_lock(stateLock)
        let settings = lastSettings
        os_unfair_lock_unlock(stateLock)
        mailbox.post(EffectsParams.make(from: settings))
    }

    func release() {}

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        var p = EffectsParams.neutral
        if mailbox.fetch(into: &p) { core.apply(p) }
        core.process(channels: channels, channelCount: channelCount, frames: frames)
    }
}
