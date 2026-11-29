import assert from 'node:assert/strict';
import test from 'node:test';
import {analyticPartitionExpressionSuccesses as corpus,
  windowKeyReceiverProgram as program, windowKeyReceiverSuccesses as cases}
  from './fixtures/analytic-partition-expression-source-input.mjs';

test('window key control computes once and preserves repeated keys and distinct order', () => {
  const steps = program.stages[1].steps;
  assert.deepEqual(steps[0], {from: 'records',
    derive: {key: {gt: [{field: 'amount'}, {literal: 25}]}}});
  const first = steps[1], second = steps[2];
  assert.ok('analytic' in first && first.analytic && 'analytic' in second && second.analytic);
  assert.deepEqual(first.analytic.partition_by, ['key', 'key']);
  assert.deepEqual(second.analytic.partition_by, ['key']);
  assert.equal(first.analytic.order_by[1].dir, 'asc');
  assert.equal(second.analytic.order_by[0].dir, 'desc');
  assert.deepEqual(JSON.parse(cases[0].text), program);
  assert.deepEqual(cases[0].expected.map(row => [row.pos, row.ranking]),
    [[1, 2], [2, 1], [1, 2], [1, 2], [2, 1], [2, 1]]);
});

test('nullable object controls detect receiver collapse and preserve typed empty output', () => {
  assert.deepEqual(cases[4].expected.map(row => row.ranking), [1, 1, 4, 3, 2, 1]);
  assert.deepEqual(cases[5].expected.map(row => row.ranking), [6, 5, 4, 3, 2, 1]);
  assert.notDeepEqual(cases[4].expected, cases[5].expected);
  const parameters = cases[4].parameters;
  assert.ok(parameters && typeof parameters === 'object' && 'c' in parameters && 'e' in parameters);
  assert.equal(parameters.c, null);
  assert.deepEqual(parameters.e, {bucket: null});
  assert.deepEqual(cases[3].expected, []);
  assert.deepEqual(cases[3].columns, cases[1].columns);
  assert.equal(cases.length, 6);
  for (const item of cases) {
    assert.ok(corpus.includes(item));
    assert.equal(item.sourceReadSessionCount, 1);
    assert.equal(item.hostProfile, 'analytic-order');
  }
});
