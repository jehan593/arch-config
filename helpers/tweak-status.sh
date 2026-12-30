_twk_rule_target() {
    case "$1" in
        04) app=fdm; pattern='/opt/freedownloadmanager/fdm' ;;
        05) app=ovd; pattern='/usr/bin/open-video-downloader|/.+/com[.]jelleglebbeek[.]youtube-dl-gui/bin/(yt-dlp|ffmpeg|ffprobe|deno|AtomicParsley)' ;;
        06) app=firefox; pattern='/usr/lib/firefox/firefox(-bin)?' ;;
        07) app=mullvad; pattern='/opt/mullvad-browser/mullvadbrowser([.]real)?' ;;
    esac
}

_twk_rule() {
    local name=$1 action=$2 pattern=$3
    jq -n --arg name "$name" --arg action "$action" --arg path "^($pattern)$" '
            {type:"regexp", operand:"process.path", sensitive:true, data:$path} as $process |
            {name:$name, action:$action, enabled:true, precedence:true, duration:"always",
             created:(now|todate), updated:(now|todate),
             operator:(if $action == "deny" then $process else
                {type:"list", operand:"list", list:[$process,
                    {type:"regexp", operand:"dest.ip", data:"^(127[.].*|::1)$"}]} end)}'
}

_twk_status() {
    local id=$1 app pattern base action name expected file
    local -a issues=()
    case "$id" in
        01|02) echo action; return ;;
        03)
            [[ -r /etc/default/grub && -r /etc/grub.d/40_custom ]] || { echo unknown; return; }
            grep -q '^# BEGIN arch-config twk grub-settings$' /etc/default/grub || issues+=("missing GRUB settings")
            grep -q '^# BEGIN arch-config twk grub-tty$' /etc/grub.d/40_custom || issues+=("missing TTY entry")
            if (( ${#issues[@]} == 2 )); then echo unapplied; return; fi
            ;;
        04|05|06|07)
            _twk_rule_target "$id"
            base=/etc/opensnitchd/arch-config/rules
            if [[ ! -e $base/00-arch-config-$app-allow.json && ! -e $base/00-arch-config-$app-deny.json ]]; then
                echo unapplied
                return
            fi
            for action in allow deny; do
                name="00-arch-config-$app-$action"
                file="$base/$name.json"
                expected=$(_twk_rule "$name" "$action" "$pattern") || { echo unknown; return; }
                if [[ ! -f $file ]]; then
                    issues+=("missing $action rule")
                elif ! jq -e --argjson want "$expected" 'contains($want | del(.created,.updated)) and .operator == $want.operator' "$file" &>/dev/null; then
                    issues+=("changed $action rule")
                fi
            done
            systemctl is-active --quiet arch-config-opensnitch.service || issues+=("service inactive")
            systemctl is-enabled --quiet arch-config-opensnitch.service || issues+=("service disabled")
            ;;
        08|09|10|11) python3 "$TWEAKS_DIR/helpers/tweak-files.py" "$id" detail 2>/dev/null || echo unknown; return ;;
    esac
    if (( ${#issues[@]} )); then
        local IFS=','
        local detail="${issues[*]}"
        printf 'partial|%s\n' "${detail//,/, }"
    else
        echo applied
    fi
}
