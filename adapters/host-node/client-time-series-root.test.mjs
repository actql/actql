import {publicationOriginalFixture} from './fixtures/local-publication-original.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import * as moon from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {timeSeriesPrimarySuccesses} from
  '../../scripts/fixtures/time-series-primary-source-input.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {fundedClientPreparation} from './funded-client-preparation.fixture.mjs';
import {clientNodeReadStaticPlan} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {installClientStaticPlan} from './client-interactive-plan.mjs';
import {sourceFreeTaskPlan} from './local-values-plan.mjs';
import {runCapturedStrategy} from './entry.mjs';

const read = path => readFile(new URL(path, import.meta.url), 'utf8');
const [environmentWire, registry, aoaWire, valuesDocument] = await Promise.all([
  read('../../packages/sdk/fixtures/values.environment.json'),
  read('../../spec/dependencies/aoa-pipeline-registry.json'),
  read('../../spec/contracts/actql-aoa.json'),
  read('../../packages/sdk/fixtures/values.json'),
]);
const environmentBody = JSON.parse(environmentWire);
const environment = moon.clientProgramCheckEnvironment(environmentWire.trimEnd(),
  environmentBody.evidence_bundle_cid, false, false, true, false, true, false, false);
assert.ok(environment);
const valuesContract = JSON.stringify(JSON.parse(aoaWire).execution_contracts['REL.values']);
const installedContracts = checked(moon.clientPrepareInstalledSequenceContracts(
  registry, valuesContract, undefined, undefined));
const control = runtimeCore(moon).publicationControl;
const cid = digit => `sha256:${digit.repeat(64)}`;

for (const name of ['json', 'empty-json', 'parameters-json']) {
  const fixture = timeSeriesPrimarySuccesses.find(value =>
    value.name === `time-series-primary-${name}`);
  test(`checked TimeSeries root uses one task and the installed provider: ${name}`, async t => {
    if (name === 'json') assert.equal(createHash('sha256').update(fixture.text).digest('hex'),
      '691fb26d1338c28b5fe357087468d563563f52cd9c3d5b35f88877434d6238c6');
    const prepare = await fundedClientPreparation(t, {moon, environment});
    const request = {kind: 'aql', input: {text: fixture.text, format: 'json'},
      parameters: fixture.parameters ?? null, maxWireBytes: 65536,
      maxNodes: 4096, maxDepth: 64};
    const prepared = await prepare(request);
    assert.equal(moon.clientProgramTaskCount(prepared), 1);
    assert.equal(moon.clientProgramRequiresTaskCompilation(prepared), true);
    assert.equal(moon.clientProgramWithValuesRowLimit(prepared, 100), undefined);
    // A TimeSeries root must not masquerade as a Values fragment.
    assert.throws(() => checked(moon.clientProgramCompileLocalValues(prepared)));
    const compiled = checked(moon.clientProgramCompileLocalTasks(prepared));
    const service = installClientStaticPlan({read: clientNodeReadStaticPlan,authorize: () => true,
      readOriginal(actual) {
        return checked(moon.clientProgramTaskStaticPlanView(prepared, compiled,
          actual.maxWireBytes, actual.maxNodes, actual.maxDepth));
      }});
    const view = await service(request);
    assert.equal(view.observation, 'static');
    assert.equal(view.provider_io, 0);
    const plan = sourceFreeTaskPlan({moon, control, preparedProgram: prepared, publicationOriginal: publicationOriginalFixture(moon, prepared),
      authorityScopeCid: cid('a'), namespaceId: 'time-series-root',
      storeAuthorityCid: cid('b'), now: () => '2026-10-14T00:00:00.000Z'});
    assert.equal(plan.results.length, 1);
    assert.deepEqual(plan.receiptEvidence.sourceEvidence, []);
    const other = await prepare({...request, input: {...request.input}});
    assert.throws(() => checked(moon.clientProgramTaskStaticPlanView(
      other, compiled, 65536, 4096, 64)));
    const setup = moon.clientProgramOpenSourceFreeLocalHost(prepared,
      installedContracts, valuesContract, 1n, 0n, 0n, 0n);
    assert.ok(setup);
    const execution = await runCapturedStrategy(setup);
    try {
      assert.equal(execution.status, 'host-tasks-completed');
      assert.deepEqual(execution.resultInventory.map(value => value.name), ['answer']);
      assert.equal(execution.completed.length, 1);
      assert.equal(execution.completed[0].outputRows, fixture.results.answer.rows.length);
    } finally {
      await execution.close();
      assert.equal(execution.cleanupPending(), false);
    }
  });
}

test('Values keeps its direct compiler and validates the configured row limit', async t => {
  const prepare = await fundedClientPreparation(t, {moon, environment});
  const prepared = await prepare({kind: 'aql', input: {text: valuesDocument, format: 'json'},
    parameters: null, maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64});
  assert.equal(moon.clientProgramTaskCount(prepared), 1);
  assert.equal(moon.clientProgramRequiresTaskCompilation(prepared), false);
  checked(moon.clientProgramCompileLocalValues(prepared));
  for (const rows of [100, 10001]) {
    const configured = moon.clientProgramWithValuesRowLimit(prepared, rows);
    assert.ok(configured !== undefined);
    assert.equal(moon.clientProgramValuesMaxRows(configured), rows);
  }
  assert.equal(moon.clientProgramWithValuesRowLimit(prepared, 0) === undefined, true);
});
