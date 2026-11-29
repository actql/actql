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


PYTHON_CASES = json.loads(Path(__file__).with_name('fixtures').joinpath('python-ordinary-operation-cases.json')
                          .read_text(encoding='utf-8'))
EXPECTED = PYTHON_CASES['seed']['expected']
SQL = PYTHON_CASES['seed']['text']
PYTHON_RESULT_NAME = PYTHON_CASES['resultName']
FIXTURE = (SQL + '\n' + json.dumps(EXPECTED, separators=(',', ':'), ensure_ascii=False) + '\n').encode()
OPERATIONS = ('first-init', 'cold-existing', 'cold-new-run', 'warm-select', 'warm-result', 'warm-status',
              *PYTHON_CASES['queries'])
SEEDED_COLD_OPERATIONS = ('cold-existing', 'cold-new-run')
PYTHON_HISTORY_SIZES = (1, 10, 100, 1000)


def python_operation_case(operation):
    query = PYTHON_CASES['queries'].get(operation, PYTHON_CASES['seed'])
    expected = PYTHON_CASES['statusExpected'] if operation == 'warm-status' else query['expected']
    return dict(operation=operation, text=query['text'], resultName=PYTHON_RESULT_NAME,
                options=query.get('options', {}), expected=expected)


def wire(value):
    return json.dumps(value, separators=(',', ':'), ensure_ascii=False).encode()


def digest(value):
    return hashlib.sha256(value).hexdigest()


def write(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def platform_key():
    return {('Darwin', 'arm64'): 'darwin-arm64',
            ('Linux', 'x86_64'): 'linux-x64-gnu'}.get((platform.system(), platform.machine()))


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
        native_platform = platform_key()
        wheel_platform = 'linux-x64' if native_platform == 'linux-x64-gnu' else native_platform
        assert wheel_platform is not None and manifest['source_sha'] == source
        assert manifest['platform'] == wheel_platform, 'Wrong ordinary Python wheel platform'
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


def command(executable, args, cwd, output, name, *, process_interval=False):
    """The existing outer guard owns deadlines/process-tree cancellation."""
    if not process_interval:
        started = time.perf_counter_ns()
    with (output / (name + '.stdout')).open('xb') as stdout, (output / (name + '.stderr')).open('xb') as stderr:
        env = {k: v for k, v in os.environ.items() if k not in
               ('NODE_OPTIONS', 'NODE_PATH', 'NODE_V8_COVERAGE', 'PYTHONPATH', 'PYTHONHOME',
                'ACTQL_NATIVE_TIMINGS', 'ACTQL_NATIVE_TIMINGS_RAW')}
        env['PYTHONDONTWRITEBYTECODE'] = '1'
        if process_interval:
            started = time.perf_counter_ns()
        process = subprocess.Popen([str(executable), *args], cwd=cwd, env=env, stdout=stdout, stderr=stderr)
        _, status, usage = os.wait4(process.pid, 0)
        if process_interval:
            ended = time.perf_counter_ns()
        code = os.waitstatus_to_exitcode(status)
        process.returncode = code
    if not process_interval:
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
                executable=str(executable), cwd=str(cwd), args=args, stdout=stdout.decode(), stderr=stderr.decode())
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
    operation = config['operation']
    case = python_operation_case(operation)
    diagnostic = config['mode'] == 'diagnostic'
    phases = []

    def phase(name, event, *, when=None, **detail):
        # The caller's owned stdout file exists before this process starts.
        # A killed diagnostic leaves the last entered phase in that file.
        if not diagnostic and name == 'sample':
            return
        instant = time.perf_counter_ns() if when is None else when
        if name != 'sample':
            phases.append(dict(phase=name, event=event, monotonicNs=instant))
        if diagnostic:
            print(wire(dict(operation=operation, phase=name, event=event,
                            monotonicNs=instant, pid=os.getpid(), **detail)).decode(),
                  flush=True)

    public_start = time.perf_counter_ns()
    phase('import', 'entered', when=public_start)
    client = None
    rows = []
    original = config.get('originalRun')
    cold_new_run = operation == 'cold-new-run'
    result = dict(pid=os.getpid(), cleanup=dict(closed=False), samples=rows, phases=phases,
                  publicTiming=dict(kind='process-result-close', startNs=public_start))
    def assert_unprofiled():
        assert sys.getprofile() is None and sys.gettrace() is None, 'Ordinary Python latency must be unprofiled'

    try:
        assert_unprofiled()
        assert not cold_new_run or original is not None, 'Cold new Run requires the completed original seed'
        import actql
        assert Path(actql.__file__).resolve().is_relative_to(Path(config['consumer']).resolve())
        assert_unprofiled()
        phase('import', 'returned')
        phase('open', 'entered')
        client = actql.open(state_dir=Path(config['stateId']))
        phase('open', 'returned')
        if original is None or cold_new_run:
            query_phase = 'new-result' if cold_new_run else 'seed-result'
            phase(query_phase, 'entered')
            query = client.sql(SQL, result=PYTHON_RESULT_NAME)
            actual_wire = wire(query.all())
            assert actual_wire == wire(EXPECTED), 'Independent materialized-row oracle differs'
            assert_unprofiled()
            result['publicTiming']['observedNs'] = time.perf_counter_ns()
            execution = query.execution
            selected = dict(execution.ref)
            if cold_new_run:
                assert (selected['runDefinitionCid'] != original['runDefinitionCid'] and all(
                    selected[key] == original[key] for key in ('namespaceId', 'authorityScopeCid'))), (
                    'Cold query did not issue a distinct Run in the original seed authority'
                )
            original = selected
            phase(query_phase, 'returned')
        else:
            phase('attach-original', 'entered')
            execution = client.attach(original)
            assert dict(execution.ref) == original
            phase('attach-original', 'returned')
        result['originalRun'] = original
        if operation in ('first-init', 'cold-new-run'):
            # Query.all already verified these rows. Initialization must not
            # manufacture an additional Result operation after that completion.
            result['actualSha256'] = digest(actual_wire)
            return 0
        if operation == 'warm-status':
            phase('seed-status', 'entered')
            seed_status = execution.status()
            assert seed_status.status == 'succeeded'
            phase('seed-status', 'returned')
            result['seedStatusRevision'] = seed_status.revision
        for iteration in range(config['count']):
            phase('sample', 'entered', iteration=iteration)
            status_revision = None
            before = resource.getrusage(resource.RUSAGE_SELF)
            start = time.perf_counter_ns()
            failure = None
            actual_wire = None
            public_return = None
            sample_run = None
            fresh_query = None
            try:
                assert_unprofiled()
                if operation == 'warm-select' or operation in PYTHON_CASES['queries']:
                    options = dict(case['options'])
                    if 'parameterDeclarations' in options:
                        options['parameter_declarations'] = options.pop('parameterDeclarations')
                    fresh_query = client.sql(case['text'], result=case['resultName'], **options)
                    value = fresh_query.all()
                elif operation == 'warm-status':
                    status = execution.status()
                    value = {'status': status.status}
                else:
                    value = execution.result(PYTHON_RESULT_NAME).all()
                public_return = time.perf_counter_ns()
                actual_wire = wire(value)
                assert actual_wire == wire(case['expected']), 'Independent materialized-row oracle differs'
                assert_unprofiled()
            except BaseException as error:
                failure = python_failure(error)
            end = time.perf_counter_ns()
            after = resource.getrusage(resource.RUSAGE_SELF)
            if failure is None:
                try:
                    # Record the handle selected by the operation. This does
                    # not perform another wait, status read or Result delivery.
                    selected_run = execution if fresh_query is None else fresh_query.execution
                    sample_run = dict(selected_run.ref)
                    if operation == 'warm-status':
                        status_revision = status.revision
                except BaseException as error:
                    failure = python_failure(error)
            if failure is None and 'observedNs' not in result['publicTiming']:
                result['publicTiming']['observedNs'] = end
            row = dict(iteration=iteration, pid=os.getpid(), wallNs=end-start,
                       cpuUserUs=round((after.ru_utime-before.ru_utime)*1e6),
                       cpuSystemUs=round((after.ru_stime-before.ru_stime)*1e6),
                       cpuScope='actual Python SDK process including native threads; other processes excluded',
                       peakRssBytes=after.ru_maxrss * (1024 if sys.platform == 'linux' else 1),
                       rssScope='actual Python process high-water RSS; not per-operation allocation',
                       completed=failure is None, verified=failure is None,
                       publicTiming=dict(kind='public-status' if operation == 'warm-status' else 'public-result',
                                         startNs=start, observedNs=end, endNs=end))
            if public_return is not None:
                row['publicTiming']['publicReturnNs'] = public_return
            if failure:
                row['error'] = failure
            if actual_wire is not None:
                row['actualSha256'] = digest(actual_wire)
            if sample_run is not None:
                row['originalRun'] = sample_run
            if status_revision is not None:
                row['statusRevision'] = status_revision
            rows.append(row)
            if operation.startswith('warm-') and 'rawSamplePath' in config:
                # Persist only after the public timing and resource observation.
                # A stopped child can leave verified rows without a close receipt.
                sample_path = Path(config['rawSamplePath'])
                with sample_path.open('xb' if iteration == 0 else 'ab') as raw:
                    raw.write(wire({**config['rawSampleBinding'], **row}) + b'\n')
            phase('sample', 'failed' if failure else 'returned', iteration=iteration)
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
            phase('close', 'entered', when=result['publicTiming']['closeStartNs'])
            try:
                client.close()
                result['cleanup']['closed'] = True
            except BaseException as error:
                result['cleanup']['failure'] = python_failure(error)
            if result['cleanup']['closed']:
                try:
                    assert_unprofiled()
                except AssertionError as error:
                    result.setdefault('failure', python_failure(error))
            result['publicTiming']['closeEndNs'] = time.perf_counter_ns()
            phase('close', 'returned' if result['cleanup']['closed'] else 'failed',
                  when=result['publicTiming']['closeEndNs'])
        result['publicTiming']['endNs'] = time.perf_counter_ns()
        result['route'] = dict(operation=operation, stateId=config['stateId'],
                               fixture=case['text'], resultName=case['resultName'],
                               fixtureSha256=digest(wire(case)))
        write(Path(config['resultPath']), result)
    return 0 if not result.get('failure') and result['cleanup']['closed'] and all(r['verified'] for r in rows) else 1


def python_priority_protocol(mode):
    count = 100 if mode == 'final' else 3
    return dict(selection='priority-transition', mode=mode,
                entry='ordinary actql.open(state_dir)', firstQuery={'text':'SELECT 0 AS id', 'expected':[{'id':0}]},
                queries=[{'text':f'SELECT {n} AS id', 'expected':[{'id':n}]} for n in range(1, count+1)],
                samplesPerOperation=count,
                savedResultName=PYTHON_RESULT_NAME,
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
        pending = client.sql(fixture['text'], result=PYTHON_RESULT_NAME)
        value = pending.all()
        row['actualSha256'] = digest(wire(value))
        assert value == fixture['expected'], 'Independent materialized-row oracle differs'
        execution = pending.execution
        assert execution is not None
        reference = dict(execution.ref)
        # Python has no public Result.ref getter. This is the exact public Run
        # reference plus the documented named-Result request, not a physical CID.
        selected = dict(run=reference, resultName=PYTHON_RESULT_NAME)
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
    _, cohort, before = verify_packages('python', manifest_path, consumer, args.source)
    assert not output.exists(), 'Use distinct new benchmark state; no old Run replay'
    output.mkdir(mode=0o700, parents=True)
    protocol = python_priority_protocol(args.mode)
    report = dict(sourceSha=args.source, cohortSha256=cohort, executionPath='python-sdk',
                  selection='priority-transition', mode=args.mode, historyProtocol=protocol,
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
            custody = priority_durable_inventory(Path(config['stateId']), observed)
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


@contextmanager
def closed_run_snapshot(state):
    """Read only the closed original and keep all lookups in the same snapshot."""
    database = state / 'state' / 'client.sqlite3'
    metadata = database.lstat()
    if (not stat.S_ISREG(metadata.st_mode)
            or any(database.with_name(database.name + suffix).exists() for suffix in ('-wal', '-shm', '-journal'))):
        raise ValueError('Expected closed original SQLite state')
    connection = sqlite3.connect(database.as_uri() + '?mode=ro', uri=True, isolation_level=None)
    try:
        connection.execute('BEGIN')
        yield dict(device=str(metadata.st_dev), inode=str(metadata.st_ino)), connection
        connection.execute('ROLLBACK')
    finally:
        connection.close()
    selected = database.lstat()
    if (metadata.st_dev, metadata.st_ino, metadata.st_size, metadata.st_mtime_ns) != (
            selected.st_dev, selected.st_ino, selected.st_size, selected.st_mtime_ns):
        raise ValueError('Closed SQLite state changed during observation')


def selected_run_rows(connection, namespaces, limit, *, total_byte_limit=None):
    groups = {}
    bytes_read = 0
    for namespace in namespaces:
        prefix = f'namespace:{len(namespace)}:{namespace}:'
        selected = connection.execute('SELECT key,generation,CASE WHEN length(payload) <= 1048576 THEN payload END '
                                      'FROM core_bytes WHERE key >= ? AND key < ? ORDER BY key LIMIT ?',
                                      (prefix, prefix[:-1] + ';', limit + 1))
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


def closed_run_rows(state, namespaces, limit):
    with closed_run_snapshot(state) as (store, connection):
        return store, selected_run_rows(connection, namespaces, limit)


def closed_reopen_snapshot(state, original, expected_deliveries):
    with closed_run_snapshot(state) as (store, connection):
        rows = selected_run_rows(connection, ('client_runs', 'client_submitted_intents', 'client_run_reference_index'), 2)
        delivery = retained_delivery_snapshot(state, connection, original, expected_deliveries)
    return store, rows, delivery


def warm_run_inventory(state, *, new_cold_runs=None):
    try:
        roles = ('client_runs', 'client_run_reference_index', 'client_submitted_intents')
        with closed_run_snapshot(state) as (store, connection):
            rows = selected_run_rows(connection, roles, 101, total_byte_limit=16 * 1024 * 1024)
            runs, locator_rows, submission_rows = (rows[role] for role in roles)
            if len(runs) != len(locator_rows) or len(runs) != len(submission_rows):
                raise ValueError('Closed SQLite Run inventory has unmatched locators or submitted intents')
            locators = {row[0]: row for row in locator_rows}
            submissions = {row[0]: row for row in submission_rows}
            lineage = []
            for run_row in runs:
                run = json.loads(run_row[2])
                reference = {
                    'namespaceId': 'local',
                    'authorityScopeCid': json.loads(run['request'])['authority_scope_cid'],
                    'runDefinitionCid': json.loads(run['run_definition'])['run_definition_cid'],
                }
                selected = priority_lineage(reference, run_row, locators, submissions)
                del locators[selected['locator']['key']]
                del submissions[selected['submission']['key']]
                lineage.append(dict(reference=reference, **selected))
            inventory = dict(status='observed', store=store, lineage=lineage)
            if new_cold_runs is not None:
                assert len(new_cold_runs) == len(lineage) and {row['reference']['runDefinitionCid'] for row in lineage} == {
                    ref['runDefinitionCid'] for ref in new_cold_runs}, 'Cold query retained a foreign or incomplete Run population'
                roles = ('client_local_read_evidence', 'delivery_attempt', 'delivery_record_head')
                delivery = selected_run_rows(connection, roles, len(new_cold_runs), total_byte_limit=16 * 1024 * 1024)
                buckets = priority_delivery_groups(delivery, new_cold_runs)
                acknowledgements = []
                for ref in new_cold_runs:
                    retained = buckets[ref['runDefinitionCid']]
                    assert all(len(rows) == 1 for rows in retained.values()), 'Cold query requires one durable acknowledgement per Run'
                    attempts, carrier = retained_delivery_attempts(state, connection, retained, ref, expected_rows=EXPECTED)
                    acknowledgements.append(dict(reference=ref, attempts=attempts, carrier=carrier))
                inventory['acknowledgements'] = acknowledgements
        return inventory
    except FileNotFoundError:
        return dict(status='missing', reason='closed original SQLite state is unavailable')
    except (KeyError, OSError, TypeError, ValueError, sqlite3.Error) as error:
        return dict(status='invalid', reason=str(error)[:512])


def retained_delivery_key(namespace, identity):
    if not isinstance(identity, str) or not re.fullmatch(r'(?:sha256:)?[a-f0-9]{64}', identity):
        raise ValueError('Invalid original delivery identity')
    return f'namespace:{len(namespace)}:{namespace}:{identity}'


def retained_delivery_row(connection, namespace, identity, expected_generation=0, *, selected_rows=None):
    key = retained_delivery_key(namespace, identity)
    row = (connection.execute('SELECT generation,CASE WHEN length(payload) <= 1048576 THEN payload END '
                              'FROM core_bytes WHERE key = ?', (key,)).fetchone()
           if selected_rows is None else selected_rows.get(key))
    if (row is None or type(row[0]) is not int or row[0] < 0 or type(row[1]) is not bytes
            or expected_generation is not None and row[0] != expected_generation):
        raise ValueError(f'Missing original delivery row: {namespace}')
    return row


def retained_publication_contract(connection, identity, identity_field, *, selected_rows=None):
    if not isinstance(identity, str) or not re.fullmatch(r'sha256:[a-f0-9]{64}', identity):
        raise ValueError('Invalid original publication contract identity')
    _, body = retained_delivery_row(connection, 'publication_contract', identity, selected_rows=selected_rows)
    value = json.loads(body)
    if value[identity_field] != identity:
        raise ValueError('Original delivery contract differs from its locator')
    return body, value


def retained_result_carrier(state, connection, reference, manifest, artifact, *, expected_rows=EXPECTED):
    scope = dict(authority_scope_cid=reference['authorityScopeCid'], namespace_id=reference['namespaceId'],
                 run_definition_cid=reference['runDefinitionCid'])
    # Common publication_index_scope_storage_key hashes these ordered fields.
    key = digest(wire(dict(scope, version='actql-public-index-key/0.1')))
    _, index_pointer = retained_delivery_row(connection, 'public_index', key)
    index_cid = index_pointer.decode('ascii')
    _, index = retained_publication_contract(connection, index_cid, 'public_index_entry_cid')
    receipt_cid = index['run_receipt_cid']
    _, receipt = retained_publication_contract(connection, receipt_cid, 'receipt_identity_cid')
    if (any(index[field] != value for field, value in scope.items())
            or index['result_manifest_cid'] != manifest['result_manifest_cid']
            or receipt['result_manifest_cid'] != manifest['result_manifest_cid']
            or receipt['result_manifest'] != manifest
            or any(value['invocation_cid'] != index['invocation_cid'] for value in (receipt, manifest, artifact))
            or set(manifest['results']) != {PYTHON_RESULT_NAME}
            or len(index['durable_result_binding_cids']) != 1):
        raise ValueError('Committed publication differs from the delivered original named Result')
    binding_cid, = index['durable_result_binding_cids']
    _, binding = retained_publication_contract(connection, binding_cid, 'durable_result_binding_cid')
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
    generation, body = retained_delivery_row(connection, 'payload_record', material_cid, expected_generation=None)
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

    path = state / 'source' / 'results' / ('payload-' + material_cid[7:])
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
    return dict(indexCid=index_cid, runReceiptCid=receipt_cid, bindingCid=binding_cid, materialCid=material_cid,
                manifestCid=manifest['result_manifest_cid'], artifactCid=artifact['result_artifact_cid'],
                physicalBytes=extent, physicalSha256=physical_sha, sealedRecordSha256=digest(body),
                device=str(physical.st_dev), inode=str(physical.st_ino))


def retained_result_authority(run_body, reference, current):
    run = json.loads(run_body)
    request = json.loads(run['request'])
    original = json.loads(run['local_run_policy_originals'])
    retention = json.loads(original['retention_policy_wire'])
    if (original['request_wire'] != run['request'] or original['run_definition_cid'] != reference['runDefinitionCid']
            or request['authority_scope_cid'] != current['authorityScopeCid']
            or original['host_adoption_cid'] != current['adoptionCid']
            or original['read_selection_cid'] != current['readOriginalCid']
            or retention['effective_data_policy_cid'] != current['policyCid']):
        raise ValueError('Original Result authority differs from the stored Run and finite selection')
    return dict(**current, requestScopeCid=request['logical_request_scope_cid'],
                requestSha256=digest(run['request'].encode('utf-8')), expiresAt=retention['available_until'])


def canonical_read_evidence(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'), sort_keys=True).encode('utf-8')


def verify_retained_result_authorization(packet, admission, grant, attempt, authority):
    """Authenticate the three retained read preimages against independently observed originals."""
    scope, selection, policy = (authority[name] for name in ('authorityScopeCid', 'readOriginalCid', 'policyCid'))
    if (set(packet) != {'authorization_context', 'data_ceiling', 'egress_admission', 'request'}
            or not isinstance(packet['request'], str)
            or digest(packet['request'].encode('utf-8')) != authority['requestSha256']):
        raise ValueError('Retained Result authority lacks the exact original request')
    common = dict(attempt_id=attempt['attempt_id'], authority_scope_cid=scope, format=authority['format'],
                  principal_id=authority['principalId'], purpose=authority['purpose'], read_original_cid=selection,
                  result_name=PYTHON_RESULT_NAME, run_definition_cid=attempt['run_definition_cid'])
    permissions = [dict(operation='read', outcome='allow', resource=resource) for resource in ('run', 'result')]
    authorization = dict(**common, domain='python_local_read.authorization_context', decisions=permissions,
                         account_configuration_cid=authority['accountConfigurationCid'], adoption_cid=authority['adoptionCid'],
                         connection=authority['connection'], original_request_scope_cid=authority['requestScopeCid'])
    limits = dict(expires_at=authority['expiresAt'], max_bytes=authority['maxBytes'], max_uses=authority['maxUses'])
    ceiling = dict(**limits, domain='python_local_read.data_ceiling', data_policy_cids=[policy], read_original_cid=selection)
    expected_bodies = {'authorization_context': authorization, 'data_ceiling': ceiling}
    identities = {}
    for name, body in expected_bodies.items():
        canonical = canonical_read_evidence(body)
        if len(canonical) > 16384 or packet[name] != canonical.decode('utf-8'):
            raise ValueError('Retained Result ' + name + ' differs from the current authority or finite policy')
        identities[name + '_cid'] = 'sha256:' + digest(canonical)
    expected_admission = dict(**common, **limits, **identities, domain='python_local_read.egress_admission',
                              effective_data_policy_cid=policy, sink=authority['sink'])
    if (any(admission.get(field) != value for field, value in expected_admission.items())
            or canonical_read_evidence(admission).decode('utf-8') != packet['egress_admission']
            or any(type(owner[field]) is not int for owner in (admission, grant) for field in ('max_bytes', 'max_uses'))
            or any(grant.get(field) != value for field, value in dict(**limits, **identities,
                principal_id=authority['principalId'], purpose=authority['purpose'], formats=[authority['format']]).items())
            or attempt['requested_at'] >= authority['expiresAt']):
        raise ValueError('Retained Result egress, bounded grant or exclusive endpoint differs from original authority')
    return dict(authorizationContextCid=identities['authorization_context_cid'], dataCeilingCid=identities['data_ceiling_cid'],
                publicIndexEntryCid=admission['public_index_entry_cid'])


def retained_delivery_records(connection, groups, reference, *, expected_rows=EXPECTED, authority=None, selected_rows=None):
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
                or admission['result_name'] != PYTHON_RESULT_NAME):
            raise ValueError('Different original warm Result clock')
        clocks[attempt_id] = (packet, admission, 'sha256:' + digest(raw.encode('utf-8')), digest(body))

    attempts = []
    locators = {(key, generation, body) for key, generation, body in groups['delivery_attempt']}
    for key, generation, body in groups['delivery_record_head']:
        head = json.loads(body)
        attempt_cid = head['delivery_attempt_cid']
        record_cid = head['delivery_record_cid']
        receipt_cid = head['result_delivery_receipt_cid']
        retained_head, _ = retained_publication_contract(connection, record_cid, 'delivery_record_cid', selected_rows=selected_rows)
        attempt_body, attempt = retained_publication_contract(connection, attempt_cid, 'delivery_attempt_cid', selected_rows=selected_rows)
        grant_cid = attempt['result_read_grant_cid']
        grant_body, grant = retained_publication_contract(connection, grant_cid, 'result_read_grant_cid', selected_rows=selected_rows)
        receipt_body, receipt = retained_publication_contract(connection, receipt_cid, 'result_delivery_receipt_cid', selected_rows=selected_rows)
        attempt_key = 'namespace:16:delivery_attempt:' + digest(attempt['attempt_id'].encode('utf-8'))
        locator = (attempt_key, 0, attempt_cid.encode('ascii'))
        if locator not in locators:
            raise ValueError('Original delivery attempt locator differs from the selected attempt')
        locators.remove(locator)
        _, usage_body = retained_delivery_row(connection, 'result_read_grant_usage', grant_cid, selected_rows=selected_rows)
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
        if (generation != 1 or head['state'] != 'succeeded' or head['sequence'] != 1
                or not key.endswith(':' + attempt_cid) or body != retained_head
                or head['confirmed_byte_count'] != len(delivered) or head['delivered_sha256'] != delivered_digest
                or receipt['delivered_byte_count'] != len(delivered) or receipt['delivered_sha256'] != delivered_digest
                or any(attempt[field] != admission[field] or receipt[field] != admission[field] for field in common)
                or grant['run_definition_cid'] != run or grant['authority_scope_cid'] != reference['authorityScopeCid']
                or grant['namespace_id'] != reference['namespaceId'] or grant['result_manifest_cid'] != admission['result_manifest_cid']
                or grant['results'] != [{'result_name': PYTHON_RESULT_NAME, 'result_artifact_cid': admission['result_artifact_cid']}]
                or grant['authorization_context_cid'] != context or receipt['authorization_context_cid'] != context
                or grant['egress_admission_cid'] != egress_cid or receipt['egress_admission_cid'] != egress_cid):
            raise ValueError('Settled delivery differs from its original clock, grant, receipt or bytes')
        custody = [clock_sha, *(digest(value) for value in (attempt_body, body, receipt_body, grant_body, usage_body))]
        result = dict(attemptCid=attempt_cid, recordCid=record_cid, receiptCid=receipt_cid,
                      grantCid=grant_cid, egressAdmissionCid=egress_cid, custodySha256=digest(wire(custody)),
                      artifactCid=admission['result_artifact_cid'], manifestCid=admission['result_manifest_cid'])
        if authority is not None:
            if len(delivered) > authority['maxBytes']:
                raise ValueError('Retained Result bytes exceed its original data ceiling')
            result['authority'] = verify_retained_result_authorization(packet, admission, grant, attempt, authority)
            result['attemptIdSha256'] = digest(attempt['attempt_id'].encode('ascii'))
        attempts.append(result)
    if clocks or locators:
        raise ValueError('Warm Result did not retain a bijection between clocks, locators and terminal attempts')
    return attempts


def retained_delivery_attempts(state, connection, groups, reference, *, expected_rows=EXPECTED, authority=None):
    attempts = retained_delivery_records(connection, groups, reference, expected_rows=expected_rows, authority=authority)
    published = {(attempt['manifestCid'], attempt['artifactCid']) for attempt in attempts}
    if len(published) != 1:
        raise ValueError('Warm deliveries selected different published Results')
    (manifest_cid, artifact_cid), = published
    _, manifest = retained_publication_contract(connection, manifest_cid, 'result_manifest_cid')
    _, artifact = retained_publication_contract(connection, artifact_cid, 'result_artifact_cid')
    if (manifest['run_definition_cid'] != reference['runDefinitionCid'] or manifest['results'][PYTHON_RESULT_NAME] != artifact):
        raise ValueError('Published manifest does not bind the selected named Result artifact')
    carrier = retained_result_carrier(state, connection, reference, manifest, artifact, expected_rows=expected_rows)
    if authority is not None and any(attempt['authority']['publicIndexEntryCid'] != carrier['indexCid'] for attempt in attempts):
        raise ValueError('Original Result authority refers to a different public index')
    return attempts, carrier


def retained_delivery_position(connection, reference, clock_key, attempt_key, original, *,
                               expected_rows=EXPECTED, authority=None, batch_rows=False):
    """Read only the indexed evidence for this delivery, inside its caller's snapshot."""
    if not connection.in_transaction:
        raise ValueError('Original delivery readback requires one SQLite snapshot')
    attempt_cid = original['attemptCid']
    selection = (
        ('client_local_read_evidence', clock_key, 0),
        ('delivery_attempt', attempt_key, 0),
        ('delivery_record_head', 'namespace:20:delivery_record_head:' + attempt_cid, 1),
    )
    identities = []
    for namespace, key, generation in selection:
        prefix = f'namespace:{len(namespace)}:{namespace}:'
        if not key.startswith(prefix):
            raise ValueError('Foreign locator for original delivery readback')
        identity = key[len(prefix):]
        identities.append((namespace, retained_delivery_key(namespace, identity), generation, identity))
    selected_rows = None
    if batch_rows:
        # The independently retained ACK names the exact eight keys. The
        # existing verifier still follows and checks the current rows' CIDs.
        keys = [key for _, key, _, _ in identities]
        keys.extend(retained_delivery_key('publication_contract', original[name])
                    for name in ('recordCid', 'attemptCid', 'grantCid', 'receiptCid'))
        keys.append(retained_delivery_key('result_read_grant_usage', original['grantCid']))
        if len(set(keys)) != 8:
            raise ValueError('Original delivery readback requires eight distinct SQLite rows')
        selected_rows = {key: (generation, body) for key, generation, body in connection.execute(
            'SELECT key,generation,CASE WHEN length(payload) <= 1048576 THEN payload END '
            'FROM core_bytes WHERE key IN (?,?,?,?,?,?,?,?)', keys)}
    groups = {}
    for namespace, key, generation, identity in identities:
        row = retained_delivery_row(connection, namespace, identity, expected_generation=generation,
                                    selected_rows=selected_rows)
        groups[namespace] = [(key, *row)]
    selected, = retained_delivery_records(connection, groups, reference, expected_rows=expected_rows,
                                          authority=authority, selected_rows=selected_rows)
    if selected != original:
        raise ValueError('Replayed terminal delivery differs from its closed original acknowledgement')
    return selected


def retained_delivery_snapshot(state, connection, reference, expected):
    roles = {'clockRecords': 'client_local_read_evidence', 'attemptLocators': 'delivery_attempt',
             'terminalHeads': 'delivery_record_head'}
    groups = selected_run_rows(connection, roles.values(), expected)
    counts = {role: len(groups[namespace]) for role, namespace in roles.items()}
    if set(counts.values()) != {expected}:
        raise ValueError('Closed Result retained a different delivery population')
    attempts, carrier = retained_delivery_attempts(state, connection, groups, reference)
    return dict(counts=counts, attempts=attempts, carrier=carrier)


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
                or selected != dict(run=reference, resultName=PYTHON_RESULT_NAME) or result in by_result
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


def priority_delivery_groups(groups, references):
    clock_role, attempt_role, head_role = 'client_local_read_evidence', 'delivery_attempt', 'delivery_record_head'
    by_run = {reference['runDefinitionCid']: {role: [] for role in (clock_role, attempt_role, head_role)}
              for reference in references}
    by_locator, by_attempt = {}, {}
    for row in groups[clock_role]:
        clock = json.loads(json.loads(row[2])['egress_admission'])
        run = clock['run_definition_cid']
        locator = 'namespace:16:delivery_attempt:' + digest(clock['attempt_id'].encode())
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


def priority_durable_inventory(state, child):
    """Observe retained originals after the unprofiled child has closed and exited."""
    try:
        public = priority_issued_runs(child)
        deliveries = sum(len(group['operations']) for group in public)
        run_roles = ('client_runs', 'client_run_reference_index', 'client_submitted_intents')
        delivery_roles = ('client_local_read_evidence', 'delivery_attempt', 'delivery_record_head')
        with closed_run_snapshot(state) as (store, connection):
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
                                                              expected_rows=group['original']['expected'])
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


def warm_delivery_inventory(state, child, sample_count):
    reference = child['originalRun']
    # Query.all materializes the seed Result before the warm series.
    try:
        with closed_run_snapshot(state) as (store, connection):
            delivery = retained_delivery_snapshot(state, connection, reference, sample_count + 1)
        return dict(status='observed', store=store, original=reference, **delivery)
    except FileNotFoundError:
        return dict(status='missing', reason='closed original SQLite state or sealed carrier is unavailable')
    except (OSError, TypeError, KeyError, ValueError, sqlite3.Error) as error:
        return dict(status='invalid', reason=str(error)[:512])


def reopen_boundary(before, after, seed, consumer):
    before_store, before, before_delivery = before
    after_store, after, after_delivery = after
    if (before_delivery['carrier'] != after_delivery['carrier']
            or before_delivery['attempts'][0] not in after_delivery['attempts']):
        raise ValueError('Cold Saved did not preserve the seed carrier and original delivery')
    original = seed['originalRun']
    reference = '\0'.join(original[field] for field in ('namespaceId', 'authorityScopeCid', 'runDefinitionCid'))
    locator = before['client_run_reference_index'][0][0]
    run = json.loads(before['client_runs'][0][2])
    if (not locator.endswith(':' + digest(reference.encode('utf-8')))
            or json.loads(run['run_definition'])['run_definition_cid'] != original['runDefinitionCid']):
        raise ValueError('Saved diagnostic state belongs to a different original Run')

    def summary(groups):
        return {name: [dict(key=key, generation=str(revision), sha256=digest(body)) for key, revision, body in rows]
                for name, rows in groups.items()}

    return dict(case='reopen-cache-miss', sameRun=consumer['originalRun'] == original and before == after and before_store == after_store,
                newRuns=len({key for key, _, _ in after['client_runs']} - {key for key, _, _ in before['client_runs']}),
                seedPid=seed['pid'], reopenedPid=consumer['pid'],
                seedClosed=seed['cleanup']['closed'], reopenedClosed=consumer['cleanup']['closed'],
                originalRun=original, reopenedRun=consumer['originalRun'], before=summary(before), after=summary(after),
                beforeStore=before_store, afterStore=after_store,
                deliveries=dict(before=before_delivery, after=after_delivery))


def benchmark_environment():
    return dict(platform=sys.platform, architecture=platform.machine(), osRelease=platform.release(),
                python=platform.python_version(), pythonExecutableSha256=digest(Path(sys.executable).read_bytes()))


def run_python_diagnostic(args, consumer, output, name, fixture, selected):
    venv = Path(args.venv).resolve()
    assert Path(sys.prefix).resolve() == venv and Path(sysconfig.get_path('purelib')).resolve() == consumer.resolve()
    root = Path(__file__).resolve().parents[1]
    return command(venv / 'bin/python', ['-I', '-B', str(root / fixture), *selected], output, output, name)


def verify_python_diagnostic_process(args, receipt, observed, manifest, cohort, installed, manifest_path, consumer):
    assert observed['pid'] == receipt['pid'] and observed['source'] == args.source
    assert observed['module'] == manifest['module_sha256'] and observed['image'] == manifest['image_sha256']
    assert verify_packages('python', manifest_path, consumer, args.source)[1:] == (cohort, installed)


def collect_python_boundary(args, manifest, cohort, installed, manifest_path, consumer, output):
    if args.observe_saved_continuation:
        name = 'saved-continuation'
        fixture = 'scripts/fixtures/python-local-saved-continuation.py'
        selected = [str(output / 'state'), '--installed-continuation', args.source]
    else:
        name = 'publication-reply-loss'
        fixture = 'scripts/fixtures/python-local-public-success-abi.py'
        selected = [args.source, str(output / 'state'), 'installed-commit-unknown']
    receipt = run_python_diagnostic(args, consumer, output, name, fixture, selected)
    if receipt['code'] != 0:
        print(receipt['stderr'], file=sys.stderr)
        return 1
    observed = json.loads(receipt['stdout'])
    verify_python_diagnostic_process(args, receipt, observed, manifest, cohort, installed, manifest_path, consumer)
    protocol = observed['boundary']['protocol']
    write(output / 'diagnostics.json', {'boundaries': dict(sourceSha=args.source, cohortSha256=cohort,
          environmentSha256=digest(wire(benchmark_environment())), historyProtocolSha256=digest(wire(protocol)),
          protocol=protocol, processPid=receipt['pid'], observed=observed)})
    return 0


def collect_python_saved_run_history(args, manifest, cohort, installed, manifest_path, consumer, output):
    levels = [size for size in PYTHON_HISTORY_SIZES if args.history_through is None or size <= args.history_through]
    case = python_operation_case('warm-result')
    environment = benchmark_environment()
    binding = dict(sourceSha=args.source, cohortSha256=cohort, environmentSha256=digest(wire(environment)),
                   environment=environment, operation='warm-result', fixture=case)
    # This record precedes the child. An interruption can leave the attempt
    # and flushed stdout without a successful wait or original close receipt.
    write(output / 'history-attempt.json', dict(**binding, kind='ordinary-python-saved-history-attempt',
          interpreter=str(Path(sys.prefix).resolve() / 'bin/python'), levels=levels,
          moduleSha256=manifest['module_sha256'], imageSha256=manifest['image_sha256']))
    receipt = run_python_diagnostic(args, consumer, output, 'saved-run-history', 'scripts/fixtures/python-local-saved-run-history.py',
        [str(output / 'state'), args.source, *map(str, levels)])
    if receipt['code'] != 0:
        print(receipt['stderr'], file=sys.stderr)
        return 1
    events = [json.loads(line) for line in receipt['stdout'].splitlines()]
    identity, *_, cleanup = events
    assert identity['phase'] == 'installed' and identity['levels'] == levels
    assert cleanup == {'phase': 'closed', 'firstClose': True}
    assert (identity['query'], identity['resultName']) == (case['text'], case['resultName'])
    verify_python_diagnostic_process(args, receipt, identity, manifest, cohort, installed, manifest_path, consumer)
    rows = [event for event in events if event['phase'] == 'observed']
    assert [row['size'] for row in rows] == levels
    target = rows[0]
    assert all(row['targetRun'] == target['targetRun'] and row['targetRow'] == target['targetRow']
               and row['retainedRuns'] == row['size'] + 1 and wire(row['rows']) == wire(case['expected']) for row in rows)
    write(output / 'history-observation.json', dict(**binding, process=identity, measurements=rows, cleanup=cleanup,
          qualification='Profiled physical SQLite diagnostic. Closed reconciliation is ineligible; full-work and SQL prepare counts are unavailable.'))
    return 0


def collect_python_journal_row_transport(args, manifest, cohort, installed, manifest_path, consumer, output):
    name = 'journal-row-transport'
    fixture = 'packages/python-sdk/tests/test_local_journal_row_transport.py'
    receipt = run_python_diagnostic(args, consumer, output, name, fixture, ['--installed-diagnostic', args.source])
    if receipt['code'] != 0:
        print(receipt['stderr'], file=sys.stderr)
        return 1
    observed = json.loads(receipt['stdout'])
    verify_python_diagnostic_process(args, receipt, observed, manifest, cohort, installed, manifest_path, consumer)
    assert observed['scope'] == 'installed-journal-row-transport-component' and observed['sqliteClosed'] is True
    write(output / 'observation.json', dict(sourceSha=args.source, cohortSha256=cohort,
          environment=benchmark_environment(), observed=observed))
    return 0


def collect_python_saved_stream(args, manifest, cohort, installed, manifest_path, consumer, output):
    name = 'public-saved-stream'
    attempt = dict(sourceSha=args.source, cohortSha256=cohort, environment=benchmark_environment(),
                   operation='warm-result', interpreter=str(Path(sys.prefix).resolve() / 'bin/python'))
    write(output / 'attempt.json', attempt)
    receipt = run_python_diagnostic(args, consumer, output, name, 'scripts/fixtures/python-local-saved-continuation.py',
        [str(output / 'state'), '--observe-public-stream', args.source])
    if receipt['code'] != 0:
        print(receipt['stderr'], file=sys.stderr)
        return 1
    installed_process, *events = [json.loads(line) for line in receipt['stdout'].splitlines()]
    verify_python_diagnostic_process(args, receipt, installed_process, manifest, cohort, installed, manifest_path, consumer)
    assert installed_process['scope'] == 'public-saved-jsonl-stream' and installed_process['operation'] == 'warm-result'
    assert len(events) == 3 * len(installed_process['sizes'])
    write(output / 'observation.json', dict(**attempt, process=installed_process))
    return 0


def collect(args):
    if args.selection == 'native-operations':
        return collect_native_operations(args)
    if args.selection == 'priority-transition':
        return collect_python_priority(args)
    output = Path(args.output).resolve()
    consumer = Path(args.consumer).absolute()
    manifest_path = Path(args.manifest).resolve()
    manifest, cohort, before = verify_packages(args.adapter, manifest_path, consumer, args.source)
    assert args.adapter != 'native' or not args.operation.startswith('warm-'), 'CLI process launches are not retained-Host warm samples'
    assert args.adapter == 'python' or args.operation != 'cold-new-run', 'Use the separate Native operations collector'
    formal_python = args.adapter == 'python' and args.mode == 'final' and manifest['package_version'] == '0.0.3'
    assert args.operation != 'cold-new-run' or args.mode == 'diagnostic' or formal_python, (
        'Formal cold new Run requires the selected v0.0.3 wheel')
    assert not output.exists(), 'Use distinct new benchmark state; no old Run replay'
    output.mkdir(mode=0o700, parents=True)
    if args.observe_saved_run_history:
        return collect_python_saved_run_history(args, manifest, cohort, before, manifest_path, consumer, output)
    if args.observe_public_saved_stream:
        return collect_python_saved_stream(args, manifest, cohort, before, manifest_path, consumer, output)
    if args.observe_journal_row_transport:
        return collect_python_journal_row_transport(args, manifest, cohort, before, manifest_path, consumer, output)
    if args.observe_saved_continuation or args.observe_publication_reply_loss:
        return collect_python_boundary(args, manifest, cohort, before, manifest_path, consumer, output)
    release_preflight = args.release_preflight
    case = python_operation_case(args.operation)
    protocol = dict(adapter=args.adapter, operation=args.operation, fixture=case['text'],
                    cold='Each sample launches a new actual process; OS caches not evicted',
                    warm='Python only: same open public Host and actual SDK process',
                    close='Await synchronous public SDK close or actual CLI process exit',
                    earlyStop='A failure or Unknown stops any run; only diagnostics stop on slow successful samples')
    if release_preflight:
        protocol.update(releasePreflight=True,
                        earlyStop='A failure or Unknown stops; retain three successful public preflight samples')
    if args.adapter == 'python':
        protocol['resultName'] = case['resultName']
    environment = benchmark_environment()
    binding = dict(cohortSha256=cohort, fixtureSha256=digest(wire(case)) if args.adapter == 'python' else digest(FIXTURE),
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
    original = None
    state = output / 'existing-state'
    expected = case['expected']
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
            config = dict(operation=operation, mode=args.mode, consumer=str(consumer), venv=str(venv),
                          stateId=str(sample_state),
                          count=sample_count, resultPath=str(output / f'{index}-child.json'), originalRun=original)
            if release_preflight:
                config['releasePreflight'] = True
            if operation.startswith('warm-'):
                raw_samples = output / f'{index}-samples.jsonl'
                raw_binding = {**binding, 'operation': operation, 'mode': args.mode, 'sourceSha': args.source}
                config.update(rawSamplePath=str(raw_samples), rawSampleBinding=raw_binding)
            config_path = output / f'{index}-config.json'
            write(config_path, config)
            # Release cold latency starts at the child's launch, after parent preparation.
            process_interval = formal_python and not operation.startswith('warm-')
            record = command(venv/'bin/python', ['-I','-B',str(Path(__file__).resolve()), '--sample',str(config_path)],
                             output, output, str(index), process_interval=process_interval)
            result_path = Path(config['resultPath'])
            value = json.loads(result_path.read_text()) if result_path.exists() else {}
            if operation.startswith('warm-') and raw_samples.exists():
                partial = []
                # Only complete lines are evidence if the child was terminated
                # during append. A normal close requires the full matching stream.
                limit = 4 * 1024 * 1024
                with raw_samples.open('rb') as raw:
                    retained = raw.read(limit + 1)
                assert len(retained) <= limit, 'Bounded warm sample stream exceeded'
                chunks = retained.split(b'\n')
                for position, line in enumerate(chunks[:-1]):
                    raw = json.loads(line)
                    assert all(raw.pop(key) == expected for key, expected in raw_binding.items()), 'Foreign raw sample'
                    assert raw['pid'] == record['pid'] and raw['iteration'] == position, 'Invalid raw sample sequence'
                    partial.append(raw)
                if result_path.exists():
                    assert not chunks[-1] and value.get('samples') == partial, 'Raw sample stream differs from completed child'
                else:
                    value = dict(pid=record['pid'], samples=partial, cleanup=dict(closed=False))
            elif operation.startswith('warm-'):
                assert not value.get('samples'), 'Missing warm sample stream'
            assert value.get('pid') == record['pid'], 'Actual child PID/receipt missing or different'
            value.update(command=record, wallNs=record['wallNs'] if process_interval else time.perf_counter_ns()-start,
                         cpuUserUs=record['cpuUserUs'], cpuSystemUs=record['cpuSystemUs'], cpuScope=record['cpuScope'],
                         peakRssBytes=record['childReportedMaximumRssBytes'], rssScope=record['memoryScope'])
            if record['code'] != 0 or value.get('failure') or not value.get('cleanup', {}).get('closed'):
                error = ValueError('Public operation or close failed')
                error.observation = value
                raise error
        return value

    def save_progress():
        # A process-group stop can interrupt the next sample or report write.
        # Keep the last complete report that binds the original raw stream.
        pending = output / '.measurements.json.tmp'
        write(pending, report)
        pending.replace(output / 'measurements.json')

    report['observations'] = []
    if args.adapter == 'python':
        save_progress()
    reopen = None
    seeded_cold = args.operation in SEEDED_COLD_OPERATIONS
    active = 'seed' if seeded_cold else 'sample'
    try:
        if seeded_cold:
            report['seed'] = sample('first-init', state, 'seed')
            original = report['seed']['originalRun']
            pids.add(report['seed']['pid'])
            if args.operation == 'cold-new-run':
                seed_inventory = warm_run_inventory(state)
                assert seed_inventory['status'] == 'observed' and len(seed_inventory['lineage']) == 1 and (
                    seed_inventory['lineage'][0]['reference'] == original), 'Cold query expected one closed seed Run'
                report['coldNewRunSeedStore'] = seed_inventory['store']
            if args.observe_reopen or formal_python and args.operation == 'cold-existing':
                before_reopen = closed_reopen_snapshot(state, original, 1)
                if any(len(rows) != 1 for rows in before_reopen[1].values()):
                    raise ValueError('Saved diagnostic requires exactly one original Run, Submission and locator')
        iterations = 1 if args.operation.startswith('warm-') or args.observe_reopen else count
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
                       **({'originalRun': observation['originalRun']} if args.adapter == 'python' else {}),
                       'iteration':iteration, 'stateId':str(selected), 'completed':True,'verified':True,
                       'actualSha256': observation['samples'][0]['actualSha256']
                       if args.adapter == 'python' and args.operation == 'cold-existing'
                       else observation['actualSha256']}
                series['samples'].append(row)
            save_progress()
            cold_diagnostic_limit = 50_000_000_000 if args.operation == 'first-init' else 20_000_000_000
            if (args.mode == 'diagnostic' and not args.operation.startswith('warm-')
                    and observation['wallNs'] > cold_diagnostic_limit):
                series['stoppedEarly'] = True
                break
        report['cleanup']['closed'] = True
        if args.operation == 'cold-new-run':
            active = 'closed-population'
            refs = [original, *(row['originalRun'] for row in series['samples'])]
            inventory = warm_run_inventory(state, new_cold_runs=refs)
            assert inventory['status'] == 'observed' and inventory['store'] == report['coldNewRunSeedStore'], (
                'Cold query changed or lost its existing SQLite Store')
            report['coldNewRunInventory'] = inventory
        if formal_python and args.operation == 'cold-existing':
            active = 'closed-population'
            after_reopen = closed_reopen_snapshot(state, original, len(series['samples']) + 1)
            retained = reopen_boundary(before_reopen, after_reopen, report['seed'], report['observations'][-1])
            assert retained['sameRun'] and retained['newRuns'] == 0, 'Cold Saved issued another Run or changed the seed'
            report['coldSavedPopulation'] = retained
        if args.adapter == 'python' and (args.operation == 'warm-select' or args.operation in PYTHON_CASES['queries']):
            report['warmRunInventory'] = warm_run_inventory(state)
        if args.adapter == 'python' and args.operation == 'warm-result' and series['samples']:
            report['warmDeliveryInventory'] = warm_delivery_inventory(state, report['observations'][0], len(series['samples']))
        if args.observe_reopen:
            after_reopen = closed_reopen_snapshot(state, original, 2)
            reopen = reopen_boundary(before_reopen, after_reopen, report['seed'], report['observations'][0])
            report['reopen'] = dict(boundary=reopen, moduleSha256=manifest['module_sha256'], imageSha256=manifest['image_sha256'])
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
            assert verify_packages(args.adapter, manifest_path, consumer, args.source)[2] == before
            report['installedPayloadsUnchanged'] = True
        except BaseException as error:
            report['packageFailure'] = str(error)
        expected_digest = digest(wire(expected))
        actual = series['samples']
        complete = (bool(actual) and (not (args.mode == 'final' or release_preflight) or len(actual) == count)
                    and all(r['verified'] and r.get('actualSha256') == expected_digest for r in actual)
                    and report['cleanup']['closed'] and report['installedPayloadsUnchanged']
                    and not report.get('firstFailure'))
        report['functional']['rows'].append(dict(operation=args.operation, completed=complete,
             expectedSha256=expected_digest, **({'actualSha256':actual[0]['actualSha256']} if complete else {})))
        save_progress()
    if args.observe_reopen and reopen is not None and complete:
        write(output / 'diagnostics.json', {'boundaries': dict(sourceSha=args.source,
              **{key: binding[key] for key in ('cohortSha256', 'environmentSha256', 'historyProtocolSha256')}, rows=[reopen])})
    return 0 if complete and (not args.observe_reopen or reopen is not None and reopen['sameRun'] and reopen['newRuns'] == 0) else 1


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
    boundary = parser.add_mutually_exclusive_group()
    boundary.add_argument('--release-preflight', action='store_true',
                          help='Collect the three uninstrumented ordinary Python release preflight samples')
    boundary.add_argument('--observe-reopen', action='store_true',
                          help='Collect separate closed-state SQLite evidence for the original Saved Run')
    boundary.add_argument('--observe-saved-continuation', action='store_true',
                          help='Collect separate public Saved reader cancellation and truncation evidence')
    boundary.add_argument('--observe-publication-reply-loss', action='store_true',
                          help='Collect separate original SQLite publication reply-loss evidence')
    boundary.add_argument('--observe-saved-run-history', action='store_true',
                          help='Measure one original Saved Result against real unrelated Run history')
    boundary.add_argument('--observe-journal-row-transport', action='store_true',
                          help='Observe installed SQLite and Wasmtime row transport outside the public workload')
    boundary.add_argument('--observe-public-saved-stream', action='store_true',
                          help='Observe original public Saved JSONL delivery independently of timing')
    parser.add_argument('--history-through', type=int, choices=PYTHON_HISTORY_SIZES,
                        help='Stop a local history diagnostic at this level')
    args = parser.parse_args()
    if args.sample:
        config = json.loads(Path(args.sample).read_text())
        return python_priority_sample(config) if config.get('selection') == 'priority-transition' else python_sample(config)
    assert all(getattr(args,k) for k in ('adapter','manifest','consumer','source','output'))
    assert args.selection in ('priority-transition','native-operations') or args.operation
    assert len(args.source)==40 and all(c in '0123456789abcdef' for c in args.source)
    assert args.adapter != 'python' or args.venv
    assert not args.release_preflight or ((args.adapter, args.selection, args.mode, args.load) ==
        ('python', 'ordinary', 'diagnostic', 'isolated') and
        args.operation in ('warm-select', 'warm-result', 'cold-existing', 'first-init')), (
            'Release preflight requires an isolated diagnostic on a selected ordinary Python operation')
    assert not args.observe_reopen or (args.adapter, args.selection, args.operation, args.mode, args.load) == (
        'python', 'ordinary', 'cold-existing', 'diagnostic', 'isolated'), 'Saved boundary evidence requires its own diagnostic run'
    assert not args.observe_saved_continuation or (args.adapter, args.selection, args.operation, args.mode, args.load) == (
        'python', 'ordinary', 'warm-result', 'diagnostic', 'isolated'), 'Saved continuation requires its own diagnostic run'
    assert not args.observe_publication_reply_loss or (args.adapter, args.selection, args.operation, args.mode, args.load) == (
        'python', 'ordinary', 'warm-select', 'diagnostic', 'isolated'), 'Publication reply loss requires its own diagnostic run'
    assert not args.observe_saved_run_history or (args.adapter, args.selection, args.operation, args.mode, args.load) == (
        'python', 'ordinary', 'warm-result', 'diagnostic', 'isolated'), 'Saved Run history requires its own diagnostic run'
    assert not args.observe_journal_row_transport or (args.adapter, args.selection, args.operation, args.mode, args.load) == (
        'python', 'ordinary', 'warm-result', 'diagnostic', 'isolated'), 'Journal row transport requires its own diagnostic run'
    assert not args.observe_public_saved_stream or (args.adapter, args.selection, args.operation, args.mode, args.load) == (
        'python', 'ordinary', 'warm-result', 'diagnostic', 'isolated'), 'Public Saved streaming requires its own diagnostic run'
    assert args.history_through is None or args.observe_saved_run_history, 'History levels require the history diagnostic'
    return collect(args)


if __name__ == '__main__':
    sys.exit(main())
