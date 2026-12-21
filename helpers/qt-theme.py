"""Apply Nordic or restore only the Qt settings still managed by setup."""
import hashlib, json, os, subprocess, sys, tempfile
from pathlib import Path

reset = sys.argv[1] == "reset"
root = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
state = root / "arch-config-files/qt-theme.json"
theme = root / "Kvantum/Nordic"
url = ("https://raw.githubusercontent.com/EliverLara/Nordic/"
       "be5bda37ba01139650e34238336e58e065d2f406/kde/kvantum/Nordic/")
assets = {
    "Nordic.kvconfig": "eaa1bcc7bac2168f7127171996b6d0ae1239f8cc52399197dcbbd3d94ed01c3b",
    "Nordic.svg": "81abf806d921b34b1545e3beca795c6f04719966f9fd0036ae31e5883afdd1e7",
}
if reset and not state.exists():
    sys.exit()
saved = json.loads(state.read_text()) if state.exists() else {}
changes = {}
if theme.is_symlink() or state.is_symlink():
    sys.exit("Skipping symlinked Qt theme or backup")

for name, digest in assets.items():
    path = theme / name
    if path.exists():
        matches = hashlib.sha256(path.read_bytes()).hexdigest() == digest
        if reset and matches and saved.get(name):
            changes[path] = None
        elif not reset and not matches:
            sys.exit(f"Keeping customized {path}")
    elif not reset:
        data = subprocess.check_output(["curl", "-fsSL", "--max-time", "45", url + name])
        if hashlib.sha256(data).hexdigest() != digest:
            sys.exit(f"Checksum mismatch for {name}")
        changes[path] = data
        saved[name] = True

appearance = {"style": "kvantum", "custom_palette": "false"}
for name, section, keys in [
    ("Kvantum/kvantum.kvconfig", "General", {"theme": "Nordic"}),
    ("qt5ct/qt5ct.conf", "Appearance", appearance),
    ("qt6ct/qt6ct.conf", "Appearance", appearance),
]:
    path = root / name
    if reset and (name not in saved or not path.exists()):
        continue
    original = saved.setdefault(name, {"created": not path.exists()})
    text = path.read_text() if path.exists() else ""
    header = f"[{section}]"
    lines = text.splitlines(keepends=True)
    start = next((i for i, line in enumerate(lines) if line.strip() == header), None)
    if start is None:
        if reset:
            continue
        original["added_section"] = True
        lines.insert(0, header + "\n")
        start = 0
    end = next((i for i in range(start+1, len(lines)) if lines[i].startswith("[")), len(lines))
    block = lines[start+1:end]
    for key, value in keys.items():
        old = next((line for line in block if line.partition("=")[0].strip() == key), None)
        matches = old and old.partition("=")[2].strip() == value
        if reset:
            if matches and key in original:
                block[block.index(old)] = original[key] or ""
        elif not matches:
            original.setdefault(key, old)
            if old:
                block[block.index(old)] = f"{key}={value}\n"
            else:
                lines[start] = lines[start].rstrip("\n") + "\n"
                block.insert(0, f"{key}={value}\n")
    lines[start+1:end] = block
    if reset and original.get("added_section") and not any(block):
        del lines[start]
    result = "".join(lines)
    if result != text:
        changes[path] = None if not result and original["created"] else result.encode()

if not reset:
    changes = {state: json.dumps(saved, indent=2).encode(), **changes}
for path in changes:
    if path.is_symlink():
        sys.exit(f"Keeping symlink {path}")
for path, data in changes.items():
    if data is None:
        path.unlink()
    elif not path.exists() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
            tmp.write(data)
        Path(tmp.name).replace(path)
if reset:
    state.unlink()
