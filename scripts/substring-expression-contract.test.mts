import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {updateSubstringContracts, substringLaw, type SubstringSchema} from './substring-expression-contract.mjs';
type Contract = Parameters<typeof updateSubstringContracts>;
type Expressions = Contract[0] & {
  laws: {substring: typeof substringLaw; envelopes: string};
  schemas: {expression: {$defs: {expression: {oneOf: SubstringSchema[]}}}; evaluation_envelope: SubstringSchema};
};
type Inputs = [Expressions, Contract[1], Contract[2]];
type TextTimeBase = {
  source_schema: {oneOf: SubstringSchema[]};
  evaluation_envelope_schema: SubstringSchema;
  bound_derivation: Record<string, unknown>;
};
const read = <T,>(path: string): T => JSON.parse(readFileSync(path, 'utf8'));
const bodies = (): Inputs => ['actql-expressions','actql-protocol-schemas','actql-production-profile-schemas'].map(name => read(`spec/contracts/${name}.json`)) as Inputs;
const shape = (expression: Expressions) => expression.schemas.expression.$defs.expression.oneOf.find(x => x.required?.[0] === 'substring')!;

test('substring current schemas preserve optional named length and local references', () => {
  const input = bodies();
  updateSubstringContracts(...input, true);
  updateSubstringContracts(...input);
  const prepared = structuredClone(input);
  updateSubstringContracts(...input, true);
  assert.deepEqual(input, prepared, 'owner update must be idempotent');
  assert.deepEqual(shape(input[0]).properties!.substring!, {
    type:'object',additionalProperties:false,required:['value','start'],properties:{
      value:{$ref:'#/$defs/expression'},start:{$ref:'#/$defs/expression'},length:{$ref:'#/$defs/expression'},
    },
  });
  assert.deepEqual(input[0].laws.substring, substringLaw);
});

test('substring owner rejects stale shape semantics profile membership and identity pins', () => {
  for (const mutate of [
    ([e]) => {shape(e).properties!.substring!.required!.push('length');},
    ([e]) => {shape(e).additionalProperties = true;},
    ([e]) => {shape(e).properties!.substring!.properties!.value!.$ref = '#/$defs/other';},
    ([e]) => {shape(e).properties!.substring!.additionalProperties = true;},
    ([e]) => {shape(e).properties!.substring!.properties!.length! = {type:'number'};},
    ([e]) => {e.laws.substring.value = 'old interval intersection';},
    ([e]) => {e.laws.substring.admission = 'ignore resource obligations';},
    ([e]) => {e.schemas.evaluation_envelope.properties!.operation!.enum!.push('substring');},
    ([,p]) => {p.artifact_registry_cid = 'sha256:'+'0'.repeat(64);},
    ([,,p]) => {p.schemas.text_time_expression!.oneOf!.push({required:['substring']});},
    ([,,p]) => {p.schemas.text_time_evaluation_envelope!.properties!.operation!.enum!.push('substring');},
    ([,,p]) => {p.schemas.text_time_evaluation_barrier!.properties!.evaluations!.items!.properties!.operation!.enum!.push('substring');},
    ([,,p]) => {p.schema_cids.text_time_expression = 'sha256:'+'0'.repeat(64);},
    ([,,p]) => {p.registry_cid = 'sha256:'+'0'.repeat(64);},
  ] as ((input: Inputs) => void)[]) {
    const input=bodies(); updateSubstringContracts(...input,true); mutate(input);
    assert.throws(()=>updateSubstringContracts(...input));
  }
});

test('substring keeps the inherited fixed-arity text/time base profile', () => {
  const base = read<TextTimeBase>('spec/dependencies/actql-text-time-base.json');
  const source = base.source_schema.oneOf.find(x => x.required?.[0] === 'substring')!;
  assert.deepEqual(source.properties!.substring!.required, ['value', 'start', 'length']);
  assert.ok(base.evaluation_envelope_schema.properties!.operation!.enum!.includes('substring'));
  assert.match(JSON.stringify(base.bound_derivation.substring), /length/);
});
