import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import type {FamilyManifest} from './actql-spec-family.mjs';
import type {JsonValue} from './historical-json.mjs';

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const fixtures = JSON.parse(read('src/lowering_relation/registry-preimages.json'));
const contract = JSON.parse(read('spec/contracts/actql-aoa.json'));
const registry = JSON.parse(read(contract.pipeline_registry_file));
// These pinned preimages contain only ASCII keys and finite ordinary JSON.
// Independent of the product encoder, with no reference package dependency.
const canonical = (v: JsonValue): string => Array.isArray(v) ? `[${v.map(canonical).join(',')}]`
  : v !== null && typeof v === 'object'
    ? `{${Object.keys(v).sort().map(k => `${JSON.stringify(k)}:${canonical(v[k])}`).join(',')}}`
    : JSON.stringify(v);
const cid = (v: JsonValue) => `sha256:${createHash('sha256').update(canonical(v)).digest('hex')}`;

test('current registry and historical preimages keep distinct identities', () => {
  assert.equal(cid(registry), contract.pipeline_registry_cid);
  assert.equal(cid(registry),
    'sha256:52e62094b1162213605e27199aa9a0e4832ee7771bcc1be66124f2fefb0a01e7');
  const fragmentRegistry = JSON.parse(read('portability/fixtures/pipeline-registry-fragment.json'));
  assert.equal(cid(fragmentRegistry), 'sha256:23a7f1081d1a2cdab7b20e425dddce846510355ba964058e0c809350fae33816');
  const valuesRegistry = JSON.parse(read('portability/fixtures/pipeline-registry-values.json'));
  assert.equal(cid(valuesRegistry), 'sha256:b97a22de3664c1dafe3bc1e6791f1f8bcfb70324a1fcc1087450fe057e0f2311');
  // Frozen verbatim from 02a60baf's selected registry. Current Graph domains
  // and expression contracts cannot be interpreted as historical preimages
  // merely by removing an operation or replacing two extension pins.
  const preProperty = JSON.parse(read('portability/fixtures/pipeline-registry-exact-strings.json'));
  assert.equal(cid(preProperty),
    'sha256:579c3a62fc22e6fea165bdd5714e3ca26206f606e43098434e84c02c8c0651cc');
  // Removing the new Graph operation retains the exact-String Values law.
  // The predecessor before both changes has its explicitly frozen Values pin.
  const preStringProperty = structuredClone(preProperty);
  preStringProperty['REL.values'].execution_contract.cid =
    'sha256:9dec7cf1abedfb23b0af130ec5e25c7442d28c205a94cad0218b2f5982d44b44';
  assert.equal(cid(preStringProperty),
    'sha256:fda8b3f12e5a42673160163c097f9626b09d999ee3f4889b96e549c6e5e24332');
  const {['ACTQL.expression_fragment/0.1']: fragment, ...previous} = preProperty;
  assert.ok(fragment);
  const primitive = structuredClone(previous);
  assert.equal(
    cid(contract.execution_contracts['REL.derive.ordered']),
    'sha256:d36be822404277d0d5b9550bd856ecec605e99b3d6942915007ac7bd2c58ca57',
  );
  delete primitive['REL.derive'].execution_extensions;
  delete primitive['REL.except_rows'];
  delete primitive['REL.intersect_rows'];
  delete primitive['REL.cross_join'];
  delete primitive['REL.analytic'];
  for (const operation of [
    'SGA.subgraph',
    'SGA.equal',
    'SGA.mean_structural',
    'TEA.time_series',
    'TEA.join.interval',
  ]) delete primitive[operation];
  for (const operation of [
    'SGA.apply_delta',
    'SGA.union_structural',
    'SGA.traverse',
    'SGA.shortest_path',
    'SGA.reachable',
    'VEC.merge_rankings',
  ]) primitive[operation] = valuesRegistry[operation];
  assert.deepEqual(registry['SGA.reachable'], {
    input_alternatives: [['graph'], ['graph', 'relation']],
    output: 'relation',
  });
  primitive['REL.values'] = valuesRegistry['REL.values'];
  assert.deepEqual(primitive, valuesRegistry);
  assert.equal(cid(fixtures.registry), 'sha256:00ac46baefe7fa34412ad83beb85cf1899b906e792d74fa89211a7c4972f0d5a');
  assert.equal(Object.hasOwn(fixtures.registry, 'REL.values'), false);
  const {['REL.values']: added, ...retained} = valuesRegistry;
  assert.ok(added);
  assert.deepEqual(retained, fixtures.registry);
  assert.equal(cid(fixtures.target), contract.target_module_contract_cid);
});

test('the optional Content contract binds serialize and seven registered evidence roles', () => {
  const content = fixtures.optional_profiles.content;
  assert.equal(content.id, 'actql-content/0.1');
  assert.equal(content.required, false);
  assert.equal(Object.hasOwn(content, 'status'), false);
  assert.deepEqual(content.required_operations, ['serialize']);
  assert.equal(Object.hasOwn(fixtures.target, 'content'), false);
  const path = 'src/lowering_relation/registry-preimages.json';
  const pointer = '/optional_profiles/content';
  const family: FamilyManifest = JSON.parse(read('spec/spec-family.json'));
  const owner = family.documents.find(entry => entry.spec_id === 'actql.conformance');
  const registered = owner?.machine_contracts?.find(entry => entry.path === path && entry.pointer === pointer);
  assert.ok(registered);
  assert.equal(registered.cid, 'sha256:96729f2717f6e17fd9a28eafcb7c6d8dc60d394217c761b7a4260868a630ee33');
  assert.equal(cid(content), registered.cid);

  const profiles = 'spec/contracts/actql-production-profile-schemas.json';
  const protocol = 'spec/contracts/actql-protocol-schemas.json';
  const expected = {
    content_availability_evidence: [protocol, 'schemas'],
    content_barrier: [profiles, 'schemas'],
    content_evidence: [profiles, 'schemas'],
    content_generation: [protocol, 'artifact_schemas'],
    content_input_artifact: [protocol, 'artifact_schemas'],
    content_ref: [protocol, 'schemas'],
    content_source: [profiles, 'schemas'],
  };
  assert.deepEqual(Object.keys(content.evidence_contracts).sort(), Object.keys(expected));
  for (const [name, [file, collection]] of Object.entries(expected)) {
    const registry = JSON.parse(read(file));
    const schema = registry[collection][name];
    const pins = collection === 'schemas' ? registry.schema_cids : registry.artifact_schema_cids;
    assert.deepEqual(content.evidence_contracts[name], {
      path: file, pointer: `/${collection}/${name}`, cid: cid(schema),
    });
    assert.equal(cid(schema), pins[name]);
  }

  const foreign = structuredClone(content);
  foreign.evidence_contracts.content_ref = foreign.evidence_contracts.content_availability_evidence;
  const missing = structuredClone(content);
  delete missing.evidence_contracts.content_input_artifact;
  const weakened = {...content, required_semantics: content.required_semantics.slice(1)};
  for (const mutation of [foreign, missing, weakened]) assert.notEqual(cid(mutation), registered.cid);
});

test('preparation handlers use pinned relation signatures', () => {
  const source = read('src/lowering_relation/prepare.mbt');
  for (const [variant, name, arity] of [
    ['Values', 'values', 0], ['Derive', 'derive', 1],
    ['Where', 'where', 1], ['Select', 'select', 1],
  ]) {
    const op = `REL.${name}`;
    // A target requirement is not a registration. Resolve the selected body.
    const signature = registry[op];
    assert.ok(signature, `missing selected registration: ${op}`);
    assert.deepEqual({inputs: signature.inputs, output: signature.output},
      { inputs: Array(arity).fill('relation'), output: 'relation' });
    if (op === 'REL.values') {
      assert.deepEqual(signature.execution_contract, {
        file: 'spec/contracts/actql-aoa.json',
        pointer: '/execution_contracts/REL.values',
        cid: 'sha256:acdc65097f478d6b14126eb2d2e1bdd8df5893de923b3f9db7412b73b4a318fe',
      });
      assert.equal(cid(contract.execution_contracts[op]), signature.execution_contract.cid);
    }
    assert.ok(source.includes(`${variant}(_) => ("${name}", ${arity})`));
    assert.ok(source.includes(`${variant}(_) => "${op}"`));
  }
  for (const op of [
    'REL.except_rows',
    'REL.intersect_rows',
    'REL.cross_join',
  ]) {
    const signature = registry[op];
    assert.deepEqual(
      {inputs: signature.inputs, output: signature.output},
      {inputs: ['relation', 'relation'], output: 'relation'},
    );
    assert.ok(source.includes(`=> "${op}"`));
  }
});

test('public ordered compiler bodies are generated from the selected registration', () => {
  const source = read('src/run_publication_host/registry_bodies.generated.mbt');
  for (const [name, body] of [
    ['body', registry],
    ['values', contract.execution_contracts['REL.values']],
    ['ordered', contract.execution_contracts['REL.derive.ordered']],
  ]) {
    const declaration = `fn compiler_registered_${name}_wire() -> String {`;
    const start = source.indexOf(declaration);
    assert.ok(start >= 0, declaration);
    const literal = source.slice(start + declaration.length).trimStart().split('\n')[0];
    assert.deepEqual(JSON.parse(JSON.parse(literal)), body);
  }
});
