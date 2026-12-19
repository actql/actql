import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {DatabaseSync} from 'node:sqlite';
import {join, resolve} from 'node:path';
import type {AddressInfo} from 'node:net';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {exercisePublicQueryInput} from './public-query-input.mjs';

// Authored independently of both the Program and the README's displayed rows.
const rows = [{customer_id: 'c1', order_count: 1, total_amount: 120},
  {customer_id: 'c2', order_count: 1, total_amount: 80}];
assert.deepEqual((await readFile('answer.jsonl', 'utf8')).trimEnd()
  .split('\n').map(line => JSON.parse(line)), rows);
const ref = JSON.parse(await readFile('run.json', 'utf8'));
const submissionRef = JSON.parse(await readFile('submission.json', 'utf8'));
const local = await connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: resolve('actql-state')}});
try {
  const original = await local.lookupSubmission(submissionRef);
  assert.equal(original.kind, 'ready');
  assert.deepEqual(original.submissionRef, submissionRef);
  assert.deepEqual(original.admission.ref, ref);
  const attached = await local.attach(ref);
  assert.equal((await attached.wait()).status, 'succeeded');
  assert.deepEqual(await attached.result('main').all(), rows);
} finally { await local.close(); }

const directory = resolve('readme-http-state');
const account = await readFile(join(directory, 'source', 'account.json'));
const host = await openInstalledRemoteHttpHost({directory,
  authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: principal => principal === 'operator' ? account : undefined},
  authenticate: header => header === 'Bearer readme-fixture' ? 'operator' : undefined});
const server = createServer({key: await readFile('remote.key'),
  cert: await readFile('remote.crt')}, host.handler);
try {
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  await exercisePublicQueryInput(connect, {mode: 'remote', durability: 'durable',
    endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token: 'readme-fixture'},
  {requestPrefix: 'readme-http', observe: () => {
    const journal = new DatabaseSync(resolve('readme-http-state/state/client.sqlite3'),
      {readOnly: true});
    try { return {acceptedRuns: journal.prepare('SELECT COUNT(*) AS n FROM actql_records WHERE namespace = ?')
      .get('client_runs')!.n as number,
      sourceIo: 0}; } finally { journal.close(); }
  },
    successes: [{name: 'open-orders', format: 'yaml',
      text: await readFile('query.aql', 'utf8'), results: {main: {rows}}}], refusals: []});
} finally {
  server.closeAllConnections();
  await new Promise(resolve => server.close(resolve));
  await host.close();
}
console.log('README quickstart: independent Local/HTTPS named rows, order and termination passed');
