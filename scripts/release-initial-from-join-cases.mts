// Test inputs and selection only. Public product execution supplies all actual results.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {canonical} from './fixtures/two-source-public-query.mjs';
import type {installTwoSourceFixtures} from './fixtures/two-source-public-query.mjs';

type LeftRow = {id: number; amount: number | null};
type RightRow = {id: number; tag: string};
export type InitialFromJoinVector = {
  expected_fields: {name: string; type: string; nullable: boolean}[];
  expected_rows: (LeftRow & RightRow)[];
  left_rows: LeftRow[];
  right_rows: RightRow[];
};
type BaseEnvironment = Parameters<typeof installTwoSourceFixtures>[0]['fixture']['environments'][string];
type Contract = {kind: string; id: string; version: string; cid: string; body: {fields: Record<string, unknown>}};
type View = {contract_cid: string; connector_id: string; output: {schema: {id: string; version: string; cid: string}}};
type SourceBinding = {source_contract_cid: string; source_view_contract_cid: string};
export type InitialFromJoinEnvironment = Omit<BaseEnvironment, 'source_views' | 'schema_snapshots'> & {
  evidence_bundle_cid: string;
  contract_registry: Contract[];
  source_views: View[];
  connector_catalogs: {catalog_cid: string; connector_id: string; contracts: Contract[]; source_views: View[]}[];
  schema_snapshots: (SourceBinding & {source_ref: string; carrier_schema_contract_cid: string})[];
  connector_capabilities: SourceBinding[];
};
type Environments = {left: InitialFromJoinEnvironment; right: InitialFromJoinEnvironment};

export const initialFromJoinNames = Object.freeze([
  'initial-join-flat', 'initial-join-select-from', 'initial-join-with',
]);
const leftFields = {id: {type: 'number', nullable: false}, amount: {type: 'number', nullable: true}};
const rightFields = {id: {type: 'number', nullable: false}, tag: {type: 'string', nullable: false}};
const cid = (body: unknown) => 'sha256:' + createHash('sha256').update(canonical(body)).digest('hex');
const seal = <T extends object, K extends string>(body: T, key: K): T & Record<K, string> =>
  ({...body, [key]: cid(body)} as T & Record<K, string>);
const compareIdentity = (a: string, b: string) => a < b ? -1 : a > b ? 1 : 0;

export function selectInitialFromJoinCases(vector: InitialFromJoinVector) {
  assert.deepEqual(vector.expected_fields, [
    {name: 'id', type: 'number', nullable: false},
    {name: 'amount', type: 'number', nullable: true},
    {name: 'tag', type: 'string', nullable: false},
  ]);
  assert.equal(vector.expected_rows.length, 4);
  assert.equal(vector.left_rows.length, 3); assert.equal(vector.right_rows.length, 3);
  const projection = 'l.id AS id, l.amount AS amount, r.tag AS tag';
  const join = 'JOIN right_records AS r ON l.id = r.id MAX_OUTPUT_ROWS 10';
  // The duplicate-producing JOIN has no provider-arrival order certificate.
  // A non-null helper is asserted by the existing key Owner, never inferred
  // from these expected values. Projection drops it only after total order.
  const key = 'EXTEND COALESCE(amount, 0) AS initial_join_amount_key |> ASSERT UNIQUE BY (initial_join_amount_key, tag)';
  const order = 'ORDER BY amount ASC NULLS FIRST, tag, initial_join_amount_key';
  const finalProjection = 'SELECT id, amount, tag';
  const columns = vector.expected_fields.map(({name, type, nullable}) => ({name, contract: {type, nullable}}));
  const definitions = [
    ['aql-text', `FROM left_records AS l ${join} |> SELECT ${projection} |> ${key} |> ${order} |> ${finalProjection}`],
    ['sql', `SELECT ${projection} FROM left_records AS l ${join} |> ${key} |> ${order} |> ${finalProjection}`],
    ['aql-text', `WITH joined AS (FROM left_records AS l ${join} |> SELECT ${projection} |> ${key}) FROM joined |> ${order} |> ${finalProjection} |> RESULT answer`],
  ] as const;
  return definitions.map(([format, text], index) => ({name: initialFromJoinNames[index], format, text,
    expected: vector.expected_rows, columns, sourceReadSessionCount: 2}));
}

// Retype only declared reference positions. Business data and unrelated contracts
// are never traversed as references. These are new fixture identities, not old pins.
export function initialFromJoinFixture(vector: InitialFromJoinVector, environments: Environments) {
  selectInitialFromJoinCases(vector);
  const left = structuredClone(environments.left), right = structuredClone(environments.right);
  const old = right.contract_registry.filter(value => value.kind === 'carrier_schema');
  assert.equal(old.length, 1);
  assert.deepEqual(old[0].body.fields, leftFields);
  assert.deepEqual(left.contract_registry.find(value => value.kind === 'carrier_schema')!.body.fields, leftFields);
  const {cid: oldSchemaCid, ...schemaBody} = old[0];
  const schema = seal({...schemaBody, id: 'fixture-initial-join-right-carrier-schema',
    body: {...schemaBody.body, fields: rightFields}}, 'cid');
  const [oldView] = right.source_views; assert.equal(right.source_views.length, 1);
  assert.equal(oldView.connector_id, 'crm/right');
  assert.equal(oldView.output.schema.id, old[0].id);
  assert.equal(oldView.output.schema.version, old[0].version);
  assert.equal(oldView.output.schema.cid, oldSchemaCid);
  const {contract_cid: oldViewCid, ...viewBody} = oldView;
  const view = seal({...viewBody, output: {...viewBody.output,
    schema: {id: schema.id, version: schema.version, cid: schema.cid}}}, 'contract_cid');
  // Environment members are ordered by complete body hash; Catalog contracts
  // below are ordered by their self-CIDs. Retyping changes both orderings.
  right.contract_registry = right.contract_registry.map(value => value.cid === oldSchemaCid ? schema : value)
    .sort((a, b) => compareIdentity(cid(a), cid(b)));
  right.source_views = [view];
  assert.equal(right.connector_catalogs.length, 1);
  const {catalog_cid, ...catalog} = right.connector_catalogs[0];
  assert.deepEqual(catalog.source_views, [oldView]);
  assert.equal(catalog.connector_id, oldView.connector_id);
  right.connector_catalogs = [seal({...catalog,
    contracts: catalog.contracts.map(value => value.cid === oldSchemaCid ? schema : value)
      .sort((a, b) => compareIdentity(a.cid, b.cid)),
    source_views: [view]}, 'catalog_cid')];
  for (const snapshot of right.schema_snapshots) {
    assert.equal(snapshot.source_contract_cid, oldViewCid);
    assert.equal(snapshot.source_view_contract_cid, oldViewCid);
    assert.equal(snapshot.carrier_schema_contract_cid, oldSchemaCid);
    snapshot.source_contract_cid = snapshot.source_view_contract_cid = view.contract_cid;
    snapshot.carrier_schema_contract_cid = schema.cid;
  }
  for (const capability of right.connector_capabilities) {
    assert.equal(capability.source_contract_cid, oldViewCid);
    assert.equal(capability.source_view_contract_cid, oldViewCid);
    capability.source_contract_cid = capability.source_view_contract_cid = view.contract_cid;
  }
  const {evidence_bundle_cid, ...environment} = right;
  return {initialFromJoin: true, rows: {left: vector.left_rows, right: vector.right_rows},
    environments: {left, right: seal(environment, 'evidence_bundle_cid')}};
}

export const releaseInitialFromJoinFixturePaths = Object.freeze([
  'scripts/release-initial-from-join-cases.mjs',
  'scripts/fixtures/release-initial-from-join-worker.mjs',
  'scripts/fixtures/initial-from-join/independent-vector.json',
  'scripts/fixtures/public-query-input.mjs',
  'scripts/fixtures/two-source-public-query.mjs',
  'scripts/fixtures/packed-query-transport-owner.mjs',
  'adapters/host-node/fixtures/two-source/left.environment.json',
  'adapters/host-node/fixtures/two-source/right.environment.json',
]);
