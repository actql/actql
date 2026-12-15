// Supply the real cleanup owner to fixtures with separate physical fault ports.
import {
  clientCloseNodeInferCleanup,
  clientCreateNodeInferCleanup,
  clientNodeInferCleanupPending,
} from '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

export const inferCleanupRuntime = Object.freeze({
  clientCloseNodeInferCleanup,
  clientCreateNodeInferCleanup,
  clientNodeInferCleanupPending,
});
