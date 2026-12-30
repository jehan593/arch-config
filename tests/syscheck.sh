#!/usr/bin/env bash
# Run the real shell functions with fake commands and a private sysfs tree.
set -euo pipefail
cd "$(dirname "$0")/.."
export ARCH_CONFIG_PATH=$PWD TZ=UTC
source helpers/colors-nord.sh
source helpers/printer.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/sys/block/nvme0n1/device" "$tmp/sys/class/power_supply/BAT0" "$tmp/modules/test"
battery="$tmp/sys/class/power_supply/BAT0"
echo Charging > "$battery/status"
echo 60 > "$battery/capacity"
echo 90 > "$battery/energy_full"
echo 100 > "$battery/energy_full_design"
source <(sed -n '/^_syscheck_row() {/,/^if .*IDEAPAD_CONSERVATION/{
    /^if .*IDEAPAD_CONSERVATION/d
    s|/sys/|$tmp/sys/|g
    s|/usr/lib/modules/|$tmp/modules/|g
    p
}' home/.bashrc)

auth=yes
scan=0
journal=0
smart=0
sudo() {
    echo "$*" >> "$tmp/calls"
    case $1 in
        -v) [[ $auth == yes ]]; return ;;
        -n) shift ;;
        *) return 2 ;;
    esac
    case $1 in
        smartctl)
            if (( smart == 8 )); then
                echo 'SMART overall-health self-assessment test result: FAILED!'
            else
                echo 'SMART overall-health self-assessment test result: PASSED'
            fi
            return "$smart" ;;
        find) cat "$tmp/pacnew"; return "$scan" ;;
        journalctl) cat "$tmp/events"; return "$journal" ;;
        *) return 2 ;;
    esac
}
smartctl() { return 1; }
uname() { echo test; }
systemctl() { :; }
df() { printf 'Type Use%% Avail Mounted on\next4 50%% 20G /data disk\n'; }
lsblk() { echo 'nvme0n1 disk'; }
free() { printf 'Mem: 100 20 0 0 0 80\nSwap: 100 0 90\n'; }
timedatectl() { printf 'NTP=yes\nNTPSynchronized=yes\n'; }
stat() { echo $((EPOCHSECONDS - 5220)); }
: > "$tmp/pacnew"
: > "$tmp/events"
auth=no
if syscheck > "$tmp/out"; then exit 1; fi
[[ $(< "$tmp/calls") == -v ]]
grep -q 'No checks run' "$tmp/out"
auth=yes
: > "$tmp/calls"
syscheck > "$tmp/out"
grep -q 'All checks passed' "$tmp/out"
grep -q 'synced · last sync 1h 27m ago' "$tmp/out"
grep -q '/data disk' "$tmp/out"
[[ $(head -n1 "$tmp/calls") == -v && $(grep -cx -- -v "$tmp/calls") == 1 ]]
grep -qx -- '-n smartctl -H /dev/nvme0n1' "$tmp/calls"
grep -q -- '^-n find /etc ' "$tmp/calls"
grep -q -- '^-n journalctl -b -p err ' "$tmp/calls"

cat > "$tmp/events" <<'JSON'
{"__REALTIME_TIMESTAMP":"1000000","PRIORITY":"3","SYSLOG_IDENTIFIER":"kernel","MESSAGE":"ACPI BIOS Error (bug): SS01, AE_NOT_FOUND"}
{"__REALTIME_TIMESTAMP":"2000000","PRIORITY":"3","SYSLOG_IDENTIFIER":"kernel","MESSAGE":"ACPI Error: AE_NOT_FOUND, During name lookup/catalog"}
{"__REALTIME_TIMESTAMP":"3000000","PRIORITY":"3","SYSLOG_IDENTIFIER":"kernel","MESSAGE":"ACPI Error: AE_ALREADY_EXISTS"}
{"__REALTIME_TIMESTAMP":"4000000","PRIORITY":"2","_COMM":"app","MESSAGE":"Disk\nproblem\t\u001b[31m"}
{"__REALTIME_TIMESTAMP":"5000000","PRIORITY":"3","_SYSTEMD_UNIT":"test.service","MESSAGE":null}
{"__REALTIME_TIMESTAMP":"6000000","PRIORITY":"3","SYSLOG_IDENTIFIER":"app","MESSAGE":"Disk problem [31m"}
JSON
syscheck > "$tmp/out"
grep -q '6 error(s) this boot · 5 group(s)' "$tmp/out"
grep -q '1 warning(s)' "$tmp/out"
grep -Fq "$NORD_YELLOW     00:00:01  kernel ×2" "$tmp/out"
grep -Fq "$NORD_RED     00:00:04  app" "$tmp/out"
grep -q 'No message available' "$tmp/out"
[[ $(grep -Fc 'Disk problem [31m' "$tmp/out") == 2 ]]
syscheck -v > "$tmp/out"
grep -q 'SS01' "$tmp/out"
grep -q 'During name lookup' "$tmp/out"
[[ $(grep -c '00:00:0' "$tmp/out") == 6 ]]
grep -q '1 warning(s)' "$tmp/out"

printf '/etc/a b.pacnew\0/etc/other.pacnew\0' > "$tmp/pacnew"
smart=8
syscheck > "$tmp/out"
grep -q '2 file(s) in /etc' "$tmp/out"
grep -Fq '/etc/a\ b.pacnew' "$tmp/out"
grep -q 'SMART check FAILED' "$tmp/out"
grep -q '1 problem(s), 2 warning(s)' "$tmp/out"

smart=1
scan=1
journal=1
systemctl() { return 1; }
timedatectl() { return 1; }
df() { return 1; }
free() { return 1; }
echo 0 > "$battery/energy_full_design"
syscheck > "$tmp/out"
for label in 'Failed units' 'Disk usage' RAM Health Clock Journal; do
    grep -Eq "!  $label +could not" "$tmp/out"
done
grep -q 'SMART health could not be verified' "$tmp/out"
grep -q 'scan incomplete · 2 file(s)' "$tmp/out"
if grep -q 'All checks passed' "$tmp/out"; then exit 1; fi

journal=0
echo 'invalid JSON' > "$tmp/events"
timedatectl() { printf 'NTP=yes\nNTPSynchronized=no\n'; }
free() { echo 'Mem: 0 0 0 0 0 0'; }
syscheck > "$tmp/out" 2>/dev/null
grep -Eq 'Journal +could not be read' "$tmp/out"
grep -Eq 'Clock +not synced' "$tmp/out"
grep -Eq 'RAM +could not be read' "$tmp/out"
timedatectl() { printf 'NTP=no\nNTPSynchronized=yes\n'; }
warn=0
_syscheck_clock | grep -q 'disabled'
timedatectl() { printf 'NTP=yes\nNTPSynchronized=yes\n'; }
stat() { echo $((EPOCHSECONDS + 300)); }
[[ $(_syscheck_clock) != *'last sync'* ]]
echo "Syscheck tests passed"
