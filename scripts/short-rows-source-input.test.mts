import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {shortRowsProgram, zeroRowsProgram, shortRowsSuccesses, shortRowsRefusals} from './fixtures/short-rows-source-input.mjs';

function selectCase<T extends {name: string}>(values: readonly T[]) {
  const byName = new Map(values.map(item => [item.name, item]));
  return (name: string) => {
    const item = byName.get(name);
    assert.ok(item, `Missing fixture ${name}`);
    return item;
  };
}

test('short ROWS independent control distinguishes moving cumulative and current rows', () => {
  const cases = selectCase(shortRowsSuccesses);
  assert.deepEqual(JSON.parse(cases('short-rows-independent-json').text), shortRowsProgram);
  const bounded = shortRowsProgram.stages[1].steps[0];
  assert.ok('analytic' in bounded && bounded.analytic);
  assert.deepEqual(bounded.analytic.frame,
    {start: {preceding: 1}, end: 'current_row'});
  assert.deepEqual(cases('short-rows-sql-preceding').expected,
    [{id: 1, total: null}, {id: 2, total: 20}, {id: 3, total: 30}, {id: 4, total: 30}, {id: 5, total: 20}]);
  assert.notDeepEqual(cases('short-rows-sql-preceding').expected,
    cases('short-rows-unbounded-preceding').expected);
  assert.notDeepEqual(cases('short-rows-sql-preceding').expected,
    cases('short-rows-current-row').expected);
  assert.deepEqual(cases('short-rows-typed-empty').columns, cases('short-rows-sql-preceding').columns);
  const undeclared = shortRowsRefusals.find(item => item.name === 'short-rows-refuse-undeclared-parameter');
  assert.ok(undeclared);
  assert.equal(undeclared.expectedCode, 'ClientProgramParameterUndeclared');
  assert.equal(undeclared.parameterDeclarations, undefined);
  assert.ok(shortRowsRefusals.filter(item => item !== undeclared)
    .every(item => item.expectedCode === 'ClientProgramInvalidInput'));
});

test('ordinary packed corpus and narrow short ROWS selection retain the same cases', async () => {
  const corpus = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  const driver = await readFile(new URL('./test-packed-public-query.mts', import.meta.url), 'utf8');
  assert.ok(corpus.includes('scopeInputs.successes.push(...shortRowsSuccesses)'));
  assert.ok(corpus.includes('scopeInputs.refusals.push(...shortRowsRefusals)'));
  assert.ok(corpus.match(/const scopeOnly = ([^;]+);/u)?.[1].split(' || ').includes('shortRowsOnly'));
  assert.ok(corpus.includes('shortRowsOnly ? {successes: shortRowsSuccesses'));
  assert.ok(driver.includes("runtimeEnvironment.ACTQL_TEST_SHORT_ROWS_ONLY = '1'"));
  assert.ok(driver.includes("['scripts/fixtures/short-rows-source-input.mjs', 'short-rows-source-input.mjs']"));
  assert.ok(driver.slice(driver.indexOf('const narrowPublicQuery =')).split('];')[0].includes("'--short-rows-only'"));
  assert.match(driver.slice(driver.indexOf('if (plannerSelectionOnly || twoSourceExampleOnly ||')),
    /process\.argv\.includes\('--short-rows-only'\).*?return;/su);
});

test('zero ROWS controls preserve physical observations and reject forbidden categories', () => {
  const cases = selectCase(shortRowsSuccesses);
  assert.deepEqual(JSON.parse(cases('short-rows-zero-independent-json').text), zeroRowsProgram);
  const zero = zeroRowsProgram.stages[1].steps[0];
  assert.ok('analytic' in zero && zero.analytic);
  assert.deepEqual(zero.analytic.frame,
    {start: 'current_row', end: 'current_row'});
  const single = [{id: 1, total: null}, {id: 2, total: 20}, {id: 3, total: 10},
    {id: 4, total: 20}, {id: 5, total: null}];
  for (const name of ['zero-independent-json', 'zero-sql-both-directions', 'zero-pipe-short']) {
    const item = cases('short-rows-' + name);
    assert.deepEqual(item.expected, single);
    assert.deepEqual(item.columns, [{name: 'id', contract: {type: 'number', nullable: false}},
      {name: 'total', contract: {type: 'number', nullable: true}}]);
    assert.equal(item.sourceReadSessionCount, 1);
  }
  assert.deepEqual(cases('short-rows-zero-named-following').expected,
    [{id: 1, total: 20}, {id: 2, total: 30}, {id: 3, total: 30}, {id: 4, total: 20}, {id: 5, total: null}]);
  assert.deepEqual(cases('short-rows-zero-typed-empty').expected, []);
  assert.equal(shortRowsRefusals.filter(item => item.name.includes('zero-category-')).length, 4);
  assert.deepEqual(shortRowsRefusals.find(item => item.name === 'short-rows-refuse-zero-parameter')?.parameters,
    {before: 0});
});
