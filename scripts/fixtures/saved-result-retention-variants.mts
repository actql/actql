import assert from 'node:assert/strict';
import type {DatabaseSync} from 'node:sqlite';

export async function checkStoredResultRetentionVariants(
  database: DatabaseSync,
  checkRefusal: (field: string) => Promise<void>,
) {
  const rows = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'publication_contract' " +
    "AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-result-retention-policy/0.1'").all();
  assert.equal(rows.length, 1, 'The two Results share one original retention contract');
  const {record_key: key, body} = rows[0]!;
  assert.ok(typeof key === 'string' && body instanceof Uint8Array);
  const original = JSON.parse(Buffer.from(body).toString('utf8')) as {available_until: string};
  const deadline = new Date(Date.parse(original.available_until) - 1).toISOString();
  const update = database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'publication_contract' AND record_key = ?");
  for (const [field, replacement] of [
    ['effective_data_policy_cid', 'sha256:' + 'b'.repeat(64)],
    ['version', 'invalid-version'],
    ['available_until', deadline],
  ]) {
    assert.equal(update.run(Buffer.from(JSON.stringify({...original, [field]: replacement})), key).changes, 1);
    try { await checkRefusal(field); }
    finally { assert.equal(update.run(body, key).changes, 1); }
  }
}
