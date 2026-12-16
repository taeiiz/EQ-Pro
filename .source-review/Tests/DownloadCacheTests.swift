import XCTest
@testable import EQApp

/// URLProtocol จำลองเซิร์ฟเวอร์ (ไม่ใช้เครือข่ายจริง)
final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (HTTPURLResponse, Data))?
    static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.requestCount += 1
        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Double?] = []
    func add(_ v: Double?) { lock.lock(); storage.append(v); lock.unlock() }
    var values: [Double?] { lock.lock(); defer { lock.unlock() }; return storage }
}

enum TestAudio {
    /// ไฟล์ WAV (PCM 16-bit mono 8 kHz) ที่ AVAudioFile เปิดได้จริง
    static func wav(seconds: Double = 0.1, sampleRate: Int = 8_000) -> Data {
        let samples = Int(Double(sampleRate) * seconds)
        let dataSize = samples * 2
        var d = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        for i in 0..<samples { u16(Int(UInt16(bitPattern: Int16(8_000 * sin(Double(i) * 0.2))))) }
        return d
    }
}

final class DownloadCacheTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")
    private let remote = URL(string: "https://example.com/music/song.wav")!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)")
        MockURLProtocol.handler = nil
        MockURLProtocol.requestCount = 0
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func makeCache(maxBytes: Int64 = 1_000_000, maxFileBytes: Int64 = 10_000_000,
                           progress: (@Sendable (Double?) -> Void)? = nil) -> DownloadCache {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return DownloadCache(directory: directory, maxBytes: maxBytes, maxFileBytes: maxFileBytes,
                             configuration: config, onProgress: progress)
    }

    private func respond(status: Int = 200, mime: String = "audio/wav", body: Data) {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status,
                                           httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": mime, "Content-Length": String(body.count)])
            return (response ?? HTTPURLResponse(), body)
        }
    }

    // MARK: ฟังก์ชันล้วน

    func testURLValidation() throws {
        XCTAssertEqual(try DownloadCache.validatedURL("  https://a.com/x.mp3 ").host, "a.com")
        XCTAssertThrowsError(try DownloadCache.validatedURL("http://a.com/x.mp3")) {
            guard case DownloadError.insecureURL = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertThrowsError(try DownloadCache.validatedURL("https://a.com/live.m3u8")) {
            guard case DownloadError.unsupportedStream = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertThrowsError(try DownloadCache.validatedURL("ftp://a.com/x.mp3"))
        XCTAssertThrowsError(try DownloadCache.validatedURL("not a url"))
        XCTAssertThrowsError(try DownloadCache.validatedURL(""))
    }

    func testKeyIsStableAndDistinct() throws {
        let a = try XCTUnwrap(URL(string: "https://x.com/a.mp3")), b = try XCTUnwrap(URL(string: "https://x.com/b.mp3"))
        XCTAssertEqual(DownloadCache.key(for: a), DownloadCache.key(for: a))
        XCTAssertNotEqual(DownloadCache.key(for: a), DownloadCache.key(for: b))
        XCTAssertEqual(DownloadCache.key(for: a).count, 32)
    }

    func testFileExtensionDetection() throws {
        let noExt = try XCTUnwrap(URL(string: "https://x.com/stream?id=5"))
        XCTAssertEqual(DownloadCache.fileExtension(for: try XCTUnwrap(URL(string: "https://x.com/a.FLAC")), mimeType: nil), "flac")
        XCTAssertEqual(DownloadCache.fileExtension(for: noExt, mimeType: "audio/mpeg"), "mp3")
        XCTAssertEqual(DownloadCache.fileExtension(for: noExt, mimeType: "audio/x-m4a"), "m4a")
        XCTAssertEqual(DownloadCache.fileExtension(for: noExt, mimeType: "audio/x-wav"), "wav")
        XCTAssertEqual(DownloadCache.fileExtension(for: noExt, mimeType: nil), "mp3")
    }

    // MARK: ดาวน์โหลด

    func testDownloadValidatesAndServesFromCacheSecondTime() async throws {
        respond(body: TestAudio.wav())
        let cache = makeCache()
        let first = try await cache.localURL(for: remote)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertEqual(first.pathExtension, "wav")
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        let second = try await cache.localURL(for: remote)
        XCTAssertEqual(first, second)
        XCTAssertEqual(MockURLProtocol.requestCount, 1, "ครั้งที่สองต้องใช้ไฟล์ในแคช ไม่โหลดซ้ำ")
        XCTAssertNotNil(cache.cachedURL(for: remote))
    }

    func testProgressIsReported() async throws {
        respond(body: TestAudio.wav(seconds: 0.5))
        let box = ProgressBox()
        let cache = makeCache(progress: { box.add($0) })
        _ = try await cache.localURL(for: remote)
        XCTAssertFalse(box.values.isEmpty)
        for case let v?? in box.values { XCTAssertTrue((0...1).contains(v)) }
    }

    func testHTTPErrorIsReported() async {
        respond(status: 404, body: Data("nope".utf8))
        do {
            _ = try await makeCache().localURL(for: remote)
            XCTFail("ควรผิดพลาด")
        } catch DownloadError.httpStatus(let code) {
            XCTAssertEqual(code, 404)
        } catch {
            XCTFail("\(error)")
        }
    }

    func testHTMLPageIsRejected() async {
        respond(mime: "text/html", body: Data("<html></html>".utf8))
        do {
            _ = try await makeCache().localURL(for: remote)
            XCTFail("ควรผิดพลาด")
        } catch DownloadError.notAudio {
            // ผ่าน
        } catch {
            XCTFail("\(error)")
        }
    }

    func testUnplayableDataIsRemoved() async throws {
        respond(mime: "audio/mpeg", body: Data(repeating: 1, count: 200))
        let cache = makeCache()
        do {
            _ = try await cache.localURL(for: remote)
            XCTFail("ควรผิดพลาด")
        } catch DownloadError.notPlayable {
            XCTAssertNil(cache.cachedURL(for: remote))
            let left = (try? FileManager.default.contentsOfDirectory(atPath: cache.persistentDirectory.path)) ?? []
            XCTAssertTrue(left.isEmpty, "ต้องไม่เหลือไฟล์เสีย/ไฟล์ partial: \(left)")
        } catch {
            XCTFail("\(error)")
        }
    }

    func testOversizedFileIsRejected() async {
        respond(body: TestAudio.wav(seconds: 1))
        do {
            _ = try await makeCache(maxFileBytes: 500).localURL(for: remote)
            XCTFail("ควรผิดพลาด")
        } catch DownloadError.tooLarge {
            // ผ่าน
        } catch {
            XCTFail("\(error)")
        }
    }

    // MARK: ไฟล์ชั่วคราว / LRU

    func testEphemeralFilesArePurgedOnNextLaunchButPersistentRemain() async throws {
        respond(body: TestAudio.wav())
        let cache = makeCache()
        let ephemeral = try await cache.localURL(for: remote, ephemeral: true)
        let persistentRemote = try XCTUnwrap(URL(string: "https://example.com/keep.wav"))
        let persistent = try await cache.localURL(for: persistentRemote)
        XCTAssertTrue(ephemeral.path.contains("/ephemeral/"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ephemeral.path))

        let relaunched = makeCache()                                     // จำลองเปิดแอพใหม่
        XCTAssertFalse(FileManager.default.fileExists(atPath: ephemeral.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: persistent.path))
        _ = relaunched
    }

    func testPurgeEphemeralKeepsCurrentFile() async throws {
        respond(body: TestAudio.wav())
        let cache = makeCache()
        let a = try await cache.localURL(for: remote, ephemeral: true)
        let b = try await cache.localURL(for: try XCTUnwrap(URL(string: "https://example.com/b.wav")), ephemeral: true)
        await cache.purgeEphemeral(except: b)
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
    }

    func testTrimRemovesLeastRecentlyUsedFirstAndHonorsProtection() async throws {
        let cache = makeCache(maxBytes: 250)
        let dir = cache.persistentDirectory
        let fm = FileManager.default
        var urls: [URL] = []
        for i in 0..<3 {
            let u = dir.appendingPathComponent("file\(i).mp3")
            try Data(repeating: UInt8(i), count: 100).write(to: u)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1_000 * (i + 1)))], ofItemAtPath: u.path)
            urls.append(u)
        }
        await cache.trim()
        XCTAssertFalse(fm.fileExists(atPath: urls[0].path), "เก่าสุดต้องถูกลบ")
        XCTAssertTrue(fm.fileExists(atPath: urls[1].path))
        XCTAssertTrue(fm.fileExists(atPath: urls[2].path))
        let total = await cache.totalBytes()
        XCTAssertLessThanOrEqual(total, 250)

        // ถ้าไฟล์ถูกป้องกัน (กำลังเล่น) ต้องไม่ถูกลบ แม้เก่าสุด
        let tight = makeCache(maxBytes: 100)
        await tight.trim(protecting: [urls[1]])
        XCTAssertTrue(fm.fileExists(atPath: urls[1].path))
        XCTAssertFalse(fm.fileExists(atPath: urls[2].path))
    }

    func testClearAll() async throws {
        respond(body: TestAudio.wav())
        let cache = makeCache()
        _ = try await cache.localURL(for: remote)
        await cache.clearAll()
        let total = await cache.totalBytes()
        XCTAssertEqual(total, 0)
    }
}
