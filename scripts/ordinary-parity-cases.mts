import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {open, readFile} from 'node:fs/promises';
import {isDeepStrictEqual} from 'node:util';
import {tokenizer, tokTypes} from 'acorn';
import type {Token} from 'acorn';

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
export type LargeResultOracle = Readonly<{
  columns: readonly string[]; rowCount: number; bytes: number; sha256: string;
}>;
type DeliveredResultBytes = Readonly<{bytes: number; sha256: string}>;
type LargeResultComparison =
  | Readonly<{status: 'matches' | 'differs'; expected: LargeResultOracle; actual: DeliveredResultBytes}>
  | Readonly<{status: 'unavailable'; reason: 'no-delivered-result' | 'unverified-delivery'}>;
type CorpusCase = Readonly<{id: string; originalId: number; group: string;
  input: {format: 'aql-text'; text: string; sha256: string};
  oracle: {kind: string; rowOrder?: string; columnOrder?: readonly string[]; schemaStatus?: string; rows?: readonly Row[];
    resultName?: string; columns?: readonly unknown[]; profiles?: readonly string[]; inputRows?: number;
    independentAlgebra?: unknown}}>;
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

export function admittedLargeResult(oracle: CorpusCase['oracle']): LargeResultOracle | undefined {
  if (oracle.kind !== 'large_investigation') return undefined;
  const {inputRows, independentAlgebra} = oracle;
  assert(inputRows === 10_000 || inputRows === 100_000 || inputRows === 1_000_000, 'Changed original large input extent');
  assert(independentAlgebra !== null && typeof independentAlgebra === 'object', 'Missing independent large oracle');
  const algebra = independentAlgebra as Record<string, unknown>;
  const hash = createHash('sha256');
  let bytes = 0, rowCount = 0;
  function row(line: string) {
    hash.update(line);
    bytes += line.length;
    rowCount += 1;
  }
  // Result delivery specifies canonical UTF-8 JSONL with keys in resolved
  // field order. These original workloads yield only ASCII integer columns.
  let columns: readonly string[];
  switch (algebra.kind) {
    case 'typed_sum_control_only':
      assert.equal(algebra.count, inputRows, 'Changed typed SUM control extent');
      assert.equal(algebra.sum, String(BigInt(inputRows) * (BigInt(inputRows) + 1n) / 2n), 'Changed typed SUM control sum');
      return undefined;
    case 'one_count':
      assert.equal(algebra.count, 100, 'Changed independent join count');
      columns = ['n'];
      row('{"n":100}\n');
      break;
    case 'integer_progression': {
      const {count} = algebra;
      assert(typeof count === 'number' && algebra.column === 'n' && algebra.first === 1 && algebra.step === 1 &&
        (count === inputRows || count === 100), 'Changed ordered large progression');
      columns = ['n'];
      for (let n = 1; n <= count; n++) row(`{"n":${n}}\n`);
      break;
    }
    case 'ordered_buckets':
      assert(algebra.firstBucket === 0 && algebra.lastBucket === 9 && algebra.countPerBucket === inputRows / 10,
        'Changed ordered large bucket oracle');
      columns = ['bucket', 'n'];
      for (let bucket = 0; bucket < 10; bucket++) row(`{"bucket":${bucket},"n":${inputRows / 10}}\n`);
      break;
    default:
      assert.fail('Unknown independent large oracle');
  }
  return {columns, rowCount, bytes, sha256: hash.digest('hex')};
}

export function compareVerifiedLargeResult(expected: LargeResultOracle, actual?: DeliveredResultBytes): LargeResultComparison {
  if (!actual) return {status: 'unavailable', reason: 'no-delivered-result'};
  return {status: expected.bytes === actual.bytes && expected.sha256 === actual.sha256 ? 'matches' : 'differs',
    expected, actual: {bytes: actual.bytes, sha256: actual.sha256}};
}

export async function compareLargeResultFile(oracle: LargeResultOracle, delivered?: Readonly<{
  path: string; sha256: string;
}>): Promise<LargeResultComparison> {
  if (!delivered) return compareVerifiedLargeResult(oracle);
  let file;
  try {
    file = await open(delivered.path, 'r');
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === 'ENOENT')
      return {status: 'unavailable', reason: 'unverified-delivery'};
    throw error;
  }
  try {
    const stat = await file.stat();
    if (!stat.isFile()) return {status: 'unavailable', reason: 'unverified-delivery'};
    const hash = createHash('sha256');
    let bytes = 0;
    for await (const block of file.createReadStream({autoClose: false, end: stat.size})) {
      const chunk = block as Buffer;
      hash.update(chunk);
      bytes += chunk.length;
    }
    const sha256 = hash.digest('hex');
    if (bytes !== stat.size || sha256 !== delivered.sha256)
      return {status: 'unavailable', reason: 'unverified-delivery'};
    return compareVerifiedLargeResult(oracle, {bytes, sha256});
  } finally {
    await file.close();
  }
}

function decimalIdentity(raw: string) {
  const parts = /^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$/.exec(raw);
  assert(parts);
  const fraction = parts[2] ?? '';
  const coefficient = (parts[1] + fraction).replace(/^0+/, '');
  if (coefficient === '') return '0';
  const digits = coefficient.replace(/0+$/, '');
  const exponent = Number(parts[3] ?? '0') - fraction.length + coefficient.length - digits.length;
  return Number.isSafeInteger(exponent) ? `${digits}e${exponent}` : undefined;
}

function readDeliveredRow(line: string) {
  const row: unknown = JSON.parse(line, (_, value: unknown) => {
    if (typeof value === 'number' && !Number.isFinite(value))
      throw new SyntaxError('Result number outside finite JSON representation');
    return value;
  });
  if (row === null || typeof row !== 'object' || Array.isArray(row))
    throw new SyntaxError('Result row must be an object');

  // JSON.parse validates syntax, but it discards duplicate members and its
  // object enumeration does not retain the wire order of integer-like names.
  const objects: Set<string>[] = [];
  let columns: Set<string> | undefined;
  let previous: Token | undefined;
  let numberValuesPreserved = true;
  for (const token of tokenizer(line, {ecmaVersion: 'latest'})) {
    if (token.type === tokTypes.braceL) {
      const keys = new Set<string>();
      objects.push(keys);
      columns ??= keys;
    } else if (token.type === tokTypes.braceR) {
      objects.pop();
    } else if (token.type === tokTypes.colon) {
      const keys = objects.at(-1);
      if (!keys || previous?.type !== tokTypes.string)
        throw new SyntaxError('Invalid JSON Result member');
      const name: unknown = JSON.parse(line.slice(previous.start, previous.end));
      if (typeof name !== 'string' || keys.has(name))
        throw new SyntaxError('Invalid or duplicate JSON Result member');
      keys.add(name);
    } else if (token.type === tokTypes.num) {
      // The tokenizer separates the sign. Compare the delivered magnitude
      // with the parsed value before a rounded number can match the oracle.
      const raw = line.slice(token.start, token.end);
      const parsed = String(Number(raw));
      if (raw !== parsed && decimalIdentity(raw) !== decimalIdentity(parsed)) numberValuesPreserved = false;
    }
    previous = token;
  }
  if (!columns) throw new SyntaxError('Result row has no object envelope');
  return {row: row as Row, columns: [...columns], numberValuesPreserved};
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
  let deliveredRows: ReturnType<typeof readDeliveredRow>[];
  try {
    if (!Buffer.from(decoded).equals(body) || (decoded !== '' && !decoded.endsWith('\n')))
      return {status: 'unavailable', reason: 'invalid-jsonl'};
    deliveredRows = decoded === '' ? [] : decoded.slice(0, -1).split('\n').map(readDeliveredRow);
  } catch (error) {
    if (error instanceof SyntaxError) return {status: 'unavailable', reason: 'invalid-jsonl'};
    throw error;
  }
  const rows = deliveredRows.map(({row}) => row);
  const matchesColumnOrder = deliveredRows.every(({columns}) => isDeepStrictEqual(columns, oracle.columnOrder));
  const sameNames = rows.every(row => Object.keys(row).length === oracle.columnOrder.length &&
    oracle.columnOrder.every(column => Object.hasOwn(row, column)));
  const values = (records: readonly Row[]) => {
    const lines = records.map(row => JSON.stringify(oracle.columnOrder.map(column => row[column])));
    return oracle.rowOrder === 'multiset' ? lines.sort() : lines;
  };
  const matchesRows = sameNames && deliveredRows.every(row => row.numberValuesPreserved) &&
    isDeepStrictEqual(values(rows), values(oracle.rows));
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
