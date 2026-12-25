import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {open} from '../../../../packages/node/index.mjs';
import {createHostObservationConnection} from '../../../host-common/observation.mjs';
import {workflowWorkObservation} from '../../../host-node/fixtures/work-observation.fixture.mjs';
import type {Execution, RunReference, SubmissionReference} from '../../../../packages/sdk/index.mjs';

type State = Awaited<ReturnType<Execution['status']>>;
type Original = {
  pid: number;
  submissionRef: SubmissionReference;
  ref: RunReference;
  runId: State['run_id'];
  revision: State['revision'];
  terminalError: State['terminal_error'];
};

const original: Original = JSON.parse(await readFile(process.argv[2], 'utf8'));
assert.notEqual(process.pid, original.pid);

const work = workflowWorkObservation({createObservation: createHostObservationConnection});
const stateDir = resolve('.actql');
const client = await open({stateDir, profile: 'mock',
  installation: {observation: work.connection}});
try {
  const found = await client.lookupSubmission(original.submissionRef);
  assert.equal(found.kind, 'ready');
  assert.deepEqual(found.submissionRef, original.submissionRef);
  assert.deepEqual(found.admission.ref, original.ref);
  const run = await client.attach(original.ref);
  assert.deepEqual(run.ref, original.ref);
  const state = await run.status();
  assert.equal(state.run_id, original.runId);
  assert.equal(state.revision, original.revision);
  assert.equal(state.status, 'failed');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.deepEqual(state.terminal_error, original.terminalError);
  assert.equal(state.result_available, false);
  assert.equal(state.result_availability?.main?.reason, 'not_published');
  await assert.rejects(run.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
} finally {
  await client.close();
}
const observed = work.snapshot();
assert.equal(observed.complete, true);
assert.equal(observed.modelCallStarts, 0);
assert.equal(observed.sourceAcquisitionStarts, 0);
