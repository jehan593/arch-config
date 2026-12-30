"""File operations shared by setup, reset and Firefox updates."""
from pathlib import Path
import os
import tempfile


def check_target(path):
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise ValueError(f"expected a regular file at {path}")


def read_file(path):
    check_target(path)
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def write_file(path, data):
    """Stage in the target directory. Keep the old file intact on failure."""
    check_target(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        tmp = Path(stream.name)
        try:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
            stream.close()
            tmp.replace(path)
        finally:
            tmp.unlink(missing_ok=True)
