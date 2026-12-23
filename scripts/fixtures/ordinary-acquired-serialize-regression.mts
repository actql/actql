// An ordinary installed client executes and cold-reads each original Run.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFile} from 'node:child_process';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {connect} from '@actql/node';
import {withPackedAdoptedQueryHost} from './packed-adopted-source-free.mjs';

export const serializationCases = ['single', 'join', 'duckdb', 'source-free', 'denied'] as const;
type Variant = typeof serializationCases[number];
type Client = Awaited<ReturnType<typeof connect>>;
type RunRef = Parameters<Client['attach']>[0];

const accounts = [{Id: '001MockUntouched', Name: 'Untouched control'},
  {Id: '001Serialize', Name: 'Original name'}];
const joinRows = [{left_path: 'left.txt', left_bytes: 3, right_path: 'right.txt', right_bytes: 7}];
const joinInput = 'SELECT a.path AS left_path, a.size_bytes AS left_bytes, ' +
  'b.path AS right_path, b.size_bytes AS right_bytes ' +
  'FROM left_source AS a JOIN right_source AS b ON a.media_type = b.media_type';
const single = {
  text: 'FROM accounts |> SELECT Id, Name', order: 'Id', name: 'accounts.jsonl',
  bytes: '{"Id":"001MockUntouched","Name":"Untouched control"}\n{"Id":"001Serialize","Name":"Original name"}\n',
  rows: accounts, sources: 1, originals: ['query-source.json'], format: 'aql-text',
} as const;
const cases = {
  single,
  denied: single,
  join: {
    text: joinInput, order: 'left_path, left_bytes, right_path, right_bytes', name: 'join.jsonl',
    bytes: '{"left_path":"left.txt","left_bytes":3,"right_path":"right.txt","right_bytes":7}\n',
    rows: joinRows, sources: 2, originals: ['query-source.json'], format: 'sql',
  },
  duckdb: {
    text: 'FROM records |> SELECT id |> ASSERT UNIQUE BY (id)', order: 'id', name: 'duckdb.jsonl',
    bytes: '{"id":1}\n{"id":2}\n', rows: [{id: 1}, {id: 2}], sources: 1,
    originals: ['records.duckdb'], format: 'aql-text',
  },
  'source-free': {
    text: 'SELECT 1 AS id', order: 'id', name: 'control.jsonl', bytes: '{"id":1}\n',
    rows: [{id: 1}], sources: 0, originals: [], format: 'aql-text',
  },
} as const;
type Fixture = typeof cases[Variant];

function readEvidence(directory: string, ref?: RunRef) {
  const journal = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const query = journal.prepare('SELECT record_key, revision, body FROM actql_records WHERE namespace = ?');
    const records = (namespace: string) => query.all(namespace).map(row => {
      assert(row.body instanceof Uint8Array);
      return {recordKey: row.record_key, revision: row.revision,
        value: JSON.parse(Buffer.from(row.body).toString('utf8'))};
    });
    return {
      content: records('captured_content'),
      runs: records('client_runs'),
      receipts: records('publication_contract')
        .filter(row => row.value.version === 'actql-run-receipt/0.1' &&
          (ref === undefined || row.value.result_manifest.run_definition_cid === ref.runDefinitionCid)),
    };
  } finally {journal.close();}
}

async function readOriginal(client: Client, directory: string, ref: RunRef, fixture: Fixture) {
  const run = await client.attach(ref);
  assert.deepEqual(run.ref, ref);
  const status = await run.status();
  assert.equal(status.status, 'succeeded');
  if (fixture.sources > 0) assert.equal(status.control?.physical_stop, 'confirmed');
  const [row, extra] = await run.result('main').all();
  assert.equal(extra, undefined);
  assert.equal(row.name, fixture.name);
  assert.equal(row.media_type, 'application/x-ndjson');
  assert.equal(row.row_count, fixture.rows.length);
  const expected = Buffer.from(fixture.bytes);
  assert.equal(row.size_bytes, expected.byteLength);
  const content = row.content;
  assert(content && typeof content === 'object' && Object.hasOwn(content, 'content_ref_cid'));
  assert.equal(Reflect.get(content, '$actql_ref'), 'content');
  const contentRef = Reflect.get(content, 'content_ref_cid');
  const metadata = Reflect.get(content, 'metadata');
  assert.equal(metadata.content_cid, 'sha256:' + createHash('sha256').update(expected).digest('hex'));
  assert.equal(metadata.size_bytes, expected.byteLength);
  assert.equal(metadata.truncated, false);

  const {content: saved, receipts} = readEvidence(directory, ref);
  const stored = saved.find(record => JSON.parse(record.value[2]).content_ref_cid === contentRef);
  assert(stored && typeof stored.recordKey === 'string');
  assert.equal(stored.revision, 1);
  const [, holding, wire, phase] = stored.value;
  assert.equal(holding, stored.recordKey);
  assert.equal(phase, 'sealed');
  assert.deepEqual(JSON.parse(wire), content);
  assert.deepEqual(await readFile(join(directory, 'results', 'captured-content-' + holding.slice(7))), expected);

  assert.equal(receipts.length, 1);
  const receipt = receipts[0].value;
  assert.equal(receipt.source_evidence.length, fixture.sources);
  const sourceEvidenceCids = receipt.source_evidence.map((source: {source_evidence_cid: string}) => source.source_evidence_cid);
  assert.deepEqual(receipt.observation_set.source_evidence_cids, sourceEvidenceCids);
  assert.equal(new Set(sourceEvidenceCids).size, fixture.sources);
  assert.equal(new Set(receipt.source_evidence.map((source: {source_ref: string}) => source.source_ref)).size,
    fixture.sources);
  return {pid: process.pid, ref, contentRef, sourceEvidenceCids};
}

function serialization(fixture: Fixture) {
  return fixture.text + (fixture === cases.join ? ' |> ASSERT UNIQUE BY (left_path, right_path)' : '') +
    ` |> SERIALIZE FORMAT JSONL ORDER BY ${fixture.order} OPTIONS (name = '${fixture.name}', max_rows = 2, max_bytes = 512) |> RESULT main`;
}

async function runCase(variant: Variant, mode: 'local' | 'remote', directory: string, phase?: string) {
  const fixture = cases[variant];
  const realization = variant === 'duckdb' ? 'duckdb-acquired' :
    variant === 'source-free' ? 'source-free-values' : 'https-source-query';
  const withClient = <T,>(use: (client: Client) => Promise<T>) =>
    withPackedAdoptedQueryHost(mode, directory, realization, () => {}, async options => {
      const client = await connect(options);
      try {return await use(client);}
      finally {await client.close();}
    });
  const handoff = join(directory, 'original-run.json');
  if (phase === '--restore') {
    const original = JSON.parse(await readFile(handoff, 'utf8'));
    const cold = await withClient(client => readOriginal(client, directory, original.ref, fixture));
    assert.notEqual(cold.pid, original.pid);
    assert.deepEqual(cold, {...original, pid: cold.pid});
    console.log(JSON.stringify({coldPid: cold.pid}));
    return;
  }
  if (variant === 'denied') {
    await withClient(async client => {
      const submissionRef = client.newSubmission();
      let refusal: unknown;
      await assert.rejects(client.startSource(serialization(fixture), {format: fixture.format, submissionRef}),
        (error: unknown) => {
          assert(error instanceof Error);
          assert.equal(Reflect.get(error, 'code'), 'SubmissionPreparationFailed');
          const outcome = Reflect.get(error, 'outcome');
          assert.equal(outcome?.kind, 'preparation_failed');
          assert.deepEqual(outcome.submissionRef, submissionRef);
          assert.equal(outcome.problem.code, 'ACTQL_E_ACCOUNT_DENIED');
          refusal = outcome;
          return true;
        });
      assert.deepEqual(await client.lookupSubmission(submissionRef), refusal);
    });
    const refused = readEvidence(directory);
    assert.deepEqual(refused.runs, []);
    assert.deepEqual(refused.content, []);
    assert.deepEqual(refused.receipts, []);
    return;
  }

  const original = await withClient(async client => {
    if (variant === 'single') {
      const source = join(directory, single.originals[0]);
      await rename(source, source + '.held');
      try {
        for (const text of ['SELECT 1 AS n', 'SELECT Id, Name FROM accounts']) {
          const plan = await client.plan(text, {format: 'sql'});
          assert.equal(plan.version, 'actql-plan-view/0.1');
          assert.match(plan.compiled_plan_cid, /^sha256:[0-9a-f]{64}$/u);
        }
      } finally {await rename(source + '.held', source);}
      const afterPlan = readEvidence(directory);
      assert.deepEqual(afterPlan.runs, []);
      assert.deepEqual(afterPlan.receipts, []);
    }
    if (variant === 'join') {
      const control = await client.startSource(joinInput + ' |> RESULT main', {format: 'sql'});
      assert.equal((await control.wait()).status, 'succeeded');
      assert.deepEqual(await control.result('main').all(), joinRows);
      const receipt = readEvidence(directory, control.ref).receipts;
      assert.equal(receipt.length, 1);
      assert.equal(receipt[0].value.source_evidence.length, 2);
    }
    const run = await client.startSource(serialization(fixture), {format: fixture.format,
      requestId: 'ordinary-acquired-serialize-' + variant});
    assert.equal((await run.wait()).status, 'succeeded');
    return readOriginal(client, directory, run.ref, fixture);
  });
  await writeFile(handoff, JSON.stringify(original), {flag: 'wx'});
  for (const name of fixture.originals) await rename(join(directory, name), join(directory, name + '.held'));
  const {stdout} = await promisify(execFile)(process.execPath,
    [fileURLToPath(import.meta.url), variant, mode, directory, '--restore'], {timeout: 25_000});
  console.log(JSON.stringify({variant, mode, ...original, ...JSON.parse(stdout)}));
}

const [requestedCase, mode, directory, phase] = process.argv.slice(2);
const variant = serializationCases.find(name => name === requestedCase);
assert(variant && (mode === 'local' || mode === 'remote') && directory);
assert(phase === undefined || phase === '--restore');
await runCase(variant, mode, directory, phase);
