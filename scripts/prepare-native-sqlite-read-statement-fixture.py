"""Compile only the private actor; its component is the job's verified input."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def prepare(destination: Path, moon: Path, clang: Path, sdk: Path) -> Path:
    if sys.platform != 'darwin' or destination.exists():
        raise ValueError('Select the existing macOS Native route and a fresh actor directory')
    destination.mkdir()
    flags = [str(clang), '-std=c11', '-O0', '-DACTQL_SCOPED_READ_ALLOCATOR',
             '-DACTQL_NATIVE_COMMAND_STANDARD_MEMORY', '-DACTQL_SQLITE_NATIVE_READ_CUSTODY',
             '-DACTQL_FILE_NATIVE_READ_CUSTODY',
             '-isysroot', str(sdk), '-I' + str(moon / 'include'),
             '-I' + str(ROOT / 'packages/python-local-runtime/native/pre-root')]
    commands = []

    def run(name, command):
        result = subprocess.run(command, cwd=ROOT, capture_output=True, timeout=30)
        (destination / (name + '.stdout')).write_bytes(result.stdout)
        (destination / (name + '.stderr')).write_bytes(result.stderr)
        commands.append({'name': name, 'command': command, 'exitCode': result.returncode})
        (destination / 'commands.json').write_text(json.dumps(commands, indent=2) + '\n')
        if result.returncode:
            sys.stderr.buffer.write(result.stderr)
            raise ValueError('Private read-statement actor compilation failed: ' + name)

    actor = ROOT / 'packages/python-local-runtime/native/sqlite-component/fixtures/read_statement.c'
    filesystem = ROOT / 'src/platform_native/filesystem/filesystem_stub.c'
    binary = destination / 'read-statement'
    run('link', [*flags, '-Wl,-dead_strip', '-Wl,-exported_symbol,_main',
        '-Wl,-exported_symbol,_actql_native_read_is_current', '-pthread',
        str(actor), str(filesystem), str(moon / 'lib/runtime/runtime.c'), '-o', str(binary)])
    return binary


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--moon-home', type=Path, required=True)
    parser.add_argument('--clang', type=Path, required=True)
    parser.add_argument('--sdk', type=Path, required=True)
    args = parser.parse_args()
    print(prepare(args.destination, args.moon_home, args.clang, args.sdk))
