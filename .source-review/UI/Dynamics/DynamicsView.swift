import SwiftUI

struct DynamicsView: View {
    @EnvironmentObject private var dynamics: DynamicsNode
    @EnvironmentObject private var limiter: LimiterNode

    @State private var selectedBand = 0

    // Binding ไปยังค่าใน DynamicsSettings / LimiterSettings
    private func bind<T>(_ keyPath: WritableKeyPath<DynamicsSettings, T>) -> Binding<T> {
        Binding(get: { dynamics.settings[keyPath: keyPath] },
                set: { v in dynamics.update { $0[keyPath: keyPath] = v } })
    }

    private func bindLimiter<T>(_ keyPath: WritableKeyPath<LimiterSettings, T>) -> Binding<T> {
        Binding(get: { limiter.settings[keyPath: keyPath] },
                set: { v in limiter.update { $0[keyPath: keyPath] = v } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DSPStudioHeader(eyebrow: "Audio Processing Suite", title: "Dynamics", subtitle: "GATE · COMPRESSOR · MULTIBAND · LIMITER", icon: "waveform.path.ecg")
                    if !dynamics.isDSPAvailable || !limiter.isDSPAvailable {
                        Label("สร้างตัวประมวลผล Dynamics ไม่สำเร็จ เสียงจะไม่ถูกปรับ", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }

                    Toggle("Bypass Dynamics ทั้งหมด (ยกเว้น Limiter)", isOn: bind(\.isBypassed))
                        .padding(.horizontal, 4)

                    Group {
                        compressorCard
                        multibandCard
                        gateCard
                        deesserCard
                    }
                    .opacity(dynamics.settings.isBypassed ? 0.5 : 1)

                    limiterCard

                    AnalyzerPanel()

                    Button(role: .destructive) { dynamics.resetAll() } label: {
                        Label("รีเซ็ต Dynamics", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
            .background(Color(red: 0.035, green: 0.055, blue: 0.09).ignoresSafeArea())
            .navigationTitle("Dynamics")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Compressor
    private var compressorCard: some View {
        DynamicsCard(title: "Compressor", isOn: bind(\.compressor.isEnabled),
                     meter: { dynamics.reductionDB(.compressor) }) {
            CompressorCurveView(settings: dynamics.settings.compressor)
            DSPModuleGraph(title: "Compressor transfer", detail: "กราฟ Input → Output คำนวณจาก Threshold และ Ratio", style: .dynamics, values: [dynamics.settings.compressor.thresholdDB, dynamics.settings.compressor.ratio], enabled: dynamics.settings.compressor.isEnabled)
            ParamSlider(title: "Threshold", value: bind(\.compressor.thresholdDB), range: -60...0, unit: "dB", step: 0.5)
            ParamSlider(title: "Ratio", value: bind(\.compressor.ratio), range: 1...20, unit: ": 1", step: 0.5)
            ParamSlider(title: "Attack", value: bind(\.compressor.attackMS), range: 0.1...200, unit: "ms", logScale: true)
            ParamSlider(title: "Release", value: bind(\.compressor.releaseMS), range: 5...2000, unit: "ms", decimals: 0, logScale: true)
            ParamSlider(title: "Knee", value: bind(\.compressor.kneeDB), range: 0...24, unit: "dB", step: 0.5)
            ParamSlider(title: "Makeup gain", value: bind(\.compressor.makeupDB), range: 0...24, unit: "dB", step: 0.5)
            Picker("Detector", selection: bind(\.compressor.useRMS)) {
                Text("Peak").tag(false)
                Text("RMS").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - Multiband
    private var multibandCard: some View {
        let mb = dynamics.settings.multiband
        let bandCount = mb.bandCount
        let band = min(selectedBand, bandCount - 1)

        return DynamicsCard(title: "Multiband Compressor", isOn: bind(\.multiband.isEnabled)) {
            DSPModuleGraph(title: "Crossover map", detail: "ตำแหน่งแบ่งย่านความถี่ตาม Crossover ที่กำลังตั้งค่า", style: .crossover, values: Array(mb.crossovers.prefix(2)), enabled: mb.isEnabled)
            Picker("จำนวนย่าน", selection: Binding(get: { bandCount },
                                                    set: { dynamics.setBandCount($0); selectedBand = 0 })) {
                ForEach(3...5, id: \.self) { Text("\($0) ย่าน").tag($0) }
            }
            .pickerStyle(.segmented)

            ForEach(0..<(bandCount - 1), id: \.self) { i in
                let lower = i == 0 ? MultibandSettings.crossoverRange.lowerBound : mb.crossovers[i - 1] * 1.2
                let upper = i == bandCount - 2 ? MultibandSettings.crossoverRange.upperBound : mb.crossovers[i + 1] / 1.2
                ParamSlider(title: "Crossover \(i + 1)", value: bind(\.multiband.crossovers[i]),
                            range: lower...max(upper, lower * 1.01), unit: "Hz", decimals: 0, logScale: true)
            }

            VStack(spacing: 4) {
                ForEach(0..<bandCount, id: \.self) { b in
                    GRMeterBar(label: "B\(b + 1)", maxDB: 18) { dynamics.reductionDB(.band(b)) }
                }
            }

            Picker("ย่านที่แก้ไข", selection: Binding(get: { band }, set: { selectedBand = $0 })) {
                ForEach(0..<bandCount, id: \.self) { Text("B\($0 + 1)").tag($0) }
            }
            .pickerStyle(.segmented)

            Toggle("ข้ามการบีบอัดย่านนี้", isOn: bind(\.multiband.bands[band].isBypassed))
            ParamSlider(title: "Threshold", value: bind(\.multiband.bands[band].thresholdDB), range: -60...0, unit: "dB", step: 0.5)
            ParamSlider(title: "Ratio", value: bind(\.multiband.bands[band].ratio), range: 1...20, unit: ": 1", step: 0.5)
            ParamSlider(title: "Attack", value: bind(\.multiband.bands[band].attackMS), range: 0.5...200, unit: "ms", logScale: true)
            ParamSlider(title: "Release", value: bind(\.multiband.bands[band].releaseMS), range: 5...2000, unit: "ms", decimals: 0, logScale: true)
            ParamSlider(title: "Makeup gain", value: bind(\.multiband.bands[band].makeupDB), range: -12...12, unit: "dB", step: 0.5)
        }
    }

    // MARK: - Gate
    private var gateCard: some View {
        DynamicsCard(title: "Gate / Expander", isOn: bind(\.gate.isEnabled),
                     meter: { dynamics.reductionDB(.gate) }) {
            DSPModuleGraph(title: "Gate transfer", detail: "เส้น Input → Output ตาม Threshold และ Ratio", style: .gate, values: [dynamics.settings.gate.thresholdDB, dynamics.settings.gate.ratio], enabled: dynamics.settings.gate.isEnabled)
            ParamSlider(title: "Threshold", value: bind(\.gate.thresholdDB), range: -80...0, unit: "dB", step: 0.5)
            ParamSlider(title: "Ratio", value: bind(\.gate.ratio), range: 1...20, unit: ": 1", step: 0.5)
            ParamSlider(title: "Attack", value: bind(\.gate.attackMS), range: 0.1...100, unit: "ms", logScale: true)
            ParamSlider(title: "Hold", value: bind(\.gate.holdMS), range: 0...500, unit: "ms", decimals: 0, step: 1)
            ParamSlider(title: "Release", value: bind(\.gate.releaseMS), range: 5...2000, unit: "ms", decimals: 0, logScale: true)
            ParamSlider(title: "Range", value: bind(\.gate.rangeDB), range: 0...80, unit: "dB", decimals: 0, step: 1)
        }
    }

    // MARK: - De-esser
    private var deesserCard: some View {
        DynamicsCard(title: "De-esser", isOn: bind(\.deesser.isEnabled),
                     meter: { dynamics.reductionDB(.deesser) }) {
            DSPModuleGraph(title: "De-esser focus", detail: "แสดงตำแหน่งย่านลดเสียงซ่าตาม Frequency และ Threshold", style: .highPass, values: [dynamics.settings.deesser.frequencyHz, dynamics.settings.deesser.thresholdDB], enabled: dynamics.settings.deesser.isEnabled)
            ParamSlider(title: "Frequency", value: bind(\.deesser.frequencyHz), range: 2000...12000,
                        unit: "Hz", decimals: 0, logScale: true)
            ParamSlider(title: "Threshold", value: bind(\.deesser.thresholdDB), range: -60...0, unit: "dB", step: 0.5)
            ParamSlider(title: "Ratio", value: bind(\.deesser.ratio), range: 1...20, unit: ": 1", step: 0.5)
        }
    }

    // MARK: - Limiter
    private var limiterCard: some View {
        DynamicsCard(title: "Limiter (ท้ายสาย)", isOn: bindLimiter(\.isEnabled), meterMax: 18,
                     meter: { limiter.reductionDB }) {
            DSPModuleGraph(title: "Limiter ceiling", detail: "เส้น Output ถูกจำกัดไม่ให้เกิน Ceiling ที่กำหนด", style: .limiter, values: [limiter.settings.ceilingDB], enabled: limiter.settings.isEnabled)
            ParamSlider(title: "Ceiling", value: bindLimiter(\.ceilingDB), range: -12...0, unit: "dBFS", step: 0.1)
            ParamSlider(title: "Release", value: bindLimiter(\.releaseMS), range: 10...1000, unit: "ms", decimals: 0, logScale: true)
            Text("Lookahead \(Int(LimiterNode.latencyMS)) ms (คงที่) · ป้องกันเสียงแตกเมื่อ boost EQ/Preamp")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !limiter.settings.isEnabled {
                Text("ปิด Limiter แล้ว: ถ้า boost แรงเสียงอาจแตก")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}
