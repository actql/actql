import assert from 'node:assert/strict';
import {DatabaseSync, type SQLInputValue, type SQLOutputValue, type StatementSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {existsSync, readFileSync} from 'node:fs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {openCombinedSqliteTestJournal, type CombinedSqliteTestOptions} from './fixtures/combined-sqlite-journal.fixture.mjs';
import {boundedPrimarySql as boundedOriginalSql, boundedJournalWalFrames as boundedOriginalWal}
  from './client-request-journal-sql.mjs';
import {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';

type Journal = ReturnType<typeof openCombinedJournal>;
type SqlPort = ReturnType<typeof boundedOriginalSql>;
type SqlFields = Record<string, SQLOutputValue>;
type SqlArguments = (SQLInputValue | Record<string, SQLInputValue>)[];
type NativeObservation = {
  database?: DatabaseSync;
  nativeCalls: number;
  nativeAll: number;
  maxCursorSteps: number;
  closes: number;
  preparations: {sql: string; statement: StatementSync}[];
};

function selectedNumber(database: DatabaseSync, sql: string, field: string) {
  const value = database.prepare(sql).get()?.[field];
  assert(typeof value === 'number');
  return value;
}

function errorCode(error: unknown) {
  return error instanceof Error && 'code' in error ? error.code : undefined;
}

const primarySqlLimits = {maxPreparedStatements: 1000,
  maxSqlBytes: 65536, maxTotalSqlBytes: 1024 * 1024};
const execution = {maxParameters: 32,
  maxParameterBytes: 262144, maxResultRows: 128};
const ref = {namespaceId: 'missing', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
  runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
async function fixture() {
  const scratch = await createOwnedScratch({parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'journal-execution-bound-', label: 'actual primary SQLite statement/cursor custody'});
  return {scratch, directory: join(scratch.path, 'client.sqlite3')};
}
function instrument(action: (state: NativeObservation) => void,
  {cursorFailure = false, firstClosePending = false, primaryPath}: {
    cursorFailure?: boolean; firstClosePending?: boolean; primaryPath?: string;
  } = {}) {
  const open = DatabaseSync.prototype.open, prepare = DatabaseSync.prototype.prepare;
  const close = DatabaseSync.prototype.close;
  const state: NativeObservation = {nativeCalls: 0, nativeAll: 0, maxCursorSteps: 0, closes: 0,
    preparations: []};
  DatabaseSync.prototype.open = function(this: DatabaseSync) {
    const result = Reflect.apply(open, this, []);
    if (primaryPath === undefined || this.location() === primaryPath) state.database = this;
    return result;
  };
  DatabaseSync.prototype.close = function(this: DatabaseSync) {
    if (this !== state.database) return Reflect.apply(close, this, []);
    state.closes++;
    if (firstClosePending && state.closes === 1) return false;
    return Reflect.apply(close, this, []);
  };
  DatabaseSync.prototype.prepare = function(this: DatabaseSync, sql: string) {
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (this !== state.database) return statement;
    state.preparations.push({sql, statement});
    for (const name of ['get', 'run'] as const) {
      const original = statement[name];
      statement[name] = function(this: StatementSync, ...args: SqlArguments) {
        state.nativeCalls++; return Reflect.apply(original, this, args);
      };
    }
    statement.all = function() {
      state.nativeAll++; throw new Error('Native complete vector must not be used');
    };
    const iterate = statement.iterate;
    statement.iterate = function(this: StatementSync, ...args: SqlArguments) {
      state.nativeCalls++;
      const iterator: ReturnType<StatementSync['iterate']> = Reflect.apply(iterate, this, args);
      const next = iterator.next, end = iterator.return;
      let steps = 0;
      iterator.next = function() {
        state.maxCursorSteps = Math.max(state.maxCursorSteps, ++steps);
        return Reflect.apply(next, this, []);
      };
      iterator.return = function() {
        if (cursorFailure) throw new Error('Explicit original iterator close failure');
        assert(end);
        return Reflect.apply(end, this, []);
      };
      return iterator;
    };
    return statement;
  };
  try { action(state); }
  finally {
    DatabaseSync.prototype.open = open; DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.close = close;
  }
}
function options(primaryExecutionLimits = execution) {
  return {maxDatabaseBytes: 1024 * 1024, maxWalFrames: 200000, primarySqlLimits, primaryExecutionLimits};
}

function openCombinedJournal(path: string, selected: CombinedSqliteTestOptions = options(),
  kind: 'fresh' | 'existing' = 'fresh') {
  const {primary, close} = openCombinedSqliteTestJournal(path, selected, kind);
  return {close, readAbsent(reference: typeof ref) {
    const namespace = reference.namespaceId;
    return primary.selectedSql!.database.prepare(
      'SELECT revision FROM main.actql_records WHERE namespace = ? AND record_key = ?')
      .get(namespace, reference.runDefinitionCid);
  }};
}

test('selected Journal reuses one original statement for repeated exact SQL without spending another preparation allowance', async () => {
  const {scratch, directory} = await fixture();
  openCombinedJournal(directory).close();
  instrument(state => {
    const sqlLimits = {...primarySqlLimits, maxPreparedStatements: 70};
    const journal = openCombinedJournal(directory, {...options(), primarySqlLimits: sqlLimits}, 'existing');
    sqlLimits.maxPreparedStatements = 10000;
    try {
      const before = state.preparations.length;
      for (let index = 0; index < 100; index++) {
        assert.equal(journal.readAbsent({...ref, namespaceId: 'missing-' + index}), undefined);
      }
      assert.equal(state.preparations.length - before, 1);
      assert.ok(state.preparations.length <= 70);
      assert.equal(state.nativeAll, 0);
    } finally { journal.close(); }
    assert.equal(state.database?.isOpen, false);
  }, {primaryPath: directory});
  scratch.passed();
});

test('exact statement reuse preserves retained limits and rejects oversized operands before the original native method', () => {
  const database = new DatabaseSync(':memory:');
  const prepare = database.prepare;
  let preparations = 0, executions = 0;
  let originalStatement: StatementSync | undefined;
  database.prepare = function(this: DatabaseSync, sql: string) {
    assert.equal(this, database); preparations++;
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    const get = statement.get;
    statement.get = function(this: StatementSync, ...values: SqlArguments) {executions++; return Reflect.apply(get, this, values);};
    originalStatement ??= statement;
    return statement;
  };
  const port = boundedOriginalSql(database, {...primarySqlLimits, maxPreparedStatements: 2},
    {...execution, maxParameters: 1, maxParameterBytes: 16});
  try {
    const first = port.database.prepare('SELECT ? AS n');
    assert.equal(first.get(1)?.n, 1);
    assert(originalStatement);
    originalStatement.get = () => {throw new Error('ReplacementMustNotRun');};
    const same = port.database.prepare('SELECT ? AS n');
    assert.equal(same, first); assert.equal(same.get(2)?.n, 2);
    const distinct = port.database.prepare('SELECT ? AS m');
    assert.notEqual(distinct, first); assert.equal(distinct.get(3)?.m, 3);
    assert.equal(preparations, 2);
    assert.throws(() => port.database.prepare('SELECT ? AS other'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(preparations, 2);
    assert.equal(port.database.prepare('SELECT ? AS n'), first);
    assert.equal(first.get(4)?.n, 4, 'completed calls create no lifetime issuance debt');
    assert.equal(executions, 4);
    assert.throws(() => first.get(4, 5), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(executions, 4, 'excess parameter count refuses before the original native get');
    assert.throws(() => first.get('界'.repeat(6)), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(executions, 4, 'oversized operands refuse before the original native get');
    assert.equal(first.get(5)?.n, 5);
    assert.equal(preparations, 2, 'failed execution neither replaces nor enlarges retained statements');
  } finally {
    database.close(); assert.equal(database.isOpen, false); port.retireClosedNativeAliases();
  }
});

test('failed native preparation retains no statement and later success still enforces the original retained limit', () => {
  const database = new DatabaseSync(':memory:');
  const prepare = database.prepare;
  let preparations = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {preparations++; return Reflect.apply(prepare, this, [sql]);};
  const port = boundedOriginalSql(database, {...primarySqlLimits, maxPreparedStatements: 1,
    maxTotalSqlBytes: Buffer.byteLength('SELECT ? AS n')}, execution);
  try {
    for (let index = 0; index < 8; index++) assert.throws(() => port.database.prepare('INVALID SQL'), {code: 'ERR_SQLITE_ERROR'});
    assert.equal(preparations, 8);
    const original = port.database.prepare('SELECT ? AS n');
    assert.equal(original.get(1)?.n, 1);
    assert.equal(preparations, 9);
    assert.throws(() => port.database.prepare('SELECT ? AS m'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(preparations, 9);
    assert.strictEqual(port.database.prepare('SELECT ? AS n'), original);
    assert.equal(original.get(2)?.n, 2);
  } finally {
    database.close(); assert.equal(database.isOpen, false); port.retireClosedNativeAliases();
  }
});

test('cached selected statements preserve current refusal and reentry fences before native use', () => {
  const database = new DatabaseSync(':memory:');
  const prepare = database.prepare;
  let preparations = 0, executions = 0, allowed = true, reenter = false;
  let nested: unknown;
  database.prepare = function(this: DatabaseSync, sql: string) {
    preparations++;
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    const get = statement.get;
    statement.get = function(this: StatementSync, ...values: SqlArguments) {executions++; return Reflect.apply(get, this, values);};
    return statement;
  };
  const denied = Object.assign(new Error('ExplicitCurrentRefusal'), {code: 'ExplicitCurrentRefusal'});
  const port = boundedOriginalSql(database, primarySqlLimits, execution, () => {
    if (!allowed) throw denied;
    if (reenter) {
      reenter = false;
      try { port.database.prepare('SELECT ? AS n').get(99); }
      catch (error) { nested = error; }
    }
  });
  try {
    const first = port.database.prepare('SELECT ? AS n');
    assert.equal(first.get(0)?.n, 0);
    allowed = false;
    assert.throws(() => port.database.prepare('SELECT ? AS n'), error => error === denied);
    assert.equal(preparations, 1); assert.equal(executions, 1);
    allowed = true; reenter = true;
    const cached = port.database.prepare('SELECT ? AS n');
    assert.equal(cached, first);
    assert.equal(errorCode(nested), 'ClientRequestJournalSqlCleanupPending');
    assert.equal(preparations, 1); assert.equal(executions, 1);
    assert.equal(cached.get(1)?.n, 1);
    allowed = false;
    assert.throws(() => cached.get(2), error => error === denied);
    assert.equal(executions, 2);
  } finally {
    database.close(); assert.equal(database.isOpen, false); port.retireClosedNativeAliases();
  }
});

for (const boundary of ['compilation', 'wal', 'current']) {
  test(`same native rollback remains reachable after ${boundary} work refusal without refilling work`, () => {
    const database = new DatabaseSync(':memory:');
    const exec = database.exec, commands: string[] = [];
    database.exec = function(this: DatabaseSync, sql: string) {commands.push(sql); return Reflect.apply(exec, this, [sql]);};
    let allowed = true;
    const refused = Object.assign(new Error('ExplicitCurrentRefusal'), {code: 'ExplicitCurrentRefusal'});
    const primary = new Error('OriginalBodyFailure');
    const wal = boundary === 'wal' ? boundedOriginalWal(54, 0, 4096) : undefined;
    wal?.configure(4096);
    const port = boundedOriginalSql(database,
      {...primarySqlLimits, maxPreparedStatements: boundary === 'compilation' ? 1 : 1000}, execution,
      () => {if (!allowed) throw refused;}, wal);
    if (wal !== undefined) port.prepareWalCheckpoint();
    const transaction = createSqliteTransaction(port.database, 'ClientRequestJournal');
    try {
      assert.throws(() => transaction.run(() => {
        if (boundary === 'compilation') {
          port.database.prepare('SELECT 1 AS retained').get();
          assert.throws(() => port.database.prepare('SELECT 2 AS refused'),
            {code: 'ClientRequestJournalSqlUnavailable'});
        }
        if (boundary === 'wal') {
          port.database.prepare('CREATE TABLE body_work(n INTEGER)').run();
          port.database.prepare('INSERT INTO body_work VALUES (1)').run();
        }
        if (boundary === 'current') allowed = false;
        throw primary;
      }), error => boundary === 'wal' ? errorCode(error) === 'ClientRequestJournalWalUnavailable' : error === primary);
      assert.equal(database.isTransaction, false);
      assert.equal(transaction.connectionUsable, true);
      assert.deepEqual(commands, ['BEGIN IMMEDIATE', 'ROLLBACK']);
      assert.throws(() => port.database.prepare(boundary === 'wal'
        ? 'INSERT INTO body_work VALUES (2)' : 'SELECT 2 AS n'), error =>
        boundary === 'compilation' ? errorCode(error) === 'ClientRequestJournalSqlUnavailable' :
          boundary === 'wal' ? errorCode(error) === 'ClientRequestJournalWalUnavailable' : error === refused);
      assert.deepEqual(commands, ['BEGIN IMMEDIATE', 'ROLLBACK']);
    } finally {
      database.close(); assert.equal(database.isOpen, false); port.retireClosedNativeAliases();
    }
  });
}

test('rollback cleanup keeps the original native method and synchronous reentry fence', () => {
  const database = new DatabaseSync(':memory:');
  const exec = database.exec;
  let port: SqlPort, nested: unknown, rollbacks = 0;
  database.exec = function(this: DatabaseSync, sql: string) {
    assert.equal(this, database);
    if (sql === 'ROLLBACK') {
      rollbacks++;
      try {port.database.prepare('SELECT 9 AS n');} catch (error) {nested = error;}
    }
    return Reflect.apply(exec, this, [sql]);
  };
  port = boundedOriginalSql(database, {...primarySqlLimits, maxPreparedStatements: 1}, execution);
  database.exec = () => {throw new Error('ReplacementMustNotRun');};
  const transaction = createSqliteTransaction(port.database, 'ClientRequestJournal');
  const primary = new Error('OriginalBodyFailure');
  try {
    port.database.prepare('SELECT 1 AS retained').get();
    assert.throws(() => transaction.run(() => {throw primary;}), error => error === primary);
    assert.equal(rollbacks, 1);
    assert.equal(errorCode(nested), 'ClientRequestJournalSqlCleanupPending');
    assert.equal(database.isTransaction, false);
    assert.throws(() => port.database.prepare('SELECT 2 AS refused'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(rollbacks, 1);
  } finally {database.close(); port.retireClosedNativeAliases();}
});

test('actual native rollback failure remains original Unknown with no replacement transaction', () => {
  const database = new DatabaseSync(':memory:');
  const exec = database.exec;
  const nativeFailure = new Error('OriginalNativeRollbackFailure');
  const primary = new Error('OriginalBodyFailure');
  let rollbacks = 0;
  database.exec = function(this: DatabaseSync, sql: string) {
    if (sql === 'ROLLBACK') {rollbacks++; throw nativeFailure;}
    return Reflect.apply(exec, this, [sql]);
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution);
  const transaction = createSqliteTransaction(port.database, 'ClientRequestJournal');
  try {
    assert.throws(() => transaction.run(() => {throw primary;}), error => {
      assert(error instanceof Error && 'rollbackCause' in error && 'outcome' in error && 'connectionUsable' in error);
      assert.equal(errorCode(error), 'ClientRequestJournalRollbackFailed');
      assert.equal(error.cause, primary);
      assert.equal(error.rollbackCause, nativeFailure);
      assert.equal(error.outcome, 'unknown');
      assert.equal(error.connectionUsable, false);
      return true;
    });
    assert.equal(database.isTransaction, true);
    assert.equal(rollbacks, 1);
    assert.throws(() => transaction.run(() => {}), {code: 'ClientRequestJournalConnectionUnusable'});
    assert.equal(rollbacks, 1);
  } finally {
    database.close(); assert.equal(database.isOpen, false); port.retireClosedNativeAliases();
  }
});

test('owned SELECT metadata reads do not spend live WAL support or change actual WAL bytes', async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'native.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; CREATE TABLE samples(n INTEGER); INSERT INTO samples VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const charge = 2 * pages + Math.ceil(65536 / (page + 24));
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) + 3 * charge, sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare;
  let nativeWrites = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql.startsWith('INSERT')) {
      const run = statement.run;
      statement.run = function(this: StatementSync, ...values: SqlArguments) {nativeWrites++; return Reflect.apply(run, this, values);};
    }
    return statement;
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution, undefined, wal);
  port.prepareWalCheckpoint();
  try {
    const write = port.database.prepare('INSERT INTO samples VALUES (?)');
    write.run(1);
    const beforeReads = readFileSync(path + '-wal');
    for (let index = 0; index < 32; index++) {
      assert.equal(port.database.prepare(' SELECT n FROM samples WHERE n = ?').get(1)?.n, 1);
    }
    assert.deepEqual(readFileSync(path + '-wal'), beforeReads);
    write.run(2);
    write.run(3);
    assert.equal(nativeWrites, 3, 'A real native truncation reclaims the old finite WAL extent');
    const afterWrites = readFileSync(path + '-wal');
    assert.deepEqual(port.database.prepare('SELECT n FROM samples ORDER BY n').all().map(row => row.n), [0, 1, 2, 3]);
    assert.deepEqual(readFileSync(path + '-wal'), afterWrites);
  } finally {database.close(); assert.equal(database.isOpen, false); port.retireClosedNativeAliases();}
  scratch.passed();
});

test('a busy real WAL checkpoint preserves its charge until the original reader actually exits', async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'busy.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 0; CREATE TABLE samples(n INTEGER); INSERT INTO samples VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const charge = 2 * pages + Math.ceil(65536 / (page + 24));
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) + 3 * charge, sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare, checkpoints: SqlFields[] = [];
  let writes = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql === 'PRAGMA wal_checkpoint(TRUNCATE)') {
      const get = statement.get;
      statement.get = function() {const result = Reflect.apply(get, this, []); checkpoints.push({...result}); return result;};
    }
    if (sql.startsWith('INSERT')) {
      const run = statement.run;
      statement.run = function(this: StatementSync, ...values: SqlArguments) {writes++; return Reflect.apply(run, this, values);};
    }
    return statement;
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution, undefined, wal);
  port.prepareWalCheckpoint();
  const reader = new DatabaseSync(path);
  try {
    const write = port.database.prepare('INSERT INTO samples VALUES (?)');
    reader.exec('BEGIN');
    assert.equal(reader.prepare('SELECT count(*) AS n FROM samples').get()?.n, 1);
    write.run(1); write.run(2);
    for (let attempt = 0; attempt < 2; attempt++) {
      assert.throws(() => write.run(3), {code: 'ClientRequestJournalWalUnavailable'});
      assert.equal(writes, 2, 'A busy checkpoint never grants another native write');
    }
    assert.equal(checkpoints.length, 2);
    assert(checkpoints.every(result => result.busy === 1));
    reader.exec('ROLLBACK');
    write.run(3);
    assert.equal(writes, 3);
    assert.deepEqual(checkpoints.at(-1), {busy: 0, log: 0, checkpointed: 0});
    assert.deepEqual(port.database.prepare('SELECT n FROM samples ORDER BY n').all().map(row => row.n), [0, 1, 2, 3]);
  } finally {
    reader.close(); database.close(); port.retireClosedNativeAliases();
    assert.equal(reader.isOpen, false); assert.equal(database.isOpen, false);
  }
  scratch.passed();
});

test('the two original WAL connections fence cross-connection current-callback reentry', () => {
  const databases = [new DatabaseSync(':memory:'), new DatabaseSync(':memory:')];
  const wal = boundedOriginalWal(1000, 0, 4096);
  assert(wal);
  wal.configure(4096);
  let other: SqlPort | undefined, nested: unknown;
  const first = boundedOriginalSql(databases[0], primarySqlLimits, execution, () => {
    if (other !== undefined) {
      try {other.database.prepare('SELECT 2 AS n').get();} catch (cause) {nested = cause;}
    }
  }, wal);
  other = boundedOriginalSql(databases[1], primarySqlLimits, execution, undefined, wal);
  first.prepareWalCheckpoint(); other.prepareWalCheckpoint();
  try {
    assert.equal(first.database.prepare('SELECT 1 AS n').get()?.n, 1);
    assert.equal(errorCode(nested), 'ClientRequestJournalSqlCleanupPending');
    assert.equal(other.database.prepare('SELECT 2 AS n').get()?.n, 2);
  } finally {
    databases[0].close(); first.retireClosedNativeAliases();
    databases[1].close(); other.retireClosedNativeAliases();
  }
});

test('WAL reuse needs no new preparation after its original finite statement envelope is full', async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'retained-checkpoint.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; CREATE TABLE sample(n INTEGER); INSERT INTO sample VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) +
    4 * (2 * pages + Math.ceil(65536 / (page + 24))), sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare;
  let preparations = 0, checkpoints = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {
    preparations++;
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql === 'PRAGMA wal_checkpoint(TRUNCATE)') {
      const get = statement.get;
      statement.get = function() {checkpoints++; return Reflect.apply(get, this, []);};
    }
    return statement;
  };
  const port = boundedOriginalSql(database, {...primarySqlLimits, maxPreparedStatements: 2}, execution, undefined, wal);
  try {
    port.prepareWalCheckpoint();
    const write = port.database.prepare('UPDATE sample SET n = ?');
    for (let index = 1; index <= 100; index++) write.run(index);
    assert.equal(preparations, 2);
    assert(checkpoints > 1);
    assert.throws(() => port.database.prepare('SELECT n FROM sample'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(preparations, 2);
    assert.equal(Reflect.apply(prepare, database, ['SELECT n FROM sample']).get()?.n, 100);
  } finally {database.close(); port.retireClosedNativeAliases();}
  scratch.passed();
});

test('a new small transaction reclaims prior WAL work before entering its original body', async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'transaction-boundary.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; CREATE TABLE sample(n INTEGER); INSERT INTO sample VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const charge = 2 * pages + Math.ceil(65536 / (page + 24));
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) + 5 * charge, sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare, checkpoints: SqlFields[] = [];
  let checkpointPreparations = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql === 'PRAGMA wal_checkpoint(TRUNCATE)') {
      checkpointPreparations++;
      const get = statement.get;
      statement.get = function() {
        assert.equal(database.isTransaction, false);
        const result = Reflect.apply(get, this, []);
        checkpoints.push({...result});
        assert.equal(readFileSync(path + '-wal').length, 0);
        return result;
      };
    }
    return statement;
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution, undefined, wal);
  try {
    port.prepareWalCheckpoint();
    const write = port.database.prepare('UPDATE sample SET n = ?');
    write.run(1); write.run(2);
    assert.equal(checkpoints.length, 0);
    const transaction = createSqliteTransaction(port.database, 'ClientRequestJournal');
    assert.doesNotThrow(() => transaction.run(() => {
      assert.deepEqual(checkpoints, [{busy: 0, log: 0, checkpointed: 0}]);
      write.run(3); write.run(4);
    }));
    assert.equal(checkpoints.length, 1, 'Neither body writes nor COMMIT run another checkpoint');
    assert.equal(checkpointPreparations, 1);
    assert.equal(database.isTransaction, false);
    assert.equal(transaction.connectionUsable, true);
    assert.equal(port.database.prepare('SELECT n FROM sample').get()?.n, 4);
  } finally {database.close(); port.retireClosedNativeAliases();}
  scratch.passed();
});

for (const readerKind of ['busy external', 'active owned']) {
test(`a transaction preserves ${readerKind} WAL debt and uses only its remaining support`, async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'transaction-reader.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 0; CREATE TABLE sample(n INTEGER); INSERT INTO sample VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const charge = 2 * pages + Math.ceil(65536 / (page + 24));
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) + 6 * charge, sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare, checkpoints: SqlFields[] = [];
  database.prepare = function(this: DatabaseSync, sql: string) {
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql === 'PRAGMA wal_checkpoint(TRUNCATE)') {
      const get = statement.get;
      statement.get = function() {
        assert.equal(database.isTransaction, false);
        const result = Reflect.apply(get, this, []);
        checkpoints.push({...result});
        return result;
      };
    }
    return statement;
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution, undefined, wal);
  const reader = new DatabaseSync(path);
  const readerPort = readerKind === 'active owned' ?
    boundedOriginalSql(reader, primarySqlLimits, execution, undefined, wal) : undefined;
  try {
    port.prepareWalCheckpoint(); readerPort?.prepareWalCheckpoint();
    const write = port.database.prepare('UPDATE sample SET n = ?');
    const transaction = createSqliteTransaction(port.database, 'ClientRequestJournal');
    reader.exec('BEGIN');
    assert.equal(reader.prepare('SELECT n FROM sample').get()?.n, 0);
    write.run(1);
    assert.doesNotThrow(() => transaction.run(() => {write.run(2); write.run(3);}));
    assert.equal(database.isTransaction, false);
    assert.equal(checkpoints.length, readerPort === undefined ? 1 : 0);
    assert(checkpoints.every(result => result.busy === 1));
    assert.throws(() => write.run(4), {code: 'ClientRequestJournalWalUnavailable'});
    assert.equal(port.database.prepare('SELECT n FROM sample').get()?.n, 3);
    assert.equal(checkpoints.length, readerPort === undefined ? 2 : 0);
    reader.exec('ROLLBACK');
    transaction.run(() => {write.run(4); write.run(5);});
    assert.deepEqual(checkpoints.at(-1), {busy: 0, log: 0, checkpointed: 0});
    assert.equal(port.database.prepare('SELECT n FROM sample').get()?.n, 5);
    assert.equal(transaction.connectionUsable, true);
  } finally {
    reader.close(); readerPort?.retireClosedNativeAliases();
    database.close(); port.retireClosedNativeAliases();
  }
  scratch.passed();
});
}

for (const boundary of ['native', 'current']) {
test(`a failed ${boundary} transaction-boundary checkpoint preserves prior charge before BEGIN`, async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'transaction-checkpoint-failure.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; CREATE TABLE sample(n INTEGER); INSERT INTO sample VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const charge = 2 * pages + Math.ceil(65536 / (page + 24));
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) + 5 * charge, sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare, exec = database.exec;
  const original = new Error('OriginalBoundaryCheckpointFailure');
  let selected = false, currentFailure: Error | undefined, checkpoints = 0, preparations = 0, begins = 0, bodies = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql === 'PRAGMA wal_checkpoint(TRUNCATE)') {
      preparations++;
      const get = statement.get;
      statement.get = function() {
        checkpoints++;
        if (selected) {
          selected = false;
          if (boundary === 'native') throw original;
          currentFailure = original;
        }
        return Reflect.apply(get, this, []);
      };
    }
    return statement;
  };
  database.exec = function(this: DatabaseSync, sql: string) {
    if (sql === 'BEGIN IMMEDIATE') begins++;
    return Reflect.apply(exec, this, [sql]);
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution, () => {
    if (currentFailure !== undefined) {const cause = currentFailure; currentFailure = undefined; throw cause;}
  }, wal);
  try {
    port.prepareWalCheckpoint();
    const write = port.database.prepare('UPDATE sample SET n = ?');
    write.run(1); write.run(2);
    const transaction = createSqliteTransaction(port.database, 'ClientRequestJournal');
    selected = true;
    assert.throws(() => transaction.run(() => {bodies++;}), cause => cause === original);
    assert.equal(begins, 0); assert.equal(bodies, 0);
    assert.equal(database.isTransaction, false);
    assert.equal(transaction.connectionUsable, true);
    assert.equal(checkpoints, 1);
    write.run(3); write.run(4);
    assert.equal(checkpoints, 1);
    write.run(5);
    assert.equal(checkpoints, 2, 'The failed BEGIN checkpoint never refunded its prior charge');
    assert.equal(preparations, 1, 'The original retained statement owns both attempts');
    assert.equal(port.database.prepare('SELECT n FROM sample').get()?.n, 5);
  } finally {database.close(); port.retireClosedNativeAliases();}
  scratch.passed();
});
}

for (const boundary of ['native', 'current']) {
test(`failed ${boundary} checkpoint keeps its original charge and retries only the retained native statement`, async () => {
  const {scratch} = await fixture();
  const path = join(scratch.path, 'partial-checkpoint.sqlite');
  const database = new DatabaseSync(path);
  database.exec('PRAGMA journal_mode = WAL; CREATE TABLE sample(n INTEGER); INSERT INTO sample VALUES (0)');
  const page = selectedNumber(database, 'PRAGMA page_size', 'page_size');
  const pages = selectedNumber(database, 'PRAGMA page_count', 'page_count');
  const sourceBytes = readFileSync(path).length + readFileSync(path + '-wal').length;
  const wal = boundedOriginalWal(Math.floor(sourceBytes / 536) +
    3 * (2 * pages + Math.ceil(65536 / (page + 24))), sourceBytes, page * pages);
  assert(wal);
  wal.configure(page);
  const prepare = database.prepare, original = new Error('OriginalCheckpointFailure');
  let selected = false, currentFailure: Error | undefined, preparations = 0, checkpoints = 0, writes = 0;
  database.prepare = function(this: DatabaseSync, sql: string) {
    preparations++;
    const statement: StatementSync = Reflect.apply(prepare, this, [sql]);
    if (sql === 'PRAGMA wal_checkpoint(TRUNCATE)') {
      const get = statement.get;
      statement.get = function() {
        checkpoints++;
        if (selected) {
          selected = false;
          if (boundary === 'native') throw original;
          currentFailure = original;
        }
        return Reflect.apply(get, this, []);
      };
    } else if (sql.startsWith('UPDATE')) {
      const run = statement.run;
      statement.run = function(this: StatementSync, ...values: SqlArguments) {writes++; return Reflect.apply(run, this, values);};
    }
    return statement;
  };
  const port = boundedOriginalSql(database, primarySqlLimits, execution, () => {
    if (currentFailure !== undefined) {const cause = currentFailure; currentFailure = undefined; throw cause;}
  }, wal);
  try {
    port.prepareWalCheckpoint();
    const write = port.database.prepare('UPDATE sample SET n = ?');
    write.run(1); write.run(2);
    selected = true;
    assert.throws(() => write.run(3), cause => cause === original);
    assert.equal(writes, 2);
    assert.equal(checkpoints, 1);
    write.run(3);
    assert.equal(checkpoints, 2, 'The failed checkpoint never erased its original charge');
    assert.equal(preparations, 2, 'Retry consumes the same retained native statement');
    assert.equal(writes, 3);
  } finally {database.close(); port.retireClosedNativeAliases();}
  scratch.passed();
});
}

test('WAL terminal work remains available when another write is refused before native acquisition', () => {
  const database = new DatabaseSync(':memory:');
  const wal = boundedOriginalWal(54, 0, 4096);
  assert(wal);
  wal.configure(4096);
  const port = boundedOriginalSql(database, primarySqlLimits, execution, undefined, wal);
  port.prepareWalCheckpoint();
  try {
    port.database.exec('BEGIN IMMEDIATE');
    port.database.prepare('CREATE TABLE committed(n INTEGER)').run();
    assert.throws(() => port.database.prepare('INSERT INTO committed VALUES (1)'),
      {code: 'ClientRequestJournalWalUnavailable'});
    port.database.exec('COMMIT');
    assert.equal(database.isTransaction, false);
    assert.equal(database.prepare("SELECT count(*) AS n FROM sqlite_master WHERE name = 'committed'").get()?.n, 1);
    assert.throws(() => port.database.exec('BEGIN IMMEDIATE'), {code: 'ClientRequestJournalWalUnavailable'});
    assert.equal(database.isTransaction, false);
  } finally {database.close(); port.retireClosedNativeAliases();}
});

test('failed native writes keep their WAL write charge and cannot borrow terminal work', () => {
  const database = new DatabaseSync(':memory:');
  database.exec('CREATE TABLE samples(n INTEGER UNIQUE); INSERT INTO samples VALUES (1)');
  const wal = boundedOriginalWal(40, 0, 8192);
  assert(wal);
  wal.configure(4096);
  const port = boundedOriginalSql(database, primarySqlLimits, execution, undefined, wal);
  port.prepareWalCheckpoint();
  try {
    const write = port.database.prepare('INSERT INTO samples VALUES (?)');
    assert.throws(() => write.run(1), {code: 'ERR_SQLITE_ERROR'});
    assert.throws(() => write.run(2), {code: 'ClientRequestJournalWalUnavailable'});
    assert.equal(database.prepare('SELECT count(*) AS n FROM samples').get()?.n, 1);
  } finally {database.close(); port.retireClosedNativeAliases();}
});

test('selected primary metadata uses original bounded cursors instead of native All vectors', async () => {
  const {scratch, directory} = await fixture();
  openCombinedJournal(directory).close();
  instrument(state => {
    const journal = openCombinedJournal(directory, options(), 'existing');
    try { assert.equal(journal.readAbsent(ref), undefined); }
    finally { journal.close(); }
    assert.equal(state.nativeAll, 0); assert.ok(state.maxCursorSteps > 1);
    assert.equal(state.database?.isOpen, false);
  }, {primaryPath: directory});
  scratch.passed();
});

test('row overflow retains only its bounded result and one native lookahead before original close', async () => {
  const {scratch, directory} = await fixture();
  openCombinedJournal(directory).close();
  instrument(state => {
    assert.throws(() => openCombinedJournal(directory,
      options({...execution, maxResultRows: 1}), 'existing'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(state.nativeAll, 0); assert.equal(state.maxCursorSteps, 2);
    assert.equal(state.database?.isOpen, false);
  }, {primaryPath: directory});
  scratch.passed();
});

test('unsupported original bind extent refuses before native statement invocation without changing old public field validation', async () => {
  const {scratch, directory} = await fixture();
  instrument(state => {
    // Startup now admits the complete own usage-schema name vector. The
    // selected namespace remains within its 256-code-unit public field bound.
    const limits = {...execution, maxParameterBytes: 512};
    const journal = openCombinedJournal(directory, options(limits));
    limits.maxParameterBytes = 100000;
    try {
      const before = state.nativeCalls;
      assert.throws(() => journal.readAbsent({...ref, namespaceId: '界'.repeat(256)}),
        {code: 'ClientRequestJournalSqlUnavailable'});
      assert.equal(state.nativeCalls, before);
      assert.equal(journal.readAbsent(ref), undefined);
      assert.equal(state.nativeCalls, before + 1);
    } finally { journal.close(); }
    assert.equal(state.database?.isOpen, false);
  });
  scratch.passed();
});

test('completed cached Journal reads retain one statement and operand refusal leaves the same original usable', async () => {
  const {scratch, directory} = await fixture();
  instrument(state => {
    const journal = openCombinedJournal(directory, options({...execution, maxParameterBytes: 512}));
    try {
      const calls = state.nativeCalls, prepared = state.preparations.length;
      for (let index = 0; index < 128; index++) {
        assert.equal(journal.readAbsent(ref), undefined);
      }
      assert.equal(state.nativeCalls, calls + 128);
      assert.equal(state.preparations.length, prepared + 1);
      assert.throws(() => journal.readAbsent({...ref, namespaceId: '界'.repeat(256)}),
        {code: 'ClientRequestJournalSqlUnavailable'});
      assert.equal(state.nativeCalls, calls + 128);
      assert.equal(journal.readAbsent(ref), undefined);
      assert.equal(state.nativeCalls, calls + 129);
      assert.equal(state.preparations.length, prepared + 1);
    } finally { journal.close(); }
    assert.equal(state.database?.isOpen, false);
  });
  scratch.passed();
});

test('failed original cursor close and pending database close retain the same native connection until its close ACK', async () => {
  const {scratch, directory} = await fixture();
  openCombinedJournal(directory).close();
  instrument(state => {
    let failure: unknown;
    try { openCombinedJournal(directory, options(), 'existing'); } catch (cause) { failure = cause; }
    assert(failure instanceof Error && 'primaryFailure' in failure && 'cleanupHandle' in failure);
    assert.equal(errorCode(failure), 'SqliteJournalInitializationCleanupPending');
    const transaction = failure.primaryFailure;
    assert(transaction instanceof Error && 'outcome' in transaction && 'connectionUsable' in transaction);
    assert.equal(errorCode(transaction), 'LocalSqliteStoreRollbackFailed');
    assert.equal(transaction.outcome, 'unknown');
    assert.equal(transaction.connectionUsable, false);
    assert.equal(errorCode(transaction.cause), 'ClientRequestJournalSqlCleanupPending');
    const handle = failure.cleanupHandle;
    assert(handle && typeof handle === 'object' && 'status' in handle && 'retry' in handle &&
      typeof handle.status === 'function' && typeof handle.retry === 'function');
    assert.equal(handle.status().pending, true);
    assert.equal(state.database?.isOpen, true);
    assert.equal(state.closes, 1);
    assert.equal(handle.retry().pending, false);
    assert.equal(state.database?.isOpen, false); assert.equal(state.closes, 2);
    assert.equal(handle.retry().pending, false); assert.equal(state.closes, 2);
  }, {cursorFailure: true, firstClosePending: true, primaryPath: directory});
  scratch.passed();
});

test('selected preparation current callback cannot reenter the same Journal before native preparation', async () => {
  const {scratch, directory} = await fixture();
  instrument(state => {
    let journal: Journal, nestedFailure: unknown;
    let armed = false, inputRead = false, currentReads = 0, nestedAttempts = 0;
    const selectedRef = {...ref, get namespaceId() {
      // The facade and ensureOpen current checks precede argument access.
      // Arm once here so the next callback is inside selected preparation,
      // rather than relying on a count of those separate outer checks.
      if (!inputRead) {inputRead = true; armed = true;}
      return ref.namespaceId;
    }};
    journal = openCombinedJournal(directory, {...options(), primaryCurrent() {
      if (!armed) return;
      currentReads++;
      armed = false;
      nestedAttempts++;
      try { journal.readAbsent(ref); }
      catch (cause) { nestedFailure = cause; }
    }});
    try {
      const before = state.nativeCalls, prepared = state.preparations.length;
      assert.equal(journal.readAbsent(selectedRef), undefined);
      assert.equal(inputRead, true);
      assert.equal(nestedAttempts, 1);
      assert.equal(currentReads, 1);
      assert.equal(errorCode(nestedFailure), 'ClientRequestJournalSqlCleanupPending');
      assert.equal(state.nativeCalls, before + 1);
      assert.equal(state.preparations.length, prepared + 1);
      assert.equal(journal.readAbsent(ref), undefined);
      assert.equal(state.nativeCalls, before + 2);
    } finally { journal.close(); }
    assert.equal(state.database?.isOpen, false);
  });
  scratch.passed();
});

// Completed native calls are not a retained resource; obsolete call ceilings
// cannot silently revive a different admission contract.
test('obsolete statement call ceilings refuse before filesystem acquisition', async () => {
  const {scratch, directory} = await fixture();
  assert.throws(() => openCombinedJournal(directory,
    options(Object.assign({...execution}, {maxStatementCalls: 1000}))),
    {code: 'InvalidClientRequestJournalConfiguration'});
  assert.equal(existsSync(directory), false);
  scratch.passed();
});
