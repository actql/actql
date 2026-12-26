import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import type {JsonValue} from './historical-json.mjs';
import {vectorScalarFactsWire, vectorScalarFactsCid, vectorScalarSchemaWire,
  vectorScalarSchemaCid} from './fixtures/vector-scalar-source-declaration.mjs';

const read = (path: string) => JSON.parse(readFileSync(path, 'utf8'));
const canonical = (value: JsonValue): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical(value[key])).join(',') + '}'
    : JSON.stringify(value);
const digest = (bytes: string | NodeJS.ArrayBufferView) => createHash('sha256').update(bytes).digest('hex');

test('adopted Source key component is closed inside extensible original facts', () => {
  const facts = read('spec/contracts/actql-check-environment.json').contract_bodies.carrier_facts;
  assert.equal(facts.additionalProperties, true);
  assert.deepEqual(facts.properties.relation_keys, {
    type: 'object', additionalProperties: false, required: ['candidate_keys'],
    properties: {candidate_keys: {type: 'array', minItems: 1, uniqueItems: true,
      items: {type: 'array', minItems: 1, uniqueItems: true,
        items: {type: 'string', minLength: 1}}}},
  });
});

test('independent declaration preimages retain historical no-key facts', () => {
  const vectors = read('portability/corpus/source-relation-keys.json');
  assert.equal(vectors.cases.length, 8);
  for (const item of vectors.cases) {
    assert.equal(canonical(item.body), item.canonical_preimage);
    assert.equal('sha256:' + digest(item.canonical_preimage), item.bare_body_cid);
  }
  assert.equal(vectors.cases[0].canonical_preimage, '{}');
  assert.equal(vectors.cases[0].bare_body_cid,
    'sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a');
  const original = vectors.cases.find((item: {id: string}) => item.id === 'declared_original_id');
  assert.equal(original.canonical_preimage, vectorScalarFactsWire);
  assert.equal(original.bare_body_cid, vectorScalarFactsCid);
});

test('trusted Source declaration adds real guarantee without rewriting original oracle or schema', () => {
  // Pin the authored oracle independently of the TypeScript emitter.
  assert.equal(digest(readFileSync('scripts/fixtures/vector-scalar-source-input.mts')),
    'a1441422bfd3b2bc0f31978cddd0138acbfe48f81199d96a884a9a9cd3c98b67');
  assert.equal('sha256:' + digest(vectorScalarSchemaWire), vectorScalarSchemaCid);
  assert.deepEqual(JSON.parse(vectorScalarFactsWire), {relation_keys: {candidate_keys: [['id']]}});
});
