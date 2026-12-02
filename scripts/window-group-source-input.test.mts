import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {windowGroupSourceSuccesses as normal, windowGroupSourceRefusals as refused,
  windowGroupSourceRows} from './fixtures/window-group-source-input.mjs';

test('window group independent rows preserve duplicate contributions and aggregate-local filters', () => {
  assert.equal(normal.length, 9);
  assert.equal(refused.length, 9);
  assert.deepEqual(windowGroupSourceRows, [
    {id: 3, amount: 30}, {id: 1, amount: null},
    {id: 2, amount: 20}, {id: 3, amount: 30},
  ]);
  const field = normal.find(c => c.name === 'window-group-json-field');
  const expression = normal.find(c => c.name === 'window-group-json-expression-filter-distinct');
  assert(field?.format === 'json');
  assert.deepEqual(field.results.answer.rows, [
    {window_start: 0, window_end: 60000, cohort: 'a', n: 2, total: 20},
    {window_start: 0, window_end: 60000, cohort: 'b', n: 2, total: 60},
  ]);
  assert(expression?.format === 'json');
  assert.deepEqual(expression.results.answer.rows.map(r => r.total), [21, 31]);
  const program = JSON.parse(expression.text) as {
    stages: {inputs: unknown; steps: {window_group?: {aggregates: {n: unknown; total: unknown}}}[]}[];
  };
  assert.equal(program.stages.length, 2);
  assert.deepEqual(program.stages[1].inputs, {records: {result: {stage: 'capture', result: 'source'}}});
  const grouped = program.stages[1].steps.find(s => s.window_group)?.window_group;
  assert(grouped);
  assert.deepEqual(grouped.aggregates.n, {fn: 'count'});
  assert.deepEqual(grouped.aggregates.total, {fn: 'sum',
    expr: {add: [{coalesce: [{field: 'amount'}, {literal: 0}]}, {literal: 1}]},
    filter: {not: {is_null: {field: 'amount'}}}, distinct: true});
});

test('SQL AQL and JSON controls share full ordered schemas and one acquisition including empty inputs', () => {
  const expectedColumns = [
    {name: 'window_start', contract: {type: 'number', nullable: false}},
    {name: 'window_end', contract: {type: 'number', nullable: false}},
    {name: 'cohort', contract: {type: 'string', nullable: false, max_utf8_bytes: 1}},
    {name: 'n', contract: {type: 'number', nullable: false}},
    {name: 'total', contract: {type: 'number', nullable: true}},
  ];
  for (const variant of ['field', 'expression-filter-distinct', 'empty']) {
    const cases = normal.filter(c => c.name.endsWith('-' + variant));
    assert.equal(cases.length, 3);
    assert.deepEqual(cases.map(c => c.format), ['json', 'sql', 'aql-text']);
    const jsonCase = cases[0];
    assert(jsonCase.format === 'json');
    for (const c of cases) {
      const resultName = c.format === 'json' ? 'answer' : 'main';
      assert.equal(c.sourceReadSessionCount, 1);
      const selected = c.format === 'json' ? c.results.answer : c.results.main;
      assert.deepEqual(selected.columns, expectedColumns);
      assert.deepEqual(c.results, {[resultName]: jsonCase.results.answer});
      if (variant === 'empty') {
        assert.deepEqual(c.sourceRows, []);
        assert.deepEqual(selected.rows, []);
      }
    }
  }
});

test('window group public matrix uses normal module delivery and completed-case observations', () => {
  const acceptance = readFileSync('scripts/fixtures/packed-public-query.mts', 'utf8');
  const consumer = readFileSync('scripts/test-packed-public-query.mts', 'utf8');
  assert.ok(acceptance.includes('scopeInputs.successes.push(...windowGroupSourceSuccesses)'));
  assert.ok(acceptance.includes('scopeInputs.refusals.push(...windowGroupSourceRefusals)'));
  assert.ok(consumer.includes('--window-group-only'));
  assert.ok(consumer.includes("['scripts/fixtures/window-group-source-input.mjs', 'window-group-source-input.mjs']"));
  assert.ok(consumer.includes('window-group-receipts.local.json'));
  assert.ok(acceptance.includes("if (item.name.startsWith('window-group-')) await windowGroupReceipts.record(item, mode)"));
  const unresolvedOrder = refused.find(c => c.name === 'window-group-unresolved-order');
  assert.ok(unresolvedOrder);
  assert.equal(unresolvedOrder.expectedCode, 'ClientProgramOrderUnresolved');
  for (const c of refused) {
    if (c !== unresolvedOrder) assert.equal(c.expectedCode, 'ClientProgramInvalidInput');
  }
});

test('window group registrations are part of the exact current full registration pin', async () => {
  const {version, sourceBaseline, ...expected} = JSON.parse(
    readFileSync('scripts/fixtures/public-query-inventory.json', 'utf8'));
  assert.equal(version, 'actql-public-query-fixture-inventory/0.1');
  assert.equal(sourceBaseline, '76916b2b57ca8e06d9e74099349b17c263ccb411');
  const {registeredPublicQueryInventory} = await import('./public-query-inventory.mjs');
  assert.deepEqual(await registeredPublicQueryInventory(), expected);
});

test('window group is a documented profile surface form and grammar keyword', () => {
  const profile = JSON.parse(readFileSync('spec/frontend/frontend-profile-r1.json', 'utf8')) as {
    features: {feature_id: string; surface_forms: string[]}[];
  };
  assert.ok(profile.features.find(f => f.feature_id === 'query.cte')?.surface_forms.some(f => f.startsWith('|> window_group(')));
  assert.match(readFileSync('spec/grammar/actql-query-0.1.ebnf', 'utf8'), /"window_group"/u);
});
