import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {once} from 'node:events';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {promisify} from 'node:util';
import test, {type TestContext} from 'node:test';
import {connect} from '@actql/node';
import {getSubmissionOutcome} from '@actql/sdk';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest} from
  '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {slackMessageSiteFixture} from './installed-slack-messages.fixture.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

const invoke = promisify(execFile);
const replayFromAnotherProcess = `
  import assert from 'node:assert/strict';
  import {connect} from '@actql/node';
  const [settings, source, original] = process.argv.slice(1).map(value => JSON.parse(value));
  const client = await connect(settings);
  try {
    const run = await client.startSource(source, original);
    const state = await run.wait();
    const rows = state.result_available ? await run.result('messages').all() : undefined;
    if (!state.result_available) {
      await assert.rejects(run.result('messages').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    }
    const admitted = await client.lookupSubmission(original.submissionRef);
    console.log(JSON.stringify({pid: process.pid, ref: run.ref, state, rows, admitted}));
  } finally {
    await client.close();
  }
`;

function sourceClaims(directory: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return journal.prepare(`
      SELECT namespace, claim_key, ordinal FROM actql_claims
      WHERE namespace GLOB 'native-credential-use:*'
      ORDER BY namespace, ordinal
    `).all();
  } finally {
    journal.close();
  }
}

async function assertAdoptedSlackMessages(t: TestContext, maxRequests: number, denyMessages = false) {
  const f = await slackMessageSiteFixture(t, {maxRequests,
    resources: denyMessages ? ['channels'] : ['messages'],
  });
  const exhausted = maxRequests < 7;
  let lastRequestClaims: ReturnType<typeof sourceClaims> | undefined;
  if (exhausted) {
    const before = f.state.beforeResponse;
    f.state.beforeResponse = async (request, response) => {
      if (f.state.requests.length === maxRequests) {
        lastRequestClaims = sourceClaims(f.directory);
      }
      const target = new URL(request.url!, f.scope.resourceOrigin);
      if (maxRequests === 5 && target.pathname === '/api/conversations.replies' &&
          !target.searchParams.has('cursor')) {
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({ok: true, messages: f.state.replies.C1, has_more: true,
          response_metadata: {next_cursor: 'reply-next'}}));
      } else {
        await before?.(request, response);
      }
    };
  }
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({
    directory: f.directory, profile: f.profile, site: f.site, siteFile: f.siteFile,
    environment: f.environment, realization, sourceConnection: 'slack:workspace',
    resources: ['messages'], results: ['messages'],
  });
  const key = await readFile(join(f.root, 'server.key'));
  const cert = await readFile(join(f.root, 'server.crt'));
  const ca = getCACertificates('default');
  setDefaultCACertificates([...ca, cert.toString('utf8')]);
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Awaited<ReturnType<typeof connect>> | undefined;
  try {
    host = await openInstalledRemoteHttpHost({directory: f.directory,
      resolveSourceSecret: async () => {f.state.resolutions++; return f.state.secret;},
      authenticate: header => header === 'Bearer slack-fixture' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization,
        currentAccount: principal => principal === 'operator' ? account : undefined}});
    server = createServer({key, cert}, host.handler);
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const settings = {mode: 'remote', durability: 'durable', token: 'slack-fixture',
      endpoint: 'https://127.0.0.1:' + address.port} as const;
    client = await connect(settings);
    const source = 'SELECT id, channel, text FROM slack.messages WHERE TRUE |> RESULT messages';
    const original = {format: 'sql', submissionRef: client.newSubmission()} as const;
    assert.equal(f.state.requests.length, 0);
    if (denyMessages) {
      let refused;
      await assert.rejects(client.startSource(source, original), error => {
        refused = getSubmissionOutcome(error);
        assert.partialDeepStrictEqual(refused, {
          kind: 'preparation_failed', problem: {code: 'ACTQL_E_ACCOUNT_NO_MATCH'},
          submissionRef: original.submissionRef,
        });
        return true;
      });
      assert.deepEqual(await client.lookupSubmission(original.submissionRef), refused);
      assert.deepEqual(f.state.requests, []);
      assert.equal(f.state.resolutions, 0);
      return;
    }
    const beforeClaims = exhausted ? sourceClaims(f.directory) : undefined;
    const run = await client.startSource(source, original);
    const terminal = await run.wait();
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.status, exhausted ? 'failed' : 'succeeded');
    assert.equal(terminal.result_available, !exhausted);
    if (exhausted) {
      assert.deepEqual(terminal.terminal_error,
        {code: 'ACTQL_E_EXECUTION_LIMIT', message: 'Source read exceeded its request limit'});
      await assert.rejects(run.result('messages').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.ok(lastRequestClaims && beforeClaims);
      assert.ok(lastRequestClaims.length > beforeClaims.length);
      assert.deepEqual(sourceClaims(f.directory), lastRequestClaims);
    }
    const rows = [
      {id: 'C1:1.000001', channel: 'C1', text: 'parent'},
      {id: 'C1:2.000001', channel: 'C1', text: 'child'},
      {id: 'D1:3.000000001', channel: 'D1', text: 'direct'},
    ];
    if (!exhausted) assert.deepEqual(await run.result('messages').all(), rows);
    const exchanges = () => f.state.requests.map(request =>
      [request.method, new URL(request.path!, f.scope.resourceOrigin).pathname]);
    const expected = [
      ['POST', '/api/auth.test'], ['GET', '/api/conversations.list'],
      ['POST', '/api/auth.test'], ['GET', '/api/conversations.history'],
      ['GET', '/api/conversations.replies'], ['POST', '/api/auth.test'],
      ['GET', '/api/conversations.history'],
    ].slice(0, maxRequests);
    assert.deepEqual(exchanges(), expected);
    const identityRequests = expected.filter(([method]) => method === 'POST');
    assert.deepEqual(f.state.requests.filter(request => request.method === 'POST')
      .map(request => request.body.toString('utf8')), identityRequests.map(() => '{}'));
    const admitted = await client.lookupSubmission(original.submissionRef);
    assert.equal(admitted.kind, 'ready');
    assert.deepEqual(admitted.admission.ref, run.ref);
    const replay = await client.startSource(source, original);
    assert.deepEqual(replay.ref, run.ref);
    if (!exhausted) assert.deepEqual(await replay.result('messages').all(), rows);
    assert.deepEqual(exchanges(), expected);
    const args = [settings, source, original].map(value => JSON.stringify(value));
    const {stdout} = await invoke(process.execPath, ['--input-type=module', '-e', replayFromAnotherProcess, ...args],
      {env: {...process.env, NODE_EXTRA_CA_CERTS: join(f.root, 'server.crt')}});
    const cold = JSON.parse(stdout) as {pid: number; ref: typeof run.ref; state: typeof terminal; rows?: unknown; admitted: unknown};
    assert.notEqual(cold.pid, process.pid);
    assert.deepEqual(cold.ref, run.ref);
    assert.equal(cold.state.run_id, terminal.run_id);
    assert.equal(cold.state.status, terminal.status);
    assert.equal(cold.state.control?.physical_stop, 'confirmed');
    assert.equal(cold.state.result_available, terminal.result_available);
    assert.deepEqual(cold.state.terminal_error, terminal.terminal_error);
    assert.deepEqual(cold.rows, exhausted ? undefined : rows);
    assert.deepEqual(cold.admitted, admitted);
    assert.deepEqual(exchanges(), expected);
    if (exhausted) {
      assert.deepEqual(cold.state, terminal);
      assert.deepEqual(sourceClaims(f.directory), lastRequestClaims);
      t.diagnostic(`requests ${maxRequests}, stopped, distinct PID ${cold.pid}, additional claims and requests 0`);
    }
  } finally {
    try {await client?.close();}
    finally {
      if (server?.listening) {
        server.closeAllConnections();
        const opened = server;
        await new Promise<void>((resolve, reject) =>
          opened.close(error => error ? reject(error) : resolve()));
      }
      try {await host?.close();}
      finally {setDefaultCACertificates(ca);}
    }
  }
}

test('adopted Slack reads identity, channels, history and replies once for the same submission',
  t => assertAdoptedSlackMessages(t, 7));

test('adopted Slack stops an original reply continuation at the total request ceiling',
  t => assertAdoptedSlackMessages(t, 5));

test('adopted Slack channels permission cannot authorize messages on the same profile',
  t => assertAdoptedSlackMessages(t, 7, true));

for (const [requests, next] of [
  [1, 'channel inventory'], [2, 'conversation identity'], [3, 'history'], [4, 'replies'],
] as const) {
  test(`adopted Slack stops before ${next} at request limit ${requests}`,
    t => assertAdoptedSlackMessages(t, requests));
}
