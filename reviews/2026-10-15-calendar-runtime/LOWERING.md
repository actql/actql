# Calendar lowering and compiled parameter admission

The reproduction commands for [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-15-calendar-runtime/prepared-checks.mjs) refer to the linked historical revision.

The original selected UTC `calendar_series` passes the ordinary Pipeline
checker but previously stopped at `lowering_relation.prepare` with
`OperationNotImplemented`. The unchanged original counter failed at
`69447f9e152fdbb3e28edf916f218dc6145482dc` (`run-nqbhSP`, 0/1).
Its raw evidence is preserved in workspace
`reviews/2026-10-15-b-calendar-calculation/lowering-baseline/`.

This finite connection retains the original checked Calendar operation,
selected immutable profile/table, source span, ordered schema, step and bound
invocation. It uses the existing normative `TEA.calendar.bucket` and
`TEA.calendar.series` opcodes, with one and zero Relation inputs respectively.
It does not turn either operation into an ordinary expression row kernel.

The prepared series retains exact bound start/end timestamps. Shared Calendar
range validation preserves the year 0001..9999 domain and chronological order;
the existing Common range owner still charges its original work and retains
the exact parameter/site responsibility. Static output admission uses the
original selected table's offset extrema and the unit's minimum civil span,
with two conservative boundary positions, bounded by the existing Calendar
domain cardinality. This is an upper bound, never an observed row count or a
fixed-millisecond execution implementation. Empty ranges admit zero rows.
Rows, two cells per interval, parameter occurrences, name bytes and scan work
consume the existing cumulative sequence budgets.

Compiled params are closed, separate from authored options. Their `profile`
contains exactly the selected original table-byte CID, TZDB version and
conversion law; series endpoints are already bound literal timestamps. Unit,
timezone and optional literal week origin retain their original meanings.
The ordinary registration generator owns the two execution-contract entries,
references and selected registry CID. The exact pre-Calendar registry is
retained with its original CID. Existing authored Program/Run bytes are not
reinterpreted or regenerated. Metadata, requirements and canonical generation
use their original generators; independent test expectations never come from
product output.

The bounded TEA execution kernel/provider and selected-artifact Host
installation remain unconnected. Generic Relation execution continues to
reject Calendar rather than advertise a fake capability. Registration and
prepared-node emission do not establish runnable Plan authorization or
installed execution. Calendar Local/HTTPS and Named Result E2E count is zero.
The unchanged six declared public cases remain the next acceptance boundary.

The additional bound-range test initially omitted the already-required series
alias and panicked at its checker unwrap (3/4, `run-g1XXeX`). Restoring `as:days`
reaches the intended year-zero/reversed-range refusals (4/4 at `2254b968...`).
An earlier mistyped command SHA stopped before guard/compiler startup; that
preflight failure is retained separately. Later success does not rewrite either
failure or promote the original calculation-only PR's evidence.

Tracked clean-SHA commands:

```sh
node reviews/2026-10-15-calendar-runtime/prepared-checks.mjs <SHA> lowering
node reviews/2026-10-15-calendar-runtime/prepared-checks.mjs <SHA> ranges
node reviews/2026-10-15-calendar-runtime/prepared-checks.mjs <SHA> registration
node reviews/2026-10-15-calendar-runtime/prepared-checks.mjs <SHA> lowering-api
node reviews/2026-10-15-calendar-runtime/prepared-checks.mjs <SHA> freshness
```

Moon tests use nonHeavy270/TERM5, child240 and j1. Node controls use
nonHeavy60/TERM5 and child30. API generation is ordinary `moon info` for the
affected consumers sequentially on the three supported targets under the same
nonHeavy270/TERM5 envelope; compilation is not execution. The first API recipe
incorrectly included test-only `-j1`, rejected before compilation (`run-fl086Q`).
The pinned `moon info --help` confirms that this option is unsupported, so the
corrected recipe uses the ordinary interface-generator arguments only.
No full Core, Proof, packed producer/consumer, Provider, Hosted CI or formal
release is included in this finite unit.

## Original Runtime registry admission closure

Read-only inspection of the next kernel boundary found that the Runtime still
selected the exact pre-Calendar registry CID. The original generator had not
been refreshed by the earlier metadata/canonical checks. An independently
declared new-registry input failed the real `admit_relation_registry` boundary
at `527fea21...` (`run-ts1EmX`, 0/1); the API/Node registration successes did not
exercise this boundary and were insufficient to prove ordinary installation.
The PR was returned to Draft while closing this product blocker.

`scripts/lowering-registry-vectors.mjs --write` updates only the ordinary
selector, complete consumer contract bodies and adopted DuckDB contract input.
Original Program/Source/row/schema/limit bodies remain unchanged. An independent
current-CID assertion is updated from the declared machine preimage. The exact
pre-Calendar body/CID is retained and explicitly rejected by the same Owner;
no compatibility fallback or pin-only body forgery is introduced. New and old
body admission plus the three existing registry cases pass 5/5 at `79789330...`
(`run-edZzAE`).

The broader Node diagnostic `run-sdnoSy` remains 56/62 with six failures: one
missing esbuild dependency in this fresh worktree and five unrelated boundary
tests over unchanged Native/acquisition/Host/comparison inputs. Their original
base/current Git blobs are identical, and no boundary check or expectation was
weakened. The exact changed filesystem-free consumer-body assertion and the
eleven registry controls are selected separately by the tracked recipe; that
selected result is not the full 62-case result. The original generator is also
checked read-only before review.
