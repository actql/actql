# Canonical positional identity execution

The reproduction commands for [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-16-composite-installed-ledger/prepared-checks.mjs) refer to the linked historical revision.

The original five-normal/two-refusal composite Vector Source fixture was never
an installed success. On the immutable normal four-package `6f5e518e` cohort,
both Local and HTTPS accepted its first JSON Run and then failed before Source
I/O. `ACTQL_E_UNPUBLISHED_RUN` was the final symptom. A separate private safe
observation identified `InstalledMultiSourceLedgerUnavailable`; it was not a
normal product acceptance run.

The unchanged independent JSON control reproduces the earlier cause through
existing typed APIs: the first two captured Source tasks prepare successfully,
but task 2's full checked owner fails with
`Generated(UnsupportedRowComparison(4, candidate_id))`. This precedes the Ledger
capacity calculation. The canonical completion legitimately contains the
nearest producer's positional composite identity, which general scalar
comparison readiness previously rejected as an ordinary object.

## Change

The existing `SortCompletion` now retains each selected checked `KeyField`.
Lowering exposes only the positional component count from compiler-appended
canonical terms. Authored terms receive none. No object shape or row content is
used to infer a key or domain.

The existing bounded comparison cursor consumes those original positions in
numeric component order, searches the immutable object's canonical UTF-16 member
order one probe per advance, and uses the existing scalar comparison frames.
It retains the original work/frame/workspace limits and releases its exact
cursor on abandoned stable sorts. Ordinary object sorting remains rejected.
No wire format, Program identity, input schema, Source supplier, evaluator,
resource ceiling or independent expected row changes.

## Validation

At clean `3ac6cc013d877588dccb497db53c80ce8141a4ff`:

- `node reviews/2026-10-16-composite-installed-ledger/prepared-checks.mjs <SHA> prepare-final`:
  selected two-package build only, 180 seconds/TERM 5, j1, exit 0.
- The same recipe with `final`: actual JS **19/19**, run `run-OETzqH`,
  60 seconds/TERM 5, child 30, j1. This includes the unchanged composite Program's
  generated sequences and installed Ledger, two independent positional controls,
  and 16 existing scalar stable-order/whole-row DISTINCT controls.
- Affected `moon info --target js src/pipeline_typing src/lowering_relation`,
  read-only formatting of the ten changed Moon files, and whitespace/clean-source
  checks: exit 0, run `run-HrgSnL`.
- Actual Owner/child/group and old lease-token absence, selected module FD absence,
  and all 19 observed guards' terminal/lock release fields were checked separately.

The twelve-component control fixes numeric position 2 before position 10; its
independent expected order caught a shortlex-versus-canonical UTF-16 lookup bug
in the first repair. Those 17/18 failures, the original one-test failure,
compile/setup failures and the initial formatting failure remain preserved.
`verification.json` binds the actual input and raw evidence hashes. Documentation
children do not turn these results into a different-source execution.

## Remaining acceptance

New-source installed Local/HTTPS executions: **0**. The original five normal
and two refusal cases per transport, original tuple `[b,a]`, schema, expected
rows, Source counts, reread and cleanup conditions remain unchanged. A new normal
four-package cohort containing this repair is required for that acceptance;
the old `6f5e518e` manifest, failures, Run/DB/WAL/keys and private custody remain
immutable. Wasm/Native execution, Hosted CI and external Provider execution were
not performed for this repair. This unit does not complete the entire Frontend
or the 17-Connector Read/Write goal.
