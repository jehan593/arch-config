# arch-config

Personal Arch Linux system configuration: a single `setup.sh` that takes a
fresh install to a fully configured desktop (theme, packages, dotfiles) and a matching `reset.sh` for selective cleanup.

Built for Cinnamon on Arch (or an Arch-based distro with a compatible
package manager and AUR access). Some steps (`gsettings` schemas, the theme
package list) are Cinnamon-specific — skip or adapt those sections if you're
on a different desktop.

> **FYI:** This project is fully vibe coded for my personal use and taste. It's shared publicly in case it's useful to you. Feel free to fork it and adapt it to your needs.

## Quick start

```bash
git clone https://github.com/jehan593/arch-config ~/arch-config
bash ~/arch-config/setup.sh
```

`setup.sh` must be run as a regular user (it escalates with `sudo` itself)
from inside the checkout. To reset the managed settings and links:

```bash
bash ~/arch-config/reset.sh
```

## What `setup.sh` does

1. Sets `ARCH_CONFIG_PATH` system-wide (`/etc/profile.d/arch-config.sh`).
   The same profile script opts PowerShell, .NET and GitHub CLI out of telemetry.
   It disables GitHub CLI update notices and Antigravity CLI self-updates.
   Update those tools through your package manager. Sign out and back in to
   refresh the environment after setup or reset.
2. Symlinks everything under `home/` into `$HOME`, backing up any existing
   file it would overwrite once (`<file>.arch-config.bak`). GTK4 theme links
   follow the same rule. If a local replacement and a backup both exist,
   setup keeps both and skips that link. Reset restores the backup only
   for links still pointing to the managed source.
3. Symlinks everything under `tools/` into `/usr/local/bin`.
4. Installs `yay` and enables Chaotic-AUR if absent. Adding the repository
   runs a full `pacman -Syu` upgrade, which may take time and ask for confirmation.
   If it fails, setup stops and retries the upgrade before installing more
   packages on the next run. Reset removes only the intact managed section
   and the keyring or mirrorlist packages setup added.
5. Installs the package list in `helpers/pkg-list.sh` plus theme packages.
6. Configures sudo password feedback and passwordless `updatedb`. Disables an enabled pkgstats timer and restores it on reset.
   Enables `Color`/`ILoveCandy` in `pacman.conf`. Reset removes only matching
   marked sudoers rules and Pacman display settings. Unmarked or edited
   rules stay in place.
7. Clones every repo in `helpers/repo-list.sh` into `$HOME` (currently the
   [wallpapers repo](https://github.com/jehan593/my-wallpapers) →
   `~/Pictures/my-wallpapers`, plus several browser-extension repos →
   `~/browser-extensions`).
8. Installs the Nord GTK/icon/cursor theme and applies it via `gsettings`.
    Setup records changed desktop preferences under
    `~/.config/arch-config-files/theme/`. Reset restores the original value
    or resumes following the default if the preference was unset. It keeps
    later edits and skips preferences without a record.
    Qt 5 and Qt 6 use the upstream Nordic Kvantum theme. Setup verifies missing files from a pinned upstream revision and records original qt5ct, qt6ct and Kvantum settings once. Reset preserves later edits.

A failed Chaotic-AUR setup or full upgrade stops installation. For other
errors, the scripts continue independent steps, summarize failures and
exit with status 1 if anything failed. You can rerun setup after fixing the errors.

Reset leaves the arch-config checkout intact. Before offering to remove a clone,
it checks the origin, uncommitted and ignored files, stashes, extra worktrees,
submodules and commits absent from local origin refs. It checks again after
confirmation. These checks work offline and cannot detect changes to the remote
since the last fetch.

Setup keeps the first `.ai-bak` for existing app settings. When the current file
matches the setup result, reset restores the original file exactly. In edited JSON it restores
only managed values that still match setup. Edited TOML and commented JSON
stay in place with their backups for manual review. Files without backups
remain in place. T3 theme restoration preserves unrelated preferences.

### Wi-Fi MAC randomization

When `nmcli` is installed, setup sets
`wifi.cloned-mac-address=stable-ssid` for connections that inherit defaults.
Reset removes the drop-in. Neither operation disconnects Wi-Fi or edits saved
profiles. Changes take effect on the next connection.

To clear an existing profile override while keeping its password, run
`nmcli connection modify "PROFILE NAME" wifi.cloned-mac-address ""`
and reconnect. Use `nmcli connection show` to find the profile name.

## Layout

```
etc/          Files copied verbatim to /etc (browser & editor policies)
data/         Data consumed by shell functions (e.g. Firefox pref overrides)
helpers/      Shared shell libraries sourced by setup.sh/reset.sh/tools
home/         Dotfiles, symlinked into $HOME
tools/        Standalone CLI tools, symlinked into /usr/local/bin
setup.sh      Installer
reset.sh      Uninstaller
```

## Tools (`tools/`)

| Command | Purpose |
|---|---|
| `wgm {on,off,add,rm,status}` | WireGuard profile manager (including a built-in Cloudflare WARP profile via `wgcf`) |
| `wpm {add,ls,rm,start,stop,restart}` | Manage `wireproxy` SOCKS5 tunnels as systemd services |
| `timer <duration>` | Fullscreen countdown timer (e.g. `timer 25m`, `timer 1h30m`) |
| `twk [ID ...]` | Preview and apply tweaks. Use `twk --list` for status and `twk -r ID` to revert. |

### Optional system tweaks

Setup and reset leave these settings alone. Revert them before uninstalling
the tools if desired. For application policies, apply overwrites the entire
target file and revert deletes it, including local edits. Restart the affected
application after changing policies.

| ID | Effect |
|---|---|
| 03 | GRUB Nord theme, indefinite menu timeout, OS prober, verbose TTY and recovery entries |
| 08 | Chrome preloading, online spell checking, Talk to Type and Tab Compare off. Nord and uBlock Origin Lite pinned by default with Complete filtering |
| 09 | Brave privacy policies including VPN, Leo and local AI off, and Nord |
| 10 | Firefox policies, Nord and uBlock Origin. **Every startup clears custom trusted sites. Reverting cannot recover them.** |
| 11 | VS Code manual updates, telemetry and feedback off. Extension updates remain configurable. |

Disabling Chrome preloading reduces speculative requests and may slow navigation.
Local spell checking remains available without cloud-assisted suggestions.
To restore the browser defaults for these two settings, remove
`NetworkPredictionOptions` and `SpellCheckServiceEnabled` from the Chrome
policy template and reapply `twk 08`. Use `twk -r 08 09` to remove both policy files.

Run `twk 03` to add or refresh the troubleshooting entries. The normal Linux
entry keeps its kernel arguments.

- **TTY** copies the first regular local Linux entry and boots to a text login
  with the usual system services. It removes `quiet`, `splash` and reduced
  console log levels (`loglevel=0` through `6`) from the copy.
- **Recovery mode** uses GRUB's built-in entry for each local kernel, usually
  under **Advanced options**. It starts a minimal system with a root shell
  (`rescue.target`). Have the root password ready. Networking may need to be
  started manually. Keep essential boot options such as disk unlock parameters
  in `GRUB_CMDLINE_LINUX`. GRUB omits `GRUB_CMDLINE_LINUX_DEFAULT` in recovery.

GRUB status checks the managed settings, executable custom entry script,
theme assets and generated menu. It cannot verify which configuration the
firmware will boot or whether a kernel starts. Use `twk -r 03` to remove the
managed changes and restore the previous recovery setting.

Status reflects local configuration. Partial means a modified or
incomplete configuration. The picker and `twk --list` show missing or changed
settings. Restart the browser and check its policy page to confirm enforcement.
Cinnamon and LightDM are one-time actions. Cinnamon Setup (`twk 01`) uses
CinnamonBg 1.0 to configure and verify the wallpaper slideshow for each monitor.

### Clip Clear

`twk 01` links the [bundled Cinnamon applet](data/cinnamon/applets/clip-clear@jehan593)
to the local applets directory and places it first in the panel's right section.
It follows the [Windows Clip Clear](https://github.com/jehan593/clip-clear) design.
Blue means the clipboard has content. Gray means it is empty. Left-click to
clear it. A green check appears for 1.5 seconds after a confirmed clear.

Hover or right-click for a preview of up to 50 characters, a file name and
count, or image dimensions when available. By default, clearing also empties
the X11 primary selection used for middle-click paste. Right-click and turn off
**Also clear middle-click selection** to keep highlighted text available for pasting.

**Show previews** is on by default. Copied secrets can appear here. Changing
either switch leaves both selections alone. Clip Clear keeps previews in
memory and does not manage clipboard history in other apps.

To disable it, right-click and choose **Remove 'Clip Clear'**. Running
`twk 01` restores the saved panel layout, including Clip Clear.

### Optional OpenSnitch outbound rules

Use `twk 04` for FDM, `05` for Open Video Downloader and bundled helpers,
`06` for Firefox or `07` for Mullvad Browser. These install OpenSnitch and enable
`arch-config-opensnitch.service` with separate rules and no GUI prompts.
Its general firewall is disabled. UFW keeps its current rules. OpenSnitch
still inspects new outbound connections system-wide and allows unmatched
traffic by default. An active or enabled stock daemon prevents installation.
Rules target standard Arch executable paths across users. Set a local proxy
separately and restart the app. Only new connections attributed to matching
executables are covered. Unidentified processes, other builds and earlier
priority rules can bypass this restriction. Verify after firewall reloads.
Revert with e.g. `twk -r 06`. Reverting the last app removes the managed unit and leaves the package installed.

### Tunnel profiles and backups

`wpm add <name> <config> <port>` sets the SOCKS5 listener in a private copy
to `127.0.0.1:<port>`, replacing any imported SOCKS5 address and port. It
rejects duplicate SOCKS5 sections or bindings and runs `wireproxy --configtest`
before installing the copy. The source file and existing tunnels stay unchanged.
Use `wpm rm` to remove a tunnel.

Removing a profile or resetting the tools creates verified, timestamped
backups in `~/Documents/wgm-backup/` or `~/Documents/wpm-backup/`.
Keep these private. They may contain WireGuard keys and WARP credentials.
A failed backup or service teardown leaves the affected configuration in
place. Reset leaves unrelated files and WireProxy units alone.

WGM rejects conflicting files and symlinks in `/etc/wireguard`. It checks
that the selected WireGuard interface and its wg-quick service are active.
This does not verify a peer handshake or internet access. Disconnect requires
a single interface, an active service and an exact copy of the saved profile.
Profile removal and reset also disable stopped instances with matching files.

WGM converts DNS addresses to `resolvectl` hooks only when systemd-resolved
is available. Otherwise, or with mixed search domains, it keeps the original
DNS directives. Native wg-quick DNS handling may require `resolvconf`.

## Shell environment (`home/.bashrc`)

Requires `fzf`, `yay`, `git`, `curl`, `xclip`, `checkupdates`, `paccache`,
`reflector`, and `xdg-open` — falls back to a minimal prompt if any are
missing.

| Command | Purpose |
|---|---|
| `sys` | Uptime, kernel, package count, memory, OS age, battery |
| `syscheck [-v]` | Check system health, list pending `.pacnew` files and show this boot's journal errors. Use `-v` for every entry |
| `cup` | Check packages with `checkupdates` and yay, then Betterfox, cloned repos and this config. Uses a separate Pacman database |
| `upp` | Upgrade all packages (system + AUR) |
| `upc` | Pull the latest arch-config from git |
| `upf` | Validate Betterfox and update registered Firefox profiles with local overrides |
| `uprep` | Rebase cloned repos with automatic stashing. Both `cup` and `uprep` show Git diagnostics for failed checks |
| `upall` | Runs all four independent updates and reports failed steps at the end |
| `up-mirrors` | Validate Reflector output, back up the current list to `/etc/pacman.d/mirrorlist.bak` and restore it if `pacman -Syyu` fails. Package changes are not rolled back |
| `inst` / `inst -refresh` | fzf package installer (Pacman + AUR). Failed refreshes preserve the previous cache |
| `uinst` | fzf package remover. `*` marks explicitly installed packages |
| `cleanup` | Clears pacman/AUR caches, trash, and stale temp files |
| `cons-mode {on,off}` | Toggle ThinkPad/IdeaPad battery conservation mode |
| `trash <path>...` | Freedesktop-Trash-compatible delete |
| `ff [dir]` | fzf file finder, copies the picked path to the clipboard |
| `bpm [args]` | Downloads [brave-profile-manager](https://github.com/jehan593/brave-profile-manager) to a temp file, runs it, then deletes the file on exit |
| `sz [path]` | Disk usage of a file/directory |
| `open [path]` | Wraps `xdg-open` |
| `conf` | Opens the repo in Zed, if installed |
| `rr` | Re-runs the last history command as sudo |
| `\C-h` | Deduplicated fzf history search bound to Ctrl+H |

For clones listed in `helpers/repo-list.sh`, `cup` and `uprep` verify the
checkout path, origin URL and tracking remote before fetching. They skip
unexpected checkouts and report a failure. The Arch configuration checkout
uses its own upstream. Both `upc` and `uprep` check for unresolved files
before and after updating, including conflicts when Git restores local edits.
If a conflict occurs, inspect `git status` and `git stash list` in that
checkout before resolving it and retrying.

`syscheck` validates sudo before starting and reuses an existing session when
available. Cancelling authentication stops the check. Only SMART, the
`/etc` scan and the journal query use sudo. They cannot prompt again mid-run.
An incomplete check shows a warning. The clock row uses the current NTP
status and shows the last successful systemd-timesyncd sync when available.

Journal details show the first timestamp, source and repeat count. Matching
entries of the same severity are grouped, including ACPI lookup errors by
firmware error code. Red marks critical or higher priority, yellow marks
errors. The journal contributes one warning to the summary regardless of
entry count. Use `syscheck -v` or `syscheck --verbose` to see each message.

`upf` checks profiles registered in `$XDG_CONFIG_HOME/mozilla/firefox/profiles.ini`
(normally `~/.config/mozilla/firefox/profiles.ini`).
It saves the previous `user.js` as `user.js.arch-config.bak` next to the
profile file before replacing it. Put persistent changes in
`data/firefox/user-overrides.js`. A bad download leaves the cache and profiles
untouched. When offline, a validated cache is used for comparison only.

## Configuration included

- **Shell**: `.bashrc`, cached Starship initialization, a single WireGuard lookup per prompt and Nord truecolor
  palette
- **Editor**: Neovim loads Telescope on demand. Space then `q` checks for unsaved edits. Space then `Q` discards them.
- **Media**: mpv with automatic hardware decoding (`mpv.conf`, `input.conf`, `scripts/hold-space-2x.lua`)
- **Maintenance**: Topgrade (`topgrade.toml`)
- **Application policies** are optional via `twk 08 09 10 11`.
- **Firefox prefs**: [Betterfox](https://github.com/yokoffing/Betterfox)
  baseline, pruned/extended by `data/firefox/` and applied by `upf`
- Setup disables VS Code experiments, release notes on update and extension recommendations.
- The Cinnamon Setup tweak disables recent-file tracking.
- **App config**: Nord themes for Codex, OpenCode CLI, T3 Code and Zed, plus
  MartianMono fonts in T3 Code/Zed — merged into existing config by `setup.sh`
- Zed requests the Nord extension on launch unless you set
  `auto_install_extensions.nord` to `false`.

## Offline tests

Run these commands from the repository root as a regular user.

```bash
bash tests/tweaks.sh
python3 -B tests/settings.py
bash tests/reliability.sh
bash tests/syscheck.sh
bash tests/installer.sh
```

Regression tests cover package selection and exit codes, failed cache updates,
mirror recovery, tunnel conflicts and DNS, GRUB drift and browser policies.
The reliability suite checks Git updates against disposable local remotes and
tests SOCKS5 imports with simulated WireProxy and systemd commands.
The syscheck suite simulates sudo, hardware readings and journal events.
The installer test uses Bubblewrap to isolate the filesystem and network.
It substitutes test commands for privilege escalation, package installation,
system services and desktop settings. The other tests use temporary directories
and require Bash, Git, Python with tomlkit, and jq.

For Clip Clear, run `bash tests/clip-clear.sh` with Cinnamon, Bubblewrap,
`xorg-server-xvfb` and `xclip` installed. It starts a separate Cinnamon session
with a private display, session bus, home directory and clipboard.
