import assert from 'node:assert/strict';
import test from 'node:test';
import {issueInstalledRunControlObservation} from '../host-common/run-state-observation.mjs';

const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href);

test('Run-control issuer failure retains its typed reason across the Host JS bridge',
  () => {
    assert.throws(() => issueInstalledRunControlObservation(moon, {
      revision: -1, cancellationRequested: false,
      physicallyUnstarted: false, preDispatchFailureConfirmed: false,
      physicalCloseConfirmed: false,
    }), error => {
      assert.equal(error.message, 'InvalidRunControl');
      assert.equal(error.cause.code, 'MoonBitHostFailure');
      assert.equal(error.primaryFailure, error.cause.cause);
      assert.equal(typeof error.primaryFailure?.$tag, 'number');
      return true;
    });
  });
