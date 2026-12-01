# Vector scalar Source publication boundary

The reproduction commands for [prepared-checks.mjs](https://github.com/actql/actql/blob/81524b27e083e533dc9fe549b9f53e5191069fab/reviews/2026-10-13-vector-source-projection-order/prepared-checks.mjs) refer to the linked historical revision.

The installed four-package artifact at `adb183b32b00656b58ea014f842332e0607e1051`
accepted the original JSON cosine control on Local and HTTPS, but refused its
SQL Source form before Run admission or Source I/O. The typed cause is
`ResultOrder(UnresolvedOrder)` at `stages[0].results.source`, not an alias,
Vector dimension, or scalar-expression decoding failure.

Independent ordinary Programs were statically prepared against that same
installed artifact. The raw Vector capture Result refuses; simply inlining the
stages moves the refusal to the subsequent sort. Preserving the original
filter/select acquisition capture, then evaluating and projecting the scalar
columns before the intermediate Result, is accepted by the existing checker.
These are static controls, not installed Host execution of this change.

The local change applies only to a single acquired input with the adopted pure
Vector scalar calls and a materialized SELECT immediately followed by ORDER
(and an optional LIMIT). Shared WITH inputs, NEAREST dependencies, DISTINCT,
other functions, and SELECTs deferred for an input-based ORDER stay on their
existing path. The original filter/select capture port remains before evaluation.
The common checker still determines types and resolves every publication/order
obligation. No key, provider order, comparator, evaluator, fallback, or refusal
catch is added.

The unchanged public fixture retains all twelve normal cases and eight static
refusals. In particular, unkeyed Vector-valued CONCAT output remains an unresolved
publication-order boundary. A separate explicitly keyed local-input control is
not a replacement SourceView or a new claim about the installed fixture.

## Verification qualification

- Original public failure and RC remain in the workspace handoff
  `reviews/2026-10-13-b-vector-release-consumer-evidence/`.
- Same-artifact Node-only static controls: `run-MW4MS0`, complete exit 0, four
  independent Programs. No Host, Run, Source I/O, or compiler was started.
- This product change has not yet been compiled or executed. The coordinator's
  exclusive compiler window is respected. `prepared-checks.mjs <fixed HEAD>`
  prepares only the existing 60-second/TERM5 nonHeavy focused JS selection.
- New-SHA Local/HTTPS, package generation, full Core, Native/Wasm execution and
  hosted CI are unexecuted. No matrix completion or merge readiness is claimed.
