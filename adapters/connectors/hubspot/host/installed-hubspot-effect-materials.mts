// Registered HubSpot Effects retain their original metadata and Catalogs for writes.
import {createHash} from 'node:crypto';
import {isAbsolute} from 'node:path';
import {readFile} from 'node:fs/promises';
import {types} from 'node:util';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {captureConfigurationReaders} from '../../../host-node/source-profile-json.mjs';

import type {createInstalledRowSource} from '../../../host-node/installed-row-source.mjs';

type Limit = (typeof limitKeys)[number];
type Site = Readonly<Record<Exclude<(typeof siteKeys)[number], 'siteGeneration'>, string> &
  {siteGeneration: number; caPath?: string}>;
type Resource = Readonly<{resource: string; objectType: string}>;
type MetadataResources = Readonly<{account: string; properties: string}>;
type Installed = Readonly<{version: typeof INSTALLED_HUBSPOT_SOURCE_VERSION; connectorId: string; portalId: string;
  resources: readonly Resource[]; metadataPath: string; siteProfilePath: string; metadataResources: MetadataResources;
  accountConfigurationWire: string; limits: Readonly<Record<Limit, number>>}>;
type MetadataObject = Resource & Readonly<{propertiesBody: string}>;
type Metadata = Readonly<{version: string; connectorId: string; portalId: string; apiOrigin: string;
  accountBody: string; objects: readonly MetadataObject[]}>;
export type HubSpotEffectMaterialProvider = Readonly<{
  hubspotRequireInstalledAccountIdentity(body: Uint8Array, portalId: string, maxBytes: number,
    maxNodes: number, maxDepth: number): unknown;
  hubspotProjectProperties(bytes: Uint8Array, objectType: string, maxBytes: number, maxNodes: number,
    maxDepth: number, maxProperties: number, maxNameUnits: number): unknown;
  hubspotPropertyCatalogNames(catalog: unknown): readonly string[];
  hubspotObjectSchemaWire(catalog: unknown, names: readonly string[], maxColumns: number, maxNameUnits: number,
    maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  hubspotObjectRelationFactsWire(): string;
}>;
export type HubSpotReadCommon = Readonly<{
  clientProgramHubSpotAccountConstructionCapacity(bodyBytes: number, encodedUnits: number, portalUnits: number,
    maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientProgramHubSpotObjectConstructionCapacity(bodyBytes: number, encodedUnits: number, objectTypeUnits: number,
    maxBytes: number, maxNodes: number, maxDepth: number, maxProperties: number, maxNameUnits: number,
    maxColumns: number, maxSelectedUnits: number, maxDeclarationBytes: number, maxDeclarationNodes: number,
    maxDeclarationDepth: number): unknown;
}>;
type View = Readonly<{resource: string; resource_kind: string; schema_wire: string; facts_wire: string; schema_cid: string}>;
type DeclaredView = Readonly<{resource: string; fields: readonly string[]}>;
type Declared = Readonly<{views: readonly DeclaredView[]}>;
type Readers = Readonly<{readJson(path: string): unknown; readOriginalBytes?(path: string): Buffer | PromiseLike<Buffer>}>;
type NativeInput<Value> = Readonly<{capacity(): unknown; project(): Value}>;
type RowSource = ReturnType<typeof createInstalledRowSource>;
type RowSourceSite = Parameters<typeof createInstalledRowSource>[0]['site'];
export type HubSpotOpenedSite = Readonly<{site: RowSourceSite & Readonly<{credential: unknown}>; authorization: Readonly<{context: Readonly<{contextCid: string}>}>}>;
export type HubSpotMaterialsConstruction = Readonly<{
  configurationReader: Readers;
  prepareNativeInput<Value>(input: NativeInput<Value>): Value;
  prepareDeclaration(views: readonly View[]): Readonly<{declared: Declared}>;
}>;
type MaterialOptions = Readonly<{moon: HubSpotReadCommon; providerMoon: HubSpotEffectMaterialProvider; construction?: HubSpotMaterialsConstruction}>;
type RequiredMaterialOptions = MaterialOptions & Readonly<{construction: HubSpotMaterialsConstruction}>;
type Materials = Readonly<{installed: Installed; siteProfile: Site; metadata: Metadata; objects: Map<string, MetadataObject>;
  catalogs: Map<string, unknown>; views: View[]}>;

export const INSTALLED_HUBSPOT_SOURCE_VERSION = 'actql-installed-hubspot-source/0.1';
export const INSTALLED_HUBSPOT_SITE_VERSION = 'actql-installed-hubspot-site/0.1';
const registration = 'hubspot', revision = 'hubspot/0.1';
const profileKeys = ['version', 'connectorId', 'portalId', 'resources', 'metadataPath',
  'siteProfilePath', 'metadataResources', 'accountConfigurationWire', 'limits'] as const;
const siteKeys = ['version', 'apiOrigin', 'credentialAuthorityId', 'credentialKeyId',
  'credentialPrivateKeyPath', 'environment', 'journalRoot', 'namespaceId',
  'siteGeneration', 'siteKey', 'tokenEnvironment'] as const;
const limitKeys = ['maxResponseBytes', 'maxNodes', 'maxDepth', 'maxProperties',
  'maxNameUnits', 'maxPages', 'maxRows', 'maxRequests', 'perPage', 'maxColumns',
  'maxCursorBytes', 'maxIdentityBytes', 'maxTargetBytes', 'maxRouteComponentBytes',
  'maxValueNodes', 'maxValueTextBytes', 'maxRowsWireBytes',
  'maxRowsWireNodes', 'maxRowsWireDepth', 'maxObjects', 'maxDeclarationBytes',
  'maxDeclarationNodes', 'maxSecretBytes'] as const;
const metadataOperations = ['hubspot:account:details', 'hubspot:properties:read'] as const;
const fail: (code: string, cause?: unknown) => never = (code, cause) => {throw Object.assign(new Error(code, {cause}), {code});};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0 && value.isWellFormed() &&
  !/[\u0000-\u001f\u007f]/u.test(value);
const absolute = (value: unknown): value is string => text(value) && isAbsolute(value);
const positive = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) > 0 && (value as number) < 2147483647;
const closed = <Key extends string,>(value: unknown, keys: readonly Key[]): value is Record<Key, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');
const closedMetadata = <Key extends string,>(value: unknown, keys: readonly Key[]): value is Record<Key, unknown> => !types.isProxy(value) && closed(value, keys) &&
  Object.getPrototypeOf(value) === Object.prototype && keys.every(key =>
    Object.hasOwn(Object.getOwnPropertyDescriptor(value, key)!, 'value'));
const canonical = (value: unknown) => canonicalJson(value, {dataKeys: true});
const cid = (value: unknown) => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;

export function checkInstalledHubSpotSourceProfile(profile: unknown) {
  if (!closed(profile, profileKeys) || profile.version !== INSTALLED_HUBSPOT_SOURCE_VERSION ||
      !text(profile.connectorId) || typeof profile.portalId !== 'string' || !/^[1-9][0-9]{0,10}$/u.test(profile.portalId) ||
      !absolute(profile.metadataPath) || !absolute(profile.siteProfilePath) ||
      !text(profile.accountConfigurationWire) || !closed(profile.limits, [...limitKeys, 'maxTotalResponseBytes']) ||
      !limitKeys.every(key => positive((profile.limits as Installed['limits'])[key])) ||
      !Number.isSafeInteger(profile.limits.maxTotalResponseBytes) || Number(profile.limits.maxTotalResponseBytes) <= 0 ||
      !closed(profile.metadataResources, metadataOperations) ||
      !text(profile.metadataResources[metadataOperations[0]]) ||
      !text(profile.metadataResources[metadataOperations[1]]) ||
      profile.metadataResources[metadataOperations[0]] === profile.metadataResources[metadataOperations[1]] ||
      !Array.isArray(profile.resources) || profile.resources.length === 0 ||
      profile.resources.length > (profile.limits.maxObjects as number) ||
      !profile.resources.every(value => closed(value, ['resource', 'objectType']) &&
        text(value.resource) && text(value.objectType) &&
        value.objectType !== '.' && value.objectType !== '..') ||
      new Set(profile.resources.map(value => value.resource)).size !== profile.resources.length ||
      profile.resources.some(value => Object.values(profile.metadataResources as Record<string, unknown>).includes(value.resource)) ||
      (profile.limits.maxPages as number) > (profile.limits.maxRequests as number) ||
      (profile.limits.perPage as number) > (profile.limits.maxRows as number)) fail('InvalidInstalledHubSpotSourceProfile');
  return Object.freeze({...profile, resources: Object.freeze(profile.resources.map(value => Object.freeze({...value}))),
    limits: Object.freeze({...profile.limits}), metadataResources: Object.freeze({
      account: profile.metadataResources[metadataOperations[0]],
      properties: profile.metadataResources[metadataOperations[1]],
    })}) as Installed;
}

function checkSite(site: unknown) {
  const {caPath, ...rest} = (site as Partial<Site> | null | undefined) ?? {};
  let origin: URL | undefined;
  try {origin = new URL(rest.apiOrigin!);} catch { /* Closed rejection below. */ }
  if (!closed(rest, siteKeys) || rest.version !== INSTALLED_HUBSPOT_SITE_VERSION ||
      origin?.protocol !== 'https:' || origin.origin !== rest.apiOrigin ||
      !(['credentialAuthorityId', 'credentialKeyId', 'environment', 'namespaceId', 'siteKey'] as const).every(key => text(rest[key])) ||
      !absolute(rest.credentialPrivateKeyPath) || !absolute(rest.journalRoot) ||
      (caPath !== undefined && !absolute(caPath)) ||
      !Number.isSafeInteger(rest.siteGeneration) || (rest.siteGeneration as number) < 0 ||
      !/^[A-Z_][A-Z0-9_]{0,63}$/u.test(rest.tokenEnvironment!)) fail('InvalidInstalledHubSpotSite');
  return Object.freeze({...rest, ...(caPath === undefined ? {} : {caPath})}) as Site;
}

function metadataBodyBytes(encoded: unknown, maxBytes: number) {
  if (typeof encoded !== 'string' || encoded.length > Math.ceil(maxBytes / 3) * 4 ||
      !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/u.test(encoded)) {
    fail('InvalidInstalledHubSpotMetadata');
  }
  const padding = encoded.endsWith('==') ? 2 : encoded.endsWith('=') ? 1 : 0;
  const bytes = encoded.length / 4 * 3 - padding;
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  if (bytes > maxBytes || padding !== 0 &&
      (alphabet.indexOf(encoded[encoded.length - padding - 1]) & (padding === 2 ? 15 : 3)) !== 0) {
    fail('InvalidInstalledHubSpotMetadata');
  }
  return bytes;
}

function decodeMetadataBody(encoded: string, maxBytes: number) {
  const body = Buffer.from(encoded, 'base64');
  if (body.byteLength > maxBytes || body.toString('base64') !== encoded) fail('InvalidInstalledHubSpotMetadata');
  return body;
}

async function readInputs(profile: unknown, readers: Readers) {
  const installed = checkInstalledHubSpotSourceProfile(profile);
  const site = checkSite(await readers.readJson(installed.siteProfilePath));
  const metadata = await readers.readJson(installed.metadataPath) as Metadata;
  if (!closedMetadata(metadata, ['version', 'connectorId', 'portalId', 'apiOrigin', 'accountBody', 'objects']) ||
      metadata.version !== 'actql-hubspot-read-metadata/0.1' ||
      metadata.connectorId !== installed.connectorId || metadata.portalId !== installed.portalId ||
      metadata.apiOrigin !== site.apiOrigin || !Array.isArray(metadata.objects) || types.isProxy(metadata.objects) ||
      Object.getPrototypeOf(metadata.objects) !== Array.prototype ||
      Reflect.ownKeys(metadata.objects).length !== metadata.objects.length + 1 ||
      metadata.objects.length !== installed.resources.length) fail('InvalidInstalledHubSpotMetadata');
  metadataBodyBytes(metadata.accountBody, installed.limits.maxResponseBytes);
  const objects = new Map<string, MetadataObject>();
  for (let index = 0; index < metadata.objects.length; index++) {
    const entry = Object.getOwnPropertyDescriptor(metadata.objects, index);
    if (!entry || !Object.hasOwn(entry, 'value')) fail('InvalidInstalledHubSpotMetadata');
    const object = entry.value as MetadataObject;
    if (!closedMetadata(object, ['resource', 'objectType', 'propertiesBody']) ||
        objects.has(object.resource) || !installed.resources.some(value =>
          value.resource === object.resource && value.objectType === object.objectType)) {
      fail('InvalidInstalledHubSpotMetadata');
    }
    metadataBodyBytes(object.propertiesBody, installed.limits.maxResponseBytes);
    // Keep the same validated JSON originals, including the real reader's
    // objectType. Do not retain a digest of a still-mutable metadata graph.
    objects.set(object.resource, Object.freeze(object));
  }
  Object.freeze(metadata.objects);
  Object.freeze(metadata);
  return {installed, site, metadata, objects};
}

export async function installedHubSpotSourceIdentityParts(profile: Readonly<{accountConfigurationWire: string}>,
  providerProfile: unknown, readJson?: unknown, _entry?: unknown, {configurationReader}: Readonly<{configurationReader?: unknown}> = {}) {
  const readers = captureConfigurationReaders(configurationReader, readJson,
    () => fail('HubSpotSourceConstructionUnavailable')) as unknown as Readers;
  const {site, metadata} = await readInputs(providerProfile, readers);
  if (site.caPath !== undefined && configurationReader !== undefined && readers.readOriginalBytes === undefined) {
    fail('HubSpotSourceConstructionUnavailable');
  }
  const ca = site.caPath === undefined ? undefined : await (configurationReader === undefined
    ? readFile(site.caPath) : readers.readOriginalBytes!(site.caPath));
  return [{...profile, accountConfigurationWire: JSON.parse(profile.accountConfigurationWire)}, site,
    {metadataCid: cid(metadata), ...(ca === undefined ? {} : {caSha256: createHash('sha256').update(ca).digest('hex')})}];
}

function siteBinding(contextCid: string, runtimeBundleCid: string, metadataCid: string, site: Site) {
  // Preserve the Source's complete original non-secret physical binding.
  // Each role supplies its own observed material; this issues no permission.
  return cid({version: 'actql-installed-hubspot-binding/0.1', contextCid,
    runtimeBundleCid, metadataCid, site});
}

export function installedHubSpotSiteBinding({contextCid, runtimeBundleCid, metadata, site}: Readonly<{contextCid: string; runtimeBundleCid: string; metadata: Metadata; site: Site}>) {
  return siteBinding(contextCid, runtimeBundleCid, cid(metadata), site);
}

// Source and Effect borrow the same original metadata preparation. This does
// not open a Site, authorize a read/write, resolve a secret or send a request.
// Provider Catalogs stay in their original runtime; the Common declaration is
// produced separately by the existing parent construction owner.
async function prepareHubSpotMaterials<Value>(profile: unknown, {moon, providerMoon: provider, construction}: MaterialOptions, finish: (materials: Materials) => Value) {
  if (construction === undefined || typeof construction.prepareNativeInput !== 'function' ||
      typeof construction.prepareDeclaration !== 'function' || construction.configurationReader === undefined) {
    fail('HubSpotSourceConstructionUnavailable');
  }
  const readers = construction.configurationReader;
  const {installed, site: siteProfile, metadata, objects} = await readInputs(profile, readers);
  const {limits} = installed;
  for (const name of ['clientProgramHubSpotAccountConstructionCapacity', 'clientProgramHubSpotObjectConstructionCapacity']) {
    if (typeof Object.getOwnPropertyDescriptor(moon ?? {}, name)?.value !== 'function') fail('HubSpotOriginalReadUnavailable');
  }
  construction.prepareNativeInput(Object.freeze({
    capacity: () => moon.clientProgramHubSpotAccountConstructionCapacity(
      metadataBodyBytes(metadata.accountBody, limits.maxResponseBytes), metadata.accountBody.length,
      installed.portalId.length, limits.maxResponseBytes, limits.maxNodes, limits.maxDepth),
    project() {
      const account = decodeMetadataBody(metadata.accountBody, limits.maxResponseBytes);
      return provider.hubspotRequireInstalledAccountIdentity(account, installed.portalId,
        limits.maxResponseBytes, limits.maxNodes, limits.maxDepth);
    },
  }));
  const catalogs = new Map<string, unknown>(), views: View[] = [];
  for (const {resource, objectType} of installed.resources) {
    const encoded = objects.get(resource)!.propertiesBody;
    const projected = construction.prepareNativeInput(Object.freeze({
      capacity: () => moon.clientProgramHubSpotObjectConstructionCapacity(
        metadataBodyBytes(encoded, limits.maxResponseBytes), encoded.length, objectType.length,
        limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, limits.maxProperties, limits.maxNameUnits,
        limits.maxColumns, limits.maxNameUnits, limits.maxDeclarationBytes, limits.maxDeclarationNodes, limits.maxDepth),
      project() {
        const body = decodeMetadataBody(encoded, limits.maxResponseBytes);
        const catalog = checked(provider.hubspotProjectProperties(body, objectType, limits.maxResponseBytes,
          limits.maxNodes, limits.maxDepth, limits.maxProperties, limits.maxNameUnits));
        const names = provider.hubspotPropertyCatalogNames(catalog);
        const wire = checked(provider.hubspotObjectSchemaWire(catalog, names, limits.maxColumns,
          limits.maxNameUnits, limits.maxDeclarationBytes, limits.maxDeclarationNodes, limits.maxDepth)) as string;
        return Object.freeze({body, catalog, names, wire, view: Object.freeze({resource, resource_kind: 'object',
          schema_wire: wire, facts_wire: provider.hubspotObjectRelationFactsWire(),
          schema_cid: `sha256:${createHash('sha256').update(wire).digest('hex')}`})});
      },
    }));
    catalogs.set(resource, projected.catalog);
    views.push(projected.view);
  }
  return finish({installed, siteProfile, metadata, objects, catalogs, views});
}

export async function prepareInstalledHubSpotMaterials(profile: unknown, options: RequiredMaterialOptions) {
  return prepareHubSpotMaterials(profile, options, ({views, ...materials}) => {
    const {declared} = options.construction.prepareDeclaration(views);
    return Object.freeze({...materials, declared});
  });
}
