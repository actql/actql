import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {isAbsolute} from 'node:path';
import {canonicalJson} from '@actql/sdk/host-port';
import {checked} from '@actql/local-node/connector-installation';
import type {ConnectorRuntimeHandle, CredentialSecretResolver, InstallationAuthorization,
  RowSourceCredentialProfile, RuntimeResult}
  from '@actql/local-node/connector-installation';
import type {bindInstalledSourceConstruction}
  from '../../../../../../../../adapters/host-node/installed-host-services.mjs';
import type {CredentialResponse, RestSourceProfile} from '@actql/local-node/connector-installation';

type Construction = ReturnType<typeof bindInstalledSourceConstruction>;
type DeclarationRuntime = Readonly<{
  clientProgramRowSourceRestoreDeclaration(connectorId: string, registration: string, revision: string,
    viewsWire: string, expectedCatalogCid: undefined): RuntimeResult<ConnectorRuntimeHandle>;
  clientProgramRowSourceDeclarationJson(declaration: ConnectorRuntimeHandle): string;
}>;
type Readers = Construction['configurationReader'] & Readonly<{
  readOriginalText?: (path: URL) => unknown;
}>;
type ReadConfiguration = (path: string) => unknown;
type Installation = Readonly<{responseHeaders?: readonly string[]}>;

type ReadProvider = Readonly<{
  externalReadRequestJson(page: number): string;
  externalReadPageJson(bytes: Uint8Array, page: number): string;
}>;
type ReadProfile = RestSourceProfile & Readonly<{version: 'actql-installed-external-read-source/0.1'}>;
type LoadOptions = Readonly<{
  root?: unknown;
  principalId?: unknown;
  moon?: unknown;
  baseEnvironmentWire?: unknown;
  construction: Construction & Readonly<{configurationReader: Readers}>;
  providerMoon: ReadProvider;
  runtimeBundleCid?: unknown;
  resolveSecret?: CredentialSecretResolver;
  installation?: Installation;
}>;
type TargetBinding = Readonly<{version?: unknown; resource?: unknown; catalog_cid?: unknown;
  namespace?: unknown; fields?: unknown}>;
type PageIndex = Readonly<{pageIndex: number}>;

const registration = 'external_read';
const revision = 'external_read/0.1';
const operation = 'external_read:records:read';
const origin = 'https://external-read.fixture.invalid';
const viewsUrl = new URL('../../../../src/connectors/external_read/source-views.json',
  import.meta.url);
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const exact = (value: unknown, keys: readonly string[]): value is Record<string, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join('\0') ===
    [...keys].sort().join('\0');
const cid = (value: unknown) => `sha256:${createHash('sha256')
  .update(canonicalJson(value)).digest('hex')}`;

export function checkProfile(profile: unknown): Readonly<ReadProfile> {
  if (!exact(profile, ['version', 'connectorId', 'accountConfigurationWire',
    'siteProfilePath']) ||
      profile.version !== 'actql-installed-external-read-source/0.1' ||
      !text(profile.connectorId) || !text(profile.accountConfigurationWire) ||
      !text(profile.siteProfilePath) || !isAbsolute(profile.siteProfilePath)) {
    fail('InvalidExternalReadProfile');
  }
  return Object.freeze({...profile}) as ReadProfile & Readonly<Record<string, unknown>>;
}

export async function identityParts(profile: Readonly<{accountConfigurationWire: string}>,
  providerProfile: unknown, read: ReadConfiguration) {
  const selected = checkProfile(providerProfile);
  return [{...profile, accountConfigurationWire:
    JSON.parse(profile.accountConfigurationWire)}, await read(selected.siteProfilePath)];
}

async function declarationOf(moon: DeclarationRuntime, connectorId: string) {
  const declaration = checked(moon.clientProgramRowSourceRestoreDeclaration(
    connectorId, registration, revision, await readFile(viewsUrl, 'utf8'), undefined));
  const declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration)) as Readonly<{catalog_cid: string}>;
  return {declaration, declared};
}

export async function publish(profile: ReadProfile, {moon}: {moon: DeclarationRuntime}) {
  const {declared} = await declarationOf(moon, checkProfile(profile).connectorId);
  return Object.freeze({connectorId: profile.connectorId,
    catalogCid: declared.catalog_cid});
}

async function siteOf(path: string, readers: Readers) {
  const site = await readers.readJson(path, {maxBytes: 16384});
  if (!exact(site, ['resourceOrigin', 'namespaceId', 'environment', 'siteKey',
    'siteGeneration', 'credentialAuthorityId', 'credentialKeyId',
    'credentialPrivateKeyPath', 'journalRoot']) || site.resourceOrigin !== origin ||
      ![site.credentialPrivateKeyPath, site.journalRoot].every(value =>
        text(value) && isAbsolute(value))) fail('InvalidExternalReadSite');
  return site as Record<string, unknown> & RowSourceCredentialProfile;
}

export async function load(profile: unknown, {root, principalId, moon, providerMoon,
  baseEnvironmentWire, runtimeBundleCid, resolveSecret, installation, construction}: LoadOptions) {
  if (typeof construction?.prepareAuthoredDeclaration !== 'function' ||
      typeof construction.openRowSite !== 'function' ||
      typeof construction.createRowSource !== 'function' ||
      typeof construction.sourceReaderImplementation !== 'function' ||
      typeof construction.createSourceReader !== 'function' ||
      typeof construction.configurationReader?.readOriginalText !== 'function' ||
      typeof construction.configurationReader.readJson !== 'function') {
    fail('ExternalReadConstructionUnavailable');
  }
  const selected = checkProfile(profile);
  if (typeof providerMoon?.externalReadRequestJson !== 'function' ||
      typeof providerMoon?.externalReadPageJson !== 'function') {
    fail('ExternalReadProviderMissing');
  }
  const readers = construction.configurationReader as Readers & {readOriginalText(path: URL): unknown};
  const specification = await siteOf(selected.siteProfilePath, readers);
  const {declared} = construction.prepareAuthoredDeclaration(
    await readers.readOriginalText(viewsUrl));
  const connection = 'external_read:records';
  const target = (resource: string, fields: readonly string[]) => ({
    version: 'actql-external-read-target/0.1', resource, fields: [...fields],
    catalog_cid: (declared as Readonly<{catalog_cid: string}>).catalog_cid, namespace: specification.namespaceId});
  const implementation = construction.sourceReaderImplementation({columnCount: 2,
    limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 8192,
      maxNodes: 32, maxDepth: 4, maxRows: 2, maxTotalRows: 4, maxPages: 2, pageSize: 2,
      maxCursorBytes: 64, maxIdentityBytes: 4096, maxTargetBytes: 4096,
      maxValueNodes: 32, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: 32, maxRowsWireDepth: 4,
      maxSecretBytes: 4096}});
  const {authorization} = await construction.openRowSite({profile: specification,
    accountConfiguration: selected.accountConfigurationWire, connection,
    runAcquisitionLimits: implementation.runAcquisitionLimits,
    resolveSecret: resolveSecret ?? (async () => fail('FixtureSecretUnavailable')),
    responseHeaders: installation?.responseHeaders ?? [],
    admitsApprovalTarget: (binding: TargetBinding, resource: string) => binding?.version ===
      'actql-external-read-target/0.1' && binding.resource === resource &&
      binding.catalog_cid === (declared as Readonly<{catalog_cid: string}>).catalog_cid &&
      binding.namespace === specification.namespaceId && Array.isArray(binding.fields)});
  const providerReader = construction.createSourceReader({implementation, operation,
    preparePageReader({resource}: Readonly<{resource: string}>) {
      if (resource !== 'records') fail('UndeclaredExternalReadResource');
      return Object.freeze({
        fetchPage({pageIndex}: PageIndex) {
          const request = JSON.parse(providerMoon.externalReadRequestJson(pageIndex)) as Readonly<
            {path: string; refused?: string}>;
          if (request.refused) fail(request.refused);
          const target = new URL(request.path, origin);
          return {method: 'GET', path: target.pathname, query: [...target.searchParams]};
        },
        decodePage(response: CredentialResponse, {pageIndex}: PageIndex) {
          if (!response.accepted || response.statusCode !== 200) fail('ExternalReadProviderRejected');
          const projected = JSON.parse(providerMoon.externalReadPageJson(response.body, pageIndex)) as Readonly<
            {rows: readonly Readonly<{id: string; amount: number}>[]; next: 1 | null; refused?: string}>;
          if (projected.refused) fail(projected.refused);
          return {rows: projected.rows, done: projected.next === null};
        },
      });
    }});
  return await construction.createRowSource({readOperation: operation, physicalTarget: target,
    bindingCid: cid({version: 'actql-external-read-binding/0.1',
      contextCid: (authorization as InstallationAuthorization).context.contextCid, specification}),
    limits: {maxPages: 2, maxPageBytes: 4096, maxPageRows: 2, maxCaptureRows: 4},
    providerReader});
}
