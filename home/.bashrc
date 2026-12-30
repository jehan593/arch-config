# Core Setup & Environment
# Read by the T3 Code desktop app from the login shell, so it must sit above the early return below.
export T3CODE_TELEMETRY_ENABLED=false
[[ $- != *i* ]] && return

if [[ "$(tty)" == /dev/tty* ]]; then
    export EDITOR='nvim'
    export PATH="$HOME/.local/bin:$PATH"
    PS1='\u@\h:\w\$ '
    return
fi

if [[ -z "$ARCH_CONFIG_PATH" && -f /etc/profile.d/arch-config.sh ]]; then
    source /etc/profile.d/arch-config.sh
fi

source "$ARCH_CONFIG_PATH/helpers/colors-nord.sh"
source "$ARCH_CONFIG_PATH/helpers/printer.sh"
source "$ARCH_CONFIG_PATH/helpers/dep-checker.sh"
source "$ARCH_CONFIG_PATH/helpers/repo-list.sh"

missing_deps=$(_test_dependencies fzf yay git curl xclip checkupdates paccache reflector xdg-open)
if [[ -n "$missing_deps" ]]; then
    for dep in $missing_deps; do
        printfc "$NORD_RED" "Missing dependency: %s" "$dep"
    done
    PS1='[\u@\h \W]\$ '
    return
fi

export EDITOR='nvim'
export MANROFFOPT="-c"
export TERM=xterm-256color
export HISTSIZE=-1
export HISTFILESIZE=-1
export PATH="$HOME/.local/bin:$PATH"
export HISTCONTROL=ignoredups:erasedups
shopt -s histappend

export FZF_DEFAULT_OPTS="
    --exact
    --cycle
    --layout=reverse
    --border=rounded
    --color=fg:#d8dee9,bg:#2e3440,hl:#81a1c1,fg+:#eceff4,bg+:#3b4252,hl+:#88c0d0,border:#88c0d0
    --bind=ctrl-p:toggle-preview
    --bind=ctrl-a:toggle-all
"

_init_starship() {
    local bin cache tmp init version header
    bin=$(type -P starship) || return 1
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/arch-config/starship.bash"
    version=$(stat -Lc '%d:%i:%Z:%s' "$bin") || return 1
    if [[ -s $cache && ! -L $cache && -O $cache ]] &&
        IFS= read -r header < "$cache" && [[ $header == "# $version" ]]; then
        source "$cache" && return 0
    fi
    init=$("$bin" init bash --print-full-init) && [[ -n $init ]] || return 1
    if mkdir -p "${cache%/*}" && tmp=$(mktemp "$cache.XXXXXX"); then
        printf '# %s\n%s\n' "$version" "$init" > "$tmp" && mv -fT "$tmp" "$cache" || rm -f "$tmp"
    fi
    eval "$init"
}
_init_starship || PS1='[\u@\h \W]\$ '
command -v zoxide &>/dev/null && eval "$(zoxide init bash)"

fzf_history() {
    local histfile="${HISTFILE:-$HOME/.bash_history}"
    history -a
    local output
    output=$(tac "$histfile" | grep -v '^#[0-9]*$' | awk '!visited[$0]++' | fzf \
        --height=40% --no-border \
        -m \
        --bind=ctrl-a:toggle-all \
        --header='Enter: insert | CTRL-A: toggle all' \
        --prompt="History > ")
    [[ -z "$output" ]] && return 0
    local cmd="" line
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        [[ -z "$cmd" ]] && cmd="$line" || cmd="$cmd & $line"
    done <<< "$output"
    READLINE_LINE="$cmd"
    READLINE_POINT=${#cmd}
}
bind -x '"\C-h": fzf_history'

IDEAPAD_CONSERVATION="/sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode"

# Aliases
alias ls='ls --color=auto -F'
alias lsl='ls -lh'
alias lsa='ls -a'
alias lsla='ls -lah'
alias rmr='rm -r'
alias rmrf='rm -rf'
alias rmf='rm -f'
alias cpr='cp -r'
alias cpa='cp -a'
alias ..='cd ..'
alias ...='cd ../..'
alias grep='grep --color=auto'
alias clear='clear && sys'
alias reload='source ~/.bashrc && printfc "$NORD_GREEN" "Profile reloaded"'
aage() {
    echo $(( ($(date +%s) - $(stat -c %Y /lost+found 2>/dev/null || stat -c %Y /)) / 86400 ))
}
rr() {
    local cmd
    cmd=$(HISTTIMEFORMAT='' history 2 | head -1 | sed 's/^[[:space:]]*[0-9]*[[:space:]]*//')
    printfc "$NORD_SNOW_1" "Sudo: %s" "$cmd"
    sudo -E bash -c "
        shopt -s expand_aliases
        $(alias)
        $(declare -f)
        $cmd
    "
}
alias conf='[[ -x $(command -v zeditor) ]] && (printfc "$NORD_YELLOW" "Opening configs..." && zeditor "$ARCH_CONFIG_PATH/") || printfc "$NORD_RED" "Zed not found"'

# System Functions
sys() {
    local total_pkgs=$(pacman -Qq | wc -l)
    local ker=$(uname -r | cut -d '-' -f1)
    local mem=$(free -h | awk '/^Mem:/ {print $3 " / " $2}')
    local uptime=$(uptime -p | sed 's/up //')
    local age=$(aage)
    [[ "$age" -eq 1 ]] && age="$age day" || age="$age days"

    local f="  %s  %-12s %s"
    echo ""
    printfc "$NORD_SNOW_1" "$f" "󱑎" "Uptime"   "$uptime"
    printfc "$NORD_SNOW_1" "$f" "󰟾" "Kernel"   "$ker"
    printfc "$NORD_SNOW_1" "$f" "󰏖" "Packages" "$total_pkgs"
    printfc "$NORD_SNOW_1" "$f" "󰍛" "Memory"   "$mem"
    printfc "$NORD_SNOW_1" "$f" "󰃭" "OS Age"   "$age"

    if [[ -f "$IDEAPAD_CONSERVATION" ]]; then
        local status
        [[ $(< "$IDEAPAD_CONSERVATION") -eq 1 ]] && status="80% (Conservation Mode)" || status="100% (Full Charge)"
        printfc "$NORD_SNOW_1" "$f" "󱊟" "Battery" "$status"
    fi
    printfc "$NORD_SNOW_1" "$f" "󰒍" "Shell" "Bash ${BASH_VERSION%%(*}"

    echo ""
}

_syscheck_row() {
    local level="$1" label="$2" value="$3" color icon
    case "$level" in
        ok)   color="$NORD_GREEN";  icon="✓" ;;
        warn) color="$NORD_YELLOW"; icon="!"; warn=$((warn + 1)) ;;
        bad)  color="$NORD_RED";    icon="✗"; bad=$((bad + 1)) ;;
        *)    color="$NORD_SNOW_1"; icon="·" ;;
    esac
    printfc "$color" "  %s  %-14s %s" "$icon" "$label" "$value"
}

_syscheck_clock() {
    local state stamp elapsed suffix=""
    if ! state=$(timedatectl show -p NTP -p NTPSynchronized 2>/dev/null); then
        _syscheck_row warn Clock "could not be checked"
    elif grep -qx 'NTP=no' <<< "$state"; then
        _syscheck_row warn Clock "network time synchronization disabled"
    elif grep -qx 'NTPSynchronized=no' <<< "$state"; then
        _syscheck_row warn Clock "not synced"
    elif grep -qx 'NTPSynchronized=yes' <<< "$state"; then
        # Only timesyncd provides this marker. Current sync status takes precedence.
        if stamp=$(stat -c %Y /run/systemd/timesync/synchronized 2>/dev/null) &&
            [[ $stamp =~ ^[0-9]+$ ]] && (( stamp > 0 && stamp <= EPOCHSECONDS )); then
            elapsed=$(( (EPOCHSECONDS - stamp) / 60 ))
            if (( elapsed >= 1440 )); then
                suffix=" · last sync $((elapsed / 1440))d $((elapsed / 60 % 24))h ago"
            elif (( elapsed >= 60 )); then
                suffix=" · last sync $((elapsed / 60))h $((elapsed % 60))m ago"
            elif (( elapsed )); then
                suffix=" · last sync ${elapsed}m ago"
            else
                suffix=" · last sync less than a minute ago"
            fi
        fi
        _syscheck_row ok Clock "synced$suffix"
    else
        _syscheck_row warn Clock "could not be checked"
    fi
}

_syscheck_pacnew() {
    local fd pid file status
    local -a files
    exec {fd}< <(sudo -n find /etc -xdev -name '*.pacnew' -print0 2>/dev/null)
    pid=$!
    mapfile -d '' -t files <&"$fd"
    exec {fd}<&-
    if ! wait "$pid"; then
        status="scan incomplete · ${#files[@]} file(s) found"
    elif (( ${#files[@]} )); then
        status="${#files[@]} file(s) in /etc, review with pacdiff"
    else
        _syscheck_row ok Pacnew "none in /etc"
        return
    fi
    _syscheck_row warn Pacnew "$status"
    for file in "${files[@]}"; do
        printfc "$NORD_SNOW_1" "       %q" "$file"
    done
}

_syscheck_journal() {
    local report total groups priority stamp source count message color suffix
    if ! report=$(
        set -o pipefail
        sudo -n journalctl -b -p err --no-pager --all -o json \
            --output-fields=MESSAGE,PRIORITY,SYSLOG_IDENTIFIER,_COMM,_SYSTEMD_UNIT |
            python3 -B "$ARCH_CONFIG_PATH/helpers/syscheck-journal.py" "$@"
    ); then
        _syscheck_row warn Journal "could not be read"
        return
    fi
    read -r total groups <<< "$report"
    if (( total == 0 )); then
        _syscheck_row ok Journal "no errors this boot"
        return
    fi
    suffix=""
    if (( groups < total )); then
        suffix=" · $groups group(s) · syscheck -v for all entries"
    fi
    _syscheck_row warn Journal "$total error(s) this boot$suffix"
    while IFS=$'\t' read -r priority stamp source count message; do
        color=$NORD_YELLOW
        (( priority <= 2 )) && color=$NORD_RED
        suffix=""
        (( count > 1 )) && suffix=" ×$count"
        printfc "$color" "     %s  %s%s" "$stamp" "$source" "$suffix"
        printfc "$NORD_SNOW_1" "       %s" "$message"
    done <<< "${report#*$'\n'}"
}

syscheck() {
    local bad=0 warn=0 pct mnt avail used d out t failed disks type found=0
    local bat cap status full design health mt mu ma st su mpct power memory rc
    case "$*" in
        '') ;;
        -v|--verbose) set -- -v ;;
        *) printfc "$NORD_YELLOW" "Usage: syscheck [-v|--verbose]"; return 2 ;;
    esac
    # Authenticate once before printing results. Never prompt during a check.
    if ! sudo -v; then
        printfc "$NORD_RED" "Sudo authentication failed. No checks run."
        return 1
    fi

    printfc "$NORD_BLUE" "\n>Services"
    if ! failed=$(systemctl --failed --no-legend --plain --no-pager 2>/dev/null); then
        _syscheck_row warn "Failed units" "could not be read"
    elif [[ -z $failed ]]; then
        _syscheck_row ok "Failed units" "none"
    else
        failed=$(awk '{print $1}' <<< "$failed" | paste -sd, -)
        _syscheck_row bad "Failed units" "${failed//,/, }"
    fi

    printfc "$NORD_BLUE" "\n>Disk usage"
    if out=$(LC_ALL=C df -h -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs \
        --output=fstype,pcent,avail,target 2>/dev/null); then
        while read -r type pct avail mnt; do
            [[ $type == Type || $type == fuse* || $mnt == /tmp/* ]] && continue
            [[ -n $mnt ]] || continue
            found=1
            used=${pct%\%}
            if [[ ! $used =~ ^[0-9]+$ ]]; then
                _syscheck_row warn "$mnt" "usage unavailable"
            elif (( used >= 95 )); then
                _syscheck_row bad "$mnt" "$pct used · $avail free"
            elif (( used >= 85 )); then
                _syscheck_row warn "$mnt" "$pct used · $avail free"
            else
                _syscheck_row ok "$mnt" "$pct used · $avail free"
            fi
        done <<< "$out"
    fi
    (( found )) || _syscheck_row warn "Disk usage" "could not be read"

    printfc "$NORD_BLUE" "\n>Disk health"
    found=0
    if ! command -v smartctl &>/dev/null; then
        _syscheck_row warn "smartctl" "not installed (pacman -S smartmontools)"
    else
        if disks=$(lsblk -dno NAME,TYPE 2>/dev/null); then
            while read -r d type; do
                [[ $type == disk && -e /sys/block/$d/device ]] || continue
                found=1
                # smartctl also returns nonzero when a disk reports failure.
                rc=0
                out=$(sudo -n smartctl -H "/dev/$d" 2>&1) || rc=$?
                if grep -qE 'self-assessment test result: FAILED|Health Status: .*(CRITICAL|FAIL)' <<< "$out"; then
                    _syscheck_row bad "/dev/$d" "SMART check FAILED, back up your data"
                elif (( rc == 0 )) && grep -qE 'PASSED|Health Status: OK' <<< "$out"; then
                    _syscheck_row ok "/dev/$d" "healthy"
                else
                    _syscheck_row warn "/dev/$d" "SMART health could not be verified"
                fi
            done <<< "$disks"
        fi
        (( found )) || _syscheck_row warn Disks "could not be read"
    fi

    printfc "$NORD_BLUE" "\n>Memory"
    if memory=$(LC_ALL=C free -m 2>/dev/null); then
        read -r mt mu ma < <(awk '/^Mem:/ {print $2, $3, $7}' <<< "$memory") || :
        read -r st su < <(awk '/^Swap:/ {print $2, $3}' <<< "$memory") || :
    fi
    if [[ ${mt:-} =~ ^[1-9][0-9]*$ && ${mu:-} =~ ^[0-9]+$ && ${ma:-} =~ ^[0-9]+$ ]]; then
        mpct=$(( mu * 100 / mt ))
        if (( mpct >= 90 )); then
            _syscheck_row warn RAM "$mpct% used · $ma MiB available"
        else
            _syscheck_row ok RAM "$mpct% used · $ma MiB available"
        fi
    else
        _syscheck_row warn RAM "could not be read"
    fi
    if [[ ${st:-} =~ ^[0-9]+$ && ${su:-} =~ ^[0-9]+$ ]]; then
        _syscheck_row info Swap "$su / $st MiB used"
    else
        _syscheck_row warn Swap "could not be read"
    fi

    if t=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1) &&
        [[ $t =~ ^-?[0-9]+$ ]]; then
        printfc "$NORD_BLUE" "\n>Temperature"
        t=$(( t / 1000 ))
        if (( t >= 90 )); then
            _syscheck_row bad "Hottest" "$t°C"
        elif (( t >= 80 )); then
            _syscheck_row warn "Hottest" "$t°C"
        else
            _syscheck_row ok "Hottest" "$t°C"
        fi
    elif [[ -d /sys/class/thermal/thermal_zone0 ]]; then
        _syscheck_row warn Temperature "could not be read"
    fi

    for bat in /sys/class/power_supply/BAT*; do
        [[ -e "$bat" ]] || continue
        printfc "$NORD_BLUE" "\n>Battery"
        status=$(cat "$bat/status" 2>/dev/null) || status=Unknown
        case "$status" in
            Charging) power=AC ;;
            Discharging) power=battery ;;
            *) power=unknown ;;
        esac
        local supply
        for supply in /sys/class/power_supply/*; do
            if [[ -r $supply/type && $(< "$supply/type") == Mains &&
                  -r $supply/online && $(< "$supply/online") == 1 ]]; then
                power=AC
                break
            fi
        done
        if [[ $power == unknown ]]; then
            _syscheck_row warn Power "could not be determined"
        else
            _syscheck_row ok Power "on $power"
        fi
        if cap=$(cat "$bat/capacity" 2>/dev/null) && [[ $cap =~ ^[0-9]+$ ]]; then
            _syscheck_row ok Charge "$cap% · $status"
        else
            _syscheck_row warn Charge "could not be read"
        fi
        local metric=energy
        [[ -r $bat/energy_full ]] || metric=charge
        if ! full=$(cat "$bat/${metric}_full" 2>/dev/null) ||
            ! design=$(cat "$bat/${metric}_full_design" 2>/dev/null) ||
            [[ ! $full =~ ^[1-9][0-9]*$ || ! $design =~ ^[1-9][0-9]*$ ]]; then
            _syscheck_row warn Health "could not be read"
            continue
        fi
        health=$(( full * 100 / design ))
        if (( health < 80 )); then
            _syscheck_row warn "Health" "$health% of design capacity"
        else
            _syscheck_row ok "Health" "$health% of design capacity"
        fi
    done

    printfc "$NORD_BLUE" "\n>System"
    if [[ ! -d "/usr/lib/modules/$(uname -r)" ]]; then
        _syscheck_row warn "Kernel" "updated, reboot to load it"
    else
        _syscheck_row ok "Kernel" "running latest installed"
    fi

    _syscheck_clock
    _syscheck_pacnew
    _syscheck_journal "$@"

    printfc "$NORD_POLAR_4" "\n──────────────────────────────────────────────"
    if (( bad == 0 && warn == 0 )); then
        printfc "$NORD_GREEN" "  ✓  All checks passed"
    elif (( bad == 0 )); then
        printfc "$NORD_YELLOW" "  !  %d warning(s)" "$warn"
    else
        printfc "$NORD_RED" "  ✗  %d problem(s), %d warning(s)" "$bad" "$warn"
    fi
    echo ""
}

if [[ -f "$IDEAPAD_CONSERVATION" ]]; then
    cons-mode() {
        local action="$1"
        case "$action" in
            on)
                if echo 1 | sudo tee "$IDEAPAD_CONSERVATION" > /dev/null; then
                    printfc "$NORD_GREEN" "Conservation mode on (80%% limit)"
                else
                    printfc "$NORD_RED" "Failed to turn on conservation mode"
                fi
                ;;
            off)
                if echo 0 | sudo tee "$IDEAPAD_CONSERVATION" > /dev/null; then
                    printfc "$NORD_GREEN" "Conservation mode off"
                else
                    printfc "$NORD_RED" "Failed to turn off conservation mode"
                fi
                ;;
            *)
                printfc "$NORD_RED" "Usage: cons-mode {on|off}"
                return 1
                ;;
        esac
        echo ""
    }
fi

# Package Management
cleanup() {
    printfc "$NORD_BLUE" "\n>System Cleanup"

    if sudo rm -rf /var/cache/pacman/pkg/download-*; then
        printfc "$NORD_GREEN" "Cleared partial downloads"
    else
        printfc "$NORD_RED" "Failed to clear partial downloads"
    fi

    if rm -f ~/.bash_history-*.tmp; then
        printfc "$NORD_GREEN" "Cleared history temp files"
    else
        printfc "$NORD_RED" "Failed to clear history temp files"
    fi

    if yay -Sc --noconfirm; then
        printfc "$NORD_GREEN" "Cleared AUR cache"
    else
        printfc "$NORD_RED" "Failed to clear AUR cache"
    fi

    if yay -Yc --noconfirm; then
        printfc "$NORD_GREEN" "Cleared AUR orphans"
    else
        printfc "$NORD_RED" "Failed to clear AUR orphans"
    fi

    if sudo paccache -rk2; then
        printfc "$NORD_GREEN" "Cleared old Pacman cache (kept 2)"
    else
        printfc "$NORD_RED" "Failed to clear old Pacman cache"
    fi

    if sudo paccache -ruk0; then
        printfc "$NORD_GREEN" "Cleared uninstalled pkg cache"
    else
        printfc "$NORD_RED" "Failed to clear uninstalled pkg cache"
    fi

    if rm -rf ~/.cache/yay/*; then
        printfc "$NORD_GREEN" "Cleared AUR build cache"
    else
        printfc "$NORD_RED" "Failed to clear AUR build cache"
    fi

    if rm -rf ~/.local/share/Trash/files ~/.local/share/Trash/info && mkdir -p ~/.local/share/Trash/files ~/.local/share/Trash/info; then
        printfc "$NORD_GREEN" "Emptied trash"
    else
        printfc "$NORD_RED" "Failed to empty trash"
    fi

    printfc "$NORD_SNOW_1" "Remaining cache: %s" "$(du -sh /var/cache/pacman/pkg/ 2>/dev/null | cut -f1)"
}

_show_betterfox() {
    local status detail
    while IFS='|' read -r status detail; do
        case "$status" in
            current)  printfc "$NORD_GREEN" "Matches preferences: %s" "$detail" ;;
            updated)  printfc "$NORD_GREEN" "Updated profile: %s" "$detail" ;;
            outdated) printfc "$NORD_YELLOW" "Preferences differ: %s (run upf when online)" "$detail" ;;
            error)    printfc "$NORD_RED" "%s" "$detail" ;;
            *)        printfc "$NORD_YELLOW" "%s" "$detail" ;;
        esac
    done
}

_git_behind_status() {
    local repo_path="$1" label="$2" behind
    if [[ ! -d "$repo_path/.git" ]]; then
        printf '%s|missing\n' "$label"
        return 0
    fi
    local error stage
    if ! error=$(git -C "$repo_path" fetch --quiet 2>&1); then
        stage="fetch"
    elif ! behind=$(git -C "$repo_path" rev-list --count 'HEAD..@{u}' 2>&1); then
        stage="upstream check"
        error=$behind
    else
        printf '%s|%s\n' "$label" "$behind"
        return 0
    fi
    # One result per line. Strip URL credentials from Git's diagnostic.
    error=$(sed -E 's#(://)[^/[:space:]]+@#\1***@#g' <<< "$error")
    printf '%s|%s failed: %s\n' "$label" "$stage" "${error//$'\n'/ }"
}

_print_pkg_updates() {
    local tmpd=$1 repo pkg line count=0 failed=0 rc=0 all_updates aur_updates
    local db="${CHECKUPDATES_DB:-${TMPDIR:-/tmp}/checkup-db-$UID}"
    all_updates=$(CHECKUPDATES_DB="$db" checkupdates --nocolor) || rc=$?
    if (( rc != 0 && rc != 2 )); then
        printfc "$NORD_RED" "Repository update check failed"
        failed=1
    fi
    # yay returns 1 with no diagnostic when no AUR updates are available.
    rc=0
    aur_updates=$(yay -Qua --color never 2>"$tmpd/aur.err" </dev/null) || rc=$?
    if (( rc > 1 )) || { (( rc == 1 )) && [[ -s $tmpd/aur.err || -n $aur_updates ]]; }; then
        printfc "$NORD_RED" "AUR update check failed: %s" "$(< "$tmpd/aur.err")"
        failed=1
    fi
    PKG_UPDATE_COUNT=0
    [[ -n $all_updates || -n $aur_updates ]] || return "$failed"
    printfc "$NORD_BLUE" "\n>Packages"
    if [[ -n "$all_updates" ]]; then
        local -a pkgs
        mapfile -t pkgs < <(awk '{print $1}' <<< "$all_updates")
        declare -A pkg_repo
        while read -r repo pkg; do
            pkg_repo["$pkg"]="$repo"
        done < <(pacman -Sp --dbpath "$db" --print-format '%r %n' "${pkgs[@]}" 2>/dev/null)

        declare -A repo_updates
        while IFS= read -r line; do
            read -r pkg _ <<< "$line"
            repo="${pkg_repo[$pkg]:-Repositories}"
            repo_updates["$repo"]+="$line"$'\n'
        done <<< "$all_updates"

        local sorted_repos=($(echo "${!repo_updates[@]}" | tr ' ' '\n' | sort))
        local ri ver
        for ri in "${!sorted_repos[@]}"; do
            repo="${sorted_repos[$ri]}"
            [[ "$ri" -gt 0 ]] && echo ""
            printfc "$NORD_SNOW_1" " >%s" "$repo"
            while IFS= read -r line; do
                [[ -z "$line" ]] && continue
                read -r pkg ver <<< "$line"
                printfc "$NORD_YELLOW" " %s $NORD_SNOW_1[%s]" "$pkg" "$ver"
                ((count+=1))
            done <<< "${repo_updates[$repo]}"
        done
    fi
    if [[ -n "$aur_updates" ]]; then
        printfc "$NORD_SNOW_1" "\n >AUR"
        while read -r line; do
            [[ -z "$line" ]] && continue
            read -r pkg ver <<< "$line"
            printfc "$NORD_YELLOW" " %s $NORD_SNOW_1[%s]" "$pkg" "$ver"
            ((count+=1))
        done <<< "$aur_updates"
    fi
    PKG_UPDATE_COUNT="$count"
    return "$failed"
}

cup() {
    local failed=0
    local count=0 entry repo_url repo_dest repo_path repo_name i=0
    local sl s_label s_val s_total=0 s_err_total=0
    local -a st_behind=() st_err=()
    local tmpd bgfd
    tmpd=$(mktemp -d) || return 1
    exec {bgfd}< <(
        set +m
        ( python3 -B "$ARCH_CONFIG_PATH/helpers/betterfox.py" check > "$tmpd/betterfox" || touch "$tmpd/betterfox.failed" ) </dev/null &
        for (( i = 0; i < ${#CLONE_REPOS[@]}; i++ )); do
            IFS='|' read -r repo_url repo_dest <<< "${CLONE_REPOS[$i]}"
            repo_path="${repo_dest/#\~/$HOME}"
            repo_name="${repo_url##*/}"
            repo_name="${repo_name%.git}"
            ( _git_behind_status "$repo_path/$repo_name" "$repo_name" > "$tmpd/repo.$i" ) </dev/null &
        done
        ( _git_behind_status "$ARCH_CONFIG_PATH" "arch-config" > "$tmpd/arch" ) </dev/null &
        wait
    )

    _print_pkg_updates "$tmpd" || failed=1
    count="$PKG_UPDATE_COUNT"
    if [[ "$count" -gt 0 ]]; then
        printfc "$NORD_YELLOW" "\n%d update(s) available" "$count"
    elif (( ! failed )); then
        printfc "$NORD_BLUE" "\n>Packages"
        printfc "$NORD_GREEN" "Up to date"
    fi

    cat <&"$bgfd" >/dev/null
    exec {bgfd}<&-

    printfc "$NORD_BLUE" "\n>Betterfox"
    _show_betterfox < "$tmpd/betterfox"
    [[ ! -f "$tmpd/betterfox.failed" ]] || failed=1

    printfc "$NORD_BLUE" "\n>Cloned Repos"
    for (( i = 0; i < ${#CLONE_REPOS[@]}; i++ )); do
        sl=$(< "$tmpd/repo.$i")
        IFS='|' read -r s_label s_val <<< "$sl"
        if [[ "$s_val" =~ ^[0-9]+$ ]]; then
            if (( s_val > 0 )); then
                st_behind+=("$s_label|$s_val")
                ((s_total += s_val))
            fi
        else
            st_err+=("$s_label|$s_val")
            ((s_err_total+=1))
        fi
    done

    if (( ${#st_behind[@]} > 0 )); then
        local sb bv bsl
        for sl in "${st_behind[@]}"; do
            IFS='|' read -r sb bv <<< "$sl"
            printfc "$NORD_YELLOW" "%s %d commit(s) behind, run 'uprep'" "$sb" "$bv"
        done
        printfc "$NORD_YELLOW" "%d update(s) available" "$s_total"
    fi
    if (( s_err_total > 0 )); then
        failed=1
        local se ev esl
        for sl in "${st_err[@]}"; do
            IFS='|' read -r se ev <<< "$sl"
            printfc "$NORD_RED" "%s: %s" "$se" "$ev"
        done
    elif (( s_total == 0 )); then
        printfc "$NORD_GREEN" "Up to date"
    fi

    printfc "$NORD_BLUE" "\n>Arch Config"
    sl=$(< "$tmpd/arch")
    IFS='|' read -r s_label s_val <<< "$sl"
    if [[ "$s_val" =~ ^[0-9]+$ ]]; then
        if (( s_val > 0 )); then
            printfc "$NORD_YELLOW" "%s %d commit(s) behind, run 'upc'" "$s_label" "$s_val"
        else
            printfc "$NORD_GREEN" "Up to date"
        fi
    else
        failed=1
        printfc "$NORD_RED" "%s: %s" "$s_label" "$s_val"
    fi
    rm -rf "$tmpd"
    return "$failed"
}

_record_history() {
    history -s "$1"
    history -a
}

_refresh_pkg_list() (
    set -o pipefail
    local cache=$1 stage
    mkdir -p "${cache%/*}" || return 1
    stage=$(mktemp "$cache.XXXXXXXX") || return 1
    trap 'rm -f -- "$stage"' EXIT
    yay -Sl --color never | awk '
        NF < 2 || $1 !~ /^[[:alnum:]_.+-]+$/ || $2 !~ /^[[:alnum:]@_+.-]+$/ {exit 1}
        {print $1 "/" $2}
    ' > "$stage" && [[ -s $stage ]] && mv -fT -- "$stage" "$cache"
)

inst() {
    if (( $# )) && [[ $1 != -refresh ]]; then
        printfc "$NORD_BLUE" "\n>Installing"
        _record_history "yay -S $*"
        yay -S "$@"
    else
        local cache="$HOME/.config/arch-config-files/inst/pkg-list.cache"
        if [[ ${1:-} == -refresh || ! -s $cache || -n $(find "$cache" -mmin +10080 2>/dev/null) ]]; then
            printfc "$NORD_YELLOW" "Refreshing package list..."
            if ! _refresh_pkg_list "$cache"; then
                printfc "$NORD_RED" "Failed to refresh package list. Previous cache left untouched."
                return 1
            fi
            printfc "$NORD_GREEN" "Package list updated"
        fi
        local selected
        selected=$(cat "$cache" | fzf --multi \
            --preview-window=right:60%:hidden \
            --bind=ctrl-a:toggle-all \
            --header "CTRL-P: Preview | CTRL-A: toggle all" \
            --preview '
                item={}; repo=${item%%/*}; pkg=${item#*/}
                cache="$HOME/.cache/arch-config/inst-preview/$repo-$pkg"
                if [ ! -s "$cache" ] || [ -n "$(find "$cache" -mmin +1440 2>/dev/null)" ]; then
                    mkdir -p "$(dirname "$cache")"
                    if [ "$repo" = "aur" ]; then yay -Siai "$pkg" 2>/dev/null; else yay -Sii "$pkg"; fi > "$cache.tmp"
                    [ -s "$cache.tmp" ] && mv -f "$cache.tmp" "$cache"
                    rm -f "$cache.tmp"
                fi
                awk "/^(Votes|Popularity)/ { stats = stats \"$NORD_YELLOW\" \$0 \"$RST\n\" } !/^(Votes|Popularity)/ { body = body \$0 \"\n\" } END { printf \"%s%s\", stats, body }" "$cache" 2>/dev/null
            ')
        [[ -z "$selected" ]] && return 0
        local -a pkgs
        mapfile -t pkgs <<< "$selected"
        pkgs=("${pkgs[@]#*/}")
        _record_history "yay -S ${pkgs[*]}"
        yay -S --noconfirm "${pkgs[@]}"
    fi
}

_pkg_list() {
    local listing
    listing=$({
        LC_ALL=C pacman -Sl 2>/dev/null | awk '/\[installed(:|\])/ { print $1 "/" $2 }' | sort -s -t/ -k1,1
        pacman -Qm | awk '{print "aur/"$1}'
    })
    awk 'FILENAME == ARGV[1] { explicit[$0] = 1; next }
        { pkg = $0; sub(/^[^\/]*\//, "", pkg); print (pkg in explicit ? "* " : "  ") $0 }' \
        <(pacman -Qeq) - <<< "$listing"
}

uinst() {
    if [[ $# -gt 0 ]]; then
        printfc "$NORD_BLUE" "\n>Uninstalling"
        _record_history "sudo pacman -Rns $*"
        sudo pacman -Rns "$@"
    else
        local selected
        selected=$(_pkg_list | fzf --multi \
            --preview-window=right:50%:hidden \
            --bind=ctrl-a:toggle-all \
            --header "Installed (*: Explicit) | CTRL-P: Preview | CTRL-A: toggle all" \
            --preview 'echo {} | awk -F/ "{print \$2}" | xargs yay -Qi 2>/dev/null | awk "/^(Install Date|Installed Size)/ { stats = stats \"$NORD_RED\" \$0 \"$RST\n\" } !/^(Install Date|Installed Size)/ { body = body \$0 \"\n\" } END { printf \"%s%s\", stats, body }"')
        [[ -z "$selected" ]] && return 0
        local -a pkgs
        mapfile -t pkgs <<< "$selected"
        pkgs=("${pkgs[@]#*/}")
        _record_history "sudo pacman -Rns ${pkgs[*]}"
        sudo pacman -Rns "${pkgs[@]}"
    fi
}

upf() {
    local result rc=0
    printfc "$NORD_BLUE" "\n>Firefox Config"
    result=$(python3 -B "$ARCH_CONFIG_PATH/helpers/betterfox.py" apply) || rc=$?
    _show_betterfox <<< "$result"
    return "$rc"
}

upc() {
    printfc "$NORD_BLUE" "\n>Config Sync"
    if git -C "$ARCH_CONFIG_PATH" pull --rebase --autostash; then
        printfc "$NORD_GREEN" "Config synced"
        echo ""
        printfc "$NORD_YELLOW" "Run 'reload' to apply changes"
    else
        printfc "$NORD_RED" "Sync failed"
        return 1
    fi
}

uprep() {
    printfc "$NORD_BLUE" "\n>Repo Sync"
    local found=false updated=0 failed=0 i=0
    local entry repo_url repo_dest repo_path repo_name
    local sl s_label s_val
    local tmpd bgfd
    tmpd=$(mktemp -d) || return 1
    exec {bgfd}< <(
        set +m
        for (( i = 0; i < ${#CLONE_REPOS[@]}; i++ )); do
            IFS='|' read -r repo_url repo_dest <<< "${CLONE_REPOS[$i]}"
            repo_path="${repo_dest/#\~/$HOME}"
            repo_name="${repo_url##*/}"
            repo_name="${repo_name%.git}"
            repo_path="$repo_path/$repo_name"
            if [[ -d "$repo_path/.git" ]]; then
                ( _git_behind_status "$repo_path" "$repo_name" > "$tmpd/repo.$i" ) </dev/null &
            fi
        done
        wait
    )
    cat <&"$bgfd" >/dev/null
    exec {bgfd}<&-

    for (( i = 0; i < ${#CLONE_REPOS[@]}; i++ )); do
        IFS='|' read -r repo_url repo_dest <<< "${CLONE_REPOS[$i]}"
        repo_path="${repo_dest/#\~/$HOME}"
        repo_name="${repo_url##*/}"
        repo_name="${repo_name%.git}"
        repo_path="$repo_path/$repo_name"

        if [[ -d "$repo_path/.git" ]]; then
            found=true
            sl=$(< "$tmpd/repo.$i")
            IFS='|' read -r s_label s_val <<< "$sl"
            if [[ ! $s_val =~ ^[0-9]+$ ]]; then
                printfc "$NORD_RED" "Check failed for %s (%s)" "$repo_name" "$s_val"
                ((failed+=1))
                continue
            elif (( s_val == 0 )); then
                continue
            fi
            printfc "$NORD_YELLOW" "Pulling %s..." "$repo_name"
            if git -C "$repo_path" rebase --autostash '@{u}'; then
                printfc "$NORD_GREEN" "Updated %s" "$repo_name"
                ((updated+=1))
            else
                printfc "$NORD_RED" "Failed to update %s." "$repo_name"
                ((failed+=1))
            fi
        fi
    done
    rm -rf "$tmpd"
    if (( failed )); then
        printfc "$NORD_RED" "%d repo(s) failed, %d updated" "$failed" "$updated"
        return 1
    elif [[ "$found" == false ]]; then
        printfc "$NORD_YELLOW" "No cloned repos found — run setup.sh to clone them."
    elif (( updated == 0 )); then
        printfc "$NORD_GREEN" "All repos up to date"
    else
        printfc "$NORD_YELLOW" "%d repo(s) updated" "$updated"
    fi
}

upall() {
    local step
    local -a failed=()
    for step in upp upf uprep upc; do
        "$step" || failed+=("$step")
    done
    if (( ${#failed[@]} )); then
        printfc "$NORD_RED" "\nFailed update steps: %s" "${failed[*]}"
        return 1
    fi
    printfc "$NORD_GREEN" "\nAll update steps completed."
}

upp() {
    printfc "$NORD_BLUE" ">Upgrading Packages: Repositories"
    if sudo pacman -Syu --noconfirm; then
        echo ""
        printfc "$NORD_BLUE" ">Upgrading Packages: AUR"
        if ! yay -Sua --noconfirm; then
            printfc "$NORD_RED" "Failed to upgrade AUR packages"
            return 1
        fi
        echo ""
        return 0
    else
        printfc "$NORD_RED" "Failed to upgrade repo packages"
        echo ""
        return 1
    fi
}

_update_mirrors() (
    local list=$1 stage backup="$1.bak"
    stage=$(sudo mktemp "$list.XXXXXXXX") || return 1
    trap 'sudo rm -f -- "$stage"' EXIT
    if ! sudo reflector --latest 20 --protocol https --sort rate --save "$stage" ||
        ! sudo grep -Eq '^[[:space:]]*Server[[:space:]]*=[[:space:]]*https://[^[:space:]]+' "$stage" ||
        ! sudo chmod 644 "$stage" ||
        ! sudo cp -aT --remove-destination "$list" "$backup" ||
        ! sudo mv -fT "$stage" "$list"; then
        printfc "$NORD_RED" "Mirror update failed. Original list kept."
        return 1
    fi
    if ! sudo pacman -Syyu; then
        printfc "$NORD_RED" "Package sync or upgrade failed. Restoring %s" "$backup"
        sudo cp -aT "$backup" "$stage" && sudo mv -fT "$stage" "$list" ||
            printfc "$NORD_RED" "Restore failed. Backup retained at %s" "$backup"
        return 1
    fi
    printfc "$NORD_GREEN" "Mirrors updated. Previous list saved to %s" "$backup"
)

up-mirrors() {
    printfc "$NORD_BLUE" "\n>Mirror Update"
    _update_mirrors /etc/pacman.d/mirrorlist
}

open() {
    local target="${1:-.}"
    printfc "$NORD_YELLOW" "Opening..."
    xdg-open "$target" >/dev/null 2>&1
}

sz() {
    local target="${1:-.}"
    if [[ ! -e "$target" ]]; then
        printfc "$NORD_RED" "Not found: %s" "$target"
        return 1
    fi
    local size=$(du -sh "$target" 2>/dev/null | cut -f1)
    printfc "$NORD_BLUE" "\n>Disk Usage"
    printfc "$NORD_SNOW_1" "%s: %s" "$target" "$size"
}

trash() {
    if [[ $# -eq 0 ]]; then
        printfc "$NORD_YELLOW" "Usage: trash <file/folder>..."
        return 1
    fi

    local trash_files="$HOME/.local/share/Trash/files"
    local trash_info="$HOME/.local/share/Trash/info"
    mkdir -p "$trash_files" "$trash_info"

    local item
    for item in "$@"; do
        if [[ ! -e "$item" && ! -L "$item" ]]; then
            printfc "$NORD_RED" "Not found: %s" "$item"
            continue
        fi

        local abs_path base name n=0
        abs_path=$(realpath -m "$item")
        base=$(basename "$item")
        name="$base"
        while [[ -e "$trash_files/$name" || -e "$trash_info/$name.trashinfo" ]]; do
            (( n++ ))
            name="${base}_$n"
        done

        printf '[Trash Info]\nPath=%s\nDeletionDate=%s\n' "$abs_path" "$(date +%Y-%m-%dT%H:%M:%S)" > "$trash_info/$name.trashinfo"

        if mv -- "$item" "$trash_files/$name"; then
            printfc "$NORD_GREEN" "Trashed: %s" "$item"
        else
            printfc "$NORD_RED" "Failed to trash: %s" "$item"
            rm -f "$trash_info/$name.trashinfo"
        fi
    done
}

cleanimg() {
    if [[ $# -eq 0 ]]; then
        printfc "$NORD_YELLOW" "Usage: cleanimg <image>..."
        return 1
    fi
    if ! command -v exiftool &>/dev/null; then
        printfc "$NORD_RED" "exiftool not found"
        return 1
    fi

    local img dir ext rand new
    for img in "$@"; do
        if [[ ! -f "$img" ]]; then
            printfc "$NORD_RED" "Not found: %s" "$img"
            continue
        fi
        if ! exiftool -q -all= -overwrite_original -- "$img"; then
            printfc "$NORD_RED" "Failed to clean: %s" "$img"
            continue
        fi

        dir=$(dirname -- "$img")
        ext="${img##*.}"
        [[ "$ext" == "$img" ]] && ext="" || ext=".$ext"
        rand=$(tr -dc 'a-zA-Z0-9' </dev/urandom | head -c 12)
        new="$dir/$rand$ext"
        while [[ -e "$new" ]]; do
            rand=$(tr -dc 'a-zA-Z0-9' </dev/urandom | head -c 12)
            new="$dir/$rand$ext"
        done

        if mv -- "$img" "$new"; then
            printfc "$NORD_GREEN" "Cleaned and renamed: %s -> %s" "$img" "$new"
        else
            printfc "$NORD_RED" "Cleaned but failed to rename: %s" "$img"
        fi
    done
}

ff() {
    local search_path="${1:-/}"
    if [[ ! -d "$search_path" ]]; then
        printfc "$NORD_RED" "Directory not found: %s" "$search_path"
        return 1
    fi

    local selection=$(find "$search_path" 2>/dev/null | fzf \
        --height=40% \
        --no-border \
        --header="Searching: $search_path")

    [[ -z "$selection" ]] && return 0

    local quoted="\"$selection\""
    echo -n "$quoted" | xclip -selection clipboard
    printfc "$NORD_GREEN" "Copied: %s" "$selection"
}

bpm() {
    if ! command -v curl &>/dev/null; then
        printfc "$NORD_RED" "curl not found"
        return 1
    fi

    (
        local tmp
        tmp=$(mktemp) || exit 1
        trap 'rm -f "$tmp"' EXIT
        if ! curl -fsSL -o "$tmp" https://raw.githubusercontent.com/jehan593/brave-profile-manager/main/brave-profile-manager.sh; then
            printfc "$NORD_RED" "Failed to download brave-profile-manager"
            exit 1
        fi
        bash "$tmp" "$@"
    )
}

sys
