import Combine
import Foundation

/// จำค่า EQ (Graphic + Preamp) ต่อเพลง
@MainActor
final class PerTrackPresetStore: ObservableObject {
    @Published private(set) var presets: [String: Preset] = [:]
    private let fileURL: URL
    private var saveTask: Task<Void, Never>?

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("per-track-presets.json")
        }
        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode([String: Preset].self, from: data) {
            presets = decoded.mapValues { $0.sanitized() }
        }
    }

    func preset(for key: String) -> Preset? { presets[key] }

    func set(_ preset: Preset, for key: String) {
        presets[key] = preset.sanitized()
        scheduleSave()
    }

    func remove(key: String) {
        presets[key] = nil
        scheduleSave()
    }

    func removeAll() {
        presets.removeAll()
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self else { return }
            try? FileManager.default.createDirectory(at: self.fileURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(self.presets) { try? data.write(to: self.fileURL, options: .atomic) }
        }
    }
}

/// เชื่อมการเปลี่ยนเพลง ↔ ค่า EQ ต่อเพลง
/// - เปลี่ยนเพลง: ถ้ามีค่าที่จำไว้ → ใช้ทันที (ถ้าไม่มี คงค่าเดิมไว้)
/// - ผู้ใช้ปรับ EQ ระหว่างเล่น: บันทึกให้เพลงนั้น (หน่วง 0.8 วินาที) · ไม่บันทึกค่าที่แอพเพิ่งตั้งเอง
@MainActor
final class PerTrackPresetCoordinator {
    private let settings: AppSettings
    private let store: PerTrackPresetStore
    private let eq: GraphicEQNode
    private var currentKey: String?
    private var currentTrack: Track?
    private var suppressUntil = Date.distantPast
    private var cancellables = Set<AnyCancellable>()

    init(settings: AppSettings, store: PerTrackPresetStore, eq: GraphicEQNode, engine: AudioEngineManager) {
        self.settings = settings
        self.store = store
        self.eq = eq

        engine.$currentTrack
            .removeDuplicates { $0?.id == $1?.id }
            .sink { [weak self] track in self?.trackChanged(track) }
            .store(in: &cancellables)

        settings.$perTrackEQ
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.trackChanged(self.currentTrack)
            }
            .store(in: &cancellables)

        Publishers.Merge(eq.$gains.map { _ in () }, eq.$preampDB.map { _ in () })
            .dropFirst(2)
            .debounce(for: .milliseconds(800), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.eqChanged() }
            .store(in: &cancellables)
    }

    private func trackChanged(_ track: Track?) {
        currentTrack = track
        currentKey = track?.stableKey
        guard settings.perTrackEQ, let key = currentKey, let saved = store.preset(for: key) else { return }
        suppressUntil = Date().addingTimeInterval(1.5)
        eq.applyPreset(saved)
    }

    private func eqChanged() {
        guard settings.perTrackEQ, let key = currentKey, Date() >= suppressUntil else { return }
        store.set(eq.currentPreset(named: "Track"), for: key)
    }
}
