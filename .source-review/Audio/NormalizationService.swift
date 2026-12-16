import AVFoundation
import Combine

/// Loudness normalize ต่อเพลง: วิเคราะห์ความดัง (Integrated LUFS) ครั้งเดียวแล้วจำผล · ตั้ง gain ก่อนเริ่มเล่น
/// (เทียบเท่า ReplayGain แต่คำนวณเองจากสัญญาณ ไม่ต้องพึ่ง tag ในไฟล์)
@MainActor
final class NormalizationService: ObservableObject {
    private let settings: AppSettings
    private let store: LoudnessStore
    private let node: NormalizationNode
    private let monitor: DownloadMonitor?
    private var cancellables = Set<AnyCancellable>()
    private var refreshTask: Task<Void, Never>?

    /// ให้ engine บอกเพลง/ไฟล์ที่กำลังเล่น (ใช้เมื่อผู้ใช้เปลี่ยนค่าระหว่างเล่น)
    var currentProvider: (() -> (track: Track, url: URL)?)?

    init(settings: AppSettings, store: LoudnessStore, node: NormalizationNode, monitor: DownloadMonitor? = nil) {
        self.settings = settings
        self.store = store
        self.node = node
        self.monitor = monitor

        Publishers.Merge3(settings.$normalizationEnabled.map { _ in () },
                          settings.$normalizationTarget.map { _ in () },
                          settings.$preventClipping.map { _ in () })
            .dropFirst(3)                                   // ข้ามค่าเริ่มต้นที่ส่งตอน subscribe
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshCurrent() }
            .store(in: &cancellables)
    }

    /// ตั้ง gain ของเพลงนี้ก่อนเล่น (เรียกหลังได้ไฟล์ในเครื่องแล้ว)
    func prepareGain(for track: Track, url: URL) async {
        guard settings.normalizationEnabled else { node.setGain(0); return }
        let gain = await computeGain(for: track, url: url)
        if Task.isCancelled { return }
        node.setGain(gain)
    }

    private func refreshCurrent() {
        refreshTask?.cancel()
        guard settings.normalizationEnabled else { node.setGain(0); return }
        guard let current = currentProvider?() else { return }
        refreshTask = Task { await prepareGain(for: current.track, url: current.url) }
    }

    private func computeGain(for track: Track, url: URL) async -> Double {
        let key = track.stableKey
        let result: LoudnessResult
        if let cached = store.result(for: key) {
            result = cached
        } else {
            let token = monitor?.begin(title: L10n.t("กำลังวิเคราะห์ความดัง…"))
            defer { if let token { monitor?.end(token) } }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            let job = Task.detached(priority: .utility) {
                try LoudnessAnalyzer.analyze(url: url, isCancelled: { Task.isCancelled })
            }
            do {
                result = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
            } catch {
                return 0                                    // วิเคราะห์ไม่ได้/ถูกยกเลิก → ไม่ปรับ
            }
            store.set(result, for: key)
        }
        return NormalizationMath.gainDB(for: result, targetLUFS: settings.normalizationTarget,
                                        preventClipping: settings.preventClipping)
    }
}
