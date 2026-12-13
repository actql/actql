import assert from 'node:assert/strict';
import test from 'node:test';
import {createEmbeddedHostRegistry} from './embedded-local-lifecycle.mjs';
import {createNodeInProcessClientHost} from './in-process-client.mjs';
import {installOwnedSubmissionRequests} from './client-submission.mjs';
import {sourcePreparationPort} from '../../packages/sdk/internal/private-source-preparation.mjs';
import {submissionEpoch, originalSubmission} from '../../packages/sdk/submission-fixture.mjs';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {connectEmbeddedLocal} from './embedded-local.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'volatile', scopeRef: 'source-lineage', capabilities: ['aql-document'], submissionEpoch,
  limits: {maxReadWireBytes: 65536, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 65536, maxRows: 256, maxBatchRows: 3, maxBatchRetainedValueBytes: 4096}};

// Actual SDK, registry, ingress and submission transformations; explicit
// Source ports stop at the retained preparation boundary before dispatch or physical I/O.
async function fixture(t, inspect, deferredIngress = false) {
  const registry = createEmbeddedHostRegistry((left, right) => left === right);
  const host = {}, installation = {}, receipt = {}, prepared = {};
  let packet, preparations = 0, finishes = 0, preparedReturns = 0;
  const original = value => registry.originalSourceRequest(host, installation, host, value);
  const bindOwnedRequest = (parent, derived) =>
    registry.bindSourceRequest(host, installation, host, parent, derived);
  const interrupted = Object.freeze(new Error('OriginalJournalNotEntered'));
  const owned = installOwnedSubmissionRequests({
    bindOwnedRequest,
    async prepareSubmit(request) {
      preparations++;
      assert.notEqual(request, packet);
      assert.equal(original(request), packet);
      await Promise.resolve();
      assert.equal(original(request), packet);
      await inspect?.({registry, host, installation, request, packet, original});
      return prepared;
    },
  });
  async function submitIntent(value) {
    const snapshot = owned.captureSnapshot(value);
    const originalPrepared = await owned.prepareOwned(snapshot, 'original-request');
    assert.equal(original(originalPrepared), packet);
    assert.strictEqual(originalPrepared, prepared);
    preparedReturns++;
    throw interrupted;
  }
  const ports = {authenticate: () => 'original-actor',
    authorizeConnection: () => true, negotiate: () => profile,
    maxRowBytes: 65536, bindOwnedRequest};
  const installed = {...ports, submitIntent};
  const ingress = deferredIngress ? createNodeInProcessClientHost(ports, async (_operation, execute) => {
    await Promise.resolve();
    return execute(installed);
  }) : createNodeInProcessClientHost(installed);
  const receiver = {
    captureSourceSnapshot(_receipt, value, snapshot) {return snapshot(value);},
    assertSourceSnapshotCurrent() {},
    publishSourceSnapshot() {},
    beforeSourceSnapshot: () => receipt, bindSourceSnapshot() {},
    bindSourceRequest(value, _body, request) {assert.equal(value, receipt); packet = request;},
    intentCid: () => cid('d'), finishSourceProducer(value) {
      assert.equal(value, receipt); finishes++;
    }};
  Object.assign(host, {port: {...ingress, [sourcePreparationPort]: receiver},
    dispatchOwner: {drain() {}}, retireTerminalEffects() {}, journal: {close() {}}, store: {close() {}}});
  registry.registerPreparation(host, installation, host);
  const client = await registry.connect('/source-lineage', 'original', async () => host,
    {mode: 'local', owner: 'local'}, host);
  t.after(() => client.close());
  return {client, prepared, original, packet: () => packet,
    counts: () => ({preparations, finishes, preparedReturns})};
}

test('the original SDK packet survives Host copies and the awaited actual preparation return by nominal lineage', async t => {
  const f = await fixture(t);
  await assert.rejects(f.client.startSource('SELECT 1 AS n', {
    format: 'sql', submissionRef: originalSubmission('same-original-lineage')}));
  assert.deepEqual(f.counts(), {preparations: 1, finishes: 1, preparedReturns: 1});
  // The live ingress flight, not a matching body/CID, owns these aliases.
  assert.throws(() => f.original(f.prepared), {code: 'InstalledHostPreparationChanged'});
  assert.throws(() => f.original(f.packet()), {code: 'InstalledHostPreparationChanged'});
});

test('deferred same-Host ingress retains the actual SDK Source receipt through installation', async t => {
  const f = await fixture(t, undefined, true);
  await assert.rejects(f.client.startSource('SELECT 1 AS n', {
    format:'sql',submissionRef:originalSubmission('deferred-same-original-lineage')}));
  assert.deepEqual(f.counts(),{preparations:1,finishes:1,preparedReturns:1});
  assert.throws(()=>f.original(f.prepared),{code:'InstalledHostPreparationChanged'});
  assert.throws(()=>f.original(f.packet()),{code:'InstalledHostPreparationChanged'});
});

test('copied, foreign and over-limit aliases cannot manufacture another original or dispatch', async t => {
  const f = await fixture(t, ({registry, host, installation, request, packet, original}) => {
    assert.throws(() => original({...request}), {code: 'InstalledHostPreparationChanged'});
    assert.throws(() => registry.bindSourceRequest(host, installation, {}, request, {}),
      {code: 'InstalledHostPreparationChanged'});
    assert.throws(() => registry.bindSourceRequest(host, installation, host, {...packet}, {}),
      {code: 'InstalledHostPreparationChanged'});
    assert.throws(() => ({...registry, originalSourceRequest: () => packet})
      .bindSourceRequest(host, installation, host, {...packet}, {}),
    {code: 'InstalledHostPreparationChanged'});
    let accepted = 0;
    for (let index = 0; index < 16; index++) {
      const alias = {};
      try {registry.bindSourceRequest(host, installation, host, request, alias); accepted++;}
      catch (error) {assert.equal(error.code, 'SourceManagedPreparationUnavailable'); break;}
      assert.equal(original(alias), packet);
    }
    assert.ok(accepted > 0 && accepted < 16, 'Existing actual clones occupy their original bounded slots');
    assert.equal(original(request), packet, 'Refusal retains the same original pending request');
  });
  await assert.rejects(f.client.startSource('SELECT 1 AS n', {
    format: 'sql', submissionRef: originalSubmission('bounded-original-lineage')}));
  assert.deepEqual(f.counts(), {preparations: 1, finishes: 1, preparedReturns: 0});
});


test('installed Local lookup observes an unsubmitted reference without preparing or dispatching a Run', async t => {
  const root = await mkdtemp(join(tmpdir(), 'source-lookup-lineage-'));
  const directory = join(root, 'host');
  let client, starts = 0;
  t.after(async () => {
    await client?.close();
    await rm(root, {recursive: true, force: true});
  });
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, beforeDispatch() {starts++;}}});
  client = await open();
  const submissionRef = client.newSubmission({nonce: 'lookup-only'});
  const outcome = await client.lookupSubmission(submissionRef);
  assert.equal(outcome.kind, 'unresolvable');
  await client.close();
  client = await open();
  assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
  assert.equal(starts, 0);
});
