import AVFoundation
import CryptoKit
import Foundation

/// สถานะการเตรียมเพลง (ดาวน์โหลด) ที่ UI แสดงเป็นแถบด้านล่าง
@MainActor
final class DownloadMonitor: ObservableObject {
    @Published private(set) var title: String?
    @Published private(set) var fraction: Double?        // nil = ไม่ทราบขนาด
    private var token: UInt64 = 0

    /// เริ่มแสดง คืน token (ใช้ปิดเฉพาะของตัวเอง กันงานเก่าปิดแถบของงานใหม่)
    @discardableResult
    func begin(title: String) -> UInt64 {
        token &+= 1
        self.title = title
        fraction = nil
        return token
    }

    func update(_ value: Double?) { fraction = value }

    func end(_ token: UInt64) {
        guard token == self.token else { return }
        title = nil
        fraction = nil
    }
}

enum DownloadError: LocalizedError {
    case invalidURL
    case insecureURL
    case unsupportedStream
    case httpStatus(Int)
    case notAudio
    case tooLarge
    case notPlayable(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "ลิงก์ไม่ถูกต้อง"
        case .insecureURL: return "รองรับเฉพาะลิงก์ https:// (iOS บล็อก http ธรรมดา)"
        case .unsupportedStream: return "ลิงก์สตรีม (.m3u8/.m3u/.pls) เล่นผ่านเอนจินที่ใช้ EQ ไม่ได้ กรุณาใช้ลิงก์ไฟล์เสียงตรง (mp3/m4a/…)"
        case .httpStatus(let code): return "เซิร์ฟเวอร์ตอบกลับผิดพลาด (HTTP \(code))"
        case .notAudio: return "ลิงก์นี้ไม่ใช่ไฟล์เสียง (เป็นหน้าเว็บ/ข้อมูลอื่น)"
        case .tooLarge: return "ไฟล์ใหญ่เกินกำหนด"
        case .notPlayable(let reason): return "เล่นไฟล์นี้ไม่ได้ (รูปแบบไม่รองรับหรือไฟล์เสีย): \(reason)"
        }
    }
}

/// ดาวน์โหลดเสียงออนไลน์เป็นไฟล์ชั่วคราว/แคช เพื่อเล่นผ่าน `AVAudioPlayerNode` ให้ครบทุกโหนด DSP
/// - ไฟล์ถาวร (persistent): เก็บแบบ LRU ไม่เกิน `maxBytes`
/// - ไฟล์ชั่วคราว (ephemeral): สำหรับเนื้อหาที่ห้ามเก็บถาวร ลบทิ้งเมื่อเปิดแอพและเมื่อเปลี่ยนเพลง
actor DownloadCache {
    static let supportedExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff", "caf"]
    private static let streamExtensions: Set<String> = ["m3u8", "m3u", "pls"]

    nonisolated let persistentDirectory: URL
    nonisolated let ephemeralDirectory: URL
    private var maxBytes: Int64
    private let maxFileBytes: Int64
    private let configuration: URLSessionConfiguration
    private let validate: @Sendable (URL) throws -> Void
    private let onProgress: (@Sendable (Double?) -> Void)?

    init(directory: URL? = nil,
         maxBytes: Int64 = 1_000_000_000,
         maxFileBytes: Int64 = 400_000_000,
         configuration: URLSessionConfiguration = .default,
         validate: (@Sendable (URL) throws -> Void)? = nil,
         onProgress: (@Sendable (Double?) -> Void)? = nil) {
        let base = directory
            ?? (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory).appendingPathComponent("DownloadCache")
        persistentDirectory = base.appendingPathComponent("persistent")
        ephemeralDirectory = base.appendingPathComponent("ephemeral")
        self.maxBytes = maxBytes
        self.maxFileBytes = maxFileBytes
        self.configuration = configuration
        self.validate = validate ?? { url in _ = try AVAudioFile(forReading: url) }
        self.onProgress = onProgress

        let fm = FileManager.default
        try? fm.createDirectory(at: persistentDirectory, withIntermediateDirectories: true)
        try? fm.removeItem(at: ephemeralDirectory)                 // ไฟล์ชั่วคราวไม่ข้ามรอบการเปิดแอพ
        try? fm.createDirectory(at: ephemeralDirectory, withIntermediateDirectories: true)
    }

    // MARK: - ฟังก์ชันล้วน (เทสต์ได้)

    /// ตรวจลิงก์ที่ผู้ใช้ให้มา: ต้องเป็น https และไม่ใช่สตรีม playlist
    static func validatedURL(_ string: String) throws -> URL {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty else { throw DownloadError.invalidURL }
        guard scheme == "https" else {
            throw scheme == "http" ? DownloadError.insecureURL : DownloadError.invalidURL
        }
        if streamExtensions.contains(url.pathExtension.lowercased()) { throw DownloadError.unsupportedStream }
        return url
    }

    /// คีย์ไฟล์จาก URL (SHA-256 แบบสั้น)
    static func key(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// นามสกุลไฟล์ที่ใช้เก็บ: จากชื่อไฟล์ใน URL ก่อน แล้วจึงดู Content-Type
    static func fileExtension(for url: URL, mimeType: String?) -> String {
        let fromPath = url.pathExtension.lowercased()
        if supportedExtensions.contains(fromPath) { return fromPath }
        switch (mimeType ?? "").lowercased() {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": return "m4a"
        case "audio/aac", "audio/aacp": return "aac"
        case "audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave": return "wav"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/aiff", "audio/x-aiff": return "aiff"
        case "audio/x-caf": return "caf"
        default: return "mp3"
        }
    }

    // MARK: - ใช้งาน

    /// ไฟล์ในแคชของ URL นี้ (ถ้ามี)
    nonisolated func cachedURL(for url: URL, ephemeral: Bool = false) -> URL? {
        let dir = ephemeral ? ephemeralDirectory : persistentDirectory
        let key = Self.key(for: url)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.lastPathComponent.hasPrefix(key + ".") }
    }

    /// คืน URL ไฟล์ในเครื่อง (ดาวน์โหลดถ้ายังไม่มี) พร้อมตรวจว่าเปิดเล่นได้
    func localURL(for remote: URL, ephemeral: Bool = false) async throws -> URL {
        if let hit = cachedURL(for: remote, ephemeral: ephemeral) {
            touch(hit)
            return hit
        }
        // ถ้าเคยมีแบบถาวรอยู่แล้ว ใช้ได้เลย (ไม่ต้องโหลดซ้ำเป็นแบบชั่วคราว)
        if ephemeral, let hit = cachedURL(for: remote, ephemeral: false) {
            touch(hit)
            return hit
        }

        let dir = ephemeral ? ephemeralDirectory : persistentDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tempFile = dir.appendingPathComponent(".partial-\(UUID().uuidString)")

        var request = URLRequest(url: remote, timeoutInterval: 30)
        request.setValue("EQApp/1.0", forHTTPHeaderField: "User-Agent")
        let job = DownloadJob(destination: tempFile, maxBytes: maxFileBytes, progress: onProgress)
        let response = try await job.run(request: request, configuration: configuration)

        let ext = Self.fileExtension(for: remote, mimeType: response.mimeType)
        let finalURL = dir.appendingPathComponent("\(Self.key(for: remote)).\(ext)")
        let fm = FileManager.default
        try? fm.removeItem(at: finalURL)
        do {
            try fm.moveItem(at: tempFile, to: finalURL)
            try validate(finalURL)
        } catch {
            try? fm.removeItem(at: finalURL)
            try? fm.removeItem(at: tempFile)
            if error is DownloadError { throw error }
            throw DownloadError.notPlayable(error.localizedDescription)
        }
        if !ephemeral { trim(protecting: [finalURL]) }
        return finalURL
    }

    /// ลบไฟล์ชั่วคราวทั้งหมด ยกเว้นไฟล์ที่กำลังเล่น
    func purgeEphemeral(except keep: URL? = nil) {
        let files = (try? FileManager.default.contentsOfDirectory(at: ephemeralDirectory, includingPropertiesForKeys: nil)) ?? []
        for f in files where f != keep { try? FileManager.default.removeItem(at: f) }
    }

    func totalBytes() -> Int64 { Self.size(of: persistentDirectory) }

    /// เปลี่ยนเพดานขนาดแคชแล้วตัดไฟล์เก่าทันที
    func setMaxBytes(_ value: Int64) {
        maxBytes = max(value, 10_000_000)
        trim()
    }

    func clearAll() {
        for dir in [persistentDirectory, ephemeralDirectory] {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files { try? FileManager.default.removeItem(at: f) }
        }
    }

    /// ลบไฟล์ที่ไม่ได้ใช้นานสุดก่อน (LRU) จนขนาดรวมไม่เกิน maxBytes
    func trim(protecting protected: [URL] = []) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? fm.contentsOfDirectory(at: persistentDirectory, includingPropertiesForKeys: keys)) ?? []
        var entries = files.compactMap { url -> (url: URL, size: Int64, date: Date)? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), let size = v.fileSize else { return nil }
            return (url, Int64(size), v.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > maxBytes else { return }
        entries.sort { $0.date < $1.date }
        for e in entries where total > maxBytes {
            if protected.contains(e.url) { continue }
            try? fm.removeItem(at: e.url)
            total -= e.size
        }
    }

    private func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private static func size(of dir: URL) -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}

/// งานดาวน์โหลด 1 ไฟล์ (delegate-based เพื่อได้ progress) รองรับการยกเลิกผ่าน Task cancellation
private final class DownloadJob: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let maxBytes: Int64
    private let progress: (@Sendable (Double?) -> Void)?
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URLResponse, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var finished = false
    private var cancelled = false

    init(destination: URL, maxBytes: Int64, progress: (@Sendable (Double?) -> Void)?) {
        self.destination = destination
        self.maxBytes = maxBytes
        self.progress = progress
    }

    func run(request: URLRequest, configuration: URLSessionConfiguration) async throws -> URLResponse {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URLResponse, Error>) in
                lock.lock()
                if cancelled {
                    lock.unlock()
                    cont.resume(throwing: CancellationError())
                    return
                }
                continuation = cont
                let s = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                let t = s.downloadTask(with: request)
                session = s
                task = t
                lock.unlock()
                progress?(nil)
                t.resume()
            }
        } onCancel: {
            self.lock.lock()
            self.cancelled = true
            let t = self.task
            self.lock.unlock()
            t?.cancel()
        }
    }

    private func finish(_ result: Result<URLResponse, Error>) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let cont = continuation
        continuation = nil
        let s = session
        lock.unlock()
        s?.finishTasksAndInvalidate()
        switch result {
        case .success(let r): cont?.resume(returning: r)
        case .failure(let e): cont?.resume(throwing: e)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > maxBytes || totalBytesExpectedToWrite > maxBytes {
            downloadTask.cancel()
            finish(.failure(DownloadError.tooLarge))
            return
        }
        progress?(totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let response = downloadTask.response
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(.failure(DownloadError.httpStatus(http.statusCode)))
            return
        }
        if let mime = response?.mimeType?.lowercased(),
           mime.hasPrefix("text/") || mime == "application/json" || mime == "application/xml" {
            finish(.failure(DownloadError.notAudio))
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)   // ต้องย้ายก่อนฟังก์ชันนี้จบ
            if let response { finish(.success(response)) } else { finish(.failure(DownloadError.invalidURL)) }
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            finish(.failure(CancellationError()))
        } else {
            finish(.failure(error))
        }
    }
}
