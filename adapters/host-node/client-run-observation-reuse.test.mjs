import assert from 'node:assert/strict';
import test from 'node:test';
import * as runStateAccess from '../host-common/run-state-access.mjs';
import {prepareOriginalEffectReadCurrent} from './installed-model-originals.mjs';

function sourceResumeFixture({probe = () => ({cancellationRequested:false}), leaseFailure, admitFailure} = {}) {
  const ref = {}, moon = {}, control = {}, retained = {}, claimed = {claim:{}},
    view = {checkpointCid:'original-checkpoint'}, admission = {};
  const counts = {observers:0,probes:0,admissions:0};
  const journal = {
    observeRunCancellation(actual,requestControl,publicationControl,original) {
      assert.strictEqual(actual,ref);assert.strictEqual(requestControl,moon);
      assert.strictEqual(publicationControl,control);assert.strictEqual(original,retained);
      counts.observers++;
      return () => {counts.probes++;return probe();};
    },
    lookupRunDefinition() {assert.fail('A cancellation probe must not reconstruct the admitted Run');},
  };
  const checkpoints = {journal:{admitResume(claim,options) {
    assert.strictEqual(claim,claimed.claim);assert.deepEqual(options,{checkpointCid:view.checkpointCid});
    counts.admissions++;if(admitFailure)throw admitFailure;return admission;
  }}};
  const assertCurrent = prepareOriginalEffectReadCurrent(
    () => journal.observeRunCancellation(ref, moon, control, retained),
    () => leaseFailure,
    () => checkpoints.journal.admitResume(claimed.claim, {checkpointCid:view.checkpointCid}),
  );
  return {assertCurrent, counts, admission, failLease(error) {leaseFailure = error;}};
}

test('Source resume probes reuse one same-original cancellation observer per flight',()=>{
  let cancelled = false;
  const f = sourceResumeFixture({probe:()=>({cancellationRequested:cancelled})});
  for(let index=0;index<50;index++)assert.strictEqual(f.assertCurrent(),f.admission);
  assert.deepEqual(f.counts,{observers:1,probes:50,admissions:50});
  cancelled = true;
  assert.throws(()=>f.assertCurrent(),{code:'ClientRunCancellationRequested'});
  assert.deepEqual(f.counts,{observers:1,probes:51,admissions:50});
  const next = sourceResumeFixture();next.assertCurrent();
  assert.deepEqual(next.counts,{observers:1,probes:1,admissions:1});
});

test('Source resume cancellation probes preserve lease priority, read failures and current admission refusal',()=>{
  const leaseFailure = new Error('OriginalLeaseFailure');
  const lease = sourceResumeFixture({leaseFailure});
  assert.throws(()=>lease.assertCurrent(),error=>error===leaseFailure);
  assert.deepEqual(lease.counts,{observers:1,probes:0,admissions:0});
  const renewed = sourceResumeFixture();
  assert.strictEqual(renewed.assertCurrent(), renewed.admission);
  renewed.failLease(leaseFailure);
  assert.throws(renewed.assertCurrent, error => error === leaseFailure);
  assert.deepEqual(renewed.counts, {observers:1,probes:1,admissions:1});
  for(const failure of [new Error('OriginalJournalReadFailure'),undefined]) {
    const f = sourceResumeFixture({probe:()=>{throw failure;}});
    let thrown = false;
    try {f.assertCurrent();}catch(error){thrown=true;assert.strictEqual(error,failure);}
    assert.equal(thrown,true);assert.deepEqual(f.counts,{observers:1,probes:1,admissions:0});
  }
  const refusal = Object.assign(new Error('ResumeClaimStale'),{code:'ResumeClaimStale'});
  const current = sourceResumeFixture({admitFailure:refusal});
  assert.throws(()=>current.assertCurrent(),error=>error===refusal);
  assert.deepEqual(current.counts,{observers:1,probes:1,admissions:1});
});

function selectedPublicationFixture({legacy = false, missing = false, failRead = false,
  denyAt, malformed = false, invalidPort = false} = {}) {
  const cid = digit => 'sha256:' + digit.repeat(64);
  const ref = Object.freeze({namespaceId: 'namespace', authorityScopeCid: cid('a'), runDefinitionCid: cid('b')});
  const entry = Object.freeze({public_index_entry_cid: cid('c'), publication_attempt_cid: cid('d'),
    result_manifest_cid: cid('e'), run_definition_cid: ref.runDefinitionCid});
  const index = Object.freeze({original: 'selected-index'});
  const counts = {probe: 0, indexRead: 0, selected: 0, request: 0, response: 0};
  const store = {
    async confirmCommittedIndex() { counts.probe++; return missing ? undefined : entry; },
    async readPublicationContract(_cid, name) { if (name === 'public_index_entry') { counts.indexRead++; return index; } return {}; },
    async latestRecordContract() { return {}; },
    async observeTrustedClock() { assert.fail('Empty inventory has no retention clock'); },
    async withCommittedResult() { assert.fail('Empty inventory has no Result'); },
    async readCommittedResultRetentionExtension() { assert.fail('Empty inventory has no Result'); },
    ...legacy ? {} : {async readCommittedPublication(key) {
      assert.strictEqual(this, store); assert.deepEqual(key, ref); counts.selected++;
      if (failRead) throw Object.assign(new Error('selected original failed'), {code: 'EIO'});
      return missing ? undefined : malformed === 'null' ? {entry, index: null}
        : malformed ? {entry} : Object.freeze({entry, index});
    }},
  };
  if (invalidPort) store.readCommittedPublication = null;
  const control = {manifestResultNames: () => [], resultReadDefinitionCid() {},
    resultReadRetentionPolicyCid() {}, resultReadAvailability() {}, resultReadExtendedAvailability() {},
    resultRetentionClockContractCid() {}, runDefinitionRunId: () => 'original-run',
    projectCommittedPublicationState(_record, original) { assert.strictEqual(original, index); return 'succeeded'; },
    issueSucceededRunState: () => JSON.stringify({run_id: 'original-run', status: 'succeeded'}),
  };
  const service = runStateAccess.installRunStateService({store, control,
    authority: runStateAccess.installRunStateAuthority({authorizeRunState({stage}) {
      counts[stage]++; return denyAt !== stage;
    }, resultPolicyAvailable: () => true}),
    now: () => '2026-10-22T00:00:00.000Z', limits: {maxWireBytes: 4096, maxNodes: 100, maxDepth: 10}});
  return {counts, service, ref, run: () => runStateAccess.observeAuthorizedRunState(service,
    {indexKey: ref, principalId: 'actor', purpose: 'inspect'})};
}

test('selected publication observation acquires its Index once', async () => {
  const f = selectedPublicationFixture();
  assert.equal((await f.run()).status, 'succeeded');
  assert.deepEqual(f.counts, {probe: 0, indexRead: 0, selected: 1, request: 1, response: 1});
  await f.run();
  assert.equal(f.counts.selected, 2, 'A distinct public operation acquires a fresh selected original');
});

test('selected publication observation preserves legacy Store reads and authorized absence', async () => {
  const legacy = selectedPublicationFixture({legacy: true});
  assert.equal((await legacy.run()).status, 'succeeded');
  assert.equal(legacy.counts.probe, 1); assert.equal(legacy.counts.indexRead, 1);
  const missing = selectedPublicationFixture({missing: true});
  assert.equal(await missing.run(), undefined);
  assert.equal(missing.counts.selected, 1); assert.equal(missing.counts.response, 0);
  await assert.rejects(runStateAccess.inspectAuthorizedRunState(missing.service,
    {indexKey: missing.ref, principalId: 'actor', purpose: 'inspect'}), {code: 'RunStateAccessDenied'});
});

test('selected publication observation never treats denial failure or malformed original as absence', async () => {
  for (const options of [{denyAt: 'request'}, {denyAt: 'response'}, {failRead: true}, {malformed: true}, {malformed: 'null'}]) {
    const f = selectedPublicationFixture(options);
    await assert.rejects(f.run);
    assert.equal(f.counts.probe, 0, 'No fallback physical read after a selected failure');
    assert.equal(f.counts.indexRead, 0, 'An invalid supplied original is not the omitted-port case');
    if (options.denyAt === 'request') assert.equal(f.counts.selected, 0);
  }
  assert.throws(() => selectedPublicationFixture({invalidPort: true}), {code: 'InvalidRunStateService'});
});
