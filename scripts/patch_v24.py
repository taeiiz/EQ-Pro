from pathlib import Path

def replace_once(path: str, old: str, new: str, label: str) -> None:
    file = Path(path)
    if not file.is_file():
        raise SystemExit(f"{label}: missing file {path}")
    source = file.read_text(encoding="utf-8")
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected exactly one anchor in {path}, found {count}")
    file.write_text(source.replace(old, new, 1), encoding="utf-8")

# Organize the console into three clearly named groups instead of one long row.
replace_once(
    "UI/Common/DSPConsoleView.swift",
    '    private let sections = ["MIX", "EQ", "PARAM", "FX", "DYN", "SPACE", "SAVED", "SIGNAL"]',
    '''    private let sectionGroups: [(String, [String])] = [
        ("เล่นและมิกซ์", ["MIX", "EQ"]),
        ("ปรับแต่งเสียง", ["PARAM", "FX", "DYN", "SPACE"]),
        ("จัดการและตรวจสอบ", ["SAVED", "SIGNAL"])
    ]''',
    "Console section groups"
)

replace_once(
    "UI/Common/DSPConsoleView.swift",
    '''    private var sectionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sections, id: \\.self) { item in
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
    }''',
    '''    private var sectionPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sectionGroups.indices, id: \\.self) { groupIndex in
                let group = sectionGroups[groupIndex]
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.0)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.48))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(group.1, id: \\.self) { item in
                                Button { selectedSection = item } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: sectionIcon(item))
                                            .font(.system(size: 11, weight: .bold))
                                        Text(sectionLabel(item))
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(selectedSection == item ? Color.black : Color.white.opacity(0.88))
                                    .padding(.horizontal, 12).padding(.vertical, 10)
                                    .background(selectedSection == item ? Color.cyan : Color.white.opacity(0.075),
                                                in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10)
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionLabel(_ key: String) -> String {
        switch key {
        case "MIX": return "มิกเซอร์"
        case "EQ": return "กราฟิก EQ"
        case "PARAM": return "พาราเมตริก EQ"
        case "FX": return "เอฟเฟกต์"
        case "DYN": return "ไดนามิก"
        case "SPACE": return "มิติเสียง"
        case "SAVED": return "พรีเซ็ต"
        default: return "เส้นทางเสียง"
        }
    }

    private func sectionIcon(_ key: String) -> String {
        switch key {
        case "MIX": return "slider.horizontal.3"
        case "EQ": return "chart.xyaxis.line"
        case "PARAM": return "point.3.connected.trianglepath.dotted"
        case "FX": return "sparkles"
        case "DYN": return "waveform.path"
        case "SPACE": return "circle.lefthalf.filled"
        case "SAVED": return "bookmark"
        default: return "point.3.filled.connected.trianglepath.dotted"
        }
    }''',
    "Console grouped navigation"
)

# Keep dense 30/35/45/60-band controls usable on iPhone: fixed-width strips in a horizontal scroller.
replace_once(
    "UI/Common/DSPConsoleView.swift",
    """            HStack(alignment: .bottom, spacing: 7) {
                ForEach(eq.frequencies.indices, id: \\.self) { index in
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
                        Text(GraphicEQNode.label(for: eq.frequencies[index])).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                    }.frame(maxWidth: .infinity)
                }
            }
            .frame(height: 112).padding(7).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))""",
    """            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(eq.frequencies.indices, id: \\.self) { index in
                        VStack(spacing: 7) {
                            Text(String(format: "%+.0f", eq.gains[index]))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.cyan)
                                .lineLimit(1)
                            GeometryReader { proxy in
                                let height = proxy.size.height
                                let normalized = CGFloat((eq.gains[index] + 12) / 24)
                                ZStack {
                                    Capsule().fill(Color.white.opacity(0.16)).frame(width: 4)
                                    Rectangle().fill(Color.white.opacity(0.55)).frame(width: 22, height: 1)
                                    Circle().fill(Color.cyan).frame(width: 14, height: 14)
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
                            .disabled(eq.isBypassed)
                            Text(GraphicEQNode.label(for: eq.frequencies[index]))
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        }
                        .frame(width: 42)
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 112)
            .padding(7)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))""",
    "Console responsive EQ band strip"
)

# Use adaptive spacing for compact iPhones, landscape and larger screens.
replace_once(
    "UI/Common/DSPConsoleView.swift",
    '.padding(geometry.size.width > geometry.size.height ? 8 : 10)',
    '.padding(geometry.size.width < 380 ? 8 : (geometry.size.width > 700 ? 20 : 12))',
    "Console adaptive padding"
)

# Keep the console's cards and controls aligned to a readable maximum width.
replace_once(
    "UI/Common/DSPConsoleView.swift",
    '.frame(maxWidth: geometry.size.width > 700 ? 900 : .infinity)',
    '.frame(maxWidth: geometry.size.width > 700 ? 900 : .infinity, alignment: .topLeading)',
    "Console readable content width"
)

# Add safe bottom breathing room to avoid controls touching the home indicator / mini player.
replace_once(
    "UI/Common/DSPConsoleView.swift",
    '.background(Color(red: 0.035, green: 0.055, blue: 0.09).ignoresSafeArea())',
    '.background(Color(red: 0.035, green: 0.055, blue: 0.09).ignoresSafeArea())\n            .padding(.bottom, 12)',
    "Console bottom safe area"
)

# Update source version only; no archive, signing or IPA action is performed here.
project = Path("project.yml")
if not project.is_file():
    raise SystemExit("project.yml is missing")
source = project.read_text(encoding="utf-8")
source = source.replace('CFBundleShortVersionString: "2.4"', 'CFBundleShortVersionString: "2.5"')
source = source.replace('CFBundleVersion: "24"', 'CFBundleVersion: "25"')
if 'CFBundleShortVersionString: "2.5"' not in source or 'CFBundleVersion: "25"' not in source:
    raise SystemExit("Could not set EQApp version 2.5 / build 25")
project.write_text(source, encoding="utf-8")
print("EQApp v2.5 UI organization patch applied")
