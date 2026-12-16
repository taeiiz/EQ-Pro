from pathlib import Path
import re

# Keep generated iOS sources compatible with the current Xcode SDK.
autoeq = Path("UI/Presets/AutoEqBrowserView.swift")
source = autoeq.read_text(encoding="utf-8")
old = 'ContentUnavailableView.search(text: catalog.query.isEmpty ? "กรอง" : catalog.query)'
new = """VStack(spacing: 8) {
                              Image(systemName: "magnifyingglass")
                                  .font(.largeTitle)
                                  .foregroundStyle(.secondary)
                              Text(catalog.query.isEmpty ? "ไม่มีข้อมูล" : "ไม่พบผลลัพธ์สำหรับ \\(catalog.query)")
                                  .foregroundStyle(.secondary)
                          }
                          .frame(maxWidth: .infinity, minHeight: 120)"""
if old in source:
    source = source.replace(old, new, 1)
elif "VStack(spacing: 8)" not in source:
    raise SystemExit("AutoEqBrowserView: expected iOS compatibility anchor not found")
autoeq.write_text(source, encoding="utf-8")

measurement = Path("Audio/Measurement/MeasurementEngine.swift")
source = measurement.read_text(encoding="utf-8")

# Repair the malformed literal backslash-n introduced by the previous patch.
source = source.replace(r"import Combine\nimport Darwin", "import Combine\nimport Darwin")

# Ensure the required imports are real, separate Swift import statements.
lines = source.splitlines()
if not any(line.strip() == "import Darwin" for line in lines):
    combine_index = next((i for i, line in enumerate(lines) if line.strip() == "import Combine"), None)
    if combine_index is not None:
        lines.insert(combine_index + 1, "import Darwin")
    else:
        lines.insert(0, "import Darwin")
source = "\n".join(lines) + "\n"

# Make MeasurementMode Codable without duplicating the conformance.
source = re.sub(
    r"enum MeasurementMode:\s*String,\s*CaseIterable,\s*Identifiable(?!,\s*Codable)",
    "enum MeasurementMode: String, CaseIterable, Identifiable, Codable",
    source,
    count=1,
)

# Replace Phase by matching its declaration independent of indentation/spacing.
phase_pattern = re.compile(
    r"(?m)^(?P<indent>[ \t]*)enum Phase:\s*Equatable\s*\{\n.*?^(?P=indent)\}",
    re.DOTALL,
)
phase_match = phase_pattern.search(source)
if not phase_match:
    raise SystemExit("MeasurementEngine.Phase declaration not found")
indent = phase_match.group("indent")
i = indent + "    "
phase_block = "\n".join([
    indent + "enum Phase: Equatable {",
    i + "case idle",
    i + "case preparing",
    i + "case measuring(progress: Double)",
    i + "case processing",
    i + "case done(MeasurementResult)",
    i + "case failed(String)",
    "",
    i + "static func == (lhs: Phase, rhs: Phase) -> Bool {",
    i + "    switch (lhs, rhs) {",
    i + "    case (.idle, .idle), (.preparing, .preparing), (.processing, .processing):",
    i + "        return true",
    i + "    case let (.measuring(a), .measuring(b)):",
    i + "        return a == b",
    i + "    case let (.done(a), .done(b)):",
    i + "        return a.id == b.id",
    i + "    case let (.failed(a), .failed(b)):",
    i + "        return a == b",
    i + "    default:",
    i + "        return false",
    i + "    }",
    i + "}",
    indent + "}",
])
source = source[:phase_match.start()] + phase_block + source[phase_match.end():]

# Qualify logarithm calls to avoid ambiguity with other APIs.
source = source.replace(
    "log(f / a.frequency) / log(b.frequency / a.frequency)",
    "Darwin.log(f / a.frequency) / Darwin.log(b.frequency / a.frequency)",
    1,
)
measurement.write_text(source, encoding="utf-8")
print("Applied Xcode compatibility fixes.")
