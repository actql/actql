import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join, resolve} from 'node:path';
import test from 'node:test';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {openHttpsExchangeFixture} from '../../../adapters/site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../owned-scratch.mjs';

const execute = promisify(execFile);
const rows = [{id: 'one', label: 'first'}, {id: 'two', label: 'second'}];
const listPath = '/v1/entries';
const cursor = 'opaque/+';
// The same two pages and encoded cursor as test/receipt_wbtest.mbt.
const targets = ['/v1/entries?limit=1', '/v1/entries?limit=1&after=opaque%2F%2B'];

test('a definition-only REST connection is adopted by CLI and read by Local SDK and a cold CLI', async t => {
  const installation = process.env.ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER;
  assert(installation, 'Select the installed CLI and SDK assembled with the sample_http definition');
  const consumer = resolve(installation);
  const locate = createRequire(join(consumer, 'package.json')).resolve;
  const {connect}: typeof import('@actql/node') = await import(pathToFileURL(locate('@actql/node')).href);
  const cli = join(consumer, 'node_modules', 'actql', 'bin', 'actql.mjs');

  const scratch = await createOwnedScratch({
    parent: join(process.cwd(), '_build', 'connector-addition-public'),
    prefix: 'rest-project-',
    label: 'Independent REST project adoption',
  });
  t.after(() => scratch.close());
  const directory = join(scratch.path, 'store');
  const token = 'sample-rest-fixture-token';
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [{method: 'GET', pathname: listPath, handle(request) {
      assert.equal(request.query.limit, '1');
      assert.equal(request.body, '');
      if (request.query.after === undefined) {
        return {body: {entries: [rows[0]], cursor}};
      }
      assert.equal(request.query.after, cursor);
      return {body: {entries: [rows[1]]}};
    }}],
  });
  const targetsSeen = () => provider.seen().map(request => request.path);
  const query = 'SELECT id, label FROM sample_api.entries |> RESULT entries';
  await Promise.all([
    writeFile(join(scratch.path, 'actql.config.json'), JSON.stringify({
      version: 'actql-config/0.1', state_dir: './store', connectors: './connectors.json',
    }), {mode: 0o600, flag: 'wx'}),
    writeFile(join(scratch.path, 'connectors.json'), JSON.stringify({
      version: 'actql-connectors/0.1',
      connections: {sample_api: {
        connector: 'sample_http', api_origin: provider.origin, ca_path: provider.caPath,
        credentials: {token: {path: './sample.token'}},
      }},
    }), {mode: 0o600, flag: 'wx'}),
    writeFile(join(scratch.path, 'sample.token'), token, {mode: 0o600, flag: 'wx'}),
    writeFile(join(scratch.path, 'entries.sql'), query, {flag: 'wx'}),
  ]);

  const native = (...args: string[]) =>
    execute(process.execPath, [cli, '--mode', 'local', ...args], {
      cwd: scratch.path, timeout: 30_000, maxBuffer: 64 * 1024,
    });
  await native('adopt', '--json');
  const check = await native('check', 'entries.sql', '--format', 'sql', '--json');
  assert.equal(JSON.parse(check.stdout).report.verdict, 'verified');
  assert.deepEqual(targetsSeen(), [], 'Adoption and Check perform no Source requests');

  const {submission, run} = await (async () => {
    await using client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory}});
    const submission = client.newSubmission({nonce: 'independent-rest-project'});
    const execution = await client.startSource(query, {format: 'sql', submissionRef: submission});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await execution.result('entries').all(), rows);
    return {submission, run: execution.ref};
  })();
  assert.deepEqual(targetsSeen(), targets);

  await Promise.all([
    writeFile(join(scratch.path, 'run.json'), JSON.stringify(run), {flag: 'wx'}),
    writeFile(join(scratch.path, 'submission.json'), JSON.stringify(submission), {flag: 'wx'}),
  ]);
  const cold = native('read', '--ref-file', 'run.json', '--submission-ref-file', 'submission.json',
    '--result-name', 'entries', '--attempt-id', 'independent-rest-cold',
    '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
  assert(cold.child.pid);
  assert.notEqual(cold.child.pid, process.pid);
  const {stdout} = await cold;
  assert.deepEqual(stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(targetsSeen(), targets, 'Cold Result read issues no additional Source requests');
  scratch.passed();
});
