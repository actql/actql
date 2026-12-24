// Kintone Effect borrows the adopted Form, declaration and Site identity.
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {isAbsolute} from 'node:path';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {captureConfigurationReaders} from '../../../host-node/source-profile-json.mjs';



type Limits = Readonly<Record<(typeof limitKeys)[number], number>>;
export type KintoneInstalledSource = Readonly<{
  version: typeof INSTALLED_KINTONE_SOURCE_VERSION; connectorId: string; appId: string;
  resource: string; formResource: string; fieldCodes: readonly string[]; metadataPath: string;
  siteProfilePath: string; accountConfigurationWire: string; limits: Limits;
}>;
type Site = Readonly<Record<Exclude<(typeof siteKeys)[number], 'siteGeneration'>, string> &
  {siteGeneration: number; caPath?: string; guestSpaceId?: string}>;
type Metadata = Readonly<{version: string; connectorId: string; appId: string; apiOrigin: string; formBody: string}>;
type ReadJson = (path: string) => unknown;
type Readers = Readonly<{readJson: ReadJson; readOriginalBytes?(path: string): unknown}>;
type Native = import('../site/kintone-record-read.mjs').KintoneFormAndPageRuntime & Readonly<{
  clientProgramKintoneReadDeclarationConstructionCapacity(bodyBytes: number, encodedUnits: number, fields: number,
    fieldUnits: number, appUnits: number, resourceUnits: number, connectorUnits: number, revisionUnits: number,
    formLimits: unknown, valueLimits: unknown, declarationLimits: unknown): unknown;
  clientProgramKintoneMetadataIdentityCapacity(base: unknown, encodedUnits: number,
    connectorUnits: number, appUnits: number, originUnits: number): unknown;
  clientProgramKintoneValueLimits(columns: number, names: number, nodes: number, depth: number, text: number): unknown;
  clientProgramKintoneDeclarationLimits(bytes: number, nodes: number, depth: number, views: number, columns: number): unknown;
  clientProgramKintoneProjectForm(body: Uint8Array, app: string, limits: unknown): unknown;
  clientProgramKintoneDeclareRecords(form: unknown, prior: unknown, fields: readonly string[], connector: string,
    revision: string, resource: string, values: unknown, declaration: unknown): unknown;
  clientProgramKintoneRecordDeclaration(original: unknown): unknown;
}>;
type Declared = Readonly<{views: readonly Readonly<{fields: readonly string[]}>[]}>;
type NativeDeclaration = Readonly<{original: unknown; metadataCid: string}>;
export type KintoneMaterialsConstruction = Readonly<{
  configurationReader: Readers;
  prepareNativeDeclaration(input: Readonly<{capacity(): unknown; project(): NativeDeclaration & Readonly<{
    form: Uint8Array; formCatalog: unknown; declaration: unknown}>}>):
    NativeDeclaration & Readonly<{declared: Declared}>;
}>;
type MaterialOptions = Readonly<{moon: Native; construction?: KintoneMaterialsConstruction; runtimePorts?: readonly string[]}>;
export const INSTALLED_KINTONE_SOURCE_VERSION = 'actql-installed-kintone-source/0.1';
export const INSTALLED_KINTONE_SITE_VERSION = 'actql-installed-kintone-site/0.1';
const registration = 'kintone', revision = 'kintone/0.1';
const formOperation = 'kintone:form:read';
const profileKeys = ['version', 'connectorId', 'appId', 'resource', 'metadataResources',
  'fieldCodes', 'metadataPath', 'siteProfilePath', 'accountConfigurationWire', 'limits'] as const;
const siteKeys = ['version', 'apiOrigin', 'credentialAuthorityId', 'credentialKeyId',
  'credentialPrivateKeyPath', 'environment', 'journalRoot', 'namespaceId',
  'siteGeneration', 'siteKey', 'tokenEnvironment'] as const;
const limitKeys = ['maxResponseBytes', 'maxNodes', 'maxDepth', 'maxFields', 'maxNameUnits',
  'maxColumns', 'maxCells', 'maxTableRows', 'maxValueNodes', 'maxValueDepth',
  'maxValueTextBytes', 'maxContractPairs', 'maxRequestBytes', 'maxRequests',
  'maxPages', 'perPage', 'maxSecretBytes', 'maxRows', 'maxDeclarationBytes', 'maxDeclarationNodes',
  'maxCursorBytes', 'maxIdentityBytes', 'maxTargetBytes', 'maxRouteComponentBytes',
  'maxRowsWireBytes', 'maxRowsWireNodes', 'maxRowsWireDepth'] as const;
const fail: (code: string, cause?: unknown) => never = (code, cause) => {throw Object.assign(new Error(code, {cause}), {code});};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0 && value.isWellFormed() &&
  !/[\u0000-\u001f\u007f]/u.test(value);
const absolute = (value: unknown): value is string => text(value) && isAbsolute(value);
const positive = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) > 0 && (value as number) <= 2147483647;
const closed = <Key extends string,>(value: unknown, keys: readonly Key[]): value is Record<Key, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');
const canonical = (value: unknown) => canonicalJson(value, {dataKeys: true});
const cid = (value: unknown) => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;

export function checkInstalledKintoneSourceProfile(profile: unknown) {
  if (!closed(profile, profileKeys) || profile.version !== INSTALLED_KINTONE_SOURCE_VERSION ||
      !text(profile.connectorId) || !/^[1-9][0-9]*$/u.test((profile.appId as string | null | undefined) ?? '') ||
      !text(profile.resource) || !closed(profile.metadataResources, [formOperation]) ||
      !text(profile.metadataResources[formOperation]) || profile.resource === profile.metadataResources[formOperation] ||
      !absolute(profile.metadataPath) || !absolute(profile.siteProfilePath) ||
      !text(profile.accountConfigurationWire) || !closed(profile.limits, [...limitKeys, 'maxTotalResponseBytes']) ||
      !limitKeys.every(key => positive((profile.limits as Limits)[key])) ||
      !Number.isSafeInteger(profile.limits.maxTotalResponseBytes) || Number(profile.limits.maxTotalResponseBytes) <= 0 ||
      (profile.limits.perPage as number) > 500 || (profile.limits.perPage as number) > (profile.limits.maxRows as number) ||
      (profile.limits.maxPages as number) > (profile.limits.maxRequests as number) ||
      !Array.isArray(profile.fieldCodes) || profile.fieldCodes.length > 998 ||
      !profile.fieldCodes.every(text) || new Set(profile.fieldCodes).size !== profile.fieldCodes.length ||
      profile.fieldCodes.some(code => code === '$id' || code === '$revision')) {
    fail('InvalidInstalledKintoneSourceProfile');
  }
  return Object.freeze({...profile, formResource: profile.metadataResources[formOperation],
    fieldCodes: Object.freeze([...profile.fieldCodes]),
    limits: Object.freeze({...profile.limits})}) as KintoneInstalledSource;
}

function checkSite(value: unknown) {
  const {caPath, guestSpaceId, ...site} = (value as Partial<Site> | null | undefined) ?? {};
  let origin: URL | undefined;
  try {origin = new URL(site.apiOrigin!);} catch { /* Closed refusal below. */ }
  if (!closed(site, siteKeys) || site.version !== INSTALLED_KINTONE_SITE_VERSION ||
      origin?.protocol !== 'https:' || origin.origin !== site.apiOrigin ||
      !(['credentialAuthorityId', 'credentialKeyId', 'environment', 'namespaceId', 'siteKey'] as const).every(key => text(site[key])) ||
      !absolute(site.credentialPrivateKeyPath) || !absolute(site.journalRoot) ||
      (caPath !== undefined && !absolute(caPath)) ||
      (guestSpaceId !== undefined && !/^[1-9][0-9]*$/u.test(guestSpaceId)) ||
      !Number.isSafeInteger(site.siteGeneration) || site.siteGeneration! < 0 ||
      !/^[A-Z_][A-Z0-9_]{0,63}$/u.test(site.tokenEnvironment!)) fail('InvalidInstalledKintoneSite');
  return Object.freeze({...site, ...(caPath === undefined ? {} : {caPath}),
    ...(guestSpaceId === undefined ? {} : {guestSpaceId})}) as Site;
}

function metadataBodyBytes(encoded: unknown, maxBytes: number) {
  if (typeof encoded !== 'string' || encoded.length > Math.ceil(maxBytes / 3) * 4 ||
      !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/u.test(encoded)) {
    fail('InvalidInstalledKintoneMetadata');
  }
  const padding = encoded.endsWith('==') ? 2 : encoded.endsWith('=') ? 1 : 0;
  const bytes = encoded.length / 4 * 3 - padding;
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  if (bytes > maxBytes || padding !== 0 &&
      (alphabet.indexOf(encoded[encoded.length - padding - 1]) & (padding === 2 ? 15 : 3)) !== 0) {
    fail('InvalidInstalledKintoneMetadata');
  }
  return bytes;
}

function decodeMetadataBody(encoded: string, maxBytes: number) {
  const body = Buffer.from(encoded, 'base64');
  if (body.byteLength > maxBytes || body.toString('base64') !== encoded) fail('InvalidInstalledKintoneMetadata');
  return body;
}

async function inputs(profile: unknown, readers: Readers) {
  const installed = checkInstalledKintoneSourceProfile(profile);
  const site = checkSite(await readers.readJson(installed.siteProfilePath));
  const metadata = await readers.readJson(installed.metadataPath);
  if (!closed(metadata, ['version', 'connectorId', 'appId', 'apiOrigin', 'formBody']) ||
      metadata.version !== 'actql-kintone-record-metadata/0.1' ||
      metadata.connectorId !== installed.connectorId || metadata.appId !== installed.appId ||
      metadata.apiOrigin !== site.apiOrigin || typeof metadata.formBody !== 'string' ||
      metadata.formBody.length > Math.ceil(installed.limits.maxResponseBytes / 3) * 4) {
    fail('InvalidInstalledKintoneMetadata');
  }
  metadataBodyBytes(metadata.formBody, installed.limits.maxResponseBytes);
  return {installed, site, metadata: metadata as Metadata};
}

export async function installedKintoneSourceIdentityParts(profile: Readonly<Record<string, unknown> & {accountConfigurationWire: string}>,
  providerProfile: unknown, readJson: ReadJson, _entry: unknown, {configurationReader}: {configurationReader?: Readers} = {}) {
  // The capture helper preserves the selected readJson or the same typed fallback.
  const readers = captureConfigurationReaders(configurationReader, readJson,
    () => fail('KintoneSourceConstructionUnavailable')) as unknown as Readers;
  const {site, metadata} = await inputs(providerProfile, readers);
  if (site.caPath !== undefined && configurationReader !== undefined && readers.readOriginalBytes === undefined) {
    fail('KintoneSourceConstructionUnavailable');
  }
  const ca = site.caPath === undefined ? undefined : await (configurationReader === undefined
    ? readFile(site.caPath) : readers.readOriginalBytes!(site.caPath)) as Uint8Array | undefined;
  return [{...profile, accountConfigurationWire: JSON.parse(profile.accountConfigurationWire)},
    site, {metadataCid: cid(metadata), ...(ca === undefined ? {} : {
      caSha256: createHash('sha256').update(ca).digest('hex')})}];
}

// Prepare the original Form and declaration for an installed Effect.
export async function prepareInstalledKintoneMaterials(profile: unknown, {moon, construction, runtimePorts = []}: MaterialOptions) {
  if (construction === undefined || typeof construction.prepareNativeDeclaration !== 'function' ||
      construction.configurationReader === undefined || !Array.isArray(runtimePorts) ||
      runtimePorts.some(name => typeof name !== 'string')) fail('KintoneSourceConstructionUnavailable');
  const readers = construction.configurationReader;
  const {installed, site: siteProfile, metadata} = await inputs(profile, readers);
  const {limits} = installed;
  // A runtime with no genuine typed bridge refuses before Site/key/I/O entry.
  const declarationPorts = ['ReadDeclarationConstructionCapacity', 'MetadataIdentityCapacity',
    'FormLimits', 'PageLimits', 'ValueLimits', 'DeclarationLimits', 'ProjectForm', 'DeclareRecords',
    'RecordDeclaration'].map(name => `clientProgramKintone${name}`);
  for (const name of [...declarationPorts, ...runtimePorts]) {
    if (typeof (moon as Readonly<Record<string, unknown>>)?.[name] !== 'function') fail('KintoneOriginalReadUnavailable');
  }
  const formLimits = moon.clientProgramKintoneFormLimits(limits.maxResponseBytes, limits.maxNodes,
    limits.maxDepth, limits.maxFields, limits.maxNameUnits);
  const valueLimits = moon.clientProgramKintoneValueLimits(limits.maxColumns, limits.maxNameUnits,
    limits.maxValueNodes, limits.maxValueDepth, limits.maxValueTextBytes);
  const pageLimits = moon.clientProgramKintonePageLimits(limits.maxResponseBytes, limits.maxNodes,
    limits.maxDepth, limits.perPage, limits.maxColumns, limits.maxCells, limits.maxTableRows);
  const declarationLimits = moon.clientProgramKintoneDeclarationLimits(limits.maxDeclarationBytes,
    limits.maxDeclarationNodes, limits.maxDepth, 1, limits.maxColumns);
  const encoded = metadata.formBody, bodyBytes = metadataBodyBytes(encoded, limits.maxResponseBytes);
  const {original, declared, metadataCid} = construction.prepareNativeDeclaration(Object.freeze({
    capacity() {
      const base = moon.clientProgramKintoneReadDeclarationConstructionCapacity(bodyBytes, encoded.length,
        installed.fieldCodes.length, installed.fieldCodes.reduce((sum, value) => sum + value.length, 0),
        installed.appId.length, installed.resource.length, installed.connectorId.length, revision.length,
        formLimits, valueLimits, declarationLimits);
      if (base === undefined || base === null) fail('KintoneDeclarationCapacityUnavailable');
      const complete = moon.clientProgramKintoneMetadataIdentityCapacity(base, encoded.length,
        installed.connectorId.length, installed.appId.length, siteProfile.apiOrigin.length);
      if (complete === undefined || complete === null) fail('KintoneDeclarationCapacityUnavailable');
      return complete;
    },
    project() {
      const form = decodeMetadataBody(encoded, limits.maxResponseBytes);
      const formCatalog = checked(moon.clientProgramKintoneProjectForm(form, installed.appId, formLimits));
      const original = checked(moon.clientProgramKintoneDeclareRecords(formCatalog, undefined,
        installed.fieldCodes, installed.connectorId, revision, installed.resource, valueLimits, declarationLimits));
      return Object.freeze({form, formCatalog, original, metadataCid: cid(metadata),
        declaration: moon.clientProgramKintoneRecordDeclaration(original)});
    },
  }));
  return Object.freeze({installed, siteProfile, metadata, original, declared, metadataCid,
    formLimits, valueLimits, pageLimits, declarationLimits});
}

export function installedKintoneSiteBinding({contextCid, runtimeBundleCid, metadataCid, site}:
  Readonly<{contextCid: string; runtimeBundleCid: string; metadataCid: string; site: Site}>) {
  return cid({version: 'actql-installed-kintone-binding/0.1', contextCid, runtimeBundleCid, metadataCid, site});
}
