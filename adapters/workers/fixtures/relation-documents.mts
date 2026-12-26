export function valuesDocument(rows: readonly unknown[] = [{id: 1}, {id: 2}], nullable = false) {
  return JSON.stringify({version: 'actql/0.1', id: 'workers-finite',
    stages: [{id: 'source', inputs: {}, steps: [{values: {
      schema: {id: {type: 'number', nullable}}, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['id']}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

export function countDocument() {
  return JSON.stringify({version: 'actql/0.1', id: 'finite-expression-count',
    stages: [{id: 'main', inputs: {}, steps: [
      {values: {schema: {region: {type: 'string', nullable: false},
        amount: {type: 'number', nullable: false}, quantity: {type: 'number', nullable: false}},
      rows: [{region: 'east', amount: 1, quantity: 2}, {region: 'east', amount: 20, quantity: 3},
        {region: 'west', amount: 30, quantity: 2}, {region: 'east', amount: 40, quantity: 1}]}, as: 'orders'},
      {from: 'orders', filter: 'amount >= 10', as: 'filtered'},
      {from: 'filtered', derive: {net: 'amount * quantity'}, as: 'derived'},
      {from: 'derived', group: {by: ['region'], aggregates: {order_count: {fn: 'count'}}}, as: 'grouped'},
      {from: 'grouped', sort: [{field: 'region', dir: 'asc', nulls: 'last'}], as: 'sorted'},
    ], results: {rows: {from: 'sorted', fields: ['region', 'order_count']}}}],
    results: {answer: {from: {stage: 'main', result: 'rows'}}}});
}

export const numericDocument = (operation = 'sum') => JSON.stringify({version: 'actql/0.1',
  id: 'numeric-profile', stages: [{id: 'main', inputs: {}, steps: [
    {as: 'input', values: {schema: {x: {type: 'number', nullable: false}}, rows: [{x: 1}, {x: 2}]}},
    {as: 'grouped', from: 'input', group: {by: [], aggregates: {
      total: operation === 'count' ? {fn: 'count'} : {fn: operation, field: 'x'},
    }}},
  ], results: {rows: {from: 'grouped', fields: ['total']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}});

export function hundredOrderDocument() {
  const document = JSON.parse(countDocument());
  const regions = ['central', 'east', 'north', 'south', 'west'];
  document.stages[0].steps[0].values.rows = Array.from({length: 100}, (_, index) =>
    ({region: regions[index % 5], amount: (17 * index) % 100 + 1, quantity: index % 5 + 1}));
  document.stages[0].steps[1].filter = 'amount >= 50';
  return JSON.stringify(document);
}

export function sumDocument() {
  const document = JSON.parse(countDocument());
  document.stages[0].steps[3].group.aggregates.total = {fn: 'sum', field: 'net'};
  document.stages[0].results.rows.fields.push('total');
  return JSON.stringify(document);
}
