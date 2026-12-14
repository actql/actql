import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs, {mkdtemp, readFile, rm, unlink} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import type {FileHandle} from 'node:fs/promises';
import type {FixtureCleanupFailure, FixtureFailureFields, FixtureFile} from './fixtures/store-file-ports.d.mts';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

// Actual Store, semantic alias, physical object and OS FileHandle. Only the
// selected original semantic FD's stat/close failures are injected.
async function fixture(t: TestContext, {closeFailures = 0, primary, pause = false, falseClose = false}: {closeFailures?: number; primary?: unknown; pause?: boolean; falseClose?: boolean} = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-semantic-custody-'));
  const digest = (value: string | Buffer) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
  const store = await openCombinedWorkspaceContent({directory, capacityBytes: 1024 * 1024,
    maxObjectBytes: 4096, maxObjects: 16, maxContractNodes: 4096, maxContractDepth: 64});
  const originals = ['retention_contract', 'metadata_retention_policy', 'clock_contract', 'data_policy']
    .map(kind => {
      const wire = JSON.stringify({original: kind});
      return {kind, cid: digest(wire), wire};
    });
  for (const original of originals) await store.putSemantic(original.wire, original.cid);
  const path = join(directory, 'publication', 'contracts', originals[0].cid.slice(7) + '.json');
  const originalBytes = await readFile(path);
  const entered = Promise.withResolvers<void>(), proceed = Promise.withResolvers<void>();
  if (!pause) proceed.resolve();
  let original: FixtureFile | undefined, nativeClose: FixtureFile['close'] | undefined, attempts = 0, stats = 0, streams = 0, streamCloses = 0, opens = 0;
  let allowClose = false, caught: FixtureFailureFields | undefined, passed = false;
  const closeFailure = Object.assign(new Error('OriginalSemanticClosePending'), {code: 'EIO'});
  const open = fs.open;
  const mock = t.mock.method(fs, 'open', async (...args: Parameters<typeof open>) => {
    const opened = await open(...args);
    if (args[0] !== path) return opened;
    const handle = opened as FixtureFile;
    opens++;
    assert.equal(original, undefined, 'the semantic reader must retain its one original FD');
    original = handle;
    nativeClose = handle.close;
    const stream = handle.createReadStream;
    handle.createReadStream = function(this: FixtureFile, options?: Parameters<FileHandle['createReadStream']>[0]) {
      streams++;
      return Reflect.apply(stream, this, [options]);
    };
    handle.close = function(this: FixtureFile, ...closeArgs: Parameters<FileHandle['close']>) {
      // This notification is the ReadStream observing the same FileHandle close.
      if (new Error().stack!.split('\n')[2]?.includes('node:internal/fs/streams:')) {
        streamCloses++;
        return Reflect.apply(nativeClose!, this, closeArgs);
      }
      attempts++;
      if (!allowClose && attempts <= closeFailures) {
        return falseClose ? Promise.resolve(false) : Promise.reject(closeFailure);
      }
      return Reflect.apply(nativeClose!, this, closeArgs);
    };
    const stat = handle.stat;
    handle.stat = function(this: FixtureFile, ...statArgs: Parameters<FileHandle['stat']>) {
      stats++;
      entered.resolve();
      return proceed.promise.then(() => {
        if (primary !== undefined) throw primary;
        return Reflect.apply(stat, this, statArgs);
      });
    } as FileHandle['stat'];
    return opened;
  });
  syncBuiltinESMExports();
  t.after(async () => {
    mock.mock.restore();
    syncBuiltinESMExports();
    proceed.resolve();
    allowClose = true;
    const cleanup = caught?.cleanupHandle;
    if (cleanup?.status().pending) await cleanup.retry();
    if ((original?.fd as number) >= 0) await Reflect.apply(nativeClose!, original, []);
    if (!store.status().closed) await store.close();
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Preserved semantic custody failure: ${directory}`);
  });
  return {store, path, originalBytes, closeFailure, entered, proceed,
    counts: () => ({attempts, stats, streams, opens}), fd: () => original?.fd,
    streamCloses: () => streamCloses,
    async read() {
      try { return await store.confirmModelRawCaptureOriginals(originals, store.storeAuthorityCid); }
      catch (error) { caught = error as FixtureFailureFields; throw error; }
    },
    pass() { passed = true; }};
}

test('semantic FD close failure blocks Store release until the same close-only retry succeeds', async t => {
  const f = await fixture(t, {closeFailures: 4});
  let failure: FixtureCleanupFailure | undefined;
  await assert.rejects(f.read(), error => { failure = error as FixtureCleanupFailure; return error === f.closeFailure; });
  assert((f.fd() as number) >= 0);
  await assert.rejects(f.store.closeContentStore(), error => error === f.closeFailure);
  assert.equal(f.store.status().closed, false);
  const cleanup = failure!.cleanupHandle;
  assert.equal(cleanup.status().pending, true);
  const before = f.counts();
  const one = cleanup.retry();
  assert.strictEqual(cleanup.retry(), one);
  await assert.rejects(one, error => error === f.closeFailure);
  assert.equal(cleanup.status().pending, true);
  await assert.rejects(f.store.closeContentStore(), error => error === f.closeFailure);
  await cleanup.retry();
  assert.equal(cleanup.status().pending, false);
  assert.equal(f.fd(), -1);
  assert.deepEqual(f.counts(), {...before, attempts: 5});
  assert.equal(f.streamCloses(), 1, 'one original ReadStream receives its native close notification');
  await cleanup.retry();
  assert.equal(f.counts().attempts, 5, 'confirmed physical close is not repeated');
  assert.deepEqual(await readFile(f.path), f.originalBytes);
  assert.equal(await f.store.close(), true);
  f.pass();
});

for (const frozen of [false, true]) {
  test(`semantic read failure ${frozen ? 'frozen cause' : 'primary'} survives original FD close failure`, async t => {
    const primary = new Error('OriginalSemanticReadFailure');
    if (frozen) Object.freeze(primary);
    const f = await fixture(t, {closeFailures: 2, primary});
    let failure: FixtureCleanupFailure | undefined;
    await assert.rejects(f.read(), error => {
      failure = error as FixtureCleanupFailure;
      return frozen ? (error as FixtureFailureFields).cause === primary : error === primary;
    });
    assert.equal(failure!.cleanupError, f.closeFailure);
    assert.equal(failure!.cleanupHandle.status().pending, true);
    assert.equal(f.counts().streams, 0);
    await assert.rejects(f.store.closeContentStore(), error => error === f.closeFailure);
    await failure!.cleanupHandle.retry();
    assert.equal(f.fd(), -1);
    assert.deepEqual(await readFile(f.path), f.originalBytes);
    assert.equal(await f.store.close(), true);
    f.pass();
  });
}

test('semantic read keeps the Store live during the original asynchronous FD operation', async t => {
  const f = await fixture(t, {pause: true});
  const reading = f.read();
  await f.entered.promise;
  try {
    await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  } finally { f.proceed.resolve(); }
  const result = await reading;
  assert.equal(result, true);
  assert.deepEqual(await readFile(f.path), f.originalBytes);
  assert.equal(f.fd(), -1);
  assert.equal(await f.store.close(), true);
  f.pass();
});

test('unacquired semantic FD leaves no reader custody and closed Store refuses new IO', async t => {
  const f = await fixture(t);
  await unlink(f.path);
  await assert.rejects(f.read(), {code: 'PublicationContractMissing'});
  assert.equal(f.fd(), undefined);
  assert.equal(await f.store.closeContentStore(), true);
  await assert.rejects(f.read(), {code: 'PublicationStoreClosed'});
  assert.equal(f.fd(), undefined);
  f.pass();
});

test('false semantic close retains the original FD and Store custody', async t => {
  const f = await fixture(t, {closeFailures: 2, falseClose: true});
  let failure: FixtureCleanupFailure | undefined;
  await assert.rejects(f.read(), error => {
    failure = error as FixtureCleanupFailure;
    return (error as FixtureFailureFields).code === 'PublicationSemanticReaderCleanupPending';
  });
  assert((f.fd() as number) >= 0);
  await assert.rejects(f.store.closeContentStore(), {code: 'PublicationSemanticReaderCleanupPending'});
  await failure!.cleanupHandle.retry();
  assert.equal(f.fd(), -1);
  assert.equal(await f.store.close(), true);
  f.pass();
});
