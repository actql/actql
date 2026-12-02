"""Closed SQL checks on genuine Wasmtime exports, actual SQLite and original files.

The tiny fixture only exercises physical Host imports. Source/Account decisions
still use the unchanged explicit scalar double; this is not installed E2E or
latency evidence. Every fixture import is wrapped, including its test effect.
"""
import sys
import sqlite3
from contextlib import closing
from pathlib import Path
from struct import pack, unpack_from
from tempfile import TemporaryDirectory
from threading import Thread
import unittest
from unittest.mock import patch

import wasmtime

from actql_sdk._local_core import LocalCore, _HOST_CURRENT_HEADER, _MEMORY_LIMIT, _Output
from actql_sdk._local_host_binding import _InvocationObservation
from actql_sdk._local_files import LocalFileError
from actql_sdk._local_storage import (
    ByteFence, ByteWrite, LocalByteStore, LocalStorageCommitUnknown, LocalStorageError, StoredBytes,
)
from actql_sdk._local_storage_physical import _SQLiteByteDatabase, _TrackedSQLiteConnection
import test_local_closed_invocation as closed


_INDEXED_EVIDENCE = b'{"authorization_context":"x","data_ceiling":"x","egress_admission":"x","request":"{}"}'


class ClosedWasmSqlTests(unittest.TestCase):
    def fixture(self, *, effect=None, capture=True, legacy_census_supplier=False,
                census_export='prepare_sdk_payload_input', effect_import='test_effect',
                closed_phase=False, body_bundle=False, publication_batch=False,
                mutation_packet=b'', stamped_store=False,
                mutation_family='publication_commit_export', retain_installation=False,
                predecessor_probe=False, body_point=('probe', 'row', 7)):
        fixture = closed.ClosedInvocationTests()
        self.addCleanup(fixture.doCleanups)
        if stamped_store:
            open_owned = LocalByteStore.initialize_owned_file

            def open_ordinary(*args, **kwargs):
                return open_owned(*args, **(kwargs | {'ordinary': True}))

            with patch.object(LocalByteStore, 'initialize_owned_file', open_ordinary):
                core, binding, store, path, _ = fixture.fixture()
        else:
            core, binding, store, path, _ = fixture.fixture()
        store.compare_exchange(store.namespaced_key('probe', 'row'), None, b'payload')
        engine = wasmtime.Engine()
        core._store = wasmtime.Store(engine)
        ticket = binding._current.ticket
        phase_export = ('(export "actql_publication_commit_export_produce_sdk_payload_chunk" (func $saved_phase))'
                        if closed_phase else '')
        physical = core._inputs[ticket]
        row_ticket = physical.publication_ticket if publication_batch else ticket
        selected = '$body_bundle' if body_bundle or publication_batch else '$census'
        if predecessor_probe:
            selected = '$saved_phase'
        if mutation_packet:
            selected = '$offer'
            core._journal_mutation_offer = None
        mutation_ticket = physical.publication_ticket if mutation_family == 'publication_commit_export' else ticket
        mutation_status = 'local.get $holder call $propose i32.wrap_i64'
        if mutation_family == 'publication_commit_export':
            # The same terminal export proposes rows and then consumes their applied receipt.
            mutation_status = f'''global.get $mutation_serial i64.const 0 i64.gt_s
                if (result i32)
                    i32.const {mutation_ticket} local.get $holder global.get $mutation_serial
                    i32.const 4096 i32.const 64 call $staged_mutations
                else
                    local.get $holder call $propose global.set $mutation_serial
                    global.get $mutation_serial i64.const 0 i64.gt_s
                    if (result i32)
                        i32.const 0
                    else
                        global.get $mutation_serial i64.eqz
                        if (result i32) i32.const -41 else global.get $mutation_serial i32.wrap_i64 end
                    end
                end'''
        mutations = ''.join(f'\\{byte:02x}' for byte in mutation_packet)
        namespace, key, limit = body_point
        table_bytes, key_bytes = namespace.encode('utf-8'), key.encode('utf-8')
        request = pack('<III', len(table_bytes), len(key_bytes), limit) + table_bytes + key_bytes
        body_key = ''.join(f'\\{byte:02x}' for byte in request)
        original_input = binding._input.handle
        module = wasmtime.Module(engine, f'''(module
            (import "test" "journal_current" (func $physical_current (param i32) (result i32)))
            (import "test" "saved" (func $saved (param i32 i32 i32) (result i64)))
            (import "test" "read_body_batch" (func $body (param i32 i32 i32 i32 i32 i32 i32) (result i32)))
            (import "test" "header" (func $header (param i32 i32 i32 i32 i32 i32 i32) (result i32)))
            (import "test" "copy_row" (func $copy_row (param i32 i32 i32 i32 i32) (result i32)))
            (import "test" "effect" (func $effect (result i32)))
            (import "test" "schema" (func $schema (param i32) (result i32)))
            (import "test" "offer_mutations" (func $offer_mutations (param i32 i32 i32 i32) (result i64)))
            (import "test" "staged_mutations" (func $staged_mutations (param i32 i32 i64 i32 i32) (result i32)))
            (import "test" "match_exact_rows" (func $match_exact_rows (param i32 i32 i32 i32) (result i32)))
            (memory (export "memory") 1 {_MEMORY_LIMIT // 65536})
            (data (i32.const 64) "proberow")
            (data (i32.const 512) "{{}}")
            (data (i32.const 768) "{body_key}")
            (data (i32.const 3080) "{mutations}")
            (func $current (param $ticket i32) (result i64)
                local.get $ticket call $physical_current i32.eqz i64.extend_i32_u)
            (func (export "actql_probe_match_exact_rows") (param i64) (param $size i32) (param $count i32) (result i32)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                i32.const {row_ticket} i32.const 16384 local.get $size local.get $count call $match_exact_rows)
            (global $mutation_serial (mut i64) (i64.const 0))
            (func $propose (param $holder i32) (result i64)
                i32.const {mutation_ticket} local.get $holder i32.const 3080
                i32.const {len(mutation_packet)} call $offer_mutations)
            (func $offer (param i64) (param $holder i32) (result i32)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                {mutation_status})
            (func $body_bundle (param i64) (param $mode i32) (result i32)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                i32.const {row_ticket} local.get $mode i32.const 768 i32.const {len(request)}
                i32.const 1024 i32.const 256 i32.const 1 call $body)
            (func $one (param $after i32) (result i32)
                (local $status i32)
                i32.const {ticket} i32.const 0 i32.const 64 i32.const 5
                i32.const 69 local.get $after i32.const 128
                call $header local.tee $status i32.eqz
                if
                    i32.const 128 i32.load i32.const 3 i32.eq
                    if else unreachable end
                    i32.const 132 i32.load i32.const 7 i32.eq
                    if else unreachable end
                    i32.const 136 i64.load i64.eqz if else unreachable end
                    i32.const {ticket} i32.const 148 i32.const 3
                    i32.const 160 i32.const 7 call $copy_row i32.eqz
                    if else unreachable end
                    i32.const 148 i32.load16_u i32.const 0x6f72 i32.eq
                    if else unreachable end
                    i32.const 160 i32.load i32.const 0x6c796170 i32.eq
                    if else unreachable end
                end
                local.get $status)
            (func (export "actql_probe_schema") (param i64) (result i32)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                i32.const {ticket} call $schema)
            (func $census
                    (param i64) (param $effect i32) (param $negotiate i32) (result i32)
                (local $before i32)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                i32.const 0 call $one i32.eqz if else unreachable end
                i32.const {ticket} call $schema i32.const 1 i32.le_u
                if else unreachable end
                local.get $negotiate
                if
                    i32.const {ticket} i32.const 0 i32.const 0 call $saved i32.wrap_i64 local.set $before
                end
                local.get $before i32.const 0 i32.gt_s
                if (result i32)
                    local.get $effect if call $effect drop end
                    local.get $before i32.const 10 i32.mul
                    i32.const {ticket} i32.const 0 i32.const 0 call $saved i32.wrap_i64 i32.add
                else
                    i32.const 0
                end)
            (export "actql_{mutation_family}_{census_export}" (func {selected}))
            (func (export "actql_probe_live_claim") (param i64) (param $effect i32) (result i32)
                (local $before i64)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                i32.const {ticket} i32.const 1 i32.const 0 call $saved local.set $before
                local.get $effect if call $effect drop end
                local.get $before i64.const 0 i64.gt_s i32.const 10 i32.mul
                i32.const {ticket} i32.const 1 i32.const 0 call $saved
                local.get $before i64.eq i32.add)
            (global $frame (mut i64) (i64.const 0))
            (global $publication_frame (mut i64) (i64.const 0))
            (global $publication_returned (mut i64) (i64.const 0))
            (global $entries (mut i32) (i32.const 0))
            (global $journal_mode (mut i32) (i32.const 0))
            (global $known_version (mut i64) (i64.const -1))
            (global $known_writer (mut i64) (i64.const -1))
            (func (export "actql_current_enter_read")
                    (param i64 i32) (param $ticket i32) (param $input i32) (param $mode i32)
                    (param $reader i64) (param i64 i64) (param $version i64)
                    (param $returned i64) (param $writer i64) (result i32)
                local.get $ticket i32.const {physical.publication_ticket} i32.eq
                if
                    local.get $input i32.eqz if else unreachable end
                    global.get $frame i64.eqz if unreachable end
                    global.get $publication_frame i64.eqz if else unreachable end
                    local.get $reader global.set $publication_frame
                    local.get $returned global.set $publication_returned
                else
                    local.get $ticket i32.const {ticket} i32.eq if else unreachable end
                    local.get $input i32.const {original_input} i32.eq if else unreachable end
                    global.get $frame i64.eqz if else unreachable end
                    local.get $mode i32.const 1 i32.and if
                        i32.const {int(retain_installation)}
                        local.get $returned i64.const 0 i64.gt_s i32.and
                        local.get $version global.get $known_version i64.eq i32.and
                        local.get $writer global.get $known_writer i64.eq i32.and
                        if else i32.const 1 return end
                    end
                    local.get $version global.set $known_version
                    local.get $writer global.set $known_writer
                    local.get $mode global.set $journal_mode
                    local.get $reader global.set $frame
                    global.get $entries i32.const 1 i32.add global.set $entries
                end
                i32.const 0)
            (func (export "actql_current_leave_read")
                    (param i64 i32) (param $ticket i32) (param $reader i64) (result i32)
                local.get $ticket i32.const {physical.publication_ticket} i32.eq
                if
                    global.get $publication_frame local.get $reader i64.eq if else unreachable end
                    i64.const 0 global.set $publication_frame
                else
                    local.get $ticket i32.const {ticket} i32.eq if else unreachable end
                    global.get $publication_frame i64.eqz if else unreachable end
                    global.get $frame local.get $reader i64.eq if else unreachable end
                    i64.const 0 global.set $frame
                end
                i32.const 0)
            (func (export "actql_probe_publication_frame") (param i64) (result i64)
                global.get $publication_frame)
            (func (export "actql_probe_publication_returned") (param i64) (result i64)
                global.get $publication_returned)
            (func (export "actql_probe_installed_frame") (param i64) (param $effect i32) (result i64)
                local.get $effect if call $effect drop end
                global.get $frame)
            (func (export "actql_probe_installed_entries") (param i64) (result i32) global.get $entries)
            (func (export "actql_probe_journal_mode") (param i64) (result i32) global.get $journal_mode)
            (func (export "actql_probe_live_stamp") (param i64) (param $offset i32)
                    (param $effect i32) (result i32)
                i32.const {ticket} call $current i64.const 1 i64.eq
                if else unreachable end
                local.get $effect if call $effect drop end
                i32.const {ticket} i32.const 2 local.get $offset call $saved i32.wrap_i64)
            (func $saved_phase (param i64) (param $effect i32) (result i32)
                (local $admitted i32)
                i32.const 8192 i32.const 0 i32.const 48 memory.fill
                i32.const {ticket} i32.const 3 i32.const 8192 call $saved i32.wrap_i64 local.set $admitted
                local.get $effect if call $effect drop end
                local.get $admitted)
            {phase_export}
            (export "actql_probe_saved_phase" (func $saved_phase))
            (func (export "actql_submission_validate_append") (param i64) (result i64)
                i32.const {ticket} i32.const 0 i32.const 0 call $saved)
            (func (export "actql_probe_run")
                    (param i64) (param $count i32) (param $rows i32) (param $effect i32) (result i32)
                (local $index i32)
                loop $again
                    i32.const {ticket} call $current i64.const 1 i64.eq
                    if else unreachable end
                    local.get $rows if
                        i32.const 0 call $one i32.eqz if else unreachable end
                        i32.const 3 call $one i32.const 1 i32.eq if else unreachable end
                    end
                    local.get $index i32.const 1 i32.add local.tee $index
                    local.get $count i32.lt_u br_if $again
                end
                local.get $effect if call $effect drop end
                i32.const 7))''')
        def unavailable_saved_reader(_caller, current_ticket, mode, _offset):
            self.assertEqual(current_ticket, ticket)
            self.assertEqual(mode, 0)
            return 0

        definitions = [
            ('journal_current', core._journal_current, ['i32'], 'i32', False),
            ('journal_read_scope', unavailable_saved_reader if legacy_census_supplier
             else core._journal_read_scope, ['i32', 'i32', 'i32'], 'i64', True),
            ('journal_read_body_batch', core._journal_read_body_batch, ['i32'] * 7, 'i32', True),
            ('journal_query_header', core._journal_query_header, ['i32'] * 7, 'i32', True),
            ('journal_copy_row', core._journal_copy_row, ['i32'] * 5, 'i32', True),
            (effect_import, effect or (lambda: 0), [], 'i32', False),
            ('journal_schema', core._journal_schema, ['i32'], 'i32', False),
            ('journal_offer_mutations', core._journal_offer_mutations, ['i32'] * 4, 'i64', True),
            ('journal_staged_mutations', core._journal_staged_mutations, ['i32', 'i32', 'i64', 'i32', 'i32'], 'i32', True),
            ('journal_match_exact_rows', core._journal_match_exact_rows, ['i32'] * 4, 'i32', True),
        ]
        imports = [wasmtime.Func(core._store,
            wasmtime.FuncType([getattr(wasmtime.ValType, item)() for item in params],
                              [getattr(wasmtime.ValType, result)()]),
            core._observation_import(name, callback), access_caller=caller)
            for name, callback, params, result, caller in definitions]
        core._instance = wasmtime.Instance(core._store, module, imports)
        core._exports = core._instance.exports(core._store)
        if capture:
            core._observe_platform_vm(wasmtime)
        return core, binding, store, path

    def run_export(self, core, binding, *, count=1, rows=0, effect=0):
        returned = []
        binding.inspect(lambda _: returned.append(core._call('probe', 'run', count, rows, effect)))
        return returned

    def test_actual_wasm_journal_schema_reads_keep_the_closed_epoch(self):
        core, binding, store, _ = self.fixture()
        original = _SQLiteByteDatabase._journal_schema
        observed, returned = [], []
        def schema(database):
            span = core._invocation_observation
            self.assertIsNotNone(span.wasm_export)
            self.assertTrue(span.admitted)
            self.assertTrue(span._reuse_sql_snapshot())
            before = store._connection._closed_statement_epoch
            result = original(database)
            self.assertEqual(store._connection._closed_statement_epoch, before)
            observed.append(result)
            return result
        with patch.object(_SQLiteByteDatabase, '_journal_schema', schema):
            binding.inspect(lambda _: returned.extend(
                core._call('probe', 'schema') for _ in range(2)))
        self.assertEqual(observed, [None, None])
        self.assertEqual(returned, [1, 1])
        self.assertIsNone(store._connection._closed_invocation)

    def test_exact_row_wire_matches_multiple_namespaces_and_keeps_i64_revision(self):
        core, binding, store, _ = self.fixture()
        namespace, key, revision = 'other', 'clé', 2**53 + 37
        physical_key = store.namespaced_key(namespace, key)
        store.compare_exchange(physical_key, None, b'')
        store._connection.execute('UPDATE main.actql_records SET revision = ? WHERE namespace = ? AND record_key = ?',
                                  (revision, namespace, key))

        def packet(namespace, key, revision, body):
            left, right = namespace.encode('utf-8'), key.encode('utf-8')
            return pack('<IIqq', len(left), len(right), revision, len(body)) + left + right + body

        first = packet('probe', 'row', 0, b'payload')

        def observe(raw):
            memory = core._exports['memory']
            self.assertEqual(memory.write(core._store, raw, 16384), len(raw))
            result = []
            binding.inspect(lambda _: result.append(core._call('probe', 'match_exact_rows', len(raw), 2)))
            return result

        self.assertEqual(observe(first + packet(namespace, key, revision, b'')), [1])
        self.assertEqual(observe(first + packet(namespace, key, revision + 1, b'')), [0])
        with self.assertRaisesRegex(ValueError, 'Invalid original Local exact-row extent'):
            observe(first + packet(namespace, key, revision, b'changed')[:-1])
        self.assertFalse(store._connection.in_transaction)
        self.assertIsNone(store._connection._closed_invocation)

    def test_saved_census_proof_stays_inside_the_original_closed_export(self):
        for capture, effect, legacy, negotiate, expected in (
                (True, 0, False, 1, 11), (True, 1, False, 1, 10),
                (False, 0, False, 1, 0), (True, 0, True, 1, 0), (True, 0, False, 0, 0)):
            with self.subTest(capture=capture, effect=effect, legacy=legacy, negotiate=negotiate):
                core, binding, store, _ = self.fixture(capture=capture, legacy_census_supplier=legacy)
                actual = []
                binding.inspect(lambda _: actual.append(
                    LocalCore._call(core, 'publication_commit_export', 'prepare_sdk_payload_input', effect, negotiate)))
                self.assertEqual(actual, [expected])
                self.assertIsNone(binding._observed_reader)
                self.assertIsNone(store._connection._closed_invocation)

    def test_submission_prewrite_scope_can_be_the_first_journal_import(self):
        core, binding, store, _ = self.fixture()
        returned = []
        def observe(_):
            serial = LocalCore._call(core, 'submission', 'validate_append')
            self.assertEqual(serial, core._journal_callbacks(binding._current.ticket).physical_reader_serial)
            returned.append(serial)
        binding.inspect(observe)
        self.assertGreater(returned[0], 0)
        self.assertFalse(store._connection.in_transaction)

    def test_live_claim_read_expires_before_effect_even_on_the_same_reader(self):
        reached = []
        core, binding, store, _ = self.fixture(effect=lambda: reached.append(True) or 0)
        results = []
        def observe(_):
            results.append(core._call('probe', 'live_claim', 0))
            results.append(core._call('probe', 'live_claim', 1))
            results.append(core._call('probe', 'live_claim', 0))
        binding.inspect(observe)
        self.assertEqual(results, [11, 10, 11])
        self.assertEqual(reached, [True])
        self.assertIsNone(binding._observed_reader)
        self.assertIsNone(store._connection._closed_invocation)

    def test_live_stamp_copies_exact_reader_and_changes_after_peer_commit(self):
        effects = []
        core, binding, store, _ = self.fixture(stamped_store=True,
                                              effect=lambda: effects.append(True) or 0)
        memory, offset = core._exports['memory'], 49152
        marks, serials = [], []
        untouched = b'?' * 40

        def stamp(*, sample, effect=False):
            previous = binding._returned_stamped_reader
            memory.write(core._store, untouched, offset)
            serial = []
            binding.inspect(lambda _: serial.append(core._call('probe', 'live_stamp', offset, int(effect))),
                            _sample_stamp=sample)
            raw = memory.read(core._store, offset, offset + 40)
            self.assertFalse(store._connection.in_transaction)
            if not sample or effect:
                if effect:
                    self.assertEqual(serial, [0])
                else:
                    self.assertGreater(serial[0], 0)
                self.assertEqual(raw, untouched)
                return
            self.assertGreater(serial[0], 0)
            self.assertEqual(binding._returned_stamped_reader, serial[0])
            serials.extend(serial)
            device, inode, mark, acknowledged, writer = unpack_from('<QQqQq', raw)
            self.assertEqual((device, inode), store.observe_generation())
            self.assertEqual(mark, store._connection.execute('PRAGMA main.data_version').fetchone()[0])
            self.assertEqual(acknowledged, previous)
            self.assertEqual(writer, store._stamped_write_serial)
            marks.append(mark)

        stamp(sample=False)
        stamp(sample=True)
        with closing(sqlite3.connect(store._physical_path, isolation_level=None)) as peer:
            peer.execute('UPDATE main.actql_records SET body = ? WHERE namespace = ? AND record_key = ?',
                         (b'successor', 'probe', 'row'))
        stamp(sample=True)
        stamp(sample=True, effect=True)
        self.assertEqual(len(set(marks)), 2)
        self.assertEqual(len(set(serials)), 2)
        self.assertEqual(effects, [True])
        self.assertIsNone(binding._observed_reader)

    def test_stamped_reader_return_requires_physical_read_stop_reply(self):
        core, binding, store, _ = self.fixture(stamped_store=True)
        offset = 49152
        returned = []

        def observe(_):
            returned.append((binding._returned_stamped_reader,
                             core._call('probe', 'live_stamp', offset, 0)))

        binding.inspect(observe, _sample_stamp=True)
        first = binding._returned_stamped_reader
        self.assertGreater(first, 0)
        self.assertEqual(returned[-1], (0, first))

        database = store._physical
        finish = _SQLiteByteDatabase.finish_read
        lost = sqlite3.OperationalError('original SQLite Read stop reply lost')
        stops = []

        def finish_without_reply(value):
            self.assertIs(value, database)
            self.assertTrue(store._connection.in_transaction)
            self.assertIsNone(binding._observed_reader)
            self.assertEqual(binding._returned_stamped_reader, first)
            finish(value)
            self.assertFalse(store._connection.in_transaction)
            stops.append(value)
            raise lost

        with patch.object(_SQLiteByteDatabase, 'finish_read', finish_without_reply):
            with self.assertRaises(sqlite3.OperationalError) as refused:
                binding.inspect(observe, _sample_stamp=True)
        self.assertIs(refused.exception, lost)
        self.assertEqual(stops, [database])
        self.assertEqual(binding._returned_stamped_reader, 0)
        self.assertIsNone(binding._observed_reader)
        previous, unconfirmed = returned[-1]
        self.assertEqual(previous, first)
        self.assertGreater(unconfirmed, first)

        binding.inspect(observe, _sample_stamp=True)
        self.assertEqual(returned[-1][0], 0)
        self.assertGreater(binding._returned_stamped_reader, unconfirmed)
        self.assertEqual(binding._returned_stamped_reader, returned[-1][1])
        self.assertFalse(store._connection.in_transaction)

    def test_stamped_read_reports_same_connection_write_and_unresolved_commit(self):
        core, binding, store, _ = self.fixture(stamped_store=True)
        memory, offset = core._exports['memory'], 49152
        key = store.namespaced_key('probe', 'row')

        def read_mark():
            serials = []
            binding.inspect(lambda _: serials.append(core._call('probe', 'live_stamp', offset, 0)),
                            _sample_stamp=True)
            self.assertEqual(serials, [binding._returned_stamped_reader])
            return unpack_from('<QQqQq', memory.read(core._store, offset, offset + 40))

        before = read_mark()
        self.assertEqual(store.compare_exchange(key, 0, b'original own successor'), 1)
        after = read_mark()
        self.assertEqual(after[:3], before[:3])
        self.assertEqual(after[4], before[4] + 1)
        commit = _SQLiteByteDatabase.commit
        calls = []
        cause = OSError('actual own COMMIT reply lost')

        def lost_reply(database):
            commit(database)
            calls.append(database)
            raise cause

        with patch.object(_SQLiteByteDatabase, 'commit', lost_reply):
            with self.assertRaises(LocalStorageCommitUnknown) as stopped:
                store.compare_exchange(key, 1, b'committed without reply')
        self.assertIs(stopped.exception.__cause__, cause)
        self.assertEqual(calls, [store._physical])
        self.assertEqual(store.read(key), StoredBytes(2, b'committed without reply'))
        uncertain = read_mark()
        self.assertEqual(uncertain[:3], after[:3])
        self.assertEqual(uncertain[4], -1)
        self.assertEqual(store.compare_exchange(key, 2, b'next independent write'), 3)
        self.assertEqual(read_mark()[4], -1)

    def test_live_stamp_refuses_out_of_bounds_packet_and_releases_the_reader(self):
        core, binding, store, _ = self.fixture(stamped_store=True)
        memory = core._exports['memory']
        offset = memory.data_len(core._store) - 39
        untouched = b'?' * 39
        memory.write(core._store, untouched, offset)
        with self.assertRaisesRegex(ValueError, 'transfer exceeds its memory'):
            binding.inspect(lambda _: core._call('probe', 'live_stamp', offset, 0), _sample_stamp=True)
        self.assertEqual(memory.read(core._store, offset, offset + 39), untouched)
        self.assertFalse(store._connection.in_transaction)
        self.assertIsNone(binding._observed_reader)

    def test_checked_installation_must_match_retained_original_input_before_enter(self):
        core, binding, store, _ = self.fixture(stamped_store=True)
        physical = core._inputs[binding._input.ticket]
        original = physical.payload
        account_bytes = _HOST_CURRENT_HEADER.unpack_from(original)[2]
        offset = _HOST_CURRENT_HEADER.size + account_bytes
        physical.payload = original[:offset] + bytes((original[offset] ^ 1,)) + original[offset + 1:]
        try:
            with self.assertRaisesRegex(ValueError, 'installation evidence changed'):
                binding.inspect(lambda _: self.fail('Foreign installation reached the guest'))
        finally:
            physical.payload = original
        self.assertFalse(store._connection.in_transaction)
        self.assertIsNone(binding._observed_reader)
        self.assertIsNone(getattr(core, '_installed_read_frame', None))

    def test_ordinary_read_observes_epoch_once_inside_the_reader_and_fences_mutation(self):
        from actql_sdk._local_submission import _KEY as epoch_key

        _, binding, store, _ = self.fixture(stamped_store=True)
        read_row = _SQLiteByteDatabase.read_row
        installation_fences = _SQLiteByteDatabase.observe_installation_fences
        observations = []

        def observe_epoch(database, key, bound):
            if key == epoch_key and database is store._physical:
                self.assertTrue(database._connection.in_transaction)
                observations.append(database._connection._transaction_epoch)
            return read_row(database, key, bound)

        def observe_installation(database, rows, *args):
            if database is store._physical:
                self.assertNotIn(epoch_key, [row[0] for row in rows])
            return installation_fences(database, rows, *args)

        saved = store.read(epoch_key)
        with patch.object(_SQLiteByteDatabase, 'read_row', observe_epoch), \
                patch.object(_SQLiteByteDatabase, 'observe_installation_fences', observe_installation):
            binding.inspect(lambda _: self.assertEqual(binding._frame_epoch.payload, saved.payload))
            self.assertEqual(len(observations), 1)

            def mutate(_):
                store._connection.execute(
                    'UPDATE main.actql_records SET body = ? WHERE namespace = ? AND record_key = ?',
                    (b'changed', 'client_submission_epoch', 'authority'))

            with self.assertRaisesRegex(LocalStorageError, 'read fence snapshot changed'):
                binding.inspect(mutate)
            self.assertEqual(len(observations), 2)
        self.assertFalse(store._connection.in_transaction)
        self.assertIsNone(binding._frame_epoch)
        self.assertEqual(store.read(epoch_key), saved)

    def test_retained_installation_and_epoch_require_the_same_returned_mark(self):
        from actql_sdk._local_submission import _KEY as epoch_key

        core, binding, store, _ = self.fixture(stamped_store=True, retain_installation=True)
        scalar = core._call

        def call(family, name, *args):
            if family == 'current' and name in ('enter_read', 'leave_read'):
                return LocalCore._call(core, family, name, *args)
            return scalar(family, name, *args)

        core._call = call
        database = type(store._physical)
        observe = database.observe_installation_fences
        read_row = database.read_row
        observations = []
        epochs = []

        def observe_epoch(physical, key, maximum):
            if physical is store._physical and key == epoch_key:
                self.assertTrue(physical._connection.in_transaction)
                epochs.append(physical._connection._transaction_epoch)
            return read_row(physical, key, maximum)

        def observe_installation(physical, *args):
            assert physical is store._physical
            observations.append(physical)
            return observe(physical, *args)

        def read():
            binding.inspect(lambda _: None, _sample_stamp=True, _closed_read=True)
            self.assertEqual(core._call('probe', 'installed_frame', 0), 0)
            self.assertFalse(store._connection.in_transaction)

        with patch.object(database, 'observe_installation_fences', observe_installation), \
                patch.object(database, 'read_row', observe_epoch):
            read()
            read()
            self.assertEqual(len(observations), 1)
            self.assertEqual(len(epochs), 1)
            with closing(sqlite3.connect(store._physical_path, isolation_level=None)) as peer:
                peer.execute('PRAGMA main.user_version = 1')
            read()
            self.assertEqual(len(observations), 2)
            self.assertEqual(len(epochs), 2)
            key = store.namespaced_key('probe', 'unrelated')
            store.compare_exchange(key, None, b'own write')
            read()
            self.assertEqual(len(observations), 3)
            self.assertEqual(len(epochs), 3)
            finish = database.finish_read
            lost = OSError('Original Journal Read return reply lost')

            def lost_return(physical):
                finish(physical)
                raise lost

            with patch.object(database, 'finish_read', lost_return):
                with self.assertRaises(OSError) as raised:
                    read()
            self.assertIs(raised.exception, lost)
            self.assertEqual(binding._returned_stamped_reader, 0)
            read()
            self.assertEqual(len(observations), 4)
            self.assertEqual(len(epochs), 4)
            commit = database.commit

            def unknown(physical):
                commit(physical)
                raise OSError('Original write reply lost')

            with patch.object(database, 'commit', unknown):
                with self.assertRaises(LocalStorageCommitUnknown):
                    store.compare_exchange(key, 0, b'unknown write')
            read()
            self.assertEqual(len(observations), 5)
            self.assertEqual(len(epochs), 5)

    def test_journal_fact_mark_preserves_the_original_effect_boundary(self):
        effects = []
        core, binding, store, _ = self.fixture(effect=lambda: effects.append(True) or 0, stamped_store=True)
        scalar = core._call

        def call(family, name, *args):
            if family == 'current' and name in ('enter_read', 'leave_read'):
                return LocalCore._call(core, family, name, *args)
            return scalar(family, name, *args)

        core._call = call

        def inspect(_):
            self.assertEqual(core._call('probe', 'journal_mode'), 6)
            self.assertIsNone(getattr(core, '_installed_read_frame', None))
            self.assertGreater(core._call('probe', 'installed_frame', 1), 0)

        binding.inspect(inspect, _sample_stamp=True, _lend_journal_facts=True)
        self.assertEqual(effects, [True])
        self.assertFalse(store._connection.in_transaction)
        self.assertEqual(core._call('probe', 'installed_frame', 0), 0)

    def test_installed_read_shares_one_frame_and_refuses_effect_before_callback(self):
        effects = []
        core, binding, store, _ = self.fixture(
            effect=lambda: effects.append(True) or 0, stamped_store=True)

        scalar = core._call

        def call(family, name, *args):
            if family == 'current' and name in ('enter_read', 'leave_read'):
                return LocalCore._call(core, family, name, *args)
            return scalar(family, name, *args)

        core._call = call

        def inspect(_):
            first = core._call('probe', 'installed_frame', 0)
            self.assertGreater(first, 0)
            self.assertEqual(core._call('probe', 'installed_frame', 0), first)
            self.assertEqual(core._call('probe', 'installed_entries'), 1)

        binding.inspect(inspect, _sample_stamp=True, _closed_read=True)
        self.assertEqual(core._call('probe', 'installed_frame', 0), 0)
        epoch = store._connection._transaction_epoch
        with self.assertRaisesRegex(ValueError, 'Original installed Read encountered a physical effect'):
            binding.inspect(lambda _: core._call('probe', 'installed_frame', 1),
                            _sample_stamp=True, _closed_read=True)
        self.assertEqual(effects, [])
        self.assertGreater(store._connection._transaction_epoch, epoch)
        self.assertFalse(store._connection.in_transaction)
        self.assertIsNone(binding._observed_reader)
        self.assertIsNone(store._connection._closed_invocation)
        self.assertIsNone(core._installed_read_frame)

    def test_owned_saved_phase_refuses_an_effect_before_calling_the_host(self):
        reached = []

        def effect():
            reached.append(True)
            return 0

        core, binding, store, _ = self.fixture(effect=effect, closed_phase=True)
        results = []

        def inspect(current):
            results.append(LocalCore._call(core, 'publication_commit_export',
                                            'produce_sdk_payload_chunk', 0))
            self.assertEqual(core._journal_read_scope(None, current.ticket, 3, 0), 0)
            results.append(LocalCore._call(core, 'probe', 'saved_phase', 1))

        binding.inspect(inspect)
        self.assertEqual(results, [1, 0])
        self.assertEqual(reached, [True])
        self.assertIsNone(store._connection._closed_invocation)

        changes = store._connection.total_changes
        with self.assertRaisesRegex(ValueError, 'Original closed Saved read encountered a physical effect'):
            binding.inspect(lambda _: LocalCore._call(
                core, 'publication_commit_export', 'produce_sdk_payload_chunk', 1))
        self.assertEqual(reached, [True])
        self.assertEqual(store._connection.total_changes, changes)
        self.assertIsNone(binding._observed_reader)
        self.assertIsNone(store._connection._closed_invocation)
        self.assertFalse(store._connection.in_transaction)

    def test_wasm_publication_batch_has_its_own_sqlite_reader(self):
        core, binding, journal, _ = self.fixture(stamped_store=True, publication_batch=True)
        publication = binding._publication
        publication.compare_exchange(publication.namespaced_key('probe', 'row'), None, b'pubbody')
        execute = _SQLiteByteDatabase.read_body_batch
        called = []

        def observed(database, guards, targets, capacity, **limits):
            self.assertIs(database, publication._physical)
            self.assertTrue(journal._connection.in_transaction)
            self.assertTrue(publication._connection.in_transaction)
            called.append(targets)
            return execute(database, guards, targets, capacity, **limits)

        result = []
        with patch.object(_SQLiteByteDatabase, 'read_body_batch', observed):
            binding.inspect_publication(lambda *_: result.append(LocalCore._call(
                core, 'publication_commit_export', 'prepare_sdk_payload_input', 0)))
        self.assertEqual(len(called), 1)
        self.assertEqual(len(result), 1)
        self.assertIn(b'pubbody', core._exports['memory'].read(core._store, 1024, 1024 + result[0]))
        self.assertFalse(journal._connection.in_transaction)
        self.assertFalse(publication._connection.in_transaction)
        self.assertIsNone(binding._observed_reader)

    def test_wasm_publication_point_and_exact_fence_use_the_original_reader(self):
        namespace = 'public_index'
        key = 'sha256:' + 'a' * 64
        body = b'sha256:' + b'b' * 64
        core, binding, journal, _ = self.fixture(
            stamped_store=True, publication_batch=True, body_point=(namespace, key, len(body)))
        publication = binding._publication
        self.assertEqual(publication.compare_exchange(
            publication.namespaced_key(namespace, key), None, body), 0)
        memory = core._exports['memory']
        results = []
        statements, journal_statements = [], []
        publication._connection.set_trace_callback(statements.append)
        journal._connection.set_trace_callback(journal_statements.append)
        table = namespace.encode('ascii')
        key_bytes = key.encode('ascii')
        header = pack('<IIqq', len(table), len(key_bytes), 0, len(body))
        for expected in (body, b'sha256:' + b'c' * 64):
            packet = header + table + key_bytes + expected
            self.assertEqual(memory.write(core._store, packet, 16384), len(packet))

            def inspect(*_):
                size = LocalCore._call(core, 'publication_commit_export', 'prepare_sdk_payload_input', 0)
                self.assertEqual(size, 16 + 32 + len(key_bytes) + len(body))
                response = memory.read(core._store, 1024, 1024 + size)
                self.assertEqual(unpack_from('<IIq', response), (0, 1, size))
                self.assertEqual(unpack_from('<IIqqq', response, 16), (0, 1, 0, len(key_bytes), len(body)))
                self.assertEqual(response[48:], key_bytes + body)
                results.append(LocalCore._call(core, 'probe', 'match_exact_rows', len(packet), 1))

            binding.inspect_publication(inspect)
        self.assertEqual(results, [1, 0])
        self.assertEqual(sum(key in sql and 'requested(ordinal, namespace' in sql for sql in statements), 2)
        self.assertEqual(sum(key in sql and 'WITH expected(ordinal' in sql for sql in statements), 2)
        self.assertFalse(any(key in sql for sql in journal_statements))
        self.assertFalse(journal._connection.in_transaction)
        self.assertFalse(publication._connection.in_transaction)
        self.assertIsNone(binding._observed_reader)

    def test_wasm_exact_publication_group_compares_pointer_and_contract_on_one_reader(self):
        core, binding, journal, _ = self.fixture(stamped_store=True, publication_batch=True)
        publication = binding._publication
        index_key = 'sha256:' + 'a' * 64
        contract_key = 'sha256:' + 'b' * 64
        pointer = contract_key.encode('ascii')
        contract = b'{"kind":"public_index_entry"}'
        for table, key, body in (('public_index', index_key, pointer),
                                 ('publication_contract', contract_key, contract)):
            self.assertEqual(publication.compare_exchange(
                publication.namespaced_key(table, key), None, body), 0)

        def packet(namespace, key, body):
            table, name = namespace.encode('ascii'), key.encode('ascii')
            return pack('<IIqq', len(table), len(name), 0, len(body)) + table + name + body

        expected = (packet('public_index', index_key, pointer),
                    packet('publication_contract', contract_key, contract))
        memory = core._exports['memory']
        publication_sql, journal_sql = [], []
        publication._connection.set_trace_callback(publication_sql.append)
        journal._connection.set_trace_callback(journal_sql.append)

        def compare(groups):
            result = []

            def inspect(*_):
                for rows in groups:
                    raw = b''.join(rows)
                    self.assertEqual(memory.write(core._store, raw, 16384), len(raw))
                    result.append(LocalCore._call(core, 'probe', 'match_exact_rows', len(raw), len(rows)))

            publication_sql.clear()
            binding.inspect_publication(inspect)
            selects = [sql for sql in publication_sql if 'WITH expected(ordinal' in sql]
            self.assertFalse(publication._connection.in_transaction)
            self.assertFalse(journal._connection.in_transaction)
            return result, selects

        results, split = compare(((expected[0],), (expected[1],)))
        self.assertEqual(results, [1, 1])
        self.assertEqual(len(split), 2)
        results, grouped = compare((expected,))
        self.assertEqual(results, [1])
        self.assertEqual(len(grouped), 1)
        self.assertIn(index_key, grouped[0])
        self.assertIn(contract_key, grouped[0])
        changed = packet('public_index', index_key, b'sha256:' + b'c' * 64)
        results, grouped = compare(((changed, expected[1]),))
        self.assertEqual(results, [0])
        self.assertEqual(len(grouped), 1)
        self.assertFalse(any(index_key in sql or contract_key in sql for sql in journal_sql))

    def test_wasm_lends_two_independent_stamps_and_keeps_failed_return_unconfirmed(self):
        core, binding, journal, _ = self.fixture(stamped_store=True)
        publication = binding._publication
        scalar = core._call
        journal_ticket = binding._current.ticket
        publication_ticket = core._inputs[journal_ticket].publication_ticket
        stamps = {}

        def call(family, name, *args):
            if family == 'current' and name in ('enter_read', 'leave_read'):
                result = LocalCore._call(core, family, name, *args)
                if name == 'enter_read' and result == 0:
                    _, ticket, _, _, _, device, inode, version, _, writer = args
                    stamps[ticket] = (device, inode, version, writer)
                return result
            return scalar(family, name, *args)

        core._call = call
        reads = []
        def inspect(_current, _publication):
            self.assertTrue(journal._connection.in_transaction)
            self.assertTrue(publication._connection.in_transaction)
            journal_serial = core._call('probe', 'installed_frame', 0)
            publication_serial = core._call('probe', 'publication_frame')
            self.assertGreater(publication_serial, journal_serial)
            reads.append((journal_serial, publication_serial,
                          core._call('probe', 'publication_returned')))

        def read():
            binding.inspect_publication(inspect, _sample_stamp=True, _closed_read=True)

        read()
        initial = dict(stamps)
        self.assertNotEqual(initial[journal_ticket][:2], initial[publication_ticket][:2])
        for store, changed, unchanged in (
                (publication, publication_ticket, journal_ticket),
                (journal, journal_ticket, publication_ticket)):
            # Deliberately exercise a peer WAL commit on only one of the test
            # Store's actual files. A transaction on the other file is absent.
            with closing(sqlite3.connect(store._physical_path)) as peer, peer:
                peer.execute('INSERT INTO actql_records(namespace, record_key, revision, body) VALUES (?, ?, 0, ?)',
                             ('probe_mark', 'peer_commit', b'new'))
            read()
            self.assertEqual(stamps[unchanged], initial[unchanged])
            self.assertEqual(stamps[changed][:2], initial[changed][:2])
            self.assertNotEqual(stamps[changed][2], initial[changed][2])
            self.assertEqual(stamps[changed][3], initial[changed][3])
            initial = dict(stamps)
        database = type(publication._physical)
        finish = database.finish_read
        failure = OSError('Original Publication Read return reply lost')

        def lost(owner):
            finish(owner)
            if owner is publication._physical:
                raise failure

        with patch.object(database, 'finish_read', lost):
            with self.assertRaises(OSError) as caught:
                read()
        self.assertIs(caught.exception, failure)
        read()
        self.assertEqual([row[2] for row in reads],
                         [0, reads[0][1], reads[1][1], reads[2][1], 0])
        self.assertFalse(journal._connection.in_transaction)
        self.assertFalse(publication._connection.in_transaction)
        self.assertEqual(core._call('probe', 'publication_frame'), 0)

    def test_terminal_write_borrows_the_publication_mark_only_before_its_mutations(self):
        export = 'produce_sdk_terminal_storage'
        for lose_read_return in (False, True):
            with self.subTest(lose_read_return=lose_read_return):
                core, binding, journal, _ = self.fixture(
                    census_export=export, stamped_store=True, predecessor_probe=True)
                publication = binding._publication
                namespace, key, body = 'publication_payload', 'original', b'payload'
                address = publication.namespaced_key(namespace, key)
                self.assertEqual(publication.compare_exchange(address, None, body), 0)
                self.assertTrue(publication.reserve_capacity(namespace, key, len(body), 1, 32, 1))
                reservation = publication.read_capacity(namespace, key)
                self.assertIsNotNone(reservation)
                originals = ((ByteFence(address, 0, body), reservation),)
                scalar = core._call

                def call(family, name, *args):
                    if family == 'current' and name in ('enter_read', 'leave_read'):
                        return LocalCore._call(core, family, name, *args)
                    return scalar(family, name, *args)

                core._call = call
                last_read = []
                def observe():
                    binding.inspect_publication(lambda _, reader: last_read.append((
                        core._call('probe', 'publication_frame'), reader.read_stamp(reader),
                        reader.stamped_write_serial)), _sample_stamp=True, _closed_read=True)

                if lose_read_return:
                    read_stop = _SQLiteByteDatabase.finish_read
                    failure = OSError('Original Publication Read return lost')
                    def lost(owner):
                        read_stop(owner)
                        if owner is publication._physical:
                            raise failure
                    with patch.object(_SQLiteByteDatabase, 'finish_read', lost):
                        with self.assertRaises(OSError) as caught:
                            observe()
                    self.assertIs(caught.exception, failure)
                else:
                    observe()

                statement_log = []
                publication._connection.set_trace_callback(statement_log.append)
                written = (
                    ByteWrite(publication.namespaced_key('terminal', 'contract'), None, b'terminal'),
                    ByteWrite(publication.namespaced_key('terminal', 'head'), None, b'cancelled'),
                )
                packets = []
                def probe():
                    self.assertEqual(LocalCore._call(core, 'publication_commit_export', export, 0), 1)
                    wire = core._instance.exports(core._store)['memory'].read(core._store, 8192, 8240)
                    packets.append(unpack_from('<qQQqQq', wire))

                def apply(_, lend):
                    def inspect(reader, take):
                        def prepare():
                            probe()
                            take()
                        lend(reader, prepare)
                    with publication._observe_sqlite_write():
                        return publication.compare_exchange_projected_inspected(
                            2, lambda ordinal, consume: consume(written[ordinal]), originals, (),
                            inspect=inspect, current=binding._current_observer, before_commit=probe,
                            _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True)

                self.assertEqual(binding.with_publication_write(apply, _lend_journal_facts=True), (0, 0))
                before, after = packets
                self.assertEqual(after, (0,) * 6)
                if lose_read_return:
                    self.assertEqual(before, (0,) * 6)
                else:
                    returned, (device, inode, version), writer = last_read[0]
                    self.assertGreater(before[0], returned)
                    self.assertEqual(before[1:], (device, inode, version, returned, writer))
                self.assertEqual(sum(sql == 'PRAGMA main.data_version' for sql in statement_log), 1)
                self.assertFalse(journal._connection.in_transaction)
                self.assertFalse(publication._connection.in_transaction)

    def test_wasm_rejects_invalid_body_window_flags_and_unavailable_prepayment(self):
        # Bit 2 selects prepayment. Each valid use still requires its
        # original target shape and transaction phase.
        cases = (
            (-1, 'Invalid original Local body-bundle mode'),
            (8, 'Invalid original Local body-bundle mode'),
            (4, 'Invalid original Local prepaid body targets'),
            (5, 'Invalid original Local publication dependency target'),
            (6, 'Invalid original Local staged delivery bundle frame'),
            (7, 'Invalid original Local staged delivery bundle frame'),
        )
        for mode, issue in cases:
            with self.subTest(mode=mode):
                core, binding, store, _ = self.fixture(body_bundle=True)
                reads = []
                store._connection.set_trace_callback(reads.append)
                with self.assertRaisesRegex(ValueError, issue):
                    binding.inspect(lambda _: LocalCore._call(
                        core, 'publication_commit_export', 'prepare_sdk_payload_input', mode))
                self.assertFalse(any('requested(ordinal, namespace' in sql for sql in reads))
                self.assertFalse(store._connection.in_transaction)
                self.assertIsNone(binding._observed_reader)

    def test_first_saved_reader_evidence_tracks_its_original_read(self):
        core, binding, store, _ = self.fixture(census_export='acquire_reader_evidence')
        observations = []

        def observe():
            acquired = LocalCore._call(core, 'publication_commit_export', 'acquire_reader_evidence', 0, 1)
            interrupted = LocalCore._call(core, 'publication_commit_export', 'acquire_reader_evidence', 1, 1)
            self.assertGreater(acquired, 0)
            self.assertEqual(divmod(interrupted, 10), (acquired // 11, 0))
            observations.append(acquired)

        binding.inspect(lambda _: observe())
        binding.inspect(lambda _: observe())
        self.assertNotEqual(*observations)
        self.assertIsNone(binding._observed_reader)
        self.assertIsNone(store._connection._closed_invocation)

        writer_observations = []
        write = ByteWrite('writer-reader-evidence-probe', None, b'original')

        def inspect(reader):
            binding.inspect_reader(reader, lambda _: writer_observations.append(
                LocalCore._call(core, 'publication_commit_export', 'acquire_reader_evidence', 0, 1)))

        with binding.fenced() as fences:
            self.assertEqual(store.compare_exchange_many_inspected(
                (write,), fences, inspect=inspect, current=binding._current_observer), (0,))
        self.assertEqual(writer_observations, [0])
        self.assertEqual(store.read(write.key), StoredBytes(0, b'original'))

    def test_sealed_reader_phase_expires_at_external_effect(self):
        for effect, expected in ((0, 11), (1, 10)):
            with self.subTest(effect=effect):
                core, binding, store, _ = self.fixture(
                    census_export='validate_sealed_reader_facts')
                result = []
                binding.inspect(lambda _: result.append(LocalCore._call(
                    core, 'publication_commit_export', 'validate_sealed_reader_facts',
                    effect, 1)))
                self.assertEqual(result, [expected])
                self.assertIsNone(binding._observed_reader)
                self.assertIsNone(store._connection._closed_invocation)

    def test_sealed_reader_phase_does_not_cover_writer_precommit(self):
        export = 'validate_sealed_reader_facts'
        core, binding, store, _ = self.fixture(census_export=export)
        guard = []
        def precommit():
            guard.append(LocalCore._call(core, 'publication_commit_export', export, 0, 1))
        write = ByteWrite('writer-sealed-probe', None, b'original')
        with binding.fenced() as fences:
            self.assertEqual(store.compare_exchange_many_inspected(
                (write,), fences, inspect=lambda reader: binding.inspect_reader(
                    reader, lambda _: precommit()), current=binding._current_observer), (0,))
        self.assertEqual(guard, [0])
        self.assertEqual(store.read(write.key), StoredBytes(0, b'original'))
        self.assertIsNone(store._connection._closed_invocation)

    def test_saved_census_proof_cannot_hide_a_same_size_mutation(self):
        def effect():
            sqlite3.Connection.execute(store._connection,
                "UPDATE actql_records SET body=X'72657669736564' WHERE namespace=? AND record_key=?",
                ('probe', 'row'))
            return 0

        for export in ('prepare_sdk_payload_input', 'produce_sdk_payload_chunk',
                       'observe_sdk_terminal', 'prepare_sdk_payload_selection',
                       'bind_sdk_payload_record'):
            with self.subTest(export=export):
                core, binding, store, _ = self.fixture(effect=effect, census_export=export)
                with self.assertRaises(LocalStorageError):
                    binding.inspect(lambda _: LocalCore._call(
                        core, 'publication_commit_export', export, 1, 1))
                self.assertTrue(core._closing)
                self.assertIsNone(binding._observed_reader)
                self.assertIsNone(store._connection._closed_invocation)

    def test_saved_chunk_census_proof_expires_at_effect_and_refuses_live_reader_export(self):
        for export, effect, expected in (
                ('produce_sdk_payload_chunk', 0, 11),
                ('produce_sdk_payload_chunk', 1, 10),
                ('validate_live_reader_facts', 0, 0)):
            with self.subTest(export=export, effect=effect):
                core, binding, store, _ = self.fixture(census_export=export)
                actual = []
                binding.inspect(lambda _: actual.append(
                    LocalCore._call(core, 'publication_commit_export', export, effect, 1)))
                self.assertEqual(actual, [expected])
                self.assertIsNone(binding._observed_reader)
                self.assertIsNone(store._connection._closed_invocation)

    def test_saved_routing_census_proof_requires_the_original_closed_export(self):
        for export in ('prepare_sdk_payload_selection', 'bind_sdk_payload_record',
                       'prepare_sdk_saved_payload'):
            for capture, effect, legacy, negotiate, expected in (
                    (True, 0, False, 1, 11), (True, 1, False, 1, 10),
                    (False, 0, False, 1, 0), (True, 0, True, 1, 0),
                    (True, 0, False, 0, 0)):
                with self.subTest(export=export, capture=capture, effect=effect,
                                  legacy=legacy, negotiate=negotiate):
                    core, binding, store, _ = self.fixture(
                        capture=capture, census_export=export, legacy_census_supplier=legacy)
                    actual = []
                    binding.inspect(lambda _: actual.append(
                        LocalCore._call(core, 'publication_commit_export', export, effect, negotiate)))
                    self.assertEqual(actual, [expected])
                    self.assertIsNone(binding._observed_reader)
                    self.assertIsNone(store._connection._closed_invocation)

    def test_saved_terminal_census_proof_stays_in_the_committed_readback(self):
        for export, effect, legacy, negotiate, expected in (
                ('observe_sdk_terminal', 0, False, 1, 11),
                ('observe_sdk_terminal', 1, False, 1, 10),
                ('observe_sdk_terminal', 0, True, 1, 0),
                ('observe_sdk_terminal', 0, False, 0, 0),
                ('produce_sdk_terminal_storage', 0, False, 1, 0),
                ('prepare_sdk_read_delivery_storage', 0, False, 1, 0),
                ('validate_sdk_read_delivery_storage', 0, False, 1, 0)):
            with self.subTest(export=export, effect=effect, legacy=legacy, negotiate=negotiate):
                core, binding, store, _ = self.fixture(census_export=export,
                                                      legacy_census_supplier=legacy)
                actual = []
                binding.inspect(lambda _: actual.append(
                    LocalCore._call(core, 'publication_commit_export', export, effect, negotiate)))
                self.assertEqual(actual, [expected])
                self.assertIsNone(binding._observed_reader)
                self.assertIsNone(store._connection._closed_invocation)

    def test_saved_codec_census_proof_expires_at_reader_stop(self):
        for stop, legacy, expected in ((0, False, 11), (1, False, 10), (1, True, 0)):
            with self.subTest(stop=stop, legacy=legacy):
                export = 'prepare_sdk_payload_selection'
                stopped = []
                def reader_stop():
                    stopped.append(True)
                    self.assertTrue(core._invocation_observation.effect_seen)
                    return 0
                core, binding, store, _ = self.fixture(
                    effect=reader_stop, effect_import='reader_stop',
                    census_export=export, legacy_census_supplier=legacy)
                actual = []
                binding.inspect(lambda _: actual.append(
                    LocalCore._call(core, 'publication_commit_export', export, stop, 1)))
                self.assertEqual(actual, [expected])
                self.assertEqual(stopped, [True] if stop and not legacy else [])
                self.assertIsNone(binding._observed_reader)
                self.assertIsNone(store._connection._closed_invocation)

    def terminal_original(self, store):
        key = store.namespaced_key('probe', 'row')
        self.assertTrue(store.reserve_capacity('publication_payload', key, 7, 1, 32, 1))
        reservation = store.read_capacity('publication_payload', key)
        self.assertIsNotNone(reservation)
        return ((ByteFence(key, 0, b'payload'), reservation),)

    def test_saved_terminal_proposal_closes_proof_before_writing(self):
        self._check_proposal_read('produce_sdk_terminal_storage')

    def test_saved_terminal_precommit_proves_only_its_fresh_same_reader(self):
        self._check_proposal_read('produce_sdk_terminal_storage', terminal_precommit=True)

    def test_wasm_body_mode_reaches_same_terminal_export_before_and_after_write(self):
        export = 'produce_sdk_terminal_storage'
        core, binding, store, _ = self.fixture(census_export=export, body_bundle=True)
        originals = self.terminal_original(store)
        writes = [ByteWrite(store.namespaced_key('terminal', str(ordinal)), None, b'staged')
                  for ordinal in range(3)]

        def read(mode):
            self.assertEqual(LocalCore._call(core, 'publication_commit_export', export, mode), 58)

        def inspect(reader, take):
            def staged(_):
                read(2)
                take()
            binding.inspect_reader(reader, staged)

        with binding.fenced() as fences:
            self.assertEqual(store.compare_exchange_projected_inspected(
                3, lambda ordinal, consume: consume(writes[ordinal]), originals, fences, inspect=inspect,
                current=binding._current_observer, before_commit=lambda: read(3),
                _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True), (0, 0, 0))
        for write in writes:
            self.assertEqual(store.read(write.key), StoredBytes(0, b'staged'))

    def test_wasm_staged_body_mode_cannot_read_before_cas(self):
        export = 'produce_sdk_terminal_storage'
        core, binding, store, _ = self.fixture(census_export=export, body_bundle=True)
        originals = self.terminal_original(store)

        def inspect(reader, _take):
            binding.inspect_reader(reader, lambda _: LocalCore._call(
                core, 'publication_commit_export', export, 3))

        with binding.fenced() as fences:
            with self.assertRaisesRegex(ValueError, 'staged delivery baseline is unavailable'):
                store.compare_exchange_projected_inspected(
                    3, lambda *_: self.fail('Mismatched read reached CAS'), originals, fences,
                    inspect=inspect, current=binding._current_observer,
                    before_commit=lambda: self.fail('Mismatched read reached precommit'),
                    _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True)
        self.assertFalse(store._connection.in_transaction)

    def test_wasm_mutation_offer_copies_original_rows_before_physical_apply(self):
        export = 'produce_sdk_terminal_storage'
        rows = ((b'probe', b'mutable', 0, b'\xffnext'),
                (b'probe', b'other', -1, b''),
                (b'metadata', b'finish', -1, b'last'))
        packet = pack('<II', len(rows), 0) + b''.join(
            pack('<IIIq', len(namespace), len(key), len(body), revision) + namespace + key + body
            for namespace, key, revision, body in rows)
        core, binding, journal, _ = self.fixture(census_export=export, mutation_packet=packet)
        store = binding._publication
        sealed = store.namespaced_key('publication_payload', 'row')
        self.assertEqual(store.compare_exchange(sealed, None, b'payload'), 0)
        self.assertTrue(store.reserve_capacity('publication_payload', 'row', 7, 1, 32, 1))
        reservation = store.read_capacity('publication_payload', 'row')
        originals = ((ByteFence(sealed, 0, b'payload'), reservation),)
        self.assertEqual(store.compare_exchange(store.namespaced_key('probe', 'mutable'), None, b'old'), 0)
        holder = _Output(core._identity, 100, 17, 1, 'publication_commit_export')
        core._loans[holder.ticket] = holder
        expected = tuple(ByteWrite(
            store.namespaced_key(namespace.decode(), key.decode()), None if revision == -1 else revision, body)
            for namespace, key, revision, body in rows)
        observed = []

        def validate():
            self.assertEqual(LocalCore._call(core, 'publication_commit_export', export, holder.handle), 0)
            receipt = core._exports['memory'].read(core._store, 4096, 4096 + 32)
            self.assertEqual(receipt, pack('<IIqqq', 3, 0, 1, 0, 0))

        def inspect(lend, reader, take):
            def prepare():
                self.assertTrue(journal._connection.in_transaction)
                self.assertIs(reader.owner, store)
                before = store._connection.total_changes
                with patch.object(core, '_call', LocalCore._call.__get__(core)):
                    group = core._capture_delivery_mutations(holder, export)
                self.assertEqual((group.writes, group.replay_key), (expected, expected[0].key))
                self.assertIsNone(core._journal_mutation_offer)
                self.assertEqual(store._connection.total_changes, before)
                observed.extend(group.writes)
                take()
            lend(reader, prepare)

        generations = binding.with_publication_store(
            lambda _, lend: store.compare_exchange_projected_inspected(
                3, lambda ordinal, consume: consume(observed[ordinal]), originals, (),
                inspect=lambda reader, take: inspect(lend, reader, take),
                current=binding._current_observer, before_commit=validate,
                _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True))
        self.assertFalse(journal._connection.in_transaction)
        self.assertEqual(generations, (1, 0, 0))
        self.assertEqual([store.read(row.key).payload for row in expected], [row.payload for row in expected])

    def test_effect_publication_lends_only_fenced_journal_points(self):
        _, binding, journal, _ = self.fixture(stamped_store=True, capture=False)
        definition = 'sha256:' + 'e' * 64
        run_key = journal.namespaced_key('client_runs', definition)
        ledger_key = journal.namespaced_key('client_effect_custody', definition)
        run_body = b'{"fixture":"' + b'r' * (96 * 1024) + b'"}'
        ledger_body = b'{"fixture":"ledger"}'
        for key, extent, generation in ((run_key, run_body, 8), (ledger_key, ledger_body, 3)):
            previous = None
            for expected in range(generation + 1):
                previous = journal.compare_exchange(key, previous, extent)
                self.assertEqual(previous, expected)

        run = ByteFence(run_key, 8, run_body)
        ledger = ByteFence(ledger_key, 3, ledger_body)

        def observe(_current, _publication):
            reader = binding._observed_reader
            self.assertIsNotNone(reader)
            self.assertIs(reader.owner, journal)
            self.assertTrue(journal._connection.in_transaction)
            # Repeated requests exceed the inspection copy allowance if the
            # same fenced row is fetched again for each request.
            for _ in range(journal._max_payload_bytes // len(run_body) + 1):
                selected = reader.query_current(reader, 1, 'client_runs', definition,
                                                binding._current_observer)
                self.assertEqual(selected, (definition, StoredBytes(8, run_body)))
                self.assertIs(selected[1].payload, run.payload)
            selected = reader.query_current(reader, 1, 'client_effect_custody', definition,
                                            binding._current_observer)
            self.assertEqual(selected, (definition, StoredBytes(3, ledger_body)))
            self.assertIs(selected[1].payload, ledger.payload)

        binding.with_publication_store(observe, effect_points=(run, ledger))
        self.assertFalse(journal._connection.in_transaction)
        with self.assertRaisesRegex(LocalStorageError, 'namespace fences changed'):
            binding.with_publication_store(
                lambda *_: self.fail('Changed external Journal bytes reached Publication'),
                effect_points=(ByteFence(run_key, 8, b'changed'), ledger))
        self.assertFalse(journal._connection.in_transaction)

    def test_start_mutation_uses_the_same_write_and_refuses_foreign_namespace(self):
        for namespace in (b'client_runs', b'probe'):
            with self.subTest(namespace=namespace):
                key, body = b'original', b'{"fixture":"successor"}'
                predecessor = b'{"fixture":"predecessor"}'
                packet = (pack('<IIIIIq', 1, 0, len(namespace), len(key), len(body), 0)
                          + namespace + key + body)
                core, binding, store, _ = self.fixture(census_export='stage_sdk_start',
                    mutation_packet=packet, mutation_family='material')
                physical = store.namespaced_key(namespace.decode(), key.decode())
                self.assertEqual(store.compare_exchange(physical, None, predecessor), 0)
                holder = _Output(core._identity, 100, 17, 1, 'material')
                core._loans[holder.ticket] = holder
                staged = []

                def inspect(reader, take):
                    def stage(current):
                        changes = store._connection.total_changes
                        with patch.object(core, '_call', LocalCore._call.__get__(core)):
                            staged.append(core.stage_sdk_start_step(holder, current))
                        self.assertIsNone(core._journal_mutation_offer)
                        self.assertEqual(store._connection.total_changes, changes)
                        take()
                    binding.inspect_reader(reader, stage)

                with binding.fenced() as fences:
                    def apply():
                        return store.compare_exchange_journal_projected_inspected(
                            1, lambda _, consume: consume(staged[0][0]), fences, inspect=inspect,
                            current=binding._current_observer, before_commit=lambda: None,
                            _guest_prewrite=True)

                    if namespace == b'client_runs':
                        self.assertEqual(apply(), (1,))
                        self.assertEqual(staged, [(ByteWrite(physical, 0, body), 0)])
                    else:
                        with self.assertRaisesRegex(ValueError, 'Invalid original Local start mutation'):
                            apply()
                        self.assertEqual(staged, [])
                expected = StoredBytes(1, body) if namespace == b'client_runs' else StoredBytes(0, predecessor)
                self.assertEqual(store.read(physical), expected)
                self.assertFalse(store._connection.in_transaction)
                self.assertIsNone(core._journal_mutation_offer)

    def test_first_delivery_does_not_stage_in_a_non_publication_store(self):
        export = 'validate_sdk_read_delivery_storage'
        core, binding, store, _ = self.fixture(census_export=export)
        originals = self.terminal_original(store)
        evidence = store.namespaced_key('client_local_read_evidence', 'original')
        writes = (ByteWrite(evidence, None, _INDEXED_EVIDENCE), *(
            ByteWrite(store.namespaced_key('delivery', str(ordinal)), None, b'staged')
            for ordinal in range(1, 7)))
        observed = []

        def observe():
            observed.append(LocalCore._call(core, 'publication_commit_export', export, 0, 1))

        def project(ordinal, consume):
            consume(writes[ordinal])

        def inspect(reader, take):
            def stage(_):
                observe()
                take()
                observe()
            binding.inspect_reader(reader, stage)

        def before_commit():
            saved = []
            binding._observed_reader.read('delivery', '6', saved.append)
            self.assertEqual(saved, [('6', StoredBytes(0, b'staged'))])
            observe()

        with binding.fenced() as fences:
            with self.assertRaisesRegex(LocalStorageError, 'Original Publication writer is unavailable'):
                store.compare_exchange_projected_inspected(
                    len(writes), project, originals, fences, inspect=inspect,
                    current=binding._current_observer, before_commit=before_commit,
                    _sdk_delivery_prewrite=True, _sdk_first_evidence=True)
        self.assertEqual(observed, [0])
        self.assertIsNone(store.read(evidence))
        self.assertIsNone(store._connection._closed_invocation)

    def test_ordinary_delivery_cas_uses_exact_dml_and_rolls_back_the_original_group(self):
        for phase in ('first', 'terminal'):
            with self.subTest(phase=phase), TemporaryDirectory() as directory, closing(
                    LocalByteStore(Path(directory) / 'journal.sqlite', ordinary=True,
                                   max_records=32, max_record_bytes=1024, max_payload_bytes=8192)) as store:
                payload = store.namespaced_key('probe', 'row')
                self.assertEqual(store.compare_exchange(payload, None, b'payload'), 0)
                self.assertEqual(store.compare_exchange('installation', None, b'original'), 0)
                fences = (ByteFence('installation', 0, b'original'),)
                originals = self.terminal_original(store)
                initial = (store.namespaced_key('client_local_read_evidence', 'original')
                           if phase == 'first' else store.namespaced_key('terminal', 'receipt'))
                count = 7 if phase == 'first' else 3
                head = store.namespaced_key('delivery', 'head')
                self.assertEqual(store.compare_exchange(head, None, b'old-head'), 0)
                writes = [ByteWrite(initial, None, _INDEXED_EVIDENCE if phase == 'first' else b'staged')]
                writes.extend(ByteWrite(store.namespaced_key('delivery', str(ordinal)),
                                        None, b'staged') for ordinal in range(1, count - 1))
                writes.append(ByteWrite(head, 1, b'changed-head'))
                trace = []
                store._connection.set_trace_callback(trace.append)

                def apply():
                    return store.compare_exchange_projected_inspected(
                        count, lambda position, consume: consume(writes[position]), originals,
                        fences, inspect=lambda _, take: take(), current=lambda: None,
                        before_commit=lambda: self.fail('Conflicting generation reached precommit'),
                        _sdk_delivery_prewrite=True, _sdk_first_evidence=phase == 'first',
                        _sdk_terminal_precommit=phase == 'terminal')
                if phase == 'first':
                    with self.assertRaisesRegex(LocalStorageError, 'Original Publication writer is unavailable'):
                        apply()
                else:
                    self.assertIsNone(apply())
                self.assertNotIn('COMMIT', trace)
                self.assertEqual(trace.count('ROLLBACK'), 1)
                self.assertEqual(any(sql.lstrip().startswith('UPDATE main.actql_records') for sql in trace),
                                 phase == 'terminal')
                prior_headers = [sql for sql in trace if 'SELECT revision, length(body)' in sql]
                self.assertEqual(len(prior_headers), int(phase == 'terminal'))
                self.assertTrue(all(store.read(write.key) is None for write in writes[:-1]))
                self.assertEqual(store.read(head), StoredBytes(0, b'old-head'))

    def test_saved_terminal_reader_pair_restarts_after_each_physical_cas(self):
        export = 'validate_saved_reader_facts'
        core, binding, store, _ = self.fixture(census_export=export)
        originals = self.terminal_original(store)
        writes = [
            ByteWrite(store.namespaced_key('terminal', str(ordinal)), None, b'staged')
            for ordinal in range(3)
        ]
        changes, readers = [], []

        def validate(effect=0):
            readers.append(binding._observed_reader)
            changes.append(store._connection.total_changes)
            self.assertEqual(LocalCore._call(
                core, 'publication_commit_export', export, effect, 1), 10 if effect else 11)

        def project(ordinal, consume):
            reader = binding._observed_reader
            self.assertIsNone(reader._delivery_read_baseline(
                'actql_publication_commit_export_produce_sdk_terminal_storage'))
            validate()
            consume(writes[ordinal])
            validate(effect=1)

        def inspect(reader, take):
            binding.inspect_reader(reader, lambda _: take())

        with binding.fenced() as fences:
            start = store._connection.total_changes
            self.assertEqual(store.compare_exchange_projected_inspected(
                3, project, originals, fences, inspect=inspect, current=binding._current_observer,
                before_commit=validate, _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True),
                (0, 0, 0))
        self.assertEqual(changes, [start + n for n in (0, 1, 1, 2, 2, 3, 3)])
        self.assertTrue(all(reader is readers[0] for reader in readers))
        self.assertIsNone(readers[0]._delivery_read_baseline(
            'actql_publication_commit_export_validate_saved_reader_facts'))
        self.assertIsNone(store._connection._closed_invocation)

    def test_saved_terminal_reader_pair_refuses_cas_from_its_effect(self):
        callbacks = []
        key = 'terminal-row'
        write = ByteWrite(key, None, b'staged')

        def effect():
            callbacks[0](write)
            return 0

        export = 'validate_saved_reader_facts'
        core, binding, store, _ = self.fixture(census_export=export, effect=effect)
        originals = self.terminal_original(store)

        def project(_, consume):
            callbacks.append(consume)
            LocalCore._call(core, 'publication_commit_export', export, 1, 1)

        def inspect(reader, take):
            binding.inspect_reader(reader, lambda _: take())

        with binding.fenced() as fences:
            changes = store._connection.total_changes
            with self.assertRaisesRegex(LocalStorageError, 'Terminal writes require'):
                store.compare_exchange_projected_inspected(
                    3, project, originals, fences, inspect=inspect, current=binding._current_observer,
                    before_commit=lambda: None, _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True)
        self.assertEqual(len(callbacks), 1)
        self.assertEqual(store._connection.total_changes, changes)
        self.assertIsNone(store.read(key))
        self.assertIsNone(store._connection._closed_invocation)

    def test_saved_terminal_precommit_refuses_same_size_mutation_and_rolls_back(self):
        def effect():
            sqlite3.Connection.execute(store._connection,
                "UPDATE actql_records SET body=X'72657669736564' WHERE namespace=? AND record_key=?",
                ('probe', 'row'))
            return 0

        export = 'produce_sdk_terminal_storage'
        core, binding, store, _ = self.fixture(census_export=export, effect=effect)
        originals = self.terminal_original(store)
        writes = [
            ByteWrite(store.namespaced_key('terminal', str(ordinal)), None, b'staged')
            for ordinal in range(3)
        ]
        entered = []

        def inspect(reader, take):
            def produce(_):
                self.assertEqual(LocalCore._call(
                    core, 'publication_commit_export', export, 0, 1), 11)
                take()
            binding.inspect_reader(reader, produce)

        def before_commit():
            entered.append(store._connection.total_changes)
            LocalCore._call(core, 'publication_commit_export', export, 1, 1)

        with binding.fenced() as fences:
            changes = store._connection.total_changes
            with self.assertRaises(LocalStorageError):
                store.compare_exchange_projected_inspected(
                    3, lambda ordinal, consume: consume(writes[ordinal]),
                    originals, fences, inspect=inspect, current=binding._current_observer,
                    before_commit=before_commit, _sdk_delivery_prewrite=True,
                    _sdk_terminal_precommit=True)
        self.assertEqual(entered, [changes + 3])
        self.assertEqual(store._connection.total_changes, changes + 4)
        self.assertFalse(store._connection.in_transaction)
        self.assertIsNone(store._connection._closed_invocation)
        self.assertEqual(store.read(store.namespaced_key('probe', 'row')), StoredBytes(0, b'payload'))
        self.assertTrue(all(store.read(write.key) is None for write in writes))

    def test_saved_first_delivery_proof_closes_before_writing(self):
        for export in ('prepare_sdk_read_delivery_storage',):
            with self.subTest(export=export):
                self._check_proposal_read(export)

    def _check_proposal_read(self, export, *, terminal_precommit=False):
        cases = [(True, 0, False, [11, 11 if terminal_precommit else 0]),
                 (False, 0, False, [0, 0]),
                 (True, 1, False, [10, 10 if terminal_precommit else 0]),
                 (True, 0, True, [0, 0])]
        for enabled, effect, legacy, expected in cases:
            with self.subTest(enabled=enabled, effect=effect, legacy=legacy):
                core, binding, store, _ = self.fixture(
                    census_export=export, legacy_census_supplier=legacy)
                originals = self.terminal_original(store)
                observed, readers, epochs, changes_at_export = [], [], [], []
                key = store.namespaced_key('probe', 'z-inserted')
                write = ByteWrite(key, None, b'new-original')
                writes = [write]
                if terminal_precommit:
                    writes.extend(ByteWrite(store.namespaced_key('probe', f'terminal{ordinal}'),
                                            None, b'new-original') for ordinal in (1, 2))
                def observe():
                    readers.append(binding._observed_reader)
                    epochs.append(store._connection._transaction_epoch)
                    changes_at_export.append(store._connection.total_changes)
                    observed.append(LocalCore._call(core, 'publication_commit_export', export, effect, 1))
                def inspect(reader, take):
                    def prepare(_):
                        observe()
                        take()
                    binding.inspect_reader(reader, prepare)
                def stage(ordinal, consume):
                    consume(writes[ordinal])
                def before_commit():
                    rows = []
                    binding._observed_reader.read('probe', 'z-inserted', rows.append)
                    self.assertEqual(rows, [('z-inserted', StoredBytes(0, write.payload))])
                    observe()
                with binding.fenced() as fences:
                    changes = store._connection.total_changes
                    options = {'_sdk_terminal_precommit': enabled} if terminal_precommit else {}
                    self.assertEqual(store.compare_exchange_projected_inspected(
                        len(writes), stage, originals, fences, inspect=inspect,
                        current=binding._current_observer, before_commit=before_commit,
                        _sdk_delivery_prewrite=enabled, **options), (0,) * len(writes))
                self.assertTrue(all(reader is readers[0] for reader in readers))
                self.assertEqual(epochs, [epochs[0]] * len(observed))
                self.assertEqual(observed, expected)
                if terminal_precommit:
                    self.assertEqual(changes_at_export, [changes, changes + 3])
                    if enabled:
                        self.assertIsNone(readers[0]._delivery_read_baseline(
                            'actql_publication_commit_export_produce_sdk_terminal_storage'))
                self.assertEqual(store._connection.total_changes, changes + len(writes))
                self.assertEqual(store.read(key), StoredBytes(0, write.payload))
                self.assertIsNone(store._connection._closed_invocation)

    def test_saved_terminal_proposal_cannot_write_during_original_wasm_callback(self):
        self._reject_write_during_proposal('produce_sdk_terminal_storage')

    def test_saved_first_delivery_cannot_write_during_original_wasm_callback(self):
        for export in ('prepare_sdk_read_delivery_storage',):
            with self.subTest(export=export):
                self._reject_write_during_proposal(export)

    def test_first_delivery_does_not_swallow_prewrite_reentry_refusal(self):
        consumers, failures = [], []
        def effect():
            try:
                consumers[0]()
            except LocalStorageError as failure:
                failures.append(failure)
            return 0
        export = 'prepare_sdk_read_delivery_storage'
        core, binding, store, _ = self.fixture(census_export=export, effect=effect)
        originals = self.terminal_original(store)
        write = ByteWrite(store.namespaced_key('probe', 'do-not-insert'), None, b'bytes')
        def project(_, consume):
            consume(write)
        def inspect(reader, take):
            consumers.append(take)
            def prepare(_):
                LocalCore._call(core, 'publication_commit_export', export, 1, 1)
            binding.inspect_reader(reader, prepare)
        with binding.fenced() as fences:
            changes = store._connection.total_changes
            with self.assertRaisesRegex(ValueError, 'Foreign or reentrant closed Local observation'):
                store.compare_exchange_projected_inspected(
                    1, project, originals, fences, inspect=inspect,
                    current=binding._current_observer, before_commit=lambda: None,
                    _sdk_delivery_prewrite=True)
        self.assertEqual(len(failures), 1)
        self.assertRegex(str(failures[0]), 'prewrite invocation')
        self.assertEqual(store._connection.total_changes, changes)
        self.assertIsNone(store.read(write.key))
        self.assertIsNone(store._connection._closed_invocation)

    def _reject_write_during_proposal(self, export):
        consumers = []
        def effect():
            consumers[0]()
            return 0
        core, binding, store, _ = self.fixture(census_export=export, effect=effect)
        originals = self.terminal_original(store)
        key = store.namespaced_key('probe', 'do-not-insert')
        def inspect(reader, take):
            consumers.append(take)
            binding.inspect_reader(reader, lambda _: LocalCore._call(
                core, 'publication_commit_export', export, 1, 1))
        with binding.fenced() as fences:
            changes = store._connection.total_changes
            with self.assertRaisesRegex(LocalStorageError, 'prewrite invocation'):
                store.compare_exchange_projected_inspected(
                    1, lambda _, consume: consume(ByteWrite(key, None, b'bytes')), originals, fences,
                    inspect=inspect, current=binding._current_observer,
                    before_commit=lambda: None, _sdk_delivery_prewrite=True)
        self.assertEqual(store._connection.total_changes, changes)
        self.assertIsNone(store.read(key))
        self.assertIsNone(store._connection._closed_invocation)

    def test_many_current_imports_reuse_only_inside_same_real_export(self):
        core, binding, store, _ = self.fixture()
        original = _SQLiteByteDatabase._snapshot_identity
        snapshots, spans, counts = [], [], []
        def snapshot(database):
            snapshots.append(database)
            return original(database)
        def consume(_):
            for count in (1, 40):
                before = len(snapshots)
                self.assertEqual(core._call('probe', 'run', count, 0, 0), 7)
                counts.append(len(snapshots) - before)
                self.assertIsNone(store._connection._closed_invocation)
                self.assertIsNone(core._invocation_observation)
        original_check = _InvocationObservation.check
        def check(span, *, physical=False):
            if physical:
                spans.append(span)
                self.assertIsNotNone(span.wasm_export)
            return original_check(span, physical=physical)
        with patch.object(_SQLiteByteDatabase, '_snapshot_identity', snapshot), \
                patch.object(_InvocationObservation, 'check', check):
            binding.inspect(consume)
        self.assertGreater(counts[0], 0)
        self.assertEqual(counts[0], counts[1])
        self.assertEqual(len(spans), 4)  # Entry and return for each original call.
        self.assertIsNot(spans[0], spans[2])
        self.assertTrue(all(not span.active and span.wasm_export is None for span in spans))

    def test_query_rows_and_eof_remain_real_without_per_query_schema_pragmas(self):
        core, binding, _, _ = self.fixture()
        original_snapshot, original_scan = _SQLiteByteDatabase._snapshot_identity, _SQLiteByteDatabase.scan_range
        snapshots, rows, counts = [], [], []
        def snapshot(database):
            snapshots.append(database)
            return original_snapshot(database)
        def scan(database, lower, upper, limit, **kwargs):
            row = original_scan(database, lower, upper, limit, **kwargs)
            if lower.startswith('namespace:5:probe:'):
                rows.append(row)
            return row
        def consume(_):
            for count in (1, 12):
                before = len(snapshots)
                self.assertEqual(core._call('probe', 'run', count, 1, 0), 7)
                counts.append(len(snapshots) - before)
        with patch.object(_SQLiteByteDatabase, '_snapshot_identity', snapshot), \
                patch.object(_SQLiteByteDatabase, 'scan_range', scan):
            binding.inspect(consume)
        self.assertEqual(counts[0], counts[1])
        self.assertEqual(len(rows), 26)
        self.assertEqual(sum(row is None for row in rows), 13)
        self.assertTrue(all(row[2] == b'payload' for row in rows if row is not None))

    def test_adoption_comparison_reuses_complete_original_metadata(self):
        _, binding, store, _ = self.fixture()
        store._ordinary = True
        store._physical._ordinary_catalog = True
        comparisons = []
        original = _SQLiteByteDatabase.exact_ordered_inventory

        def compare(database, start, end, expected, last_limit):
            comparisons.append(start)
            return original(database, start, end, expected, last_limit)

        def current():
            return None

        def use_adoption(reader):
            reader.check_inventory(
                reader, 'client_local_adoption',
                (('adoption', binding._fences[0].payload),), current)

        with patch.object(_SQLiteByteDatabase, 'exact_ordered_inventory', compare):
            store.inspect_namespaces(binding._fences, current=current, inspect=use_adoption)
            self.assertEqual(comparisons, [])
            extra = store.namespaced_key('client_local_adoption', 'extra')
            store.compare_exchange(extra, None, b'unrelated')
            with self.assertRaisesRegex(LocalStorageError, 'membership'):
                store.inspect_namespaces(binding._fences, current=current, inspect=use_adoption)
        self.assertEqual(len(comparisons), 1)
        self.assertFalse(store._connection.in_transaction)

    def test_installed_read_keeps_one_fence_until_a_physical_effect(self):
        core, binding, store, _ = self.fixture()
        # Use the exact owned SQLite table and the admitted Wasmtime callable.
        # The fixture narrows the physical ports, not the fence query.
        store._ordinary = True
        store._physical._ordinary_catalog = True
        observations = []
        inspect_originals = _SQLiteByteDatabase.observe_installation_fences

        def observe(database, expected, max_bytes, adoption, settings, settings_count):
            span = core._invocation_observation
            if span is not None and span.checking_physical:
                observations.append(span.effect_seen)
            return inspect_originals(database, expected, max_bytes, adoption,
                                     settings, settings_count)

        with patch.object(_SQLiteByteDatabase, 'observe_installation_fences',
                          autospec=True, side_effect=observe):
            self.assertEqual(self.run_export(core, binding, count=3, rows=1), [7])
            self.assertEqual(observations, [])
            self.assertEqual(self.run_export(core, binding, count=3, rows=1, effect=1), [7])
        self.assertTrue(observations)
        self.assertTrue(all(observations))
        self.assertIsNone(store._connection._closed_invocation)

    def test_unknown_effect_has_full_before_after_and_inside_callback_fences(self):
        events, observed, held = [], [], []
        def effect():
            core, binding, _, _ = held[0]
            span = core._invocation_observation
            self.assertTrue(span.suspended)
            self.assertFalse(span._reuse_sql_snapshot())
            before = len(events)
            binding._observed_reader.current()
            observed.append(len(events) - before)
            return 0
        held.append(self.fixture(effect=effect))
        core, binding, _, _ = held[0]
        original_snapshot, original_check = _SQLiteByteDatabase._snapshot_identity, _InvocationObservation.check
        physical = []
        def snapshot(database):
            events.append(database)
            return original_snapshot(database)
        def counted(span, **kwargs):
            before = len(events)
            result = original_check(span, **kwargs)
            if kwargs.get('physical'):
                self.assertGreater(len(events), before)
                physical.append(span)
            return result
        with patch.object(_SQLiteByteDatabase, '_snapshot_identity', snapshot), \
                patch.object(_InvocationObservation, 'check', counted):
            self.assertEqual(self.run_export(core, binding, effect=1), [7])
        self.assertEqual(len(physical), 4)
        self.assertEqual(len(observed), 1)
        self.assertGreater(observed[0], 0)

    def test_effect_mutations_refuse_and_release_only_transient_observation(self):
        for kind in ('row', 'main', 'temp', 'transaction'):
            with self.subTest(kind=kind):
                held = []
                def effect():
                    core, _, store, _ = held[0]
                    connection = store._connection
                    if kind == 'row':
                        connection.execute("INSERT INTO actql_records VALUES ('', 'unexpected', 0, X'01')")
                    elif kind in ('main', 'temp'):
                        connection.execute(f'CREATE {"TEMP " if kind == "temp" else ""}TABLE unexpected(value)')
                    else:
                        store._physical.finish_read()
                        store._physical.begin_read()
                    return 0
                held.append(self.fixture(effect=effect))
                core, binding, store, _ = held[0]
                original = binding._current
                with self.assertRaises((LocalStorageError, RuntimeError, ValueError)):
                    self.run_export(core, binding, effect=1)
                self.assertTrue(core._closing)
                self.assertIs(core._loans[original.ticket], original)
                self.assertIsNone(core._invocation_observation)
                self.assertIsNone(store._connection._closed_invocation)
                self.assertIsNone(core._journal_callbacks(original.ticket).reader)

    def test_file_mutation_still_blocks_effect_and_return(self):
        for effect in (0, 1):
            with self.subTest(effect=effect):
                effects, changed = [], []
                core, binding, _, path = self.fixture(effect=lambda: effects.append(True) or 0)
                original = _SQLiteByteDatabase.scan_range
                def scan(database, lower, upper, limit, **kwargs):
                    if lower.startswith('namespace:5:probe:') and not changed:
                        changed.append(True)
                        (path / 'source' / binding._account.name).write_bytes(b'changed')
                    return original(database, lower, upper, limit, **kwargs)
                with patch.object(_SQLiteByteDatabase, 'scan_range', scan):
                    with self.assertRaises(LocalFileError):
                        self.run_export(core, binding, rows=1, effect=effect)
                self.assertEqual(changed, [True])
                self.assertFalse(effects)
                self.assertTrue(core._closing)

    def test_original_cumulative_query_limit_still_refuses(self):
        core, binding, store, _ = self.fixture()
        store._max_inspection_queries = 24
        with self.assertRaisesRegex(LocalStorageError, 'inspection capacity'):
            self.run_export(core, binding, count=40, rows=1)
        self.assertTrue(core._closing)
        self.assertIsNone(store._connection._closed_invocation)


if __name__ == '__main__':
    unittest.main()
