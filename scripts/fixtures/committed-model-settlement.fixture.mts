import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';

export function stopAfterCommittedModelSettlement({
  execute = DatabaseSync.prototype.exec,
  accepts = () => true,
  stop,
}: Readonly<{
  execute?: DatabaseSync['exec'];
  accepts?(): boolean;
  stop(boundary: string, detail: {attemptCid: string}, runId: string): void;
}>) {
  const seenAttempts = new Set<unknown>();
  DatabaseSync.prototype.exec = function(sql) {
    const settlements = sql === 'COMMIT' &&
      this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined
      ? this.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_model_call_settlements'").all()
      : [];
    const settlement = settlements.find(row => !seenAttempts.has(row.record_key));
    const outcome = execute.call(this, sql);
    for (const row of settlements) seenAttempts.add(row.record_key);
    if (settlement && accepts()) {
      const evidence = JSON.parse(Buffer.from(settlement.body as Uint8Array).toString('utf8'));
      const storedRun = this.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?")
        .get(evidence.request_scope_cid);
      assert.ok(storedRun);
      const definition = JSON.parse(JSON.parse(Buffer.from(storedRun.body as Uint8Array).toString('utf8')).run_definition);
      assert.equal(definition.run_definition_cid, evidence.run_definition_cid);
      assert.equal(typeof definition.run_id, 'string');
      const attemptCid = settlement.record_key;
      assert.ok(typeof attemptCid === 'string');
      stop('infer_model_settlement_committed', {attemptCid}, definition.run_id);
    }
    return outcome;
  };
}
