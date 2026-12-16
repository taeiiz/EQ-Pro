import AVFoundation
import Combine
import Foundation
import os

/// โหมดวัด
enum MeasurementMode: String, CaseIterable, Identifiable {
    case room
    case headphoneProfile

    var id: String { rawValue }
    var title: String {
        switch self {
        case .room: return "วัดห้อง (ไมค์ iPhone)"
        case .headphoneProfile: return "โปรไฟล์หูฟัง (จาก AutoEq / ไฟล์)"
        }
    }
    var detail: String {
        switch self {
        case .room:
            return "ใช้ไมโครโฟนของ iPhone วัดการตอบสนองสัมพัทธ์ของห้อง+ลำโพง ผลเป็นแนวทาง ไม่เทียบเท่าไมค์วัดระดับโปร"
        case .headphoneProfile:
            return "เลือกโปรไฟล์จาก AutoEq หรือนำเข้าไฟล์วัด แทนการวัดหูฟังด้วยไมค์โทรศัพท์ (ไมค์ iPhone วัดหูฟังที่สวมใส่ไม่ได้)"
        }
    }
}

/// จุดความถี่ที่ได้จากการวัด (log-spaced)
struct FrequencyPoint: Identifiable, Codable, Hashable {
    var id: Double { frequency }
    var frequency: Double   // Hz
    var magnitudeDB: Double // dB relative
}

/// ผลวัดหนึ่งครั้ง
struct MeasurementResult: Identifiable, Codable {
    var id: UUID
    var date: Date
    var mode: MeasurementMode
    var name: String
    var points: [FrequencyPoint]
    /// ค่าชดเชยที่แนะนำ (inverted + smoothed) สำหรับใส่ Parametric
    var suggestedBands: [BandConfig]
    var notes: String

    init(id: UUID = UUID(), date: Date = Date(), mode: MeasurementMode,
         name: String, points: [FrequencyPoint], suggestedBands: [BandConfig], notes: String = "") {
        self.id = id
        self.date = date
        self.mode = mode
        self.name = name
        self.points = points
        self.suggestedBands = suggestedBands
        self.notes = notes
    }
}

/// เครื่องวัด: เล่นสัญญาณทดสอบผสมทับเพลง (ไม่หยุดเพลง) + บันทึกจากไมค์ + คำนวณ curve
@MainActor
final class MeasurementEngine: ObservableObject {

    enum Phase: Equatable {
        case idle
        case preparing
        case measuring(progress: Double)
        case processing
        case done(MeasurementResult)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published var mode: MeasurementMode = .room
    @Published var signalKind: TestSignalKind = .logSweep
    @Published var duration: TimeInterval = 8
    @Published var mixLevelDB: Float = -28   // ระดับสัญญาณทดสอบที่ผสม
    @Published var lastResult: MeasurementResult?

    private let engine: AVAudioEngine
    private var player: AVAudioPlayerNode?
    private var captureBuffers: [AVAudioPCMBuffer] = []
    private var installedTap = false
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "EQApp", category: "Measure")

    /// ต้องอ้างอิง engine หลักเพื่อไม่สร้าง engine แยก (และไม่หยุดเพลง)
    init(sharedEngine: AVAudioEngine) {
        self.engine = sharedEngine
    }

    /// เริ่มวัด: ผสมสัญญาณทดสอบเข้า mainMixer ระดับเบา + เปิด input tap
    func start() {
        guard phase == .idle || isFailed else { return }
        phase = .preparing

        Task { @MainActor in
            do {
                try await runMeasurement()
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    func cancel() {
        teardownProbe()
        phase = .idle
    }

    // MARK: - Core

    private func runMeasurement() async throws {
        let session = AVAudioSession.sharedInstance()
        // ขอ permission ไมค์ + สลับ category เป็น playAndRecord โดยไม่หยุด playback ถ้าเป็นไปได้
        let granted = await requestMicPermission()
        guard granted else { throw MeasureError.micDenied }

        let previousCategory = session.category
        let previousOptions = session.categoryOptions
        do {
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
            try session.setActive(true, options: [])
        } catch {
            throw MeasureError.session(error.localizedDescription)
        }

        defer {
            // คืน category เดิมหลังวัด (best-effort)
            try? session.setCategory(previousCategory, mode: .default, options: previousOptions)
            try? session.setActive(true)
        }

        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        let sr = format.sampleRate > 0 ? format.sampleRate : 48_000
        guard let probeBuffer = TestSignalGenerator.makeBuffer(
            kind: signalKind, sampleRate: sr, duration: duration, levelDB: mixLevelDB
        ) else {
            throw MeasureError.internalError("สร้างสัญญาณทดสอบไม่สำเร็จ")
        }

        // ติดตั้ง player ชั่วคราวผสมเข้า mainMixer
        let probe = AVAudioPlayerNode()
        engine.attach(probe)
        engine.connect(probe, to: engine.mainMixerNode, format: probeBuffer.format)
        self.player = probe

        // เปิด input tap
        captureBuffers.removeAll(keepingCapacity: true)
        let input = engine.inputNode
        let inFormat = input.inputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else {
            teardownProbe()
            throw MeasureError.noInput
        }

        let expectedFrames = Int(sr * duration) + Int(sr) // เผื่อหัว-ท้าย
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] buffer, _ in
            guard let self else { return }
            if let copy = Self.copyBuffer(buffer) {
                Task { @MainActor in
                    self.captureBuffers.append(copy)
                    let got = self.captureBuffers.reduce(0) { $0 + Int($1.frameLength) }
                    let p = min(1.0, Double(got) / Double(max(expectedFrames, 1)))
                    if case .measuring = self.phase {
                        self.phase = .measuring(progress: p)
                    }
                }
            }
        }
        installedTap = true

        if !engine.isRunning {
            try engine.start()
        }

        phase = .measuring(progress: 0)
        probe.scheduleBuffer(probeBuffer, completionHandler: nil)
        probe.play()

        // รอจนครบเวลา + buffer เล็กน้อย
        try await Task.sleep(nanoseconds: UInt64((duration + 0.4) * 1_000_000_000))

        probe.stop()
        // Remove the input tap/player but retain captured PCM until analysis finishes.
        teardownProbe(clearCapture: false)
        phase = .processing

        let result = try processCapture(sampleRate: inFormat.sampleRate)
        lastResult = result
        phase = .done(result)
    }

    private func teardownProbe(clearCapture: Bool = true) {
        if installedTap {
            engine.inputNode.removeTap(onBus: 0)
            installedTap = false
        }
        if let p = player {
            p.stop()
            engine.disconnectNodeOutput(p)
            engine.detach(p)
            player = nil
        }
        if clearCapture {
            captureBuffers.removeAll(keepingCapacity: true)
        }
    }

    // MARK: - Analysis (relative magnitude, log bins)

    private func processCapture(sampleRate: Double) throws -> MeasurementResult {
        defer { captureBuffers.removeAll(keepingCapacity: true) }
        var samples: [Float] = []
        samples.reserveCapacity(captureBuffers.reduce(0) { $0 + Int($1.frameLength) })
        for buf in captureBuffers {
            let n = Int(buf.frameLength)
            guard let data = buf.floatChannelData?[0] else { continue }
            samples.append(contentsOf: UnsafeBufferPointer(start: data, count: n))
        }
        guard samples.count > 4096 else { throw MeasureError.tooShort }

        let fftSize = 4096
        guard let analyzer = FFTAnalyzer(size: fftSize) else {
            throw MeasureError.internalError("FFT init failed")
        }

        // ค่าเฉลี่ยสเปกตรัมหลายเฟรม
        var accum = [Float](repeating: 0, count: fftSize / 2)
        var frames = 0
        let hop = fftSize / 2
        var offset = 0
        while offset + fftSize <= samples.count {
            samples.withUnsafeBufferPointer { buf in
                analyzer.push(buf.baseAddress! + offset, count: fftSize)
            }
            if analyzer.isPrimed {
                let spec = analyzer.computeSpectrum()
                for k in 0..<(fftSize / 2) {
                    // spectrum เป็น dBFS แล้ว — แปลงกลับเป็น linear เพื่อเฉลี่ย แล้วค่อยกลับเป็น dB
                    let lin = pow(10.0, Double(spec[k]) / 20.0)
                    accum[k] += Float(lin)
                }
                frames += 1
            }
            offset += hop
        }
        guard frames > 0 else { throw MeasureError.tooShort }
        for k in 0..<accum.count {
            let avg = accum[k] / Float(frames)
            accum[k] = avg > 1e-12 ? 20 * log10(avg) : -80
        }

        // Map เป็นจุด log 20 Hz–20 kHz
        let mapper = SpectrumMapper(fftSize: fftSize, sampleRate: sampleRate, points: 64)
        var points: [FrequencyPoint] = []
        let top = min(20_000.0, sampleRate / 2 * 0.98)
        for i in 0..<mapper.points {
            let f = 20.0 * pow(top / 20.0, Double(i) / Double(mapper.points - 1))
            let bin = min(accum.count - 1, max(1, Int(f / sampleRate * Double(fftSize))))
            points.append(FrequencyPoint(frequency: f, magnitudeDB: Double(accum[bin])))
        }

        let sorted = points.map(\.magnitudeDB).sorted()
        let median = sorted[sorted.count / 2]
        points = points.map {
            FrequencyPoint(frequency: $0.frequency, magnitudeDB: $0.magnitudeDB - median)
        }

        let suggested = Self.suggestBands(from: points)
        return MeasurementResult(
            mode: mode,
            name: mode == .room ? "Room \(Self.stamp())" : "Profile \(Self.stamp())",
            points: points,
            suggestedBands: suggested,
            notes: mode == .room
                ? "ผลสัมพัทธ์จากไมค์ iPhone — ใช้เป็นแนวทาง ปรับด้วยหูอีกครั้ง"
                : "สร้างจากโปรไฟล์/การวัดภายนอก"
        )
    }

    /// สร้างแบนด์ parametric ชดเชยจาก curve (กลับเครื่องหมาย)
    static func suggestBands(from points: [FrequencyPoint]) -> [BandConfig] {
        let targets: [(Float, FilterType)] = [
            (80, .lowShelf),
            (200, .peak),
            (500, .peak),
            (1_000, .peak),
            (2_500, .peak),
            (5_000, .peak),
            (10_000, .peak),
            (14_000, .highShelf)
        ]
        return targets.map { freq, type in
            let mag = interpolateDB(points, at: Double(freq))
            // กลับเครื่องหมาย จำกัด ±8 dB
            let gain = Float(max(-8, min(8, -mag)))
            return BandConfig(type: type, frequency: freq, gainDB: gain, q: type == .peak ? 1.2 : 0.7)
                .clamped()
        }
    }

    static func interpolateDB(_ points: [FrequencyPoint], at f: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if f <= first.frequency { return first.magnitudeDB }
        if f >= last.frequency { return last.magnitudeDB }
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            if f >= a.frequency && f <= b.frequency {
                let t = log(f / a.frequency) / log(b.frequency / a.frequency)
                return a.magnitudeDB + (b.magnitudeDB - a.magnitudeDB) * t
            }
        }
        return 0
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date())
    }

    private func requestMicPermission() async -> Bool {
        await withCheckedContinuation { cont in
            AVAudioSession.sharedInstance().requestRecordPermission { ok in
                cont.resume(returning: ok)
            }
        }
    }

    private static func copyBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        copy.frameLength = buffer.frameLength
        let channels = Int(buffer.format.channelCount)
        for c in 0..<channels {
            if let src = buffer.floatChannelData?[c], let dst = copy.floatChannelData?[c] {
                dst.update(from: src, count: Int(buffer.frameLength))
            }
        }
        return copy
    }
}

enum MeasureError: LocalizedError {
    case micDenied
    case noInput
    case tooShort
    case session(String)
    case internalError(String)

    var errorDescription: String? {
        switch self {
        case .micDenied: return "ไม่ได้รับอนุญาตใช้ไมโครโฟน"
        case .noInput: return "ไม่พบอินพุตไมโครโฟน"
        case .tooShort: return "บันทึกสั้นเกินไป ลองใหม่ในที่เงียบกว่านี้"
        case .session(let s): return "ตั้งค่า Audio Session ไม่สำเร็จ: \(s)"
        case .internalError(let s): return s
        }
    }
}
