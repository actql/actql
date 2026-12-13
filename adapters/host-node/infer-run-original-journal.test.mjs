// Shared original Infer codec and funded Request preparation. No Provider dispatch.
import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {openFundedClientPreparation, fundedModelMaterialFixture} from './funded-client-preparation.fixture.mjs';
import {admitInstalledModelProviderBinding, readInstalledModelExecution} from './installed-model.mjs';
import {originalModelRunWire} from './installed-model-originals.mjs';
import {providerBindingOriginals} from '../../scripts/fixtures/model-provider-binding-fixture.mjs';
import {canonical, identity, configuration, program, task} from '../../scripts/fixtures/first-m1-common-materials.mjs';

// A directly supervised selected build may use a separate output directory so
// unrelated retained runtimes are not overwritten. The receipt binds its exact
// Source and bytes; this test choice supplies no operational runtime authority.
const runtimeUrl = process.env.ACTQL_INFER_ORIGINAL_RUNTIME === undefined
  ? new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url)
  : pathToFileURL(process.env.ACTQL_INFER_ORIGINAL_RUNTIME);
const moon = await import(runtimeUrl.href);

const base = JSON.parse(readFileSync(new URL('../../spec/local-check-environment.json', import.meta.url)));
const profiles = Object.freeze([false, false, true, false, false, false, false]);
const bounds = Object.freeze({maxWireBytes: 1000000, maxNodes: 100000, maxDepth: 64});
const control = runtimeCore(moon).publicationControl;
const cid = value => `sha256:${value.repeat(64)}`;
const policyWire = '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}';

async function original(t, runId = 'saved-infer', authored = program, originalRequest) {
  const installation = configuration(base);
  const body = JSON.parse(installation.environmentWire);
  const environment = moon.clientProgramCheckEnvironment(installation.environmentWire,
    body.evidence_bundle_cid, ...profiles);
  assert.ok(environment);
  const funded = await openFundedClientPreparation({moon, environment});
  t.after(funded.close);
  const prepared = await funded.prepare({kind: 'program', input: authored, parameters: null});
  const inputs = funded.prepare.originalInputs(prepared);
  const {execution} = readInstalledModelExecution(moon, prepared, installation, undefined,
    fundedModelMaterialFixture(moon, prepared));
  const graph = checked(moon.clientProgramInstalledInferPlanGraph(prepared, 2, execution));
  const compiled = control.prepareCheckedClientCompiledRun(prepared, 'infer', {
    executionContextCid: cid('a'), hostPolicyCid: cid('b'), expiresAt: '2099-01-01T00:00:00.000Z',
    resultDataPolicy: {kind: 'data_policy', wire: policyWire, cid: identity(JSON.parse(policyWire))},
  }, graph);
  const definition = control.defineCheckedClientCompiledRun(compiled, {namespaceId: 'original', runId,
    createdAt: '2026-10-18T00:00:00.000Z', validUntil: '2099-01-01T00:00:00.000Z'});
  const request = originalRequest ?? moon.clientProgramRequestIdentity(prepared, cid('c'), 'original-request',
    moon.clientProgramSourceFreeInputIntentCid());
  assert.ok(request);
  const evidence = Object.freeze({prepared: compiled.preparedEvidence.wire,
    authorization: compiled.authorization.wire,
    modelOriginalRunWire: originalModelRunWire(compiled, definition)});
  const ticket = control.captureOriginalClientInferRun(compiled, prepared, definition, request,
    inputs.environment, inputs.parameters);
  const programCid = moon.clientRequestProgramCid(request);
  const materials = control.originalInferRunAdmissionEvidence(ticket, definition, request, evidence);
  return {environment, prepared, graph, compiled, definition, request, evidence, ticket, programCid, materials};
}

function restore(value, materials = value.materials, evidence = value.evidence) {
  return control.admitStoredClientInferRunOriginal(materials, value.definition,
    value.request, evidence, profiles, bounds);
}

test('original Infer codec restores one nominal preparation graph and same complete Run without current defaults', async t => {
  const value = await original(t);
  const {compiled, definition, evidence} = value;
  assert.deepEqual(control.captureCheckedClientRunObservation(compiled, definition),
    {prepared: evidence.prepared, authorization: evidence.authorization});
  assert.throws(() => control.captureCheckedClientRunObservation({...compiled}, definition),
    /Foreign Client compiled Run/u);
  assert.throws(() => control.captureCheckedClientRunObservation(compiled, {...definition}),
    /Foreign publication contract/u);
  const duplicate = control.admit('run_definition', definition.wire, bounds);
  assert.equal(duplicate.identity, definition.identity);
  assert.throws(() => control.captureCheckedClientRunObservation(compiled, duplicate),
    {code: 'MoonBitHostFailure'});
  const foreign = await original(t, 'foreign-infer-observation');
  assert.throws(() => control.captureCheckedClientRunObservation(compiled, foreign.definition),
    {code: 'MoonBitHostFailure'});
  const restored = restore(value);
  assert.notStrictEqual(restored.prepared, value.prepared);
  assert.equal(restored.runDefinition, value.definition);
  assert.equal(originalModelRunWire(restored.compiled, restored.runDefinition), value.evidence.modelOriginalRunWire);
  control.checkClientCompiledRunOwner(restored.compiled, restored.prepared);
  assert.throws(() => control.checkClientCompiledRunOwner(restored.compiled, value.prepared), /Foreign/u);
  assert.deepEqual(control.compiledInferSourceFreeResultPolicy(restored.compiled), value.materials.resultPolicyOriginal);
  const saved = JSON.parse(value.materials.materialsWire);
  const originalEnvironment = JSON.parse(saved.check_environment);
  assert.deepEqual(originalEnvironment.model_task_contracts[0].generation_config, task.generation_config);
  // The reader accepts saved originals only; no installation/default resolver
  // or Provider callback is an argument to this operation.
  assert.equal(moon.clientProgramDefinitionCid(restored.prepared), value.programCid);
});

test('original Infer material admission refuses copied, foreign-control and foreign-request tickets', async t => {
  const {ticket, definition, request, evidence, prepared} = await original(t);
  assert.throws(() => control.originalInferRunAdmissionEvidence({...ticket}, definition, request, evidence), /Foreign/u);
  const foreignControl = runtimeCore({...moon}).publicationControl;
  assert.throws(() => foreignControl.originalInferRunAdmissionEvidence(ticket, definition, request, evidence), /Foreign/u);
  const foreignRequest = moon.clientProgramRequestIdentity(prepared, cid('c'), 'another-original-request',
    moon.clientProgramSourceFreeInputIntentCid());
  assert.ok(foreignRequest);
  assert.throws(() => control.originalInferRunAdmissionEvidence(ticket, definition, foreignRequest, evidence), /Foreign/u);
});

test('saved Infer reader refuses altered original Task materials Run program and admission correspondence', async t => {
  const value = await original(t);
  for (const field of ['materialsWire', 'resultPolicyOriginal']) {
    const changed = structuredClone(value.materials);
    if (field === 'materialsWire') {
      const body = JSON.parse(changed.materialsWire);
      body.infer_execution_contract_cid = cid('f');
      changed.materialsWire = canonical(body);
    } else changed.resultPolicyOriginal.cid = cid('f');
    assert.throws(() => restore(value, changed));
  }
  const changedProgram = structuredClone(program);
  changedProgram.stages[0].steps[0].values.rows[0].text = 'another checked input';
  const foreign = await original(t, 'foreign-program', changedProgram);
  assert.throws(() => control.admitStoredClientInferRunOriginal(value.materials, value.definition,
    foreign.request, value.evidence, profiles, bounds), /Foreign/u);
  assert.throws(() => restore(value, value.materials, {...value.evidence, authorization: '{}'}), /Foreign/u);
  const different = await original(t, 'different-run');
  assert.throws(() => control.admitStoredClientInferRunOriginal(value.materials, different.definition,
    value.request, value.evidence, profiles, bounds));
});

test('Infer projection refuses a different preparation Environment or supplied Parameter Values', async t => {
  const value = await original(t);
  const foreign = await original(t);
  assert.throws(() => control.captureOriginalClientInferRun(value.compiled, foreign.prepared,
    value.definition, value.request, value.environment, undefined), /Foreign/u);
  const other = moon.clientProgramCheckEnvironment(canonical(base), base.evidence_bundle_cid, ...profiles);
  assert.ok(other);
  assert.throws(() => control.captureOriginalClientInferRun(value.compiled, value.prepared,
    value.definition, value.request, other, undefined));
  assert.throws(() => control.captureOriginalClientInferRun(value.compiled, value.prepared,
    value.definition, value.request, value.environment, '{"unexpected":1}'));
});
