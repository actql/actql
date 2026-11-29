"""Replay fresh Run, publication and delivery transactions in one sample."""
import argparse
from collections import Counter
from contextlib import closing, nullcontext
import hashlib
import json
import os
from pathlib import Path
import platform
import resource
import shutil
import sqlite3
import sys
import tempfile
import time

from benchmark_python_fresh_payload import (
    PHYSICAL_FILE_OWNER_TAPE, PayloadReplay, PhysicalFileOwnerReplay, materialize_original_result, require_payload_operations,
    require_physical_file_owner_operations, result_payloads,
)
from benchmark_python_sqlite_status import (
    ADOPTION_PREFIX, SETTINGS_PREFIX, bind_public_observation, digest, namespace_upper,
    open_under_observed_settings, original_sqlite_record_role,
    physical_capacity_write_role, prepare_physical_capacity_write, read_completed_result_originals, select_originals,
)


def durable_state(connection):
    rows = connection.execute('SELECT key, generation, payload FROM main.core_bytes ORDER BY key').fetchall()
    reservations = connection.execute('SELECT namespace, reservation_key, reserved_bytes, reserved_objects '
                                      'FROM main.actql_capacity ORDER BY namespace, reservation_key').fetchall()
    usage_tables = {name for (name,) in connection.execute(
        "SELECT name FROM main.sqlite_schema WHERE type = 'table' "
        "AND name IN ('actql_capacity_usage', 'actql_store_usage')")}
    if not usage_tables:
        return rows, reservations
    if usage_tables != {'actql_capacity_usage', 'actql_store_usage'}:
        raise ValueError('Original SQLite durable usage catalog is incomplete')
    per_namespace = connection.execute('SELECT namespace, reservations, reserved_bytes, reserved_objects '
                                      'FROM main.actql_capacity_usage ORDER BY namespace').fetchall()
    expected = connection.execute('SELECT namespace, count(*), sum(reserved_bytes), sum(reserved_objects) '
                                  'FROM main.actql_capacity GROUP BY namespace ORDER BY namespace').fetchall()
    totals = connection.execute('SELECT singleton, reservations, records, payload_bytes '
                                'FROM main.actql_store_usage ORDER BY singleton').fetchall()
    if per_namespace != expected or len(totals) != 1 or totals[0][:2] != (1, len(reservations)):
        raise ValueError('Original SQLite durable usage differs from its physical reservations')
    retained = totals[0][2:]
    if retained != (None, None) and retained != (len(rows), sum(len(row[2]) for row in rows)):
        raise ValueError('Original SQLite durable usage differs from its retained rows')
    return rows, reservations, per_namespace, totals


def retained_rows_digest(rows):
    return hashlib.sha256(json.dumps([(generation, body.hex()) for generation, body in rows],
                                     separators=(',', ':')).encode()).hexdigest()


def select_query_payload(connection, query, row_limit):
    cursor = connection.execute(query['text'], query['bindings'])
    try:
        columns = [column[0] for column in cursor.description]
        rows = [dict(zip(columns, row, strict=True)) for row in cursor.fetchmany(row_limit + 1)]
        return result_payloads(rows)[0]
    finally:
        cursor.close()


def execute_sqlite_replay_event(connection, kind, parts, read_owner):
    if kind == 'begin':
        if read_owner is None:
            connection.execute('BEGIN IMMEDIATE')
        else:
            read_owner.begin_immediate()
    elif kind == 'commit':
        if read_owner is None:
            connection.execute('COMMIT')
        else:
            read_owner.commit()
    elif kind in ('begin-read', 'end-read'):
        if read_owner is None:
            raise ValueError('SQLite read replay requires the original physical owner on the replay connection')
        if kind == 'begin-read':
            read_owner.begin_read()
        else:
            read_owner.finish_read()
    elif kind == 'owned-read':
        from python_sqlite_owner_capture import replay_owned_read
        if read_owner is None:
            raise ValueError('SQLite read replay requires the original physical owner on the replay connection')
        replay_owned_read(read_owner, parts)
    elif kind == 'insert':
        connection.execute('INSERT INTO core_bytes VALUES (?, ?, ?)', parts)
    elif kind == 'update':
        key, generation, body = parts
        if connection.execute(
            'UPDATE core_bytes SET generation = ?, payload = ? WHERE key = ?', (generation, body, key),
        ).rowcount != 1:
            raise ValueError('Replayed mutation did not advance the original generation')
    elif kind == 'compare-replace':
        key, expected, generation, body = parts
        if connection.execute(
            'UPDATE main.core_bytes SET generation = ?, payload = ? WHERE generation = ? AND key = ?',
            (generation, body, expected, key),
        ).rowcount != 1:
            raise ValueError('Original generation or key changed before the replayed CAS')
    elif kind == 'reserve':
        connection.execute('INSERT INTO actql_capacity VALUES (?, ?, ?, ?)', parts)
    elif kind == 'release':
        if connection.execute('DELETE FROM actql_capacity WHERE namespace = ? AND reservation_key = ?',
                              parts).rowcount != 1:
            raise ValueError('Replayed release did not find the original reservation')
    elif kind == 'physical-capacity':
        sql, bindings = parts
        if connection.execute(sql, bindings).rowcount != 1:
            raise ValueError('Original capacity write did not match its physical row')
    else:
        raise ValueError('Unsupported SQLite replay action')


FRESH_INVENTORY_SQL = '''SELECT CASE WHEN length(CAST(key AS BLOB)) <= 4096 THEN key ELSE NULL END,
    generation, CASE WHEN length(payload) <= ? THEN payload ELSE NULL END, typeof(payload), length(payload)
    FROM main.core_bytes WHERE key >= ? AND key < ? ORDER BY key COLLATE BINARY LIMIT ?'''
FRESH_INVENTORIES = {ADOPTION_PREFIX: 'client_local_adoption', SETTINGS_PREFIX: 'client_local_settings'}


def fresh_inventory_selector(event):
    if (len(event) != 6 or event[0] != 'owned-read' or event[1] not in ('read', 'write')
            or event[2] != 'scan_range' or event[4]['exact']):
        return None
    lower, upper, max_bytes = event[3]
    for prefix in FRESH_INVENTORIES:
        if lower.startswith(prefix) and upper == namespace_upper(prefix):
            return event[1], prefix, max_bytes
    return None


def fresh_inventory_binding(events):
    from python_sqlite_owner_capture import _physical_read_digest

    if not 2 <= len(events) <= 10:
        return None
    selector = fresh_inventory_selector(events[0])
    if selector is None or any(fresh_inventory_selector(event) != selector for event in events):
        return None
    _, prefix, max_bytes = selector
    lower_keys = tuple(event[3][0] for event in events)
    expected = tuple(event[-1] for event in events)
    absent = _physical_read_digest(None)
    if (lower_keys[0] != prefix or tuple(sorted(set(lower_keys))) != lower_keys
            or not events[0][4]['inclusive'] or any(event[4]['inclusive'] for event in events[1:])
            or absent in expected[:-1] or expected[-1] != absent):
        return None
    return (max_bytes, prefix, namespace_upper(prefix), len(events)), lower_keys[1:], expected


def prepare_fresh_inventory_batches(events, batches):
    prepared = {}
    end = 0
    for start, count in batches:
        if type(start) is not int or type(count) is not int or start < end or not 2 <= count <= 10:
            raise ValueError('Invalid original SQLite inventory batch position')
        end = start + count
        binding = fresh_inventory_binding(events[start:end])
        if end > len(events) or binding is None:
            raise ValueError('Incomplete original SQLite inventory batch')
        prepared[start] = binding
    return prepared


def execute_fresh_inventory(connection, binding):
    from python_sqlite_owner_capture import _physical_read_digest

    if not connection.in_transaction:
        raise ValueError('Original SQLite inventory escaped its transaction')
    arguments, keys, expected = binding
    cursor = connection.execute(FRESH_INVENTORY_SQL, arguments)
    try:
        rows = cursor.fetchall()
    finally:
        cursor.close()
    if (tuple(row[0] for row in rows) != keys
            or tuple(map(_physical_read_digest, (*rows, None))) != expected):
        raise ValueError('Original SQLite inventory changed its members, row bytes or trailing absence')


def plan_current_read_batches(program, inventory_batches, authority_boundaries, *, before_commit):
    """Select complete Host-only snapshots before the first payload write."""
    from python_sqlite_owner_capture import _physical_read_digest

    plans = {}
    start = None
    commits = 0
    allowed = {'scan_range', 'first_metadata_fence_difference'}
    for index, event in enumerate(program):
        kind, *parts = event
        if kind == 'commit':
            commits += 1
        elif kind == 'begin-read' and commits == before_commit:
            start = index + 1
        elif kind == 'end-read' and start is not None:
            first, start = start, None
            if not any(first <= cut < index for cut in authority_boundaries):
                bindings = []
                fence = None
                cursor = first
                while cursor < index:
                    item = program[cursor]
                    if len(item) != 6 or item[:2] != ['owned-read', 'read'] or item[2] not in allowed:
                        break
                    if cursor in inventory_batches:
                        inventory = inventory_batches[cursor]
                        bindings.append(inventory)
                        cursor += len(inventory[2])
                    elif (fence is None and item[2] == 'first_metadata_fence_difference'
                          and item[-1] == _physical_read_digest(None)):
                        fence = item[3]
                        cursor += 1
                    else:
                        break
                if (cursor == index and fence is not None and len(bindings) == 2
                        and {item[0][1] for item in bindings} == set(FRESH_INVENTORIES)):
                    plans[first] = index, bindings, fence
    return plans


def execute_current_read_batch(connection, bindings, fence):
    """Observe both bounded inventories and the exact metadata in one SELECT."""
    from actql_sdk._local_storage_physical import _METADATA_FENCE_SQL
    from python_sqlite_owner_capture import _physical_read_digest

    if not connection.in_transaction:
        raise ValueError('Original SQLite Host checks escaped their read transaction')
    members, limit = fence
    fence_sql = _METADATA_FENCE_SQL[len(members) - 1]
    sql = f"""SELECT * FROM (
        SELECT 0 AS role, * FROM ({FRESH_INVENTORY_SQL})
        UNION ALL
        SELECT 1 AS role, * FROM ({FRESH_INVENTORY_SQL})
        UNION ALL
        SELECT 2 AS role, difference, NULL, NULL, NULL, NULL FROM ({fence_sql})
    ) ORDER BY 1, 2 COLLATE BINARY"""
    first, second = bindings
    with closing(connection.execute(sql, (*first[0], *second[0],
                                *(value for member in members for value in member), limit))) as cursor:
        observed = cursor.fetchall()
    for index, (_, keys, expected) in enumerate(bindings):
        rows = [tuple(row[1:]) for row in observed if row[0] == index]
        if (tuple(row[0] for row in rows) != keys
                or tuple(map(_physical_read_digest, (*rows, None))) != expected):
            raise ValueError('Original SQLite current inventory changed its members or row bytes')
    if any(row[0] == 2 for row in observed):
        raise ValueError('Original SQLite current metadata fence changed')


def execute_fresh_replay(connection, directory, events, original, expected_delivery, *, position=None, read_owner=None,
                         replay_event=execute_sqlite_replay_event, materialize=materialize_original_result,
                         inventory_batches=None, before_saved_read=None, current_read_batches=None,
                         check_current_read_files=None, before_events=None):
    if read_owner is not None and read_owner._connection is not connection:
        raise ValueError('SQLite read replay requires the original physical owner on the replay connection')
    root = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
    payload = None
    try:
        batch_end = 0
        for index, (kind, *parts) in enumerate(events):
            if before_events and index in before_events:
                before_events[index](index)
            if index < batch_end:
                continue
            if current_read_batches and index in current_read_batches:
                batch_end, bindings, fence = current_read_batches[index]
                check_current_read_files(connection)
                execute_current_read_batch(connection, bindings, fence)
                check_current_read_files(connection, completed=True)
                continue
            if inventory_batches and index in inventory_batches:
                binding = inventory_batches[index]
                execute_fresh_inventory(connection, binding)
                batch_end = index + len(binding[2])
                continue
            if kind in ('file', 'physical-file-owner'):
                operation, = parts
                if (before_saved_read is not None and kind == 'physical-file-owner'
                        and operation['action'] == 'pread' and operation.get('site') == 'read_original'):
                    before_saved_read()
                if payload is None:
                    replay = PhysicalFileOwnerReplay if kind == 'physical-file-owner' else PayloadReplay
                    payload = replay(root, original, expected_delivery, position=position, materialize=materialize)
                payload.apply(operation)
            else:
                replay_event(connection, kind, parts, read_owner)
        if (connection.in_transaction or payload is None or payload.descriptors
                or payload.reopened_sha is None or payload.delivered_sha is None):
            raise ValueError('Fresh replay did not commit, reopen, deliver and close')
        return payload.reopened_sha, payload.delivered_sha
    finally:
        if payload is not None:
            payload.close()
        os.close(root)


def prepare_replay(program, fresh, original, *, retained_delivery=False):
    if any(not isinstance(event, list) or not event for event in program):
        raise ValueError('Invalid fresh replay event')
    operations = [event[1] for event in program if event[0] == 'file']
    file_owner = fresh.get('fileOwnerTape')
    if retained_delivery:
        if (file_owner != PHYSICAL_FILE_OWNER_TAPE or fresh['issuance'] or fresh['publication']
                or not operations or any(op['action'] not in ('pread', 'close') for op in operations)):
            raise ValueError('Retained delivery replay contains fresh publication work')
    elif file_owner is None:
        require_payload_operations(operations, len(original))
    elif file_owner == PHYSICAL_FILE_OWNER_TAPE:
        require_physical_file_owner_operations(operations, len(original), fresh)
    else:
        raise ValueError('Unregistered physical file owner tape')
    if operations != fresh['payloadOperations']:
        raise ValueError('Replayed payload operations differ from the observation')
    delivery_start = len(fresh['issuance']) + len(fresh['publication'])
    terminal_start = delivery_start + len(fresh['delivery']) - 1
    expected_groups = [group for phase in ('issuance', 'publication', 'delivery') for group in fresh[phase]]
    events = []
    in_group = False
    in_read = False
    owned_read_tape = fresh.get('ownedReadTape')
    if owned_read_tape is not None:
        from python_sqlite_owner_capture import OWNED_READ_TAPE, validate_owned_read
        if owned_read_tape != OWNED_READ_TAPE or file_owner != PHYSICAL_FILE_OWNER_TAPE:
            raise ValueError('Unregistered physical SQLite owner read tape')
        calls_by_scope = Counter(event[1] for event in program
                                 if event[0] == 'owned-read' and len(event) == 6 and type(event[1]) is str)
        opens = sum(event[0] == 'begin-read' for event in program)
        if (not calls_by_scope or dict(calls_by_scope) != fresh.get('ownedReadCallsByScope')
                or opens == 0 or type(fresh.get('ownedReadTransactions')) is not int
                or opens != fresh['ownedReadTransactions']):
            raise ValueError('Physical SQLite owner read census differs from the original position')
    groups, count = [], 0
    roles = Counter()
    for kind, *parts in program:
        if kind == 'begin':
            if in_group or in_read or parts:
                raise ValueError('Unexpected fresh replay BEGIN')
            in_group = True
        elif kind == 'commit':
            if not in_group or not count or parts:
                raise ValueError('Unexpected fresh replay COMMIT')
            if file_owner is not None and (len(groups) >= len(expected_groups) or dict(roles) != expected_groups[len(groups)]):
                raise ValueError('Replay SQLite write roles differ from the original committed group')
            groups.append(count)
            roles.clear()
            in_group, count = False, 0
        elif kind == 'begin-read':
            if owned_read_tape is None or in_group or in_read or parts:
                raise ValueError('Unexpected original SQLite read BEGIN')
            in_read = True
        elif kind == 'end-read':
            if not in_read or parts:
                raise ValueError('Unexpected original SQLite read ROLLBACK')
            in_read = False
        elif kind == 'owned-read':
            if owned_read_tape is None:
                raise ValueError('Unregistered physical SQLite owner read event')
            scope = 'write' if in_group else 'read' if in_read else 'outside'
            parts = validate_owned_read(parts, scope)
        elif kind in ('insert', 'update'):
            key, generation, body_hex = parts
            if (not in_group or type(key) is not str or not key or type(generation) is not int
                    or (kind == 'insert' and generation != 0) or (kind == 'update' and generation < 1)):
                raise ValueError('Unsupported fresh replay mutation')
            if file_owner is not None:
                if kind != 'insert':
                    raise ValueError('Physical SQLite owner replacement requires the original generation predicate')
                roles[original_sqlite_record_role(key)] += 1
            parts = [key, generation, bytes.fromhex(body_hex)]
            count += 1
        elif kind == 'compare-replace':
            key, expected, generation, body_hex = parts
            if (not in_group or type(key) is not str or not key or type(expected) is not int
                    or type(generation) is not int or not 0 <= expected < generation <= 2**63 - 1
                    or generation != expected + 1):
                raise ValueError('Unsupported fresh replay CAS')
            if file_owner is not None:
                roles[original_sqlite_record_role(key)] += 1
            parts = [key, expected, generation, bytes.fromhex(body_hex)]
            count += 1
        elif kind in ('reserve', 'release'):
            if (not in_group or len(parts) != (4 if kind == 'reserve' else 2)
                    or any(type(value) is not str or not value for value in parts[:2])
                    or any(type(value) is not int or value < 0 for value in parts[2:])):
                raise ValueError('Unsupported fresh replay capacity reservation')
            if file_owner is not None:
                raise ValueError('Physical SQLite owner capacity replay requires original typed bindings')
            count += 1
        elif kind == 'file' and len(parts) == 1:
            operation = parts[0]
            if file_owner is not None:
                if in_group or operation['afterCommits'] != len(groups):
                    raise ValueError('Physical file owner event does not match its original committed position')
                kind = 'physical-file-owner'
            action, stream = operation['action'], operation.get('stream')
            if action == 'pread' and stream == 'reader-2' and (in_group or len(groups) != delivery_start):
                raise ValueError('Retained payload verification did not precede delivery admission')
            if action == 'pread' and stream == 'reader-3' and (in_group or len(groups) != terminal_start):
                raise ValueError('Original output was not materialized between delivery admission and terminal retention')
            if action == 'close' and stream in ('reader-2', 'reader-3') and (in_group or len(groups) <= terminal_start):
                raise ValueError('Delivery readers closed before terminal retention')
        else:
            sql = prepare_physical_capacity_write(kind, parts)
            if not in_group or sql is None:
                raise ValueError('Unsupported fresh replay event')
            if file_owner is not None:
                roles[physical_capacity_write_role(kind)] += 1
            kind, parts = 'physical-capacity', [sql, parts]
            count += 1
        events.append([kind, *parts])
    if in_group or in_read or groups != [sum(group.values()) for group in expected_groups]:
        raise ValueError('Replayed fresh transactions differ from the observed work')
    return events, groups


def durable_state_digest(connection):
    encoded = json.dumps(durable_state(connection), default=lambda blob: {'blob': blob.hex()},
                         separators=(',', ':')).encode()
    return hashlib.sha256(encoded).hexdigest()


def verify_growing_replay(connection, directory, positions, case, *, read_owner=None, observe_statements=False):
    """Check the exact untimed SQLite transitions of one growing control.

    Only an original capture can supply the expected before and after digests.
    Readback uses the same replay connection and directory across positions.
    This intentionally does not collect latency or confer release eligibility.
    """
    expected_payload, expected_delivery = result_payloads(case['expected'])
    previous = durable_state_digest(connection)
    verified = []
    for iteration, position in enumerate(positions):
        original_statements = position['work'].get('readStatementCensus')
        if original_statements is not None or observe_statements:
            from python_sqlite_owner_capture import read_statements
            if read_owner is None:
                raise ValueError('The original SQLite statement census requires the same tracked owner')
            census = read_statements(connection)
        else:
            census = nullcontext()
        if type(position['iteration']) is not int or position['iteration'] != iteration or position['beforeSha256'] != previous:
            raise ValueError('Growing SQLite control skipped or changed its preceding state')
        if connection.in_transaction:
            raise ValueError('Growing SQLite control has an unfinished transaction')
        program, groups = prepare_replay(position['program'], position['work'], expected_payload)
        inventories = prepare_fresh_inventory_batches(program, position.get('inventoryBatches', ()))
        materialized = select_query_payload(connection, case['sqlite'], len(case['expected']))
        if materialized != expected_payload:
            raise ValueError('Growing SQLite control did not materialize the original typed Result')
        with census as read_observation:
            reopened, delivered = execute_fresh_replay(connection, directory, program, materialized,
                                                       expected_delivery, position=iteration, read_owner=read_owner,
                                                       inventory_batches=inventories)
        if read_observation is not None:
            replayed_statements = read_observation.facts()
            if original_statements is not None and replayed_statements != original_statements:
                missing = Counter(original_statements['countsByTemplateSha256']) - Counter(
                    replayed_statements['countsByTemplateSha256'])
                extra = Counter(replayed_statements['countsByTemplateSha256']) - Counter(
                    original_statements['countsByTemplateSha256'])
                raise ValueError('Replayed result-bearing SQLite statements differ from the original position '
                                 f'(missing template counts {dict(missing)}, extra template counts {dict(extra)})')
        current = durable_state_digest(connection)
        if current != position['afterSha256'] or current == previous:
            raise ValueError('Growing SQLite control differs from the original committed position')
        result = dict(iteration=iteration, beforeSha256=previous, afterSha256=current,
                      durableWritesByGroup=groups, reopenedSha256=reopened, deliveredSha256=delivered)
        if read_observation is not None:
            result['readStatementCensus'] = replayed_statements
        if position['work'].get('ownedReadTape') is not None:
            read_events = Counter(event[1] for event in program if event[0] == 'owned-read')
            result['ownedReadCallsByScope'] = dict(read_events)
            result['ownedReadTransactions'] = sum(event[0] == 'begin-read' for event in program)
        verified.append(result)
        previous = current
    if not verified:
        raise ValueError('Expected at least one original SQLite control position')
    return verified


def snapshot_state_digest(path):
    if any(Path(str(path) + suffix).exists() for suffix in ('-wal', '-shm', '-journal')):
        raise ValueError('Growing SQLite control requires a closed original snapshot')
    with closing(sqlite3.connect(path.resolve().as_uri() + '?mode=ro&immutable=1', uri=True)) as snapshot:
        return durable_state_digest(snapshot)


def growing_replay_receipt(args, observation, observation_sha, index, case, originals):
    if index.get('kind') != 'ordinary-python-sqlite-growing-program/1':
        raise ValueError('Unrecognized growing SQLite replay program')
    entries = index.get('positions')
    if not isinstance(entries, list) or not entries:
        raise ValueError('Growing SQLite control has no original positions')
    initial, final = snapshot_state_digest(args.initial), snapshot_state_digest(args.delivered)

    def positions():
        for iteration, entry in enumerate(entries):
            if not isinstance(entry, dict) or type(entry.get('iteration')) is not int or entry['iteration'] != iteration:
                raise ValueError('Growing SQLite replay index skipped or reordered a position')
            path = args.program.with_name(f'position-{iteration:06d}.json')
            if path.is_symlink() or not path.is_file() or path.stat().st_size > 2 * 1024 * 1024:
                raise ValueError('Missing or oversized original SQLite position program')
            raw = path.read_bytes()
            if hashlib.sha256(raw).hexdigest() != entry.get('programSha256'):
                raise ValueError('Original SQLite position program digest changed')
            yield {**entry, 'program': json.loads(raw)}

    args.output.mkdir(mode=0o700)
    if args.output.stat().st_dev != args.payload.stat().st_dev:
        raise ValueError('Growing SQLite replay must use the observed filesystem')
    with tempfile.TemporaryDirectory(prefix='growing-', dir=args.output) as directory:
        copy = Path(directory) / 'fresh.sqlite3'
        shutil.copyfile(args.initial, copy)
        if digest(copy) != originals[args.initial]:
            raise ValueError('Growing SQLite replay copied a different initial snapshot')
        connection, settings = open_under_observed_settings(copy, observation, readonly=False)
        with closing(connection):
            verified = verify_growing_replay(connection, directory, positions(), case)
        if verified[0]['beforeSha256'] != initial or verified[-1]['afterSha256'] != final:
            raise ValueError('Growing SQLite replay does not match the original snapshot endpoints')
        if snapshot_state_digest(copy) != final:
            raise ValueError('Growing SQLite replay changed after first close')
    if any(digest(path) != expected for path, expected in originals.items()):
        raise ValueError('Original work changed during the growing SQLite replay')
    return dict(kind='ordinary-python-sqlite-growing-replay-verification', sourceSha=args.source,
                operation=observation['freshOperation'], platform=observation['platform'],
                cohortSha256=observation['cohortSha256'], observationSha256=observation_sha,
                settings=settings, connectionConditions=observation['connectionConditions'],
                sqliteVersion=sqlite3.sqlite_version, originalDatabaseSha256=observation['databaseSha256'],
                initialDatabaseSha256=originals[args.initial], deliveredDatabaseSha256=originals[args.delivered],
                replaySha256=originals[args.program], verifiedPositions=verified, closed=True,
                acceptanceEligible=False)


def measure(args):
    if sys.getprofile() is not None or sys.gettrace() is not None:
        raise ValueError('Fresh replay timing requires an uninstrumented process')
    manifest_bytes = args.manifest.read_bytes()
    manifest = json.loads(manifest_bytes)
    cohort = hashlib.sha256(manifest_bytes).hexdigest()
    target = {('linux', 'x86_64'): 'linux-x64', ('darwin', 'arm64'): 'darwin-arm64'}.get(
        (sys.platform, platform.machine()))
    if target is None or (manifest['source_sha'], manifest['platform']) != (args.source, target):
        raise ValueError('Select the matching ordinary wheel cohort')
    observation, observation_sha = bind_public_observation(
        args.observation, source=args.source, target=target, cohort=cohort,
        reference=args.reference, database=args.database)
    fresh = observation['freshRun']
    operation = observation['freshOperation']
    cases = json.loads((Path(__file__).parent / 'fixtures/python-ordinary-operation-cases.json').read_bytes())
    if operation not in ('warm-select', *cases['queries']):
        raise ValueError('Unregistered fresh Run control operation')
    case = cases['seed'] if operation == 'warm-select' else cases['queries'][operation]
    query_control = case['sqlite']
    expected_payload, expected_delivery = result_payloads(case['expected'])
    reference = json.loads(args.reference.read_bytes())['run']
    warm_start = fresh['warmStart']
    seed_reference = warm_start['seedRun']
    if (warm_start['newRun'] != reference or seed_reference == reference
            or any(seed_reference[field] != reference[field] for field in ('namespaceId', 'authorityScopeCid'))):
        raise ValueError('Warm replay requires a distinct new Run under the original seed authority')
    originals = {args.payload: observation['payloadSha256'], args.initial: fresh['initialDatabaseSha256'],
                 args.delivered: fresh['deliveredDatabaseSha256'], args.program: fresh['replaySha256'],
                 args.database: observation['databaseSha256']}
    if any(path.is_symlink() or not path.is_file() or digest(path) != expected for path, expected in originals.items()):
        raise ValueError('Original database, replay program or payload differs from the observed input')
    with args.payload.open('rb') as payload:
        original = payload.read(len(expected_payload) + 1)
    if original != expected_payload or fresh['deliveredSha256'] != hashlib.sha256(expected_delivery).hexdigest():
        raise ValueError('Unexpected original Result payload')
    if args.program.stat().st_size > 2 * 1024 * 1024:
        raise ValueError('Fresh replay program exceeds its bound')
    program = json.loads(args.program.read_bytes())
    if isinstance(program, dict):
        return growing_replay_receipt(args, observation, observation_sha, program, case, originals)
    events, write_groups = prepare_replay(program, fresh, original)
    with closing(sqlite3.connect(args.initial.resolve().as_uri() + '?mode=ro', uri=True)) as initial:
        seed_selected = select_originals(initial, seed_reference)
        seed_before = read_completed_result_originals(initial, seed_selected, seed_reference)
    seed_digest = retained_rows_digest(seed_before)
    with closing(sqlite3.connect(args.delivered.resolve().as_uri() + '?mode=ro', uri=True)) as donor:
        selected = select_originals(donor, reference, original_runs=2)
        if read_completed_result_originals(donor, seed_selected, seed_reference) != seed_before:
            raise ValueError('The public sample changed the completed seed')
        expected_state = durable_state(donor)

    args.output.mkdir(mode=0o700)
    if args.output.stat().st_dev != args.payload.stat().st_dev:
        raise ValueError('Fresh replay must use the observed filesystem')
    samples = []
    for index in range(100):
        with tempfile.TemporaryDirectory(prefix='fresh-', dir=args.output) as directory:
            copy = Path(directory) / 'fresh.sqlite3'
            shutil.copyfile(args.initial, copy)
            if digest(copy) != fresh['initialDatabaseSha256']:
                raise ValueError('Initial SQLite database changed during copy')
            connection, settings = open_under_observed_settings(copy, observation, readonly=False)
            try:
                before = resource.getrusage(resource.RUSAGE_SELF)
                started = time.perf_counter_ns()
                # Materialize the fixed SQL case once. Replay publishes those bytes.
                materialized = select_query_payload(connection, query_control, len(case['expected']))
                if materialized != original:
                    raise ValueError('SQLite query control did not produce the original typed rows')
                reopened, delivered = execute_fresh_replay(connection, directory, events, materialized, expected_delivery)
                elapsed = time.perf_counter_ns() - started
                after = resource.getrusage(resource.RUSAGE_SELF)
            finally:
                connection.close()
            # Verify the committed state after closing the sample. The public
            # warm query retains its open Host and does not reopen the database.
            reader, _ = open_under_observed_settings(copy, observation, readonly=True)
            try:
                read_completed_result_originals(reader, selected, reference)
                seed_after = read_completed_result_originals(reader, seed_selected, seed_reference)
                if seed_after != seed_before or durable_state(reader) != expected_state:
                    raise ValueError('Replayed delivery does not match the closed observed records and reservations')
            finally:
                reader.close()
        samples.append(dict(iteration=index, wallNs=elapsed, materializedSha256=hashlib.sha256(materialized).hexdigest(),
                            reopenedSha256=reopened, deliveredSha256=delivered,
                            retainedSeedSha256=retained_rows_digest(seed_after),
                            cpuUserUs=round((after.ru_utime - before.ru_utime) * 1e6),
                            cpuSystemUs=round((after.ru_stime - before.ru_stime) * 1e6)))
    if any(digest(path) != expected for path, expected in originals.items()):
        raise ValueError('Original work changed during the fresh replay')
    return dict(kind='ordinary-python-sqlite-fresh-run-control', sourceSha=args.source, operation=operation,
                platform=target, cohortSha256=cohort, observationSha256=observation_sha,
                environment=observation['environment'], sqliteBinding=observation['sqliteBinding'],
                connectionConditions=observation['connectionConditions'],
                sqliteVersion=observation['sqliteVersion'], settings=settings,
                originalDatabaseSha256=observation['databaseSha256'], originalReferenceSha256=observation['referenceSha256'],
                originalPayloadSha256=observation['payloadSha256'], initialDatabaseSha256=fresh['initialDatabaseSha256'],
                deliveredDatabaseSha256=fresh['deliveredDatabaseSha256'], replaySha256=fresh['replaySha256'],
                durableWritesByGroup=write_groups, operations=fresh['payloadOperations'], queryControl=query_control,
                warmStart=dict(**warm_start, originalRunsBefore=1, originalRunsAfter=2, retainedSeedSha256=seed_digest),
                closed=True, profiled=False, acceptanceEligible=False, samples=samples)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True)
    for name in ('manifest', 'reference', 'database', 'payload', 'output', 'observation', 'initial', 'delivered', 'program'):
        parser.add_argument('--' + name, required=True, type=Path)
    args = parser.parse_args()
    result = measure(args)
    with (args.output / 'receipt.json').open('x') as file:
        json.dump(result, file, indent=2)
        file.write('\n')
