import SwiftUI

/// Tab bar: Library · Player · EQ · Dynamics · Effects · Presets · Settings
/// หมายเหตุ: iPhone แสดงได้ 5 แท็บ ที่เหลือจะอยู่ใต้ปุ่ม "More" ตามมาตรฐาน iOS
struct RootTabView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: PlayerViewModel
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            LibraryView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.library.title, systemImage: AppTab.library.icon) }
                .tag(AppTab.library)

            PlayerView()
                .miniPlayerInset(hidden: true)   // หน้า Player ไม่ต้องมี mini player ซ้อน
                .tabItem { Label(AppTab.player.title, systemImage: AppTab.player.icon) }
                .tag(AppTab.player)

            DSPConsoleView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.console.title, systemImage: AppTab.console.icon) }
                .tag(AppTab.console)

            EQContainerView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.eq.title, systemImage: AppTab.eq.icon) }
                .tag(AppTab.eq)

            DynamicsView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.dynamics.title, systemImage: AppTab.dynamics.icon) }
                .tag(AppTab.dynamics)

            EffectsView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.effects.title, systemImage: AppTab.effects.icon) }
                .tag(AppTab.effects)

            PresetsView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.presets.title, systemImage: AppTab.presets.icon) }
                .tag(AppTab.presets)

            SettingsView()
                .miniPlayerInset()
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.icon) }
                .tag(AppTab.settings)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(.cyan)
        .preferredColorScheme(.dark)
        .alert("เกิดข้อผิดพลาด",
               isPresented: Binding(get: { player.errorMessage != nil },
                                    set: { if !$0 { player.errorMessage = nil } })) {
            Button("ตกลง", role: .cancel) {}
        } message: {
            Text(player.errorMessage ?? "")
        }
        .alert("ผลการนำเข้าเพลง",
               isPresented: Binding(get: { library.lastError != nil },
                                    set: { if !$0 { library.lastError = nil } })) {
            Button("ตกลง", role: .cancel) {}
        } message: {
            Text(library.lastError ?? "")
        }
    }
}

private extension View {
    /// วาง Mini player ไว้เหนือ tab bar ทุกหน้า
    @ViewBuilder
    func miniPlayerInset(hidden: Bool = false) -> some View {
        if hidden {
            self
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) {
                MiniPlayerView()
            }
        }
    }
}
