import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {prepareHostJournalInstallation} from './node-host-journal-installation.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
import {assertStoreOwnerHeld} from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {createHostObservationConnection, installHostObservation} from '../host-common/observation.mjs';

function initializationSyncs(directory, action, beforeDirectorySync = () => {}) {
  const original = {openSync: fs.openSync, closeSync: fs.closeSync, fsyncSync: fs.fsyncSync};
  const paths = new Map(), files = [], directories = [];
  fs.openSync = function(path, ...args) {
    const fd = Reflect.apply(original.openSync, this, [path, ...args]);
    paths.set(fd, path); return fd;
  };
  fs.closeSync = function(fd) {
    const result = Reflect.apply(original.closeSync, this, [fd]);
    paths.delete(fd); return result;
  };
  fs.fsyncSync = function(fd) {
    const stat = fs.fstatSync(fd), root = fs.statSync(directory);
    const isRoot = stat.isDirectory() && stat.dev === root.dev && stat.ino === root.ino;
    if (isRoot) beforeDirectorySync({files: [...files], directories: [...directories]});
    const result = Reflect.apply(original.fsyncSync, this, [fd]);
    if (isRoot) directories.push({files: [...files]});
    else if (typeof paths.get(fd) === 'string' && paths.get(fd).endsWith('-format.json')) files.push(paths.get(fd));
    return result;
  };
  syncBuiltinESMExports();
  try {return {result: action(), files, directories};}
  finally {Object.assign(fs, original); syncBuiltinESMExports();}
}

test('fresh Journal initialization shares one actual directory ACK after every original marker file ACK', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-journal-initial-sync-'));
  let journal;
  t.after(() => journal?.close());
  const observed = initializationSyncs(directory, () => journal = openClientRequestJournal(directory));
  assert.equal(observed.files.length, 8, 'all original marker files retain their real file fsync');
  assert.equal(new Set(observed.files).size, 8);
  assert.equal(observed.directories.length, 1, 'one real final directory ACK covers the fresh initialization');
  assert.deepEqual(observed.directories[0].files, observed.files, 'all marker ACKs precede the directory ACK');
  journal.close();
  const db = new DatabaseSync(join(directory, 'client-requests.sqlite3'), {readOnly: true});
  let authority;
  try {authority = db.prepare('SELECT * FROM client_submission_epoch_authority').get();}
  finally {db.close();}
  const reopened = initializationSyncs(directory, () => journal = openClientRequestJournal(directory));
  assert.equal(reopened.files.length, 0);
  assert.equal(reopened.directories.length, 0, 'unchanged reopen does not repeat initialization ACKs');
  journal.close();
  const after = new DatabaseSync(join(directory, 'client-requests.sqlite3'), {readOnly: true});
  try {assert.deepEqual(after.prepare('SELECT * FROM client_submission_epoch_authority').get(), authority);}
  finally {after.close();}
});

test('legacy Journal refusal issues no marker file or directory acknowledgement', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-journal-legacy-sync-'));
  const path = join(directory, 'client-requests.sqlite3');
  const legacy = new DatabaseSync(path);
  try {
    legacy.exec("CREATE TABLE client_requests(original TEXT); INSERT INTO client_requests VALUES ('original');");
  } finally {legacy.close();}
  fs.writeFileSync(join(directory, 'journal-format.json'), JSON.stringify({
    version: 'actql-client-request-journal/0.1', isolation: 'execution-namespace',
  }), {mode: 0o600});
  const names = fs.readdirSync(directory).sort();
  const bytes = names.map(name => fs.readFileSync(join(directory, name)));
  const observed = initializationSyncs(directory, () =>
    assert.throws(() => openClientRequestJournal(directory), {code: 'UnknownClientRequestJournalFormat'}));
  assert.deepEqual(observed.files, []);
  assert.deepEqual(observed.directories, []);
  assert.deepEqual(fs.readdirSync(directory).sort(), names);
  assert.deepEqual(names.map(name => fs.readFileSync(join(directory, name))), bytes);
});

for (const failClose of [false, true]) {
test(`failed fresh Journal directory ACK keeps original initialization cleanup with close ${failClose ? 'pending' : 'complete'}`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-journal-failed-sync-'));
  const originalOpen = DatabaseSync.prototype.open, originalClose = DatabaseSync.prototype.close;
  const primary = Object.assign(new Error('initial directory ACK failed'), {code: 'EIO'});
  const cleanup = new Error('original initialization close pending');
  let database, journal, failure, closes = 0, attempted = 0, authority;
  DatabaseSync.prototype.open = function() {
    const result = Reflect.apply(originalOpen, this, []); database = this; return result;
  };
  DatabaseSync.prototype.close = function() {
    if (this === database && ++closes === 1 && failClose) throw cleanup;
    return Reflect.apply(originalClose, this, []);
  };
  try {
    assert.throws(() => initializationSyncs(directory,
      () => journal = openClientRequestJournal(directory), ({files}) => {
        attempted++;
        assert.equal(files.length, 8, 'failure is at the final directory ACK, after actual file ACKs');
        authority = database.prepare('SELECT * FROM client_submission_epoch_authority').get();
        assert.equal(database.prepare('SELECT count(*) AS n FROM client_requests').get().n, 0);
        throw primary;
      }), error => {
      failure = error;
      if (!failClose) return error === primary;
      return error.primaryFailure === primary && error.cleanupHandle.status().pending === true;
    });
    assert.equal(journal, undefined, 'no Journal is published without its directory ACK');
    assert.equal(attempted, 1);
    assert.equal(closes, 1);
    assert.equal(database.isOpen, failClose);
    if (failClose) {
      assert.equal(failure.cleanupHandle.retry().pending, false);
      assert.equal(failure.cleanupHandle.retry().pending, false);
      assert.equal(closes, 2, 'same native connection closes exactly once successfully');
    }
    assert.equal(database.isOpen, false);
  } finally {
    DatabaseSync.prototype.open = originalOpen; DatabaseSync.prototype.close = originalClose;
    if (database?.isOpen) Reflect.apply(originalClose, database, []);
  }
  journal = openClientRequestJournal(directory);
  t.after(() => journal.close());
  const observer = new DatabaseSync(join(directory, 'client-requests.sqlite3'), {readOnly: true});
  try {
    assert.deepEqual(observer.prepare('SELECT * FROM client_submission_epoch_authority').get(), authority);
    assert.equal(observer.prepare('SELECT count(*) AS n FROM client_requests').get().n, 0);
  } finally {observer.close();}
});
}

async function selectedRowsFixture(t, openJournal = openClientRequestJournal) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-journal-selected-rows-'));
  const journal = openJournal(directory);
  t.after(() => journal.close());
  // Explicit request-control fixture, not Common issuance or authorization.
  // Native SQLite and the Journal's actual row-selection paths are unchanged.
  const keys = ['authorityScopeCid', 'requestId', 'programDefinitionCid',
    'parameterValuesCid', 'callerInputIntentCid', 'logicalRequestScopeCid', 'intentFingerprintCid'];
  const cid = digit => 'sha256:' + digit.repeat(64);
  const control = {clientRequestAdmitRecord(...fields) {
    return Object.freeze(Object.fromEntries(keys.map((key, index) => [key, fields[index]])));
  }, clientRequestRelation(a, b) {
    return keys.every(key => a[key] === b[key]) ? 1 : 2;
  }};
  for (const [method, key] of Object.entries({clientRequestAuthorityScopeCid: 'authorityScopeCid',
    clientRequestCallerId: 'requestId', clientRequestScopeCid: 'logicalRequestScopeCid',
    clientRequestIntentCid: 'intentFingerprintCid', clientRequestProgramCid: 'programDefinitionCid',
    clientRequestParametersCid: 'parameterValuesCid', clientRequestInputCid: 'callerInputIntentCid'})) {
    control[method] = value => value[key];
  }
  let selected;
  for (let index = 0; index < 16; index++) {
    const identity = Object.freeze(Object.fromEntries(keys.map((key, position) =>
      [key, position === 1 ? 'selected-request-' + index : position === 5
        ? 'sha256:' + (index + 32).toString(16).padStart(64, '0') : cid(String(position))])));
    const accepted = journal.accept(identity, {namespaceId: 'selected-rows',
      runDefinitionCid: 'sha256:' + index.toString(16).padStart(64, '0'),
      lookupExpiresAt: '2099-01-01T00:00:00.000Z'}, control);
    selected ??= {ref: accepted.ref, key: {namespaceId: accepted.ref.namespaceId,
      authorityScopeCid: identity.authorityScopeCid, requestId: identity.requestId}};
  }
  const records = [];
  const observer = installHostObservation(createHostObservationConnection({
    deliver: record => records.push(record), events: {level: 'diagnostic'},
    measurements: {include: ['rows']}, include: ['run'],
  }));
  journal.installObservationProjection(observer);
  t.after(() => observer.close());
  return {journal, control, observer, records, ...selected};
}

const selectedRowTrace = {traceId: '1'.repeat(32), spanId: '2'.repeat(16), traceFlags: 1};

test('Journal selected-row observations count actual target rows without traversing other Runs', async t => {
  const f = await selectedRowsFixture(t);
  await f.observer.run('read', selectedRowTrace, () => {
    for (let index = 0; index < 2; index++) {
      assert.throws(() => f.journal.markPhysicalClose(f.ref), {code: 'ClientRunStopObservationDenied'});
    }
    assert.equal(f.journal.lookupRunDefinition({...f.ref,
      runDefinitionCid: 'sha256:' + 'f'.repeat(64)}, f.control, {}), undefined);
  });
  await f.observer.close();
  const rows = f.records.filter(record => record.event === 'selected_rows_observed');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].attributes['actql.rows.returned'], 2);
  assert.equal(rows[0].attributes['actql.rows.unrelated'], 0);
  assert.equal(rows[0].attributes['actql.rows.owner'], 'request-journal');
  assert.equal(rows[0].attributes['actql.rows.coverage'], 'selected-returned');
  assert.equal(rows[0].attributes['actql.run.definition_cid'], undefined,
    'Distinct selected refs must not borrow an eventual or earlier Run identity');
  assert.deepEqual(rows[0].parent, selectedRowTrace);
});

test('Journal selected-row observations retain unknown classification before a Run is selected', async t => {
  const f = await selectedRowsFixture(t);
  await f.observer.run('read', selectedRowTrace, () => {
    assert.deepEqual(f.journal.lookup(f.key, f.control).ref, f.ref);
    assert.equal(f.journal.lookupReconciliationState(f.ref), undefined);
    assert.equal(f.journal.lookupReconciliationState({...f.ref,
      runDefinitionCid: 'sha256:' + 'f'.repeat(64)}), undefined);
  });
  await f.observer.close();
  const rows = f.records.filter(record => record.event === 'selected_rows_observed');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].attributes['actql.rows.returned'], 2,
    'A present row with a null reconciliation field is still one materialized row');
  assert.equal(rows[0].attributes['actql.rows.selection'], 'mixed-selected');
  assert.equal(Object.hasOwn(rows[0].attributes, 'actql.rows.unrelated'), false);
  assert.equal(Object.hasOwn(rows[0].attributes, 'actql.run.definition_cid'), false);
});

test('Journal selected-row observations do not turn refused or failed reads into empty results', async t => {
  const f = await selectedRowsFixture(t);
  await f.observer.run('read', selectedRowTrace, () => {
    assert.throws(() => f.journal.lookupReconciliationState({}), {code: 'InvalidClientRunLookup'});
    f.journal.close();
    assert.throws(() => f.journal.lookupReconciliationState(f.ref), {code: 'ClientRequestJournalClosed'});
  });
  await f.observer.close();
  assert.equal(f.records.filter(record => record.event === 'selected_rows_observed').length, 0);
});

test('Journal selected-row observations retain the native get receiver and do not report a failed get as zero', async t => {
  const prepare = DatabaseSync.prototype.prepare;
  const failure = new Error('SelectedNativeGetFailed');
  let selected, failNext = false, gets = 0, replacements = 0;
  const f = await selectedRowsFixture(t, directory => {
    DatabaseSync.prototype.prepare = function(sql) {
      const statement = Reflect.apply(prepare, this, [sql]);
      if (sql.includes('FROM client_requests') &&
          sql.includes('WHERE namespace_id = ? AND authority_scope_cid = ? AND')) {
        const get = statement.get;
        selected = statement;
        statement.get = function(...parameters) {
          assert.strictEqual(this, statement);
          gets++;
          if (failNext) throw failure;
          return Reflect.apply(get, this, parameters);
        };
      }
      return statement;
    };
    try {return openClientRequestJournal(directory);}
    finally {DatabaseSync.prototype.prepare = prepare;}
  });
  assert(selected);
  selected.get = () => {replacements++; throw new Error('ReplacementMustNotRun');};
  failNext = true;
  await f.observer.run('read', selectedRowTrace, () => {
    assert.throws(() => f.journal.lookupRunDefinition(f.ref, f.control, {}), error => {
      assert.equal(error.code, 'ClientRequestLookupUnknown');
      assert.strictEqual(error.cause, failure);
      return true;
    });
  });
  assert.equal(gets, 1);
  assert.equal(replacements, 0);
  await f.observer.close();
  assert.equal(f.records.filter(record => record.event === 'selected_rows_observed').length, 0);
});

test('standalone Journal keeps directory admission separate from accepted row projection', async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-strict-journal-row-'));
    const journal = openClientRequestJournal(directory);
    t.after(() => journal.close());
  // Explicit request-control protocol fixture only. SQLite transactions,
  // Store exclusion and row projection are real; no Common authority or
  // whole Host execution is supplied by these synthetic identity fields.
  const keys = ['authorityScopeCid', 'requestId', 'programDefinitionCid',
    'parameterValuesCid', 'callerInputIntentCid', 'logicalRequestScopeCid',
    'intentFingerprintCid'];
  const cid = digit => 'sha256:' + digit.repeat(64);
  const identity = Object.freeze(Object.fromEntries(keys.map((key, index) =>
    [key, index === 1 ? 'ordinary-row-request' : cid(String(index))])));
  const control = {clientRequestAdmitRecord(...fields) {
    return Object.freeze(Object.fromEntries(keys.map((key, index) => [key, fields[index]])));
  }, clientRequestRelation(a, b) {
    return keys.every(key => a[key] === b[key]) ? 1 : 2;
  }};
  for (const [method, key] of Object.entries({clientRequestAuthorityScopeCid: 'authorityScopeCid',
    clientRequestCallerId: 'requestId', clientRequestScopeCid: 'logicalRequestScopeCid',
    clientRequestIntentCid: 'intentFingerprintCid', clientRequestProgramCid: 'programDefinitionCid',
    clientRequestParametersCid: 'parameterValuesCid', clientRequestInputCid: 'callerInputIntentCid'})) {
    control[method] = value => value[key];
  }
  const input = {namespaceId: 'ordinary-row', runDefinitionCid: cid('a'),
    lookupExpiresAt: '2099-01-01T00:00:00.000Z'};
  const first = journal.accept(identity, input, control);
  const key = {namespaceId: input.namespaceId, authorityScopeCid: identity.authorityScopeCid,
    requestId: identity.requestId};
  assert.deepEqual(journal.lookup(key, control).ref, first.ref);
  assert.deepEqual(journal.accept(identity, input, control).ref, first.ref);
  assert.equal(journal.lookup(key, control).revision, first.revision);
  journal.close();
  const reopened = openClientRequestJournal(directory);
  try {assert.deepEqual(reopened.lookup(key, control).ref, first.ref);}
  finally {reopened.close();}
});

async function rootFixture() {
  const root = await mkdtemp(join(tmpdir(), 'actql-installed-journal-'));
  const open = () => prepareHostJournalInstallation(Object.freeze({
    host: {}, installation: {root}, generation: {}, supplier() {}, moduleLifetime: import.meta,
  }));
  return {root, open};
}

test('installed Journal serializes a shared root and releases ownership on close', async t => {
  const {root, open} = await rootFixture();
  const first = await open();
  const other = await open();
  t.after(async () => {await other.close(); await first.close();});
  const opening = first.prepareCanonicalRoot();
  assert.strictEqual(first.prepareCanonicalRoot(), opening);
  assert.equal(await opening, 'fresh');
  assertStoreOwnerHeld(join(root, 'publication'));
  await assert.rejects(other.prepareCanonicalRoot(), {code: 'PublicationStoreBusy'});
  assert.equal((await other.close()).pending, false);
  assert.equal((await first.close()).pending, false);
  const reopened = await open();
  try {assert.equal(await reopened.prepareCanonicalRoot(), 'fresh');}
  finally {assert.equal((await reopened.close()).pending, false);}
});

test('installed Journal forwards the same prepared Store ownership exactly once', async () => {
  const {root, open} = await rootFixture();
  const view = await open();
  try {
    assert.throws(() => view.publicationOwnership(), /ForeignInstalledHostPublicationOwnership/u);
    assert.equal(await view.prepareCanonicalRoot(), 'fresh');
    const prepared = view.privateEvidenceInitializationOwnership();
    assert.strictEqual(view.publicationOwnership(), prepared);
    assert.throws(() => view.publicationOwnership(), /ForeignInstalledHostPublicationOwnership/u);
    assertStoreOwnerHeld(join(root, 'publication'));
  } finally {assert.equal((await view.close()).pending, false);}
  assert.throws(() => view.assertCurrent());
});

test('installed Journal close retains a pending Store acquisition until it is released', async () => {
  const {root, open} = await rootFixture();
  const first = await open();
  const publication = join(root, 'publication');
  const entered = Promise.withResolvers();
  const allow = Promise.withResolvers();
  const mkdir = fs.promises.mkdir;
  fs.promises.mkdir = async function(path, ...args) {
    if (path === publication) {
      entered.resolve();
      await allow.promise;
    }
    return Reflect.apply(mkdir, this, [path, ...args]);
  };
  syncBuiltinESMExports();
  try {
    const acquisition = first.prepareCanonicalRoot();
    await Promise.race([entered.promise, acquisition]);
    const refused = assert.rejects(acquisition);
    let finished = false;
    const closing = first.close().then(result => {finished = true; return result;});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(finished, false);
    allow.resolve();
    await refused;
    assert.equal((await closing).pending, false);
    const successor = await open();
    try {assert.equal(await successor.prepareCanonicalRoot(), 'fresh');}
    finally {assert.equal((await successor.close()).pending, false);}
  } finally {
    allow.resolve();
    fs.promises.mkdir = mkdir;
    syncBuiltinESMExports();
    await first.close();
  }
});
