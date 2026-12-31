#!/usr/bin/env bash
# Run both entry points with disposable /etc, home, mock commands and no network.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v bwrap >/dev/null || { echo "Install bubblewrap for the installer test"; exit 77; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp"/{bin,home,etc/{profile.d,pacman.d,sudoers.d,NetworkManager/conf.d},local}
printf '#Color\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' > "$tmp/etc/pacman.conf"
touch "$tmp/etc/pacman.d/chaotic-mirrorlist" "$tmp/etc/packages"
echo 'Defaults pwfeedback' > "$tmp/etc/sudoers.d/pwfeedback"
mkdir "$tmp/home/.settings"
echo original > "$tmp/home/.bashrc"
echo unrelated > "$tmp/home/.bashrc.bak.1700000000"
echo "'Old Font 11'" > "$tmp/home/.settings/org.nemo.desktop-font"
echo "'Papirus-Dark'" > "$tmp/home/.settings/org.cinnamon.desktop.interface-icon-theme"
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
    pacman)
        echo "$*" >> /etc/pacman.log
        case $1 in
            -Qq) cat /etc/packages ;;
            -U)
                for url in "${@:3}"; do
                    pkg=${url##*/}
                    echo "${pkg%.pkg.tar.zst}" >> /etc/packages
                    if [[ $pkg == chaotic-mirrorlist.* ]]; then touch /etc/pacman.d/chaotic-mirrorlist; fi
                done ;;
            -Syu) [[ $SIMULATE_FAILURE != upgrade ]] ;;
            -R)
                for pkg in "${@:3}"; do
                    sed -i "/^$pkg$/d" /etc/packages
                    if [[ $pkg == chaotic-mirrorlist ]]; then rm /etc/pacman.d/chaotic-mirrorlist; fi
                done ;;
        esac ;;
    yay) echo "$*" >> /etc/yay.log ;;
    dconf)
        schema=${2%/*}
        schema=${schema#/}
        path="$HOME/.settings/${schema//\//.}-${2##*/}"
        if [[ -f $path ]]; then cat "$path"; fi ;;
    gsettings)
        path="$HOME/.settings/$2-$3"
        case $1 in
            get) if [[ -e $path ]]; then cat "$path"; else echo "''"; fi ;;
            set) printf '%s\n' "$4" > "$path" ;;
            reset) rm -f "$path" ;;
        esac ;;
    python3) [[ $1 == */qt-theme.py ]] || exec /usr/bin/python3 "$@" ;;
    t3) [[ $2 != show ]] || echo 'Environment theme: none' ;;
    tldr|updatedb) [[ $SIMULATE_FAILURE == no ]] ;;
    *) exit 0 ;;
esac
MOCK
chmod +x "$tmp/bin/mock"
for cmd in sudo yay git pacman pacman-key dconf papirus-folders visudo systemctl gsettings nmcli t3 python3 tldr updatedb; do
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
grep -Fxq original "$tmp/home/.bashrc.arch-config.bak"
echo unrelated > "$tmp/home/.config/starship.toml.bak.20250101_120000"
echo "'My Cursor'" > "$tmp/home/.settings/org.gnome.desktop.interface-cursor-theme"
[[ -f $tmp/etc/sudoers.d/updatedb-nopasswd ]]
sandbox no reset.sh <<< y > "$tmp/log"
grep -q 'Reset complete' "$tmp/log"
[[ ! -L $tmp/home/.bashrc && ! -L $tmp/local/twk && ! -e $tmp/etc/profile.d/arch-config.sh ]]
grep -Fxq original "$tmp/home/.bashrc"
grep -Fxq unrelated "$tmp/home/.bashrc.bak.1700000000"
[[ ! -e $tmp/home/.config/starship.toml ]]
grep -Fxq unrelated "$tmp/home/.config/starship.toml.bak.20250101_120000"
grep -Fxq '[chaotic-aur]' "$tmp/etc/pacman.conf"
grep -Fxq '#Color' "$tmp/etc/pacman.conf"
if grep -Exq 'Color|ILoveCandy' "$tmp/etc/pacman.conf"; then exit 1; fi
grep -qx 'Defaults pwfeedback' "$tmp/etc/sudoers.d/pwfeedback"
[[ ! -e $tmp/etc/sudoers.d/updatedb-nopasswd ]]
grep -Fxq "'Old Font 11'" "$tmp/home/.settings/org.nemo.desktop-font"
grep -Fxq "'My Cursor'" "$tmp/home/.settings/org.gnome.desktop.interface-cursor-theme"
grep -Fxq "'Papirus-Dark'" "$tmp/home/.settings/org.cinnamon.desktop.interface-icon-theme"
[[ ! -e $tmp/home/.settings/org.gnome.desktop.interface-font-name ]]

# Start with one preinstalled Chaotic package and interrupt the first upgrade.
printf 'Color\nILoveCandy\n' > "$tmp/etc/pacman.conf"
echo chaotic-keyring > "$tmp/etc/packages"
rm "$tmp/etc/pacman.d/chaotic-mirrorlist" "$tmp/etc/sudoers.d/pwfeedback"
: > "$tmp/etc/yay.log"
if sandbox upgrade setup.sh > "$tmp/log"; then exit 1; fi
grep -q 'full upgrade failed' "$tmp/log"
[[ ! -s $tmp/etc/yay.log && -f $tmp/etc/pacman.d/arch-config-chaotic.pending ]]
sandbox no setup.sh > "$tmp/log"
[[ $(grep -c '^-Syu$' "$tmp/etc/pacman.log") == 2 && -s $tmp/etc/yay.log ]]
if grep -Eq '^-Syy?( |$)' "$tmp/etc/pacman.log"; then exit 1; fi
chmod u+w "$tmp/etc/sudoers.d/pwfeedback"
echo '# edited' >> "$tmp/etc/sudoers.d/pwfeedback"
echo '[another-repo]' >> "$tmp/etc/pacman.conf"
cp "$tmp/etc/pacman.conf" "$tmp/original"
sed -i 's/^Include = /Include  = /' "$tmp/etc/pacman.conf"
sandbox no reset.sh <<< y > "$tmp/log"
grep -Fxq '[chaotic-aur]' "$tmp/etc/pacman.conf"
grep -Fxq 'chaotic-mirrorlist' "$tmp/etc/packages"
grep -Fxq '# edited' "$tmp/etc/sudoers.d/pwfeedback"
cp "$tmp/original" "$tmp/etc/pacman.conf"
sandbox no reset.sh <<< y > "$tmp/log"
if grep -Fq '[chaotic-aur]' "$tmp/etc/pacman.conf"; then exit 1; fi
grep -Fxq '[another-repo]' "$tmp/etc/pacman.conf"
grep -Fxq 'ILoveCandy' "$tmp/etc/pacman.conf"
[[ $(< "$tmp/etc/packages") == chaotic-keyring ]]
grep -Fxq -- '-R --noconfirm chaotic-mirrorlist' "$tmp/etc/pacman.log"
echo "Installer tests passed"
