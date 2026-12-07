import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {machineCid} from './actql-spec-family.mjs';
import './asof-search-wire.test.mjs';
type TracedPair = [number, number];
type Trace = {left: number; right: number; visits: TracedPair[]; eligible: TracedPair[];
  single_visit: boolean; within_limit: boolean; limit: number; name: string};
const read = (path: string) => JSON.parse(readFileSync(path, 'utf8'));
const path = 'spec/contracts/actql-asof-search.json';
const cid = 'sha256:f6638f0527a537a66cb1bfee82c1d01ae9fb3756356fd6360b514c092f56d3f4';
test('asof search has an operation-specific pin distinct from row and interval laws', () => {
  const contract = read(path);
  assert.equal(machineCid(contract), cid);
  assert.equal(contract.unit, 'pair_visits');
  assert.notEqual(cid, machineCid(read('spec/contracts/actql-interval-search.json')));
  assert.equal(read('spec/contracts/actql-bound-join-laws.json').unit, 'rows');
  const language = read('spec/spec-family.json').documents.find((d: {spec_id: string}) => d.spec_id === 'actql.language') as
    {machine_contracts: {path: string; cid: string}[]};
  const references = language.machine_contracts.filter(r => r.path === path)
    .map(({cid: _cid, ...reference}) => reference);
  assert.deepEqual(references, [
    {path, pointer: '', version: contract.version},
    {path, pointer: '/schemas/limit', version: contract.version},
  ]);
  assert.equal(machineCid(contract.schemas.limit),
    'sha256:22b4ebc943770dde101f2f1e6cf70d2627dbc5f70eadbb7f49fc59e8f07651ec');
  assert.ok(readFileSync('src/pipeline_check_context/core_contracts.mbt','utf8').replace(/\s+/g,' ').includes(`AsOfSearchRules => "${cid}"`));
});
test('asof visit ceilings count rejected pairs independently of ties and selected output', () => {
  const corpus = read('portability/corpus/asof-search.json') as {version: string; traces: Trace[]};
  assert.equal(corpus.version, 'actql-asof-search-vectors/0.1');
  for (const v of corpus.traces) {
    const seen = new Set();
    for (const [l,r] of v.visits) {
      assert.ok(Number.isInteger(l) && l >= 0 && l < v.left);
      assert.ok(Number.isInteger(r) && r >= 0 && r < v.right);
      seen.add(`${l}/${r}`);
    }
    for (const [l,r] of v.eligible) assert.ok(seen.has(`${l}/${r}`));
    assert.equal(seen.size === v.visits.length, v.single_visit, v.name);
    assert.equal(v.visits.length <= v.limit, v.within_limit, v.name);
    // No assertion here equates a within-budget trace with successful matching,
    // absence of ties, complete input admission, or backend conformance.
  }
});
