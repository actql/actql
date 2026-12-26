import {adoptSalesforceReadSiteForTest, salesforceReadProfile} from './adopted-salesforce-source-adoption.fixture.mjs';
import assert from 'node:assert/strict';
import {mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {connect as connectLocal} from '@actql/node';
import {publishSource} from '@actql/local-node';
import type {Client} from '../../../../packages/sdk/index.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment, type FixtureSourceDeclaration}
  from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {numberProgram, openAdoptedSalesforceHttps, salesforceSourceRealization}
  from './adopted-salesforce-source.fixture.mjs';
import {openSalesforceEffectSiteFixture} from './salesforce-effect-site.fixture.mjs';

type CompletedCheck = Extract<Awaited<ReturnType<Client['check']>>, {outcome: 'completed'}>;
type SiteFixture = NonNullable<Parameters<typeof openSalesforceEffectSiteFixture>[1]>;
type DiscoveryOptions = {changes?: Record<string, unknown>; readable?: string[];
  resources?: string[]; connectorId?: string; principal?: string};
type PublicationOptions = DiscoveryOptions & {visibleAliases?: boolean};
type PublishedDeclaration = Omit<FixtureSourceDeclaration, 'view_bodies'> & Readonly<{
  source_views: readonly string[];
  observationCid: string;
}>;
const owner = userInfo().username;
const resolveSecret = async () => 'test-only-secret';

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

// Both public transports borrow the same adopted Salesforce publication.
async function discoveryHost(t: TestContext, orgOptions: Pick<SiteFixture, 'numberFields' | 'writableObjects' | 'storedRecords' | 'idSortable' | 'storedOrder' | 'onDescribe' | 'onQuery'> = {}) {
  const org = await openSalesforceEffectSiteFixture(t, orgOptions);
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-salesforce-discovery-'));
  const closers: (() => Promise<void>)[] = [];
  const defaultCertificates = getCACertificates('default');
  t.after(async () => {
    for (const close of closers.reverse()) await close();
    setDefaultCACertificates(defaultCertificates);
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      t.diagnostic(`Retained Salesforce discovery fixture: ${root}`);
    } else {
      await rm(root, {recursive: true, force: true});
    }
  });
  const {key, cert, ca} = await fixtureCertificates(root);
  setDefaultCACertificates([...defaultCertificates, ca.toString('utf8')]);
  const profilePath = join(root, 'salesforce-site.json');
  const profile = {...JSON.parse(await readFile(org.profilePath, 'utf8')),
    journalRoot: join(root, 'journal')};
  const accountConfiguration = (readable: readonly string[]) => canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'discovery-account',
    entries: [{entry_id: 'records-read', outcome: 'allow', exclusions: [],
      principal: {all: true},
      connection: {any_of: [`salesforce:${org.orgId}`]},
      resource: {any_of: [...readable].sort()},
      operation: {any_of: ['read']}}]});
  const sourceProfilePath = join(root, 'source-profile.json');
  const generationPath = join(root, 'generation.json');
  const targets = ['Test_Record__c', 'Missing__c'];
  const sourceConnection = `salesforce:${org.orgId}`;
  let readableResources = ['Test_Record__c', 'Missing__c', 'Contact'];
  let adopted: {directory: string; account: Buffer} | undefined;
  let principal = owner;
  let queryAliases: readonly object[] = [];
  let environment: string;
  const configure = async ({changes = {}, readable = ['Test_Record__c', 'Missing__c', 'Contact'],
    resources = targets, connectorId = 'crm-main', principal: selectedPrincipal = owner}: DiscoveryOptions = {}) => {
    adopted = undefined;
    principal = selectedPrincipal;
    readableResources = readable;
    await writeFile(profilePath, JSON.stringify({...profile, ...changes}));
    const source = {version: 'actql-installed-salesforce-source/0.1', ...salesforceReadProfile, siteProfilePath: profilePath,
      publicationPath: generationPath, connectorId, resources, queryAliases,
      accountConfigurationWire: accountConfiguration(readable)};
    await writeFile(sourceProfilePath, JSON.stringify(source));
    return source;
  };
  const publish = async (options: PublicationOptions = {}) => {
    queryAliases = [];
    const source = await configure(options);
    const published = await publishSource({sourceProfilePath, directory: join(root, 'publication'),
      resolveSourceSecret: resolveSecret}) as {declared: PublishedDeclaration};
    const {declared} = published;
    if (options.visibleAliases !== false) {
      const [view, other] = declared.source_views.map(wire => JSON.parse(wire));
      assert(view !== undefined && other === undefined, 'The fixture publishes one selectable Resource');
      queryAliases = [{name: 'crm_main.Test_Record__c', sourceRef: 'connector://crm-main/Test_Record__c#records',
        sourceViewContractCid: view.contract_cid, schemaContractCid: view.output.schema.cid}];
    }
    await writeFile(sourceProfilePath, JSON.stringify({...source, queryAliases}));
    const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
    environment = declaredSourceFixtureEnvironment(base, {...declared, view_bodies: declared.source_views}).wire;
    return published;
  };
  await configure();
  const adopt = async () => {
    if (adopted !== undefined) return adopted;
    const directory = join(await mkdtemp(join(root, 'adopted-')), 'host');
    const site = JSON.parse(await readFile(profilePath, 'utf8'));
    const profile = JSON.parse(await readFile(sourceProfilePath, 'utf8'));
    const account = await adoptSalesforceReadSiteForTest({directory, profile, site, environment,
      realization: salesforceSourceRealization, sourceConnection, resources: readableResources, results: ['rows'],
      siteFile: basename(profilePath), principal});
    adopted = {directory, account};
    return adopted;
  };
  const open = async (options?: DiscoveryOptions) => {
    if (options !== undefined) await configure(options);
    const {directory, account} = await adopt();
    let currentAccount = account;
    const installed = await openAdoptedSalesforceHttps({directory,
      resolveSourceSecret: resolveSecret, authorization: {principal: owner, connection: 'cli',
        realization: salesforceSourceRealization, currentAccount: principal => principal === owner ? currentAccount : undefined},
      authenticate: header => header === 'Bearer owner-token' ? owner
        : header === 'Bearer other-token' ? 'other-principal' : undefined}, {key, cert});
    closers.push(installed.close);
    return {...installed, replaceCurrentAccount(next: (account: Buffer) => Buffer) {
      currentAccount = next(account);
    }};
  };
  return {org, open, publish, configure, generationPath, sourceProfilePath, connection: sourceConnection, adopt,
    async connectLocal() {
      const {directory} = await adopt();
      return connectLocal({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory, resolveSourceSecret: resolveSecret}});
    }};
}

test('public Client discovers, inspects and previews a published org',
  async t => {
    const host = await discoveryHost(t);
    const before = host.org.seen.length;
    const published = await host.publish();
    const publication = await readFile(host.generationPath);
    const afterPublish = host.org.seen.length;
    await rm(host.generationPath);
    await assert.rejects(host.adopt(), {code: 'ENOENT'});
    assert.equal(host.org.seen.length, afterPublish);
    await writeFile(host.generationPath, publication);
    const {client: connectAs} = await host.open();
    const client = await connectAs('owner-token');
    t.after(() => client.close());
    // The publication described exactly its targets: no listing.
    assert.deepEqual(host.org.seen.slice(before).map(item => item.path), [
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/sobjects/Missing__c/describe']);
    const listing = await client.resources(host.connection);
    assert.equal(listing.observationCid, published.declared.observationCid);
    assert.deepEqual(listing.resources, [
      {name: 'Test_Record__c', outcome: 'described'},
      {name: 'Missing__c', outcome: 'not_found'}]);
    assert.equal(listing.snapshotComplete, false);
    assert.equal(listing.resultTruncated, false);
    assert.deepEqual((await client.resources(host.connection, {limit: 1})).resources,
      [{name: 'Test_Record__c', outcome: 'described'}]);
    assert.equal((await client.resources(host.connection, {limit: 1})).resultTruncated, true);
    assert.deepEqual((await client.resources(host.connection, {query: 'missing'})).resources,
      [{name: 'Missing__c', outcome: 'not_found'}]);
    const inspected = await client.inspectResource(host.connection,
      'Test_Record__c');
    assert.equal(inspected.status, 'ready');
    assert.deepEqual((inspected.summary as {fields: {name: string}[]}).fields.map(field => field.name).sort(),
      ['External_Key__c', 'Id', 'Name']);
    // A published name the org did not find and a readable Resource the
    // publication did not target are different answers; a targeted
    // publication is not a cut-off listing.
    assert.equal((await client.inspectResource(host.connection,
      'Missing__c')).reason, 'not_found');
    assert.equal((await client.inspectResource(host.connection,
      'Contact')).reason, 'not_observed');
    const describes = host.org.seen.length;
    const fetchFromHost = globalThis.fetch;
    let peekRowsWire: unknown;
    const wire = t.mock.method(globalThis, 'fetch', async (...args: Parameters<typeof fetch>) => {
      const response = await fetchFromHost(...args);
      const request = args[0];
      if (request instanceof URL && request.pathname === '/actql/client/0.1/resource-peek') {
        peekRowsWire = (await response.clone().json() as {rowsJson?: unknown}).rowsJson;
      }
      return response;
    });
    const preview = await client.peekResource(host.connection,
      'Test_Record__c', {fields: ['Id', 'Name'], maxRows: 2}).finally(() => wire.mock.restore());
    const expectedRows = [
      {Id: 'a00000000000001', Name: 'record-1'},
      {Id: 'a00000000000002', Name: 'record-2'},
    ];
    assert.equal(peekRowsWire, JSON.stringify(expectedRows));
    assert.deepEqual(preview.rows, expectedRows);
    assert.equal(preview.limited, true);
    // Listing and inspection read nothing; the preview described its
    // Resource twice (plan and recheck) and queried once.
    assert.deepEqual(host.org.seen.slice(describes).map(item =>
      item.path!.split('?')[0]), [
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/query']);
    // Another principal, an unknown connection and an unconfigured
    // Resource are refused before any provider request.
    const requests = host.org.seen.length;
    await assert.rejects(connectAs('other-token'), {code: 'ClientConnectionDenied'});
    await assert.rejects(client.resources('salesforce:00D000000000009EAA'),
      {code: 'ResourceConnectionNotFound'});
    await assert.rejects(client.peekResource(host.connection, 'Account',
      {fields: ['Id']}), {code: 'ResourcePeekDenied'});
    await assert.rejects(client.inspectResource(host.connection, 'Account'),
      {code: 'ResourceDiscoveryDenied'});
    assert.equal(host.org.seen.length, requests);
  });

test('public Peek reads an authorized Contact outside the adopted Salesforce Catalog without opening a Run', async t => {
  const host = await discoveryHost(t, {writableObjects: ['Contact']});
  const published = await host.publish();
  const {directory} = await host.adopt();
  const database = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  t.after(() => database.close());
  const saved = database.prepare(
    "SELECT count(*) AS count FROM actql_records WHERE namespace IN ('client_runs', 'client_submitted_intents')");
  assert.equal(saved.get()?.count, 0);

  const local = await host.connectLocal();
  const check = async (client: Client) => {
    const catalog = await client.resources(host.connection);
    assert.equal(catalog.observationCid, published.declared.observationCid);
    assert.deepEqual(catalog.resources.map(({name}) => name), ['Test_Record__c', 'Missing__c']);
    assert.equal((await client.inspectResource(host.connection, 'Contact')).reason, 'not_observed');
    const before = host.org.seen.length;
    const peek = await client.peekResource(host.connection, 'Contact', {fields: ['Id'], maxRows: 2});
    assert.equal(peek.resourceConnection, host.connection);
    assert.equal(peek.resource, 'Contact');
    assert.deepEqual(peek.fields, ['Id']);
    assert.deepEqual(peek.rows, [{Id: 'a00000000000001'}, {Id: 'a00000000000002'}]);
    assert.equal(peek.limited, true);
    assert.match(peek.observationCid, /^sha256:[0-9a-f]{64}$/u);
    assert.notEqual(peek.observationCid, catalog.observationCid);
    assert.deepEqual(host.org.seen.slice(before).map(({method, path, authorization}) => {
      const target = new URL(path!, 'https://localhost');
      assert.equal(method, 'GET');
      assert.equal(authorization, 'Bearer test-only-secret');
      return [target.pathname, target.searchParams.get('q')];
    }), [
      ['/services/data/v62.0/sobjects/Contact/describe', null],
      ['/services/data/v62.0/sobjects/Contact/describe', null],
      ['/services/data/v62.0/query', 'SELECT Id FROM Contact LIMIT 2'],
    ]);
    assert.equal(saved.get()?.count, 0);
  };
  try { await check(local); }
  finally { await local.close(); }

  const installed = await host.open();
  const remote = await installed.client('owner-token');
  try {
    await check(remote);
    installed.replaceCurrentAccount(wire => {
      const account = JSON.parse(wire.toString('utf8'));
      account.entries = account.entries.filter((entry: {entry_id: string}) => !entry.entry_id.startsWith('vendor-'));
      return Buffer.from(canonicalJson(account));
    });
    const before = host.org.seen.length;
    await assert.rejects(remote.peekResource(host.connection, 'Contact', {fields: ['Id']}), {code: 'ResourcePeekDenied'});
    assert.equal(host.org.seen.length, before);
    assert.equal(saved.get()?.count, 0);
  } finally {
    await remote.close();
    await installed.close();
  }
});

test('public Peek retains Resource and row bounds and orders only a sortable Id', async t => {
  const host = await discoveryHost(t, {idSortable: true, storedOrder: [3, 1, 2]});
  await host.publish();
  const local = await host.connectLocal();
  try {
    const original = host.org.seen.length;
    const prefix = await local.peekResource(host.connection, 'Test_Record__c', {fields: ['Name', 'Id'], maxRows: 2});
    assert.deepEqual(prefix.rows, [{Name: 'record-1', Id: 'a00000000000001'},
      {Name: 'record-2', Id: 'a00000000000002'}]);
    assert.deepEqual(prefix.fields, ['Name', 'Id']);
    assert.equal(prefix.limited, true);
    const all = await local.peekResource(host.connection, 'Test_Record__c', {fields: ['Id'], maxRows: 5});
    assert.equal(all.rows.length, 3);
    assert.equal(all.limited, false);
    assert.deepEqual(host.org.seen.slice(original).map(({path}) => decodeURIComponent(path!)), [
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/query?q=SELECT Name,Id FROM Test_Record__c ORDER BY Id LIMIT 2',
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/query?q=SELECT Id FROM Test_Record__c ORDER BY Id LIMIT 5',
    ]);
    const requests = host.org.seen.length;
    await assert.rejects(local.peekResource(host.connection, 'Test_Record__c', {fields: ['Id'], maxRows: 201}));
    await assert.rejects(local.peekResource(host.connection, 'Account', {fields: ['Id']}), {code: 'ResourcePeekDenied'});
    assert.equal(host.org.seen.length, requests);
    await assert.rejects(local.peekResource(host.connection, 'Test_Record__c', {fields: ['Missing__c']}));
    assert.deepEqual(host.org.seen.slice(requests).map(({path}) => path),
      ['/services/data/v62.0/sobjects/Test_Record__c/describe']);
  } finally { await local.close(); }
});

test('public Peek refuses a provider value of the wrong type without exposing the value', async t => {
  const host = await discoveryHost(t, {storedRecords: [{Id: 'a00000000000001', Name: 12345} as unknown as
    NonNullable<SiteFixture['storedRecords']>[number]]});
  await host.publish();
  const local = await host.connectLocal();
  try {
    const failure = await local.peekResource(host.connection, 'Test_Record__c', {fields: ['Id', 'Name']})
      .then(() => undefined, error => error);
    assert.equal(failure?.code, 'SalesforceValueViolation');
    assert.deepEqual(failure.violation ?? failure.cause?.violation, {expected_type: 'string',
      field: 'Name', kind: 'type', resource: 'Test_Record__c'});
    assert.equal(JSON.stringify(failure).includes('12345'), false);
  } finally { await local.close(); }
});

for (const phase of ['Describe', 'SOQL'] as const) {
  test(`public Peek refuses disclosure after the current Account is withdrawn during ${phase}`, async t => {
    let revoke: (() => void) | undefined;
    const host = await discoveryHost(t, {onDescribe(resource) {
      if (phase === 'Describe' && resource === 'Test_Record__c') revoke?.();
    }, onQuery() {
      if (phase === 'SOQL') revoke?.();
    }});
    await host.publish();
    const installed = await host.open();
    const client = await installed.client('owner-token');
    revoke = () => installed.replaceCurrentAccount(wire => {
      const account = JSON.parse(wire.toString('utf8'));
      account.entries = account.entries.filter((entry: {entry_id: string}) => !entry.entry_id.startsWith('vendor-'));
      return Buffer.from(canonicalJson(account));
    });
    try {
      const requests = host.org.seen.length;
      await assert.rejects(client.peekResource(host.connection, 'Test_Record__c', {fields: ['Id'], maxRows: 2}),
        {code: 'ResourcePeekDenied'});
      assert.deepEqual(host.org.seen.slice(requests).map(({path}) => path),
        phase === 'Describe' ? ['/services/data/v62.0/sobjects/Test_Record__c/describe'] : [
          '/services/data/v62.0/sobjects/Test_Record__c/describe',
          '/services/data/v62.0/sobjects/Test_Record__c/describe',
          '/services/data/v62.0/query?q=SELECT%20Id%20FROM%20Test_Record__c%20LIMIT%202',
        ]);
    } finally {
      await client.close();
      await installed.close();
    }
  });
}

test('a restarted Host restores discovery and rejects an altered static Catalog', async t => {
  const host = await discoveryHost(t);
  const published = await host.publish();
  const requests = host.org.seen.length;
  const first = await host.open();
  await first.close();
  const second = await host.open();
  const client = await second.client('owner-token');
  assert.equal((await client.resources(host.connection)).observationCid, published.declared.observationCid);
  assert.equal((await client.inspectResource(host.connection, 'Test_Record__c')).status, 'ready');
  await client.close();
  await second.close();
  const local = await host.connectLocal();
  try {
    assert.equal((await local.resources(host.connection)).observationCid, published.declared.observationCid);
    assert.equal((await local.inspectResource(host.connection, 'Test_Record__c')).status, 'ready');
  } finally { await local.close(); }
  const edited = JSON.parse(await readFile(host.generationPath, 'utf8'));
  edited.catalog_cid = cid('f');
  await writeFile(host.generationPath, JSON.stringify(edited));
  await assert.rejects(host.open({}));
  assert.equal(host.org.seen.length, requests);
});

test('a generation of another Site installation never becomes current discovery', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const requests = host.org.seen.length;
  for (const changes of [
    {namespaceId: 'namespace-other'}, {environment: 'staging'}, {siteKey: 'other-site'},
    {siteGeneration: 99}, {connectionRevision: 'connection-revision-b'},
    {apiOrigin: 'https://127.0.0.1:1'}, {orgId: '00D000000000009EAA'},
  ]) {
    await assert.rejects(host.open({changes}));
  }
  assert.equal(host.org.seen.length, requests);
});

test('a foreign principal is refused at generation restore and at discovery', async t => {
  const host = await discoveryHost(t);
  const principalId = `${owner}-other`;
  const published = await host.publish();
  const beforeDiscovery = host.org.seen.length;
  await assert.rejects(host.open({principal: principalId}));
  const installed = await host.open({});
  try {
    await assert.rejects(installed.client('other-token'), {code: 'ClientConnectionDenied'});
    const client = await installed.client('owner-token');
    try {
      assert.equal((await client.resources(host.connection)).observationCid, published.declared.observationCid);
    } finally {
      await client.close();
    }
  } finally {
    await installed.close();
  }
  assert.equal(host.org.seen.length, beforeDiscovery);
});

test('a restored generation is disclosed only under current read authority', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const requests = host.org.seen.length;
  const revoked = await host.open({readable: ['Other_Object__c']});
  const client = await revoked.client('owner-token');
  t.after(() => client.close());
  assert.deepEqual((await client.resources(host.connection)).resources, []);
  await assert.rejects(client.inspectResource(host.connection, 'Test_Record__c'), {code: 'ResourceDiscoveryDenied'});
  await assert.rejects(client.peekResource(host.connection, 'Test_Record__c', {fields: ['Id']}), {code: 'ResourcePeekDenied'});
  await assert.rejects(host.publish({readable: ['Other_Object__c']}), {code: 'ExecutionAuthorizationDenied'});
  assert.equal(host.org.seen.length, requests);
});

test('a live HTTPS Account revocation withholds the adopted Salesforce resources', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const installed = await host.open();
  const client = await installed.client('owner-token');
  t.after(() => client.close());
  assert.equal((await client.resources(host.connection)).resources.length, 2);
  const requests = host.org.seen.length;
  installed.replaceCurrentAccount(wire => {
    const account = JSON.parse(wire.toString('utf8'));
    account.entries = account.entries.filter((entry: {entry_id: string}) => !entry.entry_id.startsWith('vendor-'));
    return Buffer.from(canonicalJson(account));
  });
  assert.deepEqual((await client.resources(host.connection)).resources, []);
  await assert.rejects(client.inspectResource(host.connection, 'Test_Record__c'), {code: 'ResourceDiscoveryDenied'});
  await assert.rejects(client.peekResource(host.connection, 'Test_Record__c', {fields: ['Id']}), {code: 'ResourcePeekDenied'});
  assert.equal(host.org.seen.length, requests);
});

test('a published generation binds its targets and Catalog regardless of JSON layout', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const body = await readFile(host.generationPath, 'utf8');
  await assert.rejects(host.open({resources: ['Test_Record__c']}));
  await assert.rejects(host.open({connectorId: 'crm-other'}));
  await host.configure();
  await writeFile(host.generationPath, JSON.stringify(JSON.parse(body), null, 2));
  const reopened = await host.open();
  await rm(host.generationPath);
  const client = await reopened.client('owner-token');
  try {
    assert.equal((await client.resources(host.connection)).resources.length, 2);
  } finally {
    await client.close();
    await reopened.close();
  }
  await host.configure();
  await assert.rejects(host.adopt(), {code: 'ENOENT'});
});

test('Check hides an unconfirmed resource and discovery hides a non-disclosed target', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const first = await host.open();
  const ownerClient = await first.client('owner-token');
  const check = (resource: string) => ownerClient.check({version: 'actql/0.1', id: 'installed-resource-check',
    stages: [{id: 'read', inputs: {remote: {connector: 'crm-main', resource, view: 'records'}},
      steps: [{select: ['Id'], as: 'selected'}], results: {r: {from: 'selected', fields: ['Id']}}}],
    results: {rows: {from: {stage: 'read', result: 'r'}}}}, {kind: 'program', scope: 'bound_input'});
  const before = host.org.seen.length;
  const described = await check('Test_Record__c');
  assert.equal(described.outcome, 'completed');
  assert.equal(described.report.verdict, 'verified');
  const absent = await check('Missing__c');
  assert.equal(absent.outcome, 'completed');
  assert.equal(absent.report.verdict, 'undetermined');
  assert.deepEqual(absent.report.coverage.unresolved,
    [{boundary: 'source_resolution', reason: 'unresolved_protected'}]);
  await ownerClient.close();
  await first.close();
  const narrowed = await host.open({readable: ['Test_Record__c']});
  const client = await narrowed.client('owner-token');
  t.after(() => client.close());
  assert.deepEqual((await client.resources(host.connection)).resources,
    [{name: 'Test_Record__c', outcome: 'described'}]);
  await assert.rejects(client.inspectResource(host.connection, 'Missing__c'), {code: 'ResourceDiscoveryDenied'});
  assert.equal(host.org.seen.length, before);
});

test('published Salesforce original views explicitly supply visible query aliases for Check', async t => {
  const setup = await discoveryHost(t, {numberFields: true});
  const publication = await setup.publish({resources: ['Test_Record__c']});
  const profile = JSON.parse(await readFile(setup.sourceProfilePath, 'utf8'));
  assert.equal(profile.queryAliases.length, 1);
  const [alias] = profile.queryAliases;
  const [catalogView] = JSON.parse(publication.declared.catalog).source_views;
  assert.equal(alias.name, 'crm_main.Test_Record__c');
  assert.equal(alias.sourceRef, 'connector://crm-main/Test_Record__c#records');
  assert.equal(alias.sourceViewContractCid, catalogView.contract_cid);
  assert.match(alias.schemaContractCid, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(alias.schemaContractCid, catalogView.output.schema.cid);
  const host = await setup.open();
  const client = await host.client('owner-token');
  t.after(() => client.close());
  const before = setup.org.seen.length;
  const document = JSON.parse(numberProgram);
  document.stages[0].inputs.remote.view = 'records';
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  assert.equal(setup.org.seen.length, before);
  assert.equal(setup.org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query')).length, 0);
});

test('a Salesforce publication without explicit visible aliases remains protected at Check', async t => {
  const setup = await discoveryHost(t, {numberFields: true});
  await setup.publish({resources: ['Test_Record__c'], visibleAliases: false});
  const host = await setup.open();
  const client = await host.client('owner-token');
  t.after(() => client.close());
  const before = setup.org.seen.length;
  const document = JSON.parse(numberProgram);
  document.stages[0].inputs.remote.view = 'records';
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'undetermined');
  assert.deepEqual(checked.report.coverage.unresolved,
    [{boundary: 'source_resolution', reason: 'unresolved_protected'}]);
  assert.deepEqual(checked.report.runnable,
    {verdict: 'no', reasons: [{code: 'unresolved_protected'}]});
  assert.equal(setup.org.seen.length, before);
  assert.equal(setup.org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query')).length, 0);
});
