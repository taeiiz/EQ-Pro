import AVFoundation
import Combine

/// บันทึกสถานะ EQ ปัจจุบัน (กู้คืนตอนเปิดแอพ)
struct EQSnapshot: Codable {
    var bandGains: [Float]
    var preampDB: Float
    var isBypassed: Bool
    var presetName: String?
}

/// Graphic EQ 10 band + Preamp
/// สาย: playerNode → preampUnit → eqUnit → mainMixer
///
/// - ค่าที่ UI เห็น (`gains`, `preampDB`) คือ "ค่าเป้าหมาย"
///   ส่วนค่าที่เข้า AudioUnit ผ่าน ParameterRamper (ramp ~60 ms) เพื่อกัน zipper noise
/// - Bypass ใช้วิธี ramp gain ทั้งหมดไปที่ 0 dB ก่อน แล้วค่อยปิดหน่วยจริงเมื่อ ramp จบ
///   จึงไม่มีเสียงคลิกตอนสลับ
@MainActor
final class GraphicEQNode: ObservableObject {

    let preampUnit = AVAudioUnitEQ(numberOfBands: 1)
    let eqUnit = AVAudioUnitEQ(numberOfBands: GraphicEQSpec.bandCount)

    @Published private(set) var gains: [Float] = Array(repeating: 0, count: GraphicEQSpec.bandCount)
    @Published private(set) var preampDB: Float = 0
    @Published private(set) var isBypassed = false
    /// ชื่อ preset ที่ตรงกับค่าปัจจุบัน (nil = ผู้ใช้ปรับเอง)
    @Published private(set) var activePresetName: String? = "Flat"

    private var ramper: ParameterRamper?
    private var saveTask: Task<Void, Never>?
    private var undoStack: [Preset] = []
    private var redoStack: [Preset] = []
    private var lastHistoryCapture = Date.distantPast
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    private let defaults: UserDefaults
    private static let defaultsKey = "eq.graphic.current"

    /// index 0..9 = band gain, index 10 = preamp
    private static let preampIndex = GraphicEQSpec.bandCount

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        configureUnits()
        restoreSnapshot()

        ramper = ParameterRamper(
            initialValues: effectiveTargets(),
            apply: { [weak self] index, value in self?.writeToUnit(index: index, value: value) },
            onSettled: { [weak self] in
                guard let self else { return }
                self.setUnitsBypassed(self.isBypassed)
            })
        ramper?.jump(to: effectiveTargets())
        setUnitsBypassed(isBypassed)
    }

    // MARK: - Public API (UI เรียก)

    func setGain(band: Int, db: Float) {
        guard gains.indices.contains(band) else { return }
        let clamped = min(max(db, GraphicEQSpec.gainRange.lowerBound), GraphicEQSpec.gainRange.upperBound)
        guard gains[band] != clamped else { return }
        gains[band] = clamped
        activePresetName = nil
        refreshTargets()
        scheduleSave()
    }

    func setPreamp(db: Float) {
        let clamped = min(max(db, GraphicEQSpec.preampRange.lowerBound), GraphicEQSpec.preampRange.upperBound)
        guard preampDB != clamped else { return }
        recordUndoState()
        preampDB = clamped
        activePresetName = nil
        refreshTargets()
        scheduleSave()
    }

    func setBypassed(_ bypassed: Bool) {
        guard isBypassed != bypassed else { return }
        isBypassed = bypassed
        if !bypassed { setUnitsBypassed(false) }   // เปิดหน่วยก่อน แล้วค่อย ramp ขึ้น
        refreshTargets()
        scheduleSave()
    }

    func applyPreset(_ preset: Preset) {
        recordUndoState()
        applyPresetWithoutHistory(preset)
    }

    private func applyPresetWithoutHistory(_ preset: Preset) {
        let p = preset.sanitized()
        gains = p.bandGains
        preampDB = p.preampDB
        activePresetName = preset.name
        refreshTargets()
        scheduleSave()
    }

    func resetFlat() { applyPreset(.flat) }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(currentPreset(named: activePresetName ?? "Custom"))
        lastHistoryCapture = Date()
        applyPresetWithoutHistory(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(currentPreset(named: activePresetName ?? "Custom"))
        lastHistoryCapture = Date()
        applyPresetWithoutHistory(next)
    }

    private func recordUndoState() {
        // รวมการลาก slider ต่อเนื่องให้เป็นหนึ่งขั้น Undo ไม่สร้างประวัติหลายสิบรายการต่อวินาที
        let now = Date()
        guard now.timeIntervalSince(lastHistoryCapture) > 0.6 else { return }
        lastHistoryCapture = now
        undoStack.append(currentPreset(named: activePresetName ?? "Custom"))
        if undoStack.count > 50 { undoStack.removeFirst(undoStack.count - 50) }
        redoStack.removeAll()
    }

    /// เรียกหลังบันทึก preset ใหม่ เพื่อให้ UI แสดงชื่อ preset นั้น
    func markActivePreset(named name: String) {
        activePresetName = name
        scheduleSave()
    }

    /// สถานะปัจจุบันในรูป Preset (ไว้บันทึก)
    func currentPreset(named name: String) -> Preset {
        Preset(name: name, preampDB: preampDB, bandGains: gains)
    }

    // MARK: - Internals

    private func configureUnits() {
        for (i, band) in eqUnit.bands.enumerated() where i < GraphicEQSpec.bandCount {
            band.filterType = .parametric
            band.frequency = GraphicEQSpec.frequencies[i]
            band.bandwidth = GraphicEQSpec.bandwidth
            band.gain = 0
            band.bypass = false
        }
        eqUnit.globalGain = 0

        // หน่วย preamp ใช้เฉพาะ globalGain จึงปิดแบนด์เดียวที่มี
        preampUnit.bands[0].bypass = true
        preampUnit.globalGain = 0
    }

    private func effectiveTargets() -> [Float] {
        if isBypassed { return Array(repeating: 0, count: GraphicEQSpec.bandCount + 1) }
        return gains + [preampDB]
    }

    private func refreshTargets() {
        ramper?.setTargets(effectiveTargets())
    }

    private func writeToUnit(index: Int, value: Float) {
        if index < GraphicEQSpec.bandCount {
            eqUnit.bands[index].gain = value
        } else if index == Self.preampIndex {
            preampUnit.globalGain = value
        }
    }

    private func setUnitsBypassed(_ bypassed: Bool) {
        eqUnit.bypass = bypassed
        preampUnit.bypass = bypassed
    }

    // MARK: - Persistence

    private func restoreSnapshot() {
        guard let data = defaults.data(forKey: Self.defaultsKey),
              let snap = try? JSONDecoder().decode(EQSnapshot.self, from: data) else { return }
        let p = Preset(name: "", preampDB: snap.preampDB, bandGains: snap.bandGains).sanitized()
        gains = p.bandGains
        preampDB = p.preampDB
        isBypassed = snap.isBypassed
        activePresetName = snap.presetName
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            let snap = EQSnapshot(bandGains: self.gains, preampDB: self.preampDB,
                                  isBypassed: self.isBypassed, presetName: self.activePresetName)
            if let data = try? JSONEncoder().encode(snap) {
                self.defaults.set(data, forKey: Self.defaultsKey)
            }
        }
    }
}
