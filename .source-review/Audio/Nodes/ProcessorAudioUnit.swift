import AudioToolbox
import AVFoundation
import os

/// ตัวประมวลผลเสียงแบบ in-place (ใช้กับ AUv3 ที่ห่อด้วย `ProcessorAudioUnit`)
protocol AudioProcessor: AnyObject {
    func prepare(format: AVAudioFormat, maxFrames: Int) throws
    func release()
    /// ประมวลผลในที่เดิมบน buffer ของแต่ละช่อง (เรียกใน audio render thread)
    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int)
}

/// กล่องส่งพารามิเตอร์จาก main thread → audio thread (ไม่เคยบล็อก audio thread: ใช้ try-lock)
/// P ต้องเป็น POD (ไม่มี class/array) เพราะคัดลอกใน audio thread
final class ParamMailbox<P> {
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let slot: UnsafeMutablePointer<P>
    private let dirty: UnsafeMutablePointer<Bool>

    init(initial: P) {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        slot = .allocate(capacity: 1)
        slot.initialize(to: initial)
        dirty = .allocate(capacity: 1)
        dirty.initialize(to: false)
    }

    deinit {
        slot.deinitialize(count: 1)
        slot.deallocate(); dirty.deallocate(); lock.deallocate()
    }

    /// main thread
    func post(_ value: P) {
        os_unfair_lock_lock(lock)
        slot.pointee = value
        dirty.pointee = true
        os_unfair_lock_unlock(lock)
    }

    /// audio thread: ถ้า main thread กำลังเขียนอยู่จะคืน false ทันที (ลองใหม่รอบหน้า)
    func fetch(into value: inout P) -> Bool {
        guard os_unfair_lock_trylock(lock) else { return false }
        defer { os_unfair_lock_unlock(lock) }
        guard dirty.pointee else { return false }
        value = slot.pointee
        dirty.pointee = false
        return true
    }
}

/// ดึงเสียงเข้า → ประมวลผล → ส่งออก (ไม่ allocate ใน render)
final class ProcessorRenderer {
    private static let maxChannels = 8
    let processor: AudioProcessor
    private var inputBuffer: AVAudioPCMBuffer?
    private var inputABL: UnsafeMutablePointer<AudioBufferList>?
    private var maxFrames = 0
    private let channelPointers: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    private let dummy: UnsafeMutablePointer<Float>

    init(processor: AudioProcessor) {
        self.processor = processor
        dummy = .allocate(capacity: 1)
        dummy.initialize(to: 0)
        channelPointers = .allocate(capacity: Self.maxChannels)
        channelPointers.initialize(repeating: dummy, count: Self.maxChannels)
    }

    deinit {
        channelPointers.deallocate()
        dummy.deallocate()
    }

    func prepare(format: AVAudioFormat, maxFrames: Int) throws {
        guard Int(format.channelCount) <= Self.maxChannels,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(maxFrames, 1))) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        inputBuffer = buffer
        inputABL = buffer.mutableAudioBufferList
        self.maxFrames = maxFrames
        try processor.prepare(format: format, maxFrames: maxFrames)
    }

    func release() {
        processor.release()
        inputABL = nil
        inputBuffer = nil
        maxFrames = 0
    }

    func render(actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
                timestamp: UnsafePointer<AudioTimeStamp>,
                frameCount: AUAudioFrameCount,
                outputData: UnsafeMutablePointer<AudioBufferList>,
                pullInput: AURenderPullInputBlock?) -> AUAudioUnitStatus {
        guard let pullInput, let inABL = inputABL else { return kAudioUnitErr_NoConnection }
        let frames = Int(frameCount)
        guard frames <= maxFrames else { return kAudioUnitErr_TooManyFramesToProcess }

        let inList = UnsafeMutableAudioBufferListPointer(inABL)
        let byteSize = UInt32(frames * MemoryLayout<Float>.size)
        for i in 0..<inList.count { inList[i].mDataByteSize = byteSize }
        let status = pullInput(actionFlags, timestamp, frameCount, 0, inABL)
        guard status == noErr else { return status }

        let outList = UnsafeMutableAudioBufferListPointer(outputData)
        let channels = min(inList.count, outList.count)
        var processable = 0
        for c in 0..<channels {
            if outList[c].mData == nil { outList[c].mData = inList[c].mData }
            outList[c].mDataByteSize = byteSize
            guard let srcRaw = inList[c].mData, let dstRaw = outList[c].mData else { continue }
            let src = srcRaw.assumingMemoryBound(to: Float.self)
            let dst = dstRaw.assumingMemoryBound(to: Float.self)
            if src != dst { dst.update(from: src, count: frames) }
            if c < Self.maxChannels {
                channelPointers[c] = dst
                processable = c + 1
            }
        }
        processor.process(channels: channelPointers, channelCount: processable, frames: frames)
        return noErr
    }
}

/// ตัวประมวลผลที่ปล่อยเสียงผ่านเฉย ๆ (ใช้เมื่อสร้าง kernel ไม่ได้)
private final class PassthroughProcessor: AudioProcessor {
    func prepare(format: AVAudioFormat, maxFrames: Int) throws {}
    func release() {}
    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>, channelCount: Int, frames: Int) {}
}

/// AUv3 พื้นฐาน: effect 1 in 1 out ทุกจำนวนช่อง ห่อ `AudioProcessor`
class ProcessorAudioUnit: AUAudioUnit {
    private let renderer: ProcessorRenderer
    private var inputBusArray: AUAudioUnitBusArray?
    private var outputBusArray: AUAudioUnitBusArray?

    init(processor: AudioProcessor,
         componentDescription: AudioComponentDescription,
         options: AudioComponentInstantiationOptions = []) throws {
        renderer = ProcessorRenderer(processor: processor)
        try super.init(componentDescription: componentDescription, options: options)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        let inBus = try AUAudioUnitBus(format: format)
        let outBus = try AUAudioUnitBus(format: format)
        inputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inBus])
        outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outBus])
    }

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        renderer = ProcessorRenderer(processor: PassthroughProcessor())
        try super.init(componentDescription: componentDescription, options: options)
    }

    override var inputBusses: AUAudioUnitBusArray {
        inputBusArray ?? AUAudioUnitBusArray(audioUnit: self, busType: .input)
    }

    override var outputBusses: AUAudioUnitBusArray {
        outputBusArray ?? AUAudioUnitBusArray(audioUnit: self, busType: .output)
    }

    override var channelCapabilities: [NSNumber]? { [-1, -1] }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        guard inputBusses.count > 0 else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        try renderer.prepare(format: inputBusses[0].format, maxFrames: Int(maximumFramesToRender))
    }

    override func deallocateRenderResources() {
        renderer.release()
        super.deallocateRenderResources()
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        let renderer = self.renderer
        return { actionFlags, timestamp, frameCount, _, outputData, _, pullInputBlock in
            renderer.render(actionFlags: actionFlags, timestamp: timestamp, frameCount: frameCount,
                            outputData: outputData, pullInput: pullInputBlock)
        }
    }
}

// MARK: - AUv3 ของ Dynamics และ Limiter

final class DynamicsAudioUnit: ProcessorAudioUnit {
    let kernel: DynamicsKernel

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        let k = DynamicsKernel()
        kernel = k
        try super.init(processor: k, componentDescription: componentDescription, options: options)
    }
}

final class LimiterAudioUnit: ProcessorAudioUnit {
    let kernel: LimiterKernel

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        let k = LimiterKernel()
        kernel = k
        try super.init(processor: k, componentDescription: componentDescription, options: options)
    }
}

final class EffectsAudioUnit: ProcessorAudioUnit {
    let kernel: EffectsKernel

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        let k = EffectsKernel()
        kernel = k
        try super.init(processor: k, componentDescription: componentDescription, options: options)
    }
}

enum DynamicsRegistration {
    static let dynamicsDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: fourCC("dyn1"),
        componentManufacturer: fourCC("EQAp"), componentFlags: 0, componentFlagsMask: 0)
    static let limiterDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: fourCC("lim1"),
        componentManufacturer: fourCC("EQAp"), componentFlags: 0, componentFlagsMask: 0)

    static let linearPhaseDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: fourCC("lpeq"),
        componentManufacturer: fourCC("EQAp"), componentFlags: 0, componentFlagsMask: 0)

    static let effectsDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: fourCC("fx01"),
        componentManufacturer: fourCC("EQAp"), componentFlags: 0, componentFlagsMask: 0)

    private static let registered: Bool = {
        AUAudioUnit.registerSubclass(DynamicsAudioUnit.self, as: dynamicsDescription,
                                     name: "EQApp: Dynamics", version: 1)
        AUAudioUnit.registerSubclass(LimiterAudioUnit.self, as: limiterDescription,
                                     name: "EQApp: Limiter", version: 1)
        AUAudioUnit.registerSubclass(LinearPhaseEQAudioUnit.self, as: linearPhaseDescription,
                                     name: "EQApp: Linear-phase EQ", version: 1)
        AUAudioUnit.registerSubclass(EffectsAudioUnit.self, as: effectsDescription,
                                     name: "EQApp: Effects", version: 1)
        return true
    }()

    static func ensureRegistered() { _ = registered }
}
