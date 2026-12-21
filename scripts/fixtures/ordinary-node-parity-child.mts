import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {createWriteStream} from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {basename, isAbsolute, join} from 'node:path';
import {createInterface} from 'node:readline';
import {pipeline} from 'node:stream/promises';
import type {ClientHostOperation} from '@actql/client-wire';
import type {Client, DeliveryAttemptLookup, Execution, RunReference} from '@actql/node';
import type {ResultDescription, RunState} from '@actql/sdk';

type Request = Readonly<{
  id: string; originalId?: number; text: string; format: 'aql-text' | 'sql';
  sqlSha256: string; corpusSha256?: string; profile: 'default' | 'explicit_large';
  facade: 'node'; source: string; packageManifestSha256: string;
  outputKind: 'result' | 'content'; inputRows?: number;
  expectedCheck?: 'ordinary-array-refused';
}>;
type Mode = 'fresh' | 'saved';
type Phase = 'open' | 'check' | 'new-submission' | 'start' | 'saved' | 'wait' | 'status' | 'result' | 'close';
type ClientOperationPhase = Readonly<{ordinal: number; phase: string; sdkPhase: Phase; operation: ClientHostOperation | null}>;
type Submission = ReturnType<Client['newSubmission']>;
type NamedResult = Readonly<{
  name: string; description: ResultDescription; rowsFile: string; rowCount: number;
  rowsSha256: string; rowsBytes: number; attempt: Extract<DeliveryAttemptLookup, {kind: 'found'}>;
}>;
type Original = Readonly<{
  pid: number; mode: Mode; requestSha256: string; firstClose: boolean;
  result: {submission: Submission; ref: RunReference; named: readonly NamedResult[]};
}>;
type Observer = {
  phase<T>(operation: string, phase: string, work: () => T | Promise<T>): Promise<T>;
  finish(): Promise<{dropped: number}>;
  close(): void;
};

const sha256 = (bytes: Buffer | string) => createHash('sha256').update(bytes).digest('hex');
const isDigest = (value: string) => /^[0-9a-f]{64}$/u.test(value);

function admitRequest(bytes: Buffer): Request {
  const request = JSON.parse(bytes.toString('utf8')) as Request;
  if (request.format === 'sql') {
    assert(request.id === 'currentness-select-1' && request.text === 'SELECT 1 AS n' &&
      request.originalId === undefined && request.corpusSha256 === undefined && request.profile === 'default' &&
      request.outputKind === 'result', 'Invalid original SELECT 1 control');
  } else {
    assert.match(request.id, /^compat-\d{2}$/u);
    assert.equal(Number(request.id.slice(7)), request.originalId);
    assert.equal(request.format, 'aql-text');
    assert(typeof request.corpusSha256 === 'string' && isDigest(request.corpusSha256));
  }
  assert.equal(request.facade, 'node');
  assert.equal(sha256(request.text), request.sqlSha256);
  assert(isDigest(request.packageManifestSha256));
  assert.match(request.source, /^[0-9a-f]{40}$/u);
  assert(request.outputKind === 'result' || request.outputKind === 'content');
  assert(request.profile === 'default' || request.profile === 'explicit_large');
  if (request.expectedCheck !== undefined) assert(request.id === 'compat-23' && request.expectedCheck === 'ordinary-array-refused');
  if (request.profile === 'explicit_large') {
    assert(typeof request.inputRows === 'number' && Number.isInteger(request.inputRows) &&
      request.inputRows > 0 && request.inputRows <= 0x7fffffff, 'Invalid original Values row extent');
  }
  return request;
}

function failureAt(phase: Phase, error: unknown) {
  const cause = error as {name?: unknown; code?: unknown; status?: unknown} | null;
  return {phase, name: typeof cause?.name === 'string' ? cause.name : 'Error',
    code: typeof cause?.code === 'string' ? cause.code : undefined,
    status: typeof cause?.status === 'number' ? cause.status : undefined};
}

async function readNamedResults(run: Execution, status: RunState, receipt: string, original?: Original):
Promise<NamedResult[]> {
  const names = Object.entries(status.result_availability)
    .filter(([, availability]) => availability.state === 'available').map(([name]) => name);
  if (original) assert.deepEqual(names, original.result.named.map(result => result.name));
  const named = [];
  for (const [position, name] of names.entries()) {
    const result = run.result(name);
    const description = await phase('result', () => result.describe(), 'result-describe');
    assert.deepEqual(description.ref, run.ref);
    const prior = original?.result.named[position];
    if (prior) {
      assert.deepEqual(description, prior.description);
      assert.deepEqual(await phase('result', () => result.deliveryAttempt(prior.attempt.attempt.attempt_id),
        'delivery-attempt'), prior.attempt);
    }
    const rowsPath = `${receipt}.${position}.rows.jsonl`;
    const digest = createHash('sha256');
    let rowCount = 0;
    let rowsBytes = 0;
    const attemptId = await phase('result', async () => {
      const reader = result.rows();
      await pipeline(async function* () {
        for await (const row of reader) {
          const bytes = Buffer.from(JSON.stringify(row) + '\n');
          digest.update(bytes);
          rowCount += 1;
          rowsBytes += bytes.length;
          yield bytes;
        }
      }(), createWriteStream(rowsPath, {flags: 'wx', mode: 0o600}));
      assert.equal(reader.state(), 'complete');
      return reader.attemptId;
    }, 'read');
    const attempt = await phase('result', () => result.deliveryAttempt(attemptId), 'delivery-attempt');
    assert.equal(attempt.kind, 'found');
    assert.equal(attempt.record?.state, 'succeeded');
    assert(attempt.hostReleaseReceipt);
    const rowsSha256 = digest.digest('hex');
    if (prior) {
      assert.equal(rowsSha256, prior.rowsSha256);
      assert.equal(rowsBytes, prior.rowsBytes);
      assert.equal(rowCount, prior.rowCount);
      assert.equal(attempt.hostReleaseReceipt.delivered_sha256, prior.attempt.hostReleaseReceipt?.delivered_sha256);
      assert.equal(attempt.hostReleaseReceipt.delivered_byte_count, prior.attempt.hostReleaseReceipt?.delivered_byte_count);
    }
    named.push({name, description, rowsFile: basename(rowsPath), rowCount, rowsSha256, rowsBytes, attempt});
  }
  return named;
}

const args = process.argv.slice(2);
const adoption = args[0] === '--adopt-values-host' ? args.splice(0, 3).slice(1) : undefined;
const [mode, stateDir, fixturePath, receiptPath, previousPath, ...rest] = args;
assert(mode === 'fresh' || mode === 'saved');
assert(stateDir && fixturePath && receiptPath && rest.length === 0);
assert.equal(previousPath !== undefined, mode === 'saved');
const requestBytes = await readFile(fixturePath);
const requestSha256 = sha256(requestBytes);
const request = admitRequest(requestBytes);
const original = previousPath === undefined ? undefined :
  JSON.parse(await readFile(previousPath, 'utf8')) as Original;
if (original) {
  assert(original.firstClose && original.result.submission && original.result.ref);
  assert.equal(original.mode, 'fresh');
  assert.equal(original.requestSha256, requestSha256);
  assert.notEqual(original.pid, process.pid);
}

assert.equal(adoption !== undefined, request.profile === 'explicit_large');
let hostStateDir = stateDir;
if (adoption !== undefined) {
  const [adopter, artifactDirectory] = adoption;
  assert(adopter && artifactDirectory && isAbsolute(adopter) && isAbsolute(artifactDirectory));
  // Keep the adopted Host inside the state directory scoped by the close observation.
  hostStateDir = join(stateDir, 'values-host');
  if (mode === 'fresh') {
    assert(request.inputRows !== undefined);
    execFileSync(process.execPath, [adopter, hostStateDir, JSON.stringify({valuesMaxRows: request.inputRows}),
      artifactDirectory], {timeout: 30000, env: {...process.env,
        ACTQL_TEST_NATIVE_LOCAL_CLI: join(artifactDirectory, 'bin', 'actql-native-client')}});
  }
}

const observerCatalog = process.env.ACTQL_S0_NODE_OBSERVER_CATALOG;
const observerCatalogSha256 = process.env.ACTQL_S0_NODE_OBSERVER_CATALOG_SHA256;
let observer: Observer | undefined;
if (process.env.ACTQL_S0_NODE_OBSERVE === '1' || observerCatalog !== undefined) {
  const observerModule = new URL('./observe-node-sqlite.mjs', import.meta.url);
  const {observeNodeSites} = await import(observerModule.href) as {
    observeNodeSites(points: unknown, options: {maxEvents: number}): Promise<Observer>;
  };
  const catalog = observerCatalog === undefined ? undefined : await readFile(observerCatalog);
  if (observerCatalogSha256 !== undefined) assert(catalog && sha256(catalog) === observerCatalogSha256, 'Staged Node observation catalog changed');
  const points = catalog === undefined ? [] : JSON.parse(catalog.toString('utf8'));
  observer = await observeNodeSites(points, {maxEvents: 32768});
}
let selectedPhase: Phase = 'open';
const operationPhases: ClientOperationPhase[] = [];
const phase = async <T,>(name: Phase, work: () => T | Promise<T>, operation: ClientHostOperation | null = null) => {
  selectedPhase = name;
  if (observer === undefined) return work();
  const ordinal = operationPhases.length + 1;
  const label = `${operation ?? name}:${ordinal}`;
  operationPhases.push({ordinal, phase: label, sdkPhase: name, operation});
  return observer.phase(request.id, label, work);
};

let client: Client | undefined;
let submission: Submission | undefined;
let ref: RunReference | undefined;
let status: RunState | undefined;
let named: NamedResult[] | undefined;
let check: Awaited<ReturnType<Client['check']>> | undefined;
let checkFailure: ReturnType<typeof failureAt> | undefined;
let submissionCalls = 0;
let firstClose = false;
let firstCloseFailure: ReturnType<typeof failureAt> | undefined;
let failure: ReturnType<typeof failureAt> | undefined;
let proof: Awaited<ReturnType<Observer['finish']>> | undefined;
let observationFailed = false;
try {
  client = await phase('open', async () => {
    const {open} = await import('@actql/node');
    return open({stateDir: hostStateDir, durability: 'durable'});
  });
  const connected = client;
  if (mode === 'fresh' && request.format === 'aql-text') {
    try {
      check = await phase('check', () => connected.check(request.text,
        {kind: 'text', scope: 'bound_input', format: 'aql'}), 'check');
    } catch (error) { checkFailure = failureAt('check', error); }
  }
  const denied = check?.outcome === 'completed' && check.report.runnable.verdict === 'no';
  if (request.expectedCheck === undefined && !denied && checkFailure === undefined) {
    submission = original?.result.submission ?? await phase('new-submission', () => connected.newSubmission());
    const retainedSubmission = submission;
    let run: Execution;
    if (original === undefined) {
      run = await phase('start', () => {
        submissionCalls += 1;
        return connected.startSource(request.text, {format: request.format, submissionRef: retainedSubmission});
      }, 'submit-intent');
    } else {
      const selected = await phase('saved', () => connected.lookupSubmission(retainedSubmission), 'lookup-submission');
      assert.equal(selected.kind, 'ready');
      assert.deepEqual(selected.admission.ref, original.result.ref);
      run = await phase('saved', () => connected.attach(original.result.ref), 'attach');
      assert.deepEqual(run.ref, original.result.ref);
    }
    ref = run.ref;
    const observedStatus = original === undefined ? await phase('wait', () => run.wait(), 'wait') :
      await phase('status', () => run.status(), 'status');
    status = observedStatus;
    if (status.status === 'succeeded') {
      selectedPhase = 'result';
      named = await readNamedResults(run, observedStatus, receiptPath, original);
    }
  }
} catch (error) {
  failure = failureAt(selectedPhase, error);
} finally {
  if (client !== undefined) {
    const connected = client;
    try { await phase('close', () => connected.close()); firstClose = true; }
    catch (error) { firstCloseFailure = failureAt('close', error); }
  }
  if (observer !== undefined) {
    try { proof = await observer.finish(); }
    catch { observationFailed = true; }
    finally { observer.close(); }
  }
}
await writeFile(receiptPath, JSON.stringify({id: request.id, originalId: request.originalId,
  pid: process.pid, mode, requestSha256, facade: request.facade, profile: request.profile,
  source: request.source, packageManifestSha256: request.packageManifestSha256, outputKind: request.outputKind,
  check, checkFailure, result: {submission, ref, status, named, submissionCalls},
  firstClose, firstCloseFailure, failure, proof, observationFailed, observerCatalogSha256,
  ...(observer === undefined ? {} : {clientOperationPhases: operationPhases})}, null, 2) + '\n', {flag: 'wx', mode: 0o600});
if (firstClose && process.env.ACTQL_S0_OBSERVE_CLOSE === '1') {
  const input = createInterface({input: process.stdin, terminal: false});
  try {
    process.stdout.write(JSON.stringify({stage: 'closed', pid: process.pid,
      clientCloseReturned: true, hostCloseReturned: true}) + '\n');
    const line = await input[Symbol.asyncIterator]().next();
    assert.equal(line.value, 'observed');
    process.stdout.write(JSON.stringify({stage: 'close-observation-ack', pid: process.pid}) + '\n');
  } finally { input.close(); }
}
if ((client !== undefined && !firstClose) || observationFailed || (proof?.dropped ?? 0) !== 0) process.exitCode = 1;
