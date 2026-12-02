"""Install a verified ordinary wheel cohort into a fresh, external consumer."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
from urllib.parse import unquote, urlsplit

from python_release_cohort import select_release_version, verify_built_cohort


MAX_REPORT_BYTES = 4 * 1024 * 1024
OFFICIAL_WHEEL = re.compile(
    r'https://files[.]pythonhosted[.]org/packages/[a-f0-9]{2}/[a-f0-9]{2}/[a-f0-9]+/[A-Za-z0-9_.+-]+[.]whl')


def wheel_resolutions(report: dict) -> dict[str, tuple[str, str, str]]:
    if report.get('version') != '1' or type(report.get('install')) is not list or not report['install']:
        raise ValueError('Expected a complete pip installation report')
    resolutions = {}
    for item in report['install']:
        name = re.sub(r'[-_.]+', '-', item['metadata']['name']).lower()
        version = item['metadata']['version']
        info = item['download_info']
        url, sha = info['url'], info['archive_info']['hashes']['sha256']
        if (not re.fullmatch(r'[a-z0-9]+(?:-[a-z0-9]+)*', name) or name in resolutions
                or not re.fullmatch(r'[a-f0-9]{64}', sha)
                or item.get('is_yanked') is not False or type(version) is not str or not version):
            raise ValueError('Invalid or duplicate pinned wheel resolution')
        resolutions[name] = (version, url, sha)
    return resolutions


def pinned_resolutions(producer: dict, cohort: dict, directory: Path) -> dict[str, tuple[str, str, str]]:
    platform_key = (producer.get('environment', {}).get('sys_platform'),
                    producer.get('environment', {}).get('platform_machine'))
    if (platform_key != (sys.platform, platform.machine())
            or producer['environment'].get('python_version') != f'{sys.version_info.major}.{sys.version_info.minor}'
            or producer['environment'].get('implementation_name') != sys.implementation.name):
        raise ValueError('Wheel producer used another platform or Python binding')
    resolutions = wheel_resolutions(producer)
    first_party = {wheel['distribution']: wheel for wheel in cohort['wheels']}
    if not first_party.keys() < resolutions.keys():
        raise ValueError('Producer report omits the wheel dependency closure')
    pinned = {}
    for name, (version, url, sha) in resolutions.items():
        if name in first_party:
            wheel = first_party[name]
            original = urlsplit(url)
            if (original.scheme != 'file' or original.netloc or original.query or original.fragment
                    or Path(unquote(original.path)).name != wheel['file']
                    or version != cohort['package_version'] or sha != wheel['sha256']):
                raise ValueError('Producer installation differs from the original ActQL wheel')
            url = (directory / 'wheels' / wheel['file']).as_uri()
        elif name.startswith('actql') or not OFFICIAL_WHEEL.fullmatch(url):
            raise ValueError('Expected the exact official dependency wheel URL')
        pinned[name] = (version, url, sha)
    return pinned


def install_built_cohort(directory: Path, source: str, destination: Path,
                         producer_report: Path, *, expected_version: str | None = None) -> dict[str, object]:
    directory = directory.resolve(strict=True)
    if expected_version is None:
        version = json.loads((directory / 'cohort.json').read_bytes())['package_version']
    else:
        version = select_release_version(expected_version)['pythonVersion']
    verified = verify_built_cohort(directory, source, version)
    cohort = verified['cohort']
    expected_platform = {('linux', 'x86_64'): 'linux-x64',
                         ('darwin', 'arm64'): 'darwin-arm64'}.get((sys.platform, platform.machine()))
    if expected_platform is None or cohort['platform'] != expected_platform:
        raise ValueError('Normal Python consumer requires the original wheel platform')
    with producer_report.open('rb') as file:
        raw_producer_report = file.read(MAX_REPORT_BYTES + 1)
    if len(raw_producer_report) > MAX_REPORT_BYTES:
        raise ValueError('Producer pip report exceeds bounded input')
    pinned = pinned_resolutions(json.loads(raw_producer_report), cohort, directory)
    repository = Path(__file__).resolve().parents[1]
    destination = destination.resolve()
    if destination == repository or repository in destination.parents:
        raise ValueError('Normal Python consumer must be outside the checkout')
    destination.mkdir(mode=0o700)
    venv = destination / 'venv'
    home = destination / 'home'
    temporary = home / 'tmp'
    temporary.mkdir(parents=True)
    environment = {'PATH': str(venv / 'bin'), 'HOME': str(home), 'TMPDIR': str(temporary),
                   'LANG': 'en_US.UTF-8', 'PYTHONNOUSERSITE': '1',
                   'PIP_CONFIG_FILE': os.devnull, 'PIP_DISABLE_PIP_VERSION_CHECK': '1'}
    subprocess.run([sys.executable, '-I', '-B', '-m', 'venv', str(venv)], cwd=destination,
                   env=environment, check=True, timeout=60, stdout=sys.stderr)
    python = venv / 'bin/python'
    report = destination / 'pip-report.json'
    requirements = destination / 'producer-requirements.txt'
    requirements.write_text(''.join(f'{name} @ {url} --hash=sha256:{sha}\n'
                                    for name, (_, url, sha) in pinned.items()))
    # Resolve all requirements using these direct, verified wheel inputs. A
    # missing dependency fails resolution instead of consulting the index.
    subprocess.run([str(python), '-I', '-B', '-m', 'pip', '--isolated', 'install',
                    '--no-index', '--require-hashes', '--only-binary=:all:',
                    '--no-compile', '--no-cache-dir', '--report', str(report),
                    '-r', str(requirements)], cwd=destination, env=environment, check=True, timeout=180,
                   stdout=sys.stderr)
    with report.open('rb') as file:
        raw_consumer_report = file.read(MAX_REPORT_BYTES + 1)
    if len(raw_consumer_report) > MAX_REPORT_BYTES:
        raise ValueError('Consumer pip report exceeds bounded input')
    if wheel_resolutions(json.loads(raw_consumer_report)) != pinned:
        raise ValueError('Consumer installed a different wheel dependency closure')
    observed = subprocess.check_output(
        [str(python), '-I', '-B', str(repository / 'scripts/fixtures/ci-python-installed-audit.py'),
         '--cohort', str(directory), '--report', str(report)],
        cwd=destination, env=environment, text=True, timeout=60)
    installed = json.loads(subprocess.check_output([str(python), '-I', '-B', '-c', """
import hashlib
import json
import platform
import sys
import sysconfig

with open(sys.executable, 'rb') as executable:
    digest = hashlib.file_digest(executable, 'sha256').hexdigest()
print(json.dumps({'sitePackages': sysconfig.get_path('purelib'),
                  'interpreterIdentity': {'python': platform.python_version(), 'pythonExecutableSha256': digest}}))
"""], cwd=destination, env=environment, text=True, timeout=10))
    return {**installed, 'venv': str(venv), 'audit': json.loads(observed),
            'producerReportSha256': hashlib.sha256(raw_producer_report).hexdigest(),
            'consumerReportSha256': hashlib.sha256(raw_consumer_report).hexdigest()}



if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cohort', type=Path, required=True)
    parser.add_argument('--source', required=True)
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--producer-report', type=Path, required=True)
    parser.add_argument('--expected-version', required=True)
    args = parser.parse_args()
    result = install_built_cohort(args.cohort, args.source, args.destination, args.producer_report,
                                  expected_version=args.expected_version)
    print(json.dumps(result))
