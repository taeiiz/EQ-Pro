import SwiftUI

// MARK: - แถบเล่นเพลง

/// ปุ่มเล่น/หยุด + แถบเลื่อนเวลา (ดู engine โดยตรงเพื่อให้เวลาเดินแบบสด)
struct ConsoleTransportBar: View {
    @EnvironmentObject private var style: ConsoleStyle
    @ObservedObject var engine: AudioEngineManager
    let onToggle: () -> Void
    let onSeek: (TimeInterval) -> Void

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    private var isPlaying: Bool { engine.state == .playing }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button(action: onToggle) {
                    Label(isPlaying ? "หยุด" : "เล่น", systemImage: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.green.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.green.opacity(0.7), lineWidth: 1))
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.currentTrack?.title ?? "ยังไม่ได้เลือกเพลง")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(isPlaying ? Color.green : Color.gray).frame(width: 7, height: 7)
                        Text(isPlaying ? "สัญญาณผ่าน DSP" : "ไม่มีสัญญาณ")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                skipButton(label: "⟲ 10", delta: -10)
                Text(TimeFormat.clock(scrubbing ? scrubValue : engine.currentTime))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 38)
                Slider(value: Binding(get: { scrubbing ? scrubValue : engine.currentTime },
                                      set: { scrubValue = $0 }),
                       in: 0...max(1, engine.duration),
                       onEditingChanged: { editing in
                           if editing {
                               scrubbing = true
                               scrubValue = engine.currentTime
                           } else {
                               onSeek(scrubValue)
                               scrubbing = false
                           }
                       })
                    .tint(style.skin.accent)
                Text(TimeFormat.clock(engine.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 38)
                skipButton(label: "10 ⟳", delta: 10)
            }
        }
    }

    private func skipButton(label: String, delta: TimeInterval) -> some View {
        Button {
            let target = min(max(engine.currentTime + delta, 0), max(0, engine.duration))
            onSeek(target)
        } label: {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(style.skin.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - EQ RACK

struct ConsoleEQRackSection: View {
    @EnvironmentObject private var style: ConsoleStyle
    @EnvironmentObject private var eq: GraphicEQNode
    @EnvironmentObject private var analyzer: AnalyzerNode
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode
    @EnvironmentObject private var player: PlayerViewModel

    @State private var holdingCompare = false
    @State private var bypassBeforeHold = false

    private let counts = [5, 10, 15, 30, 45, 60]

    var body: some View {
        VStack(spacing: 12) {
            ConsolePanel {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        ConsolePill(title: eq.isBypassed ? "EQ ปิด" : "EQ เปิด",
                                    dot: eq.isBypassed ? .gray : .green) {
                            eq.setBypassed(!eq.isBypassed)
                        }
                        compareButton
                        Spacer(minLength: 0)
                    }
                    ConsoleTransportBar(engine: player.engine,
                                        onToggle: { player.togglePlayPause() },
                                        onSeek: { player.seek(to: $0) })
                }
            }
            countChips
            racks
            metersPanel
        }
    }

    // MARK: ฟังก่อน-หลัง (กดค้าง = ข้าม EQ ชั่วคราว)

    private var compareButton: some View {
        HStack(spacing: 6) {
            Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
            Text("กดค้าง ฟังก่อน-หลัง")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(holdingCompare ? Color.orange.opacity(0.35) : Color.black.opacity(0.28), in: Capsule())
        .overlay(Capsule().stroke(Color.orange.opacity(0.8), lineWidth: 1))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !holdingCompare else { return }
                holdingCompare = true
                bypassBeforeHold = eq.isBypassed
                eq.setBypassed(true)
            }
            .onEnded { _ in
                holdingCompare = false
                eq.setBypassed(bypassBeforeHold)
            })
    }

    // MARK: จำนวนแบนด์

    private var countChips: some View {
        HStack(spacing: 6) {
            ForEach(counts, id: \.self) { count in
                Button {
                    eq.setBandCount(count)
                } label: {
                    Text("EQ \(count)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(eq.bandCount == count ? Color.white : Color.white.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(eq.bandCount == count ? Color.red.opacity(0.2) : Color.black.opacity(0.25),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9)
                            .stroke(eq.bandCount == count ? Color.red.opacity(0.9) : style.skin.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Rack

    @ViewBuilder
    private var racks: some View {
        if style.linkLR {
            rackPanel(title: "L+R", bank: .a, linked: true)
        } else {
            rackPanel(title: "L", bank: .a, linked: false)
            rackPanel(title: "R", bank: .b, linked: false)
        }
    }

    private func rackPanel(title: String, bank: EQBank, linked: Bool) -> some View {
        let n = eq.bandCount
        let allGains = bank == .a ? eq.gainsA : eq.gainsB
        let allMuted = bank == .a ? eq.mutedA : eq.mutedB
        let gains = Array(allGains.prefix(n))
        let muted = Array(allMuted.prefix(n))
        let freqs = eq.frequencies
        let paused = !analyzer.isRunning || style.led == .off
        return HStack(spacing: 6) {
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: linked ? 12 : 17, weight: .black, design: .rounded))
                    .foregroundStyle(style.skin.accent)
                Text("\(n)\nBAND\ndB")
                    .font(.system(size: 7, weight: .bold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(width: 32)
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: paused)) { _ in
                ConsoleRackCanvas(gains: gains, muted: muted, frequencies: freqs,
                                  glow: glowLevels(bank: bank, linked: linked, count: n),
                                  height: linked ? 220 : 150,
                                  onSet: { index, db in
                                      eq.setGain(band: index, db: db, bank: bank)
                                      if linked { eq.setGain(band: index, db: db, bank: .b) }
                                  },
                                  onReset: { index in
                                      eq.setGain(band: index, db: 0, bank: bank)
                                      if linked { eq.setGain(band: index, db: 0, bank: .b) }
                                  })
            }
        }
        .padding(8)
        .background(style.skin.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(style.skin.stroke, lineWidth: 1))
    }

    /// ระดับไฟ LED ต่อแบนด์จากสเปกตรัมหลัง DSP (หรือระดับรวมในโหมด VU)
    private func glowLevels(bank: EQBank, linked: Bool, count: Int) -> [Float] {
        switch style.led {
        case .off:
            return []
        case .vu:
            let snap = analyzer.snapshot()
            let db: Float = linked ? max(snap.level.peakL, snap.level.peakR)
                                   : (bank == .a ? snap.level.peakL : snap.level.peakR)
            let f = min(max((db + 60) / 60, 0), 1)
            return Array(repeating: f, count: count)
        case .spectrum:
            let spectrum = analyzer.snapshot().spectrum
            guard !spectrum.isEmpty else { return [] }
            let freqs = eq.frequencies
            var out: [Float] = []
            out.reserveCapacity(count)
            for i in 0..<min(count, freqs.count) {
                let pos = log(max(freqs[i], 20) / 20) / log(1000)
                let idx = min(max(Int((pos * Float(spectrum.count - 1)).rounded()), 0), spectrum.count - 1)
                out.append(min(max((spectrum[idx] + 80) / 80, 0), 1))
            }
            return out
        }
    }

    // MARK: มิเตอร์ + ปุ่มหมุน

    private var metersPanel: some View {
        ConsolePanel {
            VStack(spacing: 10) {
                TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !analyzer.isRunning)) { _ in
                    meterRows
                }
                Divider().background(style.skin.stroke)
                HStack(spacing: 12) {
                    ConsoleKnob(title: "INPUT",
                                value: Binding(get: { eq.preampDB }, set: { eq.setPreamp(db: $0) }),
                                range: -24...12, defaultValue: 0) { String(format: "%.1f dB", $0) }
                    ConsoleKnob(title: "CEILING",
                                value: Binding(get: { limiter.settings.ceilingDB },
                                               set: { v in limiter.update { $0.ceilingDB = v } }),
                                range: -12...0, defaultValue: -1) { String(format: "%.1f dBFS", $0) }
                }
            }
        }
    }

    private var meterRows: some View {
        let level = analyzer.snapshot().level
        let compressor = dynamics.reductionDB(.compressor)
        let bandMax = (0..<5).map { dynamics.reductionDB(.band($0)) }.max() ?? 0
        let reduction = max(compressor, bandMax)
        return VStack(spacing: 7) {
            ConsoleMeterBar(label: "OUT L", fraction: Double(min(max((level.peakL + 60) / 60, 0), 1)),
                            valueText: level.peakL <= -90 ? "—" : String(format: "%.1f", level.peakL))
            ConsoleMeterBar(label: "OUT R", fraction: Double(min(max((level.peakR + 60) / 60, 0), 1)),
                            valueText: level.peakR <= -90 ? "—" : String(format: "%.1f", level.peakR))
            ConsoleMeterBar(label: "GR", fraction: Double(min(max(reduction / 20, 0), 1)),
                            valueText: String(format: "%.1f", reduction), isReduction: true)
        }
    }
}
