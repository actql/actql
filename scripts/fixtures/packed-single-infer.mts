import assert from 'node:assert/strict';
import type {FixtureModelPorts} from './source-multi-infer-evidence.mjs';
import {cancelPausedModelRun, readCombinedModelEvidence} from './model-custody-fixture.mjs';
import {providerBindingOriginals} from './model-provider-binding-fixture.mjs';
import {inferTerminalFailureData, createInferFailureObserver, packedLocalApprovalFailureData} from './packed-infer-preparation-diagnostic.mjs';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {canonical, cid, configuration, program, expected} from
  './installed-infer-fixture.mjs';

const mode = process.argv[2];
const transport = process.argv[3] ?? 'local';
const approval = mode.startsWith('approval-');
const stopped = mode.startsWith('approval-stop-');
const waiting = mode.endsWith('-wait');
const replaying = mode.endsWith('-replay');
// The deferred path must retain these exact data bytes across custody/restart.
const approvalText = 'urgent e\u0301 \u00e9\r\nline';
const submittedProgram = structuredClone(program);
if (approval) submittedProgram.stages[0]!.steps[0]!.values!.rows[0]!.text = approvalText;
assert.ok(['success', 'cancel', 'failure', 'capture', 'replay',
  'approval-wait', 'approval-approve', 'approval-replay',
  'approval-stop-wait', 'approval-stop-cancel',
  'approval-stop-replay'].includes(mode));
assert.ok(['local', 'http'].includes(transport));
const root = join(process.cwd(), transport,
  stopped ? 'approval-stop' : approval ? 'approval' : mode === 'replay' ? 'capture' : mode);
// Fixture signer/report files must not prepopulate an unadmitted Host root.
const hostRoot = approval ? join(root, 'host') : root;
const certificateRoot = join(process.cwd(), transport);
mkdirSync(root, {recursive: true});
const baseEnvironment = JSON.parse(readFileSync('base-environment.json', 'utf8'));
const {installation, taskCid} = configuration(baseEnvironment);
const keys = generateKeyPairSync('ed25519');
const keyPath = join(root, 'fixture-reviewer.json');
const keyMaterial = approval && existsSync(keyPath)
  ? JSON.parse(readFileSync(keyPath, 'utf8')) : {
    privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'}),
    publicKey: keys.publicKey.export({type: 'spki', format: 'pem'}),
  };
if (approval && !existsSync(keyPath)) writeFileSync(keyPath,
  JSON.stringify(keyMaterial), {mode: 0o600});
const authorization: {
  leaseMs: number;
  reviewReaders: string[];
  hostKey: {keyId: string; privateKey: string};
  reviewers: {keyId: string; reviewerId: string; principalId: string; publicKey: string}[];
  accountConfiguration: string;
  observe?: (name: string, detail: unknown) => void;
  faultInjection?: (name: string) => Promise<void>;
  [name: string]: unknown;
} = {
  leaseMs: 1000,
  reviewReaders: [userInfo().username],
  hostKey: {keyId: 'packed-host', privateKey: keyMaterial.privateKey},
  reviewers: [{keyId: 'packed-reviewer', reviewerId: 'packed-reviewer',
    principalId: userInfo().username,
    publicKey: keyMaterial.publicKey}],
  accountConfiguration: canonical({
    version: 'actql-execution-account-config/0.1', account_id: 'packed-owner',
    entries: approval ? [
      {entry_id: 'model', outcome: 'delegate', principal: {all: true},
        connection: {all: true}, resource: {all: true},
        operation: {any_of: ['infer']}, exclusions: []},
      {entry_id: 'read-original', outcome: 'allow',
        principal: {any_of: [userInfo().username]}, connection: {all: true},
        resource: {any_of: ['result/answer', 'run']},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'run', outcome: 'allow', principal: {all: true},
        connection: {all: true}, resource: {all: true},
        operation: {any_of: ['write']}, exclusions: []},
    ] : [{entry_id: 'allow', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {all: true},
      exclusions: []}],
  }),
};
let calls = 0;
let run: Awaited<ReturnType<import('@actql/sdk').Client['start']>>;
let cancelled = false;
let modelSettlementPaused = false;
let physicalStopConfirmed = mode !== 'approval-stop-cancel';
let releasePhysicalStop!: () => void;
const physicalStop = new Promise<void>(resolve => { releasePhysicalStop = resolve; });
let stopBeforeAcknowledgement;
let started!: () => void;
const ready = new Promise<void>(resolve => { started = resolve; });
const inferFailureObservations: unknown[] = [];
const localApproval = mode === 'approval-approve' && transport === 'local';
const approvalFailures = new Map<string, NonNullable<ReturnType<typeof packedLocalApprovalFailureData>>>();
authorization.observe = localApproval ? (name, detail) => {
  if (approvalFailures.has(name)) return;
  const evidence = packedLocalApprovalFailureData(name, detail);
  if (evidence !== undefined) approvalFailures.set(name, evidence);
} : createInferFailureObserver({
  record:value=>inferFailureObservations.push(value),
  emit:value=>console.error(JSON.stringify(value)), readCalls:()=>calls,
});
authorization.faultInjection = async name => {
  if (mode === 'approval-stop-cancel' && name === 'infer_model_settlement_committed') {
    modelSettlementPaused = true;
    // Hold the original dispatch before publication until the fixture has
    // an accepted cancellation and can acknowledge physical stop.
    await physicalStop;
  }
  if (mode === 'capture' && name === 'infer_capture_committed') {
    assert.equal(calls, 1);
    writeFileSync(join(process.cwd(), `capture-boundary-${transport}.json`),
      JSON.stringify({calls, boundary: name}));
    process.exit(0);
  }
  if (mode === 'cancel' && name === 'infer_model_settlement_committed' &&
      calls === 1 && !cancelled) {
    cancelled = true;
    await ready;
    await run.cancel();
  }
};
const checked = (result: {$tag: number; _0: unknown}) => {
  assert.equal(result.$tag, 1, 'physical request must pass common admission');
  return result._0;
};
const installationOptions = {directory: hostRoot, authorization,
    hostCapacityPolicy: baseEnvironment.host_policy_profile.capacity,
    modelInstallation: installation,
    llm: {transport: (moon: FixtureModelPorts) => [{providerId: 'models/packed',
      bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
      invoke() { throw new Error('UnpreparedModelCall'); },
      validatePrompt(actual: string, selector: string, wire: string) {
        return actual === taskCid && selector === 'packed-risk-model' &&
          JSON.parse(wire).format === 'packed-risk/0.1';
      },
      quantityCapacity: {
        limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
        perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
      observeEgress: () => ({_0: 'public', _1: 'fixture-region',
        _2: false, _3: false}),
      physicalPreflight: (request: unknown) => moon.clientProgramModelRequestPreflight(
        () => ({_0: true, _1: checked(moon.clientProgramModelPhysicalRequestPlan(
          request, 1000n, 33n, 0n, 500n, () => {
            calls++;
            appendFileSync(join(process.cwd(), 'provider-calls.jsonl'),
              `${JSON.stringify({mode, taskCid, transport})}\n`);
            assert.ok(mode !== 'replay' && !replaying && !waiting,
              'saved response or unsent approval cannot dispatch');
            assert.equal(moon.clientProgramModelRequestInput(request, 'text'),
              approval ? JSON.stringify(approvalText) : '"urgent"');
            return moon.clientProgramModelResponse(request,
              '{"reason":null,"risk":"high"}', 'packed-risk-model',
              'packed-request', 1n, mode === 'failure' ? 1000n : 2n,
              new Date().toISOString());
          }))}), () => {
            if (stopped) writeFileSync(join(root, 'physical-stop.json'),
              JSON.stringify({confirmed: physicalStopConfirmed, calls}));
            return physicalStopConfirmed;
          }),
    }]}};
let host;
let server: Server | undefined;
let client;
const priorCertificates = getCACertificates('default');
if (transport === 'http') {
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
    '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {cwd: certificateRoot, stdio: 'ignore'});
  const certificate = readFileSync(join(certificateRoot, 'host.crt'));
  setDefaultCACertificates([...priorCertificates, certificate.toString()]);
  host = await openInstalledRemoteHttpHost({...installationOptions,
    authenticate: header => header === 'Bearer fixture-owner'
      ? userInfo().username : undefined});
  server = createServer({key: readFileSync(join(certificateRoot, 'host.key')),
    cert: certificate}, host.handler);
  await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
  client = await connect({mode: 'remote',
    endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
    token: 'fixture-owner', durability: 'durable'});
} else {
  client = await connect({mode: 'local', owner: 'local',
    durability: 'durable', installation: installationOptions});
}
let failed = false;
try {
  const submissionPath = join(root, 'submission.json');
  const recovering = mode === 'replay' || approval && !waiting;
  const submissionRef = recovering
    ? JSON.parse(readFileSync(submissionPath, 'utf8'))
    : client.newSubmission({nonce: 'packed-single-infer'});
  if (!recovering) writeFileSync(submissionPath, JSON.stringify(submissionRef));
  run = await client.start(submittedProgram, {submissionRef});
  started();
  if (approval) {
    const recordPath = join(root, 'approval-run.json');
    if (waiting) {
      const deadline = Date.now() + 20_000;
      let summary;
      do {
        summary = (await client.checkpoints()).items.find(item => item.kind === 'model_invocation');
        if (summary !== undefined) break;
        await new Promise(resolve => setTimeout(resolve, 20));
      } while (Date.now() < deadline);
      assert.ok(summary, 'Model approval did not reach durable Waiting');
      assert.equal((await run.status()).status, 'waiting_checkpoint');
      assert.equal(calls, 0);
      assert.equal(summary.subject.runDefinitionCid, run.ref.runDefinitionCid);
      const reviewed = await client.reviewCheckpoint(summary);
      const review = JSON.parse(new TextDecoder().decode(reviewed.bytes));
      assert.equal(review.displayed_scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
      assert.equal(review.displayed_scope.model_call_slot_cids.length, 1);
      writeFileSync(recordPath, JSON.stringify({ref: run.ref,
        runId: summary.subject.runId, summary}));
      console.log(JSON.stringify({mode, transport, status: 'waiting_checkpoint', calls: 0}));
    } else {
      const saved = JSON.parse(readFileSync(recordPath, 'utf8'));
      assert.deepEqual(run.ref, saved.ref);
      if (['approval-approve', 'approval-stop-cancel'].includes(mode)) {
        const resolved = await client.resolveCheckpoints([{checkpoint: saved.summary,
          decision: 'approved'}], {signer: {keyId: 'packed-reviewer',
          reviewerId: 'packed-reviewer', sign: bytes => sign(null, bytes, keyMaterial.privateKey)}});
        assert.equal(resolved.results[0].status, 'committed');
      }
      const deadline = Date.now() + 20_000;
      if (mode === 'approval-stop-cancel') {
        try {
          while (!modelSettlementPaused && Date.now() < deadline)
            await new Promise(resolve => setTimeout(resolve, 20));
          assert.equal(modelSettlementPaused, true, 'Model did not pause after saving its response');
          await cancelPausedModelRun(run, deadline);
          const beforeStop = await run.status();
          assert.equal(beforeStop.control?.cancellation_requested, true);
          stopBeforeAcknowledgement = beforeStop.status;
          assert.notEqual(stopBeforeAcknowledgement, 'cancelled');
          assert.notEqual(stopBeforeAcknowledgement, 'succeeded');
          assert.equal(calls, 1);
          physicalStopConfirmed = true;
        } finally {
          releasePhysicalStop();
        }
        let terminal;
        do {
          terminal = await run.status();
          if (terminal.status === 'cancelled') break;
          await new Promise(resolve => setTimeout(resolve, 20));
        } while (Date.now() < deadline);
        assert.equal(terminal.status, 'cancelled');
        assert.equal(terminal.run_id, saved.runId);
        assert.equal(JSON.parse(readFileSync(join(root, 'physical-stop.json'), 'utf8')).confirmed, true);
        await assert.rejects(run.result('answer').all());
        console.log(JSON.stringify({mode, transport, beforePhysicalStop: stopBeforeAcknowledgement, afterPhysicalStop: terminal.status, calls}));
      } else {
      const signal = AbortSignal.timeout(Math.max(0, deadline - Date.now()));
      let state;
      do {
        state = await run.wait({signal});
        if (state.status === (stopped ? 'cancelled' : 'succeeded')) break;
        assert.ok(['running', 'resuming', 'waiting_checkpoint'].includes(state.status), JSON.stringify(state));
        await new Promise(resolve => setTimeout(resolve, 20));
      } while (Date.now() < deadline);
      assert.equal(state.status, stopped ? 'cancelled' : 'succeeded');
      assert.equal(state.run_id, saved.runId);
      if (stopped) {
        await assert.rejects(run.result('answer').all());
        assert.equal(JSON.parse(readFileSync(join(root, 'physical-stop.json'), 'utf8')).confirmed, true);
      } else assert.deepEqual(await run.result('answer').all(), expected);
      assert.equal(calls, mode === 'approval-approve' ? 1 : 0);
      console.log(JSON.stringify({mode, transport, status: state.status, calls,
        ref: run.ref, runId: state.run_id}));
      }
    }
  } else {
  let terminal = await run.wait();
  for (let i = 0; mode === 'failure' &&
      terminal.status === 'needs_reconciliation' && i < 100; i++) {
    await new Promise(resolve => setImmediate(resolve));
    terminal = await run.wait();
  }
  const expectedTerminalStatus = mode === 'cancel' ? 'cancelled' :
    mode === 'failure' ? 'failed' : 'succeeded';
  const terminalContext = {phase: 'infer_terminal',
    ...inferTerminalFailureData(terminal), calls, observations: inferFailureObservations};
  // Preserve this bounded DATA even if the original finally later refuses cleanup.
  if (terminal.status !== expectedTerminalStatus) console.error(JSON.stringify(terminalContext));
  assert.equal(terminal.status, expectedTerminalStatus, JSON.stringify(terminalContext));
  if (mode === 'cancel' || mode === 'failure') {
    await assert.rejects(run.result('answer').all());
  } else {
    assert.deepEqual(await run.result('answer').all(), expected);
  }
  assert.equal(calls, mode === 'replay' ? 0 : 1);
  assert.equal(cancelled, mode === 'cancel');
  // Inspect durable evidence retention independently of Store helper APIs.
  const storeCid = `sha256:${createHash('sha256').update(JSON.stringify({
    version: 'actql-local-store-owner/0.1', root: join(root, 'source', 'results'),
    principalId: userInfo().username})).digest('hex')}`;
  for (const [role, evidence] of readCombinedModelEvidence(root, run.ref.runDefinitionCid, storeCid, [
    'model_call_attempt', 'model_attempt_accounting', 'model_attempt_outcome', 'model_dispatch_authority',
  ])) {
    if (role === 'model_attempt_accounting') {
      assert.equal(evidence.input_tokens, 1);
      assert.equal(evidence.output_tokens, mode === 'failure' ? 1000 : 2);
      assert.equal(evidence.cost_units, null);
      assert.equal(evidence.duration_ms, null);
      assert.ok(evidence.cumulative_work > 0);
    }
    if (role === 'model_attempt_outcome' &&
        (mode === 'cancel' || mode === 'failure')) {
      assert.equal(evidence.category,
        mode === 'cancel' ? 'ok' : 'contract_violation');
      assert.equal(evidence.failure,
        mode === 'cancel' ? null : 'budget_exceeded');
    }
  }
  console.log(JSON.stringify({mode, transport, status: terminal.status, calls,
    evidenceHoldings: 4}));
  }
} catch (cause) {
  failed = true;
  throw cause;
} finally {
  try { await client.close(); }
  catch (cause) {failed = true; throw cause;}
  finally {
    if (failed) {
      try {
        for (const evidence of approvalFailures.values()) {
          console.error(JSON.stringify({mode, transport, calls, ...evidence}));
        }
      } catch { /* Keep the original failure even if its diagnostic cannot be written. */ }
    }
  }
  if (server !== undefined) {
    server.closeAllConnections();
    await new Promise<Error | undefined>(resolve => server!.close(resolve));
  }
  await host?.close();
  setDefaultCACertificates(priorCertificates);
}
