import AudioToolbox
import AVFoundation

/// สร้างรหัส 4 ตัวอักษร (FourCC)
func fourCC(_ s: String) -> FourCharCode {
    s.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
}

/// AUv3 (in-process) ที่ห่อ ParametricEQKernel
final class ParametricEQAudioUnit: AUAudioUnit {

    let kernel = ParametricEQKernel()
    private var inputBusArray: AUAudioUnitBusArray?
    private var outputBusArray: AUAudioUnitBusArray?

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        let inBus = try AUAudioUnitBus(format: format)
        let outBus = try AUAudioUnitBus(format: format)
        inputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inBus])
        outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outBus])
    }

    override var inputBusses: AUAudioUnitBusArray {
        inputBusArray ?? AUAudioUnitBusArray(audioUnit: self, busType: .input)
    }

    override var outputBusses: AUAudioUnitBusArray {
        outputBusArray ?? AUAudioUnitBusArray(audioUnit: self, busType: .output)
    }

    /// จำนวนช่องขาเข้า = ขาออก (ทุกจำนวน)
    override var channelCapabilities: [NSNumber]? { [-1, -1] }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        guard let format = inputBusses.count > 0 ? inputBusses[0].format : nil else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        try kernel.prepare(format: format, maxFrames: Int(maximumFramesToRender))
    }

    override func deallocateRenderResources() {
        kernel.release()
        super.deallocateRenderResources()
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        let kernel = self.kernel
        return { actionFlags, timestamp, frameCount, _, outputData, _, pullInputBlock in
            kernel.render(actionFlags: actionFlags,
                          timestamp: timestamp,
                          frameCount: frameCount,
                          outputData: outputData,
                          pullInput: pullInputBlock)
        }
    }
}

/// ลงทะเบียน AUv3 ภายในแอพ (ทำครั้งเดียว)
enum ParametricEQRegistration {
    static let description = AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: fourCC("pEQ1"),
        componentManufacturer: fourCC("EQAp"),
        componentFlags: 0,
        componentFlagsMask: 0)

    private static let registered: Bool = {
        AUAudioUnit.registerSubclass(ParametricEQAudioUnit.self,
                                     as: description,
                                     name: "EQApp: Parametric EQ",
                                     version: 1)
        return true
    }()

    static func ensureRegistered() { _ = registered }
}
