import SwiftUI

private func hzText(_ hz: Float) -> String {
    hz >= 1000 ? String(format: "%.1fk", hz / 1000) : String(format: "%.0f", hz)
}

private func bandNames(_ count: Int) -> [String] {
    switch count {
    case 3: return ["LOW", "MID", "HIGH"]
    case 4: return ["LOW", "LO-MID", "HI-MID", "HIGH"]
    default: return ["LOW", "LO-MID", "MID", "HI-MID", "HIGH"]
    }
}

// MARK: - DYNAMICS

struct ConsoleDynamicsSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode

    @State private var selectedBand = 0

    private var bandCount: Int { dynamics.settings.multiband.bandCount }
    private var activeBand: Int { min(selectedBand, bandCount - 1) }

    var body: some View {
        VStack(spacing: 12) {
            topPanel
            multibandPanel
            compressorPanel
            gatePanel
            limiterPanel
        }
    }

    // MARK: ปุ่มหลัก

    private var topPanel: some View {
        ConsolePanel(title: "DYNAMICS",
                     subtitle: "คอมเพรสเซอร์หลายย่าน + ดีเทคเตอร์ป้องกันเสียงแตก") {
            HStack(spacing: 8) {
                ConsolePill(title: "MBC", dot: dynamics.settings.multiband.isEnabled ? .green : .gray) {
                    dynamics.update { $0.multiband.isEnabled.toggle() }
                }
                ConsolePill(title: dynamics.settings.isBypassed ? "ข้ามทั้งหมด" : "ทำงานอยู่",
                            dot: dynamics.settings.isBypassed ? .orange : .green) {
                    dynamics.update { $0.isBypassed.toggle() }
                }
                ConsolePill(title: "LIMITER", dot: limiter.settings.isEnabled ? .green : .gray) {
                    limiter.update { $0.isEnabled.toggle() }
                }
            }
            if !dynamics.isDSPAvailable {
                Label("สร้างตัวประมวลผล Dynamics ไม่สำเร็จ ค่าที่ปรับจะไม่มีผลต่อเสียง", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: Multiband

    private func bandBinding(_ keyPath: WritableKeyPath<BandDynamicsSettings, Float>) -> Binding<Float> {
        let index = activeBand
        return Binding(get: { dynamics.settings.multiband.bands[index][keyPath: keyPath] },
                       set: { v in dynamics.update { $0.multiband.bands[index][keyPath: keyPath] = v } })
    }

    private var multibandPanel: some View {
        ConsolePanel(title: "MULTIBAND COMPRESSOR", subtitle: "เลือกจำนวนย่านและย่านที่จะปรับ") {
            HStack(spacing: 6) {
                ForEach([3, 4, 5], id: \.self) { count in
                    Button {
                        dynamics.setBandCount(count)
                    } label: {
                        chipLabel("\(count) ย่าน", selected: bandCount == count)
                    }
                    .buttonStyle(.plain)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(bandNames(bandCount).enumerated()), id: \.offset) { index, name in
                        Button {
                            selectedBand = index
                        } label: {
                            chipLabel(name, selected: activeBand == index)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 8) {
                ConsolePill(title: "เปิดย่านนี้",
                            dot: dynamics.settings.multiband.bands[activeBand].isBypassed ? .gray : .green) {
                    let index = activeBand
                    dynamics.update { $0.multiband.bands[index].isBypassed.toggle() }
                }
                Text(bandRangeText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                ConsoleMeterBar(label: "GR",
                                fraction: Double(min(max(dynamics.reductionDB(.band(activeBand)) / 20, 0), 1)),
                                valueText: String(format: "%.1f", dynamics.reductionDB(.band(activeBand))),
                                isReduction: true)
            }
            ConsoleFaderGrid(columns: 5) {
                ConsoleStripFader("THRESH", value: bandBinding(\.thresholdDB), range: -60...0, defaultValue: -24) {
                    String(format: "%.0f dB", $0)
                }
                ConsoleStripFader("RATIO", value: bandBinding(\.ratio), range: 1...20, defaultValue: 3) {
                    String(format: "%.1f:1", $0)
                }
                ConsoleStripFader("ATTACK", value: bandBinding(\.attackMS), range: 0.5...200, defaultValue: 15, logScale: true) {
                    String(format: "%.0f ms", $0)
                }
                ConsoleStripFader("RELEASE", value: bandBinding(\.releaseMS), range: 5...2000, defaultValue: 150, logScale: true) {
                    String(format: "%.0f ms", $0)
                }
                ConsoleStripFader("MAKEUP", value: bandBinding(\.makeupDB), range: -12...12, defaultValue: 0) {
                    String(format: "%+.1f", $0)
                }
            }
        }
    }

    private var bandRangeText: String {
        let xo = dynamics.settings.multiband.crossovers
        let i = activeBand
        let low = i == 0 ? "20" : hzText(xo[i - 1])
        let high = i >= bandCount - 1 ? "20k" : hzText(xo[i])
        return "\(low) – \(high) Hz"
    }

    // MARK: Compressor

    private func compBinding(_ keyPath: WritableKeyPath<CompressorSettings, Float>) -> Binding<Float> {
        Binding(get: { dynamics.settings.compressor[keyPath: keyPath] },
                set: { v in dynamics.update { $0.compressor[keyPath: keyPath] = v } })
    }

    private var compressorPanel: some View {
        ConsolePanel(title: "COMPRESSOR", subtitle: "คุมเสียงดัง-เบาทั้งเพลง") {
            ConsolePill(title: dynamics.settings.compressor.isEnabled ? "COMP เปิด" : "COMP ปิด",
                        dot: dynamics.settings.compressor.isEnabled ? .green : .gray) {
                dynamics.update { $0.compressor.isEnabled.toggle() }
            }
            ConsoleFaderGrid(columns: 4) {
                ConsoleStripFader("THRESH", value: compBinding(\.thresholdDB), range: -60...0, defaultValue: -18) {
                    String(format: "%.0f dBFS", $0)
                }
                ConsoleStripFader("RATIO", value: compBinding(\.ratio), range: 1...20, defaultValue: 4) {
                    String(format: "%.1f:1", $0)
                }
                ConsoleStripFader("KNEE", value: compBinding(\.kneeDB), range: 0...24, defaultValue: 6) {
                    String(format: "%+.1f dB", $0)
                }
                ConsoleStripFader("ATTACK", value: compBinding(\.attackMS), range: 0.1...200, defaultValue: 10, logScale: true) {
                    String(format: "%.0f ms", $0)
                }
                ConsoleStripFader("RELEASE", value: compBinding(\.releaseMS), range: 5...2000, defaultValue: 100, logScale: true) {
                    String(format: "%.0f ms", $0)
                }
                ConsoleStripFader("MAKEUP", value: compBinding(\.makeupDB), range: 0...24, defaultValue: 0) {
                    String(format: "%.1f dB", $0)
                }
            }
        }
    }

    // MARK: Gate

    private func gateBinding(_ keyPath: WritableKeyPath<GateSettings, Float>) -> Binding<Float> {
        Binding(get: { dynamics.settings.gate[keyPath: keyPath] },
                set: { v in dynamics.update { $0.gate[keyPath: keyPath] = v } })
    }

    private var gatePanel: some View {
        ConsolePanel(title: "GATE", subtitle: "ตัดเสียงเบามาก (เสียงรบกวน) ให้เงียบ") {
            ConsolePill(title: dynamics.settings.gate.isEnabled ? "GATE เปิด" : "GATE ปิด",
                        dot: dynamics.settings.gate.isEnabled ? .green : .gray) {
                dynamics.update { $0.gate.isEnabled.toggle() }
            }
            ConsoleFaderGrid(columns: 5) {
                ConsoleStripFader("THRESH", value: gateBinding(\.thresholdDB), range: -80...0, defaultValue: -50) {
                    String(format: "%.0f dB", $0)
                }
                ConsoleStripFader("ATTACK", value: gateBinding(\.attackMS), range: 0.1...100, defaultValue: 1, logScale: true) {
                    String(format: "%.1f ms", $0)
                }
                ConsoleStripFader("HOLD", value: gateBinding(\.holdMS), range: 0...500, defaultValue: 50) {
                    String(format: "%.0f ms", $0)
                }
                ConsoleStripFader("RELEASE", value: gateBinding(\.releaseMS), range: 5...2000, defaultValue: 150, logScale: true) {
                    String(format: "%.0f ms", $0)
                }
                ConsoleStripFader("RANGE", value: gateBinding(\.rangeDB), range: 0...80, defaultValue: 40) {
                    String(format: "%.0f dB", $0)
                }
            }
        }
    }

    // MARK: Limiter

    private var limiterPanel: some View {
        ConsolePanel(title: "LIMITER", subtitle: "กันเสียงแตกก่อนออกลำโพง") {
            ConsolePill(title: limiter.settings.isEnabled ? "LIMITER เปิด" : "LIMITER ปิด",
                        dot: limiter.settings.isEnabled ? .green : .gray) {
                limiter.update { $0.isEnabled.toggle() }
            }
            ConsoleFaderGrid(columns: 4) {
                ConsoleStripFader("CEILING",
                                  value: Binding(get: { limiter.settings.ceilingDB },
                                                 set: { v in limiter.update { $0.ceilingDB = v } }),
                                  range: -12...0, defaultValue: -1) {
                    String(format: "%.1f dBFS", $0)
                }
                ConsoleStripFader("RELEASE",
                                  value: Binding(get: { limiter.settings.releaseMS },
                                                 set: { v in limiter.update { $0.releaseMS = v } }),
                                  range: 10...1000, defaultValue: 80, logScale: true) {
                    String(format: "%.0f ms", $0)
                }
            }
        }
    }

    private func chipLabel(_ text: String, selected: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.7))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(selected ? Color.red.opacity(0.2) : Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
    }
}

// MARK: - FX RACK

struct ConsoleFXSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var effects: EffectsNode
    @EnvironmentObject private var dynamics: DynamicsNode

    /// เฟเดอร์เอฟเฟกต์: ขยับแล้วเปิดโมดูลนั้นให้อัตโนมัติ
    private func fx(_ value: WritableKeyPath<EffectsSettings, Float>,
                    enable: WritableKeyPath<EffectsSettings, Bool>) -> Binding<Float> {
        Binding(get: { effects.settings[keyPath: value] },
                set: { v in effects.update { $0[keyPath: value] = v; $0[keyPath: enable] = true } })
    }

    private func percent(_ v: Float) -> String { String(format: "%.0f%%", v * 100) }

    var body: some View {
        VStack(spacing: 12) {
            togglesPanel
            rackPanel
            ambiencePanel
        }
    }

    private var togglesPanel: some View {
        ConsolePanel(title: "FX RACK", subtitle: "เบส · สเตอริโอ · ลดเสียงซ่า · ก้อง · เอคโค่ (ขยับเฟเดอร์เพื่อเปิดอัตโนมัติ)") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ConsolePill(title: "BASS", dot: effects.settings.bass.isEnabled ? .green : .gray) {
                        effects.update { $0.bass.isEnabled.toggle() }
                    }
                    ConsolePill(title: "WIDENER", dot: effects.settings.stereo.isEnabled ? .green : .gray) {
                        effects.update { $0.stereo.isEnabled.toggle() }
                    }
                    ConsolePill(title: "DE-ESSER", dot: dynamics.settings.deesser.isEnabled ? .green : .gray) {
                        dynamics.update { $0.deesser.isEnabled.toggle() }
                    }
                    ConsolePill(title: "REVERB", dot: effects.settings.reverb.isEnabled ? .green : .gray) {
                        effects.update { $0.reverb.isEnabled.toggle() }
                    }
                    ConsolePill(title: "DELAY", dot: effects.settings.delay.isEnabled ? .green : .gray) {
                        effects.update { $0.delay.isEnabled.toggle() }
                    }
                    ConsolePill(title: "CHORUS", dot: effects.settings.chorus.isEnabled ? .green : .gray) {
                        effects.update { $0.chorus.isEnabled.toggle() }
                    }
                }
            }
        }
    }

    private var rackPanel: some View {
        ConsolePanel {
            ConsoleFaderGrid(columns: 4) {
                ConsoleStripFader("BASS AMT", value: fx(\.bass.amount, enable: \.bass.isEnabled), range: 0...1, defaultValue: 0.5) {
                    effects.settings.bass.isEnabled ? percent($0) : "OFF"
                }
                ConsoleStripFader("BASS DRIVE", value: fx(\.bass.drive, enable: \.bass.isEnabled), range: 0...1, defaultValue: 0.5) {
                    effects.settings.bass.isEnabled ? percent($0) : "OFF"
                }
                ConsoleStripFader("BASS FREQ", value: fx(\.bass.frequencyHz, enable: \.bass.isEnabled), range: 40...200, defaultValue: 80) {
                    effects.settings.bass.isEnabled ? String(format: "%.0f Hz", $0) : "OFF"
                }
                ConsoleStripFader("WIDENER", value: fx(\.stereo.widthPercent, enable: \.stereo.isEnabled), range: 0...200, defaultValue: 100) {
                    effects.settings.stereo.isEnabled ? String(format: "%.0f%%", $0) : "OFF"
                }
                ConsoleStripFader("DE-ESS THR",
                                  value: Binding(get: { dynamics.settings.deesser.thresholdDB },
                                                 set: { v in dynamics.update { $0.deesser.thresholdDB = v; $0.deesser.isEnabled = true } }),
                                  range: -60...0, defaultValue: -30) {
                    dynamics.settings.deesser.isEnabled ? String(format: "%.1f dB", $0) : "OFF"
                }
                ConsoleStripFader("DE-ESS FREQ",
                                  value: Binding(get: { dynamics.settings.deesser.frequencyHz },
                                                 set: { v in dynamics.update { $0.deesser.frequencyHz = v; $0.deesser.isEnabled = true } }),
                                  range: 2000...12000, defaultValue: 6500, logScale: true) {
                    dynamics.settings.deesser.isEnabled ? String(format: "%.1fk", $0 / 1000) : "OFF"
                }
                ConsoleStripFader("DE-ESS RATIO",
                                  value: Binding(get: { dynamics.settings.deesser.ratio },
                                                 set: { v in dynamics.update { $0.deesser.ratio = v; $0.deesser.isEnabled = true } }),
                                  range: 1...20, defaultValue: 4) {
                    dynamics.settings.deesser.isEnabled ? String(format: "%.1f:1", $0) : "OFF"
                }
            }
        }
    }

    private var ambiencePanel: some View {
        ConsolePanel(title: "AMBIENCE", subtitle: "ความก้อง เอคโค่ และคอรัส") {
            ConsoleFaderGrid(columns: 4) {
                ConsoleStripFader("REVERB MIX", value: fx(\.reverb.mix, enable: \.reverb.isEnabled), range: 0...1, defaultValue: 0.25) {
                    effects.settings.reverb.isEnabled ? percent($0) : "OFF"
                }
                ConsoleStripFader("ROOM", value: fx(\.reverb.roomSize, enable: \.reverb.isEnabled), range: 0...1, defaultValue: 0.5) {
                    effects.settings.reverb.isEnabled ? percent($0) : "OFF"
                }
                ConsoleStripFader("DELAY MIX", value: fx(\.delay.mix, enable: \.delay.isEnabled), range: 0...1, defaultValue: 0.3) {
                    effects.settings.delay.isEnabled ? percent($0) : "OFF"
                }
                ConsoleStripFader("DELAY TIME", value: fx(\.delay.timeMS, enable: \.delay.isEnabled), range: 1...2000, defaultValue: 350, logScale: true) {
                    effects.settings.delay.isEnabled ? String(format: "%.0f ms", $0) : "OFF"
                }
                ConsoleStripFader("FEEDBACK", value: fx(\.delay.feedback, enable: \.delay.isEnabled), range: 0...0.95, defaultValue: 0.35) {
                    effects.settings.delay.isEnabled ? percent($0) : "OFF"
                }
                ConsoleStripFader("CHORUS MIX", value: fx(\.chorus.mix, enable: \.chorus.isEnabled), range: 0...1, defaultValue: 0.5) {
                    effects.settings.chorus.isEnabled ? percent($0) : "OFF"
                }
            }
        }
    }
}

// MARK: - XOVER

struct ConsoleCrossoverSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var dynamics: DynamicsNode

    private var bandCount: Int { dynamics.settings.multiband.bandCount }

    private let palette: [Color] = [.red, .orange, .yellow, .green, .cyan]

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel(title: "CROSSOVER", subtitle: "จุดตัดความถี่ของคอมเพรสเซอร์หลายย่าน (MBC)") {
                HStack(spacing: 8) {
                    ConsolePill(title: "MBC", dot: dynamics.settings.multiband.isEnabled ? .green : .gray) {
                        dynamics.update { $0.multiband.isEnabled.toggle() }
                    }
                    ForEach([3, 4, 5], id: \.self) { count in
                        Button {
                            dynamics.setBandCount(count)
                        } label: {
                            Text("\(count) ย่าน")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(bandCount == count ? Color.white : Color.white.opacity(0.7))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(bandCount == count ? Color.red.opacity(0.2) : Color.black.opacity(0.25),
                                            in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(bandCount == count ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                bandDiagram
                ConsoleFaderGrid(columns: max(1, bandCount - 1)) {
                    ForEach(0..<(bandCount - 1), id: \.self) { index in
                        ConsoleStripFader("XOVER \(index + 1)",
                                          value: Binding(get: { dynamics.settings.multiband.crossovers[index] },
                                                         set: { v in dynamics.update { $0.multiband.crossovers[index] = v } }),
                                          range: 40...16000,
                                          defaultValue: MultibandSettings.defaultCrossovers(bandCount: bandCount)[index],
                                          logScale: true) {
                            hzText($0) + " Hz"
                        }
                    }
                }
            }
        }
    }

    /// แถบแสดงย่านความถี่บนแกน log 20 Hz – 20 kHz
    private var bandDiagram: some View {
        let crossovers = Array(dynamics.settings.multiband.crossovers.prefix(max(0, bandCount - 1)))
        let names = bandNames(bandCount)
        return Canvas { ctx, size in
            func x(_ hz: Float) -> CGFloat {
                let f = log(max(hz, 20) / 20) / log(1000)
                return CGFloat(min(max(f, 0), 1)) * size.width
            }
            var edges: [Float] = [20]
            edges.append(contentsOf: crossovers)
            edges.append(20000)
            for i in 0..<(edges.count - 1) {
                let x0 = x(edges[i])
                let x1 = x(edges[i + 1])
                let rect = CGRect(x: x0 + 1, y: 0, width: max(1, x1 - x0 - 2), height: size.height)
                let color = palette[i % palette.count]
                ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(color.opacity(0.28)))
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(color.opacity(0.8)), lineWidth: 1)
                if i < names.count {
                    ctx.draw(Text(names[i]).font(.system(size: 9, weight: .bold)).foregroundColor(Color.white.opacity(0.9)),
                             at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
                }
            }
        }
        .frame(height: 38)
    }
}
