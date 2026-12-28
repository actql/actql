import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {promisify} from 'node:util';
import type {RunReference, SubmissionReference} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import localSqliteFormat from '../local-sqlite-format.json' with {type: 'json'};
import {effectTargetSnapshot, observeInstalledModel} from '../native-cli-model-scenario.mjs';
import {adoptInstalledModelClient, installedModelInputs} from './installed-file-model-effect.mjs';

const execFileAsync = promisify(execFile);

const joinedModelClient = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {dirname, join} from 'node:path';
import {connect} from '@actql/node';
import {signCheckpointAnswer} from '@actql/sdk';
const [project, phase, input, mode, certificate, effectResult, unknownHandoff] = process.argv.slice(1);
const denied = phase.endsWith('-without-infer');
const submitting = phase.startsWith('submit');
const replyLoss = phase.endsWith('-reply-loss');
const observeOnly = phase === 'read-reply-loss';
process.chdir(project);
let host, listener, client, replyLossObservation, hostClose;
function observeRunState(state) {
  return {status: state.status, revision: state.revision, physicalStop: state.control?.physical_stop,
    hasCheckpoint: state.checkpoint != null, resultAvailable: state.result_available};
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
  const run = submitting ? await client.start(inputValue, {submissionRef}).catch(async error => {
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
  } else if (phase === 'submit-for-approval') {
    const waiting = await run.wait({signal: signal()});
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    const checkpoint = waiting.checkpoint?.id;
    assert(checkpoint);
    assert.deepEqual((await client.checkpoints({checkpointId: checkpoint})).items.map(item => item.kind), ['model_invocation']);
    console.log(JSON.stringify({ref: run.ref, submissionRef, runId: waiting.run_id, status: waiting.status, checkpoint}));
  } else {
    const approved = [];
    const approvalMilliseconds = [];
    if (phase === 'approve-saved') {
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
        const {items} = await client.checkpoints({checkpointId});
        assert.equal(items.length, 1);
        assert.equal(items[0].kind, 'model_invocation');
        const answer = await signCheckpointAnswer(items[0], 'approved', {
          keyId: 'direct-model-reviewer-key', reviewerId: 'direct-model-reviewer', sign: bytes => sign(null, bytes, signer),
        });
        const started = performance.now();
        const reply = await client.resolveCheckpoints([answer]);
        approvalMilliseconds.push(Math.round(performance.now() - started));
        assert.deepEqual(reply.results.map(result => result.status), ['committed'], JSON.stringify(reply.results));
        approved.push(checkpointId);
        try {
          waiting = await run.wait({signal: signal()});
        } catch (error) {
          const observed = await run.status();
          console.error(JSON.stringify({phase, afterApproval: approved.length, state: observed.status, runId: observed.run_id,
            checkpoint: observed.checkpoint?.id, terminalError: observed.terminal_error, control: observed.control}));
          throw error;
        }
      } while (waiting.status === 'waiting_checkpoint');
    }
    const state = await run.wait({until: 'terminal', signal: signal()});
    assert.equal(state.status, denied ? 'failed' : 'succeeded', JSON.stringify(state));
    assert.equal(state.result_available, !denied);
    const result = run.result('answer');
    const original = {ref: run.ref, submissionRef, runId: state.run_id, status: state.status};
    if (denied) {
      await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
      console.log(JSON.stringify(original));
    } else {
      console.log(JSON.stringify({...original, rows: await result.all(),
        ...(phase === 'approve-saved' ? {approved, approvalMilliseconds} : {})}));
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
    if (replyLoss && host !== undefined) assert.deepEqual(hostClose, {pending: false});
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
    assert.notEqual(authority.model_invocation_scope_cid, saved.scope_cid);
    assert.equal(dependency.scope_cid, authority.model_invocation_scope_cid);
    assert.equal(dependency.ports.length, 1);
    assert.equal(dependency.ports[0].producer_scope_cid, saved.scope_cid);
    for (const cid of [dependency.ports[0].artifact_cid, dependency.ports[0].manifest_cid]) {
      assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
    }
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
  'submit-reply-loss' | 'saved-reply-loss' | 'read-reply-loss' | 'submit-for-approval' | 'approve-saved';

export async function invokeJoinedModelClient(consumer: string, project: string, mode: 'local' | 'remote', certificate: string,
  environment: NodeJS.ProcessEnv, phase: JoinedModelPhase, path: string, effectResult?: string, unknownHandoff?: string) {
  const processArgs = ['--input-type=module', '-e', joinedModelClient, project, phase, path, mode, certificate];
  if (effectResult !== undefined) processArgs.push(effectResult);
  if (unknownHandoff !== undefined) {
    assert(effectResult);
    processArgs.push(unknownHandoff);
  }
  const child = execFileAsync(process.execPath, processArgs, {
    // Two durable approvals each include signing and revalidation.
    // Bound the process separately from the wait after each reply.
    cwd: consumer, timeout: phase === 'approve-saved' ? 120000 : 30000,
    env: {...environment, NODE_EXTRA_CA_CERTS: certificate},
  });
  const {stdout} = await child;
  assert(child.child.pid);
  const original = JSON.parse(stdout) as {
    ref: RunReference; submissionRef: SubmissionReference; runId: string; status: string;
    rows?: unknown; approved?: string[]; approvalMilliseconds?: number[]; checkpoint?: string;
    clientClose?: 'returned'; hostClose?: {pending: false};
  };
  return {pid: child.child.pid, original};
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
