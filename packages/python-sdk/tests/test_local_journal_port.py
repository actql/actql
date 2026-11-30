"""Independent physical transport oracles, not public Run/COMMIT acceptance."""
import copy
from contextlib import closing
from pathlib import Path
from struct import unpack_from
from tempfile import TemporaryDirectory
from threading import RLock
import sqlite3
import unittest
from unittest.mock import patch

from actql_sdk._local_core import (
    LocalCore, LocalCoreError, LOCAL_CORE_ABI, _IMPORT_SIGNATURES,
    _JOURNAL_SIGNATURES, _Output, _PhysicalInput,
)
from actql_sdk._local_journal_port import _JournalCallbacks
from actql_sdk._local_storage import (
    LocalByteStore, LocalStorageError, ByteWrite, ByteFence, StoredBytes, _NamespaceReader,
)
from actql_sdk._local_storage_physical import _SQLiteByteDatabase
from actql_sdk import _wire as wire
from actql_sdk._values import decode_json
from local_abi_declaration_fixture import assert_current_local_abi, original_byte_fixture_port


_BODY_BATCH_REQUEST = 'requested(ordinal, namespace, record_key, body_limit, key_bytes)'


def scalar_reader_check(view, required, current):
    """Required checker for neutral scalar readers, never a production factory.

    Synthetic wrappers retain their original delegated physical fence and
    separately owned callback failure; actual Store readers use their own port.
    """
    view.check_fences(view, required)
    if current() is not None:
        raise ValueError('Scalar reader current cannot return permission')


def query(callbacks, mode, namespace, key):
    left, right = namespace.encode(), key.encode()
    status = callbacks.begin(mode, len(left), len(right))
    if status != 0:
        return status
    if callbacks.query_copy(0, left) != len(left):
        return -41
    if right and callbacks.query_copy(len(left), right) != len(right):
        return -41
    return callbacks.query()


class LocalJournalPhysicalPortTests(unittest.TestCase):
    def setUp(self):
        self.directory = TemporaryDirectory(prefix='actql-python-journal-port-')
        self.addCleanup(self.directory.cleanup)
        self.path = Path(self.directory.name) / 'original.sqlite'
        self.store = LocalByteStore(self.path, max_records=12,
                                   max_record_bytes=512, max_payload_bytes=4096)
        self.addCleanup(self.store.close)
        self.namespace = 'e\u0301:/~'
        self.key = 'k\x00/~😀'
        self.raw = b'{"e\xcc\x81":"line\\r\\n","nullable":null,"n":1.25}'
        self.record_key = self.store.namespaced_key(self.namespace, self.key)
        self.assertEqual(self.store.compare_exchange('epoch', None, b'original'), 0)
        self.assertEqual(self.store.compare_exchange(self.record_key, None, self.raw), 0)
        self.fences = (ByteFence('epoch', 0, b'original'),)
        self.writes = (ByteWrite('outcome', None, b'original-Core-write'),)
        self.callbacks = _JournalCallbacks(lambda: None, self.store)

    def inside(self, fn):
        def inspect(reader):
            self.callbacks.reader = reader
            try:
                fn()
            finally:
                self.callbacks.reader = None
        return self.store.compare_exchange_many_inspected(
            self.writes, self.fences, inspect=inspect, current=lambda: None)

    def raw_row(self):
        callbacks = self.callbacks
        key, row = callbacks.row
        self.assertEqual(len(key), len(self.key.encode()))
        self.assertEqual(len(row.payload), len(self.raw))
        return (callbacks.row_copy(0, 0, len(key)),
                callbacks.row_copy(1, 0, len(row.payload)), row.generation)

    def test_task_material_bundle_preserves_slots_without_copying_the_sentinel(self):
        run = 'sha256:' + 'a' * 64
        keys = [f'{run}:{ordinal}' for ordinal in range(4)]
        table = 'client_task_run_materials'
        for ordinal, body in ((0, b'original material'), (1, b'over budget'), (3, b'sentinel')):
            self.assertEqual(self.store.compare_exchange(
                self.store.namespaced_key(table, keys[ordinal]), None, body), 0)
        current = self.callbacks.current
        statements = []
        self.store._connection.set_trace_callback(statements.append)
        requested = tuple((table, key, limit) for key, limit in
                          zip(keys, (17, 1, 17, 0), strict=True))
        def inspect(reader):
            body = reader.read_body_batch(reader, requested, 4096, current)
            self.assertEqual(self.body_rows(body), [
                (0, 1, keys[0], 0, b'original material'),
                (1, 3, '', 0, b''),
            ])

        self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        observed = [sql for sql in statements if _BODY_BATCH_REQUEST in sql]
        self.assertEqual(len(observed), 1)
        self.assertFalse(self.store._connection.in_transaction)

    def body_rows(self, wire):
        rows = []
        tag, count, extent = unpack_from('<IIq', wire)
        self.assertEqual((tag, extent), (0, len(wire)))
        offset = 16
        for _ in range(count):
            ordinal, status, generation, key_bytes, body_bytes = unpack_from('<IIqqq', wire, offset)
            offset += 32
            key = bytes(wire[offset:offset + key_bytes]).decode('utf-8')
            offset += key_bytes
            body = bytes(wire[offset:offset + body_bytes])
            offset += body_bytes
            rows.append((ordinal, status, key, generation, body))
        self.assertEqual(offset, len(wire))
        return rows

    def test_exact_rows_match_multiple_namespaces_and_report_conflict_in_one_snapshot(self):
        cid = 'sha256:' + '2' * 64
        namespace = 'publication_contract'
        key = self.store.namespaced_key(namespace, cid)
        other_namespace, other_key = 'physical_fixture', 'clé'
        second = self.store.namespaced_key(other_namespace, other_key)
        self.assertEqual(self.store.compare_exchange(key, None, self.raw), 0)
        self.assertEqual(self.store.compare_exchange(second, None, b''), 0)
        self.assertEqual(self.store.compare_exchange(second, 0, b''), 1)
        originals = ((namespace, cid, 0, self.raw), (other_namespace, other_key, 1, b''))
        statements = []
        self.store._connection.set_trace_callback(statements.append)
        held = []

        def current():
            pass

        def inspect(reader):
            held.append(reader)
            self.assertEqual(reader.match_exact_rows(reader, originals, current), 1)
            self.assertEqual(reader.match_exact_rows(reader,
                (originals[0], (other_namespace, other_key, 0, b'')), current), 0)
            row = reader.query_current(reader, 1, namespace, cid, current)
            self.assertEqual(row, (cid, StoredBytes(0, self.raw)))

        self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        batches = [sql for sql in statements if 'WITH expected(ordinal' in sql and cid in sql]
        self.assertEqual(len(batches), 2)
        self.assertTrue(all(other_key in sql for sql in batches))
        self.assertFalse(self.store._connection.in_transaction)
        with self.assertRaisesRegex(ValueError, 'reader is not active'):
            held[0].match_exact_rows(held[0], originals, current)

    def test_exact_rows_preserve_quota_and_refuse_foreign_current(self):
        namespace, key = 'physical_fixture', 'selected'
        self.assertEqual(self.store.compare_exchange(self.store.namespaced_key(namespace, key), None, self.raw), 0)
        originals = ((namespace, key, 0, self.raw),)
        self.store._max_inspection_queries = 1
        statements = []
        self.store._connection.set_trace_callback(statements.append)

        def current():
            pass

        def inspect(reader):
            self.assertEqual(reader.match_exact_rows(reader, originals * 2, current), -41)
            self.assertEqual(reader.match_exact_rows(reader, originals, current), 1)

        self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        self.assertEqual(sum('WITH expected(ordinal' in sql and key in sql for sql in statements), 1)
        self.assertFalse(self.store._connection.in_transaction)

        def foreign(reader):
            reader.match_exact_rows(reader, originals, lambda: None)

        with self.assertRaisesRegex(ValueError, 'original Local exact-row comparison'):
            self.store.inspect_namespaces(self.fences, inspect=foreign, current=current)
        self.assertFalse(self.store._connection.in_transaction)

    def test_initial_publication_size_report_reuses_the_same_original_reader(self):
        namespace = 'publication_contract'
        cids = tuple(f'sha256:{digit * 64}' for digit in ('4', '5'))
        bodies = (b'first body', b'')
        for cid, body in zip(cids, bodies, strict=True):
            self.assertEqual(self.store.compare_exchange(
                self.store.namespaced_key(namespace, cid), None, body), 0)
        requests = tuple((namespace, cid, 32) for cid in cids)
        headers = 16 + 2 * (32 + 71)

        def current():
            pass

        def inspect(reader):
            read = reader.read_body_batch
            size = headers + len(bodies[0])
            required = read(reader, requests, headers, current, 1)
            self.assertEqual(unpack_from('<IIq', required), (1, 0, size))
            self.assertEqual(len(required), 16)
            self.assertEqual(self.body_rows(read(reader, requests[:1], size, current, 1)),
                             [(0, 1, cids[0], 0, bodies[0])])
            self.assertEqual(self.body_rows(read(reader, requests[1:], headers, current, 1)),
                             [(0, 1, cids[1], 0, b'')])

        self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        self.assertFalse(self.store._connection.in_transaction)

    def test_body_bundle_refreshes_exact_same_revision_bytes_in_the_next_read(self):
        revision = 9007199254740993
        with closing(sqlite3.connect(self.path)) as physical, physical:
            physical.execute('UPDATE main.actql_records SET revision=? WHERE namespace=? AND record_key=?',
                             (revision, self.namespace, self.key))
            physical.executemany(
                'INSERT INTO main.actql_records(namespace, record_key, revision, body) VALUES (?, ?, 0, ?)',
                ((self.namespace, 'empty', b''), (self.namespace, 'neighbor', bytes(1024))))
        wanted = ((self.namespace, 'missing', 64), (self.namespace, self.key, 64),
                  (self.namespace, 'empty', 64), ('é:/~', self.key, 64))
        statements = []
        observed = []
        readers = []
        self.store._connection.set_trace_callback(statements.append)

        def inspect(reader):
            readers.append(reader)
            observed.append(self.body_rows(reader.read_body_batch(reader, wanted, 1024, current)))
        current = lambda: None
        self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        expected = [(0, 0, '', 0, b''), (1, 1, self.key, revision, self.raw),
                    (2, 1, 'empty', 0, b''), (3, 0, '', 0, b'')]
        self.assertEqual(observed, [expected])
        queries = [statement for statement in statements if _BODY_BATCH_REQUEST in statement]
        self.assertEqual(len(queries), 1)
        self.assertNotIn("'neighbor'", queries[0])
        self.assertNotIn(b'neighbor'.hex(), queries[0])
        self.assertFalse(self.store._connection.in_transaction)
        with self.assertRaisesRegex(ValueError, 'inventory reader is not active'):
            readers[0].read_body_batch(readers[0], wanted, 1024, current)

        # A different writer changes complete bytes while retaining the physical
        # generation. The next fresh observation must expose the changed bytes.
        changed = self.raw.replace(b'1.25', b'2.25')
        with closing(sqlite3.connect(self.path)) as physical, physical:
            physical.execute('UPDATE main.actql_records SET body=? WHERE namespace=? AND record_key=?',
                             (changed, self.namespace, self.key))
        self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        self.assertEqual(observed, [
            expected, [expected[0], (1, 1, self.key, revision, changed), *expected[2:]],
        ])
        self.assertIsNot(readers[0], readers[1])
        connection = self.store._connection
        self.store.close()
        with self.assertRaises(sqlite3.ProgrammingError):
            connection.execute('SELECT 1')

    def test_body_bundle_reads_only_selected_payloads_and_checks_capacity_before_copy(self):
        empty = self.store.namespaced_key(self.namespace, 'empty')
        other = self.store.namespaced_key(self.namespace, 'unrelated')
        self.assertEqual(self.store.compare_exchange(empty, None, b''), 0)
        self.assertEqual(self.store.compare_exchange(other, None, b'x' * 400), 0)
        with closing(sqlite3.connect(self.path)) as external, external:
            external.execute('UPDATE main.actql_records SET revision=? WHERE namespace=? AND record_key=?',
                             (2**53 + 1, self.namespace, 'empty'))
        names = (self.key, 'missing', 'empty')
        requests = tuple((self.namespace, key, len(self.raw)) for key in names)
        capacity = 16 + 3 * 32 + len(self.key.encode()) + len(b'empty') + len(self.raw)
        statements = []
        original = _SQLiteByteDatabase.read_body_batch

        def query(database, guards, targets, limit, **bounds):
            rows = original(database, guards, targets, limit, **bounds)
            statements.append((targets, [row[-1] for row in rows]))
            return rows

        current = lambda: None

        observed = []
        def inspect(reader):
            observed.append(reader.read_body_batch(reader, requests, capacity, current))

        with patch.object(_SQLiteByteDatabase, 'read_body_batch', query):
            self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
            response, = observed
            self.assertEqual(len(response), capacity)
            self.assertEqual(self.body_rows(response), [
                (0, 1, self.key, 0, self.raw),
                (1, 0, '', 0, b''),
                (2, 1, 'empty', 2**53 + 1, b''),
            ])
            self.assertEqual(len(statements), 1)
            self.assertNotIn(other, [target[0] for target in statements[0][0]])
            def inspect_small(reader):
                short = reader.read_body_batch(reader, requests, capacity - 1, current)
                self.assertEqual(unpack_from('<IIq', short), (1, 0, capacity))
                self.assertEqual(len(short), 16)
            self.store.inspect_namespaces(self.fences, inspect=inspect_small, current=current)
            self.assertEqual(statements[1][1], [None, None, None])
        self.assertFalse(self.store._connection.in_transaction)

    def test_body_bundle_rejects_changed_reader_before_exposing_rows(self):
        current = lambda: None
        requests = ((self.namespace, self.key, len(self.raw)),)
        original = _SQLiteByteDatabase.read_body_batch

        def change(database, guards, targets, limit, **bounds):
            rows = original(database, guards, targets, limit, **bounds)
            database._connection.execute(
                'UPDATE main.actql_records SET body=? WHERE namespace=? AND record_key=?',
                (self.raw.replace(b'1.25', b'2.25'), self.namespace, self.key))
            return rows

        with patch.object(_SQLiteByteDatabase, 'read_body_batch', change):
            with self.assertRaisesRegex(LocalStorageError, 'snapshot changed'):
                self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
                    reader.read_body_batch(reader, requests, 65536, current))
        self.assertFalse(self.store._connection.in_transaction)
        self.assertEqual(self.store.read(self.record_key), StoredBytes(0, self.raw))

    def test_body_bundle_retains_row_refusals_in_original_ordinal_order(self):
        names = (self.key, 'oversized', 'invalid', 'missing')
        for name in names[1:3]:
            key = self.store.namespaced_key(self.namespace, name)
            self.assertEqual(self.store.compare_exchange(key, None, b'withheld'), 0)
        with closing(sqlite3.connect(self.path)) as external, external:
            external.execute('PRAGMA ignore_check_constraints = ON')
            external.execute('UPDATE main.actql_records SET revision=-1 WHERE namespace=? AND record_key=?',
                             (self.namespace, 'invalid'))
        requests = tuple((self.namespace, key, limit) for key, limit in
                         zip(names, (len(self.raw), 1, 32, 32), strict=True))
        current = lambda: None
        packets = []
        self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
            packets.append(reader.read_body_batch(reader, requests, 8192, current)))
        packet, = packets
        self.assertEqual(self.body_rows(packet), [
            (0, 1, names[0], 0, self.raw), (1, 3, '', 0, b'')])
        self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
            packets.append(reader.read_body_batch(reader, requests[2:], 8192, current)))
        self.assertEqual(self.body_rows(packets[-1]), [(0, 2, '', 0, b'')])
        self.assertFalse(self.store._connection.in_transaction)

    def test_settings_inventory_matches_all_originals_in_one_indexed_comparison(self):
        namespace = 'client_local_settings'
        expected = (('file:a', b'a'), ('file:b', b'b'), ('manifest', b'original'))
        for name, body in expected:
            self.assertEqual(self.store.compare_exchange(self.store.namespaced_key(namespace, name),
                                                         None, body), 0)
        current = lambda: None
        database = self.store._physical
        original = _SQLiteByteDatabase.exact_ordered_inventory
        calls = []
        def observe(current_db, start, end, rows, last_limit):
            self.assertIs(current_db, database)
            self.assertTrue(database.in_transaction)
            calls.append(tuple(row[0] for row in rows))
            return original(current_db, start, end, rows, last_limit)

        def inspect(reader):
            reader.check_inventory(reader, namespace, expected, current)

        with patch.object(_SQLiteByteDatabase, 'exact_ordered_inventory', observe), patch.object(
                _SQLiteByteDatabase, 'scan_range', side_effect=AssertionError('Per-row inventory SQL')):
            self.store.inspect_namespaces(self.fences, current=current, inspect=inspect)
            self.assertEqual(calls, [tuple(self.store.namespaced_key(namespace, name)
                                           for name, _ in expected)])
            unexpected = self.store.namespaced_key(namespace, 'z')
            self.assertEqual(self.store.compare_exchange(unexpected, None, b'x'), 0)
            with self.assertRaisesRegex(LocalStorageError, 'membership is incomplete'):
                self.store.inspect_namespaces(self.fences, current=current, inspect=inspect)
            wrong = (('file:a', b'foreign'), *expected[1:])
            with self.assertRaisesRegex(LocalStorageError, 'membership changed'):
                self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
                    reader.check_inventory(reader, namespace, wrong, current))
        self.assertFalse(self.store._connection.in_transaction)

    def test_installation_inventory_reuses_only_the_original_sqlite_read(self):
        store = LocalByteStore(Path(self.directory.name) / 'ordinary.sqlite', max_records=12,
                               max_record_bytes=512, max_payload_bytes=4096, ordinary=True)
        self.addCleanup(store.close)
        adoption = store.namespaced_key('client_local_adoption', 'adoption')
        setting = store.namespaced_key('client_local_settings', 'manifest')
        unexpected = store.namespaced_key('client_local_settings', 'z')
        for key, body in ((adoption, b'adoption'), (setting, b'manifest')):
            self.assertEqual(store.compare_exchange(key, None, body), 0)
        self.assertEqual(store.compare_exchange('epoch', None, b'original'), 0)
        settings = (('manifest', b'manifest'),)
        current = lambda: None
        database = store._physical
        original = type(database).exact_installation_inventory
        comparisons = []
        readers = []

        def compare(original_db, first, second):
            self.assertIs(original_db, database)
            comparisons.append((first[2][0][0], second[2][0][0]))
            return original(original_db, first, second)

        def inspect(reader):
            readers.append(reader)
            verify = reader.check_installation_inventory
            self.assertTrue(verify(reader, b'adoption', settings, current, False))
            self.assertTrue(verify(reader, b'adoption', settings, current, True))

        with patch.object(type(database), 'exact_installation_inventory', compare):
            for _ in range(2):
                store.inspect_namespaces(self.fences, current=current, inspect=inspect)
            self.assertEqual(comparisons, [(adoption, setting)] * 2)
            with self.assertRaisesRegex(ValueError, 'reader is not active'):
                readers[0].check_installation_inventory(readers[0], b'adoption', settings, current, False)

            def inspect_mutation(reader):
                verify = reader.check_installation_inventory
                self.assertTrue(verify(reader, b'adoption', settings, current, False))
                # This intentionally changes the real connection's statement
                # epoch while the same Reader is live.
                store._connection.execute(
                    'UPDATE main.actql_records SET body=? WHERE namespace=? AND record_key=?',
                    (b'changed', 'client_local_adoption', 'adoption'))
                with self.assertRaisesRegex(LocalStorageError, 'membership changed'):
                    verify(reader, b'adoption', settings, current, True)

            with self.assertRaisesRegex(LocalStorageError, 'membership changed'):
                store.inspect_namespaces(self.fences, current=current, inspect=inspect_mutation)
            self.assertEqual(comparisons[-2:], [(adoption, setting), (setting, adoption)])
            self.assertEqual(store.read(adoption).payload, b'adoption')

            self.assertEqual(store.compare_exchange(unexpected, None, b'x'), 0)
            for settings_first, expected_error in ((False, 'changed'), (True, 'is incomplete')):
                with self.subTest(settings_first=settings_first):
                    with self.assertRaisesRegex(LocalStorageError, 'membership ' + expected_error):
                        store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
                            reader.check_installation_inventory(
                                reader, b'foreign', settings, current, settings_first))
        self.assertFalse(store._connection.in_transaction)

    def test_installation_fence_also_observes_exact_inventory_in_its_snapshot(self):
        store = LocalByteStore(Path(self.directory.name) / 'complete.sqlite', max_records=12,
                               max_record_bytes=512, max_payload_bytes=4096, ordinary=True)
        self.addCleanup(store.close)
        adoption = store.namespaced_key('client_local_adoption', 'adoption')
        setting = store.namespaced_key('client_local_settings', 'manifest')
        unexpected = store.namespaced_key('client_local_settings', 'z')
        epoch = 'submission-epoch-authority'
        for key, body in ((adoption, b'adopted'), (setting, b'manifest'), (epoch, b'epoch')):
            self.assertEqual(store.compare_exchange(key, None, body), 0)
        fences = (ByteFence(adoption, 0, b'adopted'), ByteFence(setting, 0, b'manifest'),
                  ByteFence(epoch, 0, b'epoch'))
        current = lambda: None
        settings = (('manifest', b'manifest'),)
        physical = store._physical

        def inspect(reader):
            self.assertTrue(reader.check_installation_inventory(
                reader, b'adopted', settings, current, False))
            self.assertTrue(reader.check_installation_inventory(
                reader, b'adopted', settings, current, True))

        database = type(physical)
        with patch.object(database, 'observe_installation_fences', autospec=True,
                          side_effect=database.observe_installation_fences) as combined, patch.object(
                              database, 'exact_installation_inventory', autospec=True,
                              side_effect=database.exact_installation_inventory) as separate:
            store.inspect_namespaces(fences, current=current, inspect=inspect)
            self.assertEqual(combined.call_count, 1)
            separate.assert_not_called()

            def add_member(reader):
                inspect(reader)
                store._connection.execute(
                    'INSERT INTO main.actql_records(namespace, record_key, revision, body) VALUES (?, ?, 0, ?)',
                    ('client_local_settings', 'z', b'other'))
                inspect(reader)

            with self.assertRaisesRegex(LocalStorageError, 'inventory membership is incomplete'):
                store.inspect_namespaces(fences, current=current, inspect=add_member)
            separate.assert_called_once()
            self.assertIsNone(store.read(unexpected))

            store.compare_exchange(epoch, 0, b'other')
            with self.assertRaisesRegex(LocalStorageError, 'namespace fences changed'):
                store.inspect_namespaces(fences, current=current, inspect=self.fail)
            separate.assert_called_once()
        self.assertFalse(store._connection.in_transaction)

        # The selected manifest may lie beyond the bounded prefix when extra
        # rows precede it. This fails completeness while exact equality and
        # failure precedence still come from the original selected positions.
        for member in ('aaa', 'bbb'):
            key = store.namespaced_key('client_local_settings', member)
            self.assertEqual(store.compare_exchange(key, None, b'extra'), 0)
        adoption_range = ('namespace:21:client_local_adoption:', 'namespace:21:client_local_adoption;')
        settings_range = ('namespace:21:client_local_settings:', 'namespace:21:client_local_settings;')
        expected = ((adoption, 0, b'adopted'), (setting, 0, b'manifest'), (epoch, 1, b'other'))
        physical.begin_read()
        try:
            self.assertEqual(physical.observe_installation_fences(
                expected, 512, adoption_range, settings_range, 1), (None, False))
            self.assertEqual(physical.observe_installation_fences(
                ((adoption, 0, b'foreign'), *expected[1:]), 512, adoption_range, settings_range, 1),
                ('changed', False))
        finally:
            physical.finish_read()

    def test_body_bundle_uses_the_original_cumulative_budget_and_refuses_duplicates(self):
        self.store.close()
        self.store = LocalByteStore(self.path, max_records=12, max_record_bytes=512,
                                    max_payload_bytes=4096, max_inspection_queries=1)
        self.addCleanup(self.store.close)
        entry = (self.namespace, self.key, len(self.raw))
        current = lambda: None
        statements = []
        self.store._connection.set_trace_callback(statements.append)

        def inspect(reader):
            read = reader.read_body_batch
            row, = self.body_rows(read(reader, (entry,), 1024, current))
            self.assertEqual(row, (0, 1, self.key, 0, self.raw))
            read(reader, (entry,), 1024, current)

        with self.assertRaisesRegex(LocalStorageError, 'inspection capacity'):
            self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        self.assertEqual(sum(_BODY_BATCH_REQUEST in sql for sql in statements), 1)

        self.store.close()
        self.store = LocalByteStore(self.path, max_records=12, max_record_bytes=512,
                                    max_payload_bytes=4096)
        self.addCleanup(self.store.close)
        with patch.object(_SQLiteByteDatabase, 'read_body_batch') as physical:
            with self.assertRaisesRegex(ValueError, 'Repeated original Local body-bundle key'):
                self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
                    reader.read_body_batch(reader, (entry, entry), 1024, current))
            physical.assert_not_called()

    def test_body_bundle_rejects_foreign_reader_and_preserves_post_read_refusal(self):
        requested = ((self.namespace, self.key, len(self.raw)),)
        returned = []
        observed = False
        refusal = OSError('original target current observation lost')
        original = _SQLiteByteDatabase.read_body_batch
        def current():
            if observed:
                raise refusal
        def physical(db, guards, targets, limit, **bounds):
            nonlocal observed
            result = original(db, guards, targets, limit, **bounds)
            observed = True
            return result
        with patch.object(_SQLiteByteDatabase, 'read_body_batch') as query:
            with self.assertRaisesRegex(ValueError, 'inventory reader is not active'):
                self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
                    reader.read_body_batch(copy.copy(reader), requested, 1024, current))
            query.assert_not_called()
        with patch.object(_SQLiteByteDatabase, 'read_body_batch', physical):
            with self.assertRaises(OSError) as raised:
                self.store.inspect_namespaces(self.fences, current=current, inspect=lambda reader:
                    returned.append(reader.read_body_batch(reader, requested, 1024, current)))
        self.assertIs(raised.exception, refusal)
        self.assertEqual(returned, [])
        self.assertFalse(self.store._connection.in_transaction)
        self.assertEqual(self.store.read(self.record_key), StoredBytes(0, self.raw))

    def test_body_bundle_keeps_the_first_sql_failure_and_never_retries(self):
        requested = ((self.namespace, self.key, len(self.raw)),)
        current = lambda: None
        calls, caught = [], []
        actual = _SQLiteByteDatabase.read_body_batch
        def read_failure(db, guards, targets, limit, **bounds):
            calls.append(targets)
            connection = self.store._connection
            connection.set_authorizer(lambda action, table, column, *_:
                sqlite3.SQLITE_DENY if action == sqlite3.SQLITE_READ and table == 'actql_records'
                and column == 'revision' else sqlite3.SQLITE_OK)
            try:
                return actual(db, guards, targets, limit, **bounds)
            finally:
                connection.set_authorizer(None)
        def inspect(reader):
            def request():
                return reader.read_body_batch(reader, requested, 1024, current)
            for retry in (request, request, reader.current):
                with self.assertRaises(sqlite3.DatabaseError) as refused:
                    retry()
                caught.append(refused.exception)
        with patch.object(_SQLiteByteDatabase, 'read_body_batch', read_failure):
            with self.assertRaises(sqlite3.DatabaseError) as failed:
                self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        self.assertEqual(failed.exception.sqlite_errorcode, sqlite3.SQLITE_AUTH)
        self.assertEqual(len(caught), 3)
        self.assertTrue(all(error is failed.exception for error in caught))
        self.assertEqual(len(calls), 1)
        self.assertFalse(self.store._connection.in_transaction)
        self.assertEqual(self.store.read(self.record_key), StoredBytes(0, self.raw))

    def test_body_bundle_latches_swallowed_reentry_before_exposing_data(self):
        requested = ((self.namespace, self.key, len(self.raw)),)
        current = lambda: None
        errors, returned, readers = [], [], []
        original = _SQLiteByteDatabase.read_body_batch
        def reenter(db, guards, targets, limit, **bounds):
            reader, = readers
            try:
                reader.read_body_batch(reader, requested, 1024, current)
            except ValueError as issue:
                errors.append(issue)
            return original(db, guards, targets, limit, **bounds)
        def inspect(reader):
            readers.append(reader)
            returned.append(reader.read_body_batch(reader, requested, 1024, current))
        with patch.object(_SQLiteByteDatabase, 'read_body_batch', reenter):
            with self.assertRaises(ValueError) as raised:
                self.store.inspect_namespaces(self.fences, inspect=inspect, current=current)
        self.assertEqual(len(errors), 1)
        self.assertIs(raised.exception, errors[0])
        self.assertEqual(returned, [])
        self.assertFalse(self.store._connection.in_transaction)

    def test_same_store_scan_and_exact_read_preserve_raw_key_body_and_int64(self):
        with closing(sqlite3.connect(self.path)) as physical, physical:
            physical.execute('UPDATE main.actql_records SET revision=? WHERE namespace=? AND record_key=?',
                             (9007199254740993, self.namespace, self.key))
        def consume():
            self.assertEqual(query(self.callbacks, 0, self.namespace, ''), 0)
            self.assertEqual(self.raw_row(), (self.key.encode(), self.raw, 9007199254740993))
            self.assertEqual(self.callbacks.release(), 0)
            self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), 0)
            self.assertEqual(self.raw_row(), (self.key.encode(), self.raw, 9007199254740993))
            self.assertEqual(self.callbacks.release(), 0)
        self.assertEqual(self.inside(consume), (0,))
        self.assertEqual(self.store.read(self.record_key), StoredBytes(9007199254740993, self.raw))

    def test_physical_miss_and_scan_end_do_not_substitute_neighbor_or_composed_namespace(self):
        def consume():
            for mode, namespace, key in [(1, self.namespace, 'missing'),
                                          (0, self.namespace, self.key),
                                          (1, 'é:/~', self.key)]:
                self.assertEqual(query(self.callbacks, mode, namespace, key), 1)
                self.assertIsNone(self.callbacks.row)
                with self.assertRaisesRegex(ValueError, 'Invalid original Local row block'):
                    self.callbacks.row_copy(1, 0, 1)
                self.assertEqual(self.callbacks.release(), 0)
        self.assertEqual(self.inside(consume), (0,))

    def test_query_failure_retains_original_exception_never_a_notfound_observation(self):
        original = sqlite3.OperationalError('original query failure')

        class QueryFailure(sqlite3.Connection):
            fail = False
            def execute(self, sql, *args, **kwargs):
                if self.fail and 'ORDER BY record_key COLLATE BINARY LIMIT 1' in sql:
                    raise original
                return super().execute(sql, *args, **kwargs)
        self.store.close()
        connect = sqlite3.connect
        with patch('actql_sdk._local_storage.sqlite3.connect',
                   side_effect=lambda *a, **k: connect(*a, **(k | {'factory': QueryFailure}))):
            self.store = LocalByteStore(self.path, max_records=12, max_record_bytes=512, max_payload_bytes=4096)
        self.addCleanup(self.store.close)
        self.store._connection.fail = True
        self.callbacks.store = self.store
        def consume():
            self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), -41)
            self.assertIs(self.callbacks.failure, original)
            self.assertEqual(self.callbacks.release(), -41)
        with self.assertRaises(sqlite3.OperationalError) as raised:
            self.inside(consume)
        self.assertIs(raised.exception, original)
        self.assertIsNone(self.store.read('outcome'))

    def test_old_reader_and_permission_boolean_are_unavailable_not_current(self):
        saved = []
        def consume():
            saved.append(self.callbacks.reader)
            self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), 0)
            self.assertEqual(self.callbacks.release(), 0)
        self.assertEqual(self.inside(consume), (0,))
        self.callbacks.reader = saved[0]
        self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), -41)
        self.assertIsInstance(self.callbacks.failure, ValueError)
        wrong = _JournalCallbacks(lambda: True, self.store, reader=saved[0])
        self.assertEqual(wrong.check_current(), -41)
        self.assertIsInstance(wrong.failure, ValueError)

    def test_current_failure_keeps_original_cause_before_query_and_after_bad_retry(self):
        original = PermissionError('original epoch or authority unavailable')
        def refuse():
            raise original
        reader = _NamespaceReader(lambda *args: self.fail('Unexpected query'),
                                  lambda *args: self.fail('Unexpected query'), self.store, lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        callbacks = _JournalCallbacks(refuse, self.store, reader=reader)
        self.assertEqual(query(callbacks, 1, self.namespace, self.key), -41)
        self.assertIs(callbacks.failure, original)
        self.assertEqual(callbacks.query_copy(0, b'a'), -41)
        self.assertIs(callbacks.failure, original)
        self.assertEqual(callbacks.query(), -41)
        self.assertIs(callbacks.failure, original)

    def test_query_transfer_limits_and_order_refuse_without_io(self):
        reader = _NamespaceReader(lambda *args: self.fail('Unexpected query'),
                                  lambda *args: self.fail('Unexpected query'), self.store, lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        for mode, left, right in [(4, 1, 1), (1, 1, 0), (3, 1, 0), (0, 4097, 1), (0, 1, 4097), (True, 1, 1)]:
            callbacks = _JournalCallbacks(lambda: None, self.store, reader=reader)
            self.assertEqual(callbacks.begin(mode, left, right), -41)
        callbacks = _JournalCallbacks(lambda: None, self.store, reader=reader)
        self.assertEqual(callbacks.begin(1, 1, 1), 0)
        self.assertEqual(callbacks.query_copy(1, b'a'), -41)
        self.assertEqual(callbacks.query(), -41)
        incomplete = _JournalCallbacks(lambda: None, self.store, reader=reader)
        self.assertEqual(incomplete.begin(1, 1, 1), 0)
        self.assertEqual(incomplete.query(), -41)

    def test_name_hmac_mode_is_closed_to_the_selected_epoch_and_namespace(self):
        reader = _NamespaceReader(lambda *args: self.fail('Unexpected query'),
                                  lambda *args: self.fail('Unexpected query'),
                                  self.store, lambda: None, check_fences=lambda *_: None,
                                  check_fences_and_current=scalar_reader_check)
        namespace = 'client_submission_names'
        preimage = '["scoped-submission-name","local","actor","name"]'
        calls = []
        result = b'a' * 32

        def authenticate(body):
            calls.append(body)
            return result

        enabled = _JournalCallbacks(lambda: None, self.store, reader=reader,
                                    name_authenticate=authenticate)
        self.assertEqual(query(enabled, 3, namespace, preimage), 0)
        self.assertEqual(enabled.row, (b'authenticator', StoredBytes(0, result)))
        self.assertEqual(enabled.release(), 0)
        for rejected_namespace, authenticator in [('client_runs', authenticate), (namespace, None)]:
            rejected = _JournalCallbacks(lambda: None, self.store, reader=reader,
                                         name_authenticate=authenticator)
            self.assertEqual(query(rejected, 3, rejected_namespace, preimage), -41)
            self.assertIsNone(rejected.row)
        self.assertEqual(calls, [preimage.encode('utf-8')])

    def test_unreleased_query_copy_cannot_be_overwritten_by_another_query(self):
        def consume():
            self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), 0)
            original = self.callbacks.row
            self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), -41)
            self.assertIs(self.callbacks.row, original)
            self.assertEqual(self.callbacks.release(), -41)
        self.assertEqual(self.inside(consume), (0,))
        self.assertIsNone(self.callbacks.row)

    def test_current_revocation_after_read_keeps_same_row_loan_until_cleanup(self):
        active = [True]
        self.callbacks.current = lambda: None if active[0] else (_ for _ in ()).throw(
            PermissionError('original authority revoked'))
        def consume():
            reader = self.callbacks.reader
            def read(namespace, key, callback):
                reader.read(namespace, key, callback)
                active[0] = False
            self.callbacks.reader = _NamespaceReader(reader.scan_after, read, self.store, reader.current, check_fences=lambda _, required: reader.check_fences(reader, required),
                check_fences_and_current=scalar_reader_check)
            self.assertEqual(query(self.callbacks, 1, self.namespace, self.key), -41)
            self.assertIsInstance(self.callbacks.failure, PermissionError)
            self.assertEqual(self.callbacks.row[1].payload, self.raw)
            with self.assertRaisesRegex(ValueError, 'Invalid original Local row block'):
                self.callbacks.row_copy(1, 0, 1)
        self.assertEqual(self.inside(consume), (0,))
        self.assertIsNotNone(self.callbacks.row)
        self.callbacks.release()
        self.assertIsNone(self.callbacks.row)


class LocalJournalBridgeCustodyTests(unittest.TestCase):
    def bridge(self):
        directory = TemporaryDirectory(prefix='actql-python-journal-scalar-')
        self.addCleanup(directory.cleanup)
        self.store = LocalByteStore(Path(directory.name) / 'original.sqlite', max_records=8,
                                    max_record_bytes=512, max_payload_bytes=4096)
        self.addCleanup(self.store.close)
        core = LocalCore.__new__(LocalCore)
        core._lock = RLock()
        core._identity = object()
        core._inputs = {1: _PhysicalInput(b'', lambda: True, lambda _: True)}
        core._loans = {}
        core._released = set()
        core._next_ticket = 2
        core._closing = False
        material = _Output(core._identity, 1, 7, 1048576, 'material')
        core._loans[1] = material
        calls = []
        code = [0]
        def invoke(family, name, *args):
            calls.append((family, name, args))
            self.assertEqual(family, 'journal')
            if name == 'reserve':
                self.assertEqual(args[:2], (7, 8))
                self.assertGreaterEqual(args[3], 2 * 1048576)
                return 20
            if name == 'inspect':
                callbacks = core._journal_callbacks(2)
                self.assertIsNotNone(callbacks.reader)
                return code[0]
            if name == 'revision':
                return (0, 9, 2)[args[1]]
            if name == 'close':
                return 0 if core._cleanup(2) == 0 else -9
            raise AssertionError('Unexpected call')
        core._call = original_byte_fixture_port(invoke)
        return core, material, calls, code

    def test_same_ticket_retains_callback_input_and_cleanup_failure_for_retry(self):
        core, material, calls, code = self.bridge()
        ready = [False]
        cleaned = []
        loan = core.reserve_journal_observation(material, 8, store=self.store, current=lambda: None,
                                               cleanup=lambda: cleaned.append('close') or ready[0])
        self.assertEqual(loan.limit, 4096)
        reader = _NamespaceReader(lambda *a: None, lambda *a: None, self.store, lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        core.inspect_journal_observation(loan, reader)
        self.assertIsNone(core._journal_callbacks(2).reader)
        self.assertEqual(core.journal_observation_revisions(loan, reader), (0, 9, 2))
        self.assertFalse(core.close_journal_observation(loan))
        self.assertIs(core._loans[2], loan)
        self.assertIs(core._loans[1], material)
        ready[0] = True
        self.assertTrue(core.close_journal_observation(loan))
        self.assertEqual(cleaned, ['close', 'close'])
        self.assertEqual(core._journal_current(2), -41)
        with self.assertRaises(ValueError):
            core.close_journal_observation(loan)
        self.assertTrue(all(family == 'journal' for family, _, _ in calls))

    def test_foreign_copied_parent_boolean_and_closing_refuse_before_io(self):
        core, material, calls, _ = self.bridge()
        original_store = self.store
        foreign, other, _, _ = self.bridge()
        self.store = original_store
        for action in [lambda: core.reserve_journal_observation(copy.copy(material), 8, store=self.store, current=lambda: None, cleanup=lambda: True),
                       lambda: core.reserve_journal_observation(other, 8, store=self.store, current=lambda: None, cleanup=lambda: True),
                       lambda: core.reserve_journal_observation(material, True, store=self.store, current=lambda: None, cleanup=lambda: True)]:
            with self.assertRaises(ValueError):
                action()
        self.assertEqual(calls, [])
        core._closing = True
        with self.assertRaises(ValueError):
            core.reserve_journal_observation(material, 8, store=self.store, current=lambda: None, cleanup=lambda: True)
        self.assertEqual(calls, [])

    def test_core_refusal_releases_reader_only_not_original_parent_or_ticket(self):
        core, material, calls, code = self.bridge()
        loan = core.reserve_journal_observation(material, 8, store=self.store, current=lambda: None, cleanup=lambda: True)
        code[0] = -42
        reader = _NamespaceReader(lambda *a: None, lambda *a: None, self.store, lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        with self.assertRaises(LocalCoreError) as failed:
            core.inspect_journal_observation(loan, reader)
        self.assertEqual(failed.exception.code, -42)
        self.assertIsNone(core._journal_callbacks(2).reader)
        self.assertIs(core._loans[2], loan)
        self.assertIs(core._loans[1], material)

    def test_original_query_exception_is_returned_without_notfound_or_resend(self):
        core, material, calls, code = self.bridge()
        loan = core.reserve_journal_observation(material, 8, store=self.store, current=lambda: None, cleanup=lambda: True)
        original = OSError('original physical query')
        def invoke(family, name, *args):
            core._journal_callbacks(2).failure = original
            return -41
        core._call = original_byte_fixture_port(invoke)
        with self.assertRaises(OSError) as failed:
            core.inspect_journal_observation(loan, _NamespaceReader(lambda *a: None, lambda *a: None, self.store, lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check))
        self.assertIs(failed.exception, original)
        self.assertIs(core._loans[2], loan)
        self.assertIsNone(core._journal_callbacks(2).reader)

    def test_foreign_store_reader_and_expired_snapshot_refuse_without_core_adoption(self):
        core, material, calls, code = self.bridge()
        original_store = self.store
        loan = core.reserve_journal_observation(material, 8, store=original_store,
                                                current=lambda: None, cleanup=lambda: True)
        temporary = TemporaryDirectory(prefix='actql-python-foreign-journal-')
        self.addCleanup(temporary.cleanup)
        foreign = LocalByteStore(Path(temporary.name) / 'foreign.sqlite', max_records=8,
                                 max_record_bytes=512, max_payload_bytes=4096)
        self.addCleanup(foreign.close)
        reader = _NamespaceReader(lambda *a: None, lambda *a: None, foreign, lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        baseline = len(calls)
        with self.assertRaises(ValueError):
            core.inspect_journal_observation(loan, reader)
        self.assertEqual(len(calls), baseline)
        self.assertIs(core._loans[2], loan)
        captured = []
        def inspect(original):
            captured.append(original)
            original.scan_after('empty', '', lambda row: self.assertIsNone(row))
        self.assertEqual(original_store.compare_exchange_many_inspected(
            (ByteWrite('fixed', None, b'original'),),
            (ByteFence('missing-original', 0, b'none'),),
            inspect=inspect, current=lambda: None), None)
        # Establish an independent actual metadata fence for the empty snapshot.
        self.assertEqual(original_store.compare_exchange('meta', None, b'original'), 0)
        self.assertEqual(original_store.compare_exchange_many_inspected(
            (ByteWrite('fixed', None, b'original'),),
            (ByteFence('meta', 0, b'original'),),
            inspect=inspect, current=lambda: None), (0,))
        callbacks = core._journal_callbacks(2)
        callbacks.reader = captured[0]
        self.assertEqual(callbacks.check_current(), -41)
        self.assertIsInstance(callbacks.failure, ValueError)
        callbacks.reader = None

    def test_private_loader_matches_changed_abi_imports_and_revision_width(self):
        assert_current_local_abi(self, LOCAL_CORE_ABI)
        self.assertEqual(_JOURNAL_SIGNATURES, {
            'reserve': ('i64 i32 i32 i32 i64', 'i32'), 'inspect': ('i64 i32', 'i32'),
            'revision': ('i64 i32 i32', 'i64'), 'admission_length': ('i64 i32', 'i32'), 'close': ('i64 i32', 'i32')})
        self.assertEqual(_IMPORT_SIGNATURES['journal_query_header'],
                         ('i32 i32 i32 i32 i32 i32 i32', 'i32'))
        self.assertEqual(_IMPORT_SIGNATURES['journal_copy_row'], ('i32 i32 i32 i32 i32', 'i32'))
        self.assertNotIn('journal_revision', _IMPORT_SIGNATURES)
        self.assertNotIn('journal_begin', _IMPORT_SIGNATURES)

    def admission_bridge(self):
        core, material, calls, code = self.bridge()
        loan = core.reserve_journal_observation(material, 8, store=self.store,
            current=lambda: None, cleanup=lambda: True)
        # Independent closed public admission, not an actual Core decision.
        raw = (b'{"ref":{"namespaceId":"scope","authorityScopeCid":"sha256:' + b'b' * 64
               + b'","runDefinitionCid":"sha256:' + b'a' * 64
               + b'"},"durability":"durable","revision":0}')
        copied = []
        def invoke(family, name, *args):
            calls.append((family, name, args))
            if family == 'journal' and name == 'admission_length':
                self.assertIsNotNone(core._journal_callbacks(loan.ticket).reader)
                status = core._journal_current(loan.ticket)
                return status if status != 0 else len(raw) if code[0] == 0 else code[0]
            if family == 'buffer' and name == 'byte':
                copied.append(args[1])
                return raw[args[1]]
            raise AssertionError('Unexpected physical/semantic primitive')
        core._call = original_byte_fixture_port(invoke)
        reader = _NamespaceReader(lambda *a: None, lambda *a: None, self.store,
                                  lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        return core, loan, reader, raw, copied, calls, code

    def test_admission_transfer_and_cached_read_both_check_current_snapshot(self):
        core, loan, reader, raw, copied, calls, code = self.admission_bridge()
        self.assertTrue(wire.valid(decode_json(raw), 'admission'))
        self.assertEqual(core.read_journal_admission(loan, reader), raw)
        self.assertEqual(copied, list(range(len(raw))))
        self.assertIsNone(core._journal_callbacks(loan.ticket).reader)
        baseline = len(calls)
        self.assertEqual(core.read_journal_admission(loan, reader), raw)
        self.assertEqual([name for _, name, _ in calls[baseline:]],
                         ['admission_length', 'admission_length'])
        self.assertIs(core._loans[loan.ticket], loan)

    def test_cached_admission_cannot_bypass_core_current_refusal(self):
        core, loan, reader, raw, copied, calls, code = self.admission_bridge()
        self.assertEqual(core.read_journal_admission(loan, reader), raw)
        code[0] = -32
        baseline = len(calls)
        with self.assertRaises(LocalCoreError) as refused:
            core.read_journal_admission(loan, reader)
        self.assertEqual(refused.exception.code, -32)
        self.assertEqual([name for _, name, _ in calls[baseline:]], ['admission_length'])
        self.assertIsNone(core._journal_callbacks(loan.ticket).reader)
        self.assertEqual(core._inputs[loan.ticket].payload, raw)
        self.assertIs(core._loans[loan.ticket], loan)

    def test_admission_physical_failure_preserves_original_exception_and_loans(self):
        core, loan, reader, raw, copied, calls, code = self.admission_bridge()
        original = OSError('Original current snapshot unavailable')
        core._journal_callbacks(loan.ticket).current = lambda: (_ for _ in ()).throw(original)
        with self.assertRaises(OSError) as refused:
            core.read_journal_admission(loan, reader)
        self.assertIs(refused.exception, original)
        self.assertEqual(copied, [])
        self.assertIsNone(core._journal_callbacks(loan.ticket).reader)
        self.assertIs(core._loans[loan.ticket], loan)
        self.assertIn(1, core._loans)

    def test_admission_foreign_loan_reader_and_closing_reject_before_io(self):
        core, loan, reader, raw, copied, calls, code = self.admission_bridge()
        baseline = len(calls)
        other = _NamespaceReader(lambda *a: None, lambda *a: None, object(),
                                 lambda: None, check_fences=lambda *_: None, check_fences_and_current=scalar_reader_check)
        for action in [lambda: core.read_journal_admission(copy.copy(loan), reader),
                       lambda: core.read_journal_admission(loan, other)]:
            with self.assertRaises(ValueError):
                action()
        core._closing = True
        with self.assertRaises(ValueError):
            core.read_journal_admission(loan, reader)
        self.assertEqual(len(calls), baseline)
        self.assertEqual(copied, [])

    def test_current_failure_after_copy_never_returns_admission_or_releases_loan(self):
        core, loan, reader, raw, copied, calls, code = self.admission_bridge()
        original = PermissionError('Original authority changed during transfer')
        invoke = core._call
        lengths = [0]
        def change(family, name, *args):
            if family == 'journal' and name == 'admission_length':
                lengths[0] += 1
                if lengths[0] == 3:
                    core._journal_callbacks(loan.ticket).failure = original
                    return -41
            return invoke(family, name, *args)
        core._call = original_byte_fixture_port(change)
        with self.assertRaises(PermissionError) as refused:
            core.read_journal_admission(loan, reader)
        self.assertIs(refused.exception, original)
        self.assertEqual(copied, list(range(len(raw))))
        self.assertEqual(core._inputs[loan.ticket].payload, raw)
        self.assertIs(core._loans[loan.ticket], loan)
        self.assertIn(1, core._loans)
        self.assertIsNone(core._journal_callbacks(loan.ticket).reader)
