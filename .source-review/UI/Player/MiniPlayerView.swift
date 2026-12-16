import SwiftUI

/// Mini player ติดล่างทุกหน้า (แตะเพื่อไปหน้า Player)
struct MiniPlayerView: View {
    @EnvironmentObject private var player: PlayerViewModel
    @EnvironmentObject private var appState: AppState

    var body: some View {
        if let track = player.engine.currentTrack {
            VStack(spacing: 0) {
                MiniProgressBar(engine: player.engine)

                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                        EQBrandMark(size: 26)
                    }
                    .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.subheadline).bold().lineLimit(1)
                        if !track.artist.isEmpty {
                            Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.engine.state == .playing ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel(player.engine.state == .playing ? "หยุดชั่วคราว" : "เล่น")

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.title3)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel("เพลงถัดไป")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 1)
            }
            .background(.ultraThinMaterial)
            .contentShape(Rectangle())
            .onTapGesture { appState.selectedTab = .player }
        }
    }
}

/// แถบความคืบหน้าของ Mini player (ดู engine เอง เพื่อไม่ให้ทั้ง Mini player วาดซ้ำทุกเฟรมเวลา)
private struct MiniProgressBar: View {
    @ObservedObject var engine: AudioEngineManager

    var body: some View {
        ProgressView(value: engine.duration > 0 ? min(engine.currentTime / engine.duration, 1) : 0)
            .progressViewStyle(.linear)
            .tint(.accentColor)
            .accessibilityHidden(true)
    }
}
