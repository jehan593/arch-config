# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Follow [AGENTS.md](AGENTS.md) for project rules, including the Git history check before every change, proportional edits and the ban on backward compatibility code.

## What this is

Personal Arch Linux configuration for Cinnamon with the Nord theme. `setup.sh` installs packages, links dotfiles and tools, and configures the desktop and system. `reset.sh` selectively undoes managed changes while preserving local edits.

## Layout

```
setup.sh / reset.sh   provisioning and selective reset
helpers/              flat — every shared helper AND every per-tool helper, side by side, no subfolders
tools/                flat — every entry-point script, no subfolders
home/                 mirrors $HOME exactly; every file here gets symlinked to the matching path under ~
etc/                  optional application policies installed by twk 08–11
data/                 static data files consumed by .bashrc functions (e.g. Firefox user.js overrides)
```

There is no per-tool subfolder convention (that was tried and abandoned) — `helpers/` and `tools/` are both intentionally flat, matching the sibling `termux-config` repo's layout.

## Commands

- Follow the [verification rules](AGENTS.md#verification) and [offline tests](README.md#offline-tests). Running `setup.sh` or `reset.sh` directly changes the live system. Use `bash tests/installer.sh` to exercise both in Bubblewrap.
- For sudo paths, systemd units and fzf pickers, use disposable fixtures and assert on output and exit status.
- To pick up `.bashrc` changes in the current shell: `source ~/.bashrc` (aliased to `reload`).

## Architecture

**`ARCH_CONFIG_PATH`** is the backbone. `setup.sh` writes it to `/etc/profile.d/arch-config.sh` pointing at the checkout dir; `.bashrc` and every `tools/*.sh` script source helpers relative to it (`$ARCH_CONFIG_PATH/helpers/...`). Never hardcode the repo path in a tool — always go through this variable.

**`helpers/link-helpers.sh`** is the generic tree-walker both `setup.sh` and `reset.sh` are built on:
- `_each_home_file` walks `home/` and calls a caller-defined `_home_file_action(src, target)` — setup symlinks, reset removes-and-restores-backup.
- `_each_tool_file` walks `tools/*.sh` and calls `_tool_file_action(name, src)` — setup symlinks into `/usr/local/bin/<name>` (name = filename minus `.sh`), reset unlinks.

Read each callback in both scripts when changing link behavior. Reset only removes links that still point to the managed source.

**Printing.** Use `printfc "$COLOR" "fmt" [args]` (or `printfc -n ...` for no trailing newline) from `helpers/printer.sh`. Pass the color directly. Choose the color file by lifecycle stage.
- `helpers/colors-standard.sh` (plain ANSI) — used only by `setup.sh`/`reset.sh`, which run *before* the Nord theme exists.
- `helpers/colors-nord.sh` (Nord truecolor) — used by everything else (`tools/*.sh`, `home/.bashrc`).

Semantic mapping (don't invent a new category, e.g. a separate "info" color — yellow already covers info/in-progress):
- Blue → section headers only. Green → success/completed-action detail. Yellow → warnings, cancellations, empty-but-normal state, in-progress/about-to-happen announcements. Red → errors/failures only. `NORD_SNOW_1` → neutral fact/detail lines, table headers, list bodies. `NORD_POLAR_4` → separators, de-emphasized labels. Plain `CYAN` is reserved solely for the `setup.sh`/`reset.sh` banner box.

**Tool scripts (`tools/*.sh`)** are self-contained CLIs, each following the same shape: source colors/printer/dep-checker (+ its own `*-helper.sh` if one exists), `_test_dependencies` guard at the top, self-elevate via `exec sudo -E bash "$(realpath "$0")" "$@"` if root is needed (see `wgm.sh`/`wpm.sh`), then a `case "$1" in ...)` router at the bottom with a fallback usage block. New tools should follow this same source-guard-router shape.

**Shared state lives under `~/.config/arch-config-files/<tool>/`**, with backups under `~/Documents/<tool>-backup/`. Path construction for each tool is centralized in its `helpers/<tool>-helper.sh` `_​<tool>_set_paths()` function (e.g. `_wgm_set_paths`, `_wpm_set_paths`) — both the live tool and `reset.sh` source this same function rather than each hardcoding paths.

**`home/.bashrc`** is itself one of the mirrored `home/` files (not a special case) — it sources `colors-nord.sh`/`printer.sh`/`dep-checker.sh` via `$ARCH_CONFIG_PATH` and gates most of its functionality behind a `_test_dependencies` check, falling back to a bare `PS1` if required tools are missing.

## Conventions to hold new/edited code to

- **Pair setup changes with a selective reset.** Undo only what setup managed. Preserve existing files, later edits and backups. Keep removal of the dependency and theme package lists manual. The Chaotic-AUR cleanup separately tracks the keyring and mirrorlist packages setup added.
- **Executable bits are committed.** `tools/*.sh` must be `100755` in git, not just locally `chmod +x`'d — otherwise a fresh clone breaks the `/usr/local/bin` symlinks.
- **sudo failure must not fall through.** Any function that shells out to `sudo` and has logic after the failure branch needs an explicit `return 1` on failure — otherwise stale/partial state below can print a contradicting success message (this has been a recurring real bug in `.bashrc` functions like `cup`/`upp`). Prefer `if cmd; then ... else ...; fi` over checking `$?` afterward.
- **Color legibility**: use the normal-intensity 8-color ANSI codes or Nord truecolor as already defined, not bright-ANSI variants (`\e[90m`-`\e[97m`) or ad hoc truecolor — this repo's Nord palette is a deliberate exception already accounted for in `colors-nord.sh`, don't add more one-off hex escapes beside it. The one bright-ANSI exception is `BLUE` in `colors-standard.sh`, which is `\e[1;94m` so setup/reset section headers stay readable on dark palettes without depending on the terminal's bold-becomes-bright setting.
- **Keep helper output usable by callers.** Keep new helpers print-free. Return data on stdout and signal failures through exit status, as `_test_dependencies` does. Entry points format the messages. Existing shared setup and reset routines report progress and accumulate failures through `_record_failure`.
- **Single source of truth**: a value needed by both a setup path and its reset counterpart (package lists, gsettings schema/key pairs, tool paths) lives once in a shared helper file both read, never duplicated.
