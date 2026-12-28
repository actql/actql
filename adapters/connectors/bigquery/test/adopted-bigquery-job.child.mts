import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';
import type {SubmissionReference} from '@actql/sdk';
import format from '../../../../scripts/local-sqlite-format.json' with {type: 'json'};
import {jobColumns} from './bigquery-provider-data.fixture.mjs';

const [directory, consumer, submissionPath, action, suppliedSql] = process.argv.slice(2);
assert(directory && consumer && submissionPath);
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const sql = suppliedSql ?? 'SELECT ACCOUNT_ID, ACTIVE_USERS, TREND FROM bigquery.usage_30d WHERE TRUE |> RESULT records';
const signal = AbortSignal.timeout(30_000);
const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory}});
try {
  if (action === 'entered' || action === 'accepted') {
    const ref = client.newSubmission({nonce: 'bigquery-original-' + action});
    await writeFile(submissionPath, JSON.stringify(ref), {flag: 'wx', mode: 0o600});
    // The SQL only selects the crash boundary. All later evidence comes
    // from the public Submission, Run and Result APIs or the TLS peer.
    const {stateDirectory, journalDatabaseFile} = format.storeLocation;
    const journal = join(directory, stateDirectory, journalDatabaseFile);
    const execute = DatabaseSync.prototype.exec;
    DatabaseSync.prototype.exec = function (statement) {
      const returned = execute.call(this, statement);
      if (statement === 'COMMIT' && this.location('main') === journal &&
          this.prepare(`SELECT 1 FROM actql_records
            WHERE namespace = 'client_http_async_query_originals'
              AND json_extract(CAST(body AS TEXT), '$.state') = ?`).get(action) !== undefined) {
        process.exit(77);
      }
      return returned;
    };
    const run = await client.startSource(sql, {format: 'sql', submissionRef: ref, signal});
    assert.fail(JSON.stringify(await run.wait({until: 'terminal', signal})));
  }
  assert(action === 'replay' || action === 'refusal' || action === 'completed-refusal' || action === 'success' || action === 'describe');
  const ref: SubmissionReference = JSON.parse(await readFile(submissionPath, 'utf8'));
  const lookup = await client.lookupSubmission(ref, {signal});
  assert.equal(lookup.kind, 'ready');
  const run = await client.startSource(sql, {format: 'sql', submissionRef: ref, signal});
  assert.deepEqual(run.ref, lookup.admission.ref);
  const status = await run.status({signal});
  if (action === 'replay') {
    assert.equal(status.status, 'needs_reconciliation');
    assert.equal(status.control?.physical_stop, 'unknown');
    assert.equal(status.result_available, false);
    const reconciled = await run.reconcile({signal});
    assert.equal(reconciled.status, 'needs_reconciliation');
    assert.equal(reconciled.control?.physical_stop, 'unknown');
    assert.equal(reconciled.run_id, status.run_id);
    assert.equal(reconciled.result_available, false);
    await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
  } else if (action === 'refusal' || action === 'completed-refusal') {
    assert.equal(status.status, 'failed');
    assert.equal(status.result_available, false);
    if (action === 'refusal') assert.equal(status.terminal_error?.code, 'ACTQL_E_SOURCE_HTTP_REJECTED');
    assert.equal(status.control?.physical_stop, 'confirmed');
    await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
  } else {
    assert.equal(status.status, 'succeeded');
    const result = run.result('records');
    if (action === 'describe') {
      const described = await result.describe({signal});
      assert.deepEqual(described.columns, jobColumns);
    } else {
      const rows = await result.all({signal});
      console.log(JSON.stringify({rows}, (_, value) => typeof value === 'bigint' ? value.toString() : value));
    }
  }
  console.log(JSON.stringify({pid: process.pid, ref: run.ref, status}));
} finally {
  await client.close();
}
