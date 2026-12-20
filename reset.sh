#!/bin/bash

# ==============================================================================
# ARCH DOTFILES RESET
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

if [[ "$EUID" -eq 0 ]]; then
    printfc "$RED" "Do not run this script as root."
    exit 1
fi

# ==============================================================================
# START
# ==============================================================================

printfc "$CYAN" "\n┌───────────────────────┐"
printfc "$CYAN" "│  Arch Dotfiles Reset  │"
printfc "$CYAN" "└───────────────────────┘"
printfc "$YELLOW" "This will UNDO everything setup.sh configured."
printfc -n "$YELLOW" "Are you sure you want to reset? [y/N]: "
read -r confirm
[[ "$confirm" =~ ^[Yy]$ ]] || { printfc "$YELLOW" "\nAborted."; exit 0; }

sudo -v || { printfc "$RED" "Sudo authentication failed."; exit 1; }
printfc "$GREEN" "Sudo authenticated."

# ==============================================================================
# 1. ENVIRONMENT VARIABLE
# ==============================================================================

printfc "$BLUE" "\n>Environment Variable\n"

if [[ -f "/etc/profile.d/arch-config.sh" ]]; then
    sudo rm -f /etc/profile.d/arch-config.sh
    printfc "$GREEN" "Removed ARCH_CONFIG_PATH (/etc/profile.d/arch-config.sh)"
else
    printfc "$YELLOW" "ARCH_CONFIG_PATH file not found, skipping."
fi

# ==============================================================================
# 1b. SYSTEMD-RESOLVED
# ==============================================================================

# Only undone when setup.sh replaced /etc/resolv.conf, so a resolver that was
# already in use before setup is left alone.
printfc "$BLUE" "\n>systemd-resolved\n"

RESOLV_CONF="/etc/resolv.conf"
if [[ -f "$RESOLV_CONF.arch-config.bak" ]]; then
    if sudo mv -f "$RESOLV_CONF.arch-config.bak" "$RESOLV_CONF"; then
        printfc "$GREEN" "Restored original /etc/resolv.conf"
    else
        printfc "$RED" "Failed to restore /etc/resolv.conf"
    fi
    if sudo systemctl disable --now systemd-resolved &>/dev/null; then
        printfc "$GREEN" "Disabled systemd-resolved."
    else
        printfc "$RED" "Failed to disable systemd-resolved."
    fi
else
    printfc "$YELLOW" "/etc/resolv.conf not replaced by setup, leaving systemd-resolved as is."
fi

# ==============================================================================
# 2. HOME FILES
# ==============================================================================

printfc "$BLUE" "\n>Removing Home Files\n"

_home_file_action() {
    local src="$1" target="$2"
    if [[ -L "$target" ]]; then
        rm "$target"
        printfc "$GREEN" "Removed symlink: %s" "${target/#$HOME/\~}"

        local backups=("$target".bak.*)
        if [[ -e "${backups[0]}" ]]; then
            local latest="${backups[-1]}"
            mv "$latest" "$target"
            printfc "$GREEN" "Restored backup: %s" "${target/#$HOME/\~}"
            if [[ ${#backups[@]} -gt 1 ]]; then
                printfc "$YELLOW" "%s older backup(s) of %s remain, not auto-restored" "$(( ${#backups[@]} - 1 ))" "${target/#$HOME/\~}"
            fi
        fi
    else
        printfc "$YELLOW" "Not a symlink, skipping: %s" "${target/#$HOME/\~}"
    fi
}
_each_home_file

# ==============================================================================
# 3. TOOLS
# ==============================================================================

printfc "$BLUE" "\n>Removing Tools\n"

_tool_file_action() {
    local name="$1" src="$2"
    if [[ -L "/usr/local/bin/$name" ]]; then
        sudo rm -f "/usr/local/bin/$name"
        printfc "$GREEN" "Removed %s from /usr/local/bin." "$name"
    else
        printfc "$YELLOW" "%s symlink not found, skipping." "$name"
    fi
}
_each_tool_file

# ==============================================================================
# 4. ETC FILES
# ==============================================================================

printfc "$BLUE" "\n>Removing Etc Files\n"

_etc_file_action() {
    local src="$1" dest="$2"
    if [[ -f "$dest" ]]; then
        sudo rm -f "$dest"
        printfc "$GREEN" "Removed policy: %s" "$dest"
    else
        printfc "$YELLOW" "Policy not found, skipping: %s" "$dest"
    fi
}
_each_etc_file

# ==============================================================================
# 4b. RESTORE CONFIG MERGES
# ==============================================================================

printfc "$BLUE" "\n>Restoring App Config Keys\n"

while IFS='|' read -r name path status; do
    case "$status" in
        restored) printfc "$GREEN" "Restored original: %s" "${path/#$HOME/\~}" ;;
        none)     printfc "$YELLOW" "No backup, left as is: %s" "${path/#$HOME/\~}" ;;
        *)        printfc "$RED" "Failed to restore %s: %s" "$name" "${path/#$HOME/\~}" ;;
    esac
done < <(_restore_config_merges)

# ==============================================================================
# 4c. RESTORE T3 CODE NORD THEME
# ==============================================================================

printfc "$BLUE" "\n>T3 Code Nord Theme\n"

_t3_theme_set_paths "$DOTDIR" "$HOME"
IFS='|' read -r name path status < <(_restore_t3_theme)
case "$status" in
    restored) printfc "$GREEN" "Restored %s: %s" "$name" "${path/#$HOME/\~}" ;;
    none)     printfc "$YELLOW" "No theme backup, left as is: %s" "${path/#$HOME/\~}" ;;
    *)        printfc "$RED" "Failed to restore %s: %s" "$name" "$status" ;;
esac

# ==============================================================================
# 5. REMOVE SUDOERS RULE
# ==============================================================================

printfc "$BLUE" "\n>Passwordless updatedb\n"

SUDOERS_FILE="/etc/sudoers.d/updatedb-nopasswd"
# /etc/sudoers.d is 0750 root:root, so an unprivileged -f test always fails.
if sudo test -f "$SUDOERS_FILE"; then
    sudo rm -f "$SUDOERS_FILE"
    printfc "$GREEN" "Removed sudoers rule."
else
    printfc "$YELLOW" "Sudoers rule not found, skipping."
fi

# ==============================================================================
# 6. REMOVE SUDOERS pwfeedback
# ==============================================================================

printfc "$BLUE" "\n>Sudoers pwfeedback\n"

SUDOERS_PWFEEDBACK="/etc/sudoers.d/pwfeedback"
# /etc/sudoers.d is 0750 root:root, so an unprivileged -f test always fails.
if sudo test -f "$SUDOERS_PWFEEDBACK"; then
    sudo rm -f "$SUDOERS_PWFEEDBACK"
    printfc "$GREEN" "Removed sudoers pwfeedback."
else
    printfc "$YELLOW" "Sudoers pwfeedback not found, skipping."
fi

# ==============================================================================
# 7. REMOVE PACMAN CANDY
# ==============================================================================

printfc "$BLUE" "\n>Pacman Config\n"

if grep -q "ILoveCandy" /etc/pacman.conf; then
    sudo sed -i '/^ILoveCandy/d' /etc/pacman.conf
    printfc "$GREEN" "ILoveCandy removed from pacman.conf"
else
    printfc "$YELLOW" "ILoveCandy not found, skipping."
fi

# ==============================================================================
# 8. STOP AND REMOVE wgm
# ==============================================================================

printfc "$BLUE" "\n>wgm / WARP\n"

source "$DOTDIR/helpers/wgm-helper.sh"
_wgm_set_paths "$HOME"
WGM_BACKUP="$BACKUP_ROOT"

active=$(_get_active_tunnel)

if [[ -n "$active" ]]; then
    if sudo systemctl disable --now "wg-quick@$active"; then
        printfc "$GREEN" "Stopped tunnel: %s" "$active"
        sudo rm -f "$WG_DIR/$active.conf"
    else
        printfc "$RED" "Failed to stop tunnel: %s" "$active"
    fi
else
    printfc "$YELLOW" "No active tunnel found, skipping."
fi

if sudo test -d "$CONFIGS_DIR"; then
    shopt -s nullglob
    confs=("$CONFIGS_DIR"/*.conf)
    shopt -u nullglob
    if [[ ${#confs[@]} -gt 0 ]]; then
        sudo mkdir -p "$WGM_BACKUP"
        for conf in "${confs[@]}"; do
            if sudo cp "$conf" "$WGM_BACKUP/"; then
                printfc "$GREEN" "Backed up: %s" "$(basename "$conf")"
            else
                printfc "$RED" "Failed to back up: %s" "$(basename "$conf")"
            fi
        done
        sudo chown -R "$USER:$USER" "$WGM_BACKUP"
        printfc "$GREEN" "User configs backed up to %s" "$WGM_BACKUP"
    fi
fi

if sudo test -d "$WGM_ROOT"; then
    sudo rm -rf "$WGM_ROOT"
    printfc "$GREEN" "Removed %s" "${WGM_ROOT/#$HOME/\~}"
else
    printfc "$YELLOW" "WGM config dir not found, skipping."
fi

# ==============================================================================
# 9. REMOVE wpm TUNNELS
# ==============================================================================

printfc "$BLUE" "\n>wpm\n"

shopt -s nullglob
services=(/etc/systemd/system/*-wpm.service)
shopt -u nullglob
wpm_kept=false
if [[ ${#services[@]} -gt 0 ]]; then
    printfc -n "$YELLOW" "Found ${#services[@]} wpm tunnel(s). Stop and remove them? [y/N]: "
    read -r confirm
    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        echo ""
        source "$DOTDIR/helpers/wpm-helper.sh"
        _wpm_set_paths "$HOME"
        BACKUP_DIR="$BACKUP_ROOT"
        if [[ -d "$CONF_DIR" ]]; then
            CONFS=$(sudo find "$CONF_DIR" -maxdepth 1 -name "*.conf" 2>/dev/null)
            if [[ -n "$CONFS" ]]; then
                mkdir -p "$BACKUP_DIR"
                if sudo cp "$CONF_DIR"/*.conf "$BACKUP_DIR/"; then
                    sudo chmod 644 "$BACKUP_DIR/"*.conf
                    sudo chown "$USER:$USER" "$BACKUP_DIR/"*.conf
                    printfc "$GREEN" "Configs backed up to %s" "$BACKUP_DIR"
                else
                    printfc "$RED" "Failed to back up wpm configs."
                fi
            fi
        fi
        for service in "${services[@]}"; do
            NAME=$(basename "$service" .service)
            if sudo systemctl stop "$NAME"; then
                printfc "$GREEN" "Removed tunnel: %s" "$NAME"
            else
                printfc "$RED" "Failed to stop %s, skipping removal." "$NAME"
                continue
            fi
            sudo systemctl disable "$NAME" &>/dev/null
            sudo rm -f "$service"
        done
        sudo rm -rf "$CONF_DIR"
        sudo systemctl daemon-reload
        printfc "$GREEN" "All tunnels removed."
    else
        wpm_kept=true
        printfc "$YELLOW" "Skipping tunnel removal."
    fi
else
    printfc "$YELLOW" "No wpm tunnels found, skipping."
fi

# ==============================================================================
# 10. REMOVE CHAOTIC-AUR
# ==============================================================================

printfc "$BLUE" "\n>Chaotic-AUR\n"

if grep -q "\[chaotic-aur\]" /etc/pacman.conf; then
    if sudo sed -i '/\[chaotic-aur\]/,/Include.*chaotic-mirrorlist/d' /etc/pacman.conf && ! grep -q "\[chaotic-aur\]" /etc/pacman.conf; then
        sudo pacman -Rns --noconfirm chaotic-keyring chaotic-mirrorlist
        sudo pacman -Syy
        printfc "$GREEN" "Chaotic-AUR removed."
    else
        printfc "$RED" "Failed to remove [chaotic-aur] from pacman.conf, package removal skipped."
    fi
else
    printfc "$YELLOW" "Chaotic-AUR not configured, skipping."
fi

# ==============================================================================
# 11. REMOVE CLONED REPOS
# ==============================================================================

printfc "$BLUE" "\n>Cloned Repos\n"

for entry in "${CLONE_REPOS[@]}"; do
    IFS='|' read -r repo_url repo_dest _ <<< "$entry"
    repo_path="${repo_dest/#\~/$HOME}"
    repo_name="${repo_url##*/}"
    repo_name="${repo_name%.git}"
    repo_path="$repo_path/$repo_name"

    if [[ -d "$repo_path" ]]; then
        printfc -n "$YELLOW" "Remove %s (%s)? [y/N]: " "$repo_name" "${repo_path/#$HOME/\~}"
        read -r confirm
        if [[ "$confirm" =~ ^[Yy]$ ]]; then
            rm -rf "$repo_path"
            printfc "$GREEN" "Removed %s." "$repo_name"
        else
            printfc "$YELLOW" "Skipping removal of %s." "$repo_name"
        fi
    else
        printfc "$YELLOW" "%s not found, skipping." "$repo_name"
    fi
done

# ==============================================================================
# 12. RESTORE THEME & FONT DEFAULTS
# ==============================================================================

printfc "$BLUE" "\n>Restoring Theme & Font Defaults\n"

for entry in "${THEME_SETTINGS[@]}"; do
    IFS='|' read -r schema key _ <<< "$entry"
    gsettings reset "$schema" "$key" \
        && printfc "$GREEN" "Reset %s %s" "$schema" "$key" \
        || printfc "$RED" "Failed to reset %s %s" "$schema" "$key"
done

# Remove GTK4/libadwaita theme links only if they point to the configured theme.
GTK_THEME=""
for entry in "${THEME_SETTINGS[@]}"; do
    IFS='|' read -r schema key value <<< "$entry"
    if [[ "$schema" == "org.gnome.desktop.interface" && "$key" == "gtk-theme" ]]; then
        GTK_THEME="$value"
        break
    fi
done
THEME_GTK4_DIR="/usr/share/themes/${GTK_THEME}/gtk-4.0"
GTK4_CONFIG_DIR="$HOME/.config/gtk-4.0"
if [[ -n "$GTK_THEME" && -d "$THEME_GTK4_DIR" ]]; then
    for gtk4_item in gtk.css gtk-dark.css assets; do
        src="$THEME_GTK4_DIR/$gtk4_item"
        dest="$GTK4_CONFIG_DIR/$gtk4_item"
        if [[ -L "$dest" && "$(readlink -f "$dest")" == "$(readlink -f "$src")" ]]; then
            rm -f "$dest"
            printfc "$GREEN" "Removed GTK4 theme link: %s" "$dest"
        fi
    done
fi

# ==============================================================================
# 13. OPTIONAL PACKAGE REMOVAL
# ==============================================================================

printfc "$BLUE" "\n>Optional: Package Removal\n"

printfc "$YELLOW" "Packages installed by setup.sh — remove manually if you no longer use them:"
for pkg in "${DEPENDENCIES[@]}"; do
    if [[ "$pkg" == "wireproxy" && "$wpm_kept" == true ]]; then
        printfc "$YELLOW" "  %s (still running wpm tunnel service(s) you chose to keep — removing it will break them)" "$pkg"
    else
        printfc "$YELLOW" "  %s" "$pkg"
    fi
done
for pkg in "${THEME_PACKAGES[@]}"; do
    printfc "$YELLOW" "  %s" "$pkg"
done

# ==============================================================================
# DONE
# ==============================================================================

printfc "$GREEN" "Reset complete. Open a new terminal session."
printfc "$YELLOW" "Your dotfiles repository remains intact."
