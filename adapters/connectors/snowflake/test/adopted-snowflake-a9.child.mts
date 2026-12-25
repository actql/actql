import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import type {SubmissionReference} from '@actql/sdk';

const [directory, consumer, record, sql, outcome] = process.argv.slice(2);
assert(directory && consumer && record && sql);
assert(outcome === 'unknown' || outcome === 'success' || outcome === 'refused');
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
const signal = AbortSignal.timeout(30_000);
try {
  const submissionRef: SubmissionReference = JSON.parse(await readFile(record, 'utf8'));
  const lookup = await client.lookupSubmission(submissionRef, {signal});
  assert.equal(lookup.kind, 'ready');
  const run = await client.startSource(sql, {format: 'sql', submissionRef, signal});
  assert.deepEqual(run.ref, lookup.admission.ref);
  const state = await run.status({signal});
  assert.equal(state.status, outcome === 'unknown' ? 'running' : outcome === 'refused' ? 'failed' : 'succeeded');
  assert.equal(state.control?.physical_stop, outcome === 'unknown' ? 'unknown' : 'confirmed');
  assert.equal(state.result_available, outcome === 'success');
  if (outcome === 'unknown') {
    const reconciled = await run.reconcile({signal});
    assert.equal(reconciled.status, 'needs_reconciliation');
    assert.equal(reconciled.run_id, state.run_id);
    assert.equal(reconciled.control?.physical_stop, 'unknown');
    assert.equal(reconciled.result_available, false);
  }
  if (outcome === 'refused') assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_HTTP_REJECTED');
  let rows;
  if (outcome === 'success') rows = await run.result('records').all({signal});
  else await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
  console.log(JSON.stringify({pid: process.pid, ref: run.ref, rows}));
} finally {
  await client.close();
}
