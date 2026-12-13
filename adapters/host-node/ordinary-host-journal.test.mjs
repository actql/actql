import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {mkdtemp, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {prepareHostJournalInstallation} from './node-host-journal-installation.mjs';
import {assertStoreOwnerHeld} from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {open} from '../../packages/node/index.mjs';
import {createHostObservationConnection} from '@actql/local-node/observation';

async function withStateDirectorySync(directory, action, beforeSync = () => {}) {
  const original = {openSync: fs.openSync, closeSync: fs.closeSync, fsyncSync: fs.fsyncSync};
  const paths = new Map();
  let acknowledged = 0;
  fs.openSync = function(path, ...args) {
    const fd = Reflect.apply(original.openSync, this, [path, ...args]);
    paths.set(fd, path);
    return fd;
  };
  fs.closeSync = function(fd) {
    try {return Reflect.apply(original.closeSync, this, [fd]);}
    finally {paths.delete(fd);}
  };
  fs.fsyncSync = function(fd) {
    const selected = paths.get(fd) === directory;
    if (selected) beforeSync();
    const result = Reflect.apply(original.fsyncSync, this, [fd]);
    if (selected) acknowledged++;
    return result;
  };
  syncBuiltinESMExports();
  try {
    await action();
    return acknowledged;
  } finally {
    Object.assign(fs, original);
    syncBuiltinESMExports();
  }
}

function originalJournalRecords(database) {
  const rows = database.prepare('SELECT namespace, record_key, revision, body FROM actql_records ORDER BY namespace, record_key').all();
  assert(rows.length > 0, 'The combined Journal has its initial records');
  return rows.map(({body, ...header}) => ({
    ...header, digest: createHash('sha256').update(body).digest('hex'),
  }));
}

test('installed Journal commits its original records before one directory acknowledgement', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-combined-directory-ack-')));
  t.after(() => rm(root, {recursive: true, force: true}));
  const state = join(root, 'state');
  const readback = () => {
    const database = new DatabaseSync(join(state, 'client.sqlite3'), {readOnly: true});
    try {return originalJournalRecords(database);}
    finally {database.close();}
  };
  let original;
  const openAndClose = async () => {const host = await open({stateDir: root}); await host.close();};
  assert.equal(await withStateDirectorySync(state, openAndClose, () => {original = readback();}), 1);
  const issuance = ({namespace, record_key}) => namespace === 'client_submission_epoch' && record_key === 'authority';
  const startupPending = ({namespace, record_key}) => namespace === 'client_content_evidence_startup' && record_key === 'pending';
  const originalRecords = original.filter(record => !issuance(record) && !startupPending(record));
  const originalAuthority = original.filter(issuance);
  assert.equal(originalAuthority.length, 1);
  assert.equal(original.filter(startupPending).length, 1);
  const afterFreshOpen = readback();
  assert.equal(afterFreshOpen.filter(startupPending).length, 0);
  assert.deepEqual(afterFreshOpen.filter(record => !issuance(record)), originalRecords);
  assert.equal(afterFreshOpen.find(issuance).revision, originalAuthority[0].revision + 1);
  assert.equal(await withStateDirectorySync(state, openAndClose), 0);
  const afterColdOpen = readback();
  assert.equal(afterColdOpen.filter(startupPending).length, 0);
  assert.deepEqual(afterColdOpen.filter(record => !issuance(record)), originalRecords);
  assert.equal(afterColdOpen.find(issuance).revision, afterFreshOpen.find(issuance).revision + 1);
});

for (const failFirstClose of [false, true]) {
  test(`a refused combined Journal directory acknowledgement retains its original cause and ${failFirstClose ? 'retries' : 'closes'} the connection`, async t => {
    const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-combined-directory-refusal-')));
    t.after(() => rm(root, {recursive: true, force: true}));
    const state = join(root, 'state'), path = join(state, 'client.sqlite3');
    const openNative = DatabaseSync.prototype.open, closeNative = DatabaseSync.prototype.close;
    const primary = Object.assign(new Error('initial directory acknowledgement refused'), {code: 'EIO'});
    const cleanup = new Error('initial Journal close refused');
    let database, opens = 0, closes = 0, calls = 0, failure;
    t.mock.method(DatabaseSync.prototype, 'open', function(...args) {
      const result = Reflect.apply(openNative, this, args);
      if (this.location('main') === path) {database = this; opens++;}
      return result;
    });
    t.mock.method(DatabaseSync.prototype, 'close', function(...args) {
      if (this === database && ++closes === 1 && failFirstClose) throw cleanup;
      return Reflect.apply(closeNative, this, args);
    });
    const openRejected = () => assert.rejects(open({stateDir: root}), cause => {
      failure = cause;
      return cause.code === 'InstalledHostInitializationFailed' && cause.primaryFailure === primary;
    });
    assert.equal(await withStateDirectorySync(state, openRejected, () => {
      calls++;
      assert(database);
      assert.equal(database.isTransaction, false);
      assert(originalJournalRecords(database).every(row => row.namespace !== 'client_runs'));
      throw primary;
    }), 0);
    assert.equal(calls, 1);
    assert.equal(opens, 1);
    assert.equal(closes, failFirstClose ? 2 : 1);
    assert.equal(database.isOpen, false);
    if (failFirstClose) {
      assert(failure.cleanupErrors.some(error => error.error === cleanup));
      assert.equal((await failure.cleanupHandle.retry()).pending, false);
      assert.equal(closes, 2);
    }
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
