import assert from 'node:assert/strict';
import test from 'node:test';
import {originalModelRunWire} from './installed-model-originals.mjs';

test('optional Effect admission premeasures its existing Model evidence before encoding it', () => {
  const compiled = {template: {wire: '\"日本語\"'}, preparedEvidence: {wire: '\\'},
    authorization: {wire: '"allow"'}, compiledPlan: {wire: '{}'}};
  const definition = {wire: '{}'};
  const original = originalModelRunWire(compiled, definition);
  const bytes = Buffer.byteLength(original);
  assert.equal(originalModelRunWire(compiled, definition, bytes), original);
  assert.equal(originalModelRunWire(compiled, definition, bytes - 1), undefined);
  assert.equal(originalModelRunWire(compiled, definition), original);
});
