// Actual same-source Common quantity/recipe constructors. No Resource reserve,
// Account/Credential, physical send, normal installation or cleanup is mocked
// into acceptance by these DATA/slot correspondence cases.
import assert from 'node:assert/strict';
import test from 'node:test';
import {captureKintoneEffectConstruction} from '../host/kintone-effect-plan.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {bindInstalledDeclaredUpdatePlan, installedDeclaredUpdatePlan, composeInstalledTargetMutationRecipe,
  selectInstalledEffectCredentialOperation} from '../../../host-node/installed-effect-plan.mjs';
import {fixture as nativeFixture, policy} from './kintone-update.fixture.mjs';
import type * as Common from '../../../../_build/js/debug/build/connectors_builtin_node/connectors_builtin_node.js';

type ProfileOptions = Parameters<ReturnType<typeof captureKintoneEffectConstruction>>[0];
type Plan = NonNullable<ReturnType<typeof installedDeclaredUpdatePlan>>;
type CompletePlan = Plan & Required<Pick<Plan, 'credentialOperations' | 'requestConstruction' | 'requestFinalization' | 'recoveryConstruction'>>;
type PhysicalExtent = (bytes: number, body: Buffer) => unknown;
type RecoveryExtent = (preview: string, members: {memberIndex: number; wire: string}[], operation: number) => unknown;

function originalPlan(plan: Plan | undefined): CompletePlan {
  assert.ok(plan?.credentialOperations && plan.requestConstruction && plan.requestFinalization &&
    plan.recoveryConstruction);
  return plan as CompletePlan;
}

function originalOperation(moon: object, plan: Plan, phase: string, slot?: string) {
  const selected = selectInstalledEffectCredentialOperation(moon, plan, phase, slot);
  assert.ok(selected);
  return selected;
}

function fixture() {
  const f = nativeFixture(), moon = f.moon;
  const profile = captureKintoneEffectConstruction({moon});
  const prepare = (options: ProfileOptions) => {
    const writer = Object.freeze({kind: 'update'});
    const site = Object.freeze({});
    bindInstalledDeclaredUpdatePlan(profile.recipeRuntime, writer, site, profile(options));
    return originalPlan(installedDeclaredUpdatePlan(writer, site, 64));
  };
  const options = {mapping: f.options.mapping, fields: Object.freeze(['Computed', 'Subject', 'Tags']),
    formResource: 'inquiries-form', bindingUnits: 1000, maxTargetBytes: '/k/guest/12/v1/records.json'.length,
    credentialSite: {construction: {scope: {connectorRegistration: 'kintone', resourceOrigin: f.options.origin},
      issuer: {keyId: 'component'}, limits: {maxSecretBytes: 256}}}, limits: Object.freeze({...policy}),
    inputLimits: {body: {maxBytes: 2048, maxNodes: 8000, maxDepth: 32},
      preview: {maxWireBytes: 65536, maxNodes: 8000, maxDepth: 32}}, maxRecoveryBytes: 65536};
  return {f, prepare, options};
}

test('kintone DELETE recipe binds all reads, finalization and the distinct DELETE child', () => {
  const {f, options} = fixture(), moon = f.moon as typeof Common;
  const mapping = checked(moon.clientProgramKintonePrepareDeleteMapping(f.options.declaration,
    'inquiries', 'required', moon.clientProgramKintoneDeclarationLimits(65536, 8000, 32, 4, 16)));
  const prepare = captureKintoneEffectConstruction({moon, kind: 'delete'});
  const plan = originalPlan(composeInstalledTargetMutationRecipe(prepare.recipeRuntime,
    prepare({...options, mapping})));
  assert.equal(plan.credentialOperations.length, 13);
  const write = originalOperation(moon, plan, 'write');
  assert.equal(plan.rowOperations[write.operationIndex]?.operation, 'kintone:records:delete');
  assert.equal(plan.rowOperations[plan.requestFinalization.operationIndex]?.operation, 'kintone:records:delete.finalize');
  for (const phase of ['capture', 'apply', 'resume']) {
    const target = originalOperation(moon, plan, phase + '-target', 'target');
    assert.equal(target.maxTargetBytes, options.maxTargetBytes);
    assert.equal(plan.rowOperations[target.operationIndex]?.operation, 'kintone:records:target-read');
    const extent = target.responseExtent as PhysicalExtent | undefined;
    assert.ok(extent);
    assert(Reflect.apply(extent, target, [31, Buffer.alloc(31)]));
    assert.throws(() => Reflect.apply(extent, target, [31, Buffer.alloc(30)]), {code: 'KintoneEffectRecipeUnavailable'});
  }
  const inputExtent = plan.recoveryConstruction.inputExtent as RecoveryExtent | undefined;
  assert.ok(inputExtent);
  assert(Reflect.apply(inputExtent, plan.recoveryConstruction, ['{}', [{memberIndex: 0, wire: '{"requests":[]}'}], 0]));
  for (const name of ['DeleteTargetRead', 'DeleteForm', 'DeleteTarget', 'DeleteResponse']) {
    assert((f.calls[`clientProgramKintone${name}ConstructionCapacity`] ?? 0) > 0);
  }
  assert.equal(f.calls.clientProgramKintoneUpdateProposalConstructionCapacity ?? 0, 0);
});

test('kintone recipe constructs thirteen distinct original physical slots in the existing Common owner', () => {
  const f = fixture(), plan = f.prepare(f.options);
  assert.equal(plan.credentialOperations.length, 13);
  assert.equal(plan.memberOperations.length, 5); assert.equal(plan.rowOperations.length, 12);
  const positions = new Set();
  for (const entry of plan.credentialOperations) {
    const location = (entry.perRow === false ? 'member:' : 'row:') + entry.operationIndex;
    assert(!positions.has(location)); positions.add(location);
  }
  for (const phase of ['capture', 'apply', 'resume']) {
    const describe = originalOperation(f.f.moon, plan, phase + '-describe', 'schema');
    assert.equal(describe.resource, 'inquiries-form'); assert.equal(describe.perRow, false);
    assert.equal(plan.memberOperations[describe.operationIndex]?.operation, 'kintone:form:read');
    for (const slot of ['schema-before', 'target', 'schema-after']) {
      const entry = originalOperation(f.f.moon, plan, phase + '-target', slot);
      assert.equal(entry.perRow, true);
      assert.equal(entry.resource, slot === 'target' ? undefined : 'inquiries-form');
      assert.equal(plan.rowOperations[entry.operationIndex]?.operation,
        slot === 'target' ? 'kintone:records:target-read' : 'kintone:form:read');
    }
  }
  const write = originalOperation(f.f.moon, plan, 'write', undefined);
  assert.equal(plan.rowOperations[write.operationIndex]?.operation, 'kintone:records:update');
  assert.equal(write.maxTargetBytes, '/k/guest/12/v1/records.json'.length);
  assert.notEqual(plan.requestConstruction.operationIndex, plan.requestFinalization.operationIndex);
  assert.equal((f.f.calls.clientProgramKintoneUpdateRecipeCapacities ?? 0) > 0, true);
});

test('kintone physical response extents keep same-slot actual byte and original bounds correspondence', () => {
  const f = fixture(), plan = f.prepare(f.options);
  for (const slot of ['schema-before', 'target', 'schema-after']) {
    const selected = originalOperation(f.f.moon, plan, 'apply-target', slot);
    const extent = selected.responseExtent as PhysicalExtent | undefined;
    assert.ok(extent);
    const responseExtent = extent.bind(selected);
    assert(responseExtent(0, Buffer.alloc(0)));
    assert(responseExtent(97, Buffer.alloc(97)));
    assert.throws(() => responseExtent(97, Buffer.alloc(96)), {code: 'KintoneEffectRecipeUnavailable'});
    assert.throws(() => responseExtent(-1, Buffer.alloc(0)), {code: 'KintoneEffectRecipeUnavailable'});
    assert.throws(() => responseExtent(policy.maxResponseBytes + 1, Buffer.alloc(0)),
      {code: 'KintoneEffectRecipeUnavailable'});
  }
});

test('kintone cold capture uses the original member wire without a new Target or a request submission', () => {
  const f = fixture(), plan = f.prepare(f.options);
  const extent = plan.recoveryConstruction.inputExtent as RecoveryExtent | undefined;
  assert.ok(extent);
  assert(extent('{"original":"preview"}', [{memberIndex: 0, wire: '{"requests":[]}'}], 0));
  assert(extent('{"original":"preview"}', [{memberIndex: 1, wire: 'x'.repeat(65536)}], 0));
  assert.throws(() => extent('x'.repeat(65537), [], 0), {code: 'KintoneEffectRecipeUnavailable'});
  assert.throws(() => extent('{}', [{memberIndex: 0, wire: 'x'.repeat(65537)}], 0),
    {code: 'KintoneEffectRecipeUnavailable'});
  assert.throws(() => extent('{}', [], -1), {code: 'KintoneEffectRecipeUnavailable'});
  assert.equal(f.f.calls.clientProgramKintonePrepareUpdateProposal ?? 0, 0);
  assert.equal(f.f.calls.clientProgramKintonePrepareUpdatePreview ?? 0, 0);
  assert.equal(f.f.calls.clientProgramKintoneRestoreUpdateExecution ?? 0, 0);
});

test('kintone recipe captures actual Common methods before later export-table replacement', () => {
  const f = fixture();
  for (const name of Object.keys(f.f.moon)) if (typeof f.f.moon[name] === 'function') {
    f.f.moon[name] = () => assert.fail('replaced export table');
  }
  assert.equal(f.prepare(f.options).credentialOperations.length, 13);
  assert.throws(() => f.prepare({...f.options, limits: {...policy, maxRequestBytes: 0}}),
    {code: 'KintoneEffectRecipeUnavailable'});
});
