import assert from 'node:assert/strict';
import {stat} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from
  '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {canonicalJson} from './local-account-config.mjs';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';

async function fixture({maxContractNodes = 4096} = {}) {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'selected-journal-', label: 'ordinary Host Journal selection',
  });
  const root = scratch.path;
  const selected = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const runtime = moon as unknown as Parameters<typeof selected.openCanonicalValuesInstallation>[1]['moon'];
  const source = {profile: 'configured', moon: runtime, principal: 'journal-owner',
    observedAt: '2026-10-13T00:00:04.000Z', currentAuthorization: {
      siteKey: 'configured-journal', accountConfiguration: canonicalJson({
        version: 'actql-execution-account-config/0.1', account_id: 'journal-account', entries: [],
      }),
    }} as const;
  const options = {directory: join(root, 'publication'), capacityBytes: 1024 * 1024,
    maxObjects: 16, maxObjectBytes: 4096, maxContractNodes, maxContractDepth: 64};
  return {scratch, selected, open: (owner = selected) => owner.openCanonicalValuesInstallation(options, source)};
}

test('Publisher opening failure retries the same combined Journal writer before releasing the root', async t => {
  const {scratch, selected, open} = await fixture({maxContractNodes: 0});
  const publication = join(scratch.path, 'publication');
  const path = join(scratch.path, 'state', 'client.sqlite3');
  const nativeOpen = DatabaseSync.prototype.open;
  const nativeClose = DatabaseSync.prototype.close;
  const closeRefused = new Error('OriginalWriterClosePending');
  const opened: DatabaseSync[] = [];
  const closeAttempts: DatabaseSync[] = [];
  let allowClose = false;
  t.mock.method(DatabaseSync.prototype, 'open', function (this: DatabaseSync) {
    const result = Reflect.apply(nativeOpen, this, []);
    if (this.location() === path) opened.push(this);
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'close', function (this: DatabaseSync) {
    if (opened.includes(this)) {
      closeAttempts.push(this);
      if (!allowClose) throw closeRefused;
    }
    return Reflect.apply(nativeClose, this, []);
  });
  try {
    const installation = await open();
    assert.equal(opened.length, 1);
    const [writer] = opened;
    const problem = await installation.openPublisher().then(
      () => assert.fail('Expected Publisher configuration refusal'), error => error);
    assert.equal(problem.code, 'InvalidPublicationStoreConfiguration');
    assert.deepEqual(closeAttempts, []);
    const failure = await retainInstalledHostInitializationFailure(problem, {initialControl: selected});
    assert.strictEqual(failure.primaryFailure, problem);
    assert.deepEqual(closeAttempts, [writer]);
    assert.equal(failure.cleanupHandle.status().pending, true);
    assert.equal(writer!.isOpen, true);
    assertStoreOwnerHeld(publication);
    allowClose = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(closeAttempts, [writer, writer]);
    assert.equal(opened.length, 1);
    assert.equal(writer!.isOpen, false);
    assertStoreOwnerAvailable(publication);
  } finally {
    allowClose = true;
    await selected.close();
  }
  await scratch.passed();
});

test('the ordinary Host admits its combined root and opens the Journal only once', async t => {
  const {scratch, selected, open} = await fixture();
  const nativeOpen = DatabaseSync.prototype.open;
  const opened: DatabaseSync[] = [];
  t.mock.method(DatabaseSync.prototype, 'open', function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    const result = Reflect.apply(nativeOpen, this, args);
    opened.push(this);
    return result;
  });
  try {
    const rootAdmission = selected.prepareCanonicalRoot();
    assert.equal(selected.prepareCanonicalRoot(), rootAdmission);
    assert.equal(await rootAdmission, 'fresh');
    await open();
    await assert.rejects(open(), {message: 'ForeignInstalledHostJournal'});
    assert.equal(opened.length, 1);
    assert.deepEqual(await selected.close(), {
      pending: false, journalPending: false, ownershipPending: false,
    });
    assert.equal(opened[0]!.isOpen, false);
  } finally {
    assert.equal((await selected.close()).pending, false);
  }
  await scratch.passed();
});

test('a failed combined Journal open has no second constructor attempt', async t => {
  const {scratch, selected, open} = await fixture();
  const primary = new Error('OriginalNativeOpenRefused');
  let attempts = 0;
  t.mock.method(DatabaseSync.prototype, 'open', function () { attempts++; throw primary; });
  try {
    await selected.prepareCanonicalRoot();
    await assert.rejects(open(),
      (failure: Error & {primaryFailure?: unknown}) => failure.primaryFailure === primary);
    await assert.rejects(open(), {message: 'ForeignInstalledHostJournal'});
    assert.equal(attempts, 1);
  } finally {
    assert.equal((await selected.close()).pending, false);
  }
  await scratch.passed();
});

test('partial combined Journal construction keeps its original owner until close acknowledges', async t => {
  const {scratch, selected, open} = await fixture();
  const publication = join(scratch.path, 'publication');
  const nativeOpen = DatabaseSync.prototype.open;
  const nativeClose = DatabaseSync.prototype.close;
  const primary = new Error('OriginalPostOpenFailure');
  let database: DatabaseSync | undefined;
  let cleanup: {status(): {pending: boolean}; retry(): Promise<{pending: boolean}>} | undefined;
  let allowClose = false;
  t.mock.method(DatabaseSync.prototype, 'open', function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    const result = Reflect.apply(nativeOpen, this, args);
    if (database === undefined) {
      database = this;
      throw primary;
    }
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'close', function (this: DatabaseSync, ...args: Parameters<DatabaseSync['close']>) {
    if (this === database && !allowClose) throw new Error('OriginalConstructorClosePending');
    return Reflect.apply(nativeClose, this, args);
  });
  try {
    await assert.rejects(open(), (failure: Error & {
      code?: string; primaryFailure?: unknown; cleanupHandle?: typeof cleanup;
    }) => {
      assert.equal(failure.code, 'InstalledHostJournalCleanupPending');
      assert.equal(failure.primaryFailure, primary);
      cleanup = failure.cleanupHandle;
      return true;
    });
    assert(cleanup);
    assert.equal(cleanup.status().pending, true);
    assert.equal((await selected.close()).pending, true);
    assert.equal(database?.isOpen, true);
    assertStoreOwnerHeld(publication);
    allowClose = true;
    assert.equal((await cleanup.retry()).pending, false);
    assert.equal(database?.isOpen, false);
    assertStoreOwnerHeld(publication);
    assert.equal((await selected.close()).pending, false);
    assertStoreOwnerAvailable(publication);
  } finally {
    allowClose = true;
    await selected.close();
  }
  await scratch.passed();
});

test('a second combined Host cannot open SQLite while the original owns the root', async t => {
  const {scratch, selected, open} = await fixture();
  const root = scratch.path;
  const publication = join(root, 'publication');
  const contender = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  try {
    await open();
    assertStoreOwnerHeld(publication);
    const nativeOpen = DatabaseSync.prototype.open;
    const attempts = t.mock.method(DatabaseSync.prototype, 'open', function (this: DatabaseSync) {
      return Reflect.apply(nativeOpen, this, []);
    });
    await assert.rejects(open(contender), error => {
      const failure = error as {primaryFailure?: {code?: string}; code?: string};
      return (failure.primaryFailure ?? failure).code === 'PublicationStoreBusy';
    });
    assert.equal(attempts.mock.callCount(), 0);
    assert.equal((await contender.close()).pending, false);
    assertStoreOwnerHeld(publication);
  } finally {
    await contender.close();
    assert.equal((await selected.close()).pending, false);
  }
  assertStoreOwnerAvailable(publication);
  await scratch.passed();
});

test('combined Host close retries the original observation handle before returning the root', async t => {
  const {scratch, selected, open} = await fixture();
  const publication = join(scratch.path, 'publication');
  const path = join(scratch.path, 'state', 'client.sqlite3');
  const nativeOpen = DatabaseSync.prototype.open;
  const nativeClose = DatabaseSync.prototype.close;
  const failure = new Error('OriginalObservationClosePending');
  const opened: DatabaseSync[] = [];
  const closeAttempts: DatabaseSync[] = [];
  let secondary: DatabaseSync | undefined;
  let allowClose = false;
  t.mock.method(DatabaseSync.prototype, 'open', function (this: DatabaseSync) {
    const result = Reflect.apply(nativeOpen, this, []);
    if (this.location() === path) opened.push(this);
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'close', function (this: DatabaseSync) {
    if (opened.includes(this)) closeAttempts.push(this);
    if (this === secondary && !allowClose) throw failure;
    return Reflect.apply(nativeClose, this, []);
  });
  try {
    const {journal} = await open();
    const [primary] = opened;
    assert(primary?.isOpen);
    const storage = journal.observationStorage();
    secondary = opened[1];
    assert(secondary?.isOpen);
    assert.strictEqual(journal.observationStorage(), storage);
    assert.equal(opened.length, 2);

    await assert.rejects(selected.close(), error => error === failure);
    assert.equal(closeAttempts.length, 1);
    assert.strictEqual(closeAttempts[0], secondary);
    assert.equal(secondary.isOpen, true);
    assert.equal(primary.isOpen, true);
    assertStoreOwnerHeld(publication);

    allowClose = true;
    assert.equal((await selected.close()).pending, false);
    assert.equal((await selected.close()).pending, false);
    assert.equal(closeAttempts.length, 3);
    assert.strictEqual(closeAttempts[1], secondary);
    assert.strictEqual(closeAttempts[2], primary);
    assert.equal(opened.length, 2);
    assert.equal(secondary.isOpen, false);
    assert.equal(primary.isOpen, false);
    assertStoreOwnerAvailable(publication);
  } finally {
    allowClose = true;
    await selected.close();
  }
  await scratch.passed();
});

test('the combined Publisher borrows its Journal writer and holds the root when that writer cannot close', async t => {
  const {scratch, selected, open} = await fixture();
  const publication = join(scratch.path, 'publication');
  const journalPath = join(scratch.path, 'state', 'client.sqlite3');
  const nativeOpen = DatabaseSync.prototype.open;
  const nativeClose = DatabaseSync.prototype.close;
  const closeFailure = new Error('OriginalWriterClosePending');
  const opened: DatabaseSync[] = [];
  const closeAttempts: DatabaseSync[] = [];
  let allowClose = false;
  t.mock.method(DatabaseSync.prototype, 'open', function (this: DatabaseSync) {
    assertStoreOwnerHeld(publication);
    const result = Reflect.apply(nativeOpen, this, []);
    if (this.location() === journalPath) opened.push(this);
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'close', function (this: DatabaseSync) {
    if (this === opened[0]) {
      closeAttempts.push(this);
      if (!allowClose) throw closeFailure;
    }
    return Reflect.apply(nativeClose, this, []);
  });
  try {
    const installation = await open();
    assert.equal(opened.length, 1);
    const [original] = opened;
    assert(original?.isOpen);
    const publisher = await installation.openPublisher();
    assert.equal(opened.length, 1, 'the Publisher borrows the same SQLite connection');
    const {dev, ino} = await stat(journalPath, {bigint: true});
    const journalIdentity = installation.journal.observePhysical();
    const publisherIdentity = observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner);
    assert.equal(publisherIdentity.device, dev);
    assert.equal(publisherIdentity.inode, ino);
    assert.equal(publisherIdentity.authorityCid, publisher.view.storeAuthorityCid);
    assert('connection' in journalIdentity && 'connection' in publisherIdentity);
    assert.strictEqual(publisherIdentity.connection, journalIdentity.connection);

    await assert.rejects(selected.close(), error => error === closeFailure);
    assert.equal(closeAttempts.length, 1);
    assert.equal(original.isOpen, true);
    assert.equal(publisher.view.status().closed, false);
    assertStoreOwnerHeld(publication);
    assert.throws(() => installation.journal.store.read(() => assert.fail('read after close refusal')),
      {code: 'LocalSqlitePhysicalConnectionUnavailable'});
    assert.throws(() => installation.journal.store.write(() => assert.fail('write after close refusal')),
      {code: 'LocalSqlitePhysicalConnectionUnavailable'});
    assert.equal(opened.length, 1);
    assert.deepEqual(closeAttempts, [original]);

    allowClose = true;
    assert.equal((await selected.close()).pending, false);
    assert.equal((await selected.close()).pending, false);
    assert.equal(closeAttempts.length, 2);
    assert.equal(original.isOpen, false);
    assert.equal(publisher.view.status().closed, true);
    assertStoreOwnerAvailable(publication);

    const reopened = prepareOrdinaryHostJournal({host: {}, installation: {root: scratch.path}, generation: {}});
    try {
      const cold = await open(reopened);
      const identity = cold.journal.observePhysical();
      assert.equal(identity.device, dev);
      assert.equal(identity.inode, ino);
      // Retained startup inspects the file before it opens its sole writer.
      const coldConnections = opened.slice(1);
      assert.equal(coldConnections.filter(connection => connection.isOpen).length, 1);
      assert.ok(coldConnections.every(connection => connection !== original));
      assert.equal(cold.journal.store.read(() => true), true);
      assert.deepEqual(closeAttempts, [original, original]);
    } finally {
      assert.equal((await reopened.close()).pending, false);
    }
  } finally {
    allowClose = true;
    await selected.close();
  }
  await scratch.passed();
});
