import Foundation

/// แหล่งเสียง: ลิงก์ไฟล์เสียงตรง (mp3/m4a/… ที่ผู้ใช้มีสิทธิ์ใช้งาน)
/// ดาวน์โหลดลงแคชแล้วเล่นผ่าน `AVAudioPlayerNode` เพื่อให้ผ่าน EQ/Dynamics/Effects ครบ
/// ไม่รองรับสตรีม .m3u8 (HLS) เพราะ engine ที่ผ่าน DSP อ่านได้เฉพาะไฟล์
final class DirectURLSource: AudioSource {
    static let sourceID = "direct"
    let id = DirectURLSource.sourceID
    let displayName = "ลิงก์เสียงตรง"
    private let cache: DownloadCache

    init(cache: DownloadCache) { self.cache = cache }

    /// สร้าง Track จากข้อความลิงก์ (ตรวจ https และชนิดลิงก์)
    static func makeTrack(from string: String) throws -> Track {
        let url = try DownloadCache.validatedURL(string)
        let raw = url.deletingPathExtension().lastPathComponent
        let name = raw.removingPercentEncoding ?? raw
        return Track(title: name.isEmpty || name == "/" ? (url.host ?? "Audio") : name,
                     artist: url.host ?? "",
                     sourceID: sourceID,
                     remoteURL: url,
                     pageURL: url)
    }

    /// query = ลิงก์ → คืน Track เดียว (ถ้าไม่ใช่ลิงก์ที่ใช้ได้ คืนค่าว่าง)
    func search(query: String) async throws -> [Track] {
        guard let track = try? Self.makeTrack(from: query) else { return [] }
        return [track]
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        guard let remote = track.remoteURL else { throw AudioSourceError.missingBookmark }
        return try await cache.localURL(for: remote)
    }
}
