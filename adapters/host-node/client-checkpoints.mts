// Signed Checkpoint authorization for the combined Journal.
import {createPrivateKey, sign, verify} from 'node:crypto';
import {createAuthorizationDecisionBudget, admitResumedDispatch} from '../host-common/authorization-gate.mjs';
import {contentCid, createLocalAuthorizationGate} from './local-account-config.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import type {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';
import type {openSqliteCheckpointJournal} from './sqlite-checkpoint-journal.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {INSTALLED_EFFECT_CHECKPOINT_LIMITS} from '../host-common/installed-checkpoint-codec-limits.mjs';
import {effectTargetReadScope} from './effect-target-read-inventory.mjs';
import {captureEffectTargets, checkpointRoles, fail, hex, IDENTIFIER,
  installedEffectApprovalClaims, trustedReviewers} from './client-checkpoint-admission-inputs.mjs';
import {authorizeLocalCheckpointSigning} from './client-checkpoint-review.mjs';
import {createCheckpointSourceSelection, openComputationSourceAuthorization}
  from './client-checkpoint-computation-source.mjs';
import type {ComputationSourceAuthorization} from './client-checkpoint-computation-source.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {EffectTarget, ReviewerInput} from './client-checkpoint-admission-inputs.mjs';
import type {prepareInstalledSourceCheckpointInventory} from './installed-source-inventory.mjs';

type GateOptions = NonNullable<Parameters<typeof createLocalAuthorizationGate>[0]>;
export type Gate = Awaited<ReturnType<typeof createLocalAuthorizationGate>>;
export type Deferral = NonNullable<GateOptions['deferral']>;
export type Decision = Awaited<ReturnType<Gate['authorize']>>;
export type Journal = ReturnType<typeof openSqliteCheckpointJournal>;
type JournalOptions = NonNullable<Parameters<typeof openSqliteCheckpointJournal>[1]>;
type EvidenceControl = Parameters<typeof openContinuationEvidence>[0]['contractControl'];
type ContractControl = ReturnType<typeof runtimeCore>['publicationControl'] & EvidenceControl;
export type SourceConfiguration = Readonly<{sourceRef?: string}> &
  Pick<GateOptions, 'accountConfiguration' | 'context'>;
type SourceBinding = {source_ref?: string; configuration_cid?: string | null; context_cid?: string};
export type SourceSlot = {configuration: SourceConfiguration; gate?: Gate; resumeGate?: Gate};
type OriginalSourceInventory = NonNullable<ReturnType<typeof prepareInstalledSourceCheckpointInventory>>;
export type SourceInventory = Omit<OriginalSourceInventory, 'installedSources' | 'sources' | 'custody'> &
  Readonly<{installedSources: SourceSlot[]; sources: readonly SourceConfiguration[];
    custody: OriginalSourceInventory['custody'] & {cleanupIssue?: unknown}}>;
export type InstalledCheckpointAuthorization = Pick<GateOptions, 'accountConfig' | 'accountConfiguration' | 'accountConstruction' |
  'decisionTimeoutMs' | 'maxInFlightDecisions' | 'maxRetainedDecisions' | 'decide' | 'answeringAuthorities'> & Readonly<{
  reviewers?: readonly ReviewerInput[]; hostKey?: Readonly<{
    keyId: string; privateKey: Parameters<typeof createPrivateKey>[0];
  }>;
  reviewReaders?: readonly string[]; effectRequiredClaims?: readonly string[];
  checkpointTtlMs?: number; leaseMs?: number; maxReviewBytes?: number;
  resumeAfterAnswer?: boolean; sweepPage?: number;
  observe?(name: string, detail: unknown): unknown; faultInjection?(name: string, detail: unknown): unknown;
}>;
export type ContentEvidence = Readonly<{storeAuthorityCid: string; runtime?: unknown;
  assertCurrent?(): unknown; rootAdmission?: 'new' | 'current'; hasSuppliedResultKey?: boolean}>;
export type Installation = Readonly<{
  root: string; namespaceId: string; authorityScopeCid: string; ownerPrincipal: string;
  siteKey: string; realizationKey: string; environmentCid: string; contractControl: ContractControl;
  authorization?: InstalledCheckpointAuthorization | null; source?: SourceConfiguration;
  sources?: readonly SourceConfiguration[]; sourceInventory?: SourceInventory;
  effectTarget?: SourceConfiguration; effectTargets?: readonly EffectTarget[];
  contentEvidence?(): ContentEvidence | PromiseLike<ContentEvidence>;
  modelResumeVerifier?: JournalOptions['modelResumeVerifier']; now?(): number;
}>;
type RunUnit = Readonly<{runId: string; runDefinitionCid: string; unitId: string}>;
type JournalPort = Pick<Journal, 'persistCheckpoint' | 'submitResolution'>;
type EffectJournalPort = JournalPort & Pick<Journal, 'admitResume' | 'inspect' |
  'enterResumedDispatch' | 'enterResumedReconciliation'>;
type EffectCheckpointBinding = Awaited<ReturnType<typeof observeCheckpointBindings>>['binding'];
type EffectAuthorities = readonly Readonly<{keyId: string; reviewerId: string}>[];
type EffectCheckpointInput = Readonly<{
  body: Parameters<EffectJournalPort['persistCheckpoint']>[0]['body'];
  priorStatus?: 'running'; declaredResults: readonly string[];
  binding: EffectCheckpointBinding; authorities: EffectAuthorities;
  decisionSubjectCid: string; requestedClaims: readonly string[]; configurationCid?: string;
}>;
type EffectCheckpointReply = Readonly<{
  checkpointCid: string; checkpointId: string; runId: string | null; runState?: unknown;
}>;
export type EffectAuthorizationJournal = Partial<Pick<EffectJournalPort, 'admitResume' | 'inspect' |
  'enterResumedDispatch' | 'enterResumedReconciliation'>> & Pick<Deferral['journal'], 'submitResolution'> & Readonly<{
    persistCheckpoint(input: EffectCheckpointInput): EffectCheckpointReply | PromiseLike<EffectCheckpointReply>;
  }>;
type ResumeArguments = Parameters<Gate['resume']>;
type Resumption = NonNullable<ResumeArguments[2]>['resumption'];
export type EffectAuthorization = RunUnit & Readonly<{
  runDefinition?: unknown; declaredResults: readonly string[];
  reviewWire: string; continuationWire: string; beforeDefer(): unknown;
  targetReads?: Readonly<{authorize(scope: AuthorizationArguments[1], options?: AuthorizationArguments[2]): Decision | PromiseLike<Decision>}>;
  requestedStop?: unknown; assertRequestedStopCurrent?(): unknown;
  projectReview?: (policy: Readonly<{authorityScopeCid: string; approvalClaims: readonly string[]; redactionPolicyCid: string}>,
    limits: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>) => ReturnType<ContractControl['admitRunEvidence']>;
  journalPort?: EffectJournalPort;
}>;
export type TargetAuthorization = RunUnit & Readonly<{
  inventoryCid: string; target: Parameters<typeof effectTargetReadScope>[0]['target'];
  declaredResults: readonly string[]; continuation(): string | PromiseLike<string>; beforeDefer(): unknown;
  effectTargetAuthority?: EffectTarget['authorization']; journalPort?: JournalPort;
}>;
type AuthorizationArguments = Parameters<Gate['authorize']>;



const MAX_REVIEW_BYTES = INSTALLED_EFFECT_CHECKPOINT_LIMITS.maxWireBytes;
export const PAGE = 100;

const checkpointServiceFields = ['reviewers', 'hostKey', 'reviewReaders', 'checkpointTtlMs',
  'leaseMs', 'maxReviewBytes', 'resumeAfterAnswer', 'faultInjection', 'decide', 'answeringAuthorities'];
const combinedSourceCheckpointFields = ['reviewers', 'hostKey', 'reviewReaders', 'faultInjection', 'decide', 'answeringAuthorities'];

export function hasInstalledHostDecider(authorization: InstalledCheckpointAuthorization) {
  return 'decide' in authorization || 'answeringAuthorities' in authorization;
}

export function installedHostDeciderOptions(authorization: InstalledCheckpointAuthorization, reviewers: readonly string[]) {
  const {decide, answeringAuthorities, decisionTimeoutMs, maxInFlightDecisions, maxRetainedDecisions} = authorization;
  return Object.freeze({decide, answeringAuthorities: answeringAuthorities ?? reviewers,
    decisionTimeoutMs, decisionBudget: createAuthorizationDecisionBudget({maxInFlightDecisions, maxRetainedDecisions})});
}

export function hasInstalledCheckpointOptions(authorization: InstalledCheckpointAuthorization) {
  return 'effectRequiredClaims' in authorization || checkpointServiceFields.some(name => name in authorization);
}

export function hasInstalledCheckpointSettings(authorization: InstalledCheckpointAuthorization) {
  return 'sweepPage' in authorization || hasInstalledCheckpointOptions(authorization);
}

function refuseUnmigratedCheckpointProfile(reason: string): never {
  throw Object.assign(new Error('ClientExecutionProfileUnsupported: ' + reason),
    {code: 'ClientExecutionProfileUnsupported'});
}

export function selectInstalledCheckpointProfile(authorization: InstalledCheckpointAuthorization, model: object | undefined,
    {configuredSourceOnly, configuredEffectProfile, sourceFree, standardLocal, rejectCanonicalLegacyRoot}: Readonly<{
      configuredSourceOnly: boolean; configuredEffectProfile: boolean; sourceFree: boolean;
      standardLocal: boolean; rejectCanonicalLegacyRoot(): void;
    }>) {
  if (!hasInstalledCheckpointSettings(authorization)) return 'combined';
  if ('sweepPage' in authorization || 'effectRequiredClaims' in authorization && !configuredEffectProfile) {
    // Preserve the retained-root refusal before rejecting these retired settings.
    rejectCanonicalLegacyRoot();
    refuseUnmigratedCheckpointProfile('legacy settings');
  }
  if (configuredSourceOnly) {
    const usesExistingSourceRoute = !standardLocal && checkpointServiceFields.every(name =>
      !(name in authorization) || combinedSourceCheckpointFields.includes(name));
    if (authorization.hostKey === undefined && !usesExistingSourceRoute)
      refuseUnmigratedCheckpointProfile('unsigned Source checkpoint settings');
    return 'combined';
  }
  if (standardLocal) {
    return model === undefined ? 'combined-signed' : 'combined-model';
  }
  if (authorization.hostKey === undefined) {
    if (!configuredEffectProfile) refuseUnmigratedCheckpointProfile('unsigned checkpoint settings');
    return 'combined';
  }
  if (model !== undefined) return 'combined-model';
  if (configuredEffectProfile) return 'combined';
  const {accountConfig, accountConfiguration} = authorization;
  if (accountConfig != null) {
    if (hasInstalledHostDecider(authorization)) return 'combined-signed';
    if (!sourceFree) refuseUnmigratedCheckpointProfile('file Account preparation');
    // The submission gate reads the live Account and refuses Delegate before Run admission.
    return 'combined-file-signed';
  }
  if (typeof accountConfiguration !== 'string') refuseUnmigratedCheckpointProfile('missing inline Account');
  // The submission gate refuses Delegate before a Run is admitted.
  return 'combined-signed';
}

export function installedCheckpointLimits({checkpointTtlMs = 24 * 60 * 60 * 1000,
    leaseMs = 60_000, maxReviewBytes = MAX_REVIEW_BYTES, decisionTimeoutMs = 30_000,
    resumeAfterAnswer = true, observe, faultInjection}: InstalledCheckpointAuthorization) {
  if (!Number.isSafeInteger(checkpointTtlMs) || checkpointTtlMs < 1000 ||
      !Number.isSafeInteger(leaseMs) || leaseMs < 1000 ||
      !Number.isSafeInteger(maxReviewBytes) || maxReviewBytes < 1 ||
      maxReviewBytes > 1024 * 1024 ||
      !Number.isSafeInteger(decisionTimeoutMs) || decisionTimeoutMs < 1 ||
      typeof resumeAfterAnswer !== 'boolean' ||
      observe !== undefined && typeof observe !== 'function' ||
      faultInjection !== undefined && typeof faultInjection !== 'function') {
    fail('InvalidRemoteHostAuthorization');
  }
  return {checkpointTtlMs, leaseMs, maxReviewBytes, decisionTimeoutMs, resumeAfterAnswer};
}

type EffectAuthorizationOriginal = Readonly<{
  account: GateOptions;
  configurationCid: Gate['configurationCid'];
  authorityScopeCid: string;
  contractControl: ContractControl;
  journalPort: EffectAuthorizationJournal;
  holdEffectEvidence(attemptId: string, runDefinitionCid: string,
    review: ReturnType<ContractControl['admitRunEvidence']>, continuation: string): Promise<string>;
  binding: EffectCheckpointBinding;
  authorities: EffectAuthorities;
  effectClaims: readonly string[];
  checkpointTtlMs: number;
  maxReviewBytes: number;
  now(): number;
}>;

// The installed Host supplies its Journal and evidence custody to the
// standard Effect authorization gate.
export async function openInstalledEffectCheckpointAuthorization({
  account: common, configurationCid, authorityScopeCid, contractControl,
  journalPort, holdEffectEvidence, binding, authorities, effectClaims,
  checkpointTtlMs, maxReviewBytes, now,
}: EffectAuthorizationOriginal, {
  runId, runDefinitionCid, runDefinition, unitId, declaredResults, reviewWire,
  continuationWire, beforeDefer, targetReads, requestedStop,
  assertRequestedStopCurrent, projectReview,
}: Omit<EffectAuthorization, 'journalPort'>) {
  if (!IDENTIFIER.test(runId ?? '') || !IDENTIFIER.test(unitId ?? '') ||
      typeof beforeDefer !== 'function' ||
      typeof reviewWire !== 'string' ||
      typeof continuationWire !== 'string' ||
      !Array.isArray(declaredResults)) {
    fail('InvalidInstalledEffectContinuation');
  }
  if (requestedStop !== undefined &&
      (typeof assertRequestedStopCurrent !== 'function' ||
       typeof contractControl.requestedEffectStopLifetime !== 'function' ||
       typeof contractControl.sealRequestedEffectStop !== 'function')) {
    fail('RequestedEffectStopUnavailable');
  }
  const originalLifetime = runDefinition === undefined ? undefined :
    contractControl.runDefinitionLifetime(runDefinition, runDefinitionCid);
  const checkpointEnd = (created: number,
    stopLifetime: ReturnType<ContractControl['requestedEffectStopLifetime']> | undefined) => {
    let expires = created + checkpointTtlMs;
    for (const lifetime of [originalLifetime, stopLifetime]) {
      if (lifetime === undefined) continue;
      const start = Date.parse(lifetime.createdAt);
      const end = Date.parse(lifetime.validUntil);
      if (!Number.isFinite(start) || !Number.isFinite(end) || created < start) {
        fail('RequestedEffectStopLifetimeUnavailable');
      }
      // Common requires the Checkpoint end strictly inside the SAME Run's
      // exclusive deadline, even when a genuine Delegate creates the stop.
      expires = Math.min(expires, end - 1);
    }
    if (!Number.isFinite(expires) || expires <= created) {
      fail('RequestedEffectStopLifetimeUnavailable');
    }
    return expires;
  };
  declaredResults = Object.freeze([...declaredResults]);
  const reviewLimits = Object.freeze({...INSTALLED_EFFECT_CHECKPOINT_LIMITS,
    maxWireBytes: maxReviewBytes});
  const reviewPolicyCid = contentCid({version:
    'actql-remote-review-redaction/0.1', redacted: []});
  const originalReview = (subjectCid: string | undefined, claims: readonly string[]) => {
    if (typeof projectReview !== 'function') fail('OriginalEffectReviewUnavailable');
    const review = projectReview(Object.freeze({authorityScopeCid,
      approvalClaims: Object.freeze([...claims]),
      redactionPolicyCid: reviewPolicyCid}), reviewLimits);
    // Only the same runtime's already sealed value carries an evidence token.
    // Keep the policy comparison while borrowing its admitted original.
    if (!contractControl.effectCheckpointReviewMatches(review, subjectCid,
          authorityScopeCid, claims, reviewPolicyCid, reviewLimits)) {
      fail('EffectReviewProjectionMismatch');
    }
    return review;
  };
  const read = await createLocalAuthorizationGate(common);
  let commit: Gate | undefined;
  try {
    commit = await createLocalAuthorizationGate({...common,
      requiredClaims: effectClaims,
      deferral: {journal: journalPort as EffectJournalPort & Deferral['journal'], authorities, binding,
        async describe(view) {
          if (view.boundary !== 'effect_commit' &&
              view.subject.boundary !== 'effect_commit') {
            fail('InvalidEffectCheckpointBoundary');
          }
          await beforeDefer();
          const review = originalReview(view.subject.subject_cid,
            view.requiredClaims.includes('partial_application_accepted')
              ? ['effect_scope_approved', 'partial_application_accepted']
              : ['effect_scope_approved']);
          const continuationCid = await holdEffectEvidence(
            `effect-${runId}`, runDefinitionCid, review, continuationWire);
          const created = now();
          const expires = checkpointEnd(created, requestedStop === undefined
            ? undefined : contractControl.requestedEffectStopLifetime(requestedStop));
          return {priorStatus: 'running', declaredResults, body: {
            checkpoint_id: `${runId}-effect-commit`, run_id: runId,
            run_definition_cid: runDefinitionCid,
            continuation_state_cid: continuationCid,
            subject: {kind: 'run_unit', run_id: runId, unit_id: unitId,
              continuation: 'resume_unit'},
            required_artifact: {artifact_cid: view.subject.subject_cid},
            review_projection_cid: review.identity,
            human_summary: 'Approve the complete Effect Set',
            created_at: new Date(created).toISOString(),
            expires_at: new Date(expires).toISOString(),
          }};
        },
      }});
    if (read.configurationCid !== configurationCid ||
        commit!.configurationCid !== configurationCid) {
      fail('EffectCheckpointConfigurationChanged');
    }
    const stopLimits = Object.freeze({...INSTALLED_EFFECT_CHECKPOINT_LIMITS,
      maxWireBytes: maxReviewBytes});
    const stopCurrent = () => {
      if (requestedStop === undefined) fail('RequestedEffectStopUnavailable');
      assertRequestedStopCurrent!();
      read.assertConfigurationCurrent();
      commit!.assertConfigurationCurrent();
    };
    // Project the existing journal's admitted body, not caller-supplied
    // approval DATA. Common rechecks its original Run/Preview/intent and
    // canonical checkpoint CID before an ownership admission is returned.
    const checkedStopView = (resumption: Resumption, subjectCid: string | undefined) => {
      if (journalPort.admitResume === undefined || journalPort.inspect === undefined) fail('ResumeJournalUnavailable');
      const held = resumption?.claim as (Parameters<Journal['admitResume']>[0] &
        Readonly<{claim?: Parameters<Journal['admitResume']>[0]; checkpointCid?: string}>) | undefined;
      const claim = held?.claim ?? held;
      const admitted = journalPort.admitResume(claim!,
        {checkpointCid: held?.checkpointCid});
      const view = journalPort.inspect(admitted.checkpointCid);
      if (view?.reasonCode !== 'user_requested_stop') return undefined;
      stopCurrent();
      if (view.runId !== runId || view.runDefinitionCid !== runDefinitionCid ||
          view.subject.kind !== 'run_unit' || view.subject.unit_id !== unitId ||
          view.requiredArtifact.cid !== subjectCid ||
          view.continuationStateCid !== `sha256:${hex(continuationWire)}`) {
        fail('RequestedEffectStopBindingChanged');
      }
      const sealed = JSON.parse(contractControl.sealRequestedEffectStop(
        requestedStop, JSON.stringify({
          version: 'actql-execution-checkpoint/0.1',
          checkpoint_id: view.checkpointId, run_id: view.runId,
          run_definition_cid: view.runDefinitionCid,
          continuation_state_cid: view.continuationStateCid,
          subject: view.subject, phase: view.phase, kind: view.kind,
          required_artifact: {artifact_type: view.requiredArtifact.type,
            artifact_cid: view.requiredArtifact.cid},
          requirements: view.requirements,
          review_projection_cid: view.reviewProjectionCid,
          reason_code: view.reasonCode, human_summary: view.humanSummary,
          created_at: view.createdAt, expires_at: view.expiresAt,
        }), continuationWire, stopLimits));
      if (sealed.checkpoint_cid !== view.checkpointCid) {
        fail('RequestedEffectStopBindingChanged');
      }
      stopCurrent();
      return view;
    };
    const requestStop = async (decision: Decision, options: NonNullable<AuthorizationArguments[2]>) => {
      stopCurrent();
      options.signal?.throwIfAborted();
      await beforeDefer();
      stopCurrent();
      const review = originalReview(decision.subjectCid, ['effect_scope_approved']);
      const continuationCid = await holdEffectEvidence(
        `effect-${runId}`, runDefinitionCid, review, continuationWire);
      stopCurrent();
      options.signal?.throwIfAborted();
      const lifetime = contractControl.requestedEffectStopLifetime(requestedStop);
      const created = now();
      const expires = checkpointEnd(created, lifetime);
      const body = {version: 'actql-execution-checkpoint/0.1',
          checkpoint_id: `${runId}-effect-commit`, run_id: runId,
          run_definition_cid: runDefinitionCid,
          continuation_state_cid: continuationCid,
          subject: {kind: 'run_unit', run_id: runId, unit_id: unitId,
            continuation: 'resume_unit'}, phase: 'commit', kind: 'effect_set',
          required_artifact: {artifact_type: 'effect_set_preview',
            artifact_cid: decision.subjectCid},
          requirements: ['effect_scope_approved'],
          review_projection_cid: review.identity, reason_code: 'user_requested_stop',
          human_summary: 'Review the requested first Effect Set',
          created_at: new Date(created).toISOString(),
          expires_at: new Date(expires).toISOString(),
        };
      const wire = contractControl.sealRequestedEffectStop(requestedStop,
        JSON.stringify(body), continuationWire, stopLimits);
      stopCurrent();
      // The Journal's existing entry accepts a body, not a sealed artifact.
      // Both existing Common readers must name the same exact artifact;
      // an uncertain/mismatched commit never becomes a returned wait.
      const persisted = await journalPort.persistCheckpoint({body,
        priorStatus: 'running', declaredResults, authorities, binding,
        decisionSubjectCid: contractControl.requestedEffectStopIntentCid(requestedStop),
        requestedClaims: [], configurationCid: commit!.configurationCid});
      if (persisted.checkpointCid !== JSON.parse(wire).checkpoint_cid) {
        fail('RequestedEffectStopCommitMismatch');
      }
      return Object.freeze({boundary: 'effect_commit', action: 'waiting',
        reason: 'user_requested_stop', checkpoint: Object.freeze(persisted)});
    };
    const scopes = [read, commit].map(owner => ({owner, closeAttempted: false,
      released: false}));
    const cleanupPending = () => scopes.some(scope => !scope.released);
    const close = () => {
      let failure;
      for (const scope of scopes) {
        if (scope.released) continue;
        try {
          const recover = scope.closeAttempted;
          scope.closeAttempted = true;
          const result = recover ? scope.owner.cleanup() : scope.owner.close();
          scope.released = result !== false && scope.owner.cleanupPending() === false;
        } catch (error) { failure ??= error; }
      }
      if (failure !== undefined) throw failure;
      return !cleanupPending();
    };
    return Object.freeze({
      async authorize(boundary: AuthorizationArguments[0], scope: AuthorizationArguments[1], options: NonNullable<AuthorizationArguments[2]> = {}) {
        if (boundary === 'acquisition' && targetReads !== undefined) {
          return targetReads.authorize(scope, options);
        }
        const decision = await (boundary === 'effect_commit' ? commit! : read)
          .authorize(boundary, scope, options);
        // A genuine delegated Checkpoint already stops this exact Preview.
        // Neither an Account Allow nor an immediate Host permit discharges
        // the independent user-requested restriction.
        return boundary === 'effect_commit' && requestedStop !== undefined &&
          decision.action === 'dispatch' ? requestStop(decision, options) : decision;
      },
      async resume(boundary: ResumeArguments[0], scope: ResumeArguments[1], options: NonNullable<ResumeArguments[2]> = {}) {
        const view = checkedStopView(options.resumption, options.subjectCid);
        if (view === undefined) return commit!.resume(boundary, scope, options);
        if (boundary !== 'effect_commit') fail('RequestedEffectStopBindingChanged');
        // This approval releases only the continuation restriction. Current
        // Delegate still needs a genuine current Host answer; these review
        // claims must never be supplied to executionAuthorizationAnswer.
        const decision = await commit!.authorize(boundary, scope,
          {...options, allowDeferral: false});
        checkedStopView(options.resumption, options.subjectCid);
        return decision;
      },
      continuationAdmission(resumption: Resumption, subjectCid?: string) {
        if (checkedStopView(resumption, subjectCid) === undefined) return undefined;
        const owned = admitResumedDispatch(journalPort, resumption,
          {configurationCid: commit!.configurationCid, approvalClaims: false});
        if (owned.detail !== undefined) fail(owned.detail, owned.error);
        stopCurrent();
        return owned.admission;
      },
      assertCurrent() {
        read.assertConfigurationCurrent();
        commit!.assertConfigurationCurrent();
      },
      close, cleanup: close, cleanupPending,
    });
  } catch (error) {
    read.close();
    commit?.close();
    throw error;
  }
}

type EffectTargetAuthorizationOwner = Readonly<{
  authorityScopeCid: string; ownerPrincipal: string;
  accountConstruction?: GateOptions['accountConstruction'];
  authorization: Pick<GateOptions, 'accountConfiguration' | 'context'>; currentGate: Gate;
  decisionOptions: Pick<GateOptions, 'decisionBudget' | 'decisionTimeoutMs'>;
  decide?: InstalledCheckpointAuthorization['decide']; answeringAuthorities?: InstalledCheckpointAuthorization['answeringAuthorities'];
  authorities: EffectAuthorities; binding: EffectCheckpointBinding; journalPort: EffectAuthorizationJournal;
  checkpointTtlMs: number; maxReviewBytes: number; now(): number;
  runValidUntil?: string;
  hold(runId: string, definition: string, review: string, continuation: string): PromiseLike<readonly string[]>;
}>;

// Both installed callers use the same Acquisition decision and the same
// retained Review. The journal owner supplies the evidence and atomic Write.
export async function openEffectTargetAuthorization({
  authorityScopeCid, ownerPrincipal, accountConstruction, authorization, currentGate,
  decisionOptions, decide, answeringAuthorities, authorities, binding, journalPort,
  checkpointTtlMs, maxReviewBytes, now, runValidUntil, hold,
}: EffectTargetAuthorizationOwner, {
  runId, runDefinitionCid, unitId, inventoryCid, target, declaredResults, continuation, beforeDefer,
}: Omit<TargetAuthorization, 'journalPort' | 'effectTargetAuthority'>) {
  if (!IDENTIFIER.test(runId ?? '') ||
      !IDENTIFIER.test(unitId ?? '') || typeof runDefinitionCid !== 'string' ||
      typeof inventoryCid !== 'string' || typeof continuation !== 'function' ||
      typeof beforeDefer !== 'function' || !Array.isArray(declaredResults) ||
      !Number.isSafeInteger(target?.index) || target.index < 0 ||
      target.index >= 1000 || target.readTuple?.operation !== 'read' ||
      !Array.isArray(target.physicalBindings) || target.physicalBindings.length === 0) {
    fail('InvalidEffectTargetContinuation');
  }
  target = JSON.parse(canonicalValueJson(target, {dataKeys: true}));
  const scope = effectTargetReadScope({runDefinitionCid, unitId,
    authorityScopeCid, principalId: ownerPrincipal, inventoryCid, target});
  // Bind the exact provider data retained and shown for this approval.
  const scopeCid = `sha256:${hex(canonicalValueJson(scope, {dataKeys: true}))}`;
  const read = await createLocalAuthorizationGate({accountConstruction,
    accountConfiguration: authorization.accountConfiguration,
    context: authorization.context, ...decisionOptions, decide,
    answeringAuthorities: answeringAuthorities ?? authorities.map(item => item.reviewerId),
    deferral: {journal: journalPort as JournalPort & Deferral['journal'], authorities, binding,
      async describe(view) {
        if (view.boundary !== 'acquisition' || view.subject.subject_cid !== scopeCid) {
          fail('InvalidEffectTargetCheckpointBoundary');
        }
        await beforeDefer();
        const wire = await continuation();
        if (typeof wire !== 'string') fail('InvalidEffectTargetContinuation');
        const reviewWire = canonicalValueJson({scope,
          configuration_cid: currentGate.configurationCid,
          context_cid: currentGate.contextCid}, {dataKeys: true});
        if (Buffer.byteLength(reviewWire) > maxReviewBytes) fail('CheckpointReviewTooLarge');
        const refs = await hold(runId, runDefinitionCid, reviewWire, wire);
        const created = now();
        const expires = runValidUntil === undefined ? created + checkpointTtlMs
          : Math.min(created + checkpointTtlMs, Date.parse(runValidUntil) - 1);
        if (!Number.isFinite(expires) || expires <= created) fail('RequestedEffectStopLifetimeUnavailable');
        const checkpoint = await loadCheckpointRuntime();
        return {priorStatus: 'running', declaredResults: [...declaredResults], body: {
          checkpoint_id: checkpoint.effectTargetReadCheckpointId(runId, target.index),
          run_id: runId, run_definition_cid: runDefinitionCid,
          continuation_state_cid: refs[1],
          subject: {kind: 'run_unit', run_id: runId, unit_id: unitId,
            continuation: 'resume_unit'},
          kind: 'read_access',
          required_artifact: {artifact_type: 'read_scope', artifact_cid: scopeCid},
          review_projection_cid: refs[0],
          human_summary: `Read Effect target ${target.readTuple.resource} for Run ${runId}`,
          created_at: new Date(created).toISOString(),
          expires_at: new Date(expires).toISOString(),
        }};
      },
    }});
  if (read.configurationCid !== currentGate.configurationCid ||
      read.contextCid !== currentGate.contextCid) {
    read.close();
    fail('EffectTargetCheckpointConfigurationChanged');
  }
  return Object.freeze({scopeCid, configurationCid: read.configurationCid,
    contextCid: read.contextCid,
    assertCurrent: () => read.assertConfigurationCurrent(),
    authorize: (options?: Parameters<Gate['authorize']>[2]) => read.authorize('acquisition', target.readTuple,
      {...options, subjectCid: scopeCid}),
    resume: (options?: Parameters<Gate['resume']>[2]) => read.resume('acquisition', target.readTuple,
      {...options, subjectCid: scopeCid}),
    current: (options?: Parameters<Gate['authorize']>[2]) => currentGate.authorize('acquisition', target.readTuple,
      {...options, subjectCid: scopeCid}),
    close: () => read.close(),
    cleanup: () => read.cleanup(),
    cleanupPending: () => read.cleanupPending(),
  });
}

type CheckpointSourceOptions = Pick<Installation, 'source' | 'sources' |
  'sourceInventory' | 'effectTarget' | 'effectTargets'>;
type CheckpointSubject = Pick<Installation, 'ownerPrincipal' | 'siteKey' | 'realizationKey' |
  'environmentCid' | 'authorityScopeCid'>;
type AccountDecision = Pick<GateOptions, 'accountConfig' | 'accountConfiguration' |
  'accountConstruction'>;
type CheckpointBindings = CheckpointSourceOptions & CheckpointSubject & AccountDecision & Readonly<{
  decisionOptions: Pick<GateOptions, 'decisionBudget' | 'decisionTimeoutMs'>;
  installedSources: SourceSlot[];
  installedEffectTargets: ReturnType<typeof captureEffectTargets>;
}>;

export function admitCheckpointSourceOptions({source, sources, sourceInventory, effectTarget, effectTargets}:
    CheckpointSourceOptions) {
  // Admit the whole original range. The normal caller prepared its native
  // inventory on the SAME initial Source material before Source completion.
  if (sources !== undefined && (source !== undefined ||
      !Array.isArray(sources) || sources.length < 1 ||
      sources.some(item => typeof item?.sourceRef !== 'string' ||
        item.sourceRef.length === 0) ||
      new Set(sources.map(item => item.sourceRef)).size !== sources.length)) {
    fail('InvalidRemoteHostSources');
  }
  if (sourceInventory !== undefined && (sources !== sourceInventory.sources ||
      sourceInventory.installedSources.length !== sources.length ||
      sourceInventory.bindings.length !== sources.length ||
      sourceInventory.installedSources.some((item, index) => item.configuration !== sources[index]))) {
    fail('InvalidRemoteHostSources');
  }
  if (effectTargets !== undefined && effectTarget !== undefined) {
    fail('InvalidRemoteHostEffectTargets');
  }
  // Snapshot every plural account and context before installation awaits.
  return effectTargets === undefined ? [] : captureEffectTargets(effectTargets);
}

export async function observeCheckpointBindings({
  ownerPrincipal, siteKey, realizationKey, environmentCid, authorityScopeCid,
  accountConfig, accountConfiguration, accountConstruction,
  source, sources, sourceInventory, effectTarget, effectTargets,
  decisionOptions, installedSources, installedEffectTargets,
}: CheckpointBindings) {
  // The current trusted authorization context: principal, account and the
  // admitted configuration identity. A resume under another one fails
  // revalidation before any protected work.
  const gate = await createLocalAuthorizationGate({accountConfig, accountConstruction,
    accountConfiguration, principal: ownerPrincipal, ...decisionOptions});
  let effectTargetGate: Gate | undefined;
  try {
    // The source's read decision uses the source installation's own account
    // configuration and context (the same one its adapter rechecks before
    // provider I/O). Without a decision function or deferral a delegated read
    // is unsupported here, so this gate is also the current-authority check.
    let sourceIndex = 0;
    for (const installed of sources ?? (source === undefined ? [] : [source])) {
      // Preserve the singular installation owner's original validation and
      // journal-custody ordering. The new plural inventory is copied once.
      const context = sources === undefined ? undefined : installed.context;
      const configuration = sourceInventory !== undefined || sources === undefined ? installed : Object.freeze({
        sourceRef: installed.sourceRef,
        accountConfiguration: installed.accountConfiguration,
        ...(context === undefined ? {} : {context: Object.freeze({...context})}),
      });
      const entry: SourceSlot = sourceInventory === undefined ? {configuration}
        : installedSources[sourceIndex++];
      if (sourceInventory === undefined) installedSources.push(entry);
      entry.gate = await createLocalAuthorizationGate({accountConstruction,
          accountConfiguration: configuration.accountConfiguration,
          context: configuration.context, ...decisionOptions});
    }
    const sourceGate = sources === undefined ? installedSources[0]?.gate
      : undefined;
    if (effectTarget !== undefined) effectTarget = Object.freeze({
      accountConfiguration: effectTarget.accountConfiguration,
      context: Object.freeze({...effectTarget.context}) as GateOptions['context'],
    });
    effectTargetGate = effectTarget === undefined ? undefined :
      await createLocalAuthorizationGate({accountConstruction,
        accountConfiguration: effectTarget.accountConfiguration,
        context: effectTarget.context, ...decisionOptions});
    for (const installed of installedEffectTargets) {
      installed.gate = await createLocalAuthorizationGate({accountConstruction,
        accountConfiguration: installed.configuration.accountConfiguration,
        context: installed.configuration.context, ...decisionOptions});
    }
    const sourceBindings: SourceBinding[] = sourceInventory?.bindings ?? [];
    if (sources !== undefined) {
      for (let index = 0; index < installedSources.length; index++) {
        const {configuration, gate: read} = installedSources[index] as SourceSlot & {gate: Gate};
        const row = sourceInventory === undefined ? {source_ref: configuration.sourceRef} : sourceBindings[index];
        // Actual admitted Account identities fit their existing CID codec.
        // Refuse an incompatible producer; never truncate or invent a binding.
        if (sourceInventory !== undefined &&
            ((read.configurationCid !== undefined && !/^sha256:[0-9a-f]{64}$/u.test(read.configurationCid)) ||
            !/^sha256:[0-9a-f]{64}$/u.test(read.contextCid))) fail('InvalidRemoteHostSources');
        row.configuration_cid = read.configurationCid ?? null;
        row.context_cid = read.contextCid;
        if (sourceInventory === undefined) sourceBindings.push(row);
      }
      sourceBindings.sort((left, right) => left.source_ref! < right.source_ref! ? -1 : 1);
    }
    const binding = Object.freeze({
      authorizationContextCid: contentCid({principal: ownerPrincipal,
        account_id: gate.accountId ?? null,
        configuration_cid: gate.configurationCid ?? 'missing',
        // A changed source configuration also revalidates held requests.
        source_configuration_cid: sourceGate?.configurationCid ?? null,
        ...(effectTargetGate === undefined ? {} : {effect_target_authorization_binding: {
          configuration_cid: effectTargetGate.configurationCid ?? null,
          context_cid: effectTargetGate.contextCid,
        }}),
        ...(effectTargets === undefined ? {} : {effect_target_authorization_bindings:
          installedEffectTargets.flatMap(({mappings, gate: read}) =>
            mappings.map(({mappingRef, mappingCid}) => ({mapping_ref: mappingRef,
              mapping_cid: mappingCid,
              configuration_cid: read!.configurationCid ?? null,
              context_cid: read!.contextCid})))
            .sort((left, right) => left.mapping_ref < right.mapping_ref ? -1
              : left.mapping_ref > right.mapping_ref ? 1 : 0)}),
        ...(sources === undefined ? {} : {source_authorization_bindings: sourceBindings}),
      }),
      environmentBindingCid: contentCid({version:
        'actql-remote-run-acceptance-environment/0.1', site_key: siteKey,
      realization_key: realizationKey, environment_cid: environmentCid,
      authority_scope_cid: authorityScopeCid}),
    });
    return {gate, effectTargetGate, target: effectTarget, binding};
  } catch (cause) {
    effectTargetGate?.close();
    gate.close();
    throw cause;
  }
}

export function checkpointSigner(hostKey: InstalledCheckpointAuthorization['hostKey']) {
  if (!IDENTIFIER.test(hostKey?.keyId ?? '')) fail('InvalidRemoteHostKey');
  const {keyId, privateKey} = hostKey!;
  const key = createPrivateKey(privateKey);
  return (preimage: string) => ({hostKeyId: keyId,
    signature: sign(null, Buffer.from(preimage, 'utf8'), key).toString('base64')});
}

type TrustedReviewers = ReturnType<typeof trustedReviewers>;
type CheckpointSigning = Readonly<{trusted: TrustedReviewers; attest: ReturnType<typeof checkpointSigner>}>;
type ReviewerKey = NonNullable<ReturnType<TrustedReviewers['get']>>['publicKey'];
export function verifyCheckpointSignature(key: ReviewerKey, preimage: string, signature: string) {
  return verify(null, Buffer.from(preimage, 'utf8'), key, Buffer.from(signature, 'base64'));
}

export function signedCheckpointProofs({trusted, attest}: CheckpointSigning, principal: string,
    configurationCid?: Gate['configurationCid']) {
  const policy_cid = configurationCid ?? contentCid({configuration: 'missing'});
  return {
    attest,
    selectReviewer(keyId: string) {
      const reviewer = trusted.get(keyId);
      if (reviewer?.principalId !== principal) return undefined;
      return {registration: {key_id: keyId, reviewer_id: reviewer.reviewerId}, policy_cid};
    },
    verify(keyId: string, preimage: string, signature: string) {
      const reviewer = trusted.get(keyId);
      return reviewer !== undefined && verifyCheckpointSignature(reviewer.publicKey, preimage, signature);
    },
  };
}

type CombinedEffectDecisionOptions = CheckpointSubject & CheckpointSourceOptions &
  Readonly<{authorization: InstalledCheckpointAuthorization; decider?: ReturnType<typeof installedHostDeciderOptions>}>;
type CombinedEffectDecision = Readonly<{
  binding: EffectCheckpointBinding;
  configurationCid: Gate['configurationCid'];
  assertCurrent(): unknown;
  authorizeLocalSigning(resource: string, subjectCid: string, signal?: AbortSignal): Promise<() => void>;
  openTargetRead(input: TargetAuthorization, journalPort: EffectAuthorizationJournal,
    hold: EffectTargetAuthorizationOwner['hold'], runValidUntil: string): ReturnType<typeof openEffectTargetAuthorization>;
  openSourceRead(input: ComputationSourceAuthorization, journalPort: EffectAuthorizationJournal,
    hold: EffectTargetAuthorizationOwner['hold'], runValidUntil: string): ReturnType<typeof openComputationSourceAuthorization>;
}>;

// An immediate Effect and a Checkpoint may use the same live Account and
// Target gates. Only the Checkpoint answer scope lends signing operations.
export function withCombinedCheckpointDecision<Value extends SynchronousRuntimeData>(
    options: CombinedEffectDecisionOptions, signing: CheckpointSigning, principal: string,
    use: (authority: CombinedEffectDecision & ReturnType<typeof signedCheckpointProofs>) => Value | PromiseLike<Value>) {
  return withCombinedEffectDecision(options, signing.trusted, authority =>
    use({...authority, ...signedCheckpointProofs(signing, principal, authority.configurationCid)}));
}

export async function withCombinedEffectDecision<Value extends SynchronousRuntimeData>(
    options: CombinedEffectDecisionOptions, trusted: TrustedReviewers | undefined,
    use: (authority: CombinedEffectDecision) => Value | PromiseLike<Value>): Promise<Value> {
  const {decisionTimeoutMs = 30_000, maxInFlightDecisions, maxRetainedDecisions,
    accountConfig, accountConfiguration, accountConstruction} = options.authorization;
  const installedEffectTargets = admitCheckpointSourceOptions(options);
  const installedSources: SourceSlot[] = [];
  // Keep the adopted Source custody untouched. An answer only needs the
  // same immutable configurations used to derive the original binding.
  const decisionBudget = options.decider?.decisionBudget ??
    createAuthorizationDecisionBudget({maxInFlightDecisions, maxRetainedDecisions});
  let authority: Awaited<ReturnType<typeof observeCheckpointBindings>> | undefined;
  try {
    authority = await observeCheckpointBindings({...options, sourceInventory: undefined,
      accountConfig, accountConfiguration, accountConstruction,
      decisionOptions: {decisionBudget, decisionTimeoutMs}, installedSources, installedEffectTargets});
    const {gate, binding, effectTargetGate, target} = authority;
    const installedSource = createCheckpointSourceSelection({sources: options.sources,
      installedSources: installedSources as (SourceSlot & {gate: Gate})[]});
    return await use({binding, configurationCid: gate.configurationCid, assertCurrent: gate.assertConfigurationCurrent,
      authorizeLocalSigning: (resource, subjectCid, signal) =>
        authorizeLocalCheckpointSigning(gate, options.siteKey, resource, subjectCid, signal),
      openSourceRead(input, journalPort, hold, runValidUntil) {
        const {decide, answeringAuthorities} = options.authorization;
        const {checkpointTtlMs, maxReviewBytes} = installedCheckpointLimits(options.authorization);
        const authorities = [...(trusted?.values() ?? [])].map(({keyId, reviewerId}) => ({keyId, reviewerId}));
        return openComputationSourceAuthorization({installedSource, createLocalAuthorizationGate,
          journalPort, hold, runValidUntil, authorityScopeCid: options.authorityScopeCid,
          ownerPrincipal: options.ownerPrincipal, accountConstruction,
          decisionOptions: {decisionBudget, decisionTimeoutMs}, decide: options.decider?.decide ?? decide,
          answeringAuthorities: options.decider?.answeringAuthorities ?? answeringAuthorities,
          authorities, binding, checkpointTtlMs, maxReviewBytes, now: Date.now}, input);
      },
      openTargetRead(input, journalPort, hold, runValidUntil) {
        const selected = options.effectTargets === undefined
          ? input.effectTargetAuthority === undefined && target !== undefined && effectTargetGate !== undefined
            ? {configuration: target, gate: effectTargetGate} : undefined
          : installedEffectTargets.find(item => item.authority === input.effectTargetAuthority);
        if (selected?.gate === undefined) fail('InvalidEffectTargetContinuation');
        const {decide, answeringAuthorities} = options.authorization;
        const {checkpointTtlMs, maxReviewBytes} = installedCheckpointLimits(options.authorization);
        const authorities = [...(trusted?.values() ?? [])].map(({keyId, reviewerId}) => ({keyId, reviewerId}));
        return openEffectTargetAuthorization({authorityScopeCid: options.authorityScopeCid,
          ownerPrincipal: options.ownerPrincipal, accountConstruction,
          authorization: selected.configuration, currentGate: selected.gate, decisionOptions: {decisionBudget, decisionTimeoutMs},
          decide: options.decider?.decide ?? decide,
          answeringAuthorities: options.decider?.answeringAuthorities ?? answeringAuthorities,
          authorities, binding, journalPort,
          checkpointTtlMs, maxReviewBytes, now: Date.now, runValidUntil, hold}, input);
      }});
  } finally {
    authority?.gate.close();
    authority?.effectTargetGate?.close();
    for (const source of installedSources) source.gate?.close();
    for (const target of installedEffectTargets) target.gate?.close();
    if (options.decider === undefined) decisionBudget.close();
  }
}

export function admitInstalledCheckpointSettings(authorization: InstalledCheckpointAuthorization, ownerPrincipal: string) {
  const {reviewers, reviewReaders, hostKey, effectRequiredClaims, sweepPage = PAGE} = authorization;
  const trusted = trustedReviewers(reviewers);
  const effectClaims = installedEffectApprovalClaims(effectRequiredClaims);
  const roles = checkpointRoles(ownerPrincipal, trusted, reviewReaders);
  const attest = checkpointSigner(hostKey);
  const limits = installedCheckpointLimits(authorization);
  if (!Number.isSafeInteger(sweepPage) || sweepPage < 1 || sweepPage > 1000) {
    fail('InvalidRemoteHostAuthorization');
  }
  return {trusted, effectClaims, roles, attest, limits, sweepPage};
}
