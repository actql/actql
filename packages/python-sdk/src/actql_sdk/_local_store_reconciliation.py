"""One original Core/File/Store inspection; no independent recovery decisions."""
from collections.abc import Callable, Iterator
from contextlib import ExitStack, contextmanager
import sqlite3
from typing import Literal, TypeVar

from ._local_commit_projection import OriginalCommitProjection
from ._local_core import _Input, _Output
from ._local_host_binding import OriginalHostBinding, _OriginalPublisherPort
from ._local_observation_transfer import OriginalObservationTransfer, _ObservationSource
from ._local_reader_facts import OriginalReaderFacts
from ._local_storage import (ByteFence, ByteWrite, CapacityReservation, LocalByteStore,
                             LocalStorageError, LocalStoragePublicationIndexConflict, StoredBytes,
                             _NamespaceReader, _PublicationRows)
from ._local_storage_physical import _SQLiteByteDatabase, _TrackedSQLiteConnection

_T = TypeVar('_T')


class OriginalStoreReconciliation:
    """Private transport of the original trusted Store's physical observation.

    The Host installs this Store under the original authority and supplies the
    genuine completed preparation, current publisher and original reader facts.
    This does not install trust, synthesize permission, compare scope/content or
    issue an index. The two original transfer workspaces must be reserved before
    prepare copies any rows. Core owns index/reference/full-chain admission and
    all work accounting. The existing SQLite reader enforces snapshot/read caps.

    A failed SQL query transports QueryFailed and then preserves the exception,
    original inputs and failed projection output through physical rollback. It
    is not NotFound. Missing dependent contracts are a broken stored chain, not
    absence of the original scoped key. Other failures retain their original
    classification and never become a successful or uncommitted publication.

    advance/finish expose only the existing Core progress/action, never Store
    ACK. AppendUnknown needs the original durable record; Adopt needs the actual
    stored index and original publication flow. The caller returns original Core
    borrows and explicitly cleans physical inputs/outputs after Store cleanup.
    No Source, Compute, Run, write, automatic lookup retry or replay is started.
    """

    def __init__(self, projection: OriginalCommitProjection, facts: tuple[OriginalReaderFacts, ...],
                 store: LocalByteStore,
                 originals: tuple[tuple[ByteFence, CapacityReservation], ...],
                 publisher: _Output, lookup: OriginalObservationTransfer,
                 response: OriginalObservationTransfer, *,
                 effect_points: tuple[ByteFence, ...] = (),
                 live_sdk_transfer: bool = False,
                 conflict: LocalStoragePublicationIndexConflict | None = None) -> None:
        if (type(projection) is not OriginalCommitProjection
                or type(facts) is not tuple or not facts
                or any(type(fact) is not OriginalReaderFacts or fact._projection is not projection
                       or fact._result != index
                       for index, fact in enumerate(facts))
                or len({id(fact) for fact in facts}) != len(facts)
                or type(store) is not LocalByteStore
                or type(live_sdk_transfer) is not bool
                or (live_sdk_transfer and (len(facts) != 1 or effect_points))
                or (conflict is not None and (type(conflict) is not LocalStoragePublicationIndexConflict
                    or conflict.original_store is not store or live_sdk_transfer or effect_points))
                or type(lookup) is not OriginalObservationTransfer
                or type(response) is not OriginalObservationTransfer or lookup is response
                or lookup._projection is not projection or response._projection is not projection
                or lookup._publisher is not publisher or response._publisher is not publisher):
            raise ValueError('Invalid original Store reconciliation custody')
        with projection._core._lock:
            projection._ready()
            projection._core._owned_output(publisher, 'publisher')
            lookup._nominal()
            response._nominal()
            store._validate_originals(originals, set())
        self._original = self
        self._projection = projection
        self._facts = facts
        self._checked_live_facts: tuple[OriginalReaderFacts, ...] | None = None
        self._store = store
        self._originals = originals
        self._effect_points = effect_points
        self._live_sdk_transfer = live_sdk_transfer
        self._conflict = conflict
        self._publisher: _Output | None = publisher
        self._lookup: OriginalObservationTransfer | None = lookup
        self._response: OriginalObservationTransfer | None = response
        self._entered = False
        self._active = False
        self._exact_response = False
        self._binding: OriginalHostBinding | None = None
        self._saved_current: Callable[[], None] | None = None
        # Physical write-attempt guards belong to this original Store custody,
        # not a replaceable transport wrapper or a Run/Read state machine.
        self._sdk_evidence_request_attempts: set[int] = set()
        self._sdk_evidence_key_attempts: set[str] = set()
        self._sdk_delivery_request_attempts: set[int] = set()
        self._sdk_delivery_key_attempts: set[str] = set()
        self._sdk_terminal_request_attempts: set[int] = set()
        self._sdk_terminal_key_attempts: set[str] = set()

    @classmethod
    def from_saved_read(cls, projection: OriginalCommitProjection,
                        facts: tuple[OriginalReaderFacts, ...], store: LocalByteStore,
                        originals: tuple[tuple[ByteFence, CapacityReservation], ...],
                        binding: OriginalHostBinding, *, current: Callable[[], None]) -> 'OriginalStoreReconciliation':
        """Use the already observed saved commit with its real current Store/FDs.

        No publisher, candidate validation transfer or executable Run is
        manufactured. Original physical reservation rows are reobserved by the
        same Store; the actual Core saved source still checks all semantics.
        """
        if (cls is not OriginalStoreReconciliation
                or type(projection) is not OriginalCommitProjection or not projection._saved
                or not callable(current)
                or type(store) is not LocalByteStore or type(binding) is not OriginalHostBinding
                or binding._core is not projection._core or binding._publication is not store
                or type(facts) is not tuple or len(facts) != 1
                or any(type(fact) is not OriginalReaderFacts or fact._projection is not projection
                       for fact in facts)):
            raise ValueError('Invalid original saved Store read')
        with projection._core._lock:
            projection._ready()
            store._validate_originals(originals, set())
            value = cls.__new__(cls)
            value._original = value
            value._projection, value._facts = projection, facts
            value._checked_live_facts = None
            value._store, value._originals = store, originals
            value._effect_points = ()
            value._live_sdk_transfer = False
            value._conflict = None
            value._publisher = value._lookup = value._response = None
            value._entered, value._active, value._binding = True, False, binding
            value._exact_response = False
            value._saved_current = current
            value._sdk_evidence_request_attempts = set()
            value._sdk_evidence_key_attempts = set()
            value._sdk_delivery_request_attempts = set()
            value._sdk_delivery_key_attempts = set()
            value._sdk_terminal_request_attempts = set()
            value._sdk_terminal_key_attempts = set()
            return value

    def _nominal(self) -> None:
        if self._original is not self:
            raise ValueError('Copied original Store reconciliation')

    @contextmanager
    def _serialized_facts(self) -> Iterator[None]:
        # Every original descriptor remains locked/pinned through the same
        # current Store snapshot and Owner adoption, including later ordinals.
        with ExitStack() as loans:
            for fact in self._facts:
                loans.enter_context(fact.serialized())
            yield

    def _before_lookup(self) -> None:
        if self._projection._saved:
            # The original saved source, record and all physical facts remain
            # independently current through this same Host/Store frame.
            if self._saved_current is None:
                raise ValueError('Original saved Host current port is unavailable')
            self._saved_current()
            self._projection._current()
            self._validate_facts()
            self._saved_current()
            return
        if self._publisher is None:
            raise ValueError('Original live publisher is unavailable')
        facts = self._facts
        check_count = self._checked_live_facts is not facts
        # The completed view's layout cannot advance. Each use still runs
        # the original bindings, physical facts and Publisher current below.
        if check_count and self._projection._core.publication_commit_result_count(
                self._projection._publication, self._projection._configuration) != len(facts):
            raise ValueError('Incomplete original Store reader inventory')
        for fact in facts:
            fact.before_lookup(self._publisher)
        # Each fact has just been observed after publisher authorization.
        # Multiple facts still need their complete inventory rechecked after
        # the other facts and their publisher callbacks have run.
        if len(facts) > 1:
            self._validate_facts()
        if self._conflict is not None:
            self._projection._core.admit_publication_index_conflict(
                self._projection._publication, self._publisher, self._projection._configuration)
            self._conflict = None
        if check_count:
            self._checked_live_facts = facts

    def _validate_facts(self) -> None:
        for fact in self._facts:
            fact.validate()

    def _closed_lookup_row_fence(self, binding: OriginalHostBinding
                                 ) -> Callable[[_NamespaceReader], None] | None:
        # Raw Store rows and their private input transfers remain inside one
        # installed read. The full Request check still brackets the inspection.
        publisher = self._publisher
        facts = self._facts
        database, connection = self._store._physical, self._store._connection
        if (not self._live_sdk_transfer or publisher is None or len(facts) != 1
                or not self._store._ordinary or type(database) is not _SQLiteByteDatabase
                or not database._ordinary_catalog or type(connection) is not _TrackedSQLiteConnection
                or not connection._closed_eligible()
                or binding._source._observe_roots is not None or binding._state._observe_roots is not None):
            return None
        core = self._projection._core
        callbacks = core._publisher_callbacks(publisher.ticket)
        port = None if callbacks is None else callbacks.original
        if type(port) is not _OriginalPublisherPort or port.binding is not binding:
            return None
        port._require_live()
        fact = facts[0]
        originals, loan = fact._material_originals(), fact.pending_input
        if loan is None or not fact._sealed:
            return None

        def current(reader: _NamespaceReader) -> None:
            current = binding._current
            original = None if current is None else core._inputs.get(current.ticket)
            publication = None if original is None else core._journal_callbacks(original.publication_ticket)
            if (publication is None or publication.reader is not reader
                    or reader.check_unchanged is None or current is None or not self._active or self._binding is not binding
                    or self._publisher is not publisher or self._facts is not facts
                    or self._checked_live_facts is not facts
                    or not fact._active or not fact._same_material_originals(originals)
                    or not fact._sealed or fact.pending_input is not loan):
                raise ValueError('Original live publication lookup reader changed')
            port._require_live()
            binding._require_observation_frame(core, current, binding._observed_reader)
            fact._ready()
            core._owned_input(loan)
            fact._observe_reader()
            reader.check_unchanged(reader)
            port._require_live()

        return current

    def _query(self, read: Callable[[], None]) -> None:
        try:
            read()
        except sqlite3.Error as error:
            # Preserve the actual physical cause if the failure report
            # cannot run in this same protected frame.
            try:
                self._before_lookup()
                if self._response is not None:
                    self._response.transfer_query_failure()
            except BaseException as observation:
                if observation is not error:
                    raise error from observation
            raise

    def prepare(self, *, binding: OriginalHostBinding | None = None) -> None:
        """Forward actual same-snapshot bytes; this performs no semantic finish."""
        core = self._projection._core
        with core._lock:
            self._nominal()
            if self._lookup is None or self._response is None or self._publisher is None:
                raise ValueError('Saved read cannot prepare a live publication observation')
            if self._entered or self._active:
                raise RuntimeError('Original Store inspection cannot be repeated automatically')
            if binding is not None and (type(binding) is not OriginalHostBinding
                    or binding._core is not core or binding._publication is not self._store):
                raise ValueError('Foreign original Store current binding')
            for transfer in (self._lookup, self._response):
                transfer._ready()
                if (transfer.pending_workspace is None or transfer.pending_input is not None
                        or transfer.pending_sources):
                    raise RuntimeError('Original Store inspection requires fresh reserved transfers')
            self._binding = binding
            self._entered = self._active = True
            try:
                with self._serialized_facts():
                    if binding is None:
                        self._store.inspect_publication_projected_attached(
                            self._inspect, self._originals,
                            current=lambda: self._before_lookup())
                    else:
                        binding._store._validate_effect_publication_points(
                            self._effect_points, self._effect_points)
                        # Keep the transport cleanup boundary as a physical effect.
                        # The enclosing Journal Read can lend its original data.
                        stamped_journal = self._live_sdk_transfer and binding._store._ordinary
                        binding.with_publication_store(
                            lambda _, inspect: self._store.inspect_publication_projected_inspected(
                                self._inspect, self._originals, (), namespace=inspect,
                                current=binding._current_observer,
                                before_lookup=self._before_lookup,
                                _before_row=self._closed_lookup_row_fence(binding)),
                            journal_fences=self._effect_points,
                            _sample_stamp=stamped_journal, _lend_journal_facts=stamped_journal,
                            _retain_task_points=self._lookup._retain_task_points)
            finally:
                self._active = False

    def _inspect(self, read: _PublicationRows) -> None:
        lookup, response = self._lookup, self._response
        if lookup is None or response is None:
            raise ValueError('Saved read has no live publication lookup transfer')
        reference: _ObservationSource | None = None
        index: _ObservationSource | None = None
        def reference_row(row: StoredBytes | None) -> None:
            nonlocal reference
            if row is None:
                response.transfer_not_found()
            else:
                reference = lookup.retain_source(row.payload)
        self._projection.project_index_lookup_key(
            lambda key: self._query(lambda: read(key, reference_row)))
        if reference is None:
            return
        index_key = ''
        def select_index(raw: bytes) -> None:
            nonlocal index_key
            # Closed physical CID address only; no scope/key preimage or stored
            # index parsing. Core still verifies the actual body/self reference.
            index_key = LocalByteStore.namespaced_key(
                'publication_contract', self._projection._address(raw, index_key=False))
        lookup.consume_source(reference, select_index)
        def index_row(row: StoredBytes | None) -> None:
            nonlocal index
            if row is None:
                raise LocalStorageError('Original stored index body is missing')
            index = lookup.retain_source(row.payload)
        self._query(lambda: read(index_key, index_row))
        if index is None:
            raise LocalStorageError('Original stored index transfer is incomplete')
        combined = (self._live_sdk_transfer and self._binding is not None
                    and self._binding._observed_reader is not None
                    and self._checked_live_facts is self._facts)
        if combined:
            self._validate_facts()
        else:
            self._before_lookup()
        lookup.transfer_lookup_inputs(reference, index)
        if combined:
            self._validate_facts()
        exact = False

        def select_dependencies(keys: tuple[str, str], original: bool) -> None:
            nonlocal exact
            exact = original
            if not exact:
                def retain_index(raw: bytes) -> None:
                    response.retain_source(raw)
                lookup.consume_source(index, retain_index)

            def contract_rows(rows: tuple[StoredBytes | None, StoredBytes | None]) -> None:
                for row in rows:
                    if row is None:
                        raise LocalStorageError('Original stored publication contract is missing')
                    response.retain_source(row.payload)
            self._query(lambda: read.dependencies(keys, contract_rows))

        self._projection.project_stored_dependencies(select_dependencies)
        if combined and exact:
            self._validate_facts()
        else:
            self._before_lookup()
        if exact:
            request, attempt = response.pending_sources
            response.transfer_exact_stored_inputs(request, attempt)
            if combined:
                self._validate_facts()
            self._exact_response = True
        else:
            actual_index, request, attempt = response.pending_sources
            response.transfer_stored_inputs(request, attempt, actual_index)

    def retire_exact_transports(self) -> bool:
        """Retire only completed staging. The checked Index stays owned."""
        self._nominal()
        if not self._exact_response:
            return True
        projection = self._projection
        with projection._core._lock:
            if self._active or not self._entered or self._response is None or self._lookup is None:
                raise ValueError('Original exact Store observation is unavailable')
            if not projection._core.retire_publication_exact_observation_transport(projection._publication):
                return False
            return self._response.close() and self._lookup.retire_staging_workspace()

    def advance_wait(self, quantum: int) -> tuple[
            int, Literal['append_unknown', 'confirm_uncommitted_failure', 'adopt_committed_index'] | None]:
        """Advance and, when ready, reconcile the same original Store in one Read."""
        self._projection._require_live()
        core = self._projection._core
        with core._lock:
            self._nominal()
            if self._active or not self._entered:
                raise RuntimeError('Original Store observation transfer is not available')
            with self._serialized_facts():
                def consume() -> tuple[
                        int, Literal['append_unknown', 'confirm_uncommitted_failure', 'adopt_committed_index'] | None]:
                    self._before_lookup()
                    progress = core.advance_wait_publication_observation(
                        self._projection._publication, self._projection._configuration, quantum)
                    self._validate_facts()
                    return progress
                return self._current_call(consume, _closed_read=self._live_sdk_transfer)

    def project_observed_index(self, consume: Callable[[bytes, bytes], object]) -> None:
        """Transport the actual admitted index under the same complete File/current frame.

        The existing Core export refuses unfinished, absent, failed or retired
        observations and independently rechecks the original publisher. No action
        code or Python comparison is elevated to admission, ACK or Run success.
        """
        if not callable(consume):
            raise ValueError('Invalid original observed index consumer')
        self._projection._require_live()
        core = self._projection._core
        with core._lock:
            self._nominal()
            if self._active or not self._entered:
                raise RuntimeError('Original Store observation transfer is not available')
            with self._serialized_facts():
                def project() -> None:
                    self._before_lookup()
                    def transfer(identity: bytes, body: bytes) -> None:
                        self._validate_facts()
                        if consume(identity, body) is not None:
                            raise ValueError('Invalid synchronous observed index consumer result')
                        # Failed consumers/current checks retain the same output
                        # reservations until explicit original-loan cleanup.
                        self._validate_facts()
                    self._projection.project_observed_index(transfer)
                self._current_call(project)

    def project_run_state(self, observed_at: _Input,
                          consume: Callable[[bytes], object]) -> None:
        """Keep all original File facts/current Store through Core observation.

        Core independently checks the completed stored chain and Account read.
        No action, physical COMMIT return or Python comparison supplies status.
        """
        if not callable(consume):
            raise ValueError('Invalid original Run observation consumer')
        self._projection._require_live()
        core = self._projection._core
        with core._lock:
            self._nominal()
            core._owned_input(observed_at)
            if self._active or not self._entered:
                raise RuntimeError('Original Store observation transfer is not available')
            with self._serialized_facts():
                def project() -> None:
                    self._before_lookup()
                    def transfer(raw: bytes) -> None:
                        self._validate_facts()
                        if consume(raw) is not None:
                            raise ValueError('Invalid synchronous Run observation consumer result')
                        self._validate_facts()
                    self._projection.project_run_state(observed_at, transfer)
                self._current_call(project)

    def project_sdk_delivery_lookup(self, request: _Input, original_run: int,
                                    consume: Callable[[bytes], object]) -> None:
        """Keep all original reader facts and current Store around each projection.

        The physical consumer does not choose scope, authority, comparison or
        acceptance. Failures retain exact output/request/reader custody.
        """
        if not callable(consume):
            raise ValueError('Invalid original SDK read Store consumer')
        core = self._projection._core
        with core._lock:
            self._nominal()
            core._owned_input(request)
            if self._active or not self._entered:
                raise RuntimeError('Original Store observation transfer is not available')
            with self._serialized_facts():
                def project() -> None:
                    self._before_lookup()
                    def transfer(value: bytes) -> None:
                        self._validate_facts()
                        if consume(value) is not None:
                            raise ValueError('Invalid synchronous SDK read Store consumer result')
                        self._validate_facts()
                    self._projection.project_sdk_delivery_lookup(request, original_run, transfer)
                self._current_call(project)

    def _current_call(self, consume: Callable[[], _T], *, _closed_read: bool = False) -> _T:
        # File/Core locks are held by the caller before the fresh Store frame.
        # Reuse the original binding after prepare; never manufacture a grant
        # from its earlier read or from physical COMMIT success.
        if self._binding is None:
            return consume()
        captured: list[_T] = []
        closed_read = _closed_read and self._store._ordinary
        stamped_journal = self._live_sdk_transfer and self._binding._store._ordinary
        self._binding.inspect_publication(lambda _current, _publication: captured.append(consume()),
                                          _sample_stamp=closed_read or stamped_journal,
                                          _closed_read=closed_read)
        if len(captured) != 1:
            raise RuntimeError('Incomplete original Store current observation')
        return captured[0]
