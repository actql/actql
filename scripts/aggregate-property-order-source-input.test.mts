import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {aggregatePropertyOrderProgram, aggregatePropertyOrderArrayProgram, aggregateDefaultDelimiterProgram,
  aggregatePropertyOrderSuccesses as successes, aggregatePropertyOrderRefusals as refusals,
  aggregatePropertyOrderExecutionFailures as failures}
  from './fixtures/aggregate-property-order-source-input.mjs';
import {publicQueryProfiles} from './fixtures/public-query-profiles.mjs';

test('collection orders discriminate input properties, current slots and independent per-call order', () => {
  const expected = (name: string) => successes.find(item => item.name.endsWith(name))!.expected;
  assert.deepEqual(expected('-sql'), [{names: 'b|b|a|c'}]);
  assert.deepEqual(expected('per-call-opposite-order'), [{names: 'b|b|a|c', reverse: 'c|a|b|b'}]);
  assert.deepEqual(expected('current-and-snapshot'), [{current: 'a|c|b|b', previous: 'b|b|a|c'}]);
  assert.deepEqual(expected('input-over-sibling'), [{payload: 5, names: 'b|b|a|c'}]);
  assert.deepEqual(expected('filtered-input'), [{names: 'b|b|a'}]);
  assert.deepEqual(expected('empty-global'), [{names: null}]);
  for (const name of ['parenthesized-receiver', 'parenthesized-qualified-receiver', 'parenthesized-range-collision']) {
    assert.deepEqual(expected(name), [{names: 'b|b|a|c'}]);
  }
  assert.deepEqual(expected('parenthesized-receiver-empty'), [{names: null}]);
  const collision = successes.find(item => item.name.endsWith('parenthesized-range-collision'))!;
  assert.ok(collision.text.includes('other.score AS score FROM objects'));
  assert.ok(collision.text.includes('ORDER BY (payload.payload).score NULLS LAST, id'));
  assert.ok(collision.text.endsWith('FROM colliding AS payload'));
  // Flattening the explicit object receiver into a range-qualified column
  // would instead order by other.score and concatenate a|c|b|b.
  assert.notDeepEqual(collision.expected, [{names: 'a|c|b|b'}]);
  const sql = successes.find(item => item.name.endsWith('-sql'))!;
  const parameters = sql.parameters as {p3: unknown} & Record<'p1' | 'p2' | 'p4' | 'o1' | 'o2' | 'o3', {score: number | null}>;
  assert.deepEqual([parameters.p1.score, parameters.p2.score, parameters.p3], [20, 10, null]);
  assert.deepEqual([parameters.o1.score, parameters.o2.score, parameters.o3.score], [5, 30, 15]);
  assert.equal(parameters.p4.score, null);
  assert.equal(sql.sourceRows!.filter(row => row.id === 2).length, 2);
});

test('independent JSON controls preserve predicate, scalar aggregate argument and actual array key assertion', () => {
  const controls = successes.filter(item => item.format === 'json' && item.name.startsWith('aggregate-property-order-'));
  assert.deepEqual(controls.map(item => JSON.parse(item.text)),
    [aggregatePropertyOrderProgram, aggregateDefaultDelimiterProgram, aggregatePropertyOrderArrayProgram]);
  for (const item of controls) assert.equal(item.parameterDeclarations, undefined);
  assert.deepEqual(aggregatePropertyOrderProgram.stages[0].steps[0].filter,
    {gt: [{field: 'id'}, {literal: 0}]});
  assert.deepEqual(aggregatePropertyOrderProgram.stages[1].steps[3].group.aggregates.names,
    {fn: 'string_agg', field: 'name', order_by: [{field: 'key', dir: 'asc', nulls: 'last'},
      {field: 'id', dir: 'asc', nulls: 'first'}], max_bytes: 65536, delimiter: '|'});
  const array = successes.find(item => item.name.endsWith('keyed-array'))!;
  assert.ok(array.text.includes('ASSERT UNIQUE BY (id) |> ORDER BY id |> LIMIT 4'));
  assert.deepEqual(aggregatePropertyOrderArrayProgram.stages[1].steps[2], {assert_rows: {unique_by: ['id']}});
  assert.deepEqual(aggregatePropertyOrderArrayProgram.stages[1].steps[4], {take: 4});
  assert.deepEqual(array.expected, [{ids: [2, 1, 3, 4]}]);
  assert.deepEqual(array.columns, [{name: 'ids', contract: {type: 'array', nullable: false,
    items: {type: 'number', nullable: false}}}]);
});

test('collection order cases retain one source acquisition and standard installed ceilings', () => {
  for (const item of successes) assert.equal(item.sourceReadSessionCount, 1);
  for (const item of successes.filter(item => item.name.startsWith('aggregate-property-order-'))) assert.deepEqual(Object.keys(item.parameters as object).sort(),
    Object.keys(aggregatePropertyOrderProgram.params).sort());
  const groups = publicQueryProfiles<{name: string}>({successes, refusals, executionFailures: failures});
  assert.equal(groups.length, 1);
  assert.equal(groups[0].name, 'standard');
  assert.equal(Object.hasOwn(groups[0].capacity, 'max_execution_bytes'), false);
  assert.deepEqual((['successes', 'refusals', 'executionFailures'] as const)
    .map(kind => groups[0].inputs[kind].length), [40, 24, 1]);
});

test('delimiter chunk expectations distinguish decoded, raw and decomposed values', () => {
  const get = (name: string) => successes.find(item => item.name.endsWith(name))!;
  assert.deepEqual(get('delimiter-chunks-sql').expected, [{names: 'b|b|a|c'}]);
  assert.deepEqual(get('delimiter-chunks-pipe-raw').expected, [{names: 'b\\n\rb\\n\ra\\n\rc'}]);
  assert.deepEqual(get('delimiter-chunks-decomposed').expected, [{names: 'be\u0301be\u0301ae\u0301c'}]);
  for (const name of ['delimiter-chunks-sql', 'delimiter-chunks-pipe-raw', 'delimiter-chunks-decomposed']) {
    assert.deepEqual(get(name).columns, [{name: 'names', contract: {type: 'string', nullable: true}}]);
  }
  for (const fragment of ["'a'\"b\"", "'a' '\\400'", "'a' || 'b'"]) {
    assert.ok(refusals.some(item => item.text.includes(fragment)));
  }
});

test('default delimiter keeps duplicates, filter demand, NULL output and nullable Result contract', () => {
  const get = (name: string) => successes.find(item => item.name.endsWith(name))!;
  for (const name of ['default-independent-json', 'default-sql', 'default-pipe']) {
    assert.deepEqual(get(name).expected, [{names: 'b,b,a,c'}]);
    assert.deepEqual(get(name).columns, [{name: 'names', contract: {type: 'string', nullable: true}}]);
  }
  const aggregate = aggregateDefaultDelimiterProgram.stages[1].steps[3];
  assert('group' in aggregate);
  assert.equal(aggregate.group.aggregates.names.delimiter, ',');
  assert.deepEqual(get('explicit-empty-delimiter').expected, [{names: 'bbac'}]);
  assert.deepEqual(get('default-filter').expected, [{names: 'b,b,a'}]);
  for (const name of ['default-empty', 'default-all-null']) assert.deepEqual(get(name).expected, [{names: null}]);
});

test('ordinary packed route and focused selection both include collection property order cases', async () => {
  const driver = await readFile(new URL('./test-packed-public-query.mts', import.meta.url), 'utf8');
  const app = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  for (const name of ['aggregatePropertyOrderSuccesses', 'aggregatePropertyOrderRefusals',
    'aggregatePropertyOrderExecutionFailures']) assert.ok(app.includes('push(...' + name + ')'));
  assert.ok(app.includes('ACTQL_TEST_AGGREGATE_PROPERTY_ORDER_ONLY'));
  assert.ok(driver.includes('--aggregate-property-order-only'));
  assert.ok(driver.includes('aggregate-property-order-source-input.mjs'));
});


test('grouped STRING_AGG delimiters preserve complete independent values and nullable schemas', () => {
  const get = (name: string) => successes.find(item => item.name.endsWith(name))!;
  assert.deepEqual(get('grouped-delimiter-sql').expected, [{names: 'b|b|a|c'}]);
  assert.deepEqual(get('grouped-delimiter-pipe-raw').expected, [{names: 'b\\n\rb\\n\ra\\n\rc'}]);
  assert.deepEqual(get('grouped-delimiter-empty').expected, [{names: null}]);
  for (const name of ['grouped-delimiter-sql', 'grouped-delimiter-pipe-raw', 'grouped-delimiter-empty']) {
    assert.deepEqual(get(name).columns, [{name: 'names', contract: {type: 'string', nullable: true}}]);
    assert.equal(get(name).sourceReadSessionCount, 1);
  }
  const negative = refusals.filter(item => item.name.includes('refuse-grouped-delimiter-'));
  assert.equal(negative.length, 4);
  assert.ok(negative.every(item => item.expectedCode === 'ClientProgramInvalidInput'));
});
