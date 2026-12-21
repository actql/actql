import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {mkdtempSync, rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';
import {localSqliteCombinedFormat, localSqliteObservationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {openClientObservationStorage} from './client-observation-journal.mjs';
import {createJournalObservationConnection} from './client-request-journal-sql.mjs';

const ref = {namespaceId: 'local', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
const context = {traceId: '1'.repeat(32), spanId: '2'.repeat(16), traceFlags: 1};
const binding = {ref, scope: 'local', revision: 'metadata/0.1'};
const charge = {...binding, bytes: 10, maxRecords: 2, maxBytes: 20};
function setup(path: string) {
  const db = new DatabaseSync(path);
  if (!db.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get()) {
    for (const name of ['actql_records', 'actql_client_run_definition_unique']) {
      const entry = localSqliteCombinedFormat.catalog.find(candidate => candidate.name === name);
      assert.ok(entry);
      db.exec(entry.ddl);
    }
    for (const entry of localSqliteObservationFormat.catalog) db.exec(entry.ddl);
    db.exec(localSqliteObservationFormat.seed);
  }
  const accepted = db.prepare(localSqliteObservationFormat.readRunRequest);
  return {db, storage: openClientObservationStorage(db, createSqliteTransaction(db, 'Fixture'), () => original => {
    const row = accepted.get(original.runDefinitionCid, original.namespaceId);
    if (typeof row?.request !== 'string') return undefined;
    const request = JSON.parse(row.request);
    return request.authority_scope_cid === original.authorityScopeCid ? request.caller_request_id : undefined;
  })};
}
function admit(db: DatabaseSync, original = ref, requestId = 'original') {
  db.prepare(localSqliteCombinedFormat.insertRecord).run('client_runs', original.runDefinitionCid,
    Buffer.from(JSON.stringify({run_definition: JSON.stringify({scope_id: original.namespaceId,
      run_definition_cid: original.runDefinitionCid}), request: JSON.stringify({
      authority_scope_cid: original.authorityScopeCid, caller_request_id: requestId})})));
}
const acceptedRuns = (db: DatabaseSync) => db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get()!.n;

test('budget survives real database reopen with exact request and context binding', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-observation-'));
  let opened: ReturnType<typeof setup> | undefined;
  try {
    const path = join(directory, 'journal.sqlite3');
    opened = setup(path);
    admit(opened.db);
    opened.storage.initialize({...binding, requestId: 'original',
      context: {...context, baggage: {secret: 'SECRET'}}});
    assert.deepEqual(opened.storage.consume(charge), {accepted: true, context});
    opened.db.close();
    opened = setup(path);
    assert.deepEqual(opened.storage.consume(charge), {accepted: true, context});
    assert.deepEqual(opened.storage.consume(charge), {accepted: false});
    assert.throws(() => opened!.storage.initialize({...binding, requestId: 'original'}));
    assert.equal(opened.storage.consume({...charge, revision: 'other'}), undefined);
  } finally {
    opened?.db.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

test('missing, tampered and foreign custody cannot mint a fresh budget', () => {
  const {db, storage} = setup(':memory:');
  try {
    admit(db);
    assert.equal(storage.consume(charge), undefined);
    assert.throws(() => storage.initialize({...binding, requestId: 'foreign'}));
    storage.initialize({...binding, requestId: 'original', context});
    db.prepare('UPDATE client_observation_runs SET context_json = ?')
      .run(JSON.stringify({...context, baggage: 'secret'}));
    assert.equal(storage.consume(charge), undefined);
    db.exec("UPDATE client_observation_runs SET context_json = NULL, caller_request_id = 'foreign'");
    assert.equal(storage.consume(charge), undefined);
    assert.equal(db.prepare('SELECT records FROM client_observation_runs').get()!.records, 0);
    assert.equal(acceptedRuns(db), 1);
  } finally { db.close(); }
});

test('Host custody capacity refuses only extra observations, never original requests', () => {
  const {db, storage} = setup(':memory:');
  try {
    admit(db);
    storage.initialize({...binding, requestId: 'original', context, maxRuns: 1});
    const next = {...ref, runDefinitionCid: `sha256:${'c'.repeat(64)}`};
    admit(db, next, 'next');
    assert.throws(() => storage.initialize({...binding, ref: next,
      requestId: 'next', maxRuns: 1}), {message: 'ObservationBudgetUnavailable'});
    assert.equal(db.prepare('SELECT count(*) AS n FROM client_observation_runs').get()!.n, 1);
    assert.equal(acceptedRuns(db), 2);
    db.prepare('UPDATE client_observation_runs SET context_json = ?').run('x'.repeat(1024));
    assert.equal(storage.consume(charge), undefined, 'oversized custody is not parsed as context');
  } finally { db.close(); }
});

test('unchanged Owner facts survive reopen without spending another Run allowance', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-observation-facts-'));
  let opened: ReturnType<typeof setup> | undefined;
  try {
    const path = join(directory, 'journal.sqlite3');
    opened = setup(path);
    admit(opened.db);
    opened.storage.initialize({...binding, requestId: 'original', context});
    const first = {...charge, ownerFactKey: 'succeeded;7;1;?'};
    assert.deepEqual(opened.storage.consume(first), {accepted: true, context});
    assert.deepEqual(opened.storage.consume(first), {accepted: false, repeated: true});
    opened.db.close();
    opened = setup(path);
    assert.deepEqual(opened.storage.consume(first), {accepted: false, repeated: true});
    assert.deepEqual(opened.storage.consume({...first, ownerFactKey: 'succeeded;7;0;1'}),
      {accepted: true, context});
    assert.deepEqual(opened.storage.consume({...first, ownerFactKey: 'succeeded;7;0;1'}),
      {accepted: false, repeated: true}, 'the same fact remains suppressed at the exact limit');
    assert.deepEqual(opened.storage.consume({...first, ownerFactKey: 'succeeded;8;0;1'}),
      {accepted: false}, 'a changed revision cannot bypass the exhausted allowance');
    assert.deepEqual(opened.db.prepare('SELECT records, bytes FROM client_observation_runs').get(),
      Object.assign(Object.create(null), {records: 2, bytes: 20}));
  } finally {
    opened?.db.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

test('the combined Journal keeps exact cumulative byte limits above the signed 32-bit range', () => {
  const {db, storage} = setup(':memory:');
  try {
    admit(db);
    storage.initialize({...binding, requestId: 'original'});
    const bytes = 2 ** 31 + 1;
    const limit = {...charge, bytes, maxBytes: bytes + 1};
    assert.deepEqual(storage.consume(limit), {accepted: true, context: undefined});
    assert.deepEqual(storage.consume({...limit, bytes: 2}), {accepted: false});
    assert.deepEqual(storage.consume({...limit, bytes: 1}), {accepted: true, context: undefined});
    assert.deepEqual(storage.consume({...limit, bytes: 0}), {accepted: false});
    assert.equal(db.prepare('SELECT bytes FROM client_observation_runs').get()!.bytes, bytes + 1);
  } finally { db.close(); }
});

test('a lost telemetry COMMIT reply disables that writer while the semantic connection stays usable', () => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-observation-commit-'));
  const path = join(directory, 'journal.sqlite3');
  const primary = setup(path);
  primary.db.exec('PRAGMA journal_mode = WAL');
  const secondary = new DatabaseSync(path);
  try {
    admit(primary.db);
    let loseCommit = false;
    const transaction = createSqliteTransaction({
      get isTransaction() { return secondary.isTransaction; },
      exec(sql) {
        secondary.exec(sql);
        if (loseCommit && sql === 'COMMIT') throw new Error('ObservationCommitReplyLost');
      },
    }, 'ClientObservation');
    const storage = openClientObservationStorage(secondary, transaction, () => () => 'original');
    storage.initialize({...binding, requestId: 'original'});
    loseCommit = true;
    const fact = {...charge, ownerFactKey: 'succeeded;7;0;1'};
    assert.throws(() => storage.consume(fact), {code: 'ClientObservationCommitOutcomeUnknown'});
    assert.throws(() => storage.consume(fact), {message: 'ObservationBudgetUnavailable'});

    const primaryTransaction = createSqliteTransaction(primary.db, 'OriginalJournal');
    primaryTransaction.run(() => admit(primary.db, {...ref, runDefinitionCid: `sha256:${'c'.repeat(64)}`}, 'next'));
    assert.equal(acceptedRuns(primary.db), 2);
    assert.deepEqual(primary.storage.consume(fact), {accepted: false, repeated: true});
    assert.equal(primary.db.prepare('SELECT records FROM client_observation_runs').get()!.records, 1);
  } finally {
    secondary.close();
    primary.db.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

test('observation cursor is scoped and damaged custody cannot reset a budget', () => {
  const {db, storage} = setup(':memory:');
  try {
    admit(db);
    storage.initialize({...binding, requestId: 'original', context});
    const next = {...ref, runDefinitionCid: `sha256:${'c'.repeat(64)}`};
    admit(db, next, 'next');
    storage.initialize({...binding, ref: next, requestId: 'next', context});
    const first = {...charge, ownerFactKey: 'running;1;?;?'};
    assert.deepEqual(storage.consume(first), {accepted: true, context});
    assert.deepEqual(storage.consume({...first, ref: next}), {accepted: true, context},
      'equal facts on different Runs remain independent');
    assert.equal(storage.consume({...first, scope: 'other'}), undefined);
    assert.throws(() => storage.consume({...first, ownerFactKey: 'SECRET'.repeat(100)}),
      {message: 'ObservationBudgetUnavailable'});
    db.prepare('UPDATE client_observation_runs SET owner_fact_key = ? WHERE run_definition_cid = ?')
      .run('x'.repeat(1024), ref.runDefinitionCid);
    assert.equal(storage.consume(first), undefined);
    assert.equal(db.prepare('SELECT sum(records) AS n FROM client_observation_runs').get()!.n, 2);
    assert.equal(acceptedRuns(db), 2);
  } finally { db.close(); }
});


test('a failed secondary open retains its original native receiver until close', t => {
  const nativeOpen = DatabaseSync.prototype.open;
  const nativeClose = DatabaseSync.prototype.close;
  const primary = new Error('OriginalObservationOpenFailed');
  const owner = createJournalObservationConnection(':memory:', () => undefined,
    undefined, undefined, undefined, undefined, undefined, () => assert.fail('The refused open cannot bind a request'));
  const opened: DatabaseSync[] = [];
  const closed: DatabaseSync[] = [];
  t.mock.method(DatabaseSync.prototype, 'open', function(this: DatabaseSync) {
    Reflect.apply(nativeOpen, this, []);
    opened.push(this);
    throw primary;
  });
  t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
    closed.push(this);
    return Reflect.apply(nativeClose, this, []);
  });
  try {
    assert.throws(() => owner.observationStorage(), (error: unknown) => error === primary);
    assert.equal(owner.observationAttempted, true);
    assert.equal(owner.observationDatabaseClosed, false);
    assert.equal(opened.length, 1);
    assert.equal(opened[0].isOpen, true);

    assert.throws(() => owner.observationStorage(), {message: 'ObservationBudgetUnavailable'});
    assert.equal(opened.length, 1);
    owner.closeObservationStorage();
    owner.closeObservationStorage();
    assert.equal(closed.length, 1);
    assert.strictEqual(closed[0], opened[0]);
    assert.equal(opened[0].isOpen, false);
    assert.equal(owner.observationAttempted, true);
    assert.equal(owner.observationDatabaseClosed, true);
  } finally {
    owner.closeObservationStorage();
    for (const original of opened) {
      if (original.isOpen) Reflect.apply(nativeClose, original, []);
    }
  }
});
