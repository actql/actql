import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {RunReference, RunState, SubmissionReference} from '../../../packages/sdk/index.mjs';
import {localSqliteCombinedFormat} from '../../store-local/local-sqlite-format.generated.mjs';

type CommittedExecution = {
  submissionRef: SubmissionReference;
  ref: RunReference;
  status: RunState;
  attempts: unknown;
  result: unknown;
  rows: unknown;
};

function committedRecords(directory: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return database.prepare(`
      SELECT namespace, record_key, revision, hex(body) AS body
      FROM actql_records
      WHERE namespace IN ('client_run_execution_decisions', 'client_runs', 'public_index')
        OR (namespace = 'publication_contract' AND json_extract(CAST(body AS TEXT), '$.version')
          IN ('actql-run-receipt/0.1', 'actql-result-artifact/0.1'))
      ORDER BY namespace, record_key
    `).all();
  } finally {database.close();}
}

const reopen = `
  import assert from 'node:assert/strict';
  import {readFileSync} from 'node:fs';
  import {StatementSync} from 'node:sqlite';
  const {module, directory, source, submissionRef, ref} = JSON.parse(readFileSync(0, 'utf8'));
  const {connect} = await import(module);
  let starts = 0;
  const writes = [];
  const execute = StatementSync.prototype.run;
  StatementSync.prototype.run = function (...args) {
    const [namespace, , body] = args[0] !== null && typeof args[0] === 'object' ? Object.values(args[0]) : args;
    if (['client_run_execution_decisions', 'client_runs', 'public_index'].includes(namespace) ||
        (namespace === 'publication_contract' && body instanceof Uint8Array &&
          ['actql-run-receipt/0.1', 'actql-result-artifact/0.1'].includes(JSON.parse(Buffer.from(body)).version))) {
      writes.push(namespace);
    }
    return Reflect.apply(execute, this, args);
  };
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory,
    authorization: {observe(operation) {if (operation === 'physical_start_reserved') starts++;}},
  }});
  let observation;
  try {
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.deepEqual(lookup.admission.ref, ref);
    const run = await client.startSource(source, {format: 'sql', submissionRef});
    const result = run.result('main');
    observation = {ref: run.ref, status: await run.status(), attempts: (await run.explain()).execution_attempts,
      result: await result.describe(), rows: await result.all()};
  } finally {await client.close();}
  process.stdout.write(JSON.stringify({...observation, pid: process.pid, starts, writes}));
`;

function committedStatus({updated_at: _readTime, result_availability, ...status}: RunState) {
  return {...status, result_availability: result_availability && Object.fromEntries(
    Object.entries(result_availability).map(([name, {observed_at: _readTime, ...availability}]) => [name, availability]),
  )};
}

export function assertCommittedExecutionReopens(directory: string, source: string, original: CommittedExecution) {
  const before = committedRecords(directory);
  for (const namespace of ['client_run_execution_decisions', 'client_runs', 'public_index']) {
    assert.equal(before.filter(row => row.namespace === namespace).length, 1, namespace);
  }
  const module = new URL('../../../packages/node/index.mjs', import.meta.url).href;
  const {submissionRef, status, ...expected} = original;
  const cold = spawnSync(process.execPath, ['--input-type=module', '--eval', reopen], {
    input: JSON.stringify({module, directory, source, submissionRef, ref: original.ref}),
    encoding: 'utf8', timeout: 45000, maxBuffer: 128 * 1024,
  });
  assert.ifError(cold.error);
  assert.equal(cold.status, 0, cold.stderr);
  const {pid, starts, writes, status: coldStatus, ...observed} = JSON.parse(cold.stdout);
  assert.equal(pid, cold.pid);
  assert.notEqual(pid, process.pid);
  assert.equal(starts, 0);
  assert.deepEqual(writes, []);
  assert.deepEqual(committedStatus(coldStatus), committedStatus(status));
  assert.deepEqual(observed, expected);
  assert.deepEqual(committedRecords(directory), before);
}
