import assert from 'node:assert/strict';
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
