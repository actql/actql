import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledRowSourcePreparation} from './installed-row-source-preparation.mjs';

test('retained row Source metadata uses the same original Request without issuing a physical read', async () => {
  const preparedProgram = {}, requestIdentity = {}, requirement = {}, declaration = {}, sourceAccess = {};
  const occurrence = Object.freeze({stage: 3, input: 1, task: 0}), preparations = new WeakMap();
  const calls = [];
  const moon = {
    clientProgramMatchesRequestIdentity: (p, r) => p === preparedProgram && r === requestIdentity,
    clientProgramPrepareLocalQueryRequirement(p, stage, input, ...contracts) {
      assert.equal(p, preparedProgram); assert.deepEqual([stage, input], [3, 1]);
      assert.deepEqual(contracts, ['registry', 'values', 'fragment', 'ordered']);
      calls.push('original requirement'); return {$tag: 1, _0: requirement};
    },
    clientProgramQueryRequirementSourceEvidenceFacts: value => {
      assert.equal(value, requirement); return {$tag: 1, _0: ['source', 'contract', 'schema', 'policy', 'internal', 'view']};
    },
    clientProgramRowSourceTarget(d, r) {assert.equal(d, declaration); assert.equal(r, requirement); return {$tag: 1, _0: ['table', 'id']};},
    clientProgramQueryRequirementCid: () => 'requirement',
    clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
  };
  const {prepareRetained: prepare} = createInstalledRowSourcePreparation({
    moon, sourceRefs: new Set(['source']), declaration, site: {connection: 'original'}, sourceAccess, preparations,
    physicalTarget(resource, fields) {return {resource, fields};}, valueCid: value => JSON.stringify(value),
    ordinaryRecoveryBinding(prepared) {assert.equal(preparations.get(prepared).retainedOnly, true); calls.push('actual binding');},
  });
  const facts = {preparedProgram, requestIdentity, occurrence, registry: 'registry', values: 'values', fragment: 'fragment', ordered: 'ordered'};
  assert.throws(() => prepare({...facts, requestIdentity: {}}), {code: 'InstalledSourcePreparationMismatch'});
  const prepared = prepare(facts), owner = preparations.get(prepared);
  assert.deepEqual(calls, ['original requirement', 'actual binding']);
  assert.equal(owner.checkedOwner, preparedProgram); assert.equal(owner.access, sourceAccess);
  assert.equal(owner.originalRead, undefined); assert.equal(owner.managedRun, undefined);
  assert.equal(owner.acquisition, undefined); assert.equal(owner.providerCaptureCapacity, undefined);
  assert.deepEqual(prepared.physicalBinding, {resource: 'table', fields: ['id']});
  assert.deepEqual(prepared.occurrence, occurrence); assert(Object.isFrozen(prepared));
});
