# Restore the original compile/Result boundary controls

The reproduction commands for [compile-result-prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-frontend-core-checkpoint/compile-result-prepared-checks.mjs), [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-frontend-core-checkpoint/prepared-checks.mjs) refer to the linked historical revision.

The exact original source17301 diagnostic `run-QJm5rR` executed only the existing
compile_test indices24-43: **14/19**, exit2, complete=false. Its next step was
unexecuted. After that handle terminated, `run-9xFGYi` selected only the unexecuted
six Result/ordinal/DISTINCT/star/window/key files: **34/35**, exit2,
complete=false. The six failures are stale private role or staged-oracle checks,
not evidence of altered SELECT, WHERE, LIMIT or Result behavior.

Update exactly six quoted assertion tokens in five compile cases to the existing
private role allocations: prefiltered4/filtered7/derived8/taken12/visible13.
Keep their key/SELECT/WHERE/NULL/sort/take checks, SQL/Pipe comparisons and precise
refusals. A separate Node test fixes the whole original quoted-test-token hash and
allows only these six exact token substitutions, not arbitrary data replacement.

Retain the original complete parenthesized-JOIN Program literally and check it
with the strict common checker. Add a complete current topology using its two
original Values seeds and identical JOIN keys/kind/10-row bound/projection/public
fields. The independent oracle fixes the old literal and all original test strings,
then structurally changes only imported-input and Result binding coordinates.
Plain, parenthesized and commuted equality forms still compare full Programs.

No product code, Source/capture/correlation policy, interface, schema, pin,
construction or Host cap changes. #1746's keyed chain capture concern remains an
open coordinator-owned dependency with its author hunk frozen. Passing direct or
fully supplied checks here does not establish that keyed boundary.

Preserve both original source/command/failed receipts and their actual terminal,
Owner/group and own-lock closure outside Git. Final exact clean-source results
are recorded separately. G's original full-Core failure is never rewritten.

Reproduce `node reviews/2026-10-13-frontend-core-checkpoint/compile-result-prepared-checks.mjs`
under the pinned toolchain: existing nonzero 60s/TERM5 non-Heavy guard, 19 selected
compile cases plus the original six consuming files and two independent Node
controls. New external-installed E2E0; full Core, Heavy, Native/Wasm execution,
package/provider campaign and Hosted CI0. Selected success is not full frontend
or current-main acceptance.

[Historical Node oracle](https://github.com/actql/actql/blob/208742c49589dcb1c3dfd1bc2f9b702af125f0c3/reviews/2026-10-13-frontend-core-checkpoint/compile-result-oracle.test.mjs) for this review revision.
