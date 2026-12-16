import SwiftUI

// จุดเริ่มต้นแอพ
@main
struct EQAppApp: App {
    @StateObject private var appState = AppState()
    /// ภาษาที่เลือกในแอพ (สลับได้ทันทีโดยไม่ต้องเปิดแอพใหม่)
    @AppStorage(L10n.defaultsKey) private var languageRaw = AppLanguage.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(appState)
                .environmentObject(appState.player)
                .environmentObject(appState.library)
                .environmentObject(appState.youtubeWebController)
                .environmentObject(appState.eq)
                .environmentObject(appState.parametric)
                .environmentObject(appState.dynamics)
                .environmentObject(appState.limiter)
                .environmentObject(appState.effects)
                .environmentObject(appState.analyzer)
                .environmentObject(appState.downloadMonitor)
                .environmentObject(appState.online)
                .environmentObject(appState.presets)
                .environmentObject(appState.settings)
                .environmentObject(appState.compensation)
                .environmentObject(appState.sleepTimer)
                .environmentObject(appState.perTrackStore)
                .environmentObject(appState.measurement)
                .environment(\.locale, L10n.locale(for: AppLanguage(rawValue: languageRaw) ?? .system))
                .preferredColorScheme(.dark) // ธีม Dark เป็นหลัก
        }
    }
}
