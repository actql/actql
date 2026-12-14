import test from 'node:test';
import type {TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {
  chmod,
  mkdtemp,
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
import { openDelegatedFile } from './delegated-file.mjs';
import { consumeDelegatedFile } from './delegated-reader.mjs';
import { startManagedExecution } from '../host-node/process-channel-test-fixture.mjs';

type StoreWriter = ReturnType<Awaited<ReturnType<typeof createLocalRetainedStore>>['reserve']>;
type WriteReport = NonNullable<Parameters<StoreWriter['finishDelegated']>[0]>;

async function fixture(t: TestContext, start = true) {
  const parentDirectory = await mkdtemp(join(tmpdir(), 'actql-delegated-test-'));
  const store = await createLocalRetainedStore({ parentDirectory, capacityBytes: 100, maxFrameBytes: 4 });
  t.after(async () => { store.close(); await store.cleanup(); await rmdir(parentDirectory); });
  const write = store.reserve(20);
  if (start) await write.start();
  return { store, write };
}

test('binary output stays in the execution process and seals the same physical holding', async t => {
  const {store, write} = await fixture(t);
  const worker = await startManagedExecution({
    entry: new URL('./delegated-file-fixture.mjs', import.meta.url), run: 'binary-run',
    frames: {maxBytes: 4096, maxNodes: 100, maxDepth: 10},
    maxRequests: 1, graceMs: 100, startupMs: 5000,
  });
  t.after(() => worker.close());
  const report = await worker.request({command: 'write-binary', lease: write.delegate(worker.identity().session)}) as WriteReport;
  assert.deepEqual(Object.keys(report).sort(), ['bytes', 'cid', 'session', 'token', 'version']);
  const expected = Buffer.from([0, 255, 128, 1, 2, 3]);
  const body = await write.finishDelegated(report);
  await worker.close();
  assert.equal(worker.status().exited, true);
  assert.equal(body.available(), true);
  assert.equal(body.cid, `sha256:${createHash('sha256').update(expected).digest('hex')}`);
  const chunks: Buffer[] = [];
  await body.consume(bytes => chunks.push(Buffer.from(bytes)));
  assert.deepEqual(Buffer.concat(chunks), expected);
  assert.equal(store.status().reservedBytes, 6);
  assert.equal(store.status().admittedWriteBytes, 6);
  assert.equal(store.status().delegatedWriteBytes, 0);
});

test('native-created file is adopted without relaying its bytes through the Host', async t => {
  const {store, write} = await fixture(t, false);
  const lease = write.delegateCreate('native-copy');
  const expected = Buffer.from('native output');
  await writeFile(lease.path, expected, {flag: 'wx', mode: 0o600});
  const generated = await stat(lease.path);
  const body = await write.finishCreated({version: lease.version,
    session: lease.session, token: lease.token, device: generated.dev,
    inode: generated.ino, bytes: generated.size});
  assert.equal(body.bytes, expected.length);
  assert.equal(body.cid,
    `sha256:${createHash('sha256').update(expected).digest('hex')}`);
  assert.equal(store.status().reservedBytes, expected.length);
  assert.equal(store.status().admittedWriteBytes, expected.length);
  assert.equal(store.status().delegatedWriteBytes, 0);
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

test('native-created generation replacement is rejected before Store adoption', async t => {
  const {store, write} = await fixture(t, false);
  const lease = write.delegateCreate('native-replaced');
  await writeFile(lease.path, 'first', {flag: 'wx', mode: 0o600});
  const reported = await stat(lease.path);
  const displaced = `${lease.path}.displaced`;
  // Keep the reported inode alive at another path so the replacement cannot
  // accidentally reuse it on Linux and turn this into a probabilistic test.
  try {
    await rename(lease.path, displaced);
    await writeFile(lease.path, 'other', {flag: 'wx', mode: 0o600});
    const replacement = await stat(lease.path);
    assert.notEqual(replacement.ino, reported.ino);
    await assert.rejects(write.finishCreated({version: lease.version,
      session: lease.session, token: lease.token, device: reported.dev,
      inode: reported.ino, bytes: reported.size}), {code: 'StoreIdentityMismatch'});
    assert.equal(store.status().reservedBytes, 20);
    assert.equal(store.status().uncertainWriteBytes, 20);
    assert.equal(store.status().cleanupPending, true);
    await write.cleanupHandle.retry();
    assert.equal(store.status().reservedBytes, 0);
  } finally {
    await unlink(displaced).catch(() => {});
  }
});

test('delegated binary frames copy before await and reject capacity before writing', async t => {
  const {store, write} = await fixture(t);
  const writer = await openDelegatedFile(write.delegate('binary-session'));
  t.after(() => writer.close());
  for (const invalid of ['text', [1, 2], new Uint16Array(2), null]) {
    await assert.rejects(writer.appendBytes(invalid), {code: 'InvalidStoreFrame'});
  }
  await assert.rejects(writer.appendBytes(new Uint8Array(5)), {code: 'StoreCapacity'});
  const input = Buffer.from([0, 255, 128, 1]);
  const pending = writer.appendBytes(input);
  input.fill(42);
  await assert.rejects(writer.seal(), {code: 'InvalidStoreWriteState'});
  await pending;
  const body = await write.finishDelegated(await writer.seal());
  assert.equal(body.bytes, 4);
  assert.equal(body.cid, `sha256:${createHash('sha256').update(Buffer.from([0, 255, 128, 1])).digest('hex')}`);
  assert.equal(store.status().reservedBytes, 4);
});

test('control-owned inode survives writer process exit without body transfer', async t => {
  const { store, write } = await fixture(t);
  const process = await startManagedExecution({
    entry: new URL('./delegated-file-fixture.mjs', import.meta.url), run: 'owned-run',
    frames: { maxBytes: 4096, maxNodes: 100, maxDepth: 10 },
    maxRequests: 2, graceMs: 100, startupMs: 5000,
  });
  t.after(() => process.close());
  const lease = write.delegate(process.identity().session);
  const report = await process.request({ command: 'write', lease }) as WriteReport;
  assert.deepEqual(Object.keys(report).sort(), ['bytes', 'cid', 'session', 'token', 'version']);
  const body = await write.finishDelegated(report);
  await assert.rejects(process.request({ command: 'exit' }), error =>
    ['ExecutionExited', 'ExecutionChannelClosed'].includes((error as {code: string}).code));
  assert.equal((await process.close()).code, 7);
  assert.equal(process.status().exited, true);
  assert.equal(body.available(), true);
  const reader = await startManagedExecution({
    entry: new URL('./delegated-file-fixture.mjs', import.meta.url), run: 'owned-run',
    frames: { maxBytes: 4096, maxNodes: 100, maxDepth: 10 },
    maxRequests: 1, graceMs: 100, startupMs: 5000,
  });
  t.after(() => reader.close());
  assert.notEqual(reader.identity().session, process.identity().session);
  const borrow = body.delegateRead(reader.identity().session);
  try {
    const readReport = await reader.request({ command: 'read', lease: borrow.descriptor });
    assert.deepEqual(Object.keys(readReport as object).sort(), ['bytes', 'cid', 'session', 'token', 'version']);
    assert.equal(borrow.finish(readReport).cid, body.cid);
  } finally {
    await reader.close();
    borrow.confirmStopped();
  }
  assert.equal(body.cid, `sha256:${createHash('sha256').update('[0,1]').digest('hex')}`);
  assert.equal(store.status().reservedBytes, 5);
  assert.equal(store.status().admittedWriteBytes, 5);
  assert.equal(store.status().delegatedWriteBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 0);
  await assert.rejects(write.finishDelegated(report), { code: 'ForeignStoreReport' });
  body.close(); await body.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
  assert.equal(store.status().admittedWriteBytes, 5);
});

test('cancellation preserves reservation until confirmed writer stop and preserves unknown traffic', async t => {
  const { store, write } = await fixture(t);
  const lease = write.delegate('session');
  const writer = await openDelegatedFile(lease);
  await writer.append('[0]');
  write.cancel();
  assert.equal(await write.cleanupHandle.retry(), false);
  assert.equal(store.status().reservedBytes, 20);
  assert.equal(store.status().delegatedWriteBytes, 20);
  await writer.close();
  assert.equal(write.confirmDelegatedStopped(), true);
  assert.equal(write.confirmDelegatedStopped(), false);
  await write.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 20);
  assert.equal(store.status().delegatedWriteBytes, 0);
});

test('exact writer binding rejects foreign reports without releasing active writer', async t => {
  const { store, write } = await fixture(t);
  const lease = write.delegate('session');
  const writer = await openDelegatedFile(lease);
  await writer.append('[]');
  const report = await writer.seal();
  for (const change of [{ token: 'foreign' }, { session: 'other' }, { bytes: 21 }]) {
    await assert.rejects(write.finishDelegated({ ...report, ...change }), { code: 'ForeignStoreReport' });
    assert.equal(store.status().reservedBytes, 20);
    assert.equal(store.status().delegatedWriteBytes, 20);
  }
  const body = await write.finishDelegated(report);
  assert.equal(body.available(), true);
});

test('writer validates exact inode and bounded frames before accepting bytes', async t => {
  const { write } = await fixture(t);
  const lease = write.delegate('session');
  await assert.rejects(openDelegatedFile({ ...lease, inode: lease.inode + 1 }), { code: 'ForeignStoreFile' });
  const writer = await openDelegatedFile(lease);
  await assert.rejects(writer.append('12345'), { code: 'StoreCapacity' });
  await writer.append('[]');
  const report = await writer.seal();
  assert.equal(report.bytes, 2);
  await write.finishDelegated(report);
});

test('writer crash without terminal receipt retains capacity until actual exit is confirmed', async t => {
  const { store, write } = await fixture(t);
  const process = await startManagedExecution({
    entry: new URL('./delegated-file-fixture.mjs', import.meta.url), run: 'failed-run',
    frames: { maxBytes: 4096, maxNodes: 100, maxDepth: 10 },
    maxRequests: 1, graceMs: 100, startupMs: 5000,
  });
  t.after(async () => {
    await process.close();
    write.confirmDelegatedStopped();
    await write.cleanupHandle.retry();
  });
  const lease = write.delegate(process.identity().session);
  await assert.rejects(process.request({ command: 'crash-writing', lease }), error =>
    ['ExecutionExited', 'ExecutionChannelClosed'].includes((error as {code: string}).code));
  write.cancel();
  assert.equal(await write.cleanupHandle.retry(), false);
  assert.equal(store.status().reservedBytes, 20);
  assert.equal(store.status().holdings, 0);
  assert.equal((await process.close()).code, 9);
  write.confirmDelegatedStopped();
  await write.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
  assert.equal(store.status().uncertainWriteBytes, 20);
});

test('delegated borrow retains a closed body until reader stop, without publishing success', async t => {
  const { store, write } = await fixture(t);
  await write.append('[0]');
  const body = await write.seal({ bytes: 3, cid: `sha256:${createHash('sha256').update('[0]').digest('hex')}` });
  const borrow = body.delegateRead('reader');
  let entered!: () => void, resume!: () => void;
  const inside = new Promise<void>(resolve => { entered = resolve; });
  const gate = new Promise<void>(resolve => { resume = resolve; });
  const reading = consumeDelegatedFile(borrow.descriptor, async () => { entered(); await gate; });
  await inside;
  body.close();
  assert.equal(await body.cleanupHandle.retry(), false);
  assert.equal(store.status().reservedBytes, 3);
  resume();
  const report = await reading;
  assert.throws(() => borrow.finish({ ...report, session: 'other' }), { code: 'ForeignStoreReadReport' });
  assert.equal(await body.cleanupHandle.retry(), false);
  assert.throws(() => borrow.finish(report), { code: 'RetainedUnavailable' });
  assert.equal(borrow.confirmStopped(), false);
  await body.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
});

test('delegated read rejects changed bytes and preserves independent body after consumer failure', async t => {
  const { write } = await fixture(t);
  await write.append('[0]');
  const body = await write.seal({ bytes: 3, cid: `sha256:${createHash('sha256').update('[0]').digest('hex')}` });
  const first = body.delegateRead('reader');
  await assert.rejects(consumeDelegatedFile(first.descriptor, () => { throw Error('consumer failed'); }), /consumer failed/);
  first.confirmStopped();
  assert.equal(body.available(), true);
  const second = body.delegateRead('reader-2');
  await writeFile(second.descriptor.path, '[9]');
  await assert.rejects(consumeDelegatedFile(second.descriptor, () => {}), { code: 'RetainedBodyChanged' });
  second.confirmStopped();
  body.close();
});
