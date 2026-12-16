import SwiftUI

struct EffectsView: View {
    @EnvironmentObject private var effects: EffectsNode

    private func bind<T>(_ keyPath: WritableKeyPath<EffectsSettings, T>) -> Binding<T> {
        Binding(get: { effects.settings[keyPath: keyPath] },
                set: { v in effects.update { $0[keyPath: keyPath] = v } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DSPStudioHeader(eyebrow: "Audio Processing Suite", title: "Effects Rack", subtitle: "SPATIAL · MODULATION · TIME FX", icon: "slider.horizontal.3")
                    if !effects.isDSPAvailable {
                        Label("สร้างตัวประมวลผล Effects ไม่สำเร็จ เสียงจะไม่ถูกปรับ", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }

                    NavigationLink {
                        EffectsOrderView()
                    } label: {
                        HStack {
                            Label("ลำดับโมดูลในสาย", systemImage: "arrow.up.arrow.down")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    bassCard
                    stereoCard
                    crossfeedCard
                    chorusCard
                    flangerCard
                    phaserCard
                    delayCard
                    reverbCard
                    timePitchCard

                    AnalyzerPanel()

                    Button(role: .destructive) { effects.resetAll() } label: {
                        Label("รีเซ็ตเอฟเฟกต์ทั้งหมด", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
            .background(Color(red: 0.035, green: 0.055, blue: 0.09).ignoresSafeArea())
            .navigationTitle("Effects")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var bassCard: some View {
        DynamicsCard(title: "Bass Enhancer", isOn: bind(\.bass.isEnabled)) {
            DSPModuleGraph(title: "Bass contour", detail: "กราฟ low-shelf โดยประมาณตาม Frequency, Drive และ Amount", style: .lowShelf, values: [effects.settings.bass.frequencyHz, effects.settings.bass.drive, effects.settings.bass.amount], enabled: effects.settings.bass.isEnabled)
            ParamSlider(title: "Frequency", value: bind(\.bass.frequencyHz), range: 40...200, unit: "Hz", decimals: 0, logScale: true)
            ParamSlider(title: "Drive", value: bind(\.bass.drive), range: 0...1, decimals: 2)
            ParamSlider(title: "Amount", value: bind(\.bass.amount), range: 0...1, decimals: 2)
        }
    }

    private var stereoCard: some View {
        DynamicsCard(title: "Stereo Widener / Mid-Side", isOn: bind(\.stereo.isEnabled)) {
            DSPModuleGraph(title: "Stereo field", detail: "ภาพระดับ Mid/Side จาก Width และ Gain ที่ตั้งไว้", style: .stereo, values: [effects.settings.stereo.widthPercent, effects.settings.stereo.midGainDB, effects.settings.stereo.sideGainDB], enabled: effects.settings.stereo.isEnabled)
            ParamSlider(title: "Width", value: bind(\.stereo.widthPercent), range: 0...200, unit: "%", decimals: 0, step: 1)
            ParamSlider(title: "Mid gain", value: bind(\.stereo.midGainDB), range: -12...12, unit: "dB", step: 0.5)
            ParamSlider(title: "Side gain", value: bind(\.stereo.sideGainDB), range: -12...12, unit: "dB", step: 0.5)
            Text("Width 0% = โมโน · 100% = ปกติ · 200% = กว้างสุด")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var crossfeedCard: some View {
        DynamicsCard(title: "Crossfeed (หูฟัง)", isOn: bind(\.crossfeed.isEnabled)) {
            DSPModuleGraph(title: "Crossfeed contour", detail: "การตอบสนองโดยประมาณตาม Cutoff และ Feed level", style: .highPass, values: [effects.settings.crossfeed.cutoffHz, effects.settings.crossfeed.feedDB], enabled: effects.settings.crossfeed.isEnabled)
            ParamSlider(title: "Cutoff", value: bind(\.crossfeed.cutoffHz), range: 300...1500, unit: "Hz", decimals: 0, logScale: true)
            ParamSlider(title: "Feed level", value: bind(\.crossfeed.feedDB), range: -15...0, unit: "dB", step: 0.5)
            Text("ผสมเสียงข้างตรงข้ามเล็กน้อย ลดความรู้สึกเสียงอยู่ในหัว (เลียนแบบการฟังลำโพง)")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var chorusCard: some View {
        DynamicsCard(title: "Chorus", isOn: bind(\.chorus.isEnabled)) {
            DSPModuleGraph(title: "Modulation", detail: "ภาพการแกว่งของ Delay ตาม Rate, Depth และ Mix", style: .modulation, values: [effects.settings.chorus.rateHz, effects.settings.chorus.depthMS / 10, effects.settings.chorus.mix], enabled: effects.settings.chorus.isEnabled)
            ParamSlider(title: "Rate", value: bind(\.chorus.rateHz), range: 0.05...5, unit: "Hz", decimals: 2, logScale: true)
            ParamSlider(title: "Delay", value: bind(\.chorus.delayMS), range: 10...40, unit: "ms")
            ParamSlider(title: "Depth", value: bind(\.chorus.depthMS), range: 0...10, unit: "ms")
            ParamSlider(title: "Mix", value: bind(\.chorus.mix), range: 0...1, decimals: 2)
        }
    }

    private var flangerCard: some View {
        DynamicsCard(title: "Flanger", isOn: bind(\.flanger.isEnabled)) {
            DSPModuleGraph(title: "Modulation + feedback", detail: "รูปแบบการกวาด Delay ตาม Rate, Depth และ Mix", style: .modulation, values: [effects.settings.flanger.rateHz, effects.settings.flanger.depthMS / 5, effects.settings.flanger.mix], enabled: effects.settings.flanger.isEnabled)
            ParamSlider(title: "Rate", value: bind(\.flanger.rateHz), range: 0.05...5, unit: "Hz", decimals: 2, logScale: true)
            ParamSlider(title: "Delay", value: bind(\.flanger.delayMS), range: 0.5...10, unit: "ms")
            ParamSlider(title: "Depth", value: bind(\.flanger.depthMS), range: 0...5, unit: "ms")
            ParamSlider(title: "Feedback", value: bind(\.flanger.feedback), range: -0.95...0.95, decimals: 2)
            ParamSlider(title: "Mix", value: bind(\.flanger.mix), range: 0...1, decimals: 2)
        }
    }

    private var phaserCard: some View {
        DynamicsCard(title: "Phaser", isOn: bind(\.phaser.isEnabled)) {
            DSPModuleGraph(title: "Phase sweep", detail: "ภาพการกวาดเฟสโดยประมาณตาม Rate, Depth และ Mix", style: .modulation, values: [effects.settings.phaser.rateHz, effects.settings.phaser.depth, effects.settings.phaser.mix], enabled: effects.settings.phaser.isEnabled)
            ParamSlider(title: "Rate", value: bind(\.phaser.rateHz), range: 0.05...5, unit: "Hz", decimals: 2, logScale: true)
            ParamSlider(title: "Depth", value: bind(\.phaser.depth), range: 0...1, decimals: 2)
            ParamSlider(title: "Center", value: bind(\.phaser.centerHz), range: 100...4000, unit: "Hz", decimals: 0, logScale: true)
            ParamSlider(title: "Feedback", value: bind(\.phaser.feedback), range: -0.9...0.9, decimals: 2)
            ParamSlider(title: "Mix", value: bind(\.phaser.mix), range: 0...1, decimals: 2)
        }
    }

    private var delayCard: some View {
        DynamicsCard(title: "Delay / Echo", isOn: bind(\.delay.isEnabled)) {
            DSPModuleGraph(title: "Echo decay", detail: "ภาพระดับเสียงสะท้อนตาม Feedback และ Mix ไม่ใช่ waveform ที่วัดจากเอาต์พุต", style: .echo, values: [effects.settings.delay.feedback, effects.settings.delay.mix], enabled: effects.settings.delay.isEnabled)
            ParamSlider(title: "Time", value: bind(\.delay.timeMS), range: 1...2000, unit: "ms", decimals: 0, logScale: true)
            ParamSlider(title: "Feedback", value: bind(\.delay.feedback), range: 0...0.95, decimals: 2)
            ParamSlider(title: "Feedback low-pass", value: bind(\.delay.lowpassHz), range: 500...16000, unit: "Hz", decimals: 0, logScale: true)
            ParamSlider(title: "Mix", value: bind(\.delay.mix), range: 0...1, decimals: 2)
        }
    }

    private var reverbCard: some View {
        DynamicsCard(title: "Reverb", isOn: bind(\.reverb.isEnabled)) {
            DSPModuleGraph(title: "Reverb decay", detail: "ภาพการสลายตัวของห้องจำลองตาม Room size และ Mix", style: .echo, values: [effects.settings.reverb.roomSize, effects.settings.reverb.mix], enabled: effects.settings.reverb.isEnabled)
            ParamSlider(title: "Room size", value: bind(\.reverb.roomSize), range: 0...1, decimals: 2)
            ParamSlider(title: "Damping", value: bind(\.reverb.damping), range: 0...1, decimals: 2)
            ParamSlider(title: "Pre-delay", value: bind(\.reverb.preDelayMS), range: 0...200, unit: "ms", decimals: 0, step: 1)
            ParamSlider(title: "Mix (wet/dry)", value: bind(\.reverb.mix), range: 0...1, decimals: 2)
        }
    }

    private var timePitchCard: some View {
        DynamicsCard(title: "Pitch / Time-stretch", isOn: bind(\.timePitch.isEnabled)) {
            DSPModuleGraph(title: "Rate / pitch mapping", detail: "เส้นแสดงความสัมพันธ์ของความเร็วและ Pitch ที่เลือก", style: .pitch, values: [effects.settings.timePitch.rate, effects.settings.timePitch.pitchCents], enabled: effects.settings.timePitch.isEnabled)
            ParamSlider(title: "Speed (rate)", value: bind(\.timePitch.rate), range: 0.5...2, unit: "×", decimals: 2, logScale: true)
            ParamSlider(title: "Pitch", value: bind(\.timePitch.pitchCents), range: -2400...2400, unit: "cents", decimals: 0, step: 25)
            HStack {
                Button("รีเซ็ตความเร็ว") { effects.update { $0.timePitch.rate = 1 } }
                Button("รีเซ็ตพิตช์") { effects.update { $0.timePitch.pitchCents = 0 } }
            }
            .buttonStyle(.bordered)
            Text("เปลี่ยนความเร็วโดยไม่เปลี่ยนพิตช์ (หรือกลับกัน) · เวลาเล่นบน Player จะเดินเร็ว/ช้าตามความเร็ว")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// จัดลำดับโมดูลของ Effects (ลากเพื่อเรียงใหม่)
struct EffectsOrderView: View {
    @EnvironmentObject private var effects: EffectsNode

    var body: some View {
        List {
            Section {
                ForEach(effects.settings.order, id: \.self) { raw in
                    let module = EffectModuleID(rawValue: raw)
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                        Text(module?.title ?? "—")
                        Spacer()
                        if isEnabled(module) {
                            Text("เปิด").font(.caption).foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .onMove { effects.moveModule(from: $0, to: $1) }
            } footer: {
                Text("เสียงผ่านโมดูลจากบนลงล่าง เช่น วาง Reverb ก่อน/หลัง Delay จะได้เสียงต่างกัน")
            }
            Section {
                Button("คืนลำดับเริ่มต้น") { effects.resetOrder() }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("ลำดับโมดูล")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }

    private func isEnabled(_ module: EffectModuleID?) -> Bool {
        let s = effects.settings
        switch module {
        case .bass: return s.bass.isEnabled
        case .stereo: return s.stereo.isEnabled
        case .crossfeed: return s.crossfeed.isEnabled
        case .chorus: return s.chorus.isEnabled
        case .flanger: return s.flanger.isEnabled
        case .phaser: return s.phaser.isEnabled
        case .delay: return s.delay.isEnabled
        case .reverb: return s.reverb.isEnabled
        case .none: return false
        }
    }
}
