from pathlib import Path

GROUP = "group.com.eqapp.player.taeiiz"
EXTENSION_BUNDLE = "com.eqapp.player.taeiiz.ShareExtension"

# App Group entitlements shared by the containing app and the share extension.
Path("EQApp.entitlements").write_text("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.application-groups</key><array><string>""" + GROUP + """</string></array></dict></plist>
""")
Path("ShareExtension").mkdir(exist_ok=True)
Path("ShareExtension/ShareExtension.entitlements").write_text("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.application-groups</key><array><string>""" + GROUP + """</string></array></dict></plist>
""")
Path("ShareExtension/Info.plist").write_text("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDisplayName</key><string>EQApp</string>
<key>CFBundleShortVersionString</key><string>3.0</string>
<key>CFBundleVersion</key><string>30</string>
<key>NSExtension</key><dict>
  <key>NSExtensionAttributes</key><dict>
    <key>NSExtensionActivationRule</key><dict>
      <key>NSExtensionActivationSupportsWebURLWithMaxCount</key><integer>1</integer>
      <key>NSExtensionActivationSupportsText</key><true/>
    </dict>
  </dict>
  <key>NSExtensionPointIdentifier</key><string>com.apple.share-services</string>
  <key>NSExtensionPrincipalClass</key><string>$(PRODUCT_MODULE_NAME).ShareViewController</string>
</dict>
</dict></plist>
""")

Path("ShareExtension/ShareViewController.swift").write_text(r'''import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let groupID = "group.com.eqapp.player.taeiiz"
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private var receivedURL: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        titleLabel.text = "ส่งลิงก์ไปยัง EQApp"
        titleLabel.font = .boldSystemFont(ofSize: 20)
        titleLabel.textAlignment = .center
        detailLabel.text = "กำลังอ่านลิงก์ที่แชร์…"
        detailLabel.font = .systemFont(ofSize: 15)
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0
        let done = UIButton(type: .system)
        done.setTitle("เสร็จสิ้น", for: .normal)
        done.titleLabel?.font = .boldSystemFont(ofSize: 17)
        done.addTarget(self, action: #selector(finish), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, done])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        readSharedURL()
    }

    private func readSharedURL() {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                || $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        }) else {
            detailLabel.text = "ไม่พบลิงก์ในรายการแชร์"
            return
        }
        let type = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
            ? UTType.url.identifier : UTType.plainText.identifier
        provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] item, error in
            let candidate: URL?
            if let url = item as? URL {
                candidate = url
            } else if let text = item as? String {
                candidate = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
            } else if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                candidate = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                candidate = nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard error == nil, let url = candidate,
                      let scheme = url.scheme?.lowercased(), scheme == "https",
                      let host = url.host?.lowercased(),
                      ["youtube.com", "www.youtube.com", "m.youtube.com",
                       "music.youtube.com", "youtu.be"].contains(host) else {
                    self.detailLabel.text = "ลิงก์นี้ไม่ใช่ URL ของ YouTube ที่รองรับ"
                    return
                }
                self.receivedURL = url
                self.detailLabel.text = "รับลิงก์สำเร็จแล้ว เปิด EQApp เพื่อดำเนินการต่อ"
            }
        }
    }

    @objc private func finish() {
        guard let url = receivedURL,
              let defaults = UserDefaults(suiteName: groupID) else {
            extensionContext?.completeRequest(returningItems: nil)
            return
        }
        var pending = defaults.stringArray(forKey: "pendingYouTubeShareURLs") ?? []
        pending.append(url.absoluteString)
        defaults.set(pending, forKey: "pendingYouTubeShareURLs")
        defaults.synchronize()
        extensionContext?.completeRequest(returningItems: nil)
    }
}
''')

project = Path("project.yml")
s = project.read_text()
s = s.replace(
'''    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.eqapp.player.taeiiz
        TARGETED_DEVICE_FAMILY: "1"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
''',
'''    dependencies:
      - target: EQAppShareExtension
        embed: true
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.eqapp.player.taeiiz
        CODE_SIGN_ENTITLEMENTS: EQApp.entitlements
        TARGETED_DEVICE_FAMILY: "1"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
  EQAppShareExtension:
    type: app-extension
    platform: iOS
    sources:
      - ShareExtension
    info:
      path: ShareExtension/Info.plist
      properties:
        CFBundleDisplayName: EQApp
        CFBundleShortVersionString: "3.0"
        CFBundleVersion: "30"
        NSExtension:
          NSExtensionAttributes:
            NSExtensionActivationRule:
              NSExtensionActivationSupportsWebURLWithMaxCount: 1
              NSExtensionActivationSupportsText: true
          NSExtensionPointIdentifier: com.apple.share-services
          NSExtensionPrincipalClass: $(PRODUCT_MODULE_NAME).ShareViewController
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.eqapp.player.taeiiz.ShareExtension
        CODE_SIGN_ENTITLEMENTS: ShareExtension/ShareExtension.entitlements
        TARGETED_DEVICE_FAMILY: "1"
        SKIP_INSTALL: YES
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_CFBundleDisplayName: EQApp
        INFOPLIST_KEY_CFBundleShortVersionString: "3.0"
        INFOPLIST_KEY_CFBundleVersion: "30"
        MARKETING_VERSION: "3.0"
        CURRENT_PROJECT_VERSION: "30"
        APPLICATION_EXTENSION_API_ONLY: YES
''')
if "EQAppShareExtension:" not in s:
    raise SystemExit("Could not add Share Extension target to project.yml")
project.write_text(s)

# Allow the app to consume links delivered by the share extension.
app_state = Path("App/AppState.swift")
s = app_state.read_text()
anchor = "    @Published var selectedTab: AppTab = .library"
if anchor not in s:
    raise SystemExit("AppState selectedTab anchor not found")
s = s.replace(anchor, anchor + '''
    @Published var incomingSharedURL: URL?

    func consumeSharedYouTubeLinks() {
        guard let defaults = UserDefaults(suiteName: "''' + GROUP + '''") else { return }
        var pending = defaults.stringArray(forKey: "pendingYouTubeShareURLs") ?? []
        guard !pending.isEmpty else { return }
        let next = pending.removeFirst()
        defaults.set(pending, forKey: "pendingYouTubeShareURLs")
        defaults.synchronize()
        if let url = URL(string: next) { incomingSharedURL = url }
    }
''', 1)
app_state.write_text(s)

# Check the shared inbox when the app returns to the foreground.
root = Path("UI/Common/RootTabView.swift")
s = root.read_text()
if "import UIKit" not in s:
    s = s.replace("import SwiftUI", "import SwiftUI\nimport UIKit", 1)
anchor = "        .frame(maxWidth: .infinity, maxHeight: .infinity)\n        .tint(.cyan)"
if anchor not in s:
    raise SystemExit("RootTabView lifecycle anchor not found")
s = s.replace(anchor, '''        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { appState.consumeSharedYouTubeLinks() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            appState.consumeSharedYouTubeLinks()
        }
        .tint(.cyan)''', 1)
root.write_text(s)

# Add a dedicated download destination for incoming shared links.
library = Path("UI/Library/LibraryView.swift")
s = library.read_text()
s = s.replace(
    "    @EnvironmentObject private var player: PlayerViewModel",
    "    @EnvironmentObject private var player: PlayerViewModel\n    @EnvironmentObject private var appState: AppState",
    1)
s = s.replace(
'''        case youtube = "YouTube Music"
        var id: String { rawValue }''',
'''        case youtube = "YouTube Music"
        case downloads = "ดาวน์โหลด"
        var id: String { rawValue }''', 1)
s = s.replace(
'''        case .youtube: Color.clear
        }''',
'''        case .youtube: Color.clear
        case .downloads: DownloadLinkView(initialURL: appState.incomingSharedURL)
        }''', 1)
s = s.replace(
'''        .overlay { libraryImportOverlay }
        .confirmationDialog("ได้รับลิงก์ YouTube แล้ว", isPresented: Binding(
            get: { appState.incomingSharedURL != nil },
            set: { if !$0 { appState.incomingSharedURL = nil } }
        )) {
            Button("เปิดในแท็บ YouTube") {
                appState.selectedTab = .library
                if let url = appState.incomingSharedURL {
                    section = .youtube
                    web.loadSharedURL(url)
                }
                appState.incomingSharedURL = nil
            }
            Button("ไว้ภายหลัง", role: .cancel) { appState.incomingSharedURL = nil }
        } message: {
            Text("ลิงก์ถูกส่งจากเมนูแชร์แล้ว การดาวน์โหลดเสียงจะทำได้เฉพาะแหล่งที่อนุญาตให้ดาวน์โหลด")
        }''',
'''        .overlay { libraryImportOverlay }
        .onChange(of: appState.incomingSharedURL) { url in
            if url != nil {
                appState.selectedTab = .library
                section = .downloads
            }
        }''', 1)
library.write_text(s)

# Keep the Library toolbar switch exhaustive for the new Downloads section.
s = library.read_text()
s = s.replace("            case .online, .youtube:\\n                EmptyView()", "            case .online, .youtube, .downloads:\\n                EmptyView()", 1)
# The packaged LibraryView can differ slightly from source-review indentation.
# Guarantee the toolbar switch handles the Downloads enum case before Xcode compiles.
if "case .online, .youtube, .downloads:" not in s:
    lines = s.splitlines()
    for index, line in enumerate(lines):
        if "case .online, .youtube:" in line and index + 1 < len(lines) and "EmptyView()" in lines[index + 1]:
            lines[index] = line.replace("case .online, .youtube:", "case .online, .youtube, .downloads:")
            break
    else:
        raise SystemExit("LibraryView toolbar switch is missing Downloads case and could not be patched")
    s = "\n".join(lines) + "\n"
library.write_text(s)

# Download screen accepts the shared URL and downloads authorized direct audio files.
downloadView = Path("UI/Library/DownloadLinkView.swift")
downloadView.write_text(r'''import SwiftUI

struct DownloadLinkView: View {
    let initialURL: URL?
    @EnvironmentObject private var player: PlayerViewModel
    @State private var linkText = ""
    @State private var message: String?
    @State private var isYouTubeLink = false

    var body: some View {
        Form {
            Section("ลิงก์ที่แชร์มา") {
                TextField("วางลิงก์ไฟล์เสียง https://…", text: $linkText, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                if isYouTubeLink {
                    Label("ลิงก์ YouTube เป็นหน้าวิดีโอ ไม่ใช่ไฟล์เสียงโดยตรง", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    Text("ระบบรับลิงก์และพามาหน้านี้ได้แล้ว แต่การแชร์ URL อย่างเดียวไม่สามารถดาวน์โหลดเสียงจาก YouTube ได้ ต้องใช้ไฟล์เสียงหรือลิงก์ดาวน์โหลดที่เจ้าของเนื้อหาอนุญาต")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    downloadAndPlay()
                } label: {
                    Label("ดาวน์โหลดและเล่นผ่าน EQ", systemImage: "arrow.down.circle.fill")
                }
                .disabled(linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isYouTubeLink)
            }

            if let message {
                Section("สถานะ") { Text(message).font(.footnote) }
            }

            Section {
                Text("รองรับลิงก์ไฟล์เสียงตรง เช่น MP3, M4A, AAC, WAV และ FLAC จากแหล่งที่อนุญาตให้ดาวน์โหลด ไฟล์จะถูกเก็บในแคชของแอป")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { updateIncomingURL() }
        .onChange(of: initialURL) { _ in updateIncomingURL() }
        .onChange(of: linkText) { _ in validateYouTubeLink() }
    }

    private func updateIncomingURL() {
        if let initialURL { linkText = initialURL.absoluteString }
        validateYouTubeLink()
    }

    private func validateYouTubeLink() {
        guard let url = URL(string: linkText.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.lowercased() else {
            isYouTubeLink = false
            return
        }
        isYouTubeLink = ["youtube.com", "www.youtube.com", "m.youtube.com",
                         "music.youtube.com", "youtu.be"].contains(host)
    }

    private func downloadAndPlay() {
        do {
            let track = try DirectURLSource.makeTrack(from: linkText)
            message = "เริ่มดาวน์โหลดเพลงลงแคชของแอปแล้ว เมื่อดาวน์โหลดและตรวจสอบไฟล์เสร็จจะเริ่มเล่นผ่าน EQ"
            player.play(tracks: [track], startAt: 0)
        } catch {
            message = error.localizedDescription
        }
    }
}
''')

print("EQApp YouTube Share Extension patch applied")
