"""Normal saved-Result caller over the existing Core, Store and File Owners."""
from __future__ import annotations

import asyncio as _asyncio
from collections.abc import Callable
from contextlib import AbstractContextManager
from dataclasses import dataclass
from typing import TYPE_CHECKING, TypeVar

import httpx

from ._local_commit_projection import OriginalCommitProjection
from ._local_core import _Input, _Output, _Workspace
from ._local_files import (LocalAreaAcquisitionError, LocalFileRoot,
    LocalOriginalAcquisitionError, PhysicalFileIdentity, PhysicalFileObservation,
    PhysicalFileSnapshot, _AllocationArea, _OriginalFileReader)
from ._local_installation import _object
from ._local_reader_facts import OriginalReaderFacts
from ._local_sdk_delivery_storage import OriginalSDKDeliveryStore, SDKDeliveryStorageCleanupPending
from ._local_sdk_payload_reader import OriginalSDKPayloadReader, SDKPayloadReaderCleanupPending
from ._local_sdk_response import OriginalLocalSDKResponseStream
from ._local_response import OriginalLocalResponseStream
from ._local_storage import ByteFence, CapacityReservation, StoredBytes, _NamespaceReader
from ._local_store_reconciliation import OriginalStoreReconciliation
from ._values import wire_bytes

if TYPE_CHECKING:
    from ._local_product import InstalledLocalHost

_T = TypeVar('_T')
_SavedPayloadSelection = tuple[ByteFence, CapacityReservation, str, str, int, int]


@dataclass(frozen=True, slots=True)
class _SavedRunControl:
    key: str
    generation: int
    extent: int
    expires_at: str

    @classmethod
    def from_wire(cls, wire: bytes) -> _SavedRunControl:
        if len(wire) != 107 or wire[:7] != b'sha256:' or any(
                byte not in b'0123456789abcdef' for byte in wire[7:71]):
            raise ValueError('Invalid original Local Run key')
        generation = int.from_bytes(wire[71:79], 'little', signed=True)
        extent = int.from_bytes(wire[79:83], 'little')
        if generation < 0 or not 0 < extent <= 262144:
            raise ValueError('Invalid original Local Run extent')
        return cls(wire[:71].decode('ascii'), generation, extent, wire[83:].decode('ascii'))


def _public_run_current(host: InstalledLocalHost, target: _SavedRunControl,
                        operation: Callable[[], AbstractContextManager[None]]) -> Callable[[], None]:
    installation, configuration = host._active(), host._configuration
    binding, store = installation.binding, installation._store
    if configuration is None or store is None:
        raise ValueError('Original Local Result return coordinates are unavailable')

    def check() -> None:
        # No response, stream, input ticket, FD or SQLite read is retained.
        # The existing owner opens a short current Read, including after cleanup.
        with host._core._lock, operation():
            if (host._active() is not installation or host._configuration is not configuration
                    or host._original_physical_observed_at() >= target.expires_at):
                raise ValueError('Original Local Result return context changed')

            def observe(reader: _NamespaceReader) -> None:
                if reader.query_current is None:
                    raise ValueError('Original Local Run point read is unavailable')

                def read(_: _Output) -> None:
                    actual = reader.query_current(
                        reader, 1, 'client_sqlite_saved_run_current', target.key,
                        binding._current_observer)
                    if actual != (target.key, StoredBytes(
                            target.generation, target.extent.to_bytes(4, 'little'))):
                        raise ValueError('Original Local Run control changed')

                binding.inspect_reader(reader, read)

            with binding.fenced() as fences:
                store.inspect_namespaces(fences, inspect=observe,
                                        current=binding._current_observer)
            if host._original_physical_observed_at() >= target.expires_at:
                raise ValueError('Original Local Result expired during its return observation')
    return check


def _original_decimal(text: object, maximum: int) -> int:
    if type(text) is not str or not 1 <= len(text) <= 20 or not text.isascii() or not text.isdecimal():
        raise ValueError('Invalid original saved physical decimal')
    value = int(text)
    if not 0 <= value <= maximum or str(value) != text:
        raise ValueError('Invalid original saved physical range')
    return value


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
        self._request: _Input | None = None
        self._payload_selection: _SavedPayloadSelection | None = None
        self._return_target: _SavedRunControl | None = None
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
        def inspect(current: _Output, take_capacity: Callable[[], None] | None = None,
                    reader: _NamespaceReader | None = None) -> None:
            self._ensure_active()
            host._core.validate_submission_lookup(source, current)
            self._ensure_active()
            if take_capacity is not None:
                take_capacity()
            result.append(action())
            # The synchronous action returns to the same inspected SQLite
            # reader. Its original Host/files/Store checks run on exit.
            self._ensure_active()
            if finish is not None:
                if reader is None or reader.check_unchanged is None:
                    raise ValueError('Original Saved terminal read is unavailable')
                unchanged = reader.check_unchanged
                unchanged(reader)
                finish()
                unchanged(reader)
        binding = installation.binding
        if selection is None:
            binding.inspect(inspect)
        else:
            row, capacity, _, _, _, _ = selection
            store = installation._store
            if store is None:
                raise ValueError('Original saved Result physical installation is unavailable')
            def confirm(actual: CapacityReservation | None) -> None:
                if actual != capacity:
                    raise ValueError('Changed original saved payload reservation')

            def inspect_capacity(reader: _NamespaceReader, take: Callable[[], None]) -> None:
                binding.inspect_reader(reader, lambda current: inspect(current, take, reader))

            with binding.fenced() as fences:
                store.inspect_capacity_inspected(capacity.namespace, capacity.key, (*fences, row),
                    inspect=inspect_capacity,
                    consume=confirm, current=binding._current_observer)
        if len(result) != 1:
            raise ValueError('Incomplete original saved Result current observation')
        return result[0]

    def _check_transfer_current(self, *, finish: Callable[[], None] | None = None) -> None:
        host = self._host
        with host._core._lock:
            root, reader, selection = self._root, self._reader, self._payload_selection
            target = self._return_target
            if root is None or reader is None or selection is None or target is None:
                raise ValueError('Original saved Result transfer is unavailable')
            if host._original_physical_observed_at() >= target.expires_at:
                raise ValueError('Original saved Result return context expired')
            def observe() -> None:
                root.observe_original(reader)
                if self._return_target is not target:
                    raise ValueError('Original saved Result return context changed')

            self._current(observe, selection, finish=finish)
            if (finish is None and self._return_target is not target
                    or host._original_physical_observed_at() >= target.expires_at):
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
            finish: Callable[[_Output, str], _T]) -> _T:
        host = self._host
        async with host._operation_lock():
            self._prepare_turn(scope)
            self._ensure_physical_preparation()
            source, definition = host._reserve_original_result_read(reference, name)
            self._source = source
            host._begin_original_result_projection(source)
        while True:
            await _asyncio.sleep(0)
            async with host._operation_lock():
                self._prepare_turn(scope)
                if host._core.advance_saved_result(source):
                    return finish(source, definition)

    async def prepare_incremental(self, reference: object, name: str, format: str,
                                  attempt_id: str) -> httpx.Response:
        self._ensure_active()
        host, core = self._host, self._host._core
        scope = core._host_operation_scope
        if self._preparing or self._source is not None or scope is None:
            raise ValueError('Original saved Result incremental preparation is unavailable')
        self._preparing = True
        try:
            selection = await self._prepare_incremental_metadata(
                scope, reference, name,
                lambda source, definition: self._prepare_payload_projection(source, definition, name))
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
                return self._finish_payload(source, selection, name, format, attempt_id)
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
            def finish(source: _Output, definition: str) -> _Output:
                host._read_original_result_projection(source, definition, name)
                return source

            source = await self._prepare_incremental_metadata(scope, reference, name, finish)
            async with host._operation_lock():
                self._prepare_turn(scope)
                stream = self._lookup_response(source, name, attempt_id)
                self._preparing = False
                return self._finish_lookup(stream)
        finally:
            self._preparing = False

    def _lookup_response(self, source: _Output, name: str,
                         attempt_id: str) -> OriginalLocalResponseStream:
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
        request = host._copy(wire_bytes({'result_name': name, 'format': 'jsonl',  # type: ignore[no-untyped-call]
            'attempt_id': attempt_id, 'observed_at_ms': observed_at_ms}))
        self._request = request
        streams: list[OriginalLocalResponseStream] = []
        self._current(lambda: projection.project_sdk_delivery_lookup(request,
            source.handle, lambda raw: streams.append(OriginalLocalResponseStream(host, raw))))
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

    def _prepare_payload_projection(self, source: _Output, definition: str,
                                    name: str) -> _SavedPayloadSelection:
        host, core = self._host, self._host._core
        installation = host._active()
        store = installation._store
        if store is None:
            raise ValueError('Original saved Result physical installation is unavailable')
        selected: list[_SavedPayloadSelection] = []

        def inspect(reader: _NamespaceReader) -> None:
            def prepare(current: _Output) -> None:
                packet = core.finish_saved_result(source, current)
                result, binding, self._return_target = host._decode_original_result_projection(
                    packet, definition, name)
                selection = self._prepare_payload(source, (result, binding), reader, current)
                self._payload_selection = selection
                if self._small_payload_workspace is not None:
                    self._admit_verified_reader(selection)
                selected.append(selection)

            installation.binding.inspect_reader(reader, prepare)

        with installation.binding.fenced() as fences:
            store.inspect_namespaces(fences, inspect=inspect,
                                     current=installation.binding._current_observer)
        if len(selected) != 1:
            raise ValueError('Incomplete original saved Result preparation')
        core.retire_saved_result_transport(source)
        return selected[0]

    def _prepare_payload(self, source: _Output, coordinates: tuple[int, int],
                         reader: _NamespaceReader, current: _Output) -> _SavedPayloadSelection:
        host, core = self._host, self._host._core
        installation, configuration = host._active(), host._configuration
        if configuration is None or not configuration.sdk:
            raise ValueError('Original saved Result configuration is unavailable')
        store, results = installation._store, installation._results
        if store is None or results is None:
            raise ValueError('Original saved Result physical installation is unavailable')
        result, binding = coordinates
        self._projection = OriginalCommitProjection.from_saved_read(core, source,
            configuration.handle, cleanup=lambda: True)
        record = host._reserve(lambda: core.reserve_saved_payload_record(source,
            cleanup=lambda: True))
        self._record = record
        self._ensure_active()
        generation, raw, facts = core.project_saved_payload_descriptor(record, current)
        packet = _object(facts, 1024)
        fields = {'object_name', 'object_device', 'object_inode', 'object_bytes', 'object_sha256',
                  'material_generation_cid', 'store_authority_cid',
                  'allocation_name', 'allocation_device', 'allocation_inode'}
        if set(packet) != fields or any(type(packet[key]) is not str for key in fields):
            raise ValueError('Invalid original Saved payload descriptor fields')
        object_digest = packet['object_sha256']
        assert isinstance(object_digest, str)
        expected = PhysicalFileSnapshot(PhysicalFileObservation(PhysicalFileIdentity(
            _original_decimal(packet['object_device'], 2**64 - 1),
            _original_decimal(packet['object_inode'], 2**64 - 1)),
            _original_decimal(packet['object_bytes'], store._max_payload_bytes)), object_digest)
        material, authority = packet['material_generation_cid'], packet['store_authority_cid']
        assert isinstance(material, str) and isinstance(authority, str)
        key = store.namespaced_key('payload_record', material)
        if reader.read_reserved_capacity is None:
            raise ValueError('Original Saved reservation is unavailable')
        capacity = reader.read_reserved_capacity(reader, 'publication_payload', key)
        if (capacity is None or capacity.namespace != 'publication_payload'
                or capacity.key != key or capacity.reserved_bytes != expected.observation.size
                or capacity.reserved_objects != 1):
            raise ValueError('Original saved payload reservation is unavailable')
        identity = PhysicalFileIdentity(
            _original_decimal(packet['allocation_device'], 2**64 - 1),
            _original_decimal(packet['allocation_inode'], 2**64 - 1))
        allocation_name, object_name = packet['allocation_name'], packet['object_name']
        assert isinstance(allocation_name, str) and isinstance(object_name, str)
        self._ensure_active()
        try:
            self._area = results.restore_area(allocation_name, identity)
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
            self._reader = results.open_saved_payload(object_name, expected)
        except LocalOriginalAcquisitionError as failure:
            self._reader = failure.original_reader
            raise
        self._ensure_active()
        return ByteFence(key, generation, raw), capacity, authority, material, result, binding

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

    def _finish_payload(self, source: _Output, selection: _SavedPayloadSelection,
                        name: str, format: str, attempt_id: str) -> httpx.Response:
        host, core = self._host, self._host._core
        installation = host._active()
        store = installation._store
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
        request = host._copy(wire_bytes({'result_name': name, 'format': format,  # type: ignore[no-untyped-call]
            'attempt_id': attempt_id, 'observed_at_ms': observed_at_ms}))
        self._request = request
        self._delivery.persist(request, source.handle)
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
        if self._fact is not None and not self._fact.close():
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
        if (request := self._request) is not None:
            if not core.close_input(request):
                return False
            self._request = None
            if request in host._inputs:
                host._inputs.remove(request)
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
        self._return_target = None
        self._closed = True
        return True
