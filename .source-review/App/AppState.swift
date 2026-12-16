import Combine
import SwiftUI

/// แท็บทั้งหมดตามสเปค
enum AppTab: Int, CaseIterable, Hashable {
    case library, player, console, eq, dynamics, effects, presets, settings

    var title: String {
        switch self {
        case .library: return "Library"
        case .player: return "DSP Player"
        case .console: return "Console"
        case .eq: return "EQ"
        case .dynamics: return "Dynamics"
        case .effects: return "Effects"
        case .presets: return "Presets"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .library: return "music.note.list"
        case .player: return "play.circle"
        case .console: return "slider.horizontal.3"
        case .eq: return "slider.vertical.3"
        case .dynamics: return "waveform.path"
        case .effects: return "sparkles"
        case .presets: return "square.stack"
        case .settings: return "gearshape"
        }
    }
}

/// Composition root: สร้างและถือ object หลักทั้งหมดของแอพ
@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .library

    let engine: AudioEngineManager
    let eq: GraphicEQNode
    let parametric: ParametricEQNode
    let dynamics: DynamicsNode
    let limiter: LimiterNode
    let effects: EffectsNode
    let analyzer: AnalyzerNode
    let downloadMonitor: DownloadMonitor
    let downloadCache: DownloadCache
    let online: OnlineServices
    let presets: PresetStore
    let localSource: LocalFileSource
    let player: PlayerViewModel
    let library: LibraryStore
    let youtubeWebController: WebController
    // เฟส 8
    let settings: AppSettings
    let compensation: LoudnessCompensationNode
    let sleepTimer: SleepTimerController
    let perTrackStore: PerTrackPresetStore
    let measurement: MeasurementEngine
    private let normalizer: NormalizationService
    private let perTrackCoordinator: PerTrackPresetCoordinator
    private var cancellables = Set<AnyCancellable>()

    init() {
        let settings = AppSettings()
        let normalizationNode = NormalizationNode()
        let compensation = LoudnessCompensationNode()
        let eq = GraphicEQNode()
        let parametric = ParametricEQNode()
        let dynamics = DynamicsNode()
        let limiter = LimiterNode()
        let effects = EffectsNode()
        let analyzer = AnalyzerNode()
        let monitor = DownloadMonitor()
        let cache = DownloadCache(onProgress: { fraction in
            Task { @MainActor in monitor.update(fraction) }
        })
        let online = OnlineServices(cache: cache)
        let engine = AudioEngineManager(graphicEQ: eq, parametricEQ: parametric,
                                        dynamics: dynamics, effects: effects, limiter: limiter,
                                        analyzer: analyzer, normalization: normalizationNode,
                                        compensation: compensation)
        let normalizer = NormalizationService(settings: settings, store: LoudnessStore(),
                                              node: normalizationNode, monitor: monitor)
        normalizer.currentProvider = { [weak engine] in
            guard let track = engine?.currentTrack, let url = engine?.currentFileURL else { return nil }
            return (track, url)
        }
        let sleepTimer = SleepTimerController(engine: engine)
        let perTrackStore = PerTrackPresetStore()
        let local = LocalFileSource()
        self.eq = eq
        self.parametric = parametric
        self.dynamics = dynamics
        self.limiter = limiter
        self.effects = effects
        self.analyzer = analyzer
        self.downloadMonitor = monitor
        self.downloadCache = cache
        self.online = online
        self.presets = PresetStore()
        self.engine = engine
        self.measurement = MeasurementEngine(sharedEngine: engine.engine)
        self.localSource = local
        let youtubeWebController = WebController(settings: settings)
        self.youtubeWebController = youtubeWebController
        self.player = PlayerViewModel(
            engine: engine,
            sources: [local, MusicLibrarySource(), online.direct, online.internetArchive, online.jamendo,
                      online.audius, online.ccmixter, online.freesound],
            monitor: monitor,
            cache: cache,
            normalizer: normalizer,
            sleepTimer: sleepTimer)
        self.player.onPlaybackWillStart = { [weak youtubeWebController] in
            youtubeWebController?.pausePlayback()
        }
        self.library = LibraryStore(localSource: local)
        self.settings = settings
        self.compensation = compensation
        self.sleepTimer = sleepTimer
        self.perTrackStore = perTrackStore
        self.normalizer = normalizer
        self.perTrackCoordinator = PerTrackPresetCoordinator(settings: settings, store: perTrackStore,
                                                             eq: eq, engine: engine)

        // ค่าตั้งที่มีผลต่อระบบเสียง/แคชทันที
        // บันทึกประวัติการฟังทุกครั้งที่เปลี่ยนเพลง (เก็บล่าสุด 100 เพลง)
        engine.$currentTrack
            .compactMap { $0 }
            .removeDuplicates { $0.id == $1.id }
            .sink { [weak self] track in
                self?.library.recordPlayed(track)
            }
            .store(in: &cancellables)

        settings.$bufferMS
            .sink { engine.setPreferredBufferDuration(Double($0) / 1_000) }
            .store(in: &cancellables)
        settings.$cacheLimitMB
            .sink { mb in Task { await cache.setMaxBytes(Int64(mb) * 1_000_000) } }
            .store(in: &cancellables)
    }
}
