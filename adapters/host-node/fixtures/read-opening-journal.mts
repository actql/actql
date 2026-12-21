import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';

export function savedReadAdmissions(journalPath: string, missingGrantAttempt?: string) {
  const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
  try {
    const rows = database.prepare(`SELECT CAST(attempt.body AS TEXT) AS attempt, CAST(grant_row.body AS TEXT) AS grant,
        CAST(usage_row.body AS TEXT) AS usage
      FROM actql_records AS member JOIN actql_records AS attempt
        ON attempt.namespace = 'publication_contract' AND attempt.record_key = CAST(member.body AS TEXT)
      LEFT JOIN actql_records AS grant_row ON grant_row.namespace = 'publication_contract'
        AND grant_row.record_key = json_extract(CAST(attempt.body AS TEXT), '$.result_read_grant_cid')
      JOIN actql_records AS usage_row ON usage_row.namespace = 'result_read_grant_usage'
        AND usage_row.record_key = json_extract(CAST(attempt.body AS TEXT), '$.result_read_grant_cid')
      WHERE member.namespace = 'delivery_attempt' ORDER BY member.record_key`).all();
    const count = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'delivery_attempt'").get()?.n;
    assert.equal(rows.length, count);
    const definitions = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get()?.n;
    const saved = rows.map(row => ({attempt: JSON.parse(String(row.attempt)),
      grant: row.grant === null ? null : JSON.parse(String(row.grant)), usage: JSON.parse(String(row.usage))}));
    assert.deepEqual(saved.filter(row => row.grant === null).map(row => row.attempt.attempt_id),
      missingGrantAttempt === undefined ? [] : [missingGrantAttempt]);
    return {rows: saved, definitions};
  } finally {database.close();}
}

export function readDeliveryRecords(database: DatabaseSync) {
  const rows = database.prepare(`SELECT namespace, record_key, revision, hex(body) AS body
    FROM actql_records
    WHERE namespace IN ('client_local_read_evidence', 'publication_contract',
      'delivery_attempt', 'result_read_grant_usage', 'delivery_record_head')
    ORDER BY namespace, record_key`).all();
  return new Map(rows.map(row => [JSON.stringify([row.namespace, row.record_key]), row]));
}

export function savedDeliveryRecords(journalPath: string) {
  const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
  try {
    return readDeliveryRecords(database);
  } finally {database.close();}
}
