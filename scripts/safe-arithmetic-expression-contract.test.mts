import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {updateGoogleScalarContracts, updateSafeArithmeticScalarLaw, type GoogleScalarArtifacts,
  type GoogleScalarExpressions, type Schema} from './google-scalar-expression-contract.mjs';
type SchemaKind = 'source' | 'node';
type SafeArithmeticScalarLaw = Parameters<typeof updateSafeArithmeticScalarLaw>[0] & {
  number: {non_finite_result: string; safe_divide_by_zero: string};
};

const binary = ['safe_add', 'safe_subtract', 'safe_multiply', 'safe_divide'];
const names = [...binary, 'safe_negate'];
type Branch = Schema & {properties: Record<string, Schema>};
type Expressions = GoogleScalarExpressions & {
  schemas: Record<SchemaKind, {oneOf: Branch[]}>;
  laws: Record<string, {value: string; signature: string; evaluation: string}>;
};
function fixtures(): [Expressions, GoogleScalarArtifacts] {
  const source = {oneOf: ['contains', 'abs', 'safe_div'].map<Branch>(name => ({type: 'object', additionalProperties: false,
    required: [name], properties: {[name]: name === 'abs' ? {$ref: '#/$defs/source_expression'}
      : {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/source_expression'}}}}))};
  const node = {oneOf: ['contains', 'abs', 'safe_div'].map<Branch>(name => ({type: 'object', additionalProperties: false,
    required: ['op', 'body'], properties: {op: {const: name}, body: name === 'abs' ? {$ref: '#/$defs/machine_expression'}
      : {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/machine_expression'}}}}))};
  return [{schemas: {source, node}, laws: {}}, {artifact_schemas: {program: structuredClone(source)}, artifact_schema_cids: {}}];
}
function requireBranch(expression: Expressions, kind: SchemaKind, name: string): Branch {
  const branch = expression.schemas[kind].oneOf.find(shape => kind === 'source'
    ? shape.required?.[0] === name : shape.properties.op.const === name);
  assert.ok(branch, name);
  return branch;
}
const grammar = readFileSync('spec/grammar/actql-expression-0.1.ebnf', 'utf8');

test('SAFE contract source and machine shapes have exact arity and preserve legacy safe_div', () => {
  const [expression, protocol] = fixtures();
  const legacy = [structuredClone(expression.schemas.source.oneOf[2]), structuredClone(expression.schemas.node.oneOf[2])];
  const counts = updateGoogleScalarContracts(expression, protocol, grammar, true);
  for (const name of names) {
    assert.deepEqual(counts[name], {source: 2, node: 1});
    const source = requireBranch(expression, 'source', name);
    const node = requireBranch(expression, 'node', name);
    assert.deepEqual(source.properties[name], name === 'safe_negate' ? {$ref: '#/$defs/source_expression'}
      : {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/source_expression'}});
    assert.deepEqual(node.properties.body, name === 'safe_negate' ? {$ref: '#/$defs/machine_expression'}
      : {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/machine_expression'}});
  }
  assert.deepEqual(expression.schemas.source.oneOf.find(shape => shape.required?.[0] === 'safe_div'), legacy[0]);
  assert.deepEqual(expression.schemas.node.oneOf.find(shape => shape.properties.op.const === 'safe_div'), legacy[1]);
  assert.equal(expression.laws.safe_div, undefined);
  updateGoogleScalarContracts(expression, protocol, grammar);
  const prepared = structuredClone([expression, protocol]);
  updateGoogleScalarContracts(expression, protocol, grammar, true);
  assert.deepEqual([expression, protocol], prepared);
});

test('SAFE contract verification rejects changed exception domains arities and predecessor meanings', () => {
  const mutations: ((input: Expressions) => void)[] = [
    body => { body.laws.safe_divide.value = 'zero divisor only'; },
    body => { body.laws.safe_negate.signature = 'always nullable'; },
    body => { body.laws.safe_add.evaluation = 'catch every error'; },
    body => { body.laws.safe_multiply.signature = 'NUMERIC'; },
    body => { requireBranch(body, 'source', 'safe_subtract').properties.safe_subtract.maxItems = 3; },
    body => { requireBranch(body, 'node', 'safe_negate').properties.body = {type: 'array'}; },
  ];
  for (const mutate of mutations) {
    const [expression, protocol] = fixtures();
    updateGoogleScalarContracts(expression, protocol, grammar, true);
    mutate(expression);
    assert.throws(() => updateGoogleScalarContracts(expression, protocol, grammar));
  }
  const scalar: SafeArithmeticScalarLaw = {number: {non_finite_result: 'failure', safe_divide_by_zero: 'null'}};
  updateSafeArithmeticScalarLaw(scalar, true);
  assert.deepEqual(scalar.number.safe_arithmetic, {
    domain: 'finite-ieee754-binary64-only', safe_add: 'overflow-null', safe_subtract: 'overflow-null',
    safe_multiply: 'overflow-null', safe_divide: 'zero-divisor-or-overflow-null', safe_negate: 'finite-negation-cannot-overflow',
    legacy_safe_div: 'zero-divisor-null-overflow-failure', underflow: 'finite-rounded-result-including-canonical-positive-zero',
    boundary: 'only-own-arithmetic-errors-after-once-only-eager-children',
  });
  assert.equal(scalar.number.non_finite_result, 'failure');
  assert.equal(scalar.number.safe_divide_by_zero, 'null');
  updateSafeArithmeticScalarLaw(scalar);
  assert.ok(scalar.number.safe_arithmetic);
  scalar.number.safe_arithmetic.legacy_safe_div = 'overflow-null';
  assert.throws(() => updateSafeArithmeticScalarLaw(scalar));
});
