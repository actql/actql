import assert from 'node:assert/strict';
import {existsSync, lstatSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync, type StatementSync} from 'node:sqlite';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {snapshotJournalConfiguration} from './client-request-journal-format.mjs';
import {openCombinedSqliteTestJournal} from './fixtures/combined-sqlite-journal.fixture.mjs';
import {boundedJournalWalFrames, createJournalObservationConnection, createJournalPrimaryConnection}
  from './client-request-journal-sql.mjs';

const oneMiB = 1024 * 1024;
const role = 'combined';
const profile = {maxReservations: 4n};
const limits = {maxPreparedStatements: 1000, maxSqlBytes: 65536, maxTotalSqlBytes: oneMiB};
const executionLimits = {maxParameters: 64, maxParameterBytes: 65536, maxResultRows: 1000};
const current = () => undefined;

async function fixture() {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'combined-journal-bounds-', label: 'selected Journal database extent and connection custody',
  });
  return {scratch, path: join(scratch.path, 'client.sqlite3')};
}

function selectedOptions(maxDatabaseBytes: number, sourceBytes = 0) {
  return {maxDatabaseBytes, limits, executionLimits,
    walFrames: boundedJournalWalFrames(200000, sourceBytes, maxDatabaseBytes)!};
}

function openFresh(owner: ReturnType<typeof createJournalPrimaryConnection>, maxDatabaseBytes: number) {
  return owner.openStore({file: owner.selectFreshFile(), ...selectedOptions(maxDatabaseBytes),
    selection: {role, kind: 'fresh', profile,
      seed(rows) { rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null}); }}});
}

function nativeNumber(database: DatabaseSync, sql: string, field: string) {
  const value = database.prepare(sql).get()?.[field];
  assert(typeof value === 'number');
  return value;
}

function insertTestRecord(database: DatabaseSync, bytes: number) {
  return database.prepare("INSERT INTO actql_records VALUES ('extent_fixture', 'probe', 0, zeroblob(?))").run(bytes);
}

function assertNativeExtent(database: DatabaseSync) {
  const page = nativeNumber(database, 'PRAGMA page_size', 'page_size');
  assert(nativeNumber(database, 'PRAGMA max_page_count', 'max_page_count') * page <= oneMiB);
  assert.throws(() => insertTestRecord(database, 2 * oneMiB),
    cause => cause instanceof Error && 'code' in cause && cause.code === 'ERR_SQLITE_ERROR' &&
      'errcode' in cause && cause.errcode === 13);
  assert.equal(database.isTransaction, false);
  assert(nativeNumber(database, 'PRAGMA page_count', 'page_count') * page <= oneMiB);
  assert.equal(database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'extent_fixture'")
    .get()?.n, 0);
}

for (const connection of ['primary', 'observation']) {
  const name = connection === 'primary' ? 'optional Journal database extent is enforced by the same actual connection'
    : 'the separate original observation connection enforces the selected database extent';
  test(name, async () => {
    const {scratch, path} = await fixture();
    const primary = createJournalPrimaryConnection(path, current);
    const {walFrames} = selectedOptions(oneMiB);
    const observation = createJournalObservationConnection(path, current, current, limits, executionLimits,
      walFrames, oneMiB, () => ({prepareRequest: () => current, runId: current}));
    const originalOpen = DatabaseSync.prototype.open;
    const databases: DatabaseSync[] = [];
    DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
      databases.push(this);
      return Reflect.apply(originalOpen, this, args);
    };
    try {
      openFresh(primary, oneMiB);
      if (connection === 'observation') observation.observationStorage();
      assert.equal(databases.length, connection === 'observation' ? 2 : 1);
      assertNativeExtent(databases.at(-1)!);
    } finally {
      DatabaseSync.prototype.open = originalOpen;
      observation.closeObservationStorage();
      primary.close();
    }
    assert(databases.every(database => !database.isOpen));
    assert.equal(observation.observationDatabaseClosed, true);
    assert.equal(primary.physicalOriginal, undefined);
    scratch.passed();
  });
}

test('selected smaller database ceiling refuses original bytes before SQLite inspection opens', async () => {
  const {scratch, path} = await fixture();
  const primary = createJournalPrimaryConnection(path, current);
  const originalOpen = DatabaseSync.prototype.open;
  let database: DatabaseSync | undefined;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    database = this;
    return Reflect.apply(originalOpen, this, args);
  };
  try {
    openFresh(primary, 4 * oneMiB);
    assert(database);
    insertTestRecord(database, 2 * oneMiB);
  } finally {
    DatabaseSync.prototype.open = originalOpen;
    primary.close();
  }
  const before = readFileSync(path);
  const state = lstatSync(path, {bigint: true});
  assert(before.length > oneMiB);
  const cold = createJournalPrimaryConnection(path, current);
  let opens = 0;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    opens++;
    return Reflect.apply(originalOpen, this, args);
  };
  try {
    assert.throws(() => cold.openStore({
      file: {device: state.dev, inode: state.ino}, ...selectedOptions(oneMiB),
      selection: {role, kind: 'existing', profile}, inspection: {
        maxSourceBytes: oneMiB, validateSource: () => true,
        unavailableCode: 'ClientRequestJournalInspectionUnavailable',
      },
    }), {code: 'ClientRequestJournalInspectionUnavailable'});
    assert.equal(opens, 0);
  } finally {
    DatabaseSync.prototype.open = originalOpen;
    cold.close();
  }
  assert.deepEqual(readFileSync(path), before);
  scratch.passed();
});

test('invalid optional database ceilings refuse before creating any Journal', async () => {
  const {scratch, path} = await fixture();
  for (const maxDatabaseBytes of [0, -1, NaN, Infinity, 1.5]) {
    assert.throws(() => snapshotJournalConfiguration(path, {maxDatabaseBytes}),
      {code: 'InvalidClientRequestJournalConfiguration'});
    assert.equal(existsSync(path), false);
  }
  scratch.passed();
});

test('both execution-bounded Journal connections select original in-memory temporary storage', async () => {
  const {scratch, path} = await fixture();
  const primary = createJournalPrimaryConnection(path, current);
  const {walFrames} = selectedOptions(oneMiB);
  const observation = createJournalObservationConnection(path, current, current, limits, executionLimits,
    walFrames, oneMiB, () => ({prepareRequest: () => current, runId: current}));
  const originalOpen = DatabaseSync.prototype.open;
  const databases: DatabaseSync[] = [];
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    databases.push(this);
    return Reflect.apply(originalOpen, this, args);
  };
  try {
    openFresh(primary, oneMiB);
    observation.observationStorage();
    assert.equal(databases.length, 2);
    for (const database of databases) assert.equal(nativeNumber(database, 'PRAGMA temp_store', 'temp_store'), 2);
  } finally {
    DatabaseSync.prototype.open = originalOpen;
    observation.closeObservationStorage();
    primary.close();
  }
  assert(databases.every(database => !database.isOpen));
  scratch.passed();
});

for (const refusal of ['unsupported compilation', 'ineffective selection']) {
  test(`temporary-store ${refusal} refuses before Journal DDL and closes the original database`, async () => {
    const {scratch, path} = await fixture();
    const primary = createJournalPrimaryConnection(path, current);
    const originalOpen = DatabaseSync.prototype.open;
    const originalPrepare = DatabaseSync.prototype.prepare;
    const originalExec = DatabaseSync.prototype.exec;
    let database: DatabaseSync | undefined;
    let ddl = 0;
    DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
      database = this;
      return Reflect.apply(originalOpen, this, args);
    };
    DatabaseSync.prototype.prepare = function (this: DatabaseSync, sql: string) {
      const unsupported = refusal === 'unsupported compilation' &&
        sql === "SELECT sqlite_compileoption_used('TEMP_STORE=1') AS supported";
      const ineffective = refusal === 'ineffective selection' && sql === 'PRAGMA temp_store';
      if (unsupported || ineffective) {
        const rejected: Pick<StatementSync, 'get' | 'run' | 'iterate'> = {
          get(): Record<string, number> { return unsupported ? {supported: 0} : {temp_store: 0}; },
          run() { assert.fail('Unsupported compile probe must not run'); },
          iterate() { assert.fail('Unsupported compile probe must not iterate'); },
        };
        return rejected as StatementSync;
      }
      return Reflect.apply(originalPrepare, this, [sql]);
    };
    DatabaseSync.prototype.exec = function (this: DatabaseSync, sql: string) {
      if (/CREATE TABLE/u.test(sql)) ddl++;
      return Reflect.apply(originalExec, this, [sql]);
    };
    try {
      assert.throws(() => openFresh(primary, oneMiB), {code: 'ClientRequestJournalTemporaryUnavailable'});
      assert.equal(ddl, 0);
      assert(database);
    } finally {
      DatabaseSync.prototype.open = originalOpen;
      DatabaseSync.prototype.prepare = originalPrepare;
      DatabaseSync.prototype.exec = originalExec;
      primary.close();
    }
    assert.equal(database.isOpen, false);
    scratch.passed();
  });
}

for (const phase of ['before', 'after']) {
  test(`combined Journal retries an original lost reply ${phase} physical close`, async t => {
    const {scratch, path} = await fixture();
    const policy = {maxDatabaseBytes: oneMiB, primarySqlLimits: limits,
      primaryExecutionLimits: executionLimits, maxWalFrames: 200000};
    const originalClose = DatabaseSync.prototype.close;
    const failure = new Error('OriginalCloseReplyLost');
    const events: [boolean, boolean][] = [];
    let selected: DatabaseSync | undefined, armed = false;
    const fault = t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
      if (this !== selected && (!armed || !this.isOpen || this.location() !== path)) {
        return originalClose.call(this);
      }
      selected ??= this;
      const first = events.length === 0, wasOpen = this.isOpen;
      if (!first || phase === 'after') originalClose.call(this);
      events.push([wasOpen, this.isOpen]);
      if (first) throw failure;
    });
    const original = openCombinedSqliteTestJournal(path, policy);
    const key = {namespace: 'test_checkpoint_original', key: 'selected'};
    const contents = Buffer.from('same committed Checkpoint input');
    original.store.write(rows => {rows.insert(key, contents);});
    try {
      armed = true;
      assert.throws(() => original.close(), cause => cause === failure);
      assert.throws(() => original.store.read(() => assert.fail('closed Journal allowed a read')),
        {code: 'LocalSqlitePhysicalConnectionUnavailable'});
      assert.equal(selected?.isOpen, phase === 'before');
      fault.mock.restore();
      original.close();
      original.close();
      assert.equal(selected?.isOpen, false);
      assert.deepEqual(events, phase === 'before' ? [[true, true], [true, false]] : [[true, false]]);
    } finally {original.close();}
    const reopened = openCombinedSqliteTestJournal(path, policy, 'existing');
    try {
      const read = reopened.store.read(rows => {
        const target = {kind: 'key' as const, key};
        const header = rows.observe(target);
        assert.ok(header);
        assert.equal(header.revision, 0n);
        return Buffer.from(rows.copyExact(target, header));
      });
      assert.deepEqual(read, contents);
    } finally {reopened.close();}
    scratch.passed();
  });
}

test('closing the combined primary does not acknowledge the separate observation connection', async t => {
  const {scratch, path} = await fixture();
  const primary = createJournalPrimaryConnection(path, current);
  const {walFrames} = selectedOptions(oneMiB);
  const observation = createJournalObservationConnection(path, current, current, limits, executionLimits,
    walFrames, oneMiB, () => ({prepareRequest: () => current, runId: current}));
  const open = DatabaseSync.prototype.open;
  const opened: DatabaseSync[] = [];
  t.mock.method(DatabaseSync.prototype, 'open', function(this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    opened.push(this);
    return Reflect.apply(open, this, args);
  });
  try {
    openFresh(primary, oneMiB);
    assert.equal(observation.observationDatabaseClosed, true);
    observation.observationStorage();
    const [originalPrimary, originalObserver] = opened;
    assert.equal(opened.length, 2);
    assert(originalPrimary?.isOpen);
    assert(originalObserver?.isOpen);
    primary.close();
    assert.equal(originalPrimary.isOpen, false);
    assert.equal(originalObserver.isOpen, true);
    assert.equal(observation.observationDatabaseClosed, false);
    observation.closeObservationStorage();
    assert.equal(originalObserver.isOpen, false);
    assert.equal(observation.observationDatabaseClosed, true);
  } finally {
    observation.closeObservationStorage();
    primary.close();
  }
  scratch.passed();
});

test('combined Journal Current refusal precedes row and argument access without creating read debt', async () => {
  const {scratch, path} = await fixture();
  const refusal = new Error('OriginalJournalCurrentRefused');
  let allowed = true, reads = 0;
  const original = openCombinedSqliteTestJournal(path, {maxDatabaseBytes: oneMiB,
    primaryCurrent() {if (!allowed) throw refusal;},
    primarySqlLimits: limits, primaryExecutionLimits: executionLimits, maxWalFrames: 200000});
  const target = {kind: 'key' as const, get key() {
    reads++;
    return {namespace: 'client_runs', key: 'missing'};
  }};
  try {
    for (let index = 0; index < 5001; index++) {
      assert.equal(original.store.read(rows => rows.observe(target)), undefined);
    }
    const before = reads;
    allowed = false;
    assert.throws(() => original.store.read(rows => rows.observe(target)),
      cause => cause === refusal);
    assert.throws(() => original.store.write(() => assert.fail('the revoked write lent rows')),
      cause => cause === refusal);
    assert.equal(reads, before);
    allowed = true;
    assert.equal(original.store.read(rows => rows.observe(target)), undefined);
    assert(reads > before);
  } finally {original.close();}
  scratch.passed();
});

test('invalid selected SQL operation limits create no combined Journal file', async () => {
  const {scratch, path} = await fixture();
  const selected = {maxDatabaseBytes: oneMiB,
    primarySqlLimits: limits, primaryExecutionLimits: executionLimits, maxWalFrames: 200000};
  for (const invalid of [{...selected, primaryCurrent: 0},
    {...selected, primarySqlLimits: {...limits, maxCalls: 1}},
    {...selected, primaryExecutionLimits: {...executionLimits, maxStatementCalls: 1}},
    {primaryExecutionLimits: executionLimits}]) {
    assert.throws(() => openCombinedSqliteTestJournal(path,
      invalid as Parameters<typeof openCombinedSqliteTestJournal>[1]),
    {code: 'InvalidClientRequestJournalConfiguration'});
    assert.equal(existsSync(path), false);
  }
  scratch.passed();
});
