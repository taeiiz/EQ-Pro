import AVFoundation
import Foundation

/// Local audio importer. Files are copied into the app sandbox so playback never
/// depends on an expiring Files/iCloud provider URL or security-scoped bookmark.
final class LocalFileSource: AudioSource {
    let id = "local"
    let displayName = "ไฟล์ในเครื่อง"

    func search(query: String) async throws -> [Track] { [] }

    func resolvePlayableURL(for track: Track) async throws -> URL {
        // New imports use a stable sandbox path. Keep bookmark support for old libraries.
        if let path = track.localFilePath {
            let manager = FileManager.default
            let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? manager.temporaryDirectory
            // Support both the relative paths written by 1.7+ and absolute paths
            // that may exist in older Library JSON files.
            let storedURL = path.hasPrefix("/")
                ? URL(fileURLWithPath: path).standardizedFileURL
                : documents.appendingPathComponent(path).standardizedFileURL
            if manager.fileExists(atPath: storedURL.path) { return storedURL }

            // Recover older records if the file is still in EQApp Music but its
            // stored path format changed during an app update.
            let recoveredURL = documents
                .appendingPathComponent("EQApp Music", isDirectory: true)
                .appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
            if manager.fileExists(atPath: recoveredURL.path) { return recoveredURL }
            throw AudioSourceError.unresolvable("ไม่พบไฟล์สำเนาใน EQApp Music ไฟล์ต้นฉบับอาจยังอยู่ใน Files กรุณานำเข้าเพลงนี้อีกครั้ง")
        }
        guard let data = track.bookmarkData else { throw AudioSourceError.missingBookmark }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                              bookmarkDataIsStale: &stale)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw AudioSourceError.unresolvable("ไม่พบไฟล์เพลงที่นำเข้า กรุณานำเข้าไฟล์นี้ใหม่")
            }
            return url
        } catch let error as AudioSourceError {
            throw error
        } catch {
            throw AudioSourceError.unresolvable(error.localizedDescription)
        }
    }

    func makeTrack(from sourceURL: URL) async throws -> Track {
        // LibraryView starts the security scope synchronously in the fileImporter
        // callback and LibraryStore keeps it open until this coordinated copy returns.
        return try await Task.detached(priority: .userInitiated) {
            try Self.makeTrackOnBackgroundQueue(from: sourceURL)
        }.value
    }

    private static func makeTrackOnBackgroundQueue(from sourceURL: URL) throws -> Track {
        let manager = FileManager.default
        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? manager.temporaryDirectory
        let directory = documents.appendingPathComponent("EQApp Music", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)

        // Keep the exact original filename and extension; use a unique subfolder for collision safety.
        let originalFilename = sourceURL.lastPathComponent.isEmpty ? "Audio File" : sourceURL.lastPathComponent
        let importFolder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: importFolder, withIntermediateDirectories: true)
        let destination = importFolder.appendingPathComponent(originalFilename, isDirectory: false)
        var coordinationError: NSError?
        var copyError: Error?
        var didCoordinate = false

        // File Provider/iCloud URLs must be read inside the coordinator callback.
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
            didCoordinate = true
            do {
                try manager.copyItem(at: coordinatedURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        guard didCoordinate, manager.fileExists(atPath: destination.path) else {
            throw AudioSourceError.unresolvable("ผู้ให้บริการไฟล์ไม่อนุญาตให้อ่านไฟล์นี้ กรุณาดาวน์โหลดไฟล์ไว้ใน iPhone ก่อนแล้วลองนำเข้าอีกครั้ง")
        }

        // Avoid a file becoming unreadable after the first device lock/background cycle.
        try? manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                   ofItemAtPath: destination.path)

        do {
            let audioFile = try AVAudioFile(forReading: destination)
            let sampleRate = audioFile.processingFormat.sampleRate
            let duration = sampleRate > 0 ? Double(audioFile.length) / sampleRate : 0
            guard duration.isFinite, duration > 0 else {
                throw AudioSourceError.unresolvable("ไฟล์นี้ไม่มีข้อมูลเสียงที่อ่านได้ หรือเป็นไฟล์ว่าง")
            }

            // Preserve the original filename as the Library title; do not replace it with ID3 title tags.
            let title = sourceURL.deletingPathExtension().lastPathComponent
            var artist = ""
            let asset = AVURLAsset(url: destination)
            for item in asset.commonMetadata {
                guard let key = item.commonKey, let value = item.stringValue, !value.isEmpty else { continue }
                if key == .commonKeyArtist { artist = value }
            }
            let relativePath = "EQApp Music/\(importFolder.lastPathComponent)/\(destination.lastPathComponent)"
            return Track(title: title, artist: artist, duration: duration,
                         sourceID: "local", localFilePath: relativePath)
        } catch {
            try? manager.removeItem(at: importFolder)
            throw error
        }
    }
}
