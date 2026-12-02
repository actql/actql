"""Real SQLite metadata/transaction boundaries; not Core Run acceptance."""
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from actql_sdk._local_storage_physical import _record_address
from actql_sdk._local_storage import (ByteFence, ByteWrite, LocalByteStore,
                                      LocalStorageError, LocalStorageCommitUnknown,
                                      LocalStorageWriteCleanupPending, StoredBytes)
from actql_sdk._local_storage_physical import _SQLiteByteDatabase

# Independent opaque byte fixtures. The physical adapter neither parses their
# labels nor issues phase, identity, permission or execution facts.
_EPOCH = b'{"epoch":"e\xcc\x81\\r\\n"}'
_CONFIG = b'{"original":null,"absent":{},"e\xcc\x81/~":"\\r\\n"}'
_RUN = b'original-Core-run-row'
_INTENT = b'original-Core-submitted-row'
_FENCES = (ByteFence('epoch', 0, _EPOCH), ByteFence('config', 0, _CONFIG),
           ByteFence('count', 0, b'0'))
_WRITES = (ByteWrite('count', 0, b'1'), ByteWrite('run', None, _RUN),
           ByteWrite('submitted', None, _INTENT))
_OBSERVED = (StoredBytes(1, b'1'), StoredBytes(0, _RUN), StoredBytes(0, _INTENT))


class LocalFencedBatchTests(unittest.TestCase):
    def store(self, path: Path) -> LocalByteStore:
        return LocalByteStore(path, max_records=8, max_record_bytes=256,
                              max_payload_bytes=1024)

    def initialize(self, store: LocalByteStore) -> None:
        for fence in _FENCES:
            self.assertEqual(store.compare_exchange(fence.key, None, fence.payload), 0)

    def current(self) -> None:
        # A trusted Host calls the typed Core/current port here. This test only
        # checks callback ordering; None cannot itself issue any authority.
        return None

    def ordinary_write_store(self) -> LocalByteStore:
        directory = TemporaryDirectory(prefix='actql-stamped-write-')
        self.addCleanup(directory.cleanup)
        store = LocalByteStore(Path(directory.name) / 'core.sqlite', max_records=16,
                               max_record_bytes=256, max_payload_bytes=1024, ordinary=True)
        self.addCleanup(store.close)
        self.initialize(store)
        return store

    def test_stamped_write_observes_all_original_store_mutation_paths(self) -> None:
        store = self.ordinary_write_store()
        key = store.namespaced_key('journal', 'original')
        self.assertEqual(store.compare_exchange(key, None, b'original'), 0)
        statements: list[str] = []
        store._connection.set_trace_callback(statements.append)
        self.addCleanup(store._connection.set_trace_callback, None)

        def inspect(reader, apply):
            observed = []
            reader.read('journal', 'original', observed.append)
            self.assertEqual(observed, [('original', StoredBytes(0, b'original'))])
            apply()

        def projected():
            return store.compare_exchange_journal_projected_inspected(
                1, lambda _, put: put(ByteWrite('projected', None, b'body')), _FENCES[:2],
                before_commit=self.current, inspect=inspect, current=self.current)

        marks = []
        serial = store._stamped_write_serial
        for operation, expected in (
            (lambda: store.reserve_capacity('example', 'original', 4, 1, 16, 2), True),
            (lambda: store.compare_exchange_many_fenced(_WRITES, _FENCES, current=self.current),
             (1, 0, 0)),
            (projected, (0,)),
            (lambda: store.release_capacity('example', 'original', 4, 1), True),
        ):
            statements.clear()
            with store._observe_sqlite_write() as original:
                self.assertEqual(operation(), expected)
                self.assertIsNone(original.receipt)
            receipt = original.receipt
            self.assertIsNotNone(receipt)
            serial += 1
            self.assertEqual(store._stamped_write_serial, serial)
            self.assertFalse(store._stamped_write_unresolved)
            self.assertEqual((receipt.step, receipt.reply_confirmed, receipt.returned,
                              receipt.active_transaction), ('commit', True, True, False))
            self.assertEqual(receipt.stamp[:2], store.observe_generation())
            marks.append(receipt.stamp[2])
            self.assertEqual(statements[:2], ['BEGIN IMMEDIATE', 'PRAGMA main.data_version'])
            self.assertEqual(statements.count('PRAGMA main.data_version'), 1)
            self.assertEqual(statements.count('COMMIT'), 1)
        self.assertEqual(len(set(marks)), 1)
        self.assertEqual(store.read('projected'), StoredBytes(0, b'body'))
        self.assertEqual(store.read('run'), StoredBytes(0, _RUN))
        self.assertEqual(store.capacity_usage('example').reserved_objects, 0)
        self.assertIsNone(store._write_observation)

    def test_stamped_write_does_not_acknowledge_a_lost_commit_reply(self) -> None:
        store = self.ordinary_write_store()
        commit = _SQLiteByteDatabase.commit
        failure = OSError('original COMMIT reply lost')
        count = store._connection.total_changes

        def lose_reply(database):
            commit(database)
            raise failure

        with store._observe_sqlite_write() as original:
            with patch.object(_SQLiteByteDatabase, 'commit', lose_reply):
                with self.assertRaises(LocalStorageCommitUnknown) as caught:
                    store.compare_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
            self.assertIs(caught.exception.__cause__, failure)
            self.assertIs(caught.exception.cleanup_store, store)
            self.assertFalse(caught.exception.commit_confirmed)
        receipt = original.receipt
        self.assertTrue(store._stamped_write_unresolved)
        self.assertEqual((receipt.step, receipt.reply_confirmed, receipt.returned,
                          receipt.active_transaction), ('commit', False, False, False))
        self.assertEqual(store._connection.total_changes, count + 3)
        self.assertTrue(store._stamped_write_unresolved)
        self.assertEqual(store.read_exchange_many_fenced(_WRITES, _FENCES, current=self.current),
                         _OBSERVED)
        self.assertEqual(store._connection.total_changes, count + 3)

    def test_committed_write_with_refused_return_does_not_issue_acknowledgement(self) -> None:
        store = self.ordinary_write_store()

        def current():
            if not store._connection.in_transaction:
                raise PermissionError('original current refused after COMMIT')

        with store._observe_sqlite_write() as original:
            # The caller can handle the original error without making the
            # failed writer return an acknowledgement.
            with self.assertRaises(LocalStorageCommitUnknown) as caught:
                store.compare_exchange_many_fenced(_WRITES, _FENCES, current=current)
            self.assertTrue(caught.exception.commit_confirmed)
            self.assertIsInstance(caught.exception.__cause__, PermissionError)
        receipt = original.receipt
        self.assertEqual((receipt.step, receipt.reply_confirmed, receipt.returned,
                          receipt.active_transaction), ('commit', True, False, False))
        self.assertEqual(store.read('run'), StoredBytes(0, _RUN))

    def test_stamped_write_distinguishes_rollback_from_unreturned_cleanup(self) -> None:
        for lose_reply in (False, True):
            with self.subTest(lose_reply=lose_reply):
                store = self.ordinary_write_store()
                rollback = _SQLiteByteDatabase.rollback
                conflict = (ByteWrite('epoch', 1, b'stale'),)

                def finish(database):
                    rollback(database)
                    if lose_reply:
                        raise OSError('original ROLLBACK reply lost')

                with store._observe_sqlite_write() as original:
                    with patch.object(_SQLiteByteDatabase, 'rollback', finish):
                        if lose_reply:
                            with self.assertRaises(LocalStorageWriteCleanupPending) as caught:
                                store.compare_exchange_many(conflict)
                            self.assertIs(caught.exception.cleanup_store, store)
                        else:
                            self.assertIsNone(store.compare_exchange_many(conflict))
                receipt = original.receipt
                self.assertEqual((receipt.step, receipt.reply_confirmed, receipt.returned,
                                  receipt.active_transaction),
                                 ('rollback', not lose_reply, not lose_reply,
                                  None if lose_reply else False))

    def test_ordinary_metadata_fence_compares_once_inside_the_existing_snapshot(self) -> None:
        with TemporaryDirectory(prefix='actql-local-ordinary-fence-') as directory:
            with LocalByteStore(Path(directory)/'core.sqlite', max_records=8,
                                max_record_bytes=256, max_payload_bytes=1024, ordinary=True) as store:
                self.initialize(store)
                physical, connection = store._physical, store._connection
                statements = []
                original_execute = type(connection).execute

                def execute(connection, sql, parameters=()):
                    statements.append(sql)
                    return original_execute(connection, sql, parameters)

                physical.begin_read()
                try:
                    with patch.object(type(connection), 'execute', new=execute):
                        self.assertTrue(store._fences_match_locked(_FENCES))
                    self.assertTrue(connection.in_transaction)
                    comparison, = statements
                    self.assertIn('LEFT JOIN main.actql_records', comparison)
                    self.assertIn('END AS difference', comparison)
                    stale = (ByteFence('epoch', 1, _EPOCH), *_FENCES[1:])
                    self.assertFalse(store._fences_match_locked(stale))
                    missing = (ByteFence('missing', 0, _EPOCH), *_FENCES[1:])
                    self.assertFalse(store._fences_match_locked(missing))
                    changed = (ByteFence('epoch', 0, _EPOCH+b'\0'), *_FENCES[1:])
                    self.assertFalse(store._fences_match_locked(changed))
                finally:
                    physical.finish_read()
                self.assertFalse(connection.in_transaction)

    def test_inspected_writes_reuse_prewrite_fences_only_inside_the_original_transaction(self):
        for operation in ('cas', 'capacity'):
            with self.subTest(operation=operation):
                store = self.ordinary_write_store()
                connection = store._connection
                point = store.namespaced_key('journal', 'original')
                self.assertEqual(store.compare_exchange(point, None, b'original'), 0)
                statements, current_checks = [], []

                def current():
                    self.assertTrue(connection.in_transaction or statements[-1] == 'COMMIT')
                    current_checks.append(True)

                def inspect(reader):
                    reader.current()
                    rows = []
                    reader.read('journal', 'original', rows.append)
                    self.assertEqual(rows, [('original', StoredBytes(0, b'original'))])
                    reader.current()

                def write(consume):
                    if operation == 'capacity':
                        return store.reserve_capacity_inspected(
                            'example', 'original', 4, 1, 16, 2, _FENCES,
                            inspect=consume, current=current)
                    return store.compare_exchange_many_inspected(
                        _WRITES, _FENCES, inspect=consume, current=current)

                connection.set_trace_callback(statements.append)
                try:
                    def changed(reader):
                        inspect(reader)
                        connection.execute('UPDATE main.actql_records SET body=? WHERE namespace=? AND record_key=?',
                                           (b'foreign', '', 'config'))
                        reader.current()

                    with self.assertRaisesRegex(LocalStorageError, 'inventory metadata changed'):
                        write(changed)
                    self.assertEqual(statements.count('ROLLBACK'), 1)
                    self.assertNotIn('COMMIT', statements)
                    self.assertEqual(store.read('config'), StoredBytes(0, _CONFIG))
                    self.assertIsNone(store.read('run'))
                    self.assertIsNone(store.read_capacity('example', 'original'))

                    statements.clear()
                    current_checks.clear()
                    self.assertEqual(write(inspect),
                                     True if operation == 'capacity' else (1, 0, 0))
                    self.assertEqual(statements.count('BEGIN IMMEDIATE'), 1)
                    self.assertEqual(statements.count('COMMIT'), 1)
                    comparisons = [i for i, query in enumerate(statements)
                                   if 'END AS difference' in query and 'LEFT JOIN main.actql_records' in query]
                    self.assertEqual(len(comparisons), 2, comparisons)
                    before_write, after_write = comparisons
                    dml = [i for i, query in enumerate(statements) if query.startswith(('INSERT', 'UPDATE'))]
                    self.assertLess(before_write, min(dml))
                    self.assertGreater(after_write, max(dml))
                    self.assertGreater(len(current_checks), 3)
                finally:
                    connection.set_trace_callback(None)

    def test_ordinary_successor_fences_keep_order_across_sql_batches(self):
        with TemporaryDirectory() as directory:
            with LocalByteStore(Path(directory) / 'core.sqlite', max_records=24,
                                max_record_bytes=256, max_payload_bytes=4096, ordinary=True) as store:
                fences = tuple(ByteFence(f'key-{i}', 0, bytes([i])) for i in range(13))
                for fence in fences:
                    self.assertEqual(store.compare_exchange(fence.key, None, fence.payload), 0)
                writes = (ByteWrite(fences[0].key, 0, b'written'),)
                db = store._physical
                conn = store._connection
                db.begin_immediate()
                try:
                    conn.execute('UPDATE actql_records SET revision=1, body=? WHERE namespace=? AND record_key=?',
                                 (writes[0].payload, *_record_address(writes[0].key)))
                    sql = []
                    conn.set_trace_callback(sql.append)
                    self.assertTrue(store._fences_match_locked(fences, writes))
                    self.assertEqual(sum('WITH expected(ordinal' in stmt for stmt in sql), 2)
                    conn.execute('UPDATE actql_records SET body=? WHERE namespace=? AND record_key=?',
                                 (bytes(257), *_record_address(fences[-1].key)))
                    with self.assertRaisesRegex(LocalStorageError, 'Invalid retained Local physical bytes'):
                        store._fences_match_locked(fences, writes)
                    self.assertFalse(store._fences_match_locked(fences))
                finally:
                    db.rollback()
                self.assertEqual(store.read(writes[0].key), StoredBytes(0, fences[0].payload))

    def test_ordinary_metadata_fence_keeps_first_refusal_and_body_bound(self) -> None:
        with TemporaryDirectory(prefix='actql-local-ordinary-fence-refusal-') as directory:
            with LocalByteStore(Path(directory)/'core.sqlite', max_records=8,
                                max_record_bytes=256, max_payload_bytes=1024, ordinary=True) as store:
                self.initialize(store)
                physical, connection = store._physical, store._connection
                connection.execute('UPDATE main.actql_records SET body=? WHERE namespace=? AND record_key=?',
                                   (b'x'*257, '', 'config'))
                stale = (ByteFence('epoch', 1, _EPOCH), _FENCES[1])
                physical.begin_read()
                try:
                    self.assertFalse(store._fences_match_locked(stale))
                    with self.assertRaisesRegex(LocalStorageError, 'Invalid retained Local physical bytes'):
                        store._fences_match_locked(tuple(reversed(stale)))
                finally:
                    physical.finish_read()

    def test_reserved_payload_fence_checks_original_bytes_and_capacity_in_one_read(self):
        with TemporaryDirectory() as directory:
            with LocalByteStore(Path(directory) / 'core.sqlite', max_records=8,
                                max_record_bytes=256, max_payload_bytes=1024, ordinary=True) as store:
                connected = store._connection
                physical = store._physical
                name = 'publication_payload'
                self.assertEqual(store.compare_exchange('result', None, b'sealed'), 0)
                self.assertTrue(store.reserve_capacity(name, 'result', 6, 1, 1024, 8))
                capacity = store.read_capacity(name, 'result')
                self.assertIsNotNone(capacity)
                original = ((ByteFence('result', 0, b'sealed'), capacity),)
                original_execute = type(connected).execute
                statements = []

                def execute(connection, sql, parameters=()):
                    statements.append(sql)
                    return original_execute(connection, sql, parameters)

                physical.begin_immediate()
                try:
                    with patch.object(type(connected), 'execute', new=execute):
                        self.assertTrue(store._originals_match_locked(original))
                    self.assertEqual(len(statements), 1)
                    connected.execute('UPDATE actql_records SET body=? WHERE namespace=? AND record_key=?', (b'edited', '', 'result'))
                    self.assertFalse(store._originals_match_locked(original))
                    connected.execute('UPDATE actql_records SET body=? WHERE namespace=? AND record_key=?', (b'x'*257, '', 'result'))
                    with self.assertRaisesRegex(LocalStorageError, 'Invalid retained Local physical bytes'):
                        store._originals_match_locked(original)
                    connected.execute('UPDATE actql_capacity SET reserved_bytes=7 WHERE reservation_key=?',
                                     ('result',))
                    self.assertFalse(store._originals_match_locked(original))
                finally:
                    physical.rollback()
                self.assertEqual(store.read('result'), StoredBytes(0, b'sealed'))
                self.assertEqual(store.read_capacity(name, 'result'), capacity)

    def test_postcommit_fences_use_one_fresh_statement_after_the_actual_write(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'core.sqlite'
            with LocalByteStore(path, max_records=8, max_record_bytes=256,
                                max_payload_bytes=1024, ordinary=True) as store:
                self.initialize(store)
                comparisons = []
                original_compare = _SQLiteByteDatabase.first_metadata_fence_difference

                def compare(database, rows, max_bytes):
                    comparisons.append((database.in_transaction, len(rows)))
                    return original_compare(database, rows, max_bytes)

                def current():
                    if not store._connection.in_transaction:
                        # Another connection replaces one expected fence only
                        # after the original COMMIT has actually completed.
                        writer = sqlite3.connect(path, isolation_level=None)
                        try:
                            writer.execute('UPDATE main.actql_records SET body = ? WHERE namespace = ? AND record_key = ?',
                                           (b'changed', '', 'config'))
                        finally:
                            writer.close()

                def inspect(reader, apply):
                    reader.read('observation', 'absence', lambda _: None)
                    apply()

                with patch.object(_SQLiteByteDatabase, 'first_metadata_fence_difference', compare):
                    with self.assertRaises(LocalStorageCommitUnknown) as unknown:
                        store.compare_exchange_journal_projected_inspected(
                            1, lambda _, write: write(ByteWrite('retained', None, _RUN)),
                            _FENCES, inspect=inspect, current=current,
                            before_commit=lambda: None)
                self.assertIsInstance(unknown.exception.__cause__, LocalStorageError)
                self.assertIn('publication metadata changed', str(unknown.exception.__cause__))
                self.assertEqual(comparisons, [(True, 3), (True, 3), (False, 3)])
                self.assertEqual(store.read('retained'), StoredBytes(0, _RUN))
                self.assertEqual(store.read('config').payload, b'changed')
                self.assertFalse(store._physical.in_transaction)

    def test_named_census_transfers_keys_and_generations_without_nonselected_bodies(self) -> None:
        namespace = 'client_submission_names'
        first, second = 'a' * 64, 'b' * 64
        with TemporaryDirectory(prefix='actql-local-name-keys-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                self.initialize(store)
                self.assertEqual(store.compare_exchange(
                    store.namespaced_key('client_submission_name_custody', 'retained'), None, b'0'), 0)
                self.assertEqual(store.compare_exchange(
                    store.namespaced_key(namespace, first), None, b'first-name'), 0)
                self.assertEqual(store.compare_exchange(
                    store.namespaced_key(namespace, second), None, b'selected-name'), 0)
                statements: list[str] = []
                store._connection.set_trace_callback(statements.append)

                def inspect(reader):
                    query = reader.query_current
                    self.assertIsNotNone(query)
                    self.assertEqual(query(reader, 2, namespace, '', self.current),
                                     (first, StoredBytes(0, b'')))
                    self.assertEqual(query(reader, 2, namespace, first, self.current),
                                     (second, StoredBytes(0, b'')))
                    self.assertIsNone(query(reader, 2, namespace, second, self.current))
                    self.assertEqual(query(reader, 1, namespace, second, self.current),
                                     (second, StoredBytes(0, b'selected-name')))

                store.inspect_namespaces(_FENCES, inspect=inspect, current=self.current)
                self.assertEqual(statements.count('BEGIN'), 1)
                self.assertEqual(statements.count('ROLLBACK'), 1)
                key_reads = [sql for sql in statements if 'ORDER BY record_key COLLATE BINARY LIMIT 1' in sql
                             and namespace in sql and 'length(body)' in sql]
                self.assertEqual(len(key_reads), 4)
                self.assertEqual(sum('THEN body' in sql for sql in key_reads), 1)
                with self.assertRaisesRegex(ValueError, 'original Local current query'):
                    store.inspect_namespaces(_FENCES, inspect=lambda reader:
                        reader.query_current(reader, 2, 'client_submitted_intents', '', self.current),
                        current=self.current)
                store.close()
                self.assertTrue(store._closed)

    def test_saved_reservation_is_read_without_reopening_the_record(self) -> None:
        with TemporaryDirectory(prefix='actql-local-payload-read-') as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as store:
                self.initialize(store)
                namespace = 'publication_payload'
                key = store.namespaced_key('payload_record', 'original')
                self.assertEqual(store.compare_exchange(key, None, b'original'), 0)
                self.assertTrue(store.reserve_capacity(namespace, key, 37, 1, 1024, 8))
                statements, retained, readers = [], [], []
                store._connection.set_trace_callback(statements.append)

                def inspect(reader):
                    self.assertIs(reader.owner, store)
                    self.assertTrue(store._connection.in_transaction)
                    readers.append(reader)
                    retained.append(reader.read_reserved_capacity(reader, namespace, key))

                store.inspect_namespaces(_FENCES, inspect=inspect, current=self.current)
                reservation, = retained
                self.assertEqual((reservation.namespace, reservation.key, reservation.reserved_bytes,
                                  reservation.reserved_objects), (namespace, key, 37, 1))
                self.assertEqual((statements.count('BEGIN'), statements.count('ROLLBACK')), (1, 1))
                self.assertEqual(sum('FROM main.actql_capacity' in sql for sql in statements), 1)
                self.assertFalse(any('FROM main.actql_records' in sql and key in sql for sql in statements))
                reader, = readers
                with self.assertRaisesRegex(ValueError, 'reader is not active'):
                    reader.read_reserved_capacity(reader, namespace, key)

                missing = store.namespaced_key('payload_record', 'missing')
                store.inspect_namespaces(_FENCES, current=self.current, inspect=lambda actual:
                    self.assertIsNone(actual.read_reserved_capacity(actual, namespace, missing)))
                self.assertFalse(store._connection.in_transaction)
            self.assertTrue(store._closed)

    def test_projected_journal_uses_same_fenced_sqlite_transaction(self) -> None:
        with TemporaryDirectory(prefix='actql-local-projected-journal-') as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as store:
                self.initialize(store)
                row = store.namespaced_key('journal', 'original')
                self.assertEqual(store.compare_exchange(row, None, b'original'), 0)
                events: list[str] = []

                def inspect(reader, stage):
                    self.assertIs(reader.owner, store)
                    self.assertTrue(store._connection.in_transaction)
                    observed = []
                    reader.read('journal', 'original', observed.append)
                    self.assertEqual(observed, [('original', StoredBytes(0, b'original'))])
                    events.append('inspect')
                    stage()

                def before_commit():
                    self.assertTrue(store._connection.in_transaction)
                    self.assertEqual(store._connection.execute(
                        'SELECT revision, body FROM main.actql_records WHERE namespace = ? AND record_key = ?', ('', 'submitted')
                    ).fetchone(), (0, _INTENT))
                    events.append('before_commit')

                def produce(ordinal, consume):
                    events.append('write-' + str(ordinal))
                    consume(_WRITES[ordinal])

                with self.assertRaisesRegex(ValueError, 'physical current and fences'):
                    store.compare_exchange_journal_projected_inspected(
                        len(_WRITES), produce, (), inspect=inspect, current=self.current,
                        before_commit=before_commit)
                self.assertEqual(events, [])

                self.assertEqual(store.compare_exchange_journal_projected_inspected(
                    len(_WRITES), produce, _FENCES[:2], inspect=inspect, current=self.current,
                    before_commit=before_commit), (1, 0, 0))
                self.assertEqual(events, ['inspect', 'write-0', 'write-1', 'write-2', 'before_commit'])
            with self.store(path) as reopened:
                self.assertEqual(tuple(reopened.read(write.key) for write in _WRITES), _OBSERVED)

    def test_projected_journal_distinguishes_rollback_from_postcommit_refusal(self) -> None:
        for committed in (False, True):
            with self.subTest(committed=committed), TemporaryDirectory(
                    prefix='actql-local-projected-journal-cutoff-') as directory:
                path = Path(directory) / 'core.sqlite'
                store = self.store(path)
                with store:
                    self.initialize(store)
                    key = store.namespaced_key('journal', 'original')
                    self.assertEqual(store.compare_exchange(key, None, b'original'), 0)
                    statements: list[str] = []
                    writes: list[int] = []
                    cause = PermissionError('original projected Journal current refused')
                    store._connection.set_trace_callback(statements.append)

                    def read(reader):
                        self.assertIs(reader.owner, store)
                        observed = []
                        reader.read('journal', 'original', observed.append)
                        self.assertEqual(observed, [('original', StoredBytes(0, b'original'))])

                    def inspect(reader, stage):
                        read(reader)
                        stage()

                    def before_commit():
                        self.assertTrue(store._connection.in_transaction)
                        if not committed:
                            raise cause

                    def current():
                        if committed and 'COMMIT' in statements:
                            self.assertFalse(store._connection.in_transaction)
                            raise cause

                    def produce(ordinal, consume):
                        writes.append(ordinal)
                        consume(_WRITES[ordinal])

                    failure = LocalStorageCommitUnknown if committed else PermissionError
                    with self.assertRaises(failure) as caught:
                        store.compare_exchange_journal_projected_inspected(
                            len(_WRITES), produce, _FENCES[:2], inspect=inspect,
                            current=current, before_commit=before_commit)
                    self.assertEqual(writes, [0, 1, 2])
                    self.assertEqual(statements.count('BEGIN IMMEDIATE'), 1)
                    self.assertEqual(statements.count('COMMIT'), int(committed))
                    self.assertEqual(statements.count('ROLLBACK'), int(not committed))
                    if committed:
                        self.assertIs(caught.exception.__cause__, cause)
                        self.assertIs(caught.exception.cleanup_store, store)
                        self.assertTrue(caught.exception.commit_confirmed)
                    else:
                        self.assertIs(caught.exception, cause)

                    store.inspect_namespaces(_FENCES[:2], inspect=read, current=self.current)
                    expected = _OBSERVED if committed else (StoredBytes(0, b'0'), None, None)
                    self.assertEqual(tuple(store.read(write.key) for write in _WRITES), expected)
                self.assertTrue(store._closed)
                with self.store(path) as reopened:
                    self.assertEqual(tuple(reopened.read(write.key) for write in _WRITES), expected)

    def test_file_task_point_bytes_are_borrowed_only_in_original_read(self) -> None:
        namespace = 'client_task_run_materials'
        slot = 'sha256:' + 'a' * 64 + ':0'
        physical_key = LocalByteStore.namespaced_key(namespace, slot)
        with TemporaryDirectory(prefix='actql-local-task-points-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                self.assertEqual(store.compare_exchange(physical_key, None, b'first'), 0)
                backend = type(store._physical)
                scan = backend.scan_range
                acquisitions = []

                def count(physical, lower, upper, limit, **options):
                    if physical is store._physical and lower == physical_key:
                        acquisitions.append(lower)
                    return scan(physical, lower, upper, limit, **options)

                def inspect(expected, *, change=False):
                    def consume(reader):
                        self.assertIsNotNone(reader.query_current)
                        query = reader.query_current
                        current = self.current
                        self.assertEqual(query(reader, 1, namespace, slot, current),
                                         (slot, expected))
                        if change:
                            def current():
                                store._connection.execute(
                                    'UPDATE main.actql_records SET body = ? WHERE namespace = ? AND record_key = ?',
                                    (b'intervening', *_record_address(physical_key)))
                        self.assertEqual(query(reader, 1, namespace, slot, current),
                                         (slot, expected))

                    store._physical.begin_read()
                    try:
                        store._inspect_namespace_locked(consume, (), self.current,
                                                         _retain_task_points=True)
                    finally:
                        store._physical.finish_read()

                with patch.object(backend, 'scan_range', count):
                    inspect(StoredBytes(0, b'first'))
                    self.assertEqual(acquisitions, [physical_key])
                    self.assertEqual(store.compare_exchange(physical_key, 0, b'second'), 1)
                    inspect(StoredBytes(1, b'second'))
                    self.assertEqual(acquisitions, [physical_key] * 2)
                    with self.assertRaisesRegex(LocalStorageError, 'Task point snapshot changed'):
                        inspect(StoredBytes(1, b'second'), change=True)
                    self.assertEqual(acquisitions, [physical_key] * 3)
                self.assertEqual(store.read(physical_key), StoredBytes(1, b'second'))

    def test_exact_originals_and_successors_are_atomic_and_survive_reopen(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fenced-') as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as store:
                self.initialize(store)
                self.assertIsNone(store.read_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current))
                self.assertEqual(store.compare_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current), (1, 0, 0))
                self.assertEqual(store.read('epoch'), StoredBytes(0, _EPOCH))
                self.assertEqual(store.read('config'), StoredBytes(0, _CONFIG))
            with self.store(path) as store:
                self.assertEqual(store.read_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current), _OBSERVED)
                self.assertIsNone(store.read_exchange_many_fenced(
                    _WRITES, (ByteFence('foreign-epoch', 0, _EPOCH),), current=self.current))
                self.assertIsNone(store.read_exchange_many_fenced(
                    _WRITES, (ByteFence('config', 0, _CONFIG.replace(b'\\r\\n', b'\\n')),),
                    current=self.current))

    def test_changed_epoch_configuration_or_count_refuses_all_writes(self) -> None:
        for key in ('epoch', 'config', 'count'):
            for advance in (False, True):
                with self.subTest(key=key, advance=advance):
                    with TemporaryDirectory(prefix='actql-local-fence-change-') as directory:
                        with self.store(Path(directory) / 'core.sqlite') as store:
                            self.initialize(store)
                            if advance:
                                store.compare_exchange(key, 0, b'changed')
                            else:
                                # Even a corrupt physical replacement at the same
                                # generation must fail its independently held bytes.
                                store._connection.execute(
                                    'UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?', (b'changed', *_record_address(key)))
                            self.assertIsNone(store.compare_exchange_many_fenced(
                                _WRITES, _FENCES, current=self.current))
                            self.assertIsNone(store.read('run'))
                            self.assertIsNone(store.read('submitted'))

    def test_competing_target_rolls_back_every_other_target(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fence-conflict-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                self.initialize(store)
                store.compare_exchange('submitted', None, b'foreign')
                self.assertIsNone(store.compare_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current))
                self.assertEqual(store.read('count'), StoredBytes(0, b'0'))
                self.assertIsNone(store.read('run'))
                self.assertEqual(store.read('submitted'), StoredBytes(0, b'foreign'))

    def test_lost_commit_reply_is_observed_without_a_second_write(self) -> None:
        class LostCommit(sqlite3.Connection):
            lose = False
            writes = 0

            def execute(self, sql, *args, **kwargs):
                if sql.startswith(('INSERT', 'UPDATE')):
                    self.writes += 1
                result = super().execute(sql, *args, **kwargs)
                if sql == 'COMMIT' and self.lose:
                    self.lose = False
                    raise OSError('original COMMIT reply lost')
                return result

        connect = sqlite3.connect
        with TemporaryDirectory(prefix='actql-local-fence-ack-') as directory:
            with patch('actql_sdk._local_storage.sqlite3.connect',
                       side_effect=lambda *a, **k: connect(*a, **(k | {'factory': LostCommit}))):
                with self.store(Path(directory) / 'core.sqlite') as store:
                    self.initialize(store)
                    before = store._connection.writes
                    store._connection.lose = True
                    with self.assertRaises(LocalStorageCommitUnknown) as caught:
                        store.compare_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                    self.assertIs(caught.exception.cleanup_store, store)
                    self.assertFalse(caught.exception.commit_confirmed)
                    self.assertIsNone(caught.exception.cleanup_error)
                    self.assertIsInstance(caught.exception.__cause__, OSError)
                    self.assertEqual(str(caught.exception.__cause__), 'original COMMIT reply lost')
                    self.assertEqual(store._connection.writes, before + 3)
                    self.assertEqual(store.read_exchange_many_fenced(
                        _WRITES, _FENCES, current=self.current), _OBSERVED)
                    self.assertEqual(store.read_exchange_many_fenced(
                        _WRITES, _FENCES, current=self.current), _OBSERVED)
                    self.assertEqual(store._connection.writes, before + 3)
                    store.compare_exchange('run', 0, _RUN)
                    self.assertIsNone(store.read_exchange_many_fenced(
                        _WRITES, _FENCES, current=self.current))

    def test_lost_release_commit_reply_preserves_the_original_result_without_retry(self) -> None:
        class LostReply(sqlite3.Connection):
            lose = False
            commit_count = 0

            def execute(self, sql, *args, **kwargs):
                result = super().execute(sql, *args, **kwargs)
                if sql == 'COMMIT':
                    self.commit_count += 1
                    if self.lose:
                        self.lose = False
                        raise primary
                return result

        connect = sqlite3.connect
        primary = OSError('original COMMIT response lost')
        with TemporaryDirectory(prefix='actql-local-fence-release-') as directory:
            path = Path(directory) / 'core.sqlite'
            with patch('actql_sdk._local_storage.sqlite3.connect',
                       side_effect=lambda *a, **k: connect(*a, **(k | {'factory': LostReply}))):
                with self.store(path) as store:
                    self.assertTrue(store.reserve_capacity('space', 'item', 5, 1, 10, 2))
                    self.assertTrue(store.reserve_capacity('space', 'other', 3, 1, 10, 2))
                    before = store._connection.commit_count
                    store._connection.lose = True
                    with self.assertRaises(LocalStorageCommitUnknown) as caught:
                        store.release_capacity('space', 'item', 5, 1)
                    self.assertIs(caught.exception.cleanup_store, store)
                    self.assertIs(caught.exception.__cause__, primary)
                    self.assertFalse(caught.exception.commit_confirmed)
                    self.assertIsNone(caught.exception.cleanup_error)
                    self.assertFalse(store._connection.in_transaction)
                    self.assertEqual(store._connection.commit_count, before + 1)
            with self.store(path) as reopened:
                self.assertIsNone(reopened.read_capacity('space', 'item'))
                other = reopened.read_capacity('space', 'other')
                self.assertIsNotNone(other)
                self.assertEqual((other.reserved_bytes, other.reserved_objects), (3, 1))

    def test_failed_commit_preserves_primary_when_rollback_or_state_read_fails(self) -> None:
        class FailedCommit(sqlite3.Connection):
            armed = False
            refused = False
            rollback_count = 0
            begin_count = 0
            commit_attempt_count = 0

            @property
            def in_transaction(self):
                if self.refused and mode == 'state':
                    self.refused = False
                    raise cleanup
                return super().in_transaction

            def execute(self, sql, *args, **kwargs):
                if sql == 'BEGIN IMMEDIATE':
                    self.begin_count += 1
                if sql == 'COMMIT' and self.armed:
                    self.commit_attempt_count += 1
                    self.refused = True
                    raise primary
                if sql == 'ROLLBACK' and self.armed:
                    self.rollback_count += 1
                    raise cleanup
                return super().execute(sql, *args, **kwargs)

        connect = sqlite3.connect
        primary = sqlite3.IntegrityError('original COMMIT refused')
        cleanup = OSError('original transaction stop unconfirmed')
        for mode in ('rollback', 'state'):
            with self.subTest(mode=mode), TemporaryDirectory(
                    prefix='actql-local-fence-combined-') as directory:
                path = Path(directory) / 'core.sqlite'
                with patch('actql_sdk._local_storage.sqlite3.connect',
                           side_effect=lambda *a, **k: connect(*a, **(k | {'factory': FailedCommit}))):
                    with self.store(path) as store:
                        store._connection.armed = True
                        with self.assertRaises(LocalStorageCommitUnknown) as caught:
                            store.compare_exchange_many((ByteWrite('row', None, _RUN),))
                        self.assertIs(caught.exception.cleanup_store, store)
                        self.assertIs(caught.exception.__cause__, primary)
                        self.assertIs(caught.exception.cleanup_error, cleanup)
                        self.assertEqual(caught.exception._cleanup_phase,
                                         'rollback' if mode == 'rollback' else 'state_inspection')
                        self.assertFalse(caught.exception.commit_confirmed)
                        self.assertTrue(store._connection.in_transaction)
                        self.assertEqual(store._connection.rollback_count, int(mode == 'rollback'))
                        before = store._connection.begin_count
                        with self.assertRaisesRegex(LocalStorageError, 'cleanup is pending'):
                            store.read('row')
                        with self.assertRaisesRegex(LocalStorageError, 'cleanup is pending'):
                            store.reserve_capacity('space', 'item', 5, 1, 10, 2)
                        with self.assertRaisesRegex(LocalStorageError, 'cleanup is pending'):
                            store.compare_exchange_many((ByteWrite('row', None, _RUN),))
                        self.assertEqual(store._connection.begin_count, before)
                        self.assertEqual(store._connection.commit_attempt_count, 1)
                with self.store(path) as reopened:
                    self.assertIsNone(reopened.read('row'))
                    self.assertEqual(reopened.capacity_usage('space').reserved_objects, 0)

    def test_precommit_failure_with_lost_rollback_reply_fences_even_after_stop(self) -> None:
        class LostRollback(sqlite3.Connection):
            armed = False
            rollback_count = 0
            commit_count = 0

            def execute(self, sql, *args, **kwargs):
                result = super().execute(sql, *args, **kwargs)
                if sql == 'COMMIT':
                    self.commit_count += 1
                if sql == 'ROLLBACK' and self.armed:
                    self.rollback_count += 1
                    raise cleanup
                return result

        connect = sqlite3.connect
        primary = PermissionError('original pre-COMMIT refusal')
        cleanup = OSError('original ROLLBACK response lost')

        calls = 0

        def current():
            nonlocal calls
            calls += 1
            if calls == 2:
                raise primary

        with TemporaryDirectory(prefix='actql-local-fence-lost-rollback-') as directory:
            path = Path(directory) / 'core.sqlite'
            with patch('actql_sdk._local_storage.sqlite3.connect',
                       side_effect=lambda *a, **k: connect(*a, **(k | {'factory': LostRollback}))):
                with self.store(path) as store:
                    self.initialize(store)
                    store._connection.armed = True
                    before = store._connection.commit_count
                    with self.assertRaises(LocalStorageWriteCleanupPending) as caught:
                        store.compare_exchange_many_fenced(_WRITES, _FENCES, current=current)
                    self.assertIs(caught.exception.cleanup_store, store)
                    self.assertIs(caught.exception.__cause__, primary)
                    self.assertIs(caught.exception.cleanup_error, cleanup)
                    self.assertEqual(caught.exception._cleanup_phase, 'rollback')
                    self.assertFalse(store._connection.in_transaction)
                    self.assertEqual(store._connection.rollback_count, 1)
                    self.assertEqual(store._connection.commit_count, before)
                    with self.assertRaisesRegex(LocalStorageError, 'cleanup is pending'):
                        store.read('run')
            with self.store(path) as reopened:
                self.assertIsNone(reopened.read('run'))
                self.assertEqual(reopened.read('count'), StoredBytes(0, b'0'))

    def test_current_refusal_before_commit_rolls_back_and_after_commit_is_unknown(self) -> None:
        for refuse_at in (1, 2, 3):
            with self.subTest(refuse_at=refuse_at):
                with TemporaryDirectory(prefix='actql-local-fence-current-') as directory:
                    with self.store(Path(directory) / 'core.sqlite') as store:
                        self.initialize(store)
                        calls = 0

                        def current():
                            nonlocal calls
                            calls += 1
                            if calls == refuse_at:
                                raise PermissionError('typed current port refused')

                        failure = PermissionError if refuse_at < 3 else LocalStorageCommitUnknown
                        with self.assertRaises(failure) as caught:
                            store.compare_exchange_many_fenced(_WRITES, _FENCES, current=current)
                        if refuse_at == 3:
                            self.assertIs(caught.exception.cleanup_store, store)
                            self.assertTrue(caught.exception.commit_confirmed)
                            self.assertIsNone(caught.exception.cleanup_error)
                            self.assertIsNone(caught.exception._cleanup_phase)
                            self.assertIsInstance(caught.exception.__cause__, PermissionError)
                        self.assertEqual(calls, refuse_at)
                        expected = None if refuse_at < 3 else _OBSERVED
                        self.assertEqual(store.read_exchange_many_fenced(
                            _WRITES, _FENCES, current=self.current), expected)
                        with self.assertRaises(PermissionError):
                            store.read_exchange_many_fenced(_WRITES, _FENCES,
                                current=lambda: (_ for _ in ()).throw(PermissionError('revoked')))

    def test_current_callback_cannot_supply_boolean_or_modify_readonly_originals(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fence-callback-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                self.initialize(store)
                for result in (True, False, 0, 1, (), 'allowed'):
                    with self.assertRaises(ValueError):
                        store.compare_exchange_many_fenced(
                            _WRITES, _FENCES, current=lambda: result)
                    with self.assertRaises(ValueError):
                        store.read_exchange_many_fenced(
                            _WRITES, _FENCES, current=lambda: result)
                calls = 0

                def change():
                    nonlocal calls
                    calls += 1
                    if calls == 2:
                        store._connection.execute(
                            'UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?', (b'changed', '', 'config'))

                self.assertIsNone(store.compare_exchange_many_fenced(_WRITES, _FENCES, current=change))
                self.assertEqual(store.read('config'), StoredBytes(0, _CONFIG))
                self.assertIsNone(store.read('run'))

    def test_read_current_recheck_cannot_return_changed_observations(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fence-read-current-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                self.initialize(store)
                store.compare_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                calls = 0

                def change():
                    nonlocal calls
                    calls += 1
                    if calls == 2:
                        store._connection.execute(
                            'UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?', (b'changed', '', 'config'))

                self.assertIsNone(store.read_exchange_many_fenced(_WRITES, _FENCES, current=change))
                self.assertEqual(store.read('config'), StoredBytes(0, _CONFIG))
                self.assertEqual(store.read_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current), _OBSERVED)

    def test_query_failure_is_not_an_unmatched_or_absent_observation(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fence-query-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                self.initialize(store)
                store.compare_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                original = store._read_bytes_locked

                def refuse(key):
                    if key == 'run':
                        raise OSError('original physical query failed')
                    return original(key)

                with patch.object(store, '_read_bytes_locked', side_effect=refuse):
                    with self.assertRaisesRegex(OSError, 'original physical query failed'):
                        store.read_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                self.assertEqual(store.read_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current), _OBSERVED)

    def test_failed_read_cleanup_keeps_the_same_store_pending(self) -> None:
        class Pending(sqlite3.Connection):
            refuse = False

            def execute(self, sql, *args, **kwargs):
                if sql == 'ROLLBACK' and self.refuse:
                    raise OSError('original read cleanup pending')
                return super().execute(sql, *args, **kwargs)

        connect = sqlite3.connect
        with TemporaryDirectory(prefix='actql-local-fence-cleanup-') as directory:
            with patch('actql_sdk._local_storage.sqlite3.connect',
                       side_effect=lambda *a, **k: connect(*a, **(k | {'factory': Pending}))):
                with self.store(Path(directory) / 'core.sqlite') as store:
                    self.initialize(store)
                    store.compare_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                    store._connection.refuse = True
                    with self.assertRaisesRegex(OSError, 'original read cleanup pending'):
                        store.read_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                    self.assertTrue(store._connection.in_transaction)
                    self.assertFalse(store._closed)
                    with self.assertRaisesRegex(LocalStorageError, 'cleanup is pending'):
                        store.read_exchange_many_fenced(_WRITES, _FENCES, current=self.current)
                    self.assertTrue(store._connection.in_transaction)
                    store._connection.refuse = False
                    store._connection.execute('ROLLBACK')
                    self.assertEqual(store.read_exchange_many_fenced(
                        _WRITES, _FENCES, current=self.current), _OBSERVED)

    def test_malformed_or_unbounded_fences_refuse_before_database_io(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fence-invalid-') as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                for fences in ((), (_FENCES[0], _FENCES[0]),
                               (ByteFence('epoch', True, _EPOCH),),
                               (ByteFence('epoch', -1, _EPOCH),),
                               (ByteFence('epoch', 0, b'x' * 257),),
                               (ByteFence('count', 1, b'0'),)):
                    with patch.object(store, '_open', side_effect=AssertionError('unexpected I/O')):
                        for method in (store.compare_exchange_many_fenced, store.read_exchange_many_fenced):
                            with self.assertRaises(ValueError):
                                method(_WRITES, fences, current=self.current)

    def test_metadata_fence_and_all_writes_share_the_sqlite_write_lock(self) -> None:
        with TemporaryDirectory(prefix='actql-local-fence-lock-') as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as writer, self.store(path) as other:
                self.initialize(writer)
                other._connection.execute('PRAGMA busy_timeout = 0')
                observed = []

                def compete(query):
                    if query.startswith('SELECT revision,') and 'FROM main.actql_records' in query and not observed:
                        try:
                            other.compare_exchange('config', 0, b'foreign-current')
                        except sqlite3.OperationalError as failure:
                            observed.append(str(failure))
                        else:
                            observed.append('unexpected metadata replacement')

                writer._connection.set_trace_callback(compete)
                self.assertEqual(writer.compare_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current), (1, 0, 0))
                self.assertEqual(observed, ['database is locked'])
                self.assertEqual(writer.read('config'), StoredBytes(0, _CONFIG))
                self.assertEqual(writer.read_exchange_many_fenced(
                    _WRITES, _FENCES, current=self.current), _OBSERVED)
