import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import type {RunReference} from '@actql/sdk';

const program = [
  "SELECT u.account_id AS id, 'Fixture account' AS notes, u.active_users, u.trend",
  'FROM snowflake.usage_30d AS u',
  '|> WHERE active_users < 10',
  '|> INFER `model-task:churn-risk.v1` INPUT (notes, active_users, trend) AS risk',
  '|> SELECT id, risk',
  '|> RESULT answer',
].join('\n') + '\n';
const rows = [{id: '001Acme', risk: {
  input_key: {id: '001Acme'}, outcome: 'ok',
  value: {level: 'high', reason: 'falling usage and a competitor evaluation'},
}}];
let networkAttempts = 0;
globalThis.fetch = () => {
  networkAttempts++;
  throw new Error('Unexpected network request from the mock project');
};
const {open} = await import('@actql/node');
const {createHostObservationConnection} = await import('@actql/local-node/observation');
const client = await open({stateDir: resolve('.actql'), profile: 'mock', installation: {
  requestMemory: {retainedBytes: 536870912, executionBytes: 536870912},
  observation: createHostObservationConnection({measurements: {include: ['resources', 'requests']}, deliver() {}}),
}});
const phase = process.argv[2];
try {
  switch (phase) {
    case 'adopt':
      break;
    case 'check': {
      const checked = await client.check(program, {kind: 'text', scope: 'bound_input', format: 'aql-text'});
      assert.equal(checked.outcome, 'completed');
      assert.equal(checked.report.verdict, 'verified');
      break;
    }
    case 'submit': {
      const run = await client.startSource(program, {format: 'aql-text'});
      assert.equal((await run.wait()).status, 'succeeded');
      assert.deepEqual(await Array.fromAsync(run.result('answer').rows()), rows);
      await writeFile('run.json', JSON.stringify(run.ref), {flag: 'wx'});
      break;
    }
    case 'read': {
      const ref = JSON.parse(await readFile('run.json', 'utf8')) as RunReference;
      const run = await client.attach(ref);
      assert.deepEqual(run.ref, ref);
      assert.equal((await run.status()).status, 'succeeded');
      assert.deepEqual(await Array.fromAsync(run.result('answer').rows()), rows);
      break;
    }
    default:
      assert.fail('Unknown mock project phase');
  }
} finally {
  await client.close();
}
assert.equal(networkAttempts, 0);
console.log(JSON.stringify({fixture: 'churn-risk-mock', phase, networkAttempts}));
