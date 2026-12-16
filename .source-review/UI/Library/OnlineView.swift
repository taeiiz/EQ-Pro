import SwiftUI

/// ค้นหา/เล่นเพลงออนไลน์จากแหล่งที่มี API ถูกต้อง + วางลิงก์เสียงตรง
/// ทุกเพลงถูกดาวน์โหลดลงแคชแล้วเล่นผ่าน engine เพื่อให้ผ่าน EQ ครบทุกโหนด
struct OnlineView: View {
    private enum Provider: String, CaseIterable, Identifiable {
        case internetArchive = "Internet Archive"
        case jamendo = "Jamendo"
        case audius = "Audius"
        case ccmixter = "ccMixter"
        case freesound = "Freesound"
        var id: String { rawValue }
    }

    @EnvironmentObject private var online: OnlineServices
    @EnvironmentObject private var player: PlayerViewModel
    @EnvironmentObject private var library: LibraryStore

    @State private var provider: Provider = .internetArchive
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var isLoading = false
    @State private var message: String?
    @State private var openOnly = true
    @State private var directText = ""
    @State private var clientIDText = ""
    @State private var freesoundTokenText = ""
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        List {
            directSection
            Section("ค้นหาแหล่งออนไลน์") {
                Picker("แหล่ง", selection: $provider) {
                    ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .onChange(of: provider) { _ in results = []; message = nil }

                if provider == .jamendo && online.jamendoCredentials.clientID.isEmpty {
                    jamendoSetup
                } else if provider == .freesound && online.freesoundCredentials.value.isEmpty {
                    freesoundSetup
                } else {
                    HStack {
                        TextField("ค้นหาเพลง/ศิลปิน/ชื่ออัลบั้ม", text: $query)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .onSubmit(search)
                        Button("ค้นหา", action: search).buttonStyle(.bordered)
                            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if provider == .internetArchive {
                        Toggle("เฉพาะเนื้อหาที่ระบุสิทธิ์เปิด (CC / Public Domain)", isOn: $openOnly)
                            .font(.footnote)
                    }
                }
            }

            if isLoading { HStack { ProgressView(); Text("กำลังค้นหา…") } }
            if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }

            if !results.isEmpty {
                Section("ผลการค้นหา") {
                    ForEach(results) { track in
                        if track.isCollection == true {
                            NavigationLink {
                                CollectionView(collection: track, source: online.internetArchive)
                            } label: { OnlineRow(track: track) }
                        } else {
                            Button {
                                let playable = results.filter { $0.isCollection != true }
                                if let i = playable.firstIndex(where: { $0.id == track.id }) {
                                    player.play(tracks: playable, startAt: i)
                                }
                            } label: { OnlineRow(track: track) }
                            .buttonStyle(.plain)
                            .contextMenu { trackMenu(track) }
                        }
                    }
                }
                Section { attribution }
            }
        }
        .listStyle(.insetGrouped)
        .onAppear {
            clientIDText = online.jamendoCredentials.clientID
            freesoundTokenText = online.freesoundCredentials.value
        }
    }

    // MARK: - ลิงก์เสียงตรง

    private var directSection: some View {
        Section("วางลิงก์เสียงตรง (https)") {
            TextField("https://…/song.mp3", text: $directText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                Button("เล่น") {
                    if let track = makeDirectTrack() { player.play(tracks: [track], startAt: 0) }
                }
                Button("เพิ่มลง Library") {
                    if let track = makeDirectTrack() {
                        library.add(track)
                        message = "เพิ่มลง Library แล้ว"
                    }
                }
            }
            .buttonStyle(.bordered)
            .disabled(directText.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("ใช้เฉพาะไฟล์ที่คุณมีสิทธิ์ใช้งาน · รองรับ mp3/m4a/aac/wav/flac/aiff · ไม่รองรับสตรีม .m3u8")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func makeDirectTrack() -> Track? {
        do {
            return try DirectURLSource.makeTrack(from: directText)
        } catch {
            player.errorMessage = error.localizedDescription
            return nil
        }
    }

    // MARK: - Jamendo

    private var jamendoSetup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Jamendo ต้องใช้ client_id ของคุณเอง (สมัครฟรีที่ developer.jamendo.com) · ฟรีสำหรับการใช้งานที่ไม่ใช่เชิงพาณิชย์")
                .font(.footnote)
            if let url = URL(string: "https://developer.jamendo.com") {
                Link("เปิด developer.jamendo.com", destination: url).font(.footnote)
            }
            TextField("client_id", text: $clientIDText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("บันทึก") {
                online.jamendoCredentials.clientID = clientIDText
                message = nil
            }
            .buttonStyle(.bordered)
            .disabled(clientIDText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var freesoundSetup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Freesound ต้องใช้ API token ของคุณเอง (สมัครฟรีที่ freesound.org/apiv2/apply) · แต่ละเสียงมีใบอนุญาตของตัวเอง")
                .font(.footnote)
            if let url = URL(string: "https://freesound.org/apiv2/apply") {
                Link("ขอ API token", destination: url).font(.footnote)
            }
            TextField("API token", text: $freesoundTokenText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("บันทึก") {
                online.freesoundCredentials.value = freesoundTokenText
                message = nil
            }
            .buttonStyle(.bordered)
            .disabled(freesoundTokenText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // MARK: - ค้นหา

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchTask?.cancel()
        isLoading = true
        message = nil
        let selected = provider
        let openOnly = openOnly
        searchTask = Task {
            defer { isLoading = false }
            do {
                let found: [Track]
                switch selected {
                case .internetArchive:
                    online.internetArchive.openLicenseOnly = openOnly
                    found = try await online.internetArchive.search(query: text)
                case .jamendo:
                    found = try await online.jamendo.search(query: text)
                case .audius:
                    found = try await online.audius.search(query: text)
                case .ccmixter:
                    found = try await online.ccmixter.search(query: text)
                case .freesound:
                    found = try await online.freesound.search(query: text)
                }
                if Task.isCancelled { return }
                results = found
                if found.isEmpty { message = "ไม่พบผลลัพธ์" }
            } catch {
                if Task.isCancelled { return }
                results = []
                message = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func trackMenu(_ track: Track) -> some View {
        Button("เพิ่มลง Library", systemImage: "plus") { library.add(track) }
        Button("เพิ่มในคิว", systemImage: "text.append") { player.enqueue(track) }
        if let page = track.pageURL { Link(destination: page) { Label("เปิดหน้าต้นทาง", systemImage: "safari") } }
    }

    private var attribution: some View {
        Text("เนื้อหามีสัญญาอนุญาตของตัวเอง (เช่น Creative Commons) โปรดให้เครดิตผู้สร้างและปฏิบัติตามเงื่อนไขของใบอนุญาตแต่ละรายการ · เพลงจาก Jamendo/Audius ที่ไม่อนุญาตให้เก็บไฟล์จะเป็นไฟล์ชั่วคราวระหว่างเล่นเท่านั้น · เพลง Audius แสดงลิงก์หน้าต้นทางผ่านเมนูกดค้าง")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct OnlineRow: View {
    let track: Track

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: track.isCollection == true ? "square.stack" : "music.note")
                .foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).lineLimit(1)
                if !track.artist.isEmpty {
                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let license = track.license {
                Text(license)
                    .font(.caption2)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.2), in: Capsule())
            }
        }
        .contentShape(Rectangle())
    }
}

/// เนื้อหาในอัลบั้ม/รายการของ Internet Archive
struct CollectionView: View {
    let collection: Track
    let source: InternetArchiveSource
    @EnvironmentObject private var player: PlayerViewModel
    @EnvironmentObject private var library: LibraryStore

    @State private var tracks: [Track] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        List {
            if isLoading { HStack { ProgressView(); Text("กำลังโหลดรายการเพลง…") } }
            if let errorText { Text(errorText).foregroundStyle(.secondary) }
            if !tracks.isEmpty {
                Section {
                    Button("เล่นทั้งหมด", systemImage: "play.fill") { player.play(tracks: tracks, startAt: 0) }
                    Button("เพิ่มทั้งหมดลง Library", systemImage: "plus") { tracks.forEach { library.add($0) } }
                }
                Section {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        Button { player.play(tracks: tracks, startAt: index) } label: { OnlineRow(track: track) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("เพิ่มลง Library", systemImage: "plus") { library.add(track) }
                                Button("เพิ่มในคิว", systemImage: "text.append") { player.enqueue(track) }
                            }
                    }
                }
            }
            if let page = collection.pageURL {
                Section { Link("เปิดหน้า \(collection.title) บน archive.org", destination: page) }
            }
        }
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { tracks = try await source.children(of: collection) } catch { errorText = error.localizedDescription }
            isLoading = false
        }
    }
}
