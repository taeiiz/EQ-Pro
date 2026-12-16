import Foundation
import Combine

/// Sleep timer: นับถอยหลังแล้วเสียงค่อย ๆ เบาลง 10 วินาทีสุดท้ายก่อนหยุดเล่น · หรือหยุดเมื่อจบเพลงปัจจุบัน
@MainActor
final class SleepTimerController: ObservableObject {
    enum Mode: Equatable { case off, countdown, endOfTrack }

    static let fadeDuration: TimeInterval = 10
    static let minuteOptions = [15, 30, 45, 60, 90]

    @Published private(set) var mode: Mode = .off
    @Published private(set) var remaining: TimeInterval = 0

    private let engine: AudioEngineManager
    private var deadline: Date?
    private var task: Task<Void, Never>?
    /// เรียกเมื่อ timer หยุดเพลงแล้ว (ให้ VM อัปเดต Now Playing)
    var onFire: (() -> Void)?

    init(engine: AudioEngineManager) { self.engine = engine }

    func start(minutes: Int) {
        cancel()
        let seconds = TimeInterval(max(minutes, 1) * 60)
        deadline = Date().addingTimeInterval(seconds)
        remaining = seconds
        mode = .countdown
        task = Task { [weak self] in
            // ตรวจเวลาจาก deadline จริง (ไม่นับสะสม) จึงยังตรงแม้แอพถูกพักช่วงสั้น ๆ
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    func startEndOfTrack() {
        cancel()
        mode = .endOfTrack
    }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = nil
        remaining = 0
        mode = .off
        engine.setFade(1)
    }

    /// VM เรียกเมื่อเพลงจบเอง: true = ให้หยุดแทนที่จะเล่นเพลงถัดไป
    func consumeEndOfTrack() -> Bool {
        guard mode == .endOfTrack else { return false }
        mode = .off
        return true
    }

    private func tick() {
        guard mode == .countdown, let deadline else { return }
        remaining = max(deadline.timeIntervalSinceNow, 0)
        engine.setFade(SleepFade.gain(remaining: remaining, duration: Self.fadeDuration))
        if remaining <= 0 {
            engine.pause()
            engine.setFade(1)
            task?.cancel()
            task = nil
            self.deadline = nil
            mode = .off
            onFire?()
        }
    }
}
