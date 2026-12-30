#!/bin/bash

# WireGuard Manager (wgm)

source "$ARCH_CONFIG_PATH/helpers/colors-nord.sh"
source "$ARCH_CONFIG_PATH/helpers/printer.sh"
source "$ARCH_CONFIG_PATH/helpers/dep-checker.sh"
source "$ARCH_CONFIG_PATH/helpers/tunnel-backup.sh"
source "$ARCH_CONFIG_PATH/helpers/wgm-helper.sh"

missing_deps=$(_test_dependencies wg wg-quick fzf) || {
    for dep in $missing_deps; do
        printfc "$NORD_RED" "Missing dependency: %s" "$dep"
    done
    exit 1
}

if [ "$EUID" -ne 0 ]; then
    sudo -n true 2>/dev/null || printfc "$NORD_YELLOW" "Elevating permissions..."
    exec sudo -E bash "$(realpath "$0")" "$@"
fi

REAL_USER="${SUDO_USER:-$USER}"
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)

_wgm_set_paths "$REAL_HOME"

_ensure_dirs() {
    mkdir -p "$WGM_ROOT" "$CONFIGS_DIR"
}

_get_all_configs() {
    echo "warp|$WARP_CONF|1"
    [[ -d "$CONFIGS_DIR" ]] || return 0
    local f base
    while IFS= read -r f; do
        base=$(basename "$f" .conf)
        _wgm_valid_name "$base" && [[ $base != warp ]] || continue
        echo "${base}|${f}|0"
    done < <(find "$CONFIGS_DIR" -maxdepth 1 -name '*.conf' 2>/dev/null | sort)
}

_pick_config() {
    local prompt="${1:-Select profile}"
    local list
    list=$(_get_all_configs)
    if [[ -z "$list" ]]; then
        printfc "$NORD_YELLOW" "No profiles found"
        return 1
    fi

    local selected
    selected=$(awk -F'|' '{print $1}' <<< "$list" | fzf --prompt="$prompt > " --reverse --height=40%)
    [[ -z "$selected" ]] && return 1

    awk -F'|' -v n="$selected" '$1==n { print; exit }' <<< "$list"
}

_wgm_prepare_dns() {
    local rc=0
    _wgm_dns_to_resolved "$1" || rc=$?
    if (( rc == 0 )); then
        printfc "$NORD_GREEN" "Configured tunnel DNS with systemd-resolved"
        _wgm_resolved_is_stub_resolver ||
            printfc "$NORD_YELLOW" "Check /etc/resolv.conf. DNS may bypass the tunnel."
    elif (( rc != 2 )); then
        printfc "$NORD_YELLOW" "Kept the original DNS directives. wg-quick may require resolvconf."
    fi
}

_warp_generate() {
    if ! command -v wgcf &>/dev/null; then
        printfc "$NORD_RED" "wgcf not found (yay -S wgcf)"
        return 1
    fi

    mkdir -p "$WARP_DIR"
    pushd "$WARP_DIR" &>/dev/null || { printfc "$NORD_RED" "Failed to open $WARP_DIR"; return 1; }

    if [[ -f "$WARP_DIR/wgcf-account.toml" ]]; then
        printfc "$NORD_YELLOW" "Updating account..."
        if ! wgcf update; then
            printfc "$NORD_RED" "Update failed"
            popd &>/dev/null; return 1
        fi
    else
        printfc "$NORD_YELLOW" "Registering account..."
        if ! wgcf register --accept-tos; then
            printfc "$NORD_RED" "Registration failed"
            popd &>/dev/null; return 1
        fi
    fi

    printfc "$NORD_YELLOW" "Generating config..."
    if ! wgcf generate --profile "$WARP_DIR/wgcf-profile.conf" || [[ ! -f "$WARP_DIR/wgcf-profile.conf" ]]; then
        printfc "$NORD_RED" "Generation failed"
        popd &>/dev/null; return 1
    fi

    if ! _wgm_copy_new "$WARP_DIR/wgcf-profile.conf" "$WARP_CONF"; then
        popd &>/dev/null
        return 1
    fi
    rm -f "$WARP_DIR/wgcf-profile.conf"

    _wgm_prepare_dns "$WARP_CONF"

    local endpoint_ip
    endpoint_ip=$(getent ahostsv4 engage.cloudflareclient.com | awk '{print $1}' | head -n1)
    if [[ -n "$endpoint_ip" ]]; then
        sed -i "s/engage.cloudflareclient.com/$endpoint_ip/" "$WARP_CONF"
        printfc "$NORD_GREEN" "Endpoint resolved: %s" "$endpoint_ip"
    else
        printfc "$NORD_YELLOW" "Could not resolve endpoint"
    fi

    printfc "$NORD_GREEN" "Config saved"
    popd &>/dev/null
    return 0
}

wgm_on() {
    _ensure_dirs

    local active
    active=$(wg show interfaces) || return 1
    if [[ -n "$active" ]]; then
        printfc "$NORD_RED" "%s is already connected" "$active"
        return 1
    fi

    local picked
    picked=$(_pick_config "Connect to")
    if [[ -z "$picked" ]]; then
        printfc "$NORD_YELLOW" "Cancelled"
        return
    fi
    local name path builtin
    IFS='|' read -r name path builtin <<< "$picked"

    local expected="$CONFIGS_DIR/$name.conf"
    [[ $name != warp ]] || expected=$WARP_CONF
    if ! _wgm_valid_name "$name" || [[ $path != "$expected" || -L $path ]]; then
        printfc "$NORD_RED" "Invalid profile: %s" "$name"
        return 1
    fi
    if [[ ! -f "$path" ]]; then
        if [[ "$builtin" == "1" && "$name" == "warp" ]]; then
            printfc "$NORD_YELLOW" "Warp config not found. Generating..."
            _warp_generate || return 1
        else
            printfc "$NORD_RED" "Config not found: %s" "$path"
            return 1
        fi
    fi

    printfc "$NORD_BLUE" "\n>Connecting to %s" "$name"

    local dest="$WG_DIR/$name.conf" unit="wg-quick@$name.service" created=false
    if systemctl is-active --quiet "$unit"; then
        printfc "$NORD_RED" "Unit already active: %s" "$unit"
        return 1
    fi
    mkdir -p "$WG_DIR" || return 1
    if [[ -e $dest || -L $dest ]]; then
        if ! _wgm_matches "$path" "$dest"; then
            printfc "$NORD_RED" "Refusing to replace conflicting config: %s" "$dest"
            return 1
        fi
    elif ! _wgm_copy_new "$path" "$dest"; then
        printfc "$NORD_RED" "Failed to install %s" "$dest"
        return 1
    else
        created=true
    fi

    if systemctl enable --now "$unit" && _wgm_wait_active "$name"; then
        printfc "$NORD_GREEN" "Connected: %s" "$name"
        return 0
    fi
    printfc "$NORD_RED" "Could not confirm activation of %s" "$name"

    local reason
    reason=$(journalctl -u "wg-quick@$name" --no-pager -o cat -n 30 2>/dev/null | grep -v '^\[#\]' | grep -v '^$' | tail -n 1)
    [[ -n "$reason" ]] && printfc "$NORD_SNOW_1" "%s" "$reason"

    # Left enabled, a failed unit retries at every boot.
    if _wgm_matches "$path" "$dest" && systemctl disable --now "$unit"; then
        if $created && _wgm_matches "$path" "$dest"; then
            rm -- "$dest"
        fi
    else
        printfc "$NORD_RED" "Check %s before retrying" "$unit"
    fi
    systemctl reset-failed "wg-quick@$name" &>/dev/null
    return 1
}

wgm_off() {
    local active
    active=$(wg show interfaces) || return 1

    if [[ -z "$active" ]]; then
        printfc "$NORD_YELLOW" "No active connection"
        return
    fi

    local profile dest
    if ! _wgm_valid_name "$active"; then
        printfc "$NORD_RED" "Expected one active WireGuard interface. Leaving all interfaces untouched."
        return 1
    fi
    profile="$CONFIGS_DIR/$active.conf"
    [[ $active != warp ]] || profile="$WARP_CONF"
    dest="$WG_DIR/$active.conf"
    if ! _wgm_matches "$profile" "$dest" || ! systemctl is-active --quiet "wg-quick@$active.service"; then
        printfc "$NORD_RED" "No matching managed tunnel for %s. Leaving it untouched." "$active"
        return 1
    fi
    printfc "$NORD_BLUE" "\n>Disconnecting from %s" "$active"
    if ! systemctl disable --now "wg-quick@$active.service" ||
        ! _wgm_matches "$profile" "$dest" || ! rm -- "$dest"; then
        printfc "$NORD_RED" "Disconnect or cleanup failed for %s" "$active"
        return 1
    fi
    printfc "$NORD_GREEN" "Disconnected"
}

wgm_add() {
    local name="$1" conf_path="$2"
    if [[ -z "$name" || -z "$conf_path" ]]; then
        printfc "$NORD_YELLOW" "Usage: wgm add <name> <path-to-conf>"
        return 1
    fi
    if ! _wgm_valid_name "$name"; then
        printfc "$NORD_RED" "Invalid WireGuard interface name: %s" "$name"
        return 1
    fi
    if [[ "$name" == "warp" ]]; then
        printfc "$NORD_RED" "warp cannot be overwritten"
        return 1
    fi

    _ensure_dirs
    local dest="$CONFIGS_DIR/$name.conf"
    if [[ -f "$dest" ]]; then
        printfc "$NORD_RED" "Profile '%s' already exists" "$name"
        return 1
    fi

    local src
    src=$(realpath "$conf_path" 2>/dev/null)
    if [[ -z "$src" || ! -f "$src" ]]; then
        printfc "$NORD_RED" "File not found: %s" "$conf_path"
        return 1
    fi
    printfc "$NORD_BLUE" "\n>Adding Profile"
    if ! _wgm_copy_new "$src" "$dest"; then
        printfc "$NORD_RED" "Failed to copy profile"
        return 1
    fi
    _wgm_prepare_dns "$dest"
    printfc "$NORD_GREEN" "Profile added"
    printfc "$NORD_SNOW_1" "Path: %s" "$dest"
}

wgm_rm() {
    local active
    active=$(wg show interfaces) || return 1
    if [[ -n "$active" ]]; then
        printfc "$NORD_RED" "%s is active. Disconnect first." "$active"
        return 1
    fi

    shopt -s nullglob
    local confs=("$CONFIGS_DIR"/*.conf)
    shopt -u nullglob
    if [[ ${#confs[@]} -eq 0 ]]; then
        printfc "$NORD_YELLOW" "No profiles to remove"
        return
    fi

    local selected
    selected=$( (for f in "${confs[@]}"; do basename "$f" .conf; done) | sort | \
        fzf --prompt="Remove profile > " --reverse --height=40%)
    if [[ -z "$selected" ]]; then
        printfc "$NORD_YELLOW" "Cancelled"
        return
    fi

    local target="$CONFIGS_DIR/$selected.conf"
    if ! _wgm_valid_name "$selected" || [[ ! -f $target || -L $target ]]; then
        printfc "$NORD_RED" "Config not found: %s" "$target"
        return 1
    fi

    local backup_file
    if ! backup_file=$(_tunnel_backup "$target" "$BACKUP_ROOT" "$REAL_USER"); then
        printfc "$NORD_RED" "Failed to back up %s — aborting removal" "$selected"
        return 1
    fi

    printfc "$NORD_BLUE" "\n>Removing Profile"
    _wgm_remove_instance "$target" || return 1
    cmp -s "$target" "$backup_file" && rm -f -- "$target" || return 1
    printfc "$NORD_GREEN" "Profile removed"
    printfc "$NORD_GREEN" "Backup: %s" "$backup_file"
}

wgm_ls() {
    local configs active
    configs=$(_get_all_configs)
    active=$(wg show interfaces) || return 1

    echo ""
    local name path builtin
    while IFS='|' read -r name path builtin; do
        [[ -z "$name" ]] && continue
        if [[ " $active " == *" $name "* ]]; then
            printfc "$NORD_YELLOW" "%s (active)" "$name"
        else
            printfc "$NORD_SNOW_1" "%s" "$name"
        fi
    done <<< "$configs"
}

wgm_status() {
    local configs running
    configs=$(_get_all_configs)
    running=$(wg show interfaces) || return 1

    printfc "$NORD_BLUE" "\n>wgm Status"

    if [[ -n "$running" ]]; then
        local svc
        for svc in $running; do
            printfc "$NORD_GREEN" "WireGuard interface: %s" "$svc"
        done
    else
        printfc "$NORD_YELLOW" "Disconnected"
    fi

    echo ""
    printfc "$NORD_POLAR_4" "Profiles:"

    local name path builtin marker color tag active_marker
    while IFS='|' read -r name path builtin; do
        [[ -z "$name" ]] && continue
        if [[ -f "$path" ]]; then
            color="${NORD_GREEN}"
            marker="available"
        else
            color="${NORD_RED}"
            marker="missing"
        fi
        tag=""
        [[ "$builtin" == "1" ]] && tag=" [warp]"
        active_marker=""
        [[ " $running " == *" $name "* ]] && active_marker=" [Active]"
        printfc "$color" "%s%s%s (%s)" "$name" "$tag" "$active_marker" "$marker"
    done <<< "$configs"

    echo ""
}

case "$1" in
    on)     wgm_on ;;
    off)    wgm_off ;;
    add)    wgm_add "$2" "$3" ;;
    rm)     wgm_rm ;;
    ls)     wgm_ls ;;
    status) wgm_status ;;
    *)
        printfc "$NORD_BLUE" "\n>wgm Manager"
        printfc "$NORD_SNOW_1" "on       Connect"
        printfc "$NORD_SNOW_1" "off      Disconnect"
        printfc "$NORD_SNOW_1" "add      Add profile"
        printfc "$NORD_SNOW_1" "rm       Remove profile"
        printfc "$NORD_SNOW_1" "ls       List profiles"
        printfc "$NORD_SNOW_1" "status   Show status"
        echo ""
        printfc "$NORD_YELLOW" "Usage: wgm add <name> <path-to-conf>"
        echo ""
        exit 1
        ;;
esac
