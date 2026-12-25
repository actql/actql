import {contentCid} from '../../adapters/host-node/local-account-config.mjs';
import {rowSourceCheckEnvironment} from '../../adapters/host-node/installed-row-source-environment.mjs';
import {gcsCollectionUploadMapping, prepareGcsCollectionTarget}
  from '../../adapters/connectors/gcs/host/gcs-collection-target.mjs';
import {gcsUploadCatalogDeclaration} from '../../adapters/connectors/gcs/host/gcs-upload-declaration.mjs';
import type {restoreGcsSourceDeclaration} from '../../adapters/connectors/gcs/test/gcs-source-declaration.fixture.mjs';

type Provider = Parameters<typeof prepareGcsCollectionTarget>[0] &
  Parameters<typeof gcsUploadCatalogDeclaration>[0];
type Declaration = ReturnType<typeof restoreGcsSourceDeclaration>['declared'];
type Profile = Readonly<{connectorId: string; project: string; bucket: string; prefix: string}>;

// Author the adoption DATA. The Host still issues the collection ResourceRef
// from its own adopted Site; no reference or grant from this fixture escapes.
export function gcsSourceFixtureData(provider: Provider, declared: Declaration, profile: Profile, site: unknown) {
  const limits = {maxBytes: 4_000_000, maxNodes: 400_000, maxDepth: 64};
  const wire = gcsUploadCatalogDeclaration(provider, JSON.stringify(declared), profile.connectorId, limits);
  const catalog = JSON.parse(wire) as Parameters<typeof rowSourceCheckEnvironment>[1] & {catalog_cid: string};
  const collection = prepareGcsCollectionTarget(provider, {
    project: profile.project, bucket: profile.bucket, prefix: profile.prefix,
    targetRef: `connector://${profile.connectorId}/objects`, resourceKind: 'file_collection',
    catalogCid: catalog.catalog_cid, installationCid: contentCid({profile, site}), ...limits,
  });
  const mapping = gcsCollectionUploadMapping(collection, wire, profile.connectorId, limits);
  return {catalog, wire, mapping};
}

export function gcsSourceFixtureEnvironment(provider: Provider, base: string, declared: Declaration,
  profile: Profile, site: unknown) {
  const {catalog, mapping} = gcsSourceFixtureData(provider, declared, profile, site);
  return rowSourceCheckEnvironment(base, catalog, [mapping]);
}
