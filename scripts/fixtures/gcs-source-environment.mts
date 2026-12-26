import assert from 'node:assert/strict';
import {declaredSourceFixtureEnvironment} from './declared-source-environment.mjs';

type Runtime = Readonly<{fixtureGcsSourcePublicationData(profile: string): string | undefined}>;
type Catalog = Parameters<typeof declaredSourceFixtureEnvironment>[1] & {catalog_cid: string};
type Declaration = Catalog & {views: readonly Readonly<{
  resource: string; source_ref: string; view_cid: string; carrier_schema_cid: string;
}>[]};

export const gcsSourceFixtureRuntimeUrl = new URL(
  '../../_build/js/release/build/connectors/gcs/fixtures/object_source_node/object_source_node.js',
  import.meta.url,
);
const moon: Runtime = await import(gcsSourceFixtureRuntimeUrl.href);

// Materialize the authored Catalog and Mapping that the adopted Host checks.
export function gcsSourceFixtureData(profile: object) {
  const data = moon.fixtureGcsSourcePublicationData(JSON.stringify(profile));
  assert(typeof data === 'string', 'GCS adoption publication data unavailable');
  const {declaration, publication, mapping} = JSON.parse(data) as {
    declaration: string; publication: string; mapping: string;
  };
  const declared = JSON.parse(declaration) as Declaration;
  const catalog = {...declared, ...JSON.parse(publication)} as Declaration;
  return {declared, catalog, mapping};
}

export function gcsSourceFixtureEnvironment(base: string, {catalog, mapping}: ReturnType<typeof gcsSourceFixtureData>) {
  return declaredSourceFixtureEnvironment(base, catalog, [mapping]);
}
