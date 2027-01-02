"""Manage the GRUB tweak without replacing the user's original settings."""
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys

DEFAULTS = Path("/etc/default/grub")
CUSTOM = Path("/etc/grub.d/40_custom")
HEADER = '#!/bin/sh\nexec tail -n +3 "$0"\n'
KERNEL = re.compile(r"^[ \t]*linux(?:efi|16)?[ \t]+[^\n]+", re.M)
RECOVERY = re.compile(r"-recovery-|--class\s+recovery\b")
RESCUE_ARGS = {"single", "s", "S", "1", "rescue", "systemd.unit=rescue.target"}


def replace_block(text, name, body):
    start = f"# BEGIN arch-config twk {name}"
    end = f"# END arch-config twk {name}"
    pattern = re.compile(rf"^{start}\n.*?^{end}(?:\n|$)", re.M | re.S)
    matches = list(pattern.finditer(text))
    if text.count(start) != len(matches) or text.count(end) != len(matches) or len(matches) > 1:
        raise ValueError(f"Malformed managed block: {name}")
    block = f"{start}\n{body.rstrip()}\n{end}\n" if body else ""
    if matches:
        return pattern.sub(lambda _: block, text)
    return text + ("\n" if text and not text.endswith("\n") and block else "") + block


def linux_entries(config):
    # Only consider local kernels, never entries from os-prober or 40_custom.
    section = re.search(r"(?ms)^### BEGIN [^\n]*/10_linux ###\n(.*?)^### END [^\n]*/10_linux ###", config)
    if not section:
        raise ValueError("No local 10_linux section in generated GRUB config")
    return re.finditer(
        r"""^(?P<indent>[ \t]*)menuentry\s+(?P<title>'[^'\n]*'|"[^"\n]*"|\S+)(?P<opts>[^\n]*\{)[ \t]*\n(?P<body>.*?)^(?P=indent)\}[ \t]*$""",
        section[1], re.M | re.S)


def missing_recovery(config):
    kernels, recovery = set(), set()
    for entry in linux_entries(config):
        for line in KERNEL.findall(entry["body"]):
            _, image, *args = shlex.split(line)
            if not RECOVERY.search(entry["opts"]):
                kernels.add(image)
                continue
            # GRUB's default 'single' selects rescue.target on systemd.
            if "--" in args:
                args = args[:args.index("--")]
            targets = [arg for arg in args if arg.startswith("systemd.unit=")
                       or arg in RESCUE_ARGS or arg in ("emergency", "-b", "2", "3", "4", "5")]
            if targets and targets[-1] in RESCUE_ARGS:
                recovery.add(image)
    return sorted(kernels - recovery)


def tty_kernel(match):
    line = match[0].rstrip()
    if line.endswith("\\"):
        raise ValueError("Cannot safely edit a continued kernel command")
    # Read decoded arguments but copy the original GRUB quoting and escapes.
    lexer = shlex.shlex(line, posix=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    kept, tail = [], ""
    end = 0
    for index, arg in enumerate(lexer):
        start, end = end, lexer.instream.tell()
        if index >= 2:  # Leave the command and kernel path alone.
            if arg == "--":
                tail = " " + line[start:]
                break
            if (arg in ("quiet", "splash") or re.fullmatch(r"loglevel=[0-6]", arg)
                    or arg.startswith("systemd.unit=")):
                continue
        kept.append(line[start:end])
    return "".join(kept).rstrip() + " systemd.unit=multi-user.target" + tail


def tty_entry(config):
    for entry in linux_entries(config):
        opts, body = entry["opts"], entry["body"]
        if RECOVERY.search(opts) or "-fallback-" in opts:
            continue
        if not KERNEL.search(body):
            continue
        # Avoid duplicating the source menu ID, including its conditional option.
        opts = re.sub(r"""(?:\$menuentry_id_option|--id)(?:=|\s+)(?:'[^']*'|"[^"]*"|\S+)""", "", opts)
        title = entry["title"]
        title = title[1:-1] if title.startswith(("'", '"')) else title
        return f"menuentry {shlex.quote(title + ' (TTY)')}{opts}\n" + KERNEL.sub(tty_kernel, body) + "}"
    raise ValueError("No supported local Linux boot entry found")


def theme_settings(theme):
    return "\n".join([
        "GRUB_THEME=" + shlex.quote(str(theme / "theme.txt")),
        "GRUB_TIMEOUT=-1", "GRUB_TIMEOUT_STYLE=menu", "GRUB_DISABLE_OS_PROBER=false",
        "GRUB_DISABLE_RECOVERY=false",
    ])


def status(cfg, source):
    theme = cfg.parent / "themes" / "arch-config-nord"
    marker = theme / ".arch-config-managed"

    def read(path):
        try:
            return path.read_text()
        except FileNotFoundError:
            return ""

    try:
        defaults, custom, config = map(read, (DEFAULTS, CUSTOM, cfg))
        if ("arch-config twk grub-" not in defaults + custom + config
                and not read(marker) and "arch-config-nord/theme.txt" not in config):
            return "unapplied"
        issues = []
        if replace_block(defaults, "grub-settings", theme_settings(theme)) != defaults:
            issues.append("missing or changed GRUB settings")
        else:
            tail = defaults.partition("# END arch-config twk grub-settings")[2]
            for setting in theme_settings(theme).splitlines():
                key = setting.partition("=")[0]
                if re.search(rf"(?m)^\s*(?:export\s+)?{key}=", tail):
                    issues.append(f"later assignment to {key}")
        if not os.access(CUSTOM, os.X_OK):
            issues.append("missing or disabled 40_custom")
        if theme.is_symlink() or read(marker) != "arch-config\n":
            issues.append("missing theme marker")
        if not (source / "theme.txt").is_file():
            return "unknown"
        for path in source.rglob("*"):
            if path.is_file():
                actual = theme / path.relative_to(source)
                if actual.is_symlink() or not actual.is_file() or actual.read_bytes() != path.read_bytes():
                    issues.append(f"missing or changed {path.name}")
                    break
        if not config:
            issues.append("missing grub.cfg")
        else:
            if not re.search(r"(?m)^\s*set theme=.*?/themes/arch-config-nord/theme\.txt\s*$", config):
                issues.append("generated theme missing")
            timeouts = re.findall(r"(?m)^\s*set timeout=(\S+)", config)
            if (not re.search(r"(?m)^\s*set timeout_style=menu\s*$", config)
                    or set(timeouts) != {"-1"}):
                issues.append("generated timeout changed")
            entry = tty_entry(config)
            if replace_block(custom, "grub-tty", entry) != custom:
                issues.append("missing or changed TTY entry")
            if replace_block(config, "grub-tty", entry) != config:
                issues.append("stale generated TTY entry")
            if missing := missing_recovery(config):
                issues.append("missing rescue entry for " + ", ".join(missing))
        return "partial|" + ", ".join(issues) if issues else "applied"
    except OSError:
        return "unknown"
    except ValueError as error:
        return f"partial|{error}"


def manage(mode, cfg, source):
    if not cfg.is_absolute() or not cfg.is_file() or not DEFAULTS.is_file():
        raise ValueError("Expected an existing GRUB config and /etc/default/grub. Set TWK_GRUB_CFG to the active grub.cfg path.")
    apply = mode == "apply"
    if not apply and mode != "revert":
        raise ValueError("Unknown GRUB operation")
    theme = cfg.parent / "themes" / "arch-config-nord"
    marker = theme / ".arch-config-managed"
    original = DEFAULTS.read_text()
    had_custom = CUSTOM.exists()
    custom = CUSTOM.read_text() if had_custom else ""
    if had_custom and not os.access(CUSTOM, os.X_OK) and apply:
        raise ValueError("40_custom is disabled. Enable it before adding a TTY entry.")
    defaults = replace_block(original, "grub-settings", theme_settings(theme) if apply else "")
    if not apply and "# BEGIN arch-config twk grub-settings" not in original:
        print("No managed settings found. Earlier GRUB values cannot be recovered automatically.")
    owned = marker.is_file() and not theme.is_symlink() and marker.read_text() == "arch-config\n"
    if apply and (theme.exists() or theme.is_symlink()) and not owned:
        raise ValueError(f"Refusing to overwrite an unmanaged theme at {theme}")
    if apply and not (source / "theme.txt").is_file():
        raise ValueError(f"Missing theme at {source}")

    created = wrote_defaults = wrote_custom = False
    try:
        if apply and not owned:
            theme.mkdir(parents=True)
            created = True
            shutil.copytree(source, theme, dirs_exist_ok=True)
            marker.write_text("arch-config\n")
        if defaults != original:
            wrote_defaults = True
            DEFAULTS.write_text(defaults)
        entry = ""
        if apply:
            generated = subprocess.check_output(["grub-mkconfig"], text=True)
            entry = tty_entry(generated)
            if missing := missing_recovery(generated):
                raise ValueError("GRUB did not generate a rescue entry for " + ", ".join(missing))
        updated = replace_block(custom if had_custom or not apply else HEADER, "grub-tty", entry)
        if updated != custom:
            wrote_custom = True
            CUSTOM.write_text(updated)
            if not had_custom:
                CUSTOM.chmod(0o755)
        if (created or wrote_defaults or wrote_custom or (not apply and owned)
                or (apply and generated != cfg.read_text())):
            subprocess.run(["grub-mkconfig", "-o", str(cfg)], check=True)
        else:
            print("GRUB configuration unchanged.")
    except BaseException:
        if wrote_defaults:
            DEFAULTS.write_text(original)
        if wrote_custom and had_custom:
            CUSTOM.write_text(custom)
        elif wrote_custom:
            CUSTOM.unlink(missing_ok=True)
        if created:
            shutil.rmtree(theme)
        raise
    if not apply and owned and str(theme) not in defaults:
        shutil.rmtree(theme)


if __name__ == "__main__":
    try:
        mode, cfg, source = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
        if mode == "status":
            print(status(cfg, source))
        else:
            manage(mode, cfg, source)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"GRUB tweak failed: {error}")
