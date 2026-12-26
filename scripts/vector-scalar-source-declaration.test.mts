import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {vectorScalarSchemaCid, vectorScalarFactsWire, vectorScalarFactsCid,
  vectorScalarSchemaWire, vectorScalarViewSpecification} from './fixtures/vector-scalar-source-declaration.mjs';
import {vectorScalarSourceSchema, vectorScalarSourceSuccesses, vectorScalarSourceRefusals}
  from './fixtures/vector-scalar-source-input.mjs';

test('full Relation declaration retains the independent original Vector schema/CID', () => {
  assert.deepEqual(JSON.parse(vectorScalarSchemaWire), {
    ...vectorScalarSourceSchema,
    left_vector: {...vectorScalarSourceSchema.left_vector, element_type: 'f32'},
    right_vector: {...vectorScalarSourceSchema.right_vector, element_type: 'f32'},
  });
  assert.equal('sha256:' + createHash('sha256').update(vectorScalarSchemaWire).digest('hex'), vectorScalarSchemaCid);
  assert.equal('sha256:' + createHash('sha256').update(vectorScalarFactsWire).digest('hex'), vectorScalarFactsCid);
  assert.deepEqual(JSON.parse(vectorScalarFactsWire), {relation_keys: {candidate_keys: [['id']]}});
  assert.deepEqual(vectorScalarViewSpecification.views[0], {resource: 'vectors', resource_kind: 'table',
    schema_wire: vectorScalarSchemaWire, schema_cid: vectorScalarSchemaCid,
    facts_wire: vectorScalarFactsWire});
  assert.equal(vectorScalarSourceSuccesses.length, 12);
  assert.equal(vectorScalarSourceRefusals.length, 8);
  assert.equal(vectorScalarSourceSuccesses.filter(item => item.sourceReadSessionCount === 1).length, 8);
  assert.ok(vectorScalarSourceSuccesses.filter(item => item.format === 'json').every(item =>
    item.sourceReadCount === 0 && item.sourceReadSessionCount === 0));
});
