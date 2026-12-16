import SwiftUI

/// ค้นหาหูฟังจากฐานข้อมูล AutoEq (MIT) แล้วนำค่าไปใช้กับ Parametric/Graphic EQ
struct AutoEqBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var parametric: ParametricEQNode
    @EnvironmentObject private var graphic: GraphicEQNode
    @EnvironmentObject private var presets: PresetStore
    @StateObject private var catalog = AutoEqCatalog()

    @State private var selected: AutoEqEntry?
    @State private var busy = false
    @State private var message: String?
    @State private var resetGraphicFirst = true

    var body: some View {
        NavigationStack {
            Group {
                switch catalog.phase {
                case .idle, .loading:
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("กำลังโหลดรายชื่อหูฟังจาก AutoEq…").font(.subheadline).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let reason):
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.orange)
                        Text("โหลดรายชื่อไม่สำเร็จ").font(.headline)
                        Text(reason).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("ลองใหม่") { Task { await catalog.load(forceRefresh: true) } }
                            .buttonStyle(.borderedProminent)
                    }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .ready:
                    list
                }
            }
            .navigationTitle("AutoEq ออนไลน์")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $catalog.query, prompt: "ค้นหารุ่นหูฟัง เช่น HD 650")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("ปิด") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await catalog.load(forceRefresh: true) } } label: {
                        Image(systemName: "arrow.clockwise")
                    }.accessibilityLabel("รีเฟรชรายชื่อ")
                }
            }
            .task { await catalog.load() }
            .confirmationDialog(selected?.name ?? "", isPresented: Binding(
                get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
                if let entry = selected {
                    Button("ใช้กับ Parametric EQ (แม่นที่สุด)") { Task { await applyParametric(entry) } }
                    Button("ใช้กับ Graphic EQ 10 แบนด์") { Task { await applyGraphic(entry, save: false) } }
                    Button("บันทึกเป็นพรีเซ็ต Graphic") { Task { await applyGraphic(entry, save: true) } }
                    Button("ยกเลิก", role: .cancel) {}
                }
            } message: {
                if let e = selected { Text("\(e.source) · \(e.form)") }
            }
            .alert("AutoEq", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("ตกลง", role: .cancel) {}
            } message: { Text(message ?? "") }
            .overlay { if busy { ProgressView().padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        }
    }

    private var list: some View {
        List {
            Section {
                Picker("ประเภท", selection: $catalog.formFilter) {
                    Text("ทั้งหมด").tag(String?.none)
                    ForEach(catalog.forms, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Picker("แหล่งวัด", selection: $catalog.sourceFilter) {
                    Text("ทั้งหมด").tag(String?.none)
                    ForEach(catalog.sources, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Toggle("รีเซ็ต Graphic EQ ก่อนใช้ Parametric", isOn: $resetGraphicFirst)
            } footer: {
                Text("ค่าจาก AutoEq ปรับหูฟังให้ใกล้เคียงเป้าหมาย (Harman ฯลฯ) ตามผลวัดของแต่ละแหล่ง ผลฟังจริงต่างกันตามการสวมใส่และหูแต่ละคน ข้อมูลเป็นของ jaakkopasanen/AutoEq (MIT)")
            }
            Section {
                if catalog.results.isEmpty {
                    ContentUnavailableView.search(text: catalog.query.isEmpty ? "กรอง" : catalog.query)
                } else {
                    ForEach(catalog.results) { entry in
                        Button { selected = entry } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name).foregroundStyle(.primary)
                                    Text("\(entry.source) · \(entry.form)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("ผลลัพธ์ \(catalog.results.count)\(catalog.results.count >= 500 ? "+" : "") รายการ")
            } footer: {
                Text("แตะรุ่นที่ต้องการ → เลือกใช้กับ Parametric (แม่น) หรือ Graphic 10 แบนด์ · ข้อมูลจาก jaakkopasanen/AutoEq (MIT)")
            }
        }
    }

    private func applyParametric(_ entry: AutoEqEntry) async {
        busy = true; defer { busy = false }
        do {
            let result = try await catalog.fetchParametric(entry)
            if resetGraphicFirst { graphic.resetFlat() }
            parametric.applyImportedBands(result.bands)
            graphic.setPreamp(db: result.preampDB)
            message = "ใช้ค่า \(entry.name) แล้ว: \(min(result.bands.count, BandConfig.maxBands)) แบนด์ · Preamp \(String(format: "%+.1f", result.preampDB)) dB"
        } catch {
            message = "โหลดไฟล์ Parametric ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    private func applyGraphic(_ entry: AutoEqEntry, save: Bool) async {
        busy = true; defer { busy = false }
        do {
            let text = try await catalog.fetchGraphicText(entry)
            if save {
                if let preset = presets.addAutoEqGraphic(text: text, name: entry.name) {
                    graphic.applyPreset(preset)
                    message = "บันทึกพรีเซ็ต “\(preset.name)” และใช้งานแล้ว"
                } else { message = presets.lastError }
            } else if let parsed = AutoEqParser.graphicGains(from: text) {
                graphic.applyPreset(Preset(name: "AutoEq · \(entry.name)", preampDB: parsed.preamp, bandGains: parsed.gains))
                message = "ใช้ค่า \(entry.name) กับ Graphic EQ แล้ว (ประมาณค่าเป็น 10 แบนด์)"
            } else {
                message = "ไฟล์ GraphicEQ ไม่ถูกต้อง"
            }
        } catch {
            message = "โหลดไฟล์ Graphic ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }
}
