import SwiftUI
import WebKit
import Combine
import AVFoundation

/// ควบคุม WKWebView ของแท็บ YouTube (เปิด YouTube Music ตามปกติ ไม่มีการแทรกสคริปต์/ดึงสตรีมใด ๆ)
@MainActor
final class WebController: NSObject, ObservableObject {
    let webView: WKWebView
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var webVolume: Double = 1
    @Published private(set) var currentTitle: String = "YouTube Music"
    @Published private(set) var currentArtist: String = ""
    @Published private(set) var isWebPlaying: Bool = false
    private var observations: [NSKeyValueObservation] = []
    private var cancellables = Set<AnyCancellable>()
    private let settings: AppSettings
    private let userContentController: WKUserContentController
    private var compiledRuleList: WKContentRuleList?
    private var ruleListInstalled = false
    private var didLoadHome = false
    static let home = URL(string: "https://music.youtube.com")

    init(settings: AppSettings) {
        self.settings = settings
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        let controller = WKUserContentController()
        userContentController = controller
        config.userContentController = controller
        // ReEQ/ClearView native integration: WebKit content rules + optional cosmetic CSS.
        controller.addUserScript(WKUserScript(source: YouTubeContentFilter.cosmeticScript(enabled: settings.youtubeCosmeticsEnabled),
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false))
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: YouTubeContentFilter.identifier,
            encodedContentRuleList: YouTubeContentFilter.encodedRules
        ) { [weak self] ruleList, _ in
            Task { @MainActor in
                self?.compiledRuleList = ruleList
                self?.applyProtectionSettings()
            }
        }
        settings.$webProtectionEnabled
            .dropFirst()
            .sink { [weak self] _ in Task { @MainActor in self?.applyProtectionSettings() } }
            .store(in: &cancellables)
        settings.$youtubeCosmeticsEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                Task { @MainActor in self?.setCosmeticsEnabled(enabled) }
            }
            .store(in: &cancellables)
        observations = [
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] w, _ in
                Task { @MainActor in self?.canGoBack = w.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] w, _ in
                Task { @MainActor in self?.canGoForward = w.canGoForward }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] w, _ in
                Task { @MainActor in self?.isLoading = w.isLoading }
            }
        ]
    }

    private func applyProtectionSettings() {
        if settings.webProtectionEnabled, let compiledRuleList, !ruleListInstalled {
            userContentController.add(compiledRuleList)
            ruleListInstalled = true
        } else if !settings.webProtectionEnabled, let compiledRuleList, ruleListInstalled {
            userContentController.remove(compiledRuleList)
            ruleListInstalled = false
        }
        setCosmeticsEnabled(settings.youtubeCosmeticsEnabled)
    }

    private func setCosmeticsEnabled(_ enabled: Bool) {
        userContentController.removeAllUserScripts()
        userContentController.addUserScript(WKUserScript(
            source: YouTubeContentFilter.cosmeticScript(enabled: enabled),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false))
        let value = enabled ? "true" : "false"
        webView.evaluateJavaScript("window.__eqappClearViewToggle && window.__eqappClearViewToggle(\(value));", completionHandler: nil)
    }

    func loadHomeIfNeeded() {
        guard !didLoadHome, let url = Self.home else { return }
        didLoadHome = true
        webView.load(URLRequest(url: url))
    }

    func goHome() {
        if let url = Self.home { webView.load(URLRequest(url: url)) }
    }

    /// Pause only the currently displayed YouTube player; never extract or reroute its media stream.
    func pausePlayback() {
        webView.evaluateJavaScript("document.querySelectorAll('video,audio').forEach(v => v.pause());", completionHandler: nil)
        isWebPlaying = false
    }

    func togglePlayback() {
        // Activate a playback-capable audio session from the user's foreground tap.
        // Actual background continuation remains subject to WebKit/iOS/YouTube policy.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        webView.evaluateJavaScript("(function(){const m=document.querySelector('video')||document.querySelector('audio');if(!m)return false;if(m.paused){m.play().catch(()=>{});return true;}m.pause();return false;})()") { [weak self] result, _ in
            DispatchQueue.main.async { self?.isWebPlaying = (result as? Bool) ?? false }
        }
    }
    func skipToNextTrack() { webView.evaluateJavaScript("document.querySelector('.next-button.ytmusic-player-bar, button[aria-label*=\"Next\"]')?.click();", completionHandler: nil) }
    func skipToPreviousTrack() { webView.evaluateJavaScript("document.querySelector('.previous-button.ytmusic-player-bar, button[aria-label*=\"Previous\"]')?.click();", completionHandler: nil) }
    func resumePage() { togglePlayback() }

    func setWebVolume(_ value: Double) {
        let safe = min(max(value.isFinite ? value : 1, 0), 1)
        webVolume = safe
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(v => { v.volume = \(safe); });", completionHandler: nil)
    }

    func seekWebPlayback(to value: Double) {
        let safe = min(max(value.isFinite ? value : 0, 0), max(duration, 0))
        webView.evaluateJavaScript("(function(){const v=document.querySelector('video');if(v){v.currentTime=\(safe);}})();", completionHandler: nil)
        currentTime = safe
    }

    func refreshPlaybackState() {
        webView.evaluateJavaScript("(function(){const v=document.querySelector('video')||document.querySelector('audio');if(!v)return null;return {time:v.currentTime||0,duration:Number.isFinite(v.duration)?v.duration:0,volume:v.volume||0,playing:!v.paused,title:document.querySelector('.title.ytmusic-player-bar')?.textContent?.trim()||document.title||'YouTube Music',artist:document.querySelector('.byline.ytmusic-player-bar')?.textContent?.trim()||''};})()") { [weak self] result, _ in
            guard let values = result as? [String: Any] else { return }
            DispatchQueue.main.async {
                self?.currentTime = values["time"] as? Double ?? 0
                self?.duration = values["duration"] as? Double ?? 0
                self?.webVolume = values["volume"] as? Double ?? 1
                self?.isWebPlaying = values["playing"] as? Bool ?? false
                self?.currentTitle = values["title"] as? String ?? "YouTube Music"
                self?.currentArtist = values["artist"] as? String ?? ""
            }
        }
    }

    func stopAndClose() {
        pausePlayback()
        webView.stopLoading()
    }
}

struct WebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// แท็บ YouTube Music แบบ WebView: เล่น/ค้นหาได้ในแอพ แต่ **เสียงจากแท็บนี้ไม่ผ่าน DSP**
/// เพราะเป็นเสียงของ WebKit ไม่ใช่ AVAudioEngine ของแอพ (และแอพไม่ดึง/แกะสตรีมจาก YouTube)
struct YouTubeWebTab: View {
    @EnvironmentObject private var player: PlayerViewModel
    @EnvironmentObject private var web: WebController
    @EnvironmentObject private var appState: AppState
    @State private var showAudioPanel = false
    @State private var isSeeking = false
    @State private var seekValue: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("Mini Player ควบคุม YouTube Music ได้ แต่เสียงยังไม่ผ่าน DSP ของ EQApp")
                    .font(.footnote)
                Spacer()
            }
            .padding(10)
            .background(Color.orange.opacity(0.15))
            .accessibilityElement(children: .combine)

            WebViewRepresentable(webView: web.webView)

            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "music.note").font(.title3).frame(width: 36, height: 36)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(web.currentTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(web.currentArtist.isEmpty ? "YouTube Music" : web.currentArtist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { web.skipToPreviousTrack() } label: { Image(systemName: "backward.end.fill") }.accessibilityLabel("เพลงก่อนหน้า")
                    Button { web.togglePlayback() } label: {
                        Image(systemName: web.isWebPlaying ? "pause.fill" : "play.fill").font(.title3)
                            .frame(width: 38, height: 38).background(Color.accentColor, in: Circle()).foregroundStyle(.white)
                    }.accessibilityLabel(web.isWebPlaying ? "หยุดชั่วคราว" : "เล่น")
                    Button { web.skipToNextTrack() } label: { Image(systemName: "forward.end.fill") }.accessibilityLabel("เพลงถัดไป")
                }
                HStack(spacing: 8) {
                    Text(clock(web.currentTime)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Slider(value: Binding(get: { isSeeking ? seekValue : web.currentTime }, set: { seekValue = $0; isSeeking = true }),
                           in: 0...max(web.duration, 1), onEditingChanged: { editing in
                               if !editing { web.seekWebPlayback(to: seekValue); isSeeking = false }
                           }).disabled(web.duration <= 0)
                    Text(clock(web.duration)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.caption)
                    Slider(value: Binding(get: { web.webVolume }, set: { web.setWebVolume($0) }), in: 0...1)
                    Text("\(Int(web.webVolume * 100))%").font(.caption2.monospacedDigit()).frame(width: 34, alignment: .trailing)
                    Button { showAudioPanel = true; web.refreshPlaybackState() } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("ตั้งค่า Mini Player")
                }
            }.padding(.horizontal, 12).padding(.vertical, 9).background(.ultraThinMaterial)

            HStack(spacing: 24) {
                Button { web.webView.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!web.canGoBack)
                Button { web.webView.goForward() } label: { Image(systemName: "chevron.right") }.disabled(!web.canGoForward)
                Button { web.webView.reload() } label: { Image(systemName: web.isLoading ? "xmark" : "arrow.clockwise") }
                Button { web.goHome() } label: { Image(systemName: "house") }
            }.padding(8).frame(maxWidth: .infinity).background(.ultraThinMaterial)
        }
        .onAppear {
            // หยุดเสียงของแอพชั่วคราว ไม่ให้ซ้อนกับเสียงจากเว็บ
            if player.engine.state == .playing {
                player.engine.pause()
                player.refreshNowPlaying()
            }
            web.loadHomeIfNeeded()
        }
        .sheet(isPresented: $showAudioPanel) {
            NavigationStack {
                Form {
                    Section("การเล่น YouTube Music") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("ตำแหน่งเพลง")
                                Spacer()
                                Text("\(clock(isSeeking ? seekValue : web.currentTime)) / \(clock(web.duration))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Slider(value: Binding(get: { isSeeking ? seekValue : web.currentTime }, set: { seekValue = $0; isSeeking = true }), in: 0...max(web.duration, 1), onEditingChanged: { editing in
                                if !editing { web.seekWebPlayback(to: seekValue); isSeeking = false }
                            })
                            .disabled(web.duration <= 0)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { Text("ระดับเสียงเว็บ"); Spacer(); Text("\(Int(web.webVolume * 100))%") }
                            Slider(value: Binding(get: { web.webVolume }, set: { web.setWebVolume($0) }), in: 0...1)
                        }
                    }
                    Section("DSP และข้อจำกัด") {
                        Label("เสียงจาก YouTube Music ยังไม่ผ่าน Audio Engine ของ EQApp", systemImage: "info.circle")
                        Text("Mini Player ปรับระดับเสียง, ตำแหน่งเล่น, เล่น/หยุด และข้ามเพลงได้ ส่วน Picture-in-Picture และการเล่นต่อเมื่อออกจากแอปขึ้นกับ YouTube, WebKit, iOS และบัญชีผู้ใช้ ไม่สามารถรับประกันหรือข้ามข้อจำกัดของ YouTube ได้ เสียงยังไม่ผ่าน EQ/Dynamics/Effects ของ EQApp เพราะ WKWebView ไม่เปิด PCM audio ให้แอปนำไปประมวลผล")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button { showAudioPanel = false; appState.selectedTab = .player } label: {
                            Label("เปิด DSP Player สำหรับไฟล์เพลงในเครื่อง", systemImage: "waveform")
                        }
                    }
                    Section("ClearView Web Protection") {
                        Label("ตัวกรองโดเมนโฆษณา/ติดตามภายนอก: \(appState.settings.webProtectionEnabled ? "เปิด" : "ปิด")", systemImage: "hand.raised")
                        Label("ซ่อนกล่อง/Overlay โฆษณาที่รู้จัก: \(appState.settings.youtubeCosmeticsEnabled ? "เปิด" : "ปิด")", systemImage: "rectangle.slash")
                        Text("ปรับใช้กฎที่เข้ากับ WKWebView โดยไม่บล็อก googlevideo หรือ media stream เพื่อป้องกันการทำให้วิดีโอเล่นไม่ได้ ไม่รับประกันการบล็อกโฆษณาวิดีโอที่ส่งจาก YouTube เอง")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("YouTube Audio")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("เสร็จ") { showAudioPanel = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .task {
            while !Task.isCancelled {
                web.refreshPlaybackState()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private func clock(_ value: Double) -> String {
    guard value.isFinite, value >= 0 else { return "0:00" }
    let seconds = Int(value)
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}
