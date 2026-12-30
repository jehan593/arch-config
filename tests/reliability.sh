#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
DOTDIR=$PWD
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" ARCH_CONFIG_PATH="$PWD"
export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
source helpers/repo-list.sh
source helpers/wpm-helper.sh
source helpers/wgm-helper.sh
source helpers/tunnel-backup.sh
source helpers/run-status.sh
source helpers/config-merge.sh
source helpers/t3-theme-helper.sh
source helpers/printer.sh
source helpers/colors-standard.sh
source helpers/colors-nord.sh

# Real local clones, no GitHub or credentials.
origin="$tmp/origin"
repo="$tmp/clone"
git init -q "$origin"
echo file > "$origin/file"
git -C "$origin" add file
git -C "$origin" -c user.name=test -c user.email=test@example.org commit -qm init
git clone -q "$origin" "$repo"
_repo_removal_check "$repo" "$origin"
if _repo_removal_check "$repo" wrong; then exit 1; fi
touch "$repo/untracked"
if _repo_removal_check "$repo" "$origin"; then exit 1; fi
rm "$repo/untracked"
echo edit >> "$repo/file"
if _repo_removal_check "$repo" "$origin"; then exit 1; fi
git -C "$repo" stash -q
if _repo_removal_check "$repo" "$origin"; then exit 1; fi
git -C "$repo" stash pop -q
git -C "$repo" -c user.name=test -c user.email=test@example.org commit -qam edit
if _repo_removal_check "$repo" "$origin"; then exit 1; fi

# Run only individual definitions. Never launch the real installer or reset.
source <(sed -n '/^_reset_wgm() {/,/^}/p' reset.sh)
sudo() { "$@"; }
systemctl() { [[ $1 != "$fail_at" ]]; }
fail_at=disable
owner=$(id -un)
_wpm_set_paths "$tmp"
mkdir -p "$CONF_DIR"
unit="$tmp/test-wpm.service"
conf="$CONF_DIR/test.conf"
echo test > "$conf"
echo "ExecStart=/usr/bin/wireproxy -c $conf" > "$unit"
if _wpm_remove_tunnel "$unit" "$owner"; then exit 1; fi
[[ -f $unit && -f $conf ]]
fail_at=none
cmp() { return 1; }
if _wpm_remove_tunnel "$unit" "$owner"; then exit 1; fi
[[ -f $unit && -f $conf ]]
unset -f cmp
backup=$(_wpm_remove_tunnel "$unit" "$owner")
[[ ! -e $unit && ! -e $conf && $(< "$backup") == test && $(stat -c %a "$backup") == 600 ]]
[[ $(find "$BACKUP_ROOT" -type f | wc -l) == 2 ]]
_wgm_set_paths "$tmp"
WG_DIR="$tmp/wg"
mkdir -p "$WARP_DIR" "$CONFIGS_DIR" "$WG_DIR"
echo account > "$WARP_DIR/wgcf-account.toml"
echo warp > "$WARP_CONF"
echo tunnel > "$CONFIGS_DIR/test.conf"
cp "$CONFIGS_DIR/test.conf" "$WG_DIR/test.conf"
fail_at=disable
if _reset_wgm >/dev/null; then exit 1; fi
[[ -f $WARP_CONF && -f $CONFIGS_DIR/test.conf && -f $WG_DIR/test.conf ]]
fail_at=none
_reset_wgm >/dev/null
[[ ! -e $WGM_ROOT && ! -e $WG_DIR/test.conf ]]
grep -qx account "$BACKUP_ROOT"/*/wgcf-account.toml

_record_failure "Error in %s" example >/dev/null
if _finish_run Setup > "$tmp/log"; then exit 1; fi
grep -q 'Error in example' "$tmp/log"

# Setup reruns and T3 reset preserve independent application settings.
_set_config_merges > "$tmp/results"
[[ $(grep -c '|changed$' "$tmp/results") == 7 ]]
_set_config_merges > "$tmp/results"
[[ $(grep -c '|unchanged$' "$tmp/results") == 7 ]]
_t3_theme_set_paths "$DOTDIR" "$HOME"
echo '{"defaultTheme":"old","keep":1}' > "$T3_THEME_SETTINGS.ai-bak"
printf '{"defaultTheme":"%s","keep":2}\n' "$_T3_THEME_ID" > "$T3_THEME_SETTINGS"
_restore_t3_theme > "$tmp/theme"
jq -e '.keep == 2 and .defaultTheme == "old"' "$T3_THEME_SETTINGS" >/dev/null

source <(sed -n '/^_init_starship() {/,/^}/p; /^_show_betterfox() {/,/^}/p; /^_git_behind_status() {/,/^}/p; /^_print_pkg_updates() {/,/^}/p; /^cup() {/,/^}/p; /^uprep() {/,/^}/p; /^upp() {/,/^}/p; /^upall() {/,/^}/p' home/.bashrc)
mkdir "$tmp/bin"
export PATH="$tmp/bin:$PATH" XDG_CACHE_HOME="$tmp/cache"
cat > "$tmp/bin/starship" <<'MOCK'
#!/bin/bash
[[ $* == 'init bash --print-full-init' ]] || exit 1
echo called >> "$HOME/calls"
echo 'prompt_loaded=yes'
MOCK
chmod +x "$tmp/bin/starship"
_init_starship
unset prompt_loaded
_init_starship
[[ $prompt_loaded == yes && $(wc -l < "$tmp/calls") == 1 ]]

# No package manager, network or privilege changes.
sudo() { [[ $* == "pacman -Syu --noconfirm" ]]; }
yay() { echo "AUR failure" >&2; return 1; }
if upp >/dev/null 2>&1; then exit 1; fi
checkupdates() { return 2; }
if _print_pkg_updates "$tmp" >/dev/null; then exit 1; fi
yay() { return 1; }
_print_pkg_updates "$tmp"
[[ $PKG_UPDATE_COUNT == 0 ]]
checkupdates() { echo "demo 1 -> 2"; }
pacman() { echo "extra demo"; }
_print_pkg_updates "$tmp" > "$tmp/log"
[[ $PKG_UPDATE_COUNT == 1 ]]
CLONE_REPOS=("$tmp/clone|$tmp")
git() { return 1; }
if uprep > "$tmp/log"; then exit 1; fi
if grep -q "All repos up to date" "$tmp/log"; then exit 1; fi
python3() { echo "error|offline"; return 1; }
if cup > "$tmp/log"; then exit 1; fi
grep -q 'offline' "$tmp/log"
upp() { return 1; }
upf() { return 1; }
uprep() { echo repositories; }
upc() { echo config; }
if upall > "$tmp/log"; then exit 1; fi
grep -q repositories "$tmp/log"
grep -q config "$tmp/log"
grep -q 'upp upf' "$tmp/log"
echo "Reliability tests passed"
