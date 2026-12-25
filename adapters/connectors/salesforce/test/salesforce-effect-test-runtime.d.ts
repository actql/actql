// Controlled Site callers import the genuine generated JS module. Ordinary
// TypeScript can precede its generation, so use the same installed Site ports.
declare module '*_build/js/release/build/connectors/salesforce/host_node/host_node.js' {
  type Loaded = typeof import('../host/installed-salesforce-site.mjs').loadInstalledSalesforceSite;
  type Runtime = NonNullable<Parameters<Loaded>[1]>['salesforceMoon'];
  type TargetRuntime = Parameters<typeof import('../site/salesforce-target-observation.mjs').observeSalesforceTargetSet>[0]['moon'];
  export const salesforceDriveTargetHttp: TargetRuntime['salesforceDriveTargetHttp'];
  export const salesforceHttpTargetLimitsValid: TargetRuntime['salesforceHttpTargetLimitsValid'];
  type Rebuild = typeof import('../host/salesforce-effect-request-recovery.mjs').recoverCapturedSalesforceSingleRequests;
  export const salesforceCatalogObservationJson: Runtime['salesforceCatalogObservationJson'];
  export function salesforcePrepareReadProjection(observation: unknown, namespace: string,
    principal: string, environment: string, connectionRevision: string, organization: string,
    site: string, generation: number, registration: string, connectorRevision: string,
    origin: string, invocation: string, dispatch: string, catalogSync: string, resource: string,
    fields: readonly string[], maxSoqlBytes: number): unknown;
  export const salesforcePrepareWriteProjection: Parameters<Rebuild>[0]['moon']['salesforcePrepareWriteProjection'];
  export function salesforcePrepareWriteBody(projection: unknown, body: Uint8Array, bytes: number,
    nodes: number, depth: number): unknown;
  export function salesforcePrepareSingleWriteRequest(body: unknown, apiVersion: string, kind: number, target: string,
    targetInteger: number, pathBytes: number, targetBytes: number, bodyBytes: number): unknown;
}

// The physical construction tests also lend their existing Salesforce caller
// to this suite. Project the operations this consumer uses.
declare module '*/host-node/fixtures/bound-construction-actual.fixture.mjs' {
  type LoadSource = typeof import('../../../host-node/installed-source.mjs').loadInstalledSource;
  type Source = Pick<NonNullable<Awaited<ReturnType<LoadSource>>>, 'close'>;
  type Loader = Pick<Parameters<LoadSource>[1], 'connectorTable'>;
  type SalesforceSelection = Readonly<{path: string; role: 'source'}>;
  export function boundConstructionActualFixture(test: Pick<import('node:test').TestContext, 'after' | 'diagnostic'>): Promise<{
    salesforceProfile(): Promise<SalesforceSelection>;
    load(profile: SalesforceSelection, options: Loader): Promise<Source>;
    sources: readonly Source[];
    retire(): boolean;
    close(): Promise<void>;
  }>;
}
