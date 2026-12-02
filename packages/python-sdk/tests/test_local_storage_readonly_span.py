"""Explicit unchanged-reader checks, not physical current or permission."""
import copy
from contextlib import closing
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
from threading import Thread
import unittest
from unittest.mock import patch

from actql_sdk._local_storage import ByteFence, LocalByteStore, LocalStorageError
from actql_sdk._local_storage_physical import _SQLiteByteDatabase, _TrackedSQLiteConnection


class ReadOnlySpanTests(unittest.TestCase):
    def fixture(self, *, ordinary=False):
        temporary = TemporaryDirectory(prefix='actql-readonly-span-')
        self.addCleanup(temporary.cleanup)
        store = LocalByteStore(Path(temporary.name) / 'store.sqlite3', max_records=16,
                               max_record_bytes=64, max_payload_bytes=256, ordinary=ordinary)
        self.addCleanup(store.close)
        store.compare_exchange('control', None, b'original')
        store.compare_exchange(store.namespaced_key('settings', 'a'), None, b'first')
        return store, (ByteFence('control', 0, b'original'),)

    def inspect(self, store, fences, consume, current=lambda: None):
        def read(reader):
            # The existing reader still requires an actual bounded query.
            reader.query_current(reader, 0, 'settings', '', current)
            consume(reader)
        store.inspect_namespaces(fences, current=current, inspect=read)

    def test_repeated_checks_return_nothing_and_do_not_call_physical_current(self):
        store, fences = self.fixture()
        observations, retained = [], []
        def current():
            observations.append(True)
        def consume(reader):
            retained.append(reader)
            before = len(observations)
            for _ in range(3):
                self.assertIsNone(reader.check_unchanged(reader))
            self.assertEqual(len(observations), before)
        self.inspect(store, fences, consume, current)
        with self.assertRaises(ValueError):
            retained[0].check_unchanged(retained[0])

    def test_data_version_is_sampled_once_before_the_first_snapshot_read(self):
        store, fences = self.fixture(ordinary=True)
        statements, observations, readers = [], [], []
        store._connection.set_trace_callback(statements.append)
        self.addCleanup(store._connection.set_trace_callback, None)

        def current():
            return None

        def inspect(reader):
            readers.append(reader)
            stamp = reader.read_stamp(reader)
            self.assertEqual(stamp[:2], store.observe_generation())
            row = reader.query_current(reader, 1, 'settings', 'a', current)[1]
            observations.append((stamp, row))
            self.assertEqual(reader.read_stamp(reader), stamp)

        store.inspect_namespaces(fences, inspect=inspect, current=current, _sample_stamp=True)
        self.assertEqual(statements[:2], ['BEGIN', 'PRAGMA main.data_version'])
        self.assertEqual(statements.count('PRAGMA main.data_version'), 1)
        self.assertFalse(store._connection.in_transaction)
        with self.assertRaisesRegex(ValueError, 'reader is not active'):
            readers[0].read_stamp(readers[0])

        # BEGIN DEFERRED by itself permits a peer to commit. The next first
        # PRAGMA pins the mark and the successor row in the same snapshot.
        statements.clear()
        begin = _SQLiteByteDatabase.begin_read
        with closing(sqlite3.connect(store._physical_path, isolation_level=None)) as peer:
            def commit_after_begin(physical):
                begin(physical)
                peer.execute("UPDATE main.actql_records SET revision = 1, body = ? "
                             "WHERE namespace = 'settings' AND record_key = 'a'", (b'second',))

            with patch.object(_SQLiteByteDatabase, 'begin_read', commit_after_begin):
                store.inspect_namespaces(fences, inspect=inspect, current=current, _sample_stamp=True)
        self.assertEqual(statements[:2], ['BEGIN', 'PRAGMA main.data_version'])
        self.assertEqual(statements.count('PRAGMA main.data_version'), 1)
        old, new = observations
        self.assertNotEqual(old[0][2], new[0][2])
        self.assertEqual((old[1].generation, old[1].payload), (0, b'first'))
        self.assertEqual((new[1].generation, new[1].payload), (1, b'second'))

    def test_stamped_reader_can_finish_without_an_additional_metadata_read(self):
        store, fences = self.fixture(ordinary=True)
        statements, observations = [], []
        store._connection.set_trace_callback(statements.append)
        self.addCleanup(store._connection.set_trace_callback, None)

        def inspect(reader):
            before = len(statements)
            observations.append(reader.read_stamp(reader))
            self.assertEqual(len(statements), before)

        store.inspect_namespaces(fences, current=lambda: None, inspect=inspect, _sample_stamp=True)
        self.assertEqual(observations[0][:2], store.observe_generation())
        self.assertEqual(statements[0:2], ['BEGIN', 'PRAGMA main.data_version'])
        self.assertEqual(statements.count('PRAGMA main.data_version'), 1)
        self.assertFalse(store._connection.in_transaction)

    def test_stamp_failure_preserves_the_original_sql_error_and_retires_the_read(self):
        store, fences = self.fixture(ordinary=True)
        connection = store._connection

        def deny_stamp(action, first, second, database, source):
            if action == sqlite3.SQLITE_PRAGMA and first == 'data_version':
                return sqlite3.SQLITE_DENY
            return sqlite3.SQLITE_OK

        connection.set_authorizer(deny_stamp)
        try:
            with self.assertRaisesRegex(sqlite3.DatabaseError, 'not authorized'):
                store.inspect_namespaces(fences, inspect=self.fail, current=self.fail, _sample_stamp=True)
        finally:
            connection.set_authorizer(None)
        self.assertFalse(connection.in_transaction)
        self.assertEqual(store.read('control').payload, b'original')

    def test_stamped_read_refuses_a_replaced_database_before_returning_facts(self):
        store, fences = self.fixture(ordinary=True)
        path = store._physical_path
        retained = path.with_suffix('.original')

        def replace_before_observation(reader):
            path.rename(retained)
            try:
                path.touch(mode=0o600, exist_ok=False)
                reader.read_stamp(reader)
            finally:
                retained.replace(path)

        with self.assertRaisesRegex(LocalStorageError, 'file generation changed'):
            store.inspect_namespaces(fences, inspect=replace_before_observation,
                                     current=lambda: None, _sample_stamp=True)
        self.assertFalse(store._connection.in_transaction)

    def test_ordinary_fences_share_only_their_original_physical_transaction(self):
        store, fences = self.fixture(ordinary=True)
        store.compare_exchange('second-control', None, b'original')
        fences = (*fences, ByteFence('second-control', 0, b'original'))
        original_compare = _SQLiteByteDatabase.first_metadata_fence_difference
        comparisons, currents = [], []

        def compare(database, rows, max_bytes):
            comparisons.append(store._connection._closed_statement_epoch)
            return original_compare(database, rows, max_bytes)

        def current():
            currents.append(True)

        def unchanged(reader):
            for _ in range(3):
                reader.current()

        with patch.object(_SQLiteByteDatabase, 'first_metadata_fence_difference', compare):
            self.inspect(store, fences, unchanged, current)
            self.assertEqual(len(comparisons), 1)
            self.assertGreater(len(currents), 3)

            def mutate(reader):
                store._connection.execute("UPDATE main.actql_records SET body = X'666f726569676e'"
                                          " WHERE namespace = '' AND record_key = 'second-control'")
                reader.current()

            with self.assertRaisesRegex(LocalStorageError, 'inventory metadata changed'):
                self.inspect(store, fences, mutate, current)
            self.assertEqual(len(comparisons), 3)
            self.assertLess(comparisons[1], comparisons[2])
            self.assertEqual(store.read('second-control').payload, b'original')

            store.compare_exchange('second-control', 0, b'foreign')
            with self.assertRaisesRegex(LocalStorageError, 'namespace fences changed'):
                self.inspect(store, fences, self.fail, current)
            self.assertEqual(len(comparisons), 4)
        self.assertFalse(store._connection.in_transaction)

    def test_same_transaction_mutations_and_schema_changes_latch_original_failure(self):
        for sql in (
            "INSERT INTO main.actql_records VALUES ('', 'extra', 0, X'01')",
            "UPDATE main.actql_records SET body=X'01' WHERE record_key != 'control'",
            "CREATE TABLE extra (value INTEGER)",
            "CREATE TEMP TABLE actql_records (namespace TEXT, record_key TEXT, revision INTEGER, body BLOB)",
        ):
            with self.subTest(sql=sql):
                store, fences = self.fixture()
                failures = []
                def consume(reader):
                    reader.check_unchanged(reader)
                    store._connection.execute(sql)
                    for _ in range(2):
                        with self.assertRaises(LocalStorageError) as raised:
                            reader.check_unchanged(reader)
                        failures.append(raised.exception)
                    self.assertIs(failures[0], failures[1])
                with self.assertRaises(LocalStorageError) as outer:
                    self.inspect(store, fences, consume)
                self.assertIs(outer.exception, failures[0])
                self.assertFalse(store._connection.in_transaction)

    def test_same_size_cancellation_change_invalidates_original_reader(self):
        store, fences = self.fixture()
        key = store.namespaced_key('client_cancellations', 'original')
        store.compare_exchange(key, None, b'initial')
        failures = []

        def consume(reader):
            reader.check_unchanged(reader)
            store._connection.execute("UPDATE main.actql_records SET body = ? WHERE namespace "
                                      "= 'client_cancellations' AND record_key = 'original'", (b'revised',))
            changed = store._connection.execute(
                "SELECT revision, body FROM main.actql_records WHERE namespace "
                "= 'client_cancellations' AND record_key = 'original'"
            ).fetchone()
            self.assertEqual(changed, (0, b'revised'))
            with self.assertRaises(LocalStorageError) as raised:
                reader.check_unchanged(reader)
            failures.append(raised.exception)

        with self.assertRaises(LocalStorageError) as outer:
            self.inspect(store, fences, consume)
        self.assertIs(outer.exception, failures[0])
        self.assertFalse(store._connection.in_transaction)
        self.assertEqual(store.read(key).payload, b'initial')

    def test_other_connection_replacement_is_visible_only_to_a_fresh_reader(self):
        store, fences = self.fixture()
        originals = (
            ('client_cancellations', b'cancel-a', b'cancel-b'),
            ('client_cancel_originals', b'hash-a', b'hash-b'),
            ('client_runs', b'{"value":"run-a"}', b'{"value":"run-b"}'),
        )
        for namespace, earlier, later in originals:
            self.assertEqual(len(earlier), len(later))
            store.compare_exchange(store.namespaced_key(namespace, 'original'), None, earlier)

        writer = sqlite3.connect(store._physical_path, timeout=0, isolation_level=None)
        self.addCleanup(writer.close)
        self.assertEqual(writer.execute('PRAGMA journal_mode').fetchone(), ('delete',))
        local_changes = store._connection.total_changes
        held = []

        def stage_replacements():
            writer.execute('BEGIN IMMEDIATE')
            for namespace, _, later in originals:
                cursor = writer.execute("UPDATE main.actql_records SET body = ? WHERE namespace = ? "
                                        "AND record_key = 'original'", (later, namespace))
                self.assertEqual(cursor.rowcount, 1)
                cursor.close()

        def verify(reader, *, changed):
            for namespace, earlier, later in originals:
                key, row = reader.query_current(reader, 1, namespace, 'original', current)
                self.assertEqual((key, row.generation, row.payload),
                                 ('original', 0, later if changed else earlier))

        def current():
            return None

        def consume(reader):
            held.append(reader)
            verify(reader, changed=False)
            stage_replacements()
            try:
                with self.assertRaises(sqlite3.OperationalError) as blocked:
                    writer.commit()
                self.assertEqual(blocked.exception.sqlite_errorcode, sqlite3.SQLITE_BUSY)
                reader.check_unchanged(reader)
                verify(reader, changed=False)
            finally:
                writer.rollback()

        self.inspect(store, fences, consume, current)
        stage_replacements()
        writer.commit()
        self.assertEqual(store._connection.total_changes, local_changes)
        with self.assertRaises(ValueError):
            held[0].check_unchanged(held[0])
        self.inspect(store, fences, lambda reader: verify(reader, changed=True), current)

    def test_unchanged_transaction_does_not_authorize_a_revoked_current(self):
        store, fences = self.fixture()
        original = ValueError('Original current revoked')
        revoked = False

        def current():
            if revoked:
                raise original

        def consume(reader):
            nonlocal revoked
            reader.check_unchanged(reader)
            revoked = True
            reader.check_unchanged(reader)
            with self.assertRaises(ValueError) as refused:
                reader.current()
            self.assertIs(refused.exception, original)

        with self.assertRaises(ValueError) as outer:
            self.inspect(store, fences, consume, current)
        self.assertIs(outer.exception, original)
        self.assertFalse(store._connection.in_transaction)

    def test_schema_change_before_or_during_check_latches_original_failure(self):
        for schema, when in (('main', 'before'), ('temp', 'during')):
            with self.subTest(schema=schema, when=when):
                store, fences = self.fixture()
                database, connection = store._physical, store._connection
                original_snapshot = type(database)._snapshot_identity
                failures = []

                def consume(reader):
                    baseline = original_snapshot(database)
                    control = connection._transaction_epoch
                    schema_index = 0 if schema == 'main' else 1

                    def mutate():
                        connection.execute(f'CREATE TABLE {schema}.replacement (value BLOB)')
                        observed = original_snapshot(database)
                        self.assertEqual(observed[:3], baseline[:3])
                        self.assertNotEqual(observed[3][schema_index], baseline[3][schema_index])
                        self.assertEqual(connection._transaction_epoch, control)

                    def observe(actual):
                        self.assertIs(actual, database)
                        mutate()
                        return original_snapshot(actual)

                    if when == 'before':
                        mutate()
                        with self.assertRaises(LocalStorageError) as refused:
                            reader.check_unchanged(reader)
                    else:
                        with patch.object(type(database), '_snapshot_identity', observe):
                            with self.assertRaises(LocalStorageError) as refused:
                                reader.check_unchanged(reader)
                    failures.append(refused.exception)
                    with self.assertRaises(LocalStorageError) as repeated:
                        reader.check_unchanged(reader)
                    self.assertIs(repeated.exception, failures[0])

                with self.assertRaises(LocalStorageError) as outer:
                    self.inspect(store, fences, consume)
                self.assertIs(outer.exception, failures[0])
                self.assertFalse(connection.in_transaction)

    def test_transaction_replacement_and_supplier_replacement_are_rejected(self):
        for mutation in ('commit', 'restart', 'rollback', 'rollback_restart',
                         'adapter', 'connection', 'store_connection'):
            with self.subTest(mutation=mutation):
                store, fences = self.fixture()
                database, connection = store._physical, store._connection
                other = sqlite3.connect(':memory:', isolation_level=None)
                self.addCleanup(other.close)
                failures = []
                def consume(reader):
                    if mutation in ('commit', 'restart'):
                        database.commit()
                        if mutation == 'restart':
                            database.begin_read()
                    elif mutation in ('rollback', 'rollback_restart'):
                        database.rollback()
                        if mutation == 'rollback_restart':
                            database.begin_read()
                    elif mutation == 'adapter':
                        store._physical = object()
                    elif mutation == 'connection':
                        database._connection = other
                        other.execute('BEGIN')
                    else:
                        store._connection = other
                    try:
                        with self.assertRaises((ValueError, LocalStorageError)) as raised:
                            reader.check_unchanged(reader)
                        failures.append(raised.exception)
                    finally:
                        store._physical = database
                        store._connection = connection
                        database._connection = connection
                    with self.assertRaises(type(failures[0])) as repeated:
                        reader.check_unchanged(reader)
                    self.assertIs(repeated.exception, failures[0])
                with self.assertRaises((ValueError, LocalStorageError)) as outer:
                    self.inspect(store, fences, consume)
                self.assertIs(outer.exception, failures[0])

    def test_closed_connection_is_refused_by_the_port_and_failure_is_latched(self):
        store, fences = self.fixture()
        database = store._physical
        database.begin_read()
        failures = []
        def consume(reader):
            database.close()
            for _ in range(2):
                with self.assertRaises(sqlite3.ProgrammingError) as raised:
                    reader.check_unchanged(reader)
                failures.append(raised.exception)
            self.assertIs(failures[0], failures[1])
        # Exercise the reader directly: enclosing transaction cleanup cannot
        # query a deliberately closed connection and has its own failure path.
        with self.assertRaises(sqlite3.ProgrammingError) as outer:
            store._inspect_namespace_locked(consume, fences, lambda: None)
        self.assertIs(outer.exception, failures[0])

    def test_copied_reader_foreign_thread_and_query_reentry_are_latched(self):
        for mode in ('copy', 'owner', 'thread', 'reentry'):
            with self.subTest(mode=mode):
                store, fences = self.fixture()
                failures = []
                def consume(reader):
                    def invalid():
                        try:
                            reader.check_unchanged(copy.copy(reader) if mode == 'copy' else reader)
                        except ValueError as error:
                            failures.append(error)
                    if mode == 'thread':
                        thread = Thread(target=invalid)
                        thread.start()
                        thread.join()
                    elif mode == 'reentry':
                        reader.scan_after('settings', '', lambda _: invalid())
                    elif mode == 'owner':
                        object.__setattr__(reader, 'owner', object())
                        try:
                            invalid()
                        finally:
                            object.__setattr__(reader, 'owner', store)
                    else:
                        invalid()
                    self.assertEqual(len(failures), 1)
                    with self.assertRaises(ValueError) as repeated:
                        reader.check_unchanged(reader)
                    self.assertIs(repeated.exception, failures[0])
                with self.assertRaises(ValueError) as outer:
                    self.inspect(store, fences, consume)
                self.assertIs(outer.exception, failures[0])

    def test_swallowed_reentry_during_snapshot_observation_is_not_success(self):
        store, fences = self.fixture()
        original = type(store._physical)._snapshot_identity
        failures = []
        def consume(reader):
            def observe(database):
                try:
                    reader.check_unchanged(reader)
                except ValueError as error:
                    failures.append(error)
                return original(database)
            with patch.object(type(store._physical), '_snapshot_identity', observe):
                with self.assertRaises(ValueError) as raised:
                    reader.check_unchanged(reader)
                self.assertIs(raised.exception, failures[0])
        with self.assertRaises(ValueError) as outer:
            self.inspect(store, fences, consume)
        self.assertIs(outer.exception, failures[0])

    def test_non_exact_adapter_has_no_port_and_unused_port_does_not_forbid_writes(self):
        store, fences = self.fixture()
        original = store._physical
        class PhysicalPort:
            def __getattr__(self, name):
                return getattr(original, name)
        store._physical = PhysicalPort()
        self.inspect(store, fences, lambda reader: self.assertIsNone(reader.check_unchanged))
        store._physical = original
        def write_without_check(reader):
            self.assertIsNotNone(reader.check_unchanged)
            store._connection.execute("INSERT INTO main.actql_records VALUES ('', 'extra', 0, X'01')")
        self.inspect(store, fences, write_without_check)

    def test_plain_sqlite_connection_does_not_supply_unchanged_port(self):
        store, fences = self.fixture()
        original, connection = store._physical, store._connection
        ordinary = sqlite3.connect(':memory:', isolation_level=None)
        self.addCleanup(ordinary.close)
        connection.backup(ordinary)
        store._physical, store._connection = _SQLiteByteDatabase(ordinary), ordinary
        try:
            self.inspect(store, fences, lambda reader: self.assertIsNone(reader.check_unchanged))
        finally:
            store._physical, store._connection = original, connection

    def test_saved_source_compares_exact_points_inside_the_original_read(self):
        temporary = TemporaryDirectory(prefix='actql-saved-source-points-')
        self.addCleanup(temporary.cleanup)
        store = LocalByteStore(Path(temporary.name) / 'store.sqlite3', max_records=16,
                               max_record_bytes=128, max_payload_bytes=512)
        self.addCleanup(store.close)
        run_key = store.namespaced_key('client_runs', 'sha256:' + 'a' * 64)
        index_key = store.namespaced_key('public_index', 'b' * 64)
        run_body = b'{"state":"succeeded"}'
        index_body = b'sha256:' + b'c' * 64
        store.compare_exchange(run_key, None, run_body)
        store.compare_exchange(index_key, None, index_body)
        database = store._physical
        run = (run_key, 0, run_body)
        index = (index_key, 0, index_body)

        with self.assertRaisesRegex(ValueError, 'exact-row batch'):
            database.first_exact_row_difference((run, index), 128)
        database.begin_read()
        queries = []
        store._connection.set_trace_callback(queries.append)
        try:
            self.assertIsNone(database.first_exact_row_difference((run, index), 128))
            self.assertEqual(len(queries), 1)
            self.assertTrue(queries[0].lstrip().startswith(('SELECT','WITH')))
            for wrong in (((run_key, 1, run_body), index),
                          ((run_key, 0, b'{"state":"cancelled"}'), index),
                          (run, (index_key, 1, index_body)),
                          (run, (index_key, 0, b'sha256:' + b'd' * 64)),
                          (run, (store.namespaced_key('public_index', 'e' * 64), 0, index_body))):
                self.assertEqual(database.first_exact_row_difference(wrong, 128), 'changed')
            self.assertEqual(len(queries), 6)
            targets = ((index_key, len(index_body), 64),)
            expected = database.read_body_batch((), targets, 512)
            self.assertEqual(expected, [(0, 1, 0, len(index_body), 16 + 32 + 64 + len(index_body), index_body)])
            self.assertEqual(database.read_body_batch((run, index), targets, 512), expected)
            self.assertEqual(len(queries), 8)
            self.assertIsNone(database.read_body_batch(
                ((run_key, 0, b'{"state":"cancelled"}'), index), targets, 512))
            self.assertEqual(len(queries), 9)
            small = database.read_body_batch((run, index), targets, 1)
            self.assertIsNone(small[0][-1])
        finally:
            store._connection.set_trace_callback(None)
            database.finish_read()
        self.assertFalse(store._connection.in_transaction)

    def test_guarded_payload_batch_does_not_expose_rows_after_over_limit_schema(self):
        store, _ = self.fixture()
        run = store.namespaced_key('client_runs', 'run')
        index = store.namespaced_key('public_index', 'index')
        schema = store.namespaced_key('result_schema', 'schema')
        record = store.namespaced_key('payload_record', 'material')
        allocation = store.namespaced_key('publication_payload_allocation', 'material')
        for key, body in ((run, b'{}'), (index, b'index'), (schema, b'schema'),
                          (record, b'record'), (allocation, b'allocation')):
            store.compare_exchange(key, None, body)
        database = store._physical
        database.begin_read()
        try:
            guards = ((run, 0, b'{}'), (index, 0, b'index'))
            targets = ((schema, 6, 6), (record, 6, 8), (allocation, 10, 8))
            rows = database.read_body_batch(guards, targets, 256)
            self.assertEqual([row[-1] for row in rows], [b'schema', b'record', b'allocation'])
            refused = database.read_body_batch(guards, ((schema, 5, 6), *targets[1:]), 256)
            self.assertEqual(len(refused), 1)
            self.assertEqual((refused[0][0], refused[0][1], refused[0][-1]), (0, 3, None))
            self.assertIsNone(database.read_body_batch(((run, 1, b'{}'), guards[1]), targets, 256))
        finally:
            database.finish_read()

    def test_savepoint_controls_preserve_outer_snapshot_but_not_write_free_span(self):
        store, fences = self.fixture()
        def consume(reader):
            connection = store._connection
            original = store._physical._snapshot_identity()
            control = connection._transaction_epoch
            connection.execute('SAVEPOINT held')
            connection.execute("UPDATE main.actql_records SET body=X'01' WHERE record_key != 'control'")
            connection.execute('/* before */ ROLLBACK /* middle */ TRANSACTION -- line\n TO held')
            connection.execute('RELEASE held')
            observed = store._physical._snapshot_identity()
            self.assertEqual(observed[1], original[1])
            self.assertGreater(observed[2], original[2])
            self.assertEqual(connection._transaction_epoch, control)
            # General readers still re-fence the unchanged control row in the
            # same outer transaction after rolling back a temporary mutation.
            reader.current()
            with self.assertRaises(LocalStorageError):
                reader.check_unchanged(reader)
        with self.assertRaises(LocalStorageError):
            self.inspect(store, fences, consume)

    def test_observation_does_not_require_sqlite_trace(self):
        connection = sqlite3.connect(':memory:', isolation_level=None,
                                     factory=_TrackedSQLiteConnection)
        self.addCleanup(connection.close)
        database = _SQLiteByteDatabase(connection)
        first, second = [], []
        for callback in (first.append, second.append, None):
            connection.set_trace_callback(callback)
            for start, finish in ((database.begin_read, database.finish_read),
                                  (database.begin_immediate, database.commit)):
                before = connection._transaction_epoch
                start()
                self.assertTrue(connection.in_transaction)
                self.assertEqual(connection._transaction_epoch, before + 1)
                connection.execute("SELECT 'BEGIN COMMIT ROLLBACK'").fetchone()
                self.assertEqual(connection._transaction_epoch, before + 1)
                finish()
                self.assertFalse(connection.in_transaction)
                self.assertEqual(connection._transaction_epoch, before + 2)
        self.assertEqual(first, second)
        self.assertEqual(first, [
            'BEGIN', "SELECT 'BEGIN COMMIT ROLLBACK'", 'ROLLBACK',
            'BEGIN IMMEDIATE', "SELECT 'BEGIN COMMIT ROLLBACK'", 'COMMIT',
        ])

    def test_owned_boundary_inside_diagnostic_callback_advances_epoch(self):
        connection = sqlite3.connect(':memory:', isolation_level=None,
                                     factory=_TrackedSQLiteConnection)
        self.addCleanup(connection.close)
        database = _SQLiteByteDatabase(connection)
        database.begin_read()
        invoked = False

        def trace(statement):
            nonlocal invoked
            if not invoked:
                invoked = True
                database.commit()
                database.begin_read()
                raise RuntimeError('SQLite owns diagnostic callback exceptions')

        connection.set_trace_callback(trace)
        before = connection._transaction_epoch
        self.assertEqual(connection.execute('SELECT 1').fetchone(), (1,))
        self.assertTrue(invoked)
        self.assertTrue(connection.in_transaction)
        self.assertEqual(connection._transaction_epoch, before + 2)
        connection.set_trace_callback(None)
        database.finish_read()


if __name__ == '__main__':
    unittest.main()
