import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import {verifyIdentity} from './check-canonical-json.mjs';
import {project} from './generate-client-publication-wire.mjs';
import {structuralWireValidator} from './templates/structural-wire-validator.mjs';
import {vectorSchemas, checkVectorSchemas} from './vector-schema.mjs';
import {parameterPrograms} from './parameter-schema.mjs';

test('vector source bodies are closed and distinguish literal and whole-parameter queries', () => {
  const s = vectorSchemas();
  assert.equal(s.text_rank.additionalProperties,false);
  assert.deepEqual(s.text_rank.required,['queries','query_id','query_text','candidate_id','candidate_text','tokenizer','scoring','k']);
  assert.equal(s.text_rank.properties.scoring.properties.bm25.properties.k1.exclusiveMinimum,0);
  assert.equal(s.text_rank.properties.scoring.properties.bm25.properties.b.maximum,1);
  assert.equal(s.text_rank.properties.k.maximum,9007199254740991);
  const [maximum, weighted, rrf] = s.merge_rankings.oneOf;
  assert.equal(maximum.properties.score_policy.const,'max');
  assert.equal(weighted.properties.score_policy.properties.weighted_sum.additionalProperties,false);
  assert.equal((maximum.properties as Record<string, unknown>).rank,undefined);
  assert.equal((maximum.properties.by as Record<string, unknown>).minItems,undefined);
  assert.equal((maximum.properties.tie_break as Record<string, unknown>).minItems,undefined);
  assert.equal((rrf.properties as Record<string, unknown>).score,undefined);
  assert.equal((rrf.properties as Record<string, unknown>).score_contract,undefined);
  assert.equal((rrf.properties as Record<string, unknown>).tie_break,undefined);
  assert.equal((rrf.properties.with.oneOf[1] as Record<string, unknown>).uniqueItems,undefined);
  assert.equal(rrf.properties.score_policy.properties.rrf.properties.weights.contains.exclusiveMinimum,0);
  assert.equal(s.pool_vectors.additionalProperties,false);
  assert.deepEqual(s.pool_vectors.required,['by','method']);
  assert.equal(s.pool_vectors.properties.by.minItems,1);
  assert.equal(s.pool_vectors.properties.by.uniqueItems,true);
  assert.deepEqual(s.pool_vectors.properties.method.enum,['mean','sum','max']);
  assert.deepEqual(s.pool_vectors.allOf,[{if:{required:['output_id']},then:{properties:{by:{maxItems:1}}}}]);
  assert.equal(s.nearest.additionalProperties,false);
  assert.deepEqual(s.nearest.required,['queries','metric','k']);
  assert.equal(s.nearest.properties.k.maximum,9007199254740991);
  assert.equal((s.nearest.properties as Record<string, unknown>).exact,undefined);
  assert.equal((s.nearest.properties as Record<string, unknown>).corpus,undefined);
  assert.deepEqual(s.normalize_vectors, {const:true});
  assert.equal(s.score_vectors.additionalProperties, false);
  assert.deepEqual(s.score_vectors.required, ['query','metric']);
  assert.deepEqual(s.score_vectors.properties.metric.enum, ['cosine','dot','l2']);
  assert.deepEqual(s.score_vectors.properties.query.oneOf[0], {type:'array',minItems:1,items:{type:'number'}});
  assert.deepEqual(s.score_vectors.properties.query.oneOf[1].required, ['$param']);
});

test('embedded vector schemas and pins reject drift', () => {
  const registry = JSON.parse(readFileSync('spec/contracts/actql-protocol-schemas.json', 'utf8')) as Parameters<typeof checkVectorSchemas>[0];
  checkVectorSchemas(registry);
  for (const index of [0,1]) for (const name of Object.keys(vectorSchemas())) {
    const copy = structuredClone(registry);
    parameterPrograms(copy)[index].properties.steps.items.properties[name] = {};
    assert.throws(() => checkVectorSchemas(copy));
  }
});


test('composite Bridge roles retain a closed ordered field list beside the exact legacy scalar alternative', () => {
  const legacy = {type:'string',minLength:1};
  const bridge = vectorSchemas().to_vectors;
  assert.deepEqual(bridge, {type:'object',additionalProperties:false,required:['id','vector'],properties:{
    id:{oneOf:[legacy,{type:'array',minItems:1,uniqueItems:true,items:legacy}]},vector:legacy,
  }});
  assert.deepEqual((vectorSchemas().nearest.properties as Record<string, unknown>).candidate_id, legacy,
    'direct nearest scalar-role restatement is unchanged');
  assert.deepEqual((vectorSchemas().nearest.properties as Record<string, unknown>).query_id, legacy);
});


test('the generated structural validator admits only closed, ordered Bridge roles', () => {
  const {bridgeNodes}: {bridgeNodes: {cid: string; body: unknown; canonicalPreimage: string}[]} = JSON.parse(
    gunzipSync(readFileSync('scripts/fixtures/composite-vector-bridge/signed64-identities.json.gz')).toString('utf8'));
  const validate = structuralWireValidator({extended: true});
  const schema = project(vectorSchemas().to_vectors);
  for (const id of ['tenant', ['tenant'], ['product_id', 'tenant'], ['tenant', 'product_id']]) {
    assert(validate({id, vector: 'embedding'}, schema));
  }
  for (const id of [[], ['tenant', 'tenant'], ['tenant', null], [''], 1, null, [['tenant']]]) {
    assert(!validate({id, vector: 'embedding'}, schema));
  }
  assert(!validate({id: ['tenant'], vector: 'embedding', extra: true}, schema));
  assert.equal(bridgeNodes.length, 2);
  for (const {body, cid, canonicalPreimage} of bridgeNodes) verifyIdentity(body, cid, canonicalPreimage);
  assert.notEqual(bridgeNodes[0].cid, bridgeNodes[1].cid);
});
