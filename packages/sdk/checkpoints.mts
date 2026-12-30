// Checkpoint answers built by the Client and signed by the application's
// signer. The Host authenticates the caller, verifies each signature against
// its trusted reviewer keys and admits every answer on its own; the Client
// never evaluates accounts or holds a key.
import {checkpointCandidateLimits as candidateLimits} from '@actql/client-wire';
import {createCheckpointAnswerCodec} from './internal/checkpoint-answer-construction.generated.mjs';
import {canonicalJsonText, canonicalContentCid, canonicalBytesCid, reviewContentMatchesCid} from './internal/client-observation.generated.mjs';
import {validAnswerEvidence, validAnswerResolution} from './internal/checkpoint-answer-contract.generated.mjs';
import type {SignedCheckpointAnswer} from './index.mjs';
import type {AnswerEvidence} from './internal/checkpoint-answer-contract.generated.mjs';

type OptionalAuthorityApproval = AnswerEvidence['compatibility_approval'] &
  Partial<Pick<Extract<AnswerEvidence, {kind: 'effect_set'}>['compatibility_approval'],
    'authority_scope_cid'>>;

interface CheckedSigner {
  readonly keyId: unknown;
  readonly reviewerId: unknown;
  readonly authorityScopeCid?: unknown;
  sign(bytes: Uint8Array): unknown;
}

const encoder = new TextEncoder();

export function canonicalJson(value: unknown, {dataKeys = false}: {dataKeys?: boolean} = {}): string {
  return canonicalJsonText(value, dataKeys);
}

export async function bytesCid(bytes: BufferSource) {
  const view = ArrayBuffer.isView(bytes)
    ? new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength) : new Uint8Array(bytes);
  return canonicalBytesCid(view);
}

export const contentCid = (value: unknown) => Promise.resolve(canonicalContentCid(value, false));

const answerCodec = createCheckpointAnswerCodec({canonicalJson, bytesCid});

// Model and Effect reviews use the common self-addressed artifact identity. Legacy
// review envelopes retain their full-byte digest. Never strip an arbitrary
// field or accept a noncanonical encoding as a semantic-CID proof.
export async function reviewBytesMatchCid(bytes: ArrayBuffer | ArrayBufferView, artifactCid: string) {
  const view = ArrayBuffer.isView(bytes)
    ? new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength) : new Uint8Array(bytes);
  return reviewContentMatchesCid(view.slice(), artifactCid);
}

// `signer` is supplied by the application: {keyId, reviewerId,
// sign(bytes) -> Uint8Array | base64 string}. It signs the UTF-8 text of an
// unsigned artifact CID (the pinned Ed25519 preimage). The Client never sees
// the private key.
export function checkedSigner(signer: Partial<CheckedSigner>): CheckedSigner {
  if (signer === null || typeof signer !== 'object' ||
      !answerCodec.validSignerIds(signer.keyId, signer.reviewerId) ||
      typeof signer.sign !== 'function') {
    throw new TypeError('InvalidCheckpointSigner');
  }
  return signer as CheckedSigner;
}

async function signature(signer: CheckedSigner, text: string) {
  const signed = await signer.sign(encoder.encode(text));
  try { return answerCodec.encodeSignerSignature(signed); }
  catch (cause) {
    if ((cause as {code?: unknown} | null | undefined)?.code !== 'InvalidField' ||
        (cause as {field?: unknown}).field !== 'proof.signature') throw cause;
    throw new TypeError('InvalidCheckpointSignature');
  }
}

// One signed answer for one Checkpoint, from its listed safe metadata. An
// approval carries the evidence profile of this Checkpoint. Nothing covers
// another Checkpoint, and a whole-set approval does not promise atomic writes.
export async function signedAnswer(summary: unknown, decision: string, signer: CheckedSigner, decidedAt: string) {
  if (decision !== 'approved' && decision !== 'rejected') {
    throw new TypeError('InvalidCheckpointDecision');
  }
  // Capture the original callback before the generated codec captures the
  // bounded Summary and actor, all before its first asynchronous digest.
  const sourceSigner = checkedSigner(signer);
  const signBytes = sourceSigner.sign;
  signer = Object.freeze({keyId: sourceSigner.keyId,
    reviewerId: sourceSigner.reviewerId,
    authorityScopeCid: sourceSigner.authorityScopeCid,
    sign: (bytes: Uint8Array) => signBytes.call(sourceSigner, bytes)});
  return constructSignedAnswer(summary, decision, signer, decidedAt);
}

// Error presentation keeps existing SDK names; it does not select a profile or
// admit a claim. The generated constructor owns every candidate decision.
function candidateError(cause: unknown) {
  let code = 'InvalidCheckpointAnswer';
  if ((cause as {code?: unknown}).code === 'UnsupportedProfile') {
    code = 'UnsupportedCheckpointAnswer';
  } else if ((cause as {field?: unknown}).field === 'authority_scope_cid') {
    code = 'EffectApprovalAuthorityScopeRequired';
  }
  return new TypeError(code, {cause});
}

// Private SDK continuation, not a package entry or an authority factory.
// Candidate construction consumes the same generated Common-owned recipe.
export async function signedAnswerFromAdmittedSummary(summary: unknown, decision: string, signer: CheckedSigner, decidedAt: string) {
  return constructSignedAnswer(summary, decision, signer, decidedAt);
}

async function constructSignedAnswer(summary: unknown, decision: string, signer: CheckedSigner, decidedAt: string): Promise<SignedCheckpointAnswer> {
  let prepared;
  try {
    prepared = await answerCodec.prepareAnswerCandidate(summary, decision,
      {keyId: signer.keyId, reviewerId: signer.reviewerId,
        ...(signer.authorityScopeCid === undefined ? {} :
          {authorityScopeCid: signer.authorityScopeCid})}, decidedAt, candidateLimits);
  } catch (cause) { throw candidateError(cause); }
  const approvalPreimage = answerCodec.answerCandidateApprovalPreimage(prepared);
  const approvalSignature = approvalPreimage === undefined ? undefined :
    await signature(signer, approvalPreimage);
  const resolution = await answerCodec.prepareAnswerResolution(prepared, approvalSignature);
  return answerCodec.finishAnswerCandidate(resolution,
    await signature(signer, answerCodec.answerResolutionPreimage(resolution)));
}

// Compare an external original answer using its actual returned proof bytes.
// This constructs DATA for comparison only: no signer, reissue or verification
// authority is obtained from a proof. The Host keeps independent admission.
export async function checkpointAnswerMatches(answer: SignedCheckpointAnswer, summary: unknown, decision: string) {
  try {
    const resolution: unknown = JSON.parse(answer.resolutionWire);
    if (!validAnswerResolution(resolution)) return false;
    const evidence: unknown = decision === 'approved' ? JSON.parse(answer.approvalEvidenceWire) : undefined;
    if (evidence !== undefined && !validAnswerEvidence(evidence)) return false;
    // Preserve the same optional property reads across both admitted profiles.
    const approval = evidence?.compatibility_approval as OptionalAuthorityApproval | undefined;
    const actor = {keyId: resolution.proof.key_id, reviewerId: resolution.actor,
      ...(approval?.authority_scope_cid === undefined ? {} :
        {authorityScopeCid: approval.authority_scope_cid})};
    const prepared = await answerCodec.prepareAnswerCandidate(summary, decision,
      actor, resolution.decided_at, candidateLimits);
    const stage = await answerCodec.prepareAnswerResolution(prepared, approval?.proof.signature);
    const expected = await answerCodec.finishAnswerCandidate(stage, resolution.proof.signature);
    return expected.checkpointCid === answer.checkpointCid &&
      expected.resolutionWire === answer.resolutionWire &&
      expected.approvalEvidenceWire === answer.approvalEvidenceWire;
  } catch { return false; }
}
