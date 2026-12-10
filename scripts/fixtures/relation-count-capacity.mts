const number = {type: 'number', nullable: false};

export function relationCountCapacityProgram(width: number, maxOutputRows?: number, rightRows = 91) {
  const leftRows = 11;
  const values = (as: string, field: string, count: number) => ({
    as,
    values: {schema: {[field]: number}, rows: Array.from({length: count}, () => ({[field]: 1}))},
  });
  return {
    version: 'actql/0.1', id: 'relation-count-capacity',
    stages: [{
      id: 'main', inputs: {}, steps: [
        values('left_rows', 'x', leftRows),
        values('right_rows', 'y', rightRows),
        {as: 'joined', from: 'left_rows', cross_join: {
          with: 'right_rows', select: {x: 'left.x'},
          ...(maxOutputRows === undefined ? {} : {max_output_rows: maxOutputRows}),
        }},
        {as: 'expanded', from: 'joined', derive: {payload: {repeat: [
          {literal: 'x'}, {add: [{field: 'x'}, {literal: width - 1}]},
        ]}}},
        // Retain the last occurrence as the Result, after expanding each row.
        {as: 'selected', from: 'expanded', take: {offset: leftRows * rightRows - 1, count: 1}},
      ],
      results: {rows: {from: 'selected', fields: ['payload']}},
    }],
    results: {answer: {from: {stage: 'main', result: 'rows'}}},
  };
}
