// Explicit publication and bounded resource discovery from the installed
// Salesforce Site. Run acquisition is owned by the common HTTP Source.
import {isAbsolute} from 'node:path';
import {checked} from '../../../host-common/runtime-result.mjs';
import {captureConfigurationReaders} from '../../../host-node/source-profile-json.mjs';
import {salesforceObservationConstructionCapacity, salesforceDeclarationConstructionCapacity}
  from './salesforce-initialization-construction.mjs';
import {installSalesforceAuthorization, installedSalesforceSiteBinding,
  loadInstalledSalesforceSite, releaseSalesforceSite,
  retainSalesforceSiteCleanup} from
  './installed-salesforce-site.mjs';
import {publishSalesforceGeneration, readPublicationFile,
  projectSalesforcePublication} from './salesforce-publication.mjs';

import type {bindInstalledSourceConstruction} from '../../../host-node/installed-host-services.mjs';
import type {ResourceDiscoveryHandler, ResourceDiscoveryRequest} from '../../../host-node/in-process-client.mjs';
import type {SalesforceDeclarationConstruction, SalesforceSiteDeclaration} from './installed-salesforce-site.mjs';

type ProfileInput = Readonly<{accountConfigurationWire?: unknown; connectorId?: unknown; limits?: unknown;
  metadataResources?: unknown; publicationPath?: unknown; resources?: unknown; siteProfilePath?: unknown; version?: unknown}>;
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
type Peek = NonNullable<Parameters<Site['peek']>[0]>;
type DiscoveryReply = Readonly<
  {kind: 'reply'; value: object} |
  {kind: 'refused'; code: string; cause?: unknown} |
  {kind: 'rethrow'; cause: unknown}>;
type Runtime = Readonly<{
  clientProgramDiscoverSalesforceResources(catalog: object, request: ResourceDiscoveryRequest,
    authorize: (resource: string, subjectCid: string) => ReturnType<Authorization['authorize']>,
    visible: (resource: string) => boolean, current: () => void,
    peek: (decision: Peek['decision'], resource: string, fields: Peek['fields'], maxRows: number,
      maxBytes: number) => ReturnType<Site['peek']>): Promise<DiscoveryReply>;
  clientProgramSalesforceSite(namespace: string, principal: string, environment: string,
    revision: string, org: string, key: string, generation: number, origin: string): unknown;
  clientProgramSalesforceRecoverObservation(site: unknown, ...args: [...recovery: RecoveryArgs,
    expectedRun: string | undefined]): unknown;
  clientProgramSalesforceObservationConstructionDimensions(observation: unknown): readonly unknown[];
  clientProgramSalesforceMockObservationMatches(observation: unknown, expected: string): boolean;
  clientProgramRestoreSalesforceResourceInstallation(site: unknown, observation: unknown, connector: string,
    catalogCid: string, bytes: number, nodes: number, depth: number): unknown;
  clientProgramSalesforceRowDeclaration(declaration: unknown): unknown;
}>;
type Provider = SiteOptions['salesforceMoon'];
type Host = ReturnType<typeof bindInstalledSourceConstruction>;
type Construction = Omit<Host, 'prepareNativeInput'> & SalesforceDeclarationConstruction;
type SiteSelection = Readonly<{authorization: Authorization; site: Site}>;
type SiteSetup = Readonly<{providerMoon: Provider; runtimeBundleCid: string;
  resolveSecret?: SiteOptions['resolveSecret']; openCredentialJournal?: SiteOptions['openCredentialJournal']}>;
type PublicationSetup = SiteSetup & SignalOptions & Readonly<{root: string; principalId: string; moon: unknown}>;
type Install = SiteSetup & Readonly<{moon: Runtime; construction: Construction}>;
export const INSTALLED_SALESFORCE_SOURCE_VERSION =
  'actql-installed-salesforce-source/0.1';
const profileKeys = Object.freeze(['accountConfigurationWire', 'connectorId', 'metadataResources',
  'publicationPath', 'resources', 'siteProfilePath', 'version']);
const record = (value: unknown): value is Readonly<Record<string, unknown>> =>
  value !== null && typeof value === 'object' && !Array.isArray(value);
const declarationLimits = Object.freeze({maxBytes: 4_000_000,
  maxNodes: 400_000, maxDepth: 64});

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const names = /^[A-Za-z_][A-Za-z0-9_]{0,254}$/u;

// Check the Host profile's shape before anything is read or installed.
export function checkInstalledSalesforceSourceProfile(profile: ProfileInput) {
  if (profile === null || typeof profile !== 'object' ||
      Array.isArray(profile) ||
      Object.keys(profile).filter(key => key !== 'limits').sort().join('\0') !== profileKeys.join('\0') ||
      (Object.hasOwn(profile, 'limits') && !record(profile.limits)) || !record(profile.metadataResources) ||
      Object.keys(profile.metadataResources).length !== 0 ||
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

// Borrow the same adopted Site that owns publication and the one-page preview.
export async function loadInstalledSalesforceSource(profile: ProfileInput, {moon,
  providerMoon: salesforceMoon, runtimeBundleCid, resolveSecret,
  openCredentialJournal, construction}: Install) {
  if (construction === undefined) fail('InstalledSourceInitializationUnavailable');
  const checkedProfile = checkInstalledSalesforceSourceProfile(profile);
  const {authorization, site} = await construction.openSpecializedSite({
    authorizationConstructor: installSalesforceAuthorization,
    siteConstructor: loadInstalledSalesforceSite,
    siteArgument: checkedProfile.siteProfilePath,
    accountConfiguration: checkedProfile.accountConfigurationWire,
    siteOptions: {salesforceMoon, resolveSecret, openCredentialJournal},
  }) as SiteSelection;
  const readers = construction.configurationReader as Required<ConfigReaders>;
  const publication = await readPublicationFile(checkedProfile.publicationPath, readers.readText);
  const generationCid = publication.generationCid;
  const generation = readers.parseJsonText(publication.body) as Parameters<typeof projectSalesforcePublication>[0]['generation'];
  const target = projectSalesforcePublication({generation,
    connectorId: checkedProfile.connectorId, resources: checkedProfile.resources});
  const observed = construction.prepareNativeInput(Object.freeze({
    capacity: () => salesforceObservationConstructionCapacity(moon,
      {generation, siteBinding: site, declarationLimits}),
    project() {
      const siteHandle = checked(moon.clientProgramSalesforceSite(
        site.namespaceId, site.principal, site.environment, site.connectionRevision,
        site.orgId, site.siteKey, site.siteGeneration, site.apiOrigin));
      const observation = checked(moon.clientProgramSalesforceRecoverObservation(siteHandle,
        ...recoveryArguments(target.evidence), undefined));
      if (!moon.clientProgramSalesforceMockObservationMatches(observation, target.observationCid)) {
        fail('ForeignSalesforceNamedEvidence');
      }
      const dimensions = Object.freeze([...moon.clientProgramSalesforceObservationConstructionDimensions(observation)]);
      return Object.freeze({siteHandle, observation, dimensions});
    },
  }));
  const projected = construction.prepareNativeDeclaration(Object.freeze({
    capacity: () => salesforceDeclarationConstructionCapacity(moon,
      {generation, siteBinding: site, declarationLimits, dimensions: observed.dimensions, resourceCatalog: true}),
    project() {
      // This is the SAME Common observation; provider originals never cross
      // their distinct runtime's nominal declaration boundary.
      const installed = checked(moon.clientProgramRestoreSalesforceResourceInstallation(
        observed.siteHandle, observed.observation, checkedProfile.connectorId, target.catalogCid,
        declarationLimits.maxBytes, declarationLimits.maxNodes, declarationLimits.maxDepth)) as
        Readonly<{declaration: object; discovery: object; resourceCatalog: object}>;
      return Object.freeze({
        declaration: checked(moon.clientProgramSalesforceRowDeclaration(installed.declaration)),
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
      (resource, subjectCid) => site.authorization.authorize('acquisition',
        {connection: site.connection, resource, operation: 'read'}, {subjectCid, signal}),
      resource => visible?.(site.connection, resource) ?? true,
      () => signal?.throwIfAborted(),
      (decision, resource, fields, maxRows, maxBytes) =>
        site.peek({decision, resource, fields, maxRows, maxBytes, signal}));
    if (reply.kind === 'rethrow') throw reply.cause;
    if (reply.kind === 'refused') fail(reply.code, reply.cause);
    return reply.value;
  };
  const {bindingCid} = installedSalesforceSiteBinding(site, checkedProfile.connectorId);
  return construction.createResourceDiscovery({
    realizationKey: 'salesforce-acquired', bindingCid, generationCid, resourceCatalog, discovery,
  });
}
