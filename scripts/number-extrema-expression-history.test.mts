import assert from 'node:assert/strict';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';
import {canonical, cid, contractBodies, readContractBodies, readHistory, readPreimages,
  removeClosedAlternatives, withoutExpressionLaws} from './fixtures/expression-contract-history.mjs';

const history = readHistory('portability/corpus/historical/pre-number-extrema-contract-identities.json');
const earlier = contractBodies(history);

test('number-extrema retains complete predecessor bodies and identity preimages',()=>{
  assert.equal(history.source_revision,"5b78417131cb4d2d7be2b2a862e643587ab282eb");
  assert.equal(history.source_revision_kind, 'published-parent-with-exact-recovery-tree-match');
  assert.equal(history.recovery_revision, '4c59fe14d56a08ef3ada1352bee1de2bc3acbb49');
  assert.equal(history.source_tree, 'd18f5ad0eccc5b85806775dc85116ef10e2699bf');
  assert.equal(cid(history),"sha256:99353f2faf9e58e371012de8ec1fbf5df3fb198e99ce63d99127f368b28dd53e");
  assert.equal(history.contracts.length,12);
  for(const item of history.contracts)assert.equal(cid(item.body),item.cid,item.id);
  for(const item of history.expression_fragments.cases){assert.equal(canonical(item.body),item.canonical);assert.equal(cid(item.body),item.cid);assert.equal(Buffer.byteLength(item.canonical),item.bytes);}
  for(const item of history.ordered_fragment.preimages){assert.equal(canonical(history.ordered_fragment[item.id]),item.canonical);assert.equal(cid(history.ordered_fragment[item.id]),item.cid);}
  assert.equal(cid(history.policy_candidates.body),history.policy_candidates.expected_cid);
  const preimages=readPreimages('portability/corpus/historical/pre-number-extrema-preimages.json');
  assert.equal(cid(preimages),"sha256:24fd1a20cd85056c949e2ecb4b27183824e05c18443376f2ed0876706fcd288d");
  assert.equal(preimages.source_revision,history.source_revision);
  assert.equal(preimages.expression_contract_cid,cid(earlier.expression_contract));
  assert.equal(preimages.sources.length,17);assert.equal(new Set(preimages.sources.map(v=>v.source)).size,17);
  for(const item of preimages.sources)assert.equal(cid(item.body),item.cid,item.source);
  assert.equal(preimages.identity_envelopes.length,21);
  for(const item of preimages.identity_envelopes){assert.equal(canonical(item.envelope),item.canonical);assert.equal(cid(item.envelope),item.expected_cid);}
});

test('number-extrema adds only its exact closed source and machine alternatives and laws',()=>{
  // Preserve the adopted extrema bodies while later scalar increments extend current inputs.
  const adopted=readContractBodies('portability/corpus/historical/pre-pad-sides-contract-identities.json');
  const expression=adopted.expression_contract;
  const program=adopted.program_schema;
  const shapes: Record<string, {min?: number; max?: number}> = {"greatest":{"min":1},"least":{"min":1}};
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
  for (const id of ['scalar_law_manifest', 'production_profile_registry', 'barrier_manifest']) assert.deepEqual(adopted[id],earlier[id]);
});
