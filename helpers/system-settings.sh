# Setup and reset share the exact text used to identify managed system files.
_sudoers_rule() {
    local mode=$1 file="/etc/sudoers.d/$2" rule=$3 tmp
    local content="# Managed by arch-config for $USER"$'\n'"$rule"
    if sudo test -L "$file"; then
        printfc "$YELLOW" "Keeping symlink %s" "$file"
    elif sudo test -e "$file"; then
        [[ $mode == reset ]] || return 0
        if sudo test -f "$file" && printf '%s\n' "$content" | sudo cmp -s - "$file"; then
            sudo rm -- "$file" || return 1
            printfc "$GREEN" "Removed %s" "$file"
        else
            printfc "$YELLOW" "Keeping existing or edited %s" "$file"
        fi
    elif [[ $mode == apply ]]; then
        # sudo ignores names containing a dot. Publish only after validation.
        tmp=$(sudo mktemp "$file.XXXXXXXX") || return 1
        if ! printf '%s\n' "$content" | sudo tee "$tmp" >/dev/null ||
            ! sudo chmod 440 "$tmp" || ! sudo visudo -c -f "$tmp" || ! sudo ln -T "$tmp" "$file"; then
            sudo rm -f -- "$tmp"
            return 1
        fi
        sudo rm -- "$tmp" || return 1
        printfc "$GREEN" "Installed %s" "$file"
    fi
}

_sudoers_rules() {
    _sudoers_rule "$1" updatedb-nopasswd "$USER ALL=(ALL) NOPASSWD: /usr/bin/updatedb" ||
        _record_failure "Failed to %s updatedb sudoers rule" "$1"
    _sudoers_rule "$1" pwfeedback 'Defaults pwfeedback' ||
        _record_failure "Failed to %s pwfeedback sudoers rule" "$1"
}

# Remove only an intact block, including its marker. Never delete through
# the next matching Include line, which may belong to another repository.
_remove_pacman_block() {
    local block=$1 start count
    start=$(grep -nFx "${block%%$'\n'*}" /etc/pacman.conf | cut -d: -f1)
    count=$(wc -l <<< "$block")
    [[ $start =~ ^[0-9]+$ ]] || return 1
    local range="$start,$((start + count - 1))"
    [[ $(sed -n "${range}p" /etc/pacman.conf) == "$block" ]] || return 1
    sudo sed -i "${range}d" /etc/pacman.conf || return 2
}

_pacman_appearance() {
    local tag='# arch-config pacman appearance' options=ILoveCandy
    if [[ $1 == reset ]]; then
        grep -Fxq "$tag" /etc/pacman.conf || return 0
        _remove_pacman_block "$tag"$'\nColor\nILoveCandy' ||
            _remove_pacman_block "$tag"$'\nILoveCandy'
        return
    fi
    grep -Eq '^[[:space:]]*ILoveCandy([[:space:]#]|$)' /etc/pacman.conf && return 0
    [[ $(grep -Ec '^#?Color$' /etc/pacman.conf) == 1 ]] || return 1
    grep -Fxq Color /etc/pacman.conf || options='Color\nILoveCandy'
    sudo sed -Ei "/^#?Color$/a $tag\\n$options" /etc/pacman.conf &&
        grep -Fxq ILoveCandy /etc/pacman.conf
}

CHAOTIC_STATE=/etc/pacman.d/arch-config-chaotic
CHAOTIC_SECTION='^[[:space:]]*\[chaotic-aur\]'
CHAOTIC_BLOCK='# BEGIN arch-config chaotic-aur
[chaotic-aur]
Include = /etc/pacman.d/chaotic-mirrorlist
# END arch-config chaotic-aur'

_chaotic_upgrade() {
    # Retry a failed upgrade before setup attempts any further installs.
    sudo pacman -Syu && sudo mv -T "$CHAOTIC_STATE.pending" "$CHAOTIC_STATE"
}

_configure_chaotic() {
    local installed pkg mirror
    local -a added=() urls=()
    if grep -qE "$CHAOTIC_SECTION" /etc/pacman.conf; then
        [[ -f /etc/pacman.d/chaotic-mirrorlist ]] || {
            printfc "$RED" "Existing Chaotic-AUR configuration has no mirrorlist. Check /etc/pacman.conf."
            return 1
        }
        printfc "$GREEN" "Chaotic-AUR already configured."
        return 0
    fi
    [[ ! -e $CHAOTIC_STATE ]] || return 1
    installed=$(pacman -Qq) || return 1
    for pkg in chaotic-keyring chaotic-mirrorlist; do
        grep -Fxq "$pkg" <<< "$installed" || added+=("$pkg")
    done
    if (( ${#added[@]} )); then
        sudo pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com || return 1
        sudo pacman-key --lsign-key 3056513887B78AEB || return 1
        for mirror in cdn-mirror.chaotic.cx geo-mirror.chaotic.cx; do
            urls=()
            for pkg in "${added[@]}"; do
                urls+=("https://$mirror/chaotic-aur/$pkg.pkg.tar.zst")
            done
            sudo pacman -U --noconfirm "${urls[@]}" && break
        done || return 1
    fi
    [[ -f /etc/pacman.d/chaotic-mirrorlist ]] || return 1
    printf '%s\n' "${added[@]}" | sudo tee "$CHAOTIC_STATE.pending" >/dev/null || return 1
    printf '\n%s\n' "$CHAOTIC_BLOCK" | sudo tee -a /etc/pacman.conf >/dev/null || return 1
    _chaotic_upgrade
}

_reset_chaotic() {
    local state=$CHAOTIC_STATE pkg installed rc=0
    local -a remove=()
    [[ ! -f $state.pending ]] || state=$state.pending
    if [[ ! -f $state || -L $state ]]; then
        printfc "$YELLOW" "No tracked Chaotic-AUR installation. Skipping."
        return 0
    fi
    [[ -r /etc/pacman.conf && -r $state ]] || return 1
    if grep -Eq "$CHAOTIC_SECTION|arch-config chaotic-aur|chaotic-mirrorlist" /etc/pacman.conf; then
        if [[ $(grep -cE "$CHAOTIC_SECTION" /etc/pacman.conf) == 1 ]]; then
            _remove_pacman_block "$CHAOTIC_BLOCK" || rc=$?
        else
            rc=1
        fi
        (( rc != 2 )) || return 1
        if (( rc )); then
            printfc "$YELLOW" "Keeping modified Chaotic-AUR configuration and packages."
            return 0
        fi
    fi
    # A failed package removal can be retried after the section is gone.
    installed=$(pacman -Qq) || return 1
    for pkg in chaotic-keyring chaotic-mirrorlist; do
        if grep -Fxq "$pkg" "$state" && grep -Fxq "$pkg" <<< "$installed"; then
            remove+=("$pkg")
        fi
    done
    if (( ${#remove[@]} )); then
        sudo pacman -R --noconfirm "${remove[@]}" || return 1
    fi
    sudo rm -- "$state"
}
