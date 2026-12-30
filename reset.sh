#!/bin/bash

# ==============================================================================
# ARCH DOTFILES RESET
# ==============================================================================

DOTDIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"

source "$DOTDIR/helpers/colors-standard.sh"
source "$DOTDIR/helpers/printer.sh"
source "$DOTDIR/helpers/run-status.sh"
source "$DOTDIR/helpers/pkg-list.sh"
source "$DOTDIR/helpers/theme-settings.sh"
source "$DOTDIR/helpers/repo-list.sh"
source "$DOTDIR/helpers/link-helpers.sh"
source "$DOTDIR/helpers/config-merge.sh"
source "$DOTDIR/helpers/t3-theme-helper.sh"
source "$DOTDIR/helpers/tunnel-backup.sh"

if [[ "$EUID" -eq 0 ]]; then
    _record_failure "Do not run this script as root."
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

sudo -v || { _record_failure "Sudo authentication failed."; exit 1; }
printfc "$GREEN" "Sudo authenticated."

# ==============================================================================
# 1. ENVIRONMENT VARIABLE
# ==============================================================================

printfc "$BLUE" "\n>Environment Variable\n"

if [[ -f "/etc/profile.d/arch-config.sh" ]]; then
    sudo rm -f /etc/profile.d/arch-config.sh &&
        printfc "$GREEN" "Removed ARCH_CONFIG_PATH (/etc/profile.d/arch-config.sh)" || _record_failure "Failed to update %s" /etc/profile.d/arch-config.sh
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
        sudo systemctl disable --now systemd-resolved || _record_failure "Failed to disable systemd-resolved."
    else
        _record_failure "Failed to restore /etc/resolv.conf"
    fi
else
    printfc "$YELLOW" "/etc/resolv.conf not replaced by setup, leaving systemd-resolved as is."
fi

# ==============================================================================
# 1c. NETWORKMANAGER WI-FI DEFAULT
# ==============================================================================

if [[ -f /etc/NetworkManager/conf.d/90-arch-config-wifi.conf ]]; then
    if ! sudo rm -f /etc/NetworkManager/conf.d/90-arch-config-wifi.conf; then
        _record_failure "Failed to remove Wi-Fi defaults"
    elif command -v nmcli &>/dev/null; then
        sudo nmcli general reload conf || _record_failure "Failed to reload NetworkManager"
    fi
fi

# ==============================================================================
# 2. HOME FILES
# ==============================================================================

printfc "$BLUE" "\n>Removing Home Files\n"

_home_file_action() {
    _restore_managed_link "$1" "$2" || _record_failure "Failed to restore %s" "$2"
}
_remove_retired_links
_each_home_file

# ==============================================================================
# 3. TOOLS
# ==============================================================================

printfc "$BLUE" "\n>Removing Tools\n"

_tool_file_action() {
    local name="$1" src="$2"
    if [[ -L "/usr/local/bin/$name" && "/usr/local/bin/$name" -ef "$src" ]]; then
        sudo rm -f "/usr/local/bin/$name" &&
            printfc "$GREEN" "Removed %s from /usr/local/bin." "$name" ||
            _record_failure "Failed to remove tool %s" "$name"
    else
        printfc "$YELLOW" "%s symlink not found, skipping." "$name"
    fi
}
_each_tool_file

# ==============================================================================
# 4b. RESTORE CONFIG MERGES
# ==============================================================================

printfc "$BLUE" "\n>Restoring App Config Keys\n"

while IFS='|' read -r name path status; do
    case "$status" in
        merged)   printfc "$GREEN" "Restored managed settings and kept later edits: %s" "$path" ;;
        edited)   printfc "$YELLOW" "Kept edited file and backup for review: %s" "$path" ;;
        restored) printfc "$GREEN" "Restored original: %s" "${path/#$HOME/\~}" ;;
        none)     printfc "$YELLOW" "No backup, left as is: %s" "${path/#$HOME/\~}" ;;
        *)        _record_failure "Failed to restore %s: %s" "$name" "${path/#$HOME/\~}" ;;
    esac
done < <(_restore_config_merges)

# ==============================================================================
# 4c. RESTORE T3 CODE NORD THEME
# ==============================================================================

printfc "$BLUE" "\n>T3 Code Nord Theme\n"

_t3_theme_set_paths "$DOTDIR" "$HOME"
IFS='|' read -r name path status < <(_restore_t3_theme)
case "$status" in
    edited)   printfc "$YELLOW" "Keeping later theme changes: %s" "$path" ;;
    restored) printfc "$GREEN" "Restored %s: %s" "$name" "${path/#$HOME/\~}" ;;
    none)     printfc "$YELLOW" "No theme backup, left as is: %s" "${path/#$HOME/\~}" ;;
    *)        _record_failure "Failed to restore %s: %s" "$name" "$status" ;;
esac

# ==============================================================================
# 5. REMOVE SUDOERS RULE
# ==============================================================================

printfc "$BLUE" "\n>Passwordless updatedb\n"

SUDOERS_FILE="/etc/sudoers.d/updatedb-nopasswd"
# /etc/sudoers.d is 0750 root:root, so an unprivileged -f test always fails.
if sudo test -f "$SUDOERS_FILE"; then
    sudo rm -f "$SUDOERS_FILE" &&
        printfc "$GREEN" "Removed sudoers rule." || _record_failure "Failed to update %s" "$SUDOERS_FILE"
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
    sudo rm -f "$SUDOERS_PWFEEDBACK" &&
        printfc "$GREEN" "Removed sudoers pwfeedback." || _record_failure "Failed to update %s" "$SUDOERS_PWFEEDBACK"
else
    printfc "$YELLOW" "Sudoers pwfeedback not found, skipping."
fi

# ==============================================================================
# 7. REMOVE PACMAN CANDY
# ==============================================================================

printfc "$BLUE" "\n>Pacman Config\n"

if grep -q "ILoveCandy" /etc/pacman.conf; then
    sudo sed -i '/^ILoveCandy/d' /etc/pacman.conf &&
        printfc "$GREEN" "ILoveCandy removed from pacman.conf" || _record_failure "Failed to update %s" /etc/pacman.conf
else
    printfc "$YELLOW" "ILoveCandy not found, skipping."
fi

marker="$HOME/.config/arch-config-files/pkgstats.timer"
if [[ -f "$marker" ]]; then
    sudo systemctl enable --now pkgstats.timer && rm -f "$marker" \
        || _record_failure "Failed to restore pkgstats.timer."
fi

# ==============================================================================
# 8. STOP AND REMOVE wgm
# ==============================================================================

printfc "$BLUE" "\n>wgm / WARP\n"

source "$DOTDIR/helpers/wgm-helper.sh"
_wgm_set_paths "$HOME"
_reset_wgm() {
    local conf backup dir i listing pid
    [[ ! -L $WGM_ROOT && ! -L $CONFIGS_DIR && ! -L $WARP_DIR ]] || return 1
    [[ -d $WGM_ROOT ]] || return 0
    # Use a NUL-delimited list and check find's exit status before removing anything.
    local -a files=() backups=()
    exec {listing}< <(sudo find "$WGM_ROOT" -mindepth 2 -maxdepth 2 -type f \
        \( -path "$CONFIGS_DIR/*.conf" -o -path "$WARP_DIR/*" \) -print0)
    pid=$!
    mapfile -d '' -t files <&"$listing"
    exec {listing}<&-
    wait "$pid" || return 1
    for conf in "${files[@]}"; do
        backup=$(_tunnel_backup "$conf" "$BACKUP_ROOT" "$USER") || return 1
        backups+=("$backup")
        printfc "$GREEN" "Backed up %s" "$backup"
    done
    for i in "${!files[@]}"; do
        conf=${files[i]}
        if [[ $conf == "$WARP_CONF" || $conf == "$CONFIGS_DIR/"*.conf ]]; then
            _wgm_remove_instance "$conf" || return 1
        fi
    done
    for i in "${!files[@]}"; do
        sudo cmp -s -- "${files[i]}" "${backups[i]}" &&
            sudo rm -- "${files[i]}" || return 1
    done
    for dir in "$CONFIGS_DIR" "$WARP_DIR" "$WGM_ROOT"; do
        if sudo test -d "$dir"; then
            sudo rmdir --ignore-fail-on-non-empty -- "$dir" || return 1
        fi
    done
}
_reset_wgm || _record_failure "Could not back up or remove WGM data. Check remaining files and services."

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
        for service in "${services[@]}"; do
            if backup=$(_wpm_remove_tunnel "$service" "$USER"); then
                [[ -z $backup ]] || printfc "$GREEN" "Backed up %s" "$backup"
                printfc "$GREEN" "Removed %s" "${service##*/}"
            else
                wpm_kept=true
                _record_failure "Could not remove %s. Check backups and service state." "$service"
            fi
        done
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
        sudo pacman -Rns --noconfirm chaotic-keyring chaotic-mirrorlist &&
            sudo pacman -Syy && printfc "$GREEN" "Chaotic-AUR removed." ||
            _record_failure "Failed to remove Chaotic-AUR packages or refresh pacman"
    else
        _record_failure "Failed to remove [chaotic-aur] from pacman.conf, package removal skipped."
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
        if ! _repo_removal_check "$repo_path" "$repo_url"; then
            printfc "$YELLOW" "Keeping %s (local work or unable to verify clone)." "$repo_path"
            continue
        fi
        printfc -n "$YELLOW" "Remove %s (%s)? [y/N]: " "$repo_name" "${repo_path/#$HOME/\~}"
        read -r confirm
        if [[ "$confirm" =~ ^[Yy]$ ]]; then
            if ! _repo_removal_check "$repo_path" "$repo_url"; then
                printfc "$YELLOW" "Keeping %s (clone changed)." "$repo_path"
            elif rm -rf -- "$repo_path"; then
                printfc "$GREEN" "Removed %s." "$repo_name"
            else
                _record_failure "Could not remove %s" "$repo_path"
            fi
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
        || _record_failure "Failed to reset %s %s" "$schema" "$key"
done

python3 "$DOTDIR/helpers/qt-theme.py" reset || _record_failure "Failed to restore Qt theme settings."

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
if [[ -n "$GTK_THEME" ]]; then
    for gtk4_item in gtk.css gtk-dark.css assets; do
        src="$THEME_GTK4_DIR/$gtk4_item"
        dest="$GTK4_CONFIG_DIR/$gtk4_item"
        _restore_managed_link "$src" "$dest" || _record_failure "Failed to restore GTK4 link: %s" "$dest"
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

_finish_run Reset || exit 1
printfc "$GREEN" "Reset complete. Open a new terminal session."
printfc "$YELLOW" "Your dotfiles repository remains intact."
