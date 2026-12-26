// Independent test authoring, not a product catalog builder. Only declared
// source schema changes; every affected preimage is resealed with Node SHA-256.
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';

type FieldContract = Readonly<{type: string; nullable?: boolean; precision?: number; scale?: number}>;
type Contract = {cid: string; kind?: string; body?: unknown};
type Catalog = {contracts: Contract[]; catalog_cid: string; source_views: object[]};
type Environment = {
  evidence_bundle_cid: string;
  contract_registry: Contract[];
  connector_catalogs: Catalog[];
  source_views: {
    contract_cid: string;
    output: {facts: {cid: string}};
    pushdown: {contract: {cid: string}; operations: string[]};
  }[];
};

export const canonical = (value: unknown): string => Array.isArray(value) ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical((value as Record<string, unknown>)[key])}`).join(',')}}`
    : JSON.stringify(value);
export const hash = (value: unknown) => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;
function seal(value: object, key: string) {
  const body: Record<string, unknown> = { ...value };
  delete body[key];
  (value as Record<string, unknown>)[key] = hash(body);
}
function replace(value: unknown, oldCid: string, newCid: string): unknown {
  if (Array.isArray(value)) return value.map(item => replace(item, oldCid, newCid));
  if (value !== null && typeof value === 'object') return Object.fromEntries(
    Object.entries(value).map(([key, item]) => [key, replace(item, oldCid, newCid)]),
  );
  return value === oldCid ? newCid : value;
}

export function typedCatalog(seed: Environment, fieldContract: FieldContract,
  sourceOrder?: {key: boolean; limit: boolean; fields?: Readonly<Record<string, FieldContract>>}) {
  let environment = structuredClone(seed);
  const expected = environment.evidence_bundle_cid;
  seal(environment, 'evidence_bundle_cid');
  assert.equal(environment.evidence_bundle_cid, expected);
  const contract = environment.contract_registry.find(item => item.kind === 'carrier_schema')!;
  const previousContract = contract.cid;
  Object.assign((contract.body as {fields: Record<string, FieldContract>}).fields,
    sourceOrder?.fields, {amount: fieldContract});
  seal(contract, 'cid');
  for (const catalog of environment.connector_catalogs) {
    catalog.contracts = catalog.contracts.map(item => item.cid === previousContract ? structuredClone(contract) : item);
  }
  environment = replace(environment, previousContract, contract.cid) as Environment;
  const view = environment.source_views[0];
  if (sourceOrder !== undefined) {
    const operations = sourceOrder.limit ? ['order_by', 'limit'] : ['order_by'];
    const contracts = [[view.output.facts.cid,
      sourceOrder.key ? {relation_keys: {candidate_keys: [['id']]}} : {}],
    [view.pushdown.contract.cid, {version: 'actql-source-view-pushdown/0.1',
      carrier: 'relation', operations}]] as const;
    for (const [previous, body] of contracts) {
      const entry = environment.contract_registry.find(item => item.cid === previous)!;
      entry.body = body;
      seal(entry, 'cid');
      for (const catalog of environment.connector_catalogs) {
        catalog.contracts = catalog.contracts.map(item => item.cid === previous ? structuredClone(entry) : item);
      }
      environment = replace(environment, previous, entry.cid) as Environment;
    }
    environment.source_views[0].pushdown.operations = operations;
    // Keep the same changed member inside the catalog before resealing it.
    for (const catalog of environment.connector_catalogs) {
      const member = catalog.source_views.find(view =>
        'contract_cid' in view && view.contract_cid === environment.source_views[0].contract_cid);
      if (member !== undefined) Object.assign(member, environment.source_views[0]);
    }
  }
  const updatedView = environment.source_views[0];
  const previousView = updatedView.contract_cid;
  seal(updatedView, 'contract_cid');
  environment = replace(environment, previousView, updatedView.contract_cid) as Environment;
  for (const catalog of environment.connector_catalogs) {
    catalog.contracts.sort((a, b) => a.cid < b.cid ? -1 : a.cid > b.cid ? 1 : 0);
    seal(catalog, 'catalog_cid');
  }
  environment.contract_registry.sort((a, b) => hash(a) < hash(b) ? -1 : hash(a) > hash(b) ? 1 : 0);
  seal(environment, 'evidence_bundle_cid');
  return environment;
}
