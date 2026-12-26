// Installed Kintone DELETE uses the signed record fixture and real loopback
// HTTPS. Only the disposable process that owns the saved response is stopped.
import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {createHash, createPrivateKey, sign} from 'node:crypto';
import {once} from 'node:events';
import {readFile, realpath} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {mock} from 'node:test';
import {fileURLToPath} from 'node:url';
import {connect} from '@actql/node';
import type {CheckpointSummary, RunReference} from '@actql/sdk';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {committedEffectApprovalExit, readCommittedEffectReceipts, readPendingEffectResponses, stopAfterCommittedEffectResponse}
  from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {adoptRecordApprovalSite} from '../../../../scripts/fixtures/record-approval/installed.fixture.mjs';
import {checkReview} from '../../../../scripts/fixtures/record-approval/workflow.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {control, displayed, kintoneDeleteRowsProvider, ordered, program, token} from './kintone-delete-rows.fixture.mjs';

type Held = {ref: RunReference; runId: string; checkpoint: CheckpointSummary; review: Buffer};
const leaseMark = (root: string) => join(root, 'response.lease');
const open = (root: string, resolve: () => string = () => token) => connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: join(root, 'host'), resolveSourceSecret: resolve, resolveEffectSecret: resolve}});

async function inChild(root: string, ...[step, held]: ['capture'] | ['approve' | 'recover' | 'cold', Held]) {
  const child = fork(fileURLToPath(import.meta.url), ['kintone-delete', root, step], {
    env: {...process.env, HOME: join(root, 'home')}, serialization: 'advanced', timeout: 35_000,
  });
  const completed = once(child, 'close');
  let captured: Held | undefined;
  child.once('message', message => { captured = message as Held; });
  if (held) child.send(held);
  assert.deepEqual(await completed, [step === 'approve' ? committedEffectApprovalExit : 0, null]);
  assert(child.pid);
  return {pid: child.pid, captured};
}

async function capture(root: string): Promise<Held> {
  const client = await open(root);
  try {
    const run = await client.startSource(program, {format: 'aql', stopBefore: 'commit',
      submissionRef: client.newSubmission({nonce: 'two-kintone-deletes'})});
    const held = await run.wait({signal: AbortSignal.timeout(15_000)});
    assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
    assert.equal(held.checkpoint?.kind, 'effect_set');
    const {items} = await client.checkpoints({checkpointId: held.checkpoint!.checkpoint_id});
    assert.equal(items.length, 1);
    const checkpoint = items[0];
    assert.equal(checkpoint.checkpointCid, held.checkpoint!.checkpoint_cid);
    const bytes = Buffer.from((await client.reviewCheckpoint(checkpoint)).bytes);
    const review = JSON.parse(bytes.toString());
    checkReview(review, checkpoint, run.ref, {effects: [{effectId: 'aql_delete_effect',
      kind: 'delete', target: 'connector://kintone/inquiries', rows: displayed.map(row => ({
        identity: row.id, before: {$id: row.id, Subject: row.name, Computed: 'server', Tags: ['red']},
      }))}]});
    for (const [i, row] of displayed.entries()) {
      const guard = JSON.stringify(['12', row.id, row.revision]);
      assert.equal(review.displayed_rows[i].target_guard.version_cid,
        'sha256:' + createHash('sha256').update(guard).digest('hex'));
    }
    return {ref: run.ref, runId: held.run_id, checkpoint, review: bytes};
  } finally { await client.close(); }
}

async function resume(root: string, step: string, held: Held) {
  if (step !== 'approve') {
    const expiry = Number(await readFile(leaseMark(root), 'utf8'));
    assert(Number.isSafeInteger(expiry) && expiry > 0);
    mock.timers.enable({apis: ['Date'], now: expiry + 1});
  }
  let secretUses = 0;
  const client = await open(root, () => { secretUses++; return token; });
  try {
    const run = await client.attach(held.ref);
    assert.deepEqual(run.ref, held.ref);
    const before = await run.status();
    assert.equal(before.run_id, held.runId);
    if (step === 'approve') {
      assert.equal(before.status, 'waiting_checkpoint');
      const review = await client.reviewCheckpoint(held.checkpoint);
      assert.deepEqual(Buffer.from(review.bytes), held.review);
      const key = createPrivateKey(await readFile(join(root, 'reviewer.key')));
      stopAfterCommittedEffectResponse(join(root, 'host'), held.ref.runDefinitionCid, leaseMark(root), 1);
      const answer = await client.resolveCheckpoints([{checkpoint: held.checkpoint, decision: 'approved'}],
        {signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: held.ref.authorityScopeCid,
          sign: bytes => sign(null, bytes, key)}});
      assert.deepEqual(answer.results.map(item => item.status), ['committed']);
      await run.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
      assert.fail('Expected to stop at the second saved response before its row receipt');
    }
    assert.equal(before.status, step === 'recover' ? 'resuming' : 'succeeded');
    if (step === 'recover') {
      await assert.rejects(run.result('deleted').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    }
    const settled = await run.reconcile({signal: AbortSignal.timeout(15_000)});
    assert.equal(settled.run_id, held.runId);
    assert.equal(settled.status, 'succeeded', JSON.stringify(settled));
    // Reconciliation can commit before the Store has confirmed the Result.
    // A pending observation must become available on this same Run.
    assert.deepEqual(settled.result_availability, {deleted: {
      state: settled.result_available ? 'available' : 'unknown',
      reason: settled.result_available ? 'confirmed_present' : 'verification_pending',
      observed_at: settled.updated_at,
    }});
    assert.equal(settled.control?.physical_stop, 'confirmed');
    assert.deepEqual(await run.result('deleted').all(), displayed.map(row => ({id: row.id, previous_name: row.name})));
    const observed = await run.status();
    assert.equal(observed.run_id, held.runId);
    assert.equal(observed.status, 'succeeded');
    assert.equal(observed.result_available, true);
    assert.equal(observed.result_availability.deleted?.state, 'available');
    assert.equal(observed.result_availability.deleted?.reason, 'confirmed_present');
    assert.ok(observed.revision >= settled.revision);
    assert.equal(secretUses, 0);
    if (step === 'cold') {
      assert.equal(settled.revision, before.revision);
      assert.equal(observed.revision, before.revision);
    }
  } finally { await client.close(); }
}

if (process.argv[2] === 'kintone-delete') {
  const [, , , root, step] = process.argv;
  if (step === 'capture') {
    const held = await capture(root);
    process.send!(held);
  } else {
    const [held] = await once(process, 'message');
    await resume(root, step, held);
  }
} else test('adopted Kintone DELETE restores the second saved response without repeating either approved write',
  {timeout: 120_000}, async t => {
    const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(binary);
    const local = new URL('./_build/local-runtime/artifact.json', import.meta.resolve('@actql/local-node'));
    const sdk = JSON.parse(await readFile(local, 'utf8'));
    assert.match(sdk.sourceSha, /^[a-f0-9]{40}$/u);
    assert.equal(createHash('sha256').update(await readFile(binary)).digest('hex'), sdk.binarySha256);
    const scratch = await createOwnedScratch({parent: await realpath(tmpdir()), prefix: 'kintone-delete-',
      label: 'Two approved Kintone rows'});
    const root = scratch.path, site = kintoneDeleteRowsProvider();
    const tls = await openHttpsExchangeFixture(t, {routes: site.routes, credential: {name: 'x-cybozu-api-token', value: token}});
    const {stateRoot} = await adoptRecordApprovalSite(root, {origin: tls.origin, caPath: await realpath(tls.caPath)},
      {...site.installation, authorizedResultNames: ['deleted']});
    assert.deepEqual(tls.seen(), []);
    const {pid: initial, captured} = await inChild(root, 'capture');
    assert(captured);
    const deletes = () => tls.seen().filter(call => call.headers['x-http-method-override'] === 'DELETE');
    assert.equal(deletes().length, 0);
    const receipts = () => readCommittedEffectReceipts(stateRoot, captured.ref.runDefinitionCid);
    const pending = () => readPendingEffectResponses(stateRoot, captured.ref.runDefinitionCid);
    assert.deepEqual(receipts(), []);
    assert.deepEqual(pending(), []);
    const {pid: approved} = await inChild(root, 'approve', captured);
    assert.deepEqual(deletes().map(call => JSON.parse(call.body)), ordered.map(({id, revision}) =>
      ({app: '12', ids: [id], revisions: [revision]})));
    const prior = receipts();
    assert.equal(prior.length, 1);
    const waiting = pending();
    assert.equal(waiting.length, 1);
    const [saved] = waiting;
    const digest = createHash('sha256').update('{}').digest('hex');
    assert.equal(saved.bytes, 2);
    const traffic = tls.seen().length;
    const {pid: recovered} = await inChild(root, 'recover', captured);
    const complete = receipts();
    assert.equal(complete.length, 2);
    assert.deepEqual(pending(), []);
    assert.deepEqual(complete.find(row => row.record_key === prior[0].record_key), prior[0]);
    const receipt = (row: typeof complete[number]) => JSON.parse(Buffer.from(row.body as Uint8Array).toString());
    const review = JSON.parse(captured.review.toString());
    const [later, earlier] = review.displayed_rows;
    assert.notEqual(earlier.row_preview_cid, later.row_preview_cid);
    assert.equal(receipt(prior[0]).row_preview_cid, earlier.row_preview_cid);
    const next = receipt(complete.find(row => row.record_key !== prior[0].record_key)!);
    assert.equal(next.dispatch_entry_cid, saved.dispatch);
    assert.equal(saved.metadata, [next.credential_use_cid, '200', digest].join('\n'));
    assert.equal(next.row_preview_cid, later.row_preview_cid);
    assert.notEqual(next.dispatch_entry_cid, receipt(prior[0]).dispatch_entry_cid);
    for (const item of complete.map(receipt)) {
      assert.equal(item.effect_preview_cid, review.effect_preview_cid);
      assert.deepEqual(item.typed_outcome, {state: 'applied', result: {}});
      assert.equal(item.http_status_code, 200);
      assert.equal(item.response_byte_count, 2);
      assert.equal(item.response_physical_sha256, digest);
    }
    const {pid: cold} = await inChild(root, 'cold', captured);
    assert.equal(new Set([initial, approved, recovered, cold]).size, 4);
    assert.deepEqual(receipts(), complete);
    assert.equal(tls.seen().length, traffic);
    assert.deepEqual(site.snapshot().failures, []);
    assert.equal(site.snapshot().writes, 2);
    assert.deepEqual(site.snapshot().targets, ordered.map(row => [row.id, null]));
    assert.deepEqual(site.snapshot().control, control);
    scratch.passed();
  });
