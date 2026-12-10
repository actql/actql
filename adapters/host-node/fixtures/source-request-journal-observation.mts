import assert from 'node:assert/strict';
import {realpathSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';
import {localSqliteCombinedFormat} from '../../store-local/local-sqlite-format.generated.mjs';

export function observeSourceRequestJournal(t: TestContext, fixtureRoot: string) {
  const root = join(realpathSync(fixtureRoot), 'state');
  const {stateDirectory: combinedDirectory, journalDatabaseFile} =
    localSqliteCombinedFormat.storeLocation;
  const combined = join(root, combinedDirectory, journalDatabaseFile);
  const separate = join(root, 'requests', 'client-requests.sqlite3');
  const opens = new Set<string>();
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = Reflect.apply(prepare, this, [sql]);
    const path = this.location();
    if (path === combined || path === separate) opens.add(path);
    return statement;
  });
  return () => {
    const journals = [combined, separate].filter(path => opens.has(path));
    assert.equal(journals.length, 1,
      `Expected one Source request journal opened by the Host at ${root}, found ${journals.join(', ') || 'none'}`);
    const [path] = journals;
    const journal = new DatabaseSync(path, {readOnly: true});
    try {
      // Read one snapshot, and bypass the Host observer for audit statements.
      journal.exec('BEGIN');
      const read = prepare.bind(journal);
      return path === combined ? combinedCounts(read) : separateCounts(read);
    } finally {
      journal.close();
    }
  };
}

function combinedCounts(prepare: DatabaseSync['prepare']) {
  const applicationId = prepare('PRAGMA application_id').get()?.application_id;
  assert.equal(applicationId, localSqliteCombinedFormat.applicationId);
  const runs = prepare(`SELECT COUNT(*) AS runs,
    COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.dispatch_reserved')), 0) AS dispatchReservations,
    COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.physical_start_claimed')), 0) AS physicalReservations
    FROM actql_records WHERE namespace = 'client_runs'`).get();
  return {...runs, submissions: prepare(`SELECT COUNT(*) AS count FROM actql_records
    WHERE namespace = 'client_submitted_intents'`).get()!.count,
    issuedSubmissions: Number(prepare(`SELECT CAST(body AS TEXT) AS issued FROM actql_records
      WHERE namespace = 'client_submitted_intent_custody' AND record_key = 'issued'`).get()!.issued)};
}

function separateCounts(prepare: DatabaseSync['prepare']) {
  const runs = prepare(`SELECT COUNT(*) AS runs,
    COALESCE(SUM(dispatch_reserved), 0) AS dispatchReservations,
    COALESCE(SUM(physical_start_reserved), 0) AS physicalReservations
    FROM client_requests`).get();
  return {...runs, submissions: prepare('SELECT COUNT(*) AS count FROM client_submitted_intents').get()!.count,
    issuedSubmissions: prepare('SELECT issued_count FROM client_submitted_intent_custody').get()!.issued_count};
}
