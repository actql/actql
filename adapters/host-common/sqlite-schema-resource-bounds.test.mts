import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import fs from 'node:fs';
import {appendFileSync, readFileSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {inspectSqliteSnapshot} from './sqlite-format-inspection.mjs';
import type {SqliteSchemaReadLimits} from './sqlite-schema-resource-bounds.mjs';
import {openCombinedSqliteTestJournal} from '../host-node/fixtures/combined-sqlite-journal.fixture.mjs';

const defaults = Object.freeze({maxSchemaBytes: 1024 * 1024,
  maxSchemaEntries: 256, maxSchemaPages: 256, maxWalFrames: 131072});
const options = (changes?: Partial<SqliteSchemaReadLimits>) => ({maxSourceBytes: 64 * 1024 * 1024,
  schemaReadLimits: {...defaults, ...changes}});
async function fixture({wal = false, tables = 2, pageSize = 4096, checkpointFirstTable = true} = {}) {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'sqlite-schema-original-', label: 'same-copy pre-native schema resource bounds',
  });
  const path = join(scratch.path, 'source.sqlite3');
  const database = new DatabaseSync(path);
  database.exec(`PRAGMA page_size = ${pageSize}`);
  if (wal) database.exec('PRAGMA journal_mode = WAL');
  database.exec('CREATE TABLE t0(value TEXT)');
  if (wal && checkpointFirstTable) database.exec('PRAGMA wal_checkpoint(TRUNCATE)');
  for (let index = 1; index < tables; index++) database.exec(`CREATE TABLE t${index}(value TEXT)`);
  if (!wal) database.close();
  return {scratch, path, database, close() {if (database.isOpen) database.close();}};
}
function countTables(database: DatabaseSync) {
  return database.prepare("SELECT count(*) AS n FROM sqlite_master WHERE type = 'table'").get()!.n as number;
}
function beforeNativeOpen(body: () => void) {
  const open = DatabaseSync.prototype.open;
  let opens = 0;
  DatabaseSync.prototype.open = function (this: DatabaseSync) {opens++; return Reflect.apply(open, this, []);};
  try {body(); return opens;} finally {DatabaseSync.prototype.open = open;}
}

// Real independent SQLite-written files and WALs. Resource inspection uses
// only original-copy FDs before native open, and supplies no facility issuer,
// SQL semantic admission, capacity, Run permission or normal Host positive.
test('schema footprint inspection precedes native open and leaves original bytes unchanged', async () => {
  const f = await fixture();
  const before = readFileSync(f.path);
  try {
    assert.equal(beforeNativeOpen(() => {
      assert.equal(inspectSqliteSnapshot(f.path, countTables, options()), 2);
    }), 1);
    assert.deepEqual(readFileSync(f.path), before);
  } finally {f.close();}
  f.scratch.passed();
});

test('selected own-DDL support compares original SQL bytes before native schema interpretation', async () => {
  const f = await fixture();
  const before = readFileSync(f.path);
  try {
    const selected = {...options(), schemaSqlSupport: [
      'CREATE TABLE t0(value TEXT)', 'CREATE TABLE t1(value TEXT)',
    ]};
    assert.equal(beforeNativeOpen(() => assert.equal(
      inspectSqliteSnapshot(f.path, countTables, selected), 2)), 1);
    assert.deepEqual(readFileSync(f.path), before);
  } finally {f.close();}
  f.scratch.passed();
});

test('an extra valid view stays unsupported before native open, without becoming a language error', async () => {
  const f = await fixture({tables: 1});
  let source: DatabaseSync | undefined = new DatabaseSync(f.path);
  source.exec('CREATE VIEW v AS SELECT value FROM t0');
  source.close(); source = undefined;
  const before = readFileSync(f.path);
  try {
    assert.equal(beforeNativeOpen(() => assert.throws(() => inspectSqliteSnapshot(f.path,
      countTables, {...options(), schemaSqlSupport: ['CREATE TABLE t0(value TEXT)']}),
    {code: 'SqliteSchemaPreparationUnavailable'})), 0);
    assert.equal(inspectSqliteSnapshot(f.path, database => database.prepare(
      "SELECT count(*) AS n FROM sqlite_schema WHERE type = 'view'").get()!.n as number), 1);
    assert.deepEqual(readFileSync(f.path), before);
  } finally {f.close();}
  f.scratch.passed();
});

test('own-DDL support reads the committed WAL schema rather than the older main-file definition', async () => {
  const f = await fixture({wal: true});
  const before = readFileSync(f.path + '-wal');
  try {
    assert.equal(beforeNativeOpen(() => assert.throws(() => inspectSqliteSnapshot(f.path,
      countTables, {...options(), schemaSqlSupport: ['CREATE TABLE t0(value TEXT)']}),
    {code: 'SqliteSchemaPreparationUnavailable'})), 0);
    assert.equal(inspectSqliteSnapshot(f.path, countTables, {...options(), schemaSqlSupport: [
      'CREATE TABLE t0(value TEXT)', 'CREATE TABLE t1(value TEXT)',
    ]}), 2);
    assert.deepEqual(readFileSync(f.path + '-wal'), before);
  } finally {f.close();}
  f.scratch.passed();
});

test('own-DDL support reads the first schema committed only in WAL', async () => {
  const f = await fixture({wal: true, tables: 1, checkpointFirstTable: false});
  const mainBefore = readFileSync(f.path);
  const walBefore = readFileSync(f.path + '-wal');
  try {
    assert.equal(mainBefore.readUInt32BE(56), 0);
    assert.equal(beforeNativeOpen(() => {
      assert.equal(inspectSqliteSnapshot(f.path, countTables, {
        ...options(), schemaSqlSupport: ['CREATE TABLE t0(value TEXT)'],
      }), 1);
    }), 1);
    assert.deepEqual(readFileSync(f.path), mainBefore);
    assert.deepEqual(readFileSync(f.path + '-wal'), walBefore);
  } finally {f.close();}
  f.scratch.passed();
});

test('own-DDL payload overflow pages stay under the same pre-native resource visit bound', async () => {
  const f = await fixture({tables: 1, pageSize: 512});
  const sql = 'CREATE TABLE wide(' + Array.from({length: 48}, (_, i) => 'column_' + i + ' TEXT').join(',') + ')';
  const source = new DatabaseSync(f.path); source.exec(sql); source.close();
  const support = ['CREATE TABLE t0(value TEXT)', sql];
  try {
    assert.equal(inspectSqliteSnapshot(f.path, countTables,
      {...options(), schemaSqlSupport: support}), 2);
    assert.equal(beforeNativeOpen(() => assert.throws(() => inspectSqliteSnapshot(f.path,
      countTables, {...options({maxSchemaPages: 1}), schemaSqlSupport: support}),
    {code: 'SqliteSchemaPreparationUnavailable'})), 0);
  } finally {f.close();}
  f.scratch.passed();
});

test('an automatic native index with no SQL does not invent another program or require SQL parsing', async () => {
  const f = await fixture({tables: 1});
  const sql = 'CREATE TABLE unique_values(value TEXT UNIQUE)';
  const source = new DatabaseSync(f.path); source.exec(sql); source.close();
  try {
    assert.equal(inspectSqliteSnapshot(f.path, countTables,
      {...options(), schemaSqlSupport: ['CREATE TABLE t0(value TEXT)', sql]}), 2);
  } finally {f.close();}
  f.scratch.passed();
});

test('own-DDL support snapshots own DATA without reading accessor or Proxy elements', async () => {
  const f = await fixture(); let reads = 0;
  const getter: unknown[] = []; getter.length = 1;
  Object.defineProperty(getter, '0', {get() {reads++; throw new Error('NotDDLData');}});
  const proxy = new Proxy(['CREATE TABLE t0(value TEXT)'], {get() {reads++;}, ownKeys() {reads++;}} as unknown as ProxyHandler<string[]>);
  try {
    assert.equal(beforeNativeOpen(() => {
      for (const schemaSqlSupport of [getter, proxy]) assert.throws(() => inspectSqliteSnapshot(
        f.path, countTables, {...options(), schemaSqlSupport}), {code: 'SqliteSchemaPreparationUnavailable'});
    }), 0);
    assert.equal(reads, 0);
  } finally {f.close();}
  f.scratch.passed();
});

for (const [name, changes] of [['payload', {maxSchemaBytes: 1}], ['entries', {maxSchemaEntries: 1}]] as const) {
  test('unsupported schema ' + name + ' refuses before native open, not after decoding', async () => {
    const f = await fixture();
    const before = readFileSync(f.path);
    try {
      assert.equal(beforeNativeOpen(() => {
        assert.throws(() => inspectSqliteSnapshot(f.path, countTables, options(changes)),
          {code: 'SqliteSchemaPreparationUnavailable'});
      }), 0);
      assert.deepEqual(readFileSync(f.path), before);
      // The same valid input still works on the unchanged unselected route.
      assert.equal(inspectSqliteSnapshot(f.path, countTables), 2);
    } finally {f.close();}
    f.scratch.passed();
  });
}

test('schema traversal follows original interior-table pages with a pre-read visit bound', async () => {
  const f = await fixture({tables: 100, pageSize: 512});
  try {
    assert.equal(inspectSqliteSnapshot(f.path, countTables, options()), 100);
    assert.equal(beforeNativeOpen(() => {
      assert.throws(() => inspectSqliteSnapshot(f.path, countTables, options({maxSchemaPages: 1})),
        {code: 'SqliteSchemaPreparationUnavailable'});
    }), 0);
  } finally {f.close();}
  f.scratch.passed();
});

// Build a controlled trailer only in this new disposable fixture. The valid
// committed WAL prefix was written by SQLite. Use a page from its checkpointed
// one-table main DB, so trusting the last frame instead of the last valid
// commit would undercount schema entries. This is not old-state recovery.
function appendSmallerSchemaTail(f: Awaited<ReturnType<typeof fixture>>, validChecksum: boolean) {
  const walPath = f.path + '-wal', wal = readFileSync(walPath), db = readFileSync(f.path);
  const p = wal.readUInt32BE(8), frameSize = p + 24;
  assert(wal.length >= 32 + frameSize);
  assert.equal((wal.length - 32) % frameSize, 0);
  const frame = Buffer.alloc(frameSize);
  frame.writeUInt32BE(1, 0);
  frame.writeUInt32BE(validChecksum ? 0 : db.readUInt32BE(28), 4);
  frame.writeUInt32BE(wal.readUInt32BE(16), 8);
  frame.writeUInt32BE(wal.readUInt32BE(20), 12);
  db.copy(frame, 24, 0, p);
  const previous = wal.length - frameSize;
  let a = wal.readUInt32BE(previous + 16), b = wal.readUInt32BE(previous + 20);
  const little = wal.readUInt32BE(0) === 0x377f0682;
  for (const bytes of [frame.subarray(0, 8), frame.subarray(24)]) {
    const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    for (let offset = 0; offset < bytes.length; offset += 8) {
      a = (a + view.getUint32(offset, little) + b) >>> 0;
      b = (b + view.getUint32(offset + 4, little) + a) >>> 0;
    }
  }
  frame.writeUInt32BE(validChecksum ? a : (a ^ 1) >>> 0, 16);
  frame.writeUInt32BE(b, 20);
  appendFileSync(walPath, frame);
}

for (const tail of ['none', 'uncommitted', 'invalid-checksum']) {
  test('schema budget uses the same last committed WAL prefix with ' + tail + ' tail', async () => {
    const f = await fixture({wal: true});
    if (tail !== 'none') appendSmallerSchemaTail(f, tail === 'uncommitted');
    const dbBefore = readFileSync(f.path), walBefore = readFileSync(f.path + '-wal');
    try {
      assert.equal(inspectSqliteSnapshot(f.path, countTables, options()), 2);
      assert.equal(beforeNativeOpen(() => {
        assert.throws(() => inspectSqliteSnapshot(f.path, countTables,
          options({maxSchemaEntries: 1})), {code: 'SqliteSchemaPreparationUnavailable'});
      }), 0);
      assert.deepEqual(readFileSync(f.path), dbBefore);
      assert.deepEqual(readFileSync(f.path + '-wal'), walBefore);
    } finally {f.close();}
    f.scratch.passed();
  });
}

test('same Journal reopen consumes schema support bounds without replacing format or original rows', async () => {
  const f = await fixture({tables: 1});
  f.close();
  const path = join(f.scratch.path, 'client.sqlite3');
  const policy = {maxDatabaseBytes: 1024 * 1024, maxWalFrames: 200000,
    primarySqlLimits: {maxPreparedStatements: 256, maxSqlBytes: 8192, maxTotalSqlBytes: 262144},
    primaryExecutionLimits: {maxParameters: 32, maxParameterBytes: 262144, maxResultRows: 128}};
  openCombinedSqliteTestJournal(path, policy).close();
  const before = readFileSync(path);
  assert.equal(beforeNativeOpen(() => {
    assert.throws(() => openCombinedSqliteTestJournal(path,
      {...policy, primarySchemaLimits: {...defaults, maxSchemaBytes: 1}}, 'existing'),
    {code: 'SqliteSchemaPreparationUnavailable'});
  }), 0);
  openCombinedSqliteTestJournal(path, {...policy, primarySchemaLimits: defaults}, 'existing').close();
  assert.deepEqual(readFileSync(path), before);
  f.scratch.passed();
});

type SchemaCopyFailure = {
  code: string;
  primaryFailure: unknown;
  cleanupHandle: {
    status(): {pending: boolean};
    retry(): {pending: boolean; errors: readonly {error: unknown}[]};
  };
};
for (const mode of ['false', 'throw']) {
  test('schema copy FD ' + mode + ' close stays Unknown with its original owner before native open', async () => {
    const f = await fixture();
    const temporary = await createOwnedScratch({
      parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
      prefix: 'sqlite-schema-close-copy-', label: 'same-copy close outcome fixture',
    });
    const open = fs.openSync, close = fs.closeSync;
    const originalCause = new Error('OriginalSchemaCopyClosePending');
    let selected: number | undefined, failure: SchemaCopyFailure | undefined;
    let closes = 0, replacementCloses = 0;
    fs.openSync = function (path, flags, ...rest) {
      const fd = Reflect.apply(open, this, [path, flags, ...rest]);
      if (typeof path === 'string' && path.includes('actql-journal-format-') && typeof flags === 'number') {
        selected = fd;
      }
      return fd;
    };
    fs.closeSync = function (fd) {
      if (fd === selected) {
        closes++;
        if (mode === 'throw') throw originalCause;
        return false;
      }
      return Reflect.apply(close, this, [fd]);
    };
    syncBuiltinESMExports();
    try {
      assert.equal(beforeNativeOpen(() => {
        assert.throws(() => inspectSqliteSnapshot(f.path, countTables, {
          ...options(), temporaryDirectory: temporary.path,
        }), error => {
          failure = error as SchemaCopyFailure;
          return failure.code === 'SqliteJournalInitializationCleanupPending' &&
            failure.cleanupHandle?.status().pending === true;
        });
      }), 0);
      assert(failure);
      assert(selected !== undefined);
      assert.equal(fs.fstatSync(selected).isFile(), true);
      const primary = failure.primaryFailure;
      if (mode === 'throw') assert.equal(primary, originalCause);
      else {
        assert(primary instanceof TypeError);
        assert.equal(primary.message, 'SqliteInspectionFileCloseUnknown');
      }
      fs.closeSync = function (fd) {
        if (fd === selected) { replacementCloses++; return; }
        return Reflect.apply(close, this, [fd]);
      };
      syncBuiltinESMExports();
      for (let attempt = 0; attempt < 2; attempt++) {
        const observed: ReturnType<SchemaCopyFailure['cleanupHandle']['retry']> = failure.cleanupHandle.retry();
        assert.equal(observed.pending, true);
        assert(observed.errors.length > 0);
        assert(observed.errors.every(({error}) => error === primary));
      }
      assert.equal(closes, 1);
      assert.equal(replacementCloses, 0);
      assert.equal(fs.fstatSync(selected).isFile(), true);
    } finally {
      fs.openSync = open;
      fs.closeSync = close;
      syncBuiltinESMExports();
      // The injected closer left this fixture's FD open. Teardown is not a product close ACK.
      if (closes !== 0) Reflect.apply(close, fs, [selected]);
      f.close();
    }
    f.scratch.passed();
    temporary.passed();
  });
}

test('DB and WAL copying reuse one backing instead of assuming loop-local backing retirement', async () => {
  const f = await fixture({wal: true});
  const open = fs.openSync, read = fs.readSync;
  const sources = new Set(), backings = new Set();
  fs.openSync = function (path, flags, ...rest) {
    const fd = Reflect.apply(open, this, [path, flags, ...rest]);
    if (path === f.path || path === f.path + '-wal') sources.add(fd);
    return fd;
  };
  fs.readSync = function (this: typeof fs, fd: number, bytes: NodeJS.ArrayBufferView, ...rest: unknown[]) {
    if (sources.has(fd)) backings.add(bytes.buffer);
    return Reflect.apply(read, this, [fd, bytes, ...rest]);
  } as typeof read;
  syncBuiltinESMExports();
  try {
    assert.equal(inspectSqliteSnapshot(f.path, countTables, options()), 2);
    assert.equal(sources.size, 2);
    assert.equal(backings.size, 1);
  } finally {
    fs.openSync = open;
    fs.readSync = read;
    syncBuiltinESMExports();
    f.close();
  }
  f.scratch.passed();
});
