import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {dirname, join} from 'node:path';
import {performance} from 'node:perf_hooks';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {connect} from '@actql/local-node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connect as connectRemote} from '@actql/sdk';
import {installedNotionFixture} from '../../../adapters/connectors/notion/test/installed-notion.fixture.mjs';
import {installedSlackChannelsFixture} from '../../../adapters/connectors/slack/test/installed-slack-channels.fixture.mjs';
import {canonicalJson} from '../../../adapters/host-node/local-account-config.mjs';
import {fixtureCertificates} from '../../../adapters/site-node/https-exchange-fixture.mjs';
import {writeRestConnector} from '../../connector-authoring.mjs';
import {adoptHttpsSiteForTest} from '../native-https-site-adoption.mjs';
import {composeRestSourceHost, generatedRestEnvironment} from './composed-source.mjs';
import {loadComposedRestPublicHost} from './installed-modules.mjs';
import {externalRestConfiguration} from './configuration.mjs';
import {externalRestDefinition, externalRestProgram} from './provider.fixture.mjs';
import {createInstalledFamilyScenario} from './fixture-source/adapters/host-node/fixtures/installed-family-scenario.fixture.mjs';
import type {TestContext} from 'node:test';
import type {EmbeddedHostInstallation, EmbeddedLocalOptions} from '@actql/node';
import type {Client} from '@actql/sdk';

type Run = Awaited<ReturnType<Client['startSource']>>;
type FixtureReply = {status: number; headers?: Record<string, string>; body: string};
type FixtureOptions = {
  response: (attempt: number) => FixtureReply;
  pageBytes?: number;
  pageCount?: number;
  namedView?: boolean;
  requestMemory?: EmbeddedHostInstallation['requestMemory'];
  localSteps?: readonly object[];
};

const connectorId = 'rest-acme';
const row = {id: 'first', amount: 7, note: 'small'};
async function expectRun(run: Run, status: 'succeeded' | 'failed') {
  const outcome = await run.wait({signal: AbortSignal.timeout(60_000)});
  assert.equal(outcome.status, status, JSON.stringify(outcome));
  return outcome;
}
async function connectFixture(t: TestContext, installation: EmbeddedHostInstallation,
  open: (options: EmbeddedLocalOptions) => Promise<Client> = connect, closeHostAssets?: () => Promise<void>) {
  try {
    const client = await open({mode: 'local', owner: 'local', installation});
    t.after(async () => {await client.close(); await closeHostAssets?.();});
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

test('the public Calendar Source reads its declared fields over two pages', async t => {
  const {installedCalendarFixture} = await import('../../../adapters/connectors/calendar/test/installed-calendar.fixture.mjs');
  const fixture = await installedCalendarFixture(t);
  assert.deepEqual(await readInstalledList(t, fixture, 'calendar', 'calendars', ['id', 'summary']),
    [{id: 'one', summary: 'one'}, {id: 'two', summary: 'two'}]);
  assert.deepEqual(fixture.state.requests.map(request => {
    const url = new URL(request.path!, fixture.scope.resourceOrigin);
    return [request.method, url.pathname, [...url.searchParams]];
  }), [null, 'opaque /+é'].map(token => [
    'GET', '/calendar/v3/users/me/calendarList', [
      ['maxResults', '2'], ['showHidden', 'true'], ['showDeleted', 'false'],
      ['fields', 'kind,items(id,summary,timeZone,accessRole,deleted),nextPageToken'],
      ...(token === null ? [] : [['pageToken', token]]),
    ],
  ]));
});

async function start(t: TestContext, id: string, {response, pageBytes = 256, pageCount = 3, requestMemory, namedView, localSteps = []}: FixtureOptions) {
  const scratchParent = fileURLToPath(new URL('../../../_build/rest-public/', import.meta.url));
  await mkdir(scratchParent, {recursive: true});
  const exchanges: {at: number; path?: string}[] = [];
  const family = await createInstalledFamilyScenario(t, {
    scratchParent, scenario: {id}, accountConfigurationWire,
    routes: [{handle(request) {
      assert.equal(request.authorized, true);
      assert.equal(request.method, 'GET');
      assert.equal(request.pathname, '/v1/customers');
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
  const host = await composeRestSourceHost({connectorRoot: outputRoot});
  const client = await openRestFixture(t, family, host, requestMemory).catch(async error => {
    await host.close();
    throw error;
  });
  const program = externalRestProgram(connectorId);
  const [stage] = program.stages;
  if (namedView) stage.inputs.customers.view = 'records';
  const run = await client.startSource(JSON.stringify({...program,
    stages: [{...stage, steps: [...localSteps, ...stage.steps]}],
  }), {format: 'json'});
  return {run, exchanges};
}

async function openRestFixture(t: TestContext, family: Parameters<typeof externalRestConfiguration>[0] & {
  writeProjectInput(name: string, content: string): Promise<string>;
}, host: Awaited<ReturnType<typeof composeRestSourceHost>>, requestMemory: FixtureOptions['requestMemory']) {
  const prepared = externalRestConfiguration(family, {connectorId, profileVersion: host.profileVersion});
  for (const [name, value] of Object.entries(prepared.files)) {
    await family.writeProjectInput(name, JSON.stringify(value));
  }
  const {directory, sourceProfilePath} = prepared.installation;
  const environment = await generatedRestEnvironment(host, sourceProfilePath);
  await adoptHttpsSiteForTest({directory, environment, artifactDirectory: host.artifactDirectory,
    profile: prepared.files['rest-source.json'], site: prepared.files['rest-site.json'], siteFile: 'rest-site.json',
    realization: 'row-source-acquired', sourceConnection: `${host.registration}:${connectorId}`,
    resources: ['customers'], results: ['rows']});
  const token = randomBytes(32).toString('base64url');
  const {connect: open} = await loadComposedRestPublicHost(host.nodeEntry);
  return connectFixture(t, {
    directory, resolveSourceSecret: async () => token,
    ...(requestMemory === undefined ? {} : {requestMemory}),
  }, open, host.close);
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

test('the public REST Source sends the original cursor on the next page', async t => {
  const second = {...row, id: 'second'};
  const {run, exchanges} = await start(t, 'rest-multiple-pages', {namedView: true, response: attempt => ({
    status: 200,
    body: JSON.stringify({data: [attempt === 1 ? row : second],
      next_cursor: attempt === 1 ? 'page-2' : null}),
  })});
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [row, second]);
  assert.deepEqual(exchanges.map(exchange => exchange.path), ['/v1/customers', '/v1/customers?after=page-2']);
});

test('the public REST Source reads all pages before local filtering, ordering and limiting', async t => {
  const omitted = {id: 'z', amount: 1, note: 'below the threshold'};
  const first = {id: 'a', amount: 4, note: 'first page'};
  const winner = {id: 'm', amount: 7, note: 'second page'};
  const {run, exchanges} = await start(t, 'rest-residual-order-and-limit', {
    namedView: true,
    localSteps: [
      {filter: 'amount >= 3'},
      {assert_rows: {unique_by: ['id']}},
      {sort: [{id: 'desc'}]},
      {take: 1},
    ],
    response: attempt => ({
      status: 200,
      body: JSON.stringify(attempt === 1
        ? {data: [omitted, first], next_cursor: 'page-2'}
        : {data: [winner], next_cursor: null}),
    }),
  });
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [winner]);
  assert.deepEqual(exchanges.map(exchange => exchange.path),
    ['/v1/customers', '/v1/customers?after=page-2']);
});

test('the public REST Source rejects an oversized second page before a third send', async t => {
  const body = smallReply().body.padEnd(257, ' ');
  assert.equal(Buffer.byteLength(body), 257);
  const {run, exchanges} = await start(t, 'rest-actual-limit', {
    response: attempt => ({status: 200, body: attempt === 1
      ? JSON.stringify({data: [row], next_cursor: 'page-2'}) : body}),
  });
  const outcome = await expectRun(run, 'failed');
  assert.equal(outcome.result_available, false);
  assert.deepEqual(exchanges.map(exchange => exchange.path), ['/v1/customers', '/v1/customers?after=page-2']);
});

async function startSlack(t: TestContext, {largeCeiling = false, retry = false} = {}) {
  const {installedSlackFixture} = await import('../../../adapters/connectors/slack/test/installed-slack.fixture.mjs');
  const fixture = await installedSlackFixture(t);
  const times: number[] = [];
  fixture.state.beforeResponse = (_request, response) => {
    times.push(performance.now());
    if (retry && fixture.state.requests.length === 3) {
      response.writeHead(429, {'content-type': 'application/json', 'retry-after': '1'});
      response.end(JSON.stringify({ok: false, error: 'ratelimited'}));
      // The fixture normally selects its body by physical occurrence.
      fixture.state.pages.splice(1, 0, null);
    }
  };
  if (largeCeiling) {
    Object.assign(fixture.profile.limits, {maxPages: 100, maxResponseBytes: 1_000_000,
      maxTotalResponseBytes: 100_000_000, maxTotalRows: 100});
  }
  // Below the 100 MB raw response-prefix allocation of the fixed recipe.
  const client = await connectSourceSite(t, fixture, 'slack', 'users',
    largeCeiling ? slackCatalogMemory : undefined, 'Local');
  const program = externalRestProgram('workspace');
  program.stages[0].inputs.customers.resource = 'users';
  program.stages[0].steps[0].select = ['id', 'name'];
  program.stages[0].results.rows.fields = ['id', 'name'];
  const run = await client.startSource(JSON.stringify(program), {format: 'json'});
  return {run, requests: fixture.state.requests, times};
}

test('the public Slack users Source honors Retry-After on the identical second page', async t => {
  const {run, requests, times} = await startSlack(t, {retry: true});
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [{id: 'U1', name: 'one'}, {id: 'U2', name: 'two'}]);
  assert.deepEqual(requests.map(request => [request.method, request.path]), [
    ['POST', '/api/auth.test'],
    ['GET', '/api/users.list?limit=10'],
    ['GET', '/api/users.list?limit=10&cursor=opaque%2B%2F%3D%20cursor'],
    ['GET', '/api/users.list?limit=10&cursor=opaque%2B%2F%3D%20cursor'],
  ]);
  assert(times[3] - times[2] >= 1000, 'the repeated cursor observed Retry-After');
});

test('the public Slack users Source fits a small input beneath large configured ceilings', async t => {
  const {run, requests} = await startSlack(t, {largeCeiling: true});
  await expectRun(run, 'succeeded');
  assert.deepEqual(await run.result('rows').all(), [{id: 'U1', name: 'one'}, {id: 'U2', name: 'two'}]);
  assert.equal(requests.length, 3);
});

type SiteListFixture = Readonly<{
  root: string;
  profile: {connectorId: string};
  site: object;
  state: {secret: string};
  load(): Promise<Readonly<{environmentWire: string; close(): unknown}>>;
}>;

async function readInstalledList(t: TestContext, fixture: SiteListFixture, connector: string, resource: string, fields: string[],
requestMemory?: EmbeddedHostInstallation['requestMemory'], entrance: 'Local' | 'HTTPS' = 'Local') {
  const client = await connectSourceSite(t, fixture, connector, resource, requestMemory, entrance);
  const program = externalRestProgram(fixture.profile.connectorId);
  program.stages[0].inputs.customers.resource = resource;
  program.stages[0].steps[0].select = fields;
  program.stages[0].results.rows.fields = fields;
  const run = await client.startSource(JSON.stringify(program), {format: 'json'});
  await expectRun(run, 'succeeded');
  return run.result('rows').all();
}

async function connectSourceSite(t: TestContext, fixture: SiteListFixture, connector: string,
  resource: string, requestMemory: EmbeddedHostInstallation['requestMemory'], entrance: 'Local' | 'HTTPS') {
  const directory = join(fixture.root, 'public-state');
  const loaded = await fixture.load();
  const environment = loaded.environmentWire;
  await loaded.close();
  const realization = 'row-source-acquired';
  const currentAccount = await adoptHttpsSiteForTest({directory, profile: fixture.profile, site: fixture.site,
    environment, realization, sourceConnection: `${connector}:${fixture.profile.connectorId}`,
    resources: [resource], results: ['rows']});
  const physical = {resolveSourceSecret: async () => fixture.state.secret,
    ...(requestMemory === undefined ? {} : {requestMemory})};
  if (entrance === 'Local') return connectFixture(t, {directory, ...physical});
  const certRoot = join(dirname(directory), 'public-host-tls');
  await mkdir(certRoot, {recursive: true});
  const {key, cert, ca} = await fixtureCertificates(certRoot);
  const host = await openInstalledRemoteHttpHost({directory,
    authenticate: value => value === 'Bearer source-list-fixture' ? 'operator' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization,
      currentAccount: principal => principal === 'operator' ? currentAccount : undefined},
    ...physical,
  });
  const defaults = getCACertificates('default');
  setDefaultCACertificates([...defaults, ca.toString('utf8')]);
  const server = createServer({key, cert}, host.handler);
  let client: Awaited<ReturnType<typeof connectRemote>> | undefined;
  t.after(async () => {
    try {
      await client?.close();
    } finally {
      server.closeAllConnections();
      await new Promise<void>(resolve => server.close(() => resolve()));
      try { assert.deepEqual(await host.close(), {pending: false}); }
      finally { setDefaultCACertificates(defaults); }
    }
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const address = server.address();
  assert(address && typeof address !== 'string');
  client = await connectRemote({mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`,
    token: 'source-list-fixture', durability: 'durable'});
  return client;
}

for (const entrance of ['Local', 'HTTPS'] as const) {
  test(`the public ${entrance} Notion users Source follows the continuation flag and projects person email`, async t => {
    const fixture = await installedNotionFixture(t);
    const rows = await readInstalledList(t, fixture, 'notion', 'users', ['id', 'email'], undefined, entrance);
    assert.deepEqual(rows, [{id: 'U1', email: 'one@example.test'}, {id: 'U2', email: null}]);
    assert.deepEqual(fixture.state.requests.map(request => [request.method, request.path, request.notionVersion]), [
      ['GET', '/v1/users?page_size=10', '2026-03-11'],
      ['GET', '/v1/users?page_size=10&start_cursor=opaque%2B%2F%3D%20cursor', '2026-03-11'],
    ]);
  });
}

function rateLimitedSlackCatalog(fixture: Awaited<ReturnType<typeof installedSlackChannelsFixture>>) {
  Object.assign(fixture.profile.limits, {maxPages: 100, maxResponseBytes: 1_000_000,
    maxTotalResponseBytes: 100_000_000, maxTotalRows: 100});
  const observations: number[] = [];
  fixture.state.beforeResponse = (_request, response) => {
    observations.push(performance.now());
    if (fixture.state.requests.length === 3) {
      response.writeHead(429, {'content-type': 'application/json', 'retry-after': '1'});
      response.end(JSON.stringify({ok: false, error: 'ratelimited'}));
      fixture.state.pages.splice(1, 0, null);
    }
  };
  return () => {
    assert.deepEqual(fixture.state.requests.map(request => request.method), ['POST', 'GET', 'GET', 'GET']);
    assert.equal(fixture.state.requests[3].path, fixture.state.requests[2].path);
    assert(observations[3] - observations[2] >= 1000, 'the repeated cursor observed Retry-After');
  };
}
const slackCatalogMemory = {retainedBytes: 95_000_000, executionBytes: 256_000_000};

for (const [title, entrance] of [
  ['the public Slack catalog sends the configured filters and follows the generated channels cursor', 'Local'],
  ['the public HTTPS Slack catalog retries the same authorized cursor', 'HTTPS'],
] as const) {
  test(title, async t => {
    const fixture = await installedSlackChannelsFixture(t);
    const assertRetry = rateLimitedSlackCatalog(fixture);
    assert.deepEqual(await readInstalledList(t, fixture, 'slack', 'channels', ['id', 'name'], slackCatalogMemory, entrance), [
      {id: 'C1', name: 'one'}, {id: 'C2', name: 'two'},
    ]);
    const requests = fixture.state.requests.map(request => new URL(request.path!, fixture.scope.resourceOrigin));
    assert.deepEqual(requests.map(request => request.pathname), [
      '/api/auth.test', '/api/conversations.list', '/api/conversations.list', '/api/conversations.list',
    ]);
    assert.deepEqual(requests.slice(1).map(request => [
      request.searchParams.get('types'), request.searchParams.get('exclude_archived'),
      request.searchParams.get('limit'), request.searchParams.get('cursor'),
    ]), [
      ['public_channel,private_channel', 'false', '10', null],
      ['public_channel,private_channel', 'false', '10', 'opaque+/= cursor'],
      ['public_channel,private_channel', 'false', '10', 'opaque+/= cursor'],
    ]);
    assertRetry();
  });
}

test('the public Slack conversations Source keeps direct conversations in its generated catalog', async t => {
  const fixture = await installedSlackChannelsFixture(t, {resource: 'conversations'});
  fixture.state.pages = [
    {ok: true, channels: [{id: 'D1', is_im: true, user: 'U1'}], response_metadata: {next_cursor: 'direct'}},
    {ok: true, channels: [{id: 'G1', is_mpim: true}], response_metadata: {next_cursor: ''}},
  ];
  const assertRetry = rateLimitedSlackCatalog(fixture);
  assert.deepEqual(await readInstalledList(t, fixture, 'slack', 'conversations',
    ['id', 'kind', 'user'], slackCatalogMemory), [
    {id: 'D1', kind: 'im', user: 'U1'}, {id: 'G1', kind: 'mpim', user: null},
  ]);
  const requests = fixture.state.requests.map(request => new URL(request.path!, fixture.scope.resourceOrigin));
  assert.deepEqual(requests.map(request => request.pathname), [
    '/api/auth.test', '/api/conversations.list', '/api/conversations.list', '/api/conversations.list',
  ]);
  assert.deepEqual(requests.slice(1).map(request => request.searchParams.get('types')),
    Array(3).fill('public_channel,private_channel,mpim,im'));
  assert.deepEqual(requests.slice(1).map(request => request.searchParams.get('cursor')), [null, 'direct', 'direct']);
  assertRetry();
});
