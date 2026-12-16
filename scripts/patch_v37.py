"""EQApp v3.3 — Pro Console (rack-style DSP console tab).

Installs the new console UI (UI/Console/*.swift), its unit tests, swaps the Console tab
to ProConsoleView, adds the camera usage string (QR scanning) and sets version 3.3 (33).
Idempotent: safe to run more than once.
"""
from pathlib import Path
import re
import shutil

root = Path(__file__).resolve().parent.parent
project = Path.cwd()

# 1) copy sources -------------------------------------------------------------
console_dir = root / "modules/v37/Console"
sources = sorted(console_dir.glob("*.swift"))
if not sources:
    raise SystemExit(f"No console sources in {console_dir}")
dest_dir = project / "UI/Console"
dest_dir.mkdir(parents=True, exist_ok=True)
for src in sources:
    shutil.copyfile(src, dest_dir / src.name)

tests_src = root / "modules/v37/ConsoleRecipeTests.swift"
if not tests_src.is_file():
    raise SystemExit(f"Missing {tests_src}")
(project / "Tests").mkdir(parents=True, exist_ok=True)
shutil.copyfile(tests_src, project / "Tests/ConsoleRecipeTests.swift")

# 2) swap the Console tab -----------------------------------------------------
root_tab = project / "UI/Common/RootTabView.swift"
if not root_tab.is_file():
    raise SystemExit("RootTabView.swift missing")
text = root_tab.read_text(encoding="utf-8")
if "ProConsoleView()" not in text:
    if "DSPConsoleView()" not in text:
        raise SystemExit("DSPConsoleView() not found in RootTabView.swift")
    text = text.replace("DSPConsoleView()", "ProConsoleView()")
    root_tab.write_text(text, encoding="utf-8")

# 3) project.yml: camera string + version -------------------------------------
spec = project / "project.yml"
if not spec.is_file():
    raise SystemExit("project.yml not found")
yml = spec.read_text(encoding="utf-8")

if "NSCameraUsageDescription" not in yml:
    pattern = re.compile(r"(?m)^(\s*)NSMicrophoneUsageDescription:[^\n]*\n")
    match = pattern.search(yml)
    if not match:
        raise SystemExit("NSMicrophoneUsageDescription anchor not found in project.yml")
    indent = match.group(1)
    line = (f'{indent}NSCameraUsageDescription: "EQApp ใช้กล้องเฉพาะตอนสแกน QR '
            f'เพื่อรับสูตรเสียงที่เพื่อนแชร์ — ไม่ได้บันทึกภาพหรือส่งออกนอกเครื่อง"\n')
    yml = yml[:match.end()] + line + yml[match.end():]


def set_values(source, key, value):
    pat = re.compile(rf"(?m)^(\s*{re.escape(key)}:\s*)[^\n#]+")
    updated, count = pat.subn(lambda m: m.group(1) + value, source)
    if count < 1:
        raise SystemExit(f"Could not update {key}")
    return updated


for key, value in [
    ("CFBundleShortVersionString", '"3.3"'),
    ("CFBundleVersion", '"33"'),
    ("MARKETING_VERSION", '"3.3"'),
    ("CURRENT_PROJECT_VERSION", '"33"'),
]:
    yml = set_values(yml, key, value)
spec.write_text(yml, encoding="utf-8")

plist_path = project / "ShareExtension/Info.plist"
if not plist_path.is_file():
    raise SystemExit("ShareExtension/Info.plist missing")
plist = plist_path.read_text(encoding="utf-8")
plist = plist.replace("<string>3.2</string>", "<string>3.3</string>")
plist = plist.replace("<string>32</string>", "<string>33</string>")
plist_path.write_text(plist, encoding="utf-8")

for key, expected in [("CFBundleShortVersionString", '"3.3"'), ("CFBundleVersion", '"33"')]:
    values = re.findall(rf"(?m)^\s*{re.escape(key)}:\s*([^\n#]+)", yml)
    if not values or any(v.strip() != expected for v in values):
        raise SystemExit(f"Inconsistent {key}: {values}")

print("EQApp v3.3 Pro Console installed (UI/Console, tests, camera string, version 3.3 (33))")
