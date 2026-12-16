import AVFoundation
import Combine

/// บันทึกสถานะ Parametric EQ ลงเครื่อง
struct ParametricSnapshot: Codable {
    var bands: [BandConfig]
    var isBypassed: Bool
    var slotA: [BandConfig]?
    var slotB: [BandConfig]?
    var isSlotB: Bool
    var phaseMode: EQPhaseMode?
}

/// Parametric EQ 1–16 แบนด์ (ค่าเริ่มต้น 8) ผ่าน AUv3 ที่เขียนเอง
/// สาย: ... → Graphic EQ → Parametric EQ → mixer
///
/// การแก้ไข:
/// - แก้ต่อเนื่อง (ลากจุด/สไลเดอร์): เรียก `beginEdit()` → `editBand` หลายครั้ง → `endEdit()` = 1 ขั้น Undo
/// - แก้ครั้งเดียว (เปลี่ยนชนิด/เพิ่ม/ลบ): ใช้ `commitBand` / `addBand` / `removeBand` (1 ขั้น Undo ต่อครั้ง)
@MainActor
final class ParametricEQNode: ObservableObject {
    enum Slot: String { case a = "A", b = "B" }

    let effectUnit: AVAudioUnitEffect
    private let kernel: ParametricEQKernel?
    /// FIR เฟสเชิงเส้น (ใช้เมื่อ phaseMode ≠ .minimum)
    let linearUnit: AVAudioUnitEffect
    private let linearKernel: LinearPhaseEQKernel?

    /// false = สร้าง AudioUnit ไม่สำเร็จ (เสียงจะผ่านไปเฉย ๆ ไม่มีผลของ Parametric EQ)
    let isDSPAvailable: Bool
    var isLinearPhaseAvailable: Bool { linearKernel?.isAvailable == true }

    @Published private(set) var bands: [BandConfig] = BandConfig.defaultBands()
    @Published private(set) var isBypassed = false
    @Published var selectedBandID: UUID?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var activeSlot: Slot = .a
    /// sample rate ที่ใช้วาดกราฟ (อัปเดตจาก engine)
    @Published private(set) var displaySampleRate: Double = 48_000
    /// ช่องที่กราฟแสดง (ไม่กระทบเสียง): L+R = เส้นของแบนด์ที่ใช้ทั้งสองข้าง + ทุกข้าง
    @Published var graphChannel: ChannelMode = .both

    /// แบนด์ที่มีผลกับช่องที่เลือกดูในกราฟ
    func bands(forGraph channel: ChannelMode) -> [BandConfig] {
        switch channel {
        case .both: return bands
        case .left: return bands.filter { $0.channel.affectsLeft() }
        case .right: return bands.filter { $0.channel.affectsRight() }
        }
    }
    @Published private(set) var phaseMode: EQPhaseMode = .minimum
    private var designTask: Task<Void, Never>?

    private var history = EditHistory<[BandConfig]>(limit: 100)
    private var editOpen = false
    private var pendingPush = false
    private var slotA: [BandConfig]?
    private var slotB: [BandConfig]?
    private var saveTask: Task<Void, Never>?
    private let defaults: UserDefaults
    private static let defaultsKey = "eq.parametric.current"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ParametricEQRegistration.ensureRegistered()
        DynamicsRegistration.ensureRegistered()
        let unit = AVAudioUnitEffect(audioComponentDescription: ParametricEQRegistration.description)
        effectUnit = unit
        let au = unit.auAudioUnit as? ParametricEQAudioUnit
        kernel = au?.kernel
        isDSPAvailable = au != nil
        let linear = AVAudioUnitEffect(audioComponentDescription: DynamicsRegistration.linearPhaseDescription)
        linearUnit = linear
        linearKernel = (linear.auAudioUnit as? LinearPhaseEQAudioUnit)?.kernel

        restoreSnapshot()
        // ถ้าเครื่องสร้าง FIR engine ไม่สำเร็จ ให้กลับไป Minimum-phase แทนการปิด EQ ทั้งชุด
        if phaseMode != .minimum && !isLinearPhaseAvailable { phaseMode = .minimum }
        selectedBandID = bands.first?.id
        pushToKernel()
    }

    // MARK: - Engine

    /// engine แจ้ง sample rate ของเพลงที่กำลังเล่น (ใช้วาดกราฟให้ตรง)
    func noteSampleRate(_ rate: Double) {
        guard rate > 0, rate != displaySampleRate else { return }
        displaySampleRate = rate
        if phaseMode != .minimum { pushToKernel() }       // ออกแบบ FIR ใหม่ตาม sample rate
    }

    // MARK: - โหมดเฟส

    func setPhaseMode(_ mode: EQPhaseMode) {
        guard phaseMode != mode else { return }
        guard mode == .minimum || isLinearPhaseAvailable else { return }
        phaseMode = mode
        pushToKernel()
        scheduleSave()
    }

    /// ความหน่วงเพิ่มจากโหมด Linear-phase (ms)
    var latencyMS: Double { phaseMode.latencyMS(sampleRate: displaySampleRate) }

    // MARK: - Bypass

    func setBypassed(_ value: Bool) {
        guard isBypassed != value else { return }
        isBypassed = value
        pushToKernel()
        scheduleSave()
    }

    // MARK: - แก้ต่อเนื่อง (ลาก)

    func beginEdit() {
        editOpen = true
        pendingPush = true
    }

    func endEdit() {
        editOpen = false
        pendingPush = false
        scheduleSave()
    }

    /// แก้แบนด์ระหว่างลาก (ต้อง beginEdit ก่อน) ไม่บันทึก Undo ซ้ำ
    func editBand(_ id: UUID, _ change: (inout BandConfig) -> Void) {
        guard let index = bands.firstIndex(where: { $0.id == id }) else { return }
        var updated = bands[index]
        change(&updated)
        updated = updated.clamped()
        guard updated != bands[index] else { return }   // ไม่เปลี่ยน = ไม่สร้างขั้น Undo เปล่า
        if editOpen {
            if pendingPush { recordUndo(); pendingPush = false }
        } else {
            recordUndo()
        }
        bands[index] = updated
        pushToKernel()
    }

    // MARK: - แก้ครั้งเดียว

    func commitBand(_ id: UUID, _ change: (inout BandConfig) -> Void) {
        guard let index = bands.firstIndex(where: { $0.id == id }) else { return }
        var updated = bands[index]
        change(&updated)
        updated = updated.clamped()
        guard updated != bands[index] else { return }
        recordUndo()
        bands[index] = updated
        pushToKernel()
        scheduleSave()
    }

    /// เปลี่ยนชนิดฟิลเตอร์ (ตั้ง Q เป็นค่าเริ่มต้นของชนิดใหม่)
    func setType(_ type: FilterType, for id: UUID) {
        commitBand(id) {
            $0.type = type
            $0.q = type.defaultQ
        }
    }

    @discardableResult
    func addBand() -> UUID? {
        guard bands.count < BandConfig.maxBands else { return nil }
        recordUndo()
        let band = BandConfig(type: .peak, frequency: freeFrequency())
        bands.append(band)
        selectedBandID = band.id
        pushToKernel()
        scheduleSave()
        return band.id
    }

    func removeBand(_ id: UUID) {
        guard bands.count > 1, let index = bands.firstIndex(where: { $0.id == id }) else { return }
        recordUndo()
        bands.remove(at: index)
        if selectedBandID == id { selectedBandID = bands.indices.contains(index) ? bands[index].id : bands.last?.id }
        pushToKernel()
        scheduleSave()
    }

    /// ใช้ชุดแบนด์ที่นำเข้า (เช่น จาก AutoEq) แทนของเดิม บันทึก Undo ได้ และเปิดใช้ถ้า Bypass อยู่
    func applyImportedBands(_ imported: [BandConfig]) {
        let cleaned = imported.prefix(BandConfig.maxBands).map { $0.clamped() }
        guard !cleaned.isEmpty else { return }
        recordUndo()
        bands = Array(cleaned)
        selectedBandID = bands.first?.id
        if isBypassed { isBypassed = false }
        refreshHistoryFlags()
        pushToKernel()
        scheduleSave()
    }

    func resetAll() {
        recordUndo()
        bands = BandConfig.defaultBands()
        selectedBandID = bands.first?.id
        pushToKernel()
        scheduleSave()
    }

    /// Load an 11-band ReEQ-style layout while keeping a single undo step.
    func loadReEQLayout() {
        let next = BandConfig.reEQBands()
        guard bands != next else { return }
        recordUndo()
        bands = next
        selectedBandID = bands.first?.id
        pushToKernel()
        scheduleSave()
    }

    // MARK: - Undo / Redo

    func undo() {
        guard let previous = history.undo(current: bands) else { return }
        restore(previous)
    }

    func redo() {
        guard let next = history.redo(current: bands) else { return }
        restore(next)
    }

    private func recordUndo() {
        history.record(bands)
        refreshHistoryFlags()
    }

    private func restore(_ newBands: [BandConfig]) {
        bands = newBands
        if let sel = selectedBandID, !bands.contains(where: { $0.id == sel }) {
            selectedBandID = bands.first?.id
        }
        refreshHistoryFlags()
        pushToKernel()
        scheduleSave()
    }

    private func refreshHistoryFlags() {
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    // MARK: - A/B compare

    /// สลับชุดค่า A ↔ B (ชุดที่ยังว่างจะเริ่มจากสำเนาของค่าปัจจุบัน)
    func toggleAB() {
        switch activeSlot {
        case .a:
            slotA = bands
            bands = slotB ?? bands
            activeSlot = .b
        case .b:
            slotB = bands
            bands = slotA ?? bands
            activeSlot = .a
        }
        if let sel = selectedBandID, !bands.contains(where: { $0.id == sel }) {
            selectedBandID = bands.first?.id
        }
        pushToKernel()
        scheduleSave()
    }

    // MARK: - Helpers

    /// ความถี่ที่อยู่กลางช่องว่างที่ใหญ่ที่สุด (แบบ log) สำหรับแบนด์ใหม่
    private func freeFrequency() -> Float {
        let edges = ([20.0, 20_000.0] + bands.map { Double($0.frequency) }).sorted()
        var bestMid = 1_000.0
        var bestGap = 0.0
        for i in 0..<(edges.count - 1) {
            let gap = log(edges[i + 1] / max(edges[i], 1))
            if gap > bestGap {
                bestGap = gap
                bestMid = sqrt(edges[i] * edges[i + 1])
            }
        }
        return Float(bestMid)
    }

    private func pushToKernel() {
        switch phaseMode {
        case .minimum:
            designTask?.cancel()
            linearKernel?.setEnabled(false)
            kernel?.update(bands: bands, bypassed: isBypassed)
        case .linear2048, .linear4096:
            kernel?.update(bands: [], bypassed: true)        // ปิด biquad (ใช้ FIR แทน)
            linearKernel?.setEnabled(true)
            scheduleLinearDesign()
        }
    }

    /// ออกแบบ FIR บน background (หน่วง 40 ms กันคำนวณถี่ขณะลากจุดบนกราฟ)
    private func scheduleLinearDesign() {
        designTask?.cancel()
        let activeBands = isBypassed ? [] : bands.filter { $0.channel == .both }
        let rate = displaySampleRate
        let taps = phaseMode.taps ?? 2_048
        let kernel = linearKernel
        designTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 40_000_000)
            if Task.isCancelled { return }
            let fir = LinearPhaseDesigner.design(bands: activeBands, sampleRate: rate, taps: taps)
            if Task.isCancelled { return }
            kernel?.setFilter(fir)
        }
    }

    // MARK: - Persistence

    private func restoreSnapshot() {
        guard let data = defaults.data(forKey: Self.defaultsKey),
              let snap = try? JSONDecoder().decode(ParametricSnapshot.self, from: data),
              !snap.bands.isEmpty else { return }
        bands = Array(snap.bands.prefix(BandConfig.maxBands)).map { $0.clamped() }
        isBypassed = snap.isBypassed
        slotA = snap.slotA
        slotB = snap.slotB
        activeSlot = snap.isSlotB ? .b : .a
        phaseMode = snap.phaseMode ?? .minimum
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            let snap = ParametricSnapshot(bands: self.bands, isBypassed: self.isBypassed,
                                          slotA: self.slotA, slotB: self.slotB,
                                          isSlotB: self.activeSlot == .b,
                                          phaseMode: self.phaseMode)
            if let data = try? JSONEncoder().encode(snap) {
                self.defaults.set(data, forKey: Self.defaultsKey)
            }
        }
    }
}
