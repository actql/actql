import assert from 'node:assert/strict';
import {existsSync, lstatSync, mkdtempSync, readFileSync, rmSync, unlinkSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {test} from 'node:test';
import type {TestContext} from 'node:test';
import {localSqliteCombinedFormat as combined, localSqliteFormat as format,
  localSqlitePublicationFormat as publication} from './local-sqlite-format.generated.mjs';
import {assertExistingLocalSqliteFormat, type LocalSqliteStoreProfile} from './local-sqlite-format-inspection.mjs';

function fixture(t: TestContext, setup: string, catalog: typeof format | typeof publication | typeof combined = format) {
  const directory = mkdtempSync(join(tmpdir(), 'actql-s4-format-'));
  const path = join(directory, 'store.sqlite3');
  const database = new DatabaseSync(path);
  t.after(() => {
    if (database.isOpen) database.close();
    rmSync(directory, {recursive: true});
  });
  database.exec(setup);
  database.exec('BEGIN IMMEDIATE');
  database.exec('PRAGMA application_id=' + catalog.applicationId);
  for (const entry of catalog.catalog) database.exec(entry.ddl);
  database.prepare(format.insertStoreUsage).run(1n, 0n, null, null);
  database.exec('COMMIT');
  const identity = lstatSync(path, {bigint: true});
  const validateSource = () => {
    const current = lstatSync(path, {bigint: true});
    return identity.dev === current.dev && identity.ino === current.ino;
  };
  const inspect = (profile: LocalSqliteStoreProfile = {maxReservations: 7n}) =>
    assertExistingLocalSqliteFormat(path, {profile, maxSourceBytes: 4 * 1024 * 1024, validateSource});
  const inspectCombined = () => assertExistingLocalSqliteFormat(path, {
    role: 'combined', profile: {maxReservations: 7n}, maxSourceBytes: 4 * 1024 * 1024, validateSource,
  });
  function snapshot() {
    return ['', '-wal', '-shm', '-journal'].map(suffix => {
      const file = path + suffix;
      if (!existsSync(file)) return null;
      const stats = lstatSync(file, {bigint: true});
      return {name: suffix, dev: stats.dev, ino: stats.ino, size: stats.size, bytes: readFileSync(file)};
    });
  }
  return {path, database, inspect, inspectCombined, snapshot, validateSource};
}

test('admit the closed current catalog and reject a changed catalog without writes', t => {
  const {database, inspect, snapshot} = fixture(t, 'PRAGMA journal_mode=WAL');
  database.close();
  const before = snapshot();
  inspect();
  assert.deepEqual(snapshot(), before);
  // A separate fixture has the same application id and a changed index.
  const changed = fixture(t, 'PRAGMA journal_mode=WAL');
  changed.database.exec('DROP INDEX actql_client_read_evidence_request');
  changed.database.close();
  const original = changed.snapshot();
  assert.throws(changed.inspect, {code: 'UnknownSqliteJournalFormat'});
  assert.deepEqual(changed.snapshot(), original);
});

test('the combined store reads one evidence row by both installed selectors after reopening', t => {
  const store = fixture(t, 'PRAGMA journal_mode=WAL', combined);
  const scope = 'sha256:' + '2'.repeat(64);
  const request = JSON.stringify({logical_request_scope_cid: scope});
  const body = Buffer.from(JSON.stringify({
    authorization_context: '{}', data_ceiling: '{}', egress_admission: '{}', request,
  }));
  const insert = store.database.prepare(combined.insertRecord);
  store.database.exec('BEGIN IMMEDIATE');
  insert.run('client_runs', 'run', Buffer.from('{}'));
  insert.run('client_local_read_evidence', 'evidence', body);
  insert.run('public_index', 'head', Buffer.from('{}'));
  store.database.exec('COMMIT');
  store.database.close();
  const before = store.snapshot();
  store.inspectCombined();
  assert.deepEqual(store.snapshot(), before);
  const reopened = new DatabaseSync(store.path, {readOnly: true});
  try {
    const lookupRequest = reopened.prepare(combined.readEvidenceForRequest);
    lookupRequest.setReturnArrays(true);
    assert.deepEqual(lookupRequest.all(request, 2), [[body.byteLength]]);
    const lookupScope = reopened.prepare(combined.readEvidenceForScope);
    lookupScope.setReturnArrays(true);
    assert.deepEqual(lookupScope.all(scope, 2), [[body.byteLength]]);
    const findRecord = reopened.prepare(combined.readHeader);
    assert(findRecord.get('client_runs', 'run'));
    assert(findRecord.get('public_index', 'head'));
  } finally { reopened.close(); }
});

test('the combined store refuses both split formats and an altered catalog without writes', t => {
  const opened = new Set<DatabaseSync>();
  const open = DatabaseSync.prototype.open;
  t.mock.method(DatabaseSync.prototype, 'open', function(this: DatabaseSync) {
    Reflect.apply(open, this, []);
    opened.add(this);
  });
  for (const catalog of [format, publication, combined]) {
    const store = fixture(t, 'PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0', catalog);
    if (catalog === combined) {
      store.database.exec('DROP INDEX actql_publication_read_evidence_scope; ' +
        'CREATE INDEX actql_publication_read_evidence_scope ON actql_records(namespace)');
    }
    const before = store.snapshot();
    assert(before[1] && before[2]);
    opened.clear();
    assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
    if (catalog === combined) assert(opened.size > 0);
    assert([...opened].every(database => !database.isOpen));
    assert.deepEqual(store.snapshot(), before);
  }
});

test('combined catalog rejects missing records or name custody triggers without writing', t => {
  for (const drop of ['DROP TABLE actql_records',
    'DROP TRIGGER actql_submission_names_insert', 'DROP TRIGGER actql_submission_names_delete']) {
    const store = fixture(t, 'PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0', combined);
    store.database.exec(drop);
    const before = store.snapshot();
    assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
    assert.deepEqual(store.snapshot(), before);
  }
});

test('combined catalog refusal preserves the original WAL without recreating shared memory', t => {
  const store = fixture(t, 'PRAGMA journal_mode=WAL', combined);
  store.database.prepare(combined.insertRecord).run('client_runs', 'retained-run', Buffer.from('{}'));
  store.database.close();

  const child = spawnSync(process.execPath, ['--input-type=module', '--eval', `
    import {DatabaseSync} from 'node:sqlite';
    const database = new DatabaseSync(process.argv[1]);
    database.exec('PRAGMA wal_autocheckpoint=0; DROP INDEX actql_publication_read_evidence_scope');
    process.exit(0);
  `, store.path], {encoding: 'utf8', timeout: 10000});
  assert.equal(child.error, undefined);
  assert.equal(child.status, 0, child.stderr);
  assert(lstatSync(store.path + '-wal').size > 0);
  unlinkSync(store.path + '-shm');

  const before = store.snapshot();
  assert(before[1]);
  assert.equal(before[2], null);
  const open = DatabaseSync.prototype.open;
  const opened: (string | null)[] = [];
  DatabaseSync.prototype.open = function () {
    const result = Reflect.apply(open, this, []);
    opened.push(this.location('main'));
    return result;
  };
  try {
    assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
    assert(!opened.includes(store.path));
    assert.deepEqual(store.snapshot(), before);
  } finally {
    DatabaseSync.prototype.open = open;
  }
});

test('pending Content uses the combined catalog index and ignores sealed records', t => {
  const store = fixture(t, 'PRAGMA journal_mode=WAL', combined);
  const {database} = store;
  const body = Buffer.from('opaque');
  const insert = database.prepare(combined.insertRecord);
  insert.run('captured_content', '', body);
  insert.run('captured_content', 'sealed', body);
  insert.run('unrelated', 'pending', body);
  database.prepare(combined.replaceRecord).run('captured_content', 'sealed', 0n, body);

  const next = database.prepare(combined.readPendingContent);
  assert.equal(next.get(body.length, '')?.record_key, '');
  assert.equal(next.get(body.length - 1, '')?.body, null);
  assert.equal(next.get(body.length, 'pending'), undefined);
  assert.equal(next.get(body.length, 'sealed'), undefined);
  assert.match(String(database.prepare('EXPLAIN QUERY PLAN ' + combined.readPendingContent)
    .get(body.length, '')?.detail), /\bUSING INDEX actql_captured_content_pending\b/u);
  store.inspectCombined();
  database.exec('DROP INDEX actql_captured_content_pending');
  const original = store.snapshot();
  assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
  assert.deepEqual(store.snapshot(), original);
});

test('pending Effect recovery indexes only unretired holdings and rejects a missing catalog index', t => {
  const store = fixture(t, 'PRAGMA journal_mode=WAL', combined);
  const {database} = store;
  const body = Buffer.from('opaque');
  const insert = database.prepare(combined.insertRecord);
  const namespace = 'effect_source_custody';
  const completed = 'sha256:' + '1'.repeat(64);
  const holding = 'sha256:' + '2'.repeat(64);
  insert.run(namespace, completed, body);
  database.prepare(combined.replaceRecord).run(namespace, completed, 0n, body);
  insert.run(namespace, holding, body);
  insert.run(namespace, holding + '/shared', body);
  insert.run('unrelated', holding, body);

  const next = database.prepare(combined.readPendingEffectHoldings);
  assert.deepEqual(next.all('', 16).map(row => row.record_key), [holding]);
  assert.deepEqual(next.all(holding, 16), []);
  assert.match(String(database.prepare('EXPLAIN QUERY PLAN ' + combined.readPendingEffectHoldings)
    .get('', 16)?.detail), /\bUSING INDEX actql_effect_source_holding_pending\b/u);
  store.inspectCombined();
  database.exec('DROP INDEX actql_effect_source_holding_pending');
  const original = store.snapshot();
  assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
  assert.deepEqual(store.snapshot(), original);
});

test('Relation Sample uses the Journal ordinal index and refuses a catalog without it', t => {
  const store = fixture(t, 'PRAGMA journal_mode=WAL', combined);
  const {database} = store;
  const namespace = 'client_relation_sample_adoptions';
  const index = 'actql_relation_sample_adoption_ordinal';
  const insert = database.prepare(combined.insertRecord);
  const ordinals = database.prepare(combined.readRelationSampleOrdinals);
  function body(journal: bigint, run: bigint) {
    const bytes = Buffer.alloc(379);
    bytes.writeBigUInt64BE(journal, 363);
    bytes.writeBigUInt64BE(run, 371);
    return bytes;
  }
  function readOrdinals() {
    const row = ordinals.get('a/', 'a0');
    assert(row?.journal instanceof Uint8Array);
    assert(row.run instanceof Uint8Array);
    return [Buffer.from(row.journal).readBigUInt64BE(), Buffer.from(row.run).readBigUInt64BE()];
  }

  assert.deepEqual(readOrdinals(), [0n, 0n]);
  insert.run(namespace, 'a/first', body(255n, 1n));
  insert.run(namespace, 'a/second', body(256n, 2n));
  insert.run(namespace, 'b/first', body(257n, 1n));
  insert.run('unrelated', 'b/duplicate-ordinal', body(257n, 3n));
  insert.run('unrelated', 'b/larger-ordinal', body(260n, 4n));
  assert.throws(() => insert.run(namespace, 'b/duplicate-ordinal', body(257n, 2n)), /UNIQUE constraint failed/u);
  assert.deepEqual(readOrdinals(), [257n, 2n]);

  const plan = database.prepare('EXPLAIN QUERY PLAN ' + combined.readRelationSampleOrdinals)
    .all('a/', 'a0').map(row => row.detail).join('\n');
  assert.match(plan, /\bUSING INDEX actql_relation_sample_adoption_ordinal\b/u);
  assert.match(plan, /\brecord_key>\? AND record_key<\?/u);
  assert.doesNotMatch(plan, /TEMP B-TREE/u);
  store.inspectCombined();
  database.exec(`DROP INDEX ${index}`);
  const original = store.snapshot();
  assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
  assert.deepEqual(store.snapshot(), original);
});

test('private Effect Result recovery seeks the partial index and rejects a catalog without it', t => {
  const store = fixture(t, 'PRAGMA journal_mode=WAL', combined);
  const {database} = store;
  const namespace = 'effect_result_payload_owner';
  const run = 'sha256:' + '1'.repeat(64);
  const owner = Buffer.from(JSON.stringify(['actql-native-effect-result-payload-owner/0.1', run, run, run, run]));
  const retired = Buffer.from('retired');
  const insert = database.prepare(combined.insertRecord);
  insert.run(namespace, 'archived', owner);
  database.prepare(combined.replaceRecord).run(namespace, 'archived', 0n, retired);
  insert.run(namespace, 'live', owner);
  insert.run('unrelated', 'earlier', owner);

  const query = combined.readPrivateEffectResultRecovery;
  assert.equal(database.prepare(query).get(namespace, '')?.record_key, 'live');
  const plan = database.prepare('EXPLAIN QUERY PLAN ' + query)
    .all(namespace, '').map(row => row.detail).join('\n');
  assert.match(plan, /\bSEARCH\b.*\bUSING INDEX actql_private_effect_result_recovery \(record_key>\?\)/u);
  assert.doesNotMatch(plan, /TEMP B-TREE/u);
  store.inspectCombined();
  database.exec('DROP INDEX actql_private_effect_result_recovery');
  const original = store.snapshot();
  assert.throws(store.inspectCombined, {code: 'UnknownSqliteJournalFormat'});
  assert.deepEqual(store.snapshot(), original);
});

test('inspect a retained WAL with no changes to original DB, WAL or SHM', t => {
  const {database, inspect, snapshot} = fixture(t, 'PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0');
  const current = snapshot();
  assert(current[1] && current[2]);
  inspect();
  assert.deepEqual(snapshot(), current);
  database.exec('CREATE TABLE unrelated(marker TEXT)');
  const altered = snapshot();
  assert.throws(inspect, {code: 'UnknownSqliteJournalFormat'});
  assert.deepEqual(snapshot(), altered);
  assert.equal(database.close(), undefined);
  assert.equal(database.isOpen, false);
});


test('the canonical profile refuses a retained DELETE database before a SQLite open', t => {
  const {database, inspect, snapshot} = fixture(t, 'PRAGMA journal_mode=DELETE');
  database.close();
  const original = snapshot();
  const open = DatabaseSync.prototype.open;
  let inspected = 0;
  DatabaseSync.prototype.open = function (...args) {
    inspected++;
    return Reflect.apply(open, this, args);
  };
  try {
    assert.throws(inspect, {code: 'UnknownSqliteJournalFormat'});
    assert.equal(inspected, 0);
    assert.deepEqual(snapshot(), original);
  } finally { DatabaseSync.prototype.open = open; }
});
