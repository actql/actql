import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import * as scalarFixture from './fixtures/vector-scalar-source-input.mjs';
import {encodeRetainedFixture} from './fixtures/retained-fixture-values.mjs';
import {vectorScalarFactsWire, vectorScalarFactsCid, vectorScalarSchemaWire,
  vectorScalarSchemaCid} from './fixtures/vector-scalar-installed-source.mjs';

type Case = {id: string; body: unknown; canonical_preimage: string; bare_body_cid: string};
const read = <T,>(path: string): T => JSON.parse(readFileSync(path, 'utf8')) as T;
const canonical = (value: unknown): string => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
    : JSON.stringify(value);
const digest = (bytes: string) => createHash('sha256').update(bytes).digest('hex');

type Environment = {contract_bodies: {
  carrier_facts: {additionalProperties: boolean; properties: Record<string, unknown>};
}};

test('adopted Source key component is closed inside extensible original facts', () => {
  const facts = read<Environment>('spec/contracts/actql-check-environment.json').contract_bodies.carrier_facts;
  assert.equal(facts.additionalProperties, true);
  assert.deepEqual(facts.properties.relation_keys, {
    type: 'object', additionalProperties: false, required: ['candidate_keys'],
    properties: {candidate_keys: {type: 'array', minItems: 1, uniqueItems: true,
      items: {type: 'array', minItems: 1, uniqueItems: true,
        items: {type: 'string', minLength: 1}}}},
  });
  const old = read<Environment>('reviews/2026-10-13-vector-source-evidence-design/preimages/check-environment-before-relation-keys.json');
  const retained = {...facts.properties}; delete retained.relation_keys; delete retained.relation_scores;
  assert.deepEqual(retained, old.contract_bodies.carrier_facts.properties);
  assert.equal('sha256:' + digest(canonical(old)),
    'sha256:dc3baf9c4e85a0331b767665f92717a1330aabb357b207ccc7f1cc4ad7300a76');
  assert.equal('sha256:' + digest(canonical(read('reviews/2026-10-14-source-ranking-scores/preimages/check-environment-before-relation-scores.json'))),
    'sha256:b513c6a3f6746e20822c51f3fc7dab2327e5ecfe339549b50e98976c11d21804');
});

test('independent declaration preimages retain historical no-key facts', () => {
  const vectors = read<{cases: Case[]}>('portability/corpus/source-relation-keys.json');
  assert.equal(vectors.cases.length, 8);
  for (const item of vectors.cases) {
    assert.equal(canonical(item.body), item.canonical_preimage);
    assert.equal('sha256:' + digest(item.canonical_preimage), item.bare_body_cid);
  }
  assert.equal(vectors.cases[0].canonical_preimage, '{}');
  assert.equal(vectors.cases[0].bare_body_cid,
    'sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a');
  const original = vectors.cases.find(item => item.id === 'declared_original_id');
  assert.ok(original);
  assert.equal(original.canonical_preimage, vectorScalarFactsWire);
  assert.equal(original.bare_body_cid, vectorScalarFactsCid);
});

test('trusted Source declaration adds real guarantee without rewriting original oracle or schema', () => {
  // The archived JS at e3a377b8 supplies the exact independent export values.
  assert.equal(digest(encodeRetainedFixture(Object.entries(scalarFixture))),
    'd14e9f6fecf05e04caf79db3f974c05a89b35645f9c1f29abf70636584b94214');
  assert.equal('sha256:' + digest(vectorScalarSchemaWire), vectorScalarSchemaCid);
  assert.deepEqual(JSON.parse(vectorScalarFactsWire), {relation_keys: {candidate_keys: [['id']]}});
});
