import assert from 'node:assert/strict';
import {readFile, stat, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';
import type {CheckpointSummary, RunReference, RunState} from '@actql/sdk';

type WaitingRun = {
  pid: number;
  ref: RunReference;
  state: RunState;
  checkpoint: CheckpointSummary;
  preview: string;
};

const phase = process.argv[2];
assert(phase === 'fresh' || phase === 'cold');
assert.deepEqual(process.execArgv, []);
assert.equal(process.env.NODE_OPTIONS, undefined);
const savedPath = 'waiting-effect-run.json';
const data = 'mock/data.json';
const before = await readFile(data);
const saved: WaitingRun | undefined = phase === 'cold'
  ? JSON.parse(await readFile(savedPath, 'utf8')) : undefined;
const signal = AbortSignal.timeout(30_000);

if (saved === undefined) await assert.rejects(stat('.actql'), {code: 'ENOENT'});
else assert.notEqual(process.pid, saved.pid);

const client = await connect({mode: 'local', profile: 'mock'});
let observation: WaitingRun;
try {
  const run = saved === undefined ? await startTemplate() : await client.attach(saved.ref);
  if (saved !== undefined) assert.deepEqual(run.ref, saved.ref);
  const state = saved === undefined ? await run.wait({signal}) : await run.status({signal});
  assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.control?.cancellation_requested, false);
  assert.equal(state.result_available, false);
  assert.equal(state.result_availability?.updates?.state, 'unavailable');
  assert.equal(state.result_availability?.updates?.reason, 'not_published');
  assert.equal(state.checkpoint?.kind, 'effect_set');
  assert.deepEqual(state.next_action, {kind: 'resolve_checkpoint', checkpoint_id: state.checkpoint.id});
  const page = await client.checkpoints({checkpointId: state.checkpoint.id, signal});
  assert.equal(page.items.length, 1);
  const checkpoint = page.items[0];
  assert.equal(checkpoint.phase, 'commit');
  assert.equal(checkpoint.checkpointCid, state.checkpoint.checkpoint_cid);
  assert.deepEqual(checkpoint.requirements, ['effect_scope_approved']);
  const review = await client.reviewCheckpoint(checkpoint, {signal});
  assert.equal(review.checkpointCid, checkpoint.checkpointCid);
  assert.equal(review.artifactCid, checkpoint.reviewProjectionCid);
  const preview = Buffer.from(review.bytes);
  checkPreview(JSON.parse(preview.toString('utf8')), checkpoint);
  observation = {pid: process.pid, ref: run.ref, state, checkpoint, preview: preview.toString('base64')};
  if (saved !== undefined) assert.deepEqual(observation, {...saved, pid: process.pid});
} finally {
  await client.close();
}
assert.deepEqual(await readFile(data), before);
if (saved === undefined) {
  await writeFile(savedPath, JSON.stringify(observation), {flag: 'wx', mode: 0o600});
}
console.log(JSON.stringify({fixture: 'churn-risk-mock-effect', phase, pid: process.pid,
  ref: observation.ref, checkpoint: observation.checkpoint.checkpointCid,
  preview: observation.checkpoint.requiredArtifact?.cid, revision: observation.state.revision,
  physicalStop: observation.state.control?.physical_stop, closed: true}));

async function startTemplate() {
  const query = await readFile('churn-risk.aql', 'utf8');
  const check = await client.check(query, {kind: 'text', scope: 'bound_input', format: 'aql'});
  assert(check.outcome === 'completed', JSON.stringify(check));
  assert.equal(check.report.runnable.verdict, 'yes', JSON.stringify(check.report));
  return client.startSource(query, {format: 'aql', stopBefore: 'commit', signal});
}

function checkPreview(body: {
  version: string;
  review_projection_cid: string;
  effect_preview_cid: string;
  approval_claims: string[];
  displayed_scope: {effects: Array<{
    effect_id: string;
    kind: string;
    target: string;
    count: number;
  }>};
  displayed_rows: Array<{
    effect_id: string;
    target_row_identity: string;
    preview_strength: string;
    target_guard: {state: string; version_cid: string};
    before: {state: string; value: {Churn_Risk__c: string; Risk_Reason__c: string | null}};
    after: {state: string; value: {Churn_Risk__c: string; Risk_Reason__c: string}};
    intended_changes: {state: string; value: {Churn_Risk__c: string; Risk_Reason__c: string}};
  }>;
}, checkpoint: CheckpointSummary) {
  assert.equal(checkpoint.requiredArtifact?.type, 'effect_set_preview');
  assert.equal(body.version, 'actql-review-projection/0.1');
  assert.equal(body.review_projection_cid, checkpoint.reviewProjectionCid);
  assert.equal(body.effect_preview_cid, checkpoint.requiredArtifact.cid);
  assert.deepEqual(body.approval_claims, ['effect_scope_approved']);
  assert.equal(body.displayed_scope.effects.length, 1);
  const [effect] = body.displayed_scope.effects;
  assert.equal(effect.kind, 'update');
  assert.equal(effect.target, 'connector://salesforce/Account');
  assert.equal(effect.count, 2);
  for (const row of body.displayed_rows) {
    assert.equal(row.effect_id, effect.effect_id);
    assert.equal(row.preview_strength, 'full_diff');
    assert.equal(row.target_guard.state, 'version');
    assert.match(row.target_guard.version_cid, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(row.before.state, 'present');
    assert.equal(row.after.state, 'present');
    assert.deepEqual(row.intended_changes, row.after);
  }
  assert.deepEqual(body.displayed_rows.map(({target_row_identity: id, before, after}) => ({
    id, before: [before.value.Churn_Risk__c, before.value.Risk_Reason__c], after: after.value,
  })).sort((a, b) => a.id.localeCompare(b.id)), [
    {id: '001Acme', before: ['low', null],
      after: {Churn_Risk__c: 'high', Risk_Reason__c: 'falling usage and a competitor evaluation'}},
    {id: '001Globex', before: ['medium', null],
      after: {Churn_Risk__c: 'high', Risk_Reason__c: 'support tickets about pricing'}},
  ]);
}
