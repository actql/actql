import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

test('installed Result read settings cap the wire limit before narrowing to Int32', () => {
  const int32Max = 2147483647;
  for (const [requested, expected] of [
    [1024, 1024],
    [int32Max, int32Max],
    [int32Max + 1, int32Max],
    [Number.MAX_SAFE_INTEGER, int32Max],
  ]) {
    const {limits, payloadLimits} = moon.clientNodeResultReadSettings(requested, 1024, 64, 1048576, 4096);
    assert.equal(limits.maxWireBytes, expected, `wire limit for ${requested}`);
    assert.equal(payloadLimits.windowBytes, Math.min(expected, 4096));
  }
});
