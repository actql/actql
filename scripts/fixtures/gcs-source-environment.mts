import assert from 'node:assert/strict';
import {rowSourceCheckEnvironment} from '../../adapters/host-node/installed-row-source-environment.mjs';

type Runtime = Readonly<{clientProgramGcsSourcePublicationData(profile: string): string | undefined}>;
type Catalog = Parameters<typeof rowSourceCheckEnvironment>[1] & {catalog_cid: string};
type Declaration = Catalog & {views: readonly Readonly<{
  resource: string; source_ref: string; view_cid: string; carrier_schema_cid: string;
}>[]};

// Materialize the same authored Catalog and Mapping that the adopted Host
// checks. The Host issues the actual Reference under its current Site.
export function gcsSourceFixtureData(moon: Runtime, profile: object) {
  const data = moon.clientProgramGcsSourcePublicationData(JSON.stringify(profile));
  assert(typeof data === 'string', 'GCS adoption publication data unavailable');
  const {declaration, publication, mapping} = JSON.parse(data) as {
    declaration: string; publication: string; mapping: string;
  };
  const declared = JSON.parse(declaration) as Declaration;
  const catalog = {...declared, ...JSON.parse(publication)} as Declaration;
  return {declared, catalog, mapping};
}

export function gcsSourceFixtureEnvironment(base: string, {catalog, mapping}: ReturnType<typeof gcsSourceFixtureData>) {
  return rowSourceCheckEnvironment(base, catalog, [mapping]);
}
