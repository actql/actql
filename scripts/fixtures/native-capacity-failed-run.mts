import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';

type CapacityReply = {
  code: number | null; signal: NodeJS.Signals | null; stdout: string; pid?: number;
};

export function nativeCapacityRunRecords(databasePath: string) {
  const database = new DatabaseSync(databasePath, {readOnly: true});
  try {
    return database.prepare(`
      SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records
      WHERE namespace IN ('client_submitted_intents', 'client_runs', 'client_run_execution_decisions',
        'public_index', 'committed_result', 'publication_payload')
      ORDER BY namespace, record_key
    `).all();
  } finally { database.close(); }
}

export async function assertNativeCapacityFailedRun(refused: CapacityReply, terminalCode: string,
  readRecords: () => ReturnType<typeof nativeCapacityRunRecords>, before: ReturnType<typeof nativeCapacityRunRecords>,
  status: (runId: string) => Promise<CapacityReply>, resultName = 'answer') {
  assert.equal(refused.code, 1);
  assert.equal(refused.signal, null);
  const failed = JSON.parse(refused.stdout) as {
    version: string; status: string; run_id: string; result_availability: Record<string, unknown>;
    control: {physical_stop: string};
    result_available: boolean;
    terminal_error: {code: string; message: string};
  };
  assert.equal(failed.version, 'actql-run-state/0.1');
  assert.equal(failed.status, 'failed');
  assert.equal(failed.control.physical_stop, 'confirmed');
  assert.equal(failed.result_available, false);
  assert.deepEqual(Object.keys(failed.result_availability), [resultName]);
  const availability = failed.result_availability[resultName] as {state: string; reason: string};
  assert.equal(availability.state, 'unavailable');
  assert.equal(availability.reason, 'not_published');
  assert.equal(failed.terminal_error.code, terminalCode);
  assert.match(failed.run_id, /^sha256:[a-f0-9]{64}$/u);
  const after = readRecords();
  const countRuns = (records: typeof after) => records.filter(row => row.namespace === 'client_runs').length;
  assert.equal(countRuns(after), countRuns(before) + 1);
  const submitted = (records: typeof after) => records.filter(row => row.namespace === 'client_submitted_intents');
  const previousSubmissions = new Set(submitted(before).map(row => row.record_key));
  assert.deepEqual(submitted(after).filter(row => !previousSubmissions.has(row.record_key))
    .map(row => row.record_key), [failed.run_id]);
  const publication = (records: typeof after) => records.filter(row => row.namespace === 'public_index' ||
    row.namespace === 'committed_result' || row.namespace === 'publication_payload');
  assert.deepEqual(publication(after), publication(before));
  const cold = await status(failed.run_id);
  assert.equal(cold.code, 0);
  assert.equal(cold.signal, null);
  assert(refused.pid && cold.pid);
  assert.notEqual(cold.pid, refused.pid);
  assert.deepEqual(JSON.parse(cold.stdout), failed);
  assert.deepEqual(readRecords(), after, 'Cold status must neither start new work nor publish a Result');
  return failed;
}
