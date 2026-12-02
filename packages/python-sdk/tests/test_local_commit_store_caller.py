"""Real Python facade/SQLite wiring with mock Core; actual Wasm is unverified."""
import asyncio
import copy
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from struct import pack
from threading import RLock
import unittest

from actql_sdk._local_commit_projection import OriginalCommitProjection
from actql_sdk._local_core import LocalCore, LocalCoreError, _Output
from actql_sdk._local_storage import (
    ByteFence, CapacityReservation, LocalByteStore, StoredBytes,
)
from local_abi_declaration_fixture import original_byte_fixture_port


class OriginalCommitStoreCallerTests(unittest.TestCase):
    def bridge(self):
        core = LocalCore.__new__(LocalCore)
        core._identity = object()
        core._lock = RLock()
        core._closing = False
        core._inputs = {}
        core._released = set()
        core._next_ticket = 8
        parent = _Output(core._identity, 7, 23, 1048576, 'publication')
        publisher = _Output(core._identity, 6, 17, 8192, 'publisher')
        core._loans = {7: parent, 6: publisher}
        calls, handles, outputs, limits = [], {}, {}, {}
        identities = {0: b'sha256:' + b'a' * 64,
                      1: b'sha256:' + b'b' * 64,
                      7: b'sha256:' + b'c' * 64}
        wires = {0: b'{"e\xcc\x81/~\xf0\x9f\x98\x80":null,"n":1}\r\n',
                 1: b'original-invocation', 7: b'original-index-body'}
        key = b'd' * 64
        state = {'cleanup': True, 'produce': 0, 'publisher': 0, 'count': 14,
                 'reserve_fail_at': None, 'identity_override': None, 'extent_override': None, 'close_calls': [], 'results': 1,
                 'measure': 0, 'window_rows': 1,
                 'schema_identity': b'sha256:1397f3486d94d87d6affa84e5258a36a23def0f068df837fa8aa746839d2c513',
                 'schema_wire': b'{"id":{"nullable":false,"type":"number"}}'}

        def call(family, name, *args):
            calls.append((family, name, args))
            if family == 'publisher':
                self.assertEqual((name, args), ('authorize', (17, 31, 1, 23)))
                return state['publisher']
            if family == 'buffer':
                self.assertEqual(name, 'byte')
                return outputs[args[0]][args[1]]
            self.assertEqual(family, 'publication_commit_export')
            if name == 'count':
                self.assertEqual(args, (23, 31))
                return state['count']
            if name == 'result_count':
                return state['results']
            if name in ('reserve', 'reserve_bounded'):
                self.assertEqual(args[0], 23)
                maximum, physical = ((1048576, args[2]) if name == 'reserve' else args[2:])
                self.assertGreaterEqual(physical, 2 * maximum)
                self.assertTrue(type(maximum) is int and 1 <= maximum <= 1048704)
                self.assertLessEqual(len(handles), 1)
                if args[1] == state['reserve_fail_at']:
                    return -4
                handle = 200 + args[1]
                handles[handle] = args[1]
                limits[handle] = maximum
                return handle
            if name == 'produce_index_key':
                outputs[args[0]] = key
                return 0
            if name == 'produce_storage_window':
                owner, handle, configuration, ordinal = args
                self.assertEqual((owner, configuration), (23, 31))
                if handle and state['produce']:
                    return state['produce']
                if not handle and state['measure']:
                    return state['measure']
                if ordinal in identities:
                    rows = [(0, state['identity_override'] if state['identity_override'] is not None else identities[ordinal],
                             wires[ordinal])]
                    for future in range(ordinal + 1, ordinal + state['window_rows']):
                        if future not in identities:
                            break
                        rows.append((0, identities[future], wires[future]))
                elif state['count'] <= ordinal < state['count'] + state['results']:
                    rows = [(1, state['schema_identity'], state['schema_wire'])]
                elif ordinal == state['count'] + state['results']:
                    rows = [(2, key, identities[7])]
                else:
                    return -32
                fields = []
                for role, address, wire in rows:
                    extent = len(wire) if state['extent_override'] is None else int(state['extent_override'])
                    fields.append(pack('<III', role, len(address), extent) + address + wire)
                packet = pack('<II', ordinal, len(rows)) + b''.join(fields)
                if not handle:
                    return len(packet)
                self.assertEqual(limits[handle], len(packet))
                outputs[handle] = packet
                return 0
            if name == 'length':
                return len(outputs[args[0]])
            if name == 'close':
                handle = args[0]
                state['close_calls'].append(handle)
                if core._cleanup(handles[handle]) != 0:
                    return -9
                del handles[handle]
                outputs.pop(handle, None)
                return 0
            self.fail(f'Unexpected Core operation: {name}')

        core._call = original_byte_fixture_port(call)
        caller = OriginalCommitProjection(core, parent, 31, cleanup=lambda: state['cleanup'])
        return core, parent, publisher, caller, calls, state, identities, wires, key

    def test_contract_schema_and_index_rows_preserve_the_original_bytes(self):
        core, parent, _, projection, calls, state, identities, wires, key = self.bridge()
        seen = []
        def receive(writes):
            self.assertEqual(len(projection.pending_outputs), 1)
            output, = projection.pending_outputs
            self.assertIs(core._loans[output.ticket], output)
            write, = writes
            self.assertIsNone(write.expected_generation)
            seen.append((write.key, write.payload))

        for ordinal in (0, 14, 15):
            projection.project_storage_window(ordinal, receive)
        self.assertEqual(seen, [
            ('namespace:20:publication_contract:' + identities[0].decode(), wires[0]),
            ('namespace:13:result_schema:' + state['schema_identity'].decode(), state['schema_wire']),
            ('namespace:12:public_index:' + key.decode(), identities[7]),
        ])
        self.assertEqual(projection.pending_outputs, ())
        self.assertIs(core._loans[7], parent)
        self.assertEqual(sum(n == 'reserve_bounded' for _, n, _ in calls), 3)

    def test_full_body_fits_separate_framing_and_short_wire_is_rejected(self):
        _, _, _, projection, _, state, _, wires, _ = self.bridge()
        wires[0] = b'x' * 1048576
        def receive(writes):
            write, = writes
            self.assertEqual(write.payload, wires[0])
            output, = projection.pending_outputs
            self.assertEqual(output.limit, 1048667)
        projection.project_storage_window(0, receive)
        self.assertEqual(projection.pending_outputs, ())
        state['extent_override'] = str(len(wires[0]) - 1).encode('ascii')
        with self.assertRaises(LocalCoreError):
            projection.project_storage_window(0, lambda _: self.fail('Invalid extent reached SQLite'))
        self.assertEqual(len(projection.pending_outputs), 1)
        self.assertTrue(projection.close())

    def test_two_contracts_share_one_window_without_rewriting_content(self):
        _, _, _, projection, calls, state, identities, wires, _ = self.bridge()
        state['window_rows'] = 2
        delivered = []
        def receive(rows):
            self.assertEqual(len(projection.pending_outputs), 1)
            delivered.extend((row.key, row.payload) for row in rows)
        projection.project_storage_window(0, receive)
        self.assertEqual(delivered, [
            ('namespace:20:publication_contract:' + identities[i].decode(), wires[i])
            for i in (0, 1)])
        self.assertEqual(sum(n == 'reserve_bounded' for _, n, _ in calls), 1)

    def test_unavailable_ordinal_refuses_before_the_first_loan(self):
        _, _, _, projection, calls, _, _, _, _ = self.bridge()
        with self.assertRaises(LocalCoreError) as issue:
            projection.project_storage_window(6, lambda _: self.fail('Unavailable material reached SQLite'))
        self.assertEqual(issue.exception.code, -32)
        self.assertEqual(projection.pending_outputs, ())
        self.assertFalse(any(n.startswith('reserve') for _, n, _ in calls))

    def test_copy_foreign_parent_wrong_family_and_configuration_refuse_before_io(self):
        core, parent, _, caller, calls, _, _, _, _ = self.bridge()
        foreign, _, _, _, _, _, _, _, _ = self.bridge()
        before = len(calls)
        for action in (
            lambda: OriginalCommitProjection(core, copy.copy(parent), 31, cleanup=lambda: True),
            lambda: OriginalCommitProjection(foreign, parent, 31, cleanup=lambda: True),
            lambda: OriginalCommitProjection(core, core._loans[6], 31, cleanup=lambda: True),
            lambda: OriginalCommitProjection(core, parent, True, cleanup=lambda: True),
            lambda: OriginalCommitProjection(core, parent, 0, cleanup=lambda: True),
        ):
            with self.assertRaises(ValueError):
                action()
        self.assertEqual(len(calls), before)
        self.assertEqual(caller.pending_outputs, ())

    def test_invalid_ordinal_and_consumer_controls_refuse_before_io(self):
        _, _, _, caller, calls, _, _, _, _ = self.bridge()
        before = len(calls)
        for action in (
            lambda: caller.project_storage_window(True, lambda _: None),
            lambda: caller.project_storage_window(-1, lambda _: None),
            lambda: caller.project_storage_window(2**31, lambda _: None),
            lambda: caller.project_storage_window(0, None),
        ):
            with self.assertRaises(ValueError):
                action()
        self.assertEqual(len(calls), before)

    def test_original_count_and_refusal_never_become_empty_success(self):
        _, _, _, caller, _, state, _, _, _ = self.bridge()
        self.assertEqual(caller.count(), 14)
        for count in (-32, -4, 7, True):
            state['count'] = count
            with self.assertRaises(LocalCoreError):
                caller.count()
        self.assertEqual(caller.pending_outputs, ())

    def test_current_production_refusal_keeps_original_loan_without_replacement(self):
        core, parent, _, caller, calls, state, _, _, _ = self.bridge()
        state['produce'] = -32
        with self.assertRaises(LocalCoreError) as issue:
            caller.project_storage_window(0, lambda _: self.fail('Refused production'))
        self.assertEqual(issue.exception.code, -32)
        pending = caller.pending_outputs
        self.assertEqual(len(pending), 1)
        before = len(calls)
        with self.assertRaises(RuntimeError):
            caller.project_storage_window(0, lambda _: None)
        self.assertEqual(len(calls), before)
        self.assertIs(core._loans[pending[0].ticket], pending[0])
        self.assertTrue(caller.close())
        self.assertIs(core._loans[7], parent)

    def test_reservation_refusal_preserves_parent_without_creating_a_child(self):
        core, parent, _, caller, calls, state, _, _, _ = self.bridge()
        state['reserve_fail_at'] = 8
        with self.assertRaises(LocalCoreError) as issue:
            caller.project_storage_window(0, lambda _: self.fail('Reserve refusal reached SQLite'))
        self.assertEqual(issue.exception.code, -4)
        self.assertEqual(caller.pending_outputs, ())
        self.assertNotIn(8, core._inputs)
        self.assertIs(core._loans[7], parent)
        self.assertEqual(sum(n == 'reserve_bounded' for _, n, _ in calls), 1)

    def test_consumer_error_and_cancel_propagate_with_original_loan_retained(self):
        for error in (OSError('Physical consumer failed'), asyncio.CancelledError()):
            with self.subTest(error=type(error)):
                core, parent, _, caller, calls, state, _, _, _ = self.bridge()

                def consume(_):
                    raise error

                with self.assertRaises(type(error)):
                    caller.project_storage_window(0, consume)
                pending = caller.pending_outputs
                self.assertEqual(len(pending), 1)
                self.assertEqual(state['close_calls'], [])
                self.assertTrue(all(core._loans[v.ticket] is v for v in pending))
                with self.assertRaises(RuntimeError):
                    caller.count()
                # The Host has finished/discarded the failed consumer before cleanup.
                error.__traceback__ = None
                self.assertTrue(caller.close())
                self.assertIs(core._loans[7], parent)
                self.assertFalse(any(f in ('run', 'source', 'task', 'model', 'effect')
                                     for f, _, _ in calls))

    def test_cleanup_failure_retries_original_loan_without_source_or_projection_replay(self):
        core, parent, _, caller, calls, state, _, _, _ = self.bridge()
        state['cleanup'] = False
        with self.assertRaises(LocalCoreError) as issue:
            caller.project_storage_window(0, lambda _: None)
        self.assertEqual(issue.exception.code, -9)
        pending = caller.pending_outputs
        self.assertEqual(len(pending), 1)
        original_handles = {v.handle for v in pending}
        before = len(calls)
        self.assertFalse(caller.close())
        self.assertEqual(set(v.handle for v in caller.pending_outputs), original_handles)
        state['cleanup'] = True
        self.assertTrue(caller.close())
        self.assertTrue(all(c[1] == 'close' and c[2][0] in original_handles for c in calls[before:]))
        self.assertTrue(caller.close())
        self.assertIs(core._loans[7], parent)
        with self.assertRaises(RuntimeError):
            caller.project_storage_window(0, lambda _: None)

    def test_malformed_identity_and_out_of_range_original_refuse_without_consumption(self):
        for malformed in (b'', b'x' * 71, b'sha256:' + b'g' * 64,
                          b'sha256:' + b'\xff' * 64):
            with self.subTest(malformed=malformed):
                _, _, _, caller, _, state, _, _, _ = self.bridge()
                state['identity_override'] = malformed
                with self.assertRaises(LocalCoreError) as issue:
                    caller.project_storage_window(0, lambda _: self.fail('Malformed address'))
                self.assertEqual(issue.exception.code, -33)
                self.assertEqual(len(caller.pending_outputs), 1)
                self.assertTrue(caller.close())
        _, _, _, caller, _, _, _, _, _ = self.bridge()
        with self.assertRaises(LocalCoreError) as issue:
            caller.project_storage_window(16, lambda _: self.fail('Missing original ordinal'))
        self.assertEqual(issue.exception.code, -32)
        self.assertTrue(caller.close())

    def test_close_while_consumer_is_live_refuses_and_retains_loan(self):
        _, _, _, caller, _, _, _, _, _ = self.bridge()
        with self.assertRaises(RuntimeError):
            caller.project_storage_window(0, lambda _: caller.close())
        self.assertEqual(len(caller.pending_outputs), 1)
        self.assertTrue(caller.close())

    def test_truthy_or_false_consumer_result_never_retires_a_successful_loan(self):
        for result in (True, False, 0, b'accepted'):
            with self.subTest(result=result):
                _, _, _, caller, _, state, _, _, _ = self.bridge()
                with self.assertRaises(ValueError):
                    caller.project_storage_window(0, lambda _: result)
                self.assertEqual(len(caller.pending_outputs), 1)
                self.assertEqual(state['close_calls'], [])
                self.assertTrue(caller.close())

    def test_serialized_scope_holds_core_before_store_lock_for_other_threads(self):
        core, _, _, caller, _, _, _, _, _ = self.bridge()

        def acquire():
            acquired = core._lock.acquire(blocking=False)
            if acquired:
                core._lock.release()
            return acquired

        with ThreadPoolExecutor(max_workers=1) as pool:
            with caller.serialized():
                self.assertFalse(pool.submit(acquire).result(timeout=5))
            self.assertTrue(pool.submit(acquire).result(timeout=5))

    def test_current_publisher_uses_original_port_stage_and_parent_not_bool(self):
        core, parent, publisher, caller, calls, state, _, _, _ = self.bridge()
        caller.authorize_commit(publisher)
        self.assertEqual(calls[-1], ('publisher', 'authorize', (17, 31, 1, 23)))
        for code in (-35, -36, -32):
            state['publisher'] = code
            with self.assertRaises(LocalCoreError) as issue:
                caller.authorize_commit(publisher)
            self.assertEqual(issue.exception.code, code)
        before = len(calls)
        for value in (True, parent, copy.copy(publisher)):
            with self.assertRaises(ValueError):
                caller.authorize_commit(value)
        self.assertEqual(len(calls), before)
        self.assertIs(core._loans[6], publisher)

    def test_schema_and_index_attempts_hold_the_same_loan_during_refusal(self):
        for ordinal in (14, 15):
            with self.subTest(ordinal=ordinal):
                core, parent, _, projection, _, state, _, _, _ = self.bridge()
                state['produce'] = -32
                with self.assertRaises(LocalCoreError) as issue:
                    projection.project_storage_window(ordinal, lambda _: self.fail('Refused window reached SQLite'))
                self.assertEqual(issue.exception.code, -32)
                output, = projection.pending_outputs
                self.assertIs(core._loans[output.ticket], output)
                self.assertTrue(projection.close())
                self.assertIs(core._loans[parent.ticket], parent)


if __name__ == '__main__':
    unittest.main()
