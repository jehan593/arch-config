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
    if key == "10":
        ubo = data["policies"]["3rdparty"]["Extensions"]["uBlock0@raymondhill.net"]
        assert ubo["toOverwrite"]["trustedSiteDirectives"] == ["chrome-extension-scheme", "moz-extension-scheme"]
    dest.write_text("{}")
    assert manage(key, "status", root) == "partial"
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
echo "Tweak tests passed"
