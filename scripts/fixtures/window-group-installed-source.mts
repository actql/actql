// Trusted test-only installation. All execution, admission, capture and
// cleanup remain in the installed product's existing RowSource/Run owners.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {windowGroupSourceRows} from './window-group-source-input.mjs';
import type {JsonValue} from '../historical-json.mjs';
import type * as Installation from '../../packages/local-node/connector-installation.js';
import type {createInstalledRowSource as installedRowSource} from '../../adapters/host-node/installed-row-source.mjs';
import type {createInstalledRowSourceAcquisition} from '../../adapters/host-node/installed-row-source-acquisition.mjs';

type SourceRow = (typeof windowGroupSourceRows)[number];
type OriginalSourceRequest = Parameters<NonNullable<Parameters<typeof createInstalledRowSourceAcquisition>[0]['readPages']>>[0];
type PageRequest = Pick<OriginalSourceRequest,
  'resource' | 'columns' | 'requestWire' | 'operation' | 'signal' | 'chargePage' | 'consumePage'> & {
    authorizationFor?(index: number): Promise<unknown>;
  };
type Observations = {
  sourceIo: number;
  sourceReads: number;
  sourceReadSessions: number;
  sourceReadCommands: {resource: string; columns: string[]; requestWire: string}[];
  acceptedPages: number;
  issuedGrants: number;
  closedSites: number;
};
type MoonDeclarations = {
  clientProgramRowSourceRestoreRelationDeclaration(
    connectorId: string, registration: string, revision: string, raw: string, catalog: string | undefined): unknown;
  clientProgramRowSourceDeclarationJson(declaration: unknown): string;
};
type Declared = Omit<Installation.RowSourceDeclarationFacts, 'views'> & {
  catalog_cid: string;
  views: readonly {resource: string; source_ref: string; view_cid: string}[];
};
type FixtureSourceOptions =
  Omit<Parameters<typeof Installation.createInstalledRowSource>[0], 'readOperation' | 'readPages'> & {
    readOperation: Parameters<typeof installedRowSource>[0]['readOperation'];
    readPages(request: PageRequest): unknown;
  };
type Helpers = Pick<typeof Installation, 'checked' | 'rowSourceCheckEnvironment' |
  'installRowSourceAuthorization' | 'openRowSourceCredentialSite' | 'retainInstalledHostInitializationFailure'> & {
    createInstalledRowSource(options: FixtureSourceOptions): Promise<Installation.InstalledRowSource>;
  };
type FixtureConnectorEntry = Readonly<{
  name: string;
  registration: string;
  revision: string;
  source: {profileVersion: string; load(): Promise<unknown>};
}>;
type FixtureInputs<ConnectorTable> = {
  moon: MoonDeclarations;
  helpers: Helpers;
  createInstalledConnectorTable(entries: readonly FixtureConnectorEntry[]): ConnectorTable;
  directory: string;
};
type InstallationContext = {
  root: string;
  principalId: string;
  moon: MoonDeclarations;
  baseEnvironmentWire: string;
  runtimeBundleCid: string;
};

const canonical = (value: JsonValue): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical(value[key])).join(',') + '}'
    : JSON.stringify(value);
const cid = (value: JsonValue) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
const connectorId = 'crm/main';
const registration = 'window_fixture';
const revision = 'window_fixture/0.1';
const version = 'actql-installed-window-fixture/0.1';
// The original Source has duplicate ids and nullable amounts. It has no
// candidate-key or score guarantee; window grouping owns the resulting keys.
export const windowGroupSchemaWire = '{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}}';
export const windowGroupSchemaCid = cid(JSON.parse(windowGroupSchemaWire));
export const windowGroupViewSpecification = Object.freeze({views: Object.freeze([Object.freeze({
  resource: 'r', resource_kind: 'table', schema_wire: windowGroupSchemaWire,
  schema_cid: windowGroupSchemaCid,
})])});
export const windowGroupReadOperations = Object.freeze({r: 'window_fixture:r:read'});

export function createWindowGroupRows() {
  let current = structuredClone(windowGroupSourceRows);
  return {
    read: () => structuredClone(current),
    prepare(rows: unknown = windowGroupSourceRows) {
      assert.ok(Array.isArray(rows));
      if (rows.length !== 0) assert.deepEqual(rows, windowGroupSourceRows);
      current = structuredClone(rows as SourceRow[]);
    },
  };
}

export function createWindowGroupPageDriver(
  observations: Pick<Observations, 'sourceIo' | 'sourceReads' | 'sourceReadSessions' | 'sourceReadCommands' | 'acceptedPages'>,
  rows: ReturnType<typeof createWindowGroupRows>) {
  return async ({resource, columns, requestWire, operation: selectedOperation,
    signal, authorizationFor, chargePage, consumePage}: PageRequest) => {
    signal?.throwIfAborted();
    assert.equal(resource, 'r');
    assert.equal(selectedOperation, windowGroupReadOperations[resource]);
    assert.deepEqual(JSON.parse(requestWire), {});
    // Projection is transport-only. Predicate and aggregation remain in the
    // original common Program; the supplier never filters or deduplicates.
    assert.ok(Array.isArray(columns));
    assert.deepEqual([...columns].sort(), ['amount', 'id']);
    assert(authorizationFor);
    await authorizationFor(0);
    signal?.throwIfAborted();
    observations.sourceReadSessions++;
    observations.sourceReads++;
    observations.sourceIo++;
    observations.sourceReadCommands.push({resource, columns: [...columns], requestWire});
    const pageRows = rows.read().map(row => Object.fromEntries(
      columns.map(name => [name, row[name as keyof SourceRow]])));
    const charge = chargePage(Buffer.from(JSON.stringify(pageRows)));
    await consumePage(pageRows, {charge});
    observations.acceptedPages++;
  };
}

export async function installWindowGroupFixture<ConnectorTable>({moon, helpers,
  createInstalledConnectorTable, directory}: FixtureInputs<ConnectorTable>) {
  const rows = createWindowGroupRows();
  await mkdir(directory, {recursive: true});
  const declaration = helpers.checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, registration, revision, JSON.stringify(windowGroupViewSpecification), undefined));
  const declared: Declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration));
  const bodies = declared.view_bodies.map(wire => JSON.parse(wire) as {
    contract_cid: string; output: {schema: {cid: string}};
  });
  const selected = declared.views.find(view => view.resource === 'r');
  assert.ok(selected);
  const view = bodies.find(body => body.contract_cid === selected.view_cid);
  assert.ok(view);
  const queryAliases = [{name: 'records', sourceRef: selected.source_ref,
    sourceViewContractCid: view.contract_cid, schemaContractCid: view.output.schema.cid}];
  const accountConfigurationWire = canonical({
    version: 'actql-execution-account-config/0.1', account_id: 'window-fixture',
    entries: [{entry_id: 'read', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true},
      operation: {any_of: ['read']}, exclusions: []}],
  });
  const sourceProfilePath = join(directory, 'source-profile.json');
  await writeFile(sourceProfilePath, canonical({version, connectorId,
    accountConfigurationWire, queryAliases}), {flag: 'wx'});
  const observations: Observations = {sourceIo: 0, sourceReads: 0, sourceReadSessions: 0,
    sourceReadCommands: [], acceptedPages: 0, issuedGrants: 0, closedSites: 0};
  const profileKeys = ['accountConfigurationWire', 'connectorId', 'version'];
  const check = (profile: Record<string, unknown>) => {
    assert.deepEqual(Object.keys(profile).sort(), profileKeys);
    assert.equal(profile.version, version);
    assert.equal(profile.connectorId, connectorId);
    assert.equal(profile.accountConfigurationWire, accountConfigurationWire);
    return profile;
  };
  const module = {
    check,
    identityParts: (profile: Record<string, unknown>) => [profile, windowGroupViewSpecification],
    async load(profile: Record<string, unknown>, {root, principalId, moon: installedMoon,
      baseEnvironmentWire, runtimeBundleCid}: InstallationContext) {
      check(profile);
      const restored = helpers.checked(installedMoon.clientProgramRowSourceRestoreRelationDeclaration(
        connectorId, registration, revision, JSON.stringify(windowGroupViewSpecification), declared.catalog_cid));
      const current: Declared = JSON.parse(installedMoon.clientProgramRowSourceDeclarationJson(restored));
      const environment = helpers.rowSourceCheckEnvironment(baseEnvironmentWire, current);
      const authorization = await helpers.installRowSourceAuthorization({
        accountConfiguration: accountConfigurationWire, principalId, root,
        connectorRegistration: registration});
      const siteDirectory = join(root, 'window-fixture-site');
      await mkdir(siteDirectory, {recursive: true});
      const credentialPrivateKeyPath = join(siteDirectory, 'credential.pem');
      const keys = generateKeyPairSync('ed25519');
      await writeFile(credentialPrivateKeyPath,
        keys.privateKey.export({type: 'pkcs8', format: 'pem'}), {flag: 'wx', mode: 0o600});
      const site = await helpers.openRowSourceCredentialSite({
        profile: {resourceOrigin: 'https://window.fixture.invalid', namespaceId: 'windows',
          environment: 'fixture', siteKey: 'windows', siteGeneration: 1,
          credentialAuthorityId: 'window-fixture', credentialKeyId: 'fixture',
          credentialPrivateKeyPath, journalRoot: join(siteDirectory, 'journal')},
        principalId, authorization, connection: 'window_fixture:rows',
        connectorRegistration: registration, connectorRevision: revision,
        runtimeBundleCid, commonMoon: installedMoon,
        resolveSecret: async () => { throw new Error('WindowFixtureHasNoRemoteSecret'); },
        admitsApprovalTarget(binding) {
          const candidate = binding as {catalog_cid?: string; resource?: string} | undefined;
          return candidate?.catalog_cid === current.catalog_cid && candidate?.resource === 'r';
        },
      });
      const observedSite = {...site,
        issueReadGrant(options: Parameters<typeof site.issueReadGrant>[0]) {
          const grant = site.issueReadGrant(options);
          observations.issuedGrants++;
          return grant;
        },
        close() { site.close(); observations.closedSites++; },
      };
      try {
        return await helpers.createInstalledRowSource({moon: installedMoon,
          declaration: restored as Installation.ConnectorRuntimeHandle, declared: current, environmentWire: environment.wire,
          connectorId, connectorRegistration: registration,
          connectorRevision: revision, site: observedSite, authorization,
          readOperation: windowGroupReadOperations,
          physicalTarget: (resource, fields) => ({resource, fields: [...fields], catalog_cid: current.catalog_cid}),
          bindingCid: cid({version: 'actql-window-fixture-binding/0.1',
            contextCid: authorization.context.contextCid, catalogCid: current.catalog_cid}),
          limits: {maxPages: 1, maxPageBytes: 4096, maxPageRows: 4, maxCaptureRows: 4},
          readPages: createWindowGroupPageDriver(observations, rows)});
      } catch (cause) {
        throw await helpers.retainInstalledHostInitializationFailure(cause,
          {sourceProfile: observedSite});
      }
    },
  };
  const connectorTable = createInstalledConnectorTable([{name: registration,
    registration, revision, source: {profileVersion: version, load: async () => module}}]);
  return {connectorTable, sourceProfilePath, observations, prepareCase: (value?: unknown) => rows.prepare(value)};
}
