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

# Graphic EQ bank A/B becomes independent Left/Right processing.
node = Path("Audio/Nodes/GraphicEQNode.swift")
if not node.is_file():
    raise SystemExit("GraphicEQNode.swift is missing")
s = node.read_text(encoding="utf-8")
s = s.replace('case a = "EQ A"', 'case a = "EQ L"', 1)
s = s.replace('case b = "EQ B"', 'case b = "EQ R"', 1)
node.write_text(s, encoding="utf-8")

replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "    private let defaults: UserDefaults",
    """    var onDSPConfigurationChanged: (([BandConfig], Bool) -> Void)?
    private let defaults: UserDefaults""",
    "Graphic EQ DSP callback"
)
replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    "    func selectBank(_ bank: EQBank) { selectedBank = bank }",
    """    var dspBands: [BandConfig] {
        Self.makeDSPBands(gainsA: gainsA, gainsB: gainsB, mutedA: mutedA, mutedB: mutedB,
                          bandCount: bandCount, frequencies: frequencies)
    }

    static func makeDSPBands(gainsA: [Float], gainsB: [Float], mutedA: [Bool], mutedB: [Bool],
                             bandCount: Int, frequencies: [Float]) -> [BandConfig] {
        let count = min(max(0, bandCount), min(frequencies.count,
                    min(gainsA.count, min(gainsB.count, min(mutedA.count, mutedB.count)))))
        var result: [BandConfig] = []
        result.reserveCapacity(count * 2)
        guard count > 0 else { return result }
        for i in 0..<count {
            let left = mutedA[i] ? -60 : gainsA[i]
            if abs(left) > 0.001 {
                result.append(BandConfig(type: .peak, frequency: frequencies[i], gainDB: left,
                                         q: 1, channel: .left))
            }
            let right = mutedB[i] ? -60 : gainsB[i]
            if abs(right) > 0.001 {
                result.append(BandConfig(type: .peak, frequency: frequencies[i], gainDB: right,
                                         q: 1, channel: .right))
            }
        }
        return result
    }

    private func notifyDSPConfigurationChanged() {
        onDSPConfigurationChanged?(dspBands, isBypassed)
    }

    func selectBank(_ bank: EQBank) { selectedBank = bank }""",
    "Graphic EQ L/R mapping"
)
replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    """        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = isBypassed }
    }""",
    """        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = isBypassed }
        notifyDSPConfigurationChanged()
    }""",
    "Graphic EQ configuration publish"
)
replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    """        unit.bands[i % 30].gain = mute ? -60 : gain
    }""",
    """        unit.bands[i % 30].gain = mute ? -60 : gain
        notifyDSPConfigurationChanged()
    }""",
    "Graphic EQ live update"
)
replace_once(
    "Audio/Nodes/GraphicEQNode.swift",
    """        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = value }
        save()""",
    """        [eqUnit, eqUnit2, eqBUnit, eqBUnit2, preampUnit].forEach { $0.bypass = value }
        notifyDSPConfigurationChanged()
        save()""",
    "Graphic EQ bypass publish"
)

# Expand the per-channel DSP capacity: up to 60 Graphic bands + 16 Parametric bands × 4 sections.
replace_once(
    "Audio/Nodes/ParametricEQKernel.swift",
    "static let maxSections = BandConfig.maxBands * 4   // 16 แบนด์ × 48 dB/oct",
    "static let maxSections = BandConfig.maxBands * 4 + 60   // 16 Parametric bands × 4 + 60 Graphic bands",
    "Combined EQ section capacity"
)

replace_once(
    "Audio/Nodes/ParametricEQNode.swift",
    "    private var designTask: Task<Void, Never>?",
    """    private var designTask: Task<Void, Never>?
    private var graphicEQBands: [BandConfig] = []
    private var graphicEQBypassed = false

    func setGraphicEQ(bands: [BandConfig], bypassed: Bool) {
        graphicEQBands = bands
        graphicEQBypassed = bypassed
        pushToKernel()
    }""",
    "Graphic EQ bridge"
)
replace_once(
    "Audio/Nodes/ParametricEQNode.swift",
    """    private func pushToKernel() {
        switch phaseMode {
        case .minimum:
            designTask?.cancel()
            linearKernel?.setEnabled(false)
            kernel?.update(bands: bands, bypassed: isBypassed)
        case .linear2048, .linear4096:
            kernel?.update(bands: [], bypassed: true)        // ปิด biquad (ใช้ FIR แทน)
            linearKernel?.setEnabled(true)
            scheduleLinearDesign()
        }
    }""",
    """    private func pushToKernel() {
        let graphic = graphicEQBypassed ? [] : graphicEQBands
        let parametric = isBypassed ? [] : bands
        switch phaseMode {
        case .minimum:
            designTask?.cancel()
            linearKernel?.setEnabled(false)
            kernel?.update(bands: parametric + graphic, bypassed: false)
        case .linear2048, .linear4096:
            // Graphic EQ stays channel-aware minimum-phase while Parametric EQ uses FIR.
            kernel?.update(bands: graphic, bypassed: false)
            linearKernel?.setEnabled(!isBypassed)
            scheduleLinearDesign()
        }
    }""",
    "Combined channel-aware EQ routing"
)

replace_once(
    "Audio/AudioEngineManager.swift",
    """[playerNode, normalization.unit, graphicEQ.preampUnit, graphicEQ.eqUnit, graphicEQ.eqUnit2,
         graphicEQ.eqBUnit, graphicEQ.eqBUnit2, parametricEQ.effectUnit, parametricEQ.linearUnit,""",
    """[playerNode, normalization.unit, graphicEQ.preampUnit,
         parametricEQ.effectUnit, parametricEQ.linearUnit,""",
    "Remove linked stereo EQ nodes from signal chain"
)
replace_once(
    "Audio/AudioEngineManager.swift",
    """        self.graphicEQ = graphicEQ
        self.parametricEQ = parametricEQ
        self.dynamics = dynamics""",
    """        self.graphicEQ = graphicEQ
        self.parametricEQ = parametricEQ
        graphicEQ.onDSPConfigurationChanged = { [weak parametricEQ] bands, bypassed in
            parametricEQ?.setGraphicEQ(bands: bands, bypassed: bypassed)
        }
        parametricEQ.setGraphicEQ(bands: graphicEQ.dspBands, bypassed: graphicEQ.isBypassed)
        self.dynamics = dynamics""",
    "Connect Graphic EQ to channel-aware DSP"
)

replace_once(
    "Models/ParametricBand.swift",
    "static let gainRange: ClosedRange<Float> = -24...24",
    "static let gainRange: ClosedRange<Float> = -60...24",
    "Graphic EQ mute depth"
)

for path in ["UI/EQ/GraphicEQView.swift", "UI/Common/DSPConsoleView.swift"]:
    file = Path(path)
    if not file.is_file():
        raise SystemExit(f"UI file is missing: {path}")
    s = file.read_text(encoding="utf-8")
    s = s.replace("EQ A RESPONSE", "EQ LEFT RESPONSE")
    s = s.replace("EQ B RESPONSE", "EQ RIGHT RESPONSE")
    s = s.replace("COMBINED RESPONSE", "STEREO RESPONSE")
    s = s.replace('Button("EQ A")', 'Button("EQ L")')
    s = s.replace('Button("EQ B")', 'Button("EQ R")')
    s = s.replace("กราฟ Gain ของ EQ A", "กราฟ Gain ช่องซ้าย (L)")
    s = s.replace("กราฟ Gain ของ EQ B", "กราฟ Gain ช่องขวา (R)")
    file.write_text(s, encoding="utf-8")

project = Path("project.yml")
s = project.read_text(encoding="utf-8")
s = s.replace('CFBundleShortVersionString: "2.5"', 'CFBundleShortVersionString: "2.6"')
s = s.replace('CFBundleVersion: "25"', 'CFBundleVersion: "26"')
if 'CFBundleShortVersionString: "2.6"' not in s or 'CFBundleVersion: "26"' not in s:
    raise SystemExit("Could not set EQApp version 2.6 / build 26")
project.write_text(s, encoding="utf-8")

Path("Tests/GraphicEQChannelMappingTests.swift").write_text(r'''import XCTest
@testable import EQApp

final class GraphicEQChannelMappingTests: XCTestCase {
    func testBankAIsLeftAndBankBIsRight() {
        let bands = GraphicEQNode.makeDSPBands(
            gainsA: [3, 0], gainsB: [0, -4],
            mutedA: [false, false], mutedB: [false, false],
            bandCount: 2, frequencies: [100, 1_000]
        )
        XCTAssertEqual(bands.count, 2)
        XCTAssertEqual(bands[0].channel, .left)
        XCTAssertEqual(bands[0].frequency, 100)
        XCTAssertEqual(bands[0].gainDB, 3)
        XCTAssertEqual(bands[1].channel, .right)
        XCTAssertEqual(bands[1].frequency, 1_000)
        XCTAssertEqual(bands[1].gainDB, -4)
    }

    func testMutedBandUsesMinusSixtyDecibels() {
        let bands = GraphicEQNode.makeDSPBands(
            gainsA: [0], gainsB: [0], mutedA: [true], mutedB: [false],
            bandCount: 1, frequencies: [500]
        )
        XCTAssertEqual(bands.count, 1)
        XCTAssertEqual(bands[0].channel, .left)
        XCTAssertEqual(bands[0].gainDB, -60)
    }

    func testFlatBandsAreOmittedAndCountIsBounded() {
        let bands = GraphicEQNode.makeDSPBands(
            gainsA: [0, 5], gainsB: [0, 0], mutedA: [false, false], mutedB: [false, false],
            bandCount: 9, frequencies: [100, 1_000]
        )
        XCTAssertEqual(bands.count, 1)
        XCTAssertEqual(bands[0].channel, .left)
        XCTAssertEqual(bands[0].gainDB, 5)
    }
}
''', encoding="utf-8")

print("EQApp v2.6 true L/R Graphic EQ patch applied")
