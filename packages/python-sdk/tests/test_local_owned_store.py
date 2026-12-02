"""Actual pre-SQL file custody; not Host adoption or public Local acceptance."""
import copy
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
from tempfile import mkdtemp
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from actql_sdk._local_files import LocalFileRoot, LocalFileError
from actql_sdk._local_journal_port import _JournalCallbacks
from actql_sdk._local_storage import ByteFence, ByteWrite, LocalByteStore, LocalRunDefinitionConflict, LocalStorageError
from actql_sdk._local_submission import LocalSubmissionIdentityError
from test_local_submission import EPOCH_KEY, EPOCH_NAMESPACE, EPOCH_POINT, epoch_authority, epoch_body


class LocalOwnedStoreInitializationTests(unittest.TestCase):
    def test_owned_indexed_journal_reopens_in_fresh_process_with_original_rows(self):
        # A new synthetic physical fixture only. Keep it and child diagnostics
        # even on failure; no original public Run or failed state is reopened.
        parent = Path('_build/python-indexed-reopen-fixtures').absolute()
        parent.mkdir(parents=True, exist_ok=True)
        directory = Path(mkdtemp(prefix='original-index-', dir=parent))
        script = '''
import json, sys
from pathlib import Path
from actql_sdk._local_files import LocalFileRoot
from actql_sdk._local_storage import LocalByteStore
directory = Path(sys.argv[1])
filename = directory / 'client.sqlite3'
options = dict(max_records=8, max_record_bytes=4096, max_payload_bytes=32768)
body = json.dumps({'run_definition': json.dumps({'run_definition_cid': 'sha256:' + 'a' * 64})}).encode()
key = LocalByteStore.namespaced_key('client_runs', 'original')
if sys.argv[2] == 'create':
    root = LocalFileRoot(directory, max_files=4, max_chunk_bytes=16)
    original = root.create_writer('client.sqlite3', 0)
    store = LocalByteStore.initialize_owned_file(filename, root, original, **options)
    try:
        assert store.compare_exchange(key, None, body) == 0
    finally:
        store.close()
        root.close_writer(original)
        root.close()
else:
    print('fresh original physical reopen', flush=True)
    store = LocalByteStore(filename, **options)
    try:
        assert store.read(key).payload == body
        store._physical.begin_read()
        try:
            store._physical._journal_schema()
        finally:
            store._physical.finish_read()
    finally:
        store.close()
print('original physical phase complete', flush=True)
'''
        for phase in ('create', 'reopen'):
            child = subprocess.run([sys.executable, '-B', '-X', 'faulthandler', '-c',
                                    script, str(directory), phase],
                                   capture_output=True, text=True, timeout=30)
            (directory / (phase + '-stdout.txt')).write_text(child.stdout)
            (directory / (phase + '-stderr.txt')).write_text(child.stderr)
            self.assertEqual(child.returncode, 0,
                             f'{phase} failed; retained fixture: {directory}\n{child.stderr}')

    def fixture(self):
        directory = TemporaryDirectory(prefix='actql-owned-store-')
        self.addCleanup(directory.cleanup)
        path = Path(directory.name)
        root = LocalFileRoot(path, max_files=4, max_chunk_bytes=16)
        self.addCleanup(root.close)
        value = root.create_writer('client.sqlite3', 0)
        self.addCleanup(lambda: root.close_writer(value) if id(value) in root._files else None)
        return path, root, value

    def open(self, path, root, original):
        store = LocalByteStore.initialize_owned_file(path, root, original,
            max_records=8, max_record_bytes=4096, max_payload_bytes=32768)
        self.addCleanup(store.close)
        return store

    def test_durable_profile_precedes_owned_schema_and_is_verified_on_reopen(self):
        startup = []
        connections = []
        connect = sqlite3.connect

        class ObserveProfile(sqlite3.Connection):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, **kwargs)
                # Make the original SQLite runtime's default insufficient.
                super().execute('PRAGMA main.synchronous = OFF')

            def execute(self, sql, *args, **kwargs):
                if sql.startswith('BEGIN') or sql.startswith('CREATE TABLE'):
                    startup.append((sql.partition('(')[0].split()[:3],
                        super().execute('PRAGMA main.journal_mode').fetchone(),
                        super().execute('PRAGMA main.synchronous').fetchone()))
                return super().execute(sql, *args, **kwargs)

        def acquire(*args, **kwargs):
            database = connect(*args, **(kwargs | {'factory': ObserveProfile}))
            connections.append((os.fspath(args[0]), kwargs['isolation_level'],
                                getattr(database, 'autocommit', None)))
            return database

        path, root, original = self.fixture()
        filename = path / original.name
        with patch('actql_sdk._local_storage.sqlite3.connect', side_effect=acquire):
            store = self.open(filename, root, original)
            self.assertEqual(startup, [
                (['BEGIN', 'IMMEDIATE'], ('delete',), (3,)),
                (['CREATE', 'TABLE', 'actql_records'], ('delete',), (3,)),
                (['CREATE', 'TABLE', 'actql_capacity'], ('delete',), (3,)),
                (['CREATE', 'TABLE', 'actql_claims'], ('delete',), (3,)),
                (['CREATE', 'TABLE', 'actql_capacity_usage'], ('delete',), (3,)),
                (['CREATE', 'TABLE', 'actql_store_usage'], ('delete',), (3,)),
            ])
            self.assertEqual(store.compare_exchange('opaque', None, b'original'), 0)
            store.close()
            startup.clear()
            with LocalByteStore(filename, max_records=8, max_record_bytes=4096,
                                max_payload_bytes=32768) as reopened:
                self.assertEqual(startup, [(['BEGIN'], ('delete',), (0,))] * 2)
                self.assertEqual(reopened._connection.execute(
                    'PRAGMA main.journal_mode').fetchone(), ('delete',))
                self.assertEqual(reopened._connection.execute(
                    'PRAGMA main.synchronous').fetchone(), (3,))
                version, source_id = reopened._connection.execute(
                    'SELECT sqlite_version(), sqlite_source_id()').fetchone()
                self.assertEqual(version, sqlite3.sqlite_version)
                self.assertTrue(source_id)
                self.assertEqual(reopened.read('opaque').payload, b'original')
        self.assertEqual([address for address, _, _ in connections], [
            str(filename), filename.as_uri() + '?mode=ro', filename.as_uri() + '?mode=rw',
        ])
        for _, isolation, autocommit in connections:
            self.assertIsNone(isolation)
            if hasattr(sqlite3, 'LEGACY_TRANSACTION_CONTROL'):
                self.assertEqual(autocommit, sqlite3.LEGACY_TRANSACTION_CONTROL)

    def test_unavailable_profile_refuses_before_owned_schema_mutation(self):
        class ObserveDowngrade(sqlite3.Connection):
            def execute(self, sql, *args, **kwargs):
                if sql == 'PRAGMA main.synchronous = EXTRA':
                    sql = 'PRAGMA main.synchronous = FULL'
                if sql.startswith('CREATE '):
                    self.fail_schema = True
                return super().execute(sql, *args, **kwargs)

        path, root, original = self.fixture()
        filename = path / original.name
        connect = sqlite3.connect
        opened = []

        def acquire(*args, **kwargs):
            database = connect(*args, **(kwargs | {'factory': ObserveDowngrade}))
            database.fail_schema = False
            opened.append(database)
            return database

        with patch('actql_sdk._local_storage.sqlite3.connect', side_effect=acquire):
            with self.assertRaisesRegex(LocalStorageError, 'synchronous'):
                self.open(filename, root, original)
        self.assertTrue(original.store_claimed)
        self.assertEqual(len(opened), 1)
        self.assertFalse(opened[0].fail_schema)
        self.assertEqual(filename.read_bytes(), b'')
        with self.assertRaises(sqlite3.ProgrammingError):
            opened[0].execute('SELECT 1')

    def test_owned_journal_format_keeps_unique_definition_in_original_transaction(self):
        path, root, original = self.fixture()
        store = self.open(path / original.name, root, original)
        expected = ("CREATE UNIQUE INDEX actql_client_run_definition_unique ON actql_records("
                    "json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),"
                    "'$.run_definition_cid')) WHERE namespace='client_runs'")
        self.assertEqual(store._connection.execute(
            "SELECT sql FROM sqlite_schema WHERE name='actql_client_run_definition_unique'").fetchone(),
            (expected,))
        # Physical index vectors only: these are not admitted Run originals.
        definition = 'sha256:' + 'a' * 64
        body = json.dumps({'run_definition': json.dumps({'run_definition_cid': definition})}).encode()
        first = store.namespaced_key('client_runs', 'first')
        second = store.namespaced_key('client_runs', 'second')
        self.assertEqual(store.compare_exchange(first, None, body), 0)
        with self.assertRaises(LocalRunDefinitionConflict) as conflict:
            store.compare_exchange_many((ByteWrite('original-counter', None, b'1'),
                                         ByteWrite(second, None, body)))
        self.assertEqual(conflict.exception.definition, definition)
        self.assertIsNone(store.read(second))
        self.assertIsNone(store.read('original-counter'))
        self.assertEqual(store.read(first).payload, body)

    def test_owned_journal_schema_observation_is_fresh_and_needs_same_transaction(self):
        path, root, original = self.fixture()
        store = self.open(path / original.name, root, original)
        database = store._physical
        with self.assertRaises(ValueError):
            database._journal_schema()
        database.begin_read()
        try:
            database._journal_schema()
            store._connection.execute('DROP INDEX actql_client_run_definition_unique')
            with self.assertRaises(ValueError):
                database._journal_schema()
        finally:
            database.finish_read()
        database.begin_read()
        try:
            database._journal_schema()
        finally:
            database.finish_read()

    def test_owned_journal_reopen_refuses_missing_or_colliding_index_without_repair(self):
        for colliding in (False, True):
            with self.subTest(colliding=colliding):
                path, root, original = self.fixture()
                filename = path / original.name
                store = self.open(filename, root, original)
                store.close()
                with sqlite3.connect(filename) as physical:
                    physical.execute('DROP INDEX actql_client_run_definition_unique')
                    if colliding:
                        physical.execute(
                            'CREATE UNIQUE INDEX actql_client_run_definition_unique ON actql_records(record_key)')
                    before = physical.execute('SELECT name, sql FROM sqlite_schema ORDER BY name').fetchall()
                before_bytes = filename.read_bytes()
                with self.assertRaisesRegex(LocalStorageError, 'physical storage format'):
                    LocalByteStore(filename, max_records=8, max_record_bytes=4096,
                                   max_payload_bytes=32768)
                with sqlite3.connect(filename) as physical:
                    self.assertEqual(physical.execute('SELECT name, sql FROM sqlite_schema ORDER BY name').fetchall(), before)
                self.assertEqual(filename.read_bytes(), before_bytes)

    def test_unsupported_wal_is_preserved_before_writable_sqlite_open(self):
        with TemporaryDirectory(prefix='actql-retained-wal-') as directory:
            root = Path(directory)
            original = root / 'producer.sqlite3'
            wal_name = '-wal'
            shm_name = '-shm'
            connection = sqlite3.connect(original)
            try:
                self.assertEqual(connection.execute('PRAGMA journal_mode=WAL').fetchone(), ('wal',))
                connection.execute('CREATE TABLE foreign_rows (value TEXT)')
                connection.commit()
                connection.execute('PRAGMA wal_checkpoint(TRUNCATE)').fetchone()
                connection.execute("INSERT INTO foreign_rows VALUES ('original committed row')")
                connection.commit()
                database = original.read_bytes()
                self.assertEqual(database[18:20], b'\x02\x02')
                wal = Path(str(original) + wal_name).read_bytes()
                shm = Path(str(original) + shm_name).read_bytes()
                self.assertGreater(len(wal), 32)
                self.assertTrue(shm)
                for sidecars in ((), ((wal_name, wal),), ((wal_name, wal), (shm_name, shm))):
                    with self.subTest(sidecars=len(sidecars)):
                        case = root / ('retained-' + str(len(sidecars)))
                        case.mkdir(mode=0o700)
                        target = case / 'original.sqlite3'
                        for suffix, data in (('', database), *sidecars):
                            member = case / (target.name + suffix)
                            member.write_bytes(data)
                            member.chmod(0o600)
                        def snapshot():
                            return {
                                item.name: (item.stat().st_dev, item.stat().st_ino, item.read_bytes())
                                for item in case.iterdir()
                            }
                        before = snapshot()
                        with patch('actql_sdk._local_storage.sqlite3.connect',
                                   side_effect=AssertionError('Unexpected SQLite open')):
                            with self.assertRaisesRegex(LocalStorageError, 'Unknown Local physical storage format'):
                                LocalByteStore(target, max_records=8, max_record_bytes=4096,
                                               max_payload_bytes=32768)
                        self.assertEqual(snapshot(), before)
            finally:
                connection.close()

    def test_raw_constructor_and_reopen_use_the_same_indexed_catalog(self):
        with TemporaryDirectory(prefix='actql-indexed-journal-') as directory:
            filename = Path(directory) / 'original.sqlite3'
            options = dict(max_records=8, max_record_bytes=4096, max_payload_bytes=32768)
            with LocalByteStore(filename, **options) as store:
                self.assertEqual(store.compare_exchange('opaque', None, b'original'), 0)
                rows = store._connection.execute(
                    "SELECT type, name, sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY name").fetchall()
                self.assertEqual({(kind, name) for kind, name, _ in rows}, {
                    ('table', 'actql_records'),
                    ('table', 'actql_capacity'),
                    ('table', 'actql_claims'),
                    ('table', 'actql_capacity_usage'),
                    ('table', 'actql_store_usage'),
                    ('index', 'actql_client_run_definition_unique'),
                    ('index', 'actql_client_read_evidence_request'),
                    ('trigger', 'actql_submission_names_insert'),
                    ('trigger', 'actql_submission_names_delete'),
                })
            before = filename.read_bytes()
            with LocalByteStore(filename, **options) as reopened:
                self.assertEqual(reopened.read('opaque').payload, b'original')
                self.assertEqual(reopened._connection.execute(
                    "SELECT type, name, sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY name").fetchall(), rows)
            self.assertEqual(filename.read_bytes(), before)

    def test_original_catalog_scalar_port_borrows_only_current_reader(self):
        path, root, original = self.fixture()
        store = self.open(path / original.name, root, original)
        store.compare_exchange('catalog-fence', None, b'original')
        calls = []
        def current(): calls.append(None)
        callbacks = _JournalCallbacks(current, store)
        def inspect(reader):
            callbacks.reader = reader
            before = len(calls)
            self.assertEqual(callbacks.schema(), 1)
            self.assertEqual(len(calls) - before, 2)
        store.inspect_namespaces((ByteFence('catalog-fence', 0, b'original'),), inspect=inspect, current=current)
        before = len(calls)
        self.assertEqual(callbacks.schema(), -41)
        self.assertIsInstance(callbacks.failure, ValueError)
        self.assertEqual(len(calls), before)

    def test_unique_definition_domain_does_not_key_program_and_preserves_original_cas(self):
        path, root, original = self.fixture()
        store = self.open(path / original.name, root, original)
        def body(cid, cancellation=False):
            return json.dumps({'program': 'same-program', 'cancellation_requested': cancellation,
                'run_definition': json.dumps({'run_definition_cid': 'sha256:' + cid * 64})}).encode()
        first = store.namespaced_key('client_runs', 'first')
        second = store.namespaced_key('client_runs', 'second')
        self.assertEqual(store.compare_exchange(first, None, body('a')), 0)
        self.assertEqual(store.compare_exchange(second, None, body('b')), 0)
        self.assertEqual(store.compare_exchange(first, 0, body('a', True)), 1)
        self.assertIsNone(store.compare_exchange(first, 0, body('b')))
        with self.assertRaises(sqlite3.IntegrityError):
            store.compare_exchange(first, 1, body('b'))
        self.assertEqual((store.read(first).generation, store.read(first).payload), (1, body('a', True)))
        self.assertEqual((store.read(second).generation, store.read(second).payload), (0, body('b')))

    def test_actual_catalog_refuses_shadowing_and_changed_format_with_no_cache(self):
        path, root, original = self.fixture()
        store = self.open(path / original.name, root, original)
        for change in ('CREATE TEMP VIEW actql_records AS SELECT * FROM main.actql_records',
                       'PRAGMA main.application_id=4'):
            with self.subTest(change=change):
                store._physical.begin_read()
                try:
                    store._physical._journal_schema()
                    store._connection.execute(change)
                    with self.assertRaises(ValueError):
                        store._physical._journal_schema()
                finally:
                    store._physical.finish_read()

    def test_catalog_current_failure_poisoning_keeps_same_exception_without_retry(self):
        for stop in (1, 2):
            with self.subTest(stop=stop):
                path, root, original = self.fixture()
                store = self.open(path / original.name, root, original)
                store.compare_exchange('catalog-fence', None, b'original')
                failure = PermissionError('original required current changed')
                required_calls = []
                def required():
                    required_calls.append(None)
                    if len(required_calls) == stop: raise failure
                callbacks = _JournalCallbacks(required, store)
                def inspect(reader):
                    callbacks.reader = reader
                    self.assertEqual(callbacks.schema(), -41)
                    self.assertIs(callbacks.failure, failure)
                    self.assertEqual(callbacks.schema(), -41)
                with self.assertRaises(PermissionError) as caught:
                    store.inspect_namespaces((ByteFence('catalog-fence', 0, b'original'),), inspect=inspect, current=lambda: None)
                self.assertIs(caught.exception, failure)
                self.assertEqual(len(required_calls), stop)

    def test_actual_catalog_keeps_closed_storage_schema_and_application_identity(self):
        path, root, original = self.fixture()
        store = self.open(path / original.name, root, original)
        for change in ('CREATE TABLE foreign_schema (value TEXT)',
                       'PRAGMA main.application_id=1'):
            with self.subTest(change=change):
                store._physical.begin_read()
                try:
                    store._physical._journal_schema()
                    store._connection.execute(change)
                    with self.assertRaises(ValueError):
                        store._physical._journal_schema()
                finally:
                    store._physical.finish_read()

    def test_missing_index_expression_refuses_before_fresh_catalog_or_durability_write(self):
        class NoJson(sqlite3.Connection):
            def execute(self, sql, *args, **kwargs):
                if sql.startswith('SELECT json_extract('):
                    failure = sqlite3.OperationalError('no such function: json_extract')
                    failure.sqlite_errorcode = sqlite3.SQLITE_ERROR
                    raise failure
                if sql.startswith(('CREATE ', 'PRAGMA application_id', 'PRAGMA main.journal_mode')):
                    raise AssertionError('Unsupported expression reached a durable write')
                return super().execute(sql, *args, **kwargs)
        path, root, original = self.fixture()
        filename = path / original.name
        connect = sqlite3.connect
        with patch('actql_sdk._local_storage.sqlite3.connect',
                   side_effect=lambda *a, **k: connect(*a, **(k | {'factory': NoJson}))):
            with self.assertRaisesRegex(LocalStorageError, 'index expression is unavailable'):
                self.open(filename, root, original)
        self.assertTrue(original.store_claimed)
        self.assertEqual(filename.read_bytes(), b'')

    def test_unrelated_index_probe_error_propagates_without_retry(self):
        class ProbeFailure(sqlite3.Connection):
            calls = 0
            failure = sqlite3.OperationalError('original metadata IO interrupted')
            def execute(self, sql, *args, **kwargs):
                if sql.startswith('SELECT json_extract('):
                    self.calls += 1
                    raise self.failure
                return super().execute(sql, *args, **kwargs)
        path, root, original = self.fixture()
        connect = sqlite3.connect
        opened = []
        def acquire(*args, **kwargs):
            value = connect(*args, **(kwargs | {'factory': ProbeFailure}))
            opened.append(value)
            return value
        with patch('actql_sdk._local_storage.sqlite3.connect', side_effect=acquire):
            with self.assertRaises(sqlite3.OperationalError) as caught:
                self.open(path / original.name, root, original)
        self.assertIs(caught.exception, ProbeFailure.failure)
        self.assertEqual(opened[0].calls, 1)
        self.assertTrue(original.store_claimed)

    def test_catalog_observation_uses_existing_query_budget_and_rejects_boolean_permission(self):
        for returned in (True, False, -1, 0, 1, 2):
            with self.subTest(returned=returned):
                path, root, original = self.fixture()
                store = self.open(path / original.name, root, original)
                store.compare_exchange('catalog-fence', None, b'original')
                callbacks = _JournalCallbacks(lambda: None, store)
                def inspect(reader):
                    callbacks.reader = reader
                    self.assertEqual(callbacks.schema(), -41)
                    self.assertIsInstance(callbacks.failure, ValueError)
                with patch.object(type(store._physical), '_journal_schema', return_value=returned):
                    with self.assertRaises(ValueError):
                        store.inspect_namespaces((ByteFence('catalog-fence', 0, b'original'),),
                            inspect=inspect, current=lambda: None)
        path, root, original = self.fixture()
        store = LocalByteStore.initialize_owned_file(path / original.name, root, original,
            max_records=8, max_record_bytes=4096, max_payload_bytes=32768,
            max_inspection_queries=1)
        self.addCleanup(store.close)
        store.compare_exchange('catalog-fence', None, b'original')
        failure = []
        def inspect(reader):
            self.assertIsNone(reader.journal_schema(reader, lambda: None))
            try:
                reader.read('unrelated', 'row', lambda _: None)
            except LocalStorageError as error:
                failure.append(error)
        with self.assertRaises(LocalStorageError) as caught:
            store.inspect_namespaces((ByteFence('catalog-fence', 0, b'original'),),
                inspect=inspect, current=lambda: None)
        self.assertIs(caught.exception, failure[0])

    def test_original_file_generation_is_bound_before_sql_and_claimed_once(self):
        path, root, value = self.fixture()
        observed = root.observe(value)
        # Durable original intent precedes the physical schema/key operation.
        # This independent byte marker makes no claim to a Core contract.
        marker = root.create_writer('journal-initializing.json', 16)
        root.append(marker, 0, b'original-intent')
        root.sync(marker)
        self.assertTrue(root.close_writer(marker))
        store = self.open(path / value.name, root, value)
        self.assertEqual(store.observe_generation(),
                         (observed.identity.device, observed.identity.inode))
        self.assertTrue(store.claim_creation())
        self.assertFalse(store.claim_creation())
        self.assertTrue(value.store_claimed)
        self.assertFalse(root.close())
        self.assertEqual((path / 'journal-initializing.json').read_bytes(), b'original-intent')
        self.assertIsNone(store.read('absent'))
        self.assertTrue(root.close_writer(value))
        self.assertTrue(root.close())

    def test_reopened_empty_file_does_not_create_schema_or_authority(self):
        path, root, value = self.fixture()
        self.assertTrue(root.close_writer(value))
        self.assertTrue(root.close())
        with self.assertRaisesRegex(LocalStorageError, 'Unknown Local physical storage format'):
            LocalByteStore(path / value.name, max_records=8,
                max_record_bytes=4096, max_payload_bytes=32768)
        self.assertEqual((path / value.name).read_bytes(), b'')
        connection = sqlite3.connect(path / value.name)
        self.addCleanup(connection.close)
        self.assertEqual(connection.execute("SELECT name FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%'").fetchall(), [])
        self.assertEqual(connection.execute('PRAGMA application_id').fetchone()[0], 0)

    def test_copied_foreign_closed_and_replaced_files_refuse_before_sql(self):
        for invalid in ('copy', 'foreign_path', 'closed', 'replaced'):
            with self.subTest(invalid=invalid):
                path, root, value = self.fixture()
                original = value
                candidate = path / value.name
                if invalid == 'copy':
                    original = copy.copy(value)
                elif invalid == 'foreign_path':
                    candidate = path / 'other.sqlite3'
                elif invalid == 'closed':
                    root.close_writer(value)
                else:
                    candidate.rename(path / 'original.sqlite3')
                    candidate.write_bytes(b'')
                    candidate.chmod(0o600)
                with patch('actql_sdk._local_storage.sqlite3.connect', side_effect=AssertionError('Invalid acquisition reached SQL')):
                    with self.assertRaises((LocalFileError, ValueError)):
                        self.open(candidate, root, original)
                self.assertFalse(value.store_claimed)

    def test_failure_after_claim_preserves_consumed_file_and_does_not_retry_or_repair(self):
        path, root, value = self.fixture()
        failure = OSError('Original SQL opening is unknown')
        with patch('actql_sdk._local_storage.sqlite3.connect', side_effect=failure) as opened:
            with self.assertRaises(OSError) as raised:
                self.open(path / value.name, root, value)
            self.assertIs(raised.exception, failure)
            self.assertEqual(opened.call_count, 1)
            with self.assertRaises(LocalFileError):
                self.open(path / value.name, root, value)
            self.assertEqual(opened.call_count, 1)
        self.assertTrue(value.store_claimed)
        self.assertFalse(root.close())
        self.assertEqual((path / value.name).read_bytes(), b'')
        self.assertTrue(root.close_writer(value))
        with self.assertRaises(LocalStorageError):
            LocalByteStore(path / value.name, max_records=8,
                max_record_bytes=4096, max_payload_bytes=32768)

    def test_new_owned_file_supplies_original_epoch_key_but_reopen_never_recreates_it(self):
        path, root, value = self.fixture()
        store = LocalByteStore.initialize_owned_file(path / value.name, root, value,
            max_records=8, max_record_bytes=4096, max_payload_bytes=32768,
            initial_writes=(ByteWrite(EPOCH_KEY, None, epoch_body()),))
        projected = []
        authority = epoch_authority(store, lambda *args: projected.append(args), now=lambda: 0)
        self.assertIsNone(authority.observe_custody())
        original = store.read(EPOCH_KEY)
        self.assertEqual(original.generation, 0)
        store.close()
        self.assertTrue(root.close_writer(value))
        reopened = LocalByteStore(path / value.name, max_records=8,
            max_record_bytes=4096, max_payload_bytes=32768)
        self.addCleanup(reopened.close)
        self.assertFalse(reopened.claim_creation())
        current = epoch_authority(reopened, lambda *args: projected.append(args), now=lambda: 0)
        self.assertEqual(current.custody_fence().payload, original.payload)
        reopened._connection.execute('DELETE FROM actql_records WHERE namespace=? AND record_key=?', (EPOCH_NAMESPACE, EPOCH_POINT))
        with self.assertRaises(LocalSubmissionIdentityError):
            epoch_authority(reopened, lambda *args: projected.append(args), now=lambda: 0)
        self.assertEqual(projected, [])
        self.assertIsNone(reopened.read(EPOCH_KEY))

    def test_claimed_writer_cannot_resume_payload_work_and_failure_keeps_same_descriptor(self):
        path, root, value = self.fixture()
        self.open(path / value.name, root, value)
        descriptor = value.descriptor
        with patch('actql_sdk._local_files.os.write', side_effect=AssertionError('Claimed writer IO')):
            with self.assertRaises(LocalFileError):
                root.append(value, 0, b'x')
        with self.assertRaises(LocalFileError):
            root.sync(value)
        with self.assertRaises(LocalFileError):
            root.begin_snapshot(value)
        with patch('actql_sdk._local_files.os.close', side_effect=OSError('Original stop unknown')) as stopped:
            self.assertFalse(root.close_writer(value))
            self.assertFalse(root.close_writer(value))
            self.assertEqual(stopped.call_count, 1)
        self.assertIs(root._files[id(value)], value)
        self.assertFalse(root.close())
        os.close(descriptor)
        with patch('actql_sdk._local_files.os.close', side_effect=AssertionError('Double stop')):
            self.assertTrue(root.close_writer(value))


if __name__ == '__main__':
    unittest.main()
