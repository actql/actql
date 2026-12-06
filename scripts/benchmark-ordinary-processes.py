"""Measure existing ordinary Native/Python installations, without a producer.

The JSON report feeds the existing performance assessor. A successful collector
exit means only that its selected public operations and cleanup completed.
Missing comparison, structure, history and boundary evidence cannot pass the
separate required assessment.
"""
import argparse
import base64
import csv
from contextlib import contextmanager
from functools import cache
import hashlib
import io
import json
import os
from pathlib import Path
import platform
import re
import resource
import sqlite3
import stat
import subprocess
import sys
import sysconfig
import tarfile
import time
import uuid
import zipfile


EXPECTED = [{'id': 1}]
SQL = 'SELECT 1 AS id'
FIXTURE = (SQL + '\n[{"id":1}]\n').encode()
OPERATIONS = ('first-init', 'cold-existing', 'cold-new-run', 'warm-select', 'warm-result', 'warm-status',
              'warm-join', 'warm-union', 'warm-decimal-sum', 'warm-parameters', 'warm-unicode')
SEEDED_COLD_OPERATIONS = ('cold-existing', 'cold-new-run')
SEEDED_COLD_RESULT_NAME = 'answer'
RELEASE_PREFLIGHT_OPERATIONS = ('warm-select', 'warm-result', 'cold-existing', 'first-init')
BOUNDARY_DIAGNOSTICS = {
    'warm-select': ('publication-reply-loss', 'python-local-public-success-abi.py'),
    'warm-result': ('saved-continuation', 'python-local-saved-continuation.py'),
}
TRANSPORT_DIAGNOSTICS = ('journal-row-transport', 'public-saved-stream')
PYTHON_HISTORY_SIZES = (1, 10, 100, 1000)
SMALL_QUERIES = {
    'warm-join': dict(operation='warm-join',
        text="WITH lhs AS (SELECT 1 AS id), rhs AS (SELECT 1 AS id, 'joined' AS label) "
             'SELECT lhs.id AS id, rhs.label AS label FROM lhs JOIN rhs ON lhs.id = rhs.id MAX_OUTPUT_ROWS 1',
        expected=[dict(id=1, label='joined')]),
    'warm-decimal-sum': dict(operation='warm-decimal-sum',
        text="WITH items AS (SELECT CAST('1.25' AS DECIMAL(8,2)) AS amount "
             "UNION ALL SELECT CAST('2.50' AS DECIMAL(8,2)) AS amount "
             "UNION ALL SELECT CAST('0.25' AS DECIMAL(8,2)) AS amount) "
             'SELECT SUM(amount) AS total FROM items', expected=[dict(total='4.00')]),
    'warm-union': dict(operation='warm-union',
        text='WITH items AS (SELECT 2 AS id UNION ALL SELECT 1 AS id) '
             'SELECT id FROM items |> ASSERT UNIQUE BY (id) |> ORDER BY id', expected=[dict(id=1), dict(id=2)]),
    'warm-parameters': dict(operation='warm-parameters', text='SELECT @id AS id',
        options=dict(parameters=dict(id=7), parameterDeclarations=dict(id=dict(type='number'))), expected=[dict(id=7)]),
    'warm-unicode': dict(operation='warm-unicode', text="SELECT 'é😀' AS label", expected=[dict(label='é😀')]),
}


def wire(value):
    return json.dumps(value, separators=(',', ':'), ensure_ascii=False).encode()


def digest(value):
    return hashlib.sha256(value).hexdigest()


def write(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def platform_key(adapter='native'):
    linux = 'linux-x64' if adapter == 'python' else 'linux-x64-gnu'
    return {('Darwin', 'arm64'): 'darwin-arm64',
            ('Linux', 'x86_64'): linux}.get((platform.system(), platform.machine()))


def regular(path):
    metadata = path.lstat()
    if not stat.S_ISREG(metadata.st_mode):
        raise ValueError(f'Expected installed regular payload: {path}')
    body = path.read_bytes()
    return {'bytes': len(body), 'mode': stat.S_IMODE(metadata.st_mode), 'sha256': digest(body)}


def safe_member(name):
    path = Path(name)
    if path.is_absolute() or '..' in path.parts or '\\' in name or any(ord(c) < 32 for c in name):
        raise ValueError('Unsafe package member')


def verify_python_dependency_cohort(original_report, pip_report_path, consumer):
    """Bind the selected dependency archive set to actual installed metadata."""
    from importlib import metadata
    import re

    def normalized(name):
        assert isinstance(name, str) and name, 'Missing Python distribution name'
        return re.sub(r'[-_.]+', '-', name).lower()

    def selected(raw):
        assert len(raw) <= 8 * 1024 ** 2, 'Python pip report exceeds input bound'
        report = json.loads(raw)
        assert report['version'] == '1'
        packages = {}
        for item in report['install']:
            summary = item['metadata']
            name = normalized(summary['name'])
            version = summary['version']
            sha = item['download_info']['archive_info']['hashes']['sha256']
            assert isinstance(version, str) and version and re.fullmatch(r'[a-f0-9]{64}', sha)
            assert name not in packages, f'Duplicate Python archive in pip report: {name}'
            packages[name] = (version, sha)
        assert packages, 'Missing original Python distributions in pip report'
        return packages

    assert consumer.is_dir() and not consumer.is_symlink(), 'Expected original Python site-packages directory'
    assert pip_report_path.stat().st_size <= 8 * 1024 ** 2
    actual_report = pip_report_path.read_bytes()
    original = selected(original_report)
    actual = selected(actual_report)
    expected_names = original.keys()
    missing = sorted(expected_names - actual.keys())
    unselected = sorted(actual.keys() - expected_names)
    changed = sorted(name for name in expected_names & actual.keys() if actual[name] != original[name])
    assert not (missing or unselected or changed), (
        f'Python dependency archive set differs: missing={missing}, unselected={unselected}, changed={changed}')
    installed = {}
    for item in metadata.distributions(path=[str(consumer)]):
        name = normalized(item.metadata['Name'])
        if name in original:
            assert name not in installed, f'Duplicate installed Python distribution: {name}'
            installed[name] = item.version
    assert installed == {name: facts[0] for name, facts in original.items()}, (
        'Installed Python dependency versions differ from admitted pip report')
    return {'dependencyPackages': len(installed),
            'originalPipReportSha256': digest(original_report), 'installedPipReportSha256': digest(actual_report)}


def verify_packages(adapter, manifest_path, consumer, source):
    """Compare actual formal packages and installed payloads, not filenames."""
    assert consumer.is_dir() and not consumer.is_symlink(), 'Installed consumer cannot be a source symlink'
    raw = manifest_path.read_bytes()
    manifest = json.loads(raw)
    if adapter == 'native':
        assert manifest['version'] == 'actql-native-cli-release/0.1'
        assert manifest['sourceSha'] == source
        key = platform_key()
        assert key in manifest['platforms'], 'No ordinary package for this actual platform'
        wanted = {'actql', '@actql/cli-' + key}
        assert wanted <= {p['name'] for p in manifest['packages']}
        payloads = {}
        for package in manifest['packages']:
            if package['name'] not in wanted:
                continue
            assert Path(package['file']).name == package['file']
            archive = manifest_path.parent / package['file']
            data = archive.read_bytes()
            assert len(data) == package['bytes'] and digest(data) == package['sha256']
            assert package['integrity'] == 'sha512-' + base64.b64encode(hashlib.sha512(data).digest()).decode()
            declared = {row['path']: row for row in package['files']}
            found = {}
            with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as tar:
                for member in tar:
                    if member.isdir():
                        continue
                    assert member.isfile() and member.name.startswith('package/')
                    name = member.name[8:]
                    safe_member(name)
                    assert name not in found
                    body = tar.extractfile(member).read()
                    found[name] = dict(path=name, bytes=len(body), mode=member.mode, sha256=digest(body))
            assert found == declared, 'Native tar payload set differs'
            prefix = Path() if package['name'] == 'actql' else Path('node_modules') / package['name']
            for name, row in found.items():
                payloads[(prefix / name).as_posix()] = {k: row[k] for k in ('bytes', 'mode', 'sha256')}
        executable = consumer / 'bin/actql.mjs'
        assert executable.is_file()
    else:
        assert manifest['source_sha'] == source and manifest['platform'] == platform_key('python')
        assert {row['distribution'] for row in manifest['wheels']} == {'actql', 'actql-sdk', 'actql-local-runtime'}
        payloads = {}
        for wheel in manifest['wheels']:
            assert Path(wheel['file']).name == wheel['file']
            data = (manifest_path.parent / 'wheels' / wheel['file']).read_bytes()
            assert len(data) == wheel['bytes'] and digest(data) == wheel['sha256']
            with zipfile.ZipFile(io.BytesIO(data)) as archive:
                names = [n for n in archive.namelist() if not n.endswith('/')]
                assert len(names) == len(set(names))
                record = next(n for n in names if n.endswith('.dist-info/RECORD'))
                table = list(csv.reader(io.StringIO(archive.read(record).decode())))
                assert len(table) == len(names) and {r[0] for r in table} == set(names)
                for name, expected_hash, size in table:
                    safe_member(name)
                    body = archive.read(name)
                    if name == record:
                        assert expected_hash == size == ''
                    else:
                        actual = base64.urlsafe_b64encode(hashlib.sha256(body).digest()).decode().rstrip('=')
                        assert expected_hash == 'sha256=' + actual and int(size) == len(body)
                    if '.dist-info/' not in name:
                        assert name not in payloads
                        payloads[name] = dict(bytes=len(body), mode=(archive.getinfo(name).external_attr >> 16) & 0o777,
                                              sha256=digest(body))
        # The consumer is its site-packages directory, never a source checkout.
        assert (consumer / 'actql/__init__.py').is_file()
    observed = {}
    for name, expected in payloads.items():
        for parent in Path(name).parents:
            directory = consumer / parent
            assert directory.is_dir() and not directory.is_symlink(), 'Installed product directory cannot be linked'
        actual = regular(consumer / name)
        assert actual == expected, f'Installed payload differs: {name}'
        observed[name] = actual
    assert observed, 'No installed ordinary product payloads'
    return manifest, digest(raw), observed


def python_measurement_runtime(manifest, observed, consumer):
    """Bind both installed platform image bytes and the original Wasm before timing."""
    root = 'actql_local_runtime/'
    artifact_name = root + 'artifact.json'
    raw = (consumer / artifact_name).read_bytes()
    assert digest(raw) == manifest['artifact_sha256'] == observed[artifact_name]['sha256'], (
        'Installed Python runtime manifest differs from the selected wheel')
    artifact = json.loads(raw)
    for key in ('source_sha', 'platform', 'package_version', 'core_abi'):
        assert artifact[key] == manifest[key], f'Foreign installed Python runtime {key}'
    module, image = artifact['module'], artifact['compiled_image']
    for evidence, field in ((module, 'module_sha256'), (image, 'image_sha256')):
        member = evidence['file']
        assert isinstance(member, str) and Path(member).name == member, 'Unsafe Python runtime member'
        fact = observed[root + member]
        assert (fact['bytes'], fact['sha256']) == (evidence['bytes'], evidence['sha256'])
        assert evidence['sha256'] == manifest[field], 'Installed Python runtime image differs from selected wheel'
    assert module['file'] != image['file'], 'Wasm module and platform image must be distinct original files'
    for key in ('source_sha', 'platform', 'package_version', 'core_abi', 'module_sha256'):
        assert image[key] == manifest[key], f'Foreign installed Python platform image {key}'
    return {'moduleSha256': module['sha256'], 'imageSha256': image['sha256']}


def command(executable, args, cwd, output, name):
    """The existing outer guard owns deadlines/process-tree cancellation."""
    started = time.perf_counter_ns()
    with (output / (name + '.stdout')).open('xb') as stdout, (output / (name + '.stderr')).open('xb') as stderr:
        env = {k: v for k, v in os.environ.items() if k not in
               ('NODE_OPTIONS', 'NODE_PATH', 'NODE_V8_COVERAGE', 'PYTHONPATH', 'PYTHONHOME',
                'ACTQL_NATIVE_TIMINGS', 'ACTQL_NATIVE_TIMINGS_RAW')}
        env['PYTHONDONTWRITEBYTECODE'] = '1'
        process_started = time.perf_counter_ns()
        process = subprocess.Popen([str(executable), *args], cwd=cwd, env=env, stdout=stdout, stderr=stderr)
        _, status, usage = os.wait4(process.pid, 0)
        process_ended = time.perf_counter_ns()
        code = os.waitstatus_to_exitcode(status)
        process.returncode = code
    ended = time.perf_counter_ns()
    stdout = (output / (name + '.stdout')).read_bytes()
    stderr = (output / (name + '.stderr')).read_bytes()
    assert len(stdout) + len(stderr) <= 4 * 1024 * 1024, 'Bounded command output exceeded'
    record = dict(pid=process.pid, code=code, wallNs=ended-started, startedNs=started, endedNs=ended,
                cpuUserUs=round(usage.ru_utime*1e6), cpuSystemUs=round(usage.ru_stime*1e6),
                cpuScope='waited child and its waited descendants; unrelated/orphan CPU excluded',
                childReportedMaximumRssBytes=usage.ru_maxrss * (1024 if sys.platform == 'linux' else 1),
                childReportedMinorFaults=usage.ru_minflt, childReportedMajorFaults=usage.ru_majflt,
                memoryScope='OS wait4 child report; not acquired, initialized or used allocation bytes',
                executable=str(executable), cwd=str(cwd), args=args, stdout=stdout.decode(), stderr=stderr.decode(),
                processStartedNs=process_started, processEndedNs=process_ended)
    write(output / (name + '.command.json'), record)
    return record


def native_sample(consumer, output, operation, state, original, index):
    executable = consumer / 'bin/actql.mjs'
    records = []
    try:
        if operation != 'cold-existing':
            records.append(command(executable, ['init', state.name], output, output, f'{index}-init'))
            assert records[-1]['code'] == 0, 'Ordinary init failed'
            (state / 'query.aql').write_text(SQL + ';\n')
            records.append(command(executable, ['run', 'query.aql', '--format', 'aql-text', '--output',
                                               'answer.jsonl', '--receipt', 'run.json', '--json'],
                                   state, output, f'{index}-run'))
            assert records[-1]['code'] == 0, 'Ordinary Run command failed'
            response = json.loads(records[-1]['stdout'])
            assert response['run']['status'] == 'succeeded' and response['delivery_status'] == 'delivered'
            original = response['run']['run_id']
            assert isinstance(original, str) and original
            assert (state / 'answer.jsonl').read_bytes() == b'{"id":1}\n'
        else:
            records.append(command(executable, ['result', original, '--result', 'answer', '--format', 'jsonl'],
                                   state, output, f'{index}-result'))
            assert records[-1]['code'] == 0 and records[-1]['stdout'] == '{"id":1}\n'
    except BaseException as error:
        error.observation = dict(commands=records, pid=records[-1]['pid'] if records else None,
                                 cleanup=dict(closed=all(r['code'] is not None for r in records)))
        raise
    return dict(originalRun=original, actualSha256=digest(wire(EXPECTED)), pid=records[-1]['pid'],
                commands=records, cleanup=dict(closed=True, scope='Actual command processes exited; no arena/GC/remote ACK inferred'))


def python_failure(error):
    """Retain bounded scalar failure facts, never SDK holders or payload objects."""
    import inspect

    pending, indices, chain = [error], {id(error): 0}, []
    truncated = False
    for current in pending:
        # Read stored exception data without invoking custom properties/formatters.
        args = BaseException.args.__get__(current, type(current))
        message = args[0][:2048] if args and type(args[0]) is str else '<non-string exception arguments>'
        row = dict(name=type(current).__name__[:2048], message=message[:2048])
        for name in ('code', 'rows_yielded', 'cleanup_pending', 'attempt_id'):
            value = inspect.getattr_static(current, name, None)
            if type(value) in (str, int, bool) or value is None:
                row[name] = value[:2048] if type(value) is str else value
        causes = {}
        for name in ('original_error', 'cleanup_error', 'validation_error', '__cause__', '__context__'):
            value = (BaseException.__dict__[name].__get__(current, type(current))
                     if name in ('__cause__', '__context__') else inspect.getattr_static(current, name, None))
            if not isinstance(value, BaseException):
                continue
            if id(value) not in indices:
                if len(pending) == 8:
                    truncated = True
                    continue
                indices[id(value)] = len(pending)
                pending.append(value)
            causes[name] = indices[id(value)]
        row['causes'] = causes
        chain.append(row)
    return {**chain[0], 'errorChain': chain, 'errorChainTruncated': truncated}


def python_sample(config):
    """Only public installed SDK methods; private config belongs to this harness."""
    assert Path(sys.prefix).resolve() == Path(config['venv']).resolve(), 'Wrong installed Python interpreter'
    diagnostic = config['mode'] == 'diagnostic'
    operation = config['operation']
    new_cold_run = operation == 'cold-new-run'
    result_name = config.get('resultName')
    original = config.get('originalRun')
    phases = []
    selected_cold = config.get('seededCold') is True
    stream_binding = config.get('warmStreamBinding')
    stream_path = Path(config['resultPath']).with_name('0-samples.jsonl')

    def phase(name, event, when=None):
        if selected_cold:
            phases.append({'phase':name,'event':event,'monotonicNs':time.perf_counter_ns() if when is None else when})

    def require_unprofiled():
        if operation in SEEDED_COLD_OPERATIONS or config['mode'] == 'final' or config.get('releasePreflight'):
            assert sys.getprofile() is None and sys.gettrace() is None, 'Ordinary Python latency must be unprofiled'

    public_start = time.perf_counter_ns()
    phase('import', 'entered', public_start)
    client = None
    rows = []
    result = dict(pid=os.getpid(), cleanup=dict(closed=False), samples=rows,
                  publicTiming=dict(kind='process-result-close', startNs=public_start))
    if selected_cold:
        route = {'operation':operation,'fixture':SQL,'expected':EXPECTED,
                 'resultName':result_name,'stateId':config['stateId']}
        result.update(route=route, routeSha256=digest(wire(route)), phases=phases)
    try:
        require_unprofiled()
        assert not selected_cold or operation in ('first-init', *SEEDED_COLD_OPERATIONS)
        assert not new_cold_run or original is not None, 'Cold new Run requires the completed original seed'
        assert not new_cold_run or result_name == SEEDED_COLD_RESULT_NAME, 'Cold new Run requires the original named Result'
        import actql
        assert Path(actql.__file__).resolve().is_relative_to(Path(config['consumer']).resolve())
        require_unprofiled()
        phase('import', 'returned')
        phase('open', 'entered')
        client = actql.open(state_dir=Path(config['stateId']))
        require_unprofiled()
        phase('open', 'returned')
        if original is None or new_cold_run:
            selected_result = 'new-result' if new_cold_run else 'seed-result'
            phase(selected_result, 'entered')
            query = client.sql(SQL, result=result_name) if result_name is not None else client.sql(SQL)
            assert wire(query.all()) == wire(EXPECTED)
            require_unprofiled()
            result['publicTiming']['observedNs'] = time.perf_counter_ns()
            execution = query.execution
            selected = dict(execution.ref)
            if new_cold_run:
                assert (selected['runDefinitionCid'] != original['runDefinitionCid'] and all(
                    selected[key] == original[key] for key in ('namespaceId', 'authorityScopeCid'))), (
                    'Cold query did not issue a distinct Run in the original seed authority'
                )
                result['seedRun'] = original
            original = selected
            phase(selected_result, 'returned')
        else:
            phase('attach-original', 'entered')
            execution = client.attach(original)
            assert dict(execution.ref) == original
            phase('attach-original', 'returned')
        result['originalRun'] = original
        fixture = SMALL_QUERIES.get(operation)
        query_completed = operation in ('first-init', 'cold-new-run')
        if query_completed:
            result['actualSha256'] = digest(wire(EXPECTED))
        seen_runs = {original['runDefinitionCid']}
        if operation == 'warm-status':
            seed_status = execution.status()
            assert seed_status.status == 'succeeded'
            if stream_binding is not None:
                assert type(seed_status.revision) is int and 0 <= seed_status.revision <= 9007199254740991
                result['seedStatusRevision'] = seed_status.revision
        count = 0 if query_completed else config['count']
        for iteration in range(count):
            before = resource.getrusage(resource.RUSAGE_SELF)
            start = time.perf_counter_ns()
            failure = None
            measured_query = None
            public_return = None
            observed = {}
            try:
                phase('saved-result', 'entered', start)
                if operation == 'warm-select':
                    measured_query = client.sql(SQL, result=result_name) if result_name is not None else client.sql(SQL)
                    value = measured_query.all()
                elif fixture:
                    options = dict(fixture.get('options', {}))
                    if 'parameterDeclarations' in options:
                        options['parameter_declarations'] = options.pop('parameterDeclarations')
                    if result_name is not None:
                        options['result'] = result_name
                    measured_query = client.sql(fixture['text'], **options)
                    value = measured_query.all()
                elif operation == 'warm-status':
                    status = execution.status()
                    value = {'status': status.status}
                else:
                    value = execution.result(result_name if result_name is not None else 'main').all()
                if stream_binding is not None:
                    public_return = time.perf_counter_ns()
                expected = fixture['expected'] if fixture else ({'status': 'succeeded'} if operation == 'warm-status' else EXPECTED)
                assert value == expected
                require_unprofiled()
            except BaseException as error:
                failure = python_failure(error)
            end = time.perf_counter_ns()
            if failure is None:
                phase('saved-result', 'returned', end)
                if 'observedNs' not in result['publicTiming']:
                    result['publicTiming']['observedNs'] = end
            after = resource.getrusage(resource.RUSAGE_SELF)
            if failure is None and stream_binding is not None:
                try:
                    returned_run = dict((measured_query.execution if measured_query is not None else execution).ref)
                    observed['originalRun'] = returned_run
                    assert set(returned_run) == {'namespaceId','authorityScopeCid','runDefinitionCid'} and all(
                        returned_run[key] == original[key] for key in ('namespaceId','authorityScopeCid')
                    ), 'Warm operation returned a foreign Run authority'
                    definition = returned_run['runDefinitionCid']
                    if measured_query is not None:
                        assert definition not in seen_runs, 'Warm query reused an original Run'
                        seen_runs.add(definition)
                    else:
                        assert returned_run == original, 'Warm retained operation returned a different Run'
                    if operation == 'warm-status':
                        observed['statusRevision'] = status.revision
                        assert type(status.revision) is int and status.revision == result['seedStatusRevision'], (
                            'Warm Status changed the original Status revision')
                except BaseException as error:
                    failure = python_failure(error)
            row = dict(iteration=iteration, pid=os.getpid(), wallNs=end-start,
                       cpuUserUs=round((after.ru_utime-before.ru_utime)*1e6),
                       cpuSystemUs=round((after.ru_stime-before.ru_stime)*1e6),
                       cpuScope='actual Python SDK process including native threads; other processes excluded',
                       peakRssBytes=after.ru_maxrss * (1024 if sys.platform == 'linux' else 1),
                       rssScope='actual Python process high-water RSS; not per-operation allocation',
                       completed=failure is None, verified=failure is None,
                       publicTiming=dict(kind='public-status' if operation == 'warm-status' else 'public-result',
                                         startNs=start, observedNs=end, endNs=end), **observed)
            if public_return is not None:
                row['publicTiming']['publicReturnNs'] = public_return
            if failure:
                row['error'] = failure
            else:
                row['actualSha256'] = digest(wire(value))
            rows.append(row)
            if stream_binding is not None:
                with stream_path.open('xb' if iteration == 0 else 'ab') as stream:
                    stream.write(wire({**stream_binding, **row}) + b'\n')
            slow_diagnostic = (diagnostic and not config.get('releasePreflight')
                               and operation.startswith('warm-') and row['wallNs'] >= 100_000_000)
            if failure or slow_diagnostic:
                result['stoppedEarly'] = True
                break
    except BaseException as error:
        result['failure'] = python_failure(error)
    finally:
        if client:
            result['publicTiming']['closeStartNs'] = time.perf_counter_ns()
            phase('close', 'entered', result['publicTiming']['closeStartNs'])
            try:
                client.close()
                result['cleanup']['closed'] = True
            except BaseException as error:
                result['cleanup']['failure'] = python_failure(error)
            result['publicTiming']['closeEndNs'] = time.perf_counter_ns()
            if result['cleanup']['closed']:
                phase('close', 'returned', result['publicTiming']['closeEndNs'])
        result['publicTiming']['endNs'] = time.perf_counter_ns()
        write(Path(config['resultPath']), result)
    return 0 if not result.get('failure') and result['cleanup']['closed'] and all(r['verified'] for r in rows) else 1


def python_priority_protocol(mode):
    count = 100 if mode == 'final' else 3
    return dict(selection='priority-transition', mode=mode,
                entry='ordinary actql.open(state_dir)', firstQuery={'text':'SELECT 0 AS id', 'expected':[{'id':0}]},
                queries=[{'text':f'SELECT {n} AS id', 'expected':[{'id':n}]} for n in range(1, count+1)],
                samplesPerOperation=count,
                savedResultName=SEEDED_COLD_RESULT_NAME,
                savedOriginals='first three successful new-query Results, read cyclically without resubmission',
                order=['first-query-separate', 'warm-select', 'warm-result'],
                timing='public construction/all, public execution.ref capture and independent row oracle',
                diagnosticStopMs=5000,
                close='one original public close; failed or Unknown operations are never retried')


def python_priority_sample(config):
    """One actual installed SDK process/Host, with separate original Run targets."""
    assert Path(sys.prefix).resolve() == Path(config['venv']).resolve(), 'Wrong installed Python interpreter'
    protocol = python_priority_protocol(config['mode'])
    result = dict(pid=os.getpid(), hostId=str(uuid.uuid4()), stateId=config['stateId'],
                  environment=dict(platform=sys.platform, architecture=platform.machine(),
                      osRelease=platform.release(), python=platform.python_version(),
                      pythonExecutableSha256=digest(Path(sys.executable).read_bytes())),
                  cleanup=dict(closed=False), latency=[], savedOriginals=[],
                  publicCallAttempts=dict(open=0, sql=0, savedResultAll=0, close=0))
    client = None
    active = 'ordinary public import/open'
    originals, issued, runs, results = [], [], set(), set()
    sample_stream = Path(config['resultPath']).with_name('priority-samples.jsonl')
    first_sample = True

    def measured(operation, row, action):
        nonlocal first_sample
        start, cpu = time.perf_counter_ns(), time.process_time_ns()
        before = resource.getrusage(resource.RUSAGE_SELF)
        try:
            value = action(row)
            row.update(completed=True, verified=True)
        except BaseException as error:
            row.update(completed=False, verified=False,
                       error=python_failure(error))
            raise
        finally:
            after = resource.getrusage(resource.RUSAGE_SELF)
            end = time.perf_counter_ns()
            row.update(wallNs=end-start, processCpuNs=time.process_time_ns()-cpu,
                       publicTiming=dict(kind='public-result', startNs=start, observedNs=end, endNs=end),
                       cpuUserUs=round((after.ru_utime-before.ru_utime)*1e6),
                       cpuSystemUs=round((after.ru_stime-before.ru_stime)*1e6),
                       cpuScope='actual retained Python SDK process including native threads; unrelated processes excluded')
            # Write only after taking the public operation's wall and CPU clocks.
            try:
                with sample_stream.open('xb' if first_sample else 'ab') as stream:
                    stream.write(wire(dict(operation=operation, **row)) + b'\n')
                first_sample = False
            except OSError as stream_error:
                result['sampleStreamFailure'] = python_failure(stream_error)
                if row['completed']:
                    raise

        return value

    def identity():
        return dict(pid=os.getpid(), hostId=result['hostId'], stateId=config['stateId'],
                    publicOperationId=str(uuid.uuid4()))

    def query(fixture, row):
        row.update(querySha256=digest(wire(fixture['text'])), expectedSha256=digest(wire(fixture['expected'])))
        result['publicCallAttempts']['sql'] += 1
        pending = client.sql(fixture['text'], result=SEEDED_COLD_RESULT_NAME)
        value = pending.all()
        row['actualSha256'] = digest(wire(value))
        assert value == fixture['expected'], 'Independent materialized-row oracle differs'
        execution = pending.execution
        assert execution is not None
        reference = dict(execution.ref)
        # Python has no public Result.ref getter. This is the exact public Run
        # reference plus the documented named-Result request, not a physical CID.
        selected = dict(run=reference, resultName=SEEDED_COLD_RESULT_NAME)
        row.update(runRefSha256=digest(wire(reference)), resultRefSha256=digest(wire(selected)))
        assert row['runRefSha256'] not in runs and row['resultRefSha256'] not in results, 'New SQL reused an original Run/Result'
        runs.add(row['runRefSha256']); results.add(row['resultRefSha256'])
        return dict(execution=execution, runRef=reference, resultRef=selected,
                    runRefSha256=row['runRefSha256'], resultRefSha256=row['resultRefSha256'],
                    expected=fixture['expected'], expectedSha256=row['expectedSha256'])

    def retain_issued(row, original):
        issued.append(dict(publicOperationId=row['publicOperationId'],
                           **{key: original[key] for key in ('runRef', 'resultRef', 'expected')}))

    try:
        assert sys.getprofile() is None and sys.gettrace() is None, 'Priority latency must be unprofiled'
        start, cpu = time.perf_counter_ns(), time.process_time_ns()
        import actql
        assert Path(actql.__file__).resolve().is_relative_to(Path(config['consumer']).resolve())
        result['publicCallAttempts']['open'] += 1
        client = actql.open(state_dir=Path(config['stateId']))
        opened = time.perf_counter_ns()
        result['moduleImportAndOpen'] = dict(wallNs=opened-start,
                                             processCpuNs=time.process_time_ns()-cpu)
        result['priorityTiming'] = dict(openStartNs=start, openedNs=opened)
        active = 'first-query-separate'
        result['firstQuery'] = identity()
        first = measured('first-query', result['firstQuery'], lambda row: query(protocol['firstQuery'], row))
        retain_issued(result['firstQuery'], first)
        for operation in ['warm-select', 'warm-result']:
            active = operation
            fresh = operation == 'warm-select'
            workload = (dict(kind='new-durable-run-result-rows', fixtures=[dict(
                querySha256=digest(wire(f['text'])), expectedSha256=digest(wire(f['expected']))) for f in protocol['queries']])
                if fresh else dict(kind='saved-original-result-rows', originals=[{
                    k:original[k] for k in ['runRefSha256','resultRefSha256','expectedSha256']} for original in originals]))
            series = dict(operation=operation, publicWorkload=workload,
                          fixtureSha256=digest(wire(workload)), samples=[], stoppedEarly=False)
            result['latency'].append(series)
            for iteration in range(protocol['samplesPerOperation']):
                row = dict(**identity(), iteration=iteration)
                series['samples'].append(row)

                def execute(row):
                    if fresh:
                        return query(protocol['queries'][iteration], row)
                    original = originals[iteration % len(originals)]
                    row.update({k:original[k] for k in ['runRefSha256','resultRefSha256','expectedSha256']})
                    result['publicCallAttempts']['savedResultAll'] += 1
                    value = original['execution'].result(original['resultRef']['resultName']).all()
                    row['actualSha256'] = digest(wire(value))
                    assert value == original['expected'], 'Saved original rows differ'
                    return original

                original = measured(operation, row, execute)
                if fresh:
                    retain_issued(row, original)
                    if len(originals) < 3:
                        originals.append(original)
                if config['mode'] == 'diagnostic' and row['wallNs'] >= protocol['diagnosticStopMs'] * 1_000_000:
                    series.update(stoppedEarly=True, stopReason='slow diagnostic; final distribution not measured')
                    result['stoppedAt'] = operation
                    break
            if series['stoppedEarly']:
                break
    except BaseException as error:
        result['firstFailure'] = dict(operation=active, **python_failure(error))
        if result['latency']:
            result['latency'][-1].update(stoppedEarly=True, stopReason='public functional failure')
    finally:
        if client is not None:
            start = time.perf_counter_ns()
            try:
                result['publicCallAttempts']['close'] += 1
                client.close()
                result['cleanup']['closed'] = True
            except BaseException as error:
                result['cleanup']['failure'] = python_failure(error)
            end = time.perf_counter_ns()
            result['cleanup']['wallNs'] = end-start
            if result['cleanup']['closed']:
                result['priorityTiming'].update(closeStartNs=start, closedNs=end)
        result['savedOriginals'] = [{k:original[k] for k in ['runRef','resultRef','expected']} for original in originals]
        result['issuedOriginals'] = issued
        write(Path(config['resultPath']), result)
    return 1 if result.get('firstFailure') or not result['cleanup']['closed'] else 0


def collect_python_priority(args):
    assert args.adapter == 'python' and args.operation in (None, 'warm-select'), 'Priority selection requires ordinary Python warm operations'
    output, consumer = Path(args.output).resolve(), Path(args.consumer).absolute()
    manifest_path, environment = Path(args.manifest).resolve(), Path(args.venv).resolve()
    manifest, cohort, before = verify_packages('python', manifest_path, consumer, args.source)
    assert not output.exists(), 'Use distinct new benchmark state; no old Run replay'
    output.mkdir(mode=0o700, parents=True)
    protocol = python_priority_protocol(args.mode)
    report = dict(sourceSha=args.source, cohortSha256=cohort, executionPath='python-sdk',
                  selection='priority-transition', mode=args.mode, packageVersion=manifest.get('package_version'),
                  historyProtocol=protocol,
                  historyProtocolSha256=digest(wire(protocol)), latency=[], functional={'rows':[]},
                  cleanup=dict(closed=False), priorityConditions={}, installedPayloadsUnchanged=False,
                  packageFailure=None, fullAcceptance=False,
                  structuralCounters=None, population=None,
                  qualification='Raw ordinary Python checkpoint selection only. Missing actual safety, population and experiment observations remain incomplete; no performance or release acceptance.')
    config = dict(selection='priority-transition', mode=args.mode, consumer=str(consumer), venv=str(environment),
                  stateId=str(output/'new-state'), resultPath=str(output/'priority-child.json'))
    config_path = output/'priority-config.json'; write(config_path, config)
    try:
        record = command(environment/'bin/python', ['-I','-B',str(Path(__file__).resolve()), '--sample',str(config_path)],
                         output, output, 'priority')
        report['command'] = record
        child_bytes = Path(config['resultPath']).read_bytes()
        observed = json.loads(child_bytes)
        assert observed['pid'] == record['pid'] and observed['stateId'] == config['stateId'], (
            'Actual priority child PID or state differs')
        samples = ([observed['firstQuery']] if 'firstQuery' in observed else []) + [
            row for series in observed['latency'] for row in series['samples']]
        assert all(all(row[key] == observed[key] for key in ('pid', 'hostId', 'stateId')) for row in samples), (
            'Priority sample differs from the waited original Host')
        if observed['cleanup']['closed']:
            assert observed['publicCallAttempts']['open'] == observed['publicCallAttempts']['close'] == 1, (
                'Priority Host did not record one original open and close')
            bounds = observed['priorityTiming']
            assert record['startedNs'] <= bounds['openStartNs'] <= bounds['closedNs'] <= record['endedNs'], (
                'Priority Host lifetime differs from the actual waited child')
        report.update({k:observed[k] for k in ['cleanup','savedOriginals','publicCallAttempts']})
        report['observedEnvironment'] = observed['environment']
        binding = dict(cohortSha256=cohort, environmentSha256=digest(wire(observed['environment'])),
                       historyProtocolSha256=report['historyProtocolSha256'])
        report.update(binding); report['functional'].update(binding)
        if record['code'] == 0 and observed['cleanup']['closed'] and not observed.get('firstFailure'):
            custody = priority_durable_inventory(Path(config['stateId']), observed,
                require_pair=manifest.get('package_version') == '0.0.3' and args.mode == 'final')
            durable = dict(sourceSha=args.source, **binding, childSha256=digest(child_bytes),
                           pid=observed['pid'], hostId=observed['hostId'], stateId=observed['stateId'], **custody)
            write(output/'priority-durable-originals.json', durable)
            report['durableOriginals'] = durable
        for key in ['firstQuery','firstFailure','stoppedAt','moduleImportAndOpen','priorityTiming']:
            if key in observed:
                report[key] = observed[key]
        if 'moduleImportAndOpen' in observed:
            report['priorityConditions']['startedHost'] = True
        for series in observed['latency']:
            series.update(binding, mode=args.mode, firstQuery=observed.get('firstQuery'),
                          profiled=False, load=args.load)
            for row in series['samples']:
                row.update(binding, fixtureSha256=series['fixtureSha256'])
            report['latency'].append(series)
            rows = series['samples']
            complete = bool(rows) and all(row['verified'] for row in rows)
            report['functional']['rows'].append(dict(operation=series['operation'], completed=complete,
                fixtureSha256=series['fixtureSha256'],
                expectedSha256=digest(wire([row.get('expectedSha256') for row in rows])),
                **({'actualSha256':digest(wire([row.get('actualSha256') for row in rows]))} if complete else {})))
        if record['code'] != 0 and not report.get('firstFailure'):
            report['firstFailure'] = dict(operation='priority child', message='Public operation or close process failed')
    except BaseException as error:
        report.setdefault('firstFailure', dict(operation='priority observation', name=type(error).__name__, message=str(error)))
    finally:
        try:
            assert verify_packages('python', manifest_path, consumer, args.source)[2] == before
            report['installedPayloadsUnchanged'] = True
        except BaseException as error:
            report['packageFailure'] = str(error)
        if report.get('firstFailure') or report['packageFailure'] or not report['cleanup']['closed']:
            for row in report['functional']['rows']:
                row['completed'] = False
                row.pop('actualSha256', None)
        write(output/'measurements.json', report)
    return 1 if report.get('firstFailure') or report['packageFailure'] or not report['cleanup']['closed'] else 0



def collect_native_operations(args):
    """Separate CLI processes; a durable Run with file rows is not a warm SDK call."""
    assert args.adapter == 'native' and args.operation is None, 'Native operation selection requires Native CLI without an ordinary operation'
    output, consumer = Path(args.output).resolve(), Path(args.consumer).absolute()
    manifest_path = Path(args.manifest).resolve()
    _, cohort, before = verify_packages('native', manifest_path, consumer, args.source)
    assert not output.exists(), 'Use distinct new benchmark state; no old Run replay'
    output.mkdir(mode=0o700, parents=True)
    count = 100 if args.mode == 'final' else 3
    protocol = dict(selection='native-operations', mode=args.mode, samplesPerOperation=count,
        firstQuery={'text':'SELECT 0 AS id','expected':[{'id':0}]},
        queries=[{'text':f'SELECT {n} AS id','expected':[{'id':n}]} for n in range(1,count+1)],
        order=['init-separate','first-query-separate','cold-new-run','cold-result'],
        entry='ordinary init, then one actual CLI child per Program Run/file rows or saved Result',
        savedOriginals='first three measured successful Runs, read cyclically without resubmission',
        timing='startup through child exit, response and materialized-row oracle; child duration also retained',
        diagnosticStopMs=1000, close='actual CLI process exit, no SDK Host.close or native-arena ACK inferred')
    environment = dict(platform=sys.platform, architecture=platform.machine(), osRelease=platform.release(),
        controllerPython=platform.python_version(), controllerExecutableSha256=digest(Path(sys.executable).read_bytes()))
    binding = dict(cohortSha256=cohort, environmentSha256=digest(wire(environment)),
                   historyProtocolSha256=digest(wire(protocol)))
    state, executable = output/'new-state', consumer/'bin/actql.mjs'
    report = dict(sourceSha=args.source, **binding, executionPath='native-cli', selection='native-operations',
        mode=args.mode, environment=environment, historyProtocol=protocol, latency=[],
        functional={**binding,'rows':[]}, cleanup=dict(closed=False), installedPayloadsUnchanged=False,
        packageFailure=None, commands=[], savedOriginals=[], publicCallAttempts=dict(init=0,run=0,result=0),
        structuralCounters=None, population=None, fullPerformanceAccepted=False,
        qualification='Native process latency/functional selection only; no retained-Host warm, matched comparator, history, safety or release acceptance.')
    originals, runs = [], set()
    active = 'init'

    def measured(row, action):
        start = time.perf_counter_ns()
        try:
            action(row)
            row.update(completed=True,verified=True)
        except BaseException as error:
            row.update(completed=False,verified=False,error=dict(name=type(error).__name__,message=str(error)))
            raise
        finally:
            end = time.perf_counter_ns()
            row['wallNs'] = end-start
            record = row.get('command')
            if record:
                row.update(pid=record['pid'],childWallNs=record['wallNs'],cpuUserUs=record['cpuUserUs'],
                    cpuSystemUs=record['cpuSystemUs'],cpuScope=record['cpuScope'],
                    peakRssBytes=record['childReportedMaximumRssBytes'], rssScope=record['memoryScope'])
                if row.get('verified'):
                    row['publicTiming'] = dict(kind='cli-result-exit', startNs=start,
                        exitNs=row['exitObservedNs'], observedNs=end, endNs=end)

    def invoke(row, arguments, name):
        record = command(executable,arguments,state,output,name)
        row['exitObservedNs'] = time.perf_counter_ns()
        row['command'] = record;report['commands'].append(record)
        assert record['code'] == 0, 'Original public command failed; do not retry or resubmit'
        return record

    def new_query(fixture, row, name):
        query, destination = state/(name+'.aql'), state/(name+'.jsonl')
        query_bytes=query.read_bytes()
        assert query_bytes==(fixture['text']+';\n').encode(), 'Actual selected query file differs from the fixture'
        row.update(queryPath=str(query),queryFileSha256=digest(query_bytes),outputPath=str(destination),
            querySha256=digest(wire(fixture['text'])),expectedSha256=digest(wire(fixture['expected'])))
        report['publicCallAttempts']['run'] += 1
        record = invoke(row,['run',query.name,'--output',destination.name,'--json'],name)
        response = json.loads(record['stdout']);row['publicResponse'] = response
        row['publicRunId'] = response['run']['run_id']
        assert response['run']['status'] == 'succeeded' and response['delivery_status'] == 'delivered', 'Original admitted Run/delivery did not succeed'
        assert isinstance(row['publicRunId'],str) and row['publicRunId'] and row['publicRunId'] not in runs, 'New SQL reused an original Run'
        runs.add(row['publicRunId'])
        deliveries = response['deliveries'];assert len(deliveries)==1
        delivery = deliveries[0];assert delivery['run_id']==row['publicRunId'] and delivery['status']=='delivered'
        request = delivery['request'];assert request['path']==str(destination) and request['format']=='jsonl'
        selected = dict(runId=row['publicRunId'],resultName=request['result'],resultCid=request['result_cid'])
        assert all(isinstance(value,str) and value for value in selected.values())
        row.update(runRefSha256=digest(wire(dict(runId=row['publicRunId']))),resultRefSha256=digest(wire(selected)))
        assert stat.S_ISREG(destination.lstat().st_mode) and destination.stat().st_size<=4*1024*1024
        value = [json.loads(line)for line in destination.read_text().splitlines()]
        row['actualSha256'] = digest(wire(value));assert value==fixture['expected'], 'Independent materialized-row oracle differs'
        return dict(**selected,runRefSha256=row['runRefSha256'],resultRefSha256=row['resultRefSha256'],
                    expected=fixture['expected'],expectedSha256=row['expectedSha256'])

    try:
        report['publicCallAttempts']['init'] += 1
        initial = command(executable,['init',state.name],output,output,'init')
        report['initialization'] = initial;report['commands'].append(initial)
        assert initial['code']==0,'Ordinary init failed'
        active = 'first-query-separate'
        report['firstQuery'] = dict(publicOperationId=str(uuid.uuid4()),stateId=str(state))
        (state/'first.aql').write_text(protocol['firstQuery']['text']+';\n')
        measured(report['firstQuery'],lambda row:new_query(protocol['firstQuery'],row,'first'))
        for operation in ['cold-new-run','cold-result']:
            active = operation;fresh = operation=='cold-new-run'
            workload = (dict(kind='new-durable-run-result-file-rows',fixtures=[dict(querySha256=digest(wire(f['text'])),expectedSha256=digest(wire(f['expected'])))for f in protocol['queries']])
                if fresh else dict(kind='saved-original-result-rows',originals=[{k:r[k]for k in ['runRefSha256','resultRefSha256','expectedSha256']}for r in originals]))
            series = dict(**binding,operation=operation,mode=args.mode,profiled=False,load=args.load,
                publicWorkload=workload,fixtureSha256=digest(wire(workload)),samples=[],stoppedEarly=False)
            report['latency'].append(series)
            for iteration in range(count):
                row = dict(**binding,fixtureSha256=series['fixtureSha256'],iteration=iteration,
                           publicOperationId=str(uuid.uuid4()),stateId=str(state))
                series['samples'].append(row)
                if fresh:(state/f'new-{iteration}.aql').write_text(protocol['queries'][iteration]['text']+';\n')
                def execute(row):
                    if fresh:
                        original = new_query(protocol['queries'][iteration],row,f'new-{iteration}')
                        if len(originals)<3:originals.append(original)
                    else:
                        original=originals[iteration%len(originals)]
                        row.update({k:original[k]for k in ['runRefSha256','resultRefSha256','expectedSha256']})
                        row['publicRunId']=original['runId'];report['publicCallAttempts']['result']+=1
                        record=invoke(row,['result',original['runId'],'--result',original['resultName'],'--format','jsonl'],f'result-{iteration}')
                        value=[json.loads(line)for line in record['stdout'].splitlines()]
                        row['actualSha256']=digest(wire(value));assert value==original['expected'],'Saved original rows differ'
                measured(row,execute)
                if row['wallNs']>=protocol['diagnosticStopMs']*1_000_000:
                    series.update(stoppedEarly=True,stopReason='obvious slow sample; no acceptance distribution')
                    report['stoppedAt']=operation;break
            if series['stoppedEarly']:break
    except BaseException as error:
        report['firstFailure']=dict(operation=active,name=type(error).__name__,message=str(error))
        if report['latency']:report['latency'][-1]['stoppedEarly']=True
    finally:
        report['cleanup']=dict(closed=all(r['code']is not None for r in report['commands']),
            scope='Actual synchronous CLI children exited; no SDK close or arena ACK inferred')
        try:
            assert verify_packages('native',manifest_path,consumer,args.source)[2]==before
            report['installedPayloadsUnchanged']=True
        except BaseException as error:report['packageFailure']=str(error)
        report['savedOriginals']=originals
        for series in report['latency']:
            rows=series['samples'];complete=(len(rows)==count and all(r['verified']for r in rows)and
                not report.get('firstFailure')and report['packageFailure']is None and report['cleanup']['closed'])
            report['functional']['rows'].append(dict(operation=series['operation'],fixtureSha256=series['fixtureSha256'],completed=complete,
                expectedSha256=digest(wire([r.get('expectedSha256')for r in rows])),
                **({'actualSha256':digest(wire([r.get('actualSha256')for r in rows]))}if complete else {})))
        write(output/'measurements.json',report)
    return 1 if report.get('firstFailure')or report['packageFailure']or not report['cleanup']['closed']else 0


@cache
def current_sqlite_format():
    root = Path(__file__).resolve().parent.parent
    generated = root / 'adapters/store-local/local-sqlite-format.generated.mts'
    read_formats = (
        'const {localSqliteFormat, localSqlitePublicationFormat} = await import(process.argv[1]);'
        'process.stdout.write(JSON.stringify([localSqliteFormat, localSqlitePublicationFormat]));'
    )
    journal, publication = json.loads(subprocess.check_output([
        'node', '--experimental-strip-types', '--input-type=module',
        '-e', read_formats, generated.as_uri(),
    ], timeout=10))
    specification = json.loads((root / 'scripts/local-sqlite-format.json').read_bytes())

    def catalog(physical):
        return tuple(tuple(entry[key] for key in ('kind', 'name', 'table', 'ddl'))
                     for entry in physical['catalog'])

    return {
        'APPLICATION_ID': journal['applicationId'],
        'STATE_DIRECTORY': journal['storeLocation']['stateDirectory'],
        'JOURNAL_DATABASE_FILE': journal['storeLocation']['journalDatabaseFile'],
        'JOURNAL_MODE': journal['connectionProfile']['journalMode'],
        'LOCKING_MODE': journal['connectionProfile']['lockingMode'],
        'SYNCHRONOUS': journal['connectionProfile']['synchronous'],
        'RUN_DEFINITION_EXPRESSION': specification['selector']['runDefinition']['expression'],
        'CATALOG': catalog(journal),
        'READ_CATALOG': journal['readCatalog'],
        'PUBLICATION_APPLICATION_ID': publication['applicationId'],
        'PUBLICATION_RESULTS_DIRECTORY': publication['storeLocation']['resultsDirectory'],
        'PUBLICATION_DATABASE_FILE': publication['storeLocation']['publicationDatabaseFile'],
        'PUBLICATION_CATALOG': catalog(publication),
        'READ_PUBLICATION_CATALOG': publication['readCatalog'],
    }


class ClosedRunRows:
    def __init__(self, connection, *, require_current, publication=False):
        self.connection = connection
        if publication:
            physical = current_sqlite_format()
            require_closed_catalog(connection, physical['PUBLICATION_APPLICATION_ID'],
                                   physical['PUBLICATION_CATALOG'], physical['READ_PUBLICATION_CATALOG'],
                                   role='Publication')
            self.current = True
            return
        tables = connection.execute(
            "SELECT name FROM main.sqlite_schema WHERE type = 'table' AND name IN ('actql_records','core_bytes')"
        ).fetchall()
        self.current = tables == [('actql_records',)]
        if self.current:
            physical = current_sqlite_format()
            require_closed_catalog(connection, physical['APPLICATION_ID'], physical['CATALOG'],
                                   physical['READ_CATALOG'], role='Local')
        elif require_current or tables != [('core_bytes',)]:
            raise ValueError('Expected the canonical closed SQLite Local store')

    def scan(self, namespace, limit):
        prefix = f'namespace:{len(namespace)}:{namespace}:'
        if self.current:
            rows = self.connection.execute(
                'SELECT record_key,revision,CASE WHEN length(body) <= 1048576 THEN body END '
                'FROM main.actql_records WHERE namespace = ? ORDER BY record_key LIMIT ?', (namespace, limit))
            return ((prefix + name, revision, body) for name, revision, body in rows)
        return self.connection.execute('SELECT key,generation,CASE WHEN length(payload) <= 1048576 THEN payload END '
                                       'FROM main.core_bytes WHERE key >= ? AND key < ? ORDER BY key LIMIT ?',
                                       (prefix, prefix[:-1] + ';', limit))

    def row(self, namespace, identity, key):
        if self.current:
            return self.connection.execute(
                'SELECT revision,CASE WHEN length(body) <= 1048576 THEN body END '
                'FROM main.actql_records WHERE namespace = ? AND record_key = ?', (namespace, identity)).fetchone()
        return self.connection.execute('SELECT generation,CASE WHEN length(payload) <= 1048576 THEN payload END '
                                       'FROM main.core_bytes WHERE key = ?', (key,)).fetchone()


def require_closed_catalog(connection, application_id, catalog, read_catalog, *, role):
    if (connection.execute('PRAGMA main.application_id').fetchone() != (application_id,)
            or connection.execute(read_catalog).fetchall() != sorted(catalog, key=lambda row: row[1])):
        raise ValueError(f'Closed SQLite catalog differs from the canonical {role} format')


def closed_file_identity(metadata):
    return (metadata.st_dev, metadata.st_ino, metadata.st_size,
            metadata.st_mtime_ns, metadata.st_ctime_ns)


@contextmanager
def closed_sqlite_snapshot(database):
    """Read an original closed SQLite file without creating sidecars."""
    directory = database.parent
    sidecars = [database.with_name(database.name + suffix) for suffix in ('-wal', '-shm', '-journal')]
    directory_before = directory.lstat()

    def closed():
        return (stat.S_ISDIR(directory_before.st_mode)
                and closed_file_identity(directory.lstat()) == closed_file_identity(directory_before)
                and not any(path.exists() or path.is_symlink() for path in sidecars))

    if not closed():
        raise ValueError('Expected the original closed SQLite state directory')
    held = os.open(database, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        metadata = os.fstat(held)
        identity = closed_file_identity(metadata)
        if not stat.S_ISREG(metadata.st_mode) or closed_file_identity(database.lstat()) != identity:
            raise ValueError('Expected the original regular SQLite state file')
        # A closed WAL database has no sidecars. Immutable read-only access
        # keeps the observation from creating new WAL or shared-memory files.
        connection = sqlite3.connect(database.as_uri() + '?mode=ro&immutable=1', uri=True, isolation_level=None)
        try:
            connection.execute('BEGIN')
            yield {'device':str(metadata.st_dev),'inode':str(metadata.st_ino)}, connection
            connection.execute('ROLLBACK')
        finally:
            connection.close()
        if (not closed() or closed_file_identity(database.lstat()) != identity
                or closed_file_identity(os.fstat(held)) != identity):
            raise ValueError('Closed SQLite state changed during observation')
    finally:
        os.close(held)


@contextmanager
def closed_run_snapshot(state, *, require_current):
    """Observe the adopted closed Store through one read-only SQLite transaction."""
    with closed_sqlite_snapshot(state / 'state' / 'client.sqlite3') as (store, connection):
        yield store, ClosedRunRows(connection, require_current=require_current)


@contextmanager
def closed_canonical_store_pair(root, *, expected_journal=None, expected_publication=None):
    """Hold both canonical physical stores from the same admitted installation root."""
    physical = current_sqlite_format()
    root_before = root.lstat()
    if not stat.S_ISDIR(root_before.st_mode):
        raise ValueError('Expected the admitted SQLite installation root')
    journal = root / physical['STATE_DIRECTORY'] / physical['JOURNAL_DATABASE_FILE']
    publication = root / physical['PUBLICATION_RESULTS_DIRECTORY'] / physical['PUBLICATION_DATABASE_FILE']
    with closed_sqlite_snapshot(journal) as (journal_identity, journal_connection):
        with closed_sqlite_snapshot(publication) as (publication_identity, publication_connection):
            if journal_identity == publication_identity:
                raise ValueError('Journal and Publication must be distinct physical SQLite files')
            require_closed_catalog(journal_connection, physical['APPLICATION_ID'], physical['CATALOG'],
                                   physical['READ_CATALOG'], role='Journal')
            require_closed_catalog(publication_connection, physical['PUBLICATION_APPLICATION_ID'],
                                   physical['PUBLICATION_CATALOG'], physical['READ_PUBLICATION_CATALOG'],
                                   role='Publication')
            if (expected_journal is None) != (expected_publication is None):
                raise ValueError('Both original SQLite file identities are required for a reopened population')
            if expected_journal is not None and (journal_identity, publication_identity) != (
                    expected_journal, expected_publication):
                raise ValueError('Closed SQLite pair differs from the original file identities')
            yield (journal_identity, journal_connection), (publication_identity, publication_connection)
    if closed_file_identity(root.lstat()) != closed_file_identity(root_before):
        raise ValueError('Admitted SQLite installation root changed during observation')


def selected_run_rows(connection, namespaces, limit, *, total_byte_limit=None):
    groups = {}
    bytes_read = 0
    for namespace in namespaces:
        selected = connection.scan(namespace, limit + 1)
        records = []
        for row in selected:
            if len(records) >= limit or type(row[2]) is not bytes:
                raise ValueError('Closed SQLite inventory exceeded its original row bound')
            bytes_read += len(row[2])
            if total_byte_limit is not None and bytes_read > total_byte_limit:
                raise ValueError('Closed SQLite inventory exceeded its original byte bound')
            records.append(row)
        groups[namespace] = records
    return groups



def retained_delivery_key(namespace, identity):
    if not isinstance(identity, str) or not re.fullmatch(r'(?:sha256:)?[a-f0-9]{64}', identity):
        raise ValueError('Invalid original delivery identity')
    return f'namespace:{len(namespace)}:{namespace}:{identity}'



def retained_delivery_row(connection, namespace, identity, expected_generation=0):
    key = retained_delivery_key(namespace, identity)
    row = connection.row(namespace, identity, key)
    if (row is None or type(row[0]) is not int or row[0] < 0 or type(row[1]) is not bytes
            or expected_generation is not None and row[0] != expected_generation):
        raise ValueError(f'Missing original delivery row: {namespace}')
    return row



def retained_publication_contract(connection, identity, identity_field, *, verify_digest=False):
    if not isinstance(identity, str) or not re.fullmatch(r'sha256:[a-f0-9]{64}', identity):
        raise ValueError('Invalid original publication contract identity')
    _, body = retained_delivery_row(connection, 'publication_contract', identity)
    value = json.loads(body)
    if value[identity_field] != identity:
        raise ValueError('Original delivery contract differs from its locator')
    if verify_digest:
        unsigned = {key: field for key, field in value.items() if key != identity_field}
        if wire(value) != body or identity != 'sha256:' + digest(wire(unsigned)):
            raise ValueError('Original Publication contract bytes differ from their CID')
    return body, value



def retained_paired_allocation(results, connection, material, extent):
    capacity = connection.connection.execute(
        'SELECT reserved_bytes,reserved_objects FROM main.actql_capacity WHERE namespace = ? AND reservation_key = ?',
        ('publication_payload', material)).fetchone()
    if capacity != (extent, 1):
        raise ValueError('Original Publication carrier reservation differs from its sealed extent')
    revision, raw = retained_delivery_row(connection, 'publication_payload_allocation', material,
                                          expected_generation=None)
    match = re.fullmatch(r'(alloc-' + material[7:] + r'-[1-9][0-9]{0,15})\|([0-9]{1,16})\|([0-9]{1,16})',
                         raw.decode('ascii'))
    if revision < 1 or match is None:
        raise ValueError('Original Publication carrier allocation is unowned')
    name, device, inode = match.groups()
    path = results / name
    held = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_DIRECTORY)
    try:
        directory = os.fstat(held)
        if ((str(directory.st_dev), str(directory.st_ino)) != (device, inode)
                or closed_file_identity(directory) != closed_file_identity(path.lstat())):
            raise ValueError('Original Publication carrier allocation directory was replaced')
    finally:
        os.close(held)
    return dict(device=device, inode=inode, revision=str(revision), bodySha256=digest(raw),
                reservedBytes=extent, reservedObjects=1)


def retained_result_carrier(state, connection, reference, manifest, artifact, *, expected_rows=EXPECTED,
                            paired_index=None, result_name=SEEDED_COLD_RESULT_NAME):
    scope = dict(authority_scope_cid=reference['authorityScopeCid'], namespace_id=reference['namespaceId'],
                 run_definition_cid=reference['runDefinitionCid'])
    if paired_index is None:
        # Common publication_index_scope_storage_key hashes these ordered fields.
        key = digest(wire(dict(scope, version='actql-public-index-key/0.1')))
        _, index_pointer = retained_delivery_row(connection, 'public_index', key)
        index_cid = index_pointer.decode('ascii')
        _, index = retained_publication_contract(connection, index_cid, 'public_index_entry_cid')
    else:
        index = paired_index
        index_cid = index['public_index_entry_cid']
    paired = paired_index is not None
    receipt_cid = index['run_receipt_cid']
    _, receipt = retained_publication_contract(connection, receipt_cid, 'receipt_identity_cid', verify_digest=paired)
    if (any(index[field] != value for field, value in scope.items())
            or index['result_manifest_cid'] != manifest['result_manifest_cid']
            or receipt['result_manifest_cid'] != manifest['result_manifest_cid']
            or receipt['result_manifest'] != manifest
            or any(value['invocation_cid'] != index['invocation_cid'] for value in (receipt, manifest, artifact))
            or set(manifest['results']) != {result_name}
            or len(index['durable_result_binding_cids']) != 1):
        raise ValueError('Committed publication differs from the delivered original named Result')
    binding_cid, = index['durable_result_binding_cids']
    _, binding = retained_publication_contract(connection, binding_cid, 'durable_result_binding_cid',
                                                verify_digest=paired)
    material_cid = binding['material_generation_cid']
    fields = ('invocation_cid', 'logical_result_cid', 'result_definition_cid', 'result_schema_cid',
              'ordering_evidence_cid', 'effective_retention_policy_cid')
    extent = binding['byte_count']
    if (binding['run_definition_cid'] != scope['run_definition_cid']
            or any(binding[field] != artifact[field] for field in fields)
            or type(binding['row_count']) is not int or binding['row_count'] != len(expected_rows)
            or type(extent) is not int or extent <= 0
            or not isinstance(material_cid, str) or not re.fullmatch(r'sha256:[a-f0-9]{64}', material_cid)):
        raise ValueError('Committed durable binding differs from the original named Result')
    namespace = 'publication_payload' if paired else 'payload_record'
    generation, body = retained_delivery_row(connection, namespace, material_cid, expected_generation=None)
    record = json.loads(body)
    request_wire = record['request_json']
    if type(request_wire) is not str:
        raise ValueError('Invalid original sealed carrier request')
    request_raw = request_wire.encode('utf-8')
    request = json.loads(request_raw)
    max_bytes = request['max_bytes']
    if (type(max_bytes) is not str or not re.fullmatch(r'[1-9][0-9]{0,18}', max_bytes)
            or not extent <= int(max_bytes) < 2**63):
        raise ValueError('Sealed carrier exceeds its original request extent')
    expected_request = dict(publication_attempt_cid=index['publication_attempt_cid'],
                            material_generation_cid=material_cid, result_definition_cid=binding['result_definition_cid'],
                            result_schema_cid=binding['result_schema_cid'], durable_codec_cid=binding['codec_contract_cid'],
                            row_count=str(binding['row_count']), logical_relation_cid=binding['logical_result_cid'],
                            ordering_evidence_cid=binding['ordering_evidence_cid'],
                            store_authority_cid=binding['store_authority_cid'])
    physical_sha = binding['physical_sha256']
    if (generation == 0 or record['revision'] != str(generation) or record['state'] != 'sealed'
            or record['actual_bytes'] != str(extent) or record['physical_digest'] != 'sha256:' + physical_sha
            or record['request_cid'] != 'sha256:' + digest(request_raw)
            or any(request[field] != value for field, value in expected_request.items())):
        raise ValueError('Sealed carrier record differs from its original durable binding')

    if paired:
        results = state / current_sqlite_format()['PUBLICATION_RESULTS_DIRECTORY']
        record_fixture = Path(__file__).resolve().parent / 'fixtures' / 'python-local-payload-record.json'
        expected_record_version = json.loads(record_fixture.read_bytes())['record_version']
        if (record['version'] != expected_record_version
                or not re.fullmatch(r'[a-f0-9]{64}', physical_sha)
                or (record['ownership_device'], record['ownership_inode']) != (record['device'], record['inode'])):
            raise ValueError('Original Publication carrier does not have a sealed physical owner')
        allocation = retained_paired_allocation(results, connection, material_cid, extent)
    else:
        results = state / 'source' / 'results'
    path = results / ('payload-' + material_cid[7:])
    with open(path, 'rb', opener=lambda name, flags: os.open(name, flags | os.O_NOFOLLOW | os.O_NONBLOCK)) as file:
        physical = os.fstat(file.fileno())
        if (not stat.S_ISREG(physical.st_mode) or physical.st_size != extent
                or (str(physical.st_dev), str(physical.st_ino)) != (record['device'], record['inode'])):
            raise ValueError('Original sealed carrier file identity or extent differs')
        contents = hashlib.sha256()
        remaining = extent
        while remaining:
            block = file.read(min(remaining, 65536))
            if not block:
                break
            contents.update(block)
            remaining -= len(block)
        extra = file.read(1)
        after = os.fstat(file.fileno())
        selected = path.lstat()
        def identity(metadata):
            return (metadata.st_dev, metadata.st_ino, metadata.st_size, metadata.st_mtime_ns, metadata.st_ctime_ns)
        if (identity(physical) != identity(after) or identity(physical) != identity(selected)
                or remaining or extra or contents.hexdigest() != physical_sha):
            raise ValueError('Original sealed carrier file bytes differ')
    observation = dict(indexCid=index_cid, runReceiptCid=receipt_cid, bindingCid=binding_cid, materialCid=material_cid,
                       manifestCid=manifest['result_manifest_cid'], artifactCid=artifact['result_artifact_cid'],
                       physicalBytes=extent, physicalSha256=physical_sha, sealedRecordSha256=digest(body),
                       device=str(physical.st_dev), inode=str(physical.st_ino))
    if paired:
        observation.update(allocation=allocation, storeAuthorityCid=binding['store_authority_cid'])
    return observation



def retained_delivery_records(connection, groups, reference, *, expected_rows=EXPECTED, verify_digests=False,
                              result_name=SEEDED_COLD_RESULT_NAME):
    run = reference['runDefinitionCid']
    delivered = b''.join(wire(row) + b'\n' for row in expected_rows)
    delivered_digest = digest(delivered)
    clocks = {}
    for _, generation, body in groups['client_local_read_evidence']:
        packet = json.loads(body)
        raw = packet['egress_admission']
        admission = json.loads(raw)
        attempt_id = admission['attempt_id']
        if (generation != 0 or attempt_id in clocks or admission['run_definition_cid'] != run
                or admission['authority_scope_cid'] != reference['authorityScopeCid']
                or admission['result_name'] != result_name):
            raise ValueError('Different original warm Result clock')
        if verify_digests and (
                'sha256:' + digest(packet['authorization_context'].encode()) != admission['authorization_context_cid']
                or 'sha256:' + digest(packet['data_ceiling'].encode()) != admission['data_ceiling_cid']):
            raise ValueError('Publication read evidence differs from its authorization or ceiling CID')
        clocks[attempt_id] = (packet, admission, 'sha256:' + digest(raw.encode('utf-8')), digest(body))

    attempts = []
    locators = {(key, generation, body) for key, generation, body in groups['delivery_attempt']}
    for key, generation, body in groups['delivery_record_head']:
        head = json.loads(body)
        attempt_cid = head['delivery_attempt_cid']
        record_cid = head['delivery_record_cid']
        receipt_cid = head['result_delivery_receipt_cid']
        retained_head, _ = retained_publication_contract(connection, record_cid, 'delivery_record_cid', verify_digest=verify_digests)
        attempt_body, attempt = retained_publication_contract(connection, attempt_cid, 'delivery_attempt_cid', verify_digest=verify_digests)
        grant_cid = attempt['result_read_grant_cid']
        grant_body, grant = retained_publication_contract(connection, grant_cid, 'result_read_grant_cid', verify_digest=verify_digests)
        receipt_body, receipt = retained_publication_contract(connection, receipt_cid, 'result_delivery_receipt_cid', verify_digest=verify_digests)
        attempt_key = 'namespace:16:delivery_attempt:' + digest(attempt['attempt_id'].encode('utf-8'))
        locator = (attempt_key, 0, attempt_cid.encode('ascii'))
        if locator not in locators:
            raise ValueError('Original delivery attempt locator differs from the selected attempt')
        locators.remove(locator)
        _, usage_body = retained_delivery_row(connection, 'result_read_grant_usage', grant_cid)
        usage = json.loads(usage_body)
        if (usage['grant_cid'] != grant_cid or usage['delivery_attempt_cids'] != [attempt_cid]
                or type(usage['use_count']) is not int or usage['use_count'] != 1
                or type(usage['max_uses']) is not int or usage['max_uses'] != 1):
            raise ValueError('Original single-use delivery grant has different retained usage')
        original_clock = clocks.pop(attempt['attempt_id'], None)
        if original_clock is None:
            raise ValueError('Settled delivery did not retain its one original clock')
        packet, admission, egress_cid, clock_sha = original_clock
        common = ('result_manifest_cid', 'result_artifact_cid', 'result_name', 'run_definition_cid')
        context = admission['authorization_context_cid']
        if verify_digests and key != 'namespace:20:delivery_record_head:' + attempt_cid:
            raise ValueError('Publication head does not use the exact original attempt CID')
        if (generation != 1 or head['state'] != 'succeeded' or head['sequence'] != 1
                or not key.endswith(':' + attempt_cid) or body != retained_head
                or head['confirmed_byte_count'] != len(delivered) or head['delivered_sha256'] != delivered_digest
                or receipt['delivered_byte_count'] != len(delivered) or receipt['delivered_sha256'] != delivered_digest
                or any(attempt[field] != admission[field] or receipt[field] != admission[field] for field in common)
                or grant['run_definition_cid'] != run or grant['authority_scope_cid'] != reference['authorityScopeCid']
                or grant['namespace_id'] != reference['namespaceId'] or grant['result_manifest_cid'] != admission['result_manifest_cid']
                or grant['results'] != [{'result_name': result_name, 'result_artifact_cid': admission['result_artifact_cid']}]
                or grant['authorization_context_cid'] != context or receipt['authorization_context_cid'] != context
                or grant['egress_admission_cid'] != egress_cid or receipt['egress_admission_cid'] != egress_cid):
            raise ValueError('Settled delivery differs from its original clock, grant, receipt or bytes')
        custody = [clock_sha, *(digest(value) for value in (attempt_body, body, receipt_body, grant_body, usage_body))]
        result = dict(attemptCid=attempt_cid, recordCid=record_cid, receiptCid=receipt_cid,
                      grantCid=grant_cid, egressAdmissionCid=egress_cid, custodySha256=digest(wire(custody)),
                      artifactCid=admission['result_artifact_cid'], manifestCid=admission['result_manifest_cid'])
        attempts.append(result)
    if clocks or locators:
        raise ValueError('Warm Result did not retain a bijection between clocks, locators and terminal attempts')
    return attempts



def retained_delivery_attempts(state, connection, groups, reference, *, expected_rows=EXPECTED, result_name=SEEDED_COLD_RESULT_NAME):
    attempts = retained_delivery_records(connection, groups, reference, expected_rows=expected_rows, result_name=result_name)
    published = {(attempt['manifestCid'], attempt['artifactCid']) for attempt in attempts}
    if len(published) != 1:
        raise ValueError('Warm deliveries selected different published Results')
    (manifest_cid, artifact_cid), = published
    _, manifest = retained_publication_contract(connection, manifest_cid, 'result_manifest_cid')
    _, artifact = retained_publication_contract(connection, artifact_cid, 'result_artifact_cid')
    if (manifest['run_definition_cid'] != reference['runDefinitionCid'] or manifest['results'][result_name] != artifact):
        raise ValueError('Published manifest does not bind the selected named Result artifact')
    carrier = retained_result_carrier(state, connection, reference, manifest, artifact, expected_rows=expected_rows, result_name=result_name)
    return attempts, carrier



def priority_issued_runs(child):
    first = child['firstQuery']
    series = {value['operation']: value['samples'] for value in child['latency']}
    fresh = [first, *series.get('warm-select', ())]
    saved = series.get('warm-result', ())
    if len(fresh) > 101 or len(saved) > 100 or any(not row['completed'] or not row['verified'] for row in (*fresh, *saved)):
        raise ValueError('Expected bounded verified public priority samples')
    issued = child['issuedOriginals']
    if len(fresh) != len(issued):
        raise ValueError('Closed inventory lacks the original issuance sequence')
    by_result = {}
    seen_operations = set()
    for sample, original in zip(fresh, issued, strict=True):
        reference, selected, rows = (original[name] for name in ('runRef', 'resultRef', 'expected'))
        run, result, expected = (digest(wire(value)) for value in (reference, selected, rows))
        if (sample['publicOperationId'] != original['publicOperationId'] or sample['publicOperationId'] in seen_operations
                or selected != dict(run=reference, resultName=SEEDED_COLD_RESULT_NAME) or result in by_result
                or (sample['runRefSha256'], sample['resultRefSha256'], sample['expectedSha256'], sample['actualSha256'])
                != (run, result, expected, expected)):
            raise ValueError('Closed inventory issuance differs from the waited public sample')
        seen_operations.add(sample['publicOperationId'])
        by_result[result] = dict(original=original, runRefSha256=run, resultRefSha256=result,
                                 expectedSha256=expected, operations=[sample['publicOperationId']])
    for sample in saved:
        group = by_result.get(sample['resultRefSha256'])
        if (group is None or sample['publicOperationId'] in seen_operations or
                (sample['runRefSha256'], sample['expectedSha256'], sample['actualSha256']) !=
                (group['runRefSha256'], group['expectedSha256'], group['expectedSha256'])):
            raise ValueError('Closed inventory Saved sample differs from the originally issued Result')
        seen_operations.add(sample['publicOperationId'])
        group['operations'].append(sample['publicOperationId'])
    return list(by_result.values())


def priority_lineage(reference, run_row, locators, submissions):
    key, generation, run_body = run_row
    run = json.loads(run_body)
    definition, request = json.loads(run['run_definition']), json.loads(run['request'])
    cid = reference['runDefinitionCid']
    locator_id = digest('\0'.join(reference[field] for field in ('namespaceId', 'authorityScopeCid', 'runDefinitionCid')).encode())
    locator = locators['namespace:26:client_run_reference_index:' + locator_id]
    submission = submissions['namespace:24:client_submitted_intents:' + request['caller_request_id']]
    intent = json.loads(submission[2])
    admission = json.loads(intent['run_admission'])
    if (run['version'] != 'actql-native-client-run-row/0.1' or not run['publication_binding']
            or definition['run_definition_cid'] != cid or request['authority_scope_cid'] != reference['authorityScopeCid']
            or key != 'namespace:11:client_runs:' + request['logical_request_scope_cid']
            or locator[1] != 0 or type(generation) is not int or generation < 0
            or type(submission[1]) is not int or submission[1] < 0
            or intent['phase'] != 'ready' or intent['reference'].encode() != locator[2]
            or admission['request'] != run['request'] or admission['run_definition_cid'] != cid):
        raise ValueError('Original Run, locator and submitted intent differ')
    return {role: dict(key=row[0], generation=str(row[1]), sha256=digest(row[2]))
            for role, row in zip(('run', 'locator', 'submission'), (run_row, locator, submission), strict=True)}



def priority_delivery_groups(groups, references, *, paired=False):
    clock_role, attempt_role, head_role = 'client_local_read_evidence', 'delivery_attempt', 'delivery_record_head'
    by_run = {reference['runDefinitionCid']: {role: [] for role in (clock_role, attempt_role, head_role)}
              for reference in references}
    by_locator, by_attempt = {}, {}
    for row in groups[clock_role]:
        clock = json.loads(json.loads(row[2])['egress_admission'])
        run = clock['run_definition_cid']
        attempt_key = digest(clock['attempt_id'].encode())
        locator = 'namespace:16:delivery_attempt:' + attempt_key
        if paired and row[0] != f'namespace:{len(clock_role)}:{clock_role}:{attempt_key}':
            raise ValueError('Publication read evidence does not use the original attempt key')
        if locator in by_locator:
            raise ValueError('Duplicate priority delivery attempt clock')
        by_locator[locator] = run
        by_run[run][clock_role].append(row)
    for row in groups[attempt_role]:
        run = by_locator.pop(row[0])
        attempt = row[2].decode('ascii')
        if attempt in by_attempt:
            raise ValueError('Duplicate priority delivery attempt locator')
        by_attempt[attempt] = run
        by_run[run][attempt_role].append(row)
    for row in groups[head_role]:
        run = by_attempt.pop(json.loads(row[2])['delivery_attempt_cid'])
        by_run[run][head_role].append(row)
    if by_locator or by_attempt:
        raise ValueError('Unsettled priority delivery custody')
    return by_run



def cold_run_references(references, deliveries_per_run):
    run_count = len(references)
    delivery_count = run_count * deliveries_per_run
    if not 1 <= run_count <= delivery_count <= 31:
        raise ValueError('Seeded cold operation has an unexpected public population')
    return checked_run_references(references)


def checked_run_references(references):
    references_by_run = {}
    for ref in references:
        if (set(ref) != {'namespaceId','authorityScopeCid','runDefinitionCid'}
                or ref['namespaceId'] != 'local'
                or any(re.fullmatch(r'sha256:[a-f0-9]{64}', ref[key]) is None
                       for key in ('authorityScopeCid','runDefinitionCid'))
                or ref['authorityScopeCid'] != references[0]['authorityScopeCid']
                or ref['runDefinitionCid'] in references_by_run):
            raise ValueError('Cold new Run has a foreign or repeated public reference')
        references_by_run[ref['runDefinitionCid']] = ref

    return references_by_run


COLD_JOURNAL_RUN_ROLES = ('client_runs', 'client_run_reference_index', 'client_submitted_intents')
COLD_PUBLICATION_DELIVERY_ROLES = ('client_local_read_evidence', 'delivery_attempt', 'delivery_record_head')


def cold_run_inventory_rows(journal, publication, run_count, delivery_count):
    byte_limit = 16 * 1024 * 1024
    rows = selected_run_rows(journal, COLD_JOURNAL_RUN_ROLES, run_count, total_byte_limit=byte_limit)
    remaining = byte_limit - sum(len(body) for records in rows.values() for _, _, body in records)
    rows.update(selected_run_rows(publication, COLD_PUBLICATION_DELIVERY_ROLES, delivery_count,
                                  total_byte_limit=remaining))
    if (any(len(rows[role]) != run_count for role in COLD_JOURNAL_RUN_ROLES)
            or any(len(rows[role]) != delivery_count for role in COLD_PUBLICATION_DELIVERY_ROLES)):
        raise ValueError('Seeded cold operation has incomplete closed Run and delivery custody')
    return rows


def cold_run_inventory_lineage(rows, references_by_run):
    locators = {row[0]:row for row in rows['client_run_reference_index']}
    submissions = {row[0]:row for row in rows['client_submitted_intents']}
    lineage, bindings = {}, {}
    for row in rows['client_runs']:
        record = json.loads(row[2])
        definition = json.loads(record['run_definition'])['run_definition_cid']
        ref = references_by_run[definition]
        if definition in lineage:
            raise ValueError('Cold new Run has a duplicate original Run row')
        original = priority_lineage(ref, row, locators, submissions)
        del locators[original['locator']['key']]
        del submissions[original['submission']['key']]
        lineage[definition] = {'reference':ref, **original}
        bindings[definition] = (record['publication_binding'], record['request'])
    if locators or submissions or lineage.keys() != references_by_run.keys():
        raise ValueError('Cold new Run has foreign or unmatched original rows')
    return lineage, bindings


def closed_cold_run_inventory(state, references, *, deliveries_per_run=1, require_current=False):
    """Bind the seeded population's original Runs and terminal deliveries."""
    references_by_run = cold_run_references(references, deliveries_per_run)
    run_count = len(references)
    with closed_run_snapshot(state, require_current=require_current) as (store, connection):
        rows = cold_run_inventory_rows(connection, connection, run_count, run_count * deliveries_per_run)
        lineage, _ = cold_run_inventory_lineage(rows, references_by_run)
        batches = priority_delivery_groups(rows, references)
        acknowledgements = []
        custody = {field:set() for field in ('attemptCid','recordCid','receiptCid','grantCid')}
        for ref in references:
            selected = batches[ref['runDefinitionCid']]
            if any(len(entries) != deliveries_per_run for entries in selected.values()):
                raise ValueError('Seeded cold operation has a different original terminal delivery population')
            attempts, carrier = retained_delivery_attempts(state, connection, selected, ref)
            for attempt in attempts:
                for field, values in custody.items():
                    if attempt[field] in values:
                        raise ValueError('Seeded cold operation reused original delivery custody')
                    values.add(attempt[field])
            acknowledgements.append({'reference':ref,'attempts':attempts,'carrier':carrier})
    return {'status':'observed','store':store,
            'lineage':[lineage[ref['runDefinitionCid']] for ref in references],
            'acknowledgements':acknowledgements}


def retained_paired_journal_adoption(journal, identity):
    namespace = 'client_local_adoption'
    rows = list(journal.scan(namespace, 2))
    if len(rows) != 1:
        raise ValueError('Expected exactly one original Journal adoption row')
    (key, revision, raw), = rows
    adoption = json.loads(raw)
    identifiers = ('configuration_custody_cid', 'intent_cid')
    if (key != f'namespace:{len(namespace)}:{namespace}:adoption' or revision != 0
            or set(adoption) != {*identifiers, 'version', 'device', 'inode'}
            or adoption['version'] != 'actql-native-local-journal-custody/0.1'
            or any(re.fullmatch(r'sha256:[a-f0-9]{64}', adoption[field]) is None for field in identifiers)
            or any(adoption[field] != identity[field] for field in ('device', 'inode'))):
        raise ValueError('Original Journal adoption does not bind the held physical file')
    return dict(key=key, revision='0', sha256=digest(raw),
                configurationCustodyCid=adoption['configuration_custody_cid'], intentCid=adoption['intent_cid'])


def closed_paired_cold_ack_inventory(root, references, *, expected_journal=None, expected_publication=None,
                                     deliveries_per_run=1, expected_rows=EXPECTED):
    """Verify original Run lineage and exact terminal ACKs in their physical owners."""
    references_by_run = cold_run_references(references, deliveries_per_run)
    populations = {ref['runDefinitionCid']: (deliveries_per_run, expected_rows) for ref in references}
    return closed_paired_ack_populations(root, references, references_by_run, populations,
        expected_journal=expected_journal, expected_publication=expected_publication)


def retained_paired_result(root, publication, publication_identity, ref, run_binding, expected_rows, result_name,
                           *, selected_result=None):
    run = ref['runDefinitionCid']
    manifest_cid = None if selected_result is None else selected_result[0]['result_manifest_cid']
    scope = dict(authority_scope_cid=ref['authorityScopeCid'], namespace_id=ref['namespaceId'],
                 run_definition_cid=run)
    index_key = digest(wire(dict(scope, version='actql-public-index-key/0.1')))
    _, index_pointer = retained_delivery_row(publication, 'public_index', index_key)
    index_cid = index_pointer.decode('ascii')
    _, index = retained_publication_contract(publication, index_cid, 'public_index_entry_cid',
                                                verify_digest=True)
    request_cid = index['publication_request_cid']
    _, request = retained_publication_contract(publication, request_cid, 'publication_request_cid',
                                                verify_digest=True)
    authority = request['publication_target_cid']
    if manifest_cid is None:
        manifest_cid = index['result_manifest_cid']
        _, manifest = retained_publication_contract(publication, manifest_cid, 'result_manifest_cid',
                                                    verify_digest=True)
        artifact = manifest['results'][result_name]
        _, retained_artifact = retained_publication_contract(publication, artifact['result_artifact_cid'],
            'result_artifact_cid', verify_digest=True)
        if manifest['run_definition_cid'] != run or artifact != retained_artifact:
            raise ValueError('Published manifest does not bind the selected named Result artifact')
    else:
        manifest, artifact = selected_result
    expected_binding = wire([ref['namespaceId'], authority,
                             publication_identity['device'], publication_identity['inode']]).decode()
    if (not isinstance(authority, str) or not re.fullmatch(r'sha256:[a-f0-9]{64}', authority)
            or any(index[field] != expected for field, expected in scope.items())
            or any(request[field] != expected for field, expected in scope.items())
            or index['result_manifest_cid'] != manifest_cid or run_binding != expected_binding):
        raise ValueError('Journal Run does not bind its original physical Publication Store and Request')
    carrier = retained_result_carrier(root, publication, ref, manifest, artifact,
                                      expected_rows=expected_rows, paired_index=index, result_name=result_name)
    if carrier['storeAuthorityCid'] != authority:
        raise ValueError('Original sealed carrier belongs to a different Publication Store authority')
    return carrier, index_cid, request_cid, expected_binding


def closed_paired_ack_populations(root, references, references_by_run, populations, *,
                                  expected_journal=None, expected_publication=None,
                                  result_name=SEEDED_COLD_RESULT_NAME):
    run_count = len(references)
    delivery_count = sum(count for count, _ in populations.values())
    if not 1 <= run_count <= 101 or not run_count <= delivery_count <= 201:
        raise ValueError('Original paired Run or delivery population exceeds its bound')
    with closed_canonical_store_pair(root, expected_journal=expected_journal,
                                     expected_publication=expected_publication) as snapshots:
        (journal_identity, journal_connection), (publication_identity, publication_connection) = snapshots
        journal = ClosedRunRows(journal_connection, require_current=True)
        publication = ClosedRunRows(publication_connection, require_current=True, publication=True)
        adoption = retained_paired_journal_adoption(journal, journal_identity)
        publication_roles = (*COLD_PUBLICATION_DELIVERY_ROLES, 'public_index', 'publication_contract',
                             'publication_payload', 'publication_payload_allocation', 'result_read_grant_usage',
                             'result_schema')
        if (any(next(journal.scan(role, 1), None) is not None for role in publication_roles)
                or any(next(publication.scan(role, 1), None) is not None
                       for role in (*COLD_JOURNAL_RUN_ROLES, 'client_local_adoption'))
                or next(publication.scan('payload_record', 1), None) is not None
                or next(journal.scan('payload_record', 1), None) is not None):
            raise ValueError('Closed Run or publication rows occur in the wrong physical Store')
        rows = cold_run_inventory_rows(journal, publication, run_count, delivery_count)
        lineage, bindings = cold_run_inventory_lineage(rows, references_by_run)
        batches = priority_delivery_groups(rows, references, paired=True)
        acknowledgements = []
        custody = {field:set() for field in ('attemptCid', 'recordCid', 'receiptCid', 'grantCid')}
        for ref in references:
            run = ref['runDefinitionCid']
            batch = batches[run]
            deliveries_per_run, expected_rows = populations[run]
            if any(len(entries) != deliveries_per_run for entries in batch.values()):
                raise ValueError('Paired cold operation has a different original terminal delivery population')
            attempts = retained_delivery_records(publication, batch, ref, expected_rows=expected_rows,
                                                  verify_digests=True, result_name=result_name)
            selected = {(entry['manifestCid'], entry['artifactCid']) for entry in attempts}
            if len(selected) != 1:
                raise ValueError('Paired deliveries selected different published Results')
            (manifest_cid, artifact_cid), = selected
            _, manifest = retained_publication_contract(publication, manifest_cid, 'result_manifest_cid',
                                                        verify_digest=True)
            _, artifact = retained_publication_contract(publication, artifact_cid, 'result_artifact_cid',
                                                        verify_digest=True)
            if (manifest['run_definition_cid'] != run or manifest['results'][result_name] != artifact):
                raise ValueError('Published manifest does not bind the selected named Result artifact')
            carrier, index_cid, request_cid, expected_binding = retained_paired_result(
                root, publication, publication_identity, ref, bindings[run][0], expected_rows, result_name,
                selected_result=(manifest, artifact))
            for _, _, raw in batch['client_local_read_evidence']:
                packet = json.loads(raw)
                egress = json.loads(packet['egress_admission'])
                if (packet['request'] != bindings[run][1] or egress['public_index_entry_cid'] != index_cid
                        or egress['material_generation_cid'] != carrier['materialCid']):
                    raise ValueError('Original egress admission binds a different request, public index or material')
            for attempt in attempts:
                for field, values in custody.items():
                    if attempt[field] in values:
                        raise ValueError('Paired cold operation reused original delivery custody')
                    values.add(attempt[field])
            delivered = b''.join(wire(row) + b'\n' for row in expected_rows)
            acknowledgements.append(dict(reference=ref, attempts=attempts, indexCid=index_cid, carrier=carrier,
                publicationRequestCid=request_cid, bindingSha256=digest(expected_binding.encode()),
                deliveredBytes=len(delivered), deliveredSha256=digest(delivered)))
    return dict(status='observed', store=journal_identity, publicationStore=publication_identity,
                journalAdoption=adoption, lineage=[lineage[ref['runDefinitionCid']] for ref in references],
                acknowledgements=acknowledgements)


def closed_warm_ack_inventory(state, operation, child):
    # This readback runs in the parent after the ordinary timed child exits.
    if child['cleanup']['closed'] is not True or child.get('failure'):
        raise ValueError('Warm durable readback requires the original first close')
    seed = child['originalRun']
    samples = child['samples']
    if not samples or not all(row['completed'] is True and row['verified'] is True for row in samples):
        raise ValueError('Warm durable readback requires the complete successful public population')
    retained = operation in ('warm-status','warm-result')
    references = [seed] if retained else [seed, *(row['originalRun'] for row in samples)]
    if retained and any(row['originalRun'] != seed for row in samples):
        raise ValueError('Warm durable readback selected a foreign retained Run')
    seed_deliveries = 1 + len(samples) if operation == 'warm-result' else 1
    populations = {seed['runDefinitionCid']: (seed_deliveries, EXPECTED)}
    if not retained:
        expected = SMALL_QUERIES.get(operation, {'expected':EXPECTED})['expected']
        populations.update((ref['runDefinitionCid'], (1, expected)) for ref in references[1:])
    return closed_paired_ack_populations(state, references, checked_run_references(references), populations)


def priority_durable_inventory(state, child, *, require_pair):
    """Observe retained originals after the unprofiled child has closed and exited."""
    try:
        public = priority_issued_runs(child)
        deliveries = sum(len(group['operations']) for group in public)
        run_roles = ('client_runs', 'client_run_reference_index', 'client_submitted_intents')
        delivery_roles = ('client_local_read_evidence', 'delivery_attempt', 'delivery_record_head')
        if require_pair:
            refs = [group['original']['runRef'] for group in public]
            references_by_run = checked_run_references(refs)
            populations = {ref['runDefinitionCid']: (len(group['operations']), group['original']['expected'])
                           for group, ref in zip(public, refs, strict=True)}
            inventory = closed_paired_ack_populations(state, refs, references_by_run, populations,
                result_name=SEEDED_COLD_RESULT_NAME)
            records = [dict(runRefSha256=group['runRefSha256'], resultRefSha256=group['resultRefSha256'],
                            expectedSha256=group['expectedSha256'], publicOperationIds=group['operations'],
                            lineage=lineage, attempts=ack['attempts'], carrier=ack['carrier'])
                       for group,lineage,ack in zip(public,inventory['lineage'],inventory['acknowledgements'],strict=True)]
            return dict(status='observed', store=inventory['store'], publicationStore=inventory['publicationStore'],
                        journalAdoption=inventory['journalAdoption'], originals=records)
        with closed_run_snapshot(state, require_current=False) as (store, connection):
            rows = selected_run_rows(connection, run_roles, len(public), total_byte_limit=16 * 1024 * 1024)
            retained = selected_run_rows(connection, delivery_roles, deliveries, total_byte_limit=16 * 1024 * 1024)
            if (any(len(items) != len(public) for items in rows.values()) or
                    any(len(items) != deliveries for items in retained.values())):
                raise ValueError('Closed priority state differs from the original Run or delivery count')
            runs = {json.loads(json.loads(row[2])['run_definition'])['run_definition_cid']: row for row in rows['client_runs']}
            locators = {row[0]: row for row in rows['client_run_reference_index']}
            submissions = {row[0]: row for row in rows['client_submitted_intents']}
            refs = [group['original']['runRef'] for group in public]
            buckets = priority_delivery_groups(retained, refs)
            if len(runs) != len(public) or len(buckets) != len(public):
                raise ValueError('Closed priority state contains duplicate Run definitions')
            records = []
            used = {role: set() for role in ('run', 'locator', 'submission')}
            for group, ref in zip(public, refs, strict=True):
                cid = ref['runDefinitionCid']
                identity = priority_lineage(ref, runs[cid], locators, submissions)
                for role, observation in identity.items():
                    if observation['key'] in used[role]:
                        raise ValueError('Priority Runs share a closed original locator or submission')
                    used[role].add(observation['key'])
                selected = buckets[cid]
                if any(len(items) != len(group['operations']) for items in selected.values()):
                    raise ValueError('Closed priority original has different delivery population')
                attempts, carrier = retained_delivery_attempts(state, connection, selected, ref,
                                                              expected_rows=group['original']['expected'], result_name=SEEDED_COLD_RESULT_NAME)
                # Repeated reads of the same Result share a carrier. Retain
                # the terminal population independently of caller order.
                records.append(dict(runRefSha256=group['runRefSha256'], resultRefSha256=group['resultRefSha256'],
                                    expectedSha256=group['expectedSha256'], publicOperationIds=group['operations'],
                                    lineage=identity, attempts=attempts, carrier=carrier))
        return dict(status='observed', store=store, originals=records)
    except FileNotFoundError:
        return dict(status='missing', reason='closed priority SQLite state or sealed carrier is unavailable')
    except (OSError, TypeError, AttributeError, KeyError, ValueError, sqlite3.Error) as error:
        return dict(status='invalid', reason=str(error)[:512])


def ordinary_process_environment():
    return dict(platform=sys.platform, architecture=platform.machine(), osRelease=platform.release(),
                python=platform.python_version(), pythonExecutableSha256=digest(Path(sys.executable).read_bytes()))


def original_diagnostic_venv(args, manifest, consumer):
    venv = Path(args.venv).resolve()
    assert manifest['package_version'] == '0.0.3' and Path(sys.prefix).resolve() == venv and (
        Path(sys.executable) == venv / 'bin/python' and Path(sysconfig.get_path('purelib')).resolve() == consumer
        and sys.flags.isolated and sys.dont_write_bytecode and sys.gettrace() is None and sys.getprofile() is None), (
        'Boundary diagnostics require the exact ordinary v0.0.3 installed interpreter')
    return venv


def verify_diagnostic_identity(args, manifest_path, consumer, original, runtime, receipt, observed):
    assert verify_packages('python', manifest_path, consumer, args.source) == original, (
        'Installed Python diagnostic payloads changed')
    assert (observed['pid'], observed['source'], observed['module'], observed['image']) == (
        receipt['pid'], args.source, runtime['moduleSha256'], runtime['imageSha256']), (
        'Foreign installed Python diagnostic observation')


def collect_python_boundary(args, manifest_path, consumer, output, original):
    assert args.adapter == 'python' and args.mode == 'diagnostic' and args.load == 'isolated', (
        'Boundary diagnostics require an isolated installed Python process')
    assert args.operation in BOUNDARY_DIAGNOSTICS and not args.release_preflight and args.after_sqlite_freeze_ns is None, (
        'Boundary diagnostics have their own operation and cannot be timing or short preflight')
    manifest, cohort, installed = original
    venv = original_diagnostic_venv(args, manifest, consumer)
    runtime = python_measurement_runtime(manifest, installed, consumer)
    name, fixture = BOUNDARY_DIAGNOSTICS[args.operation]
    assert output.name == 'diagnostic-' + name, 'Foreign release diagnostic directory'
    output.mkdir(mode=0o700)
    state = str(output / 'state')
    selected = ([args.source, state, 'installed-commit-unknown'] if args.operation == 'warm-select'
                else [state, '--installed-continuation', args.source])
    fixture_path = Path(__file__).resolve().parent / 'fixtures' / fixture
    receipt = command(venv / 'bin/python', ['-I', '-B', str(fixture_path), *selected], output, output, name)
    if receipt['code'] != 0:
        print(receipt['stderr'], file=sys.stderr, end='')
        return 1
    observed = json.loads(receipt['stdout'])
    verify_diagnostic_identity(args, manifest_path, consumer, original, runtime, receipt, observed)
    protocol = observed['boundary']['protocol']
    write(output / 'diagnostics.json', {'boundaries': dict(sourceSha=args.source, cohortSha256=cohort,
          environmentSha256=digest(wire(ordinary_process_environment())), historyProtocolSha256=digest(wire(protocol)),
          protocol=protocol, processPid=receipt['pid'], observed=observed)})
    return 0


def collect_python_transport(args, manifest_path, consumer, output, original):
    name = args.transport_diagnostic
    assert (args.adapter, args.operation, args.mode, args.load) == ('python','warm-result','diagnostic','isolated') and (
        output.name == 'diagnostic-' + name and not args.release_preflight and args.after_sqlite_freeze_ns is None), (
        'Transport diagnostics require an isolated installed Result operation outside timing')
    manifest, cohort, installed = original
    venv = original_diagnostic_venv(args, manifest, consumer)
    runtime = python_measurement_runtime(manifest, installed, consumer)
    output.mkdir(mode=0o700)
    source = Path(__file__).resolve().parents[1]
    executable = venv / 'bin/python'
    binding = dict(sourceSha=args.source, cohortSha256=cohort, environment=ordinary_process_environment())
    saved = name == 'public-saved-stream'
    if saved:
        attempt = dict(**binding, operation='warm-result', interpreter=str(executable))
        write(output / 'attempt.json', attempt)
        fixture = source / 'scripts/fixtures/python-local-saved-continuation.py'
        selected = [str(output / 'state'), '--observe-public-stream', args.source]
    else:
        fixture = source / 'packages/python-sdk/tests/test_local_journal_row_transport.py'
        selected = ['--installed-diagnostic', args.source]
    receipt = command(executable, ['-I','-B',str(fixture),*selected], output, output, name)
    if receipt['code'] != 0:
        print(receipt['stderr'], file=sys.stderr, end='')
        return 1
    assert receipt['stdout'].endswith('\n'), 'Missing complete original Python transport output'
    if saved:
        process, *events = [json.loads(line) for line in receipt['stdout'].splitlines()]
        verify_diagnostic_identity(args, manifest_path, consumer, original, runtime, receipt, process)
        assert (process['phase'],process['scope'],process['operation'],process['sizes'],len(events)) == (
            'installed','public-saved-jsonl-stream','warm-result',[1024,16384,262144],9), (
            'Incomplete original public Saved stream')
        write(output / 'observation.json',dict(**attempt, process=process))
    else:
        observed = json.loads(receipt['stdout'])
        verify_diagnostic_identity(args, manifest_path, consumer, original, runtime, receipt, observed)
        assert observed['scope'] == 'installed-journal-row-transport-component' and observed['sqliteClosed'] is True
        write(output / 'observation.json',dict(**binding, observed=observed))
    return 0


def collect_python_saved_run_history(args, manifest_path, consumer, output, original):
    assert (args.adapter, args.operation, args.mode, args.load) == ('python','warm-result','diagnostic','isolated') and (
        output.name == 'diagnostic-saved-run-history' and not args.release_preflight and args.after_sqlite_freeze_ns is None), (
        'Saved Run history requires its own isolated installed Result diagnostic outside timing')
    manifest, cohort, installed = original
    executable = original_diagnostic_venv(args, manifest, consumer) / 'bin/python'
    runtime = python_measurement_runtime(manifest, installed, consumer)
    source = Path(__file__).resolve().parent
    cases = json.loads((source / 'fixtures/python-ordinary-operation-cases.json').read_bytes())
    case = dict(operation='warm-result', text=cases['seed']['text'], resultName=cases['resultName'],
                options={}, expected=cases['seed']['expected'])
    levels = [depth for depth in PYTHON_HISTORY_SIZES if args.history_through is None or depth <= args.history_through]
    output.mkdir(mode=0o700)
    environment = ordinary_process_environment()
    binding = dict(sourceSha=args.source, cohortSha256=cohort, environment=environment,
                   environmentSha256=digest(wire(environment)), operation='warm-result', fixture=case)
    write(output / 'history-attempt.json', dict(**binding, kind='ordinary-python-saved-history-attempt',
          interpreter=str(executable), **runtime, levels=levels))
    fixture = source / 'fixtures/python-local-saved-run-history.py'
    receipt = command(executable, ['-I','-B',str(fixture),str(output / 'state'),args.source,*map(str,levels)],
                      output, output, 'saved-run-history')
    if receipt['code'] != 0:
        assert verify_packages('python', manifest_path, consumer, args.source) == original, (
            'Installed Python history payloads changed after failed observation')
        print(receipt['stderr'], file=sys.stderr, end='')
        return 1
    assert receipt['stdout'].endswith('\n'), 'Missing complete original Python Saved Run history output'
    process, *events, cleanup = [json.loads(line) for line in receipt['stdout'].splitlines()]
    verify_diagnostic_identity(args, manifest_path, consumer, original, runtime, receipt, process)
    assert (process['phase'], process['levels'], process['query'], process['resultName']) == (
        'installed', levels, case['text'], case['resultName'])
    assert cleanup == {'phase': 'closed', 'firstClose': True}, 'Missing original Python Saved Run history first close'
    rows = [event for event in events if event['phase'] == 'observed']
    assert [row['size'] for row in rows] == levels, 'Incomplete original Python Saved Run history'
    target = rows[0]
    assert all(row['targetRun'] == target['targetRun'] and row['targetRow'] == target['targetRow']
               and row['retainedRuns'] == row['size'] + 1 and wire(row['rows']) == wire(case['expected']) for row in rows), (
        'Original Saved Run history changed with unrelated Runs')
    write(output / 'history-observation.json', dict(**binding, process=process, measurements=rows, cleanup=cleanup))
    return 0


def collect(args):
    if args.selection == 'native-operations':
        return collect_native_operations(args)
    if args.selection == 'priority-transition':
        return collect_python_priority(args)
    output = Path(args.output).resolve()
    consumer = Path(args.consumer).absolute()
    manifest_path = Path(args.manifest).resolve()
    original_packages = verify_packages(args.adapter, manifest_path, consumer, args.source)
    if args.boundary_diagnostic:
        return collect_python_boundary(args, manifest_path, consumer, output, original_packages)
    if args.transport_diagnostic:
        return collect_python_transport(args, manifest_path, consumer, output, original_packages)
    if args.observe_saved_run_history:
        return collect_python_saved_run_history(args, manifest_path, consumer, output, original_packages)
    manifest, cohort, before = original_packages
    reopen = args.observe_reopen
    if reopen:
        assert (args.adapter, args.operation, args.mode, args.load) == ('python','cold-existing','diagnostic','isolated') and (
            output.name == 'diagnostic-reopen' and not args.release_preflight and args.after_sqlite_freeze_ns is None), (
            'Saved reopen requires its own isolated cold diagnostic')
        original_diagnostic_venv(args, manifest, consumer)
    release_python = args.adapter == 'python' and args.mode == 'final' and manifest.get('package_version') == '0.0.3'
    paired = release_python or reopen
    release_preflight = args.release_preflight
    release_warm = release_python and args.operation.startswith('warm-')
    if release_preflight:
        assert (args.adapter == 'python' and args.mode == 'diagnostic' and args.load == 'isolated'
                and manifest.get('package_version') == '0.0.3' and args.operation in RELEASE_PREFLIGHT_OPERATIONS), (
            'Release preflight requires the original 0.0.3 Python diagnostic operation')
    if args.after_sqlite_freeze_ns is not None:
        assert release_python and args.load == 'isolated' and 0 < args.after_sqlite_freeze_ns < time.perf_counter_ns(), (
            'Public timing did not follow the original SQLite profile freeze')
    new_cold_run = args.operation == 'cold-new-run'
    saved_cold_run = paired and args.operation == 'cold-existing'
    read_cold_custody = new_cold_run or saved_cold_run
    measure_process_wait = read_cold_custody or (release_python and args.operation == 'first-init') or (
        release_preflight and args.operation in ('cold-existing', 'first-init'))
    inventory_key = 'coldNewRunInventory' if new_cold_run else 'coldExistingInventory'
    seed_key = 'coldNewRunSeed' if new_cold_run else 'coldExistingSeed'
    custody_missing = 'Independent closed SQLite custody for the seed and each cold Result acknowledgement'
    assert not new_cold_run or args.adapter == 'python', 'Use the separate Native operations collector'
    assert not new_cold_run or args.mode == 'diagnostic' or release_python, (
        'Cold new Run final collection requires the v0.0.3 ordinary Python cohort'
    )
    runtime = python_measurement_runtime(manifest, before, consumer) if paired or release_preflight else None
    assert args.adapter != 'native' or not args.operation.startswith('warm-'), 'CLI process launches are not retained-Host warm samples'
    assert not output.exists(), 'Use distinct new benchmark state; no old Run replay'
    output.mkdir(mode=0o700, parents=True)
    fixture = SMALL_QUERIES.get(args.operation)
    protocol = dict(adapter=args.adapter, operation=args.operation, fixture=fixture['text'] if fixture else SQL,
                    cold='Each sample launches a new actual process; OS caches not evicted',
                    warm='Python only: same open public Host and actual SDK process',
                    close='Await synchronous public SDK close or actual CLI process exit',
                    earlyStop='One failed/Unknown sample stops; warm diagnostic over100ms stops without a p95 claim')
    if runtime is not None:
        protocol['runtime'] = runtime
    if release_preflight:
        protocol['releasePreflight'] = True
    if read_cold_custody:
        if paired:
            protocol['closedStoreFormat'] = 'actql-paired-closed-sqlite/0.1'
        protocol['seededProcess'] = ('One closed original seed, then independent new Runs in its existing state'
                                     if new_cold_run else 'One closed original seed, then Saved reads of that Run')
    if measure_process_wait:
        protocol['processClock'] = 'Immediately before process spawn through actual wait4 exit'
    if read_cold_custody or release_warm or release_preflight:
        protocol['resultName'] = SEEDED_COLD_RESULT_NAME
    environment = ordinary_process_environment()
    binding = dict(cohortSha256=cohort, fixtureSha256=digest(wire(fixture)) if fixture else digest(FIXTURE),
                   environmentSha256=digest(wire(environment)), historyProtocolSha256=digest(wire(protocol)))
    series = dict(operation=args.operation, mode=args.mode, **binding, profiled=False,
                  load=args.load, samples=[], stoppedEarly=False)
    report = dict(sourceSha=args.source, **{k: binding[k] for k in ('cohortSha256','environmentSha256','historyProtocolSha256')},
                  executionPath='native-cli' if args.adapter == 'native' else 'python-sdk',
                  protocol=protocol, environment=environment, latency=[series], functional={**binding, 'rows': []},
                  cleanup=dict(closed=False), fullAcceptance=False, packageFailure=None,
                  installedPayloadsUnchanged=False,
                  missing=['Matched per-route public comparison profile', 'Actual per-operation structural/history/chunk/boundary evidence'],
                  structuralCounters=None, allocationAndInitializedBytes=None, databaseReads=None,
                  qualification='Collector-only selected public operation. Counters unavailable here are missing, never zero. Separate required assessor must reject missing coverage.')
    if runtime is not None:
        report['runtime'] = runtime
    if read_cold_custody:
        report['missing'].append(custody_missing)
        report[inventory_key] = {'status':'awaiting-closed-store'}
    original = None
    state = output / 'existing-state'
    expected = fixture['expected'] if fixture else ({'status':'succeeded'} if args.operation == 'warm-status' else EXPECTED)
    count = (100 if args.operation.startswith('warm-') else 30) if args.mode == 'final' else 3
    pids = set()

    def sample(operation, sample_state, index, sample_count=1):
        start = time.perf_counter_ns()
        if args.adapter == 'native':
            try:
                value = native_sample(consumer, output, operation, sample_state, original, index)
            except BaseException as error:
                observed = getattr(error, 'observation', None)
                if observed is not None:
                    observed['wallNs'] = time.perf_counter_ns()-start
                raise
            end = time.perf_counter_ns()
            value.update(wallNs=end-start,
                         cpuUserUs=sum(r['cpuUserUs'] for r in value['commands']),
                         cpuSystemUs=sum(r['cpuSystemUs'] for r in value['commands']),
                         cpuScope='Selected CLI startup through verified output and exit, including waited descendants',
                         peakRssBytes=max(r['childReportedMaximumRssBytes'] for r in value['commands']),
                         rssScope='Maximum of actual waited command RSS reports; not sum or acquired allocation',
                         publicTiming=dict(kind='cli-result-exit', startNs=start,
                             exitNs=value['commands'][-1]['endedNs'], observedNs=end, endNs=end))
        else:
            venv = Path(args.venv).resolve()
            config = dict(operation=operation, mode=args.mode, consumer=str(consumer), venv=str(venv), stateId=str(sample_state),
                          count=sample_count, resultPath=str(output / f'{index}-child.json'), originalRun=original)
            if read_cold_custody:
                config.update(resultName=SEEDED_COLD_RESULT_NAME, seededCold=True)
            if release_preflight:
                config.update(releasePreflight=True, resultName=SEEDED_COLD_RESULT_NAME)
            if release_warm:
                config['resultName'] = SEEDED_COLD_RESULT_NAME
                config['warmStreamBinding'] = dict(**binding, operation=operation, mode=args.mode, sourceSha=args.source)
            config_path = output / f'{index}-config.json'
            write(config_path, config)
            record = command(venv/'bin/python', ['-I','-B',str(Path(__file__).resolve()), '--sample',str(config_path)],
                             output, output, str(index))
            value = json.loads(Path(config['resultPath']).read_text()) if Path(config['resultPath']).exists() else {}
            assert value.get('pid') == record['pid'], 'Actual child PID/receipt missing or different'
            process_span = record['processEndedNs'] - record['processStartedNs']
            assert process_span > 0, 'Invalid actual Python process lifetime'
            value.update(command=record,
                         wallNs=process_span if measure_process_wait else time.perf_counter_ns()-start,
                         cpuUserUs=record['cpuUserUs'], cpuSystemUs=record['cpuSystemUs'], cpuScope=record['cpuScope'],
                         peakRssBytes=record['childReportedMaximumRssBytes'], rssScope=record['memoryScope'])
            if record['code'] != 0 or value.get('failure') or not value.get('cleanup', {}).get('closed'):
                error = ValueError('Public operation or close failed')
                error.observation = value
                raise error
        return value

    report['observations'] = []
    seeded_cold = args.operation in SEEDED_COLD_OPERATIONS
    run_definitions = set()
    active = 'seed' if seeded_cold else 'sample'
    try:
        if seeded_cold:
            report['seed'] = sample('first-init', state, 'seed')
            original = report['seed']['originalRun']
            pids.add(report['seed']['pid'])
            if new_cold_run:
                run_definitions.add(original['runDefinitionCid'])
            if read_cold_custody:
                try:
                    report[seed_key] = (closed_paired_cold_ack_inventory(state, [original]) if paired
                                        else closed_cold_run_inventory(state, [original]))
                except (KeyError, OSError, TypeError, ValueError, sqlite3.Error) as error:
                    report[inventory_key] = {'status':'seed-store-refused','reason':str(error)[:512]}
                    if paired:
                        raise
        iterations = 1 if args.operation.startswith('warm-') or reopen else count
        active = 'sample'
        for iteration in range(iterations):
            selected = output / f'new-state-{iteration}' if args.operation == 'first-init' else state
            observation = sample(args.operation, selected, iteration, count if args.operation.startswith('warm-') else 1)
            report['observations'].append(observation)
            if args.operation.startswith('warm-'):
                samples = observation['samples']
                series['stoppedEarly'] = observation.get('stoppedEarly', False)
                for row in samples:
                    series['samples'].append({**binding, **row, 'stateId':str(selected), 'hostId':str(observation['pid'])})
            else:
                assert observation['pid'] not in pids, 'Process sample reused a seed/sample PID'
                pids.add(observation['pid'])
                row = {**binding, **{k:observation[k] for k in ('pid','wallNs','cpuUserUs','cpuSystemUs','cpuScope','peakRssBytes','rssScope')},
                       **({'publicTiming': observation['publicTiming']} if 'publicTiming' in observation else {}),
                       'iteration':iteration, 'stateId':str(selected), 'completed':True,'verified':True,
                       'actualSha256':digest(wire(expected))}
                if new_cold_run:
                    ref = observation['originalRun']
                    definition = ref['runDefinitionCid']
                    if (observation['seedRun'] != original or definition in run_definitions
                            or observation['actualSha256'] != row['actualSha256']):
                        failure = ValueError('Cold new Run receipt differs from the original seed, result or population')
                        failure.observation = observation
                        raise failure
                    run_definitions.add(definition)
                    row['originalRun'] = ref
                elif saved_cold_run:
                    child_row, = observation['samples']
                    if observation['originalRun'] != original or child_row['actualSha256'] != row['actualSha256']:
                        failure = ValueError('Cold Saved Result differs from the original seed Run or its rows')
                        failure.observation = observation
                        raise failure
                    row['originalRun'] = original
                series['samples'].append(row)
            write(output/'measurements.json', report)
            cold_diagnostic_limit = 50_000_000_000 if args.operation == 'first-init' else 20_000_000_000
            if (args.mode == 'diagnostic' and not reopen and not args.operation.startswith('warm-')
                    and observation['wallNs'] > cold_diagnostic_limit):
                series['stoppedEarly'] = True
                break
        report['cleanup']['closed'] = True
        if release_warm:
            active = 'closed-population'
            try:
                report['warmPairInventory'] = closed_warm_ack_inventory(state,args.operation,report['observations'][0])
            except (KeyError, OSError, TypeError, ValueError, sqlite3.Error) as error:
                report['warmPairInventory'] = {'status':'invalid','reason':str(error)[:512]}
                raise
        if read_cold_custody and seed_key in report:
            active = 'closed-population'
            try:
                references = [original, *(row['originalRun'] for row in series['samples'])] if new_cold_run else [original]
                expected_deliveries = 1 if new_cold_run else len(series['samples']) + 1
                seed = report[seed_key]
                if paired:
                    inventory = closed_paired_cold_ack_inventory(state, references,
                        expected_journal=seed['store'], expected_publication=seed['publicationStore'],
                        deliveries_per_run=expected_deliveries)
                    if inventory['journalAdoption'] != seed['journalAdoption']:
                        raise ValueError('Seeded cold operation changed its original Journal adoption')
                else:
                    inventory = closed_cold_run_inventory(state, references, deliveries_per_run=expected_deliveries)
                before, after = seed['acknowledgements'][0], inventory['acknowledgements'][0]
                initial_attempt, = before['attempts']
                if (inventory['store'] != seed['store'] or inventory['lineage'][0] != seed['lineage'][0]
                        or before['carrier'] != after['carrier'] or initial_attempt not in after['attempts']):
                    raise ValueError('Seeded cold operation changed the original Store, Run or terminal custody')
                report[inventory_key] = inventory
                report['missing'].remove(custody_missing)
            except (KeyError, OSError, TypeError, ValueError, sqlite3.Error) as error:
                report[inventory_key] = {'status':'population-store-refused','reason':str(error)[:512]}
                if paired:
                    raise
        if reopen:
            seed = report['seed']
            child, = report['observations']
            report['reopen'] = {**runtime, 'boundary':dict(
                case='reopen-cache-miss', sameRun=True, newRuns=0, seedPid=seed['pid'], reopenedPid=child['pid'],
                seedClosed=seed['cleanup']['closed'], reopenedClosed=child['cleanup']['closed'],
                originalRun=seed['originalRun'], reopenedRun=child['originalRun'])}
    except BaseException as error:
        report['firstFailure'] = dict(name=type(error).__name__, message=str(error))
        observation = getattr(error, 'observation', None)
        if observation is not None:
            report['failedObservation'] = observation
            report['cleanup']['closed'] = observation.get('cleanup', {}).get('closed', False)
            if active == 'seed':
                report['seedFailed'] = True
            elif args.operation.startswith('warm-'):
                for row in observation.get('samples', []):
                    series['samples'].append({**binding, **row, 'stateId':str(state), 'hostId':str(observation['pid'])})
            elif observation.get('pid'):
                records = observation.get('commands', [observation['command']] if 'command' in observation else [])
                series['samples'].append({**binding, 'iteration':len(series['samples']), 'pid':observation['pid'],
                    'stateId':str(selected if 'selected' in locals() else state),
                    'wallNs':observation.get('wallNs', sum(r['wallNs'] for r in records)),
                    'cpuUserUs':sum(r['cpuUserUs'] for r in records),
                    'cpuSystemUs':sum(r['cpuSystemUs'] for r in records),
                    'cpuScope':'Actual failed command records; not hidden from raw samples', 'completed':False, 'verified':False})
        series['stoppedEarly'] = True
    finally:
        try:
            after_manifest, after_cohort, after = verify_packages(args.adapter, manifest_path, consumer, args.source)
            assert after == before, 'Original installed product bytes changed'
            if paired or release_preflight:
                assert after_cohort == cohort, 'Original Python wheel cohort changed'
                assert python_measurement_runtime(after_manifest, after, consumer) == runtime
            report['installedPayloadsUnchanged'] = True
        except BaseException as error:
            report['packageFailure'] = str(error)
        actual = series['samples']
        complete = (bool(actual) and (args.mode != 'final' or len(actual) == count)
                    and all(r['verified'] for r in actual)
                    and report['cleanup']['closed'] and report['installedPayloadsUnchanged']
                    and not report.get('firstFailure'))
        report['functional']['rows'].append(dict(operation=args.operation,completed=complete,
             expectedSha256=digest(wire(expected)), **({'actualSha256':digest(wire(expected))} if complete else {})))
        write(output/'measurements.json', report)
    if reopen and complete:
        write(output/'diagnostics.json', {'boundaries':dict(sourceSha=args.source,
            **{key:binding[key] for key in ('cohortSha256','environmentSha256','historyProtocolSha256')},
            rows=[report['reopen']['boundary']])})
    return 0 if complete and not report.get('firstFailure') and report['packageFailure'] is None else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sample', help=argparse.SUPPRESS)
    parser.add_argument('--adapter', choices=('native','python'))
    parser.add_argument('--manifest')
    parser.add_argument('--consumer', help='Installed actql Native package root or Python site-packages')
    parser.add_argument('--venv', help='Python adapter only: existing normal consumer venv')
    parser.add_argument('--source')
    parser.add_argument('--output')
    parser.add_argument('--operation', choices=OPERATIONS)
    parser.add_argument('--mode', choices=('diagnostic','final'), default='diagnostic')
    parser.add_argument('--selection', choices=('ordinary','priority-transition','native-operations'), default='ordinary')
    parser.add_argument('--load', choices=('isolated','concurrent'), default='concurrent')
    parser.add_argument('--release-preflight', action='store_true')
    parser.add_argument('--boundary-diagnostic', action='store_true')
    parser.add_argument('--observe-reopen', action='store_true')
    parser.add_argument('--transport-diagnostic', choices=TRANSPORT_DIAGNOSTICS)
    parser.add_argument('--observe-saved-run-history', action='store_true')
    parser.add_argument('--history-through', type=int, choices=PYTHON_HISTORY_SIZES)
    parser.add_argument('--after-sqlite-freeze-ns', type=int, help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.sample:
        config = json.loads(Path(args.sample).read_text())
        return python_priority_sample(config) if config.get('selection') == 'priority-transition' else python_sample(config)
    assert all(getattr(args,k) for k in ('adapter','manifest','consumer','source','output'))
    assert args.selection in ('priority-transition','native-operations') or args.operation
    assert len(args.source)==40 and all(c in '0123456789abcdef' for c in args.source)
    assert args.adapter != 'python' or args.venv
    assert args.after_sqlite_freeze_ns is None or args.selection == 'ordinary'
    assert not args.release_preflight or args.selection == 'ordinary', 'Release preflight requires ordinary collection'
    assert not args.boundary_diagnostic or args.selection == 'ordinary', 'Boundary diagnostics require ordinary collection'
    assert not args.observe_reopen or args.selection == 'ordinary' and not args.boundary_diagnostic, (
        'Saved reopen requires ordinary collection outside other diagnostics')
    assert not args.transport_diagnostic or args.selection == 'ordinary' and not args.boundary_diagnostic and not args.observe_reopen, (
        'Transport diagnostics require ordinary collection outside other diagnostics')
    assert args.history_through is None or args.observe_saved_run_history, 'History depth requires Saved Run history collection'
    assert not args.observe_saved_run_history or args.selection == 'ordinary' and not (
        args.boundary_diagnostic or args.observe_reopen or args.transport_diagnostic), (
        'Saved Run history requires ordinary collection outside other diagnostics')
    return collect(args)


if __name__ == '__main__':
    sys.exit(main())
