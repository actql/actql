export const valuesDeriveDocument = JSON.stringify({
  version: 'actql/0.1', id: 'native-local-example',
  stages: [{
    id: 'main', inputs: {}, steps: [
      {values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 2}, {id: 1}]}, as: 'items'},
      {derive: {value: 'id + 40'}, as: 'computed'},
    ], results: {rows: {from: 'computed', fields: ['value']}},
  }],
  results: {answer: {from: {stage: 'main', result: 'rows'}}},
});
export const valuesDeriveRows = [{value: 42}, {value: 41}];
export const valuesDeriveLogicalResultCid = 'sha256:0de7c05cf267c414f68586ba2b66165c33b09a947d277e6c029a55d9e84aebcc';

export const crossJoinDocument = JSON.stringify({
  version: 'actql/0.1', id: 'native-workerd-cross-join',
  stages: [
    {id: 'left_input', inputs: {}, steps: [{as: 'values', values: {
      schema: {x: {type: 'number', nullable: false}}, rows: [{x: 2}, {x: 1}],
    }}], results: {rows: {from: 'values', fields: ['x']}}},
    {id: 'right_input', inputs: {}, steps: [{as: 'values', values: {
      schema: {y: {type: 'number', nullable: false}}, rows: [{y: 3}, {y: 9}],
    }}], results: {rows: {from: 'values', fields: ['y']}}},
    {id: 'join', inputs: {
      lhs: {result: {stage: 'left_input', result: 'rows'}},
      rhs: {result: {stage: 'right_input', result: 'rows'}},
    }, steps: [
      {from: 'lhs', as: 'pairs', cross_join: {with: 'rhs', select: {x: 'left.x', y: 'right.y'}}},
      {from: 'pairs', as: 'ordered', sort: [
        {field: 'x', dir: 'asc', nulls: 'last'}, {field: 'y', dir: 'desc', nulls: 'last'},
      ]},
    ], results: {rows: {from: 'ordered', fields: ['x', 'y']}}},
  ],
  results: {answer: {from: {stage: 'join', result: 'rows'}}},
});

export const crossJoinRows = [{x: 1, y: 9}, {x: 1, y: 3}, {x: 2, y: 9}, {x: 2, y: 3}];
export const crossJoinLogicalResultCid = 'sha256:ca7f50c7d683aca7af87a0f900163a0d7a2480eb6d268b9e77a52b79e3810e75';

export const groupedJoinDocument = JSON.stringify({
  version: 'actql/0.1', id: 'native-workerd-grouped-join',
  stages: [
    {id: 'orders', inputs: {}, steps: [{as: 'values', values: {
      schema: {region_id: {type: 'number', nullable: false}, amount: {type: 'number', nullable: false}},
      rows: [{region_id: 2, amount: 20}, {region_id: 1, amount: 8}, {region_id: 2, amount: 10},
        {region_id: 1, amount: 1}, {region_id: 3, amount: 10}, {region_id: 9, amount: 50}],
    }}], results: {rows: {from: 'values', fields: ['region_id', 'amount']}}},
    {id: 'regions', inputs: {}, steps: [{as: 'values', values: {
      schema: {id: {type: 'number', nullable: false}, label: {type: 'string', nullable: false}},
      rows: [{id: 1, label: 'east'}, {id: 3, label: 'south'}, {id: 2, label: 'west'}],
    }}], results: {rows: {from: 'values', fields: ['id', 'label']}}},
    {id: 'summary', inputs: {
      orders: {result: {stage: 'orders', result: 'rows'}},
      regions: {result: {stage: 'regions', result: 'rows'}},
    }, steps: [
      {from: 'orders', as: 'eligible', filter: 'amount >= 5'},
      {from: 'eligible', as: 'named', join: {with: 'regions', kind: 'inner',
        on: [{left: 'region_id', right: 'id'}], max_output_rows: 10, select: {region: 'right.label'}}},
      {from: 'named', as: 'counts', group: {by: ['region'], aggregates: {order_count: {fn: 'count'}}}},
      {from: 'counts', as: 'ordered', sort: [
        {field: 'order_count', dir: 'desc', nulls: 'last'}, {field: 'region', dir: 'asc', nulls: 'last'},
      ]},
    ], results: {rows: {from: 'ordered', fields: ['order_count', 'region']}}},
  ],
  results: {answer: {from: {stage: 'summary', result: 'rows'}}},
});

export const groupedJoinRows = [{order_count: 2, region: 'west'},
  {order_count: 1, region: 'east'}, {order_count: 1, region: 'south'}];
export const groupedJoinLogicalResultCid = 'sha256:3e10239242a21d982154f2cdcbf3d4eda835d0a7e1fbab2f0126db6c9a48c120';
