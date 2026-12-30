"""Apply, remove or check one system-wide application policy."""
from pathlib import Path
import json
import sys
import tempfile

POLICIES = {
    "08": "opt/chrome/policies/managed/arch-config.json",
    "09": "brave/policies/managed/arch-config.json",
    "10": "firefox/policies/policies.json",
    "11": "vscode/policy.json",
}


def differences(expected, actual, prefix=""):
    for key, value in expected.items():
        field = prefix + key
        if key not in actual:
            yield f"missing {field}"
        elif isinstance(value, dict) and isinstance(actual[key], dict):
            yield from differences(value, actual[key], field + ".")
        elif type(value) is not type(actual[key]) or value != actual[key]:
            yield f"changed {field}"
    if actual.keys() - expected.keys():
        yield "extra settings in " + (prefix.rstrip(".") or "policy")


def manage(key, action, root=Path("/")):
    rel = POLICIES[key]
    dest = root / "etc" / rel
    if action == "revert":
        dest.unlink(missing_ok=True)
        return
    content = (Path(__file__).resolve().parents[1] / "etc" / rel).read_bytes()
    if action in ("status", "detail"):
        if not dest.exists():
            return "unapplied"
        installed = dest.read_bytes()
        if installed == content:
            return "applied"
        if action == "status":
            return "partial"
        try:
            actual = json.loads(installed)
            if not isinstance(actual, dict):
                return "partial|expected a JSON object"
        except ValueError:
            return "partial|invalid JSON"
        reasons = list(differences(json.loads(content), actual))
        return "partial|" + (", ".join(reasons) or "file formatting differs")
    if action != "apply":
        raise ValueError(action)
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as tmp:
        staged = Path(tmp.name)
        tmp.write(content)
    try:
        staged.chmod(0o644)
        staged.replace(dest)
    finally:
        staged.unlink(missing_ok=True)


if __name__ == "__main__":
    try:
        status = manage(*sys.argv[1:3])
        if status:
            print(status)
    except (OSError, ValueError, KeyError) as error:
        sys.exit(str(error))
