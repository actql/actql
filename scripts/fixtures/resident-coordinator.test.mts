import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdirSync} from 'node:fs';
import {mkdtemp, rm, rmdir} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {remoteSiteFixtureControl} from '../../adapters/site-node/fixtures/remote-site-control.fixture.mjs';
import {residentHost as coordinator} from './resident-host.mjs';
import {durableOutputRecordFixture} from './remote-output-record-fixture.mjs';
import {residentCoordinator} from './resident-coordinator.mjs';

const scratch = process.env.ACTQL_TEST_SCRATCH_ROOT ?? join(import.meta.dirname, '../../_build');
const binding = {siteKey: 'site-a', siteGeneration: 1};
const fixture = () => durableOutputRecordFixture(coordinator, remoteSiteFixtureControl);

test('common receiver can save the same CID after an interrupted rename', async t => {
  const directory = await mkdtemp(join(scratch, 'coordinator-write-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const {request, requestCid} = fixture();
  const destination = join(directory, requestCid.slice(7));
  const interrupted = residentCoordinator({...coordinator, admissionDurableJson(admission) {
    const wire = coordinator.admissionDurableJson(admission);
    // Block the rename after the receiver has checked for the original.
    mkdirSync(destination);
    return wire;
  }}, directory, 'coordinator-a');
  assert.throws(() => interrupted.accept(request), {syscall: 'rename'});
  await rmdir(destination);

  const retried = residentCoordinator(coordinator, directory, 'coordinator-a');
  retried.accept(request);
  assert.equal(coordinator.dispatchCid(retried.dispatch(requestCid).request), requestCid);
});

test('common receiver restores the exact dispatch and retains the latest admitted observation', async t => {
  const directory = await mkdtemp(join(scratch, 'coordinator-observation-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const {request, requestCid, reply} = fixture();
  const original = residentCoordinator(coordinator, directory, 'coordinator-a');
  const poll = coordinator.pollDispatchJson(request, '{}', 65_536);
  original.accept(request, poll);
  assert.equal(original.delivery(requestCid), poll);
  assert.throws(() => original.observe({body: reply, binding: {...binding, siteGeneration: 2}}));
  const admitted = original.dispatchWire(requestCid);
  original.observe({body: reply, binding});
  const settled = original.dispatchWire(requestCid);
  assert.notEqual(settled, admitted);
  const restored = residentCoordinator(coordinator, directory, 'coordinator-a');
  assert.equal(restored.delivery(requestCid), poll);
  restored.observe({body: reply, binding});
  assert.equal(restored.dispatchWire(requestCid), settled);
  assert.throws(() => restored.observe({body: reply.replace(requestCid, 'sha256:' + 'a'.repeat(64)), binding}));
  assert.equal(restored.dispatchWire(requestCid), settled);
});

test('common receiver saves committed Output before ACK and restores the same receipt without a new revision', async t => {
  const directory = await mkdtemp(join(scratch, 'coordinator-output-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const value = fixture();
  const receiver = residentCoordinator(coordinator, directory, 'coordinator-a');
  receiver.accept(value.request);
  receiver.observe({body: value.reply, binding});
  const expected = receiver.acceptOutput(value.requestCid, value.pollBody, value.planBody, value.resultDefinitionCid);

  const transfer = value.transferControl;
  let record = transfer.open(value.transferRequest);
  for (const transition of [
    () => transfer.prepareStart(record),
    () => transfer.prepareSourceSettled(record, true, false),
    () => transfer.prepareDestinationCommit(record),
  ]) record = transfer.commitTransition(transition(), true);
  const body = coordinator.prepareOutputResultJson(value.outputDurable,
    transfer.replyJson(record), 'sha256:' + 'f'.repeat(64));
  const initial = receiver.outputWire(value.requestCid, expected);
  assert.throws(() => receiver.observe({body, binding}, {...expected, intentCid: value.requestCid}));
  assert.equal(receiver.outputWire(value.requestCid, expected), initial);

  const outputJournal = coordinator.createJournal('coordinator-a');
  coordinator.restoreDurable(outputJournal, value.durable);
  let outputRecord = coordinator.restoreDurableOutput(outputJournal, value.outputDurable);
  assert.throws(() => coordinator.outputReportAckJson(outputRecord, body),
    {code: 'MoonBitHostFailure'});
  const refusal = JSON.parse(coordinator.outputReportRefusalJson(outputRecord,
    body, 'authorization_denied'));
  assert.equal(refusal.outcome, 'refused');
  assert.equal(refusal.reason, 'authorization_denied');
  assert.equal(refusal.report_cid, 'sha256:' + createHash('sha256').update(body).digest('hex'));
  assert.throws(() => coordinator.outputReportRefusalJson(outputRecord, body,
    'private_diagnostic'), {code: 'MoonBitHostFailure'});
  assert.throws(() => coordinator.outputReportRefusalJson(outputRecord,
    body.replace(value.requestCid, 'sha256:' + '0'.repeat(64)),
    'report_conflict'), {code: 'MoonBitHostFailure'});
  const success = coordinator.prepareOutputSuccessJson(outputRecord, body);
  const savedOutput = coordinator.outputTransitionDurableJson(value.outputDurable, success);
  outputRecord = coordinator.commitOutputTransition(success);

  const receipt = receiver.observe({body, binding}, expected);
  assert.ok('outputAckWire' in receipt && receipt.outputAckWire);
  assert.equal(receipt.outputAckWire, JSON.stringify({
    dispatch_request_cid: value.requestCid, intent_cid: expected.intentCid, outcome: 'accepted',
    reason: '', report_cid: 'sha256:' + createHash('sha256').update(body).digest('hex'),
    version: 'actql-remote-output-report-reply/0.1',
  }));
  const committed = receiver.outputWire(value.requestCid, expected);
  assert.notEqual(committed, initial);
  assert.equal(committed, savedOutput);
  const status = coordinator.outputRecordStatus(outputRecord);
  assert.equal(coordinator.outputReportAckJson(outputRecord, body), receipt.outputAckWire);
  assert.throws(() => coordinator.outputReportAckJson(outputRecord,
    body.replace(value.requestCid, 'sha256:' + '0'.repeat(64))), {code: 'MoonBitHostFailure'});
  assert.deepEqual(coordinator.outputRecordStatus(outputRecord), status);
  const reopened = coordinator.createJournal('coordinator-a');
  coordinator.restoreDurable(reopened, value.durable);
  const recovered = coordinator.restoreDurableOutput(reopened,
    coordinator.admitDurableOutputJson(committed, value.durable, value.resultDefinitionCid,
      {maxChunks: 4, maxManifestBytes: 4096, maxReferencedBytes: 12n}));
  assert.deepEqual(coordinator.outputRecordStatus(recovered), status);
  assert.equal(coordinator.outputReportAckJson(recovered, body), receipt.outputAckWire);
  const restored = residentCoordinator(coordinator, directory, 'coordinator-a');
  assert.deepEqual(restored.observe({body, binding}, expected), receipt);
  assert.equal(restored.outputWire(value.requestCid, expected), committed);
});

test('common redelivery checks current authority, Site generation and cancellation after Accepted', async t => {
  const directory = await mkdtemp(join(scratch, 'coordinator-redelivery-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const {request, requestCid, acceptedReply} = fixture();
  const original = residentCoordinator(coordinator, directory, 'coordinator-a');
  original.accept(request, coordinator.pollDispatchJson(request, '{}', 65_536));
  original.observe({body: acceptedReply, binding});
  const restored = residentCoordinator(coordinator, directory, 'coordinator-a').dispatch(requestCid);
  const current = {coordinatorAuthority: 'coordinator-a', siteKey: 'site-a', siteGeneration: 1,
    authorizationCurrent: true, cancellationRequested: false};
  assert.equal(coordinator.redeliveryEligible(restored.record, restored.request, '', current), true);
  for (const changed of [{siteGeneration: 2}, {coordinatorAuthority: 'foreign-coordinator'}]) {
    assert.throws(() => coordinator.redeliveryEligible(restored.record, restored.request, '', {...current, ...changed}),
      {code: 'MoonBitHostFailure'});
  }
  for (const changed of [{authorizationCurrent: false}, {cancellationRequested: true}]) {
    assert.equal(coordinator.redeliveryEligible(restored.record, restored.request, '', {...current, ...changed}), false);
  }
});
