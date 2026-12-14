import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {performance} from 'node:perf_hooks';
import test from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {connect, createInstalledConnectorTable} from '@actql/local-node';
import {installedNotionFixture} from '../../../adapters/connectors/notion/test/installed-notion.fixture.mjs';
import {installedSlackChannelsFixture} from '../../../adapters/connectors/slack/test/installed-slack-channels.fixture.mjs';
import {userListFixture, userListReadLimits} from '../../../adapters/connectors/slack/test/user-list-read.fixture.mjs';
import {canonicalJson} from '../../../adapters/host-node/local-account-config.mjs';
import {writeRestConnector} from '../../connector-authoring.mjs';
import {externalRestConfiguration} from './configuration.mjs';
import {externalRestDefinition, externalRestProgram} from './provider.fixture.mjs';
import {createInstalledFamilyScenario} from './fixture-source/adapters/host-node/fixtures/installed-family-scenario.fixture.mjs';
import type {TestContext} from 'node:test';
import type {HostInstallation} from '@actql/local-node';
import type {Client} from '@actql/sdk';

type Run = Awaited<ReturnType<Client['startSource']>>;
type FixtureReply = {status: number; headers?: Record<string, string>; body: string};
type FixtureOptions = {
  response: (attempt: number) => FixtureReply;
  pageBytes?: number;
  pageCount?: number;
  requestMemory?: HostInstallation['requestMemory'];
};

const connectorId = 'rest-acme';
const row = {id: 'first', amount: 7, note: 'small'};
async function expectRun(run: Run, status: 'succeeded' | 'failed') {
  const outcome = await run.wait({signal: AbortSignal.timeout(60_000)});
  assert.equal(outcome.status, status, JSON.stringify(outcome));
  return outcome;
}
async function connectFixture(t: TestContext, installation: HostInstallation) {
  try {
    const client = await connect({mode: 'local', owner: 'local', installation});
    t.after(() => client.close());
    return client;
  } catch (failure) {
    const cause = (failure as {primaryFailure?: unknown} | undefined)?.primaryFailure;
    if (cause instanceof Error) t.diagnostic(cause.stack ?? cause.message);
    throw failure;
  }
}
const account = (name: string, connection: string, operation: string, resource: string) => ({
  entry_id: name, principal: {all: true}, connection: {any_of: [connection]},
  operation: {any_of: [operation]}, resource: {any_of: [resource]}, exclusions: [], outcome: 'allow',
});
const accountBase = {
  version: 'actql-execution-account-config/0.1', account_id: 'rest-fixture',
  entries: [
    account('observe', 'actql-remote-host', 'read', 'run'),
    account('results', 'actql-remote-host', 'read', 'result/rows'),
    account('submit', 'actql-remote-host', 'write', 'row-source-acquired'),
  ],
};
const accountConfigurationWire = canonicalJson({...accountBase, entries: [
  account('customers', `acme:${connectorId}`, 'read', 'customers'), ...accountBase.entries,
]});

async function start(t: TestContext, id: string, {response, pageBytes = 256, pageCount = 3, requestMemory}: FixtureOptions) {
  const scratchParent = fileURLToPath(new URL('../../../_build/rest-public/', import.meta.url));
  await mkdir(scratchParent, {recursive: true});
  const exchanges: {at: number; path?: string}[] = [];
  const family = await createInstalledFamilyScenario(t, {
    scratchParent, scenario: {id}, accountConfigurationWire,
    routes: [{handle(request) {
      assert.equal(request.authorized, true);
      assert.equal(request.method, 'GET');
      assert.equal(request.path, '/v1/customers');
      exchanges.push({at: performance.now(), path: request.path});
      return response(exchanges.length);
    }}],
    maxRequestBytes: 4096,
  });
  const definition = externalRestDefinition(family.resourceHttps.origin) as {
    sources: {customers: {limits: Record<string, number>}}
  };
  Object.assign(definition.sources.customers.limits, {maxPageBytes: pageBytes, maxPages: pageCount});
  const definitionPath = join(family.root, 'connector.json');
  const outputRoot = join(family.root, 'generated');
  await writeFile(definitionPath, JSON.stringify(definition));
  writeRestConnector({definitionPath, outputRoot, installedToolkit: true});
  const {installedConnectors} = await import(pathToFileURL(join(outputRoot, 'index.mjs')).href);
  const prepared = externalRestConfiguration(family, {
    connectorId, profileVersion: 'actql-installed-acme-rest-source/0.1',
  });
  for (const [name, value] of Object.entries(prepared.files)) {
    await family.writeProjectInput(name, JSON.stringify(value));
  }
  const token = randomBytes(32).toString('base64url');
  const client = await connectFixture(t, {
    ...prepared.installation, connectorTable: createInstalledConnectorTable(installedConnectors),
    resolveSourceSecret: async () => token,
    ...(requestMemory === undefined ? {} : {requestMemory}),
  });
  const run = await client.startSource(JSON.stringify(externalRestProgram(connectorId)), {format: 'json'});
  return {run, exchanges};
}

const smallReply = () => ({status: 200, body: JSON.stringify({data: [row], next_cursor: null})});

test('the public REST Source accepts a small input under a large byte ceiling', async t => {
  const {run, exchanges} = await start(t, 'rest-small-input', {
    response: smallReply, pageBytes: 1_000_000, pageCount: 80,
    // The fixed reader prices its 100 MB policy prefix before any response.
    requestMemory: {retainedBytes: 95_000_000, executionBytes: 256_000_000},
  });
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [row]);
  assert.equal(exchanges.length, 1);
});

test('the public REST Source reads with no input estimate and honors Retry-After', async t => {
  const {run, exchanges} = await start(t, 'rest-no-estimate', {response: attempt => attempt === 1
    ? {status: 429, headers: {'retry-after': '1'}, body: '{"error":"rate limited"}'}
    : smallReply()});
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [row]);
  assert.equal(exchanges.length, 2);
  assert.equal(exchanges[1].path, exchanges[0].path);
  assert(exchanges[1].at - exchanges[0].at >= 1000, 'the second physical send observed Retry-After');
});

test('the public REST Source rejects a response that actually exceeds its byte ceiling', async t => {
  const body = smallReply().body.padEnd(257, ' ');
  assert.equal(Buffer.byteLength(body), 257);
  const {run, exchanges} = await start(t, 'rest-actual-limit', {
    response: () => ({status: 200, body}),
  });
  const outcome = await expectRun(run, 'failed');
  assert.equal(outcome.result_available, false);
  assert.equal(exchanges.length, 1);
});

test('the public Slack users Source follows its generated list definition across two pages', async t => {
  const fixture = await userListFixture(t);
  const siteProfilePath = join(fixture.root, 'slack-site.json');
  const sourceProfilePath = join(fixture.root, 'slack-source.json');
  const authorization = canonicalJson({...accountBase, entries: [
    ...accountBase.entries, account('users', 'slack:workspace', 'read', 'users'),
  ]});
  await writeFile(siteProfilePath, JSON.stringify({
    version: 'actql-installed-slack-site/0.1', apiOrigin: fixture.scope.resourceOrigin,
    credentialAuthorityId: 'installed-slack', credentialKeyId: 'key',
    credentialPrivateKeyPath: join(fixture.root, 'credential-authority.key'), environment: 'test',
    journalRoot: join(fixture.root, 'installed-journal'), namespaceId: 'installed-slack',
    siteGeneration: 1, siteKey: 'installed-slack', caPath: join(fixture.root, 'server.crt'),
  }));
  await writeFile(sourceProfilePath, JSON.stringify({
    version: 'actql-installed-slack-source/0.1', connectorId: 'workspace', workspaceId: fixture.workspaceId,
    siteProfilePath, accountConfigurationWire: authorization, limits: {
      ...userListReadLimits, maxDeclarationBytes: 4096, maxDeclarationNodes: 1000,
      maxSecretBytes: 128, maxCaBytes: 16384,
    },
  }));
  const client = await connectFixture(t, {
    directory: join(fixture.root, 'state'), sourceProfilePath,
    authorization: {accountConfiguration: authorization},
    resolveSourceSecret: async () => fixture.state.secret,
  });
  const program = externalRestProgram('workspace');
  program.stages[0].inputs.customers.resource = 'users';
  program.stages[0].steps[0].select = ['id', 'name'];
  program.stages[0].results.rows.fields = ['id', 'name'];
  const run = await client.startSource(JSON.stringify(program), {format: 'json'});
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [{id: 'U1', name: 'one'}, {id: 'U2', name: 'two'}]);
  assert.deepEqual(fixture.state.requests.map(request => [request.method, request.path]), [
    ['POST', '/api/auth.test'],
    ['GET', '/api/users.list?limit=10'],
    ['GET', '/api/users.list?limit=10&cursor=opaque%2B%2F%3D%20cursor'],
  ]);
});

async function readInstalledList(t: TestContext, fixture: Readonly<{
  root: string; profile: Readonly<{connectorId: string}>; state: Readonly<{secret: string}>;
}>, connector: string, resource: string, fields: string[]) {
  const authorization = canonicalJson({...accountBase, entries: [
    ...accountBase.entries, account('vendor-read', `${connector}:${fixture.profile.connectorId}`, 'read', resource),
  ]});
  const sourceProfilePath = join(fixture.root, 'public-source.json');
  await writeFile(sourceProfilePath, JSON.stringify({...fixture.profile, accountConfigurationWire: authorization}));
  const client = await connectFixture(t, {
    directory: join(fixture.root, 'public-state'), sourceProfilePath,
    authorization: {accountConfiguration: authorization},
    resolveSourceSecret: async () => fixture.state.secret,
  });
  const program = externalRestProgram(fixture.profile.connectorId);
  program.stages[0].inputs.customers.resource = resource;
  program.stages[0].steps[0].select = fields;
  program.stages[0].results.rows.fields = fields;
  const run = await client.startSource(JSON.stringify(program), {format: 'json'});
  await expectRun(run, 'succeeded');
  return run.result('rows').all();
}

test('the public Notion users Source follows the continuation flag and projects person email', async t => {
  const fixture = await installedNotionFixture(t);
  assert.deepEqual(await readInstalledList(t, fixture, 'notion', 'users', ['id', 'email']), [
    {id: 'U1', email: 'one@example.test'}, {id: 'U2', email: null},
  ]);
  assert.deepEqual(fixture.state.requests.map(request => [request.method, request.path, request.notionVersion]), [
    ['GET', '/v1/users?page_size=10', '2026-03-11'],
    ['GET', '/v1/users?page_size=10&start_cursor=opaque%2B%2F%3D%20cursor', '2026-03-11'],
  ]);
});

test('the public Slack catalog sends the configured filters and follows the generated channels cursor', async t => {
  const fixture = await installedSlackChannelsFixture(t);
  assert.deepEqual(await readInstalledList(t, fixture, 'slack', 'channels', ['id', 'name']), [
    {id: 'C1', name: 'one'}, {id: 'C2', name: 'two'},
  ]);
  const requests = fixture.state.requests.map(request => new URL(request.path!, fixture.scope.resourceOrigin));
  assert.deepEqual(requests.map(request => request.pathname), [
    '/api/auth.test', '/api/conversations.list', '/api/conversations.list',
  ]);
  assert.deepEqual(requests.slice(1).map(request => [
    request.searchParams.get('types'), request.searchParams.get('exclude_archived'),
    request.searchParams.get('limit'), request.searchParams.get('cursor'),
  ]), [
    ['public_channel,private_channel', 'false', '10', null],
    ['public_channel,private_channel', 'false', '10', 'opaque+/= cursor'],
  ]);
});

test('the public Slack conversations Source keeps direct conversations in its generated catalog', async t => {
  const fixture = await installedSlackChannelsFixture(t, {resource: 'conversations'});
  fixture.state.pages = [{ok: true, channels: [
    {id: 'D1', is_im: true, user: 'U1'}, {id: 'G1', is_mpim: true},
  ], response_metadata: {next_cursor: ''}}];
  assert.deepEqual(await readInstalledList(t, fixture, 'slack', 'conversations', ['id', 'kind', 'user']), [
    {id: 'D1', kind: 'im', user: 'U1'}, {id: 'G1', kind: 'mpim', user: null},
  ]);
  const requests = fixture.state.requests.map(request => new URL(request.path!, fixture.scope.resourceOrigin));
  assert.deepEqual(requests.map(request => request.pathname), ['/api/auth.test', '/api/conversations.list']);
  assert.equal(requests[1].searchParams.get('types'), 'public_channel,private_channel,mpim,im');
});
