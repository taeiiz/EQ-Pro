import SwiftUI

/// สกิน (สีพื้นหลัง/แผง/เส้นขอบ) ของหน้า Pro Console
enum ConsoleSkin: String, CaseIterable, Identifiable {
    case violet, ice, carbon, crimson

    var id: String { rawValue }

    var title: String {
        switch self {
        case .violet: return "ม่วง"
        case .ice: return "น้ำเงิน"
        case .carbon: return "คาร์บอน"
        case .crimson: return "แดงดำ"
        }
    }

    var backgroundTop: Color {
        switch self {
        case .violet: return Color(red: 0.11, green: 0.08, blue: 0.22)
        case .ice: return Color(red: 0.04, green: 0.10, blue: 0.19)
        case .carbon: return Color(red: 0.11, green: 0.11, blue: 0.12)
        case .crimson: return Color(red: 0.18, green: 0.05, blue: 0.07)
        }
    }

    var backgroundBottom: Color {
        switch self {
        case .violet: return Color(red: 0.04, green: 0.03, blue: 0.09)
        case .ice: return Color(red: 0.02, green: 0.04, blue: 0.09)
        case .carbon: return Color(red: 0.03, green: 0.03, blue: 0.04)
        case .crimson: return Color(red: 0.07, green: 0.02, blue: 0.03)
        }
    }

    var panel: Color {
        switch self {
        case .violet: return Color(red: 0.20, green: 0.15, blue: 0.36).opacity(0.55)
        case .ice: return Color(red: 0.08, green: 0.18, blue: 0.32).opacity(0.55)
        case .carbon: return Color.white.opacity(0.07)
        case .crimson: return Color(red: 0.32, green: 0.08, blue: 0.11).opacity(0.5)
        }
    }

    var stroke: Color {
        switch self {
        case .violet: return Color(red: 0.55, green: 0.45, blue: 0.95).opacity(0.35)
        case .ice: return Color.cyan.opacity(0.35)
        case .carbon: return Color.white.opacity(0.16)
        case .crimson: return Color.red.opacity(0.35)
        }
    }

    var accent: Color {
        switch self {
        case .violet: return Color(red: 0.66, green: 0.55, blue: 1.0)
        case .ice: return Color(red: 0.30, green: 0.85, blue: 1.0)
        case .carbon: return Color(red: 0.80, green: 0.83, blue: 0.87)
        case .crimson: return Color(red: 1.0, green: 0.40, blue: 0.43)
        }
    }
}

/// สีของ LED บนเฟเดอร์/มิเตอร์ ("ไฟ")
enum ConsoleLight: String, CaseIterable, Identifiable {
    case vu, ice, green, amber

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vu: return "VU"
        case .ice: return "น้ำแข็ง"
        case .green: return "เขียว"
        case .amber: return "เหลือง"
        }
    }

    /// fraction 0 = ล่างสุด, 1 = บนสุด
    func color(at fraction: Double) -> Color {
        switch self {
        case .vu:
            if fraction < 0.62 { return Color(red: 0.20, green: 0.90, blue: 0.45) }
            if fraction < 0.86 { return Color(red: 1.0, green: 0.84, blue: 0.20) }
            return Color(red: 1.0, green: 0.30, blue: 0.25)
        case .ice:
            return fraction < 0.8 ? Color(red: 0.20, green: 0.85, blue: 1.0) : Color(red: 0.80, green: 0.96, blue: 1.0)
        case .green:
            return fraction < 0.8 ? Color(red: 0.20, green: 0.90, blue: 0.45) : Color(red: 0.65, green: 1.0, blue: 0.70)
        case .amber:
            return fraction < 0.8 ? Color(red: 1.0, green: 0.62, blue: 0.15) : Color(red: 1.0, green: 0.85, blue: 0.35)
        }
    }
}

/// ที่มาของแสง LED บน Rack
enum ConsoleLED: String, CaseIterable, Identifiable {
    case spectrum, vu, off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spectrum: return "สเปกตรัม"
        case .vu: return "VU"
        case .off: return "ปิด"
        }
    }
}

/// ค่าหน้าตาที่ผู้ใช้เลือก (จำข้ามการเปิดแอป)
final class ConsoleStyle: ObservableObject {
    @Published var skin: ConsoleSkin { didSet { defaults.set(skin.rawValue, forKey: Keys.skin) } }
    @Published var light: ConsoleLight { didSet { defaults.set(light.rawValue, forKey: Keys.light) } }
    @Published var led: ConsoleLED { didSet { defaults.set(led.rawValue, forKey: Keys.led) } }
    @Published var linkLR: Bool { didSet { defaults.set(linkLR, forKey: Keys.link) } }

    private let defaults: UserDefaults

    private enum Keys {
        static let skin = "console.skin"
        static let light = "console.light"
        static let led = "console.led"
        static let link = "console.linkLR"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        skin = ConsoleSkin(rawValue: defaults.string(forKey: Keys.skin) ?? "") ?? .violet
        light = ConsoleLight(rawValue: defaults.string(forKey: Keys.light) ?? "") ?? .vu
        led = ConsoleLED(rawValue: defaults.string(forKey: Keys.led) ?? "") ?? .spectrum
        linkLR = defaults.object(forKey: Keys.link) as? Bool ?? false
    }
}

/// แท็บย่อยในหน้า Pro Console
enum ConsoleTab: String, CaseIterable, Identifiable {
    case eqRack, param, dynamics, fxRack, xover, spatial, signal, rta, cabinet, presets, share, receive, help

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eqRack: return "EQ RACK"
        case .param: return "PARAM"
        case .dynamics: return "DYNAMICS"
        case .fxRack: return "FX RACK"
        case .xover: return "XOVER"
        case .spatial: return "SPATIAL"
        case .signal: return "SIGNAL"
        case .rta: return "RTA"
        case .cabinet: return "ตู้ BT"
        case .presets: return "พรีเซ็ต"
        case .share: return "แชร์สูตร"
        case .receive: return "รับสูตร"
        case .help: return "ช่วยเหลือ"
        }
    }
}
