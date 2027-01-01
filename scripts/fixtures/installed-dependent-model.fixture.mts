import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {promisify} from 'node:util';
import type {RunReference, SubmissionReference} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import localSqliteFormat from '../local-sqlite-format.json' with {type: 'json'};
import {effectTargetSnapshot, observeInstalledModel} from '../native-cli-model-scenario.mjs';
import {adoptInstalledModelClient, checkColdAllowedFileReceipt, installedModelInputs} from './installed-file-model-effect.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './native-local-adoption.mjs';
import {requireDeclaredModelResultPort} from './native-model-custody-observation.mjs';

const execFileAsync = promisify(execFile);

const joinedModelClient = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {writeFileSync} from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {dirname, join} from 'node:path';
import {mock} from 'node:test';
import {connect} from '@actql/node';
import {signCheckpointAnswer} from '@actql/sdk';
const [project, phase, input, mode, certificate, effectResult, unknownHandoff] = process.argv.slice(1);
const denied = phase.endsWith('-without-infer');
const submitting = phase.startsWith('submit');
const replyLoss = phase.endsWith('-reply-loss');
const observeOnly = phase === 'read-reply-loss';
process.chdir(project);
let host, listener, client, replyLossObservation, hostClose;
const leaseClock = process.env.ACTQL_TEST_JOINED_MODEL_CLOCK;
if (leaseClock !== undefined) {
  const now = Number(leaseClock);
  assert(Number.isSafeInteger(now));
  mock.timers.enable({apis: ['Date'], now});
}
let secondApproval;
if (phase === 'approve-saved-lease') {
  const {stopAfterCommittedModelSettlement} = await import(process.env.ACTQL_TEST_JOINED_MODEL_SETTLEMENT_FIXTURE);
  stopAfterCommittedModelSettlement({
    accepts: () => secondApproval !== undefined,
    stop(boundary, detail, runId) {
      // The crash skips normal stdout flushing. Preserve only the committed boundary.
      writeFileSync(input + '.settlement.json', JSON.stringify({boundary, detail, runId, checkpoint: secondApproval}),
        {flag: 'wx', mode: 0o600});
      process.exit(77);
    },
  });
}
function observeRunState(state) {
  return {status: state.status, revision: state.revision, physicalStop: state.control?.physical_stop,
    hasCheckpoint: state.checkpoint != null, resultAvailable: state.result_available};
}
async function originalModelCheckpoint(checkpointId) {
  const {items} = await client.checkpoints({checkpointId});
  assert.deepEqual(items.map(item => [item.kind, item.checkpointId]), [['model_invocation', checkpointId]]);
  return items[0];
}
try {
  const local = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory: project}};
  if (mode === 'remote') {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const adoptedAccount = await readFile(join(project, 'source/account.json'));
    let account = adoptedAccount;
    if (denied) {
      const current = JSON.parse(adoptedAccount);
      const modelGrants = current.entries.filter(entry => entry.operation.any_of.includes('infer'));
      assert.equal(modelGrants.length, 2);
      for (const grant of modelGrants) {
        grant.operation.any_of = grant.operation.any_of.filter(operation => operation !== 'infer');
      }
      account = Buffer.from(JSON.stringify(current));
    }
    const principal = 'numeric-operator';
    host = await openInstalledRemoteHttpHost({directory: project,
      authenticate: header => header === 'Bearer fixture-joined-model' ? principal : undefined,
      authorization: {principal, connection: 'cli', realization: 'https-source-query',
        currentAccount: subject => subject === principal ? account : undefined}});
    listener = createServer({key: await readFile(join(dirname(certificate), 'key.pem')),
      cert: await readFile(certificate)}, host.handler);
    await new Promise((resolve, reject) => {listener.once('error', reject); listener.listen(0, '127.0.0.1', resolve);});
  }
  client = await connect(listener === undefined ? local : {mode: 'remote', durability: 'durable',
    token: 'fixture-joined-model', endpoint: 'https://127.0.0.1:' + listener.address().port + '/'});
  const inputValue = JSON.parse(await readFile(input, 'utf8'));
  const submissionRef = submitting ? client.newSubmission({nonce: phase}) : inputValue.submissionRef;
  const run = submitting ? await client.run(inputValue, {submissionRef}).catch(async error => {
    if (effectResult !== undefined && error.code === 'SubmissionUnknown') {
      const signal = AbortSignal.timeout(15000);
      let lookupKind, runState, observationError;
      try {
        const original = await client.lookupSubmission(submissionRef, {signal});
        lookupKind = original.kind;
        if (original.kind === 'ready') {
          const attached = await client.attach(original.admission.ref);
          const state = await attached.status({signal});
          runState = observeRunState(state);
          if (unknownHandoff !== undefined) {
            await writeFile(unknownHandoff, JSON.stringify({ref: attached.ref, submissionRef,
              pid: process.pid, runId: state.run_id, runState}), {flag: 'wx', mode: 0o600});
          }
        }
      } catch (refused) {
        observationError = refused.code ?? refused.name;
      }
      console.error(JSON.stringify({stage: 'observe-original-submission', lookupKind, runState, observationError}));
    }
    throw error;
  }) : await client.attach(inputValue.ref);
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.admission.ref, run.ref);
  const signal = () => AbortSignal.timeout(15000);
  if (observeOnly) {
    const state = await run.status({signal: signal()});
    assert.notEqual(process.pid, inputValue.pid);
    assert.equal(state.run_id, inputValue.runId);
    assert.deepEqual(observeRunState(state), inputValue.runState);
    assert.equal(state.result_available, false);
    assert.equal(state.checkpoint ?? null, null);
    await assert.rejects(run.result(effectResult).all(), {code: 'ResultUnavailable', rowsYielded: 0});
    replyLossObservation = {ref: run.ref, submissionRef, runId: state.run_id, status: state.status,
      runState: observeRunState(state)};
  } else if (replyLoss) {
    const state = submitting ? await run.wait({until: 'terminal', signal: signal()}) : await run.status();
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(state.control.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    await assert.rejects(run.result(effectResult ?? 'answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    if (effectResult !== undefined) {
      assert.equal(state.checkpoint ?? null, null);
      assert.deepEqual((await client.checkpoints()).items, []);
    }
    if (!submitting) {
      const observed = await run.reconcile({signal: signal()});
      assert.equal(observed.run_id, state.run_id);
      assert.equal(observed.status, state.status);
      assert.deepEqual(observed.control, state.control);
      assert.equal(observed.result_available, false);
    }
    replyLossObservation = {ref: run.ref, submissionRef, runId: state.run_id, status: state.status,
      control: state.control};
  } else if (phase === 'probe-model-lease') {
    const state = await run.status();
    console.log(JSON.stringify({ref: run.ref, submissionRef, runId: state.run_id, ...observeRunState(state)}));
  } else if (phase === 'submit-for-approval') {
    const waiting = await run.wait({signal: signal()});
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    const checkpoint = waiting.checkpoint?.id;
    assert(checkpoint);
    const original = await originalModelCheckpoint(checkpoint);
    console.log(JSON.stringify({ref: run.ref, submissionRef, runId: waiting.run_id,
      status: waiting.status, checkpoint, checkpointCid: original.checkpointCid}));
  } else if (phase === 'review-saved-model') {
    const state = await run.status({signal: signal()});
    assert.equal(state.status, 'waiting_checkpoint');
    assert.equal(state.run_id, inputValue.runId);
    const summary = await originalModelCheckpoint(inputValue.checkpoint);
    assert.equal(summary.checkpointCid, inputValue.checkpointCid);
    assert.equal(summary.subject.runId, state.run_id);
    assert.equal(summary.subject.runDefinitionCid, run.ref.runDefinitionCid);
    assert.equal(summary.requiredArtifact.type, 'model_invocation_scope');
    assert.deepEqual(summary.requirements, ['invocation_scope_approved']);
    const {bytes} = await client.reviewCheckpoint(summary, {signal: signal()});
    const review = JSON.parse(new TextDecoder().decode(bytes));
    assert.match(summary.preparedInvocationCid, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(review.prepared_invocation_cid, summary.preparedInvocationCid);
    const scope = review.displayed_scope;
    assert.equal(scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
    assert.equal(scope.model_call_slot_cids.length, 1);
    assert.match(scope.model_call_slot_cids[0], /^sha256:[0-9a-f]{64}$/u);
    console.log(JSON.stringify({ref: run.ref, submissionRef, runId: state.run_id,
      status: state.status, scope}));
  } else {
    let next;
    const approved = [];
    const approvalMilliseconds = [];
    if (phase === 'reconcile-model-lease') {
      const pending = await run.status();
      assert.equal(pending.status, 'resuming');
      const resumed = await run.reconcile({signal: signal()});
      assert.equal(resumed.run_id, pending.run_id);
      console.error(JSON.stringify({phase, point: 'after-reconcile', ...observeRunState(resumed)}));
    }
    if (phase === 'approve-saved' || phase === 'approve-saved-lease' ||
        phase === 'approve-saved-first' || phase === 'approve-saved-model') {
      const signer = createPrivateKey(await readFile(join(project, 'source/direct-model-reviewer-key.pem')));
      let waiting = await run.status();
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert.equal(waiting.checkpoint?.id, inputValue.checkpoint);
      do {
        assert.equal(waiting.run_id, inputValue.runId);
        const checkpointId = waiting.checkpoint?.id;
        assert(checkpointId);
        assert(!approved.includes(checkpointId));
        assert(approved.length < 2);
        const checkpoint = await originalModelCheckpoint(checkpointId);
        const answer = await signCheckpointAnswer(checkpoint, 'approved', {
          keyId: 'direct-model-reviewer-key', reviewerId: 'direct-model-reviewer', sign: bytes => sign(null, bytes, signer),
        });
        if (phase === 'approve-saved-lease' && approved.length === 1) secondApproval = checkpointId;
        const started = performance.now();
        const reply = await client.resolveCheckpoints([answer]);
        approvalMilliseconds.push(Math.round(performance.now() - started));
        assert.deepEqual(reply.results.map(result => result.status), ['committed'], JSON.stringify(reply.results));
        approved.push(checkpointId);
        try {
          waiting = await run.wait({signal: signal()});
        } catch (error) {
          if (phase === 'approve-saved-lease') {
            console.error(JSON.stringify({phase, afterApproval: approved.length, waitFailure: error?.code ?? error?.name}));
          }
          const observed = await run.status();
          console.error(JSON.stringify({phase, afterApproval: approved.length, state: observed.status, runId: observed.run_id,
            checkpoint: observed.checkpoint?.id, terminalError: observed.terminal_error, control: observed.control}));
          throw error;
        }
        if (phase === 'approve-saved-first') {
          assert.equal(waiting.status, 'waiting_checkpoint');
          assert.equal(waiting.run_id, inputValue.runId);
          assert(waiting.checkpoint?.id);
          assert.notEqual(waiting.checkpoint.id, checkpointId);
          next = {ref: run.ref, submissionRef, runId: waiting.run_id, status: waiting.status,
            checkpoint: waiting.checkpoint.id};
          break;
        }
        if (phase === 'approve-saved-model') assert.equal(waiting.status, 'succeeded');
      } while (waiting.status === 'waiting_checkpoint');
      assert.notEqual(phase, 'approve-saved-lease', 'The second Model settlement must cross the existing crash boundary');
    }
    if (phase === 'approve-saved-first') {
      assert.equal(approved.length, 1);
      assert(next);
      console.log(JSON.stringify({...next, approved, approvalMilliseconds}));
    } else {
      const state = await run.wait({until: 'terminal', signal: signal()});
      assert.equal(state.status, denied ? 'failed' : 'succeeded', JSON.stringify(state));
      assert.equal(state.result_available, !denied);
      if (!denied) assert.equal(state.control?.physical_stop, 'confirmed');
      const result = run.result(effectResult ?? 'answer');
      const original = {ref: run.ref, submissionRef, runId: state.run_id, status: state.status};
      if (denied) {
        await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
        console.log(JSON.stringify(original));
      } else {
        console.log(JSON.stringify({...original, rows: await result.all(),
          ...(phase === 'approve-saved' || phase === 'approve-saved-model' ? {approved, approvalMilliseconds} : {})}));
      }
    }
  }
} finally {
  try {
    const clientClose = await client?.close();
    if (replyLoss && client !== undefined) assert.equal(clientClose, undefined);
  }
  finally {
    if (listener?.listening) {
      listener.closeAllConnections();
      await new Promise((resolve, reject) => listener.close(error => error ? reject(error) : resolve()));
    }
    hostClose = await host?.close();
    if ((replyLoss || phase === 'reconcile-model-lease') && host !== undefined) {
      assert.deepEqual(hostClose, {pending: false});
    }
    if (leaseClock !== undefined) mock.timers.reset();
  }
}
if (replyLossObservation !== undefined) {
  console.log(JSON.stringify({...replyLossObservation, clientClose: 'returned',
    ...(hostClose === undefined ? {} : {hostClose})}));
}
`;

export function retainedDependentModelPrefix(project: string, ref: RunReference) {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const rows = database.prepare(`SELECT entry.record_key AS attempt, entry.body AS original,
        settlement.body AS settlement
      FROM actql_records AS entry LEFT JOIN actql_records AS settlement
        ON settlement.namespace = 'client_model_call_settlements'
        AND settlement.record_key = entry.record_key
      WHERE entry.namespace = 'client_model_call_originals'
        AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?`)
      .all(ref.runDefinitionCid) as {attempt: string; original: Uint8Array; settlement: Uint8Array | null}[];
    assert.equal(rows.length, 2);
    const producer = rows.find(row => row.settlement !== null);
    const receiver = rows.find(row => row.settlement === null);
    assert(producer?.settlement && receiver);
    const digest = (body: Uint8Array) => 'sha256:' + createHash('sha256').update(body).digest('hex');
    const firstEntryDigest = digest(producer.original);
    const secondEntryDigest = digest(receiver.original);
    const saved = JSON.parse(Buffer.from(producer.settlement).toString('utf8'));
    assert.equal(saved.run_definition_cid, ref.runDefinitionCid);
    assert.equal(saved.attempt_cid, producer.attempt);
    assert.equal(saved.entry_digest, firstEntryDigest);
    const entry = JSON.parse(Buffer.from(receiver.original).toString('utf8'));
    assert.equal(entry.version, 'actql-native-dependent-model-call-original/0.1');
    assert.equal(JSON.parse(entry.attempt).self_cid, receiver.attempt);
    const authority = JSON.parse(entry.authority);
    const dependency = entry.dependency;
    requireDeclaredModelResultPort(dependency, saved.scope_cid, authority.model_invocation_scope_cid);
    const evidenceCid = (role: string) => saved.evidence.find((item: {role: string}) => item.role === role).cid;
    assert.deepEqual(dependency.producers, [{scope_cid: saved.scope_cid, slots: [{
      attempt_cid: producer.attempt, bundle_cid: evidenceCid('model_capture_bundle'),
      raw_cid: evidenceCid('model_raw_response'), slot: 0,
    }]}]);
    return {producer: {attempt: producer.attempt, entry: firstEntryDigest, settlement: digest(producer.settlement)},
      receiver: {attempt: receiver.attempt, entry: secondEntryDigest, settlement: null}};
  } finally { database.close(); }
}

export type JoinedModelPhase = 'submit' | 'saved' | 'submit-without-infer' | 'saved-without-infer' |
  'submit-reply-loss' | 'saved-reply-loss' | 'read-reply-loss' | 'submit-for-approval' | 'approve-saved' |
  'approve-saved-first' | 'approve-saved-lease' | 'probe-model-lease' | 'reconcile-model-lease' |
  'review-saved-model' | 'approve-saved-model';

function readJoinedModelRun(database: DatabaseSync, ref: RunReference) {
  return database.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
    WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
    .get(ref.runDefinitionCid);
}

export function readJoinedModelLease(project: string, ref: RunReference) {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const saved = readJoinedModelRun(database, ref);
    assert.equal(typeof saved?.body, 'string');
    const run = JSON.parse(String(saved?.body));
    const checkpoint = JSON.parse(run.checkpoint);
    const lease = JSON.parse(checkpoint.resume_intent);
    assert.equal(lease.state, 'claimed');
    const expires = Number(lease.lease_expires_ms);
    assert(Number.isSafeInteger(expires));
    const settlements = database.prepare(`SELECT record_key FROM actql_records
      WHERE namespace = 'client_model_call_settlements'
        AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?
      ORDER BY record_key`).all(ref.runDefinitionCid).map(row => row.record_key);
    return {revision: saved?.revision, checkpoint: checkpoint.checkpoint,
      resolution: checkpoint.resolution_cid, lease, expires, settlements};
  } finally {database.close();}
}

function describeJoinedModelResumeFailure(project: string, ref: RunReference) {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const saved = readJoinedModelRun(database, ref);
    if (typeof saved?.body !== 'string') return {found: false};
    const {checkpoint, request} = JSON.parse(saved.body);
    const {checkpoint: artifact, resume_intent: intent} = typeof checkpoint === 'string' ? JSON.parse(checkpoint) : {};
    const lease = typeof intent === 'string' ? JSON.parse(intent) : undefined;
    const checkpointId = typeof artifact === 'string' ? JSON.parse(artifact).checkpoint_id : undefined;
    const locator = typeof checkpointId === 'string' ? database.prepare(`
      SELECT json_extract(CAST(body AS TEXT), '$.waiting_revision') AS waitingRevision
      FROM actql_records WHERE namespace = 'client_checkpoint_id_index'
        AND json_extract(CAST(body AS TEXT), '$.checkpoint_id') = ?
        AND json_extract(CAST(body AS TEXT), '$.request') = ?`).get(checkpointId, request) : undefined;
    const producer = database.prepare(`
      SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS state
      FROM actql_records WHERE namespace = 'client_submitted_intents'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_admission'), '$.run_definition_cid') = ?
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_admission'), '$.request') = ?`)
      .get(ref.runDefinitionCid, request);
    const state = typeof producer?.state === 'string' ? JSON.parse(producer.state) : undefined;
    return {found: true, revision: saved.revision, hasCheckpoint: typeof checkpoint === 'string',
      claimState: lease?.state, claimGeneration: lease?.generation, waitingRevision: locator?.waitingRevision,
      producerStatus: state?.status, producerControlRevision: state?.control?.revision,
      producerPhysicalStop: state?.control?.physical_stop};
  } finally {database.close();}
}

export async function invokeJoinedModelClient(consumer: string, project: string, mode: 'local' | 'remote', certificate: string,
  environment: NodeJS.ProcessEnv, phase: JoinedModelPhase, path: string, effectResult?: string, unknownHandoff?: string,
  checkpointNowMs?: number) {
  const processArgs = ['--input-type=module', '-e', joinedModelClient, project, phase, path, mode, certificate];
  if (effectResult !== undefined) processArgs.push(effectResult);
  if (unknownHandoff !== undefined) {
    assert(effectResult);
    processArgs.push(unknownHandoff);
  }
  const child = execFileAsync(process.execPath, processArgs, {
    // Two durable approvals each include signing and revalidation.
    // Bound the process separately from the wait after each reply.
    cwd: consumer, timeout: phase.startsWith('approve-saved') ? 120000 : 30000,
    env: {...environment, NODE_EXTRA_CA_CERTS: certificate,
      ...(checkpointNowMs === undefined ? {} : {ACTQL_TEST_JOINED_MODEL_CLOCK: String(checkpointNowMs)}),
      ...(phase === 'approve-saved-lease' ? {ACTQL_TEST_JOINED_MODEL_SETTLEMENT_FIXTURE:
        new URL('./committed-model-settlement.fixture.mjs', import.meta.url).href} : {})},
  });
  const stdout = phase === 'approve-saved-lease' ? await child.then(
    () => { throw new Error('The second Model settlement did not stop its owner'); },
    (error: {code: unknown}) => {
      if (error.code !== 77) throw error;
      return readFile(path + '.settlement.json', 'utf8');
    },
  ) : (await child).stdout;
  assert(child.child.pid);
  const original = JSON.parse(stdout) as {
    ref: RunReference; submissionRef: SubmissionReference; runId: string; status: string;
    rows?: unknown; approved?: string[]; approvalMilliseconds?: number[]; checkpoint?: string;
    checkpointCid?: string;
    clientClose?: 'returned'; hostClose?: {pending: false};
    boundary?: string; detail?: {attemptCid: string; runDefinitionCid: string}; resultAvailable?: boolean;
  };
  return {pid: child.child.pid, original};
}

export async function checkProjectFileModelApproval(
  context: Parameters<typeof installedModelInputs>[0], entry: 'cli' | 'sdk',
) {
  const {consumer, platformPackage, report} = context;
  const name = 'project-file-model-approval-' + entry;
  const inputs = await installedModelInputs(context, name, 16, []);
  const evidence = await observeInstalledModel({...inputs, fileModelEffect: true,
    installedClientEffect: {
      sourceResultImport: true,
      adopt: project => adoptInstalledModelClient(project, platformPackage, inputs.environment, false,
        {fileEffect: true, requireModelApproval: true, accountAllow: true}),
      async verify(project, certificate, fixture, providerCalls) {
        assert.equal(fixture.format, 'json');
        const handoff = join(project, 'model-approval-original.json');
        const target = join(project, 'mock/data.json');
        const before = await effectTargetSnapshot(target);
        assert.equal(before.bytes, fixture.before);
        const invoke = (phase: JoinedModelPhase, path: string) =>
          invokeJoinedModelClient(consumer, project, 'local', certificate, inputs.environment,
            phase, path, fixture.resultName);
        const runtime = entry === 'cli' ? await nativeLocalAdoptionRuntimeForTest(platformPackage) : undefined;
        const native = async (args: string[], selectProject = true) => {
          assert(runtime);
          const child = execFileAsync(inputs.binary, [
            '--mode', 'local', '--config-root', join(project, 'source'), '--config-file', 'config.json',
            '--input-root', project, ...(selectProject ? ['--config', 'actql.config.json'] : []), ...args,
          ], {cwd: project, timeout: 90000, env: {...inputs.environment,
            ACTQL_NATIVE_LOCAL_RUNTIME: runtime, NODE_EXTRA_CA_CERTS: certificate}});
          const {stdout} = await child;
          assert(child.child.pid);
          return {stdout, pid: child.child.pid};
        };
        const reference = 'model-approval-submission.json';
        let waiting;
        if (entry === 'cli') {
          const issued = await native(['new-submission', '--request-id', name], false);
          const submissionRef = JSON.parse(issued.stdout);
          await writeFile(join(project, reference), JSON.stringify(submissionRef), {flag: 'wx'});
          const {stdout, pid} = await native(['run', '--format', 'json', '--program-file', fixture.document,
            '--submission-ref-file', reference, '--operation-attempt-id', name, '--json']);
          const state = JSON.parse(stdout);
          assert.equal(state.checkpoint?.kind, 'model_invocation');
          const lookedUp = await native(['lookup-submission', '--submission-ref-file', reference], false);
          const lookup = JSON.parse(lookedUp.stdout);
          assert.equal(lookup.phase, 'ready');
          assert.deepEqual(lookup.submissionRef, submissionRef);
          waiting = {pid, original: {submissionRef, ref: lookup.ref, runId: state.run_id,
            status: state.status, checkpoint: state.checkpoint.checkpoint_id,
            checkpointCid: state.checkpoint.checkpoint_cid}};
        } else {
          waiting = await invoke('submit-for-approval', join(project, fixture.document));
        }
        const {runId, ref, checkpoint, checkpointCid, status} = waiting.original;
        assert.equal(status, 'waiting_checkpoint');
        assert(checkpoint);
        assert(checkpointCid);
        assert.equal(providerCalls(), 0);
        assert.deepEqual(await effectTargetSnapshot(target), before);
        await writeFile(handoff, canonicalText(waiting.original), {flag: 'wx'});

        // The installed SDK review reader can inspect the same authorized Checkpoint from either submitter.
        const reviewed = await invoke('review-saved-model', handoff);
        assert.equal(reviewed.original.runId, runId);
        assert.deepEqual(reviewed.original.ref, ref);
        assert.equal(providerCalls(), 0);
        assert.deepEqual(await effectTargetSnapshot(target), before);
        let approvalPid;
        if (entry === 'cli') {
          const final = await native(['approve', checkpoint, '--signer', 'direct-model-reviewer', '--wait', '--json']);
          approvalPid = final.pid;
          const state = JSON.parse(final.stdout);
          assert.equal(state.run_id, runId);
          assert.equal(state.status, 'succeeded');
          assert.equal(state.control?.physical_stop, 'confirmed');
        } else {
          const final = await invoke('approve-saved-model', handoff);
          approvalPid = final.pid;
          assert.deepEqual(final.original.approved, [checkpoint]);
          assert.equal(final.original.runId, runId);
          assert.deepEqual(final.original.ref, ref);
          assert.deepEqual(final.original.rows, fixture.rows);
        }
        assert.equal(providerCalls(), 1);
        const applied = await effectTargetSnapshot(target);
        assert.equal(applied.bytes, fixture.after);
        assert.notEqual(applied.inode, before.inode);
        let coldPids: number[];
        if (entry === 'cli') {
          const runRef = 'model-approval-run-ref.json';
          await writeFile(join(project, runRef), canonicalText(ref), {flag: 'wx'});
          const observed = await native(['status', '--ref-file', runRef, '--submission-ref-file', reference, '--json']);
          const saved = JSON.parse(observed.stdout);
          assert.deepEqual(saved.ref, ref);
          assert.equal(saved.state.run_id, runId);
          assert.equal(saved.state.status, 'succeeded');
          assert.equal(saved.state.control?.physical_stop, 'confirmed');
          const result = await native(['result', runId, '--result', fixture.resultName, '--format', 'jsonl']);
          assert.deepEqual(result.stdout.trimEnd().split('\n').map(row => JSON.parse(row)), fixture.rows);
          coldPids = [observed.pid, result.pid];
        } else {
          const cold = await invoke('saved', handoff);
          assert.equal(cold.original.runId, runId);
          assert.deepEqual(cold.original.ref, ref);
          assert.deepEqual(cold.original.rows, fixture.rows);
          coldPids = [cold.pid];
        }
        assert.equal(providerCalls(), 1);
        assert.deepEqual(await effectTargetSnapshot(target), applied);
        const {receiptCid, dispatchCid} = await checkColdAllowedFileReceipt(project, runId, applied);
        assert.equal(new Set([waiting.pid, reviewed.pid, approvalPid, ...coldPids]).size, 3 + coldPids.length);
        return {entry, runId, ref, checkpointCid, calls: 1, submissionPid: waiting.pid,
          reviewPid: reviewed.pid, approvalPid, coldPids, receiptCid, dispatchCid};
      },
    }});
  report.push({name, evidence});
}

export async function checkJoinedHttpsSecondLease(context: Parameters<typeof installedModelInputs>[0]) {
  const {consumer, platformPackage, report} = context;
  const inputs = await installedModelInputs(context, 'joined-https-second-lease', 16, ['answer']);
  const evidence = await observeInstalledModel({...inputs, joinedFile: true, standardProviderPair: true,
    installedClientJoin: {
      adopt: project => adoptInstalledModelClient(project, platformPackage, inputs.environment, true,
        {requireModelApproval: true}),
      async verify(project, certificate, fixture, providerCalls) {
        const program = join(inputs.root, 'program.json');
        const handoff = join(inputs.root, 'original.json');
        await writeFile(program, canonicalText(fixture.program), {flag: 'wx'});
        const invoke = (phase: JoinedModelPhase, path: string, checkpointNowMs?: number) =>
          invokeJoinedModelClient(consumer, project, 'remote', certificate, inputs.environment, phase, path,
            undefined, undefined, checkpointNowMs);
        const waiting = await invoke('submit-for-approval', program);
        assert.equal(waiting.original.status, 'waiting_checkpoint');
        assert.equal(providerCalls(), 0);
        await writeFile(handoff, canonicalText(waiting.original), {flag: 'wx'});
        const file = join(project, 'source-data.json');
        await rename(file, file + '.withheld');

        const interrupted = await invoke('approve-saved-lease', handoff);
        assert.equal(interrupted.original.boundary, 'infer_model_settlement_committed');
        assert.equal(interrupted.original.runId, waiting.original.runId);
        assert.ok(interrupted.original.checkpoint);
        assert.notEqual(interrupted.original.checkpoint, waiting.original.checkpoint);
        assert.equal(interrupted.original.detail?.runDefinitionCid, waiting.original.ref.runDefinitionCid);
        assert.equal(providerCalls(), 2);

        const original = readJoinedModelLease(project, waiting.original.ref);
        assert.equal(JSON.parse(original.checkpoint).checkpoint_id, interrupted.original.checkpoint);
        assert.equal(typeof original.resolution, 'string');
        assert.equal(original.settlements.length, 2);
        assert.ok(original.settlements.includes(interrupted.original.detail?.attemptCid));
        const before = await invoke('probe-model-lease', handoff, original.expires - 1);
        assert.deepEqual(before.original.ref, waiting.original.ref);
        assert.equal(before.original.runId, waiting.original.runId);
        assert.equal(before.original.status, 'resuming');
        assert.equal(before.original.resultAvailable, false);
        assert.deepEqual(readJoinedModelLease(project, waiting.original.ref), original);
        assert.equal(providerCalls(), 2);

        const resumed = await invoke('reconcile-model-lease', handoff, original.expires + 1).catch(error => {
          let retained: unknown;
          try {
            retained = describeJoinedModelResumeFailure(project, waiting.original.ref);
          } catch (inspectionFailure) {
            retained = {inspectionFailure: inspectionFailure instanceof Error ? inspectionFailure.name : 'Unknown'};
          }
          console.error(JSON.stringify({phase: 'reconcile-model-lease', point: 'after-failed-phase',
            originalRevision: original.revision, originalClaimGeneration: original.lease.generation,
            providerCalls: providerCalls(), retained}));
          throw error;
        });
        assert.equal(resumed.original.status, 'succeeded');
        assert.deepEqual(resumed.original.ref, waiting.original.ref);
        assert.equal(resumed.original.runId, waiting.original.runId);
        assert.deepEqual(resumed.original.rows, fixture.expectedRows);
        assert.equal(providerCalls(), 2);
        const cold = await invoke('saved', handoff, original.expires + 1);
        assert.deepEqual(cold.original, resumed.original);
        assert.equal(new Set([waiting.pid, interrupted.pid, before.pid, resumed.pid, cold.pid]).size, 5);
        assert.equal(providerCalls(), 2);
        return {waiting, interrupted, before, resumed, cold};
      },
    },
  });
  report.push({joinedHttpsSecondLease: evidence});
}

export async function checkOrderedFileModelReplyLoss(context: Parameters<typeof installedModelInputs>[0]) {
  const {consumer, platformPackage, report} = context;
  const inputs = await installedModelInputs(context, 'ordered-file-model-reply-loss', 16, []);
  const evidence = await observeInstalledModel({...inputs, fileModelEffect: true, dependent: 'lost-reply',
    installedClientEffect: {
      adopt: project => adoptInstalledModelClient(project, platformPackage, inputs.environment, false, {fileEffect: true}),
      async verify(project, certificate, fixture, providerCalls) {
        assert.equal(fixture.format, 'json');
        const target = join(project, 'mock/data.json');
        const before = await effectTargetSnapshot(target);
        assert.equal(before.bytes, fixture.before);
        const unknownHandoff = join(inputs.root, 'unknown-original.json');
        const invoke = (phase: JoinedModelPhase, path: string) =>
          invokeJoinedModelClient(consumer, project, 'local', certificate, inputs.environment, phase, path,
            fixture.resultName, unknownHandoff);
        const initial = await invoke('submit-reply-loss', join(project, fixture.document)).catch(async error => {
          const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
          let counts: unknown;
          try {
            const database = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
            try {
              counts = database.prepare(`SELECT namespace, count(*) AS records FROM actql_records
                WHERE namespace IN ('client_submission_preparing_attempt', 'client_runs',
                  'client_model_call_originals', 'client_model_call_settlements', 'client_effect_row_receipt')
                GROUP BY namespace ORDER BY namespace`).all();
            } finally {database.close();}
          } catch {
            // Keep the original public refusal when the Journal cannot be read.
          }
          console.error(JSON.stringify({stage: 'submit-reply-loss', providerCalls: providerCalls(),
            journal: counts ?? 'unavailable'}));
          try {
            const original = JSON.parse(await readFile(unknownHandoff, 'utf8'));
            assert.equal(providerCalls(), 2);
            const prefix = retainedDependentModelPrefix(project, original.ref);
            const reopened = await invoke('read-reply-loss', unknownHandoff);
            assert.equal(reopened.original.clientClose, 'returned');
            assert.deepEqual(reopened.original.ref, original.ref);
            assert.deepEqual(retainedDependentModelPrefix(project, reopened.original.ref), prefix);
            assert.deepEqual(await effectTargetSnapshot(target), before);
            assert.equal(providerCalls(), 2);
            console.error(JSON.stringify({stage: 'cold-original-submission', pid: reopened.pid,
              runState: original.runState, additionalProviderCalls: 0, targetUnchanged: true}));
          } catch (observationError) {
            console.error(JSON.stringify({stage: 'cold-original-submission',
              issue: observationError instanceof Error ? observationError.name : 'unknown'}));
          }
          throw error;
        });
        assert.equal(initial.original.clientClose, 'returned');
        assert.equal(providerCalls(), 2);
        const prefix = retainedDependentModelPrefix(project, initial.original.ref);
        assert.deepEqual(await effectTargetSnapshot(target), before);
        const handoff = join(inputs.root, 'original.json');
        await writeFile(handoff, canonicalText(initial.original), {flag: 'wx'});
        const cold = await invoke('saved-reply-loss', handoff);
        assert.notEqual(cold.pid, initial.pid);
        assert.deepEqual(cold.original, initial.original);
        assert.deepEqual(retainedDependentModelPrefix(project, cold.original.ref), prefix);
        assert.deepEqual(await effectTargetSnapshot(target), before);
        assert.equal(providerCalls(), 2);
        return {initial, cold, prefix, providerCalls: providerCalls()};
      },
    },
  });
  report.push({orderedFileModelReplyLoss: evidence});
}
