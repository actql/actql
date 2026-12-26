import assert from 'node:assert/strict';
import test from 'node:test';
import {retainStoreOpeningFailure as retain} from './publication-store-io.mjs';

type OpeningFailure = Readonly<{
  code: string;
  cause: NodeJS.ErrnoException;
  primaryFailure: unknown;
  cleanupError: NodeJS.ErrnoException;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<Readonly<{pending: boolean}>>};
}>;

test('opening cleanup preserves frozen primary and closes failed original reader before ownership', async () => {
  const events: string[] = [];
  let readerPending = true, rejectReader = true;
  const readFailure = new Error('OriginalReaderClosePending');
  const reader = {
    status: () => ({pending: readerPending}),
    async retry() {
      events.push('reader-close');
      if (rejectReader) throw readFailure;
      readerPending = false;
      return {pending: false};
    },
  };
  const cause = Object.freeze(Object.assign(new Error('OriginalOpeningFailed'),
    {code: 'OriginalOpeningFailed', cleanupHandle: reader}));
  const key = Buffer.alloc(32, 7);
  const owner = {async release() { events.push('owner-release'); return true; }};
  const failure = await retain(cause, owner, key) as OpeningFailure;
  assert.strictEqual(failure.cause, cause);
  assert.strictEqual(failure.primaryFailure, cause);
  assert.strictEqual(failure.cleanupError, readFailure);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(events, ['reader-close']);
  assert.deepEqual(key, Buffer.alloc(32, 7));
  rejectReader = false;
  const retry = failure.cleanupHandle.retry();
  assert.strictEqual(failure.cleanupHandle.retry(), retry);
  assert.equal((await retry).pending, false);
  assert.deepEqual(events, ['reader-close', 'reader-close', 'owner-release']);
  assert.deepEqual(key, Buffer.alloc(32));
  await failure.cleanupHandle.retry();
  assert.equal(events.length, 3);
});

test('opening cleanup does not convert absent/unconfirmed ownership into completion', async () => {
  let releases = 0;
  const key = Buffer.alloc(32, 7);
  const cause = new Error('OriginalOpeningFailed');
  const failure = await retain(cause, {async release() { releases++; return false; }}, key) as OpeningFailure;
  assert.equal((failure.cleanupError as NodeJS.ErrnoException).code, 'PublicationStoreOwnershipLost');
  assert.equal(failure.cleanupHandle.status().pending, true);
  await assert.rejects(failure.cleanupHandle.retry(), {code: 'PublicationStoreOwnershipLost'});
  assert.equal(releases, 2);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(key, Buffer.alloc(32, 7));
});
