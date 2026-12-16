import Combine
import Foundation

enum RepeatMode: String, CaseIterable {
    case off, all, one
}

/// ตัวควบคุมการเล่น: Queue, shuffle, repeat, ต่อกับ engine และ lock screen
@MainActor
final class PlayerViewModel: ObservableObject {
    let engine: AudioEngineManager
    var onPlaybackWillStart: (() -> Void)?

    @Published private(set) var queue: [QueueItem] = []
    @Published private(set) var currentIndex: Int?
    @Published var shuffleEnabled = false {
        didSet { playedInShuffle = currentIndex.map { [$0] } ?? [] }
    }
    @Published var repeatMode: RepeatMode = .off
    @Published var errorMessage: String?

    private let sources: [String: AudioSource]
    private let monitor: DownloadMonitor?
    private let cache: DownloadCache?
    private let normalizer: NormalizationService?
    private let sleepTimer: SleepTimerController?
    private let nowPlaying = NowPlayingService()
    private var history: [Int] = []
    private var playedInShuffle: Set<Int> = []
    private var loadTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(engine: AudioEngineManager, sources: [AudioSource],
         monitor: DownloadMonitor? = nil, cache: DownloadCache? = nil,
         normalizer: NormalizationService? = nil, sleepTimer: SleepTimerController? = nil) {
        self.engine = engine
        self.sources = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
        self.monitor = monitor
        self.cache = cache
        self.normalizer = normalizer
        self.sleepTimer = sleepTimer
        sleepTimer?.onFire = { [weak self] in self?.refreshNowPlaying() }

        engine.onTrackFinished = { [weak self] in self?.advance(auto: true) }

        // ส่งต่อการเปลี่ยนแปลงของ engine ให้ View ที่ดู PlayerViewModel
        engine.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // อัปเดต lock screen เมื่อสถานะการเล่นเปลี่ยน
        engine.$state
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshNowPlaying() }
            .store(in: &cancellables)

        nowPlaying.configureRemoteCommands(.init(
            play: { [weak self] in self?.playIfPossible() },
            pause: { [weak self] in self?.engine.pause() },
            toggle: { [weak self] in self?.togglePlayPause() },
            next: { [weak self] in self?.next() },
            previous: { [weak self] in self?.previous() },
            seek: { [weak self] t in self?.seek(to: t) }
        ))
    }

    // MARK: - เริ่มเล่น

    /// ตั้งคิวใหม่จากรายการแล้วเล่นตั้งแต่ index ที่เลือก
    func play(tracks: [Track], startAt index: Int) {
        guard tracks.indices.contains(index) else { return }
        queue = tracks.map { QueueItem(track: $0) }
        history = []
        playedInShuffle = []
        startPlaying(at: index)
    }

    func startPlaying(at index: Int, recordHistory: Bool = false) {
        guard queue.indices.contains(index) else { return }
        if recordHistory, let current = currentIndex {
            history.append(current)
            if history.count > 200 { history.removeFirst() }
        }
        currentIndex = index
        playedInShuffle.insert(index)
        let track = queue[index].track

        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.loadAndPlay(track)
        }
    }

    private func loadAndPlay(_ track: Track) async {
        onPlaybackWillStart?()
        guard let source = sources[track.sourceID] else {
            errorMessage = "ไม่พบแหล่งเสียงของเพลงนี้"
            return
        }
        // หยุดเพลงเดิมชั่วคราวระหว่าง resolve/download/analyze เพื่อไม่ให้ gain เพลงใหม่กระทบเพลงเดิม
        engine.pause()
        // เพลงออนไลน์: แสดงแถบ "กำลังโหลด" ระหว่างดาวน์โหลดลงแคช
        let token = track.isRemote ? monitor?.begin(title: track.title) : nil
        defer { if let token { monitor?.end(token) } }
        do {
            let url = try await source.resolvePlayableURL(for: track)
            if Task.isCancelled { return }
            // วิเคราะห์/เรียกคืน loudness ก่อนเริ่มเล่น เพื่อไม่ให้เพลงเริ่มดังแล้วค่อยปรับระดับ
            await normalizer?.prepareGain(for: track, url: url)
            if Task.isCancelled { return }
            try engine.load(url: url, track: track, autoPlay: true)
            refreshNowPlaying()
            if let cache { await cache.purgeEphemeral(except: url) }       // ลบไฟล์ชั่วคราวของเพลงก่อนหน้า
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Transport

    func togglePlayPause() {
        if engine.currentTrack == nil {
            if let index = currentIndex ?? (queue.isEmpty ? nil : 0) { startPlaying(at: index) }
            return
        }
        do { try engine.togglePlayPause() } catch { errorMessage = error.localizedDescription }
        refreshNowPlaying()
    }

    private func playIfPossible() {
        if engine.state == .playing { return }
        togglePlayPause()
    }

    func stop() {
        loadTask?.cancel()
        sleepTimer?.cancel()
        engine.stop()
        refreshNowPlaying()
    }

    func seek(to time: TimeInterval) {
        engine.seek(to: time)
        refreshNowPlaying()
    }

    func next() { advance(auto: false) }

    func previous() {
        if queue.isEmpty || engine.currentTime > 3 {
            seek(to: 0)
            return
        }
        if shuffleEnabled, let last = history.popLast() {
            startPlaying(at: last)
            return
        }
        let current = currentIndex ?? 0
        if current > 0 {
            startPlaying(at: current - 1)
        } else if repeatMode == .all, !queue.isEmpty {
            startPlaying(at: queue.count - 1)
        } else {
            seek(to: 0)
        }
    }

    /// ไปเพลงถัดไป (auto = true เมื่อเพลงเล่นจบเอง)
    func advance(auto: Bool) {
        if auto, sleepTimer?.consumeEndOfTrack() == true {
            engine.stop()
            engine.setFade(1)
            refreshNowPlaying()
            return
        }
        if auto, repeatMode == .one {
            do { try engine.play() } catch { errorMessage = error.localizedDescription }
            return
        }
        if let n = nextIndex() {
            startPlaying(at: n, recordHistory: true)
        } else {
            stop()
        }
    }

    private func nextIndex() -> Int? {
        guard !queue.isEmpty else { return nil }
        let current = currentIndex ?? -1

        if shuffleEnabled {
            var candidates = queue.indices.filter { !playedInShuffle.contains($0) && $0 != current }
            if candidates.isEmpty {
                guard repeatMode == .all else { return nil }
                playedInShuffle = current >= 0 ? [current] : []
                candidates = queue.indices.filter { $0 != current }
                if candidates.isEmpty { return current >= 0 ? current : nil }
            }
            return candidates.randomElement()
        }

        let n = current + 1
        if n < queue.count { return n }
        return repeatMode == .all ? 0 : nil
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: - แก้ไขคิว

    func enqueue(_ track: Track) {
        queue.append(QueueItem(track: track))
    }

    func playNext(_ track: Track) {
        let insertAt = (currentIndex ?? -1) + 1
        queue.insert(QueueItem(track: track), at: min(insertAt, queue.count))
        history.removeAll()
    }

    func removeFromQueue(at offsets: IndexSet) {
        var removable = offsets
        if let current = currentIndex { removable.remove(current) }   // ห้ามลบเพลงที่กำลังเล่น
        guard !removable.isEmpty else { return }
        let current = currentIndex
        queue.remove(atOffsets: removable)
        if let current {
            currentIndex = current - removable.filter { $0 < current }.count
        }
        history.removeAll()
        playedInShuffle = currentIndex.map { [$0] } ?? []
    }

    func moveInQueue(from source: IndexSet, to destination: Int) {
        let currentID = currentIndex.map { queue[$0].id }
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentID { currentIndex = queue.firstIndex { $0.id == currentID } }
        history.removeAll()
        playedInShuffle = currentIndex.map { [$0] } ?? []
    }

    // MARK: - Lock screen
    func refreshNowPlaying() {
        nowPlaying.update(track: engine.currentTrack,
                          elapsed: engine.currentTime,
                          duration: engine.duration,
                          isPlaying: engine.state == .playing)
    }
}
