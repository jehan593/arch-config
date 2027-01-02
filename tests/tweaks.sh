#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ARCH_CONFIG_PATH=$PWD
export HOME=$(mktemp -d)
trap 'rm -rf -- "$HOME"' EXIT
python3 - "$HOME" <<'PY'
from pathlib import Path
from unittest.mock import patch
import runpy, sys, json
root = Path(sys.argv[1])
grub = runpy.run_path("helpers/grub-tweak.py")
status = grub["status"]
defaults, custom, cfg = root / "defaults", root / "40_custom", root / "grub.cfg"
status.__globals__.update(DEFAULTS=defaults, CUSTOM=custom)
source, theme = root / "nord", root / "themes/arch-config-nord"
source.mkdir()
(source / "theme.txt").write_text("nord")
assert status(cfg, source) == "unapplied"
theme.mkdir(parents=True)
(theme / "theme.txt").write_text("nord")
(theme / ".arch-config-managed").write_text("arch-config\n")
block = grub["replace_block"]
original_defaults = "GRUB_DISABLE_RECOVERY=true\n"
defaults.write_text(block(original_defaults, "grub-settings", grub["theme_settings"](theme)))
assert "GRUB_DISABLE_RECOVERY=false\n" in defaults.read_text()
generated = """set timeout=-1
set timeout_style=menu
set theme=($root)/grub/themes/arch-config-nord/theme.txt
### BEGIN /etc/grub.d/10_linux ###
menuentry 'Linux' $menuentry_id_option 'gnulinux-simple-test' {
    linux /vmlinuz root=/dev/test quiet splash loglevel=3 systemd.unit=graphical.target
    initrd /microcode.img /initramfs.img
}
submenu 'Advanced' {
    menuentry 'Maintenance' $menuentry_id_option 'gnulinux-linux-recovery-test' {
        linux /vmlinuz root=/dev/test single
        initrd /microcode.img /initramfs.img
    }
    menuentry 'Another kernel' --id 'gnulinux-other-advanced-test' {
        linuxefi /other root=LABEL=system
    }
    menuentry 'Another rescue' --id 'gnulinux-other-recovery-test' {
        linuxefi /other root=LABEL=system systemd.unit=rescue.target
    }
}
### END /etc/grub.d/10_linux ###
"""
entry = block("", "grub-tty", grub["tty_entry"](generated))
assert "linux /vmlinuz root=/dev/test systemd.unit=multi-user.target\n" in entry
assert "initrd /microcode.img /initramfs.img" in entry
assert "menuentry_id_option" not in entry
alternate = generated.replace("linux /vmlinuz root=/dev/test quiet splash loglevel=3 systemd.unit=graphical.target",
    """linuxefi /other rd.luks.name=test=crypt rootflags="subvol=quiet splash data" quiet loglevel=7 -- quiet""")
assert ('linuxefi /other rd.luks.name=test=crypt rootflags="subvol=quiet splash data" '
        'loglevel=7 systemd.unit=multi-user.target -- quiet') in grub["tty_entry"](alternate)
custom.write_text(grub["HEADER"] + entry)
custom.chmod(0o755)
cfg.write_text(generated + entry)
assert status(cfg, source) == "applied"
for path, old, new, reason in (
    (defaults, "=-1", "=5", "GRUB settings"),
    (defaults, "RECOVERY=false", "RECOVERY=true", "GRUB settings"),
    (custom, "multi-user", "graphical", "TTY entry"),
    (cfg, "multi-user", "graphical", "generated TTY"),
    (cfg, "single", "single systemd.unit=graphical.target", "missing rescue entry for /vmlinuz"),
    (cfg, "other-recovery", "other-advanced", "missing rescue entry for /other"),
    (cfg, "=-1", "=1", "timeout"),
    (theme / "theme.txt", "nord", "edited", "theme.txt"),
):
    original = path.read_text()
    path.write_text(original.replace(old, new))
    assert reason in status(cfg, source)
    path.write_text(original)
original = defaults.read_text()
defaults.write_text(original + "GRUB_TIMEOUT=5\n")
assert "later assignment to GRUB_TIMEOUT" in status(cfg, source)
defaults.write_text(original)
custom.chmod(0o644)
assert "disabled" in status(cfg, source)
custom.chmod(0o755)
cfg.unlink()
assert "missing grub.cfg" in status(cfg, source)
cfg.write_text(generated + entry)

# A later override can suppress native recovery. Reject that menu before
# installing it and restore the original files, including custom entries.
original_custom = grub["HEADER"] + "# user entry\n"
defaults.write_text(original_defaults)
custom.write_text(original_custom)
with patch("subprocess.check_output", return_value=generated.replace("single", "quiet")) as generate, \
        patch("subprocess.run") as install:
    try:
        grub["manage"]("apply", cfg, source)
    except ValueError as error:
        assert "rescue entry" in str(error)
    else:
        raise AssertionError("installed a menu without recovery")
    install.assert_not_called()
    assert defaults.read_text() == original_defaults and custom.read_text() == original_custom
    generate.return_value = generated
    grub["manage"]("apply", cfg, source)
    assert defaults.read_text() == original and custom.read_text() == original_custom + entry
    generate.return_value = generated + entry
    grub["manage"]("apply", cfg, source)
    install.assert_called_once_with(["grub-mkconfig", "-o", str(cfg)], check=True)
    grub["manage"]("revert", cfg, source)
    assert defaults.read_text() == original_defaults and custom.read_text() == original_custom

module = runpy.run_path("helpers/tweak-files.py")
manage = module["manage"]
for key in module["POLICIES"]:
    assert manage(key, "status", root) == "unapplied"
    manage(key, "apply", root)
    manage(key, "apply", root)
    assert manage(key, "status", root) == "applied"
    dest = root / "etc" / module["POLICIES"][key]
    original = dest.read_bytes()
    data = json.loads(original)
    if key == "08":
        assert "GenAiDefaultSettings" not in data
        assert data["AIModeSettings"] == 1 and "GeminiSettings" not in data
        assert data["NetworkPredictionOptions"] == 2
        assert data["SpellCheckServiceEnabled"] is False
        assert data["HelpMeWriteSettings"] == data["DevToolsGenAiSettings"] == 2
        assert data["SearchContentSharingSettings"] == 1
        ext = "ddkjiahejlhfcafbddmgiahcphecmpfh"
        assert data["3rdparty"]["extensions"][ext]["defaultFiltering"] == "complete"
        assert data["ExtensionSettings"][ext]["toolbar_pin"] == "default_pinned"
        assert data["VoiceTypingSettings"] == data["TabCompareSettings"] == 2
    if key == "09":
        assert data["BraveLocalAIEnabled"] is False
        assert data["BraveVPNDisabled"] is True
    if key == "10":
        ubo = data["policies"]["3rdparty"]["Extensions"]["uBlock0@raymondhill.net"]
        assert ubo["toOverwrite"]["trustedSiteDirectives"] == ["chrome-extension-scheme", "moz-extension-scheme"]
    dest.write_text("{}")
    assert manage(key, "status", root) == "partial"
    assert "missing" in manage(key, "detail", root)
    dest.write_text("{")
    assert manage(key, "detail", root) == "partial|invalid JSON"
    manage(key, "apply", root)
    assert dest.read_bytes() == original
    dest.write_text("{}")
    manage(key, "revert", root)
    manage(key, "revert", root)
    assert manage(key, "status", root) == "unapplied"
PY
# Exercise the native Cinnamon callback without connecting to a desktop.
python3 - <<'PY'
from pathlib import Path
from types import SimpleNamespace
from copy import deepcopy

code = Path("tools/twk.sh").read_text().split("_twk_set_native_cinnamon_slideshow() {", 1)[1]
code = code.split("folder = str(", 1)[1].split("GLib.timeout_add(100, configure_when_ready)", 1)[0]
code = code[code.index("bg_list = "):]

class Monitors(list):
    def get_n_items(self):
        return len(self)

    def save(self):
        saved[:] = deepcopy(self)

saved = Monitors([SimpleNamespace(props=SimpleNamespace(
    slideshow_source="", slideshow=False, picture_options="none")) for _ in range(2)])
CinnamonBg = SimpleNamespace(List=SimpleNamespace(new=lambda: deepcopy(saved)))
GLib = SimpleNamespace(MainLoop=lambda: SimpleNamespace(quit=lambda: None), timeout_add=lambda *args: None)
source = "directory:///fake"
exec(code)
assert configure_when_ready() is False
assert all(m.props.slideshow and m.props.picture_options == "zoom" for m in saved)
verification[1].props.slideshow = False
assert verify_saved() is True and not result["done"]
verification[1].props.slideshow = True
assert verify_saved() is False and result["done"]
PY
echo "Tweak tests passed"
