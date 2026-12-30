import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {appendFile, readFile, rename, stat, unlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync, type SQLOutputValue} from 'node:sqlite';
import {isDeepStrictEqual, promisify} from 'node:util';
import {assertModelCallHistory, assertOriginalModelScopeIndex, readApprovalWork, readCommittedEffectReceipts,
  readModelApprovalSourceReservations} from './committed-effect-approval.fixture.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';
import {compositionProgram} from './composed-infer-effect-input.mjs';
import {canonicalJson} from './configuration-wire.mjs';
import {assertNativeLocalJournalUnchanged, describeNativeLocalJournal} from '../native-local-journal-observation.mjs';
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
  revision?: number; updated_at: string;
  result_availability: Record<string, {observed_at: string; state: string; reason: string}>;
  control?: {physical_stop: string; revision: number}};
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

function describeLookupEpoch(snapshot: SqliteTable[]) {
  const records = snapshot.find(table => table.name === 'actql_records')?.rows;
  const epochs = records?.filter(row => row.namespace === 'client_submission_epoch');
  assert(epochs?.length === 1, 'Lookup retains one original epoch authority');
  const [{record_key, revision, body}] = epochs;
  assert(typeof record_key === 'string' && typeof revision === 'bigint' && body instanceof Uint8Array,
    'The original epoch authority has an invalid SQLite shape');
  return describeNativeLocalJournal([{namespace: 'client_submission_epoch',
    record_key, revision: Number(revision), body}], [], []);
}

function withoutObservationClock(state: State, startedAt: number, finishedAt: number, resultNames: readonly string[]) {
  const {updated_at: observedAt, result_availability: availability, ...run} = state;
  const timestamp = Date.parse(observedAt);
  assert.ok(timestamp >= startedAt && timestamp <= finishedAt, 'The observation occurred in this CLI process');
  const results: Record<string, {observed_at?: string; state: string; reason: string}> = {...availability};
  for (const name of resultNames) {
    const {observed_at, ...facts} = availability[name];
    assert.equal(observed_at, observedAt);
    results[name] = facts;
  }
  return {timestamp, facts: {...run, result_availability: results}};
}

export type MixedInput = 'file' | 'http';

export type PackedCliApprovalScenario = Readonly<{
  name: string;
  completion: 'review' | 'allow' | 'pure';
  sourceCount: number;
  fileInput?: string;
  results: readonly (Readonly<{name: string; rows: readonly object[]}> |
    Readonly<{name: string; content: {filename: string; bytes: string; rowCount: number}}>)[];
}>;

function approvalSource(stage: ReturnType<typeof compositionProgram>['stages'][number],
  input: MixedInput, amount: number, unpaired = 4) {
  const file = input === 'file';
  const field = file ? 'notes' : 'Name';
  const choose = (factor: number) => ({if: [
    {eq: [{field}, {literal: 'record-1'}]}, {literal: factor},
    {if: [{eq: [{field}, {literal: 'record-2'}]}, {literal: 2 * factor}, {literal: unpaired * factor}]},
  ]});
  return {...stage, inputs: {remote: file
    ? {connector: 'drive', resource: 'files', view: 'records'}
    : {connector: 'crm-main', resource: 'Test_Record__c'}},
    steps: [{select: [field]}, {derive: {id: choose(1), amount: choose(amount)}, as: 'captured'}]};
}

// Keep the original JOIN, Model, Effect and both Named Results. The Site
// contributes the left amounts, DuckDB contributes the scores. A third
// unpaired row on each side catches a missing JOIN.
export function mixedApprovalProgram(mapping: string, input: MixedInput) {
  const program = compositionProgram(mapping);
  const [left, right, ...tail] = program.stages;
  const site = approvalSource(left, input, 10);
  return {...program, stages: [...(input === 'file' ? [right, site] : [site, right]), ...tail]};
}

export function fileHttpPureApprovalProgram(mapping: string, id: string, queryWhole: boolean) {
  const program = compositionProgram(mapping);
  const [left, right, classify] = program.stages;
  const file = approvalSource(left, 'file', 10);
  const site = approvalSource(right, 'http', 100, 3);
  // The Filter/Select inputs are Query-shaped. The adopted File keeps that
  // route, while the Model uses the Site's existing Whole input.
  const sources = queryWhole ? [
    {...file, steps: [{filter: "notes = 'record-1' OR notes = 'record-2' OR notes = 'record-4'"}, ...file.steps]},
    {...site, steps: [{filter: "Name = 'record-1' OR Name = 'record-2' OR Name = 'record-3'"}, ...site.steps]},
  ] : [file, site];
  return {...program, id,
    stages: [...sources, classify],
    results: {classified: {from: {stage: classify.id, result: 'rows'}}}};
}

// Use the same two installed sources, but only one checked input per Run.
export function singleApprovalProgram(mapping: string, selected: 'file' | 'resident') {
  const program = compositionProgram(mapping);
  const [, right, classify] = program.stages;
  const file = selected === 'file';
  const field = file ? 'notes' : 'id';
  const choose = (factor: number) => ({if: [
    {eq: [{field}, {literal: file ? 'record-1' : 1}]}, {literal: factor},
    {if: [{eq: [{field}, {literal: file ? 'record-2' : 2}]}, {literal: 2 * factor}, {literal: 3 * factor}]},
  ]});
  const source = {...right, ...(file ? {inputs: {remote: {connector: 'drive', resource: 'files', view: 'records'}}} : {}),
    steps: [{select: file ? ['notes'] : ['id', 'amount']}, {derive: {
      ...(file ? {id: choose(1)} : {}), left_amount: choose(10),
      right_amount: file ? choose(100) : {field: 'amount'},
    }, as: 'captured'}],
    results: {rows: {from: 'captured', fields: ['id', 'left_amount', 'right_amount']}}};
  return {...program, id: program.id + '.' + selected, stages: [source, {
    ...classify, inputs: {left_rows: {result: {stage: source.id, result: 'rows'}}},
    steps: [{from: 'left_rows', filter: 'id < 3'}, ...classify.steps.slice(1)],
  }], results: {classified: {from: {stage: classify.id, result: 'rows'}}}};
}

export function assertSalesforceSourceRead(calls: readonly {method: string | undefined; path: string}[]) {
  assert.deepEqual(calls.map(({method, path}) => [method, path]), [
    ['GET', '/services/data/v62.0/sobjects/Test_Record__c/describe'],
    ['GET', '/services/data/v62.0/query'],
  ]);
}

export async function observePackedCliModelApproval({root, adoption, environment, artifactDirectory, document,
  expectedModelInputs, expectedClassified, expectedUpdates, expectedWrites, providerCalls, modelRequests, writes,
  initialOnly = false, twice = false, expectUnclassifiedSite = false, mixed, siteInput, scenario}: {
  root: string; adoption: PackedCliAdoption; environment: NodeJS.ProcessEnv; artifactDirectory: string; document: object;
  initialOnly?: boolean;
  twice?: boolean;
  expectUnclassifiedSite?: boolean;
  scenario?: PackedCliApprovalScenario;
  siteInput?: 'site' | 'file-http';
  mixed?: {input: MixedInput; selected?: 'file' | 'resident'; database: string};
  expectedModelInputs: readonly number[]; expectedClassified: readonly object[];
  expectedUpdates: readonly object[]; expectedWrites: readonly object[];
  providerCalls: () => readonly {method: string | undefined; path: string}[];
  modelRequests: () => number; writes: () => readonly object[];
}) {
  const {directory, configurationDirectory, adoptionCid, accountConfigurationCid} = adoption;
  const command = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(command);
  const runtime = await nativeLocalAdoptionRuntimeForTest(artifactDirectory);
  const {stateDirectory, journalDatabaseFile} = layout.storeLocation;
  const databasePath = join(directory, stateDirectory, journalDatabaseFile);
  const requests = () => providerCalls().length;
  const modelBefore = modelRequests();
  const trace = process.env.ACTQL_TEST_CLI_APPROVAL_TRACE ?? join(root, 'cli-085-observations.jsonl');
  const originalDatabase = await stat(databasePath, {bigint: true});
  await appendFile(trace, JSON.stringify({phase: 'adopted-cli-location', adoptionCid, accountConfigurationCid,
    device: String(originalDatabase.dev), inode: String(originalDatabase.ino)}) + '\n');
  const prefix = scenario?.name ?? (siteInput ? 'cli-site-model-approval' : mixed ? 'cli-085-' + mixed.input : 'cli-085');
  const completion = scenario?.completion ?? 'review';
  const results = scenario?.results ??
    [{name: 'classified', rows: expectedClassified}, {name: 'updates', rows: expectedUpdates}];
  const sourceQueries = () => providerCalls().filter(call => call.path.endsWith('/query')).length;
  const expectedQueries = siteInput || mixed?.input === 'http' ? 1 : 0;
  function checkAcquisition() {
    if (expectedQueries) assertSalesforceSourceRead(providerCalls());
    else assert.equal(requests(), 0);
  }
  const reference = prefix + '-submission.json', program = prefix + '-program.json';
  const nonce = scenario?.name ?? 'packed-cli-independent-model-approval';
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
      const work = readApprovalWork(db);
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

  // Withhold only physical data during replay and cold delivery. The configuration
  // and signed holdings remain in place for every new process.
  async function withoutPhysicalInputs(phase: string, args: string[]) {
    const held: string[] = [];
    try {
      const files = scenario?.fileInput === undefined ? [] : [scenario.fileInput];
      if (mixed) {
        files.push(mixed.database);
        if (mixed.input === 'file') files.push(join(directory, 'rows.json'));
      }
      for (const path of files) {
        await rename(path, path + '.held');
        held.push(path);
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
    await appendFile(trace, JSON.stringify({phase, input: mixed?.input, selected: mixed?.selected, pid, startedAt, finishedAt, code: response.code, stdout: traceStdout,
      stderr: response.stderr, runCount: saved.runCount,
      runId: saved.definition?.run_id, runDefinitionCid: saved.definition?.run_definition_cid,
      resolutions: saved.resolutions, workCounts, modelRequests: modelRequests() - modelBefore,
      providerRequests: requests(), writes: writes().length}) + '\n');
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
  const submitted = await cli('model-waiting', ['run', ...input,
    ...(completion === 'review' ? ['--stop-before', 'commit'] : []),
    '--submission-ref-file', reference, '--request-id', nonce, '--operation-attempt-id', nonce, '--json']);
  if (expectUnclassifiedSite) {
    assert.equal(submitted.code, 1);
    assert.equal(submitted.stdout, '');
    const code = 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN';
    assert.deepEqual(JSON.parse(submitted.stderr), {code, message: 'The original input could not be prepared.'});
    const beforeLookup = sqliteSnapshot();
    const cold = await cli('cold-unclassified-submission', ['lookup-submission', '--submission-ref-file', reference]);
    assert.equal(cold.code, 0);
    assert.notEqual(cold.pid, submitted.pid);
    const saved = JSON.parse(cold.stdout);
    assert.equal(saved.history, 'retained');
    assert.equal(saved.phase, 'preparation_failed');
    assert.deepEqual(saved.submissionRef, JSON.parse(issued.stdout));
    assert.deepEqual(saved.problem, {code, classification: 'operation_failed'});
    assert.equal(saved.ref, undefined);
    const afterLookup = sqliteSnapshot();
    const difference = sqliteDifference(beforeLookup, afterLookup);
    assert.deepEqual(difference.tables.map(change => change.key), []);
    assert.deepEqual(difference.records.map(change => change.key)
      .filter(key => key !== JSON.stringify(['client_submission_epoch', 'authority'])), []);
    assertNativeLocalJournalUnchanged(describeLookupEpoch(beforeLookup), describeLookupEpoch(afterLookup));
    assert.deepEqual(journal(), {runCount: 0, definition: undefined, resolutions: [], work: []});
    assert.equal(requests(), 0);
    assert.equal(modelRequests(), modelBefore);
    assert.deepEqual(writes(), []);
    return;
  }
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
  assert.equal(sourceQueries(), expectedQueries);
  const sourceCount = scenario?.sourceCount ?? (siteInput ? 1 : undefined);
  const terminalContent = results.some(result => 'content' in result);
  if (sourceCount !== undefined) {
    const holdings = readModelApprovalSourceReservations(directory, model!.checkpoint_cid);
    const sources = terminalContent ? holdings : holdings.filter(row => row.heldBytes !== null);
    assert.deepEqual(sources.map(row => row.key),
      Array.from({length: sourceCount}, (_, index) => model!.checkpoint_cid + '/source/' + index));
    if (terminalContent) {
      for (const {heldBytes, reservedBytes, reservedObjects} of sources) {
        assert(typeof heldBytes === 'number' && heldBytes > 0);
        assert.equal(reservedBytes, heldBytes);
        assert.equal(reservedObjects, 1);
      }
    }
  }
  checkAcquisition();
  assert.equal(writes().length, 0);
  if (initialOnly) return;
  const lookup = await cli('lookup-original', ['lookup-submission', '--submission-ref-file', reference]);
  assert.equal(lookup.code, 0);
  const original = JSON.parse(lookup.stdout);
  assert.equal(original.phase, 'ready');
  assert.equal(original.ref.runDefinitionCid, journal().definition.run_definition_cid);

  const approve = (phase: string, checkpoint: string) => cli(phase, ['approve', checkpoint, '--wait', '--json']);
  if (mixed || siteInput || scenario && completion !== 'pure') {
    // Restore the exact adoption before signing the original waiting checkpoint.
    const denial = scenario && completion !== 'pure' ? 'effect-commit'
      : siteInput ? 'target-read' : (mixed?.selected ?? mixed?.input) === 'file' ? 'read-drive-files' : undefined;
    const path = join(configurationDirectory, denial ? 'account.json' : 'source-installation.json');
    const originalBytes = await readFile(path);
    const replacement = JSON.parse(originalBytes.toString());
    if (denial) {
      const grant = replacement.entries.find((entry: {entry_id: string}) => entry.entry_id === denial);
      assert(grant);
      assert.equal(grant.outcome, denial === 'effect-commit' && completion === 'review' ? 'delegate' : 'allow');
      grant.outcome = 'deny';
    } else {
      assert.equal(replacement.native.source.table, 'records');
      replacement.native.source.table = 'renamed';
    }
    // A submitted checkpoint need not include the stored status projection.
    const priorStatus = await observeColdBoundary('before-denial', waiting.run_id, submitted.pid);
    assert.equal(priorStatus.status, waiting.status);
    assert.deepEqual(priorStatus.checkpoint, model);
    assert.equal(priorStatus.updated_at, waiting.updated_at);
    assert(Number.isSafeInteger(priorStatus.revision));
    assert.equal(priorStatus.control?.revision, priorStatus.revision);
    assert.equal(priorStatus.control?.physical_stop, 'confirmed');
    if ('revision' in waiting) assert.equal(waiting.revision, priorStatus.revision);
    const before = journal(), providerBefore = requests();
    try {
      // Match the installation writer. Only the chosen grant or table changes.
      await writeFile(path, denial ? canonicalJson(replacement) : JSON.stringify(replacement));
      const denied = await approve(denial ? denial + '-revoked' : 'duckdb-replaced', model!.checkpoint_id);
      assert.equal(denied.code, 1);
      if (denial) {
        // Approval reopens the retained installation before it can sign.
        assert.equal(denied.stdout, '');
        assert.equal(denied.stderr,
          'actql-native-client: LocalCommandPreparationUnavailable:retained-installation:adoption\n');
        assert.deepEqual(before.resolutions, []);
      } else {
        assert.match(denied.stderr, /LocalConfigurationChanged|SourceChanged/u);
      }
      assert.deepEqual(journal(), before);
      assert.equal(requests(), providerBefore);
      checkAcquisition();
      assert.equal(modelRequests(), modelBefore);
      assert.deepEqual(writes(), []);
    } finally {
      await writeFile(path, originalBytes);
    }
    const unchanged = await observeColdBoundary('original-waiting', waiting.run_id, submitted.pid);
    assert.equal(unchanged.status, priorStatus.status);
    assert.equal(unchanged.revision, priorStatus.revision);
    assert.equal(unchanged.updated_at, priorStatus.updated_at);
    assert.deepEqual(unchanged.control, priorStatus.control);
    assert.deepEqual(unchanged.checkpoint, priorStatus.checkpoint);
  }
  let prior: ReturnType<typeof journal> | undefined;
  let next = model!;
  if (twice) {
    const first = await approve('first-model-approve', model!.checkpoint_id);
    assert.equal(first.code, 0);
    const second = reveal(first);
    assert.equal(second.run_id, waiting.run_id);
    assert.equal(second.status, 'waiting_checkpoint');
    assert.equal(second.control?.physical_stop, 'confirmed');
    assert.equal(second.result_available, false);
    assert(second.checkpoint?.kind === 'model_invocation');
    next = second.checkpoint;
    assert.match(next.checkpoint_cid, cids);
    assert.notEqual(next.checkpoint_cid, model!.checkpoint_cid);
    assert.notEqual(next.checkpoint_id, model!.checkpoint_id);
    prior = journal();
    assert.deepEqual(prior.resolutions.map(item => item.checkpointCid), [model!.checkpoint_cid]);
    assertModelCallHistory(prior.work, expectedModelInputs.length);
    assert.equal(modelRequests() - modelBefore, expectedModelInputs.length);
    assert.equal(sourceQueries(), expectedQueries);
    assert.equal(writes().length, 0);
    const cold = await observeColdBoundary('second-model-waiting', waiting.run_id, first.pid);
    assertOriginalModelScopeIndex(original.ref.runDefinitionCid, prior.work, journal().work);
    assert.deepEqual(cold.checkpoint, next);
    assert.equal(cold.revision, second.revision);
    assert.equal(cold.status, second.status);
    assert.equal(cold.result_available, second.result_available);
    assert.deepEqual(cold.control, second.control);
    assert.equal(cold.updated_at, second.updated_at);
  }
  const resumed = mixed?.selected || scenario?.fileInput !== undefined
    ? await withoutPhysicalInputs('model-approve', ['approve', model!.checkpoint_id, '--wait', '--json'])
    : await approve('model-approve', next.checkpoint_id);
  const held = resumed.stdout ? reveal(resumed) : undefined;
  const expectedBoundary = completion === 'review' ? held?.checkpoint?.kind === 'effect_set' : held?.status === 'succeeded';
  if (resumed.code !== 0 || !expectedBoundary) {
    await observeColdBoundary('cold-model-boundary', waiting.run_id, resumed.pid);
  }
  assert.equal(resumed.code, 0);
  assert(held);
  assert.equal(held.run_id, waiting.run_id);
  const modelSignature = journal().resolutions.find(row => row.checkpointCid === model!.checkpoint_cid);
  assert(modelSignature);
  const expectedScores = twice ? [...expectedModelInputs, ...expectedModelInputs] : expectedModelInputs;
  assert.equal(modelRequests() - modelBefore, expectedScores.length);
  const scores = (await readFile(join(root, 'model-calls.jsonl'), 'utf8')).trim().split('\n')
    .filter(Boolean).slice(modelBefore).map(line => JSON.parse(line).score);
  assert.deepEqual(scores, expectedScores);
  assert.equal(sourceQueries(), expectedQueries);

  const effect = held.checkpoint;
  let applied = resumed;
  if (completion === 'review') {
    assert.equal(held.status, 'waiting_checkpoint');
    assert.equal(effect?.kind, 'effect_set');
    assert.match(effect.checkpoint_cid, cids);
    assert.notEqual(effect.checkpoint_cid, model!.checkpoint_cid);
    assert.equal(held.result_available, false);
    assert.equal(writes().length, 0);
    applied = await approve('effect-approve', effect.checkpoint_id);
    assert.notEqual(applied.pid, resumed.pid);
    assert.equal(applied.code, 0, 'The separate Effect approval must finish the original Run');
  } else {
    assert.equal(effect ?? null, null);
  }
  const state = reveal(applied);
  assert.equal(state.run_id, waiting.run_id);
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, true);
  if (terminalContent) {
    assert.deepEqual(readModelApprovalSourceReservations(directory, model!.checkpoint_cid), [],
      'The original Model Source bodies and reservations were returned before cold status');
  }
  for (const {name} of results) {
    assert.equal(state.result_availability[name].state, 'available');
    assert.equal(state.result_availability[name].reason, 'confirmed_present');
  }
  assert.deepEqual(writes(), expectedWrites);
  assert.equal(writes().length, completion === 'pure' ? 0 : 1);
  assert.equal(modelRequests() - modelBefore, expectedScores.length);
  const receipts = () => readCommittedEffectReceipts(directory, original.ref.runDefinitionCid);
  const receipt = receipts();
  assert.equal(receipt.length, completion === 'pure' ? 0 : 1);
  for (const saved of receipt) {
    assert.equal(JSON.parse(Buffer.from(saved.body as Uint8Array).toString()).typed_outcome.state, 'applied');
  }
  const finished = journal();
  assert.deepEqual(finished.resolutions.find(row => row.checkpointCid === model!.checkpoint_cid), modelSignature);
  assert.equal(finished.resolutions.length, (completion === 'review' ? 2 : 1) + (twice ? 1 : 0));
  if (prior) {
    assert.deepEqual(prior.resolutions, [modelSignature]);
    const secondSignature = finished.resolutions.find(row => row.checkpointCid === next.checkpoint_cid);
    assert(secondSignature && secondSignature.resolutionCid !== modelSignature.resolutionCid);
    assertModelCallHistory(finished.work, expectedScores.length, prior.work);
  }
  if (completion === 'review') {
    const effectSignature = finished.resolutions.find(row => row.checkpointCid === effect?.checkpoint_cid);
    assert(effectSignature && effectSignature.resolutionCid !== modelSignature.resolutionCid);
  }
  await unlink(join(root, program));
  if (completion === 'pure') checkAcquisition();
  const provider = requests(), models = modelRequests();
  assert.equal(sourceQueries(), expectedQueries);
  const beforeColdStatus = sqliteSnapshot();
  const records = beforeColdStatus.find(table => table.name === 'actql_records');
  assert(records);
  if (twice && siteInput === 'site' && completion === 'review') {
    const capacity = beforeColdStatus.find(table => table.name === 'actql_capacity');
    assert(capacity);
    const grant = capacity.rows.filter(row => row.namespace === 'client_local_grant_originals');
    assert.equal(grant.length, 1);
    assert.equal(grant[0].reserved_objects, 1n);
    const accounted = new Set(['client_local_grant_originals', 'client_local_preparation_target_originals',
      'client_local_host_attestation_prepared_originals', 'client_local_signing_candidate_originals',
      'client_local_signing_result_originals']);
    const retained = records.rows.reduce((bytes, row) => {
      if (typeof row.namespace !== 'string' || !accounted.has(row.namespace)) return bytes;
      assert(row.body instanceof Uint8Array);
      return bytes + BigInt(row.body.byteLength);
    }, 0n);
    assert.equal(grant[0].reserved_bytes, retained > 65_536n ? retained : 65_536n);
  }
  assert.equal(records.rows.filter(row => row.namespace === 'delivery_record_head').length, 0,
    'Approval observes availability without starting Result delivery');
  const cold = await withoutPhysicalInputs('cold-status', ['status', state.run_id, '--json']);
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
  const resultNames = results.map(result => result.name);
  const appliedObservation = withoutObservationClock(state, applied.startedAt, applied.finishedAt, resultNames);
  const coldObservation = withoutObservationClock(coldState, cold.startedAt, cold.finishedAt, resultNames);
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
  const processes = [submitted.pid, resumed.pid,
    ...(completion === 'review' ? [applied.pid] : []), cold.pid];
  for (const result of results) {
    const phase = scenario === undefined && result.name === 'updates' ? 'cold-result' : 'cold-' + result.name;
    const reply = await withoutPhysicalInputs(phase, ['result', state.run_id, '--result', result.name, '--format', 'jsonl']);
    assert.equal(reply.code, 0);
    const rows = reply.stdout.trimEnd().split('\n').map(line => JSON.parse(line));
    if ('rows' in result) {
      assert.deepEqual(rows, result.rows);
    } else {
      const {filename, bytes, rowCount} = result.content;
      assert.equal(rows.length, 1);
      const [row] = rows;
      const expected = Buffer.from(bytes);
      assert.deepEqual([row.name, row.media_type, row.size_bytes, row.row_count],
        [filename, 'application/x-ndjson', expected.byteLength, rowCount]);
      assert.equal(row.content.$actql_ref, 'content');
      assert.match(row.content.content_ref_cid, cids);
      assert.equal(row.content.metadata.content_cid, 'sha256:' + createHash('sha256').update(expected).digest('hex'));
      assert.equal(row.content.metadata.size_bytes, expected.byteLength);
      assert.equal(row.content.metadata.truncated, false);
      const db = new DatabaseSync(databasePath, {readOnly: true});
      try {
        const records = db.prepare("SELECT record_key, CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'captured_content'")
          .all().map(row => ({key: row.record_key, saved: JSON.parse(String(row.wire))}));
        const record = records.find(record => JSON.parse(record.saved[2]).content_ref_cid === row.content.content_ref_cid);
        assert(record && typeof record.key === 'string');
        assert.equal(record.saved[1], record.key);
        assert.match(record.key, cids);
        assert.equal(record.saved[3], 'sealed');
        assert.deepEqual(JSON.parse(record.saved[2]), row.content);
        assert.deepEqual(await readFile(join(directory, 'results', 'captured-content-' + record.key.slice(7))), expected);
      } finally {db.close();}
    }
    assertNoAdditionalWork();
    processes.push(reply.pid);
  }
  assert.equal(new Set(processes).size, processes.length);
  if (terminalContent) {
    assert.deepEqual(readModelApprovalSourceReservations(directory, model!.checkpoint_cid), [],
      'Reading the same committed Content did not restore temporary Model Source holdings');
  }
}
