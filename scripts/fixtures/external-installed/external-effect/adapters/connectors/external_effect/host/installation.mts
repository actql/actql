import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {isAbsolute} from 'node:path';
import {types as nodeTypes} from 'node:util';
import {canonicalJson} from '@actql/sdk/host-port';
import {checked, rowSourceMapping}
  from '@actql/local-node/connector-installation';
import type {ConnectorRuntimeHandle, CredentialSecretResolver, InstallationAuthorization,
  RowSourceCredentialProfile, RuntimeResult}
  from '@actql/local-node/connector-installation';
import type {bindInstalledSourceConstruction}
  from '../../../../../../../../adapters/host-node/installed-host-services.mjs';
import type {RestSourceProfile, RowEffectCreateWrite, RowEffectProjection, RowEffectTextUpdateWrite, RowMappingSource}
  from '@actql/local-node/connector-installation';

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

type EffectProvider = Readonly<{
  externalEffectRequestJson(key: string, note: string): string;
  externalEffectObservationJson(status: number, bytes: Uint8Array, key: string): string;
  installedStandardCreateConstructionProfile(): unknown;
  installedStandardCreateHttpLimits(): readonly [number, number, number, number];
  externalEffectDriverConstructionCapacity(units: bigint): unknown;
}>;
type EffectProfile = RestSourceProfile & Readonly<{version: 'actql-installed-external-effect/0.1';
  write?: 'update'}>;
type LoadOptions = Readonly<{
  root?: unknown;
  principalId?: unknown;
  moon?: unknown;
  baseEnvironmentWire?: unknown;
  construction: Construction & Readonly<{configurationReader: Readers}>;
  providerMoon?: Partial<EffectProvider>;
  resolveSecret?: CredentialSecretResolver;
  installation?: Installation;
  runtimeBundleCid: string;
  ledgerRoot: string;
}>;
type CreateRequest = Readonly<{method: 'POST'; path: '/events'; body: string; key: string; requestCid: string}>;
type UpdateRequest = Readonly<{id: string; note: string | null; body: string}>;

const registration = 'external_effect';
const revision = 'external_effect/0.1';
const operation = 'external_effect:events:create';
const updateOperation = 'external_effect:events:update';
const targetOperation = 'external_effect:events:target';
const origin = 'https://external-effect.fixture.invalid';
const assets = new URL('../../../../src/connectors/external_effect/', import.meta.url);
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const exact = (value: unknown, keys: readonly string[]): value is Record<string, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join('\0') ===
    [...keys].sort().join('\0');
const cid = (value: unknown) => `sha256:${createHash('sha256')
  .update(canonicalJson(value)).digest('hex')}`;

export function checkProfile(profile: unknown): Readonly<EffectProfile> {
  const input = profile as Record<string, unknown> | undefined;
  if (!exact(profile, ['version', 'connectorId', 'accountConfigurationWire',
    'siteProfilePath', ...(input?.write === undefined ? [] : ['write'])]) ||
      (profile.write !== undefined && profile.write !== 'update') || profile.version !== 'actql-installed-external-effect/0.1' ||
      !text(profile.connectorId) || !text(profile.accountConfigurationWire) ||
      !text(profile.siteProfilePath) || !isAbsolute(profile.siteProfilePath)) {
    fail('InvalidExternalEffectProfile');
  }
  return Object.freeze({...profile}) as EffectProfile & Readonly<Record<string, unknown>>;
}

export async function identityParts(profile: unknown, read: ReadConfiguration) {
  const selected = checkProfile(profile);
  return [{...selected, accountConfigurationWire:
    JSON.parse(selected.accountConfigurationWire)}, await read(selected.siteProfilePath)];
}

function writeDefinition(profile: EffectProfile) {
  return profile.write === 'update' ? 'updates.json' : 'writes.json';
}

function sourcesOf(profile: EffectProfile): readonly RowMappingSource[] {
  return Object.freeze((profile.write === 'update' ? ['note'] : ['key', 'note']).map(field =>
    Object.freeze({target: field, field, null_behavior: profile.write === 'update' ? 'write_null' : 'reject'})));
}

async function declarationOf(moon: DeclarationRuntime, profile: EffectProfile) {
  const declaration = checked(moon.clientProgramRowSourceRestoreDeclaration(
    profile.connectorId, registration, revision,
    await readFile(new URL('catalog-views.json', assets), 'utf8'), undefined));
  const declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration)) as Readonly<{catalog_cid: string}>;
  const mapping = rowSourceMapping(moon, declaration,
    await readFile(new URL(writeDefinition(profile), assets), 'utf8'), 'events', sourcesOf(profile), profile.write);
  return {declaration, declared, mapping};
}

export async function publish(profile: unknown, {moon}: {moon: DeclarationRuntime}) {
  const selected = checkProfile(profile);
  const {declared, mapping} = await declarationOf(moon, selected);
  return Object.freeze({connectorId: selected.connectorId, catalogCid: declared.catalog_cid,
    mappings: [Object.freeze({resource: 'events', kind: selected.write ?? 'create',
      target: mapping.target, mappingRef: mapping.mappingRef, mappingCid: mapping.mappingCid})]});
}

async function siteOf(path: string, readers: Readers) {
  const site = await readers.readJson(path, {maxBytes: 16384});
  if (!exact(site, ['resourceOrigin', 'namespaceId', 'environment', 'siteKey',
    'siteGeneration', 'credentialAuthorityId', 'credentialKeyId',
    'credentialPrivateKeyPath', 'journalRoot']) || site.resourceOrigin !== origin ||
      ![site.credentialPrivateKeyPath, site.journalRoot].every(value =>
        text(value) && isAbsolute(value))) fail('InvalidExternalEffectSite');
  return site as Record<string, unknown> & RowSourceCredentialProfile;
}

export async function load(profile: unknown, {root, principalId, moon, providerMoon,
  baseEnvironmentWire, runtimeBundleCid, resolveSecret, ledgerRoot, installation, construction}: LoadOptions) {
  if (typeof construction?.prepareAuthoredDeclaration !== 'function' ||
      typeof construction.prepareMappings !== 'function' ||
      typeof construction.openRowSite !== 'function' ||
      typeof construction.createRowEffect !== 'function' ||
      typeof construction.prepareEffectDriverConstruction !== 'function' ||
      typeof construction.configurationReader?.readOriginalText !== 'function' ||
      typeof construction.configurationReader.readJson !== 'function') {
    fail('ExternalEffectConstructionUnavailable');
  }
  const selected = checkProfile(profile);
  if (selected.write !== 'update' && (typeof providerMoon?.externalEffectRequestJson !== 'function' ||
      typeof providerMoon?.externalEffectObservationJson !== 'function')) {
    fail('ExternalEffectProviderMissing');
  }
  const readers = construction.configurationReader as Readers & {readOriginalText(path: URL): unknown};
  const specification = await siteOf(selected.siteProfilePath, readers);
  construction.prepareAuthoredDeclaration(
    await readers.readOriginalText(new URL('catalog-views.json', assets)));
  construction.prepareMappings(await readers.readOriginalText(new URL(writeDefinition(selected), assets)),
    Object.freeze([Object.freeze({resource: 'events', sources: sourcesOf(selected),
      ...(selected.write === undefined ? {} : {operation: selected.write})})]));
  const connection = 'external_effect:events';
  const {site, authorization} = await construction.openRowSite({profile: specification,
    accountConfiguration: selected.accountConfigurationWire, connection,
    resolveSecret: resolveSecret ?? (async () => fail('FixtureSecretUnavailable')),
    responseHeaders: installation?.responseHeaders ?? [], admitsApprovalTarget: () => false});
  const native = captureEffectProvider(providerMoon, selected.write);
  const implementation = construction.prepareEffectDriverConstruction(Object.freeze({
    capacity() {
      return native.externalEffectDriverConstructionCapacity(BigInt(
        origin.length + specification.namespaceId.length));
    },
    project() {return selected.write === 'update'
      ? standardUpdateImplementation(specification) : standardCreateImplementation(native as EffectProvider, specification);},
  }));
  return await construction.createRowEffect({connection, runtimeBundleCid,
    bindingCid: cid({version: 'actql-external-effect-binding/0.1',
      contextCid: (authorization as InstallationAuthorization).context.contextCid, specification}),
    ledgerRoot, installation, ...implementation});
}

// Retain the original native methods and receiver before initialization can
// reenter. The standard composer forwards their quantity profile unchanged;
// these are constructor DATA, never a declaration, Run, grant or cleanup ACK.
function captureEffectProvider(provider: unknown, kind: EffectProfile['write']):
  Pick<EffectProvider, 'externalEffectDriverConstructionCapacity'> & Partial<EffectProvider> {
  if (provider === null || typeof provider !== 'object' || nodeTypes.isProxy(provider)) {
    fail('ExternalEffectProviderMissing');
  }
  const names = kind === 'update' ? ['externalEffectDriverConstructionCapacity'] : [
    'externalEffectRequestJson', 'externalEffectObservationJson',
    'installedStandardCreateConstructionProfile', 'installedStandardCreateHttpLimits',
    'externalEffectDriverConstructionCapacity',
  ];
  return Object.freeze(Object.fromEntries(names.map(name => {
    const field = Object.getOwnPropertyDescriptor(provider, name);
    if (!field || !Object.hasOwn(field, 'value') || typeof field.value !== 'function' ||
        nodeTypes.isProxy(field.value) || nodeTypes.isAsyncFunction(field.value)) {
      fail('ExternalEffectProviderMissing');
    }
    const method = field.value;
    return [name, (...args: unknown[]) => Reflect.apply(method, provider, args)];
  }))) as Pick<EffectProvider, 'externalEffectDriverConstructionCapacity'> & Partial<EffectProvider>;
}

function standardCreateImplementation(providerMoon: EffectProvider, specification: RowSourceCredentialProfile) {
  // The same native limits bound the real send and the standard recipe. The
  // common constructor validates its HTTP bounds; no second capacity table.
  const [maxRequestBytes, maxResponseBytes] = providerMoon.installedStandardCreateHttpLimits();
  const boundaryCid = cid({origin, namespace: specification.namespaceId});
  const write = Object.freeze<RowEffectCreateWrite<CreateRequest>>({kind: 'create', operation, resourceKind: 'event', boundaryCid,
    http: Object.freeze({origin, method: 'POST', path: '/events',
      responseHeaders: Object.freeze([]), maxRequestBytes, maxResponseBytes}),
    request({resource, value}) {
      if (resource !== 'events' || !exact(value, ['key', 'note']) ||
          typeof value.key !== 'string' || typeof value.note !== 'string') {
        fail('InvalidExternalEffectValue');
      }
      const prepared = JSON.parse(providerMoon.externalEffectRequestJson(value.key, value.note)) as Readonly<
        {body: string; refused?: string}>;
      if (prepared.refused) fail(prepared.refused);
      // Preserve this provider's original request identity and exact bytes.
      const requestCid = `sha256:${createHash('sha256')
        .update('external_effect:POST:/events\0').update(prepared.body).digest('hex')}`;
      return Object.freeze({method: 'POST', path: '/events', body: prepared.body,
        key: value.key, requestCid});
    },
    classify: ({request, observation}) => JSON.parse(providerMoon.externalEffectObservationJson(
      observation.statusCode, observation.body, request.key)) as RowEffectProjection,
  });
  return Object.freeze({providerMoon, write});
}

const updateRecovery = 'external-event-update';
const updateBounds = Object.freeze({maxRequestBytes: 512, maxResponseBytes: 512, maxTargetBytes: 80});
const eventNote = (value: unknown): value is string | null => value === null ||
  typeof value === 'string' && value.length <= 64 && value.isWellFormed();
const eventPath = (id: string) => '/events/' + id;

function standardUpdateImplementation(specification: RowSourceCredentialProfile) {
  const boundaryCid = cid({origin, namespace: specification.namespaceId, operation: updateOperation});
  const assertResource = (member: Readonly<{kind: string; resource: string}>) => {
    if (member?.kind !== 'update' || member.resource !== 'events') fail('ForeignExternalUpdateMember');
  };
  const write = Object.freeze<RowEffectTextUpdateWrite<UpdateRequest>>({
    kind: 'update', operation: updateOperation, transport: updateBounds,
    targetRead: Object.freeze({operation: targetOperation, transport: updateBounds}),
    standardText: Object.freeze({resource: 'events', identityField: 'id', field: 'note',
      domain: updateRecovery, boundaryCid, maxIdentityUnits: 32, maxTextUnits: 64, maxRecoveryBytes: 1024}),
    async observeTargets({member, entries, readTarget}) {
      assertResource(member);
      const observed = [];
      for (const [index, {request}] of entries.entries()) {
        const value = await readTarget(index, {method: 'GET', path: eventPath(request.id)}, response => {
          if (response.statusCode !== 200) fail('ExternalUpdateTargetUnavailable');
          const row: unknown = JSON.parse(Buffer.from(response.body).toString('utf8'));
          if (!exact(row, ['id', 'note']) || row.id !== request.id || !eventNote(row.note)) fail('ExternalUpdateTargetUnavailable');
          return Object.freeze({identity: row.id, versionCid: cid(row), before: Object.freeze({note: row.note})});
        }, () => {});
        observed.push(value);
      }
      return observed;
    },
    prepareUpdateWrite(member, request, _current, resourceOrigin, selectedRegistration, signal) {
      assertResource(member);
      if (resourceOrigin !== origin || selectedRegistration !== registration) fail('ForeignExternalUpdateSite');
      signal?.throwIfAborted();
      return {method: 'PUT', path: eventPath(request.id), body: request.body};
    },
    project({request, observation}) {
      if (observation.statusCode !== 200) return {kind: 'unclassified-response'};
      const result: unknown = JSON.parse(Buffer.from(observation.body).toString('utf8'));
      if (!exact(result, ['id', 'note']) || result.id !== request.id || result.note !== request.note) {
        return {kind: 'unclassified-response'};
      }
      return {kind: 'typed-success-response', outcome: {state: 'applied', action: 'updated', result: {id: result.id}}};
    },
    footprint: () => ({providerNamespace: registration, resourceKind: 'event', boundaryCid}),
  });
  return Object.freeze({write, limits: Object.freeze({maxRows: 1, maxMembers: 1})});
}
