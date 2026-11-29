import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {open, readFile} from 'node:fs/promises';
import {isDeepStrictEqual} from 'node:util';

type Scalar = string | number | boolean | null;
type Row = Readonly<Record<string, unknown>>;
export type ReportedRowsOracle = Readonly<{
  rowOrder: 'sequence' | 'multiset'; columnOrder: readonly string[]; rows: readonly Row[];
}>;
export type ReportedRowsComparison =
  | Readonly<{status: 'matches' | 'differs'; rowOrder: ReportedRowsOracle['rowOrder'];
      expectedRows: number; actualRows: number; rowsSha256: string;
      matchesColumnOrder: boolean; matchesRows: boolean}>
  | Readonly<{status: 'unavailable'; reason: 'no-delivered-result' | 'unverified-delivery' | 'invalid-jsonl'}>;
type CorpusCase = Readonly<{id: string; originalId: number; group: string;
  input: {format: 'aql-text'; text: string; sha256: string};
  oracle: {kind: string; rowOrder?: string; columnOrder?: readonly string[]; schemaStatus?: string; rows?: readonly Row[];
    resultName?: string; columns?: readonly unknown[]; profiles?: readonly string[]; inputRows?: number}}>;
type CorpusSequence = Readonly<{originalPrefix: readonly string[]; focus: string;
  healthyControl: {format: 'aql-text'; text: string; expectedRows: readonly Record<string, Scalar>[]};
  contrasts: readonly string[]}>;
export type OrdinaryParityProfile = 'default' | 'explicit_large';

const fixtureDirectory = new URL('./fixtures/', import.meta.url);
const sha256 = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');

async function readFixtureBytes(name: string) {
  const bytes = await readFile(new URL(name, fixtureDirectory));
  assert(bytes.length <= 4 * 1024 ** 2, 'Release input exceeds bounded JSON');
  return bytes;
}

export async function readOrdinaryParityCorpus() {
  const bytes = await readFixtureBytes('ordinary-parity-compatibility-corpus.json');
  const {cases, sameHostSequence} = JSON.parse(bytes.toString('utf8')) as {
    cases: readonly CorpusCase[]; sameHostSequence: CorpusSequence;
  };
  return {cases, sameHostSequence, digest: sha256(bytes)};
}

function verifyCorpusSQL(item: CorpusCase) {
  assert.equal(item.input.format, 'aql-text');
  assert.equal(sha256(Buffer.from(item.input.text)), item.input.sha256, 'Original corpus SQL bytes changed');
}

export function admittedReportedRows(oracle: CorpusCase['oracle']): ReportedRowsOracle | undefined {
  if (oracle.kind !== 'reported_rows') return undefined;
  const {rowOrder, columnOrder, rows} = oracle;
  assert(rowOrder === 'sequence' || rowOrder === 'multiset', 'Invalid reported row order rule');
  assert(Array.isArray(columnOrder) && columnOrder.every(column => typeof column === 'string') &&
    new Set(columnOrder).size === columnOrder.length && Array.isArray(rows) &&
    rows.every(row => isDeepStrictEqual(Object.keys(row), columnOrder)),
  'Invalid original reported row columns');
  return {rowOrder, columnOrder, rows};
}

export async function compareOrdinaryReportedRows(oracle: ReportedRowsOracle, delivered?: {
  path: string; sha256: string;
}): Promise<ReportedRowsComparison> {
  if (!delivered) return {status: 'unavailable', reason: 'no-delivered-result'};
  let file;
  try {
    file = await open(delivered.path, 'r');
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === 'ENOENT')
      return {status: 'unavailable', reason: 'unverified-delivery'};
    throw error;
  }
  let body;
  try {
    // Historical reported rows are small. Never allocate an arbitrary body
    // from a divergent Result or use bytes that fail the original receipt hash.
    const stat = await file.stat();
    if (!stat.isFile() || stat.size > 1024 * 1024)
      return {status: 'unavailable', reason: 'unverified-delivery'};
    const buffer = Buffer.alloc(stat.size + 1);
    const {bytesRead} = await file.read({buffer, length: buffer.length, position: 0});
    if (bytesRead !== stat.size) return {status: 'unavailable', reason: 'unverified-delivery'};
    body = buffer.subarray(0, bytesRead);
  } finally {
    await file.close();
  }
  const rowsSha256 = sha256(body);
  if (rowsSha256 !== delivered.sha256) return {status: 'unavailable', reason: 'unverified-delivery'};
  const decoded = body.toString('utf8');
  let rows: unknown[];
  try {
    if (!Buffer.from(decoded).equals(body) || (decoded !== '' && !decoded.endsWith('\n')))
      return {status: 'unavailable', reason: 'invalid-jsonl'};
    rows = decoded === '' ? [] : decoded.slice(0, -1).split('\n').map(line => JSON.parse(line) as unknown);
  } catch (error) {
    if (error instanceof SyntaxError) return {status: 'unavailable', reason: 'invalid-jsonl'};
    throw error;
  }
  const isRow = (row: unknown): row is Row => row !== null && typeof row === 'object' && !Array.isArray(row);
  if (!rows.every(isRow)) return {status: 'unavailable', reason: 'invalid-jsonl'};
  const matchesColumnOrder = rows.every(row => isDeepStrictEqual(Object.keys(row), oracle.columnOrder));
  const sameNames = rows.every(row => Object.keys(row).length === oracle.columnOrder.length &&
    oracle.columnOrder.every(column => Object.hasOwn(row, column)));
  const values = (records: readonly Row[]) => {
    const lines = records.map(row => JSON.stringify(oracle.columnOrder.map(column => row[column])));
    return oracle.rowOrder === 'multiset' ? lines.sort() : lines;
  };
  const matchesRows = sameNames && isDeepStrictEqual(values(rows), values(oracle.rows));
  return {status: matchesColumnOrder && matchesRows ? 'matches' : 'differs', rowOrder: oracle.rowOrder,
    expectedRows: oracle.rows.length, actualRows: rows.length, rowsSha256, matchesColumnOrder, matchesRows};
}

export function ordinaryParityComparisonCases(corpus: Awaited<ReturnType<typeof readOrdinaryParityCorpus>>) {
  const ordinaryCount = 73;
  assert.equal(corpus.cases.length, ordinaryCount + 15, 'Incomplete W0 parity corpus');
  const cases = corpus.cases.map((item, index) => {
    const originalId = index + 1;
    assert.equal(item.originalId, originalId, 'Original W0 case order changed');
    assert.equal(item.id, `compat-${String(originalId).padStart(2, '0')}`, 'Original W0 case identity changed');
    verifyCorpusSQL(item);
    const isLarge = originalId > ordinaryCount;
    assert.equal(item.group === 'large', isLarge, 'Original W0 large-case membership changed');
    const profiles: readonly OrdinaryParityProfile[] = isLarge ? ['default', 'explicit_large'] : ['default'];
    if (isLarge) {
      assert.equal(item.oracle.kind, 'large_investigation');
      assert.deepEqual(item.oracle.profiles, profiles, 'Original W0 large profiles changed');
    } else {
      assert(['reported_rows', 'missing_in_original', 'no_publication', 'jsonl_bytes'].includes(item.oracle.kind),
        'Unknown W0 ordinary oracle');
      admittedReportedRows(item.oracle);
    }
    return {...item, profiles};
  });
  const {sameHostSequence} = corpus;
  assert.deepEqual(sameHostSequence.originalPrefix, cases.slice(0, 13).map(item => item.id),
    'Original W0 same-Host sequence changed');
  assert.equal(sameHostSequence.focus, sameHostSequence.originalPrefix.at(-1), 'Original W0 same-Host focus changed');
  return {corpusSha256: corpus.digest, cases, sameHostSequence};
}
