# Keep the original JOIN continuation obligations under shared Values binding

The reproduction commands for [join-continuation-prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-frontend-core-checkpoint/join-continuation-prepared-checks.mjs), [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-frontend-core-checkpoint/prepared-checks.mjs) refer to the linked historical revision.

After normally adopting main `9bff5b8407600f24e0a5b106decb7b9362bec9d4`, the
six original selected files produced `run-IQbgT7`: **13/26**, exit2,
complete=false. The thirteen failing cases compare complete Programs with
historical two/three-Stage Values placement and private bindings. The current
Programs keep the original operations and their order. No product bug is inferred
merely from the structural mismatch.

Retain each original complete staged control and all original parameterized
tail literals. Check the retained control through the strict common checker.
Add a current complete control using the original typed Values exactly once per
producer definition and the existing installed named-input binder's coordinates.
Two references to one original producer share one seed; distinct producer Stages
remain separate even if payloads are identical. No runtime/owner adapter is added.

Keep every original JOIN kind/key/select/ceiling, WHERE expression, take count and
offset, edit expression, DISTINCT column, sort direction/NULL policy, public
projection and field order. Only Stage imports and private from/as coordinates
change. In particular, the Pipe edit field names `aql_pipe_set_3` and
`aql_pipe_extend_3` remain unchanged: they are expression coordinates, not shared
input binding allocations. Specialized JOIN roles reserve every role after the
four original range/seed slots, including roles that emit no Step in that case.
This derives output5/sorted11/taken12/result14 without reading an issued Program.

The independent Node oracle uses the preserved Git fixture hashes and direct JSON
structures. It imports no compiler/runtime functions. It compares each full new
control with a coordinate-only transformation of the original, checks all
original tail arguments and never renames arbitrary expression/data strings.
MoonBit changes only explicit from/as members in the controlled fixture tails.
It still compares the complete generated Program to the complete independent
expected Program; it does not normalize the product output to hide mismatches.
All original source strings, scope refusals and construction caps remain.

Original exact source `2577d95d0f92f3ac02d2725de52db0b996b8f73e` and its
26-case receipt remain outside Git with actual Owner ±31324/own-lock closure;
that failed run is not promoted to PASS. Final clean-source results are separate.

Reproduce the selected six files plus independent Node controls using
`node reviews/2026-10-13-frontend-core-checkpoint/join-continuation-prepared-checks.mjs`
under the pinned toolchain and existing nonzero 60s/TERM5 non-Heavy guard.
New installed E2E0; full Core, Heavy, Native/Wasm execution, package/provider
campaign and Hosted CI0. Remaining original checkpoint cases are not closed by
this fixture migration and require their own evidence.

[Historical Node oracle](https://github.com/actql/actql/blob/57bbee0a583a7eb4557af8c5ddd1e8acb62c9b01/reviews/2026-10-13-frontend-core-checkpoint/join-continuation-oracle.test.mjs) for this review revision.
