import assert from 'node:assert/strict';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../../adapters/store-local/local-sqlite-format.generated.mjs';

export const committedEffectApprovalExit = 77;

// Install in the disposable Host child before sending the signed answer.
// The fixed Journal has committed the chosen Run's answer, but its resume
// intent has not been claimed when this SQLite call returns to the Host.
export function stopAfterCommittedEffectApproval(directory: string, runDefinitionCid: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function (sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    const row = this.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(runDefinitionCid);
    if (typeof row?.wire !== 'string') return result;
    const {checkpoint} = JSON.parse(row.wire);
    if (typeof checkpoint !== 'string') return result;
    const saved = JSON.parse(checkpoint);
    if (saved.resolution_cid == null) return result;
    assert.match(saved.resolution_cid, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(typeof saved.verified_wire, 'string');
    assert.deepEqual(JSON.parse(saved.resume_intent), {
      claimant: '', generation: '0', lease_expires_ms: '0', state: 'pending',
    });
    process.exit(committedEffectApprovalExit);
  };
}
