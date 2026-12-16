from pathlib import Path

node = r'''import AVFoundation
import Combine

enum EQBank: String, CaseIterable, Identifiable {
    case a = "EQ A"
    case b = "EQ B"
    var id: String { rawValue }
}

struct EQSnapshot: Codable {
    var bandGains: [Float]
    var preampDB: Float
    var isBypassed: Bool
    var presetName: String?
    var gainsB: [Float]?
    var bandCount: Int?
    var mutedA: [Bool]?
    var mutedB: [Bool]?
}

@MainActor
final class GraphicEQNode: ObservableObject {
    private let bandsPerUnit = 30
    let preampUnit = AVAudioUnitEQ(numberOfBands: 1)
    let eqUnit = AVAudioUnitEQ(numberOfBands: 30)
    let eqUnit2 = AVAudioUnitEQ(numberOfBands: 30)
    let eqBUnit = AVAudioUnitEQ(numberOfBands: 30)
    let eqBUnit2 = AVAudioUnitEQ(numberOfBands: 30)

    @Published private(set) var selectedBank: EQBank = .a
    @Published private(set) var bandCount = 30
    @Published private(set) var gainsA = Array(repeating: Float(0), count: 60)
    @Published private(set) var gainsB = Array(repeating: Float(0), count: 60)
    @Published private(set) var mutedA = Array(repeating: false, count: 60)
    @Published private(set) var mutedB = Array(repeating: false, count: 60)
    @Published private(set) var preampDB: Float = 0
    @Published private(set) var isBypassed = false
    @Published private(set) var activePresetName: String? = "Flat"

    var gains: [Float] { Array((selectedBank == .a ? gainsA : gainsB).prefix(bandCount)) }
    var frequencies: [Float] { Self.frequencies(for: bandCount) }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private let defaults: UserDefaults
    private static let defaultsKey = "eq.graphic.current"
    private var saveTask: Task<Void, Never>?
    private var undoStack: [Preset] = []
    private var redoStack: [Preset] = []
    private var lastHistoryCapture = Date.distantPast
    private let counts = [5, 7, 10, 15, 30, 35, 45, 60]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restoreSnapshot()
        configureBands()
    }

    static func frequencies(for count: Int) -> [Float] {
        if count == 10 { return GraphicEQSpec.frequencies }
        let n = max(2, min(60, count))
        let low: Float = 25, high: Float = 20_000
        return (0..<n).map { low * pow(high / low, Float($0) / Float(n - 1)) }
    }
    static func label(for f: Float) -> String {
        f >= 1000 ? String(format: "%gk", f / 1000) : String(Int(f.rounded()))
    }
    func selectBank(_ bank: EQBank) { selectedBank = bank }

    func setBandCount(_ count: Int) {
        guard counts.contains(count), count != bandCount else { return }
        recordUndo()
        let old = bandCount
        gainsA = remap(gainsA, old, count)
        gainsB = remap(gainsB, old, count)
        mutedA = remapFlags(mutedA, old, count)
        mutedB = remapFlags(mutedB, old, count)
        bandCount = count
        configureBands()
        activePresetName = nil
        save()
    }
    private func remap(_ src: [Float], _ old: Int, _ new: Int) -> [Float] {
        var out = Array(repeating: Float(0), count: 60)
        for i in 0..<new {
            let x = Float(i) * Float(max(0, old - 1)) / Float(max(1, new - 1))
            let lo = Int(x), hi = min(old - 1, lo + 1), t = x - Float(lo)
            out[i] = src[lo] * (1 - t) + src[hi] * t
        }
        return out
    }
    private func remapFlags(_ src: [Bool], _ old: Int, _ new: Int) -> [Bool] {
        var out = Array(repeating: false, count: 60)
        for i in 0..<new {
            let j = min(old - 1, Int(Double(i) * Double(max(0, old - 1)) / Double(max(1, new - 1))))
            out[i] = src[j]
        }
        return out
    }

    func setGain(band: Int, db: Float) { setGain(band: band, db: db, bank: selectedBank) }
    func setGain(band: Int, db: Float, bank: EQBank) {
        guard (0..<bandCount).contains(band) else { return }
        let value = min(12, max(-12, db))
        if bank == .a { gainsA[band] = value } else { gainsB[band] = value }
        writeBand(band, bank)
        activePresetName = nil
        save()
    }
    func isMuted(_ index: Int, bank: EQBank? = nil) -> Bool {
        guard (0..<bandCount).contains(index) else { return false }
        return (bank ?? selectedBank) == .a ? mutedA[index] : mutedB[index]
    }
    func setBandMuted(_ index: Int, muted: Bool, bank: EQBank? = nil) {
        guard (0..<bandCount).contains(index) else { return }
        let b = bank ?? selectedBank
        if b == .a { mutedA[index] = muted } else { mutedB[index] = muted }
        writeBand(index, b)
        activePresetName = nil
        save()
    }
    func setPreamp(db: Float) {
        preampDB = min(12, max(-24, db))
        preampUnit.globalGain = preampDB
        save()
    }
    func setBypassed(_ value: Bool) {
        isBypassed = value
        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = value }
        save()
    }

    func applyPreset(_ preset: Preset) {
        recordUndo()
        let p = preset.sanitized()
        var out = Array(repeating: Float(0), count: 60)
        for i in 0..<bandCount {
            let x = Double(i) * 9 / Double(max(1, bandCount - 1))
            let lo = Int(x), hi = min(9, lo + 1), t = Float(x - Double(lo))
            out[i] = p.bandGains[lo] * (1 - t) + p.bandGains[hi] * t
        }
        if selectedBank == .a { gainsA = out } else { gainsB = out }
        preampDB = p.preampDB
        activePresetName = preset.name
        configureBands()
        save()
    }
    func resetFlat() {
        if selectedBank == .a { gainsA = Array(repeating: 0, count: 60); mutedA = Array(repeating: false, count: 60) }
        else { gainsB = Array(repeating: 0, count: 60); mutedB = Array(repeating: false, count: 60) }
        preampDB = 0
        activePresetName = "Flat"
        configureBands()
        save()
    }
    func currentPreset(named name: String) -> Preset { Preset(name: name, preampDB: preampDB, bandGains: gains) }
    func markActivePreset(named name: String) { activePresetName = name; save() }
    func undo() {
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
    }

    private func configureBands() {
        let f = Self.frequencies(for: bandCount)
        for i in 0..<60 {
            for (bank, units) in [(EQBank.a, [eqUnit, eqUnit2]), (.b, [eqBUnit, eqBUnit2])] {
                let unit = units[i / 30], band = unit.bands[i % 30]
                band.filterType = .parametric
                band.frequency = i < bandCount ? f[i] : 1000
                band.bandwidth = 1
                let muted = bank == .a ? mutedA[i] : mutedB[i]
                let gain = bank == .a ? gainsA[i] : gainsB[i]
                band.gain = muted ? -60 : gain
                band.bypass = i >= bandCount
            }
        }
        preampUnit.bands[0].bypass = true
        preampUnit.globalGain = preampDB
        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = isBypassed }
    }
    private func writeBand(_ i: Int, _ bank: EQBank) {
        let unit = bank == .a ? (i < 30 ? eqUnit : eqUnit2) : (i < 30 ? eqBUnit : eqBUnit2)
        let mute = bank == .a ? mutedA[i] : mutedB[i]
        let gain = bank == .a ? gainsA[i] : gainsB[i]
        unit.bands[i % 30].gain = mute ? -60 : gain
    }
    private func restoreSnapshot() {
        guard let data = defaults.data(forKey: Self.defaultsKey),
              let s = try? JSONDecoder().decode(EQSnapshot.self, from: data) else { return }
        bandCount = counts.contains(s.bandCount ?? 30) ? (s.bandCount ?? 30) : 30
        for i in 0..<min(60, s.bandGains.count) { gainsA[i] = s.bandGains[i] }
        if let a = s.gainsB { for i in 0..<min(60, a.count) { gainsB[i] = a[i] } }
        if let a = s.mutedA { for i in 0..<min(60, a.count) { mutedA[i] = a[i] } }
        if let a = s.mutedB { for i in 0..<min(60, a.count) { mutedB[i] = a[i] } }
        preampDB = s.preampDB
        isBypassed = s.isBypassed
        activePresetName = s.presetName
    }
    private func save() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            let s = EQSnapshot(bandGains: self.gainsA, preampDB: self.preampDB,
                isBypassed: self.isBypassed, presetName: self.activePresetName,
                gainsB: self.gainsB, bandCount: self.bandCount, mutedA: self.mutedA, mutedB: self.mutedB)
            if let d = try? JSONEncoder().encode(s) { self.defaults.set(d, forKey: Self.defaultsKey) }
        }
    }
}
'''

view = r'''import SwiftUI

struct GraphicEQView: View {
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var presets: PresetStore
    @EnvironmentObject private var effects: EffectsNode
    @State private var showSaveAlert = false
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                HStack(spacing: 8) {
                    bankButton(.a); bankButton(.b); Spacer()
                    Menu {
                        ForEach([5, 7, 10, 15, 30, 35, 45, 60], id: \.self) { n in
                            Button("\(n) Bands") { eq.setBandCount(n) }
                        }
                    } label: { Label("\(eq.bandCount) BAND", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.bordered)
                }
                DSPModuleGraph(title: "EQ A RESPONSE", detail: "กราฟ Gain ของ EQ A", style: .graphicEQ,
                               values: Array(eq.gainsA.prefix(eq.bandCount)), enabled: !eq.isBypassed)
                DSPModuleGraph(title: "EQ B RESPONSE", detail: "กราฟ Gain ของ EQ B", style: .graphicEQ,
                               values: Array(eq.gainsB.prefix(eq.bandCount)), enabled: !eq.isBypassed)
                DSPModuleGraph(title: "COMBINED RESPONSE", detail: "ผลรวมการตั้งค่า A + B", style: .graphicEQ,
                               values: (0..<eq.bandCount).map { min(12, max(-12, eq.gainsA[$0] + eq.gainsB[$0])) },
                               enabled: !eq.isBypassed)
                AnalyzerPanel()
                preampRow
                bandControls
                Text("MUTE ลดแบนด์ที่เลือกลง −60 dB · แตะสองครั้งที่สไลเดอร์เพื่อรีเซ็ต")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding()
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
    private func bankButton(_ bank: EQBank) -> some View {
        Button { eq.selectBank(bank) } label: {
            Text(bank.rawValue).font(.system(size: 13, weight: .heavy))
                .foregroundStyle(eq.selectedBank == bank ? .black : .cyan)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(eq.selectedBank == bank ? Color.cyan : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }
    private var header: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PRECISION EQUALIZER").font(.system(size: 11, weight: .bold)).tracking(1.4).foregroundStyle(.secondary)
                    Text(eq.activePresetName ?? "Custom Sound").font(.headline)
                }
                Spacer()
                Text(eq.isBypassed ? "BYPASS" : "ACTIVE").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(eq.isBypassed ? .orange : .cyan)
            }
            Toggle("Bypass EQ A + B", isOn: Binding(get: { eq.isBypassed }, set: { eq.setBypassed($0) }))
            HStack {
                Menu {
                    ForEach(presets.builtInPresets) { p in Button(p.name) { eq.applyPreset(p); effects.apply(preset: p) } }
                    if !presets.userPresets.isEmpty {
                        Divider()
                        ForEach(presets.userPresets) { p in Button(p.name) { eq.applyPreset(p); effects.apply(preset: p) } }
                    }
                } label: { Label(eq.activePresetName ?? "Custom", systemImage: "square.stack") }
                .buttonStyle(.bordered)
                Spacer()
                Button { newName = ""; showSaveAlert = true } label: { Label("บันทึก", systemImage: "square.and.arrow.down") }.buttonStyle(.bordered)
                Button { eq.undo() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(.bordered).disabled(!eq.canUndo)
                Button { eq.redo() } label: { Image(systemName: "arrow.uturn.forward") }.buttonStyle(.bordered).disabled(!eq.canRedo)
                Button { eq.resetFlat() } label: { Image(systemName: "arrow.counterclockwise") }.buttonStyle(.bordered)
            }
        }.padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    private var preampRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text("MASTER PREAMP").font(.headline); Spacer(); Text(String(format: "%+.1f dB", eq.preampDB)).font(.subheadline.monospacedDigit()) }
            Slider(value: Binding(get: { Double(eq.preampDB) }, set: { eq.setPreamp(db: Float($0)) }), in: -24...12, step: 0.5)
        }.padding(12).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }
    private var bandControls: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<eq.bandCount, id: \.self) { i in
                    VStack(spacing: 5) {
                        VerticalGainSlider(
                            frequencyLabel: GraphicEQNode.label(for: eq.frequencies[i]),
                            value: eq.gains[i], range: -12...12,
                            isEnabled: !eq.isBypassed && !eq.isMuted(i),
                            onChange: { eq.setGain(band: i, db: $0) },
                            onReset: { eq.setGain(band: i, db: 0) }
                        ).frame(width: 42)
                        Button(eq.isMuted(i) ? "MUTED" : "MUTE") {
                            eq.setBandMuted(i, muted: !eq.isMuted(i))
                        }
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(eq.isMuted(i) ? .black : .orange)
                        .padding(.horizontal, 5).padding(.vertical, 5)
                        .background(eq.isMuted(i) ? Color.orange : Color.orange.opacity(0.13), in: Capsule())
                        .buttonStyle(.plain)
                    }.frame(width: 48)
                }
            }.padding(.vertical, 8)
        }.opacity(eq.isBypassed ? 0.4 : 1)
    }
}
'''

p = Path("Audio/Nodes/GraphicEQNode.swift")
p.write_text(node)
engine = Path("Audio/AudioEngineManager.swift")
s = engine.read_text()
old = "[playerNode, normalization.unit, graphicEQ.preampUnit, graphicEQ.eqUnit,\n         parametricEQ.effectUnit"
new = "[playerNode, normalization.unit, graphicEQ.preampUnit, graphicEQ.eqUnit, graphicEQ.eqUnit2,\n         graphicEQ.eqBUnit, graphicEQ.eqBUnit2, parametricEQ.effectUnit"
if old not in s:
    raise SystemExit("Could not find audio chain insertion point")
engine.write_text(s.replace(old, new, 1))
Path("UI/EQ/GraphicEQView.swift").write_text(view)
project = Path("project.yml")
s = project.read_text().replace('CFBundleShortVersionString: "2.1"', 'CFBundleShortVersionString: "2.3"')
s = s.replace('CFBundleVersion: "21"', 'CFBundleVersion: "23"')
project.write_text(s)
print("EQApp v2.3 patch applied")


# Keep the DSP Console EQ strip in sync with the selected band count.
console = Path("UI/Common/DSPConsoleView.swift")
if console.exists():
    cs = console.read_text()
    cs = cs.replace(
        'sectionTitle("GRAPHIC EQ · 10 BAND", subtitle: "31 Hz – 16 kHz · ±12 dB")',
        'sectionTitle("GRAPHIC EQ · \\(eq.bandCount) BAND", subtitle: "25 Hz – 20 kHz · ±12 dB")'
    )
    cs = cs.replace(
        'ForEach(GraphicEQSpec.frequencies.indices, id: \\.self)',
        'ForEach(eq.frequencies.indices, id: \\.self)'
    )
    cs = cs.replace(
        'GraphicEQSpec.label(for: GraphicEQSpec.frequencies[index])',
        'GraphicEQNode.label(for: eq.frequencies[index])'
    )
    anchor = 'sectionTitle("GRAPHIC EQ · \\(eq.bandCount) BAND", subtitle: "25 Hz – 20 kHz · ±12 dB")'
    if anchor in cs and "เลือกจำนวนแบนด์" not in cs:
        cs = cs.replace(anchor, anchor + """
            Menu {
                ForEach([5, 7, 10, 15, 30, 35, 45, 60], id: \\.self) { count in
                    Button("\\(count) Bands") { eq.setBandCount(count) }
                }
            } label: {
                Label("เลือกจำนวนแบนด์ · \\(eq.bandCount)", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)
""", 1)
    console.write_text(cs)
