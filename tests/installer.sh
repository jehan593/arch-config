#!/usr/bin/env bash
# Run both entry points with disposable /etc, home, mock commands and no network.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v bwrap >/dev/null || { echo "Install bubblewrap for the installer test"; exit 77; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp"/{bin,home,etc/{profile.d,pacman.d,sudoers.d,NetworkManager/conf.d},local}
printf '#Color\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' > "$tmp/etc/pacman.conf"
touch "$tmp/etc/pacman.d/chaotic-mirrorlist"
printf 'nameserver 127.0.0.53\n' > "$tmp/etc/resolv.conf"
cat > "$tmp/bin/mock" <<'MOCK'
#!/bin/bash
case ${0##*/} in
    sudo) [[ $1 == -v ]] || exec "$@" ;;
    git)
        if [[ $1 == clone ]]; then
            mkdir -p "${!#}/.git"
            [[ $4 != */Papirus-Nord ]] || touch "${!#}/install"
        fi ;;
    systemctl) [[ $1 == is-active && $3 == systemd-resolved ]] ;;
    gsettings)
        path="/tmp/$2-$3"
        case $1 in
            get) if [[ -e $path ]]; then cat "$path"; else echo "''"; fi ;;
            set) printf "'%s'\n" "$4" > "$path" ;;
            reset) rm -f "$path" ;;
        esac ;;
    python3) [[ $1 == */qt-theme.py ]] || exec /usr/bin/python3 "$@" ;;
    t3) [[ $2 != show ]] || echo 'Environment theme: none' ;;
    tldr|updatedb) [[ $SIMULATE_FAILURE == no ]] ;;
    *) exit 0 ;;
esac
MOCK
chmod +x "$tmp/bin/mock"
for cmd in sudo yay git pacman papirus-folders visudo systemctl gsettings nmcli t3 python3 tldr updatedb; do
    ln -s mock "$tmp/bin/$cmd"
done
sandbox() {
    bwrap --unshare-all --die-with-parent --clearenv \
        --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib /lib64 \
        --dev /dev --proc /proc --tmpfs /tmp --bind "$tmp/etc" /etc \
        --bind "$tmp/local" /usr/local/bin --bind "$tmp/home" /home/test \
        --ro-bind "$PWD" /project --ro-bind "$tmp/bin" /mock --chdir /project \
        --setenv HOME /home/test --setenv USER test --setenv PATH /mock:/usr/bin \
        --setenv SIMULATE_FAILURE "$1" /usr/bin/bash "$2"
}
if sandbox yes setup.sh > "$tmp/log"; then exit 1; fi
grep -q 'Setup finished with 2 failure(s)' "$tmp/log"
if grep -q 'Setup complete' "$tmp/log"; then exit 1; fi
sandbox no setup.sh > "$tmp/log"
grep -q 'Setup complete' "$tmp/log"
grep -q 'GH_TELEMETRY=false' "$tmp/etc/profile.d/arch-config.sh"
grep -q 'AGY_CLI_DISABLE_AUTO_UPDATE=true' "$tmp/etc/profile.d/arch-config.sh"
[[ -L $tmp/home/.bashrc && -L $tmp/local/twk ]]
sandbox no reset.sh <<< y > "$tmp/log"
grep -q 'Reset complete' "$tmp/log"
[[ ! -L $tmp/home/.bashrc && ! -L $tmp/local/twk && ! -e $tmp/etc/profile.d/arch-config.sh ]]
echo "Installer tests passed"
