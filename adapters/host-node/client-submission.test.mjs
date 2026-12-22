import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {connectInProcess} from '../../packages/sdk/host-port.mjs';
const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url));
import {boundedPrimarySql} from './client-request-journal-sql.mjs';
import {createNodeInProcessClientHost} from './in-process-client.mjs';
import {validCheckOutcome} from '../../packages/client-wire/index.mjs';
import {installNodeClientCheck} from './client-check.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {prepareOrdinarySourceManagedInstallation} from './ordinary-source-managed.mjs';

const valuesWire = JSON.parse(await readFile(new URL(
  '../../packages/sdk/fixtures/values.environment.json', import.meta.url), 'utf8'));
const valuesEnvironment = moon.clientProgramCheckEnvironment(canonicalText(valuesWire),
  valuesWire.evidence_bundle_cid, false, false, true, false, false, false, false);
assert.ok(valuesEnvironment);

const principalId = 'submission-principal';

async function lookupClient(t, f, observe = value => f.service.lookupSubmission(value), ingress = {}) {
  const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
    durability: 'durable', scopeRef: 'submission-test', capabilities: [],
    submissionEpoch: f.ref.epoch, limits: {maxReadWireBytes: 4096,
      maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
      maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10,
      maxBatchRetainedValueBytes: 2048}};
  const client = await connectInProcess({mode: 'local', owner: 'local'},
    createNodeInProcessClientHost({authenticate: () => principalId,
      authorizeConnection: () => true, negotiate: () => profile,
      lookupSubmission: observe, maxRowBytes: 65536, ...ingress}));
  t.after(() => client.close());
  return client;
}







test('selected Journal metadata envelope derives durable/inspection policy and SQL operands share one total', async () => {
  const {default: recipe} = await import('./host-journal-service-recipe.cjs');
  const selected = recipe.declareHostJournalServiceRecipe(Object.freeze({}));
  assert.equal(selected.numericalBackingClaim, false);
  const limits = selected.journal;
  assert.equal(limits.primaryExecutionLimits.maxParameterBytes,
    Math.min(limits.maxDatabaseBytes, limits.maxInspectionBytes));
  assert.equal(limits.maxRunDefinitionWireBytes, limits.primaryExecutionLimits.maxParameterBytes);
  const database = new DatabaseSync(':memory:');
  const sql = boundedPrimarySql(database,
    {maxPreparedStatements: 1, maxSqlBytes: 64, maxTotalSqlBytes: 64},
    {maxParameters: 4, maxParameterBytes: 16, maxResultRows: 1});
  try {
    const statement = sql.database.prepare('SELECT ? AS left_value, ? AS right_value');
    assert.equal(statement.get('12345678', '12345678').right_value, '12345678');
    assert.throws(() => statement.get('12345678', '123456789'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(statement.get('猫'.repeat(5), 'x').right_value, 'x');
    assert.throws(() => statement.get('猫'.repeat(5), 'xx'), {code: 'ClientRequestJournalSqlUnavailable'});
  } finally {
    database.close();
    sql.retireClosedNativeAliases();
  }
});

test('original Request compiled Check observation uses actual parent preparation report and retirement', async () => {
  const publication = {environmentCid: moon.clientProgramCheckingEnvironmentCid(valuesEnvironment), aliases: []};
  const preparedEnvironment = moon.clientProgramPreparePublicSourceEnvironment(valuesEnvironment, JSON.stringify(publication));
  assert.ok(preparedEnvironment);
  const registry = await readFile(new URL('../../spec/dependencies/aoa-pipeline-registry.json', import.meta.url), 'utf8');
  const contracts = JSON.parse(await readFile(new URL('../../spec/contracts/actql-aoa.json', import.meta.url), 'utf8'));
  const {checked} = await import('../host-common/runtime-result.mjs');
  const admission = checked(moon.clientPrepareInstalledSequenceContracts(registry,
    JSON.stringify(contracts.execution_contracts['REL.values']), undefined, undefined));
  const context = Object.freeze({runtime: moon, environment: valuesEnvironment,
    preparedEnvironment, retainedRelationOutput: false});
  const originals = {installation: {sequenceContractOriginal: {moon, admission}}};
  const view = await prepareOrdinarySourceManagedInstallation(originals, {
    validator(actual) {assert.strictEqual(actual, originals);},
    preparationContext(actual) {assert.strictEqual(actual, originals); return context;},
  }, false);
  const checker = installNodeClientCheck({moon, environment: valuesEnvironment, publication});
  // Independent invalid operator argument, checked by the real original Core.
  const program = {version: 'actql/0.1', id: 'original-observation', stages: [{id: 's', inputs: {},
    steps: [{values: {schema: {id: {type: 'number', nullable: false}}, rows: []}, as: 'v'},
      {take: -1, as: 'bad'}], results: {rows: {from: 'bad', fields: ['id']}}}],
    results: {rows: {from: {stage: 's', result: 'rows'}}}};
  const originalConnection = Object.freeze({mode: 'local', owner: 'local',
    consentRefs: Object.freeze([]), runners: Object.freeze([])});
  const request = {};
  const receipt = view.beforeSourceSnapshot('program', program, {parameters: null}, originalConnection);
  const {snapshotClientRequest} = await import('../../packages/client-wire/index.mjs');
  const body = view.captureSourceSnapshot(receipt, {kind: 'program', input: program, parameters: null}, snapshotClientRequest);
  view.bindSourceSnapshot(receipt, body); view.bindSourceRequest(receipt, body, request);
  let failure;
  try {
    await assert.rejects(view.fundedPreparation(request, valuesEnvironment), error => {
      assert.equal(error.code, 'ClientProgramInvalidInput'); failure = error; return true;
    });
    const outcome = await view.observeOriginalCheckOutcome(request, failure, project =>
      checker.projectOriginal({principalId, kind: 'program', scope: 'bound_input',
        input: body.input, parameters: body.parameters}, project));
    assert.equal(validCheckOutcome(outcome), true); assert.equal(outcome.report.verdict, 'invalid');
    assert.equal(outcome.report.scope.kind, 'bound_input');
    assert.equal(outcome.report.inputs[0].byte_length, Buffer.byteLength(JSON.stringify(body.input)));
    assert.equal(view.observeOriginalCheckOutcome(request, new Error('foreign failure'), () =>
      assert.fail('No metadata for a foreign failure')), undefined);
    view.finishSourceProducer(receipt, 'failed');
    assert.equal(await view.observeOriginalCheckOutcome(request, failure, () =>
      assert.fail('No metadata after original retirement')), undefined);
  } finally {await view.close();}
});


const originalCombinedCounts = {live: 1, issued: '1', retired: null, links: 0, runs: 0};
