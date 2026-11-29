import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
type CatalogEnvironment = Record<string, Json> & {
  contract_registry: Array<Record<string, Json> & {cid: string}>;
  source_views: Array<Record<string, Json> & {contract_cid: string}>;
  connector_catalogs: Array<Record<string, Json> & {catalog_cid: string}>;
  evidence_bundle_cid: string;
};
type CatalogFixture = {
  environment: CatalogEnvironment;
  independentPreimages: {environment: Json};
};

const fixture = JSON.parse(readFileSync(new URL('./independent-catalog.json', import.meta.url), 'utf8')) as CatalogFixture;
const canonical = (value: Json): string => {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value && typeof value === 'object') return `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`;
  return JSON.stringify(value);
};
const cid = (value: Json) => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;
const omit = (value: Record<string, Json>, key: string) => Object.fromEntries(Object.entries(value).filter(([name]) => name !== key));
const environment = fixture.environment;
for (const member of environment.contract_registry) assert.equal(cid(omit(member, 'cid')), member.cid);
assert.deepEqual(environment.contract_registry.map(cid), environment.contract_registry.map(cid).sort());
for (const view of environment.source_views) assert.equal(cid(omit(view, 'contract_cid')), view.contract_cid);
for (const catalog of environment.connector_catalogs) assert.equal(cid(omit(catalog, 'catalog_cid')), catalog.catalog_cid);
assert.equal(cid(omit(environment, 'evidence_bundle_cid')), environment.evidence_bundle_cid);
assert.deepEqual(omit(environment, 'evidence_bundle_cid'), fixture.independentPreimages.environment);
const source = readFileSync(new URL('../../src/source_frontend/registered_source_context_test.mbt', import.meta.url), 'utf8');
assert.ok(source.includes(`#|${canonical(environment)}`));
console.log('Independent Catalog: 5 contract, view, Catalog and environment hashes + complete-member order + MoonBit bytes match');
