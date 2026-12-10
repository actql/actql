"""Copy and verify the derived read allocator closure; never build or load it."""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import re
from pathlib import Path
import stat
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
COMMAND = HERE.parents[3] / 'src/platform_native/host_bootstrap'
COMMAND_HEADERS = {'owned_capacity.h', 'owned_region.h'}


def _identity(value: os.stat_result) -> tuple[int, int, int, int, int]:
    return (value.st_dev, value.st_ino, value.st_size, value.st_mtime_ns, value.st_ctime_ns)


def _relative(value: str) -> Path:
    path = Path(value)
    if path.is_absolute() or not path.parts or any(p in {'.', '..'} for p in path.parts):
        raise ValueError('Invalid source closure path')
    return path


MAXIMUM = 2 * 1024 * 1024


def _entry(data: bytes) -> dict[str, object]:
    return {'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}


def _read(root: Path, name: str, expected: dict[str, object] | None = None) -> bytes:
    """Read one regular file. Only toolchain inputs and fresh copies carry an identity."""
    path = root
    for part in _relative(name).parts:
        path = path / part
        if path.is_symlink():
            raise ValueError('Symlink source closure input')
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        size = before.st_size if expected is None else expected.get('bytes')
        if (type(size) is not int or not 0 < size <= MAXIMUM
                or not stat.S_ISREG(before.st_mode) or before.st_size != size):
            raise ValueError('Source closure size mismatch')
        data = bytearray()
        while len(data) <= size:
            chunk = os.read(fd, min(65536, size + 1 - len(data)))
            if not chunk:
                break
            data.extend(chunk)
        after = os.fstat(fd)
        if (_identity(before) != _identity(after) or len(data) != size
                or (expected is not None
                    and hashlib.sha256(data).hexdigest() != expected.get('sha256'))):
            raise ValueError('Source closure digest mismatch')
        return bytes(data)
    finally:
        os.close(fd)


def scoped_runtime_originals(provider: Path = HERE, *,
                             moonbit: Path | None = None) -> dict[str, dict[str, object]]:
    """Return the exact MoonBit runtime C roster, optionally checking its original bytes."""
    manifest = json.loads((provider / 'scoped-read-source.json').read_bytes())
    originals = {}
    for item in manifest['inputs']:
        path = item['path']
        if item['root'] != 'moonbit' or not path.startswith('lib/runtime/'):
            continue
        match = re.fullmatch(r'lib/runtime/([a-zA-Z0-9_-]+\.c)', path)
        if (match is None or item['output'] != match[1] or match[1] in originals
                or type(item['bytes']) is not int or not 0 < item['bytes'] <= MAXIMUM
                or not re.fullmatch(r'[0-9a-f]{64}', item['sha256'])):
            raise ValueError('Invalid or duplicate MoonBit runtime original')
        identity = {'bytes': item['bytes'], 'sha256': item['sha256']}
        if moonbit is not None:
            _read(moonbit, path, identity)
        originals[match[1]] = identity
    if not originals:
        raise ValueError('No MoonBit runtime originals')
    return originals


def _select_target(manifest: dict[str, object], target: str | None) -> dict[str, object]:
    """Select pinned bytes only; target selection grants no execution authority."""
    selected = copy.deepcopy(manifest)
    if target is None or target == manifest['target']:
        return selected
    if target not in ('aarch64-unknown-linux-gnu', 'x86_64-unknown-linux-gnu'):
        raise ValueError('Unknown source closure target')
    variant = manifest.get('source_targets', {}).get(target)
    extra = ['ACTQL_NATIVE_LINUX_X64_BUNDLE_ENTRY'] if target.startswith('x86_64-') else []
    if (type(variant) is not dict
            or set(variant) != {'deployment_target', 'required_defines', 'binary_inputs', 'required_source_parameters'}
            or variant['required_source_parameters'] != ['ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS']
            or variant['deployment_target'] is not None
            or variant['required_defines'] != [*manifest['required_defines'],
                                               '_GNU_SOURCE',
                                               'ACTQL_NATIVE_OWNED_LINUX_PROCESS_DOMAIN', *extra]
            or set(variant['binary_inputs']) != {'lib/libmoonbitrun.o', 'lib/libbacktrace.a'}):
        raise ValueError('Invalid selected source target recipe')
    replaced = set()
    for item in selected['inputs']:
        if item['root'] == 'moonbit' and item['path'] in variant['binary_inputs']:
            expected = variant['binary_inputs'][item['path']]
            if set(expected) != {'bytes', 'sha256'}:
                raise ValueError('Invalid selected binary identity')
            item.update(expected)
            replaced.add(item['path'])
    if replaced != set(variant['binary_inputs']):
        raise ValueError('Incomplete selected binary inputs')
    selected.update(target=target, deployment_target=None,
                    required_defines=variant['required_defines'],
                    required_source_parameters=variant['required_source_parameters'])
    return selected


def prepare(moonbit: Path, destination: Path, *, provider: Path = HERE,
            target: str | None = None) -> dict[str, object]:
    """Publish only a fully verified copy. No installed source is overwritten."""
    if destination.exists() or destination.is_symlink():
        raise ValueError('Source closure destination already exists')
    selected = (provider.resolve(), moonbit.resolve())
    if any(destination.resolve().is_relative_to(root) for root in selected):
        raise ValueError('Source closure cannot overwrite selected inputs')
    raw = (provider / 'scoped-read-source.json').read_bytes()
    manifest = json.loads(raw)
    if (manifest['status'] != 'review-source-only' or manifest['normal_profile'] is not None
            or manifest['installed_supplier'] is not False):
        raise ValueError('Source closure is not a review-only recipe')
    manifest = _select_target(manifest, target)
    names = manifest['outputs']
    if (type(names) is not list or any(type(name) is not str for name in names)
            or len(set(names)) != len(names)):
        raise ValueError('Invalid derived source closure members')
    # Repository files are read as they are. Only MoonBit toolchain inputs,
    # which this repository does not own, keep a pinned identity.
    patch = _read(provider, manifest['patch']['path'])
    originals: dict[str, bytes] = {}
    for item in manifest['inputs']:
        if item['root'] not in {'provider', 'command', 'moonbit'}:
            raise ValueError('Unknown source closure root')
        output = str(_relative(item['output']))
        if len(Path(output).parts) != 1 or output in originals:
            raise ValueError('Duplicate or nested source closure output')
        if item['root'] == 'command':
            if item['path'] != output or output not in COMMAND_HEADERS:
                raise ValueError('Unknown shared Native command header')
            originals[output] = _read(COMMAND, output)
        elif item['root'] == 'provider':
            originals[output] = _read(provider, item['path'])
        else:
            originals[output] = _read(moonbit, item['path'], item)
    # Patch only disposable copies. The exact derived member set is checked
    # before publishing.
    with tempfile.TemporaryDirectory(prefix='actql-scoped-read-') as temporary:
        stage = Path(temporary)
        for name, data in originals.items():
            (stage / name).write_bytes(data)
        result = subprocess.run(['git', 'apply', '--no-index', '-'], input=patch,
                                cwd=stage, capture_output=True, timeout=10)
        if result.returncode:
            raise ValueError('Source closure patch does not apply: ' + result.stderr.decode())
        if {p.name for p in stage.iterdir()} != set(names):
            raise ValueError('Unexpected derived source closure member')
        outputs = {name: _read(stage, name) for name in names}
    identities = {name: _entry(data) for name, data in outputs.items()}
    record = {
        'status': 'review-source-only', 'target': manifest['target'],
        'deployment_target': manifest['deployment_target'],
        'recipe_sha256': hashlib.sha256(raw).hexdigest(),
        'patch_sha256': hashlib.sha256(patch).hexdigest(),
        'required_defines': manifest['required_defines'], 'outputs': identities,
        'normal_profile': None, 'installed_supplier': False,
        'compiled': 0, 'loaded': 0, 'public_e2e': 0,
    }
    if 'required_source_parameters' in manifest:
        record['required_source_parameters'] = manifest['required_source_parameters']
    destination.mkdir(parents=True, exist_ok=False)
    for name, data in outputs.items():
        with (destination / name).open('xb') as stream:
            stream.write(data)
    for name, expected in identities.items():
        _read(destination, name, expected)
    # Completion metadata is last. A partial I/O failure is not a usable stage.
    with (destination / 'scoped-read-stage.json').open('x') as stream:
        stream.write(json.dumps(record, indent=2) + '\n')
    return record


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--moonbit', type=Path, required=True)
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--target', choices=['aarch64-apple-darwin',
                                              'aarch64-unknown-linux-gnu',
                                              'x86_64-unknown-linux-gnu'])
    args = parser.parse_args(argv)
    print(json.dumps(prepare(args.moonbit, args.destination, target=args.target)))


if __name__ == '__main__':
    main()
