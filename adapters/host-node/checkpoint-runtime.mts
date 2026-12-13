import type {WireCheckpointSummary} from '../../packages/client-wire/index.d.ts';

// The Node Host uses the original generated Checkpoint module at the same
// repository-relative address in a checkout and in the Local package.
// This interface describes its Checkpoint, Resolution and Model entry points.
// The compiler output is selected only when a caller opens the runtime.
export type CheckpointRuntime = Readonly<{
  effectSourceReadCheckpointId(runId: string, scopeCid: string): string | undefined;
  effectTargetReadCheckpointId(runId: string, index: number): string;
  effectTargetReadRetainRefusal(originalRefused: boolean, remember: () => void): void;
  effectTargetReadRequireDispatch(originalRefused: boolean, action: () => string,
    raiseOriginal: () => never, raiseDenied: () => never): void;
  resumeRevalidationFailedCode(): string;
  approvalVerificationInput(approvalEvidenceWire: string): string;
  waitingExitState(
    runId: string,
    updatedAt: string,
    declaredResultsJson: string,
    unknownEffectsJson: string,
  ): string;
  revalidationFailedState(
    runId: string,
    updatedAt: string,
    declaredResultsJson: string,
    unknownEffectsJson: string,
  ): string;
  resolutionSealImmediate(
    bodyWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
    hostKeyId: string,
    signature: string,
  ): string;
  resolutionAdmitImmediate(
    bodyWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
  ): string;
  verifiedAttestationPreimage(verifiedWire: string): string;
  resolutionProofPreimage(resolutionWire: string): string;
  resumedApprovalAt(verifiedWire: string, at: string): string;
  resumeFenceDecide(
    intentJson: string,
    claimant: string,
    generation: number,
    nowMs: number,
  ): string;
  effectResumeClaimDecide(
    intentJson: string,
    claimant: string,
    nowMs: number,
    leaseMs: number,
    boundJson: string,
    currentJson: string,
    settlementOnly: boolean,
  ): string;
  resumeClaimDecide(
    intentJson: string,
    claimant: string,
    nowMs: number,
    leaseMs: number,
    boundJson: string,
    currentJson: string,
  ): string;
  resolutionDecide(
    checkpointWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
    hostKeyId: string,
    signature: string,
    closureState: string,
    closureResolutionCid: string,
    unknownEffectsJson: string,
  ): string;
  resolutionAdmit(
    checkpointWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
  ): string;
  checkpointExpiredAt(checkpointWire: string, now: string): string;
  effectSettlementCompletionAllowed(to: string): boolean;
  resumeCompletionAllowed(to: string): boolean;
  runTransitionAllowed(from: string, to: string): boolean;
  runOutcomeTerminal(status: string): boolean;
  runStateAdmit(wire: string): string;
  checkpointLifecycleState(
    runId: string,
    status: string,
    updatedAt: string,
    declaredResultsJson: string,
  ): string;
  checkpointWaitingState(
    sealedWire: string,
    storedWire: string,
    updatedAt: string,
    declaredResultsJson: string,
  ): string;
  checkpointAdmit(wire: string): string;
  checkpointSealBody(bodyWire: string): string;
  modelStoppedCallAdmit(
    requestWire: string,
    ordinal: number,
    attemptWire: string,
    authorityWire: string,
    accountingWire: string,
    outcomeWire: string,
  ): string;
  modelSavedCallAdmit(
    requestWire: string,
    ordinal: number,
    attemptWire: string,
    authorityWire: string,
    accountingWire: string,
    outcomeWire: string,
    captureWire: string,
    observationWire: string | undefined,
    rawWire: string | undefined,
  ): string;
  modelImmediateCallAttemptAdmit(
    requestWire: string,
    ordinal: number,
    attemptWire: string,
    authorityWire: string,
    attemptIndex: number,
  ): string;
  modelImmediateCallSetAdmit(requestWire: string): string;
  modelImmediateInvocationGrantAt(
    requestWire: string,
    checkpointWire: string,
    sealedVerifiedWire: string,
    at: string,
  ): string;
  modelInvocationGrantAt(
    requestWire: string,
    checkpointWire: string,
    committedVerifiedWire: string,
    at: string,
  ): string;
  modelResolutionSealImmediate(
    requestWire: string,
    bodyWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
    hostKeyId: string,
    signature: string,
  ): string;
  modelResolutionAdmitImmediate(
    requestWire: string,
    bodyWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
  ): string;
  modelResolutionDecide(
    requestWire: string,
    checkpointWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
    hostKeyId: string,
    signature: string,
    closureState: string,
    closureResolutionCid: string,
    unknownEffectsJson: string,
  ): string;
  modelResolutionAdmit(
    requestWire: string,
    checkpointWire: string,
    resolutionWire: string,
    evidenceWire: string,
    authenticationJson: string,
    authoritiesJson: string,
    verifiedAt: string,
  ): string;
  modelCallAttemptAdmit(
    requestWire: string,
    ordinal: number,
    attemptWire: string,
    authorityWire: string,
    attemptIndex: number,
  ): string;
  modelCallSetAdmit(requestWire: string): string;
  modelOriginalRunAdmit(originalRunWire: string): string;
  modelOriginalJournalCutData(factsWire: string): string;
  modelOriginalJournalIdentity(requestWire: string, rowWire: string): string;
}>;

const runtimeUrl = new URL(
  '../../_build/js/release/build/checkpoint_runtime_node/checkpoint_runtime_node.js',
  import.meta.url,
);

export async function loadCheckpointRuntime(): Promise<CheckpointRuntime> {
  return import(runtimeUrl.href) as Promise<CheckpointRuntime>;
}

// Shape of the wire already admitted by checkpoint_runtime before projection.
// Retain its original snake_case fields until the inspection view is built.
export type CheckpointArtifact = Readonly<{
  checkpoint_id: string; checkpoint_cid: string;
  continuation_state_cid: string; review_projection_cid: string;
  required_artifact: Readonly<{artifact_type: string; artifact_cid: string}>;
  phase: WireCheckpointSummary['phase']; kind: WireCheckpointSummary['kind'];
  requirements: readonly string[]; reason_code: string; human_summary: string;
  created_at: string; expires_at: string;
}> & (Readonly<{
  run_id?: never; run_definition_cid?: never;
  subject: Readonly<{kind: 'prepare_attempt'; prepare_attempt_id: string; continuation: 'start_run'}>;
}> | Readonly<{
  run_id: string; run_definition_cid: string;
  subject: Readonly<{kind: 'run_unit'; run_id: string; unit_id: string;
    continuation: 'resume_unit'; prepare_attempt_id?: never}>;
}>);

type CheckpointViewFields = Readonly<{
  decision_subject_cid: string;
  requested_claims_json: string;
  closure: 'open' | 'resolved' | 'expired' | 'cancelled';
  resolution_cid: string;
}>;

// Safe inspection view: identities, the review subject reference, and the
// non-restricted metadata sealed in the Checkpoint. No review projection
// contents, evidence, or Host authority configuration are returned.
export function checkpointView(
  wire: string,
  row: CheckpointViewFields,
) {
  const artifact = JSON.parse(wire) as CheckpointArtifact;
  return Object.freeze({
    checkpointCid: artifact.checkpoint_cid,
    checkpointId: artifact.checkpoint_id,
    runId: artifact.run_id ?? null,
    runDefinitionCid: artifact.run_definition_cid ?? null,
    prepareAttemptId: artifact.subject.prepare_attempt_id ?? null,
    subject: Object.freeze({...artifact.subject}),
    phase: artifact.phase,
    kind: artifact.kind,
    requiredArtifact: Object.freeze({
      type: artifact.required_artifact.artifact_type,
      cid: artifact.required_artifact.artifact_cid,
    }),
    reviewProjectionCid: artifact.review_projection_cid,
    continuationStateCid: artifact.continuation_state_cid,
    requirements: Object.freeze([...artifact.requirements]),
    reasonCode: artifact.reason_code,
    humanSummary: artifact.human_summary,
    createdAt: artifact.created_at,
    expiresAt: artifact.expires_at,
    decisionSubjectCid: row.decision_subject_cid === '' ? null :
      row.decision_subject_cid,
    requestedClaims: Object.freeze(JSON.parse(row.requested_claims_json) as string[]),
    closure: row.closure,
    resolutionCid: row.resolution_cid === '' ? null : row.resolution_cid,
  });
}
