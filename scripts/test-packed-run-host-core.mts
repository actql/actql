import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, readdir, writeFile} from
  'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {acquireRunHostClientPackages} from './packed-client-packages.mjs';
import {residentSourceEnvironment} from './fixtures/resident-source.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {machineCid} from './actql-spec-family.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
const installation = await mkdtemp(join(build, 'packed-run-host-core-'));
const environment = {...process.env,
  npm_config_cache: join(installation, 'npm-cache')};

function run(command: string, args: string[], cwd: string) {
  const result = spawnSync(command, args, {cwd, env: environment,
    encoding: 'utf8', timeout: command === 'npm' && args[0] === 'pack' ? 180000 : 30000});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

await acquireRunHostClientPackages({repository, destination: installation, run});
await writeFile(join(installation, 'package.json'),
  '{"private":true,"type":"module"}\n');
run('npm', ['install', '--offline', '--ignore-scripts', '--no-save',
  join(installation, 'actql-run-host-core-0.0.0-development.tgz'),
  join(installation, 'actql-client-wire-0.0.0-development.tgz')],
installation);
assert.deepEqual(await readdir(join(installation, 'node_modules/@actql')),
  ['client-wire', 'run-host-core']);
for (const name of ['values.json', 'values.environment.json']) {
  await writeFile(join(installation, name),
    await readFile(join(repository, 'packages/sdk/fixtures', name)));
}
const sourceFixture = await residentSourceEnvironment(repository);
await writeFile(join(installation, 'source.two-receipt.environment.json'), sourceFixture.wire);
const ordinarySource = JSON.parse(sourceFixture.wire);
const ordinaryReceipt = machineCid(JSON.parse(await readFile(
  join(repository, 'spec/contracts/actql-query-process-evidence.json'), 'utf8')));
assert.equal(ordinarySource.connector_capabilities.length, 1);
const capability = ordinarySource.connector_capabilities[0];
assert.equal(capability.capability_contract_cids.includes(ordinaryReceipt), false);
capability.capability_contract_cids.push(ordinaryReceipt);
capability.capability_contract_cids.sort();
delete ordinarySource.evidence_bundle_cid;
ordinarySource.evidence_bundle_cid = `sha256:${createHash('sha256')
  .update(canonicalText(ordinarySource)).digest('hex')}`;
await writeFile(join(installation, 'source.environment.json'), canonicalText(ordinarySource));
await writeFile(join(installation, 'result-delivery-acceptance.mjs'),
  await readFile(join(repository, 'scripts/fixtures/result-delivery-acceptance.mjs')));
await writeFile(join(installation, 'smoke.mjs'), `
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
globalThis.fetch = async () => { throw new Error('NetworkOnHostImport'); };
const {admitEnvironment, prepare, compileValues, compiledPlanCid,
  executionShape, privateCompilationWires,
  resultDefinitions, resultSchema, prepareSourceFreeRequest,
  requestFields, issueAllowedRun, issueRunDefinition,
  issueSourceFreeRunDefinition, issueSourceFreeRunMaterials,
  issueSourceFreeInvocation, inspectCanonicalResultRows,
  openResultDeliveryControl, prepareSubmittedIntent, prepareSourceProgram, preparePublishedEnvironment,
  sourceProgramSourceInput, sourceProgramMaterialInput, sourceEvidenceFacts, taskInputBinding, compileTasks,
  privateTaskCompilationWires, taskExecutionShape} =
  await import('@actql/run-host-core');
const checkpoints = await import('@actql/run-host-core/checkpoints');
for (const unknown of [[], ['original-unknown-effect']]) {
  const reply = JSON.parse(checkpoints.waitingExitState('waiting-exit-original-run',
    '2026-10-10T00:00:00.000Z', '["Result"]', JSON.stringify(unknown)));
  assert.equal(reply.ok, true);
  const state = JSON.parse(reply.run_state_wire);
  assert.equal(state.run_id, 'waiting-exit-original-run');
  assert.equal(state.status, unknown.length ? 'needs_reconciliation' : 'cancelled');
  assert.equal(state.result_available, false);
  assert.equal(JSON.parse(checkpoints.runStateAdmit(reply.run_state_wire)).ok, true);
  if (unknown.length) assert.equal(state.next_action.kind, 'reconcile');
}
assert.equal(JSON.parse(checkpoints.waitingExitState('original-run',
  'invalid-time', '[]', '[]')).ok, false);
const resultAccess = await import('@actql/run-host-core/result-access');
const {installResultAccessAuthority} = resultAccess;
const {deliveryAcceptanceCases, exerciseResultDeliveryAcceptance} =
  await import('./result-delivery-acceptance.mjs');
const deliveryCases = Object.keys(deliveryAcceptanceCases);
assert.ok(deliveryCases.length > 0);
assert.deepEqual(await exerciseResultDeliveryAcceptance(resultAccess,
  openResultDeliveryControl), deliveryCases);
assert.equal(typeof installResultAccessAuthority, 'function');
assert.equal(openResultDeliveryControl()
  .beginResultAccessProgress().kind, 'result-access-progress');
const environmentWire = readFileSync('values.environment.json', 'utf8')
  .trimEnd();
const environment = admitEnvironment(environmentWire,
  JSON.parse(environmentWire).evidence_bundle_cid, {rela: true});
const prepared = prepare(readFileSync('values.json', 'utf8'), 'json',
  environment);
const compilation = compileValues(prepared);
assert.equal(compiledPlanCid(compilation),
  JSON.parse(privateCompilationWires(compilation).compiledPlan)
    .compiled_plan_cid);
assert.deepEqual(executionShape(compilation), {
  planNodeId: 'values_0',
  outputContractCid:
    'sha256:999395be222d44c0d3dafb4eb4e306cc6f0329a2096af1aeb380341d4cfa588c',
  resultNames: ['answer'],
});
assert.deepEqual(resultSchema(prepared, compilation), {
  cid: 'sha256:1397f3486d94d87d6affa84e5258a36a23def0f068df837fa8aa746839d2c513',
  wire: '{"id":{"nullable":false,"type":"number"}}', fields: ['id'],
});
assert.deepEqual(resultDefinitions(prepared, compilation)
  .map(result => result.name), ['answer']);
const scope = 'sha256:' + 'a'.repeat(64);
const request = prepareSourceFreeRequest(prepared, compilation, scope,
  'packed-host-request');
assert.equal(requestFields(request).authorityScopeCid, scope);
const allowed = issueAllowedRun(prepared, compilation, {
  executionContextCid: 'sha256:' + 'b'.repeat(64),
  hostPolicyCid: 'sha256:' + 'c'.repeat(64),
  expiresAt: '2099-01-01T00:00:00.000Z',
});
const sourceFreeDefinition = issueSourceFreeRunDefinition(prepared, compilation,
  allowed.admission, 'packed-scope', 'packed-original',
  '2026-09-24T00:00:00.000Z', '2027-01-01T00:00:00.000Z');
const materials = JSON.parse(issueSourceFreeRunMaterials(prepared, compilation,
  allowed.admission, sourceFreeDefinition, {document: readFileSync('values.json', 'utf8'),
    format: 'json', environment, environmentWire}));
assert.equal(materials.run_id, 'packed-original');
assert.equal(materials.scope_id, 'packed-scope');
assert.equal(materials.valid_until, '2027-01-01T00:00:00.000Z');
assert.equal(materials.prepared_invocation, allowed.preparedInvocationWire);
assert.equal(materials.run_authorization, allowed.authorizationWire);
const definition = issueRunDefinition(allowed.admission,
  'packed-scope', 'packed-run', 'sha256:' + 'd'.repeat(64),
  '2026-09-24T00:00:00.000Z', '2027-01-01T00:00:00.000Z');
const invocation = issueSourceFreeInvocation(prepared, compilation,
  allowed.admission, definition, 'sha256:' + 'e'.repeat(64),
  {maxWireBytes: 100000, maxNodes: 10000, maxDepth: 64});
assert.equal(JSON.parse(invocation.observation.wire).source_evidence_cids
  .length, 0);
assert.deepEqual(inspectCanonicalResultRows('[{"id":1},{"id":2}]',
  ['id'], {maxWireBytes: 4096, maxNodes: 100, maxDepth: 16}), {
  logicalRelationCid:
    'sha256:ffd3ea44b8fb5324bbdc17735e31f10e00f60e5debddd3be1957f712204f331f',
  rowCount: 2,
});

function checkSourceReceipts(filename, ordinary) {
  const catalogWire = readFileSync(filename, 'utf8');
  const catalog = JSON.parse(catalogWire);
  const catalogEnvironment = admitEnvironment(catalogWire, catalog.evidence_bundle_cid, {rela: true});
  const sourceRef = 'connector://crm/main/r#v';
  const snapshot = catalog.schema_snapshots.find(value => value.source_ref === sourceRef);
  const view = catalog.connector_catalogs[0].source_views[0];
  const published = JSON.stringify({environmentCid: catalog.evidence_bundle_cid, aliases: [{
    name: 'records', sourceRef, sourceViewContractCid: snapshot.source_view_contract_cid,
    schemaContractCid: snapshot.carrier_schema_contract_cid,
  }]});
  const retainedPublication = preparePublishedEnvironment(catalogEnvironment, published);
  for (const [columns, where] of [['id', ' WHERE id > 0'], ['id', ''],
      ['id', ' WHERE 1 = 1'], ['*', ' WHERE id > 0'], ['*', '']]) {
    const text = 'SELECT ' + columns + ' FROM records' + where + ' ORDER BY id';
    const intent = prepareSubmittedIntent(JSON.stringify({kind: 'aql',
      input: {text, format: 'sql'}, parameters: null}),
    {maxWireBytes: 65536, maxNodes: 8192, maxDepth: 64});
    const original = prepareSourceProgram(intent, catalogEnvironment, published);
    assert.equal(original.kind, 'effect_free');
    const source = original.prepared;
    const compilation = compileTasks(source);
    const plans = privateTaskCompilationWires(compilation);
    assert.deepEqual(taskExecutionShape(source, compilation), {taskCount: 2, acquisitionCount: 1});
    assert.equal(sourceEvidenceFacts(source, 0, 1), undefined);
    assert.deepEqual(sourceProgramSourceInput(source), {document: text, format: 'sql'});
    assert.deepEqual(privateTaskCompilationWires(compileTasks(source)), plans);
    assert.deepEqual(sourceEvidenceFacts(source, 0, 0), {
      sourceRef, sourceContractCid: view.contract_cid, sourceViewContractCid: view.contract_cid,
      carrierSchemaContractCid: view.output.schema.cid, sourceDataPolicyCid: view.output.data_policy.cid,
      dataClassification: 'unknown',
    });
    assert.deepEqual(JSON.parse(taskInputBinding(source, 0)), {
      source_contract_cid: view.contract_cid, source_ref: sourceRef,
    });
    const retained = prepareSourceProgram(intent, catalogEnvironment, published, retainedPublication);
    assert.equal(retained.kind, 'effect_free');
    assert.deepEqual(sourceEvidenceFacts(retained.prepared, 0, 0), sourceEvidenceFacts(source, 0, 0));
    assert.equal(taskInputBinding(retained.prepared, 0), taskInputBinding(source, 0));
    assert.deepEqual(privateTaskCompilationWires(compileTasks(retained.prepared)), plans);
    if (where === '') {
      const capture = JSON.parse(sourceProgramMaterialInput(source, catalogWire).document).stages[0];
      assert.deepEqual(capture.steps[0].filter, ordinary ? undefined : {literal: true});
    }
    console.log('Packed Run Host Source facts and task binding:',
      ordinary ? 'ordinary receipt' : 'two receipts', text,
      JSON.parse(plans.compiledPlan).compiled_plan_cid);
  }
}
checkSourceReceipts('source.environment.json', true);
checkSourceReceipts('source.two-receipt.environment.json', false);
`);
process.stdout.write(run(process.execPath, ['smoke.mjs'], installation));
console.log('packed portable Run Host admission, row inspection and Result delivery passed');
