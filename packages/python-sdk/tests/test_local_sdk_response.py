"""Actual File-backed stream with scalar Core/sink/terminal doubles; public0."""
import asyncio
import copy
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from actql_sdk._local_files import LocalFileRoot, LocalFileError
from actql_sdk._local_saved_read import OriginalSavedResultRead
from actql_sdk._local_sdk_payload_reader import OriginalSDKPayloadReader
from actql_sdk._local_sdk_response import OriginalLocalSDKResponseStream
from actql_sdk._local_storage import LocalStorageCommitUnknown
from local_abi_declaration_fixture import saved_descriptor_fixture
import test_local_reader_facts as files_fixture
import test_local_sdk_payload_reader as payload_fixture


class LocalSDKResponseTests(unittest.IsolatedAsyncioTestCase):
    def bridge(self, root, final):
        helper = payload_fixture.SDKPayloadReaderTests()
        helper.addCleanup = self.addCleanup
        holder, store, core, request, first, fact, initial_clock, state, calls = helper.bridge(root, final)
        reader = OriginalSDKPayloadReader(holder, request, initial_clock, fact)
        host = SimpleNamespace(_core=core, _inputs=[], _response_streams=set(),
                               _nominal=lambda: None, _active=lambda: None,
                               _configuration=SimpleNamespace(handle=holder._observation._projection._configuration),
                               _original_physical_observed_at_ms=lambda: 1791849606000)
        stream = OriginalLocalSDKResponseStream(host, reader)
        stream._operation = lambda: core._host_operation()
        self.enterContext(patch.object(holder, 'check_live_return'))
        return stream, host, reader, holder, store, core, request, first, state, calls

    async def test_common_live_return_refusal_precedes_delivery_acceptance(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, _, request, _, _, calls = self.bridge(root, final)
            holder.check_live_return.side_effect = ValueError('Original Local Run control changed')
            try:
                with (patch.object(holder, 'persist_original_terminal') as terminal,
                      self.assertRaisesRegex(ValueError, 'Run control changed')):
                    await anext(stream.__aiter__())
                terminal.assert_not_called()
                holder.check_live_return.assert_called_once_with(request, host._configuration.handle)
                self.assertIsNotNone(reader._output)
                self.assertFalse(any(name == 'confirm_sdk_payload_chunk' for name, _ in calls))
            finally:
                await stream.aclose()
                self.assertTrue(holder.close())

    async def test_live_public_terminal_checks_common_after_fd_return_before_first_retirement(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, _, request, first, _, _ = self.bridge(root, final)
            stream._attached = True
            stream._bind_public_terminal()
            try:
                with patch.object(holder, 'persist_original_terminal'):
                    chunks = [chunk async for chunk in stream]
                self.assertEqual([chunk for chunk in chunks if chunk], [b'{"n":1}\n', b'\x1e'])
                self.assertFalse(reader._closed)
                def observe(original_request, config):
                    self.assertIs(original_request, request)
                    self.assertEqual(config, host._configuration.handle)
                    self.assertTrue(reader._closed)
                    self.assertIsNone(reader._reader)
                    self.assertIs(holder.original_first_output(request), first)
                holder.check_live_return.reset_mock()
                holder.check_live_return.side_effect = observe
                stream._finish_public_terminal()
                holder.check_live_return.assert_called_once()
                self.assertTrue(stream._closed)
                self.assertNotIn(request.ticket, holder._first_outputs)
            finally:
                await stream.aclose()
                self.assertTrue(holder.close())

    async def test_bytes_acceptance_precedes_terminal_and_eof_follows_saved_observation(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, _, request, _, _, calls = self.bridge(root, final)
            terminal = []
            def saved(original, clock):
                self.assertIs(original, request)
                self.assertIsNone(reader._output)
                self.assertIsNone(reader._chunk)
                self.assertTrue(reader._reader.eof)
                terminal.append(clock)
            with patch.object(holder, 'persist_original_terminal', side_effect=saved):
                chunks = [chunk async for chunk in stream]
            # Empty progress polls carry no bytes. Their position is not a
            # delivery acknowledgement; the exact payload and final marker are.
            self.assertEqual(chunks.count(b''), 2)
            self.assertEqual([chunk for chunk in chunks if chunk], [b'{"n":1}\n', b'\x1e'])
            self.assertEqual(terminal, [1791849606000])
            # Confirmation was handled by the underlying scalar fixture; EOF
            # is qualified only by the explicit saved-observation test double.
            self.assertIsNone(reader._output)
            await stream.aclose()
            self.assertNotIn(stream, host._response_streams)
            self.assertTrue(holder.close())

    async def test_commit_unknown_has_no_marker_and_no_automatic_retry(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, _, holder, store, _, _, _, _, _ = self.bridge(root, final)
            chunks = []
            with patch.object(holder, 'persist_original_terminal', side_effect=LocalStorageCommitUnknown(store)) as commit:
                with self.assertRaises(LocalStorageCommitUnknown):
                    async for chunk in stream: chunks.append(chunk)
                self.assertEqual(commit.call_count, 1)
                self.assertNotIn(b'\x1e', chunks)
                with self.assertRaises(RuntimeError): stream.__aiter__()
                await stream.aclose()
                self.assertEqual(commit.call_count, 1)
            self.assertNotIn(stream, host._response_streams)
            self.assertTrue(holder.close())

    async def test_control_turn_runs_between_delivery_advances_outside_operation(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, _, reader, holder, _, core, _, _, _, calls = self.bridge(root, final)
            original_operation = core._host_operation
            depth, observed = [0], []

            @contextmanager
            def operation():
                with original_operation():
                    depth[0] += 1
                    try:
                        yield
                    finally:
                        depth[0] -= 1

            def control():
                observed.append((depth[0], core._lock._is_owned(), stream._reading,
                                 reader._output is not None,
                                 any(name == 'confirm_sdk_payload_chunk' for name, _ in calls)))

            try:
                asyncio.get_running_loop().call_soon(control)
                with patch.object(core, '_host_operation', operation), patch.object(holder, 'persist_original_terminal'):
                    chunks = [chunk async for chunk in stream]
                await asyncio.sleep(0)
                self.assertEqual(observed, [(0, False, True, True, False)])
                self.assertEqual([chunk for chunk in chunks if chunk], [b'{"n":1}\n', b'\x1e'])
            finally:
                await stream.aclose()
                self.assertTrue(holder.close())

    async def test_control_cancel_before_delivery_keeps_unconfirmed_child_until_ack(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, core, _, first, state, calls = self.bridge(root, final)
            delivered, offered = [], []

            async def consume():
                async for chunk in stream:
                    delivered.append(chunk)

            task = asyncio.create_task(consume())

            def control():
                if not task.done():
                    offered.append((reader._output, reader._chunk))
                    state['cleanup'] = False
                    task.cancel()

            asyncio.get_running_loop().call_soon(control)
            try:
                with patch.object(holder, 'persist_original_terminal') as commit:
                    with self.assertRaises(asyncio.CancelledError):
                        await task
                    self.assertEqual(delivered, [])
                    self.assertEqual(len(offered), 1)
                    child, source = offered[0]
                    self.assertIsNotNone(child)
                    self.assertIsNotNone(source)
                    self.assertFalse(stream._reading)
                    self.assertFalse(any(name == 'confirm_sdk_payload_chunk' for name, _ in calls))
                    with self.assertRaisesRegex(RuntimeError, 'cleanup is pending'):
                        await stream.aclose()
                    self.assertIs(reader._output, child)
                    self.assertIs(reader._chunk, source)
                    self.assertIs(core._inputs[child.ticket].source, source.data)
                    self.assertIs(core._loans[child.ticket], child)
                    self.assertIs(core._loans[first.ticket], first)
                    self.assertIn(stream, host._response_streams)
                    state['cleanup'] = True
                    await stream.aclose()
                    self.assertNotIn(stream, host._response_streams)
                    self.assertNotIn(child.ticket, core._loans)
                    self.assertNotIn(first.ticket, core._loans)
                    commit.assert_not_called()
            finally:
                state['cleanup'] = True
                await stream.aclose()
                self.assertTrue(holder.close())

    async def test_close_during_control_turn_refuses_delivery_without_confirming(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, _, _, _, _, calls = self.bridge(root, final)
            close_results, delivered = [], []

            def control():
                close_results.append(stream._close())

            async def consume():
                async for chunk in stream:
                    delivered.append(chunk)

            task = asyncio.create_task(consume())
            asyncio.get_running_loop().call_soon(control)
            try:
                with patch.object(holder, 'persist_original_terminal') as commit:
                    with self.assertRaisesRegex(RuntimeError, 'response is closing'):
                        await task
                    self.assertEqual(close_results, [False])
                    self.assertEqual(delivered, [])
                    self.assertFalse(stream._reading)
                    self.assertIsNotNone(reader._output)
                    self.assertIn(stream, host._response_streams)
                    self.assertFalse(any(name == 'confirm_sdk_payload_chunk' for name, _ in calls))
                    await stream.aclose()
                    self.assertNotIn(stream, host._response_streams)
                    commit.assert_not_called()
            finally:
                await stream.aclose()
                self.assertTrue(holder.close())

    async def test_interrupted_yield_does_not_confirm_or_commit_and_close_retries_original(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, core, _, first, state, _ = self.bridge(root, final)
            iterator = stream.__aiter__()
            with patch.object(holder, 'confirm_original_chunk', side_effect=AssertionError('No sink acceptance')) as confirm, patch.object(holder, 'persist_original_terminal', side_effect=AssertionError('No terminal write')) as commit:
                self.assertEqual(await iterator.__anext__(), b'')
                child = reader._output
                state['cleanup'] = False
                with self.assertRaises(RuntimeError): await stream.aclose()
                self.assertIs(core._loans[child.ticket], child)
                self.assertIs(core._loans[first.ticket], first)
                self.assertIn(stream, host._response_streams)
                state['cleanup'] = True
                await stream.aclose()
                await stream.aclose()
                self.assertEqual(confirm.call_count, 0)
                self.assertEqual(commit.call_count, 0)
            self.assertTrue(holder.close())
            with self.assertRaises(ValueError): copy.copy(stream).__aiter__()


    async def test_explicit_reader_close_stops_then_cancels_same_attempt_once(self):
        files = files_fixture.ReaderFactsTests()
        for loss in (False, True):
            with self.subTest(loss=loss), files.file(b'[{"n":1}]') as (_, root, _, final):
                stream, _, reader, holder, store, core, request, _, _, _ = self.bridge(root, final)
                stream._operation = core._host_operation
                iterator = stream.__aiter__()
                self.assertEqual(await anext(iterator), b'')
                calls = []

                def write(original_request, clock, *, cancelled):
                    self.assertIs(original_request, request)
                    self.assertTrue(cancelled)
                    self.assertTrue(reader._closed)
                    self.assertIsNone(reader._reader)
                    self.assertIsNone(reader._output)
                    calls.append(('write', original_request, clock))
                    if loss:
                        raise LocalStorageCommitUnknown(store)

                def observe(original_request):
                    self.assertTrue(reader._closed)
                    calls.append(('observe', original_request))

                stream._request_reader_cancellation()
                with patch.object(holder, 'persist_original_terminal', side_effect=write), \
                     patch.object(holder, 'observe_original_terminal', side_effect=observe), \
                     patch.object(holder, 'confirm_original_chunk') as confirm:
                    await stream.aclose()
                    await stream.aclose()
                    self.assertEqual(confirm.call_count, 0)
                self.assertEqual([call[0] for call in calls], ['write', 'observe'] if loss else ['write'])
                self.assertIs(calls[0][1], request)
                if loss:
                    self.assertIs(calls[1][1], calls[0][1])
                self.assertTrue(holder.close())

    async def test_refused_reader_physical_stop_never_attempts_terminal_write(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, _, reader, holder, _, core, _, _, _, _ = self.bridge(root, final)
            stream._operation = core._host_operation
            iterator = stream.__aiter__()
            self.assertEqual(await anext(iterator), b'')
            stream._request_reader_cancellation()
            with patch.object(reader, 'close', return_value=False), \
                 patch.object(holder, 'persist_original_terminal') as write:
                with self.assertRaises(RuntimeError):
                    await stream.aclose()
                self.assertEqual(write.call_count, 0)
            with patch.object(holder, 'persist_original_terminal') as write:
                await stream.aclose()
                self.assertEqual(write.call_count, 1)
            self.assertTrue(holder.close())

    async def test_saved_response_close_releases_same_area_before_next_saved_read(self):
        # Actual directory custody and stream/payload close; scalar Core ports
        # isolate this lifetime edge, not a complete installed Saved admission.
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final), TemporaryDirectory() as directory:
            stream, host, reader, holder, _, _, _, _, _, _ = self.bridge(root, final)
            results = LocalFileRoot(Path(directory), max_files=2, max_chunk_bytes=4)
            area = results.create_area('saved-original-area')
            results.open_area(area)
            identity = results.observe_area(area)
            saved = OriginalSavedResultRead(host)
            saved._area = area
            host._installation = SimpleNamespace(_results=results)
            host._saved_result_reads = [saved]
            try:
                with self.assertRaises(LocalFileError):
                    results.restore_area(area.name, identity)
                # The production saved caller must bind this SAME carrier.
                # No new area, copied holder or cleanup callback is supplied.
                host._response_streams.discard(stream)
                stream = OriginalLocalSDKResponseStream(host, reader, saved_read=saved)
                await stream.aclose()
                self.assertTrue(saved._closed)
                self.assertIsNone(saved._area)
                self.assertNotIn(saved, host._saved_result_reads)
                self.assertNotIn(stream, host._response_streams)
                restored = results.restore_area(area.name, identity)
                self.assertEqual(results.observe_area(restored), identity)
                self.assertTrue(results.close_area(restored))
            finally:
                await stream.aclose()
                self.assertTrue(saved.close())
                self.assertTrue(holder.close())
                self.assertTrue(results.close())

    async def test_pending_saved_area_keeps_same_stream_and_skips_returned_payload_children(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final), TemporaryDirectory() as directory:
            stream, host, reader, holder, _, _, _, _, _, _ = self.bridge(root, final)
            results = LocalFileRoot(Path(directory), max_files=2, max_chunk_bytes=4)
            area = results.create_area('pending-saved-area')
            results.open_area(area)
            identity = results.observe_area(area)
            saved = OriginalSavedResultRead(host)
            saved._area = area
            host._installation = SimpleNamespace(_results=results)
            host._saved_result_reads = [saved]
            host._response_streams.discard(stream)
            stream = OriginalLocalSDKResponseStream(host, reader, saved_read=saved)
            try:
                with patch.object(results, 'close_area', return_value=False) as close_area:
                    with self.assertRaises(RuntimeError):
                        await stream.aclose()
                    close_area.assert_called_once_with(area)
                self.assertTrue(stream._payload_closed)
                self.assertFalse(stream._closed)
                self.assertIs(stream._saved_read, saved)
                self.assertIs(saved._area, area)
                self.assertIn(saved, host._saved_result_reads)
                self.assertIn(stream, host._response_streams)
                with self.assertRaises(LocalFileError):
                    results.restore_area(area.name, identity)
                with patch.object(reader, 'close', side_effect=AssertionError('Returned child must not repeat')):
                    await stream.aclose()
                    await stream.aclose()
                self.assertTrue(saved._closed)
                self.assertNotIn(saved, host._saved_result_reads)
                self.assertNotIn(stream, host._response_streams)
            finally:
                await stream.aclose()
                self.assertTrue(saved.close())
                self.assertTrue(holder.close())
                self.assertTrue(results.close())

    async def test_saved_response_refuses_copied_foreign_or_unregistered_parent_before_retention(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, _, _, _, _, _ = self.bridge(root, final)
            saved = OriginalSavedResultRead(host)
            foreign = OriginalSavedResultRead(SimpleNamespace(_core=host._core))
            host._saved_result_reads = [saved, foreign]
            before = set(host._response_streams)
            for candidate in (copy.copy(saved), foreign, OriginalSavedResultRead(host)):
                with self.assertRaises(ValueError):
                    OriginalLocalSDKResponseStream(host, reader, saved_read=candidate)
                self.assertEqual(host._response_streams, before)
                self.assertFalse(reader._closed)
            await stream.aclose()
            self.assertTrue(holder.close())

    async def test_saved_parent_retires_after_reader_ack_and_allows_sequential_area_restore(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]', slots=4) as (_, root, _, final):
            created = root.create_area('saved-area')
            identity = created.identity
            self.assertTrue(root.close_area(created))
            area = root.restore_area('saved-area', identity)
            stream, host, reader, holder, _, _, request, _, state, _ = self.bridge(root, final)
            saved = OriginalSavedResultRead(host)
            saved._area = area
            host._installation = SimpleNamespace(_results=root)
            host._saved_result_reads = [saved]
            host._response_streams.discard(stream)
            stream = OriginalLocalSDKResponseStream(host, reader, saved_read=saved)
            close_original = saved.close
            closed = []
            def close_parent():
                self.assertTrue(reader._closed)
                self.assertNotIn(request.ticket, holder._payload_reader_borrows)
                acknowledged = close_original()
                if acknowledged:
                    closed.append(area)
                return acknowledged
            try:
                # This scalar fixture owns only the area/cleanup path. The
                # separately exercised Saved transfer has its actual Store.
                with (patch.object(saved, 'close', side_effect=close_parent),
                      patch.object(saved, '_check_transfer_current')):
                    iterator = stream.__aiter__()
                    self.assertEqual(await anext(iterator), b'')
                    with self.assertRaises(LocalFileError):
                        root.restore_area('saved-area', identity)
                    state['cleanup'] = False
                    with self.assertRaises(RuntimeError):
                        await stream.aclose()
                    self.assertEqual(closed, [])
                    self.assertIn(stream, host._response_streams)
                    self.assertIs(root._areas[id(area)], area)
                    state['cleanup'] = True
                    await stream.aclose()
                    await stream.aclose()
                self.assertEqual(closed, [area])
                self.assertNotIn(saved, host._saved_result_reads)
                self.assertNotIn(stream, host._response_streams)
                restored = root.restore_area('saved-area', identity)
                self.assertIsNot(restored, area)
                self.assertEqual(restored.identity, identity)
                self.assertTrue(root.close_area(restored))
            finally:
                state['cleanup'] = True
                await stream.aclose()
                self.assertTrue(saved.close())
                self.assertTrue(holder.close())

    async def test_partial_parent_close_does_not_reuse_retired_transport_inputs(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, _, _, _, _, _ = self.bridge(root, final)
            saved = OriginalSavedResultRead(host)
            host._saved_result_reads = [saved]
            host._response_streams.discard(stream)
            stream = OriginalLocalSDKResponseStream(host, reader, saved_read=saved)
            close_original = saved.close
            calls = []
            def close_parent():
                self.assertTrue(reader._closed)
                calls.append(reader)
                return False if len(calls) == 1 else close_original()
            with patch.object(saved, 'close', side_effect=close_parent), patch.object(
                    holder, 'close_original_first', wraps=holder.close_original_first) as close_first:
                with self.assertRaises(RuntimeError):
                    await stream.aclose()
                self.assertIn(stream, host._response_streams)
                self.assertTrue(stream._payload_closed)
                self.assertIs(stream._saved_read, saved)
                await stream.aclose()
                await stream.aclose()
                close_first.assert_called_once()
            self.assertEqual(calls, [reader, reader])
            self.assertNotIn(saved, host._saved_result_reads)
            self.assertNotIn(stream, host._response_streams)
            self.assertTrue(holder.close())

    async def test_trapped_saved_input_retires_original_before_returning_payload_loans(self):
        files = files_fixture.ReaderFactsTests()
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            stream, host, reader, holder, _, core, request, first, _, _ = self.bridge(root, final)
            saved = OriginalSavedResultRead(host)
            host._saved_result_reads = [saved]
            host._response_streams.discard(stream)
            stream = OriginalLocalSDKResponseStream(host, reader, saved_read=saved)
            original_call = core._call
            events = []
            current = holder._observation._binding._current
            wire = saved_descriptor_fixture(b'{"revision":"0","state":"intent"}')
            loss = OSError('Original Saved Read return lost')

            def lose_return(_):
                raise loss

            memory = SimpleNamespace(data_len=lambda _: 8 + len(wire),
                                     read=lambda _, start, end: wire[start - 8:end - 8])
            callbacks = SimpleNamespace(reader=SimpleNamespace(check_unchanged=lose_return),
                                        failure=None)

            def call(family, name, *args):
                if (family, name) == ('submission', 'reserve'):
                    return 10001
                if (family, name) == ('submission', 'advance_saved_read'):
                    self.assertEqual(args[:3], (source.handle, current.handle,
                                               core._pending_saved_descriptors[source.ticket]))
                    events.append(('advance', source))
                    return len(wire) << 32 | 8
                if (family, name) == ('submission', 'close'):
                    self.assertEqual(args, (source.handle,))
                    self.assertEqual(core._cleanup(descriptor), 0)
                    events.append(('source', source))
                    return core._cleanup(source.ticket)
                if (family, name) == ('publication_commit_export', 'close') and args == (first.handle,):
                    events.append(('first-output', first))
                    if ('terminal', source) not in events:
                        return -33
                return original_call(family, name, *args)

            def begin(original):
                self.assertIs(original, source)
                self.assertIs(core._loans[source.ticket], source)
                self.assertEqual(core._pending_saved_descriptors, {source.ticket: descriptor})
                self.assertIs(core._inputs[descriptor], pending_input)
                self.assertNotIn(descriptor, core._loans)
                events.append(('terminal', original))

            with patch.object(core, '_call', side_effect=call), patch.object(
                    core, 'begin_saved_read_cleanup', side_effect=begin):
                core._pending_saved_descriptors = {}
                source = core.reserve_submission_projection(31, request, 13, cleanup=lambda: True)
                saved._source = source
                host._projections = [source]
                host._append_sources = {}
                with (patch.object(core, '_host_current_ready', return_value=callbacks),
                      patch.object(core, '_closed_publisher_memory', return_value=True),
                      patch.object(core, '_bulk_memory_current'),
                      patch.object(core, '_exports', {'memory': memory}, create=True),
                      patch.object(core, '_store', object(), create=True)):
                    with self.assertRaises(OSError) as caught:
                        core.advance_saved_read_operation(source, current, descriptor=True)
                self.assertIs(caught.exception, loss)
                descriptor = core._pending_saved_descriptors[source.ticket]
                pending_input = core._inputs[descriptor]
                core._closing = True
                try:
                    await stream.aclose()
                    self.assertEqual(events, [('advance', source), ('terminal', source),
                                              ('first-output', first), ('terminal', source),
                                              ('source', source)])
                    self.assertNotIn(first.ticket, core._loans)
                    self.assertNotIn(source.ticket, core._loans)
                    self.assertNotIn(descriptor, core._inputs)
                    self.assertNotIn(descriptor, core._released)
                    self.assertEqual(core._pending_saved_descriptors, {})
                    self.assertTrue(saved._closed)
                    self.assertNotIn(stream, host._response_streams)
                finally:
                    if not stream._closed:
                        await stream.aclose()
                    self.assertTrue(holder.close())

    async def test_partial_saved_payload_constructor_keeps_cleanup_when_core_is_closing(self):
        # Exercise the actual partial payload constructor and response carrier;
        # the explicit Core port refuses binding after entering closing state.
        from actql_sdk._local_product import InstalledLocalHost
        from actql_sdk._local_sdk_payload_reader import SDKPayloadReaderCleanupPending
        files = files_fixture.ReaderFactsTests()
        helper = payload_fixture.SDKPayloadReaderTests()
        helper.addCleanup = self.addCleanup
        with files.file(b'[{"n":1}]') as (_, root, _, final):
            holder, _, core, request, first, fact, clock, state, _ = helper.bridge(root, final)
            host = SimpleNamespace(_core=core, _inputs=[], _response_streams=set(),
                                   _saved_result_reads=[], _closing=False,
                                   _installation=object(), _nominal=lambda: None)
            host._active = lambda: InstalledLocalHost._active(host)
            saved = OriginalSavedResultRead(host)
            host._saved_result_reads.append(saved)
            original_call = core._call
            def closing_bind(family, name, *args):
                if name == 'bind_sdk_payload_record':
                    core._closing = True
                    state['binding_status'] = -32
                return original_call(family, name, *args)
            stream = None
            try:
                with patch.object(core, '_call', side_effect=closing_bind), patch(
                        'actql_sdk._local_files.os.open',
                        side_effect=AssertionError('Refused binding cannot open a payload')):
                    with self.assertRaises(SDKPayloadReaderCleanupPending) as issue:
                        OriginalSDKPayloadReader(holder, request, clock, fact)
                partial = issue.exception.cleanup_reader
                self.assertTrue(core._closing)
                self.assertIs(holder._payload_reader_borrows[request.ticket], partial)
                self.assertIsNone(partial._reader)
                with self.assertRaises(ValueError):
                    saved._ensure_active()
                stream = OriginalLocalSDKResponseStream(host, partial, saved_read=saved)
                self.assertIs(stream._reader, partial)
                self.assertIs(stream._saved_read, saved)
                self.assertIn(stream, host._response_streams)
                self.assertIs(core._loans[first.ticket], first)
                await stream.aclose()
                self.assertTrue(partial._closed)
                self.assertTrue(saved._closed)
                self.assertNotIn(stream, host._response_streams)
                self.assertNotIn(saved, host._saved_result_reads)
            finally:
                if stream is not None:
                    await stream.aclose()
                for partial in tuple(holder._payload_reader_borrows.values()):
                    self.assertTrue(partial.close())
                self.assertTrue(holder.close())
