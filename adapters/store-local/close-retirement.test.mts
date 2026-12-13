// Actual same Store/ownership/key lifetime; no new normal-profile coefficients.
import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {prepareOrdinaryHostJournal} from '../host-node/ordinary-host-journal.mjs';
import {prepareCanonicalLocalPublicationOwnership} from './prepared-publication-store-ownership.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-c-store-close-retirement-'));
  const directory = join(root, 'publication');
  const key = Buffer.alloc(32, 7), from = Buffer.from;
  const configuration = {directory, capacityBytes: 65536,
    maxObjectBytes: 4096, maxObjects: 8, maxContractNodes: 100, maxContractDepth: 10};
  async function open() {
    const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
    const runtime = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
    const {openPublisher} = await journal.openCanonicalValuesInstallation(configuration,
      {profile: 'standard', moon: runtime, principal: 'ordinary-test', observedAt: new Date().toISOString(),
        subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    const publisher = await openPublisher();
    return {journal, publisher};
  }
  const {journal, publisher} = await open();
  let ownedKey: Buffer | undefined;
  // Test-only observation of the actual configuration copy, not a product
  // getter or a replacement Store/cleanup implementation.
  Buffer.from = function(this: BufferConstructor, value: unknown, ...args: unknown[]) {
    const result = Reflect.apply(from, this, [value, ...args]);
    if (value === key) ownedKey = result;
    return result;
  };
  let raw;
  try { raw = publisher.bindPrivateEvidence(key); }
  finally { Buffer.from = from; }
  await raw.capturedContent();
  t.after(async () => {
    assert.equal((await journal.close()).pending, false);
    await rm(root, {recursive: true, force: true});
  });
  assert.notStrictEqual(ownedKey, key);
  assert.deepEqual(ownedKey, key);
  return {journal, store: publisher.view, raw, key, ownedKey, directory, open};
}

for (const mode of ['throw', 'no-ack'] as const) {
  test(`combined Store lock close ${mode} retains original ownership for single-flight retry`, async t => {
    const f = await fixture(t);
    assert.equal((await f.journal.closeValuesJournal()).pending, false);
    const close = DatabaseSync.prototype.close;
    let allowed = false, original: DatabaseSync | undefined;
    let closeCalls = 0;
    t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
      if (isNodeStoreOwnerArtifact(basename(this.location() ?? ''))) {
        if (original === undefined) original = this;
        if (this === original) {
          closeCalls++;
          if (!allowed) {
            if (mode === 'no-ack') return false;
            throw new Error('OriginalLockClosePending');
          }
        }
      }
      return Reflect.apply(close, this, []);
    });
    try {
      const first = f.store.close();
      assert.strictEqual(f.store.close(), first);
      await assert.rejects(first, {code: 'PublicationStoreLeaseCleanupPending'});
      assert(original);
      assert.equal(closeCalls, 1);
      assert.equal(f.store.status().closed, false);
      assert.deepEqual(f.ownedKey, Buffer.alloc(32), 'the evidence child is already closed and its key retired');
      assertStoreOwnerHeld(f.directory);
      // A different SQLite connection cannot acknowledge the original lease.
      const foreign = new DatabaseSync(':memory:');
      foreign.close();
      assert.equal(closeCalls, 1);
      await assert.rejects(prepareCanonicalLocalPublicationOwnership(f.directory, undefined, undefined), {code: 'PublicationStoreBusy'});
      await assert.rejects(f.raw.capturedContent(), {code: 'PublicationStoreOwnershipLost'});
    } finally {
      allowed = true;
    }
    const retry = f.store.close();
    assert.strictEqual(f.store.close(), retry);
    assert.equal(await retry, true);
    assert.equal(closeCalls, 2);
    assert.equal(f.store.status().closed, true);
    assert.deepEqual(f.ownedKey, Buffer.alloc(32));
    assert.deepEqual(f.key, Buffer.alloc(32, 7));
    assertStoreOwnerAvailable(f.directory);
    assert.equal(await f.store.close(), true);
    const next = await f.open();
    assert.equal((await next.journal.close()).pending, false);
  });
}
