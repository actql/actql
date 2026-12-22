import assert from 'node:assert/strict';

const leftCount = 40, rightCount = 27;
const fields = Array.from({length: 10}, (_, index) => `value_${index}`);
const contract = {type: 'number', nullable: false};
const values = (as: string, column: string, count: number) => ({
  as, values: {schema: {[column]: contract}, rows: Array.from({length: count}, () => ({[column]: 1}))},
});

export const largeDefaultResultProgram = {
  version: 'actql/0.1', id: 'large-default-result',
  stages: [{
    id: 'main', inputs: {},
    steps: [
      values('left_rows', 'x', leftCount),
      values('right_rows', 'y', rightCount),
      {as: 'joined', from: 'left_rows', cross_join: {
        with: 'right_rows', select: Object.fromEntries(fields.map(name => [name, 'left.x'])),
      }},
    ],
    results: {rows: {from: 'joined', fields}},
  }],
  results: {main: {from: {stage: 'main', result: 'rows'}}},
};

export function assertLargeDefaultResult(rows: readonly unknown[]) {
  const expected = Object.fromEntries(fields.map(name => [name, 1]));
  assert.equal(rows.length, leftCount * rightCount);
  let bytes = 0;
  for (const row of rows) {
    assert.deepEqual(row, expected);
    bytes += Buffer.byteLength(JSON.stringify(row) + '\n');
  }
  assert(bytes > 64 * 1024);
  return {rows: rows.length, jsonlBytes: bytes};
}
