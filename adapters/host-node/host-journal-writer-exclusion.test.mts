import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {open as openFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {observeOriginalClientRequestJournalCustody} from './client-request-journal.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';
import {openLocalPublicationStore} from '../store-local/publication-store.mjs';
import {captureOriginalLocalExecutionOwner} from '../store-local/prepared-publication-store-ownership.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

type CloseStatus = {pending: boolean};
type CleanupFailure = Error & {
  code?: string;
  primaryFailure?: unknown;
  cleanupHandle: {status(): CloseStatus; retry(): CloseStatus | Promise<CloseStatus>};
};
type Journal = Awaited<ReturnType<ReturnType<typeof prepareOrdinaryHostJournal>['openRequestJournal']>>;
type Store = {close(): Promise<boolean>};
type OpenStore = (options: object, control: unknown, io?: unknown, bootstrap?: unknown,
  original?: unknown) => Promise<Store>;

const storeOptions = (directory: string) => ({directory, storeAuthorityCid: 'sha256:' + 'a'.repeat(64),
  capacityBytes: 1024 * 1024, maxObjectBytes: 4096, maxObjects: 16,
  maxContractNodes: 128, maxContractDepth: 16});
async function fixture({openStore = openLocalPublicationStore}: {openStore?: OpenStore} = {}) {
  const scratch = await createOwnedScratch({parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'host-writer-exclusion-', label: 'actual same-root Host writer ordering'});
  const directory = join(scratch.path, 'requests');
  const owner = prepareOrdinaryHostJournal({host: {}, installation: {root: scratch.path}, generation: {}});
  let journal: Journal | undefined, ownership: object | undefined;
  const closeJournal = () => journal?.close();
  const host = {
    async open(options: object) {
      journal = await owner.openRequestJournal(directory, options);
    },
    openStore() {
      ownership = owner.publicationOwnership();
      return openStore(storeOptions(join(scratch.path, 'publication')),
        createPublicationContractControlFixture(), undefined, undefined, ownership);
    },
    get journal() { return journal!; },
    get ownership() { return ownership!; },
    closeJournal,
    async closeOwnership() {
      assert.equal((await owner.close()).pending, false, 'The original ownership remains pending');
    },
    failInitialization(cause: unknown) {
      return retainInstalledHostInitializationFailure(cause,
        {journal, closeJournal, closeInitializationJournal: closeJournal});
    },
  };
  return {scratch, host, directory};
}

test('the ordinary same-root Host refuses the live Store owner before native Journal work', async () => {
  const {scratch, host, directory} = await fixture();
  const store = await openLocalPublicationStore(storeOptions(join(scratch.path, 'publication')),
    createPublicationContractControlFixture());
  const original = DatabaseSync.prototype.open;
  let opens = 0;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    opens++;
    return Reflect.apply(original, this, args);
  };
  try {
    await assert.rejects(host.open({}));
    assert.equal(opens, 0);
    assert.equal(existsSync(directory), false);
  } finally {
    DatabaseSync.prototype.open = original;
    await host.closeJournal();
    assert.equal(await store.close(), true);
    await host.closeOwnership();
  }
  scratch.passed();
});

test('ordinary Host adopts its exact pre-Journal owner and retains it through independent close failure', async () => {
  const {scratch, host} = await fixture();
  const open = DatabaseSync.prototype.open, close = DatabaseSync.prototype.close;
  let database: DatabaseSync, allowed = false;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    assert.equal(typeof JSON.parse(readFileSync(join(scratch.path,
      'publication/owner/owner.json'), 'utf8')).token, 'string');
    database = this;
    return Reflect.apply(open, this, args);
  };
  DatabaseSync.prototype.close = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['close']>) {
    if (this === database && !allowed) throw new Error('OriginalWriterClosePending');
    return Reflect.apply(close, this, args);
  };
  try { await host.open({}); }
  finally { DatabaseSync.prototype.open = open; DatabaseSync.prototype.close = close; }
  const ownerPath = join(scratch.path, 'publication/owner/owner.json');
  const original = JSON.parse(readFileSync(ownerPath, 'utf8'));
  let store: Store | undefined;
  try {
    store = await host.openStore();
    const adoptedBytes = readFileSync(ownerPath);
    const {leaseAnchor, ...adopted} = JSON.parse(adoptedBytes.toString('utf8'));
    assert.deepEqual(adopted, original);
    const receipt = captureOriginalLocalExecutionOwner(host.ownership);
    assert.deepEqual(leaseAnchor, receipt?.anchor);
    if (receipt !== undefined) assert.equal(receipt.token, original.token);
    assert.throws(host.closeJournal, /OriginalWriterClosePending/u);
    await assert.rejects(store.close(), {code: 'PublicationStoreCleanupPending'});
    assert.deepEqual(readFileSync(ownerPath), adoptedBytes);
    await assert.rejects(host.closeOwnership());
    allowed = true;
    await host.closeJournal();
    assert.equal(await store.close(), true);
    await host.closeOwnership();
    assert.equal(existsSync(ownerPath), false);
  } finally {
    allowed = true;
    await host.closeJournal();
    await store?.close();
    await host.closeOwnership();
  }
  assert.equal(database!.isOpen, false);
  scratch.passed();
});

test('Host close retries the original secondary ACK before returning the shared exclusion', async () => {
  const {scratch, host} = await fixture();
  await host.open({});
  const open = DatabaseSync.prototype.open, close = DatabaseSync.prototype.close;
  let secondary: DatabaseSync, allowed = false;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    secondary = this;
    return Reflect.apply(open, this, args);
  };
  DatabaseSync.prototype.close = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['close']>) {
    if (this === secondary && !allowed) throw new Error('OriginalSecondaryClosePending');
    return Reflect.apply(close, this, args);
  };
  try { host.journal.observationStorage(); }
  finally { DatabaseSync.prototype.open = open; DatabaseSync.prototype.close = close; }
  let store: Store | undefined;
  try {
    store = await host.openStore();
    host.closeJournal();
    const observed = observeOriginalClientRequestJournalCustody(host.journal);
    assert.equal(observed.databaseClosed, true);
    assert.equal(observed.observationDatabaseClosed, false);
    assert.equal(secondary!.isOpen, true);
    await assert.rejects(store.close(), {code: 'PublicationStoreCleanupPending'});
    assert.equal(existsSync(join(scratch.path, 'publication/owner/owner.json')), true);
    allowed = true;
    await host.closeJournal();
    assert.equal(secondary!.isOpen, false);
    assert.equal(await store.close(), true);
    await host.closeOwnership();
  } finally {
    allowed = true;
    await host.closeJournal();
    await store?.close();
    await host.closeOwnership();
  }
  scratch.passed();
});

test('partial original Journal construction retains the same owner until constructor cleanup ACK', async () => {
  const {scratch, host} = await fixture();
  const open = DatabaseSync.prototype.open, close = DatabaseSync.prototype.close;
  let database: DatabaseSync, allowed = false, failure: CleanupFailure | undefined;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    database = this;
    Reflect.apply(open, this, args);
    throw new Error('OriginalPostOpenFailure');
  };
  DatabaseSync.prototype.close = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['close']>) {
    if (!allowed) throw new Error('OriginalConstructorClosePending');
    return Reflect.apply(close, this, args);
  };
  try { await host.open({}); }
  catch (cause) { failure = cause as CleanupFailure; }
  finally { DatabaseSync.prototype.open = open; DatabaseSync.prototype.close = close; }
  try {
    assert.equal(failure!.code, 'InstalledHostJournalCleanupPending');
    assert.equal((failure!.cause as CleanupFailure).code, 'SqliteJournalInitializationCleanupPending');
    assert.equal(failure!.cleanupHandle.status().pending, true);
    await assert.rejects(host.closeOwnership());
    assert.equal(existsSync(join(scratch.path, 'publication/owner/owner.json')), true);
    allowed = true;
    assert.equal((await failure!.cleanupHandle.retry()).pending, false);
    await host.closeOwnership();
    assert.equal(database!.isOpen, false);
    assert.equal(existsSync(join(scratch.path, 'publication/owner/owner.json')), false);
  } finally {
    allowed = true;
    await failure?.cleanupHandle?.retry();
    await host.closeOwnership();
  }
  scratch.passed();
});

test('actual Store-opening failure drains its already acquired Journal independently of the dependent child', async () => {
  const stagingFailure = new Error('OriginalStoreStagingSyncFailure');
  let openings = 0, allowed = false, closes = 0;
  const {scratch, host} = await fixture({openStore(options, control, unused, bootstrap, original) {
    openings++;
    return openLocalPublicationStore(options, control, {async syncDirectory(directory: string) {
      if (!allowed && directory.endsWith('/staging')) throw stagingFailure;
      const handle = await openFile(directory, 'r');
      try { await handle.sync(); }
      finally { await handle.close(); }
    }}, bootstrap, original);
  }});
  const close = DatabaseSync.prototype.close;
  DatabaseSync.prototype.close = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['close']>) {
    closes++;
    if (!allowed) throw new Error('SameJournalNativeClosePending');
    return Reflect.apply(close, this, args);
  };
  try { await host.open({}); }
  finally { DatabaseSync.prototype.close = close; }
  let openingFailure: CleanupFailure | undefined,
    retained: Awaited<ReturnType<typeof retainInstalledHostInitializationFailure>> | undefined;
  try {
    await assert.rejects(host.openStore(), cause => {
      openingFailure = cause as CleanupFailure;
      assert.strictEqual((cause as CleanupFailure).primaryFailure, stagingFailure);
      return (cause as CleanupFailure).cleanupHandle.status().pending === true;
    });
    assert.equal(closes, 0);
    retained = await host.failInitialization(openingFailure);
    assert.strictEqual(retained.primaryFailure, stagingFailure);
    assert.equal(closes, 1, 'The same Journal must not wait behind the Store child it blocks');
    assert.equal(retained.cleanupHandle.status().pending, true);
    assert.equal(openingFailure!.cleanupHandle.status().pending, true);
    assert.equal(existsSync(join(scratch.path, 'publication/owner/owner.json')), true);
    allowed = true;
    const drained = await retained.cleanupHandle.retry();
    assert.equal(drained.pending, false, `Still held: ${drained.owners.join(', ')}; ${drained.errors
      .map(issue => String((issue as {error?: unknown} | null)?.error ?? issue)).join('; ')}`);
    assert.equal(openingFailure!.cleanupHandle.status().pending, false);
    assert.equal(existsSync(join(scratch.path, 'publication/owner/owner.json')), false);
    assert.equal(openings, 1);
    assert.equal(closes, 2);
  } finally {
    allowed = true;
    if (retained !== undefined) await retained.cleanupHandle.retry();
    else {
      await host.closeJournal();
      await openingFailure?.cleanupHandle?.retry();
      await host.closeOwnership();
    }
  }
  scratch.passed();
});
