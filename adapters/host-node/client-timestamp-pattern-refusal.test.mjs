import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, readFile, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {getSubmissionOutcome} from '../../packages/sdk/index.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import {observeHostSqlite} from './fixtures/host-sqlite-observation.mjs';
import {prepareSourceNodeClient} from './fixtures/source-node-client.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {clientValuesDiscloseSubmitProblem} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {createSubmissionDisclosure} from './client-submission.mjs';
import {checkedRequestProgramPreparation, requestProgramPreparationProblemCode,
  requestProgramPreparationRefusalCode} from './client-program-preparation.mjs';
const problemCode = 'ClientProgramTimestampPatternInvalid';
// An explicit audience-bound report port isolates disclosure from the original
// typed cause. The actual Request/parser test owns that cause qualification.
const invalid = JSON.parse(await readFile(new URL(
  '../../packages/client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
function originalRefusal(category = problemCode) {
  const issue = {}, result = {$tag: 0, _0: issue};
  let calls = 0;
  try {
    checkedRequestProgramPreparation({clientProgramRequestPreparationIssueCode(actual) {
      assert.strictEqual(actual, result); calls++; return category;
    }}, result);
    assert.fail('The original typed refusal must throw');
  } catch (error) {return {error, issue, calls};}
}

test('timestamp pattern cause uses one original projection and cannot be copied or changed', () => {
  const {error, issue, calls} = originalRefusal();
  assert.equal(calls, 1); assert.equal(error.code, 'ClientProgramInvalidInput');
  assert.strictEqual(error.cause, issue);
  error.code = 'ClientProgramRejected'; error.problemCode = 'forged';
  assert.equal(requestProgramPreparationProblemCode(error), problemCode);
  assert.equal(requestProgramPreparationRefusalCode(error), 'ClientProgramInvalidInput');
  for (const foreign of [null, undefined, {}, {...error}, structuredClone(error),
    Object.assign(Error('untyped Host failure'), {code: problemCode, cause: issue})]) {
    assert.equal(requestProgramPreparationProblemCode(foreign), undefined);
    assert.equal(requestProgramPreparationRefusalCode(foreign), undefined);
  }
});

const collectionCauses = [
  ['ClientProgramAggregateOrderRequired', 'ClientProgramInvalidInput', 'invalid_input',
    "SELECT STRING_AGG(s, ',') AS x FROM t"],
  ['ClientProgramOrderUnresolved', 'ClientProgramRejected', 'operation_failed',
    'SELECT ARRAY_AGG(n ORDER BY n) AS x FROM t'],
];
const collectionInput = text => ({kind: 'aql', input: {format: 'sql', text:
  "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) " + text}, parameters: null});

test('collection causes retain their distinct original refusal categories without copied authority', () => {
  for (const [category, outer] of collectionCauses) {
    const {error, issue, calls} = originalRefusal(category);
    assert.equal(calls, 1); assert.equal(error.code, outer); assert.strictEqual(error.cause, issue);
    error.code = 'ClientProgramNeedsInputs'; error.problemCode = 'forged';
    assert.equal(requestProgramPreparationProblemCode(error), category);
    assert.equal(requestProgramPreparationRefusalCode(error), outer);
    for (const foreign of [{...error}, structuredClone(error), Object.assign(Error(category), {code: category})]) {
      assert.equal(requestProgramPreparationProblemCode(foreign), undefined);
      assert.equal(requestProgramPreparationRefusalCode(foreign), undefined);
    }
  }
});


const causes = [
  [problemCode, 'invalid_input', "SELECT PARSE_TIMESTAMP('%Y', '2026') AS x"],
  ...collectionCauses.map(([code, , classification, text]) =>
    [code, classification, collectionInput(text).input.text]),
];

test('combined Local Host retains the original preparation refusals across reopen without admitting a Run', async t => {
  const root = await mkdtemp(join(tmpdir(), 'combined-preparation-refusal-'));
  const directory = join(await realpath(root), 'host');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const inspect = observeHostSqlite(t, path => path === join(directory, stateDirectory, journalDatabaseFile));
  let client, dispatches = 0;
  t.after(async () => {
    await client?.close();
    await rm(root, {recursive: true, force: true});
  });
  await adoptValuesHost(directory, {});
  const {connect} = await prepareSourceNodeClient({duckdb: false});
  const open = () => connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {
      observe(name) {if (name === 'physical_start_reserved') dispatches++;},
    }}});
  const census = () => inspect(prepare => {
    const {runs, submissions} = prepare(`SELECT
      (SELECT COUNT(*) FROM actql_records WHERE namespace = 'client_runs') AS runs,
      (SELECT COUNT(*) FROM actql_records WHERE namespace = 'client_submitted_intents') AS submissions`).get();
    return {runs, submissions};
  });
  client = await open();
  const retained = [];
  for (const [code, classification, text] of causes) {
    const submissionRef = client.newSubmission({nonce: code});
    await assert.rejects(client.startSource(text, {format: 'sql', submissionRef}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      const outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'not_accepted');
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.deepEqual(outcome.problem, {code, classification});
      retained.push(outcome);
      return true;
    });
  }
  assert.deepEqual(census(), {runs: 0, submissions: 3});
  await client.close();
  client = await open();
  for (const outcome of retained) {
    assert.deepEqual(await client.lookupSubmission(outcome.submissionRef), outcome);
    assert.equal(outcome.checkObservation, undefined);
  }
  assert.deepEqual(census(), {runs: 0, submissions: 3});
  assert.equal(dispatches, 0);
});

test('current disclosure preserves exact preparation causes only for the original checked audience', async () => {
  const actor = {principalId: 'original', connection: {}};
  const scope = {authorityScopeCid: 'sha256:' + 'a'.repeat(64), namespaceId: 'original'};
  let current = true, checks = 0;
  const disclose = createSubmissionDisclosure(clientValuesDiscloseSubmitProblem, async () => {checks++; return invalid;},
    async (selectedActor, selectedScope) => {
      assert.strictEqual(selectedActor, actor);
      assert.strictEqual(selectedScope, scope);
      if (!current) throw Object.assign(Error('Scope changed'), {code: 'ClientRequestLookupDenied'});
    });
  for (const [code, classification, text] of causes) {
    const intent = {intentWire: JSON.stringify({kind: 'aql', input: {format: 'sql', text}, parameters: null})};
    for (const kind of ['not_accepted', 'preparation_failed']) {
      const outcome = {kind, problem: {code, classification}};
      const before = checks;
      assert.deepEqual(await disclose(actor, outcome, scope, intent, invalid), outcome);
      assert.deepEqual(await disclose(actor, outcome, scope, intent, null), {kind,
        problem: {code: 'ClientProgramRejected', classification: 'operation_failed'}});
      assert.equal(checks, before);
      assert.deepEqual(await disclose(actor, outcome, scope, intent), outcome);
      assert.equal(checks, before + 1);
      current = false;
      await assert.rejects(disclose(actor, outcome, scope, intent, invalid), {code: 'ClientRequestLookupDenied'});
      await assert.rejects(disclose(actor, outcome, scope, intent), {code: 'ClientRequestLookupDenied'});
      current = true;
    }
  }
});
