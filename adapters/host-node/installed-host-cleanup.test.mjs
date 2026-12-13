import assert from 'node:assert/strict';
import './embedded-local-lifecycle.test.mjs';
import './embedded-local-close-public.test.mjs';
import './installed-host-fenced-close.test.mjs';
import test from 'node:test';
import fsPromises, {mkdir, mkdtemp, open, readFile, rm} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {compileFunction} from 'node:vm';
import {createServer} from 'node:http';
import {createClientHttpHandler} from './client-http.mjs';
import {parse} from 'acorn';
import {basename, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteContentEvidenceStartup, localSqliteFormat} from
  '../store-local/local-sqlite-format.generated.mjs';
import {assertStoreOwnerAvailable, assertStoreOwnerHeld} from
  '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {createInstalledHostShutdown,
  retainInstalledHostInitializationFailure} from
  './installed-host-cleanup.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
import {createPublicationContractControlFixture} from
  '../host-common/publication-contract-control.fixture.mjs';
import {openLocalPublicationStore} from
  '../store-local/publication-store.mjs';

const journalKeys = generateKeyPairSync('ed25519');
const journalAuthorization = Object.freeze({
  accountConfiguration: '{"account_id":"cleanup-fixture","entries":[],"version":"actql-execution-account-config/0.1"}',
  reviewers: [{keyId: 'journal-reviewer', reviewerId: 'reviewer', principalId: 'reviewer',
    publicKey: journalKeys.publicKey.export({type: 'spki', format: 'pem'})}],
  hostKey: {keyId: 'journal-host', privateKey: journalKeys.privateKey.export({type: 'pkcs8', format: 'pem'})},
});

test('observation read cleanup retains its retry phase and never closes a successful phase twice',async()=>{
  let closes=0;
  const shutdown=createInstalledHostShutdown({stop:()=>{},drain:()=>{},retire:()=>{},checkpoint:()=>{},
    journal:()=>{},source:()=>{},effect:()=>{},store:()=>{},ownerViews:()=>{
      if(++closes===1)throw new Error('ObservationReaderCloseFailure');
    }});
  let failure;
  await assert.rejects(shutdown.close(),error=>{
    failure=error;assert.equal(error.cleanupPending,true);return true;
  });
  assert.deepEqual(failure.cleanupHandle.status().pending,['ownerViews']);
  await failure.cleanupHandle.retry();
  assert.equal(closes,2);
  assert.deepEqual(shutdown.status().pending,[]);
  await shutdown.close();assert.equal(closes,2);
});

function initializesRequestJournalWriter(database, sql) {
  return sql === 'PRAGMA journal_mode = WAL' &&
    basename(database.location() ?? '') === 'client-requests.sqlite3';
}

const requestJournalFaults = {
  preparesWriter: () => false,
  executesWriter: initializesRequestJournalWriter,
};
const combinedJournalFaults = {
  preparesWriter: (database, sql) => isCombinedJournal(database) &&
    (sql === 'PRAGMA main.journal_mode = wal' || sql === 'PRAGMA main.journal_mode'),
  executesWriter: () => false,
  createsSchema: sql => sql.startsWith('CREATE TABLE actql_records('),
  preparesStatement: sql => sql === localSqliteFormat.copyExactRecord,
};

function isCombinedJournal(database) {
  return database.location()?.endsWith('/state/client.sqlite3') === true;
}

// Keep the real writer fault armed through cleanup. Format inspection has
// its own connection and cannot stand in for the selected writer.
function failJournalInitialization(t, phase, closeFailures, points) {
  const exec = DatabaseSync.prototype.exec;
  const prepare = DatabaseSync.prototype.prepare;
  const close = DatabaseSync.prototype.close;
  const databases = new Set();
  const primary = new Error(`Journal${phase}Failure`);
  const cleanup = new Error('RequestJournalInitializationCloseFailure');
  const calls = {schema: 0, prepare: 0, commit: 0, close: 0};
  let closeAllowed = false;
  DatabaseSync.prototype.exec = function(sql) {
    if (points.executesWriter(this, sql)) databases.add(this);
    const result = exec.call(this, sql);
    if (databases.has(this) && points.createsSchema(sql)) {
      calls.schema++;
      if (phase === 'schema') throw primary;
    }
    if (phase === 'commit' && databases.has(this) && sql === 'COMMIT' && ++calls.commit === 1) {
      throw primary;
    }
    return result;
  };
  DatabaseSync.prototype.prepare = function(sql) {
    if (points.preparesWriter(this, sql)) databases.add(this);
    if (databases.has(this) && points.preparesStatement(sql)) {
      calls.prepare++;
      if (phase === 'prepare') throw primary;
    }
    return prepare.call(this, sql);
  };
  DatabaseSync.prototype.close = function() {
    if (databases.has(this) && ++calls.close <= closeFailures && !closeAllowed) throw cleanup;
    return close.call(this);
  };
  const restore = () => {
    DatabaseSync.prototype.exec = exec;
    DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.close = close;
  };
  t.after(() => {
    restore();
    // Test failure must not leak a real SQLite connection either.
    for (const database of databases) if (database.isOpen) close.call(database);
  });
  return {primary, cleanup, calls, restore, allowClose() {closeAllowed = true;},
    assertClosed() {
      assert.equal(databases.size, 1);
      for (const database of databases) assert.equal(database.isOpen, false);
    }};
}

// Install before the constructor captures its native close. Arm only the
// original request writer selected by the WAL configuration.
function failJournalClose(t, failure, points = requestJournalFaults) {
  const exec = DatabaseSync.prototype.exec, close = DatabaseSync.prototype.close;
  const databases = new Set(); let armed = false, calls = 0;
  DatabaseSync.prototype.exec = function(sql) {
    if (points.executesWriter(this, sql)) databases.add(this);
    return Reflect.apply(exec, this, [sql]);
  };
  const prepare = DatabaseSync.prototype.prepare;
  DatabaseSync.prototype.prepare = function(sql) {
    if (points.preparesWriter(this, sql)) databases.add(this);
    return Reflect.apply(prepare, this, [sql]);
  };
  DatabaseSync.prototype.close = function() {
    if (armed && databases.has(this) && ++calls === 1) throw failure;
    return Reflect.apply(close, this, []);
  };
  t.after(() => {
    DatabaseSync.prototype.exec = exec; DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.close = close;
    for (const database of databases) if (database.isOpen) Reflect.apply(close, database, []);
  });
  return {arm() {assert.equal(databases.size, 1); armed = true;}, calls: () => calls,
    assertClosed() {for (const database of databases) assert.equal(database.isOpen, false);}};
}

test('request journal fences admission but retries a failed physical close',
  async t => {
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'request-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const failure = new Error('RequestJournalCloseFailure');
    const fault = failJournalClose(t, failure);
    const journal = openClientRequestJournal(directory);
    fault.arm();
    assert.throws(() => journal.close(), error => error === failure);
    assert.throws(() => journal.lookupRunDefinition({}, {}, {}),
      {code: 'ClientRequestJournalClosed'});
    journal.close();
    assert.equal(fault.calls(), 2);
    journal.close();
    assert.equal(fault.calls(), 2); fault.assertClosed();
  });

test('Checkpoint installation refuses non-string reviewer identities before key import', async () => {
  const {installRemoteCheckpoints} = await import('./fixtures/checkpoint-evidence.fixture.mjs');
  const publicKey = generateKeyPairSync('ed25519').publicKey.export({type: 'spki', format: 'pem'});
  let coercions = 0;
  const coercible = {[Symbol.toPrimitive]() { coercions++; return 'reviewer'; }};
  for (const [field, value] of [
    ['keyId', 17], ['reviewerId', 17], ['keyId', coercible], ['reviewerId', coercible],
  ]) {
    let keyReads = 0;
    const reviewer = {keyId: 'reviewer-key', reviewerId: 'reviewer', principalId: 'principal',
      [field]: value, get publicKey() { keyReads++; return publicKey; }};
    await assert.rejects(installRemoteCheckpoints({authorization: {reviewers: [reviewer]}}),
      {code: 'InvalidCheckpointReviewers'});
    assert.equal(keyReads, 0);
  }
  assert.equal(coercions, 0);
});

test('Checkpoint installation captures each valid reviewer identity once', async () => {
  const {installRemoteCheckpoints} = await import('./fixtures/checkpoint-evidence.fixture.mjs');
  const publicKey = generateKeyPairSync('ed25519').publicKey.export({type: 'spki', format: 'pem'});
  const reads = {keyId: 0, reviewerId: 0, principalId: 0};
  const reviewer = {
    get keyId() { reads.keyId++; return 'reviewer-key'; },
    get reviewerId() { reads.reviewerId++; return 'reviewer'; },
    get principalId() { reads.principalId++; return 'principal'; },
    publicKey,
  };
  // This separate guard follows valid reviewer admission and runs before any
  // runtime, Journal or provider work.
  await assert.rejects(installRemoteCheckpoints({authorization: {reviewers: [reviewer]}}),
    {code: 'InvalidRemoteHostKey'});
  assert.deepEqual(reads, {keyId: 1, reviewerId: 1, principalId: 1});
});

test('Checkpoint installation retains its journal before returning an owner',
  async t => {
    const {installRemoteCheckpoints} = await import('./fixtures/checkpoint-evidence.fixture.mjs');
    const {runtimeCore} = await import('../host-common/runtime-core.mjs');
    const moon = await import('../../_build/js/release/build/' +
      'connectors_builtin_node/connectors_builtin_node.js');
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'checkpoint-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const keys = generateKeyPairSync('ed25519');
    const primary = new Error('ReadResumeInstallationFailure');
    const closeFailure = new Error('CheckpointJournalCloseFailure');
    const close = DatabaseSync.prototype.close;
    let closeCalls = 0;
    DatabaseSync.prototype.close = function () {
      if (++closeCalls === 1) throw closeFailure;
      return close.call(this);
    };
    t.after(() => { DatabaseSync.prototype.close = close; });
    let reads = 0;
    const cid = `sha256:${'a'.repeat(64)}`;
    let failure;
    await assert.rejects(installRemoteCheckpoints({root: directory,
      namespaceId: 'namespace', authorityScopeCid: cid, ownerPrincipal: 'owner',
      siteKey: 'site', realizationKey: 'values', environmentCid: cid,
      contractControl: runtimeCore(moon).publicationControl,
      authorization: {
        reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
          principalId: 'reviewer', publicKey: keys.publicKey.export({
            type: 'spki', format: 'pem'})}],
        hostKey: {keyId: 'host-key', privateKey: keys.privateKey.export({
          type: 'pkcs8', format: 'pem'})},
      },
      source: {get context() {
        if (++reads === 2) throw primary;
        return undefined;
      }},
    }), error => {
      failure = error;
      assert.equal(error.primaryFailure, primary);
      assert.equal(error.cause, primary);
      assert.equal(error.cleanupPending, true);
      assert.equal(error.cleanupErrors[0].error, closeFailure);
      return true;
    });
    assert.equal(closeCalls, 1);
    const outer = await retainInstalledHostInitializationFailure(failure, {});
    assert.equal(outer.primaryFailure, primary);
    assert.equal(outer.cleanupPending, false);
    assert.equal(closeCalls, 2);
  });

test('installed Host exposes initialization cause and releases its Store lock',
  async t => {
    const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'failure-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    await assert.rejects(openInstalledRemoteHttpHost({directory,
      authenticate: () => 'owner', authorization: null}), error => {
      assert.equal(error.code, 'InstalledHostInitializationFailed');
      assert.equal(error.cause.code, 'InvalidRemoteHostAuthorization');
      assert.equal(error.primaryFailure, error.cause);
      assert.equal(error.cleanupPending, false);
      assert.deepEqual(error.cleanupHandle.status().owners, []);
      return true;
    });
    const host = await openInstalledRemoteHttpHost({directory,
      authenticate: () => 'owner'});
    await host.close();
  });

for (const [phase, closeFailures] of [
  ['schema', 0], ['schema', 1], ['schema', Infinity],
  ['prepare', 0], ['prepare', 1], ['prepare', Infinity], ['commit', Infinity],
]) {
  const closePending = closeFailures === Infinity;
  const title = `installed Host recovers combined Journal ${phase} failure through its wrapper`;
  const closeDescription = closeFailures === 0 ? 'after an immediate writer close'
    : 'after one failed writer close';
  test(closePending ? title : `${title} ${closeDescription}`, async t => {
    const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'combined-init-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const options = {directory, authenticate: () => 'owner', authorization: journalAuthorization};
    if (phase === 'prepare') await (await openInstalledRemoteHttpHost(options)).close();

    const fault = failJournalInitialization(t, phase, closeFailures, combinedJournalFaults);
    let failure;
    await assert.rejects(openInstalledRemoteHttpHost(options), error => {
      failure = error;
      assert.equal(error.code, 'InstalledHostInitializationFailed');
      if (phase === 'commit') {
        assert.equal(error.primaryFailure.code, 'LocalSqliteStoreCommitOutcomeUnknown');
        assert.equal(error.primaryFailure.cause, fault.primary);
      } else {
        assert.equal(error.primaryFailure, fault.primary);
      }
      assert.equal(error.cleanupPending, closePending);
      assert.equal(error.cleanupErrors.some(item => item.error === fault.cleanup), closeFailures !== 0);
      return true;
    });
    const attempts = fault.calls.close;
    assert.equal(fault.calls[phase], 1);
    assert.equal(failure.cleanupHandle.status().pending, closePending);
    const publication = join(directory, 'publication');
    if (closePending) {
      assert.ok(attempts >= 1);
      assertStoreOwnerHeld(publication);
      fault.allowClose();
      assert.equal((await failure.cleanupHandle.retry()).pending, false);
    } else {
      assert.equal(attempts, closeFailures + 1);
    }
    assertStoreOwnerAvailable(publication);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cleanupPending, false);
    assert.equal(fault.calls[phase], 1);
    assert.equal(fault.calls.close, attempts + Number(closePending));
    fault.assertClosed();
    fault.restore();

    if (phase === 'prepare') {
      const reopened = await openInstalledRemoteHttpHost(options);
      await reopened.close();
      await reopened.close();
    } else {
      // A failed first initialization cannot replace its original database.
      // An acknowledged schema rollback and a lost COMMIT response leave different originals.
      const databasePath = join(directory, 'state', 'client.sqlite3');
      const keyPath = join(directory, 'checkpoints', 'private-evidence.key');
      const bindingPath = join(directory, 'checkpoints', 'private-evidence-binding');
      const {namespace, key, bodyBytes} = localSqliteContentEvidenceStartup;
      function readStartupRecord(database) {
        return database.prepare(localSqliteFormat.observeSingletonRecord).get(namespace, key);
      }
      const database = new DatabaseSync(databasePath, {readOnly: true});
      try {
        const row = database.prepare("SELECT name FROM sqlite_schema WHERE name = 'actql_records'").get();
        assert.equal(row?.name, phase === 'commit' ? 'actql_records' : undefined);
        if (phase === 'commit') assert.equal(readStartupRecord(database)?.body_bytes, bodyBytes);
      } finally {
        database.close();
      }
      await assert.rejects(fsPromises.access(keyPath), {code: 'ENOENT'});
      await assert.rejects(fsPromises.access(bindingPath), {code: 'ENOENT'});
      if (phase === 'commit') {
        const original = await fsPromises.stat(databasePath);
        const reopened = await openInstalledRemoteHttpHost(options);
        try {
          const retained = await fsPromises.stat(databasePath);
          assert.equal(retained.dev, original.dev);
          assert.equal(retained.ino, original.ino);
          assert.equal((await fsPromises.stat(keyPath)).size, 32);
          await fsPromises.access(bindingPath);
          const observed = new DatabaseSync(databasePath, {readOnly: true});
          try {
            assert.equal(readStartupRecord(observed), undefined);
          } finally {
            observed.close();
          }
        } finally {
          await reopened.close();
        }
      } else {
        const original = await readFile(databasePath);
        await assert.rejects(openInstalledRemoteHttpHost(options));
        assert.deepEqual(await readFile(databasePath), original);
        await assert.rejects(fsPromises.access(keyPath), {code: 'ENOENT'});
        await assert.rejects(fsPromises.access(bindingPath), {code: 'ENOENT'});
      }
      assertStoreOwnerAvailable(publication);
    }
  });
}

test('initialization does not discard an unresolved primary cleanup owner',
  async () => {
    let closed = 0;
    const primary = Object.assign(new Error('PendingInitialization'),
      {cleanupPending: true});
    const failure = await retainInstalledHostInitializationFailure(primary,
      {journal: {close() { closed++; }}});
    assert.equal(failure.cleanupPending, true);
    assert.equal(closed, 0);
    await failure.cleanupHandle.retry();
    assert.equal(closed, 0);
    assert.equal(failure.cleanupPending, true);
  });

test('initialization keeps its primary error and retries independent closes',
  async () => {
    const primary = new Error('InitializationFailure');
    const journalFailure = new Error('JournalCloseFailure');
    const storeFailure = new Error('StoreCloseFailure');
    let retry = false;
    const calls = [];
    const failure = await retainInstalledHostInitializationFailure(primary, {
      journal: {close() {
        calls.push('journal');
        if (!retry) throw journalFailure;
      }},
      store: {async close() {
        calls.push('store');
        if (!retry) throw storeFailure;
      }},
    });
    assert.equal(failure.cause, primary);
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['journal', 'store']);
    assert.deepEqual(failure.cleanupErrors.map(item => item.error),
      [journalFailure, storeFailure]);
    assert.equal(failure.cleanupPending, true);
    retry = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cleanupPending, false);
    await failure.cleanupHandle.retry();
    assert.deepEqual(calls, ['journal', 'store', 'journal', 'store']);
  });

test('initialization retains journals and Store until active owners settle',
  async () => {
    const calls = [];
    let stopped = false;
    let drained = false;
    const failure = await retainInstalledHostInitializationFailure(
      new Error('CheckpointStartFailure'), {
        checkpoints: {
          async stop() {
            calls.push('stop');
            if (!stopped) throw new Error('StopPending');
          },
          async close() { calls.push('checkpoints'); },
        },
        dispatchOwner: {async drain() {
          calls.push('drain');
          if (!drained) throw new Error('DispatchCleanupPending');
        }},
        journal: {close() { calls.push('journal'); }},
        store: {async close() { calls.push('store'); }},
      });
    assert.deepEqual(calls, ['stop']);
    stopped = true;
    await failure.cleanupHandle.retry();
    assert.deepEqual(calls, ['stop', 'stop', 'drain']);
    assert.equal(failure.cleanupPending, true);
    drained = true;
    const first = failure.cleanupHandle.retry();
    const second = failure.cleanupHandle.retry();
    assert.equal(first, second);
    await Promise.all([first, second]);
    assert.deepEqual(calls,
      ['stop', 'stop', 'drain', 'drain', 'checkpoints', 'journal', 'store']);
    assert.equal(failure.cleanupPending, false);
  });

test('Source and Effect initialization cleanup retain independent owners',
  async () => {
    const primary = new Error('EffectInstallationFailed');
    let retry = false;
    const calls = [];
    const failure = await retainInstalledHostInitializationFailure(primary, {
      sourceProfile: {close() {
        calls.push('source');
        if (!retry) throw new Error('SourceCloseFailed');
      }},
      installedEffect: {close() {
        calls.push('effect');
        if (!retry) throw new Error('EffectCloseFailed');
      }},
    });
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['source', 'effect']);
    assert.deepEqual(failure.cleanupHandle.status().owners,
      ['source-profile', 'effect-profile']);
    retry = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(calls, ['source', 'effect', 'source', 'effect']);
  });

test('Host shutdown retries one failed adapter without closing another twice',
  async () => {
    const calls = [];
    let sourceReady = false;
    const shutdown = createInstalledHostShutdown({
      stop: () => calls.push('stop'),
      drain: () => calls.push('drain'),
      retire: () => calls.push('retire'),
      checkpoint: () => { calls.push('checkpoint'); return {}; },
      journal: () => calls.push('journal'),
      source: () => {
        calls.push('source');
        if (!sourceReady) throw new Error('SourceCloseFailed');
      },
      effect: () => calls.push('effect'),
      store: () => calls.push('store'),
    });
    await assert.rejects(shutdown.close(), error => {
      assert.equal(error.code, 'InstalledHostCleanupPending');
      assert.deepEqual(error.cleanupErrors.map(item => item.owner),
        ['source']);
      assert.deepEqual(error.cleanupHandle.status().pending, ['source']);
      return true;
    });
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store']);
    sourceReady = true;
    const first = shutdown.close();
    const second = shutdown.close();
    assert.equal(first, second);
    await first;
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store', 'source']);
    assert.deepEqual(shutdown.status().pending, []);
  });

test('Host shutdown retains a Store whose physical cleanup is pending',
  async () => {
    const calls = [];
    let storeReady = false;
    const shutdown = createInstalledHostShutdown({
      stop: () => calls.push('stop'),
      drain: () => calls.push('drain'),
      retire: () => calls.push('retire'),
      checkpoint: () => calls.push('checkpoint'),
      journal: () => calls.push('journal'),
      source: () => calls.push('source'),
      effect: () => calls.push('effect'),
      store: () => {
        calls.push('store');
        if (!storeReady) {
          throw Object.assign(new Error('PublicationStoreCleanupPending'),
            {code: 'PublicationStoreCleanupPending'});
        }
      },
    });
    let pending;
    await assert.rejects(shutdown.close(), error => {
      pending = error;
      assert.equal(error.code, 'InstalledHostCleanupPending');
      assert.equal(error.storeCleanupPending, true);
      assert.equal(error.cleanupPending, true);
      assert.deepEqual(error.cleanupHandle.status().pending, ['store']);
      return true;
    });
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store']);
    storeReady = true;
    const first = pending.cleanupHandle.retry();
    const second = pending.cleanupHandle.retry();
    assert.equal(first, second);
    assert.deepEqual(await first, {storeCleanupPending: false,
      pendingRetention: [], authorizationCleanupPending: false});
    assert.deepEqual(shutdown.status().pending, []);
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store', 'store']);
  });

test('real journal close failure retains only its Host cleanup owner',
  async t => {
    const root = fileURLToPath(new URL('../../_build/host-init/',
      import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'journal-close-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const injectedFailure = new Error('InjectedJournalCloseFailure');
    const fault = failJournalClose(t, injectedFailure);
    const journal = openClientRequestJournal(directory);
    fault.arm();
    const calls = [];
    const shutdown = createInstalledHostShutdown({
      stop: () => calls.push('stop'),
      drain: () => calls.push('drain'),
      retire: () => calls.push('retire'),
      checkpoint: () => calls.push('checkpoint'),
      journal: () => { calls.push('journal'); journal.close(); },
      source: () => calls.push('source'),
      effect: () => calls.push('effect'),
      store: () => calls.push('store'),
    });
    let pending;
    await assert.rejects(shutdown.close(), error => {
      pending = error;
      assert.equal(error.code, 'InstalledHostCleanupPending');
      assert.equal(error.cleanupErrors[0].error, injectedFailure);
      assert.deepEqual(error.cleanupHandle.status().pending, ['journal']);
      return true;
    });
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store']);
    assert.equal((await pending.cleanupHandle.retry()).storeCleanupPending,
      false);
    assert.deepEqual(shutdown.status().pending, []);
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store', 'journal']);
    assert.equal(fault.calls(), 2); fault.assertClosed();
    const reopened = openClientRequestJournal(directory);
    reopened.close();
  });

test('installed Host refuses requests after a failed physical close',
  async t => {
    const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
    const root = fileURLToPath(new URL('../../_build/host-init/',
      import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'host-close-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const injectedFailure = new Error('InjectedHostJournalCloseFailure');
    const fault = failJournalClose(t, injectedFailure, combinedJournalFaults);
    const host = await openInstalledRemoteHttpHost({directory,
      authenticate: () => 'owner', authorization: journalAuthorization});
    fault.arm();
    let pending;
    await assert.rejects(host.close(), error => {
      pending = error;
      assert.equal(error.cleanupPending, true);
      assert.ok(error.cleanupErrors.some(item =>
        item.error === injectedFailure));
      return true;
    });
    let status;
    let body;
    await host.handler({}, {writeHead(code) { status = code; },
      end(value) { body = value; }});
    assert.equal(status, 503);
    assert.deepEqual(JSON.parse(body), {code: 'ClientHostClosing'});
    assert.equal((await pending.cleanupHandle.retry()).storeCleanupPending,
      false);
    assert.equal(fault.calls(), 2); fault.assertClosed();
    const reopened = await openInstalledRemoteHttpHost({directory,
      authenticate: () => 'owner', authorization: journalAuthorization});
    await reopened.close();
  });

test('first Remote Host close joins the original post-EOF Request and Store FD',
  {timeout: 10000}, async t => {
    const latch = () => {
      let resolve;
      const promise = new Promise(done => { resolve = done; });
      return {promise, resolve};
    };
    const readEntered = latch(), allowRead = latch(), joinEntered = latch();
    const originalOpen = fsPromises.open;
    let store, server, reader, readFlight, handled, closing, lifetime;
    let storeCloses = 0, finishes = 0, fdAtStoreClose;
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'http-eof-close-'));
    t.after(async () => {
      allowRead.resolve();
      await Promise.allSettled([readFlight, handled, closing]);
      fsPromises.open = originalOpen;
      syncBuiltinESMExports();
      if (store !== undefined && !store.status().closed) await store.close();
      if (server !== undefined) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
      await rm(directory, {recursive: true, force: true});
    });
    store = await openLocalPublicationStore({directory,
      storeAuthorityCid: `sha256:${'a'.repeat(64)}`, capacityBytes: 1024 * 1024,
      maxObjectBytes: 65536, maxObjects: 100, maxContractNodes: 4096,
      maxContractDepth: 64}, createPublicationContractControlFixture());
    const wire = '{"answer":{"nullable":false,"type":"string"}}';
    const identity = 'sha256:' + createHash('sha256').update(wire).digest('hex');
    await store.putSemantic(wire, identity);
    const selected = join(directory, 'contracts', identity.slice(7) + '.json');
    fsPromises.open = async function(path, ...args) {
      const handle = await Reflect.apply(originalOpen, this, [path, ...args]);
      if (path === selected) {
        reader = handle;
        const stat = handle.stat;
        handle.stat = async function(...args) {
          readEntered.resolve();
          await allowRead.promise;
          return Reflect.apply(stat, this, args);
        };
      }
      return handle;
    };
    syncBuiltinESMExports();

    const hostSource = await readFile(new URL('./embedded-local.mjs', import.meta.url), 'utf8');
    const transport = parse(hostSource, {ecmaVersion: 'latest', sourceType: 'module'}).body
      .find(node => node.type === 'FunctionDeclaration' && node.id.name === 'installedRemoteHttpTransport');
    assert(transport);
    // Observe the actual handling collection's join, rather than sleeping or
    // supplying a different shutdown implementation. The function is unchanged.
    class Handling extends Set {
      [Symbol.iterator]() {
        assert.equal(this.size, 1);
        assert(this.has(handled));
        joinEntered.resolve();
        return super[Symbol.iterator]();
      }
    }
    const install = compileFunction('return (' + hostSource.slice(transport.start, transport.end) + ');',
      ['createClientHttpHandler', 'Set'])(createClientHttpHandler, Handling);
    const shutdown = createInstalledHostShutdown({
      stop() {}, drain() {}, retire() {}, checkpoint() {}, journal() {}, source() {}, effect() {},
      store() { storeCloses++; fdAtStoreClose = reader.fd; return store.close(); },
    });
    const host = install({diagnostic: {status: () => ({active: 0})}, hostOperations: {
      authorizeConnection: () => true,
      async deliverResult(_request, sink) {
        await sink.write(Buffer.from('{"value":1}\n'));
        await sink.finish();
      },
    }}, {authenticate: () => 'owner', loopbackHttp: true}, shutdown,
    (operation, original) => {
      assert.equal(operation, 'read');
      lifetime = Object.freeze({body: original,
        bindRequest(request) { assert.deepEqual(request.indexKey, original.ref); },
        beforeReply() {},
        async finish(terminal) {
          assert.equal(this, lifetime);
          assert.equal(terminal, 'returned');
          finishes++;
          readFlight = store.readSemanticBytes(identity, false);
          assert.equal((await readFlight).toString(), wire);
        },
      });
      return lifetime;
    });
    server = createServer((request, response) => {
      handled = host.handler(request, response);
      handled.catch(() => {});
    });
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const ref = {namespaceId: 'namespace', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
      runDefinitionCid: `sha256:${'b'.repeat(64)}`};
    const response = await fetch(`http://127.0.0.1:${server.address().port}/actql/client/0.1/read`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', runners: [], consentRefs: []},
        ref, resultName: 'answer', format: 'jsonl', attemptId: 'post-eof-original'}),
      signal: AbortSignal.timeout(3000),
    });
    assert.equal(response.status, 200);
    assert.equal(await response.text(), '{"value":1}\n\x1e');
    await readEntered.promise;
    assert(reader.fd >= 0, 'the original Request still holds its real Store FD after HTTP EOF');
    closing = host.close();
    const boundary = await Promise.race([joinEntered.promise.then(() => 'joined'),
      closing.then(() => 'closed', error => { throw error; })]);
    assert.equal(boundary, 'joined');
    assert.equal(storeCloses, 0);
    assert.equal(finishes, 1);
    assert(reader.fd >= 0);
    allowRead.resolve();
    await handled;
    assert.equal((await closing).storeCleanupPending, false);
    assert.equal(finishes, 1);
    assert.equal(storeCloses, 1, 'the first Host close succeeds without cleanup retry');
    assert.equal(fdAtStoreClose, -1, 'the original FD closes before Store retirement');
    assert.equal(store.status().closed, true);
    assert.deepEqual(shutdown.status().pending, []);
  });

test('real Store deletion owner completes before Host close retry',
  async t => {
    const root = fileURLToPath(new URL('../../_build/host-init/',
      import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'store-deletion-'));
    const schemaWire = '{"answer":{"nullable":false,"type":"string"}}';
    const schemaCid = `sha256:${createHash('sha256')
      .update(schemaWire).digest('hex')}`;
    const configuration = {
      directory,
      storeAuthorityCid: `sha256:${'a'.repeat(64)}`,
      capacityBytes: 1024 * 1024,
      maxObjectBytes: 64 * 1024,
      maxObjects: 100,
      maxContractNodes: 4096,
      maxContractDepth: 64,
    };
    const control = createPublicationContractControlFixture();
    let failDeletionSync = false;
    const durability = Object.freeze({
      async syncDirectory(path) {
        if (failDeletionSync && path === join(directory, 'contracts')) {
          failDeletionSync = false;
          throw Object.assign(new Error('injected deletion sync failure'),
            {code: 'EIO'});
        }
        const handle = await open(path, 'r');
        try { await handle.sync(); }
        finally { await handle.close(); }
      },
    });
    const store = await openLocalPublicationStore(configuration, control,
      durability);
    let schema;
    let reopened;
    t.after(async () => {
      await reopened?.close().catch(() => {});
      await schema?.prepared.retry().catch(() => {});
      await store.close().catch(() => {});
      await rm(directory, {recursive: true, force: true});
    });
    schema = await store.putPreparedResultSchema(schemaWire, schemaCid,
      `sha256:${'b'.repeat(64)}`);
    failDeletionSync = true;
    await assert.rejects(schema.prepared.release(), {code: 'EIO'});
    assert.equal(schema.prepared.status().pending, true);
    assert.equal(store.status().objectCount, 1);
    const calls = [];
    const shutdown = createInstalledHostShutdown({
      stop: () => calls.push('stop'),
      drain: () => calls.push('drain'),
      retire: () => calls.push('retire'),
      checkpoint: () => calls.push('checkpoint'),
      journal: () => calls.push('journal'),
      source: () => calls.push('source'),
      effect: () => calls.push('effect'),
      store: () => {
        calls.push('store');
        return store.close();
      },
    });
    let pending;
    await assert.rejects(shutdown.close(), error => {
      pending = error;
      assert.equal(error.code, 'InstalledHostCleanupPending');
      assert.equal(error.storeCleanupPending, true);
      assert.deepEqual(error.cleanupHandle.status().pending, ['store']);
      return true;
    });
    assert.equal(schema.prepared.status().pending, true);
    await assert.rejects(pending.cleanupHandle.retry(), error => {
      assert.equal(error.code, 'InstalledHostCleanupPending');
      assert.deepEqual(error.cleanupHandle.status().pending, ['store']);
      return true;
    });
    assert.equal(store.status().closed, false);
    assert.equal((await schema.prepared.retry()).pending, false);
    assert.equal((await pending.cleanupHandle.retry()).storeCleanupPending,
      false);
    assert.deepEqual(shutdown.status().pending, []);
    assert.deepEqual(calls, ['stop', 'drain', 'retire', 'checkpoint',
      'journal', 'source', 'effect', 'store', 'store', 'store']);
    reopened = await openLocalPublicationStore(configuration, control);
    assert.equal(reopened.status().closed, false);
  });

test('Host shutdown retains both installations behind a failed drain',
  async () => {
    const calls = [];
    let ready = false;
    const shutdown = createInstalledHostShutdown({
      stop: () => calls.push('stop'),
      drain: () => {
        calls.push('drain');
        if (!ready) throw new Error('DispatchStillOwned');
      },
      retire: () => calls.push('retire'),
      checkpoint: () => calls.push('checkpoint'),
      journal: () => calls.push('journal'),
      source: () => calls.push('source'),
      effect: () => calls.push('effect'),
      store: () => calls.push('store'),
    });
    let pending;
    await assert.rejects(shutdown.close(), error => {
      pending = error;
      assert.equal(error.message, 'DispatchStillOwned');
      assert.equal(error.cleanupPending, true);
      assert.ok(error.cleanupHandle.status().pending.includes('source'));
      assert.ok(error.cleanupHandle.status().pending.includes('effect'));
      return true;
    });
    assert.deepEqual(calls, ['stop', 'drain']);
    ready = true;
    await pending.cleanupHandle.retry();
    assert.deepEqual(calls, ['stop', 'drain', 'drain', 'retire',
      'checkpoint', 'journal', 'source', 'effect', 'store']);
  });

for (const kind of ['frozen', 'undefined']) {
  test(`installed Host preserves ${kind} combined Journal close failure and shutdown custody`, async t => {
    const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'combined-shutdown-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const primary = kind === 'frozen' ? Object.freeze(new Error('CombinedJournalCloseFailed')) : undefined;
    const fault = failJournalClose(t, primary, combinedJournalFaults);
    const host = await openInstalledRemoteHttpHost({directory,
      authenticate: () => 'owner', authorization: journalAuthorization});
    t.after(() => host.close());
    fault.arm();
    let failure;
    await assert.rejects(host.close(), error => {
      failure = error;
      assert.equal(error.cleanupPending, true);
      assert.ok(error.cleanupErrors.some(item => Object.hasOwn(item, 'error') && item.error === primary));
      assert.ok(error.cleanupHandle.status().pending.length > 0);
      return true;
    });
    const publication = join(directory, 'publication');
    assertStoreOwnerHeld(publication);
    await failure.cleanupHandle.retry();
    assert.deepEqual(failure.cleanupHandle.status().pending, []);
    assertStoreOwnerAvailable(publication);
    assert.equal(fault.calls(), 2);
    fault.assertClosed();
  });
}
