import {DatabaseSync} from 'node:sqlite';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from './fixtures/publication-owner-lock.fixture.mjs';
import assert from 'node:assert/strict';
import {mkdir, mkdtemp, readdir, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {basename, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {syncDirectoryPath, retainStoreOpeningFailure as retain} from './publication-store-io.mjs';
import {prepareCanonicalLocalPublicationOwnership, closePreparedLocalPublicationStoreOwnership}
  from './prepared-publication-store-ownership.mjs';
import {recoverPublicationObjectStaging} from './publication-store-bootstrap.mjs';
import {retainInstalledHostInitializationFailure} from '../host-node/installed-host-cleanup.mjs';

type OpeningFailure = Readonly<{
  code: string;
  cause: NodeJS.ErrnoException;
  primaryFailure: unknown;
  cleanupError: NodeJS.ErrnoException;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<Readonly<{pending: boolean}>>};
}>;
type InitializationFailure = Awaited<ReturnType<typeof retainInstalledHostInitializationFailure>>;

function assertOnlyOwnershipClosePending(status: ReturnType<InitializationFailure['cleanupHandle']['status']>,
    attempts: number) {
  assert.equal(status.pending, true);
  assert.deepEqual(status.owners, ['publication-ownership']);
  assert.equal(status.errors.length, attempts);
  for (const issue of status.errors as readonly {owner: string; error: NodeJS.ErrnoException}[]) {
    assert.equal(issue.owner, 'publication-ownership');
    assert.equal(issue.error.code, 'PublicationStoreLeaseCleanupPending');
  }
}

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-c-store-opening-custody-'));
  const directory = join(root, 'publication');
  t.after(() => rm(root, {recursive: true, force: true}));
  const staging = join(directory, 'staging');
  await mkdir(staging, {recursive: true});
  async function open() {
    const original = await prepareCanonicalLocalPublicationOwnership(directory, undefined, undefined);
    const publicationOwnership = {close: () => closePreparedLocalPublicationStoreOwnership(original)};
    try {
      await recoverPublicationObjectStaging(staging, readdir, syncDirectoryPath);
      return publicationOwnership;
    } catch (cause) {
      const failure = await retainInstalledHostInitializationFailure(cause, {publicationOwnership});
      throw failure.cleanupPending ? failure : cause;
    }
  }
  const initial = await open();
  assert.equal((await initial.close()).pending, false);
  const invalid = join(directory, 'staging', 'not-an-object');
  await writeFile(invalid, 'independent invalid entry');
  return {directory, invalid, open};
}

test('actual Store opening failure releases its same ownership before reporting the primary', async t => {
  const f = await fixture(t);
  await assert.rejects(f.open(), {code: 'InvalidPublicationStagingObject'});
  assertStoreOwnerAvailable(f.directory);
  await rm(f.invalid);
  const reopened = await f.open();
  assert.equal((await reopened.close()).pending, false);
});

test('actual Store failed opening cleanup retains exact ownership for same-handle retry', async t => {
  const f = await fixture(t);
  const close = DatabaseSync.prototype.close;
  let allowed = false, original: DatabaseSync | undefined, attempts = 0;
  let failure: InitializationFailure | undefined;
  t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
    if (isNodeStoreOwnerArtifact(basename(this.location() ?? ''))) {
      if (original === undefined) original = this;
      if (this === original) {
        attempts++;
        if (!allowed) throw new Error('OriginalLockClosePending');
      }
    }
    return Reflect.apply(close, this, []);
  });
  try {
    await assert.rejects(f.open(), error => {
      failure = error as InitializationFailure;
      assert.equal((failure.primaryFailure as NodeJS.ErrnoException).code, 'InvalidPublicationStagingObject');
      assertOnlyOwnershipClosePending(failure.cleanupHandle.status(), 1);
      return true;
    });
    assert(original && failure);
    assert.equal(failure.cleanupHandle.status().pending, true);
    assertStoreOwnerHeld(f.directory);
    const first = failure.cleanupHandle.retry();
    assert.strictEqual(failure.cleanupHandle.retry(), first);
    assertOnlyOwnershipClosePending(await first, 2);
    await assert.rejects(prepareCanonicalLocalPublicationOwnership(f.directory, undefined, undefined),
      {code: 'PublicationStoreBusy'});
  } finally {
    allowed = true;
    if (failure?.cleanupHandle.status().pending) assert.equal((await failure.cleanupHandle.retry()).pending, false);
  }
  assert(failure);
  assert.equal(attempts, 3);
  assertStoreOwnerAvailable(f.directory);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(attempts, 3);
  await rm(f.invalid);
  const reopened = await f.open();
  assert.equal((await reopened.close()).pending, false);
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
