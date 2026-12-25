import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

for (const entrance of ['local', 'https']) {
  test(`${entrance}: missing Run record refuses observation and Result access without another start or read`, async () => {
    const scratch = await createInstalledReadScratch('actql-missing-run-record-', `${entrance} missing combined Run`);
    const original = await observeInstalledRead(scratch.path, {entrance, missingRunRecord: true}, 'missing-run.json');
    assert.equal(original.state.status, 'succeeded', entrance);
    assert.equal(original.state.result_available, true, entrance);
    assert.deepEqual(original.readable, [{id: 1}, {id: 2}], entrance);
    assert.equal(original.found.kind, 'found', entrance);
    assert.deepEqual(original.found.ref, original.ref, entrance);
    assert.equal(original.submitted.kind, 'ready', entrance);
    assert.deepEqual(original.submitted.admission.ref, original.ref, entrance);
    assert.deepEqual(original.lookup, {kind: 'unknown', reason: 'request_store_unavailable'}, entrance);
    assert.equal(original.lookupAdvice.observation, 'lookup_unavailable', '[check-mutation:request-record-loss-kind]');
    assert.deepEqual(original.lookupAdvice, {
      observation: 'lookup_unavailable',
      summary: 'The Host could not supply a request lookup observation. Acceptance remains unresolved.',
      hint: 'Keep the original request reference and use an authorized lookup. This observation grants no permission to resubmit, execute, answer a Checkpoint or release resources.',
      next: {operation: 'lookupRequest', requestId: original.requestId,
        lookupContext: {endpoint: original.endpoint, scopeRef: original.scopeRef}},
    }, '[check-mutation:request-record-loss-advice]');
    assert.equal(original.statusObservation.kind, 'unavailable', entrance);
    assert.equal(original.statusObservation.problem, 'observation_unavailable', entrance);
    assert.equal(original.statusObservation.operation, 'status', entrance);
    assert.deepEqual(original.statusObservation.next, {operation: 'status', ref: original.ref}, entrance);
    assert.equal(original.readCode, entrance === 'local' ? 'ResultReadFailed' : 'ClientHostFailure', entrance);
    assert.deepEqual(original.beforeCounts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0}, entrance);
    assert.deepEqual(original.afterCounts, original.beforeCounts, entrance);
    assert.equal(original.unchanged, true, entrance);
    assert.equal(original.definitions, 0, entrance);
    scratch.passed();
  });
}
