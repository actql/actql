"""Actual SQLite frame counters with explicit Core ports, not installed authority."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import unittest
from dataclasses import replace
from threading import Thread
from types import SimpleNamespace

from actql_sdk._local_journal_port import _JournalCallbacks
from actql_sdk._local_core import LocalCoreError
from actql_sdk._local_storage import ByteFence, LocalByteStore, LocalStorageError
import test_local_original_operation_current as operation_fixture
import test_local_submission_lookup as lookup_fixture


class SnapshotTransportTests(unittest.TestCase):
    def _change_epoch_revision(self, store, revision):
        changed = store._connection.execute(
            'UPDATE main.actql_records SET revision=? WHERE namespace=? AND record_key=?',
            (revision, '', 'epoch'))
        self.assertEqual(changed.rowcount, 1)

    def test_original_journal_row_transfer_has_only_query_entry_and_return_currents(self):
        with TemporaryDirectory(prefix='actql-direct-journal-row-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            calls = []
            def current(): calls.append(None)
            callbacks = _JournalCallbacks(current, store)
            def inspect(reader):
                callbacks.reader = reader
                self.assertEqual(callbacks.begin(1, 8, 3), 0)
                self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                before = len(calls)
                self.assertEqual(callbacks.query(), 0)
                self.assertEqual(len(calls) - before, 2)
                self.assertEqual(callbacks.row[0], b'one')
                self.assertEqual(callbacks.row_copy(1, 0, 12), b'original-row')
                self.assertEqual(callbacks.release(), 0)
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=current)
            self.assertFalse(store._physical.in_transaction)

    def test_semantic_current_reuses_only_unchanged_sql_snapshot_and_keeps_each_current(self):
        with TemporaryDirectory(prefix='actql-same-sql-snapshot-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            currents = []
            def current(): currents.append(True)
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                before = len(currents)
                with patch.object(store, '_read_bytes_locked', wraps=store._read_bytes_locked) as sql:
                    for _ in range(5):
                        reader.check_fences(reader, (ByteFence('epoch', 0, b'original-epoch'),))
                    self.assertEqual(len(currents) - before, 5)
                    self.assertEqual(sql.call_count, 0)
                with patch.object(store, '_read_bytes_locked', wraps=store._read_bytes_locked) as sql:
                    reader.read('original', 'one', lambda _: None)
                    # The three original query boundaries still each read both
                    # sides of mutable current; no query/commit fence is removed.
                    self.assertEqual(sql.call_count, 6)
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=current)

    def test_current_query_keeps_entry_and_return_currents_and_actual_row_with_same_snapshot_metadata(self):
        with TemporaryDirectory(prefix='actql-query-immutable-metadata-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=16,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            fences = tuple(ByteFence('epoch:' + str(i), 0, b'original-metadata') for i in range(7))
            for fence in fences: store.compare_exchange(fence.key, None, fence.payload)
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            currents = []
            def current(): currents.append(True)
            def inspect(reader):
                sql = []
                observed = []
                before = len(currents)
                store._connection.set_trace_callback(sql.append)
                try:
                    observed.append(reader.query_current(reader, 1, 'original', 'one', current))
                finally:
                    store._connection.set_trace_callback(None)
                self.assertEqual(len(currents) - before, 2)
                self.assertEqual(len(observed), 1)
                self.assertEqual(observed[0][0], 'one')
                self.assertEqual(observed[0][1].payload, b'original-row')
                reads = [query for query in sql if query.lstrip().upper().startswith('SELECT')]
                self.assertEqual(len(reads), 1)  # SAME actual physical row is not cached
                probes = [query for query in sql if query.startswith('PRAGMA')]
                self.assertEqual(probes, ['PRAGMA schema_version', 'PRAGMA temp.schema_version'] * 4)
            store.inspect_namespaces(fences, inspect=inspect, current=current)


    def test_consumer_query_refuses_metadata_mutation_at_each_current_boundary(self):
        from actql_sdk._local_storage import LocalStorageError
        for stop in (1, 2, 3):
            with self.subTest(stop=stop), TemporaryDirectory(prefix='actql-query-metadata-current-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=4096, max_payload_bytes=16384)
                self.addCleanup(store.close)
                store.compare_exchange('epoch', None, b'original-epoch')
                store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
                armed, calls, rows = [], [], []
                original_failure = []
                def current():
                    if armed:
                        calls.append(True)
                        if len(calls) == stop:
                            self._change_epoch_revision(store, 1)
                def inspect(reader):
                    armed.append(True)
                    with self.assertRaises(LocalStorageError) as first:
                        reader.read('original', 'one', rows.append)
                    armed.clear()
                    original_failure.append(first.exception)
                    with self.assertRaises(LocalStorageError) as second:
                        reader.current()
                    self.assertIs(second.exception, first.exception)
                with self.assertRaises(LocalStorageError) as returned:
                    store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                        inspect=inspect, current=current)
                self.assertIs(returned.exception, original_failure[0])
                self.assertEqual(len(calls), stop)
                self.assertEqual(len(rows), int(stop == 3))
                self.assertFalse(store._physical.in_transaction)
                self.assertEqual(store.read('epoch').payload, b'original-epoch')


    def test_current_query_refreshes_changed_metadata_and_never_reuses_actual_row(self):
        with TemporaryDirectory(prefix='actql-query-fresh-row-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            key = store.namespaced_key('original', 'one')
            store.compare_exchange(key, None, b'original-row')
            def inspect(reader):
                observed = []
                def consume(row):
                    observed.append(row[1].payload)
                    changed = store._connection.execute(
                        'UPDATE main.actql_records SET body=? WHERE namespace=? AND record_key=?',
                        (b'changed-row', 'original', 'one'))
                    self.assertEqual(changed.rowcount, 1)
                with patch.object(store, '_read_bytes_locked', wraps=store._read_bytes_locked) as reads:
                    consume(reader.query_current(reader, 1, 'original', 'one', current))
                    self.assertEqual(reads.call_count, 0)  # No arbitrary callback runs within the physical query
                    observed.append(reader.query_current(reader, 1, 'original', 'one', current)[1].payload)
                    self.assertEqual(reads.call_count, 1)
                self.assertEqual(observed, [b'original-row', b'changed-row'])
            def current(): pass
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=current)
            self.assertEqual(store.read(key).payload, b'original-row')  # same read transaction rolled back


    def test_raw_and_other_physical_queries_keep_complete_metadata_reads(self):
        for mode in ('raw-read', 'raw-scan', 'other-physical'):
            with self.subTest(mode=mode), TemporaryDirectory(prefix='actql-query-fallback-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=4096, max_payload_bytes=16384)
                self.addCleanup(store.close)
                store.compare_exchange('epoch', None, b'original-epoch')
                store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
                if mode == 'other-physical':
                    original = store._physical
                    class ExistingPhysicalPort:
                        def __getattr__(self, name): return getattr(original, name)
                    store._physical = ExistingPhysicalPort()
                rows = []
                def inspect(reader):
                    sql = []
                    store._connection.set_trace_callback(sql.append)
                    try:
                        if mode == 'raw-read': reader.read('original', 'one', rows.append)
                        elif mode == 'raw-scan': reader.scan_after('original', '', rows.append)
                        else: rows.append(reader.query_current(reader, 1, 'original', 'one', current))
                    finally:
                        store._connection.set_trace_callback(None)
                    self.assertEqual(len([q for q in sql if q.lstrip().upper().startswith('SELECT')]), 5 if mode == 'other-physical' else 7)
                def current(): pass
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=current)
                self.assertEqual(len(rows), 1)
                self.assertEqual(rows[0][1].payload, b'original-row')


    def test_snapshot_reuse_refuses_mutation_in_current_and_latches_original_failure(self):
        from actql_sdk._local_storage import LocalStorageError
        with TemporaryDirectory(prefix='actql-sql-current-mutation-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            mutate, original_failure = [], []
            def current():
                if mutate:
                    self._change_epoch_revision(store, 1)
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                reader.check_fences(reader, (ByteFence('epoch', 0, b'original-epoch'),))
                mutate.append(True)
                with self.assertRaises(LocalStorageError) as caught: reader.current()
                mutate.clear()
                self._change_epoch_revision(store, 0)
                # Repairing fixture bytes does not unpoison an original reader.
                with self.assertRaises(LocalStorageError) as second:
                    reader.current()
                self.assertIs(second.exception, caught.exception)
                original_failure.append(caught.exception)
                self.assertIn('metadata changed', str(caught.exception))
            with self.assertRaises(LocalStorageError) as returned:
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=current)
            self.assertIs(returned.exception, original_failure[0])

    def test_snapshot_reuse_rechecks_unrelated_writes_and_refuses_replaced_transaction(self):
        from actql_sdk._local_storage import LocalStorageError
        for replace_transaction in (False, True):
            with self.subTest(replace_transaction=replace_transaction), \
                    TemporaryDirectory(prefix='actql-sql-snapshot-version-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=4096, max_payload_bytes=16384)
                self.addCleanup(store.close)
                store.compare_exchange('epoch', None, b'original-epoch')
                def inspect(reader):
                    reader.read('original', 'one', lambda _: None)
                    if replace_transaction:
                        store._physical.rollback(); store._physical.begin_read()
                        with self.assertRaises(LocalStorageError): reader.current()
                        return
                    store._physical.write_record('unrelated', None, b'actual-other-write')
                    with patch.object(store, '_read_bytes_locked', wraps=store._read_bytes_locked) as sql:
                        reader.current()
                        self.assertEqual(sql.call_count, 1)
                        reader.current()
                        self.assertEqual(sql.call_count, 1)
                if replace_transaction:
                    with self.assertRaises(LocalStorageError):
                        store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                            inspect=inspect, current=lambda: None)
                else:
                    store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                        inspect=inspect, current=lambda: None)
                    self.assertIsNone(store.read('unrelated'))  # read snapshot was rolled back

    def test_physical_supplier_without_original_sqlite_marker_keeps_full_checks(self):
        with TemporaryDirectory(prefix='actql-no-snapshot-marker-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            original = store._physical
            class ExistingPhysicalPort:
                def __getattr__(self, name): return getattr(original, name)
            store._physical = ExistingPhysicalPort()
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                with patch.object(store, '_read_bytes_locked', wraps=store._read_bytes_locked) as sql:
                    for _ in range(5): reader.current()
                    self.assertEqual(sql.call_count, 10)
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=lambda: None)

    def test_snapshot_schema_change_refuses_even_without_a_row_mutation(self):
        from actql_sdk._local_storage import LocalStorageError
        with TemporaryDirectory(prefix='actql-sql-schema-change-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                before = store._connection.total_changes
                store._connection.execute('CREATE TABLE foreign_schema_change (value BLOB)')
                self.assertEqual(store._connection.total_changes, before)
                with self.assertRaises(LocalStorageError): reader.current()
            with self.assertRaises(LocalStorageError):
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)

    def test_temp_schema_shadow_cannot_reuse_main_metadata_as_current(self):
        from actql_sdk._local_storage import LocalStorageError
        with TemporaryDirectory(prefix='actql-sql-temp-schema-shadow-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                reader.check_fences(reader, (ByteFence('epoch', 0, b'original-epoch'),))
                schema = store._connection.execute('PRAGMA schema_version').fetchone()[0]
                changes = store._connection.total_changes
                store._connection.execute(
                    'CREATE TEMP TABLE actql_records(namespace TEXT, record_key TEXT, revision INTEGER, body BLOB)')
                self.assertEqual(store._connection.total_changes, changes)
                self.assertEqual(store._connection.execute('PRAGMA schema_version').fetchone()[0], schema)
                with self.assertRaises(LocalStorageError): reader.current()
            with self.assertRaises(LocalStorageError):
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)
            self.assertFalse(store._physical.in_transaction)
            self.assertEqual(store.read('epoch').payload, b'original-epoch')

    def test_schema_probe_cannot_return_a_replaced_original_connection_or_transaction(self):
        import sqlite3
        for replace_connection in (False, True):
            with self.subTest(replace_connection=replace_connection), \
                    TemporaryDirectory(prefix='actql-schema-original-reentry-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=4096, max_payload_bytes=16384)
                self.addCleanup(store.close)
                store.compare_exchange('epoch', None, b'original-epoch')
                foreign = sqlite3.connect(':memory:', isolation_level=None)
                self.addCleanup(foreign.close)
                database = store._physical
                original = store._connection
                armed = []
                fired = []
                def reenter(sql):
                    if armed and sql == 'PRAGMA temp.schema_version':
                        armed.clear()
                        fired.append(True)
                        if replace_connection:
                            database._connection = foreign
                        else:
                            database.rollback()
                            database.begin_read()
                def inspect(reader):
                    reader.read('original', 'one', lambda _: None)
                    armed.append(True)
                    original.set_trace_callback(reenter)
                    try:
                        with self.assertRaises(ValueError): reader.current()
                    finally:
                        original.set_trace_callback(None)
                        database._connection = original
                    with self.assertRaises(ValueError): reader.current()
                with self.assertRaises(ValueError):
                    store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                        inspect=inspect, current=lambda: None)
                self.assertEqual(fired, [True])
                self.assertFalse(database.in_transaction)
                self.assertEqual(store.read('epoch').payload, b'original-epoch')

    def test_temp_shadow_from_query_consumer_refuses_the_original_after_consumer_fence(self):
        from actql_sdk._local_storage import LocalStorageError
        with TemporaryDirectory(prefix='actql-query-temp-after-consumer-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            rows = []
            def consume(row):
                rows.append(row)
                store._connection.execute(
                    'CREATE TEMP TABLE actql_records(namespace TEXT, record_key TEXT, revision INTEGER, body BLOB)')
            original_failure = []
            def inspect(reader):
                with self.assertRaises(LocalStorageError) as first:
                    reader.read('original', 'one', consume)
                original_failure.append(first.exception)
                with self.assertRaises(LocalStorageError) as second:
                    reader.current()
                self.assertIs(second.exception, first.exception)
            with self.assertRaises(LocalStorageError) as returned:
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)
            self.assertIs(returned.exception, original_failure[0])
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0][1].payload, b'original-row')
            self.assertFalse(store._physical.in_transaction)


    def test_temp_schema_probe_refusal_is_not_a_cached_success(self):
        import sqlite3
        with TemporaryDirectory(prefix='actql-temp-schema-probe-denied-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            original_failure = []
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                def deny(action, name, argument, database, *_):
                    return (sqlite3.SQLITE_DENY if action == sqlite3.SQLITE_PRAGMA
                            and name == 'schema_version' and database == 'temp' else sqlite3.SQLITE_OK)
                store._connection.set_authorizer(deny)
                try:
                    with self.assertRaises(sqlite3.DatabaseError) as first: reader.current()
                finally:
                    store._connection.set_authorizer(None)
                original_failure.append(first.exception)
                with self.assertRaises(sqlite3.DatabaseError) as second:
                    reader.current()
                self.assertIs(second.exception, first.exception)
            with self.assertRaises(sqlite3.DatabaseError) as returned:
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)
            self.assertIs(returned.exception, original_failure[0])
            self.assertFalse(store._physical.in_transaction)
            self.assertEqual(store.read('epoch').payload, b'original-epoch')

    def test_snapshot_savepoint_rollback_invalidates_without_reusing_a_mutated_row(self):
        with TemporaryDirectory(prefix='actql-sql-savepoint-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                before = store._connection.total_changes
                store._connection.execute('SAVEPOINT original_test')
                self._change_epoch_revision(store, 1)
                store._connection.execute('ROLLBACK TO original_test')
                store._connection.execute('RELEASE original_test')
                self.assertGreater(store._connection.total_changes, before)
                with patch.object(store, '_read_bytes_locked', wraps=store._read_bytes_locked) as sql:
                    reader.current()
                    self.assertEqual(sql.call_count, 1)
                    reader.current()
                    self.assertEqual(sql.call_count, 1)
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=lambda: None)

    def test_snapshot_equal_markers_on_different_connection_do_not_supply_original_reader(self):
        from actql_sdk._local_storage import LocalStorageError
        import sqlite3
        with TemporaryDirectory(prefix='actql-sql-foreign-connection-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            foreign = sqlite3.connect(':memory:', isolation_level=None)
            self.addCleanup(foreign.close)
            foreign.execute(
                'CREATE TABLE actql_records(namespace TEXT, record_key TEXT, revision INTEGER, body BLOB)')
            foreign.execute('INSERT INTO actql_records VALUES(?,?,?,?)', ('', 'epoch', 0, b'original-epoch'))
            # The original Store's singleton usage row counts as one mutation.
            foreign.execute('UPDATE actql_records SET body=body WHERE namespace=? AND record_key=?',
                            ('', 'epoch'))
            for schema in ('main', 'temp'):
                version, = store._connection.execute(f'PRAGMA {schema}.schema_version').fetchone()
                foreign.execute(f'PRAGMA {schema}.schema_version={version}')
            foreign.execute('BEGIN')
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                original = store._physical._connection
                self.assertEqual(foreign.total_changes, original.total_changes)
                for schema in ('main', 'temp'):
                    self.assertEqual(foreign.execute(f'PRAGMA {schema}.schema_version').fetchone(),
                                     original.execute(f'PRAGMA {schema}.schema_version').fetchone())
                store._physical._connection = foreign
                try:
                    with self.assertRaises(LocalStorageError): reader.current()
                finally:
                    store._physical._connection = original
            with self.assertRaises(LocalStorageError):
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)

    def test_same_snapshot_counts_all_sql_schema_probes_separately_from_metadata_rows(self):
        with TemporaryDirectory(prefix='actql-sql-snapshot-census-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=16,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            fences = tuple(ByteFence('original-' + str(i), 0, b'original-metadata') for i in range(7))
            for fence in fences: store.compare_exchange(fence.key, None, fence.payload)
            currents = []
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                sql = []
                before = len(currents)
                store._connection.set_trace_callback(sql.append)
                try:
                    for _ in range(5): reader.check_fences(reader, fences)
                finally:
                    store._connection.set_trace_callback(None)
                self.assertEqual(len(currents) - before, 5)
                self.assertEqual(len(sql), 20)
                self.assertEqual(sql, ['PRAGMA schema_version', 'PRAGMA temp.schema_version'] * 10)
            store.inspect_namespaces(fences, inspect=inspect, current=lambda: currents.append(True))

    def test_same_original_fence_members_reuse_only_shape_admission(self):
        with TemporaryDirectory(prefix='actql-original-fence-data-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=16,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            fences = tuple(ByteFence('original-' + str(i), 0, b'original-metadata') for i in range(7))
            for fence in fences: store.compare_exchange(fence.key, None, fence.payload)
            currents = []
            retained = []
            def inspect(reader):
                retained.append(reader)
                reader.read('original', 'absent', lambda row: self.assertIsNone(row))
                sql = []
                before = len(currents)
                store._connection.set_trace_callback(sql.append)
                try:
                    for _ in range(5):
                        # New tuple, SAME immutable members admitted at entry.
                        required = tuple([*fences])
                        self.assertIsNot(required, fences)
                        reader.check_fences(reader, required)
                finally:
                    store._connection.set_trace_callback(None)
                self.assertEqual(len(currents) - before, 5)
                self.assertEqual(sql, ['PRAGMA schema_version', 'PRAGMA temp.schema_version'] * 10)
            with patch.object(store, '_validate_metadata_fences',
                              wraps=store._validate_metadata_fences) as validate:
                store.inspect_namespaces(fences, inspect=inspect,
                    current=lambda: currents.append(True))
                self.assertEqual(validate.call_count, 1)
            self.assertFalse(store._physical.in_transaction)
            with self.assertRaises(ValueError):
                retained[0].check_fences(retained[0], fences)
            self.assertEqual(store.read(fences[0].key).payload, b'original-metadata')

    def test_copied_partial_and_reordered_fences_keep_full_shape_admission(self):
        for selection in ('copy', 'subset', 'reordered', 'foreign', 'oversized'):
            with self.subTest(selection=selection), TemporaryDirectory(prefix='actql-fence-data-boundary-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=128, max_payload_bytes=512)
                self.addCleanup(store.close)
                fences = (ByteFence('first', 0, b'first-body'), ByteFence('second', 0, b'second-body'))
                for fence in fences: store.compare_exchange(fence.key, None, fence.payload)
                def inspect(reader):
                    reader.read('original', 'absent', lambda row: self.assertIsNone(row))
                    required = {
                        'copy': tuple(replace(fence) for fence in fences),
                        'subset': fences[:1], 'reordered': fences[::-1],
                        'foreign': (ByteFence('foreign', 0, b'foreign-body'),),
                        'oversized': (ByteFence('first', 0, b'x' * 129),),
                    }[selection]
                    reader.check_fences(reader, required)
                with patch.object(store, '_validate_metadata_fences',
                                  wraps=store._validate_metadata_fences) as validate:
                    if selection in ('foreign', 'oversized'):
                        with self.assertRaises((ValueError, LocalStorageError)):
                            store.inspect_namespaces(fences, inspect=inspect, current=lambda: None)
                    else:
                        store.inspect_namespaces(fences, inspect=inspect, current=lambda: None)
                    self.assertEqual(validate.call_count, 2)
                self.assertFalse(store._physical.in_transaction)

    def test_same_original_fences_still_refuse_current_metadata_mutation(self):
        with TemporaryDirectory(prefix='actql-original-fence-current-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=128, max_payload_bytes=512)
            self.addCleanup(store.close)
            fences = (ByteFence('epoch', 0, b'original-epoch'),)
            store.compare_exchange('epoch', None, b'original-epoch')
            armed = []
            def current():
                if armed:
                    self._change_epoch_revision(store, 1)
            def inspect(reader):
                reader.read('original', 'absent', lambda row: self.assertIsNone(row))
                armed.append(True)
                reader.check_fences(reader, fences)
            with self.assertRaises(LocalStorageError):
                store.inspect_namespaces(fences, inspect=inspect, current=current)
            self.assertFalse(store._physical.in_transaction)
            self.assertEqual(store.read('epoch').generation, 0)

    def test_same_original_fences_cannot_select_prewrite_facts_in_successor_read(self):
        from actql_sdk._local_storage import ByteWrite
        with TemporaryDirectory(prefix='actql-original-fence-successor-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=128, max_payload_bytes=512)
            self.addCleanup(store.close)
            fences = (ByteFence('epoch', 0, b'original-epoch'),)
            writes = (ByteWrite('epoch', 0, b'next-epoch'),)
            store.compare_exchange('epoch', None, b'original-epoch')
            self.assertEqual(store.compare_exchange_many_fenced(
                writes, fences, current=lambda: None), (1,))
            calls = []
            def inspect(reader):
                calls.append(True)
                reader.read('original', 'absent', lambda row: self.assertIsNone(row))
                reader.check_fences(reader, fences)
            with self.assertRaises(LocalStorageError):
                store.read_exchange_many_inspected(writes, fences,
                    inspect=inspect, current=lambda: None)
            self.assertEqual(calls, [True])
            self.assertFalse(store._physical.in_transaction)
            self.assertEqual(store.read('epoch').payload, b'next-epoch')

    def test_schema_probe_failure_is_not_cached_success_or_permission(self):
        import sqlite3
        with TemporaryDirectory(prefix='actql-sql-schema-denied-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            def inspect(reader):
                reader.read('original', 'one', lambda _: None)
                def deny_schema(action, name, *_):
                    return sqlite3.SQLITE_DENY if action == sqlite3.SQLITE_PRAGMA else sqlite3.SQLITE_OK
                store._connection.set_authorizer(deny_schema)
                try:
                    reader.current()
                finally:
                    store._connection.set_authorizer(None)
            with self.assertRaises(sqlite3.DatabaseError):
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)
            self.assertFalse(store._physical.in_transaction)
            self.assertEqual(store.read('epoch').payload, b'original-epoch')

    def test_query_keeps_distinct_current_and_refuses_at_every_existing_boundary(self):
        for stop in (None, 1, 2):
            with self.subTest(stop=stop), TemporaryDirectory(prefix='actql-query-refusal-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=4096, max_payload_bytes=16384)
                self.addCleanup(store.close)
                store.compare_exchange('epoch', None, b'original-epoch')
                store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
                original_calls, required_calls = [], []
                failure = PermissionError('same original current refused')
                def original_current():
                    original_calls.append('physical')
                def required_current():
                    required_calls.append('required')
                    if len(required_calls) == stop:
                        raise failure
                callbacks = _JournalCallbacks(required_current, store)
                def inspect(reader):
                    callbacks.reader = reader
                    self.assertEqual(callbacks.begin(1, 8, 3), 0)
                    self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                    before = len(original_calls)
                    if stop is None:
                        self.assertEqual(callbacks.query(), 0)
                        self.assertEqual(len(original_calls) - before, 2)
                        self.assertEqual(len(required_calls), 2)
                        self.assertEqual(callbacks.row_copy(1, 0, 12), b'original-row')
                        self.assertEqual(callbacks.release(), 0)
                    else:
                        self.assertEqual(callbacks.query(), -41)
                        self.assertIs(callbacks.failure, failure)
                        self.assertEqual(len(required_calls), stop)
                        self.assertEqual(callbacks.release(), -41)
                if stop is None:
                    store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                        inspect=inspect, current=original_current)
                else:
                    with self.assertRaises(PermissionError) as failed:
                        store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                            inspect=inspect, current=original_current)
                    self.assertIs(failed.exception, failure)


    def test_query_current_change_cannot_hide_a_metadata_fence_mutation(self):
        from actql_sdk._local_storage import LocalStorageError
        with TemporaryDirectory(prefix='actql-query-row-change-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            callbacks = _JournalCallbacks(lambda: None, store)
            def changed():
                self._change_epoch_revision(store, 1)
            def inspect(reader):
                callbacks.reader = reader
                self.assertEqual(callbacks.begin(1, 8, 3), 0)
                self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                callbacks.current = changed
                self.assertEqual(callbacks.query(), -41)
                self.assertIsInstance(callbacks.failure, LocalStorageError)
                self.assertIsNone(callbacks.row)
            with self.assertRaises(LocalStorageError):
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=lambda: None)

    def test_query_current_is_observed_at_each_physical_boundary_without_adjacent_duplicates(self):
        with TemporaryDirectory(prefix='actql-query-current-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            observations = []
            def current():
                observations.append('original-current')
            callbacks = _JournalCallbacks(current, store)
            def inspect(reader):
                callbacks.reader = reader
                self.assertEqual(callbacks.begin(1, 8, 3), 0)
                self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                before = len(observations)
                self.assertEqual(callbacks.query(), 0)
                # Before physical read and before returning immutable row DATA.
                # The outer current and full SQL-fence checks remain separate.
                self.assertEqual(len(observations) - before, 2)
                self.assertEqual(callbacks.row_copy(1, 0, 12), b'original-row')
                self.assertEqual(callbacks.release(), 0)
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=current)


    def test_frame_copy_thread_and_read_reentry_poison_only_the_original_reader(self):
        for mode in ('copy', 'thread', 'reentry'):
            with self.subTest(mode=mode), TemporaryDirectory(prefix='actql-frame-original-') as directory:
                store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                    max_record_bytes=4096, max_payload_bytes=16384)
                self.addCleanup(store.close)
                store.compare_exchange('epoch', None, b'original-epoch')
                store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
                callbacks = _JournalCallbacks(lambda: None, store)
                def inspect(reader):
                    callbacks.reader = reader
                    self.assertEqual(callbacks.begin(1, 8, 3), 0)
                    self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                    self.assertEqual(callbacks.query(), 0)
                    if mode == 'copy':
                        callbacks.reader = replace(reader)
                        self.assertEqual(callbacks.check_frame(), -41)
                    elif mode == 'thread':
                        result = []
                        thread = Thread(target=lambda: result.append(callbacks.check_frame()))
                        thread.start()
                        thread.join()
                        self.assertEqual(result, [-41])
                    else:
                        def receive(_):
                            self.assertEqual(callbacks.check_frame(), -41)
                        reader.read('original', 'one', receive)
                    self.assertIsInstance(callbacks.failure, ValueError)
                with self.assertRaises(ValueError):
                    store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                        inspect=inspect, current=lambda: None)

    def test_joined_lookup_keeps_both_failure_boundaries_and_original_cleanup(self):
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        import json
        admission = {'ref': reference, 'durability': 'durable', 'revision': 7}
        for after_copy in (False, True):
            with self.subTest(after_copy=after_copy), TemporaryDirectory(prefix='actql-lookup-fence-') as directory:
                fixture = lookup_fixture.LocalSubmissionLookupTests()
                self.addCleanup(fixture.doCleanups)
                host, core, _, _, submission = fixture.fixture(directory,
                    {'kind': 'ready', 'intentCid': 'sha256:' + 'e' * 64,
                     'admission': json.dumps(admission)})
                failure = LocalCoreError('validate_submission_lookup', -32)
                validations = [None, failure] if after_copy else [failure]
                with patch.object(core, 'validate_submission_lookup', side_effect=validations):
                    with self.assertRaises(LocalCoreError) as failed:
                        host._read_original_reference(submission, kind=4)
                self.assertIs(failed.exception, failure)
                output = host._projections[-1]
                self.assertIs(core._loans[output.ticket], output)
                self.assertEqual(bool(core._inputs[output.ticket].payload), after_copy)
                self.assertFalse(host._run_loans)
                self.assertFalse(host._physical_work)
                self.assertTrue(host.close())

    def test_attachment_copy_keeps_the_original_reader_and_bounds(self):
        import json
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        wire = json.dumps({'ref': reference, 'durability': 'durable', 'revision': 7}).encode()
        for mode in ('complete', 'out-of-memory', 'changed-reader'):
            with self.subTest(mode=mode), TemporaryDirectory(prefix='actql-attachment-copy-') as directory:
                fixture = lookup_fixture.LocalSubmissionLookupTests()
                self.addCleanup(fixture.doCleanups)
                host, core, _, _, _ = fixture.fixture(directory, wire, run_reference=reference)
                installation = host._active()
                source = host._copy(json.dumps(reference).encode())
                value = core.reserve_submission_projection(host._configuration.handle, source, 5,
                                                           cleanup=lambda: True)
                host._projections.append(value)
                host._append_sources[value.ticket] = source
                calls, copies = [], []
                original_call = core._call
                offset = 32
                connection = installation._store._connection

                class Memory:
                    def data_len(self, store):
                        return offset + len(wire)

                    def read(self, store, start, stop):
                        copies.append((start, stop))
                        return bytearray(wire)

                def call(family, name, *args):
                    if (family, name) != ('submission', 'read_saved_admission'):
                        return original_call(family, name, *args)
                    calls.append(args)
                    self.assertTrue(connection.in_transaction)
                    if mode == 'changed-reader':
                        changed = connection.execute('UPDATE main.actql_records SET body = body')
                        self.assertGreater(changed.rowcount, 0)
                    return (len(wire) << 32) | (offset + (mode == 'out-of-memory'))

                with (patch.object(core, '_call', side_effect=call),
                      patch.object(core, '_read_closed_projection',
                                   wraps=type(core)._read_closed_projection.__get__(core)),
                      patch.object(core, '_closed_publisher_memory', return_value=True),
                      patch.object(core, '_exports', {'memory': Memory()}, create=True),
                      patch.object(core, '_store', object(), create=True)):
                    copied = []
                    def inspect(current):
                        copied.append(core.read_saved_submission_admission(value, current))
                    if mode == 'complete':
                        installation.binding.inspect(inspect)
                        self.assertEqual(copied, [wire])
                    else:
                        issue = LocalCoreError if mode == 'out-of-memory' else LocalStorageError
                        with self.assertRaises(issue):
                            installation.binding.inspect(inspect)
                        self.assertEqual(copied, [])
                        self.assertEqual(core._inputs[value.ticket].payload, b'')
                self.assertEqual(calls, [(value.handle, installation.binding._current.handle)])
                self.assertEqual(copies, [] if mode == 'out-of-memory' else [(offset, offset + len(wire))])
                self.assertTrue(host.close())

    def test_original_transport_does_not_reobserve_semantics_between_query_fences(self):
        with TemporaryDirectory(prefix='actql-snapshot-transport-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            key = store.namespaced_key('original', 'one')
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(key, None, b'original-row')
            observations = []
            def current():
                observations.append('current')
            callbacks = _JournalCallbacks(current, store)
            def inspect(reader):
                callbacks.reader = reader
                before = len(observations)
                self.assertEqual(callbacks.begin(1, 8, 3), 0)
                self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                self.assertEqual(len(observations), before)
                self.assertEqual(callbacks.query(), 0)
                self.assertGreater(len(observations), before)
                before = len(observations)
                self.assertEqual(callbacks.row_copy(0, 0, 3), b'one')
                self.assertEqual(callbacks.row_copy(1, 0, 12), b'original-row')
                self.assertEqual(len(observations), before)
                self.assertEqual(callbacks.release(), 0)
                self.assertEqual(callbacks.check_current(), 0)
                self.assertGreater(len(observations), before)
            store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                inspect=inspect, current=current)
            # A frame is not a currentness token and cannot survive its reader.
            self.assertEqual(callbacks.check_frame(), -41)
            self.assertIsInstance(callbacks.failure, ValueError)

    def test_transport_never_turns_revocation_or_failed_reader_into_permission(self):
        with TemporaryDirectory(prefix='actql-snapshot-refusal-') as directory:
            store = LocalByteStore(Path(directory) / 'original.sqlite', max_records=8,
                max_record_bytes=4096, max_payload_bytes=16384)
            self.addCleanup(store.close)
            store.compare_exchange('epoch', None, b'original-epoch')
            store.compare_exchange(store.namespaced_key('original', 'one'), None, b'original-row')
            active = [True]
            original = PermissionError('original physical current revoked')
            def current():
                if not active[0]:
                    raise original
            callbacks = _JournalCallbacks(current, store)
            def inspect(reader):
                callbacks.reader = reader
                self.assertEqual(callbacks.begin(1, 8, 3), 0)
                self.assertEqual(callbacks.query_copy(0, b'originalone'), 11)
                self.assertEqual(callbacks.query(), 0)
                row = callbacks.row
                active[0] = False
                self.assertEqual(callbacks.check_current(), -41)
                self.assertIs(callbacks.failure, original)
                with self.assertRaises(ValueError):
                    callbacks.row_copy(1, 0, 12)
                self.assertIs(callbacks.row, row)
                self.assertEqual(callbacks.release(), -41)
                active[0] = True
            with self.assertRaises(PermissionError) as failed:
                store.inspect_namespaces((ByteFence('epoch', 0, b'original-epoch'),),
                    inspect=inspect, current=current)
            self.assertIs(failed.exception, original)

    def test_original_operation_observation_joins_its_two_adjacent_current_checks(self):
        fixture = operation_fixture.OriginalOperationCurrentTests()
        self.addCleanup(fixture.doCleanups)
        _, core, _, binding, _ = fixture.fixture()
        def consume(current):
            core._invoking = True
            try:
                with patch.object(binding, '_physical_current', wraps=binding._physical_current) as physical:
                    binding._require_observation_frame(core, current, binding._observed_reader)
                    self.assertEqual(physical.call_count, 1)
            finally:
                core._invoking = False
        with core._host_operation():
            binding.inspect(consume)

    def test_reference_attachment_returns_admission_from_the_same_read(self):
        fixture = lookup_fixture.LocalSubmissionLookupTests()
        self.addCleanup(fixture.doCleanups)
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        import json
        admission = {'ref': reference, 'durability': 'durable', 'revision': 7}
        with TemporaryDirectory(prefix='actql-lookup-handoff-') as directory:
            host, core, _, counts, _ = fixture.fixture(directory,
                {'kind': 'ready', 'intentCid': 'sha256:' + 'e' * 64,
                 'admission': json.dumps(admission)}, run_reference=reference)
            self.assertEqual(json.loads(host._read_original_reference(reference, kind=5)), admission)
            self.assertEqual(counts, {'produce': 1, 'validate': 0})
            self.assertFalse(host._run_loans)
            self.assertFalse(host._physical_work)
            self.assertTrue(host.close())

    def test_mock_saved_attachment_lends_the_distinct_publication_reader(self):
        import json
        fixture = lookup_fixture.LocalSubmissionLookupTests()
        self.addCleanup(fixture.doCleanups)
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        admission = {'ref': reference, 'durability': 'durable', 'revision': 7}
        with TemporaryDirectory(prefix='actql-mock-saved-readers-') as directory:
            host, core, _, counts, _ = fixture.fixture(directory, {
                'kind': 'ready', 'intentCid': 'sha256:' + 'e' * 64,
                'admission': json.dumps(admission)}, run_reference=reference)
            binding = host._installation.binding
            original = core.read_saved_submission_admission

            def read(output, current):
                physical = core._inputs[current.ticket]
                journal = core._journal_callbacks(current.ticket)
                publication = core._journal_callbacks(physical.publication_ticket)
                self.assertIs(journal.reader.owner, binding._store)
                self.assertIs(publication.reader.owner, binding._publication)
                self.assertTrue(binding._store._connection.in_transaction)
                self.assertTrue(binding._publication._connection.in_transaction)
                return original(output, current)

            with (patch.object(host, '_project_configuration', SimpleNamespace(_mock_inputs=object())),
                  patch.object(core, 'read_saved_submission_admission', side_effect=read)):
                self.assertEqual(json.loads(host._read_original_reference(reference, kind=5)), admission)
            self.assertFalse(binding._store._connection.in_transaction)
            self.assertFalse(binding._publication._connection.in_transaction)
            self.assertEqual(counts, {'produce': 1, 'validate': 0})
            self.assertTrue(host.close())


if __name__ == '__main__':
    unittest.main()
