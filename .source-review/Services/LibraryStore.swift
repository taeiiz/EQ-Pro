import Foundation
import MediaPlayer

/// รายการเพลงใน Library (เก็บเป็น JSON ใน Application Support)
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var favoriteKeys: Set<String> = []
    @Published private(set) var recentTracks: [Track] = []
    @Published private(set) var isImporting = false
    @Published var lastError: String?

    private let localSource: LocalFileSource
    private let fileURL: URL
    private let metadataURL: URL

    init(localSource: LocalFileSource) {
        self.localSource = localSource
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.fileURL = base.appendingPathComponent("library.json")
        self.metadataURL = base.appendingPathComponent("library-metadata.json")
        load()
        loadMetadata()
    }

    /// เพิ่มไฟล์ที่ผู้ใช้เลือกจาก Files app
    func importFiles(_ urls: [URL], securityScopeStates: [Bool] = []) async {
        guard !isImporting else {
            for (index, url) in urls.enumerated() where securityScopeStates.indices.contains(index) && securityScopeStates[index] {
                url.stopAccessingSecurityScopedResource()
            }
            return
        }
        guard !urls.isEmpty else {
            lastError = "ยังไม่ได้เลือกไฟล์เพลงจากแอป Files"
            return
        }
        isImporting = true
        defer {
            isImporting = false
            // Keep each provider permission alive until every coordinated copy finishes.
            for (index, url) in urls.enumerated() where securityScopeStates.indices.contains(index) && securityScopeStates[index] {
                url.stopAccessingSecurityScopedResource()
            }
        }

        var failed: [String] = []
        var added = 0
        var skipped = 0
        for url in urls {
            do {
                let track = try await localSource.makeTrack(from: url)
                if tracks.contains(where: { $0.localFilePath == track.localFilePath }) {
                    skipped += 1
                } else {
                    tracks.append(track)
                    added += 1
                }
            } catch {
                failed.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        save()

        if !failed.isEmpty {
            lastError = "เพิ่มสำเร็จ \(added) ไฟล์ / ข้าม \(skipped) ไฟล์ / ไม่สำเร็จ \(failed.count) ไฟล์\n" + failed.joined(separator: "\n")
        } else if added > 0 {
            lastError = "เพิ่มเพลงสำเร็จ \(added) ไฟล์\n\(skipped > 0 ? "ข้าม \(skipped) ไฟล์ที่ซ้ำ" : "")\nเพลงถูกคัดลอกไว้ใน EQApp Music และพร้อมเล่นผ่าน DSP"
        } else if skipped > 0 {
            lastError = "ไฟล์ที่เลือกถูกนำเข้าแล้ว (\(skipped) ไฟล์)"
        } else {
            lastError = "ยังไม่ได้เลือกไฟล์เพลง"
        }
    }

    /// เพิ่มเพลงที่มีข้อมูลพร้อมแล้ว (เช่น เพลงออนไลน์ที่เก็บเป็นลิงก์) — ข้ามเพลงที่มีอยู่แล้ว
    @discardableResult
    func add(_ track: Track) -> Bool {
        guard track.isCollection != true else { return false }
        let duplicate = tracks.contains {
            $0.sourceID == track.sourceID
                && (($0.remoteURL != nil && $0.remoteURL == track.remoteURL)
                    || ($0.externalID != nil && $0.externalID == track.externalID && $0.remoteURL == track.remoteURL))
        }
        guard !duplicate else { return false }
        tracks.append(track)
        save()
        return true
    }

    /// เพิ่มเพลงจากคลังเพลงในเครื่อง (ข้ามเพลงที่มี DRM แล้วแจ้งจำนวน)
    func importMusicItems(_ items: [MPMediaItem]) {
        var added = 0, skipped = 0
        for item in items {
            if let track = MusicLibrarySource.makeTrack(from: item), add(track) { added += 1 } else { skipped += 1 }
        }
        if skipped > 0 {
            lastError = "เพิ่มสำเร็จ \(added) เพลง / ข้าม \(skipped) เพลง\nเพลงที่ข้ามอาจมี DRM, ยังไม่ได้ดาวน์โหลดลงเครื่อง หรืออยู่ใน Library แล้ว\n\nหมายเหตุ: เพลง Apple Music แบบสมัครสมาชิกไม่สามารถส่งเข้า DSP ของ EQApp ได้"
        } else if added > 0 {
            lastError = "เพิ่มเพลงจากคลังเพลงสำเร็จ \(added) เพลง"
        } else {
            lastError = "ไม่พบเพลงที่สามารถนำเข้าได้ กรุณาดาวน์โหลดไฟล์เพลงลงเครื่อง หรือเลือกจากแอป Files แทน"
        }
    }

    func remove(at offsets: IndexSet) {
        let removed = offsets.map { tracks[$0].stableKey }
        tracks.remove(atOffsets: offsets)
        favoriteKeys.subtract(removed)
        recentTracks.removeAll { removed.contains($0.stableKey) }
        save()
        saveMetadata()
    }

    // MARK: - Favorites and listening history

    func isFavorite(_ track: Track) -> Bool {
        favoriteKeys.contains(track.stableKey)
    }

    func toggleFavorite(_ track: Track) {
        let key = track.stableKey
        if favoriteKeys.contains(key) {
            favoriteKeys.remove(key)
        } else {
            favoriteKeys.insert(key)
        }
        saveMetadata()
    }

    /// เก็บประวัติการเล่นล่าสุด โดยไม่บันทึกเพลงซ้ำและจำกัดจำนวนเพื่อคุมพื้นที่
    func recordPlayed(_ track: Track) {
        recentTracks.removeAll { $0.stableKey == track.stableKey }
        recentTracks.insert(track, at: 0)
        if recentTracks.count > 100 { recentTracks = Array(recentTracks.prefix(100)) }
        saveMetadata()
    }

    private struct LibraryMetadata: Codable {
        var favoriteKeys: [String]
        var recentTracks: [Track]
    }

    private func loadMetadata() {
        guard let data = try? Data(contentsOf: metadataURL),
              let metadata = try? JSONDecoder().decode(LibraryMetadata.self, from: data) else { return }
        favoriteKeys = Set(metadata.favoriteKeys)
        recentTracks = Array(metadata.recentTracks.prefix(100))
    }

    private func saveMetadata() {
        do {
            try FileManager.default.createDirectory(at: metadataURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let metadata = LibraryMetadata(favoriteKeys: Array(favoriteKeys), recentTracks: recentTracks)
            try JSONEncoder().encode(metadata).write(to: metadataURL, options: .atomic)
        } catch {
            lastError = "บันทึกข้อมูลรายการโปรด/ประวัติไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    // MARK: - Persistence
    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Track].self, from: data) else { return }
        tracks = decoded
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(tracks)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            lastError = "บันทึก Library ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }
}
