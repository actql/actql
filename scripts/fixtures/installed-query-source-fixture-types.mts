import type * as Installation from '../../packages/local-node/connector-installation.js';
import type {createInstalledRowSource} from '../../adapters/host-node/installed-row-source.mjs';

export type QueryFixtureObservations = {
  sourceIo: number;
  sourceReads: number;
  sourceReadSessions: number;
  sourceReadCommands: {resource: string; columns: string[]; requestWire: string}[];
  acceptedPages: number;
};
export type QueryFixturePage = {
  resource: string;
  columns: readonly string[];
  requestWire: string;
  operation: string;
  signal?: AbortSignal;
  authorizationFor(index: number): unknown;
  chargePage(body: Buffer): unknown;
  consumePage(rows: Record<string, unknown>[], admission: {charge: unknown}): unknown;
};
export type QueryFixtureMoon = {
  clientProgramRowSourceRestoreRelationDeclaration(
    connectorId: string, registration: string, revision: string, wire: string, catalogCid: string | undefined,
  ): unknown;
  clientProgramRowSourceDeclarationJson(declaration: unknown): string;
};
export type QueryFixtureDeclaration = Omit<Installation.RowSourceDeclarationFacts, 'views'> & {
  catalog_cid: string;
  views: readonly {resource: string; source_ref: string; view_cid: string}[];
};
export type QueryFixtureView = {contract_cid: string; output: {schema: {cid: string}}};
export type QueryFixtureContext = {
  root: string;
  principalId: string;
  moon: QueryFixtureMoon;
  baseEnvironmentWire: string;
  runtimeBundleCid: string;
};
export type QueryFixtureProfile = Record<'accountConfigurationWire' | 'connectorId' | 'version', unknown>;
type FixtureSourceOptions = Omit<Parameters<typeof Installation.createInstalledRowSource>[0], 'readOperation' | 'readPages'> & {
  readOperation: Parameters<typeof createInstalledRowSource>[0]['readOperation'];
  readPages(request: QueryFixturePage): unknown;
};
type FixtureHelpers = Pick<typeof Installation, 'rowSourceCheckEnvironment' |
  'installRowSourceAuthorization' | 'openRowSourceCredentialSite' | 'retainInstalledHostInitializationFailure'> & {
  checked(value: unknown): unknown;
  createInstalledRowSource(options: FixtureSourceOptions): Promise<Installation.InstalledRowSource>;
};
type FixtureConnectorEntry = Readonly<{
  name: string;
  registration: string;
  revision: string;
  source: {profileVersion: string; load(): Promise<unknown>};
}>;
export type QueryFixtureInstallation<ConnectorTable> = {
  moon: QueryFixtureMoon;
  helpers: FixtureHelpers;
  createInstalledConnectorTable(entries: readonly FixtureConnectorEntry[]): ConnectorTable;
  directory: string;
};
