// Exercise the installed Effect decision and its real Checkpoint codec. The
// Journal port observes the physical write and supplies a single test claim.
// Public Host tests cover signed approval and durable reopening.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as checkpoint from '../../_build/js/release/build/checkpoint_runtime_node/checkpoint_runtime_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {authorizationDispatchFacts} from '../host-common/authorization-gate.mjs';
import {canonicalJson, createLocalAuthorizationGate} from './local-account-config.mjs';
import {physicalLocal} from '../connectors/local/test/fixtures/file-store-authorization.mjs';
import {installedCheckpointLimits, installedHostDeciderOptions, openInstalledEffectCheckpointAuthorization,
  withCombinedEffectDecision} from './client-checkpoints.mjs';
import {checkpointEffectReviewDouble} from './fixtures/checkpoint-effect-review.fixture.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const tuple = {connection: 'reference', resource: 'records', operation: 'effect'};
async function fixture(t, {outcome = 'allow', decide, originalRun = false,
  deferAdvanceMs = 0, scope = tuple} = {}) {
  const original = Object.freeze({});
  const runDefinition = Object.freeze({identity: cid('1')});
  const clock = Date.parse('2026-10-17T00:00:00.000Z');
  let sample = clock;
  const continuationWire = canonicalJson({request: 'original',
    requested_stop: {intent_cid: cid('6')}});
  let retained = 0;
  let current = true;
  let receipt;
  let owned = false, entered = false, leaseEnd = 0;
  const writes = [];
  const checkpointFacts = body => {
    const result = JSON.parse(checkpoint.checkpointSealBody(JSON.stringify(body)));
    assert.equal(result.ok, true);
    const checkpointCid = JSON.parse(result.checkpoint_wire).checkpoint_cid;
    return {checkpointCid, checkpointId: body.checkpoint_id,
      runId: body.run_id, runDefinitionCid: body.run_definition_cid,
      phase: body.phase, kind: body.kind, reasonCode: body.reason_code,
      subject: body.subject, continuationStateCid: body.continuation_state_cid,
      reviewProjectionCid: body.review_projection_cid, requirements: body.requirements,
      requiredArtifact: {cid: body.required_artifact.artifact_cid, type: body.required_artifact.artifact_type},
      humanSummary: body.human_summary, createdAt: body.created_at, expiresAt: body.expires_at};
  };
  const code = value => Object.assign(new Error(value), {code: value});
  const holder = Object.freeze({intentId: 'original', claimant: 'same-host', generation: 1});
  const admit = (claim, {checkpointCid = receipt?.checkpointCid} = {}) => {
    if (!owned || claim?.intentId !== holder.intentId || claim?.claimant !== holder.claimant ||
        claim?.generation !== holder.generation) throw code('ResumeNotClaimed');
    if (sample >= leaseEnd) throw code('ResumeClaimStale');
    assert.equal(checkpointCid, receipt.checkpointCid);
    return {...holder, checkpointCid, resolutionCid: cid('8'), kind: receipt.kind, authority: 'reviewer',
      configurationCid: receipt.configurationCid, decisionSubjectCid: receipt.decisionSubjectCid,
      requiredArtifactCid: receipt.requiredArtifact.cid, requestedClaims: [], observedClaims: []};
  };
  const journalPort = {
    submitResolution() {assert.fail('These cases receive an already established original claim');},
    persistCheckpoint(input) {
      assert.equal(writes.length, 0, 'The same Test Run may not persist a second review');
      receipt = {...checkpointFacts(input.body), configurationCid: input.configurationCid,
        decisionSubjectCid: input.decisionSubjectCid};
      writes.push(receipt);
      return receipt;
    },
    inspect(checkpointCid) {
      return receipt?.checkpointCid === checkpointCid ? receipt : undefined;
    },
    admitResume: admit,
    enterResumedDispatch(claim, {checkpointCid, dispatchIdentity}) {
      const original = admit(claim, {checkpointCid});
      assert.equal(entered, false);
      entered = true;
      return {...original, mode: 'start', dispatchIdentity};
    },
  };
  const gates = new Set();
  const control = {...runtimeCore(moon).publicationControl,
    runDefinitionLifetime(value, expectedCid) {
      assert.strictEqual(value, runDefinition);
      assert.equal(expectedCid, runDefinition.identity);
      return {createdAt: new Date(clock).toISOString(),
        validUntil: new Date(clock + 60_000).toISOString()};
    },
    requestedEffectStopIntentCid(value) { assert.equal(value, original); return cid('6'); },
    requestedEffectStopLifetime(value) {
      assert.equal(value, original);
      return {createdAt: new Date(clock).toISOString(),
        validUntil: new Date(clock + 60_000).toISOString()};
    },
    sealRequestedEffectStop(value, bodyWire, continuation, limits) {
      assert.equal(value, original, 'only the original opaque stop is accepted');
      assert.equal(continuation, continuationWire);
      assert.ok(limits.maxWireBytes > 0);
      const body = JSON.parse(bodyWire);
      assert.equal(body.run_id, 'requested-run');
      assert.equal(body.run_definition_cid, cid('1'));
      assert.equal(body.subject.unit_id, 'effect');
      assert.equal(body.required_artifact.artifact_cid, cid('2'));
      assert.equal(body.reason_code, 'user_requested_stop');
      const sealed = JSON.parse(checkpoint.checkpointSealBody(bodyWire));
      assert.equal(sealed.ok, true, JSON.stringify(sealed));
      return sealed.checkpoint_wire;
    }};
  const accountConfiguration = canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'local',
    entries: [{entry_id: 'write', outcome, principal: {all: true},
      connection: {any_of: [scope.connection]}, resource: {any_of: [scope.resource]},
      operation: {any_of: [scope.operation]}, exclusions: []}]});
  const authorization = {accountConfiguration, ...(decide === undefined ? {} : {decide})};
  const decider = installedHostDeciderOptions(authorization, ['reviewer']);
  const open = async () => withCombinedEffectDecision({
    ownerPrincipal: 'owner', authorityScopeCid: cid('3'), siteKey: 'local',
    realizationKey: 'source-free-values', environmentCid: cid('4'), authorization, decider,
  }, undefined, ({binding, configurationCid}) => ({binding, configurationCid}));
  const options = () => ({runId: 'requested-run', runDefinitionCid: cid('1'),
    ...(originalRun ? {runDefinition} : {}),
    unitId: 'effect', declaredResults: ['answer'], reviewWire: '{"preview":"original"}',
    projectReview: checkpointEffectReviewDouble(control,cid('2')),
    continuationWire, requestedStop: original,
    assertRequestedStopCurrent() {
      if (!current) throw Object.assign(new Error('OriginalRetired'), {code: 'OriginalRetired'});
    }, async beforeDefer() { retained++; sample += deferAdvanceMs; }});
  const gate = async ({binding, configurationCid}, changed = {}) => {
    const limits = installedCheckpointLimits(authorization);
    const result = await openInstalledEffectCheckpointAuthorization({
      account: {accountConfiguration, principal: 'owner', ...decider},
      configurationCid, authorityScopeCid: cid('3'), contractControl: control, journalPort,
      async holdEffectEvidence(_, definition, review, continuation) {
        assert.equal(definition, cid('1'));
        assert.equal(continuation, continuationWire);
        assert.ok(review.identity);
        return `sha256:${createHash('sha256').update(continuation).digest('hex')}`;
      },
      binding, authorities: [{keyId: 'reviewer-key', reviewerId: 'reviewer'}], effectClaims: [],
      checkpointTtlMs: limits.checkpointTtlMs, maxReviewBytes: limits.maxReviewBytes, now: () => sample,
    }, {...options(), ...changed});
    gates.add(result);
    return result;
  };
  const approve = () => {
    assert.ok(receipt);
    owned = true;
    leaseEnd = sample + 1000;
    return {claim: {claim: holder, checkpointCid: receipt.checkpointCid}};
  };
  t.after(() => {
    for (const ownedGate of gates) ownedGate.close();
    decider.decisionBudget.close();
  });
  return {open, gate, approve, options, original, accountConfiguration, writes,
    entered: () => entered, retained: () => retained,
    advance(ms) {sample += ms;}, retire() {current = false;}};
}

test('requested first Effect stops Account Allow and uses the original claim without granting permission', async t => {
  const f = await fixture(t);
  let installed = await f.open();
  const before = await f.gate(installed);
  const waiting = await before.authorize('effect_commit', tuple, {subjectCid: cid('2')});
  assert.equal(waiting.action, 'waiting');
  assert.equal(waiting.reason, 'user_requested_stop');
  assert.equal(authorizationDispatchFacts(waiting), undefined);
  assert.equal(f.retained(), 1);
  assert.equal(f.writes.length, 1);
  before.close();
  installed = await f.open();
  const {claim} = f.approve();
  const after = await f.gate(installed, {beforeDefer() { assert.fail('No recapture on resume'); }});
  const options = {subjectCid: cid('2'), resumption: {claim}};
  const allowed = await after.resume('effect_commit', tuple, options);
  assert.equal(allowed.action, 'dispatch');
  assert.equal(allowed.basis, 'account_allow');
  assert.equal(allowed.admission, undefined, 'Account permission is not a review grant');
  assert.equal(authorizationDispatchFacts(allowed).principal, 'owner');
  const admission = after.continuationAdmission(options.resumption, options.subjectCid);
  assert.equal(admission.checkpointCid, waiting.checkpoint.checkpointCid);
  admission.enter('same-effect-set');
  assert.throws(() => admission.enter('second-effect-set'), {code: 'ResumeAdmissionConsumed'});
  assert.equal(f.retained(), 1);
  assert.equal(f.writes.length, 1,
    'the requested stop remains durably fulfilled rather than being reissued');
});

test('requested first Effect approval cannot answer a current Delegate request', async t => {
  let permit = true;
  let asks = 0;
  const f = await fixture(t, {outcome: 'delegate', decide: view => {
    asks++;
    return permit ? {decision: 'permit', subject: view.subject, authority: 'reviewer', claims: []}
      : {decision: 'unavailable'};
  }});
  const installed = await f.open();
  const first = await f.gate(installed);
  assert.equal((await first.authorize('effect_commit', tuple, {subjectCid: cid('2')})).reason,
    'user_requested_stop');
  const {claim} = f.approve();
  first.close();
  permit = false;
  const resumed = await f.gate(installed);
  const refused = await resumed.resume('effect_commit', tuple,
    {subjectCid: cid('2'), resumption: {claim}});
  assert.notEqual(refused.action, 'dispatch');
  assert.equal(authorizationDispatchFacts(refused), undefined);
  assert.equal(asks, 2, 'the actual Host decision is asked, not reconstructed from review claims');
  assert.equal(f.entered(), false);
});

for (const requestedStop of [false, true]) {
  test(`delegated Effect expiry preserves the original Run deadline: requestedStop=${requestedStop}`, async t => {
    const f = await fixture(t, {outcome: 'delegate', originalRun: true});
    const installed = await f.open();
    const gate = await f.gate(installed, requestedStop ? {} :
      {requestedStop: undefined, assertRequestedStopCurrent: undefined});
    const result = await gate.authorize('effect_commit', tuple, {subjectCid: cid('2')});
    assert.equal(result.action, 'waiting');
    const [view] = f.writes;
    assert.equal(view.reasonCode, 'delegated_decision_deferred');
    assert.equal(Date.parse(view.expiresAt), Date.parse('2026-10-17T00:01:00.000Z') - 1);
    assert.equal(f.writes.length, 1);
    assert.equal(f.retained(), 1);
  });
  test(`delegated Effect refuses an empty original Run window: requestedStop=${requestedStop}`, async t => {
    const f = await fixture(t, {outcome: 'delegate', originalRun: true,
      deferAdvanceMs: 59_999});
    const installed = await f.open();
    const gate = await f.gate(installed, requestedStop ? {} :
      {requestedStop: undefined, assertRequestedStopCurrent: undefined});
    const refused = await gate.authorize('effect_commit', tuple, {subjectCid: cid('2')});
    assert.equal(refused.action, 'failure');
    assert.equal(refused.detail, 'CheckpointNotPersisted');
    assert.equal(refused.error.code, 'RequestedEffectStopLifetimeUnavailable');
    assert.equal(authorizationDispatchFacts(refused), undefined);
    assert.equal(f.writes.length, 0);
    assert.equal(f.retained(), 1, 'same capture is retained, never renewed');
  });
}

test('requested first Effect retains genuine delegated review and Account Deny behavior', async t => {
  for (const outcome of ['delegate', 'deny']) {
    const f = await fixture(t, {outcome});
    const installed = await f.open();
    const gate = await f.gate(installed);
    const result = await gate.authorize('effect_commit', tuple, {subjectCid: cid('2')});
    assert.equal(result.action, outcome === 'deny' ? 'deny' : 'waiting');
    const checkpoints = f.writes;
    assert.equal(checkpoints.length, outcome === 'deny' ? 0 : 1);
    if (outcome === 'delegate') {
      assert.equal(checkpoints[0].reasonCode, 'delegated_decision_deferred');
      const {claim} = f.approve();
      const after = await f.gate(installed);
      const resumed = await after.resume('effect_commit', tuple,
        {subjectCid: cid('2'), resumption: {claim}});
      assert.equal(resumed.action, 'dispatch');
      assert.equal(resumed.basis, 'resumed');
      assert.equal(typeof resumed.admission.enter, 'function');
    }
  }
});

test('requested first Effect rejects foreign Preview and retired original before ownership entry', async t => {
  const f = await fixture(t);
  const installed = await f.open();
  const first = await f.gate(installed);
  await first.authorize('effect_commit', tuple, {subjectCid: cid('2')});
  const {claim} = f.approve();
  const after = await f.gate(installed);
  await assert.rejects(after.resume('effect_commit', tuple,
    {subjectCid: cid('9'), resumption: {claim}}), {code: 'RequestedEffectStopBindingChanged'});
  f.retire();
  await assert.rejects(after.resume('effect_commit', tuple,
    {subjectCid: cid('2'), resumption: {claim}}), {code: 'OriginalRetired'});
  assert.equal(f.entered(), false);
});


test('requested-stop approval without a held claim cannot enter protected dispatch', async t => {
  const f = await fixture(t), installed = await f.open(), first = await f.gate(installed);
  await first.authorize('effect_commit', tuple, {subjectCid: cid('2')});
  const {claim} = f.approve();
  const resumed = await f.gate(installed);
  let protectedDispatches = 0;
  await assert.rejects(async () => {
    const permission = await resumed.resume('effect_commit', tuple, {subjectCid: cid('2')});
    assert.equal(permission.action, 'dispatch');
    resumed.continuationAdmission(undefined, cid('2')).enter('effect-set');
    protectedDispatches++;
  }, {code: 'ResumeNotClaimed'});
  assert.throws(() => resumed.continuationAdmission(undefined, cid('2')), {code: 'ResumeNotClaimed'});
  assert.equal(protectedDispatches, 0);
  assert.equal(f.entered(), false);
});

test('requested-stop claim expiry after permission selection prevents admission entry', async t => {
  const f = await fixture(t), installed = await f.open(), first = await f.gate(installed);
  await first.authorize('effect_commit', tuple, {subjectCid: cid('2')});
  const {claim} = f.approve();
  const resumed = await f.gate(installed), options = {subjectCid: cid('2'), resumption: {claim}};
  const permission = await resumed.resume('effect_commit', tuple, options);
  assert.equal(permission.action, 'dispatch');
  assert.equal(permission.basis, 'account_allow');
  const admission = resumed.continuationAdmission(options.resumption, options.subjectCid);
  f.advance(1001); // Original claim lease is 1000 ms, original Run remains live.
  let protectedDispatches = 0;
  assert.throws(() => {admission.enter('effect-set'); protectedDispatches++;}, {code: 'ResumeClaimStale'});
  assert.equal(protectedDispatches, 0);
  assert.equal(f.entered(), false);
  assert.throws(() => resumed.continuationAdmission(options.resumption, options.subjectCid), {code: 'ResumeClaimStale'});
});


// This composes the actual compiled Account gate, the existing claim port,
// and Local driver/native Files. The stop projection and Run/Content domain
// ports remain explicit fixtures; this is not managed public STORE acceptance.
for (const outcome of ['allow', 'delegate']) {
test(`approved ${outcome} reaches the real Local grant after original claim entry`,
  {skip: process.platform !== 'linux' || process.arch !== 'x64'
    ? 'Physical Files fixture requires Linux x64; common checkpoint cases remain enabled' : false}, async t => {
  const scope = {connection: 'local', resource: 'files', operation: 'effect'};
  const f = await fixture(t, {scope, outcome}), installed = await f.open(), first = await f.gate(installed);
  const authorization = await createLocalAuthorizationGate({
    accountConfiguration: f.accountConfiguration, principal: 'owner'});
  t.after(() => authorization.close());
  const physical = await physicalLocal(t, authorization, {subjectCid: cid('2')});
  const grant = decision => physical.grant(decision);
  const waiting = await first.authorize('effect_commit', scope, {subjectCid: cid('2')});
  assert.equal(waiting.action, 'waiting');
  assert.throws(() => grant(waiting), {code: 'LocalStoreNotAuthorized'});
  const {claim} = f.approve(), resumed = await f.gate(installed);
  const options = {subjectCid: cid('2'), resumption: {claim}};
  const permission = await resumed.resume('effect_commit', scope, options);
  assert.equal(permission.basis, outcome === 'allow' ? 'account_allow' : 'resumed');
  const admission = permission.admission ??
    resumed.continuationAdmission(options.resumption, options.subjectCid);
  admission.enter('original-local-effect-set');
  const issued = grant(permission);
  await physical.send(issued);
  assert.deepEqual(await readFile(join(physical.directory, 'result.txt')), physical.bytes);
  assert.equal(physical.renames(), 1);
  await assert.rejects(physical.send(issued), {code: 'ForeignLocalStoreUse'});
  assert.equal(physical.renames(), 1);
  assert.throws(() => admission.enter('replacement-effect-set'), {code: 'ResumeAdmissionConsumed'});
  assert.throws(() => grant({...permission}), {code: 'LocalStoreNotAuthorized'});
});
}
