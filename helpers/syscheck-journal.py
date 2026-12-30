"""Turn journalctl JSON records into a count and tab-separated detail rows."""
from datetime import datetime
import json
import re
import sys


def clean(value):
    # journalctl encodes binary fields as byte arrays and repeated fields as lists.
    if isinstance(value, list):
        if all(isinstance(x, int) for x in value):
            value = bytes(value).decode(errors="replace")
        else:
            value = " ".join(map(clean, value))
    return re.sub(r"[\s\x00-\x1f\x7f-\x9f]+", " ", str(value or "")).strip()


def group_message(source, message):
    # Firmware emits a pair of messages per object, with a different USB path
    # on each pair. Keep the two error codes separate and all other text exact.
    if source == "kernel" and message.startswith(("ACPI BIOS Error", "ACPI Error:")):
        if "AE_ALREADY_EXISTS" in message:
            return "ACPI: duplicate firmware object (AE_ALREADY_EXISTS)"
        if "AE_NOT_FOUND" in message:
            return "ACPI: missing firmware object (AE_NOT_FOUND)"
    return message


def report(lines, verbose):
    groups = {}
    total = 0
    for line in lines:
        entry = json.loads(line)
        stamp = datetime.fromtimestamp(int(entry["__REALTIME_TIMESTAMP"]) / 1_000_000)
        priority = int(entry["PRIORITY"])
        source = clean(entry.get("SYSLOG_IDENTIFIER") or entry.get("_COMM")
                       or entry.get("_SYSTEMD_UNIT")) or "unknown"
        message = clean(entry.get("MESSAGE")) or "No message available"
        if not verbose:
            message = group_message(source, message)
        key = (priority, source, message, total if verbose else None)
        if key not in groups:
            groups[key] = [stamp.strftime("%H:%M:%S"), 0]
        groups[key][1] += 1
        total += 1

    print(total, len(groups))
    for (priority, source, message, _), (stamp, count) in groups.items():
        print(priority, stamp, source, count, message, sep="\t")


if __name__ == "__main__":
    try:
        report(sys.stdin, "-v" in sys.argv)
    except (ValueError, TypeError, KeyError, OverflowError, OSError) as exc:
        sys.exit(f"Invalid journal record: {exc}")
