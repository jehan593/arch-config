"""Merge application settings and undo only values still matching setup."""
import json
import re
import sys
import tomllib
from pathlib import Path

from safe_files import read_file, write_file


def object_only(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError("duplicate JSON key")
    return obj


def parse_json(data):
    text = data.decode() if data and data.strip() else "{}"
    # Mask comments and trailing commas without changing string contents or offsets.
    string = r'"(?:[^"\\]|\\.)*"'
    plain = re.sub(string + r'|//[^\n]*|/\*.*?\*/',
                   lambda m: m[0] if m[0].startswith('"') else " " * len(m[0]), text, flags=re.S)
    plain = re.sub(string + r'|,(?=\s*[\]}])', lambda m: ' ' if m[0] == ',' else m[0], plain)
    obj = json.loads(plain, object_pairs_hook=object_only)
    if not isinstance(obj, dict):
        raise ValueError("expected a JSON object")
    return obj, text, plain


def same(a, b):
    # Python considers True == 1. JSON settings must distinguish those types.
    return (type(a) is type(b) and a == b) or (
        type(a) in (int, float) and type(b) in (int, float) and a == b)


def encode(obj):
    return (json.dumps(obj, indent=2, ensure_ascii=False) + "\n").encode()


def merge_json(data, settings):
    obj, text, plain = parse_json(data)

    # Locate values with the JSON decoder. Edit only managed spans in commented
    # files, including when an object is inline or contains trailing commas.
    decoder = json.JSONDecoder()
    edits = []

    def skip(pos):
        return re.compile(r'\s*').match(plain, pos).end()

    def update(start, target, wanted):
        pos = skip(start + 1)
        for _ in range(len(target)):
            key, end = decoder.raw_decode(plain, pos)
            value_start = skip(skip(end) + 1)
            _, end = decoder.raw_decode(plain, value_start)
            pos = skip(end)
            if plain[pos] == ",":
                pos = skip(pos + 1)
            if key not in wanted:
                continue
            value = wanted[key]
            if isinstance(value, dict):
                if not isinstance(target[key], dict):
                    raise ValueError(f"expected an object for {key}")
                update(value_start, target[key], value)
            elif not same(target[key], value):
                edits.append((value_start, end, json.dumps(value)))
                target[key] = value
        missing = {k: v for k, v in wanted.items() if k not in target}
        if missing:
            body = json.dumps(missing, ensure_ascii=False)[1:-1]
            edits.append((start + 1, start + 1, body + (", " if target else "")))
            target.update(missing)

    update(skip(0), obj, settings)
    if not edits:
        return data
    if text == plain:
        return encode(obj)
    for start, end, replacement in sorted(edits, reverse=True):
        text = text[:start] + replacement + text[end:]
    result = text.encode()
    if json.dumps(parse_json(result)[0], sort_keys=True) != json.dumps(obj, sort_keys=True):
        raise ValueError("could not preserve JSON comments")
    return result


def merge_toml(data, settings):
    import tomlkit
    from collections.abc import MutableMapping

    def merge(target, wanted):
        for key, value in wanted.items():
            if isinstance(value, dict):
                if key not in target:
                    target[key] = tomlkit.table()
                if not isinstance(target[key], MutableMapping):
                    raise ValueError(f"expected a table for {key}")
                merge(target[key], value)
            else:
                target[key] = value

    doc = tomlkit.parse((data or b"").decode())
    merge(doc, tomllib.loads(Path(settings).read_text()))
    result = tomlkit.dumps(doc)
    tomllib.loads(result)
    return result.encode()


def restore_values(current, original, applied):
    for key, value in applied.items():
        if key not in current:
            continue
        if isinstance(value, dict) and isinstance(current[key], dict):
            restore_values(current[key], original.get(key, {}), value)
            if not current[key] and key not in original:
                del current[key]
        elif same(current[key], value):
            if key in original:
                current[key] = original[key]
            else:
                del current[key]


def manage(action, name, path, fmt, settings):
    backup = Path(str(path) + ".ai-bak")
    current = read_file(path)
    original = read_file(backup)
    if action == "reset" and original is None:
        return "none"
    if action not in ("apply", "reset"):
        raise ValueError("unknown operation")
    before = current if action == "apply" else original
    if fmt == "toml":
        expected = merge_toml(before, settings)
    else:
        settings = json.loads(settings)
        if name == "Zed":
            extensions = parse_json(before)[0].get("auto_install_extensions")
            if isinstance(extensions, dict) and extensions.get("nord") is False:
                settings.pop("auto_install_extensions", None)
        expected = merge_json(before, settings)

    if action == "apply":
        if current == expected:
            return "unchanged"
        if current is not None and original is None:
            write_file(backup, current)
        write_file(path, expected)
        return "changed"

    if current == expected:
        write_file(path, original)
    elif current is None or fmt == "toml":
        return "edited"
    else:
        obj, text, plain = parse_json(current)
        old, old_text, old_plain = parse_json(original)
        if text != plain or old_text != old_plain:
            return "edited"
        start = encode(obj)
        restore_values(obj, old, settings)
        if encode(obj) != start:
            write_file(path, encode(obj))
    backup.unlink()
    return "restored" if current == expected else "merged"


if __name__ == "__main__":
    action, name, path, fmt, settings = sys.argv[1:]
    try:
        print(manage(action, name, Path(path), fmt, settings))
    except (ValueError, OSError, ImportError) as error:
        sys.exit(str(error))
