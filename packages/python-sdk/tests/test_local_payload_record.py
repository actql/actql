"""Private physical Intent loans; every record decision stays in Core."""
import copy
from threading import RLock
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from actql_sdk._local_core import (
    LocalCore, LocalCoreError, _Input, _Output,
    _PAYLOAD_RECORD_WIRE_LIMIT, _SAVED_PAYLOAD_DESCRIPTOR_WIRE_LIMIT, _SAVED_RESULT_OUTPUT_BYTES,
)
from local_abi_declaration_fixture import original_byte_fixture_port, saved_descriptor_fixture


class PayloadRecordCustodyTests(unittest.TestCase):
    def bridge(self):
        core = LocalCore.__new__(LocalCore)
        core._identity = object()
        core._lock = RLock()
        core._closing = False
        core._inputs = {}
        core._released = set()
        core._pending_saved_descriptors = {}
        core._next_ticket = 8
        request = _Output(core._identity, 7, 23, 65536, 'payload_request')
        observation = _Input(core._identity, 1, 11, 300)
        core._loans = {7: request, 1: observation}
        state = {'reserve': 29, 'produce': 0, 'validate': 0, 'begin': 0,
                 'confirm': 0, 'close': -9, 'cleanup_ready': False}
        wire = b'{"revision":"0","state":"intent","original":"e\xcc\x81/~"}'
        limit = _PAYLOAD_RECORD_WIRE_LIMIT
        calls = []

        def call(family, name, *args):
            calls.append((family, name, args))
            if family == 'buffer':
                self.assertEqual(name, 'byte')
                return wire[args[1]]
            self.assertEqual(family, 'payload_record')
            if name == 'reserve':
                self.assertEqual(args[:2], (23, 8))
                self.assertGreaterEqual(args[2], 2 * limit)
            if name == 'length':
                return state.get('length', len(wire))
            if name == 'close' and state['close'] == 0:
                return 0 if core._cleanup(8) == 0 else -9
            return state[name]

        core._call = original_byte_fixture_port(call)
        return core, request, observation, calls, state, wire

    def test_original_request_current_context_and_physical_input_are_forwarded(self):
        core, request, observation, calls, _, wire = self.bridge()
        record = core.reserve_payload_record(request, cleanup=lambda: True)
        core.produce_payload_record(record, 31)
        self.assertEqual(core.read_payload_record(record, 37), wire)
        core.begin_payload_record(record, 41)
        core.confirm_payload_record(record, observation, 43)
        self.assertIn(('payload_record', 'confirm', (29, 11, 43)), calls)
        self.assertFalse(any(f in ('run', 'source', 'task', 'publication') for f, _, _ in calls))

    def test_cached_bytes_still_recheck_current_authority(self):
        core, request, _, calls, state, wire = self.bridge()
        record = core.reserve_payload_record(request, cleanup=lambda: True)
        self.assertEqual(core.read_payload_record(record, 31), wire)
        copies = sum(f == 'buffer' for f, _, _ in calls)
        self.assertIs(core.read_payload_record(record, 37), core._inputs[8].payload)
        self.assertEqual(sum(f == 'buffer' for f, _, _ in calls), copies)
        state['validate'] = -32
        with self.assertRaises(LocalCoreError):
            core.read_payload_record(record, 41)
        self.assertEqual(sum(f == 'buffer' for f, _, _ in calls), copies)

    def test_repeated_begin_and_bad_observation_are_not_physical_write_permission(self):
        core, request, observation, calls, state, _ = self.bridge()
        record = core.reserve_payload_record(request, cleanup=lambda: True)
        core.begin_payload_record(record, 31)
        state['begin'] = -33
        with self.assertRaises(LocalCoreError):
            core.begin_payload_record(record, 31)
        state['confirm'] = -32
        with self.assertRaises(LocalCoreError):
            core.confirm_payload_record(record, observation, 31)
        self.assertIs(core._loans[8], record)
        self.assertEqual(sum(name == 'reserve' for _, name, _ in calls), 1)

    def test_copies_foreign_family_and_invalid_controls_fail_before_io(self):
        core, request, observation, calls, _, _ = self.bridge()
        record = core.reserve_payload_record(request, cleanup=lambda: True)
        before = len(calls)
        for action in (
            lambda: core.reserve_payload_record(copy.copy(request), cleanup=lambda: True),
            lambda: core.produce_payload_record(copy.copy(record), 31),
            lambda: core.read_payload_record(request, 31),
            lambda: core.begin_payload_record(record, True),
            lambda: core.confirm_payload_record(record, copy.copy(observation), 31),
            lambda: core.confirm_payload_record(record, observation, 0),
            lambda: core.close_payload_request(record),
        ):
            with self.assertRaises(ValueError):
                action()
        self.assertEqual(len(calls), before)

    def test_pending_close_keeps_original_handle_and_allocation_for_confirmation(self):
        core, request, observation, _, state, _ = self.bridge()
        record = core.reserve_payload_record(request, cleanup=lambda: state['cleanup_ready'])
        core.begin_payload_record(record, 31)
        core._closing = True
        self.assertFalse(core.close_payload_record(record))
        core.confirm_payload_record(record, observation, 31)
        state['close'] = 0
        self.assertFalse(core.close_payload_record(record))
        self.assertIs(core._loans[8], record)
        state['cleanup_ready'] = True
        self.assertTrue(core.close_payload_record(record))
        self.assertIs(core._loans[7], request)
        self.assertIs(core._loans[1], observation)
        with self.assertRaises(ValueError):
            core.close_payload_record(record)

    def test_capacity_refusal_and_closing_never_create_another_record(self):
        core, request, _, calls, state, _ = self.bridge()
        state['reserve'] = -4
        with self.assertRaises(LocalCoreError):
            core.reserve_payload_record(request, cleanup=lambda: True)
        self.assertNotIn(8, core._inputs)
        core._closing = True
        before = len(calls)
        with self.assertRaises(RuntimeError):
            core.reserve_payload_record(request, cleanup=lambda: True)
        self.assertEqual(len(calls), before)

    def test_saved_parent_returns_exact_readonly_child_from_one_call(self):
        core, _, _, calls, state, raw = self.bridge()
        parent = _Output(core._identity, 7, 23, _SAVED_RESULT_OUTPUT_BYTES, 'submission_lookup')
        core._loans[7] = parent
        current = _Output(core._identity, 31, 49, 1, 'current')
        wire = saved_descriptor_fixture(raw, revision=4, result=2, binding=1, deadline=200000)
        fence = []
        reader = SimpleNamespace(check_unchanged=fence.append)
        callbacks = SimpleNamespace(reader=reader, failure=None)
        memory = SimpleNamespace(data_len=lambda _: 8 + len(wire),
                                 read=lambda _, offset, end: wire[offset - 8:end - 8])
        core._exports, core._store = {'memory': memory}, object()

        def advance(family, operation, *args):
            self.assertEqual((family, operation), ('submission', 'advance_saved_read'))
            self.assertEqual(args[:3], (parent.handle, current.handle, 8))
            self.assertGreaterEqual(args[3], 3 * 2 * 65536 + 2 * _SAVED_PAYLOAD_DESCRIPTOR_WIRE_LIMIT)
            self.assertEqual(core._pending_saved_descriptors, {7: 8})
            calls.append((family, operation, args))
            return len(wire) << 32 | 8

        with patch.object(core, '_call', side_effect=advance), \
                patch.object(core, '_host_current_ready', return_value=callbacks), \
                patch.object(core, '_closed_publisher_memory', return_value=True), \
                patch.object(core, '_bulk_memory_current'):
            progress, (record, descriptor) = core.advance_saved_read_operation(
                parent, current, descriptor=True)
        self.assertEqual(progress, 0)
        self.assertEqual(len(calls), 1)
        self.assertEqual(fence, [reader])
        self.assertEqual(core._pending_saved_descriptors, {})
        self.assertEqual((descriptor.revision, descriptor.result, descriptor.binding,
                          descriptor.deadline, descriptor.body), (4, 2, 1, 200000, raw))
        state['begin'] = -2
        with self.assertRaises(LocalCoreError):
            core.begin_payload_record(record, 31)
        self.assertIs(core._loans[8], record)

    def test_saved_read_cannot_advance_a_copy_or_use_currentless_progress_inside_read(self):
        core, request, _, calls, _, _ = self.bridge()
        with self.assertRaises(ValueError):
            core.advance_saved_read_operation(request, descriptor=True)
        parent = _Output(core._identity, 7, 23, _SAVED_RESULT_OUTPUT_BYTES, 'submission_lookup')
        core._loans[7] = parent
        with self.assertRaises(ValueError):
            core.advance_saved_read_operation(copy.copy(parent), descriptor=True)
        core._host_current_binding = object()
        with self.assertRaises(ValueError):
            core.advance_saved_read_operation(parent, descriptor=True)
        self.assertEqual(calls, [])

    def test_saved_read_return_loss_retires_exact_child_without_read_retry(self):
        core, _, _, calls, _, raw = self.bridge()
        parent = _Output(core._identity, 7, 23, _SAVED_RESULT_OUTPUT_BYTES, 'submission_lookup')
        core._loans[7] = parent
        current = _Output(core._identity, 31, 49, 1, 'current')
        wire = saved_descriptor_fixture(raw)
        loss = RuntimeError('Original physical Read did not return')
        def check_unchanged(_):
            raise loss

        reader = SimpleNamespace(check_unchanged=check_unchanged)
        callbacks = SimpleNamespace(reader=reader, failure=None)
        memory = SimpleNamespace(data_len=lambda _: 8 + len(wire),
                                 read=lambda _, offset, end: wire[offset - 8:end - 8])
        core._exports, core._store = {'memory': memory}, object()

        def call(family, operation, *args):
            calls.append((family, operation, args))
            if (family, operation) == ('submission', 'advance_saved_read'):
                return len(wire) << 32 | 8
            self.assertEqual((family, operation, *args), ('submission', 'close', parent.handle))
            self.assertEqual(core._cleanup(8), 0)
            return 0

        with patch.object(core, '_call', side_effect=call), \
                patch.object(core, '_host_current_ready', return_value=callbacks), \
                patch.object(core, '_closed_publisher_memory', return_value=True), \
                patch.object(core, '_bulk_memory_current'):
            with self.assertRaises(RuntimeError) as failure:
                core.advance_saved_read_operation(parent, current, descriptor=True)
            self.assertIs(failure.exception, loss)
            self.assertEqual(core._pending_saved_descriptors, {7: 8})
            self.assertNotIn(8, core._loans)
            with self.assertRaises(ValueError):
                core.advance_saved_read_operation(parent, current, descriptor=True)
            self.assertTrue(core.close_submission_lookup(parent))
        self.assertEqual([(family, name) for family, name, _ in calls],
                         [('submission', 'advance_saved_read'), ('submission', 'close')])
        self.assertEqual(core._pending_saved_descriptors, {})
        self.assertNotIn(8, core._inputs)
