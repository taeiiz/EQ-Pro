import Foundation
import Combine

/// การตั้งค่าของแอพ (เก็บใน UserDefaults)
@MainActor
final class AppSettings: ObservableObject {
    static let bufferOptions = [5, 10, 20, 40]                       // ms
    static let targetOptions: [Double] = [-23, -18, -16, -14]        // LUFS
    static let cacheOptionsMB = [250, 500, 1_000, 2_000]

    @Published var language: AppLanguage { didSet { L10n.selected = language } }
    /// ขนาด IO buffer (ms): เล็ก = latency ต่ำแต่กินพลังงานมากกว่า
    @Published var bufferMS: Int { didSet { defaults.set(bufferMS, forKey: Keys.buffer) } }
    @Published var normalizationEnabled: Bool { didSet { defaults.set(normalizationEnabled, forKey: Keys.normalize) } }
    @Published var normalizationTarget: Double { didSet { defaults.set(normalizationTarget, forKey: Keys.target) } }
    @Published var preventClipping: Bool { didSet { defaults.set(preventClipping, forKey: Keys.prevent) } }
    @Published var perTrackEQ: Bool { didSet { defaults.set(perTrackEQ, forKey: Keys.perTrack) } }
    @Published var cacheLimitMB: Int { didSet { defaults.set(cacheLimitMB, forKey: Keys.cache) } }
    /// กรองโดเมนโฆษณา/ติดตามภายนอกใน YouTube WKWebView (ไม่บล็อก media stream)
    @Published var webProtectionEnabled: Bool { didSet { defaults.set(webProtectionEnabled, forKey: Keys.webProtection) } }
    /// ซ่อนกล่อง/overlay โฆษณาที่รู้จักในหน้า YouTube; ไม่ได้ข้ามโฆษณาวิดีโอ
    @Published var youtubeCosmeticsEnabled: Bool { didSet { defaults.set(youtubeCosmeticsEnabled, forKey: Keys.youtubeCosmetics) } }

    private let defaults: UserDefaults

    private enum Keys {
        static let buffer = "settings.bufferMS"
        static let normalize = "settings.normalize"
        static let target = "settings.normalizeTarget"
        static let prevent = "settings.preventClipping"
        static let perTrack = "settings.perTrackEQ"
        static let cache = "settings.cacheLimitMB"
        static let webProtection = "settings.webProtectionEnabled"
        static let youtubeCosmetics = "settings.youtubeCosmeticsEnabled"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = L10n.selected
        let buffer = defaults.integer(forKey: Keys.buffer)
        bufferMS = Self.bufferOptions.contains(buffer) ? buffer : 20
        normalizationEnabled = defaults.bool(forKey: Keys.normalize)
        let target = defaults.object(forKey: Keys.target) as? Double
        normalizationTarget = target.flatMap { Self.targetOptions.contains($0) ? $0 : nil } ?? -16
        preventClipping = defaults.object(forKey: Keys.prevent) as? Bool ?? true
        perTrackEQ = defaults.bool(forKey: Keys.perTrack)
        let cache = defaults.integer(forKey: Keys.cache)
        cacheLimitMB = Self.cacheOptionsMB.contains(cache) ? cache : 1_000
        webProtectionEnabled = defaults.object(forKey: Keys.webProtection) as? Bool ?? true
        youtubeCosmeticsEnabled = defaults.object(forKey: Keys.youtubeCosmetics) as? Bool ?? true
    }
}
