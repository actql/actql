// Controlled Site callers import the genuine generated JS module. Ordinary
// TypeScript can precede its generation, so use the same installed Site ports.
declare module '*_build/js/release/build/connectors/salesforce/host_node/host_node.js' {
  type Loaded = typeof import('../host/installed-salesforce-site.mjs').loadInstalledSalesforceSite;
  type Runtime = NonNullable<Parameters<Loaded>[1]>['salesforceMoon'];
  type Resolver = import('../host/salesforce-resource-resolver.mjs').ResourceResolutionRuntime;
  export const salesforceCatalogObservationJson: Runtime['salesforceCatalogObservationJson'];
  export const salesforcePrepareWriteProjection: Resolver['salesforcePrepareWriteProjection'];
  export function salesforcePrepareWriteBody(projection: unknown, body: Uint8Array, bytes: number,
    nodes: number, depth: number): unknown;
  export function salesforcePrepareSingleWriteRequest(body: unknown, apiVersion: string, kind: number, target: string,
    targetInteger: number, pathBytes: number, targetBytes: number, bodyBytes: number): unknown;
}
