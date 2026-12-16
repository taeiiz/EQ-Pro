import AVFoundation
import Combine
import os

enum PlaybackState: Equatable {
    case stopped, playing, paused
}

enum AudioEngineError: LocalizedError {
    case cannotOpenFile(String)
    case noFileLoaded

    var errorDescription: String? {
        switch self {
        case .cannotOpenFile(let reason):
            return "เปิดไฟล์เสียงไม่ได้ (อาจเป็นไฟล์ DRM หรือรูปแบบที่ไม่รองรับ): \(reason)"
        case .noFileLoaded:
            return "ยังไม่ได้เลือกเพลง"
        }
    }
}

/// หัวใจของระบบเสียง: AVAudioEngine + AVAudioPlayerNode
/// เฟส 4: player → preamp → Graphic EQ → Parametric EQ → Dynamics → Effects → Pitch/Time → Limiter → mixer → output
/// เฟสถัดไปจะแทรกโหนด Dynamics/Effects ที่ `rebuildGraph(format:)` จุดเดียว
@MainActor
final class AudioEngineManager: ObservableObject {

    // MARK: - State ที่ UI ดู
    @Published private(set) var state: PlaybackState = .stopped
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTrack: Track?

    /// เรียกเมื่อเพลงเล่นจบเอง (ให้ PlayerViewModel เลือกเพลงถัดไป)
    var onTrackFinished: (@MainActor () -> Void)?

    // MARK: - Audio graph
    let engine = AVAudioEngine()
    let playerNode = AVAudioPlayerNode()
    /// Preamp + Graphic EQ (เฟส 2)
    let graphicEQ: GraphicEQNode
    /// Parametric EQ (เฟส 3, AUv3 ที่เขียนเอง)
    let parametricEQ: ParametricEQNode
    /// Dynamics (เฟส 4) และ Limiter ท้ายสาย
    let dynamics: DynamicsNode
    let limiter: LimiterNode
    /// Effects (เฟส 5)
    let effects: EffectsNode
    /// Analyzer (เฟส 6): tap ที่ mainMixerNode
    let analyzer: AnalyzerNode
    /// เฟส 8: Loudness normalize (ต้นสาย) และ Loudness compensation (ISO 226)
    let normalization: NormalizationNode
    let compensation: LoudnessCompensationNode
    /// ไฟล์ที่กำลังเล่น (ใช้วิเคราะห์ความดังเมื่อผู้ใช้เปิด normalize ระหว่างเล่น)
    private(set) var currentFileURL: URL?

    private var audioFile: AVAudioFile?
    private var scopedURL: URL?
    private var startFrame: AVAudioFramePosition = 0   // เฟรมที่เริ่ม schedule ล่าสุด
    private var scheduleToken = 0                      // ใช้ทิ้ง callback ของ schedule เก่า
    private var needsReschedule = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var resumeAfterInterruption = false

    /// ขนาด IO buffer ที่ต้องการ (ผู้ใช้เลือกได้ใน Settings เฟสถัดไป)
    private(set) var preferredBufferDuration: TimeInterval = 0.02

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "EQApp", category: "Audio")

    // MARK: - Init
    init(graphicEQ: GraphicEQNode, parametricEQ: ParametricEQNode,
         dynamics: DynamicsNode, effects: EffectsNode, limiter: LimiterNode,
         analyzer: AnalyzerNode, normalization: NormalizationNode,
         compensation: LoudnessCompensationNode) {
        self.graphicEQ = graphicEQ
        self.parametricEQ = parametricEQ
        self.dynamics = dynamics
        self.limiter = limiter
        self.effects = effects
        self.analyzer = analyzer
        self.normalization = normalization
        self.compensation = compensation
        engine.attach(playerNode)
        for node in chainNodes where node !== playerNode { engine.attach(node) }
        configureSession()
        observeSystemNotifications()
        analyzer.attach(engine: engine)
    }

    // MARK: - Session
    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setPreferredIOBufferDuration(preferredBufferDuration)
        } catch {
            log.error("ตั้งค่า AVAudioSession ไม่สำเร็จ: \(error.localizedDescription)")
        }
    }

    private func activateSession() throws {
        try AVAudioSession.sharedInstance().setActive(true)
    }

    /// ปรับความดังของ player (0…1) ใช้ทำ fade ของ Sleep timer
    func setFade(_ gain: Float) {
        playerNode.volume = min(max(gain, 0), 1)
    }

    func setPreferredBufferDuration(_ value: TimeInterval) {
        preferredBufferDuration = value
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(value)
    }

    // MARK: - Graph
    /// จุดเดียวที่ประกอบสายสัญญาณ (เฟสถัดไปแทรก EQ ฯลฯ ที่นี่)
    /// ลำดับสาย: player → normalize → preamp → Graphic EQ → Parametric (biquad) → Linear-phase (FIR)
    /// → Loudness compensation → Dynamics → Effects → Pitch/Time → Limiter (ท้ายสายเสมอ) → mixer
    private var chainNodes: [AVAudioNode] {
        [playerNode, normalization.unit, graphicEQ.preampUnit, graphicEQ.eqUnit,
         parametricEQ.effectUnit, parametricEQ.linearUnit, compensation.effectUnit,
         dynamics.effectUnit, effects.effectUnit, effects.timePitchUnit, limiter.effectUnit]
    }

    private func rebuildGraph(format: AVAudioFormat) {
        let chain = chainNodes
        for node in chain { engine.disconnectNodeOutput(node) }
        for (a, b) in zip(chain, chain.dropFirst()) { engine.connect(a, to: b, format: format) }
        engine.connect(limiter.effectUnit, to: engine.mainMixerNode, format: format)
        parametricEQ.noteSampleRate(format.sampleRate)
        compensation.noteSampleRate(format.sampleRate)
        analyzer.refreshTap()
    }

    // MARK: - Load / Transport

    /// โหลดไฟล์เสียงจาก URL แล้ว (ถ้า autoPlay) เริ่มเล่น
    func load(url: URL, track: Track, autoPlay: Bool = true) throws {
        // หยุดของเดิมก่อน
        scheduleToken += 1
        playerNode.stop()
        stopTimer()
        releaseScopedAccess()

        if url.startAccessingSecurityScopedResource() { scopedURL = url }

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            releaseScopedAccess()
            audioFile = nil
            currentFileURL = nil
            currentTrack = nil
            duration = 0
            currentTime = 0
            state = .stopped
            throw AudioEngineError.cannotOpenFile(error.localizedDescription)
        }

        audioFile = file
        currentFileURL = url
        let sampleRate = file.processingFormat.sampleRate
        duration = sampleRate > 0 ? Double(file.length) / sampleRate : 0
        currentTrack = track
        currentTime = 0

        rebuildGraph(format: file.processingFormat)
        scheduleFrom(frame: 0)
        state = .paused

        if autoPlay { try play() }
    }

    func play() throws {
        guard audioFile != nil else { throw AudioEngineError.noFileLoaded }
        try activateSession()

        let engineWasRunning = engine.isRunning
        if !engineWasRunning {
            engine.prepare()
            try engine.start()
        }

        if needsReschedule {
            scheduleFrom(frame: 0)
        } else if !engineWasRunning {
            // engine เคยถูกระบบหยุด (เช่น interruption) → schedule ใหม่จากตำแหน่งเดิม
            scheduleFrom(frame: frame(for: currentTime))
        }

        playerNode.play()
        state = .playing
        startTimer()
    }

    func pause() {
        guard state == .playing else { return }
        currentTime = computeCurrentTime()   // เก็บเวลาก่อนเปลี่ยน state
        playerNode.pause()
        stopTimer()
        state = .paused
    }

    func togglePlayPause() throws {
        if state == .playing { pause() } else { try play() }
    }

    func stop() {
        scheduleToken += 1
        playerNode.stop()
        stopTimer()
        needsReschedule = true
        startFrame = 0
        currentTime = 0
        state = .stopped
        engine.pause()   // ประหยัดพลังงานเมื่อไม่เล่น
    }

    func seek(to time: TimeInterval) {
        guard audioFile != nil else { return }
        let target = min(max(time, 0), max(duration - 0.05, 0))
        let wasPlaying = state == .playing
        scheduleFrom(frame: frame(for: target))
        currentTime = target
        if wasPlaying {
            playerNode.play()
        } else if state == .stopped {
            state = .paused
        }
    }

    // MARK: - Scheduling

    private func frame(for time: TimeInterval) -> AVAudioFramePosition {
        guard let file = audioFile else { return 0 }
        return AVAudioFramePosition(time * file.processingFormat.sampleRate)
    }

    /// schedule ไฟล์ตั้งแต่เฟรมที่กำหนดจนจบ (ใช้ทั้งเริ่มเล่นและ seek)
    private func scheduleFrom(frame: AVAudioFramePosition) {
        guard let file = audioFile else { return }

        scheduleToken += 1
        playerNode.stop()
        let token = scheduleToken

        let safeFrame = min(max(frame, 0), max(file.length - 1, 0))
        let remaining = AVAudioFrameCount(max(file.length - safeFrame, 0))
        startFrame = safeFrame
        needsReschedule = false
        guard remaining > 0 else { return }

        playerNode.scheduleSegment(file,
                                   startingFrame: safeFrame,
                                   frameCount: remaining,
                                   at: nil,
                                   completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.scheduleToken == token else { return }
                self.handleFinished()
            }
        }
    }

    private func handleFinished() {
        scheduleToken += 1          // กัน callback ซ้ำจาก stop()
        playerNode.stop()
        stopTimer()
        needsReschedule = true
        startFrame = 0
        currentTime = 0
        state = .stopped
        onTrackFinished?()
    }

    // MARK: - Time

    private func computeCurrentTime() -> TimeInterval {
        guard let file = audioFile,
              let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return currentTime
        }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return currentTime }
        let played = max(playerTime.sampleTime, 0)
        return min(Double(startFrame + played) / sampleRate, duration)
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)   // .common เพื่อให้เดินต่อขณะ scroll
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard state == .playing else { return }
        currentTime = computeCurrentTime()
    }

    private func releaseScopedAccess() {
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    // MARK: - System notifications (interruption / route change / engine config)

    private func observeSystemNotifications() {
        let nc = NotificationCenter.default

        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification,
                                        object: nil, queue: .main) { [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor in
                self?.handleInterruption(typeValue: typeValue, optionValue: optionValue)
            }
        })

        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification,
                                        object: nil, queue: .main) { [weak self] note in
            let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                self?.handleRouteChange(reasonValue: reasonValue)
            }
        })

        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange,
                                        object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.handleConfigurationChange()
            }
        })
    }

    private func handleInterruption(typeValue: UInt?, optionValue: UInt?) {
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            resumeAfterInterruption = (state == .playing)
            if state == .playing { pause() }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionValue ?? 0)
            if options.contains(.shouldResume), resumeAfterInterruption {
                do { try play() } catch {
                    log.error("เล่นต่อหลัง interruption ไม่สำเร็จ: \(error.localizedDescription)")
                }
            }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    private func handleRouteChange(reasonValue: UInt?) {
        guard let reasonValue,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        // ถอดหูฟัง/อุปกรณ์เสียงหลุด → หยุดชั่วคราว (พฤติกรรมมาตรฐานของ iOS)
        if reason == .oldDeviceUnavailable, state == .playing {
            pause()
        }
    }

    /// ระบบเปลี่ยนค่า hardware (เช่น sample rate) แล้ว engine หยุดเอง → ประกอบใหม่แล้วเล่นต่อ
    private func handleConfigurationChange() {
        guard let file = audioFile, state != .stopped else { return }
        let wasPlaying = state == .playing
        let resumeFrame = frame(for: currentTime)

        rebuildGraph(format: file.processingFormat)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            log.error("restart engine ไม่สำเร็จ: \(error.localizedDescription)")
            stopTimer()
            state = .paused
            return
        }
        analyzer.refreshTap()
        scheduleFrom(frame: resumeFrame)
        if wasPlaying { playerNode.play() }
    }
}
