// Actual bounded metadata reader and native FD. Only close/read outcomes are
// controlled; no historical Store, Run, provider, permission or lease is used.
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import type {FileHandle} from 'node:fs/promises';
import type {FixtureCleanupFailure, FixtureFailureFields, FixtureRead} from './fixtures/store-file-ports.d.mts';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {readBounded as readBoundedLocalMetadata} from './publication-store-io.mjs';

async function fixture(t: TestContext, {outcomes = ['false', 'false'], primary, openFailure}: {outcomes?: ('false' | 'reject')[]; primary?: unknown; openFailure?: unknown} = {}) {
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: 'bounded-reader-ack-', label: 'original metadata reader close acknowledgement'});
  const path = join(scratch.path, 'original'), bytes = Buffer.from('original metadata bytes\n');
  await fs.writeFile(path, bytes, {mode: 0o600});
  const originalOpen = fs.open;
  const closeFailure = Object.assign(new Error('original metadata FD close'), {code: 'EIO'}) as Error & FixtureFailureFields;
  let handle: FileHandle | undefined, nativeClose: FileHandle['close'] | undefined, caught: FixtureFailureFields | undefined, opens = 0, reads = 0, closes = 0, retired = 0, returned = 0;
  fs.open = async (...args) => {
    if (args[0] !== path) return Reflect.apply(originalOpen, fs, args);
    opens++;
    if (openFailure !== undefined) throw openFailure;
    assert.equal(handle, undefined, 'retry cannot open a replacement file');
    handle = await Reflect.apply(originalOpen, fs, args);
    nativeClose = handle.close.bind(handle);
    const read = handle.read.bind(handle) as FixtureRead;
    handle.read = (async (...values: Parameters<FixtureRead>) => {
      reads++;
      if (primary !== undefined) throw primary;
      return read(...values);
    }) as FileHandle['read'];
    handle.close = (async () => {
      const outcome = outcomes[closes++];
      if (outcome === 'false') return false;
      if (outcome === 'reject') throw closeFailure;
      return nativeClose!();
    }) as FileHandle['close'];
    return handle;
  };
  syncBuiltinESMExports();
  t.after(async () => {
    fs.open = originalOpen;
    syncBuiltinESMExports();
    outcomes.length = 0;
    if (caught?.cleanupHandle?.status().pending) await caught.cleanupHandle.retry();
    // A red old product can lose its export. This diagnostic still closes
    // only its exact fresh FD, without claiming that as product cleanup.
    if ((handle?.fd as number) >= 0) await nativeClose!();
  });
  return {scratch, path, bytes, closeFailure, fd: () => handle?.fd,
    counts: () => ({opens, reads, closes, retired, returned}),
    async read() {
      try {
        const value = await readBoundedLocalMetadata(path, bytes.length, () => { retired++; });
        returned++;
        return value;
      } catch (error) { caught = error as FixtureFailureFields; throw error; }
    }};
}

test('bounded original false close cannot return bytes or acknowledge the metadata FD', async t => {
  const f = await fixture(t);
  let failure: FixtureCleanupFailure | undefined;
  await assert.rejects(f.read(), error => { failure = error as FixtureCleanupFailure; return (error as FixtureFailureFields).cleanupPending === true; });
  assert((f.fd() as number) >= 0);
  assert.deepEqual(f.counts(), {opens: 1, reads: 2, closes: 1, retired: 0, returned: 0});
  const cleanup = failure!.cleanupHandle, snapshot = cleanup.status();
  assert.equal(snapshot.pending, true);
  const retry = cleanup.retry();
  assert.equal(cleanup.retry(), retry);
  await assert.rejects(retry, {code: 'PublicationMetadataReaderCleanupPending'});
  assert((f.fd() as number) >= 0);
  assert.equal(cleanup.status().pending, true);
  assert.equal(f.counts().retired, 0);
  assert.equal((await cleanup.retry()).pending, false);
  assert.equal(f.fd(), -1);
  assert.deepEqual(f.counts(), {opens: 1, reads: 2, closes: 3, retired: 1, returned: 0});
  assert.equal(snapshot.pending, true, 'escaped status snapshots stay immutable');
  await cleanup.retry();
  assert.equal(f.counts().closes, 3);
  f.scratch.passed();
});

test('bounded original rejected close followed by false retry retains the same FD and primary', async t => {
  const f = await fixture(t, {outcomes: ['reject', 'false']});
  await assert.rejects(f.read(), error => error === f.closeFailure);
  const cleanup = f.closeFailure.cleanupHandle!;
  assert.equal(cleanup.status().pending, true);
  await assert.rejects(cleanup.retry(), {code: 'PublicationMetadataReaderCleanupPending'});
  assert((f.fd() as number) >= 0);
  assert.equal(cleanup.status().pending, true);
  assert.equal(f.counts().retired, 0);
  assert.equal((await cleanup.retry()).pending, false);
  assert.equal(f.fd(), -1);
  assert.deepEqual(f.counts(), {opens: 1, reads: 2, closes: 3, retired: 1, returned: 0});
  f.scratch.passed();
});

for (const field of ['cleanupPending', 'cleanupHandle', 'cleanupError']) {
  test(`bounded original readonly ${field} cannot mask the primary or lose cleanup`, async t => {
    const primary = Object.defineProperty(new Error('original metadata read'), field,
      {value: field === 'cleanupPending' ? false : undefined});
    assert.equal(Object.isExtensible(primary), true);
    const f = await fixture(t, {primary, outcomes: ['reject', 'false']});
    let failure: FixtureCleanupFailure | undefined;
    await assert.rejects(f.read(), error => {
      failure = error as FixtureCleanupFailure;
      return (error as FixtureFailureFields).cause === primary && (error as FixtureFailureFields).cleanupPending === true;
    });
    assert.equal(failure!.cleanupError, f.closeFailure);
    assert((f.fd() as number) >= 0);
    const cleanup = failure!.cleanupHandle;
    await assert.rejects(cleanup.retry(), {code: 'PublicationMetadataReaderCleanupPending'});
    assert.equal(cleanup.status().pending, true);
    assert.equal(f.counts().retired, 0);
    await cleanup.retry();
    assert.equal(f.fd(), -1);
    assert.deepEqual(f.counts(), {opens: 1, reads: 1, closes: 3, retired: 1, returned: 0});
    assert.equal(Object.getOwnPropertyDescriptor(primary, field)!.value,
      field === 'cleanupPending' ? false : undefined);
    f.scratch.passed();
  });
}

test('bounded original healthy close retains existing bytes and single acknowledgement', async t => {
  const healthy = await fixture(t, {outcomes: []});
  assert.deepEqual(await healthy.read(), healthy.bytes);
  assert.deepEqual(healthy.counts(), {opens: 1, reads: 2, closes: 1, retired: 1, returned: 1});
  healthy.scratch.passed();
});

for (const field of ['cleanupHandle', 'cleanupPending']) {
  test(`bounded original inherited ${field} setter cannot discard same-FD custody`, async t => {
    let intercepted = 0;
    class OriginalReadFailure extends Error {}
    Object.defineProperty(OriginalReadFailure.prototype, field, {
      get() { return field === 'cleanupPending' ? false : undefined; },
      set(_value: unknown) { intercepted++; },
    });
    const primary = new OriginalReadFailure('original metadata read');
    const f = await fixture(t, {primary, outcomes: ['reject', 'false']});
    let failure: FixtureCleanupFailure | undefined;
    await assert.rejects(f.read(), error => {
      failure = error as FixtureCleanupFailure;
      assert.equal(error, primary, 'safe extensible Error retains identity');
      assert.equal((error as FixtureFailureFields).cleanupPending, true);
      assert.equal(typeof (error as FixtureFailureFields).cleanupHandle?.retry, 'function');
      return true;
    });
    assert.equal(intercepted, 0, 'diagnostic transfer does not call an inherited setter');
    assert(Object.hasOwn(primary, 'cleanupHandle'));
    assert(Object.hasOwn(primary, 'cleanupPending'));
    const cleanup = failure!.cleanupHandle;
    const first = cleanup.retry();
    assert.equal(cleanup.retry(), first);
    await assert.rejects(first, {code: 'PublicationMetadataReaderCleanupPending'});
    assert.equal(cleanup.status().pending, true);
    assert((f.fd() as number) >= 0);
    await cleanup.retry();
    assert.equal(f.fd(), -1);
    assert.deepEqual(f.counts(), {opens: 1, reads: 1, closes: 3, retired: 1, returned: 0});
    await cleanup.retry();
    assert.equal(f.counts().closes, 3);
    f.scratch.passed();
  });
}

test('bounded original pre-acquisition failure keeps its identity and has no FD duty', async t => {
  const primary = Object.freeze(new Error('original open refusal'));
  const unopened = await fixture(t, {openFailure: primary});
  await assert.rejects(unopened.read(), error => error === primary);
  assert.deepEqual(unopened.counts(), {opens: 1, reads: 0, closes: 0, retired: 1, returned: 0});
  assert.equal((primary as FixtureFailureFields).cleanupHandle, undefined);
  unopened.scratch.passed();
});
