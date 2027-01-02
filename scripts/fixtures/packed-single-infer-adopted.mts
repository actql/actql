import assert from 'node:assert/strict';
import {execFile, execFileSync, spawn} from 'node:child_process';
import {sign} from 'node:crypto';
import {once} from 'node:events';
import {appendFileSync, existsSync, mkdirSync, readFileSync, realpathSync, renameSync, writeFileSync, writeSync} from 'node:fs';
import type {IncomingMessage} from 'node:http';
import type {AddressInfo} from 'node:net';
import {join} from 'node:path';
import {mock} from 'node:test';
import {setImmediate as nextIoTurn} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {promisify} from 'node:util';
import {ClientError, connect, type Client, type RunReference} from '@actql/node';
import {getSubmissionAttempt, signCheckpointAnswer, type CheckpointSummary} from '@actql/sdk';
import type {LocalRunObserver} from '@actql/local-node/http-host';
import type {WireSubmissionAttempt} from '@actql/client-wire';
import {expected, program} from './installed-infer-fixture.mjs';
import {instructions as acquiredInstructions, program as acquiredProgram} from './installed-acquired-infer-fixture.mjs';
import {observeCommittedUnstartedRun, withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';
import {assertRetainedCapacityQueryState, observeNativeModelCapacity, verifyNativeModelCapacity}
  from './packed-native-model-capacity.mjs';
import {observeModelProvider, readCommittedModelRunState, readFirstModelEntryBeforeSettlement, readModelStartWithoutEntry, readOriginalModelCalls,
  stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';
import {holdOriginalSnapshot} from './graph-original-carrier-cleanup.mjs';
import {graphGraftSourceSuccesses} from './graph-graft-source-input.mjs';

type PackedInferFailurePhase = 'operation' | 'client-close' | 'host-close' | 'fixture';

function reportFailurePhase(phase: PackedInferFailurePhase, failure: unknown) {
  const name = failure instanceof ClientError ? 'ClientError'
    : failure instanceof assert.AssertionError ? 'AssertionError'
    : failure instanceof DOMException && failure.name === 'AbortError' ? 'AbortError'
    : failure instanceof DOMException && failure.name === 'TimeoutError' ? 'TimeoutError'
    : failure instanceof Error ? 'Error' : 'Unknown';
  const rawCode = failure instanceof Error && 'code' in failure ? failure.code : undefined;
  const code = typeof rawCode === 'string' && /^[A-Z][A-Za-z0-9_]{0,79}$/u.test(rawCode)
    ? rawCode : undefined;
  console.error(JSON.stringify({phase, name, ...(code === undefined ? {} : {code})}));
}

const [mode, transport, input] = process.argv.slice(2);
if (mode === 'capture-first-unknown' || mode === 'capture-before-model-entry') {
  const cut = mode === 'capture-first-unknown' ? 'produce-first-unknown' : 'produce-before-model-entry';
  const producer = spawn(process.execPath, [process.argv[1]!, cut, transport!],
    {stdio: 'inherit'});
  const [code, signal] = await once(producer, 'exit');
  assert.equal(code, null);
  assert.equal(signal, 'SIGKILL');
  process.exit(0);
}
assert.ok(['success', 'cancel', 'failure', 'metadata-poll', 'capture', 'replay', 'capture-cli', 'replay-cli',
  'approval-wait', 'approval-approve',
  'approval-replay', 'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay',
  'settled-cancel', 'settled-cancel-replay', 'concurrent-admission', 'concurrent-carrier-return',
  'concurrent-admission-replay', 'concurrent-carrier-replay',
  'concurrent-capacity', 'concurrent-capacity-cli', 'model-during-body-receive',
  'capture-multi', 'replay-multi', 'capture-partial', 'replay-partial', 'capture-unknown', 'replay-unknown', 'replay-unknown-cold',
  'produce-first-unknown', 'observe-first-unknown', 'replay-first-unknown', 'complete-first-owner',
  'produce-before-model-entry', 'replay-before-model-entry',
  'capture-unstarted', 'replay-unstarted', 'decision-allow', 'decision-permit',
  'decision-defer', 'decision-reject', 'decision-foreign'].includes(mode));
assert(transport === 'local' || transport === 'http');
const hostMode = transport === 'local' ? 'local' : 'remote';
const decisionMode = mode.startsWith('decision-');
const decisionRefused = mode === 'decision-reject' || mode === 'decision-foreign';
const approval = mode.startsWith('approval-');
const approvalStop = mode.startsWith('approval-stop-');
const settledCancel = mode === 'settled-cancel';
const settledCancelReplay = mode === 'settled-cancel-replay';
const captureUnstarted = mode === 'capture-unstarted';
const replayUnstarted = mode === 'replay-unstarted';
const firstOwnerCompletes = mode === 'complete-first-owner';
const observingLiveFirstOwner = mode === 'observe-first-unknown' && input === 'continue';
const liveFirstOwner = firstOwnerCompletes || observingLiveFirstOwner;
const acquired = input === 'duckdb';
const cliCapacity = mode === 'concurrent-capacity-cli';
const attempts: WireSubmissionAttempt[] = [];
const capacityObservation = cliCapacity ? observeNativeModelCapacity(attempts) : undefined;
assert(cliCapacity ? transport === 'http' && input && !acquired :
  input === undefined || observingLiveFirstOwner || acquired && (settledCancel || settledCancelReplay));
const httpsCut = settledCancel && transport === 'http' ? {
  queued: Promise.withResolvers<void>(),
  release: Promise.withResolvers<void>(),
} : undefined;
const receiveCut = mode === 'model-during-body-receive' ? {
  received: Promise.withResolvers<void>(),
  remaining: Promise.withResolvers<void>(),
} : undefined;
assert(receiveCut === undefined || transport === 'http');
async function stageHttpsCancellation(request: IncomingMessage): Promise<void> {
  if (httpsCut === undefined || request.method !== 'POST' ||
      request.url !== '/actql/client/0.1/cancel') return;
  // Hold the original IncomingMessage at the test application's listener.
  // Its entire body arrives before the provider is released. The real
  // Host receives it at the Journal cut with no subsequent socket delivery.
  const length = Number(request.headers['content-length']);
  assert.ok(Number.isSafeInteger(length) && length > 0 && length < request.readableHighWaterMark);
  while (!request.complete) {
    assert.ok(!request.destroyed);
    await nextIoTurn();
  }
  assert.equal(request.readableLength, length);
  httpsCut.queued.resolve();
  await httpsCut.release.promise;
}
const metadataPoll = mode === 'metadata-poll';
const metadataRuns = 26;
const concurrentAdmission = mode === 'concurrent-admission';
const concurrentCarrierReturn = mode === 'concurrent-carrier-return';
const concurrentCapacity = mode === 'concurrent-capacity' || cliCapacity;
const concurrentReplay = mode === 'concurrent-admission-replay' || mode === 'concurrent-carrier-replay';
const beforeModelEntry = mode === 'produce-before-model-entry';
const replayBeforeModelEntry = mode === 'replay-before-model-entry';
assert(!(concurrentAdmission || concurrentCarrierReturn || concurrentReplay) || transport === 'http');
const physicalStarts: RunReference[] = [];
const observeStarts: LocalRunObserver = (event, detail) => {
  capacityObservation?.observe(event, detail);
  if (event !== 'physical_start_reserved') return;
  const {ref} = detail;
  physicalStarts.push(ref);
  if (beforeModelEntry) {
    assert.equal(calls, 0);
    const original = readModelStartWithoutEntry(join(directory, 'state/client.sqlite3'));
    save('before-model-entry.json', {pid: process.pid, ref, original});
    process.kill(process.pid, 'SIGKILL');
  }
};
const held = mode === 'cancel' || mode === 'approval-stop-cancel' || settledCancel || metadataPoll ||
  concurrentAdmission || concurrentCarrierReturn || concurrentCapacity || receiveCut !== undefined;
const waiting = mode === 'approval-wait' || mode === 'approval-stop-wait' || mode === 'decision-defer';
const partial = mode === 'capture-partial' || mode === 'replay-partial';
const coldUnknown = mode === 'replay-unknown-cold';
const cliReplay = mode === 'replay-cli';
const unknown = mode === 'capture-unknown' || mode === 'replay-unknown' || coldUnknown;
const firstUnknown = mode === 'produce-first-unknown' || mode === 'observe-first-unknown' ||
  mode === 'replay-first-unknown' || firstOwnerCompletes;
const interrupted = partial || unknown || (firstUnknown && !firstOwnerCompletes);
const multiSlot = mode === 'capture-multi' || mode === 'replay-multi' || interrupted || firstOwnerCompletes;
const captureMode = liveFirstOwner ? 'complete-first-owner' : firstUnknown ? 'capture-first-unknown' : unknown ? 'capture-unknown'
  : partial ? 'capture-partial' : multiSlot ? 'capture-multi' : cliReplay || mode === 'capture-cli' ? 'capture-cli' : 'capture';
const captureCalls = unknown ? 2 : multiSlot && !partial && !firstUnknown ? 3 : 1;
const capturing = (mode === captureMode && !firstOwnerCompletes) || mode === 'produce-first-unknown';
const captureReplay = mode === 'replay' || cliReplay || mode === 'replay-multi' || mode === 'replay-partial' ||
  mode === 'replay-unknown' || coldUnknown || (firstUnknown && !capturing && !firstOwnerCompletes);
const approvalReplay = mode === 'approval-replay' || mode === 'approval-stop-replay';
const cold = captureReplay || approvalReplay || settledCancelReplay || concurrentReplay || replayBeforeModelEntry;
const reopening = cold || replayUnstarted || mode === 'approval-approve' || mode === 'approval-stop-cancel';
const overrun = mode === 'failure';
const valuesProgram = structuredClone(program);
const text = approval ? 'urgent e\u0301 \u00e9\r\nline' : 'urgent';
const slots = [{id: 'a', text, risk: 'high'}];
if (multiSlot) {
  slots.push({id: 'b', text: 'routine', risk: 'low'}, {id: 'c', text: 'moderate', risk: 'medium'});
}
const steps = valuesProgram.stages[0]!.steps;
steps[0]!.values!.rows = slots.map(({id, text}) => ({id, text}));
if (multiSlot) {
  const singleRowFilter = steps.findIndex(step => step.filter !== undefined);
  assert.ok(singleRowFilter >= 0);
  steps.splice(singleRowFilter, 1);
}
const expectedRows = multiSlot ? slots.map(({id, risk}) => ({
  assessment: {input_key: {id}, outcome: 'ok', value: {reason: null, risk}},
})) : expected;
const submittedProgram = acquired ? acquiredProgram : valuesProgram;
const capacityQuery = 'SELECT 17 AS id |> RESULT answer';
function secondCapacityProgram() {
  const secondInput = structuredClone(valuesProgram);
  const steps = secondInput.stages[0]!.steps;
  const secondId = 'second-model';
  steps[0]!.values!.rows[0]!.id = secondId;
  const predicate = steps.find(step => step.filter !== undefined)!.filter!.eq[1];
  assert(predicate && 'literal' in predicate);
  predicate.literal = secondId;
  return secondInput;
}
const parent = realpathSync(process.cwd());
const directory = join(parent, transport, beforeModelEntry || replayBeforeModelEntry ? 'before-model-entry' :
  acquired ? 'settled-cancel-duckdb' :
  approvalStop ? 'approval-stop' : approval ? 'approval' : captureReplay || firstUnknown ? captureMode :
    settledCancelReplay ? 'settled-cancel' : replayUnstarted ? 'capture-unstarted' :
      mode === 'concurrent-admission-replay' ? 'concurrent-admission' :
        mode === 'concurrent-carrier-replay' ? 'concurrent-carrier-return' : mode);
const databaseName = 'acquired-records.duckdb';
const boundaryPath = join(parent, `${captureMode}-boundary-${transport}.json`);
type SettlementCut = {attemptCid: string; slot: number; runDefinitionCid: string; runId: string};
type CaptureBoundary = SettlementCut & {boundary: string; calls: number; pid: number};
let firstSettlement: SettlementCut | undefined;
function stopCaptured(boundary: string, settlement: SettlementCut): never {
  assert.equal(calls, captureCalls);
  const captured: CaptureBoundary = {boundary, ...settlement, calls, pid: process.pid};
  writeFileSync(boundaryPath, JSON.stringify(captured), {flag: 'wx', mode: 0o600});
  writeSync(1, JSON.stringify({mode, transport, ...captured}) + '\n');
  process.exit(0);
}
const certificateRoot = join(parent, transport, 'adopted-tls');
mkdirSync(certificateRoot, {recursive: true, mode: 0o700});
const certificatePath = join(certificateRoot, 'host.crt');
const keyPath = join(certificateRoot, 'host.key');
if (!existsSync(certificatePath)) {
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', keyPath, '-out', certificatePath, '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {stdio: 'ignore'});
}
const tls = {key: readFileSync(keyPath), cert: readFileSync(certificatePath)};
const read = <T,>(name: string): T => JSON.parse(readFileSync(join(directory, name), 'utf8'));
const save = (name: string, value: unknown) => writeFileSync(join(directory, name), JSON.stringify(value),
  {flag: 'wx', mode: 0o600});
const priorCertificates = getCACertificates('default');
const peerEntered = Promise.withResolvers<void>();
const secondPeerEntered = Promise.withResolvers<void>();
const releasePeer = Promise.withResolvers<void>();
let liveObserver: {observe(): void; result: Promise<void>; stop(): void} | undefined;
let calls = 0;
// A cold observation never dispatches. Only the explicit same-ref start
// below can continue the untouched slots of this Allow fixture.
let continuing: {original: ReturnType<typeof readOriginalModelCalls>; runDefinitionCid: string;
  startSlot: number; attempts: string[]} | undefined;
let decisions = 0;
let decisionArtifact: string | null | undefined;
const peer = packedInferHttpPeer(tls, async input => {
  const ordinal = metadataPoll || concurrentCapacity ? 0 : (continuing?.startSlot ?? 0) + calls;
  const slot = slots[ordinal];
  calls++;
  assert.ok(!waiting && (!cold || continuing !== undefined) && !captureUnstarted, 'Provider dispatch requires a live Model attempt');
  assert.ok(slot, 'a call must match an authored slot');
  assert.equal(input, slot.text);
  if (continuing) {
    const current = readOriginalModelCalls(join(directory, 'state/client.sqlite3'),
      continuing.runDefinitionCid, slots.length);
    assert.equal(current.runId, continuing.original.runId);
    assert.deepEqual(current.calls.slice(0, continuing.startSlot), continuing.original.calls.slice(0, continuing.startSlot));
    assert.equal(continuing.original.calls[ordinal]?.kind, 'unsent');
    const entry = current.calls[ordinal]!;
    assert.equal(entry.kind, 'unknown');
    continuing.attempts.push(entry.attemptCid);
  }
  appendFileSync(join(parent, 'provider-calls.jsonl'),
    JSON.stringify({mode: firstUnknown ? captureMode : mode, transport,
      ...(acquired || interrupted ? {input} : {})}) + '\n');
  if (mode === 'produce-first-unknown' || (firstOwnerCompletes && calls === 1)) {
    assert.equal(calls, 1);
    const entry = readFirstModelEntryBeforeSettlement(join(directory, 'state/client.sqlite3'));
    const captured: CaptureBoundary = {boundary: firstOwnerCompletes ? 'first_provider_response_pending' :
      'first_provider_response_lost',
      ...entry, calls, pid: process.pid};
    writeFileSync(boundaryPath, JSON.stringify(captured), {flag: 'wx', mode: 0o600});
    assert(liveObserver);
    liveObserver.observe();
    await liveObserver.result;
    writeSync(1, JSON.stringify({mode: captureMode, transport, ...captured}) + '\n');
    if (!firstOwnerCompletes) {
      process.kill(process.pid, 'SIGKILL');
      await new Promise<never>(() => {});
    }
  }
  if (mode === 'capture-unknown' && calls === 2) {
    assert(firstSettlement, 'the first response must be committed before the second provider call');
    stopCaptured('provider_response_lost', firstSettlement);
  }
  if (held) {
    peerEntered.resolve();
    if (calls === 2) secondPeerEntered.resolve();
    await releasePeer.promise;
  }
  return {id: multiSlot ? `packed-request-${slot.id}` : 'packed-request',
    risk: slot.risk, completionTokens: overrun ? 1000 : 2};
}, acquired ? {model: 'packed-acquired-risk-model', instructions: acquiredInstructions} : undefined);
const {server} = peer;
const evidence = {authorized: 0, captured: 0, recorded: 0};
const usageSelected = approval && !approvalStop;
let provider: ReturnType<typeof observeModelProvider> | undefined;
let carrierFault: ReturnType<typeof holdOriginalSnapshot> | undefined;
let verifiedCarrierOverlap = false;
try {
  const port = reopening ? Number(new URL(read<string>('model-peer.json')).port) : 0;
  if (mode !== 'observe-first-unknown') {
    await new Promise<void>((done, reject) => {
      server.once('error', reject);
      server.listen(port, '127.0.0.1', done);
    });
    if (concurrentAdmission || mode === 'cancel' || mode === 'approval-stop-cancel') {
      provider = observeModelProvider((server.address() as AddressInfo).port);
    }
  }
  if (!reopening) {
    const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
    assert(adopter);
    const endpoint = `https://localhost:${(server.address() as AddressInfo).port}/v1/chat/completions`;
    const database = acquired ? join(parent, transport, databaseName) : undefined;
    if (database !== undefined) {
      const {DuckDBInstance} = await import('@duckdb/node-api');
      const instance = await DuckDBInstance.create(database);
      const connection = await instance.connect();
      try {
        await connection.run('CREATE TABLE records(id DOUBLE, amount VARCHAR)');
        await connection.run("INSERT INTO records VALUES (1, 'urgent')");
      } finally {
        connection.closeSync();
        instance.closeSync();
      }
    }
    const graphEnvironment = concurrentCarrierReturn ? join(parent, 'model-with-graph-environment.json') : undefined;
    if (graphEnvironment !== undefined) {
      const environment = JSON.parse(readFileSync(join(parent, 'base-environment.json'), 'utf8'));
      environment.host_policy_profile.capacity = {
        max_graph_construction_edges: 1000,
        max_graph_construction_input_rows: 1000,
        max_graph_construction_nodes: 1000,
        ...environment.host_policy_profile.capacity,
      };
      writeFileSync(graphEnvironment, JSON.stringify(environment));
    }
    execFileSync(process.execPath, [adopter, directory, endpoint, hostMode, certificatePath,
      ...(graphEnvironment === undefined ? [] : ['--base-environment=' + graphEnvironment]),
      '--result-answer', ...(approval || decisionMode && mode !== 'decision-allow' ? ['--delegate-model'] : []),
      ...(database === undefined ? [] : ['--acquired-duckdb=' + database]),
      ...(multiSlot ? [`--model-items=${slots.length}`] : []),
      ...(metadataPoll ? [`--retained-model-runs=${metadataRuns}`] : []),
      ...(concurrentCapacity || (mode === 'approval-stop-wait' && transport === 'http')
        ? ['--retained-model-runs=2'] : []),
      ...(held || approvalStop ? ['--allow-run-cancellation'] : []),
      ...(held || approvalStop || firstUnknown ? ['--hold-provider'] : []),
      ...(concurrentCapacity || firstOwnerCompletes ? ['--observe-held-provider'] : [])],
    {timeout: 30000, stdio: 'inherit'});
    save('model-peer.json', endpoint);
  }
  setDefaultCACertificates([...priorCertificates, tls.cert.toString('utf8')]);
  const beforeRequest = capacityObservation?.beforeRequest ?? (
    receiveCut !== undefined ? (request: IncomingMessage) => {
      if (request.headers['x-actql-fixture-held-body'] !== '1') return;
      const read = request.read.bind(request);
      request.read = size => {
        const value = read(size);
        if (Buffer.isBuffer(value) && value.length !== 0) receiveCut.received.resolve();
        return value;
      };
    } : httpsCut === undefined ? undefined : stageHttpsCancellation);
  const ingress = hostMode === 'local' ? {mode: 'local'} as const
    : {mode: 'remote', tls, beforeRequest} as const;
  const coldDatabase = acquired && settledCancelReplay ? join(directory, databaseName) : undefined;
  const modelCredential = mode === 'replay' || cliReplay ? join(directory, 'source/model.key') : undefined;
  if (coldDatabase !== undefined) renameSync(coldDatabase, coldDatabase + '.withheld');
  let failureReported = false;
  const reportFailure = (phase: PackedInferFailurePhase, failure: unknown) => {
    failureReported = true;
    reportFailurePhase(phase, failure);
  };
  try {
    // Preserve the adopted definitions while removing the private file used
    // to lend a send. The saved settlement must suffice on a cold Host.
    if (modelCredential !== undefined) renameSync(modelCredential, modelCredential + '.withheld');
    if (cliReplay) await replayWithNativeCli();
    else await withPackedAdoptedHost({...ingress, directory,
      realization: acquired ? 'duckdb-acquired' : 'source-free-values',
      onHostCloseError: failure => reportFailure('host-close', failure),
      ...((captureReplay || concurrentAdmission || concurrentCarrierReturn || concurrentReplay || concurrentCapacity ||
        beforeModelEntry || replayBeforeModelEntry) ? {observe: observeStarts} : {}),
      inferEvidence: usageSelected ? {
        target: 'captured', kind: 'usage', destination: 'local:approval', maxBytes: 4096,
        authorizeCapture(scope) {
          evidence.authorized++;
          return scope.target === 'captured' && scope.kind === 'usage' && scope.calls.length === 1;
        },
        sink: {
          async capture(original) {
            evidence.captured++;
            save('usage-original.json', {pid: process.pid, original});
            return {status: 'complete'};
          },
          async record(receipt) {
            evidence.recorded++;
            save('usage-receipt.json', receipt);
          },
        },
      } : undefined,
      decide: decisionMode ? async (view, {signal}) => {
        assert.equal(calls, 0);
        assert.equal(view.boundary, 'activation');
        assert.equal(view.tuple.operation, 'infer');
        assert.equal(view.subject.boundary, view.boundary);
        assert.equal(view.subject.subject_cid, view.subjectArtifactCid);
        assert.deepEqual(view.requiredClaims, ['invocation_scope_approved']);
        assert.equal(view.answeringAuthorities.length, 1);
        await nextIoTurn();
        signal.throwIfAborted();
        decisions++;
        decisionArtifact = view.subjectArtifactCid;
        if (mode === 'decision-defer') return {decision: 'defer', subject: view.subject};
        return {decision: mode === 'decision-reject' ? 'reject' : 'permit', subject: view.subject,
          authority: mode === 'decision-foreign' ? 'foreign-answerer' : view.answeringAuthorities[0],
          claims: view.requiredClaims};
      } : undefined}, async options => {
      if (cliCapacity) {
        assert(options.mode === 'remote' && typeof options.token === 'string' && input);
        const result = await verifyNativeModelCapacity({binary: input, directory,
          endpoint: options.endpoint, token: options.token, certificate: certificatePath, key: keyPath,
          programs: [valuesProgram, secondCapacityProgram()], query: capacityQuery,
          providerEntries: [peerEntered.promise, secondPeerEntered.promise], releaseProvider: releasePeer.resolve,
          providerCalls: () => calls, physicalStarts, attempts, signal: AbortSignal.timeout(20000)});
        console.log(JSON.stringify({mode, transport, ...result}));
        return;
      }
      const client = await connect(options);
      try {
        await exercise(client);
        if (usageSelected) {
          const expected = mode === 'approval-approve' ? 1 : 0;
          assert.deepEqual(evidence, {authorized: expected, captured: expected, recorded: expected});
        }
      } catch (failure) {
        reportFailure('operation', failure);
        throw failure;
      } finally {
        try { await client.close(); }
        catch (failure) {
          reportFailure('client-close', failure);
          throw failure;
        }
      }
    });
    if (carrierFault !== undefined && verifiedCarrierOverlap) {
      const returned = carrierFault.status();
      assert.equal(returned.present, false);
      assert.equal(returned.reservedBytes, 0);
    }
  } catch (failure) {
    if (!failureReported) reportFailure('fixture', failure);
    capacityObservation?.reportFailure(directory);
    throw new Error('Packed inference scenario failed');
  } finally {
    if (modelCredential !== undefined && existsSync(modelCredential + '.withheld')) {
      renameSync(modelCredential + '.withheld', modelCredential);
    }
    if (coldDatabase !== undefined) renameSync(coldDatabase + '.withheld', coldDatabase);
    carrierFault?.stop();
  }
} finally {
  provider?.dispose();
  liveObserver?.stop();
  releasePeer.resolve();
  server.closeAllConnections();
  try {
    if (server.listening) await new Promise<void>((done, reject) => server.close(error => error ? reject(error) : done()));
  } finally {setDefaultCACertificates(priorCertificates);}
  if (cold && !continuing) assert.equal(calls, 0, 'cold replay must not send to the provider');
  if (decisionMode) assert.equal(decisions, mode === 'decision-allow' ? 0 : 1);
  peer.assertHealthy();
}

type SubmissionRef = ReturnType<Client['newSubmission']>;
type ConcurrentRun = {submission: SubmissionRef; ref: RunReference};
type ConcurrentRuns = {producerPid: number; model: ConcurrentRun; other: ConcurrentRun};

async function replayWithNativeCli() {
  const captured: CaptureBoundary = JSON.parse(readFileSync(boundaryPath, 'utf8'));
  assert.equal(captured.calls, 1);
  assert.equal(captured.boundary, 'infer_model_settlement_committed');
  const journal = join(directory, 'state/client.sqlite3');
  const original = readOriginalModelCalls(journal, captured.runDefinitionCid, 1);
  assert.equal(original.runId, captured.runId);
  assert.equal(original.calls[0]?.kind, 'saved');
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli && process.env.ACTQL_NATIVE_LOCAL_RUNTIME);
  const status = promisify(execFile)(cli, ['--mode', 'local', '--config-root', join(directory, 'source'),
    '--config-file', 'config.json', '--input-root', directory, 'status', captured.runId, '--json'],
  {cwd: directory, timeout: 30_000});
  const pid = status.child.pid;
  assert(pid && pid !== captured.pid);
  const {stdout} = await status;
  const observed = JSON.parse(stdout);
  assert.equal(observed.run_id, captured.runId);
  assert.equal(observed.status, 'succeeded');
  assert.equal(observed.result_available, true);
  const saved = readCommittedModelRunState(journal, captured.runDefinitionCid);
  assert.equal(saved.run_id, captured.runId);
  assert.equal(saved.status, 'succeeded');
  assert.equal(saved.control?.physical_stop, 'confirmed');
  assert.deepEqual(readOriginalModelCalls(journal, captured.runDefinitionCid, 1), original);
  assert.equal(calls, 0);
  console.log(JSON.stringify({mode, transport, runId: captured.runId, runDefinitionCid: captured.runDefinitionCid,
    producerPid: captured.pid, pid, physicalStop: saved.control?.physical_stop, calls}));
}

async function exercise(client: Client) {
  const signal = AbortSignal.timeout(20000);
  const submissionRef = reopening ? read<SubmissionRef>('submission.json') : client.newSubmission({nonce: 'packed-single-infer'});
  if (!reopening) save('submission.json', submissionRef);
  if (mode === 'observe-first-unknown') {
    assert(process.send);
    const permission = once(process, 'message', {signal});
    process.send('ready');
    const [command] = await permission;
    assert.equal(command, 'observe');
    process.disconnect?.();
  }
  if (mode === 'produce-first-unknown' || firstOwnerCompletes) {
    const child = spawn(process.execPath, [process.argv[1]!, 'observe-first-unknown', transport!,
      ...(firstOwnerCompletes ? ['continue'] : [])], {stdio: ['inherit', 'inherit', 'inherit', 'ipc']});
    const exited = once(child, 'exit');
    const ready = once(child, 'message', {signal});
    const deadline = setTimeout(() => child.kill('SIGTERM'), 30000);
    liveObserver = {
      observe: () => child.send('observe'),
      result: exited.then(([code, childSignal]) => {
        assert.equal(code, 0, 'The live observer must return the original Run');
        assert.equal(childSignal, null);
      }),
      stop: () => {
        clearTimeout(deadline);
        if (child.exitCode === null && child.signalCode === null) child.kill('SIGTERM');
      },
    };
    void liveObserver.result.catch(() => {});
    const [message] = await Promise.race([ready, exited.then(() => {
      throw new Error('The live observer exited before opening the original Host');
    })]);
    assert.equal(message, 'ready');
  }
  if (beforeModelEntry) {
    const run = await client.run(submittedProgram, {submissionRef, signal});
    await run.wait({until: 'terminal', signal});
    assert.fail('The producer must stop after the first committed physical start');
  }
  if (replayBeforeModelEntry) {
    const saved = read<{pid: number; ref: RunReference; original: ReturnType<typeof readModelStartWithoutEntry>}>(
      'before-model-entry.json');
    assert.notEqual(process.pid, saved.pid);
    const lookup = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.deepEqual(lookup.admission.ref, saved.ref);
    const run = await client.run(submittedProgram, {submissionRef, signal});
    const state = await run.status({signal});
    assert.deepEqual(run.ref, saved.ref);
    assert.equal(state.run_id, saved.original.runId);
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'unknown');
    assert.equal(state.result_available, false);
    await assert.rejects(run.result('answer').all({signal}), {code: 'ResultUnavailable'});
    const duplicate = await client.run(submittedProgram, {submissionRef, signal});
    assert.deepEqual(duplicate.ref, run.ref);
    assert.deepEqual(await duplicate.status({signal}), state);
    assert.equal(calls, 0);
    assert.deepEqual(physicalStarts, []);
    assert.deepEqual(readModelStartWithoutEntry(join(directory, 'state/client.sqlite3')), saved.original);
    console.log(JSON.stringify({mode, transport, producerPid: saved.pid, pid: process.pid, status: state.status, calls}));
    return;
  }
  if (concurrentCapacity) {
    await verifyCapacityWhileModelsWait(client, submissionRef, signal);
    return;
  }
  if (receiveCut !== undefined) {
    await verifyModelWhileBodyIsHeld(client, submissionRef, signal, receiveCut);
    return;
  }
  if (concurrentReplay) {
    const original = read<ConcurrentRuns>('concurrent-runs.json');
    assert.notEqual(original.producerPid, process.pid);
    assert.deepEqual(original.model.submission, submissionRef);
    const reopen = async ({submission, ref}: ConcurrentRun) => {
      const accepted = await client.lookupSubmission(submission, {signal});
      assert.equal(accepted.kind, 'ready');
      assert.deepEqual(accepted.submissionRef, submission);
      assert.deepEqual(accepted.admission.ref, ref);
      const run = await client.attach(ref, {signal});
      assert.deepEqual(run.ref, ref);
      return run;
    };
    const model = await reopen(original.model);
    const other = await reopen(original.other);
    const modelState = await model.status({signal});
    const otherState = await other.status({signal});
    if (mode === 'concurrent-admission-replay') {
      const stopped = read<{state: typeof modelState; pid: number}>('confirmed-stop.json');
      assert.equal(stopped.pid, original.producerPid);
      assert.deepEqual(modelState, stopped.state);
      await assert.rejects(model.result('answer').all({signal}), {code: 'ResultUnavailable'});
      assert.equal(otherState.status, 'succeeded');
      assert.deepEqual(await other.result('answer').all({signal}), [{id: 17}]);
    } else {
      assert.equal(modelState.status, 'succeeded');
      assert.deepEqual(await model.result('answer').all({signal}), expectedRows);
      assert.equal(otherState.status, 'needs_reconciliation');
      assert.equal(otherState.control?.physical_stop, 'unknown');
      assert.equal(otherState.result_available, false);
    }
    assert.equal(calls, 0);
    assert.deepEqual(physicalStarts, []);
    console.log(JSON.stringify({mode, transport, model: model.ref, other: other.ref,
      producerPid: original.producerPid, pid: process.pid, calls}));
    return;
  }
  if (captureUnstarted) {
    const restore = observeCommittedUnstartedRun(directory, false, () => {
      assert.equal(calls, 0);
      save('unstarted.json', {pid: process.pid});
      writeSync(1, JSON.stringify({mode, transport, calls, pid: process.pid}) + '\n');
      process.exit(0);
    });
    try {
      await client.run(submittedProgram, {submissionRef, signal});
      assert.fail('The original process must stop after accepting the unstarted Run');
    } finally {restore();}
  }
  if (capturing && !firstUnknown) {
    stopAfterCommittedModelSettlement({
      accepts: () => calls === (unknown ? 1 : captureCalls),
      stop(boundary, detail, runId) {
        const settlement = {...detail, runId};
        if (interrupted) assert.equal(settlement.slot, 0);
        if (unknown) firstSettlement = settlement;
        else stopCaptured(boundary, settlement);
      },
    });
  }
  const captured: CaptureBoundary | undefined = captureReplay
    ? JSON.parse(readFileSync(boundaryPath, 'utf8')) : undefined;
  const retained = captured !== undefined || replayUnstarted ? await client.lookupSubmission(submissionRef, {signal}) : undefined;
  const journal = join(directory, 'state/client.sqlite3');
  let beforeReplay: ReturnType<typeof readOriginalModelCalls> | undefined;
  if (captured !== undefined) {
    assert.equal(captured.boundary, liveFirstOwner ? 'first_provider_response_pending' :
      firstUnknown ? 'first_provider_response_lost'
      : unknown ? 'provider_response_lost' : 'infer_model_settlement_committed');
    assert.equal(captured.calls, captureCalls);
    assert.notEqual(captured.pid, process.pid);
    assert.ok(retained?.kind === 'ready', 'the capture must retain the original accepted admission');
    assert.deepEqual(retained.submissionRef, submissionRef);
    assert.equal(retained.admission.ref.runDefinitionCid, captured.runDefinitionCid);
    if (mode === 'replay') {
      const attached = await client.attach(retained.admission.ref, {signal});
      assert.deepEqual(attached.ref, retained.admission.ref);
      // Inspect the committed original before status, wait or a duplicate
      // submission can make progress on behalf of this cold attachment.
      const committed = readCommittedModelRunState(journal, captured.runDefinitionCid);
      assert.equal(committed.run_id, captured.runId);
      assert.equal(committed.status, 'succeeded');
      assert.equal(committed.control?.physical_stop, 'confirmed');
      const published = await attached.status({signal});
      assert.equal(published.status, 'succeeded');
      assert.equal(published.run_id, captured.runId);
      assert.equal(published.result_available, true);
      const waited = await attached.wait({until: 'terminal', signal});
      assert.equal(waited.run_id, captured.runId);
      assert.equal(waited.status, 'succeeded');
      assert.equal(waited.result_available, true);
      assert.deepEqual(physicalStarts, []);
      assert.equal(calls, 0);
    }
    if (interrupted) {
      beforeReplay = readOriginalModelCalls(journal, captured.runDefinitionCid, slots.length, firstUnknown);
      assert.equal(beforeReplay.runId, captured.runId);
      assert.deepEqual(beforeReplay.calls.map(call => call.kind), firstUnknown
        ? ['unknown', 'unsent', 'unsent'] : ['saved', unknown ? 'unknown' : 'unsent', coldUnknown ? 'saved' : 'unsent']);
      assert('attemptCid' in beforeReplay.calls[0]! && beforeReplay.calls[0].attemptCid === captured.attemptCid);
      const attached = await client.attach(retained.admission.ref, {signal});
      const observing = await attached.status({signal});
      assert.equal(observing.run_id, captured.runId);
      if (coldUnknown) {
        const prior = read<{pid: number; ref: RunReference; original: typeof beforeReplay}>('unknown-suffix.json');
        assert.notEqual(process.pid, prior.pid);
        assert.deepEqual(attached.ref, prior.ref);
        assert.deepEqual(beforeReplay, prior.original);
      }
      assert.equal(observing.status, mode === 'observe-first-unknown' ? 'running' : 'needs_reconciliation');
      assert.equal(observing.result_available, false);
      assert.deepEqual(readOriginalModelCalls(journal, captured.runDefinitionCid, slots.length, firstUnknown), beforeReplay);
      assert.deepEqual(physicalStarts, []);
      assert.equal(calls, 0);
    }
  }
  let unstartedRunId: string | undefined;
  if (replayUnstarted) {
    assert.notEqual(read<{pid: number}>('unstarted.json').pid, process.pid);
    assert.equal(retained?.kind, 'ready');
    assert.deepEqual(retained.submissionRef, submissionRef);
    const original = await client.attach(retained.admission.ref, {signal});
    const before = await original.status({signal});
    assert.equal(before.status, 'preparing', JSON.stringify(before));
    assert.equal(before.result_available, false);
    assert.equal(calls, 0);
    unstartedRunId = before.run_id;
  }
  if (settledCancelReplay) {
    const run = await client.run(submittedProgram, {submissionRef, signal});
    const saved = read<{ref: RunReference; state: Awaited<ReturnType<typeof run.status>>; pid: number}>('settled-cancel.json');
    assert.notEqual(process.pid, saved.pid);
    assert.deepEqual(run.ref, saved.ref);
    assert.deepEqual(await run.status({signal}), saved.state);
    await assert.rejects(run.result('answer').all({signal}));
    assert.equal(calls, 0);
    console.log(JSON.stringify({mode, transport, state: saved.state, calls}));
    return;
  }
  if (settledCancel) {
    const submitting = client.run(submittedProgram, {submissionRef, signal});
    const returned = submitting.then(run => ({run}), error => ({error}));
    try {
      await Promise.race([peerEntered.promise, returned.then(completed => {
        if ('error' in completed) throw completed.error;
        assert.fail('Model submit returned before the held provider entered');
      })]);
      const admitted = await client.lookupSubmission(submissionRef, {signal});
      assert.equal(admitted.kind, 'ready');
      const run = await client.attach(admitted.admission.ref, {signal});
      const active = await run.status({signal});
      assert.ok(active.control);
      assert.equal(active.status, 'running');
      assert.equal(active.result_available, false);
      const expectedRevision = active.control.revision;
      const committed = Promise.withResolvers<void>();
      let reachedSettlement = false;
      // The existing cut is inside the synchronous settlement turn. The
      // cancellation runs at the next scheduler yield, after its Core ACK.
      stopAfterCommittedModelSettlement({
        stop(_boundary, _detail, runId) {
          assert.equal(runId, active.run_id);
          assert.equal(calls, 1);
          reachedSettlement = true;
          committed.resolve();
          httpsCut?.release.resolve();
        },
      });
      const cancel = () => run.cancel({expectedRevision, signal});
      const cancellation = httpsCut === undefined ? committed.promise.then(cancel) : cancel();
      if (httpsCut !== undefined) {
        await Promise.race([httpsCut.queued.promise, cancellation.then(() => {
          assert.fail('HTTPS cancellation reached the Host before its settlement cut');
        })]);
      }
      releasePeer.resolve();
      const reply = await Promise.race([cancellation, returned.then(() => {
        assert.ok(reachedSettlement, 'Model submit returned before settlement');
        return cancellation;
      })]);
      assert.equal(reply.kind, 'accepted');
      assert.deepEqual(reply.cancellation.ref, run.ref);
      const completed = await returned;
      if ('error' in completed) throw completed.error;
      assert.deepEqual(completed.run.ref, admitted.admission.ref);
      const state = await completed.run.status({signal});
      assert.equal(state.run_id, active.run_id);
      assert.equal(state.status, 'cancelled', JSON.stringify(state));
      assert.ok(state.control);
      assert.equal(state.control.cancellation_requested, true);
      assert.equal(state.control.physical_stop, 'confirmed');
      assert.equal(state.control.revision, reply.cancellation.revision + 1);
      assert.equal(state.result_available, false);
      assert.equal(state.result_availability.answer.reason, 'not_published');
      await assert.rejects(completed.run.result('answer').all({signal}));
      assert.equal(calls, 1);
      save('settled-cancel.json', {ref: run.ref, state, pid: process.pid});
      console.log(JSON.stringify({mode, transport, state, calls}));
    } finally {
      httpsCut?.release.resolve();
      releasePeer.resolve();
      await returned;
    }
    return;
  }
  if (mode === 'cancel' || metadataPoll || concurrentAdmission || concurrentCarrierReturn) {
    const started = client.run(submittedProgram, {submissionRef, signal,
      ...(concurrentAdmission ? {attemptId: 'held-model-original'} : {})});
    const outcome = started.then(run => ({run}), error => ({error}));
    try {
      await Promise.race([peerEntered.promise, outcome.then(completed => {
        if ('error' in completed) throw completed.error;
        assert.fail('Model submit returned before the held provider entered');
      })]);
      const active = await client.lookupSubmission(submissionRef, {signal});
      assert.equal(active.kind, 'ready');
      const run = await client.attach(active.admission.ref, {signal});
      const returned = async () => {
        const completed = await outcome;
        if ('run' in completed) {
          assert.deepEqual(completed.run.ref, run.ref);
        } else {
          assert.ok(completed.error instanceof ClientError);
          assert.equal(completed.error.code, 'SubmissionUnknown');
        }
      };
      if (metadataPoll) {
        const initial = await run.status({signal});
        assert.equal(initial.status, 'running');
        const polls = 128;
        for (let index = 0; index < polls; index++) {
          assert.deepEqual(await run.status({signal}), initial);
        }
        assert.equal(calls, 1);
        releasePeer.resolve();
        const completed = await outcome;
        if ('error' in completed) throw completed.error;
        assert.deepEqual(completed.run.ref, run.ref);
        const observeResult = async (execution: typeof run, rows: typeof expected) => {
          const observation = AbortSignal.timeout(20_000);
          const terminal = await execution.wait({until: 'terminal', signal: observation});
          assert.equal(terminal.status, 'succeeded');
          assert.deepEqual(await execution.result('answer').all({signal: observation}), rows);
        };
        await observeResult(completed.run, expectedRows);
        const runs = metadataRuns;
        const definitions = new Set([run.ref.runDefinitionCid]);
        for (let index = 1; index < runs; index++) {
          const id = `retained-model-read-${index}`;
          const fresh = client.newSubmission({nonce: id});
          const request = structuredClone(valuesProgram);
          const sequence = request.stages[0]!.steps;
          sequence[0]!.values!.rows[0]!.id = id;
          const filter = sequence.find(step => step.filter !== undefined)!;
          const predicate = filter.filter!.eq[1];
          assert(predicate && 'literal' in predicate);
          predicate.literal = id;
          const rows = structuredClone(expected);
          rows[0]!.assessment.input_key.id = id;
          const execution = await client.run(request, {submissionRef: fresh, signal: AbortSignal.timeout(20_000)});
          assert(!definitions.has(execution.ref.runDefinitionCid));
          definitions.add(execution.ref.runDefinitionCid);
          await observeResult(execution, rows);
        }
        assert.equal(calls, runs);
        console.log(JSON.stringify({mode, transport, polls, runs, calls, pid: process.pid}));
        return;
      }
      const admitted = concurrentAdmission
        ? await admitWhileModelIsHeld(client, run, submissionRef, signal) : undefined;
      if (concurrentCarrierReturn) {
        const fault = holdOriginalSnapshot({mock}, directory, 3, 'seal');
        carrierFault = fault;
        try {
          const sample = graphGraftSourceSuccesses[0]!;
          const graphSubmission = client.newSubmission({nonce: 'graph-return-while-model-waits'});
          const graph = await client.run(sample.text, {
            format: sample.format,
            submissionRef: graphSubmission,
            signal,
          });
          const graphState = await graph.status({signal});
          assert.equal(graphState.status, 'needs_reconciliation');
          assert.equal(graphState.control?.physical_stop, 'unknown');
          const pending = fault.status();
          assert.equal(pending.failures, 1);
          assert.ok(pending.refused > 0 && pending.present && pending.reservedBytes > 0);
          assert.deepEqual(pending.original?.slice(0, 3), ['carrier', graph.ref.runDefinitionCid, '3']);
          assert.equal((await run.status({signal})).status, 'running');
          releasePeer.resolve();
          const completed = await outcome;
          if ('error' in completed) throw completed.error;
          assert.deepEqual(completed.run.ref, run.ref);
          const terminal = await run.wait({until: 'terminal', signal});
          assert.equal(terminal.status, 'succeeded');
          assert.deepEqual(await run.result('answer').all({signal}), expectedRows);
          assert.equal(calls, 1);
          assert.deepEqual(physicalStarts, [run.ref, graph.ref]);
          assert.deepEqual(fault.status(), pending);
          const original: ConcurrentRuns = {producerPid: process.pid,
            model: {submission: submissionRef, ref: run.ref}, other: {submission: graphSubmission, ref: graph.ref}};
          save('concurrent-runs.json', original);
          verifiedCarrierOverlap = true;
          console.log(JSON.stringify({mode, transport, graph: graphState.status, Model: terminal.status, calls}));
        } finally {
          fault.allowReturn();
        }
        return;
      }
      const waiting = concurrentAdmission
        ? run.wait({signal}).then(state => ({state}), error => ({error})) : undefined;
      await cancelHeldRun(run, signal, {returned});
      if (waiting !== undefined) {
        const observed = await waiting;
        if ('error' in observed) throw observed.error;
        assert.equal(observed.state.run_id, (await run.status({signal})).run_id);
        assert.equal(observed.state.status, 'needs_reconciliation');
        assert.equal(observed.state.control?.cancellation_requested, true);
        assert.deepEqual(physicalStarts.filter(ref => ref.runDefinitionCid === run.ref.runDefinitionCid),
          [run.ref], 'Same-ref replay must share the original physical start');
        assert.ok(admitted);
        const original: ConcurrentRuns = {producerPid: process.pid,
          model: {submission: submissionRef, ref: run.ref}, other: admitted};
        save('concurrent-runs.json', original);
      }
    } finally {
      releasePeer.resolve();
      await outcome;
    }
    return;
  }
  if (mode === 'replay-partial' || mode === 'replay-unknown') {
    assert(beforeReplay && captured);
    assert.equal(calls, 0);
    const account = read<{entries: {entry_id: string; outcome: string}[]}>('source/account.json');
    assert.deepEqual(read('state/account.json'), account);
    const execution = read<{contract: string}>('source/model-execution.json');
    const task = JSON.parse(execution.contract).model_task_contract_cid;
    assert.deepEqual(account.entries.find(entry => entry.entry_id === 'model-infer'), {
      entry_id: 'model-infer', outcome: 'allow', principal: {any_of: ['operator']},
      connection: {any_of: ['models/packed']}, resource: {any_of: [task]},
      operation: {any_of: ['infer']}, exclusions: [],
    });
    continuing = {original: beforeReplay, runDefinitionCid: captured.runDefinitionCid, startSlot: unknown ? 2 : 1, attempts: []};
  }
  let run;
  try {
    run = await client.run(submittedProgram, {submissionRef, signal});
  } catch (error) {
    if (!overrun || !(error instanceof ClientError) || error.code !== 'SubmissionUnknown') throw error;
    const saved = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(saved.kind, 'ready');
    run = await client.attach(saved.admission.ref, {signal});
  }
  if (retained?.kind === 'ready') assert.deepEqual(run.ref, retained.admission.ref);
  if (decisionRefused) {
    const state = await run.status({signal});
    assert.equal(state.status, 'failed');
    assert.deepEqual(state.terminal_error, {
      code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'The Host refused Model activation',
    });
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    await assert.rejects(run.result('answer').all({signal}));
    assert.equal((await client.checkpoints({signal})).items.length, 0);
    assert.equal(calls, 0);
    console.log(JSON.stringify({mode, transport, status: state.status, decisions, calls}));
    return;
  }
  if (capturing) {
    const state = await run.wait({until: 'terminal', signal});
    assert.fail(`Capture reached ${state.status} without the committed Model settlement cut`);
  }
  if (waiting) {
    const state = await run.wait({signal});
    assert.equal(state.status, 'waiting_checkpoint');
    assert.equal(state.result_available, false);
    const {items} = await client.checkpoints({signal});
    assert.equal(items.length, 1);
    const [summary] = items;
    assert.equal(summary.kind, 'model_invocation');
    assert.equal(summary.subject.kind, 'run_unit');
    assert.equal(summary.subject.runDefinitionCid, run.ref.runDefinitionCid);
    assert.equal(summary.subject.runId, state.run_id);
    if (mode === 'decision-defer') assert.equal(summary.requiredArtifact.cid, decisionArtifact);
    const reviewed = await client.reviewCheckpoint(summary, {signal});
    const review = JSON.parse(new TextDecoder().decode(reviewed.bytes));
    assert.equal(review.displayed_scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
    assert.equal(review.displayed_scope.model_call_slot_cids.length, 1);
    assert.equal(calls, 0);
    save('approval-run.json', {ref: run.ref, runId: state.run_id, summary});
    console.log(JSON.stringify({mode, transport, status: state.status, calls, runId: state.run_id}));
    return;
  }
  const original = approval && reopening
    ? read<{ref: RunReference; runId: string; summary: CheckpointSummary}>('approval-run.json') : undefined;
  if (original !== undefined) assert.deepEqual(run.ref, original.ref);
  if (mode === 'approval-approve' || mode === 'approval-stop-cancel') {
    assert(original);
    const state = await run.status({signal});
    assert.equal(state.status, 'waiting_checkpoint');
    assert.equal(state.run_id, original.runId);
    const sibling = mode === 'approval-stop-cancel' && transport === 'http'
      ? await client.run(secondCapacityProgram(), {
        submissionRef: client.newSubmission({nonce: 'held-approval-sibling'}), signal,
      }) : undefined;
    const siblingBefore = await sibling?.wait({signal});
    if (sibling !== undefined) {
      assert.notDeepEqual(sibling.ref, run.ref);
      assert.equal(siblingBefore?.status, 'waiting_checkpoint');
      assert.notEqual(siblingBefore?.run_id, original.runId);
    }
    const {native: {model_reviewer: {key_id: keyId, reviewer_id: reviewerId}}} =
      read<{native: {model_reviewer: {key_id: string; reviewer_id: string}}}>('source/model-reviewer.json');
    const privateKey = readFileSync(join(directory, 'source', keyId + '.pem'));
    const answer = await signCheckpointAnswer(original.summary, 'approved', {keyId, reviewerId,
      sign: bytes => sign(null, bytes, privateKey)});
    const committed = await client.resolveCheckpoints([answer], {signal});
    assert.equal(committed.results.length, 1);
    assert.equal(committed.results[0].status, 'committed');
    assert.equal(committed.results[0].decision, 'approved');
    assert.equal(committed.results[0].checkpointCid, original.summary.checkpointCid);
    save('signed-answer.json', {answer, resolution: committed.results[0]});
    if (mode === 'approval-stop-cancel') {
      await peerEntered.promise;
      if (sibling !== undefined) {
        const siblingState = await sibling.status({signal});
        assert.deepEqual(siblingState, siblingBefore);
        assert.ok(siblingState.control);
        const reply = await sibling.cancel({expectedRevision: siblingState.control.revision, signal});
        assert.equal(reply.kind, 'accepted');
        assert.equal(reply.cancellation.kind, 'accepted');
        assert.deepEqual(reply.cancellation.ref, sibling.ref);
        const cancelled = await sibling.status({signal});
        assert.equal(cancelled.run_id, siblingState.run_id);
        assert.equal(cancelled.control?.cancellation_requested, true);
        assert.equal(cancelled.control?.physical_stop, 'confirmed');
        assert.equal(cancelled.result_available, false);
        assert.equal(calls, 1, 'only the first Run entered the provider');
        assert.equal(provider?.closed, false, 'sibling control completed while the response was held');
      }
      await cancelHeldRun(run, signal, {runId: original.runId});
      return;
    }
  }
  if (approvalReplay) {
    type Answer = Awaited<ReturnType<typeof signCheckpointAnswer>>;
    const {answer, resolution} = read<{answer: Answer; resolution: object}>('signed-answer.json');
    const repeated = await client.resolveCheckpoints([answer], {signal});
    assert.deepEqual(repeated.results, [{...resolution, status: 'duplicate'}]);
  }
  // Start with a direct observation of the admitted Run. If that succeeds in
  // a nonterminal state, wait for the same Run to finish before checking its Result.
  const observed = cold ? await run.status({signal}) : undefined;
  if (captured !== undefined && observed !== undefined) {
    assert.equal(observed.run_id, captured.runId);
    console.log(JSON.stringify({mode, transport, observation: 'first-status', status: observed.status,
      resultAvailable: observed.result_available, calls, runId: observed.run_id}));
  }
  if (mode === 'observe-first-unknown') {
    assert(captured && observed && beforeReplay);
    assert.equal(observed.status, 'running');
    assert.equal(observed.control?.physical_stop, 'unknown');
    assert.equal(observed.result_available, false);
    assert.equal(calls, 0);
    assert.deepEqual(readOriginalModelCalls(journal, run.ref.runDefinitionCid, slots.length, true), beforeReplay);
    return;
  }
  const terminal = observed === undefined || (captureReplay && observed.status === 'running')
    ? await run.wait({until: 'terminal', signal}) : observed;
  if (interrupted && (!continuing || unknown)) {
    assert(beforeReplay && captured);
    assert.equal(terminal.status, 'needs_reconciliation');
    assert.equal(terminal.control?.physical_stop, 'unknown');
    assert.equal(terminal.result_available, false);
    assert.equal(terminal.run_id, captured.runId);
    let retainedCalls = beforeReplay;
    if (continuing) {
      assert.equal(calls, 1);
      retainedCalls = readOriginalModelCalls(journal, captured.runDefinitionCid, slots.length);
      assert.equal(retainedCalls.runId, captured.runId);
      assert.deepEqual(retainedCalls.calls.slice(0, 2), beforeReplay.calls.slice(0, 2));
      const suffix = retainedCalls.calls[2]!;
      assert.equal(suffix.kind, 'saved');
      assert.deepEqual(continuing.attempts, [suffix.attemptCid]);
      save('unknown-suffix.json', {pid: process.pid, ref: run.ref, original: retainedCalls});
    }
    await assert.rejects(run.result('answer').all({signal}), {code: 'ResultUnavailable'});
    const duplicate = await client.run(submittedProgram, {submissionRef, signal});
    assert.deepEqual(duplicate.ref, run.ref);
    assert.deepEqual(await duplicate.status({signal}), terminal);
    assert.equal(calls, continuing ? 1 : 0);
    assert.deepEqual(readOriginalModelCalls(journal, run.ref.runDefinitionCid, slots.length, firstUnknown), retainedCalls);
    console.log(JSON.stringify({mode, transport, producerPid: captured.pid,
      pid: process.pid, status: terminal.status, calls, originals: retainedCalls.calls.map(call => call.kind)}));
    return;
  }
  assert.equal(terminal.status, approvalStop ? 'needs_reconciliation' : overrun ? 'failed' : 'succeeded',
    JSON.stringify(terminal));
  assert.equal(terminal.result_available, !overrun && !approvalStop);
  if (usageSelected && original) {
    const saved = read<{pid: number; original: {subject: object; attemptCid: string;
      original: {modelCallSlotCid: string}; wires: {usage: string}}}>('usage-original.json');
    assert.equal(saved.pid === process.pid, mode === 'approval-approve');
    const {manifest} = read<{manifest: {status: string; subject: object; items: unknown[]}}>('usage-receipt.json');
    const subject = {runDefinitionCid: run.ref.runDefinitionCid, authorityScopeCid: run.ref.authorityScopeCid};
    assert.deepEqual(saved.original.subject, subject);
    assert.deepEqual(manifest.subject, subject);
    assert.equal(manifest.status, 'complete');
    const {attemptCid, original: {modelCallSlotCid}, wires} = saved.original;
    assert.deepEqual(manifest.items, [{modelCallSlotCid, attemptCid, status: 'complete'}]);
    assert.deepEqual(Object.keys(wires), ['usage']);
    const usage = JSON.parse(wires.usage);
    assert.equal(usage.model_call_slot_cid, modelCallSlotCid);
    assert.equal(usage.input_tokens, 1);
    assert.equal(usage.output_tokens, 2);
    const confirmed = readOriginalModelCalls(journal, run.ref.runDefinitionCid, 1);
    assert.equal(confirmed.runId, original.runId);
    const [call] = confirmed.calls;
    assert.equal(call.kind, 'saved');
    assert.equal(call.attemptCid, attemptCid);
    if (mode === 'approval-approve') save('usage-settlement.json', confirmed);
    else assert.deepEqual(confirmed, read('usage-settlement.json'));
  }
  if (original !== undefined) assert.equal(terminal.run_id, original.runId);
  if (captured !== undefined) assert.equal(terminal.run_id, captured.runId);
  if (unstartedRunId !== undefined) assert.equal(terminal.run_id, unstartedRunId);
  if (approvalStop) {
    const saved = read<{state: typeof terminal; pid: number}>('confirmed-stop.json');
    assert.notEqual(process.pid, saved.pid);
    assert.deepEqual(terminal, saved.state);
    await assert.rejects(run.result('answer').all({signal}));
  } else if (overrun) await assert.rejects(run.result('answer').all({signal}));
  else assert.deepEqual(await run.result('answer').all({signal}), expectedRows);
  if (continuing) {
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(calls, slots.length - 1);
    const settled = readOriginalModelCalls(journal, run.ref.runDefinitionCid, slots.length);
    assert.equal(settled.runId, continuing.original.runId);
    assert.deepEqual(settled.calls[0], continuing.original.calls[0]);
    assert.deepEqual(settled.calls.map(call => call.kind), slots.map(() => 'saved'));
    assert.deepEqual(settled.calls.slice(1).map(call => {
      assert.equal(call.kind, 'saved');
      return call.attemptCid;
    }), continuing.attempts);
    const duplicate = await client.run(submittedProgram, {submissionRef, signal});
    assert.deepEqual(duplicate.ref, run.ref);
    assert.deepEqual(await duplicate.result('answer').all({signal}), expectedRows);
    assert.equal(calls, slots.length - 1);
    assert.deepEqual(readOriginalModelCalls(journal, run.ref.runDefinitionCid, slots.length), settled);
  } else assert.equal(calls, cold ? 0 : slots.length);
  if (firstOwnerCompletes) {
    const first = JSON.parse(readFileSync(boundaryPath, 'utf8')) as CaptureBoundary;
    assert.equal(first.pid, process.pid);
    assert.equal(first.runId, terminal.run_id);
    assert.equal(first.runDefinitionCid, run.ref.runDefinitionCid);
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    const settled = readOriginalModelCalls(journal, run.ref.runDefinitionCid, slots.length);
    assert.deepEqual(settled.calls.map(call => call.kind), slots.map(() => 'saved'));
  }
  console.log(JSON.stringify({mode, transport, status: terminal.status, resultAvailable: terminal.result_available,
    calls, ref: run.ref, runId: terminal.run_id}));
}

async function verifyModelWhileBodyIsHeld(client: Client, submissionRef: SubmissionRef, signal: AbortSignal,
  cut: NonNullable<typeof receiveCut>) {
  const model = client.run(valuesProgram, {submissionRef, signal});
  let query: Promise<Awaited<ReturnType<Client['run']>>> | undefined;
  let intercept = false;
  const originalFetch = globalThis.fetch;
  const split = mock.method(globalThis, 'fetch', (input: Parameters<typeof fetch>[0], init?: RequestInit) => {
    if (!intercept || init?.method !== 'POST' || typeof init.body !== 'string' ||
        !String(input).endsWith('/actql/client/0.1/submit-intent')) return originalFetch(input, init);
    intercept = false;
    const bytes = Buffer.from(init.body);
    const offset = Math.floor(bytes.length / 2);
    assert(offset > 0);
    const headers = new Headers(init.headers);
    headers.set('content-length', String(bytes.length));
    headers.set('x-actql-fixture-held-body', '1');
    const body = new ReadableStream<Uint8Array>({
      start(stream) {
        stream.enqueue(bytes.subarray(0, offset));
      },
      async pull(stream) {
        await cut.remaining.promise;
        stream.enqueue(bytes.subarray(offset));
        stream.close();
      },
    });
    const options: RequestInit & {duplex: 'half'} = {...init, headers, body, duplex: 'half'};
    return originalFetch(input, options);
  });
  try {
    await Promise.race([peerEntered.promise, model.then(() => assert.fail('Expected a held Model response'))]);
    intercept = true;
    query = client.run(capacityQuery, {format: 'aql-text', signal,
      submissionRef: client.newSubmission({nonce: 'query-with-held-body'})});
    await Promise.race([cut.received.promise, query.then(() => assert.fail('The Query body was not held'))]);
    releasePeer.resolve();
    const modelRun = await model;
    // The competing request still owns its body buffer here. Check the
    // original terminal commit before releasing the body and fetching Results.
    const saved = readCommittedModelRunState(join(directory, 'state/client.sqlite3'),
      modelRun.ref.runDefinitionCid);
    assert.equal(saved.status, 'succeeded');
    assert.equal(saved.control?.physical_stop, 'confirmed');
    cut.remaining.resolve();
    const queryRun = await query;
    const modelState = await modelRun.wait({until: 'terminal', signal});
    assert.equal(modelState.status, 'succeeded');
    assert.equal(modelState.run_id, saved.run_id);
    assert.equal(modelState.control?.physical_stop, 'confirmed');
    assert.deepEqual(await modelRun.result('answer').all({signal}), expectedRows);
    const queryState = await queryRun.wait({until: 'terminal', signal});
    assert.equal(queryState.status, 'succeeded');
    assert.equal(queryState.control?.physical_stop, 'confirmed');
    assert.deepEqual(await queryRun.result('answer').all({signal}), [{id: 17}]);
    assert.equal(calls, 1);
  } finally {
    split.mock.restore();
    cut.remaining.resolve();
    releasePeer.resolve();
    await Promise.allSettled([model, query]);
  }
}

async function verifyCapacityWhileModelsWait(client: Client, firstSubmission: SubmissionRef, signal: AbortSignal) {
  const start = (input: typeof valuesProgram, submissionRef: SubmissionRef) =>
    client.run(input, {submissionRef, signal}).then(run => ({run}), error => ({error}));
  const awaitEntry = (entered: Promise<void>, outcome: ReturnType<typeof start>) =>
    Promise.race([entered, outcome.then(completed => {
      if ('error' in completed) throw completed.error;
      assert.fail('Model submit returned before provider entry');
    })]);
  const first = start(valuesProgram, firstSubmission);
  let second: ReturnType<typeof start> | undefined;
  try {
    await awaitEntry(peerEntered.promise, first);
    const secondSubmission = client.newSubmission({nonce: 'second-model'});
    second = start(secondCapacityProgram(), secondSubmission);
    await awaitEntry(secondPeerEntered.promise, second);

    for (const submission of [firstSubmission, secondSubmission]) {
      const accepted = await client.lookupSubmission(submission, {signal});
      assert.equal(accepted.kind, 'ready');
      const run = await client.attach(accepted.admission.ref, {signal});
      assert.equal((await run.status({signal})).status, 'running');
    }
    const querySubmission = client.newSubmission({nonce: 'query-while-two-models-wait'});
    const submitQuery = () => client.run(capacityQuery,
      {format: 'aql-text', submissionRef: querySubmission, signal});
    const query = await submitQuery();
    const state = await query.wait({until: 'terminal', signal});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await query.result('answer').all({signal}), [{id: 17}]);

    releasePeer.resolve();
    for (const completion of await Promise.all([first, second])) {
      if ('error' in completion) throw completion.error;
      assert.equal((await completion.run.wait({until: 'terminal', signal})).status, 'succeeded');
    }
    const replay = await submitQuery();
    assert.equal(getSubmissionAttempt(replay)?.kind, 'already_satisfied');
    assert.deepEqual(replay.ref, query.ref);
    assertRetainedCapacityQueryState(state, await replay.status({signal}));
    assert.deepEqual(physicalStarts.filter(ref => ref.runDefinitionCid === query.ref.runDefinitionCid), [query.ref]);
    assert.equal(calls, 2);
    console.log(JSON.stringify({mode, transport, calls, query: state.status, replay: replay.ref}));
  } finally {
    releasePeer.resolve();
    await Promise.all([first, second]);
  }
}

async function admitWhileModelIsHeld(client: Client, model: Awaited<ReturnType<Client['attach']>>,
  modelSubmission: ReturnType<Client['newSubmission']>, signal: AbortSignal) {
  const before = await model.status({signal});
  assert.equal(before.status, 'running');
  assert.equal(before.control?.physical_stop, 'unknown');

  const committed = new EventTarget();
  const restore = observeCommittedUnstartedRun(directory, false, () => committed.dispatchEvent(new Event('accepted')));
  // Keep the observations within the adopted fixture's held-provider budget.
  const admissionSignal = AbortSignal.any([signal, AbortSignal.timeout(4500)]);
  const recorded = once(committed, 'accepted', {signal: admissionSignal});
  const submissionRef = client.newSubmission({nonce: 'packed-while-model-held'});
  try {
    const different = client.run('SELECT 17 AS id |> RESULT answer', {
      format: 'aql-text', submissionRef, attemptId: 'different-ref', signal: admissionSignal,
    });
    const same = client.run(submittedProgram, {
      submissionRef: modelSubmission, attemptId: 'held-model-replay', signal: admissionSignal,
    });
    const observed = Promise.race([recorded, different]);
    const [replay] = await Promise.all([same, observed]);
    assert.equal(getSubmissionAttempt(replay)?.kind, 'already_satisfied');
    assert.deepEqual(replay.ref, model.ref);

    const accepted = await client.lookupSubmission(submissionRef, {signal: admissionSignal});
    assert.equal(accepted.kind, 'ready', 'The distinct ref must be durably admitted while the Model is held');
    assert.deepEqual(accepted.submissionRef, submissionRef);
    assert.notDeepEqual(accepted.admission.ref, model.ref);

    const run = await different;
    assert.equal(getSubmissionAttempt(run)?.kind, 'recorded');
    assert.deepEqual(run.ref, accepted.admission.ref);
    const terminal = await run.wait({until: 'terminal', signal: admissionSignal});
    assert.equal(terminal.status, 'succeeded');
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.deepEqual(await run.result('answer').all({signal: admissionSignal}), [{id: 17}]);
    assert.deepEqual(physicalStarts.filter(ref => ref.runDefinitionCid === run.ref.runDefinitionCid), [run.ref]);

    const stillHeld = await model.status({signal: admissionSignal});
    assert.equal(stillHeld.run_id, before.run_id);
    assert.equal(stillHeld.status, 'running');
    assert.equal(stillHeld.control?.physical_stop, 'unknown');
    assert.equal(calls, 1);
    console.log(JSON.stringify({mode, transport, concurrentAdmission: accepted.kind, firstRunId: before.run_id}));
    return {submission: submissionRef, ref: run.ref};
  } finally {
    restore();
  }
}

async function cancelHeldRun(run: Awaited<ReturnType<Client['attach']>>, signal: AbortSignal,
  {runId, returned}: {runId?: string; returned?: () => Promise<void>}) {
  const observe = async () => {
    if (mode !== 'approval-stop-cancel') return run.status({signal});
    // Approval drives its own connection. Poll and read through the SDK
    // while the same provider response is held, then abandon only the wait.
    const controller = new AbortController();
    const abandoned = assert.rejects(run.wait({
      until: 'terminal', signal: AbortSignal.any([signal, controller.signal]),
    }), {code: 'WaitAborted'});
    const [active] = await Promise.all([
      run.status({signal}), abandoned, nextIoTurn().then(() => controller.abort()),
    ]);
    return active;
  };
  const active = await observe();
  if (runId !== undefined) assert.equal(active.run_id, runId);
  assert.equal(active.result_available, false);
  assert.ok(active.control);
  if (mode === 'approval-stop-cancel') {
    assert.equal(active.status, 'resuming');
    assert.equal(active.control.cancellation_requested, false);
  }
  assert(provider);
  const deliverClose = provider.holdProviderClose();
  let beforeStop;
  try {
    const reply = await run.cancel({expectedRevision: active.control.revision, signal});
    assert.equal(reply.kind, 'accepted');
    assert.equal(reply.cancellation.kind, 'accepted');
    assert.deepEqual(reply.cancellation.ref, run.ref);
    assert.equal(reply.cancellation.cancelRef.expectedRevision, active.control.revision);
    beforeStop = await run.status({signal}).catch(cause => {
      throw new Error(`Status before provider return (aborted: ${signal.aborted})`, {cause});
    });
    assert.equal(beforeStop.run_id, active.run_id);
    assert.ok(beforeStop.control);
    assert.equal(beforeStop.control.cancellation_requested, true);
    assert.equal(beforeStop.control.physical_stop, 'unknown');
    assert.equal(beforeStop.control.revision, reply.cancellation.revision);
    assert.notEqual(beforeStop.status, 'cancelled');
    assert.notEqual(beforeStop.status, 'succeeded');
    assert.equal(beforeStop.result_available, false);
    assert.equal(calls, 1);
  } finally {
    deliverClose();
  }
  releasePeer.resolve();
  // A first Values observation can start at its own result revision. Wait
  // for the original submit to return before reading its control state.
  if (returned !== undefined) await returned();
  let stopped = await run.status({signal}).catch(cause => {
    throw new Error(`Status after releasing the provider (aborted: ${signal.aborted})`, {cause});
  });
  while (stopped.control?.physical_stop !== 'confirmed') {
    signal.throwIfAborted();
    stopped = await run.wait({since: stopped.revision, signal}).catch(cause => {
      throw new Error(`Wait for physical stop (aborted: ${signal.aborted})`, {cause});
    });
  }
  // The real HTTP response was held until cancellation. The host fenced Raw
  // capture, so physical retirement confirms stop while the attempt is unknown.
  assert.equal(provider.closed, true);
  assert.equal(stopped.status, 'needs_reconciliation', JSON.stringify(stopped));
  assert.deepEqual(stopped.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
  assert.equal(stopped.run_id, beforeStop.run_id);
  assert.ok(stopped.control);
  assert.equal(stopped.control.cancellation_requested, true);
  assert.equal(stopped.control.revision, beforeStop.control.revision + 1);
  assert.equal(stopped.result_available, false);
  assert.equal(stopped.result_availability.answer.reason, 'not_published');
  await assert.rejects(run.result('answer').all({signal}));
  save('confirmed-stop.json', {state: stopped, pid: process.pid});
  console.log(JSON.stringify({mode, transport, runId: stopped.run_id,
    beforePhysicalStop: beforeStop.status, afterPhysicalStop: stopped.status, calls}));
}
