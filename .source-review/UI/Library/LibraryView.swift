import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerViewModel

    private enum Section: String, CaseIterable, Identifiable {
        case library = "Library"
        case queue = "Queue"
        case online = "Online"
        case youtube = "YouTube Music"
        var id: String { rawValue }
    }

    @State private var section: Section = .library
    @State private var showFilePicker = false
    @State private var showMusicPicker = false
    @State private var searchText = ""
    @State private var libraryFilter: LibraryFilter = .all
    @State private var sortOrder: LibrarySort = .recentlyAdded

    private enum LibraryFilter: String, CaseIterable, Identifiable {
        case all = "ทั้งหมด"
        case favorites = "รายการโปรด"
        case recent = "เล่นล่าสุด"
        var id: String { rawValue }
    }

    private enum LibrarySort: String, CaseIterable, Identifiable {
        case recentlyAdded = "เพิ่มล่าสุด"
        case title = "ชื่อเพลง"
        case artist = "ศิลปิน"
        case duration = "ความยาว"
        var id: String { rawValue }
    }

    private var visibleTracks: [Track] {
        let base: [Track]
        switch libraryFilter {
        case .all: base = library.tracks
        case .favorites: base = library.tracks.filter { library.isFavorite($0) }
        case .recent: base = library.recentTracks
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty ? base : base.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.artist.localizedCaseInsensitiveContains(query)
        }
        switch sortOrder {
        case .recentlyAdded: return filtered
        case .title: return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return filtered.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .duration: return filtered.sorted { $0.duration < $1.duration }
        }
    }

    @ViewBuilder
    private var librarySectionContent: some View {
        switch section {
        case .library: libraryList
        case .queue: queueList
        case .online: OnlineView()
        case .youtube: Color.clear
        }
    }

    var body: some View {
        NavigationStack {
            libraryNavigationContent
        }
        .navigationTitle(section.rawValue)
        .searchable(text: $searchText, prompt: "ค้นหาชื่อเพลงหรือศิลปิน")
        .toolbar { libraryToolbar }
        .fileImporter(isPresented: $showFilePicker,
                      allowedContentTypes: DocumentPicker.supportedTypes,
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                // File Provider URLs are security-scoped. Open their scope while
                // still inside the fileImporter callback, before scheduling async work.
                let accessStates = urls.map { $0.startAccessingSecurityScopedResource() }
                Task { await library.importFiles(urls, securityScopeStates: accessStates) }
            case .failure(let error):
                library.lastError = "เปิดไฟล์จาก Files ไม่สำเร็จ: \(error.localizedDescription)"
            }
        }
        .alert("ผลการนำเข้าเพลง", isPresented: Binding(
            get: { library.lastError != nil },
            set: { if !$0 { library.lastError = nil } }
        )) {
            Button("ตกลง", role: .cancel) { library.lastError = nil }
        } message: {
            Text(library.lastError ?? "")
        }
        .sheet(isPresented: $showMusicPicker) {
            MusicLibraryPicker { items in library.importMusicItems(items) }
        }
        .overlay { libraryImportOverlay }
    }

    private var libraryNavigationContent: some View {
        VStack(spacing: 0) {
            Picker("มุมมอง", selection: $section) {
                ForEach(Section.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .top])

            ZStack {
                librarySectionContent
                // Keep WKWebView attached while other Library sections are shown.
                YouTubeWebTab()
                    .opacity(section == .youtube ? 1 : 0)
                    .allowsHitTesting(section == .youtube)
                    .accessibilityHidden(section != .youtube)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            switch section {
            case .library:
                HStack {
                    Menu {
                        SwiftUI.Section("แสดง") {
                            Picker("ตัวกรอง", selection: $libraryFilter) {
                                ForEach(LibraryFilter.allCases) { Text($0.rawValue).tag($0) }
                            }
                        }
                        SwiftUI.Section("เรียงตาม") {
                            Picker("เรียงตาม", selection: $sortOrder) {
                                ForEach(LibrarySort.allCases) { Text($0.rawValue).tag($0) }
                            }
                        }
                    } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                    .accessibilityLabel("ตัวกรองและเรียงเพลง")

                    Menu {
                        Button("ไฟล์จากแอพ Files", systemImage: "folder") { showFilePicker = true }
                        Button("คลังเพลงในเครื่อง", systemImage: "music.note.house") { showMusicPicker = true }
                    } label: { Image(systemName: "plus") }
                    .disabled(library.isImporting)
                    .accessibilityLabel("เพิ่มเพลง")
                }
            case .queue:
                EditButton()
            case .online, .youtube:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var libraryImportOverlay: some View {
        if library.isImporting {
            VStack(spacing: 10) {
                ProgressView()
                Text("กำลังคัดลอกและตรวจสอบไฟล์เพลง…")
                    .font(.footnote)
                Text("ไฟล์ขนาดใหญ่อาจใช้เวลาสักครู่ กรุณาอย่าปิดแอป")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: Library
    @ViewBuilder
    private var libraryList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { showFilePicker = true } label: {
                    Label("นำเข้าไฟล์เพลง", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .disabled(library.isImporting)
                .accessibilityIdentifier("library.import.files")
                Button { showMusicPicker = true } label: {
                    Image(systemName: "music.note.house").font(.headline)
                        .frame(width: 46, height: 44)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(library.isImporting)
                .accessibilityLabel("คลังเพลงในเครื่อง")
            }.padding(.horizontal).padding(.vertical, 10)

            if visibleTracks.isEmpty {
                emptyState(icon: libraryFilter == .favorites ? "heart" : "music.note.list",
                           title: libraryFilter == .favorites ? "ยังไม่มีรายการโปรด" : (libraryFilter == .recent ? "ยังไม่มีประวัติการเล่น" : "ไม่พบเพลง"),
                           message: "กดปุ่มนำเข้าไฟล์เพลงเพื่อเลือกเพลงจาก Files หรือเลือกจากคลังเพลงในเครื่อง")
            } else {
                List {
                    ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                        Button { player.play(tracks: visibleTracks, startAt: index) } label: {
                            TrackRow(track: track, isCurrent: player.engine.currentTrack?.id == track.id,
                                     isFavorite: library.isFavorite(track))
                        }.buttonStyle(.plain)
                         .contextMenu {
                            Button(library.isFavorite(track) ? "นำออกจากรายการโปรด" : "เพิ่มในรายการโปรด",
                                   systemImage: library.isFavorite(track) ? "heart.slash" : "heart") { library.toggleFavorite(track) }
                            Button("เล่นถัดไป", systemImage: "text.insert") { player.playNext(track) }
                            Button("เพิ่มในคิว", systemImage: "text.append") { player.enqueue(track) }
                            if let page = track.pageURL, track.isRemote { Link(destination: page) { Label("เปิดหน้าต้นทาง", systemImage: "safari") } }
                            if libraryFilter == .all {
                                Button("ลบออกจาก Library", systemImage: "trash", role: .destructive) {
                                    if let actualIndex = library.tracks.firstIndex(where: { $0.id == track.id }) { library.remove(at: IndexSet(integer: actualIndex)) }
                                }
                            }
                         }
                    }
                }.listStyle(.plain)
            }
        }
    }

    // MARK: Queue
    @ViewBuilder
    private var queueList: some View {
        if player.queue.isEmpty {
            emptyState(icon: "list.bullet",
                       title: "คิวว่าง",
                       message: "เลือกเพลงใน Library เพื่อเริ่มเล่น")
        } else {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { index, item in
                    Button {
                        player.startPlaying(at: index)
                    } label: {
                        TrackRow(track: item.track, isCurrent: index == player.currentIndex)
                    }
                    .buttonStyle(.plain)
                    .deleteDisabled(index == player.currentIndex)
                }
                .onDelete { player.removeFromQueue(at: $0) }
                .onMove { player.moveInQueue(from: $0, to: $1) }
            }
            .listStyle(.plain)
        }
    }

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 44)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TrackRow: View {
    let track: Track
    let isCurrent: Bool
    var isFavorite: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isCurrent ? "speaker.wave.2.fill" : (track.isRemote ? "icloud" : "music.note"))
                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                    .lineLimit(1)
                if !track.artist.isEmpty {
                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let license = track.license {
                Text(license).font(.caption2).foregroundStyle(.secondary)
            }
            if isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.pink)
            }
            Text(TimeFormat.clock(track.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
