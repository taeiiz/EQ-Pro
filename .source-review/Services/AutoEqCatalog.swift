import Foundation
import Combine

/// ค้นหาและดาวน์โหลดค่า EQ จาก AutoEq (https://github.com/jaakkopasanen/AutoEq, MIT) ตอนใช้งาน
/// ดึงเฉพาะไฟล์ข้อความขนาดเล็กผ่าน raw.githubusercontent.com ไม่ฝังข้อมูลของโครงการไว้ในแอป
@MainActor
final class AutoEqCatalog: ObservableObject {

    enum Phase: Equatable { case idle, loading, ready, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var entries: [AutoEqEntry] = []
    @Published var query = ""
    /// nil = ทุกประเภท (over-ear / in-ear / earbud)
    @Published var formFilter: String?
    @Published var sourceFilter: String?

    private let fetcher: HTTPFetching
    private let cacheURL: URL
    private static let maxCacheAge: TimeInterval = 7 * 24 * 3600

    init(fetcher: HTTPFetching = URLSessionFetcher(), cacheDirectory: URL? = nil) {
        self.fetcher = fetcher
        let dir = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.cacheURL = dir.appendingPathComponent("autoeq-index.json")
    }

    var forms: [String] { Array(Set(entries.map(\.form))).sorted() }
    var sources: [String] { Array(Set(entries.map(\.source))).sorted() }

    var results: [AutoEqEntry] {
        let tokens = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let filtered = entries.filter { e in
            if let f = formFilter, e.form != f { return false }
            if let s = sourceFilter, e.source != s { return false }
            let hay = e.name.lowercased()
            return tokens.allSatisfy { hay.contains($0) }
        }
        // จำกัดผลลัพธ์เพื่อไม่ให้ List ใหญ่เกินไป แต่ให้ค้นหาได้กว้างขึ้น
        return Array(filtered.prefix(500))
    }

    func load(forceRefresh: Bool = false) async {
        if phase == .loading { return }
        if !forceRefresh, entries.isEmpty, let cached = readCache() {
            entries = cached
            phase = .ready
            return
        }
        phase = .loading
        do {
            let data = try await fetcher.data(from: AutoEqParser.indexURL)
            guard let text = String(data: data, encoding: .utf8) else { throw CatalogError.badResponse }
            let parsed = AutoEqParser.parseIndex(text)
            guard !parsed.isEmpty else { throw CatalogError.badResponse }
            entries = parsed
            writeCache(parsed)
            phase = .ready
        } catch {
            if let cached = readCache(ignoreAge: true), !cached.isEmpty {
                entries = cached
                phase = .ready          // ออฟไลน์: ใช้ดัชนีเก่าที่เคยโหลด
            } else {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func fetchParametric(_ entry: AutoEqEntry) async throws -> AutoEqParametric {
        let text = try await fetchText(entry, suffix: "ParametricEQ.txt")
        guard let parsed = AutoEqParser.parseParametric(text) else { throw CatalogError.badResponse }
        return parsed
    }

    func fetchGraphicText(_ entry: AutoEqEntry) async throws -> String {
        try await fetchText(entry, suffix: "GraphicEQ.txt")
    }

    private func fetchText(_ entry: AutoEqEntry, suffix: String) async throws -> String {
        guard let url = AutoEqParser.fileURL(for: entry, suffix: suffix) else { throw CatalogError.badResponse }
        let data = try await fetcher.data(from: url)
        guard let text = String(data: data, encoding: .utf8) else { throw CatalogError.badResponse }
        return text
    }

    // MARK: - Cache

    private func readCache(ignoreAge: Bool = false) -> [AutoEqEntry]? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: cacheURL.path),
              let modified = attrs[.modificationDate] as? Date,
              ignoreAge || Date().timeIntervalSince(modified) < Self.maxCacheAge,
              let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode([AutoEqEntry].self, from: data)
    }

    private func writeCache(_ list: [AutoEqEntry]) {
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: cacheURL, options: .atomic) }
    }
}
