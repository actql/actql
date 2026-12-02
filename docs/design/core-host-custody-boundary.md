# Portable checked graphs and Host custody

Portable Core derives and validates semantic proposals. Host execution owns live
resource admission, currentness, attempts, retained results and cleanup. Moving
an operation between these layers must not turn numeric budgets or callbacks
into authority.

## Package direction

- `physical_strategy` owns checked DAG construction, bounded carrier expansion,
  checked task identities and validated retained-task projections. Its opaque
  graph constructors still validate the original checked Program, prepared
  owners, incoming gates and exact Effect static/Run correspondence.
- `physical_host` owns only the pure quantities projected from managed producer
  reads. Estimates are proposals, not admission or evidence of task completion.
- `physical_strategy_host` owns captured DAGs, resource-backed strategy search,
  task execution, result retention and Effect custody. It reexports the actual
  Core nominal graph types rather than reconstructing equivalent-looking proof.
- `physical_host_dispatch` owns prepared dispatch, adaptive selection and the
  installation's compute lifecycle. A ticket retains its exact dispatch Owner;
  another Run cannot consume it even when both Runs share one checked DAG.
- `physical_resources` remains a Host-private accounting and admission Owner.
  Its installed target-specific issuers are outside the portable Core closure.

Dependencies point from Host to Core. The portable closure checker explicitly
rejects the three live-custody packages, including through an otherwise neutral
intermediate package. A future implementation without syntactic FFI does not
make a live-custody Owner a portable proposal.

## Read-only graph projections

Checked DAGs and array-bearing computation descriptors remain abstract. Public
collection projections return counts, optional indexed values or read-only
iterators, never the owned arrays or nested mutable arrays. Nested indexed
projections return `None` for invalid indexes. Scalar-only descriptors may expose
read-only fields, but outside packages cannot construct or update those records.
Existing opaque prepared/occurrence references retain their original identity.

Core refuses a mismatched Effect Run with `CheckedEffectRunIssue::ForeignCandidate`.
The Host adapter maps this exactly to the existing `RunIssue::ForeignCandidate`.
Retained-task projection refusals similarly retain the existing Host
`UnsupportedGraph` outcome. This separation does not collapse other typed Host
failures or weaken their use-site checks.

## Admission and lifetime invariants

No public callback, scalar quota, permission Boolean or generic Resource trait
constructs an imported funding original. The existing private imported origin
still retains its exact Ledger back-reference, fixed capacities, sticky loss,
stop state and installed current/report/stop operations. Currentness checks,
reentry fences, partial-admission cleanup and stop/report custody remain at the
same Host operations. Native and Wasm retain their actual target-specific
installation/refusal behavior; no permissive fallback is introduced.

A reservation is not a consumed attempt. Tests that model an intervening start
must explicitly consume the reserved attempt before settlement; otherwise an
unchanged-state search refusal is correct. Neither an estimate nor a static
retained-task projection starts an attempt or authorizes publication.

## Regression obligations

The portable boundary suite compiles the actual isolated Core with the pinned
compiler: a valid read-only projection must compile, while external construction,
record update, field mutation and owned-array escape must fail for the expected
visibility reason. Resource-owner tests retain their currentness, reentry and
cleanup cases. Host integration tests cover equal checked-graph identity across
distinct Runs, foreign revisions/tickets, one-shot consumption and foreign Effect
owner refusal. These focused checks complement, not replace, full integration
and target-specific runtime acceptance.

## Fixed-input text-bound views

`lowering_relation` retains an opaque `ExpressionTextBound` only after its
existing closure, stage, producer, pipeline and typed-occurrence identity checks.
The view is a nominal single-field tuple type, not an allocated wrapper record.
Pinned compiler representation checks cover JS, Wasm and Native; it retains the
original pointer without adding owned storage. The lowered expression's private
map stores that view once; repeated access
returns the same nominal view, and another typed child cannot borrow its bound.
Read-only projections retain the original checked output, policy and optional
filter expression. They do not expose the checker site or provide constructors.

The fixed-input engine consumes these lowering-owned views instead of importing
`pipeline_check_context` directly. This is a direct dependency boundary, not a
claim that lowering has no transitive checker dependency. It neither rechecks
wire-equivalent data nor promotes a policy or numeric output to Host admission.

## Local Journal physical operations

`ClientJournalPhysicalPort[Store, E]` describes the fixed physical operations
of the selected Local Journal. Each operation takes the existing adapter handle
as its first argument. The adapter retains one operation table and reuses it
across scopes. The same original handle backs its point reads, ordered scans,
CAS, quota queries and writes, schema inspection and transaction observations. The Common Journal chooses each target and funds its bounds.
The physical adapter owns its SQLite connection, entered scope and actual return.
It provides the clock and bounded random bytes when the existing Common operation
asks for them. A sampled time or nonce carries no Account decision.

An original bounded read can observe a header, fund its exact extent and copy
the row from the same read scope. A supported batch accepts a finite ordered
list of known point targets. Complete raw row guards, when supplied, compare
revision and bytes on that same physical read before returning any target body.
Each target retains its position. A row refusal terminates the returned
prefix after the earlier observed rows and absences. Successful batches return
every requested position. The required response extent is 16 bytes of control,
32 bytes per returned position, and the exact UTF-8 key and BLOB for each
present row. An undersized response or a changed row guard returns only the
separately funded control. The caller selects the bounds before any query.
An adapter which lacks the physical batch leaves that supplier absent. Checked
read facts expire at the existing scope boundary, including callbacks, await
and physical return. The caller authenticates the returned original rows.

Transaction replies retain whether the SQL call was issued, rejected, lost or
confirmed. The active-state sample belongs to the same physical entry.
A confirmed step followed by a failed scope return keeps both observations.
The owning Journal applies its existing fence and Unknown/reconciliation rules.

Revisions, capacities and clock counts are `Int64` in Common. An unsigned
physical identity, such as an existing unsigned generation component, uses
`UInt64`. Native and Wasm carry the 64 bits as fixed integers. At the Node
transport boundary each such scalar uses two unsigned 32-bit words, low word
first. The MoonBit JS bridge projects `UInt` to its exact unsigned JavaScript
number and checks input words for integral range 0–2^32−1 before conversion.
Signed fields keep their original two's-complement bits. The conversion from
SQLite `bigint` happens at the adapter boundary. JSON remains the opaque
body only. Existing semantic clock, canonical and SQLite range limits still
apply after transport decoding.
