from pathlib import Path

def replace_once(path: str, old: str, new: str, label: str) -> None:
    file = Path(path)
    if not file.is_file():
        raise SystemExit(f"{label}: missing file {path}")
    source = file.read_text(encoding="utf-8")
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected exactly one anchor in {path}, found {count}")
    file.write_text(source.replace(old, new, 1), encoding="utf-8")

# A full stereo preset is separate from the legacy mono Preset model so older
# user presets and imported AutoEQ data remain backward compatible.
replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "struct EQSnapshot: Codable {",
    """struct GraphicEQHistoryState {
    var bandCount: Int
    var gainsA: [Float]
    var gainsB: [Float]
    var mutedA: [Bool]
    var mutedB: [Bool]
    var preampDB: Float
    var isBypassed: Bool
    var activePresetName: String?
    var selectedBank: EQBank
}

struct EQSnapshot: Codable {""",
    "Full stereo EQ history state"
)

replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "private var undoStack: [Preset] = []",
    "private var undoStack: [GraphicEQHistoryState] = []",
    "Stereo undo stack"
)
replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "private var redoStack: [Preset] = []",
    "private var redoStack: [GraphicEQHistoryState] = []",
    "Stereo redo stack"
)

replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    """    func undo() {
        guard let p = undoStack.popLast() else { return }
        redoStack.append(currentPreset(named: activePresetName ?? "Custom"))
        applyPresetNoHistory(p)
    }
    func redo() {
        guard let p = redoStack.popLast() else { return }
        undoStack.append(currentPreset(named: activePresetName ?? "Custom"))
        applyPresetNoHistory(p)
    }
    private func applyPresetNoHistory(_ p: Preset) {
        let old = selectedBank
        let clean = p.sanitized()
        var out = Array(repeating: Float(0), count: 60)
        for i in 0..<bandCount {
            let x = Double(i) * 9 / Double(max(1, bandCount - 1))
            let lo = Int(x), hi = min(9, lo + 1), t = Float(x - Double(lo))
            out[i] = clean.bandGains[lo] * (1 - t) + clean.bandGains[hi] * t
        }
        if old == .a { gainsA = out } else { gainsB = out }
        preampDB = clean.preampDB
        activePresetName = p.name
        configureBands()
        save()
    }
    private func recordUndo() {
        guard Date().timeIntervalSince(lastHistoryCapture) > 0.6 else { return }
        lastHistoryCapture = Date()
        undoStack.append(currentPreset(named: activePresetName ?? "Custom"))
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }""",
    """    private func captureHistoryState() -> GraphicEQHistoryState {
        GraphicEQHistoryState(
            bandCount: bandCount, gainsA: gainsA, gainsB: gainsB,
            mutedA: mutedA, mutedB: mutedB, preampDB: preampDB,
            isBypassed: isBypassed, activePresetName: activePresetName,
            selectedBank: selectedBank
        )
    }

    private func applyHistoryState(_ state: GraphicEQHistoryState) {
        bandCount = counts.contains(state.bandCount) ? state.bandCount : 30
        gainsA = state.gainsA
        gainsB = state.gainsB
        mutedA = state.mutedA
        mutedB = state.mutedB
        preampDB = state.preampDB
        isBypassed = state.isBypassed
        activePresetName = state.activePresetName
        selectedBank = state.selectedBank
        configureBands()
        save()
    }

    func undo() {
        guard let state = undoStack.popLast() else { return }
        redoStack.append(captureHistoryState())
        applyHistoryState(state)
    }

    func redo() {
        guard let state = redoStack.popLast() else { return }
        undoStack.append(captureHistoryState())
        applyHistoryState(state)
    }

    private func recordUndo() {
        guard Date().timeIntervalSince(lastHistoryCapture) > 0.6 else { return }
        lastHistoryCapture = Date()
        undoStack.append(captureHistoryState())
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }""",
    "Stereo-aware undo and redo"
)

replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "struct EQSnapshot: Codable {",
    """struct StereoGraphicEQPreset: Codable {
    var schemaVersion: Int
    var name: String
    var bandCount: Int
    var gainsL: [Float]
    var gainsR: [Float]
    var mutedL: [Bool]
    var mutedR: [Bool]
    var preampDB: Float
    var isBypassed: Bool
}

struct EQSnapshot: Codable {""",
    "Stereo preset schema"
)

replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    """    func setBypassed(_ value: Bool) {
        isBypassed = value""",
    """    func setBypassed(_ value: Bool) {
        guard isBypassed != value else { return }
        recordUndo()
        isBypassed = value""",
    "Bypass participates in stereo undo history"
)

replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "    private func recordUndo() {",
    """    func exportStereoPreset(named name: String) throws -> Data {
        let preset = StereoGraphicEQPreset(
            schemaVersion: 1,
            name: String(name.prefix(64)),
            bandCount: bandCount,
            gainsL: Array(gainsA.prefix(bandCount)),
            gainsR: Array(gainsB.prefix(bandCount)),
            mutedL: Array(mutedA.prefix(bandCount)),
            mutedR: Array(mutedB.prefix(bandCount)),
            preampDB: preampDB,
            isBypassed: isBypassed
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(preset)
    }

    func importStereoPreset(from data: Data) throws {
        let preset = try JSONDecoder().decode(StereoGraphicEQPreset.self, from: data)
        let allowedCounts = [5, 7, 10, 15, 30, 35, 45, 60]
        guard preset.schemaVersion == 1,
              allowedCounts.contains(preset.bandCount),
              preset.gainsL.count == preset.bandCount,
              preset.gainsR.count == preset.bandCount,
              preset.mutedL.count == preset.bandCount,
              preset.mutedR.count == preset.bandCount,
              preset.gainsL.allSatisfy(\.isFinite),
              preset.gainsR.allSatisfy(\.isFinite),
              preset.preampDB.isFinite else {
            throw NSError(domain: "EQApp.StereoPreset", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "ไฟล์ Stereo Preset ไม่ถูกต้องหรือไม่รองรับ"])
        }

        recordUndo()
        bandCount = preset.bandCount
        gainsA = Array(repeating: 0, count: 60)
        gainsB = Array(repeating: 0, count: 60)
        mutedA = Array(repeating: false, count: 60)
        mutedB = Array(repeating: false, count: 60)
        for index in 0..<bandCount {
            gainsA[index] = min(12, max(-12, preset.gainsL[index]))
            gainsB[index] = min(12, max(-12, preset.gainsR[index]))
            mutedA[index] = preset.mutedL[index]
            mutedB[index] = preset.mutedR[index]
        }
        preampDB = min(12, max(-24, preset.preampDB))
        isBypassed = preset.isBypassed
        activePresetName = preset.name.isEmpty ? "Imported Stereo" : String(preset.name.prefix(64))
        configureBands()
        save()
    }

    private func recordUndo() {""",
    "Stereo preset import and export"
)

# Preset, band-count, and reset operations rebuild the full configuration;
# publish that rebuilt configuration to the live channel-aware DSP kernel.
# patch_v25 already publishes the rebuilt configuration from configureBands().
# Verify that integration instead of inserting the same callback a second time.
node_source = Path("Audio/Nodes/GraphicEQNode.swift").read_text(encoding="utf-8")
published_anchor = """        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = isBypassed }
        notifyDSPConfigurationChanged()
    }"""
if node_source.count(published_anchor) != 1:
    raise SystemExit("Graphic EQ DSP publish hook from v2.6 patch is missing or ambiguous")

# Expose stereo preset JSON import/export in the Graphic EQ screen.
replace_once(
    "UI/EQ/GraphicEQView.swift",
    "import SwiftUI",
    "import SwiftUI\nimport UniformTypeIdentifiers",
    "Stereo preset file type import"
)
replace_once(
    "UI/EQ/GraphicEQView.swift",
    '    @State private var showSaveAlert = false\n    @State private var newName = ""',
    """    @State private var showSaveAlert = false
    @State private var newName = ""
    @State private var showStereoImporter = false
    @State private var stereoPresetError: String?""",
    "Stereo preset UI state"
)

replace_once(
    "UI/EQ/GraphicEQView.swift",
    """        .alert("บันทึกเป็นพรีเซ็ต", isPresented: $showSaveAlert) {""",
    """        .fileImporter(isPresented: $showStereoImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            do {
                let urls = try result.get()
                guard let url = urls.first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                try eq.importStereoPreset(from: Data(contentsOf: url))
            } catch {
                stereoPresetError = error.localizedDescription
            }
        }
        .alert("นำเข้า Stereo Preset ไม่สำเร็จ", isPresented: Binding(
            get: { stereoPresetError != nil },
            set: { if !$0 { stereoPresetError = nil } }
        )) {
            Button("ตกลง", role: .cancel) { stereoPresetError = nil }
        } message: {
            Text(stereoPresetError ?? "")
        }
        .alert("บันทึกเป็นพรีเซ็ต", isPresented: $showSaveAlert) {""",
    "Stereo preset file importer"
)

replace_once(
    "UI/EQ/GraphicEQView.swift",
    """                Button { newName = ""; showSaveAlert = true } label: { Label("บันทึก", systemImage: "square.and.arrow.down") }.buttonStyle(.bordered)
                Button { eq.undo() }""",
    """                Button { newName = ""; showSaveAlert = true } label: { Label("บันทึก", systemImage: "square.and.arrow.down") }.buttonStyle(.bordered)
                Menu {
                    ShareLink(item: (try? eq.exportStereoPreset(named: eq.activePresetName ?? "Stereo Custom")) ?? Data(),
                              preview: SharePreview("EQApp Stereo Preset JSON")) {
                        Label("ส่งออก L/R JSON", systemImage: "square.and.arrow.up")
                    }
                    Button { showStereoImporter = true } label: {
                        Label("นำเข้า L/R JSON", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Label("Stereo", systemImage: "arrow.left.arrow.right")
                }
                .buttonStyle(.bordered)
                Button { eq.undo() }""",
    "Stereo preset export and import controls"
)

project = Path("project.yml")
s = project.read_text(encoding="utf-8")
s = s.replace('CFBundleShortVersionString: "2.6"', 'CFBundleShortVersionString: "2.7"')
s = s.replace('CFBundleVersion: "26"', 'CFBundleVersion: "27"')
if 'CFBundleShortVersionString: "2.7"' not in s or 'CFBundleVersion: "27"' not in s:
    raise SystemExit("Could not set EQApp version 2.7 / build 27")
project.write_text(s, encoding="utf-8")

Path("Tests/StereoGraphicEQPresetTests.swift").write_text(r'''import XCTest
@testable import EQApp

@MainActor
final class StereoGraphicEQPresetTests: XCTestCase {
    func testStereoPresetJSONRoundTrip() throws {
        let sourceSuite = "EQApp.StereoPreset.Source.\(UUID().uuidString)"
        let targetSuite = "EQApp.StereoPreset.Target.\(UUID().uuidString)"
        let sourceDefaults = try XCTUnwrap(UserDefaults(suiteName: sourceSuite))
        let targetDefaults = try XCTUnwrap(UserDefaults(suiteName: targetSuite))
        defer {
            sourceDefaults.removePersistentDomain(forName: sourceSuite)
            targetDefaults.removePersistentDomain(forName: targetSuite)
        }

        let source = GraphicEQNode(defaults: sourceDefaults)
        source.setBandCount(5)
        source.setGain(band: 0, db: 3, bank: .a)
        source.setGain(band: 1, db: -4, bank: .b)
        source.setBandMuted(2, muted: true, bank: .a)
        source.setPreamp(db: -2)
        source.setBypassed(true)

        let data = try source.exportStereoPreset(named: "Round Trip")
        let restored = GraphicEQNode(defaults: targetDefaults)
        try restored.importStereoPreset(from: data)

        XCTAssertEqual(restored.bandCount, 5)
        XCTAssertEqual(restored.gainsA[0], 3)
        XCTAssertEqual(restored.gainsB[1], -4)
        XCTAssertTrue(restored.mutedA[2])
        XCTAssertEqual(restored.preampDB, -2)
        XCTAssertTrue(restored.isBypassed)
        XCTAssertEqual(restored.activePresetName, "Round Trip")
    }

    func testInvalidStereoPresetIsRejected() throws {
        let suite = "EQApp.StereoPreset.Invalid.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let eq = GraphicEQNode(defaults: defaults)
        XCTAssertThrowsError(try eq.importStereoPreset(from: Data("{}".utf8)))
    }
}
''', encoding="utf-8")

print("EQApp v2.7 stereo preset and live DSP synchronization patch applied")
