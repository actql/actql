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
import time
from urllib.parse import unquote, urlsplit

from python_release_cohort import select_release_version, verify_built_cohort


MAX_REPORT_BYTES = 4 * 1024 * 1024
HISTORY_DEPTHS = (0, 20, 100, 1000)
MAX_HISTORY_LOG_BYTES = 1024 * 1024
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


def read_bounded_json(path: Path, limit: int) -> tuple[bytes, dict]:
    with path.open('rb') as file:
        raw = file.read(limit + 1)
    if len(raw) > limit:
        raise ValueError('Installed observer input exceeds its bound')
    value = json.loads(raw)
    if type(value) is not dict:
        raise ValueError('Expected a bounded installed observer object')
    return raw, value


def admit_history_phase(events: list, pid: int, facade: str, kind: str, stage: str,
                        count: int) -> list[str]:
    if len(events) != 2 + (count if stage == 'seed' else 0):
        raise ValueError('Incomplete public history phase')
    started, *seeded, closed = events
    expected = {'pid': pid, 'facade': facade, 'stage': stage, 'kind': kind, 'count': count}
    if (started != {'phase': 'started', **expected} or type(closed) is not dict
            or closed != {'phase': 'closed', **expected, 'first_close': True,
                          'submitted': stage != 'saved', 'key': closed.get('key')}
            or closed.get('first_close') is not True or closed.get('submitted') is not (stage != 'saved')
            or any(type(event) is not dict or type(event.get('pid')) is not int
                   or event['pid'] != pid for event in events)
            or type(started['count']) is not int or type(closed['count']) is not int):
        raise ValueError('Missing original history process or first close')
    keys = []
    if stage == 'seed':
        if closed['key'] is not None:
            raise ValueError('History seed cannot stand in for the selected original Run')
        for ordinal, event in enumerate(seeded, 1):
            key = event.get('key')
            if (type(event.get('ordinal')) is not int
                    or event != {'phase': 'seeded', 'pid': pid, 'ordinal': ordinal, 'key': key}):
                raise ValueError('Missing ordered original public history event')
            keys.append(key)
    else:
        keys.append(closed['key'])
    if (any(type(key) is not str or not re.fullmatch(r'[a-f0-9]{64}', key) for key in keys)
            or len(set(keys)) != len(keys)):
        raise ValueError('Duplicate or invalid original public Run identity')
    return keys


def run_history_phase(python: Path, fixture: Path, state: Path, phase_output: Path, environment: dict,
                      version: str, facade: str, kind: str, stage: str, count: int,
                      receipt: Path | None, pids: set[int]) -> dict:
    phase_output.mkdir(mode=0o700)
    command = [str(python), '-I', '-B', str(fixture), '--version', version, '--mode', 'local',
               '--facade', facade, '--history-kind', kind, '--history-stage', stage,
               '--history-count', str(count), '--history-state', str(state)]
    if receipt is not None:
        command += ['--receipt', str(receipt)]
    stdout, stderr = phase_output / 'stdout.jsonl', phase_output / 'stderr.log'
    timeout = 120 + 5 * count if stage == 'seed' else 180
    with stdout.open('xb') as out, stderr.open('xb') as err:
        started_ns = time.perf_counter_ns()
        with subprocess.Popen(command, cwd=phase_output, env=environment, stdout=out, stderr=err) as child:
            timed_out = False
            try:
                child.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                child.kill()
                child.wait(timeout=10)
            finally:
                wait = (json.dumps({
                    'pid': child.pid, 'command': command, 'code': child.returncode,
                    'timedOut': timed_out, 'timeoutSeconds': timeout, 'clock': 'python.perf_counter_ns',
                    'startedNs': started_ns, 'endedNs': time.perf_counter_ns()}) + '\n').encode('utf-8')
                (phase_output / 'wait.json').write_bytes(wait)
    if child.returncode != 0 or timed_out or child.pid in pids:
        raise ValueError(f'Ordinary history {stage} failed, timed out or reused its process: {phase_output}')
    pids.add(child.pid)
    with stdout.open('rb') as stream:
        raw = stream.read(MAX_HISTORY_LOG_BYTES + 1)
    if not raw.endswith(b'\n') or len(raw) > MAX_HISTORY_LOG_BYTES:
        raise ValueError('Incomplete or overlong original history output')
    keys = admit_history_phase([json.loads(line) for line in raw.splitlines()], child.pid,
                               facade, kind, stage, count)
    return {'pid': child.pid, 'keys': keys, 'stdoutSha256': hashlib.sha256(raw).hexdigest(),
            'waitSha256': hashlib.sha256(wait).hexdigest()}


def accept_installed_history(cohort_directory: Path, source: str, installed: Path,
                             destination: Path, producer_report: Path, release_version: str,
                             facade: str, kind: str, *, producer_layout: bool = False) -> dict:
    if facade not in ('sync', 'async') or kind not in ('completed', 'cancelled'):
        raise ValueError('Expected one explicit installed history series')
    version = select_release_version(release_version)['pythonVersion']
    directory, consumer = cohort_directory.resolve(strict=True), installed.resolve(strict=True)
    repository = Path(__file__).resolve().parents[1]
    destination = destination.resolve()
    if destination == repository or repository in destination.parents:
        raise ValueError('Normal history evidence must be outside the checkout')
    cohort = verify_built_cohort(directory, source, version)['cohort']
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=repository,
                                   text=True, timeout=10).strip()
    if head != source:
        raise ValueError('Ordinary history fixture is from another source')
    fixture_path = 'scripts/fixtures/python-product-installed.py'
    fixture_source = (repository / fixture_path).read_bytes()
    if fixture_source != subprocess.check_output(['git', 'show', f'{source}:{fixture_path}'],
                                                cwd=repository, timeout=10):
        raise ValueError('Ordinary history fixture differs from the selected Git author')
    platform_key = {('linux', 'x86_64'): 'linux-x64',
                    ('darwin', 'arm64'): 'darwin-arm64'}.get((sys.platform, platform.machine()))
    if platform_key is None or cohort['platform'] != platform_key:
        raise ValueError('Normal history requires the original wheel platform')
    report = consumer / 'pip-report.json'
    acceptance_path = consumer / 'acceptance.json'
    acceptance_bytes = None
    if producer_layout:
        if directory != consumer / 'cohort' or producer_report.resolve(strict=True) != report:
            raise ValueError('History requires the exact original producer cohort and pip report')
        acceptance_bytes, acceptance = read_bounded_json(acceptance_path, MAX_REPORT_BYTES)
        if (acceptance.get('source_sha') != source or acceptance.get('package_version') != version
                or acceptance.get('platform') != platform_key or acceptance.get('normal_wheel_install') is not True
                or acceptance.get('public_local_accepted') is not True or acceptance.get('published') is not False
                or acceptance.get('cohort_sha256') != hashlib.sha256((directory / 'cohort.json').read_bytes()).hexdigest()):
            raise ValueError('History requires this exact accepted ordinary producer installation')
    producer_bytes, producer = read_bounded_json(producer_report, MAX_REPORT_BYTES)
    installed_bytes, installed_report = read_bounded_json(report, MAX_REPORT_BYTES)
    if wheel_resolutions(installed_report) != pinned_resolutions(producer, cohort, directory):
        raise ValueError('History consumer installed another wheel dependency closure')

    python = consumer / ('consumer/bin/python' if producer_layout else 'venv/bin/python')
    destination.mkdir(mode=0o700)
    home, temporary, state = (destination / name for name in ('home', 'tmp', 'state'))
    for location in (home, temporary, state):
        location.mkdir(mode=0o700)
    environment = {'PATH': str(python.parent), 'HOME': str(home), 'TMPDIR': str(temporary),
                   'LANG': 'en_US.UTF-8', 'PYTHONNOUSERSITE': '1'}
    audit = subprocess.check_output(
        [str(python), '-I', '-B', str(repository / 'scripts/fixtures/ci-python-installed-audit.py'),
         '--cohort', str(directory), '--report', str(report)], cwd=destination, env=environment, timeout=60)
    if not 0 < len(audit) <= MAX_REPORT_BYTES:
        raise ValueError('Expected a bounded physical wheel audit before history operations')
    audited = json.loads(audit)
    if (type(audited) is not dict or type(audited.get('verified_members')) is not int
            or audited['verified_members'] <= 0
            or audited.get('wheel_distributions') != ['actql', 'actql-local-runtime', 'actql-sdk']
            or Path(audited.get('prefix', '')).resolve() != python.parent.parent):
        raise ValueError('Physical wheel audit belongs to another installation')
    (destination / 'installed-audit.json').write_bytes(audit)
    fixture = destination / 'python-product-installed.py'
    with fixture.open('xb') as output:
        output.write(fixture_source)
    fixture_sha = hashlib.sha256(fixture_source).hexdigest()
    history, pids, seen = 0, set(), set()
    original_receipt = destination / 'original-0.json'
    state_owner = state.lstat()
    checkpoints = []
    for depth in HISTORY_DEPTHS:
        seed = None
        if depth > history:
            seed = run_history_phase(python, fixture, state, destination / f'{depth}-seed', environment,
                                     version, facade, kind, 'seed', depth - history, None, pids)
            if seen.intersection(seed['keys']):
                raise ValueError('History seeding repeated an original Run')
            seen.update(seed['keys'])
        fresh_receipt = destination / f'original-{depth}.json'
        fresh = run_history_phase(python, fixture, state, destination / f'{depth}-fresh', environment,
                                  version, facade, kind, 'fresh', 1, fresh_receipt, pids)
        if seen.intersection(fresh['keys']):
            raise ValueError('Fresh public Run reused a seeded Run')
        seen.update(fresh['keys'])
        reference_bytes, reference = read_bounded_json(fresh_receipt, 65536)
        key = hashlib.sha256(json.dumps(reference['run'], sort_keys=True, separators=(',', ':'),
                                       allow_nan=False).encode('utf-8')).hexdigest()
        if (reference.get('producer_pid') != fresh['pid'] or reference.get('producer_facade') != facade
                or reference.get('version') != version or fresh['keys'] != [key]):
            raise ValueError('Fresh process did not retain the original public reference')
        fresh['originalReceiptSha256'] = hashlib.sha256(reference_bytes).hexdigest()
        if depth == 0:
            original_key, original_reference_bytes = key, reference_bytes
        if read_bounded_json(original_receipt, 65536)[0] != original_reference_bytes:
            raise ValueError('First original public reference changed before Saved')
        saved = run_history_phase(python, fixture, state, destination / f'{depth}-saved', environment,
                                  version, facade, kind, 'saved', 1, original_receipt, pids)
        if (saved['keys'] != [original_key]
                or read_bounded_json(original_receipt, 65536)[0] != original_reference_bytes):
            raise ValueError('Saved public Result differs from the same first original Run')
        current_state = state.lstat()
        if (current_state.st_dev, current_state.st_ino) != (state_owner.st_dev, state_owner.st_ino):
            raise ValueError('History phase replaced the owned state directory')
        checkpoints.append({'depth': depth, 'seed': seed, 'fresh': fresh, 'saved': saved})
        # Earlier actual probes are successful Runs. Count them in the next
        # completed prefix; successful probes never count as cancellations.
        history = depth + int(kind == 'completed')
    proof = {'sourceSha': source, 'platform': platform_key, 'packageVersion': version,
             'consumer': str(consumer), 'facade': facade, 'kind': kind,
             'producerReportSha256': hashlib.sha256(producer_bytes).hexdigest(),
             'consumerReportSha256': hashlib.sha256(installed_bytes).hexdigest(),
             'cohortSha256': hashlib.sha256((directory / 'cohort.json').read_bytes()).hexdigest(),
             'fixtureSha256': fixture_sha, 'installedAuditSha256': hashlib.sha256(audit).hexdigest(),
             'checkpoints': checkpoints}
    if acceptance_bytes is not None:
        after = subprocess.check_output(
            [str(python), '-I', '-B', str(repository / 'scripts/fixtures/ci-python-installed-audit.py'),
             '--cohort', str(directory), '--report', str(report)], cwd=destination, env=environment, timeout=60)
        if (json.loads(after) != audited or read_bounded_json(report, MAX_REPORT_BYTES)[0] != installed_bytes
                or read_bounded_json(acceptance_path, MAX_REPORT_BYTES)[0] != acceptance_bytes):
            raise ValueError('Original producer acceptance or installed wheel bytes changed during history')
        proof['ordinaryProducerAcceptanceSha256'] = hashlib.sha256(acceptance_bytes).hexdigest()
    (destination / 'history-acceptance.json').write_text(json.dumps(proof, indent=2) + '\n')
    return proof


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cohort', type=Path, required=True)
    parser.add_argument('--source', required=True)
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--producer-report', type=Path, required=True)
    parser.add_argument('--expected-version')
    existing = parser.add_mutually_exclusive_group()
    existing.add_argument('--installed', type=Path)
    existing.add_argument('--installed-producer', type=Path,
                          help='reuse the accepted ordinary producer installation without reinstalling')
    parser.add_argument('--history', nargs=2, metavar=('FACADE', 'KIND'))
    args = parser.parse_args()
    installed = args.installed or args.installed_producer
    if args.history is not None:
        if installed is None or args.expected_version is None:
            parser.error('History requires an existing installation and the selected release version')
        result = accept_installed_history(args.cohort, args.source, installed, args.destination,
                                          args.producer_report, args.expected_version, *args.history,
                                          producer_layout=args.installed_producer is not None)
    else:
        if installed is not None:
            parser.error('An existing installation is only used for history')
        result = install_built_cohort(args.cohort, args.source, args.destination, args.producer_report,
                                      expected_version=args.expected_version)
    print(json.dumps(result))
