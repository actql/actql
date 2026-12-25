import {composeInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {sourceAliasIdentityRow} from './source-alias-request.mjs';
import {captureSourceAliasConstruction,
  sourceAliasIdentityConstructionGeometry} from './source-alias-construction.mjs';
// The standard Host's installed source binding, selected by the Host
// profile's version from the installed connector table. Each installation
// adapter keeps its own physical I/O, grants and cleanup; the Host's Run,
// Checkpoint and dispatch owners stay the same for every adapter, and the
// Host never branches on a provider name: a connector enters the table by
// its own `connector-bundle.json` manifest (`installed-connectors.mjs`).
//
// An adapter provides:
// - `realizationKey`, `environmentWire` (the Check Environment of this
//   installation), `readAuthorization` ({accountConfiguration, context}, for
//   the Host's pre-acquisition Checkpoint) and `sourceAccess` (the base
//   access whose `authorization` a Checkpoint may wrap);
// - optionally `sourceReadAccesses`: one declared sourceRef and read tuple
//   per view for Check disclosure and plural Checkpoint authority. Its
//   acquisition still uses the installation-scoped `sourceAccess`;
// - `connectorRegistration`/`connectorRevision` when its manifest declares
//   them: the installed implementation's own identification, which must
//   equal the declaration;
// - `admitsSource(sourceRef)`: whether a checked source is this installation's;
// - `prepare({preparedProgram, preparedEffect, registry, values, fragment, ordered,
//   sourceAccess})`: the checked source, read tuple and physical binding an
//   approval covers, without provider I/O. Exactly one checked owner is given;
//   an Effect owner must not be rechecked as an Effect-free Program;
// - optionally `retainedCapture(prepared)`: the checked requirement and opaque
//   installed capacity for restoring that exact capture on the existing Run
//   ledger. This is custody preparation, not a read grant or provider replay;
// - `open({... , sourceAccess, signal, preparedSource})`: the acquisition. It
//   returns the captured source ({checkedSource, identity, logicalInput,
//   setup, capture, issueSourceEvidence, close}), which the dispatch owner
//   closes; on failure the adapter releases what it opened itself;
// - optionally `discovery` ({resources, inspectResource, peekResource}) and
//   `close()`.
import {createHash, randomUUID} from 'node:crypto';
import {isAbsolute, resolve} from 'node:path';
import {userInfo} from 'node:os';
import {installedHostRuntimeUrl as runtimeUrl, localStateRoot, prepareConnectorPublicationRoot}
  from './connector-publication-root.mjs';
import {canonicalJson, contentCid} from './local-account-config.mjs';
import {retainInstalledHostInitializationFailure, retainInstalledHostRuntimeFailure}
  from './installed-host-cleanup.mjs';
import {readSourceProfileJson, installedRuntimeBundleCid, captureConfigurationReaders,
  installedConfigurationByteLimit} from './source-profile-json.mjs';
import {retainInstalledHostServiceInstallation, installedSourceConfigurationReader, installedSourceEnvironmentConstructionReader, beginInstalledSourceInitialization, beginInstalledPublishedSourceInitialization, finishInstalledSourceInitialization, bindInstalledSourceConstruction, retainBoundInstalledSourceFailure, reserveInstalledSourceRuntimeIdentity, withInstalledSourceLoading} from './installed-host-services.mjs';
import {splitSourceAliasProfile} from './source-alias-publication.mjs';
import {checkHttpSourcePublicationProfile, createInstalledSourcePublicationRequests,
  publishHttpSourceDeclaration} from './installed-source-publication.mjs';
import {createInstalledSourceInventoryLoader, validPluralSourcePaths} from './installed-source-inventory.mjs';

import {installedConnectors} from '../connectors-builtin/installations.generated.mjs';
import {assertInstalledConnectorTable, installedBuiltinConnectorForProfile,
  installedConnectorForRegistration, installedConnectorForTable, installedSourceEffectAcquisition,
  loadInstalledConnectorModule, providerBundleUrl, verifyInstalledConnectorRegistration} from './installed-connectors.mjs';

import type {ConfigurationReader} from './source-alias-construction.mjs';
import type {InventoryMember, LoadOptions} from './installed-source-inventory.mjs';
import type {AdoptedSourceDocuments} from './installed-source-material-accounting.mjs';

type PublishSourceOptions = Parameters<typeof import('../../packages/local-node/index.d.ts').publishSource>[0];
type Installation = ReturnType<typeof installedConnectorForTable>;
type AdoptedSourceSelection = AdoptedSourceDocuments & Readonly<{registration: string}>;
type Constructor = ReturnType<typeof captureSourceAliasConstruction>;
type AliasProfile = ReturnType<typeof splitSourceAliasProfile>;
type QueryAliases = AliasProfile['queryAliases'];
type SnapshottedProfile = {
  queryAliases?: QueryAliases;
} & Record<string, unknown>;
type BoundSource = Parameters<typeof bindInstalledSourceConstruction>;
type ProfileConstruction = NonNullable<BoundSource[3]> & Readonly<{
  value: ProfileSnapshot;
  construct: <Value>(project: () => Value) => Value;
}>;
type ProfileSnapshot = Readonly<{profile: SnapshottedProfile}> & AliasProfile;
type AliasProfileRead = ProfileSnapshot & Readonly<{construction?: ProfileConstruction}>;
type CapturedReaders = ReturnType<typeof captureConfigurationReaders>;
type IdentityOptions = Readonly<{connectorTable?: unknown; configurationReader?: ConfigurationReader; moon?: unknown}>;
type CleanupFault = Readonly<{cleanupHandle?: unknown; cleanupPending?: unknown}> | null | undefined;
type PublicationFacts = Readonly<{path: string; revision: string; aliases: QueryAliases}>;
type PublishOptions = Pick<LoadOptions, 'root' | 'principalId' | 'runtimeUrl' | 'resolveSecret' | 'connectorTable'> &
  Readonly<{moon: unknown; signal?: AbortSignal}>;
type SourceCheck = Readonly<{connectorId?: unknown}>;

// Original adapters whose metadata generation was stable through installation.
// This is process-local custody, not a second catalog or a durable certificate.
const sourcePublications = new WeakMap<object, PublicationFacts>();

const {openSourcePublication, installedSourcePublicationRequestId, assertInstalledSourcePublicationRequest,
  observeInstalledSourcePublicationCurrent} = createInstalledSourcePublicationRequests(readProfile);
export {installedSourcePublicationRequestId, assertInstalledSourcePublicationRequest,
  observeInstalledSourcePublicationCurrent};

export function installedSourcePublicationFacts(source: unknown) {
  return source !== null && typeof source === 'object'
    ? sourcePublications.get(source) : undefined;
}

// Select the installed connector of a Host profile and load its
// installation module. An explicit table is complete, including built-ins;
// an unknown version is refused before any installation I/O.
function selectInstallationEntry(profile: unknown, connectorTable: unknown, moon: unknown, purpose?: 'publication') {
  return connectorTable === undefined
    ? installedBuiltinConnectorForProfile(installedConnectors, 'source', profile, moon, purpose)
    : installedConnectorForTable(connectorTable, 'source', profile);
}

// The Site binds its credential grants to the exact standard runtime this
// Host executes.

// Provider compilation and Site runtime binding are independent. A JS-only
// physical Source still binds credential grants to the actual Host runtime;
// it must not add a dummy provider bundle merely to receive that identity.
// A built-in binding without a Site or supplied runtime needs neither.
async function loadProviderMoon(entry: Installation) {
  const bundle = providerBundleUrl(entry);
  if (bundle !== undefined) return import(bundle.href);
}

async function providerRuntime(entry: Installation, runtimeUrl: unknown, readRuntimeIdentity = installedRuntimeBundleCid) {
  const providerMoon = await loadProviderMoon(entry);
  if (providerMoon === undefined) return runtimeUrl === undefined ? {}
    : {runtimeBundleCid: await readRuntimeIdentity(runtimeUrl)};
  return {providerMoon, runtimeBundleCid: await readRuntimeIdentity(runtimeUrl)};
}

// A connected embedded Host keeps one installed source for its lifetime.
// Compare its full published generation and Site binding on later connects,
// without reading a credential value or probing the provider.
export async function installedSourceIdentity(path: unknown, {connectorTable, configurationReader, moon}: IdentityOptions = {}) {
  if (typeof path !== 'string' || !isAbsolute(path)) {
    throw new TypeError('InvalidInstalledSourceProfilePath');
  }
  const construct = captureSourceAliasConstruction(configurationReader!, moon);
  const readers = captureConfigurationReaders(configurationReader, undefined,
    () => {throw new TypeError('InstalledConfigurationReaderUnavailable');});
  return identityFromAliasProfile(await readAliasProfile(path, readers, configurationReader),
    {connectorTable, configurationReader, moon}, readers.readJson, construct);
}

async function identityFromAliasProfile({profile, providerProfile, queryAliases}: ProfileSnapshot,
  {connectorTable, configurationReader, moon}: IdentityOptions, read: unknown, construct: Constructor, optional = false) {
  // Omission and an explicitly empty alias publication have the same meaning.
  if (queryAliases.length === 0) delete profile.queryAliases;
  let parts: unknown;
  try {
    const entry = await selectInstallationEntry(profile, connectorTable, moon);
    const module = await loadInstalledConnectorModule(entry);
    parts = await module.identityParts(profile, providerProfile, read, entry,
      {configurationReader, loadProvider: () => loadProviderMoon(entry)});
  } catch (cause) {
    if (!optional || (cause as CleanupFault)?.cleanupHandle !== undefined || (cause as CleanupFault)?.cleanupPending === true) throw cause;
    return undefined;
  }
  // A funding refusal is not optional missing metadata. Keep the unchanged
  // cause outside the namespace observation's recoverable metadata catch.
  return constructAliasIdentity(construct, parts, queryAliases);
}

// The retained original wire selects the complete parse/snapshot demand before
// either constructor runs. No mutable parsed request crosses a quote callback.
async function readAliasProfile(path: string, readers: CapturedReaders,
  configurationReader: ConfigurationReader | undefined): Promise<AliasProfileRead> {
  // Standalone diagnostics retain their historical read/parse/close ordering.
  // They have no installed material to fund and cannot impersonate its reader.
  if (configurationReader === undefined) return snapshotAliasProfile(await (readers.readJson as (path: string) => unknown)(path));
  const wire = await readers.readText(path, {maxBytes: installedConfigurationByteLimit}) as string;
  const construction = (readers as {prepareProfile?: (wire: string, snapshot: () => ProfileSnapshot) => ProfileConstruction})
    .prepareProfile!(wire, () => snapshotAliasProfile(JSON.parse(wire)));
  return Object.freeze({...construction.value, construction});
}

function snapshotAliasProfile(profile: unknown): ProfileSnapshot {
  const split = splitSourceAliasProfile(profile);
  // Identity providers borrow the same immutable request DATA. The parsed
  // caller tree is never left as an unfrozen alias behind a quote callback.
  if (Object.hasOwn(profile as object, 'queryAliases')) (profile as SnapshottedProfile).queryAliases = split.queryAliases;
  return Object.freeze({profile: profile as SnapshottedProfile, ...split});
}

function constructAliasIdentity(construct: Constructor, parts: unknown, aliases: QueryAliases) {
  if (aliases.length === 0) return sourceIdentityFromParts(parts, aliases);
  return construct(sourceAliasIdentityConstructionGeometry(aliases), () => Object.freeze({
    identity: sourceIdentityFromParts(parts, aliases),
  })).identity;
}

function sourceIdentityFromParts(parts: unknown, queryAliases: QueryAliases) {
  if (!Array.isArray(parts) || parts.length === 0) {
    throw new TypeError('InvalidInstalledSourceProfile');
  }
  const hash = createHash('sha256');
  for (const part of parts) {
    const canonical = canonicalJson(part);
    hash.update(String(Buffer.byteLength(canonical)));
    hash.update('\0');
    hash.update(canonical);
  }
  if (queryAliases.length !== 0) {
    // Query alias names and Source references are semantic values. Keep their
    // exact spelling outside the configuration canonicalizer's NFC domain.
    // Fixed member order avoids treating JSON object key order as a change.
    const exact = JSON.stringify(['actql-installed-query-alias-generation/0.1',
      queryAliases.map(sourceAliasIdentityRow)]);
    hash.update(String(Buffer.byteLength(exact)));
    hash.update('\0');
    hash.update(exact);
  }
  return `sha256:${hash.digest('hex')}`;
}


async function readProfile<Profile = unknown>(path: unknown,
  read: (path: string) => Promise<Profile> = readSourceProfileJson as (path: string) => Promise<Profile>) {
  if (typeof path !== 'string' || !isAbsolute(path)) {
    throw new TypeError('InvalidInstalledSourceProfilePath');
  }
  try { return await read(path); }
  catch (cause) {
    const failure = Object.assign(new TypeError('InvalidInstalledSourceProfile',
      {cause}), {code: 'InvalidInstalledSourceProfile'});
    if ((cause as CleanupFault)?.cleanupHandle !== undefined) {
      Object.assign(failure, {cleanupHandle: (cause as NonNullable<CleanupFault>).cleanupHandle,
        cleanupPending: (cause as NonNullable<CleanupFault>).cleanupPending});
    }
    throw failure;
  }
}

// Publish the installed source's declaration for a Host state directory
// (the embedded Local Host's by default) from its source profile
// (`ACTQL_LOCAL_SOURCE_PROFILE` by default). This is the explicit step a Host
// start restores without provider I/O.
export async function publishInstalledSource({sourceProfilePath, directory,
  resolveSourceSecret, signal, connectorTable}: PublishSourceOptions = {}) {
  if (connectorTable !== undefined) assertInstalledConnectorTable(connectorTable);
  const root = directory === undefined ? localStateRoot() : resolve(directory);
  const principalId = userInfo().username;
  const profilePath = sourceProfilePath ?? process.env.ACTQL_LOCAL_SOURCE_PROFILE;
  const moon = await prepareConnectorPublicationRoot(root, profilePath);
  return publishInstalledSourceProfile(
    profilePath, {root,
      principalId, moon, runtimeUrl,
      resolveSecret: resolveSourceSecret, signal, connectorTable});
}

// The explicit publication step of an installed source whose connector has
// one (a Salesforce source publishes its targeted declaration). A Host start
// never runs it; it uses the same state root and principal the Host will.
export async function publishInstalledSourceProfile(path: unknown, {root, principalId,
  moon, runtimeUrl, resolveSecret, signal, connectorTable}: PublishOptions) {
  const {request, run, retire} = openSourcePublication(path, randomUUID(), moon, signal);
  try {
    const result = await run(async () => {
      const profile = await readProfile(path);
      // Retain the original before the connector receives its own profile.
      const profileWire = JSON.stringify(profile);
      const entry = await selectInstallationEntry(profile, connectorTable, moon, 'publication');
      if (entry.source === undefined) {
        const checked = checkHttpSourcePublicationProfile(splitSourceAliasProfile(profile).providerProfile);
        const runtime = await providerRuntime(entry, runtimeUrl);
        const originals = Object.freeze({root, principalId, moon,
          installation: entry, profile: checked, resolveSecret, ...runtime});
        return {profileWire, binding: {originals, async publish() {
          signal?.throwIfAborted();
          const result = await publishHttpSourceDeclaration(checked, {...originals, signal,
            beforeSend: () => assertInstalledSourcePublicationRequest(request, originals)});
          return result.publication;
        }}};
      }
      const module = await loadInstalledConnectorModule(entry, 'publication');
      const publish = module.publish, check = module.check;
      if (publish === undefined) {
        throw Object.assign(new TypeError('InstalledSourcePublicationUnsupported'),
          {code: 'InstalledSourcePublicationUnsupported'});
      }
      const checked = Reflect.apply(check, module,
        [splitSourceAliasProfile(profile).providerProfile, moon]);
      const runtime = await providerRuntime(entry, runtimeUrl);
      const originals = Object.freeze({root, principalId, moon,
        installation: entry, profile: checked, resolveSecret, ...runtime});
      return {profileWire, binding: {originals, async publish() {
        signal?.throwIfAborted();
        return Reflect.apply(publish, module, [checked,
          {root, principalId, moon, resolveSecret, signal, installation: entry,
            ...runtime, publicationRequest: request}]);
      }}};
    });
    retire();
    return result;
  } catch (cause) {
    // Admission is closed. Keep the exact request through physical cleanup.
    throw retainInstalledHostRuntimeFailure(cause, retire);
  }
}

// Load the Host's installed source from `path`, or none. An unknown version
// or an invalid profile is refused before any provider or Site I/O. Only the
// selected connector's module and provider bundle are loaded.
export function loadInstalledSource(selection: string | AdoptedSourceSelection, options: LoadOptions): Promise<InventoryMember>;
export function loadInstalledSource(selection: string | AdoptedSourceSelection | undefined, options: LoadOptions): Promise<InventoryMember | undefined>;
export async function loadInstalledSource(selection: string | AdoptedSourceSelection | undefined, {root, principalId, moon,
  runtimeUrl, readRuntimeIdentity, baseEnvironmentWire, resolveSecret, connectorTable, installationServices}: LoadOptions) {
  if (selection === undefined) return undefined;
  return withInstalledSourceLoading(installationServices, () => loadInstalledSourceMember(selection,
    {root, principalId, moon, runtimeUrl, readRuntimeIdentity, baseEnvironmentWire, resolveSecret, connectorTable, installationServices}),
    typeof selection === 'string' ? undefined : selection);
}

async function loadInstalledSourceMember(selection: string | AdoptedSourceSelection, {root, principalId, moon,
  runtimeUrl, readRuntimeIdentity, baseEnvironmentWire, resolveSecret, connectorTable, installationServices}: LoadOptions): Promise<InventoryMember> {
  // The original initial reservation precedes shared profile parsing and
  // identity metadata reads, not merely the selected provider's load call.
  const configurationReader = installationServices === undefined ? undefined
    : installedSourceConfigurationReader(installationServices);
  const construct = captureSourceAliasConstruction(configurationReader!, moon);
  const readers = captureConfigurationReaders(configurationReader, undefined,
    () => {throw new TypeError('InstalledConfigurationReaderUnavailable');});
  const read = readers.readJson;
  let profileOriginal: AliasProfileRead;
  if (typeof selection === 'string') {
    profileOriginal = await readProfile(selection,
      selected => readAliasProfile(selected, readers, configurationReader));
  } else {
    if (configurationReader === undefined) throw new TypeError('InstalledConfigurationReaderUnavailable');
    const construction = configurationReader.readAdoptedProfile(
      wire => snapshotAliasProfile(JSON.parse(wire)), value => value.profile.siteProfilePath,
      value => value.profile.publicationPath);
    profileOriginal = Object.freeze({...construction.value, construction: construction as ProfileConstruction});
  }
  const {profile, providerProfile, queryAliases, construction} = profileOriginal;
  const entry = typeof selection === 'string'
    ? await selectInstallationEntry(profile, connectorTable, moon)
    : installedConnectorForRegistration(installedConnectors, 'source', selection.registration);
  const module = await loadInstalledConnectorModule(entry);
  const checked = (construction === undefined ? module.check(providerProfile, moon)
    : construction.construct(() => module.check(providerProfile, moon))) as SourceCheck;
  let identityParts: unknown, publicationRevision: string | undefined;
  if (typeof selection === 'string') {
    try {
      // Absolute-path profiles still need the legacy publication-generation observation.
      const identityProfile = {...profile};
      if (queryAliases.length === 0) delete identityProfile.queryAliases;
      identityParts = await module.identityParts(
        identityProfile, providerProfile, read, entry, {configurationReader, loadProvider: () => loadProviderMoon(entry)});
    } catch (cause) {
      if ((cause as CleanupFault)?.cleanupHandle !== undefined || (cause as CleanupFault)?.cleanupPending === true) throw cause;
      // Usable positive installation metadata alone cannot prove completeness.
    }
  }
  if (identityParts !== undefined) {
    publicationRevision = constructAliasIdentity(construct, identityParts, queryAliases);
  }
  const observeRuntime = readRuntimeIdentity ?? (installationServices === undefined ? undefined
    : reserveInstalledSourceRuntimeIdentity(installationServices));
  const runtime = await providerRuntime(entry, runtimeUrl, observeRuntime);
  retainInstalledHostServiceInstallation(installationServices, entry, runtime.runtimeBundleCid);
  const publication = installationServices === undefined ? undefined : module.publishedEnvironment?.(checked);
  const sourceInitialization = installationServices === undefined ? undefined
    : publication === undefined
      ? beginInstalledSourceInitialization(installationServices, entry, checked.connectorId, baseEnvironmentWire)
      : beginInstalledPublishedSourceInitialization(installationServices, entry,
        publication.sourceRef, publication.wire, baseEnvironmentWire);
  let adapter: InventoryMember | undefined;
  try {
    adapter = await module.load(checked, {root, principalId, moon,
      baseEnvironmentWire, resolveSecret, installation: entry, installationServices,
      sourceInitialization, configurationReader,
      construction: sourceInitialization === undefined ? undefined
        : bindInstalledSourceConstruction(installationServices as BoundSource[0],
          sourceInitialization, checked, construction), ...runtime}) as InventoryMember;
    verifyInstalledConnectorRegistration(entry, adapter);
    const source = Object.freeze({...adapter, queryAliases,
      effectAcquisition: installedSourceEffectAcquisition(entry),
    });
    if (typeof selection !== 'string') {
      selection.current();
    } else if (publicationRevision !== undefined) {
      let current;
      if (configurationReader === undefined) {
        // Preserve the standalone diagnostic's historical optional reread.
        try { current = await installedSourceIdentity(selection, {connectorTable, moon}); }
        catch (cause) {
          if ((cause as CleanupFault)?.cleanupHandle !== undefined || (cause as CleanupFault)?.cleanupPending === true) throw cause;
        }
      } else {
        // Managed profile construction is funded before optional identity
        // metadata observation. Its quote/parse/snapshot/hash refusal must
        // propagate unchanged, including an undefined or null thrown cause.
        const currentProfile = await readAliasProfile(selection, readers, configurationReader);
        current = await identityFromAliasProfile(currentProfile,
          {connectorTable, configurationReader, moon}, read, construct, true);
      }
      if (current === publicationRevision) {
        sourcePublications.set(source, Object.freeze({path: selection,
          revision: publicationRevision, aliases: queryAliases}));
      }
    }
    finishInstalledSourceInitialization(sourceInitialization, adapter);
    return source;
  } catch (cause) {
    // The caller cannot own an adapter until validation returns it.
    // Without a bound context, this initializer retains the exact adapter
    // returned by its selected loader. Bound construction keeps its own
    // registered originals; a returned foreign value cannot replace them.
    const failure = sourceInitialization === undefined
      ? await retainInstalledHostInitializationFailure(cause, {sourceProfile: adapter})
      : await retainBoundInstalledSourceFailure(sourceInitialization, cause, adapter);
    finishInstalledSourceInitialization(sourceInitialization, adapter, failure, true);
    throw failure;
  }
}

export {installedSourceReadAccesses, installedSourceReadBindings, installedSourcePaths,
  prepareInstalledSourceCheckpointInventory, installedSourceFor} from './installed-source-inventory.mjs';
export const loadInstalledSources = createInstalledSourceInventoryLoader<string>({
  loadInstalledSource, installedSourceConfigurationReader, installedSourceEnvironmentConstructionReader,
  validatePlural: validPluralSourcePaths,
});
export const loadAdoptedInstalledSources = createInstalledSourceInventoryLoader<AdoptedSourceSelection>({
  loadInstalledSource, installedSourceConfigurationReader, installedSourceEnvironmentConstructionReader,
});
