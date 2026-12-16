import Foundation

// MARK: - HTTP

protocol HTTPFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

struct URLSessionFetcher: HTTPFetching {
    var session: URLSession = .shared

    func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("EQApp/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CatalogError.httpStatus(http.statusCode)
        }
        return data
    }
}

enum CatalogError: LocalizedError {
    case missingCredentials
    case badResponse
    case httpStatus(Int)
    case api(String)
    case noPlayableFile

    var errorDescription: String? {
        switch self {
        case .missingCredentials: return "ต้องใส่ client_id ของ Jamendo ก่อน (ขอฟรีที่ developer.jamendo.com)"
        case .badResponse: return "อ่านข้อมูลจากเซิร์ฟเวอร์ไม่ได้"
        case .httpStatus(let code): return "เซิร์ฟเวอร์ตอบกลับผิดพลาด (HTTP \(code))"
        case .api(let message): return "บริการตอบกลับ: \(message)"
        case .noPlayableFile: return "ไม่พบไฟล์เสียงที่เล่นได้ในรายการนี้"
        }
    }
}

/// แหล่งที่เปิดดูเพลงข้างในอัลบั้ม/รายการได้
protocol ExpandableSource: AudioSource {
    func children(of collection: Track) async throws -> [Track]
}

// MARK: - ตัวช่วยถอดรหัส JSON ที่ค่าอาจเป็นสตริง/ตัวเลข/อาร์เรย์

struct FlexibleString: Decodable {
    let value: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let a = try? c.decode([String].self) { value = a.first }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(d) }
        else { value = nil }
    }
}

struct FlexibleStrings: Decodable {
    let values: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let a = try? c.decode([String].self) { values = a }
        else if let s = try? c.decode(String.self) { values = [s] }
        else { values = [] }
    }
}

struct FlexibleBool: Decodable {
    let value: Bool?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { value = b }
        else if let i = try? c.decode(Int.self) { value = i != 0 }
        else if let s = try? c.decode(String.self) { value = ["1", "true"].contains(s.lowercased()) }
        else { value = nil }
    }
}

/// แปลง URL สัญญาอนุญาตเป็นชื่อสั้น เช่น ".../licenses/by-sa/4.0/" → "CC BY-SA 4.0"
enum LicenseFormatter {
    static func shortName(from urlString: String?) -> String? {
        guard let s = urlString?.lowercased(), !s.isEmpty else { return nil }
        if s.contains("publicdomain/zero") { return "CC0" }
        if s.contains("publicdomain") { return "Public Domain" }
        if let range = s.range(of: "/licenses/") {
            let parts = s[range.upperBound...].split(separator: "/")
            if let kind = parts.first {
                let version = parts.count > 1 ? " \(parts[1])" : ""
                return "CC \(kind.uppercased())\(version)"
            }
        }
        return "ดูใบอนุญาต"
    }
}

// MARK: - Internet Archive (ไม่ต้องใช้ key)

/// ค้นหา: advancedsearch.php · รายการไฟล์: /metadata/{id} · ไฟล์: /download/{id}/{name}
/// ผลค้นหาเป็นรายการ (อัลบั้ม) — เปิดดูไฟล์เสียงข้างในผ่าน `children(of:)`
final class InternetArchiveSource: ExpandableSource {
    static let sourceID = "internetarchive"
    let id = InternetArchiveSource.sourceID
    let displayName = "Internet Archive"

    private let fetcher: HTTPFetching
    private let cache: DownloadCache
    /// แสดงเฉพาะรายการที่ระบุสัญญาอนุญาตแบบเปิด (CC/Public Domain) หรืออยู่ใน LibriVox
    var openLicenseOnly = true

    init(fetcher: HTTPFetching, cache: DownloadCache) {
        self.fetcher = fetcher
        self.cache = cache
    }

    // ---- URL ----

    static func sanitize(_ query: String) -> String {
        let special = CharacterSet(charactersIn: "+-&|!(){}[]^\"~*?:\\/")
        return query.unicodeScalars.map { special.contains($0) ? " " : String($0) }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    static func searchURL(query: String, rows: Int = 50, page: Int = 1) -> URL? {
        let clean = sanitize(query)
        guard !clean.isEmpty else { return nil }
        var c = URLComponents(string: "https://archive.org/advancedsearch.php")
        c?.queryItems = [
            URLQueryItem(name: "q", value: "(\(clean)) AND mediatype:audio"),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "licenseurl"),
            URLQueryItem(name: "fl[]", value: "collection"),
            URLQueryItem(name: "sort[]", value: "downloads desc"),
            URLQueryItem(name: "rows", value: String(rows)),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "output", value: "json")
        ]
        return c?.url
    }

    static func metadataURL(identifier: String) -> URL? {
        guard let encoded = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://archive.org/metadata/\(encoded)")
    }

    static func downloadURL(identifier: String, fileName: String) -> URL? {
        guard let id = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let name = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://archive.org/download/\(id)/\(name)")
    }

    // ---- แปลงผลลัพธ์ ----

    private struct SearchResponse: Decodable {
        struct Response: Decodable { let docs: [Doc] }
        struct Doc: Decodable {
            let identifier: String
            let title: FlexibleString?
            let creator: FlexibleString?
            let licenseurl: FlexibleString?
            let collection: FlexibleStrings?
        }
        let response: Response
    }

    static func parseSearch(_ data: Data, openLicenseOnly: Bool) throws -> [Track] {
        let decoded: SearchResponse
        do { decoded = try JSONDecoder().decode(SearchResponse.self, from: data) } catch { throw CatalogError.badResponse }
        return decoded.response.docs.compactMap { doc in
            let license = doc.licenseurl?.value
            let isLibriVox = doc.collection?.values.contains("librivoxaudio") ?? false
            if openLicenseOnly, (license ?? "").isEmpty, !isLibriVox { return nil }
            return Track(title: doc.title?.value ?? doc.identifier,
                         artist: doc.creator?.value ?? "",
                         sourceID: sourceID,
                         externalID: doc.identifier,
                         license: LicenseFormatter.shortName(from: license) ?? (isLibriVox ? "Public Domain" : nil),
                         pageURL: URL(string: "https://archive.org/details/\(doc.identifier)"),
                         isCollection: true)
        }
    }

    private struct MetadataResponse: Decodable {
        struct Meta: Decodable {
            let title: FlexibleString?
            let creator: FlexibleString?
            let licenseurl: FlexibleString?
        }
        struct File: Decodable {
            let name: String
            let format: FlexibleString?
            let original: FlexibleString?
            let title: FlexibleString?
            let track: FlexibleString?
            let length: FlexibleString?
        }
        let metadata: Meta?
        let files: [File]?
    }

    /// ลำดับความชอบของรูปแบบไฟล์ (น้อย = ดีกว่า) · nil = เล่นผ่าน engine ไม่ได้/ไม่ใช่เสียง
    static func formatRank(_ format: String) -> Int? {
        let f = format.lowercased()
        if f.contains("mp3") { return f.contains("vbr") ? 0 : 1 }
        if f.contains("mpeg-4 audio") || f == "aac" || f.contains("m4a") { return 2 }
        if f.contains("flac") { return 3 }
        return nil                               // Ogg/Opus/ภาพ/ข้อมูลอื่น
    }

    /// "245.12" หรือ "4:05" หรือ "1:02:03" → วินาที
    static func parseLength(_ text: String?) -> TimeInterval {
        guard let text, !text.isEmpty else { return 0 }
        if text.contains(":") {
            return text.split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
        }
        return Double(text) ?? 0
    }

    static func parseFiles(_ data: Data, identifier: String) throws -> [Track] {
        let decoded: MetadataResponse
        do { decoded = try JSONDecoder().decode(MetadataResponse.self, from: data) } catch { throw CatalogError.badResponse }
        let creator = decoded.metadata?.creator?.value ?? ""
        let license = LicenseFormatter.shortName(from: decoded.metadata?.licenseurl?.value)
        let page = URL(string: "https://archive.org/details/\(identifier)")

        func baseName(_ s: String) -> String { (s as NSString).deletingPathExtension }

        // เลือกไฟล์ที่ดีที่สุด 1 ไฟล์ต่อ 1 เพลง (ไฟล์ต้นฉบับ + ไฟล์ derivative ที่ได้จากต้นฉบับเดียวกัน)
        var best: [String: (file: MetadataResponse.File, rank: Int)] = [:]
        for file in decoded.files ?? [] {
            guard let format = file.format?.value, let rank = formatRank(format) else { continue }
            let key = baseName(file.original?.value ?? file.name)
            if let current = best[key], current.rank <= rank { continue }
            best[key] = (file, rank)
        }

        let ordered = best.values.map { $0.file }.sorted { a, b in
            let ta = Int(a.track?.value?.split(separator: "/").first ?? "") ?? Int.max
            let tb = Int(b.track?.value?.split(separator: "/").first ?? "") ?? Int.max
            return ta != tb ? ta < tb : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        return ordered.prefix(200).compactMap { file in
            guard let url = downloadURL(identifier: identifier, fileName: file.name) else { return nil }
            let fallback = ((file.name as NSString).lastPathComponent as NSString).deletingPathExtension
            return Track(title: file.title?.value ?? fallback,
                         artist: creator,
                         duration: parseLength(file.length?.value),
                         sourceID: sourceID,
                         remoteURL: url,
                         externalID: identifier,
                         license: license,
                         pageURL: page)
        }
    }

    // ---- AudioSource ----

    func search(query: String) async throws -> [Track] {
        guard let url = Self.searchURL(query: query) else { return [] }
        return try Self.parseSearch(await fetcher.data(from: url), openLicenseOnly: openLicenseOnly)
    }

    func children(of collection: Track) async throws -> [Track] {
        guard let identifier = collection.externalID, let url = Self.metadataURL(identifier: identifier) else {
            throw CatalogError.badResponse
        }
        let tracks = try Self.parseFiles(await fetcher.data(from: url), identifier: identifier)
        guard !tracks.isEmpty else { throw CatalogError.noPlayableFile }
        return tracks
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        var target = track
        if target.remoteURL == nil {                  // เลือกเพลงแรกของรายการ
            guard let first = try await children(of: track).first else { throw CatalogError.noPlayableFile }
            target = first
        }
        guard let remote = target.remoteURL else { throw CatalogError.noPlayableFile }
        return try await cache.localURL(for: remote)
    }
}

// MARK: - Jamendo (ต้องใช้ client_id ของผู้ใช้เอง)

/// เก็บ client_id ของ Jamendo (ผู้ใช้สมัครฟรีที่ developer.jamendo.com) ไม่ฝังคีย์ใด ๆ ในแอพ
final class JamendoCredentials: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String
    private let defaults: UserDefaults
    private static let key = "jamendo.clientID"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stored = defaults.string(forKey: Self.key) ?? ""
    }

    var clientID: String {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            lock.lock(); stored = trimmed; lock.unlock()
            defaults.set(trimmed, forKey: Self.key)
        }
    }
}

/// Jamendo API v3.0: /tracks (ค้นหา) — ใช้ลิงก์ `audio` (สตรีม mp3) ดาวน์โหลดลงแคชเพื่อเล่นผ่าน DSP
/// เนื้อหาที่ `audiodownload_allowed = false` จะเก็บเป็นไฟล์ชั่วคราวเท่านั้น (ลบเมื่อเปลี่ยนเพลง/เปิดแอพใหม่)
/// บริการฟรีสำหรับการใช้งานที่ไม่ใช่เชิงพาณิชย์ — ดูเงื่อนไขที่ developer.jamendo.com
final class JamendoSource: AudioSource {
    static let sourceID = "jamendo"
    let id = JamendoSource.sourceID
    let displayName = "Jamendo"

    private let fetcher: HTTPFetching
    private let cache: DownloadCache
    private let credentials: JamendoCredentials

    init(fetcher: HTTPFetching, cache: DownloadCache, credentials: JamendoCredentials) {
        self.fetcher = fetcher
        self.cache = cache
        self.credentials = credentials
    }

    static func searchURL(query: String, clientID: String, limit: Int = 30) -> URL? {
        var c = URLComponents(string: "https://api.jamendo.com/v3.0/tracks/")
        c?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "order", value: "popularity_total")
        ]
        return c?.url
    }

    private struct Response: Decodable {
        struct Headers: Decodable {
            let status: String?
            let code: Int?
            let error_message: String?
        }
        struct Item: Decodable {
            let id: FlexibleString?
            let name: FlexibleString?
            let duration: FlexibleString?
            let artist_name: FlexibleString?
            let audio: String?
            let audiodownload_allowed: FlexibleBool?
            let license_ccurl: String?
            let shareurl: String?
        }
        let headers: Headers?
        let results: [Item]?
    }

    static func parse(_ data: Data) throws -> [Track] {
        let decoded: Response
        do { decoded = try JSONDecoder().decode(Response.self, from: data) } catch { throw CatalogError.badResponse }
        if let h = decoded.headers, h.status == "failed" || (h.code ?? 0) != 0 {
            throw CatalogError.api(h.error_message ?? "ข้อผิดพลาด")
        }
        return (decoded.results ?? []).compactMap { item in
            guard let audio = item.audio, let url = URL(string: audio), url.scheme == "https" else { return nil }
            return Track(title: item.name?.value ?? "Jamendo",
                         artist: item.artist_name?.value ?? "",
                         duration: Double(item.duration?.value ?? "") ?? 0,
                         sourceID: sourceID,
                         remoteURL: url,
                         externalID: item.id?.value,
                         license: LicenseFormatter.shortName(from: item.license_ccurl),
                         pageURL: item.shareurl.flatMap(URL.init(string:)),
                         allowsOffline: item.audiodownload_allowed?.value ?? false)
        }
    }

    func search(query: String) async throws -> [Track] {
        let clientID = credentials.clientID
        guard !clientID.isEmpty else { throw CatalogError.missingCredentials }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = Self.searchURL(query: trimmed, clientID: clientID) else { return [] }
        return try Self.parse(await fetcher.data(from: url))
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        guard let remote = track.remoteURL else { throw CatalogError.noPlayableFile }
        return try await cache.localURL(for: remote, ephemeral: track.allowsOffline == false)
    }
}

/// รวมแหล่งออนไลน์ที่ UI ใช้
@MainActor
final class OnlineServices: ObservableObject {
    let internetArchive: InternetArchiveSource
    let jamendo: JamendoSource
    let direct: DirectURLSource
    let jamendoCredentials: JamendoCredentials
    let audius: AudiusSource
    let ccmixter: CCMixterSource
    let freesound: FreesoundSource
    let freesoundCredentials: ServiceCredentials

    init(cache: DownloadCache, fetcher: HTTPFetching = URLSessionFetcher(),
         credentials: JamendoCredentials = JamendoCredentials()) {
        jamendoCredentials = credentials
        internetArchive = InternetArchiveSource(fetcher: fetcher, cache: cache)
        jamendo = JamendoSource(fetcher: fetcher, cache: cache, credentials: credentials)
        direct = DirectURLSource(cache: cache)
        audius = AudiusSource(fetcher: fetcher, cache: cache)
        ccmixter = CCMixterSource(fetcher: fetcher, cache: cache)
        freesoundCredentials = ServiceCredentials(storageKey: "freesound.token")
        freesound = FreesoundSource(fetcher: fetcher, cache: cache, credentials: freesoundCredentials)
    }
}
