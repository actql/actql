"""Store the outputs of one selected native dependency build by its inputs."""
from __future__ import annotations

import argparse
import errno
import hashlib
import json
import os
import platform
import subprocess
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

CACHE_ENV = 'ACTQL_NATIVE_DEPENDENCY_CACHE'
MANIFEST = 'inputs-and-artifacts.json'


def cache_root() -> Path:
    if CACHE_ENV in os.environ:
        return Path(os.environ[CACHE_ENV]).expanduser().resolve()
    cache = Path(os.environ.get('XDG_CACHE_HOME', Path.home() / '.cache'))
    return cache / 'actql' / 'native-dependencies'


def input_key(inputs: dict) -> str:
    wire = json.dumps(inputs, sort_keys=True, separators=(',', ':')).encode()
    return hashlib.sha256(wire).hexdigest()


def file_identity(path: Path) -> dict:
    if path.is_symlink() or not path.is_file():
        raise ValueError('Expected a regular native dependency file: ' + str(path))
    with path.open('rb') as stream:
        size = os.fstat(stream.fileno()).st_size
        digest = hashlib.file_digest(stream, 'sha256').hexdigest()
    return {'bytes': size, 'sha256': digest}


def toolchain_identity(target: str, clang: Path, sdk: Path | None) -> dict:
    compiler = subprocess.check_output([str(clang), '--version'], text=True, timeout=10).splitlines()
    if not compiler:
        raise ValueError('Native dependency compiler version is unavailable')
    system = {'sdk': file_identity(sdk / 'SDKSettings.json')} if sdk else {
        'release': platform.freedesktop_os_release(),
    }
    if sdk is None and Path('/usr/bin/dpkg-query').is_file():
        result = subprocess.run(
            ['/usr/bin/dpkg-query', '-W', '-f=${binary:Package}=${Version}\n',
             'libc6-dev', 'linux-libc-dev', 'libgcc-*-dev', 'zlib1g-dev'],
            capture_output=True, text=True, check=False, timeout=10,
        )
        system['developmentPackages'] = sorted(result.stdout.splitlines())
    return {'target': target, 'compiler': compiler[0],
            'compilerFile': file_identity(clang), **system}


def artifact_files(root: Path) -> dict[str, Path]:
    if root.is_symlink() or not root.is_dir():
        raise ValueError('Expected a native dependency artifact directory')
    files = {}
    for path in sorted(root.rglob('*')):
        if path.is_symlink():
            raise ValueError('Native dependency artifact contains an alias')
        if not path.is_dir():
            files[path.relative_to(root).as_posix()] = path
    if not files:
        raise ValueError('Native dependency artifact is empty')
    return files


def copy_artifacts(source: Path, destination: Path, expected: dict | None = None) -> dict:
    files = artifact_files(source)
    if expected is not None and files.keys() != expected.keys():
        raise ValueError('Native dependency artifact inventory differs')
    inventory = {}
    for name, original in files.items():
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(original, target, follow_symlinks=False)
        identity = file_identity(target)
        if expected is not None and identity != expected[name]:
            raise ValueError('Native dependency artifact checksum differs: ' + name)
        inventory[name] = identity
    return inventory


def restore(root: Path, inputs: dict, destination: Path, *,
            required: tuple[str, ...] = ()) -> dict | None:
    """Verify one private copy before letting the consumer see a restored build."""
    if destination.exists() or destination.is_symlink():
        raise ValueError('Native dependency output already exists')
    entry = root / input_key(inputs)
    if entry.is_symlink() or not entry.is_dir():
        return None
    with TemporaryDirectory(prefix='.native-dependency-', dir=destination.parent) as directory:
        stage = Path(directory) / 'artifacts'
        try:
            manifest = entry / MANIFEST
            if manifest.is_symlink() or not manifest.is_file():
                return None
            record = json.loads(manifest.read_bytes())
            if record['inputs'] != inputs or not isinstance(record['artifacts'], dict):
                return None
            if not all(name in record['artifacts'] for name in required):
                return None
            inventory = copy_artifacts(entry / 'artifacts', stage, record['artifacts'])
        except (OSError, ValueError, TypeError, KeyError):
            return None
        stage.rename(destination)
    return inventory


def save(root: Path, inputs: dict, artifacts: Path) -> str:
    """Publish only a complete build, with an atomic rename on the cache volume."""
    root.mkdir(parents=True, exist_ok=True)
    key = input_key(inputs)
    entry = root / key
    with TemporaryDirectory(prefix='.native-dependency-', dir=root) as directory:
        temporary = Path(directory)
        stage = temporary / 'entry'
        inventory = copy_artifacts(artifacts, stage / 'artifacts')
        (stage / MANIFEST).write_text(json.dumps(
            {'inputs': inputs, 'artifacts': inventory}, sort_keys=True, indent=2) + '\n')
        for attempt in range(2):
            try:
                stage.rename(entry)
                return key
            except OSError as error:
                if error.errno not in (errno.EEXIST, errno.ENOTEMPTY, errno.ENOTDIR):
                    raise
                if attempt == 0:
                    try:
                        entry.rename(temporary / 'previous')
                    except FileNotFoundError:
                        pass
                else:
                    # Another complete build won the same key. The builder
                    # still has its own original outputs for this invocation.
                    return key
    raise AssertionError('unreachable native dependency publication')


def ci_keys(target: str, clang: Path, sdk: Path | None) -> dict[str, str]:
    scripts = Path(__file__).resolve().parent
    common_scripts = ['native_dependency_cache.py', 'produce-native-http-tls.py',
                      'produce-native-remote-scoped-runtime.py']
    recipe = json.loads((scripts / 'native-http-component-source.json').read_bytes())
    openssl = {
        'toolchain': toolchain_identity(target, clang, sdk),
        'minimumMacOS': '11.0' if sdk else None,
        'configuration': recipe['ownedOpenSSLSource'],
        'scripts': {name: file_identity(scripts / name) for name in common_scripts},
    }
    lifetime = scripts.parent / 'src/platform_native/http_client'
    resident = {
        'openssl': input_key(openssl), 'configuration': recipe,
        'producer': file_identity(scripts / 'produce-native-http-component.py'),
        'tlsLifetime': {suffix: file_identity(lifetime / ('component_tls_lifetime.' + suffix))
                        for suffix in ('c', 'h')},
    }
    resolver = {'recipe': file_identity(scripts / 'native-model-http-resolver-source.json'),
                'toolchain': openssl['toolchain'], 'minimumMacOS': openssl['minimumMacOS'],
                'producer': resident['producer'], 'cache': file_identity(Path(__file__).resolve())}
    model = {**resident, 'resolver': input_key(resolver)}
    return {'openssl': input_key(openssl), 'c-ares': input_key(resolver),
            'curl-resident': input_key(resident), 'curl-model': input_key(model)}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', required=True, choices=('darwin-arm64', 'linux-x64'))
    parser.add_argument('--clang', required=True, type=Path)
    parser.add_argument('--sdk', type=Path)
    arguments = parser.parse_args()
    if (arguments.target == 'darwin-arm64') != (arguments.sdk is not None):
        parser.error('Darwin requires its selected SDK')
    for role, key in ci_keys(arguments.target, arguments.clang, arguments.sdk).items():
        print(role + '=native-dependency-' + role + '-v1-' + key)
