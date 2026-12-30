# ==============================================================================
# T3 CODE THEME (NORD)
# ==============================================================================
# Publishes the bundled Nord theme with `t3 theme set`. T3 stores the active
# theme in ~/.t3/userdata/settings.json. Reset restores only the theme keys
# while the managed theme is still selected.

_T3_THEME_ID="ovx-theme-8791bd992bea"

_t3_theme_set_paths() {
    local repo="$1" home="${2:-$HOME}"
    T3_THEME_SOURCE="$repo/data/t3code/themes/$_T3_THEME_ID.json"
    T3_THEME_SETTINGS="$home/.t3/userdata/settings.json"
    T3_THEME_DEST="$home/.t3/userdata/themes/$_T3_THEME_ID.json"
}

# Echoes the active theme id, empty when none is set; fails if unreadable.
_t3_theme_current() {
    local out
    out="$("$1" theme show 2>&1)" || return 1
    grep -q '^Environment theme:' <<< "$out" || return 1
    sed -n 's/^Environment theme: "\([^"]*\)".*/\1/p' <<< "$out"
}

_set_t3_theme() {
    local name="T3 Code Nord theme" cmd current
    cmd="$(command -v t3 2>/dev/null || true)"
    [[ -n "$cmd" ]] || { echo "$name||skipped"; return 0; }
    [[ -f "$T3_THEME_SOURCE" ]] || { echo "$name||error: theme file not found: $T3_THEME_SOURCE"; return 1; }

    current="$(_t3_theme_current "$cmd")" || { echo "$name||error: could not read current theme"; return 1; }
    if [[ "$current" == "$_T3_THEME_ID" && -f "$T3_THEME_DEST" ]] && cmp -s "$T3_THEME_DEST" "$T3_THEME_SOURCE"; then
        echo "$name|$T3_THEME_DEST|unchanged"
        return 0
    fi

    _backup_merge_file "$T3_THEME_SETTINGS" && _backup_merge_file "$T3_THEME_DEST" || {
        echo "$name||error: failed to back up theme"
        return 1
    }
    if ! "$cmd" theme set --id "$_T3_THEME_ID" "$T3_THEME_SOURCE" >/dev/null 2>&1; then
        echo "$name||error: t3 theme set failed"
        return 1
    fi
    echo "$name|$T3_THEME_DEST|changed"
}

_restore_t3_theme() {
    local name="T3 Code Nord theme"
    [[ -e "$T3_THEME_DEST" || -e "$T3_THEME_DEST.ai-bak" || -e "$T3_THEME_SETTINGS.ai-bak" ]] || {
        echo "$name|$T3_THEME_DEST|none"
        return 0
    }

    if [[ -f "$T3_THEME_DEST" ]] && ! cmp -s "$T3_THEME_DEST" "$T3_THEME_SOURCE"; then
        echo "$name|$T3_THEME_DEST|edited"
        return 0
    fi
    # Theme selection shares the settings file with unrelated preferences.
    if [[ -f "$T3_THEME_SETTINGS" ]]; then
        local result
        result=$(python3 -B - "$DOTDIR/helpers" "$T3_THEME_SETTINGS" "$_T3_THEME_ID" <<'PY'
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from safe_files import read_file, write_file

path = Path(sys.argv[2])
current = json.loads(read_file(path))
original = json.loads(read_file(Path(str(path) + ".ai-bak")) or b"{}")
if current.get("defaultTheme") != sys.argv[3]:
    print("edited")
else:
    for key in ("defaultTheme", "defaultThemeSetAt"):
        if key in original:
            current[key] = original[key]
        else:
            current.pop(key, None)
    write_file(path, (json.dumps(current, indent=2) + "\n").encode())
    print("restored")
PY
        ) || { echo "$name||error: could not restore theme"; return 1; }
        if [[ $result == edited ]]; then
            echo "$name|$T3_THEME_SETTINGS|edited"
            return 0
        fi
    fi
    if [[ -f "$T3_THEME_DEST.ai-bak" ]]; then
        mv -fT "$T3_THEME_DEST.ai-bak" "$T3_THEME_DEST" || return 1
    else
        rm -f "$T3_THEME_DEST" || return 1
    fi
    rm -f "$T3_THEME_SETTINGS.ai-bak" || return 1
    echo "$name|$T3_THEME_DEST|restored"
}
