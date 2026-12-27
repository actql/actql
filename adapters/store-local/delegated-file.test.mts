import test from 'node:test';
import type {TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {
  chmod,
  mkdtemp,
  readFile,
  rename,
  rmdir,
  stat,
  unlink,
  writeFile,
} from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { createHash } from 'node:crypto';
import { createLocalRetainedStore } from './files.mjs';

async function fixture(t: TestContext, start = true) {
  const parentDirectory = await mkdtemp(join(tmpdir(), 'actql-delegated-test-'));
  const store = await createLocalRetainedStore({ parentDirectory, capacityBytes: 100, maxFrameBytes: 4 });
  t.after(async () => { store.close(); await store.cleanup(); await rmdir(parentDirectory); });
  const write = store.reserve(20);
  if (start) await write.start();
  return { store, write };
}

test('native-created file is adopted without relaying its bytes through the Host', async t => {
  const {store, write} = await fixture(t, false);
  const lease = write.delegateCreate('native-copy');
  const expected = Buffer.from('native output');
  await writeFile(lease.path, expected, {flag: 'wx', mode: 0o600});
  const generated = await stat(lease.path);
  const report = {version: lease.version,
    session: lease.session, token: lease.token, device: generated.dev,
    inode: generated.ino, bytes: generated.size};
  const adoption = write.finishCreated(report);
  assert.equal(write.confirmDelegatedStopped(), false);
  await assert.rejects(write.finishCreated(report), {code: 'ForeignStoreReport'});
  const body = await adoption;
  assert.equal(body.bytes, expected.length);
  assert.equal(body.cid,
    `sha256:${createHash('sha256').update(expected).digest('hex')}`);
  assert.equal(store.status().reservedBytes, expected.length);
  assert.equal(store.status().admittedWriteBytes, expected.length);
  assert.equal(store.status().delegatedWriteBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 0);
  const chunks: Buffer[] = [];
  await body.consume(bytes => chunks.push(Buffer.from(bytes)));
  assert.deepEqual(Buffer.concat(chunks), expected);
});

test('native-created file over reservation is rejected and remains cleanup-owned', async t => {
  const {store, write} = await fixture(t, false);
  const lease = write.delegateCreate('native-overflow');
  await writeFile(lease.path, Buffer.alloc(21), {flag: 'wx', mode: 0o600});
  const generated = await stat(lease.path);
  await assert.rejects(write.finishCreated({version: lease.version,
    session: lease.session, token: lease.token, device: generated.dev,
    inode: generated.ino, bytes: generated.size}), {code: 'StoreIdentityMismatch'});
  assert.equal(store.status().reservedBytes, 20);
  assert.equal(store.status().delegatedWriteBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 20);
  assert.equal(store.status().cleanupPending, true);
  await write.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
});

test('stopped native creation without a report still reclaims the exact file', async t => {
  const {store, write} = await fixture(t, false);
  const lease = write.delegateCreate('native-no-report');
  await writeFile(lease.path, 'unreported', {flag: 'wx', mode: 0o600});
  write.cancel();
  assert.equal(await write.cleanupHandle.retry(), false);
  assert.equal(store.status().reservedBytes, 20);
  assert.equal(write.confirmDelegatedStopped(), true);
  assert.equal(write.confirmDelegatedStopped(), false);
  assert.equal(await write.cleanupHandle.retry(), true);
  assert.equal(store.status().reservedBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 20);
  await assert.rejects(stat(lease.path), {code: 'ENOENT'});
});

test('stopped native creation verifies absence before releasing capacity', async t => {
  const {store, write} = await fixture(t, false);
  write.delegateCreate('native-no-file');
  write.cancel();
  assert.equal(await write.cleanupHandle.retry(), false);
  assert.equal(store.status().reservedBytes, 20);
  assert.equal(write.confirmDelegatedStopped(), true);
  assert.equal(await write.cleanupHandle.retry(), true);
  assert.equal(store.status().reservedBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 20);
});

test('stopped native creation keeps ownership across cleanup I/O failures',
  async t => {
    for (const failure of ['lstat', 'open', 'unlink']) {
      const {store, write} = await fixture(t, false);
      const lease = write.delegateCreate(`native-retry-${failure}`);
      await writeFile(lease.path, failure, {flag: 'wx', mode: 0o600});
      write.cancel();
      assert.equal(write.confirmDelegatedStopped(), true);
      const directory = dirname(lease.path);
      try {
        if (failure === 'lstat') await chmod(directory, 0o000);
        if (failure === 'open') await chmod(lease.path, 0o000);
        if (failure === 'unlink') await chmod(directory, 0o500);
        await assert.rejects(write.cleanupHandle.retry(), error =>
          (error as NodeJS.ErrnoException | null | undefined)?.code === 'EACCES' || (error as NodeJS.ErrnoException | null | undefined)?.code === 'EPERM');
        assert.equal(store.status().reservedBytes, 20);
        assert.equal(store.status().cleanupPending, true);
      } finally {
        await chmod(directory, 0o700);
        await chmod(lease.path, 0o600).catch(() => {});
      }
      assert.equal(await write.cleanupHandle.retry(), true);
      assert.equal(store.status().reservedBytes, 0);
      await assert.rejects(stat(lease.path), {code: 'ENOENT'});
    }
  });

test('native-created generation replacement is neither adopted nor unlinked by cleanup', async t => {
  const {store, write} = await fixture(t, false);
  const lease = write.delegateCreate('native-replaced');
  await writeFile(lease.path, 'first', {flag: 'wx', mode: 0o600});
  const reported = await stat(lease.path);
  const displaced = `${lease.path}.displaced`;
  const foreign = `${lease.path}.foreign`;
  let originalDisplaced = false;
  // Keep the reported inode alive at another path so the replacement cannot
  // accidentally reuse it on Linux and turn this into a probabilistic test.
  try {
    await rename(lease.path, displaced);
    originalDisplaced = true;
    await writeFile(lease.path, 'other', {flag: 'wx', mode: 0o600});
    const replacement = await stat(lease.path);
    assert.notEqual(replacement.ino, reported.ino);
    await assert.rejects(write.finishCreated({version: lease.version,
      session: lease.session, token: lease.token, device: reported.dev,
      inode: reported.ino, bytes: reported.size}), {code: 'StoreIdentityMismatch'});
    assert.equal(store.status().reservedBytes, 20);
    assert.equal(store.status().holdings, 0);
    assert.equal(store.status().admittedWriteBytes, 0);
    assert.equal(store.status().delegatedWriteBytes, 0);
    assert.equal(store.status().uncertainWriteBytes, 20);
    assert.equal(write.confirmDelegatedStopped(), false);
    for (let attempt = 0; attempt < 2; attempt++) {
      await assert.rejects(write.cleanupHandle.retry(), {code: 'RetainedPathReplaced'});
      assert.equal(write.cleanupHandle.status().pending, true);
      assert.equal(store.status().reservedBytes, 20);
      assert.equal((await stat(lease.path)).ino, replacement.ino);
      assert.equal(await readFile(lease.path, 'utf8'), 'other');
    }

    await rename(lease.path, foreign);
    await assert.rejects(write.cleanupHandle.retry(), {code: 'RetainedPathReplaced'});
    assert.equal(write.cleanupHandle.status().pending, true);
    assert.equal(store.status().reservedBytes, 20);
    await rename(displaced, lease.path);
    originalDisplaced = false;
    assert.equal((await stat(lease.path)).ino, reported.ino);
    assert.equal(await write.cleanupHandle.retry(), true);
    assert.equal(await write.cleanupHandle.retry(), true);
    assert.equal(write.cleanupHandle.status().pending, false);
    assert.equal(store.status().reservedBytes, 0);
    assert.equal(store.status().uncertainWriteBytes, 20);
    assert.equal((await stat(foreign)).ino, replacement.ino);
    assert.equal(await readFile(foreign, 'utf8'), 'other');
    await assert.rejects(stat(lease.path), {code: 'ENOENT'});
  } finally {
    if (originalDisplaced) await rename(displaced, lease.path);
    await unlink(foreign).catch(() => {});
  }
});
