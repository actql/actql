// The fixed installation key contract is a physical clamp, not a complete
// original Run bootstrap profile, original-state admission or send authority.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {chmod, mkdtemp, readFile, rename, rm, stat, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {openNodeEvidenceKey} from './fixtures/node-evidence-key.fixture.mjs';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';

const authority = 'sha256:' + 'a'.repeat(64);
const digest = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');

async function fixture(t, bytes) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-private-key-bound-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'private-evidence.key');
  const store = digest(JSON.stringify(['local', authority]));
  const base = store + digest(bytes);
  const binding = base + 'A' + digest('content-evidence-store:A:' + store + base);
  await writeFile(join(directory, 'private-evidence-binding'), binding, {mode: 0o600});
  await writeFile(path, bytes, {mode: 0o600});
  return {directory, path, reopen: () => openNodeEvidenceKey(directory, authority, {mode: 'retained'})};
}

function watchKeyOpen(t, path, instrument, beforeOpen) {
  const open = fs.promises.open;
  const restore = () => {fs.promises.open = open; syncBuiltinESMExports();};
  t.after(restore);
  fs.promises.open = async function(name, ...args) {
    if (name === path) await beforeOpen?.();
    const handle = await Reflect.apply(open, this, [name, ...args]);
    if (name === path) instrument(handle);
    return handle;
  };
  syncBuiltinESMExports();
  return restore;
}

test('private installation key preserves its exact independently authored 32 bytes', async t => {
  const bytes = Buffer.from('0123456789abcdef0123456789abcdef', 'ascii');
  const f = await fixture(t, bytes);
  const key = await f.reopen();
  assert.deepEqual(key, bytes);
  assert.equal(digest(key), 'sha256:3eb1bd439947eb762998e566ccc2e099c791118b2'
    + 'f40579cc4f7da2b5061b7f9');
  key.fill(0);
  assert.deepEqual(await readFile(f.path), bytes);
});

test('private key rejects an exposed replacement after the real owner-only path observation', async t => {
  const bytes = Buffer.from('0123456789abcdef0123456789abcdef', 'ascii');
  const f = await fixture(t, bytes);
  const replacement = join(f.directory, 'replacement.key');
  await writeFile(replacement, bytes, {mode: 0o644});
  let replacements = 0, original, observedMode, reads = 0, closes = 0;
  const restore = watchKeyOpen(t, f.path, handle => {
    original = handle;
    const read = handle.read, close = handle.close, statHandle = handle.stat;
    handle.stat = async function(...args) {
      const actual = await Reflect.apply(statHandle, this, args);
      observedMode = actual.mode & 0o077n;
      return actual;
    };
    handle.read = function(...args) {reads++; return Reflect.apply(read, this, args);};
    handle.close = function(...args) {closes++; return Reflect.apply(close, this, args);};
  }, async () => {
    assert.equal((await stat(f.path)).mode & 0o077, 0);
    await rename(replacement, f.path);
    replacements++;
  });
  await assert.rejects(f.reopen(), {code: 'PrivateEvidenceKeyExposed'});
  assert.equal(replacements, 1);
  assert.equal(observedMode, 0o044n);
  assert.equal(reads, 0);
  assert.equal(closes, 1);
  assert.equal(original.fd, -1);

  // Later exposure of the same acquired FD must also refuse after positive I/O.
  restore();
  await chmod(f.path, 0o600);
  let reading, positiveReads = 0, finalCloses = 0;
  watchKeyOpen(t, f.path, handle => {
    reading = handle;
    const read = handle.read, close = handle.close;
    handle.read = async function(...args) {
      const result = await Reflect.apply(read, this, args);
      if (result.bytesRead > 0) {
        positiveReads++;
        await chmod(f.path, 0o644);
      }
      return result;
    };
    handle.close = function(...args) {finalCloses++; return Reflect.apply(close, this, args);};
  });
  await assert.rejects(f.reopen(), {code: 'PrivateEvidenceKeyExposed'});
  assert.equal(positiveReads, 1);
  assert.equal(finalCloses, 1);
  assert.equal(reading.fd, -1);
});

test('private key one-byte excess is rejected on the same FD before any content read', async t => {
  const f = await fixture(t, Buffer.alloc(33, 7));
  let reads = 0, closes = 0;
  watchKeyOpen(t, f.path, handle => {
    const read = handle.read, close = handle.close;
    handle.read = function(...args) {reads++; return Reflect.apply(read, this, args);};
    handle.close = function(...args) {closes++; return Reflect.apply(close, this, args);};
  });
  await assert.rejects(f.reopen(), {code: 'InvalidPrivateEvidenceKey'});
  assert.equal(reads, 0);
  assert.equal(closes, 1);
});

test('private key short, missing and exposed files retain the existing typed refusals', async t => {
  const f = await fixture(t, Buffer.alloc(31, 7));
  await assert.rejects(f.reopen(), {code: 'PrivateEvidenceKeyChanged'});
  await chmod(f.path, 0o644);
  await assert.rejects(f.reopen(), {code: 'PrivateEvidenceKeyExposed'});
  await rm(f.path);
  await assert.rejects(f.reopen(), {code: 'PrivateEvidenceKeyUnavailable'});
});

test('private key pending original FD close is retained by the actual installed initialization cleanup', async t => {
  const bytes = Buffer.alloc(32, 7);
  const f = await fixture(t, bytes);
  let close;
  let original, opens = 0, closes = 0, reads = 0, allowClose = false, failure;
  const pending = Object.assign(new Error('OriginalKeyFdClosePending'), {code: 'EIO'});
  t.after(async () => {
    allowClose = true;
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    if (original?.fd >= 0) await Reflect.apply(close, original, []);
  });
  const restore = watchKeyOpen(t, f.path, handle => {
    opens++;
    original = handle;
    const read = handle.read;
    close = handle.close;
    handle.read = function(...args) {reads++; return Reflect.apply(read, this, args);};
    handle.close = function(...args) {
      assert.strictEqual(this, original);
      closes++;
      if (!allowClose) return Promise.reject(pending);
      return Reflect.apply(close, this, args);
    };
  });
  await assert.rejects(f.reopen(), error => {
    assert.strictEqual(error, pending);
    return error.cleanupHandle.status().pending;
  });
  assert(original.fd >= 0);
  failure = await retainInstalledHostInitializationFailure(pending, {});
  assert.strictEqual(failure.primaryFailure, pending);
  assert.deepEqual(failure.cleanupHandle.status().owners, ['initialization']);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal(closes, 2);
  assert.equal(reads, 2); // 32-byte content and the separate one-byte EOF probe.
  const saved = join(f.directory, 'original.key');
  await rename(f.path, saved);
  await writeFile(f.path, Buffer.alloc(31), {mode: 0o600});
  allowClose = true;
  const retry = failure.cleanupHandle.retry();
  assert.strictEqual(failure.cleanupHandle.retry(), retry);
  assert.equal((await retry).pending, false);
  assert.equal(original.fd, -1);
  assert.equal(closes, 3);
  await failure.cleanupHandle.retry();
  assert.equal(closes, 3);
  assert.equal(opens, 1);
  assert.equal(reads, 2); // Cleanup does not reopen or reread the key.
  restore();
  await assert.rejects(f.reopen(), {code: 'PrivateEvidenceKeyChanged'});
  await rename(saved, f.path);
  const reopened = await f.reopen();
  assert.deepEqual(reopened, bytes);
  reopened.fill(0);
});

test('raced-away key plus frozen read failure never replaces pending FD custody with unavailable', async t => {
  const f = await fixture(t, Buffer.alloc(32, 7));
  let close;
  const primary = Object.freeze(Object.assign(new Error('OriginalKeyReadLost'), {code: 'ENOENT'}));
  let original, opens = 0, reads = 0, closes = 0, allowClose = false, failure;
  const blocked = Object.freeze(new Error('OriginalKeyCloseFailed'));
  t.after(async () => {
    allowClose = true;
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    if (original?.fd >= 0) await Reflect.apply(close, original, []);
  });
  watchKeyOpen(t, f.path, handle => {
    opens++;
    original = handle;
    close = handle.close;
    handle.read = function() {reads++; return Promise.reject(primary);};
    handle.close = function(...args) {
      assert.strictEqual(this, original);
      closes++;
      if (!allowClose) return Promise.reject(blocked);
      return Reflect.apply(close, this, args);
    };
  });
  await assert.rejects(f.reopen(), error => {
    failure = error;
    assert.strictEqual(error.cause, primary);
    assert.strictEqual(error.cleanupError, blocked);
    assert.equal(error.cleanupHandle.status().pending, true);
    assert.notEqual(error.code, 'PrivateEvidenceKeyUnavailable');
    return true;
  });
  const installed = await retainInstalledHostInitializationFailure(failure, {});
  assert.strictEqual(installed.primaryFailure, failure);
  assert.deepEqual(installed.cleanupHandle.status().owners, ['initialization']);
  assert.equal(closes, 2);
  await rename(f.path, join(f.directory, 'original.key'));
  await writeFile(f.path, Buffer.alloc(31), {mode: 0o600});
  allowClose = true;
  const retry = installed.cleanupHandle.retry();
  assert.strictEqual(installed.cleanupHandle.retry(), retry);
  assert.equal((await retry).pending, false);
  assert.equal(original.fd, -1);
  await installed.cleanupHandle.retry();
  assert.deepEqual({opens, reads, closes}, {opens: 1, reads: 1, closes: 3});
});
