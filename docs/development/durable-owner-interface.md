# Durable Owner interface references

The existing Common transitions and their physical journal adapters remain the
operation authorities. Prepared transitions, physical commit, durable conflict
and an unconfirmed commit reply are separate outcomes. An observer projects
facts; its result is not a Run result, approval or physical-release ACK.

| Attribute | Existing authority and executable reference |
| --- | --- |
| Responsibility | `src/remote_site_protocol`; `src/remote_transfer`; `adapters/host-common/sqlite-transaction.mjs`: `createSqliteTransaction`; `src/platform_native/remote_journal` |
| Inputs/outputs | `adapters/site-node/sqlite-transfer-journal.fixture.mjs`; `src/platform_native/remote_journal/journal_native.mbt`; `adapters/host-common/observation.mjs`: `createHostObservationConnection`, `observationLimits` |
| Identity | `src/platform_native/remote_journal/journal_native_wbtest.mbt`: `native remote journal durably accepts reconciles and fences transitions`; `src/platform_native/remote_transfer_journal/journal_transaction_fault_native_wbtest.mbt`: `Native destination receipt refusal preserves the exact first durable write`; `src/remote_site_protocol/coordinator_test.mbt`: `Coordinator rejects stale or altered Site observations` |
| Ownership | `adapters/host-common/sqlite-transaction.mjs`: `throwSqliteInitializationFailure`; `src/platform_native/remote_transfer_client/client_wbtest.mbt`: `native Store cleanup follows durable destination ownership`; `adapters/host-common/observation.test.mjs`: `timed-out delivery keeps its connection owned` |
| Synchronization | `src/platform_native/remote_journal/initial_catalog_use_native_wbtest.mbt`: `lost initial acceptance reply preserves the reservation and the original durable stamp`; `src/platform_native/remote_transfer_journal/journal_transaction_fault_native_wbtest.mbt`: `Native transfer keeps the exact started revision after a lost transition reply`; `scripts/test-native-resident-site.mts --redelivery-only`: recovery after an exact Accepted query |
| Failure | `adapters/host-common/sqlite-transaction.mjs`: `outcome`; `adapters/host-common/sqlite-transaction.test.mjs`: `lost physical COMMIT reply`; `src/remote_site_protocol/coordinator_test.mbt`: `Coordinator intent is durable before it authorizes a send` |
| Cancellation | `src/platform_native/remote_journal/journal_native_wbtest.mbt`: `native cancellation tombstone survives restart and delayed dispatch`; `src/platform_native/remote_transfer_client/client_wbtest.mbt`: `durable direct cleanup waits for source stop and retries persistence`; `adapters/host-common/observation.test.mjs`: `failed optional storage initialization` |
| Resources | `src/platform_native/remote_transfer_journal/journal_native_wbtest.mbt`: `destination request fixes one durable Store use before capacity`; `adapters/host-common/observation.mjs`: `observationLimits`; `adapters/host-common/observation.test.mjs`: `queue overflow` |
| Extension | `src/remote_site_protocol/durable_coordinator_record_test.mbt`: `Durable Coordinator refuses legacy and invented history rather than reconstructing it`; `adapters/host-common/observation.test.mjs`: `unknown event content` |
| Verification | `scripts/owner-fault-mutations.test.mjs`; the exact source-qualified journal, Coordinator and observation test selections recorded separately in execution receipts |

The physical COMMIT-reply test writes to real SQLite, loses only the returned
acknowledgement, then reopens and observes the same original attempt twice
without another write. Reclassifying that throw as a known failure is detected
by the independent assertion. Suppressing an original operation failure inside
the observation wrapper is detected by its original-error assertion.

The existing source-less fixture path may execute unmodified adapter sources
against qualified compiled Owner artifacts without rebuilding them. That is a
component qualification, not a newly compiled runtime or normally installed
public product. Lost/duplicate/reordered/stale-generation, permission, deadline,
physical cleanup and unknown-outcome cases retain their individual receipts.
