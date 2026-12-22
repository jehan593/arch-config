# arch-config

Personal Arch Linux system configuration: a single `setup.sh` that takes a
fresh install to a fully configured desktop (theme, packages, dotfiles,
browser/editor policies) and a matching `reset.sh` that undoes it.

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
from inside the checkout. To undo everything it did:

```bash
bash ~/arch-config/reset.sh
```

## What `setup.sh` does

1. Sets `ARCH_CONFIG_PATH` system-wide (`/etc/profile.d/arch-config.sh`).
   The same profile script opts PowerShell and the .NET CLI out of telemetry.
2. Symlinks everything under `home/` into `$HOME`, backing up any existing
   file it would overwrite once (`<file>.arch-config.bak`). GTK4 theme links
   follow the same rule. If a local replacement and a backup both exist,
   setup keeps both and skips that link. Reset restores the backup only
   for links still pointing to the managed source. Older timestamped backups
   are recognized, with the latest used when no fixed backup exists.
3. Symlinks everything under `tools/` into `/usr/local/bin`.
4. Copies everything under `etc/` into `/etc`, mirroring the same path
   (e.g. `etc/brave/policies/managed/arch-config.json` →
   `/etc/brave/policies/managed/arch-config.json`).
5. Installs `yay` and enables the Chaotic-AUR repo if not already present.
6. Installs the package list in `helpers/pkg-list.sh` plus theme packages.
7. Adds a passwordless-sudo rule scoped to `updatedb` only.
8. Enables `Color`/`ILoveCandy` in `pacman.conf`.
   Setup disables an enabled pkgstats timer. Reset re-enables and starts it only if setup disabled it.
9. Clones every repo in `helpers/repo-list.sh` into `$HOME` (currently the
   [wallpapers repo](https://github.com/jehan593/my-wallpapers) →
   `~/Pictures/my-wallpapers`, plus several browser-extension repos →
   `~/browser-extensions`).
10. Installs the Nord GTK/icon/cursor theme and applies it via `gsettings`.
    Qt 5 and Qt 6 use the upstream Nordic Kvantum theme. Setup verifies missing files from a pinned upstream revision and records original qt5ct, qt6ct and Kvantum settings once. Reset preserves later edits.

`reset.sh` reverses each of these in turn (with confirmation prompts before
anything destructive) and leaves the repository checkout itself untouched.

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

WGM checks for matching copies in `/etc/wireguard` before profile removal
and reset. It disables even stopped wg-quick instances with matching configs
and leaves differing copies alone.

## Shell environment (`home/.bashrc`)

Requires `fzf`, `yay`, `git`, `curl`, `xclip`, `checkupdates`, `paccache`,
`reflector`, and `xdg-open` — falls back to a minimal prompt if any are
missing.

| Command | Purpose |
|---|---|
| `sys` | Uptime, kernel, package count, memory, OS age, battery |
| `cup` | Check for updates: pacman/AUR packages, Betterfox, cloned repos, this config |
| `upp` | Upgrade all packages (system + AUR) |
| `upc` | Pull the latest arch-config from git |
| `upf` | Refresh Firefox prefs from Betterfox + local overrides (skips if unchanged) |
| `uprep` | Pull updates for all cloned repos (stashes local changes) |
| `upall` | Runs `upp`, `upf`, `uprep`, `upc` together |
| `up-mirrors` | Refresh pacman mirrors with reflector |
| `inst` / `inst -refresh` | fzf package installer (Pacman + AUR) |
| `uinst` | fzf package remover, flags explicitly-installed packages |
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

## Configuration included

- **Shell**: `.bashrc`, Starship prompt (`starship.toml`), Nord truecolor
  palette
- **Editor**: Neovim (`init.lua`)
- **Media**: mpv (`mpv.conf`, `input.conf`, `scripts/hold-space-2x.lua`)
- **Maintenance**: Topgrade (`topgrade.toml`)
- **Browser policy**: Brave, Chrome, Firefox (telemetry/tracking disabled,
  uBlock Origin and the Nord theme pinned), VS Code — installed system-wide via
  `etc/`
- **Firefox prefs**: [Betterfox](https://github.com/yokoffing/Betterfox)
  baseline, pruned/extended by `data/firefox/` and applied by `upf`
- Setup disables VS Code experiments, release notes on update and extension recommendations.
- The Cinnamon Setup tweak disables recent-file tracking.
- **App config**: Nord themes for Codex, OpenCode CLI, T3 Code and Zed, plus
  MartianMono fonts in T3 Code/Zed — merged into existing config by `setup.sh`