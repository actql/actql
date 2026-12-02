"""Borrow original Core fields for a synchronous physical Store consumer."""
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from struct import unpack_from
from typing import Literal

from ._local_core import LocalCore, LocalCoreError, _Input, _Output
from ._local_storage import ByteWrite, LocalByteStore, _JournalMutationGroup, _PublicationWindowProject


class OriginalCommitProjection:
    """Transport holder of at most two original Core output loans.

    This neither commits nor interprets a Run. The trusted Host uses this caller
    under its Core-to-Store lock order, with separately reserved SQLite/descriptor
    workspace, original payload fences, schema/facts validation, and the original
    current publisher port. Those responsibilities are not provided by this view.

    Success retires each pair only after synchronous consumption completes and
    temporary field references are gone. The physical consumer must not retain
    the borrowed write or its bytes after return. Any failure leaves the exact loans here
    and in Core. Finish physical transaction/consumer cleanup and discard retained
    failure tracebacks before close(); close releases only these original outputs,
    never the publication, its Source/Result parents, or the Run. No automatic
    replacement projection or physical write is attempted after failure.
    """

    def __init__(self, core: LocalCore, publication: _Output,
                 current_configuration: int, *, cleanup: Callable[[], bool],
                 live_compute: bool = False) -> None:
        if type(core) is not LocalCore or not callable(cleanup) or type(live_compute) is not bool:
            raise ValueError('Invalid original Local commit projection')
        with core._lock:
            core._publication_configuration(publication, current_configuration)
        self._saved = False
        self._live_compute = live_compute
        self._core = core
        self._publication = publication
        self._configuration = current_configuration
        self._cleanup = cleanup
        self._outputs: list[_Output] = []
        self._delivery_preparation: _Output | None = None
        self._projecting = False
        self._closing = False

    @classmethod
    def from_saved_read(cls, core: LocalCore, original: _Output,
                        current_configuration: int, *,
                        cleanup: Callable[[], bool]) -> 'OriginalCommitProjection':
        """Borrow the same nominal saved-read parent; create no live publication.

        Construction is nominal only. Every use still enters the actual Host
        Store frame and Core's current/snapshot checks. This variant cannot
        project publication writes or authorize a publisher.
        """
        if (cls is not OriginalCommitProjection or type(core) is not LocalCore
                or not callable(cleanup) or type(current_configuration) is not int
                or not 0 < current_configuration < 2**31):
            raise ValueError('Invalid original saved read projection')
        with core._lock:
            core._owned_output(original, 'submission_lookup')
            value = cls.__new__(cls)
            value._saved = True
            value._live_compute = False
            value._core, value._publication = core, original
            value._configuration, value._cleanup = current_configuration, cleanup
            value._outputs = []
            value._delivery_preparation = None
            value._projecting = value._closing = False
            return value

    def _require_live(self) -> None:
        if self._saved:
            raise ValueError('Saved read cannot issue a live publication operation')

    @property
    def pending_outputs(self) -> tuple[_Output, ...]:
        """Exact cleanup handles, not serialized authority or replay permission."""
        with self._core._lock:
            return tuple(self._outputs)

    def retain_sdk_delivery_custody(self, output: _Output) -> None:
        """Move one exact active loan to its already registered Store holder.

        This changes physical cleanup custody only. The Core export validates
        its genuine first preparation when its transport is retired; neither
        this move nor the caller's physical COMMIT creates read permission.
        """
        with self._core._lock:
            self._core._owned_output(output, 'publication_commit_export')
            if (not self._projecting or self._closing or len(self._outputs) != 1
                    or self._outputs[0] is not output or self._delivery_preparation is not output):
                raise ValueError('Foreign original SDK delivery output custody')
            self._outputs.pop()
            self._delivery_preparation = None

    def count(self) -> int:
        self._require_live()
        with self._core._lock:
            self._ready()
            return self._core.publication_commit_material_count(
                self._publication, self._configuration)

    def storage_count(self) -> int:
        """Count original inventory, Result schemas and one scoped index reference.

        This is the number of physical projection operations, including reused
        identities, not a count of newly written records or a publication ACK.
        """
        with self._core._lock:
            self._ready()
            return sum(self._storage_counts()) + 1

    def _storage_counts(self) -> tuple[int, int]:
        self._require_live()
        materials = self._core.publication_commit_material_count(
            self._publication, self._configuration)
        results = self._core.publication_commit_result_count(
            self._publication, self._configuration)
        if materials + results + 1 >= 2**31:
            raise LocalCoreError('original_commit_storage_count', -33)
        return materials, results

    def _prepare_storage_entries(self) -> tuple[int, int, _PublicationWindowProject]:
        with self._core._lock:
            self._ready()
            materials, results = self._storage_counts()
        return materials + results + 1, results, self.project_storage_window

    def project_storage_window(
            self, ordinal: int, consume: Callable[[tuple[ByteWrite, ...]], None]) -> None:
        """Lend one ordered window of bytes until the original Store consumes it."""
        if type(ordinal) is not int or not 0 <= ordinal < 2**31 or not callable(consume):
            raise ValueError('Invalid original Local storage window')
        self._require_live()
        with self._core._lock:
            self._ready()
            self._projecting = True
            try:
                required = self._core.measure_publication_commit_storage_window(
                    self._publication, self._configuration, ordinal)
                output = self._storage_output(required)
                self._core.produce_publication_commit_storage_window(
                    self._publication, output, self._configuration, ordinal)
                self._consume_storage_window(output, ordinal, consume)
                self._retire_outputs()
                if self._outputs:
                    raise LocalCoreError('original_storage_window_cleanup', -9)
            finally:
                self._projecting = False

    def _storage_output(self, maximum: int) -> _Output:
        output = self._core.reserve_publication_storage_window(
            self._publication, cleanup=self._cleanup, maximum=maximum)
        self._outputs.append(output)
        return output

    def _consume_storage_window(self, output: _Output, ordinal: int,
                                consume: Callable[[tuple[ByteWrite, ...]], None]) -> None:
        raw = self._core.read_publication_commit_material(output)
        if len(raw) < 8:
            raise LocalCoreError('original_storage_window_extent', -33)
        start, count = unpack_from('<II', raw)
        if start != ordinal or not 1 <= count <= 16:
            raise LocalCoreError('original_storage_window_coordinates', -33)
        names = ('publication_contract', 'result_schema', 'public_index')
        packet = memoryview(raw)
        cursor = 8
        writes = []
        for _ in range(count):
            if len(packet) - cursor < 12:
                raise LocalCoreError('original_storage_window_extent', -33)
            kind, key_bytes, body_bytes = unpack_from('<III', packet, cursor)
            cursor += 12
            if (kind >= len(names) or (kind != 0 and count != 1)
                    or key_bytes != (64 if kind == 2 else 71)
                    or not 1 <= body_bytes <= 1_048_576 or (kind == 2 and body_bytes != 71)
                    or key_bytes + body_bytes > len(packet) - cursor):
                raise LocalCoreError('original_storage_window_extent', -33)
            address = self._address(bytes(packet[cursor:cursor + key_bytes]), index_key=kind == 2)
            cursor += key_bytes
            data = bytes(packet[cursor:cursor + body_bytes])
            cursor += body_bytes
            if kind == 2:
                self._address(data, index_key=False)
            writes.append(ByteWrite(LocalByteStore.namespaced_key(names[kind], address), None, data))
        if cursor != len(packet):
            raise LocalCoreError('original_storage_window_extent', -33)
        if consume(tuple(writes)) is not None:
            raise ValueError('Invalid synchronous Local commit consumer result')

    @contextmanager
    def serialized(self) -> Iterator[None]:
        """Hold Core before entering the physical Store transaction/lock.

        This changes no Owner fact. It prevents a Store-to-Core callback from
        competing with a Core-to-Store operation in another Host thread.
        """
        with self._core._lock:
            self._ready()
            yield

    def authorize_commit(self, publisher: _Output) -> None:
        """Call the original publisher stage; no grant, write or ACK is made."""
        self._require_live()
        with self._core._lock:
            self._ready()
            self._core.authorize_publisher(
                publisher, self._configuration, stage='commit',
                publication=self._publication)

    def acquire_reader_evidence(self, record: _Output, result: int, binding_index: int,
                                payload: bytes, *, cleanup: Callable[[], bool],
                                stopped: Callable[[int], bool]) -> tuple[_Input, bool, int]:
        """Transfer one typed physical fact on the original binding."""
        with self._core._lock:
            self._current()
            return self._core.acquire_reader_evidence(
                self._publication, record, self._configuration, result, binding_index,
                payload, cleanup=cleanup, stopped=stopped, saved=self._saved)

    def validate_reader_facts(self, record: _Output, observation: _Input,
                              result: int, binding_index: int) -> None:
        """Keep the original binding and snapshot judgments in order."""
        with self._core._lock:
            if self._saved:
                self._current()
                if self._core._try_saved_reader_facts(
                        self._publication, record, observation, self._configuration,
                        result, binding_index):
                    return
            elif self._live_compute:
                self._current()
                if self._core._try_live_reader_facts(
                        self._publication, record, observation, self._configuration,
                        result, binding_index):
                    return
            self._current()
            self._core.validate_sealed_reader_facts(
                self._publication, record, observation, self._configuration,
                result, binding_index, saved=self._saved)

    def project_index_lookup_key(self, consume: Callable[[str], object]) -> None:
        """Borrow only the Core-issued scoped key for a read-only inspection.

        No candidate index CID/body or CAS expectation is delivered. The trusted
        Host checks original File/six facts/current publisher, then uses this
        key in the same Store read snapshot. It forwards actual stored bytes to
        Core; an older valid stored attempt must not be replaced by the candidate.
        The synchronous consumer must not retain this projection loan or key.
        Any failure retains the same original output for explicit cleanup.
        """
        self._lookup_key(consume)

    def project_stored_dependencies(self, consume: Callable[[tuple[str, str], bool], object]) -> None:
        """Consume the one bounded Read demand of the original admitted index."""
        if not callable(consume):
            raise ValueError('Invalid original Local dependency consumer')
        self._require_live()
        with self._core._lock:
            self._ready()
            self._projecting = True
            try:
                output = self._output(maximum=143)
                self._core.produce_publication_lookup_dependencies(output, self._configuration)
                raw = self._core.read_publication_commit_material(output)
                if len(raw) != 143 or raw[0] not in (48, 49):
                    raise ValueError('Invalid original stored publication dependencies')
                keys = (LocalByteStore.namespaced_key('publication_contract',
                            self._address(raw[1:72], index_key=False)),
                        LocalByteStore.namespaced_key('publication_contract',
                            self._address(raw[72:], index_key=False)))
                if consume(keys, raw[0] == 49) is not None:
                    raise ValueError('Invalid synchronous Local dependency consumer result')
                del keys, raw
                self._retire_outputs()
                if self._outputs:
                    raise LocalCoreError('original_commit_projection_cleanup', -9)
            finally:
                self._projecting = False

    def _lookup_key(self, consume: Callable[[str], object]) -> None:
        if not callable(consume):
            raise ValueError('Invalid original Local index lookup consumer')
        self._require_live()
        with self._core._lock:
            self._ready()
            self._projecting = True
            try:
                output = self._output(maximum=64)
                self._core.produce_publication_commit_index_key(output, self._configuration)
                raw = self._core.read_publication_commit_material(output)
                key = LocalByteStore.namespaced_key('public_index', self._address(raw, index_key=True))
                if consume(key) is not None:
                    raise ValueError('Invalid synchronous Local index lookup consumer result')
                del key, raw
                self._retire_outputs()
                if self._outputs:
                    raise LocalCoreError('original_commit_projection_cleanup', -9)
            finally:
                self._projecting = False

    def project_observed_index(self, consume: Callable[[bytes, bytes], object]) -> None:
        """Borrow the actual Core-validated stored identity/body, never the candidate.

        The original observation/publisher must remain live. The caller retains
        all File/current facts around this synchronous transport. These bytes
        are not a durable ACK or a completed Run/Result wire response.
        """
        if not callable(consume):
            raise ValueError('Invalid original observed index consumer')
        self._require_live()
        with self._core._lock:
            self._ready()
            self._projecting = True
            try:
                self._consume_observed_index(consume)
                self._retire_outputs()
                if self._outputs:
                    raise LocalCoreError('original_observed_index_cleanup', -9)
            finally:
                self._projecting = False

    def project_run_state(self, observed_at: _Input,
                          consume: Callable[[bytes], object]) -> None:
        """Borrow original Core RunState bytes under the caller's current frame.

        The original clock input remains owned separately and is borrowed by
        Core until output cleanup. The consumer must move bytes to its own
        accounted response before returning; it cannot retain this loan.
        """
        if not callable(consume):
            raise ValueError('Invalid original Run observation consumer')
        self._require_live()
        with self._core._lock:
            self._core._owned_input(observed_at)
            self._ready()
            self._projecting = True
            try:
                self._consume_run_state(observed_at, consume)
                self._retire_outputs()
                if self._outputs:
                    raise LocalCoreError('original_run_state_cleanup', -9)
            finally:
                self._projecting = False

    def project_sdk_delivery_lookup(self, request: _Input, original_run: int,
                                    consume: Callable[[bytes], object], *,
                                    observed_at_ms: int = 0) -> None:
        """Borrow an existing delivery response, never retry or payload authority."""
        if (not callable(consume) or type(original_run) is not int
                or not 0 < original_run < 2**31):
            raise ValueError('Invalid original SDK delivery lookup consumer')
        with self._core._lock:
            self._core._owned_input(request)
            self._ready()
            self._projecting = True
            try:
                self._consume_sdk_delivery_lookup(request, original_run, consume, observed_at_ms)
                # Saved can still be inside a closed Read. Its owner closes
                # these loans after both physical Readers return.
                if not self._saved:
                    self._retire_outputs()
                    if self._outputs:
                        raise LocalCoreError('original_sdk_delivery_lookup_cleanup', -9)
            finally:
                self._projecting = False

    def _consume_sdk_delivery_lookup(self, request: _Input, original_run: int,
                                     consume: Callable[[bytes], object], observed_at_ms: int) -> None:
        # Common's delivery lookup encoder caps its response at 8192 bytes.
        output = self._output(maximum=8192)
        self._core.produce_publication_sdk_delivery_lookup(
            output, request, original_run, self._configuration, observed_at_ms=observed_at_ms)
        raw = self._core.read_publication_commit_material(output)
        if consume(raw) is not None:
            raise ValueError('Invalid synchronous SDK delivery lookup consumer result')

    def project_sdk_read_delivery_storage(self, request: _Input, original_run: int,
                                         consume: Callable[[_JournalMutationGroup], object], *,
                                         require_frame: Callable[[], None],
                                         observed_at_ms: int = 0) -> None:
        """Borrow the original closed CAS materials under the Store reader."""
        if (not callable(consume) or not callable(require_frame) or type(original_run) is not int
                or not 0 < original_run < 2**31):
            raise ValueError('Invalid original SDK delivery storage consumer')
        with self._core._lock:
            self._core._owned_input(request)
            self._ready()
            self._projecting = True
            try:
                self._consume_sdk_delivery_storage(request, original_run, consume,
                                                   require_frame, observed_at_ms)
                self._retire_outputs()
                if self._outputs:
                    raise LocalCoreError('original_sdk_delivery_storage_cleanup', -9)
            finally:
                self._projecting = False

    def _consume_sdk_delivery_storage(self, request: _Input, original_run: int,
                                      consume: Callable[[_JournalMutationGroup], object],
                                      require_frame: Callable[[], None], observed_at_ms: int) -> None:
        first = self._output(maximum=1)
        self._delivery_preparation = first
        require_frame()
        group = self._core.prepare_publication_sdk_read_delivery_storage(
            first, request, original_run, self._configuration, observed_at_ms=observed_at_ms)
        require_frame()
        if consume(group) is not None:
            raise ValueError('Invalid synchronous SDK delivery storage consumer result')

    def _consume_run_state(self, observed_at: _Input,
                           consume: Callable[[bytes], object]) -> None:
        output = self._output()
        self._core.produce_publication_observed_run_state(
            output, observed_at, self._configuration)
        raw = self._core.read_publication_commit_material(output)
        if consume(raw) is not None:
            raise ValueError('Invalid synchronous Run observation consumer result')

    def _consume_observed_index(self, consume: Callable[[bytes, bytes], object]) -> None:
        # Drop temporary field references before retiring their reservations,
        # matching the existing synchronous original-material projection.
        extent = self._output(maximum=79)
        self._core.produce_publication_observed_index(
            extent, self._configuration, field='storage_extent')
        raw_identity, maximum = self._storage_extent(
            self._core.read_publication_commit_material(extent))
        self._address(raw_identity, index_key=False)
        body = self._output(maximum=maximum)
        self._core.produce_publication_observed_index(
            body, self._configuration, field='wire')
        raw_body = self._core.read_publication_commit_material(body)
        if len(raw_body) != maximum:
            raise LocalCoreError('original_commit_projection_extent', -33)
        if consume(raw_identity, raw_body) is not None:
            raise ValueError('Invalid synchronous observed index consumer result')

    def _ready(self) -> None:
        self._current()
        if self._projecting or self._outputs:
            raise RuntimeError('Local commit projection is closing or cleanup is pending')

    def _current(self) -> None:
        """Read-only nominal check even while original projection loans are live.

        This starts no new projection or cleanup. The caller holds Core/File
        locks, and existing Core checks still decide current binding facts.
        """
        if self._closing or (self._outputs and not self._projecting):
            raise RuntimeError('Local commit projection is closing or cleanup is pending')
        if self._saved:
            self._core._owned_output(self._publication, 'submission_lookup')
        else:
            self._core._publication_configuration(self._publication, self._configuration)
        for output in self._outputs:
            self._core._owned_output(output, 'publication_commit_export')

    def _output(self, *, maximum: int = 1_048_576) -> _Output:
        value = (self._core.reserve_saved_result_export(self._publication, cleanup=self._cleanup,
                                                      maximum=maximum)
                 if self._saved else self._core.reserve_publication_commit_export(
                     self._publication, cleanup=self._cleanup, maximum=maximum))
        self._outputs.append(value)
        return value

    @staticmethod
    def _address(raw: bytes, *, index_key: bool) -> str:
        # Closed physical address fields only. Their identity/preimage comes
        # from the original Owner; Python does not compute or certify a CID.
        suffix = raw if index_key else raw[7:]
        if (len(raw) != (64 if index_key else 71)
                or (not index_key and raw[:7] != b'sha256:')
                or any(byte not in b'0123456789abcdef' for byte in suffix)):
            raise LocalCoreError('original_commit_projection_address', -33)
        return raw.decode('ascii')

    @staticmethod
    def _storage_extent(raw: bytes) -> tuple[bytes, int]:
        extent = raw[72:]
        if (raw[71:72] != b':' or not extent
                or extent[:1] == b'0' or not extent.isdigit()):
            raise LocalCoreError('original_commit_projection_extent', -33)
        bound = int(extent)
        if bound > 1_048_576:
            raise LocalCoreError('original_commit_projection_extent', -33)
        return raw[:71], bound

    def _retire_outputs(self) -> None:
        preparation = self._delivery_preparation
        if preparation is not None and not self._saved:
            self._core.begin_interrupted_sdk_delivery_preparation_cleanup(
                self._publication, preparation)
        for value in tuple(reversed(self._outputs)):
            if not self._core.close_publication_commit_export(value):
                if preparation is not None:
                    return
                continue
            self._outputs.remove(value)
            if value is preparation:
                self._delivery_preparation = None

    def retire_outputs(self) -> bool:
        """Explicit same-loan cleanup after physical failure, retaining the view.

        The trusted caller first resolves transaction/consumer cleanup and drops
        retained byte references/tracebacks. A failure keeps these exact outputs
        and reservations. Success reclaims no Source/Result parent and grants no
        lookup, retry, submit or commit permission; the next Owner call still
        checks its original identity and current authority. This does not reopen
        a projection whose terminal close has already begun.
        """
        with self._core._lock:
            if self._projecting:
                raise RuntimeError('Local commit projection is still in use')
            self._retire_outputs()
            return not self._outputs

    def close(self) -> bool:
        """Retry original output cleanup only; never cancel, submit or commit."""
        with self._core._lock:
            if self._projecting:
                raise RuntimeError('Local commit projection is still in use')
            self._closing = True
            self._retire_outputs()
            return not self._outputs
