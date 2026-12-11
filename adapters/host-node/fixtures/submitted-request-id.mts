import assert from 'node:assert/strict';
import {getSubmissionOutcome, type Execution, type SubmissionReference} from '../../../packages/sdk/index.mjs';
import {machineCid} from '../../../scripts/actql-spec-family.mjs';

// The public cancel-request route uses the id of the admitted submission.
export function submittedRequestId(run: Execution): string {
  const outcome = getSubmissionOutcome(run);
  assert(outcome?.kind === 'ready');
  return submittedReferenceId(outcome.submissionRef);
}

export function submittedReferenceId({epoch, nonce}: SubmissionReference): string {
  const epochCid = machineCid({authority_scope_cid: epoch.authorityScopeCid,
    epoch_nonce: epoch.epochNonce, expires_at: epoch.expiresAt,
    not_before: epoch.notBefore, version: epoch.version});
  return machineCid({caller_nonce: nonce, epoch_cid: epochCid, version: 'actql-submission-identity/0.1'});
}
