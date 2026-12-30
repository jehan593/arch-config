# String-valued desktop preferences shared by setup and reset.
THEME_SETTINGS=(
    "org.cinnamon.desktop.interface|cursor-theme|Simp1e-Nord-Light"
    "org.cinnamon.desktop.interface|gtk-theme|Nordic-bluish-accent-standard-buttons"
    "org.cinnamon.desktop.interface|icon-theme|Papirus-Dark"
    "org.cinnamon.desktop.interface|font-name|MartianMono Nerd Font 9"
    "org.cinnamon.desktop.wm.preferences|theme|Nordic-bluish-accent-standard-buttons"
    "org.cinnamon.desktop.wm.preferences|titlebar-font|MartianMono Nerd Font Bold 9"
    "org.cinnamon.theme|name|Nordic-bluish-accent-standard-buttons"
    "org.nemo.desktop|font|MartianMono Nerd Font 9"
    "org.gnome.desktop.interface|cursor-theme|Simp1e-Nord-Light"
    "org.gnome.desktop.interface|gtk-theme|Nordic-bluish-accent-standard-buttons"
    "org.gnome.desktop.interface|icon-theme|Papirus-Dark"
    "org.gnome.desktop.interface|font-name|MartianMono Nerd Font 9"
    "org.gnome.desktop.interface|monospace-font-name|MartianMono Nerd Font Mono 9"
    "org.gnome.desktop.wm.preferences|theme|Nordic-bluish-accent-standard-buttons"
    "org.gnome.desktop.wm.preferences|titlebar-font|MartianMono Nerd Font Bold 9"
    "org.gnome.desktop.interface|color-scheme|prefer-dark"
    "org.x.apps.portal|color-scheme|prefer-dark"
)

_theme_preference() {
    local mode=$1 schema=$2 key=$3 desired="'$4'" current original tmp
    local dir="$HOME/.config/arch-config-files/theme"
    local state="$dir/$schema.$key"
    local -a saved
    [[ ! -L $state ]] || return 1
    if [[ -f $state ]]; then
        mapfile -t saved < "$state" || return 1
        [[ ${#saved[@]} == 2 && -n ${saved[1]} ]] || return 1
        original=${saved[0]}
    elif [[ $mode == reset ]]; then
        return 0
    fi
    current=$(gsettings get "$schema" "$key") || return 1
    if [[ $mode == reset ]]; then
        if [[ $current != "${saved[1]}" ]]; then
            printfc "$YELLOW" "Keeping later change to %s %s" "$schema" "$key"
        elif [[ -n $original ]]; then
            gsettings set "$schema" "$key" "$original" &&
                [[ $(gsettings get "$schema" "$key") == "$original" ]] || return 1
        else
            gsettings reset "$schema" "$key" || return 1
        fi
        rm -- "$state"
        return
    fi

    [[ $current != "$desired" ]] || return 0
    if [[ ! -f $state ]]; then
        # These schemas use their dotted names as dconf paths. An empty
        # result means reset should resume following the schema default.
        original=$(dconf read "/${schema//.//}/$key") || return 1
    fi
    mkdir -p "$dir" || return 1
    tmp=$(mktemp "$dir/.preference.XXXXXXXX") || return 1
    if ! printf '%s\n%s\n' "$original" "$desired" > "$tmp" || ! mv -fT "$tmp" "$state"; then
        rm -f "$tmp"
        return 1
    fi
    gsettings set "$schema" "$key" "$desired" &&
        [[ $(gsettings get "$schema" "$key") == "$desired" ]] || return 1
    printfc "$GREEN" "%s %s -> %s" "$schema" "$key" "$4"
}

_theme_preferences() {
    local entry schema key value
    for entry in "${THEME_SETTINGS[@]}"; do
        IFS='|' read -r schema key value <<< "$entry"
        _theme_preference "$1" "$schema" "$key" "$value" ||
            _record_failure "Failed to %s %s %s" "$1" "$schema" "$key"
    done
}
