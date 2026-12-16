import Foundation

// แหล่งเพลงออนไลน์เพิ่มเติม: Audius · ccMixter (ไม่ต้องใช้คีย์) · Freesound (ใช้ token ของผู้ใช้เอง)
// ทุกแหล่งดาวน์โหลดไฟล์ลงแคชก่อน แล้วเล่นผ่าน AVAudioEngine เพื่อให้ผ่าน EQ/DSP ครบทุกโหนด
// ไม่มีการดึงสตรีมจากเว็บที่ไม่มี API สาธารณะ (เช่น YouTube/SoundCloud/Bandcamp)

/// เก็บคีย์/โทเคนที่ผู้ใช้สมัครเอง (ไม่ฝังคีย์ใด ๆ ในแอป)
final class ServiceCredentials: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String
    private let defaults: UserDefaults
    private let key: String

    init(storageKey: String, defaults: UserDefaults = .standard) {
        self.key = storageKey
        self.defaults = defaults
        stored = defaults.string(forKey: storageKey) ?? ""
    }

    var value: String {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            lock.lock(); stored = trimmed; lock.unlock()
            defaults.set(trimmed, forKey: key)
        }
    }
}

// MARK: - Audius

/// Audius public API: /v1/tracks/search · /v1/tracks/{id}/stream (redirect ไปยังไฟล์เสียง)
/// ตามเงื่อนไขของ Audius เป็นการสตรีม จึงเก็บไฟล์ชั่วคราวระหว่างเล่นเท่านั้น และแสดงลิงก์ไปหน้าเพลงต้นทาง
final class AudiusSource: AudioSource {
    static let sourceID = "audius"
    let id = AudiusSource.sourceID
    let displayName = "Audius"

    static let host = "https://api.audius.co"
    static let appName = "EQApp"

    private let fetcher: HTTPFetching
    private let cache: DownloadCache

    init(fetcher: HTTPFetching, cache: DownloadCache) {
        self.fetcher = fetcher
        self.cache = cache
    }

    static func searchURL(query: String, limit: Int = 30) -> URL? {
        var c = URLComponents(string: host + "/v1/tracks/search")
        c?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "app_name", value: appName)
        ]
        return c?.url
    }

    static func streamURL(trackID: String) -> URL? {
        guard let id = trackID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        var c = URLComponents(string: host + "/v1/tracks/\(id)/stream")
        c?.queryItems = [URLQueryItem(name: "app_name", value: appName)]
        return c?.url
    }

    private struct Response: Decodable {
        struct User: Decodable { let name: String? }
        struct Item: Decodable {
            let id: String
            let title: String?
            let duration: Double?
            let user: User?
            let permalink: String?
            let is_streamable: Bool?
        }
        let data: [Item]?
    }

    static func parse(_ data: Data) throws -> [Track] {
        let decoded: Response
        do { decoded = try JSONDecoder().decode(Response.self, from: data) } catch { throw CatalogError.badResponse }
        return (decoded.data ?? []).compactMap { item in
            guard item.is_streamable != false, let url = streamURL(trackID: item.id) else { return nil }
            let page = item.permalink.flatMap { URL(string: "https://audius.co" + $0) }
            return Track(title: item.title ?? "Audius",
                         artist: item.user?.name ?? "",
                         duration: item.duration ?? 0,
                         sourceID: sourceID,
                         remoteURL: url,
                         externalID: item.id,
                         license: nil,
                         pageURL: page,
                         allowsOffline: false)
        }
    }

    func search(query: String) async throws -> [Track] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let url = Self.searchURL(query: q) else { return [] }
        return try Self.parse(await fetcher.data(from: url))
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        guard let remote = track.remoteURL else { throw CatalogError.noPlayableFile }
        return try await cache.localURL(for: remote, ephemeral: true)
    }
}

// MARK: - ccMixter

/// ccMixter query API (เพลง Creative Commons จากชุมชนรีมิกซ์) — ไม่ต้องใช้คีย์
final class CCMixterSource: AudioSource {
    static let sourceID = "ccmixter"
    let id = CCMixterSource.sourceID
    let displayName = "ccMixter"

    private let fetcher: HTTPFetching
    private let cache: DownloadCache

    init(fetcher: HTTPFetching, cache: DownloadCache) {
        self.fetcher = fetcher
        self.cache = cache
    }

    static func searchURL(query: String, limit: Int = 30) -> URL? {
        var c = URLComponents(string: "https://ccmixter.org/api/query")
        c?.queryItems = [
            URLQueryItem(name: "f", value: "json"),
            URLQueryItem(name: "search_type", value: "all"),
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "sort", value: "rank"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        return c?.url
    }

    private struct Item: Decodable {
        struct File: Decodable {
            struct Info: Decodable { let ps: FlexibleString? }
            let download_url: String?
            let file_format_info: Info?
        }
        let upload_id: FlexibleString?
        let upload_name: String?
        let user_name: String?
        let license_url: String?
        let file_page_url: String?
        let files: [File]?
    }

    static func parse(_ data: Data) throws -> [Track] {
        let items: [Item]
        do { items = try JSONDecoder().decode([Item].self, from: data) } catch { throw CatalogError.badResponse }
        return items.compactMap { item in
            guard let file = item.files?.first(where: {
                    ($0.download_url ?? "").lowercased().hasSuffix(".mp3") }) ?? item.files?.first,
                  let urlString = file.download_url,
                  let url = URL(string: urlString), url.scheme == "https" else { return nil }
            return Track(title: item.upload_name ?? "ccMixter",
                         artist: item.user_name ?? "",
                         duration: InternetArchiveSource.parseLength(file.file_format_info?.ps?.value),
                         sourceID: sourceID,
                         remoteURL: url,
                         externalID: item.upload_id?.value,
                         license: LicenseFormatter.shortName(from: item.license_url),
                         pageURL: item.file_page_url.flatMap(URL.init(string:)),
                         allowsOffline: true)
        }
    }

    func search(query: String) async throws -> [Track] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let url = Self.searchURL(query: q) else { return [] }
        return try Self.parse(await fetcher.data(from: url))
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        guard let remote = track.remoteURL else { throw CatalogError.noPlayableFile }
        return try await cache.localURL(for: remote)
    }
}

// MARK: - Freesound

/// Freesound API v2 (ต้องมี API token ฟรีของผู้ใช้เอง) — เล่นไฟล์ preview คุณภาพสูง (mp3)
/// แต่ละเสียงมีสัญญาอนุญาตของตัวเอง (CC0 / CC BY / CC BY-NC ฯลฯ) แสดงไว้ในรายการ
final class FreesoundSource: AudioSource {
    static let sourceID = "freesound"
    let id = FreesoundSource.sourceID
    let displayName = "Freesound"

    private let fetcher: HTTPFetching
    private let cache: DownloadCache
    private let credentials: ServiceCredentials

    init(fetcher: HTTPFetching, cache: DownloadCache, credentials: ServiceCredentials) {
        self.fetcher = fetcher
        self.cache = cache
        self.credentials = credentials
    }

    static func searchURL(query: String, token: String, pageSize: Int = 30) -> URL? {
        var c = URLComponents(string: "https://freesound.org/apiv2/search/text/")
        c?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "fields", value: "id,name,username,duration,license,previews,url"),
            URLQueryItem(name: "page_size", value: String(pageSize)),
            URLQueryItem(name: "token", value: token)
        ]
        return c?.url
    }

    private struct Response: Decodable {
        struct Previews: Decodable {
            let hqMP3: String?
            let lqMP3: String?
            enum CodingKeys: String, CodingKey { case hqMP3 = "preview-hq-mp3", lqMP3 = "preview-lq-mp3" }
        }
        struct Item: Decodable {
            let id: Int
            let name: String?
            let username: String?
            let duration: Double?
            let license: String?
            let previews: Previews?
            let url: String?
        }
        let results: [Item]?
        let detail: String?
    }

    static func parse(_ data: Data) throws -> [Track] {
        let decoded: Response
        do { decoded = try JSONDecoder().decode(Response.self, from: data) } catch { throw CatalogError.badResponse }
        if let detail = decoded.detail, decoded.results == nil { throw CatalogError.api(detail) }
        return (decoded.results ?? []).compactMap { item in
            guard let s = item.previews?.hqMP3 ?? item.previews?.lqMP3,
                  let url = URL(string: s), url.scheme == "https" else { return nil }
            return Track(title: item.name ?? "Freesound",
                         artist: item.username ?? "",
                         duration: item.duration ?? 0,
                         sourceID: sourceID,
                         remoteURL: url,
                         externalID: String(item.id),
                         license: LicenseFormatter.shortName(from: item.license),
                         pageURL: item.url.flatMap(URL.init(string:)),
                         allowsOffline: true)
        }
    }

    func search(query: String) async throws -> [Track] {
        let token = credentials.value
        guard !token.isEmpty else { throw CatalogError.missingCredentials }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let url = Self.searchURL(query: q, token: token) else { return [] }
        return try Self.parse(await fetcher.data(from: url))
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        guard let remote = track.remoteURL else { throw CatalogError.noPlayableFile }
        return try await cache.localURL(for: remote)
    }
}
