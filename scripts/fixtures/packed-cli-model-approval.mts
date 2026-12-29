import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {appendFile, readFile, rename, stat, unlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync, type SQLOutputValue} from 'node:sqlite';
import {isDeepStrictEqual, promisify} from 'node:util';
import {readCommittedEffectReceipts} from './committed-effect-approval.fixture.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';
import {compositionProgram} from './composed-infer-effect-input.mjs';
import {canonicalJson} from './configuration-wire.mjs';
import layout from '../local-sqlite-format.json' with {type: 'json'};

const execute = promisify(execFile);
const cids = /^sha256:[a-f0-9]{64}$/u;
export type PackedCliAdoption = {
  directory: string;
  configurationDirectory: string;
  accountConfigurationCid: string;
  adoptionCid: string;
};
type Checkpoint = {kind: string; checkpoint_id: string; checkpoint_cid: string};
type State = {run_id: string; status: string; result_available: boolean; checkpoint?: Checkpoint;
  revision: number; updated_at: string;
  result_availability: Record<string, {observed_at: string; state: string; reason: string}>;
  control?: {physical_stop: string}};
type SqliteRow = Record<string, SQLOutputValue>;
type SqliteTable = {name: string; sql: SQLOutputValue; rows: SqliteRow[]};

function changedEntries<T>(before: ReadonlyMap<string, T>, after: ReadonlyMap<string, T>) {
  return [...new Set([...before.keys(), ...after.keys()])].flatMap(key => {
    const oldValue = before.get(key), newValue = after.get(key);
    return isDeepStrictEqual(oldValue, newValue) ? [] : [{key, before: oldValue, after: newValue}];
  });
}

function sqliteDifference(before: SqliteTable[], after: SqliteTable[]) {
  const records = (tables: SqliteTable[]) => new Map(
    (tables.find(table => table.name === 'actql_records')?.rows ?? []).map(row =>
      [JSON.stringify([row.namespace, row.record_key]), row]));
  const tables = (snapshot: SqliteTable[]) => new Map(snapshot.map(table =>
    [table.name, table.name === 'actql_records' ? {...table, rows: []} : table]));
  return {records: changedEntries(records(before), records(after)),
    tables: changedEntries(tables(before), tables(after))};
}

function withoutObservationClock(state: State, startedAt: number, finishedAt: number) {
  const {updated_at: observedAt, result_availability: availability, ...run} = state;
  const timestamp = Date.parse(observedAt);
  assert.ok(timestamp >= startedAt && timestamp <= finishedAt, 'The observation occurred in this CLI process');
  const {classified: {observed_at: classifiedAt, ...classified},
    updates: {observed_at: updatesAt, ...updates}, ...other} = availability;
  assert.equal(classifiedAt, observedAt);
  assert.equal(updatesAt, observedAt);
  return {timestamp, facts: {...run, result_availability: {...other, classified, updates}}};
}

export type MixedInput = 'file' | 'http';

// Keep the original JOIN, Model, Effect and both Named Results. The Site
// contributes the left amounts, DuckDB contributes the scores. A third
// unpaired row on each side catches a missing JOIN.
export function mixedApprovalProgram(mapping: string, input: MixedInput) {
  const program = compositionProgram(mapping);
  const [left, right, ...tail] = program.stages;
  const file = input === 'file';
  const field = file ? 'notes' : 'Name';
  const choose = (factor: number) => ({if: [
    {eq: [{field}, {literal: 'record-1'}]}, {literal: factor},
    {if: [{eq: [{field}, {literal: 'record-2'}]}, {literal: 2 * factor}, {literal: 4 * factor}]},
  ]});
  const site = {...left, inputs: {remote: file
    ? {connector: 'drive', resource: 'files', view: 'records'}
    : {connector: 'crm-main', resource: 'Test_Record__c'}},
    steps: [{select: [field]}, {derive: {id: choose(1), amount: choose(10)}, as: 'captured'}]};
  return {...program, stages: [...(file ? [right, site] : [site, right]), ...tail]};
}

export async function observePackedCliModelApproval({root, adoption, environment, artifactDirectory, document,
  expectedModelInputs, expectedClassified, expectedUpdates, expectedWrites, requests, modelRequests, writes,
  initialOnly = false, mixed, siteOnlyQueries}: {
  root: string; adoption: PackedCliAdoption; environment: NodeJS.ProcessEnv; artifactDirectory: string; document: object;
  initialOnly?: boolean;
  siteOnlyQueries?: () => number;
  mixed?: {input: MixedInput; database: string; queries: () => number};
  expectedModelInputs: readonly number[]; expectedClassified: readonly object[];
  expectedUpdates: readonly object[]; expectedWrites: readonly object[];
  requests: () => number; modelRequests: () => number; writes: () => readonly object[];
}) {
  const {directory, configurationDirectory, adoptionCid, accountConfigurationCid} = adoption;
  const command = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(command);
  const runtime = await nativeLocalAdoptionRuntimeForTest(artifactDirectory);
  const {stateDirectory, journalDatabaseFile} = layout.storeLocation;
  const databasePath = join(directory, stateDirectory, journalDatabaseFile);
  const modelBefore = modelRequests(), requestsBefore = requests();
  const trace = process.env.ACTQL_TEST_CLI_APPROVAL_TRACE ?? join(root, 'cli-085-observations.jsonl');
  const originalDatabase = await stat(databasePath, {bigint: true});
  await appendFile(trace, JSON.stringify({phase: 'adopted-cli-location', adoptionCid, accountConfigurationCid,
    device: String(originalDatabase.dev), inode: String(originalDatabase.ino)}) + '\n');
  const prefix = siteOnlyQueries ? 'cli-site-model-approval' : mixed ? 'cli-085-' + mixed.input : 'cli-085';
  const sourceQueries = siteOnlyQueries ?? mixed?.queries ?? (() => 0);
  const reference = prefix + '-submission.json', program = prefix + '-program.json';
  const nonce = 'packed-cli-independent-model-approval';
  assert.match(adoptionCid, cids);
  assert.match(accountConfigurationCid, cids);
  assert.equal(writes().length, 0);

  function journal() {
    const db = new DatabaseSync(databasePath, {readOnly: true});
    try {
      const body = (namespace: string) => db.prepare(
        'SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = ? ORDER BY record_key')
        .all(namespace).map(row => JSON.parse(String(row.wire)));
      const runs = body('client_runs');
      assert(runs.length <= 1, 'One submission owns the whole turn');
      const [run] = runs;
      const definition = run && JSON.parse(run.run_definition);
      const checkpoints = [...body('client_run_checkpoint_archives'),
        ...(run?.checkpoint ? [JSON.parse(run.checkpoint)] : [])];
      const resolutions = checkpoints.flatMap(checkpoint => {
        if (!checkpoint.verified_wire) return [];
        const {resolution} = JSON.parse(checkpoint.verified_wire);
        assert.equal(resolution.run_definition_cid, definition.run_definition_cid);
        assert.equal(resolution.run_id, definition.run_id);
        assert.equal(resolution.decision, 'approved');
        assert.equal(resolution.resolution_cid, checkpoint.resolution_cid);
        assert.equal(resolution.proof.scheme, 'ed25519-v1');
        const signature = Buffer.from(resolution.proof.signature, 'base64');
        assert.equal(signature.length, 64);
        return [{checkpointCid: resolution.checkpoint_cid, resolutionCid: resolution.resolution_cid,
          keyId: resolution.proof.key_id, signatureSha256: createHash('sha256').update(signature).digest('hex')}];
      });
      const work = db.prepare(`
        SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records
        WHERE namespace IN ('client_run_execution_decisions', 'client_model_call_originals',
          'client_model_call_settlements', 'client_effect_ledger_entries', 'client_effect_row_receipt', 'public_index')
        ORDER BY namespace, record_key
      `).all();
      return {runCount: runs.length, definition, resolutions, work};
    } finally { db.close(); }
  }

  function sqliteSnapshot(): SqliteTable[] {
    const db = new DatabaseSync(databasePath, {readOnly: true});
    try {
      db.exec('BEGIN');
      const tables = db.prepare("SELECT name, sql FROM sqlite_schema WHERE type = 'table' ORDER BY name").all();
      return tables.map(({name, sql}) => {
        assert(typeof name === 'string');
        const table = '"' + name.replaceAll('"', '""') + '"';
        const columns = db.prepare('SELECT cid FROM pragma_table_info(?) ORDER BY cid').all(name);
        const order = columns.map((_, index) => index + 1).join(', ');
        const rows = db.prepare(`SELECT * FROM ${table} ORDER BY ${order}`);
        rows.setReadBigInts(true);
        return {name, sql, rows: rows.all()};
      });
    } finally { db.close(); }
  }

  // Withhold only physical data during cold delivery. The configuration
  // and signed holdings remain in place for every new process.
  async function coldDelivery(phase: string, args: string[]) {
    const held: string[] = [];
    try {
      if (mixed) {
        const files = [mixed.database];
        if (mixed.input === 'file') files.push(join(directory, 'rows.json'));
        for (const path of files) {
          await rename(path, path + '.held');
          held.push(path);
        }
      }
      return await cli(phase, args);
    } finally {
      for (const path of held) await rename(path + '.held', path);
    }
  }

  async function cli(phase: string, args: string[]) {
    const startedAt = Date.now();
    const child = execute(command!, ['--mode', 'local', '--config-root', configurationDirectory,
      '--config-file', 'config.json', '--input-root', root, ...args],
    {cwd: root, timeout: 30_000, env: {...environment, ACTQL_NATIVE_LOCAL_RUNTIME: runtime,
      ...(initialOnly && phase === 'model-waiting' &&
        process.env.ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS === 'effect-execution-failure'
        ? {ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'effect-execution-failure'} : {})}});
    const pid = child.child.pid;
    assert(pid);
    const response = await child.then(value => ({...value, code: 0}), (error: {
      code: number | string; signal: string | null; stdout: string; stderr: string;
    }) => {
      if (error.code !== 1 || error.signal !== null) throw error;
      return {code: error.code, stdout: error.stdout, stderr: error.stderr};
    });
    const finishedAt = Date.now();
    const identity = await stat(databasePath, {bigint: true});
    assert.equal(identity.dev, originalDatabase.dev);
    assert.equal(identity.ino, originalDatabase.ino);
    const saved = journal();
    const workCounts = Object.fromEntries([...new Set(saved.work.map(row => row.namespace))]
      .map(namespace => [String(namespace), saved.work.filter(row => row.namespace === namespace).length]));
    const traceStdout = phase === 'new-submission' ? undefined : response.stdout;
    await appendFile(trace, JSON.stringify({phase, input: mixed?.input, pid, startedAt, finishedAt, code: response.code, stdout: traceStdout,
      stderr: response.stderr, runCount: saved.runCount,
      runId: saved.definition?.run_id, runDefinitionCid: saved.definition?.run_definition_cid,
      resolutions: saved.resolutions, workCounts, modelRequests: modelRequests() - modelBefore,
      providerRequests: requests() - requestsBefore, writes: writes().length}) + '\n');
    return {...response, pid, startedAt, finishedAt};
  }
  const reveal = (reply: Awaited<ReturnType<typeof cli>>) => JSON.parse(reply.stdout) as State;
  async function observeColdBoundary(phase: string, runId: string, previousPid: number) {
    const saved = journal(), provider = requests(), models = modelRequests(), effectWrites = writes().length;
    const cold = await cli(phase, ['status', runId, '--json']);
    assert.equal(cold.code, 0);
    assert.notEqual(cold.pid, previousPid);
    assert.equal(reveal(cold).run_id, runId);
    assert.equal(requests(), provider);
    assert.equal(modelRequests(), models);
    assert.equal(writes().length, effectWrites);
    assert.deepEqual(journal(), saved);
    return reveal(cold);
  }
  const issued = await cli('new-submission', ['new-submission', '--request-id', nonce]);
  assert.equal(issued.code, 0, 'Original submission reference');
  await writeFile(join(root, reference), issued.stdout, {flag: 'wx'});
  await writeFile(join(root, program), JSON.stringify(document), {flag: 'wx'});
  const input = ['--program-file', program, '--format', 'aql-json'];
  const checked = await cli('check-program', ['check', ...input, '--json']);
  assert.equal(checked.code, 0, 'The adopted CLI Check must verify the original Program');
  const report = JSON.parse(checked.stdout).report;
  assert.equal(report.verdict, 'verified');
  assert.equal(report.runnable.verdict, 'yes');
  const submitted = await cli('model-waiting', ['run', ...input, '--stop-before', 'commit',
    '--submission-ref-file', reference, '--request-id', nonce, '--operation-attempt-id', nonce, '--json']);
  const waiting = submitted.stdout ? reveal(submitted) : undefined;
  const savedSubmissionRun = journal().definition?.run_id;
  if (savedSubmissionRun && (initialOnly || submitted.code !== 0 || waiting?.status !== 'waiting_checkpoint')) {
    await observeColdBoundary('cold-model-submission', savedSubmissionRun, submitted.pid);
  }
  assert.equal(submitted.code, 0, 'Original CLI Model submission');
  assert(waiting);
  assert.equal(waiting.status, 'waiting_checkpoint');
  const model = waiting.checkpoint;
  assert.equal(model?.kind, 'model_invocation');
  assert.match(model!.checkpoint_cid, cids);
  assert.equal(modelRequests(), modelBefore);
  const expectedQueries = siteOnlyQueries || mixed?.input === 'http' ? 1 : 0;
  assert.equal(sourceQueries(), expectedQueries);
  if (siteOnlyQueries) {
    const db = new DatabaseSync(databasePath, {readOnly: true});
    try {
      const keys = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'model_evidence_custody' " +
        'AND record_key GLOB ? ORDER BY record_key').all(model!.checkpoint_cid + '/source/*');
      assert.deepEqual(keys.map(row => row.record_key), [model!.checkpoint_cid + '/source/0']);
    } finally {db.close();}
  }
  assert.equal(requests() - requestsBefore, expectedQueries);
  assert.equal(writes().length, 0);
  if (initialOnly) return;
  const lookup = await cli('lookup-original', ['lookup-submission', '--submission-ref-file', reference]);
  assert.equal(lookup.code, 0);
  const original = JSON.parse(lookup.stdout);
  assert.equal(original.phase, 'ready');
  assert.equal(original.ref.runDefinitionCid, journal().definition.run_definition_cid);

  const approve = (phase: string, checkpoint: string) => cli(phase, ['approve', checkpoint, '--wait', '--json']);
  if (mixed || siteOnlyQueries) {
    // Restore the exact adoption before signing the original waiting checkpoint.
    const deniedRead = siteOnlyQueries ? 'target-read' : mixed?.input === 'file' ? 'read-drive-files' : undefined;
    const path = join(configurationDirectory, deniedRead ? 'account.json' : 'source-installation.json');
    const originalBytes = await readFile(path);
    const replacement = JSON.parse(originalBytes.toString());
    if (deniedRead) {
      const grant = replacement.entries.find((entry: {entry_id: string}) => entry.entry_id === deniedRead);
      assert.equal(grant.outcome, 'allow');
      grant.outcome = 'deny';
    } else {
      assert.equal(replacement.native.source.table, 'records');
      replacement.native.source.table = 'renamed';
    }
    const before = journal();
    try {
      // Match the installation writer. Only the chosen grant or table changes.
      await writeFile(path, deniedRead ? canonicalJson(replacement) : JSON.stringify(replacement));
      const denied = await approve(deniedRead ? deniedRead + '-revoked' : 'duckdb-replaced', model!.checkpoint_id);
      assert.equal(denied.code, 1);
      assert.match(denied.stderr, /LocalConfigurationChanged|AccountChangedInPlace|SourceChanged/u);
      assert.deepEqual(journal(), before);
      assert.equal(requests(), requestsBefore + expectedQueries);
      assert.equal(modelRequests(), modelBefore);
      assert.deepEqual(writes(), []);
    } finally {
      await writeFile(path, originalBytes);
    }
    const unchanged = await observeColdBoundary('original-waiting', waiting.run_id, submitted.pid);
    assert.equal(unchanged.status, waiting.status);
    assert.equal(unchanged.revision, waiting.revision);
    assert.deepEqual(unchanged.checkpoint, model);
  }
  const resumed = await approve('model-approve', model!.checkpoint_id);
  const held = resumed.stdout ? reveal(resumed) : undefined;
  if (resumed.code !== 0 || held?.checkpoint?.kind !== 'effect_set') {
    await observeColdBoundary('cold-model-boundary', waiting.run_id, resumed.pid);
  }
  assert.equal(resumed.code, 0, 'Model approval must reach the separate Effect checkpoint');
  assert(held);
  const effect = held.checkpoint;
  assert.equal(held.run_id, waiting.run_id);
  assert.equal(held.status, 'waiting_checkpoint');
  assert.equal(effect?.kind, 'effect_set');
  assert.match(effect!.checkpoint_cid, cids);
  assert.notEqual(effect!.checkpoint_cid, model!.checkpoint_cid);
  assert.equal(held.result_available, false);
  assert.equal(writes().length, 0);
  assert.equal(sourceQueries(), expectedQueries);
  const modelSignature = journal().resolutions.find(row => row.checkpointCid === model!.checkpoint_cid);
  assert(modelSignature);
  assert.equal(modelRequests() - modelBefore, expectedModelInputs.length);
  const scores = (await readFile(join(root, 'model-calls.jsonl'), 'utf8')).trim().split('\n')
    .filter(Boolean).slice(modelBefore).map(line => JSON.parse(line).score);
  assert.deepEqual(scores, expectedModelInputs);

  const applied = await approve('effect-approve', effect!.checkpoint_id);
  assert.equal(applied.code, 0, 'The separate Effect approval must finish the original Run');
  const state = reveal(applied);
  assert.equal(state.run_id, waiting.run_id);
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, true);
  for (const name of ['classified', 'updates']) {
    assert.equal(state.result_availability[name].state, 'available');
    assert.equal(state.result_availability[name].reason, 'confirmed_present');
  }
  assert.deepEqual(writes(), expectedWrites);
  assert.equal(writes().length, 1);
  assert.equal(modelRequests() - modelBefore, expectedModelInputs.length);
  const receipts = () => readCommittedEffectReceipts(directory, original.ref.runDefinitionCid);
  const receipt = receipts();
  assert.equal(receipt.length, 1);
  assert.equal(JSON.parse(Buffer.from(receipt[0].body as Uint8Array).toString()).typed_outcome.state, 'applied');
  const finished = journal();
  assert.deepEqual(finished.resolutions.find(row => row.checkpointCid === model!.checkpoint_cid), modelSignature);
  const effectSignature = finished.resolutions.find(row => row.checkpointCid === effect!.checkpoint_cid);
  assert(effectSignature && effectSignature.resolutionCid !== modelSignature.resolutionCid);
  await unlink(join(root, program));
  const provider = requests(), models = modelRequests();
  assert.equal(sourceQueries(), expectedQueries);
  const beforeColdStatus = sqliteSnapshot();
  const cold = await coldDelivery('cold-status', ['status', state.run_id, '--json']);
  const difference = sqliteDifference(beforeColdStatus, sqliteSnapshot());
  await writeFile(join(root, prefix + '-cold-sqlite-diff.json'), JSON.stringify({
    pid: cold.pid, startedAt: cold.startedAt, finishedAt: cold.finishedAt, ...difference,
  }, (_, value) => {
    if (typeof value === 'bigint') return {integer: value.toString()};
    if (value instanceof Uint8Array) return {base64: Buffer.from(value).toString('base64')};
    return value;
  }, 2) + '\n', {flag: 'wx', mode: 0o600});
  assert.equal(cold.code, 0);
  const coldState = reveal(cold);
  assert.equal(coldState.revision, state.revision);
  const appliedObservation = withoutObservationClock(state, applied.startedAt, applied.finishedAt);
  const coldObservation = withoutObservationClock(coldState, cold.startedAt, cold.finishedAt);
  assert.deepEqual(coldObservation.facts, appliedObservation.facts);
  assert.equal(difference.tables.length, 0, 'Cold status keeps the SQLite schema and other tables unchanged');
  assert.equal(difference.records.length, 1, 'Cold status advances just the retained trusted-clock row');
  const [clock] = difference.records;
  assert(clock.before && clock.after, 'The original trusted-clock key remains in the Store');
  const {revision: priorClock, body: priorClockBody, ...priorAddress} = clock.before;
  const {revision: nextClock, body: nextClockBody, ...nextAddress} = clock.after;
  assert.deepEqual(nextAddress, priorAddress);
  assert.equal(priorAddress.namespace, 'trusted_clock');
  assert(typeof priorAddress.record_key === 'string');
  assert.match(priorAddress.record_key, cids);
  assert(typeof priorClock === 'bigint' && priorClock >= 0n);
  assert.equal(nextClock, priorClock + 1n);
  assert(priorClockBody instanceof Uint8Array && nextClockBody instanceof Uint8Array);
  assert.equal(Buffer.from(priorClockBody).toString('utf8'), state.updated_at);
  assert.equal(Buffer.from(nextClockBody).toString('utf8'), coldState.updated_at);
  assert.ok(coldObservation.timestamp > appliedObservation.timestamp);
  const assertNoAdditionalWork = () => {
    assert.equal(sourceQueries(), expectedQueries);
    assert.equal(requests(), provider);
    assert.equal(modelRequests(), models);
    assert.deepEqual(writes(), expectedWrites);
    assert.deepEqual(receipts(), receipt);
    assert.deepEqual(journal(), finished);
  };
  assertNoAdditionalWork();
  // The adopted stdout selection admits JSON Lines for these Results.
  const classified = await coldDelivery('cold-classified', ['result', state.run_id, '--result', 'classified', '--format', 'jsonl']);
  assert.equal(classified.code, 0);
  assert.deepEqual(classified.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), expectedClassified);
  assertNoAdditionalWork();
  const result = await coldDelivery('cold-result', ['result', state.run_id, '--result', 'updates', '--format', 'jsonl']);
  assert.equal(result.code, 0);
  assert.deepEqual(result.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), expectedUpdates);
  assert.equal(new Set([submitted.pid, resumed.pid, applied.pid, cold.pid, classified.pid, result.pid]).size, 6);
  assertNoAdditionalWork();
}
