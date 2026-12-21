// Epoch-bound Values delegation is a retained pre-Run refusal. Run the
// original lookup in a separate installed process on the same adoption.
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {observePackedQueryJournal} from './packed-query-journal.mjs';

const step = process.argv[2];
assert(step === 'submit' || step === 'lookup' || step === 'allow');
const directory = resolve(step === 'allow' ? 'allow-state' : 'state');
const journal = observePackedQueryJournal();
try {
  const [{ClientError, connect}, {getSubmissionOutcome}] = await Promise.all([
    import('@actql/node'), import('@actql/sdk'),
  ]);
  let physicalStarts = 0;
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {observe(event) {
      if (event === 'physical_start_reserved') physicalStarts++;
    }}}});
  const problem = {classification: 'operation_failed', code: 'ACTQL_E_DELEGATION_UNAVAILABLE'};
  try {
    if (step === 'allow') {
      const submissionRef = client.newSubmission({nonce: 'release-values-allow'});
      const run = await client.startSource(readFileSync('values.json', 'utf8'), {format: 'json', submissionRef});
      assert.equal((await run.wait()).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), JSON.parse(readFileSync('expected.json', 'utf8')));
      assert.equal(physicalStarts, 1);
      assert.deepEqual(journal.counts(directory), {runs: 1, dispatchReservations: 1, physicalReservations: 1});
    } else {
      if (step === 'submit') {
        const submissionRef = client.newSubmission({nonce: 'release-delegation-refusal'});
        writeFileSync('submission.json', JSON.stringify(submissionRef), {mode: 0o600, flag: 'wx'});
        await assert.rejects(client.startSource(readFileSync('values.json', 'utf8'), {format: 'json', submissionRef}), error => {
          assert(error instanceof ClientError);
          assert.equal(error.code, 'SubmissionPreparationFailed');
          const outcome = getSubmissionOutcome(error);
          assert.equal(outcome?.kind, 'preparation_failed');
          assert.deepEqual(outcome.problem, problem);
          assert.deepEqual(outcome.submissionRef, submissionRef);
          assert.equal('ref' in outcome ? outcome.ref : undefined, undefined);
          return true;
        });
      }
      const submissionRef = JSON.parse(readFileSync('submission.json', 'utf8')) as ReturnType<typeof client.newSubmission>;
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'preparation_failed');
      assert.deepEqual(lookup.problem, problem);
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.equal('ref' in lookup ? lookup.ref : undefined, undefined);
      assert.equal(physicalStarts, 0);
      assert.deepEqual(journal.counts(directory), {runs: 0, dispatchReservations: 0, physicalReservations: 0});
    }
  } finally {await client.close();}
  console.log(step === 'submit' ? 'delegation-refused' : step === 'lookup' ? 'original-refusal-preserved' : 'values-allowed');
} finally {journal.restore();}
