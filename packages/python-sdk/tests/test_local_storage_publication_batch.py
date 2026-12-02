"""Actual SQLite metadata batches bound to every original physical payload.

Opaque physical persistence does not assert a validated or public Run outcome.
"""
from contextlib import closing
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Barrier
from concurrent.futures import ThreadPoolExecutor
import unittest
from unittest.mock import patch

from actql_sdk._local_files import LocalFileRoot
from actql_sdk._local_sqlite_format_generated import PUBLICATION_DATABASE_FILE
from actql_sdk._local_storage import (
    ByteFence, ByteWrite, CapacityReservation, LocalByteStore,
    LocalStorageError, StoredBytes,
    LocalStorageCommitUnknown, _JournalMutationGroup, _PublicationEvidenceReservation,
)


class PublicationByteBatchTests(unittest.TestCase):
    def store(self, path):
        return LocalByteStore(path, max_records=8, max_record_bytes=256,
                              max_payload_bytes=1024)

    def originals(self, store):
        result = []
        for key, payload in [('e\u0301/~😀', b'NULL\x00/e\xcc\x81\r\n'), ('é/~😀', b'null')]:
            self.assertEqual(store.compare_exchange(key, None, payload), 0)
            self.assertTrue(store.reserve_capacity('publication_payload', key, 64, 1, 128, 2))
            result.append((ByteFence(key, 0, payload),
                           CapacityReservation('publication_payload', key, 64, 1)))
        return tuple(result)

    def writes(self):
        return (ByteWrite('binding/1', None, b'original-binding-1'),
                ByteWrite('binding/2', None, b'original-binding-2'),
                ByteWrite('index', None, b'original-index\r\n'))

    def unchanged(self, store, originals):
        for fence, capacity in originals:
            self.assertEqual(store.read(fence.key), StoredBytes(fence.generation, fence.payload))
            self.assertEqual(store.read_capacity(capacity.namespace, capacity.key), capacity)

    def test_sdk_receipt_requires_the_same_write_and_exact_applied_mutations(self):
        for case in ('applied', 'retained_scope', 'unfunded_scope', 'orphan_reservation',
                     'changed_body', 'foreign_scope', 'foreign_serial', 'foreign_holder',
                     'extra_write', 'extra_after_receipt', 'missing_receipt'):
            with self.subTest(case=case), TemporaryDirectory() as directory:
                path = Path(directory) / 'results'
                path.mkdir(mode=0o700)
                with closing(LocalFileRoot(path, max_files=4, max_chunk_bytes=128)) as root:
                    original = root.create_writer(PUBLICATION_DATABASE_FILE, 0)
                    try:
                        store = LocalByteStore.initialize_owned_file(
                            path / PUBLICATION_DATABASE_FILE, root, original,
                            max_records=16, max_record_bytes=4096, max_payload_bytes=65536,
                            ordinary=True, publication=True)
                    finally:
                        self.assertTrue(root.close_writer(original))
                    with store:
                        address = store.namespaced_key
                        scope = 'sha256:' + '1' * 64
                        namespace = 'client_local_read_evidence'
                        preexisting_evidence = case in ('retained_scope', 'unfunded_scope')
                        preexisting_reservation = case in ('retained_scope', 'orphan_reservation')
                        evidence = json.dumps(dict(
                            authorization_context='authorization', data_ceiling='ceiling', egress_admission='egress',
                            request=json.dumps(dict(logical_request_scope_cid=scope)),
                        ), separators=(',', ':')).encode()
                        if preexisting_evidence:
                            self.assertEqual(store.compare_exchange(address(namespace, 'prior'), None, evidence), 0)
                        if preexisting_reservation:
                            self.assertTrue(store.reserve_capacity(namespace, scope, 65536, 1, 65536 * 16, 16))
                        writes = (
                            ByteWrite(address(namespace, 'evidence'), None, evidence),
                            *(ByteWrite(address('delivery_other', str(i)), None, b'body') for i in range(6)),
                        )
                        funding = _PublicationEvidenceReservation(
                            'sha256:' + '2' * 64 if case == 'foreign_scope' else scope,
                            65536, 1, 65536 * 16, 16, not preexisting_evidence)
                        proposal = _JournalMutationGroup(writes, writes[4].key, funding)
                        staged = []

                        def inspect(reader, take):
                            writer = reader._projected_delivery_write
                            self.assertIsNotNone(writer)
                            observe = reader.observe_publication_evidence_usage
                            self.assertIsNotNone(observe)
                            self.assertEqual(observe(reader, 17, scope, 64, 65536),
                                             (1, len(evidence)) if preexisting_evidence else (0, 0))
                            staged.append((writer, writer.offer(17, proposal)))
                            take()

                        def project(ordinal, consume):
                            write = writes[ordinal]
                            if ordinal == 3 and case == 'changed_body':
                                write = ByteWrite(write.key, write.expected_generation, b'changed')
                            consume(write)

                        def extra_write():
                            store._connection.execute(
                                "INSERT INTO main.actql_records VALUES ('extra', 'change', 0, X'CA')")

                        def before_commit():
                            if case == 'missing_receipt':
                                return
                            writer, serial = staged[0]
                            if case == 'extra_write':
                                extra_write()
                            self.assertEqual(writer.staged(
                                18 if case == 'foreign_holder' else 17,
                                serial + int(case == 'foreign_serial')),
                                ((0,) * 7, 0))
                            if case == 'extra_after_receipt':
                                extra_write()

                        capacity = CapacityReservation('publication_payload', 'retained', 64, 1)
                        self.assertTrue(store.reserve_capacity('publication_payload', 'retained', 64, 1, 128, 2))
                        payload_key = address('publication_payload', 'retained')
                        self.assertEqual(store.compare_exchange(payload_key, None, b'retained'), 0)
                        args = (7, project, ((ByteFence(payload_key, 0, b'retained'), capacity),), ())
                        options = dict(inspect=inspect, current=lambda: None,
                                       before_commit=before_commit, _sdk_delivery_prewrite=True,
                                       _sdk_first_evidence=True)
                        if case in ('applied', 'retained_scope'):
                            before = store._connection.total_changes
                            self.assertEqual(store.compare_exchange_projected_inspected(*args, **options), (0,) * 7)
                            self.assertEqual(store._connection.total_changes - before,
                                             7 if preexisting_reservation else 10)
                            self.assertEqual(store.read_capacity(namespace, scope),
                                             CapacityReservation(namespace, scope, 65536, 1))
                            writer, serial = staged[0]
                            with self.assertRaisesRegex(LocalStorageError, 'writer is unavailable'):
                                writer.staged(17, serial)
                        else:
                            with self.assertRaises(LocalStorageError):
                                store.compare_exchange_projected_inspected(*args, **options)
                            self.assertTrue(all(store.read(row.key) is None for row in writes))
                            self.assertIsNone(store.read(address('extra', 'change')))
                            self.assertEqual(store.read_capacity(namespace, scope),
                                             CapacityReservation(namespace, scope, 65536, 1)
                                             if preexisting_reservation else None)
                        self.assertFalse(store._connection.in_transaction)

    def test_complete_metadata_batch_keeps_exact_originals_and_survives_new_process(self):
        with TemporaryDirectory(prefix='actql-publication-batch-') as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as store:
                originals = self.originals(store)
                self.assertEqual(store.compare_exchange_many_attached(self.writes(), originals), (0, 0, 0))
                self.unchanged(store, originals)
            source = str(Path(__file__).resolve().parents[1] / 'src')
            script = """import json,sys
from pathlib import Path
sys.path.insert(0,sys.argv[2])
from actql_sdk._local_storage import LocalByteStore
with LocalByteStore(Path(sys.argv[1]),max_records=8,max_record_bytes=256,max_payload_bytes=1024) as store:
 print(json.dumps([(key,store.read(key).generation,store.read(key).payload.hex()) for key in ['binding/1','binding/2','index','e\\u0301/~😀','é/~😀']]))
"""
            actual = subprocess.run([sys.executable, '-c', script, str(path), source],
                                    capture_output=True, text=True, timeout=5, check=True)
            self.assertEqual(json.loads(actual.stdout), [
                ['binding/1', 0, b'original-binding-1'.hex()],
                ['binding/2', 0, b'original-binding-2'.hex()],
                ['index', 0, b'original-index\r\n'.hex()],
                ['e\u0301/~😀', 0, b'NULL\x00/e\xcc\x81\r\n'.hex()],
                ['é/~😀', 0, b'null'.hex()],
            ])

    def test_any_original_generation_bytes_or_capacity_mismatch_refuses_all_metadata(self):
        for index in (0, 1):
            for field in ('generation', 'bytes', 'capacity'):
                with self.subTest(index=index, field=field), TemporaryDirectory() as directory:
                    with self.store(Path(directory) / 'core.sqlite') as store:
                        originals = self.originals(store)
                        bad = list(originals)
                        fence, capacity = bad[index]
                        if field == 'generation':
                            bad[index] = (ByteFence(fence.key, 1, fence.payload), capacity)
                        elif field == 'bytes':
                            bad[index] = (ByteFence(fence.key, 0, b'changed'), capacity)
                        else:
                            bad[index] = (fence, CapacityReservation(capacity.namespace, capacity.key, 63, 1))
                        queries = []
                        store._connection.set_trace_callback(queries.append)
                        self.assertIsNone(store.compare_exchange_many_attached(self.writes(), tuple(bad)))
                        self.assertFalse(any(q.startswith(('INSERT', 'UPDATE', 'DELETE')) for q in queries))
                        for write in self.writes():
                            self.assertIsNone(store.read(write.key))
                        self.unchanged(store, originals)

    def test_last_metadata_conflict_never_installs_a_partial_prefix(self):
        with TemporaryDirectory() as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                originals = self.originals(store)
                store.compare_exchange('index', None, b'competing')
                self.assertIsNone(store.compare_exchange_many_attached(self.writes(), originals))
                self.assertIsNone(store.read('binding/1'))
                self.assertIsNone(store.read('binding/2'))
                self.assertEqual(store.read('index'), StoredBytes(0, b'competing'))
                self.unchanged(store, originals)

    def test_second_metadata_insert_failure_rolls_back_without_retry(self):
        class FailInsert(sqlite3.Connection):
            armed = False
            writes = 0
            def execute(self, sql, *args, **kwargs):
                if self.armed and sql.startswith('INSERT INTO main.actql_records'):
                    self.writes += 1
                    if self.writes == 2:
                        raise OSError('Independent second metadata failure')
                return super().execute(sql, *args, **kwargs)
        physical = sqlite3.connect
        with TemporaryDirectory() as directory, patch('actql_sdk._local_storage.sqlite3.connect',
                side_effect=lambda *a, **k: physical(*a, **(k | {'factory': FailInsert}))):
            with self.store(Path(directory) / 'core.sqlite') as store:
                originals = self.originals(store)
                store._connection.armed = True
                with self.assertRaisesRegex(OSError, 'second metadata failure'):
                    store.compare_exchange_many_attached(self.writes(), originals)
                self.assertEqual(store._connection.writes, 2)
                for write in self.writes():
                    self.assertIsNone(store.read(write.key))
                self.unchanged(store, originals)

    def test_lost_commit_ack_is_observed_without_repeating_batch_or_advancing_payload(self):
        class LostAck(sqlite3.Connection):
            armed = False
            writes = 0
            def execute(self, sql, *args, **kwargs):
                if self.armed and sql.startswith('INSERT INTO main.actql_records'):
                    self.writes += 1
                result = super().execute(sql, *args, **kwargs)
                if sql == 'COMMIT' and self.armed:
                    self.armed = False
                    raise OSError('Independent metadata commit ACK lost')
                return result
        physical = sqlite3.connect
        with TemporaryDirectory() as directory, patch('actql_sdk._local_storage.sqlite3.connect',
                side_effect=lambda *a, **k: physical(*a, **(k | {'factory': LostAck}))):
            with self.store(Path(directory) / 'core.sqlite') as store:
                originals = self.originals(store)
                store._connection.armed = True
                with self.assertRaises(LocalStorageCommitUnknown) as caught:
                    store.compare_exchange_many_attached(self.writes(), originals)
                self.assertIs(caught.exception.cleanup_store, store)
                self.assertRegex(str(caught.exception.__cause__), 'ACK lost')
                self.assertEqual(store._connection.writes, 3)
                for write in self.writes():
                    self.assertEqual(store.read_exchange(write), StoredBytes(0, write.payload))
                self.assertEqual(store._connection.writes, 3)
                self.unchanged(store, originals)

    def test_competing_metadata_batches_have_one_complete_winner(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as left, self.store(path) as right:
                originals = self.originals(left)
                barrier = Barrier(2)
                def install(store, marker):
                    barrier.wait(timeout=5)
                    writes = tuple(ByteWrite(write.key, None, marker + write.payload) for write in self.writes())
                    return store.compare_exchange_many_attached(writes, originals)
                with ThreadPoolExecutor(max_workers=2) as pool:
                    a = pool.submit(install, left, b'L')
                    b = pool.submit(install, right, b'R')
                    results = [a.result(timeout=5), b.result(timeout=5)]
                self.assertEqual(results.count((0, 0, 0)), 1)
                self.assertEqual(results.count(None), 1)
                marker = b'L' if results[0] is not None else b'R'
                for write in self.writes():
                    self.assertEqual(left.read(write.key), StoredBytes(0, marker + write.payload))
                self.unchanged(left, originals)

    def test_invalid_empty_duplicate_original_and_payload_replacement_refuse_before_transaction(self):
        with TemporaryDirectory() as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                originals = self.originals(store)
                fence, capacity = originals[0]
                queries = []
                store._connection.set_trace_callback(queries.append)
                bad = [(), (originals[0], originals[0]),
                       ((fence, CapacityReservation(capacity.namespace, 'other', 64, 1)),),
                       ((ByteFence(fence.key, True, fence.payload), capacity),),
                       ((fence, CapacityReservation(capacity.namespace, fence.key, True, 1)),)]
                for original in bad:
                    with self.assertRaises(ValueError):
                        store.compare_exchange_many_attached(self.writes(), original)
                with self.assertRaises(ValueError):
                    store.compare_exchange_many_attached((ByteWrite(fence.key, 0, b'replaced'),), originals)
                self.assertFalse(any(q.startswith('BEGIN') for q in queries))
                self.unchanged(store, originals)

    def test_metadata_capacity_refusal_preserves_all_originals_and_reservations(self):
        with TemporaryDirectory() as directory:
            with self.store(Path(directory) / 'core.sqlite') as store:
                originals = self.originals(store)
                store._max_payload_bytes = 20
                with self.assertRaisesRegex(LocalStorageError, 'capacity exceeded'):
                    store.compare_exchange_many_attached(self.writes(), originals)
                for write in self.writes():
                    self.assertIsNone(store.read(write.key))
                self.unchanged(store, originals)

    def test_original_capacity_is_rechecked_inside_the_write_transaction(self):
        class ChangeAfterBegin(sqlite3.Connection):
            armed = False
            def execute(self, sql, *args, **kwargs):
                result = super().execute(sql, *args, **kwargs)
                if sql == 'BEGIN IMMEDIATE' and self.armed:
                    self.armed = False
                    super().execute('UPDATE actql_capacity SET reserved_bytes=63 WHERE reservation_key=?', ('é/~😀',))
                return result
        physical = sqlite3.connect
        with TemporaryDirectory() as directory, patch('actql_sdk._local_storage.sqlite3.connect',
                side_effect=lambda *a, **k: physical(*a, **(k | {'factory': ChangeAfterBegin}))):
            with self.store(Path(directory) / 'core.sqlite') as store:
                originals = self.originals(store)
                store._connection.armed = True
                self.assertIsNone(store.compare_exchange_many_attached(self.writes(), originals))
                for write in self.writes():
                    self.assertIsNone(store.read(write.key))
                self.unchanged(store, originals)


if __name__ == '__main__':
    unittest.main()
