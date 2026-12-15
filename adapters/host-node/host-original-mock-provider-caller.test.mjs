import assert from 'node:assert/strict';
import test from 'node:test';
import {
  clientNodePrepareMockModelDependency,
  clientNodeSelectModelProviderAdmission,
} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

test('Host passes only the same original Mock installation execution and dependencies to its typed Owner', () => {
  const installation = {}, execution = {}, dependencies = {}, admitted = {}, calls = [];
  const original = clientNodePrepareMockModelDependency(true,
    () => {calls.push('Task'); return {installation};}, () => true);
  const result = clientNodeSelectModelProviderAdmission(true,
    () => assert.fail('No configured physical Provider'), () => assert.fail('No physical admission'),
    () => {
      assert.strictEqual(original, installation);
      calls.push(['admit', original, execution, dependencies]);
      return admitted;
    },
    () => calls.push('current'));
  assert.strictEqual(result.admittedProvider, admitted);
  assert.equal(result.physicalBase, undefined);
  assert.deepEqual(calls, ['Task', ['admit', installation, execution, dependencies], 'current']);
});

test('Host refuses a missing original Task without substituting a configured Provider or validator', () => {
  assert.throws(() => clientNodePrepareMockModelDependency(true,
    () => undefined, () => assert.fail('No original installation')),
  {code: 'InstalledMockModelOriginalUnavailable'});
  assert.throws(() => clientNodePrepareMockModelDependency(true,
    () => ({installation: {}}), () => false),
  {code: 'InstalledMockModelOriginalUnavailable'});
});

test('ordinary physical Provider caller remains unchanged and never reads the Mock port', () => {
  const original = {}, admitted = {};
  assert.equal(clientNodePrepareMockModelDependency(false,
    () => assert.fail('No Mock selection'), () => assert.fail('No Mock admission')), undefined);
  const result = clientNodeSelectModelProviderAdmission(false, () => original,
    value => {assert.strictEqual(value, original); return admitted;},
    () => assert.fail('No Mock admission'), () => assert.fail('No Mock currentness'));
  assert.strictEqual(result.admittedProvider, admitted);
  assert.strictEqual(result.physicalBase, original);
});
