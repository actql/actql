import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const expected = JSON.parse(await readFile(new URL('./fixtures/read-121.expected.json', import.meta.url), 'utf8'));

function assertReadDiagnostics(initial, consumer) {
  const count = consumer === 'rows' ? 120 : 0;
  const {explanation, copiedExplanationAbsent, editedExplanation, finalExplanation,
    formats} = initial.diagnostics;
  assert.equal(explanation?.rowsYielded, count, '[check-mutation:read-121-count]');
  const {cleanup, ...facts} = explanation;
  assert.ok(cleanup === undefined || cleanup === 'unknown');
  assert.deepEqual(facts, {
    observation: 'read_incomplete', attemptId: initial.attemptId, rowsYielded: count,
    summary: `This read stopped after returning ${count} rows.`,
    hint: 'Keep this read reference. Look it up before deciding whether to open a new read from the beginning.',
    next: {operation: 'deliveryAttempt', ref: initial.ref, resultName: 'answer',
      attemptId: initial.attemptId, lookupContext: {endpoint: initial.endpoint, scopeRef: initial.ref.authorityScopeCid}},
  }, '[check-mutation:read-121-facts]');
  assert.equal(copiedExplanationAbsent, true, '[check-mutation:read-121-custody]');
  assert.deepEqual(formats.map(entry => entry.format), ['text', 'html', 'json']);
  for (const {format, output} of formats) {
    assert.ok(output);
    assert.doesNotMatch(output, /InjectedPhysicalRowInterruption|fixture-token/);
    if (format === 'json') assert.deepEqual(JSON.parse(output).explanation, explanation,
      '[check-mutation:read-121-format]');
  }
  assert.deepEqual(editedExplanation, explanation, '[check-mutation:read-121-custody]');
  assert.deepEqual(finalExplanation, explanation, '[check-mutation:read-121-custody]');
  return explanation;
}

for (const entrance of ['local', 'https']) {
  for (const consumer of ['rows', 'all']) {
    test(`${entrance}: actual 121-row Run preserves its interrupted ${consumer} attempt and permits an explicit new read after restart`,
      {timeout: 30000}, async () => {
        const scratch = await createInstalledReadScratch('actql-read-121-', `${entrance} actual 121-row Run`);
        const directory = scratch.path;
        const initial = await observeInstalledRead(directory, {entrance, capacity: consumer},
          'initial.json', 'initial.log');
        // The child has exited, so the next invocation opens its pre-existing root.
        assert.notEqual(initial.pid, process.pid);
        assert.deepEqual(initial.counts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 1});
        const {ref, submissionRef, attemptId, observed, originalAdmission} = initial;
        const explanation = assertReadDiagnostics(initial, consumer);
        const beforeRestart = initial.admissions;
        // The new process restores the original Run under the default current
        // profile. Lookup never recompiles it or replaces its original ceiling.
        const restored = await observeInstalledRead(directory,
          {entrance, ref, attemptId, submissionRef, capacity: consumer}, 'restart.json', 'restart.log');
        assert.notEqual(restored.pid, process.pid);
        // A terminated child PID may be reused; completed invocations, not PID
        // inequality between children, establish the process restart boundary.
        assert.deepEqual(restored.ref, ref);
        assert.equal(restored.status, 'succeeded');
        assert.deepEqual(restored.request.admission.ref, ref);
        assert.deepEqual(restored.request.submissionRef, submissionRef);
        assert.deepEqual(restored.first, observed);
        assert.deepEqual(restored.second, observed);
        assert.deepEqual(restored.originalAdmission, originalAdmission);
        assert.deepEqual(restored.lookupCounts, {admissions: 1, readers: 0, physicalStarts: 0, interruptions: 0});
        assert.deepEqual(restored.rows, expected);
        assert.deepEqual(restored.description.columns, [{name: 'id', contract: {type: 'number', nullable: false}}]);
        assert.equal(restored.readState, 'complete');
        assert.equal(restored.rowsYielded, 121);
        assert.deepEqual(restored.originalAfterRead, observed);
        assert.notEqual(restored.readAttempt.attempt.attempt_id, attemptId);
        assert.notEqual(restored.readAttempt.attempt.result_read_grant_cid,
          observed.attempt.result_read_grant_cid);
        for (const key of ['run_definition_cid', 'result_name', 'result_manifest_cid',
          'result_artifact_cid', 'serialization_contract_cid']) {
          assert.equal(restored.readAttempt.attempt[key], observed.attempt[key], key);
        }
        assert.equal(restored.readAttempt.record.state, 'succeeded');
        assert.notEqual(restored.readAttempt.hostReleaseReceipt, null);
        assert.deepEqual(restored.counts, {admissions: 2, readers: 1, physicalStarts: 0, interruptions: 0});
        const afterRestart = restored.admissions;
        assert.equal(beforeRestart.definitions, 1);
        assert.equal(afterRestart.definitions, 1);
        assert.equal(beforeRestart.rows.length, 1);
        assert.equal(afterRestart.rows.length, 2);
        assert.deepEqual(afterRestart.rows.find(row => row.attempt.attempt_id === attemptId), beforeRestart.rows[0]);
        const second = afterRestart.rows.find(row => row.attempt.attempt_id === restored.readAttempt.attempt.attempt_id);
        assert.equal(second?.grant.max_uses, 1);
        assert.equal(second?.usage.use_count, 1);
        console.log('READ_121_EVIDENCE', JSON.stringify({directory, entrance, consumer, ref,
          attemptId, originalState: observed.record.state, originalAdmission,
          restoredAttemptId: restored.readAttempt.attempt.attempt_id,
          initialProcess: {pid: initial.pid, exitCode: 0}, restoredProcess: {pid: restored.pid, exitCode: 0},
          restartCounts: restored.counts, rows: restored.rows.length, readExplanation: explanation}));
        scratch.passed();
      });
  }
}
