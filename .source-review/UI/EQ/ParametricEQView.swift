import SwiftUI

struct ParametricEQView: View {
    @EnvironmentObject private var eq: ParametricEQNode
    @EnvironmentObject private var graphic: GraphicEQNode
    @EnvironmentObject private var analyzer: AnalyzerNode
    @EnvironmentObject private var player: PlayerViewModel
    @State private var showAutoEq = false
    @State private var showMeasurement = false

    private var graphicIsActive: Bool {
        !graphic.isBypassed && (graphic.gains.contains { $0 != 0 } || graphic.preampDB != 0)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("Parametric Equalizer").font(.headline)
                    Spacer()
                    InfoHelpButton(title: "Parametric EQ", explanation: DSPHelpCatalog.description(for: "Parametric EQ"))
                }
                if !eq.isDSPAvailable {
                    Label("สร้างตัวประมวลผล Parametric EQ ไม่สำเร็จ เสียงจะไม่ถูกปรับ", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                controlsRow
                AnalyzerPanel()
                HStack(spacing: 12) {
                    Label("EQ Response · dB", systemImage: "waveform.path").foregroundStyle(Color.accentColor)
                    Label("Live Spectrum · dBFS", systemImage: "waveform").foregroundStyle(.cyan)
                }
                .font(.caption2.weight(.semibold))
                Picker("ดูกราฟช่อง", selection: $eq.graphChannel) {
                    ForEach(ChannelMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                TimelineView(.animation(paused: player.engine.state != .playing)) { _ in
                    EQGraphView(eq: eq, spectrum: analyzer.snapshot().spectrum)
                }
                .opacity(eq.isBypassed ? 0.5 : 1)
                bandChips

                if let id = eq.selectedBandID, let band = eq.bands.first(where: { $0.id == id }) {
                    BandEditor(eq: eq, band: band)
                        .opacity(eq.isBypassed ? 0.5 : 1)
                }

                if graphicIsActive {
                    Text("Graphic EQ ยังทำงานอยู่ในสายเดียวกัน หากไม่ต้องการให้ Bypass ที่แท็บ Graphic")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("ลากจุดเพื่อปรับ Freq/Gain · ถ่างหรือหนีบสองนิ้วเพื่อปรับ Q · แตะสองครั้งที่จุดเพื่อรีเซ็ต")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }

    // MARK: - ส่วนควบคุมด้านบน

    private var controlsRow: some View {
        VStack(spacing: 10) {
            Toggle("Bypass Parametric EQ", isOn: Binding(get: { eq.isBypassed },
                                                          set: { eq.setBypassed($0) }))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("MASTER PREAMP")
                    Spacer()
                    Text(String(format: "%+.1f dB", graphic.preampDB)).monospacedDigit().foregroundStyle(.cyan)
                }
                Slider(value: Binding(get: { Double(graphic.preampDB) },
                                      set: { graphic.setPreamp(db: Float($0)) }), in: -24...12)
                    .tint(.cyan)
                Text("ใช้ Preamp ร่วมกับ Graphic EQ ของแอป")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            HStack {
                Button { showAutoEq = true } label: {
                    Label("AutoEq", systemImage: "headphones")
                }
                .buttonStyle(.bordered)
                Button { showMeasurement = true } label: {
                    Label("วัดเสียง", systemImage: "mic")
                }
                .buttonStyle(.bordered)
            }
            .sheet(isPresented: $showAutoEq) { AutoEqBrowserView() }
            .sheet(isPresented: $showMeasurement) { MeasurementView() }

            HStack {
                Button {
                    eq.loadReEQLayout()
                } label: {
                    Label("ReEQ · 11 Band", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Text("ReEQ-style layout")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            HStack {
                Picker("Phase", selection: Binding(get: { eq.phaseMode }, set: { eq.setPhaseMode($0) })) {
                    ForEach(EQPhaseMode.allCases) { mode in
                        Text(verbatim: mode.title).tag(mode)
                            .disabled(mode != .minimum && !eq.isLinearPhaseAvailable)
                    }
                }
                .pickerStyle(.menu)
                Spacer()
                if eq.phaseMode != .minimum {
                    Text("หน่วงเพิ่ม ~\(Int(eq.latencyMS)) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if !eq.isLinearPhaseAvailable {
                Text("Linear-phase EQ ไม่พร้อมใช้งานบนอุปกรณ์นี้ จึงเลือกได้เฉพาะ Minimum-phase")
                    .font(.caption).foregroundStyle(.orange)
            } else if eq.phaseMode != .minimum {
                Text("Linear-phase ลดการหมุนเฟส แต่เพิ่มความหน่วงและใช้ CPU มากกว่า · การสลับโหมดจะล้างบัฟเฟอร์ FIR จึงอาจมีช่วงเสียงเงียบสั้น ๆ")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button { eq.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!eq.canUndo)
                    .accessibilityLabel("ย้อนกลับ")
                Button { eq.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!eq.canRedo)
                    .accessibilityLabel("ทำซ้ำ")

                Spacer()

                Button { eq.toggleAB() } label: {
                    Text("A/B: \(eq.activeSlot.rawValue)").bold().frame(minWidth: 56)
                }
                .accessibilityLabel("สลับชุดค่า A/B")
                .accessibilityValue("ชุด \(eq.activeSlot.rawValue)")

                Button(role: .destructive) { eq.resetAll() } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .accessibilityLabel("รีเซ็ตทุกแบนด์")
            }
            .buttonStyle(.bordered)
        }
    }

    private var bandChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(eq.bands.enumerated()), id: \.element.id) { index, band in
                    let selected = band.id == eq.selectedBandID
                    Button {
                        eq.selectedBandID = band.id
                    } label: {
                        Text("\(index + 1)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.black)
                            .frame(width: 36, height: 36)
                            .background(band.isEnabled ? bandColor(index: index) : Color.gray, in: Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: selected ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("แบนด์ \(index + 1) \(band.type.displayName)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Button {
                    eq.addBand()
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 36, height: 36)
                        .background(Color.secondary.opacity(0.25), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(eq.bands.count >= BandConfig.maxBands)
                .accessibilityLabel("เพิ่มแบนด์")
                Text("\(eq.bands.count)/\(BandConfig.maxBands)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - ตัวแก้ไขแบนด์

private struct BandEditor: View {
    let eq: ParametricEQNode
    let band: BandConfig

    private let freqSpan = log(Double(BandConfig.frequencyRange.upperBound / BandConfig.frequencyRange.lowerBound))
    private let qSpan = log(Double(BandConfig.qRange.upperBound / BandConfig.qRange.lowerBound))

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("ชนิด", selection: Binding(get: { band.type },
                                                  set: { eq.setType($0, for: band.id) })) {
                    ForEach(FilterType.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.menu)
                Spacer()
                Toggle("เปิด", isOn: Binding(get: { band.isEnabled },
                                             set: { v in eq.commitBand(band.id) { $0.isEnabled = v } }))
                    .labelsHidden()
                    .accessibilityLabel("เปิดใช้แบนด์นี้")
                Button(role: .destructive) { eq.removeBand(band.id) } label: {
                    Image(systemName: "trash")
                }
                .disabled(eq.bands.count <= 1)
                .accessibilityLabel("ลบแบนด์")
            }

            Picker("ช่องเสียง", selection: Binding(get: { band.channel },
                                                  set: { v in eq.commitBand(band.id) { $0.channel = v } })) {
                ForEach(ChannelMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("ช่องเสียงของแบนด์")
            if band.channel != .both && eq.phaseMode != .minimum {
                Text("โหมด Linear-phase ใช้ FIR ร่วมสองข้าง แบนด์ L/R แยกจะทำงานเฉพาะโหมด Minimum")
                    .font(.caption2).foregroundStyle(.orange)
            }

            // Frequency (log)
            labeledRow("Freq", formatHz(band.frequency)) {
                Slider(value: Binding(
                    get: { log(Double(band.frequency / BandConfig.frequencyRange.lowerBound)) / freqSpan },
                    set: { t in
                        let f = Float(Double(BandConfig.frequencyRange.lowerBound) * exp(t * freqSpan))
                        eq.editBand(band.id) { $0.frequency = f }
                    }), in: 0...1, onEditingChanged: editing)
                .accessibilityLabel("ความถี่")
                .accessibilityValue(formatHz(band.frequency))
            }

            // Gain
            labeledRow("Gain", String(format: "%+.1f dB", band.gainDB)) {
                Slider(value: Binding(
                    get: { Double(band.gainDB) },
                    set: { v in eq.editBand(band.id) { $0.gainDB = Float(v) } }),
                       in: Double(BandConfig.gainRange.lowerBound)...Double(BandConfig.gainRange.upperBound),
                       step: 0.1, onEditingChanged: editing)
                .disabled(!band.type.usesGain)
                .accessibilityLabel("เกน")
                .accessibilityValue(String(format: "%.1f เดซิเบล", band.gainDB))
            }
            .opacity(band.type.usesGain ? 1 : 0.4)

            // Q (log)
            labeledRow("Q", String(format: "%.2f", band.q)) {
                Slider(value: Binding(
                    get: { log(Double(band.q / BandConfig.qRange.lowerBound)) / qSpan },
                    set: { t in
                        let q = Float(Double(BandConfig.qRange.lowerBound) * exp(t * qSpan))
                        eq.editBand(band.id) { $0.q = q }
                    }), in: 0...1, onEditingChanged: editing)
                .disabled(band.type.usesSlope && band.slope != .db12)
                .accessibilityLabel("คิว")
                .accessibilityValue(String(format: "%.2f", band.q))
            }
            .opacity(band.type.usesSlope && band.slope != .db12 ? 0.4 : 1)

            if band.type.usesSlope {
                Picker("Slope", selection: Binding(get: { band.slope },
                                                   set: { v in eq.commitBand(band.id) { $0.slope = v } })) {
                    ForEach(Slope.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if band.slope != .db12 {
                    Text("Slope 24/48 dB ใช้ Butterworth (ไม่ใช้ค่า Q)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func editing(_ isEditing: Bool) {
        if isEditing { eq.beginEdit() } else { eq.endEdit() }
    }

    private func labeledRow<Content: View>(_ title: String, _ value: String,
                                           @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            content()
        }
    }

    private func formatHz(_ f: Float) -> String {
        f >= 1_000 ? String(format: "%.2f kHz", f / 1_000) : String(format: "%.0f Hz", f)
    }
}
