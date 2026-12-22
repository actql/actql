import assert from 'node:assert/strict';
import {once} from 'node:events';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {basename, dirname, join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest, withHttpsSiteSourceFixture} from
  '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {slackMessageSiteFixture} from './installed-slack-messages.fixture.mjs';

test('adopted Slack reads identity, channels, history and replies once for the same submission', async t => {
  const f = await slackMessageSiteFixture(t);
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
    client = await connect({mode: 'remote', durability: 'durable', token: 'slack-fixture',
      endpoint: 'https://127.0.0.1:' + address.port});
    const source = 'SELECT id, channel, text FROM slack.messages WHERE TRUE |> RESULT messages';
    const original = {format: 'sql', submissionRef: client.newSubmission()} as const;
    assert.equal(f.state.requests.length, 0);
    const run = await client.startSource(source, original);
    assert.equal((await run.wait()).status, 'succeeded');
    const rows = [
      {id: 'C1:1.000001', channel: 'C1', text: 'parent'},
      {id: 'C1:2.000001', channel: 'C1', text: 'child'},
      {id: 'D1:3.000000001', channel: 'D1', text: 'direct'},
    ];
    assert.deepEqual(await run.result('messages').all(), rows);
    const exchanges = () => f.state.requests.map(request =>
      [request.method, new URL(request.path!, f.scope.resourceOrigin).pathname]);
    const expected = [
      ['POST', '/api/auth.test'], ['GET', '/api/conversations.list'],
      ['POST', '/api/auth.test'], ['GET', '/api/conversations.history'],
      ['GET', '/api/conversations.replies'], ['POST', '/api/auth.test'],
      ['GET', '/api/conversations.history'],
    ];
    assert.deepEqual(exchanges(), expected);
    assert.deepEqual(f.state.requests.filter(request => request.method === 'POST')
      .map(request => request.body.toString('utf8')), ['{}', '{}', '{}']);
    const replay = await client.startSource(source, original);
    assert.deepEqual(replay.ref, run.ref);
    assert.deepEqual(await replay.result('messages').all(), rows);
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
});
