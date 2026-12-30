#!/bin/bash

# ==============================================================================
# ARCH DOTFILES INSTALLER
# ==============================================================================

DOTDIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"

source "$DOTDIR/helpers/colors-standard.sh"
source "$DOTDIR/helpers/printer.sh"
source "$DOTDIR/helpers/run-status.sh"
source "$DOTDIR/helpers/pkg-list.sh"
source "$DOTDIR/helpers/theme-settings.sh"
source "$DOTDIR/helpers/system-settings.sh"
source "$DOTDIR/helpers/repo-list.sh"
source "$DOTDIR/helpers/link-helpers.sh"
source "$DOTDIR/helpers/config-merge.sh"
source "$DOTDIR/helpers/t3-theme-helper.sh"

# ==============================================================================
# START
# ==============================================================================

printfc "$CYAN" "\n┌───────────────────────┐"
printfc "$CYAN" "│  Arch Dotfiles Setup  │"
printfc "$CYAN" "└───────────────────────┘"

# ==============================================================================
# 0. PREREQUISITES CHECK
# ==============================================================================

printfc "$BLUE" "\n>Pre-flight Checks\n"

if [[ "$EUID" -eq 0 ]]; then
    _record_failure "Do not run this script as root."
    exit 1
fi

if [[ ! -d "$DOTDIR/tools" ]]; then
    _record_failure "Unexpected repo layout: %s/tools not found" "$DOTDIR"
    _record_failure "Make sure setup.sh is run from within a full arch-config checkout"
    echo ""
    exit 1
fi
printfc "$GREEN" "arch-config found at %s" "$DOTDIR"

printfc "$BLUE" "\n>Sudo Authentication\n"
sudo -v || { _record_failure "Sudo authentication failed."; exit 1; }
printfc "$GREEN" "Sudo authenticated."

# ==============================================================================
# 1. ENVIRONMENT VARIABLE
# ==============================================================================

printfc "$BLUE" "\n>Environment Variable\n"

if printf '%s\n' "export ARCH_CONFIG_PATH=\"$DOTDIR\"" \
    "export GH_TELEMETRY=false" "export GH_NO_UPDATE_NOTIFIER=1" "export AGY_CLI_DISABLE_AUTO_UPDATE=true" \
    "export POWERSHELL_TELEMETRY_OPTOUT=1" "export DOTNET_CLI_TELEMETRY_OPTOUT=1" \
    'if [ -z "$QT_QPA_PLATFORMTHEME" ] && [ -f /usr/lib/qt6/plugins/platformthemes/libqt6ct.so ]; then export QT_QPA_PLATFORMTHEME=qt6ct; fi' | sudo tee /etc/profile.d/arch-config.sh > /dev/null && sudo chmod 644 /etc/profile.d/arch-config.sh; then
    printfc "$GREEN" "ARCH_CONFIG_PATH set to %s" "$DOTDIR"
else
    _record_failure "Failed to write /etc/profile.d/arch-config.sh"
fi

# ==============================================================================
# 1b. SYSTEMD-RESOLVED
# ==============================================================================

# wgm routes tunnel DNS through systemd-resolved, which Arch leaves disabled.
printfc "$BLUE" "\n>systemd-resolved\n"

RESOLV_CONF="/etc/resolv.conf"
if ! systemctl is-active --quiet systemd-resolved; then
    if sudo systemctl enable --now systemd-resolved; then
        printfc "$GREEN" "systemd-resolved enabled."
    else
        _record_failure "Failed to enable systemd-resolved."
    fi
else
    printfc "$GREEN" "systemd-resolved already running."
fi

# Point glibc at resolved so the tunnel's ~. domain routing actually applies.
# Skipped when resolved is down, since a stub symlink would then break DNS.
if ! systemctl is-active --quiet systemd-resolved; then
    printfc "$YELLOW" "systemd-resolved not running, leaving /etc/resolv.conf alone."
elif grep -qs '^nameserver 127\.0\.0\.53$' "$RESOLV_CONF"; then
    printfc "$GREEN" "/etc/resolv.conf already points at systemd-resolved."
else
    if [[ ! -f "$RESOLV_CONF.arch-config.bak" ]] && ! sudo cp -p "$RESOLV_CONF" "$RESOLV_CONF.arch-config.bak"; then
        _record_failure "Failed to back up /etc/resolv.conf"
    elif sudo ln -sf ../run/systemd/resolve/stub-resolv.conf "$RESOLV_CONF"; then
        printfc "$GREEN" "/etc/resolv.conf linked to systemd-resolved (backup: %s.arch-config.bak)" "$RESOLV_CONF"
    else
        _record_failure "Failed to link /etc/resolv.conf to systemd-resolved."
    fi
fi

# ==============================================================================
# 1c. NETWORKMANAGER WI-FI DEFAULT
# ==============================================================================

if command -v nmcli &>/dev/null; then
    printf '%s\n' '[connection]' 'wifi.cloned-mac-address=stable-ssid' |
        sudo tee /etc/NetworkManager/conf.d/90-arch-config-wifi.conf >/dev/null &&
        sudo nmcli general reload conf || _record_failure "Could not set Wi-Fi MAC defaults"
fi

# ==============================================================================
# 2. USER CONFIG DIRECTORY
# ==============================================================================

printfc "$BLUE" "\n>User Config Directory\n"

mkdir -p "$HOME/.config/arch-config-files" || _record_failure "Failed to create config directory"

# ==============================================================================
# 3. HOME FILES
# ==============================================================================

printfc "$BLUE" "\n>Linking Home Files\n"

_home_file_action() {
    _install_managed_link "$1" "$2" || _record_failure "Failed to install %s" "$2"
}
_remove_retired_links
_each_home_file

# ==============================================================================
# 4. TOOLS
# ==============================================================================

printfc "$BLUE" "\n>Linking Tools\n"

_tool_file_action() {
    local name="$1" src="$2"
    [[ -x "$src" ]] || chmod +x "$src" || { _record_failure "Cannot make %s executable" "$src"; return 1; }
    [[ -L "/usr/local/bin/$name" && "/usr/local/bin/$name" -ef "$src" ]] && return 0
    sudo ln -sT "$src" "/usr/local/bin/$name" || { _record_failure "Could not link %s" "$name"; return 1; }
    printfc "$GREEN" "%s linked to /usr/local/bin/%s" "$name" "$name"
}
_each_tool_file

# ==============================================================================
# 6. AUR HELPER (yay)
# ==============================================================================

printfc "$BLUE" "\n>AUR Helper (yay)\n"

if [[ -f $CHAOTIC_STATE.pending ]] && ! _chaotic_upgrade; then
    _record_failure "Pending full upgrade failed. Stopping before package installation."
    _finish_run Setup
    exit 1
fi

if ! command -v yay &>/dev/null; then
    printfc "$YELLOW" "Installing yay..."
    if sudo pacman -S --needed --noconfirm base-devel git && (
        tmp=$(mktemp -d) || exit 1
        trap 'rm -rf -- "$tmp"' EXIT
        git clone --depth 1 https://aur.archlinux.org/yay.git "$tmp" &&
            cd "$tmp" && makepkg -si --noconfirm
    ) && command -v yay &>/dev/null; then
        printfc "$GREEN" "yay installed."
    else
        _record_failure "yay installation failed."
    fi
else
    printfc "$GREEN" "yay already installed."
fi

# ==============================================================================
# 7. CHAOTIC-AUR
# ==============================================================================

printfc "$BLUE" "\n>Chaotic-AUR\n"

if ! _configure_chaotic; then
    _record_failure "Chaotic-AUR setup or full upgrade failed. Stopping before dependency installation."
    _finish_run Setup
    exit 1
fi

# ==============================================================================
# 8. DEPENDENCIES
# ==============================================================================

printfc "$BLUE" "\n>Installing Dependencies\n"

printfc "$YELLOW" "Installing missing packages..."
yay -S --needed --noconfirm "${DEPENDENCIES[@]}" \
    && printfc "$GREEN" "Dependencies installed." \
    || _record_failure "Some dependencies failed to install."

printfc "$YELLOW" "Initializing plocate database..."
sudo updatedb || _record_failure "Failed to initialize plocate"

printfc "$YELLOW" "Updating tldr pages..."
tldr --update \
    && printfc "$GREEN" "tldr pages updated." \
    || _record_failure "Failed to update tldr pages."

# ==============================================================================
# 8b. CONFIG MERGES
# ==============================================================================

# Run after installing python-tomlkit.
printfc "$BLUE" "\n>Merging App Config Keys\n"

while IFS='|' read -r name path status; do
    case "$status" in
        changed)   printfc "$GREEN" "Updated %s: %s" "$name" "${path/#$HOME/\~}" ;;
        unchanged) printfc "$GREEN" "Already set: %s" "$name" ;;
        *)         _record_failure "%s (%s): %s" "$name" "${path/#$HOME/\~}" "$status" ;;
    esac
done < <(_set_config_merges)

# ==============================================================================
# 8c. T3 CODE NORD THEME
# ==============================================================================

printfc "$BLUE" "\n>T3 Code Nord Theme\n"

_t3_theme_set_paths "$DOTDIR" "$HOME"
IFS='|' read -r name path status < <(_set_t3_theme)
case "$status" in
    skipped)   printfc "$YELLOW" "T3 CLI unavailable, skipping theme." ;;
    changed)   printfc "$GREEN" "Set %s: %s" "$name" "${path/#$HOME/\~}" ;;
    unchanged) printfc "$GREEN" "Already set: %s" "$name" ;;
    *)         _record_failure "%s: %s" "$name" "$status" ;;
esac

# ==============================================================================
# 9–10. SUDOERS RULES
# ==============================================================================

printfc "$BLUE" "\n>Sudoers Rules\n"
_sudoers_rules apply

# ==============================================================================
# 11. PACMAN CONFIGURATION
# ==============================================================================

printfc "$BLUE" "\n>Pacman Configuration\n"

_pacman_appearance apply || _record_failure "Failed to apply pacman appearance settings."


# Record only timers we disable.
if [[ $(systemctl is-enabled pkgstats.timer 2>/dev/null) == enabled ]]; then
    sudo systemctl disable --now pkgstats.timer && touch "$HOME/.config/arch-config-files/pkgstats.timer" \
        || _record_failure "Failed to disable weekly pkgstats reporting."
fi

# ==============================================================================
# 12. CLONE REPOS
# ==============================================================================

printfc "$BLUE" "\n>Cloning Repos\n"

for entry in "${CLONE_REPOS[@]}"; do
    IFS='|' read -r repo_url repo_dest <<< "$entry"
    repo_path="${repo_dest/#\~/$HOME}"
    repo_name="${repo_url##*/}"
    repo_name="${repo_name%.git}"
    repo_path="$repo_path/$repo_name"

    if [[ -d "$repo_path/.git" ]]; then
        printfc "$GREEN" "%s already cloned at %s" "$repo_name" "${repo_path/#$HOME/\~}"
    elif [[ -e "$repo_path" ]]; then
        printfc "$YELLOW" "Destination %s already exists, skipping %s" "${repo_path/#$HOME/\~}" "$repo_name"
    else
        printfc "$YELLOW" "Cloning %s..." "$repo_name"
        if git clone --depth 1 "$repo_url" "$repo_path"; then
            printfc "$GREEN" "Cloned %s to %s" "$repo_name" "${repo_path/#$HOME/\~}"
        else
            _record_failure "Failed to clone %s." "$repo_url"
        fi
    fi
done

# ==============================================================================
# 13. THEMES
# ==============================================================================

printfc "$BLUE" "\n>Installing Themes\n"

yay -S --noconfirm --needed "${THEME_PACKAGES[@]}" \
    && printfc "$GREEN" "Theme packages installed." \
    || _record_failure "Failed to install some theme packages."

_apply_papirus_nord() (
    local size places tmp
    local installed=true selected=true
    [[ -d /usr/share/icons/Papirus-Dark/48x48/places ]] || installed=false
    for size in 22 24 32 48 64 96 128; do
        places="/usr/share/icons/Papirus-Dark/${size}x${size}/places"
        [[ -d "$places" ]] || continue
        [[ -f "$places/folder-frostblue4.svg" ]] || installed=false
        [[ "$places/folder.svg" -ef "$places/folder-frostblue4.svg" ]] || selected=false
    done
    if [[ "$installed" == false ]] || ! command -v papirus-folders &>/dev/null; then
        tmp=$(mktemp -d) || return 1
        trap 'rm -rf -- "$tmp"' EXIT
        git clone --depth 1 https://github.com/Adapta-Projects/Papirus-Nord "$tmp" || return 1
        (cd "$tmp" && sudo bash install <<< "N") || return 1
    elif [[ "$selected" == true ]]; then
        printfc "$GREEN" "Papirus-Dark already uses Frost Blue 4."
        return 0
    fi
    papirus-folders -C frostblue4 --theme Papirus-Dark
)
_apply_papirus_nord || _record_failure "Failed to apply Papirus Nord folder colors."

# ==============================================================================
# 14. APPLY THEME & FONT SETTINGS
# ==============================================================================

printfc "$BLUE" "\n>Applying Theme & Font Settings\n"

_theme_preferences apply

# Cinnamon uses the XApp settings portal for appearance preferences. Select it
# first, with GTK as the fallback for portal interfaces XApp does not provide.
PORTAL_CONF_DIR="$HOME/.config/xdg-desktop-portal"
PORTAL_CONF="$PORTAL_CONF_DIR/x-cinnamon-portals.conf"
portal_changed=false
if [[ -f "$PORTAL_CONF" ]]; then
    printfc "$GREEN" "Keeping existing Cinnamon portal config: %s" "$PORTAL_CONF"
elif mkdir -p "$PORTAL_CONF_DIR" && cat > "$PORTAL_CONF" <<'EOF'
[preferred]
default=xapp;gtk;
EOF
then
    portal_changed=true
    printfc "$GREEN" "Configured Cinnamon to use XApp then GTK desktop portals."
else
    _record_failure "Failed to configure the Cinnamon desktop portal backend."
fi

if pacman -Q qt5ct qt6ct kvantum kvantum-qt5 >/dev/null 2>&1 && python3 "$DOTDIR/helpers/qt-theme.py" apply; then
    printfc "$GREEN" "Applied Nordic to Qt 5 and Qt 6 via Kvantum."
else
    _record_failure "Could not apply Nordic to Qt."
fi

# Libadwaita/GTK4 apps ignore the system GTK theme by default; symlink the
# selected theme's gtk-4.0 assets into ~/.config/gtk-4.0 so they follow Nord.
GTK_THEME="$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")"
THEME_GTK4_DIR="/usr/share/themes/${GTK_THEME}/gtk-4.0"
GTK4_CONFIG_DIR="$HOME/.config/gtk-4.0"
if [[ -n "$GTK_THEME" && -d "$THEME_GTK4_DIR" ]]; then
    for gtk4_item in gtk.css gtk-dark.css assets; do
        src="$THEME_GTK4_DIR/$gtk4_item"
        dest="$GTK4_CONFIG_DIR/$gtk4_item"
        [[ -e "$src" || -L "$src" ]] || continue
        _install_managed_link "$src" "$dest" || _record_failure "Failed to install GTK4 link: %s" "$dest"
    done
else
    printfc "$YELLOW" "GTK4 theme directory not found for %s, skipping libadwaita theme links." "${GTK_THEME:-<unset>}"
fi

if [[ "$portal_changed" == true ]] && systemctl --user is-active --quiet xdg-desktop-portal.service; then
    if systemctl --user restart xdg-desktop-portal.service; then
        printfc "$GREEN" "Restarted the desktop portal to load its Cinnamon configuration."
    else
        printfc "$YELLOW" "Could not restart the desktop portal; log out and back in to reload it."
    fi
fi

# ==============================================================================
# DONE
# ==============================================================================

_finish_run Setup || exit 1
printfc "$GREEN" "Setup complete."
printfc "$YELLOW" "Restart your shell: source ~/.bashrc"
