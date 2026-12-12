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
  const separate = join(root, 'requests', 'client-requests.sqlite3');
  const opens = new Set<string>();
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = Reflect.apply(prepare, this, [sql]);
    const path = this.location();
    if (path === combined || path === separate) opens.add(path);
    return statement;
  });
  const readSnapshot = <T,>(readFacts: (prepare: DatabaseSync['prepare'], combinedJournal: boolean) => T): T => {
    const journals = [combined, separate].filter(path => opens.has(path));
    assert.equal(journals.length, 1,
      `Expected one Source request journal opened by the Host at ${root}, found ${journals.join(', ') || 'none'}`);
    const [path] = journals;
    const journal = new DatabaseSync(path, {readOnly: true});
    try {
      // Read one snapshot, and bypass the Host observer for audit statements.
      journal.exec('BEGIN');
      const read = prepare.bind(journal);
      const combinedJournal = path === combined;
      if (combinedJournal) {
        const applicationId = read('PRAGMA application_id').get()?.application_id;
        assert.equal(applicationId, localSqliteCombinedFormat.applicationId);
      }
      return readFacts(read, combinedJournal);
    } finally {
      journal.close();
    }
  };
  const counts = () => readSnapshot((prepare, combinedJournal) =>
    combinedJournal ? combinedCounts(prepare) : separateCounts(prepare));
  const unopenedCounts = () => {
    assert.deepEqual([...opens], [], 'read-only checks leave the request Journal unopened');
    assert.equal(existsSync(combined) || existsSync(separate), false,
      'read-only checks leave the request Journal uncreated');
    return {runs: 0, dispatchReservations: 0, physicalReservations: 0,
      submissions: 0, issuedSubmissions: 0};
  };
  return {
    counts,
    unopenedCounts,
    countsForReadOnly: () => opens.size === 0 ? unopenedCounts() : counts(),
    keyedAdmissions: () => readSnapshot((prepare, combinedJournal) => {
      // The installed keyed Source route writes its raw inventory at admission.
      // Require that original even when a future Host selects another journal.
      assert.equal(combinedJournal, false, 'Combined Journal keyed Source inventory reader is unavailable');
      return prepare(`SELECT run_definition_cid, authority_scope_cid, run_admission_evidence_json
        FROM client_requests`).all().map(row => ({
        runDefinitionCid: row.run_definition_cid,
        authorityScopeCid: row.authority_scope_cid,
        admissionEvidence: row.run_admission_evidence_json,
      }));
    }),
  };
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

function separateCounts(prepare: DatabaseSync['prepare']) {
  const runs = prepare(`SELECT COUNT(*) AS runs,
    COALESCE(SUM(dispatch_reserved), 0) AS dispatchReservations,
    COALESCE(SUM(physical_start_reserved), 0) AS physicalReservations
    FROM client_requests`).get();
  return {runs: Number(runs!.runs), dispatchReservations: Number(runs!.dispatchReservations),
    physicalReservations: Number(runs!.physicalReservations), submissions: prepare('SELECT COUNT(*) AS count FROM client_submitted_intents').get()!.count,
    issuedSubmissions: prepare('SELECT issued_count FROM client_submitted_intent_custody').get()!.issued_count};
}
