import {AcquisitionOpenError} from '../../../host-common/acquisition-outcome.mjs';
// The standard installed Host reading a Salesforce source: an explicit
// publication, a Host start that restores it without provider I/O,
// discovery, Program Check, acquisition and computation through the public
// Client, and the Named Result read. The org is a local HTTPS mock.
import assert from 'node:assert/strict';
import {checked} from '../../../host-common/runtime-result.mjs';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import {access, mkdir, mkdtemp, readFile, readdir, realpath, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {basename, join, sep} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import test, {after, type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import * as generatedCommon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from
  '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {connect, getSubmissionOutcome, type RunReference, type SubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import {openInstalledRemoteHttpHost, publishInstalledEffect} from
  '../../../host-node/embedded-local.mjs';
import {openHostInitializationPreparation, closeHostInitializationPreparation}
  from '../../../local-node/request-preparation-adapter.mjs';
import {createInstalledHostServices, retireInstalledSourceInitialization, closeInstalledAccountConstruction}
  from '../../../host-node/installed-host-services.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {splitSourceAliasProfile} from '../../../host-node/source-alias-publication.mjs';
import {INSTALLED_SALESFORCE_SITE_VERSION} from
  '../host/installed-salesforce-site.mjs';
import {INSTALLED_SALESFORCE_SOURCE_VERSION,
  publishInstalledSalesforceSource} from
  '../host/installed-salesforce-source.mjs';
import {numberText, openSalesforceEffectSiteFixture} from
  './salesforce-effect-site.fixture.mjs';
import {effectProgram} from './installed-salesforce-effect.fixture.mjs';
import {writeSyntheticHistoricalHeldSalesforce}
  from '../../../../scripts/fixtures/synthetic-historical-held-salesforce.mjs';
import {syntheticHeldSnapshot} from '../../../../scripts/fixtures/synthetic-historical-held-values.mjs';

const sqliteRecorderUrl = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {registerSqliteOpenRecorder, sqliteOpens} = await import(sqliteRecorderUrl.href);

type Client = Awaited<ReturnType<typeof connect>>;
type CompletedCheck = Extract<Awaited<ReturnType<Client['check']>>, {outcome: 'completed'}>;
type RequestLookup = Awaited<ReturnType<Client['lookupRequest']>>;
type EndableLookup = RequestLookup & {state?: Extract<RequestLookup, {kind: 'held'}>['state']};
type FoundLookup = Extract<RequestLookup, {kind: 'found'}>;
type NotAccepted = Extract<SubmissionOutcome, {kind: 'not_accepted'}>;
type PreparationFailed = Extract<SubmissionOutcome, {kind: 'preparation_failed'}>;
type SavedSnapshot = Awaited<ReturnType<typeof syntheticHeldSnapshot>>;
type PublishedEffect = Awaited<ReturnType<typeof import('../host/installed-salesforce-effect.mjs').publishInstalledSalesforceEffect>>;
type SourceLoader = typeof import('../../../host-node/installed-source.mjs').loadInstalledSource;
type SourceAdapter = Awaited<ReturnType<typeof import('../../../host-node/installed-row-source.mjs').createInstalledRowSource>>;
type SourceAuthorize = Awaited<ReturnType<typeof import('../../../host-node/installed-row-source-authorization.mjs').installRowSourceAuthorization>>['authorize'];
type PreparedSource = Awaited<ReturnType<SourceAdapter['prepare']>>;
type CheckedSource = {requirementCid?: string; sourceDataPolicyCid: string};
type InstalledSourceRuntime = Parameters<SourceLoader>[1]['moon'] &
  NonNullable<Parameters<typeof createInstalledHostServices>[0]>['moon'];
type CaptureRuntime = {
  clientProgramPrepareMultiCapturedLocalInstalledLedger(prepared: unknown,
    capacities: unknown[], transferBytes: bigint[], executionBytes: bigint[],
    registry: unknown, values: string, fragment?: string, ordered?: string): unknown;
  clientProgramIdentifyRowCaptureSourceRelation(source: unknown, capture: unknown): {$tag: number};
  clientProgramSalesforceQueryReadValueViolation?(plan: unknown, issue: unknown): string | undefined;
};
type FixtureOptions = Parameters<typeof openSalesforceEffectSiteFixture>[1];
type InstallationOptions = Pick<FixtureOptions, 'extraObjects' | 'writableObjects' | 'queryFailureStatus' |
  'queryFailureOnRequest' | 'storedRecords' | 'recordsByResource' | 'queryPageSize' | 'queryResponse' |
  'temporalFields' | 'numberFields' | 'numberNativeType' | 'multiPicklistFields' | 'geolocationFields' |
  'addressFields' | 'addressCodes' | 'addressCustom'> &
  {readable?: string[]; sourceResources?: string[]; retainedRelationOutput?: boolean; secondInstallation?: boolean};
type OpenOptions = Pick<Parameters<typeof openInstalledRemoteHttpHost>[0], 'authenticate' | 'authorization'>;
type SourcePublishOptions = Parameters<typeof publishInstalledSalesforceSource>[1];
type SourcePublication = Awaited<ReturnType<typeof publishInstalledSalesforceSource>>;
type SourceView = {resource: string; source_ref: string; view_cid: string};
type VisibleAlias = {name: string; sourceRef: string; sourceViewContractCid: string; schemaContractCid: string};
type ObservationDetails = {ref: RunReference; task: number; outputRepresentations: {representation: string}[];
  resourceUsage: Record<string, string>};
type Observation = {name: string; detail: ObservationDetails};
type HostError = Error & {code?: string; primaryFailure?: HostError; cause?: HostError;
  cleanupPending?: boolean; cleanupErrors?: {owner: string; error: unknown}[];
  cleanupHandle?: {status(): {pending: boolean; owners?: string[]}; retry(): Promise<{pending: boolean}>};
  fields?: readonly string[]; outcome?: string; violation?: {kind: string; field: string};
  failures?: Record<string, HostError | undefined>[]};
type CleanupFailure = HostError & {cleanupHandle: NonNullable<HostError['cleanupHandle']>};
type Setup = Awaited<ReturnType<typeof installation>>;
type Historical = Awaited<ReturnType<typeof writeSyntheticHistoricalHeldSalesforce>>;
type StartupAdapter = Awaited<ReturnType<SourceLoader>> & SourceAdapter;

const commonMoon = generatedCommon as typeof generatedCommon & FixtureOptions['commonMoon'] & InstalledSourceRuntime & CaptureRuntime;
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce &
  FixtureOptions['salesforceMoon'] & SourcePublishOptions['providerMoon'];
const repository = fileURLToPath(new URL('../../../../', import.meta.url));
const scratch = join(repository, '_build', 'salesforce-standard-host');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'host.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'host.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
after(() => process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1'
  ? console.error(`Salesforce standard Host TLS custody retained: ${tlsRoot}`)
  : rm(tlsRoot, {recursive: true, force: true}));

const owner = userInfo().username;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const runtimeBundleCid = `sha256:${createHash('sha256').update(
  await readFile(new URL(
    '../../../../_build/js/release/build/connectors_builtin_node/' +
    'connectors_builtin_node.js', import.meta.url))).digest('hex')}`;
const secret = async () => 'test-only-secret';

// The real Host acquires this namespace only when a physical snapshot lease
// starts. Check no residual files in either state; absence is not a cleanup
// ACK and never replaces the original resource/child/close assertions below.
async function assertNoSnapshotFiles(t: TestContext, root: string) {
  let entries;
  try { entries = await readdir(join(root, 'state', 'carrier-snapshots')); }
  catch (error) {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
    t.diagnostic('Snapshot namespace was not acquired; no namespace ACK inferred');
    return;
  }
  assert.deepEqual(entries, []);
}

// Call after the original Host close drains dispatch. Public wait can see a
// committed Store index before the dispatch emits its computed observation.
function assertRetainedFileOutputs(observations: readonly Observation[], ref: RunReference) {
  const computed = observations.filter(({name, detail}) =>
    name === 'computed' && detail.ref.runDefinitionCid === ref.runDefinitionCid);
  assert.equal(computed.length, 1, 'one computed observation for the original Run');
  assert.deepEqual(computed[0]!.detail.ref, ref);
  const {outputRepresentations} = computed[0]!.detail;
  assert.ok(outputRepresentations?.length > 0);
  assert.ok(outputRepresentations.every(value => value.representation === 'retained-file'));
}

// Checkpoint review for Hosts installed with Run-acceptance protection.
const reviewerKeys = generateKeyPairSync('ed25519');
const hostKeys = generateKeyPairSync('ed25519');
const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: (bytes: Uint8Array) => sign(null, bytes, reviewerKeys.privateKey)};
const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal']]);
// The provider Account cannot authorize Host observations. These exact Named
// Results are authored below; run/read never grants a Result or Source read.
const hostReadEntry = {entry_id:'host-results', outcome:'allow', exclusions:[],
  principal:{any_of:[owner]}, connection:{any_of:['actql-remote-host']},
  resource:{any_of:['result/answer','result/audit','result/consumed_a','result/consumed_b','result/joined','result/published','result/records','run']},
  operation:{any_of:['read']}};
const sourceHostAuthorization = {accountConfiguration:canonicalJson({
  version:'actql-execution-account-config/0.1', account_id:'salesforce-host-account',
  entries:[hostReadEntry,{entry_id:'source-run',outcome:'allow',exclusions:[],
    principal:{any_of:[owner]},connection:{any_of:['actql-remote-host']},
    // The installed Source declares this existing realization, not a provider
    // operation or a grant inferred from the Program/Result name.
    resource:{any_of:['salesforce-acquired']},operation:{any_of:['write']}}]})};
const checkpointAuthorization = <T extends object,>(extra?: T) => ({
  accountConfiguration: canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'host-account', entries: [hostReadEntry, {entry_id: 'host-run',
      outcome: 'allow', principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {any_of: ['write']},
      exclusions: []}]}),
  reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
    principalId: 'reviewer-principal', publicKey: pem(reviewerKeys.publicKey)}],
  reviewReaders: [],
  hostKey: {keyId: 'host-key', privateKey: pem(hostKeys.privateKey)},
  leaseMs: 10_000, ...extra});
const accountConfiguration = (orgId: string, readable: readonly string[], outcome = 'allow') =>
  canonicalJson({
  version: 'actql-execution-account-config/0.1',
  account_id: 'salesforce-source-account',
  entries: [{entry_id: 'records-read', outcome, exclusions: [],
    principal: {all: true}, connection: {any_of: [`salesforce:${orgId}`]},
    resource: {any_of: [...readable].sort()}, operation: {any_of: ['read']}}],
});
// The Program reads the declared records view (the compiler's scan, filter,
// select acquisition chain; the filter runs locally) and computes from it.
const program = JSON.stringify({version: 'actql/0.1', id: 'salesforce-read',
  stages: [
    {id: 'acquire',
      inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
      steps: [{filter: "Name <> 'record-2'", as: 'filtered'},
        {select: ['Id', 'Name', 'External_Key__c'], as: 'captured'}],
      results: {r: {from: 'captured',
        fields: ['Id', 'Name', 'External_Key__c']}}},
    {id: 'compute',
      inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
      steps: [{select: ['External_Key__c', 'Name'], as: 'out'}],
      results: {r: {from: 'out', fields: ['External_Key__c', 'Name']}}},
  ],
  results: {records: {from: {stage: 'compute', result: 'r'}}}});

async function installation(t: TestContext, {readable = ['Test_Record__c'],
  sourceResources = ['Test_Record__c'], extraObjects = [],
  writableObjects = [],
  queryFailureStatus, queryFailureOnRequest, storedRecords, recordsByResource,
  queryPageSize, queryResponse, temporalFields = false,
  numberFields = false, numberNativeType = 'double', multiPicklistFields = false,
  geolocationFields = false, addressFields = false, addressCodes = false, addressCustom = false,
  retainedRelationOutput = false,
  secondInstallation = false}: InstallationOptions = {}) {
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon, runInvocationCid: cid('1'), dispatchRequestCid: cid('2'),
    queryFailureStatus, queryFailureOnRequest, storedRecords,
    recordsByResource, queryPageSize, queryResponse, extraObjects,
    writableObjects,
    temporalFields,
    numberFields, numberNativeType, multiPicklistFields, geolocationFields,
    addressFields, addressCodes, addressCustom,
    optionalText: storedRecords !== undefined});
  const root = await mkdtemp(join(scratch, 'host-'));
  // Hosts close before their directory is removed.
  const closers: Array<() => unknown> = [];
  t.after(async () => {
    for (const close of closers.reverse()) await close();
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      console.error(`Salesforce standard Host custody retained: ${root}`);
    } else {
      await rm(root, {recursive: true, force: true});
    }
  });
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}));
  await writeFile(join(root, 'org-ca.crt'), org.credential.ca as Buffer);
  const siteDocument = {
    version: INSTALLED_SALESFORCE_SITE_VERSION, apiVersion: 'v62.0',
    cliAlias: 'actql-test', cliUsername: 'user@example.test',
    connectionRevision: 'connection-revision-a',
    credentialAuthorityId: 'host-credential-authority',
    credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    environment: 'test', instanceOrigin: org.origin,
    journalRoot: join(root, 'credential-journal'), orgId: org.orgId,
    siteGeneration: 1, siteKey: 'salesforce-site', namespaceId: 'namespace-a',
    caPath: join(root, 'org-ca.crt')};
  const sitePath = join(root, 'salesforce-site.json');
  await writeFile(sitePath, JSON.stringify(siteDocument));
  const profile = {version: INSTALLED_SALESFORCE_SOURCE_VERSION,
    siteProfilePath: sitePath,
    publicationPath: join(root, 'salesforce-publication.json'),
    connectorId: 'crm-main', resources: sourceResources,
    accountConfigurationWire: accountConfiguration(org.orgId, readable)};
  const profilePath = join(root, 'source-profile.json');
  await writeFile(profilePath, JSON.stringify(profile));
  const secondProfilePath = join(root, 'source-profile-other.json');
  if (secondInstallation) {
    const secondSitePath = join(root, 'salesforce-site-other.json');
    await writeFile(secondSitePath, JSON.stringify({...siteDocument,
      siteKey: 'salesforce-site-other',
      journalRoot: join(root, 'credential-journal-other')}));
    await writeFile(secondProfilePath, JSON.stringify({...profile,
      siteProfilePath: secondSitePath,
      publicationPath: join(root, 'salesforce-publication-other.json'),
      connectorId: 'crm-other', resources: ['Other_Record__c']}));
  }
  const hostRoot = join(root, 'state');
  const publishAliases = async (value: typeof profile & {queryAliases?: VisibleAlias[]},
    path: string, published: SourcePublication, namespace: string) => {
    // Visible aliases are explicit trusted installation metadata projected
    // from this same original publication, never guessed from a Program.
    // Salesforce's summary omits carrier_schema_cid; its same canonical view
    // body supplies the original output-schema reference instead.
    const sourceViews = published.declared.source_views.map(text => JSON.parse(text));
    value.queryAliases = (published.declared as typeof published.declared & {views: readonly SourceView[]}).views.map(view => {
      const original = sourceViews.find(body => body.contract_cid === view.view_cid);
      assert.ok(original, 'Alias must use the same original Salesforce view');
      return {name: `${namespace}.${view.resource}`, sourceRef: view.source_ref,
        sourceViewContractCid: view.view_cid, schemaContractCid: original.output.schema.cid};
    });
    await writeFile(path, JSON.stringify(value));
  };
  const publish = async () => {
    const first = await publishInstalledSalesforceSource(splitSourceAliasProfile(profile).providerProfile, {
      root: hostRoot, principalId: owner, moon: commonMoon,
      providerMoon: salesforceMoon,
      runtimeBundleCid, resolveSecret: secret});
    // These explicit fixture names are relation paths, not connector IDs:
    // crm-main/crm-other contain a hyphen and are not bare path identifiers.
    await publishAliases(profile, profilePath, first, 'crm_main');
    if (secondInstallation) {
      const second = JSON.parse(await readFile(secondProfilePath, 'utf8'));
      const publishedSecond = await publishInstalledSalesforceSource(splitSourceAliasProfile(second).providerProfile, {
        root: hostRoot, principalId: owner, moon: commonMoon,
        providerMoon: salesforceMoon,
        runtimeBundleCid, resolveSecret: secret});
      await publishAliases(second, secondProfilePath, publishedSecond, 'crm_other');
    }
    return first;
  };
  const open = async ({authenticate = (header?: string) =>
    tokens.get(header?.replace(/^Bearer /u, '') as string), authorization = sourceHostAuthorization}: Partial<OpenOptions> = {}) => {
    const host = await openInstalledRemoteHttpHost({directory: hostRoot,
      authenticate,
      ...(secondInstallation ? {sourceProfilePaths: [profilePath,
        secondProfilePath]} : {sourceProfilePath: profilePath}),
      authorization,
      resolveSourceSecret: secret, retainedRelationOutput});
    const server = createServer({key: tlsKey, cert: tlsCertificate},
      host.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    let closed = false, serverClosed = false;
    const close = async () => {
      if (closed) return;
      if (!serverClosed) {
        server.closeAllConnections?.();
        await new Promise<Error | undefined>(resolve => server.close(resolve));
        serverClosed = true;
      }
      try { await host.close(); }
      catch (failure) {
        // Observe this fresh original's supplied failure receipt only. Never
        // open a failed Store or turn this diagnostic into cleanup success.
        t.diagnostic(JSON.stringify({phase: 'original Host close', code: (failure as HostError | undefined)?.code,
          failures: (failure as HostError | undefined)?.failures?.map(item => Object.fromEntries(
            ['primary', 'close', 'cleanup', 'finish', 'release', 'preparation']
              .map(name => [name, item[name] === undefined ? undefined
                : {name: item[name]!.name, code: item[name]!.code, message: item[name]!.message}])))}));
        throw failure;
      }
      closed = true;
    };
    closers.push(close);
    const as = async (token: string) => {
      const connected = await connect({mode: 'remote',
        endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
        token, durability: 'durable'});
      closers.push(() => connected.close());
      return connected;
    };
    return {client: await as('owner-token'), as, close, host};
  };
  const queries = () => org.seen.filter(item =>
    item.path!.startsWith('/services/data/v62.0/query'));
  return {org, root, profile, profilePath, sitePath, siteDocument, publish,
    open, queries, retainCleanup: (close: () => unknown) => closers.push(close),
    connection: `salesforce:${org.orgId}`};
}

test('published Salesforce original views explicitly supply visible query aliases for Check', async t => {
  const setup = await installation(t, {numberFields: true});
  const publication = await setup.publish();
  const profile = JSON.parse(await readFile(setup.profilePath, 'utf8'));
  assert.equal(profile.queryAliases.length, 1);
  const [alias] = profile.queryAliases;
  const [catalogView] = JSON.parse(publication.declared.catalog).source_views;
  assert.equal(alias.name, 'crm_main.Test_Record__c');
  assert.equal(alias.sourceRef, 'connector://crm-main/Test_Record__c#records');
  assert.equal(alias.sourceViewContractCid, catalogView.contract_cid);
  assert.match(alias.schemaContractCid, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(alias.schemaContractCid, catalogView.output.schema.cid);
  const {client} = await setup.open();
  const before = setup.org.seen.length;
  const document = JSON.parse(numberProgram);
  document.stages[0].inputs.remote.view = 'records';
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  assert.equal(setup.org.seen.length, before);
  assert.equal(setup.queries().length, 0);
});

test('a Salesforce publication without explicit visible aliases remains protected at Check', async t => {
  const setup = await installation(t, {numberFields: true});
  await setup.publish();
  await writeFile(setup.profilePath, JSON.stringify({...setup.profile, queryAliases: []}));
  const {client} = await setup.open();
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
  assert.equal(setup.queries().length, 0);
});

test('public Client reads a published Salesforce source to a Named Result',
  async t => {
    const setup = await installation(t);
    const start = setup.org.seen.length;
    // A Host start without a publication refuses before any provider I/O.
    await assert.rejects(setup.open(), error => {
      assert.equal((error as HostError).code,'InstalledHostInitializationFailed');
      assert.equal((error as HostError).primaryFailure?.code,'SalesforcePublicationMissing');
      assert.strictEqual((error as HostError).cause,(error as HostError).primaryFailure,'The same missing publication remains primary');
      assert.equal((error as HostError).cleanupHandle!.status().pending,false);
      return true;
    });
    assert.equal(setup.org.seen.length, start);
    await setup.publish();
    const published = setup.org.seen.length;
    const {client} = await setup.open();
    // The Host start restored the publication without provider I/O.
    assert.equal(setup.org.seen.length, published);
    const listing = await client.resources(setup.connection);
    assert.deepEqual(listing.resources, [
      {name: 'Test_Record__c', outcome: 'described'}]);
    assert.equal(listing.snapshotComplete, false);
    assert.equal((await client.inspectResource(setup.connection,
      'Test_Record__c')).status, 'ready');
    // Check used only the published Catalog.
    assert.equal(setup.org.seen.length, published);
    const execution = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'salesforce-read-1'})});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const rows = await execution.result('records').all();
    // Independently expected from the org's stored records.
    assert.deepEqual(rows.map(row => [row.External_Key__c, row.Name]).sort(),
      [['key-1', 'record-1'], ['key-3', 'record-3']]);
    // Acquisition described the Resource (plan and recheck) and ran one
    // query; nothing was listed.
    const paths = setup.org.seen.slice(published).map(item =>
      decodeURIComponent(item.path!).split('?')[0]);
    assert.deepEqual(paths, [
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/query',
    ]);
    assert.equal(paths.includes('/services/data/v62.0/sobjects/'), false);
  });

test('public HTTPS first Salesforce Source submission retains its original in the combined Journal', async t => {
  const setup = await installation(t);
  await setup.publish();
  const recorder = registerSqliteOpenRecorder();
  syncBuiltinESMExports();
  t.after(() => {
    recorder.deregister();
    syncBuiltinESMExports();
  });
  const hostRoot = join(await realpath(setup.root), 'state');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const legacyNames = new Set(['client-requests.sqlite3', 'checkpoint-journal.sqlite3',
    'effect-ledger.sqlite3', 'delivery-attempts.sqlite3']);
  const observe = (phase: string, queries: number, from: number) => {
    const opened: string[] = sqliteOpens.slice(from);
    const local = opened.filter(path => path.startsWith(hostRoot + sep));
    const legacy = local.filter(path => legacyNames.has(basename(path)));
    const combined = local.filter(path => path === join(hostRoot, stateDirectory, journalDatabaseFile));
    assert.deepEqual(legacy, []);
    assert.ok(combined.length > 0);
    t.diagnostic(JSON.stringify({phase, queries, legacy: legacy.length, combined: combined.length}));
  };
  const initialOpens = sqliteOpens.length;
  const {client, close} = await setup.open();
  assert.equal(setup.queries().length, 0);

  const submissionRef = client.newSubmission({nonce: 'first-combined-salesforce-source'});
  const execution = await client.startSource(program, {format: 'json',
    submissionRef});
  assert.equal((await execution.wait()).status, 'succeeded');
  const rows = await execution.result('records').all();
  assert.deepEqual(rows.map(row => [row.External_Key__c, row.Name]).sort(),
    [['key-1', 'record-1'], ['key-3', 'record-3']]);
  assert.equal(setup.queries().length, 1);
  await close();
  observe('initial', 1, initialOpens);

  const reopenOpens = sqliteOpens.length;
  const seenBefore = setup.org.seen.length;
  const reopened = await setup.open();
  try {
    assert.equal((await reopened.client.lookupSubmission(submissionRef)).kind, 'ready');
    const saved = await reopened.client.attach(execution.ref);
    assert.deepEqual(saved.ref, execution.ref);
    assert.equal((await saved.status()).status, 'succeeded');
    assert.deepEqual(await saved.result('records').all(), rows);
    assert.equal(setup.org.seen.length, seenBefore);
  } finally {await reopened.close();}
  observe('reopen', 0, reopenOpens);

  const store = new DatabaseSync(join(setup.root, 'state', stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const originals = store.prepare('SELECT record_key, revision, body FROM actql_records WHERE namespace = ?')
      .all('client_source_acquisition_originals');
    assert.equal(originals.length, 1);
    const [record] = originals;
    assert.equal(record.revision, 0);
    assert.ok(String(record.record_key).endsWith(`:${execution.ref.runDefinitionCid}`));
    const wire = Buffer.from(record.body as Uint8Array).toString('utf8');
    const original = JSON.parse(wire);
    assert.equal(original.run_definition_cid, execution.ref.runDefinitionCid);
    assert.equal(original.authority_scope_cid, execution.ref.authorityScopeCid);
    assert.equal(original.acquisitions.length, 1);
    const [acquisition] = original.acquisitions;
    assert.equal(acquisition.installation_binding.connector_registration, 'salesforce');
    assert.match(acquisition.installation_binding.binding_cid, /^sha256:[0-9a-f]{64}$/u);
    assert.match(acquisition.read_tuple_cid, /^sha256:[0-9a-f]{64}$/u);
    assert.match(acquisition.physical_binding_cid, /^sha256:[0-9a-f]{64}$/u);
    assert.ok(!wire.includes(setup.connection) && !wire.includes(setup.siteDocument.instanceOrigin));
  } finally {store.close();}
});

test('non-first Salesforce source view retains two public consumer Results',
  async t => {
    const observations: Observation[] = [];
    const sealed: {sealedBytes: string | number | bigint}[] = [];
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], retainedRelationOutput: true});
    await setup.publish();
    const authorization = checkpointAuthorization({
      observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
      faultInjection(name: string, detail: ObservationDetails & {sealedBytes: string | number | bigint}) {
        if (name === 'local_retained_output_sealed') sealed.push(detail);
      },
    });
    const {client, close} = await setup.open({authorization});
    const document = JSON.parse(program);
    document.id = 'salesforce-retained-multi-view';
    document.stages[0].inputs.remote!.resource = 'Other_Record__c';
    document.stages.push({id: 'audit',
      inputs: {x: {result: {stage: 'compute', result: 'r'}}},
      steps: [{select: ['Name'], as: 'out'}],
      results: {r: {from: 'out', fields: ['Name']}}});
    document.results.audit = {from: {stage: 'audit', result: 'r'}};
    const submissionRef = client.newSubmission({nonce: 'salesforce-retained-multi-view'});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify({state, failures: observations.filter(({name}) => name === 'dispatch_failed')}));
    assert.deepEqual(await execution.result('records').all(), [
      {External_Key__c: 'key-1', Name: 'record-1'},
      {External_Key__c: 'key-3', Name: 'record-3'},
    ]);
    assert.deepEqual(await execution.result('audit').all(), [
      {Name: 'record-1'}, {Name: 'record-3'},
    ]);
    assert.equal(setup.queries().length, 1);
    assert.match(decodeURIComponent(setup.queries()[0]!.path!),
      / FROM Other_Record__c(?:&|$)/u);
    // Explicit retained output owns real row files. A temporary snapshot's
    // revoke/reload receipt describes a different installed representation.
    for (const expected of [
      [{External_Key__c: 'key-1', Name: 'record-1'},
        {External_Key__c: 'key-3', Name: 'record-3'}],
      [{Name: 'record-1'}, {Name: 'record-3'}],
    ]) {
      const wire = JSON.stringify(expected);
      assert.ok(sealed.some(value => BigInt(value.sealedBytes) === BigInt(Buffer.byteLength(wire))));
    }
    const reads = setup.queries().length;
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, reads);
    await close();
    assertRetainedFileOutputs(observations, execution.ref);
    await assertNoSnapshotFiles(t, setup.root);
    const cleaned = observations.filter(({name}) => name === 'dispatch_cleanup_completed').at(-1)?.detail;
    assert.ok(cleaned);
    for (const key of ['reservedTransferBytes', 'heldBytes', 'reservedRetentionBytes',
      'reservedExecutionBytes', 'uncertainTransferBytes']) {
      assert.equal(cleaned.resourceUsage[key], '0', key);
    }
    const reopened = await setup.open({authorization});
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(await attached.result('records').all(), [
      {External_Key__c: 'key-1', Name: 'record-1'},
      {External_Key__c: 'key-3', Name: 'record-3'},
    ]);
    assert.deepEqual(await attached.result('audit').all(), [
      {Name: 'record-1'}, {Name: 'record-3'},
    ]);
    assert.equal(setup.queries().length, reads);
  });

const twoViewJoinProgram = () => ({
  version: 'actql/0.1', id: 'salesforce-two-view-join',
  stages: [
    {id: 'left', inputs: {remote: {connector: 'crm-main',
      resource: 'Test_Record__c'}},
    steps: [{filter: 'true', as: 'selected'},
      {select: ['External_Key__c', 'Name'], as: 'rows'}],
    results: {r: {from: 'rows', fields: ['External_Key__c', 'Name']}}},
    {id: 'right', inputs: {remote: {connector: 'crm-main',
      resource: 'Other_Record__c'}},
    steps: [{filter: 'true', as: 'selected'},
      {select: ['External_Key__c', 'Name'], as: 'rows'}],
    results: {r: {from: 'rows', fields: ['External_Key__c', 'Name']}}},
    {id: 'join', inputs: {
      l: {result: {stage: 'left', result: 'r'}},
      r: {result: {stage: 'right', result: 'r'}}},
    steps: [{from: 'l', join: {with: 'r', kind: 'inner',
      on: [{left: 'External_Key__c', right: 'External_Key__c'}],
      max_output_rows: 100,
      select: {key: 'left.External_Key__c', left_name: 'left.Name',
        right_name: 'right.Name'}}},
    {sort: [{key: 'asc'}], as: 'ordered'}],
    results: {r: {from: 'ordered', fields: ['key', 'left_name',
      'right_name']}}},
    {id: 'consumer_a', inputs: {x: {result: {stage: 'join', result: 'r'}}},
    steps: [{select: ['key', 'left_name'], as: 'rows'}],
    results: {r: {from: 'rows', fields: ['key', 'left_name']}}},
    {id: 'consumer_b', inputs: {x: {result: {stage: 'join', result: 'r'}}},
    steps: [{select: ['key', 'right_name'], as: 'rows'}],
    results: {r: {from: 'rows', fields: ['key', 'right_name']}}}],
  results: {joined: {from: {stage: 'join', result: 'r'}},
    consumed_a: {from: {stage: 'consumer_a', result: 'r'}},
    consumed_b: {from: {stage: 'consumer_b', result: 'r'}}},
});

const otherViewRecords = [
  {Id: 'a00000000000001', External_Key__c: 'key-1', Name: 'other-1'},
  {Id: 'a00000000000003', External_Key__c: 'key-3', Name: 'other-3'},
  {Id: 'a00000000000004', External_Key__c: 'key-4', Name: 'other-4'},
];

test('two Salesforce views retain a joined public Result', async t => {
  const diagnostics: Observation[] = [];
  const setup = await installation(t, {
    readable: ['Test_Record__c', 'Other_Record__c'],
    sourceResources: ['Other_Record__c', 'Test_Record__c'],
    writableObjects: ['Other_Record__c'], retainedRelationOutput: true,
    recordsByResource: {Other_Record__c: otherViewRecords},
  });
  await setup.publish();
  const {client, close} = await setup.open({authorization: checkpointAuthorization({
    observe: (name: string, detail: ObservationDetails) => diagnostics.push({name, detail}),
  })});
  const document = twoViewJoinProgram();
  const submissionRef = client.newSubmission({nonce: 'salesforce-two-view-join'});
  const execution = await client.startSource(JSON.stringify(document),
    {format: 'json', submissionRef}).catch(error => {
      assert.fail(`${error.stack}\n${(error as HostError).cause?.stack ?? ''}\n${JSON.stringify(diagnostics)}`);
    });
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify({state,
    failures: diagnostics.filter(item => item.name === 'dispatch_failed')}));
  assert.deepEqual(await execution.result('joined').all(), [
    {key: 'key-1', left_name: 'record-1', right_name: 'other-1'},
    {key: 'key-3', left_name: 'record-3', right_name: 'other-3'},
  ]);
  assert.deepEqual(await execution.result('consumed_a').all(), [
    {key: 'key-1', left_name: 'record-1'},
    {key: 'key-3', left_name: 'record-3'},
  ]);
  assert.deepEqual(await execution.result('consumed_b').all(), [
    {key: 'key-1', right_name: 'other-1'},
    {key: 'key-3', right_name: 'other-3'},
  ]);
  const captured = diagnostics.filter(item => item.name ===
    'acquisition_completed');
  assert.equal(captured.length, 2);
  assert.ok(captured.every(item =>
    BigInt(item.detail.resourceUsage.transferredBytes) > 0n));
  assert.equal(captured.at(-1)!.detail.resourceUsage.holdings, '2');
  assert.equal(setup.queries().length, 2);
  const resent = await client.startSource(JSON.stringify(document),
    {format: 'json', submissionRef});
  assert.deepEqual(resent.ref, execution.ref);
  assert.equal(setup.queries().length, 2);
  await close();
  assertRetainedFileOutputs(diagnostics, execution.ref);
  const released = diagnostics.filter(item => item.name ===
    'acquisition_cleanup_completed');
  assert.equal(released.length, 2);
  const cleaned = diagnostics.filter(item => item.name ===
    'dispatch_cleanup_completed');
  assert.ok(cleaned.length > 0);
  for (const key of ['reservedTransferBytes', 'heldBytes',
    'reservedRetentionBytes', 'reservedExecutionBytes',
    'uncertainTransferBytes']) {
    assert.equal(cleaned.at(-1)!.detail.resourceUsage[key], '0', key);
  }
  const reopened = await setup.open({authorization: checkpointAuthorization()});
  const attached = await reopened.client.attach(execution.ref);
  assert.deepEqual(await attached.result('joined').all(), [
    {key: 'key-1', left_name: 'record-1', right_name: 'other-1'},
    {key: 'key-3', left_name: 'record-3', right_name: 'other-3'},
  ]);
  assert.equal(setup.queries().length, 2);
});

test('two installed Salesforce sources retain exact Join input ports',
  async t => {
    const observations: Observation[] = [];
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c'],
      writableObjects: ['Other_Record__c'], retainedRelationOutput: true,
      secondInstallation: true,
      recordsByResource: {Other_Record__c: otherViewRecords},
    });
    await setup.publish();
    const {client, close} = await setup.open({authorization:
      checkpointAuthorization({
        observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
      })});
    const document = twoViewJoinProgram();
    document.id = 'salesforce-two-installations-join';
    document.stages[1].inputs.remote!.connector = 'crm-other';
    const requestId = 'salesforce-two-installations-join';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify({state,
      failures: observations.filter(item => item.name === 'dispatch_failed')}));
    assert.deepEqual(await execution.result('joined').all(), [
      {key: 'key-1', left_name: 'record-1', right_name: 'other-1'},
      {key: 'key-3', left_name: 'record-3', right_name: 'other-3'},
    ]);
    assert.deepEqual(await execution.result('consumed_a').all(), [
      {key: 'key-1', left_name: 'record-1'},
      {key: 'key-3', left_name: 'record-3'},
    ]);
    assert.deepEqual(await execution.result('consumed_b').all(), [
      {key: 'key-1', right_name: 'other-1'},
      {key: 'key-3', right_name: 'other-3'},
    ]);
    assert.equal(setup.queries().length, 2);
    assert.deepEqual(observations.filter(item => item.name ===
      'acquisition_completed').map(item => item.detail.task), [0, 1]);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 2);
    await close();
    assertRetainedFileOutputs(observations, execution.ref);
    const reopened = await setup.open({authorization:
      checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(await attached.result('joined').all(), [
      {key: 'key-1', left_name: 'record-1', right_name: 'other-1'},
      {key: 'key-3', left_name: 'record-3', right_name: 'other-3'},
    ]);
    assert.equal(setup.queries().length, 2);
  });

test('one Salesforce view can fill two distinct acquisition slots',
  async t => {
    const observations: Observation[] = [];
    const setup = await installation(t, {retainedRelationOutput: true});
    await setup.publish();
    const {client, close} = await setup.open({authorization: checkpointAuthorization({
      observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
    })});
    const document = twoViewJoinProgram();
    document.id = 'salesforce-repeat-view-join';
    document.stages[1].inputs.remote!.resource = 'Test_Record__c';
    const submissionRef = client.newSubmission({nonce: 'salesforce-repeat-view-join'});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify({state,
      failures: observations.filter(item => item.name === 'dispatch_failed')}));
    assert.deepEqual(await execution.result('joined').all(), [
      {key: 'key-1', left_name: 'record-1', right_name: 'record-1'},
      {key: 'key-2', left_name: 'record-2', right_name: 'record-2'},
      {key: 'key-3', left_name: 'record-3', right_name: 'record-3'},
    ]);
    assert.deepEqual(await execution.result('consumed_a').all(), [
      {key: 'key-1', left_name: 'record-1'},
      {key: 'key-2', left_name: 'record-2'},
      {key: 'key-3', left_name: 'record-3'},
    ]);
    assert.deepEqual(await execution.result('consumed_b').all(), [
      {key: 'key-1', right_name: 'record-1'},
      {key: 'key-2', right_name: 'record-2'},
      {key: 'key-3', right_name: 'record-3'},
    ]);
    assert.deepEqual(observations.filter(item => item.name ===
      'acquisition_completed').map(item => item.detail.task), [0, 1]);
    assert.equal(setup.queries().length, 2);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 2);
    await close();
    assertRetainedFileOutputs(observations, execution.ref);
    const reopened = await setup.open({authorization: checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(await attached.result('joined').all(), [
      {key: 'key-1', left_name: 'record-1', right_name: 'record-1'},
      {key: 'key-2', left_name: 'record-2', right_name: 'record-2'},
      {key: 'key-3', left_name: 'record-3', right_name: 'record-3'},
    ]);
    assert.deepEqual(await attached.result('consumed_a').all(), [
      {key: 'key-1', left_name: 'record-1'},
      {key: 'key-2', left_name: 'record-2'},
      {key: 'key-3', left_name: 'record-3'},
    ]);
    assert.deepEqual(await attached.result('consumed_b').all(), [
      {key: 'key-1', right_name: 'record-1'},
      {key: 'key-2', right_name: 'record-2'},
      {key: 'key-3', right_name: 'record-3'},
    ]);
    assert.equal(setup.queries().length, 2);
  });

test('two-view capture stays owned when cancellation precedes the second read',
  async t => {
    let reachedFirst: () => void;
    const firstCaptured = new Promise<void>(resolve => { reachedFirst = resolve; });
    let releaseFirst: () => void;
    const pause = new Promise<void>(resolve => { releaseFirst = resolve; });
    t.after(() => releaseFirst!());
    const observations: Observation[] = [];
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], retainedRelationOutput: true,
    });
    await setup.publish();
    const {client, close} = await setup.open({authorization: checkpointAuthorization({
      observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
      faultInjection(name: string, detail: ObservationDetails & {sealedBytes: string | number | bigint}) {
        if (name === 'acquisition_completed' && detail.task === 0) {
          reachedFirst!();
          return pause;
        }
      },
    })});
    const document = twoViewJoinProgram();
    const requestId = 'salesforce-two-view-cancel';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    await firstCaptured;
    assert.equal(setup.queries().length, 1);
    assert.equal(observations.filter(item => item.name ===
      'acquisition_cleanup_completed').length, 0);
    await execution.cancel();
    releaseFirst!();
    const state = await execution.wait();
    assert.equal(state.status, 'cancelled', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('joined').all());
    assert.equal(setup.queries().length, 1);
    assert.equal(observations.filter(item => item.name ===
      'acquisition_cleanup_completed').length, 1);
    await assertNoSnapshotFiles(t, setup.root);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal((await resent.wait()).status, 'cancelled');
    assert.equal(setup.queries().length, 1);
    await close();
    const reopened = await setup.open({authorization:
      checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    const restored = await attached.wait();
    assert.equal(restored.status, 'cancelled');
    assert.equal(restored.result_available, false);
    await assert.rejects(attached.result('joined').all());
    assert.equal(setup.queries().length, 1);
  });

test('second Salesforce view failure releases the first retained capture',
  async t => {
    const observations: Observation[] = [];
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], retainedRelationOutput: true,
      queryFailureStatus: 503, queryFailureOnRequest: 2,
    });
    await setup.publish();
    const {client, close} = await setup.open({authorization:
      checkpointAuthorization({
        observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
      })});
    const document = twoViewJoinProgram();
    const requestId = 'salesforce-second-view-fails';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('joined').all());
    assert.equal(setup.queries().length, 2);
    assert.deepEqual(observations.filter(item => item.name ===
      'acquisition_completed').map(item => item.detail.task), [0]);
    assert.deepEqual(observations.filter(item => item.name ===
      'acquisition_cleanup_completed').map(item => item.detail.task), [0]);
    const cleaned = observations.filter(item => item.name ===
      'dispatch_cleanup_completed');
    assert.ok(cleaned.length > 0);
    for (const key of ['reservedTransferBytes', 'heldBytes',
      'reservedRetentionBytes', 'reservedExecutionBytes',
      'uncertainTransferBytes']) {
      assert.equal(cleaned.at(-1)!.detail.resourceUsage[key], '0', key);
    }
    await assertNoSnapshotFiles(t, setup.root);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 2);
    await close();
    const reopened = await setup.open({authorization:
      checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    assert.equal(setup.queries().length, 2);
  });

test('two-view failure after both captures publishes nothing or reacquires',
  async t => {
    const observations: Observation[] = [];
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], retainedRelationOutput: true,
    });
    await setup.publish();
    const authorization = checkpointAuthorization({
      observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
      faultInjection(name: string, detail: ObservationDetails & {sealedBytes: string | number | bigint}) {
        if (name === 'acquisition_completed' && detail.task === 1) {
          throw new Error('InjectedSecondCaptureFailure');
        }
      },
    });
    const {client, close} = await setup.open({authorization});
    const document = twoViewJoinProgram();
    const requestId = 'salesforce-two-view-failure';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('joined').all());
    assert.equal(setup.queries().length, 2);
    assert.deepEqual(observations.filter(item => item.name ===
      'acquisition_cleanup_completed').map(item => item.detail.task), [0, 1]);
    const cleaned = observations.filter(item => item.name ===
      'dispatch_cleanup_completed');
    assert.ok(cleaned.length > 0);
    for (const key of ['reservedTransferBytes', 'heldBytes',
      'reservedRetentionBytes', 'reservedExecutionBytes',
      'uncertainTransferBytes']) {
      assert.equal(cleaned.at(-1)!.detail.resourceUsage[key], '0', key);
    }
    await assertNoSnapshotFiles(t, setup.root);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 2);
    await close();
    const reopened = await setup.open({authorization});
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    assert.equal(setup.queries().length, 2);
  });

test('two-view cleanup retry retains both capture owners without rereading',
  async t => {
    let permitCleanup = false;
    let reachedCleanup: () => void;
    const firstCleanup = new Promise<void>(resolve => { reachedCleanup = resolve; });
    const observations: Observation[] = [];
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], retainedRelationOutput: true,
    });
    await setup.publish();
    const {client, host, close} = await setup.open({authorization:
      checkpointAuthorization({
        observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
        faultInjection(name: string, detail: ObservationDetails & {sealedBytes: string | number | bigint}) {
          if (name === 'acquisition_completed' && detail.task === 1) {
            throw new Error('InjectedPostCaptureFailure');
          }
          if (name === 'acquisition_cleanup_started' && detail.task === 0) {
            reachedCleanup!();
            if (!permitCleanup) throw new Error('InjectedCaptureCloseFailure');
          }
        },
      })});
    const document = twoViewJoinProgram();
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef: client.newSubmission({nonce: 'salesforce-two-view-cleanup-retry'})});
    await firstCleanup;
    const reads = setup.queries().length;
    assert.equal(reads, 2);
    await assert.rejects(host.close(), error =>
      (error as HostError).code === 'ClientDispatchCleanupPending');
    const pending = observations.filter(item => item.name ===
      'acquisition_cleanup_started' && item.detail.task === 0);
    assert.ok(pending.length >= 2);
    assert.ok(pending.every(item =>
      BigInt(item.detail.resourceUsage.heldBytes) > 0n));
    permitCleanup = true;
    await host.close();
    assert.equal(setup.queries().length, reads);
    assert.deepEqual(observations.filter(item => item.name ===
      'acquisition_cleanup_completed').map(item => item.detail.task), [1, 0]);
    const cleaned = observations.filter(item => item.name ===
      'dispatch_cleanup_completed');
    assert.ok(cleaned.length > 0);
    assert.equal(cleaned.at(-1)!.detail.resourceUsage.heldBytes, '0');
    await close();
    const reopened = await setup.open({authorization:
      checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    await assert.rejects(attached.result('joined').all());
    assert.equal(setup.queries().length, reads);
  });

test('retained Salesforce acquisition failure publishes nothing or rereads',
  async t => {
    const setup = await installation(t, {retainedRelationOutput: true,
      queryFailureStatus: 503});
    await setup.publish();
    const {client, close} = await setup.open();
    const requestId = 'salesforce-retained-source-failure';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(program, {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed');
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    await assertNoSnapshotFiles(t, setup.root);
    const resent = await client.startSource(program, {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 1);
    await close();
    const reopened = await setup.open();
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    await assert.rejects(attached.result('records').all());
    assert.equal(setup.queries().length, 1);
  });

test('retained Salesforce capture survives cancellation until cleanup',
  async t => {
    let reachedCapture: () => void;
    const captured = new Promise<void>(resolve => { reachedCapture = resolve; });
    let releaseCapture: () => void;
    const pause = new Promise<void>(resolve => { releaseCapture = resolve; });
    t.after(() => releaseCapture!());
    const setup = await installation(t, {retainedRelationOutput: true});
    await setup.publish();
    const authorization = checkpointAuthorization({
      faultInjection(name: string) {
        if (name === 'acquisition_completed') {
          reachedCapture!();
          return pause;
        }
      },
    });
    const {client, close} = await setup.open({authorization});
    const requestId = 'salesforce-retained-cancel-after-capture';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(program, {format: 'json', submissionRef});
    await captured;
    assert.equal(setup.queries().length, 1);
    await execution.cancel();
    releaseCapture!();
    const state = await execution.wait();
    assert.equal(state.status, 'cancelled', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('records').all());
    await assertNoSnapshotFiles(t, setup.root);
    assert.equal(setup.queries().length, 1);
    await close();
    const reopened = await setup.open({authorization});
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'cancelled');
    assert.equal(setup.queries().length, 1);
  });

test('invalid diagnostics retain an acquired source and its failed cleanup',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    const seen = setup.org.seen.length;
    const close = DatabaseSync.prototype.close;
    const cleanup = new Error('SourceJournalCloseFailure');
    let closes = 0, allowClose = false, failedDatabase: DatabaseSync | undefined;
    DatabaseSync.prototype.close = function() {
      // Initial setup also closes other SQLite owners. Fault only this
      // acquired Source's actual credential journal, never a prior reader.
      const file = this.prepare('PRAGMA database_list').get()!.file;
      if (file === join(setup.root, 'credential-journal', 'credential-journal.sqlite3')) {
        failedDatabase ??= this;
        assert.strictEqual(this, failedDatabase);
        closes++;
        if (!allowClose) throw cleanup;
      }
      return close.call(this);
    };
    let failure;
    try {
      await assert.rejects(setup.open({authorization:
        checkpointAuthorization({observe: 'invalid'})}), error => {
        failure = error as HostError;
        assert.equal((error as HostError).code, 'InstalledHostInitializationFailed');
        assert.equal((error as HostError).primaryFailure!.message,
          'InvalidDiagnosticObserver');
        assert.equal((error as HostError).cleanupPending, true);
        assert.equal((error as HostError).cleanupErrors![0]!.error, cleanup);
        // Initialization and its current control remain pending while the
        // SAME Source journal is still physically open.
        assert.deepEqual((error as HostError).cleanupHandle!.status().owners,
          ['initialization', 'initial-control']);
        assert.equal((error as HostError).cause!.primaryFailure, (error as HostError).primaryFailure);
        assert.equal((error as HostError).cause!.cleanupPending, true);
        assert.equal((error as HostError).cause!.code, 'InstalledHostInitializationFailed');
        assert.equal((error as HostError).cause!.cleanupErrors![0]!.error, cleanup);
        assert.ok((error as HostError).cause!.cleanupErrors!.some(item =>
          item.owner === 'source-profile' && item.error === cleanup));
        assert.equal(failedDatabase!.isOpen, true);
        return true;
      });
      assert.equal(setup.org.seen.length, seen);
      const refusedCloses = closes;
      assert.ok(refusedCloses > 0);
      allowClose = true;
      assert.equal((await failure!.cleanupHandle!.retry()).pending, false);
      assert.equal(failedDatabase!.isOpen, false);
      assert.equal(closes, refusedCloses + 1);
    } finally {
      allowClose = true;
      DatabaseSync.prototype.close = close;
    }
    const reopened = await setup.open({authorization:
      checkpointAuthorization()});
    await reopened.close();
  });

test('public HTTP Client resumes an installed Salesforce Effect after restart',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    const effectPath = join(setup.root, 'effect-profile.json');
    const hostAccountWire = canonicalJson({
      version: 'actql-execution-account-config/0.1',
      account_id: 'salesforce-effect-host', entries: [
        {entry_id: 'effect-commit', outcome: 'delegate', exclusions: [],
          principal: {all: true},
          connection: {any_of: [`salesforce:${setup.org.orgId}`]},
          resource: {any_of: ['Test_Record__c']},
          operation: {any_of: ['effect']}},
        {...hostReadEntry, resource: {any_of: ['result/answer', 'result/records', 'run']}},
        {entry_id: 'host-run', outcome: 'allow', exclusions: [],
          principal: {all: true}, connection: {all: true},
          resource: {all: true}, operation: {any_of: ['write']}},
        {entry_id: 'target-read', outcome: 'allow', exclusions: [],
          principal: {all: true},
          connection: {any_of: [`salesforce:${setup.org.orgId}`]},
          resource: {any_of: ['Test_Record__c']},
          operation: {any_of: ['read']}},
      ]});
    await writeFile(effectPath, JSON.stringify({
      version: 'actql-installed-salesforce-effect/0.1',
      siteProfilePath: setup.sitePath,
      publicationPath: join(setup.root, 'effect-publication.json'),
      connectorId: 'crm-main',
      accountConfigurationWire: hostAccountWire,
      writes: [{resource: 'Test_Record__c', kind: 'update',
        fields: ['Name']}],
    }));
    const published = await publishInstalledEffect({effectProfilePath:
      effectPath, directory: join(setup.root, 'state'),
    resolveEffectSecret: secret}) as PublishedEffect;
    const beforeStart = setup.org.seen.length;
    const diagnostics: Observation[] = [];
    const authorization = checkpointAuthorization({
      resumeAfterAnswer: false,
      observe: (name: string, detail: ObservationDetails) => diagnostics.push({name, detail}),
      accountConfiguration: hostAccountWire,
      reviewReaders: ['reviewer-principal'],
    });
    const openEffect = async () => {
      const host = await openInstalledRemoteHttpHost({
        directory: join(setup.root, 'state'),
        authenticate: header => tokens.get(
          header?.replace(/^Bearer /u, '') as string),
        sourceProfilePath: setup.profilePath,
        resolveSourceSecret: secret,
        effectProfilePath: effectPath, resolveEffectSecret: secret,
        authorization,
      });
      const server = createServer({key: tlsKey, cert: tlsCertificate},
        host.handler);
      await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
      let closed = false;
      const close = async () => {
        if (closed) return;
        closed = true;
        server.closeAllConnections?.();
        await new Promise<Error | undefined>(resolve => server.close(resolve));
        await host.close();
      };
      t.after(close);
      const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
      const as = (token: string) => connect({mode: 'remote', endpoint, token,
        durability: 'durable'});
      return {as, close};
    };
    const first = await openEffect();
    assert.equal(setup.org.seen.length, beforeStart,
      'generation restoration performs no provider request');
    const ownerClient = await first.as('owner-token');
    const read = await ownerClient.startSource(program, {format: 'json',
      submissionRef: ownerClient.newSubmission({nonce: 'coinstalled-salesforce-read'})});
    assert.equal((await read.wait()).status, 'succeeded');
    assert.deepEqual((await read.result('records').all()).map(row =>
      [row.External_Key__c, row.Name]).sort(),
    [['key-1', 'record-1'], ['key-3', 'record-3']]);
    const mapping = published.mappings[0]!;
    // The Program this test used to expect refused before any Run: the
    // read Program with an Effect on its computed Result. It is now admitted
    // on this coinstalled Host: it acquires once and computes, then is
    // refused before any write, because it selects records by
    // `External_Key__c` values, which are not record Ids. The same shape with
    // a valid Id selector is read-compute-effect.acceptance.test.mjs's
    // success test. A definitive invalid selector before any Effect dispatch
    // must fail the Run, not leave it as execution unknown.
    const formerlyRefused = JSON.parse(program);
    formerlyRefused.id = 'unsupported-acquire-and-effect';
    formerlyRefused.stages[1].effects = {save: {update: {
      target: 'connector://crm-main/Test_Record__c',
      mapping: mapping.mappingRef, from: {result: 'r'},
      id: 'External_Key__c', set: {Name: {field: 'Name'}},
    }}};
    const queriesBefore = setup.queries().length;
    const acquiredEffectSubmissionRef = ownerClient.newSubmission({nonce: 'unsupported-acquire-and-effect'});
    const admitted = await ownerClient.startSource(JSON.stringify(formerlyRefused), {
      format: 'json', submissionRef: acquiredEffectSubmissionRef});
    const acquiredEffectLookup = await ownerClient.lookupSubmission(acquiredEffectSubmissionRef);
    assert.equal(acquiredEffectLookup.kind, 'ready');
    assert.deepEqual(acquiredEffectLookup.admission.ref, admitted.ref);
    await waitFor(() => diagnostics.some(item =>
      item.name === 'effect_start_failed'));
    assert.equal((await admitted.status()).status, 'failed');
    assert.equal(setup.queries().length, queriesBefore + 1);
    assert.equal(setup.org.seen.filter(item => item.method === 'PATCH')
      .length, 0);
    const effectDocument = effectProgram({save: {update: {
      target: `connector://crm-main/Test_Record__c`,
      mapping: mapping.mappingRef, from: {result: 'rows'}, id: 'id',
      set: {Name: {field: 'id'}}}}},
    [{id: 'a00000000000001'}, {id: 'a00000000000002'}]);
    const execution = await ownerClient.startSource(JSON.stringify(effectDocument), {
      format: 'json', submissionRef: ownerClient.newSubmission({nonce: 'installed-effect-http'})});
    await waitFor(async () => (await execution.status()).status ===
      'waiting_checkpoint');
    assert.equal(setup.org.seen.filter(item => item.method === 'PATCH').length,
      0);
    await first.close();
    const second = await openEffect();
    const reviewer = await second.as('reviewer-token');
    const [checkpoint] = (await reviewer.checkpoints()).items;
    assert.equal(checkpoint.kind, 'effect_set');
    const answer = await reviewer.resolveCheckpoints([
      {checkpoint, decision: 'approved'}], {signer: {...signer,
        authorityScopeCid: execution.ref.authorityScopeCid}});
    assert.deepEqual(answer.results.map(item => item.status), ['committed']);
    await second.close();
    const third = await openEffect();
    const resumed = await (await third.as('owner-token')).attach(execution.ref);
    let lastState: Awaited<ReturnType<typeof resumed.status>> | undefined;
    const state = await waitFor(async () => {
      const current = await resumed.status();
      lastState = current;
      const failure = diagnostics.find(item =>
        item.name === 'effect_resume_failed');
      if (failure !== undefined) {
        throw new Error(`EffectResumeFailed:${JSON.stringify(failure)}`);
      }
      return current.status === 'succeeded' ? current : undefined;
    }).catch(error => {
      error.message = JSON.stringify({state: lastState,
        writes: setup.org.seen.filter(item => item.method === 'PATCH'),
        observed: setup.org.seen.map(item => [item.method, item.path]),
        diagnostics});
      throw error;
    });
    assert.equal(state.status, 'succeeded');
    assert.deepEqual(await resumed.result('answer').all(),
      [{id: 'a00000000000001'}, {id: 'a00000000000002'}]);
    assert.equal(setup.org.seen.filter(item => item.method === 'PATCH').length,
      2);
    await third.close();
  });

test('conflicting coinstalled Catalogs fail before provider I/O', async t => {
  const setup = await installation(t, {
    readable: ['Other_Record__c', 'Test_Record__c'],
    sourceResources: ['Other_Record__c', 'Test_Record__c'],
    extraObjects: ['Other_Record__c'],
  });
  await setup.publish();
  const effectPath = join(setup.root, 'conflicting-effect.json');
  const account = canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'conflicting-effect', entries: [
      {entry_id: 'effect', outcome: 'allow', exclusions: [],
        principal: {all: true},
        connection: {any_of: [setup.connection]},
        resource: {any_of: ['Test_Record__c']},
        operation: {any_of: ['effect']}},
      {entry_id: 'metadata', outcome: 'allow', exclusions: [],
        principal: {all: true},
        connection: {any_of: [setup.connection]},
        resource: {any_of: ['Test_Record__c']},
        operation: {any_of: ['read']}},
    ]});
  await writeFile(effectPath, JSON.stringify({
    version: 'actql-installed-salesforce-effect/0.1',
    siteProfilePath: setup.sitePath,
    publicationPath: join(setup.root, 'conflicting-publication.json'),
    connectorId: 'crm-main', accountConfigurationWire: account,
    writes: [{resource: 'Test_Record__c', kind: 'update',
      fields: ['Name']}],
  }));
  await publishInstalledEffect({effectProfilePath: effectPath,
    directory: join(setup.root, 'state'), resolveEffectSecret: secret});
  const before = setup.org.seen.length;
  for (let attempt = 0; attempt < 2; attempt++) {
    await assert.rejects(openInstalledRemoteHttpHost({
      directory: join(setup.root, 'state'),
      authenticate: () => owner, sourceProfilePath: setup.profilePath,
      effectProfilePath: effectPath, resolveSourceSecret: secret,
      resolveEffectSecret: secret,
      authorization: checkpointAuthorization({
        accountConfiguration: account}),
    }), error => (error as HostError).code === 'InstalledHostInitializationFailed' &&
      (error as HostError).cause?.code === 'InstalledCheckEnvironmentConflict' &&
      (error as HostError).cleanupPending === false);
    assert.equal(setup.org.seen.length, before);
  }
});

test('equal coinstalled Catalogs cannot mask another Site binding',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    const foreignSitePath = join(setup.root, 'foreign-alias-site.json');
    await writeFile(foreignSitePath, JSON.stringify({...setup.siteDocument,
      cliAlias: 'another-explicit-alias'}));
    const effectPath = join(setup.root, 'foreign-alias-effect.json');
    const account = canonicalJson({
      version: 'actql-execution-account-config/0.1',
      account_id: 'site-binding-test', entries: [
        {entry_id: 'effect', outcome: 'allow', exclusions: [],
          principal: {all: true}, connection: {any_of: [setup.connection]},
          resource: {any_of: ['Test_Record__c']},
          operation: {any_of: ['effect']}},
        {entry_id: 'metadata', outcome: 'allow', exclusions: [],
          principal: {all: true}, connection: {any_of: [setup.connection]},
          resource: {any_of: ['Test_Record__c']},
          operation: {any_of: ['read']}},
      ]});
    await writeFile(effectPath, JSON.stringify({
      version: 'actql-installed-salesforce-effect/0.1',
      siteProfilePath: foreignSitePath,
      publicationPath: join(setup.root, 'foreign-alias-publication.json'),
      connectorId: 'crm-main', accountConfigurationWire: account,
      writes: [{resource: 'Test_Record__c', kind: 'update',
        fields: ['Name']}],
    }));
    await publishInstalledEffect({effectProfilePath: effectPath,
      directory: join(setup.root, 'state'), resolveEffectSecret: secret});
    const before = setup.org.seen.length;
    await assert.rejects(openInstalledRemoteHttpHost({
      directory: join(setup.root, 'state'),
      authenticate: () => owner, sourceProfilePath: setup.profilePath,
      effectProfilePath: effectPath, resolveSourceSecret: secret,
      resolveEffectSecret: secret,
      authorization: checkpointAuthorization({
        accountConfiguration: account}),
    }), error => (error as HostError).code === 'InstalledHostInitializationFailed' &&
      (error as HostError).cause?.code === 'InstalledCheckEnvironmentConflict' &&
      ((error as HostError).cause?.cause as unknown) === 'ConnectorBinding' &&
      (error as HostError).cleanupPending === false);
    assert.equal(setup.org.seen.length, before);
  });

test('a Program outside the published declaration fails Check without I/O',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    const {client} = await setup.open();
    const before = setup.org.seen.length;
    const undeclared = program.replace('"External_Key__c", "Name"]',
      '"External_Key__c", "Missing__c"]')
      .replaceAll('External_Key__c', 'Missing__c');
    await assert.rejects(client.startSource(undeclared, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'undeclared-1'})}), error => {
        assert.equal((error as HostError).code, 'SubmissionNotAccepted');
        const outcome = getSubmissionOutcome(error) as NotAccepted;
        // Missing projected fields are an invalid bound Program under the
        // published schema (check_invalid_input), before any Run acceptance.
        assert.equal(outcome.kind, 'not_accepted');
        assert.deepEqual(outcome.problem,
          {code: 'ClientProgramInvalidInput', classification: 'invalid_input'});
        assert.equal(Object.hasOwn(outcome, 'admission'), false);
        return true;
      });
    assert.equal(setup.org.seen.length, before);
    // The IN input previously used as an unsupported sentinel now has its
    // own succeeded-Result/one-read test below. Unsupported pre-Run waiting
    // remains covered by "new epoch Salesforce read delegation fails before
    // provider work": exact terminal refusal, zero Run/Checkpoint/provider
    // I/O, and the same original outcome after restart.
  });

test('a supported Salesforce IN filter reaches the Named Result with one read', async t => {
  const setup = await installation(t);
  await setup.publish();
  const {client} = await setup.open();
  const membership = program.replace("Name <> 'record-2'", "External_Key__c IN ('key-1', 'key-3')");
  const execution = await client.startSource(membership, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'membership-filter'})});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual((await execution.result('records').all())
    .map(row => [row.External_Key__c, row.Name]).sort(), [['key-1', 'record-1'], ['key-3', 'record-3']]);
  assert.equal(setup.queries().length, 1);
});

test('a lost read permission acquires nothing and discloses nothing',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    // The same installation restarted with no read on this org.
    await writeFile(setup.profilePath, JSON.stringify({...setup.profile,
      accountConfigurationWire: accountConfiguration(setup.org.orgId,
        ['Other_Object__c'])}));
    const {client} = await setup.open();
    const before = setup.org.seen.length;
    assert.deepEqual((await client.resources(setup.connection)).resources,
      []);
    await assert.rejects(client.inspectResource(setup.connection,
      'Test_Record__c'), {code: 'ResourceDiscoveryDenied'});
    // The read is refused at submit: no Run, no provider request.
    const submissionRef = client.newSubmission({nonce: 'revoked-1'});
    let deniedOutcome: PreparationFailed | undefined;
    await assert.rejects(client.startSource(program, {format: 'json', submissionRef}), error => {
      assert.equal((error as HostError).code, 'SubmissionPreparationFailed');
      deniedOutcome = getSubmissionOutcome(error) as PreparationFailed;
      assert.match(deniedOutcome.problem.code, /^ACTQL_E_ACCOUNT_/u);
      assert.equal(deniedOutcome.problem.classification, 'operation_failed');
      assert.equal(Object.hasOwn(deniedOutcome, 'admission'), false);
      return true;
    });
    assert.deepEqual(await client.lookupSubmission(submissionRef), deniedOutcome);
    assert.equal(setup.org.seen.length, before);
    assert.equal(setup.queries().length, 0);
  });

test('a publication of another connection or Site generation is refused',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    for (const change of [{siteGeneration: 2},
      {connectionRevision: 'connection-revision-b'},
      {orgId: '00D000000000009EAA'}]) {
      await writeFile(setup.sitePath, JSON.stringify({...setup.siteDocument,
        ...change}));
      let originalFailure;
      await assert.rejects(setup.open(), error => {
        originalFailure = error as HostError;
        assert.equal((error as HostError).code, 'InstalledHostInitializationFailed');
        assert.equal((error as HostError).primaryFailure!.code, 'ForeignSalesforceDeclaration');
        assert.strictEqual((error as HostError).cause, (error as HostError).primaryFailure);
        const field = {siteGeneration: 'site_generation',
          connectionRevision: 'connection_revision', orgId: 'org_id'}[Object.keys(change)[0]];
        assert.deepEqual((error as HostError).primaryFailure!.fields, [field]);
        return true;
      }, JSON.stringify(change));
      assert.equal((await originalFailure!.cleanupHandle!.retry()).pending, false,
        'the same refused initialization must retire before another generation');
    }
    // An altered publication is refused as well.
    await writeFile(setup.sitePath, JSON.stringify(setup.siteDocument));
    const body = JSON.parse(await readFile(setup.profile.publicationPath,
      'utf8'));
    body.evidence.describeResponseSha256[0] = 'f'.repeat(64);
    await writeFile(setup.profile.publicationPath, JSON.stringify(body));
    await assert.rejects(setup.open());
    assert.equal(setup.queries().length, 0);
  });

type InstalledAdapterRuntime = InstalledSourceRuntime & Parameters<typeof openHostInitializationPreparation>[1] &
  Pick<typeof commonMoon, 'clientProgramCheckEnvironment' | 'clientProgramPreparationReady' |
    'clientProgramPrepareEffectFreeWithParameters' | 'clientPrepareInstalledSequenceContracts' |
    'clientProgramPrepareMultiCapturedLocalInstalledLedger'>;

// A Run whose acquisition ended without a capture: the Run fails, nothing is
// retried, and the Host still closes (its dispatch owner holds nothing).
// The installed source adapter the standard Host loads, and the prepared
// `source` Program's acquisition inputs, for asserting how an acquisition
// ended.
async function installedAdapter(setup: Setup, source: string, runtime: InstalledAdapterRuntime = commonMoon) {
  const {loadInstalledSource} = await import(
    '../../../host-node/installed-source.mjs');
  const spec = (name: string) => readFile(join(repository, name), 'utf8');
  const base = (await spec('spec/local-check-environment.json')).trimEnd();
  const root = join(setup.root, 'adapter-state'), state = {};
  let active = true, childrenPending = false, closed = false;
  let adapter: StartupAdapter | undefined, services: ReturnType<typeof createInstalledHostServices> | undefined, initializationFailure: HostError | undefined;
  const current = () => assert.equal(active, true, 'same original initializer remains current') as undefined;
  // Retain the actual parent before any constructor. Existing fixture cleanup
  // runs these same duties before deleting its owned directory, including a
  // failed load; Promise settlement alone never retires an original child.
  setup.retainCleanup(async () => {
    if (closed) return;
    if (initializationFailure?.cleanupHandle?.status().pending === true) {
      await initializationFailure.cleanupHandle.retry();
      assert.equal(initializationFailure.cleanupHandle!.status().pending, false);
    }
    await adapter?.close();
    if (services !== undefined) {
      assert.equal(await closeInstalledAccountConstruction(services), true);
      assert.equal(retireInstalledSourceInitialization(services), true);
    }
    childrenPending = false;
    closeHostInitializationPreparation(state);
    active = false; closed = true;
  });
  const input = Object.freeze({root, purpose: 'original Salesforce adapter component'});
  const parent = openHostInitializationPreparation(state, runtime, input, current, () => childrenPending);
  services = createInstalledHostServices({root, principalId: owner, moon: runtime,
    initialPreparation: parent, assertCurrent: current, accountCurrent: current});
  childrenPending = true;
  try {
    adapter = await loadInstalledSource(setup.profilePath, {
      root, principalId: owner,
      moon: runtime, runtimeUrl: new URL(
        '../../../../_build/js/release/build/connectors_builtin_node/' +
        'connectors_builtin_node.js', import.meta.url),
      baseEnvironmentWire: base, resolveSecret: secret, installationServices: services}) as StartupAdapter;
  } catch (cause) {
    initializationFailure = cause as HostError;
    throw cause;
  }
  const environment = runtime.clientProgramCheckEnvironment(
    adapter.environmentWire, JSON.parse(adapter.environmentWire)
      .evidence_bundle_cid, false, false, true, false, false, false, false);
  const preparedProgram = runtime.clientProgramPreparationReady(
    runtime.clientProgramPrepareEffectFreeWithParameters(source, 'json',
      environment, undefined));
  const aoa = JSON.parse(await spec('spec/contracts/actql-aoa.json'));
  const contracts = {
    values: JSON.stringify(aoa.execution_contracts['REL.values']),
    fragment: JSON.stringify(
      aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
    ordered: JSON.stringify(aoa.execution_contracts['REL.derive.ordered'])};
  // The existing Core query ports consume the retained checked contract
  // original, never the former raw registry String or a reconstructed tuple.
  const registry = checked(runtime.clientPrepareInstalledSequenceContracts(
    await spec('spec/dependencies/aoa-pipeline-registry.json'),
    contracts.values, contracts.fragment, contracts.ordered)) as Parameters<SourceAdapter['prepare']>[0]['registry'];
  const common = {preparedProgram, registry, ...contracts};
  // These direct adapter components consume the same checked acquisition and
  // its existing Core Ledger, just like the explicit accounted case below.
  // This fixture is not a normal Host admission or a second provider grant.
  const openAccounted = async (facts: Parameters<StartupAdapter['prepare']>[0] & {
    preparedProgram: unknown; values: string; fragment: string; ordered: string;
  }) => {
    const preparedSource = facts.preparedSource ?? await adapter!.prepare(facts);
    const capacity = adapter.ledgerCapacity(preparedSource);
    const ledger = runtime.clientProgramPrepareMultiCapturedLocalInstalledLedger(
      facts.preparedProgram, [capacity.capacity], [capacity.transferBytes],
      [capacity.executionBytes], facts.registry, facts.values, facts.fragment, facts.ordered);
    assert.notEqual(ledger, undefined, 'original checked provider capture has an accounted Ledger');
    return adapter!.open({...facts, preparedSource, ledger});
  };
  return {adapter, common, openAccounted};
}

async function assertEndedRun(setup: Setup, client: Client, requestId: string) {
  const submissionRef = client.newSubmission({nonce: requestId});
  const execution = await client.startSource(program, {format: 'json', submissionRef});
  assert.equal((await execution.wait()).status, 'failed');
  const requests = setup.org.seen.length;
  const found = await client.lookupSubmission(submissionRef);
  assert.equal(found.kind, 'ready');
  assert.deepEqual(found.admission.ref, execution.ref);
  assert.equal((await execution.wait()).status, 'failed');
  assert.equal(setup.org.seen.length, requests);
}

test('a delegated read with no Checkpoint ends at dispatch and the Host closes',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    // The account delegates the read and this Host installs no Checkpoint:
    // nothing can answer it, so the dispatch's current read decision refuses
    // it before any provider request. The Run fails once, nothing is
    // retried, and the Host's dispatch owner holds nothing at close.
    await writeFile(setup.profilePath, JSON.stringify({...setup.profile,
      accountConfigurationWire: accountConfiguration(setup.org.orgId,
        ['Test_Record__c'], 'delegate')}));
    const {client, close} = await setup.open();
    const before = setup.org.seen.length;
    await assertEndedRun(setup, client, 'delegated-1');
    assert.equal(setup.org.seen.length, before);
    await close();
  });

test('a read denied when the acquisition opens is stated as not started',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    const {adapter, common, openAccounted} = await installedAdapter(setup, program);
    try {
      // The read is allowed when prepared and revoked before the dispatch.
      let decisions = 0;
      const access = {...adapter.sourceAccess, authorization: {
        authorize: async (...args: Parameters<SourceAuthorize>) => ++decisions === 1
          ? (adapter.sourceAccess.authorization!.authorize as SourceAuthorize)(...args)
          : Object.freeze({action: 'deny', reason: 'no_match'}) as Awaited<ReturnType<SourceAuthorize>>}};
      const preparedSource = await adapter.prepare({...common,
        sourceAccess: access});
      const before = setup.org.seen.length;
      await assert.rejects(openAccounted({...common, sourceAccess: access,
        preparedSource}), error => (error as HostError).outcome === 'not_started' &&
        (error as HostError).code === 'ExecutionAuthorizationDenied');
      assert.equal(setup.org.seen.length, before);
    } finally {
      adapter.close();
    }
  });

test('a provider failure after the read started ends its Run once',
  async t => {
    const setup = await installation(t, {queryFailureStatus: 503});
    await setup.publish();
    const {client, close} = await setup.open();
    await assertEndedRun(setup, client, 'failed-after-start');
    // One query was sent and none repeated.
    assert.equal(setup.queries().length, 1);
    await close();
  });

test('a copied Salesforce runtime cannot replace the original Account constructor',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    const before = setup.org.seen.length;
    await assert.rejects(installedAdapter(setup, program, {...commonMoon}),
      error => (error as HostError).primaryFailure?.code === 'ForeignAccountConstructionRuntime');
    assert.equal(setup.org.seen.length, before);
    assert.equal(setup.queries().length, 0);
  });

// Synthetic records: long text in several columns across many rows.
const records = (count: number, textBytes: number) => Array.from({length: count},
  (_, index) => {
    const tag = String(index).padStart(3, '0');
    return {Id: `a00000000000${tag}`,
      Name: `n${tag}`.padEnd(textBytes, 'n'),
      External_Key__c: `k${tag}`.padEnd(textBytes, 'k'),
      Optional_Text__c: index % 2 === 0 ? null
        : `t${tag}`.padEnd(textBytes, 't')};
  });

test('long text in several columns and many rows reaches the Named Result',
  async t => {
    // 60 rows of about 3 x 1,500 characters: each row fits one Local import
    // batch; the whole input spans several.
    const stored = records(60, 1500);
    const setup = await installation(t, {storedRecords: stored});
    await setup.publish();
    const {client, close} = await setup.open();
    const execution = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'long-rows'})});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const rows = await execution.result('records').all();
    assert.deepEqual(rows.map(row => [row.External_Key__c, row.Name]).sort(),
      stored.map(row => [row.External_Key__c, row.Name]).sort());
    await close();
  });

test('an acquisition over its capture bound publishes nothing and ends once',
  async t => {
    // 100 rows of 3 x 10,000 characters exceed what one acquisition may
    // capture (about 1 MB of text).
    const setup = await installation(t, {storedRecords: records(100, 10000)});
    await setup.publish();
    const {client, close} = await setup.open();
    const execution = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'over-capture'})});
    assert.equal((await execution.wait()).status, 'failed');
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    // The Host holds nothing for the Run: it closes.
    await close();
  });

// Current recovery of an independently authored historical-format held read.
// New epoch submissions are not used as an old-public-producer oracle.
const historicalHeldAuthorization = <T extends object,>(extra?: T) =>
  checkpointAuthorization({sweepPage: 100, ...extra});

async function heldRead(client: Client, original: Historical) {
  const held = await client.lookupRequest(original.requestId);
  assert.equal(held.kind, 'held');
  assert.equal(held.state, 'waiting_checkpoint');
  assert.equal(held.prepareAttemptId, original.prepareAttemptId);
  assert.equal(held.checkpoint!.checkpointCid, original.checkpointCid);
  assert.equal(Object.hasOwn(held, 'ref'), false);
  return held;
}

async function waitFor<T>(check: () => T | PromiseLike<T>) {
  for (let attempt = 0; attempt < 400; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  throw new Error('Timeout');
}

// Publish under a read the account allows, then install the Host with the
// read delegated to its Checkpoint.
async function delegatedInstallation(t: TestContext, options?: InstallationOptions) {
  const setup = await installation(t, options) as Setup & {openHeld(requestId: string, options: Partial<OpenOptions>):
    Promise<Awaited<ReturnType<Setup['open']>> & {original: Historical}>};
  await setup.publish();
  await writeFile(setup.profilePath, JSON.stringify({...setup.profile,
    accountConfigurationWire: accountConfiguration(setup.org.orgId,
      ['Test_Record__c'], 'delegate')}));
  setup.openHeld = async (requestId: string, {authorization}: Partial<OpenOptions>) => {
    const before = setup.org.seen.length;
    // Initial public construction owns the empty journal/root. Close all its
    // handles before storing synthetic originals; recovery admits them anew.
    const bootstrap = await setup.open({authorization});
    await bootstrap.client.close(); await bootstrap.close();
    const original = await writeSyntheticHistoricalHeldSalesforce({directory: join(setup.root, 'state'),
      document: program, requestId, authorization: authorization as unknown as Parameters<typeof writeSyntheticHistoricalHeldSalesforce>[0]['authorization'],
      sourceProfile: JSON.parse(await readFile(setup.profilePath, 'utf8')),
      siteProfile: setup.siteDocument, runtimeRootUrl: new URL('../../../../', import.meta.url),
      expressionContractUrl: new URL('../../../../spec/contracts/actql-expressions.json', import.meta.url)});
    const waiting = await setup.open({authorization});
    assert.equal(setup.org.seen.length, before, 'Historical setup and admission perform no provider I/O');
    const snapshot = await syntheticHeldSnapshot(join(setup.root, 'state'), original);
    assert.deepEqual(snapshot.runs, []); assert.deepEqual(snapshot.accepted, []);
    assert.equal(snapshot.intents, 0);
    return {...waiting, original};
  };
  return setup;
}

async function openCombinedSourceJournal(root: string) {
  const host = join(root, 'state');
  for (const file of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
    'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3',
    'checkpoints/private-store/delivery-attempts.sqlite3']) {
    await assert.rejects(access(join(host, file)), {code: 'ENOENT'});
  }
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  return new DatabaseSync(join(host, stateDirectory, journalDatabaseFile), {readOnly: true});
}

test('new epoch Salesforce read delegation fails before provider work', async t => {
  const setup = await delegatedInstallation(t);
  const first = await setup.open({authorization: checkpointAuthorization({})});
  const before = setup.org.seen.length;
  const submissionRef = first.client.newSubmission({nonce: 'new-epoch-salesforce-read'});
  let outcome: PreparationFailed | undefined;
  await assert.rejects(first.client.startSource(program, {format: 'json', submissionRef}), error => {
    assert.equal((error as HostError).code, 'SubmissionPreparationFailed');
    outcome = getSubmissionOutcome(error) as PreparationFailed;
    assert.equal(outcome.kind, 'preparation_failed');
    assert.equal(outcome.problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
    assert.deepEqual(outcome.submissionRef, submissionRef);
    assert.equal(Object.hasOwn(outcome, 'admission'), false);
    return true;
  });
  const journal = await openCombinedSourceJournal(setup.root);
  try {
    assert.equal(journal.prepare(`SELECT COUNT(*) AS n FROM actql_records
      WHERE namespace IN ('client_runs', 'client_checkpoint_id_index', 'client_source_acquisition_originals')
        OR namespace GLOB 'client_pending_checkpoints/*'`).get()!.n, 0);
    assert.deepEqual(journal.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.phase') AS phase
      FROM actql_records WHERE namespace = 'client_submitted_intents'`).all().map(row => row.phase),
      ['preparation_failed']);
  } finally {journal.close();}
  assert.deepEqual((await first.client.checkpoints()).items, []);
  assert.equal(setup.org.seen.length, before);
  await first.close();
  const second = await setup.open({authorization: checkpointAuthorization({})});
  assert.deepEqual(await second.client.lookupSubmission(submissionRef), outcome);
  assert.equal(setup.org.seen.length, before);
});

test('a synthetic historical held read is approved across a Host restart and reaches the Named Result',
  async t => {
    const setup = await delegatedInstallation(t);
    const first = await setup.openHeld('held-read', {authorization:
      historicalHeldAuthorization({resumeAfterAnswer: false, reviewReaders: ['reviewer-principal']})});
    const before = setup.org.seen.length;
    const hold = await heldRead(first.client, first.original);
    assert.equal(hold.checkpoint!.kind, 'read_access');
    const reviewer = await first.as('reviewer-token');
    const {items: [summary]} = await reviewer.checkpoints();
    const summaryReview = await reviewer.reviewCheckpoint(summary);
    assert.equal(new TextDecoder().decode(summaryReview.bytes), first.original.reviewWire);
    await reviewer.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}], {signer});
    // Nothing was read while the request was held and answered.
    assert.equal(setup.org.seen.length, before);
    const approvedSnapshot = await syntheticHeldSnapshot(join(setup.root, 'state'), first.original);
    assert.deepEqual(approvedSnapshot.runs, []); assert.deepEqual(approvedSnapshot.accepted, []);
    await first.close();
    const second = await setup.open({authorization: historicalHeldAuthorization()});
    const found = await waitFor(async () => {
      const lookup = await second.client.lookupRequest('held-read');
      assert.notEqual((lookup as EndableLookup).state, 'ended', JSON.stringify(lookup));
      return lookup.kind === 'found' ? lookup : undefined;
    });
    const execution = await second.client.attach(found.ref);
    const state = await waitFor(async () => {
      const current = await execution.wait();
      return ['succeeded', 'failed', 'cancelled'].includes(current.status)
        ? current : undefined;
    });
    assert.equal(state.status, 'succeeded');
    const rows = await execution.result('records').all();
    assert.deepEqual(rows.map(row => [row.External_Key__c, row.Name]).sort(),
      [['key-1', 'record-1'], ['key-3', 'record-3']]);
    // The approved read described its Resource and queried once.
    assert.equal(setup.queries().length, 1);
    const finished = await waitFor(async () => {
      const snapshot = await syntheticHeldSnapshot(join(setup.root, 'state'), first.original);
      return snapshot.runs[0]?.status === 'succeeded' &&
        Object.entries(snapshot.holdings).every(([name, state]) =>
          state === (name === 'invocation_request' ? 'held' : 'retired')) &&
        Object.entries(snapshot.physicalHoldings).every(([name, present]) =>
          present === (name === 'invocation_request')) && snapshot.pendingPhysicalDeletions === 0 && snapshot;
    });
    assert.equal((finished as SavedSnapshot).runs.length, 1);
    assert.equal((finished as SavedSnapshot).intents, 0);
    assert.deepEqual((finished as SavedSnapshot).accepted, [{caller_request_id: first.original.requestId,
      logical_request_scope_cid: first.original.logicalRequestScopeCid,
      intent_fingerprint_cid: first.original.intentFingerprintCid,
      program_definition_cid: first.original.programDefinitionCid,
      parameter_values_cid: first.original.parameterValuesCid,
      caller_input_intent_cid: first.original.callerInputIntentCid,
      run_definition_cid: found.ref.runDefinitionCid, physical_start_reserved: 1}]);
    await second.close();
    const readsBeforeRestart = setup.org.seen.length;
    const third = await setup.open({authorization: historicalHeldAuthorization()});
    const restored = await third.client.lookupRequest(first.original.requestId) as FoundLookup;
    assert.deepEqual(restored.ref, found.ref);
    assert.deepEqual(await (await third.client.attach(restored.ref)).result('records').all(), rows);
    assert.equal(setup.org.seen.length, readsBeforeRestart, 'Result recovery must not reread the provider');
  });

test('a synthetic historical expired, cancelled or retargeted approval reads nothing',
  async t => {
    // Expired: the approval lapses before the Host resumes the read.
    const expired = await delegatedInstallation(t);
    const e1 = await expired.openHeld('expired-read', {authorization: historicalHeldAuthorization({
      checkpointTtlMs: 8000, resumeAfterAnswer: false, reviewReaders: ['reviewer-principal']})});
    await heldRead(e1.client, e1.original);
    const eReviewer = await e1.as('reviewer-token');
    const {items: [eSummary]} = await eReviewer.checkpoints();
    const eSummaryReview = await eReviewer.reviewCheckpoint(eSummary);
    assert.equal(new TextDecoder().decode(eSummaryReview.bytes), e1.original.reviewWire);
    await eReviewer.resolveCheckpoints([{checkpoint: eSummary,
      decision: 'approved'}], {signer});
    await e1.close();
    await new Promise(resolve => setTimeout(resolve,
      Math.max(0, Date.parse(eSummary.expiresAt) + 300 - Date.now())));
    const eBefore = expired.org.seen.length;
    const e2 = await expired.open({authorization: historicalHeldAuthorization({
      checkpointTtlMs: 8000})});
    await waitFor(async () => (await e2.client.lookupRequest('expired-read') as EndableLookup)
      .state === 'ended');
    assert.equal(expired.org.seen.length, eBefore);

    // Cancelled: the request is cancelled after approval, before resuming.
    const cancelled = await delegatedInstallation(t);
    const c1 = await cancelled.openHeld('cancelled-read', {authorization:
      historicalHeldAuthorization({resumeAfterAnswer: false, reviewReaders: ['reviewer-principal']})});
    await heldRead(c1.client, c1.original);
    const cReviewer = await c1.as('reviewer-token');
    const {items: [cSummary]} = await cReviewer.checkpoints();
    const cSummaryReview = await cReviewer.reviewCheckpoint(cSummary);
    assert.equal(new TextDecoder().decode(cSummaryReview.bytes), c1.original.reviewWire);
    await cReviewer.resolveCheckpoints([{checkpoint: cSummary,
      decision: 'approved'}], {signer});
    await c1.client.cancelRequest('cancelled-read');
    await c1.close();
    const cBefore = cancelled.org.seen.length;
    const c2 = await cancelled.open({authorization: historicalHeldAuthorization()});
    await waitFor(async () => (await c2.client.lookupRequest(
      'cancelled-read') as EndableLookup).state === 'ended');
    assert.equal(cancelled.org.seen.length, cBefore);

    // Retargeted: the declaration is republished after approval with another
    // field set, so the same Program would read another declared target.
    const retargeted = await delegatedInstallation(t);
    const r1 = await retargeted.openHeld('retargeted-read', {authorization:
      historicalHeldAuthorization({resumeAfterAnswer: false, reviewReaders: ['reviewer-principal']})});
    await heldRead(r1.client, r1.original);
    const rReviewer = await r1.as('reviewer-token');
    const {items: [rSummary]} = await rReviewer.checkpoints();
    const rSummaryReview = await rReviewer.reviewCheckpoint(rSummary);
    assert.equal(new TextDecoder().decode(rSummaryReview.bytes), r1.original.reviewWire);
    await rReviewer.resolveCheckpoints([{checkpoint: rSummary,
      decision: 'approved'}], {signer});
    await r1.close();
    retargeted.org.setOptionalText(true);
    await writeFile(retargeted.profilePath, JSON.stringify(
      retargeted.profile));
    await retargeted.publish();
    await writeFile(retargeted.profilePath, JSON.stringify({
      ...retargeted.profile, accountConfigurationWire: accountConfiguration(
        retargeted.org.orgId, ['Test_Record__c'], 'delegate')}));
    const rBefore = retargeted.queries().length;
    const r2 = await retargeted.open({authorization: historicalHeldAuthorization()});
    await waitFor(async () => (await r2.client.lookupRequest(
      'retargeted-read') as EndableLookup).state === 'ended');
    assert.equal(retargeted.queries().length, rBefore);
  });

// A Program reading the declared `date` and `datetime` fields through the
// same scan, filter and select acquisition chain; the filter keeps every
// stored record.
const temporalProgram = JSON.stringify({version: 'actql/0.1',
  id: 'salesforce-temporal', stages: [
    {id: 'acquire',
      inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
      steps: [{filter: "Id <> 'none'", as: 'filtered'},
        {select: ['Id', 'Due_Date__c', 'Due_At__c'], as: 'captured'}],
      results: {r: {from: 'captured',
        fields: ['Id', 'Due_Date__c', 'Due_At__c']}}},
    {id: 'compute',
      inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
      steps: [{select: ['Id', 'Due_Date__c', 'Due_At__c'], as: 'out'}],
      results: {r: {from: 'out', fields: ['Id', 'Due_Date__c', 'Due_At__c']}}},
  ],
  results: {records: {from: {stage: 'compute', result: 'r'}}}});

const retainedSalesforceEventsDocument = () => ({version: 'actql/0.1',
  id: 'salesforce-retained-events',
    stages: [{id: 'acquire', inputs: {remote: {connector: 'crm-main',
      resource: 'Test_Record__c'}}, steps: [
      {filter: "Id <> 'none'", as: 'filtered'},
      {select: ['Id', 'Due_At__c', 'Name'], as: 'captured'},
    ], results: {r: {from: 'captured', fields: ['Id', 'Due_At__c', 'Name']}}},
    {id: 'events', inputs: {rows: {result: {stage: 'acquire', result: 'r'}}},
      steps: [
        {from: 'rows', derive: {clock: '0'}, as: 'clocked'},
        {from: 'clocked', to_events: {id: 'Id', time: 'clock'}, as: 'source'},
        {from: 'source', watermark_events: {watermark_ms: 1, policy: 'mark'},
          as: 'marked'},
        {from: 'marked', events: true, as: 'out'},
        {from: 'out', filter: "Name <> 'none'", as: 'filtered'},
      ], results: {r: {from: 'filtered', fields: ['Id', 'Due_At__c', 'Name',
        'clock', 'watermark_ms', 'late', 'watermark_decision']}}},
    {id: 'consumer_a', inputs: {x: {result: {stage: 'events', result: 'r'}}},
      steps: [{select: ['Id', 'Name'], as: 'out'}],
      results: {r: {from: 'out', fields: ['Id', 'Name']}}},
    {id: 'consumer_b', inputs: {x: {result: {stage: 'events', result: 'r'}}},
      steps: [{select: ['Name'], as: 'out'}],
      results: {r: {from: 'out', fields: ['Name']}}}],
    results: {
      published: {from: {stage: 'events', result: 'r'}},
      consumed_a: {from: {stage: 'consumer_a', result: 'r'}},
      consumed_b: {from: {stage: 'consumer_b', result: 'r'}},
    }});

const retainedEventRecords = [
  {Id: 'a00000000000001', Name: 'first', External_Key__c: 'key-1',
    Due_Date__c: '2024-05-22', Due_At__c: '2012-07-12T17:49:01.123+0000'},
  {Id: 'a00000000000002', Name: 'second', External_Key__c: 'key-2',
    Due_Date__c: '2024-05-23', Due_At__c: '2012-07-13T17:49:01.123+0000'},
];

test('retained Salesforce rows feed the formal Events Bridge', async t => {
  const observations: Observation[] = [];
  const setup = await installation(t, {temporalFields: true,
    retainedRelationOutput: true, storedRecords: retainedEventRecords});
  await setup.publish();
  const {client, close} = await setup.open({authorization: checkpointAuthorization({
    observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
  })});
  const document = retainedSalesforceEventsDocument();
  const submissionRef = client.newSubmission({nonce: 'salesforce-retained-events'});
  const execution = await client.startSource(JSON.stringify(document),
    {format: 'json', submissionRef});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('published').all(), [
    {Id: 'a00000000000001', Due_At__c: '2012-07-12T17:49:01.123Z',
      Name: 'first', clock: 0, watermark_ms: 1, late: true,
      watermark_decision: 'mark'},
    {Id: 'a00000000000002', Due_At__c: '2012-07-13T17:49:01.123Z',
      Name: 'second', clock: 0, watermark_ms: 1, late: true,
      watermark_decision: 'mark'},
  ]);
  assert.deepEqual(await execution.result('consumed_a').all(), [
    {Id: 'a00000000000001', Name: 'first'},
    {Id: 'a00000000000002', Name: 'second'},
  ]);
  assert.deepEqual(await execution.result('consumed_b').all(), [
    {Name: 'first'}, {Name: 'second'},
  ]);
  assert.equal(setup.queries().length, 1);
  const resent = await client.startSource(JSON.stringify(document),
    {format: 'json', submissionRef});
  assert.deepEqual(resent.ref, execution.ref);
  assert.equal(setup.queries().length, 1);
  await close();
  const reopened = await setup.open({authorization: checkpointAuthorization()});
  const attached = await reopened.client.attach(execution.ref);
  assert.deepEqual(await attached.result('published').all(), [
    {Id: 'a00000000000001', Due_At__c: '2012-07-12T17:49:01.123Z',
      Name: 'first', clock: 0, watermark_ms: 1, late: true,
      watermark_decision: 'mark'},
    {Id: 'a00000000000002', Due_At__c: '2012-07-13T17:49:01.123Z',
      Name: 'second', clock: 0, watermark_ms: 1, late: true,
      watermark_decision: 'mark'},
  ]);
  assert.equal(setup.queries().length, 1);
  assert.equal(observations.filter(item => item.name ===
    'acquisition_completed').length, 1);
  const representations = observations.filter(item => item.name ===
    'computed').at(-1)?.detail.outputRepresentations;
  assert.ok(representations?.some(item => item.representation ===
    'retained-file'));
  assert.ok(representations!.some(item => item.representation ===
    'managed-local-memory'));
});

test('retained Salesforce Events failure publishes no partial Result',
  async t => {
    const setup = await installation(t, {retainedRelationOutput: true,
      temporalFields: true, storedRecords: retainedEventRecords.map(record =>
        ({...record, Name: 'same'}))});
    await setup.publish();
    const {client, close} = await setup.open({authorization:
      checkpointAuthorization()});
    const document = retainedSalesforceEventsDocument();
    document.id = 'salesforce-retained-events-duplicate';
    (document.stages[1].steps[1] as {to_events: {id: string}}).to_events.id = 'Name';
    const requestId = 'salesforce-retained-events-duplicate';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('published').all());
    assert.equal(setup.queries().length, 1);
    await assertNoSnapshotFiles(t, setup.root);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 1);
    await close();
    const reopened = await setup.open({authorization: checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    assert.equal(setup.queries().length, 1);
  });

test('retained Salesforce Events later filter failure keeps no Result',
  async t => {
    const setup = await installation(t, {retainedRelationOutput: true,
      temporalFields: true, storedRecords: retainedEventRecords});
    await setup.publish();
    const {client, close} = await setup.open({authorization:
      checkpointAuthorization()});
    const document = retainedSalesforceEventsDocument();
    document.id = 'salesforce-retained-events-later-failure';
    (document.stages[1].steps[4] as {filter: string}).filter = 'clock / (clock - clock) > 0';
    const requestId = 'salesforce-retained-events-later-failure';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('published').all());
    assert.equal(setup.queries().length, 1);
    await assertNoSnapshotFiles(t, setup.root);
    await close();
    const reopened = await setup.open({authorization: checkpointAuthorization()});
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    assert.equal(setup.queries().length, 1);
  });

test('retained Salesforce Events input stays owned through cancellation',
  async t => {
    let reachedCapture: () => void;
    const captured = new Promise<void>(resolve => { reachedCapture = resolve; });
    let releaseCapture: () => void;
    const pause = new Promise<void>(resolve => { releaseCapture = resolve; });
    t.after(() => releaseCapture!());
    const setup = await installation(t, {retainedRelationOutput: true,
      temporalFields: true, storedRecords: retainedEventRecords});
    await setup.publish();
    const {client} = await setup.open({authorization: checkpointAuthorization({
      faultInjection(name: string) {
        if (name === 'acquisition_completed') {
          reachedCapture!();
          return pause;
        }
      },
    })});
    const document = retainedSalesforceEventsDocument();
    document.id = 'salesforce-retained-events-cancel';
    const requestId = 'salesforce-retained-events-cancel';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    await captured;
    assert.equal(setup.queries().length, 1);
    await execution.cancel();
    releaseCapture!();
    const state = await execution.wait();
    assert.equal(state.status, 'cancelled', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('published').all());
    assert.equal(setup.queries().length, 1);
    await assertNoSnapshotFiles(t, setup.root);
  });

test('Salesforce dates and UTC datetimes reach the Named Result as the same values',
  async t => {
    const setup = await installation(t, {temporalFields: true});
    await setup.publish();
    const {client, close} = await setup.open();
    const execution = await client.startSource(temporalProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'temporal-read'})});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const rows = await execution.result('records').all();
    // Independently expected from the org's stored replies: the date as it
    // is, the `+0000` datetime as the same UTC instant ending in Z, and
    // nulls kept.
    assert.deepEqual(rows.map(row => [row.Id, row.Due_Date__c, row.Due_At__c])
      .sort(), [
      ['a00000000000001', '2024-05-22', '2012-07-12T17:49:01.123Z'],
      ['a00000000000002', null, null],
      ['a00000000000003', '1700-01-01', '4000-12-31T00:00:00.000Z'],
    ]);
    await close();
  });

test('a datetime outside its declared type fails the acquisition, typed',
  async t => {
    // A reply in another offset is not converted to UTC: the whole
    // acquisition fails and nothing is published.
    const stored = [
      {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
        Due_Date__c: '2024-05-22', Due_At__c: '2012-07-12T17:49:01.123+0000'},
      {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2',
        Due_Date__c: '2024-05-23', Due_At__c: '2012-07-13T02:49:01.123+0900'}];
    const setup = await installation(t, {temporalFields: true,
      storedRecords: stored});
    await setup.publish();
    const {client, close} = await setup.open();
    const execution = await client.startSource(temporalProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'temporal-violation'})});
    assert.equal((await execution.wait()).status, 'failed');
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    await close();
    // The adapter states the failure: a typed value violation naming the
    // Resource, field, declared type and kind, never the value, after the
    // read stopped.
    const {adapter, common, openAccounted} = await installedAdapter(setup, temporalProgram);
    try {
      const before = setup.queries().length;
      const failure = await openAccounted(common).then(() => undefined,
        error => error);
      assert.equal(failure?.code, 'SalesforceValueViolation',
        String(failure?.code));
      assert.equal(failure.outcome, 'stopped');
      assert.deepEqual(failure.cause!.violation, {expected_type: 'timestamp',
        field: 'Due_At__c', kind: 'format', resource: 'Test_Record__c'});
      assert.equal(JSON.stringify(failure.cause!.violation).includes('2012'),
        false);
      assert.equal(setup.queries().length, before + 1);
    } finally {
      adapter.close();
    }
  });

test('a capture budget overrun is not a value violation', async t => {
  const setup = await installation(t, {storedRecords: records(100, 10000)});
  await setup.publish();
  const {adapter, common, openAccounted} = await installedAdapter(setup, program);
  try {
    const failure = await openAccounted(common).then(() => undefined,
      error => error);
    assert.ok(failure);
    assert.notEqual(failure.code, 'SalesforceValueViolation');
    assert.equal(failure.cause?.violation, undefined);
  } finally {
    adapter.close();
  }
});

test('a runtime without the value violation entry is refused before provider I/O',
  async t => {
    const published = await installation(t);
    await published.publish();
    const before = published.org.seen.length;
    const {clientProgramSalesforceQueryReadValueViolation: _omitted, ...moon} =
      commonMoon;
    await assert.rejects(installedAdapter(published, program, moon),
      error => ((error as HostError).primaryFailure ?? (error as HostError)).code === 'InvalidSalesforceSourceRuntime');
    assert.equal(published.org.seen.length, before);
  });

// A Program reading the declared Number(15,2) `Amount__c` through the scan,
// filter and select acquisition chain.
const numberProgram = JSON.stringify({version: 'actql/0.1',
  id: 'salesforce-number', stages: [
    {id: 'acquire',
      inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
      steps: [{filter: "Id <> 'none'", as: 'filtered'},
        {select: ['Id', 'Amount__c'], as: 'captured'}],
      results: {r: {from: 'captured', fields: ['Id', 'Amount__c']}}},
    {id: 'compute',
      inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
      steps: [{select: ['Id', 'Amount__c'], as: 'out'}],
      results: {r: {from: 'out', fields: ['Id', 'Amount__c']}}},
  ],
  results: {records: {from: {stage: 'compute', result: 'r'}}}});

test('Salesforce Number16 reaches its exact Named Result and same Run Host reopen', async t => {
  const setup = await installation(t, {numberFields: true, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Wide_Amount__c: numberText('12345678901234.56')},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Wide_Amount__c: null},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3',
      Wide_Amount__c: numberText('-99999999999999.99')},
  ]});
  await setup.publish();
  const {client, close} = await setup.open();
  const document = JSON.parse(numberProgram.replaceAll('Amount__c', 'Wide_Amount__c'));
  document.stages[0].inputs.remote.view = 'records';
  const before = setup.org.seen.length;
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  assert.equal(setup.org.seen.length, before);
  assert.equal(setup.queries().length, 0);
  const execution = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'number16-original-public'})});
  const state = await execution.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const result = execution.result('records');
  assert.deepEqual((await result.describe()).columns, [
    {name: 'Id', contract: {type: 'string', nullable: false}},
    {name: 'Wide_Amount__c', contract: {type: 'decimal', nullable: true, precision: 16, scale: 2}},
  ]);
  const expected = [
    {Id: 'a00000000000001', Wide_Amount__c: '12345678901234.56'},
    {Id: 'a00000000000002', Wide_Amount__c: null},
    {Id: 'a00000000000003', Wide_Amount__c: '-99999999999999.99'},
  ];
  assert.deepEqual(await result.all(), expected);
  const originalRef = execution.ref, queries = setup.queries().length;
  assert.ok(queries > 0);
  await close();
  const reopened = await setup.open();
  const restored = await reopened.client.attach(originalRef);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queries);
});

for (const numberNativeType of ['currency', 'percent']) {
test(`Salesforce ${numberNativeType}16 preserves exact digits through Named Result and same Run reopen`, async t => {
  const setup = await installation(t, {numberFields: true, numberNativeType, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Wide_Amount__c: numberText('12345678901234.56')},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Wide_Amount__c: null},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3',
      Wide_Amount__c: numberText('-99999999999999.99')},
  ]});
  await setup.publish();
  const {client, close} = await setup.open();
  const document = JSON.parse(numberProgram.replaceAll('Amount__c', 'Wide_Amount__c'));
  document.stages[0].inputs.remote.view = 'records';
  const before = setup.org.seen.length;
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  assert.equal(setup.org.seen.length, before);
  assert.equal(setup.queries().length, 0);
  const execution = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: `${numberNativeType}16-original-public`})});
  const state = await execution.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const result = execution.result('records');
  assert.deepEqual((await result.describe()).columns, [
    {name: 'Id', contract: {type: 'string', nullable: false}},
    {name: 'Wide_Amount__c', contract: {type: 'decimal', nullable: true, precision: 16, scale: 2}},
  ]);
  const expected = [
    {Id: 'a00000000000001', Wide_Amount__c: '12345678901234.56'},
    {Id: 'a00000000000002', Wide_Amount__c: null},
    {Id: 'a00000000000003', Wide_Amount__c: '-99999999999999.99'},
  ];
  assert.deepEqual(await result.all(), expected);
  const originalRef = execution.ref, queries = setup.queries().length;
  assert.ok(queries > 0);
  await close();
  const reopened = await setup.open();
  const restored = await reopened.client.attach(originalRef);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queries);
});

}

test('Salesforce Numbers reach the Named Result as their exact declared decimals',
  async t => {
    const setup = await installation(t, {numberFields: true});
    await setup.publish();
    const {client, close} = await setup.open();
    // A declared Number(16,2) is the same exact Decimal Contract domain.
    // Checking the explicit original view does not make a provider request.
    const before = setup.org.seen.length;
    const wide = JSON.parse(numberProgram.replaceAll('Amount__c', 'Wide_Amount__c'));
    wide.stages[0].inputs.remote.view = 'records';
    const checkedWide = await client.check(wide, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
    assert.equal(checkedWide.report.verdict, 'verified', JSON.stringify(checkedWide.report));
    assert.deepEqual(checkedWide.report.runnable, {verdict: 'yes', reasons: []});
    assert.equal(setup.org.seen.length, before);
    const execution = await client.startSource(numberProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'number-read'})});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const rows = await execution.result('records').all();
    // Independently expected from the org's replies `1.2345678E7`, null and
    // `-9999999999999.9`: the same values at scale 2, as decimal text.
    assert.deepEqual(rows.map(row => [row.Id, row.Amount__c]).sort(), [
      ['a00000000000001', '12345678.00'],
      ['a00000000000002', null],
      ['a00000000000003', '-9999999999999.90'],
    ]);
    await close();
  });

test('a Number beyond its declared scale fails the acquisition, typed',
  async t => {
    const stored = [
      {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
        Amount__c: numberText('12.34')},
      {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2',
        Amount__c: numberText('12.345')}];
    const setup = await installation(t, {numberFields: true,
      storedRecords: stored});
    await setup.publish();
    const {client, close} = await setup.open();
    const execution = await client.startSource(numberProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'number-violation'})});
    assert.equal((await execution.wait()).status, 'failed');
    await assert.rejects(execution.result('records').all());
    await close();
    const {adapter, common, openAccounted} = await installedAdapter(setup, numberProgram);
    try {
      const failure = await openAccounted(common).then(() => undefined,
        error => error);
      assert.equal(failure?.code, 'SalesforceValueViolation',
        String(failure?.code));
      assert.equal(failure.outcome, 'stopped');
      // Never rounded to 12.35 or 12.34; the value is not reported.
      assert.deepEqual(failure.cause!.violation, {expected_type: 'decimal',
        field: 'Amount__c', kind: 'scale', resource: 'Test_Record__c'});
    } finally {
      adapter.close();
    }
  });


test('installed Salesforce Read has only the neutral capture owner', async t => {
  for (const name of ['clientProgramSalesforceBroadAttempt',
    'clientProgramSalesforceAcquisitionStart', 'clientProgramSalesforceCapture',
    'clientProgramSalesforceIssueSourceEvidence']) {
    assert.equal(name in commonMoon, false, name);
  }
  const setup = await installation(t);
  await setup.publish();
  const {adapter, common, openAccounted} = await installedAdapter(setup, program);
  const first = await openAccounted(common);
  const second = await openAccounted(common);
  try {
    // The provider's original typed page is consumed inside Core. Observe the
    // two actual physical queries, not the unselected Host Values callback.
    assert.equal(setup.queries().length, 2);
    assert.equal(typeof await first.issueSourceEvidence({authorityScopeCid: cid('a'),
      effectiveDataPolicyCid: (first.checkedSource as CheckedSource).sourceDataPolicyCid}), 'string');
    assert.notEqual(first.capture.originalRowCapture!(), second.capture.originalRowCapture!());
    const foreign = commonMoon.clientProgramIdentifyRowCaptureSourceRelation(
      first.capture.source(), second.capture.originalRowCapture!());
    assert.equal(foreign.$tag, 0);
    first.close();
    assert.throws(() => first.capture.source());
    assert.ok(second.capture.source());
  } finally {
    first.close(); second.close(); adapter.close();
  }
});

test('typed provider pages reject missing bound fields and incompatible values before capture',
  async t => {
    for (const fault of ['field', 'contract']) {
      // The native provider owns its original typed page. Fault the actual
      // physical reply; the retired Host Values callback cannot replace it.
      const setup = await installation(t, {numberFields: true,
        queryResponse(body) {
          if (fault === 'field') {
            body.records[0].foreign = body.records[0].Id;
            delete body.records[0].Id;
          } else body.records[0].Amount__c = 'not-a-number';
          return body;
        }});
      await setup.publish();
      const {adapter, common, openAccounted} = await installedAdapter(setup, numberProgram);
      try {
        await assert.rejects(openAccounted(common), error => {
          assert.ok(error instanceof AcquisitionOpenError);
          assert.equal((error as HostError).outcome, 'stopped');
          return true;
        });
        assert.equal(setup.queries().length, 1);
      } finally { adapter.close(); }
    }
});

test('the neutral Salesforce capture spans the complete locator chain', async t => {
  const setup = await installation(t, {queryPageSize: 2});
  await setup.publish();
  const {client, close} = await setup.open();
  const execution = await client.startSource(program, {format: 'json', submissionRef: client.newSubmission({nonce: 'paged-read'})});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('records').all(), [
    {External_Key__c: 'key-1', Name: 'record-1'},
    {External_Key__c: 'key-3', Name: 'record-3'}]);
  assert.ok(setup.org.seen.some(item => item.path!.includes('/query/01gFIXTURE2')));
  await close();
});

test('missing and null required fields remain distinct typed read failures', async t => {
  for (const kind of ['missing', 'null']) {
    const setup = await installation(t, {queryResponse: body => {
      if (kind === 'missing') delete body.records[0].Id;
      else body.records[0].Id = null;
      return body;
    }});
    await setup.publish();
    const {adapter, common, openAccounted} = await installedAdapter(setup, program);
    try {
      await assert.rejects(openAccounted(common), error => {
        assert.equal((error as HostError).code, 'SalesforceValueViolation');
        assert.equal((error as HostError).outcome, 'stopped');
        assert.equal((error as HostError).cause!.violation!.kind, kind);
        assert.equal((error as HostError).cause!.violation!.field, 'Id');
        return true;
      });
    } finally { adapter.close(); }
  }
});

test('a refused later page cancels the already-admitted rows without replay', async t => {
  const setup = await installation(t, {queryPageSize: 2,
    queryResponse: body => {
      if (body.done) delete body.records[0].Id;
      return body;
    }});
  await setup.publish();
  const {client, close} = await setup.open();
  const submissionRef = client.newSubmission({nonce: 'bad-later-page'});
  const execution = await client.startSource(program, {format: 'json', submissionRef});
  assert.equal((await execution.wait()).status, 'failed');
  await assert.rejects(execution.result('records').all());
  const reads = setup.org.seen.length;
  const found = await client.lookupSubmission(submissionRef);
  assert.equal(found.kind, 'ready');
  assert.deepEqual(found.admission.ref, execution.ref);
  assert.equal((await execution.wait()).status, 'failed');
  assert.equal(setup.org.seen.length, reads);
  assert.equal(setup.queries().length, 2);
  assert.ok(setup.org.seen.some(item => item.path!.includes('/query/01gFIXTURE2')));
  await close();
});

test('Salesforce preparation owns its occurrence across caller mutation', async t => {
  const preparingOccurrence = {stage: 0, input: 0, task: 0};
  const openingOccurrence = {stage: 0, input: 0, task: 0};
  const setup = await installation(t, {queryResponse(body) {
      // Caller-owned options can change while the physical read is awaited.
      Object.assign(openingOccurrence, {stage: 1, task: 1});
      return body;
  }});
  await setup.publish();
  const {adapter, common, openAccounted} = await installedAdapter(setup, program);
  let capture;
  try {
    let decisions = 0;
    const access = {...adapter.sourceAccess, authorization: {
      async authorize(...args: Parameters<SourceAuthorize>) {
        const decision = await (adapter.sourceAccess.authorization!.authorize as SourceAuthorize)(...args);
        if (++decisions === 1) Object.assign(preparingOccurrence, {stage: 1, task: 1});
        return decision;
      }}};
    const preparedSource = await adapter.prepare({...common,
      sourceAccess: access, occurrence: preparingOccurrence});
    capture = await openAccounted({...common, preparedSource,
      sourceAccess: access, occurrence: openingOccurrence});
    assert.equal(preparingOccurrence.task, 1);
    assert.equal(openingOccurrence.task, 1);
    assert.deepEqual(capture.occurrence, {stage: 0, input: 0, task: 0});
    assert.equal(Object.isFrozen(capture.occurrence), true);
    assert.notEqual(capture.capture.source(), undefined);
    assert.equal(setup.queries().length, 1);
  } finally {
    capture?.close();
    adapter.close();
  }
});

test('acquisition-only Named Result keeps the same Salesforce scan and authored residual', async t => {
  const setup = await installation(t);
  await setup.publish();
  const observations: Observation[] = [];
  const authorization = checkpointAuthorization({
    observe(name: string, detail: ObservationDetails) { observations.push({name, detail}); },
  });
  const {client, close} = await setup.open({authorization});
  t.after(close);
  const providerBefore = setup.org.seen.length;
  const queriesBefore = setup.queries().length;
  // The declared bounded snapshot request remains unchanged. Only the later
  // Compute stage is removed; the original Name filter and three fields must
  // now run in the selected whole-input Plan before this same root Result.
  const input = JSON.parse(program);
  input.id = 'issue324-acquisition-result';
  input.stages = [input.stages[0]];
  input.results.records.from.stage = 'acquire';
  const submissionRef = client.newSubmission({nonce: 'issue324-acquisition-result'});
  const execution = await client.startSource(JSON.stringify(input), {format: 'json', submissionRef});
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify({status: state.status,
    nextAction: state.next_action?.kind, code: state.terminal_error?.code}));
  assert.deepEqual((await execution.result('records').all()).sort((a, b) => (a.Id as string).localeCompare(b.Id as string)), [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1'},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3'},
  ]);
  assert.equal(setup.queries().length - queriesBefore, 1);
  const providerRequests = setup.org.seen.slice(providerBefore).map(value =>
    decodeURIComponent(value.path!).split('?')[0]);
  assert.deepEqual(providerRequests, [
    '/services/data/v62.0/sobjects/Test_Record__c/describe',
    '/services/data/v62.0/sobjects/Test_Record__c/describe',
    '/services/data/v62.0/query',
  ]);
  for (const name of ['physical_start_reserved', 'acquisition_started', 'acquisition_completed', 'computed']) {
    assert.equal(observations.filter(value => value.name === name).length, 1, name);
  }
  assert.equal(observations.filter(value => value.name === 'dispatch_failed').length, 0);
  const requests = await openCombinedSourceJournal(setup.root);
  try {
    const runs = requests.prepare(`SELECT CAST(body AS TEXT) AS wire
      FROM actql_records WHERE namespace = 'client_runs'`).all();
    assert.equal(runs.length, 1);
    const run = JSON.parse(String(runs[0].wire));
    assert.equal(JSON.parse(run.run_definition).run_definition_cid, execution.ref.runDefinitionCid);
    assert.equal(run.dispatch_reserved, true);
    assert.equal(run.physical_start_claimed, true);
  } finally {requests.close();}
  await close();
});


test('shared Salesforce Source preserves original read and credential preimages and grant order', async t => {
  const subjects: string[] = [];
  let nonce: string | undefined, preparedSource: PreparedSource, queryObserved = false;
  const originalCid = (body: unknown) => `sha256:${createHash('sha256')
    .update(JSON.stringify(body)).digest('hex')}`;
  const setup = await installation(t, {queryResponse(body) {
      // The committed credential grant and use must exist before the actual
      // provider response. Observe this physical boundary without replacing
      // the original Common/Account runtime or its RowRun constructors.
      const journal = new DatabaseSync(join(setup.siteDocument.journalRoot,
        'credential-journal.sqlite3'), {readOnly: true});
      try {
        const uses = journal.prepare('SELECT use_id FROM credential_uses').all()
          .map(row => row.use_id as string).filter(use => use.endsWith('-query-0'));
        assert.equal(uses.length, 1);
        nonce = uses[0]!.slice(0, -'-query-0'.length);
        const runInvocationCid = originalCid({version: 'actql-salesforce-acquisition/0.1',
          requirementCid: (preparedSource.checkedSource as CheckedSource).requirementCid, nonce});
        const dispatchRequestCid = originalCid({
          version: 'actql-salesforce-acquisition-dispatch/0.1', runInvocationCid});
        const grants = journal.prepare('SELECT grant_json FROM credential_grants').all()
          .map(row => JSON.parse(row.grant_json as string))
          .filter(grant => grant.operation === 'salesforce:query:read');
        assert.equal(grants.length, 1, 'original query grant precedes the provider reply');
        assert.equal(grants[0].run_invocation_cid, runInvocationCid);
        assert.equal(grants[0].dispatch_request_cid, dispatchRequestCid);
        assert.equal(grants[0].task_attempt, 1);
        assert.equal(grants[0].max_uses, 10);
      } finally { journal.close(); }
      queryObserved = true;
      return body;
  }});
  await setup.publish();
  const {adapter, common} = await installedAdapter(setup, program);
  const access = {...adapter.sourceAccess, authorization: {
    async authorize(...args: Parameters<SourceAuthorize>) {
      subjects.push(args[2]!.subjectCid!);
      return (adapter.sourceAccess.authorization!.authorize as SourceAuthorize)(...args);
    }}};
  let capture;
  try {
    assert.equal(adapter.realizationKey, 'salesforce-acquired');
    preparedSource = await adapter.prepare({...common, sourceAccess: access});
    const expectedSubject = originalCid({version: 'actql-salesforce-acquisition-read/0.1',
      requirementCid: (preparedSource.checkedSource as CheckedSource).requirementCid,
      physicalBinding: preparedSource.physicalBinding});
    const capacity = adapter!.ledgerCapacity(preparedSource);
    const ledger = commonMoon.clientProgramPrepareMultiCapturedLocalInstalledLedger(
      common.preparedProgram, [capacity.capacity], [capacity.transferBytes], [capacity.executionBytes],
      common.registry, common.values, common.fragment, common.ordered);
    assert.notEqual(ledger, undefined, 'the same prepared acquisition has an actual accounted capture');
    capture = await adapter.open({...common, sourceAccess: access, preparedSource, ledger});
    assert.equal(queryObserved, true);
    assert(subjects.length >= 3, 'prepare, initial current and final capture current remain');
    assert(subjects.every(subject => subject === expectedSubject));
    assert.equal(setup.queries().length, 1);
    assert.notEqual(capture.capture.source(), undefined);
    const journal = new DatabaseSync(join(setup.siteDocument.journalRoot,
      'credential-journal.sqlite3'), {readOnly: true});
    try {
      const uses = journal.prepare('SELECT use_id FROM credential_uses').all()
        .map(row => row.use_id as string).filter(use => use.startsWith(nonce + '-query-'));
      assert.deepEqual(uses, [nonce + '-query-0']);
    } finally { journal.close(); }
  } finally {
    capture?.close();
    adapter.close();
  }
});


test('Salesforce multi-select arrays reach the same Named Result after Host reopen without another query', async t => {
  const setup = await installation(t, {multiPicklistFields: true, storedRecords: [
    // Arrival order is deliberately different from the authored Id order.
    {Id: 'a00000000000004', Name: 'record-4', External_Key__c: 'key-4', Choices__c: ';a;;'},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Choices__c: ''},
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1', Choices__c: 'red;東京;red'},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3', Choices__c: null},
  ]});
  await setup.publish();
  const {client, close} = await setup.open();
  const document = JSON.parse(numberProgram.replaceAll('Amount__c', 'Choices__c'));
  document.id = 'salesforce-multi-select';
  document.stages[0].inputs.remote.view = 'records';
  const before = setup.org.seen.length;
  // The declaration does not claim an Id key. Array values cannot supply the
  // projected-fields fallback order; prove uniqueness on the actual rows first.
  const unordered = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(unordered.report.verdict, 'invalid');
  assert(unordered.report.reasons.some(reason => reason.code === 'program_invalid' &&
    (reason.location as Extract<typeof reason.location, {kind: 'structured'}> | undefined)?.pointer === '/stages/0/results/r'));
  assert.equal(setup.org.seen.length, before);
  document.stages[0].steps.push(
    {from: 'captured', assert_rows: {unique_by: ['Id']}, as: 'unique_records'},
    {from: 'unique_records', sort: [{Id: 'asc'}], as: 'ordered_records'});
  document.stages[0].results.r.from = 'ordered_records';
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  assert.equal(setup.org.seen.length, before);
  const execution = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'multi-select-original'})});
  const state = await execution.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.deepEqual((await execution.result('records').describe()).columns, [
    {name: 'Id', contract: {type: 'string', nullable: false}},
    {name: 'Choices__c', contract: {type: 'array', nullable: true,
      items: {type: 'string', nullable: false}}},
  ]);
  const expected = [
    {Id: 'a00000000000001', Choices__c: ['red', '東京', 'red']},
    {Id: 'a00000000000002', Choices__c: []},
    {Id: 'a00000000000003', Choices__c: null},
    {Id: 'a00000000000004', Choices__c: ['', 'a', '', '']},
  ];
  assert.deepEqual(await execution.result('records').all(), expected);
  const original = execution.ref, queryCount = setup.queries().length;
  assert.ok(queryCount > 0);
  await close();
  const reopened = await setup.open();
  const restored = await reopened.client.attach(original);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queryCount);
});


function geolocationProgram() {
  const document = JSON.parse(numberProgram.replaceAll('Amount__c', 'Location__c'));
  document.id = 'salesforce-geolocation';
  document.stages[0].inputs.remote.view = 'records';
  document.stages[0].steps.push(
    {from: 'captured', assert_rows: {unique_by: ['Id']}, as: 'unique_records'},
    {from: 'unique_records', sort: [{Id: 'asc'}], as: 'ordered_records'});
  document.stages[0].results.r.from = 'ordered_records';
  return document;
}

test('Salesforce compound geolocation reaches its exact Named Result and same Run Host reopen', async t => {
  const setup = await installation(t, {geolocationFields: true, storedRecords: [
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3',
      Location__c: {latitude: null, longitude: null},
      Location__Latitude__s: null, Location__Longitude__s: null},
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Location__c: {latitude: numberText('37.123456789012345'),
        longitude: numberText('-122.123456789012345')},
      Location__Latitude__s: numberText('37.123456789012345'),
      Location__Longitude__s: numberText('-122.123456789012345')},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2',
      Location__c: null, Location__Latitude__s: null, Location__Longitude__s: null},
  ]});
  await setup.publish();
  const {client, close} = await setup.open();
  const document = geolocationProgram();
  const before = setup.org.seen.length;
  const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
  assert.equal(setup.org.seen.length, before);
  const execution = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'geolocation-original'})});
  const state = await execution.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.deepEqual((await execution.result('records').describe()).columns, [
    {name: 'Id', contract: {type: 'string', nullable: false}},
    {name: 'Location__c', contract: {type: 'object', nullable: true,
      additional_properties: false, fields: {
      latitude: {type: 'decimal', precision: 18, scale: 15, nullable: true},
      longitude: {type: 'decimal', precision: 18, scale: 15, nullable: true}}}},
  ]);
  const expected = [
    {Id: 'a00000000000001', Location__c: {latitude: '37.123456789012345',
      longitude: '-122.123456789012345'}},
    {Id: 'a00000000000002', Location__c: null},
    {Id: 'a00000000000003', Location__c: {latitude: null, longitude: null}},
  ];
  assert.deepEqual(await execution.result('records').all(), expected);
  const original = execution.ref, queryCount = setup.queries().length;
  assert.ok(queryCount > 0);
  await close();
  const reopened = await setup.open();
  const restored = await reopened.client.attach(original);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queryCount);
});


test('a compound geolocation beyond original component scale fails typed without a Result', async t => {
  const setup = await installation(t, {geolocationFields: true, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Location__c: {latitude: numberText('37.1000000000000001'),
        longitude: numberText('-122.25')},
      Location__Latitude__s: numberText('37.1000000000000001'),
      Location__Longitude__s: numberText('-122.25')},
  ]});
  await setup.publish();
  const {client, close} = await setup.open();
  const program = JSON.stringify(geolocationProgram());
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'geolocation-value-refusal'})});
  assert.equal((await execution.wait({signal: AbortSignal.timeout(20_000)})).status, 'failed');
  await assert.rejects(execution.result('records').all());
  await close();
  const {adapter, common, openAccounted} = await installedAdapter(setup, program);
  try {
    const failure = await openAccounted(common).then(() => undefined, error => error);
    assert.equal(failure?.code, 'SalesforceValueViolation', String(failure?.code));
    assert.equal(failure.outcome, 'stopped');
    assert.deepEqual(failure.cause!.violation, {expected_type: 'object',
      field: 'Location__c', kind: 'scale', resource: 'Test_Record__c'});
  } finally {
    adapter.close();
  }
});


for (const variant of ['standard', 'standard-codes', 'custom']) {
  test(`Salesforce ${variant} Address reaches its original typed Result and same Run Host reopen`, async t => {
    const custom = variant === 'custom', codes = variant !== 'standard';
    const parent = custom ? 'Address__c' : 'BillingAddress';
    const address = {city: '東京',
      ...(!custom ? {country: 'Japan integration'} : {}),
      ...(codes ? {countryCode: 'JP'} : {}),
      geocodeAccuracy: 'Address', latitude: numberText('35.123456789012345'),
      longitude: numberText('139.123456789012345'), postalCode: '001-0001',
      ...(!custom ? {state: 'Tokyo integration'} : {}),
      ...(codes ? {stateCode: '13'} : {}), street: 'line 1\ne\u0301 東京'};
    const setup = await installation(t, {addressFields: true, addressCodes: codes,
      addressCustom: custom, storedRecords: [
        {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', [parent]: null},
        {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1', [parent]: address},
      ]});
    await setup.publish();
    const {client, close} = await setup.open();
    const document = JSON.parse(numberProgram.replaceAll('Amount__c', parent));
    document.id = `salesforce-address-${variant}`;
    document.stages[0].inputs.remote.view = 'records';
    document.stages[0].steps.push(
      {from: 'captured', assert_rows: {unique_by: ['Id']}, as: 'unique_records'},
      {from: 'unique_records', sort: [{Id: 'asc'}], as: 'ordered_records'});
    document.stages[0].results.r.from = 'ordered_records';
    const before = setup.org.seen.length;
    const checked = await client.check(document, {kind: 'program', scope: 'bound_input'}) as CompletedCheck;
    assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
    assert.deepEqual(checked.report.runnable, {verdict: 'yes', reasons: []});
    assert.equal(setup.org.seen.length, before);
    const execution = await client.startSource(JSON.stringify(document), {format: 'json',
      submissionRef: client.newSubmission({nonce: `address-${variant}-original`})});
    const state = await execution.wait({signal: AbortSignal.timeout(20_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const fields = Object.fromEntries(Object.keys(address).map(name => [name,
      ['latitude', 'longitude'].includes(name)
        ? {type: 'decimal', precision: 18, scale: 15, nullable: true}
        : {type: 'string', nullable: true}]));
    assert.deepEqual((await execution.result('records').describe()).columns, [
      {name: 'Id', contract: {type: 'string', nullable: false}},
      {name: parent, contract: {type: 'object', nullable: true, additional_properties: false, fields}},
    ]);
    const expected = [{Id: 'a00000000000001', [parent]: {...address,
      latitude: '35.123456789012345', longitude: '139.123456789012345'}},
    {Id: 'a00000000000002', [parent]: null}];
    assert.deepEqual(await execution.result('records').all(), expected);
    const original = execution.ref, queryCount = setup.queries().length;
    assert.ok(queryCount > 0);
    await close();
    const reopened = await setup.open();
    assert.deepEqual(await (await reopened.client.attach(original)).result('records').all(), expected);
    assert.equal(setup.queries().length, queryCount);
  });
}

test('an Address beyond its original component scale fails typed without a Result', async t => {
  const setup = await installation(t, {addressFields: true, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      BillingAddress: {city: '東京', country: 'Japan integration',
        geocodeAccuracy: null, latitude: numberText('35.0000000000000001'),
        longitude: numberText('139.1'), postalCode: '001', state: null, street: ''}},
  ]});
  await setup.publish();
  const {client, close} = await setup.open();
  const document = JSON.parse(numberProgram.replaceAll('Amount__c', 'BillingAddress'));
  document.stages[0].inputs.remote.view = 'records';
  document.stages[0].steps.push(
    {from: 'captured', assert_rows: {unique_by: ['Id']}, as: 'unique_records'},
    {from: 'unique_records', sort: [{Id: 'asc'}], as: 'ordered_records'});
  document.stages[0].results.r.from = 'ordered_records';
  const program = JSON.stringify(document);
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'address-value-refusal'})});
  assert.equal((await execution.wait({signal: AbortSignal.timeout(20_000)})).status, 'failed');
  await assert.rejects(execution.result('records').all());
  await close();
  const {adapter, common, openAccounted} = await installedAdapter(setup, program);
  try {
    const failure = await openAccounted(common).then(() => undefined, error => error);
    assert.equal(failure?.code, 'SalesforceValueViolation', String(failure?.code));
    assert.equal(failure.outcome, 'stopped');
    assert.deepEqual(failure.cause!.violation, {expected_type: 'object',
      field: 'BillingAddress', kind: 'scale', resource: 'Test_Record__c'});
  } finally {
    adapter.close();
  }
});
