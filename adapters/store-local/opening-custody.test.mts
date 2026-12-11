import {DatabaseSync} from 'node:sqlite';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import assert from 'node:assert/strict';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {retainStoreOpeningFailure as retain} from './publication-store-io.mjs';
import {openLocalPublicationStore} from './publication-store.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

type OpeningFailure = Readonly<{
  code: string;
  cause: NodeJS.ErrnoException;
  primaryFailure: unknown;
  cleanupError: NodeJS.ErrnoException;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<Readonly<{pending: boolean}>>};
}>;

async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-store-opening-custody-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const configuration = {directory, storeAuthorityCid: 'sha256:' + 'a'.repeat(64),
    capacityBytes: 65536, maxObjectBytes: 4096, maxObjects: 8,
    maxContractNodes: 100, maxContractDepth: 10};
  const control = createPublicationContractControlFixture();
  const initial = await openLocalPublicationStore(configuration, control);
  await initial.close();
  await writeFile(join(directory, 'staging', 'not-an-object'), 'independent invalid entry');
  return {directory, configuration, control};
}

test('actual Store opening failure releases its same ownership before reporting the primary', async t => {
  const f = await fixture(t);
  await assert.rejects(openLocalPublicationStore(f.configuration, f.control),
    {code: 'InvalidPublicationStagingObject'});
  assertStoreOwnerAvailable(f.directory);
  await rm(join(f.directory, 'staging', 'not-an-object'));
  const reopened = await openLocalPublicationStore(f.configuration, f.control);
  await reopened.close();
});

test('actual Store failed opening cleanup retains exact ownership for same-handle retry', async t => {
  const f = await fixture(t);
  const close = DatabaseSync.prototype.close;
  let allowed = false, original: DatabaseSync | undefined, failure!: OpeningFailure;
  t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
    if (isNodeStoreOwnerArtifact(basename(this.location() ?? ''))) {
      if (original === undefined) original = this;
      if (this === original && !allowed) throw new Error('OriginalLockClosePending');
    }
    return Reflect.apply(close, this, []);
  });
  await assert.rejects(openLocalPublicationStore(f.configuration, f.control), error => {
    failure = error as OpeningFailure;
    return failure.code === 'InvalidPublicationStagingObject';
  });
  assert(original);
  assert.equal(failure.cause.code, 'InvalidPublicationStagingObject');
  assert.equal(failure.cleanupError.code, 'PublicationStoreLeaseCleanupPending');
  assert.equal(failure.cleanupHandle.status().pending, true);
  assertStoreOwnerHeld(f.directory);
  const first = failure.cleanupHandle.retry();
  assert.strictEqual(failure.cleanupHandle.retry(), first);
  await assert.rejects(first, {code: 'PublicationStoreLeaseCleanupPending'});
  await assert.rejects(openLocalPublicationStore(f.configuration, f.control), {code: 'PublicationStoreBusy'});
  allowed = true;
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assertStoreOwnerAvailable(f.directory);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  await rm(join(f.directory, 'staging', 'not-an-object'));
  const reopened = await openLocalPublicationStore(f.configuration, f.control);
  await reopened.close();
});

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
