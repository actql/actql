"""Verify saved Status originals under the closed or held canonical Journal."""

import argparse
import json
import os
from pathlib import Path
import platform
import re
import runpy
import sqlite3
import stat
import sys
import time

_storage = runpy.run_path(str(Path(__file__).with_name('benchmark-ordinary-processes.py')))
closed_run_snapshot = _storage['closed_run_snapshot']
closed_file_identity = _storage['closed_file_identity']
current_sqlite_format = _storage['current_sqlite_format']
digest = _storage['digest']

INSTALLATION_SQL = (
    "SELECT namespace,record_key,revision,CASE WHEN length(body) <= 131072 THEN body END "
    "FROM main.actql_records WHERE namespace IN ('client_local_adoption',"
    "'client_local_settings','client_submission_epoch') ORDER BY namespace,record_key LIMIT 12"
)
RUN_SQL = (
    'SELECT record_key,revision,CASE WHEN length(body) <= 262144 THEN body END '
    'FROM main.actql_records INDEXED BY actql_client_run_definition_unique '
    "WHERE namespace='client_runs' AND {expression} = ?"
)
POINT_SQL = ('SELECT revision,CASE WHEN length(body) <= 262144 THEN body END '
             'FROM main.actql_records WHERE namespace = ? AND record_key = ?')
TASK_SQL = (
    'SELECT record_key,revision,CASE WHEN length(body) <= 131072 THEN body END '
    "FROM main.actql_records WHERE namespace='client_task_run_materials' AND record_key >= ? AND record_key < ? "
    'ORDER BY record_key LIMIT 4'
)
CANCELLATION_SQL = (
    'SELECT namespace,record_key,revision,CASE WHEN length(body) <= 64 THEN body END '
    "FROM main.actql_records WHERE namespace IN ('client_cancel_custody','client_cancellations','client_cancel_originals') "
    'ORDER BY namespace,record_key LIMIT 2'
)


def cid(body):
    return 'sha256:' + digest(body)


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def bounded_file(path, maximum):
    def open_original(name, flags):
        return os.open(name, flags | os.O_NOFOLLOW | os.O_NONBLOCK)

    with open(path, 'rb', opener=open_original) as original:
        info = os.fstat(original.fileno())
        require(stat.S_ISREG(info.st_mode) and 0 <= info.st_size <= maximum,
                'Original Status file exceeds its bound')
        raw = original.read(maximum + 1)
        require(len(raw) == info.st_size and closed_file_identity(info) ==
                closed_file_identity(os.fstat(original.fileno())) == closed_file_identity(path.lstat()),
                'Original Status file changed while being read')
        return raw, info


def checked_installation(reader, journal_identity, root, *, historical_layout=False, require_run_read=False):
    """Read the current installation originals from the caller's original snapshot."""
    connection = reader.connection
    expected = {'client_local_adoption': 1, 'client_local_settings': 9, 'client_submission_epoch': 1}
    metadata = connection.execute(INSTALLATION_SQL).fetchall()
    grouped = {role: {key: (revision, body) for actual, key, revision, body in metadata if actual == role}
               for role in expected}
    require({role: len(items) for role, items in grouped.items()} == expected and
            all(type(body) is bytes for _, _, _, body in metadata), 'Incomplete original Status metadata')
    revision, adoption_body = grouped['client_local_adoption']['adoption']
    adoption = json.loads(adoption_body)
    require(revision == 0 and adoption['version'] == 'actql-native-local-journal-custody/0.1'
            and {key: adoption[key] for key in ('device', 'inode')} == journal_identity,
            'Original Status adoption does not bind its Journal')
    epoch, epoch_body = grouped['client_submission_epoch']['authority']
    require(type(epoch) is int and epoch >= 0
            and json.loads(epoch_body)['version'] == 'actql-native-submission-epoch-custody/0.1',
            'Original Status epoch custody differs')

    physical = current_sqlite_format()
    source = root / 'source'
    state = root / physical['STATE_DIRECTORY']
    results = (source if historical_layout else root) / physical['PUBLICATION_RESULTS_DIRECTORY']
    paths = (root, state, source, results)
    directories = [directory.lstat() for directory in paths]
    require(all(stat.S_ISDIR(info.st_mode) for info in directories), 'Foreign Status installation directory')
    settings = grouped['client_local_settings']
    manifest_revision, manifest_body = settings['manifest']
    manifest = json.loads(manifest_body)
    managed = manifest['managed_root']
    require(manifest_revision == 0 and manifest['version'] == 'actql-native-local-configuration-selection/0.1'
            and (str(results), str(directories[3].st_dev), str(directories[3].st_ino))
            == tuple(managed[field] for field in ('path','device','inode')),
            'Original Status settings select a different Result directory')
    init_body, _ = bounded_file(state / 'initialization.json', 8192)
    configuration_body, _ = bounded_file(state / 'configuration-custody.json', 8192)
    journal_body, _ = bounded_file(state / 'journal-custody.json', 8192)
    source_account, source_identity = bounded_file(source / 'account.json', 1048576)
    account, account_identity = bounded_file(state / 'account.json', 1048576)
    initialization, configuration = json.loads(init_body), json.loads(configuration_body)
    require(journal_body == adoption_body
            and cid(init_body) == adoption['intent_cid'] == configuration['intent_cid']
            and cid(configuration_body) == adoption['configuration_custody_cid']
            and (str(account_identity.st_dev), str(account_identity.st_ino), str(account_identity.st_size))
              == tuple(configuration[key] for key in ('device','inode','size'))
            and source_account == account and cid(account) == initialization['content_cid']
            and cid(manifest_body) == initialization['settings_cid']
            and (str(source_identity.st_dev), str(source_identity.st_ino), str(source_identity.st_size))
              == tuple(initialization[key] for key in ('source_device','source_inode','source_size'))
            and str(source) == initialization['source_path']
            and (str(directories[2].st_dev), str(directories[2].st_ino))
              == tuple(initialization[key] for key in ('source_root_device','source_root_inode')),
            'Original Status initialization, Account or settings custody differs')
    selected = {'manifest'}
    for entry in manifest['files']:
        name = entry['name']
        require(re.fullmatch(r'[a-z][a-z0-9-]*\.json', name) is not None, 'Foreign Status settings member')
        key = 'file:' + name
        revision, original = settings[key]
        body, info = bounded_file(source / name, 131072)
        require(key not in selected and revision == 0 and body == original and cid(body) == entry['content_cid']
                and (str(info.st_dev), str(info.st_ino), str(info.st_size))
                  == tuple(str(entry[field]) for field in ('device','inode','size')),
                'Original Status settings file and Journal fence differ')
        selected.add(key)
    require(selected == set(settings) and all(closed_file_identity(before) == closed_file_identity(path.lstat())
                  for path, before in zip(paths, directories, strict=True)), 'Original Status installation changed')
    result = dict(epochRevision=epoch, settingsFiles=len(selected)-1, adoptionSha256=digest(adoption_body),
                  accountSha256=digest(account), metadataRows=expected)
    if require_run_read:
        grant = standard_status_run_grant(account)
        result['runRead'] = grant
        # Same canonical preimage as the shared Local authority projection. The
        # independently checked Account and adopted Journal supply both CIDs.
        scope = dict(account_configuration_cid='sha256:' + result['accountSha256'],
                     adoption_cid='sha256:' + result['adoptionSha256'],
                     connection=grant['connection'], principal=grant['principalId'],
                     version='actql-native-local-authority-scope/0.1')
        result['authorityScopeCid'] = cid(json.dumps(scope,separators=(',', ':')).encode())
    return result


def standard_status_run_grant(original):
    # The source-free default Account has two exact grants and no exclusions.
    selector = dict(principal={'any_of':['local-cli']},connection={'any_of':['local']},exclusions=[],outcome='allow')
    result = dict(**selector,entry_id='local-result-original-read',resource={'any_of':['result']},operation={'any_of':['read']})
    run = dict(**selector,entry_id='local-run-control',resource={'any_of':['run']},
               operation={'any_of':['cancel','publish','read','submit']})
    expected = dict(account_id='local-cli',version='actql-execution-account-config/0.1',entries=[result,run])
    require(original == json.dumps(expected,sort_keys=True,separators=(',', ':')).encode(),
            'Current Account does not admit the original source-free run/read')
    return dict(entryId=run['entry_id'],principalId='local-cli',connection='local',resource='run',operation='read')


def checked_status(reader, reference, *, authority_scope=None):
    """Materialize the saved Status only after the original Run and Task are checked."""
    connection = reader.connection
    require(set(reference) == {'namespaceId','authorityScopeCid','runDefinitionCid'}
            and reference['namespaceId'] == 'local'
            and all(re.fullmatch(r'sha256:[a-f0-9]{64}', reference[field]) is not None
                    for field in ('authorityScopeCid','runDefinitionCid')), 'Foreign original Status reference')
    require(authority_scope is None or reference['authorityScopeCid'] == authority_scope,
            'Original Status Run is outside the current Account and Journal authority scope')
    selector = current_sqlite_format()
    run = connection.execute(RUN_SQL.format(expression=selector['RUN_DEFINITION_EXPRESSION']),
                             (reference['runDefinitionCid'],)).fetchone()
    require(run is not None and type(run[2]) is bytes, 'Missing indexed original Status Run')
    run_key, run_revision, run_raw = run
    run = json.loads(run_raw)
    request, definition = json.loads(run['request']), json.loads(run['run_definition'])
    locator_namespace = 'client_run_reference_index'
    locator_key = digest('\0'.join(reference[field] for field in ('namespaceId','authorityScopeCid','runDefinitionCid')).encode())
    locator = connection.execute(POINT_SQL, (locator_namespace, locator_key)).fetchone()
    submitted = connection.execute(POINT_SQL, ('client_submitted_intents', request['caller_request_id'])).fetchone()
    require(locator is not None and submitted is not None
            and all(type(row[1]) is bytes and len(row[1]) <= 262144 for row in (locator, submitted)),
            'Missing bounded original Status locator or submission')
    locator_revision, locator_raw = locator
    _, submitted_raw = submitted
    original = json.loads(submitted_raw)
    original_locator = json.loads(locator_raw)
    admission = json.loads(original['run_admission'])
    admitted_revision = admission['admitted_revision']
    require(run_revision >= 0 and locator_revision == 0 and run['cancellation_head'] is None
            and set(original_locator) == {'epoch','nonce'}
            and original_locator['epoch']['authorityScopeCid'] == reference['authorityScopeCid']
            and original['reference'].encode() == locator_raw and original['phase'] == 'ready'
            and re.fullmatch(r'(0|[1-9][0-9]{0,18})', admitted_revision) is not None
            and int(admitted_revision) <= run_revision
            and admission['request'] == run['request'] and run_key == request['logical_request_scope_cid']
            and definition['run_definition_cid'] == admission['run_definition_cid'] == reference['runDefinitionCid']
            and request['authority_scope_cid'] == reference['authorityScopeCid'],
            'Original Status Run, locator and submission differ')

    prefix = run_key + ':'
    tasks = connection.execute(TASK_SQL, (prefix, run_key + ';')).fetchall()
    require(1 <= len(tasks) <= 3, 'Missing or oversized original Status Task')
    chunks = []
    for ordinal, (key, revision, body) in enumerate(tasks):
        require(key == prefix + str(ordinal) and revision == 0 and type(body) is bytes and bool(body),
                'Different original Status Task slot')
        text = body.decode('utf-8')
        require(not chunks or len(chunks[-1]) + len(text[0].encode('utf-8')) > 131072,
                'Noncanonical original Status Task slice boundary')
        chunks.append(body)
    require(sum(map(len, chunks)) <= 262144 and cid(b''.join(chunks)) == run['task_materials_cid'],
            'Original Status Task differs from the Run')
    cancellation = connection.execute(CANCELLATION_SQL).fetchall()
    require(cancellation == [('client_cancel_custody','issued',0,b'0')], 'Unexpected original Status cancellation custody')

    state_wire, key_wire, revision = original['run_state_original'], original['run_state_key'], original['run_state_revision']
    require(isinstance(state_wire,str) and len(state_wire.encode()) <= 131072
            and isinstance(key_wire,str) and len(key_wire.encode()) <= 65536
            and type(revision) is int and 0 <= revision <= 9007199254740991, 'Missing original saved Status')
    envelope = json.loads(state_wire)
    require(envelope['run_definition_cid'] == reference['runDefinitionCid']
            and isinstance(envelope['state'],str) and len(envelope['state'].encode()) <= 65536,
            'Original saved Status envelope differs from the Run')
    saved, key = json.loads(envelope['state']), json.loads(key_wire)
    require('revision' not in key and type(saved['revision']) is int and saved['revision'] == revision
            and isinstance(saved['status'],str) and saved['status'] == key['status']
            and saved['run_id'] == key['run_id'] == definition['run_id'], 'Original saved Status revision or key differs')
    return dict(status=saved['status'], statusRevision=revision, runRevision=run_revision, taskRows=len(tasks))


def read_closed_status(root, reference, *, historical_layout=False, require_run_read=False):
    with closed_run_snapshot(root, require_current=True) as (identity, reader):
        installation = checked_installation(reader, identity, root, historical_layout=historical_layout, require_run_read=require_run_read)
        status = checked_status(reader, reference,authority_scope=installation.get('authorityScopeCid'))
    return dict(journal=identity, installation=installation, **status)

def observe_connection_settings(connection):
    names = (
        'journal_mode', 'locking_mode', 'synchronous', 'fullfsync', 'checkpoint_fullfsync',
        'temp_store', 'cache_size', 'mmap_size', 'page_size', 'busy_timeout', 'foreign_keys',
        'encoding', 'wal_autocheckpoint', 'journal_size_limit',
    )
    settings = {name: connection.execute('PRAGMA main.' + name).fetchone()[0] for name in names}
    physical = current_sqlite_format()
    require((settings['journal_mode'],settings['locking_mode'],settings['synchronous'])
            == (physical['JOURNAL_MODE'],physical['LOCKING_MODE'],physical['SYNCHRONOUS']),
            'Original live Status uses a different SQLite profile')
    return dict(settings=settings, sqliteVersion=sqlite3.sqlite_version,
                sqliteSourceId=connection.execute('SELECT sqlite_source_id()').fetchone()[0],
                compileOptions=[option for option, in connection.execute('PRAGMA compile_options')],
                isolationLevel=connection.isolation_level)


def read_status_work(connection, read_snapshot):
    """Trace one verification read separately from the uninstrumented samples."""
    statements = (
        ('begin-read', False, 'BEGIN'),
        ('read-mark', True, 'PRAGMA main.data_version'),
        ('installation', True, INSTALLATION_SQL),
        ('run', True, RUN_SQL.format(expression=current_sqlite_format()['RUN_DEFINITION_EXPRESSION'])),
        ('locator', True, POINT_SQL.replace('?', "'client_run_reference_index'", 1)),
        ('submission', True, POINT_SQL.replace('?', "'client_submitted_intents'", 1)),
        ('task', True, TASK_SQL),
        ('cancellation', True, CANCELLATION_SQL),
        ('end-read', True, 'ROLLBACK'),
    )
    observed = []

    def capture(sql):
        if len(observed) <= len(statements):
            observed.append((sql, connection.in_transaction))

    changes = connection.total_changes
    connection.set_trace_callback(capture)
    try:
        started = time.perf_counter_ns()
        snapshot = read_snapshot()
        ended = time.perf_counter_ns()
    finally:
        connection.set_trace_callback(None)
    require(len(observed) == len(statements) and not connection.in_transaction
            and connection.total_changes == changes, 'Unexpected original Status read statements or transaction')
    for (_, expected_open, template), (sql, opened) in zip(statements, observed, strict=True):
        pattern = re.escape(template).replace(r'\?', "'(?:[^']|'')*'")
        require(opened == expected_open and re.fullmatch(pattern, sql) is not None,
                'Unexpected original Status statement or transaction order')
    return snapshot, dict(kind='ordinary-python-canonical-status-read-set/1', startedNs=started, endedNs=ended,
                          dataVersion=snapshot[0], readTransactions=1, durableWrites=0,
                          statements=[dict(role=role,transactionOpen=opened,templateSha256=digest(sql.encode()))
                                      for role,opened,sql in statements])


def observe_live_status_control(installation, root, reference, expected, *, count=100):
    """Run the necessary Status read on the same installed Journal binding, between public calls."""
    from actql_sdk._local_storage_physical import _SQLiteByteDatabase, _TrackedSQLiteConnection

    require(type(count) is int and count > 0, 'Invalid live Status sample count')
    require(sys.gettrace() is None and sys.getprofile() is None, 'Live Status control must be uninstrumented')
    require(set(expected) == {'status','statusRevision'} and expected['status'] == 'succeeded'
            and type(expected['statusRevision']) is int and 0 <= expected['statusRevision'] <= 9007199254740991,
            'Expected the admitted public terminal Status and revision')
    store = installation._store
    owner = store._physical
    connection = store._connection
    require(type(owner) is _SQLiteByteDatabase and type(connection) is _TrackedSQLiteConnection
            and owner._connection is connection and owner._ordinary_catalog is True
            and connection._closed_eligible() and not connection.in_transaction,
            'Expected an idle original installed Journal owner')
    physical = current_sqlite_format()
    journal = root / physical['STATE_DIRECTORY'] / physical['JOURNAL_DATABASE_FILE']
    databases = [Path(path) for _, name, path in connection.execute('PRAGMA database_list') if name == 'main']
    require(databases == [journal] and stat.S_ISREG(journal.lstat().st_mode),
            'Live Status selected a foreign physical Journal')
    device, inode = store._observe_generation()
    require((journal.lstat().st_dev,journal.lstat().st_ino) == (device,inode),
            'Live Status Journal differs from the held generation')
    identity = {'device':str(device),'inode':str(inode)}
    settings = observe_connection_settings(connection)
    reader = _storage['ClosedRunRows'](connection,require_current=True)

    def read_snapshot():
        owner.begin_read()
        try:
            raw_version = owner.read_data_version()
            observed_installation = checked_installation(reader,identity,root,require_run_read=True)
            status = checked_status(reader,reference,authority_scope=observed_installation['authorityScopeCid'])
            return raw_version, observed_installation, status
        finally:
            owner.finish_read()

    samples = []
    original_installation = None
    original_status = None
    for iteration in range(count):
        changes = connection.total_changes
        before_cpu = time.process_time_ns()
        start = time.perf_counter_ns()
        raw_version, observed_installation, status = read_snapshot()
        end = time.perf_counter_ns()
        cpu_ns = time.process_time_ns() - before_cpu
        require(connection.total_changes == changes and not connection.in_transaction
                and connection._closed_eligible() and store._observe_generation() == (device,inode),
                'Live Status changed its original Journal or read owner')
        require({field:status[field] for field in expected} == expected,
                'Live SQLite Status differs from the public Status and revision')
        if original_installation is None:
            original_installation, original_status = observed_installation, status
        require(observed_installation == original_installation and status == original_status,
                'Live Status original installation or Run changed during the population')
        samples.append(dict(iteration=iteration,startedNs=start,endedNs=end,wallNs=end-start,
                            processCpuNs=cpu_ns,dataVersion=raw_version,
                            readTransactions=1,durableWrites=0))
    snapshot, read_work = read_status_work(connection, read_snapshot)
    require(snapshot == (samples[0]['dataVersion'], original_installation, original_status)
            and samples[-1]['endedNs'] <= read_work['startedNs'] < read_work['endedNs']
            and connection._closed_eligible() and store._observe_generation() == (device,inode),
            'Live Status verification read differs from its original sample population')
    require(all(row['dataVersion'] == samples[0]['dataVersion'] for row in samples)
            and observe_connection_settings(connection) == settings, 'Live Status SQLite snapshot conditions changed')
    return dict(journal=identity, installation=original_installation, status=original_status,
                originalRun=reference, connection=settings, samples=samples, readWork=read_work)


def collect_status_child(args, manifest, cohort, before, runtime, output):
    import actql

    consumer = args.consumer
    require(Path(actql.__file__).resolve().is_relative_to(consumer), 'Status control selected a different SDK')
    installation_root = output / 'installation'
    client = actql.open(state_dir=installation_root)
    host = client._client._local_host
    connection = None
    try:
        query = client.sql('SELECT 1 AS id', result='answer')
        require(query.all() == _storage['EXPECTED'] and query.execution is not None,
                'Status control seed did not deliver the original typed Result')
        execution = query.execution
        reference = dict(execution.ref)
        initial = execution.status()
        expected = dict(status=initial.status, statusRevision=initial.revision)
        connection = host._installation._store._connection
        measured = observe_live_status_control(host._installation,installation_root,reference,expected)
        final = execution.status()
        require(dict(execution.ref) == reference and (final.status,final.revision) == (initial.status,initial.revision),
                'Public Status changed around its independent SQLite control')
    finally:
        client.close()
    require(host._core._closed and len(host._core._loans) == 0 and connection is not None,
            'Status control did not first-close the original Host')
    try:
        connection.execute('SELECT 1')
    except sqlite3.ProgrammingError:
        pass
    else:
        raise ValueError('Status control left the original Journal open')
    closed = read_closed_status(installation_root,reference,require_run_read=True)
    require(closed == dict(journal=measured['journal'],installation=measured['installation'],**measured['status']),
            'Closed Status differs from the exact measured original')
    ack = _storage['closed_paired_cold_ack_inventory'](installation_root,[reference],
                                                       expected_journal=None, deliveries_per_run=1)
    require(ack['store'] == closed['journal'], 'Status seed ACK belongs to a foreign Journal')
    after_manifest, after_cohort, after = _storage['verify_packages']('python',args.manifest,consumer,args.source)
    require(after == before and after_manifest == manifest and after_cohort == cohort
            and _storage['python_measurement_runtime'](after_manifest,after,consumer) == runtime,
            'Installed Status control wheel changed')
    receipt = dict(kind='ordinary-python-canonical-status-child/2', purpose='release-control-observation',
                   acceptanceEligible=False, profiled=False, pid=os.getpid(), clock='python.perf_counter_ns',
                   source=args.source, platform=manifest['platform'], packageVersion=manifest['package_version'],
                   cohortSha256=cohort, **runtime,
                   environment=dict(platform=sys.platform, architecture=platform.machine(), osRelease=platform.release(),
                                    python=platform.python_version(), pythonExecutableSha256=args.interpreter_sha256),
                   originalRun=reference, statusRevision=initial.revision, settings=measured['connection']['settings'],
                   connection=measured['connection'], closed=True, firstClose=True, durableWrites=0,
                   admission=closed, seedAcknowledgement=ack['acknowledgements'][0], samples=measured['samples'],
                   readWork=measured['readWork'])
    with (output / 'control-child.json').open('x',encoding='utf-8') as stream:
        json.dump(receipt,stream,separators=(',', ':'))
        stream.write('\n')


def main():
    parser = argparse.ArgumentParser(description='Collect the same-WAL Status control from the selected ordinary Python install')
    parser.add_argument('--manifest',required=True,type=Path)
    parser.add_argument('--consumer',required=True,type=Path)
    parser.add_argument('--venv',required=True,type=Path)
    parser.add_argument('--source',required=True)
    parser.add_argument('--cohort-sha256',required=True)
    parser.add_argument('--interpreter-sha256',required=True)
    parser.add_argument('--output',required=True,type=Path)
    parser.add_argument('--child',action='store_true',help=argparse.SUPPRESS)
    args = parser.parse_args()
    output = args.output.resolve()
    require(sys.flags.isolated and sys.dont_write_bytecode and sys.getprofile() is None and sys.gettrace() is None
            and Path(sys.prefix).resolve() == args.venv and sys.executable == str(args.venv / 'bin/python')
            and args.consumer.resolve() == args.consumer and args.consumer.is_relative_to(args.venv / 'lib')
            and digest(Path(sys.executable).resolve().read_bytes()) == args.interpreter_sha256,
            'Status control requires the original isolated installed interpreter')
    manifest, cohort, before = _storage['verify_packages']('python',args.manifest,args.consumer,args.source)
    require(manifest['package_version'] == '0.0.3' and cohort == args.cohort_sha256,
            'Status control requires the original v0.0.3 wheel cohort')
    runtime = _storage['python_measurement_runtime'](manifest,before,args.consumer)
    if args.child:
        collect_status_child(args,manifest,cohort,before,runtime,output)
        return
    output.mkdir(mode=0o700)
    script = str(Path(__file__).resolve())
    wait = _storage['command'](Path(sys.executable),['-I','-B',script,*sys.argv[1:],'--child'],output,output,'control')
    require(wait['code'] == 0, 'Original SQLite Status child failed; see its retained wait and stderr')
    receipt, _ = bounded_file(output / 'control-child.json',1048576)
    selected = json.loads(receipt)
    require(selected['kind'] == 'ordinary-python-canonical-status-child/2'
            and selected['pid'] == wait['pid'] and selected['closed'] is True and selected['firstClose'] is True
            and selected['cohortSha256'] == cohort and all(selected[key] == value for key,value in runtime.items()),
            'Original SQLite Status child differs from its parent selection')
    samples = selected['samples']
    previous_end = wait['processStartedNs']
    require(len(samples) == 100, 'Status control requires its original 100 samples')
    for iteration, sample in enumerate(samples):
        require(sample['iteration'] == iteration
                and previous_end <= sample['startedNs'] < sample['endedNs'] <= wait['processEndedNs']
                and sample['wallNs'] == sample['endedNs'] - sample['startedNs']
                and sample['readTransactions'] == 1 and sample['durableWrites'] == 0,
                'Status control sample escaped its original waited process')
        previous_end = sample['endedNs']
    read_work = selected['readWork']
    require(previous_end <= read_work['startedNs'] < read_work['endedNs'] <= wait['processEndedNs']
            and read_work['dataVersion'] == samples[0]['dataVersion'],
            'Status verification read escaped its original waited process or snapshot')
    retained = dict(kind='ordinary-python-canonical-status-control/2',
                    wait=dict(pid=wait['pid'],code=wait['code'],executable=wait['executable'],
                              clock='python.perf_counter_ns',startedNs=str(wait['processStartedNs']),
                              endedNs=str(wait['processEndedNs']),receiptSha256=digest(receipt)),
                    receiptText=receipt.decode('utf-8'))
    with (output / 'canonical-status-control.json').open('x',encoding='utf-8') as stream:
        json.dump(retained,stream,separators=(',', ':'))
        stream.write('\n')


if __name__ == '__main__':
    main()
