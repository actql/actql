import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir, userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import * as generatedCommon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from
  '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {openInstalledRemoteHttpHost} from '../../../host-node/embedded-local.mjs';
import {createInstalledConnectorTable, loadInstalledConnectorModule} from '../../../host-node/installed-connectors.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {connect} from '../../../../packages/sdk/index.mjs';
import {INSTALLED_SALESFORCE_SITE_VERSION} from '../host/installed-salesforce-site.mjs';
import {INSTALLED_SALESFORCE_SOURCE_VERSION, publishInstalledSalesforceSource} from '../host/installed-salesforce-source.mjs';
import type {ResourceDiscoveryHandler} from '../../../host-node/in-process-client.mjs';
import {openSalesforceEffectSiteFixture} from
  './salesforce-effect-site.fixture.mjs';

type Publish = Parameters<typeof publishInstalledSalesforceSource>[1];
type DiscoveryOptions = {changes?: Record<string, unknown>; readable?: string[];
  resources?: string[]; connectorId?: string};
const commonMoon = generatedCommon as typeof generatedCommon & Parameters<typeof openSalesforceEffectSiteFixture>[1]['commonMoon'];
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce & Publish['providerMoon'];
const owner = userInfo().username;
const runtimeBundleCid = `sha256:${createHash('sha256').update(await readFile(new URL(
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url))).digest('hex')}`;
const resolveSecret = async () => 'test-only-secret';

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

// A public Client Host serving discovery for one installed local org. The
// account configuration allows reading Test_Record__c only.
async function discoveryHost(t: TestContext) {
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon, runInvocationCid: cid('1'), dispatchRequestCid: cid('2')});
  const root = await mkdtemp(join(tmpdir(), 'actql-salesforce-discovery-'));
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
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'server.key', '-out', 'server.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
  const key = await readFile(join(root, 'server.key'));
  const cert = await readFile(join(root, 'server.crt'));
  setDefaultCACertificates([...defaultCertificates, cert.toString('utf8')]);
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}));
  await writeFile(join(root, 'org-ca.crt'), org.credential.ca as string | Buffer);
  const profilePath = join(root, 'salesforce-site.json');
  const profile = {
    version: INSTALLED_SALESFORCE_SITE_VERSION, apiVersion: 'v62.0',
    cliAlias: 'actql-test', cliUsername: 'user@example.test',
    connectionRevision: 'connection-revision-a',
    credentialAuthorityId: 'host-authority', credentialKeyId: 'host-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    environment: 'test', instanceOrigin: org.origin,
    journalRoot: join(root, 'journal'), orgId: org.orgId, siteGeneration: 1,
    siteKey: 'salesforce-site', namespaceId: 'namespace-a',
    caPath: join(root, 'org-ca.crt')};
  const accountConfiguration = (readable: readonly string[]) => canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'discovery-account',
    entries: [{entry_id: 'records-read', outcome: 'allow', exclusions: [],
      principal: {all: true},
      connection: {any_of: [`salesforce:${org.orgId}`]},
      resource: {any_of: [...readable].sort()},
      operation: {any_of: ['read']}}]});
  const state = join(root, 'state');
  const sourceProfilePath = join(root, 'source-profile.json');
  const generationPath = join(root, 'generation.json');
  const targets = ['Test_Record__c', 'Missing__c'];
  const authorization = {accountConfiguration: canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'discovery-host-account',
    entries: [{entry_id: 'run-read', outcome: 'allow', exclusions: [],
      principal: {all: true}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['run']}, operation: {any_of: ['read']}}],
  })};
  const configure = async ({changes = {}, readable = ['Test_Record__c', 'Missing__c', 'Contact'],
    resources = targets, connectorId = 'crm-main'}: DiscoveryOptions = {}) => {
    await writeFile(profilePath, JSON.stringify({...profile, ...changes}));
    const source = {version: INSTALLED_SALESFORCE_SOURCE_VERSION, siteProfilePath: profilePath,
      publicationPath: generationPath, connectorId, resources,
      accountConfigurationWire: accountConfiguration(readable)};
    await writeFile(sourceProfilePath, JSON.stringify(source));
    return source;
  };
  const publish = async (options?: DiscoveryOptions, principalId = owner) => {
    const source = await configure(options);
    const published = await publishInstalledSalesforceSource(source, {root: state, principalId,
      moon: commonMoon, providerMoon: salesforceMoon, runtimeBundleCid, resolveSecret});
    const views = published.declared.source_views.map(body => JSON.parse(body));
    const declaration = published.declared as typeof published.declared &
      {views: readonly {resource: string; source_ref: string; view_cid: string}[]};
    const queryAliases = declaration.views.map(view => ({name: `crm_main.${view.resource}`,
      sourceRef: view.source_ref, sourceViewContractCid: view.view_cid,
      schemaContractCid: views.find(body => body.contract_cid === view.view_cid).output.schema.cid}));
    await writeFile(sourceProfilePath, JSON.stringify({...source, queryAliases}));
    return published;
  };
  const open = async (options?: DiscoveryOptions,
    connectorTable?: Parameters<typeof openInstalledRemoteHttpHost>[0]['connectorTable']) => {
    if (options !== undefined) await configure(options);
    const installed = await openInstalledRemoteHttpHost({directory: state, sourceProfilePath, connectorTable,
      resolveSourceSecret: resolveSecret, authorization,
      authenticate: header => ({'Bearer owner-token': owner,
        'Bearer other-token': 'other-principal'})[header as 'Bearer owner-token' | 'Bearer other-token']});
    const server = createServer({key, cert}, installed.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    let closed = false;
    const close = async () => {
      if (closed) return;
      server.closeAllConnections();
      await new Promise<void>(resolve => server.close(() => resolve()));
      await installed.close();
      closed = true;
    };
    closers.push(close);
    const client = (token: string) => connect({mode: 'remote', durability: 'durable',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token});
    return {client, close};
  };
  return {org, open, publish, configure, generationPath, connection: `salesforce:${org.orgId}`};
}

type StartupError = Error & {code: string; primaryFailure?: {code: string};
  cleanupHandle?: {retry(): Promise<{pending: boolean}>}};
async function rejectsStartup(start: Promise<unknown>, code: string) {
  let failure: StartupError | undefined;
  await assert.rejects(start, error => {
    failure = error as StartupError;
    return failure.code === 'InstalledHostInitializationFailed' && failure.primaryFailure?.code === code;
  });
  if (failure?.cleanupHandle !== undefined) assert.equal((await failure.cleanupHandle.retry()).pending, false);
}

test('public Client discovers, inspects and previews a published org',
  async t => {
    const host = await discoveryHost(t);
    const before = host.org.seen.length;
    await rejectsStartup(host.open({}), 'SalesforcePublicationMissing');
    assert.equal(host.org.seen.length, before);
    const published = await host.publish();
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
  const edited = JSON.parse(await readFile(host.generationPath, 'utf8'));
  edited.catalog_cid = cid('f');
  await writeFile(host.generationPath, JSON.stringify(edited));
  await rejectsStartup(host.open(), 'ForeignSalesforceDeclaration');
  assert.equal(host.org.seen.length, requests);
});

test('a generation of another Site installation never becomes current discovery', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const requests = host.org.seen.length;
  for (const changes of [
    {namespaceId: 'namespace-other'}, {environment: 'staging'}, {siteKey: 'other-site'},
    {siteGeneration: 99}, {connectionRevision: 'connection-revision-b'},
    {instanceOrigin: 'https://127.0.0.1:1'}, {orgId: '00D000000000009EAA'},
  ]) {
    await rejectsStartup(host.open({changes}), 'ForeignSalesforceDeclaration');
  }
  assert.equal(host.org.seen.length, requests);
});

test('a foreign principal is refused at generation restore and at discovery', async t => {
  const host = await discoveryHost(t);
  const principalId = `${owner}-other`;
  const foreign = await host.publish(undefined, principalId);
  const beforeRestore = host.org.seen.length;
  await rejectsStartup(host.open(), 'ForeignSalesforceDeclaration');
  assert.equal(host.org.seen.length, beforeRestore);

  const published = await host.publish();
  assert.notEqual(published.declared.observationCid, foreign.declared.observationCid);
  const registration = installedConnectors.find(entry => entry.registration === 'salesforce');
  assert.ok(registration?.source);
  const original = await loadInstalledConnectorModule(registration);
  let discovery: ResourceDiscoveryHandler | undefined;
  // Capture the real discovery service to check its principal gate after
  // the installed HTTP Host's earlier connection gate.
  const table = createInstalledConnectorTable([{...registration, source: {
    ...registration.source,
    load: () => ({...original, async load(...args: unknown[]) {
      const installed = await original.load(...args) as {discovery: ResourceDiscoveryHandler};
      discovery = installed.discovery;
      return installed;
    }}),
  }}]);
  const beforeDiscovery = host.org.seen.length;
  await host.open(undefined, table);
  const handler = discovery;
  assert.ok(handler);
  const scope = {principalId, resourceConnection: host.connection};
  await assert.rejects(async () => handler({operation: 'resources',
    request: {...scope, query: '', limit: 100}}), {code: 'ResourceDiscoveryDenied'});
  await assert.rejects(async () => handler({operation: 'resource-inspect',
    request: {...scope, resource: 'Test_Record__c', maxBytes: 10000}}),
  {code: 'ResourceDiscoveryDenied'});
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
  await assert.rejects(host.publish({readable: ['Other_Object__c']}), {code: 'SalesforceCatalogDescribeNotAuthorized'});
  assert.equal(host.org.seen.length, requests);
});

test('a published generation is checked against the current targets and canonical bytes', async t => {
  const host = await discoveryHost(t);
  await host.publish();
  const body = await readFile(host.generationPath, 'utf8');
  await rejectsStartup(host.open({resources: ['Test_Record__c']}), 'SalesforcePublicationTargetMismatch');
  await rejectsStartup(host.open({connectorId: 'crm-other'}), 'SalesforcePublicationTargetMismatch');
  await host.configure();
  await writeFile(host.generationPath, JSON.stringify(JSON.parse(body), null, 2));
  await rejectsStartup(host.open(), 'InvalidSalesforcePublication');
  await writeFile(host.generationPath, body);
  const reopened = await host.open();
  await reopened.close();
  await rm(host.generationPath);
  await rejectsStartup(host.open(), 'SalesforcePublicationMissing');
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
