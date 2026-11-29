import assert from 'node:assert/strict';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';
import {canonical, cid, contractBodies, readContractBodies, readHistory, readPreimages,
  removeClosedAlternatives, withoutExpressionLaws} from './fixtures/expression-contract-history.mjs';

const history = readHistory('portability/corpus/historical/pre-pad-sides-contract-identities.json');
const earlier = contractBodies(history);

test('pad-sides retains complete predecessor bodies and identity preimages',()=>{
  assert.equal(history.source_revision,"584d01284b18411fcbaaa4c30094c6962dc46a52");
  assert.equal(history.source_revision_kind, 'published-parent-with-exact-recovery-tree-match');
  assert.equal(history.recovery_revision, '3f8d0461dace5ebaf506e11c388c9b8b6757e128');
  assert.equal(history.source_tree, 'f8bb4257debbcc737d8595421f6dab2eaa3fbf91');
  assert.equal(cid(history),"sha256:f6464dc5b379788f1b6a7e278aa0cfd759e1b24bc6aed4d18d53cadddd5c842f");
  assert.equal(history.contracts.length,12);
  for(const item of history.contracts)assert.equal(cid(item.body),item.cid,item.id);
  for(const item of history.expression_fragments.cases){assert.equal(canonical(item.body),item.canonical);assert.equal(cid(item.body),item.cid);assert.equal(Buffer.byteLength(item.canonical),item.bytes);}
  for(const item of history.ordered_fragment.preimages){assert.equal(canonical(history.ordered_fragment[item.id]),item.canonical);assert.equal(cid(history.ordered_fragment[item.id]),item.cid);}
  assert.equal(cid(history.policy_candidates.body),history.policy_candidates.expected_cid);
  const preimages=readPreimages('portability/corpus/historical/pre-pad-sides-preimages.json');
  assert.equal(cid(preimages),"sha256:cce60eda97ffbc7a4dda7c36c2b44724d787557bc63d1de659f9452651072646");
  assert.equal(preimages.source_revision,history.source_revision);
  assert.equal(preimages.expression_contract_cid,cid(earlier.expression_contract));
  assert.equal(preimages.sources.length,17);assert.equal(new Set(preimages.sources.map(v=>v.source)).size,17);
  for(const item of preimages.sources)assert.equal(cid(item.body),item.cid,item.source);
  assert.equal(preimages.identity_envelopes.length,21);
  for(const item of preimages.identity_envelopes){assert.equal(canonical(item.envelope),item.canonical);assert.equal(cid(item.envelope),item.expected_cid);}
});

test('pad-sides adds only its exact closed source and machine alternatives and laws',()=>{
  // Preserve adopted text bodies while SPLIT extends the current inputs.
  const adopted=readContractBodies('portability/corpus/historical/pre-split-contract-identities.json');
  const expression=adopted.expression_contract;
  const program=adopted.program_schema;
  const shapes: Record<string, {min?: number; max?: number}> = {"left":{"min":2,"max":2},"right":{"min":2,"max":2},"lpad":{"min":2,"max":3},"rpad":{"min":2,"max":3}};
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
