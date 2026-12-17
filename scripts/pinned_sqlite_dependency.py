"""Prepare the pinned Moon binding and its static SQLite link input."""

import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VENDOR = Path("packages/sqlite-binding/vendor/sqlite")
DEPENDENCY = Path(".mooncakes/mizchi/sqlite")
SQLITE_COMPONENT = Path("packages/python-local-runtime/native/sqlite-component")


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
            cwd=root, stdout=sys.stderr, check=True,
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
        subprocess.run([moon, "update"], cwd=root, env=env, stdout=sys.stderr, check=True)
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


def original(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Original SQLite input unavailable: " + str(path))
    contents = path.read_bytes()
    return {"path": str(path), "bytes": len(contents), "sha256": hashlib.sha256(contents).hexdigest()}


def compile_pinned_journal_sqlite(root, run, destination, clang, archiver, sdk, supplied_archive):
    component = root / SQLITE_COMPONENT
    recipe_file = component / "source.json"
    prepare_file = component / "prepare.py"
    recipe = json.loads(recipe_file.read_text())
    unpack = runpy.run_path(str(prepare_file))["read_upstream"]
    supplied_archive = supplied_archive.resolve(strict=True)
    archive_original = original(supplied_archive)
    compiled = destination / "sqlite-binding"
    compiled.mkdir()
    files = unpack(supplied_archive, recipe["upstream"])
    if original(supplied_archive) != archive_original:
        raise ValueError("Selected SQLite archive changed during extraction")
    for name, contents in files.items():
        (compiled / name).write_bytes(contents)
    object_file = compiled / "sqlite3.o"
    archive_file = compiled / "libsqlite3.a"
    target_flags = ["-isysroot", str(sdk), "-mmacosx-version-min=11.0"] if sdk else []
    compile_flags = ["-D" + definition for definition in recipe["static_defines"]]
    run([str(clang), *target_flags, recipe["optimization"], *compile_flags,
         "-c", str(compiled / "sqlite3.c"), "-o", str(object_file)])
    run([str(archiver), "rcs", str(archive_file), str(object_file)])
    return archive_file, {
        supplied_archive, recipe_file, prepare_file, compiled / "sqlite3.c",
        compiled / "sqlite3.h", object_file, archive_file,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command")
    native = commands.add_parser("native-archive")
    for option in ("destination", "clang", "archiver", "archive"):
        native.add_argument("--" + option, type=Path, required=True)
    native.add_argument("--sdk", type=Path)
    args = parser.parse_args()
    pin = prepare_pinned_sqlite_dependency(ROOT, Path(os.environ["MOON_HOME"]))
    if args.command is None:
        print("Pinned SQLite dependency: " + pin)
        return

    def run(arguments):
        subprocess.run(arguments, cwd=ROOT, stdout=subprocess.DEVNULL, check=True)

    library, _ = compile_pinned_journal_sqlite(
        ROOT, run, args.destination, args.clang, args.archiver, args.sdk, args.archive,
    )
    print(json.dumps({
        "gitlink": pin, "library": original(library),
        "header": original(library.with_name("sqlite3.h")),
    }))


if __name__ == "__main__":
    main()
