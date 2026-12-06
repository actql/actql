# Native preRoot allocation preparation

This directory is a **source candidate, not an adopted installed runtime**,
excluded from the runtime wheel. It changes no installed loader, public API, capacity profile,
fuel, buffer limit, Core ABI or currently selected Wasmtime library. It does not
provide the complete preRoot supplier. Do not enable or build the proposed
Wasmtime patch as an installed runtime recipe yet.

[Derived same-provider read allocation](SCOPED_READ.md) records the separate
copy-only source closure and its source-qualified nine-case C conformance. It
does not select a normal profile, filesystem funding pair or installed runtime.

## Actual holding and allocation seam

`owned_capacity.c` proposes one Darwin arm64 anonymous mapping acquired before
image capture. The mapping includes its control records and all child extents;
it never calls malloc or creates another mapping for child allocations. Extents
are page-rounded slices of that original mapping. This is actual owned virtual
memory capacity, not a claim about universal RSS, physical RAM commitment or
immediate garbage collection. The capacity argument remains unadopted.

The private caller must hold a nominal, non-copied native handle. Generation and
recipe bytes are supplied only by the trusted installed configuration. They are
not user claims or authorization evidence. Transfer succeeds once for the same
generation and recipe. Native call scopes reject nested entry from another
lease. Closing waits for scopes to leave and children to retire; a failed
mprotect or munmap retains the same pointer and mapping. Close takes an owning
pointer slot and clears it only after success. Arbitrary stale raw pointers are
not accepted public inputs, and are not made safe by the C interface.

The physical allocator records extents to manage its memory. They do not issue
capacity permissions, Account decisions, Run transitions or cleanup completion
for the common Owners. The original LocalCore remains responsible for native
handle order and Store-last cleanup. Engine wrapper release is not proof that a
Store's Engine clone has been destroyed. The outer lease must remain held until
all native handles and their retained children have actually retired.

The private physical observation ports report the full original mapped byte
capacity and whether a span lies within one live child extent. Span observation
requires the same current/transferred lease and refuses closing, retired,
foreign and adjacent-but-separate extents. Neither observation identifies a
Guest VM, issues capacity, adopts a profile or proves outside Python/SQLite
funding. A later caller must obtain the actual original VM reservation span
from the same verified native instance before using membership for projection.
Do not subtract a guessed VM span from the mapped total or double-charge a
proved VM suballocation. Child retirement does not shrink the original mapping.

fixtures/span.c prepares21 independent native cases, including retained full
capacity through child retirement/pending close. It is not compiled or executed
by the source checks. No actual native case is inferred from its source count,
Python status doubles, patch applicability or the earlier Wasm artifacts.

## Original initialized domain borrow

The private physical worker bootstrap may map the original Core-issued writer
window and borrow its already initialized interior allocator. It must first
validate the original child/ticket with the existing backed-delegation
Owner and fund independent process, FD and control overhead. FD, generation,
recipe and payload DATA do not perform that validation or issue a grant.

`borrow_extent_domain` retains the existing relative allocator records and
payload bytes. It creates no mapping, resets no header and reserves no capacity.
A creator-process alias, copied view, untransferred/closing domain, active scope,
foreign layout or second process borrow is refused. The original process PID
is only a physical exclusion check, not durable worker identity or authority.
Parent allocator entry/mutation and domain close are refused while that borrow
is outstanding; they do not take a possibly abandoned child's allocator lock.

`return_extent_domain_borrow` requires the child scopes and original allocations
to retire. Failure retains the same slot and view. Success leaves closing and
one-shot consumption sticky, and releases the physical exclusion only after
unlocking. It does not unmap the child view, close an FD, observe process stop,
settle Common usage or acknowledge a Provider/Store/Run outcome. The original
Owner still requires independently confirmed stop and mapping/FD retirement
before parent settlement. Child death or a lost response retains uncertainty;
this physical slice adds no dead-child recovery or credit reset port.

The sixteen parent/child counterexamples in `fixtures/domain_borrow.c` use a
single 64-page temporary FD and a fork solely as a physical diagnostic launcher.
The child drops its inherited parent mappings, maps only the issued window,
and uses the same provider. This is not the installed worker startup, complete
pre-spawn funding, Wasmtime execution or wheel/product acceptance.

## Child physical borrow record

`owned_domain_borrow` is included once in the same provider. A trusted child
bootstrap supplies zero-initialized, stable, aligned caller-owned control
storage and its independently owned inherited FD, after original Core and
durable launch validation. Fixed material DATA alone is not that validation.
The record retains any partial map and original borrowed domain before a
failure, and refuses copying, reinitialization and cross-process use. It creates
no Ledger, allocator, additional capacity claim or FD.

Close first returns the original domain borrow, then unmaps the same view. A
failed second stage retains the record and skips the completed first stage on
retry. Active scopes may still leave after closing. Successful close does not
close the FD or supply confirmed stop, Common settlement or Run/Store ACK.
The private Python carrier retains its buffer, selected component, descriptor
and partial result; lost returns are sticky Unknown, never an implicit retry.
Its bounded control-copy storage does not adopt ordinary startup funding.

`fixtures/domain_record.c` supplies eight independent syscall-fault/record
cases. Its PID observations are explicit scalar counters; munmap failure is
injected. Different-process validation belongs to the separately qualified
real FD/DLL consumer. Neither fixture is installed worker or VM acceptance.

A child borrow can move once into the existing `_NativeHoldingLease`, preserving
that same record, provider and persistent pointer slot. Native checks the local
one-shot holding transfer against the already transferred parent domain; it
never resets the shared header or reserves another capacity. The moved borrow
cannot independently close or provide another holding. Final close clears its
holding slot only after domain-return and view-unmap succeed. An unmap failure
after domain return retains the original slot and skips that completed stage
on retry. The existing LocalCore cleanup keeps Store last and retries only the
same retained holding after Store success. This connection does not instantiate
Wasmtime, supply a numeric profile or enable ordinary unfunded startup.


## Explicit single-provider bootstrap imports

`ACTQL_BOOTSTRAP_IMPORT_PROVIDER` selects a consumer-only compilation of the
existing Native bootstrap stub. It requires the selected scoped header and
rejects an embedded provider-source define. It includes no `owned_capacity.c`
or `owned_image.c`. The existing physical provider supplies the opaque control
and rounding observations, original domain transfer, current context and
original view/child comparisons. Native Host, Common Ledger, loan and cleanup
contracts are unchanged. The live channel still verifies its original local
records, FD identities, extent and actual child; the C observations grant no
capacity, process authority or credit. No private allocator/context layout is
copied into the consumer.

`actql_bootstrap_control_scope_clear()` returns1 only when the **same provider**
confirms raw read pointer/depth and owned pointer/depth are all clear. It checks
the existing read-index process fence; foreign/unknown observations return0.
NULL from the valid-current-pointer getter alone is insufficient. One successful
nested leave is neither this whole-frame observation nor physical retirement.
This read-only fact is not Host/Account permission, stop, COMMIT or cleanup ACK.

The derived source closure records these extra APIs independently. Existing
installed toolchain and retained DLLs are never overwritten. Numerical profile
and ordinary startup remain unadopted. The imported C fixture retains64-page
Host/48-page domain and escaped alias cleanup; the existing domain-borrow
fixture preserves its original16 assertions and adds3 opaque parent/child
checks under the same64/24/16-page physical limits. Actual execution, linkage
origin and object/source qualifications must be recorded separately from this
source recipe.

The imported fixture is linked against exactly that selected provider DLL.
Its consumer object must define no `actql_native_owned_*` or
`actql_read_context_*` symbols; the ordinary linker must resolve those imports
from the same DLL. The scoped header precedes the pinned supplemental header.
No dynamic lookup, weak-provider fallback or second provider implementation is
allowed. The fixture exercises nested raw-frame observations, foreign process
refusal, original domain transfer and two escaped managed aliases before
child-first retirement. It must enter the original parent scope before lending
its extent; a scalar-only descriptor cannot replace that existing precondition.

This finite imported-consumer check does not call the generated control
initializer or instantiate an Engine, VM or worker. The selected library's
existing load-time runtime constructor remains part of the independent startup
responsibility described above. Actual source/DLL/consumer identities and raw
results are separate evidence; neither this recipe nor a successful physical
fixture supplies an ordinary installed funding profile.

## Pre-bootstrap thread scope

`owned_thread.h` is a private physical adapter in this same C provider. Before
`pthread_create`, it retains an original lease scope and binds an address-bound
one-shot controller in an existing live allocation of that lease. Its C
trampoline binds the existing provider TLS before invoking the callback. A Rust
caller must enter its Rust bootstrap through this trampoline: binding inside an
ordinary `std::thread` closure is too late for Rust spawn hooks and TLS setup.
No unbound-thread allocator fallback or second provider is supplied.

The caller owns the controller, callback and data aliases until confirmed join;
it must exclude their retirement or mutation during start, execution and join.
These ports do not fund OS thread creation, stack, pthread internals or unrelated
VM/control allocations. A known create refusal retains a nonreusable record and
releases only the confirmed-not-started scope pin. A lost create response must
retain that original record and pin; it does not permit another launch.

The provider uses one private pthread key aliasing the same controller scope,
not a new holding or thread registry. Its destructor reinstalls the same alias
on every Darwin destructor pass; a plain C thread-local variable can be retired
before later pthread destructors. Key creation is one-shot, and attachment
failure forbids the callback while retaining created-child join custody. The
provider/key remain in process/runtime custody; Engine close does not delete
this key. Failed restoration traps without a fallback or an inferred ACK.

The baseline child scope cannot be consumed by callback `leave` and remains
bound through pthread thread-specific destructors. Only confirmed no-start or successful original
`pthread_join` releases its pin. A failed/lost join keeps the original pin and
one-shot join attempt, with no blind retry or inferred stop. Confirmed join does
not retire the controller allocation, acknowledge other resources, or finish a
Run. Copied, foreign, retired and fork-inherited controllers are rejected.

This is a source-level seam for the selected backend. `fixtures/thread.c`
executes the matching C provider without Rust, Engine or VM. Actual Rust thread
origins, process-global Mach handler/port lifetime and runtime integration remain
separate obligations. Process-global handlers belong to existing process/runtime
custody and cannot be acknowledged by ordinary Engine close. New linked library
bytes require new source/recipe/current/provider provenance. The earlier compiler
abort and its unconfirmed original holding ACK remain unchanged; neither this
adapter nor a successful compile adopts normal capacity or physical acceptance.

The destructor binding relies on the selected Darwin thread contract, not an
assumed destructor order. Apple's [pthread TSD cleanup implementation](https://github.com/apple-oss-distributions/libpthread/blob/main/src/pthread_tsd.c)
clears a key before invoking its destructor, even when that destructor is NULL.
The private key therefore reinstalls its original alias on each pass rather than
relying on a NULL destructor or C thread-local storage surviving all other TLS
cleanup. Matching-target conformance includes allocation in a real pthread
key destructor; it does not establish every upstream Rust thread origin.

`owned_handler_thread.rs` binds the existing C trampoline before invoking the
Rust handler in the retained Native process-region fixture.

The small Rust/C fixture deliberately retains its positive final holding-close
assertion. Its caught-panic path initializes Rust's process-static backtrace
mutex through the original allocator; native join does not free that static
allocation. A failed final close stays failed with the original responsibility.
No panic-hook suppression, capacity increase or force-free substitutes for
confirmed process/runtime stop and original backing return.
