from pathlib import Path
import re

def replace_once(path, old, new, label):
    p = Path(path)
    if not p.is_file():
        raise SystemExit(f"{label}: missing {path}")
    s = p.read_text(encoding="utf-8")
    if new in s:
        return
    if old not in s:
        raise SystemExit(f"{label}: anchor not found in {path}")
    p.write_text(s.replace(old, new, 1), encoding="utf-8")

# Keep all crossover gaps >= 1.2 while reserving enough upper range for later bands.
p = Path("Models/DynamicsSettings.swift")
s = p.read_text(encoding="utf-8")
old = """        for i in 0..<(s.bandCount - 1) {
            var f = clampF(xo[i], Self.crossoverRange.lowerBound, Self.crossoverRange.upperBound, fallback: 1_000)
            if f < prev * 1.2 { f = min(prev * 1.2, Self.crossoverRange.upperBound) }
            xo[i] = f
            prev = f
        }"""
new = """        for i in 0..<(s.bandCount - 1) {
            let remaining = (s.bandCount - 2) - i
            let upper = Self.crossoverRange.upperBound / pow(1.2, Float(remaining))
            var f = clampF(xo[i], Self.crossoverRange.lowerBound, upper, fallback: min(1_000, upper))
            if f < prev * 1.2 { f = min(prev * 1.2, upper) }
            xo[i] = f
            prev = f
        }"""
if new not in s:
    if old not in s: raise SystemExit("Dynamics crossover anchor not found")
    s = s.replace(old, new, 1)
    p.write_text(s, encoding="utf-8")

# Preserve a flat spectrum exactly instead of introducing floating point drift.
replace_once(
    "Audio/Analyzer/FFTAnalyzer.swift",
    """            if interpolate[i] {
                out[i] = bins[lowBin[i]] * (1 - fraction[i]) + bins[highBin[i]] * fraction[i]
            } else {""",
    """            if interpolate[i] {
                let a = bins[lowBin[i]], b = bins[highBin[i]]
                out[i] = a == b ? a : a * (1 - fraction[i]) + b * fraction[i]
            } else {""",
    "FFT constant-spectrum mapping"
)

# Use source/original metadata for derivative audio files that omit track/title/duration.
p = Path("Sources/OnlineCatalogSource.swift")
s = p.read_text(encoding="utf-8")
old = """        var best: [String: (file: MetadataResponse.File, rank: Int)] = [:]
        for file in decoded.files ?? [] {
            guard let format = file.format?.value, let rank = formatRank(format) else { continue }
            let key = baseName(file.original?.value ?? file.name)
            if let current = best[key], current.rank <= rank { continue }
            best[key] = (file, rank)
        }

        let ordered = best.values.map { $0.file }.sorted { a, b in
            let ta = Int(a.track?.value?.split(separator: "/").first ?? "") ?? Int.max
            let tb = Int(b.track?.value?.split(separator: "/").first ?? "") ?? Int.max
            return ta != tb ? ta < tb : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        return ordered.prefix(200).compactMap { file in
            guard let url = downloadURL(identifier: identifier, fileName: file.name) else { return nil }
            let fallback = ((file.name as NSString).lastPathComponent as NSString).deletingPathExtension
            return Track(title: file.title?.value ?? fallback,
                         artist: creator,
                         duration: parseLength(file.length?.value),"""
new = """        let allFiles = decoded.files ?? []
        var originals: [String: MetadataResponse.File] = [:]
        for file in allFiles { originals[file.name] = file }

        var best: [String: (file: MetadataResponse.File, rank: Int)] = [:]
        for file in allFiles {
            guard let format = file.format?.value, let rank = formatRank(format) else { continue }
            let key = baseName(file.original?.value ?? file.name)
            if let current = best[key], current.rank <= rank { continue }
            best[key] = (file, rank)
        }

        let ordered = best.values.sorted { a, b in
            let sourceA = a.file.original?.value.flatMap { originals[$0] }
            let sourceB = b.file.original?.value.flatMap { originals[$0] }
            let trackA = sourceA?.track?.value ?? a.file.track?.value
            let trackB = sourceB?.track?.value ?? b.file.track?.value
            let ta = Int(trackA?.split(separator: "/").first ?? "") ?? Int.max
            let tb = Int(trackB?.split(separator: "/").first ?? "") ?? Int.max
            return ta != tb ? ta < tb : a.file.name.localizedStandardCompare(b.file.name) == .orderedAscending
        }

        return ordered.prefix(200).compactMap { selected in
            let file = selected.file
            let source = file.original?.value.flatMap { originals[$0] }
            guard let url = downloadURL(identifier: identifier, fileName: file.name) else { return nil }
            let fallback = ((file.name as NSString).lastPathComponent as NSString).deletingPathExtension
            return Track(title: source?.title?.value ?? file.title?.value ?? fallback,
                         artist: creator,
                         duration: parseLength(file.length?.value ?? source?.length?.value),"""
if new not in s:
    if old not in s: raise SystemExit("Internet Archive derivative metadata anchor not found")
    s = s.replace(old, new, 1)
    p.write_text(s, encoding="utf-8")

# Test a genuinely non-commutative pair: nonlinear bass enhancer and delay.
p = Path("Tests/EffectsCoreTests.swift")
s = p.read_text(encoding="utf-8")
pattern = re.compile(r"    func testModuleOrderChangesTheResult\(\) \{.*?\n    \}\n\n    func testTogglingModuleOnDoesNotClick\(\)", re.S)
replacement = """    func testModuleOrderChangesTheResult() {
        var a = EffectsSettings()
        a.bass = BassEnhancerSettings(isEnabled: true, frequencyHz: 90, drive: 4, amount: 1)
        a.delay = DelaySettings(isEnabled: true, timeMS: 11.3, feedback: 0.75, lowpassHz: 16_000, mix: 1)
        var b = a
        b.order = [6, 1, 2, 3, 4, 5, 0, 7]            // delay ก่อน nonlinear bass enhancer
        let x = TestDSP.sine(freq: 73, amplitude: 0.8, count: 96_000)
        let outA = TestDSP.runEffects(a, left: x, right: x).left
        let outB = TestDSP.runEffects(b, left: x, right: x).left
        var diff: Float = 0
        for i in 0..<outA.count { diff += abs(outA[i] - outB[i]) }
        XCTAssertGreaterThan(diff, 0.001)
    }

    func testTogglingModuleOnDoesNotClick()"""
m = pattern.search(s)
if not m:
    if "delay ก่อน nonlinear bass enhancer" not in s:
        raise SystemExit("Effects module-order test anchor not found")
else:
    s = s[:m.start()] + replacement + s[m.end():]
    p.write_text(s, encoding="utf-8")

print("Patched crossover bounds, flat FFT interpolation, Archive derivative metadata, and non-commutative effect-order test")
