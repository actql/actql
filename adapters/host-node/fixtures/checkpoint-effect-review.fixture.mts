// Explicit Preview-projection double for existing Checkpoint/lease tests whose
// physical Effect owner is already a double. It supplies no nominal Preview,
// Program capture, installation, permission or resource evidence. Actual
// original projection and public Host tests live in sealed-effect-review-*.
import {vectors,canonicalText} from '../../../scripts/fixtures/effect-review-projection-vectors.mjs';

type ReviewPolicy = Readonly<{authorityScopeCid: string; approvalClaims: readonly string[];
  redactionPolicyCid: string}>;

export function checkpointEffectReviewDouble<Limits, Artifact>(control: {
  sealRunEvidence(kind: 'review_projection', wire: string, limits: Limits): Artifact;
}, previewCid: string){
  return (policy: ReviewPolicy, limits: Limits)=>{
    const body={...vectors[0].body,effect_preview_cid:previewCid,
      authority_scope_cid:policy.authorityScopeCid,
      approval_claims:[...policy.approvalClaims],
      redaction_policy_cid:policy.redactionPolicyCid};
    return control.sealRunEvidence('review_projection',canonicalText(body),limits);
  };
}
