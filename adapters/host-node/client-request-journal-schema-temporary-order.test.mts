import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {boundedJournalWalFrames, createJournalObservationConnection, createJournalPrimaryConnection}
  from './client-request-journal-sql.mjs';

const options = {maxDatabaseBytes: 1024 * 1024, maxWalFrames: 200000,
  primarySqlLimits: {maxPreparedStatements: 1000,
    maxSqlBytes: 65536, maxTotalSqlBytes: 1024 * 1024},
  primaryExecutionLimits: {maxParameters: 64,
    maxParameterBytes: 65536, maxResultRows: 1000}};

for (const phase of ['primary', 'observation']) {
test(`selected ${phase} temporary storage precedes the schema-loading Pager pragma`, async () => {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'journal-schema-temporary-order-', label: 'same original schema temporary order',
  });
  const path = join(scratch.path, 'client.sqlite3');
  const current = () => undefined;
  const primary = createJournalPrimaryConnection(path, current);
  const file = primary.selectFreshFile();
  const {maxDatabaseBytes, maxWalFrames, primarySqlLimits, primaryExecutionLimits} = options;
  const wal = boundedJournalWalFrames(maxWalFrames, 0, maxDatabaseBytes)!;
  const openCombined = () => primary.openStore({file, maxDatabaseBytes, limits: primarySqlLimits,
    executionLimits: primaryExecutionLimits, walFrames: wal,
    selection: {kind: 'fresh', role: 'combined', profile: {maxReservations: 4n},
      seed(rows) { rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null}); }}});
  if (phase === 'observation') openCombined();
  const observation = createJournalObservationConnection(path, current, current, primarySqlLimits,
    primaryExecutionLimits, wal, maxDatabaseBytes, () => ({prepareRequest: () => current, runId: current}));
  const prepare = DatabaseSync.prototype.prepare, open = DatabaseSync.prototype.open;
  const originals: DatabaseSync[] = [];
  let geometry = 0;
  DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
    originals.push(this);
    return Reflect.apply(open, this, args);
  };
  DatabaseSync.prototype.prepare = function (this: DatabaseSync, sql: string) {
    if (/^PRAGMA max_page_count = /u.test(sql)) {
      geometry++;
      // Explicit native observation at the actual preparation boundary.
      // It is not a product query, new capacity, or an operational issuer.
      assert.equal(Reflect.apply(prepare, this, ['PRAGMA temp_store']).get()!.temp_store, 2,
        'max_page_count has PragFlg_NeedSchema; MEMORY must already be effective');
    }
    return Reflect.apply(prepare, this, [sql]);
  };
  try {
    if (phase === 'primary') openCombined();
    else observation.observationStorage();
    assert.equal(geometry, 1);
  } finally {
    DatabaseSync.prototype.open = open;
    DatabaseSync.prototype.prepare = prepare;
    observation.closeObservationStorage();
    primary.close();
    assert(originals.every(database => database.isOpen === false));
  }
  assert.equal(primary.physicalOriginal, undefined);
  assert.equal(observation.observationDatabaseClosed, true);
  scratch.passed();
});
}
