import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {prepareHostJournalInstallation} from './node-host-journal-installation.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
import {assertStoreOwnerHeld} from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {open} from '../../packages/node/index.mjs';
import {createHostObservationConnection} from '@actql/local-node/observation';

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

test('installed Journal counts only selected Run rows and emits no count for refused status', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-selected-rows-'));
  const records = [];
  const observation = createHostObservationConnection({include: ['run'], correlation: {include: ['run']},
    events: {level: 'diagnostic'}, measurements: {include: ['rows']}, deliver: record => records.push(record)});
  let host;
  t.after(async () => {
    await host?.close();
    await rm(directory, {recursive: true, force: true});
  });
  host = await open({stateDir: directory, installation: {observation}});
  const targets = [];
  for (const id of [1, 2, 3]) {
    const run = await host.startSource(`SELECT ${id} AS id`, {format: 'sql'});
    const complete = await run.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(complete.status, 'succeeded');
    targets.push({run, complete});
  }
  const selected = targets[0];
  const reread = await (await host.attach(selected.run.ref)).status();
  assert.equal(reread.run_id, selected.complete.run_id);
  assert.equal(reread.status, 'succeeded');
  const foreign = {...selected.run.ref, runDefinitionCid: 'sha256:' + 'f'.repeat(64)};
  await assert.rejects(host.attach(foreign), {code: 'ClientRunAttachDenied'});
  await host.close();
  const rows = records.filter(record => record.event === 'selected_rows_observed');
  const expected = [...targets, selected].map(({run}) => run.ref.runDefinitionCid).sort();
  assert.deepEqual(rows.map(row => row.attributes['actql.run.definition_cid']).sort(), expected);
  for (const {attributes} of rows) {
    assert.equal(attributes['actql.rows.returned'], 1);
    assert.equal(attributes['actql.rows.selection'], 'run-definition');
    assert.equal(attributes['actql.rows.coverage'], 'selected-returned');
  }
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
