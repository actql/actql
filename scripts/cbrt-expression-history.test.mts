import assert from 'node:assert/strict';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';
import {canonical, cid, contractBodies, readContractBodies, readHistory, readPreimages,
  removeClosedAlternatives, withoutExpressionLaws} from './fixtures/expression-contract-history.mjs';

const history = readHistory('portability/corpus/historical/pre-cbrt-contract-identities.json');
const earlier = contractBodies(history);

test('cbrt retains complete predecessor bodies and identity preimages',()=>{
  assert.equal(history.source_revision,"c748a112dd8e39e5f3219e06aec0520b091037c2");
  assert.equal(history.source_revision_kind, 'published-parent-with-exact-recovery-tree-match');
  assert.equal(history.recovery_revision, '3d03c4f39793afc6bd36b9f265e45a4a75c39efa');
  assert.equal(history.source_tree, 'ad0d228f1d6b85741968ba66e466224a6c9662ee');
  assert.equal(cid(history),"sha256:3249ba090fdeb2b05ed78ada337ea62cc870183e0acade55ef7069219414b18a");
  assert.equal(history.contracts.length,12);
  for(const item of history.contracts)assert.equal(cid(item.body),item.cid,item.id);
  for(const item of history.expression_fragments.cases){assert.equal(canonical(item.body),item.canonical);assert.equal(cid(item.body),item.cid);assert.equal(Buffer.byteLength(item.canonical),item.bytes);}
  for(const item of history.ordered_fragment.preimages){assert.equal(canonical(history.ordered_fragment[item.id]),item.canonical);assert.equal(cid(history.ordered_fragment[item.id]),item.cid);}
  assert.equal(cid(history.policy_candidates.body),history.policy_candidates.expected_cid);
  const preimages=readPreimages('portability/corpus/historical/pre-cbrt-preimages.json');
  assert.equal(cid(preimages),"sha256:8829e8b955378da5d4e5462f7b201d9f3b226142a9594927ba03909699531cfa");
  assert.equal(preimages.source_revision,history.source_revision);
  assert.equal(preimages.expression_contract_cid,cid(earlier.expression_contract));
  assert.equal(preimages.sources.length,17);assert.equal(new Set(preimages.sources.map(v=>v.source)).size,17);
  for(const item of preimages.sources)assert.equal(cid(item.body),item.cid,item.source);
  assert.equal(preimages.identity_envelopes.length,21);
  for(const item of preimages.identity_envelopes){assert.equal(canonical(item.envelope),item.canonical);assert.equal(cid(item.envelope),item.expected_cid);}
});

test('cbrt adds only its exact closed source and machine alternatives and laws',()=>{
  const successor=readContractBodies('portability/corpus/historical/pre-direct-trig-contract-identities.json');
  const expression=successor.expression_contract;
  const program=successor.program_schema;
  const names = new Set(['cbrt']);
  const counts: Record<string, number> = {};
  const remove = (value: JsonValue) =>
    removeClosedAlternatives(value, names, (name, body) => {
      assert.deepEqual(Object.keys(body),['$ref']);
      assert.ok(typeof body.$ref === 'string');
      assert.match(body.$ref,/^#\/\$defs\/(expression|source_expression|machine_expression|value_expression)$/u);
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
