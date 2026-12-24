import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

type SealedResultCase = Readonly<{id: string; leftRows?: number; rightRows: number; columns: number; sorted: boolean}>;

export const sealedResultCases: readonly SealedResultCase[] = Object.freeze([
  {id: '10k-2', rightRows: 100, columns: 2, sorted: false},
  {id: '10k-15', rightRows: 100, columns: 15, sorted: false},
  {id: '100k-2', rightRows: 1000, columns: 2, sorted: false},
  {id: '100k-2-ordered', rightRows: 1000, columns: 2, sorted: true},
  {id: '100k-15', rightRows: 1000, columns: 15, sorted: false},
].map(entry => Object.freeze(entry)));

const defaultLeftRows = 100;
const number = {type: 'number', nullable: false};
const fieldsFor = ({columns}: Pick<SealedResultCase, 'columns'>) => Array.from({length: columns}, (_, i) => String.fromCharCode(97 + i));
const cells = <Value,>(fields: readonly string[], value: Value) => Object.fromEntries(fields.map(field => [field, value]));

export function sealedResultProgram(entry: SealedResultCase) {
  const {id, leftRows = defaultLeftRows, rightRows, sorted} = entry;
  const fields = fieldsFor(entry);
  const steps: Record<string, unknown>[] = [
    {as: 'left_rows', values: {schema: {x: number},
      rows: Array.from({length: leftRows}, (_, x) => ({x: sorted ? x : 1}))}},
    {as: 'right_rows', values: {schema: {y: number},
      rows: Array.from({length: rightRows}, () => ({y: 1}))}},
    {as: 'joined', from: 'left_rows', cross_join: {with: 'right_rows', select: cells(fields, 'left.x')}},
  ];
  if (sorted) steps.push({as: 'ordered', from: 'joined', sort: [{field: fields[0], dir: 'desc', nulls: 'last'}]});
  return {version: 'actql/0.1', id: `sealed-result-${id}`, stages: [{id: 'main', inputs: {}, steps,
    results: {rows: {from: sorted ? 'ordered' : 'joined', fields}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}};
}

function expectedRow(entry: SealedResultCase, fields: readonly string[], index: number) {
  const leftRows = entry.leftRows ?? defaultLeftRows;
  return cells(fields, entry.sorted ? leftRows - 1 - Math.floor(index / entry.rightRows) : 1);
}

export async function verifySealedResultRows(entry: SealedResultCase, rows: AsyncIterable<unknown> | Iterable<unknown>) {
  const fields = fieldsFor(entry);
  const count = (entry.leftRows ?? defaultLeftRows) * entry.rightRows;
  let index = 0;
  for await (const row of rows) {
    assert(index < count, 'Published an extra row');
    assert.deepEqual(row, expectedRow(entry, fields, index), `Result row ${index}`);
    index++;
  }
  assert.equal(index, count, 'Published every original row');
}

// Use the product's public reader above for rows. Check the physical file
// against the independent canonical body, and the saved logical CID against
// the same input under its Relation envelope. No record is changed.
export async function verifySealedResultIdentity(entry: SealedResultCase, root: string, runDefinitionCid?: string) {
  const fields = fieldsFor(entry);
  const rows = (entry.leftRows ?? defaultLeftRows) * entry.rightRows;
  const physical = createHash('sha256').update('[');
  const logical = createHash('sha256').update('{"sort":"relation","value":[');
  for (let first = 0; first < rows; first += entry.rightRows) {
    const row = JSON.stringify(expectedRow(entry, fields, first));
    const group = (first === 0 ? '' : ',') + row + (',' + row).repeat(entry.rightRows - 1);
    physical.update(group);
    logical.update(group);
  }
  const physicalCid = `sha256:${physical.update(']').digest('hex')}`;
  const logicalCid = `sha256:${logical.update(']}').digest('hex')}`;
  const db = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const records = runDefinitionCid === undefined
      ? db.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'committed_result'").all()
      : db.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records
          WHERE namespace = 'committed_result' AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).all(runDefinitionCid);
    assert.equal(records.length, 1);
    const wire = records[0].wire;
    assert(typeof wire === 'string');
    const [version, , name, , , , committedLogicalCid, , , , , , materialCid, , , digest,
      , , completeness, committedRows, committedBytes, committedFields] = JSON.parse(wire);
    assert.equal(version, 'committed-result-record-v1');
    assert.equal(name, 'answer');
    assert.equal(completeness, 'complete');
    assert.deepEqual(committedFields, fields);
    assert.equal(committedRows, rows);
    assert.equal(committedLogicalCid, logicalCid);
    assert.match(materialCid, /^sha256:[a-f0-9]{64}$/u);
    assert.equal(`sha256:${digest}`, physicalCid);
    const actual = createHash('sha256');
    const payload = join(root, 'results', `payload-${materialCid.slice('sha256:'.length)}`);
    let bytes = 0;
    for await (const chunk of createReadStream(payload)) {
      assert(Buffer.isBuffer(chunk));
      bytes += chunk.length;
      actual.update(chunk);
    }
    assert.equal(bytes, committedBytes);
    assert.equal(`sha256:${actual.digest('hex')}`, physicalCid);
    return {id: entry.id, rows, columns: fields.length, logicalCid, physicalCid};
  } finally {db.close();}
}
