import SwiftUI
import UniformTypeIdentifiers

struct PresetsView: View {
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var presets: PresetStore
    @EnvironmentObject private var effects: EffectsNode

    @State private var showImporter = false
    @State private var showAutoEqImporter = false
    @State private var showAutoEqBrowser = false
    @State private var showSaveAlert = false
    @State private var newName = ""
    @State private var renameTarget: Preset?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("พรีเซ็ตสำเร็จรูป") {
                    ForEach(presets.builtInPresets) { row($0) }
                }
                Section("พรีเซ็ตของฉัน") {
                    if presets.userPresets.isEmpty {
                        Text("ยังไม่มี — บันทึกค่า EQ ปัจจุบันด้วยปุ่ม + ด้านบน")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(presets.userPresets) { row($0) }
                            .onDelete { presets.delete(at: $0) }
                    }
                }
            }
            .navigationTitle("Presets")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        Button("นำเข้า EQApp JSON", systemImage: "doc.text") { showImporter = true }
                        Button("ค้นหา AutoEq ออนไลน์", systemImage: "magnifyingglass") { showAutoEqBrowser = true }
                        Button("นำเข้า AutoEq GraphicEQ (.txt)", systemImage: "waveform.path") { showAutoEqImporter = true }
                    } label: { Image(systemName: "square.and.arrow.down.on.square") }
                    .accessibilityLabel("นำเข้าพรีเซ็ต")

                    Button {
                        newName = ""
                        showSaveAlert = true
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("บันทึกค่า EQ ปัจจุบันเป็นพรีเซ็ต")
                }
            }
            .sheet(isPresented: $showAutoEqBrowser) { AutoEqBrowserView() }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.json],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    presets.importPreset(from: url)
                }
            }
            .fileImporter(isPresented: $showAutoEqImporter,
                          allowedContentTypes: [.plainText, .text],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    presets.importAutoEqGraphicEQ(from: url)
                }
            }
            .alert("บันทึกเป็นพรีเซ็ต", isPresented: $showSaveAlert) {
                TextField("ชื่อพรีเซ็ต", text: $newName)
                Button("บันทึก") {
                    let saved = presets.saveNew(name: newName, from: eq)
                    eq.markActivePreset(named: saved.name)
                }
                Button("ยกเลิก", role: .cancel) {}
            }
        }
        .alert("เปลี่ยนชื่อพรีเซ็ต",
               isPresented: Binding(get: { renameTarget != nil },
                                    set: { if !$0 { renameTarget = nil } })) {
            TextField("ชื่อใหม่", text: $renameText)
            Button("ตกลง") {
                if let target = renameTarget {
                    let wasActive = eq.activePresetName == target.name
                    presets.rename(target, to: renameText)
                    if wasActive,
                       let updated = presets.userPresets.first(where: { $0.id == target.id }) {
                        eq.markActivePreset(named: updated.name)
                    }
                }
                renameTarget = nil
            }
            Button("ยกเลิก", role: .cancel) { renameTarget = nil }
        }
        .alert("เกิดข้อผิดพลาด",
               isPresented: Binding(get: { presets.lastError != nil },
                                    set: { if !$0 { presets.lastError = nil } })) {
            Button("ตกลง", role: .cancel) {}
        } message: {
            Text(presets.lastError ?? "")
        }
    }

    private func row(_ preset: Preset) -> some View {
        Button {
            eq.applyPreset(preset)
            effects.apply(preset: preset)
        } label: {
            HStack {
                Text(preset.name)
                Spacer()
                if eq.activePresetName == preset.name {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            ShareLink(item: PresetFile(preset: preset), preview: SharePreview(preset.name)) {
                Label("แชร์เป็นไฟล์ JSON", systemImage: "square.and.arrow.up")
            }
            if !preset.isBuiltIn {
                Button {
                    renameText = preset.name
                    renameTarget = preset
                } label: { Label("เปลี่ยนชื่อ", systemImage: "pencil") }
                Button(role: .destructive) {
                    presets.delete(preset)
                } label: { Label("ลบ", systemImage: "trash") }
            }
        }
    }
}
