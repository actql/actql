import assert from 'node:assert/strict';
import test from 'node:test';
import {parameterSchema} from './parameter-schema.mjs';

test('Parameter int64 keeps its own closed shape and root declaration metadata', () => {
  for (const declaration of [false, true]) {
    const branch = parameterSchema(declaration).oneOf.filter(value => value.properties.type!.const === 'int64');
    assert.equal(branch.length, 1);
    assert.deepEqual(branch[0], {type:'object',additionalProperties:false,required:['type'],
      properties:{type:{const:'int64'},nullable:{type:'boolean',default:false},
        ...(declaration ? {default:{},meta:{$ref:'#/$defs/meta'}} : {})}});
  }
  assert.deepEqual(parameterSchema().oneOf.find(value => value.properties.type!.const === 'number')!.properties,
    {type:{const:'number'},nullable:{type:'boolean',default:false},integer:{type:'boolean'},minimum:{type:'number'},maximum:{type:'number'}});
});
