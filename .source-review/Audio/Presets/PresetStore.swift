import Foundation

/// จัดการพรีเซ็ตของผู้ใช้: บันทึก/ลบ/เปลี่ยนชื่อ/นำเข้า (เก็บ JSON ใน Application Support)
@MainActor
final class PresetStore: ObservableObject {
    @Published private(set) var userPresets: [Preset] = []
    @Published var lastError: String?

    let builtInPresets = Preset.builtIn

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("presets.json")
        }
        load()
    }

    // MARK: - Actions

    /// บันทึกค่า EQ ปัจจุบันเป็นพรีเซ็ตใหม่
    @discardableResult
    func saveNew(name: String, from eq: GraphicEQNode) -> Preset {
        let finalName = uniqueName(name)
        let preset = eq.currentPreset(named: finalName).sanitized()
        userPresets.append(preset)
        persist()
        return preset
    }

    func delete(at offsets: IndexSet) {
        userPresets.remove(atOffsets: offsets)
        persist()
    }

    func delete(_ preset: Preset) {
        userPresets.removeAll { $0.id == preset.id }
        persist()
    }

    func rename(_ preset: Preset, to newName: String) {
        guard let index = userPresets.firstIndex(where: { $0.id == preset.id }) else { return }
        userPresets[index].name = uniqueName(newName, excluding: preset.id)
        persist()
    }

    /// นำเข้าจากไฟล์ JSON (preset เดียว หรือ array)
    func importPreset(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            let imported: [Preset]
            if let single = try? decoder.decode(Preset.self, from: data) {
                imported = [single]
            } else {
                imported = try decoder.decode([Preset].self, from: data)
            }
            for item in imported {
                var p = item.sanitized()
                p.id = UUID()
                p.isBuiltIn = false
                p.name = uniqueName(p.name)
                userPresets.append(p)
            }
            persist()
        } catch {
            lastError = "นำเข้าพรีเซ็ตไม่ได้: ไฟล์ไม่ถูกต้อง"
        }
    }


    /// นำเข้า AutoEq GraphicEQ text output (frequency/gain pairs) แล้วแปลงเป็น 10-band EQ ของ EQApp
    func importAutoEqGraphicEQ(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            addAutoEqGraphic(text: content, name: url.deletingPathExtension().lastPathComponent)
        } catch {
            lastError = "อ่านไฟล์ AutoEq ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    /// สร้างพรีเซ็ต Graphic 10 แบนด์จากข้อความ GraphicEQ ของ AutoEq (ไฟล์หรือดาวน์โหลดออนไลน์)
    @discardableResult
    func addAutoEqGraphic(text: String, name: String) -> Preset? {
        guard let parsed = AutoEqParser.graphicGains(from: text) else {
            lastError = "ไม่พบข้อมูล GraphicEQ: ในไฟล์ AutoEq — ต้องเป็นไฟล์ GraphicEQ text output"
            return nil
        }
        let preset = Preset(name: uniqueName("AutoEq · \(name)"), preampDB: parsed.preamp,
                            bandGains: parsed.gains).sanitized()
        userPresets.append(preset)
        persist()
        return preset
    }

    // MARK: - Helpers

    /// กันชื่อซ้ำ: "My EQ" → "My EQ 2"
    private func uniqueName(_ raw: String, excluding id: UUID? = nil) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Preset" : String(trimmed.prefix(60))
        let taken = Set((builtInPresets + userPresets).filter { $0.id != id }.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var n = 2
        while taken.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Preset].self, from: data) else { return }
        userPresets = decoded.map { var p = $0.sanitized(); p.isBuiltIn = false; return p }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(userPresets).write(to: fileURL, options: .atomic)
        } catch {
            lastError = "บันทึกพรีเซ็ตไม่สำเร็จ: \(error.localizedDescription)"
        }
    }
}
