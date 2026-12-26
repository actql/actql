// Example envelope, not an ArtifactRef or an execution-completion receipt.
// Retrieval adapters retain each original reference's own authority contract.
import {readFileSync} from 'node:fs';
import {createHash, type BinaryLike} from 'node:crypto';
import {canonicalJson as sdkCanonicalJson} from '../../packages/sdk/host-port.mjs';

const canonicalJson = (value: unknown) => sdkCanonicalJson(value, {dataKeys: true});

export const evidenceParts = Object.freeze(['typedInput', 'typedOutput',
  'renderedInput', 'contextManifest', 'validation'] as const);
type Part = typeof evidenceParts[number];
export type EvidenceSubject = Readonly<{runDefinitionCid: string; authorityScopeCid: string}>;
type ModelOriginal = Readonly<{captureBundleCid: string; modelCallSlotCid: string;
  semanticRequestCid: string; modelTaskCid: string}>;
type ArtifactOriginal = Readonly<{$actql_ref?: unknown; version?: unknown; artifact_ref_cid?: unknown;
  metadata?: Readonly<{content_cid?: unknown; size_bytes?: unknown; truncated?: unknown; expires_at?: unknown;
    effective_data_policy_cid?: unknown; data_classification?: unknown}>}>;
type BaseReference = Readonly<{version: 'evaluation-evidence-reference/0.1'; part: Part;
  subject: EvidenceSubject; attemptCid: string; evidenceRefCid: string;
  policy: Readonly<{kind: 'data_policy'; cid: string; wire: string}>;
  content: Readonly<{cid: string; sizeBytes: number; expiresAt: string; truncated: false}>}>;
export type EvidenceReference = BaseReference & (
  Readonly<{kind: 'model_capture'; original: ModelOriginal}> |
  Readonly<{kind: 'result_delivery'; original: Readonly<{resultManifestCid: string; deliveryAttemptCid: string; readGrantCid: string}>}> |
  Readonly<{kind: 'artifact'; original: ArtifactOriginal}>);
type References = Readonly<Record<Part, EvidenceReference>>;
type Evidence = Readonly<{references: References; attemptCid: string;
  modelTaskCid?: string; inputCid?: string; instructionCid?: string}>;
export type EvidenceJob = Readonly<{subject: EvidenceSubject; evidence: Evidence}>;
type ResolvedValues = Record<Part, unknown>;
type CaptureValues = {typedInput: {model_task_contract_cid?: unknown; model_call_slot_cid?: unknown;
  semantic_request_cid?: unknown; input_contract?: unknown; output_contract?: unknown;
  key?: unknown; inputs?: {text?: string}};
  typedOutput: {outcome?: unknown; value?: {risk?: unknown}; validatedOutputCid?: string};
  validation: {captureBundleWire: string; outcome?: unknown; evidence?: unknown};
  renderedInput: {instructions?: unknown; text?: unknown;};
  contextManifest: {providerHiddenContext?: unknown; selectedFields?: unknown; retrievalPolicy?: unknown}};
type Capture = {model_call_slot_cid: string; semantic_request_cid: string;
  evidence?: {version?: unknown; model_task_contract_cid?: unknown; model_call_slot_cid?: unknown;
    semantic_request_cid?: unknown; validated_structured_output_cid?: unknown};
  structured_response?: unknown};
type Bundle = {bundle_cid: string; version: string; captures: Capture[]};

export const contentCid = (bytes: BinaryLike) => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
export const referenceCid = (body: unknown) => contentCid(canonicalJson(body));
const cid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value);
const plain = (value: unknown): value is object => value !== null && typeof value === 'object' &&
  Object.getPrototypeOf(value) === Object.prototype;
const keys = <Key extends string>(value: unknown, expected: readonly Key[]): value is Record<Key, unknown> => plain(value) && Object.keys(value).sort().join(',') ===
  [...expected].sort().join(',');
const safeInteger = (value: unknown): value is number => Number.isSafeInteger(value);
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};

export function checkEvidenceReference(ref: unknown, subject: EvidenceSubject | undefined,
  attemptCid: unknown, at = Date.now()): EvidenceReference {
  if (!keys(ref, ['version', 'kind', 'part', 'subject', 'attemptCid', 'original', 'policy',
    'content', 'evidenceRefCid']) || ref.version !== 'evaluation-evidence-reference/0.1' ||
    !(evidenceParts as readonly unknown[]).includes(ref.part) || !cid(attemptCid) || ref.attemptCid !== attemptCid ||
    !keys(ref.subject, ['runDefinitionCid', 'authorityScopeCid']) ||
    !cid(ref.subject.runDefinitionCid) || !cid(ref.subject.authorityScopeCid) ||
    ref.subject.runDefinitionCid !== subject?.runDefinitionCid ||
    ref.subject.authorityScopeCid !== subject?.authorityScopeCid) fail('EvidenceSubjectMismatch');
  if (!keys(ref.policy, ['kind', 'cid', 'wire']) || ref.policy.kind !== 'data_policy' ||
    !cid(ref.policy.cid) || typeof ref.policy.wire !== 'string' ||
    ref.policy.wire.length > 16384 || Buffer.byteLength(ref.policy.wire) > 16384 ||
    contentCid(ref.policy.wire) !== ref.policy.cid) fail('InvalidEvidencePolicy');
  let policy: {version?: unknown; unknown_provenance?: unknown; classification?: unknown};
  try {policy = JSON.parse(ref.policy.wire);} catch {fail('InvalidEvidencePolicy');}
  if (policy.version !== 'actql-effective-data-policy/0.1' ||
    typeof policy.unknown_provenance !== 'boolean' ||
    !(['public', 'internal', 'confidential', 'restricted', 'unknown'] as readonly unknown[]).includes(policy.classification)) {
    fail('InvalidEvidencePolicy');
  }
  if (!keys(ref.content, ['cid', 'sizeBytes', 'expiresAt', 'truncated']) ||
    !cid(ref.content.cid) || !safeInteger(ref.content.sizeBytes) ||
    ref.content.sizeBytes < 1 || ref.content.sizeBytes > 1048576 ||
    ref.content.truncated !== false || !Number.isFinite(Date.parse(ref.content.expiresAt as string))) {
    fail('RequiredEvidenceUnavailable');
  }
  if (!Number.isFinite(at) || at >= Date.parse(ref.content.expiresAt as string)) fail('EvidenceExpired');
  switch (ref.kind) {
    case 'model_capture':
      if (!keys(ref.original, ['captureBundleCid', 'modelCallSlotCid', 'semanticRequestCid', 'modelTaskCid']) ||
        Object.values(ref.original).some(value => !cid(value))) fail('InvalidEvidenceReference');
      break;
    case 'result_delivery':
      if (!keys(ref.original, ['resultManifestCid', 'deliveryAttemptCid', 'readGrantCid']) ||
        Object.values(ref.original).some(value => !cid(value))) fail('InvalidEvidenceReference');
      break;
    case 'artifact': {
      const artifact = ref.original as ArtifactOriginal | undefined;
      if (artifact?.$actql_ref !== 'artifact' || artifact.version !== 'actql-artifact-ref/0.1' ||
        !cid(artifact.artifact_ref_cid) || artifact.metadata?.content_cid !== ref.content.cid ||
        artifact.metadata?.size_bytes !== ref.content.sizeBytes || artifact.metadata?.truncated !== false ||
        artifact.metadata?.expires_at !== ref.content.expiresAt ||
        artifact.metadata?.effective_data_policy_cid !== ref.policy.cid ||
        policy.unknown_provenance || artifact.metadata?.data_classification !== policy.classification) {
        fail('InvalidEvidenceReference');
      }
      // The Artifact adapter must still verify issuer, availability and lease
      // through its existing Store. This envelope issues none of those facts.
      break;
    }
    default: fail('InvalidEvidenceReference');
  }
  const {evidenceRefCid, ...body} = ref;
  if (!cid(evidenceRefCid) || referenceCid(body) !== evidenceRefCid) fail('InvalidEvidenceReference');
  return ref as EvidenceReference;
}

export function checkResolvedEvidence(job: EvidenceJob, resolvedEvidence: unknown, at = Date.now()): ResolvedValues {
  let total = 0;
  const values: Partial<ResolvedValues> = {};
  const copies = resolvedEvidence as Partial<Record<Part, unknown>> | undefined;
  for (const name of evidenceParts) {
    const ref = checkEvidenceReference(job.evidence?.references?.[name], job.subject,
      job.evidence?.attemptCid, at);
    if (ref.part !== name) fail('EvidenceSubjectMismatch');
    const copy = copies?.[name];
    if (!keys(copy, ['refCid', 'base64']) || copy.refCid !== ref.evidenceRefCid ||
      typeof copy.base64 !== 'string' || copy.base64.length > 1398104 ||
      !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/u.test(copy.base64)) {
      fail('RequiredEvidenceUnavailable');
    }
    const bytes = Buffer.from(copy.base64, 'base64');
    total += bytes.length;
    if (total > 1048576) fail('EvaluationBudgetExceeded');
    if (bytes.length !== ref.content.sizeBytes || contentCid(bytes) !== ref.content.cid) {
      fail('RequiredEvidenceUnavailable');
    }
    try {values[name] = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes));}
    catch {fail('RequiredEvidenceUnavailable');}
  }
  return values as ResolvedValues;
}

// Match each evidence generation to the bundle that the protocol publishes.
function captureVersions() {
  const {artifact_schemas: schemas}: {artifact_schemas: Record<string, {properties: {version: {const: string}}}>} =
    JSON.parse(readFileSync(new URL('../../spec/contracts/actql-protocol-schemas.json', import.meta.url), 'utf8'));
  return {
    original: schemas.model_invocation_evidence.properties.version.const,
    current: schemas.model_invocation_evidence_v02.properties.version.const,
    originalBundle: schemas.model_capture_bundle.properties.version.const,
    currentBundle: schemas.model_capture_bundle_v02.properties.version.const,
  };
}
const versions = captureVersions();

// Verify correspondence to the original common capture. This is retrieval
// integrity, not a replacement Model checker or permission grant.
export function checkModelCaptureCorrespondence(job: EvidenceJob, values: ResolvedValues): CaptureValues {
  const refs = job.evidence.references;
  const original = refs.typedInput.original as ModelOriginal;
  if (evidenceParts.some(name => refs[name].kind !== 'model_capture' ||
      canonicalJson(refs[name].original) !== canonicalJson(original) ||
      canonicalJson(refs[name].policy) !== canonicalJson(refs.typedInput.policy))) fail('EvidenceSubjectMismatch');
  const {typedInput: input, typedOutput: output, validation, renderedInput: rendered, contextManifest: context} = values as CaptureValues;
  let bundle: Bundle;
  try {bundle = JSON.parse(validation.captureBundleWire);} catch {fail('RequiredEvidenceUnavailable');}
  const {bundle_cid: bundleCid, ...body} = bundle;
  if (validation.outcome !== 'accepted' ||
      bundleCid !== original.captureBundleCid || contentCid(canonicalJson(body)) !== bundleCid ||
      !Array.isArray(bundle.captures) || bundle.captures.length < 1 || bundle.captures.length > 128 ||
      new Set(bundle.captures.map(capture => capture?.model_call_slot_cid)).size !== bundle.captures.length) fail('RequiredEvidenceUnavailable');
  // The exporter marks the bundle current if any slot has current observations.
  let current = false;
  for (const capture of bundle.captures) {
    const version = capture?.evidence?.version;
    if (version === versions.current) current = true;
    else if (version !== versions.original) fail('RequiredEvidenceUnavailable');
  }
  if (bundle.version !== (current ? versions.currentBundle : versions.originalBundle)) {
    fail('RequiredEvidenceUnavailable');
  }
  const captured = bundle.captures.find(capture => capture.model_call_slot_cid === original.modelCallSlotCid);
  if (captured === undefined) fail('RequiredEvidenceUnavailable');
  const evidence = captured.evidence;
  if (canonicalJson(evidence) !== canonicalJson(validation.evidence) ||
      evidence === undefined ||
      evidence.model_task_contract_cid !== original.modelTaskCid ||
      captured.model_call_slot_cid !== original.modelCallSlotCid ||
      evidence.model_call_slot_cid !== original.modelCallSlotCid ||
      captured.semantic_request_cid !== original.semanticRequestCid ||
      evidence.semantic_request_cid !== original.semanticRequestCid ||
      input.model_task_contract_cid !== original.modelTaskCid ||
      input.model_call_slot_cid !== original.modelCallSlotCid ||
      input.semantic_request_cid !== original.semanticRequestCid ||
      (job.evidence.modelTaskCid !== undefined && job.evidence.modelTaskCid !== original.modelTaskCid) ||
      !input.input_contract || !input.output_contract || !Array.isArray(input.key) ||
      output.outcome !== 'ok' || canonicalJson(output.value) !== canonicalJson(captured.structured_response) ||
      output.validatedOutputCid !== evidence.validated_structured_output_cid ||
      contentCid(canonicalJson(output.value)) !== output.validatedOutputCid) fail('RequiredEvidenceUnavailable');
  // This fixture evaluator supports exactly one role and its known rendering.
  // Unknown provider internals remain unknown; no context is fetched here.
  if (typeof rendered.instructions !== 'string' || rendered.text !== input.inputs?.text ||
      context.providerHiddenContext !== 'unknown' ||
      canonicalJson(context.selectedFields) !== '["text"]' || context.retrievalPolicy !== 'none' ||
      (job.evidence.inputCid !== undefined && (!Array.isArray(input.key) || input.key.length !== 1 ||
        contentCid(canonicalJson({id: input.key[0], text: input.inputs!.text})) !== job.evidence.inputCid)) ||
      (job.evidence.instructionCid !== undefined && contentCid(canonicalJson(rendered.instructions)) !== job.evidence.instructionCid)) {
    fail('EvidenceSubjectMismatch');
  }
  return values as CaptureValues;
}
