import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {subscribe, unsubscribe} from 'node:diagnostics_channel';
import {readFileSync, writeFileSync} from 'node:fs';
import {readdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {syncBuiltinESMExports} from 'node:module';
import https, {createServer, type RequestOptions, type Server} from 'node:https';
import type {IncomingMessage, RequestListener} from 'node:http';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test, {type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {inspect} from 'node:util';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {connect as connectRemote} from '../../../../packages/sdk/index.mjs';
import type {HostLookupExecutionPolicy} from '../../../../packages/local-node/host-policy.js';
import type {HostRequestValuePolicyVerifier, HostRequestValuePolicySubject, LocalRunObserver} from '@actql/local-node';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {gcsSourceFixtureData, gcsSourceFixtureEnvironment} from '../../../../scripts/fixtures/gcs-source-environment.mjs';
import {gcsFixtureReadLimits} from './gcs-source-declaration.fixture.mjs';
import {providerHostname, redirectProviderSocket} from './adopted-gcs-delete-process.fixture.mjs';
import {gcsAcceptancePrograms} from '../../../../scripts/gcs-files-content-environment.mjs';
import {combineSourceFixtureEnvironments, sourceFixtureLookupPolicy} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

type Client = import('@actql/sdk').Client;
type Host = Awaited<ReturnType<typeof import('@actql/local-node/http-host').openInstalledRemoteHttpHost>>;
type Entrance = 'Local' | 'HTTPS';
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

function listingSubmissionFailure(error: unknown) {
  // TAP omits Error.cause. Report only the public code and the generated
  // enum tags needed to identify this failure in the exact shipped runtime.
  const host = error instanceof Error ? error.cause : undefined;
  const cause: unknown = host instanceof Error ? host.cause : undefined;
  const hostCode = host instanceof Error && 'code' in host &&
    typeof host.code === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,100}$/u.test(host.code)
    ? host.code : undefined;
  const tags: number[] = [];
  let issue = cause;
  while (tags.length < 4 && typeof issue === 'object' && issue !== null && '$tag' in issue &&
      typeof issue.$tag === 'number' && Number.isSafeInteger(issue.$tag)) {
    tags.push(issue.$tag);
    issue = '_0' in issue ? issue._0 : undefined;
  }
  return {hostCode, tags};
}

async function fixture(t: TestContext, {token, listingRows = 3, prefix = 'test/e\u0301/',
  resources = ['contents', 'files'], maxPageItems = listingRows > 3 ? Math.ceil(listingRows / 2) : 9}: {
    token?: string; listingRows?: number; prefix?: string;
    resources?: readonly string[]; maxPageItems?: number} = {}) {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'gcs-installed-', label: 'GCS standard Source installation fixture'});
  const directory = join(scratch.path, 'host');
  const siteFile = 'installed-site.json';
  const siteProfilePath = join(directory, 'source', siteFile);
  const keyPath = join(scratch.path, 'credential.key');
  const keys = generateKeyPairSync('ed25519');
  await writeFile(keyPath, keys.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  const site = {version: 'actql-installed-gcs-site/0.1', credentialAuthorityId: 'fixture-authority',
    credentialKeyId: 'fixture-key', credentialPrivateKeyPath: keyPath,
    environment: 'fixture', journalRoot: join(scratch.path, 'credential-journal'),
    namespaceId: 'fixture', siteGeneration: 1, siteKey: 'fixture-site',
    tokenEnvironment: 'ACTQL_GCS_TEST_ONLY_TOKEN'};
  const accountConfigurationWire = canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'fixture', entries: [{entry_id: 'read', outcome: 'allow', exclusions: [],
      principal: {all: true}, connection: {any_of: ['gcs:fixture-project/actql-fixture']},
      resource: {any_of: resources}, operation: {any_of: ['read']}}]});
  const largeListing = listingRows > 3;
  const extendedListing = listingRows > 64;
  const profile = {version: 'actql-installed-gcs-source/0.1', connectorId: 'storage',
    project: 'fixture-project', bucket: 'actql-fixture', prefix,
    mediaType: 'application/pdf', siteProfilePath, accountConfigurationWire,
    limits: {...gcsFixtureReadLimits, maxRows: listingRows, perPage: maxPageItems,
      maxResponseBytes: extendedListing ? 524288 : (largeListing ? 32768 : 8192),
      maxTotalResponseBytes: extendedListing ? 524288 : (largeListing ? 65536 : 32768),
      maxNodes: largeListing ? 4096 : 512,
      ...(extendedListing ? {maxRowsWireBytes: 524288, maxRowsWireNodes: 4096} : {})}};
  const publication = gcsSourceFixtureData(profile);
  const queryAliases = publication.declared.views.map(view => ({name: `docs.${view.resource}`,
    sourceRef: view.source_ref, sourceViewContractCid: view.view_cid,
    schemaContractCid: view.carrier_schema_cid}));
  let secretCalls = 0;
  const resolveSecret = () => {
    secretCalls++;
    return token ?? assert.fail('No real credential or GCS request is authorized');
  };
  const closers: (() => Promise<void>)[] = [];
  t.after(async () => {
    for (const close of closers) await close();
    scratch.passed();
  });
  return {scratch, directory, site, siteFile, profile, publication, queryAliases, resources,
    closers, secretCalls: () => secretCalls, resolveSecret};
}

type Fixture = Awaited<ReturnType<typeof fixture>>;
async function mockGcsProvider(t: TestContext, value: Fixture, handle: RequestListener) {
  const {key, cert, ca} = await fixtureCertificates(value.scratch.path, providerHostname);
  const provider = createServer({key, cert}, handle);
  await new Promise<void>((resolve, reject) => {
    provider.once('error', reject);
    provider.listen(0, '127.0.0.1', resolve);
  });
  const address = provider.address();
  assert.ok(address && typeof address !== 'string');
  const stopRedirecting = redirectProviderSocket({
    origin: `https://127.0.0.1:${address.port}`, ca,
  }, t.mock);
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
    stopRedirecting();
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
    verifyRequestValuePolicy, observe}: {verifyRequestValuePolicy?: HostRequestValuePolicyVerifier; lookup?: boolean; lookupPolicy?: HostLookupExecutionPolicy; results?: readonly string[];
    onConfigured?: (fixture: ConfiguredHostFixture) => void; observe?: LocalRunObserver} = {}) {
  const {directory, siteFile} = value;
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
  const base = lookup ? sourceFixtureLookupPolicy(baseEnvironmentWire, lookupPolicy)
    : baseEnvironmentWire;
  const environment = gcsSourceFixtureEnvironment(base, value.publication).wire;
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({directory, profile: {...value.profile, queryAliases: value.queryAliases},
    site: value.site, siteFile, environment, realization, sourceConnection: `gcs:${value.profile.project}/${value.profile.bucket}`,
    resources: value.resources, results, cancellation: true});
  const observation = observe === undefined ? {} : {observe};
  if (entrance === 'Local') {
    const {connect: connectLocal} = await import('@actql/node');
    onConfigured?.({entrance, directory});
    client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, verifyRequestValuePolicy, resolveSourceSecret: value.resolveSecret,
        ...(observe === undefined ? {} : {authorization: {observe}})}})
      .catch(error => installationFailure(t, error));
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const {key, cert, ca} = await fixtureCertificates(value.scratch.path);
    previousCertificates = getCACertificates('default');
    setDefaultCACertificates([...previousCertificates, ca.toString('utf8')]);
    onConfigured?.({entrance, directory, account: account.toString('base64'), realization,
      key: key.toString('utf8'), cert: cert.toString('utf8'), ca: ca.toString('utf8')});
    host = await openInstalledRemoteHttpHost({directory, verifyRequestValuePolicy, resolveSourceSecret: value.resolveSecret,
      authenticate: header => header === 'Bearer gcs-fixture' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization,
        currentAccount: principal => principal === 'operator' ? account : undefined,
        ...observation}})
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

test('GCS adoption DATA supplies the three original Source Views and the upload Mapping without a credential', async t => {
  const value = await fixture(t);
  const publication = gcsSourceFixtureEnvironment(baseEnvironmentWire, value.publication);
  const environment = JSON.parse(publication.wire);
  assert.deepEqual(value.publication.declared.views.map(({resource}) => resource).sort(), ['contents', 'files', 'objects']);
  const viewCids = value.publication.declared.views.map(view => view.view_cid).sort();
  assert.deepEqual(environment.connector_catalogs[0].source_views
    .map(({contract_cid}: {contract_cid: string}) => contract_cid).sort(), viewCids);
  assert.ok(environment.mapping_contracts.some(({mapping_ref}: {mapping_ref: string}) =>
    mapping_ref === 'mapping:storage.gcs.objects.upload.v1'));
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
  let requests = 0;
  await mockGcsProvider(t, value, (_, reply) => {
    requests++;
    reply.writeHead(500).end();
  });
  let cold: ConfiguredHostFixture | undefined;
  const verified: HostRequestValuePolicySubject[] = [];
  const client = await connectFixture(t, entrance, value, {lookup: false, onConfigured: input => {cold = input;},
    async verifyRequestValuePolicy(subject, {signal}) {
      await Promise.resolve();
      signal?.throwIfAborted();
      verified.push(subject);
      return undefined;
    }});
  const expectedColumns = [{name: 'name', contract: {type: 'string', nullable: false}}];
  const originals = [];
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
    assert.equal(state.control?.physical_stop, 'confirmed');
    const description = await execution.result('files').describe();
    assert.deepEqual(description.columns, expectedColumns);
    assert.deepEqual(await execution.result('files').all(), []);
    const attached = await client.attach(execution.ref);
    assert.deepEqual((await attached.result('files').describe()).columns, expectedColumns);
    assert.deepEqual(await attached.result('files').all(), []);
    originals.push({ref: execution.ref, description});
  }
  for (const source of [
    'SELECT name FROM LIST_FILES(docs.unknown, paths => ARRAY<STRING>[])',
    'SELECT name FROM LIST_FILES(docs.contents, paths => ARRAY<STRING>[])',
  ]) {
    const refused = await client.check(source, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.notEqual(('report' in refused ? refused.report.verdict : undefined), 'verified', inspect(refused, {depth: 8}));
    await assert.rejects(client.startSource(source, {format: 'sql'}), {code: 'SubmissionNotAccepted'});
  }
  assert.equal(verified.length, originals.length);
  for (const subject of verified) {
    assert.deepEqual(subject.request.paths, []);
    assert.equal(subject.origins.paths, 'literal');
    assert.match(subject.request_cid, /^sha256:[a-f0-9]{64}$/u);
  }
  assert.equal(value.secretCalls(), 0, 'empty exact selection performs no GCS operation');
  assert.equal(requests, 0);
  assert.ok(cold);
  for (const close of value.closers.splice(0).reverse()) await close();
  for (const {ref, description} of originals) {
    const reopened = readColdGcsResult(cold, ref);
    assert.notEqual(reopened.pid, process.pid);
    assert.deepEqual(reopened.ref, ref);
    assert.equal(reopened.state, 'succeeded');
    assert.equal(reopened.control?.physical_stop, 'confirmed');
    assert.deepEqual(reopened.description, description);
    assert.deepEqual(reopened.rows, []);
    assert.equal(reopened.credentialReads, 0);
  }
  assert.equal(requests, 0);
});

for (const [scenario, outcome] of [
  ['complete', 'publishes the standard GCS listing across pages'],
  ['cancel', 'stops the standard GCS listing while the second page is held'],
  ...Array.from({length: 11}, (_, offset) => {
    const rows = 38 + offset;
    return [rows, `publishes ${rows} rows within the listing evidence envelope`] as const;
  }),
  [64, 'publishes 64 rows with version and MIME reports'],
  [257, 'publishes 257 rows using the adopted listing evidence workspace'],
  ['oversized-evidence', 'refuses oversized evidence before the next page and retires the listing Ledger'],
] as const) {
test(`public ${entrance} LIST_FILES ${outcome}`, {timeout: 20000}, async t => {
  const token = 'local-gcs-fixture-token';
  const exceedsEvidence = scenario === 'oversized-evidence';
  const rowCount = typeof scenario === 'number' ? scenario : exceedsEvidence ? 64 : undefined;
  const extendedListing = scenario === 257;
  const listingRows = extendedListing ? scenario : rowCount === undefined ? 3 : 64;
  const value = await fixture(t, {token, listingRows});
  const nameDigits = extendedListing ? 3 : 2;
  const requests: (string | null)[] = [];
  const bytesSent: number[] = [];
  const held = Promise.withResolvers<void>();
  const stopped = Promise.withResolvers<void>();
  const name = value.profile.prefix + 'fixture.pdf';
  const mimeBytes = exceedsEvidence ? 1024 : (extendedListing ? 64 : rowCount === 64 ? 256 : 0);
  const mediaPrefix = 'Application/PDF;v="';
  const contentType = mimeBytes === 0 ? 'Application/PDF' :
    mediaPrefix + 'x'.repeat(mimeBytes - mediaPrefix.length - 1) + '"';
  if (mimeBytes > 0) assert.equal(Buffer.byteLength(contentType), mimeBytes);
  const item = {bucket: value.profile.bucket, name,
    generation: rowCount === 64 || extendedListing ? '18446744073709551615' : '2', size: '12', contentType};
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
      ...item, name: name + String(start + index).padStart(nameDigits, '0'),
    }));
    const next = pageTokens[page + 1];
    const body = JSON.stringify({kind: 'storage#objects', items,
      ...(next === undefined ? {} : {nextPageToken: next})});
    bytesSent.push(Buffer.byteLength(body));
    response.writeHead(200, {'content-type': 'application/json', 'content-encoding': 'identity'});
    response.end(body);
  });
  const cleanupEvents: Parameters<LocalRunObserver>[1][] = [];
  const observe: LocalRunObserver = (operation, detail) => {
    if (operation === 'dispatch_cleanup_completed') cleanupEvents.push(detail);
  };
  const client = await connectFixture(t, entrance, value, scenario === 'complete' ? {observe} : {});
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
  const submissionRef = extendedListing ? client.newSubmission() : undefined;
  const run = await client.startSource(sql, submissionRef === undefined
    ? {format: 'sql'} : {format: 'sql', submissionRef}).catch(async error => {
    if (submissionRef !== undefined) {
      // Preserve the original rejection. One read of its own Submission can
      // tell preparation from a failure after the original listing began.
      const getCount = requests.length;
      const receivedBytes = bytesSent.reduce((total, size) => total + size, 0);
      const failure = listingSubmissionFailure(error);
      const lookupSignal = AbortSignal.timeout(2000);
      try {
        const original = await client.lookupSubmission(submissionRef, {signal: lookupSignal});
        const state = original.kind === 'ready'
          ? await (await client.attach(original.admission.ref, {signal: lookupSignal})).status({signal: lookupSignal})
          : undefined;
        t.diagnostic(JSON.stringify({entrance, getCount, receivedBytes, failure,
          credentialReads: value.secretCalls(), submission: original.kind,
          runStatus: state?.status, revision: state?.revision, physicalStop: state?.control?.physical_stop,
          terminalCode: state?.terminal_error?.code, lookupAdditionalGets: requests.length - getCount}));
      } catch (lookupError) {
        t.diagnostic(JSON.stringify({entrance, getCount, receivedBytes, failure, credentialReads: value.secretCalls(),
          submissionLookup: lookupError instanceof Error && 'code' in lookupError ? lookupError.code : 'unavailable',
          lookupAdditionalGets: requests.length - getCount}));
      }
    }
    throw error;
  });
  const terminal = await run.wait({signal});
  if (exceedsEvidence) {
    assert.equal(terminal.status, 'failed', inspect(terminal, {depth: 8}));
    assert.equal(terminal.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.result_availability.files?.state, 'unavailable');
    assert.deepEqual(requests, [null, 'next'], 'the advertised third page is never requested');
    assert.equal(bytesSent.length, 2);
    const attached = await client.attach(run.ref);
    assert.equal((await attached.status()).result_availability.files?.state, 'unavailable');
    return;
  }
  assert.equal(terminal.status, 'succeeded', inspect(terminal, {depth: 8}));
  const expected = rowCount !== undefined ? Array.from({length: rowCount}, (_, index) => ({
    name: name + String(index).padStart(nameDigits, '0'),
    media_type: contentType.replace('Application/PDF', 'application/pdf'),
  })) : [{name, media_type: 'application/pdf'}];
  assert.deepEqual(await run.result('files').all(), expected);
  assert.deepEqual(await (await client.attach(run.ref)).result('files').all(), expected);
  assert.deepEqual(requests, [null, 'next']);
  if (scenario === 'complete') {
    assert.equal(cleanupEvents.length, 1);
    assert.deepEqual(cleanupEvents[0].ref, run.ref);
    assert.equal(typeof cleanupEvents[0].resourceUsage, 'object');
    assert.ok(cleanupEvents[0].resourceUsage);
    value.closers.push(async () => {assert.equal(cleanupEvents.length, 1);});
  }
});
}
}

function readColdGcsResult(input: ConfiguredHostFixture, ref: unknown, resultName = 'files', unavailable = false) {
  const httpHost = import.meta.resolve('@actql/local-node/http-host');
  const sdk = new URL('../../../../packages/sdk/index.mjs', import.meta.url).href;
  const nodeSdk = import.meta.resolve('@actql/node');
  const program = `
    import assert from 'node:assert/strict';
    import {readFileSync} from 'node:fs';
    import {createServer} from 'node:https';
    import {getCACertificates, setDefaultCACertificates} from 'node:tls';
    import {openInstalledRemoteHttpHost} from ${JSON.stringify(httpHost)};
    import {connect} from ${JSON.stringify(sdk)};
    const input = JSON.parse(readFileSync(0, 'utf8'));
    import {subscribe} from 'node:diagnostics_channel';
    let requests = 0;
    for (const channel of ['undici:request:create', 'http.client.request.start']) {
      subscribe(channel, () => requests++);
    }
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
      let rows, description;
      if (input.unavailable) {
        await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
      } else {
        rows = await result.all();
        description = await result.describe();
      }
      console.log(JSON.stringify({pid: process.pid, state: status.status, control: status.control,
        ref: run.ref, runId: status.run_id, revision: status.revision, problem: status.terminal_error,
        rows, description, credentialReads, requests}));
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
    input: JSON.stringify({...input, ref, resultName, unavailable}), encoding: 'utf8', timeout: 12000,
  }));
}

for (const entrance of ['Local', 'HTTPS'] as const) {
for (const storedGzip of [false, true]) {
  test(`public ${entrance} GCS keyed Content publishes from the original Store and reads it in another process${storedGzip ? ' with stored gzip' : ''}`,
    {timeout: 20000}, async t => {
      const token = 'local-gcs-keyed-fixture';
      const value = await fixture(t, {token, resources: ['contents', 'files', 'objects']});
      const first = storedGzip ? {
        body: Buffer.from("H4sIAAAAAAAC/zM0MjYxNTO3sAQAJjn0ywkAAAA=", 'base64'), crc32c: 'c3vXZg==',
        contentCid: 'sha256:0572c0ae17ae8a4668987e197bdc83f34dcbcc1120a489ffe42cde9b03b649f4', contentEncoding: 'gzip',
      } : {body: Buffer.from('123456789'), crc32c: '4waSgw==',
        contentCid: 'sha256:15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225'};
      const objects = [
        {name: value.profile.prefix + 'first%2F.pdf', ...first},
        {name: value.profile.prefix + 'second.pdf', body: Buffer.from('9876543210'), crc32c: '8NKNIA==',
          contentCid: 'sha256:7619ee8cea49187f309616e30ecf54be072259b43760f1f550a644945d5572f2'},
      ].map(({name, body, crc32c, contentCid, contentEncoding}) => ({body, contentCid, item: {
        bucket: value.profile.bucket, name, generation: '2', metageneration: '3',
        size: String(body.length), contentType: 'application/pdf', crc32c, contentEncoding,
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
        const name = decodeURIComponent(url.pathname.slice(container.length + 1));
        const object = objects.find(({item}) => name === item.name);
        assert.ok(object);
        assert.equal(url.pathname, `${container}/${encodeURIComponent(object.item.name)}`);
        assert.equal(url.searchParams.get('generation'), object.item.generation);
        const media = url.searchParams.get('alt') === 'media';
        const gzip = media && object.item.contentEncoding === 'gzip';
        assert.equal(request.headers['accept-encoding'], gzip ? 'gzip' : 'identity');
        if (media) {
          assert.ok(visits.includes(`metadata:${object.item.name}`));
          assert.equal(url.searchParams.get('ifMetagenerationMatch'), object.item.metageneration);
        }
        visits.push(`${media ? 'media' : 'metadata'}:${object.item.name}`);
        if (gzip) {
          assert.equal(request.headers.range, `bytes=0-${object.body.length - 1}`);
          reply.writeHead(206, {'content-type': 'application/pdf', 'content-encoding': 'gzip',
            'content-range': `bytes 0-${object.body.length - 1}/${object.body.length}`,
            'x-goog-generation': object.item.generation, 'x-goog-metageneration': object.item.metageneration});
        } else {
          reply.writeHead(200, {'content-type': media ? 'application/pdf' : 'application/json'});
        }
        reply.end(media ? object.body : JSON.stringify(object.item));
      });
      let cold: ConfiguredHostFixture | undefined;
      const client = await connectFixture(t, entrance, value, {
        results: ['files', 'objects'], onConfigured: input => {cold = input;},
      });
      const expected = objects.map(({item, body, contentCid}) => ({
        name: item.name, mediaType: item.contentType, contentCid, sizeBytes: body.length,
      }));
      const program = acceptancePrograms(value, expected).capture;
      const check = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(('report' in check ? check.report.verdict : undefined), 'verified');
      const upload = {
        ...program,
        stages: program.stages.map(stage => ({...stage, effects: {upload: {command: {
          from: {result: 'files'},
          target: {published_store: {target_ref: 'connector://storage/objects',
            mapping_ref: 'mapping:storage.gcs.objects.upload.v1'}},
          contract: 'command:storage.gcs.upload.v1',
          input: {name: {field: 'name'}, content: {field: 'content'}},
        }}}})),
      };
      const plan = await client.plan(upload, {kind: 'program'});
      assert.equal(plan.version, 'actql-effectful-static-plan-view/0.1');
      assert.equal(plan.computation.plan_view.provider_io, 0);
      assert.deepEqual(plan.effect_set.members.map(member => [member.effect_id, member.effect_kind]),
        [['upload', 'command']]);
      assert.deepEqual(visits, []);
      assert.equal(value.secretCalls(), 0);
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
      const scan = {version: 'actql/0.1', id: 'gcs-same-site-objects', stages: [{id: 'scan',
        inputs: {objects: {connector: 'storage', resource: 'objects', view: 'records', request: {prefix: null}}},
        steps: [{from: 'objects', filter: 'true', as: 'listed'},
          {from: 'listed', select: ['name'], as: 'names'}],
        results: {objects: {from: 'names', fields: ['name']}}}],
        results: {objects: {from: {stage: 'scan', result: 'objects'}}}};
      const readObjects = await client.startSource(JSON.stringify(scan), {format: 'json', signal});
      assert.equal((await readObjects.wait({signal})).status, 'succeeded');
      assert.deepEqual(await readObjects.result('objects').all(), expected.map(({name}) => ({name})));
      assert.equal(visits.at(-1), 'listing');
      const sent = [...visits];
      assert.ok(cold);
      for (const close of value.closers.splice(0).reverse()) await close();
      const reopened = readColdGcsResult(cold, run.ref);
      assert.notEqual(reopened.pid, process.pid);
      assert.deepEqual(reopened.ref, run.ref);
      assert.equal(reopened.state, 'succeeded');
      assert.equal(reopened.runId, terminal.run_id);
      assert.equal(reopened.revision, terminal.revision);
      assert.equal(reopened.control?.physical_stop, 'confirmed');
      assert.equal(reopened.credentialReads, 0);
      assert.deepEqual(reopened.rows, rows);
      assert.deepEqual(visits, sent);
    });
}

}

test('public Local GCS keyed Content returns metadata without fetching the body after the selected Site changes',
  {timeout: 45_000}, async t => {
    const token = 'local-gcs-keyed-site-fixture';
    const value = await fixture(t, {token});
    const expected = {name: value.profile.prefix + 'fixture.pdf', mediaType: 'application/pdf',
      contentCid: 'sha256:15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225', sizeBytes: 9};
    const item = {bucket: value.profile.bucket, name: expected.name, generation: '2', metageneration: '3',
      size: '9', contentType: expected.mediaType, crc32c: '4waSgw=='};
    const metadataReturned = Promise.withResolvers<void>();
    const visits: string[] = [];
    const site = value.profile.siteProfilePath;
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journalPath = join(value.directory, stateDirectory, journalDatabaseFile);
    const credentialUses = () => {
      const journal = new DatabaseSync(journalPath, {readOnly: true});
      try {
        return journal.prepare(`SELECT namespace, claim_key, ordinal FROM actql_claims
          WHERE namespace GLOB 'native-credential-use:*' ORDER BY namespace, ordinal`).all();
      } finally { journal.close(); }
    };
    let original: Buffer | undefined;
    let metadataUses: ReturnType<typeof credentialUses> | undefined;
    await mockGcsProvider(t, value, (request, reply) => {
      assert.equal(request.method, 'GET');
      assert.equal(request.headers.authorization, `Bearer ${token}`);
      const url = new URL(request.url!, 'https://storage.googleapis.com');
      const listing = '/storage/v1/b/actql-fixture/o';
      if (url.pathname === listing) {
        visits.push('listing');
        reply.writeHead(200, {'content-type': 'application/json'});
        reply.end(JSON.stringify({kind: 'storage#objects', items: [item]}));
        return;
      }
      assert.equal(decodeURIComponent(url.pathname), `${listing}/${item.name}`);
      assert.equal(url.searchParams.get('generation'), item.generation);
      if (url.searchParams.get('alt') === 'media') {
        visits.push('media');
        reply.writeHead(200, {'content-type': item.contentType});
        reply.end('123456789');
        return;
      }
      visits.push('metadata');
      assert.equal(original, undefined);
      metadataUses = credentialUses();
      original = readFileSync(site);
      writeFileSync(site, canonicalJson({...JSON.parse(original.toString('utf8')), siteGeneration: 2}));
      reply.once('close', () => {
        assert.equal(reply.writableFinished, true);
        metadataReturned.resolve();
      });
      reply.writeHead(200, {'content-type': 'application/json'});
      reply.end(JSON.stringify(item));
    });
    let cold: ConfiguredHostFixture | undefined;
    const client = await connectFixture(t, 'Local', value, {onConfigured: input => {cold = input;}});
    const program = acceptancePrograms(value, [expected]).capture;
    const signal = AbortSignal.timeout(25_000);
    let ref: import('@actql/sdk').RunReference;
    let terminal: import('@actql/sdk').RunState;
    try {
      const run = await client.startSource(JSON.stringify(program), {format: 'json', signal});
      ref = run.ref;
      // The changed installation can refuse a public observation. Read the
      // actual saved terminal and publication while the Site is still changed.
      const journal = new DatabaseSync(journalPath, {readOnly: true});
      try {
        const record = journal.prepare(`SELECT
          json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS wire
          FROM actql_records WHERE namespace = 'client_submitted_intents'
          AND json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.run_definition_cid') = ?`);
        let wire = record.get(ref.runDefinitionCid)?.wire;
        while (typeof wire !== 'string') {
          await delay(10, undefined, {signal});
          wire = record.get(ref.runDefinitionCid)?.wire;
        }
        terminal = JSON.parse(wire);
        assert.deepEqual(visits, ['listing', 'metadata']);
        assert.equal(terminal.status, 'failed');
        assert.equal(terminal.control?.physical_stop, 'confirmed');
        assert.equal(terminal.result_available, false);
        assert.equal(journal.prepare(`SELECT COUNT(*) AS count FROM actql_records
          WHERE namespace IN ('public_index', 'publication_payload')`).get()?.count, 0);
      } finally { journal.close(); }
      await metadataReturned.promise;
      assert.equal(metadataUses?.length, 2);
      assert.deepEqual(credentialUses(), metadataUses);
      assert.equal(value.secretCalls(), 2);
    } finally {
      if (original !== undefined) await writeFile(site, original);
      for (const close of value.closers.splice(0).reverse()) await close();
    }

    assert.ok(cold);
    const saved = readColdGcsResult(cold, ref, 'files', true);
    assert.notEqual(saved.pid, process.pid);
    assert.deepEqual(saved.ref, ref);
    assert.equal(saved.runId, terminal.run_id);
    assert.equal(saved.revision, terminal.revision);
    assert.equal(saved.state, terminal.status);
    assert.deepEqual(saved.control, terminal.control);
    assert.deepEqual(saved.problem, terminal.terminal_error);
    assert.equal(saved.credentialReads, 0);
    assert.equal(saved.requests, 0);
    assert.deepEqual(credentialUses(), metadataUses);
  });

test('public Local GCS keyed Content stops an unfinished TLS body at the adopted deadline',
  {timeout: 45_000}, async t => {
    const token = 'local-gcs-keyed-deadline';
    const value = await fixture(t, {token, resources: ['contents', 'files', 'objects']});
    const expected = {name: value.profile.prefix + 'fixture.pdf', mediaType: 'application/pdf',
      contentCid: 'sha256:15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225', sizeBytes: 9};
    const item = {bucket: value.profile.bucket, name: expected.name, generation: '2', metageneration: '3',
      size: '9', contentType: expected.mediaType, crc32c: '4waSgw=='};
    const visits: string[] = [];
    const bodyReturned = Promise.withResolvers<void>();
    let mediaStarted: number | undefined;
    let mediaReturned: number | undefined;
    await mockGcsProvider(t, value, (request, reply) => {
      assert.equal(request.method, 'GET');
      assert.equal(request.headers.authorization, `Bearer ${token}`);
      const url = new URL(request.url!, 'https://storage.googleapis.com');
      const container = '/storage/v1/b/actql-fixture/o';
      if (url.pathname === container) {
        assert.equal(url.searchParams.get('prefix'), value.profile.prefix);
        visits.push('listing');
        reply.writeHead(200, {'content-type': 'application/json'});
        reply.end(JSON.stringify({kind: 'storage#objects', items: [item]}));
        return;
      }
      assert.equal(decodeURIComponent(url.pathname), `${container}/${item.name}`);
      assert.equal(url.searchParams.get('generation'), item.generation);
      if (url.searchParams.get('alt') !== 'media') {
        visits.push('metadata');
        reply.writeHead(200, {'content-type': 'application/json'});
        reply.end(JSON.stringify(item));
        return;
      }
      assert.equal(url.searchParams.get('ifMetagenerationMatch'), item.metageneration);
      visits.push('media');
      mediaStarted = performance.now();
      reply.once('close', () => {
        assert.equal(reply.writableFinished, false);
        mediaReturned = performance.now();
        bodyReturned.resolve();
      });
      reply.writeHead(200, {'content-type': item.contentType, 'content-length': item.size});
      reply.write('123');
    });
    let cold: ConfiguredHostFixture | undefined;
    const client = await connectFixture(t, 'Local', value, {
      lookupPolicy: {...hostLookupExecutionPolicy, max_total_duration_ms: 6000},
      onConfigured: input => {cold = input;},
    });
    const program = acceptancePrograms(value, [expected]).capture;
    const signal = AbortSignal.timeout(25_000);
    const run = await client.startSource(JSON.stringify(program), {format: 'json', signal});
    const terminal = await run.wait({until: 'terminal', signal});
    t.diagnostic(JSON.stringify({visits, status: terminal.status, problem: terminal.terminal_error,
      physicalStop: terminal.control?.physical_stop, mediaReturned: mediaReturned !== undefined,
      mediaMilliseconds: mediaStarted === undefined || mediaReturned === undefined ? undefined :
        Math.round(mediaReturned - mediaStarted)}));
    assert.equal(terminal.status, 'failed');
    assert.deepEqual(visits, ['listing', 'metadata', 'media']);
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    await bodyReturned.promise;
    await assert.rejects(run.result('files').all(), {code: 'ResultUnavailable', rowsYielded: 0});

    assert.ok(cold);
    for (const close of value.closers.splice(0).reverse()) await close();
    const saved = readColdGcsResult(cold, run.ref, 'files', true);
    assert.notEqual(saved.pid, process.pid);
    assert.deepEqual(saved.ref, run.ref);
    assert.equal(saved.runId, terminal.run_id);
    assert.equal(saved.revision, terminal.revision);
    assert.equal(saved.state, terminal.status);
    assert.deepEqual(saved.control, terminal.control);
    assert.deepEqual(saved.problem, terminal.terminal_error);
    assert.equal(saved.credentialReads, 0);
    assert.equal(saved.requests, 0);
    t.diagnostic(JSON.stringify({producerPid: process.pid, coldPid: saved.pid, runId: saved.runId,
      revision: saved.revision, addedCredentials: saved.credentialReads, addedProviderRequests: saved.requests}));
    assert.deepEqual(terminal.terminal_error, {code: 'ACTQL_E_EXECUTION_LIMIT',
      message: 'Source read exceeded its duration limit'});
  });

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
        observe: operation => {if (operation === 'physical_start_reserved') starts++;},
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

async function checkUnusedAdoptedSources(t: TestContext, sourceCount: number) {
  const fixtures = await Promise.all(['unused-first', 'unused-second', 'unused-third'].map(async connectorId =>
    ({connectorId, value: await fixture(t, {prefix: 'unused/'})})));
  const {directory, resolveSecret} = fixtures[0]!.value;
  const selections = fixtures.map(({connectorId, value}) => {
    const siteFile = connectorId + '.json';
    const profile = {...value.profile, connectorId, siteProfilePath: join(directory, 'source', siteFile)};
    const site = {...value.site, namespaceId: connectorId, siteKey: connectorId, credentialAuthorityId: connectorId};
    return {profile, site, siteFile, resources: value.resources, sourceConnection: 'gcs:fixture-project/actql-fixture'};
  });
  for (let index = selections.length; index < sourceCount; index++) {
    const connectorId = 'unused-' + index;
    const siteFile = connectorId + '.json';
    const original = selections[index % fixtures.length]!;
    const profile = {...original.profile, connectorId, siteProfilePath: join(directory, 'source', siteFile)};
    const site = {...original.site, namespaceId: connectorId, siteKey: connectorId,
      credentialAuthorityId: connectorId, journalRoot: join(directory, connectorId)};
    selections.push({...original, profile, site, siteFile});
  }
  const environment = combineSourceFixtureEnvironments(baseEnvironmentWire, ...selections.map(({profile}) =>
    gcsSourceFixtureEnvironment(baseEnvironmentWire, gcsSourceFixtureData(profile)).wire));
  assert.deepEqual(JSON.parse(environment).connector_catalogs.map((item: {connector_id: string}) =>
    item.connector_id).sort(), selections.map(item => item.profile.connectorId).sort());
  let requests = 0;
  const count = () => { requests++; };
  for (const channel of ['undici:request:create', 'http.client.request.start']) {
    subscribe(channel, count);
    t.after(() => { unsubscribe(channel, count); });
  }
  const selectedFiles = ['source-installation.json', ...selections.map(({siteFile}) => siteFile)];
  const selectedBytes = (source: string) => Promise.all(selectedFiles.map(file => readFile(join(source, file))));
  let authored: readonly Buffer[] | undefined;
  await adoptHttpsSiteForTest({directory, ...selections[0]!, additionalSources: selections.slice(1),
    environment, realization: 'source-free-values', results: ['answer'],
    async prepareOperator(source) {
      authored = await selectedBytes(source);
      const settings = authored[0]!;
      assert.equal(JSON.parse(settings.toString('utf8')).native.source.sites.length, sourceCount);
      if (sourceCount === 129) assert.ok(settings.byteLength > 65536);
      t.diagnostic(`Adopting ${sourceCount} Site originals from ${settings.byteLength} bytes`);
    }});
  assert.ok(authored);
  const inventory = () => readdir(join(directory, 'source'), {recursive: true}).then(files => files.sort());
  const original = await inventory();
  assert.deepEqual(await selectedBytes(join(directory, 'source')), authored);
  const source = await readFile(new URL('../../../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
  const {connect} = await import('@actql/node');
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, resolveSourceSecret: resolveSecret}});
  const {ref, rows, description} = await (async () => {
    const run = await client.startSource(source, {format: 'json'});
    const status = await run.wait({signal: AbortSignal.timeout(20000)});
    assert.equal(status.status, 'succeeded');
    assert.equal(status.control?.physical_stop, 'confirmed');
    const result = run.result('answer');
    const rows = await result.all();
    assert.deepEqual(rows, [{id: 1}, {id: 2}]);
    const description = await result.describe();
    return {ref: run.ref, rows, description};
  })().finally(() => client.close());
  const cold = readColdGcsResult({entrance: 'Local', directory}, ref, 'answer');
  assert.notEqual(cold.pid, process.pid);
  assert.equal(cold.state, 'succeeded');
  assert.deepEqual(cold.ref, ref);
  assert.deepEqual(cold.rows, rows);
  assert.deepEqual(cold.description, description);
  assert.equal(cold.credentialReads, 0);
  assert.equal(cold.requests, 0);
  assert.deepEqual(await inventory(), original);
  assert.deepEqual(await selectedBytes(join(directory, 'source')), authored);
  for (const {site} of selections) await assert.rejects(readdir(site.journalRoot), {code: 'ENOENT'});
  for (const {value} of fixtures) assert.equal(value.secretCalls(), 0);
  assert.equal(requests, 0);
}

test('three adopted GCS Sources stay unused across Values and a cold Local Result read', async t => {
  await t.test('three independently prepared Sites', t => checkUnusedAdoptedSources(t, 3));
  await t.test('129 Sites preserve their original inventory', t => checkUnusedAdoptedSources(t, 129));
});
