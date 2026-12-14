// Exercise the combined Store's real writers after a write and close failure.
import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs/promises';
import type {FileHandle} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {createHash, type BinaryLike} from 'node:crypto';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {interceptContentDirectorySync, openCombinedWorkspaceContent}
  from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

const cid = (value: BinaryLike) => `sha256:${createHash('sha256').update(value).digest('hex')}`;

type WriterFailure = Error & {
  cleanupFailure: unknown; cleanupPending: boolean; contentCleanupFailure?: unknown;
  cleanupHandle: {release(): Promise<boolean>; retry(): Promise<{pending: boolean}>;
    status(): {pending: boolean}};
};

for (const bytesEntry of [false, true]) for (const frozen of [false, true]) {
test(`private ${bytesEntry ? 'raw bytes' : 'wire'} writer retains ${frozen ? 'frozen' : 'mutable'} failure and same FD cleanup`, async t => {
  const directory = await fs.mkdtemp(join(tmpdir(), 'actql-c-private-writer-'));
  const configuration = {directory, capacityBytes: 1048576,
    maxObjectBytes: 16384, maxObjects: 40, maxContractNodes: 1000, maxContractDepth: 30};
  const store = await openCombinedWorkspaceContent(configuration, {privateEvidence: true});
  const publication = join(directory, 'publication');
  const originalOpen = fs.open;
  const primary = Object.assign(new Error('OriginalPrivateWriteFailed'),
    {code: 'OriginalPrivateWriteFailed'});
  if (frozen) Object.freeze(primary);
  const closeFailure = new Error('OriginalPrivateCloseFailed');
  const state = {writers: 0, writes: 0, closeAttempts: 0, physicalCloses: 0};
  let originalHandle: FileHandle | undefined, error: WriterFailure | undefined, passed = false;
  fs.open = async (...args) => {
    const handle = await Reflect.apply(originalOpen, fs, args) as FileHandle;
    if (!String(args[0]).startsWith(join(publication, 'staging', 'object-'))) return handle;
    state.writers++;
    assert.equal(state.writers, 1);
    originalHandle = handle;
    return new Proxy(handle, {get(target, key) {
      if (key === 'write') return async () => { state.writes++; throw primary; };
      if (key === 'close') return async () => {
        if (++state.closeAttempts === 1) throw closeFailure;
        await target.close();
        state.physicalCloses++;
      };
      const value = Reflect.get(target, key, target);
      return typeof value === 'function' ? value.bind(target) : value;
    }});
  };
  syncBuiltinESMExports();
  t.after(async () => {
    fs.open = originalOpen;
    syncBuiltinESMExports();
    // On a failing baseline there is no exported writer cleanup capability.
    // Close only this diagnostic's exact FD, preserve the pending Store/root
    // and original key/metadata. Do not pretend its capacity was settled.
    if (error?.cleanupHandle !== undefined) {
      try { await error!.cleanupHandle.release(); } catch { /* Retain below. */ }
    }
    if (!passed && originalHandle !== undefined && state.physicalCloses === 0) {
      await originalHandle.close();
      t.diagnostic('Diagnostic FD close only; missing product cleanup responsibility is not settled.');
    }
    try {
      assert.equal(await store.close(), true);
      if (passed) await fs.rm(directory, {recursive: true, force: true});
      else t.diagnostic(`Retained failed writer fixture: ${directory}`);
    } catch {
      t.diagnostic(`Retained pending writer fixture: ${directory}; ${JSON.stringify(store.status())}`);
    }
  });
  const bytes = Buffer.from('abc');
  const binding = {semanticCid: cid('original raw descriptor'),
    holdingCid: cid('original raw holding'), wire: '', byteCount: bytes.length,
    contentCid: cid(bytes)};
  try {
    if (bytesEntry) await store.prepareModelRawEvidence(binding, bytes);
    else await store.preparePrivateEvidence('model_invocation_evidence', 'abc', binding.semanticCid);
    assert.fail('Original write must fail');
  } catch (observed) { error = observed as WriterFailure; }
  // E(3)=132 independently fixed closed-envelope bytes, never a heap amount.
  assert.deepEqual(await fs.readdir(join(publication, 'objects')), []);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 132, objectCount: 1});
  assert.deepEqual(state, {writers: 1, writes: 1, closeAttempts: 1, physicalCloses: 0});
  assert.equal(frozen ? error!.cause : error, primary);
  assert.equal(error.cleanupFailure, closeFailure);
  assert.equal(error!.cleanupPending, true);
  const cleanup = error!.cleanupHandle;
  assert.equal(typeof cleanup?.release, 'function');
  assert.equal(cleanup.status().pending, true);
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  const first = cleanup.release(), second = cleanup.release();
  assert.equal(first, second, 'same original cleanup single flight');
  assert.equal(cleanup.status().pending, true);
  assert.equal(await first, true);
  assert.equal(cleanup.status().pending, false);
  assert.equal(await cleanup.release(), false);
  assert.equal((await cleanup.retry()).pending, false);
  assert.deepEqual(state, {writers: 1, writes: 1, closeAttempts: 2, physicalCloses: 1});
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  passed = true;
});
}

test('raw descriptor writer and earlier content cleanup retain both original duties', async t => {
  const directory = await fs.mkdtemp(join(tmpdir(), 'actql-c-dual-private-writer-'));
  const publication = join(directory, 'publication');
  const originalOpen = fs.open;
  const primary = Object.freeze(Object.assign(new Error('OriginalDescriptorWriteFailed'),
    {code: 'OriginalDescriptorWriteFailed'}));
  const descriptorCloseFailure = new Error('OriginalDescriptorCloseFailed');
  const contentCleanupFailure = new Error('OriginalContentDirectoryAckFailed');
  let armContentCleanup = false, descriptorHandle: FileHandle | undefined, error: WriterFailure | undefined, passed = false;
  let pauseContentCleanup = false;
  const contentSyncEntered = Promise.withResolvers<void>();
  const allowContentSync = Promise.withResolvers<void>();
  const state = {writers: 0, writes: 0, descriptorCloses: 0};
  const envelopePrefix = Buffer.from('{"version":"actql-private-publication-evidence/0.1","nonce":"');
  const store = await openCombinedWorkspaceContent({directory,
    capacityBytes: 1048576, maxObjectBytes: 16384, maxObjects: 40,
    maxContractNodes: 1000, maxContractDepth: 30}, {privateEvidence: true});
  interceptContentDirectorySync(t, directory, 'objects', async sync => {
    if (armContentCleanup) {
      armContentCleanup = false;
      throw contentCleanupFailure;
    }
    if (pauseContentCleanup) {
      contentSyncEntered.resolve();
      await allowContentSync.promise;
    }
    await sync();
  });
  const openWithSyncFault = fs.open;
  fs.open = async (...args) => {
    const handle = await Reflect.apply(openWithSyncFault, fs, args) as FileHandle;
    if (!String(args[0]).startsWith(join(publication, 'staging', 'object-'))) return handle;
    let writerIndex: number | undefined;
    return new Proxy(handle, {get(target, key) {
      if (key === 'write') return async (...writeArgs: unknown[]) => {
        const [bytes, offset, length, position] = writeArgs;
        // Prepared-custody metadata also uses staging/object-*.
        // Select the encrypted content and descriptor, not the intervening metadata.
        if (writerIndex === undefined && position === 0 && (length as number) >= envelopePrefix.length &&
            (bytes as Buffer).subarray(offset as number, (offset as number) + envelopePrefix.length).equals(envelopePrefix)) {
          writerIndex = ++state.writers;
          if (writerIndex === 2) descriptorHandle = handle;
        }
        if (writerIndex !== undefined) state.writes++;
        if (writerIndex === 2) {
          armContentCleanup = true;
          throw primary;
        }
        return Reflect.apply(target.write, target, writeArgs);
      };
      if (key === 'close' && writerIndex === 2) return async () => {
        if (++state.descriptorCloses === 1) throw descriptorCloseFailure;
        await target.close();
      };
      const value = Reflect.get(target, key, target);
      return typeof value === 'function' ? value.bind(target) : value;
    }});
  };
  syncBuiltinESMExports();
  t.after(async () => {
    allowContentSync.resolve();
    fs.open = originalOpen;
    syncBuiltinESMExports();
    try { await error?.cleanupHandle?.release(); } catch { /* Keep same duty. */ }
    if (!passed && state.descriptorCloses < 2) await descriptorHandle?.close(); // Diagnostic FD only.
    try {
      assert.equal(await store.close(), true);
      if (passed) await fs.rm(directory, {recursive: true, force: true});
      else t.diagnostic(`Retained failed dual writer: ${directory}`);
    } catch { t.diagnostic(`Retained pending dual writer: ${directory}; ${JSON.stringify(store.status())}`); }
  });
  const bytes = Buffer.from('abc');
  try {
    await store.prepareModelRawEvidence({semanticCid: cid('original dual semantic'),
      holdingCid: cid('original dual holding'), wire: 'abc',
      byteCount: bytes.length, contentCid: cid(bytes)}, bytes);
    assert.fail('Original descriptor write must fail');
  } catch (observed) { error = observed as WriterFailure; }
  assert.equal(error!.cause, primary);
  assert.equal(error!.cleanupPending, true);
  assert.equal(error.cleanupFailure, descriptorCloseFailure);
  assert.equal(error.contentCleanupFailure, contentCleanupFailure);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 264, objectCount: 2});
  assert.deepEqual(state, {writers: 2, writes: 2, descriptorCloses: 1});
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  const cleanup = error!.cleanupHandle;
  assert.equal(cleanup.status().pending, true);
  pauseContentCleanup = true;
  const first = cleanup.release();
  try {
    assert.equal(first, cleanup.release());
    await Promise.race([
      contentSyncEntered.promise,
      first.then(() => assert.fail('content retirement completed before its directory acknowledgement')),
    ]);
    assert.equal(descriptorHandle?.fd, -1);
    assert.deepEqual(await fs.readdir(join(publication, 'objects')), []);
    assert.deepEqual(store.status(), {closed: false, storedBytes: 132, objectCount: 1},
      'only the original content charge remains until its directory acknowledgement');
  } finally { allowContentSync.resolve(); }
  await first;
  assert.equal(cleanup.status().pending, false);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  assert.deepEqual(state, {writers: 2, writes: 2, descriptorCloses: 2});
  await cleanup.release();
  assert.equal(state.descriptorCloses, 2);
  passed = true;
});
