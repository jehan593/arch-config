# wgm-helper.sh — shared by tools/wgm.sh and reset.sh

_wgm_set_paths() {
    local base="$1"
    WGM_ROOT="$base/.config/arch-config-files/wgm"
    CONFIGS_DIR="$WGM_ROOT/configs"
    WARP_DIR="$WGM_ROOT/warp"
    WARP_CONF="$WARP_DIR/warp.conf"
    WG_DIR="/etc/wireguard"
    BACKUP_ROOT="$base/Documents/wgm-backup"
}

_get_active_tunnel() {
    wg show interfaces 2>/dev/null | awk '{print $1; exit}'
}

# systemd-resolved is disabled by default on Arch, so it has to be started
# before a config can route DNS through it. Print-free: the caller reports.
_wgm_resolved_active() {
    systemctl is-active --quiet systemd-resolved 2>/dev/null
}

_wgm_resolved_ensure() {
    _wgm_resolved_active && return 0
    systemctl enable --now systemd-resolved &>/dev/null || return 1
    _wgm_resolved_active
}

# True when glibc lookups actually reach systemd-resolved, i.e. the tunnel's
# ~. domain routing takes effect. Without this, DNS bypasses the tunnel.
_wgm_resolved_is_stub_resolver() {
    grep -qs '^nameserver 127\.0\.0\.53$' /etc/resolv.conf
}

# Returns 0 when DNS now goes through systemd-resolved, 1 when resolved is
# unavailable and the DNS lines were dropped so the tunnel can still come up.
_wgm_dns_to_resolved() {
    local conf="$1" servers
    servers=$(awk -F'=' '/^DNS[[:space:]]*=/ {print $2}' "$conf" | tr ',' ' ' | tr -s ' ' '\n' | grep -E '^[0-9a-fA-F.:]+$' | paste -sd' ' -)
    [[ -n "$servers" ]] || return 0
    sed -i -e '/^DNS[[:space:]]*=/d' -e '/^PostUp = resolvectl/d' -e '/^PostDown = resolvectl/d' "$conf"
    _wgm_resolved_ensure || return 1
    sed -i "/^\[Interface\]/a PostUp = resolvectl dns %i $servers; resolvectl domain %i ~.\nPostDown = resolvectl revert %i" "$conf"
}

# wg-quick instances share a template. Only remove an exact WGM copy.
_wgm_remove_instance() {
    local profile="$1" name="${1##*/}" elevated=()
    name=${name%.conf}
    [[ $name =~ ^[a-zA-Z0-9_=+.-]{1,15}$ ]] || return 0
    (( EUID == 0 )) || elevated=(sudo)
    if ! "${elevated[@]}" test -e "$WG_DIR/$name.conf"; then
        "${elevated[@]}" test ! -e "$WG_DIR/$name.conf"
        return
    fi
    local rc=0
    "${elevated[@]}" cmp -s "$profile" "$WG_DIR/$name.conf" || rc=$?
    if (( rc == 1 )); then
        echo "Keeping unrelated or modified $WG_DIR/$name.conf" >&2
        return 0
    elif (( rc )); then
        return 1
    fi
    "${elevated[@]}" systemctl disable --now "wg-quick@$name.service" &&
        "${elevated[@]}" rm -f -- "$WG_DIR/$name.conf"
}
