import AVFoundation

struct LinearPhaseParams {
    var enabled = false
}

/// Kernel ของ Linear-phase EQ (FIR ยาว) — เมื่อไม่เปิดใช้จะปล่อยเสียงผ่านโดยไม่หน่วง
final class LinearPhaseEQKernel: AudioProcessor {
    static let partitionSize = 512
    static let partitionCount = 8                       // รองรับ FIR สูงสุด 4096 tap

    private let convolver: FIRConvolver?
    private let mailbox = ParamMailbox(initial: LinearPhaseParams())
    private var enabled = false

    init() {
        convolver = FIRConvolver(partitionSize: Self.partitionSize, partitionCount: Self.partitionCount)
    }

    var isAvailable: Bool { convolver != nil }

    /// เปิด/ปิด (main thread)
    func setEnabled(_ on: Bool) { mailbox.post(LinearPhaseParams(enabled: on)) }

    /// ตั้งค่า FIR ใหม่ (thread ใดก็ได้ที่ไม่ใช่ audio thread)
    func setFilter(_ taps: [Float]) { convolver?.setFilter(taps) }

    func prepare(format: AVAudioFormat, maxFrames: Int) throws { convolver?.reset() }
    func release() {}

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>, channelCount: Int, frames: Int) {
        var p = LinearPhaseParams()
        if mailbox.fetch(into: &p), p.enabled != enabled {
            enabled = p.enabled
            convolver?.reset()                          // เริ่มจาก state สะอาดเมื่อสลับโหมด
        }
        guard enabled, let convolver else { return }
        convolver.process(channels: channels, channelCount: channelCount, frames: frames)
    }
}

final class LinearPhaseEQAudioUnit: ProcessorAudioUnit {
    let kernel: LinearPhaseEQKernel

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        let k = LinearPhaseEQKernel()
        kernel = k
        try super.init(processor: k, componentDescription: componentDescription, options: options)
    }
}
