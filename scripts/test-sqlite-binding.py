"""Build and exercise the pinned SQLite binding on Node or Native."""

import argparse
import io
import json
import os
from pathlib import Path
import re
import runpy
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "packages/sqlite-binding"
BINDING = PACKAGE / "vendor/sqlite"
SQLITE_COMPONENT = ROOT / "packages/python-local-runtime/native/sqlite-component"


def run(command, *, cwd=None, env=None, capture=False):
    return subprocess.run(
        command, cwd=cwd, env=env, check=True, stdout=subprocess.PIPE if capture else None
    ).stdout


def stage_binding(workspace):
    path = str(BINDING.relative_to(ROOT))
    gitlink = run(["git", "ls-files", "--stage", "--", path], cwd=ROOT, capture=True)
    expected = re.fullmatch(rb"160000 ([0-9a-f]{40}) 0\t" + re.escape(path.encode()) + rb"\n", gitlink)
    if not expected:
        raise ValueError("SQLite binding submodule requires an exact Git link")
    commit = expected[1].decode()
    selected = run(["git", "rev-parse", "--verify", "HEAD^{commit}"], cwd=BINDING, capture=True)
    if selected.decode().strip() != commit:
        raise ValueError("SQLite binding checkout does not match its Git link")
    if run(["git", "status", "--porcelain"], cwd=BINDING, capture=True):
        raise ValueError("SQLite binding submodule must have a clean working tree")

    archive = run(["git", "archive", "--format=tar", commit], cwd=BINDING, capture=True)
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:") as source:
        source.extractall(workspace / "vendor/sqlite", filter="data")
    print(f"SQLite binding source: {commit}", flush=True)
    for name in ("moon.mod", "moon.work", "NOTICE"):
        shutil.copyfile(PACKAGE / name, workspace / name)
    shutil.copytree(PACKAGE / "src", workspace / "src")
    return workspace / "src"


def link_native(workspace, app, sqlite_archive, env):
    recipe = json.loads((SQLITE_COMPONENT / "source.json").read_bytes())
    pin = recipe["upstream"]
    verifier = runpy.run_path(str(SQLITE_COMPONENT / "prepare.py"))
    source = workspace / "amalgamation"
    source.mkdir()
    for name, content in verifier["read_upstream"](sqlite_archive.resolve(), pin).items():
        (source / name).write_bytes(content)

    obj = workspace / "sqlite3.o"
    archive = workspace / "libsqlite3.a"
    run([
        env.get("CC", "cc"), recipe["optimization"],
        *("-D" + flag for flag in recipe["static_defines"]),
        "-c", source / "sqlite3.c", "-o", obj,
    ])
    run([env.get("AR", "ar"), "rcs", archive, obj])
    env["CPATH"] = str(source)
    env["ACTQL_SQLITE_TEST_SOURCE_ID"] = pin["source_id"]
    with (app / "moon.pkg").open("a") as manifest:
        flags = json.dumps(shlex.quote(str(archive)))
        manifest.write(f'\noptions(link: {{ "native": {{ "cc-link-flags": {flags} }} }})\n')
    print(f"Verified upstream SQLite {pin['version']}: {pin['source_id']}", flush=True)


def check_native_link(workspace):
    executable = (
        workspace / "_build/native/debug/test/actql/sqlite_binding/sqlite_binding.blackbox_test.exe"
    )
    command = ["otool", "-L"] if os.uname().sysname == "Darwin" else ["readelf", "-d"]
    dependencies = run(command + [executable], capture=True).decode()
    undefined = run(["nm", "-u", executable], capture=True).decode()
    if "libsqlite3" in dependencies.lower() or re.search(r"\b_?sqlite3_", undefined):
        raise ValueError("Native binding resolved SQLite outside the pinned archive")
    print("Native test executable links the SQLite archive without SQLite external imports", flush=True)


def build_and_test(workspace, target, sqlite_archive):
    journal = workspace / "journal #?%2F café.sqlite3"
    env = {
        **os.environ,
        "ACTQL_SQLITE_TEST_SOURCE_ID": "",
        "ACTQL_SQLITE_TEST_JOURNAL_PATH": str(journal),
    }
    package = stage_binding(workspace)
    if target == "native":
        link_native(workspace, package, sqlite_archive, env)
    result = run([
        "moon", "test", "--target", target, "--verbose",
        "--package", "actql/sqlite_binding", "--file", "database_test.mbt",
    ], cwd=workspace, env=env, capture=True).decode()
    print(result, end="", flush=True)
    if "Total tests: 4, passed: 4, failed: 0." not in result:
        raise ValueError("Expected all four SQLite binding tests to pass")
    if journal.with_name(journal.name + ".missing").exists():
        raise ValueError("Opening a missing Journal created a database file")
    if target == "native":
        check_native_link(workspace)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", choices=["js", "native"], required=True)
    parser.add_argument("--sqlite-archive", type=Path)
    parser.add_argument("--output", type=Path, help="Retain the built workspace at a new path")
    args = parser.parse_args()
    if (args.target == "native") != (args.sqlite_archive is not None):
        parser.error("--sqlite-archive is required for Native and unused for JS")

    if args.output is None:
        with tempfile.TemporaryDirectory(prefix="actql-sqlite-binding-") as temporary:
            build_and_test(Path(temporary).resolve(), args.target, args.sqlite_archive)
    else:
        workspace = args.output.absolute()
        workspace.mkdir()
        try:
            build_and_test(workspace.resolve(), args.target, args.sqlite_archive)
        except BaseException:
            shutil.rmtree(workspace)
            raise


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.stdout:
            sys.stdout.buffer.write(error.stdout)
        raise SystemExit(error.returncode) from error
