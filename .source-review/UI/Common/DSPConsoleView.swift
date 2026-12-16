import SwiftUI

/// Compact digital sound console. Controls are connected to the same live DSP nodes
/// used by the dedicated EQ, Dynamics and Effects screens.
struct DSPConsoleView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode
    @EnvironmentObject private var effects: EffectsNode
    @EnvironmentObject private var analyzer: AnalyzerNode

    @State private var selectedSection = "MIX"
    @State private var showPresets = false

    private let sections = ["MIX", "EQ", "PARAM", "FX", "DYN", "SPACE", "SAVED", "SIGNAL"]

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 14) {
                    header
                    sectionPicker
                    statusRow
                    if selectedSection == "MIX" { mixerSection; AnalyzerPanel() }
                    else if selectedSection == "EQ" { eqSection }
                    else if selectedSection == "PARAM" { destinationCard(title: "Parametric EQ", subtitle: "ปรับความถี่ Q และ Gain ของแต่ละ Filter", icon: "point.3.connected.trianglepath.dotted") { appState.selectedTab = .eq } }
                    else if selectedSection == "FX" { destinationCard(title: "Effects Rack", subtitle: "Bass · Stereo · Crossfeed · Chorus · Delay · Reverb", icon: "sparkles") { appState.selectedTab = .effects } }
                    else if selectedSection == "DYN" { dynamicsSection }
                    else if selectedSection == "SPACE" { spaceSection }
                    else if selectedSection == "SAVED" { destinationCard(title: "Saved Presets", subtitle: "เรียกใช้และจัดการ Preset ของคุณ", icon: "bookmark.fill") { appState.selectedTab = .presets } }
                    else { signalSection }
                }
                .padding(geometry.size.width > geometry.size.height ? 8 : 10)
                .frame(maxWidth: geometry.size.width > 700 ? 900 : .infinity)
                .frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.035, green: 0.055, blue: 0.09).ignoresSafeArea())
            .navigationTitle("DSP Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { appState.selectedTab = .player } label: { Image(systemName: "play.circle.fill") } } }
            .onAppear { analyzer.setViewing(true) }
            .onDisappear { analyzer.setViewing(false) }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("DIGITAL SOUND CONSOLE").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.cyan)
                Text("EQAPP  •  MASTER MIX").font(.system(size: 19, weight: .black, design: .rounded)).foregroundStyle(.white)
            }
            Spacer()
            Label(eq.isBypassed ? "DSP BYPASS" : "DSP ON", systemImage: eq.isBypassed ? "pause.circle.fill" : "waveform.path")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(eq.isBypassed ? .orange : .green)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(.white.opacity(0.08), in: Capsule())
        }
        .padding(14)
        .background(LinearGradient(colors: [Color.cyan.opacity(0.22), Color.indigo.opacity(0.16), .black.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cyan.opacity(0.35), lineWidth: 1))
    }

    private var sectionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sections, id: \.self) { item in
                    Button { selectedSection = item } label: {
                        Text(item).font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(selectedSection == item ? .black : .cyan)
                            .padding(.horizontal, 15).padding(.vertical, 11)
                            .background(selectedSection == item ? Color.cyan : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cyan.opacity(0.35), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            statusPill("HEADROOM", value: String(format: "%.1f dB", Double(-eq.preampDB)), good: eq.preampDB <= 0)
            statusPill("LIMITER", value: limiter.settings.isEnabled ? "ON" : "OFF", good: limiter.settings.isEnabled)
            statusPill("VU", value: appState.engine.state == .playing ? "LIVE" : "IDLE", good: appState.engine.state == .playing)
        }
    }

    private func statusPill(_ title: String, value: String, good: Bool) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            Text(value).font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundStyle(good ? .green : .orange)
        }.frame(maxWidth: .infinity).padding(9).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private var mixerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("MIX BUS", subtitle: "LIVE SIGNAL · MASTER PROCESSING")
            TimelineView(.periodic(from: .now, by: 0.15)) { _ in
                let reading = analyzer.snapshot().level
                HStack(spacing: 12) {
                    meter(title: "LEFT", value: reading.peakL)
                    meter(title: "RIGHT", value: reading.peakR)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("TRUE PEAK").font(.caption2).foregroundStyle(.secondary)
                        Text(String(format: "%.1f dBTP", Double(reading.truePeak))).font(.system(.title3, design: .monospaced).bold())
                        Text(reading.clipped ? "CLIPPING" : "NO CLIP").font(.caption.bold()).foregroundStyle(reading.clipped ? .red : .green)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 10) {
                quickToggle("EQ", isOn: !eq.isBypassed) { eq.setBypassed(!eq.isBypassed) }
                quickToggle("DYN", isOn: !dynamics.settings.isBypassed) { dynamics.update { $0.isBypassed.toggle() } }
                quickToggle("LIMIT", isOn: limiter.settings.isEnabled) { limiter.update { $0.isEnabled.toggle() } }
                quickToggle("DSP", isOn: !eq.isBypassed) { eq.setBypassed(!eq.isBypassed) }
            }
            VStack(spacing: 8) {
                controlSlider(title: "MASTER PREAMP", value: Binding(get: { eq.preampDB }, set: { eq.setPreamp(db: $0) }), range: -24...12, unit: "dB")
                controlSlider(title: "LIMITER CEILING", value: Binding(get: { limiter.settings.ceilingDB }, set: { v in limiter.update { $0.ceilingDB = v } }), range: -12...0, unit: "dBFS")
            }
            Text("การควบคุมในหน้านี้เชื่อมกับ Audio DSP Engine โดยตรง ไม่ใช่เพียงกราฟิกจำลอง")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var eqSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("GRAPHIC EQ · 10 BAND", subtitle: "31 Hz – 16 kHz · ±12 dB")
            DSPModuleGraph(title: "EQ RESPONSE", detail: "เส้นคำนวณจากค่า EQ ปัจจุบัน", style: .graphicEQ, values: eq.gains, enabled: !eq.isBypassed)
            VStack(alignment: .leading, spacing: 5) {
                Text("LIVE SPECTRUM · POST DSP").font(.caption2.bold()).foregroundStyle(.cyan)
                TimelineView(.animation(paused: appState.engine.state != .playing)) { _ in
                    SpectrumView(snapshot: analyzer.snapshot(), mode: analyzer.displayMode)
                }
            }.padding(8).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(GraphicEQSpec.frequencies.indices, id: \.self) { index in
                    VStack(spacing: 7) {
                        Text(String(format: "%+.0f", eq.gains[index])).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(.cyan)
                        GeometryReader { proxy in
                            let height = proxy.size.height
                            let normalized = CGFloat((eq.gains[index] + 12) / 24)
                            ZStack {
                                Capsule().fill(Color.white.opacity(0.16)).frame(width: 4)
                                Rectangle().fill(Color.white.opacity(0.55)).frame(width: 15, height: 1)
                                Circle().fill(Color.cyan).frame(width: 13, height: 13)
                                    .position(x: proxy.size.width / 2, y: height * (1 - normalized))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                                guard height > 0 else { return }
                                let fraction = 1 - min(max(gesture.location.y / height, 0), 1)
                                let gain = -12 + Float(fraction) * 24
                                eq.setGain(band: index, db: (gain * 2).rounded() / 2)
                            })
                            .onTapGesture(count: 2) { eq.setGain(band: index, db: 0) }
                        }
                        .frame(height: 70)
                        .frame(maxWidth: .infinity)
                        .disabled(eq.isBypassed)
                        Text(GraphicEQSpec.label(for: GraphicEQSpec.frequencies[index])).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                    }.frame(maxWidth: .infinity)
                }
            }
            .frame(height: 112).padding(7).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            controlSlider(title: "PREAMP / HEADROOM", value: Binding(get: { eq.preampDB }, set: { eq.setPreamp(db: $0) }), range: -24...12, unit: "dB")
            HStack {
                Button { eq.undo() } label: { Label("ย้อนกลับ", systemImage: "arrow.uturn.backward") }.disabled(!eq.canUndo)
                Button { eq.redo() } label: { Label("ทำซ้ำ", systemImage: "arrow.uturn.forward") }.disabled(!eq.canRedo)
                Button { eq.resetFlat() } label: { Label("Flat", systemImage: "arrow.counterclockwise") }
            }.buttonStyle(.bordered)
        }
    }

    private var dynamicsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("DYNAMICS PROCESSOR", subtitle: "GATE · DE-ESSER · COMPRESSOR · MULTIBAND")
            Toggle("Dynamics Bypass", isOn: Binding(get: { dynamics.settings.isBypassed }, set: { v in dynamics.update { $0.isBypassed = v } }))
            controlSlider(title: "COMPRESSOR THRESHOLD", value: Binding(get: { dynamics.settings.compressor.thresholdDB }, set: { v in dynamics.update { $0.compressor.thresholdDB = v } }), range: -60...0, unit: "dB")
            controlSlider(title: "COMPRESSOR RATIO", value: Binding(get: { dynamics.settings.compressor.ratio }, set: { v in dynamics.update { $0.compressor.ratio = v } }), range: 1...20, unit: ":1")
            controlSlider(title: "LIMITER CEILING", value: Binding(get: { limiter.settings.ceilingDB }, set: { v in limiter.update { $0.ceilingDB = v } }), range: -12...0, unit: "dBFS")
            Toggle("Output Limiter", isOn: Binding(get: { limiter.settings.isEnabled }, set: { v in limiter.update { $0.isEnabled = v } }))
        }.padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private var spaceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("STEREO SPACE", subtitle: "MID / SIDE WIDTH CONTROL")
            Toggle("Stereo Widener", isOn: Binding(get: { effects.settings.stereo.isEnabled }, set: { v in effects.update { $0.stereo.isEnabled = v } }))
            controlSlider(title: "STEREO WIDTH", value: Binding(get: { effects.settings.stereo.widthPercent }, set: { v in effects.update { $0.stereo.widthPercent = v } }), range: 0...200, unit: "%")
            controlSlider(title: "MID GAIN", value: Binding(get: { effects.settings.stereo.midGainDB }, set: { v in effects.update { $0.stereo.midGainDB = v } }), range: -12...12, unit: "dB")
            controlSlider(title: "SIDE GAIN", value: Binding(get: { effects.settings.stereo.sideGainDB }, set: { v in effects.update { $0.stereo.sideGainDB = v } }), range: -12...12, unit: "dB")
            Text("0% = Mono · 100% = Normal · 200% = Wide").font(.caption).foregroundStyle(.secondary)
        }.padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private var signalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("SIGNAL ROUTING", subtitle: "ACTIVE AUDIO CHAIN")
            ForEach(["Player / File Source", "Loudness Normalize", "Master Preamp", "Graphic EQ", "Parametric EQ + FIR", "Loudness Compensation", "Dynamics", "Effects / Stereo", "Time & Pitch", "True Peak Limiter", "Main Mixer / Output"], id: \.self) { item in
                HStack(spacing: 10) { Image(systemName: "arrow.down.right").foregroundStyle(.cyan); Text(item).font(.subheadline); Spacer(); Circle().fill(.green).frame(width: 7, height: 7) }
                    .padding(10).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func destinationCard(title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) { Image(systemName: icon).font(.system(size: 28)).foregroundStyle(.cyan); VStack(alignment: .leading, spacing: 5) { Text(title).font(.headline); Text(subtitle).font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "arrow.up.right.circle.fill").foregroundStyle(.cyan) }
                .padding(18).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .black, design: .rounded)).foregroundStyle(.cyan)
                Text(subtitle).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            InfoHelpButton(title: title, explanation: DSPHelpCatalog.description(for: title))
        }
    }

    private func quickToggle(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { VStack(spacing: 5) { Circle().fill(isOn ? Color.green : Color.gray).frame(width: 9, height: 9); Text(title).font(.system(size: 10, weight: .heavy)) }.frame(maxWidth: .infinity).padding(.vertical, 10).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9)) }.buttonStyle(.plain)
    }

    private func controlSlider(title: String, value: Binding<Float>, range: ClosedRange<Float>, unit: String) -> some View {
        VStack(spacing: 4) { HStack { Text(title).font(.caption.bold()).foregroundStyle(.white.opacity(0.75)); Spacer(); Text(String(format: "%.1f %@", value.wrappedValue, unit)).font(.system(.caption, design: .monospaced).bold()).foregroundStyle(.cyan) }; Slider(value: value, in: range).tint(.cyan) }
    }

    private func meter(title: String, value: Float) -> some View {
        VStack(spacing: 5) { Text(title).font(.caption2.bold()).foregroundStyle(.secondary); GeometryReader { proxy in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.1)); Capsule().fill(LinearGradient(colors: [.green, .yellow, .red], startPoint: .leading, endPoint: .trailing)).frame(width: proxy.size.width * CGFloat(min(max((value + 60) / 60, 0), 1))) } }.frame(height: 9); Text(String(format: "%.1f", Double(value))).font(.system(.caption, design: .monospaced)) }
            .frame(maxWidth: .infinity)
    }
}
