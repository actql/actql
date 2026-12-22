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
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import test, {after, type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import * as generatedCommon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from
  '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {connect, getSubmissionOutcome, type RunReference, type SubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import {connect as connectLocal} from '@actql/node';
import {getSubmissionOutcome as getAdoptedSubmissionOutcome} from '@actql/sdk';
import type {LocalRunObserver} from '@actql/local-node';
import {publishInstalledEffect} from '../../../host-node/installed-effect.mjs';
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
import {adoptHttpsSiteForTest, withHttpsSiteSourceFixture, withHttpsSiteSourceInventoryFixture} from
  '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {numberProgram, openAdoptedSalesforceHttps, salesforceLocalPackage, salesforceSourceRealization} from
  './adopted-salesforce-source.fixture.mjs';

const sqliteRecorderUrl = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {registerSqliteOpenRecorder, sqliteOpens} = await import(sqliteRecorderUrl.href);

// Load the remaining legacy Host cases independently of the adopted Source cohort.
const loadLegacyOpener = () => import('../../../host-node/embedded-local.mjs')
  .then(module => module.openInstalledRemoteHttpHost);
async function openLegacyHost(options: Parameters<Awaited<ReturnType<typeof loadLegacyOpener>>>[0]) {
  const open = await loadLegacyOpener();
  return open(options);
}
type SourceTransport = 'local' | 'https';
function testAdoptedSource(name: string, execute: (t: TestContext, transport: SourceTransport) => Promise<void>) {
  for (const transport of ['local', 'https'] as const) {
    test(`adopted Salesforce Source (${transport}): ${name}`, t => execute(t, transport));
  }
}

type Client = Awaited<ReturnType<typeof connect>>;
type CompletedCheck = Extract<Awaited<ReturnType<Client['check']>>, {outcome: 'completed'}>;
type NotAccepted = Extract<SubmissionOutcome, {kind: 'not_accepted'}>;
type PreparationFailed = Extract<SubmissionOutcome, {kind: 'preparation_failed'}>;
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
  'queryFailureOnRequest' | 'storedRecords' | 'recordsByResource' | 'queryPageSize' | 'queryResponse' | 'onQuery' |
  'temporalFields' | 'numberFields' | 'numberNativeType' | 'integerFilters' | 'multiPicklistFields' | 'geolocationFields' |
  'addressFields' | 'addressCodes' | 'addressCustom'> &
  {readable?: string[]; adoptedReadable?: string[]; adoptedCancellation?: boolean;
    adoptedResults?: string[]; adoptedResultBytes?: number; sourceResources?: string[];
    retainedRelationOutput?: boolean; secondInstallation?: boolean};
type OpenOptions = Pick<Parameters<typeof openLegacyHost>[0], 'authenticate' | 'authorization'>;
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

async function installation(t: TestContext, {readable = ['Test_Record__c'], adoptedReadable = readable,
  adoptedResults = ['records'], adoptedResultBytes, adoptedCancellation = false,
  sourceResources = ['Test_Record__c'], extraObjects = [], writableObjects = [],
  queryFailureStatus, queryFailureOnRequest, storedRecords, recordsByResource,
  queryPageSize, queryResponse, onQuery, temporalFields = false,
  numberFields = false, numberNativeType = 'double', integerFilters, multiPicklistFields = false,
  geolocationFields = false, addressFields = false, addressCodes = false, addressCustom = false,
  retainedRelationOutput = false,
  secondInstallation = false}: InstallationOptions = {}) {
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon, runInvocationCid: cid('1'), dispatchRequestCid: cid('2'),
    queryFailureStatus, queryFailureOnRequest, storedRecords,
    recordsByResource, queryPageSize, queryResponse, onQuery, extraObjects,
    writableObjects,
    temporalFields,
    numberFields, numberNativeType, integerFilters, multiPicklistFields, geolocationFields,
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
  const secondSitePath = join(root, 'salesforce-site-other.json');
  if (secondInstallation) {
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
    const host = await openLegacyHost({directory: hostRoot,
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
  const connection = `salesforce:${org.orgId}`;
  let adoption: Promise<{directory: string; account: Buffer}> | undefined;
  const adoptInstalledSource = async (site = siteDocument) => {
    const directory = join(root, 'adopted');
    const fixture = {profilePath, packageDirectory: fileURLToPath(salesforceLocalPackage),
      principalId: owner, resolveSecret: secret};
    const environment = secondInstallation
      ? await withHttpsSiteSourceInventoryFixture(fixture, [secondProfilePath], source => source.environmentWire)
      : await withHttpsSiteSourceFixture(fixture, source => source.environmentWire);
    const additionalSources = secondInstallation ? [{
      profile: JSON.parse(await readFile(secondProfilePath, 'utf8')),
      site: JSON.parse(await readFile(secondSitePath, 'utf8')),
      siteFile: basename(secondSitePath), sourceConnection: connection, resources: ['Other_Record__c'],
    }] : [];
    const account = await adoptHttpsSiteForTest({directory,
      profile: JSON.parse(await readFile(profilePath, 'utf8')), site, environment,
      realization: salesforceSourceRealization, sourceConnection: connection, resources: adoptedReadable,
      results: adoptedResults, resultBytes: adoptedResultBytes, cancellation: adoptedCancellation,
      siteFile: basename(sitePath), principal: owner,
      additionalSources, sourceInOperatorConfig: secondInstallation});
    return {directory, account};
  };
  const adopt = (site?: typeof siteDocument) => adoption ??= adoptInstalledSource(site);
  const openAdopted = async (transport: SourceTransport, observe?: LocalRunObserver,
    resolveSourceSecret: () => Promise<string> = secret) => {
    const {directory, account} = await adopt();
    if (transport === 'local') {
      const client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory, resolveSourceSecret,
          ...(observe === undefined ? {} : {authorization: {observe}})}});
      const close = () => client.close();
      closers.push(close);
      return {client, close};
    }
    const installed = await openAdoptedSalesforceHttps({directory, resolveSourceSecret,
      authenticate: header => header === 'Bearer owner-token' ? owner : undefined,
      authorization: {principal: owner, connection: 'cli', realization: salesforceSourceRealization,
        currentAccount: principal => principal === owner ? account : undefined,
        ...(observe === undefined ? {} : {observe})}},
    {key: tlsKey, cert: tlsCertificate});
    closers.push(installed.close);
    const client = await installed.client('owner-token');
    const closeClient = () => client.close();
    closers.push(closeClient);
    const close = async () => {
      await closeClient();
      await installed.close();
    };
    return {client, close};
  };
  return {org, root, profile, profilePath, sitePath, siteDocument, publish,
    open, queries, retainCleanup: (close: () => unknown) => closers.push(close),
    connection, adopt, openAdopted};
}

testAdoptedSource('a missing Salesforce publication refuses Host startup without provider I/O',
  async (t, transport) => {
    const setup = await installation(t);
    await setup.publish();
    await setup.adopt();
    await rm(setup.profile.publicationPath);
    const start = setup.org.seen.length;
    await assert.rejects(setup.openAdopted(transport), error => {
      assert.equal((error as HostError).code,'InstalledHostInitializationFailed');
      assert.equal((error as HostError).primaryFailure?.code,'SalesforcePublicationMissing');
      assert.strictEqual((error as HostError).cause,(error as HostError).primaryFailure,'The same missing publication remains primary');
      assert.equal((error as HostError).cleanupHandle!.status().pending,false);
      return true;
    });
    assert.equal(setup.org.seen.length, start);
  });

testAdoptedSource('public Client reads a published Salesforce source to a Named Result',
  async (t, transport) => {
    const setup = await installation(t);
    const declaration = await setup.publish();
    assert.deepEqual(JSON.parse(declaration.declared.catalog).source_views[0].pushdown.operations,
      ['projection']);
    const published = setup.org.seen.length;
    const {client} = await setup.openAdopted(transport);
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

testAdoptedSource('public Salesforce integer filters send only proven comparisons and keep scalar failures local', async (t, transport) => {
  const setup = await installation(t, {
    integerFilters: {Score__c: true, Gate__c: false},
    storedRecords: [
      {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1', Score__c: 1, Gate__c: 0},
      {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Score__c: 4, Gate__c: 2},
      {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3', Score__c: 8, Gate__c: 5},
    ],
  });
  const declaration = await setup.publish();
  assert.deepEqual(JSON.parse(declaration.declared.catalog).source_views[0].pushdown.operations,
    ['filter', 'projection']);
  const {client} = await setup.openAdopted(transport);
  const selectedRows = [{External_Key__c: 'key-2', Name: 'record-2'}];
  const cases = [
    {filter: 'Score__c >= 4 AND Score__c < 8', clause: ' WHERE Score__c >= 4 AND Score__c < 8',
      rows: selectedRows},
    {filter: 'Score__c >= 4 AND Gate__c < 5', clause: ' WHERE Score__c >= 4',
      rows: selectedRows},
    {filter: 'Score__c >= 4 AND 1 / Gate__c > 0', clause: '', rows: undefined},
  ];
  for (const [index, {filter, clause, rows}] of cases.entries()) {
    const document = JSON.parse(program);
    document.stages[0].steps[0].filter = filter;
    const before = setup.queries().length;
    const run = await client.startSource(JSON.stringify(document), {format: 'json',
      submissionRef: client.newSubmission({nonce: `salesforce-integer-${index}`})});
    const outcome = await run.wait();
    assert.equal(outcome.status, rows === undefined ? 'failed' : 'succeeded', JSON.stringify(outcome));
    const [request] = setup.queries().slice(before);
    assert.equal(setup.queries().length, before + 1);
    const sent = new URL(request!.path!, setup.org.origin).searchParams.get('q');
    assert.equal(sent?.slice(sent.indexOf(' FROM ')), ` FROM Test_Record__c${clause}`);
    if (rows !== undefined) {
      assert.deepEqual(await run.result('records').all(), rows);
    }
  }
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

testAdoptedSource('non-first Salesforce source view retains two public consumer Results',
  async (t, transport) => {
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], adoptedResults: ['audit', 'records'],
    });
    await setup.publish();
    const {directory} = await setup.adopt();
    const cleanups: Parameters<LocalRunObserver>[1][] = [];
    const {client, close} = await setup.openAdopted(transport, (name, detail) => {
      if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    });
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
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const expected = {
      audit: [{Name: 'record-1'}, {Name: 'record-3'}],
      records: [
        {External_Key__c: 'key-1', Name: 'record-1'},
        {External_Key__c: 'key-3', Name: 'record-3'},
      ],
    };
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(await execution.result(name).all(), rows);
    }
    assert.equal(setup.queries().length, 1);
    assert.match(decodeURIComponent(setup.queries()[0]!.path!),
      / FROM Other_Record__c(?:&|$)/u);
    const requests = setup.org.seen.length;
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.org.seen.length, requests);
    await close();
    const retained = await readRetainedSalesforceResults(directory, execution.ref,
      Object.keys(expected));
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(retained.get(name), Buffer.from(JSON.stringify(rows)));
    }
    await assertNoSnapshotFiles(t, directory);
    assert.equal(cleanups.length, 1);
    const [cleaned] = cleanups;
    assert.deepEqual(cleaned!.ref, execution.ref);
    assert.ok(cleaned!.resourceUsage);
    for (const key of ['reservedTransferBytes', 'heldBytes', 'reservedRetentionBytes',
      'reservedExecutionBytes', 'uncertainTransferBytes']) {
      assert.equal(cleaned!.resourceUsage[key], '0', key);
    }
    const reopened = await setup.openAdopted(transport === 'https' ? 'local' : 'https');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(await attached.result(name).all(), rows);
    }
    assert.equal(setup.org.seen.length, requests);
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

const twoViewResultNames = ['consumed_a', 'consumed_b', 'joined'];

async function readRetainedSalesforceResults(directory: string, ref: RunReference,
  expectedNames: readonly string[]) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const results = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory);
  const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    // Project the same committed-result-record-v1 entries used for Result reads.
    const records = db.prepare(`SELECT json_extract(CAST(body AS TEXT), '$[2]') AS name,
        json_extract(CAST(body AS TEXT), '$[12]') AS generation,
        json_extract(CAST(body AS TEXT), '$[15]') AS digest,
        json_extract(CAST(body AS TEXT), '$[20]') AS extent
      FROM actql_records WHERE namespace = 'committed_result'
        AND json_extract(CAST(body AS TEXT), '$[1][0]') = ?
        AND json_extract(CAST(body AS TEXT), '$[1][1]') = ?
        AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?
      ORDER BY name`).all(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid);
    assert.deepEqual(records.map(record => record.name), expectedNames);
    const payloads = new Map<string, Buffer>();
    for (const record of records) {
      assert.ok(typeof record.generation === 'string');
      assert.match(record.generation, /^sha256:[0-9a-f]{64}$/u);
      const bytes = await readFile(join(results, 'payload-' + record.generation.slice(7)));
      assert.equal(bytes.byteLength, record.extent);
      assert.equal(createHash('sha256').update(bytes).digest('hex'), record.digest);
      assert.ok(typeof record.name === 'string');
      payloads.set(record.name, bytes);
    }
    return payloads;
  } finally {db.close();}
}

testAdoptedSource('two Salesforce views retain a joined public Result', async (t, transport) => {
  const setup = await installation(t, {
    readable: ['Test_Record__c', 'Other_Record__c'],
    sourceResources: ['Other_Record__c', 'Test_Record__c'],
    writableObjects: ['Other_Record__c'], adoptedResults: twoViewResultNames,
    recordsByResource: {Other_Record__c: otherViewRecords},
  });
  await setup.publish();
  const {directory} = await setup.adopt();
  const cleanups: Parameters<LocalRunObserver>[1][] = [];
  const {client, close} = await setup.openAdopted(transport, (name, detail) => {
    if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
  });
  const document = twoViewJoinProgram();
  const submissionRef = client.newSubmission({nonce: 'salesforce-two-view-join'});
  const execution = await client.startSource(JSON.stringify(document),
    {format: 'json', submissionRef});
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const joined = [
    {key: 'key-1', left_name: 'record-1', right_name: 'other-1'},
    {key: 'key-3', left_name: 'record-3', right_name: 'other-3'},
  ];
  assert.deepEqual(await execution.result('joined').all(), joined);
  assert.deepEqual(await execution.result('consumed_a').all(), [
    {key: 'key-1', left_name: 'record-1'},
    {key: 'key-3', left_name: 'record-3'},
  ]);
  assert.deepEqual(await execution.result('consumed_b').all(), [
    {key: 'key-1', right_name: 'other-1'},
    {key: 'key-3', right_name: 'other-3'},
  ]);
  assert.deepEqual(setup.queries().map(request => new URL(request.path!, setup.org.origin).searchParams.get('q')), [
    'SELECT Id,Name,External_Key__c FROM Test_Record__c',
    'SELECT Id,Name,External_Key__c FROM Other_Record__c',
  ]);
  const requests = setup.org.seen.length;
  const resent = await client.startSource(JSON.stringify(document),
    {format: 'json', submissionRef});
  assert.deepEqual(resent.ref, execution.ref);
  assert.equal(setup.org.seen.length, requests);
  await close();
  // "cooperative Source waits return both captures to their checked JOIN slots"
  // checks both inputs on the common owner before the JOIN and after return.
  assert.equal(cleanups.length, 1);
  assert.deepEqual(cleanups[0]!.ref, execution.ref);
  const usage = cleanups[0]!.resourceUsage;
  assert.ok(usage);
  assert.ok(BigInt(usage.transferredBytes) > 0n);
  for (const key of ['holdings', 'reservedTransferBytes', 'heldBytes',
    'reservedRetentionBytes', 'reservedExecutionBytes',
    'uncertainTransferBytes']) assert.equal(usage[key], '0', key);
  await readRetainedSalesforceResults(directory, execution.ref, twoViewResultNames);
  const reopened = await setup.openAdopted(transport === 'https' ? 'local' : 'https');
  const attached = await reopened.client.attach(execution.ref);
  assert.deepEqual(attached.ref, execution.ref);
  assert.deepEqual(await attached.result('joined').all(), joined);
  assert.equal(setup.org.seen.length, requests);
});

for (const secondInstallation of [true, false]) {
  testAdoptedSource(secondInstallation ? 'two installed Salesforce sources retain exact Join input ports'
    : 'one Salesforce view can fill two distinct acquisition slots', async (t, transport) => {
    const setup = await installation(t, {
      secondInstallation,
      ...(secondInstallation ? {readable: ['Test_Record__c', 'Other_Record__c'],
        writableObjects: ['Other_Record__c'], recordsByResource: {Other_Record__c: otherViewRecords}} : {}),
      adoptedResults: twoViewResultNames,
    });
    await setup.publish();
    const {directory} = await setup.adopt();
    const cleanups: Parameters<LocalRunObserver>[1][] = [];
    const {client, close} = await setup.openAdopted(transport, (name, detail) => {
      if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    });
    const document = twoViewJoinProgram();
    document.id = secondInstallation ? 'salesforce-two-installations-join' : 'salesforce-repeat-view-join';
    if (secondInstallation) document.stages[1].inputs.remote!.connector = 'crm-other';
    else document.stages[1].inputs.remote!.resource = 'Test_Record__c';
    const source = JSON.stringify(document);
    const submissionRef = client.newSubmission({nonce: document.id});
    const execution = await client.startSource(source, {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const joined = secondInstallation ? [
      {key: 'key-1', left_name: 'record-1', right_name: 'other-1'},
      {key: 'key-3', left_name: 'record-3', right_name: 'other-3'},
    ] : [
      {key: 'key-1', left_name: 'record-1', right_name: 'record-1'},
      {key: 'key-2', left_name: 'record-2', right_name: 'record-2'},
      {key: 'key-3', left_name: 'record-3', right_name: 'record-3'},
    ];
    const expected = {
      joined,
      consumed_a: joined.map(({key, left_name}) => ({key, left_name})),
      consumed_b: joined.map(({key, right_name}) => ({key, right_name})),
    };
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(await execution.result(name).all(), rows, name);
    }
    const rightResource = secondInstallation ? 'Other_Record__c' : 'Test_Record__c';
    assert.deepEqual(setup.queries().map(request => new URL(request.path!, setup.org.origin).searchParams.get('q')), [
      'SELECT Id,Name,External_Key__c FROM Test_Record__c',
      `SELECT Id,Name,External_Key__c FROM ${rightResource}`,
    ]);
    const requests = setup.org.seen.length;
    const resent = await client.startSource(source, {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.org.seen.length, requests);
    await close();

    // The shared cooperative Source test checks both original JOIN slots.
    assert.equal(cleanups.length, 1);
    assert.deepEqual(cleanups[0]!.ref, execution.ref);
    assert.equal(cleanups[0]!.resourceUsage?.holdings, '0');
    await readRetainedSalesforceResults(directory, execution.ref, twoViewResultNames);
    const reopened = await setup.openAdopted(transport === 'https' ? 'local' : 'https');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(await attached.result(name).all(), rows, name);
    }
    assert.equal(setup.org.seen.length, requests);
  });
}

testAdoptedSource('two-view capture stays owned when cancellation precedes the second read',
  async (t, transport) => {
    let firstReplyCompleted = false;
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], adoptedResults: twoViewResultNames, adoptedCancellation: true,
      onQuery() { firstReplyCompleted = true; },
    });
    await setup.publish();
    const {directory} = await setup.adopt();
    const nextCredential = Promise.withResolvers<void>();
    const release = Promise.withResolvers<void>();
    const deadline = AbortSignal.timeout(12_000);
    const cleanups: Parameters<LocalRunObserver>[1][] = [];
    let entered = false;
    const {client, close} = await setup.openAdopted(transport, (name, detail) => {
      if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    }, async () => {
      // The first Query reply has been sent. Pause the next credential use before it sends.
      if (!entered && firstReplyCompleted && setup.queries().length === 1) {
        entered = true;
        nextCredential.resolve();
        await release.promise;
      }
      return secret();
    });
    const submissionRef = client.newSubmission({nonce: 'salesforce-two-view-cancel'});
    const document = JSON.stringify(twoViewJoinProgram());
    const pending = client.startSource(document, {format: 'json', submissionRef});
    const submitted = Promise.resolve(pending).then(run => ({run}), error => ({error}));
    const abort = () => nextCredential.reject(deadline.reason);
    deadline.addEventListener('abort', abort, {once: true});
    try {
      const early = await Promise.race([nextCredential.promise, submitted.then(outcome => {
        if ('error' in outcome) throw outcome.error;
        return outcome.run;
      })]);
      const execution = early ?? await (async () => {
        const saved = await client.lookupSubmission(submissionRef, {signal: deadline});
        assert.equal(saved.kind, 'ready', JSON.stringify(saved));
        return client.attach(saved.admission.ref, {signal: deadline});
      })();
      await nextCredential.promise;
      assert.deepEqual(setup.queries().map(item => new URL(item.path!, setup.org.origin).searchParams.get('q')),
        ['SELECT Id,Name,External_Key__c FROM Test_Record__c']);
      assert.equal(cleanups.length, 0);
      const stopped = await execution.cancel({signal: deadline});
      assert.equal(stopped.kind, 'accepted');
      release.resolve();
      const state = await execution.wait({signal: deadline});
      assert.equal(state.status, 'cancelled', JSON.stringify(state));
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      await assert.rejects(execution.result('joined').all());
      assert.equal(setup.queries().length, 1);
      const resent = await client.startSource(document, {format: 'json', submissionRef});
      assert.deepEqual(resent.ref, execution.ref);
      assert.equal((await resent.wait({signal: deadline})).status, 'cancelled');
      assert.equal(setup.queries().length, 1);
      await close();
      assert.equal(cleanups.length, 1);
      assert.deepEqual(cleanups[0]!.ref, execution.ref);
      assert.equal(cleanups[0]!.resourceUsage?.holdings, '0');
      await assertNoSnapshotFiles(t, directory);

      const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
      const attached = await reopened.client.attach(execution.ref);
      assert.deepEqual(attached.ref, execution.ref);
      const restored = await attached.status();
      assert.equal(restored.status, 'cancelled');
      assert.equal(restored.result_available, false);
      await assert.rejects(attached.result('joined').all());
      assert.equal(setup.queries().length, 1);
    } finally {
      deadline.removeEventListener('abort', abort);
      release.resolve();
      await submitted;
    }
  });

testAdoptedSource('second Salesforce view failure releases the first retained capture',
  async (t, transport) => {
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'],
      adoptedResults: twoViewResultNames,
      queryFailureStatus: 503, queryFailureOnRequest: 2,
    });
    await setup.publish();
    const {directory} = await setup.adopt();
    const cleanups: Parameters<LocalRunObserver>[1][] = [];
    const {client, close} = await setup.openAdopted(transport, (name, detail) => {
      if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    });
    const document = twoViewJoinProgram();
    const requestId = 'salesforce-second-view-fails';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(state.result_availability.joined.state, 'unavailable');
    await assert.rejects(execution.result('joined').all());
    assert.deepEqual(setup.queries().map(request => new URL(request.path!, setup.org.origin).searchParams.get('q')), [
      'SELECT Id,Name,External_Key__c FROM Test_Record__c',
      'SELECT Id,Name,External_Key__c FROM Other_Record__c',
    ]);
    const requests = setup.org.seen.length;
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.org.seen.length, requests);
    await close();

    // "a refused cooperative Source does not start its dependent JOIN"
    // checks the first slot and its release on the same shared Ledger.
    assert.equal(cleanups.length, 1);
    assert.deepEqual(cleanups[0]!.ref, execution.ref);
    const usage = cleanups[0]!.resourceUsage;
    assert.ok(usage);
    for (const key of ['reservedTransferBytes', 'heldBytes', 'reservedRetentionBytes',
      'reservedExecutionBytes', 'uncertainTransferBytes']) assert.equal(usage[key], '0', key);
    await assertNoSnapshotFiles(t, directory);
    const resultsRoot = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory);
    assert.deepEqual((await readdir(resultsRoot)).filter(name => name.startsWith('alloc-')), []);

    const reopened = await setup.openAdopted(transport === 'https' ? 'local' : 'https');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    assert.deepEqual(await attached.wait(), state);
    await assert.rejects(attached.result('joined').all());
    assert.equal(setup.org.seen.length, requests);
  });

testAdoptedSource('two-view failure after both captures publishes nothing or reacquires',
  async (t, transport) => {
    const setup = await installation(t, {
      readable: ['Test_Record__c', 'Other_Record__c'],
      sourceResources: ['Test_Record__c', 'Other_Record__c'],
      writableObjects: ['Other_Record__c'], adoptedResults: twoViewResultNames,
      recordsByResource: {Other_Record__c: otherViewRecords},
    });
    await setup.publish();
    const {directory} = await setup.adopt();
    const cleanups: Parameters<LocalRunObserver>[1][] = [];
    const {client, close} = await setup.openAdopted(transport, (name, detail) => {
      if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    });
    // Use both captured inputs, then fail while evaluating a real local expression.
    const sourceProgram = twoViewJoinProgram();
    const document = {...sourceProgram, stages: sourceProgram.stages.map(stage => {
      if (stage.id !== 'join') return stage;
      return {...stage, steps: [...stage.steps,
        {from: 'ordered', derive: {divisor: '0'}, as: 'with_divisor'},
        {from: 'with_divisor', filter: '1 / divisor > 0', as: 'guarded'},
      ], results: {r: {...stage.results.r, from: 'guarded'}}};
    })};
    const submissionRef = client.newSubmission({nonce: 'salesforce-two-view-failure'});
    const execution = await client.startSource(JSON.stringify(document), {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    for (const name of twoViewResultNames) {
      assert.equal(state.result_availability[name]?.state, 'unavailable');
      await assert.rejects(execution.result(name).all());
    }
    assert.deepEqual(setup.queries().map(request => new URL(request.path!, setup.org.origin).searchParams.get('q')), [
      'SELECT Id,Name,External_Key__c FROM Test_Record__c',
      'SELECT Id,Name,External_Key__c FROM Other_Record__c',
    ]);
    const requests = setup.org.seen.length;
    const resent = await client.startSource(JSON.stringify(document), {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.org.seen.length, requests);
    await close();
    assert.equal(cleanups.length, 1);
    assert.deepEqual(cleanups[0]!.ref, execution.ref);
    const usage = cleanups[0]!.resourceUsage;
    assert.ok(usage);
    for (const key of ['reservedTransferBytes', 'heldBytes', 'reservedRetentionBytes',
      'reservedExecutionBytes', 'uncertainTransferBytes']) assert.equal(usage[key], '0', key);
    await assertNoSnapshotFiles(t, directory);
    const resultsRoot = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory);
    assert.deepEqual((await readdir(resultsRoot)).filter(name => name.startsWith('alloc-')), []);
    const reopened = await setup.openAdopted(transport === 'https' ? 'local' : 'https');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    assert.deepEqual(await attached.wait(), state);
    assert.equal(setup.org.seen.length, requests);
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

testAdoptedSource('retained Salesforce acquisition failure publishes nothing or rereads',
  async (t, transport) => {
    const setup = await installation(t, {queryFailureStatus: 503});
    await setup.publish();
    const {directory} = await setup.adopt();
    const cleanups: RunReference[] = [];
    const {client, close} = await setup.openAdopted(transport, (name, {ref}) => {
      if (name === 'dispatch_cleanup_completed') cleanups.push(ref);
    });
    const requestId = 'salesforce-retained-source-failure';
    const submissionRef = client.newSubmission({nonce: requestId});
    const execution = await client.startSource(program, {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed');
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    const resent = await client.startSource(program, {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 1);
    await close();
    assert.deepEqual(cleanups, [execution.ref]);
    // The adopted Store keeps both carrier staging and retained Results under its
    // admitted results root, with each allocation in an alloc-* directory.
    const resultsRoot = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory);
    assert.deepEqual((await readdir(resultsRoot)).filter(name => name.startsWith('alloc-')), []);
    const reopened = await setup.openAdopted(transport);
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

test('adopted HTTPS keeps the Salesforce credential Journal when observer initialization and close fail',
  async t => {
    const setup = await installation(t);
    await setup.publish();
    await setup.adopt();
    const seen = setup.org.seen.length;
    const close = DatabaseSync.prototype.close;
    const cleanup = new Error('SourceJournalCloseFailure');
    let closes = 0, allowClose = false, failedDatabase: DatabaseSync | undefined;
    const credentialJournal = join(setup.siteDocument.journalRoot, 'credential-journal.sqlite3');
    DatabaseSync.prototype.close = function() {
      if (this.location('main') === credentialJournal) {
        failedDatabase ??= this;
        assert.strictEqual(this, failedDatabase);
        closes++;
        if (!allowClose) throw cleanup;
      }
      return close.call(this);
    };
    let failure: HostError | undefined;
    try {
      // Malformed JS callers still receive the original startup refusal.
      const invalidObserver = 'invalid' as unknown as LocalRunObserver;
      await assert.rejects(setup.openAdopted('https', invalidObserver), error => {
        failure = error as HostError;
        assert.equal(failure.code, 'InstalledHostInitializationFailed');
        assert.equal(failure.primaryFailure?.message, 'InvalidDiagnosticObserver');
        assert.strictEqual(failure.cause, failure.primaryFailure);
        assert.equal(failure.cleanupPending, true);
        const status = failure.cleanupHandle!.status();
        assert.equal(status.pending, true);
        assert.deepEqual(status.owners, ['initial-control']);
        assert.equal(failure.cleanupErrors?.length, 1);
        const closeFailure = failure.cleanupErrors![0]!.error;
        assert.ok(closeFailure instanceof Error);
        assert.equal(closeFailure.message, 'ClientCleanupPending');
        assert.equal(failedDatabase?.isOpen, true);
        return true;
      });
      assert.equal(setup.org.seen.length, seen);
      const refusedCloses = closes;
      assert.ok(refusedCloses > 0);
      allowClose = true;
      assert.equal((await failure!.cleanupHandle!.retry()).pending, false);
      assert.equal(failedDatabase?.isOpen, false);
      assert.equal(closes, refusedCloses + 1);
    } finally {
      allowClose = true;
      DatabaseSync.prototype.close = close;
    }
    const reopened = await setup.openAdopted('https');
    await reopened.close();
    assert.equal(setup.org.seen.length, seen);
  });

for (const sourceDenied of [false, true]) {
test(sourceDenied ? 'coinstalled Source denial leaves an independent Salesforce Effect recoverable'
  : 'public HTTP Client resumes an installed Salesforce Effect after restart', async t => {
    const setup = await installation(t);
    await setup.publish();
    if (sourceDenied) {
      const sourceProfile = JSON.parse(await readFile(setup.profilePath, 'utf8'));
      await writeFile(setup.profilePath, JSON.stringify({...sourceProfile,
        accountConfigurationWire: accountConfiguration(setup.org.orgId, ['Test_Record__c'], 'deny')}));
    }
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
      const host = await openLegacyHost({
        directory: join(setup.root, 'state'),
        authenticate: (header?: string) => header === undefined
          ? undefined : tokens.get(header.replace(/^Bearer /u, '')),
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
    const mapping = published.mappings[0]!;
    if (sourceDenied) {
      const deniedRef = ownerClient.newSubmission({nonce: 'coinstalled-denied-read'});
      await assert.rejects(ownerClient.startSource(program, {format: 'json', submissionRef: deniedRef}), error => {
        assert.equal((error as HostError).code, 'SubmissionPreparationFailed');
        const outcome = getSubmissionOutcome(error);
        assert.equal(outcome?.kind, 'preparation_failed');
        assert.equal(outcome.problem.code, 'ACTQL_E_ACCOUNT_DENIED');
        assert.deepEqual(outcome.submissionRef, deniedRef);
        return true;
      });
      assert.equal(setup.org.seen.length, beforeStart, 'the denied Source performs no provider I/O');
    } else {
      const read = await ownerClient.startSource(program, {format: 'json',
        submissionRef: ownerClient.newSubmission({nonce: 'coinstalled-salesforce-read'})});
      assert.equal((await read.wait()).status, 'succeeded');
      assert.deepEqual((await read.result('records').all()).map(row =>
        [row.External_Key__c, row.Name]).sort(),
      [['key-1', 'record-1'], ['key-3', 'record-3']]);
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
      await waitFor(async () => (await admitted.status()).status === 'failed');
      assert.equal(setup.queries().length, queriesBefore + 1);
      assert.equal(setup.org.seen.filter(item => item.method === 'PATCH')
        .length, 0);
    }
    const {effectProgram} = await import('./installed-salesforce-effect.fixture.mjs');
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
    const fourth = await openEffect();
    const restored = await (await fourth.as('owner-token')).attach(execution.ref);
    assert.equal((await restored.status()).status, 'succeeded');
    assert.deepEqual(await restored.result('answer').all(),
      [{id: 'a00000000000001'}, {id: 'a00000000000002'}]);
    assert.equal(setup.org.seen.filter(item => item.method === 'PATCH').length, 2);
    await fourth.close();
  });
}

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
    await assert.rejects(openLegacyHost({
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
    await assert.rejects(openLegacyHost({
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

const undeclaredSourceProgram = program.replace('"External_Key__c", "Name"]',
  '"External_Key__c", "Missing__c"]').replaceAll('External_Key__c', 'Missing__c');

testAdoptedSource('a Program outside the published declaration fails Check without I/O',
  async (t, transport) => {
    const setup = await installation(t);
    await setup.publish();
    const {client} = await setup.openAdopted(transport);
    const before = setup.org.seen.length;
    const submissionRef = client.newSubmission({nonce: 'undeclared-1'});
    const expectedProblem = {code: 'ClientProgramInvalidInput', classification: 'invalid_input'};
    await assert.rejects(client.startSource(undeclaredSourceProgram, {format: 'json', submissionRef}), error => {
      assert.equal((error as HostError).code, 'SubmissionNotAccepted');
      const outcome = getSubmissionOutcome(error) as NotAccepted;
      // The bound Program is refused before any Run is accepted.
      assert.equal(outcome.kind, 'not_accepted');
      assert.deepEqual(outcome.problem, expectedProblem);
      assert.equal(Object.hasOwn(outcome, 'admission'), false);
      return true;
    });
    const lookedUp = await client.lookupSubmission(submissionRef);
    assert.equal(lookedUp.kind, 'not_accepted');
    assert.deepEqual(lookedUp.problem, expectedProblem);
    assert.equal(setup.org.seen.length, before);
    // The IN input previously used as an unsupported sentinel now has its
    // own succeeded-Result/one-read test below. Unsupported pre-Run waiting
    // remains covered by "new epoch Salesforce read delegation fails before
    // provider work": exact terminal refusal, zero Run/Checkpoint/provider
    // I/O, and the same original outcome after restart.
  });

for (const visibility of ['account', 'publication'] as const) {
  testAdoptedSource(`protected field refusal with no ${visibility} disclosure`, async (t, transport) => {
    const setup = await installation(t, visibility === 'account' ? {adoptedReadable: []} : {});
    await setup.publish();
    if (visibility === 'publication') {
      await writeFile(setup.profilePath, JSON.stringify({...setup.profile, queryAliases: []}));
    }
    const {client} = await setup.openAdopted(transport);
    const before = setup.org.seen.length;
    await assert.rejects(client.startSource(undeclaredSourceProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'protected-undeclared'})}), error => {
      assert.equal((error as HostError).code, 'SubmissionUnknown');
      assert.equal(getSubmissionOutcome(error), undefined);
      return true;
    });
    assert.equal(setup.org.seen.length, before);
  });
}

testAdoptedSource('a supported Salesforce IN filter reaches the Named Result with one read', async (t, transport) => {
  const setup = await installation(t);
  await setup.publish();
  const {client} = await setup.openAdopted(transport);
  const membership = program.replace("Name <> 'record-2'", "External_Key__c IN ('key-1', 'key-3')");
  const execution = await client.startSource(membership, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'membership-filter'})});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual((await execution.result('records').all())
    .map(row => [row.External_Key__c, row.Name]).sort(), [['key-1', 'record-1'], ['key-3', 'record-3']]);
  assert.equal(setup.queries().length, 1);
});

testAdoptedSource('a lost read permission acquires nothing and discloses nothing',
  async (t, transport) => {
    const setup = await installation(t, {adoptedReadable: []});
    await setup.publish();
    // The Source declaration remains published. The adopted Account has no
    // read grant for its Resource.
    const {client, close} = await setup.openAdopted(transport);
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
      const outcome = getAdoptedSubmissionOutcome(error);
      assert.equal(outcome?.kind, 'preparation_failed');
      deniedOutcome = outcome;
      assert.match(deniedOutcome.problem.code, /^ACTQL_E_ACCOUNT_/u);
      assert.equal(deniedOutcome.problem.classification, 'operation_failed');
      assert.equal(Object.hasOwn(deniedOutcome, 'admission'), false);
      return true;
    });
    assert.ok(deniedOutcome);
    assert.deepEqual(await client.lookupSubmission(submissionRef), deniedOutcome);
    await close();
    const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
    assert.deepEqual(await reopened.client.lookupSubmission(submissionRef), deniedOutcome);
    assert.equal(setup.org.seen.length, before);
    assert.equal(setup.queries().length, 0);
  });

testAdoptedSource('a publication of another connection or Site generation is refused',
  async (t, transport) => {
    for (const [change, field] of [
      [{siteGeneration: 2}, 'site_generation'],
      [{connectionRevision: 'connection-revision-b'}, 'connection_revision'],
      [{orgId: '00D000000000009EAA'}, 'org_id'],
    ] as const) {
      const setup = await installation(t);
      await setup.publish();
      // Native adopts the changed Site with the original publication and environment.
      await setup.adopt({...setup.siteDocument, ...change});
      const before = setup.org.seen.length;
      let originalFailure: HostError | undefined;
      await assert.rejects(setup.openAdopted(transport), error => {
        const failure = error as HostError;
        originalFailure = failure;
        assert.equal(failure.code, 'InstalledHostInitializationFailed');
        assert.equal(failure.primaryFailure?.code, 'ForeignSalesforceDeclaration');
        assert.strictEqual(failure.cause, failure.primaryFailure);
        assert.deepEqual(failure.primaryFailure?.fields, [field]);
        return true;
      }, JSON.stringify(change));
      assert.ok(originalFailure?.cleanupHandle);
      assert.equal((await originalFailure.cleanupHandle.retry()).pending, false,
        'the same refused initialization must retire before another generation');
      assert.equal(setup.org.seen.length, before);
      assert.equal(setup.queries().length, 0);
    }
  });

testAdoptedSource('an altered Salesforce publication refuses Host startup without provider I/O',
  async (t, transport) => {
    const setup = await installation(t);
    await setup.publish();
    await setup.adopt();
    const original = await readFile(setup.profile.publicationPath, 'utf8');
    const body = JSON.parse(original);
    body.evidence.describeResponseSha256[0] = 'f'.repeat(64);
    await writeFile(setup.profile.publicationPath, JSON.stringify(body));
    const start = setup.org.seen.length;
    await assert.rejects(setup.openAdopted(transport));
    assert.equal(setup.org.seen.length, start);
    await writeFile(setup.profile.publicationPath, original);
    const {close} = await setup.openAdopted(transport);
    await close();
    assert.equal(setup.org.seen.length, start);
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

testAdoptedSource('a provider failure after the read started ends its Run once',
  async (t, transport) => {
    const setup = await installation(t, {queryFailureStatus: 503});
    await setup.publish();
    const {client, close} = await setup.openAdopted(transport);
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
    // Cover both long-text columns in the retained payload and its read grant.
    const setup = await installation(t, {storedRecords: stored, adoptedResultBytes: 256 * 1024});
    await setup.publish();
    const {client, close} = await setup.openAdopted('https');
    const execution = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'long-rows'})});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const rows = await execution.result('records').all();
    assert.deepEqual(rows.map(row => [row.External_Key__c, row.Name]).sort(),
      stored.map(row => [row.External_Key__c, row.Name]).sort());
    assert.equal(setup.queries().length, 1);
    await close();
  });

testAdoptedSource('an acquisition over its capture bound publishes nothing and ends once',
  async (t, transport) => {
    // 100 rows of 3 x 10,000 characters exceed what one acquisition may
    // capture (about 1 MB of text).
    const setup = await installation(t, {storedRecords: records(100, 10000)});
    await setup.publish();
    const {client, close} = await setup.openAdopted(transport);
    const submissionRef = client.newSubmission({nonce: 'over-capture'});
    const execution = await client.startSource(program, {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    const requests = setup.org.seen.length;
    await close();
    const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
    const found = await reopened.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, execution.ref);
    const attached = await reopened.client.attach(execution.ref);
    assert.equal((await attached.wait()).status, 'failed');
    await assert.rejects(attached.result('records').all());
    assert.equal(setup.org.seen.length, requests);
  });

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
  const setup = await installation(t, options);
  await setup.publish();
  await writeFile(setup.profilePath, JSON.stringify({...setup.profile,
    accountConfigurationWire: accountConfiguration(setup.org.orgId,
      ['Test_Record__c'], 'delegate')}));
  return setup;
}

async function assertCombinedSourceJournalPaths(host: string) {
  for (const file of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3',
    'state/effects/ledger/effect-ledger.sqlite3', 'publication/delivery-attempts.sqlite3',
    'checkpoints/private-store/delivery-attempts.sqlite3']) {
    await assert.rejects(access(join(host, file)), {code: 'ENOENT'});
  }
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(host, stateDirectory, journalDatabaseFile);
  await access(journal);
  return journal;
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
  const journal = new DatabaseSync(await assertCombinedSourceJournalPaths(join(setup.root, 'state')),
    {readOnly: true});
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

const retainedSalesforceEventResultNames = ['consumed_a', 'consumed_b', 'published'];

for (const [operation, steps] of [
  ['assertion', [{from: 'rows', assert_rows: {unique_by: ['Name']}, as: 'out'}]],
  ['join key', [
    {as: 'key', values: {schema: {Name: {type: 'string', nullable: false}}, rows: [{Name: 'same'}]}},
    {from: 'rows', as: 'out', join: {with: 'key', kind: 'inner', cardinality: 'one_to_one',
      on: [{left: 'Name', right: 'Name'}], select: {Id: 'left.Id'}}},
  ]],
] as const) testAdoptedSource(`retained row ${operation} rejection closes the original Run`, async (t, transport) => {
  const setup = await installation(t, {storedRecords: [
    {Id: 'a00000000000001', Name: 'same', External_Key__c: 'key'},
    {Id: 'a00000000000002', Name: 'same', External_Key__c: 'key'},
  ]});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
  const program = JSON.stringify({version: 'actql/0.1', id: 'source-row-rejection', stages: [
    {id: 'acquire', inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}}, steps: [
      {filter: "Id <> 'none'", as: 'filtered'},
      {select: ['Id', 'Name', 'External_Key__c'], as: 'captured'},
    ], results: {r: {from: 'captured', fields: ['Id', 'Name', 'External_Key__c']}}},
    {id: 'compute', inputs: {rows: {result: {stage: 'acquire', result: 'r'}}}, steps,
      results: {r: {from: 'out', fields: ['Id']}}},
  ], results: {records: {from: {stage: 'compute', result: 'r'}}}});
  const submissionRef = client.newSubmission({nonce: 'source-row-rejection'});
  const run = await client.startSource(program, {format: 'json', submissionRef});
  const state = await run.wait({signal: AbortSignal.timeout(10_000)});
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  await assert.rejects(run.result('records').all());
  assert.equal(setup.queries().length, 1);
  assert.deepEqual((await client.startSource(program, {format: 'json', submissionRef})).ref, run.ref);
  await close();

  const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
  const attached = await reopened.client.attach(run.ref);
  assert.deepEqual(attached.ref, run.ref);
  assert.deepEqual(await attached.status(), state);
  await assert.rejects(attached.result('records').all());
  assert.equal(setup.queries().length, 1);
  await reopened.close();
});

testAdoptedSource('retained Salesforce Events failure publishes no partial Result',
  async (t, transport) => {
    const setup = await installation(t, {adoptedResults: retainedSalesforceEventResultNames,
      temporalFields: true, storedRecords: retainedEventRecords.map(record =>
        ({...record, Name: 'same'}))});
    await setup.publish();
    const {directory} = await setup.adopt();
    const {client, close} = await setup.openAdopted(transport);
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
    await assertNoSnapshotFiles(t, directory);
    const resent = await client.startSource(JSON.stringify(document),
      {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, execution.ref);
    assert.equal(setup.queries().length, 1);
    await close();
    const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    assert.deepEqual(await attached.wait(), state);
    await assert.rejects(attached.result('published').all());
    assert.equal(setup.queries().length, 1);
  });

testAdoptedSource('retained Salesforce Events later filter failure keeps no Result',
  async (t, transport) => {
    const setup = await installation(t, {adoptedResults: retainedSalesforceEventResultNames,
      temporalFields: true, storedRecords: retainedEventRecords});
    await setup.publish();
    const {directory} = await setup.adopt();
    const {client, close} = await setup.openAdopted(transport);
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
    await assertNoSnapshotFiles(t, directory);
    await close();
    const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    assert.deepEqual(await attached.wait(), state);
    await assert.rejects(attached.result('published').all());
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

testAdoptedSource('Salesforce dates and UTC datetimes reach the Named Result as the same values',
  async (t, transport) => {
    const setup = await installation(t, {temporalFields: true});
    await setup.publish();
    const {client, close} = await setup.openAdopted(transport);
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

testAdoptedSource('a datetime outside its declared type fails the acquisition, typed',
  async (t, transport) => {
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
    const {client, close} = await setup.openAdopted(transport);
    const execution = await client.startSource(temporalProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'temporal-violation'})});
    assert.equal((await execution.wait()).status, 'failed');
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    await close();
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

testAdoptedSource('Salesforce Number16 reaches its exact Named Result and same Run Host reopen', async (t, transport) => {
  const setup = await installation(t, {numberFields: true, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Wide_Amount__c: numberText('12345678901234.56')},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Wide_Amount__c: null},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3',
      Wide_Amount__c: numberText('-99999999999999.99')},
  ]});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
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
  assert.equal(queries, 1);
  const providerRequests = setup.org.seen.length;
  await close();
  const reopened = await setup.openAdopted(transport);
  const restored = await reopened.client.attach(originalRef);
  assert.deepEqual(restored.ref, originalRef);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queries);
  assert.equal(setup.org.seen.length, providerRequests);
});

for (const numberNativeType of ['currency', 'percent']) {
testAdoptedSource(`Salesforce ${numberNativeType}16 preserves exact digits through Named Result and same Run reopen`, async (t, transport) => {
  const setup = await installation(t, {numberFields: true, numberNativeType, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Wide_Amount__c: numberText('12345678901234.56')},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Wide_Amount__c: null},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3',
      Wide_Amount__c: numberText('-99999999999999.99')},
  ]});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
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
  assert.equal(queries, 1);
  const providerRequests = setup.org.seen.length;
  await close();
  const reopened = await setup.openAdopted(transport);
  const restored = await reopened.client.attach(originalRef);
  assert.deepEqual(restored.ref, originalRef);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queries);
  assert.equal(setup.org.seen.length, providerRequests);
});

}

testAdoptedSource('Salesforce Numbers reach the Named Result as their exact declared decimals',
  async (t, transport) => {
    const setup = await installation(t, {numberFields: true});
    await setup.publish();
    const {client, close} = await setup.openAdopted(transport);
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

testAdoptedSource('a Number beyond its declared scale fails the acquisition, typed',
  async (t, transport) => {
    const stored = [
      {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
        Amount__c: numberText('12.34')},
      {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2',
        Amount__c: numberText('12.345')}];
    const setup = await installation(t, {numberFields: true,
      storedRecords: stored});
    await setup.publish();
    const {client, close} = await setup.openAdopted(transport);
    const execution = await client.startSource(numberProgram, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'number-violation'})});
    assert.equal((await execution.wait()).status, 'failed');
    await assert.rejects(execution.result('records').all());
    assert.equal(setup.queries().length, 1);
    await close();
  });

test('the Salesforce runtime exposes only the shared capture owner', () => {
  for (const name of ['clientProgramSalesforceBroadAttempt',
    'clientProgramSalesforceAcquisitionStart', 'clientProgramSalesforceCapture',
    'clientProgramSalesforceIssueSourceEvidence']) {
    assert.equal(name in commonMoon, false, name);
  }
});

for (const fault of ['foreign field', 'incompatible value', 'missing Id', 'null Id'] as const) {
  testAdoptedSource(`Salesforce rejects a provider page with ${fault} before capture`,
    async (t, transport) => {
      const numeric = fault === 'foreign field' || fault === 'incompatible value';
      const setup = await installation(t, {numberFields: numeric,
        queryResponse(body) {
          const row = body.records[0];
          switch (fault) {
            case 'foreign field':
              row.foreign = row.Id;
              delete row.Id;
              break;
            case 'incompatible value':
              row.Amount__c = 'not-a-number';
              break;
            case 'missing Id':
              delete row.Id;
              break;
            case 'null Id':
              row.Id = null;
              break;
          }
          return body;
        }});
      await setup.publish();
      const {directory} = await setup.adopt();
      const cleanups: Parameters<LocalRunObserver>[1][] = [];
      const {client, close} = await setup.openAdopted(transport, (name, detail) => {
        if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
      });
      const submissionRef = client.newSubmission({nonce: 'invalid-salesforce-page'});
      const execution = await client.startSource(numeric ? numberProgram : program,
        {format: 'json', submissionRef});
      const state = await execution.wait();
      assert.equal(state.status, 'failed', JSON.stringify(state));
      assert.equal(state.result_available, false);
      await assert.rejects(execution.result('records').all());
      assert.equal(setup.queries().length, 1);
      const requests = setup.org.seen.length;
      await close();
      assert.equal(cleanups.length, 1);
      assert.deepEqual(cleanups[0]!.ref, execution.ref);
      const usage = cleanups[0]!.resourceUsage;
      assert.ok(usage);
      assert.equal(usage.holdings, '0');
      assert.equal(usage.uncertainTransferBytes, '0');
      await assertNoSnapshotFiles(t, directory);
      const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
      const attached = await reopened.client.attach(execution.ref);
      assert.deepEqual(attached.ref, execution.ref);
      assert.deepEqual(await attached.wait(), state);
      await assert.rejects(attached.result('records').all());
      assert.equal(setup.org.seen.length, requests);
    });
}

testAdoptedSource('the neutral Salesforce capture spans the complete locator chain', async (t, transport) => {
  const setup = await installation(t, {queryPageSize: 2});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
  const execution = await client.startSource(program, {format: 'json', submissionRef: client.newSubmission({nonce: 'paged-read'})});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual(await execution.result('records').all(), [
    {External_Key__c: 'key-1', Name: 'record-1'},
    {External_Key__c: 'key-3', Name: 'record-3'}]);
  assert.equal(setup.queries().length, 2);
  assert.ok(setup.org.seen.some(item => item.path!.includes('/query/01gFIXTURE2')));
  await close();
});

testAdoptedSource('a refused later page cancels the already-admitted rows without replay', async (t, transport) => {
  const setup = await installation(t, {queryPageSize: 2,
    queryResponse: body => {
      if (body.done) delete body.records[0].Id;
      return body;
    }});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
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

testAdoptedSource('acquisition-only Named Result keeps the same Salesforce scan and authored residual',
  async (t, transport) => {
    const setup = await installation(t);
    await setup.publish();
    const {directory} = await setup.adopt();
    const observe: {name: Parameters<LocalRunObserver>[0]; ref: RunReference}[] = [];
    const {client, close} = await setup.openAdopted(transport, (name, {ref}) => observe.push({name, ref}));
    const providerBefore = setup.org.seen.length;
    const queriesBefore = setup.queries().length;
    // The later Compute stage is removed. The original Name filter and
    // selected fields still contribute to the root Result.
    const input = JSON.parse(program);
    input.id = 'issue324-acquisition-result';
    input.stages = [input.stages[0]];
    input.results.records.from.stage = 'acquire';
    const submissionRef = client.newSubmission({nonce: 'issue324-acquisition-result'});
    const execution = await client.startSource(JSON.stringify(input), {format: 'json', submissionRef});
    const state = await execution.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const expected = [
      {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1'},
      {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3'},
    ];
    const compare = (a: Record<string, unknown>, b: Record<string, unknown>) =>
      (a.Id as string).localeCompare(b.Id as string);
    assert.deepEqual((await execution.result('records').all()).sort(compare), expected);
    assert.equal(setup.queries().length - queriesBefore, 1);
    const providerRequests = setup.org.seen.slice(providerBefore).map(value =>
      decodeURIComponent(value.path!).split('?')[0]);
    assert.deepEqual(providerRequests, [
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/sobjects/Test_Record__c/describe',
      '/services/data/v62.0/query',
    ]);
    const explanation = await execution.explain();
    assert.deepEqual(explanation.run_ref, execution.ref);
    const attempts = explanation.execution_attempts;
    assert.ok(attempts);
    assert.equal(attempts.length, 1);
    const [attempt] = attempts;
    assert.ok(attempt);
    assert.equal(attempt.task, 0);
    assert.equal(attempt.attempt, 1);
    assert.equal(attempt.logical_step_ids.length, 2);
    assert.deepEqual(attempt.candidates.filter(candidate => candidate.state === 'selected'),
      [{registration: 'local', state: 'selected'}]);
    await close();
    assert.deepEqual(observe, ['physical_start_reserved', 'dispatch_cleanup_completed']
      .map(name => ({name, ref: execution.ref})));
    await assertCombinedSourceJournalPaths(directory);
    const requests = setup.org.seen.length;
    const reopened = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
    const attached = await reopened.client.attach(execution.ref);
    assert.deepEqual(attached.ref, execution.ref);
    assert.deepEqual((await attached.explain()).execution_attempts, attempts);
    assert.deepEqual((await attached.result('records').all()).sort(compare), expected);
    assert.equal(setup.org.seen.length, requests);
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


testAdoptedSource('Salesforce multi-select arrays reach the same Named Result after Host reopen without another query', async (t, transport) => {
  const setup = await installation(t, {multiPicklistFields: true, storedRecords: [
    // Arrival order is deliberately different from the authored Id order.
    {Id: 'a00000000000004', Name: 'record-4', External_Key__c: 'key-4', Choices__c: ';a;;'},
    {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2', Choices__c: ''},
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1', Choices__c: 'red;東京;red'},
    {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3', Choices__c: null},
  ]});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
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
  assert.equal(queryCount, 1);
  const providerRequests = setup.org.seen.length;
  await close();
  const reopened = await setup.openAdopted(transport);
  const restored = await reopened.client.attach(original);
  assert.deepEqual(restored.ref, original);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queryCount);
  assert.equal(setup.org.seen.length, providerRequests);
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

testAdoptedSource('Salesforce compound geolocation reaches its exact Named Result and same Run Host reopen', async (t, transport) => {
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
  const {client, close} = await setup.openAdopted(transport);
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
  assert.equal(queryCount, 1);
  const providerRequests = setup.org.seen.length;
  await close();
  const reopened = await setup.openAdopted(transport);
  const restored = await reopened.client.attach(original);
  assert.deepEqual(restored.ref, original);
  assert.deepEqual(await restored.result('records').all(), expected);
  assert.equal(setup.queries().length, queryCount);
  assert.equal(setup.org.seen.length, providerRequests);
});


testAdoptedSource('a compound geolocation beyond original component scale fails typed without a Result', async (t, transport) => {
  const setup = await installation(t, {geolocationFields: true, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      Location__c: {latitude: numberText('37.1000000000000001'),
        longitude: numberText('-122.25')},
      Location__Latitude__s: numberText('37.1000000000000001'),
      Location__Longitude__s: numberText('-122.25')},
  ]});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
  const program = JSON.stringify(geolocationProgram());
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'geolocation-value-refusal'})});
  assert.equal((await execution.wait({signal: AbortSignal.timeout(20_000)})).status, 'failed');
  await assert.rejects(execution.result('records').all());
  assert.equal(setup.queries().length, 1);
  await close();
});

for (const variant of ['standard', 'standard-codes', 'custom']) {
  testAdoptedSource(`Salesforce ${variant} Address reaches its original typed Result and same Run Host reopen`, async (t, transport) => {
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
    const {client, close} = await setup.openAdopted(transport);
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
    assert.equal(queryCount, 1);
    const providerRequests = setup.org.seen.length;
    await close();
    const reopened = await setup.openAdopted(transport);
    const restored = await reopened.client.attach(original);
    assert.deepEqual(restored.ref, original);
    assert.deepEqual(await restored.result('records').all(), expected);
    assert.equal(setup.queries().length, queryCount);
    assert.equal(setup.org.seen.length, providerRequests);
  });
}

testAdoptedSource('an Address beyond its original component scale fails typed without a Result', async (t, transport) => {
  const setup = await installation(t, {addressFields: true, storedRecords: [
    {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
      BillingAddress: {city: '東京', country: 'Japan integration',
        geocodeAccuracy: null, latitude: numberText('35.0000000000000001'),
        longitude: numberText('139.1'), postalCode: '001', state: null, street: ''}},
  ]});
  await setup.publish();
  const {client, close} = await setup.openAdopted(transport);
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
  assert.equal(setup.queries().length, 1);
  await close();
});
