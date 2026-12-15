import assert from 'node:assert/strict';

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

// Two narrow inputs expose a large numeric sort workspace without hitting the
// scalar text work limit. Publish only one row so the Result wire limit is
// independent of the task that constructs the ordered relation.
export function relationExecutionByteCapacityProgram() {
  const inputRows = 1000;
  const values = (as: string, field: string) => ({
    as,
    values: {
      schema: {[field]: number},
      rows: Array.from({length: inputRows}, (_, value) => ({[field]: value})),
    },
  });
  return {
    version: 'actql/0.1', id: 'relation-execution-byte-capacity',
    stages: [{
      id: 'main', inputs: {}, steps: [
        values('left_rows', 'x'),
        values('right_rows', 'y'),
        {as: 'joined', from: 'left_rows', cross_join: {
          with: 'right_rows', select: {c0: 'left.x', c1: 'right.y'},
        }},
        {as: 'ordered', from: 'joined', sort: [{c0: 'desc'}, {c1: 'desc'}]},
        {as: 'selected', from: 'ordered', take: {offset: inputRows * inputRows - 1, count: 1}},
      ],
      results: {rows: {from: 'selected', fields: ['c0', 'c1']}},
    }],
    results: {answer: {from: {stage: 'main', result: 'rows'}}},
  };
}

// A small authored Program whose equal-key JOIN reads the much larger
// intermediate Result of a CROSS JOIN. Each left occurrence has one match.
export function relationEqualityCapacityProgram(count: 10000 | 50000) {
  const values = (as: string, fields: readonly string[], rows: readonly Record<string, number>[]) => ({
    as, values: {schema: Object.fromEntries(fields.map(field => [field, number])), rows},
  });
  // Keep field-name bytes small too. The independent Text budget is not
  // the row-count guard exercised by this fixture.
  const fields = ['k', 'v', 's'];
  // The 50,000-row case proves the relational operator reached its last
  // match while keeping the separate durable publication boundary small.
  const large = count === 50000;
  return {
    version: 'actql/0.1', id: `relation-equality-capacity-${count}`,
    stages: [{
      id: 'main', inputs: {}, steps: [
        values('keys', ['k'], Array.from({length: 100}, (_, index) => ({k: index % 10}))),
        values('numbers', ['v'], Array.from({length: count / 100}, (_, v) => ({v}))),
        {as: 'expanded', from: 'keys', cross_join: {
          with: 'numbers', select: {k: 'left.k', v: 'right.v'},
        }},
        values('dimension', ['lookup', 'stamp', 'other'], Array.from({length: 10}, (_, lookup) =>
          ({lookup, stamp: lookup + 100, other: 0}))),
        {as: 'matched', from: 'expanded', join: {
          kind: 'inner', with: 'dimension', on: [{left: 'k', right: 'lookup'}],
          select: {k: 'left.k', v: 'left.v', s: 'right.stamp'},
        }},
        ...(large ? [{as: 'last', from: 'matched', take: {offset: count - 1, count: 1}}] : []),
      ],
      results: {rows: {from: large ? 'last' : 'matched', fields}},
    }],
    results: {answer: {from: {stage: 'main', result: 'rows'}}},
  };
}

export function assertRelationEqualityRows(rows: readonly unknown[], count: 10000 | 50000) {
  if (count === 50000) {
    assert.deepEqual(rows, [{k: 9, v: 499, s: 109}]);
    return;
  }
  assert.equal(rows.length, count);
  const pairs = Array<number>(count / 10).fill(0);
  for (const row of rows) {
    assert(row !== null && typeof row === 'object');
    const {k: key, v: sequence, s: stamp} = row as Record<string, unknown>;
    assert(typeof key === 'number' && Number.isInteger(key) && key >= 0 && key < 10);
    assert(typeof sequence === 'number' && Number.isInteger(sequence) && sequence >= 0 && sequence < count / 100);
    assert.equal(stamp, key + 100);
    pairs[sequence * 10 + key]++;
  }
  assert(pairs.every(occurrences => occurrences === 10));
}


// 5,000 scalar input rows exercise two overlapping COUNT sort arrays.
// In each of four groups, exactly half the inputs have a non-null value.
export const groupedCountCapacityRows = Array.from({length: 4}, (_, k) => ({k, total: 1250, present: 625}));

export function groupedCountCapacityProgram() {
  return {
    version: 'actql/0.1', id: 'grouped-count-index-capacity',
    stages: [{
      id: 'main', inputs: {}, steps: [
        {as: 'keys', values: {schema: {k: number}, rows: groupedCountCapacityRows.map(({k}) => ({k}))}},
        {as: 'measures', values: {schema: {v: {...number, nullable: true}},
          rows: Array.from({length: 1250}, (_, index) => ({v: index % 2 === 0 ? null : index}))}},
        {as: 'input', from: 'keys', cross_join: {with: 'measures', select: {k: 'left.k', v: 'right.v'}}},
        {as: 'grouped', from: 'input', group: {by: ['k'],
          aggregates: {total: {fn: 'count'}, present: {fn: 'count', field: 'v'}}}},
      ],
      results: {rows: {from: 'grouped', fields: ['k', 'total', 'present']}},
    }],
    results: {answer: {from: {stage: 'main', result: 'rows'}}},
  };
}
