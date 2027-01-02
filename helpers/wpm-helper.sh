# wpm-helper.sh — shared by tools/wpm.sh and reset.sh

_wpm_set_paths() {
    local base="$1"
    CONF_DIR="$base/.config/arch-config-files/wpm"
    BACKUP_ROOT="$base/Documents/wpm-backup"
}

_wpm_socks_port() {
    LC_ALL=C awk -F: '
        /^[ \t]*\[/ { socks = (tolower($0) ~ /^[ \t]*\[socks5\]/) }
        socks && tolower($0) ~ /^[ \t]*bindaddress[ \t]*[=:]/ {
            sub(/[^0-9].*$/, "", $NF)
            print $NF
            exit
        }
    ' "$1"
}

# Normalize only the SOCKS listener in a private copy. Check that copy with
# WireProxy before publishing it, without overwriting a concurrent install.
_wpm_install_config() (
    local src=$1 dest=$2 port=$3 tmp
    tmp=$(mktemp "${dest%/*}/.wpm.XXXXXXXX") || return 1
    trap 'rm -f -- "$tmp"' EXIT
    LC_ALL=C awk -v port="$port" '
        { sub(/\r$/, ""); line = tolower($0) }
        line ~ /^[ \t]*\[/ {
            socks = (line ~ /^[ \t]*\[socks5\]/)
            if (socks) {
                if (++sections > 1) exit 1
                print "[Socks5]"
                print "BindAddress = 127.0.0.1:" port
                next
            }
        }
        socks && line ~ /^[ \t]*bindaddress[ \t]*[=:]/ {
            if (++bindings > 1) exit 1
            next
        }
        { print }
        END {
            if (!NR) exit 1
            if (!sections) print "\n[Socks5]\nBindAddress = 127.0.0.1:" port
        }
    ' < "$src" > "$tmp" &&
        wireproxy --configtest -c "$tmp" >/dev/null &&
        ln -T -- "$tmp" "$dest"
)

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
