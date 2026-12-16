from pathlib import Path

def source_file(relative):
    path = Path(relative)
    if path.is_file():
        return path
    matches = list(Path(".").rglob(path.name))
    if len(matches) != 1:
        raise SystemExit(f"Expected exactly one {relative}; found {len(matches)}")
    return matches[0]

def replace_once(text, old, new, label):
    count = text.count(old)
    if count == 0 and new in text:
        return text
    if count != 1:
        raise SystemExit(f"{label}: expected one source anchor, found {count}")
    return text.replace(old, new, 1)

# Parametric EQ: precise, repeatable +/- controls alongside the existing sliders.
param_path = source_file("UI/EQ/ParametricEQView.swift")
param = param_path.read_text(encoding="utf-8")
param = replace_once(param,
"""            }

            // Gain
            labeledRow("Gain", String(format: "%+.1f dB", band.gainDB)) {""",
"""            }
            HStack(spacing: 8) {
                stepButton("minus") {
                    eq.editBand(band.id) { $0.frequency = max(BandConfig.frequencyRange.lowerBound, $0.frequency / Float(pow(2.0, 1.0 / 12.0))) }
                }
                Text("±1 semitone").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                stepButton("plus") {
                    eq.editBand(band.id) { $0.frequency = min(BandConfig.frequencyRange.upperBound, $0.frequency * Float(pow(2.0, 1.0 / 12.0))) }
                }
            }

            // Gain
            labeledRow("Gain", String(format: "%+.1f dB", band.gainDB)) {""", "Frequency fine controls")
param = replace_once(param,
"""            .opacity(band.type.usesGain ? 1 : 0.4)

            // Q (log)""",
"""            .opacity(band.type.usesGain ? 1 : 0.4)
            HStack(spacing: 8) {
                stepButton("minus") { eq.editBand(band.id) { $0.gainDB = max(BandConfig.gainRange.lowerBound, $0.gainDB - 0.1) } }
                Text("0.1 dB").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                stepButton("plus") { eq.editBand(band.id) { $0.gainDB = min(BandConfig.gainRange.upperBound, $0.gainDB + 0.1) } }
            }
            .disabled(!band.type.usesGain)

            // Q (log)""", "Gain fine controls")
param = replace_once(param,
"""            .opacity(band.type.usesSlope && band.slope != .db12 ? 0.4 : 1)

            if band.type.usesSlope {""",
"""            .opacity(band.type.usesSlope && band.slope != .db12 ? 0.4 : 1)
            HStack(spacing: 8) {
                stepButton("minus") { eq.editBand(band.id) { $0.q = max(BandConfig.qRange.lowerBound, $0.q - 0.05) } }
                Text("0.05 Q").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                stepButton("plus") { eq.editBand(band.id) { $0.q = min(BandConfig.qRange.upperBound, $0.q + 0.05) } }
            }
            .disabled(band.type.usesSlope && band.slope != .db12)

            if band.type.usesSlope {""", "Q fine controls")
param = replace_once(param,
"""    private func editing(_ isEditing: Bool) {
        if isEditing { eq.beginEdit() } else { eq.endEdit() }
    }""",
"""    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .frame(width: 34, height: 30)
                .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "plus" ? "เพิ่มค่าทีละขั้น" : "ลดค่าทีละขั้น")
    }

    private func editing(_ isEditing: Bool) {
        if isEditing { eq.beginEdit() } else { eq.endEdit() }
    }""", "Fine-control button helper")
param_path.write_text(param, encoding="utf-8")

# DSP Console: convert horizontally scrolling section groups into compact fixed grids.
console_path = source_file("UI/Common/DSPConsoleView.swift")
console = console_path.read_text(encoding="utf-8")
start = console.find("    private var sectionPicker: some View {")
end = console.find("\n    private func sectionLabel", start)
if start < 0 or end < 0:
    raise SystemExit("Could not locate DSPConsoleView sectionPicker boundaries")
new_picker = """    private var sectionPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sectionGroups.indices, id: \\.self) { groupIndex in
                let group = sectionGroups[groupIndex]
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.0)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.48))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
                        ForEach(group.1, id: \\.self) { item in
                            Button { selectedSection = item } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: sectionIcon(item))
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(sectionLabel(item))
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(selectedSection == item ? Color.black : Color.white.opacity(0.88))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(selectedSection == item ? Color.cyan : Color.white.opacity(0.075),
                                            in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(selectedSection == item ? Color.cyan : Color.white.opacity(0.10), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(sectionLabel(item))
                            .accessibilityAddTraits(selectedSection == item ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }"""
if "LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4)" not in console:
    console = console[:start] + new_picker + console[end:]

# Correct the duplicate DSP quick-toggle: the fourth button must control stereo space, not EQ again.
console = replace_once(console,
'                quickToggle("DSP", isOn: !eq.isBypassed) { eq.setBypassed(!eq.isBypassed) }',
'                quickToggle("SPACE", isOn: effects.settings.stereo.isEnabled) { effects.update { $0.stereo.isEnabled.toggle() } }',
"Mixer quick-toggle routing")

# Show each major module's parameter response and its own on/off switch on the mixer page.
mixer_anchor = """            VStack(spacing: 8) {
                controlSlider(title: "MASTER PREAMP", value: Binding(get: { eq.preampDB }, set: { eq.setPreamp(db: $0) }), range: -24...12, unit: "dB")"""
mixer_add = """            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    DSPModuleGraph(title: "GRAPHIC EQ", detail: "10-band response", style: .graphicEQ, values: eq.gains, enabled: !eq.isBypassed)
                    Toggle("EQ", isOn: Binding(get: { !eq.isBypassed }, set: { eq.setBypassed(!$0) })).labelsHidden()
                }
                VStack(alignment: .leading, spacing: 5) {
                    DSPModuleGraph(title: "DYNAMICS", detail: "Compressor transfer curve", style: .dynamics, values: [dynamics.settings.compressor.thresholdDB, dynamics.settings.compressor.ratio], enabled: !dynamics.settings.isBypassed)
                    Toggle("DYN", isOn: Binding(get: { !dynamics.settings.isBypassed }, set: { v in dynamics.update { $0.isBypassed = !v } })).labelsHidden()
                }
                VStack(alignment: .leading, spacing: 5) {
                    DSPModuleGraph(title: "LIMITER", detail: "Output ceiling", style: .limiter, values: [limiter.settings.ceilingDB], enabled: limiter.settings.isEnabled)
                    Toggle("LIMIT", isOn: Binding(get: { limiter.settings.isEnabled }, set: { v in limiter.update { $0.isEnabled = v } })).labelsHidden()
                }
                VStack(alignment: .leading, spacing: 5) {
                    DSPModuleGraph(title: "STEREO SPACE", detail: "Mid / Side width", style: .stereo, values: [effects.settings.stereo.widthPercent, effects.settings.stereo.midGainDB, effects.settings.stereo.sideGainDB], enabled: effects.settings.stereo.isEnabled)
                    Toggle("SPACE", isOn: Binding(get: { effects.settings.stereo.isEnabled }, set: { v in effects.update { $0.stereo.isEnabled = v } })).labelsHidden()
                }
            }
            .padding(9)
            .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 8) {
                controlSlider(title: "MASTER PREAMP", value: Binding(get: { eq.preampDB }, set: { eq.setPreamp(db: $0) }), range: -24...12, unit: "dB")"""
if mixer_anchor in console:
    console = replace_once(console, mixer_anchor, mixer_add, "Mixer module graph bank")
elif "GRAPHIC EQ\", detail: \"10-band response" not in console:
    raise SystemExit("Could not locate mixer master-control insertion point")
console_path.write_text(console, encoding="utf-8")
print("EQApp DSP UI patch v3.5 applied: PEQ fine-step controls, fixed-grid navigation, four mixer module graphs and corrected SPACE routing.")
# CI trigger: rebuild unsigned UI IPA on hosted macOS runner.
