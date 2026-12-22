import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const expectedSummaries = {
  lookup_unavailable: 'The DeliveryAttempt lookup could not be completed. Read opening and delivery remain unresolved.',
  lookup_uninterpretable: 'This SDK could not interpret the DeliveryAttempt lookup response. Read opening and delivery remain unresolved.',
};
const hint = 'Keep this original read reference. This observation does not confirm application receipt or persistence, and grants no permission to reopen or rerun Compute.';
const originalCounts = {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0};

for (const entrance of ['local', 'https']) {
  test(`${entrance}: rejected Delivery lookups preserve original read custody and published Run`,
    {timeout: 20000}, async () => {
      const scratch = await createInstalledReadScratch('actql-delivery-lookup-failure-', `${entrance} original read lookup`);
      const saved = await observeInstalledRead(scratch.path, {entrance, lookupFailures: true}, 'lookup-loss.json');
      const {ref, attemptId, endpoint, admitted, faults} = saved;
      assert.equal(admitted.observation, 'host_delivery_succeeded');
      assert.deepEqual(faults.map(fault => fault.name),
        entrance === 'https' ? ['denied', 'lost', 'future', 'malformed', 'foreign', 'wire'] : ['denied']);
      for (const fault of faults) {
        assert.equal(fault.error, true);
        if (fault.name === 'denied') assert.equal(fault.code, 'ResultAccessDenied');
        const observation = fault.name === 'denied' || fault.name === 'lost'
          ? 'lookup_unavailable' : 'lookup_uninterpretable';
        const expected = {observation, summary: expectedSummaries[observation], hint,
          next: {operation: 'deliveryAttempt', ref, resultName: 'answer', attemptId,
            lookupContext: {endpoint, scopeRef: ref.authorityScopeCid}}};
        assert.deepEqual(fault.originalExplanation, expected, '[check-mutation:delivery-lookup-public-facts]');
        assert.doesNotMatch(fault.description, /private-result-secret|private-other-attempt|private-future|InjectedDeliveryLookupLoss/,
          '[check-mutation:delivery-lookup-public-disclosure]');
        assert.equal(fault.copiedExplanationAbsent, true);
        assert.deepEqual(fault.afterFormatting, expected);
        assert.deepEqual(fault.afterRecovery, expected);
        assert.deepEqual(fault.originalAfterObservation, admitted);
        assert.equal(fault.noOperations, true);
        assert.equal(fault.state, 'complete');
        assert.equal(fault.status, 'succeeded');
        assert.deepEqual(fault.counts, originalCounts, '[check-mutation:delivery-lookup-public-passive]');
        for (const {format, output} of fault.formats) {
          assert.ok(output);
          assert.doesNotMatch(output, /private-|fixture-token|edited|Run failed/);
          if (format === 'json') assert.deepEqual(JSON.parse(output).explanation, expected);
        }
      }
      assert.deepEqual(saved.restored, saved.original);
      assert.deepEqual(saved.counts, originalCounts);
      assert.equal(saved.finalStatus, 'succeeded');
      scratch.passed();
    });
}
