import assert from 'node:assert/strict';
import test from 'node:test';
import * as runStateAccess from '../host-common/run-state-access.mjs';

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
