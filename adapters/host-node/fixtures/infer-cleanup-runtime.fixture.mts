// Supply the real cleanup owner to fixtures with separate physical fault ports.
import * as runtime from '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import type {installNodeInferRun} from '../installed-infer-run.mjs';

type InstalledInferRuntime = Parameters<typeof installNodeInferRun>[0]['moon'];
type InferFixtureRuntime = Pick<InstalledInferRuntime,
  'clientAbandonNodeInferOriginalReadScope' | 'clientCloseNodeInferCleanup' |
  'clientCreateNodeInferOriginalReadCleanup' | 'clientNodeInferOriginalReadClosed' |
  'clientNodeInferOriginalReadPending' | 'clientNodeInferOriginalReadStopping' |
  'clientNodeInferOriginalScopeReleased' | 'clientRetireNodeInferOriginalRead' |
  'clientCreateNodeInferCleanup' | 'clientNodeInferCleanupPending' |
  'clientRestoreNodeInferInput'>;

const {
  clientAbandonNodeInferOriginalReadScope,
  clientCloseNodeInferCleanup,
  clientCreateNodeInferOriginalReadCleanup,
  clientNodeInferOriginalReadClosed,
  clientNodeInferOriginalReadPending,
  clientNodeInferOriginalReadStopping,
  clientNodeInferOriginalScopeReleased,
  clientRetireNodeInferOriginalRead,
  clientCreateNodeInferCleanup,
  clientNodeInferCleanupPending,
  clientRestoreNodeInferInput,
} = runtime as unknown as InferFixtureRuntime;

export const inferCleanupRuntime: InferFixtureRuntime = Object.freeze({
  clientAbandonNodeInferOriginalReadScope,
  clientCloseNodeInferCleanup,
  clientCreateNodeInferOriginalReadCleanup,
  clientNodeInferOriginalReadClosed,
  clientNodeInferOriginalReadPending,
  clientNodeInferOriginalReadStopping,
  clientNodeInferOriginalScopeReleased,
  clientRetireNodeInferOriginalRead,
  clientCreateNodeInferCleanup,
  clientNodeInferCleanupPending,
  clientRestoreNodeInferInput,
});

// The tooling-only module declarations intentionally omit these internal
// exports. Require the functions on the compiled runtime before any test runs.
for (const [name, value] of Object.entries(inferCleanupRuntime)) {
  if (typeof value !== 'function') throw new TypeError(`Missing INFER cleanup export: ${name}`);
}
