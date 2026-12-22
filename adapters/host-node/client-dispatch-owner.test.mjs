import assert from 'node:assert/strict';
import test from 'node:test';
import {runInstalledStrategy} from '../host-common/strategy.mjs';
import * as cancellationMoon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
// Reuse the existing distribution-client gate for bounded two-source owners.
import './two-source-public-host.test.mjs';
import './client-dispatch-observation.test.mjs';

test('a rejected preflight custody handoff cannot stop or release its setup', async () => {
  // This coordination control has no resource-bearing setup.
  const setup = {};
  const primary = new Error('independent preflight refusal');
  const rejection = new Error('receiver refused custody');
  let stops = 0, closes = 0, handoffs = 0, rejectedOwner;
  const core = {rejectStrategyPreflight: cancellationMoon.clientRejectStrategyPreflight,
    stop() { stops++; }, closeOutputs() { closes++; },
    usage: () => ({reservedTransferBytes: 0n, heldBytes: 0n,
      reservedRetentionBytes: 0n, reservedExecutionBytes: 0n})};
  await assert.rejects(runInstalledStrategy({
    setup,
    runtime: {
      core,
      contributions: [],
    },
    publication: {
      beforeCompute: () => { throw primary; },
    },
    cleanup: {
      retainPreflightCleanup: owner => {
        handoffs++; rejectedOwner = owner; throw rejection;
      },
    },
  }), error => {
      assert.equal(error.primaryFailure, primary);
      assert.equal(error.cause, primary);
      assert.deepEqual(error.cleanupErrors, [rejection]);
      assert.equal(error.cleanupPending, true);
      assert.equal(error.cleanupHandle, undefined);
      return true;
    });
  assert.deepEqual({handoffs, stops, closes}, {handoffs: 1, stops: 0, closes: 0});
  assert.equal(rejectedOwner.status().pending, true);
  await assert.rejects(runInstalledStrategy({setup, runtime: {core, contributions: []}}), {code: 'StrategyAlreadyRunning'});
  assert.deepEqual({handoffs, stops, closes}, {handoffs: 1, stops: 0, closes: 0});
});

// The former whole-Plan reservation counterexample must now fit its actual
// small outputs. Keep the exact Programs and normal Host, and verify Saved
// identity rather than requiring the obsolete six-Result preparation refusal.
