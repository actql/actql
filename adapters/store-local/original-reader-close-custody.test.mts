import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import fs, {lstat, mkdtemp, open, readFile, rm, stat, unlink, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {createHash} from 'node:crypto';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import type {FileHandle} from 'node:fs/promises';
import type {FixtureCleanup, FixtureCleanupFailure, FixtureFailureFields, FixtureFile, FixtureReadArguments} from './fixtures/store-file-ports.d.mts';
import {assertStoreOwnerHeld} from './fixtures/publication-owner-lock.fixture.mjs';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

type Store = Awaited<ReturnType<typeof openCombinedWorkspaceContent>>;
type PreparedWriter = ReturnType<Store['createPreparedObjectWriter']>;
const digest = (value: string | Uint8Array) => `sha256:${createHash('sha256').update(value).digest('hex')}`;

async function fixture(t: TestContext, {closeFailures = 1, consumerFailure, openFailure}: {closeFailures?: number; consumerFailure?: unknown; openFailure?: unknown} = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-original-reader-'));
  const originalOpen = fs.open;
  const holdingCid = digest('original reader holding');
  const bytes = Buffer.from('original');
  const cid = digest(bytes);
  const path = join(directory, 'publication', 'objects', cid.slice(7));
  const closeFailure = Object.assign(new Error('OriginalFdClosePending'), {code: 'EIO'});
  let store: Store | undefined, writer: PreparedWriter | undefined,
    preparation: Awaited<ReturnType<PreparedWriter['seal']>>['prepared'] | undefined,
    original: FileHandle | undefined, failure: FixtureFailureFields | undefined;
  let attempts = 0, published = 0, opens = 0;
  let allowClose = false, retiring = false, committed = false;
  t.after(async () => {
    fs.open = originalOpen;
    syncBuiltinESMExports();
    allowClose = true;
    if (failure?.cleanupHandle?.status().pending) await failure!.cleanupHandle.retry();
    else if ((original?.fd as number) >= 0) await original!.close();
    if (store !== undefined && !store.status().closed) {
      if (committed) assert.equal((await store!.retirePhysicalHolding(holdingCid)).cleanup!.status().pending, false);
      else if (preparation !== undefined) await preparation.release();
      else await writer?.cancel();
      assert.equal(await store.close(), true);
    }
    await rm(directory, {recursive: true});
  });
  store = await openCombinedWorkspaceContent({
    directory, capacityBytes: 1024 * 1024, maxObjectBytes: 4096, maxObjects: 16,
    maxContractNodes: 4096, maxContractDepth: 64,
  });
  writer = store.createPreparedObjectWriter(bytes.length);
  await writer.append(bytes);
  preparation = (await writer.seal(cid)).prepared;
  await store.commitPhysicalHolding({
    version: 'actql-local-physical-holding/0.1', namespace: 'content',
    holding_cid: holdingCid, manifest_cid: digest('original reader manifest'),
    objects: [{cid, byte_count: bytes.length}],
  }, [preparation]);
  committed = true;
  fs.open = async (...args) => {
    // The verifier uses O_NONBLOCK. Retirement owns its separate descriptor.
    if (retiring || args[0] !== path || args[1] !== (constants.O_RDONLY | constants.O_NOFOLLOW)) {
      return originalOpen(...args);
    }
    opens++;
    if (openFailure !== undefined) throw openFailure;
    assert.equal(original, undefined, 'the original reader may acquire only one FD');
    original = await originalOpen(...args);
    const close = original.close;
    original.close = function() {
      attempts++;
      if (!allowClose && attempts <= closeFailures) return Promise.reject(closeFailure);
      return Reflect.apply(close, this, []);
    };
    return original;
  };
  syncBuiltinESMExports();
  return {store, bytes, path, closeFailure, fd: () => original?.fd,
    attempts: () => attempts, published: () => published, opens: () => opens,
    async consume() {
      try {
        const result = await store!.consumePhysicalHolding(holdingCid, 0, async chunk => {
          assert.deepEqual(chunk, bytes);
          if (consumerFailure !== undefined) throw consumerFailure;
        });
        published++;
        return result;
      } catch (error) { failure = error as FixtureCleanupFailure; throw error; }
    },
    async retire() {
      retiring = true;
      try { return (await store!.retirePhysicalHolding(holdingCid)).cleanup!.status(); }
      finally { retiring = false; }
    },
  };
}

test('original FD close failure retains reader and byte custody through failed retry', async t => {
  const f = await fixture(t, {closeFailures: 2});
  let failure: FixtureCleanupFailure | undefined;
  await assert.rejects(f.consume(), error => { failure = error as FixtureCleanupFailure; return error === f.closeFailure; });
  const handle = failure!.cleanupHandle;
  assert.equal(handle.status().pending, true);
  assert((f.fd() as number) >= 0);
  await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  assert.equal(f.published(), 0);
  assert.equal((await f.retire()).pending, true);
  assert.equal(f.store.status().storedBytes, f.bytes.length);
  assert.equal((await lstat(f.path)).size, f.bytes.length);
  const one = handle.retry(), same = handle.retry();
  assert.equal(one, same, 'concurrent retry borrows the same original close flight');
  await assert.rejects(one, error => error === f.closeFailure);
  assert.equal(f.attempts(), 2);
  assert.equal(handle.status().pending, true);
  await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  assert.equal((await f.retire()).pending, true);
  await handle.retry();
  assert.equal(handle.status().pending, false);
  assert.equal(f.fd(), -1);
  assert.equal(f.opens(), 1, 'cleanup never reopens by path');
  assert.equal((await f.retire()).pending, false);
  assert.equal(f.store.status().storedBytes, 0);
  await assert.rejects(lstat(f.path), {code: 'ENOENT'});
  await handle.retry();
  assert.equal(f.attempts(), 3, 'confirmed close is not repeated');
});

test('consumer failure remains primary while original FD cleanup is pending', async t => {
  const primary = new Error('OriginalConsumerFailure');
  const f = await fixture(t, {consumerFailure: primary});
  await assert.rejects(f.consume(), error => error === primary);
  assert.equal((primary as FixtureFailureFields).cleanupError, f.closeFailure);
  assert.equal((primary as FixtureFailureFields).cleanupHandle!.status().pending, true);
  assert.equal(f.published(), 0);
  await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  await (primary as FixtureFailureFields).cleanupHandle!.retry();
  assert.equal(f.fd(), -1);
  assert.equal((await f.retire()).pending, false);
});

test('frozen consumer failure is preserved as cause with original FD cleanup', async t => {
  const primary = Object.freeze(new Error('OriginalFrozenFailure'));
  const f = await fixture(t, {consumerFailure: primary});
  let failure: FixtureCleanupFailure | undefined;
  await assert.rejects(f.consume(), error => { failure = error as FixtureCleanupFailure; return (error as FixtureFailureFields).cause === primary; });
  await failure!.cleanupHandle.retry();
  assert.equal(f.fd(), -1);
  assert.equal(f.published(), 0);
});

test('confirmed original close releases the same reader once', async t => {
  const f = await fixture(t, {closeFailures: 0});
  const result = await f.consume();
  assert.equal(result.bytes, f.bytes.length);
  assert.equal(f.fd(), -1);
  assert.equal(f.attempts(), 1);
  assert.equal(f.published(), 1);
  assert.equal((await f.retire()).pending, false);
});

test('open rejection before allocation releases only its unacquired reader', async t => {
  const primary = new Error('OriginalOpenFailure');
  const f = await fixture(t, {openFailure: primary});
  await assert.rejects(f.consume(), error => error === primary);
  assert.equal(f.attempts(), 0);
  assert.equal(f.fd(), undefined);
  assert.equal((await f.retire()).pending, false);
  assert.equal((primary as FixtureFailureFields).cleanupHandle, undefined);
  assert.equal(f.published(), 0);
});

test('actual encrypted Store read blocks retirement and close until original FD retry succeeds', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-store-failed-close-'));
  const digest = (value: string | Uint8Array) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
  const store = await openCombinedWorkspaceContent({
    directory, capacityBytes: 1024 * 1024,
    maxObjectBytes: 4096, maxObjects: 16, maxContractNodes: 4096, maxContractDepth: 64,
  }, {privateEvidence: true});
  const semanticCid = digest('original failed-close semantic record');
  const holdingCid = digest('original failed-close physical holding');
  const prepared = await store.preparePrivateEvidence('model_invocation_evidence', 'abc', semanticCid);
  assert.equal(prepared.bytes, 132, 'independent three-byte AES-GCM envelope size');
  await store.commitPhysicalHolding({
    version: 'actql-local-physical-holding/0.1', namespace: 'publication-private',
    holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: prepared.physicalCid, byte_count: 132}],
  }, [prepared.prepared]);
  const objectPath = join(directory, 'publication', 'objects', prepared.physicalCid.slice(7));
  const probe = await open(objectPath, 'r');
  const prototype = Object.getPrototypeOf(probe) as Pick<FileHandle, 'read'>;
  const read = prototype.read;
  await probe.close();
  let original: FileHandle | undefined, closeAttempts = 0, captures = 0;
  const closeFailure = Object.assign(new Error('ActualOriginalFdClosePending'), {code: 'EIO'}) as Error & FixtureFailureFields;
  prototype.read = (function(this: FileHandle, ...args: FixtureReadArguments) {
    // inspectPhysicalHolding first verifies the object through verifyObject.
    // This finite hunk targets the later actual consumeObject FD, not that
    // separate metadata/verification close obligation.
    if (!new Error().stack!.includes('at consumeObject ')) {
      return Reflect.apply(read, this, args);
    }
    captures++;
    original = this;
    const close = this.close;
    this.close = function() {
      closeAttempts++;
      if (closeAttempts <= 2) return Promise.reject(closeFailure);
      return Reflect.apply(close, this, []);
    };
    return Reflect.apply(read, this, args);
  }) as FileHandle['read'];
  t.after(async () => {
    prototype.read = read;
    // Failed test teardown never leaves its original FD/Store lock behind.
    if (closeFailure.cleanupHandle?.status().pending) {
      closeAttempts = 2;
      await closeFailure.cleanupHandle.retry();
    } else if ((original?.fd as number) >= 0) {
      closeAttempts = 2;
      await original!.close();
    }
    if (!store.status().closed) {
      await store!.retirePhysicalHolding(holdingCid);
      await store.close();
    }
    await rm(directory, {recursive: true});
  });
  await assert.rejects(store.readPrivateEvidence('model_invocation_evidence', semanticCid, holdingCid),
    error => error === closeFailure);
  prototype.read = read;
  assert.equal(captures, 1);
  assert((original as FileHandle | undefined)!.fd >= 0);
  assert.equal(closeAttempts, 1);
  assert.equal(closeFailure.cleanupHandle!.status().pending, true);
  assert.equal(store.status().storedBytes, 132);
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  const retirement = await store!.retirePhysicalHolding(holdingCid);
  assert.equal(retirement.deleted, false, JSON.stringify({retirement, closeAttempts, fd: (original as FileHandle | undefined)!.fd}));
  assert.equal(retirement.cleanup!.status().pending, true);
  assert.equal((await lstat(objectPath)).size, 132);
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  const cleanup = closeFailure.cleanupHandle!;
  await assert.rejects(cleanup.retry(), error => error === closeFailure);
  assert.equal(cleanup.status().pending, true);
  assert.equal(store.status().storedBytes, 132);
  await cleanup.retry();
  assert.equal((original as FileHandle | undefined)!.fd, -1);
  assert.equal(cleanup.status().pending, false);
  assert.equal((await store!.retirePhysicalHolding(holdingCid)).deleted, true);
  assert.equal(store.status().storedBytes, 0);
  await store.close();
  // Node's FileHandle close event can invoke the stream's idempotent close
  // callback too. Count no additional invocation from OUR settled retry.
  const completedCloseCalls = closeAttempts;
  await cleanup.retry();
  assert.equal(closeAttempts, completedCloseCalls);
});


async function privateContentFixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-private-reader-'));
  const store = await openCombinedWorkspaceContent({directory: root, capacityBytes: 65536,
    maxObjectBytes: 8192, maxObjects: 8, maxContractNodes: 256, maxContractDepth: 16},
  {privateEvidence: true});
  t.after(async () => {
    await store.close();
    await rm(root, {recursive: true});
  });
  return {store, directory: join(root, 'publication')};
}

async function privateReadFixture(t: TestContext) {
  const {store, directory} = await privateContentFixture(t);
  const wire = '{"private":"selected-evidence-body"}';
  const semanticCid = digest('selected-private-evidence');
  const holdingCid = digest('selected-private-evidence-holding');
  const prepared = await store.preparePrivateEvidence('effect_preview', wire, semanticCid);
  await store.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1',
    namespace: 'publication-private', holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: prepared.physicalCid, byte_count: prepared.bytes}]}, [prepared.prepared]);
  return {store, directory, wire, semanticCid, holdingCid, prepared,
    payloadPath: join(directory, 'objects', prepared.physicalCid.slice(7)),
    holdingPath: join(directory, 'physical-holdings', holdingCid.slice(7) + '.json')};
}

test('private evidence selected read acquires one holding and ciphertext and rechecks the next operation', async t => {
  const f = await privateReadFixture(t);
  const original = await readFile(f.payloadPath), actualOpen = fs.open;
  let payloadOpens = 0, holdingOpens = 0, payloadBytes = 0;
  t.mock.method(fs, 'open', async function(this: typeof fs, path: Parameters<typeof fs["open"]>[0], ...args: unknown[]) {
    const handle = await Reflect.apply(actualOpen, this, [path, ...args]);
    if (String(path) === f.holdingPath) holdingOpens++;
    if (String(path) === f.payloadPath) {
      payloadOpens++;
      const read = handle.read;
      t.mock.method(handle, 'read', async function(this: FileHandle, ...parameters: unknown[]) {
        const result = await Reflect.apply(read, this, parameters);
        payloadBytes += (result as {bytesRead: number}).bytesRead;
        return result;
      });
    }
    return handle;
  });
  syncBuiltinESMExports();
  try {
    assert.deepEqual(await f.store.readPrivateEvidence('effect_preview', f.semanticCid, f.holdingCid), Buffer.from(f.wire));
    assert.equal(payloadOpens, 1, 'one selected ciphertext FD, not inspect/inspect/consume');
    assert.equal(holdingOpens, 1, 'one selected immutable holding body in this private operation');
    assert.equal(payloadBytes, original.byteLength, 'one full ciphertext hash/transfer');
    const changed = Buffer.from(original); changed[0] ^= 1;
    await writeFile(f.payloadPath, changed);
    await assert.rejects(f.store.readPrivateEvidence('effect_preview', f.semanticCid, f.holdingCid),
      {code: 'PublicationObjectCorrupt'});
    assert.equal(payloadOpens, 2, 'a new operation reacquires its own payload rather than retaining an admission');
    assert.equal(holdingOpens, 2);
  } finally {t.mock.restoreAll(); syncBuiltinESMExports();}
});

test('private evidence selected read retains its consuming FD through failed close and retirement', async t => {
  const f = await privateReadFixture(t), actualOpen = fs.open;
  let allowClose = false, opens = 0, closes = 0, failure!: FixtureCleanupFailure;
  t.mock.method(fs, 'open', async function(this: typeof fs, path: Parameters<typeof fs["open"]>[0], ...args: unknown[]) {
    const handle = await Reflect.apply(actualOpen, this, [path, ...args]);
    if (String(path) === f.payloadPath) {
      opens++;
      const close = handle.close;
      t.mock.method(handle, 'close', async function(this: FileHandle, ...parameters: unknown[]) {
        closes++;
        if (!allowClose) return false;
        return Reflect.apply(close, this, parameters);
      });
    }
    return handle;
  });
  syncBuiltinESMExports();
  try {
    await assert.rejects(f.store.readPrivateEvidence('effect_preview', f.semanticCid, f.holdingCid), error => {
      failure = error as FixtureCleanupFailure;
      return (error as FixtureFailureFields).cleanupPending === true && (error as {cleanupHandle: FixtureCleanup}).cleanupHandle.status().pending === true;
    });
    assert.equal(opens, 1);
    const retiring = await f.store.retirePhysicalHolding(f.holdingCid);
    assert.equal(retiring.cleanup!.status().pending, true);
    assert.equal((await stat(f.payloadPath)).size, f.prepared.bytes);
    await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
    await assert.rejects(failure.cleanupHandle.retry(), {code: 'PublicationStoreCleanupPending'});
    assert.equal(failure.cleanupHandle.status().pending, true, 'false close is not ACK');
    allowClose = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(opens, 1, 'close-only retries keep the same original FD');
    assert.equal(closes, 3);
    await retiring.cleanup!.retry();
    assert.equal(retiring.cleanup!.status().pending, false);
    assert.equal(f.store.status().storedBytes, 0);
    await assert.rejects(stat(f.payloadPath), {code: 'ENOENT'});
  } finally {
    allowClose = true;
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    t.mock.restoreAll(); syncBuiltinESMExports();
  }
});

test('private evidence selected extent and missing payload keep their original refusals', async t => {
  const f = await privateReadFixture(t);
  const bytes = await readFile(f.holdingPath), record = JSON.parse(bytes.toString('utf8'));
  try {
    for (const delta of [-1, 1]) {
      await writeFile(f.holdingPath, JSON.stringify({...record,
        objects: record.objects.map((object: {byte_count: number}) => ({...object, byte_count: object.byte_count + delta}))}));
      await assert.rejects(f.store.readPrivateEvidence('effect_preview', f.semanticCid, f.holdingCid),
        {code: 'InvalidPublicationPhysicalHoldingStore'});
    }
  } finally {await writeFile(f.holdingPath, bytes);}
  await unlink(f.payloadPath);
  await assert.rejects(f.store.readPrivateEvidence('effect_preview', f.semanticCid, f.holdingCid),
    {code: 'PublicationObjectMissing'});
  assert.deepEqual(await readFile(f.holdingPath), bytes,
    'A selected unavailable payload never repairs or retires its original ownership');
});

test('private evidence confirmation reuses its one operation read before the real directory ACK', async t => {
  const f = await privateReadFixture(t);
  const actualOpen = fs.open;
  const counts = {payloads: 0, holdings: 0, directoryAcks: 0};
  t.mock.method(fs, 'open', async (...args: Parameters<typeof actualOpen>) => {
    const handle = await actualOpen(...args);
    const [path] = args;
    if (path === f.payloadPath) counts.payloads++;
    if (path === f.holdingPath) counts.holdings++;
    if (path === join(f.directory, 'physical-holdings')) {
      const sync = handle.sync.bind(handle);
      t.mock.method(handle, 'sync', async () => {
        await sync();
        counts.directoryAcks++;
      });
    }
    return handle;
  });
  syncBuiltinESMExports();
  try {
    const binding = {name: 'effect_preview', semanticCid: f.semanticCid,
      holdingCid: f.holdingCid, wire: f.wire};
    const confirmed = f.store.confirmPrivateEvidence(binding);
    binding.wire = '{"later":"not the submitted body"}';
    const record = await confirmed;
    assert.equal(record!.holding_cid, f.holdingCid);
    assert.equal(counts.payloads, 1);
    assert.equal(counts.holdings, 1);
    assert.equal(counts.directoryAcks, 1, 'Readable bytes are not a durable confirmation');
    await f.store.confirmPrivateEvidence({...binding, wire: f.wire});
    assert.equal(counts.payloads, 2, 'A new confirmation reacquires its own original');
    assert.equal(counts.holdings, 2);
    assert.equal(counts.directoryAcks, 2);
  } finally {t.mock.restoreAll(); syncBuiltinESMExports();}
});

test('private confirmation keeps the existing reader and retirement scope through its real directory ACK', async t => {
  const f = await privateReadFixture(t), actualOpen = fs.open;
  let reached!: () => void, resume!: () => void;
  const atSync = new Promise<void>(resolve => {reached = resolve;});
  const paused = new Promise<void>(resolve => {resume = resolve;});
  let block = true, pending;
  t.mock.method(fs, 'open', async function(this: typeof fs, path: Parameters<typeof fs["open"]>[0], ...args: unknown[]) {
    const handle = await Reflect.apply(actualOpen, this, [path, ...args]);
    if (String(path) === join(f.directory, 'physical-holdings')) {
      const sync = handle.sync;
      t.mock.method(handle, 'sync', async function(this: FileHandle, ...parameters: unknown[]) {
        if (block) {block = false; reached(); await paused;}
        return Reflect.apply(sync, this, parameters);
      });
    }
    return handle;
  });
  syncBuiltinESMExports();
  try {
    pending = f.store.confirmPrivateEvidence({name: 'effect_preview', semanticCid: f.semanticCid,
      holdingCid: f.holdingCid, wire: f.wire});
    await atSync;
    await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
    let retired = false;
    const retirement = f.store.retirePhysicalHolding(f.holdingCid).then(value => {retired = true; return value;});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(retired, false, 'The same retention queue excludes retirement before confirmation ACK');
    assert.equal((await stat(f.payloadPath)).size, f.prepared.bytes);
    resume();
    assert.equal((await pending)!.holding_cid, f.holdingCid);
    const result = await retirement;
    if (result.cleanup!.status().pending) await result.cleanup!.retry();
    assert.equal(result.cleanup!.status().pending, false);
    assert.equal(f.store.status().storedBytes, 0);
  } finally {
    resume();
    if (pending !== undefined) await pending.catch(() => {});
    t.mock.restoreAll(); syncBuiltinESMExports();
  }
});

for (const raw of [false, true]) {
test(`private confirmation retains a failed original directory close (${raw ? 'raw' : 'single'})`, async t => {
  let f, binding;
  if (!raw) {
    f = await privateReadFixture(t);
    binding = {name: 'effect_preview', semanticCid: f.semanticCid, holdingCid: f.holdingCid, wire: f.wire};
  } else {
    f = await privateContentFixture(t);
    const bytes = Uint8Array.of(0, 255, 97);
    binding = {semanticCid: digest('pending raw directory envelope'), holdingCid: digest('pending raw directory holding'),
      wire: '{"descriptor":"same original"}', contentCid: digest(bytes), byteCount: bytes.byteLength};
    const prepared = await f.store.prepareModelRawEvidence(binding, bytes);
    await f.store.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1', namespace: 'publication-private',
      holding_cid: binding.holdingCid, manifest_cid: binding.semanticCid,
      objects: prepared.map(value => ({cid: value.physicalCid, byte_count: value.bytes}))}, prepared.map(value => value.prepared));
  }
  const actualOpen = fs.open;
  let allowClose = false, opens = 0, syncs = 0, closes = 0, failure!: FixtureCleanupFailure;
  t.mock.method(fs, 'open', async function(this: typeof fs, path: Parameters<typeof fs["open"]>[0], ...args: unknown[]) {
    const handle = await Reflect.apply(actualOpen, this, [path, ...args]);
    if (String(path) === join(f.directory, 'physical-holdings')) {
      opens++;
      const sync = handle.sync, close = handle.close;
      t.mock.method(handle, 'sync', async function(this: FileHandle, ...parameters: unknown[]) {
        syncs++;
        return Reflect.apply(sync, this, parameters);
      });
      t.mock.method(handle, 'close', async function(this: FileHandle, ...parameters: unknown[]) {
        closes++;
        if (!allowClose) return false;
        return Reflect.apply(close, this, parameters);
      });
    }
    return handle;
  });
  syncBuiltinESMExports();
  try {
    await assert.rejects(raw ? f.store.confirmModelRawEvidence(binding) : f.store.confirmPrivateEvidence(binding), error => {
      failure = error as FixtureCleanupFailure;
      return (error as {cleanupHandle: FixtureCleanup}).cleanupHandle?.status().pending === true;
    });
    assert.equal(opens, 1); assert.equal(syncs, 1);
    const beforeClose = {opens, syncs, closes};
    await assert.rejects(f.store.closeContentStore(), {code: 'PublicationDirectorySyncCleanupPending'});
    assert.deepEqual({opens, syncs, closes}, {...beforeClose, closes: beforeClose.closes + 1},
      'Close retries only the original directory descriptor');
    assert.equal(f.store.status().closed, false);
    assertStoreOwnerHeld(f.directory);
    const retirement = await f.store.retirePhysicalHolding(binding.holdingCid);
    assert.equal(retirement.cleanup!.status().pending, true);
    const before = closes;
    allowClose = true;
    const first = failure.cleanupHandle.retry(), second = failure.cleanupHandle.retry();
    assert.strictEqual(first, second, 'Same retained child cleanup is single-flight');
    assert.equal((await first).pending, false);
    assert.equal(closes, before + 1);
    assert.equal(opens, 1); assert.equal(syncs, 1, 'Cleanup does not reopen, resync, reread or return a saved observation');
    await retirement.cleanup!.retry();
    assert.equal(retirement.cleanup!.status().pending, false);
    assert.equal(f.store.status().storedBytes, 0);
    await f.store.close();
  } finally {
    allowClose = true;
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    t.mock.restoreAll(); syncBuiltinESMExports();
  }
});
}

for (const existing of [false, true]) {
test(`holding commit retains its original failed directory close after reconciliation (${existing ? 'existing' : 'new'})`, async t => {
  let f, record, prepared: Awaited<ReturnType<Store['preparePrivateEvidence']>>['prepared'][];
  if (existing) {
    f = await privateReadFixture(t);
    record = (await f.store.inspectPhysicalHolding(f.holdingCid))!;
    prepared = [];
  } else {
    f = {...await privateContentFixture(t), semanticCid: digest('new original holding close'),
      holdingCid: digest('new holding close custody'), wire: '{"private":"new holding"}'};
    const payload = await f.store.preparePrivateEvidence('effect_preview', f.wire, f.semanticCid);
    prepared = [payload.prepared];
    record = {version: 'actql-local-physical-holding/0.1', namespace: 'publication-private',
      holding_cid: f.holdingCid, manifest_cid: f.semanticCid,
      objects: [{cid: payload.physicalCid, byte_count: payload.bytes}]};
  }
  const actualOpen = fs.open;
  let original: FixtureFile | undefined, allowClose = false, opens = 0, syncs = 0, originalCloses = 0, failure!: FixtureCleanupFailure;
  t.mock.method(fs, 'open', async function(this: typeof fs, path: Parameters<typeof fs["open"]>[0], ...args: unknown[]) {
    const handle = await Reflect.apply(actualOpen, this, [path, ...args]);
    if (String(path) === join(f.directory, 'physical-holdings')) {
      opens++;
      const sync = handle.sync;
      t.mock.method(handle, 'sync', async function(this: FileHandle, ...parameters: unknown[]) {
        syncs++; return Reflect.apply(sync, this, parameters);
      });
      if (original === undefined) {
        original = handle;
        const close = handle.close;
        t.mock.method(handle, 'close', async function(this: FileHandle, ...parameters: unknown[]) {
          assert.equal(this, original); originalCloses++;
          if (!allowClose) return false;
          return Reflect.apply(close, this, parameters);
        });
      }
    }
    return handle;
  });
  syncBuiltinESMExports();
  try {
    await assert.rejects(f.store.commitPhysicalHolding(record, prepared), error => {
      failure = error as FixtureCleanupFailure; return (error as {cleanupHandle: FixtureCleanup}).cleanupHandle?.status().pending === true;
    });
    assert.equal(opens, 1); assert.equal(syncs, 1);
    assert.deepEqual(await f.store.confirmPrivateEvidence({name: 'effect_preview', semanticCid: f.semanticCid,
      holdingCid: f.holdingCid, wire: f.wire}), record);
    assert.equal(prepared.every(handle => handle.status().pending === false), true);
    const beforeClose = {opens, syncs, originalCloses};
    await assert.rejects(f.store.closeContentStore(), {code: 'PublicationDirectorySyncCleanupPending'});
    assert.deepEqual({opens, syncs, originalCloses}, {...beforeClose, originalCloses: beforeClose.originalCloses + 1},
      'Close retries only the original directory descriptor');
    assert.equal(f.store.status().closed, false);
    assertStoreOwnerHeld(f.directory);
    const retirement = await f.store.retirePhysicalHolding(f.holdingCid);
    assert.equal(retirement.cleanup!.status().pending, true);
    const before = {opens, syncs, closes: originalCloses};
    allowClose = true;
    const first = failure.cleanupHandle.retry(), second = failure.cleanupHandle.retry();
    assert.strictEqual(first, second);
    assert.equal((await first).pending, false);
    assert.equal(originalCloses, before.closes + 1);
    assert.equal(opens, before.opens); assert.equal(syncs, before.syncs);
    await retirement.cleanup!.retry();
    assert.equal(retirement.cleanup!.status().pending, false);
    assert.equal(f.store.status().storedBytes, 0);
    await f.store.close();
  } finally {
    allowClose = true;
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    t.mock.restoreAll(); syncBuiltinESMExports();
  }
});
}
