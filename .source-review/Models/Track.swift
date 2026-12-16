import Foundation
import CryptoKit

/// เพลงหนึ่งรายการ (เก็บลง JSON ได้)
struct Track: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var artist: String
    var duration: TimeInterval      // วินาที
    var sourceID: String            // ตรงกับ AudioSource.id
    var bookmarkData: Data?         // legacy bookmark (รองรับ Library รุ่นก่อน)
    var localFilePath: String?      // relative path ภายใน Documents ของ EQApp
    var remoteURL: URL?             // ลิงก์เสียงออนไลน์ (ดาวน์โหลดลง cache แล้วเล่นผ่าน engine)
    // ฟิลด์ที่เพิ่มในเฟส 7 (เป็น optional ทั้งหมด → library.json เดิมยังอ่านได้)
    var externalID: String?         // id ในแหล่งนั้น (Internet Archive identifier, Jamendo id, MPMediaItem persistentID)
    var license: String?            // ชื่อสัญญาอนุญาตแบบสั้น เช่น "CC BY 4.0"
    var pageURL: URL?               // หน้าต้นทาง (ให้เครดิต/ดูใบอนุญาต)
    var isCollection: Bool?         // true = อัลบั้ม/รายการ ต้องเปิดดูเพลงข้างในก่อน
    var allowsOffline: Bool?        // false = ห้ามเก็บไฟล์ถาวร (เก็บชั่วคราวแค่ตอนเล่น)

    init(id: UUID = UUID(),
         title: String,
         artist: String = "",
         duration: TimeInterval = 0,
         sourceID: String,
         bookmarkData: Data? = nil,
         localFilePath: String? = nil,
         remoteURL: URL? = nil,
         externalID: String? = nil,
         license: String? = nil,
         pageURL: URL? = nil,
         isCollection: Bool? = nil,
         allowsOffline: Bool? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.duration = duration
        self.sourceID = sourceID
        self.bookmarkData = bookmarkData
        self.localFilePath = localFilePath
        self.remoteURL = remoteURL
        self.externalID = externalID
        self.license = license
        self.pageURL = pageURL
        self.isCollection = isCollection
        self.allowsOffline = allowsOffline
    }

    /// เพลงที่ต้องดาวน์โหลด/ดึงจากอินเทอร์เน็ตก่อนเล่น
    var isRemote: Bool {
        bookmarkData == nil && sourceID != "local" && sourceID != "musiclibrary"
    }

    /// Stable identity for caches and per-track settings across app launches/re-imports.
    /// Prefer provider IDs/URLs; local security-scoped bookmarks are hashed rather than stored in keys.
    var stableKey: String {
        let identity: String
        if let externalID, !externalID.isEmpty {
            identity = "\(sourceID)|id|\(externalID)"
        } else if let remoteURL {
            identity = "\(sourceID)|url|\(remoteURL.absoluteString)"
        } else if let localFilePath {
            identity = "\(sourceID)|path|\(localFilePath)"
        } else if let bookmarkData {
            let digest = SHA256.hash(data: bookmarkData).map { String(format: "%02x", $0) }.joined()
            identity = "\(sourceID)|bookmark|\(digest)"
        } else {
            identity = "\(sourceID)|metadata|\(title)|\(artist)|\(Int(duration.rounded()))"
        }
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// รายการในคิว (แยก id ออกจาก Track เพื่อให้เพลงเดียวกันอยู่ในคิวซ้ำได้)
struct QueueItem: Identifiable, Hashable {
    let id = UUID()
    let track: Track
}
