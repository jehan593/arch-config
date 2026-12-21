#!/bin/bash

# ==============================================================================
# ARCH DOTFILES INSTALLER
# ==============================================================================

DOTDIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"

source "$DOTDIR/helpers/colors-standard.sh"
source "$DOTDIR/helpers/printer.sh"
source "$DOTDIR/helpers/pkg-list.sh"
source "$DOTDIR/helpers/theme-settings.sh"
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
    printfc "$RED" "Do not run this script as root."
    exit 1
fi

if [[ ! -d "$DOTDIR/tools" ]]; then
    printfc "$RED" "Unexpected repo layout: %s/tools not found" "$DOTDIR"
    printfc "$RED" "Make sure setup.sh is run from within a full arch-config checkout"
    echo ""
    exit 1
fi
printfc "$GREEN" "arch-config found at %s" "$DOTDIR"

printfc "$BLUE" "\n>Sudo Authentication\n"
sudo -v || { printfc "$RED" "Sudo authentication failed."; exit 1; }
printfc "$GREEN" "Sudo authenticated."

# ==============================================================================
# 1. ENVIRONMENT VARIABLE
# ==============================================================================

printfc "$BLUE" "\n>Environment Variable\n"

if echo "export ARCH_CONFIG_PATH=\"$DOTDIR\"" | sudo tee /etc/profile.d/arch-config.sh > /dev/null && sudo chmod 644 /etc/profile.d/arch-config.sh; then
    printfc "$GREEN" "ARCH_CONFIG_PATH set to %s" "$DOTDIR"
else
    printfc "$RED" "Failed to write /etc/profile.d/arch-config.sh"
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
        printfc "$RED" "Failed to enable systemd-resolved."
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
    [[ -f "$RESOLV_CONF.arch-config.bak" ]] || sudo cp -p "$RESOLV_CONF" "$RESOLV_CONF.arch-config.bak"
    if sudo ln -sf ../run/systemd/resolve/stub-resolv.conf "$RESOLV_CONF"; then
        printfc "$GREEN" "/etc/resolv.conf linked to systemd-resolved (backup: %s.arch-config.bak)" "$RESOLV_CONF"
    else
        printfc "$RED" "Failed to link /etc/resolv.conf to systemd-resolved."
    fi
fi

# ==============================================================================
# 2. USER CONFIG DIRECTORY
# ==============================================================================

printfc "$BLUE" "\n>User Config Directory\n"

mkdir -p "$HOME/.config/arch-config-files"
printfc "$GREEN" "Created ~/.config/arch-config-files (owned by %s)" "$USER"

# ==============================================================================
# 3. HOME FILES
# ==============================================================================

printfc "$BLUE" "\n>Linking Home Files\n"

_home_file_action() {
    local src="$1" target="$2"
    mkdir -p "$(dirname "$target")"

    if [[ -L "$target" && "$target" -ef "$src" ]]; then
        return 0
    fi
    if [[ -e "$target" || -L "$target" ]]; then
        local backup="$target.bak.$(date +%Y%m%d_%H%M%S)"
        mv "$target" "$backup"
        printfc "$YELLOW" "Backed up existing %s to %s" "$(basename "$target")" "$(basename "$backup")"
    fi

    ln -sf "$src" "$target"
    printfc "$GREEN" "Linked %s" "${target/#$HOME/\~}"
}
_each_home_file

# ==============================================================================
# 4. TOOLS
# ==============================================================================

printfc "$BLUE" "\n>Linking Tools\n"

_tool_file_action() {
    local name="$1" src="$2"
    [[ -x "$src" ]] || chmod +x "$src"
    [[ -L "/usr/local/bin/$name" && "/usr/local/bin/$name" -ef "$src" ]] && return 0
    sudo ln -sf "$src" "/usr/local/bin/$name"
    printfc "$GREEN" "%s linked to /usr/local/bin/%s" "$name" "$name"
}
_each_tool_file

# ==============================================================================
# 5. ETC FILES
# ==============================================================================

printfc "$BLUE" "\n>Installing Etc Files\n"

_etc_file_action() {
    local src="$1" dest="$2"
    if [[ -f "$dest" && ! -L "$dest" && "$(stat -c '%u:%g:%a' "$dest")" == 0:0:644 ]] && cmp -s "$src" "$dest"; then
        return 0
    fi
    sudo mkdir -p "$(dirname "$dest")"
    sudo cp "$src" "$dest"
    sudo chmod 644 "$dest"
    sudo chown root:root "$dest"
    printfc "$GREEN" "Installed policy: %s" "$dest"
}
_each_etc_file

# ==============================================================================
# 6. AUR HELPER (yay)
# ==============================================================================

printfc "$BLUE" "\n>AUR Helper (yay)\n"

if ! command -v yay &>/dev/null; then
    printfc "$YELLOW" "Installing yay..."
    sudo pacman -S --needed --noconfirm base-devel git
    rm -rf /tmp/yay-install
    git clone --depth 1 https://aur.archlinux.org/yay.git /tmp/yay-install
    (cd /tmp/yay-install && makepkg -si --noconfirm)
    rm -rf /tmp/yay-install
    if command -v yay &>/dev/null; then
        printfc "$GREEN" "yay installed."
    else
        printfc "$RED" "yay installation failed."
    fi
else
    printfc "$GREEN" "yay already installed."
fi

# ==============================================================================
# 7. CHAOTIC-AUR
# ==============================================================================

printfc "$BLUE" "\n>Chaotic-AUR\n"

CHAOTIC_MIRRORLIST=/etc/pacman.d/chaotic-mirrorlist

if grep -q "\[chaotic-aur\]" /etc/pacman.conf && [[ -f "$CHAOTIC_MIRRORLIST" ]]; then
    printfc "$GREEN" "Chaotic-AUR already configured."
else
    printfc "$YELLOW" "Configuring Chaotic-AUR keyring and mirrorlist..."
    if grep -q "\[chaotic-aur\]" /etc/pacman.conf; then
        printfc "$YELLOW" "Removing stale [chaotic-aur] section (mirrorlist missing)..."
        sudo sed -i '/\[chaotic-aur\]/,/Include.*chaotic-mirrorlist/d' /etc/pacman.conf
    fi
    sudo pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com
    sudo pacman-key --lsign-key 3056513887B78AEB
    chaotic_installed=false
    for mirror in cdn-mirror.chaotic.cx geo-mirror.chaotic.cx; do
        if sudo pacman -U --noconfirm "https://$mirror/chaotic-aur/chaotic-keyring.pkg.tar.zst" "https://$mirror/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst"; then
            chaotic_installed=true
            break
        fi
    done
    if [[ "$chaotic_installed" == true && -f "$CHAOTIC_MIRRORLIST" ]] && echo -e "\n[chaotic-aur]\nInclude = $CHAOTIC_MIRRORLIST" | sudo tee -a /etc/pacman.conf > /dev/null && sudo pacman -Sy; then
        printfc "$GREEN" "Chaotic-AUR added."
    else
        printfc "$RED" "Failed to configure Chaotic-AUR."
    fi
fi

# ==============================================================================
# 8. DEPENDENCIES
# ==============================================================================

printfc "$BLUE" "\n>Installing Dependencies\n"

printfc "$YELLOW" "Updating package database..."
yay -S --needed --noconfirm "${DEPENDENCIES[@]}" \
    && printfc "$GREEN" "Dependencies installed." \
    || printfc "$RED" "Some dependencies failed to install."

printfc "$YELLOW" "Initializing plocate database..."
sudo updatedb

printfc "$YELLOW" "Updating tldr pages..."
tldr --update \
    && printfc "$GREEN" "tldr pages updated." \
    || printfc "$RED" "Failed to update tldr pages."

# ==============================================================================
# 8b. CONFIG MERGES
# ==============================================================================

# Runs after dependencies so jq (from DEPENDENCIES) exists to merge JSON.
printfc "$BLUE" "\n>Merging App Config Keys\n"

while IFS='|' read -r name path status; do
    case "$status" in
        changed)   printfc "$GREEN" "Updated %s: %s" "$name" "${path/#$HOME/\~}" ;;
        unchanged) printfc "$GREEN" "Already set: %s" "$name" ;;
        *)         printfc "$RED" "%s (%s): %s" "$name" "${path/#$HOME/\~}" "$status" ;;
    esac
done < <(_set_config_merges)

# ==============================================================================
# 8c. T3 CODE NORD THEME
# ==============================================================================

printfc "$BLUE" "\n>T3 Code Nord Theme\n"

_t3_theme_set_paths "$DOTDIR" "$HOME"
IFS='|' read -r name path status < <(_set_t3_theme)
case "$status" in
    changed)   printfc "$GREEN" "Set %s: %s" "$name" "${path/#$HOME/\~}" ;;
    unchanged) printfc "$GREEN" "Already set: %s" "$name" ;;
    *)         printfc "$RED" "%s: %s" "$name" "$status" ;;
esac

# ==============================================================================
# 9. PASSWORDLESS updatedb
# ==============================================================================

printfc "$BLUE" "\n>Passwordless updatedb\n"

SUDOERS_FILE="/etc/sudoers.d/updatedb-nopasswd"
# /etc/sudoers.d is 0750 root:root, so an unprivileged -f test always fails.
if sudo test -f "$SUDOERS_FILE"; then
    printfc "$GREEN" "Sudoers rule already exists."
else
    SUDOERS_TMP="${SUDOERS_FILE}.tmp"
    echo "$USER ALL=(ALL) NOPASSWD: /usr/bin/updatedb" | sudo tee "$SUDOERS_TMP" > /dev/null
    if visudo_out=$(sudo visudo -c -f "$SUDOERS_TMP" 2>&1); then
        sudo mv "$SUDOERS_TMP" "$SUDOERS_FILE"
        sudo chmod 440 "$SUDOERS_FILE"
        printfc "$GREEN" "Sudoers rule added for updatedb."
    else
        sudo rm -f "$SUDOERS_TMP"
        printfc "$RED" "Sudoers validation failed — skipping passwordless updatedb."
        [[ -n "$visudo_out" ]] && printfc "$RED" "%s" "$visudo_out"
    fi
fi

# ==============================================================================
# 10. SUDOERS pwfeedback
# ==============================================================================

printfc "$BLUE" "\n>Sudoers pwfeedback\n"

SUDOERS_PWFEEDBACK="/etc/sudoers.d/pwfeedback"
# /etc/sudoers.d is 0750 root:root, so an unprivileged -f test always fails.
if sudo test -f "$SUDOERS_PWFEEDBACK"; then
    printfc "$GREEN" "Sudoers pwfeedback already exists."
else
    SUDOERS_PWFEEDBACK_TMP="${SUDOERS_PWFEEDBACK}.tmp"
    echo 'Defaults pwfeedback' | sudo tee "$SUDOERS_PWFEEDBACK_TMP" > /dev/null
    if visudo_out=$(sudo visudo -c -f "$SUDOERS_PWFEEDBACK_TMP" 2>&1); then
        sudo mv "$SUDOERS_PWFEEDBACK_TMP" "$SUDOERS_PWFEEDBACK"
        sudo chmod 440 "$SUDOERS_PWFEEDBACK"
        printfc "$GREEN" "Sudoers pwfeedback enabled."
    else
        sudo rm -f "$SUDOERS_PWFEEDBACK_TMP"
        printfc "$RED" "Sudoers validation failed — skipping pwfeedback."
        [[ -n "$visudo_out" ]] && printfc "$RED" "%s" "$visudo_out"
    fi
fi

# ==============================================================================
# 11. PACMAN CONFIGURATION
# ==============================================================================

printfc "$BLUE" "\n>Pacman Configuration\n"

if ! grep -q "ILoveCandy" /etc/pacman.conf; then
    sudo sed -i 's/^#Color/Color/' /etc/pacman.conf
    sudo sed -i '/^Color/a ILoveCandy' /etc/pacman.conf
    printfc "$GREEN" "Color + ILoveCandy added to pacman.conf"
else
    printfc "$GREEN" "ILoveCandy already set."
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
            printfc "$RED" "Failed to clone %s." "$repo_url"
        fi
    fi
done

# ==============================================================================
# 13. THEMES
# ==============================================================================

printfc "$BLUE" "\n>Installing Themes\n"

yay -S --noconfirm --needed "${THEME_PACKAGES[@]}" \
    && printfc "$GREEN" "Theme packages installed." \
    || printfc "$RED" "Failed to install some theme packages."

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
_apply_papirus_nord || printfc "$RED" "Failed to apply Papirus Nord folder colors."

# ==============================================================================
# 14. APPLY THEME & FONT SETTINGS
# ==============================================================================

printfc "$BLUE" "\n>Applying Theme & Font Settings\n"

for entry in "${THEME_SETTINGS[@]}"; do
    IFS='|' read -r schema key value <<< "$entry"
    if [[ "$(gsettings get "$schema" "$key" 2>/dev/null)" == "'$value'" ]]; then
        continue
    fi
    gsettings set "$schema" "$key" "$value" \
        && printfc "$GREEN" "%s %s -> %s" "$schema" "$key" "$value" \
        || printfc "$RED" "Failed to set %s %s" "$schema" "$key"
done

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
    printfc "$RED" "Failed to configure the Cinnamon desktop portal backend."
fi

# Libadwaita/GTK4 apps ignore the system GTK theme by default; symlink the
# selected theme's gtk-4.0 assets into ~/.config/gtk-4.0 so they follow Nord.
GTK_THEME="$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")"
THEME_GTK4_DIR="/usr/share/themes/${GTK_THEME}/gtk-4.0"
GTK4_CONFIG_DIR="$HOME/.config/gtk-4.0"
if [[ -n "$GTK_THEME" && -d "$THEME_GTK4_DIR" ]]; then
    mkdir -p "$GTK4_CONFIG_DIR"
    for gtk4_item in gtk.css gtk-dark.css assets; do
        src="$THEME_GTK4_DIR/$gtk4_item"
        dest="$GTK4_CONFIG_DIR/$gtk4_item"
        [[ -e "$src" || -L "$src" ]] || continue
        if [[ -L "$dest" && "$(readlink -f "$dest")" == "$(readlink -f "$src")" ]]; then
            printfc "$GREEN" "GTK4 theme %s already linked." "$gtk4_item"
        elif [[ -e "$dest" && ! -L "$dest" ]]; then
            backup="$dest.bak.$(date +%s)"
            if cp -a "$dest" "$backup"; then
                printfc "$YELLOW" "Backed up existing %s to %s" "$dest" "$backup"
            else
                printfc "$RED" "Failed to back up %s, skipping." "$dest"
                continue
            fi
            if ln -sfn "$src" "$dest"; then
                printfc "$GREEN" "Linked GTK4 theme %s -> %s" "$gtk4_item" "$src"
            else
                printfc "$RED" "Failed to link GTK4 theme %s" "$gtk4_item"
            fi
        elif ln -sfn "$src" "$dest"; then
            printfc "$GREEN" "Linked GTK4 theme %s -> %s" "$gtk4_item" "$src"
        else
            printfc "$RED" "Failed to link GTK4 theme %s" "$gtk4_item"
        fi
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

printfc "$GREEN" "Setup complete."
printfc "$YELLOW" "Restart your shell: source ~/.bashrc"
