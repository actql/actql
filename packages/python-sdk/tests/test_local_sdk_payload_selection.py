"""Scalar ordinal routing; no Wasm or authority is provided by these tests."""
import copy
import unittest
from unittest.mock import patch

from actql_sdk._local_files import LocalFileError
from actql_sdk._local_core import LocalCoreError, _PUBLICATION_COMMIT_EXPORT_SIGNATURES
import test_local_sdk_read_original as fixture
import test_local_sdk_payload_store as storage_fixture
import test_local_reader_facts as files_fixture


class SDKPayloadSelectionTests(unittest.TestCase):
    def test_closed_signature_and_original_routing_fields(self):
        core, _, first, calls, status = fixture.SDKReadOriginalTests.bridge(self)
        clock = 1791849605000
        self.assertEqual(_PUBLICATION_COMMIT_EXPORT_SIGNATURES['prepare_sdk_payload_selection'],
                         ('i64 i32 i64 i32', 'i32'))
        self.assertNotIn('sdk_payload_ordinal', _PUBLICATION_COMMIT_EXPORT_SIGNATURES)
        status[0] = 21
        self.assertEqual(divmod(core.prepare_publication_sdk_payload_selection(first, clock, 23), 8), (2, 5))
        self.assertEqual(calls, [('publication_commit_export', 'prepare_sdk_payload_selection', (19, clock, 23))])
        for selected, tick, config in ((copy.copy(first), clock, 23), (first, -1, 23),
                                       (first, clock, True)):
            with self.assertRaises(ValueError):
                core.prepare_publication_sdk_payload_selection(selected, tick, config)
        self.assertEqual(len(calls), 1)

    def test_boolean_out_of_profile_and_closed_original_never_route_descriptor(self):
        core, _, first, _, status = fixture.SDKReadOriginalTests.bridge(self)
        clock = 1791849605000
        for value in (True, False, None, 0.0, 64, 2**31):
            status[0] = value
            with self.assertRaises(RuntimeError):
                core.prepare_publication_sdk_payload_selection(first, clock, 23)
        status[0] = -35
        with self.assertRaises(LocalCoreError) as error:
            core.prepare_publication_sdk_payload_selection(first, clock, 23)
        self.assertEqual(error.exception.code, -35)

        def release(*_):
            del core._loans[first.ticket]
            return 0

        core._call = release
        with self.assertRaises(ValueError):
            core.prepare_publication_sdk_payload_selection(first, clock, 23)

    def test_saved_pair_accepts_only_the_existing_two_coordinate_domains(self):
        core, _, first, calls, status = fixture.SDKReadOriginalTests.bridge(self)
        clock = 1791849605000
        status[0] = 63
        self.assertEqual(divmod(core.prepare_publication_sdk_payload_selection(first, clock, 23), 8), (7, 7))
        self.assertEqual(calls[-1], ('publication_commit_export', 'prepare_sdk_payload_selection', (19, clock, 23)))
        for invalid in (True, 64, 2**31):
            status[0] = invalid
            with self.assertRaises(RuntimeError):
                core.prepare_publication_sdk_payload_selection(first, clock, 23)


class AdjacentCodecSelectionTests(unittest.TestCase):
    def fixture(self, root, reader):
        helper = storage_fixture.SDKPayloadStorePortTests()
        helper.addCleanup = self.addCleanup
        holder, store, core, request, first, _, clock, _, state = helper.bridge(root, reader)
        base = core._call
        calls, readers = [], []
        state['ordinal'] = 0
        state['after_selection'] = lambda: None
        def call(family, name, *args):
            if family == 'publication_commit_export' and name == 'prepare_sdk_payload_selection':
                frame = core._journal_callbacks(holder._observation._binding._current.ticket).reader
                self.assertIs(frame.owner, store)
                self.assertTrue(store._connection.in_transaction)
                self.assertIs(core._loans[first.ticket], first)
                readers.append(frame)
                calls.append((name, args))
                self.assertEqual(args, (first.handle, clock, 31))
                state['after_selection']()
                return state['codec_status'] or state['ordinal']
            return base(family, name, *args)
        core._call = call
        return holder, store, core, request, first, clock, state, calls, readers

    def test_same_store_routes_only_complete_original_inventory_without_open_or_write(self):
        files = files_fixture.ReaderFactsTests()
        with files.file() as (_, root, _, final):
            holder, store, core, request, _, clock, state, calls, _ = self.fixture(
                root, files.transfer_ready(root, final))
            changes = store._connection.total_changes
            with patch.object(core, 'read_publication_commit_material', return_value=b'original live control'):
                selected, _ = holder.prepare_live_payload(request, clock)
            self.assertIs(selected, holder._observation._facts[0])
            state['ordinal'] = 1
            with self.assertRaises(ValueError):
                holder.prepare_live_payload(request, clock)
            self.assertEqual([name for name, _ in calls], ['prepare_sdk_payload_selection'] * 2)
            self.assertEqual(store._connection.total_changes, changes)
            self.assertFalse(holder._payload_facts)
            self.assertTrue(holder.close())

    def test_original_codec_and_ordinals_share_one_existing_read_snapshot(self):
        files = files_fixture.ReaderFactsTests()
        with files.file() as (_, root, _, final):
            holder, store, core, request, first, clock, _, calls, readers = self.fixture(
                root, files.transfer_ready(root, final))
            before = store._connection.total_changes
            with patch.object(core, 'read_publication_commit_material', return_value=b'original live control'):
                selected, control = holder.prepare_live_payload(request, clock)
            self.assertIs(selected, holder._observation._facts[0])
            self.assertEqual(control, b'original live control')
            self.assertEqual([name for name, _ in calls],
                ['prepare_sdk_payload_selection'])
            self.assertEqual(len(readers), 1)
            self.assertFalse(store._connection.in_transaction)
            self.assertEqual(store._connection.total_changes, before)
            self.assertFalse(holder._payload_facts)
            self.assertIs(core._loans[first.ticket], first)
            self.assertTrue(holder.close())

    def test_changed_file_or_foreign_input_cannot_escape_the_final_original_fence(self):
        files = files_fixture.ReaderFactsTests()
        with files.file() as (path, root, _, final):
            holder, store, core, request, first, clock, state, calls, _ = self.fixture(
                root, files.transfer_ready(root, final))
            with self.assertRaises(ValueError):
                holder.prepare_live_payload(request, -1)
            self.assertEqual(calls, [])
            before = store._connection.total_changes
            def mutate():
                original = path / 'payload-original'
                body = original.read_bytes()
                original.write_bytes(b'X' + body[1:])
            state['after_selection'] = mutate
            with patch.object(core, 'read_publication_commit_material', return_value=b'original live control'):
                with self.assertRaises(LocalFileError):
                    holder.prepare_live_payload(request, clock)
            self.assertFalse(holder._active)
            self.assertFalse(store._connection.in_transaction)
            self.assertEqual(store._connection.total_changes, before)
            self.assertIs(core._loans[first.ticket], first)
            self.assertFalse(holder._payload_facts)
            self.assertTrue(holder.close())

    def test_codec_refusal_and_foreign_ordinal_preserve_same_originals_without_payload_use(self):
        files = files_fixture.ReaderFactsTests()
        with files.file() as (_, root, _, final):
            holder, store, core, request, first, clock, state, calls, _ = self.fixture(
                root, files.transfer_ready(root, final))
            before = store._connection.total_changes
            state['codec_status'] = -35
            with self.assertRaises(LocalCoreError):
                holder.prepare_live_payload(request, clock)
            self.assertEqual([name for name, _ in calls], ['prepare_sdk_payload_selection'])
            state['codec_status'] = 0
            state['ordinal'] = 1
            with self.assertRaises(ValueError):
                holder.prepare_live_payload(request, clock)
            self.assertFalse(holder._payload_facts)
            self.assertEqual(store._connection.total_changes, before)
            self.assertIs(core._loans[first.ticket], first)
            self.assertTrue(holder.close())
