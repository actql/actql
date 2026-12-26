import assert from 'node:assert/strict';
import test from 'node:test';
import {receiver as moon, residentHost as coordinator, type Result} from '../../scripts/fixtures/resident-host.mjs';
import {checked as checkedRuntimeResult} from './runtime-result.mjs';
import {remoteSiteFixtureControl} from '../site-node/fixtures/remote-site-control.fixture.mjs';
import {durableOutputRecordFixture} from
  '../../scripts/fixtures/remote-output-record-fixture.mjs';

const {acceptedSiteOutput, admitDurableJson, admitPollNotSeen,
  durableOutputPollJson, durableOutputRequestJson, issueOutputPlanPollJson,
  pollQueryJson, pollReleaseJson} = coordinator;
const checked = checkedRuntimeResult as <Value>(result: Result<Value>) => Value;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

function dispatch(dispatchId = 'dispatch-a') {
  return checked(moon.coordinatorPrepareDispatch(
    'coordinator-a', cid('0'), 'task-a', 1, dispatchId, 'site-a', 1,
    cid('a'), 'local', 'local/1', 'strategy/1', cid('1'), cid('2'),
    cid('3'), cid('b'), cid('4'),
  ));
}

test('common Coordinator owner survives durable dispatch recovery', () => {
  const journal = checked(moon.coordinatorCreateJournal('coordinator-a'));
  const request = dispatch();
  const requestCid = moon.coordinatorDispatchCid(request);
  assert.deepEqual(moon.coordinatorDispatchRoute(request).slice(0, 4),
    ['coordinator-a', 'site-a', '1', 'dispatch-a']);
  assert.equal(JSON.parse(checked(moon.coordinatorPollQueryJson(request)))
    .dispatch_request_cid, requestCid);
  assert.throws(() => checked(moon.coordinatorPollDispatchJson(
    request, '{}', 1024)), {code: 'MoonBitHostFailure'});
  const admission = checked(moon.coordinatorPrepareIntent(journal, request));
  assert.equal(moon.coordinatorIntentIsNew(admission), true);
  const initialBody = checked(moon.coordinatorAdmissionDurableJson(admission));
  const initial = checked(moon.coordinatorAdmitDurableJson(initialBody));
  assert.equal(acceptedSiteOutput(admitDurableJson(initialBody)), undefined);
  for (const bytes of [1048576n, 0n]) {
    assert.throws(() => issueOutputPlanPollJson(initial,
      cid('5'), cid('6'), cid('7'), cid('8'), 'coordinator-a', 'transfer-a', 'direct',
      'store-a', 1, bytes, 2000000000000n, cid('9'), cid('a'), cid('b'), 'https://store.example'),
    {code: 'MoonBitHostFailure'});
  }
  assert.equal(moon.coordinatorDurableRevision(initial), 0);
  assert.equal(moon.coordinatorDurableDispatchCid(initial), requestCid);

  // A physical adapter must durably persist these exact bytes before commit.
  let persisted = initialBody;
  const record = checked(moon.coordinatorCommitIntent(admission));
  const unknown = checked(moon.coordinatorPrepareUnknown(record));
  assert.equal(moon.coordinatorTransitionExpectedRevision(unknown), 0);
  const unknownBody = checked(
    moon.coordinatorTransitionDurableJson(initial, unknown));
  assert.equal(JSON.parse(unknownBody).revision, 1);
  persisted = unknownBody;
  checked(moon.coordinatorCommitTransition(unknown));

  const restarted = checked(moon.coordinatorCreateJournal('coordinator-a'));
  const durable = checked(moon.coordinatorAdmitDurableJson(persisted));
  const restored = checked(moon.coordinatorRestoreDurable(restarted, durable));
  assert.equal(moon.coordinatorDurableRevision(durable), 1);
  assert.equal(moon.coordinatorDurableDispatchCid(durable), requestCid);
  assert.deepEqual(moon.coordinatorRecordStateCodes(restored),
    moon.coordinatorRecordStateCodes(record));

  const duplicate = checked(moon.coordinatorPrepareIntent(restarted, request));
  assert.equal(moon.coordinatorIntentIsNew(duplicate), false);
  assert.equal(checked(moon.coordinatorCommitIntent(duplicate)), restored);
  const reply = JSON.stringify({
    version: 'actql-remote-dispatch-response/0.1',
    dispatch_request_cid: requestCid,
    revision: 2,
    state: [3, 2, 0, 1, 0],
  });
  const response = checked(moon.coordinatorAdmitResponseJson(
    reply, moon.coordinatorDurableRequest(durable), false));
  const observed = checked(moon.coordinatorPrepareResponseObservation(
    restored, response));
  assert.equal(moon.coordinatorTransitionExpectedRevision(observed), 1);
  const observedBody = checked(moon.coordinatorResponseDurableJson(
    durable, observed, response));
  assert.equal(JSON.parse(observedBody).revision, 2);
  checked(moon.coordinatorCommitTransition(observed));
  const observedDurable = checked(moon.coordinatorAdmitDurableJson(
    observedBody));
  const finalJournal = checked(moon.coordinatorCreateJournal('coordinator-a'));
  const finalRecord = checked(moon.coordinatorRestoreDurable(
    finalJournal, observedDurable));
  assert.deepEqual(moon.coordinatorRecordStateCodes(finalRecord),
    moon.coordinatorRecordStateCodes(restored));
  assert.throws(() => checked(moon.coordinatorAdmitResponseJson(
    reply.replace(requestCid, `sha256:${'f'.repeat(64)}`),
    request, false)), {code: 'MoonBitHostFailure'});
  assert.throws(() => checked(moon.coordinatorAdmitResponseJson(
    reply, request, true)), {code: 'MoonBitHostFailure'});
  assert.throws(() => checked(moon.coordinatorPrepareIntent(
    restarted, dispatch('dispatch-other'))),
  {code: 'MoonBitHostFailure'});
  assert.throws(() => checked(moon.coordinatorAdmitDurableJson(
    `${persisted} `)), {code: 'MoonBitHostFailure'});
});

test('common Coordinator exposes the common release and not-seen owners unchanged',
  () => {
    const request = dispatch('dispatch-release');
    const requestCid = moon.coordinatorDispatchCid(request);
    const release = JSON.parse(pollReleaseJson(request));
    assert.deepEqual(Object.keys(release).sort(),
      ['dispatch_request_cid', 'request_json', 'version']);
    assert.equal(release.version, 'actql-remote-poll-release/0.1');
    assert.equal(release.dispatch_request_cid, requestCid);
    // The same request body as the query of that dispatch.
    assert.equal(release.request_json,
      JSON.parse(pollQueryJson(request)).request_json);

    const notSeen = (cidValue: string) => JSON.stringify({
      dispatch_request_cid: cidValue,
      version: 'actql-remote-dispatch-not-seen/0.1'});
    assert.equal(admitPollNotSeen(notSeen(requestCid), request), true);
    const other = moon.coordinatorDispatchCid(dispatch('dispatch-other'));
    for (const body of [notSeen(other),
      JSON.stringify({dispatch_request_cid: requestCid,
        version: 'actql-remote-poll-query/0.1'}),
      JSON.stringify({dispatch_request_cid: requestCid, extra: 1,
        version: 'actql-remote-dispatch-not-seen/0.1'}),
      'not json']) {
      assert.throws(() => admitPollNotSeen(body, request),
        {code: 'MoonBitHostFailure'});
    }

    const context = {coordinatorAuthority: 'coordinator-a', siteKey: 'site-a',
      siteGeneration: 1, authorizationCurrent: true, cancellationRequested: false};
    const fresh = coordinator.restoreDurable(coordinator.createJournal('coordinator-a'),
      coordinator.admitDurableJson(coordinator.admissionDurableJson(
        coordinator.prepareIntent(coordinator.createJournal('coordinator-a'), request))));
    assert.equal(coordinator.redeliveryEligible(fresh, request, '', context), false);
    assert.equal(coordinator.redeliveryEligible(fresh, request, notSeen(requestCid), context), true);
    assert.equal(coordinator.redeliveryEligible(fresh, request, notSeen(requestCid),
      {...context, authorizationCurrent: false}), false);
    assert.equal(coordinator.redeliveryEligible(fresh, request, notSeen(requestCid),
      {...context, cancellationRequested: true}), false);

    // The same bytes and decisions as the existing Site control.
    const site = remoteSiteFixtureControl.remoteSiteControl;
    const siteRequest = site.admitJson(coordinator.dispatchJson(request), requestCid);
    assert.equal(pollReleaseJson(request), site.pollReleaseJson(siteRequest));
    assert.equal(site.admitPollNotSeen(notSeen(requestCid), siteRequest), true);
    assert.throws(() => site.admitPollNotSeen(notSeen(other), siteRequest));
    assert.equal(admitPollNotSeen(site.pollNotSeenJson(siteRequest), request), true);
  });

test('common Coordinator issues the poll Output request for a retained Output Plan',
  () => {
    const runtime = remoteSiteFixtureControl;
    const fixture = durableOutputRecordFixture(coordinator, runtime);
    const {outputDurable, requestCid, control, siteRequest, siteIntent} =
      fixture;
    const body = durableOutputRequestJson(outputDurable);
    const plan = JSON.parse(durableOutputPollJson(outputDurable));
    const output = JSON.parse(body);
    assert.equal(output.version, 'actql-remote-poll-output/0.1');
    assert.equal(plan.version, 'actql-remote-poll-output-plan/0.1');
    // The same request and intent as the plan poll; only the version differs.
    assert.deepEqual(Object.keys(output).sort(), Object.keys(plan).sort());
    assert.equal(output.dispatch_request_cid, requestCid);
    for (const key of Object.keys(plan)) {
      if (key !== 'version') assert.deepEqual(output[key], plan[key], key);
    }
    // Deterministic bytes.
    assert.equal(durableOutputRequestJson(outputDurable), body);
    // The same bytes as the existing Site control issues for that
    // dispatch and intent, and an outbound Site admits them as the Output
    // operation, not as a plan.
    assert.equal(body, control.pollOutputJson(siteRequest, siteIntent));
    assert.ok(control.admitPollOutput(body));
    assert.throws(() => control.admitPollOutputPlan(body));
    assert.throws(() => control.admitPollOutput(durableOutputPollJson(
      outputDurable)));
    // A record that is not an admitted Output record is refused before
    // anything is issued.
    assert.throws(() => durableOutputRequestJson(fixture.durable));
  });

test('a replay preserves terminal evidence and cannot enable another dispatch', () => {
  const fixture = durableOutputRecordFixture(coordinator, remoteSiteFixtureControl);
  const replayRecord = coordinator.restoreDurable(
    coordinator.createJournal('coordinator-a'), fixture.durable);
  const replayResponse = coordinator.admitResponseJson(
    fixture.reply, fixture.request, true);
  const stateBeforeReplay = coordinator.recordStateCodes(replayRecord);
  const replay = coordinator.prepareResponseObservation(replayRecord, replayResponse);
  assert.equal(coordinator.transitionIsReplay(replay), true);
  assert.equal(moon.coordinatorTransitionExpectedRevision(replay), 1);
  const replayBody = coordinator.responseDurableJson(
    fixture.durable, replay, replayResponse);
  assert.equal(JSON.parse(replayBody).version,
    'actql-remote-coordinator-history-record/0.1');
  assert.equal(JSON.parse(replayBody).revision, 1);
  assert.equal(JSON.parse(JSON.parse(replayBody).observation_history_json).length, 1);
  coordinator.commitTransition(replay);
  assert.deepEqual(coordinator.recordStateCodes(replayRecord), stateBeforeReplay);
  assert.equal(coordinator.exactRetransmissionEligible(replayRecord, fixture.request), false);
  const context = {coordinatorAuthority: 'coordinator-a', siteKey: 'site-a',
    siteGeneration: 1, authorizationCurrent: true, cancellationRequested: false};
  // Query-before-send decisions come from the same common owner. Terminal
  // evidence is never downgraded to Accepted/unstarted delivery eligibility.
  assert.equal(coordinator.redeliveryEligible(replayRecord, fixture.request, '', context), false);
  assert.throws(() => coordinator.redeliveryEligible(replayRecord, fixture.request, '',
    {...context, siteGeneration: 2}), {code: 'MoonBitHostFailure'});
  const replayAgain = coordinator.prepareResponseObservation(replayRecord, replayResponse);
  assert.equal(coordinator.responseDurableJson(
    fixture.durable, replayAgain, replayResponse), replayBody);
  const delivery = coordinator.pollDispatchMaterialsJson(fixture.request, '{}', 16, '{}');
  assert.equal(coordinator.deliveryEnvelopeJson(fixture.request, delivery), delivery);
  assert.throws(() => coordinator.deliveryEnvelopeJson(dispatch('other'), delivery),
    {code: 'MoonBitHostFailure'});
  assert.throws(() => coordinator.deliveryEnvelopeJson(fixture.request, delivery + ' '),
    {code: 'MoonBitHostFailure'});
  assert.throws(() => issueOutputPlanPollJson(fixture.durable, cid('5'), cid('6'), cid('7'), cid('8'),
    'coordinator-a', 'transfer-output', 'direct', 'site-b', 2, 0n, 2_000_000_000_000n,
    cid('9'), cid('c'), cid('d'), 'https://transfer.example.invalid/output'),
  {code: 'MoonBitHostFailure'});
});
