import assert from 'node:assert/strict';
import {existsSync, realpathSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';
import {localSqliteCombinedFormat} from '../../store-local/local-sqlite-format.generated.mjs';

export function observeSourceRequestJournal(t: Pick<TestContext, 'mock'>, installationDirectory: string) {
  const root = join(realpathSync(dirname(installationDirectory)), basename(installationDirectory));
  const {stateDirectory: combinedDirectory, journalDatabaseFile} =
    localSqliteCombinedFormat.storeLocation;
  const combined = join(root, combinedDirectory, journalDatabaseFile);
  // Detect either physical open without asking the retired database for facts.
  const retired = join(root, 'requests', 'client-requests.sqlite3');
  let opened = false, retiredObserved = false;
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = Reflect.apply(prepare, this, [sql]);
    const path = this.location();
    if (path === combined) opened = true;
    if (path === retired) retiredObserved = true;
    return statement;
  });
  const counts = () => {
    assert.equal(retiredObserved, false, 'the Host did not select the retired request Journal');
    assert(opened, `Expected the Source request journal opened by the Host at ${combined}, found none`);
    const journal = new DatabaseSync(combined, {readOnly: true});
    try {
      // Read one snapshot, and bypass the Host observer for audit statements.
      journal.exec('BEGIN');
      const read = prepare.bind(journal);
      assert.equal(read('PRAGMA application_id').get()?.application_id, localSqliteCombinedFormat.applicationId);
      return combinedCounts(read);
    } finally {
      journal.close();
    }
  };
  const unopenedCounts = () => {
    assert.equal(opened || retiredObserved, false, 'read-only checks leave the request Journal unopened');
    assert.equal(existsSync(combined) || existsSync(retired), false, 'read-only checks leave the request Journal uncreated');
    return {runs: 0, dispatchReservations: 0, physicalReservations: 0,
      submissions: 0, issuedSubmissions: 0};
  };
  return {counts, unopenedCounts, countsForReadOnly: () => opened ? counts() : unopenedCounts()};
}

function combinedCounts(prepare: DatabaseSync['prepare']) {
  const runs = prepare(`SELECT COUNT(*) AS runs,
    COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.dispatch_reserved')), 0) AS dispatchReservations,
    COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.physical_start_claimed')), 0) AS physicalReservations
    FROM actql_records WHERE namespace = 'client_runs'`).get();
  return {runs: Number(runs!.runs), dispatchReservations: Number(runs!.dispatchReservations),
    physicalReservations: Number(runs!.physicalReservations), submissions: prepare(`SELECT COUNT(*) AS count FROM actql_records
    WHERE namespace = 'client_submitted_intents'`).get()!.count,
    issuedSubmissions: Number(prepare(`SELECT CAST(body AS TEXT) AS issued FROM actql_records
      WHERE namespace = 'client_submitted_intent_custody' AND record_key = 'issued'`).get()!.issued)};
}
