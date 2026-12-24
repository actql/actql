// Explicit publication of one installed Salesforce Site's declaration. A
// publish describes exactly the target Resources (each under its own metadata
// read decision) and saves the Catalog identity, the observation and its
// retained describe evidence as one generation, replaced atomically. A Host
// start restores the generation without credential or provider I/O; it is
// refused for another connection, principal, Site generation or connector.
// A restored generation is not current authority: every read is decided again.
import {createHash, randomBytes} from 'node:crypto';
import {open, rename, rm} from 'node:fs/promises';
import {dirname, isAbsolute, join} from 'node:path';
import {canonicalJson, contentCid} from
  '../../../host-node/local-account-config.mjs';
import {readBoundedConfigurationText} from '../../../host-node/source-profile-json.mjs';
import {observeInstalledSalesforcePublicationCurrent, recoverSalesforceCatalogData,
  withInstalledSalesforceDeclarationOriginals} from './installed-salesforce-site.mjs';

import type {recoverNamedSalesforceObservation} from '../site/salesforce-named-describe.mjs';
import type {ObservationBinding, SalesforceDeclarationConstruction, SalesforcePublicationSite as Site,
  SalesforceSiteDeclaration as Declared, SalesforceSiteOriginals as SiteFacts} from './installed-salesforce-site.mjs';

type NamedEvidence = Parameters<typeof recoverNamedSalesforceObservation>[0]['evidence'];
type PublishedFacts = SiteFacts & Readonly<{generationText: string; generationCid: string}>;
type Targets = Readonly<{connectorId: string; resources: readonly string[]; signal?: AbortSignal}>;
type Observe = Targets & Readonly<{site: Site; retainPublicationOriginals?: boolean}>;
type Publish = Targets & Readonly<{site: Site; path: string}>;
type PublishedTargets = Pick<Targets, 'connectorId' | 'resources'> &
  Readonly<{generation: PublicationGeneration | null}>;
type Restore = PublishedTargets & Readonly<{site: Site; construction?: SalesforceDeclarationConstruction}>;
type PublicationGeneration = Readonly<{
  version: typeof SALESFORCE_PUBLICATION_VERSION; binding: ObservationBinding; catalog_cid: string;
  complete: false; connector_id: string; evidence: NamedEvidence; observation_cid: string;
  resource_states: readonly Readonly<{name: string; state: string}>[]; resources: readonly string[];
}>;
type ReadText = (path: string, options: Readonly<{maxBytes: number}>) => string | PromiseLike<string>;
type PublicationFailure = Readonly<{code?: unknown; message?: unknown;
  cleanupHandle?: unknown; cleanupPending?: unknown}>;
type CheckBase = Record<string, unknown> & Readonly<{
  version: unknown; mapping_contracts?: readonly unknown[]; connector_catalogs: readonly unknown[];
  schema_snapshots: readonly unknown[]; connector_capabilities: readonly unknown[];
}>;

export const SALESFORCE_PUBLICATION_VERSION =
  'actql-salesforce-publication/0.1';
const keys = Object.freeze(['binding', 'catalog_cid', 'complete',
  'connector_id', 'evidence', 'observation_cid', 'resource_states',
  'resources', 'version']);
const outcomeNames = Object.freeze(new Map([[1, 'described'],
  [2, 'permission_denied'], [3, 'rate_limited'], [4, 'provider_unavailable'],
  [5, 'transport_interrupted'], [6, 'invalid_metadata'], [7, 'cancelled'],
  [8, 'not_found']]));
const maxGenerationBytes = 16_000_000;
// Only an original live generation gets this correspondence. Reading a saved
// file and restoring a Catalog never registers or reconstructs it.
const liveGenerations = new WeakMap<Declared, Readonly<{site: Site; body: string}>>();

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  const failure = Object.assign(new Error(code, {cause}), {code});
  if ((cause as PublicationFailure | null | undefined)?.cleanupHandle !== undefined) {
    Object.assign(failure, {cleanupHandle: (cause as PublicationFailure).cleanupHandle,
      cleanupPending: (cause as PublicationFailure).cleanupPending});
  }
  throw failure;
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
// The generation is stored as the exact JSON text it was published as (the
// retained provider bytes are not renormalized) and identified by it.
const bytesCid = (body: string) => `sha256:${createHash('sha256').update(body, 'utf8')
  .digest('hex')}`;

function targetSet(connectorId: string, resources: readonly string[]) {
  if (!text(connectorId) || !Array.isArray(resources) ||
      resources.length === 0 || !resources.every(text) ||
      new Set(resources).size !== resources.length) {
    fail('InvalidSalesforcePublication');
  }
  return [...resources];
}

// Replace `path` with `body` so a reader sees the previous or the new
// generation, never a mixture.
export async function replacePublicationFile(path: string, body: string) {
  if (Buffer.byteLength(body, 'utf8') > maxGenerationBytes) {
    fail('SalesforcePublicationTooLarge');
  }
  const temporary = join(dirname(path),
    `.${randomBytes(8).toString('hex')}.publication.tmp`);
  const file = await open(temporary, 'wx', 0o600);
  try {
    await file.writeFile(body, 'utf8');
    await file.sync();
  } finally {
    await file.close();
  }
  try {
    await rename(temporary, path);
  } catch (error) {
    await rm(temporary, {force: true});
    throw error;
  }
  const directory = await open(dirname(path), 'r');
  try { await directory.sync(); }
  finally { await directory.close(); }
}

// The exact published text at `path` and its identity. A missing file is
// `SalesforcePublicationMissing`; nothing is repaired or regenerated.
export async function readPublicationFile(path: string, readText: ReadText = readBoundedConfigurationText) {
  if (typeof path !== 'string' || !isAbsolute(path)) {
    fail('InvalidSalesforcePublication');
  }
  let body: string;
  try { body = await readText(path, {maxBytes: maxGenerationBytes}); }
  catch (error) {
    if ((error as PublicationFailure | null | undefined)?.code === 'ENOENT') fail('SalesforcePublicationMissing', error);
    if ((error as PublicationFailure | null | undefined)?.message === 'InvalidInstalledSourceProfile') {
      fail('InvalidSalesforcePublication', error);
    }
    throw error;
  }
  // The bounded raw read does not replace the original decoded-text ceiling:
  // UTF8 replacement decoding can expand the exact text used for its identity.
  if (Buffer.byteLength(body, 'utf8') > maxGenerationBytes) {
    fail('InvalidSalesforcePublication');
  }
  return Object.freeze({body, generationCid: bytesCid(body)});
}

export async function readSalesforcePublicationGeneration(path: string, readText: ReadText,
    parse: (body: string) => unknown) {
  const {body, generationCid} = await readPublicationFile(path, readText);
  const generation = parse(body) as PublicationGeneration | null;
  if (JSON.stringify(generation) !== body) fail('InvalidSalesforcePublication');
  return Object.freeze({generation, generationCid});
}

// Describe the target Resources as the Site's generation, without
// publishing it. A denied Resource refuses the whole generation before any
// provider I/O; an interrupted describe yields nothing.
export async function describeSalesforceGeneration({site, connectorId,
  resources, signal, retainPublicationOriginals = false}: Observe) {
  if (typeof site?.declareCatalog !== 'function' ||
      typeof retainPublicationOriginals !== 'boolean') {
    fail('InvalidSalesforcePublication');
  }
  const targets = targetSet(connectorId, resources);
  const declared = await site.declareCatalog({connectorId,
    resources: targets, signal,
    ...(retainPublicationOriginals ? {retainPublicationOriginals: true} : {})});
  const {evidence} = declared;
  const generation: PublicationGeneration = {
    binding: JSON.parse(evidence.observationJson).binding,
    catalog_cid: declared.catalog_cid,
    // Named observations are never complete: nothing outside the targets
    // was observed.
    complete: false,
    connector_id: connectorId,
    evidence,
    observation_cid: declared.observationCid,
    resource_states: evidence.names.map((name, index) => ({name,
      state: outcomeNames.get(evidence.outcomes[index]) ?? 'unobserved'})),
    resources: targets,
    version: SALESFORCE_PUBLICATION_VERSION,
  };
  if (retainPublicationOriginals) {
    const body = JSON.stringify(generation);
    if (Buffer.byteLength(body, 'utf8') > maxGenerationBytes) {
      fail('SalesforcePublicationTooLarge');
    }
    liveGenerations.set(declared, {site, body});
  }
  return Object.freeze({generation, declared});
}

function originalGeneration(site: Site, declared: Declared, generationText: string) {
  const original = liveGenerations.get(declared);
  if (original === undefined || original.site !== site ||
      typeof generationText !== 'string' || generationText !== original.body) {
    fail('SalesforcePublicationOriginalUnavailable');
  }
  return original;
}

// This local bounded current observation is not a metadata retry or a new
// grant. Its original error/custody is returned to the existing Host caller.
export async function observeSalesforcePublicationOriginals(site: Site, declared: Declared, generationText: string) {
  originalGeneration(site, declared, generationText);
  await observeInstalledSalesforcePublicationCurrent(site, declared);
}

// The exact retained generation text and live Credential originals reach a
// synchronous trusted finisher. They are not authenticated cold storage.
export function withSalesforcePublicationOriginals<Value>(site: Site, declared: Declared, generationText: string,
  consume: (facts: PublishedFacts) => Value): Value {
  const original = originalGeneration(site, declared, generationText);
  if (typeof consume !== 'function') fail('InvalidSalesforcePublicationConsumer');
  return withInstalledSalesforceDeclarationOriginals(site, declared, facts =>
    consume(Object.freeze({...facts, generationText: original.body,
      generationCid: bytesCid(original.body)})));
}

// Describe the target Resources and publish them as the Site's generation
// at `path`. A denied Resource refuses the whole publication before any
// provider I/O; an interrupted describe publishes nothing.
export async function publishSalesforceGeneration({site, path, connectorId,
  resources, signal}: Publish) {
  if (typeof path !== 'string' || !isAbsolute(path)) {
    fail('InvalidSalesforcePublication');
  }
  const {generation, declared} = await describeSalesforceGeneration({site,
    connectorId, resources, signal});
  const body = JSON.stringify(generation);
  await replacePublicationFile(path, body);
  return Object.freeze({generationCid: bytesCid(body), declared});
}

// Select the evidence and identity assertions from a saved publication. The
// returned fields are inputs to declaration construction; they grant no Read
// authority and carry no assertion that a Site is current.
export function projectSalesforcePublication({generation, connectorId, resources}: PublishedTargets) {
  const targets = targetSet(connectorId, resources);
  if (generation === null || typeof generation !== 'object' ||
      Array.isArray(generation) ||
      Object.keys(generation).sort().join('\0') !== keys.join('\0') ||
      generation.version !== SALESFORCE_PUBLICATION_VERSION ||
      generation.complete !== false ||
      !Array.isArray(generation.resource_states)) {
    fail('InvalidSalesforcePublication');
  }
  // The Host's target set is part of what was published: another connector
  // id or Resource set is another publication.
  if (generation.connector_id !== connectorId ||
      canonicalJson(generation.resources) !== canonicalJson(targets) ||
      canonicalJson(generation.evidence?.names ?? null) !==
        canonicalJson(targets)) {
    fail('SalesforcePublicationTargetMismatch');
  }
  return {connectorId, resources: targets, evidence: generation.evidence,
    observationCid: generation.observation_cid, catalogCid: generation.catalog_cid,
    resourceStates: generation.resource_states};
}

// Restore schema DATA from the same publication used by the real connector.
// The caller chooses the Mock connection and retains its own read authority.
export function projectSalesforceMockCatalog(selection: PublishedTargets,
    moon: Parameters<typeof recoverSalesforceCatalogData>[0],
    limits: Parameters<typeof recoverSalesforceCatalogData>[2]) {
  const {resourceStates, ...target} = projectSalesforcePublication(selection);
  return Object.freeze({catalog: recoverSalesforceCatalogData(moon, target, limits),
    resourceStates: Object.freeze(resourceStates.map(state => Object.freeze({...state})))});
}

// Restore one published generation without provider I/O. The Site still
// checks its current binding, recovers the exact evidence and rebuilds the
// asserted Catalog. Each subsequent Read has its own authorization.
export function restoreSalesforceGeneration({site, generation, connectorId, resources, construction}: Restore) {
  if (typeof site?.restoreDeclaration !== 'function') {
    fail('InvalidSalesforcePublication');
  }
  const {resourceStates, ...target} = projectSalesforcePublication({generation, connectorId, resources});
  const declared = site.restoreDeclaration({...target, construction});
  return Object.freeze({
    resourceStates: Object.freeze(resourceStates.map(state => Object.freeze({...state}))),
    declared});
}

// Restore the published generation at `path` into `site` without provider
// I/O. The generation must name the Host profile's connector and target
// Resources and must be bound to the Site as installed now.
export async function loadSalesforceGeneration({site, path, connectorId,
  resources}: Omit<Publish, 'signal'>) {
  if (typeof site?.restoreDeclaration !== 'function') {
    fail('InvalidSalesforcePublication');
  }
  const {body, generationCid} = await readPublicationFile(path);
  let generation: PublicationGeneration | null;
  try { generation = JSON.parse(body); }
  catch (error) { fail('InvalidSalesforcePublication', error); }
  if (JSON.stringify(generation) !== body) {
    fail('InvalidSalesforcePublication');
  }
  const restored = restoreSalesforceGeneration({site, generation,
    connectorId, resources});
  return Object.freeze({generationCid, ...restored});
}

const byCid = (values: readonly string[]) => values.map(value => JSON.parse(value))
  .sort((a, b) => {
    const left = contentCid(a);
    const right = contentCid(b);
    return left < right ? -1 : left > right ? 1 : 0;
  });

// The Check Environment for Programs over a published declaration: the
// Host's base environment with the declaration's Catalog, source views,
// contracts and manifest entry, and the source evidence members generated
// from the same declaration (`members`: schema snapshot and capability
// texts), and the execution Mapping bodies generated from it for the Host's
// installed writes (`mappings`). Built only from the published generation;
// Check never describes or regenerates anything.
export function salesforceCheckEnvironment(baseWire: string, declared: Declared,
  members: Readonly<{schemas: readonly string[]; capabilities: readonly string[]}>, mappings: readonly string[] = []) {
  const base = JSON.parse(baseWire) as CheckBase;
  const {evidence_bundle_cid: _, ...body} = base;
  if (body.version !== 'actql-check-environment/0.1' ||
      !Array.isArray(mappings) ||
      (mappings.length !== 0 && body.mapping_contracts?.length !== 0) ||
      body.connector_catalogs.length !== 0 ||
      body.schema_snapshots.length !== 0 ||
      body.connector_capabilities.length !== 0 ||
      body.connector_manifest !== undefined ||
      !Array.isArray(members?.schemas) ||
      !Array.isArray(members?.capabilities) ||
      members.schemas.length !== declared.source_views.length ||
      members.capabilities.length !== declared.source_views.length) {
    fail('InvalidSalesforceCheckEnvironmentBase');
  }
  const environment = {...body,
    schema_snapshots: byCid(members.schemas),
    connector_capabilities: byCid(members.capabilities),
    source_views: byCid(declared.source_views),
    contract_registry: byCid(declared.contracts),
    connector_catalogs: [JSON.parse(declared.catalog)],
    connector_manifest: {version: 'actql-connectors/0.1',
      connectors: [JSON.parse(declared.manifest_entry)]},
    ...(mappings.length === 0 ? {} : {mapping_contracts: byCid(mappings)})};
  const evidenceCid = contentCid(environment);
  return Object.freeze({
    wire: canonicalJson({...environment, evidence_bundle_cid: evidenceCid}),
    evidenceCid});
}
