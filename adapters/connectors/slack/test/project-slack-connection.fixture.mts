import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {RunState} from '@actql/sdk';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';

const invoke = promisify(execFile);
const query = 'SELECT id, name FROM slack.users ORDER BY id |> RESULT users';
const expected = [{id: 'U1', name: 'first'}, {id: 'U2', name: 'second'}];
const cursor = 'opaque/+ =';
const responseSequence = [
  ['POST', '/api/auth.test', null],
  ['GET', '/api/users.list', null],
  ['GET', '/api/users.list', cursor],
];

function succeeded(state: RunState) {
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  return state.run_id;
}

test('the documented Slack connection reads two pages through CLI and SDK and retains both Results', async t => {
  const consumer = process.env.ACTQL_TEST_SLACK_CONSUMER;
  assert(consumer);
  const resolve = createRequire(join(consumer, 'package.json')).resolve;
  const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolve('@actql/node')).href);
  const doc = await readFile(new URL('../../../../docs/connectors/slack.md', import.meta.url), 'utf8');
  const setup = doc.split('## Setup\n')[1]?.match(/```json\n([\s\S]+?)```/u);
  assert(setup);
  const {slack: connection} = JSON.parse(`{${setup[1]}}`);
  const credentialVariable: string = connection.credentials.token.env;
  const priorToken = process.env[credentialVariable];
  const token = 'slack-project-fixture-token';
  process.env[credentialVariable] = token;
  t.after(() => {
    if (priorToken === undefined) delete process.env[credentialVariable];
    else process.env[credentialVariable] = priorToken;
  });
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-slack-project-',
    label: 'Slack documented connection'});
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [
      {method: 'POST', pathname: '/api/auth.test', handle(request) {
        assert(request.authorized);
        assert.equal(request.body, '{}');
        return {body: {ok: true, team_id: connection.workspace_id, user_id: 'U-bot'}};
      }},
      {method: 'GET', pathname: '/api/users.list', handle(request) {
        assert(request.authorized);
        const after = request.query.cursor;
        assert(after === undefined || after === cursor);
        return {body: {ok: true, members: [expected[after === undefined ? 0 : 1]],
          response_metadata: {next_cursor: after === undefined ? cursor : ''}}};
      }},
    ],
  });
  t.after(() => scratch.close());
  const directory = join(scratch.path, 'store');
  const write = (name: string, wire: string) =>
    writeFile(join(scratch.path, name), wire, {mode: 0o600, flag: 'wx'});
  await Promise.all([
    write('actql.config.json', JSON.stringify({
      version: 'actql-config/0.1', state_dir: './store', connectors: './connectors.json',
    })),
    write('connectors.json', JSON.stringify({version: 'actql-connectors/0.1',
      connections: {slack: {...connection, api_origin: provider.origin, ca_path: provider.caPath}}})),
    write('users.sql', query),
  ]);
  const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
  const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local', ...args],
    {cwd: scratch.path, timeout: 30_000, maxBuffer: 64 * 1024});
  const physical = () => provider.seen().map(request =>
    [request.method, request.pathname, request.query.cursor ?? null]);
  const coldRead = async (runId: string, firstPid: number | undefined) => {
    const pending = native('status', '--run-id', runId, '--json');
    assert(pending.child.pid && pending.child.pid !== firstPid);
    const observed = JSON.parse((await pending).stdout).state as RunState;
    assert.equal(succeeded(observed), runId);
    const result = native('result', runId, '--result', 'users', '--format', 'jsonl');
    assert(result.child.pid && result.child.pid !== firstPid);
    const rows = (await result).stdout.trimEnd().split('\n').map(line => JSON.parse(line));
    assert.deepEqual(rows, expected);
  };

  await native('adopt');
  assert.deepEqual(physical(), []);
  const launched = native('run', 'users.sql', '--format', 'sql', '--json');
  const cliRun = JSON.parse((await launched).stdout) as RunState;
  assert.equal(cliRun.status, 'succeeded', JSON.stringify(cliRun));
  await coldRead(cliRun.run_id, launched.child.pid);
  assert.deepEqual(physical(), responseSequence);

  let sdkRunId: string;
  {
    await using client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    const run = await client.startSource(query, {format: 'sql',
      submissionRef: client.newSubmission({nonce: 'slack-project-sdk'})});
    sdkRunId = succeeded(await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)}));
    assert.deepEqual(await run.result('users').all(), expected);
  }
  assert.notEqual(cliRun.run_id, sdkRunId);
  await coldRead(sdkRunId, process.pid);
  assert.deepEqual(physical(), [...responseSequence, ...responseSequence]);
  scratch.passed();
});
