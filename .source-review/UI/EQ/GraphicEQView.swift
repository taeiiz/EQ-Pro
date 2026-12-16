import SwiftUI

struct GraphicEQView: View {
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var presets: PresetStore
    @EnvironmentObject private var effects: EffectsNode

    @State private var showSaveAlert = false
    @State private var newName = ""

    var body: some View {
        Group {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    DSPModuleGraph(title: "EQ RESPONSE", detail: "เส้นคำนวณจาก Gain ของแต่ละแบนด์ ไม่ใช่สเปกตรัมเสียงจริง", style: .graphicEQ, values: eq.gains, enabled: !eq.isBypassed)
                    AnalyzerPanel()
                    Group {
                        preampRow
                        bandSliders
                    }
                    .opacity(eq.isBypassed ? 0.4 : 1)
                    .allowsHitTesting(!eq.isBypassed)

                    Text("ลากเพื่อปรับ · แตะสองครั้งเพื่อรีเซ็ตแบนด์ · ช่วง ±12 dB")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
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
    }

    // MARK: - ส่วนต่าง ๆ

    private var header: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(LinearGradient(colors: [Color.cyan.opacity(0.22), Color.purple.opacity(0.22)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    EQBrandMark(size: 30)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text("PRECISION EQUALIZER")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(1.5)
                        .foregroundStyle(.secondary)
                    Text(eq.activePresetName ?? "Custom Sound")
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                InfoHelpButton(title: "Graphic EQ", explanation: DSPHelpCatalog.description(for: "Graphic EQ"))
                Text(eq.isBypassed ? "BYPASS" : "ACTIVE")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background((eq.isBypassed ? Color.gray : Color.cyan).opacity(0.16),
                                in: Capsule())
                    .foregroundStyle(eq.isBypassed ? Color.secondary : Color.cyan)
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1))

            Toggle("Bypass EQ", isOn: Binding(get: { eq.isBypassed },
                                              set: { eq.setBypassed($0) }))

            HStack {
                Menu {
                    ForEach(presets.builtInPresets) { p in
                        Button(p.name) { eq.applyPreset(p); effects.apply(preset: p) }
                    }
                    if !presets.userPresets.isEmpty {
                        Divider()
                        ForEach(presets.userPresets) { p in
                            Button(p.name) { eq.applyPreset(p); effects.apply(preset: p) }
                        }
                    }
                } label: {
                    Label(eq.activePresetName ?? "Custom", systemImage: "square.stack")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    newName = ""
                    showSaveAlert = true
                } label: {
                    Label("บันทึก", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)

                Button { eq.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.bordered).disabled(!eq.canUndo).accessibilityLabel("ย้อนกลับ")
                Button { eq.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(.bordered).disabled(!eq.canRedo).accessibilityLabel("ทำซ้ำ")
                Button {
                    eq.resetFlat()
                } label: {
                    Label("รีเซ็ต", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var preampRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Preamp").font(.headline)
                Spacer()
                Text(String(format: "%+.1f dB", eq.preampDB))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(get: { Double(eq.preampDB) },
                               set: { eq.setPreamp(db: Float($0)) }),
                in: Double(GraphicEQSpec.preampRange.lowerBound)...Double(GraphicEQSpec.preampRange.upperBound),
                step: 0.5
            )
            .accessibilityLabel("Preamp")
            .accessibilityValue(String(format: "%.1f เดซิเบล", eq.preampDB))
            Text("ลด preamp เมื่อ boost หลายแบนด์ เพื่อกันเสียงแตก")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var bandSliders: some View {
        HStack(alignment: .top, spacing: 2) {
            ForEach(0..<GraphicEQSpec.bandCount, id: \.self) { i in
                VerticalGainSlider(
                    frequencyLabel: GraphicEQSpec.label(for: GraphicEQSpec.frequencies[i]),
                    value: eq.gains[i],
                    range: GraphicEQSpec.gainRange,
                    isEnabled: !eq.isBypassed,
                    onChange: { eq.setGain(band: i, db: $0) },
                    onReset: { eq.setGain(band: i, db: 0) }
                )
            }
        }
    }
}
