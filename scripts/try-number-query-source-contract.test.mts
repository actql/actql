import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import test from 'node:test';
import {canonicalPreimage as canonical, preimageCid as hash, readPreimageFixture as read,
  type GrammarPreimage, type ExpressionPreimage} from './fixtures/independent-source-contract-preimages.mjs';

const prior = read<{grammar: GrammarPreimage; query_rules: string}>('scripts/fixtures/try-number-query-source/predecessor.json');
const vector = read<{before: GrammarPreimage; after: GrammarPreimage;
  expressions: ExpressionPreimage<{try_number: {value: unknown}}>[]}>('scripts/fixtures/try-number-query-source/identities.json');

// Later grammar changes retain this cohort as the UTF8_TRUNCATE predecessor.
const retainedSource='0ff85f13256579f9ba0f1068b35812db281c6d33';
const original = (path: string) => execFileSync('git', ['show', `${retainedSource}:${path}`], {encoding: 'utf8', maxBuffer: 4 * 1024 * 1024});

test('TRY_NUMBER query rules preserve their full predecessor and all existing machine bodies', () => {
  assert.deepEqual(vector.before, prior.grammar);
  assert.equal(vector.before.grammar_manifest_cid, 'sha256:6478ebc4ffe1e551c3afa978d18a615e884d368a51ef16f50ffe2c7e83abd5ce');
  assert.equal(hash(prior.query_rules).slice(7), vector.before.query_text_rules_sha256);
  for (const grammar of [vector.before, vector.after]) {
    const {grammar_manifest_cid, ...body} = grammar;
    assert.equal(hash(canonical(body)), grammar_manifest_cid);
  }
  assert.deepEqual(read<{before: unknown}>('scripts/fixtures/utf8-truncate-source/identities.json').before, vector.after);
  assert.deepEqual(JSON.parse(original('spec/manifests/actql-grammar-0.1.json')), vector.after);
  assert.deepEqual({...vector.after, grammar_manifest_cid: vector.before.grammar_manifest_cid,
    query_text_rules_sha256: vector.before.query_text_rules_sha256,
    expression_contract_cid: vector.before.expression_contract_cid}, vector.before);
  const current = gunzipSync(readFileSync('scripts/fixtures/utf8-truncate-source/preceding-query-rules.md.gz')).toString('utf8');
  assert.equal(current, original('docs/spec/query-text.md'));
  const start = current.indexOf('`TRY_NUMBER(value)` takes exactly one original operand');
  const end = current.indexOf('`CONTAINS(value, part)` selects ActQL', start);
  assert.ok(start >= 0 && end > start);
  assert.equal(current.slice(0, start) + current.slice(end), prior.query_rules);
  assert.equal(hash(current).slice(7), vector.after.query_text_rules_sha256);
});

test('TRY_NUMBER expectations retain complete independent closed expression preimages', () => {
  assert.equal(vector.expressions.length, 4);
  for (const record of vector.expressions) {
    assert.equal(canonical(record.value), record.preimage);
    assert.equal(hash(record.preimage), record.cid);
    assert.deepEqual(Object.keys(record.value), ['try_number']);
    assert.deepEqual(Object.keys(record.value.try_number), ['value']);
  }
  assert.equal(hash(canonical(JSON.parse(original('spec/contracts/actql-expressions.json')))), vector.after.expression_contract_cid);
  const schemas = JSON.parse(original('spec/contracts/actql-protocol-schemas.json')) as {
    artifact_schemas: {executable_plan: {properties: {execution_material: {properties: {program: unknown}}}}};
  };
  const program = schemas.artifact_schemas.executable_plan.properties.execution_material.properties.program;
  assert.equal(hash(canonical(program)), vector.before.source_grammar_cid);
});
