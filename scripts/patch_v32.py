from pathlib import Path
import shutil

root = Path(__file__).resolve().parent.parent
project = Path.cwd()
files = {
    root / "modules/v3/AdvancedDSPToolkit.swift": project / "Audio/AdvancedDSPToolkit.swift",
    root / "modules/v3/AdvancedDSPToolkitTests.swift": project / "Tests/AdvancedDSPToolkitTests.swift",
    root / "modules/v3/AdvancedDSPAnalysis.swift": project / "Audio/AdvancedDSPAnalysis.swift",
    root / "modules/v3/AdvancedDSPAnalysisTests.swift": project / "Tests/AdvancedDSPAnalysisTests.swift",
}
for source, destination in files.items():
    if not source.is_file():
        raise SystemExit(f"Missing v3 source: {source}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
print("EQApp v3 advanced DSP toolkit installed (100+ deterministic operations)")
