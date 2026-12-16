import AVFoundation
import Foundation

/// ผลวิเคราะห์ความดังของไฟล์เสียง 1 ไฟล์
struct LoudnessResult: Codable, Equatable {
    var integratedLUFS: Double       // Integrated loudness (BS.1770, gated) · −200 = เงียบ/วัดไม่ได้
    var samplePeakDB: Float          // sample peak (dBFS)
    var analyzedSeconds: Double
    var version = 1

    var isSilent: Bool { integratedLUFS <= -150 }
}

/// คำนวณ gain สำหรับ Loudness normalize / ReplayGain-style
enum NormalizationMath {
    static let ceilingDB: Double = -1
    static let maxBoostDB: Double = 12
    static let maxCutDB: Double = -20

    /// gain (dB) ที่ควรใช้เพื่อให้เพลงดังเท่า `targetLUFS`
    /// - จำกัดการเพิ่มไม่เกิน +12 dB และลดไม่เกิน −20 dB
    /// - ถ้า `preventClipping` จะไม่ boost เกินกว่าที่ peak จะไม่เกิน −1 dBFS (Limiter ท้ายสายเป็นด่านสุดท้าย)
    static func gainDB(for result: LoudnessResult, targetLUFS: Double, preventClipping: Bool) -> Double {
        guard !result.isSilent, result.integratedLUFS.isFinite else { return 0 }
        var gain = min(max(targetLUFS - result.integratedLUFS, maxCutDB), maxBoostDB)
        if preventClipping, gain > 0 {
            gain = min(gain, max(ceilingDB - Double(result.samplePeakDB), 0))
        }
        return gain
    }
}

/// วิเคราะห์ความดังทั้งไฟล์ (offline) — เรียกจาก background เท่านั้น
enum LoudnessAnalyzer {
    /// อ่านไฟล์เป็นก้อน ๆ แล้ววัด Integrated LUFS + sample peak (สูงสุด `maxSeconds` วินาทีแรก)
    static func analyze(url: URL, maxSeconds: Double = .infinity, isCancelled: () -> Bool = { false }) throws -> LoudnessResult {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let channels = Int(format.channelCount)
        let chunk: AVAudioFrameCount = 16_384
        guard sampleRate > 0, channels > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw AudioEngineError.cannotOpenFile("format")
        }

        var meter = LoudnessMeter(sampleRate: sampleRate)
        var peak: Float = 0
        var framesRead: Int64 = 0
        let limit = maxSeconds.isFinite ? Int64(maxSeconds * sampleRate) : Int64.max

        while file.framePosition < file.length, framesRead < limit {
            if isCancelled() { throw CancellationError() }
            buffer.frameLength = 0
            try file.read(into: buffer, frameCount: chunk)
            let n = Int(buffer.frameLength)
            guard n > 0, let data = buffer.floatChannelData else { break }

            let left = UnsafePointer(data[0])
            let right: UnsafePointer<Float>? = channels > 1 ? UnsafePointer(data[1]) : nil
            meter.process(left: left, right: right, frames: n)
            for c in 0..<min(channels, 2) {
                let p = data[c]
                for i in 0..<n { peak = max(peak, abs(p[i])) }
            }
            framesRead += Int64(n)
        }
        return LoudnessResult(integratedLUFS: meter.integrated,
                              samplePeakDB: LevelMath.db(peak),
                              analyzedSeconds: Double(framesRead) / sampleRate)
    }
}

/// เก็บผลวิเคราะห์ความดังต่อเพลง (JSON ใน Application Support)
@MainActor
final class LoudnessStore {
    private var results: [String: LoudnessResult] = [:]
    private let fileURL: URL
    private var saveTask: Task<Void, Never>?

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("loudness.json")
        }
        try? FileManager.default.createDirectory(at: self.fileURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode([String: LoudnessResult].self, from: data) {
            results = decoded
        }
    }

    func result(for key: String) -> LoudnessResult? { results[key] }

    func set(_ result: LoudnessResult, for key: String) {
        results[key] = result
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            try? FileManager.default.createDirectory(at: self.fileURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(self.results) { try? data.write(to: self.fileURL, options: .atomic) }
        }
    }

    func removeAll() {
        results.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// เสียงค่อย ๆ เบาลงก่อน Sleep timer หยุดเล่น (cosine fade)
enum SleepFade {
    /// gain 0…1 เมื่อเหลือเวลา `remaining` วินาที และ fade ช่วงท้าย `duration` วินาที
    static func gain(remaining: TimeInterval, duration: TimeInterval) -> Float {
        guard duration > 0 else { return remaining > 0 ? 1 : 0 }
        if remaining >= duration { return 1 }
        if remaining <= 0 { return 0 }
        let t = remaining / duration
        return Float(0.5 - 0.5 * cos(Double.pi * t))
    }
}
