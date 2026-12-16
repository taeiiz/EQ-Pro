import AVFoundation
import MediaPlayer

enum MusicLibraryError: LocalizedError {
    case denied
    case notFound
    case protectedItem

    var errorDescription: String? {
        switch self {
        case .denied: return "ยังไม่ได้อนุญาตให้เข้าถึงคลังเพลง (ไปที่ การตั้งค่า > EQApp > Media & Apple Music)"
        case .notFound: return "ไม่พบเพลงนี้ในคลังเพลงแล้ว"
        case .protectedItem: return "เพลงนี้มี DRM (เช่น Apple Music แบบสมัครสมาชิก) เล่นผ่านเอนจินที่ใช้ EQ ไม่ได้"
        }
    }
}

/// แหล่งเสียง: คลังเพลงในเครื่อง (MPMediaPickerController) เฉพาะเพลงที่ไม่มี DRM (`assetURL != nil`)
final class MusicLibrarySource: AudioSource {
    static let sourceID = "musiclibrary"
    let id = MusicLibrarySource.sourceID
    let displayName = "คลังเพลง"

    /// แปลง MPMediaItem เป็น Track (คืน nil ถ้ามี DRM/ไม่มีไฟล์ในเครื่อง)
    static func makeTrack(from item: MPMediaItem) -> Track? {
        guard item.assetURL != nil, !item.hasProtectedAsset else { return nil }
        return Track(title: item.title ?? "Unknown",
                     artist: item.artist ?? "",
                     duration: item.playbackDuration,
                     sourceID: sourceID,
                     externalID: String(item.persistentID))
    }

    func search(query: String) async throws -> [Track] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, try await ensureAuthorized() else { return [] }
        let q = MPMediaQuery.songs()
        q.addFilterPredicate(MPMediaPropertyPredicate(value: text, forProperty: MPMediaItemPropertyTitle,
                                                      comparisonType: .contains))
        return (q.items ?? []).compactMap(Self.makeTrack(from:))
    }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        guard try await ensureAuthorized() else { throw MusicLibraryError.denied }
        guard let idString = track.externalID, let pid = UInt64(idString) else { throw MusicLibraryError.notFound }
        let q = MPMediaQuery.songs()
        q.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: pid),
                                                      forProperty: MPMediaItemPropertyPersistentID))
        guard let item = q.items?.first else { throw MusicLibraryError.notFound }
        guard let url = item.assetURL, !item.hasProtectedAsset else { throw MusicLibraryError.protectedItem }
        return url
    }

    private func ensureAuthorized() async throws -> Bool {
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                MPMediaLibrary.requestAuthorization { cont.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }
}
