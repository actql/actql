import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {receiver as moon, call} from '../../scripts/fixtures/resident-host.mjs';

const admitDurablePayloadJson = call(moon.coordinatorPayloadAdmitDurableJson);
const admitPayloadRequestJson = call(moon.coordinatorPayloadAdmitRequestJson);
const commitPayloadTransition = call(moon.coordinatorPayloadCommitTransition);
const durablePayloadRequestCid = moon.coordinatorPayloadDurableRequestCid;
const durablePayloadRevision = moon.coordinatorPayloadDurableRevision;
const durablePayloadState = moon.coordinatorPayloadDurableState;
const payloadRecordDigest = moon.coordinatorPayloadRecordDigest;
const payloadRecordDurableJson = call(moon.coordinatorPayloadRecordDurableJson);
const payloadRecordOpaqueGeneration = moon.coordinatorPayloadRecordOpaqueGeneration;
const payloadRecordOpaqueOwnership = moon.coordinatorPayloadRecordOpaqueOwnership;
const payloadRecordActualBytes = moon.coordinatorPayloadRecordActualBytes;
const payloadRequestCid = moon.coordinatorPayloadRequestCid;
const payloadRequestMaxBytes = moon.coordinatorPayloadRequestMaxBytes;
const payloadRequestFromDurable = moon.coordinatorPayloadRequestFromDurable;
const payloadRequestFacts = moon.coordinatorPayloadRequestFacts;
const payloadTransitionDurableJson = call(moon.coordinatorPayloadTransitionDurableJson);
const payloadTransitionExpectedRevision = moon.coordinatorPayloadTransitionExpectedRevision;
const preparePayloadOpaqueOwned = call(moon.coordinatorPayloadPrepareOpaqueOwned);
const preparePayloadOpaqueReclaiming = call(moon.coordinatorPayloadPrepareOpaqueReclaiming);
const preparePayloadOpaqueSealed = call(moon.coordinatorPayloadPrepareOpaqueSealed);
const preparePayloadReclaimed = call(moon.coordinatorPayloadPrepareReclaimed);
const preparePayloadRecord = moon.coordinatorPayloadPrepareRecord;
const preparePayloadReserved = call(moon.coordinatorPayloadPrepareReserved);
const preparePayloadWriting = call(moon.coordinatorPayloadPrepareWriting);
const restoreDurablePayload = call(moon.coordinatorPayloadRestoreDurable);

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const requestBody = JSON.stringify({
  durable_codec_cid: cid('1'), logical_relation_cid: cid('2'),
  material_generation_cid: cid('3'), max_bytes: '32',
  ordering_evidence_cid: cid('4'), publication_attempt_cid: cid('5'),
  result_definition_cid: cid('6'), result_schema_cid: cid('7'),
  row_count: '2', store_authority_cid: cid('8'),
  version: 'actql-publication-payload-request/0.1',
});
const requestCid = `sha256:${createHash('sha256').update(requestBody)
  .digest('hex')}`;

test('opaque Store custody uses one durable MoonBit payload owner', () => {
  assert.throws(() => admitPayloadRequestJson(requestBody, cid('f')),
    {code: 'MoonBitHostFailure'});
  const request = admitPayloadRequestJson(requestBody, requestCid);
  assert.equal(payloadRequestCid(request), requestCid);
  assert.equal(payloadRequestMaxBytes(request), 32n);
  let record = preparePayloadRecord(request);
  let persisted = payloadRecordDurableJson(record);
  const advance = (transition: Parameters<typeof commitPayloadTransition>[0]) => {
    const current = admitDurablePayloadJson(persisted);
    assert.equal(payloadTransitionExpectedRevision(transition),
      durablePayloadRevision(current));
    const next = payloadTransitionDurableJson(transition);
    const admitted = admitDurablePayloadJson(next);
    assert.equal(durablePayloadRevision(admitted),
      durablePayloadRevision(current) + 1);
    assert.equal(durablePayloadRequestCid(admitted), requestCid);
    persisted = next;
    record = commitPayloadTransition(transition);
    assert.equal(payloadRecordDurableJson(record), persisted);
  };
  advance(preparePayloadReserved(record));
  advance(preparePayloadWriting(record));
  assert.throws(() => preparePayloadOpaqueSealed(record, cid('9'), 12n,
    cid('a')), {code: 'MoonBitHostFailure'});
  advance(preparePayloadOpaqueOwned(record, cid('9')));
  assert.equal(payloadRecordOpaqueOwnership(record), cid('9'));
  assert.equal(durablePayloadState(admitDurablePayloadJson(persisted)),
    'writing');
  assert.throws(() => preparePayloadOpaqueSealed(record, cid('b'), 12n,
    cid('a')), {code: 'MoonBitHostFailure'});
  assert.throws(() => preparePayloadOpaqueSealed(record, cid('9'), 33n,
    cid('a')), {code: 'MoonBitHostFailure'});
  advance(preparePayloadOpaqueSealed(record, cid('9'), 12n, cid('a')));
  assert.equal(durablePayloadState(admitDurablePayloadJson(persisted)),
    'sealed');
  assert.equal(JSON.parse(persisted).version,
    'actql-publication-payload-record/0.3');
  const reopened = restoreDurablePayload(admitDurablePayloadJson(persisted));
  assert.equal(payloadRecordOpaqueGeneration(reopened), cid('9'));
  assert.equal(payloadRecordDigest(reopened), cid('a'));
  assert.equal(payloadRecordActualBytes(reopened), 12n);
  assert.throws(() => admitDurablePayloadJson(persisted.replace(
    `"custody_generation_cid":"${cid('9')}"`,
    `"custody_generation_cid":"${cid('b')}"`)),
  {code: 'MoonBitHostFailure'});
  assert.throws(() => preparePayloadOpaqueReclaiming(reopened, cid('b')),
    {code: 'MoonBitHostFailure'});
  record = reopened;
  advance(preparePayloadOpaqueReclaiming(record, cid('9')));
  advance(preparePayloadReclaimed(record));
  assert.equal(durablePayloadState(admitDurablePayloadJson(persisted)),
    'reclaimed');
});


test('durable payload request projects its complete original tuple without changing pending state', () => {
  const original = admitPayloadRequestJson(requestBody, requestCid);
  const wire = payloadRecordDurableJson(preparePayloadRecord(original));
  const durable = admitDurablePayloadJson(wire);
  const restored = payloadRequestFromDurable(durable);
  assert.equal(payloadRequestCid(restored), requestCid);
  assert.deepEqual(payloadRequestFacts(restored), [
    cid('8'), cid('5'), cid('3'), cid('6'), cid('2'), cid('7'), cid('4'), cid('1'), '32', '2',
  ]);
  assert.equal(durablePayloadState(durable), 'intent');
  assert.equal(payloadRecordDurableJson(restoreDurablePayload(durable)), wire);
});

test('sealed payload request retains its original tuple and rejects changed saved request bytes', () => {
  let record = preparePayloadRecord(admitPayloadRequestJson(requestBody, requestCid));
  const advance = (transition: Parameters<typeof commitPayloadTransition>[0]) => {record = commitPayloadTransition(transition);};
  // Pure state-owner fixture; no physical Store acknowledgement is inferred.
  advance(preparePayloadReserved(record));
  advance(preparePayloadWriting(record));
  advance(preparePayloadOpaqueOwned(record, cid('9')));
  advance(preparePayloadOpaqueSealed(record, cid('9'), 12n, cid('a')));
  const wire = payloadRecordDurableJson(record), durable = admitDurablePayloadJson(wire);
  const request = payloadRequestFromDurable(durable);
  assert.deepEqual(payloadRequestFacts(request), payloadRequestFacts(admitPayloadRequestJson(requestBody, requestCid)));
  assert.equal(durablePayloadState(durable), 'sealed');
  assert.equal(payloadRecordActualBytes(restoreDurablePayload(durable)), 12n);
  const changed = JSON.parse(wire);
  changed.request_json = changed.request_json.replace(cid('3'), cid('b'));
  assert.throws(() => admitDurablePayloadJson(JSON.stringify(changed)), {code:'MoonBitHostFailure'});
});
