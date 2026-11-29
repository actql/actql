"""Strict owned scalar port; actual Wasm, file, sink and Store ACK are absent."""
import copy
import unittest
from unittest.mock import patch

from actql_sdk._local_core import (
    LocalCoreError, _Input, _Output, _PUBLICATION_COMMIT_EXPORT_SIGNATURES,
    _PAYLOAD_RECORD_WIRE_LIMIT, _SAVED_PAYLOAD_DESCRIPTOR_WIRE_LIMIT,
)
import test_local_sdk_read_original as fixture


class SDKPayloadBytePortTests(unittest.TestCase):
    def bridge(self):
        core, _, first, calls, status = fixture.SDKReadOriginalTests.bridge(self)
        clock = 1791849605000
        chunk = _Input(core._identity, 5, 29, 9)
        output = _Output(core._identity, 6, 31, 1048576, 'publication_commit_export')
        core._loans.update({5: chunk, 6: output})
        return core, first, chunk, clock, output, calls, status

    def test_closed_signatures_and_exact_original_loans_forward_without_ack(self):
        self.assertNotIn('produce_sdk_payload_receipt', _PUBLICATION_COMMIT_EXPORT_SIGNATURES)
        self.assertEqual({name: _PUBLICATION_COMMIT_EXPORT_SIGNATURES[name]
                          for name in ('prepare_sdk_payload_input', 'produce_sdk_payload_chunk',
                                       'confirm_sdk_payload_chunk')}, {
            'prepare_sdk_payload_input': ('i64 i32 i64 i32', 'i32'),
            'produce_sdk_payload_chunk': ('i64 i32 i32 i32 i64 i32 i32', 'i32'),
            'confirm_sdk_payload_chunk': ('i64 i32', 'i64'),
        })
        core, first, chunk, clock, output, calls, status = self.bridge()
        core.prepare_publication_sdk_payload_input(first, clock, 23)
        core.produce_publication_sdk_payload_chunk(output, first, chunk, clock, 23, eof=True)
        status[0] = 8
        self.assertEqual(core.confirm_publication_sdk_payload_chunk(output), 8)
        self.assertEqual(calls, [
            ('publication_commit_export', 'prepare_sdk_payload_input', (19, clock, 23)),
            ('publication_commit_export', 'produce_sdk_payload_chunk', (31, 19, 29, clock, 1, 23)),
            ('publication_commit_export', 'confirm_sdk_payload_chunk', (31,)),
        ])
        self.assertEqual(len(core._loans), 4)

    def test_initial_saved_payload_passes_exact_originals_in_one_call(self):
        core, first, _, clock, _, calls, status = self.bridge()
        record = _Output(core._identity, 7, 41, 65536, 'payload_record')
        core._loans[record.ticket] = record
        self.assertEqual(_PUBLICATION_COMMIT_EXPORT_SIGNATURES['prepare_sdk_saved_payload'],
                         ('i64 i32 i32 i64 i32 i32 i32', 'i32'))
        for original_record, result, binding in ((copy.copy(record), 0, 1), (record, 8, 1),
                                                 (record, 0, True)):
            with self.assertRaises(ValueError):
                core.prepare_publication_sdk_saved_payload(first, original_record, clock,
                                                           23, result, binding)
        self.assertEqual(calls, [])
        original_loans = dict(core._loans)
        status[0] = -42
        with self.assertRaises(LocalCoreError) as refusal:
            core.prepare_publication_sdk_saved_payload(first, record, clock, 23, 0, 1)
        self.assertEqual(refusal.exception.code, -42)
        self.assertEqual(core._loans, original_loans)
        status[0] = 0
        core.prepare_publication_sdk_saved_payload(first, record, clock, 23, 0, 1)
        expected = ('publication_commit_export', 'prepare_sdk_saved_payload',
                    (first.handle, record.handle, clock, 23, 0, 1))
        self.assertEqual(calls, [expected, expected])
        self.assertEqual(core._loans, original_loans)

    def test_saved_descriptor_transfers_only_the_two_bounded_originals(self):
        core, _, _, _, _, calls, _ = self.bridge()
        value = _Output(core._identity, 7, 41, _SAVED_PAYLOAD_DESCRIPTOR_WIRE_LIMIT, 'payload_record')
        live = _Output(core._identity, 8, 42, _PAYLOAD_RECORD_WIRE_LIMIT, 'payload_record')
        current = _Output(core._identity, 9, 43, 64, 'current')
        core._loans[value.ticket] = value
        core._loans[live.ticket] = live
        core._loans[current.ticket] = current
        originals = dict(core._loans)

        def packet(record, facts, generation=23):
            return generation.to_bytes(8, 'little', signed=True) + len(record).to_bytes(4, 'little') + record + facts

        raw, facts = b'{"sealed":true}', b'{"object_name":"original"}'
        with patch.object(core, '_read_closed_projection', return_value=packet(raw, facts)) as copied:
            self.assertEqual(core.project_saved_payload_descriptor(value, current), (23, raw, facts))
            copied.assert_called_once_with(value, current, 'payload_record',
                                           'read_saved_descriptor', 'produce_saved_payload_descriptor')
            for refused in (live, copy.copy(value)):
                with self.assertRaises(ValueError):
                    core.project_saved_payload_descriptor(refused, current)
            copied.assert_called_once()
        original_failure = LocalCoreError('produce_saved_payload_descriptor', -41)
        with patch.object(core, '_read_closed_projection', side_effect=original_failure):
            with self.assertRaises(LocalCoreError) as refused:
                core.project_saved_payload_descriptor(value, current)
            self.assertIs(refused.exception, original_failure)
        for wire in (b'\x03', packet(b'', facts), packet(raw, b''), packet(b'r' * 2049, facts),
                     packet(raw, b'f' * 1025), b'\xff' * 4 + raw, packet(raw, facts, -1)):
            with self.subTest(extent=len(wire)), patch.object(core, '_read_closed_projection', return_value=wire):
                with self.assertRaisesRegex(ValueError, 'descriptor extent'):
                    core.project_saved_payload_descriptor(value, current)
        self.assertEqual(calls, [])
        self.assertEqual(core._loans, originals)

    def test_copies_foreign_inputs_invalid_eof_and_capacity_refuse_before_core(self):
        core, first, chunk, clock, output, calls, _ = self.bridge()
        large = _Input(core._identity, 7, 41, 65537)
        core._loans[7] = large
        for result, original, raw, tick, current, eof in (
            (copy.copy(output), first, chunk, clock, 23, True),
            (output, copy.copy(first), chunk, clock, 23, True),
            (output, first, copy.copy(chunk), clock, 23, True),
            (output, first, chunk, -1, 23, True),
            (output, first, chunk, True, 23, True),
            (output, first, chunk, 253402300800000, 23, True),
            (first, first, chunk, clock, 23, True),
            (output, first, large, clock, 23, True),
            (output, first, chunk, clock, True, True),
            (output, first, chunk, clock, 0, True),
            (output, first, chunk, clock, 23, 1),
        ):
            with self.assertRaises(ValueError):
                core.produce_publication_sdk_payload_chunk(result, original, raw, tick,
                                                           current, eof=eof)
        self.assertEqual(calls, [])

    def test_denial_expiry_unknown_cleanup_and_boolean_keep_original_custody(self):
        core, first, chunk, clock, output, calls, status = self.bridge()
        operations = (
            lambda: core.prepare_publication_sdk_payload_input(first, clock, 23),
            lambda: core.produce_publication_sdk_payload_chunk(output, first, chunk, clock,
                                                              23, eof=False),
        )
        originals = dict(core._loans)
        for operation in operations:
            for code in (-35, -42, -41, -32, -4, -9, -33, 1):
                status[0] = code
                with self.assertRaises(LocalCoreError) as error:
                    operation()
                self.assertEqual(error.exception.code, code)
                self.assertEqual(core._loans, originals)
            for code in (True, False, None, 0.0):
                status[0] = code
                with self.assertRaisesRegex(RuntimeError, 'payload status'):
                    operation()
                self.assertEqual(core._loans, originals)
        self.assertFalse(any(family != 'publication_commit_export' for family, _, _ in calls))

    def test_chunk_confirmation_is_bounded_fact_and_never_permission_or_cancellation(self):
        core, _, _, _, output, calls, status = self.bridge()
        core._closing = True
        for count in (0, 8, 65536, 2**63 - 1):
            status[0] = count
            self.assertEqual(core.confirm_publication_sdk_payload_chunk(output), count)
        for count in (True, False, None, 8.0, 2**63):
            status[0] = count
            with self.assertRaisesRegex(RuntimeError, 'confirmed byte count'):
                core.confirm_publication_sdk_payload_chunk(output)
        status[0] = -9
        with self.assertRaises(LocalCoreError) as error:
            core.confirm_publication_sdk_payload_chunk(output)
        self.assertEqual(error.exception.code, -9)
        self.assertIs(core._loans[output.ticket], output)
        self.assertTrue(all(name == 'confirm_sdk_payload_chunk' for _, name, _ in calls))

    def test_callback_reentry_releasing_original_loan_cannot_return_success(self):
        for target in ('first', 'output', 'chunk'):
            core, first, chunk, clock, output, calls, _ = self.bridge()
            original = {'first': first, 'output': output, 'chunk': chunk}[target]
            def close_reentry(family, name, *args):
                calls.append((family, name, args))
                del core._loans[original.ticket]
                return 0
            core._call = close_reentry
            with self.assertRaises(ValueError):
                core.produce_publication_sdk_payload_chunk(output, first, chunk, clock,
                                                           23, eof=False)
            self.assertEqual(len(calls), 1)

    def test_multiple_chunk_confirmation_preserves_cumulative_count_and_original_loans(self):
        core, _, _, _, first_output, calls, status = self.bridge()
        second_output = _Output(core._identity, 7, 41, 1048576, 'publication_commit_export')
        core._loans[7] = second_output
        originals = dict(core._loans)
        # The existing sink returns cumulative accepted bytes: a 64 KiB chunk
        # followed by one byte. Input chunk limits do not bound this total.
        status[0] = 65536
        self.assertEqual(core.confirm_publication_sdk_payload_chunk(first_output), 65536)
        status[0] = 65537
        self.assertEqual(core.confirm_publication_sdk_payload_chunk(second_output), 65537)
        self.assertEqual(calls, [
            ('publication_commit_export', 'confirm_sdk_payload_chunk', (31,)),
            ('publication_commit_export', 'confirm_sdk_payload_chunk', (41,)),
        ])
        self.assertEqual(core._loans, originals)
