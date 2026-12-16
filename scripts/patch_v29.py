from pathlib import Path

path = Path("Services/PerTrackPresetStore.swift")
if not path.is_file():
    raise SystemExit("PerTrackPresetStore.swift not found")

source = path.read_text(encoding="utf-8")
old = """        Publishers.Merge(eq.$gains.map { _ in () }, eq.$preampDB.map { _ in () })
            .dropFirst(2)
            .debounce(for: .milliseconds(800), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.eqChanged() }
            .store(in: &cancellables)
"""
new = """        // Observe the node as a whole: its Published properties are private(set)
        // and the projected publishers are not available to this coordinator.
        eq.objectWillChange
            .debounce(for: .milliseconds(800), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.eqChanged() }
            .store(in: &cancellables)
"""
if old in source:
    source = source.replace(old, new, 1)
elif "eq.objectWillChange" not in source:
    raise SystemExit("PerTrackPresetStore EQ observation anchor not found")
path.write_text(source, encoding="utf-8")
print("EQ preset observation fixed")
