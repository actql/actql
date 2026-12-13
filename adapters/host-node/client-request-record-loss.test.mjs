import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

test('a missing combined Run record refuses observation and Result access without another start or read', async t => {
  for (const entrance of ['local', 'https']) {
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
    assert.equal(original.statusObservation.kind, 'unavailable', entrance);
    assert.equal(original.statusObservation.problem, 'observation_unavailable', entrance);
    assert.equal(original.statusObservation.operation, 'status', entrance);
    assert.deepEqual(original.statusObservation.next, {operation: 'status', ref: original.ref}, entrance);
    assert.equal(original.readCode, 'ClientHostFailure', entrance);
    assert.deepEqual(original.beforeCounts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0}, entrance);
    assert.deepEqual(original.afterCounts, original.beforeCounts, entrance);
    assert.equal(original.unchanged, true, entrance);
    assert.equal(original.definitions, 0, entrance);
    t.diagnostic(`${entrance}: missing Run refused with no additional read or start`);
    scratch.passed();
  }
});
