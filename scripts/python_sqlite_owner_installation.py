"""Bind projected SQLite owner diagnostics to the already admitted wheel installation."""
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import platform
import re
import runpy
import stat
import sys
import sysconfig
from zipfile import ZipFile


_MAX_EVIDENCE_BYTES = 16 * 1024 * 1024
_DISTRIBUTIONS = ['actql', 'actql-local-runtime', 'actql-sdk']
_OWNER_PATHS = ('actql_sdk/_local_storage_physical.py', 'actql_sdk/_local_files.py', 'actql_sdk/_local_host_files.py',
                'actql_sdk/_local_sdk_response.py', 'actql_sdk/_reader.py')
_RESULT_PRECOMMIT_OWNER = 'actql_sdk/_local_sdk_delivery_storage.py'
_PUBLICATION_COMMIT_OWNER = 'actql_sdk/_local_host_binding.py'


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def read_evidence(path):
    if not stat.S_ISREG(path.lstat().st_mode) or path.resolve(strict=True) != path:
        raise ValueError('Expected original regular Python release evidence')
    with path.open('rb') as file:
        raw = file.read(_MAX_EVIDENCE_BYTES + 1)
    if not 0 < len(raw) <= _MAX_EVIDENCE_BYTES:
        raise ValueError('Expected bounded original Python release evidence')
    value = json.loads(raw)
    if type(value) is not dict:
        raise ValueError('Expected an original Python release evidence object')
    return raw, value


def ensure_preimport():
    if any(name.partition('.')[0] in ('actql', 'actql_sdk', 'actql_local_runtime') for name in sys.modules):
        raise ValueError('SQLite owner diagnostics must stage before importing any original product module')


def owned_directory(value):
    path = Path(value)
    if not path.is_absolute() or not path.is_dir() or path.resolve(strict=True) != path:
        raise ValueError('Expected an original physical Python release directory')
    return path


def check_selected_inputs(stage, manifest, manifest_hash, interpreter, site):
    source = stage.get('sourceSha')
    python = stage.get('python')
    if type(source) is not str or re.fullmatch(r'[a-f0-9]{40}', source) is None or type(python) is not dict:
        raise ValueError('Missing exact authenticated Python release stage')
    runtime = python.get('runtime')
    identity = python.get('interpreterIdentity')
    platform_key = {('linux', 'x86_64'): 'linux-x64', ('darwin', 'arm64'): 'darwin-arm64'}.get(
        (sys.platform, platform.machine()))
    if (platform_key is None or manifest['source_sha'] != source or manifest['platform'] != platform_key
            or manifest_hash != python.get('manifestSha256') or manifest.get('package_version') != '0.0.3'):
        raise ValueError('Foreign selected release wheel, version or platform')
    if (python.get('interpreter') != str(interpreter) or python.get('consumer') != str(site)
            or sys.prefix == sys.base_prefix or Path(sys.prefix) not in site.parents):
        raise ValueError('SQLite owner diagnostics require the exact staged ordinary Python interpreter')
    if (type(runtime) is not dict or any(
            type(manifest.get(member)) is not str or re.fullmatch(r'[a-f0-9]{64}', manifest[member]) is None
            or runtime.get(field) != manifest[member]
            for field, member in (('moduleSha256', 'module_sha256'), ('imageSha256', 'image_sha256')))):
        raise ValueError('Foreign original Python runtime module or AOT image')
    executable = sha(interpreter.read_bytes())
    if identity != {'python': platform.python_version(), 'pythonExecutableSha256': executable}:
        raise ValueError('Foreign staged Python interpreter identity')


def check_installation_evidence(archive, acceptance, manifest, manifest_hash, producer_hash, acceptance_hash,
                                consumer_report_hash, installation, python):
    if not (archive.get('sourceSha') == manifest['source_sha'] and archive.get('platform') == manifest['platform']
            and archive.get('manifestSha256') == manifest_hash
            and archive.get('producerAcceptanceSha256') == acceptance_hash
            and archive.get('producerReportSha256') == producer_hash):
        raise ValueError('Original Python archive and producer report lineage differ')
    if not (acceptance.get('source_sha') == manifest['source_sha']
            and acceptance.get('package_version') == manifest['package_version']
            and acceptance.get('platform') == manifest['platform']
            and acceptance.get('cohort_sha256') == manifest_hash
            and acceptance.get('normal_wheel_install') is True and acceptance.get('public_local_accepted') is True
            and acceptance.get('separate_process_saved') is True and acceptance.get('published') is False):
        raise ValueError('Expected the accepted original ordinary Python cohort')
    if not (installation.get('producerReportSha256') == producer_hash
            and installation.get('consumerReportSha256') == consumer_report_hash
            and installation.get('interpreterIdentity') == python['interpreterIdentity']
            and installation.get('sitePackages') == python['consumer']):
        raise ValueError('Original Python consumer report lineage differs')


def verify_installation(staging):
    """Revalidate the just-staged original RC venv without launching a public Run."""
    ensure_preimport()
    if not staging.is_absolute() or staging.name != 'staging.json':
        raise ValueError('Expected the selected Python RC staging receipt')
    root = owned_directory(staging.parent)
    stage_raw, stage = read_evidence(staging)
    python = stage.get('python')
    if type(python) is not dict:
        raise ValueError('Missing exact authenticated Python release stage')
    directory = owned_directory(root / 'packages/cohort')
    venv = owned_directory(root / 'consumer/venv')
    interpreter = Path(sys.executable)
    site = owned_directory(sysconfig.get_paths()['purelib'])
    if (str(directory) != python.get('directory') or interpreter != venv / 'bin/python'
            or Path(sys.prefix) != venv or venv not in site.parents):
        raise ValueError('Foreign ordinary Python producer or consumer path')
    paths = {'staging': staging, 'manifest': directory / 'cohort.json', 'archive': root / 'archive.json',
             'acceptance': root / 'packages/acceptance.json', 'producer': root / 'packages/pip-report.json',
             'installation': root / 'consumer.json', 'consumer': root / 'consumer/pip-report.json'}
    evidence = {name: read_evidence(path) for name, path in paths.items() if name != 'staging'}
    evidence['staging'] = (stage_raw, stage)
    pins = {name: sha(raw) for name, (raw, _) in evidence.items()}
    manifest = evidence['manifest'][1]
    check_selected_inputs(stage, manifest, pins['manifest'], interpreter, site)
    check_installation_evidence(evidence['archive'][1], evidence['acceptance'][1], manifest, pins['manifest'],
                                pins['producer'], pins['acceptance'], pins['consumer'],
                                evidence['installation'][1], python)
    if evidence['installation'][1].get('venv') != str(venv):
        raise ValueError('Original Python consumer declared another virtual environment')
    helper = Path(__file__).resolve().parent
    benchmark = runpy.run_path(str(helper / 'benchmark-ordinary-processes.py'))
    install = runpy.run_path(str(helper / 'ordinary-python-consumer.py'))
    verified = benchmark['verify_packages']('python', paths['manifest'], site, stage['sourceSha'])
    if verified[:2] != (manifest, pins['manifest']):
        raise ValueError('Original Python wheel changed during installed verification')
    resolution = install['wheel_resolutions'](evidence['consumer'][1])
    if resolution != install['pinned_resolutions'](evidence['producer'][1], manifest, directory):
        raise ValueError('Original Python consumer dependency closure differs')
    audit = runpy.run_path(str(helper / 'fixtures/ci-python-installed-audit.py'))['audit'](directory, paths['consumer'])
    if audit != evidence['installation'][1].get('audit') or audit['wheel_distributions'] != _DISTRIBUTIONS:
        raise ValueError('Original Python consumer audit changed')
    ensure_preimport()
    return paths, pins, verified, audit


def check_unchanged(paths, pins, verified):
    benchmark = runpy.run_path(str(Path(__file__).with_name('benchmark-ordinary-processes.py')))
    manifest, manifest_hash, payloads = verified
    if ({name: sha(read_evidence(path)[0]) for name, path in paths.items()} != pins
            or benchmark['verify_packages']('python', paths['manifest'], Path(sysconfig.get_paths()['purelib']),
                                            manifest['source_sha']) != (manifest, manifest_hash, payloads)):
        raise ValueError('Original ordinary wheel or installer evidence changed during structural comparison')


def stage_sdk(verified, manifest_path, destination, project):
    """Copy the verified SDK and project only the exact physical owners."""
    ensure_preimport()
    if tuple(project) not in (_OWNER_PATHS, (*_OWNER_PATHS, _RESULT_PRECOMMIT_OWNER),
                              (*_OWNER_PATHS, _RESULT_PRECOMMIT_OWNER, _PUBLICATION_COMMIT_OWNER)):
        raise ValueError('Unexpected Python owner projection inventory')
    manifest, _, installed = verified
    wheel, = (entry for entry in manifest['wheels'] if entry['distribution'] == 'actql-sdk')
    selected = manifest_path.parent / 'wheels' / wheel['file']
    if not destination.is_absolute() or not destination.parent.is_dir():
        raise ValueError('Expected an exclusive private Python owner stage')
    archive_bytes = selected.read_bytes()
    if len(archive_bytes) != wheel['bytes'] or sha(archive_bytes) != wheel['sha256']:
        raise ValueError('Original Python SDK wheel changed before owner projection')
    with ZipFile(io.BytesIO(archive_bytes)) as archive:
        files = [name for name in archive.namelist() if name.startswith('actql_sdk/') and not name.endswith('/')]
        if len(files) != len(set(files)) or set(files) != {name for name in installed if name.startswith('actql_sdk/')}:
            raise ValueError('Foreign SDK package inventory in original Python wheel')
        if not set(project) <= set(files):
            raise ValueError('Missing original Python physical owner source')
        destination.mkdir(mode=0o700)
        changed = {}
        for name in files:
            relative = PurePosixPath(name)
            if relative.is_absolute() or '..' in relative.parts or '\\' in name:
                raise ValueError('Unsafe original Python SDK wheel path')
            before = archive.read(name)
            if sha(before) != installed[name]['sha256'] or len(before) != installed[name]['bytes']:
                raise ValueError('Original SDK wheel differs from its verified install')
            body = project[name](before) if name in project else before
            target = destination / name
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open('xb') as file:
                file.write(body)
            if name in project:
                compile(body, name, 'exec')
                if before == body:
                    raise ValueError('Missing selected physical Python owner projection')
                changed[name] = {'originalSha256': sha(before), 'projectedSha256': sha(body)}
    return changed
