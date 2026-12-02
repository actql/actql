"""Private physical Wasm bridge. Run decisions remain in MoonBit Core."""
from __future__ import annotations

from collections.abc import Callable, Iterator
from contextlib import AbstractContextManager
from contextlib import contextmanager, nullcontext as _nullcontext
from dataclasses import dataclass
import hashlib
import json
import os as _os
from ctypes import c_void_p, cast
from importlib import import_module
import secrets
from struct import Struct as _Struct
from struct import pack_into, unpack_from
import sys
from threading import RLock, current_thread
from types import MethodType
from enum import Enum
from typing import TYPE_CHECKING, Any, Literal, NoReturn

if TYPE_CHECKING:
    from ._local_host_binding import OriginalHostBinding as _OriginalHostBinding
    from ._local_host_binding import _InvocationObservation, _OriginalPublisherPort
    from ._local_run import _PhysicalStart
    from ._local_engine import _InstalledImageInput, _InstalledImageFileInput
    from ._local_native_image import _NativeImageHolding
    from ._local_native_vm import _OriginalVMObservation
    from ._local_worker_child_control import _OriginalChildControlPipe
    from ._local_distribution import LocalComponents, _LocalModelCrypto

from . import _local_files
from ._local_journal_port import (
    _JournalCallbacks, _JournalRowTransfer,
)
from ._local_storage import (ByteWrite as _ByteWrite,
                             _BODY_BUNDLE_WORKSPACE, _SAVED_PAYLOAD_DESCRIPTOR_BODY_WORKSPACE,
                             _JOURNAL_NAME_AUTHENTICATE, _JOURNAL_NAME_KEY_SCAN,
                             _NamespaceReader, _SQLiteReadObservation, _SQLiteReadStamp,
                             LocalByteStore, _SAVED_READER_FACTS_EXPORT,
                             _JournalMutationGroup, _DELIVERY_MUTATION_MAX, _START_MUTATION_MAX,
                             _FIRST_JOURNAL_MUTATION_MAX,
                             _decode_journal_mutations)
from ._local_native_holding import _NativeHoldingLease
from ._local_work import OriginalLocalWork

_NORMAL_HOST_BOOTSTRAP_FUEL = 1_000_000_000

# The canonical payload request and either admitted record wire share this
# transport extent with publication_payload_record_transport_bytes in Common.
_PAYLOAD_RECORD_WIRE_LIMIT = 2048
_SAVED_PAYLOAD_NAMES_WIRE_LIMIT = 1024
_READER_EVIDENCE_BYTES = 237
_JOURNAL_READ_STAMP_BYTES = 40
_PUBLICATION_PREDECESSOR_BYTES = 48
_HOST_CURRENT_HEADER = _Struct('<6I8Q')
_SAVED_PAYLOAD_DESCRIPTOR_HEADER = 72
_SAVED_PAYLOAD_DESCRIPTOR_WIRE_LIMIT = (
    _SAVED_PAYLOAD_DESCRIPTOR_HEADER + _PAYLOAD_RECORD_WIRE_LIMIT + _SAVED_PAYLOAD_NAMES_WIRE_LIMIT + 4)
# Full admission revalidates saved originals within this one finite operation.
# This product ceiling includes that work; private ABI calls never refill it.
_NORMAL_HOST_OPERATION_FUEL = 64_000_000_000
_NORMAL_HOST_CLEANUP_FUEL = 100_000_000
_INCREMENTAL_SAVED_RESULT_KIND = 13
_SAVED_RESULT_OUTPUT_BYTES = 1
_SAVED_RUN_STATE_WIRE_BYTES = 65536
_SAVED_RUN_ADMISSION_WIRE_BYTES = 4096
_NAMED_SUBMISSION_KIND = 31
_NAMED_SUBMISSION_APPEND_KIND = 32
_SAVED_EFFECT_CHECKPOINT_PAGE_KIND = 14
_SAVED_EFFECT_CHECKPOINT_REVIEW_KIND = 15
_SAVED_EFFECT_RESOLUTION_PROOF_KIND = 16
_SAVED_EFFECT_ATTESTATION_USE_KIND = 17
_SAVED_EFFECT_DECISION_KIND = 18
_SAVED_EFFECT_DECISION_FIELD_KIND = 19
_SAVED_EFFECT_RESUME_KIND = 20
_SAVED_EFFECT_APPLICATION_KIND = 21
_SAVED_EFFECT_FILE_DISPATCH_KIND = 22
_SAVED_EFFECT_FILE_DISPATCH_FIELD_KIND = 23
_SAVED_EFFECT_FILE_OPERATION_KIND = 24
_SAVED_EFFECT_FILE_REPLACEMENT_KIND = 25
_SAVED_EFFECT_FILE_RESPONSE_KIND = 26
_SAVED_EFFECT_FILE_RESPONSE_FIELD_KIND = 27
_SAVED_EFFECT_FILE_TERMINAL_KIND = 28
_SAVED_EFFECT_FILE_COMPLETION_KIND = 29
_SAVED_EFFECT_FILE_PUBLISHED_KIND = 30
_MOCK_EFFECT_REVIEW_EXTENT_KIND = 22
_MOCK_EFFECT_REVIEW_READ_KIND = 17
_MOCK_EFFECT_CHECKPOINT_CONFIRM_KIND = 18
_MOCK_EFFECT_WAITING_KIND = 19
_MOCK_EFFECT_WAITING_FIELD_KIND = 23
_JOURNAL_FIRST_WRITE_METADATA_KIND = 9
_JOURNAL_FIRST_WRITE_REQUEST_HEADER = 112
_JOURNAL_EPOCH_METADATA_KIND = 10
_JOURNAL_EPOCH_MAX_BODY = 4096
_JOURNAL_EPOCH_REQUEST_HEADER = 52
_JOURNAL_EPOCH_RESPONSE_HEADER = 40
_HOST_AUTHORITY_SCOPE_CID_BYTES = 71
_MOCK_EFFECT_REVIEW_KINDS = (_MOCK_EFFECT_REVIEW_READ_KIND,
                             _MOCK_EFFECT_CHECKPOINT_CONFIRM_KIND, _MOCK_EFFECT_WAITING_KIND)


class LocalCoreError(RuntimeError):
    """An ABI failure, never permission to retry a Submission or Compute."""

    def __init__(self, operation: str, code: int) -> None:
        self.operation = operation
        self.code = code
        super().__init__(f'Local Core {operation} returned {code}')


class _TaskDrive(Enum):
    PROGRESSED = 0
    COMPLETE = 1
    WAITING = 2
    FINALIZATION_WAITING = 3
    AWAIT_IO = 4

    def refuse_unhandled_pause(self) -> NoReturn:
        operation = {
            _TaskDrive.WAITING: 'original_task_waiting',
            _TaskDrive.FINALIZATION_WAITING: 'original_task_finalization_waiting',
            _TaskDrive.AWAIT_IO: 'original_task_io_waiting',
        }[self]
        raise LocalCoreError(operation, -7)


class LocalCoreInitializationError(RuntimeError):
    """Failed construction still owns native cleanup through the same bridge."""

    def __init__(self, cleanup_core: LocalCore) -> None:
        self.cleanup_core = cleanup_core
        super().__init__('Local Core initialization failed with cleanup pending')


@dataclass(frozen=True, slots=True)
class LocalCoreResources:
    """Managed Host allowances, independent of fuel and physical acquisition.

    They are not an allocation, original native holding or hard RSS bound.
    """

    planning_work: int
    attempts: int
    holdings: int
    transfer_bytes: int
    retained_bytes: int
    execution_bytes: int

    def valid(self) -> bool:
        return (all(type(value) is int and 0 <= value <= 2**31 - 1
                    for value in (self.planning_work, self.attempts, self.holdings))
                and self.attempts >= 2
                and all(type(value) is int and 0 <= value <= 2**63 - 1
                        for value in (self.transfer_bytes, self.retained_bytes,
                                      self.execution_bytes)))


@dataclass(frozen=True, slots=True, eq=False)
class _Workspace:
    owner: object
    ticket: int
    handle: int


@dataclass(frozen=True, slots=True, eq=False)
class _Input:
    owner: object
    ticket: int
    handle: int
    length: int


@dataclass(frozen=True, slots=True, eq=False)
class _Task:
    owner: object
    handle: int


@dataclass(frozen=True, slots=True, eq=False)
class _ResultExport:
    owner: object
    handle: int


@dataclass(frozen=True, slots=True)
class LocalResultProgress:
    ready: bool
    work: int


@dataclass(frozen=True, slots=True)
class LocalTaskProgress:
    complete: bool
    waiting: bool
    progress: int
    work: int
    await_io: bool = False


@dataclass(frozen=True, slots=True)
class LocalNativeCapacity:
    retained_bytes: int
    execution_bytes: int
    transfer_bytes: int


@dataclass(frozen=True, slots=True, eq=False)
class _Compute:
    owner: object
    handle: int


@dataclass(frozen=True, slots=True, eq=False)
class _NativeAttempt:
    owner: object
    handle: int


@dataclass(slots=True)
class _PublisherCallbacks:
    current: Callable[[], bool]
    original: _OriginalPublisherPort | None = None


_MOCK_EFFECT_SOURCE_CAPTURE_KIND = 14
_MOCK_EFFECT_SOURCE_EVIDENCE_KIND = 15
_MOCK_EFFECT_COMPUTE_KIND = 16
_LOCAL_CSV_OFFER_KIND = 20
_LOCAL_CSV_RESPONSE_KIND = 21
_MOCK_EFFECT_METADATA_KINDS = (
    _MOCK_EFFECT_SOURCE_CAPTURE_KIND, _MOCK_EFFECT_SOURCE_EVIDENCE_KIND, _MOCK_EFFECT_COMPUTE_KIND,
)


def _original_metadata_cleanup() -> bool:
    """Original in-memory transport cleanup, still called as an effect."""
    return True


def _original_metadata_stopped(reader: int) -> bool:
    return True


@dataclass(slots=True)
class _PhysicalInput:
    payload: bytes
    cleanup: Callable[[], bool]
    stopped: Callable[[int], bool]
    publisher: _PublisherCallbacks | None = None
    journal: _JournalCallbacks | None = None
    source: bytes | None = None
    publication_ticket: int = 0


@dataclass(frozen=True, slots=True, eq=False)
class _Output:
    owner: object
    ticket: int
    handle: int
    limit: int
    family: str = "material"


@dataclass(frozen=True, slots=True)
class _SavedPayloadDescriptor:
    revision: int
    body: bytes
    result: int
    binding: int
    deadline: int
    object_name: str
    snapshot: _local_files.PhysicalFileSnapshot
    material: str
    authority: str
    allocation_name: str
    allocation: _local_files.PhysicalFileIdentity


@dataclass(slots=True, eq=False)
class _JournalMutationOffer:
    holder: _Output
    reader: _NamespaceReader
    first_evidence: bool = False
    group: _JournalMutationGroup | None = None


# Existing publication field selection is separate from scalar signatures.
_CommitMaterialField = Literal['wire', 'name', 'identity_field', 'identity']
_COMMIT_MATERIAL_FIELDS = {'wire': 0, 'name': 1, 'identity_field': 2, 'identity': 3}
_PUBLICATION_STORAGE_WINDOW_MAX = 1_048_704


# Scalar declarations are generated from the original MoonBit boundary.
from ._local_wasm_abi import (
    LOCAL_CORE_ABI,
    _BUFFER_SIGNATURES,
    _PROGRAM_SIGNATURES,
    _CHECK_SIGNATURES,
    _RUN_SIGNATURES,
    _SUBMISSION_SIGNATURES,
    _BOOTSTRAP_SIGNATURES,
    _SOURCE_PUBLICATION_SIGNATURES,
    _RUN_INVOCATION_SIGNATURES,
    _MATERIAL_SIGNATURES,
    _PUBLICATION_SIGNATURES,
    _PUBLICATION_PREFLIGHT_SIGNATURES,
    _PUBLICATION_COMMIT_EXPORT_SIGNATURES,
    _PAYLOAD_REQUEST_SIGNATURES,
    _RESULT_BINDING_SIGNATURES,
    _PAYLOAD_CHUNK_SIGNATURES,
    _PAYLOAD_RECORD_SIGNATURES,
    _PAYLOAD_RESERVATION_SIGNATURES,
    _PAYLOAD_WRITING_SIGNATURES,
    _PAYLOAD_ALLOCATION_SIGNATURES,
    _PAYLOAD_NAMES_SIGNATURES,
    _PAYLOAD_BINDING_SIGNATURES,
    _SOURCE_SIGNATURES,
    _TASK_SIGNATURES,
    _COMPUTE_SIGNATURES,
    _RESULT_SIGNATURES,
    _WORKSPACE_SIGNATURES,
    _PUBLISHER_SIGNATURES,
    _IMPORT_SIGNATURES,
    _JOURNAL_SIGNATURES,
    _CURRENT_SIGNATURES,
    _ORIGINAL_SIGNATURES,
)
_MEMORY_LIMIT = 16 * 1024 * 1024


def _signature(value: Any) -> tuple[str, str]:
    return (' '.join(str(item) for item in value.params),
            ' '.join(str(item) for item in value.results))


def _validate_core_module(wasmtime: Any, module: Any) -> None:
    imports = module.imports
    if (len(imports) != len(_IMPORT_SIGNATURES) or
            {(item.module, item.name) for item in imports} !=
            {('actql_host', name) for name in _IMPORT_SIGNATURES} or
            any(not isinstance(item.type, wasmtime.FuncType) or
                _signature(item.type) != _IMPORT_SIGNATURES[item.name]
                for item in imports)):
        raise ValueError('Unrecognized Local Core physical imports')
    expected = {'actql_buffer_' + name: value
                for name, value in _BUFFER_SIGNATURES.items()}
    expected.update({'actql_program_' + name: value
                     for name, value in _PROGRAM_SIGNATURES.items()})
    expected.update({'actql_check_' + name: value
                     for name, value in _CHECK_SIGNATURES.items()})
    expected.update({'actql_run_' + name: value
                     for name, value in _RUN_SIGNATURES.items()})
    expected.update({'actql_submission_' + name: value
                     for name, value in _SUBMISSION_SIGNATURES.items()})
    expected.update({'actql_bootstrap_' + name: value
                     for name, value in _BOOTSTRAP_SIGNATURES.items()})
    expected.update({'actql_source_publication_' + name: value
                     for name, value in _SOURCE_PUBLICATION_SIGNATURES.items()})
    expected.update({'actql_run_invocation_' + name: value
                     for name, value in _RUN_INVOCATION_SIGNATURES.items()})
    expected.update({'actql_material_' + name: value
                     for name, value in _MATERIAL_SIGNATURES.items()})
    expected.update({'actql_publication_' + name: value
                     for name, value in _PUBLICATION_SIGNATURES.items()})
    expected.update({'actql_publication_preflight_' + name: value
                     for name, value in _PUBLICATION_PREFLIGHT_SIGNATURES.items()})
    expected.update({'actql_publication_commit_export_' + name: value
                     for name, value in _PUBLICATION_COMMIT_EXPORT_SIGNATURES.items()})
    expected.update({'actql_payload_request_' + name: value
                     for name, value in _PAYLOAD_REQUEST_SIGNATURES.items()})
    expected.update({'actql_payload_chunk_' + name: value
                     for name, value in _PAYLOAD_CHUNK_SIGNATURES.items()})
    expected.update({'actql_payload_record_' + name: value
                     for name, value in _PAYLOAD_RECORD_SIGNATURES.items()})
    expected.update({'actql_payload_reservation_' + name: value
                     for name, value in _PAYLOAD_RESERVATION_SIGNATURES.items()})
    expected.update({'actql_payload_writing_' + name: value
                     for name, value in _PAYLOAD_WRITING_SIGNATURES.items()})
    expected.update({'actql_payload_allocation_' + name: value
                     for name, value in _PAYLOAD_ALLOCATION_SIGNATURES.items()})
    expected.update({'actql_payload_names_' + name: value
                     for name, value in _PAYLOAD_NAMES_SIGNATURES.items()})
    expected.update({'actql_payload_binding_' + name: value
                     for name, value in _PAYLOAD_BINDING_SIGNATURES.items()})
    expected.update({'actql_result_binding_' + name: value
                     for name, value in _RESULT_BINDING_SIGNATURES.items()})
    expected.update({'actql_source_' + name: value
                     for name, value in _SOURCE_SIGNATURES.items()})
    expected.update({'actql_workspace_' + name: value
                     for name, value in _WORKSPACE_SIGNATURES.items()})
    expected.update({'actql_compute_' + name: value
                     for name, value in _COMPUTE_SIGNATURES.items()})
    expected.update({'actql_task_' + name: value
                     for name, value in _TASK_SIGNATURES.items()})
    expected.update({'actql_result_' + name: value
                     for name, value in _RESULT_SIGNATURES.items()})
    expected.update({'actql_publisher_' + name: value
                     for name, value in _PUBLISHER_SIGNATURES.items()})
    expected.update({'actql_journal_' + name: value
                     for name, value in _JOURNAL_SIGNATURES.items()})
    expected.update({'actql_current_' + name: value
                     for name, value in _CURRENT_SIGNATURES.items()})
    expected.update({'actql_original_' + name: value
                     for name, value in _ORIGINAL_SIGNATURES.items()})
    expected['actql_host_abi_version'] = ('', 'i32')
    exports = {item.name: item.type for item in module.exports}
    if (any(name not in exports or
            not isinstance(exports[name], wasmtime.FuncType) or
            _signature(exports[name]) != signature
            for name, signature in expected.items()) or
            set(exports) != set(expected) | {'memory'}):
        raise ValueError('Unrecognized Local Core exports')
    memory = exports.get('memory')
    if (not isinstance(memory, wasmtime.MemoryType) or memory.is_64 or
            memory.is_shared or memory.limits.max != 256 or
            memory.limits.min > 256):
        raise ValueError('Unbounded Local Core linear memory')


# One exact synchronous prepare receipt, its method provenance, up to eight
# completed-reader pin records and bounded construction temporaries. Funded by
# the original current Owner before any prepare receipt is allocated.


def _valid_core_limits(transfer_capacity: int, slots: int, fuel: int,
                       resources: LocalCoreResources, host_capacity_bytes: int = 0) -> bool:
    return (type(transfer_capacity) is int and 0 < transfer_capacity <= 2**63 - 1
            and type(slots) is int and 1 <= slots <= 1024
            and type(fuel) is int and 0 < fuel <= 2**64 - 1
            and type(resources) is LocalCoreResources and resources.valid()
            and type(host_capacity_bytes) is int and 0 <= host_capacity_bytes <= 2**63 - 1
            and transfer_capacity <= resources.execution_bytes - _MEMORY_LIMIT - host_capacity_bytes
            and (host_capacity_bytes == 0 or resources.attempts >= 3))



def _sdk_read_request_bytes(result_name: str, format: str, attempt_id: str,
                            observed_at_ms: int) -> bytes:
    """Transfer three UTF-8 inputs and a physical i64 sample to the Local Core."""
    fields = (result_name, format, attempt_id)
    maximum = 1048576
    header = 24
    if any(type(field) is not str for field in fields) or sum(map(len, fields)) > maximum - header:
        raise ValueError('Invalid Local delivery request extent')
    encoded = tuple(field.encode('utf-8') for field in fields)
    lengths = tuple(map(len, encoded))
    extent = header + sum(lengths)
    if extent > maximum:
        raise ValueError('Invalid Local delivery request extent')
    wire = bytearray(extent)
    pack_into('<4sqIII', wire, 0, b'RDR1', observed_at_ms, *lengths)
    cursor = header
    for value in encoded:
        wire[cursor:cursor + len(value)] = value
        cursor += len(value)
    return bytes(wire)


def _sdk_observed_at_ms(value: int) -> int:
    if type(value) is not int or not 0 <= value <= 253402300799999:
        raise ValueError('Invalid original SDK delivery observation time')
    return value


class LocalCore:
    """Serialize calls into one instance and preserve its physical custody.

    This bridge does not implement Client routing, admission, recovery, or a
    global memory guarantee. The installed Host accounts for its Wasm and copy
    allowances through the existing Owner, acquires real runtime resources and
    keeps any explicitly supplied native holding until its actual cleanup ACK.
    """

    _installed_model_crypto: tuple[Path, _LocalModelCrypto]

    @classmethod
    def _from_installed_image(cls, components: LocalComponents, *, resources: LocalCoreResources,
                              transfer_capacity: int, slots: int = 64,
                              _host_capacity_bytes: int = 0,
                              _physical_holding: _NativeHoldingLease | None = None,
                              _child_control: _OriginalChildControlPipe | None = None,
                              _ordinary_host: bool = False) -> LocalCore:
        if not _valid_core_limits(transfer_capacity, slots, 100_000_000, resources,
                                  _host_capacity_bytes):
            raise ValueError('Invalid installed Local Core artifact or capacity')
        if _child_control is not None:
            from ._local_worker_child_control import _OriginalChildControlPipe
            if type(_child_control) is not _OriginalChildControlPipe or _physical_holding is None:
                raise ValueError('Invalid original child control')
            _child_control._require_unbound_holding(_physical_holding)
        from ._local_engine import _checked_installed_image, _checked_installed_image_file
        image = (_checked_installed_image(components) if _physical_holding is None
                 else _checked_installed_image_file(components))
        return cls(None, digest=components.module_sha256, transfer_capacity=transfer_capacity,
                   resources=resources, slots=slots, _compiled_image=image,
                   fuel=_NORMAL_HOST_BOOTSTRAP_FUEL if _ordinary_host else 100_000_000,
                   _ordinary_host=_ordinary_host,
                   _host_capacity_bytes=_host_capacity_bytes, _physical_holding=_physical_holding,
                   _child_control=_child_control)

    def __init__(self, module: bytes | None, *, digest: str, transfer_capacity: int, resources: LocalCoreResources,
                 slots: int = 32, fuel: int = 100_000_000,
                 _compiled_image: _InstalledImageInput | _InstalledImageFileInput | None = None,
                 _host_capacity_bytes: int = 0,
                 _physical_holding: _NativeHoldingLease | None = None,
                 _child_control: _OriginalChildControlPipe | None = None,
                 _ordinary_host: bool = False) -> None:
        from ._local_engine import _InstalledImageInput, _InstalledImageFileInput
        from ._local_native_image import _NativeImageHolding
        from ._local_image_recipe import _SelectedImageRecipe
        if type(_compiled_image) is _InstalledImageFileInput:
            original_valid = (module is None and type(_compiled_image.recipe) is _SelectedImageRecipe
                and _compiled_image.recipe.module_sha256 == digest
                and type(_compiled_image.length) is int
                and 0 < _compiled_image.length <= _compiled_image.recipe.image_bytes_limit
                and type(_compiled_image.sha256) is str and len(_compiled_image.sha256) == 64
                and all(char in '0123456789abcdef' for char in _compiled_image.sha256)
                and type(_physical_holding) is _NativeHoldingLease)
        else:
            original_valid = (type(module) is bytes and hashlib.sha256(module).hexdigest() == digest
                if _compiled_image is None else type(_compiled_image) is _InstalledImageInput
                    and module is None and type(_compiled_image.recipe) is _SelectedImageRecipe
                    and _compiled_image.recipe.module_sha256 == digest
                    and type(_compiled_image.encoded) is bytes
                    and hashlib.sha256(_compiled_image.encoded).hexdigest() == _compiled_image.sha256)
        if not original_valid or not _valid_core_limits(transfer_capacity, slots, fuel, resources,
                                                       _host_capacity_bytes):
            raise ValueError('Invalid installed Local Core artifact or capacity')
        if type(_ordinary_host) is not bool or (_ordinary_host and _compiled_image is None):
            raise ValueError('Ordinary Host fuel requires the installed image')
        if _compiled_image is not None:
            _compiled_image.recipe.validate()
            expected_fuel = _NORMAL_HOST_BOOTSTRAP_FUEL if _ordinary_host else 100_000_000
            if fuel != expected_fuel:
                raise ValueError('Installed Local image requires the original instruction fuel')
        if _physical_holding is not None and (type(_physical_holding) is not _NativeHoldingLease
                                               or _compiled_image is None):
            raise ValueError('Invalid original native holding')
        if _child_control is not None:
            from ._local_worker_child_control import _OriginalChildControlPipe
            if type(_child_control) is not _OriginalChildControlPipe or _physical_holding is None:
                raise ValueError('Invalid original child control')
            _child_control._require_unbound_holding(_physical_holding)
        self._lock = RLock()
        self._identity = object()
        self._nonce = secrets.randbelow(2**63 - 1) + 1
        self._inputs: dict[int, _PhysicalInput] = {}
        self._task_loans: dict[int, _Task] = {}
        self._result_loans: dict[int, _ResultExport] = {}
        self._compute_loans: dict[int, _Compute] = {}
        self._native_loans: dict[int, _NativeAttempt] = {}
        self._native_observers: dict[int, tuple[Callable[[], bool], Callable[[], bool], Callable[[], bool]]] = {}
        self._loans: dict[int, _Input | _Output | _Workspace] = {}
        self._pending_saved_descriptors: dict[int, int] = {}
        self._released: set[int] = set()
        self._next_ticket = 1
        self._closed = False
        self._retired = False
        self._closing = False
        self._invoking = False
        self._host_current_binding: Any = None
        self._installed_read_frame: tuple[_Output, _NamespaceReader, int] | None = None
        self._invocation_observation: Any = None
        self._journal_mutation_offer: _JournalMutationOffer | None = None
        self._ordinary_host = _ordinary_host
        self._host_fuel_phase: str | None = 'initial' if _ordinary_host else None
        self._host_initial_claimed = False
        # One bounded same-instance observation generation, never a grant,
        # Run identity, submitted continuation or independent fuel allowance.
        self._host_operation_sequence = 0
        self._journal_reader_serial = 0
        self._host_operation_id = 0
        self._host_operation_scope: object | None = None
        self._host_fuel_owner: object | None = None
        self._host_resumed_read: tuple[object, int] | None = None
        self._host_captured_read: object | None = None
        self._host_retained_work: tuple[OriginalLocalWork, object, int] | None = None
        self._host_cleanup_depth = 0
        self._engine: Any = None
        self._engine_configuration: Any = None
        self._pool_configuration: Any = None
        self._pool_ffi: Any = None
        self._store: Any = None
        self._module: Any = None
        self._linker: Any = None
        self._instance: Any = None
        self._platform_vm_original: tuple[Any, ...] | None = None
        self._platform_vm_type: Any = None
        self._physical_vm_type: Any = None
        self._physical_vm_span: tuple[int, int] | None = None
        self._physical_vm_observation: _OriginalVMObservation | None = None
        self._physical_child_control = _child_control
        if _physical_holding is not None:
            _physical_holding._bind_core(self._identity)
        self._physical_holding = _physical_holding
        self._installed_image_sha256: str | None = None
        self._physical_image: _NativeImageHolding | None = None
        try:
            if self._physical_child_control is not None:
                self._physical_child_control._attach_core(self)
            if self._physical_holding is not None:
                self._physical_holding._transfer_to_core(self._identity)
            with self._native_scope():
                # Keep an already supplied holding through optional import failure.
                # Remote-only imports never initialize the optional engine.
                runtime_name = ('actql_local_runtime._wasmtime'
                                if self._physical_holding is not None else 'wasmtime')
                try:
                    wasmtime = import_module(runtime_name)
                except ImportError as error:
                    raise RuntimeError('Python Local requires the optional Wasmtime runtime') from error
                if _compiled_image is not None:
                    _compiled_image.recipe.validate()
                    from ._local_engine import (_configure_selected_engine, _verify_loaded_runtime,
                                                _InitializationLibraryFiles)
                    ffi = import_module(runtime_name + '._ffi')
                    with _InitializationLibraryFiles(_compiled_image.recipe,
                                                     _compiled_image.runtime_library) as originals:
                        _verify_loaded_runtime(_compiled_image, ffi, _initialization_files=originals)
                        if self._physical_holding is not None:
                            self._physical_holding._verify_library(ffi.dll, _installed_image=_compiled_image,
                                                                  _initialization_files=originals)
                self._engine_configuration = wasmtime.Config()
                if _compiled_image is None:
                    # Original raw-Wasm physical diagnostics remain separately
                    # qualified. The installed product never selects this branch.
                    self._engine_configuration.consume_fuel = True
                else:
                    self._pool_ffi = ffi
                    self._pool_configuration = ffi.wasmtime_pooling_allocation_config_new()
                    if not self._pool_configuration:
                        raise RuntimeError('Selected Local pooling configuration is unavailable')
                    _configure_selected_engine(self._engine_configuration, self._pool_configuration,
                                               ffi, wasmtime, _compiled_image.recipe)
                    # Pinned C API clones the pool settings; retire the temporary
                    # configuration only after that copy succeeds.
                    ffi.wasmtime_pooling_allocation_config_delete(self._pool_configuration)
                    self._pool_configuration = None
                self._engine = wasmtime.Engine(self._engine_configuration)
                self._engine_configuration = None
                self._store = wasmtime.Store(self._engine)
                self._store.set_fuel(fuel)
                self._store.set_limits(memory_size=_MEMORY_LIMIT, memories=1)
                if type(_compiled_image) is _InstalledImageFileInput:
                    assert self._physical_holding is not None
                    self._physical_image = _NativeImageHolding(self._physical_holding, _compiled_image)
                    self._physical_image.capture()
                    # Retain the original high-level module before native output
                    # can be produced, including scope-exit/exception failure.
                    self._module = wasmtime.Module.__new__(wasmtime.Module)
                    self._physical_image.deserialize_into(self._engine, self._module, wasmtime, ffi)
                    self._physical_image.close()
                    self._physical_image = None
                elif _compiled_image is None:
                    self._module = wasmtime.Module(self._engine, module)
                else:
                    assert type(_compiled_image) is _InstalledImageInput
                    self._module = wasmtime.Module.deserialize(self._engine, _compiled_image.encoded)
                _validate_core_module(wasmtime, self._module)
                self._linker = wasmtime.Linker(self._engine)
                for name, callback in [('input_byte', self._read),
                                       ('input_cleanup', self._cleanup),
                                       ('reader_stop', self._stopped),
                                       ('native_settled', self._native_settled),
                                       ('native_stopped', self._native_stopped),
                                       ('native_cleaned', self._native_cleaned),
                                       ('publisher_current', self._publisher_current),
                                       ('journal_current', self._journal_current),
                                       ('journal_live_return_clock', self._journal_live_return_clock),
                                       ('journal_schema', self._journal_schema)]:
                    params = [wasmtime.ValType.i32()
                              for _ in _IMPORT_SIGNATURES[name][0].split()]
                    self._linker.define_func('actql_host', name,
                        wasmtime.FuncType(params, [wasmtime.ValType.i64() if
                            _IMPORT_SIGNATURES[name][1] == 'i64' else wasmtime.ValType.i32()]),
                        self._observation_import(name, callback))
                for name, callback in [('input_copy', self._input_copy),
                                       ('journal_query_header', self._journal_query_header),
                                       ('journal_copy_row', self._journal_copy_row),
                                       ('journal_read_scope', self._journal_read_scope),
                                       ('journal_live_return_header', self._journal_live_return_header),
                                       ('journal_read_body_batch', self._journal_read_body_batch),
                                       ('journal_match_exact_rows', self._journal_match_exact_rows),
                                       ('journal_observe_evidence_usage', self._journal_observe_evidence_usage),
                                       ('journal_offer_mutations', self._journal_offer_mutations),
                                       ('journal_staged_mutations', self._journal_staged_mutations)]:
                    params = [wasmtime.ValType.i64() if kind == 'i64' else wasmtime.ValType.i32()
                              for kind in _IMPORT_SIGNATURES[name][0].split()]
                    self._linker.define_func('actql_host', name,
                        wasmtime.FuncType(params, [wasmtime.ValType.i64() if
                            _IMPORT_SIGNATURES[name][1] == 'i64' else wasmtime.ValType.i32()]),
                        self._observation_import(name, callback), access_caller=True)
                for name in ('execution_child_admit', 'execution_child_current',
                             'execution_child_limit', 'execution_child_capacity',
                             'execution_child_report', 'execution_child_stop'):
                    params = [wasmtime.ValType.i64() if item == 'i64' else wasmtime.ValType.i32()
                              for item in _IMPORT_SIGNATURES[name][0].split()]
                    result_type = (wasmtime.ValType.i64() if _IMPORT_SIGNATURES[name][1] == 'i64'
                                   else wasmtime.ValType.i32())
                    child_callback = (self._unavailable_execution_child
                        if self._physical_child_control is None else
                        getattr(self._physical_child_control, name.removeprefix('execution_child_')))
                    self._linker.define_func('actql_host', name,
                        wasmtime.FuncType(params, [result_type]),
                        self._observation_import(name, child_callback), access_caller=True)
                self._linker.define_func('actql_host', 'platform_vm_observation',
                    wasmtime.FuncType([wasmtime.ValType.i64(), wasmtime.ValType.i32()],
                                      [wasmtime.ValType.i64()]),
                    self._observation_import('platform_vm_observation', self._platform_vm_observation),
                    access_caller=True)
                instance = self._linker.instantiate(self._store, self._module)
                self._instance = instance
                self._exports = instance.exports(self._store)
                if self._exports['actql_host_abi_version'](self._store) != LOCAL_CORE_ABI:
                    raise ValueError('Unsupported Local Core ABI version')
                if self._ordinary_host and self._physical_holding is None:
                    self._observe_platform_vm(wasmtime)
                if self._physical_holding is not None:
                    self._observe_original_vm_span(wasmtime)
                    self._validate_original_native_projection(_host_capacity_bytes)
                    from ._local_native_vm import _OriginalVMObservation
                    _OriginalVMObservation._capture(self, wasmtime)
                if self._physical_child_control is not None:
                    if self._physical_vm_observation is None:
                        raise ValueError('Original child VM observation is unavailable')
                    self._physical_child_control._bind_original_vm(self._physical_vm_observation)
                    # The existing portable Owner imports the original child
                    # Ledger/VM/Host capacities. Never fall back to scalar open.
                    self._check('open_live', self._call('buffer', 'open_live',
                                                       transfer_capacity, slots, 1_048_576))
                else:
                    entry = 'open_platform' if self._platform_vm_original is not None else 'open'
                    self._check(entry, self._call('buffer', entry, transfer_capacity,
                                                slots, 1_048_576, resources.planning_work,
                                                resources.attempts, resources.holdings,
                                                resources.transfer_bytes, resources.retained_bytes,
                                                resources.execution_bytes, _host_capacity_bytes))
                if _compiled_image is not None:
                    self._installed_image_sha256 = _compiled_image.sha256
                self._host_fuel_phase = None
        except BaseException as error:
            self._retired = True
            self._closing = True
            try:
                self._dispose()
            except Exception:
                raise LocalCoreInitializationError(self) from error
            raise

    def _platform_vm_observation(self, caller: Any, nonce: int, ordinal: int) -> int:
        """Fixed original platform port, never execution-child permission.

        A live Caller and the already selected Memory type qualify membership.
        Only the Resource Owner binds/allocates its original VM reservation;
        these returned scalar observations cannot be adopted as a fresh Root.
        """
        if self._platform_vm_original is None:
            return -42
        size = self._require_platform_vm_current(caller=caller, nonce=nonce)
        if type(ordinal) is not int:
            return -42
        if ordinal == 0:
            return 1 if self._closing or self._retired else 0
        if ordinal == 1:
            # Capture validated the SAME Memory's immutable selected max.
            return _MEMORY_LIMIT
        if ordinal == 2:
            return size
        return -42

    def _observe_platform_vm(self, runtime: Any) -> None:
        """Bind the actual platform Store/Instance/Memory, never quota DATA.

        The runtime owns allocation and memory growth. This original records
        membership/currentness only: it supplies no Request budget, native
        holding, child admission, fixed address or physical-stop receipt.
        """
        from ._local_native_vm import _context_address
        if (self._platform_vm_original is not None or self._physical_holding is not None
                or self._closed or self._retired or self._closing
                or self._store is None or self._instance is None):
            raise ValueError('Original platform VM is unavailable')
        memory = self._exports.get('memory')
        if not isinstance(memory, runtime.Memory):
            raise ValueError('Original platform Memory is unavailable')
        # Publish the same originals before fallible runtime inspection. The
        # Core retains partial capture and type handles through cleanup failure.
        self._platform_vm_original = (self, self._identity, self._nonce, self._store,
            self._instance, self._exports, memory, _os.getpid(), _context_address(self._store),
            runtime.Memory, runtime.Caller)
        self._platform_vm_type = memory.type(self._store)
        kind = self._platform_vm_type
        if (kind.is_64 or kind.is_shared or type(kind.limits.max) is not int
                or kind.limits.max != _MEMORY_LIMIT // 65536
                or type(kind.limits.min) is not int or not 0 <= kind.limits.min <= kind.limits.max):
            raise ValueError('Original platform VM differs from the selected memory contract')
        self._platform_vm_type.close()
        self._platform_vm_type = None
        self._require_platform_vm_current()

    def _require_platform_vm_current(self, *, caller: Any = None, nonce: int | None = None) -> int:
        """Check the original lifetime; returned current byte length is DATA.

        Growth of the SAME runtime Memory is permitted. Its maximum, current
        size and address never issue an allocation or replace a Resource loan.
        Closing/retired Core metadata may remain observable for actual cleanup;
        normal entry and child admission retain their independent fences.
        """
        from ._local_native_vm import _context_address
        original = self._platform_vm_original
        if (original is None or original[0] is not self or original[1] is not self._identity
                or original[2] != self._nonce or original[3] is not self._store
                or original[4] is not self._instance or original[5] is not self._exports
                or original[6] is not self._exports.get('memory') or original[7] != _os.getpid()
                or self._closed or self._store is None or self._physical_holding is not None
                or _context_address(self._store) != original[8]):
            raise ValueError('Foreign or retired original platform VM')
        memory = original[6]
        size = memory.data_len(self._store)
        if type(size) is not int or not 0 <= size <= _MEMORY_LIMIT:
            raise ValueError('Original platform Memory exceeds its selected bound')
        if nonce is not None and (type(nonce) is not int or nonce != self._nonce):
            raise ValueError('Foreign original platform nonce')
        if caller is not None:
            if (not isinstance(caller, original[10]) or nonce is None
                    or _context_address(caller) != original[8]):
                raise ValueError('Foreign original platform Caller')
            actual = caller.get('memory')
            if (not isinstance(actual, original[9]) or actual.data_len(caller) != size
                    or cast(actual.data_ptr(caller), c_void_p).value !=
                       cast(memory.data_ptr(self._store), c_void_p).value):
                raise ValueError('Foreign original platform Caller Memory')
        return size

    def _observe_original_vm_span(self, wasmtime: Any) -> None:
        """Observe only this instance/Store's original reserved VM backing span.

        This establishes physical membership, not capacity funding or permission.
        Do not accept an address, memory, Store or size from a public caller.
        """
        holding = self._physical_holding
        if (holding is None or self._store is None or self._physical_vm_span is not None
                or self._closed or self._retired or self._closing):
            raise ValueError('Original native VM observation is unavailable')
        memory = self._exports.get('memory')
        if not isinstance(memory, wasmtime.Memory):
            raise ValueError('Original Local instance memory is unavailable')
        self._physical_vm_type = memory.type(self._store)
        limits = self._physical_vm_type.limits
        if (self._physical_vm_type.is_64 or self._physical_vm_type.is_shared
                or type(limits.max) is not int or limits.max != _MEMORY_LIMIT // 65536
                or type(limits.min) is not int or not 0 <= limits.min <= limits.max):
            raise ValueError('Original Local VM reservation differs from its selected contract')
        address = cast(memory.data_ptr(self._store), c_void_p)
        holding._require_live_span(address, _MEMORY_LIMIT)
        if address.value is None:
            raise ValueError('Original Local VM reservation has no physical address')
        self._physical_vm_span = (address.value, _MEMORY_LIMIT)
        self._physical_vm_type.close()
        self._physical_vm_type = None

    def _unavailable_execution_child(self, caller: Any, nonce: int, *arguments: int) -> int:
        """No scalar-open or diagnostic holding supplies parent live authority.

        The installed physical issuer must replace this missing supplier with
        its original channel/native access. A Caller observation is necessary
        but never sufficient for admission, capacity, report or stop authority.
        """
        observation = self._physical_vm_observation
        if observation is None:
            if self._platform_vm_original is not None:
                self._require_platform_vm_current(caller=caller, nonce=nonce)
            return -42
        observation._require_caller(caller, nonce)
        return -42

    def _validate_original_native_projection(self, host_capacity_bytes: int) -> None:
        """Refuse undercounting the original mapping before opening its Root.

        VM membership is a prerequisite for subtracting its existing reserved
        allowance. Child retirement does not release the outer mapping. This
        necessary lower bound does not supply outside Python/SQLite funding or
        adopt a numerical Host profile.
        """
        holding = self._physical_holding
        if (holding is None or self._store is None or self._physical_vm_span is None
                or self._physical_vm_span[1] != _MEMORY_LIMIT
                or self._closed or self._retired or self._closing
                or type(host_capacity_bytes) is not int
                or not 0 < host_capacity_bytes <= 2**63 - 1):
            raise ValueError('Original native capacity projection is unavailable')
        capacity = holding._capacity_bytes()
        if capacity < _MEMORY_LIMIT or capacity - _MEMORY_LIMIT > host_capacity_bytes:
            raise ValueError('Original native holding exceeds its selected Host capacity')

    @contextmanager
    def _native_scope(self) -> Iterator[None]:
        holding: _NativeHoldingLease | None = getattr(self, '_physical_holding', None)
        if holding is None:
            yield
        else:
            with holding._scope():
                yield

    def _call(self, family: str, name: str, *arguments: int) -> int:
        if self._closed or self._retired:
            raise RuntimeError('Local Core is closed')
        if self._invoking:
            error = RuntimeError('Local Core callbacks cannot reenter the instance')
            active = getattr(self, '_invocation_observation', None)
            if active is not None:
                active._fail(error)
            raise error
        if getattr(self, '_ordinary_host', False) and self._host_fuel_phase is None:
            raise RuntimeError('Local Core requires its admitted Host operation')
        platform = getattr(self, '_platform_vm_original', None)
        span = None
        self._invoking = True
        try:
            with self._native_scope():
                observation = getattr(self, '_physical_vm_observation', None)
                if observation is not None:
                    observation._require_core_current()
                if platform is not None:
                    self._require_platform_vm_current()
                export_name = f'actql_{family}_{name}'
                export = self._exports[export_name]
                binding = getattr(self, '_host_current_binding', None)
                if binding is not None:
                    span = binding._new_invocation_observation(export_name)
                    if span is not None:
                        self._invocation_observation = span
                        if platform is not None:
                            # The retained platform instance was validated during construction.
                            span.wasm_export = export_name
                installed = getattr(self, '_installed_read_frame', None)
                if installed is not None:
                    current, reader, serial = installed
                    callbacks = self._journal_callbacks(current.ticket)
                    if (span is None or span.current is not current or span.reader is not reader
                            or callbacks is None or callbacks.physical_reader_serial != serial):
                        raise ValueError('Original installed Read lost its physical scope')
                    span.installed_read_phase = True
                    span.enter()
                    if not span.admitted:
                        raise ValueError('Original installed Read is no longer closed')
                result = export(self._store, self._nonce, *arguments)
                if platform is not None:
                    if self._platform_vm_original is not platform:
                        raise ValueError('Original platform VM changed during its invocation')
                    self._require_platform_vm_current()
                if span is not None:
                    if span.failure is not None:
                        raise span.failure
                    if span.admitted:
                        span.check(physical=True)
        except BaseException as error:
            # The Core may already own the original invocation/ticket. Block
            # new work while retaining this instance for explicit retirement.
            self._closing = True
            if span is not None:
                span._fail(error)
                if span.failure is not error:
                    raise span.failure from error
            raise
        finally:
            if span is not None:
                span.leave()
            self._invocation_observation = None
            self._invoking = False
        if type(result) is not int:
            raise RuntimeError('Invalid Local Core scalar response')
        return result

    def _observation_import(self, name: str, callback: Callable[..., Any]) -> Callable[..., Any]:
        """All imports are effects unless this exact closed transport is audited.

        Effect imports close the physical observation before calling out and
        reacquire it only after returning.
        Unknown future imports therefore cannot silently extend the span.
        """
        # The registered wrapper retains this same bound callback.
        method_name = '_read' if name == 'input_byte' else '_' + name
        original_bridge = (type(callback) is MethodType and callback.__self__ is self
                           and callback.__func__ is getattr(LocalCore, method_name, None))

        def invoke(*args: Any) -> Any:
            span = getattr(self, '_invocation_observation', None)
            if span is not None and span.failure is not None:
                raise span.failure
            if span is None or span.suspended:
                return callback(*args)
            try:
                if not original_bridge:
                    return span.interrupt(callback, *args)
                pure = name in ('input_byte', 'input_copy')
                journal = None
                publisher = None
                if name in ('journal_current', 'journal_read_scope', 'journal_schema',
                            'journal_live_return_header',
                            'journal_query_header', 'journal_copy_row',
                            'journal_match_exact_rows', 'journal_read_body_batch', 'journal_offer_mutations',
                            'journal_staged_mutations', 'journal_observe_evidence_usage'):
                    index = 1 if name in ('journal_query_header', 'journal_copy_row',
                                          'journal_read_scope',
                                          'journal_live_return_header',
                                          'journal_match_exact_rows', 'journal_read_body_batch',
                                          'journal_offer_mutations', 'journal_staged_mutations',
                                          'journal_observe_evidence_usage') else 0
                    ticket = args[index]
                    journal = self._journal_callbacks(ticket)
                    pure = (type(journal) is _JournalCallbacks
                            and journal.current is span.binding._current_observer
                            and (journal.reader is span.reader
                                 or name in ('journal_schema', 'journal_query_header', 'journal_copy_row',
                                             'journal_match_exact_rows', 'journal_read_body_batch',
                                             'journal_offer_mutations', 'journal_staged_mutations',
                                             'journal_observe_evidence_usage')
                                 and self._closed_publication_reader(span, ticket, journal)))
                elif name == 'publisher_current':
                    from ._local_host_binding import _OriginalPublisherPort
                    candidate = self._publisher_callbacks(args[0])
                    if (type(candidate) is _PublisherCallbacks
                            and type(candidate.original) is _OriginalPublisherPort):
                        original = candidate.original
                        memory_closed = self._closed_publisher_memory()
                        if not memory_closed and span.publisher is original:
                            raise ValueError('Original closed Local publisher memory changed')
                        if memory_closed and span._select_publisher(original):
                            publisher, pure = original, True
                elif name == 'platform_vm_observation':
                    # This exact standard Wasmtime path only observes retained
                    # Store/Caller/Memory identities and data_len/data_ptr. Native
                    # VM/child suppliers are never eligible for a closed span.
                    original_vm = getattr(self, '_platform_vm_original', None)
                    runtime = import_module('wasmtime') if original_vm is not None else None
                    pure = (original_vm is not None and original_vm[9] is runtime.Memory
                            and original_vm[10] is runtime.Caller and type(original_vm[3]) is runtime.Store
                            and type(original_vm[6]) is original_vm[9]
                            and type(args[0]) is original_vm[10]
                            and getattr(self, '_physical_holding', None) is None
                            and getattr(self, '_physical_child_control', None) is None
                            and getattr(self, '_physical_vm_observation', None) is None)
                if not pure:
                    return span.interrupt(callback, *args)
                if publisher is not None:
                    if not span.admitted:
                        span.enter()
                    if not span.admitted:
                        # Unsupported before admission keeps every legacy fence.
                        span.publisher = None
                        return span.interrupt(callback, *args)
                    span._guard_publisher()
                if span.admitted:
                    span._guard_sql()
                if span.closed_import:
                    raise ValueError('Reentrant closed Local import')
                span.closed_import = True
                try:
                    result = callback(*args)
                finally:
                    span.closed_import = False
                if journal is not None and journal.failure is not None:
                    raise journal.failure
                if publisher is not None:
                    span._publisher_result(result)
                if span.admitted:
                    span._guard_sql()
                return result
            except BaseException as error:
                raise span._fail(error)
        return invoke

    @contextmanager
    def _host_operation(self, *, initial: bool = False) -> Iterator[None]:
        """One outer operation; internal calls never replenish its fuel.

        The initial factory continues the constructor's original allowance.
        A failed operation fences normal work; only explicit original cleanup
        may obtain its independent finite allowance afterwards.
        """
        if not getattr(self, '_ordinary_host', False):
            yield
            return
        with self._lock:
            if self._host_fuel_phase is not None or self._invoking:
                error = RuntimeError('Original Host operation is already active')
                active = getattr(self, '_invocation_observation', None)
                if active is not None:
                    active._fail(error)
                raise error
            if self._closed or self._retired or self._closing:
                raise RuntimeError('Original Host normal work is fenced')
            sequence = getattr(self, '_host_operation_sequence', 0)
            if type(sequence) is not int or not 0 <= sequence < 2**63 - 1:
                raise RuntimeError('Original Host operation observation identity exhausted')
            if initial:
                if self._host_initial_claimed:
                    raise RuntimeError('Original Host bootstrap was already attempted')
                self._host_initial_claimed = True
            else:
                self._store.set_fuel(_NORMAL_HOST_OPERATION_FUEL)
            self._host_operation_sequence = sequence + 1
            self._host_operation_id = sequence + 1
            self._host_fuel_phase = 'operation'
            scope = object()
            self._host_operation_scope = scope
            self._host_fuel_owner = scope
        try:
            yield
        finally:
            with self._lock:
                retained = getattr(self, '_host_retained_work', None)
                if (self._host_operation_scope is scope and
                        (retained is None or retained[1] is not scope)):
                    self._host_operation_id = 0
                    self._host_fuel_phase = None
                    self._host_operation_scope = None

    def _host_operation_is_current(self, operation: int) -> bool:
        if (type(operation) is not int or not 0 < operation < 2**63
                or self._host_operation_id != operation):
            return False
        if operation == self._host_operation_sequence:
            return True
        resumed = getattr(self, '_host_resumed_read', None)
        return (resumed is not None and resumed[0] is self._host_operation_scope
                and resumed[1] == operation)

    def _capture_saved_read_operation(self) -> Callable[[], AbstractContextManager[None]]:
        """Carry the response's same physical allowance across backpressure."""
        if not getattr(self, '_ordinary_host', False):
            return self._host_operation
        with self._lock:
            scope = self._host_operation_scope
            operation = self._host_operation_id
            if (scope is None or scope is getattr(self, '_host_captured_read', None)
                    or self._host_fuel_phase != 'operation' or self._host_cleanup_depth
                    or self._closing or self._closed or self._retired or self._invoking
                    or getattr(self, '_host_retained_work', None) is not None
                    or self._host_fuel_owner is not scope
                    or operation != self._host_operation_sequence
                    or not self._host_operation_is_current(operation)):
                raise RuntimeError('Original saved Result operation cannot transfer')
            store = self._store
            remaining = store.get_fuel()
            if type(remaining) is not int or not 0 <= remaining <= _NORMAL_HOST_OPERATION_FUEL:
                raise RuntimeError('Original saved Result operation fuel is unavailable')
            self._host_captured_read = scope
        original = (scope, operation)

        @contextmanager
        def resume() -> Iterator[None]:
            nonlocal remaining
            with self._lock:
                if (self._host_fuel_phase is not None or self._host_operation_scope is not None
                        or self._invoking or self._closing or self._closed or self._retired
                        or self._store is not store):
                    raise RuntimeError('Original saved Result operation cannot resume')
                if self._host_fuel_owner is not scope:
                    # Another original operation used the physical counter.
                    # Restore only this operation's remaining allowance.
                    store.set_fuel(remaining)
                    self._host_fuel_owner = scope
                elif store.get_fuel() > remaining:
                    raise RuntimeError('Original saved Result operation fuel was replenished')
                self._host_resumed_read = original
                self._host_operation_scope = scope
                self._host_operation_id = operation
                self._host_fuel_phase = 'operation'
            try:
                yield
            finally:
                with self._lock:
                    try:
                        if not self._closing and self._store is store:
                            remaining = store.get_fuel()
                    finally:
                        self._host_resumed_read = None
                        self._host_operation_scope = None
                        self._host_operation_id = 0
                        self._host_fuel_phase = None

        return resume

    def _retain_work_operation(self, work: OriginalLocalWork) -> None:
        """Hand the current finite allowance to the same physical invocation.

        This is lifetime custody only. It issues no Run permission or fresh fuel
        and does not interpret coroutine cancellation as physical stop.
        """
        work._nominal()
        with self._lock:
            ordinary = getattr(self, '_ordinary_host', False)
            scope = getattr(self, '_host_operation_scope', None) if ordinary else work
            if (scope is None or ordinary and (self._host_fuel_phase != 'operation' or
                    self._host_operation_id <= 0) or self._invoking or
                    getattr(self, '_host_resumed_read', None) is not None or
                    getattr(self, '_host_retained_work', None) is not None or
                    work._invoked or work._on_exit != self._finish_work_operation):
                raise RuntimeError('Original Host operation cannot transfer its physical custody')
            self._host_retained_work = (work, scope, self._host_operation_id if ordinary else 0)

    @contextmanager
    def _borrow_work_operation(self, work: OriginalLocalWork) -> Iterator[bool]:
        """Serialize a same-original control call inside the retained allowance.

        This does not authorize a Run operation. Its existing Owner still
        observes the complete current journal and original Account. A worker
        which has already relinquished the scope must actually exit before
        the caller can begin a separate operation.
        """
        work._nominal()
        with self._lock:
            retained = getattr(self, '_host_retained_work', None)
            if retained is not None:
                ordinary = getattr(self, '_ordinary_host', False)
                if (retained[0] is not work or self._invoking or self._closed or
                        self._retired or self._closing or ordinary and (
                            retained[1] is not self._host_operation_scope or
                            retained[2] != self._host_operation_id or
                            self._host_fuel_phase != 'operation')):
                    raise RuntimeError('Original Host control cannot borrow this physical operation')
                yield True
                return
        # Never keep the Core lock while the caller waits for physical exit.
        yield False

    def _finish_work_operation(self, work: OriginalLocalWork) -> None:
        """Return this original allowance on worker exit or rejected creation.

        A trusted no-child constructor refusal returns operation custody only;
        it is not a task stop/cleanup acknowledgment and never refreshes fuel.
        """
        work._nominal()
        with self._lock:
            ordinary = getattr(self, '_ordinary_host', False)
            retained = getattr(self, '_host_retained_work', None)
            if (retained is None or retained[0] is not work or
                    ordinary and (retained[1] is not self._host_operation_scope or
                    retained[2] != self._host_operation_id or
                    self._host_fuel_phase != 'operation') or self._invoking or
                    not work._invoked or (work._thread is not current_thread() and not (
                        work._creation_refused and work._thread.ident is None
                        and not work._thread.is_alive()))):
                raise RuntimeError('Original Host physical operation custody changed')
            if ordinary:
                self._host_operation_id = 0
                self._host_fuel_phase = None
                self._host_operation_scope = None
            self._host_retained_work = None

    @contextmanager
    def _host_cleanup(self) -> Iterator[None]:
        """Same-original close only; joining never refreshes an active scope."""
        if not getattr(self, '_ordinary_host', False) or self._closed or self._store is None:
            yield
            return
        with self._lock:
            if self._invoking:
                error = RuntimeError('Original Host callback cannot start cleanup')
                active = getattr(self, '_invocation_observation', None)
                if active is not None:
                    active._fail(error)
                raise error
            joined = self._host_fuel_phase is not None
            self._host_cleanup_depth = getattr(self, '_host_cleanup_depth', 0) + 1
            if not joined:
                self._store.set_fuel(_NORMAL_HOST_CLEANUP_FUEL)
                self._host_fuel_owner = None
                self._host_fuel_phase = 'cleanup'
            # This marker describes the actual serialized Core call, not a
            # different thread's cleanup interest between ordinary quanta.
            # Callers must finish synchronous cleanup before leaving this lock;
            # no await, worker join or public backpressure belongs in the frame.
            try:
                yield
            finally:
                self._host_cleanup_depth -= 1
                if not joined:
                    self._host_fuel_phase = None

    @staticmethod
    def _check(operation: str, code: int) -> None:
        if code != 0:
            raise LocalCoreError(operation, code)

    def _read(self, ticket: int, index: int) -> int:
        value = self._inputs.get(ticket)
        if value is None or not 0 <= index < len(value.payload):
            return -1
        return value.payload[index]

    def _native_settled(self, handle: int) -> int:
        return self._native_fact(handle, 0)

    def _native_stopped(self, handle: int) -> int:
        return self._native_fact(handle, 1)

    def _native_cleaned(self, handle: int) -> int:
        return self._native_fact(handle, 2)

    def _native_fact(self, handle: int, fact: int) -> int:
        # Physical exceptions, truthy values and unknown handles are not facts.
        observers = self._native_observers.get(handle)
        if observers is None:
            return 1
        try:
            return 0 if observers[fact]() is True else 1
        except BaseException:
            return 1

    def _input_copy_bytes(self, payload: bytes) -> int:
        original = sys.getsizeof(payload)
        if not getattr(self, '_ordinary_host', False):
            return original
        # Memory.write receives a bytearray, so it makes no hidden second
        # payload copy. The temporary is bounded and charged before fill.
        return original + min(16384, len(payload)) + sys.getsizeof(bytearray())

    def _output_copy_bytes(self, limit: int) -> int:
        complete = 2 * limit + sys.getsizeof(bytearray()) + sys.getsizeof(b'')
        if not getattr(self, '_ordinary_host', False):
            return complete
        # At small bounds, Memory.read's bytearray and its immutable block can
        # overlap the destination. Charge that actual peak, not just two full
        # outputs; large outputs already have the larger final-copy allowance.
        block = (limit + 2 * min(16384, limit)
                 + 2 * sys.getsizeof(bytearray()) + sys.getsizeof(b''))
        return max(complete, block)

    def _closed_publisher_memory(self) -> bool:
        """Only the original standard Wasmtime copy has no supplied callbacks."""
        original = getattr(self, '_platform_vm_original', None)
        if original is None:
            return False
        runtime = import_module('wasmtime')
        memory = original[6]
        if (original[9] is not runtime.Memory or original[10] is not runtime.Caller
                or type(original[3]) is not runtime.Store or type(memory) is not runtime.Memory
                or getattr(self, '_physical_holding', None) is not None
                or getattr(self, '_physical_child_control', None) is not None
                or getattr(self, '_physical_vm_observation', None) is not None):
            return False
        return all(type(method) is MethodType and method.__self__ is owner
                   and method.__func__ is expected for method, owner, expected in (
                       (memory.read, memory, runtime.Memory.read),
                       (memory.data_ptr, memory, runtime.Memory.data_ptr),
                       (memory.data_len, memory, runtime.Memory.data_len)))

    def _bulk_memory_current(self, memory: Any, *, caller: Any = None) -> int | None:
        # This is the same entered instance's fixed linear memory. No address
        # or view escapes the synchronous copy or replaces its original loan.
        if (self._closing or self._closed or self._retired
                or self._exports.get('memory') is not memory):
            raise ValueError('Foreign or retired original Local transfer memory')
        observation = getattr(self, '_physical_vm_observation', None)
        if observation is not None:
            observation._require_core_current()
        if getattr(self, '_platform_vm_original', None) is None:
            return None
        return self._require_platform_vm_current(
            caller=caller, nonce=self._nonce if caller is not None else None)

    def _bulk_memory(self, caller: Any, offset: int, length: int) -> Any:
        memory = self._exports.get('memory')
        self._bulk_memory_current(memory)
        actual = caller.get('memory')
        if (memory is None or actual is None
                or type(offset) is not int or offset < 0
                or type(length) is not int or not 0 < length <= 16384
                or cast(actual.data_ptr(caller), c_void_p).value !=
                   cast(memory.data_ptr(self._store), c_void_p).value):
            raise ValueError('Foreign or invalid original Local transfer memory')
        size = actual.data_len(caller)
        if size > _MEMORY_LIMIT or offset > size or length > size - offset:
            raise ValueError('Original Local transfer exceeds its memory')
        return memory

    def _input_copy(self, caller: Any, ticket: int, start: int,
                    offset: int, length: int) -> int:
        physical = self._inputs.get(ticket)
        if physical is None:
            return -5
        try:
            original = physical.source if physical.source is not None else physical.payload
            memory = self._bulk_memory(caller, offset, length)
            if (type(start) is not int or start < 0 or start > len(original)
                    or length > len(original) - start):
                return -5
            payload = bytearray(memoryview(original)[start:start + length])
            copied = memory.write(caller, payload, offset)
            self._bulk_memory_current(memory)
            if (self._inputs.get(ticket) is not physical
                    or (physical.source if physical.source is not None else physical.payload) is not original
                    or copied != length):
                return -5
            return length
        except BaseException:
            return -5

    def _read_output_block(self, value: _Output, start: int, length: int) -> bytes:
        with self._native_scope():
            self._owned_output(value, value.family)
            physical = self._inputs.get(value.ticket)
            memory = self._exports.get('memory')
            self._bulk_memory_current(memory)
            if (physical is None or type(start) is not int or start < 0
                    or type(length) is not int or not 0 < length <= 16384):
                raise ValueError('Invalid original Local output block')
            offset = self._call('buffer', 'read_block', value.handle, start, length)
            size = memory.data_len(self._store)
            if (size > _MEMORY_LIMIT or offset < 0 or offset > size
                    or length > size - offset):
                raise LocalCoreError('projection_block', offset)
            raw = bytes(memory.read(self._store, offset, offset + length))
            self._bulk_memory_current(memory)
            self._owned_output(value, value.family)
            if self._inputs.get(value.ticket) is not physical or len(raw) != length:
                raise LocalCoreError('projection_block', -5)
            return raw

    @staticmethod
    def _journal_transfer_bytes() -> int:
        # Prior original-ticket reservation covers the identity descriptor,
        # 64-byte Wasm header/control envelope, Python's largest fixed header,
        # and the bounded immutable/mutable block overlap. This is separate
        # from the unchanged fixed VM capacity and existing exact row charges.
        # Referenced inputs/readers/rows remain charged to their existing owners.
        return (sys.getsizeof((None,) * len(_JournalRowTransfer._fields)) + 64 + _JOURNAL_READ_STAMP_BYTES
                + 2 * sys.getsizeof(bytearray()) + sys.getsizeof(b'') + 2 * 16384
                + sys.getsizeof((None, None)) + 2 * sys.getsizeof((None, None, None)))

    def _journal_memory_ranges(self, caller: Any, memory: Any,
                               *ranges: tuple[int, int, int]) -> None:
        if caller is None:
            raise ValueError('Invalid original Local journal memory range')
        size = self._bulk_memory_current(memory, caller=caller)
        if size is None:
            actual = caller.get('memory')
            if (actual is None or memory is None
                    or cast(actual.data_ptr(caller), c_void_p).value !=
                       cast(memory.data_ptr(self._store), c_void_p).value):
                raise ValueError('Foreign original Local journal memory')
            size = actual.data_len(caller)
        if type(size) is not int or not 0 <= size <= _MEMORY_LIMIT:
            raise ValueError('Invalid original Local journal memory range')
        for offset, length, limit in ranges:
            if (type(offset) is not int or offset < 0 or type(length) is not int
                    or not 0 <= length <= limit or offset > size or length > size - offset):
                raise ValueError('Invalid original Local journal memory range')

    def _journal_input_current(self, ticket: int, physical: _PhysicalInput,
                               callbacks: _JournalCallbacks, reader: _NamespaceReader,
                               memory: Any, store: LocalByteStore,
                               current: Callable[[], object]) -> None:
        self._bulk_memory_current(memory)
        if (callbacks.failure is not None or self._inputs.get(ticket) is not physical
                or physical.journal is not callbacks or callbacks.reader is not reader
                or callbacks.store is not store or callbacks.current is not current
                or reader is None or reader.owner is not store):
            if callbacks.failure is not None:
                raise callbacks.failure
            raise ValueError('Original Local journal transfer inputs changed')

    def _journal_row_current(self, ticket: int, callbacks: _JournalCallbacks,
                             original: _JournalRowTransfer, *, ready: bool, started: bool) -> None:
        # The caller captures this immutable tuple before any callback. Do not
        # reload a baseline from mutable callback/descriptor fields on return.
        self._journal_input_current(ticket, original.physical, callbacks, original.reader,
                                    original.memory, original.store, original.current)
        if (original.ticket != ticket or callbacks.transfer is not original
                or callbacks.row is not original.row or callbacks.queried is not True
                or callbacks.store is not original.store or original.reader.owner is not original.store
                or callbacks.current is not original.current
                or original.row[0] is not original.key or original.row[1].payload is not original.body
                or type(original.row[1].generation) is not int
                or original.row[1].generation != original.generation
                or callbacks.transfer_ready is not ready or callbacks.transfer_started is not started):
            raise ValueError('Original Local journal row transfer changed')

    def _journal_write_row_header(self, caller: Any, callbacks: _JournalCallbacks,
                                  transfer: _JournalRowTransfer, header_offset: int) -> int:
        callbacks.transfer = transfer
        callbacks.transfer_ready = callbacks.transfer_started = False
        try:
            ticket = transfer.ticket
            memory: Any = transfer.memory
            self._journal_row_current(ticket, callbacks, transfer, ready=False, started=False)
            header = bytearray(16)
            pack_into('<IIq', header, 0, len(transfer.key), len(transfer.body), transfer.generation)
            if self._bulk_memory(caller, header_offset, 16) is not memory:
                raise ValueError('Original Local journal header memory changed')
            copied = memory.write(caller, header, header_offset)
            if (self._bulk_memory(caller, header_offset, 16) is not memory
                    or type(copied) is not int or copied != 16):
                raise ValueError('Incomplete original Local journal header copy')
            self._journal_row_current(ticket, callbacks, transfer, ready=False, started=False)
            callbacks.transfer_ready = True
            return 0
        except BaseException:
            # Restore the original row receipt for cleanup, even if a callback
            # replaced the visible slot. This cannot authorize another copy.
            callbacks.transfer = transfer
            raise

    def _journal_query_header(self, caller: Any, ticket: int, mode: int,
                              namespace_offset: int, namespace_bytes: int,
                              key_offset: int, key_bytes: int, header_offset: int) -> int:
        if type(ticket) is not int or ticket <= 0:
            return -41
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            physical, reader = self._inputs[ticket], callbacks.reader
            store, current = callbacks.store, callbacks.current
            if (type(mode) is not int
                    or mode not in (0, 1, _JOURNAL_NAME_KEY_SCAN, _JOURNAL_NAME_AUTHENTICATE)
                    or type(namespace_bytes) is not int or not 0 < namespace_bytes <= 4096
                    or type(key_bytes) is not int or not 0 <= key_bytes <= 4096
                    or (mode in (1, _JOURNAL_NAME_AUTHENTICATE) and key_bytes == 0)):
                raise ValueError('Invalid original Local journal header request')
            memory = self._bulk_memory(caller, header_offset, 16)
            self._journal_memory_ranges(caller, memory, (namespace_offset, namespace_bytes, 4096),
                                        (key_offset, key_bytes, 4096))
            for offset, length in ((namespace_offset, namespace_bytes), (key_offset, key_bytes)):
                if length and offset < header_offset + 16 and header_offset < offset + length:
                    raise ValueError('Original Local journal header overlaps request')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            if callbacks.begin(mode, namespace_bytes, key_bytes) != 0:
                return -41
            request = callbacks.request
            index = 0
            for offset, length in ((namespace_offset, namespace_bytes), (key_offset, key_bytes)):
                if not length:
                    continue
                self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
                if self._bulk_memory(caller, offset, length) is not memory:
                    raise ValueError('Original Local journal query memory changed')
                raw = bytes(memory.read(caller, offset, offset + length))
                if self._bulk_memory(caller, offset, length) is not memory:
                    raise ValueError('Original Local journal query memory changed')
                self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
                if callbacks.request is not request:
                    raise ValueError('Original Local journal request changed')
                if len(raw) != length or callbacks.query_copy(index, raw) != length:
                    raise ValueError('Incomplete original Local journal query copy')
                index += length
                del raw
            # The callback still owns the same complete request. Drop only this
            # comparison alias before the actual query allocates its row.
            del request
            code = callbacks.query()
            if code == 1:
                self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
                if callbacks.row is not None or not callbacks.queried or callbacks.release() != 0:
                    raise ValueError('Invalid original Local journal miss')
                return 1
            if code != 0 or callbacks.row is None:
                raise ValueError('Original Local journal query did not produce a row')
            # Pin all returned identities and immutable payload DATA before
            # the next memory/current callback can change either compared side.
            row = callbacks.row
            transfer = _JournalRowTransfer(physical, reader, memory, row, ticket,
                store, current, row[0], row[1].payload, row[1].generation)
            return self._journal_write_row_header(caller, callbacks, transfer, header_offset)
        except BaseException as error:
            return callbacks._fail(error)

    def _mutation_receiver(self, binding: Any, *, publication: bool) -> tuple[int, _JournalCallbacks | None]:
        if binding is None or binding._current is None or binding._observed_reader is None:
            return 0, None
        current = binding._current
        primary = self._inputs.get(current.ticket)
        if (primary is None or primary.journal is None
                or primary.journal.reader is not binding._observed_reader
                or primary.journal.failure is not None):
            return 0, None
        ticket = primary.publication_ticket if publication else current.ticket
        callbacks = self._journal_callbacks(ticket)
        store = binding._publication if publication else binding._store
        if (callbacks is None or callbacks.store is not store
                or callbacks.current is not binding._current_observer or callbacks.reader is None
                or callbacks.reader.owner is not store):
            return 0, None
        return ticket, callbacks

    def _journal_observe_evidence_usage(self, caller: Any, ticket: int, holder: int,
                                        scope_offset: int, scope_bytes: int, max_entries: int,
                                        max_body_bytes: int, response_offset: int) -> int:
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            offer = self._journal_mutation_offer
            binding = self._host_current_binding
            original_ticket, selected = self._mutation_receiver(binding, publication=True)
            reader = callbacks.reader
            span = self._invocation_observation
            if (offer is None or not offer.first_evidence or offer.holder.handle != holder or offer.reader is not reader
                    or offer.group is not None or selected is not callbacks or original_ticket != ticket
                    or reader is None or reader.observe_publication_evidence_usage is None
                    or reader._projected_prewrite is None or not reader._projected_prewrite()
                    or reader.check_frame is None or span is None or not span._reuse_sql_snapshot()
                    or not self._closed_publication_reader(span, ticket, callbacks)
                    or callbacks.request is not None or callbacks.row is not None or callbacks.transfer is not None
                    or scope_bytes != 71):
                raise ValueError('Invalid original Publication evidence inventory frame')
            self._owned_output(offer.holder, 'publication_commit_export')
            reader.check_frame(reader)
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            memory = self._bulk_memory(caller, response_offset, 16)
            self._journal_memory_ranges(caller, memory, (scope_offset, scope_bytes, 71))
            if scope_offset < response_offset + 16 and response_offset < scope_offset + scope_bytes:
                raise ValueError('Original Publication evidence inventory buffers overlap')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            scope = bytes(memory.read(caller, scope_offset, scope_offset + scope_bytes))
            if len(scope) != scope_bytes:
                raise ValueError('Incomplete original Publication evidence scope copy')
            rows, extents = reader.observe_publication_evidence_usage(
                reader, holder, scope.decode('ascii'), max_entries, max_body_bytes)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            reader.check_frame(reader)
            if self._journal_mutation_offer is not offer or offer.group is not None:
                raise ValueError('Original Publication evidence inventory offer changed')
            response = bytearray(16)
            pack_into('<qq', response, 0, rows, extents)
            if memory.write(caller, response, response_offset) != len(response):
                raise ValueError('Incomplete original Publication evidence inventory copy')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            return 0
        except BaseException as error:
            return callbacks._fail(error)

    def _journal_offer_mutations(self, caller: Any, ticket: int, handle: int,
                                           offset: int, size: int) -> int:
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            offer = self._journal_mutation_offer
            binding = self._host_current_binding
            if (offer is None or offer.group is not None or offer.holder.handle != handle
                    or not self._invoking or binding is None or binding._current is None):
                raise ValueError('Invalid original Local mutation offer frame')
            family = offer.holder.family
            start = family == 'material'
            selected_ticket, selected = self._mutation_receiver(binding, publication=not start)
            if (selected_ticket != ticket or selected is not callbacks
                    or callbacks.reader is not offer.reader
                    or offer.reader._projected_prewrite is None or not offer.reader._projected_prewrite()
                    or offer.reader.check_frame is None
                    or callbacks.request is not None or callbacks.row is not None or callbacks.transfer is not None):
                raise ValueError('Invalid original Local mutation offer frame')
            original_current = binding._current
            offer.reader.check_frame(offer.reader)
            self._owned_output(offer.holder, family)
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            memory = self._bulk_memory(caller, offset, 1)
            limit = _START_MUTATION_MAX if start else _DELIVERY_MUTATION_MAX
            self._journal_memory_ranges(caller, memory, (offset, size, limit))
            self._journal_input_current(ticket, physical, callbacks, offer.reader, memory, store, current)
            packet = memory.read(caller, offset, offset + size)
            if len(packet) != size:
                raise ValueError('Incomplete original Local mutation copy')
            group = _decode_journal_mutations(packet, start=start, first_evidence=offer.first_evidence)
            self._journal_input_current(ticket, physical, callbacks, offer.reader, memory, store, current)
            self._owned_output(offer.holder, family)
            offer.reader.check_frame(offer.reader)
            selected_ticket, selected = self._mutation_receiver(binding, publication=not start)
            if (self._journal_mutation_offer is not offer or offer.group is not None
                    or self._host_current_binding is not binding or binding._current is not original_current
                    or selected_ticket != ticket or selected is not callbacks
                    or callbacks.reader is not offer.reader or not offer.reader._projected_prewrite()):
                raise ValueError('Changed original Local mutation offer')
            writer = offer.reader._projected_delivery_write
            serial = 0 if writer is None else writer.offer(handle, group)
            offer.group = group
            return serial
        except BaseException as error:
            return callbacks._fail(error)

    def _journal_staged_mutations(self, caller: Any, ticket: int, holder: int, serial: int,
                                  offset: int, size: int) -> int:
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            binding = self._host_current_binding
            original, selected = self._mutation_receiver(binding, publication=True)
            reader = callbacks.reader
            span = self._invocation_observation
            if (selected is not callbacks or original != ticket or reader is None
                    or reader._projected_delivery_write is None or span is None
                    or not self._closed_publication_reader(span, ticket, callbacks)
                    or self._journal_mutation_offer is not None
                    or callbacks.request is not None or callbacks.row is not None or callbacks.transfer is not None
                    or type(serial) is not int or serial <= 0 or size != 64):
                raise ValueError('Invalid original Publication staged mutation frame')
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            memory = self._bulk_memory(caller, offset, 1)
            self._journal_memory_ranges(caller, memory, (offset, size, 64))
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            revisions, retained = reader._projected_delivery_write.staged(holder, serial)
            response = bytearray(64)
            pack_into('<II', response, 0, len(revisions), retained)
            for ordinal, revision in enumerate(revisions):
                pack_into('<q', response, 8 + ordinal * 8, revision)
            if memory.write(caller, response, offset) != len(response):
                raise ValueError('Incomplete original Publication staged mutation copy')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            return 0
        except BaseException as error:
            return callbacks._fail(error)

    def _capture_delivery_mutations(self, holder: _Output, name: str,
                                    *arguments: int) -> _JournalMutationGroup:
        group, status = self._capture_journal_mutations(holder, 'publication_commit_export', name, *arguments)
        self._check(name, status)
        return group

    def _capture_journal_mutations(self, holder: _Output, family: str, name: str,
                                   *arguments: int) -> tuple[_JournalMutationGroup, int]:
        self._owned_output(holder, family)
        binding = self._host_current_binding
        publication = family == 'publication_commit_export'
        ticket, callbacks = self._mutation_receiver(binding, publication=publication)
        reader = None if callbacks is None else callbacks.reader
        if (reader is None or reader._projected_prewrite is None or not reader._projected_prewrite()
                or self._closing or self._invoking or self._journal_mutation_offer is not None):
            raise ValueError('Original Local mutation receiver is unavailable')
        first_evidence = publication and name == 'prepare_sdk_read_delivery_storage'
        if first_evidence and reader._projected_delivery_write is None:
            raise ValueError('Original Publication evidence writer is unavailable')
        offer = _JournalMutationOffer(holder, reader, first_evidence=first_evidence)
        self._journal_mutation_offer = offer
        try:
            if first_evidence:
                arguments = (*arguments, reader.owner._max_records)
            status = self._call(family, name, holder.handle, *arguments)
            if status < 0:
                self._check(name, status)
            self._owned_output(holder, family)
            selected_ticket, selected = self._mutation_receiver(binding, publication=publication)
            if (offer.group is None or self._journal_mutation_offer is not offer
                    or self._host_current_binding is not binding
                    or selected_ticket != ticket or selected is not callbacks
                    or callbacks.reader is not reader or not reader._projected_prewrite()):
                raise ValueError('Missing or changed original Local mutation offer')
            return offer.group, status
        finally:
            self._journal_mutation_offer = None

    def _journal_read_body_batch(self, caller: Any, ticket: int, mode: int, request_offset: int,
                                 request_bytes: int, response_offset: int,
                                 response_capacity: int, count: int) -> int:
        from ._local_storage import (_BODY_BUNDLE_MAX, _PHYSICAL_BODY_CONTROL,
                                     _BODY_READ_PREPAID, _BODY_READ_STAGED,
                                     _TARGET_READ_KEY_BYTES, _TARGET_READ_KEYS, _STAGED_DELIVERY_BODY_BUNDLE_KEYS)

        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            reader = callbacks.reader
            span = self._invocation_observation
            if type(mode) is not int or not 0 <= mode < 2 * _BODY_READ_PREPAID:
                raise ValueError('Invalid original Local body-bundle mode')
            publication = span is not None and self._closed_publication_reader(span, ticket, callbacks)
            maximum_targets = _TARGET_READ_KEYS
            if mode & (_BODY_READ_PREPAID - 1) == _BODY_READ_STAGED and span is not None and span.saved_read_phase:
                maximum_targets = _STAGED_DELIVERY_BODY_BUNDLE_KEYS
            if (reader is None or span is None or not span._reuse_sql_snapshot()
                    or not (span.reader is reader and span.current.ticket == ticket or publication)
                    or callbacks.request is not None or callbacks.row is not None
                    or callbacks.transfer is not None
                    or not 0 < count <= maximum_targets
                    or not 0 < request_bytes <= _TARGET_READ_KEY_BYTES
                    or not _PHYSICAL_BODY_CONTROL <= response_capacity <= _BODY_BUNDLE_MAX):
                raise ValueError('Invalid original Local body-bundle frame')
            read_batch = reader.read_body_batch
            if read_batch is None:
                raise ValueError('Original Local body-batch port is unavailable')
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            # Verify the original memory separately from the per-copy helper's
            # small window. The reserved bundle uses its own closed range.
            memory = self._bulk_memory(caller, response_offset, 1)
            ranges = ((request_offset, request_bytes, _TARGET_READ_KEY_BYTES),
                      (response_offset, response_capacity, _BODY_BUNDLE_MAX))
            self._journal_memory_ranges(caller, memory, *ranges)
            if (request_offset < response_offset + response_capacity
                    and response_offset < request_offset + request_bytes):
                raise ValueError('Original Local body-bundle buffers overlap')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            wire = memory.read(caller, request_offset, request_offset + request_bytes)
            if len(wire) != request_bytes:
                raise ValueError('Incomplete original Local body-bundle request')
            requests = []
            pos = 0
            for _ in range(count):
                if request_bytes - pos < 12:
                    raise ValueError('Incomplete original Local body-bundle key')
                table_bytes, key_bytes, limit = unpack_from('<III', wire, pos)
                pos += 12
                end = pos + table_bytes + key_bytes
                if not 0 < table_bytes <= 4096 or not 0 < key_bytes <= 4096 or end > request_bytes:
                    raise ValueError('Invalid original Local body-bundle key extent')
                table = wire[pos:pos + table_bytes].decode('utf-8')
                key = wire[pos + table_bytes:end].decode('utf-8')
                requests.append((table, key, limit))
                pos = end
            if pos != request_bytes:
                raise ValueError('Trailing original Local body-bundle request bytes')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            if publication:
                response = read_batch(reader, tuple(requests), response_capacity, current, mode, span)
            else:
                response = read_batch(reader, tuple(requests), response_capacity, current, mode)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            self._journal_memory_ranges(caller, memory, *ranges)
            if (type(response) not in (bytes, bytearray)
                    or not _PHYSICAL_BODY_CONTROL <= len(response) <= response_capacity):
                raise ValueError('Invalid original Local body batch response')
            copied = memory.write(caller, response, response_offset)
            if type(copied) is not int or copied != len(response):
                raise ValueError('Incomplete original Local body-bundle copy')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            return copied
        except BaseException as error:
            return callbacks._fail(error)

    def _journal_match_exact_rows(self, caller: Any, ticket: int, offset: int,
                                  size: int, count: int) -> int:
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            reader = callbacks.reader
            span = self._invocation_observation
            if (type(count) is not int or not 1 <= count <= 16 or type(size) is not int
                    or not 24 * count <= size <= 16384 or callbacks.request is not None
                    or callbacks.row is not None or callbacks.transfer is not None
                    or reader is None or reader.match_exact_rows is None
                    or reader.check_unchanged is None or span is None
                    or not (span.reader is reader and span.current.ticket == ticket
                            or reader.accepts_readonly_body_batch
                            and self._closed_publication_reader(span, ticket, callbacks))
                    or span.effect_seen or not span._reuse_sql_snapshot()):
                raise ValueError('Invalid original Local exact-row frame')
            span.check()
            reader.check_unchanged(reader)
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            memory = self._bulk_memory(caller, offset, size)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            wire = memory.read(caller, offset, offset + size)
            if len(wire) != size or self._bulk_memory(caller, offset, size) is not memory:
                raise ValueError('Original Local exact-row memory changed')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            rows = []
            pos = 0
            for _ in range(count):
                if size - pos < 24:
                    raise ValueError('Incomplete original Local exact-row header')
                table_bytes, key_bytes, revision, body_bytes = unpack_from('<IIqq', wire, pos)
                pos += 24
                key_start = pos + table_bytes
                body_start = key_start + key_bytes
                end = body_start + body_bytes
                if (not 0 < table_bytes <= 4096 or not 0 < key_bytes <= 4096
                        or revision < 0 or body_bytes < 0 or end > size):
                    raise ValueError('Invalid original Local exact-row extent')
                namespace = wire[pos:key_start].decode('utf-8')
                key = wire[key_start:body_start].decode('utf-8')
                rows.append((namespace, key, revision, bytes(memoryview(wire)[body_start:end])))
                pos = end
            if pos != size:
                raise ValueError('Trailing original Local exact-row bytes')
            decision = reader.match_exact_rows(reader, tuple(rows), current)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            span.check()
            if type(decision) is not int or decision not in (-41, 0, 1):
                raise ValueError('Invalid original Local exact-row result')
            return decision
        except BaseException as error:
            return callbacks._fail(error)

    def _journal_copy_row(self, caller: Any, ticket: int, key_offset: int,
                          key_bytes: int, body_offset: int, body_bytes: int) -> int:
        if type(ticket) is not int or ticket <= 0:
            return -41
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        transfer = callbacks.transfer
        try:
            if (type(transfer) is not _JournalRowTransfer or callbacks.transfer_ready is not True
                    or callbacks.transfer_started is not False
                    or type(key_bytes) is not int or key_bytes != len(transfer.key)
                    or type(body_bytes) is not int or body_bytes != len(transfer.body)):
                raise ValueError('Invalid original Local journal row copy')
            # Set the one-shot control before the first callback. Every return
            # must retain these exact booleans and the same immutable receipt.
            callbacks.transfer_started = True
            self._journal_row_current(ticket, callbacks, transfer, ready=True, started=True)
            memory = transfer.memory
            ranges = ((key_offset, key_bytes, 4096), (body_offset, body_bytes, 262144))
            self._journal_memory_ranges(caller, memory, *ranges)
            if body_bytes and key_offset < body_offset + body_bytes and body_offset < key_offset + key_bytes:
                raise ValueError('Original Local journal row fields overlap')
            for field, offset, length in ((0, key_offset, key_bytes), (1, body_offset, body_bytes)):
                for index in range(0, length, 16384):
                    count = min(16384, length - index)
                    self._journal_row_current(ticket, callbacks, transfer, ready=True, started=True)
                    # Memory.write accepts this bytearray without another copy.
                    raw = bytearray(callbacks.row_copy(field, index, count))
                    self._journal_row_current(ticket, callbacks, transfer, ready=True, started=True)
                    copied = memory.write(caller, raw, offset + index)
                    if type(copied) is not int or copied != count or len(raw) != count:
                        raise ValueError('Incomplete original Local journal row copy')
                    self._journal_row_current(ticket, callbacks, transfer, ready=True, started=True)
                    del raw
            # The synchronous writes use the admitted Caller and original
            # Memory. Reobserve them before the transient row can retire.
            self._journal_memory_ranges(caller, memory, *ranges)
            self._journal_row_current(ticket, callbacks, transfer, ready=True, started=True)
            # Successful transport alone retires this transient row. It does
            # not retire the ticket, authorize a decision or acknowledge COMMIT.
            return callbacks.release()
        except BaseException as error:
            if type(transfer) is _JournalRowTransfer:
                callbacks.transfer = transfer
            return callbacks._fail(error)

    def _closed_publication_reader(self, span: Any, ticket: int, callbacks: _JournalCallbacks) -> bool:
        primary = self._inputs.get(span.current.ticket)
        reader = callbacks.reader
        return (primary is not None and primary.publication_ticket == ticket
                and primary.journal is not None and primary.journal.reader is span.reader
                and callbacks.store is span.binding._publication and reader is not None
                and reader.owner is callbacks.store and reader.check_unchanged is not None
                and (reader.accepts_readonly_body_batch or reader._delivery_read_baseline is not None))

    def _journal_callbacks(self, ticket: int) -> _JournalCallbacks | None:
        value = self._inputs.get(ticket)
        return None if value is None else value.journal

    def _journal_current(self, ticket: int) -> int:
        callbacks = self._journal_callbacks(ticket)
        return -41 if callbacks is None else callbacks.check_current()

    def _journal_schema(self, ticket: int) -> int:
        callbacks = self._journal_callbacks(ticket)
        return -41 if callbacks is None else callbacks.schema()

    def _journal_live_return_clock(self, ticket: int) -> int:
        """Sample the original installation clock through its entered read."""
        from ._local_host_binding import OriginalHostBinding
        binding = self._host_current_binding
        callbacks = self._journal_callbacks(ticket)
        if (not self._invoking or type(binding) is not OriginalHostBinding
                or callbacks is None or callbacks.failure is not None
                or callbacks.current is not binding._current_observer
                or binding._current is not self._loans.get(ticket)
                or callbacks.reader is None or callbacks.reader is not binding._observed_reader):
            raise ValueError('Original Local return clock is unavailable')
        binding._nominal()
        loan, reader, epoch = binding._current, callbacks.reader, binding._epoch
        if not binding._active or binding._closing or epoch._original is not epoch:
            raise ValueError('Original Local return clock is retired')
        self._owned_output(loan, 'current')
        source = epoch._now
        observed = source()
        binding._nominal()
        if (type(observed) is not int or not 0 <= observed < 2**63
                or not binding._active or binding._closing or epoch._original is not epoch
                or self._host_current_binding is not binding
                or self._journal_callbacks(ticket) is not callbacks
                or callbacks.reader is not reader or binding._observed_reader is not reader
                or binding._epoch is not epoch or epoch._now is not source
                or binding._current is not loan or loan is not self._loans.get(ticket)):
            raise ValueError('Original Local return clock changed or is invalid')
        self._owned_output(loan, 'current')
        return observed

    def _journal_live_return_header(self, caller: Any, ticket: int, key_offset: int,
                                    key_bytes: int, header_offset: int) -> int:
        """Move the original Run revision and byte extent as two little-endian i64s."""
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        try:
            loan = self._loans.get(ticket)
            reader = callbacks.reader
            if (not self._invoking or type(loan) is not _Output or loan.family != 'current'
                    or reader is None or reader.query_current is None or key_bytes != 71
                    or callbacks.request is not None or callbacks.row is not None
                    or callbacks.transfer is not None):
                raise ValueError('Invalid original Local return header observation')
            self._owned_output(loan, 'current')
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            memory = self._bulk_memory(caller, header_offset, 16)
            self._journal_memory_ranges(caller, memory, (key_offset, key_bytes, 71))
            if key_offset < header_offset + 16 and header_offset < key_offset + key_bytes:
                raise ValueError('Original Local return header overlaps the Run key')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            raw = bytes(memory.read(caller, key_offset, key_offset + key_bytes))
            if len(raw) != key_bytes:
                raise ValueError('Incomplete original Local return Run key')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            key = raw.decode('ascii')
            found = reader.query_current(reader, 1, 'client_sqlite_saved_run_current', key, current)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            self._owned_output(loan, 'current')
            if found is None:
                return 1
            observed_key, row = found
            if observed_key != key or len(row.payload) != 4:
                raise ValueError('Invalid original Local return Run header')
            header = bytearray(16)
            pack_into('<qq', header, 0, row.generation, int.from_bytes(row.payload, 'little'))
            if memory.write(caller, header, header_offset) != len(header):
                raise ValueError('Incomplete original Local return Run header')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            return 0
        except BaseException as error:
            return callbacks._fail(error)

    def _journal_read_scope(self, caller: Any, ticket: int, mode: int, stamp_offset: int) -> int:
        """Observe the original reader for the guest's bounded journal phase."""
        if type(mode) is not int or not 0 <= mode <= 3:
            return -41
        if mode == 3:
            return self._begin_saved_read_scope(caller, ticket, stamp_offset)
        return self._observe_journal_read_scope(
            ticket, live_claim=mode != 0, stamp_output=(caller, stamp_offset) if mode == 2 else None)

    def _observe_journal_read_scope(self, ticket: int, *, evidence_serial: bool = True,
                                    live_claim: bool = False,
                                    stamp_output: tuple[Any, int] | None = None) -> int:
        """Check physical scope custody without selecting a business operation."""
        from ._local_host_binding import _InvocationObservation
        if type(ticket) is not int or ticket <= 0:
            return -41
        callbacks = self._journal_callbacks(ticket)
        if callbacks is None or callbacks.failure is not None:
            return -41
        loan = self._loans.get(ticket)
        if type(loan) is not _Output or loan.family != 'current':
            return -41
        try:
            self._owned_output(loan, 'current')
        except ValueError:
            return -41
        span = getattr(self, '_invocation_observation', None)
        if type(span) is not _InvocationObservation:
            return 0
        projection_export = span.wasm_export in (
            'actql_submission_produce',
            'actql_submission_advance_saved_read',
            'actql_submission_read_saved_admission',
            'actql_submission_validate_append',
            'actql_material_validate_submitted_rows',
            'actql_material_length',
        )
        if ((live_claim or not evidence_serial or projection_export) and span.wasm_export is not None
                and span.closed_import and not span.suspended and not span.effect_seen
                and not span.admitted):
            if (span.current.ticket != ticket or callbacks.reader is not span.reader
                    or callbacks.current is not span.binding._current_observer):
                raise span._fail(ValueError('Foreign original census reader'))
            span.enter()
        uninterrupted = (span.wasm_export is not None and span.admitted
                         and span.closed_import and not span.suspended and not span.effect_seen)
        if live_claim and not uninterrupted:
            return 0
        journal_projection = uninterrupted and projection_export
        # Saved descriptor and EOF evidence share only an actual read-only
        # frame. A writer observes its own physical predecessor and successor.
        saved_reader_evidence = (evidence_serial and span.reader.accepts_readonly_body_batch
            and span.wasm_export in (
                'actql_submission_advance_saved_read',
                'actql_publication_commit_export_acquire_reader_evidence',
            ))
        reader_serial = journal_projection or saved_reader_evidence or live_claim
        if not live_claim and not journal_projection and not span.supports_saved_census_read():
            return 0
        if (span.current.ticket != ticket or callbacks.reader is not span.reader
                or callbacks.current is not span.binding._current_observer
                or (reader_serial and callbacks.physical_reader_serial <= 0)):
            raise span._fail(ValueError('Foreign original census reader'))
        span.check()
        reader = span.reader
        sample = reader.read_stamp
        if stamp_output is None or sample is None:
            unchanged = reader.check_unchanged
            if unchanged is None:
                raise span._fail(ValueError('Original census reader is unavailable'))
            unchanged(reader)
        else:
            caller, offset = stamp_output
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            serial = callbacks.physical_reader_serial
            if callbacks.request is not None or callbacks.row is not None or callbacks.transfer is not None:
                raise span._fail(ValueError('Original Local read stamp has an unfinished row transfer'))
            memory = self._bulk_memory(caller, offset, _JOURNAL_READ_STAMP_BYTES)
            device, inode, version = sample(reader)
            wire = bytearray(_JOURNAL_READ_STAMP_BYTES)
            returned = span.binding._returned_stamped_reader
            pack_into('<QQqQq', wire, 0, device, inode, version, returned, reader.stamped_write_serial)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            if self._bulk_memory(caller, offset, _JOURNAL_READ_STAMP_BYTES) is not memory:
                raise span._fail(ValueError('Original Local read stamp memory changed'))
            copied = memory.write(caller, wire, offset)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            if (type(copied) is not int or copied != _JOURNAL_READ_STAMP_BYTES
                    or self._bulk_memory(caller, offset, _JOURNAL_READ_STAMP_BYTES) is not memory
                    or callbacks.physical_reader_serial != serial):
                raise span._fail(ValueError('Incomplete original Local read stamp copy'))
        span._guard_originals()
        # Only the selected bounded reads compare a physical reader serial.
        # Other Saved delivery checks are invocation-local.
        return callbacks.physical_reader_serial if reader_serial else 1

    def _journal_can_begin_saved_read(self, span: _InvocationObservation | None) -> bool:
        from ._local_host_binding import _InvocationObservation
        return type(span) is _InvocationObservation and span.wasm_export in (
            'actql_submission_produce',
            'actql_submission_read_saved_admission',
            'actql_submission_advance_saved_read',
            'actql_publication_commit_export_prepare_sdk_read_delivery_storage',
            'actql_publication_commit_export_validate_sdk_read_delivery_storage',
            'actql_publication_commit_export_prepare_sdk_saved_payload',
            'actql_publication_commit_export_prepare_sdk_payload_input',
            'actql_publication_commit_export_produce_sdk_payload_chunk',
            'actql_publication_commit_export_produce_sdk_terminal_storage')

    def _begin_saved_read_scope(self, caller: Any, ticket: int, offset: int) -> int:
        """Enter the exact Saved read phase, optionally lending its Publication predecessor."""
        span = getattr(self, '_invocation_observation', None)
        if span is None or not self._journal_can_begin_saved_read(span):
            return 0
        status = self._observe_journal_read_scope(ticket, evidence_serial=False)
        if status <= 0:
            return status
        span.saved_read_phase = True
        if span.wasm_export in (
                'actql_publication_commit_export_prepare_sdk_read_delivery_storage',
                'actql_publication_commit_export_produce_sdk_terminal_storage'):
            self._copy_saved_publication_predecessor(caller, offset, span)
        return 1

    def _copy_saved_publication_predecessor(self, caller: Any, offset: int,
                                            span: _InvocationObservation) -> None:
        binding = span.binding
        ticket, callbacks = self._mutation_receiver(binding, publication=True)
        returned = binding._returned_publication_reader
        if (callbacks is None or callbacks.reader is None or returned <= 0
                or callbacks.store._connection is not binding._read_connections[1]):
            return
        reader = callbacks.reader
        observe = reader.publication_predecessor
        serial = callbacks.physical_reader_serial
        if observe is None or not 0 < returned < serial:
            return
        try:
            sample = observe(reader)
            if sample is None:
                return
            physical, store, current = self._inputs[ticket], callbacks.store, callbacks.current
            memory = self._bulk_memory(caller, offset, _PUBLICATION_PREDECESSOR_BYTES)
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            device, inode, version = sample[0]
            wire = bytearray(_PUBLICATION_PREDECESSOR_BYTES)
            pack_into('<qQQqQq', wire, 0, serial, device, inode, version, returned, sample[1])
            if (self._bulk_memory(caller, offset, _PUBLICATION_PREDECESSOR_BYTES) is not memory
                    or memory.write(caller, wire, offset) != _PUBLICATION_PREDECESSOR_BYTES):
                raise ValueError('Incomplete original Publication predecessor copy')
            self._journal_input_current(ticket, physical, callbacks, reader, memory, store, current)
            if (callbacks.physical_reader_serial != serial or binding._returned_publication_reader != returned
                    or observe(reader) != sample):
                raise ValueError('Original Publication predecessor changed during copy')
            span._guard_originals()
        except BaseException as failure:
            raise span._fail(failure)

    def reserve_host_current(self, source: _Input, *, store: LocalByteStore,
                             publication: LocalByteStore, current: Callable[[], object],
                             cleanup: Callable[[], bool]) -> _Output:
        """Retain the two independent physical tickets under one current loan.

        Only Core inspects adoption and issues original current scope metadata.
        The trusted Host current port checks retained filesystem/settings/epoch
        and generation facts; it cannot return a caller permission boolean.
        """
        with self._lock:
            self._owned_input(source)
            if (self._closing or type(store) is not LocalByteStore
                    or type(publication) is not LocalByteStore or publication is store
                    or not callable(current) or not callable(cleanup)):
                raise ValueError('Invalid original Local current reservation')
            ticket = self._next_ticket
            publication_ticket = ticket + 1
            if publication_ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket = publication_ticket + 1
            callbacks = _JournalCallbacks(current, store)
            publication_callbacks = _JournalCallbacks(current, publication)
            child = _PhysicalInput(b'', lambda: False, lambda _: False, journal=publication_callbacks)

            def retire() -> bool:
                if (callbacks.reader is not None or publication_callbacks.reader is not None
                        or self._inputs.get(publication_ticket) is not child
                        or cleanup() is not True):
                    return False
                callbacks.release()
                publication_callbacks.release()
                del self._inputs[publication_ticket]
                return True

            self._inputs[ticket] = _PhysicalInput(
                b'', retire, lambda _: True, journal=callbacks, publication_ticket=publication_ticket)
            self._inputs[publication_ticket] = child
            limit = _HOST_AUTHORITY_SCOPE_CID_BYTES
            from ._local_host_binding import _InvocationObservation
            # Preserve the existing input-decoder and original row allowances.
            allowance = (2 * (source.length + 256) + 2 * 262144 + 4096 + sys.getsizeof(callbacks)
                         + self._journal_transfer_bytes()
                         + sys.getsizeof(self._inputs[ticket])
                         + sys.getsizeof(object.__new__(_InvocationObservation))
                         + sys.getsizeof((None,) * 4)
                         # Bounded pre-admission reader slot and two closure
                         # records/cell arrays; referenced originals stay owned.
                         + 4096
                         # Four fixed task-material keys and their header
                         # entries, original iterator and frame cleanup state.
                         + 4096
                         # Two installed Read marks and their original point aliases.
                         # The Step and publication read still own their bodies.
                         + 1024
                         + sys.getsizeof(publication_callbacks) + sys.getsizeof(child)
                         + self._journal_transfer_bytes() + 2 * 262144)
            handle = self._call('current', 'reserve', source.handle, ticket, publication_ticket, allowance)
            if handle <= 0:
                del self._inputs[publication_ticket]
                del self._inputs[ticket]
                raise LocalCoreError('reserve_host_current', handle)
            value = _Output(self._identity, ticket, handle, limit, 'current')
            self._loans[ticket] = value
            return value

    def _next_physical_reader_serial(self) -> int:
        serial = getattr(self, '_journal_reader_serial', 0)
        if type(serial) is not int or not 0 <= serial < 2**63 - 1:
            raise ValueError('Original Local physical reader sequence exhausted')
        self._journal_reader_serial = serial + 1
        return serial + 1

    @contextmanager
    def host_current_frame(self, value: _Output, reader: _NamespaceReader) -> Iterator[int]:
        """Use this ticket only inside the original transaction/thread loan.

        No reader survives the frame. Failure retains its original callback
        cause and query copies for explicit cleanup. The frame does not begin,
        commit, rollback, adopt, authorize or repair the physical transaction.
        """
        with self._lock:
            self._owned_output(value, 'current')
            callbacks = self._journal_callbacks(value.ticket)
            if (self._closing or type(reader) is not _NamespaceReader or callbacks is None
                    or reader.owner is not callbacks.store or callbacks.reader is not None
                    or callbacks.failure is not None):
                raise ValueError('Invalid original Local current transaction loan')
            serial = reader.entered_serial or self._next_physical_reader_serial()
            callbacks.physical_reader_serial = serial
            callbacks.reader = reader
            prior_binding = getattr(self, '_host_current_binding', None)
            try:
                if callbacks.check_current() != 0:
                    assert callbacks.failure is not None
                    raise callbacks.failure
                from ._local_host_binding import OriginalHostBinding
                receiver = getattr(callbacks.current, '__self__', None)
                if (type(receiver) is OriginalHostBinding and receiver._core is self
                        and callbacks.current is receiver._current_observer):
                    self._host_current_binding = receiver
                yield serial
                if callbacks.failure is not None:
                    raise callbacks.failure
            except Exception as error:
                if callbacks.failure is not None and callbacks.failure is not error:
                    raise callbacks.failure from error
                raise
            finally:
                self._host_current_binding = prior_binding
                callbacks.reader = None
                callbacks.physical_reader_serial = 0

    @contextmanager
    def host_publication_frame(self, value: _Output, reader: _NamespaceReader, *,
                               returned: int | None = None) -> Iterator[int | None]:
        """Lend the original Publication reader inside an entered Journal frame."""
        with self._lock:
            self._owned_output(value, 'current')
            original = self._inputs[value.ticket]
            journal = original.journal
            callbacks = self._journal_callbacks(original.publication_ticket)
            if (self._closing or journal is None or journal.reader is None or journal.failure is not None
                    or type(reader) is not _NamespaceReader or callbacks is None
                    or callbacks.current is not journal.current or callbacks.store is journal.store
                    or reader.owner is not callbacks.store or callbacks.reader is not None
                    or callbacks.failure is not None):
                raise ValueError('Invalid original Local Publication transaction loan')
            serial = (self._next_physical_reader_serial()
                      if returned is not None or reader.publication_predecessor is not None else 0)
            callbacks.reader = reader
            callbacks.physical_reader_serial = serial
            try:
                # Observe the actual Publication catalog in its own
                # transaction before lending the namespace reader to Core.
                if callbacks.schema() != 1:
                    assert callbacks.failure is not None
                    raise callbacks.failure
                marked = (self.host_installed_read(value, reader, serial, returned,
                                                   publication=True)
                          if returned is not None else _nullcontext(False))
                with marked as available:
                    yield serial if available else None
                    if callbacks.check_current() != 0:
                        assert callbacks.failure is not None
                        raise callbacks.failure
            except BaseException as error:
                if callbacks.failure is not None and callbacks.failure is not error:
                    raise callbacks.failure from error
                raise
            finally:
                callbacks.reader = None
                callbacks.physical_reader_serial = 0

    def _host_installation_input(self, value: _Output, binding: _OriginalHostBinding,
                                 original: _Input, adoption: bytes) -> int:
        if binding._input is not original or binding._current is not value or not binding._active:
            raise ValueError('Original Local installation input is unavailable')
        self._owned_input(original)
        packet = self._inputs[original.ticket].payload
        if len(packet) < _HOST_CURRENT_HEADER.size:
            raise ValueError('Original Local installation input is incomplete')
        _, _, account_bytes, adoption_bytes, *_ = _HOST_CURRENT_HEADER.unpack_from(packet)
        adoption_at = _HOST_CURRENT_HEADER.size + account_bytes
        if (not 0 < adoption_bytes <= 8192 or adoption_at + adoption_bytes > len(packet)
                or memoryview(packet)[adoption_at:adoption_at + adoption_bytes] != adoption):
            raise ValueError('Original Local installation evidence changed')
        return original.handle

    def _enter_host_read(self, value: _Output, ticket: int, installation: int, serial: int,
                         stamp: _SQLiteReadStamp, returned: int, writer: int, *,
                         reuse: bool = False, closed_read: bool = True, epoch_pinned: bool = False) -> int:
        device, inode, version = stamp
        # The file identities use their unsigned bits in the signed ABI fields.
        device = device - (1 << 64) if device >= (1 << 63) else device
        inode = inode - (1 << 64) if inode >= (1 << 63) else inode
        mode = int(reuse) + (2 if writer >= 0 and not closed_read else 0) + 4 * epoch_pinned
        return self._call('current', 'enter_read', value.handle, ticket, installation, mode,
                          serial, device, inode, version, returned, writer)

    def _leave_host_read(self, value: _Output, ticket: int, serial: int) -> None:
        try:
            self._check('leave_host_installed_read', self._call(
                'current', 'leave_read', value.handle, ticket, serial))
        except BaseException:
            self._closing = True
            raise

    @contextmanager
    def reuse_host_installation_read(self, binding: _OriginalHostBinding, value: _Output,
                                     original: _Input, adoption: bytes, sample: _SQLiteReadObservation,
                                     returned: int, *, closed_read: bool = True,
                                     epoch_pinned: bool = False) -> Iterator[int]:
        """Lend the same original SQLite read while Common selects retained installation facts."""
        self._owned_output(value, 'current')
        callbacks = self._journal_callbacks(value.ticket)
        snapshot, stamp, writer = sample
        if (callbacks is None or callbacks.failure is not None or callbacks.reader is not None
                or callbacks.store is not binding._store or callbacks.current is not binding._current_observer
                or callbacks.store._connection is not binding._read_connections[0]
                or snapshot[0] is not binding._read_connections[0] or not snapshot[0].in_transaction
                or callbacks.store._physical._snapshot_identity() != snapshot
                or binding._observed_reader is not None or self._closing):
            raise ValueError('Original Local installation read is unavailable')
        original_input = self._host_installation_input(value, binding, original, adoption)
        serial = self._next_physical_reader_serial()
        outcome = self._enter_host_read(value, value.ticket, original_input, serial, stamp, returned, writer,
                                        reuse=True, closed_read=closed_read, epoch_pinned=epoch_pinned)
        if outcome == 1:
            yield 0
            return
        self._check('enter_retained_host_installation_read', outcome)
        try:
            yield serial
        except BaseException as primary:
            try:
                self._leave_host_read(value, value.ticket, serial)
            except BaseException as cleanup:
                raise primary from cleanup
            raise
        else:
            self._leave_host_read(value, value.ticket, serial)

    @contextmanager
    def host_installed_read(self, value: _Output, reader: _NamespaceReader,
                            serial: int, returned: int, *, publication: bool = False,
                            installation: tuple[_Input, bytes] | None = None,
                            closed_read: bool = True, lend_facts: bool = False) -> Iterator[bool]:
        """Lend the exact installation reader and any physically available Read mark."""
        journal = self._host_current_ready(value)
        active = getattr(self, '_installed_read_frame', None)
        ticket = self._inputs[value.ticket].publication_ticket if publication else value.ticket
        callbacks = self._journal_callbacks(ticket) if publication else journal
        binding = getattr(self, '_host_current_binding', None)
        if (callbacks is None or binding is None or callbacks.reader is not reader
                or callbacks.store._connection is not binding._read_connections[int(publication)]
                or callbacks.physical_reader_serial != serial
                or publication and (journal.reader is None or journal.physical_reader_serial <= 0
                                    or active is not None and (active[0] is not value
                                                               or active[1] is not journal.reader)
                                    or not reader.accepts_readonly_body_batch)
                or not publication and active is not None):
            raise ValueError('Foreign or reentrant original installed Read')
        installation_input = 0
        if not publication:
            if installation is None or binding._observed_reader is not reader:
                raise ValueError('Original Local installation input is unavailable')
            installation_input = self._host_installation_input(value, binding, *installation)
        sample = (reader.read_stamp if (closed_read or lend_facts)
                  and reader.stamped_write_serial >= 0 else None)
        stamped = sample is not None
        if publication and not stamped:
            yield False
            return
        stamp = (0, 0, 0) if sample is None else sample(reader)
        writer = reader.stamped_write_serial if stamped else -1
        preentered = reader.entered_serial == serial and not publication and stamped
        if reader.entered_serial and not preentered:
            raise ValueError('Foreign retained Local installation reader')
        epoch_fence = reader.epoch_fence
        if epoch_fence is not None and (publication or epoch_fence is not binding._frame_epoch):
            raise ValueError('Foreign original epoch fence')
        if not preentered:
            self._check('enter_host_installed_read', self._enter_host_read(
                value, ticket, installation_input, serial, stamp, returned if stamped else 0, writer,
                closed_read=closed_read, epoch_pinned=stamped and epoch_fence is not None))
        if not publication and stamped and closed_read:
            self._installed_read_frame = (value, reader, serial)

        def relinquish() -> None:
            if not publication:
                self._installed_read_frame = None
            if not preentered:
                self._leave_host_read(value, ticket, serial)

        try:
            yield stamped and closed_read
            if stamped:
                unchanged = reader.check_unchanged
                if unchanged is None:
                    raise ValueError('Original installed Read lost its physical observation')
                unchanged(reader)
        except BaseException as primary:
            try:
                relinquish()
            except BaseException as cleanup:
                raise primary from cleanup
            raise
        else:
            relinquish()

    def _host_current_ready(self, value: _Output) -> _JournalCallbacks:
        self._owned_output(value, 'current')
        callbacks = self._journal_callbacks(value.ticket)
        if callbacks is None or callbacks.reader is None or self._closing:
            raise ValueError('Original Local current frame is unavailable')
        if callbacks.check_current() != 0:
            assert callbacks.failure is not None
            raise callbacks.failure
        return callbacks

    def _host_current_call(self, value: _Output, operation: str) -> None:
        with self._lock:
            callbacks = self._host_current_ready(value)
            code = self._call('current', operation, value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('host_current_' + operation, code)

    def bind_host_current(self, value: _Output) -> None:
        self._host_current_call(value, 'bind')

    def validate_host_current(self, value: _Output) -> None:
        self._host_current_call(value, 'validate')

    def read_host_authority_scope(self, value: _Output) -> str:
        with self._lock:
            self._host_current_call(value, 'project_authority_scope')
            raw = self._read_output(value, 'current', None)
            self.validate_host_current(value)
            if (len(raw) != _HOST_AUTHORITY_SCOPE_CID_BYTES or not raw.startswith(b'sha256:')
                    or any(byte not in b'0123456789abcdef' for byte in raw[7:])):
                raise LocalCoreError('host_authority_scope', -31)
            return raw.decode('ascii')

    def close_host_current(self, value: _Output) -> bool:
        return self._close_output(value, 'current', 'close')

    def reserve_journal_observation(self, material: _Output, current_configuration: int, *,
                                    store: LocalByteStore, current: Callable[[], object],
                                    cleanup: Callable[[], bool]) -> _Output:
        """Retain one original same-Store callback loan; no admission/ACK is issued.

        Call inspect_journal_observation inside the original fenced SQLite
        callback while holding Core before Store. SQLite/Core parser workspace
        and original retained inputs need their existing separate reservations.
        """
        with self._lock:
            self._owned_output(material, 'material')
            if (self._closing or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31
                    or type(store) is not LocalByteStore
                    or not callable(current) or not callable(cleanup)):
                raise ValueError('Invalid original Local journal observation')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            callbacks = _JournalCallbacks(current, store)

            def retire() -> bool:
                if cleanup() is not True:
                    return False
                callbacks.release()
                callbacks.reader = None
                return True

            self._inputs[ticket] = _PhysicalInput(b'', retire, lambda _: True,
                                                 journal=callbacks)
            limit = 4096
            # Concurrent raw row/key and request/decode copies, bounded before
            # the physical query, are separate from the saved admission wire.
            allowance = (2 * 1_048_576 + 4096 + sys.getsizeof(callbacks)
                         + self._journal_transfer_bytes()
                         + sys.getsizeof(self._inputs[ticket]))
            handle = self._call('journal', 'reserve', material.handle,
                                current_configuration, ticket, allowance)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_journal_observation', handle)
            value = _Output(self._identity, ticket, handle, limit, 'journal')
            self._loans[ticket] = value
            return value

    def inspect_journal_observation(self, value: _Output, reader: _NamespaceReader) -> None:
        """Invoke the original Core inspection within the same physical snapshot."""
        with self._lock:
            self._owned_output(value, 'journal')
            callbacks = self._journal_callbacks(value.ticket)
            if (self._closing or type(reader) is not _NamespaceReader or callbacks is None
                    or reader.owner is not callbacks.store
                    or callbacks.reader is not None or callbacks.failure is not None):
                raise ValueError('Invalid original Local journal transaction loan')
            callbacks.reader = reader
            try:
                code = self._call('journal', 'inspect', value.handle)
                if callbacks.failure is not None:
                    raise callbacks.failure
                self._check('inspect_journal_observation', code)
            finally:
                # No reader survives its transaction. Failed query copies stay
                # under the same buffer ticket until explicit successful cleanup.
                callbacks.reader = None

    def journal_observation_revisions(self, value: _Output, reader: _NamespaceReader) -> tuple[int, int, int]:
        """Read Core-observed revisions under a newly checked original snapshot.

        The Host rechecks original current/epoch/configuration fences. These
        revisions are not a COMMIT acknowledgement or permission to dispatch.
        """
        with self._lock:
            self._owned_output(value, 'journal')
            callbacks = self._journal_callbacks(value.ticket)
            if (self._closing or type(reader) is not _NamespaceReader or callbacks is None
                    or reader.owner is not callbacks.store
                    or callbacks.reader is not None or callbacks.failure is not None):
                raise ValueError('Invalid original Local journal transaction loan')
            callbacks.reader = reader
            try:
                result = tuple(self._call('journal', 'revision', value.handle, field) for field in range(3))
                if callbacks.failure is not None:
                    raise callbacks.failure
                if any(value < 0 for value in result):
                    raise LocalCoreError('journal_observation_revisions', -31)
                return result[0], result[1], result[2]
            finally:
                callbacks.reader = None

    def close_journal_observation(self, value: _Output) -> bool:
        return self._close_output(value, 'journal', 'close')

    def read_journal_admission(self, value: _Output, reader: _NamespaceReader) -> bytes:
        """Transfer Core's saved admission in the same original current frame.

        Core retains the original validated definition/request/revision. Cached
        transport bytes never bypass current checks or become a COMMIT ACK,
        dispatch permit, Result or permission to resend a Submission.
        """
        with self._lock:
            self._owned_output(value, 'journal')
            callbacks = self._journal_callbacks(value.ticket)
            if (self._closing or type(reader) is not _NamespaceReader or callbacks is None
                    or reader.owner is not callbacks.store
                    or callbacks.reader is not None or callbacks.failure is not None):
                raise ValueError('Invalid original Local journal transaction loan')
            callbacks.reader = reader
            try:
                # Validate before _read_output can return its physical cache.
                length = self._call('journal', 'admission_length', value.handle)
                if callbacks.failure is not None:
                    raise callbacks.failure
                if not 0 < length <= 4096:
                    raise LocalCoreError('journal_admission_length', length)
                result = self._read_output(value, 'journal', 'admission_length')
                final_length = self._call('journal', 'admission_length', value.handle)
                if callbacks.failure is not None:
                    raise callbacks.failure
                if final_length != length or len(result) != length:
                    raise LocalCoreError('journal_admission_length', final_length)
                return result
            finally:
                callbacks.reader = None

    def _publisher_callbacks(self, ticket: int) -> _PublisherCallbacks | None:
        value = self._inputs.get(ticket)
        return None if value is None else value.publisher

    def _publisher_current(self, ticket: int) -> int:
        callbacks = self._publisher_callbacks(ticket)
        if callbacks is None:
            return -2
        try:
            value = callbacks.current()
            return 0 if value is True else (-1 if value is False else -2)
        except BaseException:
            return -2

    def reserve_publisher(self, preflight: _Output, request: _Input, *,
                          current: Callable[[], bool],
                          cleanup: Callable[[], bool],
                          original: _OriginalPublisherPort | None = None) -> _Output:
        """Private trusted Host port, never a public SDK authorization option.

        The installed Host supplies the physical current fence. Common checks
        the original policy and target, then authorizes against the original
        and current Accounts. Callback-owned resources retain their own
        reservations.
        """
        with self._lock:
            self._owned_output(preflight, 'publication_preflight')
            self._owned_input(request)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if not all(callable(value) for value in (current, cleanup)):
                raise ValueError('Publisher requires trusted Host callbacks')
            if original is not None:
                from ._local_host_binding import _OriginalPublisherPort
                if type(original) is not _OriginalPublisherPort:
                    raise ValueError('Foreign original Local physical publisher')
                original._require_reservation(self, current)
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            callbacks = _PublisherCallbacks(current, original=original)
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True, callbacks)
            allowance = (self._output_copy_bytes(1) + sys.getsizeof(callbacks)
                         + sys.getsizeof(self._inputs[ticket]))
            if original is not None:
                allowance += sys.getsizeof(original) + sys.getsizeof(original.current_callback)
            handle = self._call('publisher', 'reserve', preflight.handle, request.handle,
                                ticket, allowance)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_publisher', handle)
            value = _Output(self._identity, ticket, handle, 1, 'publisher')
            self._loans[ticket] = value
            if original is not None:
                original._bind(value, self._inputs[ticket], callbacks)
            return value

    def install_publisher(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'publisher')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publisher configuration')
            self._check('install_publisher', self._call(
                'publisher', 'install', value.handle, current_configuration))

    def authorize_publisher(self, value: _Output, current_configuration: int, *,
                            stage: str, publication: _Output | None = None) -> None:
        """Check original stage permission; neither commit nor acknowledge Store."""
        with self._lock:
            self._owned_output(value, 'publisher')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            stages = {'request': 0, 'commit': 1, 'return_committed': 2}
            if (type(current_configuration) is not int or not 0 < current_configuration < 2**31
                    or type(stage) is not str or stage not in stages
                    or ((stage == 'request') != (publication is None))):
                raise ValueError('Invalid original publisher stage')
            if publication is not None:
                self._owned_output(publication, 'publication')
            self._check('authorize_publisher', self._call(
                'publisher', 'authorize', value.handle, current_configuration,
                stages[stage], 0 if publication is None else publication.handle))

    def admit_publication_index_conflict(
            self, publication: _Output, publisher: _Output, current_configuration: int) -> None:
        """Bind the definitive original Store rollback before the first lookup."""
        with self._lock:
            self._owned_output(publication, 'publication')
            self._owned_output(publisher, 'publisher')
            if self._closing or type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid original publisher conflict frame')
            self._check('admit_publication_index_conflict', self._call(
                'publication', 'admit_index_conflict', publication.handle,
                publisher.handle, current_configuration))

    def close_publisher(self, value: _Output) -> bool:
        with self._lock:
            self._owned_output(value, 'publisher')
            code = self._call('publisher', 'close', value.handle)
            if code == -9:
                return False
            self._check('close_publisher', code)
            self._loans.pop(value.ticket)
            self._released.discard(value.ticket)
            return True

    def _cleanup(self, ticket: int) -> int:
        if ticket in self._released:
            return 0
        value = self._inputs.get(ticket)
        if value is None:
            return 1
        try:
            complete = value.cleanup() is True
        except Exception:
            return 1
        if not complete:
            return 1
        # Keep the physical completion fact until Core confirms retirement.
        # A trap after this callback must not repeat cleanup or lose custody.
        self._released.add(ticket)
        del self._inputs[ticket]
        return 0

    def _stopped(self, ticket: int, reader: int) -> int:
        value = self._inputs.get(ticket)
        if value is None:
            return 1
        try:
            return 0 if value.stopped(reader) is True else 1
        except Exception:
            return 1

    def reserve_input(self, payload: bytes, *, cleanup: Callable[[], bool],
                      stopped: Callable[[int], bool]) -> _Input:
        """Issue custody before transfer. Neither callback starts physical IO."""
        with self._lock:
            if self._closing or type(payload) is not bytes:
                raise ValueError('Local Core requires open immutable byte input')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            # Register callbacks before crossing Wasm. A trap cannot cause a
            # physical ticket to disappear while the Core may still own it.
            self._inputs[ticket] = _PhysicalInput(payload, cleanup, stopped)
            handle = self._call('buffer', 'reserve', ticket, len(payload),
                                self._input_copy_bytes(payload))
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve', handle)
            value = _Input(self._identity, ticket, handle, len(payload))
            self._loans[ticket] = value
            return value

    def _owned(self, value: _Input | _Output | _Workspace) -> None:
        if (type(value) not in (_Input, _Output, _Workspace) or
                value.owner is not self._identity or
                self._loans.get(value.ticket) is not value):
            raise ValueError('Foreign or released Local input')

    def _owned_output(self, value: _Output, family: str = "material") -> None:
        self._owned(value)
        if type(value) is not _Output or value.family != family:
            raise ValueError('Local projection requires the matching output loan')

    def _owned_input(self, value: _Input) -> None:
        self._owned(value)
        if type(value) is not _Input:
            raise ValueError('Local transfer requires an input loan')

    def dispatch_action(self, run: int, current_configuration: int, facts: _Input) -> int:
        """Project the existing Owner decision; no durable reservation or I/O."""
        with self._lock:
            self._owned_input(facts)
            if (self._closing or type(run) is not int or not 0 < run < 2**31
                    or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid Local dispatch projection')
            action = self._call('run', 'dispatch_action', run, current_configuration, facts.handle)
            if type(action) is not int or action not in (1, 2):
                raise LocalCoreError('dispatch_action', action)
            return action

    def reserve_workspace(self, bytes: int, *, stopped: Callable[[], bool],
                          cleanup: Callable[[], bool]) -> _Workspace:
        """Reserve before physical allocation; this loan permits no Run I/O."""
        with self._lock:
            if (self._closing or type(bytes) is not int or not 0 < bytes <= 2**63 - 1
                    or not callable(stopped) or not callable(cleanup)):
                raise ValueError('Invalid Local physical workspace reservation')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: stopped())
            handle = self._call('workspace', 'reserve', ticket, bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_workspace', handle)
            value = _Workspace(self._identity, ticket, handle)
            self._loans[ticket] = value
            return value

    def close_workspace(self, value: _Workspace) -> bool:
        with self._lock:
            self._owned(value)
            if type(value) is not _Workspace:
                raise ValueError('Local workspace requires its exact loan')
            code = self._call('workspace', 'close', value.handle)
            if code == -9:
                return False
            self._check('close_workspace', code)
            self._loans.pop(value.ticket)
            self._released.discard(value.ticket)
            return True

    def reserve_submission_projection(self, configuration: int, source: _Input,
                                      kind: int, *, cleanup: Callable[[], bool]) -> _Output:
        """Retain one Core epoch/identity projection, never execution permission."""
        with self._lock:
            self._owned_input(source)
            if (self._closing or type(configuration) is not int or
                    not 0 < configuration < 2**31 or type(kind) is not int
                    or kind not in (1, 2, 3, 4, 5, 7, 8, 10, 11, 12, _NAMED_SUBMISSION_KIND, _NAMED_SUBMISSION_APPEND_KIND,
                                    _INCREMENTAL_SAVED_RESULT_KIND, _SAVED_EFFECT_CHECKPOINT_PAGE_KIND,
                                    _SAVED_EFFECT_CHECKPOINT_REVIEW_KIND, _SAVED_EFFECT_RESOLUTION_PROOF_KIND,
                                    _SAVED_EFFECT_ATTESTATION_USE_KIND, _SAVED_EFFECT_DECISION_KIND,
                                    _SAVED_EFFECT_DECISION_FIELD_KIND, _SAVED_EFFECT_RESUME_KIND, _SAVED_EFFECT_APPLICATION_KIND,
                                    _SAVED_EFFECT_FILE_DISPATCH_KIND, _SAVED_EFFECT_FILE_DISPATCH_FIELD_KIND,
                                    _SAVED_EFFECT_FILE_OPERATION_KIND, _SAVED_EFFECT_FILE_REPLACEMENT_KIND,
                                    _SAVED_EFFECT_FILE_RESPONSE_KIND, _SAVED_EFFECT_FILE_RESPONSE_FIELD_KIND,
                                    _SAVED_EFFECT_FILE_TERMINAL_KIND, _SAVED_EFFECT_FILE_COMPLETION_KIND,
                                    _SAVED_EFFECT_FILE_PUBLISHED_KIND)):
                raise ValueError('Invalid Local Submission projection')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = (4096 if kind == _NAMED_SUBMISSION_KIND else
                     32768 if kind == _NAMED_SUBMISSION_APPEND_KIND else
                     237 if kind == _SAVED_EFFECT_FILE_PUBLISHED_KIND else
                     75 if kind == _SAVED_EFFECT_FILE_COMPLETION_KIND else
                     320 if kind == _SAVED_EFFECT_FILE_TERMINAL_KIND else
                     403 if kind == _SAVED_EFFECT_FILE_RESPONSE_KIND else
                     8192 if kind == _SAVED_EFFECT_FILE_RESPONSE_FIELD_KIND else
                     65536 if kind == _SAVED_EFFECT_FILE_OPERATION_KIND else
                     4 if kind == _SAVED_EFFECT_FILE_REPLACEMENT_KIND else
                     237 if kind == _SAVED_EFFECT_FILE_DISPATCH_KIND else
                     8 if kind == _SAVED_EFFECT_APPLICATION_KIND else
                     226 if kind in (_SAVED_EFFECT_DECISION_KIND, _SAVED_EFFECT_RESUME_KIND) else
                     8192 if kind in (_SAVED_EFFECT_DECISION_FIELD_KIND, _SAVED_EFFECT_FILE_DISPATCH_FIELD_KIND) else
                     32768 if kind == _SAVED_EFFECT_ATTESTATION_USE_KIND else
                     16384 if kind == _SAVED_EFFECT_RESOLUTION_PROOF_KIND else
                     65536 if kind == _SAVED_EFFECT_CHECKPOINT_REVIEW_KIND else
                     _SAVED_RESULT_OUTPUT_BYTES if kind == _INCREMENTAL_SAVED_RESULT_KIND else
                     _SAVED_RUN_STATE_WIRE_BYTES if kind == 7 else
                     _SAVED_RUN_ADMISSION_WIRE_BYTES if kind == 5 else
                     1048576 if kind >= 3 else 4096)
            if kind == _SAVED_EFFECT_CHECKPOINT_REVIEW_KIND:
                packet = self._inputs[source.ticket].payload
                if len(packet) < 76 or packet[71] > 4:
                    raise ValueError('Invalid original Mock Review phase')
            family = ('run_state_append' if kind == 12 else 'cancellation_append' if kind == 10 else 'submission_append' if kind == 3 else
                      ('saved_mock_review_key' if packet[71] in (0, 4) else 'saved_mock_review')
                      if kind == _SAVED_EFFECT_CHECKPOINT_REVIEW_KIND else
                      'saved_mock_resolution_proof' if kind in (_SAVED_EFFECT_RESOLUTION_PROOF_KIND,
                          _SAVED_EFFECT_ATTESTATION_USE_KIND, _SAVED_EFFECT_DECISION_KIND,
                          _SAVED_EFFECT_DECISION_FIELD_KIND, _SAVED_EFFECT_RESUME_KIND,
                          _SAVED_EFFECT_APPLICATION_KIND, _SAVED_EFFECT_FILE_DISPATCH_KIND,
                          _SAVED_EFFECT_FILE_DISPATCH_FIELD_KIND, _SAVED_EFFECT_FILE_OPERATION_KIND,
                          _SAVED_EFFECT_FILE_REPLACEMENT_KIND, _SAVED_EFFECT_FILE_RESPONSE_KIND,
                          _SAVED_EFFECT_FILE_RESPONSE_FIELD_KIND, _SAVED_EFFECT_FILE_TERMINAL_KIND,
                          _SAVED_EFFECT_FILE_COMPLETION_KIND, _SAVED_EFFECT_FILE_PUBLISHED_KIND) else
                      'submission_lookup' if kind in (4, 5, 7, 8, 11,
                          _INCREMENTAL_SAVED_RESULT_KIND, _SAVED_EFFECT_CHECKPOINT_PAGE_KIND) else 'submission')
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, family)))
            if kind == _INCREMENTAL_SAVED_RESULT_KIND:
                # The Saved reader carries the payload selection
                # from physical acquisition through hash and completion.
                # Its row, capacity and strings remain the original values.
                physical_bytes += sys.getsizeof((None,) * 6)
            if kind in (5, _INCREMENTAL_SAVED_RESULT_KIND):
                physical_bytes += _BODY_BUNDLE_WORKSPACE
            handle = self._call('submission', 'reserve', configuration, source.handle,
                                kind, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_submission_projection', handle)
            value = _Output(self._identity, ticket, handle, limit, family)
            self._loans[ticket] = value
            return value

    def reserve_submission_preparation_failure(self, configuration: int, preparation: int,
                                             source: _Input, *, cleanup: Callable[[], bool]) -> _Output:
        """Retain the original typed preparation and its terminal row candidate.

        The Core checks the same failed preparation and accepted intent. This
        reservation supplies neither a classification nor a Store acknowledgement.
        """
        with self._lock:
            self._owned_input(source)
            if (self._closing or type(configuration) is not int or not 0 < configuration < 2**31
                    or type(preparation) is not int or not 0 < preparation < 2**31
                    or not callable(cleanup)):
                raise ValueError('Invalid original Local preparation failure reservation')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 1048576
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'submission_append')))
            handle = self._call('submission', 'reserve_failure', configuration, preparation,
                                source.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_submission_preparation_failure', handle)
            value = _Output(self._identity, ticket, handle, limit, 'submission_append')
            self._loans[ticket] = value
            return value

    def reserve_client_check(self, environment: int, configuration: int, source: _Input,
                             kind: int, *, cleanup: Callable[[], bool]) -> _Output:
        """Retain same-Host reporting custody before the actual Common call."""
        with self._lock:
            self._owned_input(source)
            if (self._closing or type(environment) is not int or not 0 < environment < 2**31
                    or type(configuration) is not int or not 0 < configuration < 2**31
                    or type(kind) is not int or kind not in (0, 1) or not callable(cleanup)):
                raise ValueError('Invalid original Local Check reservation')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 1_048_576
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            allowance = (self._output_copy_bytes(limit)
                         + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'check')))
            handle = self._call('check', 'reserve', environment, configuration,
                                source.handle, kind, ticket, allowance)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_client_check', handle)
            value = _Output(self._identity, ticket, handle, limit, 'check')
            self._loans[ticket] = value
            return value

    def produce_client_check(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'check')
            self._host_current_ready(current)
            self._check('current_client_check', self._call(
                'check', 'current', value.handle, current.handle))
            self._check('produce_client_check', self._call('check', 'produce', value.handle))

    def read_client_check(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self._host_current_ready(current)
            self._owned_output(value, 'check')
            self._check('current_client_check', self._call(
                'check', 'current', value.handle, current.handle))
            raw = self._read_output(value, 'check', 'length')
            self._check('current_client_check', self._call(
                'check', 'current', value.handle, current.handle))
            return raw

    def close_client_check(self, value: _Output) -> bool:
        return self._close_output(value, 'check', 'close')

    def reserve_bootstrap(self, source: _Input, *, cleanup: Callable[[], bool]) -> _Output:
        """Borrow original root/clock bytes for first-adoption metadata only.

        The existing Common factory supplies policy/engine originals. This
        performs no adoption, writes, authority, Run admission or execution.
        The Host must restore saved originals instead of calling this again.
        """
        return self._reserve_bootstrap(source, cleanup=cleanup, sdk=False)

    def reserve_sdk_bootstrap(self, source: _Input, *, cleanup: Callable[[], bool]) -> _Output:
        """Explicit first-install metadata; never upgrade an adopted Host."""
        return self._reserve_bootstrap(source, cleanup=cleanup, sdk=True)

    def _reserve_bootstrap(self, source: _Input, *, cleanup: Callable[[], bool], sdk: bool) -> _Output:
        with self._lock:
            self._owned_input(source)
            if self._closing or not callable(cleanup):
                raise ValueError('Invalid Local bootstrap reservation')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 1_048_576
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'bootstrap')))
            handle = self._call('bootstrap', 'reserve', source.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_bootstrap', handle)
            value = _Output(self._identity, ticket, handle, limit, 'bootstrap_sdk' if sdk else 'bootstrap')
            self._loans[ticket] = value
            return value

    def reserve_original_metadata(self, source: _Input, kind: int, *, cleanup: Callable[[], bool],
                                  task_locators: int = 0, review_bytes: int | None = None,
                                  first_journal_bytes: int | None = None) -> _Output:
        """Retain original physical observations before the existing Core codec.

        Kind selects initialization/configuration custody/journal custody/selected
        settings, project/profile metadata, selected Project declarations, or a Mock Check child. The
        declarations retain the typed originals in Core. A Model registry also projects its task locators.
        No method initializes a Host, commits, authorizes or begins a Run.
        """
        with self._lock:
            self._owned_input(source)
            if (self._closing or type(kind) is not int
                    or kind not in (1, 2, 3, 4, 5, 6, 7, 8, _JOURNAL_FIRST_WRITE_METADATA_KIND,
                                    _JOURNAL_EPOCH_METADATA_KIND, 11, 12, 13, *_MOCK_EFFECT_METADATA_KINDS,
                                    *_MOCK_EFFECT_REVIEW_KINDS, _MOCK_EFFECT_REVIEW_EXTENT_KIND,
                                    _MOCK_EFFECT_WAITING_FIELD_KIND,
                                    _LOCAL_CSV_OFFER_KIND, _LOCAL_CSV_RESPONSE_KIND)
                    or not callable(cleanup)):
                raise ValueError('Invalid Local original metadata reservation')
            if (type(task_locators) is not int or not 0 <= task_locators <= (8192 - 1) // 3
                    or (kind == 11) != (task_locators > 0)):
                raise ValueError('Invalid Local Model task locator reservation')
            if review_bytes is not None and (kind not in (
                    _MOCK_EFFECT_REVIEW_READ_KIND, _MOCK_EFFECT_WAITING_FIELD_KIND)
                    or type(review_bytes) is not int or not 0 < review_bytes <= 1048576):
                raise ValueError('Invalid original Mock Review copy extent')
            if first_journal_bytes is not None and (kind != _JOURNAL_FIRST_WRITE_METADATA_KIND
                    or type(first_journal_bytes) is not int
                    or not 0 < first_journal_bytes <= _FIRST_JOURNAL_MUTATION_MAX):
                raise ValueError('Invalid original Local first Journal write extent')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 0 if kind in (6, 7, 8, 12, 13, *_MOCK_EFFECT_METADATA_KINDS, _LOCAL_CSV_RESPONSE_KIND) else 65536
            family = 'original'
            if kind == _JOURNAL_FIRST_WRITE_METADATA_KIND:
                if (first_journal_bytes is None or not
                        _JOURNAL_FIRST_WRITE_REQUEST_HEADER < len(self._inputs[source.ticket].payload)
                        <= _JOURNAL_FIRST_WRITE_REQUEST_HEADER + 2 * 8192):
                    raise ValueError('Invalid original Local first Journal write request')
                limit = first_journal_bytes
            elif kind == _JOURNAL_EPOCH_METADATA_KIND:
                if not _JOURNAL_EPOCH_REQUEST_HEADER < len(self._inputs[source.ticket].payload) <= (
                        _JOURNAL_EPOCH_REQUEST_HEADER + _JOURNAL_EPOCH_MAX_BODY):
                    raise ValueError('Invalid original Local Journal epoch extent')
                limit = _JOURNAL_EPOCH_RESPONSE_HEADER + _JOURNAL_EPOCH_MAX_BODY
            elif kind in (_MOCK_EFFECT_REVIEW_READ_KIND, _MOCK_EFFECT_REVIEW_EXTENT_KIND):
                original = self._inputs[source.ticket].payload
                if (len(original) not in (8, 16)
                        or int.from_bytes(original[4:8], 'little') > 6):
                    raise ValueError('Invalid original Mock Review part')
                if len(original) == 16 and (kind != _MOCK_EFFECT_REVIEW_READ_KIND
                        or review_bytes != int.from_bytes(original[12:16], 'little')
                        or review_bytes is None or review_bytes > 8192):
                    raise ValueError('Invalid original Mock Review slice')
                part = original[4]
                if kind == _MOCK_EFFECT_REVIEW_EXTENT_KIND:
                    if part in (4, 5):
                        raise ValueError('Invalid original Mock Review extent part')
                    family, limit = 'original_mock_review_extent', 4
                else:
                    family = 'original_mock_review_key' if part == 4 else 'original_mock_review'
                    limit = 8192 if part == 4 else 1024 if part == 5 else (review_bytes or 1048576)
            elif kind == _MOCK_EFFECT_CHECKPOINT_CONFIRM_KIND:
                family, limit = 'original_mock_checkpoint', 0
            elif kind == _MOCK_EFFECT_WAITING_KIND:
                family, limit = 'original_mock_waiting', 155
            elif kind == _MOCK_EFFECT_WAITING_FIELD_KIND:
                packet = self._inputs[source.ticket].payload
                if (len(packet) != 16 or review_bytes is None or review_bytes > 8192
                        or int.from_bytes(packet[12:16], 'little') != review_bytes
                        or int.from_bytes(packet[4:8], 'little') > 2):
                    raise ValueError('Invalid original Mock waiting field')
                family, limit = 'original_mock_waiting_field', review_bytes
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'original')))
            if task_locators:
                # Pay for Unicode decoding and retained path/name pairs before
                # the registry producer writes its one original output.
                physical_bytes += 16 * limit + 1024 * task_locators + 8192
            wire_kind = (kind | limit << 5) if kind in (
                _MOCK_EFFECT_REVIEW_READ_KIND, _MOCK_EFFECT_WAITING_FIELD_KIND,
                _JOURNAL_FIRST_WRITE_METADATA_KIND) else kind
            handle = self._call('original', 'reserve', source.handle, wire_kind, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_original_metadata', handle)
            value = _Output(self._identity, ticket, handle, limit, family)
            self._loans[ticket] = value
            return value

    def produce_original_metadata(self, value: _Output, *, current: _Output | None = None) -> None:
        if current is None:
            self._produce_output(value, 'original', 'produce')
            return
        with self._lock:
            self._owned_output(value, 'original')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            callbacks = self._host_current_ready(current)
            code = self._call('original', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('produce', code)

    def advance_mock_effect_step(self, value: _Output, current: _Output,
                                 *, operation: str) -> bool:
        """Advance one quantum on an original zero-wire Mock Effect child."""
        with self._lock:
            self._owned_output(value, 'original')
            if self._closing or value.limit != 0:
                raise ValueError('Invalid original Mock Effect step')
            callbacks = self._host_current_ready(current)
            code = self._call('original', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            if code == 1:
                return False
            self._check(operation, code)
            return True

    def read_original_metadata(self, value: _Output) -> bytes:
        return self._read_output(value, 'original', 'length')

    def _produce_original_mock_review(self, value: _Output, current: _Output, family: str) -> None:
        self._owned_output(value, family)
        if self._closing:
            raise RuntimeError('Local Core is closing')
        callbacks = self._host_current_ready(current)
        code = self._call('original', 'produce', value.handle)
        if callbacks.failure is not None:
            raise callbacks.failure
        self._check('produce_original_mock_review', code)

    def read_original_mock_review_part(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            family = (value.family if type(value) is _Output and value.family in (
                'original_mock_review_key', 'original_mock_review_extent') else 'original_mock_review')
            self._produce_original_mock_review(value, current, family)
            return self._read_output(value, family, 'length', abi_family='original')

    def confirm_original_mock_checkpoint(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._produce_original_mock_review(value, current, 'original_mock_checkpoint')

    def prepare_original_mock_waiting(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'original_mock_waiting')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            callbacks = self._host_current_ready(current)
            code = self._call('original', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            if code != 1:
                raise LocalCoreError('prepare_original_mock_waiting', code)

    def read_original_mock_waiting(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self.confirm_original_mock_waiting(value, current)
            return self._read_output(value, 'original_mock_waiting', 'length', abi_family='original')

    def read_original_mock_waiting_field(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            family = 'original_mock_waiting_field'
            self._produce_original_mock_review(value, current, family)
            return self._read_output(value, family, 'length', abi_family='original')

    def confirm_original_mock_waiting(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._produce_original_mock_review(value, current, 'original_mock_waiting')

    def close_original_metadata(self, value: _Output) -> bool:
        if type(value) is _Output and value.family in (
                'original_mock_review', 'original_mock_review_key',
                'original_mock_checkpoint', 'original_mock_waiting', 'original_mock_review_extent',
                'original_mock_waiting_field'):
            return self._close_output(value, value.family, 'close', abi_family='original')
        return self._close_output(value, 'original', 'close')

    def produce_bootstrap(self, value: _Output) -> None:
        self._produce_output(value, 'bootstrap', 'produce')

    def read_bootstrap(self, value: _Output) -> bytes:
        return self._read_output(value, 'bootstrap', 'length')

    def close_bootstrap(self, value: _Output) -> bool:
        return self._close_output(value, 'bootstrap', 'close')

    def produce_sdk_bootstrap(self, value: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'bootstrap_sdk')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('produce_sdk_bootstrap', self._call('bootstrap', 'produce_sdk', value.handle))

    def read_sdk_bootstrap(self, value: _Output) -> bytes:
        return self._read_output(value, 'bootstrap_sdk', 'length', abi_family='bootstrap')

    def close_sdk_bootstrap(self, value: _Output) -> bool:
        return self._close_output(value, 'bootstrap_sdk', 'close', abi_family='bootstrap')

    def produce_submission_projection(self, value: _Output) -> None:
        self._produce_output(value, 'submission', 'produce')

    def read_submission_projection(self, value: _Output) -> bytes:
        return self._read_output(value, 'submission', 'length')

    def close_submission_projection(self, value: _Output) -> bool:
        return self._close_output(value, 'submission', 'close')

    def produce_submission_append(self, value: _Output, current: _Output) -> None:
        """Inspect original rows in the current Store snapshot; never write/ACK."""
        with self._lock:
            self._owned_output(value, 'submission_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('produce_submission_append', code)
            self.validate_submission_append(value, current)

    def validate_submission_append(self, value: _Output, current: _Output) -> None:
        """Reinspect the same original candidate before cache or physical CAS."""
        with self._lock:
            self._owned_output(value, 'submission_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_submission_append', code)

    def read_submission_append(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self.validate_submission_append(value, current)
            result = self._read_output(value, 'submission_append', 'length', abi_family='submission')
            self.validate_submission_append(value, current)
            return result

    def produce_and_read_submission_append(self, value: _Output, current: _Output) -> bytes:
        """One synchronous handoff in the original protected Store snapshot.

        Production's postcheck is the adjacent transfer precheck under this
        same Core lock and current reader. Full post-copy validation remains;
        standalone methods retain both of their existing checks. No successful
        validation or permission is reused by another operation or snapshot.
        """
        with self._lock:
            self.produce_submission_append(value, current)
            raw = self._read_output(value, 'submission_append', 'length', abi_family='submission')
            self.validate_submission_append(value, current)
            return raw

    def read_named_submission(self, value: _Output, current: _Output,
                              authenticate: Callable[[bytes], bytes]) -> bytes:
        """Borrow the original epoch authenticator only during this projection."""
        with self._lock:
            self._owned_output(value, 'submission')
            if not callable(authenticate):
                raise ValueError('Original Local name authenticator is unavailable')
            callbacks = self._host_current_ready(current)
            if callbacks.name_authenticate is not None:
                raise ValueError('Original Local name authenticator is already borrowed')
            callbacks.name_authenticate = authenticate
            try:
                code = self._call('submission', 'produce', value.handle)
                if callbacks.failure is not None:
                    raise callbacks.failure
                self._check('produce_named_submission', code)
                raw = self._read_output(value, 'submission', 'length')
                self._host_current_ready(current)
                return raw
            finally:
                callbacks.name_authenticate = None

    def validate_named_submission_append(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'submission')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_named_submission_append', code)

    def close_submission_append(self, value: _Output) -> bool:
        return self._close_output(value, 'submission_append', 'close', abi_family='submission')

    def confirm_cancellation_append(self, value: _Output, current: _Output, *,
                                    allow_pending: bool = False) -> bool:
        """Observe the SAME original operation; never prepare or repeat writes.

        Core's second produce for this closed kind only reads retained history.
        Missing history is pending, not nonexecution or permission to retry.
        """
        with self._lock:
            self._owned_output(value, 'cancellation_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            if code == -33 and allow_pending:
                return False
            self._check('confirm_cancellation_append', code)
            return True

    def produce_cancellation_append(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'cancellation_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('produce_cancellation_append', code)
            self.validate_cancellation_append(value, current)

    def cancellation_stop_interest(self, value: _Output, run: int,
                                   current: _Output) -> bool:
        """Dispatch interest from Core's SAME confirmed original, never a Run outcome."""
        with self._lock:
            self._owned_output(value, 'cancellation_append')
            if type(run) is not int or not 0 < run < 2**31:
                raise ValueError('Invalid original cancellation Run handle')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'cancellation_stop_interest',
                              value.handle, run, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            if code in (0, 1):
                return code == 1
            self._check('cancellation_stop_interest', code if code < 0 else -33)
            raise AssertionError('Unreachable cancellation stop interest')

    def validate_cancellation_append(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'cancellation_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_cancellation_append', code)

    def read_cancellation_append(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self.validate_cancellation_append(value, current)
            result = self._read_output(value, 'cancellation_append', 'length', abi_family='submission')
            self.validate_cancellation_append(value, current)
            return result

    def close_cancellation_append(self, value: _Output) -> bool:
        return self._close_output(value, 'cancellation_append', 'close', abi_family='submission')

    def produce_unpublished_state(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'run_state_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('produce_unpublished_state', code)
            self.validate_unpublished_state(value, current)

    def validate_unpublished_state(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'run_state_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_unpublished_state', code)

    def read_unpublished_state(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self.validate_unpublished_state(value, current)
            raw = self._read_output(value, 'run_state_append', 'length', abi_family='submission')
            self.validate_unpublished_state(value, current)
            return raw

    def confirm_unpublished_state(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'run_state_append')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('confirm_unpublished_state', code)

    def read_unpublished_state_candidate(self, value: _Output, current: _Output) -> bytes:
        """Original bounded transport only; saved-row confirmation is separate."""
        with self._lock:
            self._owned_output(value, 'run_state_append')
            callbacks = self._host_current_ready(current)
            raw = self._read_output(value, 'run_state_append', 'length', abi_family='submission')
            if callbacks.failure is not None:
                raise callbacks.failure
            return raw

    def close_unpublished_state(self, value: _Output) -> bool:
        return self._close_output(value, 'run_state_append', 'close', abi_family='submission')

    def produce_submission_lookup(self, value: _Output, current: _Output) -> None:
        """Read only the original history in the same current Store snapshot."""
        with self._lock:
            self._owned_output(value, 'submission_lookup')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'produce', value.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('produce_submission_lookup', code)
            self.validate_submission_lookup(value, current)

    def validate_submission_lookup(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'submission_lookup')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_submission_lookup', code)

    def read_submission_lookup(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self.validate_submission_lookup(value, current)
            raw = self._read_output(value, 'submission_lookup', 'length', abi_family='submission')
            self.validate_submission_lookup(value, current)
            return raw

    def _read_closed_projection(
            self, value: _Output, current: _Output, family: str,
            operation: str, issue: str) -> bytes:
        self._owned_output(value, family)
        callbacks = self._host_current_ready(current)
        reader = callbacks.reader
        physical = self._inputs.get(value.ticket)
        if (reader is None or reader.check_unchanged is None or physical is None
                or physical.payload or not self._closed_publisher_memory()):
            raise ValueError('Original Local projection transport is unavailable')
        memory = self._exports.get('memory')
        self._bulk_memory_current(memory)
        packed = self._call(family if family != 'submission_lookup' else 'submission',
                            operation, value.handle, current.handle)
        if callbacks.failure is not None:
            raise callbacks.failure
        if packed <= 0:
            raise LocalCoreError(issue, packed)
        offset, length = packed & 0xffffffff, packed >> 32
        self._bulk_memory_current(memory)
        size = memory.data_len(self._store)
        if (size > _MEMORY_LIMIT or not 0 < length <= value.limit
                or not 0 < offset <= size or length > size - offset):
            raise LocalCoreError('projection_block', -5)
        raw = bytes(memory.read(self._store, offset, offset + length))
        self._bulk_memory_current(memory)
        self._owned_output(value, family)
        reader.check_unchanged(reader)
        if (callbacks.reader is not reader or self._inputs.get(value.ticket) is not physical
                or len(raw) != length):
            raise LocalCoreError('projection_block', -5)
        physical.payload = raw
        return raw

    def read_saved_submission_admission(self, value: _Output, current: _Output) -> bytes:
        """Copy the canonical admission produced in the original read transaction."""
        with self._lock, self._native_scope():
            if value.limit != _SAVED_RUN_ADMISSION_WIRE_BYTES:
                raise ValueError('Invalid original Local attachment loan')
            try:
                return self._read_closed_projection(value, current, 'submission_lookup',
                                                    'read_saved_admission', 'read_saved_admission')
            except LocalCoreError as issue:
                if issue.operation == 'read_saved_admission' and issue.code == -42:
                    raise ValueError('Original Local Run is unavailable') from issue
                raise

    def produce_and_read_submission_lookup(self, value: _Output, current: _Output) -> bytes:
        """One synchronous handoff in the same original Host read snapshot.

        Production's postcheck is also the adjacent transfer precheck. The
        standalone methods keep their contracts; post-copy validation remains.
        No successful validation is retained or reused by another operation.
        """
        with self._lock:
            self.produce_submission_lookup(value, current)
            raw = self._read_output(value, 'submission_lookup', 'length', abi_family='submission')
            self.validate_submission_lookup(value, current)
            return raw

    def read_saved_mock_review_part(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            family = (value.family if value.family in ('saved_mock_review_key', 'saved_mock_resolution_proof')
                      else 'saved_mock_review')
            self._owned_output(value, family)
            callbacks = self._host_current_ready(current)
            for name in ('produce', 'validate_append'):
                args = (value.handle,) if name == 'produce' else (value.handle, current.handle)
                code = self._call('submission', name, *args)
                if callbacks.failure is not None:
                    raise callbacks.failure
                self._check('saved_mock_review_' + name, code)
            data = self._read_output(value, family, 'length', abi_family='submission')
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('saved_mock_review_validate_append', code)
            return data

    def validate_saved_effect_resolution(self, value: _Output, current: _Output) -> None:
        with self._lock:
            self._owned_output(value, 'saved_mock_resolution_proof')
            callbacks = self._host_current_ready(current)
            code = self._call('submission', 'validate_append', value.handle, current.handle)
            if callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_saved_effect_resolution', code)

    def close_saved_mock_review(self, value: _Output) -> bool:
        family = (value.family if value.family in ('saved_mock_review_key', 'saved_mock_resolution_proof')
                  else 'saved_mock_review')
        return self._close_output(value, family, 'close', abi_family='submission')

    def close_submission_lookup(self, value: _Output) -> bool:
        with self._lock:
            if not self._close_output(value, 'submission_lookup', 'close', abi_family='submission'):
                return False
            pending = (self._pending_saved_descriptors.pop(value.ticket, None)
                       if value.limit == _SAVED_RESULT_OUTPUT_BYTES else None)
            if pending is not None:
                # A returned parent has stopped its original child when one
                # was acquired. A prefix left here was never claimed by Wasm.
                self._inputs.pop(pending, None)
                self._released.discard(pending)
            return True

    def retire_submission_append_output(self, value: _Output) -> bool:
        """Retire transport while Core retains original input/Run relationships."""
        with self._lock:
            self._owned_output(value, 'submission_append')
            code = self._call('submission', 'retire_output', value.handle)
            if code == -9:
                return False
            self._check('retire_submission_append_output', code)
            return True

    def reserve_source_publication(self, compute: _Compute, source: _Input, *,
                                   cleanup: Callable[[], bool]) -> _Output:
        """Borrow the original acquisition; never fetch it or publish a Run."""
        return self._reserve_invocation_output(
            compute, source, cleanup, 'source_publication', 'reserve')

    def reserve_source_free_invocation(self, compute: _Compute, source: _Input, *,
                                        cleanup: Callable[[], bool]) -> _Output:
        """Borrow the original Compute/input; Core issues the formal invocation."""
        return self._reserve_invocation_output(
            compute, source, cleanup, 'run_invocation', 'reserve_source_free')

    def _reserve_invocation_output(self, compute: _Compute, source: _Input,
                                   cleanup: Callable[[], bool], family: str,
                                   operation: str) -> _Output:
        with self._lock:
            self._owned_compute(compute)
            self._owned_input(source)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 65_536
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, family)))
            handle = self._call(family, operation, compute.handle, source.handle,
                                ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError(operation, handle)
            value = _Output(self._identity, ticket, handle, limit, family)
            self._loans[ticket] = value
            return value

    def prepare_source_publication(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'source_publication')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current Source publication configuration')
            self._check('prepare_source_publication', self._call(
                'source_publication', 'prepare', value.handle, current_configuration))

    def advance_source_publication(self, value: _Output, quantum: int) -> LocalResultProgress:
        if type(quantum) is not int or not 0 < quantum <= 2**31 - 1:
            raise ValueError('Invalid Local Source identity quantum')
        with self._lock:
            self._owned_output(value, 'source_publication')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('advance_source_publication', self._call(
                'source_publication', 'advance', value.handle, quantum))
            ready = self._call('source_publication', 'progress', value.handle, 0)
            work = self._call('source_publication', 'progress', value.handle, 1)
            if ready not in (0, 1) or not 0 <= work <= quantum:
                raise LocalCoreError('source_publication_progress', -33)
            return LocalResultProgress(ready == 1, work)

    def source_publication_work(self, value: _Output) -> int:
        with self._lock:
            self._owned_output(value, 'source_publication')
            work = self._call('source_publication', 'progress', value.handle, 2)
            if work < 0:
                raise LocalCoreError('source_publication_work', work)
            return work

    def finish_source_publication(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'source_publication')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current Source publication configuration')
            self._check('finish_source_publication', self._call(
                'source_publication', 'finish', value.handle, current_configuration))

    def read_source_publication(self, value: _Output) -> bytes:
        return self._read_output(value, 'source_publication', 'length')

    def close_source_publication(self, value: _Output) -> bool:
        return self._close_output(value, 'source_publication', 'close')

    def prepare_source_free_invocation(self, value: _Output,
                                       current_configuration: int) -> bool:
        with self._lock:
            self._owned_output(value, 'run_invocation')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current invocation configuration')
            code = self._call('run_invocation', 'prepare_source_free', value.handle,
                              current_configuration)
            if code == 1:
                return False
            self._check('prepare_source_free_invocation', code)
            return True

    def read_source_free_invocation(self, value: _Output) -> bytes:
        return self._read_output(value, 'run_invocation', 'length_source_free')

    def close_source_free_invocation(self, value: _Output) -> bool:
        return self._close_output(value, 'run_invocation', 'close_source_free')

    def _owned_invocation_output(self, value: _Output) -> None:
        self._owned(value)
        if type(value) is not _Output or value.family not in ('source_publication', 'run_invocation'):
            raise ValueError('Local publication requires the original invocation loan')

    def _publication_parent_handle(self, source: _Output | _PhysicalStart, *, model: bool = False) -> int:
        # LocalRunCustody checks the physical start before this bridge.
        from ._local_run import _PhysicalStart
        if type(model) is not bool or model and (type(source) is not _Output or source.family != 'run_invocation'):
            raise ValueError('Original Model publication requires its retained invocation')
        if type(source) is _PhysicalStart:
            return source.handle
        if type(source) is _Output and source.family == 'saved_mock_resolution_proof':
            self._owned_output(source, 'saved_mock_resolution_proof')
        else:
            self._owned_invocation_output(source)
        return source.handle

    def reserve_publication_preflight(self, source: _Output | _PhysicalStart, request: _Input, *,
                                      cleanup: Callable[[], bool], model: bool = False) -> _Output:
        """Private original intent before Compute; grants no Store permission."""
        with self._lock:
            source_handle = self._publication_parent_handle(source, model=model)
            self._owned_input(request)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = (0 if model or type(source) is _Output and source.family == 'saved_mock_resolution_proof'
                     else 1_048_576)
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'publication_preflight')))
            handle = self._call('publication_preflight', 'reserve', source_handle,
                                request.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_publication_preflight', handle)
            value = _Output(self._identity, ticket, handle, limit, 'publication_preflight')
            self._loans[ticket] = value
            return value

    def prepare_publication_preflight(self, value: _Output,
                                      current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'publication_preflight')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current preflight configuration')
            self._check('prepare_publication_preflight', self._call(
                'publication_preflight', 'prepare', value.handle, current_configuration))

    def publication_preflight_result_count(self, value: _Output, current_configuration: int) -> int:
        with self._lock:
            self._owned_output(value, 'publication_preflight')
            if (self._closing or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK preflight configuration')
            count = self._call('publication_preflight', 'result_count', value.handle,
                               current_configuration)
            if type(count) is not int or not 0 < count < 2**31:
                raise LocalCoreError('preflight_result_count', count if type(count) is int else -33)
            return count

    def read_publication_preflight(self, value: _Output) -> bytes:
        return self._read_output(value, 'publication_preflight', 'length')

    def retire_publication_preflight_output(self, value: _Output) -> bool:
        """Retire copied output, retaining the original semantic preflight loan."""
        with self._lock:
            self._owned_output(value, 'publication_preflight')
            code = self._call('publication_preflight', 'retire_output', value.handle)
            if code == -9:
                return False
            self._check('retire_publication_preflight_output', code)
            return True

    def begin_file_prepublication_cleanup(self, original: _Output) -> None:
        """Clear synchronous File latches after this Host's terminal unwind."""
        with self._lock:
            self._owned_output(original, 'publication_preflight')
            if (not getattr(self, '_ordinary_host', False)
                    or self._invoking or self._host_fuel_phase != 'cleanup'
                    or not getattr(self, '_host_cleanup_depth', 0)):
                raise RuntimeError('Original File preflight requires quiescent terminal cleanup')
            self._check('begin_file_prepublication_cleanup', self._call(
                'publication_preflight', 'begin_file_cleanup', original.handle))

    def close_publication_preflight(self, value: _Output) -> bool:
        return self._close_output(value, 'publication_preflight', 'close')

    def reserve_publication(self, source: _Output | _PhysicalStart, request: _Input, *,
                            cleanup: Callable[[], bool], model: bool = False) -> _Output:
        """Private complete Result capture; not a durable publication commit."""
        from ._local_run import _PhysicalStart
        with self._lock:
            source_handle = self._publication_parent_handle(source, model=model)
            self._owned_input(request)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            # File uses the separate authorized commit projection. Its capture
            # still owns the same cleanup loan and Python allocation headers.
            limit = (0 if (model or type(source) is _PhysicalStart
                           or type(source) is _Output and source.family == 'saved_mock_resolution_proof')
                     else 1_048_576)
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'publication')))
            handle = self._call('publication', 'reserve', source_handle, request.handle,
                                ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_publication', handle)
            value = _Output(self._identity, ticket, handle, limit, 'publication')
            self._loans[ticket] = value
            return value

    def _publication_configuration(self, value: _Output, current_configuration: int) -> None:
        self._owned_output(value, 'publication')
        if self._closing:
            raise RuntimeError('Local Core is closing')
        if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
            raise ValueError('Invalid current publication configuration')

    def validate_publication_run(self, value: _Output, original_run: int,
                                 current_configuration: int) -> None:
        """Check the Core publication's original Run loan; no read or ACK grant."""
        with self._lock:
            self._publication_configuration(value, current_configuration)
            if type(original_run) is not int or not 0 < original_run < 2**31:
                raise ValueError('Invalid original publication Run')
            self._check('validate_publication_run', self._call(
                'publication', 'validate_run', value.handle, original_run,
                current_configuration))

    def prepare_resolved_effect_publication(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._publication_configuration(value, current_configuration)
            self._check('prepare_resolved_effect_publication', self._call(
                'publication', 'prepare_resolved_effect', value.handle, current_configuration))

    @classmethod
    def _publication_step_result(cls, operation: str, packed: int,
                                 quantum: int) -> LocalResultProgress:
        if type(packed) is not int:
            raise LocalCoreError(operation, -33)
        if packed < 0:
            cls._check(operation, packed)
        work = packed >> 1
        if work > quantum:
            raise LocalCoreError(operation, -33)
        return LocalResultProgress(bool(packed & 1), work)

    def advance_wait_publication_capture(self, value: _Output, current_configuration: int,
                                         quantum: int) -> LocalResultProgress:
        if type(quantum) is not int or not 0 < quantum <= 8192:
            raise ValueError('Invalid Local publication quantum')
        with self._lock:
            self._publication_configuration(value, current_configuration)
            step = self._call('publication', 'advance_wait_capture',
                              value.handle, current_configuration, quantum)
            return self._publication_step_result('advance_wait_publication_capture', step, quantum)

    def publication_work(self, value: _Output) -> int:
        with self._lock:
            self._owned_output(value, 'publication')
            work = self._call('publication', 'work', value.handle)
            if work < 0:
                raise LocalCoreError('publication_work', work)
            return work

    def read_publication(self, value: _Output) -> bytes:
        return self._read_output(value, 'publication', 'length')

    def retire_publication_output(self, value: _Output) -> bool:
        """Retire transport bytes, keeping original semantic publication custody."""
        with self._lock:
            self._owned_output(value, 'publication')
            code = self._call('publication', 'retire_output', value.handle)
            if code == -9:
                return False
            self._check('retire_publication_output', code)
            return True

    def close_publication(self, value: _Output) -> bool:
        return self._close_output(value, 'publication', 'close')

    def reserve_result_binding(self, publication: _Output, index: int,
                               observations: _Input, *,
                               cleanup: Callable[[], bool]) -> _Output:
        """Bind observed Store bytes to an original Result, without committing."""
        with self._lock:
            self._owned_output(publication, 'publication')
            self._owned_input(observations)
            if type(index) is not int or not 0 <= index < 2**31:
                raise ValueError('Invalid original Result index')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 65536
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'result_binding')))
            handle = self._call('result_binding', 'reserve', publication.handle,
                                index, observations.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_result_binding', handle)
            value = _Output(self._identity, ticket, handle, limit, 'result_binding')
            self._loans[ticket] = value
            return value

    def produce_result_binding(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'result_binding')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
            self._check('produce_result_binding', self._call(
                'result_binding', 'produce', value.handle, current_configuration))

    def read_result_binding(self, value: _Output) -> bytes:
        return self._read_output(value, 'result_binding', 'length')

    def close_result_binding(self, value: _Output) -> bool:
        return self._close_output(value, 'result_binding', 'close')

    def prepare_publication_commit(self, value: _Output, request: _Input,
                                   current_configuration: int) -> None:
        """Validate proposed Store facts against original Core custody.

        This is neither a Store write nor permission to publish or retry.
        Core retains the immutable input until this publication closes.
        """
        with self._lock:
            self._publication_configuration(value, current_configuration)
            self._owned_input(request)
            self._check('prepare_publication_commit', self._call(
                'publication', 'prepare_commit', value.handle, request.handle,
                current_configuration))

    def advance_publication_commit(self, value: _Output, current_configuration: int,
                                   quantum: int) -> LocalResultProgress:
        if type(quantum) is not int or not 0 < quantum <= 2**31 - 1:
            raise ValueError('Invalid Local publication commit quantum')
        with self._lock:
            self._publication_configuration(value, current_configuration)
            step = self._call('publication', 'advance_commit',
                              value.handle, current_configuration, quantum)
            return self._publication_step_result('advance_publication_commit', step, quantum)

    def finish_publication_commit(self, value: _Output, current_configuration: int) -> None:
        """Finish Core chain validation, without a durable acknowledgement."""
        with self._lock:
            self._publication_configuration(value, current_configuration)
            self._check('finish_publication_commit', self._call(
                'publication', 'finish_commit', value.handle, current_configuration))

    def prepare_publication_lookup(self, value: _Output, response: _Input,
                                   publisher: _Output, current_configuration: int) -> None:
        """Borrow the same physical index/reference packet for Core lookup.

        The packet transports original bytes, not Python scope, equality or
        permission. Core admits the index, checks its Store reference and
        original scope/request, and retains this input through dependent reads.
        This does not complete chain validation or confirm a Store commit.
        """
        with self._lock:
            self._publication_configuration(value, current_configuration)
            self._owned_input(response)
            self._owned_output(publisher, 'publisher')
            self._check('prepare_publication_lookup', self._call(
                'publication', 'prepare_lookup', value.handle, response.handle,
                publisher.handle, current_configuration))

    def retire_publication_lookup(self, value: _Output) -> bool:
        """Retry the original index borrow stop after dependent loan cleanup.

        The original physical input remains owned separately. No Source/Result
        parent, Run, publication or unknown operation is closed or replayed.
        """
        with self._lock:
            self._owned_output(value, 'publication')
            code = self._call('publication', 'retire_lookup', value.handle)
            if code == -9:
                return False
            self._check('retire_publication_lookup', code)
            return True

    def prepare_publication_observation(self, value: _Output, response: _Input,
                                        publisher: _Output, current_configuration: int, *,
                                        exact: bool = False) -> None:
        """Validate an original trusted Store response, retaining its same loan.

        Host lookup uses the original Core key, File/six-fact fences and current
        publisher before this call. Response is a closed physical observation,
        never a Python scope/comparison/accepted/committed decision. Failed parse
        or validation retains the same input until explicit physical cleanup.
        """
        with self._lock:
            self._publication_configuration(value, current_configuration)
            self._owned_input(response)
            self._owned_output(publisher, 'publisher')
            if type(exact) is not bool:
                raise ValueError('Invalid original publication observation format')
            operation = 'prepare_exact_observation' if exact else 'prepare_observation'
            label = 'prepare_exact_publication_observation' if exact else 'prepare_publication_observation'
            self._check(label, self._call(
                'publication', operation, value.handle, response.handle,
                publisher.handle, current_configuration))

    def retire_publication_exact_observation_transport(self, value: _Output) -> bool:
        with self._lock:
            self._owned_output(value, 'publication')
            code = self._call('publication', 'retire_exact_observation_transport', value.handle)
            if code == -9:
                return False
            self._check('retire_publication_exact_observation_transport', code)
            return True

    def advance_wait_publication_observation(self, value: _Output, current_configuration: int,
                                             quantum: int) -> tuple[
            int, Literal['append_unknown', 'confirm_uncommitted_failure', 'adopt_committed_index'] | None]:
        """Deliver the original reconciled action, retaining the physical Store's ACK boundary."""
        if type(quantum) is not int or not 0 < quantum <= 1024:
            raise ValueError('Invalid Local publication observation quantum')
        with self._lock:
            self._publication_configuration(value, current_configuration)
            packed = self._call('publication', 'advance_wait_observation',
                                value.handle, current_configuration, quantum)
            operation = 'advance_wait_publication_observation'
            if type(packed) is not int:
                raise LocalCoreError(operation, -33)
            if packed < 0:
                self._check(operation, packed)
            work, action = divmod(packed, 8)
            if work > quantum or action not in (0, 1, 3, 4):
                raise LocalCoreError(operation, -33)
            if action == 1:
                return work, 'append_unknown'
            if action == 3:
                return work, 'confirm_uncommitted_failure'
            if action == 4:
                return work, 'adopt_committed_index'
            return work, None

    def retire_publication_observation(self, value: _Output) -> bool:
        """Retry the same response borrow's stop; no submit, commit or cancel."""
        with self._lock:
            self._owned_output(value, 'publication')
            code = self._call('publication', 'retire_observation', value.handle)
            if code == -9:
                return False
            self._check('retire_publication_observation', code)
            return True

    def reserve_publication_commit_export(self, publication: _Output, *,
                                          cleanup: Callable[[], bool],
                                          maximum: int = 1_048_576,
                                          source: bytes | None = None) -> _Output:
        """Read the original candidate within its reserved field byte bound."""
        return self._reserve_publication_read_export(publication, 'publication', cleanup, maximum, source)

    def reserve_saved_result_export(self, original: _Output, *,
                                    cleanup: Callable[[], bool],
                                    maximum: int = 1_048_576,
                                    source: bytes | None = None) -> _Output:
        """Borrow the same saved-read Owner within its bounded field output."""
        return self._reserve_publication_read_export(original, 'submission_lookup', cleanup, maximum, source)

    def reserve_publication_storage_window(self, publication: _Output, *,
                                           cleanup: Callable[[], bool], maximum: int) -> _Output:
        return self._reserve_publication_read_export(
            publication, 'publication', cleanup, maximum, None, storage_window=True)

    def _reserve_publication_read_export(self, publication: _Output, family: str,
                                         cleanup: Callable[[], bool],
                                         maximum: int, source: bytes | None, *,
                                         storage_window: bool = False) -> _Output:
        limit = _PUBLICATION_STORAGE_WINDOW_MAX if storage_window else 1_048_576
        if type(maximum) is not int or not 1 <= maximum <= limit:
            raise ValueError('Invalid original publication field output bound')
        if source is not None and (type(source) is not bytes or len(source) > 65536):
            raise ValueError('Invalid original SDK payload chunk')
        with self._lock:
            self._owned_output(publication, family)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = maximum
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, _original_metadata_stopped, source=source)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'publication_commit_export')))
            if source is not None:
                physical_bytes += self._input_copy_bytes(source)
            if storage_window:
                physical_bytes += 16 * 512
            handle = (self._call('publication_commit_export', 'reserve',
                                 publication.handle, ticket, physical_bytes) if limit == 1_048_576
                      else self._call('publication_commit_export', 'reserve_bounded',
                                      publication.handle, ticket, limit, physical_bytes))
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_publication_commit_export', handle)
            value = _Output(self._identity, ticket, handle, limit, 'publication_commit_export')
            self._loans[ticket] = value
            return value

    def produce_publication_commit_export(self, value: _Output,
                                          current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
            self._check('produce_publication_commit_export', self._call(
                'publication_commit_export', 'produce', value.handle, current_configuration))

    def publication_commit_material_count(self, publication: _Output,
                                          current_configuration: int) -> int:
        """Count original validated references, not durable Store entries."""
        with self._lock:
            self._publication_configuration(publication, current_configuration)
            count = self._call('publication_commit_export', 'count',
                               publication.handle, current_configuration)
            if type(count) is not int or not 8 <= count < 2**31:
                code = count if type(count) is int and count < 0 else -33
                raise LocalCoreError('publication_commit_material_count', code)
            return count

    def publication_commit_result_count(self, publication: _Output,
                                        current_configuration: int) -> int:
        """Count original completed Result occurrences, without Store or I/O."""
        with self._lock:
            self._publication_configuration(publication, current_configuration)
            count = self._call('publication_commit_export', 'result_count',
                               publication.handle, current_configuration)
            if type(count) is not int or not 0 <= count < 2**31:
                code = count if type(count) is int and count < 0 else -33
                raise LocalCoreError('publication_commit_result_count', code)
            return count

    def measure_publication_commit_storage_window(
            self, publication: _Output, current_configuration: int, ordinal: int) -> int:
        """Measure one original ordered window before reserving its transfer."""
        with self._lock:
            self._publication_configuration(publication, current_configuration)
            if type(ordinal) is not int or not 0 <= ordinal < 2**31:
                raise ValueError('Invalid original publication window ordinal')
            status = self._call('publication_commit_export', 'produce_storage_window',
                                publication.handle, 0, current_configuration, ordinal)
            if not 0 < status <= _PUBLICATION_STORAGE_WINDOW_MAX:
                raise LocalCoreError('measure_publication_commit_storage_window', status if status < 0 else -33)
            return status

    def produce_publication_commit_storage_window(
            self, publication: _Output, value: _Output, current_configuration: int, ordinal: int) -> None:
        with self._lock:
            self._publication_configuration(publication, current_configuration)
            if type(ordinal) is not int or not 0 <= ordinal < 2**31:
                raise ValueError('Invalid original publication window ordinal')
            self._owned_output(value, 'publication_commit_export')
            operation = 'produce_storage_window'
            self._check(operation, self._call('publication_commit_export', operation,
                publication.handle, value.handle, current_configuration, ordinal))

    def produce_publication_lookup_dependencies(self, value: _Output,                                                current_configuration: int) -> None:
        """Borrow both addresses and the exact-copy mode of the admitted index."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
            self._check('produce_publication_lookup_dependencies', self._call(
                'publication_commit_export', 'produce_lookup_dependencies', value.handle,
                current_configuration))

    def produce_publication_commit_index_key(self, value: _Output,
                                             current_configuration: int) -> None:
        """Project the original index's Owner-derived physical Store key.

        Read it with read_publication_commit_material(). Core retains the
        immutable projection and rechecks current access before reuse. This
        neither grants publisher authority nor confirms a Store commit.
        """
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
            self._check('produce_publication_commit_index_key', self._call(
                'publication_commit_export', 'produce_index_key', value.handle,
                current_configuration))

    def produce_publication_observed_index(self, value: _Output,
                                           current_configuration: int, *,
                                           field: _CommitMaterialField | Literal['storage_extent'] = 'wire') -> None:
        """Copy the actually stored index after a fresh current publisher check."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
            if type(field) is not str:
                raise ValueError('Invalid observed index field')
            code = 4 if field == 'storage_extent' else _COMMIT_MATERIAL_FIELDS.get(field)
            if code is None:
                raise ValueError('Invalid observed index field')
            self._check('produce_publication_observed_index', self._call(
                'publication_commit_export', 'produce_observed_index', value.handle,
                current_configuration, code))

    def produce_publication_observed_run_state(self, value: _Output,
                                               observed_at: _Input,
                                               current_configuration: int) -> None:
        """Copy the existing RunState Owner's original full-chain observation.

        The input carries only the physical observation time. Core retains its
        loan and separately checks current publisher and Account run/read.
        Read with read_publication_commit_material(); close the output before
        closing this same input. This supplies no durable ACK or read grant.
        """
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_input(observed_at)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
            self._check('produce_publication_observed_run_state', self._call(
                'publication_commit_export', 'produce_run_state', value.handle,
                observed_at.handle, current_configuration))

    def measure_publication_sdk_run_state(self, value: _Output, original_run: int,
                                           source: _Input, current_configuration: int) -> int:
        """Prepare the same original once and return its measured transfer extent."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_input(source)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(original_run) is not int or not 0 < original_run < 2**31
                    or type(current_configuration) is not int or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK Run observation')
            size = self._call('publication_commit_export', 'measure_sdk_run_state',
                              value.handle, original_run, source.handle, current_configuration)
            if type(size) is not int or not 0 < size <= 1_048_576:
                raise LocalCoreError('measure_publication_sdk_run_state',
                                     size if type(size) is int and size < 0 else -33)
            return size

    def emit_publication_sdk_run_state(self, value: _Output, original: _Output,
                                       current_configuration: int) -> None:
        """Emit the same original update into its separately funded output."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_output(original, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if value is original or type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid original SDK Run state transfer')
            self._check('emit_publication_sdk_run_state', self._call(
                'publication_commit_export', 'emit_sdk_run_state_bytes', value.handle,
                original.handle, current_configuration))

    def validate_publication_sdk_run_state(self, value: _Output,
                                            current_configuration: int) -> None:
        """Check the same prior row inside its actual physical CAS transaction."""
        self._publication_sdk_run_state_step(value, current_configuration, 'validate_sdk_run_state')

    def confirm_publication_sdk_run_state(self, value: _Output,
                                           current_configuration: int) -> None:
        """Reread the exact committed original before exposing candidate wire."""
        self._publication_sdk_run_state_step(value, current_configuration, 'confirm_sdk_run_state')

    def _publication_sdk_run_state_step(self, value: _Output, current_configuration: int,
                                       operation: str) -> None:
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current SDK Run observation')
            self._check(operation, self._call(
                'publication_commit_export', operation, value.handle, current_configuration))

    def produce_publication_sdk_delivery_lookup(self, value: _Output,
                                               request: _Input,
                                               original_run: int,
                                               current_configuration: int, *,
                                               observed_at_ms: int = 0) -> None:
        """Project only Common's original read-only delivery-attempt response."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_input(request)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(original_run) is not int or not 0 < original_run < 2**31
                    or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK delivery lookup')
            self._check('produce_sdk_delivery_lookup', self._call(
                'publication_commit_export', 'produce_sdk_delivery_lookup',
                value.handle, request.handle, original_run, current_configuration,
                _sdk_observed_at_ms(observed_at_ms)))

    def retire_publication_sdk_delivery_output(self, value: _Output) -> bool:
        """Retire transport only; the actual first preparation/request stay owned."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            code = self._call('publication_commit_export', 'retire_sdk_delivery_output', value.handle)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core retirement status')
            if code == -9:
                return False
            if code != 0:
                raise LocalCoreError('retire_sdk_delivery_output', code)
            return True

    def prepare_publication_sdk_payload_selection(self, first: _Output,
                                                  observed_at_ms: int,
                                                  current_configuration: int) -> int:
        """Prepare original codecs and return both Core-owned routing coordinates."""
        with self._lock:
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK payload configuration')
            pair = self._call('publication_commit_export', 'prepare_sdk_payload_selection',
                              first.handle, _sdk_observed_at_ms(observed_at_ms), current_configuration)
            if type(pair) is not int or pair >= 64:
                raise RuntimeError('Invalid Local Core payload selection')
            if pair < 0:
                raise LocalCoreError('prepare_sdk_payload_selection', pair)
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            return pair

    def validate_publication_sdk_live_return(self, first: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid original SDK live return configuration')
            code = self._call('publication_commit_export', 'validate_sdk_live_return',
                              first.handle, current_configuration)
            if code == -42:
                raise ValueError('Original Local Result expired during its return observation')
            if code == -32:
                raise ValueError('Original Local Run control changed')
            self._check('validate_sdk_live_return', code)
            self._owned_output(first, 'publication_commit_export')

    def bind_publication_sdk_payload_record(self, first: _Output, record: _Output,
                                           current_configuration: int,
                                           result: int, binding_index: int) -> None:
        """Bind the selected original Sealed record through existing Core Owners.

        Python proposes only physical inventory ordinals. Core matches the
        actual read binding and keeps the source loan until first cleanup.
        """
        with self._lock:
            self._owned_output(first, 'publication_commit_export')
            self._owned_output(record, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31
                    or any(type(index) is not int or not 0 <= index < 2**31
                           for index in (result, binding_index))):
                raise ValueError('Invalid original SDK payload record binding')
            code = self._call('publication_commit_export', 'bind_sdk_payload_record',
                              first.handle, record.handle, current_configuration,
                              result, binding_index)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core payload binding status')
            if code != 0:
                raise LocalCoreError('bind_sdk_payload_record', code)
            self._owned_output(first, 'publication_commit_export')
            self._owned_output(record, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')

    def prepare_publication_sdk_payload_input(self, first: _Output,
                                             observed_at_ms: int,
                                             current_configuration: int) -> None:
        """Check Core's current original read and backpressure before file I/O.

        This is not a durable permit. Producing the actual chunk rechecks the
        same current/Store facts; no read grant, use or attempt is installed.
        """
        with self._lock:
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK payload configuration')
            code = self._call_sdk_payload_read('prepare_sdk_payload_input', first.handle,
                                               _sdk_observed_at_ms(observed_at_ms), current_configuration)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core payload status')
            if code != 0:
                raise LocalCoreError('prepare_sdk_payload_input', code)
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')

    def prepare_publication_sdk_saved_payload(self, first: _Output, record: _Output,
                                              observed_at_ms: int, current_configuration: int,
                                              result: int, binding_index: int) -> None:
        """Admit the original Saved descriptor before opening it."""
        with self._lock:
            self._owned_output(first, 'publication_commit_export')
            self._owned_output(record, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31
                    or any(type(index) is not int or not 0 <= index < 8
                           for index in (result, binding_index))):
                raise ValueError('Invalid original SDK Saved payload binding')
            code = self._call_sdk_payload_read('prepare_sdk_saved_payload', first.handle,
                record.handle, _sdk_observed_at_ms(observed_at_ms), current_configuration, result, binding_index)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core Saved payload status')
            self._check('prepare_sdk_saved_payload', code)
            self._owned_output(first, 'publication_commit_export')
            self._owned_output(record, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')

    def produce_publication_sdk_payload_chunk(self, value: _Output, first: _Output,
                                             observed_at_ms: int,
                                             current_configuration: int, *, eof: bool) -> None:
        """Offer bounded original bytes to Core's codecs and existing sink.

        Physical acceptance, reader release and terminal Store ACK remain
        separate. Errors keep all original loans for their explicit cleanup.
        """
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_output(first, 'publication_commit_export')
            source = self._inputs.get(value.ticket)
            if source is None or source.source is None:
                raise ValueError('Original SDK payload source is unavailable')
            payload = source.source
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (value is first or len(payload) > 65536 or type(eof) is not bool
                    or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK payload chunk')
            code = self._call_sdk_payload_read('produce_sdk_payload_chunk', value.handle,
                                               first.handle, len(payload), _sdk_observed_at_ms(observed_at_ms),
                                               int(eof), current_configuration)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core payload status')
            if code != 0:
                raise LocalCoreError('produce_sdk_payload_chunk', code)
            for output in (value, first):
                self._owned_output(output, 'publication_commit_export')
            if self._inputs.get(value.ticket) is not source or source.source is not payload:
                raise ValueError('Original SDK payload source changed during transfer')
            if self._closing:
                raise RuntimeError('Local Core is closing')

    def confirm_publication_sdk_payload_chunk(self, value: _Output) -> int:
        """Record actual sink acceptance, without a new permit or Store ACK.

        Recording an already accepted chunk remains distinct from starting
        another read; closing does not fabricate acceptance or cancel the Run.
        """
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            count = self._call('publication_commit_export', 'confirm_sdk_payload_chunk',
                               value.handle)
            if type(count) is not int:
                raise RuntimeError('Invalid Local Core confirmed byte count')
            if count < 0:
                raise LocalCoreError('confirm_sdk_payload_chunk', count)
            # Core returns cumulative confirmed bytes, not this input chunk's
            # length. Its sink Owner enforces the original total byte limit.
            if count >= 2**63:
                raise RuntimeError('Invalid Local Core confirmed byte count')
            self._owned_output(value, 'publication_commit_export')
            return count

    def produce_publication_sdk_terminal_storage(self, value: _Output, first: _Output,
                                                 observed_at_ms: int,
                                                 current_configuration: int, *,
                                                 cancelled: bool = False,
                                                 prepare: bool = False) -> _JournalMutationGroup | None:
        """Project the original successor CAS; no physical COMMIT ACK occurs."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (value is first or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31
                    or type(cancelled) is not bool or type(prepare) is not bool):
                raise ValueError('Invalid original SDK terminal projection')
            arguments = (first.handle, _sdk_observed_at_ms(observed_at_ms), current_configuration, int(cancelled))
            if prepare:
                return self._capture_delivery_mutations(value, 'produce_sdk_terminal_storage', *arguments)
            code = self._call('publication_commit_export', 'produce_sdk_terminal_storage', value.handle, *arguments)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core terminal status')
            if code != 0:
                raise LocalCoreError('produce_sdk_terminal_storage', code)
            self._owned_output(value, 'publication_commit_export')
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')

    def confirm_publication_sdk_terminal_commit(self, output: _Output, first: _Output) -> None:
        """Acknowledge the same prevalidated successor after real physical COMMIT."""
        with self._lock:
            self._owned_output(output, 'publication_commit_export')
            self._owned_output(first, 'publication_commit_export')
            if self._closing or output is first:
                raise ValueError('Original SDK terminal commit continuation is unavailable')
            code = self._call('publication_commit_export', 'confirm_sdk_terminal_commit',
                              output.handle, first.handle)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core terminal status')
            if code != 0:
                raise LocalCoreError('confirm_sdk_terminal_commit', code)
            self._owned_output(output, 'publication_commit_export')
            self._owned_output(first, 'publication_commit_export')

    def observe_publication_sdk_terminal(self, first: _Output,
                                        current_configuration: int) -> None:
        """Validate actual saved terminal evidence; never write or replay bytes."""
        with self._lock:
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK terminal observation')
            code = self._call_sdk_payload_read('observe_sdk_terminal', first.handle,
                                               current_configuration)
            if type(code) is not int:
                raise RuntimeError('Invalid Local Core terminal status')
            if code != 0:
                raise LocalCoreError('observe_sdk_terminal', code)
            self._owned_output(first, 'publication_commit_export')
            if self._closing:
                raise RuntimeError('Local Core is closing')

    def _call_sdk_payload_read(self, name: Literal[
            'prepare_sdk_payload_input', 'prepare_sdk_saved_payload',
            'produce_sdk_payload_chunk', 'observe_sdk_terminal'],
            *arguments: int) -> int:
        """Lend the current read's existing Journal port to this read export."""
        binding = getattr(self, '_host_current_binding', None)
        current = binding._current if binding is not None else None
        callbacks = self._journal_callbacks(current.ticket) if current is not None else None
        if (callbacks is not None and (callbacks.reader is None
                or callbacks.reader is not binding._observed_reader
                or callbacks.current is not binding._current_observer)):
            raise ValueError('Original SDK payload Journal reader changed')
        return self._call('publication_commit_export', name, *arguments)

    def _sdk_read_delivery_storage(self, value: _Output, request: _Input,
                                   original_run: int, current_configuration: int,
                                   name: str) -> int:
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_input(request)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if (type(original_run) is not int or not 0 < original_run < 2**31
                    or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK delivery storage projection')
            return self._call('publication_commit_export', name,
                value.handle, request.handle, original_run, current_configuration)

    def prepare_publication_sdk_read_delivery_storage(self, value: _Output,
            request: _Input, original_run: int, current_configuration: int, *,
            observed_at_ms: int = 0) -> _JournalMutationGroup:
        """Prepare and transfer exactly one original proposal to its writer."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_input(request)
            if (value.limit != 1 or type(original_run) is not int or not 0 < original_run < 2**31
                    or type(current_configuration) is not int or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK delivery holder')
            return self._capture_delivery_mutations(value, 'prepare_sdk_read_delivery_storage',
                request.handle, original_run, current_configuration, _sdk_observed_at_ms(observed_at_ms))

    def validate_publication_sdk_read_delivery_storage(self, value: _Output,
            request: _Input, original_run: int, current_configuration: int) -> None:
        """Recheck the same prepared custody before the Store attempts COMMIT."""
        name = 'validate_sdk_read_delivery_storage'
        self._check(name, self._sdk_read_delivery_storage(
            value, request, original_run, current_configuration, name))

    def observe_publication_sdk_first_commit(self, value: _Output, request: _Input,
                                             original_run: int, *, confirmed: bool) -> None:
        """Report the physical outcome for the same precommit-validated holder."""
        with self._lock:
            self._owned_output(value, 'publication_commit_export')
            self._owned_input(request)
            if (value.limit != 1 or type(original_run) is not int or not 0 < original_run < 2**31
                    or type(confirmed) is not bool):
                raise ValueError('Invalid original SDK first COMMIT observation')
            name = 'observe_sdk_first_commit'
            self._check(name, self._call('publication_commit_export', name,
                value.handle, request.handle, original_run, int(not confirmed)))

    def _check_reader_evidence_originals(
            self, publication: _Output, record: _Output, configuration: int,
            result: int, binding: int, *, saved: bool) -> None:
        if saved:
            self._owned_output(publication, 'submission_lookup')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(configuration) is not int or not 0 < configuration < 2**31:
                raise ValueError('Invalid current publication configuration')
        else:
            self._publication_configuration(publication, configuration)
        self._owned_output(record, 'payload_record')
        limit = 8 if saved else 2**31
        if any(type(value) is not int or not 0 <= value < limit for value in (result, binding)):
            raise ValueError('Invalid original Result or commit binding index')

    def acquire_reader_evidence(
            self, publication: _Output, record: _Output, configuration: int,
            result: int, binding: int, payload: bytes, *,
            cleanup: Callable[[], bool], stopped: Callable[[int], bool],
            saved: bool) -> tuple[_Input, bool, int]:
        """Bind one fixed physical observation and retain its original loan."""
        with self._lock:
            self._check_reader_evidence_originals(
                publication, record, configuration, result, binding, saved=saved)
            if type(payload) is not bytes or len(payload) != _READER_EVIDENCE_BYTES:
                raise ValueError('Invalid Local physical reader evidence extent')
            args = (publication.handle, record.handle, configuration, result, binding)
            ticket = self._next_ticket
            if ticket >= 2**31:
                self._check('acquire_reader_evidence', self._call(
                    'publication_commit_export', 'acquire_reader_evidence', *args, 0, 0))
                raise RuntimeError('Local Core input identity exhausted')
            extent = self._input_copy_bytes(payload)
            self._next_ticket += 1
            self._inputs[ticket] = _PhysicalInput(payload, cleanup, stopped)
            receipt = self._call('publication_commit_export', 'acquire_reader_evidence',
                                 *args, ticket, extent)
            if receipt < 0:
                del self._inputs[ticket]
                self._check('acquire_reader_evidence', receipt)
            handle = receipt >> 32
            if not 0 < handle < 2**31:
                raise ValueError('Invalid original Local reader evidence receipt')
            loan = _Input(self._identity, ticket, handle, len(payload))
            self._loans[ticket] = loan
            sealed = bool(receipt & (1 << 31))
            code = -(receipt & ((1 << 31) - 1))
            return loan, sealed, code

    def validate_sealed_reader_facts(self, publication: _Output, record: _Output, observation: _Input,
                                     configuration: int, result: int, binding: int, *, saved: bool) -> None:
        """Keep both judgments in order under the actual bound reader."""
        with self._lock:
            self._check_reader_evidence_originals(publication, record, configuration, result, binding, saved=saved)
            invalid_observation = None
            try:
                self._owned_input(observation)
            except ValueError as error:
                invalid_observation = error
            code = self._call('publication_commit_export', 'validate_sealed_reader_facts',
                              publication.handle, record.handle, configuration, result, binding,
                              observation.handle if invalid_observation is None else 0)
            if -2048 < code < -1024:
                if invalid_observation is not None:
                    raise invalid_observation
                self._check('validate_sealed_reader_snapshot', code + 1024)
            self._check('validate_sealed_reader_binding', code)

    def _try_live_reader_facts(self, publication: _Output, record: _Output, observation: _Input,
                               configuration: int, result: int, binding: int) -> bool:
        """Validate the binding and sealed file facts on the same live Compute reader."""
        from ._local_host_binding import OriginalHostBinding
        host = getattr(self, '_host_current_binding', None)
        if (type(host) is not OriginalHostBinding
                or self._platform_vm_original is None
                or not self._ordinary_host or self._closing
                or any(type(value) is not int or not 0 <= value < 2**31
                       for value in (result, binding))):
            return False
        reader = host._observed_reader
        if (reader is None or reader._invocation_candidate is None or reader.check_unchanged is None
                or (reader._projected_prewrite is not None and not reader._projected_prewrite())):
            return False
        try:
            self._publication_configuration(publication, configuration)
            self._owned_output(record, 'payload_record')
            self._owned_input(observation)
        except ValueError:
            # Let the original validators keep binding-first failure ordering.
            return False
        code = self._call('publication_commit_export', 'validate_live_reader_facts',
                          publication.handle, record.handle, configuration, result, binding,
                          observation.handle)
        snapshot_code = code + 1024
        if snapshot_code in (-2, -5, -31, -32):
            self._check('validate_payload_snapshot', snapshot_code)
        self._check('validate_publication_commit_payload_binding', code)
        return True

    def _try_saved_reader_facts(self, original: _Output, record: _Output, observation: _Input,
                                configuration: int, result: int, binding: int) -> bool:
        """Use paired validation only on the eligible original closed reader."""
        from ._local_host_binding import OriginalHostBinding
        host = getattr(self, '_host_current_binding', None)
        if (type(host) is not OriginalHostBinding
                or self._platform_vm_original is None
                or not self._ordinary_host or self._closing
                or any(type(value) is not int or not 0 <= value < 8 for value in (result, binding))):
            return False
        reader = host._observed_reader
        if (reader is None or reader._invocation_candidate is None or reader.check_unchanged is None
                or (reader._projected_prewrite is not None and not reader._projected_prewrite()
                    and (reader._delivery_read_baseline is None
                         or reader._delivery_read_baseline(_SAVED_READER_FACTS_EXPORT) is None))):
            return False
        try:
            self._owned_output(original, 'submission_lookup')
            self._owned_output(record, 'payload_record')
            self._owned_input(observation)
        except ValueError:
            # Use the standalone validators' existing order for an invalid loan.
            return False
        code = self._call('publication_commit_export', 'validate_saved_reader_facts',
                          original.handle, record.handle, configuration, result, binding,
                          observation.handle)
        snapshot_code = code + 1024
        if snapshot_code in (-2, -5, -31, -32):
            self._check('validate_payload_snapshot', snapshot_code)
        self._check('validate_saved_payload_binding', code)
        return True

    def begin_saved_read_cleanup(self, original: _Output) -> None:
        """Retire interrupted synchronous call latches, never physical duties.

        The original serialized invocation must have returned or trapped. Normal
        work remains fenced; this neither repeats it nor acknowledges any Store,
        Reader, buffer loan, native child or parent. Their existing close ports
        still decide whether the same original can retire.
        """
        with self._lock:
            self._owned_output(original, 'submission_lookup')
            if (not getattr(self, '_ordinary_host', False) or not self._closing
                    or self._invoking or self._host_fuel_phase != 'cleanup'):
                raise RuntimeError('Original saved read requires quiescent terminal cleanup')
            self._check('begin_saved_read_cleanup', self._call(
                'submission', 'begin_cleanup', original.handle))

    def begin_interrupted_sdk_delivery_preparation_cleanup(
            self, publication: _Output, original: _Output) -> None:
        """Retire only interrupted delivery-construction latches after unwind."""
        with self._lock:
            if not self._closing or self._host_fuel_phase != 'cleanup':
                return
            if self._invoking:
                raise RuntimeError('Original delivery preparation still executing')
            self._owned_output(publication, 'publication')
            self._owned_output(original, 'publication_commit_export')
            if original.limit != 1:
                raise ValueError('Invalid original SDK delivery holder extent')
            self._check('begin_sdk_delivery_preparation_cleanup', self._call(
                'publication_commit_export', 'begin_sdk_delivery_preparation_cleanup',
                publication.handle, original.handle))

    def read_publication_commit_material(self, value: _Output) -> bytes:
        """Read original raw bytes, without parsing or recreating a contract."""
        return self._read_output(value, 'publication_commit_export', 'length')

    def read_publication_commit_export(self, value: _Output) -> bytes:
        return self._read_output(value, 'publication_commit_export', 'length')

    def close_publication_commit_export(self, value: _Output) -> bool:
        return self._close_output(value, 'publication_commit_export', 'close')

    def reserve_payload_request(self, publication: _Output, index: int,
                                request: _Input, *, cleanup: Callable[[], bool]) -> _Output:
        """Project existing Core payload intent; grants no write permission."""
        with self._lock:
            self._owned_output(publication, 'publication')
            self._owned_input(request)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(index) is not int or not 0 <= index < 2**31:
                raise ValueError('Invalid original payload Result index')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = _PAYLOAD_RECORD_WIRE_LIMIT
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_request')))
            handle = self._call('payload_request', 'reserve', publication.handle, index,
                                request.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_request', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_request')
            self._loans[ticket] = value
            return value

    def produce_payload_request(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_request')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_request', self._call(
                'payload_request', 'produce', value.handle, current_configuration))

    def read_payload_request(self, value: _Output) -> bytes:
        return self._read_output(value, 'payload_request', 'length')

    def close_payload_request(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_request', 'close')

    def start_payload_replay(self, value: _Output, current_configuration: int) -> None:
        """Read the original Result through Core; does not start a Store write."""
        with self._lock:
            self._owned_output(value, 'payload_request')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('start_payload_replay', self._call(
                'payload_request', 'start_replay', value.handle, current_configuration))

    def reserve_payload_chunk(self, request: _Output, maximum: int, *,
                              cleanup: Callable[[], bool]) -> _Output:
        """Reserve one accounted copy before the original replay Owner advances."""
        with self._lock:
            self._owned_output(request, 'payload_request')
            if type(maximum) is not int or not 0 < maximum < 2**31:
                raise ValueError('Invalid original payload amount')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = min(65_536, maximum)
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_chunk')))
            handle = self._call('payload_chunk', 'reserve', request.handle,
                                ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_chunk', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_chunk')
            self._loans[ticket] = value
            return value

    def produce_payload_chunk(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_chunk')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_chunk', self._call(
                'payload_chunk', 'produce', value.handle, current_configuration))

    def read_payload_chunk(self, value: _Output, current_configuration: int) -> tuple[bytes, bool]:
        """Recheck current custody even for cached bytes; EOF is not Store commit."""
        with self._lock:
            self._owned_output(value, 'payload_chunk')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('read_payload_chunk', self._call(
                'payload_chunk', 'validate', value.handle, current_configuration))
            wire = self._read_output(value, 'payload_chunk', 'length')
            final = self._call('payload_chunk', 'final', value.handle)
            if final not in (0, 1):
                raise LocalCoreError('payload_chunk_final', final)
            return wire, final == 1

    def close_payload_chunk(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_chunk', 'close')

    def reserve_payload_record(self, request: _Output, *,
                               cleanup: Callable[[], bool]) -> _Output:
        """Retain the original Core Intent; does not reserve disk capacity."""
        with self._lock:
            self._owned_output(request, 'payload_request')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = _PAYLOAD_RECORD_WIRE_LIMIT
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = self._output_copy_bytes(limit) + sys.getsizeof(
                _Output(self._identity, ticket, 0, limit, 'payload_record'))
            handle = self._call('payload_record', 'reserve', request.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_record', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_record')
            self._loans[ticket] = value
            return value

    def produce_payload_record(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_record', self._call(
                'payload_record', 'produce', value.handle, current_configuration))

    def read_payload_record(self, value: _Output, current_configuration: int) -> bytes:
        with self._lock:
            self._owned_output(value, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('read_payload_record', self._call(
                'payload_record', 'validate', value.handle, current_configuration))
            return self._read_output(value, 'payload_record', 'length')

    def advance_saved_read_operation(
            self, original: _Output, current: _Output | None = None, *, descriptor: bool,
    ) -> tuple[int, tuple[_Output, _SavedPayloadDescriptor] | None]:
        """Lend a physical Read or advance only the admitted immutable plan."""
        with self._lock, self._native_scope():
            self._owned_output(original, 'submission_lookup')
            if (original.limit != _SAVED_RESULT_OUTPUT_BYTES
                    or original.ticket in self._pending_saved_descriptors):
                raise ValueError('Original Saved Read is unavailable')
            if current is None:
                if getattr(self, '_host_current_binding', None) is not None:
                    raise ValueError('Saved planning requires a returned physical Read')
                progress = self._call('submission', 'advance_saved_read', original.handle, 0, 0, 0)
                if progress in (1, 2):
                    return progress, None
                raise LocalCoreError('advance_saved_read', progress)

            callbacks = self._host_current_ready(current)
            reader = callbacks.reader
            if not descriptor:
                progress = self._call('submission', 'advance_saved_read', original.handle, current.handle, 0, 0)
                if callbacks.failure is not None:
                    raise callbacks.failure
                if progress in (0, 1):
                    return progress, None
                raise LocalCoreError('advance_saved_read', progress)
            if (reader is None or reader.check_unchanged is None
                    or not self._closed_publisher_memory()):
                raise ValueError('Original Saved Read descriptor is unavailable')
            memory = self._exports.get('memory')
            self._bulk_memory_current(memory)
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = _SAVED_PAYLOAD_DESCRIPTOR_WIRE_LIMIT
            physical = _PhysicalInput(b'', _original_metadata_cleanup, _original_metadata_stopped)
            self._inputs[ticket] = physical
            self._pending_saved_descriptors[original.ticket] = ticket
            copied = max(self._output_copy_bytes(limit), 2 * limit + 3 * sys.getsizeof(b''))
            physical_bytes = copied + _SAVED_PAYLOAD_DESCRIPTOR_BODY_WORKSPACE + sys.getsizeof(
                _Output(self._identity, ticket, 0, limit, 'payload_record'))
            packed = self._call('submission', 'advance_saved_read', original.handle, current.handle, ticket, physical_bytes)
            if callbacks.failure is not None:
                raise callbacks.failure
            if packed == 1:
                # The planning quantum returned before acquiring any child.
                del self._pending_saved_descriptors[original.ticket]
                del self._inputs[ticket]
                return packed, None
            if packed <= 0:
                raise LocalCoreError('advance_saved_read', packed)
            offset, length = packed & 0xffffffff, packed >> 32
            self._bulk_memory_current(memory)
            size = memory.data_len(self._store)
            if (size > _MEMORY_LIMIT or not 4 < length <= limit
                    or not 0 < offset <= size or length > size - offset):
                raise LocalCoreError('saved_read_descriptor_block', -5)
            output = bytes(memory.read(self._store, offset, offset + length))
            self._bulk_memory_current(memory)
            self._owned_output(original, 'submission_lookup')
            reader.check_unchanged(reader)
            if (callbacks.reader is not reader or self._inputs.get(ticket) is not physical
                    or len(output) != length):
                raise LocalCoreError('saved_read_descriptor_block', -5)
            handle, = unpack_from('<I', output, length - 4)
            if not 0 < handle < 2**31:
                raise LocalCoreError('saved_read_descriptor_block', -5)
            descriptor = self._decode_saved_payload_descriptor(output)
            record = _Output(self._identity, ticket, handle, limit, 'payload_record')
            physical.payload = output
            self._loans[ticket] = record
            del self._pending_saved_descriptors[original.ticket]
            return 0, (record, descriptor)

    @staticmethod
    def _decode_saved_payload_descriptor(wire: bytes) -> _SavedPayloadDescriptor:
        header = _SAVED_PAYLOAD_DESCRIPTOR_HEADER
        if len(wire) <= header:
            raise ValueError('Invalid original Saved payload descriptor extent')
        (revision, extent, result, binding, deadline, device, inode, size,
         directory_device, directory_inode, *sizes) = unpack_from('<qIBBq5Q5H', wire)
        names_extent = sum(sizes)
        if (revision < 0 or not 0 < extent <= _PAYLOAD_RECORD_WIRE_LIMIT
                or not all(sizes) or names_extent > _SAVED_PAYLOAD_NAMES_WIRE_LIMIT
                or len(wire) != header + extent + names_extent + 4):
            raise ValueError('Invalid original Saved payload descriptor extent')
        if result > 7 or binding > 7 or not 0 <= deadline <= 253402300799999:
            raise ValueError('Invalid original Saved payload routing fields')
        cursor = header + extent
        fields: list[str] = []
        for length in sizes:
            end = cursor + length
            fields.append(wire[cursor:end].decode('ascii'))
            cursor = end
        object_name, digest, material, authority, allocation_name = fields
        snapshot = _local_files.PhysicalFileSnapshot(
            _local_files.PhysicalFileObservation(
                _local_files.PhysicalFileIdentity(device, inode), size), digest)
        return _SavedPayloadDescriptor(
            revision, wire[header:header + extent], result, binding, deadline, object_name,
            snapshot, material, authority, allocation_name,
            _local_files.PhysicalFileIdentity(directory_device, directory_inode))

    def begin_payload_record(self, value: _Output, current_configuration: int) -> None:
        """Mark this one physical write; a repeated begin is not a resend permit."""
        with self._lock:
            self._owned_output(value, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('begin_payload_record', self._call(
                'payload_record', 'begin', value.handle, current_configuration))

    def confirm_payload_record(self, value: _Output, observation: _Input,
                               current_configuration: int) -> None:
        """Resolve the original pending Intent from actual physical Store bytes."""
        with self._lock:
            self._owned_output(value, 'payload_record')
            self._owned_input(observation)
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('confirm_payload_record', self._call(
                'payload_record', 'confirm', value.handle, observation.handle, current_configuration))

    def close_payload_record(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_record', 'close')

    def reserve_payload_reservation(self, request: _Output, *,
                               cleanup: Callable[[], bool]) -> _Output:
        """Project the original Reserved transition; does not reserve disk capacity."""
        with self._lock:
            self._owned_output(request, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = _PAYLOAD_RECORD_WIRE_LIMIT
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_reservation')))
            handle = self._call('payload_reservation', 'reserve', request.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_reservation', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_reservation')
            self._loans[ticket] = value
            return value

    def produce_payload_reservation(self, value: _Output, observation: _Input,
                                    current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_reservation')
            self._owned_input(observation)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_reservation', self._call(
                'payload_reservation', 'produce', value.handle, observation.handle, current_configuration))

    def read_payload_reservation(self, value: _Output, current_configuration: int) -> bytes:
        with self._lock:
            self._owned_output(value, 'payload_reservation')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('read_payload_reservation', self._call(
                'payload_reservation', 'validate', value.handle, current_configuration))
            return self._read_output(value, 'payload_reservation', 'length')

    def begin_payload_reservation(self, value: _Output, current_configuration: int) -> None:
        """Mark this one physical write; a repeated begin is not a resend permit."""
        with self._lock:
            self._owned_output(value, 'payload_reservation')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('begin_payload_reservation', self._call(
                'payload_reservation', 'begin', value.handle, current_configuration))

    def confirm_payload_reservation(self, value: _Output, observation: _Input,
                               current_configuration: int) -> None:
        """Confirm the original Reserved transition from actual physical Store bytes."""
        with self._lock:
            self._owned_output(value, 'payload_reservation')
            self._owned_input(observation)
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('confirm_payload_reservation', self._call(
                'payload_reservation', 'confirm', value.handle, observation.handle, current_configuration))

    def close_payload_reservation(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_reservation', 'close')

    def reserve_payload_writing(self, request: _Output, kind: int, *,
                               cleanup: Callable[[], bool]) -> _Output:
        """Project Writing (1), physical ownership (2) or Sealed (3); Core decides."""
        with self._lock:
            self._owned_output(request, 'payload_record')
            if type(kind) is not int or kind not in (1, 2, 3):
                raise ValueError('Invalid payload writing transition')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = _PAYLOAD_RECORD_WIRE_LIMIT
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_writing')))
            handle = self._call('payload_writing', 'reserve', request.handle, kind, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_writing', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_writing')
            self._loans[ticket] = value
            return value

    def produce_payload_writing(self, value: _Output, observation: _Input | None,
                                    current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_writing')
            if observation is not None:
                self._owned_input(observation)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_writing', self._call(
                'payload_writing', 'produce', value.handle, 0 if observation is None else observation.handle,
                current_configuration))

    def read_payload_writing(self, value: _Output, current_configuration: int) -> bytes:
        with self._lock:
            self._owned_output(value, 'payload_writing')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('read_payload_writing', self._call(
                'payload_writing', 'validate', value.handle, current_configuration))
            return self._read_output(value, 'payload_writing', 'length')

    def begin_payload_writing(self, value: _Output, current_configuration: int) -> None:
        """Mark this one physical write; a repeated begin is not a resend permit."""
        with self._lock:
            self._owned_output(value, 'payload_writing')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('begin_payload_writing', self._call(
                'payload_writing', 'begin', value.handle, current_configuration))

    def confirm_payload_writing(self, value: _Output, observation: _Input,
                               current_configuration: int) -> None:
        """Confirm the original Writing/Owned transition from actual Store bytes."""
        with self._lock:
            self._owned_output(value, 'payload_writing')
            self._owned_input(observation)
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('confirm_payload_writing', self._call(
                'payload_writing', 'confirm', value.handle, observation.handle, current_configuration))

    def close_payload_writing(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_writing', 'close')

    def reserve_payload_names(self, record: _Output, *, cleanup: Callable[[], bool]) -> _Output:
        """Retain original Core-selected names; this grants no file or Store I/O."""
        with self._lock:
            self._owned_output(record, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 1024
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_names')))
            handle = self._call('payload_names', 'reserve', record.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_names', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_names')
            self._loans[ticket] = value
            return value

    def produce_payload_names(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_names')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_names', self._call(
                'payload_names', 'produce', value.handle, current_configuration))

    def read_payload_names(self, value: _Output, current_configuration: int) -> bytes:
        with self._lock:
            self._owned_output(value, 'payload_names')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('read_payload_names', self._call(
                'payload_names', 'validate', value.handle, current_configuration))
            return self._read_output(value, 'payload_names', 'length')

    def close_payload_names(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_names', 'close')

    def reserve_payload_binding(self, record: _Output, *, cleanup: Callable[[], bool]) -> _Output:
        """Bind the original confirmed Sealed record; no Store or publisher grant."""
        with self._lock:
            self._owned_output(record, 'payload_record')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            limit = self._call('payload_binding', 'transport_limit', record.handle)
            if type(limit) is not int:
                raise RuntimeError('Invalid Local Core binding transport extent')
            if not 1 <= limit <= 65_536:
                raise LocalCoreError('payload_binding_transport_limit', limit)
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_binding')))
            handle = self._call('payload_binding', 'reserve', record.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_binding', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_binding')
            self._loans[ticket] = value
            return value

    def produce_payload_binding(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_binding')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_binding', self._call(
                'payload_binding', 'produce', value.handle, current_configuration))

    def validate_payload_binding(self, value: _Output, current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_binding')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('validate_payload_binding', self._call(
                'payload_binding', 'validate', value.handle, current_configuration))

    def read_payload_binding(self, value: _Output, current_configuration: int) -> bytes:
        with self._lock:
            self.validate_payload_binding(value, current_configuration)
            return self._read_output(value, 'payload_binding', 'length')

    def close_payload_binding(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_binding', 'close')

    def reserve_payload_allocation(self, request: _Output, kind: int, limit: int, *,
                               cleanup: Callable[[], bool]) -> _Output:
        """Project original allocation intent (1) or directory ownership (2)."""
        with self._lock:
            self._owned_output(request, 'payload_record')
            if type(kind) is not int or kind not in (1, 2):
                raise ValueError('Invalid payload allocation write')
            if type(limit) is not int or not 1 <= limit <= 65_536:
                raise ValueError('Invalid payload allocation transport bound')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit,
                                                      'payload_allocation')))
            handle = self._call('payload_allocation', 'reserve', request.handle, kind, ticket, limit, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_payload_allocation', handle)
            value = _Output(self._identity, ticket, handle, limit, 'payload_allocation')
            self._loans[ticket] = value
            return value

    def produce_payload_allocation(self, value: _Output, observation: _Input,
                                    current_configuration: int) -> None:
        with self._lock:
            self._owned_output(value, 'payload_allocation')
            self._owned_input(observation)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('produce_payload_allocation', self._call(
                'payload_allocation', 'produce', value.handle, observation.handle,
                current_configuration))

    def read_payload_allocation(self, value: _Output, current_configuration: int) -> bytes:
        with self._lock:
            self._owned_output(value, 'payload_allocation')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('read_payload_allocation', self._call(
                'payload_allocation', 'validate', value.handle, current_configuration))
            return self._read_output(value, 'payload_allocation', 'length')

    def begin_payload_allocation(self, value: _Output, current_configuration: int) -> None:
        """Mark this one physical write; a repeated begin is not a resend permit."""
        with self._lock:
            self._owned_output(value, 'payload_allocation')
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('begin_payload_allocation', self._call(
                'payload_allocation', 'begin', value.handle, current_configuration))

    def confirm_payload_allocation(self, value: _Output, observation: _Input,
                               current_configuration: int) -> None:
        """Observe the same allocation CAS; grants no acquisition or resend permission."""
        with self._lock:
            self._owned_output(value, 'payload_allocation')
            self._owned_input(observation)
            if type(current_configuration) is not int or not 0 < current_configuration < 2**31:
                raise ValueError('Invalid current payload configuration')
            self._check('confirm_payload_allocation', self._call(
                'payload_allocation', 'confirm', value.handle, observation.handle, current_configuration))

    def close_payload_allocation(self, value: _Output) -> bool:
        return self._close_output(value, 'payload_allocation', 'close')

    def reserve_material(self, run: int, kind: int, *,
                         cleanup: Callable[[], bool]) -> _Output:
        """Private Host projection; neither Run admission nor durable storage.

        The Host retains the returned loan through persistence and cleanup.
        Its trusted Run handle belongs to this instance; it is not a wire ref.
        """
        with self._lock:
            if (self._closing or type(run) is not int or run <= 0 or
                    type(kind) is not int or kind not in (1, 2, 3, 4, 5, 7, 8, 9)):
                raise ValueError('Invalid Local material projection')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 1_048_576
            # Register physical custody before entering Wasm, but allocate
            # the large destination only after Core reserves its capacity.
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit) +
                              sys.getsizeof(_Output(self._identity, ticket, 0, limit)))
            handle = self._call('material', 'reserve', run, kind, ticket,
                                physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_material', handle)
            value = _Output(self._identity, ticket, handle, limit)
            self._loans[ticket] = value
            return value

    def reserve_submitted_run_rows(self, run: int, current: int, source: _Input, *,
                                   cleanup: Callable[[], bool]) -> _Output:
        """Project original Owner row candidates, never a committed admission.

        The original Run/current configuration and input borrow remain in Core
        until this same output handle finishes cleanup. The installed Host must
        separately fence authenticated epoch, count and current authority in
        the actual Store transaction before any public acceptance.
        """
        with self._lock:
            if (self._closing or type(run) is not int or run <= 0
                    or type(current) is not int or current <= 0):
                raise ValueError('Invalid original Local submitted row projection')
            self._owned_input(source)
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 1_048_576
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit)))
            handle = self._call('material', 'reserve_submitted_rows', run, current,
                                source.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_submitted_run_rows', handle)
            value = _Output(self._identity, ticket, handle, limit)
            self._loans[ticket] = value
            return value

    def _owned_native(self, value: _NativeAttempt) -> None:
        if (type(value) is not _NativeAttempt or value.owner is not self._identity
                or self._native_loans.get(value.handle) is not value):
            raise ValueError('Foreign or released Local Native attempt')

    def native_configuration_capacity(self, configuration: int) -> LocalNativeCapacity:
        """Read the existing Core inventory; this does not reserve or start I/O."""
        with self._lock:
            if self._closing or type(configuration) is not int or configuration <= 0:
                raise ValueError('Invalid Local Native configuration')
            values = [self._call('source', 'capacity', configuration, field)
                      for field in range(3)]
            for value in values:
                if value < 0:
                    raise LocalCoreError('native_configuration_capacity', value)
            return LocalNativeCapacity(*values)

    def reserve_native_attempt(self, configuration: int, start: int, input: _Input, *,
                               settled: Callable[[], bool], stopped: Callable[[], bool],
                               cleaned: Callable[[], bool]) -> _NativeAttempt:
        """Bind physical observations before starting the issued Core attempt.

        Configuration/start are private handles from this installed instance.
        This operation neither starts DuckDB I/O nor decides Source completion.
        """
        with self._lock:
            self._owned_input(input)
            if (self._closing or type(configuration) is not int or configuration <= 0
                    or type(start) is not int or start <= 0
                    or not all(callable(item) for item in (settled, stopped, cleaned))):
                raise ValueError('Invalid Local Native attempt reservation')
            handle = self._call('source', 'reserve_attempt', configuration, start,
                                input.handle)
            if handle <= 0:
                raise LocalCoreError('reserve_native_attempt', handle)
            value = _NativeAttempt(self._identity, handle)
            self._native_loans[handle] = value
            self._native_observers[handle] = (settled, stopped, cleaned)
            return value

    def start_native_attempt(self, value: _NativeAttempt) -> None:
        with self._lock:
            self._owned_native(value)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('start_native_attempt', self._call('source', 'start', value.handle))
            self._check('native_attempt_started', self._call('source', 'started', value.handle))

    def accept_native_event(self, value: _NativeAttempt, kind: int, input: _Input) -> None:
        with self._lock:
            self._owned_native(value)
            self._owned_input(input)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            if type(kind) is not int or kind not in (1, 2, 3, 4, 5, 6):
                raise ValueError('Invalid Local Native event kind')
            self._check('accept_native_event', self._call('source', 'accept',
                                                        value.handle, kind, input.handle))

    def close_native_event(self, value: _NativeAttempt) -> bool:
        with self._lock:
            self._owned_native(value)
            code = self._call('source', 'close_event', value.handle)
            if code == -9:
                return False
            self._check('close_native_event', code)
            return True

    def native_source_completed(self, value: _NativeAttempt) -> bool:
        """Core receipt completion only; not a Run success/publication result."""
        with self._lock:
            self._owned_native(value)
            code = self._call('source', 'completed', value.handle)
            if code == -33:
                return False
            self._check('native_source_completed', code)
            return True

    def close_native_attempt(self, value: _NativeAttempt) -> bool:
        with self._lock:
            self._owned_native(value)
            code = self._call('source', 'close_attempt', value.handle)
            if code == -9:
                return False
            self._check('close_native_attempt', code)
            del self._native_loans[value.handle]
            del self._native_observers[value.handle]
            return True

    def _owned_compute(self, value: _Compute) -> None:
        if (type(value) is not _Compute or value.owner is not self._identity
                or self._compute_loans.get(value.handle) is not value):
            raise ValueError('Foreign or released Local Compute configuration')

    def reserve_native_compute(self, attempt: _NativeAttempt, input: _Input) -> _Compute:
        """Issue custody before configuring the exact completed Native capture."""
        with self._lock:
            self._owned_native(attempt)
            self._owned_input(input)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            handle = self._call('compute', 'reserve', attempt.handle, input.handle)
            if handle <= 0:
                raise LocalCoreError('reserve_native_compute', handle)
            value = _Compute(self._identity, handle)
            self._compute_loans[handle] = value
            return value

    def configure_native_compute(self, value: _Compute) -> None:
        """Configuration is not task activation, Run success or publication."""
        with self._lock:
            self._owned_compute(value)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('configure_native_compute', self._call('compute', 'configure', value.handle))
            self._check('native_compute_configured', self._call('compute', 'configured', value.handle))

    def close_native_compute(self, value: _Compute) -> bool:
        with self._lock:
            self._owned_compute(value)
            code = self._call('compute', 'close', value.handle)
            if code == -9:
                return False
            self._check('close_native_compute', code)
            del self._compute_loans[value.handle]
            return True

    def _owned_task(self, value: _Task) -> None:
        if (type(value) is not _Task or value.owner is not self._identity
                or self._task_loans.get(value.handle) is not value):
            raise ValueError('Foreign or released Local task')

    def reserve_task(self, compute: _Compute, current_configuration: int) -> _Task:
        with self._lock:
            self._owned_compute(compute)
            if (self._closing or type(current_configuration) is not int
                    or current_configuration <= 0):
                raise ValueError('Invalid current Local task configuration')
            handle = self._call('task', 'reserve', compute.handle, current_configuration)
            if handle <= 0:
                raise LocalCoreError('reserve_task', handle)
            value = _Task(self._identity, handle)
            self._task_loans[handle] = value
            return value

    def reserve_next_sdk_task(self, compute: _Compute, current_configuration: int) -> _Task | None:
        """Drive Core's original next task; explicit end is checked there."""
        with self._lock:
            self._owned_compute(compute)
            if (self._closing or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK task configuration')
            handle = self._call('task', 'reserve_next_sdk', compute.handle, current_configuration)
            if type(handle) is not int or not 0 <= handle < 2**31:
                raise LocalCoreError('reserve_next_sdk_task', handle if type(handle) is int else -33)
            if handle == 0:
                return None
            value = _Task(self._identity, handle)
            self._task_loans[handle] = value
            return value

    def start_task(self, value: _Task) -> None:
        self._task_operation(value, 'start')
        self._task_operation(value, 'started')

    def prepare_task_model_dispatch(self, value: _Task, clock: _Input) -> None:
        """Retain the waiting original's dispatch authority under its live reader."""
        with self._lock:
            self._owned_task(value)
            self._owned_input(clock)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('prepare_model_dispatch', self._call(
                'task', 'prepare_model_dispatch', value.handle, clock.handle))

    def stage_task_model_entry(self, value: _Task, clock: _Input) -> None:
        """Advance the waiting original to its one pending journal operation."""
        with self._lock:
            self._owned_task(value)
            self._owned_input(clock)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('stage_model_entry', self._call(
                'task', 'stage_model_entry', value.handle, clock.handle))

    def reserve_task_model_entry(self, task: _Task, compute: _Compute) -> _Output:
        return self._reserve_task_model_material(task, compute, 'entry')

    def reserve_task_model_request(self, task: _Task, compute: _Compute) -> _Output:
        return self._reserve_task_model_material(task, compute, 'request')

    def reserve_task_model_raw(self, task: _Task, compute: _Compute) -> _Output:
        return self._reserve_task_model_material(task, compute, 'raw')

    def reserve_task_model_raw_sealed(self, task: _Task, compute: _Compute) -> _Output:
        return self._reserve_task_model_material(task, compute, 'raw_sealed')

    def reserve_task_model_settlement(self, task: _Task, compute: _Compute) -> _Output:
        return self._reserve_task_model_material(task, compute, 'settlement')

    def reserve_task_model_settlement_store(self, task: _Task, compute: _Compute) -> _Output:
        return self._reserve_task_model_material(task, compute, 'settlement_store')

    def _reserve_task_model_material(self, task: _Task, compute: _Compute,
                                    kind: Literal['entry', 'request', 'raw', 'raw_sealed', 'settlement', 'settlement_store']) -> _Output:
        with self._lock:
            self._owned_task(task)
            self._owned_compute(compute)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            bound = f'model_{kind}_bound'
            limit = self._call('task', bound, task.handle, compute.handle)
            if not 0 < limit <= 1_048_576:
                raise LocalCoreError(bound, limit)
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            self._inputs[ticket] = _PhysicalInput(b'', lambda: True, lambda _: True)
            # The export remains held alongside the sliced body and Store
            # readback. Block-copy scratch is separately part of the same loan.
            allowance = (self._output_copy_bytes(limit) + 2 * sys.getsizeof(bytes())
                         + 2 * limit + sys.getsizeof(_Output(self._identity, ticket, 0, limit)))
            operation = f'reserve_model_{kind}'
            handle = self._call('task', operation, task.handle, compute.handle, ticket, allowance)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError(operation, handle)
            value = _Output(self._identity, ticket, handle, limit)
            self._loans[ticket] = value
            return value

    def produce_task_model_entry(self, task: _Task, clock: _Input, value: _Output) -> None:
        self._task_model_observation(task, clock, value, 'produce_model_entry')

    def produce_task_model_request(self, task: _Task, clock: _Input, value: _Output) -> None:
        self._task_model_observation(task, clock, value, 'produce_model_request')

    def check_task_model_request(self, task: _Task, clock: _Input, value: _Output) -> None:
        self._task_model_observation(task, clock, value, 'check_model_request')

    def claim_task_model_request(self, task: _Task, clock: _Input, value: _Output) -> None:
        self._task_model_observation(task, clock, value, 'claim_model_request')

    def finish_task_model_request(self, task: _Task, value: _Output, *,
                                  response: _Input | None, status: int) -> None:
        with self._lock:
            self._owned_task(task)
            self._owned_output(value, 'material')
            if response is not None:
                self._owned_input(response)
            self._check('finish_model_request', self._call(
                'task', 'finish_model_request', task.handle, value.handle,
                response.handle if response is not None else 0, status))

    def produce_task_model_raw(self, task: _Task, clock: _Input, value: _Output) -> None:
        self._task_model_observation(task, clock, value, 'produce_model_raw')

    def produce_task_model_raw_sealed(self, task: _Task, clock: _Input, value: _Output,
                                      packet: _Input) -> None:
        with self._lock:
            self._owned_input(packet)
            self._task_model_observation(
                task, clock, value, 'produce_model_raw_sealed', packet.handle)

    def inspect_task_model_raw_store(self, task: _Task, clock: _Input, value: _Output, *,
                                     authenticated: _Input | None = None) -> None:
        with self._lock:
            if authenticated is not None:
                self._owned_input(authenticated)
            self._task_model_observation(task, clock, value, 'inspect_model_raw_store',
                                         authenticated.handle if authenticated is not None else 0)

    def finish_task_model_raw_store(self, task: _Task, value: _Output, *,
                                    clock: _Input | None = None, expose: bool = False) -> None:
        with self._lock:
            self._owned_task(task)
            self._owned_output(value, 'material')
            if clock is not None:
                self._owned_input(clock)
                if expose:
                    raise ValueError('Original Raw validation must return before exposure')
            self._check('finish_model_raw_store', self._call('task', 'finish_model_raw_store',
                task.handle, clock.handle if clock is not None else 0, value.handle,
                2 if expose else int(clock is not None)))

    def advance_task_model_response(self, task: _Task, clock: _Input, quantum: int) -> int:
        """Advance just this original after the physical response was resolved."""
        if type(quantum) is not int or not 0 < quantum <= 2**31 - 1:
            raise ValueError('Invalid Local Model response quantum')
        with self._lock:
            self._owned_task(task)
            self._owned_input(clock)
            return self._call('task', 'advance_model_response', task.handle, clock.handle, quantum)

    def advance_task_model_settlement(self, task: _Task, clock: _Input, quantum: int) -> bool:
        if type(quantum) is not int or not 0 < quantum <= 2**31 - 1:
            raise ValueError('Invalid Local Model settlement quantum')
        with self._lock:
            self._owned_task(task)
            self._owned_input(clock)
            code = self._call('task', 'advance_model_settlement', task.handle, clock.handle, quantum)
            if code in (0, 1):
                return code == 1
            self._check('advance_model_settlement', code)
            raise AssertionError('Invalid original Model settlement status')

    def produce_task_model_settlement(self, task: _Task, clock: _Input, value: _Output) -> None:
        self._task_model_observation(task, clock, value, 'produce_model_settlement')

    def produce_task_model_settlement_store(self, task: _Task, clock: _Input, value: _Output,
                                            packet: _Input) -> None:
        with self._lock:
            self._owned_input(packet)
            self._task_model_observation(task, clock, value, 'produce_model_settlement_store', packet.handle)

    def inspect_task_model_settlement_store(self, task: _Task, clock: _Input, value: _Output, *,
                                            readback: bool) -> None:
        self._task_model_observation(task, clock, value, 'inspect_model_settlement_store', int(readback))

    def finish_task_model_settlement_store(self, task: _Task, value: _Output, *, confirmed: bool) -> None:
        with self._lock:
            self._owned_task(task)
            self._owned_output(value, 'material')
            self._check('finish_model_settlement_store', self._call(
                'task', 'finish_model_settlement_store', task.handle, value.handle, int(confirmed)))

    def inspect_task_model_entry(self, task: _Task, clock: _Input, value: _Output, *,
                                 saved: bool) -> None:
        self._task_model_observation(task, clock, value, 'inspect_model_entry', int(saved))

    def _task_model_observation(self, task: _Task, clock: _Input, value: _Output,
                                      operation: str, *mode: int) -> None:
        with self._lock:
            self._owned_task(task)
            self._owned_input(clock)
            self._owned_output(value, 'material')
            self._check(operation, self._call(
                'task', operation, task.handle, clock.handle, value.handle, *mode))

    def finish_task_model_entry(self, task: _Task, value: _Output, *, confirmed: bool) -> None:
        with self._lock:
            self._owned_task(task)
            self._owned_output(value, 'material')
            self._check('finish_model_entry', self._call(
                'task', 'finish_model_entry', task.handle, value.handle, int(confirmed)))

    def drive_task(self, value: _Task, quantum: int) -> bool:
        step = self.drive_task_step(value, quantum)
        if step is _TaskDrive.PROGRESSED or step is _TaskDrive.COMPLETE:
            return step is _TaskDrive.COMPLETE
        step.refuse_unhandled_pause()

    def drive_task_step(self, value: _Task, quantum: int) -> _TaskDrive:
        """Advance the same Core-owned task; never choose its lifecycle phase."""
        if type(quantum) is not int or not 0 < quantum <= 2**31 - 1:
            raise ValueError('Invalid Local task quantum')
        with self._lock:
            self._owned_task(value)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            code = self._call('task', 'drive', value.handle, quantum)
            if type(code) is int and 0 <= code <= 4:
                return _TaskDrive(code)
            self._check('task_drive', code if type(code) is int and code < 0 else -33)
            raise AssertionError('Unreachable original task continuation')

    def _task_operation(self, value: _Task, operation: str, *arguments: int) -> None:
        with self._lock:
            self._owned_task(value)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check(operation, self._call('task', operation, value.handle, *arguments))

    def feed_task(self, value: _Task, quantum: int) -> bool:
        if type(quantum) is not int or not 0 < quantum <= 2**31 - 1:
            raise ValueError('Invalid Local task quantum')
        with self._lock:
            self._task_operation(value, 'feed', quantum)
            code = self._call('task', 'inputs_ready', value.handle)
            if code == -7:
                return False
            self._check('task_inputs_ready', code)
            return True

    def advance_task(self, value: _Task, quantum: int, *, finalization: bool = False) -> LocalTaskProgress:
        if (type(quantum) is not int or not 0 < quantum <= 2**31 - 1
                or type(finalization) is not bool):
            raise ValueError('Invalid Local task quantum')
        with self._lock:
            self._task_operation(value, 'advance_finalization' if finalization else 'advance', quantum)
            fields = [self._call('task', 'progress', value.handle, index) for index in range(4)]
            await_io = self._call('task', 'progress', value.handle, 8)
            if (fields[0] not in (0, 1) or fields[1] not in (0, 1) or min(fields[2:]) < 0
                    or await_io not in (0, 1) or await_io == 1 and (fields[0] or fields[1])):
                raise LocalCoreError('task_progress', -33)
            return LocalTaskProgress(fields[0] == 1, fields[1] == 1, fields[2], fields[3], await_io == 1)

    def prepare_task_finalization(self, value: _Task) -> None:
        self._task_operation(value, 'prepare_finalization')

    def complete_task(self, value: _Task) -> None:
        self._task_operation(value, 'complete')

    def close_task(self, value: _Task) -> bool:
        with self._lock:
            self._owned_task(value)
            code = self._call('task', 'close', value.handle)
            if code == -9:
                return False
            self._check('close_task', code)
            del self._task_loans[value.handle]
            return True

    def task_cleanup_continuation(self, value: _Task) -> int:
        """Observe only this original provider's bounded retirement cursor."""
        with self._lock:
            self._owned_task(value)
            cursor = self._call('task', 'progress', value.handle, 5)
            if type(cursor) is not int or not -1 <= cursor <= 2**63 - 1:
                raise LocalCoreError('task_cleanup_continuation', cursor if type(cursor) is int else -33)
            return cursor

    def reserve_native_command(self, attempt: _NativeAttempt, kind: int, account: _Input, *,
                               cleanup: Callable[[], bool]) -> _Output:
        """Borrow current authority and reserve one Core-issued command copy.

        A positive handle retains custody even when output reservation was
        refused. Producing a command is not physical dispatch or Run admission.
        """
        with self._lock:
            self._owned_input(account)
            self._owned_native(attempt)
            if (self._closing or
                    type(kind) is not int or kind not in (1, 2, 3)):
                raise ValueError('Invalid Local Native command projection')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 100_000
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit) + sys.getsizeof(
                                  _Output(self._identity, ticket, 0, limit, 'source')))
            handle = self._call('source', 'reserve_command', attempt.handle, kind,
                                account.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_native_command', handle)
            value = _Output(self._identity, ticket, handle, limit, 'source')
            self._loans[ticket] = value
            return value

    def _owned_result(self, value: _ResultExport) -> None:
        if (type(value) is not _ResultExport or value.owner is not self._identity
                or self._result_loans.get(value.handle) is not value):
            raise ValueError('Foreign or released Local Result export')

    def reserve_result_export(self, task: _Task, index: int) -> _ResultExport:
        with self._lock:
            self._owned_task(task)
            if self._closing or type(index) is not int or not 0 <= index <= 2**31 - 1:
                raise ValueError('Invalid Local Named Result selection')
            handle = self._call('result', 'reserve', task.handle, index)
            if handle <= 0:
                raise LocalCoreError('reserve_result', handle)
            result = _ResultExport(self._identity, handle)
            self._result_loans[handle] = result
            return result

    def reserve_result_from_compute(self, compute: _Compute | _PhysicalStart, index: int,
                                    current_configuration: int) -> _ResultExport:
        """Core maps original inventory ordinal to its completed producer."""
        with self._lock:
            from ._local_run import _PhysicalStart
            if type(compute) is not _PhysicalStart:
                self._owned_compute(compute)
            if (self._closing or type(index) is not int or not 0 <= index < 2**31
                    or type(current_configuration) is not int
                    or not 0 < current_configuration < 2**31):
                raise ValueError('Invalid original SDK Result selection')
            handle = self._call('result', 'reserve_from_compute', compute.handle, index,
                                current_configuration)
            if type(handle) is not int or not 0 < handle < 2**31:
                raise LocalCoreError('reserve_result_from_compute', handle if type(handle) is int else -33)
            result = _ResultExport(self._identity, handle)
            self._result_loans[handle] = result
            return result

    def advance_wait_result(self, result: _ResultExport, quantum: int) -> bool:
        if type(quantum) is not int or not 0 < quantum <= 256:
            raise ValueError('Invalid Local Result quantum')
        with self._lock:
            self._owned_result(result)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            code = self._call('result', 'advance_wait', result.handle, quantum)
            if type(code) is not int or code not in (0, 1):
                raise LocalCoreError('advance_wait_result', code if type(code) is int and code < 0 else -33)
            return code == 1

    def reserve_result_chunk(self, result: _ResultExport, *, cleanup: Callable[[], bool]) -> _Output:
        with self._lock:
            self._owned_result(result)
            if self._closing or not callable(cleanup):
                raise ValueError('Invalid Local Result chunk custody')
            ticket = self._next_ticket
            if ticket >= 2**31:
                raise RuntimeError('Local Core input identity exhausted')
            self._next_ticket += 1
            limit = 65_536
            self._inputs[ticket] = _PhysicalInput(b'', cleanup, lambda _: True)
            physical_bytes = (self._output_copy_bytes(limit)
                              + sys.getsizeof(_Output(self._identity, ticket, 0, limit, 'result')))
            handle = self._call('result', 'reserve_chunk', result.handle, ticket, physical_bytes)
            if handle <= 0:
                del self._inputs[ticket]
                raise LocalCoreError('reserve_result_chunk', handle)
            chunk = _Output(self._identity, ticket, handle, limit, 'result')
            self._loans[ticket] = chunk
            return chunk

    def produce_result_chunk(self, chunk: _Output) -> None:
        self._produce_output(chunk, 'result', 'produce_chunk')

    def read_result_chunk(self, chunk: _Output) -> tuple[bytes, bool]:
        with self._lock:
            wire = self._read_output(chunk, 'result', 'chunk_length')
            final = self._call('result', 'chunk_final', chunk.handle)
            if final not in (0, 1):
                raise LocalCoreError('result_chunk_final', final)
            return wire, final == 1

    def result_chunk_finished(self, chunk: _Output) -> bool:
        """Inspect only the original export finish marker, without copying rows."""
        with self._lock:
            self._owned_output(chunk, 'result')
            code = self._call('result', 'chunk_final', chunk.handle)
            if type(code) is not int or code not in (0, 1):
                raise LocalCoreError('result_chunk_final', code if type(code) is int else -33)
            return code == 1

    def close_result_chunk(self, chunk: _Output) -> bool:
        return self._close_output(chunk, 'result', 'close_chunk')

    def close_result_export(self, result: _ResultExport) -> bool:
        with self._lock:
            self._owned_result(result)
            code = self._call('result', 'close', result.handle)
            if code == -9:
                return False
            self._check('close_result', code)
            del self._result_loans[result.handle]
            return True

    def produce_material(self, value: _Output) -> None:
        self._produce_output(value, 'material', 'produce')

    def validate_submitted_run_rows(self, value: _Output, current: _Output) -> None:
        """Revalidate the same Core candidate inside the original Store frame.

        No Python count, row comparison or acceptance decision substitutes for
        the existing Core supplier. This is inspection, not a COMMIT ACK.
        """
        with self._lock:
            self._owned_output(value)
            self._host_current_ready(current)
            code = self._call('material', 'validate_submitted_rows', value.handle)
            callbacks = self._journal_callbacks(current.ticket)
            if callbacks is not None and callbacks.failure is not None:
                raise callbacks.failure
            self._check('validate_submitted_run_rows', code)
            self._host_current_ready(current)

    def read_submitted_run_rows(self, value: _Output, current: _Output) -> bytes:
        """Keep cached transport bytes subordinate to fresh current/Store checks."""
        with self._lock:
            self.validate_submitted_run_rows(value, current)
            raw = self._read_output(value, 'material', 'length')
            self._host_current_ready(current)
            return raw

    def inspect_submitted_run_definition_collision(self, value: _Output,
                                                    current: _Output) -> int:
        with self._lock:
            self._owned_output(value, 'material')
            self._host_current_ready(current)
            code = self._call('material', 'inspect_run_definition_collision',
                              value.handle, current.handle)
            callbacks = self._journal_callbacks(current.ticket)
            if callbacks is not None and callbacks.failure is not None:
                raise callbacks.failure
            if code not in (1, 2, 3):
                self._check('inspect_run_definition_collision', code if code < 0 else -31)
            self._host_current_ready(current)
            return code

    def _sdk_start_material_current(self, value: _Output, current: _Output, operation: str) -> None:
        self._owned_output(value)
        self._host_current_ready(current)
        self._owned_output(value)
        self._owned_output(current, 'current')
        code = self._call('material', operation, value.handle)
        callbacks = self._journal_callbacks(current.ticket)
        if callbacks is not None and callbacks.failure is not None:
            raise callbacks.failure
        self._check(operation, code)
        self._host_current_ready(current)
        self._owned_output(value)
        self._owned_output(current, 'current')

    def stage_sdk_start_step(self, value: _Output, current: _Output) -> tuple[_ByteWrite, int]:
        """Receive the Common proposal before the same Write lends its CAS."""
        with self._lock:
            self._host_current_ready(current)
            group, source_count = self._capture_journal_mutations(value, 'material', 'stage_sdk_start')
            self._host_current_ready(current)
            return group.writes[0], source_count

    def confirm_sdk_dispatch_step(self, value: _Output, current: _Output) -> None:
        """Read the dispatched predecessor for the original physical-start claim."""
        with self._lock:
            self._sdk_start_material_current(value, current, 'confirm_sdk_dispatch')

    def validate_sdk_publication_binding(self, value: _Output, current: _Output) -> None:
        """Recheck original Common candidate/current in the same Store frame."""
        with self._lock:
            self._sdk_start_material_current(value, current, 'validate_sdk_publication')

    def read_sdk_publication_binding(self, value: _Output, current: _Output) -> bytes:
        with self._lock:
            self._sdk_start_material_current(value, current, 'validate_sdk_publication')
            raw = self._read_output(value, 'material', 'length')
            self._host_current_ready(current)
            return raw

    def confirm_sdk_publication_binding(self, value: _Output, current: _Output) -> None:
        """Adopt actual saved binding, never a publication ACK or permission Bool."""
        with self._lock:
            self._sdk_start_material_current(value, current, 'confirm_sdk_publication')

    def retire_material_output(self, value: _Output) -> bool:
        """Release transport only; original Core proof/borrow/children survive."""
        with self._lock:
            self._owned_output(value)
            code = self._call('material', 'retire_output', value.handle)
            if code == -9:
                return False
            self._check('retire_material_output', code)
            return True

    def produce_native_command(self, value: _Output) -> None:
        self._produce_output(value, 'source', 'produce_command')

    def _produce_output(self, value: _Output, family: str, operation: str) -> None:
        with self._lock:
            self._owned_output(value, family)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check(operation, self._call(family, operation, value.handle))

    def read_material(self, value: _Output) -> bytes:
        return self._read_output(value, 'material', 'length')

    def read_native_command(self, value: _Output) -> bytes:
        return self._read_output(value, 'source', 'command_length')

    def _read_output(self, value: _Output, family: str, operation: str | None, *,
                     abi_family: str | None = None) -> bytes:
        """Copy exact Core bytes within the same pre-reserved physical loan."""
        with self._lock:
            self._owned_output(value, family)
            physical = self._inputs.get(value.ticket)
            if physical is None:
                raise RuntimeError('Local projection cleanup has completed')
            if physical.payload:
                return physical.payload
            length = (value.limit if operation is None else
                      self._call(abi_family if abi_family is not None else family, operation, value.handle))
            if operation is not None and not 0 <= length <= value.limit:
                raise LocalCoreError(operation, length)
            destination = bytearray(length)
            if getattr(self, '_ordinary_host', False):
                for start in range(0, length, 16384):
                    count = min(16384, length - start)
                    destination[start:start + count] = self._read_output_block(value, start, count)
            else:
                # The explicit raw diagnostic facade retains its scalar ABI.
                # An ordinary block refusal never selects this separate route.
                for start in range(0, length, 7):
                    count = min(7, length - start)
                    packed = self._call('buffer', 'read_packed', value.handle, start, count)
                    if not 0 <= packed < 1 << (8 * count):
                        raise LocalCoreError('projection_bytes', packed)
                    for offset in range(count):
                        destination[start + offset] = packed & 255
                        packed >>= 8
            physical.payload = bytes(destination)
            return physical.payload

    def close_material(self, value: _Output) -> bool:
        return self._close_output(value, 'material', 'close')

    def close_native_command(self, value: _Output) -> bool:
        return self._close_output(value, 'source', 'close_command')

    def _close_output(self, value: _Output, family: str, operation: str, *, abi_family: str | None = None) -> bool:
        with self._lock:
            self._owned_output(value, family)
            code = self._call(abi_family if abi_family is not None else family, operation, value.handle)
            if code == -9:
                return False
            self._check(operation, code)
            self._loans.pop(value.ticket)
            self._released.discard(value.ticket)
            return True

    def fill_input(self, value: _Input, start: int, count: int) -> None:
        with self._lock:
            self._owned_input(value)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            operation = 'fill_block' if getattr(self, '_ordinary_host', False) else 'fill'
            self._check('fill', self._call('buffer', operation, value.handle, start, count))

    def seal_input(self, value: _Input) -> None:
        with self._lock:
            self._owned_input(value)
            if self._closing:
                raise RuntimeError('Local Core is closing')
            self._check('seal', self._call('buffer', 'seal', value.handle))

    def close_input(self, value: _Input) -> bool:
        with self._lock:
            self._owned_input(value)
            code = self._call('buffer', 'close', value.handle)
            if code == -9:
                return False
            self._check('close', code)
            self._loans.pop(value.ticket)
            self._released.discard(value.ticket)
            return True

    def close(self) -> bool:
        with self._host_cleanup():
            return self._close_core()

    def _close_core(self) -> bool:
        """Keep the same instance on pending cleanup; do not cancel a Run."""
        with self._lock:
            if self._closed:
                return True
            self._closing = True
            if not self._retired:
                code = self._call('buffer', 'close_pool')
                if code == -9:
                    return False
                self._check('close_pool', code)
                self._retired = True
            # A trapped constructor can register a physical prefix before the
            # guest has registered a buffer or returned a loan. Pool ACK stops
            # guest borrowers; it does not acknowledge that prefix's cleanup.
            # Keep the SAME Store until every remaining original callback ACKs.
            while self._inputs:
                ticket = next(iter(self._inputs))
                self._invoking = True  # Physical cleanup cannot reenter Core.
                try:
                    complete = self._cleanup(ticket) == 0
                finally:
                    self._invoking = False
                if not complete:
                    return False
                if ticket in self._inputs:
                    # An interrupted callback return may already have recorded
                    # its physical ACK before removing this same input alias.
                    if ticket not in self._released:
                        return False
                    del self._inputs[ticket]
            self._dispose()
            return True

    def _dispose(self) -> None:
        if getattr(self, '_platform_vm_original', None) is not None:
            self._require_platform_vm_current()
        # Pinned Wasmtime Store owns an Engine clone and the live instance.
        # Keep the Store, and therefore the original Wasm Root, until every
        # other native handle has retired. A failed child/Engine cleanup must
        # not destroy that Root or drop its pending capacity first.
        image: _NativeImageHolding | None = getattr(self, '_physical_image', None)
        if image is not None:
            image.close()
            self._physical_image = None
        if any(getattr(self, name, None) is not None for name in
               ('_physical_vm_type', '_platform_vm_type', '_linker', '_module', '_engine', '_engine_configuration',
                '_pool_configuration', '_store')):
            with self._native_scope():
                for name in ('_physical_vm_type', '_platform_vm_type', '_linker', '_module', '_engine', '_engine_configuration'):
                    value = getattr(self, name, None)
                    if value is not None:
                        value.close()
                        setattr(self, name, None)
                if getattr(self, '_pool_configuration', None) is not None:
                    self._pool_ffi.wasmtime_pooling_allocation_config_delete(self._pool_configuration)
                    self._pool_configuration = None
                if getattr(self, '_store', None) is not None:
                    self._store.close()
                    self._store = None
                    # This VM reservation no longer exists after Store success,
                    # even when the original outer holding still needs unmap.
                    self._physical_vm_span = None
                    self._instance = None
                    self._platform_vm_original = None
        holding: _NativeHoldingLease | None = getattr(self, '_physical_holding', None)
        if holding is not None:
            # Store success retires the executable Wasm Root. A final native
            # unmap failure retains only this same Core identity and original
            # holding for physical retirement retry; never reopen that Root or
            # repeat already retired Store/native handles.
            holding.close()
            self._physical_holding = None
        observation = getattr(self, '_physical_vm_observation', None)
        if observation is not None:
            observation._retire_metadata(self)
            self._physical_vm_observation = None
        child_control = getattr(self, '_physical_child_control', None)
        if child_control is not None:
            child_control._retire_metadata(self)
            self._physical_child_control = None
        self._closed = True
        self._physical_vm_span = None
        self._inputs.clear()
        self._loans.clear()
        self._released.clear()
        self._native_observers.clear()
        self._native_loans.clear()
        self._compute_loans.clear()
        self._task_loans.clear()
        self._result_loans.clear()
