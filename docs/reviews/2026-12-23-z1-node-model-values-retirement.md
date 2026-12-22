# Z-1 Node Model and Values retirement

Pre-removal source is `94b2ebbf7bf6ca9f83bc1417ae1d42dcf1c392f4`. The line numbers below refer to that commit.

## Runtime and distribution

`ordinary-values-run-submission.mts`, `client-combined-debug-journal.mts`, and `client-values-run-state.mts` had zero tracked callers. The only production dependency between the removed Model drivers was `installed-infer-run.mts` importing `installed-composed-infer-run.mts`. Their other tracked callers were in the four test files below or in the test-only INFER cleanup fixture. The surviving nullable cleanup case imports the same MoonBit exports directly. The Mock ledger cases call the existing Mock profile ledger, which was the endpoint of the removed dispatcher trampoline.

The stock Local package inventory in [local-node-package-inputs.mts](../../scripts/local-node-package-inputs.mts) starts from the shared adapters and adds the Source and Effect entries from the checked Connector manifests. The package builds their resolved graph in [build-local-node-adapters.mts](../../scripts/build-local-node-adapters.mts). The removed paths and exported entry symbols are absent from the tracked package inputs, manifests, public exports, and production callers. The tooling compilation glob previously included the removed sources.

`client-dispatch-owner.mts` and `client-dispatch-tracking.mts` remain together. `installed-managed-source.mts` imports the owner type. The DuckDB Native query and two-source tests, installed Effect plan and Site tests, and managed Source tests still use its dispatch or Store helpers. The corresponding test and packaging inputs remain. CI continues to run the surviving retained-row Source case with the regular Node test runner.

## Checklist coverage and remaining evidence

Checklist sections refer to the integration review's `reviews/2026-12-17-phase2/removed-host-checks-to-write.md`.

| Checklist | Coverage that remains | Detail retired with the old Node caller |
| --- | --- | --- |
| 1-7, 3-2, 3-4 and 6-6 | The [public Model recovery suite](../../adapters/host-node/model-resume-public.test.mjs) exercises original Project Source files across approval and cold reopen, renewed Source capture, and refusal of a different Run's saved request. [Common recovery tests](../../src/client_local_host/preparation_request_model_recovery_js_wbtest.mbt) check the original recovery census, ledger, capacity, and refusal before reading another material. The surviving retained-row Source test checks the exact Request, binding, and absence of physical read. | The old runner's order of Source preparation, authorization, closure validation, and `restoreRead` is no longer tested through that caller. An exact public equivalent for every cold SERIALIZE, missing adapter, or partial restored-segment fault is unverified here. |
| 4-1, 4-2, 4-3 and 4-5 | [Common Source Work tests](../../src/client_local_host/source_work_progress_wbtest.mbt) check that confirmed Compute cleanup precedes release. [Common Model Graph tests](../../src/client_local_host/preparation_request_model_graph_js_wbtest.mbt) exercise original Query and Content cleanup, live provider backing, and child-first retirement for two Model Scopes. The retained Source-ledger suite still checks the original nullable failure, two pending children, and the same in-flight cleanup. | The old composed driver's failed setup retry, per-field accounting for retained reservations versus historical peaks, cleanup after an early abort, and ordered close faults no longer have these particular TS probes. This retirement adds no general proof for 4-2 or 4-3. |
| 3-4 and 7-1 | The public Model suite retains composed direct recovery and the two-Source Project flow. The [packed Mock fixture](../../scripts/fixtures/packed-mock-project-infer.mts) still checks the ordinary SDK Quickstart through fresh and cold Results and an edited-answer Run. The Mock profile tests still check one original two-Source ledger, refusal of a foreign parent, retirement inside the callback, and exact captured Plan reuse. | The old composed entry's provider reuse, direct-kernel versus captured-DAG choice, exact body-read callback forwarding, sticky ledger errors, and private issuance-to-publisher wiring no longer have probes through the deleted runners. The surviving mixed tests still cover the actual Source Unit and Effect publication consumers. |

## Retired test cases

| Test file | Cases before | Cases retained | Cases removed |
| --- | ---: | ---: | ---: |
| `infer-cold-source-authorization.test.mjs` | 17 | 1 | 16 |
| `installed-composed-infer-run.test.mjs` | 32 | 17 | 15 |
| `request-model-caller-lifetime.test.mjs` | 25 | 23 | 2 |
| `request-model-source-ledger.test.mjs` | 19 | 7 | 12 |
| Total | 93 | 48 | 45 |

Counts describe top-level test declarations. The surviving suites also register two cases from a parameterized test.

### infer-cold-source-authorization.test.mjs

- L222 `single-Unit cold recovery authorizes its exact retained Source before restoreRead without reacquisition`
- L231 `cold SERIALIZE recovery confirms and authorizes the Source before restoring the Model read`
- L242 `source-free single-Unit recovery needs no Source continuation or extra input construction`
- L248 `source-free single-Unit recovery opens the original kernel before yielding from its restored read`
- L261 `cold Model recovery rejects missing Source evidence or invalid coordinates before any retained read`
- L274 `failed Source preparation, foreign closure, and denied consumption keep the original primary and cleanup`
- L286 `waiting without retained Source custody cannot start the saved kernel`
- L292 `missing current adapter and current loss refuse before restoreRead and keep continuation cleanup`
- L303 `pending Source continuation close blocks Scope and retries the same authorization owner`
- L313 `throwing Source continuation close preserves even an undefined primary until the same retry succeeds`
- L326 `Model and capture child acknowledgements precede Source continuation and recovery Scope cleanup`
- L340 `ordinary restored Model authorization keeps its common Read without selecting a Node resource codec`
- L350 `failed restored segment construction retains the same Read and Source cleanup without starting Model`
- L367 `current loss during restored segment construction refuses Model and keeps original cleanup`
- L455 `fresh single-Unit Model retains its original Source closure before storing the Model checkpoint`
- L463 `fresh singleton Source retention failures preserve the original failure and close before its Scope`

### installed-composed-infer-run.test.mjs

- L52 `composed setup keeps the original Owner when start fails before driver installation`
- L64 `composed setup retains failed output close and retries the same exact setup`
- L75 `composed setup does not report release while its retained reservations remain`
- L87 `composed cleanup retains the actual reserved-attempt and holding fields`
- L106 `composed cleanup does not retain spent transfer or historical peak as a live resource`
- L118 `composed setup is retained across the actual captured driver early AbortSignal check`
- L130 `composed driver cleanup recovers without awaiting its rejected close again`
- L177 `composed dispatch preserves its first driver failure while an original child refuses stop`
- L241 `actual composed driver retains the known first nullable component failure rather than a secondary execution projection`
- L385 `composed private Compute transfers the same complete original evidence to the existing final publisher`
- L392 `composed private Compute without its original complete issuance cannot publish a Result`
- L398 `composed private preflight preserves the same failed owner until its actual retry settles`
- L470 `ordinary published Model source-free caller forwards its same required input body read`
- L474 `ordinary published Model captured caller forwards its same required input body read`
- L478 `ordinary published Model group caller forwards each same required input body read`

### request-model-caller-lifetime.test.mjs

- L547 `configured source-free Host binds the retained module provider without constructing another provider`
- L723 `complete source-free Host reuses every retained provider and exact child original without reconstruction`

### request-model-source-ledger.test.mjs

- L13 `composed Model refuses missing original Request preparation before Source or publication allocation`
- L238 `actual installed Model Source getter borrows the same adopted Ledger once without a second Root`
- L245 `actual installed Model Source getter refuses foreign parent and does not resurrect an alias after callback retirement`
- L254 `actual installed Model Source getter latches the exact original throwable without another native borrow`
- L291 `complete Model Source getter borrows all original captures from the same adopted Ledger once`
- L302 `complete Model Source getter retains same-parent current loss and sticky original failure without another borrow`
- L487 `same-stage acquired Model uses its original kernel instead of publishing a captured DAG root`
- L498 `separate-stage acquired Model keeps its existing captured DAG route`
- L504 `retired original same-stage Model cannot issue a read or enter the kernel`
- L511 `same-stage Source admission reentry preserves the original pending Scope duty`
- L631 `restored composed Model uses its existing funded retained Source metadata path`
- L640 `restored composed Source missing ports or current loss never falls back to fresh preparation`
