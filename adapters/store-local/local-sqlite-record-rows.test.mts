import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {test} from 'node:test';
import type {TestContext} from 'node:test';
import {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';
import {localSqliteFormat as format} from './local-sqlite-format.generated.mjs';
import {bindLocalSqliteRecordRows} from './local-sqlite-record-rows.mjs';

const bytes = (body: string) => new TextEncoder().encode(body);
const key = (namespace: string, key: string) => ({namespace, key});

function fixture(t: TestContext) {
  const directory = mkdtempSync(join(tmpdir(), 'actql-sqlite-rows-'));
  const database = new DatabaseSync(join(directory, 'local.sqlite3'));
  t.after(() => {
    if (database.isOpen) database.close();
    rmSync(directory, {recursive: true});
  });
  let selected: object | undefined;
  let commitCount = 0, loseCommit = false;
  const transaction = createSqliteTransaction({
    get isTransaction() {return database.isTransaction;},
    exec(sql) {
      database.exec(sql);
      if (sql === 'COMMIT') {
        commitCount++;
        if (loseCommit) throw new Error('Test stopped after physical COMMIT');
      }
    },
  }, 'LocalSqliteRecord');
  database.exec('BEGIN IMMEDIATE');
  for (const entry of format.catalog) database.exec(entry.ddl);
  database.exec('COMMIT');
  const rows = bindLocalSqliteRecordRows(database, () => {
    if (!selected) throw new Error('Test scope unavailable');
    return selected;
  });
  const inScope = (body: () => void) => {
    selected = {};
    try {body();} finally {selected = undefined;}
  };
  return {database, rows,
    write(body: () => void) {transaction.run(() => inScope(body));},
    read(body: () => void) {transaction.read(() => inScope(body));},
    commits() {return commitCount;},
    stopAfterCommit(value: boolean) {loseCommit = value;},
  };
}

test('exact copy uses the current next key and keeps a signed 64-bit generation', t => {
  const {database, rows, write, read} = fixture(t);
  const namespace = 'physical_test';
  const current = key(namespace, 'b');
  const next = {kind: 'after', key: key(namespace, '')} as const;
  const point = {kind: 'key', key: current} as const;
  const revision = 2n ** 53n + 1n;
  write(() => {
    assert.equal(rows.insert(current, bytes('old')), 0n);
    const setRevision = database.prepare('UPDATE actql_records SET revision=? WHERE namespace=? AND record_key=?');
    setRevision.run(revision, namespace, 'b');
    rows.insert(key('foreign', 'b'), bytes('bad'));
    setRevision.run(revision, 'foreign', 'b');
    const header = rows.observe(next)!;
    assert.deepEqual(header, {key: 'b', revision, bodyBytes: 3n});
    assert.deepEqual(rows.copyExact(next, header), bytes('old'));
    assert.throws(() => rows.copyExact(point, {...header, bodyBytes: 2n}), /LocalSqliteRecordChanged/);
    const foreign = {kind: 'after', key: key('foreign', '')} as const;
    assert.deepEqual(rows.observe(foreign), header);
    assert.throws(() => rows.copyExact(foreign, header), /LocalSqliteRecordChanged/);
    assert.throws(() => rows.copyExact({kind: 'after', key: key(namespace, '0')}, header), /LocalSqliteRecordChanged/);
    assert.equal(rows.insert(key(namespace, 'a'), bytes('next')), 0n);
    assert.throws(() => rows.copyExact(next, header), /LocalSqliteRecordChanged/);
    assert.equal(rows.compareExchange(current, revision, bytes('new')), revision + 1n);
    assert.throws(() => rows.copyExact(point, header), /LocalSqliteRecordChanged/);
  });
  let priorHeader: ReturnType<typeof rows.observe>;
  read(() => {
    priorHeader = rows.observe(point);
    const exact = {key: current, revision: revision + 1n, body: bytes('new')};
    assert.equal(rows.matchExact([exact]), true);
    assert.equal(rows.matchExact([{...exact, body: bytes('bad')}]), false);
  });
  read(() => {
    assert(priorHeader);
    assert.deepEqual(rows.observe(point), priorHeader);
    assert.throws(() => rows.copyExact(point, priorHeader!), /LocalSqliteRecordChanged/);
    assert.deepEqual(rows.copyExact(point, rows.observe(point)!), bytes('new'));
  });
  assert.throws(() => rows.observe(next), /Test scope unavailable/);
  assert.equal(database.close(), undefined);
  assert.equal(database.isOpen, false);
});

test('publication metadata selection is bound to the original connection and row generation', t => {
  const original = fixture(t);
  const foreign = fixture(t);
  const selected = key('publication_contract', 'selected');
  const sibling = key('publication_contract', 'sibling');
  const point = {kind: 'key', key: selected} as const;
  const otherPoint = {kind: 'key', key: sibling} as const;
  const old = bytes('original'), other = bytes('foreign!'), next = bytes('changed!');
  original.write(() => {
    original.rows.insert(selected, old);
    original.rows.insert(sibling, other);
  });
  foreign.write(() => { foreign.rows.insert(selected, other); });

  let earlier: ReturnType<typeof original.rows.observe>;
  original.read(() => {
    const header = original.rows.observe(point)!;
    earlier = header;
    foreign.read(() => {
      const otherHeader = foreign.rows.observe(point)!;
      assert.deepEqual(otherHeader, header, 'different Stores may have equal key, revision and byte length');
      assert.throws(() => original.rows.copyExact(point, otherHeader), /LocalSqliteRecordChanged/);
      assert.throws(() => foreign.rows.copyExact(point, header), /LocalSqliteRecordChanged/);
      assert.deepEqual(foreign.rows.copyExact(point, otherHeader), other);
    });
    assert.throws(() => original.rows.copyExact(point, {...header}), /LocalSqliteRecordChanged/);
    assert.throws(() => original.rows.copyExact(otherPoint, header), /LocalSqliteRecordChanged/);
    assert.deepEqual(original.rows.copyExact(point, header), old);
  });

  original.write(() => { original.rows.compareExchange(selected, 0n, next); });
  original.read(() => {
    assert(earlier);
    assert.throws(() => original.rows.copyExact(point, earlier!), /LocalSqliteRecordChanged/);
    const current = original.rows.observe(point)!;
    assert.equal(current.revision, 1n);
    assert.deepEqual(original.rows.copyExact(point, current), next);
    assert.deepEqual(original.rows.copyExact(otherPoint, original.rows.observe(otherPoint)!), other);
  });
  original.database.close();
  assert.throws(() => original.rows.copyExact(point, earlier!), /Test scope unavailable/);
});

test('an unapplied group member rolls back the whole group and preserves original bytes', t => {
  const physical = fixture(t);
  const original = {key: key('physical_test', 'head'), revision: 0n, body: bytes('before')};
  physical.write(() => {physical.rows.insert(original.key, original.body);});
  const commitsBefore = physical.commits();
  const added = key('physical_test', 'first');
  assert.throws(() => physical.write(() => {
    physical.rows.insert(added, bytes('new'));
    physical.rows.removeExact({...original, body: bytes('forged')});
  }), /LocalSqliteRecordWriteNotApplied/);
  assert.equal(physical.commits(), commitsBefore);
  physical.read(() => {
    assert.equal(physical.rows.observe({kind: 'key', key: added}), undefined);
    assert.equal(physical.rows.matchExact([original]), true);
  });
});

test('one real COMMIT with a lost reply can be observed in a separate read', t => {
  const physical = fixture(t);
  const selected = Array.from({length: 7}, (_, index) =>
    ({key: key('physical_test', 'selected-' + index), revision: 0n, body: bytes('body-' + index)}));
  physical.stopAfterCommit(true);
  assert.throws(() => physical.write(() => {
    for (const {key, body} of selected) physical.rows.insert(key, body);
  }), {code: 'LocalSqliteRecordCommitOutcomeUnknown', operation: 'commit', outcome: 'unknown'});
  physical.stopAfterCommit(false);
  assert.equal(physical.commits(), 1);
  physical.read(() => {
    assert.equal(physical.rows.matchExact(selected), true);
    const changed = {...selected[6], body: bytes('wrong!')};
    assert.equal(physical.rows.matchExact([...selected.slice(0, 6), changed]), false);
  });
  assert.equal(physical.database.prepare('SELECT count(*) AS n FROM actql_records').get()?.n, 7);
  assert.equal(physical.database.close(), undefined);
  assert.equal(physical.database.isOpen, false);
});

test('a stale store total rolls back the reservation and namespace total with the same writer', t => {
  const physical = fixture(t);
  const {rows} = physical;
  const reservation = key('physical_test', 'material');
  const singleton = 1n;
  const empty = {reservations: 0n, records: null, payloadBytes: null};
  const one = {...empty, reservations: 1n};
  const initial = {bytes: 2n ** 53n + 1n, objects: 1n};
  const initialTotal = {...initial, reservations: 1n};
  physical.write(() => {rows.insertStoreUsage(singleton, empty);});
  const oldCommits = physical.commits();
  const reserve = (prior: typeof empty) => {
    rows.insertReservation(reservation, initial);
    rows.insertNamespaceUsage(reservation.namespace, initialTotal);
    rows.replaceStoreUsage(singleton, prior, one);
  };
  assert.throws(() => physical.write(() => reserve(one)), /LocalSqliteRecordWriteNotApplied/);
  assert.equal(physical.commits(), oldCommits);
  physical.read(() => {
    assert.equal(rows.reservation(reservation), undefined);
    assert.equal(rows.namespaceUsage(reservation.namespace), undefined);
    assert.deepEqual(rows.storeUsage(singleton), empty);
  });
  physical.write(() => reserve(empty));
  const grown = {bytes: initial.bytes + 1n, objects: 2n};
  const grownTotal = {...grown, reservations: 1n};
  physical.write(() => {
    rows.replaceReservation(reservation, initial, grown);
    rows.replaceNamespaceUsage(reservation.namespace, initialTotal, grownTotal);
  });
  physical.read(() => {
    assert.deepEqual(rows.reservation(reservation), grown);
    assert.deepEqual(rows.namespaceUsage(reservation.namespace), grownTotal);
    assert.deepEqual(rows.storeUsage(singleton), one);
  });
  physical.write(() => {
    rows.removeReservation(reservation, grown);
    rows.removeNamespaceUsage(reservation.namespace, grownTotal);
    rows.replaceStoreUsage(singleton, one, empty);
  });
  physical.read(() => {
    assert.equal(rows.reservation(reservation), undefined);
    assert.equal(rows.namespaceUsage(reservation.namespace), undefined);
    assert.deepEqual(rows.storeUsage(singleton), empty);
  });
});

test('claim insertion preserves the selected ordinal and refuses a second owner for it', t => {
  const physical = fixture(t);
  const {rows} = physical;
  const original = key('physical_test', 'first');
  const conflict = key('physical_test', 'second');
  const ordinal = 2n ** 53n + 1n;
  physical.write(() => {rows.insertClaim(original, ordinal);});
  assert.throws(() => physical.write(() => {rows.insertClaim(conflict, ordinal);}),
    /UNIQUE constraint failed/u);
  physical.read(() => {
    assert.equal(rows.claimOrdinal(original), ordinal);
    assert.equal(rows.claimOrdinal(conflict), undefined);
    assert.equal(rows.lastClaimOrdinal(original.namespace), ordinal);
    assert.equal(rows.lastClaimOrdinal('different_namespace'), undefined);
  });
});
