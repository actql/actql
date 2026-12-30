// Both installed entry points submit the same measured, keyed aggregate.
const count = 1001;
const number = {type: 'number', nullable: false};
const order = {field: 'id', dir: 'asc', nulls: 'first'};
const ids = Array.from({length: count}, (_, id) => id);
const program = {
  version: 'actql/0.1', id: 'fixture.aggregate_array_capacity',
  stages: [{
    id: 'main', inputs: {},
    steps: [
      {values: {schema: {id: number}, rows: ids.map(id => ({id}))}, as: 'raw'},
      {from: 'raw', assert_rows: {unique_by: ['id']}},
      {sort: [order]}, {take: count},
      {group: {by: [], aggregates: {
        ids: {fn: 'array_agg', field: 'id', order_by: [order], max_items: count},
      }}, as: 'out'},
    ],
    results: {rows: {from: 'out', fields: ['ids']}},
  }],
  results: {answer0: {from: {stage: 'main', result: 'rows'}}},
};
const resultName = 'answer0';
const input = {format: 'json' as const, text: JSON.stringify(program),
  sourceReadCount: 0, sourceReadSessionCount: 0};

export const explicitAggregateArrayCapacity = {max_aggregate_array_items: 1000};
export const aggregateArrayCapacitySuccess = {
  ...input, resultName, name: 'aggregate-array-1001-items', hostProfile: 'source-free-syntax',
  expected: [{ids}], columns: [{name: 'ids',
    contract: {type: 'array', nullable: false, items: number}}],
};
export const aggregateArrayCapacityFailure = {
  ...input, resultNames: [resultName], name: 'aggregate-array-explicit-quota', hostProfile: 'source-free-array-small',
  terminal: {code: 'ACTQL_E_EXECUTION_LIMIT', cause: 'aggregate.array_items_limit'},
};
export const aggregateArrayCapacitySuccesses = [aggregateArrayCapacitySuccess];
export const aggregateArrayCapacityFailures = [aggregateArrayCapacityFailure];
