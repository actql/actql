# Sequence temporal diagnostic regression

The reproduction commands for [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-15-sequence-temporal-diagnostics/prepared-checks.mjs) refer to the linked historical revision.

The ordinary installed Sequence cohort at source
`5551a7035490769a0ac0ef7788b95cf320cdb614` reached all 18 Local normal
cases and five refusals. It stopped at the unchanged zero-`within` source:
`ClientProgramRejected` differed from the independent
`ClientProgramInvalidInput` expectation. HTTPS and fresh-process rereading
were not executed. The original failed receipt, installation and Runs remain
outside this source tree; this regression neither retries nor reads them.

The language requires a positive sequence window. The existing
`relation_typing` owner rejects zero as `Temporal(InvalidMilliseconds)`.
The common diagnostic classifier currently discards that known input fact
under `Temporal(_) => UnclassifiedFailure`. Public bound-input checking then
cannot establish an independently invalid input for disclosure.

The narrow tests retain the original source and expectation. They distinguish
invalid milliseconds, invalid checker settings and exhausted checking work,
while retaining unclassified behavior for other temporal causes. The public
counterexample uses both SQL and AQL-text through the existing bound-input
checker. No runtime, language, author limit, disclosure rule, wire code or
identity contract is changed by the tests.

Run each focused selection on a clean fixed source with the pinned toolchain:

```sh
node reviews/2026-10-15-sequence-temporal-diagnostics/prepared-checks.mjs <sha> category
node reviews/2026-10-15-sequence-temporal-diagnostics/prepared-checks.mjs <sha> public
```

Each command preserves the existing nonzero wrapper and its focused
270-second guard, 240-second child, TERM grace 5 and JS job count 1.
These checks establish no installed-product E2E success.

## Narrow repair

The classifier now retains only these three existing typed distinctions:
`InvalidMilliseconds` is invalid input, `InvalidLimits` is invalid configuration,
and `BudgetExceeded` is a checking limit. Other temporal causes retain their
previous unclassified category. The original checker still rejects the same
Program; the original audience/disclosure checker remains responsible for
showing a public input problem. No disclosure bypass is added.

The test-only source `91563b4e275c4cf0f584f908fc51f2536deed5f9` reproduced
both failures independently: the common category was `UnclassifiedFailure`,
and the public bound-input report was `undetermined` with `check_unclassified`.
The installed source and those two focused failures retain separate evidence.
