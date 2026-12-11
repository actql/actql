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
