// Independent signature and bounded Core proof vectors. Installed SDK tests
// exercise durable approval and provider entry on the combined journal.
import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash, createPrivateKey, createPublicKey, sign, verify} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {signedAnswer} from '../../packages/sdk/checkpoints.mjs';
import {recordCheckpointApproval, checkpointApprovalFacts} from '../host-common/checkpoint-approval.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';

const runtime = await loadCheckpointRuntime();
const fixture = JSON.parse(readFileSync(new URL('./fixtures/model-resolution-crypto.json', import.meta.url), 'utf8'));
// Independent JSON/hashlib fixture inputs use ASCII and safe integers. This
// small verifier canonicalizer deliberately does not reuse SDK output helpers.
const canonical = value => Array.isArray(value)
  ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);
const cidOf = value => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;
const without = (value, ...keys) => Object.fromEntries(Object.entries(value).filter(([key]) => !keys.includes(key)));
const admitted = text => {const result = JSON.parse(text); assert.equal(result.ok, true, text); return result;};
const privateKey = offset => createPrivateKey({format: 'der', type: 'pkcs8', key: Buffer.concat([
  Buffer.from('302e020100300506032b657004220420', 'hex'),
  Buffer.from(Array.from({length: 32}, (_, index) => index + offset)),
])});
const reviewer = privateKey(0);
const reviewerPublic = createPublicKey(reviewer);
const host = privateKey(32);
const hostPublic = createPublicKey(host);
const signer = {keyId: 'reviewer-key', reviewerId: 'alice',
  sign: bytes => sign(null, bytes, reviewer)};

const decidedAt = '2026-09-25T12:00:00.000Z';
const request = {...fixture.request, fixedInputReceiptWire: canonical({testOnly: true,
  inputArtifactCid: JSON.parse(fixture.request.scopeWire).input_artifact_cid})};
const authorities = JSON.stringify([{key_id: signer.keyId, reviewer_id: signer.reviewerId}]);

function scopeForReview({reviewExpiresAt, checkpointExpiresAt} = {}) {
  const original = structuredClone(request);
  const checkpoint = JSON.parse(original.checkpointWire);
  if (reviewExpiresAt !== undefined) {
    const review = JSON.parse(original.reviewWire);
    review.expires_at = reviewExpiresAt;
    review.review_projection_cid = cidOf(without(review, 'review_projection_cid'));
    original.reviewWire = canonical(review);
    checkpoint.review_projection_cid = review.review_projection_cid;
  }
  if (checkpointExpiresAt !== undefined) checkpoint.expires_at = checkpointExpiresAt;
  checkpoint.checkpoint_cid = cidOf(without(checkpoint, 'checkpoint_cid'));
  original.checkpointWire = canonical(checkpoint);
  const inventory = admitted(runtime.modelCallSetAdmit(canonical(original)));
  const summary = {checkpointId: checkpoint.checkpoint_id, checkpointCid: checkpoint.checkpoint_cid,
    kind: checkpoint.kind, phase: checkpoint.phase, subject: {kind: 'run_unit', runId: inventory.runId,
      runDefinitionCid: inventory.runDefinitionCid},
    requiredArtifact: {type: checkpoint.required_artifact.artifact_type, cid: checkpoint.required_artifact.artifact_cid},
    preparedInvocationCid: inventory.preparedInvocationCid, reviewProjectionCid: checkpoint.review_projection_cid,
    requirements: checkpoint.requirements, createdAt: checkpoint.created_at, expiresAt: checkpoint.expires_at,
    humanSummary: checkpoint.human_summary};
  return {original, checkpoint, inventory, summary};
}

async function verifyAnswer(summary) {
  const answer = await signedAnswer(summary, 'approved', signer, decidedAt);
  const resolution = JSON.parse(answer.resolutionWire);
  const {preimage} = admitted(runtime.resolutionProofPreimage(answer.resolutionWire));
  assert.equal(preimage, cidOf(without(resolution, 'proof', 'resolution_cid')));
  assert.equal(verify(null, Buffer.from(preimage), reviewerPublic, Buffer.from(resolution.proof.signature, 'base64')), true);
  const approval = JSON.parse(answer.approvalEvidenceWire).compatibility_approval;
  const input = admitted(runtime.approvalVerificationInput(answer.approvalEvidenceWire));
  assert.deepEqual({preimage: input.preimage, keyId: input.key_id, approver: input.approver,
    scope: input.authority_scope_cid, signature: input.signature},
  {preimage: cidOf(without(approval, 'proof', 'run_scope_approval_cid')),
    keyId: signer.keyId, approver: signer.reviewerId, scope: null, signature: approval.proof.signature});
  assert.equal(verify(null, Buffer.from(input.preimage), reviewerPublic, Buffer.from(input.signature, 'base64')), true);
  return {answer, authentication: JSON.stringify({...fixture.authentication, proof_preimage: preimage})};
}

async function approve({original, summary}) {
  const {answer, authentication} = await verifyAnswer(summary);
  const input = [canonical(original), original.checkpointWire, answer.resolutionWire,
    answer.approvalEvidenceWire, authentication, authorities, decidedAt];
  const candidate = admitted(runtime.modelResolutionAdmit(...input));
  const signature = sign(null, Buffer.from(candidate.attestation_preimage), host).toString('base64');
  return admitted(runtime.modelResolutionDecide(...input, 'host-key', signature, 'open', '', '[]'));
}

test('compiled Core binds the independently signed Model approval and Host attestation', async () => {
  const f = scopeForReview();
  const approval = await approve(f);
  assert.equal(approval.action, 'commit');
  assert.equal(approval.decision, 'approved');
  const verified = JSON.parse(approval.verified_resolution_wire);
  const {preimage} = admitted(runtime.verifiedAttestationPreimage(approval.verified_resolution_wire));
  assert.equal(preimage, cidOf(without(verified, 'host_attestation', 'verified_resolution_cid')));
  const signature = Buffer.from(verified.host_attestation.signature, 'base64');
  assert.equal(verify(null, Buffer.from(preimage), hostPublic, signature), true);
  signature[0] ^= 1;
  assert.equal(verify(null, Buffer.from(preimage), hostPublic, signature), false);
  const decision = recordCheckpointApproval(Object.freeze({boundary: 'activation',
    action: 'dispatch', basis: 'resumed_approval', checkpointCid: f.summary.checkpointCid}),
  {checkpointCid: f.summary.checkpointCid, runId: f.inventory.runId,
    runDefinitionCid: f.inventory.runDefinitionCid, scopeCid: f.inventory.scopeCid,
    preparedInvocationCid: f.inventory.preparedInvocationCid});
  assert.deepEqual(checkpointApprovalFacts(decision), {checkpointCid: f.summary.checkpointCid,
    runId: f.inventory.runId, runDefinitionCid: f.inventory.runDefinitionCid,
    scopeCid: f.inventory.scopeCid, preparedInvocationCid: f.inventory.preparedInvocationCid});
  assert.equal(checkpointApprovalFacts(Object.freeze({...decision})), undefined);
});

for (const {name, expiresAt, reviewExpiresAt} of [
  {name: 'review', expiresAt: '2026-09-26T13:00:00.000Z'},
  {name: 'Run', expiresAt: '2026-09-26T14:00:00.000Z', reviewExpiresAt: '2026-09-26T15:00:00.000Z'},
]) {
  test(`compiled Core fences a new Model call at exact ${name} expiry even with the original approval`, async () => {
    const f = scopeForReview({checkpointExpiresAt: '2026-09-26T16:00:00.000Z', reviewExpiresAt});
    const approval = await approve(f);
    const at = time => runtime.modelInvocationGrantAt(canonical(f.original),
      f.original.checkpointWire, approval.verified_resolution_wire, time);
    const justBefore = new Date(Date.parse(expiresAt) - 1).toISOString();
    assert.equal(admitted(at(justBefore)).expiresAt, expiresAt);
    assert.equal(admitted(runtime.resumedApprovalAt(approval.verified_resolution_wire, expiresAt)).current, true);
    assert.equal(JSON.parse(at(expiresAt)).ok, false);
  });
}

test('compiled Core checks current Model review expiry after sealing an immediate approval', async () => {
  const f = scopeForReview({checkpointExpiresAt: '2026-09-26T16:00:00.000Z'});
  const {answer, authentication} = await verifyAnswer(f.summary);
  const args = [canonical(f.original), canonical(without(f.checkpoint, 'checkpoint_cid')),
    answer.resolutionWire, answer.approvalEvidenceWire, authentication, authorities, decidedAt];
  const original = admitted(runtime.modelResolutionAdmitImmediate(...args));
  const signature = sign(null, Buffer.from(original.attestation_preimage), host).toString('base64');
  const result = admitted(runtime.modelResolutionSealImmediate(...args, 'host-key', signature));
  const grant = at => JSON.parse(runtime.modelImmediateInvocationGrantAt(canonical(f.original),
    f.original.checkpointWire, result.verified_resolution_wire, at));
  assert.equal(grant('2026-09-26T12:59:59.999Z').ok, true);
  assert.equal(grant('2026-09-26T13:00:00.000Z').ok, false);
});

function attemptOriginals(localRequest, ordinal) {
  const slot = JSON.parse(localRequest.slotWires[ordinal]);
  const authority = JSON.parse(fixture.authorityWire);
  authority.model_task_cid = slot.model_task_cid;
  authority.fixed_request_cid = slot.fixed_request_cid;
  authority.resource = slot.model_task_cid;
  authority.self_cid = cidOf(without(authority, 'self_cid'));
  const attempt = JSON.parse(fixture.attemptWire);
  attempt.slot_cid = slot.model_call_slot_cid;
  attempt.model_task_cid = slot.model_task_cid;
  attempt.fixed_request_cid = slot.fixed_request_cid;
  attempt.authority_evidence_cid = authority.self_cid;
  attempt.self_cid = cidOf(without(attempt, 'self_cid'));
  return {ordinal, slotCid: slot.model_call_slot_cid, attemptIndex: 1,
    attemptCid: attempt.self_cid, attemptWire: canonical(attempt), authorityWire: canonical(authority)};
}
test('compiled stopped proof distinguishes terminal contract violations from unknown attempts', () => {
  const original = attemptOriginals(request, 0);
  const seal = body => canonical({...body, self_cid: cidOf(body)});
  const accounting = {version: 'actql-model-attempt-accounting/0.1',
    attempt_cid: original.attemptCid, slot_cid: original.slotCid,
    cumulative_work: 23, uncertain_wire_bytes: 66536,
    input_tokens: 1, output_tokens: 1000, cost_units: null, duration_ms: null};
  const outcome = {version: 'actql-model-attempt-outcome/0.1',
    attempt_cid: original.attemptCid, slot_cid: original.slotCid,
    category: 'contract_violation', failure: 'budget_exceeded'};
  const check = (cost = seal(accounting), result = seal(outcome), attempt = original.attemptWire) =>
    JSON.parse(runtime.modelStoppedCallAdmit(canonical(request), 0, attempt,
      original.authorityWire, cost, result));
  const accepted = check();
  assert.equal(accepted.ok, true, JSON.stringify(accepted));
  assert.equal(accepted.state, 'SavedFailure');
  assert.equal(accepted.attemptCid, original.attemptCid);
  assert.equal(accepted.captureCid, undefined);
  for (const category of ['cancelled', 'result_unknown', 'provider_failure', 'ok']) {
    assert.equal(check(seal(accounting), seal({...outcome, category})).ok, false);
  }
  assert.equal(check('', seal(outcome)).ok, false);
  assert.equal(check(seal(accounting), '').ok, false);
  assert.equal(check(seal({...accounting, slot_cid: `sha256:${'f'.repeat(64)}`})).ok, false);
  assert.equal(check(seal(accounting), seal({...outcome, attempt_cid: `sha256:${'f'.repeat(64)}`})).ok, false);
  assert.equal(check(seal(accounting), seal({...outcome, failure: 'result_unknown'})).ok, false);
});
