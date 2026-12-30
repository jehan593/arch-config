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

_wgm_valid_name() {
    [[ $1 =~ ^[a-zA-Z0-9_=+.-]{1,15}$ && $1 != . && $1 != .. ]]
}

# Publish a complete private file without clobbering an existing destination.
_wgm_copy_new() (
    local src=$1 dest=$2 tmp
    tmp=$(mktemp "${dest%/*}/.wgm.XXXXXXXX") || return 1
    trap 'rm -f -- "$tmp"' EXIT
    cat -- "$src" > "$tmp" && ln -T -- "$tmp" "$dest"
)

_wgm_matches() {
    [[ -f $1 && ! -L $1 && -f $2 && ! -L $2 ]] && cmp -s -- "$1" "$2"
}

_wgm_wait_active() {
    local name=$1 running attempt
    for attempt in {1..20}; do
        if running=$(wg show interfaces) && [[ " $running " == *" $name "* ]] &&
            systemctl is-active --quiet "wg-quick@$name.service"; then
            return 0
        fi
        sleep 0.2
    done
    return 1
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

# Convert address-only DNS directives in one replacement. Keep native wg-quick
# handling for mixed search domains, unsupported formats or an unavailable resolver.
_wgm_dns_to_resolved() {
    local conf=$1 servers
    grep -Eq '^[[:space:]]*DNS[[:space:]]*=' "$conf" || return 2
    grep -Eq '^\[Interface\][[:space:]]*$' "$conf" || return 1
    servers=$(python3 -I - "$conf" <<'PY'
from ipaddress import ip_address
from pathlib import Path
import re
import sys

servers = []
for line in Path(sys.argv[1]).read_text().splitlines():
    if re.match(r"^\s*DNS\s*=", line):
        values = line.partition("=")[2].partition("#")[0].replace(",", " ").split()
        if not values:
            sys.exit(1)
        for value in values:
            try:
                if "%" in value:
                    sys.exit(1)
                servers.append(str(ip_address(value)))
            except ValueError:
                sys.exit(1)
print(" ".join(servers))
PY
    ) || return 1
    [[ -n $servers ]] && command -v resolvectl >/dev/null && _wgm_resolved_ensure || return 1
    sed -i -e '/^[[:space:]]*DNS[[:space:]]*=/d' \
        -e "/^\[Interface\][[:space:]]*$/a PostUp = resolvectl dns %i $servers; resolvectl domain %i ~.\nPostDown = resolvectl revert %i" "$conf"
}

# wg-quick instances share a template. Only remove an exact WGM copy.
_wgm_remove_instance() {
    local profile="$1" name="${1##*/}" elevated=()
    name=${name%.conf}
    _wgm_valid_name "$name" || return 1
    (( EUID == 0 )) || elevated=(sudo)
    "${elevated[@]}" test -f "$profile" && "${elevated[@]}" test ! -L "$profile" || return 1
    "${elevated[@]}" test ! -L "$WG_DIR/$name.conf" || return 1
    if ! "${elevated[@]}" test -e "$WG_DIR/$name.conf"; then
        "${elevated[@]}" test ! -e "$WG_DIR/$name.conf"
        return
    fi
    "${elevated[@]}" test -f "$WG_DIR/$name.conf" || return 1
    local rc=0
    "${elevated[@]}" cmp -s "$profile" "$WG_DIR/$name.conf" || rc=$?
    if (( rc == 1 )); then
        echo "Keeping unrelated or modified $WG_DIR/$name.conf" >&2
        return 0
    elif (( rc )); then
        return 1
    fi
    "${elevated[@]}" systemctl disable --now "wg-quick@$name.service" &&
        "${elevated[@]}" test ! -L "$WG_DIR/$name.conf" &&
        "${elevated[@]}" cmp -s "$profile" "$WG_DIR/$name.conf" &&
        "${elevated[@]}" rm -f -- "$WG_DIR/$name.conf"
}
