from pathlib import Path
import re

path = Path("Tests/GraphicEQChannelMappingTests.swift")
if not path.is_file():
    raise SystemExit("Tests/GraphicEQChannelMappingTests.swift not found")

source = path.read_text(encoding="utf-8")
pattern = re.compile(r"(?m)^([ \t]*)(func[ \t]+test[A-Za-z0-9_]*[ \t]*\()")
matches = list(pattern.finditer(source))
if len(matches) != 3:
    raise SystemExit(f"Expected 3 GraphicEQ channel mapping test methods, found {len(matches)}")

# GraphicEQNode is MainActor-isolated because it is an ObservableObject.
# Keep the production API unchanged and run only these XCTest methods on MainActor.
for match in reversed(matches):
    start = match.start()
    line_start = source.rfind("\n", 0, start) + 1
    previous_line_start = source.rfind("\n", 0, max(0, line_start - 1)) + 1
    previous_line = source[previous_line_start:line_start].strip()
    if previous_line != "@MainActor":
        indent = match.group(1)
        source = source[:start] + indent + "@MainActor\n" + source[start:]

if source.count("@MainActor\n") < 3:
    raise SystemExit("Failed to annotate all channel mapping test methods")

path.write_text(source, encoding="utf-8")
print("GraphicEQ channel mapping XCTest methods are MainActor-isolated")
