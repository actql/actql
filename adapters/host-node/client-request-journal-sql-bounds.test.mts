import {createJournalPrimaryConnection} from './client-values-journal-bootstrap.mjs';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {existsSync, lstatSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';
import {openClientRequestJournal} from './client-request-journal.mjs';
import {boundedJournalWalFrames, boundedPrimarySql}
  from './client-request-journal-sql.mjs';
import {localSqliteCombinedFormat, localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import {initializeCheckpointJournal, prepareCheckpointJournalStatements} from './sqlite-checkpoint-journal-storage.mjs';

const defaults = {maxPreparedStatements: 1000,
  maxSqlBytes: 65536, maxTotalSqlBytes: 1024 * 1024};
const ref = {namespaceId: 'missing', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
  runDefinitionCid: 'sha256:' + 'b'.repeat(64)};

test('counted record replacement compares and charges both original BLOBs', () => {
  const original = new DatabaseSync(':memory:');
  try {
    original.exec(localSqliteFormat.catalog[0].ddl);
    const namespace = 'client_effect_custody', key = 'scope';
    const before = Buffer.alloc(18, 1), after = Buffer.alloc(30, 2);
    original.prepare(localSqliteFormat.insertRecord).run(namespace, key, before);
    const {database} = boundedPrimarySql(original, defaults,
      {maxParameters: 6, maxParameterBytes: 96, maxResultRows: 1});
    const replace = database.prepare(localSqliteFormat.replaceExactRecord);
    assert.throws(() => replace.run(namespace, key, 0n, before, 200n, Buffer.alloc(64)),
      {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(replace.run(namespace, key, 0n, Buffer.alloc(18), 200n, after).changes, 0);
    assert.equal(replace.run(namespace, key, 0n, before, 200n, after).changes, 1);
    const saved = original.prepare('SELECT revision, body FROM actql_records').get();
    assert.equal(saved?.revision, 200);
    assert.deepEqual(Buffer.from(saved!.body as Uint8Array), after);
  } finally {original.close();}
});

test('ordered Checkpoint records and originals reopen together after a lost COMMIT reply', async t => {
  const {scratch} = await fixture();
  const previous = new DatabaseSync(':memory:');
  t.after(() => previous.close());
  initializeCheckpointJournal(previous, createSqliteTransaction(previous, 'CheckpointOrderTest'),
    code => {throw new Error(code);});
  const old = prepareCheckpointJournalStatements(previous);
  const at = '2026-10-02T00:00:01.000Z';
  const later = '2026-10-02T00:00:02.000Z';
  const fixtures = [
    {kind: 'model_invocation', time: later, cid: 'sha256:' + 'c'.repeat(64)},
    {kind: 'effect_set', time: at, cid: 'sha256:' + 'b'.repeat(64)},
    {kind: 'prepare_attempt', time: at, cid: 'sha256:' + 'a'.repeat(64)},
  ] as const;
  const scope = 'client_pending_checkpoints/' + ref.authorityScopeCid;
  const cursorKey = (time: string, cid: string) => time === '' ? '' : Buffer.from(time).toString('hex') + '!' + cid;
  const path = join(scratch.path, 'client.sqlite3');
  const connection = new DatabaseSync(path);
  const profile = {maxReservations: 10n};
  try {
    connection.exec('PRAGMA journal_mode=WAL');
    const store = bindLocalSqliteStore(connection, () => undefined, {kind: 'fresh', role: 'combined', profile,
      seed(rows) {rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});}});
    const execute = connection.exec.bind(connection);
    let lost: 'before' | 'after' = 'after';
    let commits = 0;
    connection.exec = sql => {
      if (sql !== 'COMMIT') return execute(sql);
      commits++;
      if (lost === 'after') execute(sql);
      throw new Error('Checkpoint COMMIT reply lost');
    };
    function write(kind: string, time: string, cid: string) {
      assert.throws(() => store.write(rows => {
        rows.insert({namespace: 'test_checkpoint_original', key: cid}, Buffer.from(kind));
        rows.insert({namespace: scope, key: cursorKey(time, cid)},
          Buffer.from(JSON.stringify([['test_checkpoint_original', cid]])));
      }), {code: 'LocalSqliteStoreCommitOutcomeUnknown'});
    }
    for (const {kind, time, cid} of fixtures) {
      const preparation = kind === 'prepare_attempt';
      if (preparation) old.insertPreparation.run(kind, time, '[]', cid);
      else old.insertRun.run(kind, 'waiting_checkpoint', time, '[]', cid);
      old.insertCheckpoint.run(cid, kind, preparation ? null : kind, preparation ? kind : null,
        '{}', later, '[]', '{}', '', '[]', '', time);
      write(kind, time, cid);
    }
    lost = 'before';
    write('uncommitted', later, 'sha256:' + 'd'.repeat(64));
    assert.equal(commits, 4);
  } finally {connection.close();}
  const reopened = new DatabaseSync(path, {readOnly: true});
  try {
    assert.equal(reopened.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?')
      .get('test_checkpoint_original')?.n, 3);
    const {readPendingCheckpointExtent, readPendingCheckpointBodies} = localSqliteCombinedFormat;
    const extent = reopened.prepare(readPendingCheckpointExtent);
    const page = reopened.prepare(readPendingCheckpointBodies);
    const [model, effect, preparation] = fixtures;
    const cursors = [['', ''], [at, preparation.cid], [at.slice(0, -1), effect.cid], [later, model.cid]] as const;
    for (const [time, cid] of cursors) {
      const expected = old.pendingPage.all(time, time, cid, 2);
      const binding = [scope, cursorKey(time, cid), 2] as const;
      const size = extent.get(...binding);
      const linked = page.all(...binding);
      assert.equal(size?.rows, expected.length);
      assert.equal(size?.owners, expected.length);
      assert.deepEqual(linked.map(row => [row.owner_key, Buffer.from(row.owner_body as Uint8Array).toString()]),
        expected.map(row => [row.checkpoint_cid, row.checkpoint_id]));
    }
    const plan = reopened.prepare('EXPLAIN QUERY PLAN ' + readPendingCheckpointBodies).all(scope, '', 101)
      .map(row => row.detail).join('\n');
    assert.match(plan, /SEARCH.*actql_records.*namespace=\? AND record_key>\?/u);
    assert.match(plan, /SEARCH o.*namespace=\? AND record_key=\?/u);
  } finally {reopened.close();}
  scratch.passed();
});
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
