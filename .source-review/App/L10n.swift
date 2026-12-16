import Foundation

/// ภาษาของแอพ: ตามระบบ / ไทย / อังกฤษ
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, thai = "th", english = "en"
    var id: String { rawValue }
}

/// การแปลข้อความที่ไม่ได้อยู่ใน SwiftUI (เช่น ข้อความ error) และเลือกภาษาในแอพ
/// ข้อความใช้ "ภาษาไทยเป็น key" และมีตารางแปลอังกฤษใน `en.lproj/Localizable.strings`
/// ส่วน Text/Label/Button ที่เป็น string literal แปลอัตโนมัติผ่าน `.environment(\.locale, …)` ที่ราก
enum L10n {
    static let defaultsKey = "app.language"
    private static let lock = NSLock()
    private static var cachedBundles: [String: Bundle] = [:]

    static var selected: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    /// รหัสภาษาที่ใช้จริง ("th" หรือ "en")
    static var activeCode: String {
        switch selected {
        case .thai: return "th"
        case .english: return "en"
        case .system:
            let preferred = Bundle.main.preferredLocalizations.first ?? "th"
            return preferred.hasPrefix("en") ? "en" : "th"
        }
    }

    static func locale(for language: AppLanguage) -> Locale {
        switch language {
        case .system: return .current
        case .thai: return Locale(identifier: "th")
        case .english: return Locale(identifier: "en")
        }
    }

    private static func bundle(for code: String) -> Bundle {
        lock.lock(); defer { lock.unlock() }
        if let b = cachedBundles[code] { return b }
        let b = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? Bundle.main
        cachedBundles[code] = b
        return b
    }

    /// แปลข้อความ (ถ้าไม่มีคำแปลคืน key เดิม)
    static func t(_ key: String) -> String {
        bundle(for: activeCode).localizedString(forKey: key, value: key, table: nil)
    }

    /// แปลแล้วแทนค่า (key ใช้ %@ / %d / %.1f ตามปกติ)
    static func format(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), arguments: args)
    }
}
