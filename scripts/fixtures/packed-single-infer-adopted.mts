import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, sign} from 'node:crypto';
import {appendFileSync, existsSync, mkdirSync, readFileSync, realpathSync, writeFileSync} from 'node:fs';
import type {AddressInfo} from 'node:net';
import {join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {ClientError, connect, type Client, type RunReference} from '@actql/node';
import {signCheckpointAnswer, type CheckpointSummary} from '@actql/sdk';
import {expected, program} from './installed-infer-fixture.mjs';
import {readCombinedModelEvidence} from './model-custody-fixture.mjs';
import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';

const [mode, transport] = process.argv.slice(2);
assert.ok(['success', 'failure', 'approval-wait', 'approval-approve', 'approval-replay'].includes(mode));
assert(transport === 'local' || transport === 'http');
const hostMode = transport === 'local' ? 'local' : 'remote';
const approval = mode.startsWith('approval-');
const waiting = mode === 'approval-wait';
const cold = mode === 'approval-replay';
const reopening = cold || mode === 'approval-approve';
const overrun = mode === 'failure';
const submittedProgram = structuredClone(program);
const text = approval ? 'urgent e\u0301 \u00e9\r\nline' : 'urgent';
submittedProgram.stages[0]!.steps[0]!.values!.rows[0]!.text = text;
const parent = realpathSync(process.cwd());
const directory = join(parent, transport, approval ? 'approval' : mode);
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
let calls = 0;
let taskCid: string;
const peer = packedInferHttpPeer(tls, input => {
  calls++;
  assert.equal(calls, 1);
  assert.ok(!waiting && !cold, 'Saved responses and unsigned requests cannot dispatch');
  assert.equal(input, text);
  appendFileSync(join(parent, 'provider-calls.jsonl'), JSON.stringify({mode, taskCid, transport}) + '\n');
  return {id: 'packed-request', risk: 'high', completionTokens: overrun ? 1000 : 2};
});
const {server} = peer;
try {
  const port = reopening ? Number(new URL(read<string>('model-peer.json')).port) : 0;
  await new Promise<void>((done, reject) => {
    server.once('error', reject);
    server.listen(port, '127.0.0.1', done);
  });
  if (!reopening) {
    const adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER;
    assert(adopter);
    const endpoint = `https://localhost:${(server.address() as AddressInfo).port}/v1/chat/completions`;
    execFileSync(process.execPath, [adopter, directory, endpoint, hostMode, certificatePath,
      '--result-answer', ...(approval ? ['--delegate-model'] : [])], {timeout: 30000, stdio: 'inherit'});
    save('model-peer.json', endpoint);
  }
  const {model_task_contracts: [task]} = read<{model_task_contracts: [{contract_cid: string}]}>('source/environment.json');
  taskCid = task.contract_cid;
  assert.match(taskCid, /^sha256:[a-f0-9]{64}$/u);
  setDefaultCACertificates([...priorCertificates, tls.cert.toString('utf8')]);
  const ingress = hostMode === 'local' ? {mode: 'local'} as const : {mode: 'remote', tls} as const;
  await withPackedAdoptedHost({...ingress, directory, realization: 'source-free-values'}, async options => {
    const client = await connect(options);
    try { await exercise(client); }
    finally { await client.close(); }
  });
} finally {
  server.closeAllConnections();
  try {
    if (server.listening) await new Promise<void>((done, reject) => server.close(error => error ? reject(error) : done()));
  } finally {setDefaultCACertificates(priorCertificates);}
  peer.assertHealthy();
}

async function exercise(client: Client) {
  type SubmissionRef = ReturnType<Client['newSubmission']>;
  const signal = AbortSignal.timeout(20000);
  const submissionRef = reopening ? read<SubmissionRef>('submission.json') : client.newSubmission({nonce: 'packed-single-infer'});
  if (!reopening) save('submission.json', submissionRef);
  let run;
  try {
    run = await client.start(submittedProgram, {submissionRef, signal});
  } catch (error) {
    if (!overrun || !(error instanceof ClientError) || error.code !== 'SubmissionUnknown') throw error;
    const saved = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(saved.kind, 'ready');
    run = await client.attach(saved.admission.ref, {signal});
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
    const reviewed = await client.reviewCheckpoint(summary, {signal});
    const review = JSON.parse(new TextDecoder().decode(reviewed.bytes));
    assert.equal(review.displayed_scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
    assert.equal(review.displayed_scope.model_call_slot_cids.length, 1);
    assert.equal(calls, 0);
    save('approval-run.json', {ref: run.ref, runId: state.run_id, summary});
    console.log(JSON.stringify({mode, transport, status: state.status, calls, runId: state.run_id}));
    return;
  }
  const original = reopening ? read<{ref: RunReference; runId: string; summary: CheckpointSummary}>('approval-run.json') : undefined;
  if (original !== undefined) assert.deepEqual(run.ref, original.ref);
  if (mode === 'approval-approve') {
    assert(original);
    const state = await run.status({signal});
    assert.equal(state.status, 'waiting_checkpoint');
    assert.equal(state.run_id, original.runId);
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
  }
  if (cold) {
    type Answer = Awaited<ReturnType<typeof signCheckpointAnswer>>;
    const {answer, resolution} = read<{answer: Answer; resolution: object}>('signed-answer.json');
    const repeated = await client.resolveCheckpoints([answer], {signal});
    assert.deepEqual(repeated.results, [{...resolution, status: 'duplicate'}]);
  }
  const terminal = cold ? await run.status({signal}) : await run.wait({until: 'terminal', signal});
  assert.equal(terminal.status, overrun ? 'failed' : 'succeeded', JSON.stringify(terminal));
  if (original !== undefined) assert.equal(terminal.run_id, original.runId);
  if (overrun) await assert.rejects(run.result('answer').all({signal}));
  else assert.deepEqual(await run.result('answer').all({signal}), expected);
  assert.equal(calls, cold ? 0 : 1);
  if (!approval) {
    const storeCid = 'sha256:' + createHash('sha256').update(JSON.stringify({
      version: 'actql-local-store-owner/0.1', root: join(directory, 'results'), principalId: 'operator',
    })).digest('hex');
    const evidence = readCombinedModelEvidence(directory, run.ref.runDefinitionCid, storeCid, [
      'model_call_attempt', 'model_attempt_accounting', 'model_attempt_outcome', 'model_dispatch_authority',
    ], 'adopted');
    const accounting = evidence.get('model_attempt_accounting');
    assert.equal(accounting.input_tokens, 1);
    assert.equal(accounting.output_tokens, overrun ? 1000 : 2);
    assert.equal(accounting.cost_units, null);
    assert.equal(accounting.duration_ms, null);
    assert.ok(accounting.cumulative_work > 0);
    if (overrun) {
      const outcome = evidence.get('model_attempt_outcome');
      assert.equal(outcome.category, 'contract_violation');
      assert.equal(outcome.failure, 'budget_exceeded');
    }
  }
  console.log(JSON.stringify({mode, transport, status: terminal.status, calls, ref: run.ref, runId: terminal.run_id,
    ...(approval ? {} : {evidenceHoldings: 4})}));
}
