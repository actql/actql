# Active ordinary-name fixture repair

The reproduction commands for [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-frontend-reserved-fixture-repair/prepared-checks.mjs) refer to the linked historical revision.

G's original d676 campaign failed 336 cases, including 130 in the three Frontend packages. This unit addresses the reserved binding/alias candidate group without changing the parser, lowerer, checker, or execution owners. The independent Vector submitted branches remain separate.

The branch starts at `d676dc5c85fbbcba23d85659777d2ccdf975c526` and normally fast-forwards to main `f51d8d7d03648efab8db7af323ab9105881d7a68`. The original archive SHA256 is `311ead97093fb1504f46dcf07908611df307433edac6f329bcc48a51787cbaf0`; all 130 original failure-line hashes match the supplied inventory. Original full-campaign failures and receipts remain immutable in the workspace integration-owner evidence directory.

## Existing rule and correction

The shared `query_identifier_roles.mbt` keyword owner and adopted binding-identifier-roles review require quotation at ordinary binding/output/range alias positions. Active fixtures still used bare CURRENT, ROWS, AT, or OR there. The affected query_syntax tests and many query_program tests stopped before reaching their original scope/type/operation assertions.

This repair quotes only those ordinary declarations and implicit derived/PIVOT aliases. Names and their references retain their spelling. Schema/signature keys, later field/path components, JSON data and machine Program names are unchanged. Two syntax AST expectations record `quoted: true` for the now-authored backticks. Test titles, complete Program controls, row/schema/order assertions, predicates, limits, source-sharing checks, and all intended semantic refusals are preserved. Historical source remains accessible at its original Git object.

`authored-text-changes.json` records the original and corrected synthetic source chunks with independent byte hashes, plus before/after file hashes. It is authored-input evidence; no expected Program, row, schema or CID was generated from product output. `selection.json` contains only the 78 affected files and two existing quoted-name/refusal control files.

The membership rejection expectation was a separate diagnosed stale expectation. The original two SQL keys now have independent complete Program controls using ordinary ARRAY/IF/membership nodes, the original implicit ASC NULLS FIRST order, and the same source/fields/aggregate limit. Two incompatible ARRAY-domain controls retain the existing common Source refusal. No annotated or computed operand is converted to a literal list. The current query-text prose is aligned with the existing common language contract. Graph AoA contract pin and policy Program Definition preimage remain separate diagnoses, not hidden by this fixture change. A corrected syntax entry may expose further failures; such results must remain failures until their own existing contract is satisfied.

## Limited verification

`node reviews/2026-10-13-frontend-reserved-fixture-repair/prepared-checks.mjs EXACT_SOURCE` uses the existing nonzero Moon test wrapper under a single 60-second/TERM5, nonHeavy guard. It executes selected files only, not all Core/all targets/packed/Provider/Hosted CI. Report actual counts and the termination receipt at the exact source. No runtime success is asserted by merely preparing this command. Public installed E2E for this unit is 0 until observed separately.

## Retained first attempts

- `c867727bd51adb6dbd3d60f356700c13cdbca504`, run-DHJGls: Node argument parsing failed before Moon execution (exit 9). Its source and receipt remain retained; it is not a test pass.
- `a19e61fc080ca23ece06a570209d4dd3178d2f54`, run-6KR6VB: actual JS 494 tests, 492 passed and 2 failed, under the original 60/5 guard. The stale membership refusal and the remaining implicit UNPIVOT `current` alias both failed. The next repair quotes that alias without changing its complete independent Program. Compiler/package success is not public installed E2E.

The authored-text manifest records the initial role repair at c867. Later source hashes and changed membership controls belong to their own commits, rather than reinterpreting the initial manifest as evidence of later executions.
