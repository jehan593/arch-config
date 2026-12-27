"""Apply, remove or check one system-wide application policy."""
from pathlib import Path
import sys
import tempfile

POLICIES = {
    "08": "opt/chrome/policies/managed/arch-config.json",
    "09": "brave/policies/managed/arch-config.json",
    "10": "firefox/policies/policies.json",
    "11": "vscode/policy.json",
}


def manage(key, action, root=Path("/")):
    rel = POLICIES[key]
    dest = root / "etc" / rel
    if action == "revert":
        dest.unlink(missing_ok=True)
        return
    content = (Path(__file__).resolve().parents[1] / "etc" / rel).read_bytes()
    if action == "status":
        if not dest.exists():
            return "unapplied"
        return "applied" if dest.read_bytes() == content else "partial"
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
