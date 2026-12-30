#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ARCH_CONFIG_PATH=$PWD
export HOME=$(mktemp -d)
trap 'rm -rf -- "$HOME"' EXIT
python3 - "$HOME" <<'PY'
from pathlib import Path
import runpy, sys, json
root = Path(sys.argv[1])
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
        assert data["AIModeSettings"] == data["GeminiSettings"] == 1
        assert data["HelpMeWriteSettings"] == data["DevToolsGenAiSettings"] == 2
        assert data["SearchContentSharingSettings"] == 1
        ext = "ddkjiahejlhfcafbddmgiahcphecmpfh"
        assert data["3rdparty"]["extensions"][ext]["defaultFiltering"] == "complete"
        assert data["ExtensionSettings"][ext]["toolbar_pin"] == "default_pinned"
        assert data["VoiceTypingSettings"] == data["TabCompareSettings"] == 2
    if key == "09":
        assert data["BraveLocalAIEnabled"] is False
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
source helpers/link-helpers.sh
source helpers/tweak-status.sh
DOTDIR=$PWD GREEN='' RED=''
printfc() { :; }
ln -s "$DOTDIR/home/design.md" "$HOME/design.md"
echo original > "$HOME/design.md.arch-config.bak"
echo custom > "$HOME/cleanup.md"
_remove_retired_links
[[ $(cat "$HOME/design.md") == original && $(cat "$HOME/cleanup.md") == custom ]]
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
