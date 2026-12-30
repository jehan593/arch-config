#!/bin/bash

# Cinnamon/Linux tweaks (fzf picker). Reruns are idempotent: they fix missing or
# wrong values but do not reset unrelated user settings.

source "$ARCH_CONFIG_PATH/helpers/colors-nord.sh"
source "$ARCH_CONFIG_PATH/helpers/printer.sh"
source "$ARCH_CONFIG_PATH/helpers/dep-checker.sh"

missing_deps=$(_test_dependencies fzf gsettings dconf python3 curl cinnamon-install-spice pacman) || {
    for dep in $missing_deps; do
        printfc "$NORD_RED" "Missing dependency: %s" "$dep"
    done
    exit 1
}

TWEAKS_DIR="${ARCH_CONFIG_PATH:-$(cd "$(dirname "$(realpath "$0")")/.." && pwd)}"

source "$TWEAKS_DIR/helpers/tweak-status.sh"

TWK_GRUB_THEME_SRC="$TWEAKS_DIR/data/grub/themes/nord"
TWK_GRUB_CFG="${TWK_GRUB_CFG:-/boot/grub/grub.cfg}"

_twk_confirm() {
    local prompt="$1" reply
    printfc -n "$NORD_YELLOW" "%s [Y/n]: " "$prompt"
    read -r reply
    [[ -z "$reply" || "$reply" =~ ^[Yy]([Ee][Ss])?$ ]]
}

_twk_install_pkg() {
    local pkg="$1"
    if pacman -Qi "$pkg" &>/dev/null; then
        printfc "$NORD_SNOW_1" "Already installed: %s" "$pkg"
        return 0
    fi
    printfc "$NORD_YELLOW" "Installing %s..." "$pkg"
    if sudo pacman -S --needed --noconfirm "$pkg"; then
        printfc "$NORD_GREEN" "Installed: %s" "$pkg"
    else
        printfc "$NORD_RED" "Failed to install: %s" "$pkg"
        return 1
    fi
}

_twk_install_aur_pkg() {
    local pkg="$1" helper
    if pacman -Qi "$pkg" &>/dev/null; then
        printfc "$NORD_SNOW_1" "Already installed: %s" "$pkg"
        return 0
    fi

    if command -v yay &>/dev/null; then
        helper=yay
    elif command -v paru &>/dev/null; then
        helper=paru
    else
        printfc "$NORD_RED" "Cannot install AUR package %s: install yay or paru first" "$pkg"
        return 1
    fi

    printfc "$NORD_YELLOW" "Installing AUR package %s with %s..." "$pkg" "$helper"
    if "$helper" -S --needed --noconfirm "$pkg"; then
        printfc "$NORD_GREEN" "Installed: %s" "$pkg"
    else
        printfc "$NORD_RED" "Failed to install: %s" "$pkg"
        return 1
    fi
}

_twk_tmpdir() {
    local dir="${TMPDIR:-/tmp}"
    [[ -d "$dir" ]] || dir=/tmp
    printf '%s\n' "$dir"
}

_twk_install_spice() {
    # Install a Cinnamon spice from the Linux Mint store only when missing.
    local kind="$1" uuid="$2"
    local dest="$HOME/.local/share/cinnamon/${kind}s/$uuid"
    local system_dest="/usr/share/cinnamon/${kind}s/$uuid"
    if [[ -d "$dest" || -d "$system_dest" ]]; then
        printfc "$NORD_SNOW_1" "Spice already present: %s" "$uuid"
        return 0
    fi
    local tmp zipdir
    tmp="$(mktemp -d "$(_twk_tmpdir)/twk-spice.XXXXXX")" || {
        printfc "$NORD_RED" "Failed to create temp dir for spice: %s" "$uuid"
        return 1
    }
    zipdir="$tmp/$uuid"
    printfc "$NORD_YELLOW" "Downloading spice: %s" "$uuid"
    if ! curl -fsSL "https://cinnamon-spices.linuxmint.com/files/${kind}s/${uuid}.zip" -o "$tmp/$uuid.zip"; then
        printfc "$NORD_RED" "Failed to download spice: %s" "$uuid"
        rm -rf "$tmp"
        return 1
    fi
    if ! python3 -m zipfile -e "$tmp/$uuid.zip" "$tmp" >/dev/null 2>&1; then
        printfc "$NORD_RED" "Failed to extract spice: %s" "$uuid"
        rm -rf "$tmp"
        return 1
    fi
    # zip usually contains <uuid>/...
    if [[ ! -d "$zipdir" ]]; then
        zipdir="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n1)"
    fi
    if [[ -z "$zipdir" || ! -d "$zipdir" ]]; then
        printfc "$NORD_RED" "Spice archive had no directory: %s" "$uuid"
        rm -rf "$tmp"
        return 1
    fi
    if cinnamon-install-spice "$kind" "$zipdir" >/dev/null 2>&1; then
        printfc "$NORD_GREEN" "Installed spice: %s" "$uuid"
        rm -rf "$tmp"
        return 0
    fi
    printfc "$NORD_RED" "Failed to install spice: %s" "$uuid"
    rm -rf "$tmp"
    return 1
}

_twk_ensure_gsetting() {
    local schema="$1" key="$2" want="$3"
    local current
    current="$(gsettings get "$schema" "$key" 2>/dev/null)" || {
        printfc "$NORD_RED" "Missing gsetting: %s %s" "$schema" "$key"
        return 1
    }
    if [[ "$current" == "$want" ]]; then
        printfc "$NORD_SNOW_1" "Already set: %s %s" "$schema" "$key"
        return 0
    fi
    if gsettings set "$schema" "$key" "$want" &&
        [[ "$(gsettings get "$schema" "$key")" == "$want" ]]; then
        printfc "$NORD_GREEN" "Set: %s %s" "$schema" "$key"
    else
        printfc "$NORD_RED" "Failed to set: %s %s" "$schema" "$key"
        return 1
    fi
}

_twk_register_wallpaper_folder() {
    local wallpaper_dir="$1"
    python3 - "$wallpaper_dir" <<'PY2'
import os, pathlib, sys

folder = str(pathlib.Path(sys.argv[1]).resolve())
config_home = os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config"))
new_path = pathlib.Path(config_home) / "cinnamon" / "backgrounds" / "user-folders.lst"
old_path = pathlib.Path.home() / ".cinnamon" / "backgrounds" / "user-folders.lst"
path = new_path if new_path.exists() or not old_path.exists() else old_path
path.parent.mkdir(parents=True, exist_ok=True)
folders = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
if folder not in folders:
    folders.append(folder)
    path.write_text("".join(item + "\n" for item in folders), encoding="utf-8")
PY2
    local rc=$?
    if [[ $rc -eq 0 ]]; then
        printfc "$NORD_GREEN" "Registered wallpaper folder with Cinnamon: %s" "$wallpaper_dir"
    else
        printfc "$NORD_RED" "Could not register wallpaper folder with Cinnamon: %s" "$wallpaper_dir"
        return 1
    fi
}

_twk_set_native_cinnamon_slideshow() {
    local wallpaper_dir="$1"
    python3 - "$wallpaper_dir" <<'PY2'
import pathlib, sys

try:
    import gi
    sys.path.insert(0, "/usr/share/cinnamon/cinnamon-settings")
    import config
    config.add_private_typelib_path()
    gi.require_version("CinnamonBg", "1.0")
    from gi.repository import CinnamonBg, GLib
except (ImportError, ValueError):
    raise SystemExit(2)  # Older Cinnamon: use its GSettings slideshow keys.

folder = str(pathlib.Path(sys.argv[1]).resolve())
source = "directory://" + folder
bg_list = CinnamonBg.List.new()
loop = GLib.MainLoop()
result = {"done": False}
verification = None

def verify_saved():
    if not verification.get_n_items() or verification.get_n_items() != bg_list.get_n_items():
        return True
    if any(not item.props.slideshow or item.props.slideshow_source != source
           or item.props.picture_options == "none" for item in verification):
        return True
    print(f"Verified Cinnamon slideshow for {verification.get_n_items()} monitor(s): {source}")
    result["done"] = True
    loop.quit()
    return False

def configure_when_ready():
    global verification
    if bg_list.get_n_items() == 0:
        return True
    count = 0
    for item in bg_list:
        changed = False
        if item.props.slideshow_source != source:
            item.props.slideshow_source = source
            changed = True
        if not item.props.slideshow:
            item.props.slideshow = True
            changed = True
        if item.props.picture_options == "none":
            item.props.picture_options = "zoom"
            changed = True
        if changed:
            count += 1
    if count:
        bg_list.save()
    # Read back through a fresh list so in-memory changes alone cannot pass.
    verification = CinnamonBg.List.new()
    GLib.timeout_add(100, verify_saved)
    return False

def timeout():
    if not result["done"]:
        print("Could not confirm the saved Cinnamon slideshow", file=sys.stderr)
        loop.quit()
    return False

GLib.timeout_add(100, configure_when_ready)
GLib.timeout_add_seconds(15, timeout)
loop.run()
raise SystemExit(0 if result["done"] else 1)
PY2
    return $?
}

_twk_resolve_spice_instance() {
    # Print the instance id used for a uuid in the current enabled-applets list.
    # Falls back to the provided default. Never prints an empty string.
    local uuid="$1" default_id="$2" current id
    current="$(gsettings get org.cinnamon enabled-applets 2>/dev/null)" || { printf '%s\n' "$default_id"; return 0; }
    id="$(python3 - "$uuid" "$default_id" "$current" <<'PY2'
import ast, sys
uuid, default, raw = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    entries = ast.literal_eval(raw)
except Exception:
    print(default)
    raise SystemExit
for e in entries:
    parts = str(e).split(':')
    if len(parts) >= 5 and ':'.join(parts[3:-1]) == uuid:
        inst = parts[-1].strip()
        if inst:
            print(inst)
            raise SystemExit
print(default)
PY2
)" || id="$default_id"
    [[ -n "$id" ]] || id="$default_id"
    printf '%s\n' "$id"
}

_twk_cinnamon_layout() {
    # Desired layout captured from this machine. Instance IDs are kept stable so
    # copied spice config filenames match. On rerun we preserve existing instance
    # IDs for applets already present and only fill missing slots.
    cat <<'EOF'
panel1:left:1:separator@cinnamon.org:1
panel1:right:23:systray@cinnamon.org:3
panel1:right:24:xapp-status@cinnamon.org:4
panel1:right:25:notifications@cinnamon.org:5
panel1:right:26:printers@cinnamon.org:6
panel1:right:27:keyboard@cinnamon.org:8
panel1:right:29:network@cinnamon.org:10
panel1:right:30:sound@cinnamon.org:11
panel1:right:31:power@cinnamon.org:12
panel1:right:32:calendar@cinnamon.org:13
panel1:right:34:cornerbar@cinnamon.org:14
panel1:right:22:slideshow@cinnamon.org:15
panel1:left:0:Cinnamenu@json:16
panel1:right:21:color-picker@fmete:17
panel1:right:33:system-controls@rcalixte:18
panel1:right:20:force-quit@cinnamon.org:19
panel1:right:19:AlwaysOn@krivetochka:20
panel1:right:18:envycontrol@zamszowy:21
panel1:right:8:betterlock:33
panel1:left:2:grouped-window-list@cinnamon.org:41
EOF
}

_twk_apply_cinnamon_layout() {
    local desired current
    desired="$(_twk_cinnamon_layout)"
    current="$(gsettings get org.cinnamon enabled-applets 2>/dev/null)" || {
        printfc "$NORD_RED" "Could not read org.cinnamon enabled-applets"
        return 1
    }

    local new_list
    new_list="$(python3 - "$desired" "$current" <<'PY'
import ast, sys

desired_raw = sys.argv[1].strip().splitlines()
try:
    current = ast.literal_eval(sys.argv[2])
except Exception:
    current = []

# map uuid -> existing instance id (keep user's instance where possible)
existing = {}
for entry in current:
    parts = entry.split(':')
    if len(parts) >= 5:
        uuid = ':'.join(parts[3:-1])
        existing.setdefault(uuid, parts[-1])

out = []
used = set()
for line in desired_raw:
    line = line.strip()
    if not line:
        continue
    parts = line.split(':')
    panel, zone, pos = parts[0], parts[1], parts[2]
    inst = parts[-1]
    uuid = ':'.join(parts[3:-1])
    # keep existing instance id for this uuid so its config file is preserved
    if uuid in existing and existing[uuid] not in used:
        inst = existing[uuid]
    # avoid accidental duplicate ids
    if inst in used:
        # pick a free numeric id
        n = 100
        while str(n) in used:
            n += 1
        inst = str(n)
    used.add(inst)
    out.append(f"{panel}:{zone}:{pos}:{uuid}:{inst}")

# gsettings expects single-quoted strings
def gvariant_str_list(items):
    def esc(s):
        return "'" + s.replace("'", "\\'") + "'"
    return '[' + ', '.join(esc(x) for x in items) + ']'

print(gvariant_str_list(out))
PY
)" || { printfc "$NORD_RED" "Failed to build applet layout"; return 1; }

    if [[ "$current" == "$new_list" ]]; then
        printfc "$NORD_SNOW_1" "Already set: panel applet layout"
        return 0
    fi
    if gsettings set org.cinnamon enabled-applets "$new_list"; then
        printfc "$NORD_GREEN" "Set: panel applet layout (order/positions/extra applets removed)"
    else
        printfc "$NORD_RED" "Failed to set panel applet layout"
        return 1
    fi
}
_twk_disable_connectivity_check() {
    # Same system-wide NetworkManager switch as Cinnamon's Privacy panel.
    local -a property=(org.freedesktop.NetworkManager /org/freedesktop/NetworkManager
                       org.freedesktop.NetworkManager ConnectivityCheckEnabled)
    local current
    current="$(busctl --system get-property "${property[@]}")" || return 1
    [[ "$current" == "b false" ]] && return 0
    sudo busctl --system set-property "${property[@]}" b false &&
        [[ "$(busctl --system get-property "${property[@]}")" == "b false" ]]
}

_twk_copy_spice_config() {
    # Copy a spice config only when the target instance file is missing. This
    # preserves user customizations on rerun.
    local rel="$1" target="${2:-$1}"
    local src="$TWEAKS_DIR/data/cinnamon/spices/$rel"
    local dest="$HOME/.config/cinnamon/spices/$target"
    if [[ ! -f "$src" ]]; then
        printfc "$NORD_RED" "Missing bundled spice config: %s" "$rel"
        return 1
    fi
    if [[ -f "$dest" ]]; then
        # Enforce just the panel display preference, preserving other settings.
        local key
        case "$rel" in
            calendar@cinnamon.org/*) key=use-custom-format ;;
            power@cinnamon.org/*) key=labelinfo ;;
            *) printfc "$NORD_SNOW_1" "Config exists, keeping user settings: %s" "$target"; return 0 ;;
        esac
        python3 - "$src" "$dest" "$key" <<'PY2' || return 1
import json, sys
from pathlib import Path
from gi.repository import GLib

source, dest = map(Path, sys.argv[1:3])
key = sys.argv[3]
default = json.loads(source.read_text())[key]
settings = json.loads(dest.read_text())
if key not in settings or settings[key].get("value") != default["value"]:
    settings.setdefault(key, default)["value"] = default["value"]
    GLib.file_set_contents(str(dest), json.dumps(settings, indent=4, ensure_ascii=False).encode())
PY2
        printfc "$NORD_GREEN" "Verified: %s %s" "$target" "$key"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    if cp "$src" "$dest"; then
        printfc "$NORD_GREEN" "Installed spice config: %s" "$target"
    else
        printfc "$NORD_RED" "Failed to install spice config: %s" "$target"
        return 1
    fi
}

_twk_merge_grouped_window_pins() {
    # Ensure required pins exist in grouped-window-list; keep any other pins and
    # the user's order. Missing required pins are appended. Never removes pins.
    local dest="$1" src="$2"
    local required=(
        "org.x.velocitty.desktop"
        "nemo.desktop"
        "org.x.editor.desktop"
        "org.gnome.Calculator.desktop"
    )

    mkdir -p "$(dirname "$dest")"
    if [[ ! -f "$dest" ]]; then
        if [[ -f "$src" ]] && cp "$src" "$dest"; then
            printfc "$NORD_GREEN" "Installed grouped-window-list config: %s" "$(basename "$dest")"
        else
            printfc "$NORD_RED" "Missing grouped-window-list config: %s" "$dest"
            return 1
        fi
    fi

    python3 - "$dest" "${required[@]}" <<'PY2'
import json, sys
path = sys.argv[1]
required = sys.argv[2:]
data = json.load(open(path))
pins = data.get('pinned-apps', {}).get('value')
if not isinstance(pins, list):
    raise SystemExit(2)
changed = False
for app in required:
    if app not in pins:
        pins.append(app)
        changed = True
if changed:
    data['pinned-apps']['value'] = pins
    json.dump(data, open(path, 'w'), indent=4, ensure_ascii=False)
    open(path, 'a').write('\n')
PY2
    local rc=$?
    if [[ $rc -eq 2 ]]; then
        printfc "$NORD_YELLOW" "Skipped grouped-window-list pins: unexpected config shape (kept user config)"
        return 0
    elif [[ $rc -ne 0 ]]; then
        printfc "$NORD_RED" "Failed to update grouped-window-list pins"
        return 1
    fi

    local missing=0 app
    for app in "${required[@]}"; do
        python3 - "$dest" "$app" <<'PY2'
import json, sys
pins = json.load(open(sys.argv[1])).get('pinned-apps', {}).get('value', [])
raise SystemExit(0 if sys.argv[2] in pins else 1)
PY2
        rc=$?; [[ $rc -ne 0 ]] && missing=1
    done
    if [[ $missing -eq 0 ]]; then
        printfc "$NORD_GREEN" "Pinned apps present: terminal, nemo, xed, calculator (kept existing pins)"
    else
        printfc "$NORD_RED" "Failed to verify grouped-window-list pins"
        return 1
    fi
}

_twk_patch_system_controls_hibernate() {
    # The upstream applet exposes Hibernate even on systems where it is not
    # wanted. Remove only the menu item block, leaving the surrounding controls.
    local applet_dir="$HOME/.local/share/cinnamon/applets/system-controls@rcalixte"
    [[ -d "$applet_dir" ]] || {
        printfc "$NORD_YELLOW" "System Controls applet directory not found; skipped Hibernate patch"
        return 1
    }
    python3 - "$applet_dir" <<'PY2'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
files = list(root.rglob("applet.js"))
if not files:
    raise SystemExit("No system-controls applet.js found")

pattern = re.compile(
    r"(?m)^([ \t]*)item = new PopupMenu\.PopupIconMenuItem\(_\(\"Hibernate\"\), [^\n]*\n"
    r"\1item\.connect\('activate', Lang\.bind\(this, function \(\) \{\n"
    r"\1    launcher\.spawnv\(\[\"systemctl\", \"hibernate\"\]\);\n"
    r"\1\}\)\);\n"
    r"\1this\.menu\.addMenuItem\(item\);\n"
)
patched = 0
for path in files:
    text = path.read_text(encoding="utf-8")
    updated, count = pattern.subn("", text)
    if count:
        path.write_text(updated, encoding="utf-8")
        patched += count
if patched:
    print(f"Removed Hibernate from system-controls ({patched} applet file(s))")
elif all('_("Hibernate")' not in p.read_text(encoding="utf-8") for p in files):
    print("Hibernate already absent from system-controls")
else:
    raise SystemExit("Found Hibernate entry but could not match its source block")
PY2
    local rc=$?
    if [[ $rc -eq 0 ]]; then
        printfc "$NORD_GREEN" "System Controls Hibernate patch applied"
    else
        printfc "$NORD_RED" "Failed to patch Hibernate from system-controls"
        return 1
    fi
}

_twk_random_account_picture() {
    python3 - "$HOME/Pictures/my-wallpapers/win7-account-pictures" <<'PY2'
import os, random, subprocess, sys, tempfile
from pathlib import Path
import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf, GLib

folder = Path(sys.argv[1])
images = [p for p in folder.glob("*") if p.is_file() and
          p.suffix.lower() in {".bmp", ".png", ".jpg", ".jpeg", ".webp"}]
if not images:
    print(f"No account pictures in {folder}, skipping")
    sys.exit(0)

random.shuffle(images)
for image in images:
    try:
        icon = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(image), 256, 256, True)
        break
    except GLib.Error:
        continue
else:
    sys.exit(f"No readable account pictures in {folder}")

# AccountsService copies the PNG before SetIconFile returns.
with tempfile.NamedTemporaryFile(suffix=".png") as tmp:
    icon.savev(tmp.name, "png", [], [])
    subprocess.run(["busctl", "--system", "call", "org.freedesktop.Accounts",
                    f"/org/freedesktop/Accounts/User{os.getuid()}",
                    "org.freedesktop.Accounts.User", "SetIconFile", "s", tmp.name],
                   check=True)
print(f"Set account picture: {image.name}")
PY2
}

_twk_set_cinnamon_sounds() {
    local sounds=/usr/share/sounds/freedesktop/stereo effect failed=0
    _twk_install_pkg sound-theme-freedesktop || return 1

    for effect in login logout switch map close minimize maximize unmaximize tile; do
        _twk_ensure_gsetting org.cinnamon.sounds "$effect-enabled" false || failed=1
        _twk_ensure_gsetting org.cinnamon.sounds "$effect-file" "''" || failed=1
    done

    _twk_ensure_gsetting org.cinnamon.sounds plug-file "'$sounds/device-added.oga'" || failed=1
    _twk_ensure_gsetting org.cinnamon.sounds unplug-file "'$sounds/device-removed.oga'" || failed=1
    _twk_ensure_gsetting org.cinnamon.sounds notification-file "'$sounds/message-new-instant.oga'" || failed=1
    for effect in plug unplug notification; do
        _twk_ensure_gsetting org.cinnamon.sounds "$effect-enabled" true || failed=1
    done

    _twk_ensure_gsetting org.cinnamon.desktop.sound volume-sound-enabled false || failed=1
    _twk_ensure_gsetting org.cinnamon.desktop.sound volume-sound-file "'$sounds/audio-volume-change.oga'" || failed=1
    return "$failed"
}

_twk_apply_cinnamon_setup() {
    printfc "$NORD_BLUE" "\n>Cinnamon Setup\n"

    local failed=0
    # Packages/apps
    _twk_install_pkg xclip || return 1
    _twk_install_pkg xed || failed=1
    _twk_install_pkg unfold || failed=1
    _twk_install_pkg velocitty || failed=1
    _twk_install_pkg gnome-calculator || failed=1
    _twk_install_pkg gnome-sound-recorder || failed=1
    _twk_install_pkg snapshot || failed=1
    _twk_install_pkg xorg-xkill || failed=1
    _twk_install_pkg python-xlib || failed=1
    _twk_install_pkg switcheroo-control || failed=1
    _twk_install_aur_pkg envycontrol || failed=1
    # Cinnamon's "Run with dedicated GPU" right-click item comes from libxapp,
    # which only lists a second GPU when this system service is running.
    if pacman -Qi switcheroo-control &>/dev/null && { ! systemctl is-enabled --quiet switcheroo-control.service || ! systemctl is-active --quiet switcheroo-control.service; }; then
        printfc "$NORD_YELLOW" "Enabling switcheroo-control (Run with dedicated GPU)..."
        if sudo systemctl enable --now switcheroo-control.service; then
            printfc "$NORD_GREEN" "switcheroo-control enabled"
        else
            printfc "$NORD_YELLOW" "Could not enable switcheroo-control"
            failed=1
        fi
    elif pacman -Qi switcheroo-control &>/dev/null; then
        printfc "$NORD_SNOW_1" "Already enabled: switcheroo-control"
    fi

    if pacman -Qi gnome-terminal &>/dev/null; then
        printfc "$NORD_YELLOW" "Removing gnome-terminal (replaced by velocitty)..."
        if sudo pacman -Rns --noconfirm gnome-terminal; then
            printfc "$NORD_GREEN" "Removed: gnome-terminal"
        else
            printfc "$NORD_YELLOW" "Could not remove gnome-terminal (may be required); leaving it installed"
            failed=1
        fi
    else
        printfc "$NORD_SNOW_1" "Not installed: gnome-terminal"
    fi

    # Required Cinnamon applets (from Linux Mint store) when missing.
    # force-quit/separator/systray/xapp-status/keyboard/network/sound/power/
    # calendar/cornerbar/slideshow/notifications/printers/
    # force-quit/grouped-window-list
    # are stock Cinnamon applets.
    local sp
    for sp in Cinnamenu@json color-picker@fmete system-controls@rcalixte AlwaysOn@krivetochka envycontrol@zamszowy betterlock force-quit@cinnamon.org; do
        _twk_install_spice applet "$sp" || failed=1
    done
    _twk_patch_system_controls_hibernate || failed=1

    # Panel position + layout (removes extra applets, preserves existing IDs)
    _twk_ensure_gsetting org.cinnamon panels-enabled "['1:0:top']" || failed=1
    _twk_apply_cinnamon_layout || failed=1

    # Applet settings: copy only when the target config file is missing, so user
    # customizations survive reruns. Use the actual instance IDs in the layout.
    local id src dest rel uuid default_id
    for rel in Cinnamenu@json/16 calendar@cinnamon.org/13 cornerbar@cinnamon.org/14 printers@cinnamon.org/6; do
        uuid="${rel%/*}"
        default_id="${rel#*/}"
        id="$(_twk_resolve_spice_instance "$uuid" "$default_id")"
        if [[ -z "$id" ]]; then
            printfc "$NORD_RED" "Could not resolve instance id for %s" "$uuid"
            failed=1
            continue
        fi
        _twk_copy_spice_config "$rel.json" "$uuid/$id.json" || failed=1
    done

    id="$(_twk_resolve_spice_instance sound@cinnamon.org 11)"
    rel="sound@cinnamon.org/sound@cinnamon.org.json"
    if [[ -n "$id" ]]; then
        _twk_copy_spice_config "$rel" "sound@cinnamon.org/$id.json" || failed=1
    fi
    _twk_copy_spice_config "$rel" || failed=1

    for rel in \
        "power@cinnamon.org/power@cinnamon.org.json" \
        "notifications@cinnamon.org/notifications@cinnamon.org.json" \
        "network@cinnamon.org/network@cinnamon.org.json" \
        "AlwaysOn@krivetochka/AlwaysOn@krivetochka.json" \
        "betterlock/betterlock.json" \
        "color-picker@fmete/color-picker@fmete.json" \
        "envycontrol@zamszowy/envycontrol@zamszowy.json"; do
        _twk_copy_spice_config "$rel" || failed=1
    done

    # Grouped window list: copy config only when missing, then merge required pins
    # without removing/reordering existing pins.
    id="$(_twk_resolve_spice_instance grouped-window-list@cinnamon.org 41)"
    src="$TWEAKS_DIR/data/cinnamon/spices/grouped-window-list@cinnamon.org/41.json"
    dest="$HOME/.config/cinnamon/spices/grouped-window-list@cinnamon.org/${id}.json"
    if [[ -z "$id" ]]; then
        printfc "$NORD_RED" "Could not resolve instance id for grouped-window-list@cinnamon.org"
        failed=1
    else
        _twk_merge_grouped_window_pins "$dest" "$src" || failed=1
    fi

    # Default terminal = velocitty (Cinnamon reads these keys)
    _twk_ensure_gsetting org.cinnamon.desktop.default-applications.terminal exec "'velocitty'" || failed=1
    _twk_ensure_gsetting org.cinnamon.desktop.default-applications.terminal exec-arg "'--'" || failed=1

    # Screensaver and session locking
    _twk_ensure_gsetting org.cinnamon.desktop.session idle-delay "uint32 0" || failed=1
    _twk_ensure_gsetting org.cinnamon.settings-daemon.plugins.power lock-on-suspend true || failed=1
    _twk_ensure_gsetting org.cinnamon.desktop.screensaver lock-enabled false || failed=1

    _twk_set_cinnamon_sounds || failed=1

    # The calendar applet uses Cinnamon's clock when use-custom-format is false.
    _twk_ensure_gsetting org.cinnamon.desktop.interface clock-use-24h true || failed=1
    _twk_ensure_gsetting org.cinnamon.desktop.interface clock-show-seconds true || failed=1
    _twk_ensure_gsetting org.cinnamon.desktop.interface clock-show-date false || failed=1
    if _twk_disable_connectivity_check; then
        printfc "$NORD_GREEN" "NetworkManager connectivity checks disabled"
    else
        printfc "$NORD_RED" "Could not disable NetworkManager connectivity checks"
        failed=1
    fi

    # Nemo defaults (only these keys)
    _twk_ensure_gsetting org.nemo.preferences default-folder-viewer "'compact-view'" || failed=1
    _twk_ensure_gsetting org.cinnamon.desktop.privacy remember-recent-files "false" || failed=1
    _twk_ensure_gsetting org.nemo.preferences show-hidden-files "true" || failed=1

    local action
    local actions_dir="${XDG_DATA_HOME:-$HOME/.local/share}/nemo/actions"
    for action in arch-config-{copy-path,localsend}.nemo_action; do
        [[ -e "$actions_dir/$action" || -L "$actions_dir/$action" ]] && continue
        install -Dm644 "$TWEAKS_DIR/data/cinnamon/$action" "$actions_dir/$action" || return 1
    done

    # Install the GtkSourceView style before selecting it in Xed.
    local xed_style_dir
    for xed_style_dir in "$HOME/.local/share/gtksourceview-3.0/styles" "$HOME/.local/share/gtksourceview-4/styles" "$HOME/.local/share/gtksourceview-4.0/styles"; do
        cmp -s "$TWEAKS_DIR/data/xed/styles/nord.xml" "$xed_style_dir/nord.xml" && continue
        if mkdir -p "$xed_style_dir" && cp "$TWEAKS_DIR/data/xed/styles/nord.xml" "$xed_style_dir/nord.xml"; then
            :
        else
            printfc "$NORD_RED" "Could not install Xed Nord style in: %s" "$xed_style_dir"
            failed=1
        fi
    done

    # Xed Nord theme (only these keys)
    _twk_ensure_gsetting org.x.editor.preferences.editor scheme "'nord'" || failed=1
    _twk_ensure_gsetting org.x.editor.preferences.editor prefer-dark-theme "false" || failed=1

    # Velocitty uses the case-sensitive filename stem as the palette ID.
    if [[ ! -r /usr/share/velocitty/palettes/nord.palette ]]; then
        printfc "$NORD_YELLOW" "Velocitty's built-in Nord palette is missing. Update Velocitty to use it."
        failed=1
    elif _twk_ensure_gsetting org.x.velocitty palette "'nord'"; then
        # Only remove an unmodified copy installed by older versions of twk.
        local old_palette="$HOME/.local/share/velocitty/palettes/Nord.palette"
        local old_hash=0f1031abc1db5b826ea531a5fd53c0249482b50d1391d2dfd050788c7ddd3380
        if [[ -f "$old_palette" && ! -L "$old_palette" ]] &&
            [[ "$(sha256sum < "$old_palette")" == "$old_hash  -" ]]; then
            rm -- "$old_palette" || return 1
            printfc "$NORD_GREEN" "Removed the old Velocitty Nord palette"
        fi
    else
        failed=1
    fi
    _twk_ensure_gsetting org.x.velocitty color-scheme "'dark'" || failed=1

    if ! _twk_random_account_picture; then
        printfc "$NORD_RED" "Failed to set the Cinnamon account picture"
        failed=1
    fi

    # Wallpaper slideshow. Register the folder, set an initial real image so the
    # desktop background is initialized, then enable rotation.
    local wallpaper_dir="$HOME/Pictures/my-wallpapers"
    if mkdir -p "$wallpaper_dir"; then
        _twk_register_wallpaper_folder "$wallpaper_dir" || failed=1
        _twk_ensure_gsetting org.cinnamon.desktop.background.slideshow delay "10" || failed=1
        local first_wallpaper wallpaper_uri
        first_wallpaper="$(find "$wallpaper_dir" -maxdepth 1 -type f \( \
            -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \
            -o -iname '*.bmp' -o -iname '*.gif' -o -iname '*.tif' -o -iname '*.tiff' \
        \) -print -quit)"
        if [[ -n "$first_wallpaper" ]]; then
            wallpaper_uri="$(python3 - "$first_wallpaper" <<'PY2'
import pathlib, sys
print(pathlib.Path(sys.argv[1]).resolve().as_uri())
PY2
)"
            local native_rc=0
            _twk_set_native_cinnamon_slideshow "$wallpaper_dir" || native_rc=$?
            if [[ $native_rc -eq 2 ]]; then
                # Older Cinnamon versions use GSettings directly. Set the initial
                # image before enabling the legacy slideshow service.
                local old_source
                old_source="$(gsettings get org.cinnamon.desktop.background.slideshow image-source)"
                _twk_ensure_gsetting org.cinnamon.desktop.background.slideshow image-source "'directory://${wallpaper_dir}'" || failed=1
                # Keep the current slide when the correct slideshow is running.
                if [[ "$old_source" != "'directory://${wallpaper_dir}'" ||
                      "$(gsettings get org.cinnamon.desktop.background.slideshow slideshow-enabled)" != true ||
                      "$(gsettings get org.cinnamon.desktop.background picture-uri)" == "''" ]]; then
                    _twk_ensure_gsetting org.cinnamon.desktop.background picture-uri "'${wallpaper_uri}'" || failed=1
                fi
                _twk_ensure_gsetting org.cinnamon.desktop.background.slideshow slideshow-enabled "true" || failed=1
            elif [[ $native_rc -ne 0 ]]; then
                printfc "$NORD_RED" "Cinnamon's background API could not apply the slideshow"
                failed=1
            fi
        else
            printfc "$NORD_YELLOW" "No image files found in wallpaper folder; slideshow stays disabled: %s" "$wallpaper_dir"
        fi
    else
        printfc "$NORD_RED" "Could not create wallpaper folder, skipping slideshow: %s" "$wallpaper_dir"
        failed=1
    fi

    printfc "$NORD_YELLOW" "Note: log out/in or restart Cinnamon (Alt+F2, r) to fully apply panel/applet changes."
    return "$failed"
}

_twk_preview_cinnamon_setup() {
    printfc "$NORD_BLUE" "\nPreview: Cinnamon Setup\n"
    printfc "$NORD_SNOW_1" "  - Set panel to top (org.cinnamon panels-enabled)"
    printfc "$NORD_SNOW_1" "  - Set enabled applets to the captured layout/order (removes extra applets; keeps existing instance IDs where present)"
    printfc "$NORD_SNOW_1" "  - Install missing applets: Cinnamenu, color-picker, system-controls, Force Quit, AlwaysOn, envycontrol, betterlock"
    printfc "$NORD_SNOW_1" "  - Never start the screensaver on idle. Lock on sleep, leave screensaver locking off"
    printfc "$NORD_SNOW_1" "  - Use sound-theme-freedesktop for device connections, disconnections and notifications"
    printfc "$NORD_SNOW_1" "  - Disable volume feedback and clear session, workspace and window sounds"
    printfc "$NORD_SNOW_1" "  - Show battery percentage and a 24-hour clock with seconds (HH:MM:SS), without the date"
    printfc "$NORD_SNOW_1" "  - Ensure grouped-window-list pins include terminal/nemo/xed/calculator (append only; keep other pins)"
    printfc "$NORD_SNOW_1" "  - Install xed, unfold, velocitty, gnome-calculator, gnome-sound-recorder, snapshot, python-xlib, switcheroo-control, and AUR envycontrol if missing"
    printfc "$NORD_SNOW_1" "  - Set default terminal to velocitty; remove gnome-terminal if installed"
    printfc "$NORD_SNOW_1" "  - Disable recent-file tracking and system-wide NetworkManager connectivity checks"
    printfc "$NORD_SNOW_1" "  - Nemo: compact view, show hidden files and add Copy Absolute Path for files and folders"
    printfc "$NORD_SNOW_1" "  - Nemo: show Send with LocalSend when LocalSend is installed"
    printfc "$NORD_SNOW_1" "  - Xed: Nord color scheme (only these keys)"
    printfc "$NORD_SNOW_1" "  - Velocitty: select built-in Nord and remove the old unmodified twk palette"
    printfc "$NORD_SNOW_1" "  - Enable switcheroo-control so app right-click menus offer Run with dedicated GPU"
    printfc "$NORD_SNOW_1" "  - Randomize the account picture from ~/Pictures/my-wallpapers/win7-account-pictures on each run if available"
    printfc "$NORD_SNOW_1" "  - Register ~/Pictures/my-wallpapers, select an image, then enable its 10 min slideshow"
    printfc "$NORD_SNOW_1" "  - Remove Hibernate from the system-controls applet"
}

_twk_grub_manage() {
    sudo python3 "$TWEAKS_DIR/helpers/grub-tweak.py" "$1" "$TWK_GRUB_CFG" "$TWK_GRUB_THEME_SRC"
}

_twk_apply_grub() {
    _twk_install_pkg os-prober || return 1
    _twk_grub_manage apply
}

_twk_revert_grub() {
    _twk_grub_manage revert
}

_twk_preview_grub() {
    printfc "$NORD_BLUE" "\nPreview: GRUB Tweak\n"
    if [[ "$TWK_MODE" == revert ]]; then
        printfc "$NORD_SNOW_1" "  - Remove the managed TTY entry, settings and theme. Keep original settings and legacy themes."
    else
        printfc "$NORD_SNOW_1" "  - Install Nord beside existing themes, show the menu indefinitely and enable os-prober"
        printfc "$NORD_SNOW_1" "  - Copy the first local Linux boot entry for TTY mode (multi-user.target)"
    fi
    printfc "$NORD_SNOW_1" "  - Update %s when changed (override with TWK_GRUB_CFG)" "$TWK_GRUB_CFG"
}

_twk_apply_lightdm() {
    local config=/etc/lightdm/slick-greeter.conf tmp rc background
    printfc "$NORD_BLUE" "\n>LightDM Setup\n"
    _twk_install_pkg numlockx || return 1
    background="$HOME/Pictures/my-wallpapers/lock_screen/3uNZbhP7k8Oz.png"
    if [[ ! -f "$background" ]]; then
        printfc "$NORD_YELLOW" "Current greeter background is missing: %s" "$background"
        return 1
    fi
    tmp=$(mktemp) || return 1
    if [[ -e "$config" || -L "$config" ]]; then
        cp "$config" "$tmp" || { rm -f "$tmp"; return 1; }
    fi
    python3 - "$tmp" "$background" <<'PY'
import sys
p, bg = sys.argv[1:]
values = {
    'background': bg,
    'background-color': '#323542',
    'content-align': 'center',
    'theme-name': 'Nordic-bluish-accent-standard-buttons',
    'icon-theme-name': 'Papirus-Dark',
    'cursor-theme-name': 'Simp1e-Nord-Light',
    'activate-numlock': 'true',
}
lines = open(p, encoding='utf-8').read().splitlines()
out, section, seen = [], None, set()
found_greeter = False
for line in lines:
    s = line.strip()
    if s.startswith('[') and s.endswith(']'):
        if section == 'Greeter':
            out.extend(f'{k}={v}' for k, v in values.items() if k not in seen)
        section, seen = s[1:-1], set()
        found_greeter |= section == 'Greeter'
        out.append(line)
    elif section == 'Greeter' and '=' in line and not s.startswith('#'):
        key = line.split('=', 1)[0].strip()
        if key in values:
            out.append(f'{key}={values[key]}')
            seen.add(key)
        else:
            out.append(line)
    else:
        out.append(line)
if section == 'Greeter':
    out.extend(f'{k}={v}' for k, v in values.items() if k not in seen)
elif not found_greeter:
    out.extend(['[Greeter]', *(f'{k}={v}' for k, v in values.items())])
open(p, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
PY
    rc=$?
    if [[ $rc -eq 0 ]] && cmp -s "$tmp" "$config"; then
        printfc "$NORD_SNOW_1" "Already set: Slick Greeter settings"
    elif [[ $rc -eq 0 ]] && sudo install -o root -g root -m 0644 "$tmp" "$config"; then
        printfc "$NORD_GREEN" "Updated managed Slick Greeter settings"
    else
        printfc "$NORD_RED" "Failed to update Slick Greeter settings"
        rm -f "$tmp"
        return 1
    fi
    rm -f "$tmp"
}

_twk_opensnitch() {
    local app pattern action name rule config base=/etc/opensnitchd/arch-config
    local dir="$base/rules" unit=arch-config-opensnitch.service
    local file="/etc/systemd/system/$unit"
    _twk_rule_target "$1"
    if [[ $2 == revert ]]; then
        sudo test -d "$dir" || return 0
        sudo rm -f -- "$dir/00-arch-config-$app-"{allow,deny}.json || return 1
        local remaining
        remaining=$(sudo find "$dir" -name '00-arch-config-*-deny.json' -print -quit) || return 1
        if [[ -z "$remaining" ]]; then
            if sudo test -f "$file"; then
                sudo systemctl disable --now "$unit" || return 1
                sudo rm -f "$file" && sudo systemctl daemon-reload || return 1
            fi
            sudo rm -f "$base/config.json" "$base/system-fw.json" || return 1
        fi
        return 0
    fi
    _twk_install_pkg opensnitch || return 1
    if systemctl is-active --quiet opensnitchd.service || systemctl is-enabled --quiet opensnitchd.service; then
        printfc "$NORD_RED" "Existing OpenSnitch service detected. Leaving it unchanged."
        return 1
    fi
    # Use a separate headless instance. Never import GUI rules or manage UFW.
    sudo mkdir -p "$dir" || return 1
    config=$(sudo jq --arg base "$base" '
        .Firewall = "nftables" | .DefaultAction = "allow" | .InterceptUnknown = false |
        .Rules.Path = ($base + "/rules/") | .FwOptions.ConfigPath = ($base + "/system-fw.json") |
        .FwOptions.QueueBypass = true | .Internal.FlushConnsOnStart = false |
        .Server.Address = "unix:///run/arch-config-opensnitch/ui.sock"
    ' /etc/opensnitchd/default-config.json) || return 1
    sudo tee "$base/system-fw.json" >/dev/null <<< '{"Enabled":false,"Version":1,"SystemRules":[]}' || return 1
    sudo tee "$base/config.json" >/dev/null <<< "$config" || return 1
    # Priority rules run in name order. Allow localhost before denying other destinations.
    for action in allow deny; do
        name="00-arch-config-$app-$action"
        rule=$(_twk_rule "$name" "$action" "$pattern") || return 1
        # OpenSnitch 1.7 watches write events, not renames.
        sudo tee "$dir/$name.json" >/dev/null <<< "$rule" || return 1
    done
    sudo tee "$file" >/dev/null <<EOF || return 1
[Unit]
Description=OpenSnitch outbound restrictions for selected arch-config apps
After=ufw.service
Conflicts=opensnitchd.service
[Service]
RuntimeDirectory=arch-config-opensnitch
RuntimeDirectoryMode=0700
ExecStart=/usr/bin/opensnitchd -config-file $base/config.json
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF
    sudo systemctl daemon-reload && sudo systemctl enable --now "$unit"
}

_twk_registry() {
    cat <<'EOF'
01|Cinnamon Setup|Restore Cinnamon panel/layout, applets, default apps and Nemo/Xed defaults
02|LightDM Setup|Set Slick Greeter layout, Nord themes, background, and Num Lock
03|GRUB Tweak|Install Nord GRUB theme, disable timeout, enable OS prober, add TTY boot entry
04|FDM loopback|OpenSnitch outbound rules for Free Download Manager
05|OVD loopback|OpenSnitch outbound rules for Open Video Downloader and bundled helpers
06|Firefox loopback|OpenSnitch outbound rules for Firefox
07|Mullvad Browser loopback|OpenSnitch outbound rules for Mullvad Browser
08|Chrome policies|Disable preloading, online spell checking, Talk to Type and Tab Compare, limit AI and reporting, install Nord and pin uBlock Origin Lite with Complete filtering
09|Brave policies|Restrict Leo, local AI, reporting, Rewards and bundled services, install Nord
10|Firefox policies|Install Nord and uBlock Origin, reset trusted sites on every startup and limit telemetry
11|VS Code policies|Manual app updates, telemetry and feedback off, extension updates unchanged
EOF
}

_twk_has_revert() {
    case "$1" in
        03|04|05|06|07|08|09|10|11) return 0 ;;
        *) return 1 ;;
    esac
}

_twk_run() {
    local id="$1" mode="$2"
    case "$id" in
        01)
            if [[ "$mode" == "revert" ]]; then
                printfc "$NORD_YELLOW" "No revert defined for: Cinnamon Setup"
                return 0
            fi
            _twk_apply_cinnamon_setup
            ;;
        03)
            if [[ "$mode" == "revert" ]]; then _twk_revert_grub; else _twk_apply_grub; fi
            ;;
        02)
            if [[ "$mode" == "revert" ]]; then printfc "$NORD_YELLOW" "No revert defined for: LightDM Setup"; else _twk_apply_lightdm; fi
            ;;
        04|05|06|07) _twk_opensnitch "$id" "$mode" ;;
        08|09|10|11) sudo python3 "$TWEAKS_DIR/helpers/tweak-files.py" "$id" "$mode" ;;
        *) printfc "$NORD_RED" "Unknown tweak: %s" "$id"; return 1 ;;
    esac
}

_twk_preview() {
    local id="$1"
    local desc
    desc="$(_twk_registry | awk -F'|' -v id="$id" '$1 == id {print $3}')"
    case "$id" in
        08|09|10|11)
            if [[ $TWK_MODE == revert ]]; then
                printfc "$NORD_SNOW_1" "  - Delete the entire policy file, including local edits. Installed extensions may remain."
            else
                printfc "$NORD_SNOW_1" "  - Overwrite the system policy file: %s" "$desc"
            fi
            [[ $id != 10 ]] || printfc "$NORD_YELLOW" "  - Previously cleared trusted-site exceptions cannot be recovered."
            printfc "$NORD_SNOW_1" "  - Restart the application."
            ;;
        04|05|06|07)
            if [[ $TWK_MODE == revert ]]; then
                printfc "$NORD_SNOW_1" "  - Remove this app's rules. Last removal stops the managed service."
            else
                printfc "$NORD_SNOW_1" "  - Install headless OpenSnitch and restrict this app to outbound loopback."
            fi
            printfc "$NORD_SNOW_1" "  - UFW stays unchanged. Restart the app after changes."
            ;;
        01) _twk_preview_cinnamon_setup ;;
        03) _twk_preview_grub ;;
        02)
            printfc "$NORD_BLUE" "\nPreview: LightDM Setup\n"
            printfc "$NORD_SNOW_1" "  - Install numlockx and enable Num Lock in Slick Greeter"
            printfc "$NORD_SNOW_1" "  - Set centered layout, current background/color, Nordic GTK, Papirus-Dark icons, and Simp1e-Nord-Light cursor"
            ;;
    esac
}

# ── Picker / dispatch ────────────────────────────────────────────────────────

mapfile -t _TWK_LINES < <(_twk_registry)

TWK_MODE="apply"
if [[ "${1:-}" == "--yes" || "${1:-}" == "-y" ]]; then
    TWK_YES=1
    shift
fi
if [[ "${1:-}" == "-r" || "${1:-}" == "--revert" || "${1:-}" == "--reset" ]]; then
    TWK_MODE="revert"
    shift
fi
if [[ "${1:-}" == "--yes" || "${1:-}" == "-y" ]]; then
    TWK_YES=1
    shift
fi

if [[ "$TWK_MODE" == "revert" ]]; then
    revert_lines=()
    for line in "${_TWK_LINES[@]}"; do
        IFS='|' read -r id _ <<< "$line"
        _twk_has_revert "$id" && revert_lines+=("$line")
    done
    _TWK_LINES=("${revert_lines[@]}")
fi

if [[ ${#_TWK_LINES[@]} -eq 0 ]]; then
    if [[ "$TWK_MODE" == "revert" ]]; then
        printfc "$NORD_YELLOW" "No tweaks have a reset defined."
    else
        printfc "$NORD_YELLOW" "No tweaks defined."
    fi
    exit 0
fi

_twk_row() {
    local id name desc status reason
    IFS='|' read -r id name desc <<< "$1"
    IFS='|' read -r status reason <<< "$(_twk_status "$id")"
    if [[ -n $reason ]]; then
        desc="$reason — $desc"
    fi
    printf '%s  %-12s %-28s %s\n' "$id" "$status" "$name" "$desc"
}

if [[ "${1:-}" == "--list" ]]; then
    for line in "${_TWK_LINES[@]}"; do
        _twk_row "$line"
    done
    exit 0
fi

chosen_ids=()
if [[ $# -gt 0 ]]; then
    for arg in "$@"; do
        if [[ $arg =~ ^[0-9]{2}$ ]] && printf '%s\n' "${_TWK_LINES[@]}" | grep -q "^${arg}|"; then
            chosen_ids+=("$arg")
        else
            printfc "$NORD_RED" "Unknown tweak id: %s" "$arg"
            exit 1
        fi
    done
else
    items=()
    for line in "${_TWK_LINES[@]}"; do
        items+=("$(_twk_row "$line")")
    done

    fzf_header="Tweaks (Tab: multi-select, Enter: apply)"
    fzf_prompt="twk> "
    if [[ "$TWK_MODE" == "revert" ]]; then
        fzf_header="Tweaks (Tab: multi-select, Enter: REVERT)"
        fzf_prompt="twk-revert> "
    fi
    selected=$(printf '%s\n' "${items[@]}" | fzf --exact --multi --reverse \
        --header "$fzf_header" \
        --prompt "$fzf_prompt")

    [[ -z "$selected" ]] && exit 0

    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        chosen_ids+=("${line%%[[:space:]]*}")
    done <<< "$selected"
fi

if [[ "$TWK_MODE" == "revert" ]]; then
    printfc "$NORD_BLUE" "\nSelected tweaks (REVERT):"
else
    printfc "$NORD_BLUE" "\nSelected tweaks:"
fi
for id in "${chosen_ids[@]}"; do
    line=$(printf '%s\n' "${_TWK_LINES[@]}" | grep "^${id}|" | head -n1)
    IFS='|' read -r _ name _ <<< "$line"
    printfc "$NORD_SNOW_1" "  %s  %s" "$id" "$name"
    _twk_preview "$id"
done

confirm_prompt=$'\nApply selected tweaks?'
[[ "$TWK_MODE" == "revert" ]] && confirm_prompt=$'\nRevert selected tweaks?'
if [[ "${TWK_YES:-}" != "1" ]]; then
    if ! _twk_confirm "$confirm_prompt"; then
        printfc "$NORD_YELLOW" "Cancelled."
        exit 0
    fi
fi

failed=0
for id in "${chosen_ids[@]}"; do
    line=$(printf '%s\n' "${_TWK_LINES[@]}" | grep "^${id}|" | head -n1)
    IFS='|' read -r _ name _ <<< "$line"
    printfc "$NORD_BLUE" "\n[%s] %s (%s)" "$id" "$name" "$TWK_MODE"
    if _twk_run "$id" "$TWK_MODE"; then
        printfc "$NORD_GREEN" "%s completed" "$name"
    else
        printfc "$NORD_RED" "%s failed" "$name"
        failed=1
    fi
done
exit "$failed"
