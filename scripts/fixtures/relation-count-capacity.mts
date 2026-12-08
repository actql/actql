const number = {type: 'number', nullable: false};

// The last occurrence proves that 1,001 JOIN rows were admitted before the
// authored TAKE. The final Result remains one row in both test variants.
export function relationCountCapacityProgram(width: number, maxOutputRows?: number) {
 const values = (as: string, field: string, count: number) => ({
  as,
  values: {schema: {[field]: number}, rows: Array.from({length: count}, () => ({[field]: 1}))},
 });
 return {
  version: 'actql/0.1', id: 'relation-count-capacity',
  stages: [{
   id: 'main', inputs: {}, steps: [
    values('left_rows', 'x', 11),
    values('right_rows', 'y', 91),
    {as: 'joined', from: 'left_rows', cross_join: {
     with: 'right_rows', select: {x: 'left.x'},
     ...(maxOutputRows === undefined ? {} : {max_output_rows: maxOutputRows}),
    }},
    {as: 'expanded', from: 'joined', derive: {payload: {repeat: [
     {literal: 'x'}, {add: [{field: 'x'}, {literal: width - 1}]},
    ]}}},
    {as: 'selected', from: 'expanded', take: {offset: 1000, count: 1}},
   ],
   results: {rows: {from: 'selected', fields: ['payload']}},
  }],
  results: {answer: {from: {stage: 'main', result: 'rows'}}},
 };
}
