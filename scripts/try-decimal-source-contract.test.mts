import assert from 'node:assert/strict';
import test from 'node:test';
import {canonicalPreimage as canonical, preimageCid as hash, readPreimageFixture as read,
  type GrammarPreimage, type ExpressionPreimage} from './fixtures/independent-source-contract-preimages.mjs';
const before=read<GrammarPreimage>('scripts/fixtures/try-decimal-source/predecessor.json');
// QUANTIZE records the full grammar already established by TRY_DECIMAL.
const after=read<GrammarPreimage>('scripts/fixtures/quantize-source/predecessor.json');

test('explicit TRY_DECIMAL source rules retain the complete preceding grammar and all existing machine shapes',()=>{
  assert.equal(before.grammar_manifest_cid,'sha256:32d4f59d843f3a00bb84256816a1be2f11fa58c37387619ca14a8d4ab6064ba3');
  for(const grammar of [before,after]){
    const {grammar_manifest_cid,...body}=grammar;assert.equal(hash(canonical(body)),grammar_manifest_cid);
  }
  assert.deepEqual({...after,grammar_manifest_cid:before.grammar_manifest_cid,query_text_rules_sha256:before.query_text_rules_sha256},before);
  assert.notEqual(after.grammar_manifest_cid,before.grammar_manifest_cid);
});

test('explicit TRY_DECIMAL retains complete independent existing-operation preimages',()=>{
  const records=read<ExpressionPreimage<{try_decimal: Record<string, unknown>}>[]>('scripts/fixtures/try-decimal-source/expressions.json');
  assert.equal(records.length,2);
  for(const record of records){
    assert.equal(canonical(record.value),record.preimage);
    assert.equal(hash(record.preimage),record.cid);
    assert.deepEqual(Object.keys(record.value),['try_decimal']);
    assert.deepEqual(Object.keys(record.value.try_decimal).sort(),['precision','scale','value']);
    assert.equal(Number.isInteger(record.value.try_decimal.precision),true);
    assert.equal(Number.isInteger(record.value.try_decimal.scale),true);
  }
  assert.equal(before.expression_contract_cid,after.expression_contract_cid);
  assert.equal(before.source_grammar_cid,after.source_grammar_cid);
});
