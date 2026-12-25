import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {execFile} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {open} from '../../../../packages/node/index.mjs';
import {scaffoldProject} from '../../../../packages/native-cli/lib/project-scaffold.mjs';
import {createHostObservationConnection} from '@actql/local-node/observation';
import {workflowWorkObservation} from '../../../host-node/fixtures/work-observation.fixture.mjs';
import type {Client} from '../../../../packages/sdk/index.mjs';

type ProjectOptions<T> = {
  configure: (project: string) => Promise<void>;
  observation?: ReturnType<typeof createHostObservationConnection>;
  afterClose?: (project: string, original: T) => Promise<unknown>;
};

async function withMockClient<T>(run: (client: Client, project: string) => Promise<T>,
  {configure, observation, afterClose}: ProjectOptions<T>,
) {
  const previous = process.cwd();
  const directory = await mkdtemp(join(tmpdir(), 'actql-salesforce-mock-egress-'));
  const project = join(directory, 'project');
  scaffoldProject(project, 'churn-risk-mock');
  process.chdir(project);
  let client: Client | undefined;
  let closed = false;
  try {
    await configure(project);
    const stateDir = join(project, '.actql');
    client = await open({stateDir, profile: 'mock',
      ...(observation === undefined ? {} : {installation: {observation}}),
    });
    const original = await run(client, project);
    if (afterClose !== undefined) {
      await client.close();
      client = undefined;
      await afterClose(project, original);
    }
  } finally {
    try { if (client) await client.close(); closed = true; }
    finally {
      process.chdir(previous);
      if (closed) await rm(directory, {recursive: true, force: true});
    }
  }
}

async function rows(client: Client, text: string, requestId: string) {
  const check = await client.check(text, {
    kind: 'text', scope: 'bound_input', format: 'aql-text',
  });
  assert.equal(check.outcome, 'completed');
  assert.equal(check.report.verdict, 'verified');
  const run = await client.startSource(text, {format: 'aql-text', requestId});
  assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  return run.result('main').all();
}

const guide = "SELECT a.id AS id, a.description AS notes, u.active_users, u.trend\n" +
  "FROM salesforce.accounts AS a\n" +
  "JOIN snowflake.usage_30d AS u ON a.id = u.account_id\n" +
  "WHERE a.status = 'Active' AND u.active_users < 20\n" +
  "|> INFER `model-task:churn-risk.v1`\n" +
  "     INPUT (notes, active_users, trend) AS risk\n" +
  "|> WHERE risk.outcome = 'ok' AND risk.value.level = 'high'";

function configureGuide(classification?: 'unknown') {
  return async function configure(project: string) {
    const catalogPath = join(project, 'mock/catalog.json'), dataPath = join(project, 'mock/data.json');
    const catalog = JSON.parse(await readFile(catalogPath, 'utf8'));
    const data = JSON.parse(await readFile(dataPath, 'utf8'));
    const view = catalog.connections.salesforce.views[0];
    view.schema.status = {type: 'string', nullable: false};
    if (classification !== undefined) view.data_classification = classification;
    data.salesforce.Account.rows[0].status = 'Active';
    data.salesforce.Account.rows[1].status = 'Inactive';
    await writeFile(catalogPath, JSON.stringify(catalog));
    await writeFile(dataPath, JSON.stringify(data));
  };
}

const guideRows = [{
  id: '001Acme', notes: 'Evaluating a competitor; usage down since June.',
  active_users: '4', trend: 'down',
  risk: {input_key: {id: '001Acme'}, outcome: 'ok',
    value: {level: 'high', reason: 'falling usage and a competitor evaluation'}},
}];

test('Salesforce/Snowflake Mock guide JOIN and INFER accept predicates written as literals', async () => {
  await withMockClient(async client => {
    assert.deepEqual(await rows(client, guide, 'mock-infer-guide'), guideRows);
  }, {configure: configureGuide()});
});

test('Salesforce/Snowflake Mock INFER accepts a literal LIMIT from the Program', async () => {
  const limited = guide.replace('\n|> INFER', '\n|> LIMIT 5000\n|> INFER');
  assert.notEqual(limited, guide);
  await withMockClient(async client => {
    assert.deepEqual(await rows(client, limited, 'mock-infer-guide-limit'), guideRows);
  }, {configure: configureGuide()});
});

const execFileAsync = promisify(execFile);
const coldProbe = fileURLToPath(new URL('./mock-egress-cold.fixture.mjs', import.meta.url));
const cases: ReadonlyArray<{
  name: string;
  query: string;
  classification?: 'unknown';
  binding?: {parameterDeclarations: Record<string, unknown>; parameters: Record<string, unknown>};
}> = [
  {name: 'runtime-parameter',
    query: guide.replace("a.status = 'Active'", 'a.status = @status'),
    binding: {parameterDeclarations: {status: {type: 'string', nullable: false}}, parameters: {status: 'Active'}}},
  {name: 'unknown-source-classification',
    query: guide, classification: 'unknown'},
];

for (const {name, query, classification, binding} of cases) {
  test(`Salesforce/Snowflake Mock INFER retains the ${name} refusal across processes`, async () => {
    const work = workflowWorkObservation({createObservation: createHostObservationConnection});
    // Keep the adopted project until the subprocess has compared its saved Run.
    await withMockClient(async (client, project) => {
      const format = 'aql-text';
      const check = await client.check(query, {kind: 'text', scope: 'bound_input', format, ...binding});
      assert.equal(check.outcome, 'completed');
      assert.equal(check.report.verdict, 'verified');
      const submissionRef = client.newSubmission({nonce: name});
      const run = await client.startSource(query, {format, submissionRef, ...binding});
      const state = await run.wait({signal: AbortSignal.timeout(10000)});
      assert.equal(state.status, 'failed');
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      assert.equal(state.result_availability?.main?.reason, 'not_published');
      const terminalError = state.terminal_error;
      assert(terminalError);
      assert.equal(terminalError.code, 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN');
      const {message} = terminalError;
      assert.match(message, /\bINFER in stage 3, step 5\b/u);
      assert.match(message, /unknown provenance or data classification/u);
      assert.ok(!['Active', '001Acme', 'competitor'].some(value => message.includes(value)),
        'the diagnostic omits authored and Source values');
      await assert.rejects(run.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      const receipt = join(project, 'original-egress-run.json');
      await writeFile(receipt, JSON.stringify({pid: process.pid, submissionRef, ref: run.ref,
        runId: state.run_id, revision: state.revision, terminalError}), {flag: 'wx', mode: 0o600});
      return receipt;
    }, {configure: configureGuide(classification), observation: work.connection,
      async afterClose(project, receipt) {
        const observed = work.snapshot();
        assert.equal(observed.complete, true);
        assert.equal(observed.modelCallStarts, 0);
        await execFileAsync(process.execPath, [coldProbe, receipt], {cwd: project, timeout: 10000});
      },
    });
  });
}
