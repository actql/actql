import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {computedObjectPropertyProgram, computedObjectPropertySuccesses as successes,
  computedObjectPropertyRefusals as refusals, computedObjectPropertyExecutionFailures as failures,
  setObjectMemberProgram, setObjectMemberSuccesses, setObjectMemberRefusals,
  objectColumnStarProgram, objectColumnStarSuccesses, objectColumnStarRefusals,
  computedObjectStarProgram, computedObjectStarSuccesses, computedObjectStarRefusals,
  parenthesizedSourceRangeProgram, parenthesizedSourceRangeSuccesses, parenthesizedSourceRangeRefusals}
  from './fixtures/computed-object-property-source-input.mjs';
import {publicQueryProfiles} from './fixtures/public-query-profiles.mjs';

function requiredFixture<Value>(value: Value | null | undefined): Value {
  assert.ok(value !== null && value !== undefined);
  return value;
}

function record(value: unknown): Record<string, unknown> {
  assert.ok(value !== null && typeof value === 'object' && !Array.isArray(value));
  return value as Record<string, unknown>;
}

test('computed receiver fixtures distinguish ORDER output aliases from selected inputs', () => {
  const alias = successes.find(item => item.name.endsWith('order-receiver-alias'));
  assert.ok(alias !== undefined);
  const input = successes.find(item => item.name.endsWith('order-qualified-control'));
  assert.ok(input !== undefined);
  assert.deepEqual(requiredFixture(alias.expected).map(row => record(row).id), [1, 3, 4, 2, 2]);
  assert.deepEqual(requiredFixture(input.expected).map(row => record(row).id), [2, 2, 3, 1, 4]);
  // These independent keys are computed directly from the authored parameters,
  // not by a Frontend or runtime expression evaluator.
  const parameters = record(alias.parameters);
  const original = ['p1', 'p2', 'o3', 'p4'].map(name => record(parameters[name]).score);
  const replaced = ['o1', 'o2', 'o3', 'o4'].map(name => record(parameters[name]).score);
  assert.deepEqual(original, [20, 10, 15, null]);
  assert.deepEqual(replaced, [5, 30, 15, 25]);
  assert.deepEqual(requiredFixture(alias.columns).map(column => column.name), ['id', 'original_score', 'payload']);
});

test('computed receiver controls retain member NULL, duplicate JOIN rows and empty types', () => {
  const sql = successes.find(item => item.name.endsWith('sql-coalesce'));
  assert.ok(sql !== undefined);
  assert.deepEqual(sql.expected, [{id: 1, score: 20}, {id: 2, score: 10},
    {id: 2, score: 10}, {id: 3, score: 15}, {id: 4, score: null}]);
  const parameters = record(sql.parameters);
  assert.equal(parameters.p3, null);
  assert.equal(record(parameters.p4).score, null);
  assert.equal(record(parameters.o4).score, 25);
  const join = successes.find(item => item.name.endsWith('join-receiver-inputs'));
  assert.ok(join !== undefined);
  assert.deepEqual(requiredFixture(join.expected).map(row => record(row).id), [1, 2, 2, 2, 2, 3, 4]);
  const empty = successes.find(item => item.name.endsWith('empty-typed'));
  assert.ok(empty !== undefined);
  assert.deepEqual(empty.expected, []);
  assert.deepEqual(empty.sourceRows, []);
  assert.deepEqual(empty.columns, sql.columns);
  for (const item of successes) assert.equal(item.sourceReadSessionCount, 1);
});

test('independent machine control uses existing typed property and checked parameter contracts', () => {
  const control = successes.find(item => item.format === 'json');
  assert.ok(control !== undefined);
  assert.deepEqual(JSON.parse(control.text), computedObjectPropertyProgram);
  assert.equal(control.parameterDeclarations, undefined);
  assert.deepEqual(computedObjectPropertyProgram.params.p1,
    {type: 'object', nullable: true, fields: {score: {type: 'number', nullable: true},
      nested: {type: 'object', nullable: true, fields: {score: {type: 'number', nullable: true}}}}});
  assert.deepEqual(computedObjectPropertyProgram.stages[1].steps[2],
    {derive: {score: {property: {name: 'score',
      value: {coalesce: [{field: 'payload'}, {field: 'other'}]}}}}});
  assert.deepEqual(record(computedObjectPropertyProgram.stages[0].steps[0]).filter,
    {gt: [{field: 'id'}, {literal: 0}]});
  const groups = publicQueryProfiles({successes, refusals, executionFailures: failures});
  assert.equal(groups.length, 1);
  assert.equal(groups[0].name, 'standard');
  // Authored case inventory: the member-case regressions must reach the same
  // installed profile as the original computed-receiver cases.
  assert.deepEqual(groups[0].inputs.successes.map(item => item.name), [
    'independent-json', 'sql-coalesce', 'pipe-case-and-parameter',
    'order-receiver-alias', 'member-case-order-alias', 'order-qualified-control',
    'member-case-qualified-reuse', 'current-and-snapshot', 'join-receiver-inputs',
    'empty-typed', 'lazy-case-receiver',
  ].map(name => 'computed-object-property-' + name).concat([
    'parenthesized-source-range-json-control', 'parenthesized-source-range-sql',
    'parenthesized-source-range-pipe', 'parenthesized-source-range-quoted',
    'parenthesized-source-range-empty', 'computed-object-property-parenthesized-range-nested',
    'computed-object-property-parenthesized-value-range-collision',
  ]).concat(objectColumnStarSuccesses.map(item => item.name))
    .concat(computedObjectStarSuccesses.map(item => item.name))
    .concat(setObjectMemberSuccesses.map(item => item.name)));
  assert.deepEqual((['refusals', 'executionFailures'] as const)
    .map(kind => groups[0].inputs[kind].length), [18, 1]);
  const lazy = successes.find(item => item.name.endsWith('lazy-case-receiver'));
  assert.ok(lazy !== undefined);
  assert.deepEqual(Object.keys(record(lazy.parameterDeclarations)).sort(), ['o1', 'p1', 'p2']);
  assert.deepEqual(Object.keys(record(lazy.parameters)).sort(), ['o1', 'p1', 'p2']);
  assert.deepEqual(Object.keys(failures[0].parameterDeclarations).sort(), ['p1', 'p2']);
  assert.deepEqual(Object.keys(failures[0].parameters).sort(), ['p1', 'p2']);
});

test('computed receiver corpus runs in the ordinary packed route as well as a focused selection', async () => {
  const app = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  const driver = await readFile(new URL('./test-packed-public-query.mts', import.meta.url), 'utf8');
  for (const name of ['computedObjectPropertySuccesses', 'computedObjectPropertyRefusals',
    'computedObjectPropertyExecutionFailures']) {
    assert.ok(app.includes('push(...' + name + ')'));
  }
  assert.ok(app.includes('ACTQL_TEST_COMPUTED_OBJECT_PROPERTY_ONLY'));
  assert.ok(driver.includes('computed-object-property-source-input.mjs'));
  assert.ok(driver.includes('--computed-object-property-only'));
});


test('parenthesized source ranges retain independent predicates, NULL, duplicates and complete columns', () => {
  const control = parenthesizedSourceRangeSuccesses[0];
  assert.deepEqual(JSON.parse(control.text), parenthesizedSourceRangeProgram);
  assert.deepEqual(record(parenthesizedSourceRangeProgram.stages[0].steps[0]).filter,
    {gt: [{field: 'id'}, {literal: 0}]});
  assert.deepEqual(record(parenthesizedSourceRangeProgram.stages[1].steps[0]).derive,
    {value: {add: [{field: 'amount'}, {literal: 0}]}});
  assert.deepEqual(control.expected, [{id: 2, value: 10}, {id: 2, value: 10},
    {id: 1, value: 20}, {id: 4, value: 40}, {id: 3, value: null}]);
  assert.deepEqual(control.columns, [{name: 'id', contract: {type: 'number', nullable: false}},
    {name: 'value', contract: {type: 'number', nullable: true}}]);
  assert.deepEqual(parenthesizedSourceRangeSuccesses[4].columns, control.columns);
  assert.deepEqual(parenthesizedSourceRangeSuccesses[4].expected, []);
  for (const fixture of parenthesizedSourceRangeSuccesses) {
    assert.equal(successes.filter(item => item === fixture).length, 1);
    assert.equal(fixture.sourceReadSessionCount, 1);
  }
  assert.deepEqual(parenthesizedSourceRangeRefusals.map(item => item.expectedCode),
    Array(3).fill('ClientProgramInvalidInput'));
  for (const fixture of parenthesizedSourceRangeRefusals) {
    assert.equal(refusals.filter(item => item === fixture).length, 1);
  }
});


test('object column stars retain authored nullable values, canonical fields and original range slots', () => {
  const [control, sql] = objectColumnStarSuccesses;
  assert.deepEqual(JSON.parse(control.text), objectColumnStarProgram);
  assert.equal(control.parameterDeclarations, undefined);
  const fields = record(record(sql.parameterDeclarations.p1).fields);
  assert.deepEqual(Object.keys(fields), ['score', 'nested']);
  assert.deepEqual(sql.columns.map(value => value.name), ['id', 'nested', 'score']);
  assert.equal(record(fields.score).nullable, false);
  assert.equal(sql.columns[2].contract.nullable, true);
  assert.deepEqual(sql.expected.map(row => record(row).id), [1, 2, 2, 3, 4]);
  assert.deepEqual(sql.expected[3], {id: 3, nested: null, score: null});
  const current = objectColumnStarSuccesses.find(item => item.name.endsWith('current-slot'));
  assert.ok(current !== undefined);
  const retained = objectColumnStarSuccesses.find(item => item.name.endsWith('retained-range'));
  assert.ok(retained !== undefined);
  assert.deepEqual(current.expected.map(row => record(row).score), [5, 30, 30, 15, 25]);
  assert.deepEqual(retained.expected.map(row => record(row).score), [20, 10, 10, null, 40]);
  assert.equal(current.columns[2].contract.nullable, false);
  assert.deepEqual(requiredFixture(objectColumnStarSuccesses.find(item => item.name.endsWith('empty'))).expected, []);
  assert.deepEqual(objectColumnStarProgram.stages[1].steps[2], {derive: {
    nested: {property: {name: 'nested', value: {field: 'payload'}}},
    score: {property: {name: 'score', value: {field: 'payload'}}},
  }});
  for (const item of objectColumnStarSuccesses) assert.equal(item.sourceReadSessionCount, 1);
  for (const item of objectColumnStarRefusals) assert.equal(item.expectedCode, 'ClientProgramInvalidInput');
});

test('computed object stars preserve receiver nullability, duplicate rows and one evaluated receiver', () => {
  const [control, sql] = computedObjectStarSuccesses;
  assert.deepEqual(JSON.parse(control.text), computedObjectStarProgram);
  assert.equal(control.parameterDeclarations, undefined);
  assert.deepEqual(computedObjectStarProgram.stages[1].steps[2],
    {derive: {receiver: {coalesce: [{field: 'payload'}, {field: 'other'}]}}});
  assert.deepEqual(sql.columns.map(item => item.name), ['id', 'nested', 'score']);
  assert.deepEqual(sql.expected.map(item => record(item).score), [20, 10, 10, 15, 40]);
  assert.equal(sql.columns[2].contract.nullable, false);
  const conditional = computedObjectStarSuccesses.find(item => item.name.endsWith('pipe-case'));
  assert.ok(conditional !== undefined);
  assert.equal(conditional.columns[2].contract.nullable, true);
  assert.deepEqual(conditional.expected, sql.expected);
  const nullable = computedObjectStarSuccesses.find(item => item.name.endsWith('nullable-case'));
  assert.ok(nullable !== undefined);
  assert.equal(nullable.columns[2].contract.nullable, true);
  assert.deepEqual(nullable.expected[3], {id: 3, nested: null, score: null});
  const current = computedObjectStarSuccesses.find(item => item.name.endsWith('current-slot'));
  assert.ok(current !== undefined);
  assert.deepEqual(current.expected.map(item => record(item).score), [5, 30, 30, 15, 25]);
  const ordered = computedObjectStarSuccesses.find(item => item.name.endsWith('repeated-order'));
  assert.ok(ordered !== undefined);
  assert.deepEqual(ordered.expected.map(item => record(item).id), [2, 2, 3, 1, 4]);
  const grouped = computedObjectStarSuccesses.find(item => item.name.endsWith('grouped'));
  assert.ok(grouped !== undefined);
  assert.deepEqual(grouped.expected, [{score: 10, n: 2}, {score: 15, n: 1},
    {score: 20, n: 1}, {score: 40, n: 1}]);
  assert.deepEqual(requiredFixture(computedObjectStarSuccesses.find(item => item.name.endsWith('empty'))).expected, []);
  for (const item of computedObjectStarSuccesses) {
    assert.equal(successes.filter(candidate => candidate === item).length, 1);
    assert.equal(item.sourceReadSessionCount, 1);
  }
  for (const item of computedObjectStarRefusals) {
    assert.equal(refusals.filter(candidate => candidate === item).length, 1);
    assert.equal(item.expectedCode, item.name === 'computed-object-star-scalar'
      ? 'ClientProgramImplementationLimit' : 'ClientProgramInvalidInput');
  }
});


test('set member fixtures preserve independent complete-row equality, NULL and declared output order', () => {
  for (const operation of ['intersect', 'except'] as const) {
    const cases = setObjectMemberSuccesses.filter(item => item.name.includes('-' + operation + '-'));
    const [control, cte, data, empty] = cases;
    assert.deepEqual(JSON.parse(control.text), setObjectMemberProgram(operation));
    assert.equal(control.parameterDeclarations, undefined);
    const steps = setObjectMemberProgram(operation).stages[1].steps;
    assert.deepEqual(record(steps[2]).filter, {not: {eq: [{field: 'id'}, {literal: 1}]}});
    assert.deepEqual(record(steps[5])[operation], {with: 'right', duplicates: 'distinct'});
    assert.deepEqual(record(record(steps[6]).derive).score, {property: {value: {field: 'payload'}, name: 'score'}});
    const expected = operation === 'intersect'
      ? [{id: 2, score: 10}, {id: 3, score: null}, {id: 4, score: null}]
      : [{id: 1, score: 20}];
    for (const item of [control, cte, data]) assert.deepEqual(item.expected, expected);
    assert.ok(cte.text.includes('payload.SCORE'));
    assert.ok(data.text.includes('payload.`SCORE`'));
    assert.deepEqual(empty.expected, []);
    assert.deepEqual(empty.sourceRows, []);
    for (const item of cases) {
      assert.deepEqual(item.columns, [{name: 'id', contract: {type: 'number', nullable: false}},
        {name: 'score', contract: {type: 'number', nullable: true}}]);
      assert.equal(item.sourceReadSessionCount, 1);
      assert.equal(successes.filter(candidate => candidate === item).length, 1);
    }
  }
  for (const item of setObjectMemberRefusals) {
    assert.equal(item.expectedCode, 'ClientProgramInvalidInput');
    assert.equal(refusals.filter(candidate => candidate === item).length, 1);
  }
});
