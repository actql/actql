import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs, {copyFileSync, lstatSync, mkdtempSync, readdirSync, readFileSync, renameSync, rmSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, type StatementSync} from 'node:sqlite';
import {test} from 'node:test';
import type {TestContext} from 'node:test';
import {assertExistingLocalSqliteFormat} from './local-sqlite-format-inspection.mjs';
import type {bindLocalSqliteRecordRows} from './local-sqlite-record-rows.mjs';
import {boundJournalDatabaseExtent, boundedJournalWalFrames, createJournalPrimaryConnection} from '../host-node/client-request-journal-sql.mjs';
import {localSqliteCombinedFormat, localSqliteFormat as format, localSqlitePhysicalObjectCatalog}
  from './local-sqlite-format.generated.mjs';
import {bindLocalSqliteStore, localSqliteReadStampSql} from './local-sqlite-store.mjs';
import {bindCombinedKeyedRawPublication} from './combined-keyed-raw-publication.mjs';
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';
import {bindCombinedKeyedSourceJournal} from '../host-node/combined-keyed-source-journal.mjs';
import {bindCombinedMockSeedStore} from '../host-node/combined-mock-seed-store.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {acquireInstalledMockSeed, installedMockSeedStatus} from '../local-node/installed-mock-seed-read.mjs';
import type {NodeKeyedRunJournalWrite} from '../host-common/runtime-core.mjs';

type Rows = ReturnType<typeof bindLocalSqliteRecordRows>;
const target = {namespace: 'client_test', key: 'issued'};
const wire = new Uint8Array([42]);
const profile = {maxReservations: 10n};

function seedUsage(rows: Rows): undefined {
  rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
}

function fixture(t: TestContext) {
  const directory = mkdtempSync(join(tmpdir(), 'actql-local-sqlite-store-'));
  const path = join(directory, 'store.sqlite3');
  const database = new DatabaseSync(path);
  t.after(() => {
    if (database.isOpen) database.close();
    rmSync(directory, {recursive: true});
  });
  const before = lstatSync(path, {bigint: true});
  const sameFile = () => {
    const current = lstatSync(path, {bigint: true});
    return current.dev === before.dev && current.ino === before.ino;
  };
  return {path, database, sameFile};
}

function mockSeedStorePort(selected: ReturnType<typeof bindLocalSqliteStore>) {
  return {read: selected.read,
    write<Result extends SynchronousRuntimeData>(body: (rows: Rows) => Result) {
      return {result: selected.write(body)};
    },
    recoverConfirmedWrite: () => false,
  };
}

test('Mock seed revisions survive reopen and are isolated by installation, connection and resource', t => {
  const {database, path} = fixture(t);
  const store = bindLocalSqliteStore(database, () => undefined, {role: 'combined', kind: 'fresh',
    profile, seed: seedUsage});
  const bind = (selected: typeof store, scope: {installationCid: string; connection: string; resource: string}) =>
    bindCombinedMockSeedStore(mockSeedStorePort(selected), scope, 72);
  const scope = {installationCid: 'sha256:' + '1'.repeat(64), connection: 'crm', resource: 'Account'};
  const seed = (digit: string) => Uint8Array.from(Buffer.from('sha256:' + digit.repeat(64) + '0'));
  const first = bind(store, scope);
  const absent = first.observe();
  assert.equal(absent.body, null);
  assert.equal(first.observe().replace(seed('a')), true);
  assert.equal(absent.replace(seed('b')), false);
  const stale = first.observe();
  const observed = first.observe();
  assert.throws(() => observed.replace(Uint8Array.of(3)), /InvalidMockSeedRevision/u);
  observed.body!.fill(0);
  assert.equal(observed.replace(seed('b')), true, 'The copied view cannot change the original comparison');
  assert.equal(stale.replace(seed('a')), false);
  database.close();

  using reopened = new DatabaseSync(path);
  const cold = bindLocalSqliteStore(reopened, () => undefined, {role: 'combined', kind: 'existing', profile});
  assert.deepEqual(bind(cold, scope).observe().body, seed('b'));
  for (const foreign of [{...scope, installationCid: 'sha256:' + '2'.repeat(64)},
    {...scope, connection: 'second-crm'}, {...scope, resource: 'Opportunity'}]) {
    assert.equal(bind(cold, foreign).observe().body, null);
  }
  const exact = bind(cold, {...scope, connection: '\u00E9'});
  assert.equal(exact.observe().replace(seed('c')), true);
  assert.equal(bind(cold, {...scope, connection: 'e\u0301'}).observe().body, null);
});

test('Node Mock Read projects the selected seed and keeps the prior revision on refusal', async t => {
  type MockRuntime = Parameters<typeof acquireInstalledMockSeed>[0]['runtime'] & {
    clientProgramMockSeedRevisionBytes(): number;
    clientProgramMockSeedRevisionStatus(body: Uint8Array): unknown;
    clientProgramRowSourceTypedJsonPageRowCount(page: unknown): number;
  };
  const runtime = (await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js')) as unknown as MockRuntime;
  const {database} = fixture(t);
  const store = bindLocalSqliteStore(database, () => undefined, {role: 'combined', kind: 'fresh',
    profile, seed: seedUsage});
  const seedStore = bindCombinedMockSeedStore(mockSeedStorePort(store),
    {installationCid: 'sha256:' + '1'.repeat(64), connection: 'crm', resource: 'Account'},
    runtime.clientProgramMockSeedRevisionBytes());
  const snapshot = Buffer.from('{"other":{"Account":[{},{}]},"crm":{"Account":[{"Id":"1"}]}}');
  const changed = Buffer.concat([snapshot, Buffer.from('\n')]);
  const limits = {maxBytes: 512, maxNodes: 64, maxDepth: 8, maxRows: 2};
  const read = (bytes: Uint8Array, admit = (page: unknown) => runtime.clientProgramRowSourceTypedJsonPageRowCount(page)) =>
    acquireInstalledMockSeed({runtime, store: seedStore, snapshot: bytes, limits}, admit);
  let writes = 0;
  store.bindUnstampedWrite(() => {writes++;});
  assert.equal(installedMockSeedStatus(seedStore, runtime), null);
  assert.equal(read(snapshot), 1);
  assert.equal(read(snapshot), 1);
  assert.equal(writes, 1, 'An unchanged seed uses its existing record');
  const refused = new Error('row admission refused');
  assert.throws(() => read(changed, () => {throw refused;}), error => error === refused);
  assert.equal(writes, 1, 'A rejected typed page cannot import a revision');
  assert.equal(read(changed), 1);
  assert.equal(writes, 2);
  const original = seedStore.observe();
  const written = Uint8Array.from(original.body!);
  written[written.length - 1] = 49;
  assert.equal(original.replace(written), true);
  assert.throws(() => read(snapshot), {code: 'MockSeedResetRequired'});
  assert.deepEqual(JSON.parse(installedMockSeedStatus(seedStore, runtime)!), {
    digest: 'sha256:' + createHash('sha256').update(changed).digest('hex'), has_writes: true,
  });
  assert.throws(() => acquireInstalledMockSeed({runtime, store: seedStore, snapshot: changed,
    limits: {...limits, maxBytes: changed.length - 1}}, () => assert.fail('Oversized seed reached row admission')),
  {cause: 'InvalidMockSeedRows'});
  assert.equal(writes, 3);
});

test('Mock seed revision confirms only an exact original record after a commit reply is lost', t => {
  const {database} = fixture(t);
  const store = bindLocalSqliteStore(database, () => undefined, {role: 'combined', kind: 'fresh',
    profile, seed: seedUsage});
  const lost = new Error('MockSeedCommitReplyLost');
  const confirmed: boolean[] = [];
  const seed = Uint8Array.from(Buffer.from('sha256:' + 'a'.repeat(64) + '0'));
  const scope = {installationCid: 'sha256:' + '1'.repeat(64), connection: 'crm', resource: 'Account'};
  let commit = true;
  const selected = bindCombinedMockSeedStore({
    read: store.read,
    write<Result extends SynchronousRuntimeData>(body: (rows: Rows) => Result): {result: Result} {
      if (commit) store.write(body);
      throw lost;
    },
    recoverConfirmedWrite(primary, check) {
      assert.equal(primary, lost);
      const result = store.read(check);
      confirmed.push(result);
      return result;
    },
  }, scope, seed.byteLength);
  assert.equal(selected.observe().replace(seed), true);
  commit = false;
  assert.throws(() => selected.observe().replace(seed), error => error === lost);
  assert.deepEqual(confirmed, [true, false]);
});

test('both unstamped write forms invalidate the marked Store on its original connection', t => {
  const {database} = fixture(t);
  const store = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    seedUsage(rows);
  }});
  let invalidations = 0;
  store.bindUnstampedWrite(() => {invalidations++;});
  assert(store.read(rows => rows.matchExact([{key: target, revision: 0n, body: wire}])));
  assert.equal(invalidations, 0);
  assert.equal(store.write(rows => rows.compareExchange(target, 0n, wire)), 1n);
  assert.equal(invalidations, 1);
  const observed = store.writeObserved(rows => rows.compareExchange(target, 1n, wire));
  store.confirmWrite(observed, () => assert.fail('the write must have acknowledged'));
  assert.equal(invalidations, 2);
  assert(store.read(rows => rows.matchExact([{key: target, revision: 2n, body: wire}])));
});

test('the fresh catalog and caller-selected seeds are durable on the original connection', t => {
  const {path, database, sameFile} = fixture(t);
  database.exec('PRAGMA journal_mode=WAL');
  const current = () => {assert(sameFile()); return undefined;};
  const original = bindLocalSqliteStore(database, current, {kind: 'fresh', profile, seed(rows) {
    assert.equal(rows.insert(target, wire), 0n);
    rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
  }});
  const stored = original.read(rows => {
    const point = {kind: 'key', key: target} as const;
    const header = rows.observe(point);
    assert(header);
    return rows.copyExact(point, header);
  });
  assert.deepEqual(stored, wire);
  assert.throws(() => original.read(() => original.read(() => undefined)), /LocalSqliteStoreScopeActive/);
  assert.throws(() => bindLocalSqliteStore(database, current, {kind: 'fresh', profile, seed() {
    assert.fail('Existing seeds must never be replaced');
  }}), {code: 'UnknownSqliteJournalFormat'});
  assert.equal(database.close(), undefined);
  assert.equal(database.isOpen, false);

  assertExistingLocalSqliteFormat(path, {profile, maxSourceBytes: 4 * 1024 * 1024, validateSource: sameFile});
  const reopened = new DatabaseSync(path, {readOnly: true});
  try {
    const saved = bindLocalSqliteStore(reopened, current, {kind: 'existing', profile});
    assert(saved.read(rows => rows.matchExact([{key: target, revision: 0n, body: wire}])));
    assert.deepEqual(saved.read(rows => rows.storeUsage(1n)), {reservations: 0n, records: null, payloadBytes: null});
  } finally {
    assert.equal(reopened.close(), undefined);
    assert.equal(reopened.isOpen, false);
  }
});

test('failed caller seeds roll back both the catalog and application identity', t => {
  const {database, sameFile} = fixture(t);
  const current = () => {assert(sameFile()); return undefined;};
  const primary = new Error('Original seed refused');
  assert.throws(() => bindLocalSqliteStore(database, current, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    throw primary;
  }}), error => error === primary);
  assert.equal(database.isTransaction, false);
  assert.equal(database.prepare('PRAGMA main.application_id').get()?.application_id, 0);
  assert.equal(database.prepare('SELECT name FROM main.sqlite_schema').get(), undefined);
  assert.throws(() => bindLocalSqliteStore(database, current, {kind: 'existing', profile}),
    {code: 'UnknownSqliteJournalFormat'});
});

test('fresh seed mismatches roll back the complete format and keep the selected limits', t => {
  const {database, sameFile} = fixture(t);
  const selected = {maxReservations: 0n, retained: {maxRecords: 1n, maxPayloadBytes: 1n}};
  const current = () => {assert(sameFile()); return undefined;};
  const exec = database.exec;
  let commits = 0, rollbacks = 0;
  database.exec = function (sql) {
    exec.call(database, sql);
    if (sql === 'COMMIT') commits++;
    if (sql === 'ROLLBACK') rollbacks++;
  };
  const refuse = (seed: (rows: Rows) => undefined) => {
    assert.throws(() => bindLocalSqliteStore(database, current, {kind: 'fresh', profile: selected, seed}),
      {code: 'UnknownSqliteJournalFormat'});
    assert.equal(database.isTransaction, false);
    assert.equal(database.prepare('PRAGMA main.application_id').get()?.application_id, 0);
    assert.equal(database.prepare('SELECT name FROM main.sqlite_schema').get(), undefined);
  };
  refuse(rows => {rows.insert(target, wire);});
  refuse(rows => {rows.insert(target, wire); seedUsage(rows);});
  refuse(rows => {
    rows.insert(target, wire);
    rows.insertStoreUsage(1n, {reservations: 0n, records: 1n, payloadBytes: 2n});
    selected.retained.maxPayloadBytes = 2n;
  });
  assert.deepEqual({commits, rollbacks}, {commits: 0, rollbacks: 3});
  assert.equal(database.close(), undefined);
  assert.equal(database.isOpen, false);
});

for (const afterCommit of [false, true]) {
  test(`combined Store initialization reconciles a lost reply ${afterCommit ? 'after' : 'before'} COMMIT`, t => {
    const {database, path, sameFile} = fixture(t);
    database.exec('PRAGMA journal_mode=WAL');
    const role = 'combined';
    const selected = {maxReservations: 0n, retained: {maxRecords: 1n, maxPayloadBytes: 1n}};
    const totals = {reservations: 0n, records: 1n, payloadBytes: 1n};
    const current = () => {assert(sameFile()); return undefined;};
    const exec = database.exec;
    const lost = new Error('Lost original bootstrap COMMIT reply');
    let commitAttempts = 0, seedCalls = 0;
    const seed = (rows: Rows): undefined => {
      seedCalls++;
      rows.insert(target, wire);
      rows.insertStoreUsage(1n, totals);
    };
    database.exec = function (sql) {
      if (sql !== 'COMMIT') return exec.call(database, sql);
      commitAttempts++;
      if (afterCommit) exec.call(database, sql);
      throw lost;
    };
    assert.throws(() => bindLocalSqliteStore(database, current, {kind: 'fresh', role, profile: selected, seed}),
      {code: 'LocalSqliteStoreCommitOutcomeUnknown', operation: 'commit', outcome: 'unknown', cause: lost});
    assert.equal(database.isTransaction, false);
    assert.equal(database.close(), undefined);
    assert.equal(database.isOpen, false);

    const inspection = {role, profile: selected, maxSourceBytes: 4 * 1024 * 1024, validateSource: sameFile} as const;
    if (afterCommit) assertExistingLocalSqliteFormat(path, inspection);
    else assert.throws(() => assertExistingLocalSqliteFormat(path, inspection), {code: 'UnknownSqliteJournalFormat'});

    const reopened = new DatabaseSync(path);
    try {
      let recoveryWrites = 0;
      reopened.exec = function (sql) {
        if (sql === 'BEGIN IMMEDIATE') recoveryWrites++;
        return exec.call(reopened, sql);
      };
      if (!afterCommit) {
        assert.equal(reopened.prepare('PRAGMA main.application_id').get()?.application_id, 0);
        assert.equal(reopened.prepare('SELECT name FROM main.sqlite_schema').get(), undefined);
        bindLocalSqliteStore(reopened, current, {kind: 'fresh', role, profile: selected, seed});
      }
      const saved = bindLocalSqliteStore(reopened, current, {kind: 'existing', role, profile: selected});
      saved.read(rows => {
        assert(rows.matchExact([{key: target, revision: 0n, body: wire}]));
        assert.deepEqual(rows.storeUsage(1n), totals);
      });
      assert.equal(recoveryWrites, afterCommit ? 0 : 1);
    } finally {
      assert.equal(reopened.close(), undefined);
      assert.equal(reopened.isOpen, false);
    }
    assert.deepEqual({commitAttempts, seedCalls}, {commitAttempts: 1, seedCalls: afterCommit ? 1 : 2});
  });
}

test('losing the original scope before COMMIT leaves the original durable rows unchanged', t => {
  const {database} = fixture(t);
  let originalCurrent = true;
  const currentLost = new Error('Physical owner is no longer current');
  const store = bindLocalSqliteStore(database, () => {
    if (!originalCurrent) throw currentLost;
  }, {kind: 'fresh', profile, seed(rows) {rows.insert(target, wire); seedUsage(rows);}});
  const succession = new Uint8Array([7]);
  assert.throws(() => store.write(rows => {
    rows.compareExchange(target, 0n, succession);
    originalCurrent = false;
  }), error => error === currentLost);
  assert.equal(database.isTransaction, false);
  originalCurrent = true;
  assert(store.read(rows => rows.matchExact([{key: target, revision: 0n, body: wire}])));
});

test('a failed second publication write rolls back the first record and its capacity', t => {
  const {database, path} = fixture(t);
  const first = {namespace: 'publication_contract', key: 'first'};
  const second = {namespace: first.namespace, key: 'second'};
  const body = Buffer.from('{}');
  const initial = {reservations: 0n, records: 0n, payloadBytes: 0n};
  const charged = {...initial, records: 2n, payloadBytes: 4n};
  const retainedProfile = {...profile, retained: {maxRecords: 2n, maxPayloadBytes: 4n}};
  const failure = Object.assign(new Error('Second publication record write failed'), {code: 'EIO'});
  const prepare = database.prepare;
  let writes = 0;
  database.prepare = function (sql) {
    const statement = prepare.call(this, sql);
    if (sql !== format.insertRecord) return statement;
    const run = statement.run;
    statement.run = function (...args) {
      if (args[0] === first.namespace) {
        writes++;
        if (args[1] === second.key) throw failure;
      }
      return Reflect.apply(run, this, args);
    };
    return statement;
  };
  const store = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', role: 'combined', profile: retainedProfile,
    seed(rows) {rows.insertStoreUsage(1n, initial);}});
  const write = () => store.write(rows => {
    rows.insert(first, body);
    rows.replaceStoreUsage(1n, initial, charged);
    assert(rows.matchExact([{key: first, revision: 0n, body}]));
    assert.deepEqual(rows.storeUsage(1n), charged);
    rows.insert(second, body);
  });
  assert.throws(write, cause => cause === failure);
  assert.equal(writes, 2);
  assert.equal(database.isTransaction, false);
  database.close();

  const reopened = new DatabaseSync(path);
  try {
    const same = bindLocalSqliteStore(reopened, () => undefined, {kind: 'existing', role: 'combined', profile: retainedProfile});
    same.read(rows => {
      assert.equal(rows.observe({kind: 'key', key: first}), undefined);
      assert.equal(rows.observe({kind: 'key', key: second}), undefined);
      assert.deepEqual(rows.storeUsage(1n), initial);
    });
  } finally {reopened.close();}
});

for (const afterCommit of [false, true]) {
  test(`a 65-record publication observes the same records and capacity after a ${afterCommit ? 'lost COMMIT reply' : 'refused COMMIT'}`, t => {
    const {database, path, sameFile} = fixture(t);
    const namespace = 'publication_contract';
    const retained = {key: {namespace, key: 'retained'}, revision: 0n, body: Buffer.from('{"x":0}')};
    const selected = Array.from({length: 65}, (_, index) => ({
      key: {namespace, key: `member-${index}`}, revision: 0n, body: Buffer.from('{}'),
    }));
    const initial = {reservations: 0n, records: 1n, payloadBytes: BigInt(retained.body.length)};
    const charged = {...initial, records: initial.records + BigInt(selected.length),
      payloadBytes: initial.payloadBytes + selected.reduce((bytes, row) => bytes + BigInt(row.body.length), 0n)};
    const retainedProfile = {...profile, retained: {maxRecords: charged.records, maxPayloadBytes: charged.payloadBytes}};
    const current = () => { assert(sameFile()); return undefined; };
    const store = bindLocalSqliteStore(database, current, {kind: 'fresh', role: 'combined', profile: retainedProfile,
      seed(rows) {
        rows.insert(retained.key, retained.body);
        rows.insertStoreUsage(1n, initial);
      }});

    const exec = database.exec;
    const failure = Object.assign(new Error('Original publication COMMIT reply unavailable'), {code: 'EIO'});
    let inject = true, writing = false, attempts = 0, commits = 0, writes = 0;
    t.mock.method(database, 'exec', function(this: DatabaseSync, sql: string) {
      if (sql !== 'COMMIT' || !writing) return exec.call(this, sql);
      attempts++;
      if (inject && !afterCommit) {
        inject = false;
        throw failure;
      }
      exec.call(this, sql);
      commits++;
      if (inject) {
        inject = false;
        throw failure;
      }
    });
    function write() {
      writing = true;
      try {
        return store.writeObserved(rows => {
          writes++;
          for (const row of selected) rows.insert(row.key, row.body);
          rows.replaceStoreUsage(1n, initial, charged);
        });
      } finally { writing = false; }
    }
    const outcome = write();
    assert.equal(inject, false);
    assert.equal(database.isTransaction, false);
    const originalUnknown = (cause: unknown) => {
      assert(cause instanceof Error);
      assert.equal(cause.cause, failure);
      assert.equal((cause as {code?: string}).code, 'LocalSqliteStoreCommitOutcomeUnknown');
      return true;
    };
    const observe = (owner: typeof store, confirmed = selected) => () => owner.read(rows => {
      assert.equal(rows.matchExact([retained, ...confirmed]), true);
      assert.deepEqual(rows.storeUsage(1n), charged);
      return undefined;
    });

    const last = selected[64];
    for (const foreign of [
      {...last, body: Buffer.from('[]')},
      {...last, revision: 1n},
      {...last, key: {...last.key, key: 'other-member'}},
    ]) {
      assert.throws(() => store.confirmWrite(outcome, observe(store, [...selected.slice(0, 64), foreign])),
        originalUnknown);
    }
    if (afterCommit) {
      store.confirmWrite(outcome, observe(store));
    } else {
      assert.throws(() => store.confirmWrite(outcome, observe(store)), originalUnknown);
      store.read(rows => {
        assert.equal(rows.matchExact([retained]), true);
        assert.deepEqual(rows.storeUsage(1n), initial);
        for (const row of selected) assert.equal(rows.observe({kind: 'key', key: row.key}), undefined);
      });
      store.confirmWrite(write(), () => assert.fail('An acknowledged retry needs no confirmation read'));
    }
    assert.deepEqual({attempts, commits, writes},
      {attempts: afterCommit ? 1 : 2, commits: 1, writes: afterCommit ? 1 : 2});

    database.close();
    using reopened = new DatabaseSync(path);
    const cold = bindLocalSqliteStore(reopened, current, {kind: 'existing', role: 'combined', profile: retainedProfile});
    observe(cold, [...selected].reverse())();
  });
}

test('the combined Store checks persisted Model cut originals before every COMMIT', async t => {
  const {path, database, sameFile} = fixture(t);
  const {dev, ino} = lstatSync(path, {bigint: true});
  const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
  const run = {namespace: 'client_runs', key: cid('a')};
  const scope = {namespace: 'client_model_call_scopes', key: cid('d')};
  const cut = {namespace: 'client_model_resource_cut', key: `${run.key}:${cid('b')}`};
  const holding = {...cut, key: `${cut.key}:${cid('c')}`};
  const scopeBody = Buffer.from(`${cid('b')}${cid('c')}`);
  const runBody = Buffer.from('{}');
  const empty = {namespace: 'client_model_call_ordinals', key: `${cid('b')}:0`};
  const digest = (body: Uint8Array) => `sha256:${createHash('sha256').update(body).digest('hex')}`;
  const operation = '78bf098c-f616-4f7f-94e0-2b24ddfa8a05';
  const cutRecord = (phase: 'ready' | 'prepared' | 'attempted' | 'confirmed') => Buffer.from(JSON.stringify({
    operation_id: operation,
    identity: {runId: 'parked-model', runDefinitionCid: scope.key, preparedInvocationCid: cid('e'),
      scopeCid: cid('b'), providerBindingCid: cid('f'), inputArtifactCid: cid('0'), taskIndex: 0, strategyRevision: 1},
    linked_cut_wire: JSON.stringify({link: '{}', resourceStateCid: cid('c'), originalFacts: [
      [run.namespace, run.key, 0, digest(runBody)], [scope.namespace, scope.key, 0, digest(scopeBody)],
      [empty.namespace, empty.key],
    ]}),
    request_binding: phase === 'ready' ? null : {operation_id: operation, resource_state_cid: cid('c')},
    phase,
  }));
  const store = bindLocalSqliteStore(database, () => undefined, {
    role: 'combined', kind: 'fresh', profile,
    physicalOriginal: {
      database, identity: {device: dev, inode: ino, connection: {}},
      assertCurrent() {assert(sameFile()); return undefined;},
    },
    seed(rows) {
      rows.insert(run, runBody);
      rows.insert(scope, scopeBody);
      rows.insert(cut, cutRecord('ready'));
      rows.insert(holding, Buffer.alloc(68));
      seedUsage(rows);
    },
  });
  const runtime = await import(new URL(
    '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url,
  ).href);
  assert(store.bindModelResourceCutCheck);
  let checks = 0;
  store.bindModelResourceCutCheck(rows => {
    checks++;
    assert.equal(database.isTransaction, true);
    runtime.clientCheckNodeModelResourceCutsBeforeCommit(rows, 1);
  });
  const changed = {code: 'ModelOriginalCurrentCutInvalidationRequired'};
  const changedBody = Buffer.from(scopeBody);
  changedBody[changedBody.length - 1] = 100;
  assert.throws(() => store.write(() => {
    database.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?')
      .run(changedBody, scope.namespace, scope.key);
    return undefined;
  }), changed);
  assert.throws(() => store.writeStamped(rows => rows.compareExchange(scope, 0n, scopeBody)), changed);
  const outcome = store.writeObserved(rows => rows.insert(empty, wire));
  assert.throws(() => store.confirmWrite(outcome, () => assert.fail('Refusal must precede COMMIT')), changed);
  assert.equal(database.isTransaction, false);
  store.read(rows => {
    assert(rows.matchExact([{key: scope, revision: 0n, body: scopeBody}]));
    assert.equal(rows.observe({kind: 'key', key: empty}), undefined);
    return undefined;
  });
  assert.equal(checks, 3);
  store.write(rows => rows.compareExchange(cut, 0n, cutRecord('prepared')));
  store.write(rows => rows.compareExchange(cut, 1n, cutRecord('attempted')));
  store.write(rows => rows.compareExchange(cut, 2n, cutRecord('confirmed')));
  assert.equal(store.write(rows => rows.compareExchange(scope, 0n, changedBody)), 1n);
});

test('an asynchronous seed rolls back and its leaked rows cannot use a later loan', async t => {
  const {database} = fixture(t);
  let expired: Rows | undefined, work: Promise<void> | undefined;
  let finish: () => void = () => assert.fail('Missing deferred seed');
  const later = new Promise<void>(resolve => {finish = resolve;});
  const seed = (rows: Rows) => {
    expired = rows;
    rows.insert(target, wire);
    work = later.then(() => {
      assert.throws(() => rows.insert(target, wire), /LocalSqliteStoreScopeUnavailable/);
    });
    return work;
  };
  assert.throws(() => bindLocalSqliteStore(database, () => undefined, {
    kind: 'fresh', profile,
    // @ts-expect-error An untyped caller may still supply an async hook.
    seed,
  }), /LocalSqliteStoreSeedMustBeSynchronous/);
  assert.equal(database.isTransaction, false);
  assert.equal(database.prepare('PRAGMA main.application_id').get()?.application_id, 0);
  assert.equal(database.prepare('SELECT name FROM main.sqlite_schema').get(), undefined);
  const next = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed: seedUsage});
  next.write(rows => {
    assert(expired);
    assert.throws(() => expired!.insert(target, wire), /LocalSqliteStoreScopeUnavailable/);
    assert.equal(rows.insert(target, wire), 0n);
  });
  finish();
  assert(work);
  await work;
});

test('non-synchronous current and body returns refuse COMMIT without invoking then', t => {
  const {database} = fixture(t);
  const asynchronousCurrent = async () => {};
  assert.throws(() => bindLocalSqliteStore(database,
    // @ts-expect-error The current hook must complete in the current call.
    asynchronousCurrent,
    {kind: 'fresh', profile, seed() {assert.fail('A rejected current hook must not create rows');}},
  ), /LocalSqliteStoreCurrentMustBeSynchronous/);
  assert.equal(database.isTransaction, false);
  assert.equal(database.prepare('PRAGMA main.application_id').get()?.application_id, 0);
  let thenReads = 0, changed = false;
  const thenable = Object.create({get then() {thenReads++; return () => {};}});
  const successor = new Uint8Array([7]);
  const current = () => changed ? thenable as undefined : undefined;
  const store = bindLocalSqliteStore(database, current, {
    kind: 'fresh', profile, seed(rows) {rows.insert(target, wire); seedUsage(rows);},
  });
  assert.throws(() => store.write(rows => {
    rows.compareExchange(target, 0n, successor);
    changed = true;
  }), /LocalSqliteStoreCurrentMustBeSynchronous/);
  changed = false;
  assert.throws(() => store.write(rows => {
    rows.compareExchange(target, 0n, successor);
    return thenable as {then?: never};
  }), /LocalSqliteStoreBodyMustBeSynchronous/);
  const staged = {...target, key: 'observed-thenable'};
  let stagedRevision: bigint | undefined;
  store.writeObserved(rows => {
    stagedRevision = rows.insert(staged, wire);
    return thenable as undefined;
  });
  assert.equal(stagedRevision, 0n);
  assert.equal(thenReads, 0);
  assert.equal(database.isTransaction, false);
  assert(store.read(rows => rows.matchExact([{key: target, revision: 0n, body: wire}])));
  assert.equal(store.read(rows => rows.observe({kind: 'key', key: staged})), undefined);
});

test('a lost COMMIT reply leaves one committed write for a fresh exact observation', t => {
  const {database} = fixture(t);
  const store = bindLocalSqliteStore(database, () => undefined, {
    kind: 'fresh', profile, seed(rows) {rows.insert(target, wire); seedUsage(rows);},
  });
  const exec = database.exec;
  let lost = false, writes = 0;
  database.exec = function (sql) {
    exec.call(database, sql);
    if (sql === 'COMMIT' && lost) throw new Error('Physical COMMIT reply lost');
  };
  const next = new Uint8Array([7]);
  lost = true;
  let observedLoss: unknown, usable: boolean | undefined;
  assert.throws(() => store.write(rows => {
    writes++;
    rows.compareExchange(target, 0n, next);
  }, (cause, connectionUsable) => {
    observedLoss = cause;
    usable = connectionUsable;
  }), cause => {
    assert(cause instanceof Error);
    assert.equal(cause, observedLoss);
    assert.equal(usable, true);
    assert.equal(Reflect.get(cause, 'code'), 'LocalSqliteStoreCommitOutcomeUnknown');
    assert.equal(Reflect.get(cause, 'operation'), 'commit');
    assert.equal(Reflect.get(cause, 'outcome'), 'unknown');
    return true;
  });
  lost = false;
  assert(store.read(rows => rows.matchExact([{key: target, revision: 1n, body: next}])));
  assert.equal(writes, 1);
});

for (const rollbackLost of [false, true]) {
  test(`combined Journal fences an unacknowledged COMMIT${rollbackLost ? ' when ROLLBACK fails' : ' but stays usable after ROLLBACK'}`, t => {
    const {database, path, sameFile} = fixture(t);
    const store = bindLocalSqliteStore(database, () => undefined, {
      role: 'combined', kind: 'fresh', profile, seed: seedUsage,
    });
    const exec = database.exec;
    const commitFailure = new Error('Original COMMIT refused');
    const rollbackFailure = new Error('Original ROLLBACK refused');
    const statements: string[] = [];
    database.exec = function(sql) {
      statements.push(sql);
      if (sql === 'COMMIT') throw commitFailure;
      if (sql === 'ROLLBACK' && rollbackLost) throw rollbackFailure;
      exec.call(this, sql);
    };
    let observedFailure: unknown;
    let observedUsability: boolean | undefined;
    assert.throws(() => store.write(rows => rows.insert(target, wire), (failure, usable) => {
      observedFailure = failure;
      observedUsability = usable;
    }), failure => {
      assert(failure instanceof Error);
      assert.equal(failure, observedFailure);
      assert.equal(failure.cause, commitFailure);
      assert.equal(Reflect.get(failure, 'code'), 'LocalSqliteStoreCommitOutcomeUnknown');
      assert.equal(Reflect.get(failure, 'outcome'), 'unknown');
      assert.equal(Reflect.get(failure, 'rollbackCause'), rollbackLost ? rollbackFailure : undefined);
      assert.equal(Reflect.get(failure, 'connectionUsable'), !rollbackLost);
      assert.equal(observedUsability, !rollbackLost);
      return true;
    });
    assert.deepEqual(statements, ['BEGIN IMMEDIATE', 'COMMIT', 'ROLLBACK']);
    assert.equal(database.isTransaction, rollbackLost);
    const read = (owner: typeof store) => owner.read(rows => rows.observe({kind: 'key', key: target}));
    if (rollbackLost) {
      assert.throws(() => store.read(() => assert.fail('read entered after rollback failure')),
        {code: 'LocalSqliteStoreConnectionUnusable'});
      assert.throws(() => store.write(() => assert.fail('write entered after rollback failure')),
        {code: 'LocalSqliteStoreConnectionUnusable'});
      assert.deepEqual(statements, ['BEGIN IMMEDIATE', 'COMMIT', 'ROLLBACK']);
    } else {
      database.exec = exec;
      assert.equal(read(store), undefined);
    }
    database.close();

    using reopened = new DatabaseSync(path);
    const cold = bindLocalSqliteStore(reopened, () => undefined, {role: 'combined', kind: 'existing', profile});
    assert.equal(sameFile(), true);
    assert.equal(read(cold), undefined);
  });
}

test('a read loan refuses every mutation with the original rows and capacity unchanged', t => {
  const {database} = fixture(t);
  const material = {namespace: target.namespace, key: 'reservation'};
  const another = {namespace: target.namespace, key: 'another'};
  const amount = {bytes: 4n, objects: 1n};
  const more = {bytes: 6n, objects: 2n};
  const usage = {...amount, reservations: 1n};
  const totals = {reservations: 1n, records: null, payloadBytes: null};
  const exact = {key: target, revision: 0n, body: wire};
  const store = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    rows.insertReservation(material, amount);
    rows.insertNamespaceUsage(material.namespace, usage);
    rows.insertStoreUsage(1n, totals);
    rows.insertClaim(target, 1n);
  }});
  const writer = store.write(rows => rows);
  const totalChanges = database.prepare('SELECT total_changes() AS n');
  const before = totalChanges.get()?.n;
  const attempts: [keyof Rows, unknown[]][] = [
    ['insert', [another, wire]],
    ['compareExchange', [target, 0n, new Uint8Array([7])]],
    ['removeExact', [exact]],
    ['insertReservation', [another, amount]],
    ['replaceReservation', [material, amount, more]],
    ['removeReservation', [material, amount]],
    ['insertNamespaceUsage', ['other', usage]],
    ['replaceNamespaceUsage', [material.namespace, usage, {...more, reservations: 1n}]],
    ['removeNamespaceUsage', [material.namespace, usage]],
    ['insertStoreUsage', [1n, totals]],
    ['replaceStoreUsage', [1n, totals, {...totals, reservations: 2n}]],
    ['insertClaim', [another, 2n]],
  ];
  store.read(rows => {
    assert.equal(database.isTransaction, true);
    assert.throws(() => {
      // @ts-expect-error Read loans do not expose writes.
      rows.insert(another, wire);
    }, TypeError);
    for (const [method, args] of attempts) {
      assert.equal(Reflect.get(rows, method), undefined);
      assert.throws(() => Reflect.apply(writer[method], rows, args), /LocalSqliteStoreWriteScopeRequired/);
    }
    assert(rows.matchExact([exact]));
    assert.equal(rows.observe({kind: 'key', key: another}), undefined);
    assert.deepEqual(rows.reservation(material), amount);
    assert.deepEqual(rows.namespaceUsage(material.namespace), usage);
    assert.deepEqual(rows.storeUsage(1n), totals);
    assert.equal(rows.lastClaimOrdinal(target.namespace), 1n);
  });
  assert.equal(totalChanges.get()?.n, before);
  const body = new Uint8Array([7]);
  store.write(rows => {assert.equal(rows.compareExchange(target, 0n, body), 1n);});
  assert(store.read(rows => rows.matchExact([{...exact, revision: 1n, body}])));
});


test('the original bounded journal connection admits only generated BLOB slots and exact 64-bit reads', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-selected-journal-'));
  const path = join(directory, 'local.sqlite3');
  const primary = createJournalPrimaryConnection(path, () => undefined);
  let cold: ReturnType<typeof createJournalPrimaryConnection> | undefined;
  t.after(() => {
    primary.close();
    cold?.close();
    rmSync(directory, {recursive: true});
  });
  const maxDatabaseBytes = 1024 * 1024;
  const execution = {maxParameters: 7, maxParameterBytes: 64, maxResultRows: 10};
  const limits = {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000};
  const wal = boundedJournalWalFrames(100000, 0, maxDatabaseBytes);
  const database = primary.open(limits, execution, wal);
  const {database: selected, prepareWalCheckpoint} = primary.selectedSql!;
  boundJournalDatabaseExtent(database, maxDatabaseBytes, execution, wal, false, undefined, prepareWalCheckpoint);
  assert.equal(database.prepare('PRAGMA journal_mode = WAL').get()?.journal_mode, 'wal');
  database.exec('PRAGMA synchronous = FULL');
  const key = {namespace: 'data', key: 'blob'};
  const point = {kind: 'key', key} as const;
  const ordinal = 2n ** 53n + 1n;
  const original = new Uint8Array(48).fill(97);
  const successor = new Uint8Array(48).fill(98);
  const store = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed(rows) {
    assert.equal(rows.insert(key, original), 0n);
    rows.insertClaim(key, ordinal);
    rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
    return undefined;
  }});
  const before = database.prepare('SELECT total_changes() AS n').get()?.n;
  const over = new Uint8Array(49);
  Object.defineProperty(over, 'byteLength', {value: 0});
  assert.throws(() => store.write(rows => rows.compareExchange(key, 0n, over)),
    {code: 'ClientRequestJournalSqlUnavailable'});
  assert.equal(database.prepare('SELECT total_changes() AS n').get()?.n, before);
  store.read(rows => {
    const header = rows.observe(point)!;
    assert.deepEqual(header, {key: key.key, revision: 0n, bodyBytes: 48n});
    assert.deepEqual(rows.copyExact(point, header), original);
    assert.equal(rows.matchExact([{key, revision: 0n, body: original}]), true);
    assert.equal(rows.claimOrdinal(key), ordinal);
  });
  const wrongSql = selected.prepare('SELECT ? AS unrelated');
  assert.throws(() => wrongSql.get(original), {code: 'ClientRequestJournalSqlUnavailable'});
  assert.throws(() => wrongSql.setReadBigInts(true), {code: 'ClientRequestJournalSqlUnavailable'});
  assert.throws(() => selected.prepare(format.insertRecord).run(original, key.key, original),
    {code: 'ClientRequestJournalSqlUnavailable'});
  assert.equal(database.prepare('SELECT total_changes() AS n').get()?.n, before);
  assert.equal(store.write(rows => rows.compareExchange(key, 0n, successor)), 1n);
  const {dev, ino} = lstatSync(path, {bigint: true});
  assert.equal(primary.close(), undefined);
  assert.throws(() => store.read(() => undefined), (error: unknown) => {
    assert(error instanceof Error);
    assert.deepEqual(
      Object.getOwnPropertyDescriptor(error.cause, 'code')?.value, 'ClientRequestJournalSqlUnavailable',
    );
    return true;
  });

  cold = createJournalPrimaryConnection(path, () => undefined);
  const coldWal = boundedJournalWalFrames(100000, lstatSync(path).size, maxDatabaseBytes);
  const coldDatabase = cold.open(limits, execution, coldWal);
  boundJournalDatabaseExtent(coldDatabase, maxDatabaseBytes, execution, coldWal,
    false, undefined, cold.selectedSql!.prepareWalCheckpoint);
  const reopened = bindLocalSqliteStore(coldDatabase, () => undefined, {kind: 'existing', profile});
  reopened.read(rows => {
    assert.equal(rows.matchExact([{key, revision: 1n, body: successor}]), true);
    assert.equal(rows.claimOrdinal(key), ordinal);
  });
  assert.equal(cold.close(), undefined);
  const after = lstatSync(path, {bigint: true});
  assert.equal(after.dev, dev);
  assert.equal(after.ino, ino);
});


test('the actual journal groups exact guards within the original operand envelope', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-guard-batch-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  using probe = new DatabaseSync(':memory:');
  const statementPrototype = Object.getPrototypeOf(probe.prepare('SELECT 1')) as StatementSync;
  const get = statementPrototype.get;
  const selects: string[][] = [];
  t.mock.method(statementPrototype, 'get', function(this: StatementSync, ...values: Parameters<StatementSync['get']>) {
    if (this.sourceSQL === format.matchExactRecord || this.sourceSQL.startsWith('SELECT 1 WHERE NOT EXISTS (WITH guards')) {
      const operands = values.flatMap(value => value !== null && typeof value === 'object' && !ArrayBuffer.isView(value)
        ? Object.values(value) : [value]);
      selects.push(operands.filter((value): value is string => typeof value === 'string' && value !== 'data'));
    }
    return Reflect.apply(get, this, values);
  });
  const original = ['blob', 'next'].map(key => ({
    key: {namespace: 'data', key}, revision: 0n, body: Uint8Array.from({length: 48}, () => 97),
  }));
  for (const [maxParameterBytes, expectedSelects] of [[128, 1], [64, 2]] as const) {
    const primary = createJournalPrimaryConnection(join(directory, String(maxParameterBytes) + '.sqlite3'), () => undefined);
    try {
      const maxDatabaseBytes = 1024 * 1024;
      const limits = {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000};
      const execution = {maxParameters: 8, maxParameterBytes, maxResultRows: 10};
      const wal = boundedJournalWalFrames(100000, 0, maxDatabaseBytes);
      const database = primary.open(limits, execution, wal);
      boundJournalDatabaseExtent(database, maxDatabaseBytes, execution, wal, false, undefined,
        primary.selectedSql!.prepareWalCheckpoint);
      assert.equal(database.prepare('PRAGMA journal_mode = WAL').get()?.journal_mode, 'wal');
      database.exec('PRAGMA synchronous = FULL');
      const store = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed(rows) {
        for (const {key, body} of original) rows.insert(key, body);
        rows.insert({namespace: 'data', key: 'skip'}, new Uint8Array(48));
        seedUsage(rows);
        return undefined;
      }});
      store.read(rows => {
        selects.length = 0;
        assert.equal(rows.matchExact([]), true);
        assert.equal(selects.length, 0);
        assert.equal(rows.matchExact(original), true);
        assert.equal(selects.length, expectedSelects);
        assert.deepEqual(selects.flat(), ['blob', 'next']);
        selects.length = 0;
        assert.equal(rows.matchExact([{...original[0]!, body: new Uint8Array(48)}, original[1]!]), false);
        assert.equal(selects.length, 1);
        assert.deepEqual(selects.flat(), expectedSelects === 1 ? ['blob', 'next'] : ['blob']);
      });
    } finally { primary.close(); }
  }
});

test('a stamped WAL Read binds the original connection to the same snapshot as its selected rows', t => {
  const {path, database: peer} = fixture(t);
  const current = () => undefined;
  const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
  const physicalFile = {device, inode};
  assert.equal(peer.prepare('PRAGMA journal_mode = WAL').get()?.journal_mode, 'wal');
  const writer = bindLocalSqliteStore(peer, current, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    seedUsage(rows);
  }});
  const opener = createJournalPrimaryConnection(path, current);
  const cold = createJournalPrimaryConnection(path, current);
  t.after(() => {cold.close(); opener.close();});
  const limits = {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000};
  const execution = {maxParameters: 7, maxParameterBytes: 64, maxResultRows: 10};
  const wal = boundedJournalWalFrames(100000, lstatSync(path).size, 1024 * 1024);
  const opened = opener.open(limits, execution, wal, physicalFile);
  boundJournalDatabaseExtent(opened, 1024 * 1024, execution, wal, false, undefined,
    opener.selectedSql!.prepareWalCheckpoint);
  const original = opener.physicalOriginal!;
  const store = bindLocalSqliteStore(opened, current, {kind: 'existing', profile, physicalOriginal: original});
  const exact = {key: target, revision: 0n, body: wire};
  const successor = Uint8Array.of(7);
  const previous = store.readStamped((rows, stamp) => {
    assert.equal(opened.isTransaction, true);
    assert.equal(stamp.connection, store.physicalIdentity!.connection);
    assert.deepEqual([stamp.device, stamp.inode], [device, inode]);
    assert.equal(writer.write(rows => rows.compareExchange(target, 0n, successor)), 1n);
    assert(rows.matchExact([exact]));
    return stamp;
  });
  assert.equal(opened.isTransaction, false);
  store.readStamped((rows, stamp) => {
    assert.equal(stamp.connection, previous.connection);
    assert.notEqual(stamp.dataVersionRaw, previous.dataVersionRaw);
    assert(rows.matchExact([{key: target, revision: 1n, body: successor}]));
  });
  assert.equal(opener.close(), undefined);
  assert.throws(() => store.readStamped(() => assert.fail('Closed original must never lend a Read')),
    {code: 'LocalSqlitePhysicalConnectionUnavailable'});
  const fresh = cold.open(undefined, undefined, undefined, physicalFile);
  assert.throws(() => bindLocalSqliteStore(fresh, current, {kind: 'existing', profile, physicalOriginal: original}),
    /ForeignLocalSqlitePhysicalOriginal/);
  const reopened = bindLocalSqliteStore(fresh, current, {kind: 'existing', profile,
    physicalOriginal: cold.physicalOriginal!});
  reopened.readStamped((rows, stamp) => {
    assert.notEqual(stamp.connection, previous.connection);
    assert.deepEqual([stamp.device, stamp.inode], [device, inode]);
    assert(rows.matchExact([{key: target, revision: 1n, body: successor}]));
  });
  assert.equal(cold.close(), undefined);
});

test('a stamped recovery Read refuses a connection with an open transaction before BEGIN', t => {
  const {path, database} = fixture(t);
  bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    seedUsage(rows);
  }});
  database.close();
  const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
  const opener = createJournalPrimaryConnection(path, () => undefined);
  t.after(() => opener.close());
  const selected = opener.open(undefined, undefined, undefined, {device, inode}) as DatabaseSync;
  const store = bindLocalSqliteStore(selected, () => undefined, {kind: 'existing', profile,
    physicalOriginal: opener.physicalOriginal!});
  const exec = selected.exec;
  exec.call(selected, 'BEGIN');
  const statements: string[] = [];
  selected.exec = function(sql) {
    statements.push(sql);
    return exec.call(this, sql);
  };
  try {
    assert.throws(() => store.readStamped(() => assert.fail('Read must not lend rows'), undefined, true),
      {code: 'LocalSqliteStoreScopeActive'});
    assert.deepEqual(statements, []);
    assert.equal(selected.isTransaction, true);
  } finally {
    selected.exec = exec;
    exec.call(selected, 'ROLLBACK');
  }
  assert(store.readStamped(rows => rows.matchExact([{key: target, revision: 0n, body: wire}])));
});

test('a stamped Read uses the opened file and refuses its return after path replacement', t => {
  const {path, database} = fixture(t);
  const current = () => undefined;
  bindLocalSqliteStore(database, current, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    seedUsage(rows);
  }});
  database.close();
  const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
  const replacement = path + '.replacement';
  const retained = path + '.retained';
  copyFileSync(path, replacement);
  const substitute = new DatabaseSync(replacement);
  try {
    const store = bindLocalSqliteStore(substitute, current, {kind: 'existing', profile});
    assert.equal(store.write(rows => rows.compareExchange(target, 0n, Uint8Array.of(43))), 1n);
  } finally {
    substitute.close();
  }
  const expectedReplacement = readFileSync(replacement);
  const opener = createJournalPrimaryConnection(path, current);
  const refused = createJournalPrimaryConnection(path, current);
  t.after(() => {refused.close(); opener.close();});
  const opened = opener.open(undefined, undefined, undefined, {device, inode});
  const store = bindLocalSqliteStore(opened, current, {kind: 'existing', profile,
    physicalOriginal: opener.physicalOriginal!});
  let callbacks = 0;
  let matchOpened: () => boolean = () => assert.fail('Read must lend its opened file');
  assert.throws(() => store.readStamped(rows => {
    callbacks++;
    renameSync(path, retained);
    renameSync(replacement, path);
    assert.notEqual(lstatSync(path, {bigint: true}).ino, inode);
    matchOpened = () => rows.matchExact([{key: target, revision: 0n, body: wire}]);
    assert(matchOpened());
  }), {code: 'LocalSqliteOriginalFileChanged'});
  assert.equal(opened.isTransaction, false);
  assert.throws(matchOpened, {code: 'LocalSqliteStoreScopeUnavailable'});
  assert.throws(() => store.readStamped(() => {callbacks++;}), {code: 'LocalSqliteOriginalFileChanged'});
  assert.equal(callbacks, 1);
  assert.throws(() => refused.open(undefined, undefined, undefined, {device, inode}),
    {code: 'LocalSqliteOriginalFileChanged'});
  assert.equal(refused.physicalOriginal, undefined);
  assert.equal(refused.close(), undefined);
  assert.equal(opener.close(), undefined);
  assert.deepEqual(readFileSync(path), expectedReplacement);
  assert.equal(lstatSync(retained, {bigint: true}).ino, inode);
});

test('raw signed SQLite stamps admit negative markers and keep failed samples outside the Read callback', t => {
  const {database} = fixture(t);
  const current = () => undefined;
  bindLocalSqliteStore(database, current, {kind: 'fresh', profile, seed: seedUsage});
  const prepare = database.prepare;
  const readFailure = new Error('The native stamp SQL failed');
  let next: number | Error = -1;
  database.prepare = function (sql) {
    const statement = prepare.call(this, sql);
    if (sql === localSqliteReadStampSql) {
      const get = statement.get;
      statement.get = function () {
        const actual: ReturnType<typeof get> = Reflect.apply(get, this, []);
        if (next instanceof Error) throw next;
        return {...actual, data_version: next};
      };
    }
    return statement;
  };
  const original = {database, identity: {connection: {}, device: 0n, inode: 0n}, assertCurrent: current};
  const store = bindLocalSqliteStore(database, current, {kind: 'existing', profile, physicalOriginal: original});
  assert.equal(store.readStamped((_, stamp) => stamp.dataVersionRaw), -1);
  next = 0x8000_0000;
  assert.throws(() => store.readStamped(() => assert.fail('Invalid stamp must never lend rows')),
    /LocalSqliteReadStampUnavailable/);
  assert.equal(database.isTransaction, false);
  next = readFailure;
  assert.throws(() => store.readStamped(() => assert.fail('Failed stamp must never lend rows')),
    error => error === readFailure);
  assert.equal(database.isTransaction, false);
  next = -2147483648;
  assert.equal(store.readStamped((_, stamp) => stamp.dataVersionRaw), -2147483648);
  assert.equal(database.close(), undefined);
});

test('an admitted Write returns its pre-mutation stamp only after its original COMMIT is acknowledged', t => {
  const {path, database: peer} = fixture(t);
  const current = () => undefined;
  assert.equal(peer.prepare('PRAGMA journal_mode = WAL').get()?.journal_mode, 'wal');
  const peerStore = bindLocalSqliteStore(peer, current, {kind: 'fresh', profile, seed(rows) {
    rows.insert(target, wire);
    seedUsage(rows);
  }});
  const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
  const opener = createJournalPrimaryConnection(path, current);
  t.after(() => opener.close());
  const opened = opener.open(undefined, undefined, undefined, {device, inode}) as DatabaseSync;
  const exec = opened.exec;
  const prepare = opened.prepare;
  const events: string[] = [];
  let afterCommit: (() => void) | undefined;
  opened.exec = function (sql) {
    exec.call(this, sql);
    events.push(sql);
    if (sql === 'COMMIT' && afterCommit !== undefined) {
      const observe = afterCommit;
      afterCommit = undefined;
      observe();
    }
  };
  opened.prepare = function (sql) {
    const statement = prepare.call(this, sql);
    const get = statement.get;
    statement.get = function (...args) {
      events.push(sql);
      return Reflect.apply(get, this, args);
    };
    return statement;
  };
  const store = bindLocalSqliteStore(opened, current, {kind: 'existing', profile,
    physicalOriginal: opener.physicalOriginal!});
  const shot = ['BEGIN IMMEDIATE', localSqliteReadStampSql];
  let writes = 0;
  const replace = (revision: bigint, bytes: Uint8Array) => {
    events.length = 0;
    return store.writeStamped((rows, stamp) => {
      writes++;
      assert.equal(opened.isTransaction, true);
      assert.deepEqual(events, shot);
      assert.deepEqual([stamp.device, stamp.inode], [device, inode]);
      assert.equal(stamp.connection, store.physicalIdentity!.connection);
      assert.equal(rows.compareExchange(target, revision, bytes), revision + 1n);
      return stamp;
    });
  };

  const own = replace(0n, Uint8Array.of(1));
  assert.deepEqual(events, [...shot, 'COMMIT']);
  assert.equal(store.readStamped((_, stamp) => stamp.dataVersionRaw), own.dataVersionRaw);

  const peerBytes = Uint8Array.of(3);
  afterCommit = () => {
    assert.equal(opened.isTransaction, false);
    assert.equal(peerStore.write(rows => rows.compareExchange(target, 2n, peerBytes)), 3n);
    events.push('peer COMMIT');
  };
  const original = replace(1n, Uint8Array.of(2));
  assert.deepEqual(events, [...shot, 'COMMIT', 'peer COMMIT']);
  assert.equal(original.dataVersionRaw, own.dataVersionRaw);
  store.readStamped((rows, stamp) => {
    assert.notEqual(stamp.dataVersionRaw, original.dataVersionRaw);
    assert(rows.matchExact([{key: target, revision: 3n, body: peerBytes}]));
  });

  const replyLost = new Error('Lost original COMMIT reply');
  afterCommit = () => {throw replyLost;};
  assert.throws(() => replace(3n, Uint8Array.of(4)), {
    cause: replyLost, code: 'LocalSqliteStoreCommitOutcomeUnknown', operation: 'commit', outcome: 'unknown',
  });
  assert.deepEqual(events, [...shot, 'COMMIT']);
  store.readStamped(rows => {
    assert(rows.matchExact([{key: target, revision: 4n, body: Uint8Array.of(4)}]));
  });
  assert.equal(writes, 3);
  assert.equal(opener.close(), undefined);
  assert.equal(opened.isOpen, false);
  assert.equal(peer.close(), undefined);
  assert.equal(peer.isOpen, false);
});

const combinedTestDatabaseBytes = 1024 * 1024;

function combinedPrimaryOptions(path: string, file: {device: bigint; inode: bigint}) {
  return {file, maxDatabaseBytes: combinedTestDatabaseBytes,
    limits: {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000},
    executionLimits: {maxParameters: 7, maxParameterBytes: 1024,
      maxResultRows: localSqliteCombinedFormat.catalog.length + 1},
    walFrames: boundedJournalWalFrames(100000, lstatSync(path).size, combinedTestDatabaseBytes)!};
}

function combinedPhysicalFixture(t: TestContext, maxEntries = 2) {
  const directory = mkdtempSync(join(tmpdir(), 'actql-combined-physical-'));
  const path = join(directory, 'client.sqlite3');
  const owners: ReturnType<typeof createJournalPrimaryConnection>[] = [];
  t.after(() => {
    for (const owner of owners) owner.close();
    rmSync(directory, {recursive: true});
  });
  function open(kind: 'fresh' | 'existing') {
    const owner = createJournalPrimaryConnection(path, () => undefined);
    owners.push(owner);
    const readIdentity = () => {
      const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
      return {device, inode};
    };
    const file = kind === 'fresh' ? owner.selectFreshFile() : readIdentity();
    const options = combinedPrimaryOptions(path, file);
    const store = kind === 'fresh'
      ? owner.openStore({...options, selection: {role: 'combined', kind, profile, seed: seedUsage}})
      : owner.openStore({...options, selection: {role: 'combined', kind, profile}, inspection: {
        maxSourceBytes: combinedTestDatabaseBytes,
        validateSource() {
          const current = readIdentity();
          return current.device === file.device && current.inode === file.inode;
        },
      }});
    return {...store.bindPhysicalObjects!(maxEntries, 4096), close: () => owner.close()};
  }
  return {path, open};
}

test('durable preparation restores its exact semantic target and refuses retargeting', t => {
  const {open} = combinedPhysicalFixture(t);
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2',
    semantic_cid: 'sha256:' + '2'.repeat(64)};
  const first = open('fresh');
  first.rows.beginPhysicalObjectLifetime();
  first.rows.stagePhysicalObjects([original], {durable: true});
  first.close();
  const {rows: index} = open('existing');
  index.recoverPhysicalObjects([]);
  index.beginPhysicalObjectLifetime();
  assert.deepEqual(index.pendingPhysicalObject(original), original);
  assert.throws(() => index.stagePhysicalObjects([{...original, semantic_cid: 'sha256:' + '3'.repeat(64)}]),
    {code: 'PublicationObjectAccountingMismatch'});
  index.recordPhysicalObjects([original], {retainPreparations: true});
  assert.deepEqual(index.pendingPhysicalObjects(), [original]);
  index.recordPhysicalObjects([original]);
  assert.deepEqual(index.pendingPhysicalObjects(), []);
});

test('semantic batch preparation remains durable until its own alias settlement', t => {
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const {open, path} = combinedPhysicalFixture(t);
  const {rows: index} = open('fresh');
  index.beginPhysicalObjectLifetime();
  const stored = () => {
    const reader = new DatabaseSync(path, {readOnly: true});
    try { return reader.prepare('SELECT cid,byte_count,device,inode FROM physical_object_preparations').all().map(row => ({...row})); }
    finally { reader.close(); }
  };
  index.stagePhysicalObjects([original], {durable: true});
  assert.deepEqual(stored(), [original], 'a quota dirty bit alone cannot recover an unpublished semantic allocation');
  index.recordPhysicalObjects([original], {retainPreparations: true});
  assert.deepEqual(stored(), [original], 'physical directory ACK does not settle the later alias duty');
  assert.deepEqual(index.pendingPhysicalObjects(), [original]);
  assert.equal(index.physicalObjectUsage().bytes, 13);
  index.finishPhysicalPreparations([original]);
  assert.deepEqual(stored(), []);
});

test('independent physical adoption settles the same durable preparation without charging twice', t => {
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const {open, path} = combinedPhysicalFixture(t);
  const {rows: index} = open('fresh');
  index.beginPhysicalObjectLifetime();
  index.stagePhysicalObjects([original], {durable: true});
  index.recordPhysicalObjects([original], {retainPreparations: true});
  index.recordPhysicalObjects([original]);
  assert.deepEqual(index.pendingPhysicalObjects(), []);
  assert.equal(index.physicalObjectUsage().bytes, 13);
  const reader = new DatabaseSync(path, {readOnly: true});
  try { assert.deepEqual(reader.prepare('SELECT * FROM physical_object_preparations').all(), []); }
  finally { reader.close(); }
});

test('a rejected stale physical generation does not settle its pending preparation', t => {
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const successor = {...original, inode: '3'};
  const {open} = combinedPhysicalFixture(t);
  const {rows: index} = open('fresh');
  index.beginPhysicalObjectLifetime();
  index.stagePhysicalObjects([original], {durable: true});
  index.recordPhysicalObjects([successor], {retainPreparations: true});
  assert.throws(() => index.recordPhysicalObjects([original]), {code: 'PublicationObjectAccountingMismatch'});
  assert.deepEqual(index.pendingPhysicalObjects(), [original]);
  assert.deepEqual(index.physicalObject(original.cid), successor);
});

test('selected prior physical originals exclude new and retired-then-restored lifetime generations', t => {
  const {open} = combinedPhysicalFixture(t, 4);
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const untouched = {...original, cid: 'sha256:' + '2'.repeat(64), inode: '3'};
  const fresh = {...original, cid: 'sha256:' + '3'.repeat(64), inode: '4'};
  const first = open('fresh');
  first.rows.beginPhysicalObjectLifetime();
  first.rows.recordPhysicalObjects([original, untouched]);
  assert.equal(first.rows.physicalObject(original.cid, {priorLifetime: true}), undefined);
  first.seal();
  first.close();
  const {rows: index} = open('existing');
  assert.deepEqual(index.physicalObject(original.cid, {priorLifetime: true}), original);
  index.beginPhysicalObjectLifetime();
  index.recordPhysicalObjects([fresh]);
  assert.equal(index.physicalObject(fresh.cid, {priorLifetime: true}), undefined);
  index.removePhysicalObjects([original]);
  index.recordPhysicalObjects([original]);
  assert.deepEqual(index.physicalObject(original.cid), original);
  assert.equal(index.physicalObject(original.cid, {priorLifetime: true}), undefined,
    'restoring equal DATA cannot restore the prior closed allocation generation');
  assert.deepEqual(index.physicalObject(untouched.cid, {priorLifetime: true}), untouched,
    'unrelated current changes do not erase the untouched opening original');
});

test('quota recovery preserves the original pending preparation for the next owned lifetime', t => {
  const {open} = combinedPhysicalFixture(t);
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const first = open('fresh');
  first.rows.beginPhysicalObjectLifetime();
  first.rows.stagePhysicalObjects([original], {durable: true});
  // Leave the actual lifetime unsealed, as on interruption.
  first.close();
  const {rows: index} = open('existing');
  assert.equal(index.physicalObjectRecoveryRequired(), true);
  index.recoverPhysicalObjects([original]);
  assert.deepEqual(index.pendingPhysicalObjects(), [original], 'a quota census is not semantic adoption');
  index.beginPhysicalObjectLifetime();
  assert.deepEqual(index.pendingPhysicalObjects(), [original]);
  index.finishPhysicalPreparations([original]);
  assert.deepEqual(index.pendingPhysicalObjects(), []);
});

for (const {phase, recovery} of [
  {phase: 'stage', recovery: 'retry'}, {phase: 'stage', recovery: 'retire'},
  {phase: 'finish', recovery: 'retry'},
] as const) for (const afterCommit of [false, true]) {
test(`durable lifetime preparation ${phase} can ${recovery} its ${afterCommit ? 'committed' : 'rolled-back'} Unknown original`, t => {
  let armed = false, lost = false;
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2',
    semantic_cid: 'sha256:' + '2'.repeat(64)};
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && !lost && sql === 'COMMIT') {
      lost = true;
      if (afterCommit) Reflect.apply(exec, this, [sql]);
      throw Object.assign(new Error('original durable preparation reply lost'), {code: 'EIO'});
    }
    return Reflect.apply(exec, this, [sql]);
  });
  const {open} = combinedPhysicalFixture(t);
  const lifetime = open('fresh');
  const {rows: index} = lifetime;
  index.beginPhysicalObjectLifetime();
  const stage = () => index.stagePhysicalObjects([original], {durable: true});
  const finish = () => index.finishPhysicalPreparations([original]);
  if (phase === 'finish') stage();
  armed = true;
  assert.throws(phase === 'stage' ? stage : finish,
    error => error instanceof Error && 'outcome' in error && error.outcome === 'unknown');
  assert.throws(() => index.pendingPhysicalObjects(), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(() => index.stagePhysicalObjects([{...original, cid: 'sha256:' + '3'.repeat(64)}], {durable: true}),
    {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  assert.throws(() => index.finishPhysicalPreparations([{...original, inode: '3'}]),
    {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
  if (phase === 'stage' && recovery === 'retry') {
    stage();
    assert.deepEqual(index.pendingPhysicalObjects(), [original]);
  }
  finish();
  finish();
  assert.deepEqual(index.pendingPhysicalObjects(), []);
  assert.equal(index.physicalObjectUsage().objects, 0);
  assert.equal(index.physicalObjectUsage().bytes, 0);
  lifetime.seal();
  lifetime.close();
  const {rows: cold} = open('existing');
  assert.deepEqual(cold.pendingPhysicalObjects(), []);
  assert.equal(cold.physicalObject(original.cid), undefined);
  assert.equal(cold.physicalObjectUsage().bytes, 0);
});
}

test('owned physical quota lifetime seals only its bounded final changes', t => {
  let armed = false, commits = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') commits++;
    return Reflect.apply(exec, this, [sql]);
  });
  const {open} = combinedPhysicalFixture(t);
  const lifetime = open('fresh');
  const {rows: index} = lifetime;
  const first = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const second = {...first, cid: 'sha256:' + '2'.repeat(64), inode: '3'};
  index.beginPhysicalObjectLifetime();
  index.recordPhysicalObjects([first]);
  armed = true;
  index.stagePhysicalObjects([second]);
  index.recordPhysicalObjects([second]);
  assert.deepEqual(index.pendingPhysicalObjects(), []);
  index.removePhysicalObjects([second]);
  const replacement = {...first, inode: '4'};
  index.removePhysicalObjects([first]);
  index.recordPhysicalObjects([replacement]);
  assert.throws(() => index.removePhysicalObjects([first]), {code: 'PublicationObjectAccountingMismatch'});
  assert.equal(index.physicalObjectUsage().bytes, 13);
  assert.equal(commits, 0);
  lifetime.seal();
  lifetime.close();
  assert.equal(commits, 1);
  armed = false;
  const {rows: cold} = open('existing');
  assert.equal(cold.physicalObjectRecoveryRequired(), false);
  assert.deepEqual(cold.physicalObject(first.cid), replacement);
  assert.equal(cold.physicalObject(second.cid), undefined);
  assert.equal(cold.physicalObjectUsage().objects, 1);
});

for (const afterCommit of [false, true]) {
  test(`owned physical quota seal keeps its ${afterCommit ? 'committed' : 'rolled-back'} Unknown original`, t => {
    let armed = false, lost = false;
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (armed && !lost && sql === 'COMMIT') {
        lost = true;
        if (afterCommit) Reflect.apply(exec, this, [sql]);
        throw Object.assign(new Error('lost original quota seal reply'), {code: 'EIO'});
      }
      return Reflect.apply(exec, this, [sql]);
    });
    const {open} = combinedPhysicalFixture(t);
    const lifetime = open('fresh');
    const {rows: index} = lifetime;
    index.beginPhysicalObjectLifetime();
    const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
    index.recordPhysicalObjects([original]);
    armed = true;
    assert.throws(lifetime.seal,
      error => error instanceof Error && 'outcome' in error && error.outcome === 'unknown');
    assert(lost);
    assert.throws(() => index.recordPhysicalObjects([{...original, inode: '3'}]),
      {code: 'DeliveryAttemptIndexCleanupPending'});
    lifetime.seal();
    lifetime.close();
    armed = false;
    const {rows: cold} = open('existing');
    assert.equal(cold.physicalObjectRecoveryRequired(), false);
    assert.deepEqual(cold.physicalObject(original.cid), original);
    assert.equal(cold.physicalObjectUsage().bytes, 13);
  });
}

function loseNextPhysicalCommit(t: TestContext, afterCommit: boolean) {
  let armed = false;
  const exec = DatabaseSync.prototype.exec;
  const failure = Object.assign(new Error('Original physical write reply lost'), {code: 'EIO'});
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (!armed || sql !== 'COMMIT') return Reflect.apply(exec, this, [sql]);
    armed = false;
    if (afterCommit) Reflect.apply(exec, this, [sql]);
    throw failure;
  });
  return () => {armed = true;};
}

const unknownPhysicalCommit = (error: unknown) =>
  error instanceof Error && 'outcome' in error && error.outcome === 'unknown';

test('owned physical quota seal precedes but does not replace the same native close ACK', t => {
  let commits = 0, armed = false;
  const closeAttempts: DatabaseSync[] = [];
  const exec = DatabaseSync.prototype.exec, close = DatabaseSync.prototype.close;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') commits++;
    return Reflect.apply(exec, this, [sql]);
  });
  t.mock.method(DatabaseSync.prototype, 'close', function(this: DatabaseSync) {
    if (armed) {
      closeAttempts.push(this);
      if (closeAttempts.length === 1) return false;
    }
    return Reflect.apply(close, this, []);
  });
  const {open} = combinedPhysicalFixture(t);
  const lifetime = open('fresh');
  lifetime.rows.beginPhysicalObjectLifetime();
  const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  lifetime.rows.recordPhysicalObjects([original]);
  armed = true;
  lifetime.seal();
  assert.equal(commits, 1);
  assert.throws(() => lifetime.rows.physicalObjectUsage(), {code: 'DeliveryAttemptIndexCleanupPending'});
  assert.throws(lifetime.close, {name: 'TypeError', message: 'ClientRequestJournalConnectionCleanupPending'});
  lifetime.seal();
  lifetime.close();
  assert.equal(closeAttempts.length, 2);
  assert.strictEqual(closeAttempts[1], closeAttempts[0], 'retry closes the original SQLite connection');
  assert.equal(commits, 1, 'only the original native close retries after seal ACK');
  armed = false;
  const {rows: cold} = open('existing');
  assert.deepEqual(cold.physicalObject(original.cid), original);
  assert.equal(cold.physicalObjectRecoveryRequired(), false);
});

test('physical object accounting retains exact generations and bounded totals across reopen', t => {
  const {open} = combinedPhysicalFixture(t);
  const lifetime = open('fresh');
  const {rows: index} = lifetime;
  assert.equal(index.physicalObjectUsage().complete, 1);
  assert.equal(index.physicalObjectUsage().bytes, 0);
  const first = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const second = {...first, cid: 'sha256:' + '2'.repeat(64), byte_count: 17, inode: '3'};
  index.recordPhysicalObjects([first]);
  assert.equal(index.recordPhysicalObjects([second]).bytes, 30);
  const revision = index.physicalObjectUsage().ack_revision;
  assert.equal(index.recordPhysicalObjects([first, second]).ack_revision, revision);
  const foreign = {...first, inode: '4'};
  assert.throws(() => index.recordPhysicalObjects([foreign]), {code: 'PublicationObjectAccountingMismatch'});
  assert.throws(() => index.removePhysicalObjects([foreign]), {code: 'PublicationObjectAccountingMismatch'});
  assert.throws(() => index.recordPhysicalObjects([{...first, cid: 'sha256:' + '3'.repeat(64)}]),
    {code: 'DeliveryAttemptIndexLimit'});
  lifetime.close();
  const {rows: cold} = open('existing');
  assert.deepEqual(cold.physicalObject(first.cid), first);
  assert.equal(cold.physicalObjectUsage().bytes, 30);
  assert.equal(cold.removePhysicalObjects([first]).bytes, 17);
  const retired = cold.physicalObjectUsage().ack_revision;
  assert.equal(cold.removePhysicalObjects([first]).ack_revision, retired);
  assert.deepEqual(cold.physicalObject(second.cid), second);
});

for (const afterCommit of [false, true]) {
  test(`closing an unrelated ${afterCommit ? 'committed' : 'rolled-back'} physical write preserves the pending preparation`, t => {
    let armed = false;
    let commits = 0;
    const exec = DatabaseSync.prototype.exec;
    const lostReply = Object.assign(new Error('Unrelated physical write reply lost'), {code: 'EIO'});
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (armed && sql === 'COMMIT') {
        commits++;
        if (commits === 1) {
          if (afterCommit) Reflect.apply(exec, this, [sql]);
          throw lostReply;
        }
      }
      return Reflect.apply(exec, this, [sql]);
    });
    const {open} = combinedPhysicalFixture(t);
    const selected = open('fresh');
    const {rows} = selected;
    const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
    const unrelated = {cid: 'sha256:' + '2'.repeat(64), byte_count: 17, device: '1', inode: '3'};
    rows.stagePhysicalObjects([original]);
    assert.deepEqual(rows.pendingPhysicalObjects(), [original]);

    armed = true;
    assert.throws(() => rows.recordPhysicalObjects([unrelated]), unknownPhysicalCommit);
    assert.throws(() => rows.finishPhysicalPreparations([original]),
      {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
    selected.close();
    assert.equal(commits, 1, 'connection close does not acknowledge the unrelated write');
    armed = false;

    const {rows: cold} = open('existing');
    assert.deepEqual(cold.pendingPhysicalObjects(), [original]);
    assert.equal(cold.physicalObject(original.cid), undefined);
    assert.deepEqual(cold.physicalObject(unrelated.cid), afterCommit ? unrelated : undefined);
    assert.equal(cold.physicalObjectUsage().bytes, afterCommit ? unrelated.byte_count : 0);
    cold.finishPhysicalPreparations([original]);
    assert.deepEqual(cold.pendingPhysicalObjects(), []);
    assert.deepEqual(cold.physicalObject(unrelated.cid), afterCommit ? unrelated : undefined);
  });

  for (const kind of ['record', 'remove']) {
    test(`physical object ${kind} retains its ${afterCommit ? 'committed' : 'rolled-back'} Unknown until same-original confirmation`, t => {
      const arm = loseNextPhysicalCommit(t, afterCommit);
      const {open} = combinedPhysicalFixture(t);
      const lifetime = open('fresh');
      const {rows: index} = lifetime;
      const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
      const unrelated = {cid: 'sha256:' + '2'.repeat(64), byte_count: 17, device: '1', inode: '4'};
      index.recordPhysicalObjects(kind === 'remove' ? [original, unrelated] : [unrelated]);
      const mutate = (value: typeof original) => kind === 'record'
        ? index.recordPhysicalObjects([value])
        : index.removePhysicalObjects([value]);
      arm();
      assert.throws(() => mutate(original), unknownPhysicalCommit);
      assert.throws(() => index.physicalObjectUsage(), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
      assert.throws(() => mutate({...original, inode: '3'}), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
      assert.throws(() => mutate(unrelated), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});

      const confirmed = mutate(original);
      const expectedBytes = unrelated.byte_count + (kind === 'record' ? original.byte_count : 0);
      assert.equal(confirmed.bytes, expectedBytes);
      assert.equal(mutate(original).ack_revision, confirmed.ack_revision,
        'Retry cannot charge or refund the original twice');
      assert.deepEqual(index.physicalObject(original.cid), kind === 'record' ? original : undefined);
      assert.deepEqual(index.physicalObject(unrelated.cid), unrelated);
      lifetime.close();

      const {rows: cold} = open('existing');
      assert.equal(cold.physicalObjectUsage().bytes, expectedBytes);
      assert.deepEqual(cold.physicalObject(original.cid), kind === 'record' ? original : undefined);
      assert.deepEqual(cold.physicalObject(unrelated.cid), unrelated);
    });
  }

  test(`physical cleanup settles only the same ${afterCommit ? 'committed' : 'rolled-back'} uncertain installation`, t => {
    const arm = loseNextPhysicalCommit(t, afterCommit);
    const {open} = combinedPhysicalFixture(t);
    const {rows: index} = open('fresh');
    const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
    arm();
    assert.throws(() => index.recordPhysicalObjects([original]), unknownPhysicalCommit);
    assert.throws(() => index.removePhysicalObjects([{...original, inode: '3'}]),
      {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
    // The Store supplies the unlink and directory ACK before clearing quota.
    assert.equal(index.removePhysicalObjects([original]).bytes, 0);
    assert.equal(index.physicalObject(original.cid), undefined);
  });

  for (const kind of ['stage', 'finish']) {
    test(`native physical preparation ${kind} retains its ${afterCommit ? 'committed' : 'rolled-back'} Unknown original outside a lifetime`, t => {
      const arm = loseNextPhysicalCommit(t, afterCommit);
      const {open} = combinedPhysicalFixture(t);
      const {rows: index} = open('fresh');
      const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
      if (kind === 'finish') index.stagePhysicalObjects([original]);
      arm();
      assert.throws(() => kind === 'stage' ? index.stagePhysicalObjects([original]) :
        index.finishPhysicalPreparations([original]), unknownPhysicalCommit);
      assert.throws(() => index.pendingPhysicalObjects(), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
      assert.throws(() => index.finishPhysicalPreparations([{...original, inode: '3'}]),
        {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
      index.finishPhysicalPreparations([original]);
      assert.deepEqual(index.pendingPhysicalObjects(), []);
      assert.equal(index.physicalObjectUsage().bytes, 0);
    });
  }
}

test('native physical preparations distinguish concurrent generations and join the winning quota commit', t => {
  let armed = false, commits = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (armed && sql === 'COMMIT') commits++;
    return Reflect.apply(exec, this, [sql]);
  });
  const {open} = combinedPhysicalFixture(t);
  const lifetime = open('fresh');
  const {rows: index} = lifetime;
  const first = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
  const second = {...first, inode: '3'};
  index.stagePhysicalObjects([first]);
  index.stagePhysicalObjects([second]);
  assert.deepEqual(index.pendingPhysicalObjects(), [first, second]);
  assert.equal(index.physicalObjectUsage().bytes, 0);
  armed = true;
  index.recordPhysicalObjects([first]);
  assert.equal(commits, 1, 'physical charge and removal of its pending generation share a transaction');
  assert.deepEqual(index.pendingPhysicalObjects(), [second]);
  index.finishPhysicalPreparations([second]);
  assert.equal(commits, 2);
  index.finishPhysicalPreparations([second]);
  assert.equal(commits, 2);
  assert.deepEqual(index.physicalObject(first.cid), first);
  assert.equal(index.physicalObjectUsage().bytes, 13);
  lifetime.close();
  armed = false;
  const {rows: cold} = open('existing');
  assert.deepEqual(cold.pendingPhysicalObjects(), []);
  assert.deepEqual(cold.physicalObject(first.cid), first);
  assert.equal(cold.physicalObjectUsage().bytes, 13);
});

for (const afterCommit of [false, true]) {
  test(`physical capacity recovery retains its ${afterCommit ? 'committed' : 'rolled-back'} Unknown without partial coverage`, t => {
    const arm = loseNextPhysicalCommit(t, afterCommit);
    const {open} = combinedPhysicalFixture(t);
    const original = {cid: 'sha256:' + '1'.repeat(64), byte_count: 13, device: '1', inode: '2'};
    const lifetime = open('fresh');
    lifetime.rows.beginPhysicalObjectLifetime();
    lifetime.rows.recordPhysicalObjects([original]);
    lifetime.close();

    const recovering = open('existing');
    assert.equal(recovering.rows.physicalObjectRecoveryRequired(), true);
    assert.equal(recovering.rows.physicalObjectUsage().bytes, 0);
    arm();
    assert.throws(() => recovering.rows.recoverPhysicalObjects([original]), unknownPhysicalCommit);
    assert.throws(() => recovering.rows.physicalObjectUsage(), {code: 'DeliveryAttemptIndexCommitOutcomeUnknown'});
    recovering.close();

    const {rows: cold} = open('existing');
    assert.equal(cold.physicalObjectUsage().complete, 1, 'combined startup seeds quota in the original catalog write');
    assert.equal(cold.physicalObjectRecoveryRequired(), !afterCommit);
    assert.equal(cold.physicalObjectUsage().bytes, afterCommit ? 13 : 0);
    assert.deepEqual(cold.physicalObject(original.cid), afterCommit ? original : undefined);
    if (!afterCommit) cold.recoverPhysicalObjects([original]);
    assert.equal(cold.physicalObjectRecoveryRequired(), false);
    assert.deepEqual(cold.physicalObject(original.cid), original);
    assert.equal(cold.physicalObjectUsage().bytes, 13);
  });
}

for (const [damage, sql, expected] of [
  ['header', 'PRAGMA user_version=2', 'DeliveryAttemptIndexUnavailable'],
  ['table', 'PRAGMA user_version=1; DROP TABLE physical_objects', 'UnknownSqliteJournalFormat'],
  ['counter', 'PRAGMA user_version=1; DELETE FROM physical_object_usage', 'DeliveryAttemptIndexUnavailable'],
]) {
  test(`unclean physical quota refuses adopted ${damage} loss without recreating coverage`, t => {
    const {open, path} = combinedPhysicalFixture(t);
    open('fresh').close();
    const damaged = new DatabaseSync(path);
    try { damaged.exec(sql); } finally { damaged.close(); }
    const bytes = readFileSync(path);
    // The publisher checks usage before listing or reconciling objects.
    assert.throws(() => open('existing').rows.physicalObjectUsage(), {code: expected});
    assert.deepEqual(readFileSync(path), bytes);
  });
}

for (const [missing, sql, expected] of [
  ['physical_objects', 'DROP TABLE physical_objects', 'UnknownSqliteJournalFormat'],
  ['physical_object_usage', 'DROP TABLE physical_object_usage', 'UnknownSqliteJournalFormat'],
  ['physical_object_preparations', 'DROP TABLE physical_object_preparations', 'UnknownSqliteJournalFormat'],
  ['singleton', 'DELETE FROM physical_object_usage', 'DeliveryAttemptIndexUnavailable'],
]) {
  test(`physical object accounting refuses missing adopted ${missing}`, t => {
    const {open, path} = combinedPhysicalFixture(t);
    open('fresh').close();
    const damaged = new DatabaseSync(path);
    try { damaged.exec(sql); } finally { damaged.close(); }
    const bytes = readFileSync(path);
    assert.throws(() => open('fresh'), {code: 'EEXIST'});
    assert.deepEqual(readFileSync(path), bytes, 'fresh selection cannot reset the adopted inventory');
    assert.throws(() => open('existing').rows.physicalObjectUsage(), {code: expected});
    assert.deepEqual(readFileSync(path), bytes);
  });
}

test('the selected primary bootstraps and reopens Run and Publication rows in one file', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-primary-'));
  const path = join(directory, 'client-requests.sqlite3');
  const original = createJournalPrimaryConnection(path, () => undefined);
  const cold = createJournalPrimaryConnection(path, () => undefined);
  const rejected = createJournalPrimaryConnection(path, () => undefined);
  t.after(() => {rejected.close(); cold.close(); original.close(); rmSync(directory, {recursive: true});});
  const {device, inode} = original.selectFreshFile();
  const created = lstatSync(path, {bigint: true});
  assert.deepEqual([created.dev, created.ino, created.size, created.mode & 0o777n], [device, inode, 0n, 0o600n]);
  assert.throws(() => rejected.selectFreshFile(), {code: 'EEXIST'});
  assert.equal(lstatSync(path, {bigint: true}).ino, inode);
  const options = () => combinedPrimaryOptions(path, {device, inode});
  const admitModes = (owner: typeof original) => {
    const selected = owner.physicalOriginal!.database;
    assert.equal(selected.prepare('PRAGMA main.journal_mode').get()?.journal_mode, 'wal');
    assert.equal(selected.prepare('PRAGMA main.locking_mode').get()?.locking_mode, 'normal');
    assert.equal(selected.prepare('PRAGMA main.synchronous').get()?.synchronous, 2);
    assert.equal(selected.prepare('PRAGMA main.application_id').get()?.application_id,
      localSqliteCombinedFormat.applicationId);
    const physicalTable = selected.prepare("SELECT sql FROM main.sqlite_schema WHERE type='table' AND name=?");
    for (const {name, ddl} of Object.values(localSqlitePhysicalObjectCatalog)) {
      assert.equal(physicalTable.get(name)?.sql, ddl);
    }
  };
  const role = 'combined';
  const first = original.openStore({...options(), selection: {role, kind: 'fresh', profile, seed(rows) {
    admitModes(original);
    seedUsage(rows);
  }}});
  const physical = first.bindPhysicalObjects!(2, 4096);
  assert.deepEqual(physical.rows.physicalObjectUsage(), {id: 1, complete: 1, objects: 0, bytes: 0, ack_revision: 1});
  assert.equal(physical.rows.physicalObjectRecoveryRequired(), false);
  first.write(() => assert.throws(() => physical.rows.physicalObjectUsage(), {code: 'DeliveryAttemptIndexBusy'}));
  const content = {cid: 'sha256:' + '1'.repeat(64), byte_count: 256, device: '1', inode: '2'};
  const descriptor = {cid: 'sha256:' + '2'.repeat(64), byte_count: 192, device: '1', inode: '3'};
  const expected = Uint8Array.of(24);
  const publicationHead = {namespace: 'public_index', key: 'head'};
  const evidence = {namespace: 'client_local_read_evidence', key: 'evidence'};
  const logicalScope = 'sha256:' + '2'.repeat(64);
  const evidenceBody = Buffer.from(JSON.stringify({
    authorization_context: '{}', data_ceiling: '{}', egress_admission: '{}',
    request: JSON.stringify({logical_request_scope_cid: logicalScope}),
  }));
  const predecessor = first.writeStamped((rows, stamp) => {
    assert.equal(rows.insert(target, expected), 0n);
    assert.equal(rows.insert(publicationHead, expected), 0n);
    assert.equal(rows.insert(evidence, evidenceBody), 0n);
    return stamp;
  });
  physical.rows.beginPhysicalObjectLifetime();
  physical.rows.stagePhysicalObjects([content, descriptor], {durable: true});
  assert.throws(() => physical.rows.stagePhysicalObjects([{...descriptor, cid: 'sha256:' + '3'.repeat(64)}]),
    {code: 'DeliveryAttemptIndexLimit'});
  const installed = physical.rows.recordPhysicalObjects([content, descriptor], {retainPreparations: true});
  assert.deepEqual([installed.objects, installed.bytes], [2, 448]);
  // Close the same connection before its physical lifetime seals, as on interruption.
  original.close();
  assert.throws(() => physical.rows.physicalObjectUsage(), {code: 'LocalSqlitePhysicalConnectionUnavailable'});
  const bytes = readFileSync(path);
  const inspection = {maxSourceBytes: combinedTestDatabaseBytes, validateSource() {
    const selected = lstatSync(path, {bigint: true});
    return selected.dev === device && selected.ino === inode;
  }};
  assert.throws(() => rejected.openStore({...options(), inspection, selection: {role, kind: 'existing',
    profile: {maxReservations: 10n, retained: {maxRecords: 10n, maxPayloadBytes: 64n}}}}),
  {code: 'UnknownSqliteJournalFormat'});
  assert.throws(() => rejected.openStore({...options(), selection: {role, kind: 'fresh', profile, seed() {
    assert.fail('The existing original has no fresh seed authority');
  }}}), {code: 'UnknownSqliteJournalFormat'});
  assert.equal(rejected.physicalOriginal, undefined);
  assert.equal(rejected.close(), undefined);
  assert.deepEqual(readFileSync(path), bytes);
  const saved = cold.openStore({...options(), inspection, selection: {role, kind: 'existing', profile}});
  admitModes(cold);
  const recovered = saved.bindPhysicalObjects!(2, 4096);
  assert.equal(recovered.rows.physicalObjectRecoveryRequired(), true);
  const restored = recovered.rows.recoverPhysicalObjects([content, descriptor]);
  assert.deepEqual([restored.objects, restored.bytes], [2, 448]);
  assert.deepEqual(recovered.rows.pendingPhysicalObjects(), [content, descriptor]);
  recovered.rows.beginPhysicalObjectLifetime();
  recovered.rows.finishPhysicalPreparations([content, descriptor]);
  recovered.seal();
  assert.throws(() => recovered.rows.physicalObjectUsage(), {code: 'DeliveryAttemptIndexCleanupPending'});
  assert.equal(cold.physicalOriginal!.database.prepare('PRAGMA user_version').get()?.user_version, 0);
  saved.readStamped((rows, stamp) => {
    assert.notEqual(stamp.connection, predecessor.connection);
    assert.deepEqual([stamp.device, stamp.inode], [device, inode]);
    assert(rows.matchExact([{key: target, revision: 0n, body: expected}]));
    assert(rows.matchExact([{key: publicationHead, revision: 0n, body: expected}]));
  });
  const usage = saved.write(rows => rows.readPublicationEvidenceUsage(logicalScope, {rows: 2n, bodyBytes: 1024n}));
  assert.deepEqual(usage, {rows: 1n, bodyBytes: BigInt(evidenceBody.byteLength)});
  assert.equal(cold.close(), undefined);
});

test('keyed Raw commits and recovers the same two encrypted objects on the combined Store', async t => {
  const {clientNodeAdmitsPhysicalHoldingNamespace: admitsNamespace} = await import(
    '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const directory = mkdtempSync(join(tmpdir(), 'actql-combined-keyed-raw-'));
  const path = join(directory, 'client.sqlite3');
  const current = () => undefined;
  const first = createJournalPrimaryConnection(path, current);
  const cold = createJournalPrimaryConnection(path, current);
  t.after(() => { cold.close(); first.close(); rmSync(directory, {recursive: true}); });
  const file = first.selectFreshFile();
  const options = () => ({file, maxDatabaseBytes: 1024 * 1024,
    limits: {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000},
    executionLimits: {maxParameters: 7, maxParameterBytes: 4096,
      maxResultRows: localSqliteCombinedFormat.catalog.length + 1},
    walFrames: boundedJournalWalFrames(100000, lstatSync(path).size, 1024 * 1024)!});
  const admitted = first.openStore({...options(), selection: {role: 'combined', kind: 'fresh', profile, seed: seedUsage}});
  const digest = (data: string | Uint8Array) => `sha256:${createHash('sha256').update(data).digest('hex')}`;
  const maximum = {maxObjects: 2, maxObjectBytes: 4096, capacityBytes: 8192};
  const publication = join(directory, 'publication');
  const configuration = () => ({...maximum, directory: publication, storeAuthorityCid: digest('original authority'),
    privateEvidenceKey: Buffer.alloc(32, 42)});
  const raw = bindCombinedKeyedRawPublication(configuration(), admitted.bindPhysicalObjects!(2, 4096),
    current, admitsNamespace);
  const run = {namespace: 'client_runs', key: 'original-run'};
  const activationKey = {namespace: 'client_lookup_activation_originals', key: 'run:slot'};
  const pageKey = {namespace: 'client_lookup_page_originals', key: 'run:slot'};
  const batch = {namespace: activationKey.namespace, key: 'run:batch'};
  const runBody = Buffer.from('{"state":"started"}');
  const activation: NodeKeyedRunJournalWrite = {plan: {}, wire: 'activation', run, target: activationKey,
    body: Buffer.from('activation'), usage: batch, other: {...batch, namespace: pageKey.namespace},
    original: undefined, maxRunBytes: 4096};
  const page: NodeKeyedRunJournalWrite = {...activation, wire: 'page', target: pageKey, body: Buffer.from('page'),
    usage: activation.other, other: activation.usage, original: {key: activationKey, revision: 0n, body: activation.body}};
  const runtime = {
    clientNodeCheckKeyedRunJournalWrite(plan: object, original: Uint8Array, used: bigint, count: bigint, other: bigint) {
      assert.deepEqual(Buffer.from(original), runBody);
      return count === 0n && other === (plan === activation.plan ? 0n : 1n) ? {bytes: used + 16n, objects: 1n} : undefined;
    },
  };
  let journal = bindCombinedKeyedSourceJournal(admitted, runtime, 4096n);
  let live = true, foreignActivation = false;
  const ref = {} as Parameters<typeof journal.persistOriginalKeyedLookupActivation>[0];
  const facts = {} as Parameters<typeof journal.persistOriginalKeyedLookupActivation>[1];
  const request = {} as Parameters<typeof journal.persistOriginalKeyedLookupActivation>[2];
  const control = {
    checkClientCompiledEffectRunOwner: current,
    keyedLookupActivationJournalCurrent: () => live,
    keyedLookupPageJournalCurrent: () => live,
    prepareKeyedRunJournalActivation: () => activation,
    prepareKeyedRunJournalPage: () => foreignActivation
      ? {...page, plan: {}, original: {...page.original!, body: Buffer.from('foreign activation')}}
      : {...page, plan: {}},
  };
  const activate = () => journal.persistOriginalKeyedLookupActivation(ref, facts, request,
    control as unknown as Parameters<typeof journal.persistOriginalKeyedLookupActivation>[3]);
  const adopt = (original: ReturnType<typeof activate>) => journal.persistOriginalKeyedLookupPage(ref,
    {...facts, page: {}, keyedRequest: {}, activationRecord: original} as Parameters<typeof journal.persistOriginalKeyedLookupPage>[1],
    request, control as unknown as Parameters<typeof journal.persistOriginalKeyedLookupPage>[3]);
  assert.throws(activate, {code: 'ClientRunPhysicalStartDenied'});
  admitted.write(rows => {rows.insert(run, runBody);});
  assert.throws(() => adopt({...activation, batchCid: 'batch', slotCid: 'slot', batchIndex: 0, batchCount: 1}),
    {code: 'ClientKeyedLookupPageUnresolved'});
  live = false;
  assert.throws(activate, {code: 'ForeignClientKeyedLookupOriginal'});
  admitted.read(rows => assert.equal(rows.observe({kind: 'key', key: activationKey}), undefined));
  live = true;
  const lostAcknowledgment = new Error('LostActivationReturn');
  let original: ReturnType<typeof activate> | undefined;
  assert.throws(() => {
    original = activate();
    throw lostAcknowledgment;
  }, error => error === lostAcknowledgment);
  assert(original);
  assert.throws(activate, {code: 'ClientKeyedLookupActivationUnresolved'});
  live = false;
  assert.throws(() => adopt(original!), {code: 'ForeignClientKeyedLookupPage'});
  live = true;
  foreignActivation = true;
  assert.throws(() => adopt(original!), {code: 'ClientKeyedLookupPageUnresolved'});
  foreignActivation = false;
  admitted.read(rows => {
    assert(rows.matchExact([{key: activationKey, revision: 0n, body: activation.body}]));
    assert.equal(rows.observe({kind: 'key', key: pageKey}), undefined);
    assert.equal(rows.reservation(page.usage), undefined);
  });
  const bytes = Buffer.from('original raw payload');
  const binding = {wire: '{"original":"descriptor"}',
    semanticCid: digest('original semantic reference'), holdingCid: digest('original physical holding'),
    contentCid: digest(bytes), byteCount: bytes.byteLength};
  const holding = await preparePrivatePublicationHolding(raw, {...binding, name: 'lookup_raw_response'}, bytes).commit();
  assert.equal(adopt(original).wire, page.wire);
  assert.equal(holding.objects.length, 2);
  for (const original of holding.objects) {
    const envelope = readFileSync(join(publication, 'objects', original.cid.slice(7)), 'utf8');
    assert.equal(JSON.parse(envelope).version, 'actql-private-publication-evidence/0.1');
    assert.equal(envelope.includes(bytes.toString()), false);
    assert.equal(digest(envelope), original.cid);
  }
  // Simulate a process interruption between the holding ACK and quota seal.
  first.close();
  const restored = cold.openStore({...options(), inspection: {maxSourceBytes: 1024 * 1024, validateSource: () => true},
    selection: {role: 'combined', kind: 'existing', profile}});
  journal = bindCombinedKeyedSourceJournal(restored, runtime, 4096n);
  assert.throws(activate, {code: 'ClientKeyedLookupActivationUnresolved'});
  assert.throws(() => adopt(original!), {code: 'ClientKeyedLookupActivationUnresolved'});
  restored.read(rows => {
    assert(rows.matchExact([{key: activationKey, revision: 0n, body: activation.body},
      {key: pageKey, revision: 0n, body: page.body}]));
    assert.deepEqual(rows.reservation(activation.usage), {bytes: 16n, objects: 1n});
    assert.deepEqual(rows.reservation(page.usage), {bytes: 16n, objects: 1n});
  });
  const index = restored.bindPhysicalObjects!(2, 4096);
  assert.equal(index.rows.physicalObjectRecoveryRequired(), true);
  const reopened = bindCombinedKeyedRawPublication(configuration(), index, current, admitsNamespace);
  assert.deepEqual((await reopened.confirmLookupRawEvidence(binding))?.record, holding);
  assert.equal(index.rows.physicalObjectUsage().objects, 2);
  await assert.rejects(reopened.prepareLookupRawEvidence({...binding, semanticCid: digest('another reference')}, bytes),
    {code: 'PublicationStoreObjectLimit'});
  assert.equal(readdirSync(publication).some(name => name.endsWith('.sqlite3')), false);
  assert.equal(await reopened.close(), true);
});

const epochKey = {namespace: 'client_submission_epoch', key: 'authority'};
const epochBody = Buffer.from(JSON.stringify({
  authentication_key: Buffer.alloc(32, 37).toString('base64'),
  observed_at: 123,
  version: 'actql-native-submission-epoch-custody/0.1',
}));
const epochBodyBytes = BigInt(epochBody.byteLength);

test('fresh selected authority admission is part of the seeded SQLite transaction', t => {
  const {database} = fixture(t);
  const prepare = database.prepare;
  let authorityBodyReads = 0;
  database.prepare = function (sql) {
    if (sql === format.copyExactSingletonRecord) authorityBodyReads++;
    return prepare.call(database, sql);
  };
  for (const fixture of [
    {body: undefined, limit: epochBodyBytes, expectedCalls: 0},
    {body: new Uint8Array(), limit: epochBodyBytes, expectedCalls: 0},
    {body: epochBody, limit: epochBodyBytes - 1n, expectedCalls: 0},
    {body: epochBody, limit: epochBodyBytes, expectedCalls: 0, sibling: ''},
    {body: Uint8Array.of(1), limit: epochBodyBytes, expectedCalls: 1},
    {body: epochBody, limit: epochBodyBytes, expectedCalls: 1, asyncResult: true},
  ]) {
    let calls = 0;
    const previousBodyReads = authorityBodyReads;
    const selected = {...profile, epochAuthority: {maxBodyBytes: fixture.limit, admit(body: Uint8Array) {
      calls++;
      assert(database.isTransaction);
      if (fixture.asyncResult) return Promise.resolve(true) as unknown as boolean;
      return epochBody.equals(body);
    }}};
    assert.throws(() => bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile: selected, seed(rows) {
      seedUsage(rows);
      if (fixture.body !== undefined) rows.insert(epochKey, fixture.body);
      if (fixture.sibling !== undefined) rows.insert({...epochKey, key: fixture.sibling}, wire);
    }}), {code: 'UnknownSqliteJournalFormat'});
    assert.equal(calls, fixture.expectedCalls);
    assert.equal(authorityBodyReads - previousBodyReads, fixture.expectedCalls);
    assert.equal(database.isTransaction, false);
    assert.equal(database.prepare('PRAGMA main.application_id').get()?.application_id, 0);
    assert.deepEqual(database.prepare('SELECT name FROM main.sqlite_schema').all(), []);
  }
  let admitted = 0;
  const selected = {...profile, epochAuthority: {maxBodyBytes: epochBodyBytes, admit(body: Uint8Array) {
    admitted++;
    return epochBody.equals(body);
  }}};
  const store = bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile: selected, seed(rows) {
    seedUsage(rows);
    rows.insert(epochKey, epochBody);
  }});
  assert.equal(admitted, 1);
  assert(store.read(rows => rows.matchExact([{key: epochKey, revision: 0n, body: epochBody}])));
  assert.equal(database.close(), undefined);
});

test('existing selected authority refuses before writable open and admits the same exact original on both reads', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-epoch-admission-'));
  const path = join(directory, 'client-requests.sqlite3');
  const original = createJournalPrimaryConnection(path, () => undefined);
  const cold = createJournalPrimaryConnection(path, () => undefined);
  t.after(() => {cold.close(); original.close(); rmSync(directory, {recursive: true});});
  const file = original.selectFreshFile();
  const maxDatabaseBytes = 4 * 1024 * 1024;
  const options = () => ({file, maxDatabaseBytes,
    limits: {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000},
    executionLimits: {maxParameters: 7, maxParameterBytes: 512, maxResultRows: 10},
    walFrames: boundedJournalWalFrames(100000, lstatSync(path).size, maxDatabaseBytes)!});
  const store = original.openStore({...options(), selection: {kind: 'fresh', profile, seed: seedUsage}});
  const snapshot = () => readdirSync(directory).sort().map(name => {
    const member = join(directory, name);
    const {dev, ino} = lstatSync(member, {bigint: true});
    return {name, dev, ino, bytes: readFileSync(member)};
  });
  let admitted = 0;
  const selected = {...profile, epochAuthority: {maxBodyBytes: epochBodyBytes, admit(body: Uint8Array) {
    admitted++;
    return epochBody.equals(body);
  }}};
  const inspection = {maxSourceBytes: maxDatabaseBytes, validateSource: () => true};
  const reject = (expectedCalls: number) => {
    const before = snapshot();
    assert.deepEqual(before.map(member => member.name), [
      'client-requests.sqlite3', 'client-requests.sqlite3-shm', 'client-requests.sqlite3-wal',
    ]);
    assert.throws(() => cold.openStore({...options(), inspection, selection: {kind: 'existing', profile: selected}}),
      {code: 'UnknownSqliteJournalFormat'});
    assert.equal(admitted, expectedCalls);
    assert.equal(cold.physicalOriginal, undefined);
    assert.deepEqual(snapshot(), before);
  };
  reject(0);
  store.write(rows => rows.insert(epochKey, new Uint8Array(epochBody.byteLength + 1)));
  reject(0);
  store.write(rows => rows.compareExchange(epochKey, 0n, Uint8Array.of(1)));
  reject(1);
  store.write(rows => {
    rows.compareExchange(epochKey, 1n, epochBody);
    rows.insert({...epochKey, key: ''}, wire);
  });
  reject(1);
  store.write(rows => rows.removeExact({key: {...epochKey, key: ''}, revision: 0n, body: wire}));
  assert.equal(original.close(), undefined);
  const saved = cold.openStore({...options(), selection: {kind: 'existing', profile: selected},
    inspection: {...inspection, validateSource() {
      selected.epochAuthority.admit = () => assert.fail('The original selected decoder must remain bound');
      return true;
    }},
  });
  assert.equal(admitted, 3);
  assert(saved.read(rows => rows.matchExact([{key: epochKey, revision: 2n, body: epochBody}])));
  assert.equal(cold.close(), undefined);
});

test('a fresh file with an unacknowledged descriptor close cannot open the SQLite writer', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-primary-close-'));
  t.after(() => rmSync(directory, {recursive: true}));
  const path = join(directory, 'client-requests.sqlite3');
  const original = createJournalPrimaryConnection(path, () => undefined);
  const actualClose = fs.closeSync;
  const lostReply = new Error('Lost fresh descriptor close acknowledgement');
  let closeAttempts = 0;
  let retry: (() => {pending: boolean}) | undefined;
  fs.closeSync = fd => {
    closeAttempts++;
    actualClose(fd);
    throw lostReply;
  };
  syncBuiltinESMExports();
  try {
    assert.throws(() => original.selectFreshFile(), (cause: unknown) => {
      assert(cause instanceof Error && 'cleanupHandle' in cause && 'primaryFailure' in cause);
      assert.equal(cause.primaryFailure, lostReply);
      retry = (cause.cleanupHandle as {retry(): {pending: boolean}}).retry;
      return true;
    });
  } finally {
    fs.closeSync = actualClose;
    syncBuiltinESMExports();
  }
  assert.equal(retry!().pending, true);
  assert.throws(() => original.open(undefined, undefined, undefined), {code: 'ClientRequestJournalFreshFileCleanupPending'});
  assert.equal(original.physicalOriginal, undefined);
  assert.throws(() => original.close(), cause => cause === lostReply);
  assert.equal(closeAttempts, 1);
  assert.equal(lstatSync(path, {bigint: true}).size, 0n);
});

test('stamped Write reports only an acknowledged original ROLLBACK after releasing its loan', t => {
  const {path, database} = fixture(t);
  bindLocalSqliteStore(database, () => undefined, {kind: 'fresh', profile, seed: seedUsage});
  database.close();
  const {dev: device, ino: inode} = lstatSync(path, {bigint: true});
  let current = true;
  const opener = createJournalPrimaryConnection(path, () => {
    if (!current) throw new Error('Original no longer current');
    return undefined;
  });
  t.after(() => opener.close());
  const selected = opener.open(undefined, undefined, undefined, {device, inode}) as DatabaseSync;
  const actualExec = selected.exec;
  const lostReply = new Error('Original SQLite response was lost');
  let fault: 'lose-rollback' | 'lose-commit' | 'changed-after-rollback' | undefined;
  let rollbacks = 0, commits = 0, acknowledgements = 0;
  selected.exec = function (sql) {
    actualExec.call(this, sql);
    if (sql === 'ROLLBACK') {
      rollbacks++;
      if (fault === 'changed-after-rollback') current = false;
      if (fault === 'lose-rollback') throw lostReply;
    }
    if (sql === 'COMMIT') {
      commits++;
      if (fault === 'lose-commit') throw lostReply;
    }
  };
  const store = bindLocalSqliteStore(selected, () => undefined, {kind: 'existing', profile,
    physicalOriginal: opener.physicalOriginal!});
  const point = {kind: 'key', key: target} as const;
  const primary = new Error('Refused after the original first insert');
  let loan: Rows | undefined;
  const acknowledged = () => {
    assert.equal(selected.isTransaction, false);
    assert.throws(() => loan!.observe(point), /LocalSqliteStoreScopeUnavailable/);
    acknowledgements++;
    return undefined;
  };
  const refuse = () => store.writeStamped(rows => {
    loan = rows;
    rows.insert(target, wire);
    throw primary;
  }, acknowledged);
  const clean = () => store.readStamped(rows => assert.equal(rows.observe(point), undefined));

  assert.throws(refuse, failure => failure === primary);
  assert.equal(acknowledgements, 1);
  clean();
  fault = 'lose-rollback';
  assert.throws(refuse, {cause: primary, code: 'LocalSqliteStoreRollbackFailed', rollbackCause: lostReply});
  clean();
  fault = 'changed-after-rollback';
  assert.throws(refuse, failure => failure === primary);
  current = true;
  clean();
  assert.equal(acknowledgements, 1);
  assert.equal(rollbacks, 3);

  fault = 'lose-commit';
  const previous = commits;
  assert.throws(() => store.writeStamped(rows => rows.insert(target, wire), acknowledged),
    {cause: lostReply, code: 'LocalSqliteStoreCommitOutcomeUnknown'});
  assert.equal(commits, previous + 1);
  assert.equal(acknowledgements, 1);
  fault = undefined;
  assert(store.readStamped(rows => rows.matchExact([{key: target, revision: 0n, body: wire}])));
  assert.equal(opener.close(), undefined);
  assert.equal(selected.isOpen, false);
});

test('a direct Definition index collision retains the exact same Store owner for funded copy', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-definition-owner-'));
  const path = join(directory, 'client-requests.sqlite3');
  const primary = createJournalPrimaryConnection(path, () => undefined);
  const other = createJournalPrimaryConnection(path, () => undefined);
  t.after(() => {other.close(); primary.close(); rmSync(directory, {recursive: true});});
  const file = primary.selectFreshFile();
  const maxDatabaseBytes = 1024 * 1024;
  const limits = () => ({file, maxDatabaseBytes,
    limits: {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000},
    executionLimits: {maxParameters: 7, maxParameterBytes: 512, maxResultRows: 10},
    walFrames: boundedJournalWalFrames(100000, lstatSync(path).size, maxDatabaseBytes)!});
  const store = primary.openStore({...limits(), selection: {kind: 'fresh', profile, seed: seedUsage}});
  const key = {namespace: 'client_runs', key: 'original'};
  const point = {kind: 'key', key} as const;
  const definitionCid = `sha256:${'1'.repeat(64)}`;
  const body = Buffer.from(JSON.stringify({run_definition: JSON.stringify({run_definition_cid: definitionCid})}));
  assert.equal(store.writeStamped(rows => rows.insert(key, body)), 0n);
  let rollbacks = 0;
  let collision: unknown;
  assert.throws(() => store.writeStamped(rows => {
    assert.equal(rows.insert(target, wire), 0n);
    rows.insert({...key, key: 'duplicate'}, body);
  }, () => {rollbacks++; return undefined;}), failure => {
    collision = failure;
    return store.isRunDefinitionConflict(failure);
  });
  assert.equal(rollbacks, 1);
  assert.throws(() => store.writeStamped(rows => rows.insert(key, Buffer.from('{}'))), failure =>
    !store.isRunDefinitionConflict(failure) && failure instanceof Error && 'errcode' in failure && failure.errcode === 1555);
  assert(collision instanceof Error);
  const foreignError = Object.assign(new Error(collision.message), {code: 'ERR_SQLITE_ERROR', errcode: 2067});
  assert.throws(() => store.writeStamped(() => {throw foreignError;}), failure =>
    failure === foreignError && !store.isRunDefinitionConflict(failure));
  const old = store.readStamped(rows => {
    assert.equal(rows.observe({kind: 'key', key: target}), undefined);
    const header = rows.observeRunDefinitionOwner(definitionCid);
    assert(header);
    assert.deepEqual(header, {key: key.key, revision: 0n, bodyBytes: BigInt(body.length)});
    assert.deepEqual(rows.copyExact(point, header), Uint8Array.from(body));
    assert.throws(() => rows.copyExact({kind: 'key', key: target}, header), /LocalSqliteRecordChanged/);
    assert.equal(rows.observeRunDefinitionOwner(`sha256:${'2'.repeat(64)}`), undefined);
    return header;
  });
  assert.throws(() => store.readStamped(rows => rows.copyExact(point, old)), /LocalSqliteRecordChanged/);
  const another = other.openStore({...limits(), selection: {kind: 'existing', profile},
    inspection: {maxSourceBytes: maxDatabaseBytes, validateSource: () => true}});
  assert.equal(another.isRunDefinitionConflict(collision), false);
  assert.throws(() => another.readStamped(rows => rows.copyExact(point, old)), /LocalSqliteRecordChanged/);
  assert.equal(other.close(), undefined);
  assert.equal(primary.close(), undefined);
});

test('a singleton loan excludes empty and other sibling keys throughout exact copy', t => {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-singleton-'));
  const path = join(directory, 'client-requests.sqlite3');
  const primary = createJournalPrimaryConnection(path, () => undefined);
  t.after(() => {primary.close(); rmSync(directory, {recursive: true});});
  const file = primary.selectFreshFile();
  const maxDatabaseBytes = 1024 * 1024;
  const store = primary.openStore({file, maxDatabaseBytes,
    limits: {maxPreparedStatements: 60, maxSqlBytes: 4096, maxTotalSqlBytes: 24000},
    executionLimits: {maxParameters: 7, maxParameterBytes: 512, maxResultRows: 10},
    walFrames: boundedJournalWalFrames(100000, lstatSync(path).size, maxDatabaseBytes)!,
    selection: {kind: 'fresh', profile, seed: seedUsage}});
  const key = {namespace: 'client_submission_epoch', key: 'authority'};
  const singleton = {kind: 'singleton', key} as const;
  const point = {kind: 'key', key} as const;
  assert.equal(store.readStamped(rows => rows.observe(singleton)), undefined);
  store.writeStamped(rows => {
    assert.equal(rows.insert(key, wire), 0n);
    rows.insert({namespace: 'foreign_epoch', key: ''}, wire);
    return undefined;
  });
  const stale = store.readStamped(rows => {
    const header = rows.observe(singleton)!;
    const ordinary = rows.observe(point)!;
    assert.deepEqual(header, {key: key.key, revision: 0n, bodyBytes: 1n});
    assert.throws(() => rows.copyExact(point, header), /LocalSqliteRecordChanged/);
    assert.throws(() => rows.copyExact(singleton, ordinary), /LocalSqliteRecordChanged/);
    assert.deepEqual(rows.copyExact(singleton, header), wire);
    return header;
  });
  assert.throws(() => store.readStamped(rows => rows.copyExact(singleton, stale)), /LocalSqliteRecordChanged/);
  store.writeStamped(rows => {
    for (const name of ['', 'ancillary', 'z']) {
      const sibling = {...key, key: name};
      const header = rows.observe(singleton)!;
      rows.insert(sibling, wire);
      assert.equal(rows.observe(singleton), undefined);
      assert.throws(() => rows.copyExact(singleton, header), /LocalSqliteRecordChanged/);
      rows.removeExact({key: sibling, revision: 0n, body: wire});
    }
    const header = rows.observe(singleton)!;
    rows.compareExchange(key, header.revision, Uint8Array.of(43));
    assert.throws(() => rows.copyExact(singleton, header), /LocalSqliteRecordChanged/);
    const next = rows.observe(singleton)!;
    assert.equal(next.revision, 1n);
    assert.deepEqual(rows.copyExact(singleton, next), Uint8Array.of(43));
    return undefined;
  });
  assert.equal(primary.close(), undefined);
});
