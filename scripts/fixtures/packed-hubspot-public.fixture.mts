// Synthetic TLS/data configuration only. Every product Owner and runtime is
// resolved from the ordinary installed Local package; no checkout overlay.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile, mkdir, mkdtemp} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {createServer} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {AddressInfo} from 'node:net';
import type {TestContext} from 'node:test';
import type {Client} from '../../packages/sdk/index.mjs';

import {hubSpotCheckEnvironment, hubSpotSchemaWire} from '../../adapters/connectors/hubspot/test/hubspot-check-environment.fixture.mjs';
import {fixtureCertificates} from '../../adapters/site-node/https-exchange-fixture.mjs';

type Host = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
type Observation = [name: string, detail: unknown];

const local = new URL('./', import.meta.resolve('@actql/local-node'));
const {canonicalJson}: typeof import('../../adapters/host-node/local-account-config.mjs') =
  await import(new URL('adapters/host-node/local-account-config.mjs', local).href);
export const expected = {id: '9007199254740993', amount: '9007199254740993.0100000000', tags: ['a', 'b']};
const properties = {results: [
  {name: 'amount', type: 'number', fieldType: 'number'},
  {name: 'tags', type: 'enumeration', fieldType: 'checkbox', options: [{value: 'a'}, {value: 'b'}]},
]};
const identityBody = '{"portalId":7,"accountType":"STANDARD"}';
const propertiesBody = JSON.stringify(properties);
const objectBody = JSON.stringify({results: [{id: expected.id, archived: false,
  properties: {amount: '9007199254740993.01', tags: 'a;b'}}]});

export async function fixture(t: TestContext, entrance: string) {
  const parent = join(process.cwd(), 'hubspot-original-roots');
  await mkdir(parent, {recursive: true});
  const root = await mkdtemp(join(parent, `public-${entrance.toLowerCase()}-`));
  const tls = await fixtureCertificates(root);
  const state = {requests: [] as {method?: string; path?: string}[], resolutions: 0};
  const provider = createServer({key: tls.key, cert: tls.cert}, (request, response) => {
    state.requests.push({method: request.method, path: request.url});
    let body;
    if (request.method === 'GET' && request.headers.authorization === 'Bearer provider-secret') {
      if (request.url === '/account-info/v3/details') body = identityBody;
      else if (request.url === '/crm/v3/properties/companies') body = propertiesBody;
      else if (request.url!.startsWith('/crm/v3/objects/companies?')) body = objectBody;
    }
    if (body === undefined) {
      response.writeHead(400, {'content-type': 'application/json'}); response.end('{}'); return;
    }
    response.writeHead(200, {'content-type': 'application/json'}); response.end(body);
  });
  let client: Client | undefined, host: Host | undefined, server: ReturnType<typeof createServer> | undefined;
  let priorCa: string[] | undefined;
  t.after(async () => {
    const failures = [];
    for (const close of [
      () => client?.close(),
      async () => {if (server?.listening) {server.closeAllConnections(); await new Promise<void>((resolve, reject) => server!.close(e => e ? reject(e) : resolve()));}},
      () => host?.close(),
      async () => {if (provider.listening) {provider.closeAllConnections(); await new Promise<void>((resolve, reject) => provider.close(e => e ? reject(e) : resolve()));}},
    ]) try {await close();} catch (error) {failures.push(error);}
    if (priorCa !== undefined) setDefaultCACertificates(priorCa);
    t.diagnostic(`Retained ordinary HubSpot original root: ${root}`);
    if (failures.length) throw new AggregateError(failures, 'HubSpotFixtureCleanupUnconfirmed');
  });
  await new Promise<void>((resolve, reject) => {provider.once('error', reject); provider.listen(0, '127.0.0.1', resolve);});
  const authority = generateKeyPairSync('ed25519');
  const credentialPrivateKeyPath = join(root, 'credential-authority.key');
  await writeFile(credentialPrivateKeyPath, authority.privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600});
  const site = {version: 'actql-installed-hubspot-site/0.1', apiOrigin: `https://127.0.0.1:${(provider.address() as AddressInfo).port}`,
    credentialAuthorityId: 'installed-hubspot', credentialKeyId: 'key', credentialPrivateKeyPath,
    environment: 'test', journalRoot: join(root, 'installed-credential-journal'), namespaceId: 'installed-hubspot',
    siteGeneration: 1, siteKey: 'installed-hubspot', tokenEnvironment: 'ACTQL_HUBSPOT_TEST_TOKEN', caPath: tls.caPath};
  const directory = join(root, 'public-host');
  const siteFile = 'installed-site.json';
  const metadataFile = 'installed-metadata.json';
  const siteProfilePath = join(directory, 'source', siteFile);
  const metadataPath = join(directory, 'source', metadataFile);
  const metadata = {version: 'actql-hubspot-read-metadata/0.1', connectorId: 'hubspot', portalId: '7',
    apiOrigin: site.apiOrigin, accountBody: Buffer.from(identityBody).toString('base64'),
    objects: [{resource: 'companies', objectType: 'companies', propertiesBody: Buffer.from(propertiesBody).toString('base64')}]};
  const accountConfigurationWire = canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'installed',
    entries: [['records', 'companies'], ['identity', 'account'], ['schema', 'properties']]
      .sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0).map(([entry_id, resource]) => ({
        entry_id, outcome: 'allow', principal: {all: true}, connection: {any_of: ['hubspot:hubspot']},
        resource: {any_of: [resource]}, operation: {any_of: ['read']}, exclusions: []}))});
  const profile = {version: 'actql-installed-hubspot-source/0.1', connectorId: 'hubspot', portalId: '7',
    resources: [{resource: 'companies', objectType: 'companies'}], metadataPath, siteProfilePath,
    metadataResources: {'hubspot:account:details': 'account', 'hubspot:properties:read': 'properties'}, accountConfigurationWire,
    // Original component's explicit test units; no normal numerical profile adoption.
    limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 20480, maxNodes: 1000, maxDepth: 20, maxProperties: 10,
      maxNameUnits: 100, maxPages: 2, maxRows: 2, maxRequests: 5, perPage: 1,
      maxColumns: 3, maxCursorBytes: 192, maxIdentityBytes: 4096, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxValueNodes: 100, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: 100, maxRowsWireDepth: 10,
      maxObjects: 2, maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128}};
  const resolveSourceSecret = async () => {state.resolutions++; return 'provider-secret';};
  const environment = await hubSpotCheckEnvironment(local, hubSpotSchemaWire);
  const snapshots = JSON.parse(environment).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  }[];
  const view = snapshots.find(value => value.source_ref === 'connector://hubspot/companies#records');
  assert(view);
  const adoptedProfile = {...profile, queryAliases: [{name: 'hubspot.companies',
    sourceRef: view.source_ref, sourceViewContractCid: view.source_view_contract_cid,
    schemaContractCid: view.carrier_schema_contract_cid}]};

  const adopter = process.env.ACTQL_TEST_HUBSPOT_SITE_ADOPTER ?? '';
  assert.ok(isAbsolute(adopter), 'The packed Source fixture requires the checkout adoption helper');
  const {adoptHttpsSiteForTest}: typeof import('./native-https-site-adoption.mjs') =
    await import(pathToFileURL(adopter).href);
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({directory, profile: adoptedProfile, site, siteFile,
    environment, realization, sourceConnection: 'hubspot:hubspot',
    resources: ['account', 'companies', 'properties'], results: ['records'],
    artifactDirectory: fileURLToPath(new URL('_build/local-runtime', local)),
    sourceInOperatorConfig: true,
    async prepareOperator(source) {
      const configPath = join(source, 'config.json');
      const config = JSON.parse(await readFile(configPath, 'utf8'));
      config.native.local.installation_files.push(metadataFile);
      config.native.local.installation_files.sort();
      await Promise.all([writeFile(configPath, canonicalJson(config)),
        writeFile(join(source, metadataFile), JSON.stringify(metadata), {flag: 'wx'})]);
    }});
  const observations: Observation[] = [];
  const observe = (name: string, detail: unknown) => {observations.push([name, detail]);};
  if (entrance === 'Local') client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, resolveSourceSecret, authorization: {observe}}});
  else {
    priorCa = getCACertificates('default'); setDefaultCACertificates([...priorCa, tls.ca.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret,
      authenticate: header => header === 'Bearer hubspot-public-test' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization,
        currentAccount: principal => principal === 'operator' ? account : undefined, observe}});
    server = createServer({key: tls.key, cert: tls.cert}, host.handler);
    await new Promise<void>((resolve, reject) => {server!.once('error', reject); server!.listen(0, '127.0.0.1', resolve);});
    client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'hubspot-public-test', durability: 'durable'});
  }
  return {root, state, client, observations, directory,
    async closeHost() {
      await client!.close();
      if (server?.listening) {server.closeAllConnections(); await new Promise<void>((resolve, reject) => server!.close(e => e ? reject(e) : resolve()));}
      await host?.close();
    }};
}
