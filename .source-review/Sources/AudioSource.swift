import Foundation

/// โปรโตคอลแหล่งเสียง (เสียบแหล่งใหม่ได้ภายหลัง)
protocol AudioSource {
    var id: String { get }
    var displayName: String { get }
    func search(query: String) async throws -> [Track]
    func resolvePlayableURL(for track: Track) async throws -> URL
}

enum AudioSourceError: LocalizedError {
    case missingBookmark
    case unresolvable(String)

    var errorDescription: String? {
        switch self {
        case .missingBookmark:
            return "ไม่พบข้อมูลตำแหน่งไฟล์ของเพลงนี้ กรุณาเพิ่มไฟล์ใหม่"
        case .unresolvable(let reason):
            return "เปิดไฟล์ไม่ได้ (ไฟล์อาจถูกย้ายหรือลบ): \(reason)"
        }
    }
}
