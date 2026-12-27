import {countDocument} from './fixtures/relation-documents.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {createWorkersFiniteRuntime} from '../../_build/workers/finite-test-runtime.mjs';
import {exerciseWorkersFinitePackage} from '../../scripts/fixtures/workers-finite-package-acceptance.mjs';
import {finiteExpressionConfiguration, finiteExpressionInput} from './fixtures/finite-expression.mjs';

type Configuration = ReturnType<typeof finiteExpressionConfiguration>;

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
