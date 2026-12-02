# Local Relation sequence measurements

Start with the [integrated report](REPORT.md) for the current conclusion,
evidence inventory and remaining limitations. This file documents reproduction,
not the current implementation's completion status. Earlier reports are
historical snapshots under `archive/`; their old stops are not active blockers.

The five experiment commands and their report-audit test are archived in Git
at `b9689f9c76a033cb6e5fc8f18a9494140e397886`. Use a checkout of that revision
for the reproduction commands below. The reports preserve the exact measured
revisions and their fixture inputs.

## Fixed revision diagnostics

Use `scripts/measure-revisions.mjs BASELINE_WORKTREE CANDIDATE_WORKTREE --diagnostic`
with the pinned `MOON_HOME`, release artifacts and separate worktrees under an
ignored workspace directory. The subset fixes four 1,000-row workloads,
native/JS, E2E/prepared and seven alternating pairs per cell (224 processes).
Do not run other builds/tests concurrently with samples. On macOS, the time/RSS
wrapper needs permission for its sysctl query. `--diagnostic` is not the full
matrix gate and does not extend uncertain cells.

Use the report's recorded historical revisions, not current HEAD, to reproduce
a historical comparison. Shared profile fixtures must be byte-identical on both
sides; the old row completion accepts only the exact baseline-only view shim
defined in `scripts/revision-profile-overlay.mjs`. Apply fixture-only changes
and record them; never overlay product code or alter a measured baseline.

```sh
node scripts/measure-revisions.mjs BASELINE_WORKTREE CANDIDATE_WORKTREE --diagnostic
node scripts/report-revision-comparison.mjs _build/revision-measurements/RUN/report.json
node --test scripts/revision-profile-overlay.test.mjs scripts/revision-regression-support.test.mjs scripts/report-revision-comparison.test.mjs
```

Machine-readable [selected evidence](evidence/README.md) preserves results and
source hashes in Git. It is not a replacement for raw-output audit. The raw
reports, stdout/stderr and binaries still live locally under ignored `_build/`;
do not delete them without a separately verified backup. No external artifact
upload has been made.

## Release layout comparison

`columnar-experiment.json` fixes the row baseline, workload groups, alternating
candidate order, seven-sample minimum, and conditional adoption rules before
measurement. It is experimental methodology, not a product compatibility pin.
The debug report below does not satisfy those rules.

The release harness is kept in the repository:

```sh
node scripts/measure-layouts.mjs --smoke
node scripts/measure-layouts.mjs --legacy
node scripts/measure-layouts.mjs --additional-smoke
node scripts/measure-layouts.mjs --additional
node scripts/measure-layouts.mjs --prepared-smoke
node scripts/measure-layouts.mjs --prepared
node scripts/measure-layouts.mjs --prepared-legacy-smoke
node scripts/measure-layouts.mjs --prepared-legacy
node scripts/measure-layout-traffic.mjs
```

Set `MOON_HOME` to the pinned toolchain first. The smoke mode builds native, JS
and Wasm release artifacts and directly executes the exact profiling test,
checking both its measurement and its independent output assertions. It runs
one warmup and one measured invocation of the narrow 100-row case for each of
A, B and C. It is **not** a statistical layout comparison or adoption gate. Logs and smoke output stay
in ignored `_build/layout-measurements/`; they are not committed reports.

The five clocks surround fixture generation/JSON parsing, typed preparation,
input admission/physical import, operations, and output observation. The import
clock includes invocation-specific wiring, budget initialization and complete
input-key validation. Operations use the same private driver called by the
public generated-sequence API, with the same shared counters. No second semantic
executor is used for timing. Authored `values` must remain in operation order;
this initial profiling entry uses explicit inputs and must not be generalized by
hoisting later `values` across earlier failures.

The measured invocation's end-to-end clock encloses all five phases. A separate
process wall clock also includes startup, warmup and test reporting, but not
compilation. Each process is wrapped in macOS time or GNU time to record its
whole-process peak RSS, including warmup. Retained-table slot counters neither
describe allocator bytes nor include all temporary/capture storage; they must
not be presented as process memory or complete physical accounting.

B/C additionally report owned capture/column/selection capacity, separately from
the legacy retained-table counter. Their source capture stays owned throughout
observation. Disposal assertions run after the five phase clocks but before
the enclosing invocation clock ends. This holds for both additional and legacy
cases. Temporary-storage accounting remains distinct from process RSS. See
[physical accounting boundaries](physical-accounting.md) for units, lifetime
tests and the limits of the capacity instruments.

`--legacy` runs the twelve fixed shapes on native and four fixed representative
shapes on JS/Wasm. Each case has seven paired repeats alternating A/B/C and C/B/A,
with a fresh process and one warmup for every candidate sample. The runner saves
each validated sample under `_build/layout-measurements/legacy-disposal-samples.json` and
marks completion only after the full selected schedule succeeds. This subset is
never adoption-eligible alone: the thirteen additional cases, physical-accounting
audit and both sets of prepared-input repeats are also required. A partial report is not
a successful run. Validate the schedule and parsing with
`node --test scripts/layout-measurement-support.test.mjs`.

The additional entry measures all thirteen fixed additional cases on all
three targets: `--additional-smoke` uses one pair-set per case and `--additional`
uses seven. Neither includes prepared-input repeats or the legacy cases,
so neither constitutes the full adoption matrix. Reports are separate
from the legacy samples and retain every successful prefix if a later sample
fails. Each sample must identify the exact case and assert that disposal is
included. Its enclosing clock ends after the fixture/input/output-owner scope
returns; the five phase clocks exclude cleanup, whose cost remains in that
enclosing time. A does not implement the experimental owned-buffer ledger and
reports those two capacity fields as null, not as zero-byte storage.

For the producer case, phase 1 constructs a real completed row-backed producer
as the identical fixture for A/B/C, including its checking and execution. Phase
2 checks, binds and prepares the receiving branch sequence. Phase 3 performs
the common producer-input admission and physical import; phase 4 runs both
branches; phase 5 observes both retained results. The producer stays owned until
the enclosing measurement scope ends. The B/C ledger includes its row-pointer
and cell slots while destination buffers coexist; it does not pretend to count
all nested objects or schema metadata as allocator bytes.

The zero-column fixture supplies 1,000 already-empty rows and applies identity
drop and empty sort, preserving their multiplicity. The earlier proposed
all-column drop followed by take is not a legal Program under the selected
Language: dropping every field of a nonempty schema must fail during check.
That rejection remains a separate regression; no comparison case bypasses it.
Take continues to be exercised with valid ordering evidence in the other cases.

### Reused-input operation measurements

`--prepared[-smoke]` runs the same thirteen additional cases in separate
processes from E2E measurement. Each process constructs and admits its fixture
once, imports its physical input once, and retains that immutable input through
one warmup and one measured invocation. Both invocations receive fresh budgets,
run the common input ownership/key/value admission, and fully observe their
outputs before releasing them. Logical consumption must agree between repeats.
The clock covers only the operation sequence; repeated admission, attachment of
existing input buffers, output observation and final disposal are outside it.

A reuses its admitted row Table. B/C pin the sealed column buffers and attach
fresh invocation handles without re-transposing or copying cells. The new
invocation ledger reserves the full input capacity as an existing floor, while
the pin keeps the physical buffer alive. Do not sum these ledgers to claim two
physical copies. Source captures and real producer completions remain alive and
are also represented in each run's capacity floor. A's row storage is not thereby
converted to the B/C owned-column accounting model.

`--prepared-legacy[-smoke]` applies this same driver to the unchanged twelve
legacy native cases and four JS/Wasm cases, with the same seven pairs and
alternating candidate order. Both E2E and prepared modes share one legacy fixture
constructor and one closed-form output observer. Raw source cursors cease to be
needed after capture in all candidates; captured inputs and retained outputs
remain owned through observation. The enclosing E2E clock includes all these
scope exits. Pre-disposal historical reports are retained separately, not relabeled.

The fixed producer workload has no receiver projection. This entry rejects one
rather than caching away its required output-budget charges; that restriction is
on the benchmark entry, not the supported execution API. Prepared reports contain
`operation_us` and separate `warmup_operation_us`, never `end_to_end_us` or five
phase timings. Their whole-process RSS includes the retained prepared fixture
and cannot replace the E2E RSS observations. This additional-case report alone
does not replace the separate prepared legacy report or authorize adoption.

### Paired statistical method

`scripts/layout-statistics.mjs` summarizes each candidate against A within the
same case, target and metric. It uses the median of paired candidate/A ratios,
not a ratio of averages pooled across workloads. Its percentile bootstrap uses
10,000 resamples, xorshift32 seed `0x5eeda017`, and nearest-rank 2.5%/97.5%
endpoints. The same sampled index selects both members of a pair. At least seven
pairs are required; reproducibility additionally requires at least `ceil(6*n/7)`
pairs in the stated direction and a confidence interval strictly excluding 1.
Missing, nonpositive or nonfinite observations are rejected, never filled in.
Test this calculation with `node --test scripts/layout-statistics.test.mjs`.

`scripts/summarize-layout-report.mjs MODE REPORT.json` verifies the completed
seven-pair schedule, source tree and runner against the report's own commit,
manifest, executable identities and timing scope before applying this method.
`MODE` is `additional`, `legacy`, `prepared` or `prepared-legacy`. Derived summaries
stay under `_build/layout-measurements`; the source report hash is retained.
Five-phase summaries include median/min/max for A and each compared candidate.
Even an accepted report is one subset, never an adoption authorization. The
command refuses pre-disposal legacy E2E reports instead of treating their clock
as the new scope. Run its rejection tests with
`node --test scripts/summarize-layout-report.test.mjs`.

`scripts/layout-adoption.mjs` applies the fixed performance conditions to audited
additional and legacy E2E summaries. It requires complete coverage, a consistent
host/compiler/manifest and a qualifying metric across every member of one native
major group. Any reproducible E2E regression blocks that candidate. Its tests also
reject missing comparisons and prepared-input summaries. A performance pass never
sets `migration_authorized`: semantic/physical verification and migration
remeasurement remain separate requirements.

`node scripts/report-layout-comparison.mjs SUMMARY_DIRECTORY` renders all four
audited subsets into `_build/layout-measurements/comparison-report.md`. It retains
the source/report identities, absolute timing medians, paired intervals, RSS ratios
and five-phase ranges. Prepared measurements are tabulated separately and cannot
replace E2E comparisons. The generated draft is not an allocator audit or a final
completion certificate.

This calculation alone does not authorize adoption. The full mandatory matrix,
valid timing scope, semantic gates and source provenance must be established
separately. Apply the 20% threshold to every member of a preselected major group;
do not pool away a reproducible regression in any other required case or target.

## Historical debug measurements

Build and measure with the repository's pinned MoonBit toolchain:

```sh
moon test --target native src/execution_relation/sequence_scale_wbtest.mbt
node scripts/measure-local-relation.mjs
```

The default executable is the native **debug** whitebox test binary. An explicit
binary path may be supplied as the first argument. Each of twelve shapes runs
three times in a fresh process. The runner checks the exact test-result event,
not merely the executable exit code. macOS `/usr/bin/time -l` reports bytes;
GNU time on Linux reports KiB, converted to bytes in the report.

The measured scope includes startup, fixture construction, checking/lowering,
input decoding/admission, execution and assertions; it excludes compilation.
Peak RSS includes test fixtures and the runtime, not just live Relation tables.
Logical budgets do not claim to cap this RSS. These figures do not establish
browser/Worker capacity, production latency or performance on other machines.

Cases cover 100/1,000/10,000 rows, 2/64 columns and equal/different grouping
keys. Unique input IDs make the grouping winner independently predictable.
The same generated sequence performs rename, identity drop, stable sorting,
projection/distinct/take and an alias branch with dedupe/sort/take. Closed-form
expected values check both outputs and retained payload. Nonselected intermediate
outputs must be released. Scalar-domain and logical-budget boundary tests remain
separate from this size matrix.

Reports record source commit, worktree state, executable and test-source hashes,
host identity and all samples. Rebuild before measuring after source edits; a
report is evidence for its recorded build, not for a later revision.
