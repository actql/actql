import assert from 'node:assert/strict';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';
import {canonical, cid, contractBodies, readContractBodies, readHistory, readPreimages,
  removeClosedAlternatives, withoutExpressionLaws} from './fixtures/expression-contract-history.mjs';

const history = readHistory('portability/corpus/historical/pre-split-contract-identities.json');
const earlier = contractBodies(history);

test('split retains complete predecessor bodies and identity preimages',()=>{
  assert.equal(history.source_revision,"789c412262d0ac6bf906896755c8b2525c0720ad");
  assert.equal(history.source_revision_kind, 'published-parent-with-exact-recovery-tree-match');
  assert.equal(history.recovery_revision, 'd338cb0fdfd21d995e53e46a3c8de52d95a83d96');
  assert.equal(history.source_tree, 'ec58747fddf3a1f39b69aef154cb5c587af15bfb');
  assert.equal(cid(history),"sha256:f8c539dd5608c46bbcb985e8e90fb692958dcbcfa71df1517dc24936a4e02e35");
  assert.equal(history.contracts.length,12);
  for(const item of history.contracts)assert.equal(cid(item.body),item.cid,item.id);
  for(const item of history.expression_fragments.cases){assert.equal(canonical(item.body),item.canonical);assert.equal(cid(item.body),item.cid);assert.equal(Buffer.byteLength(item.canonical),item.bytes);}
  for(const item of history.ordered_fragment.preimages){assert.equal(canonical(history.ordered_fragment[item.id]),item.canonical);assert.equal(cid(history.ordered_fragment[item.id]),item.cid);}
  assert.equal(cid(history.policy_candidates.body),history.policy_candidates.expected_cid);
  const preimages=readPreimages('portability/corpus/historical/pre-split-preimages.json');
  assert.equal(cid(preimages),"sha256:012abae7ae2ed6d90b2e43eb3355f88dca2828d9c12d99267ccef19482a27055");
  assert.equal(preimages.source_revision,history.source_revision);
  assert.equal(preimages.expression_contract_cid,cid(earlier.expression_contract));
  assert.equal(preimages.sources.length,17);assert.equal(new Set(preimages.sources.map(v=>v.source)).size,17);
  for(const item of preimages.sources)assert.equal(cid(item.body),item.cid,item.source);
  assert.equal(preimages.identity_envelopes.length,21);
  for(const item of preimages.identity_envelopes){assert.equal(canonical(item.envelope),item.canonical);assert.equal(cid(item.envelope),item.expected_cid);}
});

test('split adds only its exact closed source and machine alternatives and laws',()=>{
  const successor=readContractBodies('portability/corpus/historical/pre-unicode-scalars-contract-identities.json');
  const expression=successor.expression_contract;
  const program=successor.program_schema;
  const shapes: Record<string, {min?: number; max?: number}> = {"split":{"min":1,"max":2}};
  const names = new Set(Object.keys(shapes));
  const counts: Record<string, number> = {};
  const remove = (value: JsonValue) =>
    removeClosedAlternatives(value, names, (name, body) => {
      assert.equal(body.type, 'array');
      assert.equal(body.minItems, shapes[name].min);
      assert.equal(body.maxItems,shapes[name].max);
      assert.ok(body.items);
      assert.deepEqual(Object.keys(body.items), ['$ref']);
      counts[name] = (counts[name] ?? 0) + 1;
    });
  const before = withoutExpressionLaws(expression, names, earlier.expression_contract.grammar_sha256, remove);
  assert.deepEqual(before,earlier.expression_contract);
  assert.deepEqual(remove(program),earlier.program_schema);
  assert.deepEqual(Object.keys(counts).sort(),[...names].sort());
  for(const count of Object.values(counts))assert.equal(count,8);
  assert.notEqual(cid(expression),cid(earlier.expression_contract));assert.notEqual(cid(program),cid(earlier.program_schema));
  for (const id of ['scalar_law_manifest', 'production_profile_registry', 'barrier_manifest']) assert.deepEqual(id==='scalar_law_manifest'
    ? readHistory('portability/corpus/historical/pre-exact-utc-timestamp.json').contracts.find(contract => contract.id === id)?.body
    : successor[id],earlier[id]);
});
