import assert from 'node:assert/strict';
import test from 'node:test';
import {createWorkersFiniteRuntime} from '../../_build/workers/finite-test-runtime.mjs';
import {finiteExpressionConfiguration, finiteExpressionInput} from './fixtures/finite-expression.mjs';
import type {WorkersFiniteConfiguration} from './workers-finite.js';

// Known canonical identity of the installed numeric contract.
const profile = 'sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df';
const document = (operation = 'sum') => JSON.stringify({version: 'actql/0.1',
  id: 'numeric-profile', stages: [{id: 'main', inputs: {}, steps: [
    {as: 'input', values: {schema: {x: {type: 'number', nullable: false}}, rows: [{x: 1}, {x: 2}]}},
    {as: 'grouped', from: 'input', group: {by: [], aggregates: {
      total: operation === 'count' ? {fn: 'count'} : {fn: operation, field: 'x'},
    }}},
  ], results: {rows: {from: 'grouped', fields: ['total']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}});

test('separate finite Worker Unit restores the original numeric Run only with its installed profile', () => {
  const text = document();
  const plain = finiteExpressionConfiguration();
  const configured: WorkersFiniteConfiguration = {...plain,
    environment: {...plain.environment, numeric_profile_cid: profile}};
  const {wire, runDefinitionCid} = finiteExpressionInput(text, configured);
  const host = createWorkersFiniteRuntime(19, configured).host;
  const foreignProfile = 'sha256:' + 'a'.repeat(64);
  Object.assign(configured.environment, {numeric_profile_cid: foreignProfile});
  assert.ok(host.prepare(text));
  const restored = host.admitMaterials(wire, runDefinitionCid);
  assert.ok(restored.preparation && restored.admission && restored.definition);
  assert.throws(() => host.admitMaterials(wire, 'sha256:' + 'c'.repeat(64)), /MoonBitHostFailure/);
  const unavailable = createWorkersFiniteRuntime(20, plain).host;
  assert.ok(unavailable.prepare(document('count')));
  assert.throws(() => unavailable.prepare(text), /MoonBitHostFailure/);
  assert.throws(() => unavailable.admitMaterials(wire, runDefinitionCid), /MoonBitHostFailure/);
  assert.throws(() => createWorkersFiniteRuntime(21, configured), /MoonBitHostFailure/);
  for (const malformed of [undefined, null, true, 'sha256:123', 'sha256:' + 'A'.repeat(64)]) {
    const invalid = {...plain, environment: {...plain.environment, numeric_profile_cid: malformed}};
    assert.throws(() => createWorkersFiniteRuntime(22, invalid as WorkersFiniteConfiguration),
      /InvalidWorkersFiniteInstallation/);
  }
  assert.ok(host.admitMaterials(wire, runDefinitionCid).definition);
});
