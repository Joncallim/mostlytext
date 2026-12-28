"""Check the staged MostlyText app and prepare its access modes for Finder."""

import json
import os
from pathlib import Path
import stat
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "compliance/tools"))
from compliance import resolve_artifact_link


def fail_walk(error):
    raise error


def set_mode(fd, expected, path):
    os.fchmod(fd, expected)
    if stat.S_IMODE(os.fstat(fd).st_mode) != expected:
        raise SystemExit(f"Unexpected staged app permissions at {path}")


def prepare(app, apply_modes):
    if app.name != "MostlyText.app" or not stat.S_ISDIR(app.lstat().st_mode):
        raise SystemExit("Expected a real staged MostlyText.app directory")
    app = app.resolve(strict=True)
    programs = json.loads((ROOT / "compliance/inventory.json").read_bytes())["artifact"]["macho_files"]
    # Both trees are private, stable copies. Never touch a link target or a
    # file shared with another tree. In particular, never chmod the build root.
    for root, dirs, files, directory in os.fwalk(app, onerror=fail_walk, follow_symlinks=False):
        for name in dirs + files:
            path = Path(root) / name
            relative = path.relative_to(app)
            info = os.stat(name, dir_fd=directory, follow_symlinks=False)
            if stat.S_ISLNK(info.st_mode):
                if info.st_nlink != 1:
                    raise SystemExit(f"Expected an unshared staged app link: {relative}")
                try:
                    resolve_artifact_link(path, app)
                except (OSError, ValueError) as error:
                    phase = "during packaging" if apply_modes else "before signing"
                    raise SystemExit(f"Unsafe staged app link {phase}: {relative}: {error}")
                # macOS checks read permission on a link itself during
                # signature verification, even when its target is readable.
                if apply_modes and sys.platform == "darwin":
                    os.chmod(name, 0o755, dir_fd=directory, follow_symlinks=False)
                    after = os.stat(name, dir_fd=directory, follow_symlinks=False)
                    if not os.path.samestat(info, after) or after.st_nlink != 1 or stat.S_IMODE(after.st_mode) != 0o755:
                        raise SystemExit(f"Unexpected staged app link permissions: {relative}")
            elif not stat.S_ISDIR(info.st_mode):
                if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                    raise SystemExit(f"Expected an unshared staged app file: {relative}")
                if apply_modes:
                    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
                    try:
                        opened = os.fstat(fd)
                        if not os.path.samestat(info, opened) or opened.st_nlink != 1:
                            raise SystemExit(f"Staged app file changed: {relative}")
                        set_mode(fd, 0o755 if relative.as_posix() in programs else 0o644, relative)
                    finally:
                        os.close(fd)
        if apply_modes:
            set_mode(directory, 0o755, root)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("check", "permissions"):
        raise SystemExit("Usage: stage_app.py check|permissions path/to/MostlyText.app")
    prepare(Path(sys.argv[2]), sys.argv[1] == "permissions")
