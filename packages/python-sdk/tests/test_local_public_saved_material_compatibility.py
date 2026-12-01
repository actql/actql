"""Existing public saved-material compatibility with File/SQLite and scalar Core.

No installed guest/runtime, permission, publication or ordinary speed acceptance.
"""
from contextlib import contextmanager
import json
import os
import unittest
from unittest.mock import patch

from actql_sdk._local_commit_projection import OriginalCommitProjection
from actql_sdk._local_core import LocalCoreError, _Output
from actql_sdk._local_files import LocalFileError
from actql_sdk._local_reader_facts import OriginalReaderFacts
from actql_sdk._local_sdk_delivery_storage import OriginalSDKDeliveryStore
from actql_sdk._local_sdk_payload_reader import OriginalSDKPayloadReader
from actql_sdk._local_storage import ByteFence, CapacityReservation, LocalStorageError, StoredBytes
from actql_sdk._local_store_reconciliation import OriginalStoreReconciliation
from actql_sdk._local_wasm_abi import LOCAL_CORE_ABI
import test_local_host_binding as host_fixture
import test_local_reader_facts as file_fixture
from local_abi_declaration_fixture import assert_current_local_abi
from test_local_sdk_delivery_storage import mutation_group


class PublicSavedMaterialCompatibilityTests(unittest.TestCase):
    @contextmanager
    def fixture(self, *, verified=False):
        files = file_fixture.ReaderFactsTests()
        body = b'[]' if verified else files.body
        with files.file(body, slots=4) as (path, root, _, final):
            live = files.transfer_ready(root, final)
            expected = root.observe_completed_reader(live)
            reader = root.open_saved_payload(final.name, expected)
            if verified:
                root.verify_small_saved_payload(reader)
            else:
                while not reader.eof:
                    chunk = root.read_original(reader)
                    root.release_original_chunk(reader, chunk)
            helper = host_fixture.OriginalHostBindingTests()
            helper.addCleanup = self.addCleanup
            _, store, core, _, _, _, _, _, codes, _, binding = helper.fixture()
            core._retired = False
            core._invoking = False
            core._journal_mutation_offer = None
            core._platform_vm_original = None
            state = dict(snapshot=0, bind=0, port=0, ordinal=0, cleanup=True,
                         current=0, on_full=lambda: None, on_port=lambda: None,
                         on_bind=lambda: None, payload_frames=[])
            calls = []
            previous = core._call
            def call(family, name, *args):
                if family == 'publication_commit_export' and name in ('reserve', 'reserve_bounded'):
                    return 200 + args[1]
                if family == 'publication_commit_export' and name in (
                        'acquire_reader_evidence', 'validate_sealed_reader_facts',
                        'bind_sdk_payload_record', 'prepare_sdk_saved_payload',
                        'prepare_sdk_payload_input',
                        'produce_sdk_payload_chunk', 'produce_sdk_terminal_storage',
                        'observe_sdk_terminal'):
                    frame = core._journal_callbacks(binding._current.ticket).reader
                    self.assertIs(frame.owner, store)
                    self.assertTrue(store._connection.in_transaction)
                    calls.append(name)
                    if name in ('prepare_sdk_saved_payload',
                                'bind_sdk_payload_record', 'prepare_sdk_payload_input'):
                        state['payload_frames'].append(frame)
                    if name == 'prepare_sdk_saved_payload':
                        self.assertEqual(args, (first.handle, record.handle, clock, 31, 0, 0))
                        if state['ordinal'] != 0:
                            return -32 if state['ordinal'] > 0 else state['ordinal']
                        state['on_bind']()
                        if state['bind'] != 0:
                            return state['bind']
                        state['on_port']()
                        return state['port']
                    if name in ('acquire_reader_evidence', 'validate_sealed_reader_facts'):
                        state['on_full']()
                        snapshot = state['snapshot']
                        if name == 'acquire_reader_evidence':
                            return ((200 + args[5]) << 32) | (1 << 31) | -snapshot
                        return snapshot - 1024 if snapshot else 0
                    if name == 'bind_sdk_payload_record':
                        state['on_bind']()
                        return state['bind']
                    if name in ('prepare_sdk_payload_input', 'produce_sdk_payload_chunk',
                                'produce_sdk_terminal_storage', 'observe_sdk_terminal'):
                        state['on_port']()
                        if name == 'produce_sdk_terminal_storage' and core._journal_mutation_offer is not None:
                            self.assertIs(core._journal_mutation_offer.reader, frame)
                            core._journal_mutation_offer.group = state['terminal_proposal']
                        return state['port']
                    return 0
                return previous(family, name, *args)
            core._call = call
            def output(handle, family):
                value = _Output(core._identity, core._next_ticket, handle, 65536, family)
                core._next_ticket += 1
                core._loans[value.ticket] = value
                return value
            # Explicit scalar fixture originals, not a relabelled live capture.
            parent = output(4001, 'submission_lookup')
            record = output(4003, 'payload_record')
            projection = OriginalCommitProjection.from_saved_read(
                core, parent, 31, cleanup=lambda: state['cleanup'])
            fact = OriginalReaderFacts(projection, record, root, reader, 0, 0,
                'sha256:' + '1' * 64, 'sha256:' + '3' * 64,
                cleanup=lambda: state['cleanup'], stopped=lambda _: True)
            key = store.namespaced_key('payload_record', 'original')
            store.compare_exchange(key, None, b'original-sealed')
            self.assertTrue(store.reserve_capacity('publication_payload', key, 64, 1, 128, 2))
            originals = ((ByteFence(key, 0, b'original-sealed'),
                          CapacityReservation('publication_payload', key, 64, 1)),)
            def current():
                state['current'] += 1
            observation = OriginalStoreReconciliation.from_saved_read(
                projection, (fact,), store, originals, binding, current=current)
            holder = OriginalSDKDeliveryStore(observation, cleanup=lambda: state['cleanup'])
            request = core.reserve_input(b'original-request', cleanup=lambda: True, stopped=lambda _: True)
            clock = 1791849605000
            chunk = body
            # The existing reserve port supplies the actual nominal first loan.
            # This component installs its typed completion; it does not issue a grant.
            first = core.reserve_saved_result_export(parent, cleanup=lambda: state['cleanup'])
            holder._first_outputs[request.ticket] = first
            holder._committed_first.add(request.ticket)
            try:
                yield (holder, observation, fact, store, core, request, first, clock,
                       chunk, state, calls, reader, path, codes)
            finally:
                state['cleanup'] = True
                state['on_full'] = state['on_port'] = lambda: None
                self.assertTrue(holder.close())
                self.assertFalse(holder._payload_binding_originals)
                self.assertTrue(core.close_input(request))
                self.assertTrue(fact.close())
                self.assertTrue(root.close_original(reader))

    def test_saved_routing_selects_both_ordinals_in_one_original_reader(self):
        for pair in (0, 1, -35):
            with self.subTest(pair=pair), self.fixture() as (
                    holder, _, fact, store, core, request, first, clock,
                    _, state, calls, _, _, _):
                before = store._connection.total_changes
                state['ordinal'] = pair
                if pair == 0:
                    holder.bind_original_payload(request, clock, fact, before_descriptor=True)
                    self.assertIs(holder._payload_facts[request.ticket], fact)
                elif pair == 1:
                    with self.assertRaises(LocalCoreError) as refused:
                        holder.bind_original_payload(request, clock, fact, before_descriptor=True)
                    self.assertEqual(refused.exception.code, -32)
                    self.assertNotIn(request.ticket, holder._payload_binding_originals)
                else:
                    with self.assertRaises(LocalCoreError) as refused:
                        holder.bind_original_payload(request, clock, fact, before_descriptor=True)
                    self.assertEqual(refused.exception.code, pair)
                    self.assertNotIn(request.ticket, holder._payload_binding_originals)
                self.assertIs(holder._payload_facts[request.ticket], fact)
                self.assertEqual(calls.count('prepare_sdk_saved_payload'), 1)
                self.assertFalse(store._connection.in_transaction)
                self.assertEqual(store._connection.total_changes, before)
                self.assertIs(core._loans[first.ticket], first)

    def test_saved_descriptor_admission_shares_one_reader_then_reopens_current(self):
        with self.fixture() as (holder, _, fact, store, _, request, _, clock,
                                _, state, calls, _, _, _):
            changes = store._connection.total_changes
            holder.bind_original_payload(request, clock, fact, before_descriptor=True)
            self.assertEqual(calls, ['acquire_reader_evidence',
                'prepare_sdk_saved_payload', 'validate_sealed_reader_facts'])
            frames = state['payload_frames']
            self.assertEqual(len(frames), 1)
            self.assertFalse(store._connection.in_transaction)
            holder.prepare_original_input(request, clock)
            self.assertIsNot(frames[-1], frames[0])
            self.assertEqual(store._connection.total_changes, changes)

    def test_saved_descriptor_admission_refusal_confers_no_bound_original(self):
        with self.fixture() as (holder, _, fact, store, core, request, first, clock,
                                _, state, calls, _, _, _):
            changes = store._connection.total_changes
            state['port'] = -42
            with self.assertRaises(LocalCoreError) as error:
                holder.bind_original_payload(request, clock, fact, before_descriptor=True)
            self.assertEqual(error.exception.code, -42)
            self.assertEqual(calls[-1], 'prepare_sdk_saved_payload')
            self.assertNotIn(request.ticket, holder._payload_binding_originals)
            self.assertIs(holder._payload_facts[request.ticket], fact)
            self.assertIs(core._loans[first.ticket], first)
            self.assertEqual(store._connection.total_changes, changes)
            self.assertFalse(store._connection.in_transaction)

    def test_public_two_validator_order_and_failed_second_call_keep_same_input(self):
        with self.fixture() as (holder, observation, fact, _, core, request, _, clock,
                                _, state, calls, _, _, _):
            assert_current_local_abi(self, LOCAL_CORE_ABI)
            self.assertFalse(hasattr(core, 'validate_payload_reader_facts'))
            state['snapshot'] = -32
            for operation, expected in (
                    ('acquire_reader_evidence', ['acquire_reader_evidence']),
                    ('validate_sealed_reader_snapshot', ['validate_sealed_reader_facts'])):
                before = len(calls)
                with self.assertRaises(LocalCoreError) as issue:
                    with observation._serialized_facts():
                        observation._current_call(fact.validate)
                self.assertEqual(issue.exception.operation, operation)
                self.assertEqual(calls[before:], expected)
                self.assertIsNone(fact._original_material)
                self.assertNotIn(request.ticket, holder._payload_binding_originals)
            original = fact.pending_input
            self.assertTrue(fact._sealed)
            state['snapshot'] = 0
            holder.bind_original_payload(request, clock, fact)
            self.assertIs(fact.pending_input, original)
            self.assertIsNotNone(fact._original_material)
            self.assertIn(request.ticket, holder._payload_binding_originals)

    def test_public_second_post_bind_validator_failure_is_cleanup_only(self):
        with self.fixture() as (holder, _, fact, _, core, request, first, clock,
                                _, state, calls, _, _, _):
            state['on_bind'] = lambda: state.update(snapshot=-32)
            with self.assertRaises(LocalCoreError):
                holder.bind_original_payload(request, clock, fact)
            self.assertEqual(calls, ['acquire_reader_evidence',
                'bind_sdk_payload_record', 'validate_sealed_reader_facts'])
            self.assertIs(holder._payload_facts[request.ticket], fact)
            self.assertIsNone(fact._original_material)
            self.assertNotIn(request.ticket, holder._payload_binding_originals)
            self.assertIs(core._loans[first.ticket], first)
            original = fact.pending_input
            state['on_bind'] = lambda: None
            state['snapshot'] = 0
            holder.prepare_original_input(request, clock)
            self.assertEqual(sum(name in ('acquire_reader_evidence', 'validate_sealed_reader_facts') for name in calls), 4)
            self.assertNotIn(request.ticket, holder._payload_binding_originals)
            self.assertIs(fact.pending_input, original)

    def test_public_final_current_failure_discards_material_and_binding_success(self):
        with self.fixture() as (holder, observation, fact, _, core, request, first, clock,
                                _, state, _, _, _, _):
            binding = observation._binding
            # Mutate only at the original final current fence, after both
            # validators and the scalar bind have otherwise succeeded.
            original = binding._core.validate_host_current
            def failed_final(value):
                original(value)
                raise LocalCoreError('public_final_current', -35)
            with patch.object(core, 'validate_host_current', side_effect=failed_final):
                with self.assertRaises(LocalCoreError):
                    holder.bind_original_payload(request, clock, fact)
            self.assertIsNone(fact._original_material)
            self.assertNotIn(request.ticket, holder._payload_binding_originals)
            self.assertIs(holder._payload_facts[request.ticket], fact)
            self.assertIs(holder.original_first_output(request), first)
            self.assertIsNotNone(fact.pending_input)

    def test_public_bound_byte_ports_keep_frames_current_and_physical_observations(self):
        with self.fixture() as (holder, observation, fact, store, core, request, first,
                                clock, chunk, state, calls, _, _, _):
            holder.bind_original_payload(request, clock, fact)
            before = len(calls)
            changes = store._connection.total_changes
            observe = fact._root.observe_original
            physical_current = observation._binding._physical_current
            callback = observation._binding._current
            produced_in = []
            state['on_port'] = lambda: produced_in.append(core._journal_callbacks(callback.ticket).reader)

            def read_material(output):
                self.assertIs(holder._payload_outputs[request.ticket], output)
                self.assertIs(core._journal_callbacks(callback.ticket).reader, produced_in[-1])
                self.assertTrue(store._connection.in_transaction)
                return b'original'
            with patch.object(fact._root, 'observe_original', wraps=observe) as physical, patch.object(
                    observation._binding, '_physical_current', wraps=physical_current) as current:
                holder.prepare_original_input(request, clock)
                with patch.object(core, 'read_publication_commit_material', side_effect=read_material):
                    output, material = holder.produce_original_chunk(request, chunk, clock, eof=True)
                    self.assertIs(holder._payload_outputs[request.ticket], output)
                    self.assertEqual(material, b'original')
                holder.observe_original_terminal(request)
                self.assertEqual(physical.call_count, 9)
                self.assertGreaterEqual(current.call_count, 3)
            self.assertEqual(calls[before:], ['prepare_sdk_payload_input', 'produce_sdk_payload_chunk',
                                           'observe_sdk_terminal'])
            state['port'] = -35
            with self.assertRaises(LocalCoreError):
                holder.prepare_original_input(request, clock)
            self.assertIsNone(fact._original_material)
            self.assertIs(holder.original_first_output(request), first)
            self.assertEqual(store._connection.total_changes, changes)
            self.assertFalse(store._connection.in_transaction)

    def test_verified_single_chunk_checks_fresh_current_without_reading_the_file(self):
        with self.fixture(verified=True) as (
                holder, _, fact, store, core, request, first, clock, _, state, calls, original, _, _):
            stream = OriginalSDKPayloadReader(holder, request, clock, fact)
            try:
                self.assertIs(stream._reader, original)
                self.assertTrue(stream._borrows_verified_payload)
                self.assertEqual(calls.count('prepare_sdk_saved_payload'), 1)
                before_offer = len(calls)
                before = store._connection.total_changes
                state['port'] = -42
                with patch('actql_sdk._local_files.os.pread',
                           side_effect=AssertionError('A verified chunk must not read again')):
                    with self.assertRaises(LocalCoreError) as failure:
                        stream.offer(clock)
                self.assertEqual(failure.exception.code, -42)
                self.assertEqual(calls[before_offer:], ['produce_sdk_payload_chunk'])
                self.assertEqual(store._connection.total_changes, before)
                self.assertIsNone(stream._output)
                original_output = holder._payload_outputs[request.ticket]
                self.assertIs(core._inputs[original_output.ticket].source, stream._chunk.data)
                self.assertIs(core._loans[first.ticket], first)
            finally:
                self.assertTrue(stream.close())

    def test_file_change_during_output_copy_refuses_without_retiring_the_original(self):
        with self.fixture() as (holder, observation, fact, store, core, request, first,
                                clock, chunk, _, calls, _, _, _):
            holder.bind_original_payload(request, clock, fact)
            changes = store._connection.total_changes
            selected = observation._binding._selected[0]
            root = observation._binding._source._root
            children = []

            def copy_then_change(output):
                children.append(output)
                self.assertTrue(store._connection.in_transaction)
                fd = os.open(selected.name, os.O_WRONLY, dir_fd=root._open())
                try:
                    self.assertEqual(os.pwrite(fd, b'!', 0), 1)
                finally:
                    os.close(fd)
                return b'original'

            with patch.object(core, 'read_publication_commit_material', side_effect=copy_then_change):
                with self.assertRaises(LocalFileError):
                    holder.produce_original_chunk(request, chunk, clock, eof=True)
            self.assertEqual(calls.count('produce_sdk_payload_chunk'), 1)
            self.assertEqual(len(children), 1)
            self.assertIs(holder._payload_outputs[request.ticket], children[0])
            self.assertIs(core._loans[children[0].ticket], children[0])
            self.assertIs(core._loans[first.ticket], first)
            self.assertIsNone(fact._original_material)
            self.assertEqual(store._connection.total_changes, changes)
            self.assertFalse(store._connection.in_transaction)
            self.assertTrue(holder.close_original_payload_output(request))

    def test_sealed_pair_preserves_the_first_failure_without_fallback(self):
        for eligible, code, refusal in (
                (False, None, None), (True, 0, None),
                (True, -2, ('validate_saved_payload_binding', -2)),
                (True, -41, ('validate_saved_payload_binding', -41)),
                (True, -32, ('validate_saved_payload_binding', -32)),
                (True, -4, ('validate_saved_payload_binding', -4)),
                (True, -1056, ('validate_payload_snapshot', -32))):
            with self.subTest(eligible=eligible, code=code):
                with self.fixture() as (holder, observation, fact, _, core, request, _first,
                                        clock, *unused):
                    holder.bind_original_payload(request, clock, fact)
                    loan = fact.pending_input
                    previous = core._call
                    inspected = []
                    def invoke(family, operation, *args):
                        if (family, operation) not in (
                                ('publication_commit_export', 'validate_saved_reader_facts'),
                                ('publication_commit_export', 'validate_sealed_reader_facts')):
                            return previous(family, operation, *args)
                        inspected.append((family, operation, args))
                        return code if operation == 'validate_saved_reader_facts' else 0
                    def validate(_):
                        with (patch.object(core, '_call', side_effect=invoke),
                              patch.object(core, '_ordinary_host', eligible, create=True),
                              patch.object(core, '_platform_vm_original', object(), create=True)):
                            fact._projection.validate_reader_facts(fact._record, loan, 0, 0)
                    if refusal is None:
                        observation._binding.inspect(validate)
                    else:
                        with self.assertRaises(LocalCoreError) as failure:
                            observation._binding.inspect(validate)
                        self.assertEqual((failure.exception.operation, failure.exception.code), refusal)
                    if not eligible:
                        self.assertEqual([entry[1] for entry in inspected],
                                         ['validate_sealed_reader_facts'])
                        continue
                    self.assertEqual(inspected, [('publication_commit_export', 'validate_saved_reader_facts',
                        (fact._projection._publication.handle, fact._record.handle, 31, 0, 0, loan.handle))])

    def test_bound_material_keeps_original_full_file_current_refusal(self):
        with self.fixture() as (holder, _, fact, _, _, request, first, clock,
                                _, _, calls, _, _, _):
            holder.bind_original_payload(request, clock, fact)
            before = len(calls)
            selected = holder._observation._binding._selected[0]
            root = holder._observation._binding._source._root
            descriptor = os.open(selected.name, os.O_WRONLY | os.O_TRUNC,
                                 dir_fd=root._open())
            try:
                os.write(descriptor, b'changed')
            finally:
                os.close(descriptor)
            with self.assertRaises(LocalFileError):
                holder.prepare_original_input(request, clock)
            self.assertEqual(calls[before:], [])
            self.assertIsNone(fact._original_material)
            self.assertIs(holder.original_first_output(request), first)

    def test_bound_saved_precommit_reobserves_file_and_rolls_back_on_guest_refusal(self):
        with self.fixture() as (holder, _, fact, store, core, request, first, clock,
                                _, state, calls, _, _, _):
            holder.bind_original_payload(request, clock, fact)
            original = fact.pending_input
            receipt, record, head = ('sha256:' + digit * 64 for digit in '567')
            head_key = store.namespaced_key('delivery_record_head', head)
            self.assertEqual(store.compare_exchange(head_key, None, b'streaming'), 0)
            state['terminal_proposal'] = mutation_group(store, [
                dict(table='publication_contract', key=receipt, revision=None, body='receipt'),
                dict(table='publication_contract', key=record, revision=None, body='terminal'),
                dict(table='delivery_record_head', key=head, revision=0, body='terminal'),
            ], 2)
            initial = store._connection.total_changes

            def refuse_after_staged_observation():
                if calls.count('produce_sdk_terminal_storage') == 2:
                    self.assertTrue(store._connection.in_transaction)
                    self.assertEqual(store._connection.total_changes, initial + 3)
                    state['port'] = -32

            state['on_port'] = refuse_after_staged_observation
            observed_writes = []
            observe_reader = fact.observe_original_material

            def observe_file():
                self.assertTrue(store._connection.in_transaction)
                observed_writes.append((calls.count('produce_sdk_terminal_storage'),
                                        store._connection.total_changes - initial))
                observe_reader()

            with (patch.object(fact, 'observe_original_material', side_effect=observe_file),
                  patch.object(fact, 'validate', wraps=fact.validate) as reconstruct):
                with self.assertRaises(LocalCoreError) as failed:
                    holder.persist_original_terminal(request, clock)
                self.assertEqual(failed.exception.operation, 'produce_sdk_terminal_storage')
                self.assertEqual(failed.exception.code, -32)
            reconstruct.assert_not_called()
            self.assertEqual(observed_writes, [(0, 0), (1, 0), (1, 3)])
            self.assertEqual(calls[-1], 'produce_sdk_terminal_storage')
            self.assertIsNone(fact._original_material)
            self.assertIs(fact.pending_input, original)
            self.assertIs(core._loans[first.ticket], first)
            self.assertFalse(store._connection.in_transaction)
            self.assertEqual(store.read(head_key), StoredBytes(0, b'streaming'))
            self.assertIsNone(store.read(store.namespaced_key('publication_contract', receipt)))
            with self.assertRaises(LocalStorageError):
                holder.persist_original_terminal(request, clock)
            self.assertEqual(calls.count('produce_sdk_terminal_storage'), 2)


if __name__ == '__main__':
    unittest.main()
