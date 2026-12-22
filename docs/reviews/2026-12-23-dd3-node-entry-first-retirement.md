# DD3 Node entry and disconnected dispatch code

This tranche starts at `2a101a1edd421e0470659ed104bc3e58cc28c90d`.

## Removed

- `managed-strategy-worker.mts` and `process-completion-observer.mts` had no callers. The process channel, framing, accounting, and existing process fixtures still have consumers.
- `client-values-cancellation.mts`, `client-effect-observations.mts`, `client-effect-run.mts`, and `local-values-capacity.mts` had no tracked value or type callers. This includes the old Effect compiler types in `client-effect-run.mts`. Current Local and HTTPS use the Common Host operations.
- `entry.mts` no longer exposes its old recovery forwarding method. The mixed program bridge test still exercises evidence refusal and cancellation through the actual recovery helper and asserts zero Journal lookup and runtime load. The helper and its types still belong to the older Effect Site test path.
- `entry-rela.mts` keeps the checked RelA-only execution exercised by `entry-rela.test.mjs`. Its five unused forwarding exports were removed.
- `command-original-field-key.fixture.mjs` and its ignore exception had no consumers. Its dormant variants included duplicate field keys, missing input keys, separate Capture members, and unpublished handling. The sibling `command-original-key.fixture.mjs` still supports the actual Notion property codec tests. No enrolled test case was removed or skipped.

## Live boundaries

- The standard entry still drives the no-DuckDB CI subset, Graph and DuckDB execution tests, Effect computation fixtures, and a diagnostic benchmark. The legacy dispatch owner and Effect Site still provide values to the mixed Source and Effect suites and supply types to installed adapter sources. Their callers need to be separated before retiring those files.
- Stock package inputs and the resolved adapter copy graph contain none of the removed modules. The shipped Local and HTTPS entries retain their Source and Effect adapters. The package smoke and Workers policy mentions of `host-node/entry.mjs` are explicit exclusion checks.
- Workers has separate finite and conformance roots. The finite profile loads the compiled Common bridge and the conformance profile still uses shared `host-common/strategy.mjs`. The latter is outside this tranche.
- Cloud source `9478844e66fdf4fba33d9225e849e767e1e1642f` opens the Native Resident and loads the digest-pinned MoonBit portable artifact through `runtimeCore` and the Site signature adapter in `scripts/resident-site-runtime.mjs`. Its tracked value paths have no reference to the Node entry, dispatch owner, or removed modules.
