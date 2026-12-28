export const sampleRestRows = [{id: 'one', label: 'first'}, {id: 'two', label: 'second'}];
// SHA-256 of the canonical Relation preimage for the two fixture rows in order.
export const sampleRestLogicalResultCid = 'sha256:dfe6d04c7e4775d7afdb8fae9dcb40e65cfb92db5d0d118dc546a34212ee4999';
export const sampleRestPath = '/v1/entries';
export const sampleRestToken = 'sample-rest-fixture-token';
export const sampleRestCursor = 'opaque/+';
// The same two pages and encoded cursor as test/receipt_wbtest.mbt.
export const sampleRestTargets = [
  '/v1/entries?limit=1',
  '/v1/entries?limit=1&after=opaque%2F%2B',
];
export const sampleRestQuery = (alias: string) => `SELECT id, label FROM ${alias}.entries |> RESULT entries`;

export function sampleRestPageBody(rows: typeof sampleRestRows, page: 0 | 1) {
  return JSON.stringify(page === 0 ? {entries: [rows[0]], cursor: sampleRestCursor} : {entries: [rows[1]]});
}
