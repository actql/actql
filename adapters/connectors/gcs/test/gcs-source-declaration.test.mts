import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {sourceCatalogData} from '../../../../scripts/fixtures/assert-row-source-declaration.mjs';
import {admitFixtureEnvironment, host} from '../../../../scripts/fixtures/source-program.fixture.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {declaredSourceFixtureEnvironment, sourceFixtureLookupPolicy} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {gcsFixtureReadLimits, checkInstalledGcsSourceProfile, prepareGcsSourceDeclarationInputs,
  GCS_REGISTRATION, GCS_REVISION, type OriginalDeclaration} from './gcs-source-declaration.fixture.mjs';

const objectFixture = await import(new URL(
  '../../../../_build/js/release/build/connectors/gcs/fixtures/object_source_node/object_source_node.js', import.meta.url).href) as {
    fixtureGcsObjectDataWire(schemaWire: string, rowWire: string): unknown;
  };
type CompleteDeclaration = OriginalDeclaration & Parameters<typeof declaredSourceFixtureEnvironment>[1];
type Catalog = {source_views: {acquisition: {authority: string; kind: string; correlation?: unknown}}[]};
type SchemaContract = {cid: string; body: {fields: Record<string, {type: string; nullable: boolean; precision?: number; scale?: number}>}};
type ProjectStep = {from: string; as: string; filter?: string; select?: string[];
  assert_rows?: {unique_by: string[]}; sort?: Record<string, string>[]};

function restore(profile: unknown, expectedCatalogCid?: string,
  options?: Parameters<typeof prepareGcsSourceDeclarationInputs>[1]) {
  const inputs = prepareGcsSourceDeclarationInputs(profile, options);
  const project = (views: readonly object[], expected?: string) => JSON.parse(sourceCatalogData(
    inputs.connectorId, GCS_REGISTRATION, GCS_REVISION, JSON.stringify({views}), expected)) as CompleteDeclaration;
  const initial = project(inputs.initialViews);
  const declared = project(inputs.deriveFinalViews(initial), expectedCatalogCid);
  return {declared, scopeCid: inputs.scopeCid, versionCid: inputs.versionCid};
}

const baseWire = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
const profile = () => ({version: 'actql-installed-gcs-source/0.1', connectorId: 'storage',
  project: 'fixture-project', bucket: 'actql-fixture', prefix: 'test/e\u0301/',
  mediaType: 'application/pdf', siteProfilePath: '/fixture/site.json', accountConfigurationWire: '{}',
  limits: {...gcsFixtureReadLimits}});

test('GCS two-view declaration binds current Query evidence and refuses old objects Catalog substitution', () => {
  // The query-acquisition contract transition advanced the capability pin
  // on both Views without changing their Catalog identity. Keep the authored
  // duration in this pinned vector. The adopted Source tests use the current bound.
  const originalVector = {listingDurationMs: 10000};
  const declared = restore(profile(), undefined, originalVector).declared;
  const queryEvidenceCid = 'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3';
  assert.equal(declared.catalog_cid,
    'sha256:8f89f35c41829a021e74d721c0be3fb6b8512fb8fdc10e2647abc1c66eafc5cf');
  const catalog = JSON.parse(declared.catalog) as {
    source_views: {contract_cid: string; output: {data_policy: {cid: string}; schema: {cid: string}}}[];
  };
  // The Catalog pin covers both Views. Evidence is separately versioned.
  assert.equal(declared.evidence_capabilities.length, 2);
  assert.equal(declared.evidence_schemas.length, 2);
  for (const resource of ['files', 'contents']) {
    const index = declared.views.findIndex(value => value.resource === resource);
    assert.notEqual(index, -1);
    const source_ref = `connector://storage/${resource}#records`;
    const view = catalog.source_views.find(value =>
      value.contract_cid === declared.views[index].view_cid);
    assert.ok(view);
    const snapshot = {read_mode: 'snapshot', source_contract_cid: view.contract_cid,
      source_ref, source_view_contract_cid: view.contract_cid};
    assert.deepEqual(JSON.parse(declared.evidence_capabilities[index]), {
      ...snapshot, capability_contract_cids: [queryEvidenceCid]});
    assert.deepEqual(JSON.parse(declared.evidence_schemas[index]), {
      ...snapshot, carrier_schema_contract_cid: view.output.schema.cid,
      data_classification: 'unknown', output_carrier: 'relation',
      source_data_policy_cid: view.output.data_policy.cid});
  }
  const oldObjectsCatalog = 'sha256:ac2a85c1b2979f61a3d71cec092eeb5d5735b9a18ef789b8faa686dcda2e205d';
  const current = restore(profile(), undefined, {...originalVector, includeObjects: true});
  assert.notEqual(current.declared.catalog_cid, oldObjectsCatalog);
  assert.throws(() => restore(profile(), oldObjectsCatalog,
    {...originalVector, includeObjects: true}), {code: 'MoonBitHostFailure'});
  const same = restore(profile(), current.declared.catalog_cid,
    {...originalVector, includeObjects: true});
  assert.equal(same.declared.catalog, current.declared.catalog);
});

test('GCS declares listing and content as separate common Catalog acquisitions', () => {
  const input = profile();
  const restored = restore(input);
  const catalog: Catalog = JSON.parse(restored.declared.catalog);
  const listing = catalog.source_views.find(value => value.acquisition.authority === 'read_metadata');
  const capture = catalog.source_views.find(value => value.acquisition.authority === 'read_content');
  assert.equal(catalog.source_views.length, 2);
  assert.ok(listing && capture);
  assert.equal(listing.acquisition.kind, 'scan');
  const filesView = restored.declared.views.find(value => value.resource === 'files');
  const contentsView = restored.declared.views.find(value => value.resource === 'contents');
  assert.ok(filesView && contentsView);
  assert.notEqual(filesView.source_ref, contentsView.source_ref);
  assert.equal(capture.acquisition.kind, 'fetch');
  assert.deepEqual(capture.acquisition.correlation, {request_fields: ['resource', 'version'],
    response_fields: ['resource', 'version'], identity: ['resource', 'version'], cardinality: 'one'});
  const environment = declaredSourceFixtureEnvironment(baseWire.trimEnd(), restored.declared);
  const checkedEnvironment = admitFixtureEnvironment(environment);
  const document = {version: 'actql/0.1', id: 'gcs-declaration-check', stages: [{id: 'stage', inputs: {},
    steps: [{values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 1}]}, as: 'rows'}],
    results: {r: {from: 'rows', fields: ['id']}}}], results: {r: {from: {stage: 'stage', result: 'r'}}}};
  assert.ok(checked(host.clientValuesHostPrepare(
    JSON.stringify(document), 'json', checkedEnvironment, undefined, undefined)));
  const repeated = restore(input, restored.declared.catalog_cid);
  assert.equal(repeated.declared.catalog, restored.declared.catalog);
  assert.equal(repeated.scopeCid, restored.scopeCid);
  assert.deepEqual(repeated.declared.contracts, restored.declared.contracts);
});

test('exact decomposed/composed GCS scope strings never share a declaration scope identity', () => {
  const input = profile();
  const original = restore(input);
  const composed = restore({...input, prefix: 'test/é/'});
  assert.notEqual(original.scopeCid, composed.scopeCid);
  assert.notEqual(original.declared.catalog_cid, composed.declared.catalog_cid);
  assert.equal(original.versionCid, composed.versionCid);
});

test('ordinary objects declare exact signed64 contracts and genuine Sources beside the unchanged listing', () => {
  const input = profile(), legacy = restore(input);
  const original = restore(input, undefined, {includeObjects: true});
  assert.equal(original.declared.views.length, 3);
  assert.deepEqual(original.declared.views.find(view => view.resource === 'files'),
    legacy.declared.views.find(view => view.resource === 'files'));
  assert.notEqual(original.declared.catalog_cid, legacy.declared.catalog_cid);
  const catalog: Catalog = JSON.parse(original.declared.catalog);
  const objects = original.declared.views.find(view => view.resource === 'objects');
  assert.ok(objects);
  const schema = original.declared.contracts.map((wire): SchemaContract => JSON.parse(wire))
    .find(value => value.cid === objects.carrier_schema_cid);
  assert.ok(schema);
  for (const field of ['size', 'generation', 'metageneration']) {
    assert.deepEqual(schema.body.fields[field], {nullable: false, type: 'int64'});
  }
  assert.deepEqual(schema.body.fields.metadata, {nullable: true, type: 'json'});
  const environment = declaredSourceFixtureEnvironment(baseWire.trimEnd(), original.declared);
  const checkedEnvironment = admitFixtureEnvironment(environment);
  const steps: ProjectStep[] = [{from: 'objects', filter: 'name IS NOT NULL', as: 'listed'},
    {from: 'listed', select: ['resource', 'version', 'name', 'size', 'content_type', 'generation',
      'metageneration', 'storage_class', 'updated', 'md5', 'crc32c', 'metadata'], as: 'rows'}];
  const stage = {id: 's',
    inputs: {objects: {connector: 'storage', resource: 'objects', view: 'records', request: {prefix: null}}},
    steps, results: {r: {from: 'rows', fields: ['name', 'size', 'generation', 'metageneration', 'metadata']}}};
  const document = {version: 'actql/0.1', id: 'gcs-real-object-source', stages: [stage],
    results: {r: {from: {stage: 's', result: 'r'}}}};
  const prepare = () => checked(host.clientValuesHostPrepare(
    JSON.stringify(document), 'json', checkedEnvironment, undefined, undefined));
  assert.throws(prepare, {code: 'MoonBitHostFailure'},
    'a JSON-bearing Source Result cannot invent deterministic publication order');
  steps.push(
    {from: 'rows', assert_rows: {unique_by: ['name']}, as: 'unique_names'},
    {from: 'unique_names', sort: [{name: 'asc'}], as: 'ordered'});
  stage.results.r.from = 'ordered';
  assert.ok(prepare());
  assert.equal(catalog.source_views.length, 3);
});

test('actual installed object contracts consume GCS Int64 in its own logical domain and metadata as exact JSON', async () => {
  const original = restore(profile(), undefined, {includeObjects: true});
  const objects = original.declared.views.find(view => view.resource === 'objects');
  assert.ok(objects);
  const schema = original.declared.contracts.map((wire): SchemaContract => JSON.parse(wire))
    .find(value => value.cid === objects.carrier_schema_cid);
  assert.ok(schema);
  const row = JSON.stringify({bucket: 'bucket', name: 'in/test.csv', generation: '9007199254740993', metageneration: '2',
    size: '9223372036854775807', metadata: {
      'actql-request': 'private', $json: 'user', 'e\u0301': 'e\u0301\r\n',
    }});
  const wire = checked(objectFixture.fixtureGcsObjectDataWire(JSON.stringify(schema.body.fields), row));
  assert.equal(wire,
    '["9223372036854775807","9007199254740993","2",{"$json":{"$json":"user","e\u0301":"e\u0301\\r\\n"}}]');
  const wrong = structuredClone(schema.body.fields);
  wrong.size = {type: 'string', nullable: false};
  assert.throws(() => checked(objectFixture.fixtureGcsObjectDataWire(JSON.stringify(wrong), row)),
    'the same textual transport must not masquerade as an admitted String carrier');
  wrong.size = {type: 'decimal', precision: 19, scale: 0, nullable: false};
  assert.throws(() => checked(objectFixture.fixtureGcsObjectDataWire(JSON.stringify(wrong), row)),
    'equal emitted text must not substitute the old Decimal logical domain');
  for (const size of ['0', '9007199254740992', '9007199254740993', '9223372036854775807']) {
    const cells = JSON.parse(row); cells.size = size;
    const projected = checked(objectFixture.fixtureGcsObjectDataWire(
      JSON.stringify(schema.body.fields), JSON.stringify(cells)));
    assert.ok(typeof projected === 'string');
    assert.equal(JSON.parse(projected)[0], size);
  }
  for (const size of ['9223372036854775808', '01', '-0', '1.0', 1]) {
    const cells = JSON.parse(row); cells.size = size;
    assert.throws(() => checked(objectFixture.fixtureGcsObjectDataWire(
      JSON.stringify(schema.body.fields), JSON.stringify(cells))),
    'signed64 admission must neither round, parse a Number nor widen the declared domain');
  }
});

test('ordinary contents declares five public fields and retains its original lookup identity', () => {
  const input = profile(), legacy = restore(input);
  const ordinary = restore(input, undefined, {includeObjects: true});
  const carrier = (owner: ReturnType<typeof restore>, resource: string) => {
    const view = owner.declared.views.find(value => value.resource === resource);
    assert.ok(view);
    const contract = owner.declared.contracts.map((wire): SchemaContract => JSON.parse(wire))
      .find(value => value.cid === view.carrier_schema_cid);
    assert.ok(contract);
    return contract.body.fields;
  };
  const fields = carrier(ordinary, 'contents'), old = carrier(legacy, 'contents');
  assert.deepEqual(Object.keys(fields).sort(), ['content', 'media_type', 'name', 'resource', 'version']);
  assert.deepEqual(fields.name, {nullable: false, type: 'string'});
  assert.deepEqual(fields.media_type, {nullable: false, type: 'string'});
  for (const name of ['content', 'resource', 'version']) assert.deepEqual(fields[name], old[name]);
  assert.deepEqual(Object.keys(old).sort(), ['content', 'resource', 'version']);
  const contentsView = ordinary.declared.views.find(value => value.resource === 'contents');
  const previousView = legacy.declared.views.find(value => value.resource === 'contents');
  assert.ok(contentsView && previousView);
  assert.notEqual(contentsView.carrier_schema_cid, previousView.carrier_schema_cid);
  const catalog: Catalog = JSON.parse(ordinary.declared.catalog);
  const previousCatalog: Catalog = JSON.parse(legacy.declared.catalog);
  const acquisition = catalog.source_views.find(value => value.acquisition.authority === 'read_content')?.acquisition;
  const previous = previousCatalog.source_views.find(value => value.acquisition.authority === 'read_content')?.acquisition;
  assert.ok(acquisition && previous);
  assert.deepEqual(acquisition, previous,
    'preserve the complete existing request schema, modes and correlation, not a new fetch policy');
  assert.equal(acquisition.kind, 'fetch');
  assert.equal(acquisition.authority, 'read_content');
  assert.deepEqual(acquisition.correlation, {request_fields: ['resource', 'version'],
    response_fields: ['resource', 'version'], identity: ['resource', 'version'], cardinality: 'one'});
});

test('the actual checker binds original resource/version lookup to public content companion columns', () => {
  const input = profile();
  const policy = {version: 'actql-lookup-execution-policy/0.1',
    max_network_attempts_per_request: 3, max_request_bytes_per_attempt: 4096,
    max_total_request_bytes: 73728, max_total_response_bytes: 49152,
    max_total_decoded_response_bytes: 49152, max_total_duration_ms: 30000};
  const selectedBase = sourceFixtureLookupPolicy(baseWire, policy);
  const program = {version: 'actql/0.1', id: 'gcs-original-content-columns', stages: [{id: 's', inputs: {
    files: {connector: 'storage', resource: 'files', view: 'records',
      request: {paths: ['test/e\u0301/invoice.pdf'], glob: null}},
    contents: {connector: 'storage', resource: 'contents', view: 'records'},
  }, steps: [
    {from: 'files', filter: 'name IS NOT NULL', as: 'listed'},
    {from: 'listed', select: ['resource', 'version', 'name', 'path', 'media_type', 'size_bytes', 'modified_at'], as: 'listing'},
    {join: {left: 'listing', with: 'contents', kind: 'inner',
      on: [{left: 'resource', right: 'resource'}, {left: 'version', right: 'version'}],
      select: {name: 'right.name', media_type: 'right.media_type', content: 'right.content', version: 'right.version'}}, as: 'rows'},
    {from: 'rows', assert_rows: {unique_by: ['name']}, as: 'unique_names'},
    {from: 'unique_names', sort: [{name: 'asc'}], as: 'ordered'},
  ], results: {r: {from: 'ordered', fields: ['name', 'media_type', 'content', 'version']}}}],
  results: {r: {from: {stage: 's', result: 'r'}}}};
  for (const includeObjects of [false, true]) {
    const original = restore(input, undefined, {includeObjects});
    const environment = declaredSourceFixtureEnvironment(selectedBase, original.declared);
    const checkedEnvironment = admitFixtureEnvironment(environment);
    const prepare = () => checked(host.clientValuesHostPrepare(
      JSON.stringify(program), 'json', checkedEnvironment, undefined, undefined));
    if (includeObjects) assert.ok(prepare());
    else assert.throws(prepare, {code: 'MoonBitHostFailure'});
  }
});

test('checked profile owns nested limits before later asynchronous installation', () => {
  const input = profile(); const owned = checkInstalledGcsSourceProfile(input);
  input.limits.maxResponseBytes = 1; input.prefix = 'foreign/';
  assert.equal(owned.limits.maxResponseBytes, 8192);
  assert.equal(owned.prefix, 'test/e\u0301/');
  assert.equal(Object.isFrozen(owned.limits), true);
});

type ProfileMutation = [string, (value: ReturnType<typeof profile> & {endpoint?: string}) => void];
for (const [name, change] of [
  ['unknown option', value => { value.endpoint = 'https://foreign.example'; }],
  ['invalid scalar', value => { value.prefix = 'test/\ud800'; }],
  ['relative site profile', value => { value.siteProfilePath = 'site.json'; }],
  ['unbounded pages', value => { value.limits.maxPages = 0; }],
  ['oversized provider page', value => { value.limits.perPage = 1001; }],
  ['obsolete separate content allowance', value => { Object.assign(value.limits, {maxContentBytes: 8193}); }],
  ['insufficient attempts', value => { value.limits.maxRequests = 3; }],
] satisfies ProfileMutation[]) {
  test(`GCS ${name} is refused before declaration or credential use`, () => {
    const input = profile(); change(input);
    assert.throws(() => checkInstalledGcsSourceProfile(input), {code: 'InvalidInstalledGcsSourceProfile'});
  });
}
