# Python Local in-process Host boundary

The Local adapter invokes MoonBit directly through Wasmtime. Node is a build
tool, not a runtime dependency or a transport fallback. The public Client wire,
remote-site protocol and in-process ABI are distinct contracts.

## Transfer custody

`client_host_buffers` composes the existing physical resource Ledger's shared
capacity, allocations and borrows. A pool reserves its allowance once. A transfer
charges both mutable staging and immutable wire payload capacity, including the
overlap during sealing, plus the physical adapter's copy allowance. All live
transfers share that allowance; byte equality does not merge allocations.
Reservation issues custody before allocating the large staging array. The
first admitted fill allocates storage under that existing reservation, so a
trap during transfer still leaves the caller's exact handle available.

The source decoder preserves raw JSON strings and keys, including Unicode and
NULL. It distinguishes parsing limits from malformed input. Sealing a transfer
does not check a Program or admit a Run.

Store observation retains exact raw rows in unsealed input loans. A stored CID
reference is raw address text, not a JSON document. These loans expose no parsed
source-node capability. The separately bounded closed observation envelope quotes
those unchanged bytes and is sealed before the existing Core checks its scope,
references and complete stored chain. Both raw rows and the envelope use in-order
fills of at most 16 KiB. Failed transfer keeps the original loans and workspace;
closing them neither repeats the Store read nor acknowledges a durable commit.

An allocation is retired before cleanup. Readers must acknowledge physical stop
before their exact borrow is returned. Failed stop or cleanup retains the same
handle and allocation for retry. The pool's reservation is settled only after all
allocations are released. Closing a pool blocks further admission immediately.

## Public Local Check reporting

The source-free Python Local installation selects the pinned Common numeric
reduction profile for Check and submitted preparation. Its existing Wasm
runtime executes the same numeric reductions as the other installed Local
Hosts. Other profile and Source requirements remain at their original
admission boundaries.

The ordinary Local transport routes `Client.check` to the existing Common
authoring checker. It does not infer a public verdict from preparation counts,
exceptions, a Run admission or physical execution. A Check never reserves a
Submission, runs a Task, reads Source rows or starts Compute, Model or Effect.

The private scalar ABI 77 `actql_check_*` child retains the original installed Environment,
current Host configuration and captured request loan before entering the
checker. Metadata and report production are one-shot calls with independent
output custody. Both recheck the same physical Host before and after Common;
the Python copy remains inside that original entered observation. Parent
configuration and Environment close refuse while any such child is retained.
Partial production and failed output/input return retain their exact handles
for explicit child-first cleanup, including after an interrupted invocation.

The trusted Python reporting adapter issues keyed, role-separated revisions of
exact received bytes and a keyed context reference. The context binds the
actual compiler, both generated reporting schema identities, audience,
connection, requested scope, admitted public policy/profile selections and
visible aliases. The Common metadata projection omits the private Environment
CID and hidden Source inventory. A missing Source publication supplier exposes
no aliases and provides no complete-namespace proof; protected resolution stays
unresolved rather than becoming proof of absence. None of these reporting
references grants permission or authorizes a later Run.

The existing SDK validates the returned schema and binds diagnostic locations
to the captured input. The Local bridge additionally checks context, scope,
document roles, revisions and byte lengths against that invocation. Completed
reports are bound by that metadata; failed and unavailable outcomes also retain
the original attempt correlation. Response transport has a separately bounded
Check allowance while preserving the smaller existing metadata-response limit.
It does not turn a report into a reusable checked Program or bypass ordinary
submission checking and current authorization.

When an in-process Local submission loses its response or refuses its response
wire, the SDK's existing Unknown carrier retains the same underlying Local
failure for diagnosis. That reference supplies no retry or nonexecution proof.
Remote transport diagnostics remain private, and cancellation retains its
original carrier rather than becoming Unknown.

## Durable SDK Run observations

Fresh Local acceptance issues the existing observation counter/key marker in the
same submitted ready row as its original Run admission. The accepted Run/control
revision remains separate. Historical marker absence remains unavailable; it is
never interpreted as a new zero counter during lookup or restoration.

The same Common saved-state Owner also admits unpublished metadata. Its private
envelope retains `manifest: null` instead of fabricating a successful Manifest;
the existing succeeded envelope and all its bytes remain unchanged. The closed
RunState still carries its real observation revision, original Run identity and
bounded unavailable/not-published Result entries. A Manifest getter therefore
returns an optional original, and Native Result/availability consumers require
the actual Manifest before reading Store-backed Result material.

Unpublished metadata uses the same original-row CAS, exact successor readback,
clock-independent observation key and terminal-outcome immutability. These
constructors validate DATA; they do not establish cancellation, physical stop or
cleanup. A live caller must obtain those observations from its same managed
execution and physical Owners before selecting a terminal state. Restoring the
saved metadata neither reconstructs executable work nor issues a replacement Run.

The Wasm SDK observation port uses the original complete stored publication,
current Run-read authority and current Sealed payload/reader bindings. The
retention Owner independently selects availability. These observations create no
Result-read grant or delivery attempt. The lower publication observation port
continues to report unknown availability when those independent facts are absent.

The existing RunState observation Owner derives the semantic key and bounded
revision from the same retained submitted row. A changed fact proposes one
metadata CAS; a clock-only reobservation reuses the exact saved original. The
physical Host validates the prior row inside the fenced transaction and rereads
the exact committed successor before exposing public wire. A lost response keeps
the same input/output for lookup and cleanup; it never repeats that write or
dispatches the Run. Parent close remains BUSY during an active state callback.
Saved-row confirmation, the final original Run guard and response transfer share
the same entered physical journal snapshot. Leaving that snapshot does not make
its normal current guard usable later; a refused guard retains the same output
and cleanup duty without exposing the candidate response.

The SDK observation has separate preparation, prior-row validation and saved-row
confirmation entrances. The measured live route prepares one update on its
original Core holder. The same Root Ledger funds construction and then retains
the prior and replacement row bytes, state text and original update controls.
After the snapshot and constructor workspace have returned, the holder reduces
its reservation to that retained backing. Retaining a row unchanged shares its
original byte storage. The measured route reserves a separate body output for the
actual escaped extent and funds writer and decoding workspace independently of
transfer and physical copies.
The body stops before its preparation and input. A refused reservation retains
the same prepared update for cleanup. The validation and confirmation entrances
continue to inspect that original update. Generated declarations, the exact
compiled module and the SDK-bound artifact digest identify the private cohort.
Client wire and journal formats retain their existing 0.1 contracts.

### Installed Mock Project Check

The Check child uses the original Project declaration, installed checker and
current Account. Common derives visible Source aliases and checked Mappings
from that Project. Connecting and checking use the admitted configuration while the mutable
record-file seed remains closed. The Effect and Source owners admit their
respective operations separately.

#### Retained Mock preparation and first Run

The Request borrows the exact preparing Submission row, checked environment
and original Project. Common checks the preparing generation and body again
inside the writer snapshot before first Run admission. The clock,
Submission, Run and reference locator share the admission transaction. The
selected input may add a named index or task material to that transaction. A
returned ready row is observed separately under the same adopted Store.
Reusing a name must observe the original intent and Run or refuse before
issuing another one.

#### Ordinary indexed admission and retained Run reads

The ordinary Preparing transaction updates the original issuance, writes
the exact Submission, and updates the retained usage row. Issuance and
usage share a generation and count. The Store checks both originals on
retained open before acquiring writable SQLite access. A missing or
incompatible original refuses without rebuilding it from history.

The Ready transaction checks the exact Preparing generation and the
target Run, then writes the original Run, ready Submission, locator and
any selected Task material as one atomic group. SQLite enforces Run
Definition uniqueness during insertion. Only an actual Definition
constraint followed by confirmed rollback allows a new indexed owner
read. Core checks that owner's Run identity against the retained
candidate. An unresolved write or owner read keeps the original for
read-only reconciliation.

Ordinary retained Run observations read the selected Submission, Run,
Task material and locator under the current adopted Store. The checked Run
selects any required cancellation witness. Explicit journal audit remains
a separate operation. The ordinary physical copy, live resource and
durable reservation bounds have independent units. A retained database
quota applies when the installation explicitly selects one.

#### Checked Mock File targets

Each checked target binds its original installed resource, Mapping and
ordered member. The File update receives the checked operation and exact
locked predecessor. Common admits the document and projects the checked row
change. The Python file owner retains the original parent and lock, applies
one replacement and returns the successor generation and byte identity after
physical confirmation. Missing confirmation preserves the entered operation
for read-only reconciliation.

#### Mock Effect start and Source capture

The physical-start child joins the confirmed Run claim and ready Submission
under the original Read before adopting the funded Plan. Each selected
Source occurrence has its own bounded capture and transfer. Sealing binds
those occurrences to the same checked Compute. Stop and close return the
original task and Source children before retiring their parents.

#### Bounded Mock Compute and Review

Common advances the original Compute and dependency issuance in bounded
steps under current authority. The Result dependency uses the logical
preimage of the completed export. Its receipt bounds snapshot construction
and keeps the original relation and dependency identities live. Target
observation uses that same Compute and the already admitted Project File.
Each member preserves its checked Mapping, row selector, expected predecessor
and checked changes. Preview emission preserves their checked order and
measures its retained output and scratch separately.

The public Review is the Common projection of the admitted Preview,
original Checkpoint scope and claims. Its semantic CID is independent of the
private Preview CID and the full Review wire digest. The adopted Store holds
the public Review and the private continuation under separate roles. The
waiting row is visible after the five encrypted holdings have been
acknowledged and the waiting transaction has been observed.

#### Saved Review, approval and File application

The Saved Review reader joins the same Checkpoint and exact public Review
holding on the original adopted Store. Resolution rechecks the original Run,
Checkpoint, scope, current role and held evidence before admitting the
signed answer. The selected reviewer and Host attestation keys have distinct
roles. The Host private key is borrowed after the exact finite use is
confirmed. File application requires an approved answer under those roles.

Approval records a durable resume claim. Each row requires confirmed
Dispatching before physical replacement, then the exact saved response and
an Applied transition. Subsequent rows depend on the acknowledged
predecessor. Publication binds the final Effect evidence and the named
Results before terminal observation. Saved Result readers reobserve these
originals and the declared field order from the committed Store and sealed
payload.

### Portable Model physical custody

Both Python client facades select an installed Local Model deployment through
`connect(mode="local", model_deployment=...)`. The Local Host binds that
selection to the admitted Project and its installed runtime.

The current installed Source declaration, Model selection and checked
request jointly authorize the original Task attempt. The selected Project
Source streams through its checked extent and returns its own file
custody. A Model call claim and Call Entry precede the physical request.
The HTTPX worker owns the original protected credential, selected trust,
response transfer and physical stop. The first local TLS application write
uses the same entered attempt and current proof. Core owns response meaning
and the Raw and settlement identities. Confirmed persistence and physical
retirement precede terminal projection. A subsequent Saved read uses the
adopted Store for the completed Result.

### Preserving a retained rollback journal

The Local state directory lease stays held while the exact database and
rollback journal are inspected. The bounded copy checks the same physical
generation before and after raw reads. Format admission uses the private
snapshot before the original is opened for writable SQLite recovery. The
same retained Local directory and file generation must still be current at
handoff. A foreign or replaced pair refuses before changing the original.
The directory lease coordinates supported Local openers. Separate direct
SQLite connections participate in SQLite file locks only.

## Instance-private Wasm facade

The physical adapter installs one fresh positive instance nonce. It supplies
positive physical input identifiers that cannot be reused while live. Core
issues monotonically increasing handles from a shared sequence for input and
reader kinds. Handles are never serialized Client references, durable operation
identities or execution authority. The adapter must keep handles private to the
owning instance; neither a handle nor a nonce is an authorization token.

The Python physical bridge checks the installed artifact digest, scalar ABI
version, exact callback signatures, required exports and linear-memory maximum
before opening the instance. `actql_host_abi_version` is declared by `src/client_host_wasm/version.mbt`;
`scripts/generate-local-wasm-abi.py --check` verifies the generated wrapper
declaration. This private ABI version is independent of Client wire and package release versions. Optional
Wasmtime import is deferred until physical Local construction. Remote import
does not load Wasmtime or DuckDB.

The transfer allowance must fit a positive signed 64-bit ABI value; instruction
fuel must fit a positive unsigned 64-bit Wasmtime value. Reject out-of-range
Python integers before loading the engine. Foreign conversion must not wrap a
configured capacity or fuel budget into a different value.

Calls into an instance are serialized. Physical callbacks cannot reenter it.
Input loans belong to their exact bridge object; copying a loan or using it in
another instance cannot acquire custody. Python retains immutable bytes and
measures their copy allowance before transfer. Only an explicit physical
callback returning true acknowledges stop or cleanup; exceptions retain pending
custody. Failed close keeps the same instance and its reservations for retry.
The bridge retains a successful physical cleanup fact until Core acknowledges
retirement. A trap between physical completion and its acknowledgement cannot
repeat cleanup. Acknowledged input close discards its private loan and completion
record; repeated transfers do not accumulate released descriptors.
Closing this Host bridge is separate from closing a Client connection and
cannot decide Run cancellation.

### Child-process lifetime of native allocations

A joined native thread has stopped using its thread-local payload; it has not
retired its process. Rust and platform runtimes may retain process-static
allocations after every handler thread has joined. Such an allocation remains
in its original physical holding. Allocation-level `try_close` and domain
borrow return continue to refuse while it remains live. Engine close, thread
join, a cancellation request and observation of an absent PID cannot turn that
retained responsibility into a released holding.

An exclusively owned child region has a distinct physical retirement boundary.
Before child startup, the existing process Owner retains the original child,
channel, region, lease and backing correspondence. Its scoped stop observation
must confirm that the original execution and IPC users have stopped. The
original mapping and descriptor cleanup must then actually complete before
that region's borrower can be discharged. This does not individually free a
process-static allocation, reset its allocator header, make unused quota
available, or authorize another child to adopt the region.

Failed or uncertain stop, unmap, descriptor close or acknowledgment retains the
same original responsibility and partial-cleanup carrier. A completed physical
cleanup step is retained and is not blindly repeated after a later failure.
Foreign child, region or lease observations cannot retire the original region.
The process Owner's stop pin remains held through physical cleanup; an exit
code or PID alone is not a substitute for that original scoped observation.

Ending a parent transport borrow is a separate, earlier restriction. The same
channel first prevents new I/O and physical-current observations and restricts
its Common child frame. Its serialized physical caller must finish actual
in-flight uses before returning the original endpoint borrow to the FD Owner.
Metadata, original frame, Unknown outcomes and backing custody remain retained.
The FD Owner may then confirm its own child stop and descriptor closes. Neither
the restriction nor borrow return acknowledges that stop, metadata retirement,
mapping cleanup, final quota settlement, or the Run's business outcome.

The same process/channel association admits only the original scoped Holder's
opaque endpoint borrow and the channel's original Common frame. Descriptor
numbers are checked only for physical correspondence after that nominal check.
The association excludes a parent Root/Reader context in the child's domain.
Generic domain-current access remains refused; only the associated channel
reuses its same Common projection under the original process/borrow checks.
The child identity comes from that Holder, not a supplied PID.

After confirmed process/IPC stop, the original region/FD and stop-pin closes
are remembered independently of Common reporting, reservation and metadata
retirement. A later reporting or cleanup refusal retains the same carrier and
its exact child issue, including Unknown. Retrying that cleanup does not repeat
unmap or pin close. Parent registrations and reverse references are removed
only after their corresponding retirement acknowledgments; this connection
does not recreate a child Ledger or refund uncertain parent quota.

Physical region retirement is separate from conservative quota reconciliation,
Common borrow settlement and the Run's remote or business outcome. It does not
prove that an external operation was never sent, acknowledge a commit, permit
automatic resend, or supply missing ordinary runtime funding.

The private payload-request projection borrows one original completed Result
publication and its exact physical input. The input contains only the Store
authority CID, material generation CID and payload byte ceiling. The existing
Core payload Owner derives the schema, order, logical Result, exact byte count,
row count and original publication attempt. This projection does not write a
payload, install a Store, authorize a publisher or acknowledge durable commit.
Current Run and Source authorization is checked before each production call,
including reuse of a completed projection. Its output is bounded to 65,536
bytes; cleanup failure retains the same child, parent pin and input borrow.
The parent refuses close until that child is released. Retiring the earlier
preflight transport output preserves the original semantic preflight used here.

All exports use scalar arguments. Input chunks are ordered, at most 16,384 bytes,
and admitted before the physical callback runs. Input imports are
`actql_host.input_byte`, `input_cleanup` and `reader_stop`. Native physical facts
use distinct `native_settled`, `native_stopped` and `native_cleaned` imports.
Only exact boolean true is acknowledged; unknown handles, exceptions and truthy
values remain pending. Stop or cleanup does not imply a committed read view,
and a committed view does not imply stop or cleanup. Bytes must be in
0..255. Cleanup and stop return zero only when the corresponding physical fact
has completed; nonzero retains custody. Adapters must convert physical failures
to pending results rather than destroy the instance holding cleanup obligations.

The `actql_buffer_*` exports return zero for completed actions, positive handles
for reservations and borrows, or these negative outcomes:

| Code | Meaning |
| --- | --- |
| -1 | Foreign instance |
| -2 | Missing, stale or wrong-kind handle |
| -3 | Invalid configuration |
| -4 | Capacity refusal |
| -5 | Closed or unavailable transferred bytes |
| -6 | Invalid chunk position |
| -7 | Incomplete transfer |
| -8 | Malformed JSON input |
| -9 | Physical stop or cleanup pending |
| -10 | Other typed Ledger refusal |
| -11 | Input, node or depth parsing budget exhausted |
| -12 | Invalid physical byte |

Usage exports return signed 64-bit byte counts, or -1 for a foreign instance.
The module's linear memory has a 16 MiB maximum. This bound and the transfer
pool's payload allowance are separate limits. Transfer accounting alone does
not account for parsed object metadata, the complete Wasm heap, Python retained
objects, DuckDB workspace or aggregate Local execution. A product Host must
reserve and account for those resources using their existing Owners before
claiming an aggregate execution bound.

`open_pool_on_ledger` composes the existing transfer pool with an installed
Host root Ledger. Its shared reservation competes with the same root's
workspace and other pools before transfer allocation. Closing the pool settles
only that pool's lease; it cannot return another workspace reservation or hide
another pool's cleanup. Failed cleanup retains the same root reservation and
allocation, including when independently valid concurrent pools exhaust the
aggregate allowance. Standalone `open_pool` uses the same implementation with
its own bounded Ledger. This composition hook does not establish that all
product components are already connected to the root.

`reserve_workspace` reserves the configured physical allowance on that same
existing Ledger before physical allocation. `close_workspace` marks cleanup
pending, then waits separately for physical stop and physical cleanup. It
retains the same loan/reservation on either failure and remembers successful
observations, so settlement retry does not repeat physical cleanup. Logical
Compute completion, cancellation requests and transfer-pool closure cannot
return this allowance. The trusted physical adapter must supply observations
of the exact reserved workspace; this binding does not authorize I/O or imply
that the product's complete runtime footprint has been accounted for.

## Validated commit material view

`PublicationCommitPreparation.finish_view()` retains the original complete
validated chain under the existing preparation. It exposes one immutable
contract at a time, in fixed root order followed by the six original inventories.
The view does not copy or re-admit contracts, create an index, authorize a
publisher, install Store data, or acknowledge durability. The existing `finish()`
continues to return only validation completion and releases its inputs.

The active view reserves one descriptor within the original workspace ceiling.
Count and ordinal selection inspect a fixed number of inventory boundaries;
they do not scan inventories or contract bytes. Validation still advances through
the existing bounded cursor and retains its quantum-independent logical work.
Borrowed arrays must remain unchanged until the original view is released.

Cancellation immediately refuses further view reads while retaining the same
original inputs and descriptor. Physical output use and input borrows must stop
and cleanup must succeed before the private Host calls `release_view()`.
Cleanup failure retains that same view for explicit retry. Owner identity and
the exact nominal view are checked; foreign or copied views cannot read or
release originals. Successful release removes the input references and owner
back-reference, retaining only the retired nominal token for idempotent cleanup.
A later read, new finish, or cursor advance remains refused.

The private Wasm publication parent retains this view after its existing commit
finish operation. Candidate transport reads the original request, attempt and
nominal index from that completed cursor, after the existing current Run/Source
check. Parent close first waits for its output children, then follows the
original commit-input stop, parent-output cleanup and Source/input stop order.
Only successful completion of those steps releases the view. A failed step
keeps the same parent, input custody and cancelled view for explicit cleanup
retry. No new export, scalar ABI version or Client wire field is introduced by
this custody connection; it is not a complete material transport or Store ACK.

Private commit-material selector 4 and Result-schema selector 2 project the
original 71-byte CID, a colon, and the exact decimal UTF-8 byte count of the
immutable canonical wire. Core checks the original account, view and ordinal
or completed Result receipt before measuring under the existing one-MiB
bound. The Host uses these descriptors to reserve each body before Core
rechecks and produces it. The public-index write reserves the fixed 64-byte
key and 71-byte CID. Address and body keep separate copy allowances through
the synchronous Store consumer. These selectors change no export signature,
Store transaction authority or Client wire.

## Physical DuckDB boundary

The private Python adapter loads an explicitly installed standalone DuckDB C
library with a verified digest and selected version. It neither discovers a
Node package at runtime nor falls back to the Python extension's unbounded
row-fetch APIs. The existing native adapter's C layouts and scalar row/field
codec are shared boundary references. Canonical environment settings are
generated from `adapters/connectors/duckdb/environment-contract.json`.

The selected physical C API and by-value layouts are generated from the
vendored DuckDB header by `scripts/generate-local-duckdb-binding.py`.
`scripts/local-duckdb-c-api.json` selects existing operation names and the
existing library-version string copy; it declares no query capability or new
library compatibility. Other returned text pointers remain borrowed and
length-aware. Generated field names follow the C header, while the independent
pre-generation vector fixes scalar widths, order, alignment and nested layout.
Actual C layout checks and selected-library executions qualify that header,
Python wrapper and library together. The C header version, selected dynamic
library version, private Local ABI and Client wire version remain independent.

Before opening a database, the product Host must reserve the native workspace
through the existing Core resource Owner. The adapter applies a memory limit,
one worker, disabled external access and extension loading, and no temporary
spill. These physical settings alone are not an aggregate memory guarantee.

SQL arrives from the existing checked acquisition Owner. The physical adapter
does not parse, authorize or repair it. The private physical binding profile accepts the existing Core BOOLEAN,
DOUBLE and VARCHAR projections, including explicit NULL. DOUBLE is transferred
using the existing sixteen lowercase hexadecimal IEEE-bit payload; text uses
length-aware binding and preserves Unicode, CR/LF and embedded NULL. DATE,
TIMESTAMP and DECIMAL binding are not yet supported by this physical profile.
These capabilities must be checked before product dispatch. Missing parameters
are a count mismatch, not NULL or a default value. Unsupported native types are rejected before rows
are fetched. Core remains responsible for pre-execution Capability admission.

Row and metadata encoding writes only into a bounded, caller-reserved bytearray.
Native VARCHAR length is inspected before any Python cell copy. JSON escaping
cannot grow that buffer, numeric payloads follow the existing native codec,
and raw Unicode, embedded NULL and line endings are preserved. Parameter input
is an immutable tuple of at most 32 scalar projections. Each text copy is
counted in UTF-8 before allocation against both the cell ceiling and the
remaining shared parameter-copy allowance (the row-byte ceiling). All payload
checks precede native preparation; exact native arity and binding checks
precede execution. The product reservation must account for simultaneous Core
input, Python encoded parameters and DuckDB-owned parameter copies. A capacity
failure does not deliver a partial row, claim EOF or authorize a repeated query.

For the existing Native receipt decoder, `read_column_row` writes one-row
column vectors directly into that same reserved buffer. For example, native
row `["7",null]` becomes `[["7"],[null]]` with a claimed row count of one.
No intermediate parsed row or transposed copy is retained. Both framing
methods consume the same native cursor and share its row and byte ceilings.
The existing Core receiver validates column shape, counts, schema, values and
cumulative limits; the physical encoding does not certify a Source receipt.

`begin_read_view` retains one physical transaction on the same connection used
for metadata, validation and processed-result queries. The fixed transaction
control commands do not introduce a query parser or authorize Source access.
Only a successful observed COMMIT sets the physical `committed` fact. All query
streams must release their exact native handles before commit or view teardown.
The Core Native attempt Owner still decides whether that settled view belongs
to its issued attempt and whether the receipts establish a capture.

A missing control reply is not settlement or permission to repeat the command.
Failed BEGIN/COMMIT/ROLLBACK retains the same read-view and result handles. After
result cleanup, disconnect physically terminates an unresolved view without
replaying control I/O. Closing a readable, unfinished view rolls back once;
rollback never reports commit. A known COMMIT survives a later result-cleanup
failure, while connection release remains pending until the result is actually
destroyed. Busy I/O or failed destruction retains custody for the same-handle
retry. Read-view close is physical cleanup, not cancellation of a Run.

Statement, result, chunk and logical-type handles belong to the exact physical
connection and stream. Copied handles are refused. Interrupt delivery is not
physical-stop acknowledgement or a Run cancellation result. While native I/O
is active, close remains pending; failed destruction retains the same handles
for retry. Closing a connection waits for its stream custody to settle and
never starts another query or decides a Run outcome.

## Execution boundary

The `actql_program_*` source-free preparation profile installs a trusted Check
Environment through its existing canonical-wire Owner. Its environment handle
holds the configuration's exact buffer borrow. `prepare` selects structured JSON
or an AQL string explicitly and invokes the common frontend and Checker. AQL
retains the lowerer's parsed Program and authored provenance. There is no syntax
fallback, fabricated parameter value or physical Source lookup.

A preparation handle is reserved and returned before invoking the Checker. It
retains the original input borrow, its environment handle and the Core's typed
success or rejection. An interrupted invocation remains reachable for cleanup
under the already-issued handle and is not silently repeated. -23 means the
invocation has no completed typed outcome. Environment close is pending while
any dependent preparation is retained. Preparation close returns its exact loan
only after the physical callback acknowledges stop. Rejected preparations have
the same custody obligations. Root close retains capacity while any loan or
cleanup remains pending.

The private `prepared_results` and `prepared_tasks` exports project inventory
only from a prepared Core value. -22 means that the retained typed preparation
has an error; it is not a public invalid/undetermined classification. -20 rejects
an installation configuration and -21 rejects an input of the wrong ABI kind.
The public diagnostic projection must use the retained Core reason rather than
infer a verdict from these readiness codes. This source-free profile supplies
no bindings and grants no Run admission, execution or Result access.

Run admission, checked task progress, publication, cancellation eligibility and
durable recovery remain MoonBit Owner responsibilities. Python provides physical
callbacks and persistence, not a second Run or recovery state machine. This
transfer facade provides no task dispatch or durable recovery start.

## Checked task Host

The single-Source relation profile defines its Run before acquisition using the
same request, compilation and publication Owners as the source-free profile.
Neither profile grants physical Source access. Unsupported Graph/Model/Effect
paths remain outside this installed profile.

The existing physical-start Owner's accepted decision is retained against the
exact plan before Source I/O. The verified capture is then borrowed by the
existing captured Local Host. Compute binds that retained decision rather than
claiming the Run is still physically unstarted after acquisition. A decision
from another plan cannot authorize this Host. Current authorization is still
checked at each task activation.

The private `actql_run_reserve_physical_start` scalar entry retains one exact
immutable fact loan and the installed current account configuration against the
original Run handle. Its closed object contains the original request record,
`definition_cid`, and explicit boolean facts `reserved`, `physically_unstarted`,
`cancellation_requested` and `pre_start_failure_confirmed`. Missing or NULL
facts are malformed physical Host input, never false or a default value. The
physical adapter must obtain these facts from its durable original journal and
resource reservations; neither a Client payload nor preparation can supply
proof that they are true.

`actql_run_confirm_physical_start` admits the retained request through its
existing codec and calls the common Run start Owner under current subject-bound
authorization. The input loan and Run remain live during an interrupted call.
One original Run handle reserves at most one start invocation, including after
that invocation closes. A known result may be observed again without redoing
the evaluation. Unknown, interrupted or malformed invocations cannot silently
replace their facts, reserve another start or imply unstarted physical work.
The readiness status is not a durable Submission response or evidence that I/O
was dispatched. Closing this loan requires physical reader-stop acknowledgement
and does not cancel or rewrite the original Run.

Captured root inputs and completed Compute producers use the existing managed
driver's distinct input variants. The common compute Host refreshes its normal
estimates/selection before dispatch; no Python task counter or replacement
selector is introduced. Source capture custody outlives its consumers, and
closing Compute does not revoke the caller's acquisition Owner.

`configure_captured_source_local_compute_on_ledger` routes the single verified
capture through the same existing captured DAG and retained Compute driver
using the installed Host root Ledger. The Local Host does not create another
Ledger for this path. Transfer pools and independent Host workspace can remain
reserved on that root while tasks run. Task/output cleanup settles its own
reservations; it neither returns the workspace lease nor fabricates cleanup
for another component. Run and per-task authorization checks remain required.
The existing two-Source path retains its exact prefix and binding checks.

`configure_local_native_source` binds one existing checked query requirement to
the installed physical database/schema/table and its read account, access tuple
and context. The configured Native candidate requires the existing registered
receipt Capabilities; publication or a general Allow entry cannot manufacture
them. The caller principal must match the original Run, while physical read
authority remains separate from Run activation authority.

`start_local_native_source` requires that exact plan's retained pre-I/O start
decision and a current Acquisition permit bound to the requirement CID, read
tuple and context. Revoked authority, a different database, another requirement
or another Run's start decision is refused before an attempt is issued. The
existing Native acquisition Owner alone validates metadata, both receipts and
the settled read-view observation. The installing Host must retain the issued
attempt and durably record its physical invocation; these in-process adapter
values neither reserve the whole runtime nor establish process recovery.

The private `actql_source_reserve_configuration` entry retains the installed
physical configuration loan against the original Run. `actql_source_configure`
selects its explicit checked `stage` and `source_index` through the existing
query-requirement Owner; no frontend or Python pipeline scanner derives another
query. Its closed object carries the installed engine/receipt contract bodies,
database schema/table, read account/tuple and context. Optional fragment and
ordered contract bodies may be absent; explicit NULL is malformed configuration
rather than an absent contract or a query value. Core admits all supplied
contracts and the registered receipt Capability before configuration is ready.

An interrupted or malformed configuration cannot silently invoke its constructor
again. Its borrow keeps both the original Run and input alive until physical
stop acknowledgement. Configuration readiness performs no physical database
operation, reserves no Native workspace, and grants no read or completion
authority. Native invocation, both receipt streams and the exact settled
read-view callback remain separate from configuration readiness.

One original Run handle reserves one Native configuration, and that
configuration reserves one attempt, including after either closes. The private
`reserve_attempt` entry retains the exact accepted original Run-start token and
an immutable current-read-account/attempt-nonce loan before construction can
trap. `start` delegates current read authorization and issuance to the existing
Owners. Its settlement verifier accepts only its exact issued Native attempt
and the trusted physical read-view fact for that private handle. Another
attempt, a Run activation permit or a fabricated completion cannot substitute.

`actql_source_accept` admits one closed physical event at a time under the
current read account: kind 1 metadata (`rows`, `fields`, `columns`), kinds 2/3
ValidationScan/NativeResult begin (`fields`), kind 4 chunk (`rows`, `columns`),
kind 5 receipt finish, and kind 6 completion. All envelopes also contain
`read_account`; fields/columns use the existing bounded physical codecs.
Existing Native Owners enforce receipt order, schema, counts, values, limits
and exact settlement. Malformed or refused events abort that attempt rather
than allow a later valid chunk to hide the rejected input. An interrupted
event leaves its invocation pending and its input borrow retained.

`close_event` only retires the already evaluated input borrow after physical
reader-stop acknowledgement; retry never evaluates that event again.
`completed` reports Native receipt completion, not Run success or publication.
Attempt close blocks further events, waits for actual physical stop, closes its
Native Owner, and then waits separately for physical cleanup and both input
borrow retirements. Failure retains the same handle and parent loans. Run,
configuration and start-token release cannot bypass those obligations. The
Host must still reserve aggregate workspace and durably record physical query
invocations before using this connection for execution.

The private Python bridge registers settlement, physical-stop and cleanup
observers against the exact issued attempt before its start call. It retains
those observers and the same identity-bearing loan until Core acknowledges
retirement. A copied/foreign loan cannot start, feed events or close the attempt.
Pending cleanup and trapped calls retain custody; neither invokes a replacement
attempt. Receipt completion is exposed separately from the Run outcome.

`reserve_command` retains current account input and reserves a 100,000-byte
output allowance before `produce_command` emits the existing Core Native SQL
and prepared physical parameters. Command kinds 1/2/3 project metadata,
validation and processed-result queries. The shared parameter codec preserves
type identity even for NULL; the initial installed Python binding profile is
BOOLEAN/DOUBLE/VARCHAR. Unsupported native parameter types are refused before
physical Source I/O. Python consumes this closed projection with its shared
JSON admission and existing physical binding adapter; it does not parse,
lower, repair or rebuild SQL.

An output-reservation refusal still returns the issued command custody handle
when its account loan already exists. Producing that handle reports the retained
reservation refusal. Output cleanup, including an unallocated registered
physical destination, completes before account-borrow retirement. Cleanup
failure retains the same descriptor quota and parent attempt, and successful
physical cleanup is remembered if later input-stop acknowledgement is pending.
Interrupted production cannot silently produce again. Projecting or reading
these bytes is neither physical dispatch nor permission to resend them.

The private Python bridge keeps command and Run-material output loans distinct.
Both use the same bounded byte-copy and cleanup implementation; cross-family,
copied and foreign loans fail before Wasm I/O. Command reservation registers the
physical destination before entering Core, and a refused issued reservation
remains available for retirement through that exact loan. No partial copy is
cached as a command, and a Core trap does not automatically invoke it again.

`client_local_run` installs the existing retained Local compute driver for a
checked source-free plan. Configuration opens task Owners and resource accounting
without physical dispatch. Registry, Values, ordered derive and expression
fragment bodies are admitted through the existing engine contracts. The existing
registry generator supplies these bodies to the focused Core consumer; expected
rows remain independently authored.

Before the first task activation, the physical Host must supply the original
durable request, definition identity, reservation, physical-start and cancellation
facts to `confirm_local_compute_start`. The existing Run start Owner decides
whether those facts permit work. Its accepted result is retained as an opaque
`LocalComputeStart` bound to the exact configured Host. Configuration alone,
another Host's decision, or a cancelled/pre-start-failed request cannot authorize
task dispatch. These in-process values do not constitute durable journal records.

Every `start_local_compute_task` matches the original subject, account, access
tuple and context against the current authorization. The checked DAG supplies
the next task and exact producer occurrences; the managed driver checks the
completed input materials and resource obligations. Activation consumes the
existing task Owner's exact revision-bound, single-use grant. The authorization
Owner projects its already evaluated dispatch action; callers cannot manufacture
the read-only action constructor. No Python task counter or recovery decision is
introduced.

Managed operations retain their existing quantum, finalization, stop and cleanup
interfaces. Their retained outputs remain charged until those Owners release
them. A missing next task proves neither public Run success nor Named Result
publication. Durable admission, publication storage and restoration of completed
materials must be connected separately before the ordinary Python Client can
advertise Local execution.

## Physical persistence

The private Python `LocalByteStore` provides opaque byte storage and an atomic
compare-and-exchange. It does not decode Program, Submission, Run, task or Result
records. The existing Core must issue and re-admit their closed records, original
identities and transitions. A missing physical row is not a Source absence fact
or permission to retry an operation. A store generation is only a physical CAS
token; it is not a Run revision, observation cursor or execution epoch.

The SQLite file uses a closed private physical schema and format identity. An
unknown format is refused without migration or deletion. The trusted Host supplies
a private owned directory; files are created with owner-only permissions and
existing symlinks or nonprivate files are refused. This physical adapter requires
POSIX ownership checks and SQLite STRICT-table support. Those requirements do not
apply to importing or using the Remote Client.

The standard-library SQLite Store uses DELETE journal mode and EXTRA
synchronization, with explicit SQL transaction control. A new owned file verifies
both settings before the first schema write transaction. Reopen identifies the
existing format through read-only SQL before applying and verifying the same
connection profile. These settings request SQLite's rollback-journal directory
sync at commit. Physical durability depends on the SQLite VFS and storage.
The selected Native SQLite Store applies its own profile.

Writes still use SQLite's existing exclusive serialization. Competing generations
cannot replace one another. A failed
write COMMIT acknowledgement retains the original cause and Store, regardless
of whether the write uses a current callback. SQL confirmation and later
current refusal are separate observations. A cleanup failure retains its cause
and private phase, either transaction-state inspection or rollback. A failed
inspection does not attempt rollback. Without a confirmed stop, the same
connection remains fenced from ordinary reads and writes until close.
An observed inactive connection may be reusable, while continuation of the
original operation still requires exact readback and the original Core decision.
Close releases the connection and preserves persisted records. Run cancellation
and recovery remain with their existing Owners. Failed close retains its exact
cleanup handle, including initialization failures.

Record count, individual byte length and aggregate payload length have explicit
physical ceilings. Oversized retained rows are refused before returning their
payload to Python. These payload limits do not cover the SQLite page cache,
rollback journal, file/schema overhead, Python descriptors, Core Wasm memory or
DuckDB workspace. Their simultaneous holdings still require the existing shared
resource Owner; a byte-store test alone establishes no aggregate Local bound or
successful Run recovery.

### Durable physical capacity

The indexed Journal owns the `core_bytes` and `actql_capacity` tables
and the unique Run Definition index. The application identity, exact closed
catalog, and supported SQLite index expression identify the Store. The
index uses the nested Run Definition CID, independently of Program and
user-supplied Run names. SQL NULL and index entries confer no Run admission.

The physical connection selects `temp_store = FILE` before its first catalog
or snapshot observation. A fresh file requires the index expression before
its one-time durable initialization. Before opening a writable SQLite
connection, the Store checks the same owned file's header for rollback-journal
format. A WAL file and its retained sidecars are left untouched. An existing
rollback-journal catalog is authenticated in a read transaction before
configuring durability. Missing, extra or conflicting
catalog entries refuse before initialization, repair or migration. Original
bytes and physical CAS generations retain their meaning.

The same-reader catalog check preserves the original transaction, thread,
current callbacks, query-work ceiling and failure latch. It compares the
application identity, complete bounded main catalog, required expression and
absence of TEMP shadowing. Passing the check selects the original indexed
read. Account authorization, original custody and selected nested-original
validation still belong to their existing owners.

The private `reserve_capacity`, `read_capacity`, `capacity_usage` and
`release_capacity` port preserves the Native physical contract: namespace and
material key remain exact UTF-8 strings, amounts are nonnegative signed 64-bit
integers, identical acquisition returns an existing reservation, and different
amounts collide. SQLite serializes acquisition and checks both byte and object
totals before inserting. Trusted Host configuration supplies the limits. Capacity
metadata has a separate row ceiling equal to the byte store's `max_records`,
including zero-amount reservations; byte-record ceilings remain unchanged.

A lost commit acknowledgement remains unknown. `read_capacity` only reads the
original namespace/key and returns physical amounts; it neither inserts nor
releases. The Host must bind that actual store and observation to the original
Core request's Store authority, material identity and maximum before confirming
the existing Core transition. A read miss does not grant a retry. Releasing
requires the exact original amounts and is called only after the existing Owner
acknowledges physical cleanup. Failed deletion retains the original reservation;
failed transaction rollback leaves the same connection pending and unreadable.
Closing the connection preserves durable capacity and does not cancel a Run.

`compare_exchange_reserved` fences the original byte CAS with the exact retained
capacity row under the same SQLite transaction. Its immutable observation must
name the written material key. The existing batch port can apply the same fence
to its original material and dependent opaque records. A reservation removed or
changed after an earlier read produces a physical conflict with no writes, no
capacity reacquisition and no automatic resend. This follows the Native physical
transaction boundary; it does not interpret Core record states. A lost commit
acknowledgement still requires original read-only observation and Core decision.
The trusted Host must retain the original cleanup responsibility and coordinate
release through the existing Owner; a physical row is not a cleanup permission.

The existing payload Owner's
`prepare_observed_publication_payload_reserved` checks the original nominal
record's Store authority, the existing `publication_payload` namespace, material
identity, exact maximum bytes and one object. It prepares the same existing
`Intent` to `Reserved` transition; the record remains `Intent` until the trusted
Store persists the exact next record and
`commit_observed_publication_payload_transition` confirms its original revision,
request and canonical bytes. A matching capacity observation alone is neither a
durable record commit nor permission to create a file. Foreign capacity facts,
changed amounts, later states and stale transition commits are refused. This
Owner function does not by itself provide a Wasm transport or public Host port.

This port alone does not install a Store, complete filesystem payload custody,
authorize a publisher or acknowledge `Reserved`, `Writing`, `Sealed` or Run
completion. SQLite workspace, Core Wasm memory, transfer buffers, DuckDB workspace
and the durable file reservation remain separate holdings for the existing shared
resource Owner. Physical capacity tests do not establish global memory accounting
or public Local recovery.

## Original Core material transfer

The private `actql_material_*` family projects records from an existing prepared
Run. `reserve` selects checked materials (1), the original request record (2),
the original definition CID (3), or exact authored input bytes (4). It reserves
a 1 MiB output allowance before invoking an encoder. Its physical copy allowance
covers simultaneous Python destination and immutable byte copies. This is a
transfer reservation, not an aggregate Core encoding or execution guarantee.
The existing materials encoder retains its stricter closed-record limits.

`produce` uses existing Owner projections. Its handle is issued before encoding,
retained on interruption, and never implicitly retried after a trap. Repeating
a completed projection reads the same output. Output slots cannot be filled or
sealed as authoring inputs and expose no parsed source-node capability. Their
actual byte length is independent of the reserved upper bound; empty output is
distinct from incomplete output. `actql_buffer_byte` reads these immutable bytes
under the same instance and loan. The original Run cannot close while an output
handle remains live. Output retirement requires the same physical cleanup
acknowledgement as input transfer and retains its capacity on failure.

Python retains an exact output-loan object; copied or foreign objects cannot
retrieve or release its bytes. Allocation of the large destination follows Core
reservation. Reads are bounded to the admitted length and do not store partial
records on invalid lengths, invalid bytes or traps. A physical adapter must
finish consuming the borrowed bytes before acknowledging output cleanup.

`reserve_restoration` retains an immutable input loan before codec admission.
Its closed physical envelope contains `materials` and
`expected_run_definition_cid`, both strings. The trusted Host supplies the
retained original CID; neither field is a caller grant. `restore` invokes the
existing task-Run materials Owner and keeps the exact typed outcome. `restored`
reports private readiness only: 0 is codec admission, -32 a typed rejection,
and -33 no completed outcome. Closing restoration waits for physical stop.

These projections and codec admissions perform no Run acceptance, durable
commit, Source acquisition, task dispatch, publication or recovery start. The
saved exact authored input and request are separate records from lowered Program
materials. The product Host still needs to connect original journal facts,
current authorization, completed retained outputs and publication Owners before
it can resume the original Run. Earlier ABI modules are refused by the ABI 23 bridge;
no compatibility adapter or alternate runtime route is retained.

## Original execution Owner restoration

The captured-Source profile uses
`restore_captured_source_local_run_from_materials` against the same readmitted
task materials Owner. The restored compilation, admission and Run definition
remain one physically bound set. Fresh authored provenance must have identical
checked Program/parameter and environment identities; it cannot substitute its
execution Owner. The exact original request, authority scope, current account,
execution context and policy remain required. Source-free and captured profiles
are selected explicitly from the checked acquisition inventory, not retried as
fallbacks after semantic refusal.

Restoring that plan is distinct from restoring completed Source bytes. The
existing Source capture codec binds the saved descriptor and rows to its exact
requirement CID and original Run binding. Receiving custody owns its own
lifetime: loss or close cannot acquire or revoke the original capture. Neither
codec readmission nor configuration authorizes Source I/O, proves a completed
task or starts replacement work. Durable process recovery must subsequently
re-admit the saved completed Source/Compute and publication facts through their
existing Owners before deciding the next permitted action.

`restore_source_free_local_run` retains the material codec's original checked
Owner, task compilation, admission and definition. It does not issue a new Run
definition or refresh its lifetime. Fresh preparation of the saved authored
input supplies provenance separately; its identity and checking environment
must match the retained execution Owner. An equivalent fresh checked object
cannot replace the exact Owner retained by the compilation. Compute setup and
activation therefore consume `local_run_prepared`, while authored diagnostics
retain the separate original input.

Restoration checks the current subject-bound authorization, original request
relation, authority scope, execution context and Host policy through existing
Owners. The typed-material overload checks physical compilation binding even
when callers assemble the public material fields themselves. Neither overload
changes durable reservation, physical-start, completed-task or publication facts.

The private `actql_run_restore` entry consumes an already readmitted material
handle and a Run handle reserved against the saved request record. It does not
decode and compile the materials a second time. Its installed configuration
supplies the current Account Owner, tuple, context, policy and authority scope.
A handle selects compilation or restoration once; another operation or material
handle cannot replace a completed or interrupted invocation. The material loan
remains live until dependent Run handles close. This is plan restoration only;
original process recovery still requires durable completed-output, start,
publication and cleanup observations from their existing Owners.

## Installed Source publication

The private `actql_program_install_source_environment` takes one
pre-reserved, closed Host configuration with `environment` and `publication`
strings. The original canonical environment is admitted by the existing Check
Environment Owner. `client_source_publication` contains the same publication
interpretation used by the Node Host: generation, Source View, schema, policy,
Source reference and alias checks precede query binding. The Source-backed
profile and source-free profile remain explicit supported configurations;
neither performs Source I/O or grants read authority during installation.

The installed input loan outlives all dependent preparation and Run handles.
Exported original Run materials carry the admitted environment wire, rather
than mistaking its outer Host configuration for an environment. Publication
metadata and authored Program/AQL remain distinct. The scalar Run adapter
selects the existing single-Source or source-free compilation profile from the
checked acquisition inventory; unsupported profiles are refused by those
Owners before physical dispatch. This boundary does not provide durable
acceptance, an acquisition callback or recovery of completed physical work.

## Interrupted physical bridge calls

An exception after entering Wasm puts the private bridge into closing mode.
It retains the instance, original physical tickets and issued loans; fresh
reservation, transfer production, Native start and receipt feed are refused
before further I/O. Explicit retirement of an existing loan remains possible.
This barrier does not assert that a trapped Core retired its resources, refill
instruction fuel, retry the interrupted operation or dispose a pending Run.

## Installed Host root capacity

Module compilation inputs and physical acceptance are distinct evidence.
The maintainer component producer's closed compile-only module original binds
the selected clean source and original compiled source, pinned toolchain,
generated ABI, actual regular module and link input/output identities through
one shared verifier. Equal-input reuse retains its original compiled source;
it does not relabel an old build or imply a complete compiler read trace.
The image compiler may consume that preparation before physical probes, but
must hold the original provider-backed scope through Config, pool, Engine,
module serialization and confirmed cleanup. Preparation is not a capacity,
Runtime, Run or authority admission.

Final component assembly requires the stronger physical receipt for that
exact selected source/module, including the same verified module original and
successful contract, result, physical and workspace observations. Missing
physical cases or a compile-only scope refuse assembly. This order avoids
requiring physical image execution before the image can be prepared while
preserving the final physical gate, original recipe/library/image bindings,
normal funding refusal and image-only installed loader.

The maintainer compiler and final runtime assembly share one pinned binding
source/two-library staging implementation. Compiler preparation takes the
selected source-original recipe directly; it does not synthesize LocalComponents,
an image or physical success to reach that implementation. Final assembly keeps
its stronger component/image/physical admission. Source-only verification does
not require or import an ordinary Wasmtime installation. The compiler imports
only the staged private namespace after acquiring the same staged provider's
original holding. Actual Rust/provider address correspondence precedes Config.
The original preparation files, imported aliases and partial import exceptions
remain attached to compiler custody. A partial import is unconfirmed cleanup;
it cannot release the holding, replace a loaded module, infer DLL unload or retry
with a new provider. This reuse introduces no alternate distribution, runtime
fallback, capacity declaration or normal funding profile.


The installed Host requires explicit trusted Host resource limits when opening the
instance. The existing Ledger reserves the fixed 16 MiB linear-memory allowance
and the configured transfer pool. Physical workspace loans reserve against
that exact Ledger; concurrent workspace and transfer allowances cannot each
spend the same remaining capacity. The scalar configuration is range-checked
before optional engine import and admitted again by the existing Core Ledger.
The instruction fuel policy is independent and unchanged.

`actql_workspace_reserve` registers a pre-I/O workspace loan and
`actql_workspace_close` retires that same loan after separate physical-stop
and cleanup callbacks. A workspace ticket cannot also select a transfer or
command output. Python keeps the issued identity-bearing loan; copied, foreign
and cross-family loans fail before I/O. Rejected reservation removes the
unissued Python registration, while a trap retains it and closes admission.

`actql_buffer_reserved` reports that pool's live lease; the new
`actql_workspace_root_reserved` reports all live execution-resource reservations
on the shared root. Pool close releases only the pool and waits for workspace
retirement before acknowledging Host retirement. The fixed Wasm lease is marked
cleanup pending and remains reserved while the Store is still alive. Physical
Store/Linker/Module/Engine disposal belongs to the same Python bridge and keeps
failed handles for retry. No logical operation reports that live Wasm memory
has already been returned.

Bootstrap loads the bounded installed module before its own in-module Ledger
can run; it starts no Run or Source I/O. This connection does not yet establish
full product accounting for Wasmtime compilation/code memory, Python metadata,
parsed command values, SQLite cache or DuckDB workspace. The installed assembly
must bind the remaining physical limits and reservations before advertising an
aggregate runtime guarantee.

## Physical DuckDB workspace assembly

The private `DuckDBWorkspace` obtains an existing Core workspace loan before
entering database configuration/open/connect. Root-capacity rejection therefore
starts no native database operation. Its callbacks bind the same connection
and original loan; failed native construction keeps its original cleanup handle
and Root reservation rather than opening another database.

Stop observation first seals new connection I/O and then inspects the original
I/O lock. Busy physical work remains pending; coroutine cancellation does not
substitute for that observation. Statement and read-view handles must still
complete cleanup before the connection can close and release its reservation.
The assembly neither requests interruption nor changes a Run's terminal state.

The trusted Host must obtain Source/Run authorization from existing Core Owners
before calling this physical assembly. Its configured workspace envelope and
DuckDB buffer-manager memory limit are distinct. This connection does not claim
that the buffer-manager setting limits every DuckDB allocation, or that all
Python/native runtime memory is already covered by the product Root budget.

## Exact Native capture into Compute

Private ABI 8 adds `actql_compute_reserve/configure/configured/close`. Reservation
borrows the immutable configuration before evaluation and is issued only once
for the exact completed Native attempt. It does not activate a task. The closed
configuration carries current `read_account`, `registry`, `values`, optional
`fragment` and optional `ordered` bodies; explicit NULL is not an omitted body.

Configuration rechecks the existing read Account Owner, asks the Native Owner
for the exact bounded buffered capture, and configures existing captured Compute on the
same root Ledger. It binds the original accepted `LocalRunPhysicalStart`; no
fresh physically-unstarted assertion or replacement Run start is manufactured.
The Host reference is retained before start binding. Interrupted construction
keeps its pending record, input borrow and Native parent rather than declaring
cleanup safe or silently invoking construction again.

Native attempt closure waits for its Compute children. Compute retirement stops
new work, closes each existing result port and refreshes the existing task
Owner. `captured_task_retirement_pending` observes tracked task/result records
and pins, independent of other root workspace reservations. It excludes
caller-owned Source captures and resident-environment responsibilities, which
remain with their existing Owners. The sealed Local profile preserves those
boundaries. Configuration/readiness is not dispatch, publication or success.

## Managed task custody

Private ABI 9 adds opaque task reservation, activation, bounded input feeding,
execution, finalization and retirement. Reservation selects the next task from
the existing captured strategy; Python cannot supply a task identity, rows or a
completion assertion. Activation rechecks the current Account and binds the
original accepted Compute start through `start_local_compute_task`.

Input feeding copies only the original Native capture or an exact completed
producer from the same Compute Host. Each call advances within its explicit
positive quantum. Completion requires the existing driver's distinct execution
and finalization progress, settlement and completed-output decision. Progress is
cleared between execution and finalization, so execution completion cannot be
reused as finalization evidence. These facts do not establish public Run success
or Named Result publication.

A task retains its Compute and current-configuration parents until existing
physical-stop and cleanup observations allow retirement. A producer cannot
retire while another retained task refers to its output. Failure or an
interrupted invocation keeps the original handle; the bridge neither replaces
the invocation nor manufactures completion. Result publication, durable
recovery and the ordinary Client facade remain separate connections.

## Checked Result export custody

Private ABI 10 adds Result preparation and bounded physical chunk loans. A
reservation selects the checked Named Result occurrence from the same captured
Compute graph and accepts only its exact live completed task. Python cannot
replace the producer with a schema-equivalent output. The existing managed
publication bridge re-admits original retained rows, and the existing captured
Result transformation Owner holds the Result pin through preparation and its
transfer to the export. Input feeding and transformation advance with explicit
positive quanta.

The private profile limits each payload batch to 65,536 bytes, total export
wire to 1,000,000 bytes and rows to 100,000. Existing value, schema, mapping,
ordering and workspace limits remain separate enforced obligations. These
ceilings do not override a checked Program or its root capacity. They are not
a guarantee that every Python, Wasmtime or native allocation is already covered
by the product memory budget.

Each chunk obtains its existing buffer reservation before advancing the export
or allocating a Python destination. Only one issued chunk can remain live per
export. Repeating production of a known chunk reads its retained decision;
neither an acknowledgement loss nor another Python copy advances the exporter.
Capacity refusal still returns cleanup custody. A pending close seals the chunk
against production and retains that original handle for cleanup retry. Physical
ticket uniqueness applies across inputs, workspaces, Native commands, materials
and Result chunks, including refused output reservations.

The final marker comes only from the export Owner's successful finish. It is
neither durable publication nor Run success. Closing an export waits for its
physical chunks and releases only its existing Result pin/bridge; closing its
parent task waits for retained exports. Public read authorization, durable
publication/replay, original Run admission and the ordinary Python Client
connection remain additional boundaries. This ABI grants no public Result
access and performs no Run cancellation or automatic execution/replay.

Private ABI 11 adds a scalar projection of the retained Native configuration
issue for trusted physical Host diagnosis. It preserves the original typed
failure and distinguishes setup boundaries without interpreting messages or
dispatching a replacement attempt. These private categories are not public
Source reasons; caller disclosure and public diagnostic contracts remain
separate gates.

The current receipt ABI selects the existing non-streaming Native receiver.
Before constructing that receiver, Core reserves its declared buffered retention
and materialization capacity on the same Root Ledger. Compute captures that
receiver through `capture_native_host_source` with the buffered profile; it does
not request a retained stream material that was never staged. The reservation
outlives every Compute and Result consumer and is settled only after physical
stop, Native closure and physical cleanup. A failed cleanup keeps the original
attempt handle and its reservation. Root pool closure refuses remaining Native
and downstream custody instead of clearing those records. This is a declared
bounded envelope, not a claim about total Python/JIT/allocator RSS.

Private ABI 12 exposes the original retained task issue category to the trusted
physical Host. It does not infer failure from an error message or expose Source
metadata to a caller.

Private ABI 13 reads an existing strategy assessment and its exact Root capacity
and reservation quantities. It does not rerun search, derive admission from
explanation text, or change a Run. The trusted Host may inspect the reported
resource rejection before fixing its preflight inventory. A single assessment
is not a claim that all strategies were explored.


Private ABI 14 exposes the existing single-capture Local capacity inventory
through `actql_source_capacity`: retained, execution ceiling and transfer bytes.
The checked requirement must match the installed Native configuration; the same
Compute sequence/store inventory sizes the retained suffix. Native retained
capacity is additional to that suffix, under the existing 512 MiB inventory
ceiling. This query starts no physical I/O and grants no reservation, Source
permission or execution guarantee. Root admission still checks overlapping
Wasm, transfer, DuckDB, Native and Compute reservations. Earlier modules are
rejected rather than adapted.

## Durable dispatch reservation boundary

Private ABI 15 projects `actql_run_dispatch_action` from the existing common
Run-start Owner. The trusted Host supplies the exact retained request record,
Run Definition CID and closed physical journal facts. Current installed Account
authorization and the original context/tuple are checked in Core. The result
is either ReserveDispatch or ReconcileReservedDispatch; malformed records,
foreign handles, changed intent, Run identity and authority are rejected.

The physical Python adapter performs one compare-and-exchange after that
decision. A competing generation or lost commit acknowledgement is unknown;
there is no automatic retry. Reconciliation reads the original record and
evaluates current Core authority again. Physical CAS generation is distinct
from the Run/control revision. A dispatch reservation is neither Submission
admission nor a physical-start claim, and cannot authorize Source or Compute.
The separate existing physical-start Owner and atomic start claim remain
mandatory before physical I/O. No missing record supplies evidence about
previous execution. Closing the byte store cancels no Run.

The journal adapter stores physical flags with the original Core-issued request
kept as an exact string. It does not normalize or reissue the request. Original
materials, public Submission/epoch binding, durable Result publication and
whole-product resource accounting are separate required product connections.

### Submission epoch and identity projection

Private ABI 16 adds `actql_submission_reserve`, `produce`, `length`, and
`close`. The trusted Local Host installs its current account/access tuple and
authority scope before reserving an epoch or reference projection. Core checks
that tuple through the existing Account Owner, binds the exact authority scope,
and delegates epoch encoding, CID, caller identity and half-open validity to
the existing Submission Owner. This projection never admits a Run or starts
Source, Compute, Model or Effect. Expired references retain their identity for
original-operation lookup; that does not authorize a new admission.

The output has a 4 KiB bound reserved before encoding and retains its exact
input loan and configuration. A producer interruption cannot re-evaluate the
same invocation. Output cleanup and input-reader stop are separate facts:
failed close preserves the same handle and configuration pin, and a successful
output cleanup is not repeated while input stop remains pending. Earlier
private ABI modules are refused; the public Client–Host contract is unchanged.

The Python physical adapter authenticates the exact Core-issued epoch wire with
HMAC-SHA-256 and persists its key and monotonic clock in the existing opaque-byte
store. Bootstrap consumes an exclusive, empty new-file observation once.
Missing material after reopen or a failed bootstrap does not create a new key.
Each clock advance uses one physical CAS; conflict or lost acknowledgement is
unknown and does not cause an automatic retry. The physical generation is not
a Run revision. Current account/scope evaluation remains mandatory on each Core
projection; an old authenticator is not a permanent authorization grant.

### Captured Source publication facts

Private ABI 19 borrows the original Native capture from its configured Compute
Host. Source identity uses the existing bounded Relation identity frame. Each
advance retains its cursor, limits, cancellation and monotone logical work; it
neither reacquires the Source nor releases the acquisition reservation. The
retained-wire representation continues to use its own existing identity path.

The portable Local wrapper issues logical input and Source evidence using the
existing checked graph, exact capture, Catalog membership and Source issuers.
It checks current read authority before preparation and again after the final
yield. Authority scope and effective policy come from the original Run and
checked Source facts, not authored input or arbitrary caller CIDs.

A Source projection reserves its complete 64 KiB output and physical-copy
allowance before encoding. It pins the original Compute/acquisition until
explicit close succeeds. Failed output cleanup or input stop retains the same
child handle; successful output cleanup is not repeated. These typed facts
are inputs to the existing invocation/publication chain, not Run admission,
terminal success, durable Result publication or recovery permission.

### Original Local normalization and captured invocation

Private ABI 19 retains material kind 5 for the original completion-free Local
normalization journal. It issues the journal through the original checked
preparation and compiled Run Plan owners. A real semantic completion, an
uninstalled profile or exhausted audit is refused; successful compilation is
not a substitute for the completion inventory. The original nominal projection
remains with that Run handle, and the output uses the existing reserved buffer
and retryable cleanup custody. It does not grant execution or durable recovery.

Source publication requests include `capture_started_at` and
`capture_completed_at`, supplied by the physical Host for its original capture,
in addition to `observed_at` and the bounded identity-scan limits. The closed
output contains exact `logical`, `evidence`, `observation` and `invocation` wire
strings issued by the existing publication owners. Issuance rechecks current
Run and Source authorization against the exact original Compute and capture;
it neither reacquires Source nor starts another task. These records remain
intermediate publication materials, not a terminal Run or durable publication.

### Bounded final Result publication capture

Private ABI 19 reserves one complete output before projecting the exact live
Source invocation and completed Result exports. The closed trusted Host request
contains `results` (original export handles), `retention` (admitted policy wire),
`max_work` and `max_workspace_slots`. Duplicate, foreign, unfinished or closing
parents are refused. The full declared Result inventory is validated by the
existing Manifest Owner; a selected subset is not a complete publication.

Each Result snapshot advances through the existing bounded output/snapshot
Owner. The original normalization journal and Source evidence bind the single
Receipt. Captured Run assembly uses the original prepared Program's distinct
authoring-context sidecar and an empty Model inventory for this Effect-free
profile. Grammar-owned metadata is extracted without collecting business
values named `meta`. The final Manifest, Receipt, snapshots and authoring
sidecar feed the existing bounded Captured Run Owner. Every advance and final export
rechecks live original pins and current Run/Source authority; no Source or task
is executed by this projection. The closed output contains `manifest`,
`receipt` and `captured_run` wire strings. It does not commit durable storage,
produce a public Run state, or refresh the original provenance.

`max_work` bounds the reported snapshot/capture cursor work. It does not claim
that synchronous contract projections or the full product fit the default
fuel envelope; those remain separate verification boundaries.

The child retains its Source and Result parents through cancellation and failed
physical output cleanup. Parent close seals further production but cannot
release those pins until the same child finishes cleanup. Closing the child
cancels its snapshot/capture preparations without cancelling the original Run,
then retires its output and input loan through their existing cleanup Owners.


### Original Result storage binding

The portable completed-export Owner can issue a durable representation binding
for its original live receipt, Result definition, ordering evidence and artifact.
It derives the row count, field order, schema and existing canonical row-wire
codec pin from that export. The physical Host supplies the observed byte count,
SHA256, material generation and Store authority identities. A different size or
digest is refused before the existing durable-binding issuer is called. This
entry describes the original canonical export bytes, not another physical codec.

The Local wrapper obtains the Run definition, invocation and retention from the
original nominal LocalResultPublication and rechecks current Run/Source authority.
No adapter-generated semantic JSON or replacement provenance is accepted there.
Cancelling a borrowed snapshot leaves its parent export facts live; releasing the
parent revokes binding issuance. Issuance alone proves neither physical retention,
Store commit, publication permission nor a Run outcome. A durable Store must
still verify its actual payload and current publication authority separately.

### Original checked publication intent and preflight

`prepare_local_publication_intent` reads every Named Result name and producer
from the original LocalRunPlan's checked graph. The existing checked inventory
Owner creates their Result definitions, and the existing publication issuers
create the request and attempt. No supplied subset, semantic JSON or replacement
Result definition enters this path. A Host-selected inventory limit rejects the
whole preparation when exceeded; it never shortens the inventory. Result names
retain the existing Result Definition Owner's canonical-text requirements.
The Host supplies the original fence CID and optional external idempotency key
to the existing attempt issuer. This fixes intent; it does not prove a live fence
or turn an idempotency key into permission to repeat an unknown operation.

`check_local_source_publication_preflight` requires the exact captured Source
invocation and its original plan. It checks current Run and Source access and
live Source identity, then delegates the complete immutable scope to the existing
publication preflight. Preparation must precede the first Compute activation;
an active or completed Compute frontier or a pending activation grant is
refused. The Host must retain this preparation before invoking its existing
task activation Owner.

The resulting opaque LocalPublicationPreflight retains the original intent,
invocation and a copy of the aligned retention array. Mutable policy arrays are
not exposed. `issue_local_preflight_result_publication` checks the exact Result
definition and derives its retention from that preparation, then calls the
existing completed-output and Local Result publication Owners. It rechecks
current access and live Source custody, so an old preparation is not permanent
authority. Preparation performs no Source acquisition or Compute activation.

These facts grant neither Run admission nor Store publication permission. The
physical publisher must separately check its current publication authority and
durable transaction boundary. The preparation's original admission, compiled
plan, Program definition, Source logical input, policy and authority references
must remain bound through final Receipt, Captured Run and commit validation.

### Private preflight custody before activation

Private ABI 22 adds `actql_publication_preflight_reserve`,
`actql_publication_preflight_prepare`, `actql_publication_preflight_length` and
`actql_publication_preflight_close`. The original completed Source publication
and a sealed intent input are retained by one nominal child. The input is a
closed object of Host namespace, policy/target CIDs, request/attempt timestamps,
fence, optional external idempotency key and the complete aligned retention
array. Neither semantic Result definitions nor a replacement Run or invocation
are supplied. The existing checked intent and preflight Owners validate it and
return the original request/attempt bytes. NULL does not mean absent.

`actql_task_start` requires this retained preflight and checks current Run/Source
access before calling the existing activation Owner. It does not derive a task
grant from preflight success. Cached start and preflight reuse also check current
access. The child remains attached to its original Compute and Source; it cannot
be replaced while live. Parent close seals further use while retaining custody.

Publication accepts only the complete original Result occurrence list and work
limits. A late `retention` field is refused; policies come from the retained
preflight. The existing nominal cache/reuse guard retains original Receipt and
artifact identity after a cancelled snapshot, and each Result must match its
checked inventory index. Commit request, attempt and index are derived from that original intent by
the existing issuers before the existing commit Owner is invoked.

Close retains the child while tasks or publication children exist. Output
cleanup and the exact input-borrow stop/return must both succeed before removing
the handle. A failed cleanup can be retried on that same handle; closing a loan
neither certifies Run cancellation nor changes the durable outcome. Python
preserves the same nominal family, refuses copies before I/O, and returns exact
Core bytes without reconstructing intent. Its loader checks the four scalar
signatures together with the current private ABI and accepts no older fallback.

This preflight does not establish a live physical publication fence, current
publisher permission, Store installation or durable Run recovery. Those remain
separate obligations through the original final Receipt and commit chain.

### Original publication commit validation

Private ABI 20 adds `actql_publication_prepare_commit`,
`actql_publication_advance_commit`, `actql_publication_commit_progress` and
`actql_publication_finish_commit` on the original publication handle. Preparation
now borrows a closed input containing only `bindings` and `committed_at`.
Bindings are an array of admitted durable binding contract strings. Private
ABI 23 derives the request, attempt and candidate index from the original
retained preflight using the existing index issuer. Supplied replacements for
these contracts are refused as unknown fields; Python does not build their CIDs.
The Receipt, Captured Run, Manifest, original normalization and Result inventory
come from the retained Core handle rather than supplied replacements.
The physical Host supplies binding facts; consistency validation does not prove
that physical payload bytes were written.

The existing bounded publication commit Owner checks the complete chain. Capture
and commit validation share the original `max_work` budget and workspace limit.
Every advancing or finishing call checks current Run and Source authority. Once
preparation starts, a different input cannot restart that handle's validation;
traps and cleanup failures retain the same input and original parent custody.
Closing cancels the existing Owner and returns its borrowed input only after the
physical stop callback succeeds. Earlier ABI modules are rejected, with no
compatibility fallback.

Successful finish proves chain validation only. The physical Store must separately
verify actual payload facts, current publication authority and the durable commit
boundary. This ABI does not write an index, acknowledge persistence, admit a Run,
retry an unknown operation or supply saved-Run recovery.

### Original Result reader evidence

Private ABI 134 acquires original reader evidence in one export. MoonBit
validates the original Result binding before any physical copy. The Host
supplies a fixed 237-byte observation with little-endian unsigned 64-bit
device and inode, signed 64-bit nonnegative size, and three 71-byte CIDs for
Store, material and payload digest. MoonBit seals the original loan, checks
current physical custody and validates the facts against the bound payload.
The Saved entry retains its existing scoped census authority.

A negative reply refuses before loan admission. After admission, the high
32 bits of the receipt identify the original loan, bit 31 proves the copy is
sealed, and the lower 31 bits hold the magnitude of the typed result code.
A failed copy still owns that loan until cleanup. A trapped invocation
keeps the original ticket for Core retirement.

The first Saved binding and transfer share a read-only physical frame.
MoonBit checks the exact Reader serial after the copy. A replacement Reader
or interrupted frame cannot bind the immutable observation. Writer
transactions perform their existing separate physical observations.

### Bounded publication steps

Private ABI 107 returns progress from the step that produced it. Capture,
commit preparation and Store observation return an i64. Negative values retain
their existing refusal codes. For a nonnegative value, the low bit reports
readiness and the remaining bits report work consumed in the original quantum.
Cumulative work across all three stages remains available for diagnostics.
Current authorization, the physical Store transaction and confirmation of its
outcome stay at their existing boundaries.

### Validated commit candidate export

The portable publisher callback port is installed by the trusted Host using the
original preflight request and attempt and a fixed Store authority identity.
It presents the same six facts as Native publication: stage, namespace,
authority scope, Run, request and optional index. Policy and target are the
external references in the original request preimage; projection does not
publish their bodies or supply their current authorization. The Host must
select their genuine configured originals and evaluate its independent
publisher authority for `request`, `commit` and `return_committed`.

Every check fences the original nominal request/attempt and Store identity,
then checks current Host custody before and after the authority callback. The
Local adapter also obtains a fresh account for current original Run/Source
authorization on both sides. Neither Run/Source access nor an SDK boolean
implements publisher authority. A denied or revoked check changes no Result,
payload, attempt or Run state. A prior successful callback caches no grant.
Returning an existing committed index can refer to an earlier attempt of the
same request; its stored full chain still requires the existing validator.
This callback port does not install a Store, validate physical payloads, commit
an index or establish public Local admission or durable recovery.

The portable `prepare_local_preflight_payload_request` projection binds one
original nominal Result to the publication attempt fixed before Compute. It
rechecks original preflight, retention and current Run/Source access, then asks
the completed-output Owner to project the existing `PublicationPayloadRequest`.
That Owner requires a live EOF receipt, issued evidence and artifact, and obtains
schema, codec, ordering, byte count and row count from the exact retained export.
Only physical Store authority, material generation and a payload byte ceiling
are supplied by trusted Host configuration. The ceiling must cover the exact
payload; it does not replace aggregate workspace or transfer reservations.

This request does not start I/O, authorize a publisher or create a durable
record. The existing publication payload Owner retains responsibility for
reservation, writing, sealing, durable transition confirmation and cleanup.
Retained metadata or cancellation of a borrowed snapshot cannot replace the
original live receipt, and a released parent cannot issue another payload intent.

Private ABI 23 adds `actql_publication_commit_export_reserve`,
`actql_publication_commit_export_produce`,
`actql_publication_commit_export_length` and
`actql_publication_commit_export_close`. Reservation requires successful finish
of the original complete-chain validator. Encoding returns exactly the existing
Core's `request`, `attempt` and `index_entry` contract strings, within a reserved
1 MiB output buffer and separately reserved physical copy allowance. Current
Run and Source access is checked before initial and cached production.

The child pins its original publication. Parent close seals new production and
retains custody; failed output cleanup retains the same child and reservation
for explicit retry. The parent still owns its original immutable commit input
borrow and nominal Result/Receipt/artifact. No source acquisition, task
activation, Receipt reissuance or physical Store call occurs during export.

The index is a candidate accepted by the semantic validator. Its `committed_at`
is a supplied physical observation, not proof that a Store transaction committed.
The physical Host must separately check current publisher authority, verify
payloads and obtain durable acceptance. A copied export never supplies those
permissions. Python returns the exact bytes and treats closing this loan as
resource cleanup, without cancelling a Run or resending a publication.

### Original Result storage binding output

Private ABI 21 adds `actql_result_binding_reserve`,
`actql_result_binding_produce`, `actql_result_binding_length` and
`actql_result_binding_close`. The strict Python loader requires their exact
signatures and ABI version; earlier modules are rejected without a fallback.
Reservation selects one Result index from the original completed publication
handle and borrows an original sealed input. That input is a closed object of
`material_generation_cid`, `store_authority_cid`, `byte_count` and
`physical_sha256`. Missing, NULL and additional fields are refused. The Host
supplies physical observations; the existing Local publication wrapper derives
all semantic fields from the original Result and checks the observed bytes.

Producing, including reuse of an already produced output, rechecks current Run
and Source authority. A separate 65,536-byte output reservation carries the
unchanged canonical binding bytes. Python tracks only physical loans and does
not reconstruct semantic contracts. Copied or foreign Python handles are
refused before I/O. Once generation has begun, invalid observations cannot be
replaced on that handle.

The child retains its original publication until output cleanup and return of
the exact input borrow both succeed. Parent close seals new production but
retains parent custody while a child exists. A failed physical stop or cleanup
keeps the same child and reservation available for cleanup retry. No Source or
Compute replay is part of this operation. Binding output proves neither Store
commit nor durable publication, admission, recovery or a Run outcome. The
physical Store must still verify its payload and current publication authority.


Private ABI 24 adds `actql_publication_preflight_retire_output`. After the Host
has copied the original request/attempt projection, this operation retires only
that output allocation through the existing buffer Owner. Pending physical
cleanup returns `-9` and retains the same output reservation and handle. Only
successful cleanup marks the output closed. Repeating successful retirement
performs no second physical cleanup. Output reads then refuse; the Python bridge
has also discarded its transport bytes through the original cleanup callback.

The original semantic preflight, admitted request/attempt, Source pin and exact
input borrow stay live. Task activation and later original commit preparation
still use that nominal preflight and recheck current authority. Output retirement
is neither preflight close nor publisher permission. Full preflight close keeps
its existing child guards and returns the original input borrow only after its
stop/cleanup responsibilities complete. Failed earlier Source/input close cannot
release their held capacity. No capacity formula, resource ceiling or fuel budget
changes, and no Source or Compute is repeated to recover space.

The private ABI26 `actql_publication_retire_output` releases only the completed
publication wire projection through the existing buffer Owner. A successful
retirement preserves original Receipt/Captured Run roots, Result pins, preflight
and exact input borrow for child binding and commit validation. Cleanup failure
retains the same output handle and allocation; only successful cleanup marks the
transport closed. Retirement grants neither publisher authority nor Store
acceptance. Full close still waits for children and returns the original borrow.
The private Python method discards its copied wire only after the same physical
cleanup succeeds, while retaining its nominal semantic loan.


Private ABI27 keeps a child replay under the original typed payload request,
preflight and completed Result. Core's existing completed-output replay Owner
provides bounded chunks and proves its final digest. Each production and cached
read rechecks the original current Run/Source/custody boundary. One reserved
chunk pins its request until exact cleanup succeeds; lost acknowledgements use
the same chunk rather than consuming more bytes. Request close cancels only its
child replay, retains live chunks and retries the same original input borrow.
Python exposes exact bytes and the Core EOF marker. It does not infer durable
payload sealing, Store installation, publisher authority or Run completion.

The existing payload Owner can confirm a prepared transition from an admitted
durable record using `commit_observed_publication_payload_transition`. It checks
the original Store authority, material identity, expected successor revision,
original request identity and exact canonical successor bytes before invoking
the existing transition commit. Format admission alone proves no physical
persistence: the trusted Host adapter must supply a real observation from that
same Store and key. Python's private `LocalByteStore.read_exchange` reads the
exact successor of an original physical CAS without repeating the write. Equal
bytes at a later physical generation do not confirm the old CAS. Missing or
mismatching observations remain unresolved, and neither API grants publisher
authority or changes the Run. The portable Wasm persistence connection and
filesystem payload installation are separate integration obligations.

Private ABI28 projects the existing payload Owner's original initial Intent
record under its nominal request. Production and cached reads recheck current
Run/Source authorization. The physical Host marks a single CAS attempt before
writing; repeated begin is refused. An uncertain write pins the same record,
parent request and original input, including after a close request. Confirmation
requires an actual observation from the original Store authority, material key,
physical revision zero and exact canonical initial bytes. It leaves the Core
record at Intent: no payload capacity reservation, Writing/Sealed transition,
Store installation, publisher authority or Run completion is inferred. Pending
close can be retried on that same record after confirmation; transport cleanup
failure retains the original allocation. This private boundary still requires
the portable durable-capacity, filesystem and recovery integrations before it
can form the product Local persistence path.


Private ABI29 retains a child Reserved transition under that same confirmed
initial Intent. Its five-field closed input carries actual trusted Host capacity
observations: `store_authority_cid`, `material_generation_cid`,
`capacity_namespace`, `reserved_bytes`, and `reserved_objects`. The original
payload Owner checks the original Store/material, fixed `publication_payload`
namespace, original bounded max_bytes and one object. Preparing or reading the
transition does not advance the original record or reserve physical capacity.
Cached reads still recheck current original Run/Source authorization.

The Host marks one original physical CAS attempt and uses the existing
capacity-fenced byte transaction. Confirmation accepts the same closed physical
record observation as ABI28, but requires the original exact successor revision
and canonical Reserved bytes through the existing transition commit Owner.
An uncertain CAS retains its child, parent record and original Source/input
custody even while closing. Current authorization is required to resolve it.
Transport cleanup failure retains the same allocation; successful child close
releases transport only and never deletes the durable capacity row. The Host's
original Store cleanup responsibility continues independently. Repeated begin
is not permission to resend, and no publisher authority, filesystem ownership,
payload sealing, Store installation or Run completion follows from this bridge.

If the original Core commit completed but its reply was lost, the existing
payload Owner can confirm that same nominal transition read-only. Both the real
durable successor and the current original record must match every canonical
field at that exact successor revision. This performs no second commit or CAS;
later revisions and partial or changed records stay unresolved. It does not
change the existing transition commit's refusal of a stale second commit.

The private Python file port performs physical operations below an installed
private root locked exclusively like the existing Native Store. Original
Core-selected names are single ASCII components; the port never derives names
from Program input or normalizes payload bytes. An exclusive file descriptor is
registered before fallible identity/directory-sync observations. Acquisition
failure exposes that same handle, and directory durability is retried without
repeating creation. Only that descriptor can supply its device/inode facts.

Writes are bounded by the original file byte ceiling and the Host's selected
chunk ceiling. One call performs one physical write and returns the actual short
write count. An uncertain write retains the same handle, refuses subsequent
writes and cannot supply a seal fact. Read-only descriptor size is not a retry
permit. The existing Core Store Owner must decide reconciliation and sealing.
Host-provided capacity and workspace reservations remain separate obligations.

Root close refuses live descriptors. Failed descriptor close retains the same
handle; a lost reply is resolved by actual original descriptor observation,
without closing a recycled foreign descriptor. Descriptor retirement neither
unlinks files nor releases durable capacity, cancels a Run or grants publisher
authority. Filesystem reclaim, final-name installation, persistent original
ownership and public Local assembly remain separate Owner integrations.

After an uncertain close, matching device/inode alone cannot prove that the
numeric descriptor still denotes the same open-file description. A recycled
descriptor can reopen the same inode. The port therefore retries only physical
observation: an equal live descriptor remains unknown, without another close.
EBADF or a different current identity proves the original descriptor retired;
that fact still says nothing about file reclaim, durable capacity or a Run.
If the original descriptor cannot be distinguished, the Host retains pending
responsibility until an authoritative physical stop boundary resolves it.

The same private file port can stop append, flush the original descriptor and
observe its physical SHA-256 with a bounded cursor. `begin_snapshot` permanently
stops new append before flushing. A failed flush retains that same stopped
descriptor; retrying the flush does not repeat a write. Unknown writes cannot
begin a snapshot. `advance_snapshot` reads at most one selected chunk with
`pread`, leaving the original write offset unchanged. The caller can yield or
stop the descriptor between steps. The Host must reserve the hash state and
transient read chunk before using this port; this is not aggregate accounting.

Each step and cached-result reuse checks the original nominal handle, exact
name/device/inode/size and observed modification/change timestamps. A changed
generation, short read or closing descriptor invalidates the cursor; copied
cursors and retired handles are refused before I/O. An ordinary failed read can
retry that same offset without restarting hashing or writing. Empty files yield
the SHA-256 of zero bytes without a data read. The returned identity, size and
digest are physical observations only. The original Core payload Owner still
requires its persisted ownership, current authorization, exact durable
successor and Sealed transition. No pathname adoption, final-name installation,
Store commit, capacity release or Run completion occurs in this operation.

Private ABI32 extends the original `actql_payload_writing_*` transition loan
with kind 3 for Sealed preparation. It requires the original confirmed, owned
Writing record. A closed physical observation carries the original Store and
material CIDs, canonical decimal strings for `device`, `inode` and nonnegative
signed-64-bit `size`, and `physical_digest`. Missing, NULL, extra fields and
noncanonical integers are refused. The existing payload Owner determines exact
ownership, byte bounds and digest validity; the bridge adds no sealing rules.

Preparation leaves the record in Writing. The same loan/current-authorization
guards and original capacity-fenced CAS confirmation are shared with Writing
and ownership. An uncertain CAS retains that original loan, record and input
custody; read-only exact successor confirmation performs no second write.
Neither a physical digest nor a produced Sealed candidate grants publisher
authority, installs a final pathname, commits a Store or determines a Run
outcome. Actual physical installation and durable publication remain separate
existing Owner responsibilities.

Private ABI33 projects original Core-selected staging/object names through a
separately reserved 1KiB `actql_payload_names_*` output child. Only a confirmed
filesystem-owned Writing or Sealed record can create it. The projection carries
the original request CID, Store/material identity and captured record revision.
It uses the existing payload Owner's name getters; Python does not reconstruct
names from a submitted Program or interpret a durable-record compatibility
format. The existing durable record, public schema and identity preimages are
unchanged. These names do not authorize file operations or publication.

Production and cached reads require the same original revision and current
Run/Source authorization. A later transition invalidates that old projection.
The child pins its original record and exact Source/input custody until its
existing buffer cleanup succeeds. Parent close seals further production and
waits for that same child; failed cleanup retains its reservation and handle.
Python checks nominal loans and bounds before copying, returns exact bytes and
does not start an execution, write files or release persistent capacity.

The private physical staging port retains a nominal name cursor before an
exclusive link. Original durable file ownership and the name projection from
that same Core record are prerequisites enforced by the trusted Host assembly;
this port does not manufacture them. Source and target roots must share their
original capacity and lock family. The cursor blocks append and snapshot work
until the known original descriptor moves, and pins both roots during failure.

A known acquired target is checked against the original device, inode and byte
count and directory-flushed before dropping only the exact original name.
Directory-sync failure retries the same link custody without acquisition. An
uncertain unlink observes original-name absence or rechecks the original owned
generation before cleanup; it never unlinks a replacement. An uncertain link
acquisition remains unknown even if the destination currently names the same
inode. Neither another link attempt nor pathname equality supplies its missing
acquisition fact.

Cursor retirement is transport retirement. Pending known/unknown acquisition
first requires actual original descriptor stop; close failure retains the same
handle and both root pins. Retirement does not remove remaining aliases, return
Store capacity, settle unknown acquisition, advance a Core record or authorize
publishing. The existing Store Owner retains the persisted original file and
allocation custody and reservations for reconciliation/reclaim after process
exit. The Host must reserve the fixed cursor and OS workspace before this port.
This connects staging only: physical final-name sealing, durable publication and
normal Python Local assembly remain separate integrations.

The private final-name port requires the completed nominal bounded snapshot of
the original file and the object name selected by its same original Core record.
It flushes and rechecks the staged bytes, then physically stops the original
writer before any exclusive final link. Close uncertainty uses the existing
original-descriptor observation rule: EBADF or a different recycled identity
proves original stop, whereas an equal live inode remains unknown and cannot
trigger another close or link. The same stop rule is shared with transport close.

The final-name cursor retains the file slot and root while stopped I/O remains
pending. A known linked final is generation-checked and directory-flushed before
removing only the owned staging name. Link uncertainty never becomes ownership
from pathname equality or a second link call. Unlink and directory-sync failures
retain the same cursor; only original owned-name cleanup/observation can continue.
Original byte generation/mtime must survive owned metadata operations, and cached
final reuse checks the complete final timestamp/identity stamp. No new payload
bytes are written or acquired while final work is pending.

A successful physical result carries the original snapshot's device, inode, byte
count and digest; it is not a Core Sealed/Commit witness. The existing payload
Owner still needs the original typed preparation and exact durable successor,
and Store publication needs its separate current authority/Policy/target checks.
Cursor retirement requires actual original writer stop and releases only cursor
transport. It never removes remaining aliases, resolves unknown acquisition,
returns durable Store capacity or finalizes a Run. Host reservation of the fixed
cursor/OS workspace and whole-process resource accounting remain separate duties.

The private final-file reader pins the original nominal completed final-name
cursor and opens only its same identity/generation without following links. The
trusted Host first confirms the original Core Sealed record, current context and
separately reserved descriptor/hash/chunk workspace. Python neither reconstructs
publication authority from a pathname nor treats a physical digest as a Core
payload-value proof. Reader descriptors, original file handles and allocation
areas share the existing root descriptor limit, including parallel readers.

Each read returns at most one configured bounded chunk. That exact chunk stays
retained and its offset stays unchanged while the original Core input borrow or
buffer cleanup remains pending. Returning the same chunk rechecks descriptor and
name generation without another read; copied chunks cannot release its custody.
The Host releases a chunk only after its same Core borrow and buffer have actually
retired. No whole-file input is retained by this reader. Current Core authority
must still be evaluated at the consumer boundary before transferring bytes.

Physical finish requires released EOF, original generation and the original
physical digest, then actual descriptor stop. Uncertain close keeps the same
handle, outstanding chunk and root/file pins; only original-descriptor stop
observation can finish transport retirement. An early transport close cannot
become a physical finish. Read/short-read/generation errors do not advance the
offset or become payload verification, Store installation or Run completion.
All named bytes and durable Store capacity remain with their existing Owners.
The Core payload verifier, current publisher and public Local/recovery assembly
remain separate integrations; descriptor/chunk limits are not aggregate process
memory accounting.

Original filesystem Sealed binding uses the existing completed Result Owner.
The record's request body and identity must match the payload intent issued from
that same live export, and its exact physical byte count and digest then pass
through `issue_durable_binding`. This retains the original value, schema,
ordering, codec and retention checks rather than adding a Python payload parser
or another value verifier. A merely prepared Sealed candidate, Opaque custody,
foreign request or changed physical content cannot acquire this binding.

The Local wrapper first reuses the original nominal preflight/Result and
revalidates current Run/Source authority, then checks the original publication
attempt. This is a read-only binding operation: it does not advance the record,
read or rewrite a payload, acknowledge a Store commit or grant publisher
permission. Physical generation opening/digest observation and trusted Host
Store/Policy/target authorization remain separate prerequisites. Parent Result
cleanup revokes the content facts even when a valid durable record remains.

## Original Sealed Result binding transport

The private ABI34 `actql_payload_binding_*` child pins a confirmed original
filesystem Sealed record, its revision and original publication preflight. Its
separately reserved output is limited to 65,536 bytes; the existing buffer Owner
accounts for staging, sealed output and physical copying. Core reconstructs the
original request and calls the existing live Result content-binding Owner,
which checks the exact physical byte count and SHA256 against the original
Result. Python transports the resulting contract without reconstructing values
or semantic fields.

Production and cached reads revalidate the original Run and Source account. A
prepared, opaque, foreign or changed record cannot supply this binding. A failed
production is not automatically retried. Pending cleanup keeps the same child,
allocation and parent pin; only successful cleanup retires the child. Closing
the original record waits for its children. This read-only projection does not
commit a Store, acknowledge publication, issue publisher permission or decide
Run completion. ABI33 artifacts are rejected by the current strict loader;
prior immutable evidence retains its original source and module identity.

## Bounded ordinary transfers

Private ABI82 restores bounded block transfers at the existing Python/Core
boundary. The ordinary installed Host uses up to 16384 bytes for each input,
output, Journal query/row and publisher-fact copy. This is physical transport
of the same original bytes, not another decoder, Owner or authorization path.
The same output/input reservation, fixed original VM and original scoped
reader/transaction remain retained. All existing current checks, full row
comparison, limits, publication facts and physical cleanup rules still apply.

Core obtains only a source-pinned wasm32 payload offset through a private
`#borrow` entrance. Python accepts only the same entered instance's exported,
nonshared fixed memory, checks the complete bounded range, copies synchronously
and checks original currentness/loan identity afterward. No address or view is
public, retained beyond copying or used as a Run, grant or cleanup identity.
An incomplete transfer refuses without caching a partial output. The original
constructor reserves the bounded Host temporary and the small-output overlap
before allocation; the original wire limit, pool and parent remain unchanged.
Insufficient backing refuses instead of omitting that charge. A failure retains
the same original ticket and cleanup duties; no physical ACK follows from
copying bytes.

The separately selected raw diagnostic facade retains `fill`, `byte` and
`read_packed`. Ordinary input/output use `fill_block` and `read_block`; a refused
block never falls back to scalar transfer or an older module. This changes no
wire, CID, schema, pool allowance, fuel or Run/Read law. The block-size bound is
a transfer bound and is not a claim about whole Python/SQLite memory or normal
latency.

The SDK delivery encoder consumes filled physical byte fragments through the
original input loan. Fragment boundaries may split a UTF-8 scalar or a row.
Only the delivery entrance can use the filled-byte view. It leaves the original
structured input seal, source and wire access checks in place. Common retains
framing and EOF/digest validation, and the original sink acceptance and stop
paths still govern advancing and retiring the physical reader.

### Original finite-policy metadata

The existing admitted finite-policy Owner retains its checked request and
dependency identities alongside a fixed digest of its constructor-owned body.
The live SDK read binding projects Run correspondence and dependency metadata
together. It does not readmit the same unchanged canonical policy for each
current-read boundary. The retention Owner supplies its already-admitted read
endpoint directly. Current Account, selection, availability, Store, grant and
publication-view checks remain separate and execute at their existing stages.

The exposed body may alias mutable Host/FFI bytes. Each typed projection bounds
and hashes the actual current body against the original private digest. Changed
bytes use the unchanged raw structural validator and dependency decoder; the
baseline is never refreshed. Independently admitted equivalent request and Run
identities preserve value-based correspondence. No second policy body or parsed
tree is retained. The fixed digest, record references and hash scratch remain
within the existing backed guest VM and unchanged linear-memory maximum; this
is not a new operation reservation or a larger transfer allowance.

### Saved delivery precommit

The original Saved payload record and allocation are the leading rows of the
first-delivery staged comparison. One bounded read returns these rows and the
exact seven staged successors. The guest validates the selected payload before
consuming the successors. Physical COMMIT still provides the outcome.

Terminal proposal preparation reobserves the selected physical reader before
the guest checks the current Source and Sealed rows. The terminal precommit
still checks the staged successors before the physical write can commit.

### Bounded live capture

The computed publication advances through completed Result snapshots and the
captured Run with one shared work budget per inspected read. The terminal
slice finishes that same capture before reporting readiness. The worker
releases the reader and checks control interest between slices. Capture
readiness carries no Store commit or delivery acknowledgment.

### Closed original reconciliation preparation

The ordinary live publication lookup keeps its original Request checks at
the entry and exit of the one inspected Store read. Between them the raw
row transfers check that same reader, transaction, original publisher loan,
and retained File facts. Core still admits the index and dependent contracts
at their existing boundaries. The physical observation is discarded before
any worker handoff. Precommit authorization and recovery keep their original
checks.

The live publication lookup projects the two original dependency addresses and
exact-index mode in one fixed-size output. The host fetches both contract bodies
in one bounded statement inside the original read transaction.

The nonsaved `OriginalStoreReconciliation.prepare` path has one fixed read-only
Store driver. It accepts the original reconciliation Owner, not an arbitrary
consumer or work callback. Its fresh transaction preserves the existing four
row reads, their order and cumulative query/copy limits. All payload-binding,
completed-reader and publisher authorization stages still run. Saved readers,
generic inspectors, projected writes, COMMIT and subsequent reconciliation
stages keep their separate observation boundaries.

Only the standard original Host, genuine Wasmtime exports, original publisher
port and completed payload readers can enter this driver. Definition-time
method and helper provenance and the finite export inventory are checked before
entry. Unsupported customization selects the legacy route before admission;
a changed or failed admitted phase cannot fall back, requery or replay.

The phase borrows only physical DATA observations from the same installation,
Store transaction and completed-reader originals. Full checks surround entry,
every callback or unknown import, and return. Those checks include metadata
fences, capacity originals, the installed file graph and completed-reader
identity. Interior checks retain exact object, operation, thread, connection,
transaction and statement identities and sticky failure. Literal bounded SQL
prevents parameter adapters from becoming an unobserved callback. No original
snapshot is rebased, and no successful observation becomes later authority.

The original current Owner funds the fixed receipt, definition records,
reader pins and construction overlap before admission. The phase retains at
most eight completed-reader facts, seven metadata inputs and one current
projection output. Issued callbacks remain pinned until actual Core retirement;
cleanup callback success is not its acknowledgement. The existing QueryFailed
reporting continuation retains its original inputs and error, without resuming
successful preparation. Finally-based retirement removes the phase before the
original read transaction closes, including on refusal or interruption.

### Bounded Journal row exchange

Private ABI87 replaces the small-step Journal row transport with two bounded
imports. `journal_query_header` receives the original ticket, mode and bounded
namespace/key ranges, executes the existing physical query once, and writes a
16-byte little-endian header: unsigned 32-bit key length, unsigned 32-bit body
length and the exact nonnegative signed-64-bit revision. A confirmed miss is a
distinct result and retires only its successful transient query state. Malformed
or failed observations never become absence.

Core then allocates its original exact-sized key/body destinations and calls
`journal_copy_row` for that same retained row. The Host checks the same physical
input, reader, ticket, row and fixed memory, copies in pieces of at most 16384
bytes, and checks each complete write and original identity before proceeding.
Only a complete successful copy releases the transient query. Header readiness
and one-shot copy state prevent reentry or replay after partial copying. Failure
keeps the original transfer record and parent loans available for their existing
explicit cleanup; cleanup does not acknowledge a query or durable write.

The physical helper keeps its current observations before the query and after
the completed exchange. Actual Store queries, complete row/EOF observations,
query/copy budgets, Account decisions and cumulative work/fuel remain unchanged.
The header, bounded block and transfer controls are charged by the existing
Journal/current reservations before use. No maximum-sized row preallocation,
new execution Owner, authority cache or fallback to an older artifact is added.
The source-level foreign declarations borrow each request, header and output
buffer for the entire import. Their compiled ABI remains bounded wasm32 offsets
and lengths. Extracting a pointer in a shorter borrowed helper would not keep
its backing array alive until the later import; generated bindings therefore
recognize only the explicitly declared, bounded borrowed-buffer parameters.

## Physical publication metadata transactions

The separately selected raw diagnostic ABI retains the ABI81 transport of up to
seven original output bytes per nonnegative
Int64 scalar. The same instance nonce and original buffer handle are retained;
each selected byte passes the existing Buffer Owner guard. Count, position and
closed/foreign access still refuse without exposing a partial scalar. Python
unpacks only into its already reserved bounded destination and retains the same
output loan through complete copying and physical cleanup. This changes no
wire bytes, parser, authority, pool allowance or per-operation fuel. It exposes
no raw address or memory view and supplies no legacy-module fallback.

The focused raw Wasmtime consumer also checks the external signed Int64 ABI
with independently authored UTF-8/CRLF bytes and a packed value above 2^53.
This unmetered diagnostic establishes neither ordinary Run funding nor a
physical cleanup acknowledgement.


Fixed identity fields use the existing output Owner with their original 71-byte
SHA-256 CID or 64-byte index-key bound. Full contract bodies keep the existing
one-MiB envelope. Both field loans and their physical copies remain retained
through the synchronous Store consumer; a refused reservation or cleanup keeps
the same original children. The bounded scalar constructor does not enlarge
the pool, reduce a charge, grant a read or replace the current original view.
Its declared bound accounts for the actual field and refuses a larger produced
wire. Private ABI80 adds this constructor while retaining the original full
body constructor and all existing parent/current/borrow checks.


The installed Python Host can attach one opaque metadata batch to several
original payload records with `LocalByteStore.compare_exchange_many_attached`.
The existing SQLite byte Store checks every original record's exact bytes and
physical generation, and its exact capacity reservation, after the same
`BEGIN IMMEDIATE` and before any metadata replacement. A missing or changed
original, reservation or expected metadata generation prevents the entire
batch. Original payloads and reservations are not advanced or released.

Core full-chain validation, original Store binding, and current publisher
authority remain prerequisites owned by their existing Owners. This physical
transaction does not parse a contract, decide publication, or assert a Run
state. A lost commit acknowledgement is propagated without repeating writes;
the caller observes exact successors and lets the original Owner decide the
meaning. Retained caller bytes
and SQLite workspace require their existing Host reservations.

The exact successor of an opaque metadata batch is observed with
`read_exchange_many_attached` under one SQLite read transaction. All original
payload bytes, generations and capacity reservations share that snapshot with
all metadata reads. The method returns the complete exact batch or an unmatched
observation; it never emits a partial prefix or converts a missing/later record
to an absence proof or retry permission. Invalid retained bytes are errors.
Only successful read-transaction cleanup exposes the observation; failed
cleanup retains the original Store handle as pending. Current authorization and
Core interpretation remain separate, and physical process-restart readback is
not proof of restored Run state.

## Local publication authorization

The private `actql_publisher_*` child uses the checked publication preflight and
the original borrowed Store input. Installation grants nothing. At Request,
Commit, and ReturnCommitted, `PublicationPublisherPort` checks the admitted
Request, Attempt, Store, and any required index. Common applies the Local
namespace rule to that typed authorization fact. The Wasm guest calls
`publisher_current` before and after the decision to check the physical fence.
A ReturnCommitted authorization grants permission to return the confirmed
index. The Store acknowledgement and public Run completion retain their own
checks.

The Local supplier retains the original admitted Account configuration body;
its configuration CID must equal the original request's publication policy CID.
The request's target must equal the original private Store authority. Core
evaluates the original Run principal and connection with resource `run` and
operation `publish`, independently of its submission tuple. Both the retained
Account and the current Account must allow publication. The current Account is
reevaluated before and after every callback. A newer Account never replaces the
original policy CID or fills missing original custody. The physical callbacks verify the current Host fence. A
previously committed index with a different attempt remains eligible for the
existing full-chain validator and `return_committed` scope check.

For live effect-free Compute, an insert-only collision on the final
`public_index` entry is a definite outcome only after the original SQLite
write has rolled back. The physical Store must have observed a different
canonical pointer on that exact key. Inside the existing before-lookup Read,
`actql_publication_admit_index_conflict` passes the outcome to Common on the
same pending publication and publisher. Its later lookup verifies the original
Request, the stored Attempt and the committed index before the existing
`return_committed` check. A COMMIT reply loss or an unconfirmed rollback stays
with the original cleanup and recovery path.

Budget refusal and failed current checks propagate through the existing
statuses. Success is 0, denied publication is -35, revoked current authority
is -32, and missing original custody or physical callback failure is -36.
Original policy or target mismatch is invalid material (-31). Each stage
authorizes independently.

Parent close waits for the child. Child close blocks new checks immediately,
then retries existing buffer cleanup and the same original input borrow stop.
Cleanup failure retains the original child and reservation. Neither close nor
permission checks submit, execute, resend, or cancel a Run. Remote-only import
has no additional engine dependency. A private bridge and strict caller compile
are distinct from actual Wasm execution, durable Store publication and wheel
acceptance.


## Ordered publication storage windows

The completed publication provides its exact original commit view, index
and current Run/Source access. The physical writer requests the next ordinal
through `actql_publication_commit_export_produce_storage_window`. Common
selects the original contracts in storage order, the Result schema
occurrences in order, then the final scoped index pointer. The read-only index
key export provides lookup coordinates independently.

The binary response carries the starting ordinal and row count as two
little-endian u32 fields. Each row carries its kind, UTF-8 key length and body
length as three little-endian u32 fields followed by the exact key and body.
Kind 0 is a publication contract, 1 a Result schema and 2 the public index
pointer. A contract window contains at most 16 nominal rows. Schemas and the
final pointer each use a separate window so the original currentness and
physical refusal order can be preserved.

A call with output handle zero measures the exact UTF-8 byte extent without
staging a body. The caller reserves that exact extent, then supplies the
same publication and ordinal with its original output handle. Framing
bytes have a separate bound, including when one row uses its full body
allowance. The physical adapter lends one window to the same SQLite writer
and returns its transfer loan before obtaining the next ordinal. A change of
ordinal on a produced loan refuses with -33. Current refusal and explicit
cleanup retain the existing parent/child responsibilities. Python decodes
the extent and the physical key and bytes. It does not issue a contract,
grant or acknowledgement.

Each row's insert or exact existing-byte check, final pointer conflict,
physical COMMIT and original scope return remain necessary. Recovery
observes the same original proposal after an unknown COMMIT response.

## Original submitted input preparation

Private ABI46 adds preparation kind 3 for the existing SDK submitted-intent
envelope (`kind`, `input`, `parameters`). Core retains the original
`ClientSubmittedIntent` together with the exact `LocalPreparedInput` produced
from that envelope. Run preparation and restoration require that same nominal
prepared input; a separately prepared document cannot replace it. This is input
preparation custody, not durable Submission admission or permission to dispatch.

Structured Program input uses the existing JSON frontend. Query input selects
the existing explicit SQL or AQL-text frontend and preserves its original text,
parameter declarations and supplied bindings. Missing bindings and explicit NULL
remain distinct in the existing Checker. The installed Local profile rejects
other query formats before preparation and does not try another format. No
Source, Compute, Model, Effect or persistent Run operation is started by this
preparation. Earlier module ABIs are rejected by the strict installed loader.

The shared checked-binding validator is the original Native journal's pure
request/prepared/compiled/definition check, reused by Local. Native still owns
its original admission transaction and issuance count; this extraction neither
acknowledges persistence nor grants publication authority.

The original Native submitted Run admission codec is shared with the portable
Host. It preserves the exact `admitted_revision` decimal Int64, original
request record and Run definition CID; decoding requires the same canonical
bytes. The Native journal continues to check the original epoch, intent, Run
record and current authority inside its existing transaction. Parsing these
bytes alone does not establish that transaction's commit or a dispatch permit.


The shared physical journal encoders preserve the existing Native Run row and
submitted-intent row bodies, field omission, Unicode values and byte limits.
The submission epoch Owner supplies the original reference wire, and the
checkpoint and policy Owners supply their original serialized bodies. Encoding
these fields is not admission, a transaction acknowledgement, current authority
or a start permit. Native readmission still validates those original records,
relationships and canonical bytes; its count, epoch and transaction fences are
unchanged. The portable physical adapter must retain those same obligations
before exposing any accepted Submission or Run.


The physical byte Store can fence an original admission batch with exact epoch,
configuration and issuance metadata bytes/generations in the same SQLite
transaction. A count row that is replaced by that batch is checked against its
original preimage before COMMIT, then against the exact successor during
read-only lost-acknowledgement lookup. Other originals remain unchanged. The
installed Host holds Core before Store and separately reserves the retained
projection and SQLite workspace; its current typed port is checked before the
transaction work, before COMMIT and before exposing a successful reply. A fenced COMMIT failure or current-port
failure after COMMIT raises `LocalStorageCommitUnknown`, preserving the same
Store cleanup handle and original cause. It cannot be reported as a pre-write
refusal or permission to repeat the batch. Query and cleanup
failures are exceptions, never unmatched/absent results or replay permission.
The adapter only returns physical generations/raw bytes. Existing Core Owners
still validate original identity, admission, publication and execution facts.

The shared SubmissionReference codec preserves the original Native token
shape, canonical reference bytes and typed nonce identity. A syntactically
valid authenticator is not HMAC authentication. The physical Host still verifies
the original durable key, clock and epoch in the same admission transaction.
Native authentication, journal readers, count custody and transactions remain
separate from this pure codec.

The Local submitted-row preparation binds the exact nominal submitted
preparation to its original checked Plan, request, current Account permit and
context. It compares the retained preparing row with the original encoded
intent and reference before projecting the initial Run row and ready candidate.
It cannot prepare a ready row again, replace an equivalent preparation, or use
a foreign or expired reference. These opaque projections perform no I/O and
prove no COMMIT, accepted Submission or start permission. Before adoption, the
Host must validate complete original journal/count custody, current epoch
authentication and the same physical transaction, then readmit the actual saved
rows through the existing Owners. A lost acknowledgement never authorizes
repeating the candidate writes or reconstructing a new Run.

Private ABI47 projects the original submitted-row candidates through the
existing material output family. Its separate reserve entry binds an original
Run, current Account configuration and input buffer containing the original
reference, retained preparing bytes and observed epoch clock. Ordinary material
kinds remain closed at 1–5. The new entry retains the original submitted
preparation; it does not pair a copied intent with an unrelated prepared Plan.
Core emits physical keys and raw preparing/initial Run/ready candidate strings
using the shared original codecs. The same existing one-MiB output reservation
accounts for transfer and Python destinations before encoding. Encoding or
cleanup refusal does not release the original handle prematurely.

The candidate output closes before returning its input borrow. Cleanup failure
retains the same output, Run, current configuration and borrow for retry;
successful output retirement is not repeated while physical reader stop is
pending. New reads/production of a retired output are refused. No operation
admits a Submission, persists a Run, reserves dispatch, starts Compute, cancels
a Run or commits publication. The Host must still connect the complete original
issuance/count inventory, authenticated epoch, same-Store transaction and actual
saved-row readmission before exposing a public accepted operation.

The shared original Run-row decoder validates the closed retained shape,
request identity, Run Definition and exact canonical row bytes. Its result is
an encoding record, not a retained Run or admission proof. Native readmission
continues to validate Policy, Effect and Checkpoint originals with their
existing Owners, including the original Definition and Effect ledger scope,
then re-encodes the complete admitted record. The shared issuance-count reader
preserves the original canonical decimal syntax and finite profile. A valid
count is not evidence of complete registration: the same Store transaction
must still scan every original row and validate all custody relationships.

The physical Store's inspected batch forwards Owner-selected namespace/cursor
reads synchronously under the same SQLite transaction as the original metadata
fences and CAS. It copies one original row at a time, preserves raw keys,
generations and bytes, and distinguishes the observed physical end from query
failure. The existing record and cumulative copy limits include repeated reads.
A captured reader cannot outlive that transaction or be used concurrently or
recursively; swallowing a query, current-port or consumer failure still aborts
the batch. The Host accounts for Core inputs, retained originals and SQLite
workspace and returns the same transfer loans before requesting another row.

Lost-acknowledgement inspection checks the exact original write successors and
untouched metadata, then forwards saved inventory rows in that same read-only
snapshot. It performs no write or replay. Core must validate complete required
inventories and readmit the actual saved records with their original identities
before an accepted operation can be exposed. Neither a count match, a partial
scan nor the physical callback's return value supplies that evidence. Cleanup
failure retains the same Store transaction; attempted-COMMIT uncertainty keeps
the original Store handle for lookup instead of creating a replacement Run.

The shared submitted-row decoder preserves the original Native reference,
unchecked intent, preparing/ready shape and exact Int64 admission revision. A
decoded ready field is not an accepted public operation. The original retained
relationship validator binds its Reference authority/caller, Request intent,
Run Definition and admission revision to the actual retained Run. A later Run
revision preserves the immutable earlier admission; an expired epoch can still
identify retained history without granting a fresh admission or resend.
Native keeps its actual Run reader, nested original validators, complete
inventory scans, authenticated epoch and SQLite transaction around this shared
validation. Its original codec test adapters are test-only.

Local validation additionally binds observed physical keys/generations and
saved rows to the exact nominal submitted preparation and checked Plan that
issued the original candidates. A changed submitted intent or a merely equal
preparation cannot acquire that relationship. This returns only a relation
check: nested originals, complete same-Store inventories, current authority,
authenticated epoch and physical COMMIT still require their existing Owners.
The returned Unit is not an acknowledgement, start permit or public Run state.

Within one synchronous publication-binding relationship check, the private
submitted-row helper returns its first decoded Run encoding and original
metadata after all existing relationship checks succeed. The public validator
still returns only Unit. Publication binding consumes that same typed result
for its cancellation, Checkpoint and Effect-original refusals instead of
decoding the identical bytes again. No callback or physical operation occurs
between those uses. Each later observation, changed row or CAS successor runs
its own relationship check; no row/revision cache or new proof input is added.
Current authorization, exact prior/successor comparisons and physical COMMIT
remain with their existing owners.


## Original saved-journal physical port

The selected private image uses the original scalar Journal scan and exact-row
requests. A Saved read compares every retained key, revision and complete byte
body in its original Store snapshot. Original typed current checks enclose
each physical query and transfer; no encoded equality packet or retained
comparison result supplies later currentness or permission.

Within one borrowed SQL reader, request blocks and copies of its already-read
immutable row use the Store's private frame check. It checks the exact reader,
active lifetime, original thread, non-reentrancy and latched failure; it observes
no current fact and returns no permission. Scalar diagnostic readers without
this port retain their full current checks. Actual queries still check the
original current before and after I/O, and the Core row consumer checks its
typed current before and after the complete transfer. File, settings, epoch,
Account and authorization checks remain at those protected boundaries. No
frame, row or successful decision survives the enclosing reader.

The actual Store reader encloses the Journal's required current observer in
its existing query and returns bounded immutable row DATA directly. Complete
SQL metadata and original physical-current checks run before physical read and
before returning that DATA. No external consumer runs between those checks:
the Journal only validates and packages the row for its existing ABI transfer.
The generic `read` and `scan_after` paths retain their arbitrary consumer and
all three fences, including the separate post-consumer check. Only callback
identity suppresses an adjacent duplicate observation already performed by the
same fence; a different observer runs separately at every boundary. A private
reader without the direct port keeps the original outer before/after checks.
Neither shape returns bytes after a latched failure, changes query/copy bounds
or turns a physical miss into a semantic absence fact.

The installed Host's own adoption/settings inventories use a closed bounded
comparison in that same reader. At most nine sorted original key/body pairs,
revision zero and the trailing absence query must match. No row escapes and no
caller-supplied consumer runs between queries. The exact stdlib SQLite adapter
with the same required current observer groups physical file observations before
and after that entire comparison; every row still checks the original transaction,
main/TEMP schema, metadata, failure latch and cumulative query/copy bounds.
Current callbacks remain non-reentrant, and even a swallowed callback failure
refuses before the comparison returns. Both complete inventories still run
before and after protected Core work. A reader without the closed port retains
the direct per-row port; absence of both ports refuses. Independent physical
adapters and distinct current observers retain per-query physical fences.

The synchronous publication-observation caller advances its original Owner in
finite 256-unit quanta instead of reopening the complete inspection every 16
units. Each advance keeps a fresh before/after current frame and the same original
response, publisher and file facts. Core caps the quantum at the remaining
cumulative work budget and retains failure/cancellation and cleanup state; the
caller neither refreshes fuel nor finishes before Core reports readiness.

Within that same live reader, the exact stdlib SQLite adapter can retain a
completed immutable metadata-fence observation. Reuse requires the same
physical adapter and connection, unchanged original transaction sequence and
actual main and TEMP schema versions, plus SQLite's unchanged total row-change
count. Both bounded schema-version PRAGMAs still run before and after every
mutable current observation; they are counted separately from metadata-row
queries. TEMP can shadow the physical table without changing the main schema
version or any row, so the two schema observations must come from the same
original connection and transaction. DDL is never inferred absent from
`total_changes` alone. A schema/transaction/connection replacement refuses, and any row
change requires complete metadata validation again. Savepoint rollback does
not reset SQLite's total-change count. Another reader starts without an
observation, and physical suppliers without this exact port keep full checks.

Every physical/current callback still runs, including file/settings/epoch and
Account checks. The typed original-current query uses that same immutable
metadata observation at both physical query boundaries, each with fresh complete
snapshot and mutable-current checks. Its actual physical row is always read;
raw readers and other physical suppliers retain complete metadata-row reads at
their respective query and consumer boundaries. The
outer read/write and precommit fences remain complete. Copy/thread/reentry, retired transaction, callback or
schema-probe failure poisons the same reader. There is no current/Allow cache,
new owner, retry, changed bound, Native ABI, or persistent snapshot token.

The standard original operation metadata callback joins its adjacent current
and required-frame fence checks in one complete observation of the same reader.
It accepts only the captured original current callback and retains the complete
raw/cleanup path. A synchronous submission produce/read handoff likewise uses
the producer's postvalidation as its transfer prevalidation, then validates
again after copying. Standalone methods keep both their original checks. A
failed producer, current or copy leaves the same output/input loans for cleanup;
neither composition caches a grant, refreshes fuel or repeats uncertain work.

One closed six-row delivery proposal validates its locked original Reader
facts around the complete synchronous projection group. The existing Store
owns all six uncommitted CAS writes, then invokes the independent precommit
current/Account/producer checks; COMMIT occurs only after the enclosing
inspection returns. A changed file or failed ordinal therefore rolls back the
whole group. A failed COMMIT still retains the same Unknown attempt and child
cleanup responsibility. No fact observation is reused by another transaction.

### Closed Guest current observation

The Guest current record keeps the original Account bytes, adopted material,
Store, filesystem generation and immutable adoption row. The Guest supplies
the selected raw adoption body to a single physical callback on the original
Reader. That callback checks the exact singleton, including the key, revision
zero and raw body. The Guest checks Instance liveness and compares the original
Account, bytes, material, row, Store value, generation and record state across
the callback before projecting the typed observation.

Common validates the complete observation and evaluates Account Allow or Deny
for each protected operation. A failed first physical confirmation retains no
row. The existing Instance, current record and buffer owners retain outstanding
cleanup responsibility until the original acknowledgments arrive.

### Consumed installation preparation readers

After the original Host binding has completed its own admission and actual
initial inspection, the same Installation may retire an earlier completed EOF
reader only when its later live Host pin has the same root/name and complete
original physical snapshot, including device/inode, size and digest. Both
original descriptors are physically observed before retirement; the same Host
pins recheck their complete current, including named installation roots, Store
generation and retained files, after the old descriptor closes. The pin keeps its own
original body and descriptor, and every subsequent current still observes it.
This removes a consumed physical preparation read, not a current or Account
check, semantic original, file, immutable byte body or resource reservation.

Unmatched preparation originals remain in the Installation's original reader
list. Ambiguous, copied, foreign, closing or changed pins refuse. Failed or
uncertain close retains the same original reader and pending Installation;
only its existing explicit cleanup may observe that same descriptor again.
Successful close removes exactly that old reader from the existing cleanup
list before post-close observation, so a later refusal keeps all remaining
pins and owners without reopening or double-closing the old descriptor. Saved
files, Store state, canonical material and existing conservative bounds remain
unchanged; there is no replacement pin, authority or cleanup owner.

### Original file observation groups

An original saved reader retains the immutable EOF digest/snapshot value it
already returned. Every later observation still validates its original reader,
root, descriptor and named file before returning that same DATA. It rechecks
any expected generation and digest; mutation, replacement, invalid/closing or
incomplete readers cannot obtain a successful observation from the retained
value. No file/current permission, successful policy or live FD observation is
cached. There is one immutable metadata value per bounded original reader,
aliased by existing Host pins rather than reconstructed for each observation.

Within the existing FileRoot lock, a read-only group observes the directory
before and after all selected original file members. Each member still checks
its exact registered reader, FD, named file, device/inode, size, nanosecond
mtime/ctime, mode, owner and bound on every invocation. The sequence has no
callback, await, read or write. It is a bounded sequence of physical observations,
not atomic filesystem state, an authority grant or another cleanup owner.
Directory/member failure retains the same descriptors for existing cleanup.
Known copied/foreign/duplicate/closing inputs refuse before physical stat.

Host pins use that existing-root group for their complete original member set.
Installation root-path checks remain unchanged; only consecutive original
readers of the same root share the directory checks, preserving their order.
Store generation, settings/epoch, all mutable current checks and protected
query/commit boundaries remain independent. File descriptor limits and original
Host workspace still bound the retained readers and metadata; no replacement
file, new resource allowance, resend or automatic cleanup retry is introduced.

### Initialization component observation

The synchronous initializer performs its complete selected runtime/provider
byte and digest observation after native loading and before Config/Engine
construction. It retains at most those two original read-only descriptors
through the immediate loaded-symbol comparison, then closes them through the
existing one-shot descriptor carrier. There is no intervening native call,
callback, await or new authority. A standalone linkage check owns its own
identical bounded observation; later initializers never reuse it.

The selected image descriptor is bound to the original component's exact
filename, byte length and digest before capture. Its existing bounded reader
still reads and hashes the complete actual file before returning immutable
bytes. The resolver compares that same descriptor instead of hashing those
unchanged returned bytes again. This does not bypass the separate unsafe
Engine/image entrance, native-load checks or standalone diagnostic predicates.

The scope binds the same original recipe and exact runtime path. Before and
after the thirteen address comparisons it checks the retained FD and named
regular file against the original device, inode, size, nanosecond modification
and change times, mode and owner. Replacement, symlinked provider directories,
mutation, foreign/copy/retired scope, or mismatched imported addresses refuse.
The full load-boundary digest, selected library names and ABI/symbol checks
remain independent. File identity does not issue current permission or prove
that code has loaded, linked, executed or retired successfully.

The original initialization scope closes both selected descriptors on success
or failure. An unconfirmed close keeps that same descriptor carrier plus the
original validation and cleanup causes; no descriptor number is retried or
reopened. Initialization failure retains the existing Core/holding cleanup
owner. There is no cancellation permit, persistent path/mtime cache, global
memoization, image cache, new capacity allowance or successful grant retained
past this read-only sequence. Per-file open/hash-byte counters are diagnostic
components and remain separate from uninstrumented Run/Result/Saved timing.

Private ABI 48 connects the original complete journal inspection to a trusted
same-Store physical port. The Core sends a bounded namespace/key request for
`scan_after` or exact `read`; the Host returns the actual raw key, Int64 revision
and bytes, confirmed end/NotFound, or a query failure. It does not choose the
inspection scope, interpret authored rows, compare Run identity, or manufacture
an accepted/committed result. The original Reference, checked preparation, Plan
and row projection remain nominally bound through the existing Owners.

The installed Host holds Core before Store and calls inspection inside the
original fenced SQLite transaction. Epoch authentication, original configuration
and count fences, and the trusted current port remain Host obligations. Current
Account authorization is evaluated by the existing Core Owner before/after the
inspection and before reading the observation. A callback shape alone cannot
authenticate a malicious physical supplier. The port is private Host assembly,
not a public Client permission option.

The buffer Owner reserves the query collector and bounded row-copy allowance
before callbacks allocate it. An original material and its input borrow remain
live until this child closes; parent material/configuration and pool close are
refused while the observation owns them. Query exceptions, Wasm traps and failed
cleanup retain the same ticket/handle/reservation. Cleanup is explicit and
retried through that owner; no transaction, Submission or computation is resent.
SQLite/parser workspace and other concurrently retained inputs still require
their existing separate reservations. This port's finite collector allowance
is not a claim of complete global memory accounting.

The ordinary installed Host separately selects at most 16,384 namespace or
publication queries per inspected transaction. This work ceiling includes
repeated exact reads and end probes; it does not increase the Store's 1,024
persisted-row capacity, 1 MiB row bound or 8 MiB cumulative-copy bound. The Core
may validate the same saved original at several stages of one observation, so
persisted row count is not a bound on that operation's query work. The existing
outer operation fuel remains independent. Exhaustion latches the same failed
transaction and refuses CAS; there is no budget refill, reopened inspection or
resend within it. Private callers that omit the work selection retain the old
query ceiling equal to their configured row count.

The first connected profile validates Effect-free, checkpoint-free saved rows
and a completely observed empty cancellation inventory. Missing custody is not
initialized. Nonempty cancellation, checkpoint or Effect-original paths are
explicitly unsupported until their original validators are connected; their
obligations are never omitted to report success. Full Run, Effect-response,
Receipt and submitted-intent inventories remain mandatory. The observation
keeps the original immutable admission revision separate from the observed Run
and Submission revisions. Preparing and unresolved history remain distinct.

Successful private inspection is neither a COMMIT acknowledgement nor dispatch,
physical-start, retry, publication, Result-read or resource-release authority.
Store ACK, the public Local Client, restoration and externally installed wheel
acceptance remain separate required product connections. The raw diagnostic
retains its 100M lifetime fuel; the ordinary Host uses the operation policy below.
Existing capacity bounds are unchanged. Earlier private ABI modules are refused
by the loader and installed manifest; no repository/Node/CLI fallback exists.

## First-adoption bootstrap metadata

The private ABI49 `actql_bootstrap_*` output calls the existing Common product
factory with its packaged source-free assets. Its closed input contains only
`configuration_root` and `observed_at`. The bounded output carries the five
original Account/retention/Store/Result Policy bodies plus the original checking
environment and the existing Compute configuration. It contains no authority
scope, permission, adopted state, Run admission or durable acknowledgement.

Reserve accounts the existing 1MiB collector and both physical copy allowances
before the factory copies anything. The original input stays borrowed through
producer refusal, interruption and cleanup. Raw buffer/parent close and pool
close refuse a live bootstrap child. Output cleanup succeeds before its input
borrow is returned; failure keeps the same handle for explicit cleanup retry.

The trusted installed Host uses this metadata only for explicit first adoption.
Reopen, attach and resume restore the saved originals and never regenerate their
policy, expiry or identity from current defaults. Installed component selection
remains lazy, exact-cohort and exact-ABI. The raw diagnostic retains its 100M
lifetime fuel; ordinary operations use the policy below. Existing capacity
bounds and independent public Local/wheel/Store-ACK acceptance are unchanged.

Saved originals are read through the existing `LocalFileRoot` physical Owner.
`open_original` retains a nominal descriptor and the observed device, inode,
size and timestamp generation of the private, owned regular file. Reads use
one explicitly released chunk at a time, at the root's existing chunk limit,
with a maximum original size of 1MiB. Descriptor and original-name observations
are rechecked before and after each read and before a cached chunk is reused.
Unicode, line endings, JSON values and absent fields are not interpreted or
normalized by this port. The Host reserves transfer and retained-byte workspace
before opening; file size and descriptor limits alone are not global memory
accounting.

Short reads, changed generations and acquisition failures retain the original
handle for cleanup and supply no completed observation. Closing after input
cleanup stops that descriptor without deleting or rewriting originals. An
uncertain stop retains its chunk and root capacity; retry observes the same
descriptor without another close or open. Physical EOF/digest is neither
adoption nor current authority. The existing Common adopted/current material
must still validate the original Account and actual same-Store adoption row,
and publication requires its independent current publisher and durable ACK.

The same `LocalByteStore` retains its original database and parent-directory
device/inode observations. `observe_generation` rechecks private ownership and
those original generations without SQL, writes, adoption or replacement. It
can supply physical facts during the original namespace-reader transaction;
it neither validates that transaction nor bypasses the reader's thread, fence
and lifetime checks. Normal SQLite writes preserve file identity. Changed,
missing, public or symlink names fail without opening a replacement Store.
The trusted Host must hold the original exclusive root custody throughout;
this path observation is not an independent proof of a SQLite descriptor's
identity against an adversary controlling that root. The Common current port
still requires the actual original adoption row, saved settings/intent and
Account bytes and independently checks current authority. File/query failure
does not prove absence or authorize resending an unknown operation.

The Common original-material codec delegates the existing Native ordered
custody record encoder/closed decoder and configuration-selection encoder.
It preserves the original domains, field order, raw UTF-8, unsigned device/inode
values and 8KiB/64-node record and 8KiB/128-node selection limits. Native keeps
selection, current checks, locking, physical persistence and digest issuance;
its original wrappers retain their existing failure classification. Neither
encoded metadata nor a matching body/CID is a Host adoption or permission.
Python supplies physical observations to these codecs rather than defining
another scope/preimage or repairing saved originals with current defaults.

## Original adopted/current transaction frames

After observing every original file FD/name, root and Store generation, the Host
may consume the exact same frozen snapshot object retained by that reader.
Distinct snapshots still require their complete value comparison. Object
identity never bypasses the preceding physical observations, nominal ownership
or retirement checks and is not a reusable currentness result.

The borrowed namespace reader reuses shape and bound admission only for the
same immutable fence objects in the same admitted order. A newly constructed
outer tuple may hold those exact objects; equal copies, reordered members and
subsets still take the complete required-fence validator. Each call first
observes the actual current transaction and both schema catalogs. Successor
writes still prevent selecting the prior fence as current metadata. This
shares only immutable DATA validation, never a currentness or permission result.

Private ABI50 `actql_current_*` retains one original metadata input and one
physical query/cleanup ticket. Core chooses the `client_local_adoption`
singleton scan and validates its exact key, revision, original body and unsigned
device/inode through the existing Common adopted/current material. The physical
port must retain the actual same Store and original filesystem, settings, epoch
and transaction fences; neither JSON nor a callback shape authenticates a
malicious Host. This connection does not initialize or repair adoption.

The Host supplies its namespace reader only during `host_current_frame` under
the original transaction/thread. Every bind, scope production, length and cached
copy revalidates current, and the reader is detached even after failure. Current
scope metadata contains the original Account bytes and Core-issued Account and
authority-scope CIDs. It is neither Account Allow nor execution, Result read,
publication, durable ACK or retry permission. Reuse outside a live frame, through
another Store, copied loan, closing instance or retired buffer is refused.

The Python physical current callback checks exact retained file membership and
observes each complete source/state file group once per callback, under that
group's existing lock. The observation still includes every pinned descriptor,
the original root and Store generation. Membership checks do not read bytes or
issue permission, and return no token that can carry currentness to another
callback. The next callback observes the physical originals again; Account,
epoch, namespace and Core-loan checks retain their independent boundaries.

The original Host retains its bound current observer once and forwards that
exact callable through its inspected Store operations and Journal loans. A
namespace reader combines `check_fences` with that observer: each invocation
still completes the original current check between both SQL metadata fences.
Only the exact observer already invoked by that same reader is covered; a
distinct callback runs separately and must return no permission value. The
combined checker is required by the private reader contract; missing code is
refused rather than selecting another dispatch path. This retains no successful
observation across calls or transactions. Changed rows,
copied or expired readers and callback failures retain their original refusal
and cleanup duties; Account and publication authority remain independent.

The existing Store supplies this reader with `inspect_namespaces`, using a
read-only transaction and the existing bounded/failure-latched reader and
physical fence validator. It performs no write or COMMIT. Failed transaction
cleanup keeps the same connection pending; no partial observation escapes and
cleanup is not automatically repeated. Query failure remains distinct from
confirmed scan end and cannot prove absence or nonexecution.

The existing buffer Owner reserves output and raw query copies before I/O.
Output repeats the account string already present in the immutable input plus
two fixed CIDs, bounded by that serialized input's size plus 256 bytes. Separate
holding covers both 262KiB raw-row copies. Full close succeeds at output cleanup
before returning the original input borrow; failure retains the same ticket and
parent. No global memory, full Host adoption, public Local, runtime/wheel or
Store-ACK completion follows from this component connection. Raw diagnostic
100M lifetime fuel and original Root limits are unchanged; ordinary Host fuel
follows the operation policy below.

Private ABI51 adds `actql_run_install_current_configuration` for product
assembly. It uses the original live `actql_current_*` material and only the
retained namespace and original Result Policy setup input. The existing Common
Owner supplies Account and authority scope; its original Account CID is the
policy CID and its scope is the authorization context, matching the Native
product setup. Python cannot supply replacements for those CIDs or the Account.
The existing Result Policy Owner still admits the exact original body/CID.

The typed configuration retains its current parent and input. Parent close
rejects while configurations use it. Preparation, restoration, submission
projection, dispatch/start, Source-free Compute and publisher callbacks recheck
the same current material before protected work. Cleanup retains its existing
paths when current is unavailable. This configuration is not a Run acceptance,
publisher grant or Store ACK. The low-level trusted configuration entry remains
for existing private component/Host uses; product Local assembly does not use
it as a fallback. Public assembly and real runtime/wheel acceptance are separate
remaining connections.

Private ABI52 adds `actql_original_*` for the existing initialization,
configuration custody, journal custody and selected-settings preimages. Core
admits original Account bytes and emits original bodies/CIDs; Python supplies
bounded raw bytes and physical generations. Native delegates only the ordered
record encoding, retaining its original nonce, crypto errors, IO and current
checks. No original is repaired or reissued during restoration.

### Project and profile metadata

The same metadata family admits project configuration and profile selection
through `admit_client_project_configuration` and `select_client_project_profile`.
The retained input contains the original configuration wire or explicit absence
and the original profile override or absence. Core retains that same nominal
selection before fallible encoding; the eight-field locator projection is DATA,
not an installed Source, Model registration, permission or funding promise.
Python preserves the explicit `mock_catalog` locator and ordered task/answer
locators and performs no profile rewrite. The catalog locator uses the same
original file acquisition and retirement as the other project inputs.

The existing Core lock and bounded input/output loans cover this preparation.
A failed parse, copy or cleanup retains the same child; it is not prepared again.
Output cleanup and input-stop acknowledgement precede selection retirement.
Retiring the selection drops managed references and does not prove physical
Host, Store, Run or capacity cleanup. Profile installation must consume the same
retained original and still supply actual configuration/currentness and complete
constructor/continuation backing. It cannot recover that original from equal
serialized locator DATA. The intake has no authority or asynchronous callbacks.

The project metadata whitebox cases cover absence, original overrides, ordering,
foreign equality and retirement; Python loan cases cover immutable projection,
copy refusal and failed cleanup. They do not establish an installed Mock run.

### Named Local project preparation

The named sync and async Local `connect` entries capture the optional profile
and call the same private installed-factory assembly as `open`. `open` retains
its explicit Store-only selection, including Saved-first clients. Remote
construction and explicit signers retain their existing paths. A project is
neither an endpoint nor a source of signer, Account, permission or capacity.

The factory acquires the same installed Core before project IO. The Host then
retains the physical project child, exact configuration input, Core metadata
child and nominal profile selection before fallible preparation or Store
initialization. Referenced inputs use the same configuration directory and
original locator order; multiple roles selecting one exact path retain the same
physical member. Explicit `installation` wins; otherwise the original Core
`state_dir` is relative to the selected configuration, including discovery in a
parent directory. Merely copying locator DATA cannot install a profile.

The existing Host lock and cleanup sequence own these loans. Metadata retires
before its Core input, and the physical project child retires after its consumers
and installation and before the Core. Constructor failure returns that same Host
without re-reading inputs or initializing another Store. Uncertain physical close
retains its child through the original acknowledgement; coroutine cancellation
does not acknowledge it or cancel a Run. Project workspace and separate Core
input/output reservations cover the simultaneous constructor and retained files.

Fresh preparation observes the same physical group and retained Core selection.
The selected profile still needs its actual published or Mock environment and
executable owners. It cannot execute against the source-free bootstrap merely
because intake succeeded. Saved Run lookup/restoration continues through its
separate original-material path, without submitted preparation or profile
replacement. The physical worker binds the same narrowed original Run and
method before asynchronous work, independently of the requesting coroutine.

Component cases cover actual project/File/Store custody with explicit semantic
Core ports and public sync/async factory forwarding with an explicit Host port.
Their scope is distinct from an installed Mock/Effect/approval execution or
external ABI/distribution qualification. Existing typed consumers and canonical
interface declarations cover the same public profile option and private callers.

### Original project file inputs

`OriginalLocalProjectFiles` supplies bounded read-only physical input to the
same configuration preparation. It reserves its Core workspace before opening
directories or files. Its limits cover simultaneous raw, destination, text,
path and descriptor holding; the subsequent Core input and metadata loans are
separate. It does not parse project JSON, select a profile, install a provider,
issue authority or start a Run.

Project directories are ordinary read-only directories, distinct from the
private, exclusively owned Store roots used by `LocalFileRoot`. Reads retain
the same open parent and regular-file descriptors, original named generation,
size and timestamps. Bounded nonblocking acquisition refuses symbolic links and
nonregular files. A whole-group current check precedes returning retained bytes.
The nearest `actql.config.json` is selected only after observing its bytes;
each nearer acknowledged absence remains part of that original group. A new
nearer file, replacement, changed generation or unreadable input cannot become
an empty/default configuration or trigger parent fallback.

The installed caller owns this child and serializes it with the same Core lock.
Failed acquisition retains its original descriptors and workspace, and the
failed input cannot be read again. Cleanup uses the existing descriptor-uncertainty
rule: an uncertain close is observed, never repeated on a potentially recycled
descriptor. The original Core workspace acknowledges physical descriptor cleanup
before the retained bytes and references are dropped. A trapped reservation
keeps its original ticket until the same Core completes global cleanup; even
then, any still-held descriptor prevents a fabricated acknowledgement. This
cleanup does not cancel a Run, acknowledge Store durability or remove named
files. Actual POSIX discovery, generation, bounds and failed-close cases cover
this port with explicit Core workspace ports; they do not qualify installed
profile execution or the external Wasm ABI.

One output reservation retains its original input borrow. Output cleanup must
succeed before that borrow returns; failed cleanup retains the same handle.
`LocalHostFiles` pins exact saved descriptors and the original Store generation,
rechecking them before returning retained bytes. Acquisition or stop failures
retain the same physical handle for explicit cleanup. It preserves saved names,
Store and Run custody and does not parse JSON or issue a permission boolean.
Its raw-byte limits require the assembly's simultaneous workspace reservation;
they do not establish global memory accounting. Full saved intent/settings and
adoption validation, the public Client assembly and actual Store ACK remain
required beyond these metadata and physical ports.

`OriginalHostBinding` supplies the same saved originals to the existing
Common adopted/current material through a read-only SQLite snapshot. Trusted
assembly supplies the four original Core projections, exact source/staged
Account files, custody files and selected settings. The binding retains their
loans and checks their exact saved bytes; it does not issue those originals or
reconstruct their identities. The existing Common Owner still validates the
actual singleton adoption row, Account and scope and makes operation decisions.

The snapshot fences the original selected manifest/file rows at revision zero,
their complete namespace membership, and the physical epoch key/clock row.
Epoch observation performs no projection or clock advance. Explicit clock
progress is observed by the next snapshot; replacement keys and backwards
retained clocks are refused. Core, original File roots, then Store are locked
in that order. The query reader is detached at frame exit and cannot be reused
for protected work outside the snapshot. No fresh write transaction begins in
this read-only frame; existing pending-write confirmation remains separate.

Live close seals new work and keeps these loans until frame exit. Failed output
cleanup retains the same current/input/workspace handles. A reserve trap without
a returned handle retains its exact physical ticket and requires the original
instance's actual retirement; it cannot be repeated or called complete. Closing
this supplier does not cancel a Run, close the caller's Store/files or repair
adoption. Actual initialization, publication ACK, public Client/runtime and
installed-wheel acceptance remain required parts of the product assembly.

The same binding can lend its physical fences to the existing Store's inspected
CAS or successor-lookup operation. `fenced()` holds Core/File custody but starts
no transaction. The caller includes every returned fence in the original Store
operation and supplies `inspect_reader` within that operation's inspection.
The physical reader checks its exact original object, lifetime, thread and
required fence coverage before Core receives it. Copies, expired readers,
another Store or missing adoption/epoch fences cannot borrow current material.

Core's current frame exists only during the original inventory inspection;
its reader detaches before physical CAS/COMMIT. Precommit and postcommit physical
checks do not become Account Allow, publication success or a durable ACK.
Saved-row readmission and `return_committed` use a fresh original read snapshot
and the existing Core full-chain/publisher validation. COMMIT-after-ACK-loss
remains Unknown with the same Store; its exact successor can be inspected
without repeating the original CAS. Rollback failure keeps that original
connection pending and prevents a new frame until explicit physical cleanup.

Initial trusted assembly can acquire the empty DB through the existing File
Owner, bind its actual device/inode into the original journal custody, and
persist the initializing marker before opening SQLite. The physical Store's
`initialize_owned_file` consumes that exact exclusive empty-file handle once
while retaining the same root lock and writer for cleanup. It does not accept
a boolean, copied handle, renamed file, another directory or a later pathname
as a creation claim. SQL failure does not restore the consumed acquisition.

This entry creates only the existing physical schema. Epoch keys, settings,
adoption and original Core validation remain separate assembly obligations.
A reopened empty DB without that original acquisition cannot create a schema
or recreate lost keys. After successful SQL setup, the original writer cannot
resume payload operations and is stopped explicitly; uncertain stop retains
the same descriptor/root capacity. Neither physical schema setup nor the
one-time creation claim is Host adoption, Run admission or public acceptance.

`OriginalLocalInstallation` composes these ports for the installed source-free
profile. Only an empty private installation directory takes the first-bootstrap
path. Core supplies the seven configuration originals and original selection,
initialization, configuration custody and journal custody bodies. The physical
DB file is acquired and its initializing marker synced before schema/key IO.
Key, selected settings, initial counters and adoption are persisted together in
one physical transaction. Their existence still requires Common's actual
adoption/current validation before protected work; physical COMMIT is not a
Run, publication or durable Result acknowledgement.

Reopen never invokes bootstrap or updates policy/expiry. It reuses exact saved
bytes and rechecks the original directory, file and Store generations, marker,
settings membership and epoch custody. Missing/partial material or changed
Source/Result roots is unavailable, not repaired. Unknown initial COMMIT keeps
the same Store and originals; later reopen inspects them without repeating the
initial batch. Setup encoding, raw-byte/descriptor and SQLite workspace loans
remain held until their original cleanup succeeds. This assembly does not own
the Core instance, start Source/Compute/Model/Effect, cancel a Run, or constitute
the installed public Client/wheel acceptance gate.

The Client's private `_connect_local` route consumes the installed Host's
in-process operation/response port without constructing an HTTP endpoint,
token or network client. It fixes `mode=local`, `owner=local` and durable
connection selection; negotiation and every operation continue through the
existing closed wire validation and the same async/sync Execution/Result models.
Response collection, reader cleanup and failed-close retry share the existing
transport custody. An in-process exception after an operation begins remains
Unknown and never triggers replay. This route supplies no scope, Allow, status
decision or execution implementation. Installed factory/public `open`, original
Owner wire projections and the actual public runtime/wheel scenario still have
to connect before this is a delivered Local Client.

Private ABI53 exposes the original saved admission through
`actql_journal_admission_length` and the existing reserved buffer transfer.
The existing retained-Run validator's nominal inspection is held with the
actual same-Store snapshot; definition namespace, request authority scope and
immutable admission revision come from those originals. Preparing/missing
observations cannot issue this view. The full Int64 remains in the journal; an
unsafe public JSON revision is refused rather than rounded or replaced by a
later Run/control revision. No wire/schema version or identity preimage changes.

The original current/epoch/configuration frame is checked before producing or
reading cached admission bytes, and after production/physical copying. Python
attaches only the original same-Store reader for that call and detaches it on
all exits; exceptions and cleanup failure preserve the same parent/ticket.
This read-only transfer issues no new admission, COMMIT ACK, dispatch permit,
publication or Result. The durable Host's actual saved-row observation and
current authority are separate from its write candidate and later control
state. Installed public Host assembly and wheel acceptance remain separate
from this private bridge.
# Original submitted-intent append projection

Private ABI54 adds submission projection kind 3 and
`actql_submission_validate_append(nonce, handle, current) -> i32`. The original
typed current configuration supplies its same-Store namespace-reader callback.
The physical Host authenticates the exact epoch before projection; Core checks
its authority scope and validity, the original complete Run and submitted-intent
inventories and the existing empty-cancellation profile, and the existing saved-row validators. Core then
emits either the retained original row or the original issued-row CAS and
preparing-row insertion candidate. Neither output is a Run admission, permission
to dispatch, physical write, COMMIT acknowledgement or resend permission.

The existing BufferPool reserves the candidate output and physical copies before
production. Validation rereads the actual transaction's inventory and compares
the original candidate before cached transport reads and physical CAS. A changed
candidate, wrong current handle, closed input/output, unsupported Effect custody
or query failure refuses without silently narrowing the inspection. Nonempty
cancellation custody is explicitly unsupported at this connection and remains
part of the product cancellation work. The Python
assembly submits the two original writes through `compare_exchange_many_inspected`
in one fenced SQLite transaction. COMMIT uncertainty retains the original
Store and loans; it does not replay the writes. Explicit lookup is separate.

This projection does not issue a finite Run Policy. First acceptance must select
the adopted Common finite profile and persist its original issuedAt/Policy packet
with the original Run/intent transaction. Lookup and restoration reuse that saved
packet without extending prior Result, grant or receipt deadlines. Those Owner
connections and actual runtime/wheel acceptance remain separate from this ABI's
compiler and scalar physical-port checks.

### Explicit SDK first-install selection

Private ABI55 adds `actql_bootstrap_produce_sdk`. Its explicitly selected factory
retains the seven bootstrap positions and adds `run_policy_profile` and
`sdk_read`. The SDK factory issues the fresh Account with the exact Local
Result-read role. The original producer's seven-field output is unchanged. A loan
cannot switch producers after invocation; SDK and original transports have
distinct nominal Python families. Installed component admission requires the
matching ABI rather than falling back to an older module.

The Common delivery metadata Owner issues the closed
`actql-local-sdk-result-read-selection/0.1` body and its exact-byte SHA256 CID.
It selects principal `local-cli`, connection `local`, purpose
`python-local-read`, sink `sdk-rows`, existing `jsonl` serialization,
`max_bytes=65536` and `max_uses=1`. It binds the original finite profile and data
Policy CIDs. Sink selection introduces no new Result format. Metadata admission
is not Account authorization, a grant, a delivery attempt or durable acceptance.

A fresh SDK selection uses the closed `requested_original_result` mode with
`authority: "original_result_read"`. The current Account must admit the Run
read and the installer's exact `result` read tuple. The checked live inventory
or original Saved commit must contain the requested name. An explicit denial
or delegation for that name still refuses. Authorization evidence records
the actual resource and binds the selected name separately. Current Worker
provisioning issues the same schema with a marked finite selection for
`answer` and independently requires the exact `result/answer` Account
tuple. The retired top-level `result_names` body is refused without
rewriting installed originals.

The SDK factory persists nine source originals, with exactly eight selected
files excluding Account. Each of the two extra originals is limited to 8192
bytes during acquisition and pinning. An additional 131072-byte shared workspace
reservation (eight times their combined maximum) precedes producer or physical
acquisition, including restoration. The existing bounded producer output/copy
reservation remains separate; no selected-file, byte, fuel or pool ceiling is
increased. Failure retains its original loans. Missing finite/read files in a
saved installation do not trigger rebootstrap, adoption or an automatic upgrade.

No absolute read expiry appears in the SDK read selection. Initial acceptance
must bind its exact CID, original adoption, reference/request and Run Definition
in the saved Common policy packet and commit it with the original Run. Lookup
precedes new issuance. Read expiry comes only from the Common-admitted saved
packet; current Account permission, original selected file generations,
committed index/manifest/retention and grant usage remain independent checks.
Whole-process, compiled-module and SDK non-buffer accounting is not established
by these bounded metadata reservations.

## Private packaged Runtime C binding

`scripts/local-native-runtime-binding.json` describes the existing transport
roles, units, argument order and borrowed/owned output slots. Its callback root
is the exact existing MoonBit `register_original_packaged_runtime_roots`
declaration. `scripts/generate-local-native-runtime-binding.py --check` checks
that root and the C implementation parameters, then compares the generated
`packaged_runtime_abi.generated.h` and `_local_native_runtime_abi.py` read-only.
The compiler independently checks the callback prototypes against regular
Native C emission. Same-width UTF-16 pointer/count pairs retain their distinct
root, source, platform and manifest meanings.

The C calling convention is the platform C ABI. The private declaration version
and SHA256 bytes are physical binding identity, independent of Wasm ABI, package
version, permission, original key/claim identity and public wire. A missing or
different binding refuses before a Runtime Owner operation. It cannot authorize
loading a library: the trusted original installer still selects and verifies
the same library, Host and parent-read originals first. No callback, cleanup,
unknown-outcome or final-ACK semantics live in the generated binding.

The serialized original Host thread owns entry. Inputs remain borrowed through
synchronous callbacks and cannot reenter. Owned reply/output slots persist
through transport failure. A known refusal and an unconfirmed physical outcome
remain distinct. The existing inner Runtime close ACK clears only its data;
outer original Root/Reader/Host retirement still requires its original Owner's
separate stop/cleanup acknowledgment. No pointer is a public integer identity,
serialized wire, authority, or permission to recreate a missing original.

An already claimed original Host Read/SQLite pair can supply the private
packaged Runtime capture entrance. The Runtime retains that exact pair and
original Read; it neither claims another consumer nor creates another Read
context. Every capture and current check enters the pair's existing Read phase,
checks the captured Roots against that original physical context, and leaves
through the same phase Owner. A foreign, retired, active or unclaimed pair
refuses without falling back to the standalone capture entrance. A known pair
refusal remains distinct from an unconfirmed Read-child outcome.

SQLite work and Runtime Read work use their separate phases. Normal Runtime
Read may resume after a transaction while the original read use remains live;
SQLite cleanup that stops that use does not authorize another normal Read.
Runtime aliases must retire before outer pair cleanup, and its inner close
acknowledgment does not substitute for Root FD, managed alias, Library,
context, domain, loan or Host retirement acknowledgments. Failed phase leave
and partial capture retain the original cleanup carrier.

## Private Native transport declarations

The installed Native control component's named C shim definitions are the
authority for the private scalar transport signatures. The existing headers
and MoonBit registration roots retain the opaque callback types and calling
convention. `scripts/generate-local-native-shim-bindings.py` derives the Python
ctypes signatures and a C redeclaration header from those definitions; its
read-only `--check` is part of the private provider producer. The generated
`PARAMETERS` and `ORIGINS` entries retain parameter roles and source locations,
so a same-width argument reorder changes the binding even when its machine
signature is unchanged.

The generated binder only configures an operation on an already selected
library. It cannot load or adopt a provider, create custody, authorize a call,
retry a physical operation, or determine whether cleanup completed. The
existing Control, Backing, Domain, Parent Read, SQLite, Database, Lookup,
Live Channel, Worker Selection and Packaged Product custody classes continue
to enforce original-library identity, thread/reentry rules, persistent output
slots, Unknown outcomes and same-carrier cleanup. UTF-16 parameters carry code
unit counts; byte buffers and their byte capacities remain separate. Their
per-operation bounds and refusal classifications stay in the existing shims
and owners rather than in a second generated policy table.

The generated C header is compiled against the original shim headers and
definitions. The independent signature fixture preserves the existing
caller-selected declarations. Actual component probes remain necessary:
declaration freshness and C syntax alone do not establish physical custody,
runtime compatibility, ordinary funding or installed product acceptance.

## Original Native process transport

The same installed process can relay a stop request to its original captured
Holder child. That operation returns only whether the existing termination
request was confirmed relayed. A false or lost response is not stop, and a true
response is not transport return, process retirement, region/FD cleanup or an
external operation outcome. The private reply keeps request observation separate
from the typed stop observation, under their respective exact operation tags.
Foreign, unstarted and retired carriers cannot select a replacement child.
The caller separately returns its original transport borrow, observes the same
Owner's typed stop and obtains the physical retirement acknowledgements. Logical
Host closing must not erase that original cleanup responsibility. A lost foreign
call retains the same sticky Unknown and cannot automatically resend the request.

The private installed assembly retains the existing Native process Holder,
region and imported child frame in their original Host/domain before physical
preparation. Python transports the same opaque references through persistent
caller-owned C slots; it does not construct a process Owner, quota, retry ledger
or recovery controller. Domain retirement remains fenced while this custody or
its unconfirmed reply remains. A no-process typed preparation refusal can drop
only its extra original aliases. Actual process/IPC stop, captured FD/mapping
cleanup, logical quota reporting and business outcomes remain separate.

Private child arguments use NUL-terminated UTF-8 fields, with an empty block
representing no fields and a terminated empty field representing an empty value.
Environment fields alternate name/value. Invalid UTF-8, incomplete fields or
counts beyond the existing Holder's 255 arguments/four environment entries
refuse before physical child capture. The same Holder validates the closed
selected environment, keeps its own duplicate of the original captured region
FD, and snapshots its inputs. Neither C nor Python copies a managed Array
layout, reconstructs backing from a path or turns an FD into launch authority.

Known local thread/reentry/busy refusals precede the uncertain foreign-call
catch. Once a foreign operation can have consumed an original, a lost response
retains that same partial carrier and sticky Unknown; a cleared mutable slot is
not success. Typed same-original cleanup acknowledgment is required before data
aliases and their parent registration can retire. A successful child receives
FD4 through the original process Owner, which retains the pin until typed stop
and physical cleanup. EOF, PID absence, cancellation, thread join or a local
Python close flag cannot substitute for that acknowledgment or prove that an
external operation never occurred.

This private transport requires separately funded original process, descriptor,
control and runtime responsibilities. An arena domain or compiler declaration
does not cover unrelated allocations, admit a VM or supply an ordinary funding
profile. Missing complete normal funding remains unavailable.

## Native image-compiler ABI inspection

The image compiler consumes the same generated scalar declarations as the
Python Core wrapper. Its C signature tables are another projection from the
existing Wasm ABI generator, not a hand-maintained export list or permission
owner. The C-API inspection uses official opaque import/export/type accessors;
it does not depend on Rust or MoonBit managed object layouts. Imports remain
closed to their original module, name and signature, and exports remain closed
to the declared functions and the single bounded, unshared32-bit memory.

Inspecting a compiled module's type shape does not instantiate it or call its
ABI-version export. The original module/compiler/source/link provenance still
binds the image preparation. Successful serialization or type inspection cannot
substitute for the final producer's same-module physical/workspace/Result
evidence. All C-API handles and returned type vectors require the same original
provider scope and keep their original ownership through deletion; process
retirement and any process-static runtime allocations remain with the existing
process Owner. A C header projection or syntax check supplies none of these
physical acknowledgments or missing normal funding.

The private compiler's C configuration is projected from the same validated
Engine-setting sequence used by the Python image producer and runtime. It binds
the original module, source and both library digests. The projection neither
creates native objects nor admits their resources. The caller must acquire the
original physical scope before creating Config or pooling objects, retain both
through a target-setting error, and delete both in that same scope. Attaching
pooling settings copies them; it does not transfer ownership of the pool.
Configuration preparation is not Engine creation, compilation or the final
same-module physical acceptance required by the producer.

The private C compiler receives the same child backing descriptor and waits
for its original parent's binding before entering that holding. Module input
is captured through the existing same-FD bounded digest/seal operation before
Config construction. Compilation inspects the complete generated ABI before
serialization; it never constructs a Store or instance. The output is a fresh
private artifact, not a runtime admission or a replacement physical receipt.
Target errors, partially captured input, original native handles and failed FD
close remain with that same call. An unconfirmed close is never replayed.

Engine deletion does not retire process-global Mach/Rust storage. A successful
compile may therefore report the original allocation-level holding close as
Busy and retain its actual pointer. This is RuntimeRetained, not Released. Only
the original process Owner's later confirmed execution/IPC stop and same-region
mapping/descriptor retirement can discharge that responsibility. Image bytes,
child exit status and thread join supply none of those acknowledgments.

A normal child borrow return leaves the original allocator closing and its
one-shot borrow history intact. After the same process Owner confirms typed
stop in the original empty physical scope, both never-borrowed startup and
normally returned custody follow the existing allocation-level domain close,
then view and descriptor cleanup.
Returned metadata does not bypass live-allocation or scope checks. A retained
original child borrow continues to use the separate stopped-region path; PID
absence cannot select either path or clear responsibility. Failed view cleanup
retains the same process record and its completed domain-close phase.

The maintainer compiler's parent preparation explicitly initializes its selected
Native component before requesting a Host or domain. The component publishes an
opaque process-lifetime record into the caller's original empty slot before
calling its own emitted initializer. This one-shot entry admits no replacement
callback. An occupied slot, another attempt, reentry, a foreign thread or an
inherited record after fork cannot initialize or adopt that original again.
Existing or partially registered original control roots also refuse before
the emitted initializer; an older direct call cannot bypass the one-shot rule.
Initializer failure and lost response retain the same slot and library; neither
the Python assembly nor C resets the component and retries its initializer.

This control storage remains in the already declared initial control envelope.
Its existence or successful initialization issues no Ledger, capacity, arena,
permission, process-stop fact or numerical profile. The subsequent Native
bootstrap still creates and reserves the original resources before acquiring
the actual backing descriptor. Missing initialization ABI refuses; it cannot
fall back to assuming that an already loaded component was initialized.

Closing the compiler parent retires only its confirmed Host/backing/domain
responsibility. It keeps the original process record and library alias; there
is no initialization-record close that could acknowledge process-global Runtime
storage on Engine deletion or arena retirement. That storage remains the
existing process/runtime Owner's responsibility through actual process stop.

### Original interpreter startup input service

The Python Host's selected initial input service binds the actual CPython
3.12.12 interpreter and its RAW, MEM and OBJ allocator callbacks and contexts.
It observes those original services without replacing an allocator or calling
raw allocation/free callbacks on Python objects. The selected filesystem codec
is UTF-8 with surrogateescape. Same-process, original-thread, interpreter,
build and allocator correspondence is checked before and after the bounded
state-directory encoding. The exact str receiver uses its immutable builtin
UTF-8/surrogateescape encoding primitive, not an ambient replaceable filesystem
helper. Exact text is retained alongside its encoded bytes;
PathLike callbacks and unbounded input copies are not part of this entrance.

An attempted copy is not retried after failure. The same error retains the
input carrier. Retiring this bounded input only spends that carrier; retained
byte aliases, interpreter pools, shared modules and process-lived controls do
not acquire a physical retirement acknowledgment or reusable byte credit.
These controls remain separate from backed Native/worker/VM resources and
execution delegation. Initial input service admission cannot authorize cohort
discovery, loader work or a worker when their complete original supply and
import/binding overlap are absent. The ordinary Host factory retains the same
initial carrier on that unavailable outcome.

The public Local method establishes this input original before importing the
Local Host assembly. Its lightweight funding-error port does not import the
concrete Core or distribution readers. The factory adopts the same captured
input once, without recopying or constructing another baseline. A foreign input
or repeated adoption refuses. A partial Host import retains its original cause
on that carrier and spends normal preparation; cleanup-only input retirement
does not acknowledge shared module or interpreter-pool retirement. This orders
the initial-input-to-Host-assembly edge, not the whole public SDK import prelude
or the separate Native/worker supplier.

### Python initial Native managed entrance

The selected Python Runtime initializer checks the same entrance's actual
managed original before invoking its emitted Moon initializer. Missing,
partial or restored supply refuses without consuming the Runtime attempt.
Runtime current also retains that physical-current condition; a successful
initializer cannot detach from its original allocator lifetime. This private
check issues neither an initial platform original nor Worker capacity. The
unselected Runtime initializer retains its existing behavior.

The Python purpose uses a distinct opaque initial-platform original in the
existing Bootstrap Owner. It cannot consume or reinterpret the Native command
original. Its typed entrance reuses the same pinned MI217 physical mapping,
metadata registration, exclusive payload, default selection and partial-return
implementation. The selection reader must confirm the same actual interpreter,
process, original thread, component/recipe and initial generation before the
physical entrance observes allocator state. A later Host adopts that lifetime;
it does not issue another baseline or reservation.

Automatic allocator or Moon initialization must not precede this entrance. The
private Python runtime derivation changes only the exact pinned object's one MI
constructor registration into ordinary private data, preserving its instructions,
symbols, relocations and TLS. Its selected link must reject remaining static
initializers. The physical entrance also refuses an already initialized MI
object before mapping; an empty arena inventory alone cannot make it fresh.
The original command/toolchain object and explicit diagnostic interfaces retain
their existing initialization meaning.

The mapping and its metadata, alignment, options, default and partial state
remain with that original. Restoring the previous default does not retire the
mapping, registration, escaped allocations or process lifetime, and cannot fund
another Host. This mechanism supplies no loader/prelude coverage by itself.
Actual outside-arena initial services and their complete simultaneous envelope
must precede load; the interpreter input service, worker, VM and business
admissions remain separate. A type declaration or diagnostic finite selection
does not supply a missing ordinary operational original.

The private Python component's explicit entry captures its actual interpreter
and Python thread identities, original process/thread, and all three allocator
callback sets. It retains one static attempted/partial carrier before MI
mapping and registration. Its finite supplied initial-control facility has no
caller capacity arguments; exhaustion is not permission to grow or reissue it.
Normal current rechecks that same interpreter/thread generation, callbacks,
loader conditions and physical managed original. Foreign/copy/fork observations
cannot acquire or restore the original. Cleanup of the original partial attempt
does not depend on its failed normal-current view.

Only the explicitly selected Python producer variant compiles this entrance
and fences the Runtime initializer. It derives the exact pinned MI object,
requires a constructor-free link, and permits only its closed CPython imports
to resolve from the selected interpreter. Other unresolved imports remain link
errors. The source/recipe identities and original compiler inputs stay bound
to that component. Loading or compiling this variant does not cover the
preceding loader/prelude, complete outside-arena startup, or Worker/VM demand;
the ordinary factory still needs those separate actual suppliers.

Python binds this selected entrance through a separately generated closed ABI,
without requiring its symbols on the older diagnostic component. Its startup
caller retains the same interpreter preparation, library and persistent output
slot. All error/slot storage precedes acquisition. Reply loss never repeats
begin; only restoration of the published same original can be attempted.
Duplicate refusal grants no custody of the first receiver's original. A new
reentrant refusal cannot be masked by an outer success, including during
cleanup, while cleanup after an earlier failure remains available.

Retiring bounded startup-input DATA does not retire or recreate its interpreter
service. The Native caller retains that same service and its callbacks until
its own separate lifetime ends. Default restoration, input retirement and
mapping/module/process retirement have distinct meanings and carriers.

### Bounded private worker selections

The installed worker preparation ports accept exact path text, rather than
caller-provided Path or PathLike behavior. Each selected path has a nonempty
4096-character pre-copy ceiling and the existing 4096-byte filesystem-encoding
ceiling. Only admitted text is converted to an internal Path. The original
executable, link correspondence, file identity and digest checks still precede
spawn; accepting path text does not acquire a file or issue worker funding.

The selected environment has at most four entries, restricted to LANG, LC_ALL,
LC_CTYPE and TMPDIR without duplicates. Value length is checked before UTF-8
copying, followed by the existing 4096-byte limit. Invalid selections refuse
before consuming the slot or creating process descriptors. Missing original
funding continues to refuse before selection processing. These bounds constrain
startup DATA; they neither reserve interpreter heap nor acknowledge any process,
domain, descriptor or runtime retirement.

The private compiler transport projects the same domain's material before
process preparation. The original Native Owner then binds the live child
frame, channel and captured backing descriptor; the material alone cannot
launch it. After spawn and original-current confirmation, a single binding
byte releases the child to map that descriptor. A short or lost write is not
resent. The selected executable's byte check is correspondence, not funding
or code admission; the compiler producer must separately verify its original
source, configuration, module, toolchain and actual link inputs.

Compiler stdout is bounded control DATA, not a stop acknowledgment or an image
receipt. EOF is followed by original IPC restriction/return, typed stop and
physical region/descriptor retirement before parent arena cleanup. The caller's
backing FD and process-lifetime Runtime remain separately owned. Deadline,
partial response, failed spawn or uncertain cleanup retains the same parent
and process carrier; transport never substitutes PID absence, relaunches the
compiler, closes borrowed pipe FDs directly or manufactures a cleanup result.

After a failed invocation the maintainer caller may explicitly request cleanup
through that same registered process and parent. This is a separate bounded
cleanup window, not another compilation attempt. The existing Native child
receives at most one stop request per invocation of this cleanup routine;
request delivery alone cannot return backing. Only the same typed stop and
region/parent retirement chain precedes the original descriptor's one-shot
close. A lost stop/close response retains the original error and all partial
carriers. If process retirement completed but parent cleanup did not, the caller
continues that parent's cleanup without signaling or retiring the child again.
The primary compilation failure remains failed even after successful cleanup:
partial bytes/images are not accepted, and the final physical gate is unchanged.

The ordinary image producer can prepare that C executable independently of
executing it. This preparation uses the same exact original module receipt,
private two-library staging, binding/license/target checks and Engine Owner
configuration projection. The C API header closure is fixed to the selected
upstream/default-feature output, including its generated configuration; extra
headers, precompiled replacements and symlinks refuse. Compilation uses a
closed tool environment, records actual MD dependencies and original link
inputs, and checks the complete generated module ABI projection before linking.
No Config, Engine, native initializer or compiler child runs during this step.

The executable receipt remains correspondence DATA. Its caller must retain the
original prepared files and recheck the same module, recipe, toolchain, header,
object, executable and library bytes before execution through the original
funded parent. This preparation neither admits arbitrary user executables nor
supplies normal resources or the stronger same-module physical acceptance
required by the final producer and loader.

### Initial compiler domain in the original backing

Compiler preparation can select one initial execution-only domain from the
same Native parent. Before that domain's ordinary acquisition, the existing
Bootstrap Owner checks its original/current identity, the actual provider
control-byte observation and the matching charged control allocation. Only
when control is the sole existing allocation does it select capacity minus
that control as the accounting candidate. Earlier allocations, delegations or
domain attempts, including retired or partial ones, cannot become another
initial attempt.

This candidate is neither a physical maximum nor a claim that every byte is
usable for compiler buffers. The same allocator must acquire the extent;
fragmentation or other physical occupancy can still refuse it. Domain heap
metadata and fragmentation remain inside that gross extent. Its original
execution limit covers that extent, with zero retained bytes; this does not
fund a separate loader, Python runtime or VM domain. Non-byte limits remain
explicit source-bound inputs, and normal numerical funding stays unavailable.
The ordinary domain record is registered before physical acquisition, so a
partial mapping, loan or allocation remains with that same original pending
carrier. No failed attempt is retried as a new initial domain, and only the
existing original stop, borrower and physical cleanup boundaries retire it.

The maintainer compiler's source declaration may explicitly choose the closed
`initial_execution_domain` child selection with only work, attempts, holdings
and transfer limits. It contains no child byte estimate, retained reservation
or inferred execution budget. The assembly forwards that selection to the
same Native first-domain operation. Before process preparation it obtains a
fresh current projection from that original domain and forwards its original
retained/execution limits to the existing process Owner. The projection is
not cached as authority. Source/recipe disagreement refuses before registering
a process. The old explicit-size conformance declaration remains distinct and
unchanged; neither selection substitutes for a normal product supplier.


The ordinary maintainer `--compile` entry uses the original Native parent and
process path; it does not acquire an unbound holding or import Wasmtime into
the Python driver. It prepares the selected executable through the same
source/module/Engine/actual-link-input verifier, then creates one private
backing and passes that same original descriptor through the existing domain
and process Owners before the child can allocate Config or Engine resources.
The existing child helper retains one-shot start/IPC and typed stop/region
retirement. A closed compiler report is a compilation observation only: it
cannot acknowledge those operations or turn `RuntimeRetained` into an
allocation-level close. Parent descriptor close remains separate and sticky.

Image metadata is emitted only after both the original physical process path
and the source/module/library/program fences have completed. The returned
private result retains the parent control-runtime aliases for its process
lifetime; no Engine drop or parent arena close retires them. Failed or partial
acquisition, transport, descriptor close or final verification carries those
same originals and partial response without retry or fallback. The final
runtime producer still requires its stronger actual physical/workspace/Result
receipt for this exact module/source, not this compile-only receipt.


The source-bound maintainer selection keeps the existing 1-GiB compiler extent
and generation 1. It binds the selected original module, unchanged Engine body,
thread-custody Runtime and first-domain provider bytes. Its private parent has
finite work/attempt/holding/transfer ceilings 20/8/4/30; the single compiler
child uses 2/1/1/3. These bound this one compiler preparation, not business Run
permissions or a numerical product profile. Retained capacity is zero, the
original physical capacity funds the parent execution dimension, and the
Native first-domain operation derives the actual remaining payload after its
own control storage. No child byte ratio, second extent or implicit growth is
selected. The separate trusted control envelope remains explicit; this does
not assert that all Python/loader/OS allocations are paid from the arena.
The final producer and ordinary Local factory keep their existing physical
and normal-supplier refusals until those independent owners are complete.

### Ordinary Python Host resources

The ordinary Host follows the trusted platform boundary. Its public factory
loads the integrity-checked installed Core and actually acquires the selected
Config, Engine, Store, linear memory, File roots and durable byte Store. Missing
or inconsistent installed components still refuse; there is no raw-module,
Remote or diagnostic-resource fallback. Allocation failure is a real failure,
and partial acquisition retains the same cleanup carrier.

The existing Resource Ledger accounts for managed work, transfer/copy bytes,
retained bytes and concurrent holdings. Those limits are not a Native extent,
reserved CPython heap, worker delegation or hard RSS guarantee. Shared modules
and allocator caches remain platform-owned. Any selected native arena, worker
or zero-copy buffer still requires its actual original acquisition and release;
these ordinary limits cannot satisfy an imported-VM or worker-funding port.

The default logical Root permits 512 MiB of retained values and 576 MiB of
execution allowance. The existing Local Compute configuration quotes a
512 MiB execution ceiling and at least 200,000,000 retained bytes even for a
single Values task. The additional 64 MiB of execution allowance keeps Core,
transfer and setup reservations concurrent on that same Root. Transfer remains
bounded to 64 MiB, including the selected 12 MiB pool; planning work is one
million and attempts and holdings are each limited to 4096. These are finite
admission ceilings, not a reservation of platform memory or a guarantee that
every valid Program fits. Actual allocation failure and an insufficient Root
still refuse through their existing Owners, without replacing the Root,
discarding retained users or retrying an uncertain operation.

Normal initialization does not consume the private CPython initial-preparation
carrier or require an exact patch build, allocator callback census, prior
imports or a one-shot process history. That explicit private mechanism retains
its original lifetime for callers that selected it. The normal factory copies
the documented trusted state-directory option, including PathLike, once before
component acquisition and preserves its spelling and encoded path bound.
Reopen uses the existing durable installation validation, locks and saved Run
originals; it neither recreates missing authority nor retries uncertain work.

The ordinary image recipe explicitly selects `runtime_allocation: "platform"`
and the existing pinned Wasmtime dependency. Its provider fields are absent
originals, represented by null, rather than a fabricated Native holding or a
zero-capacity provider. Source/module/ABI, target, Engine settings, exact native
library and compiled-image hashes remain bound together. A mismatching image
is refused; it does not trigger JIT compilation or another runtime at load.

The selected platform pool has one function table with a finite 1808-element
ceiling, matching the packaged Core's declared minimum and maximum. This is
module-to-engine correspondence, not an ActQL language limit or additional
managed capacity. The compiler and artifact producer bind the exact recipe,
module and Engine identities before use. A changed table setting requires a
matching newly compiled image; an installed Host never resizes or substitutes
the selected pool to admit a different module.

The existing maintainer compiler may prepare that ordinary image using actual
platform Config/pool/Engine/Module handles. It closes those handles and does
not create a Wasm instance, business permission or worker funding. Packaging
binds the artifact digest into the matching SDK wheel and retains the declared
Wasmtime dependency. It does not ship an unused private runtime, import an
unused Host-capacity declaration or claim installed execution from compilation.
The original arena-backed recipe, private provider-link checks and strong
same-image physical verifier remain distinct and unchanged in meaning.

The ordinary factory supplies 128 transfer descriptors, counting both live
slots and concurrent borrowers. Setup, saved Run observations and the original
Result reader can coexist in that finite allowance; the transfer pool remains
12 MiB. This is a managed descriptor limit, not a byte reservation or an
all-history fit guarantee. Exhaustion refuses without replacing the pool or
discarding a borrower. Retirement still requires the original stop and cleanup
acknowledgments. Explicit diagnostic factory limits remain independent.

### Ordinary Host operation fuel

#### Original cancellation and unpublished state observations

Cancellation append and lookup share the existing Common journal encoding,
complete census and original Run controller with Native. Python supplies the
actual SQLite snapshot and atomic write observations. It does not select a
cancellation outcome, reinterpret an uncertain commit as failure, or issue a
replacement Run. A lost commit reply retains the same candidate and original
cause for exact successor readback; lookup never repeats that write.

An unpublished RunState uses the existing Common observation Owner with no
Manifest. Its observation revision and saved control revision are independent.
The physical publication observation retains both present rows and confirmed
absence through the same current snapshot. Actual execution retirement comes
from the original CapturedDAG and its child cleanup, never an empty Python
worker list. A saved cancellation may become terminal only after those actual
stop and retirement observations. The completed publication path retains its
original Manifest, bytes and permissions.

The state candidate remains retained until the original metadata CAS has been
read back and both its projection and input have retired. Metadata confirmation
is not physical execution or business acknowledgment. A partial input close
keeps the same original input after its output has retired; a copied output
cannot complete that cleanup. An uncertain write cannot be replaced by a fresh
state preparation. Cold status reads only the saved originals, with no prepare,
lowering, dispatch or authorization renewal.

#### Confirmed cancellation stop interest

The existing cancellation projection exposes stop interest only after its same
original candidate has been confirmed. Core binds the projection to the same
nominal Run, configuration, Request and Definition, rechecks current authority,
and freshly reads its exact Run and cancellation rows. An accepted original
retained through uncertain-COMMIT readback is eligible too. No-plan,
already-requested and already-terminal records select no stop; pending, absent
or foreign originals retain their existing refusals. The observation performs
two point reads at this control boundary, not namespace inventories per quantum.

Python dispatches that observation to the same retained physical invocation
before closing the projection. Confirmation, dispatch and the next normal
task-drive gate hold the same Core lock. A control handoff releases that lock
before waiting and rechecks the original invocation after reacquiring it. No
stale outside-lock flag authorizes another quantum. The gate selects the
already-entered physical worker with its original thread, Host, Run and owner
checks; it does not search unrelated work history. No thread join occurs while
holding the Core/Store locks.

A pending cancellation projection retains the bounded original cancellation
locator captured with it. Lookup may confirm, dispatch and consume that pending
projection only when its Run reference, cancellation id and expected revision
match that same locator. An unrelated lookup returns its own checked view and
leaves the pending original untouched. The locator is routing DATA only: the
same Core projection, nominal Run and fresh current/row checks still decide
stop interest. Failed projection close retains that association and its original
cleanup duty; no lookup resends the cancellation write.

Stop interest is neither permission to work nor a cancellation outcome. The
private invocation signal only selects existing Compute sealing and original
child retirement. Other Core refusals, including `-35`, remain errors; original
cleanup failures and pending loans remain retained. Only the existing Common
unpublished-state Owner, with its actual stop and cleanup observations, can
report terminal cancellation. Closing the projection or observing a completed
Python Future supplies no such acknowledgment.

Managed task custody records successful settlement only after the original
operation returns success. Later close still observes actual physical stop and
the original cleanup port, but does not repeat settlement after that execution
has already retired. Failed settlement retains its original task and first
cleanup issue; completed DATA alone is neither stop nor cleanup acknowledgment.

The original publisher Request and final Commit stages reobserve the same saved
SDK start claim. Final validation runs in the existing `BEGIN IMMEDIATE` write
transaction, through that transaction's original namespace reader. The Core and
Store locks span projection, final current/claim validation and physical COMMIT;
another SQLite writer cannot change the saved claim between validation and that
commit. Pure publication projections do not acquire a hidden journal reader.
ReturnCommitted and original pending-confirmation lookup retain their separate
read path and cannot authorize a replacement write.

The SDK stages dispatch and physical-start proposals through the typed journal
mutation port. Common selects the original Run key, expected revision and opaque
successor under the Write's borrowed reader. The caller applies that single CAS
after the guest returns. Dispatch confirms its durable successor. For physical
start, the caller registers an inactive cleanup loan and Common adopts the
durable claim in one later Read. Source and Compute require that Read to return
successfully. A failed or uncertain Write cannot issue a new claim.

After a post-task refusal, the worker seals its same Compute and uses the same
physical publication-child close sequence as whole-Host cleanup. Selection uses
the original Run/publication objects, never equal serialized DATA. Result and
task loans retire only after their actual children return. An already-begun
publication write instead keeps its original Compute, projection, publisher and
first failure for lookup; cleanup does not turn uncertainty into a new write,
false failure or acknowledgment.

An admitted background invocation retains its original operation allowance and
observation generation after the submitting coroutine returns or is cancelled.
Same-Run control calls borrow that exact allowance under the same Core lock;
they do not start a replacement operation or replenish fuel. Nominal worker
custody and the independently retained original Run reference locate this path.
The existing Account and complete journal validators still authorize each call.

If the trusted fresh CPython thread constructor rejects creation before any
child identity exists, the same worker returns only its retained operation
scope. It preserves the original startup failure and does not refill fuel or
acknowledge task cleanup. A failed atomic handoff removes its uninvoked Host
entry. If a child exists, or creation is uncertain, the same physical Future,
Core and allowance remain retained; a caller-visible startup error does not
prevent an already-admitted Run from executing. Actual worker exit still
returns that custody, and no startup path retries or issues another Run.

Managed task driving returns its physical reader and Core lock after each bounded
quantum. A saved cancellation invalidates the original start claim before any
later normal quantum. The worker retires the same task operations on refusal;
physical stop, original execution settlement and cleanup remain separate checks.
Only an advancing original finite cleanup cursor permits further local cleanup
steps. An external or unchanged pending cursor retains the original task without
spinning, replacing the primary cause or acquiring another operation allowance.

Private ABI88 task progress field5 also returns its existing `-1` sentinel for
a valid, nonpending reserved task that has no provider operations. Reservation
or a refused start can leave this original state. It means there is no local
provider continuation, not that the task stopped or released its resources.
The same close operation still checks dependent-task and Result pins and alone
acknowledges task retirement. Missing or pending originals retain `-33`; field4
and normal advance/current/cancellation checks are unchanged.

Private task progress fields6/7 are optional failure diagnostics under the same
instance/task/nonpending lookup. They are a **post-close current snapshot**,
never an authenticated last-close arm. Field6 observes existing stored state:
`0` not closing, `1` a Result-export pin, `2` a dependent-task pin, `3` no
operations, `4` unsettled operations with the stop-versus-settle reason
unlocalized, and `5` settled operations still retained. It invokes no operation,
current callback or cleanup refresh. A missing or pending original remains
`-33`. Field7 separately projects the retained typed cleanup issue through the
same closed `71..83` classifier as the Managed branch of task issue (`0` when
absent); task issue continues to project only the original execution issue.
Neither getter clears, formats or replaces either original cause.

These scalar observations add no StoredManagedTask field, closure, persistent
reference, export signature, reservation or allowance. Common reads existing
bounded inventories and returns integers; Native and NormalNone construction
retain their existing layouts and quotes. The optional CI caller bounds its
temporary diagnostic list to16 samples and the existing64KiB output limit,
samples only after the original pending close returns on the same worker while
its outer retirement lock and original operation allowance remain held. It
refuses guest reentry, creates no operation scope and never refills fuel.
The worker returns its scope before completing its Future; reporting then reads
only the bounded saved scalars through a nonowning original-work association.
The optional profiler restores both original profile hooks on every exit. Its
evidence does not authorize another close, guest advance, fuel refill, outcome
or physical acknowledgment. Only the
failed installed sync cancellation initial case selects this observation;
observation refusal/failure preserves the exact primary and first close.

Result export and publication preparation use the same bounded read-step owner.
Each feed or advance keeps its existing 256-work quantum and original cursor,
but ends its current frame and Store reader before releasing the Core lock.
Chunk and publication loans are retained before fallible production or
post-current checks. Their explicit return uses the same token; a declined
return leaves cleanup pending. Payload CAS, final validation, physical COMMIT
and uncertain-write lookup retain their existing atomic boundaries.

Asynchronous operation entrances wait for that original reentrant lock using a
nonblocking attempt followed by a cancellable one-millisecond suspension. No
executor acquires a thread-owned lock on the caller's behalf, and no callback
queue or replacement operation is created. After acquisition the same thread
checks the live Host and performs the synchronous operation body; every exit,
including a `BaseException`, releases the lock before any further await. The
same-Run operation allowance and original-reference selection rules are
unchanged. This gives lock waiters an event-loop suspension, not a fairness,
wall-clock latency or performance guarantee for arbitrary foreign callbacks.

Unlocking alone does not give a polling control waiter a turn before a worker
immediately reacquires the lock. The same physical `OriginalLocalWork` therefore
owns one Condition and a scalar registered-waiter count beside its existing
Thread/Future. These fixed thread-coordination objects use the existing trusted
Host overhead; they contain no per-request list, command log, grant or row DATA.
An asynchronous control attempt registers scheduling interest before waiting
for Core. Reference, Account, original-work scope and journal validation still
run under the existing Core owner; registration grants none of them.

After a successful bounded read step, only that original worker checks the
Condition, outside Core, reader and Store locks. It waits while registered
control attempts remain. Withdrawal and the test/wait use the same Condition;
withdrawal before entry sees zero, and withdrawal after waiting notifies the
worker. Every control exit, including cancellation before Core acquisition and
`BaseException` after it, withdraws its count in `finally` after releasing Core.
There is no worker sleep when no control is waiting and no event-loop callback
queue. Host close continues to observe the actual worker; a pending turn or
notification is neither physical stop nor cleanup ACK. This finite handoff is
for these existing safe points, not a durable Run scheduler or global latency
guarantee. Failed producer steps retain their original exception and existing
cleanup path; they do not wait while holding a reader or any parent lock.

#### Common-owned bounded task driving

The private ABI 88 `actql_task_drive` entry derives one next action from the
existing retained managed task. It reuses the original activation, input feed,
execution advance, finalization and completion operations. There is no second
phase variable, scheduler, task Owner or instruction allowance. One call performs
at most one bounded work action; startup and phase-entry checks do not run a
second work quantum. Completed output stays on the same task until its original
Result and cleanup loans retire.

Python asks for that continuation under a fresh original reader and returns the
reader and Core lock before asking again. It no longer chooses the lifecycle
sequence. Waiting and settlement remain on their original Common progress record.
The scalar result exposes the physical pause boundary; this Python profile keeps
its explicit unavailable-port refusal instead of spinning, inventing a resume or
publishing a Run outcome. Closing, cancellation and failed retirement keep the
same task, first failure, finite operation fuel and physical cleanup duties.

During pre-publication Result selection, the same local Result array retains
each original before the reader's post-current check. If that check or a later
constructor fails, cleanup seals the original Compute, returns only those
selected exports, then retires their original tasks. A declined or throwing
child close retains its child and producer custody and never replaces the
initiating failure. The existing array and allowance are reused; no separate
registry, owner or successful-publication retirement is introduced. Once a
publication pins those exports, its existing child and reader lifetimes still
govern their later close.

Native continues through its existing Common guarded runner. Node's asynchronous
pause, snapshot and carrier callbacks remain distinct physical integration points;
the Wasm entry is not a replacement Node scheduler or a requirement to execute
Native through Wasm. The private signature/version change requires matching
generated Python/C declarations and an actual matching Core. Package versions,
Client wire fields and the frozen excluded Rust projection are unchanged.

The ordinary installed factory uses a finite 1,000,000,000-instruction fuel
allowance for initialization and bootstrap together. Each subsequent admitted
outer Host operation has a finite 64,000,000,000-instruction allowance so that
bounded preparation, saved-original validation and admission share one budget.
This is an ActQL execution policy, not a Wasmtime default or a language limit.
Successful installed measurements with one and ten unrelated pending admissions
used approximately 1.49B and 9.34B instructions through target admission;
saved-admission inspection accounted for approximately 0.12B and 0.51B. The
former 32B ceiling could exhaust during a larger finite admission, before its
target began. The 64B default provides bounded headroom for that complete unit;
it does not promise every valid input or history fits. Pending-history fixtures
retire private parents and are distinct from ordinary repeated public Runs.
The larger ceiling does not remove the measured history-dependent admission
work, most of which occurred before the final saved-admission inspection.
Initialization does not receive a second budget
when the same factory begins bootstrap. These are runtime execution ceilings,
not capacity reservations, permission or a guarantee that every input fits.
The prior single 100M lifetime allowance does not cover ordinary initialization
of the complete packaged contracts. The raw diagnostic retains that original
lifetime policy; its evidence does not establish ordinary operation acceptance.

### Adjacent submission append validation

Within one synchronous `OriginalHostBinding.inspect` reader frame, the Local
Core facade may produce and copy the original submission-append candidate under
one Core lock. Production's complete postcheck also serves as the immediately
adjacent transfer precheck; the standalone produce and read methods retain their
existing checks. The combined handoff still performs the complete validation
after copying the candidate, including a cached candidate. The physical append
then validates again inside its own fresh write transaction before compare and
exchange. No validation result, reader, permission or current assertion is reused
across operations or snapshots.

The same candidate, current carrier, input loan and output remain with their
existing owners. A post-copy refusal prevents the physical write; a conflicting
or uncertain physical write keeps its original outcome and does not reissue the
append. Existing finite fuel, transfer limits and cleanup apply without an extra
cache, retained history or allowance. Sharing this adjacent check removes one
redundant validation; it does not bound all history-dependent preparation or
execution work.

The serialized Host boundary installs fuel before new work only. Every private
ABI call, callback and nested phase shares that operation's remaining fuel.
Each already bounded Result delivery advance is an admitted phase: accepting
the previous chunk, checking current state and offering the next chunk share
one allowance. Backpressure does not keep an operation active between advances.
Run work, rows, calls, transfer, retained values and durable history remain
cumulative under their existing Owners; fresh instruction fuel resets none of
them. The Engine and compiled-image configuration still consumes fuel and its
identity is unchanged by this runtime policy.

An exhausted operation fails once and fences further normal Core work. It is
not refueled, retried, recreated or resent. Explicit same-original cleanup has
an independent finite 100,000,000-instruction allowance per outer close attempt.
Nested cleanup shares the current allowance, including when cleanup occurs
inside an active normal operation. Cleanup may only execute existing close
methods and cannot revive normal work, issue authority, acknowledge uncertain
COMMIT or infer release. Failed or pending cleanup retains its original handles
and carrier. A later explicit close attempt remains cleanup-only and preserves
all actual child, alias, FD, Store, Engine and parent acknowledgement boundaries.

A trapped buffer constructor may register its physical input before Core can
return a named loan. After the original pool acknowledges retirement, the same
bridge invokes any remaining original input cleanup callbacks before disposing
the Store. Pending or throwing cleanup retains that Store and input; callback
reentry refuses. A later close retries only that retained physical cleanup,
not the retired pool, normal work or an uncertain request.

Ordinary Result capture and commit preparation advance at most 256 existing
Owner work units per Host yield. The same current and authorization checks
still surround every advance, and the original cumulative work, workspace and
instruction ceilings remain in force. Batching reduces repeated transport and
current-check overhead; it neither refreshes fuel nor retries a failed phase.

### Bounded write-free reader groups

Write-free task preparation, task execution, Result preparation and publication
capture may drive their finite loops inside one original SQL reader. Each Python
Core method still checks physical current before and after its work. Task/Result
selection, chunk reservation and cleanup, publication retirement, File I/O and
Store writes remain separate boundaries; every returned loan is retained before
its enclosing reader can fail. The existing cumulative Owner work and instruction
budgets bound these loops. A task advance uses at most 256 original work units;
this changes no total allowance, waiting outcome or retry decision.

The standard owned SQLite connection records each executed transaction-control
statement, including cached statements and direct connection calls. Diagnostic
trace callbacks retain their normal behavior but cannot replace this internal
hook through the connection's trace setter. A write-free reader compares its
original connection, transaction epoch, schema and mutation count before and
after each step. Any change latches a refusal before the next step. Complete
adoption/settings membership established on entry is therefore reused only in
that same unchanged reader. Other physical adapters repeat their complete
inventory checks. No current permission or SQL row escapes as a reusable grant.
Longer DELETE-journal read locks last only for the existing bounded group; lock
contention never authorizes restarting or replaying an operation.

Once original installation files and the four metadata outputs are validated
through the same Host binding, the consumed bootstrap output and its input are
closed through their original Core loans before later Run transfers begin.
This returns only their transfer allowance. Saved files, metadata originals,
the Store, current fences and actual physical owners remain retained. A refused
close keeps the same partial installation and cannot trigger another bootstrap.

Once the original retained submission body has been copied into the submitted-row
input, its consumed output transport retires before another full row-output
reservation. The original submission record and input borrow remain live; Core
reobserves that same original against the current Store when producing and
validating the rows. A refused or exceptional retirement preserves the original
cleanup custody and prevents the later reservation. No capacity is increased,
no retained input is discarded, and no Store write or admission is acknowledged
by this transport retirement.

After a publication has been attempted, its Host-wide pending-write routing
pair blocks another write until the same original observation admits and
re-exports the complete stored index under the actual File, Store, current and
publisher checks. Only that transient routing pair is then retired. The
observation, original publisher, Core loans and per-publication attempted ticket
remain retained, so the original publication cannot be replayed. Unknown,
missing or refused index exports preserve the pending pair. The observation
action alone is neither acknowledgement nor a public RunState observation.

### Closed physical observation in one Core invocation

An ordinary installed Host may group physical observations within one synchronous
Wasm export using the same original binding and an explicitly write-free SQLite
reader phase. Admission is lazy at the first current observation. Pure exports that do
not inspect current state introduce no filesystem observation. Nothing survives
export return, trap, reader exit, another Host operation or an async suspension.
The inspected CAS and capacity-reservation phases also qualify because their
reader retires before the Store begins its intended writes. A private admission
probe checks the original connection, outer transaction and schema. Prior legal
unrelated writes or savepoints select the complete legacy path without rebasing
the reader; actual snapshot errors refuse. Projected multi-write and other write
readers, custom physical suppliers, native resource observers and cleanup retain
the complete individual observation path. Once admitted, later mutation is a
sticky failure, not fallback. Old fences, successor readback, COMMIT uncertainty
and cleanup custody keep their existing independent boundaries.

This is a closed computation validated before effects or result escape, not a
cached authority decision. The full original file/root/Store graph is checked on
admission, before and after each effect import, and before the scalar result can
return. Exact thread, binding, reader, input/current loan, operation, lifetime and
SQL transaction identities remain checked inside the invocation. The installed
read-only path shares the metadata row comparison for the same SQLite snapshot
before an effect. Physical file checks still run, and an effect requires its own
Store observation. Each actual Journal query retains its schema, mutation,
metadata and cumulative query/copy
fences; Core continues to inspect every requested row, final EOF and Account
decision. No authorization import or original work/fuel boundary is removed.

Saved payload routing and binding each run a complete cancellation census on
entry. Within that export, the guest can ask the physical supplier whether the
same reader still supports reusing that census. An unsupported supplier or an
effect requires a fresh census; original current, row and binding checks still
run. Saved routing uses this only for the paired selector.

Saved payload input preparation first validates the retained publication fence
rows by exact key, revision and body. A later current check within that same
export can reuse those observations with a positive proof from the original
unchanged Store reader. Each check still observes the selected Submission and
Run and checks current authority. An effect or an unavailable proof requires
fresh fence reads, and a failed proof propagates its physical refusal.

The evidence, first-delivery and terminal Saved proposals can reuse their
initial census inside the original write-free inspection. The insert-only
evidence producer can also reuse it while constructing the first projected
row. The first-delivery proposal reads attempt membership, grant usage and
the four original installation slots in one ordered batch. Common consumes
each row in decision order. The Store refuses a write through a live closed
invocation and ends eligibility before applying or reusing that row. Precommit and readback keep
their original validation, with the same reader's copy and query counters in
force through precommit.

Ordinary Saved delivery can admit the closed journal phase and compare the
selected Run and public index through one ABI call. MoonBit borrows the
original Run body and supplies the expected keys, generations and index body.
Descriptor preparation also supplies its two bounded metadata targets. SQLite
compares the originals and selects the descriptor bundle in one statement.
A mismatch returns no descriptor. It goes through the original typed Run and
index observers before the Saved selection can be refused or used. The guest checks the retained
holders and Account within the phase. The Host checks the physical originals
on entry and return, and each new export enters its own observation.

The ordinary SQLite reader compares the retained metadata rows and checks
membership of the adoption and settings namespaces in one statement. The
membership check uses their bounded key ranges, and the existing metadata
comparison supplies the exact bodies and generations. The same physical
reader can reuse completeness only for those original members and that
transaction observation. Each new snapshot or local mutation is observed
again. Borrowing the epoch fence samples the original custody row once.

The Result delivery boundary takes physical Unix epoch milliseconds. Common
converts the sample to its canonical timestamp and evaluates the original
retention, grant and finite-read endpoints. The first request carries the
same integer as bounded request data. Codec preparation, chunk checks and
terminal proposals receive it as a scalar. Terminal lookup observes the
retained proposal without taking a new clock sample.

After confirmed Saved delivery, the SDK consumes the terminal marker privately.
Once iteration has finished, the public reader observes the original Run and
payload again and retires the physical children within that same synchronous
Store read. The read cannot cross an await. SQLite's original read fence guards
local changes during retirement. The ordinary DELETE journal prevents another
connection from committing through the active read. The public result requires
successful retirement and a current, unexpired observation.

Every Host import passes through one classifier. Only the audited immutable
input and same-reader Journal transports, plus the exact standard Wasmtime
Store/Caller/Memory observation, remain inside the closed computation. The exact
installed physical publisher may also remain inside: its original current and
authorize callbacks still run on every invocation, including the namespace
comparison, while Common separately rechecks Account, Policy and all publication
stages. This is not a cached authorization result. One charged nominal publisher
pin retains the issued output, callback and collector identities; copying also
requires the unchanged standard Wasmtime memory methods. Replacement, malformed
transport, swallowed callback failures and refused reentry poison the invocation;
a normal namespace denial remains denial. Other publishers, unknown imports,
child resources and cleanup suspend it before calling out. Current checks within
those callbacks use full physical observations.

A refused observation, escaping callback exception or refused reentry is sticky
even when caught by an inner callback. No refused invocation resumes through a legacy fallback; original
loans remain reachable for their existing explicit cleanup.

The owned SQLite connection must have no custom trace, progress, authorizer,
function, collation, extension, conversion or row/text factory callbacks. Prior
customization permanently selects the ordinary path. Customization attempted
while an invocation is admitted is refused before installation and poisons that
invocation. Closed read queries use only audited constant SQL fragments and
bounded typed literals, with no bound-parameter adaptation. This prevents a late
global Python adapter registration from introducing an unguarded callback. Text
literals preserve the exact UTF-8 bytes through a hexadecimal BLOB-to-TEXT cast;
no caller-supplied SQL fragment is accepted. The owned connection disables its
statement cache so changing literal values cannot accumulate retained plans.
Within an exact audited import of a genuine standard Wasmtime export, the
same original SQL snapshot may supply schema and metadata baselines between
full entry, effect and return checks. A constructor-installed receipt is funded
by an ordinary bounded workspace before allocation; the workspace retains its
cleanup duty through failed construction or retirement. The selected function
must match the same retained native instance, and the runtime methods used by
copying must remain original. Scalar or customized exports keep complete SQL
observations. The receipt grants no operation or authority.

A retained SQLite trace advances a separate sticky statement epoch for mutation,
control and unrecognized statements, including raw cursor/base-class execution
and DDL whose schema version is later restored. Only exact short read-only
PRAGMA templates and SELECT avoid that marker. The admitted computation also
checks connection, reader, transaction, total changes, thread and lifetime at
each reduced observation. A changed marker refuses; it cannot refresh a baseline
or clear an earlier failure. Before admission, prior legal unrelated mutations
may select the legacy route without changing the reader's original snapshot.
The ordinary reader contract is not replaced by this optional optimization.

Temporary SQL encoding, the bounded reader admission closures and invocation
metadata are included in the original current transfer allowance. The original
publisher port and its bound callbacks are included in its own allowance. SQLite
and other workspace reservations remain separate.

#### Synchronous cleanup and other-thread quanta

The existing Core lock encloses the complete synchronous cleanup frame, from
its depth/fuel observation through the original close and final depth return.
A retained worker cannot enter an ordinary quantum while another thread has
only marked cleanup interest but has not entered its close body. Actual cleanup
still selects full checks, and callback reentry still poisons the original
invocation. This does not turn a pending close, completed Future or waiter
cancellation into physical stop, nor refresh the retained operation's fuel.

No await, worker join or future wait belongs inside that frame. The four
production close callers enter synchronous originals that already serialize
their Core work; Host close observes stopped workers without waiting for them
under the lock. The SDK chunk generator's asynchronous finalizer merely returns
its reading flag outside the cleanup frame. Its actual payload/Store/parent
retirement remains the separate synchronous close, including Unknown and
pending-child retention.

Each original SDK Result delivery advance yields one cooperative event-loop
turn after its Host operation frame has exited and before exposing the borrowed
chunk. This includes empty progress chunks: a buffered consumer cannot starve a
waiting control merely by repeatedly requesting the next chunk. The suspension
holds no Core/Store lock or active fuel frame, creates no worker or permission,
and confirms no bytes. Cancellation returns the original iteration flag; the
same response still owns its unconfirmed output, input and clock until actual
child-first close succeeds. A close requested during that turn refuses delivery
and retains pending custody. This safe-point handoff is not preemption of a
synchronous Core call or a wall-clock latency guarantee.

### Original observation data within one Host operation

The ordinary Host records a private monotone operation identity after entering
its serialized operation and clears it on exit. Nested cleanup uses that scope
without refreshing fuel. The physical installation source and state checks run
under the original root, reader, name and descriptor custody. Custom root
observers retain their original callback order.

The binding lends the checked installation at the entrance to its original
physical reader. The frame is identified by the exact Instance, current output
loan, installation input, Store and reader serial. The physical adapter compares
the actual installation membership, original bytes, settings and epoch under
that transaction. The Guest uses that entry observation for the original
Account and adoption checks throughout the same bracket, and authorizes each
protected decision. The physical fences still run at the entry, effect and
return boundaries. Leaving the bracket retires the reader serial.

A closed Read lends the physical change mark sampled at SQLite entry before
selecting installation rows. In ABI 161, Common can enter the current reader
using its retained installation facts only when the previous original Read
returned and the current connection, database and change mark still match.
A miss requests physical verification of the original rows. The ordinary
Journal observes the submission epoch once inside its SQLite Read and sends
changed bytes through the existing Common epoch validator. Its observed row
remains fenced by the same read transaction and physical connection. Other
caller-specific fences are independently verified in that snapshot.

In ABI 162, the Journal Read enclosing a Saved delivery Write can also lend
its own mark. Common uses it for exact Journal facts such as the selected Run.
The separate Publication writer still checks its actual rows, cancellation,
permissions and physical COMMIT outcome at their respective boundaries.
An unmarked reader owns its verification only through its own bracket. A lost
return cannot supply a reader serial to a later scope. Publication keeps a
separate physical reader and change mark. Receipt persistence, COMMIT
uncertainty and resource retirement use their existing physical outcomes.

In ABI 163, the first delivery's exact Publication mutation offer returns the
positive serial of its physical SQLite Write on the canonical adapter. Before
COMMIT the original holder can receive the ordered applied revisions and the
retained-evidence bit for that same Write. The adapter returns this bounded
receipt only after the actual CAS operations used the offered rows and actual
SQLite changes matched them. The receipt does not acknowledge COMMIT. Common
uses it to validate its staged original plan and still requires the actual
store disposition and return before delivery can proceed.

ABI 164 passes the admitted Publication writer's scope limit with the original
first-delivery preparation. The Common operation observes bounded evidence
counts for the selected logical Request scope through `journal_observe_evidence_usage`
and includes its exact fixed reservation in the existing ordered mutation offer.
The writer applies a new reservation or checks the existing reservation in that
same transaction. The staged receipt checks both the seven applied rows and
the actual reservation changes before the owner attempts COMMIT. Existing
attempt lookup carries no reservation and uses the original read-only path.

### Saved Run observations and Result reads

The Saved Read advances from the original Run reference under one Common
parent. Its first physical Read supplies immutable original material.
Progress 1 permits a bounded planning turn after that Read returns. A
currentless turn consumes only the admitted material and reports 2 when a
physical Read is needed again. When planning completes during the first Read,
the same Read verifies the Run, installation and Result access and acquires
the descriptor child. After a yield, the next physical Read makes those checks
against its own original observation. If the descriptor transfer fails after
child acquisition, closing the same parent retires the child. An explicit
delivery lookup uses the same planning operation without acquiring a
descriptor child. Small payloads retain the single bounded physical chunk
whose digest was verified. Larger payloads keep the bounded reader and final
digest checks.

Ordinary delivery uses the retained publication view, schema, finite policy,
grant and attempt. Each physical delivery Read observes the original Run
control, exact public index and current installation. A closed Saved Read
compares the exact Run and index together in one SQLite statement. A changed
point returns to the original row observer and its typed refusal. The payload
binding uses that same source observation to check the selected Sealed record
and allocation. An explicit lookup or
terminal outcome reconciliation can reload the stored publication, independently
of the ordinary byte and CAS continuations.

Initial Saved lookup requests the reference locator and its public index in
one bounded read. The index observation remains in that invocation until
Common has admitted the original Submission and Run, including any Task or
cancellation material. Attach uses the same ordered transfer for its selected
rows. Once the Run is admitted, Common derives the four Task-material keys
and consumes their observations in original order. The final slot can only
confirm absence. SQLite withholds its body even if the row is present. The
same closed Reader covers lookup, admission of the Saved holder, and its
publication contract reads in the initial export. Common binds the new
holder inside that Read. The Host prohibits effects and checks the original
physical observations before returning from the export.

The protected descriptor step compares the exact Run and public index in the same
SQLite statement that selects the Sealed record and allocation. MoonBit
finishes admission of the planned Result on that original Reader before
interpreting the payload rows. An explicit attempt lookup finishes admission
without borrowing a payload. The ordinary Result path exposes one bounded
descriptor window through `actql_submission_advance_saved_read`.
Its 72-byte little-endian header contains the signed 64-bit Store generation,
the 32-bit canonical record extent, two one-byte routing ordinals, the signed
64-bit deadline in Unix milliseconds, and five unsigned 64-bit file facts
(file device, inode and size, then allocation device and inode). Five
unsigned 16-bit field lengths follow. The exact admitted record bytes and
the object name, digest, material CID, Store authority CID and allocation
name follow the header in that order. A trailing unsigned 32-bit word
identifies the descriptor child tied to the Read's parent. The Host checks the
reservation and opens the original directory and payload on that same
synchronous Reader before any yield. Each later stage observes the
originals required by its own boundary.

The Saved Read input carries the original Run reference, result name,
format, attempt ID and operation. The first delivery write and an explicit
attempt lookup borrow that same input from the Saved parent. The Host
samples the original clock at the existing delivery or lookup boundary and
supplies it to the corresponding export as Unix milliseconds. Common
keeps the first delivery, encoder and terminal proposal with the same
parent. Acknowledgment still comes from the corresponding original
Publication commit and physical return.

The physical Read that reaches verified EOF also supplies the original
Saved reader evidence. A payload within one bounded chunk reaches EOF
during descriptor acquisition. Larger payloads reach EOF in their last
bounded hash step, ending the SQLite read before each yield. MoonBit reuses the
descriptor observation for initial evidence only through the same physical
Reader serial. It validates current authority and the retained coordinates
at handoff. A different Reader observes the selected Sealed record and
allocation again.

The first delivery holder retains that selection before issuing its proposal.
It checks the Sealed record and allocation when preparing the first write and
again on the staged transaction before COMMIT. The physical Host reobserves
the exact admitted FD at those boundaries. It forwards actual COMMIT outcomes
and keeps the same reader facts through descriptor handoff.

The initial Saved payload entry uses the same selected Result and Sealed
record, then observes the Sealed record, allocation and streaming delivery
state in one bounded read. The guest decodes the original sealed clock in
that call and completes the codec and input preparation there. The Host
checks the descriptor it opens, and chunk production observes fresh current
state before any output can be exposed. An already verified single chunk
needs no further file read. Its chunk production checks currentness and
sink readiness in the same call. A descriptor that must advance first uses
the separate input check before the physical read.

Terminal delivery proposes the receipt, record and head in a three-row CAS
group and validates those exact rows before COMMIT. A successful physical
COMMIT advances the same validated Core proposal to its terminal state. The
separate attempt lookup remains available after an Unknown or later explicit
lookup. Write-side currentness and the public terminal/cleanup checks still
run at their original boundaries.

For ordinary submitted Run material, an exact output-length check uses the
same retained Core projection before the original bytes cross the Host
boundary. Ready admission writes the retained Task material with the original
Run and Submission under the same conditional transaction.

The explicit journal audit checks retained membership through its existing
bounded read. Ordinary SDK admission and Saved lookup use indexed custody,
including the original issued and retained usage facts and exact selected
Run and Submission. A missing current original fails closed.

Within the owned ordinary connection, a live Reader may retain its admitted
physical snapshot facts only for the duration of that Read. The Store checks the
same operation, physical current and original generation before using those facts.

The transaction owner and its namespace Reader share successful metadata
comparisons against the same expected bytes. SQLite writes invalidate that
observation before precommit checks. A new transaction, postcommit check or
Wasm effect boundary performs the required physical comparison again.
After COMMIT, a bounded set of fences fits in one new SQLite statement.

The Python Store compares the complete adoption singleton and selected settings
inventory in one bounded SQLite statement. The same Reader can reuse a successful
comparison while the connection, transaction, mutation count and expected bytes
still match. Every protected use checks the retained physical files. New Readers
and changed snapshots compare the original inventories again.

The Saved reference lookup and publication dependency read each admit their
Account and selected Read purpose on entry. Each closed phase holds the same guest configuration and physical
Reader until its final serial check. Journal imports guard the original
transaction and statement epoch as they transport rows. An intervening effect
ends the phase and prevents publication of its result. A later phase acquires
its own observation before reading.

Run attachment completes the journal lookup and produces the Common Saved Run
admission directly. The same closed Read covers lookup and projection. The
Host copies at most 4,096 bytes from `actql_submission_read_saved_admission`
under the original Store Reader and verifies its unchanged statement epoch.
Missing or unadmitted Runs are refused by Common. A later status or Result
read establishes its own current authority.

Start and publication material, live Publisher and Task steps reobserve
the original admission or claim inside the same bound Read. The Common
journal operation state lends that read only while validation is active.
The original submission decode reservation stays current through each row
read. The Host reports the original reader
serial through `journal_read_scope`, with separate selectors for Saved
evidence and the live claim. The sampled live selector returns the same
positive serial and writes one fixed 40-byte little-endian observation.
It contains the Store device and inode as unsigned 64-bit values, followed
by SQLite's raw signed integer as an i64, the last confirmed stamped Read
return as a u64, and the Store writer serial as an i64. A zero Read return
provides no previous observation. A writer serial of -1 reports unresolved
physical write custody. Every original Store writer changes the serial or
invalidates it before its first mutation. The physical reader samples it
before row observations in the same transaction. A closed live Read without
an eligible sample returns its scope serial without copying an observation.
The live proof starts after the fresh Account
and installation check and ends before the next provider or Publisher
effect. A changed reader, statement epoch or interrupted invocation cannot
confirm that proof. Suppliers outside a closed span still perform their
physical current checks at the row boundaries.

The ordinary live Task driver samples at reservation and drive. Common can
carry forward the exact Run and Submission coordinates and complete bounded
Task observations for the same live Step and retained Submission. The Run
and Submission bodies stay with their original owners. The previous Read
must have returned, and the peer mark and local writer serial must match.
Installation and Account checks still run at their original boundaries.

The ordinary SQLite write observation samples the physical stamp after
`BEGIN IMMEDIATE` and before the first mutation. Its report preserves the
physical reply, same-connection transaction state and the original writer's
return separately. A confirmed COMMIT with a refused return supplies no
acknowledgement. A lost COMMIT reply retains the original failure and
requires the existing read-only reconciliation.

### Claimed source-free journal continuation

A current SDK Run resolves through its selected Submission, exact Run, retained
Task material and issued locator. Common checks the original claim and selected
cancellation facts under the same configuration and physical Read. A changed
or unavailable original refuses. Currentness, terminal publication and Store
acknowledgement retain their own checks and lifetimes.

A saved payload response retains its same original Saved-read carrier. After
its payload, first workspace and clock have actually returned, response close
retires that carrier through its existing child-first cleanup, including the
original allocation-area descriptor. A pending return keeps the same response
and carrier; it does not repeat already acknowledged child closes or reacquire
an area. Cleanup association checks the same nominal carrier even when partial
construction has already entered closing; it does not require an active
permission or enable another read. Client close remains the owner of partial
acquisitions that never reached a response. No file, stored receipt, Run or reserved disk capacity is
deleted or replayed by this retirement.

The private saved-Result acquisition returns its already bounded and checked
metadata together with the same retained Core output. Its immediate caller
uses that original parsed DATA instead of reparsing the output inside another
current observation. This adds no cache, permission or lifetime token. Later
payload acquisition, physical reads, callbacks and delivery keep their existing
current checks and original failure/cleanup ownership.

The matched installed Local Host and Core use private submission kind 13 for
Saved Result preparation. The existing ABI signatures and synchronous kind 6
remain valid. Kind 13 returns `1` from `submission.produce` while the original
preparation is pending and `0` only after the result wire has been supplied.
An unavailable or refused turn never supplies a partial wire. The normal wheel
cohort binds the Host and module that implement this selector together.

After the installed Host consumes and drops the kind-13 metadata packet, it
clears the same ticket's original cached bytes under the Core lock before
using the existing submission transport retirement call on that parent.
The Core drops the consumed wire and returns its two Wasm transfer bounds and
two matching physical copy bounds. The remaining physical allowance covers the
original control holders. This leaves the same projection, input borrow,
current checks and payload children active. Failure leaves the parent available
for cleanup only. The slot's physical cleanup callback and final settlement
still run during its ordinary close. There is no capacity increase or new
scalar ABI entry.

The same saved projection keeps the original commit owner, view, and captured
rows. Each continuation opens a fresh current reader, checks the exact selected
snapshot and consumed publication rows against their original key, revision and
bytes, and runs the full cancellation inventory before advancing the existing
owner. The actual schema selected at admission is retained with that same
preparation in the observed-phase scalar. A later unsupported schema gives the
physical refusal. A different supported schema refuses continuation before
querying the retained rows. The preparation and observed-commit phases retain
the existing limit of 250000 advances of 256 work units each. The scalar
remaining count occupies the existing readiness slot. Failure leaves the same
preparation for close.

The Host releases the Core lock, current reader and SQLite transaction before
yielding. Each physical hash turn rechecks the original saved payload row,
reservation and file and hashes at most one existing bounded chunk. Both Saved
preparation paths charge their six-field selection tuple of original references
to the same output reservation before the first read. The Host returns the
chunk and current reader before yielding. Full digest and EOF verification
precede Result evidence and delivery.
One original Host operation owns the entire preparation allowance. Reader
cancellation unwinds that operation and closes its existing read loans without
cancelling a Run. Incomplete close retains the same carrier for later cleanup.

A repeated submit first observes the authenticated original submission under
the same current Store snapshot. A ready record with the same intent returns
its existing admission without preparation, dispatch or a new executable Run.
A different retained intent returns the existing intent-conflict outcome;
lookup refusal cannot fall through to fresh preparation. This DATA response
does not supply the retained prepared input needed for executable restoration.

New ready admissions retain the original bounded task-material codec wire in
the same transaction as the Run, ready row and issuance counter. An optional
Run-row CID binds that exact wire. Up to three immutable UTF-8 chunks preserve
the existing 131072-byte physical row and 262144-byte logical material bounds;
complete inventory and selected-snapshot checks reject missing, extra, foreign
or changed chunks. Absent historical material is never regenerated or backfilled.

Executable restoration uses the existing canonical decoder against the saved
full Definition, invocation and authorization evidence. Its nominal saved
carrier binds the same retained prepared input, original authored intent and
document without ordinary submitted preparation or lowering. Original finite
and publication policies are restored separately. Existing current Activation,
control flags, Store binding and child-first retirement remain mandatory;
reference-only status and Result reads do not acquire that executable purpose.
Private ABI79 adds the two original restoration bindings and rejects older
installed modules through the existing exact export/ABI contract.

Cold status uses the existing reference-only submission projection and retains
its original saved snapshot until output cleanup. It returns only a saved SDK
state whose original observation key and public revision match the same Run.
It neither refreshes availability nor issues an observation clock or counter.
The existing validation export forwards both saved state and saved original
metadata projections to the same retained-lookup validator, alongside the
existing lookup and Result projections. Its private kind selection does not
replace original snapshot, current, configuration, full wire or output-lifetime
checks. Missing original snapshots still refuse before observation; no success
or live Run can be inferred from the projection kind alone.
Missing historical state remains unavailable, and refused validation retains
the same output/input loans. The live Run status/observation path stays separate.

A durable Client reference identifies saved originals, rather than a process-local
Run object. The original installation binding observes one current Store
snapshot. The legacy format retains its complete submitted-row inventory;
the indexed owned format uses the existing selected-original reader. Both
validate the saved observation originals, Run and submission identities, current
authorization, cancellation and original adoption scope before exposing attach
or lookup. Missing older observation originals remain unavailable; they are not
backfilled from a newly compiled Program, current defaults or another Run.

First acceptance supplies the same captured observation originals to both the
submitted-row Owner and the same-transaction Run inventory/CAS candidate. Their
complete initial row bodies must agree before any write. The optional original
is checked against the Run definition; legacy candidates keep their existing
bytes, and retained lookup does not backfill missing originals.

The SDK ready-row producer also projects the existing subordinate Run-reference
locator from the same admitted Submission reference, original Request and Run
Definition. Python saves its exact bounded key and reference wire with the Run,
ready row, issuance CAS and task-material chunks in that original transaction.
It neither derives a second identity nor interprets the locator as custody,
current authority, an admission, a completeness witness or COMMIT acknowledgement.
A locator insert conflict rolls back the same transaction; attempted-COMMIT
uncertainty retains the same original output and never repeats the write.

The original indexed catalog and same-source mandatory atomic writer bind the
retained data to the selected read; an expired reference still selects its saved
original and never renews admission. A cold Run reference reads the exact tuple
locator, original Submission and linked Run, including their bounded task
materials and complete selected nested validator. Missing, ambiguous, corrupt or
foreign locators refuse; an indexed-read error never falls through to a scan,
fresh preparation, reissue or resend. Explicit unrelated integrity inspection
is separate from this selected read. The catalog check and locator are both
required. A read never reconstructs an absent locator.

A saved Result read validates the complete stored publication graph and the
selected manifest occurrence through the existing publication Owner. Its nominal
read source retains the exact finite policy and stored view. The shared SDK read
Owner still issues the read grant and observes delivery evidence under current
authorization; publication metadata alone is neither permission nor a physical
acknowledgment. Live publication preparation and writes cannot use this saved
source. Delivery-attempt lookup only observes the original attempt in the same
snapshot and creates no grant, payload Reader or first delivery.

The completed saved source may project only its already retained immutable
request and Run Definition into the existing exact-wire bounded row decoder.
Foreign or changed identity and the full nested row retain original admission.
During same-holder revalidation, its original typed Submission reference selects
fresh submitted and linked Run rows through the existing Common reader. Both
keys, revisions and bodies must match the retained originals. Current Run and
Result permissions, cancellation inspection, publication fences and physical
snapshot/cleanup duties remain; the reference is DATA, never an Allow or proof
of currentness. Initial and cold admission retain their complete path. Unrelated
historical payload integrity is a separate inspection rather than this selected
ordinary read's prerequisite.

Within that completed holder, the same original Snapshot can be reobserved as
immutable DATA when both fresh Submission and Run keys, revisions and complete
bodies are byte-exact. This preserves the original nested validator's result;
it does not assert that a different validator ran. The caller binds the actual
completed source identity, original admission relationship and fixed limits
before selecting this route. Missing or changed correspondence takes the full
existing selected-row reader, including all nested Policy, evidence and saved
state admission. Cancellation still runs before confirmed absence is returned,
and all current, publication-row and physical Reader fences remain independent.
Initial, incomplete and cold holders cannot select original-data reobservation.

The Host registers its operation carrier before acquiring children. It restores
the saved allocation directory and opens the committed generation in the
installation's Result Root with no-follow, identity, size and digest checks. It
neither creates a Writer nor finalizes an object again. Copied contract values
have ordinary runtime lifetimes; live descriptor loans, transfer outputs and
actual Store transactions retain their explicit original cleanup duties.
Partial preparation and failed returns preserve the same carrier for child-first
close, without reopening, re-reserving, replaying SQL or resending a submission.
These saved read operations do not supply unfinished status, wait or recovery
operations, and do not infer their success from an attached reference.

Within one saved payload observation, the original validator's typed binding
is consumed directly after the exact payload/allocation row fences. Reprojecting
that binding does not re-run the identical validator within the same call.
Nothing is cached across calls or snapshots: current authorization, original
parent identity, complete saved graph and physical row checks still run for each
observation. The finite operation ceiling bounds this work without promising
that every admitted input fits or refreshing any exhausted operation.

A trapped synchronous Wasm call can retain its in-call exclusion latch because
the ordinary return continuation did not execute. After that exact call has
unwound, the serialized Host may enter terminal saved-read cleanup with its
independent finite cleanup allowance. The private entrance spends normal Core
entry before retiring only the same saved parent's synchronous record/export
latches. It does not clear attempted operations, unknown transactions, delivery
state, physical stop/cleanup facts or buffer loans. Projection loans close before
their Store workspaces; every Reader, descriptor, input and parent still follows
its original child-first acknowledgment path. A live or reentrant invocation
cannot enter this cleanup path, and normal work never resumes from it.

The sealed Reader-facts path runs the original payload binding first, then the
physical snapshot validator. An eligible closed standard Wasmtime reader uses
the private paired mode of `validate_payload_binding` in the matching installed
guest. It first uses the exact zero-handle query with Result set to the minimum
signed 32-bit value. The guest must return 1. A refusal or unrecognized response
stops the operation with the original capability code. Readers ineligible for
the paired mode still use the standalone binding and snapshot validators.

In this mode Result selects the two original 0–7 coordinates as
`-1073741824 - (8 * result + binding)`. The last argument is the same sealed
snapshot input handle. Core performs both validations in their original order,
and their refusals retain their original roles. After a complete first census,
the second validation can reuse it only under the existing uninterrupted
closed-reader proof. All point reads and fences, and the snapshot's original
physical generation comparison, still run. Older suppliers and an interrupted
proof use full validation. Nothing from the pair survives the invocation.
The original terminal Store can supply a fresh observation for the pair
before and after each of its three staged CAS writes. It ends the
observation before entering CAS and captures the next one after actual
write success. In each invocation, binding still performs a complete first
census and snapshot validation can reuse only that invocation's census.

Only success of both judgments and the final original physical observation retains
same-owner immutable material. A failed enclosing current/physical observation
discards that material, retaining only the same cleanup loans. Successful binding
is recorded only after the whole original Store/current frame returns.

Only the existing bound Saved SDK callers consume that successful material.
Their public Source, Sealed record, selected binding, access and finish-current
checks remain mandatory, as do fresh descriptor observations and the complete
public Host current, Journal and transfer paths. After staging the original
terminal CAS, the precommit caller may reobserve that exact sealed physical
material before entering Core. Core still validates the complete staged
terminal graph, and the Host still performs both full Reader-fact validators
after Core returns and before COMMIT. Missing, changed, unbound or live material
takes complete validation at entry. Failure discards the bound material
observation and retains the same cleanup loans. This supplies no active custody
transport or lifetime optimization, capacity, permission, current-row proof
or physical acknowledgment. The full public ABI78 Core validators remain
available as independent exports.

The terminal proposal reads the retained attempt's evidence, usage and head in
one bounded group. Common derives a second group after producing the successor.
That group observes absence for its new contracts and reads the exact original
head. Both groups use the same prewrite reader. The postwrite validation reads
the staged successor in its own observation before physical COMMIT.

### Accepted preparation failure

Local submission retains the unchecked original intent in `preparing` before
invoking its original parser and Checker. The preparation handle retains its
typed outcome separately from plan counts. A known preparation failure does not
turn a negative count, trap, failed current check or uncertain transaction into
a semantic refusal. It also cannot undo the earlier submission acceptance.

The same failed preparation and accepted intent select a bounded canonical
`preparation_failed` row candidate. The Host revalidates that original candidate
inside the existing fenced Store CAS, then independently reads the same
submission reference before returning `SubmissionPreparationFailed`. No Run or
dispatch is issued. COMMIT uncertainty preserves the original loans and remains
Unknown; this path never retries the write, parser or Checker. Repeated lookup
or submission of the same retained terminal observes that outcome rather than
preparing it again. A distinct submission continues through normal admission.

The source-free and published Source preparation paths use the same Common
query-order projection as Node. Missing aggregate-local order selects
`ClientProgramAggregateOrderRequired` with `invalid_input`. An unresolved
checked order selects `ClientProgramOrderUnresolved` with `operation_failed`.
Both are retained in the existing Problem and read back from the original
submission. The public Check reason contract continues to describe its own
analysis outcome.

The optional physical problem fields are absent from older preparing/ready
rows, whose canonical bytes remain unchanged. Native readers retain the same
failure as terminal DATA and refuse fresh execution from that reference.

### Published Source preparation originals

An issued submitted preparation may retain the original published Source
computation beside its original submitted intent. Its environment retains the
same publication wire that was admitted with that environment. The existing
Source constructor selects Pure or Effect from the original authored program;
the Wasm preparation does not lower that program again or infer its kind from
counts. Access requires the same intent and environment originals and the
retained publication, rather than equal serialized substitutes.

For Pure, a checked view exposes the same existing prepared program and durable
document through the existing submitted-preparation carrier. Effect has no such
Pure view. Its graph supplies preparation counts only; those counts and the
ready outcome issue no Run, permission, physical target or executable restore.
The existing Run and material constructors must separately consume the original
Effect computation with their complete parent and lifetime checks.

The issued preparation retains a typed Source failure without reparsing on
subsequent observation. Failure projection reads that retained issue, while
changed original references refuse access. The preparation's existing input
borrow and environment dependency remain held until the same close operation
returns them. Source-free, structured-program and saved-material restoration
paths preserve their existing constructors and checks. This adds no Wasm
export, signature or ABI version; the changed implementation still requires a
genuinely matching module before a Host may consume it.

### Published Source request binding

A published Source's submitted carrier retains both the original input intent
and its exact prepared input. Existing Local Run constructors accept that
optional carrier only with the same prepared-input reference. They derive the
request through the existing canonical request function using the retained
intent CID. Omission preserves the legacy source-free input domain and all
existing request preimages. This carrier is not a new authorization or issuer.

The SDK caller uses that same request for lookup before Policy, compilation or
Run issuance, and forwards the same carrier into the existing Run constructor.
The Source/submitted views must retain the same original intent and checked
Pure program; equal replacement views refuse before that handoff. The existing
current, Account, submission, epoch and interruption checks remain in place.

For a saved SDK Run in this input domain, the original saved Submission and
canonical material decoder supply the retained submitted carrier. Restoration
recomputes only the request identity from those saved originals and compares
it with the retained request, complete expected Definition CID, context and
policy. It keeps the codec's original execution program and compilation; it
does not prepare authored input, issue a replacement Run or refresh authority.
Legacy saved requests retain their omitted-carrier path. This binding does not
make an Effect computation a Pure Run or enable physical work, approval or
continuation through an incomplete Effect Host.

### Adjacent payload preparation observations

The shared first-delivery preparation enters its validated phase after
checking the staged original seven rows and current authority. The Host
reports the actual COMMIT outcome on this same holder after the physical
transaction. Only the confirmed transition enables payload preparation.
An unknown outcome retains the original attempt for lookup and cleanup.

After original read evidence and first delivery are durably acknowledged, Saved
prepares the codecs, selects the Core-issued Result/binding ordinals, binds the
Sealed record and checks input readiness in one Store read. Live prepares its
codecs and control projection in its existing read, then binds the record and
checks input readiness together. Each selected reader is the same nominal fact
from its complete inventory. The transaction ends before descriptor acquisition.
The Host observes current again after acquisition and before its next input.

The original frame performs its File, Account and currentness checks. The
codec preparation export returns both coordinates as `8 * result + binding`
from the same admitted view for Live and Saved. Each coordinate is in 0..7.
The Host selects the corresponding original physical fact from its inventory,
and Core checks that exact record at binding. A preparation refusal or failed
terminal currentness check leaves the original loans in cleanup custody.

The selected Saved delivery exports begin with their current observation.
This applies to payload codec and input preparation, chunk production and
the separate readback after terminal commit. These exports take only the
decoded timestamp from the sealed clock and keep it local to the call.
The Host returns its clock input through its existing cleanup.
Rechecking an already produced chunk starts its own export and census.
The original delivery Store closes the proposal read phase before consuming
either CAS group. The same transaction and reader keep their cumulative copy
and query budgets. The first delivery captures a new closed observation after
the seventh original row is staged. Terminal delivery captures a new closed
observation after its writes. Each precommit export can observe its own
ordered staged rows through one bounded body transfer. The physical COMMIT
and its outcome remain separate from that observation.

Before preparing first delivery, MoonBit derives the three contract keys
and the head key that must be absent. The closed prewrite Reader observes
those four exact positions together, with zero body bytes allowed. An
occupied position or read failure retains its original ordinal. During both
ordinary delivery CAS groups, SQLite's keyed insert and generation-qualified
update supply the storage conflict decision. Retained evidence still requires
its exact predecessor generation and bytes. The later validation observes
the staged original rows before reporting the physical COMMIT outcome.

On an eligible Saved read, the Host compares groups of immutable publication
bodies and generations against that phase's exact SQLite snapshot. A known
change or a malformed row is a refusal in the same snapshot. Unsupported
proof keeps the point reader active. All authority and Result selection
remain in Core, and the physical comparison supplies no permission to retain
the proof across a write, effect, invocation return, or await.

After admitting the stored index, Core derives each publication dependency
phase from the admitted bodies. The Saved metadata projection requests at
most eight exact contract keys and supplies bounded response space on the
same reader. If the page requires more space, SQLite returns its geometry
without retrieving BLOB values. Core supplies that space or takes a smaller
ordered prefix within the same invocation. One subsequent phase uses only
dependencies derived from contracts that Core has already admitted. The Host
never interprets a contract or discovers dependencies from its contents.
For an ordered pair, Common can request the prepaid transfer when the
complete upper bound fits the response envelope. The physical Reader checks
its remaining copy budget and either supplies each body from its first
indexed observation or declines before any query. Only Common can then
select a geometry observation of the same targets.
An eligible guest can ask the existing current operation import about
optional unchanged-reader proof
support using ticket zero, which cannot name a loan. Result 1 opts in. Result 0
or the original unallocated-ticket refusal leaves full validation active. The
separate catalog check acknowledges the exact current schema on that Reader
and refuses unsupported catalogs before selecting a row.

Only after opt-in does the guest ask for proof with its negated live ticket.
This query returns 1 for the same unchanged read, 0 after proof becomes
unavailable, or the original refusal. The fallback applies to unavailable
proof. The live-ticket query preserves any actual current or storage failure.

Subsequent checks can skip only the census already accepted inside this
export. Selected physical rows, current, schema, policy, binding, and receipt
checks still run. The proof expires at any effect import or export return.
Nothing crosses a SQLite reader, chunk, operation, or await. The optimization
adds no retained census rows. Existing current and cleanup ownership remain
with the original invocation.

The supported synchronous Saved delivery exports may admit a closed read
after observing the selected Run and index. Their callbacks then use that
invocation's admitted physical Reader and check the same Core owners. The
Host rejects an unexpected effect before invoking it and checks the
original files and SQLite frame before returning from Wasm. The write
owner starts a separate precommit observation after staging its rows.

When Saved payload preparation or chunk production traps, the response can
still hold an original output and clock input. Once the trapped invocation
is quiescent, the response enters the existing terminal Saved retirement on
that same parent before closing those children. Retirement permits the
actual child close and stop calls to run. Their refusal still retains the
original loans, and the read failure stays primary.


### Original Source carrier during Run restoration

The original request input domain selects the retained submitted carrier for
both SDK and non-SDK restoration. A Source-bearing request must keep the same
carrier bound to its original prepared input, even when only the codec-bound
carrier remains and a live Source view is absent. Selecting an SDK profile is
not a prerequisite for preserving that request identity. The legacy source-free
input domain retains its existing absence of this optional carrier.

The actual restore caller passes this original unchanged to the existing
bounded materials restoration. That codec's compiled Owner, expected complete
Definition CID, current authorization, context and policy checks still apply.
Restoration neither prepares the submitted Source again nor issues another
request, Run, dispatch, lifetime or physical acknowledgment.

### Original platform Store and Memory

The ordinary platform runtime retains the same `LocalCore`, Wasmtime Store,
Instance, export table and Memory after instantiation and ABI validation. Its
private observation records those original objects, the original process and
Store context before fallible memory-type inspection. It does not select a
native holding or create another lifecycle Owner. The current Memory byte
length is observation DATA; neither its maximum nor a logical Resource limit
issues a Request allocation, parent admission or a physical-stop receipt.

Ordinary Core entry and return, bulk-copy entry and unsupported execution-child
callbacks check that same original. The callback also checks its real Caller
Store and exported Memory, with the original nonce as correlation only. Growth
of the same Memory is permitted within the existing selected bound; a cached
address is not used as a fixed arena. Replacing or losing the original during
an entered call refuses its return and preserves the existing closing fence.
Unsupported child imports continue to refuse rather than granting from this
observation. Complete Request constructor, input, output and failed-child
backing still belongs to its original Resource admission.

Core cleanup retains the same instance and observation if Store close fails.
Metadata is cleared only after that same Store closes successfully. A logical
pool close or a metadata observation is not the physical acknowledgement. The
existing native-holding observer and imported-child profile remain separate.

### Platform VM capacity and input-pool binding

Private scalar ABI 86 adds the fixed `platform_vm_observation` import and the
`open_platform` entry. The observation checks the same captured Store, Instance,
Memory and real Caller. Its state and immutable selected maximum are DATA;
ordinary initialization binds them to its existing Root and VM reservation
before opening the platform input pool. The public Client supplies neither this
port nor a callback, address, capacity original or allocation domain. Diagnostic
scalar opening and the existing original native/imported-child entrance remain
separate. An absent platform original refuses; it does not fall back to either.

The opaque `PlatformVMCapacity` is a view of that same Resource reservation,
not another allocator or lifecycle Owner. Equal limits on a different Root,
reservation or copied view do not match. Closing and lost observations fence
new claims on that original; a later observation does not clear the fence.
The non-Wasm fixed port remains unavailable.

#### Demand-sized working claims

`PlatformVMWorkingCapacity` is an original view of one shared allocation on
that same VM reservation. Its supplier must already back the entry/controller
prefix before calling the constructor. The retained and execution extents are
the complete simultaneous demand, not the unused policy ceilings. Growth checks
the same live VM original and the original Resource mutation fence, then updates
the same allocation atomically. A failed grow leaves its previous extents and
sibling/input allocations unchanged. Earlier retained and execution peaks stay
charged until cleanup; a smaller later quote does not release them.

Construction and exported-body users retain the existing `SharedBorrow` before
use. Closing forbids new growth and borrowers, but cannot release an allocation
with outstanding borrowers. Only their original after-use returns permit the
enclosing owner to finish cleanup of this suballocation. That operation does
not return the whole VM reservation or acknowledge physical Store destruction.
Other shared allocations retain their existing fixed-size behavior; only the
closed original VM working-claim implementation changes its own byte extent.

This view does not issue an imported child, a Request admission, a resource
policy, a read/send grant or a Run. The installing Host must connect its actual
original preparation admission, controller/constructor/output overlap and
failure retirement to these claims. Equal byte counts alone cannot replace that
connection. Node and mapped/native backing retain their own existing contracts.

#### Staged platform input construction

Platform input sealing owns its decoded input tree before a Request can borrow
it. The transfer's two wire copies alone do not cover that tree. The original
Buffer slot therefore retains a separate demand-sized working claim on the
same VM capacity. The existing Source preflight-control inventory and actual
wire length fund UTF-8 decoding and initial scalar preflight. The preflight's
observed node/depth geometry then selects the existing preserving-parser
construction inventory before grammar/tree allocation. Long scalar text is
not treated as one node per character, and the unused configured node/depth
limits are not allocated in advance.

The same Source cursor transfers once from preflight to grammar. The selected
data-key mode preserves original Unicode and keys; the default scalar, imported
and Native input paths keep their existing decoder. The configured planning
limit bounds both parser phases together for this original Buffer slot. Each
poll spends from that single allowance. The installed Host's existing outer
operation fuel also covers all transfers and resumptions in the operation.
Transport parsing spends the Buffer slot's allowance. The Root accounts for
Run planning separately.

The Buffer slot retains its working claim and any failed/interrupted cursor
before those constructors can trap. A started failed parser is not replaced
by another seal on the same handle. Existing borrowers and the original input
cleanup must finish before the slot cuts its parser/tree aliases and returns
that suballocation. Returning a Buffer borrow does not itself retire the tree.
Parser capacity refusal, input error and physical cleanup pending keep their
existing distinct Host codes. Neither successful sealing nor cleanup grants
Source checking, Run execution or physical Store retirement.

#### Original child policy and acquired byte window

An in-process exclusive child may retain a declared policy larger than its
initial physical payload. `initial_window` selects only this closed, single
child purpose. The existing default mapped-extent route and VM working route
keep their original rules. The ticket and imported child origin retain the
same current byte window separately from `Ledger.limits`; these two additional
reference slots and the shared Ref byte-counter/Option constructor need backing in
the original entry envelope before delegation. They are not another Resource
or a physical receipt.

`check_backed_original_child_window_demand` checks the same live projection,
runtime, current state and declared policy only. It reserves nothing and
returns no reusable current proof or permission to construct. Every canonical
child byte reserve/resize still checks retained plus execution against its current acquired pooled window in the
existing closed Resource cut, before usage or serial mutation. Reporting also
cannot claim bytes outside that window. No external current callback or I/O
is added merely to read the window.

The same physical issuer can pass `acquire_window` through
`prepare_backed_initialization_admission` to
`prepare_backed_original_child_ledger`. This optional callback is retained only
on that original growable-window origin, including its later initialized
Request continuation. The original entry envelope must cover its additional
optional reference, acquisition-busy scalar and actual closure/captures before
frame construction. Fixed-window and VM callers omit it and keep their existing
behavior. It cannot issue an owner, Ledger, reservation, authority or receipt.

Only a canonical child reserve/resize whose simultaneous retained-plus-execution
demand exceeds that acquired pool invokes the callback. Common supplies the
actual total vector after its policy checks; Native does not duplicate the
preparation tariff. The callback acquires only pool backing, independently of
raw contiguous constructor geometry. An `Ok` return alone grants no bytes:
the same original/current/window and policy must still cover the demand before
the existing reservation mutation. A child-mutation fence spans acquisition and
its final current callback, rejecting reentrant reserve/resize/report. Original
window observation and actual acquisition completion remain usable inside that
boundary. Stop cuts the retained callback reference and prevents the pending
debit. Failure leaves the old reservation unchanged and the physical issuer
retains its original pending acquisition and cleanup; no refund or ACK follows.

`read_backed_original_child_window_bytes` observes that same acquired pool
through the original projection/runtime and the shared current/closing fence.
It does not return a reusable current proof, grant a reservation or describe a
contiguous Native allocation. The physical owner keeps raw constructor geometry
separate from the pool needed by all simultaneously held/reserved bytes; the
later canonical Read resize still admits actual demand against both policy and
the acquired pool. A pending parent reservation does not change this value.

The physical owner next reserves the complete addition on the same parent,
retains that original `SharedCapacityGrowth`, and acquires its actual payload
and receipt. Only then may it call
`complete_backed_original_child_window_after_acquisition` with the same
projection/runtime/growth, receipt-derived usable bytes excluding controls,
from that receipt. The Resource owner checks same-parent membership, positive
usable growth, overflow and the charged addition,
then completes that pending growth and adds those usable bytes to the same
child window in one
synchronous current cut. The caller must not complete the growth a second
time. Only the subsequent same-Read resize admits payload construction. The lower
`complete_backed_execution_window_after_acquisition` accepts the existing
region/provider/child/ticket before any live projection or imported Ledger
exists; both entrances use one private closed current cut and the same byte
counter. Neither constructs a substitute runtime or Root.

Native additions may be discontiguous. Their complete original mappings and
controls stay charged to the parent's control allocation; the original mapped
extent, address, loan and exclusion range never expand by arithmetic. Unknown,
partial acquisition, a lost completion or current/closing refusal keeps the
pending growth and physical cleanup duties. Neither window publication nor
Read settlement is a physical stop or cleanup ACK. Existing attempt, work,
transfer and consumed history remain unchanged. The portable window controls
exercise these logical identities and refusal paths with explicit physical
owner stand-ins; actual Native receipt/backing and ordinary acceptance require
their separate installed consumer connection.

#### Original Request admission and demand growth

The fixed platform preparation connection uses the existing backed region,
execution delegation, read use, live projection and `BackedPreparationAdmission`.
It does not create another admission framework or Root. Its caller already
funds the complete entry prefix, including region, origin, callback and receipt
controls. The region snapshots those original entry extents once. Only one
exclusive child can use this working claim; its extent describes current
allocation coordinates, not a mapped address or a promise to allocate policy
ceilings. Mapped and Native regions keep their existing fixed-window rules.

The existing delegation still reserves and reports the same nonbyte quotas on
the parent. Its existing logical byte projection avoids charging VM backing a
second time. Full child byte usage remains bounded and retained separately.
For a platform region, every canonical reservation or byte resize first claims
the entry prefix plus the child's complete retained/scratch coexistence from
the same VM. That fixed private Resource cut invokes no external callback
between validating demand and committing the ledger mutation. If physical
coexistence is insufficient, the old usage, serial and allocation remain
unchanged. Other imported origins have no platform binding and keep their
existing mutation path.

Reports cannot grow this claim or substitute for backing before construction.
Closing forbids new admission while existing covered disposal remains possible.
Original construction and body borrowers must retire before the child becomes
quiescent. The same enclosing owner then supplies its actual runtime/reader
retirement to the existing after-owner-ACK boundary, returns the read borrow,
settles the original delegation and closes its region. Only then can it finish
cleanup of the working suballocation. Neither logical quiescence nor a successful
report acknowledges physical Store destruction or returns the VM reservation.
The ordinary Host must retain this complete original chain before entering the
shared Request driver; numeric limits or a detached prepared value do not
replace that connection.

A platform input pool claims its actual mutable/immutable wire overlap from the
same existing VM capacity rather than reserving another whole execution pool.
Its separately supplied external-copy allowance remains separately charged on
the same Root. Pool limits are bounds, not allocations of their unused maximum.
The existing borrower, original stop, cleanup and shared-allocation release
sequence remains mandatory. Closing the pool settles only its own suballocations;
it does not return the VM reservation or retire the physical Store. The enclosing
Instance may mark that reservation closing for cleanup; the original Root/Store
retains its charge until existing physical retirement. The fixed memory maximum and
ordinary platform/no-native-provider profile are unchanged.

This connection does not by itself fund Request syntax, checking, compilation,
Plan, output, failed-child or retained Run overlap. Preparation input admission
checks the same original VM, but complete Request demand must still be claimed
before those constructors run. Neither this membership view nor remaining-byte
DATA supplies that missing Request admission. Source and component checks must
not be promoted to installed-image, durable approval, Saved or normal acceptance.
The diagnostic ABI cases use real Wasmtime VM/Root/buffers with explicit
physical-reader stop and cleanup ports; those ports are not a provider's live
reader or physical-stop proof.

### Immutable SDK Run row validation

The existing Run may retain one result of its exact pure journal-row decoder and
SDK structural validator. This is codec DATA under the same Run, not a saved
inventory, current Account, publication grant or physical-start acknowledgement.
Every task/start/material boundary still performs fresh physical reads and
current/authorization checks, including cancellation inspection. Namespace
admission, initial start confirmation, cold recovery and legacy lookup retain
their complete inventories. An already confirmed live SDK continuation uses
the narrower original-row boundary below; it does not claim an inventory audit.
Reuse requires the same selected Run key, physical revision and complete row
bytes. Changed, foreign or missing observations use the original full validation
or refusal; a previous successful result never supplies a missing physical row.

The nominal decoder result can also avoid re-admitting those identical bytes in
nested saved-row/publication validators. Their original Plan/preparation,
submitted-row, revision, monotonic flag, policy, current and publication-binding
checks still execute. Construction observers retain their complete invocation;
when one is selected, the decoder performs its original parse and handoff rather
than claiming that an older constructor ran. Other callers retain the unchanged
full decoder by default. No public reference, wire field, ABI number or permission
is added by this pure retention token.

The same existing Root Ledger reserves row/text/record retention and bounded
parser/encoder scratch before the cell is constructed. The selected decoder's
existing byte/node/depth bounds determine that geometry; they do not grant more
capacity. Only one cell is retained. Replacement first disposes the old pure cell
and settles its token. A failed constructor keeps its reservation reachable;
success releases temporary scratch while retaining the immutable result's charge.
The original Run close refuses while its existing children remain and then
settles this cell before returning the original input borrow. It does not
acknowledge physical work, cancel a Run, clear a trap or reset fuel.

### One-read outer Run decoding

One original journal inspection may retain pure outer Run decoder tuples for
identical physical namespace, key, revision and complete bytes. This storage
belongs to its existing journal child and expires with that read frame. It is
not a saved inventory, current Account, grant, COMMIT acknowledgement or permission
to issue work. Every physical scan/read, original relationship and mutable
current/Account/cancellation gate still executes. The SDK Policy, evidence and
unsupported-Effect validator also runs on every tuple reuse. A different frame,
transaction, row or decoder purpose cannot consume the retained tuple.

The existing Root Ledger admits the actual cold request/Definition and row
constructor geometry, linked-cell storage and distinct fresh selected-row copy
before retention. The logical geometry is shared with the Native codec;
Native raw allocation/layout bounds remain target-specific. Extra outer-decoder
retention capacity is optional: unavailable capacity takes the original complete
outer decoder path, without raising a cap, granting an allowance or trusting a
record count. This does not fund the nested evidence constructors described below.
The active frame prepays its fixed key index under that same controller token.
The index has 2048 slots and admits at most 1024 row aliases. The quote covers
the array, tagged references, replacement overlap and the bounded probe
result, including the new frame fields. No backing is inferred from the
journal's maximum record count. The index borrows existing keys and cells;
the separate linked list still owns every original token until settlement.
A key selects a candidate, and exact revision and full body comparisons
still precede reuse and the typed validator. A replaced same-key candidate,
full index or exhausted 32-probe search checks the original list so an
already funded exact row remains usable. Without an exact row the original
complete decoder runs. Missing optional frame capacity takes the existing
unoptimized path. No physical read or
current decision is taken from the index. Close drops the index aliases
under the original reservation before touching the linked cleanup list.

All unrelated frame cells and temporary construction capacity retire on exit.
The selected tuple may back the returned saved observation, so its original
reservation moves to the same journal child's outcome before other cells are
released. That backing survives until the child's original close. It cannot be
reused by another inspection. Errors, traps and failed settlement keep the exact
pending tokens reachable under that child, and preserve the initiating failure.
Close first projects any successful observation to debt-only state in a separate
function-return boundary, so no successful payload still aliases backing when
settlement begins. If interruption occurs after trusted settlement but before
unlink, only that exact opaque token's same-Ledger `ClosedReservation` together
with its actual spent state permits disposal to continue. A foreign token,
false coverage result or another refusal is not acknowledgement. Row debt
retires while the frame's controller reservation remains open. A second helper
return then drops the frame, retaining only its exact capacity token and original
error before that controller token is settled. A completed controller settlement
therefore cannot leave a reachable frame over a pending physical close. Buffer
close still requires the original physical cleanup; pending close retains only
the scalar initiating error, without successful payload or decoder frame.
No new public wire, ABI export, resource Owner or physical cleanup ACK is issued.

### Same-frame typed observation originals

The same row cell may additionally retain the actual prepared-invocation and
Run-authorization values restored from its original observation envelope. These
are immutable metadata, not a saved Allow/current decision or a validation result.
Only the identical live frame, physical namespace, key, revision and complete row
bytes can reuse them. The SDK validator still checks local policy first, then
the unsupported Checkpoint/Effect guard, original Definition correspondence and
publication policy. Physical reads, Request/Plan relationships, Activation,
Account, inventory, cancellation and current checks remain with their original
callers; none is supplied by this cell.

A present envelope without retained originals requires its constructor peak on
the SAME row reservation. The `run_publication` admission inventory composes the
nonpreserving Source grammar, Canonical normalization and complete/self-CID
canonical forests, shape validation, hash/text writers, both serializer stacks
and fixed carriers. The Host adds the preserving envelope, BOTH full child peaks,
the bounded actual-backing measurement workspace and its original slot/closure/
error carriers. These quantities coexist with the original parent, input/output
and frame holdings; they do not borrow unused outer-row scratch or another Root.
Missing cell, missing quote or refused growth carries a resource refusal through
the fresh SDK prefix and stops at the original observation-constructor stage,
before calling the constructor. No-envelope and already-retained hits need no
new constructor peak. A standalone quote fitting a profile does not establish
that a complete Host's simultaneous holdings can be admitted.

Both actual evidence values remain covered while their canonical arrays and
spare backing are measured. Successful inspection retains that measured backing
under the same cell/token; the constructor helper returns before scratch shrinks.
An error after evidence construction keeps its original error and funded debt
reachable for cleanup. At frame disposal, a separate drop helper removes every
selected and foreign nested metadata alias and returns before any shrink or
settlement. The selected outer tuple may retain its existing saved-observation
backing, but nested metadata cannot escape into that outcome or another read.
The original physical cleanup and token-only pending-close rules above remain.

### Live SDK continuation currentness

Only the same live Instance/Run/Plan with its original physical-start claim may
use the continuation boundary. It follows the already retained publication and
submitted-row handles rather than searching unrelated in-instance materials.
Every protected task selection and lifecycle step freshly reads the complete
original Submission, Run and task-material rows through the original current
Store ticket. The original Plan/preparation, task material, request/intent,
publication binding, claim key, exact successor revision and complete claim body
must still match. A cancelled, changed, foreign or missing target refuses; it
never falls through to Append, preparation, another start or resend.

Host/settings/epoch/Account and reader currentness remain checked around each
physical transfer and before returning, with fresh Activation authorization.
Their existing adoption scans are distinct from the unrelated Run/task/Effect/
cancellation census. No previous successful current result becomes permission.
The cold/restored branch continues through the original complete inventory path.

This split adds no retained reference, cache, callback or reservation owner.
Transient reference decoding remains inside the existing submission input and
material allowance. The same Run's pure row decoder original still requires its
existing charged reservation before construction or reuse, and remains subject
to the original child-first cleanup. A failed or pending operation keeps its
original cause and cleanup duty; refusal is not physical-stop acknowledgement.


### Fresh task-material validation

Each task-material read still observes the original four bounded physical chunk
positions in the same caller-owned transaction. Missing, foreign, revised,
malformed, extra or noncanonical chunks refuse through the existing error path.
The unchanged logical bound is 262144 bytes and each physical row is bounded at
131072 bytes. Raw UTF8 bytes, including decomposed text and line endings, remain
the SHA256 preimage; neither normalization nor another CID domain is introduced.

For full validation within one fresh read, the reader encodes the assembled wire once, computes
its CID once and constructs the canonical chunks from that same byte vector.
Its private result passes those already checked chunks to the enclosing complete
inventory instead of reconstructing them. A later reader starts again from its
own physical observations. Full table scans, cancellation inspection, nested Run
validation and current callbacks remain mandatory. No inventory, physical row,
authority or earlier successful read is reused across calls.

The existing material and Run construction purposes cover these synchronous
values. The private tuple carries references to the already constructed wire and
chunks; it adds no retained cell, capacity reservation or asynchronous owner.
The byte vector and checked chunk array remain confined to the existing read and
inventory call. Redundant encodings, hashes and chunk reconstructions are removed;
no input limit, fuel, execution quantum or admitted capacity is increased. The
original before-construction callbacks and physical current fences still run,
and constructor refusal prevents subsequent material reads. Public signatures,
wire bodies, error precedence and cleanup obligations are unchanged.


### Same Run task-material original

The original material capture keeps exactly one record with its existing five
fields: Plan, wire, CID, canonical chunks and publication-policy originals.
The shared codec owns that same generic record; Local Run uses a type alias,
without a wrapper, new Run field, retained callback or second cache. Its original
material/Run purposes, constructor backing and cleanup lifetime remain the same.
The synchronous policy callback runs after the original extent, hash and chunk
checks and is never retained. This move adds no resident record or reference
slots to the original shape and increases no capacity, input bound or fuel.

The generic codec records pure wire correspondence only. Its owner parameter
does not certify arbitrary Plan/wire DATA. The Local Run capture still generates
the wire from its exact admitted Plan, and every existing Plan/preparation,
policy, submitted-row and reference relationship check remains mandatory.
The Wasm caller selects only its same Run's produced, non-closing kind-6 material
through the existing nominal rows and preparation checks. Closing or missing
material cannot provide an earlier successful original.

Every valid reobservation still performs all four fresh physical chunk reads,
including their original current/error callbacks. It checks each key, revision,
extent and UTF8 body, and compares the full assembled wire, CID and ordered chunk
layout to that original. Only a complete match skips another hash and canonical
chunk reconstruction. Changed, foreign or absent originals fall through the
same full validator; they do not replace or renew the captured value. Complete
inventories, cancellation inspection, resource constructors and subsequent
relation checks still execute. An exact match is never cached inventory,
authorization, currentness or physical cleanup acknowledgement.

Saved Result reobservation also uses the wire and CID already held by the
original Saved snapshot. It starts with fresh exact Submission and Run rows
and performs the four material probes in the current reader. Strict UTF-8
decoding and exact wire equality establish byte correspondence. A nonfinal
chunk is canonical only if the next complete scalar cannot fit in its remaining
byte allowance. The reader checks this at each boundary without keeping an
extra original chunk array or copying chunk bodies. An exact match reuses the
checked wire and skips a second whole-material encode and hash. Changed bytes
or a noncanonical split still go through the full validator on the fresh rows.
Physical read errors keep their original order and outcome. The Saved snapshot
layout, chunk descriptor bound, inventory, current checks and close stay the
same.

The checked chunk array stays private to the Common reader/inventory call.
The submitted-intent append decision also forwards that same optional original
into its early `Retained` read, before the append-only callback can be reached.
The compatibility entrance supplies no original and keeps the complete cold
reader. This connection adds no resident field, allowance or scalar ABI export.
Public chunk projection retains its original copy behavior. No borrowed memory
or original escapes its existing synchronous owner. Existing material child
checks and Run cleanup still control retirement and input-borrow return; a
pure material match neither starts execution nor closes a trapped instance.

The same worker handoff also follows each original payload copy, physical
sealing, reader, publication-candidate and Store-observation continuation in the
explicit start driver. Their existing bounded methods and current/SQLite scopes
return before the worker checks scheduling interest. The original return value,
reader/cursor, pending write and full-chain observation stay with their existing
Owner; no handoff is a close, commit, cancellation or publication acknowledgement.
Physical I/O and indivisible CAS/COMMIT are not interrupted, and this supplies no
wall-clock latency bound or fairness promise between unrelated workers.

## Original Run reference routing

The existing retained reference vector is ordered by private canonical bytes
from its original Core-issued ref DATA and searched by binary probes. It stores the same two-reference record
and already-accounted sealed `_Input`, without another Map, retained key copy, receipt,
permission cache or state cache. The existing `canonical_bytes(data_keys=True)`
replaces the private routing copy/lookup encoding; public `wire_bytes` and the
original admission remain unchanged. Field order is not reference identity and
no reference values or identity preimages are rewritten. Core accepts only immutable `bytes` for such
inputs; the output payload writer requires an exact `_Output`. Supported input
fill/seal operations do not replace the held Python payload. Registration is
the only insertion path, and removal preserves order before those source loans
retire. This invariant concerns supported private methods, not arbitrary Python
mutation of internal dictionaries.

A probe validates the original input loan. A hit routes only to the same Run;
the original saved admission, current Account/Store frame and Core ownership
checks still decide availability. A miss retains the existing saved-reference
path and never authorizes new preparation or execution. Same-Run reference
changes and ambiguous references still refuse. Run/input cleanup order remains
chronological; only the routing aliases are sorted. Registration retains its
existing linear membership check. Physical-work, saved-admission and projection
history scans and full resource retirement are separate; this is not an overall
Host constant-time or memory-retirement claim. The logical growing vector and
bounded request bytes are unchanged; binary loop/call controls use existing
fixed Host overhead, without a larger policy or another reservation.

## Successful execution-child retirement

One fixed slotted invoke callable replaces the existing partial/bound-method
envelope on the same `OriginalLocalWork`. It retains the original Run, existing
task and Result lists, Compute, preflight, publisher, publication and one
existing Run-state custody record. No array is copied and no new Run state,
permission, Ledger or handle domain is issued. Constructors retain each
original before their post-current or other fallible handoff. Fixed callable
fields and call frames use the existing trusted Host control overhead;
variable input and output bodies retain their actual original reservations.

Immutable input copies created by that physical worker, or selected explicitly
by the existing same-Run public reader, bind the callable in their existing
cleanup callback at construction. This association selects only original
in-memory transport for later return; it supplies no physical worker stop or
current permission. Unrelated inputs are not selected by ticket order or a
history interval. Result readers and response Buffers keep their existing
independent ownership.

Retirement requires actual original Thread termination, returned Host operation
custody, no retained invocation/exit/cleanup failure, and the existing Core
confirmation of that same Run's SDK saved-state update. Future completion,
COMMIT, a Python success flag or a caller's cancellation is insufficient. The
same nominal Run-state output remains charged while Thread stop or a Result
reader is pending. Repeated ordinary observations reuse that output and perform
one original confirmation per observation; they do not prepare another update
or retry its Store write. Actual current/refusal/Unknown leaves the live route
and existing children retained.

An invocation, exit or cleanup failure excludes that same physical worker from
success-only child retirement. After the original Core confirmation and reader
handoff succeed, its SDK state transport follows the prior immediate return
path instead of remaining live solely for a retirement it cannot take. Both
output and input still require their real close acknowledgments; a declined or
thrown return retains the original state custody for whole-Host cleanup. This
returns no Run, publication or failed worker, changes no saved state, and does
not acknowledge an uncertain physical write. The next original admission/read
observation does not inherit an otherwise unnecessary full state output.

After the original current/Store frame has returned and no selected reader is
active, remove only the original live-reference routing alias. Later public
operations use the existing independent Saved readers, never a manufactured
restoration entry or cached read grant. Existing Core close decisions then
retire the same state output, publication/read children, Result exports, tasks,
publisher/preflight/invocation and Compute. Only acknowledged originals leave
their existing inventories. Task cleanup advances only its existing bounded
continuation, and a pending or thrown return retains the same callable and
remaining loans for cleanup-only retry. It does not restore the live route,
replace the initiating failure, refresh consumed work, join a Thread while
holding a lock, or infer physical ACK from an absent child.

For a fresh private Host submission, the same inert callable begins immediately
after the original Run reservation. Four fixed reference slots retain its
observed submission, rows input, physical start and start material before their
fallible callbacks. The first two are retained during acceptance; the worker
retains the latter two. The admitted reference is bound only after the existing
acceptance and registration, before creating its runnable physical Work. A
partial constructor still leaves every loan on the existing Host inventories;
an uninvoked worker is not added early as a substitute cleanup owner.
The physical-start consume callback retains the constructor's same returned
loan in both its existing Host inventory and the execution record before the
binding performs any post-current, settings or fence check. A failed post-check
keeps that original loan and initiating error; confirmation is not attempted.

An interrupted input constructor may leave its original physical ticket in
Core custody without returning a named Host loan. That uncertainty remains
retained during cleanup, but does not prevent the known children and parents
from reaching their existing close boundaries. The same Core Root then closes
its pool, including any unnamed buffer, and retires its physical runtime. Only
that successful close clears the Host's uncertain-ticket marker. A pending or
thrown child/Root close preserves the same remaining debt; no missing handle,
constructor exception or process exit is a cleanup acknowledgment.

After the execution children acknowledge, the same record returns physical
start, start material, publication-binding material, original Journal and rows,
Run, and its private preparation, in that dependency order. Existing Core
guards decide each return, including settling the Run's original row capacity.
Only then may the original submission and its inputs return. Each field or
inventory alias clears after the corresponding acknowledgment; a retry skips
already returned nominal handles and retains the same remaining debt and first
failure. The record and stopped Work remain until the selected parent returns
complete. No pending write or unpublished-state holder is discarded to force
that completion, and consumed work/attempts are not refreshed.

Only the preparation created by this private fresh-submission factory is
selected. A shared preparation borrower, restored Run or pending write blocks
success retirement. Environment, configuration, installation and other explicit
holders keep their independent owners. Inputs outside the recorded construction
set are not globally pruned. Fully bounded long-lived Host history, ordinary
physical acceptance and separately retained recovery/read operations require
their own evidence; this finite selected set establishes none of them alone.

#### Local wait readiness

Physical Work termination is not a stable Run observation. Only after the
existing Common Run-read supplier and its post-current verification return
may a Local wait select the original worker, exit and cleanup causes without
formatting or replacing them. Saved admission/Activation or nominal publication
binding alone is not Run-read authority. Only Common's exact
observation accepted by the unchanged generated `valid_run_wait` predicate may
be attached as a wait response, including saved and published observations.
Status retains its separate nonstable observation route.

There is no generic unpublished cleanup wakeup supplier in this assembly. A
valid nonstable observation therefore refuses the unavailable wait condition
in one finite turn; it does not imply terminal state or start a polling loop.
Original metadata CAS/Unknown and partial-close custody remain with the same
Host owners. The observation releases its Core/current scopes before any
await; coroutine cancellation does not cancel the physical worker or Run.
Explicit Host cleanup remains available for the same retained originals.

A lost publication COMMIT reply is not an irrevocable Run failure. The existing
pending-publication exception guard retains at most one fixed four-reference
association on the original Execution: projection, publisher, exact reply-loss
exception and exact cleanup marker that only blocked on that pending write.
This is cause/custody correlation, not a resolution, read grant or ACK cache.

Only after the same published-state supplier completes full original
Core/Store index readback and protected Run-read/post-current checks may a wait
use that committed observation without rethrowing those two correlated objects.
The same Store, projection, publisher, Future exception and blocker identities
must still match. An action name, disappearance of pending state, error type or
`succeeded` DATA alone is insufficient. Unpublished observations, unfinished or
denied readback, independent exit errors and different cleanup causes retain
their refusal. The Future, exceptions and actual child/parent cleanup loans are
not cleared or acknowledged by delivering this observation.


#### Same-call scanned submission decoding

The fresh append inventory may carry its own canonical submitted-row decode
through the required fresh point read. Reuse requires the exact physical key,
revision and complete original body bytes. Canonical-equivalent replacement
bytes, a matching reference, or a previous transaction cannot supply that
original. A miss takes the existing full decoder before the final mismatch
refusal; malformed scanned bytes still refuse before physical I/O. Ordinary
Saved/cold readers and all Run, task, current, cancellation and complete
inventory checks retain their existing validators and ordering.

The original submission projection owns this synchronous construction prefix.
Its existing optional plan slot becomes Idle/Ready or a temporary token plus
its prior plan, without a new normal holder or historical cache. Before creating
that control it reserves 416 retention/execution bytes on the same Root: the
40-byte control, 56-byte geometry, six 32-byte checked scalar Some carriers,
and 128 bytes for the token Result, two private Some(token) carriers and four
additional callback references. Before canonical row construction it grows that
same token to the complete bounded prefix. Every production caller already
point-selects its original projection; no extra projection enumeration is added. The fixed legacy row limit remains 262144 bytes; no construction
observer selects the wider observed profile. The submitted-row representation
uses the existing Native geometry: 32 headers, 64 references, 32 scalar words,
three UTF-16 units per maximum input byte plus 71 fixed units, and the input
wire extent. Its existing representation cost is 1836430 bytes. Three carriers
cover the prior loop result, current decode and a differing point-read fallback;
88 bytes cover old/new temporary control overlap, including the admitted
amount stored in the grown control. The quote and 128 call-carrier bytes remain
conservatively covered there. The resulting 5509754-byte prefix is admitted for both retention and execution before construction.
Later current/prepare checks use that same admitted scalar without reconstructing
geometry or a quote. Raw
transfer capacity, retired Run capacity and the VM maximum supply no credit.

The prefix remains owned after the validation callback returns, through the
whole inventory's final consumption of the returned record. Only then may the
same projection settle it and restore its prior plan. A failed settlement
retains the same token and plan, rejects normal produce/observe paths, and
preserves the initiating error. Projection or pool cleanup must settle that
same debt before clearing its named owner; a failure refuses cleanup without
discarding it. This synchronous purpose settlement is not physical I/O cleanup
acknowledgment. No decoded historical row is retained to create future hits.

ABI 108 adds `journal_match_publication` for the synchronous Saved reader.
The guest supplies two to sixteen consecutive held publication contracts in
at most 16 KiB. Each entry contains its 71-byte ASCII CID, little-endian
64-bit revision and 32-bit body length, followed by the opaque body.
The original read-only SQLite transaction returns 1 for an exact match, 0
for the ordinary point-read path, and -41 on physical failure. Cancellation
and scope checks precede the comparison and a match retains the final current
check. An unsupported reader supplies no evidence of equality.

ABI 110 retires the dedicated Saved Submission/Run header exchange. Normal
delivery uses the retained publication and the selected Run and index controls.

ABI 109 adds `journal_read_body_bundle` for the original delivery read
phase. Core chooses each opaque table and key plus its maximum body extent.
The private synchronous request packs three little-endian u32 values for the
table length, key length, and body limit, followed by the table and key bytes.
The response packs ordinal, row status, key and body lengths as u32 values and
physical generation as i64, followed by key and body bytes. Status 0 is absent,
1 is present, 2 is malformed and 3 exceeds its body limit. A refusal carries the
key and zeroes for generation and body length. Core consumes row results in
their original order. A present zero-length body has status 1.

A private Local delivery request uses an RDR1 frame shared by live delivery,
Saved delivery, and explicit attempt lookup. Its 24-byte little-endian header
holds the tag, a signed physical Unix millisecond and three unsigned byte
extents. The original result name, format and attempt identifier follow as
exact UTF-8. Python fills the existing original input without invoking JSON
sealing. The Wasm projection admits the exact extent before materializing
the wire or decoding its fields, and reuses the retained typed request under
the same input borrow through encoding and terminal observation. The first
clock, Account, Store acknowledgement and currentness checks stay at their
existing operation boundaries. There is no legacy JSON request decoder on
these paths.

A Saved payload advance includes the selected Sealed record and its allocation
before the attempt, evidence, grant use and delivery head in this bundle.
Core checks the Sealed record and allocation before consuming the delivery
rows. A later malformed row leaves earlier row observations intact.

The physical reader sets the aggregate bound before SQLite returns any BLOB.
The matching reader, connection, operation, and memory must remain live
through the synchronous copy. The bounded bundle has no lifetime across
exports and carries no authorization or durable acknowledgement.

ABI 126 adds the physical read mode to `journal_read_body_bundle`. The guest
selects an exact read, bounded publication lookup, delivery prewrite, or
staged-delivery read. The physical adapter verifies that the original reader
can perform that operation and checks the actual before-write or staged
SQLite snapshot where required. One terminal export can issue both delivery
modes at their respective boundaries without choosing a read by export name.

ABI 127 replaces `journal_match_saved_source` with `journal_read_saved_group`.
A staged first or terminal delivery write uses one ordered body request
guarded by the exact Run row and public index. Its original staged epoch must
still hold. A failed guard yields no target body. Common checks the sealed
record and allocation before consuming delivery rows or accepting precommit.
A confirmed physical COMMIT and the original cleanup remain separate steps.

Private ABI 135 also uses this combined observation in the original terminal
prewrite frame. A single bounded read matches the Run and public index and
returns the Sealed record, allocation and four streaming-state rows. MoonBit
consumes those original rows before it constructs the terminal proposal.
SQLite admits the same operation on a writer only before the original
terminal group starts. The staged successor is observed separately after the
writes and before COMMIT.

ABI 128 offers the original delivery mutation group once under its prewrite
frame. The little-endian packet carries a row count and the selected replay
ordinal. Each row supplies the namespace, key, body extents, and signed
expected revision. Revision -1 denotes absence. Body bytes keep their
original representation. The receiver can copy only into the active
writer's offer and cannot execute a write inside the import. The same
physical transaction applies the rows, checks the staged result, and
returns the actual COMMIT disposition. The former measure and emit
exports and their separate body holder are removed.

ABI 129 also admits the Saved payload-access rows under the same exact-source
match. The Common journal batch carries the Run and public-index guards,
the sealed record and allocation, and the four original delivery-state rows.
A separate synchronous phase reacquires its own observation. The file read
and sink confirmation remain separate physical operations.

Private ABI 160 removes `journal_match_adoption`. The existing current-read
entry receives the handle of the verified original installation input. A
nested Publication reader supplies zero in that field and uses its own ticket.
The physical adapter supplies the bytes and reader custody. Common owns their
use in installation currentness and authorization decisions.

### Common physical body batch

Private ABI 136 replaces the two physical row-bundle imports with
`journal_read_body_batch`. Modes 0 through 3 select an exact read, a
publication lookup, a prewrite read, or a staged read. Modes 4 and 5 compare
the exact Saved Run and index, with mode 5 requesting a closed read.
Modes 6 and 7 use those guards for the ordered rows before or after the
original write. A mismatched guard supplies no target body.

A row response follows the Common physical batch contract. Its 16-byte
control contains a tag, returned count and signed 64-bit total extent.
Each 32-byte position carries its ordinal, status, signed 64-bit
revision, key extent and body extent. Confirmed absence or the first row
refusal carries no key or BLOB. The response ends at the first refusal.
An insufficient window or changed guard returns only the fixed control.
SQLite bounds both the full response and payload bytes before extracting
any BLOB. The adapter returns bytes only from the live reader's original
transaction and validates the frame again after the copy.

### Live Result return through Common

ABI 131 retains the selected Run revision, body extent, and finite deadline
under the original first-delivery holder. Common samples that installation's
clock, checks the exclusive deadline, observes the original Run header, and
checks a second fresh clock sample before returning. The Wasm transport uses
one i64 per clock reply and two little-endian i64s for the header. The same
synchronous read protects the header lookup and return. The Python response
retains the original file loan and still checks it after backpressure. The
public terminal path returns the file first, checks Common while the original
first-delivery state is still held, and completes its retirement before EOF.
The former 107-byte return-control output, its separate lifetime, and the
Python policy and Run comparison have been removed.
