import SwiftUI

struct PlayerView: View {
    @EnvironmentObject private var player: PlayerViewModel

    private var engine: AudioEngineManager { player.engine }

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 20) {
                DSPStudioHeader(eyebrow: "Reference Music Player", title: "Now Playing", subtitle: "LOCAL AUDIO · REAL-TIME DSP ENGINE", icon: "waveform")
                DownloadBannerView()
                artwork
                titleBlock
                PlayerScrubber(engine: player.engine) { player.seek(to: $0) }
                transportControls
                Button {
                    player.stop()
                } label: {
                    Label("หยุด", systemImage: "stop.fill")
                }
                .buttonStyle(.bordered)
                .disabled(engine.currentTrack == nil)
                // LazyVStack ทำให้ onAppear/onDisappear ของ Analyzer ตรงกับการมองเห็นจริงขณะเลื่อน
                LazyVStack { AnalyzerPanel() }
            }
            .padding()
            }
            .background(Color(red: 0.035, green: 0.055, blue: 0.09).ignoresSafeArea())
            .navigationTitle("DSP Player")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { /* DSP Player uses the in-app AVAudioEngine path. */ }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { SleepTimerMenu() }
            }
        }
    }

    private var artwork: some View {
        EQBrandArtwork()
            .frame(maxWidth: 310)
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
    }

    private var titleBlock: some View {
        VStack(spacing: 4) {
            Text(engine.currentTrack?.title ?? "ยังไม่ได้เลือกเพลง")
                .font(.title3).bold()
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let artist = engine.currentTrack?.artist, !artist.isEmpty {
                Text(artist).font(.subheadline).foregroundStyle(.secondary)
            }
            // เครดิต/ใบอนุญาตของเพลงออนไลน์ (เช่น Creative Commons)
            if let track = engine.currentTrack, let license = track.license {
                HStack(spacing: 6) {
                    Text("ใบอนุญาต: \(license)").font(.caption).foregroundStyle(.secondary)
                    if let page = track.pageURL {
                        Link("หน้าต้นทาง", destination: page).font(.caption)
                    }
                }
            }
        }
    }

    private var transportControls: some View {
        HStack(spacing: 28) {
            Button { player.shuffleEnabled.toggle() } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(player.shuffleEnabled ? Color.accentColor : .secondary)
            }
            .accessibilityLabel("สุ่มเพลง")
            .accessibilityValue(player.shuffleEnabled ? "เปิด" : "ปิด")

            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.title)
            }
            .accessibilityLabel("เพลงก่อนหน้า")

            Button { player.togglePlayPause() } label: {
                Image(systemName: engine.state == .playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
            }
            .accessibilityLabel(engine.state == .playing ? "หยุดชั่วคราว" : "เล่น")
            .accessibilityIdentifier("playPauseButton")

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.title)
            }
            .accessibilityLabel("เพลงถัดไป")

            Button { player.cycleRepeatMode() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(player.repeatMode == .off ? .secondary : Color.accentColor)
            }
            .accessibilityLabel("เล่นซ้ำ")
            .accessibilityValue(player.repeatMode == .off ? "ปิด" : (player.repeatMode == .all ? "ทั้งคิว" : "เพลงเดียว"))
        }
        .font(.title2)
        .buttonStyle(.plain)
    }
}

/// ตัวเลื่อนตำแหน่งเพลง: ดู `engine` โดยตรง (อัปเดต ~4 ครั้ง/วินาที) เพื่อไม่ให้ทั้งหน้า Player วาดซ้ำตามเวลา
struct PlayerScrubber: View {
    @ObservedObject var engine: AudioEngineManager
    let onSeek: (TimeInterval) -> Void
    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0

    var body: some View {
        let shown = isScrubbing ? scrubTime : engine.currentTime
        VStack(spacing: 4) {
            Slider(
                value: Binding(get: { shown }, set: { scrubTime = $0 }),
                in: 0...max(engine.duration, 0.1),
                onEditingChanged: { editing in
                    if editing {
                        scrubTime = engine.currentTime
                        isScrubbing = true
                    } else {
                        onSeek(scrubTime)
                        isScrubbing = false
                    }
                }
            )
            .disabled(engine.currentTrack == nil)
            .accessibilityLabel("ตำแหน่งการเล่น")
            .accessibilityValue(TimeFormat.clock(shown))
            .accessibilityIdentifier("playerScrubber")

            HStack {
                Text(TimeFormat.clock(shown))
                Spacer()
                Text("-" + TimeFormat.clock(max(engine.duration - shown, 0)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}
