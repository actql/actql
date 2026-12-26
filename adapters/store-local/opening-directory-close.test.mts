import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
// Exercise the staging recovery and opening owner with its actual directory
// descriptor, retained release handle and an explicit fixture key.
import assert from 'node:assert/strict';
import fs, {type FileHandle} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import test, {after, type TestContext} from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {recoverPublicationObjectStaging} from './publication-store-bootstrap.mjs';
import {acquireStoreOwnership} from './publication-store-ownership.mjs';
import {retainStoreOpeningFailure, syncDirectoryPath} from './publication-store-io.mjs';
import {prepareCanonicalLocalPublicationOwnership} from './prepared-publication-store-ownership.mjs';

const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
  prefix: 'opening-directory-close-', label: 'original Store opening directory FDs'});
after(() => scratch.passed());

type OpeningFailure = Error & Readonly<{
  primaryFailure: unknown; cleanupPending: boolean;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<{pending: boolean}>};
}>;
type DirectoryFailure = Readonly<{primaryFailure?: unknown}>;

async function fixture(t: TestContext,
  mode: 'false' | 'reject', syncFailure: boolean | {value: unknown} = false) {
  const isolated = await fs.mkdtemp(join(scratch.path, 'case-'));
  const directory = join(isolated, 'publication');
  const stagingDirectory = join(directory, 'staging');
  const staging = join(stagingDirectory, 'object-00000000-0000-0000-0000-000000000001');
  const key = Buffer.alloc(32, 7);
  await fs.mkdir(stagingDirectory, {recursive: true});
  await fs.writeFile(staging, 'unfinished staging bytes');
  const closeFailure = Object.freeze(new Error('OriginalOpeningDirectoryClose'));
  const syncError = Object.freeze(new Error('OriginalOpeningDirectorySync'));
  const open = fs.open;
  let original: FileHandle | undefined, originalClose: FileHandle['close'] | undefined;
  let failure: OpeningFailure | undefined;
  let allow = false, syncs = 0, closes = 0, selectedOpens = 0;
  fs.open = async (...args) => {
    const handle = await open(...args);
    if (args[0] !== stagingDirectory) return handle;
    selectedOpens++;
    if (original !== undefined) return handle;
    original = handle;
    const sync = handle.sync.bind(handle);
    const close = handle.close.bind(handle);
    originalClose = close;
    handle.sync = async () => {
      syncs++;
      if (syncFailure) throw typeof syncFailure === 'object' ? syncFailure.value : syncError;
      return sync();
    };
    // Some providers return an invalid close acknowledgement.
    handle.close = (async () => {
      closes++;
      if (!allow) {
        if (mode === 'false') return false;
        throw closeFailure;
      }
      return close();
    }) as unknown as FileHandle['close'];
    return handle;
  };
  syncBuiltinESMExports();
  const restore = () => { fs.open = open; syncBuiltinESMExports(); };
  t.after(async () => {
    allow = true; restore();
    if (failure?.cleanupHandle?.status().pending) await failure.cleanupHandle.retry();
    if (originalClose !== undefined) await originalClose();
  });
  return {closeFailure, syncError, restore, staging,
    open: async () => {
      const owner = await acquireStoreOwnership(directory);
      try {
        await recoverPublicationObjectStaging(stagingDirectory, fs.readdir, syncDirectoryPath);
      } catch (cause) {
        failure = await retainStoreOpeningFailure(cause, owner, key) as OpeningFailure;
        throw failure;
      }
      assert.equal(await owner.release(), true);
    },
    original: () => { assert(original); return original; }, key: () => key,
    counts: () => ({syncs, closes, selectedOpens}), allow: () => { allow = true; },
    directory};
}

for (const mode of ['false', 'reject'] as const) {
  for (const value of [null, undefined]) {
    test(`thrown ${value} sync plus ${mode} close cannot mask original FD custody`, async t => {
      const f = await fixture(t, mode, {value});
      let failure: OpeningFailure | undefined;
      await assert.rejects(f.open(), error => {
        const pending = error as OpeningFailure;
        failure = pending;
        const original = pending.cause as DirectoryFailure;
        assert.equal(Object.hasOwn(original, 'primaryFailure'), true);
        assert.equal(original.primaryFailure, value);
        assert.equal(pending.primaryFailure, value);
        assert.equal(pending.cleanupHandle.status().pending, true);
        return true;
      });
      assert(failure);
      await f.original().stat();
      assert.deepEqual(f.key(), Buffer.alloc(32, 7));
      f.allow();
      assert.equal((await failure.cleanupHandle.retry()).pending, false);
      await assert.rejects(f.original().stat(), {code: 'EBADF'});
      assert.equal(f.counts().syncs, 1);
      assert.equal(f.counts().selectedOpens, 1);
      assert.deepEqual(f.key(), Buffer.alloc(32));
    });
  }
}

for (const kind of ['readonly-pending', 'inherited-handle', 'inherited-pending-setter']) {
  test(`opening sync failure with ${kind} preserves primary and exports original FD`, async t => {
    const prior = Object.freeze({original: 'prior diagnostic facet'});
    class OriginalError extends Error {
      declare cleanupHandle?: unknown;
      declare cleanupPending?: boolean;
    }
    if (kind === 'inherited-handle') Object.defineProperty(OriginalError.prototype,
      'cleanupHandle', {value: prior});
    if (kind === 'inherited-pending-setter') Object.defineProperty(OriginalError.prototype,
      'cleanupPending', {get() { return false; }, set() {}});
    const primary = new OriginalError('OriginalOpeningSync');
    if (kind === 'readonly-pending') Object.defineProperty(primary, 'cleanupPending', {value: false});
    const f = await fixture(t, 'reject', {value: primary});
    let failure: OpeningFailure | undefined;
    await assert.rejects(f.open(), error => {
      const pending = error as OpeningFailure;
      failure = pending;
      assert.equal(pending.primaryFailure, primary);
      assert.equal(pending.cleanupHandle.status().pending, true);
      if (kind === 'inherited-handle') assert.equal(primary.cleanupHandle, prior);
      if (kind === 'readonly-pending') assert.equal(primary.cleanupPending, false);
      if (kind === 'inherited-pending-setter') {
        assert.equal(Object.hasOwn(primary, 'cleanupPending'), true);
        assert.equal(primary.cleanupPending, true);
      }
      return true;
    });
    assert(failure);
    await f.original().stat();
    f.allow();
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    await assert.rejects(f.original().stat(), {code: 'EBADF'});
    assert.equal(f.counts().syncs, 1);
  });
}

for (const mode of ['false', 'reject'] as const) {
    test(`Store staging ${mode} close exports its same FD and initialization custody`, async t => {
      const f = await fixture(t, mode);
      let failure: OpeningFailure | undefined;
      await assert.rejects(f.open(), error => {
        const pending = error as OpeningFailure;
        failure = pending;
        assert.equal(pending.cleanupPending, true);
        assert.equal(pending.cleanupHandle.status().pending, true);
        return true;
      });
      assert(failure);
      await f.original().stat();
      assert.equal(f.counts().syncs, 1);
      assert.equal(f.counts().selectedOpens, 1);
      assert.deepEqual(f.key(), Buffer.alloc(32, 7), 'pending opener retains its original key');
      const before = f.counts();
      const retry = failure.cleanupHandle.retry();
      assert.equal(retry, failure.cleanupHandle.retry());
      if (mode === 'reject') await assert.rejects(retry, error => error === f.closeFailure);
      else await assert.rejects(retry, {code: 'PublicationDirectorySyncCleanupPending'});
      assert.equal(failure.cleanupHandle.status().pending, true);
      assert.deepEqual(f.counts(), {...before, closes: before.closes + 1});
      assertStoreOwnerHeld(f.directory);
      await assert.rejects(prepareCanonicalLocalPublicationOwnership(f.directory, undefined, undefined),
        {code: 'PublicationStoreBusy'});
      f.allow();
      assert.equal((await failure.cleanupHandle.retry()).pending, false);
      await assert.rejects(f.original().stat(), {code: 'EBADF'});
      assert.equal(f.counts().syncs, 1, 'cleanup must never repeat the failed initialization sync');
      assert.deepEqual(f.key(), Buffer.alloc(32), 'key retirement follows original cleanup');
      assertStoreOwnerAvailable(f.directory);
      const settled = f.counts();
      await failure.cleanupHandle.retry();
      assert.deepEqual(f.counts(), settled);
      f.restore();
      await assert.rejects(fs.stat(f.staging), {code: 'ENOENT'});
      await f.open();
    });

  test(`failed Store staging sync plus ${mode} close retains the original primary and FD`, async t => {
    const f = await fixture(t, mode, true);
    let failure: OpeningFailure | undefined;
    await assert.rejects(f.open(), error => {
      const pending = error as OpeningFailure;
      failure = pending;
      assert.equal(pending.primaryFailure, f.syncError);
      assert.equal(pending.cleanupHandle.status().pending, true);
      return true;
    });
    assert(failure);
    await f.original().stat();
    f.allow();
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(f.key(), Buffer.alloc(32));
    assert.equal(f.counts().syncs, 1);
    await assert.rejects(f.original().stat(), {code: 'EBADF'});
  });
}
