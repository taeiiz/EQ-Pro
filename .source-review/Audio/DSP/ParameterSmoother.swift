import Foundation

/// ค่าพารามิเตอร์ที่ค่อย ๆ ไหลเข้าหาเป้าหมายแบบ one-pole (exponential)
/// ใช้กัน zipper noise: ไม่กระโดดค่าทันทีตอนผู้ใช้ลากสไลเดอร์/เปลี่ยน preset
/// (เป็น struct ล้วน ๆ ไม่แตะ audio จึงเทสต์ง่าย)
struct SmoothedValue {
    var current: Float
    var target: Float
    /// ค่าคงที่เวลา (วินาที) ~ถึง 63% ของระยะ; ถึง ~95% ที่ 3 เท่า
    let timeConstant: Float

    /// ระยะห่างที่ถือว่าถึงเป้าแล้ว (dB) แล้ว snap เข้าเป้าเลย
    static let snapThreshold: Float = 0.005

    init(current: Float, target: Float? = nil, timeConstant: Float = 0.02) {
        self.current = current
        self.target = target ?? current
        self.timeConstant = max(timeConstant, 0.0001)
    }

    var isSettled: Bool { current == target }

    /// เดินไป dt วินาที คืนค่าปัจจุบันใหม่
    @discardableResult
    mutating func advance(dt: Float) -> Float {
        guard !isSettled else { return current }
        let alpha = 1 - expf(-max(dt, 0) / timeConstant)
        current += (target - current) * alpha
        if abs(target - current) < Self.snapThreshold { current = target }
        return current
    }
}

/// ตัวขับ ramp: ถือชุดพารามิเตอร์หลายตัว แล้วเรียก `apply(index, value)` ทุก tick (~120 Hz)
/// จนทุกตัวถึงเป้า จากนั้นหยุด timer เอง (ไม่กินพลังงานตอนไม่มีอะไรเปลี่ยน)
@MainActor
final class ParameterRamper {
    private var values: [SmoothedValue]
    private let interval: TimeInterval
    private let apply: (Int, Float) -> Void
    private let onSettled: (() -> Void)?
    private var timer: Timer?
    private var lastTick: TimeInterval = 0

    init(initialValues: [Float],
         timeConstant: Float = 0.02,
         interval: TimeInterval = 1.0 / 120.0,
         apply: @escaping (Int, Float) -> Void,
         onSettled: (() -> Void)? = nil) {
        self.values = initialValues.map { SmoothedValue(current: $0, timeConstant: timeConstant) }
        self.interval = interval
        self.apply = apply
        self.onSettled = onSettled
    }

    /// ตั้งเป้าหมายใหม่ทั้งชุด (ค่าที่เปลี่ยนจะ ramp)
    func setTargets(_ targets: [Float]) {
        var changed = false
        for i in values.indices where i < targets.count {
            if values[i].target != targets[i] {
                values[i].target = targets[i]
                changed = true
            }
        }
        if changed { startTimer() }
    }

    /// กระโดดทันที (ใช้ตอนเริ่มแอพ ไม่ต้อง ramp)
    func jump(to targets: [Float]) {
        stopTimer()
        for i in values.indices where i < targets.count {
            values[i].current = targets[i]
            values[i].target = targets[i]
            apply(i, targets[i])
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard timer != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(max(now - lastTick, 0.001), 0.05))
        lastTick = now

        var allSettled = true
        for i in values.indices where !values[i].isSettled {
            let v = values[i].advance(dt: dt)
            apply(i, v)
            if !values[i].isSettled { allSettled = false }
        }
        if allSettled {
            stopTimer()
            onSettled?()
        }
    }
}
