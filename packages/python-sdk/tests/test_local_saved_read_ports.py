"""Saved caller/real FD boundary with scalar Core ports, not installed acceptance."""
import asyncio
import copy
import unittest
from contextlib import contextmanager
from threading import RLock
from types import SimpleNamespace
from unittest.mock import patch

import httpx

from actql_sdk._local_commit_projection import OriginalCommitProjection
from actql_sdk._local_core import LocalCoreError, _Input, _Output
from actql_sdk._local_reader_facts import OriginalReaderFacts
from actql_sdk._local_saved_read import OriginalSavedResultRead
from actql_sdk._local_sdk_delivery_storage import OriginalSDKDeliveryStore
from actql_sdk._local_storage import ByteFence, CapacityReservation, LocalStorageError
import test_local_commit_store_caller as export_fixture
import test_local_reader_facts as physical_fixture
import test_local_submission_lookup as host_fixture


class SavedReadPortsTests(unittest.TestCase):
    def drive_payload(self, core, receive):
        """Substitute the descriptor only at the scalar fixture's ready turn."""
        advance_original = core.advance_saved_read_operation

        def advance(source, current=None, *, descriptor):
            self.assertTrue(descriptor)
            progress, payload = advance_original(source, current, descriptor=False)
            self.assertIsNone(payload)
            return progress, receive(source, current) if progress == 0 else None

        return patch.object(core, 'advance_saved_read_operation', side_effect=advance)

    def test_saved_return_checks_the_original_deadline_before_and_after_current(self):
        deadline = 1795780800001
        allowed = deadline - 1
        for times, reason, observed in (
                ((allowed, allowed), None, 1),
                ((deadline,), 'return context expired', 0),
                ((allowed, deadline), 'expired during its return observation', 1)):
            with self.subTest(times=times):
                clock = iter(times)
                host = SimpleNamespace(_core=SimpleNamespace(_lock=RLock()),
                                       _original_physical_observed_at_ms=lambda: next(clock))
                saved = OriginalSavedResultRead(host)
                saved._return_deadline = deadline
                saved._source = object()
                calls = []
                reader, selection = object(), object()
                saved._root = SimpleNamespace(observe_original=calls.append)
                saved._reader, saved._payload_selection = reader, selection

                def current(action, selected, *, finish=None):
                    self.assertIs(selected, selection)
                    action()

                with patch.object(saved, '_current', side_effect=current):
                    if reason is None:
                        saved._check_transfer_current()
                    else:
                        with self.assertRaisesRegex(ValueError, reason):
                            saved._check_transfer_current()
                self.assertEqual(calls, [reader] * observed)

    def test_incremental_saved_pending_yields_outside_reader_and_keeps_the_original_loan(self):
        from tempfile import TemporaryDirectory
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        body = {'ref': reference, 'resultName': 'answer', 'format': 'jsonl', 'attemptId': 'old-result'}
        for outcome in ('continue', 'cancel', 'changed'):
            with self.subTest(outcome=outcome), TemporaryDirectory() as directory:
                helper = host_fixture.LocalSubmissionLookupTests()
                helper.addCleanup = self.addCleanup
                host, core, _, counts, _ = helper.fixture(directory, None,
                    run_reference=reference, result_name='answer', pending_saved_result=2)
                scope = object()
                entered = []
                core._host_cleanup_depth = 0
                failure = OSError('original next payload acquisition')

                @contextmanager
                def allowance():
                    entered.append(scope)
                    core._host_operation_scope = scope
                    core._host_fuel_phase = 'operation'
                    try:
                        yield
                    finally:
                        core._host_operation_scope = None
                        core._host_fuel_phase = None

                async def run():
                    read = asyncio.create_task(host._open_ordinary_saved('read', body))
                    await asyncio.sleep(0)
                    carrier, = host._saved_result_reads
                    original = carrier._source
                    self.assertIsNotNone(original)
                    self.assertEqual(counts, {'produce': 1, 'validate': 0})
                    self.assertIs(core._host_operation_scope, scope)
                    self.assertFalse(core._lock._is_owned())
                    self.assertIsNone(host._installation.binding._observed_reader)
                    self.assertFalse(host._installation._store._connection.in_transaction)
                    self.assertFalse(read.done())
                    if outcome == 'cancel':
                        with patch.object(core, 'close_submission_lookup', return_value=False) as close:
                            read.cancel()
                            with self.assertRaises(asyncio.CancelledError):
                                await read
                            close.assert_called_once_with(original)
                        self.assertEqual(counts, {'produce': 1, 'validate': 0})
                    else:
                        await asyncio.sleep(0)
                        self.assertEqual(counts, {'produce': 2, 'validate': 0})
                        if outcome == 'changed':
                            installation = host._installation
                            fence = installation.binding._fences[0]
                            self.assertEqual(installation._store.compare_exchange(
                                fence.key, fence.generation, b'changed installation'),
                                fence.generation + 1)
                            with self.assertRaises(LocalStorageError):
                                await read
                            self.assertEqual(counts, {'produce': 4, 'validate': 0})
                        else:
                            with self.assertRaises(OSError) as caught:
                                await read
                            self.assertIs(caught.exception, failure)
                            self.assertEqual(counts, {'produce': 5, 'validate': 0})
                    self.assertIs(carrier._source, original)
                    self.assertIs(core._loans[original.ticket], original)
                    self.assertFalse(carrier._preparing)
                    self.assertIsNone(core._host_operation_scope)

                def refuse(*_):
                    raise failure

                with (patch.object(core, '_host_operation', allowance),
                      self.drive_payload(core, refuse)):
                    asyncio.run(run())
                self.assertEqual(entered, [scope])
                self.assertFalse(host._run_loans)
                self.assertFalse(host._physical_work)
                self.assertTrue(host.close())

    def test_incremental_saved_hash_yields_after_one_real_chunk_and_rechecks_row(self):
        from tempfile import TemporaryDirectory
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        body = b'original-bytes'
        helper = host_fixture.LocalSubmissionLookupTests()
        helper.addCleanup = self.addCleanup
        with (TemporaryDirectory() as directory,
              physical_fixture.ReaderFactsTests.file(self, body) as (_, root, _, final)):
            host, core, calls, counts, _ = helper.fixture(directory, None,
                run_reference=reference, result_name='answer', pending_saved_result=0)
            binding = host._installation.binding
            journal, store = host._installation._store, host._installation._publication_store
            namespace = 'publication_payload'
            key = 'original-saved-hash-record'
            address = store.namespaced_key(namespace, key)
            self.assertEqual(store.compare_exchange(address, None, b'original-sealed'), 0)
            self.assertTrue(store.reserve_capacity(namespace, key, len(body), 1, 64, 2))
            saved = OriginalSavedResultRead(host)
            host._saved_result_reads.append(saved)
            core._host_operation_scope = object()
            core._host_fuel_phase = 'operation'
            core._host_cleanup_depth = 0
            reader = root.open_saved_payload(final.name, final.result)
            saved._root, saved._reader = root, reader
            selection = (ByteFence(address, 0, b'original-sealed'),
                         CapacityReservation(namespace, key, len(body), 1),
                         'authority', 'material', 0, 0)

            child = _Output(core._identity, 991, 992, 4096, 'payload_record')
            descriptor = object()

            def prepare(source, active_reader, received):
                self.assertTrue(journal._connection.in_transaction)
                self.assertIs(active_reader.owner, host._installation._publication_store)
                self.assertTrue(active_reader.owner._connection.in_transaction)
                self.assertIs(received, descriptor)
                self.assertEqual(core._inputs[source.ticket].payload, b'')
                return selection

            original_call = core._call

            def check_original_row(family, operation, *args):
                code = original_call(family, operation, *args)
                if (family, operation) == ('submission', 'validate_append'):
                    _, callbacks = core._mutation_receiver(binding, publication=True)
                    self.assertIsNotNone(callbacks)
                    assert callbacks.reader is not None
                    rows = []
                    callbacks.reader.read(namespace, key, rows.append)
                    if rows[0] is None or rows[0][1].payload != b'original-sealed':
                        raise LocalStorageError('Original retained test row changed')
                return code

            async def exercise():
                task = asyncio.create_task(saved.prepare_incremental(reference, 'answer', 'jsonl', 'hash'))
                for _ in range(5):
                    await asyncio.sleep(0)
                    if reader.offset or task.done():
                        break
                if task.done():
                    task.result()
                self.assertFalse(task.done())
                self.assertFalse([call for call in calls if call[:2] == ('submission', 'retire_output')])
                self.assertIs(core._loans[saved._source.ticket], saved._source)
                self.assertEqual(reader.offset, 4)
                self.assertIsNone(reader.chunk)
                self.assertFalse(core._lock._is_owned())
                self.assertFalse(store._connection.in_transaction)
                self.assertIsNone(host._installation.binding._observed_reader)
                self.assertEqual(store.compare_exchange(address, 0, b'changed-sealed!'), 1)
                with self.assertRaises(LocalStorageError):
                    await task
                self.assertEqual(reader.offset, 4)
                self.assertIs(saved._reader, reader)
                self.assertFalse(saved._preparing)

            with (self.drive_payload(core, lambda *_: (child, descriptor)),
                  patch.object(core, '_call', side_effect=check_original_row),
                  patch.object(saved, '_prepare_payload', side_effect=prepare),
                  patch.object(saved, '_finish_payload', side_effect=AssertionError('Premature Result')),
                  patch.object(core, 'close_payload_record', return_value=True)):
                asyncio.run(exercise())
                self.assertTrue(host.close())
            self.assertEqual(counts['produce'], 3)
            self.assertFalse(host._run_loans)
            self.assertIsNone(reader.descriptor)

    def test_saved_descriptor_reservation_uses_planned_parent_without_a_metadata_copy(self):
        from tempfile import TemporaryDirectory
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        helper = host_fixture.LocalSubmissionLookupTests()
        helper.addCleanup = self.addCleanup
        failure = OSError('original next payload acquisition')
        with TemporaryDirectory(prefix='actql-saved-metadata-original-') as directory:
            host, core, _, counts, _ = helper.fixture(directory, None,
                run_reference=reference, result_name='answer')
            saved = OriginalSavedResultRead(host)
            host._saved_result_reads.append(saved)
            core._host_operation_scope = object()
            core._host_fuel_phase = 'operation'
            core._host_cleanup_depth = 0
            def refuse(*_):
                raise failure

            with (self.drive_payload(core, refuse) as drive,
                  patch.object(saved, '_prepare_payload_projection') as transfer):
                with self.assertRaises(OSError) as caught:
                    asyncio.run(saved.prepare_incremental(reference, 'answer', 'jsonl', 'original-attempt'))
            core._host_operation_scope = None
            core._host_fuel_phase = None
            self.assertIs(caught.exception, failure)
            self.assertEqual(sum(call.kwargs.get('descriptor') is True for call in drive.call_args_list), 3)
            self.assertEqual(counts, {'produce': 3, 'validate': 0})
            transfer.assert_not_called()
            source = saved._source
            self.assertIsNotNone(source)
            self.assertIs(host._projections[-1], source)
            self.assertIs(core._loans[source.ticket], source)
            self.assertIsNone(saved._projection)
            self.assertFalse(saved._preparing)
            self.assertTrue(host.close())

    def test_refused_descriptor_keeps_the_same_parent_and_child_for_cleanup(self):
        from tempfile import TemporaryDirectory
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        helper = host_fixture.LocalSubmissionLookupTests()
        helper.addCleanup = self.addCleanup
        with TemporaryDirectory() as directory:
            host, core, _, counts, _ = helper.fixture(directory, None,
                run_reference=reference, result_name='answer', pending_saved_result=0)
            saved = OriginalSavedResultRead(host)
            host._saved_result_reads.append(saved)
            core._host_operation_scope = object()
            core._host_fuel_phase = 'operation'
            core._host_cleanup_depth = 0
            child = _Output(core._identity, 991, 992, 4096, 'payload_record')
            descriptor = object()
            original_failure = LocalCoreError('original Saved physical acquisition', -32)

            def refuse(parent, reader, received):
                self.assertIs(parent, saved._source)
                self.assertIs(reader.owner, host._installation._publication_store)
                self.assertTrue(reader.owner._connection.in_transaction)
                self.assertIs(received, descriptor)
                self.assertIs(saved._record, child)
                self.assertTrue(host._installation._store._connection.in_transaction)
                raise original_failure

            with (self.drive_payload(core, lambda *_: (child, descriptor)),
                  patch.object(saved, '_prepare_payload_projection', side_effect=refuse),
                  patch.object(saved, '_finish_payload') as finish):
                with self.assertRaises(LocalCoreError) as failure:
                    asyncio.run(saved.prepare_incremental(reference, 'answer', 'jsonl', 'original'))
            self.assertIs(failure.exception, original_failure)
            finish.assert_not_called()
            source = saved._source
            self.assertIs(saved._record, child)
            self.assertIsNone(saved._projection)
            self.assertIs(host._projections[-1], source)
            self.assertIs(core._loans[source.ticket], source)
            self.assertEqual(core._inputs[source.ticket].payload, b'')
            self.assertEqual(counts['produce'], 3)
            with patch.object(core, 'close_payload_record', return_value=True) as close:
                self.assertTrue(host.close())
                close.assert_called_once_with(child)

    def test_ordinary_delivery_lookup_uses_the_yielding_original_then_never_opens_a_payload(self):
        from tempfile import TemporaryDirectory
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        helper = host_fixture.LocalSubmissionLookupTests()
        helper.addCleanup = self.addCleanup
        body = {'ref': reference, 'resultName': 'answer', 'attemptId': 'exact-saved-attempt'}
        with TemporaryDirectory() as directory:
            host, core, _, counts, _ = helper.fixture(directory, None,
                run_reference=reference, result_name='answer', pending_saved_result=2)
            scope = object()
            core._host_cleanup_depth = 0
            failure = ValueError('Original saved lookup clock refused')

            @contextmanager
            def allowance():
                core._host_operation_scope = scope
                core._host_fuel_phase = 'operation'
                try:
                    yield
                finally:
                    core._host_operation_scope = None
                    core._host_fuel_phase = None

            async def run():
                lookup = asyncio.create_task(host._open_ordinary_saved('delivery-attempt', body))
                await asyncio.sleep(0)
                carrier, = host._saved_result_reads
                source = carrier._source
                self.assertIsNotNone(source)
                self.assertEqual(counts, {'produce': 1, 'validate': 0})
                self.assertIs(core._host_operation_scope, scope)
                self.assertFalse(core._lock._is_owned())
                self.assertIsNone(host._installation.binding._observed_reader)
                self.assertFalse(host._installation._store._connection.in_transaction)
                self.assertFalse(lookup.done())
                with self.assertRaises(ValueError) as caught:
                    await lookup
                self.assertIs(caught.exception, failure)
                self.assertIs(carrier._source, source)
                self.assertIs(core._loans[source.ticket], source)
                self.assertEqual(counts, {'produce': 5, 'validate': 0})
                self.assertFalse(carrier._preparing)

            with (patch.object(core, '_host_operation', allowance),
                  patch.object(host, '_original_physical_observed_at_ms', side_effect=failure) as clock,
                  patch.object(OriginalSavedResultRead, '_prepare_payload') as payload):
                asyncio.run(run())
                clock.assert_called_once_with()
                payload.assert_not_called()
            self.assertTrue(host.close())

    def test_payload_output_uses_its_live_or_saved_original_parent_until_child_ack(self):
        for saved in (False, True):
            with self.subTest(saved=saved):
                core, parent, _, projection, calls, state, _, _, _ = (
                    export_fixture.OriginalCommitStoreCallerTests.bridge(self))
                if saved:
                    parent = _Output(core._identity, parent.ticket, parent.handle,
                                     parent.limit, 'submission_lookup')
                    core._loans[parent.ticket] = parent
                    projection = OriginalCommitProjection.from_saved_read(
                        core, parent, 31, cleanup=lambda: state['cleanup'])
                holder = OriginalSDKDeliveryStore.__new__(OriginalSDKDeliveryStore)
                holder._core = core
                holder._observation = SimpleNamespace(_projection=projection)
                holder._workspace_cleanup = lambda: state['cleanup']
                holder._payload_outputs, holder._uncertain_payload = {}, {}
                request = _Input(core._identity, 99, 91, 0)
                output = holder._reserve_payload_output(request)
                self.assertIs(holder._payload_outputs[request.ticket], output)
                self.assertIs(core._loans[output.ticket], output)
                self.assertIs(core._loans[parent.ticket], parent)
                self.assertFalse(holder._uncertain_payload)
                reserves = [args for family, name, args in calls
                            if family == 'publication_commit_export' and name == 'reserve']
                self.assertEqual(len(reserves), 1)
                self.assertEqual(reserves[0][0], parent.handle)
                with self.assertRaisesRegex(RuntimeError, 'cleanup is pending'):
                    holder._reserve_payload_output(request)
                state['cleanup'] = False
                self.assertFalse(holder._close_payload_output(request.ticket))
                self.assertIs(holder._payload_outputs[request.ticket], output)
                state['cleanup'] = True
                self.assertTrue(holder._close_payload_output(request.ticket))
                self.assertNotIn(output.ticket, core._loans)
                self.assertIs(core._loans[parent.ticket], parent)
                self.assertFalse(projection.pending_outputs)

    def test_partial_saved_projection_returns_before_dependent_store_workspace(self):
        from types import SimpleNamespace
        calls = []
        pending = [object()]
        ready = [False]
        class Projection:
            def close(self):
                calls.append('projection')
                if not ready[0]:
                    return False
                pending.clear()
                return True
        class Store:
            def close(self):
                calls.append('store')
                return not pending
        host = SimpleNamespace(_core=SimpleNamespace(_closing=False))
        saved = OriginalSavedResultRead(host)
        saved._projection, saved._delivery = Projection(), Store()
        self.assertFalse(saved.close())
        self.assertEqual(calls, ['projection'])
        self.assertFalse(saved._closed)
        ready[0] = True
        self.assertTrue(saved.close())
        self.assertEqual(calls, ['projection', 'projection', 'store'])
        self.assertTrue(saved._closed)

    def test_saved_projection_cannot_issue_live_publication_or_publisher_calls(self):
        files = physical_fixture.ReaderFactsTests()
        with files.file(slots=4) as (_, root, _, final):
            live_reader = files.transfer_ready(root, final)
            core, record, publisher, _, _, calls, _, _ = files.bridge(root, live_reader)
            parent = _Output(core._identity, 7, 23, 1048576, 'submission_lookup')
            core._loans[7] = parent
            saved = OriginalCommitProjection.from_saved_read(core, parent, 31, cleanup=lambda: True)
            before = len(calls)
            for action in (
                saved.count,
                saved.storage_count,
                lambda: saved.authorize_commit(publisher),
                lambda: saved.project_storage_window(0, lambda _: None),
                lambda: saved.project_index_lookup_key(lambda _: None),
            ):
                with self.assertRaises(ValueError):
                    action()
            with self.assertRaises(ValueError):
                OriginalCommitProjection.from_saved_read(core, copy.copy(parent), 31,
                                                         cleanup=lambda: True)
            self.assertEqual(len(calls), before)
            self.assertIs(core._loans[10], record)
            self.assertTrue(saved.close())

    def test_real_saved_descriptor_keeps_original_metadata_loan_and_current_refusal(self):
        files = physical_fixture.ReaderFactsTests()
        with files.file(slots=4) as (_, root, _, final):
            live_reader = files.transfer_ready(root, final)
            core, record, _, _, _, _, state, wires = files.bridge(root, live_reader)
            parent = _Output(core._identity, 7, 23, 1048576, 'submission_lookup')
            core._loans[7] = parent
            projection = OriginalCommitProjection.from_saved_read(core, parent, 31,
                                                                  cleanup=lambda: True)
            expected = root.observe_completed_reader(live_reader)
            reader = root.open_saved_payload(final.name, expected)
            while not reader.eof:
                chunk = root.read_original(reader)
                root.release_original_chunk(reader, chunk)
            facts = OriginalReaderFacts(projection, record, root, reader, 2, 7,
                'sha256:' + '1' * 64, 'sha256:' + '3' * 64,
                cleanup=lambda: state['meta_cleanup'], stopped=lambda _: True)
            with facts.serialized():
                facts.validate()
            original = facts.pending_input
            self.assertIsNotNone(original)
            self.assertEqual(len(wires), 1)
            state['snapshot'] = -32
            with self.assertRaises(LocalCoreError):
                facts.validate()
            self.assertIs(facts.pending_input, original)
            state['meta_cleanup'] = False
            self.assertFalse(facts.close())
            self.assertIsNotNone(reader.descriptor)
            state['meta_cleanup'] = True
            self.assertTrue(facts.close())
            self.assertEqual(root.observe_original(reader), expected)
            self.assertTrue(root.close_original(reader))
            self.assertTrue(projection.close())

    def test_public_cold_read_registers_same_carrier_without_selecting_a_live_run(self):
        from tempfile import TemporaryDirectory
        reference = {'namespaceId': 'local', 'authorityScopeCid': 'sha256:' + 'a' * 64,
                     'runDefinitionCid': 'sha256:' + 'd' * 64}
        helper = host_fixture.LocalSubmissionLookupTests()
        helper.addCleanup = self.addCleanup
        with TemporaryDirectory() as directory:
            host, _, _, _, _ = helper.fixture(directory, {'kind': 'missing'})
            seen = []
            async def prepare(carrier, actual_reference, name, format, attempt):
                self.assertIs(host._saved_result_reads[-1], carrier)
                self.assertFalse(host._run_loans)
                self.assertFalse(host._prepared_inputs)
                seen.append((carrier, actual_reference, name, format, attempt))
                return httpx.Response(200, content=b'{"n":1}\n')
            with patch.object(OriginalSavedResultRead, 'prepare_incremental', prepare), patch.object(
                    host, '_select_original_run', side_effect=AssertionError('cold is not live')):
                response = asyncio.run(host._open_ordinary_saved('read', {
                    'ref': reference, 'resultName': 'answer', 'format': 'jsonl', 'attemptId': 'original-read'}))
            self.assertEqual(response.content, b'{"n":1}\n')
            self.assertEqual(seen[0][1:], (reference, 'answer', 'jsonl', 'original-read'))
            response.close()
            self.assertTrue(host.close())

    def test_failed_cold_preparation_remains_in_same_host_cleanup_inventory(self):
        from tempfile import TemporaryDirectory
        helper = host_fixture.LocalSubmissionLookupTests()
        helper.addCleanup = self.addCleanup
        with TemporaryDirectory() as directory:
            host, _, _, _, _ = helper.fixture(directory, {'kind': 'missing'})
            calls = []
            async def fail(carrier, *args):
                calls.append(carrier)
                raise OSError('same original supplier failure')
            with patch.object(OriginalSavedResultRead, 'prepare_incremental', fail):
                with self.assertRaises(OSError):
                    asyncio.run(host._open_ordinary_saved('read', {'ref': {}, 'resultName': 'answer',
                        'format': 'jsonl', 'attemptId': 'original-failure'}))
            self.assertEqual(len(calls), 1)
            self.assertIs(host._saved_result_reads[0], calls[0])
            self.assertFalse(host._run_loans)
            self.assertTrue(host.close())


if __name__ == '__main__':
    unittest.main()
