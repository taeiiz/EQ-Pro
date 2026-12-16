from pathlib import Path

path = Path("Audio/Measurement/MeasurementEngine.swift")
if not path.is_file():
    raise SystemExit("Audio/Measurement/MeasurementEngine.swift not found")

source = path.read_text(encoding="utf-8")

old_sig = """    private func teardownProbe() {
"""
new_sig = """    private func teardownProbe(clearCapture: Bool = true) {
"""
if old_sig in source:
    source = source.replace(old_sig, new_sig, 1)
elif new_sig not in source:
    raise SystemExit("teardownProbe declaration anchor not found")

old_clear = """        captureBuffers.removeAll()
    }

    // MARK: - Analysis (relative magnitude, log bins)
"""
new_clear = """        if clearCapture {
            captureBuffers.removeAll(keepingCapacity: true)
        }
    }

    // MARK: - Analysis (relative magnitude, log bins)
"""
if old_clear in source:
    source = source.replace(old_clear, new_clear, 1)
elif new_clear not in source:
    raise SystemExit("teardownProbe capture cleanup anchor not found")

old_call = """        probe.stop()
        teardownProbe()
        phase = .processing

        let result = try processCapture(sampleRate: inFormat.sampleRate)
"""
new_call = """        probe.stop()
        // Remove the input tap/player but retain captured PCM until analysis finishes.
        teardownProbe(clearCapture: false)
        phase = .processing

        let result = try processCapture(sampleRate: inFormat.sampleRate)
"""
if old_call in source:
    source = source.replace(old_call, new_call, 1)
elif new_call not in source:
    raise SystemExit("measurement completion anchor not found")

old_process = """    private func processCapture(sampleRate: Double) throws -> MeasurementResult {
        var samples: [Float] = []
"""
new_process = """    private func processCapture(sampleRate: Double) throws -> MeasurementResult {
        defer { captureBuffers.removeAll(keepingCapacity: true) }
        var samples: [Float] = []
"""
if old_process in source:
    source = source.replace(old_process, new_process, 1)
elif new_process not in source:
    raise SystemExit("processCapture cleanup anchor not found")

if "teardownProbe(clearCapture: false)" not in source:
    raise SystemExit("captured buffers are still cleared before analysis")
if "defer { captureBuffers.removeAll(keepingCapacity: true) }" not in source:
    raise SystemExit("capture buffers are not released after analysis")
path.write_text(source, encoding="utf-8")
print("Measurement capture lifecycle fixed: retain PCM through analysis and release afterward")
