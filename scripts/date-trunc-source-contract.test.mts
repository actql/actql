import assert from 'node:assert/strict';
import test from 'node:test';
import {canonicalPreimage as canonical, preimageCid as hash, readPreimageFixture as read,
  type GrammarPreimage, type ExpressionPreimage} from './fixtures/independent-source-contract-preimages.mjs';

const vector = read<{before: GrammarPreimage; after: GrammarPreimage;
  expressions: ExpressionPreimage<unknown>[]}>('scripts/fixtures/date-trunc-source/identities.json');

test('DATE_TRUNC preserves its complete prior grammar and existing machine contracts', () => {
  assert.deepEqual(vector.before, read<{after: unknown}>('scripts/fixtures/scalar-conversion-source/identities.json').after);
  for (const value of [vector.before, vector.after]) {
    const {grammar_manifest_cid: cid, ...body} = value;
    assert.equal(hash(canonical(body)), cid);
  }
  assert.deepEqual(read<{grammar: unknown}>('scripts/fixtures/date-add-source/predecessor.json').grammar, vector.after);
  // The complete DATE_TRUNC predecessor is retained before DATE_ADD source rules.
  assert.deepEqual({...vector.after,
    grammar_manifest_cid: vector.before.grammar_manifest_cid,
    query_text_rules_sha256: vector.before.query_text_rules_sha256}, vector.before);
  assert.notEqual(vector.after.grammar_manifest_cid, vector.before.grammar_manifest_cid);
});

test('DATE_TRUNC expected source and machine expressions retain complete unit-first preimages', () => {
  for (const record of vector.expressions) {
    assert.equal(canonical(record.value), record.preimage);
    assert.equal(hash(record.preimage), record.cid);
  }
  assert.equal(new Set(vector.expressions.map(record => record.cid)).size, 2);
  assert.equal(vector.after.expression_contract_cid, vector.before.expression_contract_cid);
  assert.equal(vector.after.source_grammar_cid, vector.before.source_grammar_cid);
});
