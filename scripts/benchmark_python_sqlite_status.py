"""Measure indexed original-status reads using the Python wheel's SQLite binding.

This control measures target, task, cancellation and SQLite Host custody in
one snapshot and materializes the saved status. Current files, Account and
policy decisions are separate work.
"""
import argparse
from contextlib import contextmanager
import hashlib
import json
import math
from pathlib import Path
import platform
import re
import resource
import shutil
import sqlite3
import statistics
import sys
import time
from unittest.mock import patch

from benchmark_python_fresh_payload import observe_payload_io


SQLITE_DURABLE_WORK = json.loads(
    (Path(__file__).parent / 'fixtures/python-ordinary-operation-cases.json').read_bytes()
)['sqliteDurableWork']


# Exact writes owned by the physical SQLite capacity implementation. The
# command tape carries typed bindings, never executable SQL from a receipt.
_SQLITE_CAPACITY_WRITES = {
    'capacity-create': ('physical_capacity_reservation',
        'INSERT INTO main.actql_capacity VALUES (?, ?, ?, ?)', (str, str, int, int)),
    'capacity-remove': ('physical_capacity_reservation',
        'DELETE FROM main.actql_capacity WHERE namespace = ? AND reservation_key = ? '
        'AND reserved_bytes = ? AND reserved_objects = ?', (str, str, int, int)),
    'capacity-charge': ('physical_capacity_reservation',
        'UPDATE main.actql_capacity SET reserved_bytes = ?, reserved_objects = ? WHERE namespace = ? '
        'AND reservation_key = ? AND reserved_bytes = ? AND reserved_objects = ?',
        (int, int, str, str, int, int)),
    'capacity-usage-create': ('physical_capacity_namespace_usage',
        'INSERT INTO main.actql_capacity_usage VALUES (?, ?, ?, ?)', (str, int, int, int)),
    'capacity-usage-update': ('physical_capacity_namespace_usage',
        'UPDATE main.actql_capacity_usage SET reservations = ?, reserved_bytes = ?, reserved_objects = ? '
        'WHERE namespace = ?', (int, int, int, str)),
    'capacity-usage-remove': ('physical_capacity_namespace_usage',
        'DELETE FROM main.actql_capacity_usage WHERE namespace = ?', (str,)),
    'store-reservations-update': ('physical_capacity_store_usage',
        'UPDATE main.actql_store_usage SET reservations = ? WHERE singleton = 1', (int,)),
    'store-retained-update': ('physical_capacity_store_usage',
        'UPDATE main.actql_store_usage SET records = ?, payload_bytes = ? WHERE singleton = 1', (int, int)),
}


def _capacity_shape(sql, fields):
    literals = (r'\s+'.join(map(re.escape, part.split(' '))) for part in sql.split('?'))
    shapes = (r"'((?:[^']|'')*)'" if field is str else r'([0-9]+)' for field in fields)
    pattern = next(literals)
    for value, literal in zip(shapes, literals, strict=True):
        pattern += value + literal
    return re.compile(pattern, re.IGNORECASE)


_CAPACITY_SHAPES = {name: _capacity_shape(sql, fields)
                    for name, (_, sql, fields) in _SQLITE_CAPACITY_WRITES.items()}


def decode_physical_capacity_write(statement):
    for kind, shape in _CAPACITY_SHAPES.items():
        found = shape.fullmatch(statement)
        if found is None:
            continue
        role, _, fields = _SQLITE_CAPACITY_WRITES[kind]
        bindings = [int(value) if field is int else value.replace("''", "'")
                    for field, value in zip(fields, found.groups(), strict=True)]
        prepare_physical_capacity_write(kind, bindings)
        return role, [kind, *bindings]
    return None


_CAPACITY_TEMPLATES = {sql: kind for kind, (_, sql, _) in _SQLITE_CAPACITY_WRITES.items()}
_ORIGINAL_NAMESPACE = re.compile(r'namespace:[0-9]+:([a-z0-9_]+):.+\Z', re.DOTALL)


def original_sqlite_record_role(key):
    if key == 'submission-epoch-authority':
        return key
    match = _ORIGINAL_NAMESPACE.fullmatch(key)
    if match is None:
        raise ValueError('Write is outside the original SQLite namespace')
    return match[1]


def physical_capacity_write_role(kind):
    return _SQLITE_CAPACITY_WRITES[kind][0]


def project_physical_capacity_write(sql, bindings):
    kind = _CAPACITY_TEMPLATES.get(sql)
    if kind is None:
        return None
    prepare_physical_capacity_write(kind, bindings)
    role, _, _ = _SQLITE_CAPACITY_WRITES[kind]
    return role, [kind, *bindings]


def prepare_physical_capacity_write(kind, bindings):
    selected = _SQLITE_CAPACITY_WRITES.get(kind)
    if selected is None:
        return None
    _, sql, fields = selected
    if len(bindings) != len(fields):
        raise ValueError('Invalid physical SQLite capacity binding count')
    for value, field in zip(bindings, fields, strict=True):
        if type(value) is not field or (not value if field is str else not 0 <= value <= 2**63 - 1):
            raise ValueError('Invalid physical SQLite capacity binding')
    return sql


ROLES = ('target-locator', 'target-original-run', 'target-publication-index',
         'target-committed-receipt')
STATUS_ROLES = ('target-locator', 'target-submission', 'target-original-run')
TASK_SLOTS = tuple(f'task-{index}' for index in range(4))
SETTINGS = ('journal_mode', 'synchronous', 'fullfsync', 'checkpoint_fullfsync',
            'temp_store', 'cache_size', 'mmap_size', 'page_size', 'busy_timeout',
            'foreign_keys', 'encoding')
READ = 'SELECT generation, payload FROM core_bytes WHERE key = ?'
STATUS_LOOKUP = ('SELECT CASE WHEN length(CAST(key AS BLOB)) <= 4096 THEN key ELSE NULL END, generation, '
                 'CASE WHEN length(payload) <= ? THEN payload ELSE NULL END, typeof(payload), length(payload) '
                 'FROM core_bytes WHERE key {relation} ? AND key < ? ORDER BY key COLLATE BINARY LIMIT 1')
STATUS_READ = STATUS_LOOKUP.format(relation='=')
STATUS_POINT = ('SELECT generation, CASE WHEN length(payload) <= ? THEN payload ELSE NULL END, '
                'typeof(payload), length(payload) FROM core_bytes WHERE key = ?')


@contextmanager
def observe_original_sql(connection, observe):
    """Observe the installed SQLite trace without changing its registration."""
    from actql_sdk._local_storage_physical import _TrackedSQLiteConnection

    if (type(connection) is not _TrackedSQLiteConnection or connection._user_trace is not None
            or not connection._closed_eligible() or sys.gettrace() is not None or sys.getprofile() is not None):
        raise ValueError('Expected the installed SQLite owner without an external trace')
    monitoring = sys.monitoring  # The release diagnostics use CPython 3.12.
    tool, event = monitoring.PROFILER_ID, monitoring.events.PY_RETURN
    tracer = _TrackedSQLiteConnection._trace_transaction.__code__
    failure = None
    statements = 0

    def clock():
        return dict(transactionEpoch=connection._transaction_epoch, outerTransactionEpoch=connection._outer_transaction_epoch,
                    statementEpoch=connection._closed_statement_epoch, totalChanges=connection.total_changes)

    receipt = dict(mode='installed-sqlite-owner-return', before=clock())

    def statement_returned(code, _offset, _result):
        nonlocal failure, statements
        if failure is not None:
            return
        try:
            frame = sys._getframe(1)
            if code is not tracer or frame.f_code is not tracer:
                raise ValueError('Foreign SQLite owner statement observation')
            arguments = frame.f_locals
            if arguments.get('self') is connection:
                statements += 1
                observe(arguments['statement'])
        except Exception as error:
            # SQLite normally swallows a trace callback's exception. Preserve
            # the original SQL result and refuse the diagnostic afterwards.
            failure = error

    if monitoring.get_tool(tool) is not None:
        raise ValueError('Original SQLite observation monitor is occupied')
    monitoring.use_tool_id(tool, 'actql-original-sqlite-owner')
    try:
        monitoring.register_callback(tool, event, statement_returned)
        monitoring.set_local_events(tool, tracer, event)
        yield receipt
    finally:
        monitoring.set_local_events(tool, tracer, monitoring.events.NO_EVENTS)
        monitoring.register_callback(tool, event, None)
        monitoring.free_tool_id(tool)
    if failure is not None:
        raise failure
    if connection._user_trace is not None or not connection._closed_eligible():
        raise ValueError('Original SQLite trace ownership changed during observation')
    receipt.update(after=clock(), statements=statements)


def namespace_prefix(namespace):
    return f'namespace:{len(namespace)}:{namespace}:'


def delivery_population(connection):
    roles = {'clockRecords': 'client_local_read_evidence', 'attemptLocators': 'delivery_attempt',
             'terminalHeads': 'delivery_record_head'}
    population = {}
    for role, namespace in roles.items():
        prefix = namespace_prefix(namespace)
        population[role], = connection.execute('SELECT count(*) FROM core_bytes WHERE key >= ? AND key < ?',
                                               (prefix, prefix[:-1] + ';')).fetchone()
    return population


CUSTODY_PREFIX = namespace_prefix('client_cancel_custody')
CANCELLATION_MARKER = CUSTODY_PREFIX + 'issued'
ADOPTION_PREFIX = namespace_prefix('client_local_adoption')
SETTINGS_PREFIX = namespace_prefix('client_local_settings')
EPOCH_KEY = 'submission-epoch-authority'
CANCELLATION_READS = {
    'issued-point': ('=', CANCELLATION_MARKER),
    'custody-first': ('>=', CUSTODY_PREFIX),
    'custody-end': ('>', CANCELLATION_MARKER),
    'operations-empty': ('>=', namespace_prefix('client_cancellations')),
    'originals-empty': ('>=', namespace_prefix('client_cancel_originals')),
}


def sql_text_operand(name):
    return rf"(?:'(?P<{name}>(?:[^']|'')*)'|CAST\(X'(?P<{name}_hex>[0-9a-f]*)' AS TEXT\))"


STATUS_TRACE = re.compile(
    r'SELECT CASE WHEN length\(CAST\(key AS BLOB\)\) <= 4096 THEN key ELSE NULL END, generation, '
    r'CASE WHEN length\(payload\) <= (?P<limit>\d+) THEN payload ELSE NULL END, typeof\(payload\), length\(payload\) '
    r'FROM core_bytes WHERE key (?P<relation>>=|>|=) ' + sql_text_operand('key') + r' AND key < ' + sql_text_operand('upper') +
    r' ORDER BY key COLLATE BINARY LIMIT 1', re.I)
POINT_TRACE = re.compile(
    r'SELECT generation, CASE WHEN length\(payload\) <= (?P<limit>\d+) THEN payload ELSE NULL END, '
    r'typeof\(payload\), length\(payload\) FROM core_bytes WHERE key = ' + sql_text_operand('key'), re.I)


def traced_sql_text(statement, name):
    encoded = statement[name + '_hex']
    return statement[name].replace("''", "'") if encoded is None else bytes.fromhex(encoded).decode('utf-8')


def namespace_upper(key):
    return ':'.join(key.split(':', 3)[:3]) + ';'


def current_inventory(fences):
    keys = list(fences)
    adoption = [key for key in keys if key.startswith(ADOPTION_PREFIX)]
    settings = sorted(key for key in keys if key.startswith(SETTINGS_PREFIX))
    if (len(keys) != len(set(keys)) or len(keys) != len(adoption) + len(settings) + 1 or EPOCH_KEY not in keys
            or adoption != [ADOPTION_PREFIX + 'adoption'] or not 1 <= len(settings) <= 9
            or SETTINGS_PREFIX + 'manifest' not in settings
            or any(key != SETTINGS_PREFIX + 'manifest' and not key.startswith(SETTINGS_PREFIX + 'file:')
                   for key in settings)):
        raise ValueError('Invalid original physical Host fence membership')
    return {ADOPTION_PREFIX: adoption, SETTINGS_PREFIX: settings}


def current_selectors(fences):
    selectors = {('point', key): 'point:' + key for key in fences}
    for prefix, keys in current_inventory(fences).items():
        selectors[('>=', prefix)] = 'start:' + prefix
        selectors.update({('>', key): 'next:' + key for key in keys})
    return selectors


def current_fence_metadata(connection, binding):
    if binding._store._connection is not connection:
        raise ValueError('The original Host binding uses a different SQLite connection')
    fences = (*binding._fences, binding._epoch.custody_fence())
    observed = {fence.key: dict(generation=str(fence.generation), length=len(fence.payload),
                                sha256=hashlib.sha256(fence.payload).hexdigest()) for fence in fences}
    if len(observed) != len(fences):
        raise ValueError('Duplicate original physical Host fence')
    return observed


def traced_current_lookup(normalized, selectors):
    point = POINT_TRACE.fullmatch(normalized)
    match = point or STATUS_TRACE.fullmatch(normalized)
    if match is None:
        return None
    key = traced_sql_text(match, 'key')
    role = selectors.get(('point' if point else match['relation'], key))
    if role is None:
        return None
    if not point and traced_sql_text(match, 'upper') != namespace_upper(key):
        raise ValueError('Unmatched physical Host inventory lookup')
    return role, int(match['limit'])


def current_file_members(binding):
    """Read the retained original member metadata, outside any sample clock."""
    owners = {'source': binding._source, 'state': binding._state}
    if binding._source is binding._state or type(binding._state) is not type(binding._source):
        raise ValueError('Expected the two original physical Host file receivers')
    groups = {}
    identities = {}
    for role, owner in owners.items():
        members = {}
        for name, file in owner._files.items():
            snapshot = file.snapshot
            observation = snapshot.observation
            body_digest = hashlib.sha256(file.body).hexdigest()
            identity = (observation.identity.device, observation.identity.inode)
            if (name != file.name or observation.size != len(file.body)
                    or snapshot.physical_digest != 'sha256:' + body_digest or identity in identities):
                raise ValueError('Unmatched original Host file bytes or identity')
            members[name] = dict(length=observation.size, sha256=body_digest)
            identities[identity] = (role, name)
        if not members or len(members) > 9:
            raise ValueError('Unmatched original Host file membership')
        groups[role] = members
    return groups, identities


@contextmanager
def observe_current_file_groups(binding):
    """Bind the existing file-current receivers and their original member bytes."""
    owners = {'source': binding._source, 'state': binding._state}
    original = type(binding._source)._observe_current_files
    members, identities = current_file_members(binding)
    groups = {role: dict(members=files, observations=0) for role, files in members.items()}

    def observe(receiver):
        value = original(receiver)
        for role, owner in owners.items():
            if receiver is owner:
                if set(receiver._files) != set(groups[role]['members']):
                    raise ValueError('Physical Host current receiver changed membership')
                groups[role]['observations'] += 1
        return value

    evidence = {'groups': groups}
    with patch.object(type(binding._source), '_observe_current_files', observe):
        yield evidence, identities
    if any(group['observations'] == 0 for group in groups.values()):
        raise ValueError('Public status did not observe both original Host file groups')


def bind_current_file_reads(evidence, identities, timeline):
    retained_reads = [event[3]['readBytes'] for event in timeline
                      if event[2] == 'pread' and event[1] in identities]
    evidence.update(bodyReadCalls=len(retained_reads), bodyReadBytes=sum(retained_reads))


@contextmanager
def observe_current_files(binding):
    """Count successful calls to the original file-current receiver, outside timing."""
    timeline = []
    with observe_current_file_groups(binding) as (evidence, identities), observe_payload_io(timeline):
        yield evidence
    bind_current_file_reads(evidence, identities, timeline)


def observe_ordinary_status(connection, execution, reference, database):
    if sys.getprofile() is not None or sys.gettrace() is not None or connection._user_trace is not None:
        raise ValueError('Original public status must retain the SQLite owner without an external trace')

    def snapshot():
        return dict(totalChanges=connection.total_changes, transactionEpoch=connection._transaction_epoch,
                    outerTransactionEpoch=connection._outer_transaction_epoch, inTransaction=connection.in_transaction,
                    databaseSha256=digest(database))

    before = snapshot()
    started = time.perf_counter_ns()
    seed = execution.status()
    ended = time.perf_counter_ns()
    after = snapshot()
    if (seed.status != 'succeeded' or type(seed.revision) is not int
            or not 0 <= seed.revision <= 9007199254740991 or dict(execution.ref) != reference
            or before['inTransaction'] or after['inTransaction'] or before['totalChanges'] != after['totalChanges']
            or before['databaseSha256'] != after['databaseSha256']):
        raise ValueError('Expected an unchanged completed Run before the status observation')
    return dict(status=seed.status, statusRevision=seed.revision, startedNs=started, endedNs=ended,
                before=before, after=after)


def observe_checked_status(connection, execution, reference, binding, database):
    selected = select_status_originals(connection, reference)
    selected_keys = {('=', key): role for role, (key, _) in selected.items()}
    selected_keys.update({('=', key): role for role, key in task_slot_keys(selected).items()})
    cancellation_keys = {selector: role for role, selector in CANCELLATION_READS.items()}
    ordinary = observe_ordinary_status(connection, execution, reference, database)
    changes = ordinary['after']['totalChanges']
    current_originals = current_fence_metadata(connection, binding)
    current_keys = current_selectors(current_originals)

    reads = {role: [] for role in (*STATUS_ROLES, *TASK_SLOTS, *CANCELLATION_READS)}
    current_reads = {role: [] for role in current_keys.values()}
    boundaries = []
    statements = 0
    invalid = False

    def trace(statement):
        nonlocal statements, invalid
        statements += 1
        if statements > 200000:
            return
        normalized = ' '.join(statement.split())
        if normalized.split(' ', 1)[0].upper() in ('INSERT', 'UPDATE', 'DELETE', 'REPLACE'):
            invalid = True
        if normalized.upper() in ('BEGIN', 'ROLLBACK', 'COMMIT', 'BEGIN IMMEDIATE'):
            boundaries.append(normalized.upper())
        point = POINT_TRACE.fullmatch(normalized)
        match = point or STATUS_TRACE.fullmatch(normalized)
        if match is None:
            return
        try:
            key = traced_sql_text(match, 'key')
            selector = ('point' if point else match['relation'], key)
            limit = int(match['limit'])
            role = selected_keys.get(selector) or cancellation_keys.get(selector)
            if role is not None:
                if traced_sql_text(match, 'upper') != namespace_upper(key) or limit < selected.get(role, (None, 1))[1]:
                    raise ValueError('Unmatched target status lookup')
                reads[role].append(limit)
            current_role = current_keys.get(selector)
            if current_role is not None:
                if not point and traced_sql_text(match, 'upper') != namespace_upper(key):
                    raise ValueError('Unmatched physical Host inventory lookup')
                current_reads[current_role].append((limit, boundaries == ['BEGIN']))
        except ValueError:
            invalid = True

    with observe_original_sql(connection, trace) as original_sql, observe_current_files(binding) as files:
        observed = execution.status()
    if (invalid or not 0 < statements <= 200000 or observed.status != 'succeeded'
            or observed.revision != ordinary['statusRevision'] or dict(execution.ref) != reference
            or connection.total_changes != changes or boundaries != ['BEGIN', 'ROLLBACK']
            or any(len(set(limits)) != 1 for limits in reads.values())
            or any(len({limit for limit, inside in observations if inside}) != 1
                   for observations in current_reads.values())):
        raise ValueError('Unchanged public status did not read the same bounded target originals in one snapshot')
    original_reads = {role: dict(observedLookups=len(limits), bodyLimit=limits[0]) for role, limits in reads.items()}
    witnessed_current = {role: dict(observedLookups=len(observations),
                                    snapshotLookups=sum(inside for _, inside in observations),
                                    bodyLimit=next(limit for limit, inside in observations if inside))
                         for role, observations in current_reads.items()}
    return dict(status=observed.status, statusRevision=observed.revision, durableWrites=0, freshSnapshots=1,
                ordinaryStatus=ordinary, sqliteTrace=original_sql,
                targetReads={role: original_reads[role] for role in STATUS_ROLES},
                taskReads={role: original_reads[role] for role in TASK_SLOTS},
                cancellationReads={role: original_reads[role] for role in CANCELLATION_READS},
                current=dict(fences=current_originals, lookups=witnessed_current, files=files))


def digest(path):
    with path.open('rb') as file:
        return hashlib.file_digest(file, 'sha256').hexdigest()


def read_settings(connection):
    return {name: connection.execute('PRAGMA ' + name).fetchone()[0] for name in SETTINGS}


def valid_connection_conditions(conditions):
    if not isinstance(conditions, dict):
        return False
    cache_entries = conditions.get('statementCacheEntries')
    return (type(cache_entries) is int and 0 <= cache_entries <= 0x7fff_ffff
            and conditions.get('checkSameThread') is False
            and type(conditions.get('timeoutSeconds')) in (int, float)
            and conditions == dict(transactionControl='explicit-sql', isolationLevel=None,
                                   statementCacheEntries=cache_entries, checkSameThread=False, timeoutSeconds=1))


def original_connection_conditions(connection, positional, options):
    legacy = getattr(sqlite3, 'LEGACY_TRANSACTION_CONTROL', None)
    if (positional or options.get('autocommit') != legacy
            or getattr(connection, 'autocommit', None) != legacy
            or 'isolation_level' not in options):
        raise ValueError('Could not observe the original explicit SQLite transaction control')
    observed = dict(transactionControl='explicit-sql', isolationLevel=connection.isolation_level,
                    statementCacheEntries=options.get('cached_statements'),
                    checkSameThread=options.get('check_same_thread'), timeoutSeconds=options.get('timeout'))
    if options['isolation_level'] != observed['isolationLevel'] or not valid_connection_conditions(observed):
        raise ValueError('Unsupported original Python SQLite connection conditions')
    return observed


def measured_environment():
    return dict(platform=sys.platform, architecture=platform.machine(), osRelease=platform.release(),
                python=platform.python_version(), pythonExecutableSha256=digest(Path(sys.executable)))


def bind_public_observation(path, *, source, target, cohort, reference, database):
    observation_bytes = path.read_bytes()
    observation = json.loads(observation_bytes)
    expected = (source, target, cohort, digest(reference), digest(database))
    if tuple(observation[key] for key in ('sourceSha', 'platform', 'cohortSha256',
                                          'referenceSha256', 'databaseSha256')) != expected:
        raise ValueError('SQLite controls require the same closed public Run original')
    if (observation['kind'] != 'ordinary-python-sqlite-observation'
            or observation['sqliteBinding'] != 'sqlite3.Connection'
            or observation['sqliteVersion'] != sqlite3.sqlite_version
            or observation['environment'] != measured_environment()
            or observation['firstClose'] is not True):
        raise ValueError('SQLite controls require the observed public wheel binding and first close')
    return observation, hashlib.sha256(observation_bytes).hexdigest()


def open_under_observed_settings(path, observation, *, readonly, factory=sqlite3.Connection):
    # Match the original connection's statement cache and explicit transaction control.
    settings = observation['settings']
    conditions = observation['connectionConditions']
    if not valid_connection_conditions(conditions):
        raise ValueError('Unmatched original Python SQLite connection conditions')
    if set(settings) != set(SETTINGS) or settings['journal_mode'] != 'delete' or settings['synchronous'] != 3:
        raise ValueError('Unsupported physical SQLite durability of the observed wheel')
    writable = ('synchronous', 'fullfsync', 'checkpoint_fullfsync', 'temp_store',
                'cache_size', 'mmap_size', 'busy_timeout', 'foreign_keys')
    if any(type(settings[name]) is not int for name in writable):
        raise ValueError('Invalid observed SQLite setting')
    legacy = getattr(sqlite3, 'LEGACY_TRANSACTION_CONTROL', None)
    transaction_mode = {} if legacy is None else {'autocommit': legacy}
    uri = path.resolve().as_uri() + ('?mode=ro' if readonly else '?mode=rw')
    options = dict(timeout=conditions['timeoutSeconds'], isolation_level=conditions['isolationLevel'],
                   check_same_thread=conditions['checkSameThread'], cached_statements=conditions['statementCacheEntries'],
                   **transaction_mode)
    connection = sqlite3.connect(uri, uri=True, factory=factory, **options)
    try:
        if original_connection_conditions(connection, (), options) != conditions:
            raise ValueError('Comparator connection differs from the observed public wheel')
        for name in writable:
            connection.execute(f'PRAGMA {name} = {settings[name]}').fetchall()
        actual = read_settings(connection)
        if actual != settings:
            raise ValueError('Comparator settings differ from the observed public wheel')
        return connection, actual
    except BaseException:
        connection.close()
        raise


def select_originals(connection, reference, *, roles=ROLES, original_runs=1):
    """Derive exact keys from the selected Run in the bounded closed fixture."""
    run_cid = reference['runDefinitionCid']
    # The Common locator uses these exact original values with NUL separators.
    locator_preimage = '\0'.join((reference['namespaceId'], reference['authorityScopeCid'], run_cid))
    locator_id = hashlib.sha256(locator_preimage.encode('utf-8')).hexdigest()
    locator_key = 'namespace:26:client_run_reference_index:' + locator_id
    runs = connection.execute("SELECT count(*) FROM core_bytes WHERE key GLOB 'namespace:11:client_runs:*'").fetchone()
    if runs != (original_runs,):
        raise ValueError('Unexpected number of closed original Runs in the fixture')
    selected = {}
    for key, body in connection.execute('SELECT key,payload FROM core_bytes'):
        try:
            value = json.loads(body)
        except (UnicodeError, ValueError):
            continue
        if type(value) is not dict:
            continue
        version = value.get('version')
        role = None
        if key == locator_key and set(value) == {'epoch', 'nonce'}:
            role = 'target-locator'
        elif (version == 'actql-native-client-run-row/0.1'
              and json.loads(value['run_definition'])['run_definition_cid'] == run_cid):
            role = 'target-original-run'
        elif version == 'actql-public-index-entry/0.1' and value['run_definition_cid'] == run_cid:
            role = 'target-publication-index'
        elif (version == 'actql-run-receipt/0.1'
              and value['result_manifest']['run_definition_cid'] == run_cid):
            role = 'target-committed-receipt'
        if role in roles:
            if role in selected:
                raise ValueError('Ambiguous original status fixture')
            selected[role] = (key, len(body))
    if set(selected) != set(roles):
        raise ValueError('Incomplete original status fixture')
    return selected


def read_completed_result_originals(connection, selected, reference, *, current=()):
    connection.execute('BEGIN')
    try:
        rows, originals = [], []
        read_current_fences(connection, current)
        for role in ROLES:
            key, expected_size = selected[role]
            original = connection.execute(READ, (key,)).fetchone()
            if original is None or len(original[1]) != expected_size:
                raise ValueError('Missing original status record')
            originals.append(original)
            rows.append(json.loads(original[1]))
        locator, run, publication, receipt = rows
        manifest = receipt['result_manifest']
        run_cid = reference['runDefinitionCid']
        if (set(locator) != {'epoch', 'nonce'}
                or json.loads(run['run_definition'])['run_definition_cid'] != run_cid
                or publication['run_definition_cid'] != run_cid
                or publication['namespace_id'] != reference['namespaceId']
                or publication['authority_scope_cid'] != reference['authorityScopeCid']
                or manifest['run_definition_cid'] != run_cid
                or manifest['result_manifest_cid'] != publication['result_manifest_cid']
                or type(manifest['results']) is not dict or set(manifest['results']) != {'answer'}):
            raise ValueError('Original named publication differs from the status fixture')
    finally:
        connection.execute('ROLLBACK')
    return originals


def observed_read_limit(read):
    limit = read['bodyLimit']
    if (set(read) != {'observedLookups', 'bodyLimit'} or type(limit) is not int or not 0 < limit < 2**63
            or type(read['observedLookups']) is not int or read['observedLookups'] < 1):
        raise ValueError('Invalid observed bounded SQLite lookup')
    return limit


def select_status_originals(connection, reference):
    selected = select_originals(connection, reference, roles=ROLES[:2])
    run_key, _ = selected['target-original-run']
    run = json.loads(connection.execute(READ, (run_key,)).fetchone()[1])
    caller_id = json.loads(run['request'])['caller_request_id']
    if not re.fullmatch(r'sha256:[0-9a-f]{64}', caller_id):
        raise ValueError('Missing original Submission key')
    submission_key = namespace_prefix('client_submitted_intents') + caller_id
    size = connection.execute('SELECT length(payload) FROM core_bytes WHERE key = ?', (submission_key,)).fetchone()
    if size is None or not 0 < size[0]:
        raise ValueError('Missing original Submission')
    selected['target-submission'] = (submission_key, size[0])
    return selected


def task_slot_keys(selected):
    run_key, _ = selected['target-original-run']
    run_scope = run_key.removeprefix(namespace_prefix('client_runs'))
    if not re.fullmatch(r'sha256:[0-9a-f]{64}', run_scope):
        raise ValueError('Invalid original Run key for the task slots')
    return {role: namespace_prefix('client_task_run_materials') + f'{run_scope}:{index}'
            for index, role in enumerate(TASK_SLOTS)}


def status_read_arguments(selected, target_reads):
    if set(target_reads) != set(STATUS_ROLES):
        raise ValueError('Missing exact observed status lookup roles')
    arguments = []
    for role in STATUS_ROLES:
        key, size = selected[role]
        limit = observed_read_limit(target_reads[role])
        if not 0 < size <= limit:
            raise ValueError('Invalid bounded lookup for the original status')
        arguments.append((limit, key, namespace_upper(key)))
    return arguments


def task_read_arguments(selected, observed):
    if set(observed) != set(TASK_SLOTS):
        raise ValueError('Missing original task slot lookups')
    return [(observed_read_limit(observed[role]), key, namespace_upper(key))
            for role, key in task_slot_keys(selected).items()]


def cancellation_read_arguments(observed):
    if set(observed) != set(CANCELLATION_READS):
        raise ValueError('Missing observed empty cancellation lookups')
    arguments = []
    for role, (relation, lower) in CANCELLATION_READS.items():
        limit = observed_read_limit(observed[role])
        if role != 'issued-point':
            # First row plus end of range certifies the singleton and reads its
            # original marker once. The observed separate point read is overhead.
            arguments.append((STATUS_LOOKUP.format(relation=relation), (limit, lower, namespace_upper(lower))))
    return arguments


def bounded_status_row(connection, arguments):
    limit, key, _ = arguments
    row = connection.execute(STATUS_READ, arguments).fetchone()
    if row is not None and (row[0] != key or type(row[1]) is not int or row[1] < 0 or row[3] != 'blob'
                            or type(row[2]) is not bytes or len(row[2]) != row[4] or row[4] > limit):
        raise ValueError('Invalid bounded original status record')
    return row


def check_original_task_materials(rows, expected_cid):
    chunks = []
    for index, row in enumerate(rows):
        if row is None:
            continue
        if index != len(chunks) or index == 3 or row[1] != 0 or not 0 < len(row[2]) <= 131072:
            raise ValueError('Invalid original task chunk slot')
        body = row[2]
        text = body.decode('utf-8')
        if chunks and len(chunks[-1]) + len(text[0].encode('utf-8')) <= 131072:
            raise ValueError('Noncanonical original task chunk boundary')
        chunks.append(body)
    material = b''.join(chunks)
    if not 0 < len(material) <= 262144 or 'sha256:' + hashlib.sha256(material).hexdigest() != expected_cid:
        raise ValueError('Original task material differs from the Run')


def read_original_task_materials(connection, arguments, expected_cid):
    check_original_task_materials((bounded_status_row(connection, lookup) for lookup in arguments), expected_cid)


def current_read_arguments(connection, current):
    fences = current['fences']
    observed = current['lookups']
    if set(observed) != set(current_selectors(fences).values()):
        raise ValueError('Missing original physical Host lookups')
    for observation in observed.values():
        lookup = observation.copy()
        in_snapshot = lookup.pop('snapshotLookups')
        observed_read_limit(lookup)
        if type(in_snapshot) is not int or not 0 < in_snapshot <= lookup['observedLookups']:
            raise ValueError('Missing same-snapshot physical Host lookup')
    expectations = {}
    for key, metadata in fences.items():
        row = connection.execute(READ, (key,)).fetchone()
        if (row is None or type(row[0]) is not int or row[0] < 0 or type(row[1]) is not bytes
                or set(metadata) != {'generation', 'length', 'sha256'} or str(row[0]) != metadata['generation']
                or (key != EPOCH_KEY and row[0] != 0) or len(row[1]) != metadata['length']
                or hashlib.sha256(row[1]).hexdigest() != metadata['sha256']):
            raise ValueError('Original physical Host bytes differ from the retained fence')
        expectations[key] = row

    lookups = []
    for prefix, keys in current_inventory(fences).items():
        lower = prefix
        for key in (*keys, None):
            first = lower == prefix
            role = ('start:' if first else 'next:') + lower
            limit = observed[role]['bodyLimit']
            statement = STATUS_LOOKUP.format(relation='>=' if first else '>')
            expected = None
            if key is not None:
                generation, body = expectations[key]
                if len(body) > limit:
                    raise ValueError('Original physical Host row exceeds its observed bound')
                expected = (key, generation, body, 'blob', len(body))
            lookups.append((statement, (limit, lower, namespace_upper(lower)), expected))
            lower = key
    epoch_limit = observed['point:' + EPOCH_KEY]['bodyLimit']
    generation, epoch = expectations[EPOCH_KEY]
    if len(epoch) > epoch_limit:
        raise ValueError('Original epoch authority exceeds its observed bound')
    lookups.append((STATUS_POINT, (epoch_limit, EPOCH_KEY), (generation, epoch, 'blob', len(epoch))))
    return lookups


def read_current_fences(connection, lookups):
    for statement, operands, expected in lookups:
        if connection.execute(statement, operands).fetchone() != expected:
            raise ValueError('Original physical Host fence or inventory changed')


def materialize_checked_status(submission, definition, reference):
    original = submission.get('run_state_original')
    key_wire = submission.get('run_state_key')
    revision = submission.get('run_state_revision')
    if (not isinstance(original, str) or len(original.encode('utf-8')) > 131072
            or not isinstance(key_wire, str) or len(key_wire.encode('utf-8')) > 65536
            or type(revision) is not int or not 0 <= revision <= 9007199254740991):
        raise ValueError('Missing bounded original status observation')
    envelope = json.loads(original)
    if (type(envelope) is not dict or envelope.get('run_definition_cid') != reference['runDefinitionCid']
            or not isinstance(envelope.get('state'), str) or len(envelope['state'].encode('utf-8')) > 65536):
        raise ValueError('Original status state differs from the admitted Run')
    state = json.loads(envelope['state'])
    key = json.loads(key_wire)
    if (type(state) is not dict or type(key) is not dict or 'revision' in key
            or type(state.get('revision')) is not int or state['revision'] != revision
            or not isinstance(state.get('status'), str) or state['status'] != key.get('status')
            or state.get('run_id') != definition['run_id'] or key.get('run_id') != definition['run_id']):
        raise ValueError('Original status state differs from its saved observation')
    return json.dumps({'status': state['status']}, separators=(',', ':')).encode('utf-8'), revision


def check_status_original_rows(locator_row, submission_row, run_row, reference):
    if locator_row is None or submission_row is None or run_row is None:
        raise ValueError('Missing bounded original status record')
    locator, submission, run = (json.loads(row[2]) for row in (locator_row, submission_row, run_row))
    admission = json.loads(submission['run_admission'])
    request = json.loads(run['request'])
    definition = json.loads(run['run_definition'])
    admitted_revision = admission['admitted_revision']
    if (set(locator) != {'epoch', 'nonce'}
            or locator['epoch']['authorityScopeCid'] != reference['authorityScopeCid']
            or submission['reference'].encode('utf-8') != locator_row[2]
            or submission['phase'] != 'ready' or admission['request'] != run['request']
            or not re.fullmatch(r'(?:0|[1-9][0-9]{0,18})', admitted_revision)
            or int(admitted_revision) > run_row[1]
            or submission_row[0] != namespace_prefix('client_submitted_intents') + request['caller_request_id']
            or run_row[0] != namespace_prefix('client_runs') + request['logical_request_scope_cid']
            or request['authority_scope_cid'] != reference['authorityScopeCid']
            or admission['run_definition_cid'] != reference['runDefinitionCid']
            or definition['run_definition_cid'] != reference['runDefinitionCid']):
        raise ValueError('Original locator, Submission and Run differ from the observed target')
    return submission, run, definition


def read_checked_status_originals(connection, arguments, task, cancellation, current, reference):
    connection.execute('BEGIN')
    try:
        read_current_fences(connection, current)
        originals = (bounded_status_row(connection, lookup) for lookup in arguments)
        submission, run, definition = check_status_original_rows(*originals, reference)
        read_original_task_materials(connection, task, run['task_materials_cid'])
        first, *remaining = cancellation
        if (connection.execute(*first).fetchone() != (CANCELLATION_MARKER, 0, b'0', 'blob', 1)
                or any(connection.execute(*lookup).fetchone() is not None for lookup in remaining)):
            raise ValueError('Original cancellation custody is not the unchanged empty inventory')
        return materialize_checked_status(submission, definition, reference)
    finally:
        connection.execute('ROLLBACK')


def measure(source, manifest_path, reference_path, original_database, destination, observation_path):
    if sys.getprofile() is not None or sys.gettrace() is not None:
        raise ValueError('SQLite timing requires an uninstrumented process')
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    target = {('linux', 'x86_64'): 'linux-x64',
              ('darwin', 'arm64'): 'darwin-arm64'}.get((sys.platform, platform.machine()))
    if (not re.fullmatch(r'[0-9a-f]{40}', source) or manifest['source_sha'] != source
            or target is None or manifest['platform'] != target):
        raise ValueError('Select the matching source and wheel platform')
    reference_bytes = reference_path.read_bytes()
    reference = json.loads(reference_bytes)['run']
    if (set(reference) != {'namespaceId', 'authorityScopeCid', 'runDefinitionCid'}
            or any(type(value) is not str or not value or '\0' in value for value in reference.values())):
        raise ValueError('Select one exact public Run reference')
    run_cid = reference['runDefinitionCid']
    if (not re.fullmatch(r'sha256:[0-9a-f]{64}', run_cid) or original_database.is_symlink()
            or any(Path(str(original_database) + suffix).exists() for suffix in ('-wal', '-journal', '-shm'))):
        raise ValueError('Select an original, closed DELETE-journal fixture')
    cohort_digest = hashlib.sha256(manifest_bytes).hexdigest()
    observation, observation_digest = bind_public_observation(
        observation_path, source=source, target=target, cohort=cohort_digest,
        reference=reference_path, database=original_database)
    if observation.get('retainedOperation') != 'warm-status' or 'result' in observation:
        raise ValueError('Expected an independent retained status observation')
    observed = observation['status']
    observed_revision = observed.get('statusRevision')
    if (observed['status'] != 'succeeded' or observed['durableWrites'] != 0 or observed['freshSnapshots'] != 1
            or type(observed_revision) is not int or not 0 <= observed_revision <= 9007199254740991):
        raise ValueError('Observed status is missing its unchanged completed Run revision')
    expected_status = json.dumps({'status': observed['status']}, separators=(',', ':')).encode('utf-8')
    destination.mkdir(mode=0o700)
    database_path = destination / 'status.sqlite3'
    original_digest = digest(original_database)
    shutil.copyfile(original_database, database_path)
    if digest(database_path) != original_digest or digest(original_database) != original_digest:
        raise ValueError('Original SQLite fixture changed during copy')

    connection, settings = open_under_observed_settings(database_path, observation, readonly=True)
    samples = []
    try:
        selected = select_status_originals(connection, reference)
        arguments = status_read_arguments(selected, observed['targetReads'])
        task = task_read_arguments(selected, observed['taskReads'])
        cancellation = cancellation_read_arguments(observed['cancellationReads'])
        current = current_read_arguments(connection, observed['current'])
        plan = connection.execute('EXPLAIN QUERY PLAN ' + STATUS_READ, arguments[0]).fetchone()[-1]
        if 'SEARCH' not in plan or '(key=?)' not in plan:
            raise ValueError('Expected the original primary-key lookup')
        for iteration in range(100):
            cpu_before = resource.getrusage(resource.RUSAGE_SELF)
            start = time.perf_counter_ns()
            materialized, revision = read_checked_status_originals(connection, arguments, task, cancellation, current, reference)
            if materialized != expected_status:
                raise ValueError('Saved status differs from the successful public observation')
            elapsed = time.perf_counter_ns() - start
            cpu_after = resource.getrusage(resource.RUSAGE_SELF)
            if revision != observed_revision:
                raise ValueError('Saved status revision differs from the original public observation')
            samples.append(dict(iteration=iteration, wallNs=elapsed, statusRevision=revision,
                                cpuUserUs=round((cpu_after.ru_utime-cpu_before.ru_utime)*1e6),
                                cpuSystemUs=round((cpu_after.ru_stime-cpu_before.ru_stime)*1e6),
                                materializedSha256=hashlib.sha256(materialized).hexdigest()))
        if connection.total_changes:
            raise ValueError('Unchanged status control wrote to SQLite')
    finally:
        connection.close()
    if digest(database_path) != original_digest or digest(original_database) != original_digest:
        raise ValueError('Read-only status changed the original SQLite bytes')

    latency = sorted(row['wallNs'] / 1e6 for row in samples)
    return dict(
        kind='ordinary-python-sqlite-status-control', sourceSha=source, platform=target,
        cohortSha256=cohort_digest, observationSha256=observation_digest,
        environment=observation['environment'], sqliteBinding=observation['sqliteBinding'],
        connectionConditions=observation['connectionConditions'],
        originalSha256=hashlib.sha256(reference_bytes).hexdigest(),
        originalDatabaseSha256=original_digest, interpreterSha256=digest(Path(sys.executable)),
        python=platform.python_version(), sqliteVersion=sqlite3.sqlite_version, settings=settings,
        preparation='one-shot', profiled=False, cpuScope='actual process, including native threads',
        queryPlan=plan, roles={role: selected[role][1] for role in STATUS_ROLES},
        statusRevision=observed_revision, targetReads=observed['targetReads'],
        taskReads=observed['taskReads'], cancellationReads=observed['cancellationReads'],
        current=observed['current'],
        counts=dict(freshSnapshots=1, indexedReads=len(STATUS_ROLES), taskLookups=len(task), cancellationLookups=len(cancellation),
                    currentLookups=len(current), durableWrites=0), closed=True,
        medianMs=statistics.median(latency), p95Ms=latency[math.ceil(0.95*len(latency))-1],
        observedMaximumMs=latency[-1], samples=samples,
        acceptanceEligible=False, missing=['same-candidate current Account, policy and control correspondence',
                                           'same-candidate physical current file checks outside SQLite'],
        qualification='Bounded target, saved status, task materials and empty cancellation originals. '
                      'Observed file metadata checks are not measured by this SQLite control.',
    )


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True)
    for name in ('manifest', 'reference', 'database', 'output', 'observation'):
        parser.add_argument('--' + name, type=Path, required=True)
    args = parser.parse_args()
    measured = measure(args.source, args.manifest, args.reference, args.database, args.output, args.observation)
    with (args.output / 'receipt.json').open('x') as output:
        json.dump(measured, output, indent=2)
        output.write('\n')
