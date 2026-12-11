// Actual same Store/ownership/key lifetime; no new normal-profile coefficients.
import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {openLocalPublicationStore} from './publication-store.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-store-close-retirement-'));
  const key = Buffer.alloc(32, 7), from = Buffer.from;
  let ownedKey: Buffer | undefined;
  // Test-only observation of the actual configuration copy, not a product
  // getter or a replacement Store/cleanup implementation.
  Buffer.from = function(this: BufferConstructor, value: unknown, ...args: unknown[]) {
    const result = Reflect.apply(from, this, [value, ...args]);
    if (value === key) ownedKey = result;
    return result;
  };
  const configuration = {directory, privateEvidenceKey: key,
    storeAuthorityCid: 'sha256:' + 'a'.repeat(64), capacityBytes: 65536,
    maxObjectBytes: 4096, maxObjects: 8, maxContractNodes: 100, maxContractDepth: 10};
  const control = createPublicationContractControlFixture();
  let store;
  try { store = await openLocalPublicationStore(configuration, control); }
  finally { Buffer.from = from; }
  t.after(async () => {
    if (!store.status().closed) await store.close();
    await rm(directory, {recursive: true, force: true});
  });
  return {store, key, ownedKey, directory, configuration, control};
}

for (const mode of ['throw', 'no-ack'] as const) {
  test(`actual Store lock close ${mode} retains original ownership and key for single-flight retry`, async t => {
    const f = await fixture(t);
    const close = DatabaseSync.prototype.close;
    let allowed = false, original: DatabaseSync | undefined;
    t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
      if (isNodeStoreOwnerArtifact(basename(this.location() ?? ''))) {
        if (original === undefined) original = this;
        if (this === original && !allowed) {
          if (mode === 'no-ack') return false;
          throw new Error('OriginalLockClosePending');
        }
      }
      return Reflect.apply(close, this, []);
    });
    try {
      const first = f.store.close();
      assert.strictEqual(f.store.close(), first);
      await assert.rejects(first, {code: 'PublicationStoreLeaseCleanupPending'});
      assert(original);
      assert.equal(f.store.status().closed, false);
      assert.deepEqual(f.ownedKey, Buffer.alloc(32, 7));
      assertStoreOwnerHeld(f.directory);
      // A different SQLite connection can close successfully without
      // acknowledging the original Store connection or retiring its key.
      const foreign = new DatabaseSync(':memory:');
      foreign.close();
      assert.deepEqual(f.ownedKey, Buffer.alloc(32, 7));
      await assert.rejects(openLocalPublicationStore(f.configuration, f.control), {code: 'PublicationStoreBusy'});
      await assert.rejects(f.store.observeOriginalModelStorageBinding(), {code: 'PublicationStoreClosed'});
    } finally {
      allowed = true;
    }
    const retry = f.store.close();
    assert.strictEqual(f.store.close(), retry);
    assert.equal(await retry, true);
    assert.equal(f.store.status().closed, true);
    assert.deepEqual(f.ownedKey, Buffer.alloc(32));
    assert.deepEqual(f.key, Buffer.alloc(32, 7));
    assertStoreOwnerAvailable(f.directory);
    assert.equal(await f.store.close(), true);
    const next = await openLocalPublicationStore(f.configuration, f.control);
    await next.close();
  });
}
