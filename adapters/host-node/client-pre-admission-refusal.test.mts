import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import {open} from '../../packages/node/index.mjs';
import {getSubmissionOutcome, type SubmissionOutcome} from '../../packages/sdk/index.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';

test('adopted Values retains checker refusals before Run admission', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-checker-refusal-'));
  const directory = join(root, 'host');
  const document = await readFile(new URL('../../packages/sdk/fixtures/parameter-values.json',
    import.meta.url), 'utf8');
  await adoptValuesHost(directory, {resultNames: ['answer']});
  const client = await open({stateDir: directory});
  let complete = false;
  t.after(async () => {
    await client.close();
    if (complete) await rm(root, {recursive: true});
  });
  for (const [parameters, code, classification] of [
    [null, 'ClientProgramNeedsInputs', 'requirements'],
    [{n: null}, 'ClientProgramInvalidInput', 'invalid_input'],
    [{n: 'bad'}, 'ClientProgramInvalidInput', 'invalid_input'],
    [{n: 2, extra: true}, 'ClientSuppliedParameterUndeclared', 'invalid_input'],
    [{n: 'x'.repeat(65_536)}, 'ClientProgramInvalidInput', 'invalid_input'],
  ] as const) {
    const submissionRef = client.newSubmission();
    let original: SubmissionOutcome | undefined;
    await assert.rejects(client.startSource(document, {format: 'json', submissionRef, parameters}), error => {
      assert(error instanceof Error);
      assert.equal('code' in error && error.code, 'SubmissionNotAccepted');
      original = getSubmissionOutcome(error);
      assert.equal(original?.kind, 'not_accepted');
      assert.deepEqual(original.submissionRef, submissionRef);
      assert.deepEqual(original.problem, {code, classification});
      return true;
    });
    assert.deepEqual(await client.lookupSubmission(submissionRef), original);
  }
  const database = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const runs = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace='client_runs'");
    assert.equal(runs.get()?.n, 0);
    const accepted = await client.startSource(document, {format: 'json', parameters: {n: 2}});
    assert.equal((await accepted.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
    assert.equal(runs.get()?.n, 1);
  } finally {database.close();}
  complete = true;
});

function overLimitProgram() {
  return {version: 'actql/0.1', id: 'original-capacity-refusal', stages: [{
    id: 'main', inputs: {}, steps: [{as: 'input', values: {
      schema: {id: {type: 'number', nullable: false}},
      rows: Array.from({length: 101}, (_, id) => ({id})),
    }}, {from: 'input', filter: 'id >= 50', as: 'filtered'}],
    results: {rows: {from: 'filtered', fields: ['id']}},
  }], results: {answer: {from: {stage: 'main', result: 'rows'}}}};
}

for (const named of [false, true]) {
  test(`${named ? 'named' : 'anonymous'} capacity refusal retains its original submission through reopen`, async () => {
    const root = await mkdtemp(join(tmpdir(), 'actql-pre-admission-'));
    const directory = join(root, 'host');
    let client, closed = false;
    try {
      await adoptValuesHost(directory, {resultNames: ['answer'], valuesMaxRows: 100});
      client = await open({stateDir: directory});
      type Refusal = Extract<SubmissionOutcome, {kind: 'not_accepted' | 'preparation_failed'}>;
      let original!: Refusal;
      await assert.rejects(client.start(overLimitProgram(), named ? {requestId: 'capacity-refusal'} : {}), error => {
        assert.equal((error as {code: string}).code, named ? 'SubmissionPreparationFailed' : 'SubmissionNotAccepted');
        original = getSubmissionOutcome(error) as Refusal;
        assert.equal(original.kind, named ? 'preparation_failed' : 'not_accepted');
        assert.deepEqual(original.problem, {code: 'ClientProgramUnsupported', classification: 'implementation_limit'});
        assert.equal('admission' in original, false);
        return true;
      });
      assert.deepEqual(await client.lookupSubmission(original.submissionRef), original);
      await client.close();
      client = await open({stateDir: directory});
      assert.deepEqual(await client.lookupSubmission(original.submissionRef), original);
      const supported = overLimitProgram();
      supported.stages[0].steps[0].values!.rows = [{id: 0}, {id: 1}];
      supported.stages[0].steps[1].filter = 'id >= 0';
      const run = await client.start(supported, {requestId: 'within-limit-control'});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), [{id: 0}, {id: 1}]);
    } finally {
      if (client) {await client.close(); closed = true;}
      if (closed) await rm(root, {recursive: true, force: true});
    }
  });
}
