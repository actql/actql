// Standalone Checkpoint setup retained for comparisons with the combined Host.
import {randomUUID} from 'node:crypto';
import {mkdir} from 'node:fs/promises';
import {join} from 'node:path';
import {ExecutionAuthorizationError, createAuthorizationDecisionBudget} from '../../host-common/authorization-gate.mjs';
import {diagnosticObserver} from '../../host-common/diagnostic-observer.mjs';
import {recordCheckpointApproval} from '../../host-common/checkpoint-approval.mjs';
import {contentCid, createLocalAuthorizationGate} from '../local-account-config.mjs';
import {openNodeEvidenceKey} from '../local-continuation-evidence.mjs';
import {openContinuationEvidence} from './retired-continuation-evidence.fixture.mjs';
import {openSqliteCheckpointJournal} from '../sqlite-checkpoint-journal.mjs';
import {loadCheckpointRuntime} from '../checkpoint-runtime.mjs';
import {createCheckpointModelCustody} from '../client-checkpoint-model-custody.mjs';
import {installedModelCheckpointDeferral, openInstalledModelAuthorization} from '../client-checkpoint-model-authorization.mjs';
import {createHeldCheckpointDeferrals} from '../client-checkpoint-held-deferral.mjs';
import {createCheckpointHeldIndex, createCheckpointHeldRecovery} from '../client-checkpoint-held-recovery.mjs';
import {retainInstalledHostInitializationFailure} from '../installed-host-cleanup.mjs';
import {EFFECT_TARGET_CONTINUATION} from '../effect-target-read-inventory.mjs';
import {acquisitionsOf, capturedValueCid, capturedValueWire, coded, fail, hex, IDENTIFIER,
  occurrenceIdentity, occurrenceKey, pluralCapture} from '../client-checkpoint-admission-inputs.mjs';
import {authorizeLocalCheckpointSigning, MODEL_CHECKPOINT_STORAGE} from '../client-checkpoint-review.mjs';
import {canonicalJson as canonicalValueJson} from '../../../packages/sdk/host-port.mjs';
import {validCheckpointLookup} from '../../../packages/client-wire/index.mjs';
import {INSTALLED_EFFECT_CHECKPOINT_LIMITS} from '../../host-common/installed-checkpoint-codec-limits.mjs';
import {modelCheckpointMetadata} from '../model-checkpoint-metadata.mjs';
import {createCheckpointSourceSelection, openComputationSourceAuthorization} from '../client-checkpoint-computation-source.mjs';
import type {ComputationSourceAuthorization} from '../client-checkpoint-computation-source.mjs';
import type {runtimeCore} from '../../host-common/runtime-core.mjs';
import type {CapturedOccurrence, SourceCapture} from '../client-checkpoint-admission-inputs.mjs';
import type {CapturedRequest} from '../client-checkpoint-held-deferral.mjs';
import {PAGE, hasInstalledCheckpointSettings, openInstalledEffectCheckpointAuthorization,
  openEffectTargetAuthorization, admitCheckpointSourceOptions, observeCheckpointBindings,
  verifyCheckpointSignature, admitInstalledCheckpointSettings} from '../client-checkpoints.mjs';
import type {Gate, Deferral, Decision, SourceConfiguration, SourceSlot, SourceInventory,
  CheckpointSourceOptions, CheckpointSubject, InstalledCheckpointAuthorization, EffectAuthorization,
  TargetAuthorization, EffectAuthorizationJournal} from '../client-checkpoints.mjs';

type Journal = ReturnType<typeof openSqliteCheckpointJournal>;
type JournalOptions = NonNullable<Parameters<typeof openSqliteCheckpointJournal>[1]>;
type ContentEvidence = Readonly<{storeAuthorityCid: string; runtime?: unknown;
  assertCurrent?(): unknown; rootAdmission?: 'new' | 'current'; hasSuppliedResultKey?: boolean}>;
type Installation = CheckpointSourceOptions & CheckpointSubject & Readonly<{
  root: string; namespaceId: string; contractControl: ReturnType<typeof runtimeCore>['publicationControl'];
  authorization?: InstalledCheckpointAuthorization | null;
  contentEvidence?(): ContentEvidence | PromiseLike<ContentEvidence>;
  modelResumeVerifier?: JournalOptions['modelResumeVerifier']; now?(): number;
}>;
type Evidence = ReturnType<typeof openContinuationEvidence>;
type CleanupHandle = Awaited<ReturnType<typeof retainInstalledHostInitializationFailure>>['cleanupHandle'];
type AcceptanceResult = Readonly<{kind: 'dispatch' | 'run_created'; held?: never} | {
  kind: 'held'; held: ReturnType<ReturnType<typeof createCheckpointHeldRecovery>['held']>;
}>;
type AcceptanceInput = Readonly<{
  requested: Readonly<{logicalRequestScopeCid: string; intentFingerprintCid: string}>;
  captured: CapturedRequest; signal?: AbortSignal;
}>;
type Fault = Readonly<{code?: string; message?: string}> | null | undefined;
type HeldSourceRequest = Parameters<ReturnType<typeof createHeldCheckpointDeferrals>['readDeferralFor']>[0];
type ReadDecisionInput = Omit<HeldSourceRequest, 'answering'> & Readonly<{signal?: AbortSignal}>;
type HostProbe = Readonly<{state: 'absent'} |
  {state: 'abandoned' | 'cancelled' | 'unstarted'; runId?: string} |
  {state: 'started' | 'terminal'; runId: string; status: string}>;
type ResumeInput = Readonly<{captured: CapturedRequest;
  step(name: string, detail: unknown): Promise<void>;
  renew(): void; preparationCancelled(): boolean; beforePhysicalStart(): void; started(runId: string): void;
}>;
type HostSweep = Readonly<{drain?(): unknown; sweep(): boolean | PromiseLike<boolean>}>;
type HostPort = Readonly<{
  inspect(captured: CapturedRequest): PromiseLike<HostProbe>;
  cancelRun(captured: CapturedRequest): unknown; abandon(captured: CapturedRequest): unknown;
  observe(input: Readonly<{captured: CapturedRequest; runId: string}>): string | PromiseLike<string>;
  resume(input: ResumeInput): PromiseLike<'started' | 'not_started' | Readonly<{refused: unknown}>>;
  models?: HostSweep; effects?: HostSweep;
}>;
type ReadApproval = ReturnType<ReturnType<typeof createCheckpointHeldRecovery>['admittedRead']>;
type CheckpointView = NonNullable<ReturnType<Journal['inspect']>>;
type SavedTarget = Readonly<Record<string, unknown> & {
  version?: string; run_definition_cid: string; unit_id?: string;
}>;

// Account admission and signed Checkpoint continuation are distinct Host
// capabilities. An omitted signer configuration does not make an admitted
// Account invalid; any explicitly selected Checkpoint option still takes the
// existing complete validation/installation path below.
export async function installHostRunAcceptance(options: Installation) {
  const {authorization = {}, ownerPrincipal, authorityScopeCid, namespaceId,
    siteKey, realizationKey} = options;
  if (authorization === null || typeof authorization !== 'object' ||
      Array.isArray(authorization) ||
      hasInstalledCheckpointSettings(authorization)) {
    const checkpoints = await installRemoteCheckpoints({...options, authorization});
    if (checkpoints === undefined) fail('InvalidRemoteHostAuthorization');
    return Object.freeze({checkpoints, runAcceptance: checkpoints});
  }
  // Diagnostics are shared with ordinary Host dispatch. A valid observer is
  // not selection of a signer, but its existing type rule still applies.
  if (authorization.observe !== undefined &&
      typeof authorization.observe !== 'function') {
    fail('InvalidRemoteHostAuthorization');
  }
  const {accountConfig, accountConfiguration, accountConstruction, decisionTimeoutMs = 30_000,
    maxInFlightDecisions = 16, maxRetainedDecisions = 1024} = authorization;
  const decisionBudget = createAuthorizationDecisionBudget({
    maxInFlightDecisions, maxRetainedDecisions});
  let gate: Gate;
  try {
    gate = await createLocalAuthorizationGate({accountConfig, accountConstruction,
      accountConfiguration, principal: ownerPrincipal, decisionTimeoutMs,
      decisionBudget});
  } catch (cause) {
    decisionBudget.close();
    throw cause;
  }
  const tuple = Object.freeze({connection: siteKey, resource: realizationKey,
    operation: 'write'});
  let stopped = false;
  const stop = () => {
    stopped = true;
    gate.close();
    decisionBudget.close();
  };
  const runAcceptance = Object.freeze({
    async acceptRun({requested, captured, signal}: AcceptanceInput): Promise<AcceptanceResult> {
      if (stopped) fail('ExecutionAuthorizationStopped');
      if (captured.principalId !== ownerPrincipal) fail('ClientConnectionDenied');
      const subject = Object.freeze({
        version: 'actql-remote-run-acceptance-request/0.1',
        authority_scope_cid: authorityScopeCid, namespace_id: namespaceId,
        logical_request_scope_cid: requested.logicalRequestScopeCid,
        intent_fingerprint_cid: requested.intentFingerprintCid,
        site_key: siteKey, realization_key: realizationKey,
      });
      // No decision callback, deferral journal or signer exists here. The
      // same Account evaluator refuses Delegate; it is never an Allow or a
      // synthetic approval. Source/Effect gates keep their own exact tuples.
      const scope = gate.withContext({principal: gate.principal,
        contextCid: gate.contextCid});
      try {
        const decision = await scope.authorize('preparation', tuple,
          {subjectCid: contentCid(subject), signal, allowDeferral: false});
        if (stopped) fail('ExecutionAuthorizationStopped');
        if (decision.action !== 'dispatch') {
          const error = new ExecutionAuthorizationError(decision);
          throw coded(error.runtimeCode ?? 'ACTQL_E_DELEGATION_UNAVAILABLE', error);
        }
        scope.assertAccountCurrent(decision);
        return {kind: 'dispatch'};
      } finally {
        // Share the installation's real budget, not an installation-long
        // cache of completed request decisions or a fresh capacity credit.
        scope.close();
      }
    },
    stop,
    close(): undefined {
      stop();
      if (gate.cleanupPending() || decisionBudget.cleanupPending()) {
        fail('ExecutionAuthorizationCleanupPending');
      }
    },
  });
  return Object.freeze({runAcceptance}) as Readonly<{
    checkpoints?: undefined; runAcceptance: typeof runAcceptance;
  }>;
}

// Install the Checkpoint connection for one installed Host scope. A delegated
// Source read is held before provider I/O. Plural Sources bind occurrences to
// their account by sourceRef, and Effect targets bind trusted Mapping selectors.
export async function installRemoteCheckpoints({root, namespaceId,
  authorityScopeCid, ownerPrincipal, siteKey, realizationKey,
  environmentCid, contractControl, authorization, source, sources, effectTarget,
  effectTargets, sourceInventory,
  contentEvidence, modelResumeVerifier,
  now = () => Date.now()}: Installation) {
  if (authorization === undefined) return undefined;
  if (authorization === null || typeof authorization !== 'object') {
    fail('InvalidRemoteHostAuthorization');
  }
  const installedEffectTargets = admitCheckpointSourceOptions({
    source, sources, sourceInventory, effectTarget, effectTargets,
  });
  const {accountConfig, accountConfiguration, accountConstruction, decide, answeringAuthorities,
    maxInFlightDecisions = 16, maxRetainedDecisions = 1024, observe, faultInjection} = authorization;
  const {trusted, effectClaims, roles, attest: attestResolution, limits, sweepPage} =
    admitInstalledCheckpointSettings(authorization, ownerPrincipal);
  const {checkpointTtlMs, leaseMs, maxReviewBytes, decisionTimeoutMs, resumeAfterAnswer} = limits;
  const decisionBudget = createAuthorizationDecisionBudget({
    maxInFlightDecisions, maxRetainedDecisions});
  const decisionOptions = {decisionBudget, decisionTimeoutMs};
  const installedSources: SourceSlot[] = sourceInventory?.installedSources ?? [];
  let sourceConsumerClosed = false;
  let originalSetupCleanup: CleanupHandle | undefined;
  if (sourceInventory !== undefined) {
    // This is the existing Source body borrow, not authority or a stop ACK.
    sourceInventory.custody.holder!.environment();
    sourceInventory.custody.retire = () => {
      decisionBudget.close();
      for (const installed of installedSources) {
        installed.gate?.close();
        installed.resumeGate?.close();
      }
      if (decisionBudget.cleanupPending()) return false;
      if (!sourceConsumerClosed && originalSetupCleanup?.status().pending !== false) return false;
      if (sourceInventory.custody.holder !== undefined) {
        sourceInventory.custody.holder.release();
        sourceInventory.custody.holder = undefined;
      }
      return true;
    };
  }
  let journal: Journal | undefined;
  let evidence: Evidence | undefined, key: Buffer | undefined;
  try {
  const state = join(root, 'checkpoints');
  const selectedKey = await contentEvidence?.();
  if (selectedKey === undefined) fail('PrivateEvidenceKeyUnavailable');
  key = await openNodeEvidenceKey(state, selectedKey.storeAuthorityCid, {mode: 'checkpoint',
    publicationBound: selectedKey.hasSuppliedResultKey !== undefined},
    selectedKey.assertCurrent, selectedKey.runtime);
  const checkpointKey = key;
  const keyId = `sha256:${hex(checkpointKey)}`;

  const {gate, effectTargetGate, target, binding} = await observeCheckpointBindings({
    ownerPrincipal, siteKey, realizationKey, environmentCid, authorityScopeCid,
    accountConfig, accountConfiguration, accountConstruction,
    source, sources, sourceInventory, effectTarget, effectTargets,
    decisionOptions, installedSources, installedEffectTargets,
  });
  effectTarget = target;
  const configured = gate.configurationCid !== undefined;
  const effectTargetAuthorities = new Map(installedEffectTargets.map(installed =>
    [installed.authority, installed]));
  const installedSource = createCheckpointSourceSelection({sources,
    installedSources: installedSources as (SourceSlot & {gate: Gate})[]});
  function captureInventory(captured: SourceCapture) {
    const inventory = acquisitionsOf(captured);
    if (pluralCapture(captured) && sources === undefined &&
        source?.sourceRef === undefined) {
      fail('HeldAcquisitionChanged');
    }
    if (installedSources.length > 0) {
      for (const occurrence of inventory) installedSource(occurrence);
    }
    return inventory;
  }
  const authorities = [...trusted.values()].map(({keyId, reviewerId}) =>
    ({keyId, reviewerId}));
  const heldIndex = join(state, 'held');
  await mkdir(heldIndex, {recursive: true, mode: 0o700});
  const {recordHeld, indexedRequestId} = createCheckpointHeldIndex(heldIndex);

  const checkpointRuntime = await loadCheckpointRuntime();
  journal = openSqliteCheckpointJournal(join(state, 'journal'), {
    runtime: checkpointRuntime,
    expectedAuthorityScopeCid: authorityScopeCid,
    modelResumeVerifier,
    now,
    // Host authorization port: Host-trusted reviewer keys only; the
    // Resolution and its run-scope approval must be signed by the same key.
    authorizeResolution({resolutionWire, approvalEvidenceWire,
      proofPreimage}) {
      const resolution = JSON.parse(resolutionWire);
      const reviewer = trusted.get(resolution.proof?.key_id);
      if (reviewer === undefined || resolution.actor !== reviewer.reviewerId) {
        fail('UntrustedReviewerKey');
      }
      if (!verifyCheckpointSignature(reviewer.publicKey, proofPreimage,
        resolution.proof.signature ?? '')) {
        fail('InvalidResolutionSignature');
      }
      if (approvalEvidenceWire !== '') {
        const input = JSON.parse(
          checkpointRuntime.approvalVerificationInput(approvalEvidenceWire));
        if (input.ok !== true || input.key_id !== reviewer.keyId ||
            input.approver !== reviewer.reviewerId ||
            (input.authority_scope_cid !== null &&
              input.authority_scope_cid !== authorityScopeCid) ||
            !verifyCheckpointSignature(reviewer.publicKey, input.preimage, input.signature)) {
          fail('InvalidApprovalSignature');
        }
      }
      return {
        keyId: reviewer.keyId,
        reviewerId: reviewer.reviewerId,
        authorityContextCid: binding.authorizationContextCid,
        policyCid: gate.configurationCid ?? contentCid({configuration:
          'missing'}),
        verifiedPreimage: proofPreimage,
      };
    },
    attestResolution,
  });

  // Retention of held private evidence follows the journal: a waiting or
  // resuming request keeps it; an ended preparation or a terminal Run
  // releases it.
  const continuation = openContinuationEvidence({
    stateDirectory: state, key: checkpointKey, keyId, contractControl,
    isTerminalRunOutcome: journal!.isTerminalRunOutcome,
    preparation(prepareAttemptId) {
      if (prepareAttemptId.startsWith('effect-') ||
          prepareAttemptId.startsWith('model-')) {
        const model = prepareAttemptId.startsWith('model-');
        const run = journal!.getRunState(prepareAttemptId.slice(
          model ? 6 : 7));
        // Cancellation/expiry can stop unsent work while entered calls still
        // need historical observation and cleanup. Missing discovery is not
        // proof that those immutable Model originals may be retired.
        if (run !== undefined && journal!.isTerminalRunOutcome(run.status)) {
          const unresolved = journal!.hasUnresolvedModelCalls?.(
            prepareAttemptId.slice(model ? 6 : 7));
          if (model ? unresolved !== false : unresolved === true) return undefined;
        }
        return run === undefined ? undefined :
          {status: 'run_created', runStatus: run.status};
      }
      const current = journal!.getPreparation(prepareAttemptId);
      if (current === undefined) return undefined;
      return {status: current.status, runStatus: current.runId === null
        ? undefined : journal!.getRunState(current.runId)?.status};
    },
  });

  evidence = Object.freeze({...continuation, async close() {
    await continuation.close();
    checkpointKey.fill(0);
  }});

  const tuple = Object.freeze({connection: siteKey, resource: realizationKey,
    operation: 'write'});
  // The gate that continues approved requests: the same configuration and
  // durable journal; a resume never defers again. The gate's general
  // describe type permits broader Model data, which the Journal admits or
  // refuses using its original checked Model inventory.
  const resumeGate = await createLocalAuthorizationGate({accountConfig, accountConstruction,
    accountConfiguration, principal: ownerPrincipal, ...decisionOptions,
    deferral: {journal: journal as Journal & Deferral['journal'],
      authorities, binding,
      describe() { fail('ResumeDoesNotDefer'); }}});
  for (const installed of installedSources) {
    installed.resumeGate = await createLocalAuthorizationGate({accountConstruction,
      accountConfiguration: installed.configuration.accountConfiguration,
      context: installed.configuration.context, ...decisionOptions,
      deferral: {journal: journal as Journal & Deferral['journal'], authorities, binding,
        describe() { fail('ResumeDoesNotDefer'); }}});
  }
  // The read approval admitted immediately before a held request's physical
  // start, for the source adapter's current-authority check that follows in
  // the same process (after a restart a started acquisition is only
  // reconciled, never started again).
  const admittedReads = new Map<string, Map<string, ReadApproval>>();
  const {requestSubject, prepareAttemptIdOf, deferralFor, acquisitionIntent,
    readDeferralFor} = createHeldCheckpointDeferrals({authorityScopeCid, namespaceId, siteKey,
    realizationKey, journal, authorities, binding, evidence, gate, now,
    checkpointTtlMs, maxReviewBytes, installedSource, recordHeld});

  // Decide a request's source read for the Host-resolved read tuple. The
  // account allows, denies or delegates; a delegated read is answered by the
  // Host's decision function or held through `port`.
  async function decideRead({prepareAttemptId, request, requestCid,
    captured, occurrence, port, earlier, signal}: ReadDecisionInput) {
    const {configuration} = installedSource(occurrence);
    const answering = answeringAuthorities ??
      authorities.map(item => item.reviewerId);
    const intentCid = capturedValueCid(acquisitionIntent(requestCid, captured,
      occurrence));
    const deferring = await createLocalAuthorizationGate({accountConstruction,
      accountConfiguration: configuration.accountConfiguration,
      context: configuration.context, ...decisionOptions, decide,
      answeringAuthorities: decide === undefined ? undefined : answering,
      // Epoch-bound submission does not yet expose the complete pre-Run
      // response/cancel/recovery contract. Use the existing gate's unsupported
      // decision before it seals evidence or creates a Checkpoint.
      deferral: captured.submission === undefined
        ? readDeferralFor({prepareAttemptId, request, requestCid,
          captured, occurrence, answering, port, earlier}) as ReturnType<typeof readDeferralFor> & Deferral : undefined});
    try {
      return await deferring.authorize('acquisition',
        occurrence.readTuple, {subjectCid: intentCid, signal});
    } finally { deferring.close(); }
  }

  const {continuedOccurrence, admittedRead, continuationOf, earlierReadApprovals,
    heldRequestId, held} = createCheckpointHeldRecovery({captureInventory,
    evidence, acquisitionIntent, journal, indexedRequestId, recordHeld, now});
  const diagnostic = diagnosticObserver(observe);
  const step = async (name: string, detail: unknown) => {
    diagnostic(name, detail);
    await faultInjection?.(name, detail);
  };

  const refusal = (decision: Decision) => {
    const error = new ExecutionAuthorizationError(decision);
    return coded(error.runtimeCode ?? 'ACTQL_E_DELEGATION_UNAVAILABLE',
      error);
  };

  // Resume sweep. Approved preparations are continued by whichever Host
  // claims their intent; a busy intent (a live or recently dead claimant) is
  // retried after its lease.
  let sweeping: Promise<void> | undefined;
  let retry: ReturnType<typeof setTimeout> | undefined;
  let closed = false;
  let host: HostPort | undefined;
  const modelCustody = createCheckpointModelCustody({contractControl, evidence, IDENTIFIER,
    capturedValueWire, fail, get closed() { return closed; }});
  // Errors that a later attempt may clear (a busy Store, a transient read);
  // anything else is permanent for this item and only observed.
  const PERMANENT = new Set(['ArtifactIntegrityFailed',
    'ContinuationEvidenceNotHeld', 'ContinuationEvidenceRetired',
    'PrivateEvidenceKeyMismatch', 'HeldRunDefinitionMissing',
    'HeldRequestChanged', 'HeldAcquisitionChanged',
    'InvalidContinuationLedger']);
  const retryable = (error: Fault) => !PERMANENT.has((error?.code ?? error?.message)!);
  // Observe Runs created from approved preparations. The intent completes
  // only after the physical start is reserved, so these Runs are started
  // (or unknown); they are never started or sent again here. A terminal Run
  // ends its journal Run. Returns true when an item should be retried.
  async function recoverRuns() {
    let busy = false;
    let after = '';
    for (;;) {
      const page = journal!.listPreparationRuns({after, limit: sweepPage});
      for (const {prepareAttemptId, runId} of page) {
        if (closed) return busy;
        try {
          const {captured} = await continuationOf(prepareAttemptId);
          await step('run_observed', {prepareAttemptId, runId});
          const status = await host!.observe({captured, runId});
          if (journal!.isTerminalRunOutcome(status)) {
            journal!.finishRun(runId, {status});
          }
        } catch (error) {
          const code = (error as Fault)?.code ?? (error as Fault)?.message;
          await step('recovery_failed', {prepareAttemptId, runId, code,
            retry: retryable(error as Fault)});
          if (retryable(error as Fault)) busy = true;
        }
      }
      if (page.length < sweepPage) return busy;
      after = page.at(-1)!.prepareAttemptId;
    }
  }
  async function resumeOne(prepareAttemptId: string) {
    const claimant = `remote-host-${process.pid}-${randomUUID()}`;
    let claimed;
    try {
      claimed = journal!.claimPreparationResume(prepareAttemptId,
        {claimant, leaseMs, binding});
    } catch (error) {
      if ((error as Fault)?.code === 'ResumeIntentNotFound') return 'done';
      throw error;
    }
    if (claimed.action === 'busy') return 'busy';
    if (claimed.action === 'invalidated') {
      // Revalidation failed (for example the configuration changed): the
      // preparation ended without a Run. A Run already defined but not
      // started fails before dispatch, so nothing starts later.
      try {
        const {captured} = await continuationOf(prepareAttemptId);
        await host!.abandon(captured);
      } catch (error) {
        await step('abandon_failed', {prepareAttemptId,
          code: (error as Fault)?.code ?? (error as Fault)?.message});
      }
      return 'done';
    }
    if (claimed.action !== 'claimed') return 'done';
    const claim = claimed.claim;
    await step('resume_claimed', {prepareAttemptId,
      generation: claim.generation});
    const end = (status: 'failed' | 'cancelled') => {
      // A stale fence did not settle the preparation. Let the owned drain
      // retain retry responsibility and re-observe it under a fresh claim.
      // In particular, a cancelled Run must not strand its held evidence.
      journal!.completeResume(claim, {status});
    };
    let continuation;
    let captured;
    let request;
    try {
      ({continuation, captured, request} = await continuationOf(
        prepareAttemptId, claimed.continuationStateCid));
    } catch (error) {
      if (retryable(error as Fault)) return 'busy';
      end('failed');
      return 'done';
    }
    const probe = await host!.inspect(captured);
    // A durable request cancellation: nothing new starts. A Run already
    // defined but not started is cancelled through its own cancellation;
    // one whose start is reserved keeps the existing stop and cleanup
    // owners (the cancellation was applied to the Run by cancel-request).
    const cancelRequested = () =>
      journal!.getPreparation(prepareAttemptId)?.cancelRequested === true;
    if (cancelRequested() && probe.state !== 'started' &&
        probe.state !== 'terminal') {
      if (probe.state === 'unstarted') await host!.cancelRun(captured);
      end(probe.state === 'abandoned' ? 'failed' : 'cancelled');
      return 'done';
    }
    // A Run whose physical start an earlier claim already reserved (running,
    // unknown or ended) is only reconciled: the intent completes with it and
    // nothing is authorized or sent again.
    // A Run an earlier claim failed before dispatch (authorization no
    // longer held) ends the request without a journal Run.
    if (probe.state === 'abandoned') {
      end('failed');
      return 'done';
    }
    // A Run cancelled before its physical start ends the request the same
    // way; nothing is retried or started.
    if (probe.state === 'cancelled') {
      end('cancelled');
      return 'done';
    }
    if (probe.state === 'started' || probe.state === 'terminal') {
      journal!.completeResume(claim, {run: {runId: probe.runId,
        status: 'running'}});
      if (probe.state === 'terminal') {
        journal!.finishRun(probe.runId, {status: probe.status});
      }
      return 'done';
    }
    // Otherwise the physical start is still ahead: the common resumed
    // authorization holds now (current configuration, approval validity at
    // trusted time, live claim), whether or not the Run Definition exists.
    // The resumed Checkpoint is Run acceptance (`run_scope`) or a held
    // source read (`read_access`), each decided for its own tuple.
    const resumedKind = journal!.inspect(claimed.checkpointCid)?.kind;
    const readHeld = resumedKind === 'read_access';
    const inventory = captureInventory(captured);
    const resumedOccurrence = readHeld
      ? continuedOccurrence(captured, continuation) : undefined;
    if (readHeld && (installedSources.length === 0 ||
        resumedOccurrence === undefined)) {
      await host!.abandon(captured);
      end('failed');
      return 'done';
    }
    // Every earlier approval is still required, including Run acceptance and
    // the other source occurrence, at this Host's trusted time.
    const earlier = [...(continuation.earlier_approvals ?? [])];
    const earlierCurrent = () => {
      for (const checkpointCid of earlier) {
        if (journal!.committedApprovalAt(checkpointCid).current !== true) {
          throw Object.assign(new Error('ApprovalExpired'),
            {code: 'ApprovalExpired'});
        }
      }
    };
    const decision = readHeld
      ? await installedSource(resumedOccurrence!).resumeGate!.resume('acquisition',
        resumedOccurrence!.readTuple, {
          subjectCid: continuation.invocation_cid,
          sealedSubjectCid: continuation.invocation_cid,
          resumption: {claim: {checkpointCid: claimed.checkpointCid, claim}},
        })
      : await resumeGate.resume('preparation', tuple, {
        subjectCid: request.subject_cid,
        sealedSubjectCid: continuation.invocation_cid,
        resumption: {claim: {checkpointCid: claimed.checkpointCid, claim}},
      });
    let earlierValid = true;
    try { earlierCurrent(); } catch { earlierValid = false; }
    if (decision.action !== 'dispatch' || decision.admission === undefined ||
        !earlierValid) {
      // A lapsed or superseded claim sends nothing and ends nothing.
      if (decision.detail === 'ResumeClaimStale') return 'busy';
      await host!.abandon(captured);
      end('failed');
      return 'done';
    }
    const readApprovals = await earlierReadApprovals(prepareAttemptId,
      captured, earlier);
    const allApprovals = [...earlier, claimed.checkpointCid];
    if (readHeld) {
      readApprovals.set(occurrenceKey(resumedOccurrence!), admittedRead(
        captured, resumedOccurrence!, {checkpointCid: claimed.checkpointCid,
          earlier, prepareAttemptId}));
    }
    // Decide the complete ordered inventory before any provider I/O. A new
    // delegated occurrence replaces this resume intent with its own durable
    // Checkpoint in the existing journal!. Ephemeral Host permits are decided
    // again after restart; only actual held approvals are reconstructed.
    if (installedSources.length > 0) for (const occurrence of inventory) {
      if (readApprovals.has(occurrenceKey(occurrence))) continue;
      try { journal!.renewResume(claim, leaseMs); }
      catch (error) {
        if ((error as Fault)?.code === 'ResumeClaimStale') return 'busy';
        throw error;
      }
      const read = await decideRead({prepareAttemptId, request,
        requestCid: contentCid(request), captured, occurrence,
        earlier: allApprovals,
        port: {
          persistCheckpoint: ({body, authorities: reviewers, binding: bound,
            decisionSubjectCid, requestedClaims, configurationCid}) =>
            journal!.completeResume(claim, {checkpoint: {body,
              authorities: reviewers, binding: bound, decisionSubjectCid,
              requestedClaims, configurationCid}}) as ReturnType<Journal['persistCheckpoint']>,
          submitResolution: item => journal!.submitResolution(item),
        }});
      if (read.action === 'waiting') return 'done';
      if ((read.error as Fault)?.code === 'ResumeClaimStale' ||
          read.detail === 'ResumeClaimStale') return 'busy';
      if (read.action !== 'dispatch') {
        await host!.abandon(captured);
        end('failed');
        return 'done';
      }
      if (read.basis === 'host_permit') {
        readApprovals.set(occurrenceKey(occurrence), admittedRead(captured,
          occurrence, {earlier: allApprovals, prepareAttemptId}));
      }
    }
    const admission = decision.admission;
    const identity = request.subject.logical_request_scope_cid;
    const outcome = await host!.resume({
      captured, step,
      renew() { journal!.renewResume(claim, leaseMs); },
      // Entered synchronously immediately before the physical start
      // reservation (fence, approval validity, single start per claim
      // generation). A later generation reconciles the same identity.
      preparationCancelled: cancelRequested,
      beforePhysicalStart() {
        // A request cancellation recorded at any point before now stops the
        // start (checked synchronously with the reservation).
        if (cancelRequested()) {
          throw Object.assign(new Error('PreparationCancelled'),
            {code: 'PreparationCancelled'});
        }
        // The claimant keeps its lease while it works; a lapsed or
        // superseded claim throws here and nothing starts.
        journal!.renewResume(claim, leaseMs);
        earlierCurrent();
        try { admission.enter(identity); }
        catch (error) {
          if ((error as Fault)?.code !== 'PriorAdmissionUnresolved') throw error;
          admission.reconcile(identity);
        }
        // Each adapter receives only its exact occurrence grant, bound to
        // the complete captured pair and every still-current approval.
        if (readApprovals.size > 0) {
          admittedReads.set(captured.requestId, new Map([...readApprovals]
            .map(([key, value]) => [key, Object.freeze({...value,
              earlier: allApprovals.filter(cid => cid !== value.checkpointCid),
            })])));
        }
      },
      // The intent completes with the Run right after its physical start is
      // reserved; the Run is then only observed.
      started(runId) {
        journal!.completeResume(claim, {run: {runId, status: 'running'}});
      },
    });
    if (outcome === 'started') return 'done';
    const refusal = (outcome as Readonly<{refused?: Fault}> | undefined)?.refused;
    // A start that did not happen may be a cancellation that arrived during
    // the resume: settle it now rather than retrying.
    if (outcome === 'not_started') {
      const after = await host!.inspect(captured);
      if (after.state === 'cancelled') {
        end('cancelled');
        return 'done';
      }
      return 'busy';
    }
    if (refusal?.code === 'ResumeClaimStale') return 'busy';
    if (refusal?.code === 'PreparationCancelled') {
      await host!.cancelRun(captured);
      end('cancelled');
      return 'done';
    }
    if (refusal !== undefined) {
      await host!.abandon(captured);
      end('failed');
    }
    return 'done';
  }

  async function stop() {
    closed = true;
    if (retry !== undefined) clearTimeout(retry);
    retry = undefined;
    await sweeping;
    await host?.models?.drain?.();
    await host?.effects?.drain?.();
  }

  // One drain: every resumable preparation, page by page (a busy page never
  // starves later ones), then the Run-side duties and evidence retention.
  async function drain() {
    journal!.expire();
    let busy = false;
    let after = '';
    for (;;) {
      const page = journal!.listResumablePreparations({after,
        limit: sweepPage});
      for (const id of page) {
        if (closed) return busy;
        let outcome;
        try { outcome = await resumeOne(id); }
        catch (error) {
          outcome = 'busy';
          await step('resume_failed', {prepareAttemptId: id,
            code: (error as Fault)?.code ?? (error as Fault)?.message});
        }
        if (outcome === 'busy') busy = true;
      }
      if (page.length < sweepPage) break;
      after = page.at(-1)!;
    }
    if (await recoverRuns()) busy = true;
    if (await host?.models?.sweep()) busy = true;
    if (await host?.effects?.sweep()) busy = true;
    await evidence!.settle();
    return busy;
  }

  // Single-flight, but never lossy: a wake during a drain marks another
  // pass, and busy or failed work is retried after the lease. Failures stay
  // in the durable intents; nothing is dropped with a rejected promise.
  let wake = false;
  function sweep() {
    if (closed || host === undefined) return Promise.resolve();
    wake = true;
    if (sweeping !== undefined) return sweeping;
    sweeping = (async () => {
      let busy = false;
      try {
        while (wake && !closed) {
          wake = false;
          try { busy = await drain() || busy; }
          catch (error) {
            busy = true;
            await step('sweep_failed', {code: (error as Fault)?.code ?? (error as Fault)?.message});
          }
        }
      } finally {
        sweeping = undefined;
      }
      if (busy && !closed && retry === undefined) {
        retry = setTimeout(() => { retry = undefined; void sweep(); },
          leaseMs + 100);
        retry.unref?.();
      }
    })();
    return sweeping;
  }

  const {modelStoredContinuation, review} = createCheckpointReview({journal, evidence,
    contractControl, gate, authorityScopeCid, ownerPrincipal, siteKey, ...roles, trusted,
    maxReviewBytes, heldRequestId, resumeAfterAnswer, sweep, get closed() { return closed; }});

  const computationSource = createCheckpointComputationSource({installedSource,
    createLocalAuthorizationGate, journal: journal!, evidence, accountConstruction, decisionOptions,
    decide, answeringAuthorities, authorities, binding, authorityScopeCid, ownerPrincipal,
    now, maxReviewBytes, checkpointTtlMs});

  const acquisitionAccess = createCheckpointAcquisitionAccess({admittedReads, journal});

  return Object.freeze({
    configured,
    journal,
    binding,
    modelContext: Object.freeze({accountId: gate.accountId,
      configurationCid: gate.configurationCid, principal: gate.principal,
      contextCid: gate.contextCid}),

    ...modelCustody,

    // A fixed Model inventory has its own activation decision. Neither a
    // Source answer nor the later Effect Set answer is a Model send permit.
    modelAuthorization: bindInstalledModelAuthorization({gate, principal: ownerPrincipal, contractControl, evidence,
      journal, authorities, binding, maxReviewBytes, checkpointTtlMs, now,
      account: {accountConfig, accountConstruction, accountConfiguration, ...decisionOptions,
        decide, answeringAuthorities}}),
    async modelContinuation(view: CheckpointView) {
      const {record} = await modelStoredContinuation(view);
      return JSON.parse(record.continuation_wire);
    },

    // Every target tuple has its own read-scope artifact and answer. These
    // pre-computation approvals never reuse a Source or Effect-commit grant.
    async effectTargetAuthorization({runId, runDefinitionCid, unitId,
      inventoryCid, target, declaredResults, continuation, beforeDefer,
      effectTargetAuthority, journalPort = journal!}: TargetAuthorization) {
      const installed = effectTargets === undefined
        ? effectTargetAuthority === undefined && effectTargetGate !== undefined
          ? {configuration: effectTarget!, gate: effectTargetGate} : undefined
        : effectTargetAuthorities.get(effectTargetAuthority!);
      if (installed === undefined) fail('InvalidEffectTargetContinuation');
      return openEffectTargetAuthorization({authorityScopeCid, ownerPrincipal, accountConstruction,
        authorization: installed.configuration, currentGate: installed.gate!, decisionOptions, decide,
        answeringAuthorities, authorities, binding, journalPort,
        checkpointTtlMs, maxReviewBytes, now,
        async hold(runId, definition, review, continuation) {
          return evidence!.hold(`effect-${runId}`, definition, [
            {name: 'review_projection', wire: review},
            {name: 'continuation_record', wire: continuation},
          ]);
        },
      }, {runId, runDefinitionCid, unitId, inventoryCid, target, declaredResults, continuation, beforeDefer});
    },
    async effectTargetContinuation(view: CheckpointView) {
      if (view?.kind !== 'read_access' || view.prepareAttemptId !== null) {
        fail('InvalidEffectTargetContinuation');
      }
      const held = await evidence!.open(`effect-${view.runId}`);
      if (held.requestCid !== view.runDefinitionCid) fail('EffectContinuationRunMismatch');
      const saved = await held.record('continuation_record', view.continuationStateCid) as SavedTarget | null;
      if (saved?.version !== EFFECT_TARGET_CONTINUATION ||
          saved.run_definition_cid !== view.runDefinitionCid ||
          saved.unit_id !== (view.subject as Readonly<{unit_id?: string}>)?.unit_id) fail('InvalidEffectTargetContinuation');
      return saved;
    },
    async runUnitReadContinuation(view: CheckpointView) {
      if (view?.kind !== 'read_access' || view.prepareAttemptId !== null) {
        fail('InvalidRunUnitReadContinuation');
      }
      const held = await evidence!.open(`effect-${view.runId}`);
      if (held.requestCid !== view.runDefinitionCid) fail('EffectContinuationRunMismatch');
      return held.record('continuation_record', view.continuationStateCid);
    },
    async inspectEffectTargetApprovals(runId: string, runDefinitionCid: string) {
      if (!IDENTIFIER.test(runId ?? '') || typeof runDefinitionCid !== 'string') {
        fail('InvalidEffectTargetContinuation');
      }
      const records = [];
      let after = '';
      for (;;) {
        const page = journal!.listRunCheckpoints({after, limit: PAGE});
        for (const view of page) {
          if (view.runId !== runId || view.kind !== 'read_access' ||
              !view.checkpointId.startsWith(`${runId}-target-`)) continue;
          if (view.runDefinitionCid !== runDefinitionCid || view.prepareAttemptId !== null) {
            fail('EffectContinuationRunMismatch');
          }
          const held = await evidence!.open(`effect-${runId}`);
          if (held.requestCid !== runDefinitionCid) fail('EffectContinuationRunMismatch');
          const continuation = await held.record('continuation_record', view.continuationStateCid) as SavedTarget | null;
          if (continuation?.version !== EFFECT_TARGET_CONTINUATION ||
              continuation.run_definition_cid !== runDefinitionCid) {
            fail('InvalidEffectTargetContinuation');
          }
          records.push(Object.freeze({view, continuation}));
        }
        if (page.length < PAGE) break;
        after = page.at(-1)!.checkpointCid;
      }
      return Object.freeze(records);
    },

    async effectAuthorization(input: EffectAuthorization) {
      const {journalPort = journal!, ...effect} = input;
      return openInstalledEffectCheckpointAuthorization({
        account: {accountConfig, accountConfiguration, accountConstruction,
          principal: ownerPrincipal, ...decisionOptions, decide,
          answeringAuthorities: answeringAuthorities === undefined
            ? authorities.map(item => item.reviewerId)
            : [...answeringAuthorities]},
        configurationCid: gate.configurationCid,
        authorityScopeCid, contractControl, journalPort,
        async holdEffectEvidence(attemptId, runDefinitionCid, review, continuation) {
          const [, continuationCid] = await evidence!.hold(attemptId, runDefinitionCid, [
            {name: 'review_projection', wire: review.wire, artifactCid: review.identity},
            {name: 'continuation_record', wire: continuation},
          ]);
          return continuationCid!;
        },
        binding, authorities, effectClaims, checkpointTtlMs, maxReviewBytes, now,
      }, effect);
    },
    ...computationSource,
    async effectContinuation(view: CheckpointView) {
      if (view?.kind !== 'effect_set' || view.prepareAttemptId !== null) {
        fail('InvalidEffectContinuation');
      }
      const held = await evidence!.open(`effect-${view.runId}`);
      if (held.requestCid !== view.runDefinitionCid) {
        fail('EffectContinuationRunMismatch');
      }
      return held.record('continuation_record', view.continuationStateCid);
    },
    effectRunState(runId: string, runDefinitionCid: string) {
      if (!IDENTIFIER.test(runId ?? '') ||
          typeof runDefinitionCid !== 'string') {
        fail('InvalidEffectContinuation');
      }
      let view = journal!.activeRunCheckpoint(runId);
      if (view === undefined) {
        let after = '';
        for (;;) {
          const page = journal!.listRunCheckpoints({after, limit: PAGE});
          view = page.find(item => item.runId === runId);
          if (view !== undefined || page.length < PAGE) break;
          after = page.at(-1)!.checkpointCid;
        }
      }
      if (view === undefined) return undefined;
      if (!['effect_set', 'read_access', 'model_invocation'].includes(view.kind) || view.runId !== runId ||
          view.runDefinitionCid !== runDefinitionCid ||
          view.prepareAttemptId !== null) {
        fail('EffectContinuationRunMismatch');
      }
      return journal!.getRunState(runId);
    },
    // Route only through the journal's exact current continuation. The
    // transition owner fences physical entry; this lookup grants no authority.
    cancelEffectContinuation(runId: string, runDefinitionCid: string) {
      const view = journal!.activeRunCheckpoint(runId);
      if (!['effect_set', 'read_access', 'model_invocation'].includes(view?.kind!) ||
          view!.runId !== runId || view!.runDefinitionCid !== runDefinitionCid ||
          view!.prepareAttemptId !== null) return false;
      const state = journal!.getRunState(runId);
      if (state?.status === 'waiting_checkpoint') {
        return journal!.cancelCheckpoint(view!.checkpointCid).outcome === 'cancelled';
      }
      if (state?.status === 'resuming') {
        return journal!.cancelUnsentResume(view!.checkpointCid).outcome === 'cancelled';
      }
      return false;
    },
    hasUnresolvedSourceStart(runId: string, runDefinitionCid: string) {
      const view = journal!.activeRunCheckpoint(runId);
      return view?.kind === 'read_access' && view.runId === runId &&
        view.runDefinitionCid === runDefinitionCid &&
        view.requiredArtifact.type === 'read_scope' &&
        (view.checkpointId === checkpointRuntime.effectSourceReadCheckpointId(runId,
          view.requiredArtifact.cid) ||
          // Already sealed legacy Checkpoints retain their original identity.
          view.checkpointId.startsWith(`${runId}-source-`)) &&
        journal!.hasStartedResume(view.checkpointCid);
    },
    hasUnresolvedEffectTargetStart(runId: string, runDefinitionCid: string) {
      const view = journal!.activeRunCheckpoint(runId);
      return view?.kind === 'read_access' && view.runDefinitionCid === runDefinitionCid &&
        view.checkpointId.startsWith(`${runId}-target-`) &&
        journal!.hasStartedResume(view.checkpointCid);
    },
    hasUnresolvedModelStart(runId: string, runDefinitionCid: string) {
      const view = journal!.activeRunCheckpoint(runId);
      return view?.kind === 'model_invocation' && view.runId === runId &&
        view.runDefinitionCid === runDefinitionCid &&
        journal!.hasUnresolvedModelCalls(runId);
    },
    // Principals admitted to the Checkpoint operations at all. Each
    // operation still applies its own authorization.
    admitsCheckpointPrincipal: roles.canList,

    // Decide Run acceptance for one Host-resolved request before any Run
    // definition exists. `dispatch`: continue; `held`: the durable held
    // reply; refusals throw with their ACTQL runtime code and record nothing.
    async acceptRun({requested, captured, signal}: AcceptanceInput): Promise<AcceptanceResult> {
      captureInventory(captured);
      const prepareAttemptId = prepareAttemptIdOf(captured.requestId);
      const subject = requestSubject(requested);
      const request = {version: 'actql-remote-invocation-request/0.1',
        subject, subject_cid: contentCid(subject)};
      const requestCid = contentCid(request);
      const existing = journal!.getPreparation(prepareAttemptId);
      if (existing !== undefined) {
        // The held request's durable fingerprint is its evidence ledger's
        // request CID. Unavailable evidence is never a reason to skip the
        // comparison.
        let ledger;
        try { ledger = await evidence!.open(prepareAttemptId); }
        catch (error) { fail('HeldRequestEvidenceUnavailable', error); }
        if (ledger.requestCid !== requestCid) {
          fail('ClientRequestIntentConflict');
        }
        // The public request fingerprint does not describe Host-installed
        // physical source bindings. A held plural request also matches its
        // exact private acquisition inventory. Its original full capture
        // remains authoritative; equivalent Program text is not a new intent.
        if (['waiting_checkpoint', 'resuming'].includes(existing.status)) {
          const captures = ledger.held('captured_input');
          if (captures.length !== 1) fail('HeldAcquisitionChanged');
          const original = await ledger.record('captured_input', captures[0]) as CapturedRequest;
          if ((pluralCapture(captured) || pluralCapture(original)) &&
              capturedValueCid(acquisitionsOf(original)) !==
                capturedValueCid(acquisitionsOf(captured))) {
            fail('HeldAcquisitionChanged');
          }
        }
        const reply = held(prepareAttemptId, captured.requestId);
        return reply === undefined ? {kind: 'run_created'}
          : {kind: 'held', held: reply};
      }
      const answering = answeringAuthorities ??
        authorities.map(item => item.reviewerId);
      const deferring = await createLocalAuthorizationGate({accountConfig, accountConstruction,
        accountConfiguration, principal: ownerPrincipal, ...decisionOptions,
        decide,
        answeringAuthorities: decide === undefined ? undefined : answering,
        // Run-scoped Model and Effect approvals remain owned by their existing
        // continuation paths. Unsupported pre-Run waits must not be admitted.
        deferral: captured.submission === undefined
          ? deferralFor({prepareAttemptId, request, requestCid,
            captured, answering}) as ReturnType<typeof deferralFor> & Deferral : undefined});
      let sealed: string | undefined;
      let decision: Decision;
      try { decision = await deferring.authorize('preparation', tuple, {
        subjectCid: request.subject_cid, signal,
        // Two-phase: the account outcome and any immediate Host answer are
        // decided on the request subject; only a deferred decision seals the
        // prepared invocation (bound to the captured submission).
        sealDeferredSubject: async () => {
          await recordHeld(prepareAttemptId, captured.requestId);
          sealed = contentCid({
            version: 'actql-remote-prepared-invocation/0.1',
            request_cid: requestCid,
            captured_submission_cid: capturedValueCid(captured),
            site_key: siteKey,
            realization_key: realizationKey,
          });
          return sealed;
        },
      }); } finally { deferring.close(); }
      if (decision.action === 'dispatch') return {kind: 'dispatch'};
      if (decision.action === 'waiting') {
        return {kind: 'held', held: held(prepareAttemptId,
          captured.requestId)};
      }
      // Evidence held for a Checkpoint that was never committed has no
      // remaining need.
      if (sealed !== undefined) await evidence!.abandon(prepareAttemptId);
      throw refusal(decision);
    },

    // Decide the source read of a new request whose Run acceptance was just
    // allowed or permitted, before any Run Definition or provider I/O. A
    // delegated read is held as a `read_access` `prepare_attempt`
    // Checkpoint (the held reply); refusals throw and record nothing.
    async acceptAcquisition({requested, captured, signal}: AcceptanceInput): Promise<AcceptanceResult> {
      const inventory = captureInventory(captured);
      if (inventory.length === 0 || installedSources.length === 0) {
        return {kind: 'dispatch'};
      }
      const prepareAttemptId = prepareAttemptIdOf(captured.requestId);
      const subject = requestSubject(requested);
      const request = {version: 'actql-remote-invocation-request/0.1',
        subject, subject_cid: contentCid(subject)};
      const requestCid = contentCid(request);
      // Resolve every installed authorization before deciding any member.
      // The Host's acquisition owner durably reserves the captured inventory
      // before physical I/O when no Checkpoint is needed.
      for (const occurrence of inventory) installedSource(occurrence);
      const permits = new Map<string, ReadApproval>();
      admittedReads.delete(captured.requestId);
      for (const occurrence of inventory) {
        const decision = await decideRead({prepareAttemptId, request,
          requestCid, captured, occurrence, port: journal!, signal});
        if (decision.action === 'dispatch') {
          // A Host permit is process-local and occurrence-specific. Never
          // retain a partial pair if a later decision holds or refuses.
          if (decision.basis === 'host_permit') {
            permits.set(occurrenceKey(occurrence), admittedRead(captured,
              occurrence));
          }
          continue;
        }
        if (decision.action === 'waiting') {
          return {kind: 'held', held: held(prepareAttemptId,
            captured.requestId)};
        }
        await evidence!.abandon(prepareAttemptId);
        throw refusal(decision);
      }
      if (permits.size > 0) admittedReads.set(captured.requestId, permits);
      return {kind: 'dispatch'};
    },

    ...acquisitionAccess,

    // The dispatch of a held read ended; its admitted approval is no longer
    // used for provider I/O in this process.
    releaseAcquisition(requestId: string) { admittedReads.delete(requestId); },

    // Durable request cancellation of a held request (before or after its
    // Run exists); the caller applies it to an existing Run.
    cancelHeld(requestId: string) {
      const cancelled = journal!.requestPreparationCancellation(
        prepareAttemptIdOf(requestId));
      return Object.freeze({outcome: cancelled.outcome});
    },

    // Whether this Host held the request (a prepare attempt exists): its Run
    // may start only through the resumed authorization.
    heldOrigin(requestId: string) {
      return journal!.getPreparation(prepareAttemptIdOf(requestId)) !==
        undefined;
    },

    heldLookup(requestId: string) {
      return held(prepareAttemptIdOf(requestId), requestId);
    },

    prepareAttemptIdOf,

    ...review,

    // Install the Host's physical port for held requests ({inspect, resume,
    // abandon, observe}), then sweep once (Host start).
    start(port: HostPort) {
      host = port;
      return sweep();
    },
    sweep,

    // The checkpoint-journal Run created by a resumed request ended.
    runFinished(runId: string, status: string) {
      const run = journal!.getRunState(runId);
      if (run === undefined || journal!.isTerminalRunOutcome(run.status) ||
          run.status !== 'running') return;
      journal!.finishRun(runId, {status});
      // Retention settles in the owned sweep (which stop() waits for), or in
      // close(); never as a detached write.
      void sweep();
    },

    // Stop starting new resumes; running work may still end its Runs.
    stop,
    // After the Host's running dispatches settled: settle retention, then
    // release the evidence owner and the journal!. Returns what is left for
    // the next owner (retention that could not complete yet).
    async close() {
      await stop();
      admittedReads.clear();
      gate.close();
      effectTargetGate?.close();
      for (const installed of installedEffectTargets) installed.gate!.close();
      resumeGate.close();
      for (const installed of installedSources) {
        installed.gate!.close();
        installed.resumeGate!.close();
      }
      decisionBudget.close();
      const checkpointReconciliationDeferred = journal!.connectionFenced;
      let retention;
      try {
        // Durable evidence deletion needs the original Journal's current view.
        // Close the process-owned resources even when that view is fenced.
        if (!checkpointReconciliationDeferred) retention = await evidence!.settle();
      }
      finally {
        await evidence!.close();
        journal!.close();
        sourceConsumerClosed = true;
      }
      sourceInventory?.custody.retire();
      return Object.freeze({...(checkpointReconciliationDeferred
        ? {checkpointReconciliationDeferred} : {pendingRetention: retention!.pending}),
        pendingAuthorization: decisionBudget.cleanupPending()});
    },
  });
  } catch (cause) {
    decisionBudget.close();
    if (evidence === undefined) key?.fill(0);
    if (journal === undefined) sourceConsumerClosed = true;
    let retainedFailure = cause;
    if (journal !== undefined) {
      retainedFailure = await retainInstalledHostInitializationFailure(cause,
        {journal, store: evidence});
      originalSetupCleanup = (retainedFailure as Awaited<ReturnType<typeof retainInstalledHostInitializationFailure>>).cleanupHandle;
    }
    try {sourceInventory?.custody.retire();}
    catch (cleanupIssue) {
      // Keep the original admission failure. The actual initial Host retains
      // this same borrow/callback and retries only its cleanup responsibility.
      sourceInventory!.custody.cleanupIssue = cleanupIssue;
    }
    // Before journal custody exists, preserve the original admission error.
    throw retainedFailure;
  }
}

type ResolutionInputs = Parameters<Journal['submitResolutions']>[0];
type ResolutionInput = Readonly<{principalId: string; items: ResolutionInputs}>;
type ResolutionResult = Readonly<{
  checkpointCid: string; status: string; decision?: string; resolutionCid?: string; reason?: string;
}>;
type CheckpointList = Readonly<{principalId: string; after: string; limit: number; checkpointId?: string}>;
type SigningContext = Readonly<{
  principalId: string; summary?: Readonly<{checkpointCid: string}>;
  signingResource?: string; signal?: AbortSignal;
}>;
type ReviewInput = Readonly<{principalId: string; checkpointCid: string; maxBytes: number; signal?: AbortSignal}>;
type ErrorCode = Readonly<{code?: string}> | null | undefined;
type StoredContinuation = Readonly<{
  version: string; run_definition_cid: string; model_invocation_scope_cid: string;
  review_projection_cid: string; review_storage_cid: string; continuation_wire: string;
}>;
type RetiredCheckpointReviewPorts = Readonly<{
  journal: Journal; evidence: Pick<ReturnType<typeof openContinuationEvidence>, 'open'>;
  contractControl: Pick<ReturnType<typeof runtimeCore>['publicationControl'], 'admitRunEvidence' | 'effectCheckpointReviewMatches'>;
  gate: Gate; authorityScopeCid: string; ownerPrincipal: string; siteKey: string;
  readers: ReadonlySet<string>; answerers: ReadonlySet<string>;
  canList(principal: string): boolean;
  trusted: ReadonlyMap<string, Readonly<{principalId: string}>>;
  maxReviewBytes: number; resumeAfterAnswer: boolean; closed: boolean;
  heldRequestId(prepareAttemptId: string): Promise<string>; sweep(): unknown;
}>;


function createCheckpointReview(ports: RetiredCheckpointReviewPorts) {
  const {journal, evidence, contractControl, gate, authorityScopeCid, ownerPrincipal, siteKey,
    readers, answerers, canList, trusted, maxReviewBytes, heldRequestId, resumeAfterAnswer, sweep} = ports;
  const summaryOf = async (view: CheckpointView) => {
    let subject;
    if (view.prepareAttemptId !== null) {
      const requestId = await heldRequestId(view.prepareAttemptId!);
      if (requestId === undefined) fail('HeldRequestIndexMissing');
      subject = {kind: 'prepare_attempt',
        prepareAttemptId: view.prepareAttemptId, requestId};
    } else {
      subject = {kind: 'run_unit', runId: view.runId,
        runDefinitionCid: view.runDefinitionCid};
    }
    return Object.freeze({checkpointId: view.checkpointId,
      checkpointCid: view.checkpointCid, kind: view.kind, phase: view.phase,
      subject, requiredArtifact: {type: view.requiredArtifact.type,
        cid: view.requiredArtifact.cid},
      reviewProjectionCid: view.reviewProjectionCid,
      requirements: [...view.requirements], createdAt: view.createdAt,
      expiresAt: view.expiresAt, humanSummary: view.humanSummary,
      ...modelCheckpointMetadata(journal, view)});
  };

  async function modelStoredContinuation(view: CheckpointView) {
    if (view?.kind !== 'model_invocation' || view.prepareAttemptId !== null) {
      fail('InvalidInstalledModelContinuation');
    }
    const held = await evidence.open(`model-${view.runId}`);
    if (held.requestCid !== view.runDefinitionCid) fail('ModelContinuationRunMismatch');
    const record = await held.record('continuation_record', view.continuationStateCid) as StoredContinuation | null;
    if (record?.version !== MODEL_CHECKPOINT_STORAGE ||
        record.run_definition_cid !== view.runDefinitionCid ||
        record.model_invocation_scope_cid !== view.requiredArtifact.cid ||
        record.review_projection_cid !== view.reviewProjectionCid ||
        !/^sha256:[0-9a-f]{64}$/u.test(record.review_storage_cid ?? '') ||
        typeof record.continuation_wire !== 'string') {
      fail('InvalidInstalledModelContinuation');
    }
    return {held, record};
  }

  return {modelStoredContinuation, review: {
    async listCheckpoints(input: CheckpointList) {
      const {principalId, after, limit, checkpointId} = input;
      if (!canList(principalId)) fail('CheckpointListDenied');
      const lookup = Object.hasOwn(input, 'checkpointId');
      // This empty shape probes only the public Owner's identifier class. It
      // is not a Journal observation or a fabricated lookup return value.
      if (lookup && (after !== '' || limit !== 1 ||
          !validCheckpointLookup({items: []}, checkpointId!))) {
        fail('InvalidCheckpointLookup');
      }
      journal.expire();
      if (lookup) {
        // Inspect uses this same Journal's exact ID/CID index and refuses
        // ambiguous IDs. A CID fallback is not an ID match or a new grant.
        const view = journal.inspect(checkpointId!);
        if (view === undefined || view.checkpointId !== checkpointId || view.closure !== 'open') {
          return Object.freeze({items: []});
        }
        const summary = await summaryOf(view);
        const current = journal.inspect(view.checkpointCid);
        if (current?.checkpointId !== checkpointId || current!.closure !== 'open') {
          return Object.freeze({items: []});
        }
        return Object.freeze({items: [summary]});
      }
      const bounded = Math.min(limit, PAGE);
      // Journal.listPending attaches the cursor whenever the caller supplies a limit.
      const rows = journal.listPending({after: after === '' ? undefined
        : after, limit: bounded + 1}) as readonly (CheckpointView & Readonly<{cursor?: string}>)[];
      const page = rows.slice(0, bounded);
      return Object.freeze({items: await Promise.all(page.map(summaryOf)),
        ...(rows.length > bounded ? {next: page.at(-1)!.cursor} : {})});
    },

    // The ordinary Local default signs only an explicitly selected original
    // Checkpoint, never arbitrary caller DATA. These current decisions are
    // distinct from the Effect Delegate/approval and the actual key/use claim.
    async localSigningContext({principalId, summary, signingResource, signal}: SigningContext) {
      if (principalId !== ownerPrincipal || !answerers.has(principalId) ||
          !readers.has(principalId) || typeof signingResource !== 'string') {
        fail('CheckpointAnswerDenied');
      }
      const original = journal.originalCheckpointForSigning(summary?.checkpointCid!);
      if (original.view.kind !== 'effect_set' || original.view.prepareAttemptId !== null ||
          original.view.closure !== 'open' ||
          canonicalValueJson(await summaryOf(original.view)) !== canonicalValueJson(summary)) {
        fail('LocalSigningOriginalConflict');
      }
      const assertPolicyCurrent = await authorizeLocalCheckpointSigning(
        gate, siteKey, signingResource, original.view.checkpointCid, signal);
      const assertCurrent = () => {
        signal?.throwIfAborted();
        if (ports.closed) fail('ClientHostClosing');
        assertPolicyCurrent();
        const current = journal.originalCheckpointForSigning(original.view.checkpointCid);
        if (current.wire !== original.wire || current.view.closure !== 'open') {
          fail('LocalSigningOriginalConflict');
        }
        // Keep the original optional observation. The SQLite Run projection
        // currently only supplies the committed status here.
        const state = journal.getRunState(original.view.runId!) as
          (NonNullable<ReturnType<Journal['getRunState']>> & Readonly<{cancelRequested?: boolean}>) | undefined;
        if (state?.status !== 'waiting_checkpoint' || state.cancelRequested === true) {
          fail('LocalSigningOriginalConflict');
        }
      };
      assertCurrent();
      return Object.freeze({...original, configurationCid: gate.configurationCid,
        assertCurrent});
    },

    async reviewCheckpoint({principalId, checkpointCid, maxBytes, signal}: ReviewInput) {
      if (!readers.has(principalId)) fail('CheckpointReviewDenied');
      const view = journal.inspect(checkpointCid);
      // Only a Checkpoint of this Host scope, named by its exact CID, and
      // only its own review projection; never an arbitrary Store CID.
      if (view === undefined || view.checkpointCid !== checkpointCid ||
          view.prepareAttemptId === null &&
            !['effect_set', 'read_access', 'model_invocation'].includes(view.kind)) {
        fail('CheckpointReviewDenied');
      }
      if (view.closure === 'expired' || view.closure === 'cancelled') {
        fail('CheckpointReviewUnavailable');
      }
      signal?.throwIfAborted();
      const bound = Math.min(maxBytes, maxReviewBytes);
      let bytes;
      try {
        if (view.kind === 'model_invocation') {
          const {held, record} = await modelStoredContinuation(view);
          bytes = await held.bytes('review_projection', record.review_storage_cid,
            {maxBytes: bound});
          const wire = new TextDecoder('utf-8', {fatal: true}).decode(bytes);
          const review = contractControl.admitRunEvidence('run_review_projection', wire,
            {maxWireBytes: bound, maxNodes: 10000, maxDepth: 64});
          if (review.wire !== wire || review.identity !== view.reviewProjectionCid) {
            fail('ModelReviewProjectionMismatch');
          }
        } else if (view.kind === 'effect_set' && view.prepareAttemptId === null) {
          const opened = await evidence.open(`effect-${view.runId}`);
          if (opened.requestCid !== view.runDefinitionCid) fail('EffectContinuationRunMismatch');
          bytes = await opened.artifactBytes('review_projection', view.reviewProjectionCid,
            {maxBytes: bound});
          const wire = new TextDecoder('utf-8', {fatal: true}).decode(bytes);
          const review = contractControl.admitRunEvidence('review_projection', wire,
            {...INSTALLED_EFFECT_CHECKPOINT_LIMITS, maxWireBytes: bound});
          if (review.wire !== wire || review.identity !== view.reviewProjectionCid ||
              !contractControl.effectCheckpointReviewMatches(review, view.requiredArtifact.cid,
                authorityScopeCid, view.requirements)) {
            fail('EffectReviewProjectionMismatch');
          }
        } else {
          const opened = await evidence.open(view.prepareAttemptId ?? `effect-${view.runId}`);
          bytes = await opened.bytes('review_projection',
            view.reviewProjectionCid, {maxBytes: bound});
        }
      } catch (error) {
        if ((error as ErrorCode)?.code === 'EvidenceReadLimitExceeded') {
          fail('CheckpointReviewTooLarge');
        }
        fail('CheckpointReviewUnavailable', error);
      }
      signal?.throwIfAborted();
      return Object.freeze({kind: 'review', checkpointCid,
        artifactCid: view.reviewProjectionCid, byteLength: bytes.byteLength,
        contentBase64: bytes.toString('base64')});
    },

    // Admit each signed answer on its own. The authenticated principal must
    // be the principal of the trusted reviewer whose key signed it; the
    // caller's claims about itself are never used.
    async resolve({principalId, items}: ResolutionInput) {
      if (!answerers.has(principalId)) fail('CheckpointAnswerDenied');
      const results = new Array<ResolutionResult>(items.length);
      const admitted: ResolutionInputs[number][] = [];
      const positions: number[] = [];
      items.forEach((item, index) => {
        let reviewer;
        try {
          const resolution = JSON.parse(item.resolutionWire);
          reviewer = trusted.get(resolution?.proof?.key_id);
          if (resolution?.checkpoint_cid !== item.checkpointCid) {
            throw coded('ResolutionCheckpointMismatch');
          }
        } catch (error) {
          results[index] = {checkpointCid: item.checkpointCid,
            status: 'invalid', reason: (error as ErrorCode)?.code ?? 'InvalidResolution'};
          return;
        }
        if (reviewer === undefined || reviewer.principalId !== principalId) {
          results[index] = {checkpointCid: item.checkpointCid,
            status: 'invalid', reason: 'AnswerPrincipalMismatch'};
          return;
        }
        admitted.push({checkpointCid: item.checkpointCid,
          resolutionWire: item.resolutionWire,
          approvalEvidenceWire: item.approvalEvidenceWire});
        positions.push(index);
      });
      if (admitted.length > 0) {
        const answered = await journal.submitResolutions(admitted);
        answered.forEach((result: ResolutionResult, position) => {
          results[positions[position]] = Object.fromEntries(
            (['checkpointCid', 'status', 'decision', 'resolutionCid', 'reason'] as const)
              .filter(key => result[key] !== undefined && result[key] !== null)
              .map(key => [key, result[key]])) as ResolutionResult;
        });
      }
      // The answer is stored; resuming is this Host's separate work. A Host
      // that only records answers leaves the durable intent to the next
      // Host start (for example a separate executing Host process).
      if (resumeAfterAnswer && results.some(result =>
        result.status === 'committed' && result.decision === 'approved')) {
        void sweep();
      }
      return Object.freeze({results: results.map(item =>
        Object.freeze(item))});
    },

  }};
}

type SourceCaptureView = Readonly<{
  kind: string; prepareAttemptId: string | null; runId: string; runDefinitionCid: string;
}>;
type View = SourceCaptureView & Readonly<{continuationStateCid: string}>;
type JournalPort = Pick<EffectAuthorizationJournal, 'persistCheckpoint' | 'submitResolution'>;
type StandaloneSourcePorts = Omit<Parameters<typeof openComputationSourceAuthorization>[0],
  'journalPort' | 'hold' | 'runValidUntil'> & Readonly<{
    journal: JournalPort;
    evidence: Pick<Evidence, 'hold' | 'abandon' | 'settle' | 'open'>;
}>;
type AuthorizationInput = ComputationSourceAuthorization & Readonly<{journalPort?: JournalPort}>;

function createCheckpointComputationSource({journal, evidence, ...owner}: StandaloneSourcePorts) {
  return {
    computationSourceAuthorization({journalPort = journal, ...source}: AuthorizationInput) {
      return openComputationSourceAuthorization({...owner, journalPort,
        hold: (runId, runDefinitionCid, reviewWire, continuationWire) =>
          evidence.hold(`effect-${runId}`, runDefinitionCid, [
            {name: 'review_projection', wire: reviewWire},
            {name: 'continuation_record', wire: continuationWire},
          ]),
      }, source);
    },
    async retainComputationSource(runId: string, runDefinitionCid: string, wire: string) {
      if (!IDENTIFIER.test(runId ?? '') || typeof runDefinitionCid !== 'string') {
        fail('InvalidComputationSourceContinuation');
      }
      const [semanticCid] = await evidence.hold(`effect-${runId}`, runDefinitionCid,
        [{name: 'source_capture', wire}]);
      return semanticCid;
    },
    // Called only by the acquisition custody owner after confirmed physical
    // close. A durable waiting/resuming Run still owns its evidence; a failed
    // pre-Checkpoint persistence has no Run row and can now retire safely.
    async retireComputationSources(runId: string) {
      if (!IDENTIFIER.test(runId ?? '')) fail('InvalidComputationSourceContinuation');
      await evidence.abandon(`effect-${runId}`);
      return evidence.settle();
    },
    async readComputationSource(view: SourceCaptureView, semanticCid: string, maxBytes?: number) {
      if (view?.prepareAttemptId !== null ||
          !['read_access', 'model_invocation'].includes(view.kind)) {
        fail('InvalidComputationSourceContinuation');
      }
      const held = await evidence.open(`effect-${view.runId}`);
      if (held.requestCid !== view.runDefinitionCid) fail('EffectContinuationRunMismatch');
      return held.bytes('source_capture', semanticCid, {maxBytes});
    },
    async computationSourceReferences(view: SourceCaptureView) {
      if (view?.prepareAttemptId !== null ||
          !['read_access', 'model_invocation'].includes(view.kind)) {
        fail('InvalidComputationSourceContinuation');
      }
      const held = await evidence.open(`effect-${view.runId}`);
      if (held.requestCid !== view.runDefinitionCid) fail('EffectContinuationRunMismatch');
      return held.held('source_capture');
    },
    async computationContinuation(view: View) {
      if (view?.kind !== 'read_access' || view.prepareAttemptId !== null) {
        fail('InvalidComputationSourceContinuation');
      }
      const held = await evidence.open(`effect-${view.runId}`);
      if (held.requestCid !== view.runDefinitionCid) fail('EffectContinuationRunMismatch');
      return held.record('continuation_record', view.continuationStateCid);
    },
  };
}

type AcquisitionAccess = Readonly<{authorization: Pick<Gate, 'authorize'>}>;
type AuthorizationArguments = Parameters<Gate['authorize']>;
type Approval = Readonly<{
  boundary: AuthorizationArguments[0]; action: 'dispatch'; basis: 'resumed_approval';
  tuple: AuthorizationArguments[1]; checkpointCid?: string;
}>;
type AcquisitionPorts = Readonly<{
  admittedReads: ReadonlyMap<string, ReadonlyMap<string, ReadApproval>>;
  journal: Readonly<{
    getPreparation(id: string): Readonly<{cancelRequested?: boolean}> | undefined;
    committedApprovalAt(checkpointCid: string): Readonly<{current: boolean}>;
  }>;
}>;

export function createCheckpointAcquisitionAccess({admittedReads, journal}: AcquisitionPorts) {
  return {
    // The source access a request's acquisition uses. For a request whose
    // read was held and approved, the adapter's current-authority check just
    // before provider I/O (and before Source Evidence) accepts that exact
    // admitted approval while it is still current and the request is not
    // cancelled; deny and allow are the source account's own. Every other
    // request uses the installed access unchanged.
    acquisitionAccess<Base extends AcquisitionAccess>(requestId: string, base: Base, occurrence?: CapturedOccurrence) {
      const key = occurrence === undefined ? 'singular' : occurrenceKey(occurrence);
      const admitted = admittedReads.get(requestId)?.get(key);
      if (admitted === undefined || occurrence !== undefined &&
          capturedValueCid(occurrence) !== capturedValueCid(admitted.acquisition)) return base;
      const same = (scope: AuthorizationArguments[1]) => (['connection', 'resource', 'operation'] as const).every(
        key => scope?.[key] === admitted.readTuple[key]);
      let originalApproval: Approval | undefined;
      const approvalCurrent = () => {
        if (admittedReads.get(requestId)?.get(key) !== admitted) return false;
        const preparation = admitted.prepareAttemptId === undefined
          ? undefined : journal.getPreparation(admitted.prepareAttemptId);
        const approvedNow = (cid: string) => {
          try {return journal.committedApprovalAt(cid).current === true;}
          catch {return false;}
        };
        return preparation?.cancelRequested !== true &&
          [admitted.checkpointCid,...admitted.earlier].filter(cid=>cid!==undefined).every(approvedNow);
      };
      const assertApprovedReadCurrent = () => {
        if (!approvalCurrent()) fail('ApprovalExpired');
      };
      const authorization = Object.freeze({
        ...base.authorization,
        async authorize(boundary: AuthorizationArguments[0], scope: AuthorizationArguments[1], options?: AuthorizationArguments[2]) {
          if (boundary === 'acquisition') originalApproval = undefined;
          const current = await base.authorization.authorize(boundary, scope,
            options);
          if (current.action === 'dispatch' || current.action === 'deny' ||
              boundary !== 'acquisition' || !same(scope)) return current;
          // The returned approval carries the exact approved read, which a
          // source adapter verifies against its own installation.
          if (!approvalCurrent()) return current;
          originalApproval = recordCheckpointApproval(Object.freeze({boundary,
            action: 'dispatch', basis: 'resumed_approval',
            tuple: Object.freeze({...scope}),
            checkpointCid: admitted.checkpointCid}), {
            checkpointCid: admitted.checkpointCid,
            earlierCheckpointCids: Object.freeze(admitted.earlier.filter(cid=>cid!==undefined)),
            // The original resume entered before this admitted read was
            // published. Both Site fences retain that same live occurrence;
            // they issue no new grant or physical request.
            assertCurrent: assertApprovedReadCurrent,
            enter: assertApprovedReadCurrent,
            readTuple: admitted.readTuple,
            physicalBinding: admitted.acquisition?.physicalBinding,
            checkedSource: admitted.acquisition?.checkedSource,
            ...(admitted.acquisition?.installationBinding === undefined ? {} :
              {installationBinding: admitted.acquisition.installationBinding}),
            ...(admitted.acquisition?.stage === undefined ? {} :
              {occurrence: occurrenceIdentity(admitted.acquisition)}),
            principalId: admitted.principalId});
          return originalApproval;
        },
      });
      // The same read's nominal decision is metadata custody, never another
      // authorization. Its consumer must validate the original facts/current.
      return Object.freeze({...base, authorization,
        originalCheckpointApproval() {
          if (originalApproval === undefined || admitted.checkpointCid === undefined) return undefined;
          if (!approvalCurrent()) fail('ApprovalExpired');
          return originalApproval;
        }});
    },

  };
}

type StandaloneModelJournal = Pick<Journal, 'persistCheckpoint' | 'submitResolution'>;
type ModelCheckpointPort = StandaloneModelJournal & Readonly<{
  modelParentResume?: Readonly<{claim: Readonly<{runId: string}>; checkpointCid: string}>;
  attachModelCallSetCheckpoint?: Journal['attachModelCallSetCheckpoint'];
}>;
type GateOptions = NonNullable<Parameters<typeof createLocalAuthorizationGate>[0]>;
type ModelApproval = Parameters<typeof installedModelCheckpointDeferral>[1];
type ModelAuthorization = ModelApproval & Readonly<{
  journalPort?: ModelCheckpointPort; attachImmediate?: boolean;
}>;
type StandaloneModelInstallation = Readonly<{
  account: Pick<GateOptions, 'accountConfig' | 'accountConstruction' | 'accountConfiguration' |
    'decisionBudget' | 'decisionTimeoutMs' | 'decide' | 'answeringAuthorities'>;
  gate: Pick<Gate, 'configurationCid' | 'contextCid'>;
  principal: string;
  contractControl: Pick<ReturnType<typeof runtimeCore>['publicationControl'], 'admitRunEvidence'>;
  evidence: Pick<Evidence, 'reference' | 'hold'>;
  journal: ModelCheckpointPort;
  authorities: NonNullable<Deferral['authorities']>;
  binding: Deferral['binding'];
  maxReviewBytes: number;
  checkpointTtlMs: number;
  now(): number;
}>;

// Model activation owns its fixed approval subject independently of the
// installed Journal and the physical custody of its review and continuation.
function bindInstalledModelAuthorization({account, gate, principal, contractControl, evidence,
  journal, authorities, binding, maxReviewBytes, checkpointTtlMs, now}: StandaloneModelInstallation) {
  return async function modelAuthorization(inputs: ModelAuthorization) {
    const {runId, runDefinitionCid, unitId, scopeCid, tuple,
    declaredResults, modelCallSet, reviewWire, continuationWire, beforeDefer,
      journalPort = journal, attachImmediate = false} = inputs;
    if (!IDENTIFIER.test(runId ?? '') || typeof unitId !== 'string' || unitId.length === 0 ||
        typeof runDefinitionCid !== 'string' || typeof scopeCid !== 'string' ||
        tuple?.operation !== 'infer' || typeof tuple.connection !== 'string' ||
        typeof tuple.resource !== 'string' || !Array.isArray(declaredResults) ||
        typeof reviewWire !== 'string' || typeof continuationWire !== 'string' ||
        typeof beforeDefer !== 'function' || typeof attachImmediate !== 'boolean' ||
        modelCallSet === null || typeof modelCallSet !== 'object') {
      fail('InvalidInstalledModelContinuation');
    }
    if (attachImmediate && journalPort !== journal &&
        (!Object.hasOwn(journalPort, 'modelParentResume') ||
         journalPort.modelParentResume?.claim?.runId !== runId ||
         typeof journalPort.modelParentResume?.checkpointCid !== 'string' ||
         !Object.hasOwn(journalPort, 'attachModelCallSetCheckpoint') ||
         typeof journalPort.attachModelCallSetCheckpoint !== 'function' ||
         journalPort.attachModelCallSetCheckpoint === journal.attachModelCallSetCheckpoint)) {
      fail('ModelImmediateCheckpointChainingUnsupported');
    }
    const port = !attachImmediate ? journalPort : {...journalPort,
      persistCheckpoint: (checkpoint: Parameters<Journal['attachModelCallSetCheckpoint']>[0]) => journalPort.attachModelCallSetCheckpoint!(checkpoint)};
    const deferral = installedModelCheckpointDeferral({contractControl, evidence, authorities,
      binding, maxReviewBytes, checkpointTtlMs, now}, {...inputs, declaredResults: Object.freeze([...declaredResults])},
      port as StandaloneModelJournal & Deferral['journal']);
    return openInstalledModelAuthorization({gate, principal,
      account: {...account, answeringAuthorities: account.answeringAuthorities ?? authorities.map(item => item.reviewerId)}},
      {scopeCid, tuple: {connection: tuple.connection, resource: tuple.resource, operation: 'infer'}}, deferral);
  };
}
