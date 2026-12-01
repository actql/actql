"""Physical opaque-byte persistence; Core owns every Run meaning and decision."""
from collections.abc import Callable, Iterator as _Iterator
from contextlib import AbstractContextManager as _ContextManager
from contextlib import contextmanager as _contextmanager, nullcontext as _nullcontext
from dataclasses import dataclass
from hashlib import sha256
import os
from pathlib import Path
import sqlite3
import stat
from struct import unpack_from as _unpack_from
from threading import RLock, get_ident
from typing import TYPE_CHECKING, Literal as _Literal, Protocol as _Protocol, cast as _cast

if TYPE_CHECKING:
    from ._local_host_binding import _InvocationObservation

from . import _local_sqlite_format_generated as _sqlite_format
from ._local_files import LocalFileRoot, _PayloadFile
from ._local_storage_admission import _CatalogInspection, inspect_retained_catalog
from ._local_storage_physical import (
    _PhysicalByteDatabase, _SQLiteByteDatabase, _TrackedSQLiteConnection,
    _PhysicalCapacityCollision, _PhysicalCapacityExceeded,
    _PhysicalPrimaryKeyConflict, _PhysicalRunDefinitionConflict, _PhysicalWriteConflict, _RUN_DEFINITION_PREFIX,
    _MODEL_CALL_JOURNAL, _SQLITE_STATEMENT_CACHE, _TARGET_READ_KEYS, _TARGET_READ_KEY_BYTES,
    _InventoryIssue, _OrderedInventory, _METADATA_FENCE_KEYS, _PUBLICATION_FENCE_BATCH,
    _STAGED_DELIVERY_BODY_BUNDLE_KEYS, _EXACT_INVENTORY_MEMBERS,
    _PHYSICAL_BODY_CONTROL, _PHYSICAL_BODY_SLOT, _PHYSICAL_BODY_UNFUNDED_REPLY,
    _PhysicalBodyWindowUnfunded, _encode_physical_body_batch)




@dataclass(frozen=True)
class StoredBytes:
    # A physical CAS generation, never a Run or control revision.
    generation: int
    payload: bytes


_MODEL_RAW_JOURNAL = 'client_model_raw_responses'


def _physical_publication_index_pointer(body: bytes) -> bool:
    return (len(body) == 71 and body.startswith(b'sha256:')
            and all(byte in b'0123456789abcdef' for byte in body[7:]))


_NamespaceConsumer = Callable[[tuple[str, StoredBytes] | None], object]


@dataclass(frozen=True, slots=True)
class _PublicationRows:
    point: Callable[[str, Callable[[StoredBytes | None], object]], None]
    dependencies: Callable[[tuple[str, str],
                            Callable[[tuple[StoredBytes | None, StoredBytes | None]], object]], None]

    def __call__(self, key: str, consume: Callable[[StoredBytes | None], object]) -> None:
        self.point(key, consume)


_InventoryMembers = tuple[tuple[str, bytes], ...]


@dataclass(frozen=True, slots=True)
class _NamespaceMetadataObservation:
    matches: Callable[[bool], bool]
    installation_matches: Callable[[bytes, _InventoryMembers], bool] | None = None
    adoption_matches: Callable[[bytes], bool] | None = None


_BodyTarget = tuple[str, str, int]
_BODY_BUNDLE_MAX = 512 * 1024
# Raw SQLite rows, packed response, and Wasmtime's synchronous copy coexist.
_BODY_BUNDLE_WORKSPACE = 3 * _BODY_BUNDLE_MAX + 16384
# At most two 64 KiB rows and two bounded digest keys, plus transfer headers.
_SAVED_PAYLOAD_DESCRIPTOR_BODY_WORKSPACE = 3 * (2 * 65536 + 640) + 16384
_BODY_MISSING, _BODY_PRESENT, _BODY_MALFORMED, _BODY_OVERSIZED = range(4)
_SQLiteSnapshot = tuple[sqlite3.Connection, int, int, tuple[int, int] | None]
_SQLiteReadStamp = tuple[int, int, int]  # device, inode, raw SQLite data_version
_SQLiteReadObservation = tuple[_SQLiteSnapshot, _SQLiteReadStamp, int]
_InstallationRead = Callable[[_SQLiteReadObservation], _ContextManager[int]]
_SQLiteWriteStep = _Literal['commit', 'rollback']
_ClosedReadBaseline = tuple[_SQLiteSnapshot, int]
_SAVED_READER_FACTS_EXPORT = 'actql_publication_commit_export_validate_saved_reader_facts'
_TERMINAL_STORAGE_EXPORT = 'actql_publication_commit_export_produce_sdk_terminal_storage'
_FIRST_STORAGE_PREPARE_EXPORT = 'actql_publication_commit_export_prepare_sdk_read_delivery_storage'
_FIRST_STORAGE_VALIDATION_EXPORT = 'actql_publication_commit_export_validate_sdk_read_delivery_storage'

# Physical ordered-row read modes selected by the guest.
_BODY_READ_EXACT = 0
_BODY_READ_LOOKUP = 1
_BODY_READ_PREWRITE = 2
_BODY_READ_STAGED = 3
_BODY_READ_PREPAID = 4
_DELIVERY_RUN_CONTROL_EXPORTS = (
    _FIRST_STORAGE_PREPARE_EXPORT,
    _FIRST_STORAGE_VALIDATION_EXPORT, _TERMINAL_STORAGE_EXPORT, _SAVED_READER_FACTS_EXPORT,
)
# Three Task body chunks and the terminal absence slot. Allow one physical
# row during cache population alongside the retained originals and controls.
_TASK_POINT_MAX_BYTES = 131072
_TASK_POINT_READ_WORKSPACE = 4 * _TASK_POINT_MAX_BYTES + 4096

_JOURNAL_NAME_KEY_SCAN = 2
_JOURNAL_NAME_AUTHENTICATE = 3
_JOURNAL_NAME_TABLE = 'client_submission_names'
_RUN_DEFINITION_OWNER = 'client_sqlite_run_definition_owner'
_SAVED_RUN_CURRENT = 'client_sqlite_saved_run_current'
_TASK_MATERIAL_COUNT = 'client_sqlite_task_material_count'
_TASK_MATERIAL_TABLE = 'client_task_run_materials'
# At most 1,024 Runs and three chunks per Run can reach the journal census.
_TASK_MATERIAL_COUNT_LIMIT = 3 * 1024
_JOURNAL_NAME_CONTROL = 'client_submission_name_custody'
_DELIVERY_ORIGINAL_TABLES = ('client_runs', 'client_submitted_intents', 'publication_contract')
_DELIVERY_ORIGINAL_POINT_BYTES = 262144
_DELIVERY_ORIGINAL_POINT_SLOTS = 64
_DELIVERY_ORIGINAL_POINT_WORKSPACE = (_DELIVERY_ORIGINAL_POINT_BYTES
                                     + 512 * _DELIVERY_ORIGINAL_POINT_SLOTS)


@dataclass(frozen=True, slots=True)
class _SQLiteWriteReceipt:
    stamp: _SQLiteReadStamp
    step: _SQLiteWriteStep
    reply_confirmed: bool
    returned: bool
    active_transaction: bool | None


@dataclass(slots=True)
class _SQLiteWriteObservation:
    database: _SQLiteByteDatabase
    predecessor: int
    stamp: _SQLiteReadStamp | None = None
    begin_sequence: int | None = None
    begin_changes: int | None = None
    step: _SQLiteWriteStep | None = None
    reply_confirmed: bool = False
    returned: bool = False
    receipt: _SQLiteWriteReceipt | None = None


class _BodyBatchRead(_Protocol):
    def __call__(self, view: '_NamespaceReader', requests: tuple[_BodyTarget, ...],
                 capacity: int, current: Callable[[], object], mode: int = _BODY_READ_EXACT,
                 publication_span: '_InvocationObservation | None' = None) -> bytes | bytearray: ...


@dataclass(frozen=True, slots=True)
class _NamespaceReader:
    # One physical transaction loan, not completeness or admission proof.
    scan_after: Callable[[str, str, _NamespaceConsumer], None]
    read: Callable[[str, str, _NamespaceConsumer], None]
    owner: 'LocalByteStore'
    current: Callable[[], None]
    check_fences: Callable[['_NamespaceReader', tuple['ByteFence', ...]], None]
    check_fences_and_current: Callable[
        ['_NamespaceReader', tuple['ByteFence', ...], Callable[[], object]], None]
    # Only the actual Store supplies this live-thread/frame check. It is not
    # a current observation; queries and protected decisions keep their fences.
    check_frame: Callable[['_NamespaceReader'], None] | None = None
    # The closed journal transport returns only immutable physical row DATA.
    # Arbitrary consumers keep read/scan_after and their post-consumer fence.
    query_current: Callable[['_NamespaceReader', int, str, str,
                             Callable[[], object]], tuple[str, StoredBytes] | None] | None = None
    read_reserved_capacity: Callable[['_NamespaceReader', str, str], 'CapacityReservation | None'] | None = None

    # Closed bounded membership comparison; no row or caller callback escapes
    # between the before/after physical-current fences.
    check_inventory: Callable[['_NamespaceReader', str, tuple[tuple[str, bytes], ...],
                               Callable[[], object]], None] | None = None
    check_installation_inventory: Callable[[
        '_NamespaceReader', bytes, tuple[tuple[str, bytes], ...], Callable[[], object], bool,
    ], bool] | None = None

    # Check the closed catalog in this same transaction. A Journal consumer
    # must have this check; it does not provide authority for any row.
    journal_schema: Callable[['_NamespaceReader', Callable[[], object]], None] | None = None

    # Explicit write-free span check against this reader's original SQLite
    # snapshot. No physical-current observation or permission is returned.
    check_unchanged: Callable[['_NamespaceReader'], None] | None = None
    read_stamp: Callable[['_NamespaceReader'], _SQLiteReadStamp] | None = None
    entered_serial: int = 0
    stamped_write_serial: int = -1
    epoch_fence: 'ByteFence | None' = None
    # Optional DATA from the selected, still unwritten Publication writer.
    publication_predecessor: Callable[
        ['_NamespaceReader'], tuple[_SQLiteReadStamp, int] | None] | None = None

    # Store-owned validation for one original closed Wasm invocation. Unlike
    # public reader access this can run inside the exact current callback.
    _invocation_check: Callable[['_NamespaceReader', Callable[[], object], object], None] | None = None

    # Only the exact original reconciliation driver receives this private port.
    # It checks its own fresh reader, never a generic callback's read span.

    # Private pre-admission probe. False retains ordinary reader semantics;
    # it never refreshes the original snapshot or returns a currentness token.
    _invocation_candidate: Callable[['_NamespaceReader', Callable[[], object], object], bool] | None = None

    # A Store-owned Saved projection can supply this prewrite lifetime.
    _projected_prewrite: Callable[[], bool] | None = None
    _delivery_read_baseline: Callable[[str], _ClosedReadBaseline | None] | None = None
    _projected_delivery_write: '_ProjectedDeliveryWrite | None' = None
    observe_publication_evidence_usage: Callable[
        ['_NamespaceReader', int, str, int, int], tuple[int, int]] | None = None

    # Ordered exact-key DATA under this read-only snapshot. No authority or
    # reusable currentness token leaves the reader along with the observations.
    accepts_readonly_body_batch: bool = False
    read_body_batch: _BodyBatchRead | None = None
    # Compare the ordered original rows in this physical phase. An exact
    # result and the first refusal are both conclusive for this snapshot.
    match_exact_rows: Callable[['_NamespaceReader', tuple[tuple[str, str, int, bytes], ...],
                                Callable[[], object]], int] | None = None


_InventoryInspection = Callable[[_NamespaceReader], object]


@dataclass(frozen=True)
class ByteWrite:
    # These are physical keys/generations and opaque Core-issued bytes.
    key: str
    expected_generation: int | None
    payload: bytes


# A prepared guest mutation uses at most seven bounded metadata rows. The
# packet is copied under the original Store workspace and physical frame.
_DELIVERY_MUTATION_ROWS = 7
_DELIVERY_MUTATION_ROW_BYTES = 65536
_DELIVERY_MUTATION_MAX = 512 * 1024
_START_MUTATION_ROW_BYTES = 1024 * 1024
_START_MUTATION_MAX = _START_MUTATION_ROW_BYTES + 2 * 4096 + 28
_DELIVERY_MUTATION_HEADER = 8
_DELIVERY_MUTATION_ROW_HEADER = 20
_FIRST_JOURNAL_MUTATION_ROWS = 20
_FIRST_JOURNAL_MUTATION_ROW_BYTES = 65536
# Six base settings at 64 KiB, two SDK and three approval settings at
# 8 KiB, the manifest and adoption at 8 KiB, plus epoch and six counters.
_FIRST_JOURNAL_MUTATION_MAX = (6 * 65536 + 7 * 8192 + 4096 + 8
    + _DELIVERY_MUTATION_HEADER
    + _FIRST_JOURNAL_MUTATION_ROWS * (_DELIVERY_MUTATION_ROW_HEADER + 2 * 4096))
_EVIDENCE_RESERVATION_HEADER = 71 + 4 * 8 + 4
_EVIDENCE_RESERVATION_NAMESPACE = 'client_local_read_evidence'


@dataclass(frozen=True, slots=True)
class _PublicationEvidenceReservation:
    scope: str
    reserved_bytes: int
    reserved_objects: int
    max_bytes: int
    max_objects: int
    insert_required: bool


@dataclass(frozen=True, slots=True)
class _JournalMutationGroup:
    writes: tuple[ByteWrite, ...]
    replay_key: str
    evidence_reservation: _PublicationEvidenceReservation | None = None


_PublicationWindowProject = Callable[[int, Callable[[tuple[ByteWrite, ...]], None]], None]


@dataclass(frozen=True, slots=True)
class _ProjectedDeliveryWrite:
    # These ports exist only on the exact active Publication writer frame.
    observe_evidence_usage: Callable[[int, str, int, int], tuple[int, int]]
    offer: Callable[[int, _JournalMutationGroup], int]
    staged: Callable[[int, int], tuple[tuple[int, ...], int]]


def _decode_journal_mutations(packet: bytearray, *, start: bool = False,
                              first_evidence: bool = False,
                              first_journal: bool = False) -> _JournalMutationGroup:
    """Decode bounded physical fields without interpreting a contract body."""
    if first_journal:
        if start or first_evidence:
            raise ValueError('Conflicting original Local mutation packet purposes')
        packet_max, row_max, row_count = (
            _FIRST_JOURNAL_MUTATION_MAX, _FIRST_JOURNAL_MUTATION_ROW_BYTES, _FIRST_JOURNAL_MUTATION_ROWS)
    elif start:
        packet_max, row_max, row_count = _START_MUTATION_MAX, _START_MUTATION_ROW_BYTES, 1
    else:
        packet_max, row_max, row_count = _DELIVERY_MUTATION_MAX, _DELIVERY_MUTATION_ROW_BYTES, _DELIVERY_MUTATION_ROWS
    if type(packet) is not bytearray or not _DELIVERY_MUTATION_HEADER <= len(packet) <= packet_max:
        raise ValueError('Invalid original Local mutation packet extent')
    count, replay_ordinal = _unpack_from('<II', packet)
    minimum_rows = 9 if first_journal else 1
    if not minimum_rows <= count <= row_count or not replay_ordinal < count:
        raise ValueError('Invalid original Local mutation packet coordinates')
    writes: list[ByteWrite] = []
    seen: set[str] = set()
    source = memoryview(packet)
    pos = _DELIVERY_MUTATION_HEADER
    reservation = None
    if first_evidence:
        if start or count != _DELIVERY_MUTATION_ROWS or len(packet) - pos < _EVIDENCE_RESERVATION_HEADER:
            raise ValueError('Incomplete original Publication evidence reservation')
        scope = bytes(source[pos:pos + 71])
        amount_bytes, amount_objects, max_bytes, max_objects, insert = _unpack_from(
            '<qqqqI', packet, pos + 71)
        if (not _physical_publication_index_pointer(scope) or insert not in (0, 1)
                or not 0 < amount_bytes <= max_bytes or not 0 < amount_objects <= max_objects):
            raise ValueError('Invalid original Publication evidence reservation')
        reservation = _PublicationEvidenceReservation(
            scope.decode('ascii'), amount_bytes, amount_objects, max_bytes, max_objects, bool(insert))
        pos += _EVIDENCE_RESERVATION_HEADER
    for _ in range(count):
        if len(packet) - pos < _DELIVERY_MUTATION_ROW_HEADER:
            raise ValueError('Incomplete original Local mutation row')
        namespace_bytes, key_bytes, body_bytes, revision = _unpack_from('<IIIq', packet, pos)
        pos += _DELIVERY_MUTATION_ROW_HEADER
        key_at, body_at = pos + namespace_bytes, pos + namespace_bytes + key_bytes
        end = body_at + body_bytes
        if (not 0 < namespace_bytes <= 4096 or not 0 < key_bytes <= 4096
                or body_bytes > row_max or end > len(packet)
                or not -1 <= revision < 2**63 - 1):
            raise ValueError('Invalid original Local mutation row extent or revision')
        namespace = str(source[pos:key_at], 'utf-8')
        if first_journal and revision != -1:
            raise ValueError('Original Local installation mutations must insert')
        if start and (namespace != 'client_runs' or revision < 0 or body_bytes == 0):
            raise ValueError('Invalid original Local start mutation coordinates')
        key = LocalByteStore.namespaced_key(namespace, str(source[key_at:body_at], 'utf-8'))
        if key in seen:
            raise ValueError('Repeated original Local mutation key')
        seen.add(key)
        writes.append(ByteWrite(key, None if revision == -1 else revision, bytes(source[body_at:end])))
        pos = end
    if pos != len(packet):
        raise ValueError('Trailing original Local mutation packet bytes')
    return _JournalMutationGroup(tuple(writes), writes[replay_ordinal].key, reservation)


@dataclass(frozen=True)
class ByteFence:
    # Original physical record observation, not authority or a Run revision.
    key: str
    generation: int
    payload: bytes


@dataclass(frozen=True)
class _ModelRawFence:
    """The exact encrypted row observed for this Entry in this Store."""

    store: 'LocalByteStore'
    scope: str
    entry: ByteFence
    key: str
    generation: int
    extent: int
    ciphertext_sha256: bytes


@dataclass(frozen=True)
class CapacityReservation:
    namespace: str
    key: str
    reserved_bytes: int
    reserved_objects: int


@dataclass(frozen=True)
class CapacityUsage:
    reserved_bytes: int
    reserved_objects: int


_TransactionCleanupPhase = _Literal['state_inspection', 'rollback']


class LocalStorageError(RuntimeError):
    """Physical storage failure; it grants no execution, retry or absence fact."""


class LocalStorageCommitUnknown(LocalStorageError):
    """COMMIT was attempted; retain the same Store and inspect original bytes.

    This physical exception claims no Run outcome or retry permission. A
    current-port refusal after COMMIT cannot become a pre-write refusal.
    """

    def __init__(self, cleanup_store: 'LocalByteStore', *,
                 commit_confirmed: bool = False, cleanup_error: BaseException | None = None,
                 _cleanup_phase: _TransactionCleanupPhase | None = None) -> None:
        super().__init__('Local physical COMMIT outcome is unknown')
        self.cleanup_store = cleanup_store
        self.commit_confirmed = commit_confirmed
        self.cleanup_error = cleanup_error
        self._cleanup_phase = _cleanup_phase


class LocalStoragePublicationIndexConflict(LocalStorageError):
    """The scoped index held a different pointer and its write was rolled back."""

    def __init__(self, original_store: 'LocalByteStore', key: str) -> None:
        super().__init__('Original Local publication index conflicted; lookup is required')
        self.original_store = original_store
        self.key = key


class LocalStorageWriteCleanupPending(LocalStorageError):
    """The original write connection has no confirmed transaction stop."""

    def __init__(self, cleanup_store: 'LocalByteStore',
                 cleanup_error: BaseException, *,
                 _cleanup_phase: _TransactionCleanupPhase | None = None) -> None:
        super().__init__('Local physical storage transaction cleanup is pending')
        self.cleanup_store = cleanup_store
        self.cleanup_error = cleanup_error
        self._cleanup_phase = _cleanup_phase


class LocalStorageInitializationError(LocalStorageError):
    def __init__(self, cleanup_store: 'LocalByteStore') -> None:
        super().__init__('Local storage initialization cleanup is pending')
        self.cleanup_store = cleanup_store


class LocalRunDefinitionConflict(LocalStorageError):
    """A confirmed rolled-back INSERT encountered the original Definition index."""

    def __init__(self, definition: str) -> None:
        super().__init__('Original Local Run Definition is already bound')
        self.definition = definition


@dataclass(frozen=True, slots=True)
class _DurableStoreLimits:
    """Retained SQLite records and capacity rows for one installed Store."""
    records: int
    payload_bytes: int
    reservations: int


_ORDINARY_CATALOG_INSPECTION_BYTES = 1028 * 1024 * 1024


class LocalByteStore:
    """Store Core-issued bytes or trusted Host physical facts unchanged.

    This private physical adapter is not the public Run journal. Missing bytes
    and CAS conflicts must be returned to the existing Core Owners. This store
    does not interpret physical facts or turn them into Run decisions. The Host
    must reserve SQLite/Python workspace separately from the payload limits.
    """

    _physical: _PhysicalByteDatabase
    _physical_path: Path
    _physical_original: tuple[int, int] | None
    _opening_descriptor: int | None
    _catalog_inspection: _CatalogInspection | None
    _native_file_root: LocalFileRoot | None

    def __init__(self, path: Path, *, max_records: int,
                 max_record_bytes: int, max_payload_bytes: int,
                 max_inspection_queries: int | None = None,
                 durable_limits: _DurableStoreLimits | None = None,
                 ordinary: bool = False,
                 _new_file: tuple[LocalFileRoot, _PayloadFile] | None = None,
                 _initial_writes: tuple[ByteWrite, ...] | None = None,
                 _retained_file: tuple[int, int] | None = None,
                 _publication: bool = False) -> None:
        if _publication and (not ordinary or durable_limits is not None
                or path.name != _sqlite_format.PUBLICATION_DATABASE_FILE
                or path.parent.name != _sqlite_format.PUBLICATION_RESULTS_DIRECTORY
                or _new_file is None and _retained_file is None):
            raise LocalStorageError('Foreign original Local Publication Store file')
        if _new_file is not None and _retained_file is not None:
            raise ValueError('Conflicting original Local Store file acquisitions')
        for primitive in (str, int, float, bytes, type(None)):
            if (primitive, sqlite3.PrepareProtocol) in sqlite3.adapters:
                raise LocalStorageError(f'Unsupported Local SQLite adapter for {primitive.__name__}')
        self._prepare_physical_path(path, max_records=max_records,
                                    max_record_bytes=max_record_bytes,
                                    max_payload_bytes=max_payload_bytes,
                                    max_inspection_queries=max_inspection_queries,
                                    durable_limits=durable_limits, ordinary=ordinary)
        if _initial_writes is not None:
            if _new_file is None:
                raise ValueError('Original Local Journal first writes require the owned empty file')
            self._exchange_write_keys(_initial_writes)
            if (any(write.expected_generation is not None for write in _initial_writes)
                    or sum(len(write.payload) for write in _initial_writes) > max_payload_bytes):
                raise ValueError('Invalid original Local Journal first writes')
        path = self._physical_path
        if _new_file is not None:
            if (type(_new_file) is not tuple or len(_new_file) != 2
                    or type(_new_file[0]) is not LocalFileRoot
                    or type(_new_file[1]) is not _PayloadFile):
                raise ValueError('Invalid original empty Local Store acquisition')
            observed = _new_file[0].claim_empty_store_file(_new_file[1], path)
            self._created = True
            self._physical_original = (observed.device, observed.inode)
        elif _retained_file is not None:
            self._physical_original = self._require_retained_file(path, _retained_file)
        else:
            try:
                self._opening_descriptor = os.open(
                    path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            except FileExistsError:
                metadata = path.lstat()
                if (not stat.S_ISREG(metadata.st_mode)
                        or metadata.st_mode & 0o077
                        or metadata.st_uid != os.getuid()):
                    raise LocalStorageError('Local physical storage must be a private owned file')
                self._physical_original = self._file_generation(metadata)
            else:
                self._created = True
                try:
                    self._physical_original = self._file_generation(os.fstat(self._opening_descriptor))
                    self._close_descriptor()
                except BaseException as original:
                    raise LocalStorageInitializationError(self) from original
        self._require_storage_header()
        retained = None
        if not self._created:
            assert self._physical_original is not None
            inspection = _CatalogInspection()
            self._catalog_inspection = inspection
            try:
                retained = inspect_retained_catalog(
                    self._physical_path, self._physical_parent, self._physical_original,
                    self._catalog_inspection_limit, inspection, retained=durable_limits is not None,
                    ordinary=ordinary, publication=_publication)
            except BaseException as original:
                if isinstance(original, (OSError, ValueError, sqlite3.DatabaseError)):
                    refusal = LocalStorageError('Unknown Local physical storage format')
                    refusal.__cause__ = original
                    if inspection.failure is not None:
                        raise LocalStorageInitializationError(self) from refusal
                    raise refusal
                if inspection.failure is not None:
                    raise LocalStorageInitializationError(self) from original
                raise
            finally:
                if inspection.failure is None:
                    self._catalog_inspection = None
        # SQLite transactions are owned by explicit SQL. Keep CPython's
        # legacy isolation_level=None semantics when autocommit is available.
        transaction_mode = {}
        legacy_mode = getattr(sqlite3, 'LEGACY_TRANSACTION_CONTROL', None)
        if legacy_mode is not None:
            transaction_mode['autocommit'] = legacy_mode
        if retained is not None:
            retained()
        selected = path if retained is None else path.absolute().as_uri() + '?mode=rw'
        self._connection = sqlite3.connect(selected, isolation_level=None,
                                           timeout=1.0, check_same_thread=False,
                                           factory=_TrackedSQLiteConnection, cached_statements=_SQLITE_STATEMENT_CACHE,
                                           uri=retained is not None, **transaction_mode)
        try:
            database = _SQLiteByteDatabase(
                self._connection, retained_limits=None if durable_limits is None else
                (durable_limits.records, durable_limits.payload_bytes), publication=_publication)
            self._physical = database
            self._observe_generation()
            if retained is not None:
                retained()
            if ordinary and not self._created:
                self._configure_durability()
            if type(self._connection) is _TrackedSQLiteConnection:
                self._connection._qualify_encoding()
            # Select TEMP storage before the first catalog/snapshot statement.
            # Changing it later discards TEMP while SQLite may retain prepared
            # schema observations from this same connection's constructor.
            self._connection.execute('PRAGMA temp_store = FILE')
            if self._created:
                # Establish the selected SQLite expression before changing
                # the fresh file's durable configuration or creating tables.
                if not _publication:
                    try:
                        database._require_index_expression()
                    except ValueError as error:
                        raise LocalStorageError(str(error)) from error
                self._configure_durability()
            commit_attempted = False
            try:
                if self._created:
                    self._begin_sqlite_write(database)
                    schema = self._connection.execute("""SELECT 1 FROM main.sqlite_schema
                        WHERE name NOT GLOB 'sqlite_*' LIMIT 1""").fetchone()
                    application = self._connection.execute('PRAGMA main.application_id').fetchone()
                    if schema is not None or application != (0,):
                        raise LocalStorageError('Original fresh Local Store is no longer empty')
                    catalog = _sqlite_format.PUBLICATION_CATALOG if _publication else _sqlite_format.CATALOG
                    application_id = (_sqlite_format.PUBLICATION_APPLICATION_ID if _publication
                                      else _sqlite_format.APPLICATION_ID)
                    for _, _, _, ddl in catalog:
                        self._connection.execute(ddl)
                    initial = None if durable_limits is None else 0
                    self._connection.execute('INSERT INTO main.actql_store_usage VALUES (1, 0, ?, ?)',
                                             (initial, initial))
                    self._connection.execute(f'PRAGMA application_id = {application_id}')
                    if _initial_writes is not None:
                        for write in _initial_writes:
                            if database.write_record(write.key, None, write.payload) != 0:
                                raise LocalStorageError('Original Local Journal first revision changed')
                        self._creation_claimed = True
                else:
                    database.begin_read()
                if ordinary or not self._created:
                    try:
                        database._journal_schema()
                        database.require_usage_mode(durable_limits is not None)
                    except ValueError as error:
                        raise LocalStorageError('Unknown Local physical storage format') from error
                if self._created:
                    commit_attempted = True
                    self._finish_sqlite_write(database, 'commit')
                    self._return_sqlite_write()
                else:
                    database.finish_read()
            except BaseException as failure:
                if self._created:
                    self._classify_failed_write(failure, commit_attempted=commit_attempted,
                                                commit_confirmed=False)
                elif database.in_transaction:
                    database.rollback()
                raise
            if not ordinary and not self._created:
                self._configure_durability()
            self._connection.execute('PRAGMA cache_size = -64')
            self._connection.execute('PRAGMA mmap_size = 0')
            self._observe_generation()
            database._ordinary_catalog = ordinary
            self._ready = True
        except BaseException as original:
            try:
                self.close()
            except BaseException:
                raise LocalStorageInitializationError(self) from original
            raise

    def _require_storage_header(self) -> None:
        # SQLite may recover or checkpoint a WAL even when the SQL used to
        # validate the catalog is read-only. Observe the same original file
        # without SQLite before allowing a writable connection to see it.
        expected = self._observe_generation()
        self._opening_descriptor = os.open(
            self._physical_path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            metadata = os.fstat(self._opening_descriptor)
            if self._file_generation(metadata) != expected:
                raise LocalStorageError('Original Local Store file generation changed')
            if self._created:
                if metadata.st_size != 0:
                    raise LocalStorageError('Original fresh Local Store is no longer empty')
            else:
                header = os.pread(self._opening_descriptor, 20, 0)
                selected = b'\x02\x02' if self._ordinary else b'\x01\x01'
                if (len(header) != 20 or header[:16] != b'SQLite format 3\x00'
                        or header[18:] != selected):
                    raise LocalStorageError('Unknown Local physical storage format')
            self._observe_generation()
        except BaseException as original:
            try:
                self.close()
            except BaseException:
                raise LocalStorageInitializationError(self) from original
            raise
        try:
            self._close_descriptor()
        except BaseException as original:
            raise LocalStorageInitializationError(self) from original

    def _configure_durability(self) -> None:
        if self._ordinary:
            lock_mode = self._connection.execute(
                f'PRAGMA main.locking_mode = {_sqlite_format.LOCKING_MODE}').fetchone()
            if lock_mode != (_sqlite_format.LOCKING_MODE,):
                raise LocalStorageError('Original Local Store locking mode is unavailable')
            self._connection.execute(f'PRAGMA main.synchronous = {_sqlite_format.SYNCHRONOUS}')
            if self._connection.execute('PRAGMA main.synchronous').fetchone() != (_sqlite_format.SYNCHRONOUS,):
                raise LocalStorageError('Original Local Store synchronous mode is unavailable')
            mode = 'PRAGMA main.journal_mode'
            if self._created:
                mode += f' = {_sqlite_format.JOURNAL_MODE}'
            if self._connection.execute(mode).fetchone() != (_sqlite_format.JOURNAL_MODE,):
                raise LocalStorageError('Original Local Store journal mode is unavailable')
            return
        if self._connection.execute('PRAGMA main.journal_mode = DELETE').fetchone() != ('delete',):
            raise LocalStorageError('Original Local Store journal mode is unavailable')
        self._connection.execute('PRAGMA main.synchronous = EXTRA')
        if self._connection.execute('PRAGMA main.synchronous').fetchone() != (3,):
            raise LocalStorageError('Original Local Store synchronous mode is unavailable')

    def _prepare_physical_path(self, path: Path, *, max_records: int,
                               max_record_bytes: int, max_payload_bytes: int,
                               max_inspection_queries: int | None = None,
                               durable_limits: _DurableStoreLimits | None = None,
                               ordinary: bool = False) -> None:
        # Shared physical metadata only. No file, SQL connection, adoption or
        # fresh-file claim is acquired by this helper.
        if (type(max_records) is not int or not 1 <= max_records <= 1024
                or type(max_record_bytes) is not int
                or not 1 <= max_record_bytes <= 1_048_576
                or type(max_payload_bytes) is not int
                or not max_record_bytes <= max_payload_bytes <= 16_777_216
                or max_inspection_queries is not None and (
                    type(max_inspection_queries) is not int
                    or not 1 <= max_inspection_queries <= 65536)):
            raise ValueError('Invalid Local physical storage limits')
        if type(ordinary) is not bool or durable_limits is not None and (
                type(durable_limits) is not _DurableStoreLimits
                or type(durable_limits.records) is not int or not 1 <= durable_limits.records < 2**63
                or type(durable_limits.payload_bytes) is not int or not 1 <= durable_limits.payload_bytes < 2**63
                or type(durable_limits.reservations) is not int or not 1 <= durable_limits.reservations < 2**63):
            raise ValueError('Invalid Local durable storage selection')
        self._ordinary = ordinary
        self._max_reservations = (_sqlite_format.ORDINARY_RESERVATION_LIMIT if durable_limits is None
                                  else durable_limits.reservations)
        # A bounded hot-catalog inspection is independent of retained quota.
        self._catalog_inspection_limit = (_ORDINARY_CATALOG_INSPECTION_BYTES if ordinary
                                          else 8 * max_payload_bytes + 4 * 1024 * 1024)
        self._lock = RLock()
        self._closed = False
        self._ready = False
        self._created = False
        self._creation_claimed = False
        self._write_cleanup_pending = False
        self._write_observation: _SQLiteWriteObservation | None = None
        self._stamped_write_serial = 0
        self._stamped_write_unresolved = False
        self._opening_descriptor = None
        self._catalog_inspection = None
        self._max_records = max_records
        self._max_record_bytes = max_record_bytes
        self._max_payload_bytes = max_payload_bytes
        # Durable row capacity and repeated inspection work are independent.
        # Unselected callers retain the original query ceiling exactly.
        self._max_inspection_queries = (max_records if max_inspection_queries is None
                                        else max_inspection_queries)
        # The path is installed trusted Host configuration, never Program input.
        path = path.absolute()
        parent = path.parent.lstat()
        if (not stat.S_ISDIR(parent.st_mode) or parent.st_mode & 0o077
                or parent.st_uid != os.getuid()):
            raise LocalStorageError('Local storage requires a private owned directory')
        self._physical_path = path
        self._physical_parent = (parent.st_dev, parent.st_ino)
        self._physical_original = None
        self._physical_owner = self
        self._native_file_root = None

    @classmethod
    def _require_retained_file(cls, path: Path, expected: tuple[int, int] | None) -> tuple[int, int]:
        try:
            original = cls._file_generation(path.lstat())
        except FileNotFoundError as failure:
            raise LocalStorageError('Original Local Store file is missing') from failure
        if expected is not None and original != expected:
            raise LocalStorageError('Original Local Store file generation changed')
        return original

    @classmethod
    def reopen_owned_file(cls, path: Path, root: LocalFileRoot, *,
                          max_records: int, max_record_bytes: int,
                          max_payload_bytes: int, max_inspection_queries: int | None = None,
                          durable_limits: _DurableStoreLimits | None = None,
                          ordinary: bool = False,
                          expected_file: tuple[int, int] | None = None,
                          publication: bool = False) -> 'LocalByteStore':
        # The normal installation owns this exact directory exclusively.
        # Retain its lock through catalog admission and the original open.
        if type(root) is not LocalFileRoot:
            raise ValueError('Invalid original Local Store file root')
        with root._lock:
            descriptor = root._open()
            parent = path.absolute().parent.lstat()
            held = os.fstat(descriptor)
            if (parent.st_dev, parent.st_ino) != (held.st_dev, held.st_ino):
                raise LocalStorageError('Foreign original Local Store directory')
            retained = cls._require_retained_file(path, expected_file)
            return cls(path, max_records=max_records, max_record_bytes=max_record_bytes,
                       max_payload_bytes=max_payload_bytes,
                       max_inspection_queries=max_inspection_queries, durable_limits=durable_limits,
                       ordinary=ordinary, _retained_file=retained, _publication=publication)

    @classmethod
    def initialize_owned_file(cls, path: Path, root: LocalFileRoot, original: _PayloadFile, *,
                              max_records: int, max_record_bytes: int,
                              max_payload_bytes: int,
                              max_inspection_queries: int | None = None,
                              durable_limits: _DurableStoreLimits | None = None,
                              ordinary: bool = False,
                              initial_writes: tuple[ByteWrite, ...] | None = None,
                              publication: bool = False) -> 'LocalByteStore':
        """Open the same newly acquired file after the Host's durable marker.

        The original File Owner supplies the one-time physical claim, never a
        caller boolean or a later pathname. The caller retains that writer until
        explicit stop and keeps partial files/marker on failure. A selected
        Journal may give its original first writes for the catalog transaction.
        Reopen cannot repair missing custody or retry unknown initialization.
        """
        if type(root) is not LocalFileRoot:
            raise ValueError('Invalid original Local Store file root')
        with root._lock:
            return cls(path, max_records=max_records, max_record_bytes=max_record_bytes,
                       max_payload_bytes=max_payload_bytes,
                       max_inspection_queries=max_inspection_queries, durable_limits=durable_limits,
                       ordinary=ordinary,
                       _new_file=(root, original), _initial_writes=initial_writes,
                       _publication=publication)

    @staticmethod
    def _file_generation(metadata: os.stat_result) -> tuple[int, int]:
        if (not stat.S_ISREG(metadata.st_mode) or metadata.st_mode & 0o077
                or metadata.st_uid != os.getuid()
                or not 0 <= metadata.st_dev < 2**64 or not 0 <= metadata.st_ino < 2**64):
            raise LocalStorageError('Original Local Store file generation is unavailable')
        return (metadata.st_dev, metadata.st_ino)

    def _observe_generation(self) -> tuple[int, int]:
        if self._physical_owner is not self:
            raise ValueError('Copied or foreign Local physical Store generation')
        if self._native_file_root is not None:
            root = os.fstat(self._native_file_root._open())
            if (root.st_dev, root.st_ino) != self._physical_parent:
                raise LocalStorageError('Original Native Store file root changed')
        parent = self._physical_path.parent.lstat()
        if (not stat.S_ISDIR(parent.st_mode) or parent.st_mode & 0o077
                or parent.st_uid != os.getuid()
                or (parent.st_dev, parent.st_ino) != self._physical_parent):
            raise LocalStorageError('Original Local Store directory generation changed')
        current = self._file_generation(self._physical_path.lstat())
        if self._physical_original is None or current != self._physical_original:
            raise LocalStorageError('Original Local Store file generation changed')
        return current

    def observe_generation(self) -> tuple[int, int]:
        """Recheck this Store's original physical device/inode without SQL or writes.

        This is a path-generation observation under the trusted Host's existing
        exclusive root ownership, not an adoption, transaction or authority
        witness. The Host also retains original configuration bytes, intent and
        settings and supplies the actual same-transaction adoption row to Core.
        An active transaction is not certified by observing this generation.
        Failure retains this connection for original-owner cleanup/observation;
        a replacement pathname never initializes or repairs the original Store.
        """
        with self._lock:
            if self._physical_owner is not self:
                raise ValueError('Copied or foreign Local physical Store generation')
            if self._closed or not self._ready:
                raise LocalStorageError('Local physical storage is closed')
            return self._observe_generation()

    def claim_creation(self) -> bool:
        """Consume this handle's exclusive new-file observation once.

        Missing credentials in a reopened or populated store are not a fresh
        Host. A failed bootstrap does not restore this physical observation.
        """
        with self._lock:
            self._open()
            if not self._created or self._creation_claimed:
                return False
            self._creation_claimed = True
            return not self._physical.has_records_or_capacity()

    def _open(self) -> None:
        if self._closed or not self._ready:
            raise LocalStorageError('Local physical storage is closed')
        if self._native_file_root is not None:
            self._observe_generation()
        if self._write_cleanup_pending or self._physical.in_transaction:
            raise LocalStorageError('Local physical storage transaction cleanup is pending')

    @_contextmanager
    def _observe_sqlite_write(self) -> _Iterator[_SQLiteWriteObservation]:
        """Borrow one original writer's bounded physical report."""
        with self._lock:
            self._open()
            database = self._physical
            if (self._write_observation is not None or type(database) is not _SQLiteByteDatabase
                    or not self._ordinary or not database._ordinary_catalog
                    or database._connection is not self._connection):
                raise LocalStorageError('Original Local write observation is unavailable')
            connection = self._connection
            predecessor = -1 if self._stamped_write_unresolved else self._stamped_write_serial
            observation = _SQLiteWriteObservation(database, predecessor)
            self._write_observation = observation
            returned = False
            try:
                yield observation
                returned = True
            finally:
                self._write_observation = None
                stamp, step = observation.stamp, observation.step
                if stamp is not None and step is not None:
                    active = None
                    if (not self._closed and not self._write_cleanup_pending
                            and self._physical is database and self._connection is connection
                            and database._connection is connection
                            and observation.begin_sequence is not None
                            and observation.begin_sequence + 1 == database._transaction_sequence):
                        try:
                            if self._observe_generation() == stamp[:2]:
                                active = database.in_transaction
                        except (OSError, ValueError, LocalStorageError, sqlite3.Error):
                            # A lost physical observation supplies no return proof.
                            pass
                    # A confirmed cleanup rollback can return its original
                    # scope while the original writer reports a refusal.
                    scope_returned = (active is False and observation.reply_confirmed
                                      and (step == 'rollback' or returned and observation.returned))
                    observation.receipt = _SQLiteWriteReceipt(
                        stamp, step, observation.reply_confirmed, scope_returned, active)

    def _begin_sqlite_write(self, database: _PhysicalByteDatabase) -> None:
        if self._ordinary and type(database) is _SQLiteByteDatabase:
            # All four live Store writers enter here. Even a definite refusal
            # may invalidate an earlier observation; it cannot reuse a serial.
            if self._stamped_write_serial < 2**63 - 1:
                self._stamped_write_serial += 1
            else:
                self._stamped_write_unresolved = True
        observation = self._write_observation
        if observation is None:
            database.begin_immediate()
            return
        if (database is not observation.database or observation.begin_sequence is not None
                or observation.step is not None):
            raise LocalStorageError('Original Local write observation already used')
        assert type(database) is _SQLiteByteDatabase
        identity = self._observe_generation()
        database.begin_immediate()
        observation.begin_sequence = database._transaction_sequence
        snapshot = database._snapshot_identity()
        version = database.read_data_version()
        if database._snapshot_identity() != snapshot or self._observe_generation() != identity:
            raise LocalStorageError('Original Local write snapshot changed during sampling')
        observation.begin_changes = snapshot[2]
        observation.stamp = (*identity, version)

    def _finish_sqlite_write(self, database: _PhysicalByteDatabase, step: _SQLiteWriteStep) -> None:
        observation = self._write_observation
        # Cleanup after a failed COMMIT must preserve that step and its reply.
        selected = (observation if observation is not None and observation.database is database
                    and observation.step is None else None)
        if selected is not None:
            selected.step = step
        if step == 'commit':
            database.commit()
        else:
            database.rollback()
        if selected is not None:
            selected.reply_confirmed = True

    def _return_sqlite_write(self) -> None:
        observation = self._write_observation
        if observation is not None:
            observation.returned = True

    def _classify_failed_write(self, failure: BaseException, *,
                               commit_attempted: bool, commit_confirmed: bool) -> None:
        cleanup_error = None
        cleanup_phase: _TransactionCleanupPhase | None = None
        if not commit_confirmed:
            phase: _TransactionCleanupPhase = 'state_inspection'
            try:
                if self._physical.in_transaction:
                    phase = 'rollback'
                    self._finish_sqlite_write(self._physical, 'rollback')
                    phase = 'state_inspection'
                    if self._physical.in_transaction:
                        raise LocalStorageError('Original Local SQLite rollback remains pending')
            except BaseException as cleanup:
                self._write_cleanup_pending = True
                cleanup_error = cleanup
                cleanup_phase = phase
        if (commit_attempted or cleanup_error is not None) and self._ordinary:
            # A later ordinary Read or Write cannot acknowledge this outcome.
            self._stamped_write_unresolved = True
        if commit_attempted:
            raise LocalStorageCommitUnknown(
                self, commit_confirmed=commit_confirmed, cleanup_error=cleanup_error,
                _cleanup_phase=cleanup_phase) from failure
        if cleanup_error is not None:
            raise LocalStorageWriteCleanupPending(
                self, cleanup_error, _cleanup_phase=cleanup_phase) from failure

    @staticmethod
    def _key(key: str) -> None:
        if (type(key) is not str or not key
                or len(key.encode('utf-8')) > 4096):
            raise ValueError('Invalid Local physical storage key')

    @staticmethod
    def namespaced_key(namespace: str, key: str) -> str:
        """Encode Owner-issued namespace/key as one private physical address.

        The UTF-8 byte length makes this mapping injective without normalizing
        either value. Original bare Core records are not moved or reinterpreted.
        This selects storage only; it does not assert namespace completeness,
        absence, authority, a record's meaning, or permission to write it.
        Installed Host assembly keeps this prefix separate from its bare keys.
        """
        LocalByteStore._capacity_name(namespace)
        LocalByteStore._key(key)
        physical = f'namespace:{len(namespace.encode("utf-8"))}:{namespace}:{key}'
        LocalByteStore._key(physical)
        return physical

    def read(self, key: str) -> StoredBytes | None:
        self._key(key)
        with self._lock:
            self._open()
            return self._read_bytes_locked(key)

    def _read_bytes_locked(self, key: str, *, max_bytes: int | None = None) -> StoredBytes | None:
        # CASE bounds the Python allocation even for a corrupted/foreign
        # oversized row. SQLite length(BLOB) reads its size, not its value.
        row = self._physical.read_row(key, self._max_record_bytes if max_bytes is None else
                                      min(self._max_record_bytes, max_bytes))
        if row is None:
            return None
        generation, payload, kind, length = row
        if (type(generation) is not int or generation < 0
                or type(payload) is not bytes or kind != 'blob'
                or type(length) is not int or length != len(payload)
                or length > self._max_record_bytes):
            raise LocalStorageError('Invalid retained Local physical bytes')
        return StoredBytes(generation, payload)

    def compare_exchange(self, key: str, expected_generation: int | None,
                         payload: bytes) -> int | None:
        """Atomic physical CAS; a conflict performs no replacement or resend."""
        generations = self.compare_exchange_many((ByteWrite(key, expected_generation, payload),))
        return None if generations is None else generations[0]

    def read_exchange(self, write: ByteWrite) -> StoredBytes | None:
        """Read the exact successor of an original physical CAS without writing.

        A lost acknowledgement is not permission to repeat the CAS. Missing,
        changed or later bytes remain unmatched observations for the Core Owner.
        This physical match is not publication authority or a Run outcome.
        Caller-held expected bytes and returned bytes need separate reservations.
        """
        if type(write) is not ByteWrite:
            raise ValueError('Invalid Local physical write')
        self._key(write.key)
        if (write.expected_generation is not None
                and (type(write.expected_generation) is not int
                     or not 0 <= write.expected_generation < 2**63 - 1)):
            raise ValueError('Invalid Local physical CAS generation')
        if type(write.payload) is not bytes or len(write.payload) > self._max_record_bytes:
            raise ValueError('Invalid Local physical payload')
        observed = self.read(write.key)
        successor = 0 if write.expected_generation is None else write.expected_generation + 1
        if (observed is None or observed.generation != successor
                or observed.payload != write.payload):
            return None
        return observed

    @staticmethod
    def _capacity_name(name: str) -> None:
        if type(name) is not str or not 1 <= len(name.encode('utf-8')) <= 512:
            raise ValueError('Invalid Local physical capacity name')

    @staticmethod
    def _capacity_amount(amount: int) -> None:
        if type(amount) is not int or not 0 <= amount <= 2**63 - 1:
            raise ValueError('Invalid Local physical capacity amount')

    def read_capacity(self, namespace: str, key: str) -> CapacityReservation | None:
        """Observe the original reservation without acquiring or releasing it.

        Missing rows and read failures are not permission to retry a write or
        acknowledge Core's Reserved transition. The Host binds this store to
        the original Store authority before passing any observation to Core.
        """
        self._capacity_name(namespace)
        self._capacity_name(key)
        with self._lock:
            self._open()
            return self._read_capacity_locked(namespace, key)

    def _read_capacity_locked(self, namespace: str, key: str) -> CapacityReservation | None:
        row = self._physical.read_capacity(namespace, key)
        if row is None:
            return None
        if any(type(amount) is not int or not 0 <= amount <= 2**63 - 1 for amount in row):
            raise LocalStorageError('Invalid retained Local physical capacity')
        return CapacityReservation(namespace, key, row[0], row[1])

    def capacity_usage(self, namespace: str) -> CapacityUsage:
        self._capacity_name(namespace)
        with self._lock:
            self._open()
            return self._capacity_usage_locked(namespace)

    def _capacity_usage_locked(self, namespace: str) -> CapacityUsage:
        row = self._physical.capacity_usage(namespace)
        if any(type(amount) is not int or not 0 <= amount <= 2**63 - 1 for amount in row):
            raise LocalStorageError('Invalid retained Local physical capacity usage')
        return CapacityUsage(row[0], row[1])

    def reserve_capacity(self, namespace: str, key: str, reserved_bytes: int,
                         reserved_objects: int, max_bytes: int, max_objects: int) -> bool:
        """Atomically reserve exact physical amounts using Native's contract.

        Limits come from trusted Host configuration, never Program input.
        True means inserted; False means the exact reservation already existed.
        Neither is publication authority, Run admission or a retry instruction.
        Commit errors remain unknown and are never automatically repeated.
        """
        return self._reserve_capacity(namespace, key, reserved_bytes, reserved_objects, max_bytes, max_objects)

    def reserve_capacity_inspected(
            self, namespace: str, key: str, reserved_bytes: int,
            reserved_objects: int, max_bytes: int, max_objects: int,
            fences: tuple[ByteFence, ...], *, inspect: _InventoryInspection,
            current: Callable[[], object]) -> bool:
        """Use the existing reservation formula in the original current write TX.

        Metadata and the original payload record are fenced before/after the
        current Core inspection. The physical result is not Reserved or an ACK.
        Any attempted COMMIT failure remains this Store's Unknown, without retry.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid original Local capacity inspection')
        self._validate_metadata_fences(fences, ())
        return self._reserve_capacity(namespace, key, reserved_bytes, reserved_objects,
            max_bytes, max_objects, fences=fences, inspect=inspect, current=current)

    def _reserve_capacity(self, namespace: str, key: str, reserved_bytes: int,
                          reserved_objects: int, max_bytes: int, max_objects: int, *,
                          fences: tuple[ByteFence, ...] = (),
                          inspect: _InventoryInspection | None = None,
                          current: Callable[[], object] | None = None) -> bool:
        self._capacity_name(namespace)
        self._capacity_name(key)
        for amount in (reserved_bytes, reserved_objects, max_bytes, max_objects):
            self._capacity_amount(amount)
        if reserved_bytes > max_bytes or reserved_objects > max_objects:
            raise LocalStorageError('Local physical capacity exceeded')
        with self._lock:
            self._open()
            database = self._physical
            commit_attempted = commit_confirmed = False
            try:
                self._begin_sqlite_write(database)
                self._fenced_current(current)
                metadata = self._observe_namespace_fences(fences) if fences else None
                if metadata is not None and not metadata.matches(False):
                    raise LocalStorageError('Original Local capacity fences changed')
                if inspect is not None:
                    # Expose the physical comparison to the same borrowed prewrite reader.
                    # Its current callbacks still run and any mutation invalidates the comparison.
                    self._inspect_namespace_locked(
                        inspect, fences, current, _prewrite=True, _metadata=metadata)
                try:
                    changed = database.reserve_capacity_in_transaction(
                        namespace, key, reserved_bytes, reserved_objects,
                        max_bytes, max_objects, self._max_reservations)
                except _PhysicalCapacityCollision as collision:
                    raise LocalStorageError('Local physical capacity reservation collision') from collision
                except _PhysicalCapacityExceeded as exceeded:
                    raise LocalStorageError('Local physical capacity exceeded') from exceeded
                self._fenced_current(current)
                if fences and not self._fences_match_locked(fences):
                    raise LocalStorageError('Original Local capacity fences changed')
                commit_attempted = True
                self._finish_sqlite_write(database, 'commit')
                commit_confirmed = True
                self._fenced_current(current)
                self._return_sqlite_write()
                return changed
            except BaseException as failure:
                self._classify_failed_write(failure, commit_attempted=commit_attempted,
                                            commit_confirmed=commit_confirmed)
                raise

    def release_capacity(self, namespace: str, key: str,
                         reserved_bytes: int, reserved_objects: int) -> bool:
        """Release only the original exact reservation after Owner cleanup.

        The adapter does not infer cleanup from close or from missing bytes.
        True means removed; False means absent. A mismatch leaves the row intact.
        """
        self._capacity_name(namespace)
        self._capacity_name(key)
        self._capacity_amount(reserved_bytes)
        self._capacity_amount(reserved_objects)
        with self._lock:
            self._open()
            database = self._physical
            commit_attempted = False
            try:
                self._begin_sqlite_write(database)
                try:
                    changed = database.release_capacity_in_transaction(
                        namespace, key, reserved_bytes, reserved_objects)
                except _PhysicalCapacityCollision as collision:
                    raise LocalStorageError('Local physical capacity reservation collision') from collision
                commit_attempted = True
                self._finish_sqlite_write(database, 'commit')
                self._return_sqlite_write()
                return changed
            except BaseException as failure:
                self._classify_failed_write(failure, commit_attempted=commit_attempted,
                                            commit_confirmed=False)
                raise

    def compare_exchange_reserved(self, write: ByteWrite,
                                  capacity: CapacityReservation) -> int | None:
        """CAS original bytes only while the exact reservation is still present.

        Capacity and record are checked under one SQLite write transaction.
        A prior read alone cannot supply this fence. Neither a conflict nor an
        exception acquires capacity or authorizes another physical write.
        """
        if type(capacity) is not CapacityReservation:
            raise ValueError('Invalid Local physical capacity observation')
        generations = self.compare_exchange_many((write,), capacity=capacity)
        return None if generations is None else generations[0]

    def compare_exchange_reserved_inspected(
            self, write: ByteWrite, capacity: CapacityReservation,
            fences: tuple[ByteFence, ...], *, inspect: _InventoryInspection,
            current: Callable[[], object]) -> int | None:
        """Forward one original transition under exact capacity/current fences."""
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid original Local reserved CAS inspection')
        self._validate_fences(fences, (write,))
        result = self._compare_exchange_many((write,), capacity=capacity,
            fences=fences, inspect=inspect, current=current)
        return None if result is None else result[0]

    def compare_exchange_attached(self, write: ByteWrite, original: ByteFence,
                                  capacity: CapacityReservation) -> int | None:
        """CAS separate metadata while retaining the exact original record.

        The original bytes/generation and its capacity are checked in the same
        transaction. The original record is never written or advanced. These
        are trusted Host physical observations, not admission/publication proof.
        Lost acknowledgements still require lookup of this one metadata write.
        """
        if (type(write) is not ByteWrite or type(original) is not ByteFence
                or type(capacity) is not CapacityReservation
                or write.key == original.key or self._capacity_record_address(capacity) != original.key):
            raise ValueError('Invalid original Local physical metadata binding')
        generations = self.compare_exchange_many_attached((write,), ((original, capacity),))
        return None if generations is None else generations[0]

    def compare_exchange_attached_inspected(
            self, write: ByteWrite, original: ByteFence,
            capacity: CapacityReservation, fences: tuple[ByteFence, ...], *,
            inspect: _InventoryInspection, current: Callable[[], object]) -> int | None:
        """CAS original allocation metadata under payload/capacity/current fences."""
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid original Local attached CAS inspection')
        self._validate_fences(fences, (write,))
        originals = ((original, capacity),)
        self._validate_originals(originals, {write.key})
        result = self._compare_exchange_many((write,), capacity=None,
            originals=originals, fences=fences, inspect=inspect, current=current)
        return None if result is None else result[0]

    def compare_exchange_many(self, writes: tuple[ByteWrite, ...], *,
                              capacity: CapacityReservation | None = None) -> tuple[int, ...] | None:
        """Install all opaque writes in one physical transaction or none.

        The trusted Host must first obtain the Core's full-chain validation and
        current authority. Atomic bytes do not attest a Run or publication.
        An exception, including a lost commit acknowledgement, is returned to
        that Owner without repeating the transaction. Caller-held bytes and
        SQLite workspace remain separately reserved by the Host.

        When supplied, the original capacity observation must name a key in this
        batch. Its exact retained amounts are rechecked in the same transaction;
        a changed or missing reservation leaves every write untouched. The Host
        still supplies the original Store binding and Core-issued record bytes.
        """
        return self._compare_exchange_many(writes, capacity=capacity)

    def compare_exchange_many_attached(
            self, writes: tuple[ByteWrite, ...],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...]) -> tuple[int, ...] | None:
        """Atomically attach opaque metadata to all original payload records.

        Every exact bytes/generation and reservation is checked after the same
        BEGIN IMMEDIATE, before any metadata write. Original payloads and their
        reservations are never changed. Core full-chain validation and current
        publisher authority must precede this call; these physical fences grant
        neither. Lost acknowledgements require observation, never batch replay.
        The Host separately reserves retained input bytes and SQLite workspace.
        """
        if type(originals) is not tuple or not 1 <= len(originals) <= self._max_records:
            raise ValueError('Invalid original Local physical metadata batch')
        return self._compare_exchange_many(writes, capacity=None, originals=originals)

    def compare_exchange_many_fenced(
            self, writes: tuple[ByteWrite, ...], fences: tuple[ByteFence, ...], *,
            current: Callable[[], object]) -> tuple[int, ...] | None:
        """Persist original Core bytes under exact physical metadata fences.

        The installed Host holds Core before Store, reserves retained bytes and
        SQLite workspace, and checks its original typed current port. No caller
        permission boolean, phase, scope comparison or Run decision is created
        here. Fences bind the original epoch/configuration/count observations in
        the same write transaction. A count row may also be a CAS target; its
        old bytes and generation must match before replacement. No write or
        lookup is repeated automatically after a conflict or lost COMMIT reply.
        """
        if not callable(current):
            raise ValueError('Invalid Local physical current callback')
        self._validate_fences(fences, writes)
        return self._compare_exchange_many(writes, capacity=None,
                                           fences=fences, current=current)

    def read_exchange_many_fenced(
            self, writes: tuple[ByteWrite, ...], fences: tuple[ByteFence, ...], *,
            current: Callable[[], object]) -> tuple[StoredBytes, ...] | None:
        """Observe exact successors and untouched metadata in one snapshot.

        Overlapping count fences are checked against this original write's
        exact successor bytes/generation. Read-only epoch/configuration fences
        remain unchanged. This is a physical observation, never accepted Run
        state, confirmed nonexecution or permission to replay the transaction.
        The current typed port is checked before reads and before returning;
        query and transaction-cleanup failures remain exceptions with custody.
        """
        if not callable(current):
            raise ValueError('Invalid Local physical current callback')
        self._validate_fences(fences, writes)
        return self._read_exchange_many(writes, fences=fences, current=current)

    def compare_exchange_many_inspected(
            self, writes: tuple[ByteWrite, ...], fences: tuple[ByteFence, ...], *,
            inspect: _InventoryInspection,
            current: Callable[[], object]) -> tuple[int, ...] | None:
        """Forward original namespace rows to Core before CAS in one transaction.

        Installed Host assembly holds Core before Store and reserves retained
        inputs and SQLite workspace. Core supplies original namespaces/cursors,
        consumes raw rows or the observed physical end, and validates every
        required inventory/custody relationship. Count syntax, a partial scan,
        or returning None from this callback is not an admission proof. Python
        does not choose scope, completeness, accepted state or retry permission.

        scan_after and exact read share the same borrowed transaction and copy
        budget. An exact miss does not select a neighboring row or end a scan.
        One row is copied at a time under the existing count and cumulative
        byte bounds. The original epoch/configuration/count fences and typed
        current port stay checked in the same BEGIN IMMEDIATE transaction.
        Query, consumer and cleanup failures prevent exposure of a success;
        attempted-COMMIT uncertainty retains the same Store without replay.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid Local inventory inspection callback')
        self._validate_fences(fences, writes)
        return self._compare_exchange_many(writes, capacity=None, fences=fences,
                                           current=current, inspect=inspect)

    def read_exchange_many_inspected(
            self, writes: tuple[ByteWrite, ...], fences: tuple[ByteFence, ...], *,
            inspect: _InventoryInspection,
            current: Callable[[], object]) -> tuple[StoredBytes, ...] | None:
        """Observe original successors and inventories without repeating writes.

        Exact successor rows and unchanged metadata are inspected in this same
        read snapshot. The existing Core Owners must readmit the actual saved
        rows and their relationships, not the earlier candidate bytes. No
        accepted Run, nonexecution or resend permission is inferred here.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid Local inventory inspection callback')
        self._validate_fences(fences, writes)
        return self._read_exchange_many(writes, fences=fences, current=current,
                                        inspect=inspect)

    def _save_model_call_entry_inspected(
            self, scope: str, attempt: str, slot: int, slot_count: int,
            body: bytes, max_scope_bytes: int, fences: tuple[ByteFence, ...], *,
            inspect: _InventoryInspection,
            confirm: Callable[[_NamespaceReader, StoredBytes], None],
            current: Callable[[], object]) -> StoredBytes | None:
        """Save one Core Entry and reobserve it with the same original fences.

        The write reader checks the pending Entry before inserting it and
        its scope charge. The read reader supplies the actual saved row to
        Core and ends its snapshot before returning. The Host funds both
        the original bytes and the readback. Only Core owns the Entry ACK.
        """
        self._capacity_name(scope)
        self._capacity_amount(max_scope_bytes)
        if (type(slot) is not int or type(slot_count) is not int
                or not 0 <= slot < slot_count <= (2**63 - 1) // 2
                or type(body) is not bytes or not body
                or not 0 < max_scope_bytes <= self._max_payload_bytes
                or not callable(inspect) or not callable(confirm) or not callable(current)):
            raise ValueError('Invalid original Local Model Call journal entry')
        key = self.namespaced_key(_MODEL_CALL_JOURNAL, attempt)
        # Preceding slots each need an Entry and a settlement.
        return self._insert_and_observe_model_original(
            key, body, fences, inspect=inspect, confirm=confirm, current=current,
            entry_usage=(scope, 2 * slot, max_scope_bytes))

    def _save_model_raw_inspected(
            self, scope: str, holding: str, attempt: str, entry: ByteFence, envelope: bytes,
            fences: tuple[ByteFence, ...], *, inspect: _InventoryInspection,
            confirm: Callable[[_NamespaceReader, StoredBytes], None],
            current: Callable[[], object]) -> _ModelRawFence | None:
        """Insert and observe encrypted Raw in the same Store as its original Entry.

        The Core reader selects the holding and checks the entered Call under
        this transaction. The physical callback receives only this actual
        persisted envelope. Neither successful insertion nor inspection is a
        Raw receipt or permission to repeat the write.
        """
        for identity in (scope, holding, attempt):
            if (type(identity) is not str or len(identity) != 71
                    or not identity.startswith('sha256:')
                    or any(char not in '0123456789abcdef' for char in identity[7:])):
                raise ValueError('Invalid original Local Model Raw identity')
        if (type(entry) is not ByteFence or type(fences) is not tuple
                or not 0 < len(fences) < self._max_records
                or entry.key != self.namespaced_key(_MODEL_CALL_JOURNAL, attempt)
                or entry.generation != 0 or type(entry.payload) is not bytes or not entry.payload
                or type(envelope) is not bytes or not envelope
                or not callable(inspect) or not callable(confirm) or not callable(current)):
            raise ValueError('Invalid original Local Model Raw Store binding')
        key = self.namespaced_key(_MODEL_RAW_JOURNAL, holding)
        observed: _ModelRawFence | None = None

        def retain(reader: _NamespaceReader, actual: StoredBytes) -> None:
            nonlocal observed
            if confirm(reader, actual) is not None:
                raise ValueError('Invalid original Local Model Raw confirmation result')
            observed = _ModelRawFence(self, scope, entry, key, actual.generation,
                                      len(actual.payload), sha256(actual.payload).digest())

        saved = self._insert_and_observe_model_original(
            key, envelope, (*fences, entry), inspect=inspect, confirm=retain, current=current)
        if saved is None:
            return None
        if observed is None:
            raise LocalStorageCommitUnknown(self, commit_confirmed=True)
        return observed

    def _save_model_settlement_inspected(
            self, scope: str, attempt: str, slot: int, entry: ByteFence,
            raw: _ModelRawFence, index: bytes, cells: tuple[tuple[str, bytes], ...],
            fences: tuple[ByteFence, ...], *,
            inspect: _InventoryInspection, confirm: _InventoryInspection,
            current: Callable[[], object]) -> None:
        """Append the same Entry's complete private evidence set and index once."""
        self._capacity_name(scope)
        if (type(slot) is not int or not 0 <= slot < (2**63 - 1) // 2
                or type(entry) is not ByteFence or entry.generation != 0
                or entry.key != self.namespaced_key(_MODEL_CALL_JOURNAL, attempt)
                or type(raw) is not _ModelRawFence or raw.store is not self
                or raw.entry is not entry or raw.scope != scope or raw.generation != 0
                or type(cells) is not tuple or not 6 <= len(cells) <= 8
                or not callable(inspect) or not callable(confirm) or not callable(current)):
            raise ValueError('Invalid original Local Model settlement binding')
        writes = (ByteWrite(self.namespaced_key('client_model_call_settlements', attempt), None, index),
                  *(ByteWrite(self.namespaced_key('client_model_evidence', holding), None, body)
                    for holding, body in cells))
        originals = (*fences, entry)
        self._validate_fences(originals, writes)
        def require_raw(reader: _NamespaceReader) -> None:
            # This extra point read is bounded by the exact authenticated extent
            # and the worker's prior ciphertext readback reservation.
            reader.check_frame(reader)
            saved = self._read_bytes_locked(raw.key, max_bytes=raw.extent)
            if (saved is None or saved.generation != raw.generation
                    or len(saved.payload) != raw.extent
                    or sha256(saved.payload).digest() != raw.ciphertext_sha256):
                raise LocalStorageError('Original Local Model Raw evidence changed')

        def inspect_settlement(reader: _NamespaceReader) -> object:
            require_raw(reader)
            return inspect(reader)

        def confirm_settlement(reader: _NamespaceReader) -> object:
            require_raw(reader)
            return confirm(reader)

        result = self._compare_exchange_many(
            writes, capacity=None, fences=originals, inspect=inspect_settlement, current=current,
            model_entry_usage=(scope, 2 * slot + 1, self._max_payload_bytes))
        if result is None:
            raise LocalStorageError('Original Local Model settlement was not committed')
        try:
            observed = self.read_exchange_many_inspected(
                writes, originals, inspect=confirm_settlement, current=current)
        except BaseException as failure:
            raise LocalStorageCommitUnknown(self, commit_confirmed=True) from failure
        if observed is None:
            raise LocalStorageCommitUnknown(self, commit_confirmed=True)

    def _insert_and_observe_model_original(
            self, key: str, body: bytes, fences: tuple[ByteFence, ...], *,
            inspect: _InventoryInspection,
            confirm: Callable[[_NamespaceReader, StoredBytes], None],
            current: Callable[[], object],
            entry_usage: tuple[str, int, int] | None = None) -> StoredBytes | None:
        writes = (ByteWrite(key, None, body),)
        self._validate_fences(fences, writes)
        result = self._compare_exchange_many(
            writes, capacity=None, fences=fences, inspect=inspect, current=current,
            model_entry_usage=entry_usage)
        if result is None:
            return None
        saved: StoredBytes | None = None

        def consume(actual: StoredBytes | None) -> None:
            nonlocal saved
            if actual is None or actual.generation != result[0] or actual.payload != body:
                raise LocalStorageError('Original Local Model record changed after COMMIT')
            saved = actual

        def observe(reader: _NamespaceReader, take: Callable[[], None]) -> None:
            # Read the exact bounded body once and borrow it with this reader.
            take()
            assert saved is not None
            if confirm(reader, saved) is not None:
                raise ValueError('Invalid original Local Model record confirmation result')

        try:
            self.inspect_bounded_record_inspected(
                key, len(body), fences, inspect=observe, consume=consume, current=current)
        except BaseException as failure:
            raise LocalStorageCommitUnknown(self, commit_confirmed=True) from failure
        if saved is None:
            raise LocalStorageCommitUnknown(self, commit_confirmed=True)
        return saved

    def read_exchange_many_attached(
            self, writes: tuple[ByteWrite, ...],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...]) -> tuple[StoredBytes, ...] | None:
        """Observe this exact batch's successors under one physical read snapshot.

        The original payload bytes/generations and reservations are checked in
        that same transaction. Missing, changed or later metadata is unmatched,
        never proof of absence or permission to replay the batch. Returned bytes
        remain physical observations for the existing Core/authorization Owners.
        A transaction cleanup failure keeps this Store handle pending and exposes
        no partial observation. The Host reserves input/output retention itself.
        """
        self._validate_originals(originals, self._exchange_write_keys(writes))
        return self._read_exchange_many(writes, originals=originals)

    def _read_exchange_many(
            self, writes: tuple[ByteWrite, ...], *,
            originals: tuple[tuple[ByteFence, CapacityReservation], ...] = (),
            fences: tuple[ByteFence, ...] = (),
            current: Callable[[], object] | None = None,
            inspect: _InventoryInspection | None = None) -> tuple[StoredBytes, ...] | None:
        keys = self._exchange_write_keys(writes)
        if originals:
            self._validate_originals(originals, keys)
        if fences:
            self._validate_fences(fences, writes)
        with self._lock:
            self._open()
            database = self._physical
            database.begin_read()
            try:
                self._fenced_current(current)
                result: tuple[StoredBytes, ...] | None = None
                if (self._originals_match_locked(originals)
                        and self._fences_match_locked(fences, writes)):
                    observed: list[StoredBytes] = []
                    for write in writes:
                        row = self._read_bytes_locked(write.key)
                        successor = 0 if write.expected_generation is None else write.expected_generation + 1
                        if row is None or row.generation != successor or row.payload != write.payload:
                            break
                        observed.append(row)
                    if len(observed) == len(writes):
                        result = tuple(observed)
                if result is not None and inspect is not None:
                    self._inspect_namespace_locked(inspect, fences, current,
                                                   successors=writes)
                self._fenced_current(current)
                if fences and not self._fences_match_locked(fences, writes):
                    result = None
            except BaseException:
                database.cleanup_read()
                raise
            else:
                # Do not publish observations or repeat cleanup if this fails.
                database.finish_read()
                return result

    def inspect_namespaces(self, fences: tuple[ByteFence, ...], *,
                           inspect: _InventoryInspection,
                           current: Callable[[], object],
                           _sample_stamp: bool = False,
                           _installation_read: _InstallationRead | None = None,
                           _retain_task_points: bool = False,
                           _read_fence: tuple[str, Callable[[StoredBytes | None], ByteFence],
                                              Callable[[], ByteFence | None]] | None = None) -> None:
        """Supply original namespace queries in a fenced read-only transaction.

        Core chooses namespaces, keys and cursors and decides completeness and
        meaning. The existing reader enforces thread/lifetime, raw-byte bounds,
        failure latching and original physical fences. This path performs no
        write, adoption, COMMIT, repair, Run acceptance or retry.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid Local namespace inspection callback')
        with self._lock:
            self._open()
            database = self._physical
            self._validate_metadata_fences(fences, ())
            original_file = None
            if _sample_stamp:
                if (not self._ordinary or type(database) is not _SQLiteByteDatabase
                        or not database._ordinary_catalog
                        or database._connection is not self._connection):
                    raise LocalStorageError('Original Local read stamp is unavailable')
                original_file = self._observe_generation()
            database.begin_read()
            try:
                stamp = None
                if original_file is not None:
                    assert type(database) is _SQLiteByteDatabase
                    # The ordinary snapshot identity is in-memory. The PRAGMA
                    # is the first SQL read, before fences or caller callbacks.
                    snapshot = database._snapshot_identity()
                    version = database.read_data_version()
                    if (database._snapshot_identity() != snapshot
                            or self._observe_generation() != original_file):
                        raise LocalStorageError('Original Local read snapshot changed during sampling')
                    writes = -1 if self._stamped_write_unresolved else self._stamped_write_serial
                    stamp = snapshot, (*original_file, version), writes
                borrow = (_installation_read(stamp) if _installation_read is not None
                          and stamp is not None and stamp[2] >= 0 else _nullcontext(0))
                with borrow as entered:
                    if type(entered) is not int or entered < 0:
                        raise LocalStorageError('Invalid original Local installation reader')
                    read_fences, epoch_fence = fences, None
                    pinned = (self._pin_namespace_read_fence(database, fences, _read_fence, reuse=entered > 0)
                              if _read_fence is not None else None)
                    if pinned is not None:
                        epoch_fence, require_pin = pinned
                        read_fences = (*fences, epoch_fence)
                    metadata = self._observe_namespace_fences(fences, _retained=stamp if entered else None)
                    if pinned is not None:
                        physical = metadata

                        def matches(refresh: bool) -> bool:
                            require_pin()
                            matched = physical.matches(refresh)
                            require_pin()
                            return matched

                        metadata = _NamespaceMetadataObservation(
                            matches, physical.installation_matches, physical.adoption_matches)
                    self._fenced_current(current)
                    if not metadata.matches(False):
                        raise LocalStorageError('Original Local namespace fences changed')
                    self._inspect_namespace_locked(inspect, read_fences, current, _readonly=True,
                                                   _metadata=metadata, _stamp=stamp, _entered=entered,
                                                   _epoch_fence=epoch_fence,
                                                   _retain_task_points=_retain_task_points)
                    self._fenced_current(current)
                    if not metadata.matches(False):
                        raise LocalStorageError('Original Local namespace fences changed')
            except BaseException as original:
                try:
                    database.cleanup_read()
                except BaseException as cleanup:
                    if cleanup is not original:
                        raise original from cleanup
                raise
            else:
                # A failed physical stop keeps this same connection pending.
                # No observation escapes and no cleanup is automatically repeated.
                database.finish_read()

    def _pin_namespace_read_fence(
            self, database: _PhysicalByteDatabase, fences: tuple[ByteFence, ...],
            witness: tuple[str, Callable[[StoredBytes | None], ByteFence], Callable[[], ByteFence | None]],
            *, reuse: bool,
    ) -> tuple[ByteFence, Callable[[], None]]:
        key, observe, retained = witness
        connection = self._connection
        if (type(database) is not _SQLiteByteDatabase or database._publication
                or not database._ordinary_catalog or database._connection is not connection
                or type(connection) is not _TrackedSQLiteConnection or not connection._closed_eligible()
                or any(fence.key == key for fence in fences)):
            raise LocalStorageError('Original Local read fence is unavailable')
        self._key(key)
        snapshot, statements = database._snapshot_identity(), connection._closed_statement_epoch

        def require_pin() -> None:
            if (self._physical is not database or self._connection is not connection
                    or not connection.in_transaction or connection._closed_statement_epoch != statements
                    or database._snapshot_identity() != snapshot):
                raise LocalStorageError('Original Local read fence snapshot changed')

        # The existing Core Read loan authorized reuse; this only borrows
        # the already held authentication fence into the current snapshot.
        fence = retained() if reuse else None
        observed = fence is None
        row = self._read_bytes_locked(key) if observed else None
        if observed:
            fence = observe(row)
        require_pin()
        if (type(fence) is not ByteFence or fence.key != key
                or observed and (row is None or
                                 (fence.generation, fence.payload) != (row.generation, row.payload))):
            raise LocalStorageError('Original Local read fence changed')
        self._validate_metadata_fences((*fences, fence), ())
        return fence, require_pin

    def inspect_capacity_inspected(
            self, namespace: str, key: str, fences: tuple[ByteFence, ...], *,
            inspect: Callable[[_NamespaceReader, Callable[[], None]], object],
            consume: Callable[[CapacityReservation | None], object],
            current: Callable[[], object], _sample_stamp: bool = False) -> None:
        """Supply actual reservation fields in the same original current snapshot.

        Missing/query failure is not physical reservation success, permission
        to re-reserve, or a Core payload transition. No amount is synthesized.
        """
        self._capacity_name(namespace)
        self._capacity_name(key)
        if not callable(inspect) or not callable(consume):
            raise ValueError('Invalid original Local capacity observation')
        def observe(reader: _NamespaceReader) -> None:
            attempts = 0
            complete = False
            failure: BaseException | None = None
            def take() -> None:
                nonlocal attempts, complete, failure
                try:
                    attempts += 1
                    if attempts != 1:
                        raise ValueError('Repeated original Local capacity consumption')
                    reader.current()
                    actual = self._read_capacity_locked(namespace, key)
                    if consume(actual) is not None:
                        raise ValueError('Invalid original Local capacity consumer result')
                    del actual
                    reader.current()
                    complete = True
                except BaseException as error:
                    failure = error
                    raise
            result = inspect(reader, take)
            if failure is not None:
                raise failure
            if result is not None or not complete:
                raise ValueError('Incomplete original Local capacity observation')
        self.inspect_namespaces(fences, inspect=observe, current=current,
                                _sample_stamp=_sample_stamp)

    def inspect_bounded_record_inspected(
            self, key: str, max_bytes: int, fences: tuple[ByteFence, ...], *,
            inspect: Callable[[_NamespaceReader, Callable[[], None]], object],
            consume: Callable[[StoredBytes | None], object],
            current: Callable[[], object]) -> None:
        """Borrow one bounded physical row in the original current read snapshot.

        The key comes from the held original payload request. A missing row is
        merely an observation; only Core can confirm it or choose a next action.
        SQL bounds the copy before allocation, independently of the Store-wide
        record limit. The same namespace/current/fence and cleanup rules apply.
        This method performs no CAS, reservation, retry, publication or ACK.
        """
        self._key(key)
        if (type(max_bytes) is not int or not 0 < max_bytes <= self._max_record_bytes
                or not callable(inspect) or not callable(consume)):
            raise ValueError('Invalid original Local bounded record inspection')

        def observe(reader: _NamespaceReader) -> None:
            attempts = 0
            complete = False
            failure: BaseException | None = None

            def take() -> None:
                nonlocal attempts, complete, failure
                try:
                    attempts += 1
                    if attempts != 1:
                        raise ValueError('Repeated original Local record consumption')
                    reader.current()
                    actual = self._read_bytes_locked(key, max_bytes=max_bytes)
                    if consume(actual) is not None:
                        raise ValueError('Invalid original Local record consumer result')
                    del actual
                    reader.current()
                    complete = True
                except BaseException as error:
                    failure = error
                    raise

            result = inspect(reader, take)
            if failure is not None:
                raise failure
            if result is not None or not complete:
                raise ValueError('Incomplete original Local record inspection')

        self.inspect_namespaces(fences, inspect=observe, current=current)

    def _inspect_namespace_locked(
            self, inspect: _InventoryInspection | None, fences: tuple[ByteFence, ...],
            current: Callable[[], object] | None, *,
            successors: tuple[ByteWrite, ...] = (), _readonly: bool = False,
            _prewrite: bool = False,
            _projected_prewrite: Callable[[], bool] | None = None,
            _retain_task_points: bool = False,
            _effect_points: tuple[ByteFence, ...] = (),
            _delivery_read_baseline: Callable[[str], _ClosedReadBaseline | None] | None = None,
            _projected_delivery_write: _ProjectedDeliveryWrite | None = None,
            _terminal_prewrite: bool = False, _first_delivery_prewrite: bool = False,
            _journal_prewrite: bool = False,
            _metadata: _NamespaceMetadataObservation | None = None,
            _stamp: _SQLiteReadObservation | None = None, _entered: int = 0,
            _epoch_fence: ByteFence | None = None) -> None:
        # This callback borrows the enclosing physical transaction. It cannot
        # commit, acknowledge Core adoption, repair metadata or survive cleanup.
        active = True
        reading = False
        thread = get_ident()
        reads = copied = 0
        failure: BaseException | None = None
        observing_current: Callable[[], object] | None = None
        observing_invocation = False
        # The same reader retains its cumulative read and copy counters
        # through the writes and the separate closed precommit observation.
        closed_phase = (_readonly is True or _prewrite is True
                        or _projected_prewrite is not None) and not successors

        database = self._physical
        original_snapshot = (database._snapshot_identity()
                             if type(database) is _SQLiteByteDatabase else None)
        if _stamp is not None and original_snapshot != _stamp[0]:
            raise LocalStorageError('Original Local stamped Read changed before inspection')
        stamp_read = False
        original_control_epoch = (original_snapshot[0]._transaction_epoch
            if original_snapshot is not None
            and type(original_snapshot[0]) is _TrackedSQLiteConnection else None)
        original_statement_epoch = (original_snapshot[0]._closed_statement_epoch
            if original_snapshot is not None
            and type(original_snapshot[0]) is _TrackedSQLiteConnection else None)
        last_fenced_snapshot: _SQLiteSnapshot | None = None

        # A read-only File publication lookup can request the same original
        # Task slots through multiple Core owners. Borrow their DATA only from
        # this transaction and run all existing current fences on every use.
        retain_task_points = (_retain_task_points and not successors
            and original_snapshot is not None and original_control_epoch is not None
            and (_readonly or not _prewrite and _projected_prewrite is None))
        # The write owner validates these exact two metadata fences before
        # the transaction's projected rows and excludes their keys from all
        # writes. Each use still matches the live transaction and current port.
        effect_points = {fence.key: fence for fence in _effect_points}
        task_key: str | None = None
        task_points: dict[str, tuple[str, StoredBytes] | None] = {}
        # Only the original SDK delivery projection can borrow
        # these selected exact points. An intervening SQLite statement that
        # changes the closed epoch invalidates the whole borrow, even when
        # the mutation counter or physical row generation would stay equal.
        delivery_points: dict[str, tuple[str, StoredBytes]] = {}
        delivery_point_epoch: tuple[int, int] | None = None
        delivery_point_bytes = 0

        def delivery_original_epoch(required_current: Callable[[], object]) -> tuple[int, int] | None:
            if (_delivery_read_baseline is None or required_current is not current
                    or original_snapshot is None or last_fenced_snapshot is None
                    or self._physical is not database or self._connection is not original_snapshot[0]
                    or type(self._connection) is not _TrackedSQLiteConnection
                    or not self._connection.in_transaction
                    or self._connection._transaction_epoch != original_control_epoch
                    or self._connection.total_changes != last_fenced_snapshot[2]):
                return None
            span = self._connection._closed_invocation
            if (span is None or not span._reuse_sql_snapshot()
                    or not span.supports_saved_census_read()):
                return None
            return self._connection._closed_statement_epoch, self._connection.total_changes

        def require_task_snapshot() -> None:
            if (original_snapshot is None or last_fenced_snapshot != original_snapshot
                    or self._physical is not database or self._connection is not original_snapshot[0]
                    or not self._connection.in_transaction
                    or self._connection.total_changes != original_snapshot[2]
                    or type(self._connection) is not _TrackedSQLiteConnection
                    or self._connection._transaction_epoch != original_control_epoch):
                raise LocalStorageError('Original Local Task point snapshot changed')

        def closed_baseline(
                span: '_InvocationObservation') -> tuple[_SQLiteSnapshot, int | None] | None:
            if not closed_phase or original_snapshot is None:
                return None
            if _projected_prewrite is None or _projected_prewrite():
                return original_snapshot, original_statement_epoch
            return span.delivery_read_baseline()

        def metadata_fence(*, reuse_snapshot: bool, after_effect: bool = False) -> None:
            nonlocal last_fenced_snapshot
            if self._physical is not database:
                raise LocalStorageError('Original Local physical reader changed')
            if reuse_snapshot and original_snapshot is not None:
                connection = original_snapshot[0]
                span = (connection._closed_invocation
                        if type(connection) is _TrackedSQLiteConnection else None)
                if span is not None and span._reuse_sql_snapshot():
                    baseline, _ = invocation_frame(reader, current, span, metadata=True)
                    check_invocation_snapshot(span, baseline, baseline)
                    if last_fenced_snapshot != baseline:
                        raise LocalStorageError('Closed Local metadata baseline is unavailable')
                    return
            # Only the exact stdlib adapter supplies SQLite's own mutation
            # counter. Other existing physical suppliers keep full SQL checks.
            snapshot = (database._snapshot_identity()
                        if type(database) is _SQLiteByteDatabase else None)
            if snapshot is not None and (original_snapshot is None
                    or snapshot[0] is not original_snapshot[0] or snapshot[1] != original_snapshot[1]
                    or snapshot[3] != original_snapshot[3]):
                raise LocalStorageError('Original Local transaction or schema snapshot was replaced')
            if not reuse_snapshot or snapshot is None or snapshot != last_fenced_snapshot:
                matches = (_metadata.matches(after_effect) if _metadata is not None
                           else self._fences_match_locked(fences, successors))
                if not matches:
                    raise LocalStorageError('Original Local inventory metadata changed')
                if (snapshot is not None and type(database) is _SQLiteByteDatabase
                        and database._snapshot_identity() != snapshot):
                    raise LocalStorageError('Original Local snapshot changed during metadata read')
                last_fenced_snapshot = snapshot

        def fence(required_current: Callable[[], object] | None = None, *,
                  reuse_snapshot: bool = False) -> None:
            nonlocal observing_current
            metadata_fence(reuse_snapshot=reuse_snapshot)
            try:
                observing_current = current
                self._fenced_current(current)
                if required_current is not None and required_current is not current:
                    observing_current = required_current
                    self._fenced_current(required_current)
            finally:
                observing_current = None
            metadata_fence(reuse_snapshot=reuse_snapshot)

        def invocation_frame(view: _NamespaceReader, observer: Callable[[], object] | None,
                             span: object, *, metadata: bool = False
                             ) -> tuple[_SQLiteSnapshot, int | None]:
            from ._local_host_binding import _InvocationObservation
            baseline = closed_baseline(span) if type(span) is _InvocationObservation else None
            # The actual frozen reader has this Store's original ports.
            if (type(span) is not _InvocationObservation or type(view) is not _NamespaceReader
                    or view is not reader or type(self) is not LocalByteStore
                    or view.owner is not self or not active or get_ident() != thread
                    or observing_invocation or baseline is None or observer is not current
                    or span.reader is not view or span.binding._current_observer is not observer
                    or span.core._invocation_observation is not span or not span.core._invoking
                    or reading and observing_current is not observer and not metadata):
                raise ValueError('Foreign or reentrant closed Local observation')
            return baseline

        def invocation_candidate(view: _NamespaceReader, observer: Callable[[], object], span: object) -> bool:
            from ._local_host_binding import _InvocationObservation
            nonlocal failure, observing_invocation
            entered = False
            try:
                if failure is not None:
                    raise failure
                if type(span) is not _InvocationObservation:
                    raise ValueError('Foreign closed Local invocation')
                if closed_baseline(span) is None:
                    return False
                baseline, statement_epoch = invocation_frame(view, observer, span)
                if (span.admitted or span.connection._closed_invocation is not None
                        or type(database) is not _SQLiteByteDatabase or original_snapshot is None
                        or self._physical is not database or self._connection is not original_snapshot[0]
                        or database._connection is not original_snapshot[0]
                        or span.connection is not original_snapshot[0]):
                    raise LocalStorageError('Original closed Local candidate supplier changed')
                connection = original_snapshot[0]
                if not connection._closed_eligible():
                    return False
                observing_invocation = entered = True
                snapshot = database._snapshot_identity()
                if failure is not None:
                    raise failure
                if (self._physical is not database or self._connection is not connection
                        or database._connection is not connection or not connection.in_transaction
                        or snapshot[0] is not connection or snapshot[1] != original_snapshot[1]
                        or snapshot[3] != original_snapshot[3]):
                    raise LocalStorageError('Original closed Local candidate snapshot changed')
                # A generic inspector may have changed unrelated rows or used
                # SAVEPOINT before this call. No reduced observation has run:
                # keep the legacy route, never rebase this reader's baseline.
                # Recheck callback eligibility after SQL too: customization
                # during this unadmitted probe must not admit a closed span.
                return (connection._closed_eligible()
                        and snapshot == baseline
                        and connection._transaction_epoch == original_control_epoch
                        and (span.wasm_export is None or (
                            type(statement_epoch) is int
                            and 0 <= statement_epoch < 2**63
                            and connection._closed_statement_epoch == statement_epoch)))
            except BaseException as error:
                if failure is None:
                    failure = error
                if type(span) is _InvocationObservation and span.reader is reader:
                    span._fail(failure)
                raise failure
            finally:
                if entered:
                    observing_invocation = False

        def check_invocation_snapshot(span: '_InvocationObservation', snapshot: _SQLiteSnapshot,
                                      baseline: _SQLiteSnapshot) -> None:
            if failure is not None:
                raise failure
            if (original_snapshot is None or self._physical is not database
                    or self._connection is not original_snapshot[0]
                    or database._connection is not original_snapshot[0]
                    or snapshot[0] is not baseline[0]
                    or snapshot[1:] != baseline[1:]
                    or self._connection.total_changes != baseline[2]
                    or not self._connection.in_transaction
                    or self._connection._transaction_epoch != original_snapshot[1]
                    or self._connection._transaction_epoch != original_control_epoch):
                raise LocalStorageError('Closed Local observation snapshot changed')
            span._guard_sql()

        def invocation_check(view: _NamespaceReader, observer: Callable[[], object], span: object) -> None:
            nonlocal failure, observing_invocation
            entered = False
            try:
                if failure is not None:
                    raise failure
                baseline, _ = invocation_frame(view, observer, span)
                observing_invocation = entered = True
                span._guard_sql()
                # A closed real Wasm import has no arbitrary Python exits. All
                # scalar/custom exports retain live schema reads. Exact current
                # callbacks inside fence already have its before/after checks.
                snapshot = (baseline if not span.checking_physical and (
                    observing_current is observer or span._reuse_sql_snapshot())
                    else database._snapshot_identity())
                check_invocation_snapshot(span, snapshot, baseline)
                if span.checking_physical and span.wasm_export is not None:
                    # The installed read-only frame already compared these
                    # originals in this SQLite snapshot. An effect still
                    # forces a new observation at its physical boundary.
                    reuse = (_readonly and self._ordinary and database._ordinary_catalog
                             and not span.effect_seen)
                    metadata_fence(reuse_snapshot=reuse, after_effect=span.effect_seen)
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    observing_invocation = False

        def check_frame(view: _NamespaceReader) -> None:
            nonlocal failure
            if failure is not None:
                raise failure
            if (view is not reader or not active or reading or observing_invocation
                    or get_ident() != thread):
                failure = ValueError('Local inventory reader is not active')
                raise failure

        def current_snapshot() -> None:
            nonlocal failure
            try:
                check_frame(reader)
                fence(reuse_snapshot=True)
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        def check_unchanged(view: _NamespaceReader) -> None:
            nonlocal failure, reading
            entered = False
            try:
                # Preserve the first failure even when a caller swallowed it.
                if failure is not None:
                    raise failure
                check_frame(view)
                if view.owner is not self:
                    raise ValueError('Original Local read-only reader owner changed')
                reading = entered = True
                if (type(database) is not _SQLiteByteDatabase or original_snapshot is None
                        or self._physical is not database
                        or self._connection is not original_snapshot[0]
                        or database._connection is not self._connection
                        or original_control_epoch is None
                        or original_statement_epoch is None
                        or self._connection._transaction_epoch != original_control_epoch):
                    raise LocalStorageError('Original Local read-only supplier changed')
                # A write-free reader also needs the sticky trace observation.
                # DDL can restore the same schema_version without changing total_changes.
                baseline, statement_epoch = original_snapshot, original_statement_epoch
                span = self._connection._closed_invocation
                if span is not None and span.reader is view and span._reuse_sql_snapshot():
                    staged = span.delivery_read_baseline()
                    if staged is not None:
                        baseline, statement_epoch = staged
                if self._connection._closed_statement_epoch != statement_epoch:
                    raise LocalStorageError('Original Local read-only statements changed')
                snapshot = database._snapshot_identity()
                if failure is not None:
                    raise failure
                if (view.owner is not self or self._physical is not database
                        or self._connection is not original_snapshot[0]
                        or database._connection is not self._connection
                        or self._connection._transaction_epoch != original_control_epoch
                        or self._connection._closed_statement_epoch != statement_epoch
                        or snapshot[0] is not baseline[0]
                        or snapshot[1:] != baseline[1:]):
                    raise LocalStorageError('Original Local read-only snapshot changed')
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        def read_stamp(view: _NamespaceReader) -> _SQLiteReadStamp:
            nonlocal failure, stamp_read
            try:
                check_unchanged(view)
                assert _stamp is not None
                stamp = _stamp[1]
                if self._observe_generation() != stamp[:2]:
                    raise LocalStorageError('Original Local stamped Read file changed')
                stamp_read = True
                return stamp
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        writer = self._write_observation if _first_delivery_prewrite or _terminal_prewrite else None

        def publication_predecessor(view: _NamespaceReader) -> tuple[_SQLiteReadStamp, int] | None:
            if (writer is None or writer.stamp is None or writer.predecessor < 0
                    or self._stamped_write_unresolved or self._write_observation is not writer
                    or self._stamped_write_serial != writer.predecessor + 1
                    or writer.database is not database or writer.step is not None
                    or writer.begin_sequence != database._transaction_sequence
                    or writer.begin_changes != self._connection.total_changes
                    or _projected_prewrite is None or not _projected_prewrite()):
                return None
            check_unchanged(view)
            if self._observe_generation() != writer.stamp[:2]:
                raise LocalStorageError('Original Publication predecessor file changed')
            return writer.stamp, writer.predecessor

        def check_fences(view: _NamespaceReader, required: tuple[ByteFence, ...]) -> None:
            nonlocal failure
            try:
                if view is not reader or type(required) is not tuple:
                    raise ValueError('Copied or foreign Local inventory snapshot')
                current_snapshot()
                # Only the SAME frozen members, in the SAME admitted order,
                # reuse their shape/bounds checks. The original current port
                # runs on every call (including closed invocation lifetime/SQL
                # checks); copied/subset DATA keeps full admission.
                same_originals = len(required) == len(fences) and all(
                    wanted is original for wanted, original in zip(required, fences))
                if required and not same_originals:
                    self._validate_metadata_fences(required, ())
                if ((not same_originals and any(value not in fences for value in required))
                        or any(write.key == value.key for write in successors for value in required)):
                    raise LocalStorageError('Original Local snapshot is missing required physical fences')
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        def check_fences_and_current(
                view: _NamespaceReader, required: tuple[ByteFence, ...],
                required_current: Callable[[], object]) -> None:
            nonlocal failure
            try:
                # Each call completes both SQL fences and the original current
                # observation now. Only that exact observer is already covered.
                check_fences(view, required)
                if required_current is not current:
                    if required_current() is not None:
                        raise ValueError('Invalid Local physical current callback result')
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        def observe(namespace: str, after: str, consume: _NamespaceConsumer | None, *,
                    scan: bool, required_current: Callable[[], object] | None = None,
                    inventory_only: bool = False, name_key_only: bool = False
                    ) -> tuple[str, StoredBytes] | None:
            nonlocal reading, reads, copied, failure, task_key
            nonlocal delivery_point_epoch, delivery_point_bytes
            entered = False
            try:
                if failure is not None:
                    raise failure
                if not active or reading or get_ident() != thread:
                    raise ValueError('Local inventory reader is not active')
                self._capacity_name(namespace)
                if (type(after) is not str or not callable(consume)
                        and (consume is not None or required_current is None)):
                    raise ValueError('Invalid Local inventory cursor or consumer')
                # Use the same injective namespace/key encoding as physical
                # writes. Empty cursor means start, not an empty logical key.
                prefix = f'namespace:{len(namespace.encode("utf-8"))}:{namespace}:'
                lower = (self.namespaced_key(namespace, after)
                         if after or not scan else prefix)
                upper = prefix[:-1] + ';'
                if reads >= self._max_inspection_queries:
                    raise LocalStorageError('Local inventory inspection capacity exceeded')
                reading = entered = True
                if inventory_only:
                    metadata_fence(reuse_snapshot=True)
                else:
                    fence(required_current, reuse_snapshot=required_current is not None)
                task_point = (retain_task_points and not scan and not inventory_only
                    and required_current is not None and namespace == _TASK_MATERIAL_TABLE
                    and len(after) == 73 and after[-2:] in (':0', ':1', ':2', ':3')
                    and (task_key is None or after[:-2] == task_key))
                if task_point:
                    require_task_snapshot()
                delivery_epoch = None
                if (not scan and not inventory_only and required_current is not None
                        and namespace in _DELIVERY_ORIGINAL_TABLES
                        and len(after) == 71 and after.startswith('sha256:')):
                    delivery_epoch = delivery_original_epoch(required_current)
                    if delivery_epoch != delivery_point_epoch:
                        delivery_points.clear()
                        delivery_point_bytes = 0
                        delivery_point_epoch = delivery_epoch
                reads += 1
                effect_point = (effect_points.get(lower) if not scan and not inventory_only
                                and required_current is not None else None)
                if namespace == _RUN_DEFINITION_OWNER:
                    if (scan or inventory_only or required_current is None or not self._ordinary
                            or not _readonly or type(database) is not _SQLiteByteDatabase
                            or len(after) != 71 or not after.startswith('sha256:')
                            or any(unit not in '0123456789abcdef' for unit in after[7:])):
                        raise ValueError('Invalid original Run Definition owner query')
                    limit = min(self._max_record_bytes, self._max_payload_bytes - copied)
                    row = database.read_run_definition_owner(after, limit)
                    observation = None
                    if row is not None:
                        key, generation, body, kind, extent = row
                        if (type(key) is not str or not key.startswith(_RUN_DEFINITION_PREFIX)
                                or type(generation) is not int or not 0 <= generation < 2**63
                                or type(body) is not bytes or kind != 'blob'
                                or type(extent) is not int or extent != len(body) or extent > limit):
                            raise LocalStorageError('Original Run Definition owner is invalid')
                        logical = key[len(_RUN_DEFINITION_PREFIX):]
                        self._key(logical)
                        copied += extent
                        observation = (logical, StoredBytes(generation, body))
                elif namespace == _SAVED_RUN_CURRENT:
                    # A delivery proposal and its precommit check read the
                    # original Run without changing it. Admit only these
                    # actual Wasm calls inside the Store-owned write phases.
                    span = (self._connection._closed_invocation
                            if type(self._connection) is _TrackedSQLiteConnection else None)
                    delivery = (span is not None and span.reader is reader
                        and span.wasm_export in _DELIVERY_RUN_CONTROL_EXPORTS
                        and _delivery_read_baseline is not None
                        and span._reuse_sql_snapshot()
                        and (_projected_prewrite is not None and _projected_prewrite()
                             or span.delivery_read_baseline() is not None))
                    if (scan or inventory_only or required_current is None or not self._ordinary
                            or not (_readonly or delivery) or type(database) is not _SQLiteByteDatabase
                            or len(after) != 71 or not after.startswith('sha256:')
                            or any(unit not in '0123456789abcdef' for unit in after[7:])):
                        raise ValueError('Invalid original Saved Run header query')
                    header = database.read_header(self.namespaced_key('client_runs', after))
                    observation = None
                    if header is not None:
                        generation, extent = header
                        if (type(generation) is not int or not 0 <= generation < 2**63
                                or type(extent) is not int or not 0 < extent <= self._max_record_bytes):
                            raise LocalStorageError('Original Saved Run header is invalid')
                        if self._max_payload_bytes - copied < 4:
                            raise LocalStorageError('Local inventory inspection capacity exceeded')
                        observation = (after, StoredBytes(generation, extent.to_bytes(4, 'little')))
                        copied += 4
                elif namespace == _TASK_MATERIAL_COUNT:
                    if (scan or inventory_only or required_current is None
                            or not 1 <= len(after) <= 4
                            or any(unit not in '0123456789' for unit in after)
                            or len(after) > 1 and after[0] == '0'
                            or int(after) > _TASK_MATERIAL_COUNT_LIMIT):
                        raise ValueError('Invalid original Local Task material count query')
                    observation = None
                    if type(database) is _SQLiteByteDatabase and self._ordinary:
                        if copied >= self._max_payload_bytes:
                            raise LocalStorageError('Local inventory inspection capacity exceeded')
                        lower = self.namespaced_key(_TASK_MATERIAL_TABLE, ':')[:-1]
                        upper = lower[:-1] + ';'
                        matched = database.task_material_count_matches(lower, upper, int(after))
                        body = b'1' if matched else b'0'
                        copied += len(body)
                        observation = (after, StoredBytes(0, body))
                elif name_key_only:
                    if type(database) is not _SQLiteByteDatabase:
                        raise LocalStorageError('Original Local name key reader is unavailable')
                    selected = database.scan_name_key(lower, upper, inclusive=not after)
                    observation = None
                    if selected is not None:
                        key, generation, kind, extent = selected
                        if (type(key) is not str or not key.startswith(prefix)
                                or type(generation) is not int or generation < 0
                                or kind != 'blob' or type(extent) is not int
                                or not 0 < extent <= min(16384, self._max_record_bytes)):
                            raise LocalStorageError('Invalid retained Local name key')
                        logical = key[len(prefix):]
                        self._key(logical)
                        observation = (logical, StoredBytes(generation, b''))
                elif effect_point is not None:
                    if (original_snapshot is None or last_fenced_snapshot is None
                            or self._physical is not database or self._connection is not original_snapshot[0]
                            or self._connection.total_changes != last_fenced_snapshot[2]
                            or type(self._connection) is not _TrackedSQLiteConnection
                            or not self._connection.in_transaction
                            or self._connection._transaction_epoch != original_control_epoch):
                        raise LocalStorageError('Original Local Effect point snapshot changed')
                    observation = (after, StoredBytes(effect_point.generation, effect_point.payload))
                elif task_point and after in task_points:
                    observation = task_points[after]
                elif delivery_epoch is not None and lower in delivery_points:
                    observation = delivery_points[lower]
                else:
                    # A malformed empty logical key must be observed and refused,
                    # not silently excluded from the original namespace inventory.
                    limit = min(self._max_record_bytes, self._max_payload_bytes - copied)
                    if task_point:
                        limit = min(limit, _TASK_POINT_MAX_BYTES)
                    if namespace == _JOURNAL_NAME_TABLE:
                        limit = min(limit, 16384)
                    elif namespace == _JOURNAL_NAME_CONTROL:
                        limit = min(limit, 16)
                    row = self._physical.scan_range(lower, upper, limit,
                        inclusive=not after, exact=not scan)
                    observation = None
                    if row is not None:
                        key, generation, payload, kind, length = row
                        if (type(key) is not str or not key.startswith(prefix)
                                or type(generation) is not int or generation < 0
                                or type(payload) is not bytes or kind != 'blob'
                                or type(length) is not int or length != len(payload)):
                            raise LocalStorageError('Invalid retained Local inventory row')
                        logical = key[len(prefix):]
                        self._key(logical)
                        copied += len(payload)
                        observation = (logical, StoredBytes(generation, payload))
                    if task_point:
                        task_key = after[:-2]
                        task_points[after] = observation
                if inventory_only:
                    metadata_fence(reuse_snapshot=True)
                else:
                    fence(required_current, reuse_snapshot=required_current is not None)
                if task_point:
                    require_task_snapshot()
                if delivery_epoch is not None:
                    assert required_current is not None
                    if delivery_original_epoch(required_current) != delivery_epoch:
                        raise LocalStorageError('Original Local delivery point snapshot changed')
                    if (lower not in delivery_points and observation is not None
                            and len(delivery_points) < _DELIVERY_ORIGINAL_POINT_SLOTS
                            and len(observation[1].payload)
                                <= _DELIVERY_ORIGINAL_POINT_BYTES - delivery_point_bytes):
                        delivery_points[lower] = observation
                        delivery_point_bytes += len(observation[1].payload)
                if consume is None:
                    # No caller callback runs between the SQL read and return.
                    # The returned row is bounded immutable DATA, not current
                    # permission or a snapshot usable for a later operation.
                    return observation
                # The Host completes transfer into its reserved Core input and
                # returns the same input/output loan before requesting a row.
                if consume(observation) is not None:
                    raise ValueError('Invalid Local inventory consumer result')
                del observation
                fence(required_current, reuse_snapshot=required_current is not None)
                return None
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        def query_current(view: _NamespaceReader, mode: int, namespace: str,
                          key: str, required_current: Callable[[], object]
                          ) -> tuple[str, StoredBytes] | None:
            nonlocal failure
            try:
                check_frame(view)
                if (type(mode) is not int or mode not in (0, 1, _JOURNAL_NAME_KEY_SCAN)
                        or not callable(required_current)
                        or mode == _JOURNAL_NAME_KEY_SCAN and namespace != _JOURNAL_NAME_TABLE):
                    raise ValueError('Invalid original Local current query')
                # Exact DATA is fenced before physical acquisition or reuse and
                # before return. Arbitrary consumers keep their third fence.
                # Distinct current callbacks are still observed independently.
                return observe(namespace, key, None, scan=mode != 1,
                               required_current=required_current,
                               name_key_only=mode == _JOURNAL_NAME_KEY_SCAN)
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        def target_fence(required_current: Callable[[], object],
                         baseline: _ClosedReadBaseline | None = None) -> None:
            snapshot, statement_epoch = ((original_snapshot, original_statement_epoch)
                                         if baseline is None else baseline)
            fence(required_current, reuse_snapshot=True)
            if failure is not None:
                raise failure
            if (last_fenced_snapshot is None or last_fenced_snapshot != snapshot
                    or self._connection is not last_fenced_snapshot[0]
                    or self._connection._transaction_epoch != original_control_epoch
                    or self._connection._closed_statement_epoch != statement_epoch):
                raise LocalStorageError('Original Local target snapshot changed')

        def match_exact_rows(view: _NamespaceReader, originals: tuple[tuple[str, str, int, bytes], ...],
                             required_current: Callable[[], object]) -> int:
            nonlocal reading, failure, reads, copied
            entered = False
            try:
                check_frame(view)
                if (required_current is not current or view.match_exact_rows is not match_exact_rows
                        or type(originals) is not tuple
                        or not 1 <= len(originals) <= _PUBLICATION_FENCE_BATCH):
                    raise ValueError('Invalid original Local exact-row comparison')
                baseline = None
                if not _readonly:
                    span = self._connection._closed_invocation
                    if (_delivery_read_baseline is None or span is None
                            or span.reader is not view or not span._reuse_sql_snapshot()
                            or not span.supports_saved_census_read()):
                        raise ValueError('Invalid original Local delivery exact-row comparison')
                    baseline = closed_baseline(span)
                    if baseline is None:
                        raise LocalStorageError('Original Local delivery exact-row baseline is unavailable')
                expected = []
                extent = 0
                for namespace, key, revision, body in originals:
                    if (type(revision) is not int or not 0 <= revision < 2**63
                            or type(body) is not bytes):
                        raise ValueError('Invalid original Local exact row')
                    if len(body) > self._max_record_bytes:
                        return -41
                    extent += len(body)
                    expected.append((self.namespaced_key(namespace, key), revision, body))
                if (len(expected) > self._max_inspection_queries - reads
                        or extent > self._max_payload_bytes - copied):
                    return -41
                reading = entered = True
                target_fence(required_current, baseline)
                difference = database.first_exact_row_difference(tuple(expected), self._max_record_bytes)
                target_fence(required_current, baseline)
                if difference == 'malformed':
                    return -41
                if difference == 'changed':
                    return 0
                reads += len(expected)
                copied += extent
                return 1
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        def read_body_batch(view: _NamespaceReader, requests: tuple[_BodyTarget, ...],
                            capacity: int, required_current: Callable[[], object],
                            mode: int = _BODY_READ_EXACT,
                            publication_span: '_InvocationObservation | None' = None) -> bytes | bytearray:
            nonlocal failure, reading, reads, copied
            entered = False
            try:
                check_frame(view)
                if view.read_body_batch is not read_body_batch or type(mode) is not int or not 0 <= mode < 8:
                    raise ValueError('Invalid original Local body-batch frame')
                prepaid = bool(mode & _BODY_READ_PREPAID)
                mode &= _BODY_READ_PREPAID - 1
                initial_publication = mode == _BODY_READ_LOOKUP
                delivery = mode in (_BODY_READ_PREWRITE, _BODY_READ_STAGED)
                after_delivery_write = mode == _BODY_READ_STAGED
                baseline = None
                preparing_first = False
                maximum_targets = _TARGET_READ_KEYS
                if delivery:
                    span = self._connection._closed_invocation if publication_span is None else publication_span
                    if (span is None or not span._reuse_sql_snapshot()
                            or publication_span is None and span.reader is not view
                            or publication_span is not None and (
                                not database._publication or span.binding._publication is not self
                                or span.delivery_reader() is not view)
                            or span.wasm_export is None or _delivery_read_baseline is None):
                        raise ValueError('Invalid original Local staged delivery bundle frame')
                    preparing_first = not after_delivery_write and _first_delivery_prewrite
                    baseline = _delivery_read_baseline(span.wasm_export)
                    if after_delivery_write:
                        if baseline is None:
                            raise ValueError('Original Local staged delivery baseline is unavailable')
                        if span.saved_read_phase:
                            maximum_targets = _STAGED_DELIVERY_BODY_BUNDLE_KEYS
                    elif (baseline is not None or not (preparing_first or _terminal_prewrite)
                            or _projected_prewrite is None or not _projected_prewrite()):
                        raise ValueError('Invalid original Local delivery prewrite frame')
                elif not view.accepts_readonly_body_batch:
                    raise ValueError('Invalid original Local body-batch read-only frame')
                if (type(database) is not _SQLiteByteDatabase
                        or view.owner is not self
                        or required_current is not current
                        or type(capacity) is not int or not _PHYSICAL_BODY_CONTROL <= capacity <= _BODY_BUNDLE_MAX
                        or type(requests) is not tuple or not 0 < len(requests) <= maximum_targets):
                    raise ValueError('Invalid original Local body bundle')
                if len(requests) > self._max_inspection_queries - reads:
                    raise LocalStorageError('Local inventory inspection capacity exceeded')
                wanted = []
                keys: list[bytes] = []
                seen: set[str] = set()
                for namespace, key, limit in requests:
                    if (type(namespace) is not str or type(key) is not str
                            or type(limit) is not int or not 0 <= limit <= _BODY_BUNDLE_MAX):
                        raise ValueError('Invalid original Local body-bundle key')
                    if initial_publication and namespace != 'publication_contract':
                        span = self._connection._closed_invocation
                        if (span is None or span.reader is not view or not span.saved_read_phase
                                or namespace not in ('client_run_reference_index', 'public_index',
                                    'client_submitted_intents', 'client_runs', 'client_task_run_materials',
                                    'client_cancellations', 'client_cancel_originals')):
                            raise ValueError('Invalid original Local publication dependency target')
                    physical = self.namespaced_key(namespace, key)
                    if physical in seen:
                        raise ValueError('Repeated original Local body-bundle key')
                    seen.add(physical)
                    encoded = key.encode('utf-8')
                    keys.append(encoded)
                    wanted.append((physical, min(limit, self._max_record_bytes), len(encoded)))
                if preparing_first or len(requests) > _TARGET_READ_KEYS:
                    first_delivery = (preparing_first
                                      and tuple(target[0] for target in requests) ==
                                      ('delivery_attempt', 'result_read_grant_usage',
                                       'publication_contract', 'publication_contract',
                                       'publication_contract', 'delivery_record_head')
                                      and all(limit == 0 for _, _, limit in requests[2:]))
                    if not first_delivery and (len(requests) < 2
                            or preparing_first and len(requests) != 2
                            or requests[0][0] != 'publication_payload'
                            or requests[1][0] != 'publication_payload_allocation'
                            or requests[0][1] != requests[1][1]):
                        raise ValueError('Invalid original Local delivery payload targets')
                # Limit BLOB extraction before SQLite returns any bodies. A
                # second observation is available only when the caller's
                # window, rather than the original physical budget, was short.
                copy_room = self._max_payload_bytes - copied
                if copy_room < 0:
                    raise LocalStorageError('Over-budget original Local body batch')
                cap = capacity
                reading = entered = True
                target_fence(required_current, baseline)
                try:
                    rows = database.read_body_batch(
                        (), tuple(wanted), cap, body_capacity=copy_room, prepaid=prepaid)
                except _PhysicalBodyWindowUnfunded:
                    target_fence(required_current, baseline)
                    return _PHYSICAL_BODY_UNFUNDED_REPLY
                target_fence(required_current, baseline)
                if rows is None:
                    return _encode_physical_body_batch(None, (), cap)
                reads += len(requests)
                # A prefix can omit suffix rows, and absent rows transmit
                # no key or body. Check the actual payload quota separately.
                body_bytes = sum(_cast(int, row[3]) for row in rows if row[2] is not None)
                if body_bytes > copy_room:
                    raise LocalStorageError('Over-budget original Local body batch')
                response = _encode_physical_body_batch(rows, tuple(keys), cap)
                if _cast(int, rows[0][4]) <= cap:
                    copied += body_bytes
                return response
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        read_body_rows = (_readonly and original_control_epoch is not None
                          and original_statement_epoch is not None)

        def inventory_fence(required_current: Callable[[], object]) -> None:
            nonlocal reading
            reading = True
            try:
                fence(required_current, reuse_snapshot=True)
                if failure is not None:
                    raise failure
            finally:
                reading = False

        def validate_inventory(namespace: str, expected: tuple[tuple[str, bytes], ...]) -> int:
            self._capacity_name(namespace)
            if type(expected) is not tuple or len(expected) > 9:
                raise ValueError('Invalid original Local bounded inventory')
            previous = ''
            extent = 0
            for member in expected:
                if (type(member) is not tuple or len(member) != 2
                        or type(member[0]) is not str or member[0] <= previous
                        or type(member[1]) is not bytes
                        or len(member[1]) > self._max_record_bytes):
                    raise ValueError('Invalid original Local inventory member')
                self._key(member[0])
                previous = member[0]
                extent += len(member[1])
            return extent

        def inventory_plan(namespace: str, expected: tuple[tuple[str, bytes], ...],
                           remaining: int) -> _OrderedInventory:
            prefix = f'namespace:{len(namespace.encode("utf-8"))}:{namespace}:'
            originals = []
            for key, payload in expected:
                originals.append((self.namespaced_key(namespace, key), payload,
                                  min(self._max_record_bytes, remaining)))
                remaining -= len(payload)
            return prefix, prefix[:-1] + ';', tuple(originals), min(self._max_record_bytes, remaining)

        def require_inventory_match(issue: _InventoryIssue | None) -> None:
            if issue == 'row':
                raise LocalStorageError('Invalid retained Local inventory row')
            if issue == 'key':
                self._key('')
            if issue == 'incomplete':
                raise LocalStorageError('Original Local inventory membership is incomplete')
            if issue is not None:
                raise LocalStorageError('Original Local inventory membership changed')

        installation_inventory: tuple[_SQLiteSnapshot, bytes, tuple[tuple[str, bytes], ...]] | None = None
        adoption_inventory: tuple[_SQLiteSnapshot, int, bytes] | None = None

        def check_installation_inventory(view: _NamespaceReader, adoption: bytes,
                                         settings: tuple[tuple[str, bytes], ...],
                                         required_current: Callable[[], object],
                                         settings_first: bool) -> bool:
            nonlocal failure, reading, reads, copied, installation_inventory, adoption_inventory
            try:
                check_frame(view)
                if type(database) is not _SQLiteByteDatabase or required_current is not current:
                    raise ValueError('Foreign original Local installation inventory')
                adopt = (('adoption', adoption),)
                adopt_namespace, settings_namespace = 'client_local_adoption', 'client_local_settings'
                adopt_extent = validate_inventory(adopt_namespace, adopt)
                settings_extent = validate_inventory(settings_namespace, settings)
                remaining = self._max_payload_bytes - copied
                extent = adopt_extent + settings_extent
                queries = len(settings) + 3
                if not settings or queries > self._max_inspection_queries - reads or extent > remaining:
                    # Preserve the existing ordered, per-inventory admission
                    # when the two logical budgets do not fit together.
                    return False
                inventory_fence(required_current)
                snapshot = database._snapshot_identity()
                original = (snapshot, adoption, settings)
                covered = None if _metadata is None else _metadata.installation_matches
                if installation_inventory != original and (covered is None or not covered(adoption, settings)):
                    if settings_first:
                        first = inventory_plan(settings_namespace, settings, remaining)
                        second = inventory_plan(adopt_namespace, adopt, remaining - settings_extent)
                    else:
                        first = inventory_plan(adopt_namespace, adopt, remaining)
                        second = inventory_plan(settings_namespace, settings, remaining - adopt_extent)
                    reading = True
                    try:
                        issue = database.exact_installation_inventory(first, second)
                    finally:
                        reading = False
                    check_frame(view)
                else:
                    issue = None
                inventory_fence(required_current)
                require_inventory_match(issue)
                if database._snapshot_identity() != snapshot:
                    raise LocalStorageError('Original Local snapshot changed during inventory read')
                # Only successful, complete membership survives in THIS Reader.
                # Even on reuse, charge the original bounded logical reads and
                # recheck physical files with the existing current callback.
                installation_inventory = original
                if type(self._connection) is _TrackedSQLiteConnection:
                    adoption_inventory = (snapshot, self._connection._closed_statement_epoch, adoption)
                reads += queries
                copied += extent
                check_frame(view)
                return True
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        def check_inventory(view: _NamespaceReader, namespace: str,
                            expected: tuple[tuple[str, bytes], ...],
                            required_current: Callable[[], object]) -> None:
            nonlocal failure, reading, reads, copied, adoption_inventory
            try:
                check_frame(view)
                if not callable(required_current):
                    raise ValueError('Invalid original Local bounded inventory')
                extent = validate_inventory(namespace, expected)
                # Only this closed comparison on the original SQLite adapter
                # groups physical file observations. Every row still checks the
                # actual transaction/schema/metadata and the same IO budgets.
                # Arbitrary physical suppliers retain their per-query fences.
                grouped = type(database) is _SQLiteByteDatabase and required_current is current
                inventory_fence(required_current)
                candidate = None
                connection = self._connection
                if (grouped and database._ordinary_catalog
                        and type(connection) is _TrackedSQLiteConnection
                        and connection._closed_eligible()
                        and namespace == 'client_local_adoption' and len(expected) == 1
                        and expected[0][0] == 'adoption'):
                    candidate = (database._snapshot_identity(),
                                 connection._closed_statement_epoch, expected[0][1])
                    if candidate == adoption_inventory:
                        # A successful inventory in this Reader already checked
                        # the same bytes and the absence of any second row.
                        return
                    covered = None if _metadata is None else _metadata.adoption_matches
                    if (covered is not None and len(expected) + 1 <= self._max_inspection_queries - reads
                            and extent <= self._max_payload_bytes - copied and covered(expected[0][1])):
                        # The existing metadata comparison proved this complete
                        # inventory. Retain the original reader's logical charge.
                        adoption_inventory = candidate
                        reads += len(expected) + 1
                        copied += extent
                        check_frame(view)
                        return
                remaining = self._max_payload_bytes - copied
                if (grouped and expected and namespace in ('client_local_adoption', 'client_local_settings')
                        and original_snapshot is not None
                        and type(original_snapshot[0]) is _TrackedSQLiteConnection
                        and original_snapshot[0]._closed_eligible()
                        and len(expected) + 1 <= self._max_inspection_queries - reads
                        and extent <= remaining):
                    reading = True
                    try:
                        issue = database.exact_ordered_inventory(*inventory_plan(namespace, expected, remaining))
                    finally:
                        reading = False
                    check_frame(view)
                    inventory_fence(required_current)
                    require_inventory_match(issue)
                    reads += len(expected) + 1
                    copied += extent
                    check_frame(view)
                    if (candidate is not None and database._snapshot_identity() == candidate[0]
                            and connection._closed_statement_epoch == candidate[1]):
                        adoption_inventory = candidate
                    return
                cursor = ''
                for key, payload in expected:
                    found = observe(namespace, cursor, None, scan=True,
                                    required_current=required_current, inventory_only=grouped)
                    if failure is not None:
                        raise failure
                    if (found is None or found[0] != key or found[1].generation != 0
                            or found[1].payload != payload):
                        raise LocalStorageError('Original Local inventory membership changed')
                    cursor = key
                trailing = observe(namespace, cursor, None, scan=True,
                                   required_current=required_current, inventory_only=grouped)
                if failure is not None:
                    raise failure
                if trailing is not None:
                    raise LocalStorageError('Original Local inventory membership is incomplete')
                # No immutable row leaves this scope and no caller-supplied
                # consumer runs here. A changed file/schema or swallowed failure
                # refuses before any subsequent Core decision or callback.
                check_frame(view)
                inventory_fence(required_current)
                check_frame(view)
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure

        def journal_schema(view: _NamespaceReader, required_current: Callable[[], object]) -> None:
            nonlocal failure, reading, reads
            entered = False
            try:
                check_frame(view)
                if not callable(required_current):
                    raise ValueError('Invalid original Journal schema current')
                if reads >= self._max_inspection_queries:
                    raise LocalStorageError('Local inventory inspection capacity exceeded')
                reading = entered = True
                fence(required_current, reuse_snapshot=True)
                if type(database) is not _SQLiteByteDatabase:
                    raise ValueError('Original Journal physical catalog is unavailable')
                value = database._journal_schema()
                reads += 1
                fence(required_current, reuse_snapshot=True)
                if failure is not None:
                    raise failure
                if value is not None:
                    raise ValueError('Invalid original Journal catalog check result')
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        def read_reserved_capacity(view: _NamespaceReader, namespace: str,
                                   key: str) -> CapacityReservation | None:
            # The guest already observed the bounded record on this Reader.
            # This port supplies only the physical reservation for that record.
            nonlocal reading, reads, failure
            entered = False
            try:
                check_frame(view)
                self._capacity_name(namespace)
                self._capacity_name(key)
                if (not _readonly or view.read_reserved_capacity is not read_reserved_capacity
                        or self._physical is not database):
                    raise ValueError('Invalid original Local reserved capacity read')
                if reads >= self._max_inspection_queries:
                    raise LocalStorageError('Local inventory inspection capacity exceeded')
                reading = entered = True
                fence(reuse_snapshot=True)
                capacity = self._read_capacity_locked(namespace, key)
                reads += 1
                fence(reuse_snapshot=True)
                return capacity
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        def observe_publication_evidence_usage(view: _NamespaceReader, holder: int, scope: str,
                                               max_entries: int, max_body_bytes: int) -> tuple[int, int]:
            nonlocal reading, reads, failure
            entered = False
            try:
                check_frame(view)
                if (_projected_delivery_write is None
                        or view._projected_delivery_write is not _projected_delivery_write
                        or reads >= self._max_inspection_queries):
                    raise LocalStorageError('Original Publication evidence inspection is unavailable')
                reading = entered = True
                fence(reuse_snapshot=True)
                observed = _projected_delivery_write.observe_evidence_usage(
                    holder, scope, max_entries, max_body_bytes)
                reads += 1
                fence(reuse_snapshot=True)
                return observed
            except BaseException as error:
                if failure is None:
                    failure = error
                raise failure
            finally:
                if entered:
                    reading = False

        def scan_after(namespace: str, after: str, consume: _NamespaceConsumer) -> None:
            observe(namespace, after, consume, scan=True)

        def read(namespace: str, key: str, consume: _NamespaceConsumer) -> None:
            observe(namespace, key, consume, scan=False)

        try:
            fence()
            closed_reader = (closed_phase and type(self) is LocalByteStore
                and original_snapshot is not None
                and type(original_snapshot[0]) is _TrackedSQLiteConnection
                and original_snapshot[0]._closed_eligible())
            reader = _NamespaceReader(
                scan_after=scan_after, read=read,
                owner=self, current=current_snapshot, check_fences=check_fences,
                check_fences_and_current=check_fences_and_current,
                check_frame=check_frame, query_current=query_current,
                read_reserved_capacity=read_reserved_capacity if _readonly else None,
                journal_schema=journal_schema, check_inventory=check_inventory,
                check_installation_inventory=(check_installation_inventory if closed_reader
                    and self._ordinary and type(database) is _SQLiteByteDatabase
                    and database._ordinary_catalog else None),
                check_unchanged=(check_unchanged if original_snapshot is not None
                    and type(original_snapshot[0]) is _TrackedSQLiteConnection else None),
                read_stamp=read_stamp if _stamp is not None else None,
                entered_serial=_entered,
                stamped_write_serial=_stamp[2] if _stamp is not None else -1,
                epoch_fence=_epoch_fence,
                publication_predecessor=publication_predecessor if closed_reader and writer is not None else None,
                _invocation_check=invocation_check if closed_reader else None,
                _invocation_candidate=invocation_candidate if closed_reader else None,
                _projected_prewrite=_projected_prewrite if closed_reader or _journal_prewrite else None,
                _delivery_read_baseline=_delivery_read_baseline if closed_reader else None,
                _projected_delivery_write=_projected_delivery_write if closed_reader else None,
                observe_publication_evidence_usage=(observe_publication_evidence_usage
                    if closed_reader and _projected_delivery_write is not None else None),
                accepts_readonly_body_batch=read_body_rows and type(database) is _SQLiteByteDatabase,
                read_body_batch=(read_body_batch if type(database) is _SQLiteByteDatabase and
                    (read_body_rows or (closed_reader and _delivery_read_baseline is not None)) else None),
                match_exact_rows=(match_exact_rows if type(database) is _SQLiteByteDatabase
                    and (read_body_rows or (closed_reader
                         and _delivery_read_baseline is not None)) else None))
            result = inspect(reader) if inspect is not None else None
            if failure is not None:
                raise failure
            if result is not None or (reads == 0 and not stamp_read):
                raise ValueError('Incomplete Local physical inventory inspection')
            fence()
        finally:
            active = False
            installation_inventory = None
            adoption_inventory = None
            task_points.clear()
            delivery_points.clear()

    def inspect_publication_projected_attached(
            self, inspect: Callable[[_PublicationRows], object],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...], *,
            current: Callable[[], object]) -> None:
        self._inspect_publication_projected(inspect, originals, current=current)

    def inspect_publication_projected_inspected(
            self, inspect: Callable[[_PublicationRows], object],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...],
            fences: tuple[ByteFence, ...], *,
            namespace: Callable[[_NamespaceReader, Callable[[], None]], object],
            current: Callable[[], object],
            before_lookup: Callable[[], object],
            _before_row: Callable[[_NamespaceReader], object] | None = None,
            _effect_points: tuple[ByteFence, ...] = ()) -> None:
        """Borrow typed current and raw Core-issued keys in the same read TX.

        The namespace supplier wraps the entire original index/request/attempt
        inspection, not a prior read or cached permission. Physical current and
        metadata/epoch fences are checked outside that borrowed Core frame as
        well. Query failure never becomes absence or a durable publication ACK.
        """
        if (not callable(namespace) or not callable(current)
                or _before_row is not None and not callable(_before_row)):
            raise ValueError('Invalid Local publication current namespace supplier')
        fences = (*fences, *_effect_points)
        self._validate_metadata_fences(fences, ())
        self._validate_effect_publication_points(_effect_points, fences)
        self._inspect_publication_projected(
            inspect, originals, current=before_lookup, namespace=namespace,
            fences=fences, physical_current=current, row_current=_before_row,
            _effect_points=_effect_points)

    def _inspect_publication_projected(
            self, inspect: Callable[[_PublicationRows], object],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...], *,
            current: Callable[[], object],
            namespace: Callable[[_NamespaceReader, Callable[[], None]], object] | None = None,
            fences: tuple[ByteFence, ...] = (),
            physical_current: Callable[[], object] | None = None,
            row_current: Callable[[_NamespaceReader], object] | None = None,
            _effect_points: tuple[ByteFence, ...] = ()) -> None:
        """Transport bounded original-key reads under one physical snapshot.

        The trusted Host holds Core, then File, before this Store lock. It
        supplies each key from the original Core scope or stored-contract
        projection, and forwards the raw row synchronously to that Owner. No
        candidate-byte equality, scope parsing, content comparison or commit
        decision happens here. A missing row is only a physical observation;
        query/fence/cleanup failures raise instead of becoming NotFound.

        current must recheck the original six facts and independent publisher
        port, returning None only on success. It runs before lookup, before
        consumption and before returning from the snapshot. The callback is not
        an authorization supplier. Original fences/capacity are checked in this
        same snapshot; no replacement or replay follows a failure. An exact
        installed inspection may use its own physical check around raw row
        transport. The same publication Request is checked at entry and exit.

        Each consumer finishes the same output/input loan's required transfer
        and cleanup before returning None. It must not retain the borrowed row
        outside its reserved Core input. Failure retains that original loan in
        its caller. SQLite/Python workspace, original fences and simultaneously
        retained Core inputs are separately accounted by the Host. This method
        neither releases those resources nor acknowledges a publication.

        The selected inspection-work limit bounds queries, including repeats;
        the existing store byte limit bounds cumulative copies independently.
        Point reads copy one row. The two dependent contracts fit one bounded copy.
        A captured reader cannot be used later, concurrently or recursively.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid Local publication inspection callback')
        self._validate_originals(originals, set())
        with self._lock:
            self._open()
            database = self._physical
            database.begin_read()
            active = True
            reading = False
            thread = get_ident()
            reads = copied = 0
            failure: BaseException | None = None
            namespace_reader: _NamespaceReader | None = None

            def fence(check: Callable[[], object]) -> None:
                if not originals_match(False):
                    raise LocalStorageError('Original Local publication observation changed')
                if check() is not None:
                    raise ValueError('Invalid Local publication current callback result')
                if not originals_match(False):
                    raise LocalStorageError('Original Local publication observation changed')

            def check_row() -> object:
                if row_current is None:
                    return current()
                if namespace_reader is None:
                    raise ValueError('Original publication row check has no namespace reader')
                return row_current(namespace_reader)

            def read(key: str, consume: Callable[[StoredBytes | None], object]) -> None:
                nonlocal reading, reads, copied, failure
                entered = False
                try:
                    if (not active or reading or get_ident() != thread
                            or failure is not None):
                        raise ValueError('Local publication snapshot reader is not active')
                    self._key(key)
                    if not callable(consume):
                        raise ValueError('Invalid Local publication observation consumer')
                    if reads >= self._max_inspection_queries:
                        raise LocalStorageError('Local publication inspection capacity exceeded')
                    reading = entered = True
                    fence(check_row)
                    # Bound the cumulative copy before SQLite fetches a BLOB.
                    row = self._read_bytes_locked(
                        key, max_bytes=self._max_payload_bytes - copied)
                    reads += 1
                    if row is not None:
                        copied += len(row.payload)
                    fence(check_row)
                    if consume(row) is not None:
                        raise ValueError('Invalid Local publication observation consumer result')
                    del row
                    fence(check_row)
                except BaseException as error:
                    failure = error
                    raise
                finally:
                    if entered:
                        reading = False

            def read_dependencies(
                    keys: tuple[str, str],
                    consume: Callable[[tuple[StoredBytes | None, StoredBytes | None]], object]) -> None:
                nonlocal reading, reads, copied, failure
                entered = False
                try:
                    if (not active or reading or get_ident() != thread or failure is not None
                            or type(database) is not _SQLiteByteDatabase
                            or type(keys) is not tuple or len(keys) != 2 or keys[0] == keys[1]
                            or not callable(consume)):
                        raise ValueError('Invalid original publication dependency read')
                    for key in keys:
                        self._key(key)
                    if self._max_inspection_queries - reads < 2:
                        raise LocalStorageError('Local publication inspection capacity exceeded')
                    reading = entered = True
                    fence(check_row)
                    limit = min(self._max_payload_bytes - copied, 65536)
                    key_bytes = [len(key.encode('utf-8')) for key in keys]
                    overhead = _PHYSICAL_BODY_CONTROL + 2 * _PHYSICAL_BODY_SLOT + sum(key_bytes)
                    targets = tuple((key, min(self._max_record_bytes, limit), key_size)
                                    for key, key_size in zip(keys, key_bytes, strict=True))
                    rows = database.read_body_batch((), targets, overhead + limit, body_capacity=limit)
                    reads += 2
                    values: list[StoredBytes | None] = []
                    if rows is None:
                        raise LocalStorageError('Original publication dependency read unexpectedly guarded')
                    for expected, row in enumerate(rows):
                        ordinal, state, revision, extent, required, body = row
                        if (type(ordinal) is not int or ordinal != expected
                                or type(required) is not int
                                or not _PHYSICAL_BODY_CONTROL + _PHYSICAL_BODY_SLOT <= required <= overhead + limit):
                            raise LocalStorageError('Invalid bounded publication dependency row')
                        if state == _BODY_MISSING and (revision, extent, body) == (None, None, None):
                            values.append(None)
                        elif (state == _BODY_PRESENT and type(revision) is int and 0 <= revision < 2**63
                                and type(body) is bytes and type(extent) is int and extent == len(body)):
                            values.append(StoredBytes(revision, body))
                        else:
                            raise LocalStorageError('Invalid original publication dependency row')
                    if len(values) != 2:
                        raise LocalStorageError('Incomplete original publication dependency read')
                    copied += sum(len(row.payload) for row in values if row is not None)
                    fence(check_row)
                    if consume((values[0], values[1])) is not None:
                        raise ValueError('Invalid synchronous publication dependency consumer result')
                    fence(check_row)
                except BaseException as error:
                    if failure is None:
                        failure = error
                    raise failure
                finally:
                    if entered:
                        reading = False

            try:
                metadata = self._observe_namespace_fences(fences)
                originals_match = self._observe_transaction_fence(
                    lambda: self._originals_match_locked(originals))
                consumed = complete = False
                consumption_failure: BaseException | None = None

                def consume_all() -> None:
                    nonlocal consumed, complete, consumption_failure
                    try:
                        if consumed:
                            raise ValueError('Original Local inspection was already consumed')
                        consumed = True
                        fence(current)
                        result = inspect(_PublicationRows(read, read_dependencies))
                        # A caught query/consumer/permission failure stays failed.
                        if failure is not None:
                            raise failure
                        if result is not None or reads == 0:
                            raise ValueError('Incomplete Local publication inspection')
                        fence(current)
                        complete = True
                    except BaseException as error:
                        consumption_failure = error
                        raise

                if namespace is None:
                    consume_all()
                else:
                    def consume_namespace(reader: _NamespaceReader) -> object:
                        nonlocal namespace_reader
                        namespace_reader = reader
                        try:
                            return namespace(reader, consume_all)
                        finally:
                            namespace_reader = None

                    self._inspect_namespace_locked(
                        consume_namespace, fences, physical_current,
                        _readonly=True, _effect_points=_effect_points,
                        _metadata=metadata)
                if consumption_failure is not None:
                    raise consumption_failure
                if not complete:
                    raise ValueError('Incomplete original Local publication current inspection')
                self._fenced_current(physical_current)
                if fences and not metadata.matches(False):
                    raise LocalStorageError('Original Local publication metadata changed')
            except BaseException:
                database.cleanup_read()
                raise
            else:
                # Read-only transaction end, never a Store commit or durable ACK.
                # Failure leaves this same connection pending; no automatic retry.
                database.finish_read()
            finally:
                active = False

    def compare_exchange_projected_attached(
            self, count: int,
            project: Callable[[int, Callable[[ByteWrite], None]], object],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...], *,
            before_commit: Callable[[], object]) -> tuple[int, ...] | None:
        """Consume one borrowed opaque projection at a time, in one transaction.

        The trusted Host supplies the original Core count and calls the consumer
        exactly once for each ordinal while its output loan is live. The
        consumer copies that one write into SQLite synchronously; the Host must
        finish the same loan's cleanup before project returns. Cleanup failure
        must raise, retaining the original handle/reservation outside this Store.

        The Host first obtains original full-chain validation/current authority.
        before_commit then calls the original current publisher Owner port after
        all projection cleanup, before COMMIT. It must return None only after
        that port succeeds; refusal/unknown raises. This callback is not itself
        authorization evidence. Core still owns ACK and uncertainty decisions.

        Original payload bytes/generations/capacity are fenced before production
        and again before COMMIT. Any prefix is uncommitted; conflict rolls it
        back, failure propagates without retry, and lost ACK is not replay
        permission. No metadata payload list is retained here. Per-record/store
        limits are unchanged; the Host separately accounts original fences,
        live projection bytes, key/generation descriptors and SQLite workspace.
        """
        return self._projected_attached(
            count, project, originals, before_commit=before_commit, reuse_identical=False)

    def store_publication_projected_attached(
            self, count: int,
            project: Callable[[int, Callable[[ByteWrite], None]], object],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...], *,
            before_commit: Callable[[], object]) -> tuple[int, ...] | None:
        """Insert original publication bytes, reusing only byte-identical records.

        The trusted Host supplies Core-issued immutable contract/schema addresses
        and the scoped index reference. Each original occurrence is consumed and
        cleaned up, even when an identity was already stored. Existing bytes are
        never overwritten or normalized; mismatch rolls back the entire prefix.
        No expected CAS generation is accepted on this insert-only path.

        An existing index with different bytes is a physical conflict. Core must
        inspect the actually stored index and validate its full chain separately;
        this adapter does not compare committed content or choose an index.
        Returned generations are physical observations, never a publication ACK.
        All original/current fences and cleanup rules of the projected transaction
        apply. The Host reserves the bounded equality copy and SQLite workspace.
        """
        return self._projected_attached(
            count, project, originals, before_commit=before_commit, reuse_identical=True)

    def compare_exchange_projected_inspected(
            self, count: int,
            project: Callable[[int, Callable[[ByteWrite], None]], object],
            originals: tuple[tuple[ByteFence, CapacityReservation], ...],
            fences: tuple[ByteFence, ...], *,
            inspect: Callable[[_NamespaceReader, Callable[[], None]], object],
            current: Callable[[], object],
            before_commit: Callable[[], object], _sdk_delivery_prewrite: bool = False,
            _sdk_terminal_precommit: bool = False,
            _sdk_first_evidence: bool = False) -> tuple[int, ...] | None:
        """Apply Core's original CAS under this same write/current snapshot.

        This reuses the existing projected transaction and generation checks.
        Core selects each key/body/expected revision; the physical return is
        neither grant usage, delivery completion nor COMMIT acknowledgement.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid Local projected CAS inspection')
        if _sdk_terminal_precommit and (not _sdk_delivery_prewrite or count not in (2, 3)):
            raise ValueError('Invalid Local Saved terminal Store projection')
        if _sdk_first_evidence and (not _sdk_delivery_prewrite or count != 7 or _sdk_terminal_precommit):
            raise ValueError('Invalid Local SDK first delivery projection')
        self._validate_metadata_fences(fences, ())
        return self._projected_attached(
            count, project, originals, before_commit=before_commit,
            reuse_identical=False, fences=fences, inspect=inspect, current=current,
            _sdk_delivery_prewrite=_sdk_delivery_prewrite,
            _sdk_terminal_precommit=_sdk_terminal_precommit,
            _sdk_first_evidence=_sdk_first_evidence)

    def compare_exchange_journal_projected_inspected(
            self, count: int,
            project: Callable[[int, Callable[[ByteWrite], None]], object],
            fences: tuple[ByteFence, ...], *,
            inspect: Callable[[_NamespaceReader, Callable[[], None]], object],
            current: Callable[[], object],
            before_commit: Callable[[], object], _guest_prewrite: bool = False) -> tuple[int, ...] | None:
        """Apply one bounded Journal projection under actual adopted metadata fences."""
        if not fences or not callable(inspect) or not callable(current):
            raise ValueError('Original Local projected Journal requires physical current and fences')
        self._validate_metadata_fences(fences, ())
        return self._projected_attached(
            count, project, (), before_commit=before_commit,
            reuse_identical=False, fences=fences, inspect=inspect, current=current,
            _journal_projection=True, _journal_prewrite=_guest_prewrite)

    def store_publication_projected_inspected(
            self, count: int,
            project: _PublicationWindowProject,
            originals: tuple[tuple[ByteFence, CapacityReservation], ...],
            fences: tuple[ByteFence, ...], *,
            inspect: Callable[[_NamespaceReader, Callable[[], None]], object],
            current: Callable[[], object],
            before_commit: Callable[[], object],
            _effect_points: tuple[ByteFence, ...] = (),
            _publication_index_ordinal: int | None = None) -> tuple[int, ...] | None:
        """Borrow this same write transaction for the existing current Owner.

        The trusted Host enters its original Core/File locks first and wraps
        consume() with its existing typed-current namespace supplier. Core
        projections and the independent publisher callback then use that exact
        SQLite snapshot, not a prior grant/Bool. No inspection or projection can
        acknowledge COMMIT. An attempted COMMIT failure keeps the same Store
        Unknown and is never retried here.
        """
        if not callable(inspect) or not callable(current):
            raise ValueError('Invalid Local projected current inspection')
        self._validate_metadata_fences(fences, ())
        self._validate_effect_publication_points(_effect_points, fences)
        if _publication_index_ordinal is not None and (
                type(count) is not int or type(_publication_index_ordinal) is not int
                or _publication_index_ordinal != count - 1):
            raise ValueError('Invalid original Local publication index position')
        return self._projected_attached(
            count, None, originals, before_commit=before_commit,
            reuse_identical=True, fences=fences, inspect=inspect, current=current,
            _effect_points=_effect_points, _publication_index_ordinal=_publication_index_ordinal,
            _publication_project=project)

    def _validate_effect_publication_points(
            self, _effect_points: tuple[ByteFence, ...], fences: tuple[ByteFence, ...]) -> None:
        if _effect_points:
            if (type(_effect_points) is not tuple or len(_effect_points) != 2
                    or any(not any(selected is original for original in fences) for selected in _effect_points)
                    or type(self._physical) is not _SQLiteByteDatabase):
                raise ValueError('Invalid original Local Effect publication points')
            run, ledger = _effect_points
            prefix = f'namespace:{len("client_runs")}:client_runs:'
            key = run.key.removeprefix(prefix)
            if (len(key) != 71 or not key.startswith('sha256:')
                    or any(ch not in '0123456789abcdef' for ch in key[7:])
                    or run.key != self.namespaced_key('client_runs', key)
                    or ledger.key != self.namespaced_key('client_effect_custody', key)
                    or not 5 < run.generation or run.generation != 5 + ledger.generation
                    or ledger.generation % 3 != 0 or ledger.generation <= 0):
                raise ValueError('Foreign original Local Effect publication points')

    def _projected_attached(
            self, count: int,
            project: Callable[[int, Callable[[ByteWrite], None]], object] | None,
            originals: tuple[tuple[ByteFence, CapacityReservation], ...], *,
            before_commit: Callable[[], object], reuse_identical: bool,
            fences: tuple[ByteFence, ...] = (),
            inspect: Callable[[_NamespaceReader, Callable[[], None]], object] | None = None,
            current: Callable[[], object] | None = None,
            _sdk_delivery_prewrite: bool = False,
            _sdk_terminal_precommit: bool = False, _journal_projection: bool = False,
            _journal_prewrite: bool = False,
            _sdk_first_evidence: bool = False,
            _effect_points: tuple[ByteFence, ...] = (),
            _publication_index_ordinal: int | None = None,
            _publication_project: _PublicationWindowProject | None = None) -> tuple[int, ...] | None:
        if (type(count) is not int or not 1 <= count <= self._max_records
                or (project is None) == (_publication_project is None)
                or (project is not None and not callable(project))
                or (_publication_project is not None and (not reuse_identical or not callable(_publication_project)))
                or not callable(before_commit)):
            raise ValueError('Invalid Local physical projection batch')
        if _journal_projection:
            if (originals != () or not fences or inspect is None or current is None
                    or reuse_identical or _sdk_delivery_prewrite or _sdk_terminal_precommit
                    or _sdk_first_evidence or _journal_prewrite and count != 1):
                raise ValueError('Invalid original Local projected Journal boundary')
        else:
            self._validate_originals(originals, set())
        original_keys = {fence.key for fence, _ in originals} | {fence.key for fence in fences}
        with self._lock:
            self._open()
            database = self._physical
            direct_delivery_cas = ((_sdk_first_evidence or _sdk_terminal_precommit)
                                   and self._ordinary and type(database) is _SQLiteByteDatabase
                                   and database._ordinary_catalog and database._retained_limits is None)
            commit_attempted = commit_confirmed = False
            try:
                self._begin_sqlite_write(database)
                metadata = self._observe_namespace_fences(fences)
                self._fenced_current(current)
                if fences and not metadata.matches(False):
                    raise LocalStorageError('Original Local publication metadata changed')
                if not self._originals_match_locked(originals):
                    raise _PhysicalWriteConflict()
                batch_bytes = 0
                generations: list[int] = []
                keys: set[str] = set()
                thread = get_ident()
                delivery_baseline: _ClosedReadBaseline | None = None
                validating_delivery = False
                delivery_export = None
                delivery_offer: tuple[int, _JournalMutationGroup] | None = None
                evidence_scope: tuple[int, str] | None = None
                reservation_changes: int | None = 0 if _sdk_terminal_precommit else None
                staged_returned = False
                initial_write = (database._snapshot_identity()
                    if direct_delivery_cas and database._publication
                    and type(database._connection) is _TrackedSQLiteConnection
                    and database._connection._closed_eligible() else None)
                if _sdk_first_evidence:
                    delivery_export = _FIRST_STORAGE_VALIDATION_EXPORT
                elif _sdk_terminal_precommit:
                    delivery_export = _TERMINAL_STORAGE_EXPORT

                def delivery_read_baseline(export_name: str) -> _ClosedReadBaseline | None:
                    if (export_name == _SAVED_READER_FACTS_EXPORT
                            or validating_delivery and export_name == delivery_export):
                        return delivery_baseline
                    return None

                def capture_delivery_baseline() -> _ClosedReadBaseline | None:
                    connection = self._connection
                    if (type(database) is not _SQLiteByteDatabase
                            or type(connection) is not _TrackedSQLiteConnection
                            or database._connection is not connection or not connection._closed_eligible()):
                        return None
                    epoch = connection._closed_statement_epoch
                    snapshot = database._snapshot_identity()
                    if (0 <= epoch < 2**63 and connection._closed_statement_epoch == epoch
                            and connection._closed_eligible()):
                        return snapshot, epoch
                    return None

                def original_delivery_write() -> _SQLiteSnapshot:
                    if (initial_write is None or get_ident() != thread
                            or self._physical is not database or self._connection is not initial_write[0]
                            or not self._connection.in_transaction
                            or type(self._connection) is not _TrackedSQLiteConnection
                            or not self._connection._closed_eligible()
                            or self._connection._transaction_epoch != initial_write[1]):
                        raise LocalStorageError('Original Publication writer is unavailable')
                    return initial_write

                def observe_evidence_usage(holder: int, scope: str, max_entries: int,
                                           max_body_bytes: int) -> tuple[int, int]:
                    nonlocal evidence_scope
                    snapshot = original_delivery_write()
                    if (not _sdk_first_evidence or type(database) is not _SQLiteByteDatabase
                            or consumed or holder <= 0 or evidence_scope is not None or delivery_offer is not None
                            or self._connection.total_changes != snapshot[2]):
                        raise LocalStorageError('Original Publication evidence inventory is unavailable')
                    observed = database.publication_read_evidence_scope_usage(scope, max_entries, max_body_bytes)
                    original_delivery_write()
                    if self._connection.total_changes != snapshot[2]:
                        raise LocalStorageError('Original Publication evidence inventory changed')
                    evidence_scope = holder, scope
                    return observed

                def bind_delivery_offer(holder: int, proposal: _JournalMutationGroup) -> int:
                    nonlocal delivery_offer
                    snapshot = original_delivery_write()
                    reservation = proposal.evidence_reservation
                    if (consumed or delivery_offer is not None or holder <= 0
                            or len(proposal.writes) != count
                            or self._connection.total_changes != snapshot[2]):
                        raise LocalStorageError('Changed original Publication mutation offer')
                    if _sdk_first_evidence:
                        if (reservation is None or reservation.max_objects != self._max_records
                                or evidence_scope != (holder, reservation.scope)):
                            raise LocalStorageError('Changed original Publication mutation offer')
                    elif reservation is not None or evidence_scope is not None:
                        raise LocalStorageError('Unexpected original terminal reservation')
                    delivery_offer = holder, proposal
                    return snapshot[1]

                def check_applied_delivery_write() -> _SQLiteSnapshot:
                    snapshot = original_delivery_write()
                    if (len(generations) != count or reservation_changes is None
                            or self._connection.total_changes != snapshot[2] + count + reservation_changes):
                        raise LocalStorageError('Original Publication applied mutations changed')
                    return snapshot

                def staged_delivery_receipt(holder: int, serial: int) -> tuple[tuple[int, ...], int]:
                    nonlocal staged_returned
                    snapshot = check_applied_delivery_write()
                    if (not validating_delivery or staged_returned or delivery_offer is None
                            or delivery_offer[0] != holder or serial != snapshot[1]):
                        raise LocalStorageError('Original Publication applied mutation receipt is unavailable')
                    staged_returned = True
                    return tuple(generations), 0

                delivery_write = (_ProjectedDeliveryWrite(observe_evidence_usage, bind_delivery_offer,
                                                           staged_delivery_receipt)
                                  if initial_write is not None else None)

                def consume_ordinal(
                        ordinal: int, take: Callable[[Callable[[ByteWrite], None]], object]) -> None:
                    nonlocal batch_bytes
                    active = True
                    delivered = False
                    failure: BaseException | None = None
                    blocked_index_key: str | None = None

                    def consume(write: ByteWrite) -> None:
                        nonlocal delivered, failure, batch_bytes
                        nonlocal delivery_baseline, blocked_index_key
                        try:
                            if not active or get_ident() != thread or delivered:
                                raise ValueError('Local physical projection consumer is not active')
                            if (_sdk_terminal_precommit
                                    and type(self._connection) is _TrackedSQLiteConnection
                                    and self._connection._closed_invocation is not None):
                                purpose = 'Terminal' if _sdk_terminal_precommit else 'Evidence'
                                raise LocalStorageError(
                                    f'{purpose} writes require the original prewrite invocation to return')
                            if delivery_offer is not None and delivery_offer[1].writes[ordinal] is not write:
                                raise LocalStorageError('Changed original Publication mutation ordinal')
                            # End the old observation before entering physical CAS.
                            delivery_baseline = None
                            self._exchange_write_keys((write,))
                            if (write.key in original_keys
                                    or (not reuse_identical and write.key in keys)):
                                raise ValueError('Duplicate or original Local physical projection key')
                            first_evidence = _sdk_first_evidence and ordinal == 0
                            evidence_namespace = _EVIDENCE_RESERVATION_NAMESPACE
                            if first_evidence and (write.expected_generation is not None or not write.key.startswith(
                                    f'namespace:{len(evidence_namespace)}:{evidence_namespace}:')):
                                raise ValueError('Invalid Local SDK read evidence position')
                            reusable = reuse_identical
                            if reusable and write.expected_generation is not None:
                                raise ValueError('Publication physical projection is insert-only')
                            publication_index = ordinal == _publication_index_ordinal
                            if publication_index:
                                prefix = 'namespace:12:public_index:'
                                suffix = write.key.removeprefix(prefix)
                                if (write.key in keys or len(suffix) != 64
                                        or not write.key.startswith(prefix)
                                        or any(ch not in '0123456789abcdef' for ch in suffix)
                                        or not _physical_publication_index_pointer(write.payload)):
                                    raise ValueError('Invalid original Local publication index projection')
                            # The strict SQLite INSERT and generation-qualified
                            # UPDATE report the actual CAS result at this position.
                            # Only retained evidence needs an earlier byte equality.
                            observe_previous = reusable or not direct_delivery_cas
                            existing = database.read_header(write.key) if observe_previous else None
                            if reusable and existing is not None:
                                # Bound the stored equality copy before fetching bytes.
                                # This does not validate any Core identity or chain.
                                if existing[1] > self._max_record_bytes:
                                    raise LocalStorageError('Local physical payload capacity exceeded')
                                if existing[1] != len(write.payload):
                                    raise _PhysicalWriteConflict()
                                batch_bytes += existing[1]
                                if batch_bytes > self._max_payload_bytes:
                                    raise LocalStorageError('Local physical payload capacity exceeded')
                                stored = self._read_bytes_locked(write.key)
                                if stored is None or stored.payload != write.payload:
                                    if (publication_index and stored is not None
                                            and existing[0] == stored.generation == 0
                                            and _physical_publication_index_pointer(stored.payload)):
                                        # Return the borrowed projection before stopping the
                                        # transaction. No row generation is recorded.
                                        blocked_index_key = write.key
                                        delivered = True
                                        return
                                    raise _PhysicalWriteConflict()
                                del stored
                                keys.add(write.key)
                                generations.append(existing[0])
                                delivered = True
                                return
                            if observe_previous and (
                                    (existing is None) != (write.expected_generation is None)
                                    or (existing is not None and existing[0] != write.expected_generation)):
                                raise _PhysicalWriteConflict()
                            generation = 0 if write.expected_generation is None else write.expected_generation + 1
                            batch_bytes += len(write.payload)
                            if batch_bytes > self._max_payload_bytes:
                                raise LocalStorageError('Local physical payload capacity exceeded')
                            actual = database.write_record(write.key, write.expected_generation, write.payload)
                            if actual != generation:
                                raise LocalStorageError('Original Local physical CAS generation changed')
                            keys.add(write.key)
                            generations.append(generation)
                            delivered = True
                            if _sdk_terminal_precommit or _sdk_first_evidence and ordinal == count - 1:
                                delivery_baseline = capture_delivery_baseline()
                        except BaseException as error:
                            failure = error
                            raise

                    try:
                        result = take(consume)
                    finally:
                        active = False
                    # A producer cannot swallow a consumer refusal, duplicate
                    # delivery or failed physical write and promote it to success.
                    if failure is not None:
                        raise failure
                    if result is not None or not delivered:
                        raise ValueError('Incomplete Local physical projection')
                    if blocked_index_key is not None:
                        # The Store confirms rollback before making this observable.
                        raise LocalStoragePublicationIndexConflict(self, blocked_index_key)

                def consume_publication_window(
                        start: int, project_window: _PublicationWindowProject) -> int:
                    ordinal = start
                    delivered = False
                    active = True
                    failure: BaseException | None = None
                    blocked: LocalStoragePublicationIndexConflict | None = None

                    def consume_window(writes: tuple[ByteWrite, ...]) -> None:
                        nonlocal ordinal, delivered, failure, blocked
                        try:
                            if (not active or get_ident() != thread or delivered
                                    or type(writes) is not tuple or not 1 <= len(writes) <= min(16, count - ordinal)):
                                raise ValueError('Invalid original Local publication window')
                            delivered = True
                            for write in writes:
                                try:
                                    consume_ordinal(ordinal, lambda consume: consume(write))
                                except LocalStoragePublicationIndexConflict as conflict:
                                    # Return the window loan before the index conflict.
                                    blocked = conflict
                                    return
                                ordinal += 1
                        except BaseException as error:
                            failure = error
                            raise

                    try:
                        result = project_window(start, consume_window)
                    finally:
                        active = False
                    if failure is not None:
                        raise failure
                    if result is not None or not delivered:
                        raise ValueError('Incomplete original Local publication window')
                    if blocked is not None:
                        raise blocked
                    return ordinal

                consumed = complete = False
                consumption_failure: BaseException | None = None

                def consume_all() -> None:
                    nonlocal consumed, complete, consumption_failure
                    nonlocal delivery_baseline, validating_delivery, reservation_changes
                    try:
                        if consumed:
                            raise ValueError('Original Local projection was already consumed')
                        consumed = True
                        if ((_sdk_delivery_prewrite or _journal_prewrite)
                                and type(self._connection) is _TrackedSQLiteConnection
                                and self._connection._closed_invocation is not None):
                            raise LocalStorageError('Writes require the original prewrite invocation to return')
                        if _sdk_terminal_precommit:
                            delivery_baseline = capture_delivery_baseline()
                        if _sdk_first_evidence:
                            reservation = None if delivery_offer is None else delivery_offer[1].evidence_reservation
                            snapshot = original_delivery_write()
                            if reservation is None or self._connection.total_changes != snapshot[2]:
                                raise LocalStorageError('Original Publication evidence reservation is unavailable')
                            inserted = database.reserve_capacity_in_transaction(
                                _EVIDENCE_RESERVATION_NAMESPACE, reservation.scope,
                                reservation.reserved_bytes, reservation.reserved_objects,
                                reservation.max_bytes, reservation.max_objects, self._max_reservations)
                            original_delivery_write()
                            applied = self._connection.total_changes - snapshot[2]
                            if inserted is not reservation.insert_required or applied != (3 if inserted else 0):
                                raise LocalStorageError('Original Publication evidence reservation changed')
                            reservation_changes = applied
                        if _publication_project is not None:
                            ordinal = 0
                            while ordinal < count:
                                ordinal = consume_publication_window(ordinal, _publication_project)
                        else:
                            assert project is not None
                            for ordinal in range(count):
                                consume_ordinal(ordinal, lambda consume: project(ordinal, consume))
                        # Only the final validation can observe the staged group.
                        validating_delivery = delivery_export is not None
                        if before_commit() is not None:
                            raise ValueError('Invalid Local physical precommit callback result')
                        if delivery_offer is not None and not staged_returned:
                            raise LocalStorageError('Original Publication mutation receipt did not return')
                        complete = True
                    except BaseException as error:
                        consumption_failure = error
                        raise
                    finally:
                        delivery_baseline = None
                        validating_delivery = False

                if inspect is None:
                    consume_all()
                else:
                    self._inspect_namespace_locked(
                        lambda reader: inspect(reader, consume_all), fences, current,
                        _projected_prewrite=(lambda: not consumed)
                        if _sdk_delivery_prewrite or _journal_prewrite else None,
                        _delivery_read_baseline=delivery_read_baseline if delivery_export is not None else None,
                        _projected_delivery_write=delivery_write,
                        _terminal_prewrite=_sdk_terminal_precommit,
                        _first_delivery_prewrite=_sdk_first_evidence,
                        _journal_prewrite=_journal_prewrite,
                        _effect_points=_effect_points, _metadata=metadata)
                if consumption_failure is not None:
                    raise consumption_failure
                if not complete:
                    raise ValueError('Incomplete original Local projected inspection')
                self._fenced_current(current)
                if fences and not metadata.matches(False):
                    raise LocalStorageError('Original Local publication metadata changed')
                if not self._originals_match_locked(originals):
                    raise _PhysicalWriteConflict()
                if delivery_offer is not None:
                    check_applied_delivery_write()
                commit_attempted = True
                self._finish_sqlite_write(database, 'commit')
                commit_confirmed = True
                self._fenced_current(current)
                if fences and not self._fences_match_locked(fences, (), after_commit=True):
                    raise LocalStorageError('Original Local publication metadata changed')
                result = tuple(generations)
                self._return_sqlite_write()
                return result
            except BaseException as failure:
                self._classify_failed_write(failure, commit_attempted=commit_attempted,
                                            commit_confirmed=commit_confirmed)
                if isinstance(failure, (_PhysicalWriteConflict, _PhysicalPrimaryKeyConflict)):
                    return None
                if type(failure) is _PhysicalRunDefinitionConflict:
                    raise LocalRunDefinitionConflict(failure.definition) from failure
                if type(failure) is _PhysicalCapacityExceeded:
                    raise LocalStorageError('Local physical payload capacity exceeded') from failure
                raise

    def _exchange_write_keys(self, writes: tuple[ByteWrite, ...]) -> set[str]:
        if type(writes) is not tuple or not 1 <= len(writes) <= self._max_records:
            raise ValueError('Invalid Local physical write batch')
        keys: set[str] = set()
        for write in writes:
            if type(write) is not ByteWrite:
                raise ValueError('Invalid Local physical write')
            self._key(write.key)
            if write.key in keys:
                raise ValueError('Duplicate Local physical write key')
            keys.add(write.key)
            if (write.expected_generation is not None
                    and (type(write.expected_generation) is not int
                         or not 0 <= write.expected_generation < 2**63 - 1)):
                raise ValueError('Invalid Local physical CAS generation')
            if type(write.payload) is not bytes or len(write.payload) > self._max_record_bytes:
                raise ValueError('Invalid Local physical payload')
        return keys

    def _capacity_record_address(self, capacity: CapacityReservation) -> str:
        database = self._physical
        if type(database) is _SQLiteByteDatabase and database._publication:
            # The canonical capacity key is raw. The record address uses the
            # same selected namespace and key in the adapter's in-memory form.
            return self.namespaced_key(capacity.namespace, capacity.key)
        return capacity.key

    def _validate_originals(
            self, originals: tuple[tuple[ByteFence, CapacityReservation], ...],
            keys: set[str]) -> None:
        if type(originals) is not tuple or not 1 <= len(originals) <= self._max_records:
            raise ValueError('Invalid original Local physical metadata batch')
        original_keys: set[str] = set()
        for pair in originals:
            if type(pair) is not tuple or len(pair) != 2:
                raise ValueError('Invalid original Local physical metadata binding')
            fence, reservation = pair
            if type(fence) is not ByteFence or type(reservation) is not CapacityReservation:
                raise ValueError('Invalid original Local physical metadata binding')
            self._key(fence.key)
            self._capacity_name(reservation.namespace)
            self._capacity_name(reservation.key)
            self._capacity_amount(reservation.reserved_bytes)
            self._capacity_amount(reservation.reserved_objects)
            if (type(fence.generation) is not int
                    or not 0 <= fence.generation <= 2**63 - 1
                    or type(fence.payload) is not bytes
                    or len(fence.payload) > self._max_record_bytes
                    or fence.key in keys or fence.key in original_keys
                    or self._capacity_record_address(reservation) != fence.key):
                raise ValueError('Invalid original Local physical record fence')
            original_keys.add(fence.key)

    def _originals_match_locked(
            self, originals: tuple[tuple[ByteFence, CapacityReservation], ...]) -> bool:
        database, connection = self._physical, self._connection
        if (type(database) is _SQLiteByteDatabase and database._ordinary_catalog
                and type(connection) is _TrackedSQLiteConnection and database._connection is connection
                and connection.in_transaction and connection._closed_eligible()):
            for start in range(0, len(originals), _PUBLICATION_FENCE_BATCH):
                batch = originals[start:start + _PUBLICATION_FENCE_BATCH]
                expected = tuple((fence.key, fence.generation, fence.payload, reservation.namespace,
                                  reservation.key, reservation.reserved_bytes, reservation.reserved_objects)
                                 for fence, reservation in batch)
                # Limit simultaneous BLOB binds independently of the number
                # of originals. Oversized groups still use the same physical
                # comparison one member at a time.
                groups = ((expected,) if sum(len(member[2]) for member in expected) <= self._max_payload_bytes
                          else tuple((member,) for member in expected))
                for rows in groups:
                    difference = database.first_reserved_payload_fence_difference(rows, self._max_record_bytes)
                    if difference == 'malformed':
                        raise LocalStorageError('Invalid retained Local physical bytes')
                    if difference is not None:
                        return False
            return True
        for fence, reservation in originals:
            retained = database.read_capacity(reservation.namespace, reservation.key)
            if retained != (reservation.reserved_bytes, reservation.reserved_objects):
                return False
            original = self._read_bytes_locked(fence.key)
            if original != StoredBytes(fence.generation, fence.payload):
                return False
        return True

    def _validate_fences(self, fences: tuple[ByteFence, ...],
                         writes: tuple[ByteWrite, ...]) -> None:
        self._exchange_write_keys(writes)
        self._validate_metadata_fences(fences, writes)

    def _validate_metadata_fences(self, fences: tuple[ByteFence, ...],
                                  writes: tuple[ByteWrite, ...]) -> None:
        database = self._physical
        minimum = 0 if type(database) is _SQLiteByteDatabase and database._publication else 1
        if type(fences) is not tuple or not minimum <= len(fences) <= self._max_records:
            raise ValueError('Invalid Local physical metadata fences')
        keys: set[str] = set()
        copied = 0
        for fence in fences:
            if type(fence) is not ByteFence:
                raise ValueError('Invalid Local physical metadata fence')
            self._key(fence.key)
            if (type(fence.generation) is not int
                    or not 0 <= fence.generation <= 2**63 - 1
                    or type(fence.payload) is not bytes
                    or len(fence.payload) > self._max_record_bytes
                    or fence.key in keys):
                raise ValueError('Invalid Local physical metadata fence')
            keys.add(fence.key)
            copied += len(fence.payload)
            if copied > self._max_payload_bytes:
                raise ValueError('Local physical metadata fences exceed their bound')
            for write in writes:
                if write.key == fence.key and write.expected_generation != fence.generation:
                    raise ValueError('Local physical write has another metadata generation')

    def _observe_namespace_fences(self, fences: tuple[ByteFence, ...], *,
                                 _retained: _SQLiteReadObservation | None = None) -> _NamespaceMetadataObservation:
        database, connection = self._physical, self._connection
        adoption_namespace, settings_namespace = 'client_local_adoption', 'client_local_settings'
        adoption = f'namespace:{len(adoption_namespace)}:{adoption_namespace}:'
        settings = f'namespace:{len(settings_namespace)}:{settings_namespace}:'
        if (type(self) is LocalByteStore and self._ordinary
                and type(database) is _SQLiteByteDatabase and database._ordinary_catalog
                and type(connection) is _TrackedSQLiteConnection and database._connection is connection
                and connection._closed_eligible() and 2 <= len(fences) <= _METADATA_FENCE_KEYS
                and sum(len(fence.payload) for fence in fences) <= self._max_record_bytes):
            adopts = tuple(fence for fence in fences if fence.key.startswith(adoption))
            members = tuple(fence for fence in fences if fence.key.startswith(settings))
            if (len(adopts) == 1 and adopts[0].key == adoption + 'adoption'
                    and 1 <= len(members) <= _EXACT_INVENTORY_MEMBERS
                    and all(fence.generation == 0 for fence in (*adopts, *members))):
                expected_members = tuple(sorted(
                    (fence.key.removeprefix(settings), fence.payload) for fence in members))
                rows = tuple((fence.key, fence.generation, fence.payload) for fence in fences)
                remaining = tuple(fence for fence in fences if fence not in adopts and fence not in members)
                complete = False

                def compare() -> bool:
                    nonlocal complete
                    complete = False
                    if _retained is not None:
                        # Common lent the installation facts. Only this exact
                        # read-only snapshot can carry them past the physical port.
                        if (database._snapshot_identity() != _retained[0]
                                or self._observe_generation() != _retained[1][:2]):
                            raise LocalStorageError('Original retained Local installation snapshot changed')
                        complete = self._fences_match_locked(remaining, ())
                        return complete
                    difference, complete = database.observe_installation_fences(
                        rows, self._max_record_bytes, (adoption, adoption[:-1] + ';'),
                        (settings, settings[:-1] + ';'), len(members))
                    if difference == 'malformed':
                        raise LocalStorageError('Invalid retained Local physical bytes')
                    return difference is None

                matches = self._observe_transaction_fence(compare)

                def installation_matches(adoption_body: bytes, selected: _InventoryMembers) -> bool:
                    return (adoption_body == adopts[0].payload and selected == expected_members
                            and matches(False) and complete)

                def adoption_matches(adoption_body: bytes) -> bool:
                    return adoption_body == adopts[0].payload and matches(False) and complete

                return _NamespaceMetadataObservation(matches, installation_matches, adoption_matches)
        return _NamespaceMetadataObservation(self._observe_transaction_fence(
            lambda: self._fences_match_locked(fences, ())))

    def _observe_transaction_fence(self, compare: Callable[[], bool]) -> Callable[[bool], bool]:
        """Share a physical equality observation within its owning transaction."""
        database, connection = self._physical, self._connection
        if (type(self) is not LocalByteStore or not self._ordinary
                or type(database) is not _SQLiteByteDatabase or not database._ordinary_catalog
                or type(connection) is not _TrackedSQLiteConnection
                or database._connection is not connection or not connection._closed_eligible()):
            return lambda _: compare()
        original_epoch = connection._transaction_epoch
        owner = get_ident()
        observed_changes: int | None = None

        def snapshot() -> int:
            if (get_ident() != owner or self._physical is not database
                    or self._connection is not connection or database._connection is not connection
                    or not database._ordinary_catalog or not connection._closed_eligible()
                    or not connection.in_transaction or connection._transaction_epoch != original_epoch):
                raise LocalStorageError('Original Local fence transaction changed')
            return connection.total_changes

        def verify(refresh: bool) -> bool:
            nonlocal observed_changes
            changes = snapshot()
            if not refresh and observed_changes == changes:
                return True
            observed_changes = None
            matched = compare()
            if snapshot() != changes:
                raise LocalStorageError('Original Local snapshot changed during fence comparison')
            if matched:
                observed_changes = changes
            return matched

        return verify

    def _fences_match_locked(self, fences: tuple[ByteFence, ...],
                             successors: tuple[ByteWrite, ...] = (), *,
                             after_commit: bool = False) -> bool:
        database, connection = self._physical, self._connection
        def expected(fence: ByteFence) -> tuple[str, int, bytes]:
            for write in successors:
                if write.key == fence.key:
                    return fence.key, fence.generation + 1, write.payload
            return fence.key, fence.generation, fence.payload

        if (2 <= len(fences)
                and type(database) is _SQLiteByteDatabase and database._ordinary_catalog
                and type(connection) is _TrackedSQLiteConnection and database._connection is connection
                and connection._closed_eligible()
                and (connection.in_transaction or after_commit and len(fences) <= _METADATA_FENCE_KEYS)):
            # After writes, compare the exact successor only for the keys that
            # this transaction wrote. Keep the original fence order and bound.
            # After COMMIT, a single statement opens a fresh read snapshot.
            for start in range(0, len(fences), _METADATA_FENCE_KEYS):
                batch = fences[start:start + _METADATA_FENCE_KEYS]
                rows = tuple(expected(fence) for fence in batch)
                if (sum(len(body) for _, _, body in rows) <= self._max_record_bytes
                        and all(generation < 2**63 for _, generation, _ in rows)):
                    difference = database.first_metadata_fence_difference(rows, self._max_record_bytes)
                    if difference == 'malformed':
                        raise LocalStorageError('Invalid retained Local physical bytes')
                    if difference is not None:
                        return False
                else:
                    for key, generation, payload in rows:
                        if self._read_bytes_locked(key) != StoredBytes(generation, payload):
                            return False
            return True
        for fence in fences:
            key, generation, payload = expected(fence)
            if self._read_bytes_locked(key) != StoredBytes(generation, payload):
                return False
        return True

    @staticmethod
    def _fenced_current(current: Callable[[], object] | None) -> None:
        if current is not None and current() is not None:
            raise ValueError('Invalid Local physical current callback result')

    def _compare_exchange_many(self, writes: tuple[ByteWrite, ...], *,
                               capacity: CapacityReservation | None,
                               originals: tuple[tuple[ByteFence, CapacityReservation], ...] = (),
                               fences: tuple[ByteFence, ...] = (),
                               current: Callable[[], object] | None = None,
                               inspect: _InventoryInspection | None = None,
                               model_entry_usage: tuple[str, int, int] | None = None) -> tuple[int, ...] | None:
        keys = self._exchange_write_keys(writes)
        if capacity is not None:
            if type(capacity) is not CapacityReservation:
                raise ValueError('Invalid Local physical capacity observation')
            self._capacity_name(capacity.namespace)
            self._capacity_name(capacity.key)
            self._capacity_amount(capacity.reserved_bytes)
            self._capacity_amount(capacity.reserved_objects)
            if self._capacity_record_address(capacity) not in keys or originals:
                raise ValueError('Local physical reservation names another record')
        if originals:
            self._validate_originals(originals, keys)
        if fences:
            self._validate_fences(fences, writes)
        with self._lock:
            self._open()
            database = self._physical
            if model_entry_usage is not None and type(database) is not _SQLiteByteDatabase:
                raise LocalStorageError('Original Local Model Call journal is unavailable')
            commit_attempted = commit_confirmed = False
            try:
                self._begin_sqlite_write(database)
                self._fenced_current(current)
                if capacity is not None:
                    retained = database.read_capacity(capacity.namespace, capacity.key)
                    if retained != (capacity.reserved_bytes, capacity.reserved_objects):
                        raise _PhysicalWriteConflict()
                metadata = self._observe_namespace_fences(fences) if fences else None
                if (not self._originals_match_locked(originals)
                        or (metadata is not None and not metadata.matches(False))):
                    raise _PhysicalWriteConflict()
                if inspect is not None:
                    # Reuse only the comparison owned by this original write transaction.
                    # Retire the reader before DML, then observe the actual successors below.
                    self._inspect_namespace_locked(
                        inspect, fences, current, _prewrite=True, _metadata=metadata)
                if not (self._ordinary and type(database) is _SQLiteByteDatabase):
                    for write in writes:
                        existing = database.read_header(write.key)
                        observed = None if existing is None else existing[0]
                        if observed != write.expected_generation:
                            raise _PhysicalWriteConflict()
                batch_bytes = sum(len(write.payload) for write in writes)
                if batch_bytes > self._max_payload_bytes:
                    raise LocalStorageError('Local physical payload capacity exceeded')
                if model_entry_usage is not None:
                    assert type(database) is _SQLiteByteDatabase
                    scope, previous_objects, max_scope_bytes = model_entry_usage
                    try:
                        charged = database.append_model_call_usage_in_transaction(
                            scope, previous_objects, len(writes[0].payload),
                            max_scope_bytes, self._max_reservations)
                    except _PhysicalCapacityExceeded as exceeded:
                        raise LocalStorageError('Original Local Model Call journal capacity exceeded') from exceeded
                    if not charged:
                        raise _PhysicalWriteConflict()
                # The ordinary SQLite Store determines conflicts in the
                # admitted write order. A subordinate INSERT must not mask
                # an earlier Run Definition collision.
                generations: list[int] = []
                for write in writes:
                    expected = write.expected_generation
                    generation = 0 if expected is None else expected + 1
                    actual = database.write_record(write.key, write.expected_generation, write.payload)
                    if actual != generation:
                        raise LocalStorageError('Original Local physical CAS generation changed')
                    generations.append(generation)
                self._fenced_current(current)
                if fences and not self._fences_match_locked(fences, writes):
                    raise _PhysicalWriteConflict()
                commit_attempted = True
                self._finish_sqlite_write(database, 'commit')
                commit_confirmed = True
                self._fenced_current(current)
                result = tuple(generations)
                self._return_sqlite_write()
                return result
            except BaseException as failure:
                self._classify_failed_write(failure, commit_attempted=commit_attempted,
                                            commit_confirmed=commit_confirmed)
                if isinstance(failure, (_PhysicalWriteConflict, _PhysicalPrimaryKeyConflict)):
                    return None
                if type(failure) is _PhysicalRunDefinitionConflict:
                    raise LocalRunDefinitionConflict(failure.definition) from failure
                if type(failure) is _PhysicalCapacityExceeded:
                    raise LocalStorageError('Local physical payload capacity exceeded') from failure
                raise

    def close(self) -> None:
        with self._lock:
            if not self._closed:
                if self._catalog_inspection is not None:
                    self._catalog_inspection.close()
                    self._catalog_inspection = None
                self._close_descriptor()
                if hasattr(self, '_physical'):
                    self._physical.close()
                elif hasattr(self, '_connection'):
                    # Legacy acquisition may fail before the typed wrapper was
                    # constructed; keep cleanup on that same connection.
                    self._connection.close()
                self._closed = True

    def _close_descriptor(self) -> None:
        if self._opening_descriptor is not None:
            os.close(self._opening_descriptor)
            self._opening_descriptor = None

    def __enter__(self) -> 'LocalByteStore':
        self._open()
        return self

    def __exit__(self, *_: object) -> None:
        self.close()
