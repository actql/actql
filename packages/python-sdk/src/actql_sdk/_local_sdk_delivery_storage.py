"""Original Core delivery CAS to physical SQLite; not a Read/Run Owner."""
from collections.abc import Callable
from contextlib import nullcontext as _nullcontext
from typing import TypeVar

from ._local_core import _Input, _Output, _Workspace, LocalCoreError
from ._local_storage import (
    ByteWrite, LocalByteStore, LocalStorageCommitUnknown, LocalStorageError, _NamespaceReader,
    _DELIVERY_ORIGINAL_POINT_WORKSPACE, _BODY_BUNDLE_WORKSPACE, _JournalMutationGroup,
)
from ._local_host_binding import _PublicationInspection
from ._local_store_reconciliation import OriginalStoreReconciliation
from ._local_reader_facts import OriginalReaderFacts

_PLAN_BYTES = 1048576
_PLAN_WORKSPACE = 16 * _PLAN_BYTES + 8192
_T = TypeVar('_T')


class SDKDeliveryStorageCleanupPending(RuntimeError):
    def __init__(self, storage: 'OriginalSDKDeliveryStore') -> None:
        super().__init__('Original SDK delivery storage cleanup is pending')
        self.cleanup_storage = storage


class OriginalSDKDeliveryStore:
    """Keep original Store/current/reader/input/output loans during one CAS.

    Core prepares all first-installation writes before any ordinal is applied.
    Its output stays borrowed through the seven rows and the final current
    check. Partial or unknown COMMIT is not replayed, acknowledged or converted
    into payload delivery. Inventory quota and durable usage adoption are
    separate original Owner obligations. This does not close the parent Run.
    """
    def __init__(self, original: OriginalStoreReconciliation, *,
                 cleanup: Callable[[], bool]) -> None:
        if type(original) is not OriginalStoreReconciliation or not callable(cleanup):
            raise ValueError('Invalid original SDK delivery Store custody')
        original._nominal()
        if (original._binding is None
                or original._binding._core is not original._projection._core
                or original._binding._publication is not original._store):
            raise ValueError('Original SDK delivery requires its same Store binding')
        self._original, self._observation = self, original
        self._core = original._projection._core
        self._workspace_cleanup = cleanup
        self._workspace: _Workspace | None = None
        self._uncertain_ticket: int | None = None
        self._active = self._closing = False
        self._attempted = original._sdk_delivery_request_attempts
        self._keys_attempted = original._sdk_delivery_key_attempts
        self._terminal_attempted = original._sdk_terminal_request_attempts
        self._terminal_keys_attempted = original._sdk_terminal_key_attempts
        self._first_outputs: dict[int, _Output] = {}
        self._committed_first: set[int] = set()
        self._payload_outputs: dict[int, _Output] = {}
        self._uncertain_payload: dict[int, int] = {}
        self._payload_facts: dict[int, OriginalReaderFacts] = {}
        self._payload_binding_originals: dict[int, tuple[_Output, OriginalReaderFacts]] = {}
        self._payload_reader_borrows: dict[int, object] = {}
        with self._core._lock:
            original._projection._ready()
            self._uncertain_ticket = self._core._next_ticket
            try:
                self._workspace = self._core.reserve_workspace(
                    _PLAN_WORKSPACE + _DELIVERY_ORIGINAL_POINT_WORKSPACE + _BODY_BUNDLE_WORKSPACE,
                    stopped=lambda: not self._active, cleanup=cleanup)
            except BaseException as failure:
                if (self._uncertain_ticket not in self._core._inputs
                        and self._uncertain_ticket not in self._core._released):
                    self._uncertain_ticket = None
                raise SDKDeliveryStorageCleanupPending(self) from failure
            self._uncertain_ticket = None

    def _nominal(self) -> None:
        if self._original is not self:
            raise ValueError('Copied original SDK delivery Store custody')
        self._observation._nominal()

    def original_first_output(self, request: _Input) -> _Output:
        """Exact cleanup/codec custody, never a reconstructed read permit."""
        with self._core._lock:
            self._nominal()
            self._core._owned_input(request)
            if (self._active or self._closing
                    or request.ticket not in self._committed_first):
                raise ValueError('Original first delivery custody is unavailable')
            output = self._first_outputs.get(request.ticket)
            if output is None:
                raise ValueError('Original first delivery holder is unavailable')
            self._core._owned_output(output, 'publication_commit_export')
            return output

    def close_original_first(self, request: _Input) -> bool:
        """Release the same first-preparation loan; no lookup/write/cancel."""
        with self._core._lock:
            self._nominal()
            self._core._owned_input(request)
            if self._active:
                return False
            if request.ticket in self._payload_reader_borrows:
                return False
            if not self._close_payload_output(request.ticket):
                return False
            output = self._first_outputs.get(request.ticket)
            if output is not None:
                if not self._core.close_publication_commit_export(output):
                    return False
                del self._first_outputs[request.ticket]
                self._committed_first.discard(request.ticket)
            self._payload_facts.pop(request.ticket, None)
            self._payload_binding_originals.pop(request.ticket, None)
            return True

    def prepare_live_payload(self, request: _Input, observed_at_ms: int) -> OriginalReaderFacts:
        if self._observation._projection._saved:
            raise ValueError('Original live return control requires a live publication')

        def prepare(first: _Output, configuration: int) -> OriginalReaderFacts:
            pair = self._core.prepare_publication_sdk_payload_selection(first, observed_at_ms, configuration)
            if self._closing:
                raise RuntimeError('Original SDK delivery storage is closing')
            return self._selected_original_payload(pair)

        return self._payload_observation(request, prepare)

    def check_live_return(self, request: _Input, configuration: int) -> None:
        with self._core._lock:
            self._nominal()
            first = self.original_first_output(request)
            observation = self._observation
            binding = observation._binding
            if binding is None or observation._projection._saved or self._closing:
                raise ValueError('Original Local live return reader is unavailable')
            binding.inspect(lambda _: self._core.validate_publication_sdk_live_return(first, configuration))

    def _payload_observation(self, request: _Input,
                             action: Callable[[_Output, int], _T], *,
                             original: tuple[_Output, OriginalReaderFacts] | None = None,
                             saved_descriptor: OriginalReaderFacts | None = None) -> _T:
        """Use the same Store/physical generation/current frame for byte ports."""
        with self._core._lock:
            self._nominal()
            first = self.original_first_output(request)
            observation = self._observation
            facts = observation._facts
            fact = self._bound_payload_fact(request, first, original)
            if self._active or observation._active or not observation._entered:
                raise RuntimeError('Original SDK payload Store observation is unavailable')
            self._active = True
            try:
                with observation._serialized_facts():
                    def inspect() -> _T:
                        if saved_descriptor is not None:
                            self._observe_saved_material(saved_descriptor)
                        elif fact is None:
                            observation._before_lookup()
                        else:
                            self._observe_bound_material(request, first, fact, original)
                        result = action(first, observation._projection._configuration)
                        if saved_descriptor is not None:
                            self._observe_saved_material(saved_descriptor)
                        elif fact is None:
                            observation._validate_facts()
                        else:
                            self._observe_bound_material(request, first, fact, original)
                        self._core._owned_output(first, 'publication_commit_export')
                        if self._closing:
                            raise RuntimeError('Original SDK delivery storage is closing')
                        return result
                    return observation._current_call(
                        inspect, _closed_read=fact is not None or saved_descriptor is not None)
            except BaseException:
                # A failed final public current/physical fence is not a
                # successful material observation. Retain cleanup loans only.
                for original_fact in facts:
                    if type(original_fact) is OriginalReaderFacts:
                        original_fact._original_material = None
                raise
            finally:
                self._active = False

    def _bound_payload_fact(self, request: _Input, first: _Output,
                            original: tuple[_Output, OriginalReaderFacts] | None
                            ) -> OriginalReaderFacts | None:
        observation = self._observation
        if (original is not None
                and self._payload_binding_originals.get(request.ticket) is original
                and self._first_outputs.get(request.ticket) is first is original[0]
                and self._payload_facts.get(request.ticket) is original[1]
                and observation._saved_current is not None
                and observation._projection._saved
                and len(observation._facts) == 1
                and observation._facts[0] is original[1]
                and original[1]._projection is observation._projection):
            return original[1]
        return None

    def _observe_saved_material(self, fact: OriginalReaderFacts) -> None:
        """Reobserve the selected FD; the current guest phase checks its records."""
        observation = self._observation
        if (observation._saved_current is None or len(observation._facts) != 1
                or observation._facts[0] is not fact
                or observation._projection is not fact._projection):
            raise ValueError('Foreign original Saved delivery reader')
        observation._nominal()
        observation._saved_current()
        observation._projection._current()
        fact.observe_original_material(require_original=True)
        observation._saved_current()

    def _observe_bound_material(self, request: _Input, first: _Output,
                                fact: OriginalReaderFacts,
                                original: tuple[_Output, OriginalReaderFacts] | None) -> None:
        """Observe the same admitted facts; the bound Core port checks current.

        The original SDK Source and Sealed-record checks still run in each
        caller, including terminal preparation and validation of the staged
        successors. Each boundary reobserves the original physical reader.
        """
        observation = self._observation
        if self._bound_payload_fact(request, first, original) is not fact:
            raise ValueError('Original bound Saved payload material changed')
        observation._nominal()
        observation._saved_current()
        observation._projection._current()
        fact.observe_original_material()
        observation._saved_current()
        if self._bound_payload_fact(request, first, original) is not fact:
            raise ValueError('Original bound Saved payload material changed')
        self._core._owned_output(first, 'publication_commit_export')

    def _selected_original_payload(self, pair: int) -> OriginalReaderFacts:
        result, binding = divmod(pair, 8)
        matches = [fact for fact in self._observation._facts
                   if fact._result == result and fact._binding_index == binding]
        if len(matches) != 1:
            raise ValueError('Original SDK selected reader inventory is unavailable')
        return matches[0]

    def bind_original_payload(self, request: _Input, observed_at_ms: int,
                              fact: OriginalReaderFacts, *, before_descriptor: bool = False) -> None:
        """Bind the exact original Sealed record to a completed first delivery.

        Descriptor admission groups Saved codec, selection, binding and the
        initial input check in the same synchronous Store read. File acquisition
        starts after this frame and leaves the later current checks independent.
        """
        with self._core._lock:
            self._nominal()
            if (type(fact) is not OriginalReaderFacts
                    or not any(original is fact for original in self._observation._facts)):
                raise ValueError('Foreign original SDK payload reader facts')
            retained = self._payload_facts.get(request.ticket)
            if retained is not None and retained is not fact:
                raise ValueError('Original SDK payload record cannot be replaced')
            self._payload_binding_originals.pop(request.ticket, None)
            accepted: list[tuple[_Output, OriginalReaderFacts]] = []
            def bind(first: _Output, configuration: int) -> None:
                # Retain physical custody before the Core callback. Failure is
                # unresolved custody, never a successful selected descriptor.
                self._payload_facts[request.ticket] = fact
                if before_descriptor and self._observation._projection._saved:
                    self._core.prepare_publication_sdk_saved_payload(first, fact._record, observed_at_ms,
                        configuration, fact._result, fact._binding_index)
                else:
                    self._core.bind_publication_sdk_payload_record(first, fact._record,
                        configuration, fact._result, fact._binding_index)
                    if before_descriptor:
                        self._core.prepare_publication_sdk_payload_input(first, observed_at_ms, configuration)
                accepted.append((first, fact))
            # The first COMMIT already used this guest-selected Sealed
            # record. Bracket descriptor preparation with its physical FD
            # facts; the same guest holder validates current rows and grant.
            descriptor = fact if before_descriptor and retained is fact else None
            self._payload_observation(request, bind, saved_descriptor=descriptor)
            if (len(accepted) != 1 or self._first_outputs.get(request.ticket) is not accepted[0][0]
                    or self._payload_facts.get(request.ticket) is not fact):
                raise ValueError('Original SDK payload binding changed')
            # Retain originals only after the actual bind and full final facts
            # returned. The earlier fact entry remains cleanup custody only.
            if self._observation._projection._saved:
                self._payload_binding_originals[request.ticket] = accepted[0]

    def prepare_original_input(self, request: _Input, observed_at_ms: int) -> None:
        """Check original current/backpressure before advancing a file reader."""
        self._payload_observation(request, lambda first, configuration:
            self._core.prepare_publication_sdk_payload_input(first, observed_at_ms, configuration),
            original=self._payload_binding_originals.get(request.ticket))

    def _reserve_payload_output(self, request: _Input, *, maximum: int = _PLAN_BYTES,
                                source: bytes | None = None) -> _Output:
        if request.ticket in self._payload_outputs or request.ticket in self._uncertain_payload:
            raise RuntimeError('Original SDK payload cleanup is pending')
        ticket = self._core._next_ticket
        self._uncertain_payload[request.ticket] = ticket
        try:
            projection = self._observation._projection
            reserve = (self._core.reserve_saved_result_export if projection._saved
                       else self._core.reserve_publication_commit_export)
            if source is None:
                output = reserve(projection._publication, cleanup=self._workspace_cleanup, maximum=maximum)
            else:
                output = reserve(projection._publication, cleanup=self._workspace_cleanup,
                                 maximum=maximum, source=source)
        except BaseException:
            if ticket not in self._core._inputs and ticket not in self._core._released:
                del self._uncertain_payload[request.ticket]
            raise
        # Register immediately, before any current/Store/copy callback can fail.
        self._payload_outputs[request.ticket] = output
        del self._uncertain_payload[request.ticket]
        return output

    def produce_original_chunk(self, request: _Input, chunk: bytes, observed_at_ms: int,
                               *, eof: bool) -> tuple[_Output, bytes]:
        """Produce and copy the exact output within one original read frame."""
        with self._core._lock:
            if type(eof) is not bool or type(chunk) is not bytes or len(chunk) > 65536:
                raise ValueError('Invalid original SDK payload chunk')
            def produce(first: _Output, configuration: int) -> tuple[_Output, bytes]:
                output = self._reserve_payload_output(request, source=chunk)
                self._core.produce_publication_sdk_payload_chunk(
                    output, first, observed_at_ms, configuration, eof=eof)
                return output, self._core.read_publication_commit_material(output)
            return self._payload_observation(request, produce,
                original=self._payload_binding_originals.get(request.ticket))

    def confirm_original_chunk(self, request: _Input, output: _Output) -> int:
        """Record acceptance of the exact offered chunk, never authorize a read."""
        with self._core._lock:
            self._nominal()
            self._core._owned_input(request)
            if self._active or self._payload_outputs.get(request.ticket) is not output:
                raise ValueError('Foreign or active original SDK payload output')
            return self._core.confirm_publication_sdk_payload_chunk(output)

    def observe_original_terminal(self, request: _Input) -> None:
        """Lookup only: Core validates the saved receipt/head in the same Store.

        An exception preserves original custody and classification. This does
        not retry a write, issue another attempt or emit a reader EOF marker.
        """
        self._payload_observation(request, lambda first, configuration:
            self._core.observe_publication_sdk_terminal(first, configuration),
            original=self._payload_binding_originals.get(request.ticket))

    def persist_original_terminal(self, request: _Input, observed_at_ms: int, *,
                                  cancelled: bool = False) -> None:
        """Apply Core's original terminal successor CAS exactly once.

        Core validates the actual rows before COMMIT. A confirmed COMMIT
        completes that exact proposal. An Unknown uses explicit lookup of
        the same attempt. Cleanup keeps both original output loans.
        """
        with self._core._lock:
            self._nominal()
            first = self.original_first_output(request)
            observation = self._observation
            binding = observation._binding
            if (self._active or observation._active or not observation._entered
                    or self._workspace is None or binding is None):
                raise RuntimeError('Original SDK terminal Store is unavailable')
            self._core._owned(self._workspace)
            if request.ticket in self._terminal_attempted:
                raise LocalStorageError('Original terminal write requires lookup; replay is unavailable')
            original = self._payload_binding_originals.get(request.ticket)
            fact = self._bound_payload_fact(request, first, original)
            self._terminal_attempted.add(request.ticket)
            expected_generations = (0, 1) if cancelled else (0, 0, 1)
            count = len(expected_generations)
            self._active = True
            writes: tuple[ByteWrite, ...] = ()
            output: _Output | None = None
            try:
                with observation._serialized_facts():
                    def project(ordinal: int, consume: Callable[[ByteWrite], None]) -> None:
                        if len(writes) != count or not 0 <= ordinal < count:
                            raise ValueError('Incomplete original SDK terminal material')
                        # Fixed rows from one funded Core output. Physical CAS
                        # validates each generation; facts bracket the group.
                        consume(writes[ordinal])
                    def confirm_reader(*, before_guest: bool = False) -> None:
                        if fact is not None:
                            # The guest checks the Source and exact bound
                            # Sealed record in this transaction. Observe the
                            # original FD on each side of that guest step.
                            self._observe_bound_material(request, first, fact, original)
                        elif before_guest:
                            observation._before_lookup()
                        else:
                            observation._validate_facts()
                    def before_commit() -> None:
                        if output is None:
                            raise ValueError('Lost original SDK terminal output loan')
                        confirm_reader(before_guest=True)
                        self._core.produce_publication_sdk_terminal_storage(
                            output, first, observed_at_ms, observation._projection._configuration,
                            cancelled=cancelled)
                        confirm_reader()
                        self._core._owned_output(output, 'publication_commit_export')
                        self._core._owned_output(first, 'publication_commit_export')
                        if self._closing:
                            raise RuntimeError('Original SDK terminal Store is closing')
                    def apply(_current: _Output, lend: _PublicationInspection) -> tuple[int, ...] | None:
                        def inspect(reader: _NamespaceReader, take: Callable[[], None]) -> None:
                            def prepare() -> None:
                                nonlocal writes, output
                                confirm_reader(before_guest=True)
                                output = self._reserve_payload_output(request, maximum=1)
                                proposal = self._core.produce_publication_sdk_terminal_storage(
                                    output, first, observed_at_ms, observation._projection._configuration,
                                    cancelled=cancelled, prepare=True)
                                if proposal is None or len(proposal.writes) != count:
                                    raise ValueError('Incomplete original SDK terminal proposal')
                                writes = proposal.writes
                                head_key = proposal.replay_key
                                if head_key in self._terminal_keys_attempted:
                                    raise LocalStorageError('Original terminal key requires lookup; replay is unavailable')
                                self._terminal_keys_attempted.add(head_key)
                                confirm_reader()
                                if self._closing:
                                    raise RuntimeError('Original SDK terminal Store is closing')
                                take()
                            lend(reader, prepare)

                        store = observation._store
                        predecessor = (fact is not None and store._ordinary
                                       and binding._returned_publication_reader > 0)
                        with store._observe_sqlite_write() if predecessor else _nullcontext():
                            return store.compare_exchange_projected_inspected(
                                count, project, observation._originals, (), inspect=inspect,
                                current=binding._current_observer, before_commit=before_commit,
                                _sdk_delivery_prewrite=True, _sdk_terminal_precommit=True)

                    generations = binding.with_publication_write(
                        apply, _lend_journal_facts=observation._saved_current is not None)
                if generations is None:
                    raise LocalStorageError('Original terminal CAS conflicted; lookup is required')
                if output is None or generations != expected_generations:
                    raise LocalStorageError('Original terminal commit confirmation changed')
                self._core.confirm_publication_sdk_terminal_commit(output, first)
            except BaseException:
                if fact is not None:
                    fact._original_material = None
                raise
            finally:
                writes = ()
                self._active = False

    def _close_payload_output(self, ticket: int) -> bool:
        if ticket in self._uncertain_payload:
            if not self._core._closed:
                return False
            del self._uncertain_payload[ticket]
        output = self._payload_outputs.get(ticket)
        if output is not None:
            if not self._core.close_publication_commit_export(output):
                return False
            del self._payload_outputs[ticket]
        return True

    def close_original_payload_output(self, request: _Input) -> bool:
        """Return the same child loans before first preparation/workspace close."""
        with self._core._lock:
            self._nominal()
            self._core._owned_input(request)
            if self._active:
                return False
            return self._close_payload_output(request.ticket)

    def persist(self, request: _Input, original_run: int, *, observed_at_ms: int = 0) -> tuple[int, ...]:
        with self._core._lock:
            self._nominal()
            self._core._owned_input(request)
            if (self._active or self._closing or self._workspace is None
                    or self._observation._active or not self._observation._entered):
                raise RuntimeError('Original SDK delivery storage is unavailable')
            if type(original_run) is not int or not 0 < original_run < 2**31:
                raise ValueError('Invalid original SDK delivery Run')
            self._core._owned(self._workspace)
            self._observation._projection._ready()
            if request.ticket in self._attempted:
                raise LocalStorageError('Original delivery write requires lookup; replay is unavailable')
            observation = self._observation
            binding = observation._binding
            assert binding is not None
            saved_fact = observation._facts[0] if observation._saved_current is not None else None

            def check_reader(*, before_lookup: bool = False) -> None:
                if saved_fact is not None:
                    self._observe_saved_material(saved_fact)
                elif before_lookup:
                    observation._before_lookup()
                else:
                    observation._validate_facts()
            self._attempted.add(request.ticket)
            self._active = True
            writes: tuple[ByteWrite, ...] = ()
            precommit_frame: Callable[[], None] | None = None
            try:
                with observation._serialized_facts():
                    def project(ordinal: int, consume: Callable[[ByteWrite], None]) -> None:
                        if len(writes) != 7 or not 0 <= ordinal < 7:
                            raise ValueError('Incomplete original SDK delivery write material')
                        consume(writes[ordinal])
                    def before_commit() -> None:
                        if precommit_frame is None:
                            raise LocalStorageError('Original SDK delivery reader is unavailable')
                        precommit_frame()
                        check_reader(before_lookup=True)
                        precommit_frame()
                        outputs = observation._projection.pending_outputs
                        if len(outputs) != 1:
                            raise ValueError('Lost original SDK delivery output borrow')
                        # The prepared holder rechecks current Account read,
                        # original Run/stored-chain and independent publisher.
                        self._core.validate_publication_sdk_read_delivery_storage(
                            outputs[0], request, original_run, observation._projection._configuration)
                        check_reader()
                        precommit_frame()
                        self._nominal()
                        if self._closing:
                            raise RuntimeError('Original SDK delivery storage is closing')
                        # Register exact custody before moving it or invoking
                        # physical output cleanup. A trap/failed cleanup keeps
                        # this loan here, including when COMMIT never starts.
                        output = outputs[0]
                        self._first_outputs[request.ticket] = output
                        observation._projection.retain_sdk_delivery_custody(output)
                        if not self._core.retire_publication_sdk_delivery_output(output):
                            raise LocalCoreError('original_sdk_first_transport_cleanup', -9)
                        if self._closing:
                            raise RuntimeError('Original SDK delivery storage is closing')
                    def apply(current: _Output, lend: _PublicationInspection) -> tuple[int, ...] | None:
                        def inspect(reader: _NamespaceReader, take: Callable[[], None]) -> None:
                            def prepare() -> None:
                                nonlocal precommit_frame
                                _, callbacks = self._core._mutation_receiver(binding, publication=True)
                                if callbacks is None or callbacks.reader is not reader:
                                    raise LocalStorageError('Original SDK delivery reader is unavailable')

                                def require_frame() -> None:
                                    if callbacks.failure is not None:
                                        raise callbacks.failure
                                    _, selected = self._core._mutation_receiver(binding, publication=True)
                                    if (binding._current is not current or selected is not callbacks
                                            or callbacks.reader is not reader):
                                        raise LocalStorageError('Original SDK delivery reader changed')

                                require_frame()
                                check_reader(before_lookup=True)

                                def transfer(proposal: _JournalMutationGroup) -> None:
                                    nonlocal writes
                                    if len(proposal.writes) != 7:
                                        raise ValueError('Incomplete original SDK first proposal')
                                    writes = proposal.writes
                                    attempt_key = proposal.replay_key
                                    if attempt_key in self._keys_attempted:
                                        raise LocalStorageError('Original delivery key requires lookup; replay is unavailable')
                                    self._keys_attempted.add(attempt_key)
                                    # One bounded proposal is consumed inside this
                                    # same locked transaction. Keep its full facts
                                    # before/after the group, plus the independent
                                    # precommit checks; no COMMIT occurs in take().
                                    check_reader()
                                    take()
                                    check_reader()

                                precommit_frame = require_frame
                                try:
                                    observation._projection.project_sdk_read_delivery_storage(
                                        request, original_run, transfer, require_frame=require_frame,
                                        observed_at_ms=observed_at_ms)
                                finally:
                                    precommit_frame = None
                            lend(reader, prepare)

                        store = observation._store
                        predecessor = (saved_fact is not None and store._ordinary
                                       and binding._returned_publication_reader > 0)
                        with store._observe_sqlite_write() if predecessor else _nullcontext():
                            return store.compare_exchange_projected_inspected(
                                7, project, observation._originals, (), inspect=inspect,
                                current=binding._current_observer, before_commit=before_commit,
                                _sdk_delivery_prewrite=True, _sdk_first_evidence=True)

                    try:
                        generations = binding.with_publication_write(apply, _lend_journal_facts=saved_fact is not None)
                    except LocalStorageCommitUnknown as primary:
                        output = self._first_outputs.get(request.ticket)
                        if output is not None and primary.cleanup_store is observation._store:
                            try:
                                self._core.observe_publication_sdk_first_commit(
                                    output, request, original_run, confirmed=False)
                            except BaseException as recording:
                                raise primary from recording
                        raise
                if generations is None:
                    raise LocalStorageError('Original delivery physical CAS conflicted; lookup is required')
                # The exact prepared holder may survive a rollback or a lost
                # reply. Advance the Common state only on physical observation.
                try:
                    self._core.observe_publication_sdk_first_commit(
                        self._first_outputs[request.ticket], request, original_run, confirmed=True)
                except BaseException as recording:
                    raise LocalStorageCommitUnknown(observation._store, commit_confirmed=True,
                                                    cleanup_error=recording) from recording
                self._committed_first.add(request.ticket)
                if saved_fact is not None:
                    self._payload_facts[request.ticket] = saved_fact
                return generations
            finally:
                writes = ()
                self._active = False

    def close(self) -> bool:
        with self._core._lock:
            self._nominal()
            self._closing = True
            if self._active or self._observation._projection.pending_outputs:
                return False
            if self._payload_reader_borrows:
                return False
            if self._uncertain_ticket is not None and not self._core._closed:
                return False
            for ticket in tuple(set(self._payload_outputs) | set(self._uncertain_payload)):
                if not self._close_payload_output(ticket):
                    return False
            for ticket, output in tuple(self._first_outputs.items())[::-1]:
                if not self._core.close_publication_commit_export(output):
                    return False
                del self._first_outputs[ticket]
                self._committed_first.discard(ticket)
                self._payload_facts.pop(ticket, None)
                self._payload_binding_originals.pop(ticket, None)
            if self._workspace is not None:
                if not self._core.close_workspace(self._workspace):
                    return False
                self._workspace = None
            return True
