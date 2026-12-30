# wpm-helper.sh — shared by tools/wpm.sh and reset.sh

_wpm_set_paths() {
    local base="$1"
    CONF_DIR="$base/.config/arch-config-files/wpm"
    BACKUP_ROOT="$base/Documents/wpm-backup"
}

# Keep unrelated units and never remove a config after a failed teardown.
_wpm_remove_tunnel() {
    local service=$1 owner=$2 unit=${1##*/} config backup=""
    local -a elevated=()
    (( EUID == 0 )) || elevated=(sudo)
    config="$CONF_DIR/${unit%-wpm.service}.conf"
    [[ ! -L $service && ! -L $CONF_DIR && ! -L $config ]] || return 1
    "${elevated[@]}" grep -Fxq "ExecStart=/usr/bin/wireproxy -c $config" "$service" || return 1
    if "${elevated[@]}" test -f "$config"; then
        backup=$(_tunnel_backup "$config" "$BACKUP_ROOT" "$owner") || return 1
    else
        "${elevated[@]}" test ! -e "$config" || return 1
    fi
    "${elevated[@]}" systemctl disable --now -- "$unit" >/dev/null || return 1
    "${elevated[@]}" rm -- "$service" && "${elevated[@]}" systemctl daemon-reload >/dev/null || return 1
    if [[ -n $backup ]]; then
        "${elevated[@]}" cmp -s -- "$config" "$backup" &&
            "${elevated[@]}" rm -- "$config" || return 1
        printf '%s\n' "$backup"
    fi
}
