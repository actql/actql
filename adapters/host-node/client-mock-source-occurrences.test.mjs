import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {open} from '../../packages/node/index.mjs';
import {getSubmissionOutcome} from '../../packages/sdk/index.mjs';
import {scaffoldProject} from '../../packages/native-cli/lib/project-scaffold.mjs';

const accountSource = 'salesforce.accounts';
const usageSource = 'snowflake.usage_30d';
const [accountConnection] = accountSource.split('.');

const accounts = [
  {id: '001Acme', name: 'Acme Corp'},
  {id: '001Globex', name: 'Globex Inc'},
];

// The installed catalogue is larger than each query's capture inventory.
// Each case uses a real Host and fresh owned state, never pre-read fixture rows.
async function withMockClient(run, {configure, reopen} = {}) {
  const previous = process.cwd();
  const directory = await mkdtemp(join(tmpdir(), 'actql-mock-occurrences-'));
  const project = join(directory, 'project');
  scaffoldProject(project, 'churn-risk-mock');
  process.chdir(project);
  let client, closed = false;
  try {
    await configure?.(project);
    const options = {stateDir: join(project, '.actql'), profile: 'mock'};
    client = await open(options);
    const original = await run(client);
    if (reopen !== undefined) {
      await client.close();
      client = undefined;
      client = await open(options);
      await reopen(client, original, options.stateDir);
    }
  } finally {
    try { if (client) await client.close(); closed = true; }
    finally {
      process.chdir(previous);
      if (closed) await rm(directory, {recursive: true, force: true});
    }
  }
}

async function rows(client, text, requestId) {
  const check = await client.check(text, {
    kind: 'text', scope: 'bound_input', format: 'aql-text',
  });
  assert.equal(check.report.verdict, 'verified');
  const run = await client.startSource(text, {format: 'aql-text', requestId});
  assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  return {run, rows: await run.result('main').all()};
}

test('one Mock Salesforce occurrence retains its original submission', async () => {
  await withMockClient(async client => {
    const text = `SELECT id, name FROM ${accountSource} ORDER BY id`;
    const original = await rows(client, text, 'single-salesforce');
    assert.deepEqual(original.rows, accounts);
    const submission = getSubmissionOutcome(original.run);
    assert.equal(submission.kind, 'ready');
    const found = await client.lookupSubmission(submission.submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, original.run.ref);
    const replay = await rows(client, text, 'single-salesforce');
    assert.deepEqual(replay.run.ref, original.run.ref);
    assert.deepEqual(replay.rows, accounts);
    const unordered = await rows(client, `SELECT id, name FROM ${accountSource}`, 'unordered-salesforce');
    assert.deepEqual(unordered.rows.sort((a, b) => a.id.localeCompare(b.id)), accounts);
  });
});

test('one Mock Snowflake occurrence does not use its catalogue ordinal', async () => {
  await withMockClient(async client => {
    const result = await rows(client,
      `SELECT account_id, active_users FROM ${usageSource} ORDER BY account_id`,
      'single-snowflake');
    assert.deepEqual(result.rows, [
      {account_id: '001Acme', active_users: '4'},
      {account_id: '001Globex', active_users: '12'},
    ]);
  });
});

test('Mock JOIN occurrences follow checked order, not installed catalogue order', async () => {
  await withMockClient(async client => {
    for (const [name, text] of [
      ['forward', `SELECT a.id AS id, a.name AS name FROM ${accountSource} AS a JOIN ${usageSource} AS u ON a.id = u.account_id ORDER BY id`],
      ['reverse', `SELECT a.id AS id, a.name AS name FROM ${usageSource} AS u JOIN ${accountSource} AS a ON u.account_id = a.id ORDER BY id`],
    ]) {
      assert.deepEqual((await rows(client, text, name)).rows, accounts);
    }
  });
});

test('repeated Mock Source occurrences keep separate read custody', async () => {
  await withMockClient(async client => {
    const result = await rows(client,
      `SELECT a.id AS id, b.name AS name FROM ${accountSource} AS a JOIN ${accountSource} AS b ON a.id = b.id ORDER BY id`,
      'repeated-salesforce');
    assert.deepEqual(result.rows, accounts);
  });
});

test('Mock JOIN and INFER retain their original two-Source profile', async () => {
  await withMockClient(async client => {
    const result = await rows(client,
      'SELECT a.id AS id, a.description AS notes, u.active_users, u.trend ' +
      `FROM ${accountSource} AS a JOIN ${usageSource} AS u ON a.id = u.account_id ` +
      '|> WHERE active_users < 10 ' +
      '|> INFER `model-task:churn-risk.v1` INPUT (notes, active_users, trend) AS risk ' +
      '|> SELECT id, risk', 'mock-infer-control');
    assert.deepEqual(result.rows, [{id: '001Acme', risk: {
      input_key: {id: '001Acme'}, outcome: 'ok',
      value: {level: 'high', reason: 'falling usage and a competitor evaluation'},
    }}]);
  });
});

function assertProvenanceFailure(state) {
  assert.equal(state.status, 'failed');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.equal(state.result_availability?.main?.reason, 'not_published');
  assert.equal(state.terminal_error?.code, 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN');
  const {message} = state.terminal_error;
  assert.ok(/\bINFER in stage 3, step 5\b/u.test(message), 'one-based occurrence');
  assert.ok(/unknown provenance or data classification/u.test(message), 'missing provenance or classification');
  assert.ok(!['Active', '001Acme', 'competitor'].some(value => message.includes(value)),
    'the public message omits authored and Source values');
}

test('Mock reports the original INFER provenance failure after reopening', async () => {
  await withMockClient(async client => {
    const program = "SELECT a.id AS id, a.description AS notes, u.active_users, u.trend " +
      `FROM ${accountSource} AS a JOIN ${usageSource} AS u ON a.id = u.account_id ` +
      "WHERE a.status = 'Active' AND u.active_users < 20 " +
      "|> INFER `model-task:churn-risk.v1` INPUT (notes, active_users, trend) AS risk " +
      "|> WHERE risk.outcome = 'ok' AND risk.value.level = 'high'";
    const check = await client.check(program, {kind: 'text', scope: 'bound_input', format: 'aql-text'});
    assert.equal(check.report.verdict, 'verified');
    const submissionRef = client.newSubmission({nonce: 'mock-infer-provenance-diagnostic'});
    const run = await client.startSource(program, {format: 'aql-text', submissionRef});
    const state = await run.wait({signal: AbortSignal.timeout(10000)});
    assertProvenanceFailure(state);
    return {submissionRef, ref: run.ref, state};
  }, {
    async configure(project) {
      const catalogPath = join(project, 'mock/catalog.json'), dataPath = join(project, 'mock/data.json');
      const catalog = JSON.parse(await readFile(catalogPath, 'utf8'));
      const data = JSON.parse(await readFile(dataPath, 'utf8'));
      catalog.connections[accountConnection].views[0].schema.status = {type: 'string', nullable: false};
      const [active, inactive] = data[accountConnection].Account.rows;
      active.status = 'Active';
      inactive.status = 'Inactive';
      await writeFile(catalogPath, JSON.stringify(catalog));
      await writeFile(dataPath, JSON.stringify(data));
    },
    async reopen(client, original, stateDir) {
      const found = await client.lookupSubmission(original.submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.submissionRef, original.submissionRef);
      assert.deepEqual(found.admission.ref, original.ref);
      const run = await client.attach(original.ref);
      const state = await run.status();
      assertProvenanceFailure(state);
      assert.equal(state.run_id, original.state.run_id);
      assert.equal(state.revision, original.state.revision);
      assert.ok(state.terminal_error.message === original.state.terminal_error.message,
        'the saved diagnostic matches the original');
      await assert.rejects(run.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      const journal = new DatabaseSync(join(stateDir, 'state/client.sqlite3'), {readOnly: true});
      try {
        const {starts, credentialUses} = journal.prepare(`SELECT
          count(CASE WHEN namespace = 'client_model_call_originals' THEN 1 END) AS starts,
          count(CASE WHEN namespace LIKE 'native-credential-use:%' THEN 1 END) AS credentialUses
          FROM actql_records`).get();
        assert.equal(starts, 0);
        assert.equal(credentialUses, 0);
      } finally { journal.close(); }
    },
  });
});
