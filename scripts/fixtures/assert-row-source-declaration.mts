import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {checked} from '../../adapters/host-common/runtime-result.mjs';
import type {FixtureSourceDeclaration} from './declared-source-environment.mjs';

// This checkout-only fixture never enters a packed runtime.
const {fixtureCatalogData}: {
  fixtureCatalogData(id: string, registration: string, revision: string,
    views: string, expected?: string): unknown;
} = await import(new URL(
  '../../_build/js/release/build/client_row_source_host/fixtures/catalog_data/catalog_data.js',
  import.meta.url).href);

export function sourceCatalogData(connectorId: string, registration: string, revision: string,
  views: string, expectedCatalogCid?: string): string {
  const wire = checked(fixtureCatalogData(
    connectorId, registration, revision, views, expectedCatalogCid));
  assert.equal(typeof wire, 'string');
  return wire as string;
}

export function assertRowSourceDeclaration(
  expected: FixtureSourceDeclaration & {catalog_cid: string},
  connectorId: string, registration: string, revision: string,
  view: {resource: string; resource_kind: string; schema_wire: string; facts_wire: string},
) {
  const schema_cid = 'sha256:' + createHash('sha256').update(view.schema_wire).digest('hex');
  const actual = JSON.parse(sourceCatalogData(
    connectorId, registration, revision, JSON.stringify({views: [{...view, schema_cid}]}),
    expected.catalog_cid)) as Record<string, unknown>;
  for (const [key, value] of Object.entries(expected)) assert.deepEqual(actual[key], value, key);
}
