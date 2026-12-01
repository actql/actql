import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';

// Independent JSON spelling and hashing; no runtime or product issuer.
type Json = null | boolean | number | string | Json[] | {[name: string]: Json};

const canonical = (value: Json): string => Array.isArray(value) ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);
const cid = (value: Json) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
const read = <Value,>(path: string): Value => JSON.parse(readFileSync(path, 'utf8'));
const at = (value: Json, pointer: string) => pointer.split('/').slice(1).reduce<Json>(
  (body, key) => {
    assert.ok(body && typeof body === 'object');
    return (body as Record<string, Json>)[key.replaceAll('~1', '/').replaceAll('~0', '~')];
  }, value);

test('canonical Graph interfaces expose one snapshot, equality and path API', () => {
  for (const [path, current, retired] of [
    ['src/bounded_graph_snapshot/pkg.generated.mbti',
      /pub fn prepare\(/, /prepare_property|PropertyHeader|take_property_output/],
    ['src/graph_snapshot_identity/pkg.generated.mbti',
      /pub fn prepare\(/, /prepare_property|finish_property|begin_property_node/],
    ['src/graph_typing/pkg.generated.mbti',
      /CheckedGraphEquality/, /CheckedPropertyEquality|PropertyPathMode/],
    ['src/query_program/pkg.generated.mbti',
      /NodeIdentity\(String\)/, /\bPropertyNode\b|^\s*Node\s*$/m],
    ['src/local_bridge/pkg.generated.mbti',
      /GraphSnapshotHandoff/, /PropertySnapshot/],
  ] as const) {
    const source = readFileSync(path, 'utf8');
    assert.match(source, current, path);
    assert.doesNotMatch(source, retired, path);
  }
});

test('retired endpoint arithmetic remains immutable historical evidence', () => {
  const path = 'portability/corpus/bound-graph.json';
  const previous = execFileSync('git',
    ['show', `f503f2afa804a05e58ea430af1782319c007bfc9:${path}`]);
  assert.deepEqual(readFileSync(
    'portability/historical/bound-graph-endpoint-construction.json.txt'), previous);
  assert.ok(!read<{cases: {rule: string}[]}>(path).cases.some(value => value.rule === 'endpoints'));
});

for (const path of ['scripts/fixtures/pre-typed-json-values-contracts.json',
  'scripts/fixtures/pre-typed-json-membership-values-contracts.json']) {
  test(`Graph migration leaves ${path} bound to its original revision`, () => {
    const fixture = read<{base?: string; source_revision?: string;
      contract_cids: Record<string, string>; aoa_contract_cid?: string}>(path);
    const revision = fixture.base ?? fixture.source_revision;
    assert.ok(revision);
    assert.match(revision, /^[a-f0-9]{40}$/);
    const files = new Map<string, Json>();
    for (const [reference, expected] of Object.entries(fixture.contract_cids)) {
      const [file, pointer] = reference.split('#');
      if (!files.has(file)) files.set(file, JSON.parse(execFileSync('git',
        ['show', `${revision}:${file}`], {encoding: 'utf8', maxBuffer: 16 * 1024 * 1024})));
      const document = files.get(file);
      assert.ok(document !== undefined);
      assert.equal(cid(at(document, pointer)), expected, `${revision}:${reference}`);
    }
    if (fixture.aoa_contract_cid !== undefined) {
      const aoa = files.get('spec/contracts/actql-aoa.json');
      assert.ok(aoa !== undefined);
      assert.equal(cid(aoa), fixture.aoa_contract_cid);
    }
  });
}

test('Graph identity migration hashes an authored definition rather than relabeling the old CID', () => {
  const preimage = {
    constructor: {edges: [], nodes: [{input_occurrence: 0, key: ['id'], name: 'N'}],
      version: 'actql-graph-constructor/0.1'},
    producer_definitions: [{body: {values: {schema: {id: {nullable: false, type: 'number'}},
      rows: [{id: 1}]}}, dependencies: []}],
    version: 'actql-graph-definition/0.1',
  };
  const before = structuredClone(preimage);
  before.constructor.version = 'actql-property-graph-constructor/0.1';
  before.version = 'actql-property-graph-definition/0.1';
  assert.equal(cid(before), 'sha256:0b9c0345677606c4a3e2fbac68f9eaf42a4c050b7b977a60049ae286821f45c6');
  assert.equal(cid(preimage), 'sha256:0c1a084f78d22363b9e947f74b39dae80bfc69b505d33156253397519bcf8a6f');
  assert.notEqual(cid(before), cid(preimage));
});
