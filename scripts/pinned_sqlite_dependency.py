"""Expose the checked-out SQLite Git link as a Moon dependency."""

import hashlib
import io
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VENDOR = Path("packages/sqlite-binding/vendor/sqlite")
DEPENDENCY = Path(".mooncakes/mizchi/sqlite")


def git(cwd, *args):
    return subprocess.check_output(["git", *args], cwd=cwd)


def binding_archive(root):
    entry = git(root, "ls-files", "--stage", "--", str(VENDOR))
    link = re.fullmatch(rb"160000 ([a-f0-9]{40}) 0\t" + str(VENDOR).encode() + rb"\n", entry)
    if link is None:
        raise ValueError("SQLite dependency requires its pinned Git link")
    pin = link[1].decode()
    vendor = root / VENDOR
    if not (vendor / ".git").exists():
        subprocess.run(
            ["git", "submodule", "update", "--init", "--depth", "1", "--", str(VENDOR)],
            cwd=root, check=True,
        )
    if git(vendor, "rev-parse", "HEAD").decode().strip() != pin or git(vendor, "status", "--porcelain"):
        raise ValueError("Initialize the clean, pinned SQLite submodule before preparing the dependency")
    return pin, git(vendor, "archive", "--format=tar", pin)


def file_inventory(root):
    return {
        str(path.relative_to(root)): (
            ("link", os.readlink(path)) if path.is_symlink()
            else ("file", hashlib.sha256(path.read_bytes()).hexdigest())
        )
        for path in root.rglob("*") if path.is_symlink() or path.is_file()
    }


def prepare_pinned_sqlite_dependency(root, moon_home):
    pin, archive = binding_archive(root)
    dependency = root / DEPENDENCY
    dependency.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dependency.parent, prefix="pinned-sqlite-") as temporary:
        staged = Path(temporary) / "source"
        staged.mkdir()
        with tarfile.open(fileobj=io.BytesIO(archive), mode="r:") as source:
            source.extractall(staged, filter="data")
        expected = file_inventory(staged)
        if not dependency.exists():
            try:
                staged.rename(dependency)
            except OSError:
                if not dependency.exists():
                    raise
    verify_dependency(dependency, expected)
    moon = moon_home / "bin/moon"
    env = {**os.environ, "MOON_HOME": str(moon_home)}
    if not (moon_home / "registry/index/.git").exists():
        subprocess.run([moon, "update"], cwd=root, env=env, check=True)
    # Resolve the binding's dependencies before callers use --frozen. Moon
    # keeps the exact-version source already present in the workspace cache.
    subprocess.run(
        [moon, "check", "--target", "js", "--dry-run", "packages/sqlite-binding/src"],
        cwd=root, env=env, stdout=subprocess.DEVNULL, check=True,
    )
    verify_dependency(dependency, expected)
    return pin


def verify_dependency(dependency, expected):
    if dependency.is_symlink() or file_inventory(dependency) != expected:
        raise ValueError("The local Moon SQLite dependency does not match the pinned Git tree")


if __name__ == "__main__":
    print("Pinned SQLite dependency: " + prepare_pinned_sqlite_dependency(
        ROOT, Path(os.environ["MOON_HOME"]),
    ))
