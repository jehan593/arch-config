"""Validate the upstream file before updating either the cache or Firefox."""
from configparser import ConfigParser, Error as ConfigError
from pathlib import Path
import re
import subprocess
import sys

from safe_files import read_file, write_file

URL = "https://raw.githubusercontent.com/yokoffing/Betterfox/main/user.js"
DATA = Path(__file__).resolve().parents[1] / "data/firefox"
CACHE = Path.home() / ".cache/arch-config/betterfox-user.js"
PREF = re.compile(r'user_pref\("([^"\\]+)",\s*(?:true|false|-?\d+|"(?:[^"\\]|\\.)*")\);\s*(?://.*)?')


def validate(text, upstream=True):
    if upstream and not re.search(r'END: BETTERFOX\s*\*+\s*\*+/\s*\Z', text):
        raise ValueError("Incomplete Betterfox file")
    # Do not treat comment markers inside strings or line comments as code.
    lines = re.sub(r'"(?:[^"\\]|\\.)*"|//[^\n]*|/\*.*?\*/',
                   lambda m: "" if m[0].startswith("/*") else m[0], text, flags=re.S).splitlines()
    prefs = [s.strip() for s in lines if s.strip() and not s.strip().startswith("//")]
    # Normal upstream files have over 100 active preferences.
    if (upstream and len(prefs) < 50) or not all(PREF.fullmatch(s) for s in prefs):
        raise ValueError("Invalid Firefox preferences")


def build():
    cached = read_file(CACHE)
    try:
        validate((cached or b"").decode())
    except ValueError:
        cached = None
    cmd = ["curl", "-fsSL", "--max-time", "45", "-w", "\n%{http_code}"]
    if cached:
        cmd += ["-z", str(CACHE)]
    response = subprocess.run([*cmd, URL], capture_output=True)
    raw, _, code = response.stdout.rpartition(b"\n")
    offline = response.returncode != 0
    if cached and (offline or code == b"304"):
        raw = cached
    elif offline or code != b"200":
        raise ValueError("Betterfox download failed")
    text = raw.decode()
    validate(text)
    remove = set((DATA / "user-removals.txt").read_text().splitlines())
    overrides = (DATA / "user-overrides.js").read_text()
    validate(overrides, upstream=False)
    lines = []
    for line in text.splitlines(keepends=True):
        pref = PREF.fullmatch(line.strip())
        if not pref or pref[1] not in remove:
            lines.append(line)
    result = "".join(lines) + "\n" + overrides
    validate(result, upstream=False)
    if raw != cached:
        write_file(CACHE, raw)
    return result.encode(), offline


def profiles():
    seen = set()
    for folder in (".config/mozilla/firefox", ".mozilla/firefox"):
        root = Path.home() / folder
        ini = root / "profiles.ini"
        if not ini.is_file():
            continue
        parser = ConfigParser(interpolation=None)
        parser.read_string(ini.read_text())
        for section in parser:
            if not re.fullmatch(r"Profile\d+", section):
                continue
            entry = parser[section]
            path = Path(entry["Path"])
            if entry.getboolean("IsRelative", fallback=True):
                path = root / path
            elif not path.is_absolute():
                raise ValueError("Invalid absolute Firefox profile path")
            path = path.resolve()
            if path.is_dir() and path not in seen:
                seen.add(path)
                yield path


def replace_profile(path, data):
    old = read_file(path)
    if old == data:
        return "current"
    if old is not None:
        write_file(path.with_name("user.js.arch-config.bak"), old)
    write_file(path, data)
    return "updated"


def run(action):
    data, offline = build()
    if offline:
        print("cached|Could not refresh Betterfox. Comparing with cached preferences only.")
    paths = list(profiles())
    if not paths:
        print("missing|No registered Firefox profiles found")
        return 1 if action == "apply" else 0
    failed = offline
    for folder in paths:
        path = folder / "user.js"
        try:
            if action == "apply" and not offline:
                status = replace_profile(path, data)
            else:
                status = "current" if read_file(path) == data else "outdated"
            print(f"{status}|{folder.name}")
        except (OSError, ValueError) as error:
            print(f"error|{folder.name}: {error}")
            failed = True
    return int(failed)


if __name__ == "__main__":
    try:
        sys.exit(run(sys.argv[1]))
    except (OSError, ValueError, KeyError, ConfigError) as error:
        print(f"error|{error}")
        sys.exit(1)
