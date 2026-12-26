// Probe the original Store lease and the physical evidence child separately.
// The key is an explicit fixture input, independent of installed key issuance.
import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {openPhysicalPublication} from './fixtures/physical-store.fixture.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership, closePreparedLocalPublicationStoreOwnership,
  prepareCanonicalLocalPublicationOwnership} from './prepared-publication-store-ownership.mjs';

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-c-store-close-retirement-'));
  const directory = join(root, 'publication');
  const key = Buffer.alloc(32, 7), ownedKey = Buffer.from(key);
  const original = await prepareCanonicalLocalPublicationOwnership(directory, undefined, undefined);
  const publication = await openPhysicalPublication({directory: root, capacityBytes: 65536,
    maxObjectBytes: 4096, maxObjects: 8, privateEvidenceKey: ownedKey});
  const close = () => closePreparedLocalPublicationStoreOwnership(original);
  t.after(async () => {
    await publication.close();
    assert.equal((await close()).pending, false);
    await rm(root, {recursive: true, force: true});
  });
  assertOriginalPreparedLocalPublicationStoreOwnership(original, directory);
  return {publication, original, key, ownedKey, directory, close};
}

for (const mode of ['throw', 'no-ack'] as const) {
  test(`combined Store lock close ${mode} retains original ownership for single-flight retry`, async t => {
    const f = await fixture(t);
    assert.deepEqual(f.ownedKey, f.key);
    assert.equal(await f.publication.close(), true);
    assertStoreOwnerHeld(f.directory);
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
      const first = f.close();
      assert.strictEqual(f.close(), first);
      await assert.rejects(first, {code: 'PublicationStoreLeaseCleanupPending'});
      assert(original);
      assert.equal(closeCalls, 1);
      assert.throws(() => assertOriginalPreparedLocalPublicationStoreOwnership(f.original, f.directory),
        {code: 'PublicationStoreOwnershipLost'});
      assert.deepEqual(f.ownedKey, Buffer.alloc(32), 'the evidence child is already closed and its key retired');
      assertStoreOwnerHeld(f.directory);
      // A different SQLite connection cannot acknowledge the original lease.
      const foreign = new DatabaseSync(':memory:');
      foreign.close();
      assert.equal(closeCalls, 1);
      await assert.rejects(prepareCanonicalLocalPublicationOwnership(f.directory, undefined, undefined), {code: 'PublicationStoreBusy'});
      await assert.rejects(f.publication.raw.capturedContent(), {code: 'PublicationStoreClosed'});
    } finally {
      allowed = true;
    }
    const retry = f.close();
    assert.strictEqual(f.close(), retry);
    assert.equal((await retry).pending, false);
    assert.equal(closeCalls, 2);
    assert.deepEqual(f.ownedKey, Buffer.alloc(32));
    assert.deepEqual(f.key, Buffer.alloc(32, 7));
    assertStoreOwnerAvailable(f.directory);
    assert.equal((await f.close()).pending, false);
    assert.equal(closeCalls, 2);
    const next = await prepareCanonicalLocalPublicationOwnership(f.directory, undefined, undefined);
    assert.equal((await closePreparedLocalPublicationStoreOwnership(next)).pending, false);
  });
}
