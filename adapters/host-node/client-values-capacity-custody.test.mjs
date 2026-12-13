import {publicationOriginalFixture} from './fixtures/local-publication-original.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {fundedClientPreparation} from './funded-client-preparation.fixture.mjs';
import {sourceFreeValuesPlan, sourceFreeValuesAdmissionEvidence} from './local-values-plan.mjs';
import {connectEmbeddedLocal} from './embedded-local.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const program = JSON.parse(await readFile(new URL('./fixtures/read-121.program.json', import.meta.url), 'utf8'));
const environmentWire = await readFile(new URL('../../packages/sdk/fixtures/values.environment.json', import.meta.url), 'utf8');
const environment = moon.clientProgramCheckEnvironment(environmentWire.trimEnd(),
  'sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904',
  false, false, true, false, false, false, false);
const control = runtimeCore(moon).publicationControl;
const scope = {namespaceId: 'values-capacity', authorityScopeCid: cid('a')};
const request = {kind: 'program', input: program, parameters: null};
const planFor = preparedProgram => sourceFreeValuesPlan({moon, control, preparedProgram, publicationOriginal: publicationOriginalFixture(moon, preparedProgram),
  ...scope, storeAuthorityCid: cid('7'), now: () => '2026-10-07T00:00:00.000Z'});

// Retained artifacts keep the actual Request/Resource owner and Common in
// one canonical installation; ordinary checkout CI uses its own default graph.
async function prepareRetainedProfile(t, valuesMaxRows) {
  const installed = process.env.ACTQL_TEST_PREPARATION_PACKAGE;
  const preparationPorts = installed === undefined ? undefined : {
    ...(await import(pathToFileURL(join(installed, 'adapters/host-node/ordinary-source-managed.mjs')))),
    ...(await import(pathToFileURL(join(installed, 'adapters/host-node/client-program-preparation.mjs')))),
  };
  return fundedClientPreparation(t, {moon, environment, valuesMaxRows, preparationPorts});
}

test('Embedded Local captures Values row selection once alongside the Host policy snapshot', async () => {
  let reads = 0;
  const installation = {
    get valuesMaxRows() {
      reads++;
      if (reads !== 1) throw new Error('ValuesSelectionReadTwice');
      return 121;
    }, hostCapacityPolicy: null};
  // Ordinary configuration is captured in its original own-field order.
  // Select the row getter before the independently invalid policy so this
  // case reaches that snapshot rather than stopping at the prior field.
  // The independently invalid Host policy stops before opening resources.
  // Its refusal must not be replaced by another read of the row selection.
  const opening = connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
  assert.equal(reads, 1, 'the original selection is captured before initialization awaits');
  await assert.rejects(opening,
    {code: 'InvalidInstalledHostCapacityPolicy'});
  assert.equal(reads, 1);
});

test('an earlier invalid Host policy refuses before a later Values selection is observed', async () => {
  let reads = 0;
  const installation = {hostCapacityPolicy: null,
    get valuesMaxRows() { reads++; throw new Error('UnreachedValuesSelection'); }};
  await assert.rejects(connectEmbeddedLocal({mode: 'local', owner: 'local', installation}),
    {code: 'InvalidInstalledHostCapacityPolicy'});
  assert.equal(reads, 0);
});

test('default Values capacity derives from input while an explicit insufficient ceiling rejects', async t => {
  const prepareStandard = await fundedClientPreparation(t, {moon, environment});
  const standard = await prepareStandard(request);
  assert.equal(moon.clientProgramValuesMaxRows(standard), 121);
  const standardPlan = planFor(standard);
  // Generic metadata retains one row collection and one order inventory.
  assert.equal(standardPlan.outputLimits.maxResultWorkspaceEntries, 2 * 121);
  const prepareShort = await fundedClientPreparation(t, {moon, environment, valuesMaxRows: 120});
  await assert.rejects(prepareShort(request), {code: 'ClientProgramUnsupported'});
  const prepareSelected = await fundedClientPreparation(t, {moon, environment, valuesMaxRows: 121});
  const selected = await prepareSelected(request);
  const plan = planFor(selected);
  assert.equal(plan.outputLimits.maxResultWorkspaceEntries, 2 * 121);
  assert.equal(plan.outputLimits.maxResultOrderWork, standardPlan.outputLimits.maxResultOrderWork);
  assert.equal(moon.clientProgramValuesMaxRows(standard), 121);
  assert.equal(moon.clientProgramValuesMaxRows(selected), 121);
  assert.deepEqual(Object.keys(sourceFreeValuesAdmissionEvidence(plan)).sort(), ['authorization', 'prepared'],
    'the selected ceiling is not a fabricated prior-format count proof');
});

test('smaller original Values policy refuses checked rows before Journal construction', async t => {
  const prepare = await prepareRetainedProfile(t, 120);
  await assert.rejects(prepare(request), {code: 'ClientProgramUnsupported'});
});
