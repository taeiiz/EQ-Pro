import AVFoundation
import Combine

/// Gain คงที่ต่อเพลงสำหรับ Loudness normalize (ต้นสาย ก่อน Preamp/EQ)
/// เปลี่ยนค่าแบบ ramp ~100 ms จึงไม่คลิกเมื่อเปิด/ปิดขณะเล่น
@MainActor
final class NormalizationNode: ObservableObject {
    let unit = AVAudioUnitEQ(numberOfBands: 1)
    @Published private(set) var gainDB: Double = 0
    private var ramper: ParameterRamper?

    init() {
        unit.bands[0].bypass = true           // ใช้เฉพาะ globalGain
        unit.globalGain = 0
        ramper = ParameterRamper(initialValues: [0], timeConstant: 0.1,
                                 apply: { [weak self] _, value in self?.unit.globalGain = value })
    }

    func setGain(_ db: Double) {
        let clamped = Float(min(max(db, -24), 24))
        gainDB = Double(clamped)
        ramper?.setTargets([clamped])
    }
}
