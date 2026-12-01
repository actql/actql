"""Normal saved-Result caller over the existing Core, Store and File Owners."""
from __future__ import annotations

import asyncio as _asyncio
from collections.abc import Callable
from typing import TYPE_CHECKING, TypeVar

import httpx

from ._local_commit_projection import OriginalCommitProjection
from ._local_core import _Output, _SavedPayloadDescriptor, _Workspace
from ._local_files import (LocalAreaAcquisitionError, LocalFileRoot,
    LocalOriginalAcquisitionError, _AllocationArea, _OriginalFileReader)
from ._local_reader_facts import OriginalReaderFacts
from ._local_sdk_delivery_storage import OriginalSDKDeliveryStore, SDKDeliveryStorageCleanupPending
from ._local_sdk_payload_reader import OriginalSDKPayloadReader, SDKPayloadReaderCleanupPending
from ._local_sdk_response import OriginalLocalSDKResponseStream
from ._local_response import OriginalLocalResponseStream
from ._local_storage import ByteFence, CapacityReservation, _NamespaceReader
from ._local_store_reconciliation import OriginalStoreReconciliation

if TYPE_CHECKING:
    from ._local_product import InstalledLocalHost

_T = TypeVar('_T')
_SavedPayloadSelection = tuple[ByteFence, CapacityReservation, str, str, int, int]
_SavedPayloadBorrow = tuple[_Output, _SavedPayloadDescriptor]


class OriginalSavedResultRead:
    """One operation's actual acquired children, never a replacement Run/plan.

    Register this carrier before prepare. Partial callbacks keep the same
    handles through explicit child-first cleanup; no acquisition or Store write
    is repeated after failure. Durable record/capacity facts are reobserved from
    the same installation; copied metadata alone supplies no authority or ACK.
    """
    def __init__(self, host: InstalledLocalHost) -> None:
        self._host, self._original = host, self
        self._source: _Output | None = None
        self._source_closed = False
        self._projection: OriginalCommitProjection | None = None
        self._record: _Output | None = None
        self._area: _AllocationArea | None = None
        self._root: LocalFileRoot | None = None
        self._reader: _OriginalFileReader | None = None
        self._small_payload_workspace: _Workspace | None = None
        self._fact: OriginalReaderFacts | None = None
        self._observation: OriginalStoreReconciliation | None = None
        self._delivery: OriginalSDKDeliveryStore | None = None
        self._payload_selection: _SavedPayloadSelection | None = None
        self._return_deadline: int | None = None
        self._preparing = self._closing = self._closed = False

    def _current(self, action: Callable[[], _T],
                 selection: _SavedPayloadSelection | None = None, *,
                 finish: Callable[[], None] | None = None) -> _T:
        host = self._host
        installation = host._active()
        source = self._source
        if (self._closing or self._source_closed or source is None
                or finish is not None and selection is None):
            raise ValueError('Original saved Result read is unavailable')
        result: list[_T] = []
        installation_publication = installation._publication_store
        if installation_publication is None:
            raise ValueError('Original saved Result physical installation is unavailable')

        def inspect(current: _Output, reader: _NamespaceReader) -> None:
            self._ensure_active()
            host._core.validate_submission_lookup(source, current)
            self._ensure_active()
            if selection is not None:
                _, capacity, _, _, _, _ = selection
                if (reader.read_reserved_capacity is None
                        or reader.read_reserved_capacity(reader, capacity.namespace, capacity.key) != capacity):
                    raise ValueError('Changed original saved payload reservation')
            result.append(action())
            self._ensure_active()
            if finish is not None:
                if reader.check_unchanged is None:
                    raise ValueError('Original Saved terminal read is unavailable')
                unchanged = reader.check_unchanged
                unchanged(reader)
                finish()
                unchanged(reader)

        ordinary = installation_publication._ordinary
        installation.binding.inspect_publication(
            inspect, _sample_stamp=ordinary, _closed_read=ordinary and finish is None)
        if len(result) != 1:
            raise ValueError('Incomplete original saved Result current observation')
        return result[0]

    def _check_transfer_current(self, *, finish: Callable[[], None] | None = None) -> None:
        host = self._host
        with host._core._lock:
            root, reader, selection = self._root, self._reader, self._payload_selection
            source, deadline = self._source, self._return_deadline
            if (root is None or reader is None or selection is None
                    or source is None or deadline is None):
                raise ValueError('Original saved Result transfer is unavailable')
            if host._original_physical_observed_at_ms() >= deadline:
                raise ValueError('Original saved Result return context expired')
            def observe() -> None:
                root.observe_original(reader)
                if self._source is not source or self._return_deadline != deadline:
                    raise ValueError('Original saved Result return context changed')

            self._current(observe, selection, finish=finish)
            if (finish is None and (self._source is not source or self._return_deadline != deadline)
                    or host._original_physical_observed_at_ms() >= deadline):
                raise ValueError('Original saved Result expired during its return observation')

    def _ensure_active(self) -> None:
        self._host._active()
        if self._original is not self or self._closing or self._source_closed:
            raise ValueError('Copied, closing or retired original saved Result read')

    def _prepare_turn(self, scope: object) -> None:
        self._ensure_active()
        core = self._host._core
        if (not self._preparing or core._host_operation_scope is not scope
                or core._host_fuel_phase != 'operation' or core._host_cleanup_depth):
            raise ValueError('Original saved Result operation changed')

    def _ensure_physical_preparation(self) -> None:
        host = self._host
        installation, configuration = host._active(), host._configuration
        if configuration is None or not configuration.sdk:
            raise ValueError('Original saved Result configuration is unavailable')
        if installation._store is None or installation._results is None:
            raise ValueError('Original saved Result physical installation is unavailable')

    async def _prepare_incremental_metadata(
            self, scope: object, reference: object, name: str,
            format: str, attempt_id: str,
            finish: Callable[[_Output, _NamespaceReader, _SavedPayloadBorrow | None], _T],
            *, descriptor: bool) -> _T:
        host = self._host
        core = host._core
        accepted: list[_T] = []

        def drive(reader: _NamespaceReader, current: _Output) -> None:
            progress, payload = core.advance_saved_read_operation(
                source, current, descriptor=descriptor)
            if progress == 0:
                accepted.append(finish(source, reader, payload))

        async with host._operation_lock():
            self._prepare_turn(scope)
            self._ensure_physical_preparation()
            operation = 'read' if descriptor else 'delivery-attempt'
            source = host._reserve_original_result_read(reference, name, format, attempt_id, operation)
            self._source = source
            self._inspect_preparation(drive)
            if accepted:
                return accepted[0]

        while True:
            await _asyncio.sleep(0)
            async with host._operation_lock():
                self._prepare_turn(scope)
                progress, _ = core.advance_saved_read_operation(source, descriptor=descriptor)
                if progress == 2:
                    self._inspect_preparation(drive)
                    if accepted:
                        return accepted[0]

    def _inspect_preparation(
            self, consume: Callable[[_NamespaceReader, _Output], None]) -> None:
        installation = self._host._active()
        publication = installation._publication_store
        if publication is None:
            raise ValueError('Original saved Result physical installation is unavailable')
        installation.binding.inspect_publication(
            lambda current, reader: consume(reader, current),
            _sample_stamp=publication._ordinary, _closed_read=publication._ordinary)

    async def prepare_incremental(self, reference: object, name: str, format: str,
                                  attempt_id: str) -> httpx.Response:
        self._ensure_active()
        host, core = self._host, self._host._core
        scope = core._host_operation_scope
        if self._preparing or self._source is not None or scope is None:
            raise ValueError('Original saved Result incremental preparation is unavailable')
        self._preparing = True
        try:
            def finish(source: _Output, original: _NamespaceReader,
                       payload: _SavedPayloadBorrow | None) -> _SavedPayloadSelection:
                if payload is None:
                    raise ValueError('Original Saved Read did not return its payload descriptor')
                self._record, descriptor = payload
                return self._prepare_payload_projection(source, original, descriptor)

            selection = await self._prepare_incremental_metadata(
                scope, reference, name, format, attempt_id, finish, descriptor=True)
            source = self._source
            assert source is not None
            reader = self._reader
            assert reader is not None
            if self._small_payload_workspace is not None:
                await _asyncio.sleep(0)
            else:
                while not reader.eof:
                    async with host._operation_lock():
                        self._prepare_turn(scope)
                        self._hash_next_original_chunk(selection)
                    await _asyncio.sleep(0)
            async with host._operation_lock():
                self._prepare_turn(scope)
                return self._finish_payload(source, selection)
        finally:
            self._preparing = False

    async def prepare_lookup_incremental(self, reference: object, name: str,
                                         attempt_id: str) -> httpx.Response:
        self._ensure_active()
        host = self._host
        scope = host._core._host_operation_scope
        if self._preparing or self._source is not None or scope is None:
            raise ValueError('Original saved delivery lookup preparation is unavailable')
        self._preparing = True
        try:
            def finish(source: _Output, _: _NamespaceReader,
                       payload: _SavedPayloadBorrow | None) -> _Output:
                if payload is not None:
                    raise ValueError('Original saved delivery lookup returned a payload')
                return source

            source = await self._prepare_incremental_metadata(
                scope, reference, name, 'jsonl', attempt_id, finish, descriptor=False)
            async with host._operation_lock():
                self._prepare_turn(scope)
                stream = self._lookup_response(source)
                self._preparing = False
                return self._finish_lookup(stream)
        finally:
            self._preparing = False

    def _lookup_response(self, source: _Output) -> OriginalLocalResponseStream:
        # This only projects existing attempt metadata. No File Reader, grant,
        # attempt or Store write belongs to this continuation.
        host, core = self._host, self._host._core
        configuration = host._configuration
        if configuration is None or not configuration.sdk:
            raise ValueError('Original saved lookup configuration is unavailable')
        projection = OriginalCommitProjection.from_saved_read(core, source,
            configuration.handle, cleanup=lambda: True)
        self._projection = projection
        observed_at_ms = host._original_physical_observed_at_ms()
        request = host._append_sources[source.ticket]
        streams: list[OriginalLocalResponseStream] = []
        self._current(lambda: projection.project_sdk_delivery_lookup(request,
            source.handle, lambda raw: streams.append(OriginalLocalResponseStream(host, raw)),
            observed_at_ms=observed_at_ms))
        if len(streams) != 1:
            raise ValueError('Incomplete original saved delivery lookup')
        return streams[0]

    def _finish_lookup(self, stream: OriginalLocalResponseStream) -> httpx.Response:
        # The Read has returned. A failed close keeps the original response
        # registered but unavailable to the public caller.
        with self._host._core._host_cleanup():
            if not self.close():
                raise RuntimeError('Original saved delivery lookup cleanup is pending')
        response = httpx.Response(200, headers={'content-type': 'application/json',
            'content-encoding': 'identity'}, stream=stream)
        stream._attached = True
        return response

    def _prepare_payload_projection(self, source: _Output, reader: _NamespaceReader,
                                    descriptor: _SavedPayloadDescriptor) -> _SavedPayloadSelection:
        selection = self._prepare_payload(source, reader, descriptor)
        self._payload_selection = selection
        if self._small_payload_workspace is not None:
            self._admit_verified_reader(selection)
        return selection

    def _prepare_payload(self, source: _Output, reader: _NamespaceReader,
                         descriptor: _SavedPayloadDescriptor) -> _SavedPayloadSelection:
        host, core = self._host, self._host._core
        installation, configuration = host._active(), host._configuration
        if configuration is None or not configuration.sdk:
            raise ValueError('Original saved Result configuration is unavailable')
        store, results = installation._publication_store, installation._results
        if store is None or results is None:
            raise ValueError('Original saved Result physical installation is unavailable')
        self._ensure_active()
        self._return_deadline = descriptor.deadline
        self._projection = OriginalCommitProjection.from_saved_read(core, source,
            configuration.handle, cleanup=lambda: True)
        expected = descriptor.snapshot
        if expected.observation.size > store._max_payload_bytes:
            raise ValueError('Invalid original saved physical range')
        key = store.namespaced_key('publication_payload', descriptor.material)
        if reader.read_reserved_capacity is None:
            raise ValueError('Original Saved reservation is unavailable')
        capacity = reader.read_reserved_capacity(reader, 'publication_payload', descriptor.material)
        if (capacity is None or capacity.namespace != 'publication_payload'
                or capacity.key != descriptor.material or capacity.reserved_bytes != expected.observation.size
                or capacity.reserved_objects != 1):
            raise ValueError('Original saved payload reservation is unavailable')
        self._ensure_active()
        try:
            self._area = results.restore_area(descriptor.allocation_name, descriptor.allocation)
        except LocalAreaAcquisitionError as failure:
            self._area = failure.original_area
            raise
        # The allocation directory and published object are distinct originals.
        self._root = results
        try:
            extent = expected.observation.size
            if extent <= results._max_chunk_bytes:
                self._small_payload_workspace = host._reserve(lambda: core.reserve_workspace(
                    extent + 512, stopped=lambda: True, cleanup=lambda: True))
            self._reader = results.open_saved_payload(descriptor.object_name, expected)
        except LocalOriginalAcquisitionError as failure:
            self._reader = failure.original_reader
            raise
        self._ensure_active()
        return (ByteFence(key, descriptor.revision, descriptor.body), capacity, descriptor.authority,
                descriptor.material, descriptor.result, descriptor.binding)

    def _hash_next_original_chunk(self, selection: _SavedPayloadSelection) -> None:
        root, reader = self._root, self._reader
        assert root is not None and reader is not None

        def hash_chunk() -> None:
            chunk = root.read_original(reader)
            root.release_original_chunk(reader, chunk)
            if reader.eof:
                self._admit_verified_reader(selection)

        self._current(hash_chunk, selection)

    def _admit_verified_reader(self, selection: _SavedPayloadSelection) -> None:
        """Supply EOF file facts inside the physical Read that reached them."""
        projection, record = self._projection, self._record
        root, reader = self._root, self._reader
        assert projection is not None and record is not None
        assert root is not None and reader is not None
        if self._fact is not None or selection is not self._payload_selection:
            raise ValueError('Original Saved reader evidence is unavailable')
        _, _, authority, material, result, binding = selection
        if self._small_payload_workspace is not None:
            root.verify_small_saved_payload(reader)
        fact = OriginalReaderFacts(projection, record, root, reader, result, binding,
            authority, material, cleanup=lambda: True, stopped=lambda _: True)
        self._fact = fact
        fact.validate()

    def _finish_payload(self, source: _Output, selection: _SavedPayloadSelection) -> httpx.Response:
        host, core = self._host, self._host._core
        installation = host._active()
        store = installation._publication_store
        projection, fact = self._projection, self._fact
        assert store is not None and projection is not None and fact is not None
        if selection is not self._payload_selection:
            raise ValueError('Foreign original Saved delivery selection')
        row, capacity, _, _, _, _ = selection
        observation = OriginalStoreReconciliation.from_saved_read(projection, (fact,), store,
            ((row, capacity),), installation.binding, current=self._ensure_active)
        self._observation = observation
        try:
            self._delivery = OriginalSDKDeliveryStore(observation, cleanup=lambda: True)
        except SDKDeliveryStorageCleanupPending as failure:
            self._delivery = failure.cleanup_storage
            raise
        observed_at_ms = host._original_physical_observed_at_ms()
        request = host._append_sources[source.ticket]
        self._delivery.persist(request, source.handle, observed_at_ms=observed_at_ms)
        try:
            payload = OriginalSDKPayloadReader(self._delivery, request, observed_at_ms, fact)
        except SDKPayloadReaderCleanupPending as failure:
            OriginalLocalSDKResponseStream(host, failure.cleanup_reader, saved_read=self)
            raise
        stream = OriginalLocalSDKResponseStream(host, payload, saved_read=self)
        response = httpx.Response(200, headers={'content-type': 'application/x-ndjson',
            'content-encoding': 'identity'}, stream=stream)
        stream._attached = True
        return response

    def _begin_terminal_cleanup(self) -> bool:
        """Enter original Core retirement before attempting affected child loans."""
        if self._original is not self:
            raise ValueError('Copied original saved Result custody')
        if self._preparing:
            return False
        core = self._host._core
        if self._source is not None and not self._source_closed and core._closing:
            core.begin_saved_read_cleanup(self._source)
        return True

    def close(self) -> bool:
        if self._original is not self:
            raise ValueError('Copied original saved Result custody')
        if self._closed:
            return True
        self._closing = True
        if not self._begin_terminal_cleanup():
            return False
        host, core = self._host, self._host._core
        # These synchronous output loans belong to the projection. The Store
        # holders deliberately refuse workspace close while any loan remains.
        if self._projection is not None and not self._projection.close():
            return False
        if self._delivery is not None and not self._delivery.close():
            return False
        if self._fact is not None:
            # The same Core pool must release an evidence input that trapped
            # before returning a loan. There is no named child to close here.
            unreturned = self._fact.uncertain_acquisition_ticket
            if not (core._closing and unreturned is not None) and not self._fact.close():
                return False
        if self._reader is not None:
            assert self._root is not None
            if not self._root.close_original(self._reader):
                return False
            self._reader = None
        if self._small_payload_workspace is not None:
            if not core.close_workspace(self._small_payload_workspace):
                return False
            self._small_payload_workspace = None
        if self._area is not None:
            installation = host._installation
            assert installation is not None and installation._results is not None
            if not installation._results.close_area(self._area):
                return False
            self._area = None
        if self._record is not None:
            if not core.close_payload_record(self._record):
                return False
            self._record = None
        if self._source is not None:
            if not self._source_closed:
                if not core.close_submission_lookup(self._source):
                    return False
                self._source_closed = True
                host._projections.remove(self._source)
            source_input = host._append_sources.get(self._source.ticket)
            if source_input is not None:
                if not core.close_input(source_input):
                    return False
                del host._append_sources[self._source.ticket]
                host._inputs.remove(source_input)
            self._source = None
        self._payload_selection = None
        self._return_deadline = None
        self._closed = True
        return True
