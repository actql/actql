"""Build an exact actql-sdk wheel and exercise it from fresh installations."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tarfile
import tempfile
import tomllib

from python_sdk_release import release_project_metadata, verify_sdk_wheel


ROOT = Path(__file__).resolve().parents[1]
PACKAGE = 'packages/python-sdk'


def run(*command, cwd=None):
    subprocess.run(command, cwd=cwd, check=True)


def git(*arguments):
    return subprocess.check_output(['git', *arguments], cwd=ROOT)


def version_projection(version):
    output = subprocess.check_output(
        ['node', '--experimental-strip-types', str(ROOT / 'scripts/release-version.mts'), version], cwd=ROOT)
    return json.loads(output)['pythonVersion']


def build_wheel(source, release_version, destination, temporary):
    archive = git('-c', 'tar.umask=0022', 'archive', '--format=tar', source, PACKAGE)
    with tarfile.open(fileobj=io.BytesIO(archive), mode='r:') as snapshot:
        snapshot.extractall(temporary, filter='data')
    stage = temporary / PACKAGE
    manifest = stage / 'pyproject.toml'
    original = manifest.read_bytes()
    project = tomllib.loads(original.decode())['project']
    manifest.write_bytes(release_project_metadata(
        original, 'actql-sdk', project['version'], release_version))
    source_epoch = git('show', '-s', '--format=%ct', source).decode().strip()
    subprocess.run([sys.executable, '-I', '-m', 'pip', '--disable-pip-version-check', 'wheel',
                    '--no-deps', '--wheel-dir', destination, stage],
                   cwd=temporary, env={**os.environ, 'SOURCE_DATE_EPOCH': source_epoch},
                   umask=0o022, check=True)
    wheels = list(destination.glob('actql_sdk-*-py3-none-any.whl'))
    if len(wheels) != 1 or len(list(destination.iterdir())) != 1:
        raise ValueError('Expected exactly one platform-independent actql-sdk wheel')
    wheel = wheels[0]
    verify_sdk_wheel(wheel.read_bytes(), release_version, project)
    return wheel


def accept_wheel(wheel, release_version, interpreters, temporary):
    versions = []
    for index, interpreter in enumerate(interpreters):
        trial = temporary / str(index)
        trial.mkdir()
        environment = trial / 'venv'
        run(interpreter, '-I', '-m', 'venv', environment, cwd=trial)
        python = environment / 'bin/python'
        run(python, '-I', '-m', 'pip', '--disable-pip-version-check', 'install', wheel, cwd=trial)
        run(python, '-I', '-m', 'pip', 'check', cwd=trial)
        run(python, '-I', '-B', ROOT / 'scripts/fixtures/python-sdk-installed-https.py',
            release_version, ROOT / PACKAGE / 'tests/fixtures.py', cwd=trial)
        if index == 0:
            run(python, '-I', '-m', 'pip', '--disable-pip-version-check', 'install', 'mypy==1.19.1', cwd=trial)
            type_fixture = trial / 'python-client-types.py'
            type_fixture.write_bytes((ROOT / 'scripts/fixtures/python-client-types.py').read_bytes())
            run(python, '-I', '-m', 'mypy', '--strict', '--follow-imports=silent',
                '--python-version=3.11', type_fixture, cwd=trial)
        versions.append(subprocess.check_output(
            [python, '-I', '-c', 'import sys; print(sys.version.split()[0])'], text=True).strip())
    return versions


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True)
    parser.add_argument('--version')
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--python', action='append', required=True,
                        help='Additional Python interpreter for installed wheel acceptance')
    args = parser.parse_args()
    if (not re.fullmatch('[0-9a-f]{40}', args.source)
            or git('rev-parse', 'HEAD').decode().strip() != args.source
            or git('status', '--porcelain', '--untracked-files=no')):
        raise ValueError('Expected the exact selected SDK checkout with clean tracked files')
    version = version_projection(args.version or json.loads(git('show', f'{args.source}:package.json'))['version'])
    destination = args.destination.resolve()
    destination.mkdir()
    with tempfile.TemporaryDirectory(prefix='actql-sdk-wheel-') as scratch:
        temporary = Path(scratch)
        wheel = build_wheel(args.source, version, destination, temporary)
        digest = hashlib.sha256(wheel.read_bytes()).hexdigest()
        interpreters = accept_wheel(wheel, version, (sys.executable, *args.python), temporary)
        if hashlib.sha256(wheel.read_bytes()).hexdigest() != digest:
            raise ValueError('SDK wheel changed during acceptance')
    machine = platform.machine()
    producer_platform = f'{sys.platform}-{"x64" if machine == "x86_64" else machine}'
    receipt = {'platform': producer_platform, 'sourceSha': args.source, 'packageName': 'actql-sdk', 'packageVersion': version,
               'wheel': wheel.name, 'wheelSha256': digest,
               'acceptedPythonVersions': interpreters}
    (destination / 'acceptance.json').write_text(json.dumps(receipt, indent=2) + '\n')


if __name__ == '__main__':
    main()
