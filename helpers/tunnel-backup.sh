# Called as the regular user by reset and as root by wgm/wpm. Create each
# backup as the owner, so a privileged write never follows a user-owned link.
_tunnel_backup() (
    set -o pipefail
    local src=$1 root=$2 owner=$3 dir dest
    local -a elevated=() user=()
    if (( EUID != 0 )); then
        elevated=(sudo)
    elif [[ $owner != root ]]; then
        user=(sudo -u "$owner" --)
    fi
    [[ ! -L $src && ! -L $root && $src != *$'\n'* ]] || return 1
    "${elevated[@]}" test -f "$src" || return 1
    umask 077
    "${user[@]}" mkdir -p -- "$root" || return 1
    dir=$("${user[@]}" mktemp -d "$root/$(date +%Y%m%d-%H%M%S).XXXXXXXX") || return 1
    dest="$dir/${src##*/}"
    if ! "${elevated[@]}" cat -- "$src" | "${user[@]}" tee -- "$dest" >/dev/null ||
        ! "${user[@]}" chmod 600 -- "$dest" ||
        ! "${elevated[@]}" cmp -s -- "$src" "$dest"; then
        "${user[@]}" rm -f -- "$dest"
        "${user[@]}" rmdir -- "$dir"
        return 1
    fi
    printf '%s\n' "$dest"
)
