from pathlib import Path
import re

project = Path("project.yml")
if not project.is_file():
    raise SystemExit("project.yml not found")
text = project.read_text(encoding="utf-8")

def set_values(source, key, value):
    pattern = re.compile(rf"(?m)^(\s*{re.escape(key)}:\s*)[^\n#]+")
    updated, count = pattern.subn(lambda m: m.group(1) + value, source)
    if count < 1:
        raise SystemExit(f"Could not update {key}")
    return updated

for key, value in [
    ("CFBundleShortVersionString", '"3.2"'),
    ("CFBundleVersion", '"32"'),
    ("MARKETING_VERSION", '"3.2"'),
    ("CURRENT_PROJECT_VERSION", '"32"'),
]:
    text = set_values(text, key, value)
project.write_text(text, encoding="utf-8")

plist_path = Path("ShareExtension/Info.plist")
if not plist_path.is_file():
    raise SystemExit("ShareExtension/Info.plist missing")
plist = plist_path.read_text(encoding="utf-8")
plist = plist.replace("<string>3.1</string>", "<string>3.2</string>")
plist = plist.replace("<string>31</string>", "<string>32</string>")
plist_path.write_text(plist, encoding="utf-8")

for key, expected in [
    ("CFBundleShortVersionString", '"3.2"'),
    ("CFBundleVersion", '"32"'),
]:
    values = re.findall(rf"(?m)^\s*{re.escape(key)}:\s*([^\n#]+)", text)
    if not values or any(v.strip() != expected for v in values):
        raise SystemExit(f"Inconsistent {key}: {values}")

print("EQApp version metadata verified: 3.2 (32), including Share Extension")

# Trigger EQApp 3.2 unsigned IPA build after version metadata preparation.
