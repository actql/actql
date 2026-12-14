import assert from 'node:assert/strict';
import { writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { readFile, realpath, stat, unlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import { createHostObservationConnection } from '../host-common/observation.mjs';
import { openStoreOwnerLease } from '../store-local/publication-store-ownership.mjs';
import { assertStoreOwnerAvailable, assertStoreOwnerHeld, observeStoreOwnerAcquisitions }
  from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import { localSqliteCombinedFormat } from '../store-local/local-sqlite-format.generated.mjs';
import { scaffoldProject } from '../../packages/native-cli/lib/project-scaffold.mjs';
import { createOwnedScratch } from '../../scripts/owned-scratch.mjs';
import { connectEmbeddedLocal } from './embedded-local.mjs';

const program = await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
const expectedRows = [{ id: 1 }, { id: 2 }];
const foreignRun = { namespaceId: 'foreign', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
  runDefinitionCid: 'sha256:' + 'b'.repeat(64) };

const terminalCommitFixture = fileURLToPath(new URL('./fixtures/local-result-terminal-commit.fixture.mjs', import.meta.url));

function deliveryAcrossProcess(input) {
  return JSON.parse(execFileSync(process.execPath, [terminalCommitFixture, JSON.stringify(input)],
    {encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe']}));
}

function scratch(label) {
  return createOwnedScratch({ parent: tmpdir(), prefix: 'actql-local-entry-', label });
}

function connect(directory, profile, observation) {
  return connectEmbeddedLocal({ mode: 'local', owner: 'local',
    installation: { directory, observation }, profile });
}

function start(client) {
  return client.startSource(program, { format: 'json' });
}

function observeStores(t, state) {
  const { stateDirectory, journalDatabaseFile } = localSqliteCombinedFormat.storeLocation;
  const original = join(state, stateDirectory, journalDatabaseFile);
  const originalOpen = DatabaseSync.prototype.open;
  const databases = [];
  t.mock.method(DatabaseSync.prototype, 'open', function () {
    Reflect.apply(originalOpen, this, []);
    const location = this.location();
    if (location !== null && resolve(location) === original) databases.push(this);
  });
  return databases;
}

test('installed Local Result applies the negotiated wire bound and retires narrowed reads', async () => {
  const directory = await scratch('installed Result limits');
  const client = await connect(directory.path);
  try {
    const run = await start(client);
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const negotiatedWireLimit = 2 ** 31 - 2;
    assert.throws(() => result.rows({ maxWireBytes: negotiatedWireLimit + 1 }), { code: 'InvalidReadLimit' });
    assert.deepEqual(await Array.fromAsync(result.rows({ maxWireBytes: negotiatedWireLimit })), expectedRows);

    // Typed Local frames count the JSON row bytes, without the JSONL newline.
    const wireBytes = Buffer.byteLength('{"id":1}{"id":2}');
    assert.deepEqual(await Array.fromAsync(result.rows({ maxWireBytes: wireBytes })), expectedRows);
    const narrowed = result.rows({ maxWireBytes: wireBytes - 1 });
    const received = [];
    await assert.rejects(async () => {
      for await (const row of narrowed) received.push(row);
    }, { code: 'ResultWireLimit' });
    assert.deepEqual(received, [expectedRows[0]]);
    const attempt = await result.deliveryAttempt(narrowed.attemptId);
    assert.equal(attempt.kind, 'found');
    assert.equal(attempt.record.state, 'cancelled');
    assert.deepEqual(attempt.record.cleanup_owner_cids, []);
    assert.equal(attempt.hostReleaseReceipt, null);
    await assert.rejects(result.all({ maxRows: 1 }), { code: 'ResultRetainedLimit' });
    await assert.rejects(Array.fromAsync(result.rows({ maxRowWireBytes: wireBytes / 2 - 1 })),
      { code: 'ResultRowWireLimit' });
    assert.deepEqual(await result.all(), expectedRows);
  } finally { await client.close(); }
  directory.passed();
});

for (const {phase, failRead, title} of [
  {phase: 'before', failRead: false, title: 'retains one receipt after a lost before-COMMIT reply'},
  {phase: 'after', failRead: false, title: 'retains one receipt after a lost after-COMMIT reply'},
  {phase: 'before', failRead: true, title: 'records a refused read after a lost before-COMMIT reply'},
]) {
  test(`installed Local Result ${title}`, async () => {
    const directory = await scratch('Result terminal COMMIT reply loss');
    const root = await realpath(directory.path);
    const original = deliveryAcrossProcess({directory: root, phase, failRead});
    assert.equal(original.lost, 1);
    assert.equal(original.terminalCommits, 1);
    assert.equal(original.terminalCommitAttempts, phase === 'before' ? 2 : 1);
    assert.equal(original.payloadReads, 1);
    assert.equal(original.sinkCalls.finishes, failRead ? 0 : 1);
    if (failRead) assert.equal(original.sinkCalls.writes, 0);
    else assert.ok(original.sinkCalls.writes > 0);
    assert.deepEqual(original.sinkCalls, original.sinkCallsAtLoss);
    assert.deepEqual(original.rows, failRead ? [] : expectedRows);
    assert.equal(original.observed.kind, 'found');
    assert.equal(original.observed.record.state, failRead ? 'failed' : 'succeeded');
    assert.equal(original.delivery.revision, 1);
    assert.equal(original.delivery.receipts, failRead ? 0 : 1);
    assert.equal(original.delivery.grants.use_count, 1);
    assert.deepEqual(original.delivery.grants.delivery_attempt_cids, [original.observed.attempt.delivery_attempt_cid]);
    if (failRead) {
      assert.equal(original.observed.hostReleaseReceipt, null);
      assert.equal(original.delivery.receipt, undefined);
      assert.equal(Object.hasOwn(original.delivery.record, 'result_delivery_receipt_cid'), false);
    } else {
      assert.deepEqual(original.delivery.receipt, original.observed.hostReleaseReceipt);
      assert.equal(original.delivery.record.result_delivery_receipt_cid,
        original.delivery.receipt.result_delivery_receipt_cid);
    }

    const restarted = deliveryAcrossProcess({directory: root, phase: 'restart', failRead,
      ref: original.ref, attemptId: original.attemptId});
    assert.deepEqual(restarted.ref, original.ref);
    assert.equal(restarted.status, 'succeeded');
    assert.equal(restarted.attemptId, original.attemptId);
    assert.deepEqual(restarted.observed, original.observed);
    assert.deepEqual(restarted.delivery, original.delivery);
    assert.deepEqual(restarted.rows, []);
    assert.equal(restarted.payloadReads, 0);
    assert.equal(restarted.terminalCommits, 0);
    assert.equal(restarted.terminalCommitAttempts, 0);
    assert.deepEqual(restarted.sinkCalls, {writes: 0, finishes: 0});
    directory.passed();
  });
}

test('installed Local Result refuses a new read after the Account changes during delivery', async () => {
  const directory = await scratch('installed Result Account currentness');
  const state = join(directory.path, 'host');
  const accountConfig = join(state, 'mock-account', 'account.json');
  const cwd = process.cwd();
  let client, revoke;
  const observation = createHostObservationConnection({
    include: ['run'], correlation: true,
    currentContext() { revoke?.(); },
    deliver() {},
  });
  try {
    process.chdir(scaffoldProject(join(directory.path, 'project'), 'churn-risk-mock').directory);
    client = await connect(state, 'mock', observation);
    const original = await readFile(accountConfig, 'utf8');
    const changed = JSON.parse(original);
    changed.entries.find(entry => entry.entry_id === 'local-result-read').outcome = 'deny';
    const deny = JSON.stringify(changed);
    const run = await start(client);
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    await writeFile(accountConfig, deny);
    const denied = result.rows();
    await assert.rejects(Array.fromAsync(denied, () => assert.fail('Denied read exposed a row')),
      { code: 'ResultAccessDenied' });

    await writeFile(accountConfig, original);
    assert.deepEqual(await result.deliveryAttempt(denied.attemptId), { kind: 'not_found' });
    const active = result.rows(), received = [];
    for await (const row of active) {
      received.push(row);
      if (received.length !== 1) continue;
      // Change the actual Account through a supported application callback.
      revoke = () => { revoke = undefined; writeFileSync(accountConfig, deny); };
      await assert.rejects(run.status(), { code: 'ClientConnectionDenied' });
      assert.equal(revoke, undefined);
    }
    // This delivery already owns its start authorization. The next attempt
    // must observe the change, even though the existing delivery completed.
    assert.deepEqual(received, expectedRows);
    const next = result.rows();
    await assert.rejects(Array.fromAsync(next, () => assert.fail('Denied read exposed a row')),
      { code: 'ResultAccessDenied' });
    await writeFile(accountConfig, original);
    assert.deepEqual(await result.deliveryAttempt(next.attemptId), { kind: 'not_found' });
    const completed = await result.deliveryAttempt(active.attemptId);
    assert.equal(completed.kind, 'found');
    assert.equal(completed.record.state, 'succeeded');
    assert.deepEqual(completed.record.cleanup_owner_cids, []);
    assert.deepEqual(await result.all(), expectedRows);
  } finally {
    try { await client?.close(); } finally { process.chdir(cwd); }
  }
  directory.passed();
});

for (const profile of [undefined, 'mock']) {
  test(`Local ${profile ?? 'source-free'} opens one deferred Store for concurrent valid use`, async t => {
    const directory = await scratch('deferred Local Publication Store');
    const state = join(await realpath(directory.path), 'host');
    const publication = join(state, 'publication');
    const isMock = profile === 'mock';
    const contract = isMock ? join(state, 'mock-account', 'adopted.json') : join(publication, 'store.json');
    const stores = observeStores(t, state);
    const cwd = process.cwd();
    let first, second;
    try {
      process.chdir(profile === 'mock'
        ? scaffoldProject(join(directory.path, 'project'), 'churn-risk-mock').directory : directory.path);
      const observation = createHostObservationConnection({ deliver() {} });
      first = await connect(state, profile, observation);
      await assert.rejects(stat(contract), { code: 'ENOENT' });
      await assert.rejects(first.attach(null), { code: 'InvalidRunReference' });
      await assert.rejects(first.attach(foreignRun), { code: 'ClientConnectionDenied' });
      await first.close();
      assertStoreOwnerAvailable(publication);
      await assert.rejects(stat(contract), { code: 'ENOENT' });
      assert.deepEqual(stores.map(db => db.isOpen), [false, false]);

      const sharedObservation = createHostObservationConnection({ deliver() {} });
      first = await connect(state, profile, sharedObservation);
      second = await connect(state, profile, sharedObservation);
      const [a, b] = await Promise.all([start(first), start(second)]);
      assert.equal((await a.wait()).status, 'succeeded');
      assert.equal((await b.wait()).status, 'succeeded');
      assert.deepEqual(await a.result('answer').all(), expectedRows);
      // Both clients share one primary and one observation connection.
      // The format probe is the only extra open on this retained Store.
      assert.deepEqual(stores.map(db => db.isOpen), [false, false, false, true, true]);
      const active = stores.filter(db => db.isOpen);
      await first.close();
      assert(active.every(db => db.isOpen));
      assertStoreOwnerHeld(publication);
      assert.deepEqual(await b.result('answer').all(), expectedRows);
      await second.close();
      assert(active.every(db => !db.isOpen));
      assert.equal(openStoreOwnerLease(publication).close(), true);
    } finally {
      try { await first?.close(); } finally {
        try { await second?.close(); } finally { process.chdir(cwd); }
      }
    }
    directory.passed();
  });
}

test('Local startup failure holds the same physical Store until its close is confirmed', async t => {
  const directory = await scratch('original Publication Store cleanup');
  const state = join(await realpath(directory.path), 'host');
  const publication = join(state, 'publication');
  const receipt = join(state, 'mock-account', 'adopted.json');
  const originalClose = DatabaseSync.prototype.close;
  const opened = observeStores(t, state);
  const acquired = observeStoreOwnerAcquisitions(t.mock);
  let canClose = false, client;
  t.mock.method(DatabaseSync.prototype, 'close', function () {
    // A physical close call can return without confirmation. Keep the
    // connection itself open until the original owner retries.
    if (!canClose && opened.includes(this)) return;
    return Reflect.apply(originalClose, this, []);
  });
  const cwd = process.cwd();
  try {
    process.chdir(scaffoldProject(join(directory.path, 'project'), 'churn-risk-mock').directory);
    client = await connect(state, 'mock');
    assert.equal(opened.length, 1);
    await assert.rejects(stat(receipt), { code: 'ENOENT' });
    // Reject the actual publication adoption after the epoch has been issued.
    await writeFile(receipt, 'publisher-adoption-rejected', { flag: 'wx', mode: 0o600 });
    await assert.rejects(start(client), { code: 'SubmissionUnknown' });
    assert.equal(opened.length, 1);
    assert.equal(opened[0].isOpen, true);
    assert.equal(acquired.length, 1);
    const originalOwner = acquired[0];
    assert.equal(originalOwner.isOpen, true);
    assertStoreOwnerHeld(publication);
    await unlink(receipt);
    await assert.rejects(start(client), { code: 'SubmissionUnknown' });
    await assert.rejects(client.close(), { code: 'ClientCleanupPending' });
    assert.equal(opened.length, 1);
    assert.equal(opened[0].isOpen, true);
    assert.equal(acquired.length, 1);
    assert.strictEqual(acquired[0], originalOwner);
    assert.equal(originalOwner.isOpen, true);
    assertStoreOwnerHeld(publication);

    canClose = true;
    await client.close();
    assert.equal(opened.length, 1);
    assert.equal(opened[0].isOpen, false);
    assert.equal(acquired.length, 1);
    assert.strictEqual(acquired[0], originalOwner);
    assert.equal(originalOwner.isOpen, false);
    const successor = openStoreOwnerLease(publication);
    try {
      assert.equal(acquired.length, 2);
      assert.notStrictEqual(acquired[1], originalOwner);
      assert.equal(acquired[1].isOpen, true);
    } finally {
      assert.equal(successor.close(), true);
    }
  } finally {
    canClose = true;
    try { await client?.close(); } finally { process.chdir(cwd); }
  }
  directory.passed();
});
