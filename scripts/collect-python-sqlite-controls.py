"""Observe a fresh ordinary Python Run and measure completed-Run SQLite controls."""
import argparse
from collections import Counter
from contextlib import contextmanager
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import runpy
import sqlite3
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

import benchmark_python_sqlite_status as status
from benchmark_python_fresh_payload import (
    DELIVERED, durable_events, observe_payload_io, require_saved_payload_reads, result_payloads, saved_delivery_operations,
)
from benchmark_python_sqlite_status import READ, digest, measured_environment


DELIVERY_WRITES = [Counter(group) for group in status.SQLITE_DURABLE_WORK['delivery']]
FRESH_ISSUANCE = [Counter(group) for group in status.SQLITE_DURABLE_WORK['issuance']]
PUBLICATION_INDEX_ROLES = set(status.SQLITE_DURABLE_WORK['publication']['indexRoles'])
PUBLICATION_TERMINAL = Counter(status.SQLITE_DURABLE_WORK['publication']['terminal'])
RETAINED_OPERATIONS = ('warm-status', 'warm-result')
WRITE = {'INSERT', 'UPDATE', 'DELETE', 'REPLACE'}
NAMESPACE = re.compile(r"'namespace:\d+:([a-z0-9_]+):[^']*'")
SUBMISSION_AUTHORITY_UPDATE = re.compile(
    r"UPDATE core_bytes SET generation = \d+, payload = x'[0-9a-f]*' WHERE key = 'submission-epoch-authority'",
    re.IGNORECASE)
_SQL_KEY = r"'((?:[^']|'')*)'"
_SQL_PAYLOAD = r"x'([0-9a-f]*)'"
_INSERT_RECORD = re.compile(r"INSERT INTO core_bytes VALUES \(" + _SQL_KEY + r", (\d+), " + _SQL_PAYLOAD + r"\)", re.I)
_UPDATE_RECORD = re.compile(r"UPDATE core_bytes SET generation = (\d+), payload = " + _SQL_PAYLOAD
                            + r" WHERE key = " + _SQL_KEY, re.I)
_RESERVE_CAPACITY = re.compile(r"INSERT INTO actql_capacity VALUES \(" + _SQL_KEY + r", "
                               + _SQL_KEY + r", (\d+), (\d+)\)", re.I)
_RELEASE_CAPACITY = re.compile(r"DELETE FROM actql_capacity\s+WHERE namespace = " + _SQL_KEY
                               + r" AND reservation_key = " + _SQL_KEY, re.I)


def text_operand(value):
    return value.replace("''", "'")


def replay_mutation(statement):
    if original := _INSERT_RECORD.fullmatch(statement):
        key, generation, body = original.groups()
        return ['insert', text_operand(key), int(generation), body]
    elif original := _UPDATE_RECORD.fullmatch(statement):
        generation, body, key = original.groups()
        return ['update', text_operand(key), int(generation), body]
    elif original := _RESERVE_CAPACITY.fullmatch(statement):
        namespace, key, reserved_bytes, reserved_objects = original.groups()
        return ['reserve', text_operand(namespace), text_operand(key), int(reserved_bytes), int(reserved_objects)]
    elif original := _RELEASE_CAPACITY.fullmatch(statement):
        namespace, key = original.groups()
        return ['release', text_operand(namespace), text_operand(key)]
    raise ValueError('Unsupported fresh replay SQL shape')


@contextmanager
def write_groups(connection, *, timeline=None, observe_read=None):
    """Count completed write transactions and retain fresh operands only in the private replay."""
    groups = []
    active = None
    statement_count = 0
    invalid = False
    trace_failure = None
    begin_immediate = False
    start = connection.total_changes

    def trace(statement):
        nonlocal active, statement_count, invalid, begin_immediate, trace_failure
        statement_count += 1
        if statement_count > 200000:
            return
        try:
            if observe_read is not None:
                observe_read(' '.join(statement.split()), len(groups))
            operation = statement.lstrip().split(None, 1)[0].upper()
            if operation == 'BEGIN':
                if active is not None:
                    invalid = True
                active = Counter()
                begin_immediate = statement.strip().upper() == 'BEGIN IMMEDIATE'
                if timeline is not None:
                    timeline.append(('sqlite', active, ['begin']))
            elif operation in ('ROLLBACK', 'COMMIT'):
                if active is None or operation != 'COMMIT' and active:
                    invalid = True
                if active:
                    groups.append(active)
                if timeline is not None and active is not None:
                    timeline.append(('sqlite', active, ['commit']))
                active = None
            elif operation in WRITE:
                names = set(NAMESPACE.findall(statement))
                if timeline is not None and not names and SUBMISSION_AUTHORITY_UPDATE.fullmatch(statement):
                    names = {'submission-epoch-authority'}
                if active is None or len(names) != 1:
                    invalid = True
                else:
                    active[next(iter(names))] += 1
                    if timeline is not None:
                        if not begin_immediate:
                            raise ValueError('Observed original write did not start an immediate transaction')
                        timeline.append(('sqlite', active, replay_mutation(statement)))
        except (IndexError, ValueError) as error:
            invalid = True
            if timeline is not None and trace_failure is None:
                shape = re.sub(_SQL_KEY, "'?'", statement)[:160]
                trace_failure = ValueError(f'{error}: {shape}')

    with status.observe_original_sql(connection, trace) as original_sql:
        yield groups, original_sql
    if trace_failure is not None:
        raise trace_failure
    writes = sum(sum(group.values()) for group in groups)
    if invalid or active is not None or not 0 < statement_count <= 200000 or connection.total_changes - start != writes:
        raise ValueError('Public SQLite observation contains unbound, rolled back or incomplete work')


def observe_fresh_query(client, connection, timeline, case):
    options = dict(case['options'])
    if 'parameterDeclarations' in options:
        options['parameter_declarations'] = options.pop('parameterDeclarations')
    with observe_payload_io(timeline), write_groups(connection, timeline=timeline) as (groups, original_sql):
        query = client.sql(case['text'], result=case['resultName'], **options)
        rows = query.all()
    actual = result_payloads(rows)
    if actual != result_payloads(case['expected']) or query.execution is None:
        raise ValueError('Original public query did not materialize the named Result')
    delivery_start = len(groups) - len(DELIVERY_WRITES)
    publication_start = next((index for index, group in enumerate(groups) if 'payload_record' in group), delivery_start)
    issuance, publication, delivery = groups[:publication_start], groups[publication_start:delivery_start], groups[delivery_start:]
    # Submission/custody and Run/locator are two original commits. Keep other
    # work visible without assuming each observed write is necessary.
    required_issuance = [group for group in issuance if group.keys() & {
        'client_submitted_intent_custody', 'client_run_reference_index'}]
    required_publication = [group for group in publication if group.keys() & {
        'publication_contract', 'client_submitted_intents'}]
    # A warm publication may reuse a schema and immutable contracts from the
    # seed. Its publication index and terminal intent are always new work.
    valid_publication = (len(required_publication) == 2
                         and required_publication[0].keys() <= PUBLICATION_INDEX_ROLES
                         and required_publication[0]['publication_contract'] > 0
                         and required_publication[0]['public_index'] == 1
                         and required_publication[0]['result_schema'] in (0, 1)
                         and required_publication[1] == PUBLICATION_TERMINAL)
    if required_issuance != FRESH_ISSUANCE or not valid_publication or delivery != DELIVERY_WRITES:
        raise ValueError('Fresh query differs from the original issuance, publication or delivery groups')
    return query.execution, dict(issuance=issuance, publication=publication, delivery=delivery, sqliteTrace=original_sql,
                                 deliveredSha256=hashlib.sha256(actual[1]).hexdigest())


def select_payload(root, database, reference, expected, original_runs):
    """Use the committed named Result and its owned sealed file in the closed seed."""
    connection = sqlite3.connect(database.as_uri() + '?mode=ro', uri=True)
    try:
        selected = status.select_originals(connection, reference, original_runs=original_runs)
        key, _ = selected['target-committed-receipt']
        receipt = json.loads(connection.execute(READ, (key,)).fetchone()[1])
        result = receipt['result_manifest']['results']['answer']
        index_key, _ = selected['target-publication-index']
        publication = json.loads(connection.execute(READ, (index_key,)).fetchone()[1])
        records = connection.execute(
            "SELECT payload FROM core_bytes WHERE key GLOB 'namespace:14:payload_record:*'").fetchall()
    finally:
        connection.close()
    sealed, = [row for (raw,) in records if (row := json.loads(raw))['state'] == 'sealed'
               and (request := json.loads(row['request_json']))['result_definition_cid'] == result['result_definition_cid']
               and request['publication_attempt_cid'] == publication['publication_attempt_cid']]
    physical_identity = (sealed['device'], sealed['inode'])
    files = []
    for file in (root / 'source' / 'results').glob('payload-*'):
        if file.is_symlink() or not file.is_file():
            continue
        metadata = file.stat()
        if metadata.st_size == len(expected) and (str(metadata.st_dev), str(metadata.st_ino)) == physical_identity:
            files.append(file)
    if len(files) != 1:
        raise ValueError('No unique physical file matches the committed Result identity')
    payload = files[0]
    if (payload.read_bytes() != expected or sealed['actual_bytes'] != str(len(expected))
            or sealed['physical_digest'] != 'sha256:' + digest(payload)):
        raise ValueError('Physical payload differs from the original named Result')
    return payload


def snapshot(connection, path):
    saved = sqlite3.connect(path)
    try:
        connection.backup(saved)
    finally:
        saved.close()


@contextmanager
def observe_saved_sink(groups):
    """Witness the installed owner's offer, acceptance and independent readback."""
    from actql_sdk._local_sdk_delivery_storage import OriginalSDKDeliveryStore
    from actql_sdk._local_sdk_payload_reader import OriginalSDKPayloadReader

    offer = OriginalSDKPayloadReader.offer
    accept = OriginalSDKPayloadReader.accept
    observe_terminal = OriginalSDKDeliveryStore.observe_original_terminal
    original = None
    events = []

    def record_offer(reader, clock):
        nonlocal original
        output, body = offer(reader, clock)
        if original is not None:
            raise ValueError('Expected a single offered Saved Result chunk')
        original = (reader, output)
        events.append(dict(event='offer', afterCommits=len(groups), bytes=len(body), sha256=hashlib.sha256(body).hexdigest()))
        return output, body

    def record_accept(reader, output):
        if original is None or original[0] is not reader or original[1] is not output:
            raise ValueError('Saved sink accepted a different output')
        count = accept(reader, output)
        events.append(dict(event='accept', afterCommits=len(groups), bytes=count))
        return count

    def record_terminal(store, request, clock):
        if original is None or original[0]._storage is not store or original[0]._request is not request:
            raise ValueError('Saved terminal readback used a different delivery owner or request')
        observe_terminal(store, request, clock)
        events.append(dict(event='terminal-readback', afterCommits=len(groups)))

    with (patch.object(OriginalSDKPayloadReader, 'offer', record_offer),
          patch.object(OriginalSDKPayloadReader, 'accept', record_accept),
          patch.object(OriginalSDKDeliveryStore, 'observe_original_terminal', record_terminal)):
        yield events


@contextmanager
def observe_saved_current(connection, binding):
    fences = status.current_fence_metadata(connection, binding)
    selectors = status.current_selectors(fences)
    required = set(selectors.values())
    active = admission = None
    phase_counts = [0] * 4
    evidence = {}

    def trace(statement, commits):
        nonlocal active, admission
        if statement == 'BEGIN' and commits == 0 and admission is None:
            active = {}
        elif statement in ('COMMIT', 'ROLLBACK'):
            if active is not None and set(active) == required:
                admission = active
            active = None
        lookup = status.traced_current_lookup(statement, selectors)
        if lookup is None:
            return
        role, limit = lookup
        if limit <= 0 or not 0 <= commits < len(phase_counts):
            raise ValueError('Saved Host lookup exceeds its original delivery phase')
        phase_counts[commits] += 1
        if active is not None:
            limits = active.setdefault(role, [])
            limits.append(limit)

    with status.observe_current_files(binding) as files:
        yield trace, evidence
    if admission is None or any(len(set(limits)) != 1 for limits in admission.values()):
        raise ValueError('Missing one complete pre-delivery snapshot of the original Host fences')
    lookups = {role: dict(bodyLimit=limits[0], observedLookups=len(limits), snapshotLookups=len(limits))
               for role, limits in admission.items()}
    evidence.update(fences=fences, lookups=lookups, files=files, phaseFenceReads=phase_counts)


def observe_saved_result(connection, run, reference, case, binding):
    def delivery_records():
        return dict(connection.execute(
            "SELECT key, payload FROM core_bytes WHERE key GLOB 'namespace:16:delivery_attempt:*' "
            "OR key GLOB 'namespace:26:client_local_read_evidence:*' ORDER BY key LIMIT 5"))

    prior = delivery_records()
    timeline = []
    with observe_payload_io(timeline), observe_saved_current(connection, binding) as (observe_current, current):
        with write_groups(connection, timeline=timeline, observe_read=observe_current) as (groups, original_sql):
            with observe_saved_sink(groups) as sink:
                rows = run.result(case['resultName']).all()
    after = delivery_records()
    if (json.dumps(rows) != json.dumps(case['expected']) or dict(run.ref) != reference
            or groups != DELIVERY_WRITES or len(prior) != 2 or len(after) != 4
            or any(after.get(key) != payload for key, payload in prior.items())):
        raise ValueError('Warm Saved Result differs from the original Run and delivery groups')
    new_keys = after.keys() - prior.keys()
    lookup_key, = [key for key in new_keys if key.startswith('namespace:16:delivery_attempt:')]
    clock_key, = [key for key in new_keys if key.startswith('namespace:26:client_local_read_evidence:')]
    writes = [sum(group.values()) for group in groups]
    delivered_sha256 = hashlib.sha256(DELIVERED).hexdigest()
    if sink != [dict(event='offer', afterCommits=2, bytes=len(DELIVERED), sha256=delivered_sha256),
                dict(event='accept', afterCommits=2, bytes=len(DELIVERED)),
                dict(event='terminal-readback', afterCommits=3)]:
        raise ValueError('Saved Result did not confirm the offered bytes before the independent terminal readback')
    return dict(resultName=case['resultName'], commitWriteGroups=writes, durableWrites=sum(writes),
                deliveredSha256=delivered_sha256, deliveredBytes=len(DELIVERED),
                lookupKey=lookup_key, clockKey=clock_key, deliveryAttemptCid=after[lookup_key].decode('ascii'),
                sink=sink, current=current, sqliteTrace=original_sql), timeline


def ordinary_storage(client, root):
    installation = client._client._local_host._installation
    connection = installation._store._connection
    if not isinstance(connection, sqlite3.Connection):
        raise ValueError('Ordinary wheel does not expose the selected CPython SQLite binding')
    database = next(Path(path).resolve(strict=True) for _, name, path in connection.execute('PRAGMA database_list')
                    if name == 'main')
    if not database.is_relative_to(root.resolve(strict=True)):
        raise ValueError('SQLite original lies outside the fresh state')
    return installation, connection, database


def completed_seed(client, case):
    seed = client.sql(case['text'], result=case['resultName'])
    if result_payloads(seed.all()) != result_payloads(case['expected']) or seed.execution is None:
        raise ValueError('The warm seed did not return its original typed Result')
    return seed.execution


def require_closed_connection(connection):
    try:
        connection.execute('SELECT 1')
    except sqlite3.ProgrammingError:
        return
    raise ValueError('Original SQLite connection did not close')


def observe_owned_status(root, case, owner):
    from actql import open as open_client

    if sys.getprofile() is not None or sys.gettrace() is not None:
        raise ValueError('Owned public status requires an uninstrumented process')
    with open_client(state_dir=root) as client:
        _, connection, database = ordinary_storage(client, root)
        if type(connection) is not owner or not connection._closed_eligible():
            raise ValueError('Expected the ordinary wheel SQLite connection owner')
        settings = status.read_settings(connection)
        execution = completed_seed(client, case)
        reference = dict(execution.ref)

        def snapshot():
            return dict(transactionControlEpoch=connection._transaction_epoch,
                        totalChanges=connection.total_changes, inTransaction=connection.in_transaction,
                        databaseSha256=digest(database))

        before = snapshot()
        observed = execution.status()
        after = snapshot()
        attempts = after['transactionControlEpoch'] - before['transactionControlEpoch']
        if (observed.status != 'succeeded' or type(observed.revision) is not int
                or not 0 <= observed.revision <= 9007199254740991 or dict(execution.ref) != reference
                or not connection._closed_eligible() or attempts < 0
                or before['inTransaction'] or after['inTransaction']
                or before['totalChanges'] != after['totalChanges']
                or before['databaseSha256'] != after['databaseSha256']):
            raise ValueError('Expected a stable completed Run and unchanged durable state')
    require_closed_connection(connection)
    return dict(ref=reference, status=observed.status, statusRevision=observed.revision,
                transactionControlAttempts=attempts, before=before, after=after,
                sqliteVersion=sqlite3.sqlite_version, settings=settings, firstClose=True)


def seed_original(root, replay, cases, operation):
    from actql import open as open_client
    connect = sqlite3.connect
    opens = []

    def observe_open(*args, **options):
        connection = connect(*args, **options)
        opens.append((connection, args[1:], options))
        return connection

    with patch.object(sqlite3, 'connect', observe_open):
        client = open_client(state_dir=root)
    try:
        installation, connection, database = ordinary_storage(client, root)
        (_, positional, options), = [entry for entry in opens if entry[0] is connection]
        conditions = status.original_connection_conditions(connection, positional, options)
        opens.clear()
        settings = status.read_settings(connection)
        execution = completed_seed(client, cases['warm-select'])
        seed_reference = dict(execution.ref)
        checked_status = result = fresh_run = None
        if operation in RETAINED_OPERATIONS:
            reference = seed_reference
            if operation == 'warm-status':
                checked_status = status.observe_checked_status(
                    connection, execution, reference, installation.binding, database)
            else:
                initial_delivery = replay / 'initial-delivery.sqlite3'
                snapshot(connection, initial_delivery)
                before = status.delivery_population(connection)
                result, result_timeline = observe_saved_result(
                    connection, execution, reference, cases[operation], installation.binding)
                after = status.delivery_population(connection)
                if set(before.values()) != {1} or set(after.values()) != {2}:
                    raise ValueError('Expected one original seed delivery and one separate warm Result delivery')
                result.update(initialDatabaseSha256=digest(initial_delivery),
                              population=dict(before=before, after=after))
        else:
            snapshot(connection, replay / 'initial.sqlite3')
            timeline = []
            run, fresh_run = observe_fresh_query(client, connection, timeline, cases[operation])
            reference = dict(run.ref)
            if reference == seed_reference or dict(execution.ref) != seed_reference or run.status().status != 'succeeded':
                raise ValueError('Fresh query did not settle a distinct Run alongside the original seed')
            snapshot(connection, replay / 'delivered.sqlite3')
    finally:
        client.close()
    require_closed_connection(connection)
    retained = operation in RETAINED_OPERATIONS
    expected = cases['warm-select' if retained else operation]['expected']
    payload = select_payload(root, database, reference, result_payloads(expected)[0], 1 if retained else 2)
    if result is not None:
        result['payloadOperations'] = saved_delivery_operations(result_timeline, payload)
        require_saved_payload_reads(result['payloadOperations'])
    elif fresh_run is not None:
        program = list(durable_events(timeline, payload))
        write_json(replay / 'program.json', program)
        fresh_run.update(status='succeeded', payloadOperations=[step[1] for step in program if step[0] == 'file'],
                         initialDatabaseSha256=digest(replay / 'initial.sqlite3'),
                         deliveredDatabaseSha256=digest(replay / 'delivered.sqlite3'),
                         replaySha256=digest(replay / 'program.json'),
                         warmStart={'seedRun': seed_reference, 'newRun': reference})
    return reference, database, payload, settings, conditions, fresh_run, checked_status, result


def write_json(path, value):
    with path.open('x') as file:
        json.dump(value, file, indent=2)
        file.write('\n')


def collect(args):
    started = time.perf_counter_ns()
    benchmark = runpy.run_path(str(Path(__file__).with_name('benchmark-ordinary-processes.py')))
    consumer = args.consumer.resolve(strict=True)
    manifest, cohort, before = benchmark['verify_packages']('python', args.manifest, consumer, args.source)
    spec = importlib.util.find_spec('actql')
    if spec is None or not Path(spec.origin).resolve().is_relative_to(consumer):
        raise ValueError('Expected the actual isolated ordinary Python consumer')
    if args.owned_status_only and manifest['package_version'] != '0.0.3':
        raise ValueError('Release SQLite owner collection requires the ordinary v0.0.3 wheel')
    from actql_sdk._local_storage_physical import _TrackedSQLiteConnection

    args.output.mkdir(mode=0o700)
    if args.owned_status_only or not hasattr(_TrackedSQLiteConnection, '_trace_transaction'):
        destination = args.output / 'warm-status'
        destination.mkdir(mode=0o700)
        seed_case = benchmark['python_operation_case']('warm-select')
        with tempfile.TemporaryDirectory(prefix='owned-status-', dir=destination) as state:
            owned = observe_owned_status(Path(state), seed_case, _TrackedSQLiteConnection)
        if benchmark['verify_packages']('python', args.manifest, consumer, args.source)[2] != before:
            raise ValueError('Installed wheel bytes changed during SQLite owner observation')
        missing = ['per-group SQLite read and write correspondence', 'physical current Account and policy correspondence',
                   'same-condition SQLite replay populations']
        write_json(destination / 'observation.json', dict(
            kind='ordinary-python-sqlite-owned-status-envelope', sourceSha=args.source, platform=manifest['platform'],
            cohortSha256=cohort, interpreter=sys.executable, environment=measured_environment(),
            seedFixtureSha256=benchmark['digest'](benchmark['wire'](seed_case)),
            original=owned, acceptanceEligible=False, missing=missing,
        ))
        if args.owned_status_only:
            write_json(args.output / 'collection-start.json', dict(
                purpose='python-sqlite-control-collection-start', sourceSha=args.source,
                platform=manifest['platform'], cohortSha256=cohort, interpreter=sys.executable,
                clock='python.perf_counter_ns', startedNs=started,
            ))
            return
        raise ValueError('Current SQLite owner status observed; missing matched SQLite controls: ' + ', '.join(missing))

    control_files = {}
    for operation in (*RETAINED_OPERATIONS, 'warm-select', *benchmark['PYTHON_CASES']['queries']):
        destination = args.output / operation
        destination.mkdir(mode=0o700)
        case = benchmark['python_operation_case'](operation)
        cases = {operation: case, 'warm-select': benchmark['python_operation_case']('warm-select')}
        bindings = {operation: benchmark['digest'](benchmark['wire'](case))}
        with tempfile.TemporaryDirectory(prefix='observed-replay-', dir=destination) as directory:
            control_files[operation] = collect_original_controls(
                args, manifest, cohort, Path(directory), cases, bindings, operation, destination)
    if benchmark['verify_packages']('python', args.manifest, consumer, args.source)[2] != before:
        raise ValueError('Installed wheel bytes changed during SQLite control collection')
    # The parent has waited for all control processes and rechecked the same
    # installed package. This clock does not enter any measured distribution.
    write_json(args.output / 'collection.json', dict(
        purpose='python-sqlite-control-collection', sourceSha=args.source, platform=manifest['platform'],
        cohortSha256=cohort, interpreter=sys.executable, clock='python.perf_counter_ns',
        startedNs=started, completedNs=time.perf_counter_ns(), controlFiles=control_files,
    ))


def collect_original_controls(args, manifest, cohort, replay, cases, bindings, operation, destination):
    reference, database, payload, settings, conditions, fresh_run, checked_status, result = seed_original(
        destination / 'original-state', replay, cases, operation)
    reference_path = destination / 'reference.json'
    write_json(reference_path, {'run': reference})
    observation_path = destination / 'observation.json'
    observation = dict(
        kind='ordinary-python-sqlite-observation', sourceSha=args.source, platform=manifest['platform'],
        cohortSha256=cohort, referenceSha256=digest(reference_path), databaseSha256=digest(database),
        payloadSha256=digest(payload), firstClose=True, environment=measured_environment(),
        settings=settings, connectionConditions=conditions,
        sqliteBinding='sqlite3.Connection', sqliteVersion=sqlite3.sqlite_version,
        fixtureBindings=bindings,
    )
    if operation == 'warm-status':
        checked_status['ordinaryStatus']['referenceSha256'] = observation['referenceSha256']
        observation.update(retainedOperation=operation, status=checked_status)
    elif operation == 'warm-result':
        observation.update(retainedOperation=operation, result=result)
    else:
        observation.update(freshOperation=operation, freshRun=fresh_run)
    write_json(observation_path, observation)
    common = ['--source', args.source, '--manifest', str(args.manifest), '--reference', str(reference_path),
              '--database', str(database), '--observation', str(observation_path)]
    scripts = Path(__file__).parent
    # Keep the instrumented public observation out of the comparator process.
    if operation == 'warm-status':
        receipt_directory = destination / 'status'
        subprocess.run([sys.executable, '-E', '-s', '-B', str(scripts / 'benchmark_python_sqlite_status.py'),
                        *common, '--output', str(receipt_directory)], check=True, timeout=60)
    elif operation == 'warm-result':
        receipt_directory = destination / 'result'
        subprocess.run([sys.executable, '-E', '-s', '-B', str(scripts / 'benchmark-python-sqlite-delivery.py'),
                        *common, '--payload', str(payload), '--initial', str(replay / 'initial-delivery.sqlite3'),
                        '--output', str(receipt_directory)],
                       check=True, timeout=60)
    else:
        receipt_directory = destination / 'fresh-run'
        subprocess.run([sys.executable, '-E', '-s', '-B', str(scripts / 'benchmark-python-sqlite-fresh-run.py'),
                        *common, '--payload', str(payload), '--output', str(receipt_directory),
                        '--initial', str(replay / 'initial.sqlite3'), '--delivered', str(replay / 'delivered.sqlite3'),
                        '--program', str(replay / 'program.json')], check=True, timeout=60)
    return dict(observationSha256=digest(observation_path), receiptSha256=digest(receipt_directory / 'receipt.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True)
    parser.add_argument('--owned-status-only', action='store_true')
    for name in ('manifest', 'consumer', 'output'):
        parser.add_argument('--' + name, type=Path, required=True)
    collect(parser.parse_args())
