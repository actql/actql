import assert from 'node:assert/strict';
import {readFile, stat} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';
import type {RunReference, RunState} from '@actql/sdk';
import {workflowWorkObservation} from './work-observation.fixture.mjs';

const template = process.argv[2];
assert(template === 'churn-risk-mock' || template === 'deal-review-mock');
const query = await readFile(`${template.slice(0, -'-mock'.length)}.aql`, 'utf8');
const directory = '.embedded-repro';
const data = 'mock/data.json';
const fileBefore = await fileFact();
const work = workflowWorkObservation();
const client = await connect({mode: 'local', profile: 'mock',
  installation: {directory, observation: work.connection}});
const runIds = new Set<string>();
const definitions = new Set<string>();
let original: {requestId: string; ref: RunReference; stopped: RunState} | undefined;
try {
  for (let index = 0; index < 6; index++) {
    const requestId = `cancel-reuse-${index}`;
    const signal = AbortSignal.timeout(30_000);
    const run = await client.startSource(query, {format: 'aql', stopBefore: 'commit', requestId, signal});
    const waiting = await run.wait({signal});
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    assert.equal(waiting.checkpoint?.kind, 'effect_set');
    assert.equal(waiting.control?.physical_stop, 'confirmed');
    assert.equal(waiting.control?.cancellation_requested, false);
    assert(!runIds.has(waiting.run_id));
    assert(!definitions.has(run.ref.runDefinitionCid));
    runIds.add(waiting.run_id);
    definitions.add(run.ref.runDefinitionCid);
    await checkLookup(requestId, run.ref);

    const cancelled = await run.cancel({signal});
    assert.equal(cancelled.kind, 'accepted');
    const stopped = await run.status({signal});
    assert.equal(stopped.run_id, waiting.run_id);
    assert.equal(stopped.status, 'cancelled');
    assert.equal(stopped.control?.cancellation_requested, true);
    assert.equal(stopped.control?.physical_stop, 'confirmed');
    assert.equal(stopped.result_available, false);
    await checkLookup(requestId, run.ref);
    await assert.rejects(run.result('updates').all(), {code: 'ResultUnavailable'});
    assert.deepEqual(await fileFact(), fileBefore);

    original ??= {requestId, ref: run.ref, stopped};
    await checkLookup(original.requestId, original.ref);
    const attached = await client.attach(original.ref);
    assert.deepEqual(attached.ref, original.ref);
    assert.deepEqual(await attached.status({signal}), original.stopped);
    console.log(JSON.stringify({template, requestId, ref: run.ref, runId: stopped.run_id,
      checkpoint: waiting.checkpoint, revision: stopped.revision, status: stopped.status,
      physicalStop: stopped.control.physical_stop}));
  }
} finally {
  await client.close();
}

const observed = work.snapshot();
assert(observed.complete, JSON.stringify(observed));
assert.equal(observed.effectReplacementReturns, 0);
const journal = new DatabaseSync(`${directory}/state/client.sqlite3`, {readOnly: true});
try {
  const {records} = journal.prepare('SELECT count(*) AS records FROM actql_records WHERE namespace = ?')
    .get('client_effect_ledger_entries')!;
  assert.equal(records, 0);
} finally {
  journal.close();
}
console.log(JSON.stringify({fixture: 'packed-mock-cancel-reuse', template, pid: process.pid,
  independentRequests: runIds.size, effectReplacementReturns: observed.effectReplacementReturns,
  effectLedgerRecords: 0, closed: true}));

async function checkLookup(requestId: string, ref: RunReference) {
  const lookup = await client.lookupRequest(requestId);
  assert(lookup.kind === 'found', JSON.stringify(lookup));
  assert.equal(lookup.requestId, requestId);
  assert.deepEqual(lookup.ref, ref);
}

async function fileFact() {
  const {ino, mtimeNs} = await stat(data, {bigint: true});
  return {body: await readFile(data), ino, mtimeNs};
}
