// Test assembly of the installed Salesforce Effect over the local HTTPS org:
// an installed Site profile, the Host's Effect profile and its published
// generation, and the common Effect Run owners that call the factory. The
// Run-start and publication-plan facts stand in for the standard Host's
// installed Effect path; the factory under test receives only them.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {createServer as createHttpsServer} from 'node:https';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect, type Client} from '../../../../packages/sdk/index.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens}
  from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import * as generatedCommon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from
  '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {openInstalledRemoteHttpHost} from '../../../host-node/embedded-local.mjs';
import {createInstalledEffectSite} from '../../../host-node/installed-effect-site.mjs';
import type {RunJournalRowDispatch} from '../../../host-node/installed-row-effect-physical-route.mjs';
import {salesforceEffectSiteHooks} from '../host/installed-salesforce-effect-hooks.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {effectHost as createRowEffectHost} from '../../../host-node/fixtures/installed-row-effect.fixture.mjs';
import {INSTALLED_SALESFORCE_EFFECT_VERSION, checkInstalledSalesforceEffectProfile, loadInstalledSalesforceEffect,
  publishInstalledSalesforceEffect, salesforceEffectUnit} from
  '../host/installed-salesforce-effect.mjs';
import {INSTALLED_SALESFORCE_SITE_VERSION} from
  '../host/installed-salesforce-site.mjs';
import {checkInstalledSalesforceSourceProfile, loadInstalledSalesforceSource} from
  '../host/installed-salesforce-source.mjs';
import {openSalesforceEffectSiteFixture} from
  './salesforce-effect-site.fixture.mjs';
import {createInstalledLoaderParent} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {retainInstalledHostServiceInstallation, beginInstalledSourceInitialization,
  bindInstalledSourceConstruction, finishInstalledSourceInitialization,
  retainBoundInstalledSourceFailure, withInstalledSourceLoading} from '../../../host-node/installed-host-services.mjs';


type Installed = Awaited<ReturnType<typeof installedEffect>>;
type EffectSiteOptions = Parameters<typeof createInstalledEffectSite>[0];
type CaptureHook = Parameters<typeof salesforceEffectSiteHooks>[0];

type EffectLoadOptions = Parameters<typeof loadInstalledSalesforceEffect>[1];
type SourceLoadOptions = Parameters<typeof loadInstalledSalesforceSource>[1];
type SiteFixtureOptions = Parameters<typeof openSalesforceEffectSiteFixture>[1];
type LoaderParent = ReturnType<typeof createInstalledLoaderParent>;
type LoaderOptions = Parameters<typeof createInstalledLoaderParent>[0] &
  {runtimeBundleCid: string; baseEnvironmentWire: string};
type Construction = EffectLoadOptions['construction'] & SourceLoadOptions['construction'];
type Entry = {entry_id: string} & Record<string, unknown>;
type FixtureOptions = {
  writes?: readonly unknown[]; writeOperation?: string; entries?: readonly Entry[];
  siteProfile?: Record<string, unknown>; org?: Partial<SiteFixtureOptions>;
  principalId?: string; accountConfigurationWire?: string; connectorId?: string;
};
type HostFixture = Parameters<typeof createRowEffectHost>;
type RowHostOptions = NonNullable<HostFixture[3]>;
type Effect = Awaited<ReturnType<typeof loadInstalledSalesforceEffect>>;
type Installation = Omit<HostFixture[1], 'load'> & {load?(): Effect | PromiseLike<Effect>};
type HostOptions = Omit<RowHostOptions, 'effect'> & {effect?: Effect};
type Host = Omit<Awaited<ReturnType<typeof createRowEffectHost>>, 'installed'> & {installed: Effect};
type Column = {type: string; nullable?: boolean; precision?: number; scale?: number; items?: Column};
type Schema = Readonly<Record<string, Column>>;
const moon = generatedCommon as typeof generatedCommon & LoaderOptions['moon'] &
  EffectLoadOptions['moon'] & SourceLoadOptions['moon'];
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce & EffectLoadOptions['salesforceMoon'] &
  SourceLoadOptions['providerMoon'];

export {moon, salesforceMoon};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const repository = new URL('../../../../', import.meta.url);

// Entries are in the configuration's canonical order (by entry id).
export const accountConfiguration = (entries: readonly Entry[]) => canonicalJson({
  version: 'actql-execution-account-config/0.1',
  account_id: 'salesforce-effect-account', entries: [...entries].sort(
    (a, b) => a.entry_id < b.entry_id ? -1 : a.entry_id > b.entry_id ? 1 : 0)});

export const recordEntry = (orgId: string, operation: string, outcome = 'allow',
  resource = 'Test_Record__c') => ({
  entry_id: `records-${resource.toLowerCase().replaceAll('_', '-')}-${
    operation}`,
  outcome, exclusions: [], principal: {all: true},
  connection: {any_of: [`salesforce:${orgId}`]},
  resource: {any_of: [resource]}, operation: {any_of: [operation]}});

async function loadProvider<Profile, Selected extends LoaderOptions,
  Checked extends {connectorId: string; version: string}, Loaded extends {close(): unknown}>(
  loaderParents: LoaderParent[], profile: Profile, selected: Selected, role: 'source' | 'effect',
  check: (profile: Profile) => Checked,
  loader: (profile: Checked, options: Selected & {construction: Construction}) => Promise<Loaded>,
) {
  // Keep the actual provider loader and its explicit fault/runtime ports.
  // Its original Source constructor now belongs to this real installation
  // parent, as it does in the common installed loader. No scope is mocked.
  const parent = createInstalledLoaderParent(selected);
  loaderParents.push(parent);
  parent.open();
  return parent.load((profile, originalOptions) => withInstalledSourceLoading(parent.services!, async () => {
    const originalProfile = check(profile);
    const entry = installedConnectors.find(entry => entry[role]?.profileVersion === originalProfile.version);
    assert(entry);
    const services = parent.services!;
    retainInstalledHostServiceInstallation(services,entry,originalOptions.runtimeBundleCid);
    const initialization = beginInstalledSourceInitialization(services,entry,
      originalProfile.connectorId,originalOptions.baseEnvironmentWire,role);
    let adapter: Loaded | undefined;
    try {
      adapter = await loader(originalProfile,{...originalOptions,
        construction:bindInstalledSourceConstruction(services,initialization!,originalProfile, undefined) as Construction});
      finishInstalledSourceInitialization(initialization,adapter);
      return adapter;
    } catch (cause) {
      const failure = await retainBoundInstalledSourceFailure(initialization!,cause,adapter);
      finishInstalledSourceInitialization(initialization,adapter,failure,true);
      throw failure;
    }
  }),profile,selected) as Promise<Loaded>;
}

// The local org, the installed Site profile, and a published Effect profile
// for `writes`. `load` installs the Effect as a Host start would; `publish`
// republishes the generation explicitly.
// `principalId` and `accountConfigurationWire` default to a standalone
// installation; a standard Host's installation uses the Host's own.
export async function installedEffect(t: TestContext, {writes, writeOperation = 'update',
  entries, siteProfile = {}, org: orgOptions = {},
  principalId = 'principal-a', accountConfigurationWire, connectorId = 'salesforce'}: FixtureOptions = {}) {
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon: moon,
    salesforceMoon, runInvocationCid: cid('1'), dispatchRequestCid: cid('2'),
    writeOperation, connectorId, ...orgOptions});
  const root = await mkdtemp(join(tmpdir(), 'actql-installed-effect-'));
  const loaderParents: LoaderParent[] = [];
  // Hosts over this installation end before its directories are removed.
  const closers: Array<() => unknown> = [];
  t.after(async () => {
    for (const close of closers.reverse()) await close();
    for (const parent of loaderParents.reverse()) await parent.close();
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      t.diagnostic(`Retained installed Salesforce Effect fixture: ${root}`);
    } else {
      await rm(root, {recursive: true, force: true});
    }
  });
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}));
  await writeFile(join(root, 'org-ca.crt'), org.credential.ca as string | Buffer);
  const siteDocument = {
    version: INSTALLED_SALESFORCE_SITE_VERSION,
    apiVersion: 'v62.0', cliAlias: 'actql-test',
    cliUsername: 'user@example.test',
    connectionRevision: 'connection-revision-a',
    credentialAuthorityId: 'host-credential-authority',
    credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    environment: 'test', instanceOrigin: org.origin,
    journalRoot: join(root, 'credential-journal'), orgId: org.orgId,
    siteGeneration: 1, siteKey: 'salesforce-site', namespaceId: 'namespace-a',
    caPath: join(root, 'org-ca.crt'), ...siteProfile,
  };
  const sitePath = join(root, 'salesforce-site.json');
  const writeSite = (document: unknown) => writeFile(sitePath, JSON.stringify(document));
  await writeSite(siteDocument);
  const baseEnvironmentWire = (await readFile(new URL(
    'spec/local-check-environment.json', repository), 'utf8')).trimEnd();
  const profile = {
    version: INSTALLED_SALESFORCE_EFFECT_VERSION,
    siteProfilePath: sitePath,
    accountConfigurationWire: accountConfigurationWire ??
      accountConfiguration(entries ?? [recordEntry(org.orgId, 'read'),
        recordEntry(org.orgId, 'effect')]),
    connectorId,
    publicationPath: join(root, 'effect-publication.json'),
    writes,
  };
  const options = {root, principalId, moon, salesforceMoon,
    runtimeBundleCid: cid('b'),
    resolveSecret: async () => 'test-only-secret', baseEnvironmentWire};
  const ledgerRoot = join(root, 'effect-ledger');
  await mkdir(ledgerRoot, {recursive: true});
  const publish = (overrides: Partial<typeof profile> = {}, publishOptions: Partial<Parameters<typeof publishInstalledSalesforceEffect>[1]> = {}) =>
    publishInstalledSalesforceEffect({...profile, ...overrides},
      {...options, ...publishOptions});
  const load = (overrides: Partial<typeof profile> = {},
    loadOptions: Partial<Omit<EffectLoadOptions, 'construction' | 'moon'>> = {}) => loadProvider(
    loaderParents, {...profile, ...overrides}, {...options, ledgerRoot, ...loadOptions},
    'effect', checkInstalledSalesforceEffectProfile, loadInstalledSalesforceEffect);
  const loadSource = (sourceProfile: Parameters<typeof checkInstalledSalesforceSourceProfile>[0],
    loadOptions: Partial<Omit<SourceLoadOptions, 'construction' | 'moon'>> = {}) => loadProvider(
    loaderParents, sourceProfile, {...options, providerMoon: salesforceMoon, ...loadOptions},
    'source', checkInstalledSalesforceSourceProfile, loadInstalledSalesforceSource);
  const published = await publish();
  return {org, root, profile, siteDocument, writeSite, published, publish,
    load, loadSource, baseEnvironmentWire, options, ledgerRoot,
    onClose: (close: () => unknown) => closers.push(close)};
}

// A Values Program whose one Unit writes `rows` through each named Effect.
export function effectProgram(effects: Record<string, unknown>, rows: readonly unknown[], schema: Schema = {id: {type: 'string',
  nullable: false}}, fields = Object.keys(schema)) {
  return {version: 'actql/0.1', id: 'client-values', stages: [{
    id: 'source', inputs: {},
    steps: [{values: {schema, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields}},
    effects}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

// Compatibility name retains the original Salesforce unit projection; the
// neutral test helper contains the same capture/recovery/cleanup assembly.
export async function effectHost(t: HostFixture[0], installation: Installation, state: HostFixture[2], options: HostOptions = {}): Promise<Host> {
  // The shared harness uses only the preparation and close operations here;
  // the concrete Salesforce installation still owns the returned mappings.
  return createRowEffectHost(t, installation as HostFixture[1], state, {...options, managed: true,
    unitOf: salesforceEffectUnit} as RowHostOptions) as unknown as Promise<Host>;
}

export function installedSalesforceValues(t: TestContext, options: FixtureOptions) {
  const owner = userInfo().username;
  const orgId = '00D000000000001EAA';
  const configured = options.entries ?? [recordEntry(orgId, 'effect'), recordEntry(orgId, 'read')];
  const account = accountConfiguration([...configured,
    {entry_id: 'host-fixture-submit', outcome: 'allow', exclusions: [], principal: {all: true},
      connection: {any_of: ['actql-remote-host']}, resource: {any_of: ['source-free-values']},
      operation: {any_of: ['write']}},
    {entry_id: 'host-fixture-read', outcome: 'allow', exclusions: [], principal: {all: true},
      connection: {any_of: ['actql-remote-host']}, resource: {any_of: ['result/answer', 'run']},
      operation: {any_of: ['read']}},
  ]);
  return installedEffect(t, {...options, principalId: owner, accountConfigurationWire: account});
}

type ValuesInstallation = Pick<Installed, 'root' | 'profile' | 'load'> &
  {onClose(close: () => unknown): void};
type PhysicalWrite = Parameters<Parameters<RunJournalRowDispatch>[0]['project']>[0];

export function loadSalesforceValuesInWorker({root, profile, ledgerRoot, options}: Pick<Installed,
  'root' | 'profile' | 'ledgerRoot'> & {options: Pick<Installed['options'], 'principalId' |
    'runtimeBundleCid' | 'baseEnvironmentWire'>}) {
  const loaderParents: LoaderParent[] = [];
  return {root, profile,
    load: () => loadProvider(loaderParents, profile, {...options, root, moon, salesforceMoon,
      ledgerRoot, resolveSecret: async () => 'test-only-secret'},
      'effect', checkInstalledSalesforceEffectProfile, loadInstalledSalesforceEffect),
    // The crash fixture exits its process without closing the Host.
    onClose() {},
  } satisfies ValuesInstallation;
}

export async function openSalesforceValuesHost(installation: ValuesInstallation,
  keys = {host: generateKeyPairSync('ed25519'), reviewer: generateKeyPairSync('ed25519')},
  {leaseMs, https = false, checkpointTtlMs, beforeRecoveredDispatch, beforeRecoveredObservation,
    beforeProjection, afterRecoveredPreparation, observe}:
    {leaseMs?: number; https?: boolean; checkpointTtlMs?: number;
    afterRecoveredPreparation?(stage: Awaited<ReturnType<ReturnType<typeof salesforceEffectSiteHooks>['prepareRecovered']>>): void;
    observe?(event: string, detail: unknown): void;
    beforeRecoveredDispatch?(memberIndex: number, rowIndex: number): void;
    beforeRecoveredObservation?(): void;
    beforeProjection?(requestCid: string, physical: PhysicalWrite): void} = {}) {
  const owner = userInfo().username;
  const directory = join(installation.root, 'host');
  const account = installation.profile.accountConfigurationWire;
  const installed = await installation.load();
  const hooks = salesforceEffectSiteHooks(installed as CaptureHook);
  const captured: unknown[] = [];
  const captureFailures: unknown[] = [];
  const dispatchFailures: unknown[] = [];
  const observeProjection = <Response extends Readonly<{claimed: boolean}>>(
      dispatch: (work: Parameters<RunJournalRowDispatch>[0]) => Promise<Response>): typeof dispatch =>
    beforeProjection === undefined ? dispatch : work => dispatch({...work, project(physical) {
      beforeProjection(work.requestCid, physical);
      return work.project(physical);
    }});
  const effectInstallation = createInstalledEffectSite({
    ...hooks,
    leaseMs,
    async prepareJournalRecovery(facts: Parameters<typeof hooks.prepareJournalRecovery>[0]) {
      const prepare = async (recoveryFacts: typeof facts) => {
        const stage = await hooks.prepareJournalRecovery(recoveryFacts);
        afterRecoveredPreparation?.(stage);
        return stage;
      };
      const original = facts.journalRecovery;
      if (original === undefined ||
          (beforeRecoveredDispatch === undefined && beforeRecoveredObservation === undefined && beforeProjection === undefined)) {
        return prepare(facts);
      }
      const recovery = {...original};
      if ((beforeRecoveredDispatch !== undefined || beforeProjection !== undefined) && original.dispatch !== undefined) {
        const originalDispatch = original.dispatch;
        recovery.dispatch = recorded => {
          const dispatch = observeProjection(originalDispatch(recorded));
          return work => {
            beforeRecoveredDispatch?.(work.memberIndex, work.rowIndex);
            return dispatch(work);
          };
        };
      }
      if (beforeRecoveredObservation !== undefined) {
        recovery.recover = async (...args) => {
          beforeRecoveredObservation();
          return original.recover(...args);
        };
      }
      return prepare({...facts, journalRecovery: recovery});
    },
    async prepareCaptured(facts: Parameters<EffectSiteOptions['prepareCaptured']>[0]) {
      try {
        const stage = await hooks.prepareCaptured(facts as unknown as Parameters<typeof hooks.prepareCaptured>[0]);
        assert.ok(stage && 'captureWire' in stage);
        captured.push(JSON.parse(facts.control.effectComputationPreviewWire(stage.preview)));
        const prepareDirectDispatch = stage.prepareDirectDispatch;
        if (beforeProjection !== undefined && prepareDirectDispatch !== undefined) {
          return Object.freeze({...stage,
            prepareDirectDispatch(binding: Parameters<typeof prepareDirectDispatch>[0]): ReturnType<typeof prepareDirectDispatch> {
              const invoke = prepareDirectDispatch(binding);
              return dispatch => invoke(observeProjection(dispatch));
            }});
        }
        return stage;
      } catch (error) {
        captureFailures.push(error);
        throw error;
      }
    },
  } as unknown as EffectSiteOptions);
  const verifyDatabases = observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3'));
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | ReturnType<typeof createHttpsServer> | undefined;
  let previousTrust: string[] | undefined;
  let client: Client | undefined;
  let closing: Promise<void> | undefined;
  const close = () => closing ??= closeHost();
  async function closeHost() {
    try {
      try {
        await client?.close();
      } finally {
        if (server?.listening) {
          const closed = once(server, 'close');
          server.close();
          server.closeAllConnections();
          await closed;
        }
        await host?.close();
      }
      await assertNoLegacyModelDatabases(directory);
    } finally {
      try { verifyDatabases(); }
      finally { if (previousTrust !== undefined) setDefaultCACertificates(previousTrust); }
    }
  }
  installation.onClose(close);
  host = await openInstalledRemoteHttpHost({directory, workspaceId: 'salesforce-values',
    ...(!https && {loopbackHttp: true}), effectInstallation,
    authenticate: header => header === 'Bearer salesforce-fixture' ? owner : undefined,
    authorization: {accountConfiguration: account, reviewReaders: [owner], leaseMs, checkpointTtlMs,
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: owner,
        publicKey: keys.reviewer.publicKey.export({format: 'pem', type: 'spki'})}],
      hostKey: {keyId: 'host', privateKey: keys.host.privateKey.export({format: 'pem', type: 'pkcs8'})},
      observe(event: string, detail: unknown) {
        if (event === 'dispatch_failed' || event === 'effect_preflight_failed') dispatchFailures.push(detail);
        observe?.(event, detail);
      }}});
  if (https) {
    const tlsRoot = await mkdtemp(join(installation.root, 'host-tls-'));
    const {ca, cert, key} = await fixtureCertificates(tlsRoot);
    previousTrust = getCACertificates('default');
    setDefaultCACertificates([...previousTrust, ca.toString('utf8')]);
    server = createHttpsServer({cert, key}, host.handler);
  } else {
    server = createServer(host.handler);
  }
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert(address && typeof address === 'object');
  const endpoint = https ? `actql://127.0.0.1:${address.port}/salesforce-values`
    : `actql://localhost:${address.port}/salesforce-values?transport=http`;
  const submitter = await connect(endpoint, {token: 'salesforce-fixture'});
  client = submitter;
  const start = (document: ReturnType<typeof effectProgram>, nonce: string) =>
    submitter.startSource(JSON.stringify(document),
      {format: 'json', submissionRef: submitter.newSubmission({nonce})});
  return {installed, captured, captureFailures, dispatchFailures, keys, client: submitter, close, start,
    verifyDatabases,
    async run(document: ReturnType<typeof effectProgram>, nonce: string) {
      return (await start(document, nonce)).wait({signal: AbortSignal.timeout(12_000)});
    }};
}
