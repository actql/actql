import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import fixtureFiles from './fixtures/ordinary-parity-cases.json' with {type: 'json'};

type Scalar = string | number | boolean | null;
type Fixture = Readonly<{id: string; format: 'aql-text'; text: string;
  expected: {status: 'succeeded'; resultName: string; rows: readonly Record<string, Scalar>[];
    columns?: readonly unknown[]}}>;
type CorpusCase = Readonly<{id: string; originalId: number; group: string;
  input: {format: 'aql-text'; text: string; sha256: string};
  oracle: {kind: string; rowOrder?: string; schemaStatus?: string; rows?: Fixture['expected']['rows'];
    resultName?: string; columns?: readonly unknown[]}}>;
type OriginalCorpusCase = Readonly<{id: string; originalId: number; corpusSha256: string; sqlSha256: string}>;
export type OrdinaryParityCase = Readonly<{bytes: Buffer; value: Fixture; digest: string; original?: OriginalCorpusCase}>;

const fixtureDirectory = new URL('./fixtures/', import.meta.url);
const corpusCaseId = /^compat-\d{2}$/u;
const sha256 = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');

async function readFixtureBytes(name: string) {
  const bytes = await readFile(new URL(name, fixtureDirectory));
  assert(bytes.length <= 4 * 1024 ** 2, 'Release input exceeds bounded JSON');
  return bytes;
}

export async function readOrdinaryParityCorpus() {
  const bytes = await readFixtureBytes('ordinary-parity-compatibility-corpus.json');
  const {cases} = JSON.parse(bytes.toString('utf8')) as {cases: readonly CorpusCase[]};
  return {cases, digest: sha256(bytes)};
}

export function originalParityCase(id: string, corpus: Awaited<ReturnType<typeof readOrdinaryParityCorpus>>): OrdinaryParityCase {
  const matches = corpus.cases.filter(item => item.id === id);
  const item = matches[0];
  assert(matches.length === 1 && item, 'Unknown original parity case');
  assert(item.group === 'retained' && item.oracle.kind === 'reported_rows' && item.oracle.rowOrder === 'sequence' &&
    item.oracle.schemaStatus === 'independent_contract' && item.oracle.resultName && item.oracle.columns && item.oracle.rows,
  'Original parity case has no admitted ordered row and schema oracle');
  assert.equal(item.input.format, 'aql-text');
  assert.equal(sha256(Buffer.from(item.input.text)), item.input.sha256, 'Original corpus SQL bytes changed');
  const value: Fixture = {id, format: item.input.format, text: item.input.text,
    expected: {status: 'succeeded', resultName: item.oracle.resultName, columns: item.oracle.columns, rows: item.oracle.rows}};
  const bytes = Buffer.from(JSON.stringify(value) + '\n');
  return {bytes, value, digest: sha256(bytes),
    original: {id, originalId: item.originalId, corpusSha256: corpus.digest, sqlSha256: item.input.sha256}};
}

export async function readOrdinaryParityCases(supplementalCase?: string): Promise<readonly OrdinaryParityCase[]> {
  if (supplementalCase !== undefined) assert.match(supplementalCase, corpusCaseId);
  const entries = supplementalCase === undefined ? fixtureFiles : [supplementalCase];
  assert(entries.length > 0, 'Missing required ordinary parity cases');
  const corpus = entries.some(id => corpusCaseId.test(id)) ? await readOrdinaryParityCorpus() : undefined;
  const cases = await Promise.all(entries.map(async file => {
    if (corpusCaseId.test(file)) {
      assert(corpus);
      return originalParityCase(file, corpus);
    }
    assert.match(file, /^ordinary-parity-[a-z0-9-]+[.]json$/u, 'Invalid ordinary parity fixture name');
    const bytes = await readFixtureBytes(file);
    const value = JSON.parse(bytes.toString('utf8')) as Fixture;
    assert.match(value.id, /^[a-z][a-z0-9-]+$/u, 'Invalid ordinary parity case ID');
    return {bytes, value, digest: sha256(bytes)};
  }));
  assert.equal(new Set(cases.map(item => item.value.id)).size, cases.length, 'Repeated ordinary parity case');
  return cases;
}
