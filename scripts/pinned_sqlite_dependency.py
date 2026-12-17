"""Expose the checked-out SQLite Git link as a Moon dependency."""

import hashlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VENDOR = Path("packages/sqlite-binding/vendor/sqlite")
DEPENDENCY = Path(".mooncakes/mizchi/sqlite")
MODULE = "mizchi/sqlite"


def git(cwd, *args):
    return subprocess.check_output(["git", *args], cwd=cwd)


def binding_archive(root):
    entry = git(root, "ls-files", "--stage", "--", str(VENDOR))
    link = re.fullmatch(rb"160000 ([a-f0-9]{40}) 0\t" + str(VENDOR).encode() + rb"\n", entry)
    if link is None:
        raise ValueError("SQLite dependency requires its pinned Git link")
    pin = link[1].decode()
    vendor = root / VENDOR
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
        manifest = (staged / "moon.mod").read_text()
        expected = file_inventory(staged)
        if not dependency.exists():
            try:
                staged.rename(dependency)
            except OSError:
                if not dependency.exists():
                    raise
        if dependency.is_symlink() or file_inventory(dependency) != expected:
            raise ValueError("The local Moon SQLite dependency does not match the pinned Git tree")
    name = re.search(r'^name = "([^"]+)"$', manifest, re.MULTILINE)
    version = re.search(r'^version = "([^"]+)"$', manifest, re.MULTILINE)
    if name is None or name[1] != MODULE or version is None:
        raise ValueError("Unexpected pinned SQLite module identity")
    imports = dict(re.findall(r'^\s*"([^"@]+)@([^"]+)"\s*,?$', manifest, re.MULTILINE))
    entry = {
        "name": MODULE,
        "version": version[1],
        "deps": imports,
        "checksum": hashlib.sha256(archive).hexdigest(),
        "created_at": git(root / VENDOR, "show", "-s", "--format=%cI", pin).decode().strip(),
    }
    index = moon_home / "registry/index/user/mizchi/sqlite.index"
    index.parent.mkdir(parents=True, exist_ok=True)
    rows = index.read_text().splitlines() if index.exists() else []
    selected = [row for row in rows if row.strip() and json.loads(row)["version"] != version[1]]
    selected.append(json.dumps(entry))
    with tempfile.NamedTemporaryFile(mode="w", dir=index.parent, delete=False) as output:
        output.write("\n".join(selected) + "\n")
    os.replace(output.name, index)
    return pin


if __name__ == "__main__":
    print("Pinned SQLite dependency: " + prepare_pinned_sqlite_dependency(
        ROOT, Path(os.environ["MOON_HOME"]),
    ))
