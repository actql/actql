import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const expected = {
  normal: ['host_delivery_succeeded', 'The Host confirmed this Delivery and issued its release receipt.'],
  'before-commit': ['lookup_unresolved', 'This lookup found no DeliveryAttempt; whether the read opened remains unresolved.'],
  'after-commit': ['delivery_streaming', 'The Host reports that this Delivery is streaming; completion is not confirmed.'],
};
const hint = 'Keep this original read reference. This observation does not confirm application receipt or persistence, and grants no permission to reopen or rerun Compute.';

for (const entrance of ['local', 'https']) {
  test(`${entrance}: revoked Delivery lookup withholds found and absent Store observations`,
    {timeout: 20000}, async () => {
      const scratch = await createInstalledReadScratch('actql-delivery-revocation-', `${entrance} lookup revocation`);
      const saved = await observeInstalledRead(scratch.path, {entrance, deliveryObservation: 'revoked'}, 'revoked.json');
      assert.equal(saved.observed.kind, 'found');
      assert.equal(saved.observed.record.state, 'succeeded');
      assert.deepEqual(saved.refusals, ['ResultAccessDenied', 'ResultAccessDenied']);
      assert.deepEqual(saved.restored, saved.observed);
      assert.equal(saved.status, 'succeeded');
      assert.equal(saved.definitions, 1);
      assert.deepEqual(saved.counts, {admissions: 1, readers: 1, physicalStarts: 1, interruptions: 0});
      scratch.passed();
    });

  for (const phase of ['normal', 'before-commit', 'after-commit']) {
    test(`${entrance}: delivery observation explains ${phase} against one published Run`, {timeout: 20000}, async () => {
      const scratch = await createInstalledReadScratch('actql-delivery-observation-', `${entrance} ${phase}`);
      const saved = await observeInstalledRead(scratch.path, {entrance, deliveryObservation: phase}, 'observation.json');
      const {observed, explanation, attemptId, endpoint, ref, opening} = saved;
      assert.deepEqual(saved.rows, phase === 'normal' ? [{id: 1}, {id: 2}] : []);
      assert.equal(saved.state, phase === 'normal' ? 'complete' : 'open_unknown');
      assert.equal(saved.lost, phase === 'normal' ? 0 : 1);
      if (phase !== 'normal') {
        assert.equal(saved.originalFailureAttempt, attemptId);
        assert.equal(opening?.observation, 'read_open_unknown', '[check-mutation:delivery-opening-explanation]');
        assert.equal(opening.rowsYielded, 0);
        assert.equal(opening.summary, 'Opening this read could not be confirmed. The DeliveryAttempt may already have been recorded.');
        assert.deepEqual(saved.openingAfterEdit, opening);
        assert.equal(saved.copiedOpeningAbsent, true);
      }
      if (phase === 'after-commit') {
        assert.equal(observed.kind, 'found');
        assert.equal(observed.record.state, 'streaming');
        assert.equal(observed.record.sequence, 0);
        assert.equal(observed.hostReleaseReceipt, null);
      }
      assert.equal(saved.explainExport, 'function', '[check-mutation:delivery-observation-classification]');
      assert.equal(explanation?.observation, expected[phase][0], '[check-mutation:delivery-observation-classification]');
      assert.equal(explanation.summary, expected[phase][1]);
      assert.equal(explanation.hint, hint);
      assert.deepEqual(explanation.next, {operation: 'deliveryAttempt', ref, resultName: 'answer', attemptId,
        lookupContext: {endpoint, scopeRef: ref.authorityScopeCid}}, '[check-mutation:delivery-observation-reference]');
      if (phase === 'normal') {
        assert.equal(explanation.hostConfirmedByteCount, 18);
        assert.equal(explanation.recordSequence, 1);
        assert.equal(explanation.exposure, 'exact');
        assert.equal(explanation.hostReleaseReceiptCid, observed.hostReleaseReceipt.result_delivery_receipt_cid,
          '[check-mutation:delivery-observation-receipt]');
        assert.equal(explanation.deliveredSha256,
          createHash('sha256').update('{"id":1}\n{"id":2}\n').digest('hex'));
      } else {
        assert.equal(Object.hasOwn(explanation, 'hostReleaseReceiptCid'), false);
        if (phase === 'after-commit') {
          assert.equal(explanation.recordSequence, 0);
          assert.equal(explanation.hostConfirmedByteCount, 0);
          assert.equal(explanation.exposure, 'exact');
        } else {
          assert.equal(Object.hasOwn(explanation, 'hostConfirmedByteCount'), false);
          assert.equal(Object.hasOwn(explanation, 'recordSequence'), false);
          assert.equal(Object.hasOwn(explanation, 'exposure'), false);
        }
      }
      for (const forbidden of ['rowsYielded', 'runStatus', 'stopped', 'cleanupComplete', 'applicationPersisted', 'permission', 'grantUses']) {
        assert.equal(Object.hasOwn(explanation, forbidden), false);
      }
      assert.equal(saved.originalRefFrozen, true);
      assert.equal(saved.copyAbsent, true, '[check-mutation:delivery-observation-custody]');
      assert.equal(saved.inventedErrorAbsent, true);
      for (const {locale, format, value} of saved.formats) {
        assert.ok(value);
        assert.doesNotMatch(value, /fixture-token|InjectedDeliveryStartReply/u);
        if (format === 'json') {
          const {summary, hint: translatedHint, ...facts} = JSON.parse(value).explanation;
          const {summary: english, hint: englishHint, ...originalFacts} = explanation;
          assert.deepEqual(facts, originalFacts, '[check-mutation:delivery-observation-format]');
          if (locale === 'ja') {assert.notEqual(summary, english); assert.notEqual(translatedHint, englishHint);}
        }
      }
      assert.equal(saved.formattedCopyAbsent, true);
      assert.equal(saved.ignoredAccessor, true);
      assert.deepEqual(saved.after, saved.before, '[check-mutation:delivery-observation-passive]');
      assert.deepEqual(saved.refusals, ['ResultAccessDenied', 'ResultAccessDenied']);
      assert.deepEqual(saved.restored, observed);
      assert.equal(saved.definitions, 1);
      assert.deepEqual(saved.counts, {admissions: phase === 'before-commit' ? 0 : 1,
        readers: phase === 'normal' ? 1 : 0, physicalStarts: 1, interruptions: 0});
      assert.equal(saved.status, 'succeeded');
      console.log('DELIVERY_OBSERVATION_EVIDENCE', JSON.stringify({entrance, phase, ref,
        attemptId, observation: explanation.observation, counts: saved.counts}));
      scratch.passed();
    });
  }
}
