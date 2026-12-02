"""Original physical Host supplier for the existing Common current/scope Owner."""
from collections.abc import Callable, Iterator
from contextlib import AbstractContextManager as _ContextManager, contextmanager
import hashlib
import json
from threading import get_ident
from types import MethodType
from typing import Any, TypeVar

from ._local_core import (LocalCore, _Input, _Output, _Workspace, _PhysicalInput,
                          _PublisherCallbacks, _HOST_CURRENT_HEADER)
from ._local_files import LocalFileRoot
from ._local_host_files import LocalHostFiles, _HostFile
from ._local_storage import (ByteFence, LocalByteStore, LocalStorageError, StoredBytes,
                             LocalStorageCommitUnknown as _LocalStorageCommitUnknown,
                             _ClosedReadBaseline, _FIRST_STORAGE_VALIDATION_EXPORT, _NamespaceReader,
                             _SQLiteReadObservation,
                             _SAVED_READER_FACTS_EXPORT,
                             _TERMINAL_STORAGE_EXPORT)
from ._local_submission import LocalSubmissionAuthority, _KEY as _SUBMISSION_EPOCH_KEY
from ._local_storage_physical import _TrackedSQLiteConnection

_T = TypeVar('_T')
_PublicationInspection = Callable[[_NamespaceReader, Callable[[], object]], None]


class _OriginalPublisherPort:
    """The installed physical current fence for the Common publisher."""
    __slots__ = ('original', 'core', 'binding', 'installation', 'observer',
                 'current_callback', 'output', 'physical',
                 'callbacks', 'failure')

    def __init__(self, binding: 'OriginalHostBinding') -> None:
        self.original = self
        self.core, self.binding = binding._core, binding
        self.installation = binding._source._installation
        self.observer = binding._current_observer
        self.current_callback = self.current
        self.output: _Output | None = None
        self.physical: _PhysicalInput | None = None
        self.callbacks: _PublisherCallbacks | None = None
        self.failure: BaseException | None = None
        self._require_original()

    def _require_original(self) -> None:
        from ._local_installation import OriginalLocalInstallation
        binding, installation = self.binding, self.installation
        if self.failure is not None:
            raise self.failure
        if (self.original is not self or type(binding) is not OriginalHostBinding
                or binding._original is not binding or binding._core is not self.core
                or binding._closing or type(installation) is not OriginalLocalInstallation
                or installation._original is not installation or installation._closing
                or installation._core is not self.core or installation._binding is not binding
                or binding._source._installation is not installation
                or binding._state._installation is not installation
                or binding._current_observer is not self.observer
                or type(self.observer) is not MethodType
                or self.observer.__self__ is not binding
                or self.observer.__func__ is not OriginalHostBinding.current
                or type(binding.current) is not MethodType
                or binding.current.__self__ is not binding
                or binding.current.__func__ is not OriginalHostBinding.current
                or type(self.current_callback) is not MethodType
                or self.current_callback.__self__ is not self
                or self.current_callback.__func__ is not _OriginalPublisherPort.current):
            raise ValueError('Original Local physical publisher changed or retired')

    def _require_reservation(self, core: LocalCore, current: Callable[[], bool]) -> None:
        self._require_original()
        if (core is not self.core or current is not self.current_callback
                or self.output is not None
                or self.physical is not None or self.callbacks is not None):
            raise ValueError('Original Local physical publisher is already bound or foreign')

    def _bind(self, output: _Output, physical: _PhysicalInput,
              callbacks: _PublisherCallbacks) -> None:
        # The Core has already retained the issued output and physical input.
        # Even a refused bind therefore leaves its original cleanup reachable.
        self.output, self.physical, self.callbacks = output, physical, callbacks
        self._require_live()

    def _require_live(self) -> None:
        self._require_original()
        output, physical, callbacks, core = self.output, self.physical, self.callbacks, self.core
        if (type(output) is not _Output or type(physical) is not _PhysicalInput
                or type(callbacks) is not _PublisherCallbacks
                or core._closing or core._closed or getattr(core, '_retired', False)
                or core._inputs.get(output.ticket) is not physical
                or physical.publisher is not callbacks or callbacks.original is not self
                or callbacks.current is not self.current_callback):
            raise ValueError('Original Local physical publisher loan changed or retired')
        core._owned_output(output, 'publisher')

    def _fail(self, error: BaseException) -> BaseException:
        if self.failure is None:
            self.failure = error
        span = getattr(self.core, '_invocation_observation', None)
        if type(span) is _InvocationObservation:
            span._fail(self.failure)
        return self.failure

    def current(self) -> bool:
        try:
            self._require_live()
            self.observer()
            return True
        except BaseException as error:
            raise self._fail(error)

class _InvocationObservation:
    """One closed Wasm call, not a cached permission or a reader loan.

    Original Account decisions still run. Physical files are observed before
    entry, before/after effect imports and before return; closed read-only
    imports retain live identity and SQL checks rather than repeating the
    complete filesystem walk. Nothing survives the synchronous invocation.
    """
    __slots__ = ('binding', 'core', 'reader', 'connection', 'current', 'input',
                 'epoch', 'thread', 'operation', 'failure', 'suspended', 'active',
                 'admitted', 'disabled', 'checking_physical', 'platform', 'publisher',
                 'wasm_export', 'closed_import',
                 'statement_epoch', 'effect_seen', 'saved_read_phase', 'installed_read_phase')

    def __init__(self, binding: 'OriginalHostBinding', reader: _NamespaceReader,
                 connection: _TrackedSQLiteConnection) -> None:
        if binding._current is None or binding._input is None or binding._frame_epoch is None:
            raise ValueError('Original closed Local observation is unavailable')
        self.binding, self.core, self.reader, self.connection = binding, binding._core, reader, connection
        self.current, self.input, self.epoch = binding._current, binding._input, binding._frame_epoch
        self.thread = get_ident()
        self.operation = self.core._host_operation_id
        self.platform = getattr(self.core, '_platform_vm_original', None)
        self.publisher: _OriginalPublisherPort | None = None
        self.wasm_export: str | None = None
        self.closed_import = False
        self.statement_epoch = connection._closed_statement_epoch
        self.effect_seen = False
        self.saved_read_phase = False
        self.installed_read_phase = False
        self.failure: BaseException | None = None
        self.suspended = False
        self.active = True
        self.admitted = False
        self.disabled = False
        self.checking_physical = False

    def _fail(self, error: BaseException) -> BaseException:
        if self.failure is None:
            self.failure = error
        return self.failure

    def _guard_sql(self) -> None:
        try:
            if self.failure is not None:
                raise self.failure
            if (not self.active or not self.admitted or get_ident() != self.thread
                    or self.core._invocation_observation is not self or not self.core._invoking
                    or self.core._closing or self.core._closed or self.core._retired
                    or self.connection._closed_invocation is not self
                    or self.binding._store._connection is not self.connection
                    or not self.connection._closed_eligible()):
                raise ValueError('Original closed SQLite invocation changed or retired')
            if (self.wasm_export is not None and
                    self.connection._closed_statement_epoch != self.statement_epoch):
                raise LocalStorageError('Closed Local SQLite statement changed')
        except BaseException as error:
            raise self._fail(error)

    def _reuse_sql_snapshot(self) -> bool:
        # Only an audited import called by the retained actual Wasm export can
        # exclude arbitrary Python between its checks. Effects and physical
        # boundaries always observe the complete main/TEMP schema and rows.
        if (self.wasm_export is None or not self.closed_import or self.suspended
                or self.checking_physical or not self.admitted):
            return False
        self._guard_sql()
        return True

    def delivery_reader(self) -> _NamespaceReader:
        _, publication = self.binding._core._mutation_receiver(self.binding, publication=True)
        if publication is not None and publication.reader is not None:
            return publication.reader
        return self.reader

    def delivery_read_baseline(self) -> _ClosedReadBaseline | None:
        baseline = self.reader._delivery_read_baseline
        if baseline is not None and self.wasm_export is not None:
            return baseline(self.wasm_export)
        return None

    def supports_saved_census_read(self) -> bool:
        if (self.wasm_export is None or not self.admitted or not self.closed_import
                or self.suspended or self.effect_seen):
            return False
        name = self.wasm_export
        if name in (_FIRST_STORAGE_VALIDATION_EXPORT,
                    'actql_publication_commit_export_prepare_sdk_read_delivery_storage',
                    _TERMINAL_STORAGE_EXPORT):
            reader = self.delivery_reader()
            baseline = reader._delivery_read_baseline
            if baseline is not None and baseline(name) is not None:
                return True
            prewrite = reader._projected_prewrite
            return name != _FIRST_STORAGE_VALIDATION_EXPORT and prewrite is not None and prewrite()
        if name in ('actql_publication_commit_export_validate_sealed_reader_facts',
                    'actql_publication_commit_export_acquire_reader_evidence',
                    'actql_submission_advance_saved_read', 'actql_payload_record_validate',
                    'actql_payload_names_produce', 'actql_payload_names_validate'):
            # These exports also serve writer preparation. Only the original
            # write-free Store reader can cover the entire Saved read phase.
            return self.reader.accepts_readonly_body_batch
        return name in (
            'actql_publication_commit_export_prepare_sdk_payload_selection',
            'actql_publication_commit_export_prepare_sdk_saved_payload',
            'actql_publication_commit_export_bind_sdk_payload_record',
            _SAVED_READER_FACTS_EXPORT,
            'actql_publication_commit_export_prepare_sdk_payload_input',
            'actql_publication_commit_export_produce_sdk_payload_chunk',
            'actql_publication_commit_export_observe_sdk_terminal',
        )

    def _guard_originals(self) -> None:
        try:
            self._guard_sql()
            binding, core = self.binding, self.core
            if (core._host_cleanup_depth or core._host_fuel_phase != 'operation'
                    or core._host_operation_id != self.operation
                    or getattr(core, '_platform_vm_original', None) is not self.platform
                    or core._host_current_binding is not binding
                    or binding._original is not binding or binding._closing or not binding._active
                    or binding._current is not self.current or binding._input is not self.input
                    or binding._observed_reader is not self.reader or binding._frame_epoch is not self.epoch):
                raise ValueError('Original closed Local invocation changed or retired')
            self._guard_publisher()
            core._owned_output(self.current, 'current')
            core._owned_input(self.input)
            callbacks = core._journal_callbacks(self.current.ticket)
            if (callbacks is None or callbacks.reader is not self.reader
                    or callbacks.current is not binding._current_observer):
                raise ValueError('Original closed Local current callback changed')
            if callbacks.failure is not None:
                raise callbacks.failure
        except BaseException as error:
            raise self._fail(error)

    def _guard_publisher(self) -> None:
        publisher = self.publisher
        if publisher is None:
            return
        publisher._require_live()
        if publisher.binding is not self.binding:
            raise ValueError('Foreign original closed Local publisher')

    def _select_publisher(self, publisher: _OriginalPublisherPort) -> bool:
        if self.disabled:
            return False
        self._guard_publisher()
        publisher._require_live()
        if (publisher.binding is not self.binding
                or (self.publisher is not None and self.publisher is not publisher)):
            return False
        self.publisher = publisher
        return True

    def _publisher_result(self, result: Any) -> None:
        # Unknown transport cannot be swallowed and turned into authorization.
        if type(result) is not int or result not in (0, -1):
            raise ValueError('Original closed Local publisher transport failed')
        self._guard_publisher()

    def check(self, *, physical: bool = False) -> None:
        try:
            if self.checking_physical:
                raise ValueError('Reentrant closed Local physical observation')
            self._guard_originals()
            self.checking_physical = physical
            observe = self.reader._invocation_check
            if observe is None:
                raise ValueError('Original closed Local reader port is unavailable')
            observe(self.reader, self.binding._current_observer, self)
            if physical:
                # The physical boundary checks the original installation and files.
                self.binding._physical_current()
                observe(self.reader, self.binding._current_observer, self)
        except BaseException as error:
            raise self._fail(error)
        finally:
            self.checking_physical = False

    def enter(self) -> None:
        # Admission is lazy: pure scalar/progress exports need no new graph
        # walk. Unsupported customization before the first observation keeps
        # the complete legacy path; an admitted span never falls back.
        if self.disabled or not self.connection._closed_eligible():
            self.disabled = True
            return
        if self.connection._closed_invocation is not None:
            raise ValueError('Original SQLite invocation already borrowed')
        candidate = self.reader._invocation_candidate
        if candidate is None or not candidate(self.reader, self.binding._current_observer, self):
            self.disabled = True
            return
        self.connection._closed_invocation = self
        self.admitted = True
        self.check(physical=True)

    def interrupt(self, callback: Callable[..., Any], *args: Any) -> Any:
        try:
            if self.failure is not None:
                raise self.failure
            if self.saved_read_phase:
                raise ValueError('Original closed Saved read encountered a physical effect')
            if self.installed_read_phase:
                raise ValueError('Original installed Read encountered a physical effect')
            self.effect_seen = True
            if self.admitted:
                self.check(physical=True)
            self.suspended = True
            result = callback(*args)
            if self.admitted:
                self.check(physical=True)
            elif self.failure is not None:
                raise self.failure
            self.suspended = False
            return result
        except BaseException as error:
            raise self._fail(error)

    def leave(self) -> None:
        self.suspended = True
        self.active = False
        self.saved_read_phase = False
        self.installed_read_phase = False
        self.closed_import = False
        self.wasm_export = None
        self.publisher = None
        if self.connection._closed_invocation is self:
            self.connection._closed_invocation = None


class LocalHostBindingCleanupPending(RuntimeError):
    def __init__(self, binding: 'OriginalHostBinding') -> None:
        super().__init__('Original Local Host binding cleanup is pending')
        self.cleanup_binding = binding


def _body(raw: bytes) -> bytes:
    """Unwrap Core's closed transport; do not encode/hash an original contract."""
    def pairs(items: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in items:
            if key in result:
                raise ValueError('Duplicate original Core metadata field')
            result[key] = value
        return result
    if type(raw) is not bytes or len(raw) > 65536:
        raise ValueError('Original Core metadata exceeds its reserved transfer')
    result = json.loads(raw, object_pairs_hook=pairs)
    if (type(result) is not dict or set(result) != {'body', 'cid'}
            or type(result['body']) is not str or type(result['cid']) is not str
            or len(result['cid']) != 71 or not result['cid'].startswith('sha256:')
            or any(character not in '0123456789abcdef' for character in result['cid'][7:])):
        raise ValueError('Invalid original Core metadata transport')
    body = result['body'].encode('utf-8')
    if len(body) > 8192:
        raise ValueError('Original Core custody exceeds its record bound')
    return body


class OriginalHostBinding:
    """Supply original physical facts under Core -> File -> Store locking.

    Only the trusted installed assembly constructs this from Core-issued
    initialization/configuration/journal/selection projections and the original
    pinned files. Those projections must use the same physical observations and
    source bytes; arbitrary public SDK data cannot install this supplier. It
    checks exact raw persisted bytes, original epoch custody and complete saved
    settings membership. Common still verifies actual singleton adoption,
    admits Account, derives scope and evaluates each operation independently.

    This owns transfer/current/workspace loans, never a Run/Recovery state.
    It performs no initialization, adoption, COMMIT, repair, dispatch, retry or
    permission decision. The caller separately accounts/pins the source files
    and retains its existing exclusive root and same Store throughout.
    """

    def __init__(self, core: LocalCore, source: LocalHostFiles, state: LocalHostFiles,
                 account: _HostFile, staged_account: _HostFile,
                 initialization: _HostFile, configuration: _HostFile,
                 journal: _HostFile, selected: tuple[_HostFile, ...],
                 expected: tuple[_Output, _Output, _Output, _Output],
                 epoch: LocalSubmissionAuthority, *, publication: LocalByteStore,
                 parent_root: LocalFileRoot, results_root: LocalFileRoot, principal: str,
                 connection: str) -> None:
        if (type(core) is not LocalCore or type(source) is not LocalHostFiles
                or type(state) is not LocalHostFiles or source._store is not state._store
                or type(epoch) is not LocalSubmissionAuthority or epoch._store is not state._store
                or type(publication) is not LocalByteStore or publication is state._store
                or type(parent_root) is not LocalFileRoot or parent_root._identity is None
                or type(results_root) is not LocalFileRoot or results_root._identity is None
                or type(selected) is not tuple or len(selected) > 11
                or len(selected) > 8 and (len(selected) != 11 or not
                    {'host.json', 'effect-host-attestation.json', 'effect-reviewer.json'} <= {item.name for item in selected})
                or type(expected) is not tuple or len(expected) != 4
                or type(principal) is not str or type(connection) is not str
                or not 0 < len(principal.encode('utf-8')) <= 512
                or not 0 < len(connection.encode('utf-8')) <= 512):
            raise ValueError('Invalid original Local Host supplier')
        self._original = self
        self._core = core
        self._source = source
        self._state = state
        self._store = state._store
        self._publication = publication
        self._read_connections = (self._store._connection, publication._connection)
        self._epoch = epoch
        self._expected = expected
        self._account = account
        self._staged_account = staged_account
        self._initialization = initialization
        self._configuration = configuration
        self._journal = journal
        self._selected = selected
        self._workspace: _Workspace | None = None
        self._input: _Input | None = None
        self._current: _Output | None = None
        self._uncertain_ticket: int | None = None
        self._active = False
        self._frame_epoch: ByteFence | None = None
        self._bound_operation: tuple[int, _Output, _Input] | None = None
        self._observed_reader: _NamespaceReader | None = None
        self._returned_stamped_reader = 0
        self._returned_publication_reader = 0
        self._closing = False
        self._fences: tuple[ByteFence, ...] = ()
        try:
            with core._lock, source._root._lock, state._root._lock:
                self._physical_current()
                if (tuple(value.name for value in selected)
                        != tuple(sorted(set(value.name for value in selected)))
                        or any(value.name == account.name for value in selected)):
                    raise ValueError('Invalid original Local selected file membership')
                for value in expected:
                    core._owned_output(value, 'original')
                # Bound the four simultaneous decoded metadata transports and
                # the current input encoder before making either copy. Source
                # pins and their original Core output loans remain separate.
                allowance = 16 * (4 * 65536 + len(account.body) + len(journal.body)) + 8192
                self._workspace = self._reserve(lambda: core.reserve_workspace(
                    allowance, stopped=lambda: not self._active, cleanup=lambda: True))
                bodies = tuple(_body(core.read_original_metadata(value)) for value in expected)
                for actual, wanted in zip((initialization, configuration, journal), bodies[:3]):
                    if state.original_bytes(actual) != wanted:
                        raise ValueError('Original Local saved custody does not match Core material')
                if source.original_bytes(account) != state.original_bytes(staged_account):
                    raise ValueError('Original Local staged Account changed')
                manifest = bodies[3]
                self._fences = tuple(ByteFence(LocalByteStore.namespaced_key(namespace, key), 0, body)
                    for namespace, key, body in (
                        ('client_local_adoption', 'adoption', state.original_bytes(journal)),
                        ('client_local_settings', 'manifest', manifest),
                        *((('client_local_settings', 'file:' + value.name,
                            source.original_bytes(value)) for value in selected)),
                    ))
                root, results = parent_root._identity, results_root._identity
                assert root is not None and results is not None
                fields = (source.original_bytes(account), state.original_bytes(journal),
                          principal.encode('utf-8'), connection.encode('utf-8'))
                # Existing initialization/settings handles and the actual
                # installation and DB identities precede exact original bytes.
                wire = _HOST_CURRENT_HEADER.pack(expected[0].handle, expected[3].handle, *map(len, fields),
                            *self._store.observe_generation(), root.device, root.inode,
                            results.device, results.inode, *publication.observe_generation()) + b''.join(fields)
                self._input = self._reserve(lambda: core.reserve_input(
                    wire, cleanup=lambda: True, stopped=lambda _: True))
                assert self._input is not None
                original_input = self._input
                for start in range(0, len(wire), 16384):
                    core.fill_input(original_input, start, min(16384, len(wire) - start))
                self._current_observer = self.current
                self._current = self._reserve(lambda: core.reserve_host_current(
                    original_input, store=self._store, publication=self._publication,
                    current=self._current_observer, cleanup=lambda: not self._active))
                self._physical_current()
        except BaseException as failure:
            # Keep the exact returned loans and original Core reachable even
            # when reserve traps before returning a scalar handle.
            raise LocalHostBindingCleanupPending(self) from failure

    def _reserve(self, acquire: Callable[[], _T]) -> _T:
        ticket = self._core._next_ticket
        self._uncertain_ticket = ticket
        try:
            result = acquire()
        except BaseException:
            if ticket not in self._core._inputs and ticket not in self._core._released:
                self._uncertain_ticket = None
            raise
        self._uncertain_ticket = None
        return result

    def _nominal(self) -> None:
        if self._original is not self:
            raise ValueError('Copied original Local Host supplier')

    def _physical_files_current(self) -> None:
        self._nominal()
        if self._closing:
            raise ValueError('Original Local Host supplier is closing')
        if self._current is not None:
            if self._input is None:
                raise ValueError('Original Local current input is unavailable')
            self._core._owned_output(self._current, 'current')
            self._core._owned_input(self._input)
        source_values = (self._account, *self._selected)
        state_values = (self._staged_account, self._initialization,
                        self._configuration, self._journal)
        installation = self._source._installation
        if (installation is not None and installation is self._state._installation
                and self._source._observe_roots is None and self._state._observe_roots is None):
            installation._require_current_host_files(
                self._source, source_values, self._state, state_values)
        else:
            # Arbitrary observers retain their original calls and ordering,
            # even when both pins happen to hold the same callable.
            self._source.require_current_originals(source_values)
            self._state.require_current_originals(state_values)
        for projection in self._expected:
            self._core._owned_output(projection, 'original')

    def _physical_current(self) -> None:
        self._physical_files_current()
        if self._active:
            if self._frame_epoch is None:
                raise ValueError('Original Local epoch snapshot is unavailable')
            # The existing reader fences this exact physical row inside its
            # transaction. Do not open a second read or rewind/advance a clock.
        else:
            self._epoch.observe_custody()

    def _adoption_inventory(self, reader: _NamespaceReader) -> None:
        """Fence the complete original singleton in EACH actual SQL reader.

        This is physical original-byte correspondence, not adoption or Allow.
        A known-row fence alone cannot certify absence of another member after
        a different transaction. Core retains all original semantic decisions.
        """
        inventory = reader.check_inventory
        if inventory is not None:
            inventory(reader, 'client_local_adoption', (('adoption', self._fences[0].payload),),
                      self._current_observer)
            return
        query = reader.query_current
        if query is None:
            raise ValueError('Original Local owned inventory query is unavailable')
        found: tuple[str, StoredBytes] | None = query(
            reader, 0, 'client_local_adoption', '', self._current_observer)
        if (found is None or found[0] != 'adoption' or found[1].generation != 0
                or found[1].payload != self._fences[0].payload):
            raise LocalStorageError('Original Local adoption singleton changed')
        if query(reader, 0, 'client_local_adoption', 'adoption',
                 self._current_observer) is not None:
            raise LocalStorageError('Original Local adoption singleton is incomplete')

    def _require_observation_frame(self, core: LocalCore, current: _Output,
                                   reader: _NamespaceReader | None) -> None:
        """Require this original receiver's completely fenced live reader.

        No caller flag, equal tuple or operation number supplies this witness.
        It owns no transaction and cannot survive the enclosing callback.
        """
        self._nominal()
        if (core is not self._core or current is not self._current
                or reader is None or reader is not self._observed_reader
                or not self._active or self._frame_epoch is None or self._closing):
            raise ValueError('Foreign or retired original current observation frame')
        core._owned_output(current, 'current')
        if self._input is None:
            raise ValueError('Original current observation input is unavailable')
        core._owned_input(self._input)
        reader.check_fences(reader, (*self._fences, self._frame_epoch))

    def _authenticate_submitted_name(self, current: _Output, preimage: bytes) -> bytes:
        reader = self._observed_reader
        self._require_observation_frame(self._core, current, reader)
        fence = self._frame_epoch
        assert fence is not None
        authenticator = self._epoch._authenticate_name(fence, preimage)
        self._require_observation_frame(self._core, current, reader)
        return authenticator

    def _derive_mock_review_key(self, current: _Output, output: _Output, preimage: bytes) -> bytes:
        """Authenticate the Core-produced coordinates in the same adopted Store read."""
        reader = self._observed_reader
        self._require_observation_frame(self._core, current, reader)
        family = ('saved_mock_review_key' if output.family == 'saved_mock_review_key'
                  else 'original_mock_review_key')
        self._core._owned_output(output, family)
        fence = self._frame_epoch
        if fence is None or type(preimage) is not bytes or not 0 < len(preimage) <= 8192:
            raise ValueError('Original Mock Review key coordinates are unavailable')
        result = self._epoch._model_evidence_key(fence, preimage)
        self._require_observation_frame(self._core, current, reader)
        return result

    def _with_model_evidence_key(self, current: _Output, adoption_cid: str,
                                 store_cid: str, consume: Callable[[bytes], _T]) -> _T:
        """Borrow this adopted Store's physical Model Raw key inside its reader."""
        reader = self._observed_reader
        self._require_observation_frame(self._core, current, reader)
        fence = self._frame_epoch
        assert fence is not None
        store = next((member for member in self._selected if member.name == 'store.json'), None)
        if (store is None or adoption_cid != 'sha256:' + hashlib.sha256(self._fences[0].payload).hexdigest()
                or store_cid != 'sha256:' + hashlib.sha256(store.body).hexdigest()):
            raise ValueError('Foreign original Model evidence key binding')
        preimage = (b'actql-python-local-model-evidence-key/0.1\0'
                    + adoption_cid.encode('ascii') + b'\0' + store_cid.encode('ascii'))
        result = consume(self._epoch._model_evidence_key(fence, preimage))
        self._require_observation_frame(self._core, current, reader)
        return result

    def _original_effect_host_key_generation(self, current: _Output, reader: _NamespaceReader) -> bytes:
        from ._local_effect_key_original import _bound_host_key_generation
        from ._local_submission import _EFFECT_KEY_ROW, _EFFECT_KEY_TABLE

        self._require_observation_frame(self._core, current, reader)
        role = next((held for held in self._selected if held.name == 'effect-host-attestation.json'), None)
        fence = self._frame_epoch
        if role is None or fence is None:
            raise ValueError('Original Local Host attestation is unavailable')
        seen: list[bytes] = []

        def verify(row: tuple[str, StoredBytes] | None) -> None:
            if row is None or row[0] != _EFFECT_KEY_ROW or row[1].generation != 0:
                raise ValueError('Original Local Host attestation was not provisioned')
            body = self._epoch._authenticate_effect_host_key(fence, row[1].payload)
            seen.append(_bound_host_key_generation(body, self._fences[0].payload,
                                                   self._source.original_bytes(role)))

        reader.read(_EFFECT_KEY_TABLE, _EFFECT_KEY_ROW, verify)
        self._require_observation_frame(self._core, current, reader)
        original, = seen
        return original

    def _settings_inventory_members(self) -> dict[str, bytes]:
        # This is the same bounded raw membership fence as Native's retained
        # settings port, not a scope or authorization decision. Core-issued
        # originals supply every expected name/body; nothing is discovered.
        # Use the literal original logical names, including colons in file keys.
        return {'manifest': self._fences[1].payload} | {
            'file:' + value.name: value.body for value in self._selected}

    def _installation_inventory(self, reader: _NamespaceReader, *, settings_first: bool) -> None:
        from ._local_installation import OriginalLocalInstallation

        installation = self._source._installation
        inventory = reader.check_installation_inventory
        if (inventory is not None and type(installation) is OriginalLocalInstallation
                and installation is self._state._installation
                and self._source._observe_roots is None and self._state._observe_roots is None):
            expected = self._settings_inventory_members()
            if len(expected) <= 9 and inventory(reader, self._fences[0].payload,
                    tuple(sorted(expected.items())), self._current_observer, settings_first):
                return
        if settings_first:
            self._settings_inventory(reader)
            self._adoption_inventory(reader)
        else:
            self._adoption_inventory(reader)
            self._settings_inventory(reader)

    def _settings_inventory(self, reader: _NamespaceReader) -> None:
        expected = self._settings_inventory_members()
        inventory = reader.check_inventory
        # The ordinary closed batch accepts nine rows. An explicit approval
        # installation borrows the same current scan for its selected inventory.
        if inventory is not None and len(expected) <= 9:
            inventory(reader, 'client_local_settings', tuple(sorted(expected.items())),
                      self._current_observer)
            return
        query = reader.query_current
        if query is None:
            raise ValueError('Original Local owned inventory query is unavailable')
        cursor = ''
        for _ in range(len(expected)):
            found = query(reader, 0, 'client_local_settings', cursor,
                          self._current_observer)
            if (found is None or found[0] not in expected
                    or found[1].payload != expected[found[0]] or found[1].generation != 0):
                raise LocalStorageError('Original Local settings inventory changed')
            cursor = found[0]
        if query(reader, 0, 'client_local_settings', cursor,
                 self._current_observer) is not None:
            raise LocalStorageError('Original Local settings inventory is incomplete')

    def _reuse_installation_read(self, sample: _SQLiteReadObservation, *,
                                 closed_read: bool, epoch_pinned: bool) -> _ContextManager[int]:
        if self._current is None or self._input is None:
            raise ValueError('Original Local installation input is unavailable')
        return self._core.reuse_host_installation_read(
            self, self._current, self._input, self._fences[0].payload, sample, self._returned_stamped_reader,
            closed_read=closed_read, epoch_pinned=epoch_pinned)

    def inspect(self, consume: Callable[[_Output], object], *,
                _sample_stamp: bool = False, _closed_read: bool = False,
                _lend_journal_facts: bool = False,
                _retain_task_points: bool = False,
                _effect_points: tuple[ByteFence, ...] = ()) -> None:
        """Run protected Core work only within the same original read snapshot.

        The consumer must not begin a write transaction on this connection.
        Original pending-write confirmation uses its existing separate caller.
        No current reader, grant or successful result is returned as a token.
        """
        store = self._store
        connection = store._connection
        epoch_in_read = (store._ordinary and type(connection) is _TrackedSQLiteConnection
                         and connection._closed_eligible())
        with self.fenced(_epoch_in_read=epoch_in_read) as fences:
            completed = 0

            def borrow_epoch(row: StoredBytes | None) -> ByteFence:
                self._frame_epoch = self._epoch._custody_fence_from_read(row)
                return self._frame_epoch

            def lend_epoch() -> ByteFence | None:
                self._frame_epoch = self._epoch._lend_custody_fence(store)
                return self._frame_epoch

            def receive_serial(serial: int) -> None:
                nonlocal completed
                completed = serial

            reuse_installation = None
            if _sample_stamp and (_closed_read or _lend_journal_facts) and self._returned_stamped_reader > 0:
                reuse_installation = lambda sample: self._reuse_installation_read(
                    sample, closed_read=_closed_read, epoch_pinned=epoch_in_read)

            try:
                self._store.inspect_namespaces(
                    (*fences, *_effect_points), inspect=lambda reader: self.inspect_reader(
                        reader, consume, _stamped_return=receive_serial if _sample_stamp else None,
                        _closed_read=_closed_read, _lend_journal_facts=_lend_journal_facts),
                    current=self._current_observer, _sample_stamp=_sample_stamp,
                    _read_fence=(_SUBMISSION_EPOCH_KEY, borrow_epoch, lend_epoch) if epoch_in_read else None,
                    _installation_read=reuse_installation, _retain_task_points=_retain_task_points,
                    _effect_points=_effect_points)
            except BaseException:
                self._returned_stamped_reader = 0
                raise
            if _sample_stamp:
                # The Store has confirmed physical Read termination after the
                # current frame and its reader were returned.
                self._returned_stamped_reader = completed

    def with_publication_store(
            self, operation: Callable[[_Output, _PublicationInspection], _T],
            *, effect_points: tuple[ByteFence, ...] = (),
            _sample_stamp: bool = False, _closed_read: bool = False,
            _lend_journal_facts: bool = False, _retain_task_points: bool = False) -> _T:
        """Run one synchronous original Store operation inside the Journal Read."""
        result: list[_T] = []

        def entered(current: _Output) -> None:
            def inspect(reader: _NamespaceReader, consume: Callable[[], object]) -> None:
                with self._core.host_publication_frame(current, reader):
                    consume()

            result.append(operation(current, inspect))

        self.inspect(entered, _effect_points=effect_points,
                     _sample_stamp=_sample_stamp, _closed_read=_closed_read,
                     _lend_journal_facts=_lend_journal_facts, _retain_task_points=_retain_task_points)
        return result[0]

    def with_publication_write(
            self, operation: Callable[[_Output, _PublicationInspection], tuple[int, ...] | None],
            *, effect_points: tuple[ByteFence, ...] = (),
            _lend_journal_facts: bool = False) -> tuple[int, ...] | None:
        """Retain a confirmed Publication CAS if the enclosing Journal Read fails to return."""
        committed: tuple[int, ...] | None = None

        def write(current: _Output, inspect: _PublicationInspection) -> tuple[int, ...] | None:
            nonlocal committed
            committed = operation(current, inspect)
            return committed

        lend_facts = _lend_journal_facts and self._store._ordinary
        try:
            return self.with_publication_store(
                write, effect_points=effect_points, _sample_stamp=lend_facts, _lend_journal_facts=lend_facts)
        except BaseException as cause:
            if committed is None:
                raise
            # Publication returned its generations before the independent
            # Journal postcheck or Read return failed. No result escapes.
            raise _LocalStorageCommitUnknown(
                self._publication, commit_confirmed=True, cleanup_error=cause) from cause

    def inspect_publication_in_current(
            self, current: _Output, consume: Callable[[_Output, _NamespaceReader], object],
            *, publication_fences: tuple[ByteFence, ...] = (),
            returned: int | None = None) -> int:
        """Borrow a Publication Read while the caller's Journal scope is live."""
        completed = 0
        def inspect(reader: _NamespaceReader) -> None:
            nonlocal completed
            with self._core.host_publication_frame(current, reader, returned=returned) as serial:
                consume(current, reader)
                if serial is not None:
                    completed = serial

        self._publication.inspect_namespaces(
            publication_fences, inspect=inspect, current=self._current_observer,
            _sample_stamp=returned is not None)
        return completed

    def inspect_publication(self, consume: Callable[[_Output, _NamespaceReader], object], *,
                            _sample_stamp: bool = False, _closed_read: bool = False) -> None:
        """Lend separately owned synchronous Journal and Publication Reads."""
        previous = self._returned_publication_reader
        self._returned_publication_reader = 0
        completed = 0

        def inspect(current: _Output) -> None:
            nonlocal completed
            entered = getattr(self._core, '_installed_read_frame', None)
            returned = previous if _closed_read and entered is not None else None
            completed = self.inspect_publication_in_current(current, consume, returned=returned)

        # The return callback may retire resources. Only lend Journal
        # data facts in that case, preserving the Publication fences.
        self.inspect(inspect, _sample_stamp=_sample_stamp, _closed_read=_closed_read,
                     _lend_journal_facts=_sample_stamp and not _closed_read)
        self._returned_publication_reader = completed

    def inspect_publication_observation(self, consume: Callable[[_Output], object], *,
                                       journal_reader: _NamespaceReader | None = None) -> None:
        """Observe the original Publication under a fresh mark and the current Journal."""
        def observe(current: _Output) -> None:
            self.inspect_publication_in_current(
                current, lambda current, _: consume(current), returned=0)

        if journal_reader is None:
            self.inspect(observe)
        else:
            self.inspect_reader(journal_reader, observe)

    @contextmanager
    def fenced(self, *, _epoch_in_read: bool = False) -> Iterator[tuple[ByteFence, ...]]:
        """Borrow original physical fences for the existing Store operation.

        The trusted assembly passes every returned fence to the same Store's
        existing inspected read/CAS port, and inspect_reader as its inspector.
        This starts no transaction and decides no action or retry. An attempted
        COMMIT failure remains the Store's original Unknown; this scope only
        releases its transient frame, never the original operation or loans.
        """
        with self._core._lock, self._source._root._lock, self._state._root._lock:
            self._nominal()
            if self._active or self._current is None or self._closing:
                raise ValueError('Original Local Host snapshot is unavailable')
            self._physical_files_current()
            self._frame_epoch = None if _epoch_in_read else self._epoch.custody_fence()
            self._active = True
            try:
                yield self._fences if self._frame_epoch is None else (*self._fences, self._frame_epoch)
            finally:
                self._active = False
                self._frame_epoch = None

    def current(self) -> None:
        """Physical current callback inside the original fenced Store operation.

        It is neither Account Allow nor publication authorization. Common still
        rechecks current material at each protected stage; saved-row adoption and
        return_committed occur in their own fresh original read snapshot.
        """
        with self._core._lock:
            span = getattr(self._core, '_invocation_observation', None)
            try:
                self._nominal()
                if not self._active:
                    raise ValueError('Original Local Host physical frame is unavailable')
                if type(span) is _InvocationObservation and span.binding is self:
                    if not span.suspended:
                        if not span.admitted:
                            span.enter()
                        if span.admitted:
                            span.check()
                        else:
                            self._physical_current()
                    else:
                        self._physical_current()
                else:
                    self._physical_current()
            except BaseException as error:
                if type(span) is _InvocationObservation and span.binding is self:
                    raise span._fail(error)
                raise

    def _new_invocation_observation(self, export_name: str) -> _InvocationObservation | None:
        from ._local_installation import OriginalLocalInstallation
        core, reader, installation = self._core, self._observed_reader, self._source._installation
        connection = self._store._connection
        # Unsupported suppliers take the full legacy path. Once admitted, an
        # actual refusal is latched and can never select that fallback.
        if (not getattr(core, '_ordinary_host', False) or core._host_fuel_phase != 'operation'
                or getattr(core, '_host_cleanup_depth', 0) or core._closing
                or getattr(core, '_physical_holding', None) is not None
                or getattr(core, '_physical_child_control', None) is not None
                or getattr(core, '_physical_vm_observation', None) is not None
                or type(installation) is not OriginalLocalInstallation
                or installation is not self._state._installation
                or self._source._observe_roots is not None or self._state._observe_roots is not None
                or reader is None or reader._invocation_check is None
                or (reader._projected_prewrite is not None and not reader._projected_prewrite()
                    and (reader._delivery_read_baseline is None
                         or reader._delivery_read_baseline(export_name) is None))
                or reader._invocation_candidate is None
                or type(connection) is not _TrackedSQLiteConnection
                or not connection._closed_eligible()):
            return None
        return _InvocationObservation(self, reader, connection)

    def inspect_reader(self, reader: _NamespaceReader, consume: Callable[[_Output], object], *,
                       _stamped_return: Callable[[int], None] | None = None,
                       _closed_read: bool = False, _lend_journal_facts: bool = False) -> None:
        """Use the same actual read/write transaction's borrowed namespace reader.

        This method cannot issue a write or acknowledge its success. The existing
        Store retains transaction/COMMIT/cleanup responsibility, and Core reads
        original inventory/admission/commit materials through this same reader.
        """
        if self._observed_reader is not None:
            raise ValueError('Original current observation reader is already borrowed')
        prior = self._bound_operation
        self._bound_operation = None
        self._nominal()
        if (not self._active or self._current is None or self._frame_epoch is None
                or self._input is None
                or type(reader) is not _NamespaceReader or reader.owner is not self._store
                or not callable(consume)):
            raise ValueError('Original Local Host transaction reader is unavailable')
        self._core._owned_output(self._current, 'current')
        self._core._owned_input(self._input)
        self._physical_current()
        required = (*self._fences, self._frame_epoch)
        reader.check_fences(reader, required)
        self._installation_inventory(reader, settings_first=False)
        operation = getattr(self._core, '_host_operation_id', 0)
        normal = (getattr(self._core, '_ordinary_host', False)
                  and self._core._host_fuel_phase == 'operation'
                  and getattr(self._core, '_host_cleanup_depth', 0) == 0
                  and not self._core._closing
                  and self._core._host_operation_is_current(operation))
        same = (normal and prior is not None and prior[0] == operation
                and prior[1] is self._current and prior[2] is self._input)
        self._observed_reader = reader
        try:
            with self._core.host_current_frame(self._current, reader) as serial:
                # The exact checked installation stays with this one physical reader.
                # A closed Read can additionally lend its first-sampled mark.
                with self._core.host_installed_read(
                    self._current, reader, serial, self._returned_stamped_reader,
                    installation=(self._input, self._fences[0].payload),
                    closed_read=_closed_read, lend_facts=_lend_journal_facts,
                ) as read_is_closed:
                    if not same:
                        self._core.bind_host_current(self._current)
                    consume(self._current)
                    self._physical_current()
                    if not same:
                        self._core.validate_host_current(self._current)
                    if normal and self._core._host_operation_id != operation:
                        raise ValueError('Original Host operation changed during current binding')
            # The unchanged physical transaction returned the exact inventory
            # admitted at entry. Other suppliers still make the final observation.
            if not read_is_closed:
                self._installation_inventory(reader, settings_first=True)
            reader.check_fences(reader, required)
        finally:
            self._observed_reader = None
        if normal:
            self._bound_operation = (operation, self._current, self._input)
        if _stamped_return is not None and reader.read_stamp is not None:
            _stamped_return(serial)

    def close(self) -> bool:
        """Release these loans only; preserve saved files, Store and original Run."""
        with self._core._lock:
            self._nominal()
            self._closing = True
            self._bound_operation = None
            self._returned_stamped_reader = 0
            self._returned_publication_reader = 0
            if self._active:
                return False
            if self._core._closed:
                # Only actual original instance retirement resolves a reserve
                # that trapped without returning a handle. Never repeat it.
                self._current = None
                self._input = None
                self._workspace = None
                self._uncertain_ticket = None
                return True
            if self._uncertain_ticket is not None:
                return False
            if self._current is not None:
                if not self._core.close_host_current(self._current):
                    return False
                self._current = None
            if self._input is not None:
                if not self._core.close_input(self._input):
                    return False
                self._input = None
            if self._workspace is not None:
                if not self._core.close_workspace(self._workspace):
                    return False
                self._workspace = None
            return True
