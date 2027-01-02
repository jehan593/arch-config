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

# Exercise the real pickers with a scripted selection and no package changes.
(
    source <(sed -n '/^_refresh_pkg_list() (/,/^)/p; /^inst() {/,/^}/p; /^_pkg_list() {/,/^}/p; /^uinst() {/,/^}/p; /^_update_mirrors() (/,/^)/p' home/.bashrc)
    _record_history() { :; }
    sudo() { "$@"; }
    fzf() { cat > "$tmp/options"; head -n1 "$tmp/options"; }
    pacman() {
        case $1 in
            -Sl) printf 'core a 2 [installed: 1]\ncore b 1 [installed]\nextra c 1\n' ;;
            -Qeq) if [[ $explicit == yes ]]; then printf 'a\nd\n'; fi ;;
            -Qm) echo 'd 1' ;;
            -Rns) echo "$*" > "$tmp/removed"; return 7 ;;
            -Syyu) [[ $sync == yes ]] ;;
            *) return 1 ;;
        esac
    }
    yay() {
        case $1 in
            -Sl) printf '%s' "$listing"; return "$refresh_rc" ;;
            -S) echo "$*" > "$tmp/installed"; return 6 ;;
            *) return 1 ;;
        esac
    }
    explicit=yes
    [[ $(_pkg_list) == $'* core/a\n  core/b\n* aur/d' ]]
    explicit=no
    [[ $(_pkg_list) == $'  core/a\n  core/b\n  aur/d' ]]
    explicit=yes refresh_rc=0 listing='core a 1'
    for arg in direct ''; do
        rc=0
        inst ${arg:+"$arg"} || rc=$?
        [[ $rc == 6 ]]
        rc=0
        uinst ${arg:+"$arg"} || rc=$?
        [[ $rc == 7 ]]
        if [[ -n $arg ]]; then
            [[ $(< "$tmp/installed") == '-S direct' && $(< "$tmp/removed") == '-Rns direct' ]]
        else
            [[ $(< "$tmp/installed") == '-S --noconfirm a' && $(< "$tmp/removed") == '-Rns a' ]]
        fi
    done
    cache="$HOME/.config/arch-config-files/inst/pkg-list.cache"
    [[ $(< "$cache") == core/a ]]
    refresh_rc=1
    listing='aur partial 1'
    if inst -refresh; then exit 1; fi
    [[ $(< "$cache") == core/a ]]
    refresh_rc=0
    for listing in '' 'malformed'; do
        if inst -refresh; then exit 1; fi
        [[ $(< "$cache") == core/a ]]
    done
    mirrors="$tmp/mirrorlist"
    echo original > "$mirrors"
    reflector() { echo "$output" > "${!#}"; return "$reflector_rc"; }
    output='Server = https://example.org/$repo/os/$arch'
    sync=yes reflector_rc=1
    if _update_mirrors "$mirrors"; then exit 1; fi
    reflector_rc=0
    if output='# no servers' _update_mirrors "$mirrors"; then exit 1; fi
    [[ $(< "$mirrors") == original ]]
    if sync=no _update_mirrors "$mirrors"; then exit 1; fi
    [[ $(< "$mirrors") == original ]]
    _update_mirrors "$mirrors"
    [[ $(< "$mirrors") == "$output" && $(< "$mirrors.bak") == original ]]
) >/dev/null

# Use disposable profiles and fake service state, never the real WGM entry point.
(
    source <(sed -n '/^_ensure_dirs() {/,/^}/p; /^wgm_on() {/,/^}/p; /^wgm_off() {/,/^}/p' tools/wgm.sh)
    _wgm_set_paths "$tmp/wgm"
    WG_DIR="$tmp/etc-wg"
    mkdir -p "$WG_DIR" "$CONFIGS_DIR"
    profile="$CONFIGS_DIR/demo.conf"
    dest="$WG_DIR/demo.conf"
    _pick_config() { echo "demo|$CONFIGS_DIR/demo.conf|0"; }
    wg() { echo "$interfaces"; }
    sleep() { :; }
    journalctl() { echo timeout; }
    systemctl() {
        case $1 in
            is-active) [[ $unit_active == yes ]] ;;
            enable) interfaces=$activation; unit_active=yes ;;
            disable) interfaces=''; unit_active=no ;;
            reset-failed) : ;;
            *) return 1 ;;
        esac
    }
    resolvectl() { :; }
    _wgm_resolved_ensure() { [[ $resolver == yes ]]; }
    resolver=no
    printf '[Interface]\nDNS = 1.1.1.1, ::1\nPostUp = custom\n' > "$profile"
    cp "$profile" "$tmp/original"
    if _wgm_dns_to_resolved "$profile"; then exit 1; fi
    cmp "$profile" "$tmp/original"
    resolver=yes
    echo 'DNS = example.com' >> "$profile"
    if _wgm_dns_to_resolved "$profile"; then exit 1; fi
    grep -q 'DNS = example.com' "$profile"
    cp "$tmp/original" "$profile"
    _wgm_dns_to_resolved "$profile"
    grep -q '^PostUp = resolvectl dns %i 1.1.1.1 ::1;' "$profile"
    grep -qx 'PostUp = custom' "$profile"
    interfaces='' unit_active=no activation=demo
    echo unrelated > "$dest"
    if wgm_on; then exit 1; fi
    interfaces=demo unit_active=yes
    if wgm_off; then exit 1; fi
    [[ $interfaces == demo && $(< "$dest") == unrelated ]]
    rm "$dest"
    interfaces='' unit_active=no activation=demo2
    ln -s "$profile" "$dest"
    if wgm_on; then exit 1; fi
    [[ -L $dest && $unit_active == no ]]
    rm "$dest"
    if wgm_on; then exit 1; fi
    [[ ! -e $dest && $unit_active == no ]]
    activation=demo
    wgm_on
    [[ $(stat -c %a "$dest") == 600 ]]
    interfaces='demo other'
    if wgm_off; then exit 1; fi
    interfaces=demo unit_active=no
    if wgm_off; then exit 1; fi
    unit_active=yes
    wgm_off
    [[ ! -e $dest && -f $profile && -z $interfaces ]]
) >/dev/null

# Exercise WPM imports with a private unit directory and no live services.
(
    units="$tmp/units"
    mkdir "$units"
    source <(sed -n '/^wpm_add() {/,/^}/ { s|/etc/systemd/system|$units|g; p; }' tools/wpm.sh)
    _wpm_set_paths "$tmp/wpm"
    BINARY_PATH=/usr/bin/wireproxy
    ss() { :; }
    systemctl() { echo "$*" >> "$tmp/services"; }
    wireproxy() { [[ $1 == --configtest && $2 == -c ]] && grep -Fxq '[Interface]' "$3"; }
    input="$tmp/input.conf"
    printf '[Interface]\n# BindAddress = ignored\n' > "$input"
    wpm_add plain "$input" 1080
    grep -Fxq 'BindAddress = 127.0.0.1:1080' "$CONF_DIR/plain.conf"
    grep -Fxq 'restart plain-wpm' "$tmp/services"
    printf ' [Socks5]\r\n BindAddress=0.0.0.0:5000\r\nUsername = example\r\n' >> "$input"
    cp "$input" "$tmp/source.conf"
    wpm_add imported "$input" 1081
    cmp "$input" "$tmp/source.conf"
    saved="$CONF_DIR/imported.conf"
    [[ $(stat -c %a "$saved") == 600 && $(grep -ic '^ *BindAddress' "$saved") == 1 ]]
    grep -Fxq 'BindAddress = 127.0.0.1:1081' "$saved"
    grep -Fxq 'Username = example' "$saved"
    : > "$tmp/services"
    if wpm_add rejected "$input" 1081; then exit 1; fi
    for extra in '[Socks5]' 'BindAddress = 127.0.0.1:1082'; do
        cp "$tmp/source.conf" "$input"
        echo "$extra" >> "$input"
        if wpm_add rejected "$input" 1082; then exit 1; fi
    done
    echo invalid > "$input"
    if wpm_add rejected "$input" 1082; then exit 1; fi
    [[ ! -e $CONF_DIR/rejected.conf && ! -e $units/rejected-wpm.service && ! -s $tmp/services ]]
) >/dev/null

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

source <(sed -n '/^_init_starship() {/,/^}/p; /^_show_betterfox() {/,/^}/p; /^_git_behind_status() {/,/^}/p; /^_print_pkg_updates() {/,/^}/p; /^cup() {/,/^}/p; /^upc() {/,/^}/p; /^uprep() {/,/^}/p; /^upp() {/,/^}/p; /^upall() {/,/^}/p' home/.bashrc)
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

(
    export GIT_ALLOW_PROTOCOL=file ARCH_CONFIG_PATH="$tmp/config"
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.org
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.org
    git clone -q "$origin" "$ARCH_CONFIG_PATH"
    repo="$HOME/my repos/origin"
    git clone -q "$origin" "$repo"
    python3() { :; }
    # Refuse an unrelated clone or tracking remote before fetching anything.
    CLONE_REPOS=("$tmp/wrong/origin.git|~/my repos")
    for step in cup uprep; do
        if "$step" > "$tmp/log"; then exit 1; fi
        grep -q 'unexpected checkout' "$tmp/log"
        [[ ! -e $repo/.git/FETCH_HEAD ]]
    done
    CLONE_REPOS=("$origin.git|~/my repos")
    ln -s "$HOME/my repos" "$HOME/linked"
    if _repo_matches "$HOME/linked/origin" "$origin"; then exit 1; fi
    branch=$(git -C "$repo" branch --show-current)
    git -C "$repo" remote add other "$origin"
    git -C "$repo" config "branch.$branch.remote" other
    if uprep > "$tmp/log"; then exit 1; fi
    grep -q 'tracking origin' "$tmp/log"
    [[ ! -e $repo/.git/FETCH_HEAD ]]
    git -C "$repo" config "branch.$branch.remote" origin

    # Non-conflicting edits survive both updates.
    echo extra > "$origin/extra"
    git -C "$origin" add extra
    git -C "$origin" commit -qm extra
    for path in "$repo" "$ARCH_CONFIG_PATH"; do echo local > "$path/file"; done
    upc > "$tmp/log" 2>&1
    grep -q reload "$tmp/log"
    uprep > "$tmp/log" 2>&1
    grep -q 'Updated origin' "$tmp/log"
    for path in "$repo" "$ARCH_CONFIG_PATH"; do
        [[ $(< "$path/file") == local && -f $path/extra ]]
    done

    # A successful Git exit can still leave an unmerged index and a stash.
    echo upstream > "$origin/file"
    git -C "$origin" commit -qam conflict
    for step in upc uprep upc uprep cup; do
        if "$step" > "$tmp/log" 2>&1; then exit 1; fi
        grep -q 'unresolved conflicts' "$tmp/log"
        if grep -Eq 'reload|Config synced|Updated origin|All repos up to date' "$tmp/log"; then exit 1; fi
    done
    for path in "$repo" "$ARCH_CONFIG_PATH"; do
        [[ -n $(git -C "$path" ls-files -u) && $(git -C "$path" show 'stash@{0}:file') == local ]]
    done
)

# A local branch with no upstream should include Git's reason.
git -C "$repo" branch --unset-upstream
diagnostic=$(LC_ALL=C _git_behind_status "$repo" clone)
[[ $diagnostic == 'clone|upstream check failed: '*upstream* ]]
CLONE_REPOS=("$origin|~/check")
git clone -q "$origin" "$HOME/check/origin"
ARCH_CONFIG_PATH="$repo"
git() {
    if [[ ${3:-} == fetch ]]; then
        echo "fatal: network unreachable https://user:secret@example.org/x" >&2
        return 1
    fi
    command git "$@"
}
if uprep > "$tmp/log"; then exit 1; fi
grep -q "fetch failed: fatal: network unreachable" "$tmp/log"
if grep -q secret "$tmp/log"; then exit 1; fi
if grep -q "All repos up to date" "$tmp/log"; then exit 1; fi
python3() { echo "error|offline"; return 1; }
if cup > "$tmp/log"; then exit 1; fi
grep -q 'network unreachable' "$tmp/log"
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
