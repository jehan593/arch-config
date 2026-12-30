# ==============================================================================
# CONFIG MERGE (JSON / TOML)
# ==============================================================================
# Merges only the keys listed in _config_merge_targets into existing config
# files, so the rest of each file is kept. The original is saved to
# <file>.ai-bak once and put back by _restore_config_merges. A file that did
# not exist before setup is left in place on restore.
# Helpers print data only; the caller formats the output.
# Format per line: name|path|format|settings
#   json: settings is a JSON object, deep-merged into the file
#   toml: settings is the path to a TOML file containing managed settings

_config_merge_targets() {
    cat <<EOF
OpenCode|$HOME/.config/opencode/opencode.jsonc|json|{"update":"disable","share":"disabled"}
OpenCode CLI|$HOME/.config/opencode/cli.json|json|{"theme":{"name":"nord","mode":"system"}}
Antigravity CLI|$HOME/.gemini/antigravity-cli/settings.json|json|{"showTips":false,"showFeedbackSurvey":false}
Codex|$HOME/.codex/config.toml|toml|$DOTDIR/data/codex.toml
T3 Code|$HOME/.t3/userdata/client-settings.json|json|{"browserDefaultAppearance":"system","appearanceContrast":100,"fontSizeInterface":15,"fontSizePrompt":14,"fontSizeCode":12,"fontSizeTerminal":12,"fontFamilySans":"MartianMono Nerd Font","fontFamilyCode":"MartianMono Nerd Font Mono","fontFamilyComposer":"","fontFamilyTerminal":"","fontSmoothing":true}
VS Code|${XDG_CONFIG_HOME:-$HOME/.config}/Code/User/settings.json|json|{"workbench.enableExperiments":false,"update.showReleaseNotes":false,"extensions.ignoreRecommendations":true}
Zed|$HOME/.config/zed/settings.json|json|{"auto_install_extensions":{"nord":true},"ui_font_family":"MartianMono Nerd Font","buffer_font_family":"MartianMono Nerd Font","markdown_preview":{"font_family":"MartianMono Nerd Font Mono"},"terminal":{"font_family":"MartianMono Nerd Font Mono"},"ui_font_size":14.0,"buffer_font_size":12.0,"theme":{"mode":"dark","light":"Nord Light","dark":"Nord Dark"},"telemetry":{"diagnostics":false,"metrics":false}}
EOF
}

_backup_merge_file() {
    local path="$1"
    [[ ! -L $path && ! -L $path.ai-bak ]] || return 1
    if [[ -f "$path" && ! -e "$path.ai-bak" ]]; then
        cp -p "$path" "$path.ai-bak"
    fi
}

_config_merges() {
    local name path format settings status
    while IFS='|' read -r name path format settings; do
        status=$(python3 -B "$DOTDIR/helpers/config-merge.py" "$1" "$name" "$path" "$format" "$settings") || status=error
        printf '%s|%s|%s\n' "$name" "$path" "$status"
    done < <(_config_merge_targets)
}

_set_config_merges() { _config_merges apply; }
_restore_config_merges() { _config_merges reset; }
