import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createRequire} from 'node:module';
import {mkdir, readFile, readdir, realpath, writeFile} from 'node:fs/promises';
import {isAbsolute, join, resolve, sep} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import {isDeepStrictEqual} from 'node:util';
import localSqliteFormat from '../local-sqlite-format.json' with {type: 'json'};
import {admitInstalledNativeArtifact} from '../native-cli-artifact-reader.mjs';
import {readPackedLocalRuntime} from '../packed-fixture-support.mjs';
import {runNativeInstallCommand} from '../release-install-child.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';
import {nativeCapacityRunRecords} from './native-capacity-failed-run.mjs';
import type {RunReference, RunState, SubmissionReference} from '../../packages/sdk/index.mjs';

const columns = Array.from({length: 263}, (_, i) => 'f' + i);
const shapes = { '8mb': 32_000, '12mb': 46_000 } as const;
type Shape = keyof typeof shapes;
type Entry = 'cli' | 'sdk';
const seconds45 = 45_000;

type Observation = {runId: string; status: string; stop: string; error?: RunState['terminal_error']};
type ReaderReceipt = {pid: number; state: Observation; rows: number};
type Original = ReaderReceipt & {submission: SubmissionReference; ref: RunReference};

function shape(value: string | undefined): Shape {
  assert(value === '8mb' || value === '12mb');
  return value;
}

// Exact SQL from the external acceptance, including its one projected row.
function originalSql(size: Shape) {
  return `WITH x AS (SELECT '${'x'.repeat(shapes[size])}' AS t) SELECT ${columns.map(name => 't AS ' + name).join(',')} FROM x`;
}

function verifyRow(size: Shape, rows: readonly unknown[]) {
  assert.equal(rows.length, 1);
  const [row] = rows;
  assert(row !== null && typeof row === 'object' && !Array.isArray(row));
  assert.equal(Object.keys(row).length, columns.length);
  const value = 'x'.repeat(shapes[size]);
  for (const column of columns) assert((row as Record<string, unknown>)[column] === value, `Wrong value in ${column}`);
}

function observe(size: Shape, state: RunState): Observation {
  const {run_id: runId, status, control, terminal_error: error} = state;
  assert.match(runId, /^sha256:[a-f0-9]{64}$/u);
  assert.equal(control?.physical_stop, 'confirmed');
  assert.equal(status, size === '8mb' ? 'succeeded' : 'failed');
  if (size === '12mb') {
    assert.equal(state.result_available, false);
    assert.equal(state.result_availability?.main?.reason, 'not_published');
    assert.equal(error?.code, 'ACTQL_E_EXECUTION_LIMIT');
    assert.match(error.message, /^Publication capacity exceeded: (?:retained_bytes|execution_bytes) limit \(requested \d+ additional bytes, \d+ bytes available, limit \d+ bytes\)$/u);
  } else {
    assert.equal(error, undefined);
  }
  return {runId, status, stop: 'confirmed', ...(error === undefined ? {} : {error})};
}

function originalCounts(databasePath: string, size: Shape) {
  const db = new DatabaseSync(databasePath, {readOnly: true});
  try {
    const total = (namespace: string) => db.prepare(
      'SELECT COUNT(*) AS count FROM actql_records WHERE namespace = ?').get(namespace)?.count;
    assert.equal(total('client_runs'), 1);
    assert.equal(total('client_submitted_intents'), 1);
    const published = size === '8mb' ? 1 : 0;
    assert.equal(total('public_index'), published);
    assert.equal(total('publication_result_staging'), 0);
    const reserved = db.prepare("SELECT COUNT(*) AS count FROM actql_capacity WHERE namespace = 'publication_payload'").get()?.count;
    assert.equal(reserved, published);
  } finally {db.close();}
}

function assertColdRunRecords(before: ReturnType<typeof nativeCapacityRunRecords>,
  after: ReturnType<typeof nativeCapacityRunRecords>, runId: string, availabilityWindow?: readonly [number, number]) {
  if (isDeepStrictEqual(after, before)) return;
  // The first authorized SDK status can record fresh availability of the already published CLI Result.
  assert(availabilityWindow, 'Cold lookup, status and Result must preserve original execution and publication records');
  const index = before.findIndex(row => row.namespace === 'client_submitted_intents' && row.record_key === runId);
  const original = before[index], observed = after[index];
  assert(original && observed);
  assert.deepEqual(after.map((row, i) => i === index ? original : row), before);
  const {body: originalBody, ...originalRow} = original;
  const {body: observedBody, ...observedRow} = observed;
  assert.deepEqual(observedRow, {...originalRow, revision: Number(originalRow.revision) + 1});
  const originalIntent = JSON.parse(Buffer.from(String(originalBody), 'hex').toString('utf8'));
  const observedIntent = JSON.parse(Buffer.from(String(observedBody), 'hex').toString('utf8'));
  const originalRun = JSON.parse(originalIntent.run_state_original);
  const observedRun = JSON.parse(observedIntent.run_state_original);
  const originalState = JSON.parse(originalRun.state) as RunState;
  const observedState = JSON.parse(observedRun.state) as RunState;
  assert.equal(originalState.run_id, runId);
  assert.equal(originalState.status, 'succeeded');
  assert.equal(originalState.control?.physical_stop, 'confirmed');
  assert.equal(originalState.result_available, false);
  assert.deepEqual(originalState.result_availability, {main: {state: 'unknown', reason: 'verification_pending',
    observed_at: originalState.result_availability.main?.observed_at}});
  assert.deepEqual(originalState.next_action, {kind: 'refresh_availability', results: ['main']});
  const observedAt = Date.parse(observedState.updated_at);
  assert(observedAt >= Date.parse(originalState.updated_at));
  assert(observedAt >= availabilityWindow[0] && observedAt <= availabilityWindow[1]);
  const availability = {state: 'available', reason: 'confirmed_present'};
  const nextAction = {kind: 'read_result', results: ['main']};
  assert.deepEqual(observedState, {...originalState, revision: originalState.revision + 1,
    updated_at: observedState.updated_at, result_available: true, next_action: nextAction,
    result_availability: {main: {...availability, observed_at: observedState.updated_at}}});
  assert.equal(originalIntent.run_state_revision, originalState.revision);
  assert.deepEqual({...observedIntent, run_state_original: {...observedRun, state: observedState},
    run_state_key: JSON.parse(observedIntent.run_state_key)},
  {...originalIntent, run_state_original: {...originalRun, state: observedState},
    run_state_revision: observedState.revision, run_state_key: {...JSON.parse(originalIntent.run_state_key),
      result_available: true, next_action: nextAction, result_availability: {main: availability}}});
}

function offerReceipt(path: string, receipt: ReaderReceipt | Original) {
  return writeFile(path, JSON.stringify(receipt) + '\n', {flag: 'wx', mode: 0o600});
}

async function sdkProcess(consumer: string, directory: string, size: Shape, phase: string) {
  const require = createRequire(join(consumer, 'package.json'));
  const entry = await realpath(require.resolve('@actql/node'));
  assert(entry.startsWith(join(consumer, 'node_modules', '@actql', 'node') + sep), 'Expected the installed SDK');
  const {connect}: typeof import('../../packages/node/index.mjs') = await import(pathToFileURL(entry).href);
  let starts = 0;
  const client = await connect({mode: 'local', installation: {directory: join(directory, 'host'),
    authorization: {observe(event) {if (event === 'physical_start_reserved') starts++;}}}});
  let receipt: ReaderReceipt | Original;
  try {
    const first = phase === 'first';
    assert(first || phase === 'cold');
    const saved = first ? undefined : JSON.parse(await readFile(join(directory, 'original.json'), 'utf8')) as Original;
    const submission = saved?.submission ?? client.newSubmission({nonce: size});
    const started = first ? await client.startSource(await readFile(join(directory, 'wide.sql'), 'utf8'),
      {format: 'sql', submissionRef: submission}) : undefined;
    const lookup = await client.lookupSubmission(submission);
    assert.equal(lookup.kind, 'ready');
    const ref = lookup.admission.ref;
    assert.deepEqual(lookup.submissionRef, submission);
    assert.deepEqual(ref, started?.ref ?? saved?.ref);
    const run = started ?? await client.attach(ref);
    assert.deepEqual(run.ref, ref);
    const state = observe(size, first ? await run.wait({signal: AbortSignal.timeout(seconds45)}) : await run.status());
    if (saved) assert.deepEqual(state, saved.state);
    if (size === '8mb') verifyRow(size, await run.result('main').all());
    assert.equal(starts, first ? 1 : 0);
    receipt = {pid: process.pid, state, rows: size === '8mb' ? 1 : 0, submission, ref};
  } finally {await client.close();}
  await offerReceipt(join(directory, phase === 'first' ? 'original.json' : 'sdk-cold.json'), receipt);
}

export async function acceptInstalledWideResult(consumer: string, platform: string, sourceSha: string, output: string) {
  assert([consumer, platform, output].every(isAbsolute) && /^[a-f0-9]{40}$/u.test(sourceSha),
    'Use the exact source SHA and absolute installed consumer, Native platform and new output paths');
  consumer = await realpath(consumer);
  platform = await realpath(platform);
  const native = await admitInstalledNativeArtifact(platform, sourceSha);
  const {artifact} = await readPackedLocalRuntime(consumer);
  assert.equal(artifact.sourceSha, sourceSha);
  assert(native.localRuntime);
  assert.equal(artifact.localRuntime?.sha256, native.localRuntime.sha256);
  const executable = join(platform, 'bin', 'actql-native-client');
  const runtime = await nativeLocalAdoptionRuntimeForTest(platform);
  assert(runtime);
  await mkdir(output, {mode: 0o700});
  const root = await realpath(output);
  const runCase = async (first: Entry, size: Shape) => {
    const directory = join(root, first + '-' + size), host = join(directory, 'host');
    const home = join(directory, 'home');
    await mkdir(directory, {mode: 0o700});
    await mkdir(home, {mode: 0o700});
    const env: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
    delete env.NODE_PATH;
    const cli = (args: string[], expectedCode = 0) => runNativeInstallCommand(executable,
      ['--mode', 'local', '--state-dir', host, ...args], {cwd: directory, env, expectedCode, timeoutMs: seconds45});
    const sdk = (phase: 'first' | 'cold') => runNativeInstallCommand(process.execPath,
      [fileURLToPath(import.meta.url), '--sdk', consumer, directory, size, phase], {cwd: directory, env});
    const sql = originalSql(size);
    const sqlBytes = Buffer.byteLength(sql);
    assert.equal(sqlBytes, size === '8mb' ? 34560 : 48560);
    await writeFile(join(directory, 'wide.sql'), sql, {flag: 'wx'});
    await cli(['adopt', '--json']);
    const database = join(host, localSqliteFormat.storeLocation.stateDirectory, localSqliteFormat.storeLocation.journalDatabaseFile);
    const readCli = async (state: Observation) => {
      if (size === '8mb') {
        await cli(['result', state.runId, '--result', 'main', '--format', 'jsonl', '--output', 'native-main.jsonl']);
        verifyRow(size, [JSON.parse(await readFile(join(directory, 'native-main.jsonl'), 'utf8'))]);
      }
    };
    const lookupCli = async (submission: SubmissionReference) => {
      const reply = await cli(['lookup-submission', '--submission-ref-file', 'submission.json']);
      const lookup = JSON.parse(reply.stdout);
      assert.equal(lookup.phase, 'ready');
      assert.deepEqual(lookup.submissionRef, submission);
      return lookup.ref as RunReference;
    };
    let original: Original;
    if (first === 'cli') {
      const issued = await cli(['new-submission', '--request-id', size]);
      const submission = JSON.parse(issued.stdout) as SubmissionReference;
      await writeFile(join(directory, 'submission.json'), issued.stdout, {flag: 'wx', mode: 0o600});
      const started = await cli(['run', '--program-file', 'wide.sql', '--format', 'sql', '--json',
        '--submission-ref-file', 'submission.json', '--request-id', size, '--operation-attempt-id', size],
      size === '8mb' ? 0 : 1);
      assert(started.pid);
      const state = observe(size, JSON.parse(started.stdout));
      const ref = await lookupCli(submission);
      await readCli(state);
      original = {pid: started.pid, state, rows: size === '8mb' ? 1 : 0, ref, submission};
      await offerReceipt(join(directory, 'original.json'), original);
    } else {
      const started = await sdk('first');
      original = JSON.parse(await readFile(join(directory, 'original.json'), 'utf8')) as Original;
      assert.equal(original.pid, started.pid);
      await writeFile(join(directory, 'submission.json'), JSON.stringify(original.submission), {flag: 'wx', mode: 0o600});
    }
    originalCounts(database, size);
    const before = nativeCapacityRunRecords(database);
    const coldStartedAt = Date.now();
    let cold: ReaderReceipt;
    if (first === 'cli') {
      const read = await sdk('cold');
      const observed = JSON.parse(await readFile(join(directory, 'sdk-cold.json'), 'utf8')) as Original;
      assert.equal(observed.pid, read.pid);
      assert.deepEqual(observed.ref, original.ref);
      cold = observed;
    } else {
      assert.deepEqual(await lookupCli(original.submission), original.ref);
      const saved = await cli(['status', original.state.runId, '--json']);
      assert(saved.pid);
      const state = observe(size, JSON.parse(saved.stdout));
      await readCli(state);
      cold = {pid: saved.pid, state, rows: size === '8mb' ? 1 : 0};
    }
    assert.notEqual(cold.pid, original.pid);
    assert.deepEqual(cold.state, original.state);
    assert.equal(cold.rows, original.rows);
    assertColdRunRecords(before, nativeCapacityRunRecords(database), original.state.runId,
      first === 'cli' && size === '8mb' ? [coldStartedAt, Date.now()] : undefined);
    originalCounts(database, size);
    assert.deepEqual((await readdir(join(host, 'results'))).filter(name => name.startsWith('payload-')).length,
      size === '8mb' ? 1 : 0);
    return {first, cold: first === 'cli' ? 'sdk' : 'cli', size, sqlBytes,
      sqlSha256: createHash('sha256').update(sql).digest('hex'), columns: columns.length,
      rows: cold.rows, originalPid: original.pid, coldPid: cold.pid, ref: original.ref,
      state: cold.state, publicIndex: size === '8mb' ? 1 : 0, coldAddedStarts: 0};
  };
  const results = [], failures: Error[] = [];
  for (const size of ['8mb', '12mb'] as const) {
    for (const first of ['cli', 'sdk'] as const) {
      try { results.push(await runCase(first, size)); }
      catch (cause) { failures.push(new Error(`${first} ${size}`, {cause})); }
    }
  }
  await writeFile(join(root, 'acceptance.json'), JSON.stringify({sourceSha,
    nativeSha256: native.binarySha256, localRuntimeSha256: native.localRuntime.sha256,
    results, failed: failures.map(error => error.message)}, null, 2) + '\n', {flag: 'wx', mode: 0o600});
  if (failures.length !== 0) throw new AggregateError(failures, 'Installed wide result capacity acceptance');
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [mode, consumer, directory, size, phase, ...extra] = process.argv.slice(2);
  assert(mode === '--sdk' && consumer && directory && phase && extra.length === 0);
  await sdkProcess(consumer, directory, shape(size), phase);
}
