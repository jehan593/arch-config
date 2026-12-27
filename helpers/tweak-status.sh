_twk_status() {
    local id=$1 app base file count=0
    case "$id" in
        01|02) echo action; return ;;
        03)
            [[ -r /etc/default/grub && -r /etc/grub.d/40_custom ]] || { echo unknown; return; }
            grep -q '^# BEGIN arch-config twk grub-settings$' /etc/default/grub && ((count+=1))
            grep -q '^# BEGIN arch-config twk grub-tty$' /etc/grub.d/40_custom && ((count+=1))
            ;;
        04|05|06|07)
            case "$id" in
                04) app=fdm ;; 05) app=ovd ;; 06) app=firefox ;; 07) app=mullvad ;;
            esac
            base=/etc/opensnitchd/arch-config/rules/00-arch-config-$app
            for file in allow deny; do
                jq -e --arg action "$file" '.enabled == true and .action == $action' "$base-$file.json" &>/dev/null && ((count+=1))
            done
            if ((count == 2)) && ! { systemctl is-active --quiet arch-config-opensnitch.service &&
                systemctl is-enabled --quiet arch-config-opensnitch.service; }; then count=1; fi
            if ((count == 0)) && [[ -e $base-allow.json || -e $base-deny.json ]]; then count=1; fi
            ;;
        08|09|10|11) python3 "$TWEAKS_DIR/helpers/tweak-files.py" "$id" status 2>/dev/null || echo unknown; return ;;
    esac
    case "$count" in 0) echo unapplied ;; 1) echo partial ;; 2) echo applied ;; esac
}
