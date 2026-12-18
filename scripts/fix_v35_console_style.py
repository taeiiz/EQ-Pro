from pathlib import Path


path = Path("UI/Console/ConsoleStyle.swift")
if not path.is_file():
    raise SystemExit(f"Missing {path}")

source = path.read_text(encoding="utf-8")
replacements = [
    (
        "    case vu, ice, green, amber",
        "    case vu, meter, waterfall, device, ice, green, amber",
    ),
    (
        '        case .vu: return "VU"\n',
        '        case .vu: return "VU"\n'
        '        case .meter: return "METER"\n'
        '        case .waterfall: return "WATERFALL"\n'
        '        case .device: return "DEVICE"\n',
    ),
    (
        "        case .ice:\n            return fraction < 0.8 ? Color(red: 0.20, green: 0.85, blue: 1.0) : Color(red: 0.80, green: 0.96, blue: 1.0)\n",
        "        case .meter:\n"
        "            if fraction < 0.62 { return Color(red: 0.20, green: 0.90, blue: 0.45) }\n"
        "            if fraction < 0.86 { return Color(red: 1.0, green: 0.84, blue: 0.20) }\n"
        "            return Color(red: 1.0, green: 0.30, blue: 0.25)\n"
        "        case .waterfall:\n"
        "            return fraction < 0.5 ? Color(red: 0.15, green: 0.55, blue: 1.0) : Color(red: 0.72, green: 0.30, blue: 1.0)\n"
        "        case .device:\n"
        "            return fraction < 0.8 ? Color(red: 0.20, green: 0.85, blue: 1.0) : Color.white\n"
        "        case .ice:\n"
        "            return fraction < 0.8 ? Color(red: 0.20, green: 0.85, blue: 1.0) : Color(red: 0.80, green: 0.96, blue: 1.0)\n",
    ),
    (
        '        case .rta: return "RTA"\n        case .vu: return "VU"\n',
        '        case .rta: return "RTA"\n'
        '        case .meter: return "METER"\n'
        '        case .waterfall: return "WATERFALL"\n'
        '        case .vu: return "VU"\n'
        '        case .device: return "DEVICE"\n',
    ),
]

for old, new in replacements:
    if new in source:
        continue
    if old not in source:
        raise SystemExit(f"ConsoleStyle patch anchor not found: {old[:80]!r}")
    source = source.replace(old, new, 1)

path.write_text(source, encoding="utf-8")

for required in (
    "case vu, meter, waterfall, device, ice, green, amber",
    "case .meter: return \"METER\"",
    "case .waterfall: return \"WATERFALL\"",
    "case .device: return \"DEVICE\"",
):
    if required not in source:
        raise SystemExit(f"ConsoleStyle patch verification failed: {required}")

print("Fixed v3.5 ConsoleLight cases and ConsoleTab titles.")
