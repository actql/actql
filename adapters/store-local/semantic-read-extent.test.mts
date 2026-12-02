import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import {constants} from 'node:fs';
import {link, mkdtemp, open, rm, writeFile} from 'node:fs/promises';
import type {FileHandle} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {Readable} from 'node:stream';
import test, {type TestContext} from 'node:test';
import {createPublicationSemanticReader} from './publication-semantic-reader.mjs';
import type {SemanticReader} from './publication-object-verifier.mjs';
import type {FixtureFailureFields, FixtureFile} from './fixtures/store-file-ports.d.mts';

type ExerciseOptions = Readonly<{original?: string; changed?: string; maximum?: number;
  injected?: readonly Buffer[]; closeFailure?: Error}>;

// Actual semantic Reader, hard link and OS descriptor. The scoped injections
// observe just its acquired descriptor and hash in this fresh fixture.
async function exercise(t: TestContext, {original = 'abcd', changed, maximum = 16384,
  injected, closeFailure}: ExerciseOptions = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-read-extent-'));
  const path = join(directory, 'contract');
  const object = join(directory, 'physical-object');
  await writeFile(path, original);
  await link(path, object);
  const probe = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  const prototype = Object.getPrototypeOf(probe) as Pick<FileHandle, 'stat'>;
  const stat = prototype.stat;
  await probe.close();
  const allocations: number[] = [];
  let stats = 0, streams = 0, objectPaths = 0, closes = 0, hashed = 0, passed = false;
  let allowClose = false, chunksSeen = 0;
  let handle: FixtureFile | undefined, nativeClose: FixtureFile['close'] | undefined;
  let result: Buffer | undefined, failure: FixtureFailureFields | undefined;
  const slow = Buffer.allocUnsafeSlow, createHash = crypto.createHash;
  const sourceStack = () => new Error().stack?.includes('readSemanticBytes') === true;
  Buffer.allocUnsafeSlow = (length: number) => {
    const bytes = slow(length);
    if (new Error().stack?.includes('internal/fs/streams')) allocations.push(length);
    return bytes;
  };
  crypto.createHash = function (this: unknown, ...args: Parameters<typeof createHash>) {
    const hash = Reflect.apply(createHash, this, args) as ReturnType<typeof createHash>;
    if (sourceStack()) {
      const update = hash.update;
      hash.update = (function (this: ReturnType<typeof createHash>, data: unknown, ...options: unknown[]) {
        assert.ok(Buffer.isBuffer(data));
        hashed += data.byteLength;
        return Reflect.apply(update, this, [data, ...options]);
      }) as typeof update;
    }
    return hash;
  };
  syncBuiltinESMExports();
  prototype.stat = (function (this: FixtureFile, ...args: Parameters<FileHandle['stat']>) {
    if (handle === undefined && sourceStack()) {
      handle = this;
      nativeClose = this.close;
      const stream = this.createReadStream;
      this.createReadStream = (options) => {
        streams++;
        if (injected === undefined) return Reflect.apply(stream, this, [options]);
        const yielded = (function* () {
          for (const chunk of injected) { chunksSeen++; yield chunk; }
        })();
        return Readable.from(yielded, {highWaterMark: 0}) as ReturnType<FileHandle['createReadStream']>;
      };
      this.close = (...closeArgs: Parameters<FileHandle['close']>) => {
        // Ignore Node ReadStream's close notification of the same handle.
        if (new Error().stack?.split('\n')[2]?.includes('node:internal/fs/streams:')) {
          return Reflect.apply(nativeClose!, this, closeArgs);
        }
        closes++;
        if (closeFailure !== undefined && !allowClose) return Promise.reject(closeFailure);
        return Reflect.apply(nativeClose!, this, closeArgs);
      };
    }
    if (handle !== this) return Reflect.apply(stat, this, args);
    const call = stats++;
    return (Reflect.apply(stat, this, args) as ReturnType<FileHandle['stat']>).then(async snapshot => {
      if (call === 0 && changed !== undefined) await writeFile(path, changed);
      return snapshot;
    });
  }) as FileHandle['stat'];
  const restore = () => {
    prototype.stat = stat;
    Buffer.allocUnsafeSlow = slow;
    crypto.createHash = createHash;
    syncBuiltinESMExports();
  };
  t.after(async () => {
    allowClose = true;
    if (failure?.cleanupHandle?.status().pending) await failure.cleanupHandle.retry();
    if (handle !== undefined && handle.fd >= 0) await Reflect.apply(nativeClose!, handle, []);
    if (passed) await rm(directory, {recursive: true, force: true});
    else t.diagnostic(`Preserved semantic read extent failure: ${directory}`);
  });
  const custody = new Set<SemanticReader>();
  const unexpected = () => assert.fail('Reader unexpectedly selected semantic or native admission');
  const reader = createPublicationSemanticReader({maxObjectBytes: maximum}, custody, 65536, {
    contractPath: () => path,
    objectPath: () => { objectPaths++; return object; },
    active() {}, currentDeliveryIndex: () => undefined,
    admitContract: unexpected, admitOriginalContract: unexpected,
    nativeContractRead: unexpected, parseContract: unexpected,
  });
  try { result = await reader.readSemanticBytes('original', false); }
  catch (error) { failure = error as FixtureFailureFields; }
  finally { restore(); }
  t.diagnostic(JSON.stringify({allocations, stats, streams, objectPaths, closes, hashed,
    returnedBytes: result?.byteLength ?? null, returnedBacking: result?.buffer.byteLength ?? null}));
  return {result, failure, allocations,
    counts: () => ({stats, streams, objectPaths, closes, hashed}),
    chunksSeen: () => chunksSeen, fd: () => handle?.fd,
    async retryClose() {
      allowClose = true;
      assert.ok(failure?.cleanupHandle);
      return failure.cleanupHandle.retry();
    },
    pass() {
      assert.equal(custody.size, 0);
      passed = true;
    }};
}

test('small semantic read bounds stream backing before allocation and returns exact dedicated bytes',
  async t => {
    const f = await exercise(t);
    assert.equal(f.failure, undefined);
    assert.ok(f.result);
    assert.equal(f.result.toString(), 'abcd');
    assert.ok(f.allocations.length > 0);
    assert.ok(f.allocations.every(size => size <= 4), 'original extent precedes allocator');
    assert.equal(f.result.byteOffset, 0);
    assert.equal(f.result.buffer.byteLength, 4);
    assert.deepEqual(f.counts(), {stats: 2, streams: 1, objectPaths: 1, closes: 1, hashed: 4});
    assert.equal(f.fd(), -1);
    f.pass();
  });

test('semantic reader refuses actual FD growth and truncation without returning partial bytes', async t => {
  for (const changed of ['abcdefghi', 'ab']) {
    const f = await exercise(t, {changed});
    assert.equal(f.failure?.code, 'PublicationContractCorrupt');
    assert.equal(f.result, undefined);
    assert.ok(f.allocations.every(size => size <= 4));
    assert.equal(f.counts().objectPaths, 1);
    assert.equal(f.counts().closes, 1);
    assert.equal(f.fd(), -1);
    f.pass();
  }
});

test('empty semantic bytes preserve stat identity and one content hash without stream allocation', async t => {
  const f = await exercise(t, {original: ''});
  assert.equal(f.failure, undefined);
  assert.ok(f.result);
  assert.equal(f.result.byteLength, 0);
  assert.deepEqual(f.allocations, []);
  assert.deepEqual(f.counts(), {stats: 2, streams: 0, objectPaths: 1, closes: 1, hashed: 0});
  assert.equal(f.fd(), -1);
  f.pass();
});

test('one-short semantic object refuses before data stream and physical verification', async t => {
  const f = await exercise(t, {maximum: 3});
  assert.equal(f.failure?.code, 'InvalidPublicationContractObject');
  assert.deepEqual(f.allocations, []);
  assert.deepEqual(f.counts(), {stats: 1, streams: 0, objectPaths: 0, closes: 1, hashed: 0});
  assert.equal(f.fd(), -1);
  f.pass();
});

test('injected overflow refuses before semantic hash or byte return', async t => {
  const f = await exercise(t, {injected: [Buffer.from('abcde')]});
  assert.equal(f.failure?.code, 'PublicationContractCorrupt');
  assert.equal(f.result, undefined);
  assert.equal(f.counts().hashed, 0);
  assert.equal(f.counts().objectPaths, 0);
  assert.equal(f.fd(), -1);
  f.pass();
});

test('semantic read accepts the independently bounded stable body', async t => {
  const f = await exercise(t, {maximum: 4, injected: [Buffer.from('ab'), Buffer.from('cd')]});
  assert.equal(f.failure, undefined);
  assert.ok(f.result);
  assert.equal(f.result.toString(), 'abcd');
  assert.equal(f.result.byteOffset, 0);
  assert.equal(f.result.buffer.byteLength, 4);
  assert.equal(f.chunksSeen(), 2);
  assert.deepEqual(f.counts(), {stats: 2, streams: 1, objectPaths: 1, closes: 1, hashed: 4});
  assert.equal(f.fd(), -1);
  f.pass();
});

test('semantic read refuses growth before retaining or hashing an oversized chunk', async t => {
  for (const maximum of [4, 10]) {
    const f = await exercise(t, {maximum, injected: [Buffer.from('abc'), Buffer.from('def'), Buffer.from('ghi')]});
    assert.equal(f.failure?.code, 'PublicationContractCorrupt');
    assert.equal(f.result, undefined);
    assert.deepEqual(f.counts(), {stats: 1, streams: 1, objectPaths: 0, closes: 1, hashed: 3});
    assert.equal(f.chunksSeen(), 2);
    assert.equal(f.fd(), -1);
    f.pass();
  }
});

test('semantic close failure remains failure rather than a completed read', async t => {
  const failure: Error & FixtureFailureFields = new Error('OriginalClosePending');
  const f = await exercise(t, {closeFailure: failure});
  assert.equal(f.failure, failure);
  assert.equal(f.result, undefined);
  assert.notEqual(f.fd(), -1);
  assert.equal(f.counts().closes, 1);
  assert.equal(failure.cleanupHandle?.status().pending, true);
  assert.equal((await f.retryClose()).pending, false);
  assert.equal(f.fd(), -1);
  assert.equal(f.counts().closes, 2);
  f.pass();
});
