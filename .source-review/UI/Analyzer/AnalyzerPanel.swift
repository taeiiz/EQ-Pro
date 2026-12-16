import SwiftUI

/// แผง Analyzer: สเปกตรัม + มิเตอร์ระดับ + LUFS (ใช้ได้ใน Player, EQ และ Console)
/// วาดแบบ TimelineView(.animation) จึงลื่น ~60 fps และหยุดวาดเมื่อไม่ได้เล่น
struct AnalyzerPanel: View {
    @EnvironmentObject private var analyzer: AnalyzerNode
    @EnvironmentObject private var player: PlayerViewModel
    @Environment(\.scenePhase) private var scenePhase

    private var isPlaying: Bool { player.engine.state == .playing }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            TimelineView(.animation(paused: !isPlaying)) { _ in
                let snap = analyzer.snapshot()
                VStack(spacing: 12) {
                    SpectrumView(snapshot: snap, mode: analyzer.displayMode)
                    LevelMetersView(level: snap.level) { analyzer.resetPeaks() }
                    LoudnessView(level: snap.level) { analyzer.resetLoudness() }
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            analyzer.setForeground(scenePhase == .active)
            analyzer.setViewing(true)
        }
        .onDisappear { analyzer.setViewing(false) }
        .onChange(of: scenePhase) { analyzer.setForeground($0 == .active) }
        .onChange(of: player.engine.state) { state in
            if state != .playing { analyzer.clearDisplay() }
        }
    }

    private var header: some View {
        HStack {
            Text("Analyzer").font(.headline)
            InfoHelpButton(title: "Real-Time Spectrum Analyzer", explanation: """
            ทำงานอย่างไร: อ่านสัญญาณ PCM ที่ Main Mixer ผ่าน AVAudioEngine tap แล้วคำนวณ FFT ด้วย Accelerate/vDSP แสดงระดับความถี่แบบลอการิทึมประมาณ 20 Hz–20 kHz

            ปรับอย่างไร: FFT 4096 ให้การตอบสนองไวกว่า ส่วน 8192 ให้ความละเอียดความถี่สูงขึ้นแต่ตอบสนองช้าลง; Smoothing สูงทำให้กราฟนิ่งขึ้น

            ต้นทาง: Main Mixer หลัง DSP chain ของไฟล์เพลงที่เล่นผ่าน EQApp

            ปลายทาง: ข้อมูลตัวเลขส่งไปวาดกราฟเท่านั้น ไม่ได้เปลี่ยนเสียง

            ข้อจำกัด: Analyzer ไม่ได้รับเสียงจาก YouTube WebView และเริ่มวิเคราะห์เมื่อแผง Analyzer เปิดอยู่
            """)
            Spacer()
            Menu {
                Picker("FFT", selection: $analyzer.fftSize) {
                    ForEach(AnalyzerNode.fftSizes, id: \.self) { Text("FFT \($0)").tag($0) }
                }
                Picker("แสดงผล", selection: $analyzer.displayMode) {
                    ForEach(SpectrumDisplayMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Smoothing", selection: $analyzer.smoothing) {
                    Text("ต่ำ").tag(Float(0.3))
                    Text("กลาง").tag(Float(0.6))
                    Text("สูง").tag(Float(0.85))
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityLabel("ตั้งค่า Analyzer")
        }
    }
}

// MARK: - Spectrum

struct SpectrumView: View {
    let snapshot: AnalyzerSnapshot
    let mode: SpectrumDisplayMode

    private let minDB: Float = -90

    var body: some View {
        Canvas { ctx, size in
            let grid = Color.white.opacity(0.12)
            let label = Color.white.opacity(0.5)

            for db in stride(from: -80.0, through: 0.0, by: 20.0) {
                let y = size.height * CGFloat(1 - (Float(db) - minDB) / -minDB)
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(p, with: .color(grid), lineWidth: 0.5)
                ctx.draw(Text("\(Int(db))").font(.system(size: 9)).foregroundColor(label),
                         at: CGPoint(x: 3, y: y - 6), anchor: .leading)
            }
            for f in [100.0, 1_000, 10_000] {
                let x = size.width * CGFloat(log(f / 20) / log(1_000))
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(p, with: .color(grid), lineWidth: 0.5)
                ctx.draw(Text(f >= 1_000 ? "\(Int(f / 1_000))k" : "\(Int(f))").font(.system(size: 9)).foregroundColor(label),
                         at: CGPoint(x: x + 2, y: size.height - 8), anchor: .leading)
            }

            let bins = snapshot.spectrum
            guard bins.count > 1 else { return }
            let step = size.width / CGFloat(bins.count)
            func y(_ db: Float) -> CGFloat {
                size.height * CGFloat(1 - (min(max(db, minDB), 0) - minDB) / -minDB)
            }

            switch mode {
            case .bars:
                for (i, db) in bins.enumerated() {
                    let top = y(db)
                    let rect = CGRect(x: CGFloat(i) * step + 0.5, y: top,
                                      width: max(step - 1, 1), height: size.height - top)
                    ctx.fill(Path(rect), with: .color(Color.accentColor.opacity(0.85)))
                }
            case .line:
                var line = Path()
                for (i, db) in bins.enumerated() {
                    let pt = CGPoint(x: (CGFloat(i) + 0.5) * step, y: y(db))
                    if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
                }
                var fill = line
                fill.addLine(to: CGPoint(x: size.width, y: size.height))
                fill.addLine(to: CGPoint(x: 0, y: size.height))
                fill.closeSubpath()
                ctx.fill(fill, with: .color(Color.accentColor.opacity(0.2)))
                ctx.stroke(line, with: .color(Color.accentColor), lineWidth: 1.5)
            }
        }
        .frame(height: 160)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("สเปกตรัมความถี่")
    }
}

// MARK: - Level meters

struct LevelMetersView: View {
    let level: LevelReading
    let onReset: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            meterRow("L", rms: level.rmsL, peak: level.peakL, hold: level.holdL)
            meterRow("R", rms: level.rmsR, peak: level.peakR, hold: level.holdR)

            HStack {
                Circle()
                    .fill(level.clipped ? Color.red : Color.secondary.opacity(0.3))
                    .frame(width: 10, height: 10)
                    .accessibilityLabel(level.clipped ? "ตรวจพบ clip" : "ไม่ clip")
                Text("TP max \(format(level.truePeakMax)) dBTP")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(level.truePeakMax > -1 ? Color.orange : .secondary)
                Spacer()
                Button("รีเซ็ต Peak", action: onReset).font(.caption).buttonStyle(.bordered)
            }

            correlationRow
        }
    }

    private func format(_ db: Float) -> String { db <= -119 ? "−∞" : String(format: "%.1f", db) }

    private func meterX(_ db: Float, width: CGFloat) -> CGFloat {
        let clamped = min(max(db, -60), 0)
        return width * CGFloat((clamped + 60) / 60)
    }

    private func meterRow(_ name: String, rms: Float, peak: Float, hold: Float) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.caption.bold()).frame(width: 14)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.2))
                    RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.9))
                        .frame(width: meterX(rms, width: w))
                    Rectangle().fill(peak > -3 ? Color.red : Color.green)
                        .frame(width: 2).offset(x: meterX(peak, width: w) - 1)
                    Rectangle().fill(Color.white.opacity(0.8))
                        .frame(width: 2).offset(x: meterX(hold, width: w) - 1)
                }
            }
            .frame(height: 12)
            Text(format(hold))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ระดับช่อง \(name)")
        .accessibilityValue("พีค \(format(hold)) เดซิเบล")
    }

    private var correlationRow: some View {
        HStack(spacing: 8) {
            Text("Ø").font(.caption.bold()).frame(width: 14)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.2))
                    Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1).offset(x: w / 2)
                    Circle()
                        .fill(level.correlation < 0 ? Color.orange : Color.green)
                        .frame(width: 10, height: 10)
                        .offset(x: w * CGFloat((level.correlation + 1) / 2) - 5)
                }
            }
            .frame(height: 12)
            Text(String(format: "%+.2f", level.correlation))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ความสัมพันธ์เฟสสเตอริโอ")
        .accessibilityValue(String(format: "%.2f", level.correlation))
    }
}

// MARK: - Loudness

struct LoudnessView: View {
    let level: LevelReading
    let onReset: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            value("Momentary", level.momentary)
            value("Short-term", level.shortTerm)
            value("Integrated", level.integrated)
            Button("รีเซ็ต", action: onReset).font(.caption).buttonStyle(.bordered)
        }
    }

    private func value(_ title: String, _ lufs: Double) -> some View {
        VStack(spacing: 2) {
            Text(lufs <= -150 ? "—" : String(format: "%.1f", lufs))
                .font(.title3.monospacedDigit().bold())
            Text("\(title) LUFS").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) LUFS")
        .accessibilityValue(lufs <= -150 ? "ไม่มีสัญญาณ" : String(format: "%.1f", lufs))
    }
}
