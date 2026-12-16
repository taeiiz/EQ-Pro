from pathlib import Path
import re

def read(path):
    p = Path(path)
    if not p.is_file():
        raise SystemExit(f"Required source file missing: {path}")
    return p, p.read_text(encoding="utf-8")

def insert_once(source, anchor, addition, label):
    if addition.strip() in source:
        return source
    count = source.count(anchor)
    if count == 0:
        raise SystemExit(f"{label}: insertion anchor not found")
    if count != 1:
        raise SystemExit(f"{label}: expected one anchor, found {count}")
    return source.replace(anchor, addition + anchor, 1)

# 1) New persisted settings model.
Path("Models/ChannelMatrixSettings.swift").write_text(r'''import Foundation

enum ChannelMatrixMode: String, CaseIterable, Codable, Hashable, Identifiable {
    case stereo, mono, leftOnly, rightOnly, swap, midOnly, sideOnly
    var id: String { rawValue }

    var title: String {
        switch self {
        case .stereo: return "Stereo"
        case .mono: return "Mono"
        case .leftOnly: return "Left Only"
        case .rightOnly: return "Right Only"
        case .swap: return "Swap L/R"
        case .midOnly: return "Mid Only"
        case .sideOnly: return "Side Only"
        }
    }
}

struct ChannelMatrixSettings: Codable, Equatable {
    var mode: ChannelMatrixMode = .stereo
    var leftGainDB: Float = 0
    var rightGainDB: Float = 0
    /// -1 = left, 0 = center, +1 = right
    var balance: Float = 0
    var invertLeft = false
    var invertRight = false

    func clamped() -> ChannelMatrixSettings {
        var value = self
        value.leftGainDB = leftGainDB.isFinite ? min(max(leftGainDB, -24), 12) : 0
        value.rightGainDB = rightGainDB.isFinite ? min(max(rightGainDB, -24), 12) : 0
        value.balance = balance.isFinite ? min(max(balance, -1), 1) : 0
        return value
    }
}
''', encoding="utf-8")

# 2) Deterministic DSP core. Kept independent of AVAudioEngine for unit testing.
Path("Audio/DSP/ChannelMatrixCore.swift").write_text(r'''import Foundation

struct ChannelMatrixParams {
    var mode: Int = 0
    var leftGain: Float = 1
    var rightGain: Float = 1
    var balance: Float = 0
    var invertLeft = false
    var invertRight = false

    static let neutral = ChannelMatrixParams()

    static func make(from settings: ChannelMatrixSettings) -> ChannelMatrixParams {
        let s = settings.clamped()
        return ChannelMatrixParams(
            mode: ChannelMatrixMode.allCases.firstIndex(of: s.mode) ?? 0,
            leftGain: powf(10, s.leftGainDB / 20),
            rightGain: powf(10, s.rightGainDB / 20),
            balance: s.balance,
            invertLeft: s.invertLeft,
            invertRight: s.invertRight
        )
    }
}

enum ChannelMatrixCore {
    /// Pure sample transform used by the real-time kernel and deterministic unit tests.
    @inline(__always)
    static func processSample(_ inputL: Float, _ inputR: Float,
                              params p: ChannelMatrixParams) -> (Float, Float) {
        var left = inputL
        var right = inputR
        switch p.mode {
        case 1: // Mono sum, constant amplitude for correlated L/R.
            let mono = (inputL + inputR) * 0.5
            left = mono; right = mono
        case 2: // Left only.
            left = inputL; right = 0
        case 3: // Right only.
            left = 0; right = inputR
        case 4: // Swap.
            left = inputR; right = inputL
        case 5: // Mid only.
            let mid = (inputL + inputR) * 0.5
            left = mid; right = mid
        case 6: // Side only.
            let side = (inputL - inputR) * 0.5
            left = side; right = -side
        default:
            break
        }

        let leftBalance = p.balance > 0 ? 1 - p.balance : 1
        let rightBalance = p.balance < 0 ? 1 + p.balance : 1
        left *= p.leftGain * leftBalance * (p.invertLeft ? -1 : 1)
        right *= p.rightGain * rightBalance * (p.invertRight ? -1 : 1)
        return (left, right)
    }
}
''', encoding="utf-8")

# 3) Real-time AU processor.
Path("Audio/Nodes/ChannelMatrixKernel.swift").write_text(r'''import AVFoundation
import os

final class ChannelMatrixKernel: AudioProcessor {
    private let mailbox = ParamMailbox(initial: ChannelMatrixParams.neutral)
    private var params = ChannelMatrixParams.neutral
    private var lastSettings = ChannelMatrixSettings()
    private let stateLock: UnsafeMutablePointer<os_unfair_lock>

    init() {
        stateLock = .allocate(capacity: 1)
        stateLock.initialize(to: os_unfair_lock())
    }

    deinit { stateLock.deallocate() }

    func update(settings: ChannelMatrixSettings) {
        let clean = settings.clamped()
        os_unfair_lock_lock(stateLock)
        lastSettings = clean
        os_unfair_lock_unlock(stateLock)
        mailbox.post(ChannelMatrixParams.make(from: clean))
    }

    func prepare(format: AVAudioFormat, maxFrames: Int) throws {
        os_unfair_lock_lock(stateLock)
        let saved = lastSettings
        os_unfair_lock_unlock(stateLock)
        mailbox.post(ChannelMatrixParams.make(from: saved))
    }

    func release() {}

    func process(channels: UnsafeMutablePointer<UnsafeMutablePointer<Float>>,
                 channelCount: Int, frames: Int) {
        if mailbox.fetch(into: &params) {}
        guard channelCount >= 2 else {
            if channelCount == 1 {
                let gain = (params.leftGain + params.rightGain) * 0.5
                let polarity: Float = params.invertLeft ? -1 : 1
                let channel = channels[0]
                for i in 0..<frames { channel[i] *= gain * polarity }
            }
            return
        }

        let left = channels[0]
        let right = channels[1]
        for i in 0..<frames {
            let output = ChannelMatrixCore.processSample(left[i], right[i], params: params)
            left[i] = output.0
            right[i] = output.1
        }
    }
}
''', encoding="utf-8")

# 4) Observable node and persisted UI state.
Path("Audio/Nodes/ChannelMatrixNode.swift").write_text(r'''import AVFoundation
import Combine

@MainActor
final class ChannelMatrixNode: ObservableObject {
    let effectUnit: AVAudioUnitEffect
    private let kernel: ChannelMatrixKernel?
    let isDSPAvailable: Bool

    @Published private(set) var settings = ChannelMatrixSettings()
    private let store: DebouncedStore<ChannelMatrixSettings>

    init(defaults: UserDefaults = .standard) {
        DynamicsRegistration.ensureRegistered()
        let unit = AVAudioUnitEffect(audioComponentDescription: DynamicsRegistration.channelMatrixDescription)
        effectUnit = unit
        let au = unit.auAudioUnit as? ChannelMatrixAudioUnit
        kernel = au?.kernel
        isDSPAvailable = au != nil
        store = DebouncedStore(key: "channel-matrix.settings", defaults: defaults)
        if let saved = store.load() { settings = saved.clamped() }
        kernel?.update(settings: settings)
    }

    func update(_ change: (inout ChannelMatrixSettings) -> Void) {
        var next = settings
        change(&next)
        next = next.clamped()
        guard next != settings else { return }
        settings = next
        kernel?.update(settings: next)
        store.schedule { [weak self] in self?.settings ?? ChannelMatrixSettings() }
    }

    func reset() { update { $0 = ChannelMatrixSettings() } }
}
''', encoding="utf-8")

# 5) Register the custom AUv3.
path = Path("Audio/Nodes/ProcessorAudioUnit.swift")
source = path.read_text(encoding="utf-8")
source = insert_once(source, "enum DynamicsRegistration {\n", r'''final class ChannelMatrixAudioUnit: ProcessorAudioUnit {
    let kernel: ChannelMatrixKernel

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        let k = ChannelMatrixKernel()
        kernel = k
        try super.init(processor: k, componentDescription: componentDescription, options: options)
    }
}

''', "ChannelMatrix AU class")
source = insert_once(source, "    private static let registered: Bool = {\n", r'''    static let channelMatrixDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: fourCC("chmx"),
        componentManufacturer: fourCC("EQAp"), componentFlags: 0, componentFlagsMask: 0)

''', "ChannelMatrix AU description")
source = insert_once(source, '''        AUAudioUnit.registerSubclass(EffectsAudioUnit.self, as: effectsDescription,
                                     name: "EQApp: Effects", version: 1)
        return true
''', r'''        AUAudioUnit.registerSubclass(ChannelMatrixAudioUnit.self, as: channelMatrixDescription,
                                     name: "EQApp: Channel Matrix", version: 1)
''', "ChannelMatrix AU registration")
path.write_text(source, encoding="utf-8")

# 6) Insert the node into the actual signal chain immediately before the safety limiter.
path, source = read("Audio/AudioEngineManager.swift")
source = insert_once(source, "    let compensation: LoudnessCompensationNode\n",
                     "    let channelMatrix: ChannelMatrixNode\n", "AudioEngineManager property")
source = insert_once(source, "        self.compensation = compensation\n",
                     "        let channelMatrix = ChannelMatrixNode()\n        self.channelMatrix = channelMatrix\n",
                     "AudioEngineManager initialization")
old_chain = "effects.effectUnit, effects.timePitchUnit, limiter.effectUnit]"
new_chain = "effects.effectUnit, effects.timePitchUnit, channelMatrix.effectUnit, limiter.effectUnit]"
if old_chain in source:
    source = source.replace(old_chain, new_chain, 1)
elif new_chain not in source:
    raise SystemExit("AudioEngineManager signal-chain anchor not found")
path.write_text(source, encoding="utf-8")

# 7) Expose working controls in DSP Console.
path, source = read("UI/Common/DSPConsoleView.swift")
lines = source.splitlines(keepends=True)
group_index = next((i for i, line in enumerate(lines)
                    if '["PARAM", "FX", "DYN", "SPACE"' in line), None)
if group_index is None:
    raise SystemExit("Console DSP section group not found")
if '"ROUTE"' not in lines[group_index]:
    lines[group_index] = lines[group_index].replace('"SPACE"]', '"SPACE", "ROUTE"]', 1)
source = "".join(lines)

if 'selectedSection == "ROUTE"' not in source:
    lines = source.splitlines(keepends=True)
    space_index = next((i for i, line in enumerate(lines)
                        if 'selectedSection == "SPACE" { spaceSection }' in line), None)
    if space_index is None:
        raise SystemExit("Console SPACE branch insertion point not found")
    indent = lines[space_index][:len(lines[space_index]) - len(lines[space_index].lstrip())]
    lines.insert(space_index + 1, indent + 'else if selectedSection == "ROUTE" { channelMatrixSection }' + chr(10))
    source = "".join(lines)

label_anchor = 'case "SPACE": return "มิติเสียง"'
if 'case "ROUTE":' not in source:
    if label_anchor not in source:
        raise SystemExit("Console section label anchor not found")
    source = source.replace(label_anchor, 'case "ROUTE": return "จัดการช่องเสียง"' + chr(10) + '        ' + label_anchor, 1)

icon_anchor = 'case "SPACE": return "circle.lefthalf.filled"'
if 'case "ROUTE": return "arrow.left.arrow.right"' not in source:
    if icon_anchor not in source:
        raise SystemExit("Console section icon anchor not found")
    source = source.replace(icon_anchor, 'case "ROUTE": return "arrow.left.arrow.right"' + chr(10) + '        ' + icon_anchor, 1)

source = insert_once(source, "    private var signalSection: some View {\n", r'''    private var channelMatrixSection: some View {
        let matrix = appState.engine.channelMatrix
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("CHANNEL MATRIX", subtitle: "STEREO · MONO · L/R · MID/SIDE · POLARITY")
            Picker("MONITOR MODE", selection: Binding(
                get: { matrix.settings.mode },
                set: { mode in matrix.update { $0.mode = mode } }
            )) {
                ForEach(ChannelMatrixMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.menu)

            controlSlider(title: "LEFT GAIN", value: Binding(
                get: { matrix.settings.leftGainDB },
                set: { value in matrix.update { $0.leftGainDB = value } }
            ), range: -24...12, unit: "dB")
            controlSlider(title: "RIGHT GAIN", value: Binding(
                get: { matrix.settings.rightGainDB },
                set: { value in matrix.update { $0.rightGainDB = value } }
            ), range: -24...12, unit: "dB")
            controlSlider(title: "STEREO BALANCE", value: Binding(
                get: { matrix.settings.balance },
                set: { value in matrix.update { $0.balance = value } }
            ), range: -1...1, unit: "L/R")
            Toggle("Invert Left Polarity", isOn: Binding(
                get: { matrix.settings.invertLeft },
                set: { value in matrix.update { $0.invertLeft = value } }
            ))
            Toggle("Invert Right Polarity", isOn: Binding(
                get: { matrix.settings.invertRight },
                set: { value in matrix.update { $0.invertRight = value } }
            ))
            HStack {
                Text(matrix.isDSPAvailable ? "DSP ACTIVE" : "DSP UNAVAILABLE")
                    .font(.caption.bold())
                    .foregroundStyle(matrix.isDSPAvailable ? .green : .orange)
                Spacer()
                Button("Reset") { matrix.reset() }.buttonStyle(.bordered)
            }
            Text("การเปลี่ยนโหมดและค่าช่องสัญญาณจะประมวลผลใน AudioEngine ก่อน Limiter ไม่ใช่การปรับภาพหน้าจอ")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

''', "Console Channel Matrix UI")
source = source.replace('"Effects / Stereo", "Time & Pitch", "True Peak Limiter"',
                        '"Effects / Stereo", "Time & Pitch", "Channel Matrix", "True Peak Limiter"', 1)
path.write_text(source, encoding="utf-8")

# 8) Deterministic unit tests for all modes and safety clamps.
Path("Tests/ChannelMatrixTests.swift").write_text(r'''import XCTest
@testable import EQApp

final class ChannelMatrixTests: XCTestCase {
    private func close(_ a: Float, _ b: Float, accuracy: Float = 0.0001,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a, b, accuracy: accuracy, file: file, line: line)
    }

    func testStereoPassesSignalUnchanged() {
        let output = ChannelMatrixCore.processSample(0.25, -0.5, params: .neutral)
        close(output.0, 0.25)
        close(output.1, -0.5)
    }

    func testMonoSumsBothChannels() {
        var p = ChannelMatrixParams.neutral; p.mode = 1
        let output = ChannelMatrixCore.processSample(0.8, 0.2, params: p)
        close(output.0, 0.5); close(output.1, 0.5)
    }

    func testLeftOnlyAndRightOnly() {
        var p = ChannelMatrixParams.neutral; p.mode = 2
        var output = ChannelMatrixCore.processSample(0.4, 0.7, params: p)
        close(output.0, 0.4); close(output.1, 0)
        p.mode = 3
        output = ChannelMatrixCore.processSample(0.4, 0.7, params: p)
        close(output.0, 0); close(output.1, 0.7)
    }

    func testSwapAndMidSideMonitor() {
        var p = ChannelMatrixParams.neutral; p.mode = 4
        var output = ChannelMatrixCore.processSample(0.8, 0.2, params: p)
        close(output.0, 0.2); close(output.1, 0.8)
        p.mode = 5
        output = ChannelMatrixCore.processSample(0.8, 0.2, params: p)
        close(output.0, 0.5); close(output.1, 0.5)
        p.mode = 6
        output = ChannelMatrixCore.processSample(0.8, 0.2, params: p)
        close(output.0, 0.3); close(output.1, -0.3)
    }

    func testIndependentPolarityAndBalance() {
        var p = ChannelMatrixParams.neutral
        p.invertLeft = true; p.balance = 0.5
        let output = ChannelMatrixCore.processSample(1, 1, params: p)
        close(output.0, -0.5); close(output.1, 1)
    }

    func testSettingsClampInvalidValues() {
        var s = ChannelMatrixSettings()
        s.leftGainDB = .infinity
        s.rightGainDB = 99
        s.balance = .nan
        let clean = s.clamped()
        XCTAssertEqual(clean.leftGainDB, 0)
        XCTAssertEqual(clean.rightGainDB, 12)
        XCTAssertEqual(clean.balance, 0)
    }

    func testGainUsesDecibels() {
        var p = ChannelMatrixParams.neutral
        p.leftGain = powf(10, 6 / 20)
        let output = ChannelMatrixCore.processSample(1, 1, params: p)
        close(output.0, 1.9952623, accuracy: 0.0002)
        close(output.1, 1)
    }
}
''', encoding="utf-8")

project, project_source = read("project.yml")
project_source = project_source.replace('CFBundleShortVersionString: "2.7"', 'CFBundleShortVersionString: "2.8"')
project_source = project_source.replace('CFBundleVersion: "27"', 'CFBundleVersion: "28"')
if 'CFBundleShortVersionString: "2.8"' not in project_source or 'CFBundleVersion: "28"' not in project_source:
    raise SystemExit("Could not set EQApp version 2.8 / build 28")
project.write_text(project_source, encoding="utf-8")

print("Applied EQApp Channel Matrix DSP + UI + tests (v2.8 development patch).")
