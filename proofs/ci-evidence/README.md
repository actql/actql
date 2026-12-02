# Incremental bounded Session evidence

The implementation accounts for the original 26 actions and four additive
Rows / Events proof/connection actions (30 total) in the selected
`session-evidence` job and authenticates the resulting immutable ZIP in the
required `check` job. Main executes all actions fresh. A PR may reuse only
`mutations-js`, after a successful full-main comparison and independent final
acceptance, with equal reviewed source/runtime inputs. It changes neither
the pipeline partitioning nor the chain/capacity campaigns. The artifact reader
is now a semantic verification input and is no longer maintenance-only.

## Published interface and workflow

### Reusing the execution boundary in another evidence family

The pipeline's local `pipeline-pristine` profile is the first separate family
using the shared immutable-image owner and original consumer. It is exactly
L-M0 / fixed / JS / pristine, with four independent existing minima; it grants
no Actions admission or reuse authority. See the
[implementation and physical originals](../../docs/reviews/2026-10-07-pipeline-pristine-isolation.md).
Default Session execution and every full pipeline obligation remain unchanged.

Session's collector/final/image utilities load the pipeline scientific consumers
only after selecting a registered local pipeline profile. Session action keys
therefore exclude the separate pipeline oracle/receipt directory; changing its
bytes or membership does not invalidate Session evidence. The one remaining
generated eager import, `relation-pipeline/inventory.mjs`, and its runner
extension are derived from their `.mts` sources and the pinned compiler inputs. The authored
bytes and mode bind the exact reviewed import/effect boundary. Missing or changed
inputs leave the action unresolved until its boundary is reviewed. The module
and its reviewed helper have no top-level filesystem reads. This is a
limited manual dependency boundary, not a general JavaScript dependency parser.
The pipeline profiles still stage their full own snapshot and use the same
scientific validators. Session/pipeline, target and local/Actions authority
cannot be substituted. Input equality alone never authenticates an original,
qualifies an action for reuse or establishes net CI savings.

Run it from a clean committed checkout using the repository's checked-in
toolchain pin, a Linux x64 Moon distribution matching that pin, and an immutable
Linux x64 Node builder image. The existing entry point checks their actual bytes,
platform, startup, source membership, and owner custody, and acquires the shared
heavy lock. Replace the two explicit local paths/identities below with your own
verified inputs; a mutable image tag or a host Moon binary is not a substitute.

```sh
npm run build:typescript
node proofs/ci-evidence/local-isolated-acceptance.mjs run \
  --engine /absolute/path/to/docker \
  --builder-image sha256:VERIFIED_LINUX_X64_BUILDER_DIGEST \
  --moon-home /absolute/path/to/pinned-linux-moon-distribution \
  --profile pipeline-pristine
node scripts/local-checks.mjs test node --timeout-seconds 90 -- \
  proofs/ci-evidence/pipeline-pristine-replay.test.mjs \
  proofs/ci-evidence/local-isolated-acceptance.test.mjs
```

To connect another family, bind its finite action/target/phase, source bytes and
directory membership, independent oracle and requested Program in the existing
staging/consumer boundary. Keep that family's original executor and resource
owner. The pipeline example retains original compiled fixtures, inputs, logs and
receipts, validates them against its oracle, and uses a separate authority domain.
Do not copy Session's narrowed closure, issue reuse permission from local success,
or treat one accepted phase as the complete family's obligations. Preserve each
full campaign's mutation, restoration, target and final-audit requirements.
Expanding registration or admission requires a reviewed implementation and actual
acceptance; callers need no per-run G approval for this already registered local
profile. It is not yet connected to hosted pipeline action acquisition.

The separate registered `pipeline-fixed-js` profile extends the same local
entry point to L-M0 / fixed / JS: four mutants, each with an independent pristine
observation and a new-owner post-restoration observation (12 original executions).
Use the command above with `--profile pipeline-fixed-js`; no mode, part, target
or minimum override is accepted. It uses the existing pipeline mutation engine,
independent anchors/oracle and workspace owners. The ordinary runner retains
JS/Wasm/Native, exploration, complete-part admission and all final audits.

```sh
node scripts/local-checks.mjs test node --timeout-seconds 90 -- \
  proofs/relation-pipeline/mutations.test.mjs \
  proofs/relation-pipeline/mutation-parts.test.mjs \
  proofs/relation-pipeline/fixed-js-replay.test.mjs \
  proofs/ci-evidence/local-isolated-acceptance.test.mjs
```

The fixed profile preserves each actual mutation, healthy and restored receipt,
input, source snapshot, compiled fixture and log. Its final consumer requires
anchored detection, normal semantics, byte-exact restoration and a new owner in
the same mutable source/build root. Normal and isolated observations are compared
without discarding values, NULL, schema, ordering or work. Captured normal process
status/output remains available when admission fails; partial execution or a
timeout cannot replace the complete report. See the
[implementation, actual diagnostics and remaining acceptance](../../docs/reviews/2026-10-08-pipeline-fixed-js-isolation.md).
Recorded physical acceptance at the linked fixed SHA covers 12 actual normal and
12 actual image observations, all four anchored mutations, pristine/new-owner
restoration, normal/image scientific agreement and final refusal of 13 altered
copies. Reconsume its immutable originals without repeating compilation:

```sh
node scripts/local-checks.mjs test node --timeout-seconds 90 -- \
  proofs/ci-evidence/pipeline-fixed-js-replay.test.mjs
```

The separate schema is rejected by full-part admission and grants neither Actions
authority nor reuse permission. A new family still needs its own finite source,
phase, oracle and owner connection evidence; these pipeline observations cannot
be promoted to a different family, target or full campaign.

The [contract](CONTRACT.md) describes the eventual closed reuse boundary.
`cli.mjs catalog`, `plan`, `seal`, and `check` are the public data interface.
The initial plan returns `execute` for every registered action and explicitly
does not authorize reuse. `seal` interprets command output; it is not a trust
witness without authentication of the actual successful Actions producer.

The workflow uses the existing executions directly:

1. `collect.mjs init` resolves the live Session job, actual checkout revision,
   run HEAD, run/attempt and repository through the read-only Actions API.
2. The existing mutation runner executes once unless its independently verified
   acquisition plan selects a qualified main original. Fresh source restoration is
   checked before a receipt is recorded. The final existing bounded Session
   runner records its actual model and three-target test executions.
3. `collect.mjs finish` runs the executable Lean checker over the complete registered
   applications and records the exact Lean input/output digests.
4. Upload the original receipts, observations, results and certificate as
   `session-actions-<run>-<attempt>-<tested-revision>`.
5. `final.mjs` downloads that ZIP without extracting or executing it, checks
   its digest against independent Actions metadata, authenticates each
   successful producer job and reconstructs the exact required inventory,
   source inputs and certificate binding. Missing or inconsistent evidence
   fails the required check. The final consumer validates the trusted producer's
   executed Lean certificate rather than installing Lean and repeating its run.
6. The final check uploads `verified-family.json` separately as
   `session-applicability-<run>-<attempt>-<tested-revision>`. A later PR requires
   its actual successful `check` owner, whole successful main run, source ZIP
   digest, complete fresh inventory and confirmed scientific comparison. A
   producer success or matching counts cannot substitute for this acceptance.

The receipt distinguishes the actual tested PR merge revision from the run's
head revision. Fresh fork PR observations may satisfy their own current run;
they cannot be adopted as protected main origins. Raw receipts are never
rewritten to a later candidate.

Main integration now uses the ordinary full `workflow_dispatch` run. Historical
main-push originals remain readable with their actual trigger. Checkpoint lookup
authenticates the full required job inventory, exact policy, ancestor revision,
repository and attempt; probe/performance-only dispatches and feature-branch
runs are not originals. The manual workflow's optional `native-macos` job may
be skipped, but must still have its unique completed same-attempt job record.
JS, Wasm, Linux-native and every other full family remain required. A skipped
macOS job is not macOS correspondence evidence. Receipt/report/API trigger
agreement is required before and after inspection, rather than rewriting old
receipts to the current trigger. Main always executes fresh.

Draft PR checks are preparation only. Their intentional `awaiting
ready_for_review` final result is neither a qualified original nor full
verification and is not a reason to retry CI. Manual integration scheduling
remains with the coordinator; this evidence connection does not dispatch runs.

## Proven and trusted boundaries

`Reuse.lean` proves checker soundness/completeness, preservation of scope/kind
and every required obligation, and equal-input observation preservation under
an explicitly deterministic observation function. `Claims.lean` fixes the
expected proposition types. The concrete plan is checked by Lean's kernel,
with an axiom audit. These are model properties; they do not prove Git
dependency extraction, runtime determinism, Actions provenance, or production
MoonBit refinement universally.

The source extractor includes byte/mode and directory membership, descriptors,
the checker/recorder/transport and transitive literal MoonBit imports. Literal
`formatter(ignore: ["file.mbt", ...])` is a reviewed non-build option; its bytes
remain in the input identity. Dynamic formatter/import expressions and unknown
options remain open for the affected action. Original Git inputs
are reconstructed independently of receipt labels. The current runtime
observation intentionally retains an unresolved distribution/loader/environment
boundary. It cannot authorize cross-revision reuse. The earlier report-only
inventory has not been upgraded by removing its unresolved labels.

Next units must close reviewed runtime/action boundaries, use the existing
trusted main-checkpoint resolver, compare plans with ordinary successful
executions, enable only the accepted closed scope, and demonstrate relevant
invalidation and net savings on multiple real PRs. This unit is not completion
of the overall incremental verification task; runner savings are not claimed.

## Focused regression scope

Use the repository's bounded Node wrapper for `proofs/ci-evidence/*.test.mjs`
and `scripts/ci-targets.test.mjs`. The small checker tests execute the pinned
Lean kernel; they are not the bounded Session/chain/capacity campaigns.
Regressions cover source/oracle/import/add/delete/rename changes, registry
deletion, open runtime boundaries, whole target/profile replacement, incomplete
obligations, mixed attempts, failed/cancelled origins, missing/changed ZIP
members, certificate input/output changes and token isolation during transport.
Full correspondence and physical tests remain in their existing CI jobs.

## Adding a local obligation through the ordinary PR

All 30 published descriptors, including the four Events Bridge actions, are
protected from the independent integrated main pin in `actions.mjs`. The
initial 26-action revision is historical provenance only. Changing both a
candidate's catalog and its recipes cannot retire a published obligation,
even without an available main comparison. An added local obligation no
longer fails initialization merely because the catalog is
larger. Initialization, the actual runner, producer finish and final consumer
all check the catalog against the same finite execution recipes. A registration
without an executable recipe is refused before collection; a recipe without a
registered requirement is refused too. The new recipe and its runner/fixture
registry are verification inputs, including their bytes and modes.

For an existing numeric/NULL Relation operation:

1. Keep independent expected values and operation-specific boundaries in its
   existing MoonBit fixture. Reuse the common Session/adapter evidence only for
   the already established premises. Do not widen a connection profile by
   relabeling a receipt or inferred result.
2. Add the finite fixture selection, package, optional literal filter, minimum
   test count, reviewed profile, remaining premises and dependency IDs to
   `localExecutionSuites` in `execution-recipes.mjs`. `{target}` in dependency
   IDs expands to the actual JS/Wasm/native selection. The existing Nest entries
   are concrete examples; no execution callback or runner branch is needed.
3. Register the corresponding three action descriptors in
   `bounded-session-actions.json`. The recipe checker compares command, target,
   package, minimum, profile, premises and dependencies, rather than just names.
   Keep every published original descriptor unchanged. New derived connection
   claims additionally require independently reviewed fixture coverage and
   binding checks; adding a local test action does not issue such claims.
   Once an additive descriptor is integrated and published, advance the
   independent protected registration pin in a reviewed policy update so a
   later candidate cannot silently remove it. No retirement rule is implemented.
4. Use the repository's bounded Node wrapper for the changed recipe/application
   tests. Submit the ordinary PR and use its automatic CI. The existing runner
   executes the actual fixture, records its subprocess output and artifacts,
   and adds its current receipt to the complete executed Lean requirement input.
   Missing or substituted new receipts fail final acceptance.

Added local actions execute fresh. Only the previously qualified isolated
`mutations-js` action can currently reuse a protected-main original. New
registrations are not automatically runtime-closed or reusable. Changes to the
execution recipes/runner are policy changes and invalidate old policy inputs;
they do not authorize borrowing an old experiment's evidence. This registration
connection removes a development restriction; it is not measured CI savings or
completion of the whole incremental verification objective.

## Runtime input observation (dependent unit)

`runtime.mjs` inventories actual Node executable bytes and the installed
MoonBit/core and Lean distributions after the existing setup steps. Regular
files carry mode/size/SHA-256; directories carry membership. Symlinks are
recorded without traversing their targets. Missing, unstable, nonregular and
limit-truncated inputs remain explicit coverage gaps. Each distribution has a
50,000-entry / 2 GiB observation bound, including a bounded directory reader.
Those bounds protect the observation; they are not a claim about runtime memory
or a proof that an incomplete installation is sufficient.

One immutable `runtime-distributions.json` stores the relative inventories.
Runtime summaries bind their full encoded content, member counts, bytes and
coverage gaps. Every original receipt also binds that file's exact bytes. The
final consumer reconstructs these summaries from the authenticated ZIP and
rejects missing/replaced inventories or erased gaps. It does not accept a
summary solely because its label matches. Keeping the inventory once avoids
copying the complete distribution list into every action receipt.

`runtime-measurement.json` records inventory time, entries and bytes separately
from semantic input equality. Curated execution-configuration hashes are
recorded, but arbitrary inherited names/values and credential hashes are not.
Physical root relocation is distinct from relative installation identity;
symlink substitution, content, membership and mode changes remain visible.

This unit still does **not** close OS/loaders/system libraries/CPU features,
Node built-ins, arbitrary inherited configuration, external services or
execution-time filesystem mutation. Those residuals are mandatory. An identical
inventory is insufficient to authorize reuse. Comparison still executes every
registered action; no runner savings are claimed yet. Next, a reviewed isolated
executor and protected-main comparison must establish an action-specific
closed scope before activation. Actual Linux inventory cost and corpus
correspondence are automatic-CI evidence, not the tiny local fixture tests.
# Protected-main comparison

`plan.mjs` connects the existing full-main checkpoint resolver to the original
Session artifact transport and receipt authentication. Collection stores
`comparison-plan.json` before normal execution. Every action still executes;
each receipt binds that plan's original bytes. Completion stores the actual
fresh unit counts/durations separately and binds both records in the executed
Lean certificate. The final required check reconstructs candidate inputs,
checks the fresh observations and authenticates the selected main origin again.
Fresh acceptance is independent of optional main comparison availability. If
the original becomes unavailable after collection, the consumer records
`unconfirmed` without modifying the original plan or authorizing reuse. Run,
attempt, repository, digest and completed-archive inconsistencies still reject;
they are not downgraded to a transport/cache miss.

Receipt authentication outages during initial collection also leave every
action scheduled for fresh execution. Authenticated comparisons already made
remain recorded; each unavailable action is `origin-receipt-unavailable`, with
no origin, equality or closed-input claim. The final consumer validates that
partial state and reports `unconfirmed` even if the unavailable receipts later
recover. It neither rewrites the initial plan nor retroactively claims a full
comparison. Completed inconsistent receipt authentication remains
`origin-rejected`, distinct from transport unavailability.

The comparison uses the exact recorded SHA/run/attempt, not a newer main run
that finishes during the candidate. Origin catalogs and source manifests come
from actual Git, not the candidate's relabeled bindings. New registrations,
changed policy/inputs, unavailable archives and rejected origins never satisfy
an obligation from old evidence. A checkpoint/cache miss uses complete fresh
execution without retroactive adoption if the cache becomes available later.

Checkpoint lookup, archive transfer and original inspection costs are recorded
separately at producer and consumer. Matching unit counts are only a finite
comparison of ordinary executions, not output determinism or runtime closure.
The current installed-runtime profile still has mandatory residuals; equal
inputs with those gaps remain `same-inputs-open` and cannot authorize reuse.

The preceding runtime unit (#296, `9058b626d4ebe8ac46c5482d46fc192b64b06d88`)
measured 5,876 ms, 14,096 entries and 2,572,043,660 observed bytes in automatic
run 37164996726. The authenticated archive digest is
`a9393fcbfaba184255c601944ddca840e2bbe9bb3097d457521d5d3da168eaa4`.
Lean's 2 GiB observation limit at `lib/lean/libLean.a` and MoonBit's
`lib/core/lazy_list/README.md` symlink remained unresolved. Its Session producer
checked 26 fresh receipts; this is an observation/correspondence unit, not a net
savings result. Runtime isolation, scoped activation and measured net savings
on ordinary PRs remain required for the overall task.

# First isolated execution: existing JS mutations

The first controlled executor is the unchanged `mutations-js` action: all 13
required mutations, running assertion failures, byte-exact restoration and raw
logs remain required. The collector stages its actual Git snapshot inputs,
the installed pinned Node executable, MoonBit/core installation, required build
shell and inspected ELF loader/library bytes into a `FROM scratch` image. The
pinned Moon build executor invokes `/bin/sh -c` ([n2 source at its pinned
revision](https://github.com/moonbitlang/n2/blob/79d275ef051cf0d4864ae3b4f4947e3f3f035899/src/process_posix.rs));
stage the resolved shell as a regular `/bin/sh`, bind its bytes and loader
inputs, and require its actual startup before the unchanged mutation executor.
This shell startup is not counted as a mutation kill. This action does not
execute Lean, so the Lean installation is excluded by its execution path,
without raising the earlier inventory limit or clearing its residuals.

Staging preserves internal distribution links and binds their targets; missing,
external, cyclic, limited or unstable inputs refuse preparation. An inspected
immutable image ID executes without network, host mounts, inherited CI secrets
or capabilities, with a read-only root and fresh writable tmpfs. The child
compares the actual image inventory and kernel/CPU/environment profile before
execution, makes an actual read-only write probe, runs the original action once
and verifies restoration and unchanged image inputs. Parent and final consumer
independently compare the source bytes against Git and inspect all 13 original
assertion logs. The original log/report artifact locations are preserved.

Only this action receives the isolated runtime profile. The other 25 action
runtimes, final three-target validation, chain/capacity campaigns and required
checks are unchanged. Image preparation, build, execution, inspection and owned
container/image closure costs are recorded separately. No registry base, host
installation cache or parallel receipt ledger is introduced.
The actual built image definition is also checked and retained: fixed ENV,
entrypoint, user and workdir; no extra command, startup hook, volume or health
check. The final consumer verifies this inspected definition independently of
the intended Dockerfile. Staged Dockerfile/control bytes are checked again
before build, and unexpected environment values are not printed.

The first execution unit was comparison-only. The subsequent scoped policy
uses an explicit conditional action/runtime contract; Docker isolation is not
a proof of OS determinism.
In particular, `/proc`, virtual devices, clock/entropy, compiler behavior and
complete dynamic dependency discovery are not established merely by copying
the ELF dependencies. An unreviewed isolated residual cannot be removed by a
carried runtime label. Actual CI execution, main comparison, scoped activation
and net savings remain required. No local Docker or mutation campaign is needed
to submit this bounded executor change; use its natural PR CI.

## Reviewed JS package configuration

The current literal Local whitebox-import delta is reviewed against main
`aae65b850faa3a6d02247c40f8270c8b5bd2d62c` in
[the Local import configuration review](../../docs/reviews/2026-10-11-session-local-import-configuration-review.md).
Unknown configuration still preserves full-source fallback and unresolved
reuse; this review does not adopt a new finite experiment or claim execution.

### Physical source cohort

The isolated `mutations-js` action stages the three existing mutation packages
(`src/bounded_execution`, `src/connectors/local`, `src/query_integration`) and
their literal transitive production/test/white-box imports. Every immediate
member of a selected package remains bound, including unselected tests,
generated interfaces and native sources. The existing bounded-session proof
directory, snapshot audit files and isolated child modules remain present.
The action key and physical image staging use the same package selection.
Excluded packages are absent from the image and the child's writable copy;
their bytes are not merely removed from a label while remaining readable.

Unknown dependency syntax/configuration or nested unmodelled data expands fresh
execution back to the complete source tree and retains the unresolved reasons.
It cannot qualify narrowed reuse. Selected package additions, deletions, renames,
imports, bytes and modes remain inputs. The finite configuration review retains
its existing JS target and exact toolchain pins.

The finite configuration review was refreshed against main
`7e337afa9e5a64035c5925aca1d93ba0ef787aaf`. Relative to the previous scoped-source
revision, `query_integration/moon.pkg` adds only the literal white-box imports
`client_row_source_host`, `bounded_graph_diff` and `relation_results`. Its native
linker options and the other thirteen reviewed configuration files are
byte-identical. The existing closure expands from 165 to 167 packages, adding
the complete neutral row-host and bounded Graph-diff packages. No import syntax,
target or toolchain exception is added. The actual-Git regression requires a
healthy narrowed cohort and every immediate member of both integrated packages,
including white-box tests and generated interfaces; full-source fallback cannot
silently satisfy that healthy narrowed-cohort fixture.

The subsequent review against main
`d093bcedf8b64b5d7b3e8fdecc988310c51bff90` also admits the literal `sha256`
import added to `platform_native/remote_transfer_journal/moon.pkg`. The retained
Transfer destination reader uses it to hash its reader identity. The manifest's
target predicates and native options, the other thirteen reviewed manifests,
the JS target and toolchain pins are unchanged. SHA-256 was already in the
transitive cohort, so this remains 167 packages. The actual-Git regression now
requires that direct import, the exact journal review and every immediate
journal and SHA-256 member. An independently changed journal manifest still
forces full-source fallback and unresolved reuse; no parser or fallback rule
is relaxed.

The child's original restoration snapshot and the independent Git snapshot
cover the staged cohort. The parent checks selected checkout bytes and modes
before and after isolation; family collection separately retains full tracked
checkout clean/HEAD and per-action/final restoration checks. Image directory
membership, extra files, regular-file modes and bytes are checked independently.
No host mount or additional inherited environment is introduced.

Changing the extractor/executor bytes invalidates earlier action keys. A
successful old full-source mutation run does not establish this new execution
boundary. Actual isolated execution of all thirteen mutations, restoration and
final consumer verification are still required, followed by compatible fresh
main comparisons and ordinary PR reuse. CPU identity is retained. Source file
counts are not measured runner savings; capture, image, transfer and final-check
costs remain part of the unfinished net-savings acceptance.

#### New-cohort execution acceptance

Git/filesystem correspondence tests do not establish that the selected files
compile or that the thirteen experiments run in the immutable image. Keep the
following execution acceptance open until evidence for this source policy is
available; an old full-source image or a Draft preparation check cannot close it.

The existing `.github/workflows/ci.yml` `session-evidence` job is the execution
entry. It needs the real Actions repository/run/attempt/job identity, a clean
checkout at the event revision, the pinned Node/MoonBit/Lean setup, Linux x64,
`/usr/bin/docker`, and the existing read-only Actions token for authentication.
Its commands remain, in workflow order:

The workflow selects this job only for the `full` profile. A Draft PR's natural
`synchronize` run is preparation and does not execute it. Once Actions is
available, execution requires an authorized ordinary `workflow_dispatch` for
this branch or an authorized Ready transition and its `ready_for_review` event.
Neither a Draft push nor a completed preparation run establishes acceptance.
Do not change the Draft/Ready gate or synthesize an Actions event to bypass it.

1. `node proofs/ci-evidence/collect.mjs init` prepares and independently checks
   the selected image inputs and records the acquisition plan. For new-policy
   execution acceptance, `mutations-js` must be `fresh`.
2. `node proofs/bounded-session/run.mjs all` retains the existing baseline.
3. `ACTQL_SESSION_COLLECT=true node proofs/ci-evidence/collect.mjs mutations`
   builds/runs the immutable image and closes its owned container/image. Require
   all thirteen registered experiment IDs and their intended suite/filter
   assertions in the raw logs; compile failures, timeouts, absent experiments
   and zero-test runs are failures, not mutation detections.
4. Preserve the intervening chain/capacity checks and the workflow's final
   three-target restoration runs. Then
   `node proofs/ci-evidence/collect.mjs finish` checks the complete inventory
   with the actual Lean checker and retains the original receipt bytes.
5. In the existing final `check` job,
   `node proofs/ci-evidence/final.mjs` authenticates the producer's uploaded
   artifact using its actual artifact ID/digest and the same run/attempt. Require
   the separately uploaded `session-applicability-<run>-<attempt>-<sha>` result.

Inspect `session-actions-<run>-<attempt>-<sha>` for `isolated-inputs.json`,
`isolated-observation.json`, `isolated-execution.json`, the mutation receipt and
result, original assertion logs, and the Lean certificate/output. Check actual
image bytes/modes/membership against Git, physical absence of excluded source,
read-only runtime and shell startup observations, byte-exact child restoration,
unchanged parent checkout, and owner-bound closure. The final consumer must
verify those observations, not just a producer success count.

Local focused Node tests can independently verify source selection, physical
staging/snapshot correspondence and validator refusal fixtures. They do not
execute this image or authenticate a live Actions consumer. Do not set synthetic
Actions variables, remove CI guards or run a host campaign as a substitute.
When hosted execution is unavailable, retain the fixed revision and this exact
acceptance gap; successful main comparison, ordinary PR reuse, related-change
fresh execution and net savings remain subsequent obligations.

The initial mutation input walk encountered fourteen literal package options
that the general limited parser deliberately leaves unknown. The finite policy
in `package-configurations.mjs` records independently reviewed package paths,
full configuration digests and the exact toolchain pin for JS only. These
configurations contain native stub/link options and native/not-native file
predicates; they do not launch native build tools in this JS action. The pinned
Moon [conditional compilation implementation](https://github.com/moonbitlang/moon/blob/94521db/crates/moonbuild-rupes-recta/src/cond_comp.rs)
selects file predicates before build lowering, while native stub/link options
belong to the [native backend contract](https://docs.moonbitlang.com/en/latest/toolchain/moon/package.html#native-backend).

All configuration and source bytes, modes and directory memberships still
participate in the input key, including native sources read by the restoration
snapshot. Accepted records carry the review path, digest, target and toolchain
in the manifest. A changed configuration, toolchain, target, unreviewed package
or option stays unresolved and executes fresh; no general configuration parser
or target-name override grants acceptance. Native/Wasm input closures and the
isolated runtime residual remain separate unfinished obligations. This policy
does not prove Moon's implementation or OS determinism and does not itself
authorize reuse.

## Scoped acquisition and final applicability

See [the scoped acceptance/effects review](../../docs/reviews/2026-10-04-scoped-session-evidence-reuse.md)
for the current conditional runtime contract, ordinary development procedure,
explicit main comparison period and unfinished real-PR savings acceptance.
`acquisition-plan.json` is independent of the submitted receipt list. Main
always executes fresh; only a qualified `mutations-js` original may be adopted
on a PR. Unavailable acceptance before execution selects fresh work. Once
adopted, its retained original ZIP and final-check applicability ZIP are
mandatory and independently authenticated again at final check.

Original receipts are not rewritten; the actual Lean checker consumes the
mixed fresh/reused candidate applications. Reused observations are explicitly
`reused-not-executed`, with no current execution count or duration. The final
applicability artifact records all obligations and is qualified only after its
actual main run/check owner succeeds and its comparison is confirmed.

Production same-owner receipt authentication is atomic: a transport outage
during that group leaves every group member unconfirmed, with no partial
success label. Per-action comparisons from an independently completed group
are retained. The earlier first/later receipt outage regression remains; final
availability never promotes an incomplete comparison or invalid origin into
reuse permission. Optional comparison ZIPs live outside the uploaded receipts;
only actually adopted originals are retained inside the candidate archive.

## Cost correspondence at final acceptance

The executed certificate binds `collection-costs.json` by
`collectionCostsDigest`, in addition to the existing acquisition-plan digest.
The final consumer reconstructs `costObservation` from these fixed bytes,
original receipts, the current context and the actual isolated execution when
fresh. Main applicability reconstructs the same record from the source ZIP;
missing records, changed bindings, invalid durations, wrong owners or relabeled
fresh/reused observations reject. Old-format cost records are not accepted.
The consumer's policy bytes participate in action inputs, so earlier originals
cannot be adopted under a changed consumer contract.

Preparation is already included in the isolated mutation receipt. Its exclusive
duration subtracts preparation once before the partial producer sum. Comparison
subphases remain nested inside comparison total, and consumer verification
encloses its own replay/hashing work. Reused work has null current units/time;
historical receipt time is never counted as candidate execution. Source archive
size is checked against actual ZIP bytes and final API metadata.

`knownProducerMilliseconds` is a partial, sequential phase sum, not wall time or
total runner time. Source/input construction, hashing, writes and precollection
verification are explicitly unmeasured here. Completed producer/check job spans
and archive transfers remain necessary for a net comparison.
`netRunnerSavingsMilliseconds` therefore remains null with mandatory residuals;
cost correspondence alone neither authorizes reuse nor proves savings.
See [the cost correspondence review](../../docs/reviews/2026-10-06-session-evidence-cost-correspondence.md).
