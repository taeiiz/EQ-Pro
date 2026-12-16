import AVFoundation
import SwiftUI

// MARK: - SPATIAL

struct ConsoleSpatialSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var effects: EffectsNode
    @ObservedObject var matrix: ChannelMatrixNode

    private func balanceText(_ v: Float) -> String {
        if abs(v) < 0.02 { return "CENTER" }
        return String(format: "%@ %.0f%%", v < 0 ? "L" : "R", abs(v) * 100)
    }

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "SPATIAL",
                         subtitle: "บาลานซ์ซ้าย-ขวา · ระดับแต่ละช่อง · ความกว้างเวที (Mid/Side)") {
                if !matrix.isDSPAvailable {
                    Label("สร้างตัวประมวลผลช่องสัญญาณไม่สำเร็จ ค่าด้านล่างจะไม่มีผลต่อเสียง", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                ConsoleFaderGrid(columns: 3) {
                    ConsoleStripFader("BALANCE",
                                      value: Binding(get: { matrix.settings.balance },
                                                     set: { v in matrix.update { $0.balance = v } }),
                                      range: -1...1, defaultValue: 0) { balanceText($0) }
                    ConsoleStripFader("LEFT LVL",
                                      value: Binding(get: { matrix.settings.leftGainDB },
                                                     set: { v in matrix.update { $0.leftGainDB = v } }),
                                      range: -24...12, defaultValue: 0) { String(format: "%+.1f dB", $0) }
                    ConsoleStripFader("RIGHT LVL",
                                      value: Binding(get: { matrix.settings.rightGainDB },
                                                     set: { v in matrix.update { $0.rightGainDB = v } }),
                                      range: -24...12, defaultValue: 0) { String(format: "%+.1f dB", $0) }
                }
                HStack(spacing: 8) {
                    ConsolePill(title: "กลับเฟส L", dot: matrix.settings.invertLeft ? .orange : .gray) {
                        matrix.update { $0.invertLeft.toggle() }
                    }
                    ConsolePill(title: "กลับเฟส R", dot: matrix.settings.invertRight ? .orange : .gray) {
                        matrix.update { $0.invertRight.toggle() }
                    }
                    Spacer(minLength: 0)
                    Button("รีเซ็ต") { matrix.reset() }
                        .font(.system(size: 11, weight: .bold))
                        .tint(style.skin.accent)
                }
            }
            ConsolePanel(title: "โหมดช่องสัญญาณ", subtitle: "เลือกวิธีส่งเสียงออกลำโพง") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ChannelMatrixMode.allCases) { mode in
                            Button {
                                matrix.update { $0.mode = mode }
                            } label: {
                                Text(mode.title)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(matrix.settings.mode == mode ? Color.white : Color.white.opacity(0.7))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(matrix.settings.mode == mode ? Color.red.opacity(0.2) : Color.black.opacity(0.25),
                                                in: RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9)
                                        .stroke(matrix.settings.mode == mode ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            ConsolePanel(title: "STEREO WIDTH", subtitle: "0% = โมโน · 100% = ปกติ · 200% = กว้างสุด") {
                ConsolePill(title: effects.settings.stereo.isEnabled ? "WIDENER เปิด" : "WIDENER ปิด",
                            dot: effects.settings.stereo.isEnabled ? .green : .gray) {
                    effects.update { $0.stereo.isEnabled.toggle() }
                }
                ConsoleFaderGrid(columns: 3) {
                    ConsoleStripFader("WIDTH",
                                      value: Binding(get: { effects.settings.stereo.widthPercent },
                                                     set: { v in effects.update { $0.stereo.widthPercent = v; $0.stereo.isEnabled = true } }),
                                      range: 0...200, defaultValue: 100) { String(format: "%.0f%%", $0) }
                    ConsoleStripFader("MID",
                                      value: Binding(get: { effects.settings.stereo.midGainDB },
                                                     set: { v in effects.update { $0.stereo.midGainDB = v; $0.stereo.isEnabled = true } }),
                                      range: -12...12, defaultValue: 0) { String(format: "%+.1f dB", $0) }
                    ConsoleStripFader("SIDE",
                                      value: Binding(get: { effects.settings.stereo.sideGainDB },
                                                     set: { v in effects.update { $0.stereo.sideGainDB = v; $0.stereo.isEnabled = true } }),
                                      range: -12...12, defaultValue: 0) { String(format: "%+.1f dB", $0) }
                }
            }
        }
    }
}

// MARK: - SIGNAL

struct ConsoleSignalSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode
    @EnvironmentObject private var effects: EffectsNode
    @EnvironmentObject private var player: PlayerViewModel

    @State private var routeKind = -1
    @State private var routeName = ""

    private var anyEffectOn: Bool {
        let s = effects.settings
        return s.bass.isEnabled || s.stereo.isEnabled || s.crossfeed.isEnabled || s.chorus.isEnabled ||
            s.flanger.isEnabled || s.phaser.isEnabled || s.delay.isEnabled || s.reverb.isEnabled || s.timePitch.isEnabled
    }

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "SIGNAL FLOW", subtitle: "เส้นทางสัญญาณเสียงจริงในแอป (ไฟเขียว = กำลังทำงาน)") {
                VStack(spacing: 6) {
                    block("เพลงในแอป", detail: player.engine.currentTrack?.title ?? "ยังไม่ได้เลือกเพลง", on: true)
                    arrow
                    block("Preamp + Graphic EQ L/R", detail: eq.isBypassed ? "ข้าม (Bypass)" : "EQ \(eq.bandCount) แบนด์",
                          on: !eq.isBypassed)
                    arrow
                    block("Parametric EQ", detail: "ปรับในแท็บ PARAM", on: true)
                    arrow
                    block("Dynamics", detail: dynamics.settings.isBypassed ? "ข้าม (Bypass)" : "Gate · De-esser · Comp · MBC",
                          on: !dynamics.settings.isBypassed)
                    arrow
                    block("Effects", detail: anyEffectOn ? "มีเอฟเฟกต์เปิดอยู่" : "ปิดทั้งหมด", on: anyEffectOn)
                    arrow
                    block("Channel Matrix", detail: appState.engine.channelMatrix.settings.mode.title, on: true)
                    arrow
                    block("Limiter", detail: String(format: "เพดาน %.1f dBFS", limiter.settings.ceilingDB),
                          on: limiter.settings.isEnabled)
                    arrow
                    block("เอาต์พุตของเครื่อง", detail: routeName.isEmpty ? "—" : routeName, on: true)
                }
            }
            ConsolePanel(title: "ปลายทางเสียง", subtitle: "ตรวจจากเส้นทางเสียงปัจจุบันของ iOS") {
                HStack(spacing: 8) {
                    routeChip("ลำโพง", index: 0)
                    routeChip("BT", index: 1)
                    routeChip("AUX", index: 2)
                    routeChip("USB", index: 3)
                }
                Text("หมายเหตุ: DSP ทำงานเฉพาะเสียงที่เล่นผ่านเครื่องเล่นในแอปนี้ เสียงจากแท็บ YouTube ไม่ผ่าน EQ")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .onAppear { refreshRoute() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            refreshRoute()
        }
    }

    private var arrow: some View {
        Image(systemName: "arrow.down")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(style.skin.accent.opacity(0.8))
    }

    private func block(_ title: String, detail: String, on: Bool) -> some View {
        HStack(spacing: 10) {
            Circle().fill(on ? Color.green : Color.gray).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke((on ? Color.green : Color.gray).opacity(0.6), lineWidth: 1))
    }

    private func routeChip(_ title: String, index: Int) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(routeKind == index ? Color.white : Color.white.opacity(0.6))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(routeKind == index ? Color.green.opacity(0.22) : Color.black.opacity(0.25),
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(routeKind == index ? Color.green.opacity(0.8) : style.skin.stroke, lineWidth: 1))
    }

    private func refreshRoute() {
        let output = AVAudioSession.sharedInstance().currentRoute.outputs.first
        routeName = output?.portName ?? ""
        guard let port = output?.portType else {
            routeKind = -1
            return
        }
        switch port {
        case .builtInSpeaker, .builtInReceiver:
            routeKind = 0
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP:
            routeKind = 1
        case .headphones:
            routeKind = 2
        case .usbAudio:
            routeKind = 3
        default:
            routeKind = -1
        }
    }
}

// MARK: - RTA

struct ConsoleRTASection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var analyzer: AnalyzerNode

    @State private var showVU = false

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "RTA", subtitle: "สเปกตรัมเสียงจริงหลังผ่าน DSP · มิเตอร์ VU") {
                Picker("โหมด", selection: $showVU) {
                    Text("สเปกตรัม").tag(false)
                    Text("VU เข็ม").tag(true)
                }
                .pickerStyle(.segmented)
                if showVU {
                    vuMeters
                } else {
                    spectrum
                }
            }
        }
    }

    private var spectrum: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !analyzer.isRunning)) { _ in
                SpectrumView(snapshot: analyzer.snapshot(), mode: analyzer.displayMode)
                    .frame(height: 230)
            }
            HStack(spacing: 8) {
                Picker("รูปแบบ", selection: $analyzer.displayMode) {
                    ForEach(SpectrumDisplayMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Button("ล้างค่าค้าง") { analyzer.resetPeaks() }
                    .font(.system(size: 11, weight: .bold))
                    .buttonStyle(.bordered)
                    .tint(style.skin.accent)
            }
        }
    }

    private var vuMeters: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !analyzer.isRunning)) { _ in
            vuPair
        }
    }

    private var vuPair: some View {
        let level = analyzer.snapshot().level
        return VStack(spacing: 12) {
            ConsoleVUMeter(title: "L", rmsDB: level.rmsL, peakHot: level.peakL > -1)
            ConsoleVUMeter(title: "R", rmsDB: level.rmsR, peakHot: level.peakR > -1)
        }
    }
}

// MARK: - ตู้ BT (ปรับรูปทรงเบสตามขนาดลำโพง)

enum ConsoleBassShape {
    /// เส้นโค้งเบส = ผลรวมสามก้อนบนแกน log ที่ 40 / 90 / 230 Hz
    static func gain(at hz: Float, sub: Float, bass: Float, lowMid: Float) -> Float {
        func bump(_ center: Float, _ octaves: Float) -> Float {
            let d = log2(max(hz, 1) / center) / octaves
            return exp(-d * d)
        }
        return sub * bump(40, 0.9) + bass * bump(90, 0.9) + lowMid * bump(230, 0.8)
    }

    /// ค่าเริ่มต้นแนะนำ (SUB, BASS, LOW-MID) ตามขนาดดอกลำโพง — เป็นจุดตั้งต้น ปรับต่อด้วยหูได้
    static let sizes: [(name: String, values: (Float, Float, Float))] = [
        ("2\"", (0, 2, -1)), ("3\"", (1, 3, -1)), ("4\"", (2, 3, -2)), ("5\"", (3, 3, -2)),
        ("6.5\"", (4, 3, -2)), ("8\"", (3, 2, -2)), ("10\"", (2, 2, -1)), ("12\"", (1, 1, -1)),
        ("15\"", (0, 1, 0)), ("18\"", (0, 0, 0)), ("ไม่ระบุ", (0, 0, 0))
    ]
}

struct ConsoleCabinetSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var eq: GraphicEQNode

    @State private var sizeIndex = 10
    @State private var sub: Float = 0
    @State private var bass: Float = 0
    @State private var lowMid: Float = 0
    @State private var message = ""

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "ตู้ลำโพง / BT", subtitle: "เลือกขนาดดอกลำโพงเพื่อตั้งต้นรูปทรงเบส แล้วปรับเพิ่มด้วยหู") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Array(ConsoleBassShape.sizes.enumerated()), id: \.offset) { index, item in
                        Button {
                            sizeIndex = index
                            sub = item.values.0
                            bass = item.values.1
                            lowMid = item.values.2
                        } label: {
                            Text(item.name)
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(sizeIndex == index ? Color.white : Color.white.opacity(0.7))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(sizeIndex == index ? Color.red.opacity(0.2) : Color.black.opacity(0.25),
                                            in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(sizeIndex == index ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            ConsolePanel(title: "รูปทรงเบส", subtitle: "ลำโพงเล็กฟื้นเบสไม่ลง อย่าดัน SUB มากเกินไป") {
                shapeSlider("SUB 30–60 Hz", value: $sub)
                shapeSlider("BASS 60–120 Hz", value: $bass)
                shapeSlider("LOW-MID 150–300 Hz", value: $lowMid)
                curve
                HStack(spacing: 8) {
                    Button { applyToEQ() } label: {
                        Label("ใช้กับ EQ (L และ R)", systemImage: "slider.vertical.3")
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(style.skin.accent)
                    Button { resetLow() } label: {
                        Text("รีเซ็ตย่านต่ำ").font(.system(size: 12, weight: .bold))
                    }
                    .buttonStyle(.bordered)
                    .tint(style.skin.accent)
                }
                Text(message.isEmpty ? "การใช้งานจะเขียนทับค่า Graphic EQ เฉพาะแบนด์ที่ต่ำกว่า 400 Hz ส่วนแบนด์อื่นไม่ถูกแตะ" : message)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private func shapeSlider(_ title: String, value: Binding<Float>) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(String(format: "%+.1f dB", value.wrappedValue))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(style.skin.accent)
            }
            Slider(value: value, in: -6...8, step: 0.5)
                .tint(style.skin.accent)
        }
    }

    private var curve: some View {
        Canvas { ctx, size in
            let minHz: Float = 20
            let maxHz: Float = 2000
            func px(_ hz: Float) -> CGFloat {
                CGFloat(log(hz / minHz) / log(maxHz / minHz)) * size.width
            }
            func py(_ db: Float) -> CGFloat {
                CGFloat(1 - (min(max(db, -12), 12) + 12) / 24) * size.height
            }
            ctx.fill(Path(CGRect(x: 0, y: py(0) - 0.5, width: size.width, height: 1)), with: .color(Color.white.opacity(0.25)))
            var path = Path()
            var hz = minHz
            var first = true
            while hz <= maxHz {
                let g = ConsoleBassShape.gain(at: hz, sub: sub, bass: bass, lowMid: lowMid)
                let p = CGPoint(x: px(hz), y: py(g))
                if first { path.move(to: p); first = false } else { path.addLine(to: p) }
                hz *= 1.05
            }
            ctx.stroke(path, with: .color(Color.orange), lineWidth: 2)
            for mark in [20, 50, 100, 200, 500, 1000, 2000] as [Float] {
                let label = mark >= 1000 ? String(format: "%.0fk", mark / 1000) : String(format: "%.0f", mark)
                ctx.draw(Text(label).font(.system(size: 8)).foregroundColor(Color.white.opacity(0.5)),
                         at: CGPoint(x: min(max(px(mark), 12), size.width - 12), y: size.height - 6), anchor: .center)
            }
        }
        .frame(height: 110)
        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
    }

    private func applyToEQ() {
        let freqs = eq.frequencies
        var changed = 0
        for i in 0..<min(eq.bandCount, freqs.count) where freqs[i] < 400 {
            let raw = ConsoleBassShape.gain(at: freqs[i], sub: sub, bass: bass, lowMid: lowMid)
            let g = (min(max(raw, -12), 12) * 2).rounded() / 2
            eq.setGain(band: i, db: g, bank: .a)
            eq.setGain(band: i, db: g, bank: .b)
            changed += 1
        }
        message = "ตั้งค่าแล้ว \(changed) แบนด์ต่ำ (ทั้ง L และ R)"
    }

    private func resetLow() {
        let freqs = eq.frequencies
        for i in 0..<min(eq.bandCount, freqs.count) where freqs[i] < 400 {
            eq.setGain(band: i, db: 0, bank: .a)
            eq.setGain(band: i, db: 0, bank: .b)
        }
        message = "รีเซ็ตแบนด์ต่ำกว่า 400 Hz เป็น 0 dB แล้ว"
    }
}
