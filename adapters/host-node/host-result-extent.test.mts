import assert from 'node:assert/strict';
import test from 'node:test';
import {clientNodeValidResultPublicationExtent as validExtent} from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import recipe from './host-result-service-recipe.cjs';

// This validates support DATA, not a caller-issued allocation or Run permit.
// Registered public numeric scale tests exercise the original fixed callback.
test('Result publication accepts original extents beyond collection support without granting bytes', () => {
  for (const rows of [0,10000,10001,100000,2147483647]) {
    assert.equal(validExtent(1,rows,10000000,1),true);
  }
  for (const rows of [-1,1.5,NaN,Infinity,2147483648]) {
    assert.equal(validExtent(1,rows,10000000,1),false);
  }
  assert.equal(validExtent(0,100000,10000000,1),false);
  for (const bytes of [0,-1,1.5,2147483648]) {
    assert.equal(validExtent(1,100000,bytes,1),false);
  }
  const control={}, journal={sharedControl:control};
  const service=recipe.declareHostResultServiceRecipe(control,journal,{},{});
  assert.equal(service.result.maxCollectedRows,10000);
  assert.equal(Object.hasOwn(service.result,'maxRows'),false);
  assert.equal(service.store.maxObjectBytes,service.store.capacityBytes);
  assert.equal(service.store.capacityBytes,536870912);
  assert.equal(service.store.maxContractNodes,service.store.maxObjectBytes);
  assert.equal(service.numericalBackingClaim,false);
});

test('command-only Effect publication preserves finite result, row and contract extents', () => {
  const maxWireInt = 2147483647;
  assert.equal(validExtent(0, 100000, 10000000, 0), true);
  assert.equal(validExtent(0, 0, 1, 0), true);
  assert.equal(validExtent(0, maxWireInt, maxWireInt, 0), true);
  assert.equal(validExtent(Number.MAX_SAFE_INTEGER, 0, 1, 0), true);
  for (const results of [-1, 0.5, Number.MAX_SAFE_INTEGER + 1, NaN]) {
    assert.equal(validExtent(results, 0, 1, 0), false);
  }
  for (const rows of [-1, 0.5, maxWireInt + 1, NaN]) {
    assert.equal(validExtent(0, rows, 1, 0), false);
  }
  for (const bytes of [0, -1, 1.5, maxWireInt + 1]) {
    assert.equal(validExtent(0, 0, bytes, 0), false);
  }
  const coerced = '1' as unknown as number;
  assert.equal(validExtent(coerced, 0, 1, 0), false);
  assert.equal(validExtent(0, coerced, 1, 0), false);
  assert.equal(validExtent(0, 0, coerced, 0), false);
});
