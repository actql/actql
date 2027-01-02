# Local provider work accounting

## Productive admission and mandatory termination

`SequenceExecutionLimits.max_work` gives each original operation in a Relation
chain its own allowance across polls. When an intermediate operation completes,
the next allowance starts at zero work used. Charged finite reclamation of the
completed child and input preparation use the next operation's allowance. The
child receives the original `max_work` for its kernel checks. The parent caps
each productive poll at the next operation's remaining allowance, including
work already charged during handoff.

At exhaustion, the owner requests and confirms physical stop for an active
child and keeps cleanup responsibility until reclamation succeeds. Stop work
cannot restore admission or turn a limit failure into success. Its actual delta
contributes to the diagnostic total, with no separate stop budget.
Cleanup's Bool/Result callbacks report no work and receive no invented charge.
Accounting is an observation, not authorization to bill.

This clarifies the previously unresolved delayed-stop branch, rather than
reinterpreting every field named `max_work`: input measurement, expression
evaluation, scheduling and managed finalization keep their own existing limits.
The operation's `used` counter controls productive admission. The provider's
Int64 diagnostic total includes charged work across all operations and stop.
No task identity, CID, wire or retained-data representation changes.

## One accumulator in the existing execution owner

`ManagedProviderExecution` holds a checked Int64 cumulative result. The common
`advance_managed_provider` boundary adds each validated delta once, including
Failed/Stopped polls. Existing bounded Session adapters already turn their
cumulative observations into deltas; the chain must not sum cumulative child
snapshots as new work. Handoff reports are still counted once.

Reads do not advance execution. Materializing cleanup takes a snapshot only
when releasing the provider handle; while pending, it references that owner.
Close-driven stop advances use the same boundary. Duplicate close, repeated
reads and cleanup retries cannot add work without a new physical poll.

Additive accessors return `Result[Int64, ManagedProviderWorkIssue]`:

- `managed_provider_cumulative_work(execution)`;
- `local_materializing_cumulative_work(attempt)`;
- `cumulative_provider_work()` on ordinary and managed Local driver operations.

The old `local_materializing_provider_work` / ordinary `provider_work()` still
returns a value only after successful completion and before close. It is not
redefined as a lifecycle diagnostic. The new accessors survive failure/close.
Driver work here is provider work, not input transfer or finalization work.

Invalid reports and Int64 overflow are sticky typed accounting errors. No
wrapped, saturated or incomplete normal total is returned. Accounting faults
request cancellation but retain the existing stop/cleanup route; they cannot
authorize another productive step or discharge recovery responsibility.

## Caller and evidence audit

The materializing and managed Local drivers validate individual poll quantum
and progress, not an aggregate total less than `max_work`. The Node strategy
bundle also validates individual work and yields between advances. The native
DuckDB Host reads the old getter on successful completion only. These consumers
do not establish a stop-inclusive total cap. Measurement and managed
finalization counters keep their existing owners. When a completed Relation or
Carrier requires a snapshot, save and reload share the remaining work of the
output-producing operation. Their actual deltas continue to add to the
provider total.

The Relation-chain Lean model checks `used <= budget` for the current operation
and bounds the total productive report by the number of entered operation
allowances times `budget`. Its prompt-stop model adds no stop work. The
stop-inclusive extension accounts for actual accepted stop deltas separately.
See [the pilot boundaries](../../proofs/relation-chain/README.md).

## Asynchronous reference physical use

Beginning a numeric contribution registers its original TaskExecution and
reserves its capacity; it does not consume a physical attempt. The async
payload boundary first enters that same execution's existing current/Owner
check and consumes its reserved attempt once. A current refusal cannot enter
the numeric payload. Repeated entry cannot consume another attempt, and a
failed or cancelled entered execution cannot refund its use. Pre-entry
cancellation remains unused. The same original task retains output, scratch
and failure cleanup until the existing explicit settlement/retirement path;
this accounting boundary supplies neither execution permission nor stop ACK.
