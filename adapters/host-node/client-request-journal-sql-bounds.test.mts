import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {existsSync, lstatSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
import {boundedJournalWalFrames, boundedPrimarySql, createJournalPrimaryConnection}
  from './client-request-journal-sql.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';

const defaults = {maxPreparedStatements: 1000,
  maxSqlBytes: 65536, maxTotalSqlBytes: 1024 * 1024};
const ref = {namespaceId: 'missing', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
  runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
async function fixture() {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'journal-sql-bound-', label: 'actual Journal primary SQL lifetime'});
  return {scratch, directory: join(scratch.path, 'requests')};
}

// Native observations are explicit test instrumentation, not product getters
// or an operational admission. Restore every prototype before returning.
type Observation = {
  database?: DatabaseSync;
  calls: number;
  prepared: number;
  bytes: number;
  preparedBytes: number;
  successfulPreparations: number;
  failPrepare?: Error;
};
type Journal = ReturnType<typeof openClientRequestJournal>;

function observe(action: (state: Observation) => void) {
  const open = DatabaseSync.prototype.open, exec = DatabaseSync.prototype.exec;
  const prepare = DatabaseSync.prototype.prepare;
  const byteLength = Buffer.byteLength;
  const state: Observation = { calls: 0, prepared: 0, bytes: 0,
    preparedBytes: 0, successfulPreparations: 0};
  DatabaseSync.prototype.open = function(this: DatabaseSync) {
    state.database = this; return Reflect.apply(open, this, []);
  };
  DatabaseSync.prototype.exec = function(this: DatabaseSync, sql: string) {
    state.calls++; state.bytes += Reflect.apply(byteLength, Buffer, [sql, 'utf8']);
    return Reflect.apply(exec, this, [sql]);
  };
  DatabaseSync.prototype.prepare = function(this: DatabaseSync, sql: string) {
    state.calls++; state.prepared++;
    const size = Reflect.apply(byteLength, Buffer, [sql, 'utf8']);
    state.bytes += size; state.preparedBytes += size;
    if (state.failPrepare !== undefined) throw state.failPrepare;
    const statement = Reflect.apply(prepare, this, [sql]);
    state.successfulPreparations++;
    return statement;
  };
  try { action(state); }
  finally {
    DatabaseSync.prototype.open = open; DatabaseSync.prototype.exec = exec;
    DatabaseSync.prototype.prepare = prepare;
  }
  return state;
}

test('retained statement and SQL byte ceilings refuse before another native preparation and still close', async () => {
  const {scratch, directory} = await fixture();
  const cases = [{maxPreparedStatements: 1}, {maxSqlBytes: 1},
    {maxTotalSqlBytes: 1}];
  for (const [index, selected] of cases.entries()) {
    observe(state => {
      let journal: Journal | undefined;
      try {
        assert.throws(() => { journal = openClientRequestJournal(directory + index,
          {primarySqlLimits: {...defaults, ...selected}}); },
        {code: 'ClientRequestJournalSqlUnavailable'});
        assert.equal(state.prepared, index === 0 ? 1 : 0);
        if (index === 1) assert.equal(state.calls, 0);
        assert(state.database); assert.equal(state.database.isOpen, false);
      } finally { journal?.close(); }
    });
  }
  scratch.passed();
});

for (const [label, replacement] of [['zero', () => 0], ['NaN', () => NaN]] as const) {
test(`later byteLength replacement (${label}) cannot bypass the primary aggregate SQL ceiling`, async () => {
  const {scratch, directory} = await fixture();
    observe(state => {
      const journal = openClientRequestJournal(directory,
        {primarySqlLimits: {...defaults,
          maxPreparedStatements: 10000, maxTotalSqlBytes: 65536}});
      const byteLength = Buffer.byteLength;
      let failure: unknown, nativeCalls: number;
      try {
        Buffer.byteLength = replacement;
        for (let index = 0; index < 1000; index++) {
          try { journal.lookupReconciliationState(ref); }
          catch (cause) { failure = cause; break; }
        }
        nativeCalls = state.calls;
        try { journal.lookupReconciliationState(ref); } catch { /* Same refusal. */ }
      } finally { Buffer.byteLength = byteLength; journal.close(); }
      assert(failure instanceof Error && 'code' in failure);
      assert.equal(failure.code, 'ClientRequestJournalSqlUnavailable');
      assert.equal(state.calls, nativeCalls);
      assert.ok(state.preparedBytes <= 65536,
        'transient exec text is separate from retained prepared SQL');
      assert(state.database); assert.equal(state.database.isOpen, false);
    });
  scratch.passed();
});
}

test('actual Journal retains each returned statement within its original population until native close', async () => {
  const {scratch, directory} = await fixture();
  observe(state => {
    const primarySqlLimits = {...defaults, maxPreparedStatements: 70};
    const journal = openClientRequestJournal(directory,
      {primarySqlLimits});
    primarySqlLimits.maxPreparedStatements = 10000;
    try {
      let accepted = 0;
      for (; accepted < 100; accepted++) {
        try { assert.equal(journal.lookupReconciliationState(ref), undefined); }
        catch (error) {
          assert(error instanceof Error && 'code' in error);
          assert.equal(error.code, 'ClientRequestJournalSqlUnavailable'); break;
        }
      }
      assert.ok(accepted > 0 && accepted < 100);
      assert.equal(state.prepared, 70);
      const before = state.calls;
      assert.throws(() => journal.lookupReconciliationState(ref),
        {code: 'ClientRequestJournalSqlUnavailable'});
      assert.equal(state.calls, before);
    } finally { journal.close(); }
    assert(state.database); assert.equal(state.database.isOpen, false);
  });
  scratch.passed();
});

test('failed native preparation retains no returned statement and cannot enlarge the retained population', async () => {
  const {scratch, directory} = await fixture();
  observe(state => {
    const journal = openClientRequestJournal(directory,
      {primarySqlLimits: {...defaults, maxPreparedStatements: 70}});
    try {
      const cause = new Error('explicit original native prepare failure');
      state.failPrepare = cause;
      const retained = state.successfulPreparations;
      for (let index = 0; index < 80; index++) {
        assert.throws(() => journal.lookupReconciliationState(ref), error => error === cause);
      }
      assert.equal(state.successfulPreparations, retained);
      state.failPrepare = undefined;
      while (state.successfulPreparations < 70) {
        assert.equal(journal.lookupReconciliationState(ref), undefined);
      }
      const before = state.calls;
      assert.throws(() => journal.lookupReconciliationState(ref),
        {code: 'ClientRequestJournalSqlUnavailable'});
      assert.equal(state.calls, before);
    } finally { journal.close(); }
    assert(state.database); assert.equal(state.database.isOpen, false);
  });
  scratch.passed();
});

test('selected primary SQL limits are immutable own DATA and refuse invalid configurations before filesystem work', async () => {
  const {scratch, directory} = await fixture();
  let getterReads = 0;
  const getter = {...defaults};
  Object.defineProperty(getter, 'maxCalls', {get() { getterReads++; return 1000; }});
  const activeGetter = {...defaults};
  Object.defineProperty(activeGetter, 'maxPreparedStatements', {get() { getterReads++; return 1000; }});
  for (const [index, primarySqlLimits] of [
    {...defaults, maxCalls: 0}, {...defaults, maxCalls: 1000},
    {...defaults, maxPreparedStatements: 0}, {...defaults, maxTotalSqlBytes: Infinity},
    {...defaults, maxSqlBytes: 1.5}, {...defaults, maxPreparedStatements: -1},
    {...defaults, extra: 1}, getter, activeGetter,
  ].entries()) {
    let journal: Journal | undefined;
    const path = directory + index;
    try { assert.throws(() => { journal = openClientRequestJournal(path, {primarySqlLimits}); },
      {code: 'InvalidClientRequestJournalConfiguration'}); }
    finally { journal?.close(); }
    assert.equal(existsSync(path), false);
  }
  assert.equal(getterReads, 0); scratch.passed();
});

const canonicalExecutionLimits = {maxParameters: 8, maxParameterBytes: 100_000, maxResultRows: 64};

test('canonical positional inputs retain exact bindings through fresh, cold and live SQLite loans', async () => {
  const {scratch} = await fixture();
  const maxDatabaseBytes = 64 * 1024 * 1024;
  const deviceAndInode = (path: string) => {
    const state = lstatSync(path, {bigint: true});
    return {device: state.dev, inode: state.ino};
  };
  const usage = {reservations: 0n, records: null, payloadBytes: null} as const;
  const key = {namespace: 'numbered-binding-control', key: 'original'};
  const target = {kind: 'singleton', key} as const;
  const body = Buffer.from('retained body', 'utf8');
  const profile = {maxReservations: 4096n};
  for (const role of ['journal', 'publication'] as const) {
    const path = join(scratch.path, `${role}.sqlite3`);
    const frameBound = () => boundedJournalWalFrames(268_435_456, 0, maxDatabaseBytes)!;
    const limits = {limits: defaults, executionLimits: canonicalExecutionLimits, maxDatabaseBytes};
    const open = (kind: 'fresh' | 'existing') => observe(state => {
      const primary = createJournalPrimaryConnection(path, () => undefined);
      try {
        const store = kind === 'fresh' ? primary.openStore({...limits, walFrames: frameBound(), file: primary.selectFreshFile(),
          selection: {role, kind, profile, seed(rows) {
            rows.insertStoreUsage(1n, usage);
            assert.equal(rows.insert(key, body), 0n);
            return undefined;
          }}}) : primary.openStore({...limits, walFrames: frameBound(), file: requiredOriginal,
          selection: {role, kind, profile}, inspection: {maxSourceBytes: maxDatabaseBytes,
            validateSource: () => {
              const selected = deviceAndInode(path);
              return selected.device === requiredOriginal.device && selected.inode === requiredOriginal.inode;
            }}});
        store.readStamped(rows => {
          assert.deepEqual(rows.storeUsage(1n), usage);
          const header = rows.observe(target);
          assert(header);
          assert.equal(header.revision, 0n);
          assert.deepEqual(Buffer.from(rows.copyExact(target, header)), body);
        });
        if (role === 'publication') store.writeStamped(rows => {
          // The existing all() path binds using the bounded native iterator.
          assert.deepEqual(rows.readPublicationEvidenceUsage('untouched-scope', {rows: 64n, bodyBytes: 65_536n}),
            {rows: 0n, bodyBytes: 0n});
        });
        const singleton = primary.selectedSql!.database.prepare(localSqliteFormat.observeSingletonRecord);
        assert.equal(singleton.get(key.namespace), undefined);
        assert.throws(() => singleton.get(key.namespace, key.key, 0n), {code: 'ERR_SQLITE_ERROR', errcode: 25});
      } finally {
        assert.equal(primary.close(), undefined);
      }
      assert.equal(state.database?.isOpen, false);
    });
    open('fresh');
    const requiredOriginal = deviceAndInode(path);
    open('existing');
    assert.deepEqual(deviceAndInode(path), requiredOriginal);
  }
  scratch.passed();
});

test('anonymous and mixed placeholders keep their native binding behavior outside the generated Store SQL', () => {
  const native = new DatabaseSync(':memory:');
  try {
    const scoped = boundedPrimarySql(native, defaults, canonicalExecutionLimits).database;
    for (const sql of ['SELECT ? AS first, ? AS second', 'SELECT ?1 AS first, ? AS second']) {
      const capture = (read: () => unknown) => {
        try { return {row: read()}; } catch (caught) {
          const error = caught as Error & {code?: string; errcode?: number};
          return {code: error.code, errcode: error.errcode, message: error.message};
        }
      };
      assert.deepEqual(capture(() => scoped.prepare(sql).get(8n, null)),
        capture(() => native.prepare(sql).get(8n, null)));
    }
  } finally {
    assert.equal(native.close(), undefined);
  }
});
