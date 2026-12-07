import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {installRemoteCheckpoints} from './fixtures/checkpoint-evidence.fixture.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';

// Independent existing admission inputs and resource tuple, not generated
// expected output. The synthetic other Origin fields are intentionally not
// authenticated by this data/custody-only connection.
const source = readFileSync(new URL('../../src/client_infer_host/fixture.generated_wbtest.mbt', import.meta.url), 'utf8');
const input = name => source.match(new RegExp(`let ${name} : String =\\n\\s+#\\|([^\\n]+)`, 'u'))[1];
const resource = JSON.parse(readFileSync(new URL('../../scripts/fixtures/model-original-resource-state-0.1.json', import.meta.url), 'utf8'));
const cid = n => `sha256:${n.repeat(64)}`;
const digest = value => `sha256:${createHash('sha256').update(value).digest('hex')}`;
const identity = value => digest(canonicalText(value));
const limits = {maxWireBytes: 8192, maxNodes: 512, maxDepth: 64};
const keys = generateKeyPairSync('ed25519');
const pem = key => key.export({type: key.type === 'private' ? 'pkcs8' : 'spki', format: 'pem'});
const preparedOriginals = new WeakMap();
const checkedOriginals = new WeakMap();

function original(control, runId = 'original') {
  const environment = moon.clientProgramCheckEnvironment(input('infer_fixture_environment'),
    input('infer_fixture_environment_cid'), false, false, true, false, false, false, false);
  const prepared = moon.clientProgramPreparationReady(moon.clientProgramPrepareEffectFreeWithParameters(
    input('infer_fixture_program'), 'json', environment, undefined));
  assert.ok(prepared);
  const task = JSON.parse(input('infer_fixture_environment')).model_task_contracts[0];
  const step = moon.clientProgramSelectedInferStep(prepared);
  const executionBody = {version: 'actql-model-execution-contract/0.1', model_task_contract_cid: task.contract_cid,
    retry_classification_contract_cid: cid('a'), backoff_contract_cid: cid('a'),
    max_attempts_per_slot: 2, max_total_attempts: 4, max_total_cost_units: 0,
    max_total_duration_ms: 1000, max_total_wire_bytes: 133072, max_total_token_reservation: 128,
    media_input_contracts: {}, default_publication: 'outcomes'};
  const executionCid = identity(executionBody);
  const execution = checked(moon.clientProgramReadInferModelExecution(prepared, step,
    canonicalText({...executionBody, self_cid: executionCid}), executionCid));
  const graph = checked(moon.clientProgramInferPlanGraph(prepared, step, execution, cid('b'), cid('c')));
  const data = {version: 'actql-effective-data-policy/0.1', classification: 'unknown',
    source_data_policy_cids: [], source_response_policy_cids: [], unknown_provenance: true};
  const compiled = control.prepareCheckedClientCompiledRun(prepared, 'infer',
    {executionContextCid: cid('d'), hostPolicyCid: cid('d'), expiresAt: '2099-01-01T00:00:00.000Z',
      resultDataPolicy: {kind: 'data_policy', cid: identity(data), wire: canonicalText(data)}}, graph);
  const definition = control.defineCheckedClientCompiledRun(compiled,
    {namespaceId: 'scope', runId, createdAt: '2026-10-02T00:00:00.000Z', validUntil: '2099-01-01T00:00:00.000Z'});
  preparedOriginals.set(definition, compiled.preparedEvidence.identity);
  checkedOriginals.set(definition, {compiled, graph});
  return definition;
}

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'actql-original-state-checkpoints-'));
  const control = runtimeCore(moon).publicationControl;
  const opened = new Set();
  const open = async () => {
    const port = await installRemoteCheckpoints({root, namespaceId: 'scope',
      authorityScopeCid: cid('3'), ownerPrincipal: 'owner', siteKey: 'local',
      realizationKey: 'source-free-values', environmentCid: cid('4'), contractControl: control,
      authorization: {resumeAfterAnswer: false, accountConfiguration: canonicalText({
        version: 'actql-execution-account-config/0.1', account_id: 'local', entries: []}),
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: 'reviewer', publicKey: pem(keys.publicKey)}],
      hostKey: {keyId: 'host', privateKey: pem(keys.privateKey)}}});
    opened.add(port);
    return port;
  };
  const close = async port => { await port.close(); opened.delete(port); };
  t.after(async () => { for (const port of opened) await close(port); await rm(root, {recursive: true, force: true}); });
  return {root, control, open, close, definition: original(control)};
}

function wireFor(definition, binding, changes = {}) {
  return canonicalText({...resource, ...changes, origin: {...resource.origin,
    run_id: 'original', run_definition_cid: definition.identity, storage_binding_cid: binding.identity,
    ...changes.origin}});
}

async function savedObservationFixture(t) {
  const f = await fixture(t), port = await f.open();
  const binding = await port.observeModelOriginalStorageBinding();
  const prepared = preparedOriginals.get(f.definition);
  const identity = {runId: 'original', runDefinitionCid: f.definition.identity,
    preparedInvocationCid: prepared, scopeCid: cid('8'), inputArtifactCid: cid('7'),
    providerBindingCid: cid('6'), taskIndex: 0, strategyRevision: 0};
  const save = async runVersion => {
    const state = structuredClone(resource.resource_state); state[7][6] = 'parked';
    const cut = {scope_cid: identity.scopeCid, input_artifact_cid: identity.inputArtifactCid,
      fixed_input_receipt_cid: cid('5'), run_version: runVersion, continuation: null, slots: []};
    const bodyWire = wireFor(f.definition, binding, {resource_state: state,
      resource_state_cid: digest(canonicalText(state)), resource_phase: 'parked', cut,
      origin: {prepared_invocation_cid: prepared}});
    const receipt = await port.retainOriginalModelState({runDefinition: f.definition,
      storageBinding: binding, bodyWire});
    const args = {runDefinition: f.definition, storageBinding: binding, receipt, identity};
    const observation = await port.confirmOriginalModelStateSaved(args);
    return {observation, bodyWire, args};
  };
  return {...f, port, binding, save};
}

test('original saved observation retirement cuts nominal facts without deleting saved bytes', async t => {
  const f = await savedObservationFixture(t), saved = await f.save(1);
  const facts = f.port.originalModelStateSavedFacts(saved.observation);
  assert.equal(facts.documentWire, saved.bodyWire);
  assert.strictEqual(await f.port.confirmOriginalModelStateSaved(saved.args), saved.observation);
  assert.equal(f.port.retireOriginalModelStateSavedObservation(saved.observation), undefined);
  assert.equal(f.port.retireOriginalModelStateSavedObservation(saved.observation), undefined);
  for (const read of ['originalModelStateSavedFacts', 'originalModelStateSavedObservationCurrent']) {
    assert.throws(() => f.port[read](saved.observation), {code: 'OriginalModelStateSavedObservationRetired'});
  }
  // Actual encrypted custody is independent of retiring this in-memory view.
  assert.equal((await f.port.readOriginalModelState(saved.args)).wire, saved.bodyWire);
  const fresh = await f.port.confirmOriginalModelStateSaved(saved.args);
  assert.notStrictEqual(fresh, saved.observation);
  assert.deepEqual(f.port.originalModelStateSavedFacts(fresh), facts);
  assert.strictEqual(await f.port.confirmOriginalModelStateSaved(saved.args), fresh);
  assert.throws(() => f.port.originalModelStateSavedFacts(saved.observation),
    {code: 'OriginalModelStateSavedObservationRetired'});
  f.port.retireOriginalModelStateSavedObservation(fresh);
});

test('original saved observation retirement refuses foreign handles and preserves another holding', async t => {
  const f = await savedObservationFixture(t), first = await f.save(1), second = await f.save(2);
  const other = await f.open();
  assert.notStrictEqual(first.observation, second.observation);
  for (const foreign of [undefined, true, first.args.receipt.cid, {...first.observation},
    f.port.originalModelStateSavedFacts(first.observation)]) {
    assert.throws(() => f.port.retireOriginalModelStateSavedObservation(foreign),
      {code: 'ForeignOriginalModelStateSavedObservation'});
  }
  assert.throws(() => other.retireOriginalModelStateSavedObservation(first.observation),
    {code: 'ForeignOriginalModelStateSavedObservation'});
  f.port.retireOriginalModelStateSavedObservation(first.observation);
  assert.strictEqual(f.port.originalModelStateSavedObservationCurrent(second.observation), second.observation);
  assert.strictEqual(await f.port.confirmOriginalModelStateSaved(second.args), second.observation);
  // Repeating old retirement cannot erase a later observation for that CID.
  const freshFirst = await f.port.confirmOriginalModelStateSaved(first.args);
  f.port.retireOriginalModelStateSavedObservation(first.observation);
  assert.strictEqual(f.port.originalModelStateSavedObservationCurrent(freshFirst), freshFirst);
  assert.equal(f.port.originalModelStateSavedFacts(second.observation).cut.run_version, 2);
  f.port.retireOriginalModelStateSavedObservation(second.observation);
  f.port.retireOriginalModelStateSavedObservation(freshFirst);
});

test('original saved observation retirement remains cleanup-only after stop and close', async t => {
  const f = await savedObservationFixture(t), saved = await f.save(1);
  await f.port.stop();
  assert.throws(() => f.port.originalModelStateSavedFacts(saved.observation),
    {code: 'OriginalModelStateHostStopped'});
  assert.equal(f.port.retireOriginalModelStateSavedObservation(saved.observation), undefined);
  await f.close(f.port);
  assert.equal(f.port.retireOriginalModelStateSavedObservation(saved.observation), undefined);
  const reopened = await f.open(), binding = await reopened.observeModelOriginalStorageBinding();
  assert.notStrictEqual(binding, f.binding);
  assert.throws(() => reopened.retireOriginalModelStateSavedObservation(saved.observation),
    {code: 'ForeignOriginalModelStateSavedObservation'});
  const args = {...saved.args, storageBinding: binding};
  const fresh = await reopened.confirmOriginalModelStateSaved(args);
  assert.equal(reopened.originalModelStateSavedFacts(fresh).documentWire, saved.bodyWire);
  reopened.retireOriginalModelStateSavedObservation(fresh);
});

test('original origin bridge uses compiled and Store evidence token domains and refuses missing layout', async t => {
  const f = await fixture(t), port = await f.open();
  const {compiled, graph} = checkedOriginals.get(f.definition);
  const binding = await port.observeModelOriginalStorageBinding();
  const storage = await port.modelOriginalStorageBindingEvidence(binding);
  const scope = f.control.beginCheckedClientInferOriginalReadScope(compiled, f.definition, graph,
    {bootstrapRetainedBytes: 3n, bootstrapExecutionBytes: 2n,
      maxReservations: 4, maxHoldings: 2, maxDelegations: 0});
  const selected = {layout: undefined, installation: {}, runtimeArtifactCid: cid('d'),
    layoutArtifactCid: cid('e'), probability: undefined};
  const get = (c, d, s) =>
    f.control.checkedClientInferOriginalResourceOriginField(c, d, graph, scope,
      selected, s, 'run_id');
  // The actual Common issuer, not a JS fallback, refuses an uninstalled layout.
  assert.throws(() => get(compiled, f.definition, storage), error => error.code === 'MoonBitHostFailure');
  for (const foreign of [undefined, f.definition, {...compiled}]) {
    assert.throws(() => get(foreign, f.definition, storage), TypeError);
  }
  assert.throws(() => get(compiled, {...f.definition}, storage), TypeError);
  assert.throws(() => get(compiled, f.definition, {...storage}), TypeError);
  assert.equal(f.control.finishCheckedClientInferOriginalReadScope(compiled,
    f.definition, graph, scope, true), true);
  assert.equal('consume' in scope || 'send' in storage, false);
});

test('original state saved observation verifies same actual Store and refuses copied foreign restart authority', async t => {
  const f = await fixture(t), port = await f.open();
  const binding = await port.observeModelOriginalStorageBinding();
  const state = structuredClone(resource.resource_state); state[7][6] = 'parked';
  const prepared = preparedOriginals.get(f.definition);
  const identity = {runId: 'original', runDefinitionCid: f.definition.identity,
    preparedInvocationCid: prepared, scopeCid: cid('8'), inputArtifactCid: cid('7'),
    providerBindingCid: cid('6'), taskIndex: 0, strategyRevision: 0};
  const cut = {scope_cid: identity.scopeCid, input_artifact_cid: identity.inputArtifactCid,
    fixed_input_receipt_cid: cid('5'), run_version: 1, continuation: null, slots: []};
  const bodyWire = wireFor(f.definition, binding, {resource_state: state,
    resource_state_cid: digest(canonicalText(state)), resource_phase: 'parked', cut,
    origin: {prepared_invocation_cid: prepared}});
  const receipt = await port.retainOriginalModelState({runDefinition: f.definition, storageBinding: binding, bodyWire});
  const args = {runDefinition: f.definition, storageBinding: binding, receipt, identity};
  const observation = await port.confirmOriginalModelStateSaved(args);
  const facts = port.originalModelStateSavedFacts(observation);
  assert.equal(facts.documentWire, bodyWire); assert.equal(facts.documentCid, receipt.cid);
  assert.equal(facts.storageBindingCid, binding.identity); assert.equal(facts.phase, 'parked');
  assert.deepEqual(facts.cut, cut); assert.ok(Object.isFrozen(facts.cut.slots));
  assert.strictEqual(await port.confirmOriginalModelStateSaved(args), observation);
  assert.strictEqual(port.originalModelStateSavedObservationCurrent(observation), observation);
  assert.throws(() => port.originalModelStateSavedFacts({...observation}), {code: 'ForeignOriginalModelStateSavedObservation'});
  const other = await f.open();
  assert.throws(() => other.originalModelStateSavedFacts(observation), {code: 'ForeignOriginalModelStateSavedObservation'});
  await f.close(port);
  assert.throws(() => port.originalModelStateSavedObservationCurrent(observation), {code: 'OriginalModelStateHostStopped'});
  const fresh = await other.observeModelOriginalStorageBinding();
  const reopened = await other.confirmOriginalModelStateSaved({...args, storageBinding: fresh});
  assert.notStrictEqual(reopened, observation);
  assert.equal(other.originalModelStateSavedFacts(reopened).documentCid, receipt.cid);
});

test('original state Checkpoint facade saves exact Common document separately from Model input', async t => {
  const f = await fixture(t), port = await f.open();
  const binding = await port.observeModelOriginalStorageBinding();
  const wire = wireFor(f.definition, binding);
  const inputReceipt = await port.retainModelInput({runId: 'original', runDefinitionCid: f.definition.identity, bodyWire: '{"input":7}'});
  const receipt = await port.retainOriginalModelState({runDefinition: f.definition, storageBinding: binding, bodyWire: wire});
  assert.equal(receipt.cid, digest(wire));
  assert.equal(receipt.storageBindingCid, binding.identity);
  const document = await port.readOriginalModelState({runDefinition: f.definition, storageBinding: binding, receipt});
  assert.equal(document.wire, wire);
  assert.equal(f.control.modelOriginalResourceOriginField(document, 'run_id'), 'original');
  assert.equal((await port.readModelInput(inputReceipt)).toString(), '{"input":7}');
  assert.equal('restore' in document || 'send' in document || 'ledger' in document, false);
  const ledger = JSON.parse(await readFile(join(f.root, 'checkpoints', 'attempts', 'model-original.json'), 'utf8'));
  assert.deepEqual(ledger.holdings.map(item => item.name), ['captured_input', 'original_model_state']);
});

test('original state refuses foreign nominal contracts handles and every local binding change', async t => {
  const f = await fixture(t), port = await f.open(), other = await f.open();
  const binding = await port.observeModelOriginalStorageBinding(), foreign = await other.observeModelOriginalStorageBinding();
  const wire = wireFor(f.definition, binding);
  for (const handle of [undefined, binding.identity, {...binding}, foreign]) {
    await assert.rejects(port.retainOriginalModelState({runDefinition: f.definition, storageBinding: handle, bodyWire: wire}),
      {code: 'ForeignOriginalModelStorageBinding'});
  }
  for (const definition of [undefined, f.definition.identity, {...f.definition}, original(runtimeCore({...moon}).publicationControl)]) {
    await assert.rejects(port.retainOriginalModelState({runDefinition: definition, storageBinding: binding, bodyWire: wire}), TypeError);
  }
  for (const origin of [{run_id: 'other'}, {run_definition_cid: cid('5')}, {storage_binding_cid: cid('6')}]) {
    await assert.rejects(port.retainOriginalModelState({runDefinition: f.definition, storageBinding: binding,
      bodyWire: wireFor(f.definition, binding, {origin})}), {code: 'OriginalModelStateBindingMismatch'});
  }
  await assert.rejects(port.retainOriginalModelState({runDefinition: f.definition, storageBinding: binding,
    bodyWire: wireFor(f.definition, binding, {resource_state_cid: cid('7')})}));
  const otherRun = original(f.control, 'other');
  await assert.rejects(port.retainOriginalModelState({runDefinition: otherRun, storageBinding: binding, bodyWire: wire}),
    {code: 'OriginalModelStateBindingMismatch'});
  const admitted = f.control.readModelOriginalResourceDocument(wire, limits);
  assert.throws(() => f.control.modelOriginalResourceOriginField({...admitted}, 'run_id'), TypeError);
});

test('original state saved-response loss retries the same holding and restart requires fresh custody', async t => {
  const f = await fixture(t);
  let port = await f.open();
  const binding = await port.observeModelOriginalStorageBinding(), wire = wireFor(f.definition, binding);
  const args = {runDefinition: f.definition, storageBinding: binding, bodyWire: wire};
  // The caller loses the successful return, not a simulated durable commit.
  await assert.rejects((async () => { await port.retainOriginalModelState(args); throw new Error('LostSaveResponse'); })(), /LostSaveResponse/u);
  const receipt = await port.retainOriginalModelState(args);
  await f.close(port);
  await assert.rejects(port.readOriginalModelState({runDefinition: f.definition, storageBinding: binding, receipt}),
    {code: 'OriginalModelStateHostStopped'});
  port = await f.open();
  await assert.rejects(port.readOriginalModelState({runDefinition: f.definition, storageBinding: binding, receipt}),
    {code: 'ForeignOriginalModelStorageBinding'});
  const fresh = await port.observeModelOriginalStorageBinding();
  assert.equal(fresh.identity, binding.identity);
  assert.notEqual(fresh, binding);
  assert.equal((await port.readOriginalModelState({runDefinition: f.definition, storageBinding: fresh, receipt})).wire, wire);
  const ledger = JSON.parse(await readFile(join(f.root, 'checkpoints', 'attempts', 'model-original.json'), 'utf8'));
  assert.equal(ledger.holdings.length, 1, 'the retry retains the original cell');
  await assert.rejects(port.readOriginalModelState({runDefinition: original(f.control, 'other'),
    storageBinding: fresh, receipt}), {code: 'InvalidOriginalModelStateCustody'});
  for (const change of [{cid: cid('1')}, {ownerId: 'model-other'}, {runId: 'other'},
    {runDefinitionCid: cid('2')}, {storageBindingCid: cid('3')}]) {
    await assert.rejects(port.readOriginalModelState({runDefinition: f.definition, storageBinding: fresh, receipt: {...receipt, ...change}}));
  }
});
