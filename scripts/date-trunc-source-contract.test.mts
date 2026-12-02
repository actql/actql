import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';

type GrammarPreimage = Record<string, JsonValue> & {
  grammar_manifest_cid: string;
  query_text_rules_sha256: string;
  expression_contract_cid: string;
  source_grammar_cid: string;
};
type ExpressionPreimage<Value> = {value: Value; preimage: string; cid: string};

const read = <Value,>(path: string): Value => JSON.parse(readFileSync(path, 'utf8'));
const vector = read<{before: GrammarPreimage; after: GrammarPreimage;
  expressions: ExpressionPreimage<JsonValue>[]}>('scripts/fixtures/date-trunc-source/identities.json');
const hash = (text: string) => 'sha256:' + createHash('sha256').update(text).digest('hex');
const canonical = (value: JsonValue): string => value === null || typeof value !== 'object' ? JSON.stringify(value)
  : Array.isArray(value) ? `[${value.map(canonical).join(',')}]`
    : `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key]!)}`).join(',')}}`;

test('DATE_TRUNC preserves its complete prior grammar and existing machine contracts', () => {
  assert.deepEqual(vector.before, read<{after: JsonValue}>('scripts/fixtures/scalar-conversion-source/identities.json').after);
  for (const value of [vector.before, vector.after]) {
    const {grammar_manifest_cid: cid, ...body} = value;
    assert.equal(hash(canonical(body)), cid);
  }
  assert.deepEqual(read<{grammar: GrammarPreimage}>('scripts/fixtures/date-add-source/predecessor.json').grammar, vector.after);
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
