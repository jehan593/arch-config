#!/usr/bin/env bash
# Exercise the real applet on an isolated X11 display, never the user's clipboard.
set -euo pipefail
cd "$(dirname "$0")/.."
xvfb=$(command -v Xvfb) || { echo "Install xorg-server-xvfb for the Clip Clear test"; exit 77; }
bwrap --unshare-all --die-with-parent --clearenv \
    --ro-bind /usr /usr --ro-bind /etc /etc --symlink usr/bin /bin \
    --symlink usr/lib /lib --symlink usr/lib /lib64 --proc /proc --dev /dev \
    --tmpfs /tmp --tmpfs /run --perms 0700 --dir /run/user/test --dir /home/test \
    --ro-bind "$PWD" /project --chdir /project \
    --ro-bind "$xvfb" /Xvfb --setenv HOME /home/test --setenv PATH /usr/bin \
    --setenv XDG_RUNTIME_DIR /run/user/test --setenv DISPLAY :83 --setenv LANG C.UTF-8 \
    --setenv XDG_SESSION_TYPE x11 --setenv GSETTINGS_BACKEND keyfile \
    dbus-run-session -- bash -seu <<'SESSION'
mkdir -p /tmp/.X11-unix
export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" GIO_USE_VFS=local
export LIBGL_ALWAYS_SOFTWARE=1 __GLX_VENDOR_LIBRARY_NAME=mesa
export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
/Xvfb :83 -screen 0 1280x1024x24 -nolisten tcp > /tmp/display.log 2>&1 &
trap 'cat /tmp/display.log /tmp/cinnamon.log >&2' ERR
for i in {1..50}; do [[ ! -S /tmp/.X11-unix/X83 ]] || break; sleep 0.1; done

TWEAKS_DIR=$PWD
source helpers/colors-nord.sh
source helpers/printer.sh
source <(sed -n '/^_twk_install_clip_clear() {/,/^}/p; /^_twk_cinnamon_layout() {/,/^}/p' tools/twk.sh)
_twk_install_clip_clear
_twk_install_clip_clear
slot=$(_twk_cinnamon_layout | grep ':clip-clear@jehan593:')
[[ $slot == panel1:right:0:clip-clear@jehan593:42 ]]
gsettings set org.cinnamon enabled-applets "['$slot']"
gsettings set org.cinnamon.desktop.input-sources sources "[('xkb', 'us')]"
cinnamon --x11 --sm-disable >/tmp/cinnamon.log 2>&1 &

# Wait for changes from the X server and the asynchronous selection transfer.
evaluate() {
    gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon --method org.Cinnamon.Eval "$1"
}
check() {
    for i in {1..80}; do
        if [[ $(evaluate "$1" 2>/dev/null) == "(true, 'true')" ]]; then return; fi
        sleep 0.1
    done
    echo "Clip Clear check failed at $1" >&2
    return 1
}
check '!!(global.cc = imports.ui.appletManager.get_object_for_instance("42"))'
check 'global.cc._state === "empty" && global.cc.showPreviews && global.cc.clearPrimary && global.cc._primary.state'
printf 'sample\ntext' | xclip -selection clipboard
check 'global.cc._detail.label.text === "“sample text”"'
printf 'https://example.org' | xclip -selection clipboard
check 'global.cc._kind.label.text === "LINK"'
printf 'copy\nfile:///tmp/First%%20file\nfile:///tmp/Second' | xclip -selection clipboard -t x-special/gnome-copied-files
check 'global.cc._kind.label.text === "2 FILES" && global.cc._detail.label.text === "First file"'
xclip -selection clipboard -t image/png < data/cinnamon/applets/clip-clear@jehan593/icon.png
check 'global.cc._detail.label.text === "96 × 96 px"'
printf 'selection' | xclip -selection primary
[[ $(timeout 2 xclip -o -selection primary) == selection ]]
evaluate 'global.cc.on_applet_clicked()' >/dev/null
check 'global.cc._state === "cleared"'
clipboard=$(timeout 2 xclip -o -selection clipboard)
primary=$(timeout 2 xclip -o -selection primary)
[[ -z $clipboard && -z $primary ]]
check 'global.cc._state === "empty"'
printf 'keep' | xclip -selection primary
evaluate 'global.cc._previews.toggle(); global.cc._primary.toggle()' >/dev/null
check 'global.cc._state === "empty" && !global.cc.showPreviews && !global.cc.clearPrimary'
printf 'hidden' | xclip -selection clipboard
check 'global.cc._detail.label.text === "Clipboard has content" && !global.cc._applet_tooltip_text.includes("hidden")'
evaluate 'global.cc.on_applet_clicked()' >/dev/null
check 'global.cc._state === "cleared"'
clipboard=$(timeout 2 xclip -o -selection clipboard)
[[ -z $clipboard && $(timeout 2 xclip -o -selection primary) == keep ]]
printf '%060d' 1 | xclip -selection clipboard
evaluate 'global.cc._previews.toggle()' >/dev/null
check 'global.cc._state === "full" && global.cc._detail.label.text.length === 50'
sleep 1.6
check 'global.cc._state === "full" && global.cc._detail.label.text.endsWith("…”")'
echo "Clip Clear tests passed"
SESSION
