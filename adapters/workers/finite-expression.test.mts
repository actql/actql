import {countDocument, hundredOrderDocument, sumDocument} from './fixtures/relation-documents.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {createWorkersFiniteRuntime} from '../../_build/workers/finite-test-runtime.mjs';
import {exerciseWorkersFinitePackage} from '../../scripts/fixtures/workers-finite-package-acceptance.mjs';
import {finiteExpressionConfiguration, finiteExpressionInput, finiteNumericProfileCid} from './fixtures/finite-expression.mjs';

type Configuration = ReturnType<typeof finiteExpressionConfiguration>;

const expected = [{region: 'east', order_count: 2}, {region: 'west', order_count: 1}];

test('finite runtime executes filter and derive before COUNT through the original Run', async () => {
  const input = finiteExpressionInput(countDocument());
  const result = await exerciseWorkersFinitePackage(createWorkersFiniteRuntime, input, 128);
  assert.deepEqual(result.rows, expected);
  assert.equal(result.measurement.rowCount, 2);
});

test('the original 100-row filter and COUNT shape preserves every input row', async () => {
  // Independently tallied from the finite arithmetic input generator.
  const expected = [{region: 'central', order_count: 10}, {region: 'east', order_count: 10},
    {region: 'north', order_count: 11}, {region: 'south', order_count: 10},
    {region: 'west', order_count: 10}];
  const result = await exerciseWorkersFinitePackage(createWorkersFiniteRuntime,
    finiteExpressionInput(hundredOrderDocument()), 128);
  assert.deepEqual(result.rows, expected);
});

test('finite runtime executes SUM after filter and derive with the explicit numeric contract', async () => {
  const configuration = finiteExpressionConfiguration();
  (configuration.environment as Configuration['environment'] & {numeric_profile_cid?: string})
    .numeric_profile_cid = finiteNumericProfileCid;
  const result = await exerciseWorkersFinitePackage(createWorkersFiniteRuntime,
    finiteExpressionInput(sumDocument(), configuration), 128);
  assert.deepEqual(result.rows, [{region: 'east', order_count: 2, total: 100},
    {region: 'west', order_count: 1, total: 60}]);
});

test('finite expression installation cannot infer missing contracts or partial budgets', async () => {
  const configuration = finiteExpressionConfiguration();
  delete (configuration as Partial<Configuration>).fragments;
  const input = finiteExpressionInput(countDocument(), configuration);
  await assert.rejects(exerciseWorkersFinitePackage(createWorkersFiniteRuntime, input, 128));
  for (const mutate of [(value: Configuration) => {delete (value.fragments.limits.logical as Partial<Configuration['fragments']['limits']['logical']>).max_work;},
    (value: Configuration) => {value.fragments.contract = '{}';},
    (value: Configuration) => {value.fragments.ordered = '{}';},
    (value: Configuration) => {value.fragments = undefined as unknown as Configuration['fragments'];},
    (value: Configuration) => {value.fragments.limits.logical.max_input_rows = 100 as unknown as bigint;}]) {
    const changed = finiteExpressionConfiguration(); mutate(changed);
    assert.throws(() => createWorkersFiniteRuntime(0, changed));
  }
});

test('finite expression execution preserves explicit selected row and work ceilings', async () => {
  for (const mutate of [(value: Configuration) => {value.fragments.limits.logical.max_input_rows = 1n;},
    (value: Configuration) => {value.fragments.limits.logical.max_work = 1n;}]) {
    const configuration = finiteExpressionConfiguration(); mutate(configuration);
    const input = finiteExpressionInput(countDocument(), configuration);
    await assert.rejects(exerciseWorkersFinitePackage(createWorkersFiniteRuntime, input, 128));
  }
});
