import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import type {RunState, SubmissionReference} from '@actql/sdk';

function assertUnresolved(state: RunState) {
  assert.equal(state.status, 'needs_reconciliation');
  assert.deepEqual(state.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
  assert.equal(state.control?.physical_stop, 'unknown');
  assert.equal(state.result_available, false);
}

const [directory, consumer, record, sql, outcome] = process.argv.slice(2);
assert(directory && consumer && record && sql);
assert(outcome === 'unknown' || outcome === 'success' || outcome === 'refused' || outcome === 'completed-refusal');
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
const signal = AbortSignal.timeout(30_000);
try {
  const submissionRef: SubmissionReference = JSON.parse(await readFile(record, 'utf8'));
  const lookup = await client.lookupSubmission(submissionRef, {signal});
  assert.equal(lookup.kind, 'ready');
  // Observe the accepted statement before a replay or reconciliation can change its state.
  let first: RunState | undefined;
  if (outcome === 'unknown') {
    const original = await client.attach(lookup.admission.ref, {signal});
    assert.deepEqual(original.ref, lookup.admission.ref);
    first = await original.status({signal});
    assertUnresolved(first);
    await assert.rejects(original.result('records').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
  }
  const run = await client.startSource(sql, {format: 'sql', submissionRef, signal});
  assert.deepEqual(run.ref, lookup.admission.ref);
  const state = await run.status({signal});
  if (outcome === 'unknown') {
    assert(first);
    assertUnresolved(state);
    assert.equal(state.run_id, first.run_id);
    const reconciled = await run.reconcile({signal});
    assertUnresolved(reconciled);
    assert.equal(reconciled.run_id, first.run_id);
  } else {
    assert.equal(state.status, outcome === 'success' ? 'succeeded' : 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, outcome === 'success');
  }
  if (outcome === 'refused') assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_HTTP_REJECTED');
  let rows;
  if (outcome === 'success') rows = await run.result('records').all({signal});
  else await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
  console.log(JSON.stringify({pid: process.pid, ref: run.ref, runId: state.run_id, revision: state.revision,
    terminalCode: state.terminal_error?.code, rows,
    firstStatus: first?.status, physicalStop: first?.control?.physical_stop, resultAvailable: first?.result_available}));
} finally {
  await client.close();
}
