"""Mechanical operations on the existing LocalByteStore's one physical DB.

No SQL-string execution interface is offered to another backend. The existing
Store retains its original identity, transaction, fences, capacity decisions,
callback loans and failure custody. These observations issue none of those.
"""
from __future__ import annotations

import sqlite3
from collections.abc import Callable
from functools import cache
from struct import pack, pack_into
from typing import Any, Literal as _Literal, Protocol, cast

from . import _local_sqlite_format_generated as _sqlite_format


_SQLITE_STATEMENT_CACHE = 64
_TARGET_READ_KEYS = 8
# Terminal validation includes the Sealed record and allocation before its eight rows.
_STAGED_DELIVERY_BODY_BUNDLE_KEYS = _TARGET_READ_KEYS + 2
_TARGET_READ_KEY_BYTES = 8192
# Ordinary Host fences hold adoption, a settings manifest and up to eight
# selected files, and the existing submission epoch.
_METADATA_FENCE_KEYS = 11
_PUBLICATION_FENCE_BATCH = 16
_EXACT_INVENTORY_MEMBERS = 9


def _record_address(key: str) -> tuple[str, str]:
    """Decode the adapter's in-memory key into the canonical SQLite key pair."""
    prefix = 'namespace:'
    if not key.startswith(prefix):
        return '', key
    extent_text, separator, rest = key[len(prefix):].partition(':')
    if (not separator or not 1 <= len(extent_text) <= 3
            or not extent_text.isascii() or not extent_text.isdecimal()
            or extent_text.startswith('0')):
        raise ValueError('Invalid Local physical record address')
    extent = int(extent_text)
    encoded = rest.encode('utf-8')
    if extent > 512 or encoded[extent:extent + 1] != b':':
        raise ValueError('Invalid Local physical record address')
    return encoded[:extent].decode('utf-8'), encoded[extent + 1:].decode('utf-8')


def _namespace_range(lower: str, upper: str) -> tuple[str, str, str]:
    namespace, cursor = _record_address(lower)
    prefix = f'namespace:{len(namespace.encode("utf-8"))}:{namespace}:'
    if not namespace or upper != prefix[:-1] + ';':
        raise ValueError('Invalid Local physical namespace range')
    return namespace, cursor, prefix


_SCAN_RECORD_SQL = {
    relation: f"""SELECT
        CASE WHEN length(CAST(record_key AS BLOB)) <= ? THEN record_key END,
        revision, CASE WHEN length(body) <= ? THEN body END,
        typeof(body), length(body)
        FROM main.actql_records WHERE namespace = ? AND record_key {relation} ?
        ORDER BY record_key COLLATE BINARY LIMIT 1"""
    for relation in ('=', '>=', '>')
}
_SCAN_NAME_SQL = {
    relation: f"""SELECT
        CASE WHEN length(CAST(record_key AS BLOB)) <= ? THEN record_key END,
        revision, typeof(body), length(body)
        FROM main.actql_records WHERE namespace = ? AND record_key {relation} ?
        ORDER BY record_key COLLATE BINARY LIMIT 1"""
    for relation in ('>=', '>')
}

_PHYSICAL_BODY_CONTROL = 16
_PHYSICAL_BODY_SLOT = 32
_PHYSICAL_BODY_UNFUNDED_REPLY = pack('<IIq', 3, 0, _PHYSICAL_BODY_CONTROL)


class _PhysicalBodyWindowUnfunded(Exception):
    """The selected transfer would exceed the original physical Read budget."""

def _encode_physical_body_batch(
        rows: list[tuple[object, ...]] | None, keys: tuple[bytes, ...], capacity: int,
) -> bytes | bytearray:
    """Encode the Common body reply without copying an unavailable suffix."""
    if capacity < _PHYSICAL_BODY_CONTROL:
        raise ValueError('Missing original Local body batch control')
    if rows is None:
        return pack('<IIq', 2, 0, _PHYSICAL_BODY_CONTROL)
    required = _PHYSICAL_BODY_CONTROL + len(rows) * _PHYSICAL_BODY_SLOT
    for index, (ordinal, status, generation, extent, _required, body) in enumerate(rows):
        if (type(ordinal) is not int or ordinal != index or type(status) is not int
                or status not in (0, 1, 2, 3)):
            raise ValueError('Invalid original Local body batch row')
        if status == 1:
            if (type(generation) is not int or generation < 0
                    or type(extent) is not int or extent < 0):
                raise ValueError('Invalid original Local body batch geometry')
            required += len(keys[ordinal]) + extent
        elif (generation, extent, body) != (None, None, None):
            raise ValueError('Original Local body batch refusal supplied bytes')
    if any(type(row[4]) is not int or row[4] != required for row in rows):
        raise ValueError('Inexact original Local body batch extent')
    if required > capacity:
        if any(row[5] is not None for row in rows):
            raise ValueError('Over-budget original Local body batch supplied bytes')
        return pack('<IIq', 1, 0, required)
    reply = bytearray(required)
    pack_into('<IIq', reply, 0, 0, len(rows), required)
    offset = _PHYSICAL_BODY_CONTROL
    for ordinal, (_ordinal, status, generation, extent, _required, body) in enumerate(rows):
        if status == 1:
            key = keys[ordinal]
            if type(body) is not bytes or len(body) != extent:
                raise ValueError('Incomplete original Local body batch body')
            pack_into('<IIqqq', reply, offset, ordinal, status, generation, len(key), extent)
            offset += _PHYSICAL_BODY_SLOT
            reply[offset:offset + len(key)] = key
            offset += len(key)
            reply[offset:offset + len(body)] = body
            offset += len(body)
        else:
            pack_into('<IIqqq', reply, offset, ordinal, status, 0, 0, 0)
            offset += _PHYSICAL_BODY_SLOT
    if offset != required:
        raise ValueError('Incomplete original Local body batch response')
    return reply


# The Common physical response has a fixed control (16 bytes) and a
# positional slot (32 bytes). Only present prefix members carry key and body.
@cache
def _physical_body_batch_sql(count: int, guards: int, *, prepaid: bool) -> str:
    requested = ', '.join(f'({ordinal}, ?, ?, ?, ?)' for ordinal in range(count))
    if guards:
        expected = ', '.join('(?, ?, ?, ?)' for _ in range(guards))
        source = f"""guarded(namespace, record_key, revision, body) AS (VALUES {expected}),
            source AS MATERIALIZED (
                SELECT NOT EXISTS (
                    SELECT 1 FROM guarded
                    LEFT JOIN main.actql_records AS stored
                      ON stored.namespace = guarded.namespace AND stored.record_key = guarded.record_key
                    WHERE stored.record_key IS NULL OR typeof(stored.revision) <> 'integer'
                        OR stored.revision <> guarded.revision OR typeof(stored.body) <> 'blob'
                        OR stored.body <> guarded.body
                ) AS matches
            )"""
    else:
        source = 'source AS (SELECT 1 AS matches)'
    usable = "typeof(stored.revision) = 'integer' AND stored.revision >= 0 AND typeof(stored.body) = 'blob'"
    point = f"""requested.ordinal, requested.namespace, requested.record_key, requested.key_bytes, stored.revision,
        CASE WHEN typeof(stored.body) = 'blob' THEN length(stored.body) END AS extent,
        CASE WHEN stored.record_key IS NULL THEN 0
             WHEN NOT ({usable}) THEN 2
             WHEN length(stored.body) > body_limit THEN 3
             ELSE 1 END AS status"""
    lookup = """LEFT JOIN main.actql_records AS stored
        ON stored.namespace = requested.namespace AND stored.record_key = requested.record_key"""
    if prepaid:
        # Enter the next point only after this one admits its geometry. The
        # paid worst case lets this same cursor provide the body immediately.
        observed = f"""walk(ordinal, namespace, record_key, key_bytes, revision, extent, status, body) AS (
            SELECT -1, NULL, NULL, NULL, NULL, NULL, 0, NULL FROM source WHERE matches = 1
            UNION ALL
            SELECT {point}, CASE WHEN {usable} AND length(stored.body) <= body_limit THEN stored.body END
            FROM walk CROSS JOIN requested ON requested.ordinal = walk.ordinal + 1
            {lookup}
            WHERE walk.status < 2
        ), prefix AS MATERIALIZED (SELECT * FROM walk WHERE ordinal >= 0)"""
        body = 'prefix.body'
    else:
        observed = f"""headers AS MATERIALIZED (
            SELECT {point}
            FROM (SELECT 1 FROM source WHERE matches = 1) CROSS JOIN requested
            {lookup}
        ), prefix AS MATERIALIZED (
            SELECT * FROM headers
            WHERE ordinal <= COALESCE((SELECT MIN(ordinal) FROM headers WHERE status >= 2), {count - 1})
        )"""
        body = """(SELECT body FROM main.actql_records AS original
                   WHERE original.namespace = prefix.namespace AND original.record_key = prefix.record_key)"""
    cte = 'WITH RECURSIVE' if prepaid else 'WITH'
    return f"""{cte} {source}, requested(ordinal, namespace, record_key, body_limit, key_bytes) AS (VALUES {requested}),
        {observed}, geometry AS (
            SELECT 16 + COALESCE(SUM(32 + CASE WHEN status = 1 THEN key_bytes + extent ELSE 0 END), 0)
                AS required, COALESCE(SUM(CASE WHEN status = 1 THEN extent ELSE 0 END), 0)
                AS payload_bytes FROM prefix
        ), response AS (
            SELECT ordinal, status,
                CASE WHEN status = 1 THEN revision END AS revision,
                CASE WHEN status = 1 THEN extent END AS extent,
                required,
                CASE WHEN status = 1 AND required <= ? AND payload_bytes <= ? THEN {body} END AS body
            FROM prefix CROSS JOIN geometry
        )
        SELECT matches, ordinal, status, revision, extent, required, body
        FROM source LEFT JOIN response ON matches = 1 ORDER BY ordinal"""


_ORIGINAL_FENCE_DIFFERENCE = """CASE
    WHEN stored.record_key IS NULL THEN 'changed'
    WHEN typeof(stored.revision) != 'integer' OR stored.revision < 0
        OR typeof(stored.body) != 'blob' OR length(stored.body) > {maximum} THEN 'malformed'
    WHEN stored.revision != expected.revision OR stored.body != expected.body THEN 'changed'
END"""


_ORIGINAL_FENCE_SQL = tuple(
    """WITH expected(ordinal, namespace, record_key, revision, body) AS (VALUES """
    + ', '.join(f'({ordinal}, ?, ?, ?, ?)' for ordinal in range(count))
    + f""")
        SELECT {_ORIGINAL_FENCE_DIFFERENCE.format(maximum="?")} AS difference
        FROM expected
        LEFT JOIN main.actql_records AS stored
          ON stored.namespace = expected.namespace AND stored.record_key = expected.record_key
        WHERE difference IS NOT NULL ORDER BY expected.ordinal LIMIT 1"""
    for count in range(1, _PUBLICATION_FENCE_BATCH + 1)
)


# The held sealed row and its reservation are one physical comparison.
# Keep reservation refusal ahead of payload decoding at the same ordinal.
_RESERVED_PAYLOAD_FENCE_SQL = tuple(
    """WITH expected(ordinal, namespace, record_key, revision, body, capacity_namespace,
                      capacity_key, reserved_bytes, reserved_objects) AS (VALUES """
    + ', '.join(f'({ordinal}, ?, ?, ?, ?, ?, ?, ?, ?)' for ordinal in range(count))
    + """)
        SELECT CASE
            WHEN capacity.reservation_key IS NULL
                OR capacity.reserved_bytes != expected.reserved_bytes
                OR capacity.reserved_objects != expected.reserved_objects THEN 'changed'
            WHEN stored.record_key IS NULL THEN 'changed'
            WHEN typeof(stored.revision) != 'integer' OR stored.revision < 0
                OR typeof(stored.body) != 'blob' OR length(stored.body) > ? THEN 'malformed'
            WHEN stored.revision != expected.revision
                OR stored.body != expected.body THEN 'changed'
        END AS difference
        FROM expected
        LEFT JOIN main.actql_capacity AS capacity
            ON capacity.namespace = expected.capacity_namespace
            AND capacity.reservation_key = expected.capacity_key
        LEFT JOIN main.actql_records AS stored
          ON stored.namespace = expected.namespace AND stored.record_key = expected.record_key
        WHERE difference IS NOT NULL ORDER BY expected.ordinal LIMIT 1"""
    for count in range(1, _PUBLICATION_FENCE_BATCH + 1)
)


# The bounded namespace scans compare the admitted originals during their
# first access. Only ordinals outside the scans need an independent point
# comparison, including a selected row beyond an unexpected prefix.
_INSTALLATION_FENCE_DIFFERENCE = _ORIGINAL_FENCE_DIFFERENCE.format(
    maximum='(SELECT max_body FROM limits)')
_INSTALLATION_FENCE_SQL = tuple(
    """WITH expected(ordinal, namespace, record_key, revision, body) AS (VALUES """
    + ', '.join(f'({ordinal}, ?, ?, ?, ?)' for ordinal in range(count))
    + f"""),
        limits(max_body, adoption_namespace, adoption_start,
               settings_namespace, settings_start, settings_limit, settings_count) AS (VALUES (?, ?, ?, ?, ?, ?, ?)),
        adoption AS MATERIALIZED (
            SELECT expected.ordinal,
                CASE WHEN expected.ordinal IS NOT NULL THEN {_INSTALLATION_FENCE_DIFFERENCE} END AS difference
            FROM main.actql_records AS stored
            LEFT JOIN expected ON expected.namespace = stored.namespace AND expected.record_key = stored.record_key
            WHERE stored.namespace = (SELECT adoption_namespace FROM limits)
                AND stored.record_key >= (SELECT adoption_start FROM limits)
            ORDER BY stored.record_key COLLATE BINARY LIMIT 2
        ),
        settings AS MATERIALIZED (
            SELECT expected.ordinal,
                CASE WHEN expected.ordinal IS NOT NULL THEN {_INSTALLATION_FENCE_DIFFERENCE} END AS difference
            FROM main.actql_records AS stored
            LEFT JOIN expected ON expected.namespace = stored.namespace AND expected.record_key = stored.record_key
            WHERE stored.namespace = (SELECT settings_namespace FROM limits)
                AND stored.record_key >= (SELECT settings_start FROM limits)
            ORDER BY stored.record_key COLLATE BINARY LIMIT (SELECT settings_limit FROM limits)
        ),
        remaining AS MATERIALIZED (
            SELECT * FROM expected
            WHERE ordinal NOT IN (SELECT ordinal FROM adoption WHERE ordinal IS NOT NULL)
                AND ordinal NOT IN (SELECT ordinal FROM settings WHERE ordinal IS NOT NULL)
        ),
        differences AS (
            SELECT ordinal, difference FROM adoption
            UNION ALL SELECT ordinal, difference FROM settings
            UNION ALL
            SELECT expected.ordinal, {_INSTALLATION_FENCE_DIFFERENCE} AS difference
            FROM remaining AS expected
            LEFT JOIN main.actql_records AS stored
                ON stored.namespace = expected.namespace AND stored.record_key = expected.record_key
        ),
        observed AS MATERIALIZED (
            SELECT (SELECT difference FROM differences WHERE difference IS NOT NULL
                    ORDER BY ordinal LIMIT 1) AS difference
        )
        SELECT difference, CASE WHEN difference IS NULL THEN
            (SELECT count(*) FROM adoption) = 1
            AND (SELECT count(*) FROM settings) = (SELECT settings_count FROM limits)
        ELSE 0 END FROM observed"""
    for count in range(1, _METADATA_FENCE_KEYS + 1)
)


# Compare the ordered bounded key prefix without returning any member BLOB.
# The extra ordinal distinguishes an unexpected trailing row from a mismatch.
_ORDERED_INVENTORY_SQL = tuple(
    """WITH expected(ordinal, namespace, record_key, body, body_limit) AS (VALUES """
    + ', '.join(f'({ordinal}, ?, ?, ?, ?)' for ordinal in range(count))
    + """), found AS MATERIALIZED (
          SELECT namespace, record_key FROM main.actql_records
          WHERE namespace = ? AND record_key >= ?
          ORDER BY record_key COLLATE BINARY LIMIT """
    + str(count + 1)
    + """), ordered AS (
          SELECT namespace, record_key, row_number() OVER (ORDER BY record_key COLLATE BINARY) - 1 AS ordinal
          FROM found
        ), compared AS (
          SELECT actual.ordinal, CASE
            WHEN length(CAST(actual.record_key AS BLOB)) > ?
              OR typeof(stored.revision) <> 'integer' OR stored.revision < 0
              OR typeof(stored.body) <> 'blob'
              OR length(stored.body) > coalesce(expected.body_limit, ?) THEN 'row'
            WHEN actual.record_key = ? COLLATE BINARY THEN 'key'
            WHEN expected.ordinal IS NULL THEN 'incomplete'
            WHEN actual.namespace <> expected.namespace OR actual.record_key <> expected.record_key
              OR stored.revision <> 0 OR stored.body <> expected.body THEN 'changed'
          END AS issue
          FROM ordered AS actual
          JOIN main.actql_records AS stored
            ON stored.namespace = actual.namespace AND stored.record_key = actual.record_key
          LEFT JOIN expected ON expected.ordinal = actual.ordinal
        )
        SELECT (SELECT issue FROM compared WHERE issue IS NOT NULL ORDER BY ordinal LIMIT 1) AS issue,
               (SELECT count(*) FROM found) AS found_count"""
    for count in range(1, _EXACT_INVENTORY_MEMBERS + 1)
)

_InventoryIssue = _Literal['row', 'key', 'incomplete', 'changed']
_OrderedInventory = tuple[str, str, tuple[tuple[str, bytes, int], ...], int]
_ORDERED_INVENTORY_ISSUE_SQL = tuple(
    f"SELECT coalesce(issue, CASE WHEN found_count <> {count} THEN 'changed' END) FROM ({sql})"
    for count, sql in enumerate(_ORDERED_INVENTORY_SQL, 1)
)


def _inventory_parameters(
        namespace_start: str, namespace_end: str,
        expected: tuple[tuple[str, bytes, int], ...], last_body_limit: int) -> tuple[object, ...]:
    namespace, cursor, prefix = _namespace_range(namespace_start, namespace_end)
    return (*_record_parameters(expected), namespace, cursor, 4096 - len(prefix.encode('utf-8')),
            last_body_limit, cursor)


def _record_parameters(rows: tuple[tuple[str, *tuple[object, ...]], ...]) -> tuple[object, ...]:
    return tuple(value for key, *fields in rows for value in (*_record_address(key), *fields))


class _TrackedSQLiteConnection(sqlite3.Connection):
    """Retain the owned SQLite transaction state without a SQL trace."""

    __slots__ = ('_transaction_epoch', '_observation_eligible', '_encoding_eligible',
                 '_closed_invocation')

    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self._transaction_epoch = 0
        self._closed_invocation: Any = None
        detect_types = kwargs.get('detect_types', args[2] if len(args) > 2 else 0)
        self._observation_eligible = detect_types == 0
        self._encoding_eligible = False

    @property
    def _closed_statement_epoch(self) -> int:
        return self._transaction_epoch + self.total_changes

    def _qualify_encoding(self) -> None:
        # Only the Store calls this after publishing connection cleanup
        # custody. Constructor acquisition adds no fallible SQL observation.
        self._encoding_eligible = self.execute('PRAGMA encoding').fetchone() == ('UTF-8',)

    def _closed_eligible(self) -> bool:
        return self._observation_eligible and self._encoding_eligible

    def execute(self, sql: str, parameters: Any = (), /) -> sqlite3.Cursor:
        span = self._closed_invocation
        if span is not None and not span.suspended:
            try:
                span._guard_sql()
                return super().execute(sql, parameters)
            except BaseException as error:
                span._fail(error)
                raise span.failure
        return super().execute(sql, parameters)



_SQLITE_INTEGER_MAX = 2**63 - 1
_CATALOG = sorted(_sqlite_format.CATALOG, key=lambda entry: entry[1])
_PUBLICATION_CATALOG = sorted(_sqlite_format.PUBLICATION_CATALOG, key=lambda entry: entry[1])
_CATALOG_TABLES = tuple(name for kind, name, *_ in _CATALOG if kind == 'table')
_CATALOG_TEMP_SHADOW_SQL = (
    'SELECT 1 FROM temp.sqlite_schema WHERE name COLLATE NOCASE IN ('
    + ','.join('?' for _ in _CATALOG_TABLES) + ') LIMIT 1')

_RUN_DEFINITION_NAMESPACE = _sqlite_format.RUN_DEFINITION_NAMESPACE
_RUN_DEFINITION_EXPRESSION = _sqlite_format.RUN_DEFINITION_EXPRESSION
_RUN_DEFINITION_PREFIX = f'namespace:{len(_RUN_DEFINITION_NAMESPACE.encode("utf-8"))}:{_RUN_DEFINITION_NAMESPACE}:'
_RUN_DEFINITION_READ_SQL = (
    'SELECT CASE WHEN length(CAST(record_key AS BLOB)) <= ? THEN record_key END, '
    'revision, CASE WHEN length(body) <= ? THEN body END, '
    'typeof(body), length(body) FROM main.actql_records '
    'INDEXED BY actql_client_run_definition_unique '
    f"WHERE namespace = '{_RUN_DEFINITION_NAMESPACE}' AND {_RUN_DEFINITION_EXPRESSION} = ?")
_RUN_DEFINITION_INPUT_SQL = f'SELECT {_RUN_DEFINITION_EXPRESSION} FROM (SELECT ? AS body)'


_RUN_DEFINITION_PROBE = (
    "SELECT json_extract(json_extract('{\"run_definition\":\"{\\\"run_definition_cid\\\":\\\"probe\\\"}\"}',"
    "'$.run_definition'),'$.run_definition_cid')"
)

_MODEL_CALL_JOURNAL = 'client_model_call_originals'


class _PhysicalCapacityCollision(RuntimeError):
    """A different exact reservation is present; no row was removed/reissued."""


class _PhysicalCapacityExceeded(RuntimeError):
    """The selected physical Store limits refuse this reservation."""


class _PhysicalWriteNotApplied(RuntimeError):
    """The original SQLite mutation did not directly change one row."""


class _PhysicalWriteConflict(Exception):
    """The expected physical CAS generation did not match."""


class _PhysicalPrimaryKeyConflict(RuntimeError):
    """The physical INSERT primary key already exists."""


class _PhysicalRunDefinitionConflict(RuntimeError):
    """The current SQLite Run Definition unique index refused an INSERT."""

    def __init__(self, definition: str) -> None:
        super().__init__('Original Local Run Definition unique index refused the INSERT')
        self.definition = definition


def _require_write_applied(cursor: sqlite3.Cursor) -> None:
    if cursor.rowcount != 1:
        raise _PhysicalWriteNotApplied('Original Local SQLite write did not change exactly one row')


class _PhysicalByteDatabase(Protocol):
    @property
    def in_transaction(self) -> bool: ...
    def begin_read(self) -> None: ...
    def finish_read(self) -> None: ...
    def cleanup_read(self) -> None: ...
    def begin_immediate(self) -> None: ...
    def commit(self) -> None: ...
    def rollback(self) -> None: ...
    def close(self) -> None: ...
    def has_records_or_capacity(self) -> bool: ...
    def read_row(self, key: str, max_bytes: int) -> tuple[object, object, object, object] | None: ...
    def read_header(self, key: str) -> tuple[int, int] | None: ...
    def scan_range(self, lower: str, upper: str, max_bytes: int, *, inclusive: bool,
                   exact: bool) -> tuple[object, object, object, object, object] | None: ...
    def read_capacity(self, namespace: str, key: str) -> tuple[int, int] | None: ...
    def capacity_usage(self, namespace: str) -> tuple[int, int]: ...
    def reserve_capacity_in_transaction(self, namespace: str, key: str, reserved_bytes: int,
                                        reserved_objects: int, max_bytes: int, max_objects: int,
                                        max_reservations: int) -> bool: ...
    def release_capacity_in_transaction(self, namespace: str, key: str, reserved_bytes: int,
                                        reserved_objects: int) -> bool: ...
    def write_record(self, key: str, expected_generation: int | None, payload: bytes) -> int: ...


class _SQLiteByteDatabase:
    """The original stdlib connection for the closed indexed Journal catalog.

    Only LocalByteStore owns the connection and closes it. No second connection,
    implicit transaction completion, schema conversion or fallback is created.
    """
    __slots__ = ('_connection', '_transaction_sequence', '_retained_limits', '_ordinary_catalog',
                 '_publication')

    def __init__(self, connection: sqlite3.Connection, *,
                 retained_limits: tuple[int, int] | None = None,
                 publication: bool = False) -> None:
        self._connection = connection
        self._publication = publication
        self._transaction_sequence = 0
        self._retained_limits = retained_limits
        self._ordinary_catalog = False

    def _snapshot_identity(self) -> tuple[sqlite3.Connection, int, int, tuple[int, int] | None]:
        """Same live transaction plus SQLite's actual mutation counter, DATA only."""
        connection = self._connection
        sequence = self._transaction_sequence
        epoch = (connection._transaction_epoch
                 if type(connection) is _TrackedSQLiteConnection else sequence)
        if not connection.in_transaction:
            raise ValueError('Original SQLite snapshot is not active')
        if self._ordinary_catalog:
            return connection, epoch, connection.total_changes, None
        # DDL does not advance total_changes. Read the actual bounded schema
        # counters too. TEMP can shadow a table without changing main's
        # counter or any row. Both schemas belong to this SAME connection.
        schema = connection.execute('PRAGMA schema_version').fetchone()
        temporary = connection.execute('PRAGMA temp.schema_version').fetchone()
        if type(schema) is not tuple or len(schema) != 1 or type(schema[0]) is not int:
            raise ValueError('Original SQLite schema snapshot is unavailable')
        if type(temporary) is not tuple or len(temporary) != 1 or type(temporary[0]) is not int:
            raise ValueError('Original SQLite TEMP schema snapshot is unavailable')
        if (self._connection is not connection or self._transaction_sequence != sequence
                or (type(connection) is _TrackedSQLiteConnection
                    and connection._transaction_epoch != epoch)
                or not connection.in_transaction):
            raise ValueError('Original SQLite snapshot changed during observation')
        return connection, epoch, connection.total_changes, (schema[0], temporary[0])

    def _require_index_expression(self) -> None:
        try:
            probe = self._connection.execute(_RUN_DEFINITION_PROBE).fetchone()
        except sqlite3.OperationalError as error:
            if (getattr(error, 'sqlite_errorcode', None) == sqlite3.SQLITE_ERROR
                    and str(error) == 'no such function: json_extract'):
                raise ValueError('Original Local Store index expression is unavailable') from error
            raise
        if probe != ('probe',):
            raise ValueError('Original Local Store index expression is inconsistent')

    def _journal_schema(self) -> None:
        """Check the exact catalog in the current physical transaction.

        The selected application and exact catalog identify the original
        Journal or Publication Store. Missing and colliding entries refuse.
        """
        before = self._snapshot_identity()
        if self._ordinary_catalog:
            return
        read_catalog = (_sqlite_format.READ_PUBLICATION_CATALOG if self._publication
                        else _sqlite_format.READ_CATALOG)
        expected_app = (_sqlite_format.PUBLICATION_APPLICATION_ID if self._publication
                        else _sqlite_format.APPLICATION_ID)
        expected_catalog = _PUBLICATION_CATALOG if self._publication else _CATALOG
        application = self._connection.execute('PRAGMA main.application_id').fetchone()
        rows = self._connection.execute(read_catalog).fetchall()
        shadow = self._connection.execute(_CATALOG_TEMP_SHADOW_SQL, _CATALOG_TABLES).fetchone()
        if self._snapshot_identity() != before or shadow is not None:
            raise ValueError('Original Journal physical schema changed or was shadowed')
        if application != (expected_app,):
            raise ValueError('Original Journal physical application identity changed')
        if rows != expected_catalog:
            raise ValueError('Original Journal physical format is missing or inconsistent')
        if not self._publication:
            self._require_index_expression()
            if self._snapshot_identity() != before:
                raise ValueError('Original Journal index expression changed during observation')

    @property
    def in_transaction(self) -> bool:
        return self._connection.in_transaction

    def _control(self, sql: str) -> None:
        # Attempt identity changes before a potentially ambiguous physical reply.
        connection = self._connection
        self._transaction_sequence += 1
        if type(connection) is _TrackedSQLiteConnection:
            connection._transaction_epoch += 1
        connection.execute(sql)

    def begin_read(self) -> None:
        self._control('BEGIN')

    def read_data_version(self) -> int:
        """Sample the raw SQLite data_version within the original transaction."""
        connection = self._connection
        if (not self._ordinary_catalog or type(connection) is not _TrackedSQLiteConnection
                or not connection._closed_eligible() or not connection.in_transaction):
            raise ValueError('Original SQLite read stamp is unavailable')
        row = connection.execute('PRAGMA main.data_version').fetchone()
        if type(row) is not tuple or len(row) != 1 or type(row[0]) is not int:
            raise ValueError('Invalid original SQLite data_version')
        return row[0]

    def finish_read(self) -> None:
        # Finish the actual borrowed reader before releasing any observation.
        self._control('ROLLBACK')

    def cleanup_read(self) -> None:
        if self._connection.in_transaction:
            self.finish_read()

    def begin_immediate(self) -> None:
        self._control('BEGIN IMMEDIATE')

    def commit(self) -> None:
        self._control('COMMIT')

    def rollback(self) -> None:
        self._control('ROLLBACK')

    def close(self) -> None:
        self._transaction_sequence += 1
        self._connection.close()

    def has_records_or_capacity(self) -> bool:
        return bool(self._connection.execute("""SELECT
            EXISTS(SELECT 1 FROM main.actql_records) OR
            EXISTS(SELECT 1 FROM main.actql_capacity)""").fetchone()[0])

    def read_row(self, key: str, max_bytes: int) -> tuple[object, object, object, object] | None:
        # The same CASE bounds allocation before the row reaches Python.
        raw = self._connection.execute('''SELECT revision,
            CASE WHEN length(body) <= ? THEN body END,
            typeof(body), length(body)
            FROM main.actql_records WHERE namespace = ? AND record_key = ?''',
            (max_bytes, *_record_address(key))).fetchone()
        return cast(tuple[object, object, object, object] | None, raw)

    def first_metadata_fence_difference(
            self, expected: tuple[tuple[str, int, bytes], ...],
            max_bytes: int) -> _Literal['changed', 'malformed'] | None:
        """Compare original opaque bytes in one SQLite statement snapshot."""
        if not 1 <= len(expected) <= _METADATA_FENCE_KEYS:
            raise ValueError('Invalid original Local metadata fence count')
        return self._first_original_difference(expected, max_bytes)

    def observe_installation_fences(
            self, expected: tuple[tuple[str, int, bytes], ...], max_bytes: int,
            adoption: tuple[str, str], settings: tuple[str, str], settings_count: int,
    ) -> tuple[_Literal['changed', 'malformed'] | None, bool]:
        if (not self._ordinary_catalog or not self._connection.in_transaction
                or not 2 <= len(expected) <= _METADATA_FENCE_KEYS
                or not 1 <= settings_count <= _EXACT_INVENTORY_MEMBERS):
            raise ValueError('Invalid original Local installation fence')
        parameters = _record_parameters(expected)
        adoption_key, adoption_cursor, _ = _namespace_range(*adoption)
        settings_key, settings_cursor, _ = _namespace_range(*settings)
        result = self._connection.execute(_INSTALLATION_FENCE_SQL[len(expected) - 1],
            (*parameters, max_bytes, adoption_key, adoption_cursor, settings_key, settings_cursor, settings_count + 1,
             settings_count)).fetchone()
        if (type(result) is not tuple or len(result) != 2
                or result[0] not in (None, 'changed', 'malformed')
                or type(result[1]) is not int or result[1] not in (0, 1)
                or result[0] is not None and result[1] != 0):
            raise ValueError('Invalid original Local installation fence comparison')
        return cast(_Literal['changed', 'malformed'] | None, result[0]), result[1] == 1

    def first_exact_row_difference(
            self, expected: tuple[tuple[str, int, bytes], ...],
            max_bytes: int) -> _Literal['changed', 'malformed'] | None:
        """Compare an ordered batch of already-held originals in the caller's transaction."""
        if not self._connection.in_transaction or not 1 <= len(expected) <= _PUBLICATION_FENCE_BATCH:
            raise ValueError('Invalid original Local exact-row batch')
        return self._first_original_difference(expected, max_bytes)

    def first_reserved_payload_fence_difference(
            self, expected: tuple[tuple[str, int, bytes, str, str, int, int], ...],
            max_bytes: int) -> _Literal['changed', 'malformed'] | None:
        """Compare the held record and independently addressed reservation."""
        if not self._connection.in_transaction or not 1 <= len(expected) <= _PUBLICATION_FENCE_BATCH:
            raise ValueError('Invalid original Local reserved payload fence batch')
        parameters = tuple(value
            for key, revision, body, namespace, reserved_key, reserved_bytes, reserved_objects in expected
            for value in (*_record_address(key), revision, body, namespace, reserved_key,
                          reserved_bytes, reserved_objects))
        raw = self._connection.execute(_RESERVED_PAYLOAD_FENCE_SQL[len(expected) - 1],
                                       (*parameters, max_bytes)).fetchone()
        return self._original_fence_difference(raw)

    def exact_ordered_inventory(
            self, namespace_start: str, namespace_end: str,
            expected: tuple[tuple[str, bytes, int], ...], last_body_limit: int,
            ) -> _InventoryIssue | None:
        if not self._connection.in_transaction or not 1 <= len(expected) <= _EXACT_INVENTORY_MEMBERS:
            raise ValueError('Invalid original Local ordered inventory')
        parameters = _inventory_parameters(namespace_start, namespace_end, expected, last_body_limit)
        result = self._connection.execute(
            _ORDERED_INVENTORY_SQL[len(expected) - 1], parameters).fetchone()
        if (type(result) is not tuple or len(result) != 2
                or type(result[1]) is not int or not 0 <= result[1] <= len(expected) + 1
                or result[0] not in (None, 'row', 'key', 'incomplete', 'changed')):
            raise ValueError('Invalid original Local inventory comparison')
        issue, count = result
        if issue is not None:
            return cast(_InventoryIssue, issue)
        return None if count == len(expected) else 'changed'

    def exact_installation_inventory(self, first: _OrderedInventory,
                                     second: _OrderedInventory) -> _InventoryIssue | None:
        first_count, second_count = len(first[2]), len(second[2])
        if (not self._connection.in_transaction or not self._ordinary_catalog
                or not 1 <= first_count <= _EXACT_INVENTORY_MEMBERS
                or not 1 <= second_count <= _EXACT_INVENTORY_MEMBERS):
            raise ValueError('Invalid original Local installation inventory')
        # SQLite's coalesce evaluates the second bounded prefix only after the
        # first matches. Keep the caller's original failure precedence.
        first_sql = _ORDERED_INVENTORY_ISSUE_SQL[first_count - 1]
        second_sql = _ORDERED_INVENTORY_ISSUE_SQL[second_count - 1]
        result = self._connection.execute(
            f'SELECT coalesce(({first_sql}), ({second_sql}))',
            (*_inventory_parameters(*first), *_inventory_parameters(*second))).fetchone()
        if (type(result) is not tuple or len(result) != 1
                or result[0] not in (None, 'row', 'key', 'incomplete', 'changed')):
            raise ValueError('Invalid original Local installation inventory comparison')
        return cast(_InventoryIssue | None, result[0])

    def _first_original_difference(
            self, expected: tuple[tuple[str, int, bytes], ...],
            max_bytes: int) -> _Literal['changed', 'malformed'] | None:
        parameters = (*_record_parameters(expected), max_bytes)
        raw = self._connection.execute(_ORIGINAL_FENCE_SQL[len(expected) - 1], parameters).fetchone()
        return self._original_fence_difference(raw)

    @staticmethod
    def _original_fence_difference(raw: object) -> _Literal['changed', 'malformed'] | None:
        if raw is None:
            return None
        if raw == ('changed',):
            return 'changed'
        if raw == ('malformed',):
            return 'malformed'
        raise ValueError('Invalid original Local metadata comparison result')

    def read_header(self, key: str) -> tuple[int, int] | None:
        return cast(tuple[int, int] | None, self._connection.execute(
            'SELECT revision, length(body) FROM main.actql_records WHERE namespace = ? AND record_key = ?',
            _record_address(key)).fetchone())

    def scan_range(self, lower: str, upper: str, max_bytes: int, *, inclusive: bool,
                   exact: bool) -> tuple[object, object, object, object, object] | None:
        relation = '=' if exact else '>=' if inclusive else '>'
        namespace, cursor, prefix = _namespace_range(lower, upper)
        raw = self._connection.execute(
            _SCAN_RECORD_SQL[relation],
            (4096 - len(prefix.encode('utf-8')), max_bytes, namespace, cursor)).fetchone()
        if raw is None:
            return None
        name, revision, body, kind, extent = raw
        return prefix + name if type(name) is str else name, revision, body, kind, extent

    def read_run_definition_owner(
            self, definition: str, max_bytes: int) -> tuple[object, ...] | None:
        self._journal_schema()
        row = self._connection.execute(
            _RUN_DEFINITION_READ_SQL, (4096 - len(_RUN_DEFINITION_PREFIX.encode('utf-8')),
                                      max_bytes, definition)).fetchone()
        if row is None:
            return None
        name, revision, body, kind, extent = row
        return (_RUN_DEFINITION_PREFIX + name if type(name) is str else name,
                revision, body, kind, extent)

    def task_material_count_matches(self, lower: str, upper: str, expected: int) -> bool:
        """Count unique physical keys without fetching material BLOBs."""
        self._journal_schema()
        namespace, cursor, _ = _namespace_range(lower, upper)
        limit = expected + 1
        row = self._connection.execute(
            '''SELECT count(*) FROM (SELECT record_key FROM main.actql_records
               WHERE namespace = ? AND record_key >= ? LIMIT ?)''',
            (namespace, cursor, limit)).fetchone()
        if type(row) is not tuple or len(row) != 1 or type(row[0]) is not int or not 0 <= row[0] <= limit:
            raise ValueError('Invalid original Local Task material count observation')
        return row[0] == expected

    def scan_name_key(self, lower: str, upper: str, *,
                      inclusive: bool) -> tuple[object, object, object, object] | None:
        relation = '>=' if inclusive else '>'
        namespace, cursor, prefix = _namespace_range(lower, upper)
        row = self._connection.execute(
            _SCAN_NAME_SQL[relation],
            (4096 - len(prefix.encode('utf-8')), namespace, cursor)).fetchone()
        if row is None:
            return None
        name, revision, kind, extent = row
        return prefix + name if type(name) is str else name, revision, kind, extent

    def read_body_batch(
            self, guards: tuple[tuple[str, int, bytes | bytearray], ...],
            targets: tuple[tuple[str, int, int], ...], capacity: int, *, body_capacity: int | None = None,
            prepaid: bool = False,
    ) -> list[tuple[object, ...]] | None:
        """Observe exact guards and the ordered bounded response in one read."""
        if (not self._connection.in_transaction
                or not 0 < len(targets) <= _STAGED_DELIVERY_BODY_BUNDLE_KEYS
                or len(guards) > _TARGET_READ_KEYS):
            raise ValueError('Invalid original Local physical body batch')
        body_capacity = capacity if body_capacity is None else body_capacity
        if prepaid:
            if len(targets) != 2 or guards:
                raise ValueError('Invalid original Local prepaid body targets')
            payload_bound = sum(limit for _, limit, _ in targets)
            response_bound = _PHYSICAL_BODY_CONTROL + 2 * _PHYSICAL_BODY_SLOT + payload_bound
            response_bound += sum(key_bytes for _, _, key_bytes in targets)
            if payload_bound > body_capacity or response_bound > capacity:
                raise _PhysicalBodyWindowUnfunded
        binds = (*_record_parameters(guards), *_record_parameters(targets), capacity, body_capacity)
        rows = self._connection.execute(
            _physical_body_batch_sql(len(targets), len(guards), prepaid=prepaid), binds).fetchall()
        if rows == [(0, None, None, None, None, None, None)]:
            return None
        if (not rows or len(rows) > len(targets)
                or any(type(row[0]) is not int or row[0] != 1 or row[1] != i
                       for i, row in enumerate(rows))
                or any(row[2] not in (0, 1) for row in rows[:-1])
                or (len(rows) < len(targets) and rows[-1][2] not in (2, 3))):
            raise ValueError('Invalid original Local physical body batch prefix')
        return [row[1:] for row in rows]

    def read_capacity(self, namespace: str, key: str) -> tuple[int, int] | None:
        return cast(tuple[int, int] | None, self._connection.execute(
            '''SELECT reserved_bytes, reserved_objects
            FROM main.actql_capacity WHERE namespace = ? AND reservation_key = ?''',
            (namespace, key)).fetchone())

    def _store_usage(self) -> tuple[int, int | None, int | None]:
        row = self._connection.execute(
            'SELECT reservations, records, payload_bytes FROM main.actql_store_usage WHERE singleton = 1'
        ).fetchone()
        if (row is None or not self._counter(row[0])
                or (row[1] is None) != (row[2] is None)
                or row[1] is not None and not (self._counter(row[1]) and self._counter(row[2]))):
            raise ValueError('Original Local durable usage is missing or inconsistent')
        return cast(tuple[int, int | None, int | None], row)

    @staticmethod
    def _counter(value: object) -> bool:
        return type(value) is int and 0 <= value <= _SQLITE_INTEGER_MAX

    def require_usage_mode(self, retained: bool) -> None:
        _, records, _ = self._store_usage()
        if (records is not None) != retained:
            raise ValueError('Original Local retained quota configuration changed')

    def _namespace_usage(self, namespace: str) -> tuple[int, int, int]:
        row = self._connection.execute(
            'SELECT reservations, reserved_bytes, reserved_objects FROM main.actql_capacity_usage WHERE namespace = ?',
            (namespace,)).fetchone()
        if row is None:
            if self._connection.execute(
                    'SELECT 1 FROM main.actql_capacity WHERE namespace = ? LIMIT 1',
                    (namespace,)).fetchone() is not None:
                raise ValueError('Original Local reservation usage is missing')
            return (0, 0, 0)
        if not all(self._counter(value) for value in row) or row[0] == 0:
            raise ValueError('Original Local reservation usage is invalid')
        return cast(tuple[int, int, int], row)

    def capacity_usage(self, namespace: str) -> tuple[int, int]:
        _, used_bytes, used_objects = self._namespace_usage(namespace)
        return (used_bytes, used_objects)

    def publication_read_evidence_scope_usage(
            self, scope: str, max_entries: int, max_body_bytes: int) -> tuple[int, int]:
        """Read the generated bounded extent query in the original Publication Write."""
        connection = self._connection
        if (not self._publication or not self._ordinary_catalog or not connection.in_transaction
                or type(scope) is not str or len(scope) != 71 or not scope.startswith('sha256:')
                or any(digit not in '0123456789abcdef' for digit in scope[7:])
                or type(max_entries) is not int or not 0 <= max_entries <= 64
                or type(max_body_bytes) is not int or not 0 <= max_body_bytes <= 65536):
            raise ValueError('Invalid original Publication evidence inventory')
        rows = body_bytes = 0
        cursor = connection.execute(
            _sqlite_format.PUBLICATION_READ_EVIDENCE_FOR_SCOPE, (scope, max_entries + 1))
        try:
            for extent, in cursor:
                if type(extent) is not int or not 0 < extent <= 65536:
                    raise ValueError('Invalid original Publication evidence extent')
                rows += 1
                body_bytes += extent
                if rows > max_entries or body_bytes > max_body_bytes:
                    break
        finally:
            cursor.close()
        # The first over-limit row is an actual observation; Common uses it
        # to refuse the append. Never produce a successful partial inventory.
        return rows, body_bytes

    def _change_capacity_usage(self, namespace: str, usage: tuple[int, int, int],
                               delta: tuple[int, int, int], total: int) -> None:
        count, used_bytes, used_objects = usage
        records, bytes_delta, objects_delta = delta
        changed = (count + records, used_bytes + bytes_delta, used_objects + objects_delta)
        if (total < count or not all(self._counter(value) for value in changed)
                or changed[0] == 0 and changed[1:] != (0, 0) or not self._counter(total + records)):
            raise ValueError('Original Local reservation usage is inconsistent')
        if changed[0] == 0:
            cursor = self._connection.execute(
                'DELETE FROM main.actql_capacity_usage WHERE namespace = ?', (namespace,))
        elif count == 0:
            cursor = self._connection.execute(
                'INSERT INTO main.actql_capacity_usage VALUES (?, ?, ?, ?)', (namespace, *changed))
        else:
            cursor = self._connection.execute('''UPDATE main.actql_capacity_usage
                SET reservations = ?, reserved_bytes = ?, reserved_objects = ? WHERE namespace = ?''',
                (*changed, namespace))
        _require_write_applied(cursor)
        if records:
            _require_write_applied(self._connection.execute(
                'UPDATE main.actql_store_usage SET reservations = ? WHERE singleton = 1',
                (total + records,)))

    def reserve_capacity_in_transaction(self, namespace: str, key: str, reserved_bytes: int,
                                        reserved_objects: int, max_bytes: int, max_objects: int,
                                        max_reservations: int) -> bool:
        existing = self.read_capacity(namespace, key)
        usage = self._namespace_usage(namespace)
        count, used_bytes, used_objects = usage
        total, _, _ = self._store_usage()
        if existing is not None:
            if existing != (reserved_bytes, reserved_objects):
                raise _PhysicalCapacityCollision()
            if count == 0 or total < count or used_bytes < reserved_bytes or used_objects < reserved_objects:
                raise ValueError('Original Local reservation usage is inconsistent')
            return False
        if (total >= max_reservations or used_bytes > max_bytes
                or used_objects > max_objects or reserved_bytes > max_bytes - used_bytes
                or reserved_objects > max_objects - used_objects):
            raise _PhysicalCapacityExceeded()
        cursor = self._connection.execute(
            'INSERT INTO main.actql_capacity VALUES (?, ?, ?, ?)',
            (namespace, key, reserved_bytes, reserved_objects))
        _require_write_applied(cursor)
        self._change_capacity_usage(namespace, usage, (1, reserved_bytes, reserved_objects), total)
        return True

    def append_model_call_usage_in_transaction(
            self, scope: str, previous_objects: int, body_bytes: int, max_scope_bytes: int,
            max_reservations: int) -> bool:
        """Add one journal row's charge to the selected invocation's bucket."""
        existing = self.read_capacity(_MODEL_CALL_JOURNAL, scope)
        reserved_bytes, reserved_objects = (0, 0) if existing is None else existing
        if reserved_objects != previous_objects:
            return False
        if (reserved_bytes > max_scope_bytes or
                body_bytes > max_scope_bytes - reserved_bytes):
            raise _PhysicalCapacityExceeded()
        usage = self._namespace_usage(_MODEL_CALL_JOURNAL)
        total, _, _ = self._store_usage()
        if existing is None:
            if total >= max_reservations:
                raise _PhysicalCapacityExceeded()
            cursor = self._connection.execute(
                'INSERT INTO main.actql_capacity VALUES (?, ?, ?, ?)',
                (_MODEL_CALL_JOURNAL, scope, body_bytes, 1))
        else:
            cursor = self._connection.execute(
                '''UPDATE main.actql_capacity SET reserved_bytes = ?, reserved_objects = ?
                WHERE namespace = ? AND reservation_key = ?
                    AND reserved_bytes = ? AND reserved_objects = ?''',
                (reserved_bytes + body_bytes, reserved_objects + 1, _MODEL_CALL_JOURNAL, scope,
                 reserved_bytes, reserved_objects))
        _require_write_applied(cursor)
        self._change_capacity_usage(
            _MODEL_CALL_JOURNAL, usage, (int(existing is None), body_bytes, 1), total)
        return True

    def release_capacity_in_transaction(self, namespace: str, key: str, reserved_bytes: int,
                                        reserved_objects: int) -> bool:
        existing = self.read_capacity(namespace, key)
        if existing is None:
            return False
        if existing != (reserved_bytes, reserved_objects):
            raise _PhysicalCapacityCollision()
        usage = self._namespace_usage(namespace)
        total, _, _ = self._store_usage()
        cursor = self._connection.execute("""DELETE FROM main.actql_capacity
            WHERE namespace = ? AND reservation_key = ?
                AND reserved_bytes = ? AND reserved_objects = ?""",
            (namespace, key, reserved_bytes, reserved_objects))
        _require_write_applied(cursor)
        self._change_capacity_usage(namespace, usage, (-1, -reserved_bytes, -reserved_objects), total)
        return True

    def _write_retained_usage(self, key: str, payload_bytes: int,
                              expected_generation: int | None) -> tuple[int, int]:
        assert self._retained_limits is not None
        insert = expected_generation is None
        _, count, size = self._store_usage()
        old = None if insert else self.read_header(key)
        if not insert and (old is None or old[0] != expected_generation):
            raise _PhysicalWriteConflict()
        if count is None or size is None or (old is not None and (not count or size < old[1])):
            raise ValueError('Original Local retained usage is inconsistent')
        new_count = count + int(insert)
        new_size = size - (0 if old is None else old[1]) + payload_bytes
        if not self._counter(new_count) or not self._counter(new_size):
            raise ValueError('Original Local retained usage is inconsistent')
        max_records, max_bytes = self._retained_limits
        if new_count > max_records or new_size > max_bytes:
            raise _PhysicalCapacityExceeded()
        return new_count, new_size

    def write_record(self, key: str, expected_generation: int | None, payload: bytes) -> int:
        insert = expected_generation is None
        generation = 0 if expected_generation is None else expected_generation + 1
        namespace, name = _record_address(key)
        usage = (None if self._retained_limits is None else
                 self._write_retained_usage(key, len(payload), expected_generation))
        if insert:
            try:
                cursor = self._connection.execute(
                    'INSERT INTO main.actql_records VALUES (?, ?, ?, ?)',
                    (namespace, name, generation, payload))
            except sqlite3.IntegrityError as issue:
                if issue.sqlite_errorcode == sqlite3.SQLITE_CONSTRAINT_PRIMARYKEY:
                    raise _PhysicalPrimaryKeyConflict() from issue
                if (issue.sqlite_errorcode == sqlite3.SQLITE_CONSTRAINT_UNIQUE
                        and namespace == _RUN_DEFINITION_NAMESPACE):
                    self._journal_schema()
                    # SQLite may check the index before the primary key.
                    # An occupied original address is still a key conflict.
                    if self.read_header(key) is not None:
                        raise _PhysicalPrimaryKeyConflict() from issue
                    result = self._connection.execute(_RUN_DEFINITION_INPUT_SQL, (payload,)).fetchone()
                    definition = result[0] if result is not None else None
                    if (type(definition) is str and len(definition) == 71
                            and definition.startswith('sha256:')
                            and all(value in '0123456789abcdef' for value in definition[7:])):
                        raise _PhysicalRunDefinitionConflict(definition) from issue
                raise
        else:
            cursor = self._connection.execute(
                '''UPDATE main.actql_records SET revision = ?, body = ?
                   WHERE revision = ? AND namespace = ? AND record_key = ?''',
                (generation, payload, expected_generation, namespace, name))
            if cursor.rowcount == 0:
                original = self.read_header(key)
                if original is None or original[0] != expected_generation:
                    raise _PhysicalWriteConflict()
        _require_write_applied(cursor)
        if usage is not None:
            _require_write_applied(self._connection.execute(
                'UPDATE main.actql_store_usage SET records = ?, payload_bytes = ? WHERE singleton = 1', usage))
        return generation
