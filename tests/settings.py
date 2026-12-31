"""Offline regression tests for app settings and Firefox."""
import contextlib
import io
import json
import os
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch, Mock

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "helpers"))
import betterfox
from safe_files import write_file

config = runpy.run_path(str(root / "helpers/config-merge.py"))
manage = config["manage"]


def settings(home):
    path = home / "settings.json"
    backup = home / "settings.json.ai-bak"
    wanted = {"telemetry": {"enabled": False}, "size": 1, "auto_install_extensions": {"nord": True}}
    args = ("Zed", path, "json", json.dumps(wanted))
    original = b'{"size":true,"telemetry":{"enabled":true},"other":1}'
    path.write_bytes(original)
    assert manage("apply", *args) == "changed"
    data = json.loads(path.read_bytes())
    assert type(data["size"]) is int
    assert data["auto_install_extensions"]["nord"] is True
    assert manage("apply", *args) == "unchanged"
    assert backup.read_bytes() == original
    data.update(size=12, other=5)
    path.write_text(json.dumps(data))
    assert manage("reset", *args) == "merged"
    assert json.loads(path.read_bytes()) == {"size": 12, "other": 5, "telemetry": {"enabled": True}}
    assert manage("reset", *args) == "none"

    original = b'''{ // URL
      "url": "https://example.org/,}", /* untouched */
      "auto_install_extensions": {"nord":false,},
      "telemetry": {"enabled":true, "keep":2,}, }'''
    path.write_bytes(original)
    assert manage("apply", *args) == "changed"
    applied = path.read_bytes()
    assert b"/* untouched */" in applied and b'"nord":false' in applied and b'"enabled":false' in applied
    assert manage("apply", *args) == "unchanged"
    path.write_bytes(applied + b"\n// later")
    assert manage("reset", *args) == "edited"
    assert backup.read_bytes() == original
    path.write_bytes(applied)
    assert manage("reset", *args) == "restored"
    assert path.read_bytes() == original

    for raw in [b'{"telemetry":false}', b'[]', b'{"size":1,"size":2}', b'{']:
        path.write_bytes(raw)
        try:
            manage("apply", *args)
            raise AssertionError("invalid object accepted")
        except ValueError:
            assert path.read_bytes() == raw
    path.write_bytes(b'{}')
    backup.symlink_to(home / "missing")
    try:
        manage("apply", *args)
        raise AssertionError("overwrote a symlink")
    except ValueError:
        assert path.read_bytes() == b'{}'
    backup.unlink()

    with patch.object(Path, "replace", side_effect=OSError):
        try:
            write_file(path, b"new")
            raise AssertionError("expected write failure")
        except OSError:
            assert list(home.iterdir()) == [path] and path.read_bytes() == b"{}"

    args = ("Codex", path, "toml", str(root / "data/codex.toml"))
    path.write_text('# keep\n[other]\nkey = "value"\n')
    assert manage("apply", *args) == "changed"
    assert manage("apply", *args) == "unchanged"
    with path.open("a") as f:
        f.write("\n# later\n")
    assert manage("reset", *args) == "edited"
    assert "# later" in path.read_text() and "# keep" in path.read_text() and backup.exists()


def firefox(home):
    base = home / ".config/mozilla/firefox"
    assert list(betterfox.profiles()) == []
    (base / "one").mkdir(parents=True)
    (base / "ignored").mkdir()
    (base / "ignored/times.json").touch()
    outside = home / "profile two"
    outside.mkdir()
    (base / "profiles.ini").write_text(
        f"[Profile0]\nPath=one\nIsRelative=1\n[Profile1]\nPath={outside}\nIsRelative=0\n")
    with patch.dict(os.environ, XDG_CONFIG_HOME=str(home / "elsewhere")):
        assert list(betterfox.profiles()) == []
    target = base / "one/user.js"
    target.write_text("old")
    body = b'// Betterfox\nuser_pref("browser.search.suggest.enabled", true);\n'
    body += b'user_pref("test", false);\n' * 51 + b'/* END: BETTERFOX \n****/\n'
    cache = home / "cache"
    with patch.object(betterfox, "CACHE", cache), patch("subprocess.run") as curl, \
            contextlib.redirect_stdout(io.StringIO()):
        curl.return_value = Mock(returncode=0, stdout=body + b"\n200")
        assert betterfox.run("check") == 0 and target.read_text() == "old"
        assert betterfox.run("apply") == 0
        result = target.read_bytes()
        assert b"browser.search.suggest.enabled" not in result and b"media.peerconnection.enabled" in result
        assert (outside / "user.js").read_bytes() == result
        assert not (base / "ignored/user.js").exists()
        curl.return_value = Mock(returncode=0, stdout=b"\n304")
        assert betterfox.run("apply") == 0
        assert (base / "one/user.js.arch-config.bak").read_text() == "old"
        target.write_text("custom")
        for invalid in [b"<html>", body[:-30], b"alert(1);\n" + body]:
            curl.return_value = Mock(returncode=0, stdout=invalid + b"\n200")
            try:
                betterfox.run("apply")
                raise AssertionError("invalid download accepted")
            except ValueError:
                assert cache.read_bytes() == body
        curl.return_value = Mock(returncode=7, stdout=b"\n000")
        assert betterfox.run("apply") == 1 and target.read_text() == "custom"
        curl.return_value = Mock(returncode=0, stdout=b"\n304")
        target.unlink()
        target.symlink_to(home / "missing")
        assert betterfox.run("apply") == 1 and not (home / "missing").exists()


with TemporaryDirectory() as tmp, patch.dict(os.environ, HOME=tmp, XDG_CONFIG_HOME=""):
    settings(Path(tmp))
    firefox(Path(tmp))
print("Settings and Firefox tests passed")
