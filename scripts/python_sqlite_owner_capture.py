"""Private, untimed capture of the admitted physical SQLite owner's writes."""
import ast
from collections import Counter
from contextlib import contextmanager
from hashlib import sha256
import json
import re
import sys
import threading

from benchmark_python_sqlite_status import current_file_members, original_sqlite_record_role, project_physical_capacity_write


_ACTIVE = None
_STATEMENTS = None
_MAX_STATEMENTS = 200_000
_MAX_PROGRAM_BYTES = 2 * 1024 * 1024
_MAX_FILE_CALLS = 10_000
_INSERT = 'INSERT INTO main.core_bytes VALUES (?, ?, ?)'
_UPDATE = 'UPDATE main.core_bytes SET generation = ?, payload = ? WHERE generation = ? AND key = ?'
_CONTROL = {'BEGIN', 'BEGIN IMMEDIATE', 'COMMIT', 'ROLLBACK'}
_MUTATION = {'INSERT', 'UPDATE', 'DELETE', 'REPLACE'}


def _project_write(sql, parameters):
    capacity = project_physical_capacity_write(sql, parameters)
    if capacity is not None:
        return capacity
    if sql == _INSERT:
        key, generation, body = parameters
        expected = None
    elif sql == _UPDATE:
        generation, body, expected, key = parameters
    else:
        raise ValueError('Write is outside the original SQLite tape schema')
    if type(key) is not str or type(body) is not bytes or type(generation) is not int:
        raise ValueError('Write does not have the original SQLite binding types')
    if sql == _INSERT and generation != 0 or sql == _UPDATE and (
            type(expected) is not int or not 0 <= expected < generation <= 2**63 - 1 or generation != expected + 1):
        raise ValueError('Write does not advance the original SQLite generation')
    role = original_sqlite_record_role(key)
    if len(body) > _MAX_PROGRAM_BYTES // 2:
        raise ValueError('Original SQLite binding exceeds the tape bound')
    if expected is None:
        return role, ['insert', key, generation, body.hex()]
    return role, ['compare-replace', key, expected, generation, body.hex()]


class _Capture:
    def __init__(self, connection, timeline, reads, replay_reads, read_only, current_binding, result_sink,
                 body_bundle_returns):
        self.connection = connection
        self.timeline = timeline
        self.reads = reads
        self.replay_reads = replay_reads
        self.body_bundle_returns = body_bundle_returns
        self.read_only = read_only
        self.groups = []
        self.mode = None
        self.current = None
        self.start_changes = connection.total_changes
        self.statements = 0
        self.failure = None
        self.bytes_recorded = 0
        self.read_bytes_recorded = 0
        self.read_bodies = {}
        self.file_calls = 0
        self.result_sink = result_sink
        self.sink_events = 0
        self.sink_digest = sha256()
        self.current_owners = {}
        self.current_files = None
        if current_binding is not None:
            if current_binding._store._connection is not connection:
                raise ValueError('Physical Host files belong to a different SQLite Store')
            members, identities = current_file_members(current_binding)
            self.current_owners = {'source': current_binding._source, 'state': current_binding._state}
            self.current_files = ({'groups': {role: {'members': files, 'observations': 0}
                                             for role, files in members.items()}}, identities)

    def own_read_bindings(self, method, args):
        if method not in _METADATA_READS and method not in _BUNDLED_READS:
            return args

        def retain(value):
            if type(value) is tuple:
                return tuple(map(retain, value))
            if type(value) is not bytes:
                return value
            original = self.read_bodies.get(value)
            if original is None:
                self.read_bodies[value] = original = value
                self.read_bytes_recorded += len(value)
            return original

        return retain(args)

    def _control(self, sql):
        if sql in ('BEGIN', 'BEGIN IMMEDIATE'):
            if self.read_only and sql != 'BEGIN':
                raise ValueError('Read-only public status opened a write transaction')
            if self.mode is not None or not self.connection.in_transaction:
                raise ValueError('Original SQLite transaction did not begin')
            self.mode, self.current = sql, Counter()
            if sql == 'BEGIN IMMEDIATE':
                self.timeline.append(('sqlite', self.current, ['begin']))
            elif self.replay_reads:
                self.timeline.append(('owned-read', None, ['begin-read']))
            return
        if self.mode is None or self.connection.in_transaction:
            raise ValueError('Original SQLite transaction did not finish')
        if self.current:
            if sql != 'COMMIT' or self.mode != 'BEGIN IMMEDIATE':
                raise ValueError('Original SQLite writes did not commit')
            self.groups.append(self.current)
            self.timeline.append(('sqlite', self.current, ['commit']))
        if self.mode == 'BEGIN' and self.replay_reads:
            if sql != 'ROLLBACK':
                raise ValueError('Original borrowed SQLite read did not end with its owned ROLLBACK')
            self.timeline.append(('owned-read', None, ['end-read']))
        self.mode = self.current = None

    def completed(self, sql, parameters, cursor):
        self.statements += 1
        if self.statements > _MAX_STATEMENTS:
            raise ValueError('Original SQLite statement limit exceeded')
        normalized = ' '.join(sql.split())
        if normalized in _CONTROL:
            self._control(normalized)
        elif normalized.partition(' ')[0] in _MUTATION:
            if self.mode != 'BEGIN IMMEDIATE' or self.current is None or cursor.rowcount != 1:
                raise ValueError('Original SQLite write was not applied in its write transaction')
            role, event = _project_write(normalized, parameters)
            self.bytes_recorded += len(json.dumps(event, separators=(',', ':')).encode()) + 1
            if self.bytes_recorded > _MAX_PROGRAM_BYTES:
                raise ValueError('Original SQLite tape binding limit exceeded')
            self.current[role] += 1
            self.timeline.append(('sqlite', self.current, event))

    def finish(self):
        if self.failure is not None:
            raise ValueError(self.failure)
        writes = sum(sum(group.values()) for group in self.groups)
        if self.mode is not None or self.connection.in_transaction or self.read_only != (writes == 0) or (
                self.connection.total_changes - self.start_changes != writes):
            raise ValueError('Original SQLite tape has incomplete or unbound writes')



class _ReadStatements:
    def __init__(self, connection):
        self.connection = connection
        self.sequence = sha256()
        self.templates = Counter()
        self.total = 0
        self.failure = False

    def observe(self, sql, parameters, cursor):
        if cursor.description is None:
            return
        method = sql.split(maxsplit=1)[0]
        if method not in ('SELECT', 'WITH', 'PRAGMA'):
            raise ValueError('Unclassified result-bearing original SQLite statement')
        self.total += 1
        if self.total > _MAX_STATEMENTS:
            raise ValueError('Original SQLite result-bearing statement limit exceeded')
        template = sha256(sql.encode()).hexdigest()
        self.templates[template] += 1
        frame = _physical_read_digest((sql, parameters))
        self.sequence.update(bytes.fromhex(frame))

    def facts(self):
        if self.failure:
            raise ValueError('Could not account for original SQLite result-bearing statement')
        return {'count': self.total, 'sequenceSha256': self.sequence.hexdigest(),
                'countsByTemplateSha256': dict(self.templates)}


@contextmanager
def read_statements(connection):
    global _STATEMENTS
    if _STATEMENTS is not None or connection.in_transaction:
        raise ValueError('SQLite statement observation requires one closed transaction boundary')
    observation = _ReadStatements(connection)
    _STATEMENTS = observation
    try:
        yield observation
    finally:
        _STATEMENTS = None


def completed(connection, sql, parameters, cursor):
    statement_observation = _STATEMENTS
    if statement_observation is not None and statement_observation.connection is connection:
        try:
            statement_observation.observe(sql, parameters, cursor)
        except Exception:
            statement_observation.failure = True
    active = _ACTIVE
    if active is not None and active.connection is connection and active.failure is None:
        try:
            active.completed(sql, parameters, cursor)
        except Exception:
            # Preserve the SQL caller's original response. The observer refuses
            # the entire position if any observed statement cannot be joined.
            active.failure = 'Original SQLite write or transaction cannot be bound to the tape'
    return cursor


def note_refusal(connection):
    active = _ACTIVE
    if active is not None and active.connection is connection:
        active.failure = 'Original SQLite owner returned a failure during the captured position'


@contextmanager
def write_groups(connection, timeline, *, reads=None, replay_reads=False, read_only=False, current_binding=None,
                 result_sink=False, body_bundle_returns=None):
    global _ACTIVE
    if (_ACTIVE is not None or connection.in_transaction or any(hook is not None for hook in (
            sys.getprofile(), sys.gettrace(), threading.getprofile(), threading.gettrace()))):
        raise ValueError('SQLite owner capture requires one original connection and no runtime hooks')
    if body_bundle_returns is not None and (not replay_reads or type(body_bundle_returns) is not dict):
        raise ValueError('Private SQLite bundle results require owned read replay')
    active = _Capture(connection, timeline, reads, replay_reads, read_only, current_binding, result_sink,
                      body_bundle_returns)
    _ACTIVE = active
    try:
        yield active.groups, active.current_files
        active.finish()
        if active.current_files is not None and any(not entry['observations']
                for entry in active.current_files[0]['groups'].values()):
            raise ValueError('Public operation did not check both original Host file groups')
    finally:
        _ACTIVE = None


_PHYSICAL_READS = {
    'read_row': ('point-body', '(key,)', '(key, max_bytes)', '{}', (str, int), ()),
    'read_header': ('point-header', '(key,)', '(key,)', '{}', (str,), ()),
    'scan_range': ('range-body', '(lower, upper)', '(lower, upper, max_bytes)',
                   "{'inclusive': inclusive, 'exact': exact}", (str, str, int), ('inclusive', 'exact')),
    'scan_name_key': ('range-header', '(lower, upper)', '(lower, upper)',
                      "{'inclusive': inclusive}", (str, str), ('inclusive',)),
    'read_run_definition_owner': ('run-definition-point', '(definition,)', '(definition, max_bytes)',
                                  '{}', (str, int), ()),
    'read_target_headers': ('target-header-batch', 'keys', '(keys,)', '{}', (tuple,), ()),
    'task_material_count_matches': ('task-material-count', '(lower, upper)', '(lower, upper, expected)',
                                    '{}', (str, str, int), ()),
}
_CAPACITY_READS = {
    'read_capacity': ('reservation-point', '(namespace,)', '(namespace, key)', '{}', (str, str), ()),
    '_store_usage': ('store-usage-point', '()', '()', '{}', (), ()),
    '_namespace_usage': ('namespace-usage-point', '(namespace,)', '(namespace,)', '{}', (str,), ()),
}
_METADATA_READS = {
    'first_metadata_fence_difference': ('metadata-fence-comparison', 'tuple(row[0] for row in expected)',
                                        '(expected, max_bytes)', '{}', (tuple, int), ()),
}
_BUNDLED_READS = {
    'read_target_body_bundle': ('target-body-batch', 'tuple(row[0] for row in targets)',
                                '(targets, capacity)', '{}', (tuple, int), ()),
    'read_saved_target_body_bundle': ('saved-target-body-batch',
                                      '(*tuple(row[0] for row in source), *tuple(row[0] for row in targets))',
                                      '(_actql_capture.own_saved_source(source), targets, capacity)',
                                      '{}', (tuple, tuple, int), ()),
    'first_publication_fence_difference': ('publication-fence-comparison', 'tuple(row[0] for row in expected)',
                                           '(expected, max_bytes)', '{}', (tuple, int), ()),
    'observe_installation_fences': ('installation-fence-comparison',
                                    '(*tuple(row[0] for row in expected), adoption[0], settings[0])',
                                    '(expected, max_bytes, adoption, settings, settings_count)',
                                    '{}', (tuple, int, tuple, tuple, int), ()),
    'matches_saved_delivery_source': ('saved-delivery-source-comparison', '(run[0], index[0])',
                                      '(run, index)', '{}', (tuple, tuple), ()),
    'exact_ordered_inventory': ('ordered-inventory-comparison',
                                '(namespace_start, *tuple(row[0] for row in expected))',
                                '(namespace_start, namespace_end, expected, last_body_limit)',
                                '{}', (str, str, tuple, int), ()),
    'exact_installation_inventory': ('installation-inventory-comparison',
                                     'tuple(key for inventory in (first, second) for key in '
                                     '(inventory[0], *tuple(row[0] for row in inventory[2])))',
                                     '(first, second)', '{}', (tuple, tuple), ()),
}
_READ_METHODS = _PHYSICAL_READS | _CAPACITY_READS | _METADATA_READS | _BUNDLED_READS
_SAVED_BODY_BUNDLE = 'read_saved_target_body_bundle'
BODY_BUNDLE_METHODS = frozenset(('read_target_body_bundle', _SAVED_BODY_BUNDLE))
_BUNDLED_RETURNS = {'exact_ordered_inventory': 2, _SAVED_BODY_BUNDLE: 2}
_CURRENT_READ_LIMITS = {'_TARGET_READ_KEYS': 8, '_TARGET_READ_KEY_BYTES': 8192,
                        '_PUBLICATION_FENCE_BATCH': 16, '_METADATA_FENCE_KEYS': 11,
                        '_EXACT_INVENTORY_MEMBERS': 9}
_TERMINAL_BODY_KEYS = _CURRENT_READ_LIMITS['_TARGET_READ_KEYS'] + 2
_INVENTORY_ISSUES = (None, 'row', 'key', 'incomplete', 'changed')

_BOUND_NAMESPACE = re.compile(r'namespace:[0-9]+:([a-z0-9_]+)(?::|$)')
_TARGET_KEY = re.compile(r'namespace:([0-9]+):([a-z0-9_]+):')


def _bound_read_key(key):
    if type(key) is not str:
        raise ValueError('Original physical read key changed type')
    match = _BOUND_NAMESPACE.match(key)
    return {'role': match[1] if match is not None else 'unclassified',
            'selectorSha256': sha256(key.encode('utf-8')).hexdigest()}


def _read_row_evidence(kind, row):
    if kind == 'task-material-count':
        if type(row) is not bool:
            raise ValueError('Original bounded Task count changed type')
        return {'matched': row, 'bodyBytes': 0, 'bodyMaterialized': False}
    if kind == 'target-header-batch':
        if not isinstance(row, list) or any(type(item) is not tuple or len(item) != 5
                                            or type(item[1]) is not int or item[1] not in (0, 1)
                                            or any(type(value) is bytes for value in item) for item in row):
            raise ValueError('Original targeted header result changed type')
        return {'found': sum(item[1] for item in row), 'returnedRows': len(row), 'bodyBytes': 0,
                'bodyMaterialized': False}
    if row is None:
        return {'found': 0, 'bodyBytes': 0, 'bodyMaterialized': False}
    if type(row) is not tuple:
        raise ValueError('Original physical SQLite read did not return an owned row')
    parts = [value for value in row if type(value) is bytes]
    evidence = {'found': 1, 'bodyBytes': sum(map(len, parts)), 'bodyMaterialized': bool(parts)}
    if kind in ('exact-range-body', 'range-body', 'range-header', 'run-definition-point'):
        evidence['returnKey'] = None if row[0] is None else _bound_read_key(row[0])
    if kind in ('point-header', 'range-header') and evidence['bodyMaterialized']:
        raise ValueError('Original SQLite header unexpectedly returned a body')
    return evidence


def _target_body_evidence(result, targets, capacity):
    if type(result) is not list or len(result) != len(targets):
        raise ValueError('Original targeted body result changed count')
    found = required = body_bytes = 0
    positions = set()
    for row in result:
        if type(row) is not tuple or len(row) != 6:
            raise ValueError('Original targeted body result changed shape')
        position, disposition, generation, extent, _, body = row
        if (type(position) is not int or not 0 <= position < len(targets) or position in positions
                or type(disposition) is not int or not 0 <= disposition <= 3):
            raise ValueError('Original targeted body result changed ordinal or disposition')
        positions.add(position)
        _, limit, key_bytes = targets[position]
        required += 24 + key_bytes
        if disposition == 1:
            found += 1
            if (type(generation) is not int or generation < 0 or type(extent) is not int or not 0 <= extent <= limit
                    or (body is not None and (type(body) is not bytes or len(body) != extent))):
                raise ValueError('Original targeted body result changed extent')
            required += extent
            if body is not None:
                body_bytes += len(body)
        elif (generation, extent, body) != (None, None, None):
            raise ValueError('Original targeted body emitted an unproved value')
    for _, disposition, _, _, observed, body in result:
        if type(observed) is not int or observed != required or (body is not None) != (
                disposition == 1 and required <= capacity):
            raise ValueError('Original targeted body result changed capacity geometry')
    return {'found': found, 'returnedRows': len(result), 'bodyBytes': body_bytes,
            'bodyMaterialized': found > 0 and required <= capacity}


def _bundled_read_evidence(method, result, args):
    if method in BODY_BUNDLE_METHODS:
        if method == _SAVED_BODY_BUNDLE and result is None:
            return {'matched': False, 'bodyBytes': 0, 'bodyMaterialized': False}
        return _target_body_evidence(result, *args[-2:])
    if method == 'matches_saved_delivery_source':
        if type(result) is not bool:
            raise ValueError('Original Saved delivery source comparison changed type')
        matched = result
    elif method == 'observe_installation_fences':
        if (type(result) is not tuple or len(result) != 2 or result[0] not in (None, 'changed', 'malformed')
                or type(result[1]) is not bool or (result[0] is not None and result[1])):
            raise ValueError('Original installation fence comparison changed type')
        matched = result == (None, True)
    else:
        issues = (None, 'changed', 'malformed') if method == 'first_publication_fence_difference' else _INVENTORY_ISSUES
        if result not in issues:
            raise ValueError('Original SQLite comparison changed type')
        matched = result is None
    return {'matched': matched, 'bodyBytes': 0, 'bodyMaterialized': False}


def _valid_binding(value, expected):
    return type(value) is expected and (expected is not int or 0 <= value <= 2**63 - 1)


def _tuple_binding(value, fields):
    if (type(value) not in (list, tuple) or len(value) != len(fields)
            or any(not _valid_binding(item, expected) for item, expected in zip(value, fields, strict=True))):
        raise ValueError('Invalid original SQLite compound binding')
    return tuple(value)


def _bounded_bindings(members, fields, minimum, maximum):
    if type(members) not in (list, tuple) or not minimum <= len(members) <= maximum:
        raise ValueError('Invalid original SQLite compound binding count')
    return tuple(_tuple_binding(row, fields) for row in members)


def _ordered_inventory_binding(value):
    if type(value) not in (list, tuple) or len(value) != 4:
        raise ValueError('Invalid original Local ordered inventory bindings')
    lower, upper, members, limit = value
    _tuple_binding((lower, upper, limit), (str, str, int))
    return lower, upper, _bounded_bindings(
        members, (str, bytes, int), 1, _CURRENT_READ_LIMITS['_EXACT_INVENTORY_MEMBERS']), limit


def own_saved_source(source):
    run, index = source
    return (run[0], run[1], bytes(run[2])), index


def _saved_source_binding(source):
    run, index = _bounded_bindings(source, (str, int, bytes), 2, 2)
    if (re.fullmatch(r'namespace:11:client_runs:sha256:[0-9a-f]{64}', run[0]) is None
            or not 0 < len(run[2]) <= 262144
            or re.fullmatch(r'namespace:12:public_index:[0-9a-f]{64}', index[0]) is None
            or re.fullmatch(rb'sha256:[0-9a-f]{64}', index[2]) is None):
        raise ValueError('Invalid exact Saved SQLite source binding')
    return run, index


def _bundled_read_bindings(method, args):
    if method in BODY_BUNDLE_METHODS:
        targets, capacity = args[-2:]
        maximum = _CURRENT_READ_LIMITS['_TARGET_READ_KEYS'] if method == _SAVED_BODY_BUNDLE else _TERMINAL_BODY_KEYS
        targets = _bounded_bindings(targets, (str, int, int), 1, maximum)
        if len({key for key, *_ in targets}) != len(targets):
            raise ValueError('Repeated original targeted body key')
        for key, _, key_bytes in targets:
            namespace = _TARGET_KEY.match(key)
            if (namespace is None or namespace[1] != str(len(namespace[2]))
                    or key_bytes > _CURRENT_READ_LIMITS['_TARGET_READ_KEY_BYTES']
                    or key_bytes != len(key[namespace.end():].encode('utf-8'))):
                raise ValueError('Original targeted body key extent changed')
        return (_saved_source_binding(args[0]), targets, capacity) if method == _SAVED_BODY_BUNDLE else (targets, capacity)
    if method == 'first_publication_fence_difference':
        members, limit = args
        return _bounded_bindings(members, (str, int, bytes), 1, _CURRENT_READ_LIMITS['_PUBLICATION_FENCE_BATCH']), limit
    if method == 'observe_installation_fences':
        members, limit, adoption, settings, count = args
        if type(count) is not int or not 1 <= count <= _CURRENT_READ_LIMITS['_EXACT_INVENTORY_MEMBERS']:
            raise ValueError('Invalid original Local settings count')
        return (_bounded_bindings(members, (str, int, bytes), 2, _CURRENT_READ_LIMITS['_METADATA_FENCE_KEYS']), limit,
                _tuple_binding(adoption, (str, str)), _tuple_binding(settings, (str, str)), count)
    if method == 'matches_saved_delivery_source':
        if len(args) == 1:
            return (_saved_source_binding(args[0]),)
        run, index = args
        return _tuple_binding(run, (str, int, int)), _tuple_binding(index, (str, int, bytes))
    if method == 'exact_ordered_inventory':
        return _ordered_inventory_binding(args)
    if method == 'exact_installation_inventory':
        return tuple(map(_ordered_inventory_binding, args))
    raise ValueError('Unknown original compound SQLite read')


def _physical_read_digest(result):
    def encode(value):
        if type(value) is bytes:
            return ('blob', len(value), sha256(value).hexdigest())
        if type(value) in (tuple, list):
            return (type(value).__name__, [encode(item) for item in value])
        if value is None or type(value) in (bool, int, str):
            return value
        raise ValueError('Unexpected original physical SQLite read value')

    return sha256(json.dumps(encode(result), separators=(',', ':')).encode()).hexdigest()


def _owned_read_digest(method, result, args):
    if method in BODY_BUNDLE_METHODS:
        _bundled_read_evidence(method, result, args)
        # The original Host sorts the unordered SQLite result by ordinal before
        # checking the selected key, capacity and bytes. Preserve that binding.
        if result is not None:
            result = sorted(result, key=lambda row: row[0])
    return _physical_read_digest(result)


OWNED_READ_TAPE = 'local-sqlite-read/1'
_MAX_READ_PROGRAM_BYTES = 16 * 1024 * 1024


def validate_owned_read(event, expected_scope):
    if len(event) != 5:
        raise ValueError('Invalid original physical SQLite read event')
    scope, method, args, options, result = event
    selected = _READ_METHODS.get(method) if type(method) is str else None
    if scope != expected_scope or selected is None or type(args) not in (list, tuple) or type(options) is not dict:
        raise ValueError('Foreign original physical SQLite read operation')
    if method in _BUNDLED_READS and scope not in ('read', 'write'):
        raise ValueError('Original bundled SQLite read requires its owned transaction')
    _, _, _, _, types, flags = selected
    if method == 'matches_saved_delivery_source' and len(args) == 1:
        types = (tuple,)
    if len(args) != len(types) or set(options) != set(flags) or any(type(value) is not bool for value in options.values()):
        raise ValueError('Physical SQLite read bindings differ from the original operation')
    if method == 'read_target_headers':
        keys, = args
        if type(keys) not in (list, tuple) or not 0 < len(keys) <= 8 or any(type(key) is not str for key in keys):
            raise ValueError('Invalid bounded target header relation')
        args = (tuple(keys),)
    if method == 'first_metadata_fence_difference':
        members, limit = args
        if type(members) not in (tuple, list) or not 1 <= len(members) <= 11:
            raise ValueError('Invalid original Local metadata fence members')
        if any(type(row) not in (tuple, list) or len(row) != 3 or type(row[0]) is not str
               or type(row[1]) is not int or not 0 <= row[1] <= 2**63 - 1
               or type(row[2]) is not bytes for row in members):
            raise ValueError('Invalid original Local metadata fence binding')
        args = (tuple(tuple(row) for row in members), limit)
    if method in _BUNDLED_READS:
        args = _bundled_read_bindings(method, args)
    if any(not _valid_binding(value, expected) for value, expected in zip(args, types, strict=True)):
        raise ValueError('Original SQLite physical read binding type changed')
    if type(result) is not str or re.fullmatch(r'[a-f0-9]{64}', result) is None:
        raise ValueError('Missing original SQLite physical read result digest')
    return scope, method, args, options, result


def replay_owned_read(owner, event):
    scope, method, args, options, expected = event
    if owner._connection.in_transaction != (scope != 'outside'):
        raise ValueError('Replayed SQLite read is outside its original transaction scope')
    original = getattr(owner, method)(*args, **options)
    if _owned_read_digest(method, original, args) != expected:
        raise ValueError('Replayed SQLite read differs from its original physical result')
    return original


def read_completed(connection, method, keys, args, options, result):
    active = _ACTIVE
    if active is not None and active.connection is connection and active.failure is None:
        try:
            scope = 'read' if active.mode == 'BEGIN' else 'write' if active.mode == 'BEGIN IMMEDIATE' else 'outside'
            if active.reads is not None:
                if len(active.reads) >= _MAX_STATEMENTS:
                    raise ValueError('Original SQLite read evidence exceeds its bound')
                kind = _READ_METHODS[method][0]
                if method == 'scan_range' and options['exact']:
                    kind = 'exact-range-body'
                if method in _BUNDLED_READS:
                    evidence = _bundled_read_evidence(method, result, args)
                elif method in _METADATA_READS:
                    evidence = {'found': int(result is not None), 'bodyBytes': 0, 'bodyMaterialized': False}
                else:
                    evidence = _read_row_evidence(kind, result)
                active.reads.append(dict(kind=kind, afterCommits=len(active.groups), transactionScope=scope,
                                         keys=[_bound_read_key(key) for key in keys], **evidence))
            if active.replay_reads:
                _, _, args, options, proof = validate_owned_read(
                    [scope, method, args, options, _owned_read_digest(method, result, args)], scope)
                entry = [scope, method, active.own_read_bindings(method, args), options, proof]
                if active.body_bundle_returns is not None and method in BODY_BUNDLE_METHODS:
                    rows = None if result is None else active.own_read_bindings(
                        method, tuple(sorted(result, key=lambda row: row[0])))
                    if active.body_bundle_returns.setdefault(proof, rows) != rows:
                        raise ValueError('Original SQLite bundle proof changed its rows')
                # Keep byte bindings only in this private in-memory program.
                active.read_bytes_recorded += len(json.dumps(entry, separators=(',', ':'),
                                                              default=lambda body: len(body)).encode()) + 1
                if active.read_bytes_recorded > _MAX_READ_PROGRAM_BYTES:
                    raise ValueError('Original SQLite read tape binding limit exceeded')
                active.timeline.append(('owned-read', None, ['owned-read', *entry]))
        except Exception:
            active.failure = 'Original SQLite read could not be bound to the physical scope'
    return result


def _selected_read_returns(tree, *, extended):
    database, = (node for node in tree.body if isinstance(node, ast.ClassDef) and node.name == '_SQLiteByteDatabase')
    methods = {node.name: node for node in database.body if isinstance(node, ast.FunctionDef)}
    selected = dict(_PHYSICAL_READS)
    bundled = _BUNDLED_READS.keys() & methods.keys()
    if bundled:
        if bundled != _BUNDLED_READS.keys() - {_SAVED_BODY_BUNDLE} and bundled != _BUNDLED_READS.keys():
            raise ValueError('Original bundled SQLite read owner inventory changed')
        if 'read_target_headers' in methods:
            raise ValueError('Original bundled SQLite read owner inventory changed')
        constants = {node.targets[0].id: node.value.value for node in tree.body
                     if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name)
                     and isinstance(node.value, ast.Constant) and node.targets[0].id in _CURRENT_READ_LIMITS}
        if constants != _CURRENT_READ_LIMITS:
            raise ValueError('Original SQLite comparison input bounds changed')
        bundle_keys, = (node for node in tree.body if isinstance(node, ast.Assign) and len(node.targets) == 1
                        and isinstance(node.targets[0], ast.Name) and node.targets[0].id == '_TERMINAL_BODY_BUNDLE_KEYS')
        if ast.unparse(bundle_keys.value) != '_TARGET_READ_KEYS + 2':
            raise ValueError('Original SQLite target body bundle bound changed')
        del selected['read_target_headers']
        selected.update((name, _BUNDLED_READS[name]) for name in bundled)
        source_match = 'matches_saved_delivery_source'
        match_parameters = [arg.arg for arg in methods[source_match].args.args]
        exact = _SAVED_BODY_BUNDLE in bundled
        if match_parameters != (['self', 'source'] if exact else ['self', 'run', 'index']):
            raise ValueError('Original Saved SQLite Run comparison binding changed')
        if exact:
            selected[source_match] = ('saved-delivery-source-comparison', '(source[0][0], source[1][0])',
                                      '(_actql_capture.own_saved_source(source),)', '{}', (tuple,), ())
    if extended:
        selected.update(_CAPACITY_READS)
        if _METADATA_READS.keys() & methods.keys():
            selected.update(_METADATA_READS)
    if not selected.keys() <= methods.keys():
        raise ValueError('Original physical SQLite read owner inventory changed')
    for method, (_, keys, args, options, _, _) in selected.items():
        returns = [value for value in ast.walk(methods[method]) if isinstance(value, ast.Return)]
        expected = (1 if bundled else 3) if method in _METADATA_READS else (
            2 if method == '_namespace_usage' else _BUNDLED_RETURNS.get(method, 1))
        if len(returns) != expected:
            raise ValueError('Original physical SQLite read return changed')
        for node in returns:
            yield node, method, keys, args, options


def stage_physical_owner(body, *, extended=False):
    """Project both original cursor returns before first import; leave the SDK wheel untouched."""
    tree = ast.parse(body)
    original = ast.dump(tree)
    owner, = (node for node in tree.body if isinstance(node, ast.ClassDef) and node.name == '_TrackedSQLiteConnection')
    method, = (node for node in owner.body if isinstance(node, ast.FunctionDef) and node.name == 'execute')
    expected = ast.dump(ast.parse('super().execute(sql, parameters)', mode='eval').body)
    returns = [node for node in ast.walk(method) if isinstance(node, ast.Return)]
    if len(returns) != 2 or any(ast.dump(node.value) != expected for node in returns):
        raise ValueError('Original SQLite cursor ownership changed')
    for node in returns:
        wrapper = ast.parse('_actql_capture.completed(self, sql, parameters, None)',mode='eval').body
        wrapper.args[-1] = node.value
        node.value = wrapper
    guard = ast.parse('try:\n    pass\nexcept BaseException:\n    _actql_capture.note_refusal(self)\n    raise').body[0]
    guard.body = method.body
    method.body = [guard]
    for node, method, keys, args, options in _selected_read_returns(tree, extended=extended):
        call = f'_actql_capture.read_completed(self._connection, {method!r}, {keys}, {args}, {options}, None)'
        witness = ast.parse(call, mode='eval').body
        witness.args[-1] = node.value
        node.value = witness
    owner.body.append(ast.parse('_actql_structural_capture = _actql_capture').body[0])
    offset = next(i for i, node in enumerate(tree.body) if isinstance(node, ast.Import))
    tree.body.insert(offset,ast.parse('import python_sqlite_owner_capture as _actql_capture').body[0])
    projected = (ast.unparse(ast.fix_missing_locations(tree)) + '\n').encode()
    recovered = ast.parse(projected)
    recovered.body.pop(offset)
    current, = (node for node in recovered.body if isinstance(node, ast.ClassDef) and node.name == owner.name)
    current.body.pop()
    execute, = (node for node in current.body if isinstance(node, ast.FunctionDef) and node.name == 'execute')
    guard, = execute.body
    execute.body = guard.body
    for node in ast.walk(execute):
        if isinstance(node, ast.Return):
            node.value = node.value.args[-1]
    for node, *_ in _selected_read_returns(recovered, extended=extended):
        node.value = node.value.args[-1]
    if ast.dump(recovered) != original:
        raise ValueError('Cursor capture moved outside the original SQLite owner boundary')
    return projected


# Each entry names the identity already observed by the original file owner.
# Directory facts distinguish source and destination of a retained handoff.
_FILE_SITES = {
    'sync_area_creation': {('fsync', 'self._observation_root()'): ('self._identity', 1)},
    'sync_creation': {('fsync', 'root'): ('self._identity', 1)},
    'advance_adoption': {
        ('link', 'cursor.original_name'): ('cursor.identity', 1),
        ('fsync', 'target'): ('cursor.target._identity', 2),
        ('fsync', 'origin'): ('self._identity', 2),
        ('unlink', 'cursor.original_name'): ('cursor.identity', 1),
    },
    'append': {('write', 'value.descriptor'): ('value.identity', 1)},
    'sync': {('fsync', 'value.descriptor'): ('value.identity', 1)},
    'advance_snapshot': {('pread', 'value.descriptor'): ('value.identity', 1)},
    'advance_finalization': {
        ('fsync', 'value.descriptor'): ('value.identity', 1),
        ('link', 'cursor.original_name'): ('value.identity', 1),
        ('fsync', 'root'): ('self._identity', 2),
        ('unlink', 'cursor.original_name'): ('value.identity', 1),
    },
    'read_original': {('pread', 'reader.descriptor'): ('reader.identity', 1)},
    'close_original': {('close', 'reader.descriptor'): ('reader.identity', 1)},
    'read_reader': {('pread', 'reader.descriptor'): ('reader.finalization.file.identity', 1)},
    'close_reader': {('close', 'reader.descriptor'): ('reader.finalization.file.identity', 1)},
    '_stop_writer_descriptor': {('close', 'value.descriptor'): ('value.identity', 1)},
    'close': {('close', 'self._descriptor'): ('self._identity', 1)},
}
_FILE_OPERATIONS = {'write', 'pread', 'fsync', 'link', 'unlink', 'close'}


def _file_identity(identity):
    if identity is None or any(type(value) is not int or value < 0 for value in (identity.device, identity.inode)):
        raise ValueError('Original file identity is unavailable')
    return identity.device, identity.inode


def file_completed(site, action, result, identity, descriptor, requested, offset, roots):
    active = _ACTIVE
    if active is not None and active.failure is None:
        try:
            active.file_calls += 1
            if active.file_calls > _MAX_FILE_CALLS:
                raise ValueError('Original file event limit exceeded')
            observation = {'site': site}
            if descriptor is not None:
                observation['descriptor'] = descriptor
            if action == 'write':
                observation['writtenBytes'] = result
            elif action == 'pread':
                observation.update(readBytes=len(result), requestedBytes=requested, offset=offset)
            elif roots:
                observation['roots'] = [_file_identity(root) for root in roots]
            active.timeline.append(('file', _file_identity(identity), action, observation))
        except Exception:
            active.failure = 'Original file operation cannot be bound to the SQLite tape'
    return result


def _file_calls(method):
    for node in ast.walk(method):
        if (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                and isinstance(node.func.value, ast.Name) and node.func.value.id == 'os'
                and node.func.attr in _FILE_OPERATIONS):
            yield node


def _file_witness(method, action, call, identity):
    first = ast.unparse(call.args[0])
    # Do not execute an expression such as self._observation_root() again.
    descriptor = first if isinstance(call.args[0], (ast.Attribute, ast.Name)) and action not in ('link', 'unlink') else 'None'
    requested = ast.unparse(call.args[1]) if action == 'pread' else 'None'
    offset = ast.unparse(call.args[2]) if action == 'pread' else 'None'
    roots = '()'
    if action in ('link', 'unlink'):
        if action == 'link' and method == 'advance_adoption':
            roots = '(self._identity, cursor.target._identity)'
        elif action == 'link':
            roots = '(self._identity, self._identity)'
        else:
            roots = '(self._identity,)'
    return ast.parse(f'_actql_capture.file_completed({method!r}, {action!r}, None, {identity}, '
                     f'{descriptor}, {requested}, {offset}, {roots})', mode='eval').body


def stage_file_owner(body):
    """Project the original LocalFileRoot POSIX calls without touching os."""
    tree = ast.parse(body)
    original = ast.dump(tree)
    root, = (node for node in tree.body if isinstance(node, ast.ClassDef) and node.name == 'LocalFileRoot')
    methods = {node.name: node for node in root.body if isinstance(node, ast.FunctionDef)}
    used = Counter()
    for method in methods.values():
        for call in list(_file_calls(method)):
            action = call.func.attr
            key = (action, ast.unparse(call.args[0]))
            selected = _FILE_SITES.get(method.name, {}).get(key)
            if selected is None:
                raise ValueError('Original LocalFileRoot operation changed')
            used[method.name, key] += 1
            witness = _file_witness(method.name, action, call, selected[0])
            witness.args[2] = ast.Call(func=call.func, args=call.args, keywords=call.keywords)
            call.func, call.args, call.keywords = witness.func, witness.args, []
    expected = {(method, key): count for method, choices in _FILE_SITES.items()
                for key, (_, count) in choices.items()}
    if used != expected:
        raise ValueError('Original LocalFileRoot operation inventory changed')
    offset = next(i for i, node in enumerate(tree.body) if isinstance(node, ast.Import))
    tree.body.insert(offset, ast.parse('import python_sqlite_owner_capture as _actql_capture').body[0])
    projected = (ast.unparse(ast.fix_missing_locations(tree)) + '\n').encode()
    recovered = ast.parse(projected)
    recovered.body.pop(offset)
    restored = 0
    for node in list(ast.walk(recovered)):
        if (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                and isinstance(node.func.value, ast.Name) and node.func.value.id == '_actql_capture'
                and node.func.attr == 'file_completed'):
            syscall = node.args[2]
            node.func, node.args, node.keywords = syscall.func, syscall.args, syscall.keywords
            restored += 1
    if restored != sum(expected.values()) or ast.dump(recovered) != original:
        raise ValueError('File capture moved outside the original LocalFileRoot boundary')
    return projected


def current_files_checked(receiver):
    active = _ACTIVE
    if active is None or active.failure is not None:
        return
    for role, original in active.current_owners.items():
        if receiver is original:
            group = active.current_files[0]['groups'][role]
            if set(receiver._files) != set(group['members']) or group['observations'] >= _MAX_FILE_CALLS:
                active.failure = 'Physical Host current receiver changed membership or exceeded its observation bound'
                return
            group['observations'] += 1
            scope = {None: 'outside', 'BEGIN': 'read', 'BEGIN IMMEDIATE': 'write'}[active.mode]
            active.timeline.append(('current-file', role, scope))
            return


def stage_host_file_owner(body):
    """Observe completed checks inside the original installed Host file method."""
    tree = ast.parse(body)
    original = ast.dump(tree)
    owner, = (node for node in tree.body if isinstance(node, ast.ClassDef) and node.name == 'LocalHostFiles')
    method, = (node for node in owner.body if isinstance(node, ast.FunctionDef) and node.name == '_observe_current_files')
    if ast.unparse(method.body[-1]) != ("for value, snapshot in zip(originals, observed, strict=True):\n"
            "    if snapshot is not value.snapshot and snapshot != value.snapshot:\n"
            "        raise ValueError('Original Local Host saved file changed')"):
        raise ValueError('Physical Host file check completion moved')
    if any(isinstance(node, ast.Return) for node in ast.walk(method)):
        raise ValueError('Physical Host file check no longer has one successful exit')
    observer = ast.parse('_actql_capture.current_files_checked(self)').body[0]
    insertion = next(i for i, node in enumerate(tree.body) if isinstance(node, ast.Import)
                     or isinstance(node, ast.ImportFrom) and node.module != '__future__')
    tree.body.insert(insertion, ast.parse('import python_sqlite_owner_capture as _actql_capture').body[0])
    method.body.append(observer)
    projected = (ast.unparse(ast.fix_missing_locations(tree)) + '\n').encode()
    recovered = ast.parse(projected)
    recovered.body.pop(insertion)
    restored_owner, = (node for node in recovered.body if isinstance(node, ast.ClassDef) and node.name == 'LocalHostFiles')
    restored_method, = (node for node in restored_owner.body if isinstance(node, ast.FunctionDef)
                        and node.name == '_observe_current_files')
    if ast.dump(restored_method.body.pop()) != ast.dump(observer) or ast.dump(recovered) != original:
        raise ValueError('Current file capture moved outside the original LocalHostFiles boundary')
    return projected


def result_sink_boundary(kind, owner, value=None, retained=None):
    active = _ACTIVE
    if active is None or not active.result_sink or active.failure is not None:
        return
    try:
        host = owner._host if kind == 'transport' else owner._result._run._client._local_host
        if host._installation._store._connection is not active.connection or active.connection.in_transaction:
            raise ValueError('Public Result sink is outside the original closed SQLite frame')
        active.sink_events += 1
        if active.sink_events > 64:
            raise ValueError('Public Result sink events exceeded the original bound')
        if kind == 'transport':
            if type(value) is not bytes or not 0 < len(value) <= 65536:
                raise ValueError('Public Result delivered a foreign transport value')
            if value == b'\x1e':
                kind, detail = 'marker', {'sha256': sha256(value).hexdigest(), 'bytes': len(value)}
            else:
                active.sink_digest.update(value)
                kind, detail = 'data', {'sha256': active.sink_digest.hexdigest(), 'bytes': len(value)}
        else:
            detail = {'attemptIdSha256': sha256(owner.attempt_id.encode('ascii')).hexdigest(), 'rows': owner.rows_yielded}
            if kind == 'aggregate-return':
                detail.update(retainedBytes=retained, rowsSha256=sha256(json.dumps(
                    value, ensure_ascii=False, separators=(',', ':')).encode('utf-8')).hexdigest())
        active.timeline.append(('result-sink', kind, detail))
    except Exception:
        active.failure = 'Could not account for the original public Result sink'


def _stage_result_sink(body, anchors):
    selected = body
    for original, projected in anchors:
        if selected.count(original) != 1 or projected in selected:
            raise ValueError('Original public Result sink boundary changed')
        selected = selected.replace(original, projected)
    restored = selected
    for original, projected in reversed(anchors):
        if restored.count(projected) != 1:
            raise ValueError('Projected public Result sink witness is not unique')
        restored = restored.replace(projected, original)
    if restored != body:
        raise ValueError('Could not reconstruct original public Result sink source')
    return selected


def result_precommit_checked(owner, phase):
    active = _ACTIVE
    if active is None or not active.result_sink or active.failure is not None:
        return
    binding = owner._observation._binding
    reader = binding._observed_reader
    if (active.mode != 'BEGIN IMMEDIATE' or not active.connection.in_transaction
            or binding._store._connection is not active.connection
            or binding._source is not active.current_owners['source']
            or binding._state is not active.current_owners['state']
            or reader is None or reader.owner is not binding._store):
        active.failure = 'Original Result precommit left its bound Host and write transaction'
        return
    origin = 'saved' if owner._observation._projection._saved else 'live'
    active.timeline.append(('result-precommit', phase, sum(active.current.values()), origin))


def stage_result_precommit_owner(body):
    """Record a successful first and terminal validation at their original exits."""
    tree = ast.parse(body)
    delivery, = (node for node in tree.body
                 if isinstance(node, ast.ClassDef) and node.name == 'OriginalSDKDeliveryStore')
    for method_name, validation in (
            ('persist', 'validate_publication_sdk_read_delivery_storage'),
            ('persist_original_terminal', 'produce_publication_sdk_terminal_storage')):
        method, = (node for node in delivery.body if isinstance(node, ast.FunctionDef) and node.name == method_name)
        precommit, = (node for node in ast.walk(method)
                      if isinstance(node, ast.FunctionDef) and node.name == 'before_commit')
        calls = sorted((node for node in ast.walk(precommit) if isinstance(node, ast.Call)),
                       key=lambda node: (node.lineno, node.col_offset))
        names = [ast.unparse(node.func) for node in calls]
        validation = 'self._core.' + validation
        phase_check = 'check_reader' if method_name == 'persist' else 'confirm_reader'
        physical_check = next((node for node in ast.walk(method)
                               if isinstance(node, ast.FunctionDef) and node.name == phase_check), None)
        if physical_check is None:
            expected = [validation, 'observation._validate_facts']
        else:
            reader_calls = [ast.unparse(node.func) for node in ast.walk(physical_check) if isinstance(node, ast.Call)]
            saved_check = 'self._observe_saved_material' if method_name == 'persist' else 'self._observe_bound_material'
            if (reader_calls.count('observation._validate_facts') != 1
                    or reader_calls.count(saved_check) != 1):
                raise ValueError('Original SDK delivery precommit lost its selected reader check')
            expected = [phase_check, validation, phase_check] if method_name == 'persist' else [validation, phase_check]
        relevant = {validation, phase_check, 'observation._validate_facts'}
        if [name for name in names if name in relevant] != expected:
            raise ValueError('Original SDK delivery precommit validation moved')
    imports = b'from collections.abc import Callable\n'
    first = (b"                            raise RuntimeError('Original SDK delivery storage is closing')\n"
             b'                    def inspect(reader: _NamespaceReader, take: Callable[[], None]) -> None:\n')
    terminal = (b"                            raise RuntimeError('Original SDK terminal Store is closing')\n"
                b'                    def inspect(reader: _NamespaceReader, take: Callable[[], None]) -> None:\n')
    return _stage_result_sink(body, (
        (imports, imports + b'import python_sqlite_owner_capture as _actql_capture\n'),
        (first, first.replace(b'                    def inspect',
            b"                        _actql_capture.result_precommit_checked(self, 'first')\n"
            b'                    def inspect')),
        (terminal, terminal.replace(b'                    def inspect',
            b"                        _actql_capture.result_precommit_checked(self, 'terminal')\n"
            b'                    def inspect')),
    ))


def publication_commit_authorized(binding, fact, allowed):
    active = _ACTIVE
    if active is None or not active.result_sink or fact.stage != 'commit' or active.failure is not None:
        return
    reader = binding._observed_reader
    if (active.mode != 'BEGIN IMMEDIATE' or not active.connection.in_transaction
            or binding._store._connection is not active.connection
            or binding._source is not active.current_owners['source'] or binding._state is not active.current_owners['state']
            or reader is None or reader.owner is not binding._store):
        active.failure = 'Original publisher commit left its bound Host and write transaction'
        return
    active.timeline.append(('publication-authority', sum(active.current.values()), {
        'stage': fact.stage, 'namespaceId': fact.namespace_id, 'authorityScopeCid': fact.authority_scope_cid,
        'runDefinitionCid': fact.run_definition_cid, 'requestCid': fact.publication_request_cid,
        'indexCid': fact.public_index_entry_cid, 'allowed': allowed,
    }))


def stage_publication_commit_owner(body):
    return _stage_result_sink(body, (
        (b'import hashlib\n', b'import hashlib\nimport python_sqlite_owner_capture as _actql_capture\n'),
        (b"            return fact.namespace_id == 'local'\n",
         b"            allowed = fact.namespace_id == 'local'\n"
         b"            _actql_capture.publication_commit_authorized(self.binding, fact, allowed)\n"
         b"            return allowed\n"),
    ))


def stage_result_transport(body):
    # A Saved EOF marker has crossed terminal COMMIT and is consumed locally.
    # Observe the same original yield whether or not it performs another check.
    checked = b'                self._check_transfer_current()\n'
    if b'        self._public_terminal = False\n' in body:
        checked = (b'                if not (self._public_terminal and self._terminal_committed):\n'
                   b'                    self._check_transfer_current()\n')
    yielded = b'                yield payload\n'
    return _stage_result_sink(body, (
        (b'import httpx\n', b'import httpx\nimport python_sqlite_owner_capture as _actql_capture\n'),
        (checked + yielded, checked
         + b"                _actql_capture.result_sink_boundary('transport', self, payload)\n" + yielded),
    ))


def stage_result_reader(body):
    terminal = (b'            check()\n        except Exception:\n'
                b"            raise ClientError('ReadOutcomeUnknown', attempt_id=self.attempt_id, rows_yielded=rows) from None\n")
    saved_terminal = b'self._terminal_saved_stream' in body
    verified = (b'            await reader._verify_terminal(aggregate=True)\n' if saved_terminal else
                b'        reader._verify_terminal(aggregate=True)\n')
    returned = b'        return result\n'
    anchors = [
        (b'import uuid\n', b'import uuid\nimport python_sqlite_owner_capture as _actql_capture\n'),
        (verified + returned, verified
         + b"        _actql_capture.result_sink_boundary('aggregate-return', reader, result, retained)\n" + returned),
        (terminal, terminal + b'        if aggregate:\n'
         b"            _actql_capture.result_sink_boundary('current-confirmed', self)\n"),
    ]
    if saved_terminal:
        reader, = (node for node in ast.parse(body).body
                   if isinstance(node, ast.ClassDef) and node.name == 'AsyncReader')
        finish, = (node for node in reader.body if isinstance(node, ast.AsyncFunctionDef)
                   and node.name == '_finish_saved_terminal')
        calls = sorted((node for node in ast.walk(finish) if isinstance(node, ast.Call)),
                       key=lambda node: (node.lineno, node.col_offset))
        names = ['stream._finish_public_terminal', 'client._release_response']
        if [ast.unparse(call.func) for call in calls if ast.unparse(call.func) in names] != names:
            raise ValueError('Original Saved Result terminal return lost its current or release boundary')
        saved = (b'        if saved_stream is not None:\n'
                 b'            await self._finish_saved_terminal(saved_stream, rows)\n')
        anchors.append((saved + b'            return\n',
                        saved + b'            if aggregate:\n'
                        b"                _actql_capture.result_sink_boundary('current-confirmed', self)\n"
                        b'            return\n'))
    return _stage_result_sink(body, anchors)
