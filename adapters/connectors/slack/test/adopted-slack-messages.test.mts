import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {once} from 'node:events';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {basename, dirname, join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import test, {type TestContext} from 'node:test';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest, withHttpsSiteSourceFixture} from
  '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {slackMessageSiteFixture} from './installed-slack-messages.fixture.mjs';

const invoke = promisify(execFile);
const replayFromAnotherProcess = `
  import {connect} from '@actql/node';
  const [settings, source, original] = process.argv.slice(1).map(value => JSON.parse(value));
  const client = await connect(settings);
  try {
    const run = await client.startSource(source, original);
    const state = await run.wait();
    const rows = state.result_available ? await run.result('messages').all() : undefined;
    console.log(JSON.stringify({pid: process.pid, ref: run.ref, state, rows}));
  } finally {
    await client.close();
  }
`;

async function assertAdoptedSlackMessages(t: TestContext, exhaustReplyContinuation: boolean) {
  const f = await slackMessageSiteFixture(t);
  if (exhaustReplyContinuation) {
    f.profile.limits = {...f.profile.limits, maxPages: 5};
    const before = f.state.beforeResponse;
    f.state.beforeResponse = async (request, response) => {
      const target = new URL(request.url!, f.scope.resourceOrigin);
      if (target.pathname === '/api/conversations.replies' && !target.searchParams.has('cursor')) {
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({ok: true, messages: f.state.replies.C1, has_more: true,
          response_metadata: {next_cursor: 'reply-next'}}));
      } else {
        await before?.(request, response);
      }
    };
  }
  const profilePath = join(f.root, 'installed-source.json');
  const packageDirectory = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
  const declaration = {profilePath, packageDirectory, resolveSecret: f.resolveSecret};
  await writeFile(profilePath, JSON.stringify(f.profile));
  const queryAlias = await withHttpsSiteSourceFixture(declaration, source => {
    const access = source.sourceReadAccesses?.find(value => value.resource === 'messages');
    assert.ok(access);
    const environment = JSON.parse(source.environmentWire) as {schema_snapshots: {
      source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
    }[]};
    const view = environment.schema_snapshots.find(candidate => candidate.source_ref === access.sourceRef);
    assert.ok(view);
    return {name: 'slack.messages', sourceRef: view.source_ref,
      sourceViewContractCid: view.source_view_contract_cid,
      schemaContractCid: view.carrier_schema_contract_cid};
  });
  const profile = {...f.profile, queryAliases: [queryAlias]};
  await writeFile(profilePath, JSON.stringify(profile));
  const environment = await withHttpsSiteSourceFixture(declaration, source => source.environmentWire);
  const directory = join(f.root, 'adopted-host');
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({directory, profile, site: f.site,
    siteFile: basename(f.profile.siteProfilePath), environment, realization,
    sourceConnection: 'slack:workspace', resources: ['messages'], results: ['messages']});
  const key = await readFile(join(f.root, 'server.key'));
  const cert = await readFile(join(f.root, 'server.crt'));
  const ca = getCACertificates('default');
  setDefaultCACertificates([...ca, cert.toString('utf8')]);
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Awaited<ReturnType<typeof connect>> | undefined;
  try {
    host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret: f.resolveSecret,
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
    const run = await client.startSource(source, original);
    const terminal = await run.wait();
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.status, exhaustReplyContinuation ? 'failed' : 'succeeded');
    assert.equal(terminal.result_available, !exhaustReplyContinuation);
    if (exhaustReplyContinuation) {
      assert.deepEqual(terminal.terminal_error,
        {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'Run ended before publication'});
    }
    const rows = [
      {id: 'C1:1.000001', channel: 'C1', text: 'parent'},
      {id: 'C1:2.000001', channel: 'C1', text: 'child'},
      {id: 'D1:3.000000001', channel: 'D1', text: 'direct'},
    ];
    if (!exhaustReplyContinuation) assert.deepEqual(await run.result('messages').all(), rows);
    const exchanges = () => f.state.requests.map(request =>
      [request.method, new URL(request.path!, f.scope.resourceOrigin).pathname]);
    const expected = [
      ['POST', '/api/auth.test'], ['GET', '/api/conversations.list'],
      ['POST', '/api/auth.test'], ['GET', '/api/conversations.history'],
      ['GET', '/api/conversations.replies'], ['POST', '/api/auth.test'],
      ['GET', '/api/conversations.history'],
    ].slice(0, exhaustReplyContinuation ? 5 : 7);
    assert.deepEqual(exchanges(), expected);
    assert.deepEqual(f.state.requests.filter(request => request.method === 'POST')
      .map(request => request.body.toString('utf8')),
    exhaustReplyContinuation ? ['{}', '{}'] : ['{}', '{}', '{}']);
    const replay = await client.startSource(source, original);
    assert.deepEqual(replay.ref, run.ref);
    if (!exhaustReplyContinuation) assert.deepEqual(await replay.result('messages').all(), rows);
    assert.deepEqual(exchanges(), expected);
    const args = [settings, source, original].map(value => JSON.stringify(value));
    const {stdout} = await invoke(process.execPath, ['--input-type=module', '-e', replayFromAnotherProcess, ...args],
      {env: {...process.env, NODE_EXTRA_CA_CERTS: join(f.root, 'server.crt')}});
    const cold = JSON.parse(stdout) as {pid: number; ref: typeof run.ref; state: typeof terminal; rows?: unknown};
    assert.notEqual(cold.pid, process.pid);
    assert.deepEqual(cold.ref, run.ref);
    assert.equal(cold.state.run_id, terminal.run_id);
    assert.equal(cold.state.status, terminal.status);
    assert.equal(cold.state.control?.physical_stop, 'confirmed');
    assert.equal(cold.state.result_available, terminal.result_available);
    assert.deepEqual(cold.state.terminal_error, terminal.terminal_error);
    assert.deepEqual(cold.rows, exhaustReplyContinuation ? undefined : rows);
    assert.deepEqual(exchanges(), expected);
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
  t => assertAdoptedSlackMessages(t, false));

test('adopted Slack stops an original reply continuation at the total request ceiling',
  t => assertAdoptedSlackMessages(t, true));
