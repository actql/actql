// Actual Common codec, funded Request preparation and SQLite custody. This
// fixture exercises saved materials without Provider dispatch.
import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync, mkdtempSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {spawnSync} from 'node:child_process';
import {pathToFileURL} from 'node:url';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {openFundedClientPreparation, fundedModelMaterialFixture} from './funded-client-preparation.fixture.mjs';
import {admitInstalledModelProviderBinding, readInstalledModelExecution} from './installed-model.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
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

async function journalFixture(t, value, limits) {
  value ??= await original(t);
  const path = mkdtempSync(join(tmpdir(), 'actql-original-infer-journal-'));
  t.diagnostic(`Fresh original journal custody retained at ${path}`);
  let journal = openClientRequestJournal(path, limits);
  t.after(() => journal.close());
  const options = {namespaceId: 'original', runDefinition: value.definition,
    runAdmissionEvidence: value.evidence, lookupExpiresAt: '2099-01-01T00:00:00.000Z'};
  const ref = {namespaceId: 'original', authorityScopeCid: cid('c'), runDefinitionCid: value.definition.identity};
  return {path, value, options, get journal() {return journal;},
    accept: (ticket = value.ticket) => journal.acceptDefinition(value.request,
      {...options, originalInferRun: ticket}, moon, control),
    lookup: () => journal.lookupRunDefinition(ref, moon, control),
    reopen() {journal.close(); journal = openClientRequestJournal(path, limits);}};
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

test('first Infer journal admission refuses copied or other-control tickets and raw evidence', async t => {
  const f = await journalFixture(t);
  assert.throws(() => f.accept({...f.value.ticket}), {code: 'InvalidClientInferRunOriginal'});
  const foreign = runtimeCore({...moon}).publicationControl;
  assert.throws(() => foreign.originalInferRunAdmissionEvidence(f.value.ticket,
    f.value.definition, f.value.request, f.value.evidence), /Foreign/u);
  assert.throws(() => f.journal.acceptDefinition(f.value.request, {...f.options,
    runAdmissionEvidence: {...f.value.evidence, inferRunOriginal: f.value.materials}}, moon, control),
  {code: 'InvalidClientInferRunOriginal'});
  assert.equal(f.lookup(), undefined);
  // The legacy metadata-only API has no evidence argument: an excess caller
  // property is ignored, not promoted to an original or physical start.
  const g = await journalFixture(t);
  const bare = g.journal.accept(g.value.request, {...g.options,
    runDefinitionCid: g.value.definition.identity,
    runAdmissionEvidence: {...g.value.evidence, inferRunOriginal: g.value.materials}}, moon);
  assert.equal(bare.runAdmissionEvidence, undefined);
  const database = new DatabaseSync(join(g.path, 'client-requests.sqlite3'), {readOnly: true});
  try {
    assert.equal(database.prepare('SELECT run_admission_evidence_json AS evidence FROM client_requests').get().evidence, null);
  } finally {database.close();}
});

test('saved Infer originals and Result policy commit with the same Run and reopen as immutable DATA only', async t => {
  const f = await journalFixture(t);
  const accepted = f.accept();
  assert.deepEqual(accepted.runAdmissionEvidence.inferRunOriginal, f.value.materials);
  f.reopen();
  const saved = f.lookup();
  assert.equal(saved.ref.runDefinitionCid, f.value.definition.identity);
  assert.equal(saved.revision, 0);
  assert.equal(saved.physicalStartReserved, false);
  assert.ok(Object.isFrozen(saved.runAdmissionEvidence.inferRunOriginal));
  assert.ok(Object.isFrozen(saved.runAdmissionEvidence.inferRunOriginal.resultPolicyOriginal));
  const restored = restore(f.value, saved.runAdmissionEvidence.inferRunOriginal, saved.runAdmissionEvidence);
  assert.equal(originalModelRunWire(restored.compiled, restored.runDefinition), f.value.evidence.modelOriginalRunWire);
  assert.equal(f.accept().inserted, false);
});

test('original Infer ticket refuses another original request even for identical Program and Parameters', async t => {
  const f = await journalFixture(t);
  const foreign = moon.clientProgramRequestIdentity(f.value.prepared, cid('c'), 'another-original-request',
    moon.clientProgramSourceFreeInputIntentCid());
  assert.ok(foreign);
  assert.throws(() => f.journal.acceptDefinition(foreign, {...f.options,
    originalInferRun: f.value.ticket}, moon, control), {code: 'InvalidClientInferRunOriginal'});
  assert.equal(f.lookup(), undefined);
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

test('legacy Infer material absence is not backfilled and changed originals do not replace a saved Run', async t => {
  const f = await journalFixture(t);
  f.journal.acceptDefinition(f.value.request, f.options, moon, control);
  assert.throws(() => f.accept(), {code: 'ClientRequestInferEvidenceMissing'});
  f.reopen();
  assert.equal(f.lookup().runAdmissionEvidence.inferRunOriginal, undefined);
  const g = await journalFixture(t);
  g.accept();
  const different = await original(t, 'different-original', program, g.value.request);
  assert.throws(() => g.journal.acceptDefinition(g.value.request, {...g.options,
    runDefinition: different.definition, runAdmissionEvidence: different.evidence,
    originalInferRun: different.ticket}, moon, control), {code: 'ClientRequestInferEvidenceMismatch'});
  assert.deepEqual(g.lookup().runAdmissionEvidence.inferRunOriginal, g.value.materials);
});

test('Infer original copies use the existing aggregate evidence bound before durable acceptance', async t => {
  const f = await journalFixture(t, undefined, {maxRunDefinitionWireBytes: 1024});
  assert.throws(() => f.accept(), {code: 'InvalidClientRunAdmissionEvidence'});
  assert.equal(f.lookup(), undefined);
});

test('Model Plan bindings follow the original Run acceptance and cold Journal read', async t => {
  const f = await journalFixture(t);
  const binding = admitInstalledModelProviderBinding(moon, task.connector_id,
    {bindingOriginals: providerBindingOriginals(task.connector_id)});
  const matches = Object.freeze({runDefinitionCid: f.value.definition.identity,
    compiledPlanCid: f.value.compiled.compiledPlan.identity,
    bindings: Object.freeze([Object.freeze({task: 0, stage: 0, step: 2,
      taskCid: identity(task), providerBindingCid: binding.identity})])});
  const accept = modelPlanBindings => f.journal.acceptDefinition(f.value.request,
    {...f.options, runAdmissionEvidence: {...f.value.evidence, modelPlanBindings},
      originalInferRun: f.value.ticket}, moon, control);
  for (const invalid of [{...matches, compiledPlanCid: cid('e')},
    {...matches, runDefinitionCid: cid('e')},
    {...matches, bindings: [matches.bindings[0], matches.bindings[0]]}]) {
    assert.throws(() => accept(invalid), {code: 'InvalidClientInferRunOriginal'});
    assert.equal(f.lookup(), undefined);
  }
  accept(matches);
  f.reopen();
  const retained = f.lookup();
  assert.deepEqual(retained.runAdmissionEvidence.modelPlanBindings, matches);
  assert(Object.isFrozen(retained.runAdmissionEvidence.modelPlanBindings.bindings[0]));
  assert.equal(retained.physicalStartReserved, false);
});

test('Infer material and Run roll back together when original journal custody COMMIT fails', async t => {
  const f = await journalFixture(t);
  const database = new DatabaseSync(join(f.path, 'client-requests.sqlite3'));
  t.after(() => database.close());
  database.exec(`CREATE TRIGGER reject_infer_custody BEFORE UPDATE ON client_submission_custody
    BEGIN SELECT RAISE(ABORT, 'OriginalInferCustodyFailure'); END`);
  assert.throws(() => f.accept(), {code: 'ClientRequestAcceptanceUnknown'});
  assert.equal(database.prepare('SELECT COUNT(*) AS n FROM client_requests').get().n, 0);
  assert.equal(database.prepare('SELECT issued_count AS n FROM client_submission_custody').get().n, 0);
  // The failed attempt stays failed. No retry or replacement claim is issued.
});

test('another process reads the same Journal original pair after an acceptance reply is discarded', async t => {
  const f = await journalFixture(t);
  f.accept();
  f.journal.close();
  const module = relative => new URL(relative, import.meta.url).href;
  const code = `import assert from 'node:assert/strict';
    import * as moon from ${JSON.stringify(runtimeUrl.href)};
    import {runtimeCore} from ${JSON.stringify(module('../host-common/runtime-core.mjs'))};
    import {openClientRequestJournal} from ${JSON.stringify(module('./client-request-journal.mjs'))};
    import {originalModelRunWire} from ${JSON.stringify(module('./installed-model-originals.mjs'))};
    const control=runtimeCore(moon).publicationControl;
    const journal=openClientRequestJournal(process.argv[1]);
    try {
      const ref=JSON.parse(process.argv[2]);
      const saved=journal.lookupOwnedDefinition({namespaceId:ref.namespaceId,
        authorityScopeCid:ref.authorityScopeCid,requestId:'original-request'},moon,control);
      assert.equal(saved.ref.runDefinitionCid,ref.runDefinitionCid);
      assert.equal(saved.physicalStartReserved,false);
      const restored=control.admitStoredClientInferRunOriginal(saved.runAdmissionEvidence.inferRunOriginal,
        saved.runDefinition,saved.requestIdentity,saved.runAdmissionEvidence,
        ${JSON.stringify(profiles)},${JSON.stringify(bounds)});
      assert.equal(originalModelRunWire(restored.compiled,restored.runDefinition),
        saved.runAdmissionEvidence.modelOriginalRunWire);
      control.checkClientCompiledRunOwner(restored.compiled,restored.prepared);
      assert.equal(saved.revision,0);
    } finally {journal.close();}`;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', code, f.path,
    JSON.stringify({namespaceId: 'original', authorityScopeCid: cid('c'),
      runDefinitionCid: f.value.definition.identity})],
  {encoding: 'utf8', timeout: 30000, maxBuffer: 65536});
  assert.equal(result.error, undefined);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, '');
  f.reopen();
  assert.equal(f.lookup().ref.runDefinitionCid, f.value.definition.identity);
  assert.equal(f.lookup().physicalStartReserved, false);
});
