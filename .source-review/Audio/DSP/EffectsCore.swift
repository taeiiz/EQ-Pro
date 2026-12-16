import Foundation

/// พารามิเตอร์ของ EffectsCore แบบ POD (ไม่มี array/class) — คัดลอกใน audio thread ได้โดยไม่ allocate
struct EffectsParams {
    var order: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 1, 2, 3, 4, 5, 6, 7)

    var bassOn = false
    var bassFrequency: Float = 80
    var bassDrive: Float = 0.5
    var bassAmount: Float = 0.5

    var stereoOn = false
    var stereoWidth: Float = 1           // เชิงเส้น 0...2
    var stereoMidGain: Float = 1
    var stereoSideGain: Float = 1

    var crossfeedOn = false
    var crossfeedCutoff: Float = 700
    var crossfeedDB: Float = -6

    var chorusOn = false
    var chorusRate: Float = 0.8
    var chorusDelayMS: Float = 20
    var chorusDepthMS: Float = 3
    var chorusMix: Float = 0.5

    var flangerOn = false
    var flangerRate: Float = 0.25
    var flangerDelayMS: Float = 3
    var flangerDepthMS: Float = 2
    var flangerFeedback: Float = 0.5
    var flangerMix: Float = 0.5

    var phaserOn = false
    var phaserRate: Float = 0.5
    var phaserDepth: Float = 0.7
    var phaserCenter: Float = 700
    var phaserFeedback: Float = 0.4
    var phaserMix: Float = 0.5

    var delayOn = false
    var delayTimeMS: Float = 350
    var delayFeedback: Float = 0.35
    var delayLowpass: Float = 5_000
    var delayMix: Float = 0.3

    var reverbOn = false
    var reverbRoom: Float = 0.5
    var reverbDamping: Float = 0.5
    var reverbPreDelayMS: Float = 20
    var reverbMix: Float = 0.25

    static let neutral = EffectsParams()

    @inline(__always)
    func orderAt(_ k: Int) -> Int {
        let v: UInt8
        switch k {
        case 0: v = order.0
        case 1: v = order.1
        case 2: v = order.2
        case 3: v = order.3
        case 4: v = order.4
        case 5: v = order.5
        case 6: v = order.6
        default: v = order.7
        }
        return min(Int(v), EffectsCore.moduleCount - 1)
    }

    /// แปลง Settings (ฝั่ง UI) → Params (ฝั่ง audio) — เรียกจาก main thread
    static func make(from settings: EffectsSettings) -> EffectsParams {
        let s = settings.clamped()
        var p = EffectsParams()
        let o = s.order.map { UInt8($0) }
        p.order = (o[0], o[1], o[2], o[3], o[4], o[5], o[6], o[7])

        p.bassOn = s.bass.isEnabled
        p.bassFrequency = s.bass.frequencyHz
        p.bassDrive = s.bass.drive
        p.bassAmount = s.bass.amount

        p.stereoOn = s.stereo.isEnabled
        p.stereoWidth = s.stereo.widthPercent / 100
        p.stereoMidGain = DynamicsMath.dbToLinear(s.stereo.midGainDB)
        p.stereoSideGain = DynamicsMath.dbToLinear(s.stereo.sideGainDB)

        p.crossfeedOn = s.crossfeed.isEnabled
        p.crossfeedCutoff = s.crossfeed.cutoffHz
        p.crossfeedDB = s.crossfeed.feedDB

        p.chorusOn = s.chorus.isEnabled
        p.chorusRate = s.chorus.rateHz
        p.chorusDelayMS = s.chorus.delayMS
        p.chorusDepthMS = s.chorus.depthMS
        p.chorusMix = s.chorus.mix

        p.flangerOn = s.flanger.isEnabled
        p.flangerRate = s.flanger.rateHz
        p.flangerDelayMS = s.flanger.delayMS
        p.flangerDepthMS = s.flanger.depthMS
        p.flangerFeedback = s.flanger.feedback
        p.flangerMix = s.flanger.mix

        p.phaserOn = s.phaser.isEnabled
        p.phaserRate = s.phaser.rateHz
        p.phaserDepth = s.phaser.depth
        p.phaserCenter = s.phaser.centerHz
        p.phaserFeedback = s.phaser.feedback
        p.phaserMix = s.phaser.mix

        p.delayOn = s.delay.isEnabled
        p.delayTimeMS = s.delay.timeMS
        p.delayFeedback = s.delay.feedback
        p.delayLowpass = s.delay.lowpassHz
        p.delayMix = s.delay.mix

        p.reverbOn = s.reverb.isEnabled
        p.reverbRoom = s.reverb.roomSize
        p.reverbDamping = s.reverb.damping
        p.reverbPreDelayMS = s.reverb.preDelayMS
        p.reverbMix = s.reverb.mix
        return p
    }
}

/// แกนรวมของ Effects: 8 โมดูล เรียงลำดับใหม่ได้ (`EffectsParams.order`)
/// ใช้ได้ทั้งใน AudioUnit และเทสต์ offline; ไม่ allocate ใน `process`
/// ช่องสัญญาณ: ประมวลผลเป็น stereo (ช่อง 0/1); mono → ทำเป็น L=R แล้วเฉลี่ยกลับ; ช่อง 3+ ปล่อยผ่าน
final class EffectsCore {
    static let moduleCount = 8

    let bass = BassEnhancerModule()
    let stereo = StereoToolsModule()
    let crossfeed = CrossfeedModule()
    let chorus = ModDelayModule(phaseOffset: 0.25)
    let flanger = ModDelayModule(phaseOffset: 0.25)
    let phaser = PhaserModule()
    let delay = DelayModule()
    let reverb = ReverbModule()

    private let modules: [EffectModule]
    private var params = EffectsParams()
    private var left = FloatBuffer(count: 1)
    private var right = FloatBuffer(count: 1)
    private var maxFrames = 0

    init() {
        // ลำดับต้องตรงกับ EffectModuleID
        modules = [bass, stereo, crossfeed, chorus, flanger, phaser, delay, reverb]
        prepare(sampleRate: 48_000, maxFrames: 512)
    }

    /// จัดสรร buffer ทั้งหมด (เรียกนอก render thread)
    func prepare(sampleRate: Double, maxFrames: Int) {
        self.maxFrames = max(maxFrames, 1)
        left = FloatBuffer(count: self.maxFrames)
        right = FloatBuffer(count: self.maxFrames)
        for m in modules { m.prepare(sampleRate: sampleRate, maxFrames: self.maxFrames) }
    }

    /// รับพารามิเตอร์ใหม่ (เรียกใน audio thread ได้)
    func apply(_ p: EffectsParams) {
        params = p
        bass.enabled = p.bassOn
        bass.apply(frequency: p.bassFrequency, drive: p.bassDrive, amount: p.bassAmount)
        stereo.enabled = p.stereoOn
        stereo.apply(width: p.stereoWidth, midGain: p.stereoMidGain, sideGain: p.stereoSideGain)
        crossfeed.enabled = p.crossfeedOn
        crossfeed.apply(cutoffHz: p.crossfeedCutoff, feedDB: p.crossfeedDB)
        chorus.enabled = p.chorusOn
        chorus.apply(rateHz: p.chorusRate, baseMS: p.chorusDelayMS, depthMS: p.chorusDepthMS,
                     feedback: 0, mix: p.chorusMix)
        flanger.enabled = p.flangerOn
        flanger.apply(rateHz: p.flangerRate, baseMS: p.flangerDelayMS, depthMS: p.flangerDepthMS,
                      feedback: p.flangerFeedback, mix: p.flangerMix)
        phaser.enabled = p.phaserOn
        phaser.apply(rateHz: p.phaserRate, depth: p.phaserDepth, centerHz: p.phaserCenter,
                     feedback: p.phaserFeedback, mix: p.phaserMix)
        delay.enabled = p.delayOn
        delay.apply(timeMS: p.delayTimeMS, feedback: p.delayFeedback, lowpassHz: p.delayLowpass, mix: p.delayMix)
        reverb.enabled = p.reverbOn
        reverb.apply(roomSize: p.reverbRoom, damping: p.reverbDamping,
                     preDelayMS: p.reverbPreDelayMS, mix: p.reverbMix)
        for m in modules { m.needsSnap = false }
    }

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        guard channelCount >= 1, frames > 0, frames <= maxFrames else { return }
        var anyActive = false
        for m in modules where m.isActive { anyActive = true; break }
        guard anyActive else { return }

        let l = left.pointer, r = right.pointer
        let c0 = channels[0]
        for i in 0..<frames { l[i] = c0[i] }
        if channelCount > 1 {
            let c1 = channels[1]
            for i in 0..<frames { r[i] = c1[i] }
        } else {
            for i in 0..<frames { r[i] = c0[i] }
        }

        for k in 0..<Self.moduleCount {
            modules[params.orderAt(k)].run(l, r, frames: frames)
        }

        if channelCount > 1 {
            let c1 = channels[1]
            for i in 0..<frames { c0[i] = l[i]; c1[i] = r[i] }
        } else {
            for i in 0..<frames { c0[i] = (l[i] + r[i]) * 0.5 }
        }
    }
}
