// Real installed Host acceptance process. Only provider I/O is a deterministic
// local fixture; authorization, Model/Core issuance, journal and Store are real.
import assert from 'node:assert/strict';
import crypto, {generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import fs, {appendFileSync, existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {CheckpointSummary, CheckpointSigner, Client, EmbeddedHostInstallation, ResultReference, RunReference}
  from '@actql/node';
import type {openInstalledRemoteHttpHost as openRemoteHost} from '@actql/local-node/http-host';
import type {createNodeHostObservability} from '@actql/otel-node';
import type {observeTwoSourceProvider} from './two-source-public-query.mjs';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {inspect} from 'node:util';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {mock} from 'node:test';
import {cancelPausedModelRun} from './model-custody-fixture.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens} from './model-resource-cut.fixture.mjs';
import {stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';
import {instructions as acquiredModelInstructions} from './installed-acquired-infer-fixture.mjs';
type FixtureArguments = {
  runtime: Record<'client' | 'httpHost' | 'environment' | 'inferFixture' | 'providerFixture' |
    'sourceObserver' | 'sourceEnvironment' | 'duckdbPackage' | 'observation' | 'contextApi' |
    'contextManager' | 'journalObserver', string>;
  root: string; phase: string; batches?: number; transport?: 'local' | 'https'; count?: number; acquired?: boolean;
  projectFiles?: boolean;
  adopted?: boolean;
  secondModelScope?: boolean; modelUnitId?: string;
  checkpointTtlMs?: number; checkpointNowMs?: number; leaseMs?: number; maxReviewBytes?: number; resumeAfterAnswer?: boolean;
  previousGeneration?: string; providerRevision?: string; inputTexts?: string[]; onNonSuccess?: string;
  combined?: boolean; composed?: boolean; permitModel?: boolean; denyInfer?: boolean; immediate?: boolean; denyEgress?: boolean;
  changeSource?: boolean; sourceDeny?: boolean; usageOverflow?: boolean;
  observeSourceModelBoundary?: boolean; sourceCaptureCommitLoss?: boolean;
  sourceCaptureStop?: 'preparing' | 'ledger' | 'holding' | 'roster' | 'ciphertext-staged' |
    'ciphertext-linked' | 'ciphertext' | 'retained' | 'terminal';
  sourceCaptureReadAs?: 'foreign-principal' | 'foreign-scope';
  expectCaptureReleased?: boolean;
  countSourceRestoreReads?: boolean;
  renewDuringSourceRestore?: boolean;
  finishWaitingModel?: 'cancel' | 'expire';
  signBeforeExpiry?: boolean;
  usageOverflowInput?: string;
  permitCancellation?: boolean;
  withdrawAccountAfterSave?: boolean;
  recoveryCommitMode?: 'lost-after' | 'unreadable';
  expectedModelUnknown?: boolean; assertModelInputReleased?: boolean; expectedPriorCalls?: number;
  providerReplyLoss?: string; commitLoss?: 'before' | 'after'; legacyFence?: boolean;
  observeHost?: boolean;
  accountlessAnswer?: 'approved' | 'rejected';
  observation?: {endpoint: string; parent: import('@opentelemetry/api').SpanContext};
};
type Run = Awaited<ReturnType<Client['attach']>>;
type ErrorDetail = Error & {code?: string; cancelRef?: object; cause?: {message?: string; code?: string}};
type Observation = {name: string; detail: {slot?: number; retainedInputs?: number; code?: string; issue?: string;
  message?: string; ref?: RunReference}};
type SubmissionReference = ReturnType<Client['newSubmission']>;
type RunSubject = Extract<CheckpointSummary['subject'], {kind: 'run_unit'}>;
type ResolveItem = Parameters<Client['resolveCheckpoints']>[0][number];
type CancelRef = Parameters<Run['lookupCancellation']>[0];
type ModelRuntime = {
  clientProgramModelRequestPreflight: (create: () => {_0: boolean; _1: unknown}, current: () => boolean) => unknown;
  clientProgramModelPhysicalRequestPlan: (request: unknown, bytes: bigint, tokens: bigint,
    cost: bigint, duration: bigint, execute: () => unknown) => {$tag: number; _0: unknown};
  clientProgramModelRequestInput: (request: unknown, key: string) => string;
  clientProgramModelResponse: (request: unknown, body: string, selector: string, id: string,
    input: bigint, output: bigint, datetime: string) => unknown;
  clientProgramCheckEnvironment: (wire: string, cid: string, ...options: boolean[]) => unknown;
  clientProgramPrepareEffectFreeWithParameters: (text: string, format: string, environment: unknown, params: undefined) => unknown;
  clientProgramPreparationIssueCode: (outcome: unknown) => string;
  clientProgramPreparationIssue: (outcome: unknown) => unknown;
};
type TelemetryContext = {context: typeof import('@opentelemetry/api').context;
  manager: import('@opentelemetry/api').ContextManager; parent: import('@opentelemetry/api').Context};

const options = JSON.parse(readFileSync(0, 'utf8')) as FixtureArguments;
const wallClockNow = Date.now.bind(Date);
if (options.checkpointNowMs !== undefined) {
  mock.timers.enable({apis: ['Date'], now: options.checkpointNowMs});
}
let sourceCaptureFilesOpened = 0;
const modelEvidenceOpenNames: string[] = [];
const probeLegacySourceRead = options.phase === 'legacy-source-read';
const probeModelEvidenceReads = ['probe-mismatched-key', 'probe-changed-request'].includes(options.phase);
const undoCaptureReads: (() => void)[] = [];
if (probeLegacySourceRead || options.sourceCaptureReadAs !== undefined || probeModelEvidenceReads) {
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
const captureStage = options.sourceCaptureStop;
function observeSourceRestoreReads() {
  if (options.countSourceRestoreReads !== true) return undefined;
  const summary = JSON.parse(readFileSync(join(options.root, 'model_invocation-summary.json'), 'utf8')) as CheckpointSummary;
  const directory = join(options.root, 'host', 'checkpoints');
  const rosterPath = join(directory, 'attempts', `effect-${(summary.subject as RunSubject).runId}.json`);
  const roster = JSON.parse(readFileSync(rosterPath, 'utf8')) as {holdings: {holding_cid: string}[]};
  const store = join(directory, 'private-store');
  const holdings = new Set<string>(), objects = new Set<string>();
  for (const entry of roster.holdings) {
    const metadata = join(store, 'physical-holdings', `${entry.holding_cid.slice(7)}.json`);
    holdings.add(metadata);
    const record = JSON.parse(readFileSync(metadata, 'utf8')) as {objects: {cid: string}[]};
    objects.add(join(store, 'objects', record.objects[0].cid.slice(7)));
  }
  const counts = {sources: holdings.size, roster: 0, holdings: 0, decryptions: 0};
  const renewalCallbacks: (() => void)[] = [];
  if (options.renewDuringSourceRestore) {
    const schedule = globalThis.setInterval;
    globalThis.setInterval = ((callback: () => void, delay: number) => {
      if (delay === 1000) renewalCallbacks.push(callback);
      return schedule(callback, delay);
    }) as typeof globalThis.setInterval;
  }
  let active = true, sourceCiphertext = false;
  const open = fs.promises.open, openSync = fs.openSync, decipher = crypto.createDecipheriv;
  fs.promises.open = (...args) => {
    const [file] = args;
    if (active && typeof file === 'string') {
      if (file === rosterPath) {
        counts.roster++;
        if (options.renewDuringSourceRestore && counts.roster === 1) {
          // The runtime has selected the Run before it opens this roster.
          // Run the installed renewal callback while that original is held.
          assert.equal(renewalCallbacks.length, 1);
          renewalCallbacks[0]();
          log('source-restore-renewal.jsonl', {rosterRead: counts.roster});
        }
      }
      if (holdings.has(file)) counts.holdings++;
    }
    return open(...args);
  };
  fs.openSync = (...args) => {
    const [file] = args;
    sourceCiphertext = active && typeof file === 'string' && objects.has(file);
    return openSync(...args);
  };
  crypto.createDecipheriv = ((...args: Parameters<typeof decipher>) => {
    if (sourceCiphertext) counts.decryptions++;
    sourceCiphertext = false;
    return decipher(...args);
  }) as typeof decipher;
  syncBuiltinESMExports();
  // Stop counting before the original Provider send or any post-send retirement.
  return {counts, finish() {active = false;}};
}
const sourceRestoreReads = observeSourceRestoreReads();
function stopSourceCapture(runId: string, revision: number, ledgerExists: boolean) {
  const boundary = {runId, revision, ledgerExists, boundary: captureStage};
  writeFileSync(join(options.root, 'source-capture-stopped.json'), JSON.stringify(boundary));
  output(boundary);
  process.exit(77);
}
if (captureStage === 'ledger' || captureStage === 'holding' || captureStage === 'ciphertext' ||
    captureStage === 'ciphertext-staged' || captureStage === 'ciphertext-linked') {
  const checkpoint = join(options.root, 'host', 'checkpoints');
  const attempts = join(checkpoint, 'attempts');
  const storage = join(checkpoint, 'private-store');
  const held = join(storage, 'physical-holdings');
  function lastSourceHolding() {
    if (!existsSync(attempts)) return undefined;
    for (const name of readdirSync(attempts)) {
      const runId = /^effect-([a-f0-9-]{36})\.json$/u.exec(name)?.[1];
      if (runId === undefined) continue;
      const roster = JSON.parse(readFileSync(join(attempts, name), 'utf8'));
      const entry = roster.holdings.at(-1);
      if (entry?.name === 'source_capture') return {runId, entry};
    }
    return undefined;
  }
  if (captureStage === 'ciphertext-staged') {
    const link = fs.promises.link;
    fs.promises.link = async (from, to) => {
      if (typeof to === 'string' && to.startsWith(join(storage, 'objects') + '/')) {
        const last = lastSourceHolding();
        if (last !== undefined) stopSourceCapture(last.runId, 1, true);
      }
      await link(from, to);
    };
  } else if (captureStage === 'ciphertext') {
    const unlink = fs.promises.unlink;
    fs.promises.unlink = async function(file) {
      await unlink(file);
      if (typeof file !== 'string' || !file.startsWith(join(storage, 'staging') + '/')) return;
      const last = lastSourceHolding();
      if (last === undefined) return;
      const metadata = join(held, last.entry.holding_cid.slice(7) + '.json');
      if (!existsSync(metadata)) return;
      const record = JSON.parse(readFileSync(metadata, 'utf8'));
      if (existsSync(join(storage, 'objects', record.objects[0].cid.slice(7)))) stopSourceCapture(last.runId, 1, true);
    };
  } else {
    const open = fs.promises.open;
    fs.promises.open = async function(file, flags, mode) {
      const handle = await open(file, flags, mode);
      const selected = captureStage === 'ledger' ? attempts : captureStage === 'holding' ? held : join(storage, 'objects');
      if (file !== selected) return handle;
      const close = handle.close.bind(handle);
      handle.close = async () => {
        await close();
        const last = lastSourceHolding();
        if (last === undefined) return;
        const metadata = join(held, last.entry.holding_cid.slice(7) + '.json');
        if (captureStage === 'ledger' || captureStage === 'holding' && existsSync(metadata)) {
          stopSourceCapture(last.runId, 0, true);
        } else if (captureStage === 'ciphertext-linked' && existsSync(metadata)) {
          const record = JSON.parse(readFileSync(metadata, 'utf8'));
          if (existsSync(join(storage, 'objects', record.objects[0].cid.slice(7)))) stopSourceCapture(last.runId, 1, true);
        }
      };
      return handle;
    };
  }
  syncBuiltinESMExports();
}
// The real request Journal retains its physical exec original when opening.
// Install this fixture fault before that capture, then arm only the selected
// final cancellation transaction without replacing a live connection method.
const originalSqliteExec = DatabaseSync.prototype.exec;
const originalSqlitePrepare = DatabaseSync.prototype.prepare;
let cancellationCommitFault: typeof originalSqliteExec | undefined;
let sourceCaptureReplyLost = false;
if (options.commitLoss !== undefined || options.sourceCaptureCommitLoss === true ||
    options.sourceCaptureStop !== undefined) DatabaseSync.prototype.exec = function(sql) {
  if ((captureStage === 'preparing' || captureStage === 'roster' || captureStage === 'retained' || captureStage === 'terminal') &&
      /^COMMIT(?:\s|;|$)/iu.test(sql.trimStart()) &&
      this.location() === join(options.root, 'host', 'state', 'client.sqlite3') &&
      originalSqlitePrepare.call(this, "SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined) {
    const stage = captureStage;
    const revision = stage === 'preparing' ? 0 : stage === 'roster' ? 1 : 2;
    const point = originalSqlitePrepare.call(this, `SELECT record_key AS runId, revision FROM actql_records
      WHERE namespace = 'client_source_capture_reservations' AND hex(substr(body, 9, 1)) = ?
      AND revision = ? AND (? = 1 OR EXISTS (SELECT 1 FROM actql_records WHERE namespace = 'committed_result'))`)
      .get(stage === 'terminal' || stage === 'retained' ? '01' : '00', revision, Number(stage !== 'terminal'));
    if (point !== undefined) {
      const ledgerExists = existsSync(join(options.root, 'host', 'checkpoints', 'attempts', `effect-${point.runId}.json`));
      assert.equal(ledgerExists, stage !== 'preparing');
      originalSqliteExec.call(this, sql);
      stopSourceCapture(point.runId as string, point.revision as number, ledgerExists);
    }
  }
  if (options.sourceCaptureCommitLoss === true && !sourceCaptureReplyLost &&
      /^COMMIT(?:\s|;|$)/iu.test(sql.trimStart()) &&
      this.location() === join(options.root, 'host', 'state', 'client.sqlite3') &&
      originalSqlitePrepare.call(this, "SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined) {
    const capture = originalSqlitePrepare.call(this, `SELECT record_key AS runId, revision FROM actql_records
      WHERE namespace = 'client_source_capture_reservations' AND hex(substr(body, 9, 1)) = '01'`).get();
    if (capture !== undefined) {
      originalSqliteExec.call(this, sql);
      sourceCaptureReplyLost = true;
      save('source-capture-commit-reply-lost.json', capture);
      throw new Error('FixtureRetainedSourceCaptureReplyLost');
    }
  }
  return (cancellationCommitFault ?? originalSqliteExec).call(this, sql);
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
const {connect, open: openLocal} = await import(runtime.client) as typeof import('@actql/node');
const {getSubmissionAttempt, getSubmissionOutcome, signCheckpointAnswer} = await import('@actql/sdk');
const {openInstalledRemoteHttpHost} = await import(runtime.httpHost) as {openInstalledRemoteHttpHost: typeof openRemoteHost};
const {canonical, cid, configuration} = await import(runtime.inferFixture) as typeof import('./installed-infer-fixture.mjs');
const {providerBindingOriginals} = await import(runtime.providerFixture) as typeof import('./model-provider-binding-fixture.mjs');
const {root, phase, transport = 'local', count = 1, acquired = false,
  checkpointTtlMs = 120_000, providerRevision = 'public-model-fixture-1'} = options;
const adopted = options.adopted || transport === 'https';
const successfulStopPeer = phase === 'ordinary-model-stop' ? {
  entered: Promise.withResolvers<void>(), release: Promise.withResolvers<void>(),
} : undefined;
const owner = adopted ? 'operator' : userInfo().username;
const path = (name: string) => join(root, name);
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
const legacySigner: CheckpointSigner = {keyId: 'model-reviewer-key', reviewerId: 'model-reviewer',
  sign: bytes => sign(null, bytes, keys.reviewerPrivate)};
function checkpointSigner(): CheckpointSigner {
  if (!adopted) return legacySigner;
  const {native: {model_reviewer: {key_id: keyId, reviewer_id: reviewerId}}} =
    read<{native: {model_reviewer: {key_id: string; reviewer_id: string}}}>('host/source/model-reviewer.json');
  const privateKey = readFileSync(path(`host/source/${keyId}.pem`));
  return {keyId, reviewerId, sign: bytes => sign(null, bytes, privateKey)};
}
let base = JSON.parse(readFileSync(runtime.environment, 'utf8'));
let hostLookupExecutionPolicy: EmbeddedHostInstallation['hostLookupExecutionPolicy'];
let projectModelTransferBytes: ((attempts: bigint) => bigint) | undefined;
if (options.projectFiles) {
  const local = import.meta.resolve('@actql/local-node');
  const {localResourceLookupExecutionPolicy, localFilesLookupExecutionPolicy,
    selectInstalledLocalMaterializationEnvironment} = await import(
      new URL('./adapters/host-node/installed-host-policy.mjs', local).href
    ) as typeof import('../../adapters/host-node/installed-host-policy.mjs');
  const {LOCAL_FILES_DEFAULT_LIMITS} = await import(
    new URL('./adapters/connectors/local/host/installed-project-files.mjs', local).href
  ) as typeof import('../../adapters/connectors/local/host/installed-project-files.mjs');
  const moon = await import('@actql/local-node/runtime') as unknown as
    Parameters<typeof selectInstalledLocalMaterializationEnvironment>[0] &
    Readonly<{clientProgramStandardInferModelTransferBytes(attempts: bigint): bigint}>;
  projectModelTransferBytes = moon.clientProgramStandardInferModelTransferBytes;
  hostLookupExecutionPolicy = localResourceLookupExecutionPolicy(moon, moon.clientLocalResourcePolicyOriginal(),
    localFilesLookupExecutionPolicy([LOCAL_FILES_DEFAULT_LIMITS]));
  base = JSON.parse(selectInstalledLocalMaterializationEnvironment(moon, canonical(base), undefined,
    hostLookupExecutionPolicy));
}
const configured = configuration(base);
const environment = JSON.parse(configured.installation.environmentWire);
const {contract_cid: ignoredTask, ...task} = environment.model_task_contracts[0];
void ignoredTask;
task.max_items = count;
const taskCid = cid(task);
environment.model_task_contracts = [{...task, contract_cid: taskCid}];
delete environment.evidence_bundle_cid;
const {self_cid: ignoredExecution, ...execution} = JSON.parse(configured.installation.executionContracts[0].bodyWire);
void ignoredExecution;
const runCalls = count + (options.composed ? count : options.secondModelScope ? 1 : 0);
Object.assign(execution, {model_task_contract_cid: taskCid, max_total_attempts: runCalls,
  max_total_duration_ms: 500 * runCalls,
  max_total_wire_bytes: projectModelTransferBytes === undefined ? 66536 * runCalls
    : Number(projectModelTransferBytes(BigInt(runCalls))),
  max_total_token_reservation: 33 * runCalls});
const modelInstallation = Object.freeze({...configured.installation,
  environmentWire: canonical({...environment, evidence_bundle_cid: cid(environment)}),
  executionContracts: Object.freeze([Object.freeze({modelTaskCid: taskCid, cid: cid(execution),
    bodyWire: canonical({...execution, self_cid: cid(execution)})})])});
const fixtureInputs = options.inputTexts ?? ['alpha', 'bravo', 'charlie'].slice(0, count);
assert.equal(fixtureInputs.length, count);
assert.equal(new Set(fixtureInputs).size, count);
const fixtureRisk = new Map(fixtureInputs.map((text, index) =>
  [text, ['high', 'low', 'medium'][index % 3]]));
const coldBatchInputs = ['alpha', 'bravo', 'charlie'];
if (['cold-batch-answers', 'cold-batch-reopen', 'cold-batch-wait'].includes(phase)) {
  // The fixture detects resends by input text. Each Run needs its own input.
  for (const text of coldBatchInputs) fixtureRisk.set(text, 'high');
}
if (options.secondModelScope) fixtureRisk.set('delta', 'low');
const modelStage = (id: string, inputs: readonly string[]) => ({id,
  inputs: acquired ? {source: {connector: 'crm/main', resource: 'r'}} : {},
  steps: [
    ...(acquired ? [{filter: 'id = id'}, {select: ['id', 'amount']}] : [
      {values: {schema: {id: {type: 'string', nullable: false}, text: {type: 'string', nullable: true}},
        rows: inputs.map((text, index) => ({id: String(index + 1), text}))}, as: 'input'}]),
    {assert_rows: {unique_by: ['id']}},
    {infer: {contract: adopted && acquired ? 'model-task:packed-acquired-risk.v1' : 'model-task:packed-risk.v1',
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
  const inputs = fixtureInputs.map(text => {
    const second = `second-${text}`;
    fixtureRisk.set(second, fixtureRisk.get(text)!);
    return second;
  });
  program.stages.push(modelStage('second', inputs));
  Object.assign(program.results, {other: {from: {stage: 'second', result: 'captured'}}});
}
const entry = (id: string, operation: string, outcome: string) => ({entry_id: id, outcome,
  principal: {all: true}, connection: {all: true}, resource: {all: true},
  operation: {any_of: [operation]}, exclusions: []});
const accountConfiguration = canonical({version: 'actql-execution-account-config/0.1',
  account_id: 'public-model-owner', entries: [entry('run', 'write',
    phase === 'preparation-delegate' ? 'delegate' : 'allow'),
    entry('model', 'infer', options.denyInfer ? 'deny' : options.immediate ? 'allow' : 'delegate'),
    entry('effect', 'effect', 'delegate'),
    ...(options.projectFiles ? [entry('read-project-files', 'read', 'allow')] : []),
    ...(options.permitCancellation ? [{...entry('cancel-run', 'cancel', 'allow'),
      principal: {any_of: [owner]}, resource: {any_of: ['run']}}] : []),
    {entry_id: 'read-original', outcome: 'allow', principal: {any_of: [owner]},
      connection: {all: true}, resource: {any_of: ['result/answer', ...(options.secondModelScope ? ['result/other'] : []), 'run']},
      operation: {any_of: ['read']}, exclusions: []}].sort((left, right) =>
      left.entry_id < right.entry_id ? -1 : left.entry_id > right.entry_id ? 1 : 0)});

// This database contains only the independently authored fixture rows. Reissue
// its policy/schema declaration graph, never relabel captured provider bytes.
const sourceDatabase = path(adopted ? 'host/records.duckdb' : 'records.duckdb');
let sourceProfilePath: string | undefined;
let sourceObservation: ReturnType<typeof observeTwoSourceProvider> | undefined;
if (acquired) {
  const {observeTwoSourceProvider} = await import(runtime.sourceObserver) as typeof import('./two-source-public-query.mjs');
  if (!adopted) {
    const source = JSON.parse(readFileSync(runtime.sourceEnvironment, 'utf8'));
    const policy = source.contract_registry.find((value: {kind: string}) => value.kind === 'data_policy');
    const {cid: oldPolicy, ...policyBody} = policy;
    assert.equal(cid(policyBody), oldPolicy);
    policy.body.classification = 'public';
    policy.cid = cid(policyBody);
    const schema = source.contract_registry.find((value: {kind: string}) => value.kind === 'carrier_schema');
    const {cid: oldSchema, ...schemaBody} = schema;
    assert.equal(cid(schemaBody), oldSchema);
    schema.body.fields.amount = {nullable: true, type: 'string'};
    schema.cid = cid(schemaBody);
    const view = source.source_views[0];
    const {contract_cid: oldView, ...viewBody} = view;
    assert.equal(cid(viewBody), oldView);
    view.output.data_policy.cid = policy.cid;
    view.output.schema.cid = schema.cid;
    view.contract_cid = cid(viewBody);
    const catalog = source.connector_catalogs[0];
    catalog.contracts = source.contract_registry.map((value: {cid: string}) => structuredClone(value))
      .sort((left: {cid: string}, right: {cid: string}) => left.cid < right.cid ? -1 : left.cid > right.cid ? 1 : 0);
    catalog.source_views = [structuredClone(view)];
    delete catalog.catalog_cid;
    catalog.catalog_cid = cid(catalog);
    for (const capability of source.connector_capabilities) {
      capability.source_contract_cid = view.contract_cid;
      capability.source_view_contract_cid = view.contract_cid;
      capability.capability_contract_cids = [...new Set([...capability.capability_contract_cids,
        'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3'])].sort();
    }
    for (const snapshot of source.schema_snapshots) Object.assign(snapshot, {
      carrier_schema_contract_cid: schema.cid, source_contract_cid: view.contract_cid,
      source_view_contract_cid: view.contract_cid, source_data_policy_cid: policy.cid,
      data_classification: 'public'});
    source.host_policy_profile = base.host_policy_profile;
    delete source.evidence_bundle_cid;
    source.evidence_bundle_cid = cid(source);
    sourceProfilePath = path('source-profile.json');
    writeFileSync(sourceProfilePath, canonical({version: 'actql-installed-duckdb-source/0.1',
      database: sourceDatabase, schema: 'main', table: 'records', sourceRef: 'connector://crm/main/r#v',
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
      checkEnvironmentWire: canonical(source), accountConfigurationWire: canonical({
        version: 'actql-execution-account-config/0.1', account_id: 'public-model-source',
        entries: [entry('read-source', 'read', options.sourceDeny ? 'deny' : 'allow')]}),
    }));
  }
  if (adopted) mkdirSync(path('host'), {recursive: true, mode: 0o700});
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

let capacityBatch: number | undefined;
const sentDuringCapacityTest = new Set<string>();
let run: Run | undefined;
let savedResponseCancellation: Awaited<ReturnType<typeof cancelPausedModelRun>> | undefined;
let client: Client | undefined;
let host: Awaited<ReturnType<typeof openRemoteHost>> | undefined;
let server: Server | undefined;
let provider: ReturnType<typeof packedInferHttpPeer> | undefined;
const observations: Observation[] = [];
let projectSourceReport: {ref: ResultReference; inventory: unknown} | undefined;
const output = (value: object) => {
  const databases = journal?.databaseFiles(path('host'));
  save(`${phase}-result.json`, {...value, calls: calls().length,
    observations, source: projectSource ?? sourceObservation?.snapshot(), projectFiles: projectSourceReport,
    sourceRestoreReads: sourceRestoreReads?.counts, databases,
    ...(journal === undefined || probeLegacySourceRead || options.projectFiles && databases?.combined === 0
      ? {} : {journal: journal.counts(path('host'))}),
    ...(journal !== undefined && (probeLegacySourceRead || options.sourceCaptureReadAs !== undefined)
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
let recoveryCommitRefusals = 0;
const namespaceOperand = (value: unknown) =>
  typeof value === 'object' && value !== null && '?1' in value ? value['?1'] : value;
if (phase === 'refuse-stopped-settlement') {
  DatabaseSync.prototype.prepare = function(sql) {
    const statement = originalSqlitePrepare.call(this, sql);
    if (!sql.startsWith('INSERT INTO main.actql_records(')) return statement;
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
if (options.combined && phase === 'immediate-crash-saved') {
  // Use the real pre-captured SQLite call. The ordinary Host configuration
  // has no Checkpoint hooks. A composed Run only stops after its overrun
  // settlement, allowing the other scope to establish its durable originals.
  stopAfterCommittedModelSettlement({execute: originalSqliteExec,
    accepts: () => options.usageOverflowInput === undefined || calls().at(-1)?.text === options.usageOverflowInput,
    stop: crash});
}
function checkContendingProcess() {
  const child = spawnSync(process.execPath, [fileURLToPath(import.meta.url)], {
    input: JSON.stringify({...options, phase: 'contending-open'}), encoding: 'utf8', timeout: 10_000,
  });
  assert.equal(child.error, undefined);
  assert.equal(child.status, 1, child.stderr);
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
        checkContendingProcess();
      }
    }
    return result;
  };
}
const changePreparationAuthority = phase === 'preparation-switch-to-delegate';
const accountConfig = path('live-account.json');
let changePreparationOnCommit = false;
let preparationAuthorityChanged = false;
if (changePreparationAuthority) {
  const account = JSON.parse(accountConfiguration);
  const delegated = canonical({...account, entries: account.entries.map((rule: {entry_id: string}) =>
    rule.entry_id === 'run' ? {...rule, outcome: 'delegate'} : rule)});
  writeFileSync(accountConfig, accountConfiguration, {mode: 0o600});
  DatabaseSync.prototype.exec = function(sql) {
    const result = originalSqliteExec.call(this, sql);
    if (sql === 'COMMIT' && changePreparationOnCommit && !preparationAuthorityChanged &&
        this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined &&
        this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_submitted_intents'").get() !== undefined) {
      writeFileSync(accountConfig, delegated);
      preparationAuthorityChanged = true;
    }
    return result;
  };
}
const withdrawSuccessfulStopAccount = phase === 'ordinary-model-stop' && options.withdrawAccountAfterSave === true;
let stopAccount: 'current' | 'saved' | 'withdrawn' | 'denied' | 'restored' = 'current';
if (phase === 'cancel-recovery-commit-refused' || withdrawSuccessfulStopAccount) {
  let pendingRead = false;
  let readingRecovery = false;
  if (options.recoveryCommitMode === 'unreadable') {
    DatabaseSync.prototype.prepare = function(sql) {
      const statement = originalSqlitePrepare.call(this, sql);
      if (!sql.includes('revision = ?3') || !sql.endsWith('AND body = ?4')) return statement;
      const get = statement.get;
      statement.get = function(...args: unknown[]) {
        if (readingRecovery && namespaceOperand(args[0]) === 'client_runs') {
          log('recovery-order.jsonl', {event: 'recovery_read_refused'});
          throw new Error('FixtureRecoveredModelFailureReadRefused');
        }
        return Reflect.apply(get, this, args);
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
    if (sql === 'BEGIN' && pendingRead) {
      pendingRead = false;
      readingRecovery = true;
    } else if (sql === 'ROLLBACK' || sql === 'COMMIT') {
      readingRecovery = false;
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
      if (options.recoveryCommitMode === 'unreadable') pendingRead = true;
      log('recovery-order.jsonl', {event: committed ? 'recovery_commit_reply_lost' : 'recovery_commit_refused',
        attempt: ++recoveryCommitRefusals});
      throw new Error('FixtureRecoveredModelFailureCommitRefused');
    }
    return originalSqliteExec.call(this, sql);
  };
}
const checkpointAuthorization = {checkpointTtlMs,
  ...(options.leaseMs === undefined ? {} : {leaseMs: options.leaseMs}),
  ...(options.maxReviewBytes === undefined ? {} : {maxReviewBytes: options.maxReviewBytes}),
  ...(options.resumeAfterAnswer === undefined ? {} : {resumeAfterAnswer: options.resumeAfterAnswer}),
  // This fixture requests retired settings only to confirm the root refusal.
  ...(options.legacyFence ? {sweepPage: 100} : {}),
  ...(options.permitModel ? {decide: (view: {subject: unknown; requiredClaims: readonly unknown[]}) => ({decision: 'permit', subject: view.subject,
    authority: 'model-reviewer', claims: [...view.requiredClaims]})} : {}),
  hostKey: {keyId: 'model-host-key', privateKey: keys.hostPrivate},
  reviewers: [{keyId: legacySigner.keyId, reviewerId: legacySigner.reviewerId,
    principalId: owner, publicKey: keys.reviewerPublic},
    {keyId: 'metadata-reviewer-key', reviewerId: 'metadata-reviewer',
      principalId: 'fixture-metadata-only', publicKey: keys.reviewerPublic}],
  reviewReaders: [owner],
  observe(name: string, detail: Observation['detail']) {
    observations.push({name, detail});
  },
  async faultInjection(name: string, detail: Observation['detail']) {
    if ((phase === 'cancel-before-stop' || phase === 'cancel-crash-before-stop') && name === 'infer_waiting_checkpoint') {
      while (run === undefined) await new Promise(resolve => setImmediate(resolve));
      await run!.cancel();
      if (phase === 'cancel-crash-before-stop') {
        const state = await run!.status();
        output({runId: state.run_id, boundary: 'cancellation_saved_before_physical_stop', detail: state});
        process.exit(77);
      }
      await run!.cancel();
      save('cancel-before-stop-observation.json', await run!.status());
    }
    if (phase === 'cancel-before-stop-commit-loss' && name === 'infer_waiting_checkpoint') {
      while (run === undefined) await new Promise(resolve => setImmediate(resolve));
      const recovery = await cancelWithCommitReplyLoss();
      // The real driver remains inside its waiting hook. Acceptance and exact
      // operation lookup cannot substitute for its later physical stop receipt.
      save('cancel-before-stop-observation.json', {state: await run!.status(), recovery});
    }
    if ((phase === 'approve-crash-saved' || phase === 'immediate-crash-saved') &&
        name === 'infer_model_settlement_committed' && detail.slot === 0) {
      while (run === undefined) await new Promise(resolve => setImmediate(resolve));
      const state = await run.status();
      crash(name, detail, state.run_id);
    }
    if (phase === 'approve-crash-response' &&
        name === 'infer_model_response_stored' && detail.slot === 0) crash(name, detail);
    if (['approve-cancel-saved', 'immediate-cancel-saved'].includes(phase) && name === 'infer_model_settlement_committed' &&
        detail.slot === 0) {
      savedResponseCancellation = await cancelPausedModelRun(run!, deadline);
    }
  }};
// Keep the existing Local fixture's fault and Account inputs together. The
// adopted startup below borrows its Account from Native adoption.
const legacyAuthorization = options.combined
  ? {accountConfiguration, observe: checkpointAuthorization.observe}
  : changePreparationAuthority ? {...checkpointAuthorization, accountConfig}
    : {...checkpointAuthorization, accountConfiguration};
let diagnosticMoon: ModelRuntime | undefined;
const checked = <T,>(value: {$tag: number; _0: T}) => { assert.equal(value?.$tag, 1); return value._0; };
const installation: EmbeddedHostInstallation & {directory: string; observation?: EmbeddedHostInstallation['observation']} = {directory: path('host'), modelInstallation,
  authorization: legacyAuthorization,
  hostCapacityPolicy: base.host_policy_profile.capacity,
  ...(hostLookupExecutionPolicy === undefined ? {} : {hostLookupExecutionPolicy}),
  ...(sourceProfilePath === undefined ? {} : {sourceProfilePath}),
  llm: {transport: (moon: ModelRuntime) => {
    diagnosticMoon = moon;
    return [{providerId: 'models/packed',
    bindingOriginals: providerBindingOriginals('models/packed', {
      revision: providerRevision, selector: 'packed-risk-model'}),
    invoke() { throw new Error('UnpreparedPublicModelCall'); },
    validatePrompt(actual: string, selector: string, wire: string) {
      return actual === taskCid && selector === 'packed-risk-model' &&
        JSON.parse(wire).format === 'packed-risk/0.1';
    },
    quantityCapacity: {limits: {tokens: BigInt(33 * runCalls), costUnits: 0n, durationMs: BigInt(500 * runCalls)},
      perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
    observeEgress: () => ({_0: options.denyEgress ? 'unknown' : 'public', _1: 'fixture-region', _2: false, _3: false}),
    physicalPreflight: (request: unknown) => moon.clientProgramModelRequestPreflight(
      () => ({_0: true, _1: checked(moon.clientProgramModelPhysicalRequestPlan(
        request, 1000n, 33n, 0n, 500n, () => {
          const text = JSON.parse(moon.clientProgramModelRequestInput(request, 'text'));
          const result = modelProviderReply(text);
          return moon.clientProgramModelResponse(request, JSON.stringify({reason: null, risk: result.risk}),
            'packed-risk-model', result.id, 1n, BigInt(result.completionTokens), new Date().toISOString());
        }))}), () => true),
  }];
  }}};
// Optional observation acceptance reuses this real public lifecycle. It does
// not replace the Model/Checkpoint fixtures or manufacture any Owner facts.
let telemetry: ReturnType<typeof createNodeHostObservability> | undefined, telemetryContext: TelemetryContext | undefined;
const hostRecords: string[] = [];
const hostObservation = options.observeHost === true ? await openHostObservation() : undefined;
async function openHostObservation() {
  const module = runtime.httpHost.startsWith('file:')
    ? new URL('observation.mjs', runtime.httpHost).href : '@actql/local-node/observation';
  const {createHostObservationConnection} = await import(module) as typeof import('@actql/local-node/observation');
  return createHostObservationConnection({deliver(record) {hostRecords.push(record.event);}});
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
async function assertSeparateReviewDisclosure(summary: CheckpointSummary) {
  if (transport !== 'https') return;
  const metadata = await connect({mode: 'remote', durability: 'durable',
    endpoint: `https://127.0.0.1:${(server!.address() as AddressInfo).port}/`, token: 'fixture-metadata-only'});
  try {
    const page = await metadata.checkpoints();
    for (const item of page.items as readonly (CheckpointSummary & {reviewWire?: unknown; slotWires?: unknown; inputArtifactWire?: unknown})[]) {
      assert.equal(item.reviewWire, undefined);
      assert.equal(item.slotWires, undefined);
      assert.equal(item.inputArtifactWire, undefined);
    }
    await assert.rejects(metadata.reviewCheckpoint(summary), {code: 'CheckpointReviewDenied'});
  } finally { await metadata.close(); }
}
const deadline = wallClockNow() + 20_000;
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
    const legacy = this.prepare(
      "SELECT name FROM sqlite_master WHERE name = 'client_cancellation_operations'").get();
    const combined = this.prepare("SELECT name FROM sqlite_master WHERE name = 'actql_records'").get();
    const outcome = legacy !== undefined
      ? this.prepare('SELECT outcome_wire FROM client_cancellation_operations WHERE cancel_id = ?')
        .get(cancelRef.cancelId)?.outcome_wire
      : combined === undefined ? undefined : this.prepare(`SELECT 1 FROM actql_records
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
  const first = await run!.lookupCancellation(cancelRef);
  const second = await run!.lookupCancellation(cancelRef);
  assert.deepEqual(second, first);
  return {cancelRef, first, second, unknownCode: 'CancellationUnknown'};
}
function modelProviderReply(text: string) {
  const risk = fixtureRisk.get(text);
  assert.ok(risk !== undefined, `The fixed input changed: ${text}`);
  if (capacityBatch === undefined) {
    assert.ok(!calls().some(value => value.text === text), `Duplicate physical send: ${text}`);
  } else {
    const sent = `${capacityBatch}:${text}`;
    assert.ok(!sentDuringCapacityTest.has(sent), `Duplicate physical send: ${sent}`);
    sentDuringCapacityTest.add(sent);
  }
  sourceRestoreReads?.finish();
  log('provider-calls.jsonl', {text, providerRevision, phase, capacityBatch});
  if (options.providerReplyLoss === 'crash') crash('provider_response_lost', {text});
  if (options.providerReplyLoss === 'throw') throw new Error('Injected synchronous Model provider exception');
  if (['approve-crash-unknown', 'immediate-crash-unknown'].includes(phase) && text === 'bravo') {
    crash('provider_response_lost', {text});
  }
  if (phase === 'resume-contended' && text === 'charlie') checkContendingProcess();
  const id = options.inputTexts === undefined ? `public-request-${text}` :
    `public-request-${capacityBatch === undefined ? '' : capacityBatch + '-'}${fixtureInputs.indexOf(text)}`;
  return {id, risk, completionTokens: options.usageOverflow || options.usageOverflowInput === text ? 1000 : 2};
}

async function openAdoptedModelProvider() {
  const certPath = path('host.crt');
  const certificate = readFileSync(certPath);
  const endpointFile = path('adopted-model-endpoint.json');
  const retainedEndpoint = existsSync(endpointFile) ? read<string>('adopted-model-endpoint.json') : undefined;
  const stopPeer = successfulStopPeer;
  const reply = stopPeer === undefined ? modelProviderReply : async (text: string) => {
    const reply = modelProviderReply(text);
    stopPeer.entered.resolve();
    await stopPeer.release.promise;
    return reply;
  };
  provider = packedInferHttpPeer({key: readFileSync(path('host.key')), cert: certificate}, reply,
    acquired ? {model: 'packed-acquired-risk-model', instructions: acquiredModelInstructions} : undefined);
  const peer = provider.server;
  await new Promise<void>((resolve, reject) => {
    peer.once('error', reject);
    peer.listen(retainedEndpoint === undefined ? 0 : Number(new URL(retainedEndpoint).port), '127.0.0.1', resolve);
  });
  if (retainedEndpoint === undefined) {
    const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
    assert.ok(adopter, 'Adopted Model recovery needs the Native Model adopter');
    const endpoint = `https://localhost:${(peer.address() as AddressInfo).port}/v1/chat/completions`;
    const adoption = spawnSync(process.execPath, [adopter, path('host'), endpoint,
      transport === 'https' ? 'remote' : 'local', certPath, '--result-answer',
      `--base-environment=${runtime.environment}`,
      `--model-items=${count}`,
      ...(options.immediate ? [] : ['--delegate-model']),
      ...(options.secondModelScope ? ['--second-model-scope'] : []),
      ...(options.permitCancellation ? ['--allow-run-cancellation'] : []),
      ...(successfulStopPeer === undefined ? [] : ['--hold-provider']),
      ...(acquired ? [`--acquired-duckdb=${sourceDatabase}`, `--source-environment=${runtime.sourceEnvironment}`] : []),
      ...(options.sourceDeny ? ['--deny-acquired-source-read'] : [])],
    {stdio: 'inherit', timeout: 30000});
    assert.ifError(adoption.error);
    assert.equal(adoption.status, 0, 'Native Model adoption failed');
    save('adopted-model-endpoint.json', endpoint);
  }
  setDefaultCACertificates([...getCACertificates('default'), certificate.toString('utf8')]);
}
const execute = async () => { try {
  const open = async () => {
  if (adopted) await openAdoptedModelProvider();
  const observation = telemetry?.connection ?? hostObservation;
  if (transport === 'https') {
    const authenticate = (header: string | undefined) => header === 'Bearer fixture-owner' ? owner :
      header === 'Bearer fixture-metadata-only' ? 'fixture-metadata-only' : undefined;
    let opening = true;
    host = await openInstalledRemoteHttpHost({directory: path('host'), authenticate, observation,
      authorization: {principal: owner, connection: 'cli',
        realization: acquired ? 'duckdb-acquired' : 'source-free-values',
        currentAccount(principal) {
          if (principal !== owner || (!opening && phase === 'missing-account-review')) return;
          if (stopAccount === 'withdrawn' || stopAccount === 'denied') {
            stopAccount = 'denied';
            return;
          }
          return readFileSync(path('host/source/account.json'));
        },
        observe: checkpointAuthorization.observe}});
    opening = false;
    server = createServer({key: readFileSync(path('host.key')), cert: readFileSync(path('host.crt'))}, host.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', durability: 'durable',
      endpoint: `https://127.0.0.1:${(server!.address() as AddressInfo).port}/`,
      token: options.sourceCaptureReadAs === 'foreign-principal' ? 'fixture-metadata-only' : 'fixture-owner',
      ...(telemetry === undefined ? {} : {traceContext: () => options.observation!.parent})});
  } else if (adopted) {
    client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: path('host'), observation, authorization: {observe: checkpointAuthorization.observe}}});
  } else if (options.projectFiles) {
    const {directory: stateDir, ...options} = installation;
    client = await openLocal({stateDir, durability: 'durable', installation: {...options, observation}});
  } else client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {...installation, observation}});
  };
  if (telemetryContext === undefined) await open();
  else await telemetryContext.context.with(telemetryContext.parent, open);
  const signer = checkpointSigner();
  if (options.projectFiles) {
    const ref = phase === 'wait'
      ? (await client!.sql('SELECT path FROM LIST_FILES(files)')).ref
      : read<ResultReference>('file-result.json');
    if (phase === 'wait') save('file-result.json', ref);
    const inventory = await (await client!.attach(ref.run)).result(ref.resultName).all();
    assert.deepEqual(inventory, [{path: 'alpha'}]);
    projectSourceReport = {ref, inventory};
  }
  if (options.expectCaptureReleased) {
    const stopped = read<{runId: string}>('source-capture-stopped.json');
    const audit = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
    try {
      const reservation = audit.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_source_capture_reservations' AND record_key = ?");
      await until(() => reservation.get(stopped.runId) === undefined);
    } finally {audit.close();}
  }
  if (probeLegacySourceRead) {
    const original = read<CheckpointSummary>('model_invocation-summary.json');
    await client!.reviewCheckpoint(original);
    assert.fail('An old Checkpoint reader opened a combined Host root');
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
    assert.equal(writes, 0);
    assert.deepEqual(codes, {
      submission: scopeChanged && transport === 'https' ? 'ClientHostFailure' : 'ClientConnectionDenied',
      result: 'ClientConnectionDenied',
    });
    return;
  }
  if (phase === 'batch-model-answers') {
    const runs: Run[] = [];
    for (const id of ['a', 'b', 'c']) {
      const submissionRef = client!.newSubmission({nonce: `batch-${id}`});
      const selected = await client!.start(program, {submissionRef});
      await until(async () => (await selected.status()).status === 'waiting_checkpoint' || undefined);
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
    function retainedIntents() {
      const database = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
      try {
        const read = database.prepare("SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'client_runs'");
        const byRun = new Map(read.all().map(row => {
          const body = JSON.parse(String(row.body));
          const checkpoint = JSON.parse(body.checkpoint);
          return [JSON.parse(body.run_definition).run_definition_cid,
            {resolutionCid: checkpoint.resolution_cid,
              intent: checkpoint.resume_intent}];
        }));
        return runs.map(value => byRun.get(value.ref.runDefinitionCid));
      } finally {database.close();}
    }
    const first = await client!.resolveCheckpoints([approveA, {...approveA, checkpointCid: c.checkpointCid}, approveB]);
    const pending = await client!.checkpoints();
    assert.deepEqual(pending.items, [c]);
    const before = retainedIntents();
    assert.ok(before[0]?.intent);
    assert.ok(before[1]?.intent);
    assert.notEqual(before[0]?.resolutionCid, before[1]?.resolutionCid);
    assert.equal(before[0]?.resolutionCid, first.results[0].resolutionCid);
    assert.equal(before[1]?.resolutionCid, first.results[2].resolutionCid);
    assert.equal(before[2]?.intent, null);
    assert.equal(before[2]?.resolutionCid, null);
    const second = await client!.resolveCheckpoints([approveA, rejectB, rejectC]);
    const after = retainedIntents();
    assert.deepEqual(after.slice(0, 2), before.slice(0, 2));
    assert.equal(after[2]?.intent, null);
    assert.ok(after[2]?.resolutionCid);
    assert.deepEqual((await client!.checkpoints()).items, []);
    const statuses = await Promise.all(runs.map(async value => (await value.status()).status));
    assert.equal(calls().length, 0);
    output({first: first.results, second: second.results, statuses});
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
    await assertSeparateReviewDisclosure(summary);
    output({runId: state.run_id, status: state.status});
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
  if (phase === 'missing-account-review') {
    assert.equal(transport, 'https');
    const original = read<CheckpointSummary>('model_invocation-summary.json');
    const {items} = await client!.checkpoints();
    const summary = items.find(item => item.checkpointCid === original.checkpointCid);
    assert.ok(summary);
    assert.deepEqual(summary, original);
    const review = await client!.reviewCheckpoint(summary);
    assert.equal(new TextDecoder().decode(review.bytes), read<string>('original-model-review.json'));
    assert.throws(() => client!.newSubmission(), {code: 'SubmissionEpochUnavailable'});
    await assert.rejects(client!.start(program, {submissionRef: read<SubmissionReference>('submission-ref.json')}),
      {code: 'SubmissionEpochUnavailable'});
    assert.deepEqual(observations.filter(event => event.name === 'submission_epoch_unavailable')
      .map(event => event.detail), [{reason: 'account_missing'}]);
    const resolution = options.accountlessAnswer === undefined ? undefined :
      await client!.resolveCheckpoints([{checkpoint: summary, decision: options.accountlessAnswer}], {signer});
    output({checkpointCid: summary.checkpointCid, reviewBytes: review.bytes.byteLength, resolution});
    return;
  }
  if (phase === 'cold-batch-answers' || phase === 'cold-batch-wait') {
    const runs: Run[] = [];
    const inputs = phase === 'cold-batch-wait' ? coldBatchInputs.slice(0, 2) : coldBatchInputs;
    for (const [index, text] of inputs.entries()) {
      const submissionRef = client!.newSubmission({nonce: `cold-batch-${index}`});
      const run = await client!.start({...program, stages: [modelStage(unitId, [text])]}, {submissionRef});
      await until(async () => (await run.status()).status === 'waiting_checkpoint' || undefined);
      runs.push(run);
    }
    const {items} = await client!.checkpoints();
    assert.equal(items.length, runs.length);
    if (phase === 'cold-batch-wait') {
      const originals = await Promise.all(runs.map(async run => ({ref: run.ref, runId: (await run.status()).run_id})));
      save('cold-batch-runs.json', originals);
      output({runs: originals});
      return;
    }
    const answers = runs.map((run, index) => {
      const checkpoint = items.find(item => item.subject.kind === 'run_unit' &&
        item.subject.runDefinitionCid === run.ref.runDefinitionCid);
      assert.ok(checkpoint);
      return signCheckpointAnswer(checkpoint, index < 2 ? 'approved' : 'rejected', signer);
    });
    const resolution = await client!.resolveCheckpoints(await Promise.all(answers));
    const states = await Promise.all(runs.map(run => run.status()));
    const originals = runs.map((run, index) => ({ref: run.ref, runId: states[index].run_id}));
    save('cold-batch-runs.json', originals);
    output({resolution, runs: originals, statuses: states.map(state => state.status)});
    return;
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
  if (phase === 'cold-batch-reopen') {
    const originals = read<{ref: RunReference; runId: string}[]>('cold-batch-runs.json');
    const runs = await Promise.all(originals.map(async ({ref}) => {
      const run = await client!.attach(ref);
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
      return {ref: run.ref, runId: state.run_id, status: state.status};
    }));
    output({runs});
    return;
  }
  if (phase === 'evidence-capacity') {
    const {batches} = options;
    assert.ok(batches !== undefined && Number.isSafeInteger(batches) && batches > 0);
    for (let batch = 1; batch <= batches; batch++) {
      capacityBatch = batch;
      const submissionRef = client!.newSubmission({nonce: `evidence-capacity-${batch}`});
      run = await client!.start(program, {submissionRef});
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
      assert.equal(state.status, 'succeeded', `Run ${batch} of ${batches}`);
      const rows = await run.result('answer').all();
      assert.equal(rows.length, count);
    }
    output({status: 'succeeded', batches});
    return;
  }
  if (changePreparationAuthority) {
    changePreparationOnCommit = true;
    try {
      const submissionRef = client!.newSubmission({nonce: 'switch-to-delegate'});
      await assert.rejects(client!.start(program, {submissionRef}), error => {
        assert.equal((error as ErrorDetail).code, 'SubmissionUnknown');
        assert.equal((error as ErrorDetail).cause?.code, 'ClientRequestLookupDenied');
        return true;
      });
      assert.equal(preparationAuthorityChanged, true);
    } finally {
      changePreparationOnCommit = false;
      DatabaseSync.prototype.exec = originalSqliteExec;
    }
    const journal = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
    try {
      assert.equal(journal.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs'").get(), undefined);
    } finally {journal.close();}
    assert.equal(calls().length, 0);
    output({preparationRefused: true});
    return;
  }
  if (phase === 'preparation-delegate') {
    const submissionRef = existsSync(path('delegated-submission.json'))
      ? read<SubmissionReference>('delegated-submission.json')
      : client!.newSubmission({nonce: 'delegated-model-preparation'});
    save('delegated-submission.json', submissionRef);
    await assert.rejects(client!.start(program, {submissionRef}), error => {
      assert.equal((error as ErrorDetail).code, 'SubmissionPreparationFailed');
      return true;
    });
    const receipt = await client!.lookupSubmission(submissionRef);
    assert.equal(receipt.kind, 'preparation_failed');
    if (receipt.kind !== 'preparation_failed') throw new Error('ExpectedPreparationRefusal');
    await assert.rejects(client!.start(program, {requestId: 'delegated-model-name'}), error => {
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
    if (successfulStopPeer !== undefined) {
      const submissionRef = client!.newSubmission({nonce: 'ordinary-model-stop'});
      const starting = client!.start(program, {submissionRef, signal});
      try {
        await Promise.race([successfulStopPeer.entered.promise, starting.then(() =>
          assert.fail('The original submission finished before the held provider'))]);
        const admission = await client!.lookupSubmission(submissionRef, {signal});
        assert.equal(admission.kind, 'ready');
        const running = await client!.attach(admission.admission.ref, {signal});
        const before = await running.status({signal});
        assert.equal(before.status, 'running');
        assert.ok(before.control);
        assert.equal(before.control.physical_stop, 'unknown');
        expectedRevision = before.control.revision + (options.withdrawAccountAfterSave ? 0 : 1);
        successfulStopPeer.release.resolve();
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
        successfulStopPeer.release.resolve();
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
    run = await client!.start(program);
    // Publication may be visible before the physical stop increments control.
    const state = await until(async () => {
      const observed = await run!.status();
      return observed.control?.physical_stop === 'confirmed' ? observed : undefined;
    });
    assert.ok(state, 'The ordinary owner must receive a confirmed physical stop and its control revision');
    assert.equal(state.status, 'succeeded');
    const expectedRevision = state.control!.revision;
    const result = await run.cancel({cancelId: 'ordinary-no-grant', expectedRevision});
    assert.equal(result.kind, 'already_satisfied');
    assert.equal(result.cancellation.kind, 'already_terminal');
    assert.equal(result.cancellation.revision, expectedRevision);
    assert.deepEqual(await run.lookupCancellation(result.cancellation.cancelRef),
      {kind: 'found', cancellation: result.cancellation});
    output({status: state.status, cancellation: result.cancellation.kind});
    return;
  }
  try {
    const lookupOnly = phase === 'lookup-cancel-commit-loss' ||
      phase === 'resume-cancelled-contended';
    if (!existsSync(path('submission-ref.json'))) {
      assert.equal(lookupOnly, false, 'original cancellation lookup must retain submission custody');
      save('submission-ref.json', client!.newSubmission({nonce: 'public-model-resume'}));
    }
    const submissionRef = read<SubmissionReference>('submission-ref.json');
    if (phase === 'approve-replacement-probe') {
      const original = read<RunReference>('run.json');
      await assert.rejects(client!.start(program, {submissionRef}), error => {
        assert.equal((error as ErrorDetail).code, 'SubmissionConflict');
        const attempt = getSubmissionAttempt(error) as {reason?: string; submissionRef?: SubmissionReference} | undefined;
        assert.equal(attempt?.reason, 'model_provider_selection');
        assert.deepEqual(attempt?.submissionRef, submissionRef);
        return true;
      });
      const observed = await client!.lookupSubmission(submissionRef);
      assert.equal(observed.kind, 'ready');
      assert.deepEqual(observed.admission.ref, original);
      run = await client!.attach(original);
    } else run = lookupOnly ? await client!.attach(read<RunReference>('run.json')) : await client!.start(program, {submissionRef});
    if (existsSync(path('run.json'))) {
      const original = read<RunReference>('run.json');
      assert.deepEqual(run!.ref, original);
    } else save('run.json', run!.ref);
  } catch (error) {
    // Failure-only diagnostic through the real Core reader. Public check()
    // accepts text/SQL, so it cannot diagnose this JSON Program directly.
    // This never substitutes for public submission or establishes a pass.
    if (!acquired && !options.projectFiles && diagnosticMoon !== undefined) {
      try {
        const wire = modelInstallation.environmentWire;
        const environment = diagnosticMoon.clientProgramCheckEnvironment(wire,
          JSON.parse(wire).evidence_bundle_cid,
          false, false, true, false, false, false, false);
        assert.ok(environment, 'DiagnosticModelEnvironmentRejected');
        const outcome = diagnosticMoon.clientProgramPrepareEffectFreeWithParameters(
          JSON.stringify(program), 'json', environment, undefined);
        observations.push({name: 'core_json_preparation_diagnostic', detail: {
          code: diagnosticMoon.clientProgramPreparationIssueCode(outcome),
          issue: inspect(diagnosticMoon.clientProgramPreparationIssue(outcome), {depth: 10}),
        }});
      } catch (checkError) {
        observations.push({name: 'core_json_preparation_diagnostic_failed',
          detail: {code: (checkError as ErrorDetail).code, message: (checkError as ErrorDetail).message}});
      }
    }
    throw error;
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
    await assertSeparateReviewDisclosure(summary);
    assert.equal(calls().length, options.expectedPriorCalls ?? 0);
    assert.equal(typeof (summary.subject as RunSubject).runId, 'string');
    assert.ok((summary.subject as RunSubject).runId.length > 0);
    assert.equal((summary.subject as RunSubject).runDefinitionCid, run!.ref.runDefinitionCid);
    assert.equal(summary.requiredArtifact.type, 'model_invocation_scope');
    assert.deepEqual(summary.requirements, ['invocation_scope_approved']);
    assert.equal(review.displayed_scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
    assert.equal(review.displayed_scope.model_call_slot_cids.length, count);
    if (options.assertModelInputReleased) {
      await until(() => observations.filter(value => value.name === 'model_input_custody_changed')
        .at(-1)?.detail.retainedInputs === 0);
    }
    const state = await run!.status();
    assert.equal(state.run_id, (summary.subject as RunSubject).runId);
    if (options.finishWaitingModel !== undefined) {
      assert.equal(state.status, 'waiting_checkpoint');
      const audit = new DatabaseSync(path('host/state/client.sqlite3'), {readOnly: true});
      try {
        const reservation = audit.prepare(`SELECT 1 FROM actql_records
          WHERE namespace = 'client_source_capture_reservations' AND record_key = ?`);
        assert.ok(reservation.get(state.run_id));
        const cancellation = options.finishWaitingModel === 'cancel'
          ? await cancelPausedModelRun(run!, deadline)
          : undefined;
        const closed = await until(async () => {
          const observed = await run!.status();
          return observed.status === 'cancelled' ? observed : undefined;
        });
        assert.equal(closed.run_id, state.run_id);
        await until(() => reservation.get(state.run_id) === undefined);
        output({runId: closed.run_id, status: closed.status, sourceCaptureReleased: true, cancellation});
        return;
      } finally {audit.close();}
    }
    output({summary, review, runId: state.run_id, status: state.status});
  } else {
    let resolution: Awaited<ReturnType<Client['resolveCheckpoints']>> | undefined;
    let cancellationRecovery: {cancelRef: CancelRef; first?: unknown; second?: unknown; unknownCode?: string} | undefined;
    if (phase.startsWith('approve') || phase === 'reject') {
      const kind = 'model_invocation';
      const summary = read<CheckpointSummary>(`${kind}-summary.json`);
      resolution = await client!.resolveCheckpoints([{checkpoint: summary,
        decision: phase === 'reject' ? 'rejected' : 'approved'}], {signer});
      save(`${kind}-signed.json`, resolution.signed);
      assert.equal(resolution.results[0].status, 'committed');
    } else if (phase === 'duplicate') {
      resolution = await client!.resolveCheckpoints(read<ResolveItem[]>('model_invocation-signed.json'));
    } else if (phase === 'cancel' || phase.startsWith('cancel-unknown')) {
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
    else if (phase === 'cancel-commit-loss' || phase === 'cancel-before-stop-commit-loss') {
      cancellationRecovery = phase === 'cancel-commit-loss' ? await cancelWithCommitReplyLoss()
        : (await until(() => existsSync(path('cancel-before-stop-observation.json'))
          ? read<{recovery: Awaited<ReturnType<typeof cancelWithCommitReplyLoss>>}>('cancel-before-stop-observation.json') : undefined)).recovery;
      if (options.providerReplyLoss) await until(unknownRunRetained);
      else if (options.commitLoss === 'after') await until(async () => {
        const state = await run!.status();
        return state.status === 'cancelled' ? state : undefined;
      });
    } else if (phase === 'lookup-cancel-commit-loss') {
      const cancelRef = read<CancelRef>('cancel-ref.json');
      const first = await run!.lookupCancellation(cancelRef);
      const second = await run!.lookupCancellation(cancelRef);
      assert.deepEqual(second, first);
      cancellationRecovery = {cancelRef, first, second};
      if (options.expectedModelUnknown) await until(unknownRunRetained);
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
        await assert.rejects(run!.cancel({expectedRevision}), cause => {
          assert.equal((cause as ErrorDetail).code, 'CancellationUnknown');
          return true;
        });
        await assert.rejects(run!.status(), {code: 'ClientHostFailure'});
        output({cancellationRefused: true, statusRefused: true});
      } else {
        const cancellation = await run!.cancel({expectedRevision});
        log('recovery-order.jsonl', {event: 'cancellation_returned', cancellation});
        if (options.recoveryCommitMode === undefined) assert.equal(cancellation.kind, 'accepted');
        const terminal = await run!.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
        output({runId: terminal.run_id, status: terminal.status, control: terminal.control, cancellation});
      }
    } else if (cancellationRecovery !== undefined) {
      const state = await run!.status();
      output({runId: state.run_id, status: state.status, control: state.control, cancellationRecovery});
    } else if (phase === 'cancel-unknown-during-lease') {
      const state = await run!.status();
      output({runId: state.run_id, status: state.status, control: state.control});
    } else if (phase === 'cancel-unknown' || phase === 'resume-cancelled-contended') {
      const state = await until(async () => {
        const current = await run!.status();
        return current.status === 'needs_reconciliation' ? current : undefined;
      });
      if (options.assertModelInputReleased) {
        await until(() => observations.filter(value => value.name === 'model_input_custody_changed')
          .at(-1)?.detail.retainedInputs === 0);
      }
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
      await assert.rejects(client!.reviewCheckpoint(summary), {code: 'CheckpointReviewTooLarge'});
      const state = await run!.status();
      output({runId: state.run_id, status: state.status});
    } else if (phase === 'approve-deferred') {
      const state = await run!.status();
      output({runId: state.run_id, status: state.status, resolution});
    } else if (phase === 'approve-replacement-probe') {
      const refusal = await until(() => observations.find(value => value.name === 'model_resume_failed' &&
        value.detail?.code === 'ClientModelProviderSelectionChanged'), {allowFailed: true});
      const state = await run!.status();
      assert.equal(state.status, 'failed');
      assert.equal(refusal.detail.ref!.runDefinitionCid, run!.ref.runDefinitionCid);
      output({runId: state.run_id, status: state.status, replayConflict: true, resolution});
    } else if (phase === 'resume-refusal') {
      const status = await until(async () => {
        const state = await run!.status();
        return state.status === 'needs_reconciliation' || observations.some(value => value.name === 'model_resume_failed')
          ? state.status : undefined;
      });
      output({status, refused: true});
    } else if (phase === 'probe' || phase.endsWith('-probe')) {
      await new Promise(resolve => setTimeout(resolve, 250));
      const state = await run!.status();
      output({runId: state.run_id, status: state.status});
    } else {
      const terminal = await until(async () => {
        const state = await run!.wait({until: 'terminal', signal: AbortSignal.timeout(20_000)});
        return ['running', 'resuming', 'waiting_checkpoint'].includes(state.status) ||
          (phase.includes('cancel') || options.usageOverflow) && state.status === 'needs_reconciliation' ? undefined : state;
      });
      let rows;
      if (terminal.status === 'succeeded') rows = await run!.result('answer').all();
      else await assert.rejects(run!.result('answer').all());
      if (existsSync(path('model_invocation-summary.json')))
        await assertSeparateReviewDisclosure(read<CheckpointSummary>('model_invocation-summary.json'));
      const otherRows = options.secondModelScope && terminal.status === 'succeeded'
        ? await run!.result('other').all() : undefined;
      output({runId: terminal.run_id, status: terminal.status, rows, otherRows, resolution,
        ...(options.adopted ? {checkpoint: terminal.checkpoint ?? null, resultAvailable: terminal.result_available} : {}),
        cancellation: savedResponseCancellation});
    }
  }
} catch (error) {
  const state = phase === 'cancel-recovery-commit-refused' ? await run?.status().catch(statusError => ({
    error: (statusError as ErrorDetail).code ?? (statusError as ErrorDetail).message,
  })) : await run?.status();
  const submission = options.observeSourceModelBoundary ? getSubmissionOutcome(error) : undefined;
  output({state, error: {name: (error as ErrorDetail).name, code: (error as ErrorDetail).code, message: (error as ErrorDetail).message,
    cause: String((error as ErrorDetail).cause?.message ?? (error as ErrorDetail).cause ?? ''),
    ...(submission?.kind === 'preparation_failed' || submission?.kind === 'not_accepted'
      ? {problem: submission.problem.code} : {})}});
  throw error;
} finally {
  if (options.observeHost === true && host !== undefined && client !== undefined) {
    await until(() => hostRecords.includes('segment_ended'), {allowFailed: true});
  }
  await client?.close();
  if (server !== undefined) {
    server.closeAllConnections();
    await new Promise(resolve => server!.close(resolve));
  }
  const closeHost = await host?.close();
  if (options.withdrawAccountAfterSave) assert.deepEqual(closeHost, {pending: false});
  if (provider !== undefined) {
    const peer = provider.server;
    peer.closeAllConnections();
    if (peer.listening) await new Promise<void>((resolve, reject) => peer.close(issue => issue ? reject(issue) : resolve()));
  }
  if (host !== undefined && hostObservation !== undefined) assert.equal(hostObservation.status()?.closed, true);
  if (options.commitLoss !== undefined || options.sourceCaptureCommitLoss === true ||
      options.sourceCaptureStop !== undefined || phase === 'cancel-recovery-commit-refused' || withdrawSuccessfulStopAccount)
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
  provider?.assertHealthy();
} };
if (telemetryContext === undefined) await execute();
else await telemetryContext.context.with(telemetryContext.parent, execute);
