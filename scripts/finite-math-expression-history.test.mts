import assert from 'node:assert/strict';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';
import {canonical, cid, contractBodies, readContractBodies, readHistory, readPreimages,
  removeClosedAlternatives, withoutExpressionLaws} from './fixtures/expression-contract-history.mjs';

const history = readHistory('portability/corpus/historical/pre-finite-math-contract-identities.json');
const earlier = contractBodies(history);

test('finite math preserves complete recovered ROUND predecessor identities',()=>{
  assert.equal(history.source_revision,'db4f717a5f3a9aea094a027e51e308463c84d597');
  assert.equal(history.source_revision_kind,'published-parent-with-exact-recovery-tree-match');
  assert.equal(history.recovery_revision, 'd01a44c24d14f176ecc9fbceae3163f6efbeddfe');
  assert.equal(history.source_tree, 'bbe0535b0abb8f348af436651cc4fb214307a2cd');
  assert.equal(cid(history),'sha256:c8909a0bcfe12a9c36a98143620c4c9e260d3ef2a40b0300298ef695584adf9c');
  assert.equal(history.contracts.length,12);
  for(const item of history.contracts)assert.equal(cid(item.body),item.cid,item.id);
  for(const item of history.expression_fragments.cases){assert.equal(canonical(item.body),item.canonical);assert.equal(cid(item.body),item.cid);assert.equal(Buffer.byteLength(item.canonical),item.bytes);}
  for(const item of history.ordered_fragment.preimages){assert.equal(canonical(history.ordered_fragment[item.id]),item.canonical);assert.equal(cid(history.ordered_fragment[item.id]),item.cid);}
  assert.equal(cid(history.policy_candidates.body),history.policy_candidates.expected_cid);
  const preimages=readPreimages('portability/corpus/historical/pre-finite-math-preimages.json');
  assert.equal(cid(preimages),'sha256:6e493bab7d787593c1c1c4a43814c28afabd375e4d0aca7296fc93f4a294080d');
  assert.equal(preimages.source_revision,history.source_revision);
  assert.equal(preimages.expression_contract_cid,cid(earlier.expression_contract));
  assert.equal(preimages.sources.length,17);assert.equal(new Set(preimages.sources.map(v=>v.source)).size,17);
  for(const item of preimages.sources)assert.equal(cid(item.body),item.cid,item.source);
  assert.equal(preimages.identity_envelopes.length,21);
  for(const item of preimages.identity_envelopes){assert.equal(canonical(item.envelope),item.canonical);assert.equal(cid(item.envelope),item.expected_cid);}
});

test('finite math extends only five closed source and machine alternatives and their laws',()=>{
  // Retain the adopted finite-math bodies while later scalar increments extend current inputs.
  const adopted=readContractBodies('portability/corpus/historical/pre-number-extrema-contract-identities.json');
  const expression=adopted.expression_contract;
  const program=adopted.program_schema;
  const names = new Set(['pow', 'exp', 'ln', 'log', 'log10']);
  const counts: Record<string, number> = {};
  const remove = (value: JsonValue) =>
    removeClosedAlternatives(value, names, (name, body) => {
      if (name === 'pow' || name === 'log') {
        assert.equal(body.type, 'array');
        assert.equal(body.minItems, 2);
        assert.equal(body.maxItems, 2);
        assert.ok(body.items);
        assert.deepEqual(Object.keys(body.items), ['$ref']);
      } else assert.deepEqual(Object.keys(body), ['$ref']);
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
