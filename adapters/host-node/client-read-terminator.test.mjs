import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const expected = [{id: 1}, {id: 2}];
const oneRead = {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0};
const freshRead = {...oneRead, admissions: 2, readers: 2};

for (const entrance of ['local', 'https']) {
  for (const consumer of ['rows', 'all']) {
    test(`${entrance}: ${consumer} remains incomplete after all published rows when the terminator is lost`,
      {timeout: 20000}, async () => {
        const scratch = await createInstalledReadScratch('actql-read-terminator-',
          `${entrance} published terminator loss`);
        const observed = await observeInstalledRead(scratch.path, {entrance, terminator: consumer},
          'reread-execution-observation.json');
        const {ref, endpoint, attemptId, diagnostics, original, delivery} = observed;
        assert.equal(observed.isClientFailure, true, '[check-mutation:read-terminator-failure]');
        assert.deepEqual(observed.seen, consumer === 'rows' ? expected : [], '[check-mutation:read-terminator-value]');
        const count = consumer === 'rows' ? 2 : 0;
        assert.equal(observed.rowsYielded, count);
        if (consumer === 'rows') {
          assert.equal(observed.previousReader.rowsYielded, 2);
          assert.equal(observed.previousReader.attemptId, attemptId);
          assert.equal(observed.previousReader.state, 'prefix', '[check-mutation:read-terminator-state]');
        }
        const {cleanup, ...facts} = diagnostics;
        assert.ok(cleanup === undefined || cleanup === 'unknown');
        assert.deepEqual(facts, {
          observation: 'read_incomplete', attemptId, rowsYielded: count,
          summary: `This read stopped after returning ${count} rows.`,
          hint: 'Keep this read reference. Look it up before deciding whether to open a new read from the beginning.',
          next: {operation: 'deliveryAttempt', ref, resultName: 'answer', attemptId,
            lookupContext: {endpoint, scopeRef: ref.authorityScopeCid}},
        }, '[check-mutation:read-terminator-facts]');
        assert.equal(observed.copiedExplanationAbsent, true);
        assert.deepEqual(observed.formats.map(entry => entry.format), ['text', 'html', 'json']);
        for (const {format, output} of observed.formats) {
          assert.ok(output);
          assert.doesNotMatch(output, /InjectedReadTerminatorLoss|fixture-token/);
          if (format === 'json') assert.deepEqual(JSON.parse(output).explanation, diagnostics);
        }
        assert.deepEqual(observed.before, oneRead, '[check-mutation:read-terminator-passive]');
        assert.deepEqual(observed.afterExplanation, observed.before);
        assert.equal(original.kind, 'found');
        assert.equal(original.record.state, 'succeeded');
        assert.notEqual(original.hostReleaseReceipt, null);
        assert.equal(delivery.observation, 'host_delivery_succeeded');
        assert.equal(delivery.hostReleaseReceiptCid, original.hostReleaseReceipt.result_delivery_receipt_cid);
        assert.equal(delivery.hint, 'Keep this original read reference. This observation does not confirm application receipt or persistence, and grants no permission to reopen or rerun Compute.');
        assert.deepEqual(observed.originalAfterObservation, diagnostics);
        assert.deepEqual(observed.freshRows, expected);
        assert.equal(observed.freshState, 'complete');
        assert.notEqual(observed.freshAttempt.attempt.attempt_id, attemptId);
        assert.deepEqual(observed.retainedAfterRead, original);
        assert.deepEqual(observed.finalExplanation, diagnostics);
        assert.deepEqual(observed.after, freshRead, '[check-mutation:read-reread-no-compute]');
        assert.equal(observed.admissions.definitions, 1);
        assert.equal(observed.admission.kind, 'ready');
        assert.deepEqual(observed.admission.admission.ref, ref);
        assert.deepEqual(observed.admission.submissionRef, observed.submission);
        assert.equal(observed.admissions.rows.length, 2);
        assert.equal(new Set(observed.admissions.rows.map(row => row.attempt.result_read_grant_cid)).size, 2);
        assert.equal(observed.admissions.rows.every(row => row.attempt.run_definition_cid === ref.runDefinitionCid), true);
        assert.equal(observed.finalStatus, 'succeeded');
        scratch.passed();
      });
  }
}
