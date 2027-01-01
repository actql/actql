// Real installed Host acceptance process. Only provider I/O is a deterministic
// local fixture; authorization, Model/Core issuance, journal and Store are real.
import assert from 'node:assert/strict';
import crypto, {generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import fs, {appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {CheckpointSummary, CheckpointSigner, Client, ResultReference, RunReference}
  from '@actql/node';
import type {openLocalHost} from '@actql/local-node';
import type {openInstalledRemoteHttpHost as openRemoteHost} from '@actql/local-node/http-host';
import type {createNodeHostObservability} from '@actql/otel-node';
import type {observeTwoSourceProvider} from './two-source-public-query.mjs';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {spawn, spawnSync} from 'node:child_process';
import {once} from 'node:events';
import {isDeepStrictEqual} from 'node:util';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {mock} from 'node:test';
import {cancelPausedModelRun, modelMetadataOnlyPrincipal, modelMetadataReadPermission} from './model-custody-fixture.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens} from './model-resource-cut.fixture.mjs';
import {holdModelCancellation, readRunSourceCustody, stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';
import {packedInferHttpPeer, type PackedInferHttpEvent} from './packed-infer-http-peer.mjs';
import {instructions as acquiredModelInstructions} from './installed-acquired-infer-fixture.mjs';
type FixtureArguments = {
  runtime: Record<'client' | 'httpHost' | 'environment' | 'inferFixture' |
    'sourceObserver' | 'sourceEnvironment' | 'duckdbPackage' | 'observation' | 'contextApi' |
    'contextManager' | 'journalObserver', string>;
  root: string; phase: string; batches?: number; retainedEvidenceObjects?: number;
  transport?: 'local' | 'https'; count?: number; acquired?: boolean;
  projectFiles?: boolean;
  projectWithDeclaredFile?: boolean;
  projectModelPath?: string;
  largeListing?: boolean;
  projectListingView?: string;
  adopted?: boolean;
  secondModelScope?: boolean; modelUnitId?: string;
  modelAuthorizationLimits?: import('./adopted-model-authorization.mjs').AdoptedModelAuthorizationLimits;
  checkpointNowMs?: number; leaseMs?: number; reviewRequestBytes?: number; resumeAfterAnswer?: boolean;
  previousGeneration?: string; inputTexts?: string[]; onNonSuccess?: string;
  combined?: boolean; composed?: boolean; readComposedOther?: boolean;
  immediate?: boolean; removeInferGrant?: boolean;
  changeSource?: boolean; sourceDeny?: boolean; usageOverflow?: boolean;
  observeSourceModelBoundary?: boolean;
  observeRetainedModelReads?: boolean;
  sourceCaptureReadAs?: 'foreign-principal' | 'foreign-scope';
  lookupAsAdoptedMetadata?: boolean;
  cancelAfterSaved?: 1 | 2;
  finishWaitingModel?: 'cancel' | 'answer-expired';
  expireWaitingModel?: 'status' | 'wait';
  expireCancelledModel?: boolean;
  signBeforeExpiry?: boolean;
  usageOverflowInput?: string;
  providerError?: {input: string; status: number};
  lostResponseInput?: string;
  permitCancellation?: boolean;
  attachOriginal?: boolean;
  withdrawAccountAfterSave?: boolean;
  recoveryRef?: RunReference;
  deferObservationToCli?: boolean;
  recoveryCommitMode?: 'lost-after' | 'unreadable';
  expectedModelUnknown?: boolean; assertModelInputReleased?: boolean;
  providerReplyLoss?: string; commitLoss?: 'before' | 'after';
  holdApprovalReply?: boolean;
  observeHost?: boolean;
  modelMetadataPeer?: boolean;
  accountlessAnswer?: 'approved' | 'rejected';
  withdrawOnAnswerRead?: number;
  replaceAccount?: boolean;
  observation?: {endpoint: string; parent: import('@opentelemetry/api').SpanContext};
};
type Run = Awaited<ReturnType<Client['attach']>>;
type ErrorDetail = Error & {code?: string; cancelRef?: object; cause?: {message?: string; code?: string}};
type Observation = {name: string; detail: {slot?: number; code?: string; issue?: string;
  message?: string; ref?: RunReference}};
type SubmissionReference = ReturnType<Client['newSubmission']>;
type RunSubject = Extract<CheckpointSummary['subject'], {kind: 'run_unit'}>;
type ResolveItem = Parameters<Client['resolveCheckpoints']>[0][number];
type BatchCheckpoint = {
  resolution_cid: string | null;
  resume_intent: string | null;
  state: string;
  verified_wire: string | null;
};
type CancelRef = Parameters<Run['lookupCancellation']>[0];
type TelemetryContext = {context: typeof import('@opentelemetry/api').context;
  manager: import('@opentelemetry/api').ContextManager; parent: import('@opentelemetry/api').Context};

const options = JSON.parse(readFileSync(0, 'utf8')) as FixtureArguments;
assert.ok(options.adopted || options.transport === 'https', 'Select a Native-adopted Host');
const wallClockNow = Date.now.bind(Date);
if (options.checkpointNowMs !== undefined) {
  mock.timers.enable({apis: ['Date'], now: options.checkpointNowMs});
}
let sourceCaptureFilesOpened = 0;
const modelEvidenceOpenNames: string[] = [];
const probeModelEvidenceReads = options.phase === 'probe-changed-request';
const undoCaptureReads: (() => void)[] = [];
const retainedModelReads = options.observeRetainedModelReads ? {review: 0, model: 0} : undefined;
if (retainedModelReads !== undefined) {
  for (const name of ['get', 'all', 'iterate'] as const) {
    const original = StatementSync.prototype[name];
    Object.defineProperty(StatementSync.prototype, name, {value: new Proxy(original, {
      apply(target, receiver: StatementSync, args) {
        if (/^SELECT\b/iu.test(receiver.sourceSQL.trimStart())) {
          if (args.includes('effect_review_custody')) retainedModelReads.review++;
          if (args.includes('model_evidence_custody')) retainedModelReads.model++;
        }
        return Reflect.apply(target, receiver, args);
      },
    })});
    undoCaptureReads.push(() => Object.defineProperty(StatementSync.prototype, name, {value: original}));
  }
}
if (options.sourceCaptureReadAs !== undefined || options.lookupAsAdoptedMetadata || probeModelEvidenceReads) {
  const directory = join(options.root, 'host', 'checkpoints');
  const modelEvidenceDirectory = join(options.root, 'host', 'results', '.model-evidence');
  const count = (file: unknown) => {
    const name = file instanceof URL ? fileURLToPath(file) : Buffer.isBuffer(file) ? file.toString() : file;
    if (typeof name === 'string') {
      if (name === directory || name.startsWith(directory + '/')) sourceCaptureFilesOpened++;
      if (name.startsWith(modelEvidenceDirectory + '/')) {
        modelEvidenceOpenNames.push(name.slice(modelEvidenceDirectory.length + 1));
      }
    }
  };
  for (const key of ['open', 'openSync', 'readFile', 'readFileSync'] as const) {
    const original = fs[key];
    Object.defineProperty(fs, key, {value: new Proxy(original, {apply(target, receiver, args) {
      count(args[0]); return Reflect.apply(target, receiver, args);
    }})});
    undoCaptureReads.push(() => Object.defineProperty(fs, key, {value: original}));
  }
  for (const key of ['open', 'readFile'] as const) {
    const original = fs.promises[key];
    Object.defineProperty(fs.promises, key, {value: new Proxy(original, {apply(target, receiver, args) {
      count(args[0]); return Reflect.apply(target, receiver, args);
    }})});
    undoCaptureReads.push(() => Object.defineProperty(fs.promises, key, {value: original}));
  }
  syncBuiltinESMExports();
}
const assertJournalOpens = options.resumeAfterAnswer === false || options.accountlessAnswer !== undefined
  ? observeLegacyModelDatabaseOpens(join(options.root, 'host', 'state', 'client.sqlite3')) : undefined;
// Source and packed acceptance supply ordinary public entry points explicitly.
// A missing installation is an error, never a fallback to checkout internals.
const {runtime} = options;
assert.ok(runtime && typeof runtime.client === 'string' &&
  typeof runtime.httpHost === 'string' && typeof runtime.environment === 'string');
// The real request Journal retains its physical exec original when opening.
// Install the fixture faults before that capture, then arm only the selected
// transaction without replacing a live connection method.
const originalSqliteExec = DatabaseSync.prototype.exec;
const originalSqlitePrepare = DatabaseSync.prototype.prepare;
let cancellationCommitFault: typeof originalSqliteExec | undefined;
let expiredAnswerWriteFault: typeof originalSqliteExec | undefined;
let preparationCommit: typeof originalSqliteExec | undefined;
let batchApprovalCommitCut: typeof originalSqliteExec | undefined;
if (options.phase === 'preparation-switch-to-delegate' || options.commitLoss !== undefined || options.phase === 'cold-batch-answers' ||
    options.phase === 'batch-model-claim-cut' || options.finishWaitingModel === 'answer-expired') DatabaseSync.prototype.exec = function(sql) {
  return (preparationCommit ?? batchApprovalCommitCut ?? cancellationCommitFault ?? expiredAnswerWriteFault ?? originalSqliteExec).call(this, sql);
};
const journal = options.observeSourceModelBoundary
  ? (await import(runtime.journalObserver) as typeof import('./packed-query-journal.mjs')).observePackedQueryJournal()
  : undefined;
// Follow the real native listing cursor rooted in the fixture's Project data.
const projectSource = options.projectFiles ? {sourceReadSessions: 0} : undefined;
if (projectSource !== undefined) {
  const data = join(options.root, 'data');
  const load = process.dlopen;
  const sourceDirectories = new WeakSet<object>();
  const listings = new WeakSet<object>();
  process.dlopen = function(...args) {
    // Preserve the omitted flags argument so Node can select its default mode.
    load.apply(process, args);
    const [module] = args;
    const native = (module as NodeJS.Module).exports;
    if (typeof native.fileRootNext !== 'function') return;
    const {openFileRoot, openFileDirectory, fileRootNext} = native;
    const observedOpenRoot = (path: string) => {
      const handle = openFileRoot(path);
      if (path === data) sourceDirectories.add(handle);
      return handle;
    };
    const observedOpenDirectory = (parent: object, ...args: unknown[]) => {
      const handle = openFileDirectory(parent, ...args);
      if (sourceDirectories.has(parent)) sourceDirectories.add(handle);
      return handle;
    };
    const observedListingNext = (directory: object) => {
      if (sourceDirectories.has(directory) && !listings.has(directory)) {
        listings.add(directory);
        projectSource.sourceReadSessions++;
      }
      return fileRootNext(directory);
    };
    (module as NodeJS.Module).exports = Object.freeze({...native,
      openFileRoot: observedOpenRoot, openFileDirectory: observedOpenDirectory, fileRootNext: observedListingNext});
  };
}
const {connect} = await import(runtime.client) as typeof import('@actql/node');
const {getSubmissionAttempt, getSubmissionInput, getSubmissionOutcome, signCheckpointAnswer} = await import('@actql/sdk');
const {openInstalledRemoteHttpHost} = await import(runtime.httpHost) as {openInstalledRemoteHttpHost: typeof openRemoteHost};
const {cid} = await import(runtime.inferFixture) as typeof import('./installed-infer-fixture.mjs');
const {root, phase, transport = 'local', count = 1, acquired = false} = options;
const queuedCancel = phase === 'approve-cancel-saved' ? {
  received: Promise.withResolvers<void>(), release: Promise.withResolvers<void>(),
} : undefined;
const firstSaved = phase === 'immediate-cancel-saved'
  ? Promise.withResolvers<{runId: string; runDefinitionCid: string}>() : undefined;
const firstEntered = firstSaved && Promise.withResolvers<void>();
const sharedObserver = phase === 'approve-shared-observer';
const stopPeer = queuedCancel !== undefined || phase === 'ordinary-model-stop' ||
  phase === 'approve-host-close' || sharedObserver ? {
  entered: Promise.withResolvers<number>(), release: Promise.withResolvers<void>(),
  returned: Promise.withResolvers<{finished: boolean; at: number}>(),
} : undefined;
const owner = 'operator';
const path = (name: string) => join(root, name);
const projectPolicyPreview = phase === 'project-listing-policy';
const modelHostDirectory = path(projectPolicyPreview ? 'project-model-policy-preview' : 'host');
mkdirSync(root, {recursive: true});
const read = <Value,>(name: string): Value => JSON.parse(readFileSync(path(name), 'utf8')) as Value;
const save = (name: string, value: unknown) => writeFileSync(path(name),
  JSON.stringify(value, (_, member) => typeof member === 'bigint' ? member.toString() : member));
const calls = () => existsSync(path('provider-calls.jsonl'))
  ? readFileSync(path('provider-calls.jsonl'), 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse as (line: string) => {text: string}) : [];
const log = (name: string, value: unknown) => appendFileSync(path(name), `${JSON.stringify(value)}\n`);
const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8' : 'spki', format: 'pem'});
if (!existsSync(path('keys.json'))) {
  const reviewer = generateKeyPairSync('ed25519');
  const host = generateKeyPairSync('ed25519');
  writeFileSync(path('keys.json'), JSON.stringify({reviewerPrivate: pem(reviewer.privateKey),
    reviewerPublic: pem(reviewer.publicKey), hostPrivate: pem(host.privateKey)}), {mode: 0o600});
}
const keys = read<{reviewerPrivate: string; reviewerPublic: string; hostPrivate: string}>('keys.json');
function checkpointSigner(): CheckpointSigner {
  const {native: {model_reviewer: {key_id: keyId, reviewer_id: reviewerId}}} =
    read<{native: {model_reviewer: {key_id: string; reviewer_id: string}}}>('host/source/model-reviewer.json');
  const privateKey = readFileSync(path(`host/source/${keyId}.pem`));
  return {keyId, reviewerId, sign: bytes => sign(null, bytes, privateKey)};
}
const fixtureInputs = options.inputTexts ?? ['alpha', 'bravo', 'charlie'].slice(0, count);
assert.equal(fixtureInputs.length, count);
assert.equal(new Set(fixtureInputs).size, count);
const fixtureRisk = new Map(fixtureInputs.map((text, index) =>
  [text, ['high', 'low', 'medium'][index % 3]]));
const batchInputs = ['alpha', 'bravo', 'charlie'];
if (['batch-model-answers', 'batch-model-claim-cut', 'batch-model-replay', 'cold-batch-answers', 'cold-batch-reopen',
  'cold-batch-replay', 'cold-batch-wait'].includes(phase)) {
  // The fixture detects resends by input text. Each Run needs its own input.
  for (const text of batchInputs) fixtureRisk.set(text, 'high');
}
if (options.secondModelScope) fixtureRisk.set('delta', 'low');
const modelStage = (id: string, inputs: readonly string[]) => ({id,
  inputs: acquired ? {source: {connector: 'crm/main', resource: 'r'}} : {},
  steps: [
    ...(acquired ? [{filter: 'id = id'}, {select: ['id', 'amount']}] : [
      {values: {schema: {id: {type: 'string', nullable: false}, text: {type: 'string', nullable: true}},
        rows: inputs.map((text, index) => ({id: String(index + 1), text}))}, as: 'input'}]),
    {assert_rows: {unique_by: ['id']}},
    {infer: {contract: acquired ? 'model-task:packed-acquired-risk.v1' : 'model-task:packed-risk.v1',
      key: 'id',
      input: {text: {field: acquired ? 'amount' : 'text'}},
      on_non_success: options.onNonSuccess ?? 'outcomes'}, as: 'captured'},
  ], results: {captured: {from: 'captured', fields: ['id', 'outcome', 'value']}}});
const unitId = options.modelUnitId ?? 'main';
const program = {version: 'actql/0.1', id: 'public-model-resume',
  stages: [modelStage(unitId, fixtureInputs), ...(options.secondModelScope ? [modelStage('second', ['delta'])] : [])],
  results: {answer: {from: {stage: unitId, result: 'captured'}},
    ...(options.secondModelScope ? {other: {from: {stage: 'second', result: 'captured'}}} : {})}};
if (options.composed) {
  const inputs = fixtureInputs.map((text, index) => {
    const second = `second-${text}`;
    const risk = options.readComposedOther ? ['medium', 'high', 'low'][index % 3] : fixtureRisk.get(text)!;
    fixtureRisk.set(second, risk);
    return second;
  });
  program.stages.push(modelStage('second', inputs));
  Object.assign(program.results, {other: {from: {stage: 'second', result: 'captured'}}});
}
// This database contains only the independently authored fixture rows.
const sourceDatabase = path('host/records.duckdb');
let sourceObservation: ReturnType<typeof observeTwoSourceProvider> | undefined;
if (acquired) {
  const {observeTwoSourceProvider} = await import(runtime.sourceObserver) as typeof import('./two-source-public-query.mjs');
  mkdirSync(path('host'), {recursive: true, mode: 0o700});
  const initialize = !existsSync(sourceDatabase);
  const duckdb = createRequire(runtime.duckdbPackage)('@duckdb/node-api');
  const {DuckDBInstance} = duckdb;
  if (initialize || options.changeSource) {
    const instance = await DuckDBInstance.create(sourceDatabase);
    const connection = await instance.connect();
    try {
      if (initialize) {
        await connection.run('CREATE TABLE records(id DOUBLE, amount VARCHAR)');
        for (const [index, text] of fixtureInputs.entries()) await connection.run(
          `INSERT INTO records VALUES (${index + 1}, '${text}')`);
      } else await connection.run("UPDATE records SET amount = 'changed-after-model-wait'");
    } finally { connection.closeSync(); instance.closeSync(); }
  }
  sourceObservation = observeTwoSourceProvider(duckdb, {source: sourceDatabase});
}

let run: Run | undefined;
let client: Client | undefined;
let host: Awaited<ReturnType<typeof openRemoteHost>> | undefined;
let localHost: Awaited<ReturnType<typeof openLocalHost>> | undefined;
let observer: Client | undefined;
let server: Server | undefined;
let provider: ReturnType<typeof packedInferHttpPeer> | undefined;
let metadataAccount: Buffer | undefined;
let deniedModelAccount: Buffer | undefined;
let deniedModelAccountReads = 0;
let answerAccountReads: number | undefined;
const observations: Observation[] = [];
let batchTerminalWaitFailure: unknown;
let projectSourceReport: {ref: ResultReference; inventory: unknown} | undefined;
const output = (value: object) => {
  const databases = journal?.databaseFiles(path('host'));
  save(`${phase}-result.json`, {...value, calls: calls().length,
    ...(options.projectModelPath !== undefined || phase === 'approve-crash-unknown' ? {pid: process.pid} : {}),
    observations, retainedModelReads, source: projectSource ?? sourceObservation?.snapshot(), projectFiles: projectSourceReport,
    databases,
    ...(journal === undefined ? {} : {journal: journal.counts(path('host'))}),
    ...(journal !== undefined && options.sourceCaptureReadAs !== undefined
      ? {sourceCaptureFilesOpened} : {}),
    ...(probeModelEvidenceReads ? {
      modelEvidenceFilesOpened: modelEvidenceOpenNames.length, modelEvidenceOpenNames,
    } : {}),
    ref: run?.ref ?? (existsSync(path('run.json')) ? read<RunReference>('run.json') : undefined)});
};
const crash = (boundary: string, detail: unknown, runId?: string) => {
  output({boundary, detail, runId});
  process.exit(77);
};
function savedBatchCheckpoints(database: DatabaseSync, references: RunReference[]): BatchCheckpoint[] {
  const find = originalSqlitePrepare.call(database, `SELECT json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
    FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`);
  return references.map(ref => {
    const wire = find.get(ref.runDefinitionCid)?.checkpoint;
    assert.equal(typeof wire, 'string');
    return JSON.parse(String(wire)) as BatchCheckpoint;
  });
}
function readBatchCheckpoints(references: RunReference[]): BatchCheckpoint[] {
  const database = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
  try {return savedBatchCheckpoints(database, references);}
  finally {database.close();}
}
let recoveryCommitRefusals = 0;
let refuseRecoveryRead = false;
const namespaceOperand = (value: unknown) =>
  typeof value === 'object' && value !== null && '?1' in value ? value['?1'] : value;
if (phase === 'refuse-stopped-settlement') {
  DatabaseSync.prototype.prepare = function(sql) {
    const statement = originalSqlitePrepare.call(this, sql);
    if (!sql.startsWith('INSERT INTO actql_records(')) return statement;
    const run = statement.run;
    statement.run = function(...args: unknown[]) {
      if (namespaceOperand(args[0]) === 'client_model_call_settlements') {
        log('recovery-order.jsonl', {event: 'stopped_settlement_write_refused'});
        throw new Error('FixtureStoppedModelSettlementWriteRefused');
      }
      return Reflect.apply(run, this, args);
    };
    return statement;
  };
}
if (firstSaved) {
  stopAfterCommittedModelSettlement({execute: originalSqliteExec, slot: 0, stop(_boundary, detail, runId) {
    firstSaved.resolve({runId, runDefinitionCid: detail.runDefinitionCid});
  }});
}
if (phase === 'immediate-crash-saved' || phase === 'approve-crash-saved' || phase === 'resume-crash-saved') {
  // Use the real pre-captured SQLite call. The ordinary Host configuration
  // has no Checkpoint hooks. A composed Run only stops after its overrun
  // settlement, allowing the other scope to establish its durable originals.
  stopAfterCommittedModelSettlement({execute: originalSqliteExec,
    accepts: () => options.usageOverflowInput === undefined || calls().at(-1)?.text === options.usageOverflowInput,
    stop: crash});
}
// A synchronous contender can time out before its result file exists.
// Keep only stage names, never payloads or identifiers, in the parent diagnostic.
function contenderStage(stage: 'opening' | 'opened' | 'submitting' | 'same-run' | 'failed' | 'closing') {
  if (phase === 'contending-open') process.stderr.write(`contender:${stage}\n`);
}
function checkContendingProcess() {
  const child = spawnSync(process.execPath, [fileURLToPath(import.meta.url)], {
    input: JSON.stringify({...options, phase: 'contending-open'}), encoding: 'utf8', timeout: 10_000,
  });
  const stages = child.stderr?.match(/^contender:(?:opening|opened|submitting|same-run|failed|closing)$/gmu);
  assert.equal(child.error, undefined, `Contender ${(child.error as NodeJS.ErrnoException | undefined)?.code} after ${stages?.join(', ') ?? 'startup'}`);
  assert.equal(child.status, 0, child.stderr);
  save('contending-process.json', {status: child.status});
}
if (phase === 'resume-cancelled-contended') {
  assert.match(options.previousGeneration ?? '', /^\d+$/u);
  const generation = BigInt(options.previousGeneration!) + 1n;
  let checkedContender = false;
  DatabaseSync.prototype.exec = function(sql) {
    const candidate = sql === 'COMMIT' && !checkedContender &&
      this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined &&
      this.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
    const result = originalSqliteExec.call(this, sql);
    if (candidate) {
      const run = JSON.parse(Buffer.from(candidate.body as Uint8Array).toString('utf8'));
      const wire = run.checkpoint === null ? null : JSON.parse(run.checkpoint).resume_intent;
      if (run.cancellation_head != null && typeof wire === 'string' && BigInt(JSON.parse(wire).generation) === generation) {
        checkedContender = true;
        const ref = read<RunReference>('run.json');
        const [claimed] = savedBatchCheckpoints(this, [ref]);
        assert.equal(claimed.resume_intent, wire);
        const claim = JSON.parse(wire);
        assert.equal(claim.state, 'claimed');
        assert.ok(Number(claim.lease_expires_ms) > Date.now());
        checkContendingProcess();
        // The child may observe the submission, but cannot replace or renew this claim.
        assert.deepEqual(savedBatchCheckpoints(this, [ref]), [claimed]);
        assert.ok(Number(claim.lease_expires_ms) > Date.now());
        save('takeover-claim.json', {claimant: claim.claimant, generation: claim.generation});
      }
    }
    return result;
  };
}
const withdrawSuccessfulStopAccount = phase === 'ordinary-model-stop' && options.withdrawAccountAfterSave === true;
let stopAccount: 'current' | 'saved' | 'withdrawn' | 'denied' | 'restored' = 'current';
if (phase === 'cancel-recovery-commit-refused' || withdrawSuccessfulStopAccount) {
  if (options.recoveryCommitMode === 'unreadable') {
    DatabaseSync.prototype.prepare = function(sql) {
      const statement = originalSqlitePrepare.call(this, sql);
      // Fault the bounded original body read, after the connection that
      // lost its COMMIT has been returned. Leave metadata and close intact.
      if (!sql.startsWith('SELECT body FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2') ||
          !sql.includes('revision = ?3 AND length(body) = ?4')) return statement;
      const iterate = statement.iterate;
      statement.iterate = function(...args: unknown[]) {
        if (refuseRecoveryRead && namespaceOperand(args[0]) === 'client_runs') {
          log('recovery-order.jsonl', {event: 'recovery_read_refused'});
          throw new Error('FixtureRecoveredModelFailureReadRefused');
        }
        return Reflect.apply(iterate, this, args);
      };
      return statement;
    };
  }
  DatabaseSync.prototype.exec = function(sql) {
    const successfulStopJournal = withdrawSuccessfulStopAccount &&
      this.location() === path('host/state/client.sqlite3');
    if (successfulStopJournal && stopAccount === 'saved' && sql === 'BEGIN IMMEDIATE') {
      const outcome = originalSqliteExec.call(this, sql);
      stopAccount = 'withdrawn';
      return outcome;
    }
    // The successful case lets the original Save and receipt observation
    // finish with their Account. The next Write must recheck its own Account.
    if (sql === 'COMMIT' &&
        (!withdrawSuccessfulStopAccount || successfulStopJournal && stopAccount === 'current') &&
        (options.recoveryCommitMode !== 'lost-after' || recoveryCommitRefusals === 0) &&
        this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined &&
        this.prepare(`SELECT 1 FROM actql_records WHERE namespace = 'client_submitted_intents'
          AND json_extract(json_extract(CAST(body AS TEXT), '$.run_state_key'), '$.status') = ?`)
          .get(withdrawSuccessfulStopAccount ? 'succeeded' : 'failed') !== undefined) {
      if (withdrawSuccessfulStopAccount) {
        const outcome = originalSqliteExec.call(this, sql);
        stopAccount = 'saved';
        return outcome;
      }
      const committed = options.recoveryCommitMode === 'lost-after';
      if (committed) originalSqliteExec.call(this, sql);
      log('recovery-order.jsonl', {event: committed ? 'recovery_commit_reply_lost' : 'recovery_commit_refused',
        attempt: ++recoveryCommitRefusals});
      throw new Error('FixtureRecoveredModelFailureCommitRefused');
    }
    return originalSqliteExec.call(this, sql);
  };
}
const observe = (name: string, detail: Observation['detail']) => {
  observations.push({name, detail});
  if (phase === 'batch-model-answers' && name === 'dispatch_cleanup_completed' && detail.ref) {
    const run = batchRunLabels.get(detail.ref.runDefinitionCid);
    if (run !== undefined) recordBatchStage(name, run);
  }
};
// Optional observation acceptance reuses this real public lifecycle. It does
// not replace the Model/Checkpoint fixtures or manufacture any Owner facts.
let telemetry: ReturnType<typeof createNodeHostObservability> | undefined, telemetryContext: TelemetryContext | undefined;
const hostRecords: {event: string; definition: unknown}[] = [];
const hostObservation = options.observeHost === true ? await openHostObservation() : undefined;
async function openHostObservation() {
  const module = runtime.httpHost.startsWith('file:')
    ? new URL('observation.mjs', runtime.httpHost).href : '@actql/local-node/observation';
  const {createHostObservationConnection} = await import(module) as typeof import('@actql/local-node/observation');
  return createHostObservationConnection({deliver(record) {
    hostRecords.push({event: record.event, definition: record.attributes['actql.run.definition_cid']});
  }});
}
if (options.observation !== undefined) {
  const {createNodeHostObservability} = await import(runtime.observation) as typeof import('@actql/otel-node');
  telemetry = createNodeHostObservability({endpoint: options.observation.endpoint,
    logs: {endpoint: `${options.observation.endpoint}/v1/logs`}});
  const {context, trace, ROOT_CONTEXT} = await import(runtime.contextApi) as typeof import('@opentelemetry/api');
  const {AsyncLocalStorageContextManager} = await import(runtime.contextManager) as {AsyncLocalStorageContextManager: new () => import('@opentelemetry/api').ContextManager};
  const manager = new AsyncLocalStorageContextManager().enable();
  assert.equal(context.setGlobalContextManager(manager), true);
  // This is application-owned ingress context, not an authorization claim.
  telemetryContext = {context, manager, parent: trace.setSpanContext(ROOT_CONTEXT,
    options.observation.parent)};
}
async function assertModelCheckpointAudience(summary: CheckpointSummary) {
  const endpoint = `https://127.0.0.1:${(server!.address() as AddressInfo).port}/`;
  const peer = {mode: 'remote', durability: 'durable', endpoint, token: modelMetadataOnlyPrincipal} as const;
  const connectionDenied = {code: 'ClientConnectionDenied', status: 403};
  await assert.rejects(connect(peer), connectionDenied);
  // The adopted peer borrows only its RunRead grant from the current Account.
  const account = read<{entries: {entry_id: string}[]}>('host/source/account.json');
  const entries = account.entries.filter(entry => entry.entry_id === modelMetadataReadPermission);
  assert.equal(entries.length, 1);
  metadataAccount = Buffer.from(JSON.stringify({...account, entries}));
  try {
    await using metadata = await connect(peer);
    await assert.rejects(metadata.checkpoints(), connectionDenied);
    assert.deepEqual((await metadata.checkpoints({checkpointId: summary.checkpointId})).items, []);
    await assert.rejects(metadata.reviewCheckpoint(summary), {code: 'CheckpointReviewDenied', status: 403});
  } finally {
    metadataAccount = undefined;
  }
  // The Owner's summary remains separate from the Review it can borrow.
  for (const field of ['reviewWire', 'slotWires', 'inputArtifactWire'] as const) {
    assert.equal((summary as CheckpointSummary & Partial<Record<typeof field, unknown>>)[field], undefined);
  }
}
const deadline = wallClockNow() + 20_000;
type BatchRun = 'A' | 'B' | 'C';
type BatchStage = 'checkpoint_observed' | 'answers_signed' | 'first_answer_reply' |
  'second_answer_reply' | 'status_observed' | 'terminal_observed' | 'dispatch_cleanup_completed' |
  PackedInferHttpEvent;
const batchRuns = ['A', 'B', 'C'] as const;
const batchRunLabels = new Map<string, BatchRun>();
const batchTimeline: {stage: BatchStage; remainingMs: number; run?: BatchRun}[] = [];
function recordBatchStage(stage: BatchStage, run?: BatchRun) {
  if (phase !== 'batch-model-answers') return;
  batchTimeline.push({stage, remainingMs: deadline - wallClockNow(), run});
}

async function until<T>(check: () => T | Promise<T>, {allowFailed = false} = {}): Promise<NonNullable<T>> {
  do {
    const value = await check();
    if (value) return value;
    if (!allowFailed && (await run?.status())?.status === 'failed') {
      throw new Error(`Unexpected failed Run: ${JSON.stringify(observations)}`);
    }
    await new Promise(resolve => setTimeout(resolve, 20));
  } while (wallClockNow() < deadline);
  throw new Error(`PublicModelBoundaryTimeout: ${JSON.stringify(observations.slice(-12))}`);
}
async function unknownRunRetained() {
  const state = await run!.status();
  if (state.status !== 'needs_reconciliation') return undefined;
  const database = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
  try {
    const {runDefinitionCid} = run!.ref;
    const retained = database.prepare(`SELECT record_key FROM actql_records
      WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_id') = ?
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(state.run_id, runDefinitionCid);
    assert.ok(retained, 'the public state belongs to the durable Run');
    const unresolved = database.prepare(`SELECT entry.record_key FROM actql_records AS entry
      LEFT JOIN actql_records AS settlement ON settlement.namespace = 'client_model_call_settlements'
        AND settlement.record_key = entry.record_key
      WHERE entry.namespace = 'client_model_call_originals' AND settlement.record_key IS NULL
        AND json_extract(CAST(entry.body AS TEXT), '$.request_scope_cid') = ?
        AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?`)
      .get(retained.record_key, runDefinitionCid);
    return unresolved === undefined ? undefined : state;
  } finally { database.close(); }
}
async function cancelWithCommitReplyLoss() {
  const before = await run!.status();
  const cancelRef = {...run!.ref, cancelId: 'model-commit-original-cancel',
    expectedRevision: before.control!.revision};
  save('cancel-ref.json', cancelRef);
  let lost = false;
  cancellationCommitFault = function(this: DatabaseSync, sql: string) {
    if (sql !== 'COMMIT' || lost) return originalSqliteExec.call(this, sql);
    if (this.location() !== path('host/state/client.sqlite3')) return originalSqliteExec.call(this, sql);
    const outcome = this.prepare(`SELECT 1 FROM actql_records
      WHERE namespace = 'client_cancellations' AND json_extract(CAST(body AS TEXT), '$.cancel_id') = ?`)
      .get(cancelRef.cancelId);
    // Fault the transaction containing the actual receipt.
    if (outcome != null) {
      lost = true;
      if (options.commitLoss === 'after') originalSqliteExec.call(this, sql);
      throw new Error('FixtureCancelCommitReplyLost');
    }
    return originalSqliteExec.call(this, sql);
  };
  try {
    await assert.rejects(run!.cancel({cancelId: cancelRef.cancelId,
      expectedRevision: cancelRef.expectedRevision}), error => {
      assert.equal((error as ErrorDetail).code, 'CancellationUnknown');
      assert.deepEqual((error as ErrorDetail).cancelRef, cancelRef);
      return true;
    });
    assert.equal(lost, true, 'the final original cancellation COMMIT was observed');
  } finally { cancellationCommitFault = undefined; }
  return cancelRef;
}
const injectedProviderFailure = options.providerReplyLoss === 'throw'
  ? new Error('Injected synchronous Model provider exception') : undefined;
// Load the observer before the writer starts its bounded HTTP call. Keep
// lookup, same-ref submission and observation inside the final response.
function openDirectObserver() {
  const child = spawn(process.execPath, [fileURLToPath(import.meta.url)], {
    stdio: ['pipe', 'ignore', 'inherit', 'ipc'], timeout: 10_000,
  });
  const ready = Promise.withResolvers<void>();
  const observed = Promise.withResolvers<void>();
  child.on('message', stage => {
    if (stage === 'opened') ready.resolve();
    if (stage === 'observed') observed.resolve();
  });
  const exited = once(child, 'exit');
  const wait = async (stage: Promise<void>) => {
    await Promise.race([stage, exited.then(() => assert.fail('Direct observer exited before its observation'))]);
  };
  child.stdin!.end(JSON.stringify({...options, phase: 'contending-open'}));
  return {
    ready: () => wait(ready.promise),
    async observe() {
      child.send('observe');
      await wait(observed.promise);
    },
    async finish() {
      if (child.connected) child.disconnect();
      const [status] = await exited;
      assert.equal(status, 0);
      save('contending-process.json', {status});
    },
  };
}
let directObserver: ReturnType<typeof openDirectObserver> | undefined;
async function observeFinalCall() {
  // Observe the writer while its final call is still in flight. The child
  // must not claim the Run or change any of its original attempts.
  const db = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
  try {
    const snapshot = () => db.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_runs', 'client_model_call_scopes', 'client_model_call_ordinals',
        'client_model_call_originals', 'client_model_call_settlements') ORDER BY namespace, record_key`).all();
    const before = snapshot();
    const rows = (name: string) => before.filter(row => row.namespace === name);
    assert.equal(rows('client_runs').length, 1);
    const owner = JSON.parse(Buffer.from(rows('client_runs')[0].body as Uint8Array).toString('utf8'));
    assert.equal(owner.dispatch_reserved, true);
    assert.equal(owner.physical_start_claimed, true);
    assert.equal(owner.checkpoint, null);
    assert.equal(rows('client_model_call_originals').length, 3);
    assert.equal(rows('client_model_call_settlements').length, 2);
    assert.ok(directObserver);
    await directObserver.observe();
    assert.ok(isDeepStrictEqual(snapshot(), before), 'The observer must not change the active writer');
  } finally {db.close();}
}
function modelProviderReply(text: string) {
  const risk = fixtureRisk.get(text);
  assert.ok(risk !== undefined, `The fixed input changed: ${text}`);
  assert.ok(!calls().some(value => value.text === text), `Duplicate physical send: ${text}`);
  log('provider-calls.jsonl', {text, phase});
  firstEntered?.resolve();
  if (options.providerReplyLoss === 'crash') crash('provider_response_lost', {text});
  if (injectedProviderFailure !== undefined) throw injectedProviderFailure;
  if (['approve-crash-unknown', 'immediate-crash-unknown'].includes(phase) &&
      text === (options.lostResponseInput ?? 'bravo')) {
    crash('provider_response_lost', {text});
  }
  const id = options.inputTexts === undefined ? `public-request-${text}` :
    `public-request-${fixtureInputs.indexOf(text)}`;
  return {id, risk, errorStatus: options.providerError?.input === text ? options.providerError.status : undefined,
    completionTokens: options.usageOverflow || options.usageOverflowInput === text ? 1000 : 2};
}

async function openAdoptedModelProvider() {
  const certPath = path('host.crt');
  const certificate = readFileSync(certPath);
  const endpointFile = path('adopted-model-endpoint.json');
  const retainedEndpoint = existsSync(endpointFile) ? read<string>('adopted-model-endpoint.json') : undefined;
  const reply = phase === 'resume-contended' ? async (text: string) => {
    const result = modelProviderReply(text);
    if (text === 'charlie') await observeFinalCall();
    return result;
  } : stopPeer === undefined ? modelProviderReply : async (text: string) => {
    const reply = modelProviderReply(text);
    if (queuedCancel && calls().length < (options.cancelAfterSaved ?? 1)) return reply;
    stopPeer.entered.resolve(performance.now());
    await stopPeer.release.promise;
    return reply;
  };
  provider = packedInferHttpPeer({key: readFileSync(path('host.key')), cert: certificate}, reply,
    {
      ...(acquired ? {model: 'packed-acquired-risk-model', instructions: acquiredModelInstructions} : {}),
      ...(phase === 'batch-model-answers' ? {observe: (text, stage) => {
        const run = batchRuns[batchInputs.indexOf(text)];
        if (run !== undefined) recordBatchStage(stage, run);
      }} : {}),
    });
  const peer = provider.server;
  if (phase === 'approve-host-close' && stopPeer !== undefined) {
    peer.prependOnceListener('request', (_request, response) => {
      response.once('close', () => stopPeer.returned.resolve({finished: response.writableFinished, at: performance.now()}));
    });
  }
  await new Promise<void>((resolve, reject) => {
    peer.once('error', reject);
    peer.listen(retainedEndpoint === undefined ? 0 : Number(new URL(retainedEndpoint).port), '127.0.0.1', resolve);
  });
  if (retainedEndpoint === undefined) {
    const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
    assert.ok(adopter, 'Adopted Model recovery needs the Native Model adopter');
    const endpoint = `https://localhost:${(peer.address() as AddressInfo).port}/v1/chat/completions`;
    const adoption = spawnSync(process.execPath, [adopter, modelHostDirectory, endpoint,
      transport === 'https' ? 'remote' : 'local', certPath, '--result-answer',
      `--base-environment=${runtime.environment}`,
      `--model-items=${count}`,
      ...(options.retainedEvidenceObjects === undefined ? [] : [
        `--retained-model-runs=${options.batches}`,
        `--retained-model-evidence-objects=${options.retainedEvidenceObjects}`,
      ]),
      ...(options.modelAuthorizationLimits === undefined ? [] :
        [`--model-authorization-limits=${JSON.stringify(options.modelAuthorizationLimits)}`]),
      ...(options.projectFiles ? ['--project-files'] : []),
      ...(options.projectWithDeclaredFile ? ['--project-with-declared-file'] : []),
      ...(options.immediate ? [] : ['--delegate-model']),
      ...(phase === 'preparation-delegate' ? ['--delegate-preparation'] : []),
      ...(options.modelMetadataPeer ? ['--model-metadata-peer'] : []),
      ...(options.secondModelScope ? ['--second-model-scope'] : []),
      ...(options.readComposedOther ? ['--result-other'] : []),
      ...(options.permitCancellation ? ['--allow-run-cancellation'] : []),
      ...(stopPeer === undefined && options.holdApprovalReply === undefined ? [] : ['--hold-provider']),
      ...(acquired ? [`--acquired-duckdb=${sourceDatabase}`, `--source-environment=${runtime.sourceEnvironment}`] : []),
      ...(options.sourceDeny ? ['--deny-acquired-source-read'] : []),
      ...(options.projectListingView === undefined ? [] : [`--project-listing-view=${options.projectListingView}`])],
    {stdio: 'inherit', timeout: 30000});
    assert.ifError(adoption.error);
    assert.equal(adoption.status, 0, 'Native Model adoption failed');
    if (!projectPolicyPreview) save('adopted-model-endpoint.json', endpoint);
  }
  setDefaultCACertificates([...getCACertificates('default'), certificate.toString('utf8')]);
}
async function closeConnection() {
  if (observer !== undefined) await observer.close();
  await client?.close();
  if (server !== undefined) {
    server.closeAllConnections();
    await new Promise<void>(resolve => server!.close(() => resolve()));
  }
  return (localHost ?? host)?.close();
}
const execute = async () => { try {
  const open = async () => {
  // The contender opens the same installed Host while the original process
  // still owns the Provider endpoint.
  if (phase !== 'contending-open' && provider === undefined) await openAdoptedModelProvider();
  const observation = telemetry?.connection ?? hostObservation;
  if (transport === 'https') {
    const authenticate = (header: string | undefined) => header === 'Bearer fixture-owner' ? owner :
      header === `Bearer ${modelMetadataOnlyPrincipal}` ? modelMetadataOnlyPrincipal : undefined;
    if (options.lookupAsAdoptedMetadata || options.sourceCaptureReadAs === 'foreign-principal') {
      const account = read<{entries: {entry_id: string}[]}>('host/source/account.json');
      const entries = account.entries.filter(entry => entry.entry_id === modelMetadataReadPermission);
      assert.equal(entries.length, 1);
      metadataAccount = Buffer.from(JSON.stringify({...account, entries}));
    }
    let opening = true;
    host = await openInstalledRemoteHttpHost({directory: path('host'), authenticate, observation,
      authorization: {principal: owner, connection: 'cli',
        realization: acquired ? 'duckdb-acquired' : 'source-free-values',
        currentAccount(principal) {
          if (principal === modelMetadataOnlyPrincipal) return metadataAccount;
          if (principal !== owner || (!opening && phase === 'refuse-accountless-answer')) return;
          if (answerAccountReads !== undefined &&
              ++answerAccountReads === (options.withdrawOnAnswerRead ?? 1)) {
            if (options.replaceAccount) {
              const wire = readFileSync(path('host/source/account.json'));
              const account = JSON.parse(wire.toString('utf8')) as {
                entries: {entry_id: string; connection: {any_of: string[]}}[];
              };
              const grant = account.entries.find(entry => entry.entry_id === 'model-resolve');
              assert.ok(grant);
              assert.deepEqual(grant.connection.any_of, ['cli']);
              grant.connection.any_of = ['sdk'];
              const replacement = Buffer.from(JSON.stringify(account));
              assert.equal(replacement.length, wire.length);
              assert.notDeepEqual(replacement, wire);
              return replacement;
            }
            stopAccount = 'withdrawn';
          }
          if (stopAccount === 'withdrawn' || stopAccount === 'denied') {
            stopAccount = 'denied';
            return;
          }
          if (deniedModelAccount !== undefined) {
            deniedModelAccountReads++;
            return deniedModelAccount;
          }
          return readFileSync(path('host/source/account.json'));
        },
        observe}});
    opening = false;
    const handler = host.handler;
    server = createServer({key: readFileSync(path('host.key')), cert: readFileSync(path('host.crt'))},
      queuedCancel === undefined ? handler : async (request, response) => {
        await holdModelCancellation(request, queuedCancel);
        return handler(request, response);
      });
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', durability: 'durable',
      endpoint: `https://127.0.0.1:${(server!.address() as AddressInfo).port}/`,
      token: options.lookupAsAdoptedMetadata || options.sourceCaptureReadAs === 'foreign-principal'
        ? modelMetadataOnlyPrincipal : 'fixture-owner',
      ...(telemetry === undefined ? {} : {traceContext: () => options.observation!.parent})});
  } else {
    const adoptProject = options.projectModelPath !== undefined &&
      (phase === 'wait' || phase === 'project-listing-refused' || projectPolicyPreview);
    const connectOptions = {mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: modelHostDirectory,
        observation, authorization: {observe},
        ...(adoptProject ? {restConnectors: {projectDirectory: root}} : {})}} as const;
    if (sharedObserver) {
      const localEntry = createRequire(new URL(import.meta.resolve(runtime.client))).resolve('@actql/local-node');
      const {openLocalHost}: typeof import('@actql/local-node') = await import(localEntry);
      localHost = await openLocalHost(connectOptions);
      client = await localHost.connect();
    } else {
      client = await connect(connectOptions);
    }
  }
  };
  contenderStage('opening');
  if (telemetryContext === undefined) await open();
  else await telemetryContext.context.with(telemetryContext.parent, open);
  contenderStage('opened');
  if (phase === 'resume-contended') {
    directObserver = openDirectObserver();
    await directObserver.ready();
  } else if (phase === 'contending-open' && options.previousGeneration === undefined) {
    const message = once(process, 'message');
    process.send!('opened');
    assert.equal((await message)[0], 'observe');
  }
  if (projectPolicyPreview) {
    // Use the actual Project's View CID from static Explain before adopting
    // the Host that will submit, sign and resume the Model Run.
    const explained = await client!.explain('SELECT path FROM LIST_FILES(files)', {format: 'sql'});
    const [listing, extra] = explained.context.items.filter(item => item.kind === 'source');
    assert.ok(listing && extra === undefined);
    assert.equal(listing.source_view.connector, 'files');
    assert.equal(listing.source_view.resource, 'files');
    assert.equal(listing.link_state, 'linked');
    await client!.close();
    client = undefined;
    output({listingView: listing.source_view.contract_cid});
    return;
  }
  if (options.projectFiles && options.projectModelPath === undefined) {
    const ref = phase === 'wait'
      ? (await client!.sql('SELECT path FROM LIST_FILES(files)')).ref
      : read<ResultReference>('file-result.json');
    if (phase === 'wait') save('file-result.json', ref);
    const inventory = await (await client!.attach(ref.run)).result(ref.resultName).all();
    assert.deepEqual(inventory, [{path: 'alpha'}]);
    projectSourceReport = {ref, inventory};
  }
  const signer = checkpointSigner();
  if (options.lookupAsAdoptedMetadata) {
    assert.ok(journal);
    const summary = read<CheckpointSummary>('model_invocation-summary.json');
    assert.deepEqual((await client!.checkpoints({checkpointId: summary.checkpointId})).items, []);
    const submission = read<SubmissionReference>('submission-ref.json');
    const writes = journal.writeCount(path('host'));
    sourceCaptureFilesOpened = 0;
    assert.ok(retainedModelReads);
    retainedModelReads.review = 0;
    retainedModelReads.model = 0;
    const refused = {code: 'ClientConnectionDenied'};
    await assert.rejects(client!.lookupSubmission(submission), refused);
    await assert.rejects(client!.lookupSubmission(submission), refused);
    const closeHost = await closeConnection();
    client = undefined;
    server = undefined;
    host = undefined;
    assert.deepEqual(closeHost, {pending: false});
    output({pid: process.pid, submissionLookupWrites: journal.writeCount(path('host')) - writes,
      sourceCaptureFilesOpened});
    return;
  }
  if (options.sourceCaptureReadAs !== undefined) {
    assert.ok(journal);
    if (options.sourceCaptureReadAs === 'foreign-principal') assert.equal(transport, 'https');
    const original = read<RunReference>('run.json');
    const submission = read<SubmissionReference>('submission-ref.json');
    const foreignScope = 'sha256:' + '0'.repeat(64);
    const scopeChanged = options.sourceCaptureReadAs === 'foreign-scope';
    const runRef = scopeChanged ? {...original, authorityScopeCid: foreignScope} : original;
    const submissionRef = scopeChanged
      ? {...submission, epoch: {...submission.epoch, authorityScopeCid: foreignScope}} : submission;
    const savedOriginals = () => {
      const database = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
      try {
        return {
          records: database.prepare(`SELECT * FROM actql_records
            WHERE namespace IN ('client_runs', 'client_submitted_intents', 'model_evidence_custody',
              'effect_review_custody', 'committed_result')
            ORDER BY namespace, record_key`).all(),
          reservations: database.prepare('SELECT * FROM actql_capacity ORDER BY namespace, reservation_key').all(),
        };
      } finally {database.close();}
    };
    const saved = savedOriginals();
    const writesBefore = journal.writeCount(path('host'));
    sourceCaptureFilesOpened = 0;
    const attempt = async (action: () => Promise<unknown>) => {
      try {await action(); return 'accepted';}
      catch (cause) {return (cause as ErrorDetail).code ?? (cause as ErrorDetail).message;}
    };
    const codes = {
      submission: await attempt(() => client!.lookupSubmission(submissionRef)),
      result: await attempt(async () => (await client!.attach(runRef)).result('answer').all()),
    };
    const writes = journal.writeCount(path('host')) - writesBefore;
    output({codes, writes});
    assert.equal(sourceCaptureFilesOpened, 0);
    assert.deepEqual(savedOriginals(), saved);
    assert.deepEqual(codes, {
      submission: 'ClientConnectionDenied',
      result: scopeChanged ? 'RunStateAccessDenied' : 'ClientConnectionDenied',
    });
    return;
  }
  if (phase === 'batch-model-answers' || phase === 'batch-model-claim-cut') {
    const runs: Run[] = [];
    for (const [index, id] of ['a', 'b', 'c'].entries()) {
      const submissionRef = client!.newSubmission({nonce: `batch-${id}`});
      const selected = await client!.run({...program, stages: [modelStage(unitId, [batchInputs[index]])]},
        {submissionRef});
      if (phase === 'batch-model-answers') batchRunLabels.set(selected.ref.runDefinitionCid, batchRuns[index]);
      await until(async () => (await selected.status()).status === 'waiting_checkpoint' || undefined);
      recordBatchStage('checkpoint_observed', batchRuns[index]);
      runs.push(selected);
    }
    const readPages = async () => {
      const first = await client!.checkpoints({limit: 2});
      assert.equal(first.items.length, 2);
      assert.ok(first.next);
      const second = await client!.checkpoints({after: first.next, limit: 2});
      assert.equal(second.items.length, 1);
      assert.equal(second.next, undefined);
      return [...first.items, ...second.items];
    };
    const summaries = await readPages();
    assert.deepEqual(await readPages(), summaries);
    const byRun = new Map(summaries.map(summary => [(summary.subject as RunSubject).runDefinitionCid, summary]));
    const selected = runs.map(value => byRun.get(value.ref.runDefinitionCid)!);
    assert.ok(selected.every(Boolean));
    const [a, b, c] = selected;
    const [approveA, approveB, rejectB, rejectC] = await Promise.all([
      signCheckpointAnswer(a, 'approved', signer),
      signCheckpointAnswer(b, 'approved', signer),
      signCheckpointAnswer(b, 'rejected', signer),
      signCheckpointAnswer(c, 'rejected', signer),
    ]);
    recordBatchStage('answers_signed');
    const references = runs.map(run => run.ref);
    const mixedAnswers = [approveA, {...approveA, checkpointCid: c.checkpointCid}, approveB];
    if (phase === 'batch-model-answers') {
      const retained = () => readBatchCheckpoints(references).map(saved => ({
        resolutionCid: saved.resolution_cid, intent: saved.resume_intent, verified: saved.verified_wire,
      }));
      const first = await client!.resolveCheckpoints(mixedAnswers);
      recordBatchStage('first_answer_reply');
      assert.deepEqual((await client!.checkpoints()).items, [c]);
      const before = retained();
      assert.ok(before[0].intent);
      assert.ok(before[1].intent);
      assert.notEqual(before[0].resolutionCid, before[1].resolutionCid);
      assert.equal(before[0].resolutionCid, first.results[0].resolutionCid);
      assert.equal(before[1].resolutionCid, first.results[2].resolutionCid);
      assert.deepEqual(before[2], {resolutionCid: null, intent: null, verified: null});
      for (const [index, answer] of [approveA, approveB].entries()) {
        assert.deepEqual(JSON.parse(before[index].verified!).resolution, JSON.parse(answer.resolutionWire));
      }
      const originalClaim = JSON.parse(before[0].intent);
      assert.equal(originalClaim.state, 'claimed');
      assert.equal(originalClaim.generation, '1');
      assert.equal(JSON.parse(before[1].intent).state, 'pending');
      const second = await client!.resolveCheckpoints([approveA, rejectB, rejectC]);
      recordBatchStage('second_answer_reply');
      const after = retained();
      assert.deepEqual(after.slice(0, 2), before.slice(0, 2));
      assert.equal(after[2].intent, null);
      assert.ok(after[2].resolutionCid);
      assert.equal(second.results[0].resolutionCid, before[0].resolutionCid);
      assert.equal(second.results[2].resolutionCid, after[2].resolutionCid);
      assert.deepEqual(JSON.parse(after[2].verified!).resolution, JSON.parse(rejectC.resolutionWire));
      assert.deepEqual((await client!.checkpoints()).items, []);
      const states = await Promise.all(runs.map(run => run.status()));
      recordBatchStage('status_observed');
      const statuses = states.map(state => state.status);
      const batchObservation = (observed: typeof states) => {
        // Capture only the last public states and the original saved evidence
        // before closing this host. No retry or provider operation is needed.
        const summaries = observed.map(state => ({
          status: state.status, revision: state.revision, physicalStop: state.control?.physical_stop,
        }));
        try {
          const database = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
          try {
            database.exec('BEGIN');
            const checkpoints = savedBatchCheckpoints(database, references);
            const slots = database.prepare(`SELECT json_extract(CAST(entry.body AS TEXT), '$.slot') AS slot,
                settlement.record_key IS NOT NULL AS settled,
                json_extract(CAST(settlement.body AS TEXT), '$.settled_at') AS settledAt
              FROM actql_records AS entry
              LEFT JOIN actql_records AS settlement ON settlement.namespace = 'client_model_call_settlements'
                AND settlement.record_key = entry.record_key
              WHERE entry.namespace = 'client_model_call_originals'
                AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?
              ORDER BY slot`);
            const originalState = database.prepare(`
              SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS state
              FROM actql_records
              WHERE namespace = 'client_submitted_intents'
                AND json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.run_definition_cid') = ?
            `);
            return summaries.map((summary, index) => {
              const saved = checkpoints[index];
              const claim = saved.resume_intent === null ? null : JSON.parse(saved.resume_intent);
              const wire = originalState.get(references[index].runDefinitionCid)?.state;
              const original: (typeof states)[number] | undefined = typeof wire === 'string' ? JSON.parse(wire) : undefined;
              return {...summary, claim: claim?.state, generation: claim?.generation,
                originalStatus: original?.status, originalRevision: original?.revision,
                originalPhysicalStop: original?.control?.physical_stop,
                leaseExpiresMs: claim?.lease_expires_ms,
                claimUnchanged: saved.resume_intent === after[index].intent,
                signatureUnchanged: saved.verified_wire === after[index].verified,
                resolutionUnchanged: saved.resolution_cid === after[index].resolutionCid,
                slots: slots.all(references[index].runDefinitionCid),
                sends: calls().filter(value => value.text === batchInputs[index]).length};
            });
          } finally {database.close();}
        } catch {return {states: summaries, snapshotUnavailable: true};}
      };
      const reconciliation = statuses.includes('needs_reconciliation') ? batchObservation(states) : undefined;
      const approvedTerminal = [];
      if (statuses[0] === 'resuming' && statuses[1] === 'resuming' && statuses[2] === 'cancelled') {
        const polled = states.slice();
        for (const [index, approved] of runs.slice(0, 2).entries()) {
          const pollStartedAt = wallClockNow();
          const terminal = await until(async () => {
            const state = await approved.status();
            polled[index] = state;
            if (state.status === 'failed' || state.status === 'needs_reconciliation' ||
                state.status === 'cancelled' ||
                (state.status === 'succeeded' && state.control?.physical_stop === 'confirmed')) return state;
          }).catch(error => {
            batchTerminalWaitFailure = {
              waitingFor: batchRuns[index],
              remainingAtWaitMs: deadline - pollStartedAt,
              remainingAtFailureMs: deadline - wallClockNow(),
              timeline: batchTimeline.slice(),
              original: batchObservation(polled),
            };
            throw error;
          });
          recordBatchStage('terminal_observed', batchRuns[index]);
          assert.equal(terminal.run_id, states[index].run_id);
          approvedTerminal.push({status: terminal.status, physicalStop: terminal.control?.physical_stop});
        }
      }
      output({first: first.results, second: second.results, statuses, references, reconciliation, approvedTerminal,
        batchTimeline});
      return;
    }
    save('batch-model-originals.json', {references, pending: c, answers: [approveA, approveB, rejectB, rejectC]});
    const journal = path('host/state/client.sqlite3');
    // A committed claim lets the next process read the original duplicate
    // without acquiring a second claim. Stop before its first physical call.
    batchApprovalCommitCut = function(this: DatabaseSync, sql) {
      const result = originalSqliteExec.call(this, sql);
      if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
      const [first, second, pending] = savedBatchCheckpoints(this, references);
      if (first.resume_intent === null || JSON.parse(first.resume_intent).state !== 'claimed') return result;
      for (const [saved, answer] of [[first, approveA], [second, approveB]] as const) {
        assert.ok(saved.resolution_cid && saved.verified_wire);
        assert.deepEqual(JSON.parse(saved.verified_wire).resolution, JSON.parse(answer.resolutionWire));
      }
      assert.notEqual(first.resolution_cid, second.resolution_cid);
      assert.ok(second.resume_intent);
      assert.equal(JSON.parse(second.resume_intent).state, 'pending');
      assert.equal(pending.resolution_cid, null);
      assert.equal(pending.resume_intent, null);
      assert.equal(calls().length, 0);
      crash('model-batch-original-claim-committed', {statuses: [first, second, pending].map(saved =>
        JSON.parse(saved.state).status)});
      return result;
    };
    await client!.resolveCheckpoints(mixedAnswers);
    assert.fail('Stop after the original batch and first claim commit, before the first Model call');
  }
  if (phase === 'batch-model-replay') {
    const {references, pending, answers: [approveA, approveB, rejectB, rejectC]} =
      read<{references: RunReference[]; pending: CheckpointSummary;
        answers: Awaited<ReturnType<typeof signCheckpointAnswer>>[]}>('batch-model-originals.json');
    const retained = () => readBatchCheckpoints(references);
    const before = retained();
    for (const [saved, answer] of [[before[0], approveA], [before[1], approveB]] as const) {
      assert.ok(saved.verified_wire);
      assert.deepEqual(JSON.parse(saved.verified_wire).resolution, JSON.parse(answer.resolutionWire));
    }
    assert.deepEqual((await client!.checkpoints()).items, [pending]);
    const invalid = await client!.resolveCheckpoints([{...approveA, checkpointCid: rejectC.checkpointCid}]);
    assert.deepEqual(retained(), before);
    assert.ok(before[0].resume_intent);
    const claim = JSON.parse(before[0].resume_intent);
    assert.equal(claim.state, 'claimed');
    assert.ok(Number(claim.lease_expires_ms) > Date.now());
    const second = await client!.resolveCheckpoints([approveA, rejectB, rejectC]);
    const after = retained();
    assert.deepEqual(after.slice(0, 2), before.slice(0, 2));
    assert.equal(after[2].resume_intent, null);
    assert.ok(after[2].verified_wire);
    assert.deepEqual(JSON.parse(after[2].verified_wire).resolution, JSON.parse(rejectC.resolutionWire));
    assert.equal(second.results[0].resolutionCid, before[0].resolution_cid);
    assert.equal(second.results[2].resolutionCid, after[2].resolution_cid);
    assert.deepEqual((await client!.checkpoints()).items, []);
    const statuses = await Promise.all(references.map(async ref => (await (await client!.attach(ref)).status()).status));
    assert.equal(calls().length, 0);
    output({invalid: invalid.results[0], second: second.results, statuses});
    return;
  }
  if (phase === 'foreign-model-answers') {
    const summary = read<CheckpointSummary>('model_invocation-summary.json');
    const ref = read<RunReference>('run.json');
    const selected = await client!.attach(ref);
    const before = await selected.status();
    const attempts = [];
    for (const label of ['Resolution', 'compatibility approval'] as const) {
      let signatures = 0;
      const answer = await signCheckpointAnswer(summary, 'approved', {...signer, sign: bytes => {
        signatures++;
        const foreign = signatures === (label === 'Resolution' ? 2 : 1);
        return foreign ? sign(null, bytes, keys.hostPrivate) : signer.sign(bytes);
      }});
      assert.equal(signatures, 2);
      const resolution = await client!.resolveCheckpoints([answer]);
      attempts.push({label, results: resolution.results});
      assert.equal(calls().length, 0);
    }
    for (const field of ['reviewProjectionCid', 'preparedInvocationCid'] as const) {
      const foreign = {...summary, [field]: cid({foreign: field})};
      const answer = await signCheckpointAnswer(foreign, 'approved', signer);
      const resolution = await client!.resolveCheckpoints([answer]);
      attempts.push({label: field, results: resolution.results});
      assert.equal(calls().length, 0);
    }
    const after = await selected.status();
    assert.deepEqual(after.control, before.control);
    output({ref, before: before.status, after: after.status, attempts});
    return;
  }
  if (phase === 'probe-expired-review') {
    const saved = await client!.attach(read<RunReference>('run.json'));
    const summary = read<CheckpointSummary>('model_invocation-summary.json');
    const state = await until(async () => {
      const observed = await saved.status();
      return observed.status === 'cancelled' ? observed : undefined;
    });
    const refusal = (code: string, httpStatus: number) => transport === 'https' ? {code, status: httpStatus} : {code};
    await assert.rejects(client!.reviewCheckpoint(summary), refusal('CheckpointReviewUnavailable', 410));
    await assert.rejects(client!.reviewCheckpoint('sha256:' + 'f'.repeat(64)), refusal('CheckpointReviewDenied', 403));
    output({runId: state.run_id, status: state.status, control: state.control,
      resultAvailable: state.result_available});
    return;
  }
  if (phase === 'probe-expired-source-model-approval') {
    const saved = await client!.attach(read<RunReference>('run.json'));
    const resolution = await client!.resolveCheckpoints(read<ResolveItem[]>('expired-model-signed.json'));
    const state = await until(async () => {
      const original = await saved.status();
      return original.status === 'cancelled' ? original : undefined;
    });
    output({runId: state.run_id, status: state.status, resolution});
    assert.equal(calls().length, 0);
    assert.notEqual(resolution.results[0].status, 'committed');
    return;
  }
  if (phase === 'withdraw-account-after-model-review') {
    assert.equal(transport, 'https');
    const original = read<CheckpointSummary>('model_invocation-summary.json');
    const {items} = await client!.checkpoints({checkpointId: original.checkpointId});
    assert.deepEqual(items, [original]);
    const review = await client!.reviewCheckpoint(original);
    assert.equal(new TextDecoder().decode(review.bytes), read<string>('original-model-review.json'));
    run = await client!.attach(read<RunReference>('run.json'));
    const before = await run.status();
    assert.equal(before.status, 'waiting_checkpoint');
    const signed = await signCheckpointAnswer(original, 'approved', signer);
    answerAccountReads = 0;
    try {
      await assert.rejects(client!.resolveCheckpoints([signed]), {code: 'CheckpointAnswerDenied', status: 403});
      assert.equal(answerAccountReads, options.withdrawOnAnswerRead ?? 1);
    } finally {
      answerAccountReads = undefined;
      stopAccount = 'restored';
    }
    const restored = await run.status();
    assert.deepEqual(restored, before);
    assert.deepEqual((await client!.checkpoints({checkpointId: original.checkpointId})).items, [original]);
    output({runId: restored.run_id, status: restored.status, checkpointCid: original.checkpointCid,
      reviewBytes: review.bytes.byteLength});
    return;
  }
  if (phase === 'deny-infer-after-model-review') {
    assert.equal(transport, 'https');
    const original = read<CheckpointSummary>('model_invocation-summary.json');
    run = await client!.attach(read<RunReference>('run.json'));
    const before = await run.status();
    assert.equal(before.status, 'waiting_checkpoint');
    assert.equal(before.checkpoint?.checkpoint_cid, original.checkpointCid);
    await client!.reviewCheckpoint(original);
    const approval = await signCheckpointAnswer(original, 'approved', signer);
    const account = read<{entries: {entry_id: string; outcome: string}[]}>('host/source/account.json');
    const originalGrant = account.entries.filter(entry => entry.entry_id === 'model-infer');
    assert.equal(originalGrant.length, 1);
    assert.equal(originalGrant[0].outcome, 'delegate');
    const entries = options.removeInferGrant
      ? account.entries.filter(entry => entry !== originalGrant[0])
      : account.entries.map(entry => entry === originalGrant[0] ? {...entry, outcome: 'deny'} : entry);
    deniedModelAccount = Buffer.from(JSON.stringify({...account, entries}));
    try {
      const resolution = await client!.resolveCheckpoints([approval]);
      const state = await until(async () => {
        const observed = await run!.status();
        return observed.status === 'failed' ? observed : undefined;
      }, {allowFailed: true});
      assert.deepEqual(resolution.results.map(result => result.status), ['committed']);
      assert.equal(state.run_id, before.run_id);
      assert.ok(deniedModelAccountReads > 0);
      output({runId: state.run_id, status: state.status, control: state.control,
        checkpointCid: original.checkpointCid, deniedModelAccountReads});
    } finally {
      deniedModelAccount = undefined;
    }
    return;
  }
  if (phase === 'refuse-accountless-answer') {
    assert.equal(transport, 'https');
    const summary = read<CheckpointSummary>('model_invocation-summary.json');
    await assert.rejects(client!.checkpoints(), {code: 'RunStateAccessDenied', status: 403});
    await assert.rejects(client!.reviewCheckpoint(summary), {code: 'CheckpointReviewDenied', status: 403});
    assert.throws(() => client!.newSubmission(), {code: 'SubmissionEpochUnavailable'});
    await assert.rejects(client!.run(program, {submissionRef: read<SubmissionReference>('submission-ref.json')}),
      {code: 'SubmissionEpochUnavailable'});
    assert.ok(options.accountlessAnswer);
    const signed = [await signCheckpointAnswer(summary, options.accountlessAnswer, signer)];
    await assert.rejects(client!.resolveCheckpoints(signed), {code: 'CheckpointAnswerDenied', status: 403});
    save('model_invocation-signed.json', signed);
    output({checkpointCid: summary.checkpointCid});
    return;
  }
  if (phase === 'answer-with-account') {
    const original = read<CheckpointSummary>('model_invocation-summary.json');
    const {items} = await client!.checkpoints({checkpointId: original.checkpointId});
    assert.deepEqual(items, [original]);
    const review = await client!.reviewCheckpoint(original);
    assert.equal(new TextDecoder().decode(review.bytes), read<string>('original-model-review.json'));
    const resolution = await client!.resolveCheckpoints(read<ResolveItem[]>('model_invocation-signed.json'));
    output({checkpointCid: original.checkpointCid, reviewBytes: review.bytes.byteLength, resolution});
    return;
  }
  if (phase === 'cold-batch-answers' || phase === 'cold-batch-wait') {
    const originals: {ref: RunReference; runId: string}[] = [];
    const inputs = phase === 'cold-batch-wait' ? batchInputs.slice(0, 2) : batchInputs;
    for (const [index, text] of inputs.entries()) {
      const submissionRef = client!.newSubmission({nonce: `cold-batch-${index}`});
      const run = await client!.run({...program, stages: [modelStage(unitId, [text])]}, {submissionRef});
      const waiting = await until(async () => {
        const state = await run.status();
        return state.status === 'waiting_checkpoint' ? state : undefined;
      });
      originals.push({ref: run.ref, runId: waiting.run_id});
    }
    const {items} = await client!.checkpoints();
    assert.equal(items.length, originals.length);
    save('cold-batch-runs.json', originals);
    if (phase === 'cold-batch-wait') {
      output({runs: originals});
      return;
    }
    const answers = await Promise.all(originals.map(({ref, runId}, index) => {
      const checkpoint = items.find(item => item.subject.kind === 'run_unit' &&
        item.subject.runDefinitionCid === ref.runDefinitionCid && item.subject.runId === runId);
      assert.ok(checkpoint);
      return signCheckpointAnswer(checkpoint, index < 2 ? 'approved' : 'rejected', signer);
    }));
    save('cold-batch-signed.json', answers);
    const journal = path('host/state/client.sqlite3');
    // The Host starts approved Work only after all items have returned their writes.
    batchApprovalCommitCut = function(this: DatabaseSync, sql) {
      const result = originalSqliteExec.call(this, sql);
      if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
      const find = originalSqlitePrepare.call(this, `SELECT json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
        FROM actql_records WHERE namespace = 'client_runs'
          AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`);
      const saved = originals.map(({ref}) => {
        const row = find.get(ref.runDefinitionCid);
        return typeof row?.checkpoint === 'string' ? JSON.parse(row.checkpoint) : undefined;
      });
      if (saved.some(checkpoint => checkpoint?.resolution_cid == null)) return result;
      const committed = saved.map((checkpoint, index) => {
        const answer = answers[index];
        assert.deepEqual(JSON.parse(checkpoint.verified_wire).resolution, JSON.parse(answer.resolutionWire));
        const status = JSON.parse(checkpoint.state).status;
        assert.equal(status, index < 2 ? 'resuming' : 'cancelled');
        if (index < 2) {
          assert.deepEqual(JSON.parse(checkpoint.resume_intent), {
            claimant: '', generation: '0', lease_expires_ms: '0', state: 'pending',
          });
        } else assert.equal(checkpoint.resume_intent, null);
        return {checkpointCid: answer.checkpointCid, resolutionCid: checkpoint.resolution_cid, status};
      });
      crash('model-batch-answers-committed', committed);
      return result;
    };
    await client!.resolveCheckpoints(answers);
    assert.fail('Stop after the last original batch answer commits and before handing off Model Work');
  }
  if (phase === 'probe-changed-request') {
    const [original] = read<{ref: RunReference; runId: string}[]>('cold-batch-runs.json');
    let code;
    let selectedRun: {ref: RunReference; runId: string} | undefined;
    try {
      const selected = await client!.attach(original.ref);
      const state = await selected.status();
      code = state.status;
      selectedRun = {ref: selected.ref, runId: state.run_id};
    } catch (cause) {code = (cause as ErrorDetail).code ?? (cause as ErrorDetail).message;}
    output({code, selectedRun});
    return;
  }
  if (phase === 'cold-batch-reopen' || phase === 'cold-batch-replay') {
    const originals = read<{ref: RunReference; runId: string}[]>('cold-batch-runs.json');
    const recovering = phase === 'cold-batch-reopen';
    if (recovering) assert.equal(calls().length, 0);
    const runs = [];
    for (const [index, original] of originals.entries()) {
      const selected = await client!.attach(original.ref);
      const observed = await selected.status();
      assert.equal(observed.run_id, original.runId);
      assert.equal(observed.status, index >= 2 ? 'cancelled' : recovering ? 'resuming' : 'succeeded');
      const reconciled = recovering && index < 2 ? await selected.reconcile() : observed;
      const terminal = reconciled.status === 'resuming' ?
        await selected.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)}) : reconciled;
      runs.push({ref: selected.ref, runId: terminal.run_id, status: terminal.status});
    }
    const resolution = recovering ? undefined : await client!.resolveCheckpoints(read<ResolveItem[]>('cold-batch-signed.json'));
    output({runs, resolution});
    return;
  }
  if (phase === 'preparation-switch-to-delegate' || phase === 'preparation-switched-cold') {
    const file = path('host/state/account.json');
    const journal = path('host/state/client.sqlite3');
    const submissionRef = phase === 'preparation-switch-to-delegate'
      ? client!.newSubmission({nonce: 'switch-to-delegate'})
      : read<SubmissionReference>('switch-submission.json');
    if (phase === 'preparation-switch-to-delegate') {
      save('switch-submission.json', submissionRef);
      const bytes = readFileSync(file);
      const account = JSON.parse(bytes.toString('utf8'));
      const grants = account.entries.filter((entry: {entry_id: string}) => entry.entry_id === 'compute-write');
      assert.equal(grants.length, 1);
      assert.equal(grants[0].outcome, 'allow');
      grants[0].outcome = 'delegate';
      let changed = false;
      preparationCommit = function(this: DatabaseSync, sql) {
        const result = originalSqliteExec.call(this, sql);
        if (changed || sql !== 'COMMIT' || this.location('main') !== journal) return result;
        if (!this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_submitted_intents'").get()) return result;
        assert.equal(this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs'").get(), undefined);
        writeFileSync(file, JSON.stringify(account));
        changed = true;
        return result;
      };
      try {
        const refusals: (string | undefined)[] = [];
        for (let attempt = 0; attempt < 2; attempt++) {
          await assert.rejects(client!.run(program, {submissionRef}), error => {
            const issue = error as ErrorDetail;
            assert.equal(issue.code, 'SubmissionUnknown');
            assert.equal(issue.cause?.code, 'ClientHostFailure');
            refusals.push(issue.cause?.code);
            return true;
          });
          assert.ok(changed);
          assert.equal(calls().length, 0);
          assert.ok(!observations.some(({name}) => name === 'physical_start_reserved'));
        }
        output({refusals});
      } finally {
        preparationCommit = undefined;
        writeFileSync(file, bytes);
      }
      return;
    }
    const receipt = await client!.lookupSubmission(submissionRef);
    assert.equal(receipt.kind, 'preparing');
    if (receipt.kind !== 'preparing') throw new Error('ExpectedPreparingIntent');
    assert.deepEqual(receipt.submissionRef, submissionRef);
    output({kind: receipt.kind});
    return;
  }
  if (phase === 'preparation-delegate') {
    const submissionRef = existsSync(path('delegated-submission.json'))
      ? read<SubmissionReference>('delegated-submission.json')
      : client!.newSubmission({nonce: 'delegated-model-preparation'});
    save('delegated-submission.json', submissionRef);
    if (transport === 'https') {
      const denied = (error: unknown) => {
        assert.equal((error as ErrorDetail).code, 'ClientRunStartDenied');
        assert.equal((error as {status?: number}).status, 403);
        assert.ok(getSubmissionInput(error));
        assert.equal(getSubmissionOutcome(error), undefined);
        assert.equal(getSubmissionAttempt(error), undefined);
        return true;
      };
      await assert.rejects(client!.run(program, {submissionRef}), denied);
      await assert.rejects(client!.run(program, {submissionRef}), denied);
      await assert.rejects(client!.lookupSubmission(submissionRef), {status: 403, code: 'ClientConnectionDenied'});
      await assert.rejects(client!.run(program, {requestId: 'delegated-model-name'}), denied);
      assert.deepEqual((await client!.checkpoints()).items, []);
      assert.equal(calls().length, 0);
      output({submissionRef});
      return;
    }
    await assert.rejects(client!.run(program, {submissionRef}), error => {
      assert.equal((error as ErrorDetail).code, 'SubmissionPreparationFailed');
      return true;
    });
    const receipt = await client!.lookupSubmission(submissionRef);
    assert.equal(receipt.kind, 'preparation_failed');
    if (receipt.kind !== 'preparation_failed') throw new Error('ExpectedPreparationRefusal');
    await assert.rejects(client!.run(program, {requestId: 'delegated-model-name'}), error => {
      assert.equal((error as ErrorDetail).code, 'SubmissionPreparationFailed');
      return true;
    });
    assert.deepEqual((await client!.checkpoints()).items, []);
    assert.equal(calls().length, 0);
    output({problem: receipt.problem.code});
    return;
  }
  if (phase === 'ordinary-model-stop' || phase === 'ordinary-model-stop-cold') {
    const signal = AbortSignal.timeout(15_000);
    const physicalStop = options.withdrawAccountAfterSave ? 'unknown' : 'confirmed';
    let expectedRevision: number;
    if (stopPeer !== undefined) {
      const submissionRef = client!.newSubmission({nonce: 'ordinary-model-stop'});
      const starting = client!.run(program, {submissionRef, signal});
      try {
        await Promise.race([stopPeer.entered.promise, starting.then(() =>
          assert.fail('The original submission finished before the held provider'))]);
        const admission = await client!.lookupSubmission(submissionRef, {signal});
        assert.equal(admission.kind, 'ready');
        const running = await client!.attach(admission.admission.ref, {signal});
        const before = await running.status({signal});
        assert.equal(before.status, 'running');
        assert.ok(before.control);
        assert.equal(before.control.physical_stop, 'unknown');
        expectedRevision = before.control.revision + (options.withdrawAccountAfterSave ? 0 : 1);
        stopPeer.release.resolve();
        run = await starting;
        assert.deepEqual(run.ref, running.ref);
        if (withdrawSuccessfulStopAccount) {
          assert.equal(stopAccount, 'denied');
          await assert.rejects(run.status({signal}), {code: 'ClientConnectionDenied'});
          stopAccount = 'restored';
        }
        save('run.json', run.ref);
        save('stop-revision.json', expectedRevision);
      } finally {
        stopPeer.release.resolve();
        await Promise.allSettled([starting]);
      }
    } else {
      run = await client!.attach(read<RunReference>('run.json'), {signal});
      expectedRevision = read<number>('stop-revision.json');
    }
    const state = await run.status({signal});
    assert.equal(state.status, 'succeeded');
    assert.equal(state.result_available, true);
    let control = state.control;
    if (options.withdrawAccountAfterSave) {
      // A saved success without a stop receipt may omit control from status.
      // Inspect projects the current control revision from the retained Run.
      assert.equal(state.control?.physical_stop ?? 'unknown', 'unknown');
      const inspected = (await run.inspect({signal})).run_state;
      assert.equal(inspected.run_id, state.run_id);
      assert.equal(inspected.status, 'succeeded');
      assert.equal(inspected.control_revision, expectedRevision);
      control = inspected.legacy_state?.control;
    }
    assert.deepEqual(control, {cancellation_requested: false, physical_stop: physicalStop, revision: expectedRevision});
    assert.deepEqual((await run.status({signal})).control, state.control);
    output({runId: state.run_id, control, rows: await run.result('answer').all({signal})});
    return;
  }
  if (phase === 'ordinary-owner-cancel') {
    run = await client!.run(program);
    // Publication may be visible before the physical stop increments control.
    const state = await until(async () => {
      const observed = await run!.status();
      return observed.control?.physical_stop === 'confirmed' ? observed : undefined;
    });
    assert.ok(state, 'The ordinary owner must receive a confirmed physical stop and its control revision');
    assert.equal(state.status, 'succeeded');
    const expectedRevision = state.control!.revision;
    const beforeCancel = observations.length;
    const intent = {cancelId: 'ordinary-terminal', expectedRevision};
    // Local accounts are adoption originals. Only the HTTPS callback can
    // withdraw the cancel entry for one invocation on the very same Run.
    if (transport === 'https' || !options.permitCancellation) {
      if (transport === 'https') {
        const account = read<{entries: {entry_id: string}[]}>('host/source/account.json');
        const entries = account.entries.filter(entry => entry.entry_id !== 'cancel');
        assert.equal(entries.length, account.entries.length - 1);
        deniedModelAccount = Buffer.from(JSON.stringify({...account, entries}));
      }
      try {
        const denied = await run.cancel(intent);
        assert.equal(denied.kind, 'refused');
        assert.equal(denied.reason, 'authorization');
        assert.equal(denied.guarantee, 'attempt_uncommitted_unconsumed');
        if (transport === 'https') assert.ok(deniedModelAccountReads > 0);
      } finally {
        deniedModelAccount = undefined;
      }
    }
    let cancellation = 'refused';
    if (options.permitCancellation) {
      const result = await run.cancel(intent);
      assert.equal(result.kind, 'already_satisfied');
      assert.equal(result.cancellation.kind, 'already_terminal');
      assert.equal(result.cancellation.revision, expectedRevision);
      assert.deepEqual(result.cancellation.cancelRef, {...run.ref, ...intent});
      assert.deepEqual(await run.lookupCancellation(result.cancellation.cancelRef),
        {kind: 'found', cancellation: result.cancellation});
      cancellation = result.cancellation.kind;
    }
    const after = await run.status();
    assert.equal(after.run_id, state.run_id);
    assert.equal(after.status, state.status);
    assert.deepEqual(after.control, state.control);
    assert.equal(observations.slice(beforeCancel).some(({name}) => name === 'physical_start_reserved'), false);
    output({status: state.status, cancellation});
    return;
  }
  const lookupOnly = options.attachOriginal === true || phase === 'lookup-cancel-commit-loss' ||
    phase === 'resume-cancelled-contended';
  if (!existsSync(path('submission-ref.json'))) {
    assert.equal(lookupOnly, false, 'original cancellation lookup must retain submission custody');
    save('submission-ref.json', client!.newSubmission({nonce: 'public-model-resume'}));
  }
  const submissionRef = read<SubmissionReference>('submission-ref.json');
  if (phase === 'probe-damaged-direct-model') {
    const receipt = await client!.lookupSubmission(submissionRef);
    assert.equal(receipt.kind, 'ready');
    assert.deepEqual(receipt.submissionRef, submissionRef);
    await assert.rejects(client!.attach(receipt.admission.ref), {code: 'RunStateAccessDenied'});
    output({submissionRef, admittedRef: receipt.admission.ref});
    return;
  }
  contenderStage('submitting');
  if (phase === 'contending-open' && options.previousGeneration === undefined) {
    const receipt = await client!.lookupSubmission(submissionRef);
    assert.equal(receipt.kind, 'ready');
    const observed = await client!.attach(receipt.admission.ref);
    assert.deepEqual(observed.ref, receipt.admission.ref);
    assert.equal((await observed.status()).status, 'running');
  }
  if (firstSaved && firstEntered) {
    const starting = client!.run(program, {submissionRef});
    try {
      await Promise.race([firstEntered.promise, starting.then(() =>
        assert.fail('The original Model call must have started'))]);
      const signal = AbortSignal.timeout(20_000);
      const expired = new Promise<never>((_, reject) =>
        signal.addEventListener('abort', () => reject(signal.reason), {once: true}));
      const admission = await client!.lookupSubmission(submissionRef, {signal});
      assert.equal(admission.kind, 'ready');
      run = await client!.attach(admission.admission.ref, {signal});
      const before = await run.status({signal});
      assert.equal(before.status, 'running');
      assert.equal(before.control?.physical_stop, 'unknown');
      save('run.json', run.ref);
      const saved = await Promise.race([firstSaved.promise, expired, starting.then(() =>
        assert.fail('The original submission finished before the first saved response'))]);
      assert.equal(saved.runId, before.run_id);
      assert.equal(saved.runDefinitionCid, run.ref.runDefinitionCid);
      const cancellation = await run.cancel({signal});
      assert.equal(cancellation.kind, 'accepted');
      assert.deepEqual((await starting).ref, run.ref);
      const state = await run.wait({until: 'terminal', signal});
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      output({runId: state.run_id, status: state.status, control: state.control, cancellation});
    } finally {
      await Promise.allSettled([starting]);
    }
    return;
  }
  if (options.projectModelPath !== undefined) {
    assert.ok(options.projectFiles);
    if (existsSync(path('run.json'))) {
      run = await client!.attach(read<RunReference>('run.json'));
    } else {
      const source = 'FROM LIST_FILES(files) ' + (options.largeListing ? '|> WHERE size_bytes > 0 ' : '') +
        '|> SELECT path AS id, path AS text ' +
        '|> ASSERT UNIQUE BY (id) ' +
        '|> INFER `model-task:packed-risk.v1` ITEM KEY (id) INPUT (text = text) KEEP (id) AS assessment ' +
        '|> SELECT id, assessment.outcome AS outcome, assessment.value AS value |> RESULT answer';
      if (phase === 'project-listing-refused' || phase === 'project-listing-refused-cold') {
        if (phase === 'project-listing-refused') {
          await assert.rejects(client!.run(source, {format: 'aql-text', submissionRef}),
            {code: 'SubmissionPreparationFailed'});
        }
        const receipt = await client!.lookupSubmission(submissionRef);
        assert.equal(receipt.kind, 'preparation_failed');
        if (receipt.kind !== 'preparation_failed') throw new Error('ExpectedPreparationRefusal');
        assert.deepEqual((await client!.checkpoints()).items, []);
        output({submissionRef, problem: receipt.problem.code});
        return;
      }
      run = await client!.run(source, {format: 'aql-text', submissionRef});
    }
  } else if (phase === 'settled-only-probe') {
    const original = await client!.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'ready');
    run = await client!.attach(original.admission.ref);
  } else if (phase === 'cancel-recovery-commit-refused' && options.recoveryRef !== undefined) {
    // A faulted recovery COMMIT fences this connection. Keep the exact
    // previously admitted Run, then observe it through a fresh connection.
    const ref = options.recoveryRef;
    run = await client!.attach(ref);
    assert.deepEqual(run.ref, ref);
    await assert.rejects(client!.run(program, {submissionRef}), error => {
      assert.equal(recoveryCommitRefusals, 1);
      assert.equal((error as ErrorDetail).code, 'SubmissionUnknown');
      assert.equal((error as ErrorDetail).cause?.code, 'ClientHostFailure');
      return true;
    });
    await closeConnection();
    await open();
    run = await client!.attach(ref);
    assert.deepEqual(run.ref, ref);
  } else run = lookupOnly ? await client!.attach(read<RunReference>('run.json')) : await client!.run(program, {submissionRef});
  if (existsSync(path('run.json'))) {
    const original = read<RunReference>('run.json');
    assert.deepEqual(run!.ref, original);
    contenderStage('same-run');
  } else if (phase !== 'contending-open') save('run.json', run!.ref);
  if (phase === 'contending-open') {
    // The parent is waiting for this child inside COMMIT or the final POST.
    // Terminal observation belongs after the parent has returned.
    const receipt = await client!.lookupSubmission(submissionRef);
    assert.equal(receipt.kind, 'ready');
    assert.deepEqual(receipt.admission.ref, run!.ref);
    const current = await run!.status();
    if (options.previousGeneration !== undefined) {
      assert.equal(current.status, 'resuming');
      assert.equal(current.control?.cancellation_requested, true);
    } else {
      assert.equal(current.status, 'running');
      assert.equal(current.result_available, false);
      assert.ok(!observations.some(({name}) => name === 'physical_start_reserved'));
    }
    output({runId: current.run_id, status: current.status});
    if (options.previousGeneration === undefined) process.send!('observed');
    return;
  }
  const recoverySignal = phase === 'reconcile-crashed'
    ? AbortSignal.timeout(Math.max(0, deadline - wallClockNow())) : undefined;
  if (recoverySignal) {
    const pending = await run.status({signal: recoverySignal});
    assert.equal(pending.status, 'resuming');
    const reconciled = await run.reconcile({signal: recoverySignal});
    assert.equal(reconciled.run_id, pending.run_id);
  }
  if (phase === 'reconcile-approved') {
    const pending = await run.status();
    assert.equal(pending.status, 'resuming');
    assert.equal(calls().length, 0);
    const reconciled = await run.reconcile();
    const terminal = reconciled.status === 'succeeded' ? reconciled :
      await run.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
    assert.equal(terminal.run_id, pending.run_id);
    assert.equal(terminal.status, 'succeeded');
    const rows = await run.result('answer').all();
    output({runId: terminal.run_id, status: terminal.status, rows, control: terminal.control});
    return;
  }
  if (phase === 'wait') {
    const expectedKind = 'model_invocation';
    const summary = await until(async () => (await client!.checkpoints()).items.find(item => item.kind === expectedKind));
    if (options.signBeforeExpiry) save('expired-model-signed.json', [await signCheckpointAnswer(summary, 'approved', signer)]);
    const reviewWire = new TextDecoder().decode((await client!.reviewCheckpoint(summary)).bytes);
    if (transport === 'https' && options.accountlessAnswer !== undefined) {
      save('original-model-review.json', reviewWire);
    }
    const review = JSON.parse(reviewWire);
    save(`${expectedKind}-summary.json`, summary);
    if (options.modelMetadataPeer) await assertModelCheckpointAudience(summary);
    assert.equal(calls().length, 0);
    assert.equal(typeof (summary.subject as RunSubject).runId, 'string');
    assert.ok((summary.subject as RunSubject).runId.length > 0);
    assert.equal((summary.subject as RunSubject).runDefinitionCid, run!.ref.runDefinitionCid);
    assert.equal(summary.requiredArtifact.type, 'model_invocation_scope');
    assert.deepEqual(summary.requirements, ['invocation_scope_approved']);
    assert.equal(review.displayed_scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
    assert.equal(review.displayed_scope.model_call_slot_cids.length, count);
    if (options.assertModelInputReleased) {
      await until(() => observations.find(value => value.name === 'dispatch_cleanup_completed' &&
        value.detail.ref?.runDefinitionCid === run!.ref.runDefinitionCid));
    }
    const state = await run!.status();
    assert.equal(state.run_id, (summary.subject as RunSubject).runId);
    if (options.expireWaitingModel !== undefined) {
      assert.ok(options.checkpointNowMs !== undefined);
      const originalRun = run!;
      const expiresAt = Date.parse(summary.expiresAt);
      const ttl = expiresAt - Date.parse(summary.createdAt);
      assert.equal(ttl, options.modelAuthorizationLimits?.checkpoint_ttl_ms);
      assert.ok(ttl > 2);
      const audit = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
      try {
        const reserved = audit.prepare(`SELECT reservation_key AS key, reserved_bytes AS bytes,
          reserved_objects AS objects FROM actql_capacity WHERE namespace = 'publication_payload'
          ORDER BY reservation_key`);
        const sourceKey = (checkpoint: CheckpointSummary) => {
          const sources = readRunSourceCustody(audit, (checkpoint.subject as RunSubject).runDefinitionCid);
          assert.equal(sources.length, 1);
          return sources[0]!;
        };
        const reservationKeys = (checkpoint: CheckpointSummary) => {
          const id = checkpoint.checkpointCid;
          return ['effect-review:' + id, sourceKey(checkpoint).reservationKey,
            'model-checkpoint:continuation:' + id].sort();
        };
        const custody = (checkpoint: CheckpointSummary) => {
          const id = checkpoint.checkpointCid;
          return audit.prepare(`SELECT record_key AS key, revision, hex(body) AS body FROM actql_records
            WHERE (namespace = 'effect_review_custody' AND record_key = ?) OR
            (namespace = 'model_evidence_custody' AND record_key IN (?, ?)) ORDER BY key`)
            .all(id, sourceKey(checkpoint).key, id + '/continuation');
        };
        const assertReservations = (...checkpoints: CheckpointSummary[]) => {
          const rows = reserved.all();
          assert.deepEqual(rows.map(row => row.key), checkpoints.flatMap(reservationKeys).sort());
          for (const {bytes, objects} of rows) {
            assert.equal(objects, 1);
            assert.ok(typeof bytes === 'number' && bytes > 0);
          }
          return rows;
        };
        const startWaiting = async (nonce: string, afterAdmission?: () => void) => {
          const next = await client!.run({...program, id: 'public-model-' + nonce},
            {submissionRef: client!.newSubmission({nonce})});
          afterAdmission?.();
          const checkpoint = await until(async () => (await client!.checkpoints()).items.find(item =>
            item.kind === 'model_invocation' && (item.subject as RunSubject).runDefinitionCid === next.ref.runDefinitionCid));
          assert.equal(custody(checkpoint).length, 3);
          return {next, checkpoint};
        };
        if (options.expireCancelledModel) {
          const cancel = async (next: typeof originalRun, checkpoint: CheckpointSummary) => {
            const cancellation = await cancelPausedModelRun(next, deadline);
            const closed = await next.status();
            assert.equal(closed.run_id, (checkpoint.subject as RunSubject).runId);
            assert.equal(closed.status, 'cancelled');
            assert.equal(closed.control?.physical_stop, 'confirmed');
            assert.equal(closed.control?.cancellation_requested, true);
            assert.equal(closed.result_available, false);
            const id = checkpoint.checkpointCid;
            assert.deepEqual(custody(checkpoint).map(row => row.key), [id, id + '/continuation']);
            const held = reserved.all().filter(row => reservationKeys(checkpoint).includes(String(row.key)));
            assert.deepEqual(held.map(row => row.key), ['effect-review:' + id, 'model-checkpoint:continuation:' + id]);
            assert(held.every(row => row.objects === 1 && typeof row.bytes === 'number' && row.bytes > 0));
            return {next, checkpoint, cancellation, closed, held};
          };
          const first = await cancel(originalRun, summary);
          const secondWaiting = await startWaiting('cancelled-expiry-reconcile');
          const second = await cancel(secondWaiting.next, secondWaiting.checkpoint);
          const thirdWaiting = await startWaiting('cancelled-expiry-submission');
          const third = await cancel(thirdWaiting.next, thirdWaiting.checkpoint);
          assert.deepEqual(reserved.all().map(row => row.key),
            [first, second, third].flatMap(item => item.held.map(row => row.key)).sort());
          mock.timers.setTime(expiresAt - Math.floor(ttl / 2));
          const sibling = await startWaiting('cancelled-expiry-live');
          const siblingCustody = custody(sibling.checkpoint);
          const siblingReservations = reserved.all()
            .filter(row => reservationKeys(sibling.checkpoint).includes(String(row.key)));
          assert.equal(siblingReservations.length, 3);
          mock.timers.setTime(expiresAt);
          const observed = options.expireWaitingModel === 'status' ? await originalRun.status() :
            await originalRun.wait({until: 'terminal', signal: AbortSignal.timeout(5000)});
          assert.deepEqual(observed, first.closed);
          assert.deepEqual(custody(summary), []);
          assert.equal(custody(second.checkpoint).length, 2);
          assert.equal(custody(third.checkpoint).length, 2);
          assert.deepEqual(await second.next.reconcile(), second.closed);
          assert.deepEqual(custody(second.checkpoint), []);
          assert.equal(custody(third.checkpoint).length, 2);
          const admitted = await startWaiting('cancelled-expiry-next',
            () => assert.deepEqual(custody(third.checkpoint), []));
          assert.deepEqual(custody(sibling.checkpoint), siblingCustody);
          const remaining = assertReservations(sibling.checkpoint, admitted.checkpoint);
          assert.deepEqual(remaining.filter(row => reservationKeys(sibling.checkpoint).includes(String(row.key))),
            siblingReservations);
          for (const item of [first, second, third]) {
            assert.deepEqual(await item.next.status(), item.closed);
            const recovered = await item.next.lookupCancellation(item.cancellation.cancelRef);
            assert.deepEqual(recovered, {kind: 'found', cancellation: item.cancellation});
          }
          assert.equal(calls().length, 0);
          output({status: 'cancelled', cancelledReviews: 3, remaining, modelCalls: calls().length});
          return;
        }
        assert.equal(state.status, 'waiting_checkpoint');
        const sourceHeld = assertReservations(summary);
        assert.equal(custody(summary).length, 3);
        mock.timers.setTime(expiresAt - Math.floor(ttl / 2));
        const sibling = await startWaiting('expiry-sibling');
        const siblingCustody = custody(sibling.checkpoint);
        const before = assertReservations(summary, sibling.checkpoint);

        mock.timers.setTime(expiresAt);
        if (transport === 'https') {
          const account = read<{entries: {entry_id: string}[]}>('host/source/account.json');
          const entries = account.entries.filter(entry => entry.entry_id !== 'read-run');
          assert.equal(entries.length, account.entries.length - 1);
          deniedModelAccount = Buffer.from(JSON.stringify({...account, entries}));
          try {
            await assert.rejects(originalRun.status(), {code: 'ClientConnectionDenied', status: 403});
            assert.equal(custody(summary).length, 3);
            assert.deepEqual(assertReservations(summary, sibling.checkpoint), before);
          } finally {deniedModelAccount = undefined;}
        }
        const closed = options.expireWaitingModel === 'status' ? await originalRun.status() :
          await originalRun.wait({until: 'terminal', signal: AbortSignal.timeout(5000)});
        assert.equal(closed.run_id, state.run_id);
        assert.equal(closed.status, 'cancelled');
        assert.equal(closed.control?.physical_stop, 'confirmed');
        assert.equal(closed.result_available, false);
        assert.deepEqual(custody(summary), []);
        assert.deepEqual(assertReservations(sibling.checkpoint),
          before.filter(row => reservationKeys(sibling.checkpoint).includes(String(row.key))));
        assert.deepEqual(custody(sibling.checkpoint), siblingCustody);
        assert.equal((await sibling.next.status()).status, 'waiting_checkpoint');
        assert.deepEqual(await originalRun.status(), closed);

        // The next submission must reclaim the now-expired sibling before
        // acquiring its own reservation, without a read of that sibling.
        mock.timers.setTime(Date.parse(sibling.checkpoint.expiresAt));
        assert.deepEqual(custody(sibling.checkpoint), siblingCustody);
        const third = await startWaiting('expiry-next', () => assert.deepEqual(custody(sibling.checkpoint), []));
        const finalReservations = assertReservations(third.checkpoint);
        assert.deepEqual(custody(sibling.checkpoint), []);
        assert.equal((await sibling.next.status()).status, 'cancelled');
        if (options.expireWaitingModel === 'status') {
          // Reconcile is the first operation against the third Run after
          // its deadline. It must close that exact Run through the same path.
          mock.timers.setTime(Date.parse(third.checkpoint.expiresAt));
          const reconciled = await third.next.reconcile();
          assert.equal(reconciled.run_id, (third.checkpoint.subject as RunSubject).runId);
          assert.equal(reconciled.status, 'cancelled');
          assert.equal(reconciled.control?.physical_stop, 'confirmed');
          assert.equal(reconciled.result_available, false);
          assert.deepEqual(custody(third.checkpoint), []);
          assertReservations();
        }
        assert.equal(calls().length, 0);
        output({runId: closed.run_id, status: closed.status, control: closed.control, sourceHeld, finalReservations});
        return;
      } finally {audit.close();}
    }
    if (options.finishWaitingModel !== undefined) {
      assert.equal(state.status, 'waiting_checkpoint');
      const audit = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
      try {
        const sources = readRunSourceCustody(audit, (summary.subject as RunSubject).runDefinitionCid);
        assert.equal(sources.length, 1);
        const {key, reservationKey} = sources[0]!;
        const holding = audit.prepare(`SELECT length(body) AS bytes FROM actql_records
          WHERE namespace = 'model_evidence_custody' AND record_key = ?`);
        const reservation = audit.prepare(`SELECT reserved_bytes AS bytes, reserved_objects AS objects
          FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?`);
        const original = holding.get(key);
        assert.ok(typeof original?.bytes === 'number' && original.bytes > 0);
        assert.deepEqual({...reservation.get(reservationKey)}, {bytes: original.bytes, objects: 1});
        const expiresAt = Date.parse(summary.expiresAt);
        const uses = audit.prepare(`SELECT count(*) AS uses FROM actql_records
          WHERE namespace GLOB 'native-credential-use:*'`);
        const marker = audit.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'expired_checkpoint_review' AND record_key = ?`);
        const proofSignatures = new Set<string>();
        const signed = await signCheckpointAnswer(summary, 'approved', {
          ...signer, sign: async bytes => {
            const signature = await signer.sign(bytes);
            assert.ok(signature instanceof Uint8Array);
            proofSignatures.add(Buffer.from(signature).toString('base64'));
            return signature;
          },
        });
        if (options.finishWaitingModel !== 'cancel') {
          assert.equal(expiresAt - Date.parse(summary.createdAt), options.modelAuthorizationLimits?.checkpoint_ttl_ms);
          const foreign = await signCheckpointAnswer(summary, 'approved', {
            ...signer, sign: bytes => sign(null, bytes, keys.hostPrivate),
          });
          await new Promise(resolve => setTimeout(resolve, Math.max(0, expiresAt - wallClockNow() + 1)));
          assert.ok(wallClockNow() >= expiresAt);
          const originalUses = uses.get()?.uses;
          assert.equal(typeof originalUses, 'number');
          const savedRun = audit.prepare("SELECT revision, hex(body) AS body FROM actql_records WHERE namespace = 'client_runs'");
          const originalRunRow = savedRun.get();
          const assertWaitingIntact = () => {
            assert.deepEqual(savedRun.get(), originalRunRow);
            assert.deepEqual(holding.get(key), original);
            assert.deepEqual({...reservation.get(reservationKey)}, {bytes: original.bytes, objects: 1});
            assert.equal(uses.get()?.uses, originalUses);
            assert.equal(marker.get(summary.checkpointCid), undefined);
            assert.equal(calls().length, 0);
          };
          const refused = await client!.resolveCheckpoints([foreign]);
          assert.deepEqual(refused.results, [{
            checkpointCid: summary.checkpointCid, status: 'invalid', reason: 'ResolutionAuthenticationFailed',
          }]);
          assertWaitingIntact();

          // Let Node verify the original proofs, then move only the clock
          // back before the original Journal Write takes its time sample.
          const verify = crypto.verify;
          const observedProofs = new Set<string>();
          assert.equal(proofSignatures.size, 2);
          mock.timers.enable({apis: ['Date'], now: wallClockNow()});
          crypto.verify = ((...args: unknown[]) => {
            const result = Reflect.apply(verify, crypto, args);
            const proof = args[3];
            if (result === true && proof instanceof Uint8Array) {
              const signature = Buffer.from(proof).toString('base64');
              if (proofSignatures.has(signature)) {
                observedProofs.add(signature);
              }
            }
            return result;
          }) as typeof crypto.verify;
          syncBuiltinESMExports();
          let rolledBack = false;
          expiredAnswerWriteFault = function(this: DatabaseSync, sql: string) {
            const outcome = originalSqliteExec.call(this, sql);
            if (!rolledBack && sql === 'BEGIN IMMEDIATE' &&
                this.location() === path('host/state/client.sqlite3') &&
                observedProofs.size === proofSignatures.size) {
              rolledBack = true;
              mock.timers.setTime(expiresAt - 1);
            }
            return outcome;
          };
          try {
            await assert.rejects(client!.resolveCheckpoints([signed]), {code: 'ResolutionUnknown'});
            assert.deepEqual(observedProofs, proofSignatures);
            assert.equal(rolledBack, true);
          } finally {
            expiredAnswerWriteFault = undefined;
            crypto.verify = verify;
            syncBuiltinESMExports();
            mock.timers.reset();
          }
          assertWaitingIntact();
          const resolution = await client!.resolveCheckpoints([signed]);
          assert.deepEqual(resolution.results, [{
            checkpointCid: summary.checkpointCid, status: 'expired', reason: 'CheckpointExpired',
          }]);
          assert.equal(uses.get()?.uses, originalUses);
          assert.deepEqual({...marker.get(summary.checkpointCid)},
            {revision: 0, body: 'expired\n' + summary.checkpointId});
        }
        const cancellation = options.finishWaitingModel === 'cancel'
          ? await cancelPausedModelRun(run!, deadline)
          : undefined;
        const closed = await until(async () => {
          const observed = await run!.status();
          return observed.status === 'cancelled' ? observed : undefined;
        });
        assert.equal(closed.run_id, state.run_id);
        await until(() => holding.get(key) === undefined && reservation.get(reservationKey) === undefined);
        if (options.finishWaitingModel === 'cancel') {
          const cancelledUses = uses.get()?.uses;
          await new Promise(resolve => setTimeout(resolve, Math.max(0, expiresAt - wallClockNow() + 1)));
          const refused = await client!.resolveCheckpoints([signed]);
          assert.deepEqual(refused.results, [{
            checkpointCid: summary.checkpointCid, status: 'invalid', reason: 'InvalidResolution',
          }]);
          assert.deepEqual(await run!.status(), closed);
          assert.equal(uses.get()?.uses, cancelledUses);
          assert.deepEqual({...marker.get(summary.checkpointCid)}, {
            revision: 0, body: 'expired\n' + summary.checkpointId,
          });
          assert.equal(holding.get(key), undefined);
          assert.equal(reservation.get(reservationKey), undefined);
        }
        output({runId: closed.run_id, status: closed.status, control: closed.control,
          checkpointCid: summary.checkpointCid, resultAvailable: closed.result_available,
          sourceCaptureReleased: true, cancellation});
        return;
      } finally {audit.close();}
    }
    output({...(options.modelMetadataPeer ? {pid: process.pid} : {}), summary, review, runId: state.run_id, status: state.status});
  } else {
    let observedRun: Run | undefined;
    let observedBefore: Awaited<ReturnType<Run['status']>> | undefined;
    if (sharedObserver) {
      assert.ok(localHost && run);
      observer = await localHost.connect();
      observedRun = await observer.attach(run.ref);
      observedBefore = await observedRun.status();
      assert.notEqual(observer, client);
      assert.deepEqual(observedRun.ref, run.ref);
      assert.equal(observedBefore.status, 'waiting_checkpoint');
      assert.equal(observedBefore.result_available, false);
    }
    let resolution: Awaited<ReturnType<Client['resolveCheckpoints']>> | undefined;
    let cancellationRecovery: {cancelRef: CancelRef; first?: unknown; second?: unknown; unknownCode?: string} | undefined;
    if (phase === 'approve-deferred') {
      assert.ok(run);
      const summary = read<CheckpointSummary>('model_invocation-summary.json');
      const signed = [await signCheckpointAnswer(summary, 'approved', signer)];
      save('model_invocation-signed.json', signed);
      output({runId: (summary.subject as RunSubject).runId, checkpointCid: summary.checkpointCid});
      const {stopAfterCommittedEffectApproval} = await import('./committed-effect-approval.fixture.mjs');
      stopAfterCommittedEffectApproval(path('host'), run.ref.runDefinitionCid);
      await client!.resolveCheckpoints(signed);
      assert.fail('The approval must be committed before this Host hands off Model Work');
    } else if (phase === 'approve-crash-saved' && transport === 'local') {
      const summary = read<CheckpointSummary>('model_invocation-summary.json');
      const signed = [await signCheckpointAnswer(summary, 'approved', signer)];
      // The first settlement can commit before resolveCheckpoints returns.
      save('model_invocation-signed.json', signed);
      resolution = await client!.resolveCheckpoints(signed);
      assert.equal(resolution.results[0].status, 'committed');
    } else if (phase.startsWith('approve') || phase === 'reject') {
      const kind = 'model_invocation';
      const summary = read<CheckpointSummary>(`${kind}-summary.json`);
      resolution = await client!.resolveCheckpoints([{checkpoint: summary,
        decision: phase === 'reject' ? 'rejected' : 'approved'}], {signer});
      save(`${kind}-signed.json`, resolution.signed);
      assert.equal(resolution.results[0].status, 'committed');
    } else if (phase === 'duplicate' || phase === 'resume-approved-again') {
      resolution = await client!.resolveCheckpoints(read<ResolveItem[]>('model_invocation-signed.json'));
    } else if (phase === 'cancel' || phase === 'cancel-unknown-during-lease') {
      if (phase === 'cancel' && transport === 'https') {
        const state = await run!.status();
        const endpoint = `https://127.0.0.1:${(server!.address() as AddressInfo).port}/actql/client/0.1/cancel`;
        const connection = {mode: 'remote', owner: 'remote', runners: [], consentRefs: []};
        for (const [token, context] of [['fixture-metadata-only', connection],
          ['fixture-owner', {...connection, workspaceId: 'unbound-workspace'}]] as const) {
          const response: Response = await fetch(endpoint, {method: 'POST',
            headers: {authorization: `Bearer ${token}`, 'content-type': 'application/json'},
            body: JSON.stringify({connection: context, ref: run!.ref, cancelId: 'foreign-cancel',
              expectedRevision: state.control!.revision, attemptRef: {operation: 'cancel', attemptId: 'foreign-attempt'}})});
          assert.equal(response.status, 403);
          assert.deepEqual(await response.json(), {code: 'ClientConnectionDenied'});
        }
        assert.equal((await run!.status()).control!.cancellation_requested, false);
      }
      await run!.cancel();
    }
    else if (phase === 'cancel-commit-loss' || phase === 'lookup-cancel-commit-loss' ||
        phase === 'cancel-source-commit-loss-exit') {
      const cancelRef = phase === 'lookup-cancel-commit-loss'
        ? read<CancelRef>('cancel-ref.json') : await cancelWithCommitReplyLoss();
      if (phase === 'cancel-source-commit-loss-exit') {
        assert.equal(options.commitLoss, 'after');
        const summary = read<CheckpointSummary>('model_invocation-summary.json');
        crash('model-cancellation-commit-reply-lost', {
          cancelRef, unknownCode: 'CancellationUnknown', pid: process.pid,
        }, (summary.subject as RunSubject).runId);
      }
      if (phase === 'cancel-commit-loss') {
        // A lost COMMIT fences this Journal. Reconnect to the same Host before lookup.
        const ref = run!.ref;
        await closeConnection();
        await open();
        run = await client!.attach(ref);
        assert.deepEqual(run.ref, ref);
      }
      const first = await run!.lookupCancellation(cancelRef);
      const second = await run!.lookupCancellation(cancelRef);
      assert.deepEqual(second, first);
      cancellationRecovery = {cancelRef, first, second,
        ...(phase === 'cancel-commit-loss' ? {unknownCode: 'CancellationUnknown'} : {})};
      if (options.expectedModelUnknown || options.providerReplyLoss) await until(unknownRunRetained);
      else if (phase === 'cancel-commit-loss' && options.commitLoss === 'after') await until(async () => {
        const state = await run!.status();
        return state.status === 'cancelled' ? state : undefined;
      });
    }
    if (phase === 'cancel-recovery-commit-refused') {
      await until(() => recoveryCommitRefusals > 0, {allowFailed: true});
      // Use the durable revision to submit the public control even if a
      // status request would first retry the faulted recovery cleanup.
      const database = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
      let expectedRevision;
      try {
        const row = database.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'client_runs'").get();
        assert.ok(row);
        assert.equal(JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')).cancellation_head, null);
        expectedRevision = Number(row.revision);
      } finally { database.close(); }
      log('recovery-order.jsonl', {event: 'cancellation_requested', expectedRevision});
      if (options.recoveryCommitMode === 'unreadable') {
        refuseRecoveryRead = true;
        try {
          await assert.rejects(run!.cancel({expectedRevision}), {code: 'CancellationUnknown'});
          await assert.rejects(run!.status(), {code: 'RunStateObservationUnavailable'});
          output({cancellationRefused: true, statusRefused: true});
        } finally {
          refuseRecoveryRead = false;
        }
      } else {
        const cancellation = await run!.cancel({expectedRevision});
        log('recovery-order.jsonl', {event: 'cancellation_returned', cancellation});
        if (options.recoveryCommitMode === undefined) {
          assert.equal(cancellation.kind, 'accepted');
          if (options.deferObservationToCli) {
            output({cancellation});
            return;
          }
          const first = await run!.status();
          const journal = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
          try {
            const head = journal.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_runs'").get();
            const saved = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'client_submitted_intents'").get();
            assert.ok(head && saved);
            const state = JSON.parse(JSON.parse(Buffer.from(saved.body as Uint8Array).toString('utf8')).run_state_key);
            log('recovery-order.jsonl', {event: 'first_status', status: first.status, revision: first.control?.revision,
              saved: state.status, storedRevision: head.revision});
            assert.equal(state.status, 'cancelled');
            assert.equal(state.control.revision, head.revision);
            assert.equal(first.status, state.status);
            assert.deepEqual(first.control, state.control);
          } finally { journal.close(); }
        }
        const terminal = await run!.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
        output({runId: terminal.run_id, status: terminal.status, control: terminal.control, cancellation});
      }
    } else if (cancellationRecovery !== undefined) {
      const state = await run!.status();
      output({pid: process.pid, runId: state.run_id, status: state.status,
        control: state.control, resultAvailable: state.result_available, cancellationRecovery});
    } else if (phase === 'cancel-unknown-during-lease') {
      const state = await run!.status();
      output({runId: state.run_id, status: state.status, control: state.control});
    } else if (phase === 'resume-cancelled-contended' || phase === 'resume-cancelled') {
      const prior = await run!.status();
      assert.equal(prior.status, 'resuming');
      assert.equal(prior.control?.cancellation_requested, true);
      const signal = AbortSignal.timeout(Math.max(0, deadline - wallClockNow()));
      const state = await run!.reconcile({signal});
      assert.equal(state.run_id, prior.run_id);
      assert.equal(state.status, 'needs_reconciliation');
      output({runId: state.run_id, status: state.status});
    } else if (phase === 'approve-then-wait') {
      const previous = read<CheckpointSummary>('model_invocation-summary.json');
      const state = await until(async () => {
        const observed = await run!.status();
        return observed.status === 'waiting_checkpoint' &&
          observed.checkpoint?.checkpoint_id !== previous.checkpointId ? observed : undefined;
      });
      const {items} = await client!.checkpoints();
      assert.equal(items.length, 1);
      const [summary] = items;
      assert.equal(summary.kind, 'model_invocation');
      assert.equal(summary.checkpointId, state.checkpoint?.checkpoint_id);
      assert.notEqual(summary.requiredArtifact.cid, previous.requiredArtifact.cid);
      await client!.reviewCheckpoint(summary);
      save('model_invocation-summary.json', summary);
      output({runId: state.run_id, status: state.status, summary, resolution});
    } else if (phase === 'probe-small-review') {
      const summary = read<CheckpointSummary>('model_invocation-summary.json');
      assert.ok(options.reviewRequestBytes !== undefined);
      await assert.rejects(client!.reviewCheckpoint(summary, {maxBytes: options.reviewRequestBytes}),
        {code: 'CheckpointReviewTooLarge'});
      const state = await run!.status();
      output({runId: state.run_id, status: state.status});
    } else if (queuedCancel !== undefined) {
      assert.ok(stopPeer);
      const signal = AbortSignal.timeout(20_000);
      try {
        await Promise.race([stopPeer.entered.promise, new Promise<never>((_, reject) =>
          signal.addEventListener('abort', () => reject(signal.reason), {once: true}))]);
        const active = await run!.status({signal});
        assert.equal(active.status, 'resuming');
        assert.ok(active.control);
        const slot = (options.cancelAfterSaved ?? 1) - 1;
        stopAfterCommittedModelSettlement({execute: originalSqliteExec, slot, stop(_boundary, detail, runId) {
          assert.equal(runId, active.run_id);
          assert.equal(detail.slot, slot);
          queuedCancel.release.resolve();
        }});
        const cancelling = run!.cancel({expectedRevision: active.control.revision, signal});
        await Promise.race([queuedCancel.received.promise, cancelling.then(() =>
          assert.fail('Cancellation must wait for the committed Model response'))]);
        stopPeer.release.resolve();
        const cancellation = await cancelling;
        assert.equal(cancellation.kind, 'accepted');
        const state = await run!.wait({until: 'terminal', signal});
        output({runId: state.run_id, status: state.status, control: state.control, cancellation});
      } finally {
        stopPeer.release.resolve();
        queuedCancel.release.resolve();
      }
    } else if (sharedObserver) {
      assert.ok(stopPeer && observedRun && observedBefore);
      const signal = AbortSignal.timeout(20_000);
      try {
        await Promise.race([stopPeer.entered.promise, new Promise<never>((_, reject) =>
          signal.addEventListener('abort', () => reject(signal.reason), {once: true}))]);
        assert.equal(calls().length, 1);
        const inFlight = await observedRun.status({signal});
        assert.equal(inFlight.run_id, observedBefore.run_id);
        assert.equal(inFlight.result_available, false);
        assert.ok(inFlight.control);
        const since = inFlight.control.revision;
        // The sibling must observe a revision after the original provider
        // request entered. A previously observed checkpoint cannot satisfy it.
        const waiting = observedRun.wait({until: 'terminal', since, signal});
        stopPeer.release.resolve();
        const state = await waiting;
        assert.equal(state.run_id, observedBefore.run_id);
        assert.equal(state.status, 'succeeded');
        assert.ok(state.control);
        assert.ok(state.control.revision > since);
        assert.equal(state.control.physical_stop, 'confirmed');
        const result = observedRun.result('answer');
        const {columns} = await result.describe({signal});
        const rows = await result.all({signal});
        output({pid: process.pid, runId: state.run_id, status: state.status, control: state.control,
          waitSince: since, resolution, columns, rows});
      } finally {stopPeer.release.resolve();}
    } else if (phase === 'approve-host-close') {
      assert.ok(stopPeer);
      const signal = AbortSignal.timeout(10_000);
      const entered = await Promise.race([stopPeer.entered.promise, new Promise<never>((_, reject) =>
        signal.addEventListener('abort', () => reject(signal.reason), {once: true}))]);
      const running = await run!.status();
      assert.equal(running.status, 'resuming');
      const closing = host === undefined ? client!.close() : host.close().then(result => {
        assert.deepEqual(result, {pending: false});
      });
      if (!options.holdApprovalReply) stopPeer.release.resolve();
      try {
        const [response] = await Promise.all([stopPeer.returned.promise, closing]);
        assert.equal(response.finished, !options.holdApprovalReply);
        output({runId: running.run_id, resolution, responseFinished: response.finished,
          providerReturnMs: response.at - entered});
      } finally {stopPeer.release.resolve();}
    } else if (phase === 'host-close-cold') {
      const state = await run!.status();
      const rows = state.status === 'succeeded' ? await run!.result('answer').all() : undefined;
      if (rows === undefined) await assert.rejects(run!.result('answer').all());
      output({pid: process.pid, runId: state.run_id, status: state.status, rows,
        resultAvailable: state.result_available, control: state.control});
    } else if (phase === 'resume-refusal') {
      const before = await run!.status();
      assert.equal(before.status, 'resuming');
      assert.equal(before.control?.physical_stop, 'unknown');
      const refusal = {code: 'RunStateObservationUnavailable', status: 503};
      await assert.rejects(run!.reconcile(), refusal);
      const after = await run!.status();
      assert.equal(after.run_id, before.run_id);
      assert.equal(after.revision, before.revision);
      assert.equal(after.status, before.status);
      assert.deepEqual(after.control, before.control);
      assert.equal(after.result_available, false);
      assert.ok(!observations.some(({name}) => name === 'physical_start_reserved'));
      output({pid: process.pid, runId: after.run_id, status: after.status,
        control: after.control, refusal: refusal.code});
    } else if (phase === 'probe' || phase.endsWith('-probe')) {
      await new Promise(resolve => setTimeout(resolve, 250));
      const state = await run!.status();
      output({runId: state.run_id, status: state.status});
    } else {
      const terminal = await until(async () => {
        const state = await run!.wait({until: 'terminal', signal: recoverySignal ?? AbortSignal.timeout(20_000)});
        return ['running', 'resuming', 'waiting_checkpoint'].includes(state.status) ||
          (phase.includes('cancel') || options.usageOverflow) && state.status === 'needs_reconciliation' ? undefined : state;
      });
      let rows;
      if (terminal.status === 'succeeded') rows = await run!.result('answer').all();
      else await assert.rejects(run!.result('answer').all());
      const otherRows = (options.secondModelScope || options.readComposedOther) && terminal.status === 'succeeded'
        ? await run!.result('other').all() : undefined;
      output({runId: terminal.run_id, status: terminal.status, rows, otherRows, resolution,
        ...(options.readComposedOther ? {pid: process.pid} : {}),
        ...(options.adopted ? {checkpoint: terminal.checkpoint ?? null, resultAvailable: terminal.result_available} : {}),
        ...(options.attachOriginal || acquired ? {control: terminal.control} : {}),
      });
    }
  }
} catch (error) {
  contenderStage('failed');
  const state = await run?.status().catch(statusError => ({
    error: (statusError as ErrorDetail).code ?? (statusError as ErrorDetail).message,
  }));
  const submission = options.observeSourceModelBoundary ? getSubmissionOutcome(error) : undefined;
  output({state,
    ...(batchTerminalWaitFailure === undefined ? {} : {batchTerminalWaitFailure}),
    ...(phase === 'batch-model-answers' && batchTerminalWaitFailure === undefined ? {batchTimeline} : {}),
    error: {name: (error as ErrorDetail).name, code: (error as ErrorDetail).code, message: (error as ErrorDetail).message,
    cause: String((error as ErrorDetail).cause?.message ?? (error as ErrorDetail).cause ?? ''),
    ...(submission?.kind === 'preparation_failed' || submission?.kind === 'not_accepted'
      ? {problem: submission.problem.code} : {})}});
  throw error;
} finally {
  contenderStage('closing');
  const closeHost = await closeConnection();
  await directObserver?.finish();
  if (options.withdrawAccountAfterSave || phase === 'withdraw-account-after-model-review')
    assert.deepEqual(closeHost, {pending: false});
  if (provider !== undefined) {
    const peer = provider.server;
    peer.closeAllConnections();
    if (peer.listening) await new Promise<void>((resolve, reject) => peer.close(issue => issue ? reject(issue) : resolve()));
  }
  if (host !== undefined && hostObservation !== undefined) assert.equal(hostObservation.status()?.closed, true);
  if (phase === 'preparation-switch-to-delegate' || options.commitLoss !== undefined || phase === 'cancel-recovery-commit-refused' ||
      options.finishWaitingModel === 'answer-expired' || withdrawSuccessfulStopAccount)
    DatabaseSync.prototype.exec = originalSqliteExec;
  if (phase === 'refuse-stopped-settlement' || options.recoveryCommitMode === 'unreadable')
    DatabaseSync.prototype.prepare = originalSqlitePrepare;
  if (telemetry !== undefined) {
    save(`${phase}-telemetry.json`, telemetry.status());
    await telemetry.close();
    telemetryContext!.context.disable();
    telemetryContext!.manager.disable();
  }
  journal?.restore();
  sourceObservation?.restore();
  if (undoCaptureReads.length !== 0) {
    for (const undo of undoCaptureReads) undo();
    syncBuiltinESMExports();
  }
  if (assertJournalOpens !== undefined) {
    assertJournalOpens();
    await assertNoLegacyModelDatabases(path('host'));
  }
  if (injectedProviderFailure !== undefined) {
    assert.ok(provider);
    assert.throws(() => provider!.assertHealthy(), issue => issue === injectedProviderFailure);
  } else provider?.assertHealthy();
} };
if (telemetryContext === undefined) await execute();
else await telemetryContext.context.with(telemetryContext.parent, execute);

if (hostObservation !== undefined) {
  // The installed Host emits measured Run facts and drains delivery at close.
  // A bounded Review refusal need not create a new owner observation.
  const closed = hostObservation.status();
  assert.ok(closed?.closed && !closed.cleanupPending);
  assert.equal(closed.deliveryFailed, 0);
  assert.ok(run);
  const definition = run.ref.runDefinitionCid;
  const events = hostRecords.filter(record => record.definition === definition);
  if (phase === 'wait') {
    assert.ok(events.some(record => record.event === 'physical_start_reserved'));
    assert.ok(events.some(record => record.event === 'cleanup_completed'));
  }
  if (phase === 'resume-approved-again') assert.ok(events.some(record => record.event === 'owner_observed'));
  assert.deepEqual(hostRecords.filter(record =>
    ['attempt_started', 'transport_completed', 'result_committed'].includes(record.event)),
    phase === 'reconcile-approved'
      ? ['attempt_started', 'transport_completed', 'result_committed'].map(event => ({event, definition}))
      : []);
}
