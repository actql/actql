# Supplied input-key continuation repair

The reproduction commands for [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-vector-source-evidence-design/prepared-checks.mjs) refer to the linked historical revision.

This child keeps the original SourceView declaration and conditional key
validator. It does not create a Source engine, key certificate, evaluator,
catalogue or new budget. No public acceptance is claimed.

The installed path is `begin_row_capture` → `prepare_guarded_supplied_relation`
→ original complete-input value guard → supplied key continuation → selected
Relation child → original output guard and capture owner. Both this continuation
and synchronous `validate_captured_keys` use the same key witnesses, typed
`KeyAtom` domains, duplicate check and cumulative `ControlBudget` charges.
The remaining logical work is handed to the selected child rather than renewed.
Input rows are borrowed until cleanup; owned tuple/map/column entries are retired
before their references are cleared. The continuation closure does not retain
the supplied input after state cleanup.

The previous `f68360c69bfc0992d53aad4150129b1d4ab83264` result is still
acquisition **6 passed / 2 failed**, not a successful source qualification.
`run-4f4Z70` preserves both the invalid arithmetic-select fixture and the actual
installed two-page `id=0` duplicate that escaped the original filter.

The corrected projection is ordinary `select: [{"value":"payload"}]`, with
duplicate input `id=2` and distinct payloads 5 and 6. Expected failure remains
`InputKey(0, DuplicateKey(0, 1))`. The filter-excluded duplicate remains two
identical `id=0` pages. The valid two-page case checks both synchronous and
continuation capture, live reread without additional page charges and cleanup.
Original public Vector 12-normal/8-refusal fixture bytes are unchanged:
`9717e6a803428dadf392562f891687bad8ddbb88691cfbbe6e37137e0fff804f`.

## Prepared checks

From this worktree root, bind `SOURCE` to the exact clean submitted child SHA.
Each command is a separate existing nonHeavy **60 seconds / TERM grace 5**
guard, JS **-j2**, with nonzero discovery and before/after source fences:

```sh
node reviews/2026-10-13-vector-source-evidence-design/prepared-checks.mjs SOURCE keycursor
node reviews/2026-10-13-vector-source-evidence-design/prepared-checks.mjs SOURCE acquisition
```

`keycursor` selects original synchronous input-key 4 and new continuation 4.
The new independent charge control is 19: key/field 2, two name candidates 6,
first row/cell/UTF-8 text 4 and second row/cell/UTF-8 text 7. It checks equal
logical allowance, physical work across quanta 1/7, peak 5 entries, exact
one-short work/space refusals, cancellation during text and narrowed-input
liveness. `acquisition` selects the original 8 named Source cases. A compile
failure stops execution; unexecuted cases remain unexecuted.

The original declaration 11/11 is evidence at
`40302d12507c2cd32ef7ff60f1d46a54297924e2`, with unchanged declaration/test
inputs. It is not silently re-labelled as this child's execution.

The pinned four-file formatter completed at `run-ur87ee`, exit 0, before this
child was committed. Its receipts/logs and actual Owner 16016/group/lock closure
are preserved at workspace
`reviews/2026-10-13-b-vector-release-consumer-evidence/source-key-format-run-ur87ee`.
Formatting is not compile or runtime acceptance. Generated public interfaces,
affected consuming API checks and final freshness remain pending. Native/Wasm
execution, new packaging, installed Local/HTTPS and public adoption are zero.
The original typed hash-map operations are retained; these selected checks do
not claim a whole-engine/all-domain boundedness campaign.

## First continuation execution and cleanup follow-up

Fixed `92d946a16a1f0dbdb67a222c56cebe3ec5dbdd3f` compiled successfully at
`run-dgMiMo`; acquisition was 7/8, exit 2. The installed duplicate reached the
exact expected `InputKey(0, DuplicateKey(0, 1))` refusal. Its subsequent cleanup
failed because `advance_row_capture_cleanup` resumed an already stopped wrapper
after provider cleanup returned pending. Original raw logs, focused reports and
that compiled module are preserved in workspace
`reviews/2026-10-13-b-vector-release-consumer-evidence/source-key-run-dgMiMo`.
Owner 17819, children/group, compiler and locks ended; that does not declare the
failed in-process cleanup successful.

The follow-up observes existing `managed_provider_stopped` before resuming.
A stopped child remains owned and cleanup is retried through the same callback;
running cancellation observation still advances under the original quantum.
No refusal is caught, no terminal failure is replaced and no capacity is returned
while reclamation remains pending. The original duplicate case now also checks
that pending cleanup retains the exact execution reservation until complete.
