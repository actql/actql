import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {registerHooks, syncBuiltinESMExports} from 'node:module';
import {userInfo} from 'node:os';
import https, {createServer, type RequestOptions, type Server} from 'node:https';
import type {IncomingMessage, RequestListener} from 'node:http';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test, {type TestContext} from 'node:test';
import {inspect} from 'node:util';
import * as moon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {ledgerUsageSnapshot, ledgerUsageSnapshotHasPendingResources} from '../../../host-common/ledger-usage.mjs';
import type {InventoryMember, LoadOptions} from '../../../host-node/installed-source-inventory.mjs';
import {connect as connectRemote} from '../../../../packages/sdk/index.mjs';
import type {HostLookupExecutionPolicy} from '../../../../packages/local-node/host-policy.js';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {restoreGcsSourceDeclaration} from '../host/gcs-source-declaration.mjs';
import {gcsAcceptancePrograms} from '../../../../scripts/gcs-files-content-environment.mjs';
import {selectInstalledHostEnvironment} from '../../../host-node/installed-host-policy.mjs';

// Observe the exact Ledger lent to RowRun. The loader forwards the original
// constructor and all its arguments and never supplies a replacement Ledger.
const rowRunModules = [
  new URL('../../../host-node/installed-row-run.mjs', import.meta.url).href,
  new URL('./adapters/host-node/installed-row-run.mjs', import.meta.resolve('@actql/local-node/http-host')).href,
];
const ledgerObserverKey = 'actql.test.gcs-installed-listing-ledger';
type Usage = ReturnType<typeof ledgerUsageSnapshot>;
let observeListingUsage: ((usage: () => Usage) => void) | undefined;
Object.assign(globalThis, {[Symbol.for(ledgerObserverKey)]: (usage: () => Usage) => observeListingUsage?.(usage)});
const observedRowRunModules = new Map(rowRunModules.map(rowRunModule => [rowRunModule,
  'data:text/javascript,' + encodeURIComponent(`
  import {startInstalledRowRun as start} from ${JSON.stringify(rowRunModule)};
  export * from ${JSON.stringify(rowRunModule)};
  export function startInstalledRowRun(options) {
    const owner = start(options);
    if (options.ledger !== undefined) {
      globalThis[Symbol.for(${JSON.stringify(ledgerObserverKey)})](
        () => readUsage(options.moon.clientProgramMultiCapturedLedgerUsage(options.ledger)));
    }
    return owner;
  }
  import {ledgerUsageSnapshot as readUsage} from ${JSON.stringify(new URL('../../../host-common/ledger-usage.mjs', import.meta.url).href)};
`)]));
const hook = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const observer = observedRowRunModules.get(resolved.url);
  return observer !== undefined && context.parentURL !== observer
    ? {...resolved, url: observer, shortCircuit: true} : resolved;
}});
const {loadInstalledSource, installedSourceIdentity} = await import('../../../host-node/installed-source.mjs');
const {createInstalledLoaderParent, installedFailureCode} =
  await import('../../../host-node/fixtures/installed-loader-parent.fixture.mjs');
const {connect: connectLocal} = await import('@actql/node');
const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
test.after(() => hook.deregister());

type LoaderParent = ReturnType<typeof createInstalledLoaderParent>;
type LoaderRuntime = LoadOptions['moon'] & Parameters<typeof createInstalledLoaderParent>[0]['moon'];
type Client = import('@actql/sdk').Client;
type InstalledSource = InventoryMember & Readonly<{connectorRegistration: string; connectorRevision: string}>;
type Host = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
type Entrance = 'Local' | 'HTTPS';
const runtime = moon as typeof moon & LoaderRuntime;
const runtimeUrl = new URL('../../../../_build/js/release/build/' +
  'connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const baseEnvironmentWire = await readFile(new URL('../../../../spec/local-check-environment.json',
  import.meta.url), 'utf8');
// Host policy covers the declared three rows, two keyed pages and 8192-byte
// pages, not just the expected object or an empty selection.
const hostLookupExecutionPolicy: HostLookupExecutionPolicy = Object.freeze({version: 'actql-lookup-execution-policy/0.1',
  max_network_attempts_per_request: 3, max_request_bytes_per_attempt: 4096,
  max_total_request_bytes: 73728, max_total_response_bytes: 49152,
  max_total_decoded_response_bytes: 49152, max_total_duration_ms: 30000});

function installationFailure(t: TestContext, error: unknown): never {
  // Preserve the original failure and cleanup carrier. Emit only closed code
  // names, never account/profile/key/credential values from nested errors.
  const codes = [];
  let current = error;
  for (let index = 0; index < 8 && current !== undefined; index++) {
    const original = current as {code?: unknown; message?: unknown; cause?: unknown} | undefined;
    const code = original?.code ?? original?.message;
    codes.push(typeof code === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,100}$/u.test(code)
      ? code : '<non-code>');
    current = original?.cause;
  }
  t.diagnostic(`Original installation failure codes: ${JSON.stringify(codes)}`);
  throw error;
}

async function fixture(t: TestContext, {token, largeListing = false, prefix = 'test/e\u0301/',
  resources = ['contents', 'files'], maxPageItems = largeListing ? 32 : 9}: {token?: string;
    largeListing?: boolean; prefix?: string; resources?: readonly string[]; maxPageItems?: number} = {}) {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'gcs-installed-', label: 'GCS standard Source installation fixture'});
  const siteProfilePath = join(scratch.path, 'installed-site.json');
  const keyPath = join(scratch.path, 'credential.key');
  const keys = generateKeyPairSync('ed25519');
  await writeFile(keyPath, keys.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  const site = {version: 'actql-installed-gcs-site/0.1', credentialAuthorityId: 'fixture-authority',
    credentialKeyId: 'fixture-key', credentialPrivateKeyPath: keyPath,
    environment: 'fixture', journalRoot: join(scratch.path, 'credential-journal'),
    namespaceId: 'fixture', siteGeneration: 1, siteKey: 'fixture-site',
    tokenEnvironment: 'ACTQL_GCS_TEST_ONLY_TOKEN'};
  await writeFile(siteProfilePath, JSON.stringify(site));
  const accountConfigurationWire = canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'fixture', entries: [{entry_id: 'read', outcome: 'allow', exclusions: [],
      principal: {all: true}, connection: {any_of: ['gcs:fixture-project/actql-fixture']},
      resource: {any_of: resources}, operation: {any_of: ['read']}}]});
  const profile = {version: 'actql-installed-gcs-source/0.1', connectorId: 'storage',
    project: 'fixture-project', bucket: 'actql-fixture', prefix,
    mediaType: 'application/pdf', siteProfilePath, accountConfigurationWire,
    limits: {maxListingItems: largeListing ? 64 : 3, maxExaminedItems: largeListing ? 64 : 9,
      maxPages: 4, maxAttempts: 4, maxListingBytes: largeListing ? 65536 : 32768,
      maxDurationMs: 10000, maxPathBytes: 1024, maxPageBytes: largeListing ? 32768 : 8192,
      maxPageItems, maxRequestBytes: 4096, maxContentBytes: 4096}};
  const profilePath = join(scratch.path, 'source.json');
  const declared = restoreGcsSourceDeclaration(moon, profile, undefined, {includeObjects: true}).declared;
  const queryAliases = declared.views.map(view => ({name: `docs.${view.resource}`,
    sourceRef: view.source_ref, sourceViewContractCid: (view as typeof view & {view_cid: string}).view_cid,
    schemaContractCid: view.carrier_schema_cid}));
  await writeFile(profilePath, JSON.stringify({...profile, queryAliases}));
  let secretCalls = 0;
  const resolveSecret = () => {
    secretCalls++;
    return token ?? assert.fail('No real credential or GCS request is authorized');
  };
  const options = {root: scratch.path, principalId: userInfo().username, moon: runtime, runtimeUrl,
    baseEnvironmentWire, resolveSecret};
  let loaderParent: LoaderParent | undefined;
  const load = async (baseEnvironmentWire = options.baseEnvironmentWire) => {
    if (loaderParent === undefined) {
      loaderParent = createInstalledLoaderParent({root: options.root, principalId: options.principalId, moon: runtime});
      loaderParent.open();
    }
    const source = await loaderParent.load(loadInstalledSource, profilePath, {...options, baseEnvironmentWire});
    assert.ok(source);
    return source as InstalledSource;
  };
  const closers: (() => Promise<void>)[] = [];
  t.after(async () => {
    for (const close of closers) await close();
    await loaderParent?.close();
    scratch.passed();
  });
  return {scratch, site, siteProfilePath, profile, profilePath, declared, queryAliases, resources,
    load, closers, secretCalls: () => secretCalls, resolveSecret, options};
}

type Fixture = Awaited<ReturnType<typeof fixture>>;
async function mockGcsProvider(t: TestContext, value: Fixture, handle: RequestListener) {
  const {key, cert, ca} = await fixtureCertificates(value.scratch.path);
  const provider = createServer({key, cert}, handle);
  await new Promise<void>((resolve, reject) => {
    provider.once('error', reject);
    provider.listen(0, '127.0.0.1', resolve);
  });
  const address = provider.address();
  assert.ok(address && typeof address !== 'string');
  const original = https.request;
  // Only the physical socket changes. The installed Site still builds,
  // authorizes, charges and closes the original credential exchange.
  const redirect = t.mock.method(https, 'request',
    (options: RequestOptions, callback: (response: IncomingMessage) => void) => {
      assert.equal(options.hostname, 'storage.googleapis.com', 'no outbound fixture requests');
      return original({...options, hostname: '127.0.0.1', port: address.port, ca}, callback);
    });
  syncBuiltinESMExports();
  value.closers.push(async () => {
    redirect.mock.restore();
    syncBuiltinESMExports();
    provider.closeAllConnections();
    await new Promise<void>(resolve => provider.close(() => resolve()));
  });
}

function acceptancePrograms(value: Fixture, expectedObjects = [{
  name: value.profile.prefix + 'fixture.pdf', mediaType: 'application/pdf',
  contentCid: `sha256:${'1'.repeat(64)}`, sizeBytes: 3,
}]) {
  return gcsAcceptancePrograms({version: 'actql-gcs-files-content-acceptance/0.1',
    project: value.profile.project, bucket: value.profile.bucket, prefix: value.profile.prefix,
    credential: {kind: 'gcloud-impersonation', account: 'fixture@example.invalid',
      serviceAccount: 'actql-content-test@fixture-project.iam.gserviceaccount.com',
      executable: '/fixture/gcloud'}, permissions: ['list', 'read_metadata', 'read_content'],
    limits: {maxRequests: 200, maxResponseBytes: 10485760, maxDurationMs: 900000, maxObjectBytes: 1048576},
    costLimitUsd: 1, expectedObjects},
  value.profile.connectorId);
}

type ConfiguredHostFixture = Readonly<
  {entrance: 'Local'; directory: string} |
  {entrance: 'HTTPS'; directory: string; account: string; realization: string; key: string; cert: string; ca: string}
>;

async function connectFixture(t: TestContext, entrance: Entrance, value: Fixture,
  {lookup = true, lookupPolicy = hostLookupExecutionPolicy, results = ['files'], onConfigured,
    onPhysicalStart}: {lookup?: boolean; lookupPolicy?: HostLookupExecutionPolicy; results?: readonly string[];
    onConfigured?: (fixture: ConfiguredHostFixture) => void; onPhysicalStart?: () => void} = {}) {
  const directory = join(value.scratch.path, 'host');
  let client: Client | undefined;
  let host: Host | undefined;
  let server: Server | undefined;
  let previousCertificates: string[] | undefined;
  value.closers.push(async () => {
    await client?.close();
    if (server?.listening) {
      server.closeAllConnections();
      const original = server;
      await new Promise<void>(resolve => original.close(() => resolve()));
    }
    await host?.close();
    if (previousCertificates !== undefined) setDefaultCACertificates(previousCertificates);
  });
  const base = lookup ? selectInstalledHostEnvironment(moon,
    value.options.baseEnvironmentWire.trimEnd(), undefined, lookupPolicy) : undefined;
  const declared = await value.load(base).catch(error => installationFailure(t, error));
  const environment = declared.environmentWire;
  await declared.close();
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({directory, profile: {...value.profile, queryAliases: value.queryAliases},
    site: value.site, environment, realization, sourceConnection: `gcs:${value.profile.project}/${value.profile.bucket}`,
    resources: value.resources, results, cancellation: true});
  const observe = onPhysicalStart === undefined ? {} : {observe: onPhysicalStart};
  if (entrance === 'Local') {
    onConfigured?.({entrance, directory});
    client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, resolveSourceSecret: value.resolveSecret,
        ...(onPhysicalStart === undefined ? {} : {authorization: observe})}})
      .catch(error => installationFailure(t, error));
  } else {
    const {key, cert, ca} = await fixtureCertificates(value.scratch.path);
    previousCertificates = getCACertificates('default');
    setDefaultCACertificates([...previousCertificates, ca.toString('utf8')]);
    onConfigured?.({entrance, directory, account: account.toString('base64'), realization,
      key: key.toString('utf8'), cert: cert.toString('utf8'), ca: ca.toString('utf8')});
    host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret: value.resolveSecret,
      authenticate: header => header === 'Bearer gcs-fixture' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization,
        currentAccount: principal => principal === 'operator' ? account : undefined,
        ...observe}})
      .catch(error => installationFailure(t, error));
    server = createServer({key, cert}, host.handler);
    const original = server;
    await new Promise<void>((resolve, reject) => {
      original.once('error', reject);
      original.listen(0, '127.0.0.1', resolve);
    });
    const address = original.address();
    assert.ok(address && typeof address !== 'string');
    client = await connectRemote({mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`,
      token: 'gcs-fixture', durability: 'durable'});
  }
  return client;
}

test('standard GCS Connector loads its three declared read Resources without provider or credential I/O', async t => {
  const value = await fixture(t);
  const source = await value.load();
  assert.equal(source.connectorRegistration, 'gcs');
  assert.equal(source.connectorRevision, 'gcs/0.1');
  assert.ok(source.sourceReadAccesses);
  assert.deepEqual(source.sourceReadAccesses.map(({resource}) => resource).sort(), ['contents', 'files', 'objects']);
  const filesView = value.declared.views.find(view => view.resource === 'files');
  const contentsView = value.declared.views.find(view => view.resource === 'contents');
  assert.ok(filesView && contentsView);
  assert.ok(source.admitsSource(filesView.source_ref));
  assert.ok(source.admitsSource(contentsView.source_ref));
  assert.equal(source.admitsSource('source:foreign'), false);
  const environment = JSON.parse(source.environmentWire);
  assert.equal(environment.connector_catalogs[0].source_views.length, 3);
  assert.equal(value.secretCalls(), 0);
});

test('standard GCS installation identity preserves exact scope and observes Site generation', async t => {
  const value = await fixture(t);
  const original = await installedSourceIdentity(value.profilePath);
  await writeFile(value.profilePath, JSON.stringify({...value.profile, queryAliases: value.queryAliases,
    prefix: 'test/é/'}));
  assert.notEqual(await installedSourceIdentity(value.profilePath), original,
    'configuration NFC cannot merge distinct object prefixes');
  await writeFile(value.profilePath, JSON.stringify({...value.profile, queryAliases: value.queryAliases}));
  assert.equal(await installedSourceIdentity(value.profilePath), original);
  await writeFile(value.siteProfilePath, JSON.stringify({...value.site, siteGeneration: 2}));
  assert.notEqual(await installedSourceIdentity(value.profilePath), original);
  assert.equal(value.secretCalls(), 0);
});

test('standard GCS Site rejects arbitrary origins and unknown profile fields before credential use', async t => {
  const value = await fixture(t);
  await writeFile(value.siteProfilePath, JSON.stringify({...value.site, apiOrigin: 'https://foreign.example'}));
  await assert.rejects(value.load(), installedFailureCode('InvalidInstalledGcsSite'));
  assert.equal(value.secretCalls(), 0);
});

for (const entrance of ['Local', 'HTTPS'] as const) {
for (const capacity of [49151, 49152]) {
  test(`public ${entrance} GCS acceptance keyed Programs check with a ${capacity} B decoded response budget without credential I/O`, async t => {
    const value = await fixture(t);
    const lookupPolicy = {...hostLookupExecutionPolicy, max_total_decoded_response_bytes: capacity};
    const client = await connectFixture(t, entrance, value, {lookupPolicy});
    for (const program of Object.values(acceptancePrograms(value))) {
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(('report' in checked ? checked.report.verdict : undefined), 'verified',
        inspect(checked, {depth: 8, maxStringLength: 3000}));
    }
    assert.equal(value.secretCalls(), 0, 'public Check cannot mint a token or contact GCS');
  });
}
test(`public ${entrance} GCS explicit selectors check without namespace disclosure authority`, async t => {
  const value = await fixture(t);
  const client = await connectFixture(t, entrance, value);
  for (const program of Object.values(acceptancePrograms(value))) {
    const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
    assert.equal(('report' in checked ? checked.report.verdict : undefined), 'verified', inspect(checked, {depth: 8, maxStringLength: 3000}));
  }
  assert.equal(value.secretCalls(), 0, 'selector disclosure cannot mint a token or contact GCS');
});
test(`public ${entrance} GCS selector metadata remains protected without namespace authority`, async t => {
  const value = await fixture(t);
  const client = await connectFixture(t, entrance, value);
  for (const program of Object.values(acceptancePrograms(value))) {
    // Keep the original protected-boundary control on an independent Host
    // without metadata disclosure authority, rather than widening read grants.
    const omitted = structuredClone(program);
    const [stage] = omitted.stages;
    assert.ok(stage);
    delete (stage.inputs.files as Partial<typeof stage.inputs.files>).view;
    delete (stage.inputs.contents as Partial<typeof stage.inputs.contents>).view;
    const protectedCheck = await client.check(omitted, {kind: 'program', scope: 'bound_input'});
    assert.equal(('report' in protectedCheck ? protectedCheck.report.verdict : undefined), 'undetermined');
    assert.ok('report' in protectedCheck);
    assert.deepEqual(protectedCheck.report.coverage.unresolved,
      [{boundary: 'source_resolution', reason: 'unresolved_protected'}]);
    assert.deepEqual(protectedCheck.report.reasons, []);
  }
  assert.equal(value.secretCalls(), 0, 'public Check cannot mint a token or contact GCS');
});
test(`public ${entrance} LIST_FILES paths=[] uses the standard GCS installation with zero credential calls`, async t => {
  const value = await fixture(t);
  const client = await connectFixture(t, entrance, value, {lookup: false});
  for (const [format, source] of [
    ['sql', 'SELECT f.name FROM LIST_FILES(docs.files, paths => ARRAY<STRING>[]) AS f |> RESULT files'],
    ['aql-text', 'FROM LIST_FILES(docs.files, paths => ARRAY<STRING>[]) AS f |> SELECT f.name |> RESULT files'],
  ] as const) {
    const check: Awaited<ReturnType<Client['check']>> =
      await client.check(source, {kind: 'text', scope: 'bound_input', format});
    assert.equal(('report' in check ? check.report.verdict : undefined), 'verified', inspect(check, {depth: 8, maxStringLength: 3000}));
    const execution: Awaited<ReturnType<Client['startSource']>> = await client.startSource(source, {format})
      .catch(error => assert.fail(inspect(error, {depth: 8, maxStringLength: 2000})));
    const state: Awaited<ReturnType<typeof execution.wait>> =
      await execution.wait({signal: AbortSignal.timeout(20000)});
    assert.equal(state.status, 'succeeded', inspect(state, {depth: 8}));
    const expectedColumns = [{name: 'name', contract: {type: 'string', nullable: false}}];
    assert.deepEqual((await execution.result('files').describe()).columns, expectedColumns);
    assert.deepEqual(await execution.result('files').all(), []);
    const attached = await client.attach(execution.ref);
    assert.deepEqual((await attached.result('files').describe()).columns, expectedColumns);
    assert.deepEqual(await attached.result('files').all(), []);
  }
  for (const source of [
    'SELECT name FROM LIST_FILES(docs.unknown, paths => ARRAY<STRING>[])',
    'SELECT name FROM LIST_FILES(docs.contents, paths => ARRAY<STRING>[])',
  ]) {
    const refused = await client.check(source, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.notEqual(('report' in refused ? refused.report.verdict : undefined), 'verified', inspect(refused, {depth: 8}));
    await assert.rejects(client.startSource(source, {format: 'sql'}), {code: 'SubmissionNotAccepted'});
  }
  assert.equal(value.secretCalls(), 0, 'empty exact selection performs no GCS operation');
});

for (const [scenario, outcome] of [
  ['complete', 'publishes the standard GCS listing across pages'],
  ['cancel', 'stops the standard GCS listing while the second page is held'],
  ...Array.from({length: 11}, (_, offset) => {
    const rows = 38 + offset;
    return [rows, `publishes ${rows} rows within the listing evidence envelope`] as const;
  }),
  [64, 'publishes 64 rows with version and MIME reports'],
  ['oversized-evidence', 'refuses oversized evidence before the next page and retires the listing Ledger'],
] as const) {
test(`public ${entrance} LIST_FILES ${outcome}`, {timeout: 20000}, async t => {
  const token = 'local-gcs-fixture-token';
  const exceedsEvidence = scenario === 'oversized-evidence';
  const rowCount = typeof scenario === 'number' ? scenario : exceedsEvidence ? 64 : undefined;
  const value = await fixture(t, {token, largeListing: rowCount !== undefined});
  const requests: (string | null)[] = [];
  const bytesSent: number[] = [];
  const usages: Array<() => Usage> = [];
  if (exceedsEvidence) {
    observeListingUsage = usage => usages.push(usage);
    t.after(() => {observeListingUsage = undefined;});
  }
  const held = Promise.withResolvers<void>();
  const stopped = Promise.withResolvers<void>();
  const name = value.profile.prefix + 'fixture.pdf';
  const mimeBytes = exceedsEvidence ? 1024 : rowCount === 64 ? 256 : 0;
  const mediaPrefix = 'Application/PDF;v="';
  const contentType = mimeBytes === 0 ? 'Application/PDF' :
    mediaPrefix + 'x'.repeat(mimeBytes - mediaPrefix.length - 1) + '"';
  if (mimeBytes > 0) assert.equal(Buffer.byteLength(contentType), mimeBytes);
  const item = {bucket: value.profile.bucket, name,
    generation: rowCount === 64 ? '18446744073709551615' : '2', size: '12', contentType};
  const pageTokens = exceedsEvidence ? [null, 'next', 'third', 'last'] : [null, 'next'];
  await mockGcsProvider(t, value, (request, response) => {
    assert.equal(request.method, 'GET');
    assert.equal(request.headers.authorization, `Bearer ${token}`);
    const url = new URL(request.url!, 'https://storage.googleapis.com');
    assert.equal(url.pathname, '/storage/v1/b/actql-fixture/o');
    assert.equal(url.searchParams.get('prefix'), value.profile.prefix);
    const cursor = url.searchParams.get('pageToken');
    const page = requests.length;
    requests.push(cursor);
    assert.equal(cursor, pageTokens[page]);
    if (scenario === 'cancel' && cursor !== null) {
      response.once('close', stopped.resolve);
      held.resolve();
      return;
    }
    const pageRows = rowCount === undefined ? 1 : Math.ceil(rowCount / pageTokens.length);
    const start = page * pageRows;
    const end = Math.min(start + pageRows, rowCount ?? 1);
    const items = rowCount === undefined ? [item] : Array.from({length: end - start}, (_, index) => ({
      ...item, name: name + String(start + index).padStart(2, '0'),
    }));
    const next = pageTokens[page + 1];
    const body = JSON.stringify({kind: 'storage#objects', items,
      ...(next === undefined ? {} : {nextPageToken: next})});
    bytesSent.push(Buffer.byteLength(body));
    response.writeHead(200, {'content-type': 'application/json', 'content-encoding': 'identity'});
    response.end(body);
  });
  const client = await connectFixture(t, entrance, value);
  const listing = rowCount !== undefined ? 'LIST_FILES(docs.files)'
    : `LIST_FILES(docs.files, paths => ARRAY<STRING>['${name}'])`;
  const sql = `SELECT f.name, f.media_type FROM ${listing} AS f |> RESULT files`;
  const signal = AbortSignal.timeout(20000);
  if (scenario === 'cancel') {
    const submissionRef = client.newSubmission();
    const submitted = client.startSource(sql, {format: 'sql', submissionRef, signal});
    // A held physical page can keep the submit reply open. Use the original
    // submission to observe the admitted Run while that same page is held.
    await Promise.race([held.promise, submitted.then(() => held.promise)]);
    const observed = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(observed.kind, 'ready');
    const run = await client.attach(observed.admission.ref, {signal});
    const before = await run.status({signal});
    assert.notEqual(before.control?.physical_stop, 'confirmed');
    assert.equal((await run.cancel({signal})).kind, 'accepted');
    await stopped.promise;
    const terminal = await run.wait({signal});
    assert.equal(terminal.status, 'cancelled', inspect(terminal, {depth: 8}));
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.result_availability.files?.state, 'unavailable');
    assert.deepEqual(requests, [null, 'next']);
    assert.deepEqual((await submitted).ref, run.ref);
    return;
  }
  const run = await client.startSource(sql, {format: 'sql'});
  const terminal = await run.wait({signal});
  if (exceedsEvidence) {
    assert.equal(terminal.status, 'failed', inspect(terminal, {depth: 8}));
    assert.equal(terminal.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.result_availability.files?.state, 'unavailable');
    assert.deepEqual(requests, [null, 'next'], 'the advertised third page is never requested');
    assert.equal(bytesSent.length, 2);
    assert.equal(usages.length, 1);
    const usage = usages[0]();
    t.diagnostic(inspect(usage));
    assert.equal(usage.attempts, 1n);
    assert.equal(usage.transferredBytes, BigInt(bytesSent[0] + bytesSent[1]));
    assert.equal(ledgerUsageSnapshotHasPendingResources(usage), false, inspect(usage));
    const attached = await client.attach(run.ref);
    assert.equal((await attached.status()).result_availability.files?.state, 'unavailable');
    return;
  }
  assert.equal(terminal.status, 'succeeded', inspect(terminal, {depth: 8}));
  const expected = rowCount !== undefined ? Array.from({length: rowCount}, (_, index) => ({
    name: name + String(index).padStart(2, '0'),
    media_type: contentType.replace('Application/PDF', 'application/pdf'),
  })) : [{name, media_type: 'application/pdf'}];
  assert.deepEqual(await run.result('files').all(), expected);
  assert.deepEqual(await (await client.attach(run.ref)).result('files').all(), expected);
  assert.deepEqual(requests, [null, 'next']);
});
}
}

function readColdGcsResult(input: ConfiguredHostFixture, ref: unknown, resultName = 'files') {
  const httpHost = import.meta.resolve('@actql/local-node/http-host');
  const sdk = new URL('../../../../packages/sdk/index.mjs', import.meta.url).href;
  const nodeSdk = import.meta.resolve('@actql/node');
  const program = `
    import {readFileSync} from 'node:fs';
    import {createServer} from 'node:https';
    import {getCACertificates, setDefaultCACertificates} from 'node:tls';
    import {openInstalledRemoteHttpHost} from ${JSON.stringify(httpHost)};
    import {connect} from ${JSON.stringify(sdk)};
    const input = JSON.parse(readFileSync(0, 'utf8'));
    let credentialReads = 0;
    const resolveSourceSecret = () => {credentialReads++; throw new Error('UnexpectedColdCredentialRead');};
    let host;
    let server;
    let client;
    if (input.entrance === 'Local') {
      const {connect: connectLocal} = await import(${JSON.stringify(nodeSdk)});
      client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory: input.directory, resolveSourceSecret}});
    } else {
      setDefaultCACertificates([...getCACertificates('default'), input.ca]);
      host = await openInstalledRemoteHttpHost({directory: input.directory, resolveSourceSecret,
        authenticate: header => header === 'Bearer gcs-fixture' ? 'operator' : undefined,
        authorization: {principal: 'operator', connection: 'cli', realization: input.realization,
          currentAccount: principal => principal === 'operator' ? Buffer.from(input.account, 'base64') : undefined}});
      server = createServer({key: input.key, cert: input.cert}, host.handler);
      await new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(0, '127.0.0.1', resolve);
      });
      client = await connect({mode: 'remote', endpoint: 'https://127.0.0.1:' + server.address().port + '/',
        token: 'gcs-fixture', durability: 'durable'});
    }
    try {
      const run = await client.attach(input.ref);
      const status = await run.status();
      const result = run.result(input.resultName);
      const rows = await result.all();
      const description = await result.describe();
      console.log(JSON.stringify({pid: process.pid, state: status.status, control: status.control,
        ref: run.ref, rows, description, credentialReads}));
    } finally {
      await client.close();
      if (server !== undefined) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
      await host?.close();
    }
  `;
  return JSON.parse(execFileSync(process.execPath, ['--input-type=module', '-e', program], {
    input: JSON.stringify({...input, ref, resultName}), encoding: 'utf8', timeout: 12000,
  }));
}

for (const entrance of ['Local', 'HTTPS'] as const) {
  test(`public ${entrance} GCS keyed Content publishes from the original Store and reads it in another process`,
    {timeout: 20000}, async t => {
      const token = 'local-gcs-keyed-fixture';
      const value = await fixture(t, {token});
      const objects = [
        {name: value.profile.prefix + 'first.pdf', body: '123456789', crc32c: '4waSgw==',
          contentCid: 'sha256:15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225'},
        {name: value.profile.prefix + 'second.pdf', body: '9876543210', crc32c: '8NKNIA==',
          contentCid: 'sha256:7619ee8cea49187f309616e30ecf54be072259b43760f1f550a644945d5572f2'},
      ].map(({name, body, crc32c, contentCid}) => ({body, contentCid, item: {
        bucket: value.profile.bucket, name, generation: '2', metageneration: '3',
        size: String(body.length), contentType: 'application/pdf', crc32c,
      }}));
      const visits: string[] = [];
      await mockGcsProvider(t, value, (request, reply) => {
        assert.equal(request.method, 'GET');
        assert.equal(request.headers.authorization, `Bearer ${token}`);
        const url = new URL(request.url!, 'https://storage.googleapis.com');
        const container = '/storage/v1/b/actql-fixture/o';
        if (url.pathname === container) {
          visits.push('listing');
          assert.equal(url.searchParams.get('prefix'), value.profile.prefix);
          reply.writeHead(200, {'content-type': 'application/json'});
          reply.end(JSON.stringify({kind: 'storage#objects', items: objects.map(object => object.item)}));
          return;
        }
        const object = objects.find(({item}) => decodeURIComponent(url.pathname) === `${container}/${item.name}`);
        assert.ok(object);
        assert.equal(url.searchParams.get('generation'), object.item.generation);
        const media = url.searchParams.get('alt') === 'media';
        visits.push(`${media ? 'media' : 'metadata'}:${object.item.name}`);
        reply.writeHead(200, {'content-type': media ? 'application/pdf' : 'application/json'});
        reply.end(media ? object.body : JSON.stringify(object.item));
      });
      let cold: ConfiguredHostFixture | undefined;
      const client = await connectFixture(t, entrance, value, {onConfigured: input => {cold = input;}});
      const expected = objects.map(({item, body, contentCid}) => ({
        name: item.name, mediaType: item.contentType, contentCid, sizeBytes: body.length,
      }));
      const program = acceptancePrograms(value, expected).capture;
      const check = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(('report' in check ? check.report.verdict : undefined), 'verified');
      assert.deepEqual(visits, []);
      const signal = AbortSignal.timeout(12000);
      const run = await client.startSource(JSON.stringify(program), {format: 'json', signal});
      const terminal = await run.wait({signal});
      assert.equal(terminal.status, 'succeeded', inspect(terminal, {depth: 6}));
      const rows = await run.result('files').all();
      const contents = rows as {name: string; content: {$actql_ref: string; media_type: string;
        metadata: {content_cid: string; size_bytes: number}}}[];
      assert.deepEqual(contents.map(({name, content}) => ({
        name, mediaType: content.media_type, contentCid: content.metadata.content_cid,
        sizeBytes: content.metadata.size_bytes,
      })), expected);
      assert.ok(contents.every(({content}) => content.$actql_ref === 'content'));
      assert.equal(visits[0], 'listing');
      assert.deepEqual(visits.slice(1).sort(), expected
        .flatMap(({name}) => [`metadata:${name}`, `media:${name}`]).sort());
      assert.ok(cold);
      for (const close of value.closers.splice(0).reverse()) await close();
      const reopened = readColdGcsResult(cold, run.ref);
      assert.notEqual(reopened.pid, process.pid);
      assert.equal(reopened.state, 'succeeded');
      assert.equal(reopened.credentialReads, 0);
      assert.deepEqual(reopened.rows, rows);
    });
}

// Provider text, expected rows and expected contracts are independent of the
// product projection. Values exceed binary64's exact integer range; the final
// result must keep the signed64 domain, not a Decimal/String/Number alias.
const objectFields = ['name', 'size', 'generation', 'metageneration', 'updated', 'metadata'];
const typedObjects = [
  {bucket: 'actql-fixture', name: 'in/a-e\u0301%2F.csv',
    generation: '9007199254740993', metageneration: '9223372036854775807',
    size: '9223372036854775807', updated: '2026-10-17T00:00:00Z',
    metadata: {'actql-request': 'private-protocol-marker', '$json': 'user',
      'e\u0301': 'e\u0301\r\n%2F'}},
  {bucket: 'actql-fixture', name: 'in/b-empty.csv', generation: '2',
    metageneration: '1', size: '0', metadata: {}},
  {bucket: 'actql-fixture', name: 'in/c-null.csv', generation: '3',
    metageneration: '1', size: '1'},
];
const typedObjectRows = [
  {name: 'in/a-e\u0301%2F.csv', size: '9223372036854775807',
    generation: '9007199254740993', metageneration: '9223372036854775807',
    updated: '2026-10-17T00:00:00.000Z',
    metadata: {$json: {'$json': 'user', 'e\u0301': 'e\u0301\r\n%2F'}}},
  {name: 'in/b-empty.csv', size: '0', generation: '2', metageneration: '1',
    updated: null, metadata: {$json: {}}},
  {name: 'in/c-null.csv', size: '1', generation: '3', metageneration: '1',
    updated: null, metadata: null},
];
const integer = {type: 'int64', nullable: false};
const objectColumns = [
  {name: 'name', contract: {type: 'string', nullable: false}},
  ...['size', 'generation', 'metageneration'].map(name => ({name, contract: integer})),
  {name: 'updated', contract: {type: 'timestamp', nullable: true}},
  {name: 'metadata', contract: {type: 'json', nullable: true}},
];

for (const entrance of ['Local', 'HTTPS'] as const) {
  for (const captureSort of [false, true]) {
    test(`public ${entrance} GCS Named Result preserves exact signed64 and JSON across same-Run reopening (${captureSort ? 'capture assertion and sort' : 'capture assertion'})`,
      {timeout: 20000}, async t => {
      const token = 'local-gcs-typed-object-fixture';
      const value = await fixture(t, {token, prefix: 'in/', maxPageItems: 3, resources: ['objects']});
      const pages: (string | null)[] = [];
      await mockGcsProvider(t, value, (request, response) => {
        assert.equal(request.method, 'GET');
        assert.equal(request.headers.authorization, `Bearer ${token}`);
        assert.equal(request.url, '/storage/v1/b/actql-fixture/o?prefix=in%2F&maxResults=3&projection=noAcl' +
          (pages.length === 0 ? '' : '&pageToken=next'));
        const page = pages.length === 0 ? {kind: 'storage#objects', nextPageToken: 'next'}
          : {kind: 'storage#objects', items: [typedObjects[2], typedObjects[0], typedObjects[1]]};
        pages.push(new URL(request.url!, 'https://storage.googleapis.com').searchParams.get('pageToken'));
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify(page));
      });
      let cold: ConfiguredHostFixture | undefined;
      let starts = 0;
      const client = await connectFixture(t, entrance, value, {
        results: ['r', 'resources'], onConfigured: original => {cold = original;},
        onPhysicalStart: () => {starts++;},
      });
      const captureFields = [...objectFields, 'resource'];
      const program = {version: 'actql/0.1', id: 'gcs-public-typed-result', stages: [{id: 'scan',
        inputs: {objects: {connector: 'storage', resource: 'objects', view: 'records', request: {prefix: null}}},
        steps: [{from: 'objects', filter: 'true', as: 'listed'},
          {from: 'listed', select: captureFields, as: 'rows'},
          {from: 'rows', assert_rows: {unique_by: ['name']}, as: 'unique_names'},
          ...(captureSort ? [{from: 'unique_names', sort: [{name: 'asc'}], as: 'ordered_capture'}] : [])],
        results: {r: {from: captureSort ? 'ordered_capture' : 'unique_names', fields: captureFields}}}, {id: 'compute',
        inputs: {rows: {result: {stage: 'scan', result: 'r'}}},
        steps: [captureSort ? {from: 'rows', select: captureFields, as: 'ordered'}
          : {from: 'rows', sort: [{name: 'asc'}], as: 'ordered'}],
        results: {r: {from: 'ordered', fields: objectFields}, resources: {from: 'ordered', fields: ['resource']}}}],
        results: {r: {from: {stage: 'compute', result: 'r'}},
          resources: {from: {stage: 'compute', result: 'resources'}}}};
      const check = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(('report' in check ? check.report.verdict : undefined), 'verified', inspect(check, {depth: 8}));
      assert.deepEqual(pages, []);
      const signal = AbortSignal.timeout(15000);
      const run = await client.startSource(JSON.stringify(program), {format: 'json',
        submissionRef: client.newSubmission({nonce: 'gcs-public-original'}), signal});
      const state = await run.wait({signal});
      assert.equal(state.status, 'succeeded', inspect(state, {depth: 12}));
      const description = await run.result('r').describe();
      assert.deepEqual(description.columns, objectColumns);
      assert.deepEqual(await run.result('r').all(), typedObjectRows);
      const references = (await run.result('resources').all()).map(({resource}) => resource);
      assert.equal(references.length, typedObjects.length);
      assert.ok(references.every(reference => reference && typeof reference === 'object' &&
        '$actql_ref' in reference && reference.$actql_ref === 'resource' &&
        'resource_kind' in reference && reference.resource_kind === 'file' &&
        'provider_namespace' in reference && reference.provider_namespace === 'gcs'));
      assert.equal(new Set(references.map(reference => canonicalJson(reference))).size, typedObjects.length);
      assert.equal(starts, 1);
      assert.deepEqual(pages, [null, 'next'], 'the empty continuation is not an end-of-stream');
      assert.ok(cold);
      for (const close of value.closers.splice(0).reverse()) await close();
      const reopened = readColdGcsResult(cold, run.ref, 'r');
      assert.notEqual(reopened.pid, process.pid);
      assert.deepEqual(reopened.ref, run.ref);
      assert.equal(reopened.state, 'succeeded');
      assert.equal(reopened.control?.physical_stop, 'confirmed');
      assert.deepEqual(reopened.description, description);
      assert.deepEqual(reopened.rows, typedObjectRows);
      assert.equal(reopened.credentialReads, 0);
      assert.deepEqual(pages, [null, 'next']);
    });
  }
}
