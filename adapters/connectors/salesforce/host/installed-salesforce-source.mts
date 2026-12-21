// Salesforce's source installation for the standard installed Host, entered
// in the Host's installed connector table by `acquisition.node` in
// `src/connectors/salesforce/connector-bundle.json`.
// The Host profile names the installed Site profile (which holds only secret
// references), the account configuration text, the connector id, the target
// Resources and the published generation. Loading performs no provider I/O:
// the published generation is restored and bound to the Site as installed
// now. Acquisition planning, capture and Source Evidence are owned by the
// standard runtime (`moon`); this adapter supplies only provider bytes,
// credential grants and the current read decision.
import {createHash} from 'node:crypto';
import {isAbsolute} from 'node:path';
import {checked} from '../../../host-common/runtime-result.mjs';
import {installedJsonSourceReaderLimitNames} from '../../../host-node/installed-credential-source-reader.mjs';
import {captureConfigurationReaders} from '../../../host-node/source-profile-json.mjs';
import {salesforceObservationConstructionCapacity, salesforceDeclarationConstructionCapacity}
  from './salesforce-initialization-construction.mjs';
import {installSalesforceAuthorization, installedSalesforceSiteBinding,
  loadInstalledSalesforceSite, releaseSalesforceSite,
  retainSalesforceSiteCleanup, DEFAULT_SALESFORCE_CATALOG_LIMITS} from
  './installed-salesforce-site.mjs';
import {restoreSalesforceGeneration, publishSalesforceGeneration, readPublicationFile,
  readSalesforcePublicationGeneration, projectSalesforcePublication} from './salesforce-publication.mjs';
import {prepareSalesforceSourceReadSequence} from '../site/salesforce-query-read.mjs';

import type {bindInstalledSourceConstruction} from '../../../host-node/installed-host-services.mjs';
import type {ResourceDiscoveryHandler, ResourceDiscoveryRequest} from '../../../host-node/in-process-client.mjs';
import type {SalesforceDeclarationConstruction, SalesforceSiteDeclaration} from './installed-salesforce-site.mjs';

type ProfileInput = Readonly<{accountConfigurationWire?: unknown; connectorId?: unknown;
  publicationPath?: unknown; resources?: unknown; siteProfilePath?: unknown; version?: unknown}>;
type ConfigRead = (path: string, limits: Readonly<{maxBytes: number}>) => unknown;
type ConfigText = NonNullable<Parameters<typeof readPublicationFile>[1]>;
type ConfigReaders = Readonly<{readText: ConfigText; parseJsonText?: (wire: string) => unknown}>;
type SignalOptions = Readonly<{signal?: AbortSignal}>;
type SiteOptions = NonNullable<Parameters<typeof loadInstalledSalesforceSite>[1]>;
type Site = Awaited<ReturnType<typeof loadInstalledSalesforceSite>>;
type Authorization = Awaited<ReturnType<typeof installSalesforceAuthorization>>;
type Evidence = SalesforceSiteDeclaration['evidence'];
type RecoveryArgs = [observationJson: string, runInvocationCid: string, dispatchRequestCid: string,
  occurrence: string, names: string[], bodies: (Uint8Array | undefined)[],
  outcomes: number[], useCids: (string | undefined)[],
  responseDigests: (string | undefined)[], bytes: number, nodes: number, depth: number,
  fields: number, nameUnits: number, observationBytes: number];
type SequenceOptions = NonNullable<Parameters<typeof prepareSalesforceSourceReadSequence>[0]>;
type QueryRuntime = SequenceOptions['queryMoon'];
type Peek = NonNullable<Parameters<Site['peek']>[0]>;
type DiscoveryReply = Readonly<
  {kind: 'reply'; value: object} |
  {kind: 'refused'; code: string; cause?: unknown} |
  {kind: 'rethrow'; cause: unknown}>;
type Runtime = SequenceOptions['moon'] & Readonly<{
  clientProgramDiscoverSalesforceResources(catalog: object, request: ResourceDiscoveryRequest,
    authorize: (resource: string, subjectCid: string) => Promise<Awaited<ReturnType<Authorization['authorize']>> | undefined>,
    current: () => void,
    peek: (decision: Peek['decision'], resource: string, fields: Peek['fields'], maxRows: number,
      maxBytes: number) => ReturnType<Site['peek']>): Promise<DiscoveryReply>;
  clientProgramSalesforceSite(namespace: string, principal: string, environment: string,
    revision: string, org: string, key: string, generation: number, origin: string): unknown;
  clientProgramSalesforceRecoverObservation(site: unknown, ...args: [...recovery: RecoveryArgs,
    expectedRun: string | undefined]): unknown;
  clientProgramSalesforceObservationConstructionDimensions(observation: unknown): readonly unknown[];
  clientProgramRestoreSalesforceResourceInstallation(site: unknown, observation: unknown, connector: string,
    catalogCid: string, bytes: number, nodes: number, depth: number): unknown;
  clientProgramSalesforceRowDeclaration(declaration: unknown): unknown;
  clientProgramSalesforceBeginQueryRead: QueryRuntime['salesforceBeginQueryRead'];
  clientProgramSalesforceQueryReadNextPath: QueryRuntime['salesforceQueryReadNextPath'];
  clientProgramSalesforceQueryReadAcceptPage: QueryRuntime['salesforceQueryReadAcceptPage'];
  clientProgramSalesforceQueryReadAcknowledgePage: QueryRuntime['salesforceQueryReadAcknowledgePage'];
  clientProgramSalesforceQueryReadInterrupt: QueryRuntime['salesforceQueryReadInterrupt'];
  clientProgramSalesforceQueryReadComplete: QueryRuntime['salesforceQueryReadComplete'];
  clientProgramSalesforceQueryReadRowCount: QueryRuntime['salesforceQueryReadRowCount'];
  clientProgramSalesforceQueryPageResponseSha256: QueryRuntime['salesforceQueryPageResponseSha256'];
  clientProgramSalesforceQueryPageRowCount: QueryRuntime['salesforceQueryPageRowCount'];
  clientProgramSalesforceRecheckReadProjection: QueryRuntime['salesforceRecheckReadProjection'];
  clientProgramSalesforceReadProjectionScopeMatches: QueryRuntime['salesforceReadProjectionScopeMatches'];
  clientProgramSalesforceQueryReadValueViolation: QueryRuntime['salesforceQueryReadValueViolation'];
}>;
type Provider = SiteOptions['salesforceMoon'];
type Host = ReturnType<typeof bindInstalledSourceConstruction>;
type Construction = Omit<Host, 'prepareNativeInput'> & SalesforceDeclarationConstruction;
type SiteSelection = Readonly<{authorization: Authorization; site: Site}>;
type SiteSetup = Readonly<{providerMoon: Provider; runtimeBundleCid: string;
  resolveSecret?: SiteOptions['resolveSecret']; openCredentialJournal?: SiteOptions['openCredentialJournal']}>;
type PublicationSetup = SiteSetup & SignalOptions & Readonly<{root: string; principalId: string; moon: unknown}>;
type Install = SiteSetup & Readonly<{moon: Runtime; construction: Construction}>;
type LoadAdapter = Readonly<{moon: Runtime; queryMoon: QueryRuntime; site: Site; authorization: Authorization;
  declaration: unknown; recover: SequenceOptions['recover']; discovery: ResourceDiscoveryHandler;
  resourceCatalog: object;
  construction: Construction; readerPolicy: readonly number[]; resources: readonly string[];
  generationCid: string; catalogCid: string; connectorId: string}>;
type Binding = Readonly<{catalog_cid: string; fields: readonly string[]}>;
type Prepared = Readonly<{checkedSource: Readonly<{requirementCid: string}>; physicalBinding: Binding}>;
type Preparation = SequenceOptions['preparedRead'] & Readonly<{prepared: Prepared;
  decision: Parameters<Site['admitCheckpointReadApproval']>[0];
  granted?: ReturnType<Site['admitCheckpointReadApproval']>}>;
type CurrentCapacity = Parameters<NonNullable<SequenceOptions['currentResponseCapacity']>>[0];
type RuntimeNames = 'namespaceId' | 'principal' | 'environment' | 'connectionRevision' | 'orgId' | 'siteKey' | 'instanceOrigin';
type CatalogLimitName = keyof typeof DEFAULT_SALESFORCE_CATALOG_LIMITS.describe;

export const INSTALLED_SALESFORCE_SOURCE_VERSION =
  'actql-installed-salesforce-source/0.1';
const profileKeys = Object.freeze(['accountConfigurationWire', 'connectorId',
  'publicationPath', 'resources', 'siteProfilePath', 'version']);
// One acquisition reads at most this many rows (the standard Host's checked
// requirement bound) over at most `maxPages` query pages.
const readLimits = Object.freeze({maxBytes: 4_000_000, maxNodes: 400_000,
  maxDepth: 32, maxRows: 2000, maxLocatorUnits: 2048, maxPages: 10,
  maxTotalRows: 100});
const declarationLimits = Object.freeze({maxBytes: 4_000_000,
  maxNodes: 400_000, maxDepth: 64});

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const cid = (value: unknown) => `sha256:${createHash('sha256')
  .update(JSON.stringify(value)).digest('hex')}`;
const names = /^[A-Za-z_][A-Za-z0-9_]{0,254}$/u;

// Check the Host profile's shape before anything is read or installed.
export function checkInstalledSalesforceSourceProfile(profile: ProfileInput) {
  if (profile === null || typeof profile !== 'object' ||
      Array.isArray(profile) ||
      Object.keys(profile).sort().join('\0') !== profileKeys.join('\0') ||
      profile.version !== INSTALLED_SALESFORCE_SOURCE_VERSION ||
      !text(profile.siteProfilePath) || !isAbsolute(profile.siteProfilePath) ||
      !text(profile.publicationPath) || !isAbsolute(profile.publicationPath) ||
      !text(profile.connectorId) || !text(profile.accountConfigurationWire) ||
      !Array.isArray(profile.resources) || profile.resources.length === 0 ||
      profile.resources.length > 200 ||
      !profile.resources.every(name => typeof name === 'string' &&
        names.test(name)) ||
      new Set(profile.resources).size !== profile.resources.length) {
    fail('InvalidInstalledSourceProfile');
  }
  return Object.freeze({...profile,
    resources: Object.freeze([...profile.resources])}) as Readonly<{accountConfigurationWire: string;
      connectorId: string; publicationPath: string; resources: readonly string[]; siteProfilePath: string;
      version: typeof INSTALLED_SALESFORCE_SOURCE_VERSION}>;
}

// The parts of this installation's identity: the Host profile with its
// account configuration as a document, the installed Site profile and the
// published generation. No credential value and no provider I/O.
export async function installedSalesforceSourceIdentityParts(profile: Readonly<{accountConfigurationWire: string}>,
  providerProfile: ProfileInput, read: ConfigRead, _entry: unknown, {configurationReader}:
    Readonly<{configurationReader?: SiteOptions['configurationReader']}> = {}) {
  const checkedProfile = checkInstalledSalesforceSourceProfile(providerProfile);
  const readers = captureConfigurationReaders(configurationReader, read,
    () => fail('InstalledConfigurationReaderUnavailable')) as ConfigReaders;
  const publication = await readPublicationFile(checkedProfile.publicationPath, readers.readText);
  return [
    {...profile, accountConfigurationWire: JSON.parse(
      profile.accountConfigurationWire)},
    await read(checkedProfile.siteProfilePath, {maxBytes: 8 * 1024 * 1024}),
    (readers.parseJsonText ?? JSON.parse)(publication.body),
  ];
}

async function openSite(profile: ReturnType<typeof checkInstalledSalesforceSourceProfile>, {root, principalId, moon,
  providerMoon: salesforceMoon, runtimeBundleCid, resolveSecret,
  openCredentialJournal}: PublicationSetup) {
  const authorization = await installSalesforceAuthorization({
    accountConfiguration: profile.accountConfigurationWire, principalId,
    root});
  const site = await loadInstalledSalesforceSite(profile.siteProfilePath, {
    commonMoon: moon, salesforceMoon, authorization, runtimeBundleCid,
    resolveSecret, openCredentialJournal});
  return {authorization, site};
}

// The explicit publication step for an installed Host profile: describe the
// profile's target Resources under the current metadata read decisions and
// replace the published generation. It is never run by a Host start.
export async function publishInstalledSalesforceSource(profile: ProfileInput, options: PublicationSetup) {
  const checkedProfile = checkInstalledSalesforceSourceProfile(profile);
  const {site} = await openSite(checkedProfile, options);
  let published;
  try {
    published = await publishSalesforceGeneration({site,
      path: checkedProfile.publicationPath,
      connectorId: checkedProfile.connectorId,
      resources: checkedProfile.resources, signal: options.signal});
  } catch (error) {
    throw retainSalesforceSiteCleanup(site, error);
  }
  releaseSalesforceSite(site);
  return published;
}

// The standard runtime's arguments reprojecting retained describe evidence.
function recoveryArguments(evidence: Evidence): RecoveryArgs {
  const binding = JSON.parse(evidence.observationJson).binding;
  const limits = evidence.describeLimits;
  return [evidence.observationJson, binding.run_invocation_cid,
    binding.dispatch_request_cid, binding.sync_occurrence, [...evidence.names],
    evidence.describeBodyBase64.map(value => value === null ? undefined
      : Buffer.from(value, 'base64')),
    [...evidence.outcomes],
    evidence.describeUseCids.map(value => value ?? undefined),
    evidence.describeResponseSha256.map(value => value ?? undefined),
    limits.maxBytes, limits.maxNodes, limits.maxDepth, limits.maxFields,
    limits.maxNameUnits, evidence.maxObservationBytes];
}

type MockCatalogRuntime = Pick<Runtime, 'clientProgramSalesforceSite' | 'clientProgramSalesforceRecoverObservation' |
  'clientProgramSalesforceObservationConstructionDimensions' | 'clientProgramRestoreSalesforceResourceInstallation' |
  'clientProgramSalesforceRowDeclaration'> & Readonly<{
    clientProgramSalesforceMockObservationMatches(observation: unknown, expected: string): boolean;
  }>;

export function preparePublishedSalesforceMockDeclaration(moon: MockCatalogRuntime,
    selection: Parameters<typeof projectSalesforcePublication>[0],
    construction: Readonly<{
      prepareNativeInput: OmitThisParameter<Host['prepareNativeInput']>;
      prepareNativeDeclaration: OmitThisParameter<Host['prepareNativeDeclaration']>;
    }>) {
  const target = projectSalesforcePublication(selection), generation = selection.generation!;
  const binding = generation.binding;
  const observed = construction.prepareNativeInput(Object.freeze({
    capacity: () => salesforceObservationConstructionCapacity(moon, {generation, siteBinding: binding, declarationLimits}),
    project() {
      const site = checked(moon.clientProgramSalesforceSite(binding.namespace_id, binding.principal,
        binding.environment, binding.connection_revision, binding.org_id, binding.site_key,
        binding.site_generation, binding.resource_origin));
      const observation = checked(moon.clientProgramSalesforceRecoverObservation(
        site, ...recoveryArguments(target.evidence), undefined));
      if (!moon.clientProgramSalesforceMockObservationMatches(observation, target.observationCid)) {
        fail('ForeignSalesforceNamedEvidence');
      }
      const dimensions = Object.freeze([...moon.clientProgramSalesforceObservationConstructionDimensions(observation)]);
      return Object.freeze({site, observation, dimensions});
    },
  })) as Readonly<{site: unknown; observation: unknown; dimensions: readonly unknown[]}>;
  return construction.prepareNativeDeclaration(Object.freeze({
    capacity: () => salesforceDeclarationConstructionCapacity(moon,
      {generation, siteBinding: binding, declarationLimits, dimensions: observed.dimensions, resourceCatalog: true}),
    project() {
      const installed = checked(moon.clientProgramRestoreSalesforceResourceInstallation(
        observed.site, observed.observation, target.connectorId, target.catalogCid,
        declarationLimits.maxBytes, declarationLimits.maxNodes, declarationLimits.maxDepth)) as
        Readonly<{declaration: object}>;
      return Object.freeze({declaration: checked(moon.clientProgramSalesforceRowDeclaration(installed.declaration))});
    },
  }));
}

// Provider codecs run in the checked Program's runtime. Only their typed
// page values are handed to the neutral row owner; no provider execution
// or capture state crosses runtimes.
function queryRuntime(moon: Runtime): QueryRuntime {
  const runtime = {
    salesforceBeginQueryRead: moon.clientProgramSalesforceBeginQueryRead,
    salesforceQueryReadNextPath: moon.clientProgramSalesforceQueryReadNextPath,
    salesforceQueryReadAcceptPage: moon.clientProgramSalesforceQueryReadAcceptPage,
    salesforceQueryReadAcknowledgePage: moon.clientProgramSalesforceQueryReadAcknowledgePage,
    salesforceQueryReadInterrupt: moon.clientProgramSalesforceQueryReadInterrupt,
    salesforceQueryReadComplete: moon.clientProgramSalesforceQueryReadComplete,
    salesforceQueryReadRowCount: moon.clientProgramSalesforceQueryReadRowCount,
    salesforceQueryPageResponseSha256: moon.clientProgramSalesforceQueryPageResponseSha256,
    salesforceQueryPageRowCount: moon.clientProgramSalesforceQueryPageRowCount,
    salesforceRecheckReadProjection: moon.clientProgramSalesforceRecheckReadProjection,
    salesforceReadProjectionScopeMatches: moon.clientProgramSalesforceReadProjectionScopeMatches,
    salesforceQueryReadValueViolation: moon.clientProgramSalesforceQueryReadValueViolation,
  };
  if (Object.values(runtime).some(entry => typeof entry !== 'function')) {
    fail('InvalidSalesforceSourceRuntime');
  }
  return Object.freeze(runtime);
}

// Load one installed Salesforce source. `baseEnvironmentWire` is the Host's
// base Check Environment; the published declaration and its evidence
// members are added to it.
export async function loadInstalledSalesforceSource(profile: ProfileInput, {moon,
  providerMoon: salesforceMoon, runtimeBundleCid, resolveSecret,
  openCredentialJournal, construction}: Install) {
  if (construction === undefined) fail('InstalledSourceInitializationUnavailable');
  const checkedProfile = checkInstalledSalesforceSourceProfile(profile);
  const queryMoon = queryRuntime(moon);
  const policyMethod = Object.getOwnPropertyDescriptor(moon, 'clientProgramInstalledSourceReaderPolicy');
  if (!policyMethod || !Object.hasOwn(policyMethod, 'value') || typeof policyMethod.value !== 'function') {
    fail('InstalledSourceReaderRuntimeUnavailable');
  }
  const policy = Reflect.apply(policyMethod.value, moon, []);
  if (!Array.isArray(policy) || policy.length !== 3 || policy.some(value =>
    !Number.isSafeInteger(value) || value < 1 || value > 2147483647)) fail('InstalledSourceReaderPolicyUnavailable');
  const readerPolicy = Object.freeze([...policy]);
  const runAcquisitionLimits = Object.freeze({maxBindings: readerPolicy[1], maxSecretBytes: readerPolicy[0]});
  const {authorization, site} = await construction.openSpecializedSite({
    authorizationConstructor: installSalesforceAuthorization,
    siteConstructor: loadInstalledSalesforceSite,
    siteArgument: checkedProfile.siteProfilePath,
    accountConfiguration: checkedProfile.accountConfigurationWire,
    siteOptions: {salesforceMoon, resolveSecret, openCredentialJournal, runAcquisitionLimits},
  }) as SiteSelection;
  const readers = construction.configurationReader as Required<ConfigReaders>;
  const {generation, generationCid} = await readSalesforcePublicationGeneration(
    checkedProfile.publicationPath, readers.readText, body => readers.parseJsonText(body));
  const loaded = restoreSalesforceGeneration({site, generation,
    connectorId: checkedProfile.connectorId, resources: checkedProfile.resources, construction});
  let declaration: unknown, recover: SequenceOptions['recover'] | undefined, siteHandle: unknown;
  const observed = construction.prepareNativeInput(Object.freeze({
    capacity: () => salesforceObservationConstructionCapacity(moon,
      {generation, siteBinding: site, declarationLimits}),
    project() {
      siteHandle = checked(moon.clientProgramSalesforceSite(
        site.namespaceId, site.principal, site.environment, site.connectionRevision,
        site.orgId, site.siteKey, site.siteGeneration, site.instanceOrigin));
      recover = (evidence, expectedRun) => checked(
        moon.clientProgramSalesforceRecoverObservation(siteHandle,
          ...recoveryArguments(evidence as Evidence), expectedRun as string | undefined));
      const observation = recover(loaded.declared.evidence, undefined);
      const dimensions = Object.freeze([...moon.clientProgramSalesforceObservationConstructionDimensions(observation)]);
      return Object.freeze({observation, dimensions});
    },
  }));
  const projected = construction.prepareNativeDeclaration(Object.freeze({
    capacity: () => salesforceDeclarationConstructionCapacity(moon,
      {generation, siteBinding: site, declarationLimits, dimensions: observed.dimensions, resourceCatalog: true}),
    project() {
      // This is the SAME Common observation; provider originals never cross
      // their distinct runtime's nominal declaration boundary.
      const installed = checked(moon.clientProgramRestoreSalesforceResourceInstallation(
        siteHandle, observed.observation, checkedProfile.connectorId, loaded.declared.catalog_cid,
        declarationLimits.maxBytes, declarationLimits.maxNodes, declarationLimits.maxDepth)) as
        Readonly<{declaration: object; discovery: object; resourceCatalog: object}>;
      declaration = installed.declaration;
      return Object.freeze({
        declaration: checked(moon.clientProgramSalesforceRowDeclaration(declaration)),
        discovery: installed.discovery,
        resourceCatalog: installed.resourceCatalog,
      });
    },
  }));
  const {discovery: observation, resourceCatalog} = projected as unknown as
    Readonly<{discovery: object; resourceCatalog: object}>;
  const discovery: ResourceDiscoveryHandler = async (input, visible) => {
    const {signal} = input.request;
    const reply = await moon.clientProgramDiscoverSalesforceResources(observation, input,
      async (resource, subjectCid) => {
        if (visible !== undefined && !visible(site.connection, resource)) return undefined;
        return site.authorization.authorize('acquisition',
          {connection: site.connection, resource, operation: 'read'}, {subjectCid, signal});
      },
      () => signal?.throwIfAborted(),
      async (decision, resource, fields, maxRows, maxBytes) => {
        const preview = await site.peek({decision, resource, fields, maxRows, maxBytes, signal});
        // A physical preview can outlive the Account that authorized its start.
        if (visible !== undefined && !visible(site.connection, resource)) fail('ResourcePeekDenied');
        return preview;
      });
    if (reply.kind === 'rethrow') throw reply.cause;
    if (reply.kind === 'refused') fail(reply.code, reply.cause);
    return reply.value;
  };
  return installedSalesforceAdapter({moon, queryMoon, site, authorization,
    declaration, recover: recover!, discovery, resourceCatalog, construction, readerPolicy, resources: checkedProfile.resources, generationCid,
    catalogCid: loaded.declared.catalog_cid, connectorId: checkedProfile.connectorId});
}

// Compatibility installation only. Original Salesforce identities and typed
// Describe/query codecs stay here; the shared Row Source owns every checked
// preparation, original acquisition, RowRun, capture and failure cleanup.
async function installedSalesforceAdapter({moon, queryMoon, site, authorization,
  declaration, recover, discovery, resourceCatalog, construction, readerPolicy, resources, generationCid,
  catalogCid, connectorId}: LoadAdapter) {
  const directReadIdentity = Object.freeze({
    input: 0,
    subject: (prepared: Prepared) => cid({version: 'actql-salesforce-acquisition-read/0.1',
      requirementCid: prepared.checkedSource.requirementCid,
      physicalBinding: prepared.physicalBinding}),
    attempt: (prepared: Prepared, nonce: string) => {
      const runInvocationCid = cid({version: 'actql-salesforce-acquisition/0.1',
        requirementCid: prepared.checkedSource.requirementCid, nonce});
      return Object.freeze({runInvocationCid, dispatchRequestCid: cid({
        version: 'actql-salesforce-acquisition-dispatch/0.1', runInvocationCid})});
    },
    useId: (nonce: string, index: number) => `${nonce}-query-${index}`,
  });
  // These are the existing codec bounds and original installed identity
  // lengths. The quote supplies representation backing, never read authority.
  // All twelve responses (two independent Describe + ten query pages) remain
  // with the SAME Reader through completion or failed-child retirement.
  const bindingUnits = ['namespaceId', 'principal', 'environment', 'connectionRevision', 'orgId',
    'siteKey', 'instanceOrigin'].reduce((units, name) => units + site[name as RuntimeNames].length, 0) +
    'salesforce'.length + 'salesforce/0.1'.length + 2 * 71 + 36 + '-recheck'.length;
  const resourceUnits = Math.max(...resources.map(name => name.length));
  // The original bounded declaration contains all possible selected API names.
  // Its wire bounds their target spelling; add the original immutable Site
  // strings and fixed target/CID keys with the same worst-case JSON escaping.
  const maxTargetBytes = 1024 + 6 * (declarationLimits.maxBytes + bindingUnits + resourceUnits);
  const readerLimits = Object.freeze({maxResponseBytes: readLimits.maxBytes,
    maxTotalResponseBytes: (readLimits.maxPages + 2) * readLimits.maxBytes,
    maxNodes: readLimits.maxNodes, maxDepth: readLimits.maxDepth,
    maxRows: readLimits.maxRows, maxTotalRows: readLimits.maxTotalRows,
    maxPages: readLimits.maxPages + 2, pageSize: readLimits.maxRows,
    maxCursorBytes: readLimits.maxLocatorUnits, maxIdentityBytes: readLimits.maxBytes,
    maxTargetBytes, maxValueNodes: readLimits.maxNodes, maxValueTextBytes: readLimits.maxBytes,
    maxRowsWireBytes: readLimits.maxBytes, maxRowsWireNodes: readLimits.maxNodes,
    maxRowsWireDepth: readLimits.maxDepth, maxSecretBytes: readerPolicy[0]});
  const capacityMethod = Object.getOwnPropertyDescriptor(moon, 'clientProgramInstalledSalesforceCurrentResponseCapacity');
  if (!capacityMethod || !Object.hasOwn(capacityMethod, 'value') || typeof capacityMethod.value !== 'function') {
    fail('InstalledSourceReaderRuntimeUnavailable');
  }
  const capacityArguments = Object.freeze([
    Object.freeze(installedJsonSourceReaderLimitNames.map(name => readerLimits[name])), readerPolicy[2], readerPolicy[0],
    Object.freeze(['maxBytes', 'maxNodes', 'maxDepth', 'maxFields', 'maxNameUnits'].map(
      name => DEFAULT_SALESFORCE_CATALOG_LIMITS.describe[name as CatalogLimitName])),
    DEFAULT_SALESFORCE_CATALOG_LIMITS.maxObservationBytes, bindingUnits, resourceUnits,
    readLimits.maxPages, site.apiVersion.length, 4096]);
  const currentResponseCapacity = ({metadataBytes, read, path = '', body,
    receivedBytes, responseCount}: Omit<CurrentCapacity, 'read'> & Partial<Pick<CurrentCapacity, 'read'>>) => checked(Reflect.apply(capacityMethod.value,
    moon, [...capacityArguments, metadataBytes, read, path, body,
      receivedBytes, responseCount]));
  // Fund one next physical body and fixed preflight controls. Received raw
  // originals grow from this same reader's actual counters, not maxTotal.
  const capacity = currentResponseCapacity({metadataBytes: 0,
    receivedBytes: 0n, responseCount: 0});
  const sequence = Object.freeze({operation: 'salesforce:query:read', maxUses: readLimits.maxPages,
    children: Object.freeze([Object.freeze({operation: 'salesforce:catalog:describe', maxUses: 2})])});
  const implementation = construction.sourceReaderImplementation({limits: readerLimits,
    columnCount: readerPolicy[2], readSequenceConstruction: Object.freeze({capacity,
      originalLimits: readLimits, sequence})});
  const providerReader = construction.createSourceReader({implementation,
    prepareReadSequence(input: Pick<SequenceOptions, 'preparedRead' | 'originalAuthorization'>) {
      return prepareSalesforceSourceReadSequence({moon, queryMoon, site, declaration, recover,
        preparedRead: input.preparedRead, originalAuthorization: input.originalAuthorization,
        limits: readLimits, currentResponseCapacity});
    }});
  const binding = installedSalesforceSiteBinding(site, connectorId);
  return construction.createRowSource({bindingCid: binding.bindingCid, providerReader,
    directReadIdentity, grantBeforeBegin: true,
    realizationKey: 'salesforce-acquired',
    publication: Object.freeze({generationCid, resourceCatalog, discovery}),
    publicationSurface: Object.freeze(['realizationKey', 'supportsRetainedRelationOutput',
      'connectorRegistration', 'connectorRevision', 'environmentWire', 'connectorBindings',
      'readAuthorization', 'sourceAccess', 'sourceReadAccesses', 'admitsSource',
      'ledgerCapacity', 'managedCaptureCapacity', 'managedWholeSourceCapacity',
      'managedEffectPlanSelection', 'ordinaryRecoveryBinding', 'prepare', 'open',
      'openPhysicalCapture', 'close']),
    originalSourceAccess: Object.freeze({authorization, connection: site.connection}),
    // These functions retain this same original Salesforce Site. The alias
    // selects its existing issuer; it does not create a second grant Owner.
    projectSite: () => Object.freeze({connection: site.connection,
      referenceCurrent: site.referenceCurrent,
      issueReadGrant: (request: Parameters<Site['issueGrant']>[0]) => site.issueGrant(request),
      admitCheckpointReadApproval: (decision: Preparation['decision']) => site.admitCheckpointReadApproval(decision)}),
    readOperation: 'salesforce:query:read',
    physicalTarget: (resource: string, fields: readonly string[]) => Object.freeze({
      version: 'actql-installed-salesforce-target/0.1',
      org_id: site.orgId, instance_origin: site.instanceOrigin,
      site_key: site.siteKey, site_generation: site.siteGeneration,
      connection_revision: site.connectionRevision, catalog_cid: catalogCid,
      resource, fields: Object.freeze([...fields])}),
    limits: Object.freeze({maxPages: readerLimits.maxPages,
      maxPageBytes: readLimits.maxBytes, maxPageRows: readLimits.maxRows,
      maxCaptureRows: readLimits.maxTotalRows}),
    prepareRead: async ({prepared, acquisition, wholeInput = false, decision, granted, resource,
      nonce, runInvocationCid, dispatchRequestCid, signal}: Preparation) => {
      const approval = decision.basis === 'resumed_approval' ? granted : undefined;
      if (approval !== undefined && (approval.resource !== resource ||
          approval.catalogCid !== prepared.physicalBinding.catalog_cid ||
          JSON.stringify(approval.fields) !==
            JSON.stringify(prepared.physicalBinding.fields))) {
        fail('SalesforceReadApprovalNotAdmitted');
      }
      // Pure original facts only. The SAME admitted RowRun precedes this
      // callback; both metadata reads execute inside its original Reader.
      return Object.freeze({acquisition, wholeInput, approval, resource, nonce,
        runInvocationCid, dispatchRequestCid, signal});
    }});
}
