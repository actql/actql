// Optional plugin acceptance on the same normal artifact, never a new producer.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, copyFile, readFile, writeFile} from 'node:fs/promises';
import {isAbsolute, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {checkoutState} from './packed-client-packages.mjs';
import {registeredExternalPackageImages} from './initial-control-package-images.mjs';
import {prepareHealthPackages, execute} from './health-monitor-adapters.mjs';
import {verifyNodeBenchmarkPackages, nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
import {publicConsumerEnvironment, publicInstallCommand, releaseConsumerDestination,
  verifyPublicConsumer} from './release-public-install.mjs';
import {nodeReleaseIncludesProvider, verifyPackageRelease} from './package-release.mjs';
import {runLocalCheck} from './local-checks-guard.mjs';
import {adoptedDirectModelCases, expectedDirectModelResult, isAdoptedDirectModelCase} from './fixtures/direct-model-physical.fixture.mjs';

type ReleaseManifest = Awaited<ReturnType<typeof verifyPackageRelease>>;
type Command = typeof execute;
type ProviderOptions = {repository?: string; retained?: string; release?: string;
  publicRegistry?: boolean; cases?: readonly string[]; command?: Command};
type Observation = Record<string, unknown>;
type ObservationInput = {caseId: string; phase: string; pid: number; originalPid?: number; observation: Observation};
type PhaseRecord = {
  case: string; phase: string; status: 'unexecuted' | 'running' | 'passed' | 'failed'; reason?: string;
  pid?: number; actual?: Observation; consumer?: string; failure?: ReturnType<typeof nodeBenchmarkFailure>;
};
type Prepared = Awaited<ReturnType<typeof prepareHealthPackages>> | Awaited<ReturnType<typeof installRelease>>;
type ExternalPreparation = {archive: string; sha256: string; packageImages: ReturnType<typeof registeredExternalPackageImages>};
type Report = {
  source: string; phases: PhaseRecord[]; complete: boolean;
  preparations: (Omit<Prepared, 'publicPayload'> & {case: string;
    publicPayload?: Awaited<ReturnType<typeof verifyPublicConsumer>>;
    external?: ExternalPreparation})[];
  failures?: ReturnType<typeof nodeBenchmarkFailure>[]; cleanup?: ReturnType<typeof nodeBenchmarkFailure>[];
};

const registeredResponsesCase = 'registered-openai-responses';
const registeredResponsesLimitCase = 'registered-openai-responses-over-limit';
const registeredProviderCases = Object.freeze([
  'registered-project', 'registered-anthropic', 'registered-google', 'registered-mixed', 'registered-mistral',
  registeredResponsesCase,
]);
export const registeredSafetyAcceptanceCases = Object.freeze([
  'registered-openai-filter', 'registered-google-recitation', 'registered-google-blocklist',
]);
const registeredCapabilityCase = 'registered-capabilities';
const registeredCheckpointSuccesses: readonly string[] = ['registered-checkpoint', 'registered-checkpoint-https'];
const missingCheckpointOriginal = 'registered-checkpoint-missing-binding';
const revokedChangedProvider = 'registered-checkpoint-changed-route-revoked-https';
const changedHttpsProvider = 'registered-checkpoint-changed-route-https';
const changedCheckpointProvider = 'registered-checkpoint-changed-route';
const unavailableCheckpointProvider = 'registered-checkpoint-provider-unavailable';
const registeredReportedRecovery = 'registered-checkpoint-reported-response-recovery';
const rawCaptureDenied = 'registered-checkpoint-raw-denied';
const registeredCheckpointFailures: Readonly<Record<string, string>> = Object.freeze({
  [rawCaptureDenied]: 'ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED',
  [revokedChangedProvider]: 'ACTQL_E_RESUME_REVALIDATION_FAILED',
  [changedHttpsProvider]: 'ACTQL_E_RESUME_REVALIDATION_FAILED',
  [changedCheckpointProvider]: 'ACTQL_E_RESUME_REVALIDATION_FAILED',
  [missingCheckpointOriginal]: 'InvalidResolution',
  [unavailableCheckpointProvider]: 'ACTQL_E_RESUME_REVALIDATION_FAILED',
});
const checkpointFaults: Readonly<Record<string, string>> = Object.freeze({
  'registered-checkpoint-stale-lease': 'expiry',
  'registered-checkpoint-link-ack-lost': 'claim',
  'registered-checkpoint-invalidation-ack-lost': 'entry',
});
const checkpointRefusals = [...Object.keys(registeredCheckpointFailures), ...Object.keys(checkpointFaults)];
const registeredCheckpointCases = [...registeredCheckpointSuccesses, ...checkpointRefusals, registeredReportedRecovery];
const registeredInterruptionCases: readonly string[] = ['registered-response-loss', 'registered-entered-cancel'];
const registeredHttpFailures: Readonly<Record<string, number>> = Object.freeze({
  'registered-http-401': 401, 'rate-limit': 429, 'registered-http-503': 503,
});
// The default ordinary campaign already selects rate-limit and its cold read.
export const registeredAuthorityAcceptanceCases = Object.freeze([
  registeredCapabilityCase, registeredResponsesLimitCase, ...registeredCheckpointCases, ...registeredInterruptionCases,
  ...Object.keys(registeredHttpFailures).filter(id => id !== 'rate-limit'),
]);
const externalCase = 'registered-external';
const externalDuplicateCase = 'registered-external-double';
const externalCases: readonly string[] = [externalCase, externalDuplicateCase];
const externalAdapter = '@actql-acceptance/external-openai-adapter';
const registeredTerminalFailures = Object.freeze({
  'registered-length': 'truncated', 'registered-refusal': 'refusal',
  'registered-malformed-complete': 'schema_invalid', 'registered-type-invalid': 'schema_invalid',
  'registered-openai-filter': 'safety_rejected', 'registered-google-recitation': 'safety_rejected',
  'registered-google-blocklist': 'safety_rejected',
});
const registeredBindingRefusals = Object.freeze(['registered-foreign-model', 'registered-missing-routes']);
const registeredCredentialRefusals = Object.freeze(['registered-credential-reference', 'registered-credential-header']);
const registeredStartupRefusals = Object.freeze(['registered-too-late', 'registered-invalid']);
const registeredRefusalCases = Object.freeze([
  ...registeredStartupRefusals,
  ...registeredCredentialRefusals,
  ...registeredBindingRefusals,
]);
const directProviderCases: readonly string[] = adoptedDirectModelCases;
export const registeredProviderAcceptanceCases = Object.freeze([
  ...registeredProviderCases, 'registered-length', 'registered-refusal',
  'registered-malformed-complete', 'registered-type-invalid', ...registeredRefusalCases,
]);

// Assertions over the original child report only; this issues no Run authority
// or substitute provider result. The caller still owns actual process/state
// selection, same-source software verification and independent installations.
type CheckpointControl = {
  reference: {runDefinitionCid: string};
  checkpointIdentity: {checkpointId: string; checkpointCid: string; runId: string; runDefinitionCid: string};
};

// The invalid signature is submitted against the intact expiry control. The
// missing original is cancelled separately and never supplies its identity.
export function checkPackedCheckpointReplay(first: Observation, phase: string, value: Observation) {
  let expected = first;
  if (first.caseId === missingCheckpointOriginal) {
    const expiry = first.expiryControl as CheckpointControl;
    const original = first.checkpointIdentity as CheckpointControl['checkpointIdentity'];
    assert(expiry?.checkpointIdentity && original);
    assert.equal(original.runDefinitionCid, (first.reference as CheckpointControl['reference']).runDefinitionCid);
    assert.equal(expiry.checkpointIdentity.runDefinitionCid, expiry.reference.runDefinitionCid);
    assert.notEqual(expiry.reference.runDefinitionCid, original.runDefinitionCid);
    assert.notEqual(expiry.checkpointIdentity.checkpointId, original.checkpointId);
    if (phase === 'expire') expected = expiry;
    else {
      assert.equal(phase, 'approve');
      assert.equal(value.invalidSignatureReason, 'ResolutionAuthenticationFailed');
      assert.deepEqual(value.invalidSignatureTarget, expiry.checkpointIdentity);
    }
  }
  assert.deepEqual(value.reference, expected.reference);
  assert.deepEqual(value.checkpointIdentity, expected.checkpointIdentity);
  assert.equal(value.originalInputFingerprint, first.originalInputFingerprint);
  for (const field of ['adapter', 'lock', 'sdk', 'taskCid']) assert.deepEqual(value[field], first[field]);
}

export function checkPackedProviderObservation({caseId, phase, pid, originalPid, observation: value}: ObservationInput) {
  assert.equal(value.phase, phase);
  assert(Number.isSafeInteger(pid) && pid > 0);
  if (caseId === registeredReportedRecovery && phase !== caseId) {
    assert.equal(value.caseId, caseId);
    assert.equal(value.pid, pid);
    assert.notEqual(pid, originalPid);
    assert.equal(value.legacyDatabaseOpens, 0);
    const journal = value.journal as {state: string; attemptCid: string; slotCid: string; scopeCid: string};
    assert.equal(journal.state, 'SavedFailure');
    for (const cid of [journal.attemptCid, journal.slotCid, journal.scopeCid]) assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
    for (const field of ['tlsAttempts', 'peerConnections', 'posts']) assert.equal(value[field], phase === 'approve' ? 1 : 0);
    if (phase === 'approve') assert.equal(value.stoppedAfterSettlement, true);
    else {
      assert.equal(phase, 'cold');
      assert.equal(value.firstClose, 'closed');
      assert.equal(value.scopedStateFd0, true);
      assert.equal(value.credentialReads, 0);
      assert.deepEqual(value.typedResult, [{id: 'original-text', outcome: 'failed:truncated', value: null}]);
    }
    return;
  }
  if (registeredCheckpointCases.includes(caseId)) {
    assert.equal(value.caseId, caseId);
    assert.equal(value.pid, pid);
    const first = phase === caseId;
    const approved = phase === 'approve';
    const original = value.reference as {runDefinitionCid: string; authorityScopeCid: string};
    const cid = /^sha256:[0-9a-f]{64}$/u;
    const expired = phase === 'expire';
    const missingOriginal = caseId === missingCheckpointOriginal;
    const providerUnavailable = caseId === unavailableCheckpointProvider;
    const changedHttps = caseId === changedHttpsProvider || caseId === revokedChangedProvider;
    const providerChanged = caseId === changedCheckpointProvider || changedHttps;
    const rawDenied = caseId === rawCaptureDenied;
    const savedRefusal = rawDenied || providerChanged || providerUnavailable;
    const expectedFailure = approved || savedRefusal && !first ? registeredCheckpointFailures[caseId] : undefined;
    const fault = approved ? checkpointFaults[caseId] : undefined;
    const expectedPendingClose = fault === 'entry';
    const positiveCheckpoint = registeredCheckpointSuccesses.includes(caseId);
    const shouldSend = approved && positiveCheckpoint;
    assert(first || approved || expired && missingOriginal || phase === 'cold' && (positiveCheckpoint || savedRefusal));
    if (!first) assert.notEqual(pid, originalPid);
    assert.match(original.runDefinitionCid, cid);
    assert.match(original.authorityScopeCid, cid);
    assert.match(value.taskCid as string, cid);
    assert.equal(value.terminalCause, expectedFailure);
    assert.equal(value.firstClose, expectedPendingClose ? 'ClientCleanupPending' : 'closed');
    assert.equal(value.scopedStateFd0, expectedPendingClose ? undefined : true);
    for (const field of ['tlsAttempts', 'peerConnections', 'posts']) assert.equal(value[field], shouldSend ? 1 : 0);
    assert.equal(value.legacyDatabaseOpens, 0);
    assert.equal(value.enteredBeforeSend, shouldSend);
    if (fault) {
      assert.deepEqual(value.approval, value.checkpointIdentity);
      const boundary = value.boundary as {pendingRevision: number; claimRevision: number; generation: number;
        expiredAtClaimDeadline: boolean; lostAck?: string; state: Observation};
      assert(boundary);
      const {pendingRevision, claimRevision, state} = boundary;
      assert(Number.isSafeInteger(pendingRevision) && pendingRevision > 0);
      assert.equal(claimRevision, pendingRevision + 1);
      assert.equal(boundary.generation, 1);
      assert.equal(boundary.expiredAtClaimDeadline, fault === 'expiry');
      assert.equal(boundary.lostAck, fault === 'expiry' ? undefined : fault);
      // The confirmed stop belongs to the earlier published revision only.
      assert.deepEqual(state, {sameRun: true, revision: claimRevision, dispatchReserved: true,
        physicalStartClaimed: true, signedResolution: true, resuming: true, publishedStatus: 'running',
        publishedRevision: pendingRevision, publishedStop: 'confirmed', scopePresent: true,
        ordinalPresent: fault === 'entry', attemptMatches: fault === 'entry',
        settlementPresent: false, enteredEvidenceMatches: null});
    } else assert.equal(value.boundary, undefined);
    assert.equal(value.credentialReads, shouldSend ? 1 : 0);
    if (caseId === revokedChangedProvider) assert.equal(value.readRevokedInfer, approved);
    if (changedHttps) {
      assert.equal(value.intentConflict, approved ? 'intent' : undefined);
    }
    if (providerUnavailable || providerChanged) {
      assert.equal(value.reviewRetired, phase === 'cold' ? true : undefined);
      assert.match(value.originalInputFingerprint as string, cid);
      assert.equal(value.activeSelector, !first && providerUnavailable ? 'replacement-selector' : 'fixture-selector');
      assert.equal(value.resolvedModel, !first ? 'replacement-chat' : 'fixture-chat');
      assert.equal(value.unavailableProviderTerminal, approved && providerUnavailable ? 'failed' : undefined);
      assert.deepEqual(value.registeredEvidence, []);
      if (approved) assert.deepEqual(value.approval, value.checkpointIdentity);
    } else {
      assert.equal(value.originalInputFingerprint, undefined);
      assert.equal(value.activeSelector, undefined);
    }
    assert.equal(value.invalidSignatureReason, approved
      ? 'ResolutionAuthenticationFailed' : undefined);
    if (missingOriginal && !first) {
      const evidence = value.missingBindingEvidence as {originalSha256: string; admittedSha256: string} | undefined;
      assert(evidence !== undefined);
      assert.match(evidence.originalSha256, cid);
      assert.match(evidence.admittedSha256, cid);
      assert.notEqual(evidence.originalSha256, evidence.admittedSha256);
      assert.deepEqual(value.missingOriginalExit, {
        trigger: expired ? 'expire' : 'cancel', status: 'cancelled', checkpointListed: false,
      });
    } else {
      assert.equal(value.missingBindingEvidence, undefined);
      assert.equal(value.missingOriginalExit, undefined);
    }
    const approval = value.approval as {runDefinitionCid: string} | undefined;
    assert.equal(approval?.runDefinitionCid, approved && !missingOriginal ? original.runDefinitionCid : undefined);
    assert.deepEqual(value.usageCounts, {authorize: 0, capture: 0, record: 0});
    if (positiveCheckpoint) {
      const identity = value.checkpointIdentity as {checkpointId: string; checkpointCid: string; runId: string; runDefinitionCid: string};
      assert(typeof identity?.checkpointId === 'string' && identity.checkpointId.length > 0);
      assert.match(identity.checkpointCid, cid);
      assert(typeof identity.runId === 'string' && identity.runId.length > 0);
      assert.equal(identity.runDefinitionCid, original.runDefinitionCid);
      if (approved) assert.deepEqual(approval, identity);
      assert.equal(value.reviewRetired, phase === 'cold' ? true : undefined);
    }
    if (savedRefusal && !first) {
      if (approved) assert.deepEqual(approval, value.checkpointIdentity);
      const terminal = value.journal as {runId: string; revision: number};
      assert(terminal && Number.isSafeInteger(terminal.revision) && terminal.revision > 0);
      assert.deepEqual(terminal, {runId: (value.checkpointIdentity as {runId: string}).runId, revision: terminal.revision,
        status: 'failed', physicalStop: 'confirmed', resultAvailable: false});
      assert.deepEqual(value.registeredEvidence, []);
    }
    if (shouldSend || phase === 'cold' && !savedRefusal) {
      const settlement = value.settlement as {slotCid: string; attemptCid: string};
      assert.match(settlement.slotCid, /^sha256:[0-9a-f]{64}$/u);
      assert.match(settlement.attemptCid, /^sha256:[0-9a-f]{64}$/u);
      assert.deepEqual(value.attempts, [{attempt_cid: settlement.attemptCid, state: 'SavedSuccess'}]);
      assert.deepEqual(value.typedResult, [{id: 'original-text', outcome: 'ok', value: {answer: true}}]);
      const evidence = value.registeredEvidence as {
        attemptCid: string; slotCid: string; providerId: string; modelTaskCid: string;
        state: string; rawHoldingCid: string; invocationCid: string; accountingCid: string;
        objects: {cid: string; byteCount: number}[];
      }[];
      assert.equal(evidence.length, 1);
      const [saved] = evidence;
      assert.deepEqual([saved.attemptCid, saved.slotCid, saved.providerId, saved.modelTaskCid, saved.state],
        [settlement.attemptCid, settlement.slotCid, 'models/http', value.taskCid, 'SavedSuccess']);
      for (const original of [saved.rawHoldingCid, saved.invocationCid, saved.accountingCid]) assert.match(original, cid);
      assert.equal(saved.objects.length, 2);
      assert.notEqual(saved.objects[0].cid, saved.objects[1].cid);
      for (const object of saved.objects) {
        assert.match(object.cid, cid);
        assert(Number.isSafeInteger(object.byteCount) && object.byteCount > 0 && object.byteCount <= 16384);
      }
    } else {
      assert.deepEqual(value.attempts, []);
      assert.equal(value.typedResult, undefined);
      assert.equal(value.settlement, undefined);
      assert.equal(value.usageEvidence, undefined);
      if (positiveCheckpoint) assert.deepEqual(value.registeredEvidence, []);
    }
    return;
  }
  const timeout = caseId.startsWith('timeout-');
  if (registeredInterruptionCases.includes(caseId) || timeout) {
    const cold = phase === 'cold';
    const cancelled = caseId === 'registered-entered-cancel';
    assert(cold || phase === caseId);
    const start = cold ? 0 : 1;
    const cid = /^sha256:[0-9a-f]{64}$/u;
    if (timeout) {
      assert.equal(value.timeoutMode, caseId.slice('timeout-'.length));
      assert.equal(value.preserveOriginalState, true);
    } else assert.equal(value.interruption, cancelled ? 'entered-cancel' : 'response-loss');
    assert.equal(value.pid, pid);
    assert.equal(value.firstCloseReturned, true);
    assert.equal(value.aliveScopedFD0, true);
    assert.equal(value.registeredSdk, true);
    assert.equal(value.projectCredential, true);
    for (const field of ['calls', 'projectTlsConnects', 'originalModelStarts', 'interruptionCredentialReads']) {
      assert.equal(value[field], start);
    }
    assert.match(value.originalRunDefinitionCid as string, cid);
    const journal = value.unknownJournal as {
      state: string; settled: boolean; scopeCid: string; slotCid: string; attemptCid: string; providerBindingCid: string;
      evidence: Record<string, string>;
    };
    assert.equal(journal.state, 'EnteredUnknown');
    assert.equal(value.registeredEvidence, undefined);
    assert.equal(journal.settled, false);
    assert(journal.evidence !== undefined);
    assert.deepEqual(Object.keys(journal.evidence).sort(), [
      'model_attempt_accounting', 'model_attempt_outcome', 'model_call_attempt', 'model_dispatch_authority',
    ]);
    for (const id of Object.values(journal.evidence)) assert.match(id, cid);
    for (const id of [journal.scopeCid, journal.slotCid, journal.attemptCid, journal.providerBindingCid]) assert.match(id, cid);
    const control = value.unknownControl as {revision: number; cancellation_requested: boolean; physical_stop: string};
    assert(Number.isSafeInteger(control.revision) && control.revision >= 0);
    assert.equal(control.cancellation_requested, cancelled);
    assert.equal(control.physical_stop, 'confirmed');
    const cancellation = value.cancellation as {kind: string; revision: number;
      cancelRef: {runDefinitionCid: string; expectedRevision: number}} | undefined;
    if (cancelled) {
      assert.equal(cancellation?.kind, 'accepted');
      assert.equal(cancellation.cancelRef.runDefinitionCid, value.originalRunDefinitionCid);
      assert.equal(cancellation.revision, cancellation.cancelRef.expectedRevision + 1);
      assert.equal(control.revision, cancellation.revision + 1);
    } else assert.equal(cancellation, undefined);
    assert.equal(value.originalSavedFirst, undefined);
    if (cold) {
      assert.notEqual(pid, originalPid);
      assert.equal(value.originalUnknown, true);
      assert.equal(value.zeroResend, true);
      assert.equal(value.responseClosedBeforeFirstClose, undefined);
    } else {
      assert.equal(value.tasks, 1);
      assert.equal(value.requests, 1);
      if (!timeout || phase === 'timeout-call') assert.equal(value.responseClosedBeforeFirstClose, true);
      if (phase === 'timeout-call') {
        assert(typeof value.continuousWrites === 'number' && Number.isSafeInteger(value.continuousWrites) && value.continuousWrites >= 2 && value.continuousWrites < 128);
      }
    }
    return;
  }
  if (registeredBindingRefusals.includes(caseId)) {
    assert.equal(phase, caseId);
    assert.deepEqual(value, {phase, pid, rejected: 'InvalidInstalledModelSdkInstallation', registrationCalls: 0, credentialReads: 0,
      tlsAttempts: 0, peerConnections: 0, calls: 0, modelStarts: 0, modelScopes: 0,
      modelAttempts: 0, aliveScopedFD0: true, usageAuthorizations: 0, usageCaptures: 0});
    return;
  }
  if (registeredCredentialRefusals.includes(caseId)) {
    assert.equal(phase, caseId);
    assert.deepEqual(value, {phase, rejected: 'RegisteredSdkCredentialMismatch', credentialReads: 0,
      tlsAttempts: 0, peerConnections: 0, calls: 0, modelStarts: 0, modelScopes: 0, modelAttempts: 0,
      aliveScopedFD0: true, usageCaptures: 0});
    return;
  }
  if (registeredStartupRefusals.includes(caseId)) {
    assert.equal(phase, caseId);
    const tooLate = caseId === 'registered-too-late';
    assert.deepEqual(value, {phase, startupRefused: true, registrations: 0, calls: 0,
      peerTcpAccepts: 0, peerTlsHandshakes: 0, rejected: tooLate ? 'InitialControlSdkImageUnavailable' : 'InvalidInstalledModelSdkInstallation',
      adoptedStateIntact: true, rejectedStateAbsent: true, aliveScopedFD0: true,
      ...(!tooLate ? {defaultOpened: true, firstCloseReturned: true} : {})});
    return;
  }
  assert.equal(value.firstCloseReturned, true); assert.equal(value.aliveScopedFD0, true);
  if (isAdoptedDirectModelCase(caseId)) {
    const cold = phase === 'cold';
    const responseLost = caseId.endsWith('-response-loss');
    const incompleteRaw = caseId === 'direct-partial-raw';
    const rateLimited = caseId.endsWith('-rate-limit');
    const completeRefusal = rateLimited || caseId.endsWith('-complete-refusal');
    const unknown = responseLost || incompleteRaw;
    assert.equal(value.directHttp, true);
    assert.equal(value.adoptedProject, true);
    assert.equal(value.registeredSdk, undefined);
    if (completeRefusal) assert.equal(value.usageCaptures, 0);
    const dependencyClosure = value.directDependencyClosure as Readonly<{packages: number; sha256: string}>;
    assert(dependencyClosure && Number.isSafeInteger(dependencyClosure.packages) && dependencyClosure.packages > 0);
    assert.match(dependencyClosure.sha256, /^[a-f0-9]{64}$/u);
    assert(typeof value.originalRunDefinitionCid === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value.originalRunDefinitionCid));
    assert(typeof value.originalAuthorityScopeCid === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value.originalAuthorityScopeCid));
    if (caseId === 'direct-raw-denied') {
      assert.equal(value.originalTerminalStatus, 'failed');
      assert.equal(value.directResultRefusal, 'ResultUnavailable');
      assert.equal(value.directResult, undefined);
      assert.equal(value.directRaw, undefined);
      const evidence = value.directJournal as Record<string, unknown>;
      assert.deepEqual(Object.keys(evidence).sort(),
        ['checkpointCid', 'code', 'physicalStop', 'resolutionCid', 'resultAvailable', 'revision', 'runId']);
      for (const field of ['runId', 'checkpointCid', 'resolutionCid']) {
        assert.match(evidence[field] as string, /^sha256:[0-9a-f]{64}$/u);
      }
      assert(Number.isSafeInteger(evidence.revision));
      assert.deepEqual([evidence.code, evidence.physicalStop, evidence.resultAvailable],
        ['ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED', 'confirmed', false]);
      for (const field of ['calls', 'peerTcpAccepts', 'peerTlsHandshakes', 'peerSocketCloses', 'directDnsStarted',
        'directDnsCompleted', 'modelCredentialReads', 'originalModelStarts']) assert.equal(value[field], 0, field);
      assert.equal(value.egressChecks, cold ? 0 : 1);
      if (cold) assert.notEqual(pid, originalPid);
      else assert.equal(value.checkedWithoutPhysicalWork, true);
      return;
    }
    assert.equal(value.originalTerminalStatus, unknown ? 'needs_reconciliation' : 'succeeded');
    const journal = value.directJournal;
    assert(journal !== null && typeof journal === 'object' && !Array.isArray(journal));
    const original = journal as Readonly<{runId: string; scopeCid: string; slotCid: string; attemptCid: string; state: string}>;
    assert.deepEqual(Object.keys(original).sort(), ['attemptCid', 'runId', 'scopeCid', 'slotCid', 'state']);
    assert.match(original.runId, /^sha256:[0-9a-f]{64}$/u);
    for (const cid of [original.scopeCid, original.slotCid, original.attemptCid]) assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(original.state, unknown ? 'EnteredUnknown' : completeRefusal ? 'SavedFailure' : 'SavedSuccess');
    assert.equal(value.directResultRefusal, unknown ? 'ResultUnavailable' : undefined);
    if (unknown) assert.equal(value.directResult, undefined);
    else {
      const result = value.directResult as {ref?: {namespaceId?: unknown}} | undefined;
      const namespaceId = result?.ref?.namespaceId;
      assert(typeof namespaceId === 'string' && namespaceId.length > 0);
      assert.deepEqual(result, {
        ref: {namespaceId, authorityScopeCid: value.originalAuthorityScopeCid,
          runDefinitionCid: value.originalRunDefinitionCid},
        ...expectedDirectModelResult(caseId),
      });
    }
    assert.equal(value.directPeerClosedBeforeFirstClose, unknown && !cold ? true : undefined);
    assert.equal(value.directRawAbsent, responseLost ? true : undefined);
    if (responseLost) assert.equal(value.directRaw, undefined);
    else {
      const raw = value.directRaw as Readonly<{holdingCid: string; storeAuthorityCid: string; linkCid?: string; objectCids: string[]}>;
      assert.match(raw.storeAuthorityCid, /^sha256:[0-9a-f]{64}$/u);
      const holding = JSON.stringify({attempt: 1, attempt_cid: original.attemptCid, phase: 'entered',
        role: 'model_raw_response', run_definition_cid: value.originalRunDefinitionCid, scope_cid: original.scopeCid,
        slot_cid: original.slotCid, store_authority_cid: raw.storeAuthorityCid, version: 'actql-model-scoped-private-holding/0.1'});
      assert.equal(raw.holdingCid, 'sha256:' + createHash('sha256').update(holding).digest('hex'));
      const objects = incompleteRaw ? 1 : 2;
      assert.equal(raw.objectCids.length, objects);
      assert.equal(new Set(raw.objectCids).size, objects);
      for (const cid of [raw.holdingCid, ...raw.objectCids]) assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
      if (incompleteRaw) assert.equal(raw.linkCid, undefined);
      else assert.match(raw.linkCid as string, /^sha256:[0-9a-f]{64}$/u);
    }
    const resolved = !cold && !responseLost ? 1 : 0;
    assert.deepEqual([value.directDnsStarted, value.directDnsCompleted, value.peerServerName],
      [resolved, resolved, resolved === 1 ? 'localhost' : null]);
    for (const field of ['calls', 'peerTcpAccepts', 'peerTlsHandshakes', 'peerSocketCloses',
      'modelCredentialReads', 'originalModelStarts']) assert.equal(value[field], cold ? 0 : 1, field);
    if (cold) {
      assert.notEqual(pid, originalPid);
      assert.equal(value.egressChecks, 0);
      if (unknown) {
        assert.equal(value.originalUnknown, true);
        assert.equal(value.zeroResend, true);
        assert.equal(value.originalSavedFirst, undefined);
      } else assert.equal(value.originalSavedFirst, true);
    } else {
      assert.equal(value.checkedWithoutPhysicalWork, true);
      if (!unknown && !completeRefusal) {
        assert.match(value.usageEvidenceCid as string, /^sha256:[0-9a-f]{64}$/u);
      }
    }
    return;
  }
  if (caseId === registeredCapabilityCase) {
    assert.equal(value.projectCredential, true);
    assert.equal(value.registeredSdk, true);
    assert.deepEqual(value.capabilityRoutes, ['fixture-chat', 'fixture-unsupported']);
    assert.match(value.originalRunDefinitionCid as string, /^sha256:[0-9a-f]{64}$/u);
    const journal = value.capabilityJournal as Readonly<{supported: {providerBindingCid: string; savedAttempts: number;
      attemptCid?: string; entrySha256?: string; settlementSha256?: string}}>;
    assert.match(journal.supported.providerBindingCid, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(journal.supported.savedAttempts, 1);
    if (phase === registeredCapabilityCase || phase === 'cold') {
      const unavailable = {
        verdict: 'verified', runnable: {verdict: 'no', reasons: [{code: 'implementation_limit'}]},
        addedRuns: 0, physicalStarts: 0, credentialReads: 0, tlsConnects: 0, calls: 0, registrations: 0,
      };
      assert.deepEqual(value.registeredCapabilityCheck, phase === registeredCapabilityCase
        ? {...unavailable, runnable: {verdict: 'yes', reasons: []}}
        : unavailable);
      assert.deepEqual(value.unsupportedCapabilityCheck, phase === registeredCapabilityCase ? unavailable : undefined);
    }
    if (phase === registeredCapabilityCase) {
      assert.equal(value.tasks, 2);
      for (const field of ['calls', 'requests', 'projectTlsConnects', 'originalModelStarts']) {
        assert.equal(value[field], 1);
      }
      const evidence = value.registeredEvidence as {attemptCid: string; state: string; accountingCid: string}[];
      assert.equal(evidence.length, 1);
      assert.equal(evidence[0].attemptCid, journal.supported.attemptCid);
      assert.equal(evidence[0].state, 'SavedSuccess');
      assert.match(evidence[0].accountingCid, /^sha256:[0-9a-f]{64}$/u);
      assert(Number.isSafeInteger(value.capabilityCredentialReads) && (value.capabilityCredentialReads as number) > 0);
    } else {
      assert.notEqual(pid, originalPid);
      for (const field of ['calls', 'projectTlsConnects', 'originalModelStarts', 'capabilityCredentialReads']) {
        assert.equal(value[field], 0);
      }
    }
    assert.equal(value.deniedCredentialReads, 0);
    if (phase === 'changed-route' || phase === 'retained-unbound') {
      assert.equal(value.historicalSavedAfterChange, true);
      for (const identity of [journal.supported.attemptCid, journal.supported.entrySha256,
        journal.supported.settlementSha256]) assert.match(identity as string, /^sha256:[0-9a-f]{64}$/u);
    }
    if (phase === 'retained-unbound') {
      assert(value.replayedSubmissionRef);
      assert.equal(value.changedIssue, 'SubmissionConflict');
      assert.equal(value.changedReason, 'intent');
      const evidence = value.missingBindingEvidence as {originalSha256: string; admittedSha256: string} | undefined;
      assert(evidence !== undefined);
      for (const identity of [evidence.originalSha256, evidence.admittedSha256]) assert.match(identity, /^sha256:[0-9a-f]{64}$/u);
      assert.notEqual(evidence.originalSha256, evidence.admittedSha256);
    } else {
      const refusal = value.deniedSubmission as {kind: string; intentCid: string; submissionRef: object; problem: {code: string}};
      assert.equal(refusal.kind, 'preparation_failed');
      assert.equal(refusal.problem.code, 'InstalledModelStructuredModelUnsupported');
      assert.match(refusal.intentCid, /^sha256:[0-9a-f]{64}$/u);
      assert(refusal.submissionRef);
      assert(!Object.hasOwn(refusal, 'admission'));
      if (phase === 'changed-route') {
        assert.equal(value.changedIssue, 'SubmissionPreparationFailed');
        assert.equal(value.changedReason, refusal.problem.code);
        assert.notDeepEqual(refusal.submissionRef, value.replayedSubmissionRef);
        assert(value.replayedSubmissionRef);
      }
      if (phase === 'cold') assert.equal(value.originalSavedFirst, true);
    }
    return;
  }
  if (caseId === externalDuplicateCase) {
    assert.equal(value.registeredSdk, true);
    assert.equal(value.externalTerminal, 'failed');
    assert.equal(value.externalResultIssue, 'ResultUnavailable');
    for (const name of ['externalAdapterCid', 'externalLockCid', 'originalRunDefinitionCid']) {
      assert.match(value[name] as string, /^sha256:[a-f0-9]{64}$/u);
    }
    for (const name of ['calls', 'projectTlsConnects', 'externalTcp', 'externalCredentialReads',
      'originalModelStarts', 'usageCaptures', 'usageAuthorizations']) assert.equal(value[name], 0, name);
    assert.deepEqual(value.registeredEvidence, []);
    if (phase === 'cold') {
      assert.notEqual(pid, originalPid);
      assert.equal(value.originalFailureObserved, true);
      assert.equal(value.interceptedFetches, 0);
      assert.equal(value.additionalIssue, undefined);
    } else {
      assert.equal(value.interceptedFetches, 2);
      assert.equal(value.additionalIssue, 'SdkAdditionalRequestRefused');
    }
    return;
  }
  if (Object.hasOwn(registeredHttpFailures, caseId)) {
    const cold = phase === 'cold';
    const status = registeredHttpFailures[caseId];
    assert(cold || phase === caseId);
    assert.equal(value.pid, pid);
    assert.equal(value.httpStatus, status);
    assert.equal(value.terminalFailure, status === 429 ? 'rate_limit' : 'provider_error');
    assert.equal(value.registeredSdk, true);
    assert.equal(value.projectCredential, true);
    const start = cold ? 0 : 1;
    for (const field of ['calls', 'projectTlsConnects', 'originalModelStarts', 'completedHttpFailures',
      'failureCredentialReads']) assert.equal(value[field], start);
    const cid = /^sha256:[0-9a-f]{64}$/u;
    assert.match(value.originalRunDefinitionCid as string, cid);
    const journal = value.failureJournal as {
      state: string; settled: boolean; settledAt: string; scopeCid: string; slotCid: string;
      attemptCid: string; providerBindingCid: string;
      evidence: Record<string, {cid: string; holdingCid: string}>;
      raw: {cid: string; holdingCid: string; recordCid: string};
    };
    assert.equal(journal.state, 'SavedFailure');
    assert.equal(journal.settled, true);
    assert(Number.isFinite(Date.parse(journal.settledAt)));
    for (const id of [journal.scopeCid, journal.slotCid, journal.attemptCid, journal.providerBindingCid]) assert.match(id, cid);
    assert.deepEqual(Object.keys(journal.evidence).sort(), ['model_attempt_accounting', 'model_attempt_outcome',
      'model_call_attempt', 'model_capture_bundle', 'model_dispatch_authority', 'model_raw_response', 'model_slot_capture']);
    assert.equal(journal.raw.cid, journal.evidence.model_raw_response.cid);
    assert.match(journal.raw.holdingCid, cid);
    assert.match(journal.raw.recordCid, cid);
    for (const evidence of Object.values(journal.evidence)) {
      assert.match(evidence.cid, cid);
      assert.match(evidence.holdingCid, cid);
    }
    assert.equal(value.originalUnknown, undefined);
    if (cold) {
      assert.notEqual(pid, originalPid);
      assert.equal(value.originalSavedFirst, true);
    } else {
      assert.equal(value.tasks, 1);
      assert.equal(value.requests, 1);
    }
    return;
  }
  if (Object.hasOwn(registeredTerminalFailures, caseId)) {
    const failure = registeredTerminalFailures[caseId as keyof typeof registeredTerminalFailures];
    assert.equal(value.terminalFailure, failure);
    const evidence = value.registeredEvidence as {
      attemptCid: string; slotCid: string; modelTaskCid: string; providerId: string; state: string; outcomeCid: string;
      objects: {cid: string; byteCount: number}[];
    }[];
    assert.equal(evidence.length, 1);
    const [entry] = evidence;
    assert.deepEqual([entry.providerId, entry.state], ['models/http', 'SavedFailure']);
    assert.match(entry.outcomeCid, /^sha256:[0-9a-f]{64}$/u);
    for (const id of [entry.attemptCid, entry.slotCid, entry.modelTaskCid]) assert.match(id, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(entry.objects.length, 1);
    assert.match(entry.objects[0].cid, /^sha256:[0-9a-f]{64}$/u);
    assert(Number.isSafeInteger(entry.objects[0].byteCount) && entry.objects[0].byteCount > 0);
    assert.equal(value.registeredSdk, true);
    assert.equal(value.projectCredential, true);
    assert.equal(value.maxCalls, 1);
    assert.match(value.originalRunDefinitionCid as string, /^sha256:[0-9a-f]{64}$/u);
    if (phase === 'cold') {
      assert.notEqual(pid, originalPid);
      assert.equal(value.originalSavedFirst, true);
      for (const field of ['calls', 'projectTlsConnects', 'originalModelStarts']) assert.equal(value[field], 0);
    } else {
      for (const field of ['tasks', 'requests', 'calls', 'projectTlsConnects', 'originalModelStarts']) assert.equal(value[field], 1);
    }
    return;
  }
  if (caseId === registeredResponsesLimitCase) {
    const refusal = value.deniedSubmission as {kind: string; intentCid: string; submissionRef: object; problem: {code: string; classification: string}};
    assert.equal(refusal.kind, 'preparation_failed');
    assert.equal(refusal.problem.code, 'ClientProgramInvalidInput');
    assert.equal(refusal.problem.classification, 'invalid_input');
    assert.match(refusal.intentCid, /^sha256:[0-9a-f]{64}$/u);
    assert(refusal.submissionRef);
    assert(!Object.hasOwn(refusal, 'admission'));
    assert.deepEqual(value.refusedWork, {modelStarts: 0, credentialReads: 0, tlsAttempts: 0, peerConnections: 0,
      calls: 0, modelScopes: 0, modelAttempts: 0, usageCaptures: 0});
  }
  if (registeredProviderCases.includes(caseId) || caseId === externalCase || caseId === registeredResponsesLimitCase) {
    const mixed = caseId === 'registered-mixed', calls = mixed ? 2 : 1;
    assert.equal(value.registeredSdk, true);
    assert.equal(value.projectCredential, true);
    assert.match(value.originalRunDefinitionCid as string, /^sha256:[0-9a-f]{64}$/u);
    assert(Array.isArray(value.registeredEvidence));
    assert.equal(value.registeredEvidence.length, calls);
    assert.equal(new Set(value.registeredEvidence.map(attempt => attempt.attemptCid)).size, calls);
    assert.equal(new Set(value.registeredEvidence.map(attempt => attempt.modelTaskCid)).size, calls);
    assert.deepEqual(value.registeredEvidence.map(attempt => attempt.providerId).sort(),
      mixed ? ['models/http', 'models/messages'] : ['models/http']);
    for (const attempt of value.registeredEvidence) {
      assert.equal(attempt.state, 'SavedSuccess');
      for (const field of ['attemptCid', 'modelTaskCid', 'rawHoldingCid', 'invocationCid', 'accountingCid']) assert.match(attempt[field], /^sha256:[0-9a-f]{64}$/u);
    }
    if (mixed) assert.deepEqual(value.mixedProviders, ['models/http', 'models/messages']);
    else assert.equal(value.maxCalls, 1);
    if (phase === 'cold') {
      assert.notEqual(pid, originalPid);
      for (const field of ['calls', 'projectTlsConnects', 'originalModelStarts']) assert.equal(value[field], 0);
      assert.equal(value.originalSavedFirst, true);
      if (mixed) assert.deepEqual(value.dispatchedProviders, []);
    } else {
      for (const field of ['calls', 'tasks', 'requests', 'projectTlsConnects', 'originalModelStarts']) assert.equal(value[field], calls);
      if (mixed) assert.deepEqual(value.dispatchedProviders, value.mixedProviders);
      else assert.equal(value.usageMode, 'reported');
    }
    return;
  }
  const singleReported = caseId === 'project-key';
  const usage = singleReported ? 'reported' : caseId.startsWith('usage-') ? caseId.slice(6) : undefined;
  if (usage === 'reported') assert.equal(value.maxCalls, 1);
  if (usage !== undefined) {
    const count = phase === 'cold' ? 0 : 1;
    assert.equal(value.originalModelStarts, count);
    assert.match(value.originalRunDefinitionCid as string, /^sha256:[0-9a-f]{64}$/u);
    assert(Array.isArray(value.registeredEvidence));
    assert.equal(value.registeredEvidence.length, 1);
    const [attempt] = value.registeredEvidence;
    assert.equal(attempt.providerId, 'models/http');
    for (const field of ['attemptCid', 'modelTaskCid', 'slotCid', 'rawHoldingCid', 'invocationCid', 'accountingCid']) {
      assert.match(attempt[field], /^sha256:[0-9a-f]{64}$/u);
    }
    assert.equal(attempt.state, 'SavedSuccess');
  }
  assert.equal(value.registeredSdk, true);
  assert.equal(value.projectCredential, true);
  assert.equal(value.projectTlsConnects, phase === 'cold' || phase === 'missing-key' ? 0 : phase === 'warm' ? 2 : 1);
  if (caseId === 'missing-key') {
    assert.equal(value.credentialRefused, true);
    assert.deepEqual(value.credentialTerminal, {status: 'failed', code: 'ACTQL_E_CREDENTIAL_UNAVAILABLE',
      physicalStop: 'confirmed', resultAvailable: false});
    assert(typeof value.originalRunDefinitionCid === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value.originalRunDefinitionCid));
    assert.equal(value.calls, 0);
    if (phase === 'cold') {
      assert.notEqual(pid, originalPid, 'Cold observation requires a distinct original process');
      assert.equal(value.originalSavedFirst, undefined);
    } else {
      assert.equal(phase, 'missing-key');
      assert.equal(value.requests, 1);
    }
  } else if (caseId === 'warm') {
    assert(phase === 'warm' || phase === 'cold');
    const originals = value.warmOriginals as {runDefinitionCid: string; evidence: {attemptCid: string;
      modelTaskCid: string; providerId: string; slotCid: string; rawHoldingCid: string; invocationCid: string; accountingCid: string; state: string}}[];
    assert(Array.isArray(originals));
    assert.equal(originals.length, 2);
    const cid = /^sha256:[0-9a-f]{64}$/u;
    for (const {runDefinitionCid, evidence} of originals) {
      for (const field of [runDefinitionCid, evidence.attemptCid, evidence.modelTaskCid, evidence.slotCid,
        evidence.rawHoldingCid, evidence.invocationCid, evidence.accountingCid]) assert.match(field, cid);
      assert.equal(evidence.providerId, 'models/http');
      assert.equal(evidence.state, 'SavedSuccess');
    }
    assert.notEqual(originals[0].runDefinitionCid, originals[1].runDefinitionCid);
    for (const field of ['attemptCid', 'modelTaskCid', 'rawHoldingCid'] as const) {
      assert.notEqual(originals[0].evidence[field], originals[1].evidence[field]);
    }
    if (phase === 'warm') {
      assert.equal(value.tasks, 2); assert.equal(value.requests, 2); assert.equal(value.calls, 2);
    } else {
      assert.notEqual(pid, originalPid);
      assert.deepEqual([value.calls, value.originalSavedFirst], [0, true]);
    }
  } else if (phase === 'cold') {
    assert.notEqual(pid, originalPid, 'Cold observation requires a distinct original process');
    assert.equal(value.calls, 0);
    assert.equal(value.originalSavedFirst, true);
  } else {
    assert.equal(value.usageMode, usage);
    for (const field of ['tasks', 'requests', 'calls']) assert.equal(value[field], 1);
  }
}

export async function runPackedProviderAI(root: string, {repository = fileURLToPath(new URL('../', import.meta.url)),
  retained = process.env.ACTQL_PACKED_CLIENT_PACKAGES,
  release = process.env.ACTQL_PACKED_PROVIDER_RELEASE, publicRegistry = false, cases, command = execute}: ProviderOptions = {}) {
  const software = release ?? retained;
  assert(isAbsolute(root) && typeof software === 'string' && isAbsolute(software) &&
    (release === undefined || retained === undefined),
  'Require fresh external output and one original, matching package cohort');
  assert(!process.env.NODE_PATH && !process.env.NODE_OPTIONS &&
    !process.env.ACTQL_LOCAL_SOURCE_PROFILE && !process.env.ACTQL_LOCAL_EFFECT_PROFILE,
  'Normal plugin acceptance refuses runtime overlays');
  const source = checkoutState(repository);
  assert(source.clean, 'Normal plugin acceptance requires clean fixed source');
  if (process.env.GITHUB_SHA) assert.equal(source.revision, process.env.GITHUB_SHA);
  const releaseSelected = release === undefined ? undefined : await readSelectedRelease(release);
  assert(!publicRegistry || releaseSelected !== undefined, 'Public Provider install requires an original release');
  if (releaseSelected !== undefined) {
    const {manifest} = releaseSelected;
    assert.equal(manifest.sourceSha, source.revision);
    assert(nodeReleaseIncludesProvider(manifest.cohort.packages), 'Provider acceptance requires the explicit five-package cohort');
  }
  root = await releaseConsumerDestination(root, [repository, software]);
  await mkdir(root);
  const raw = join(root, 'raw'), casesRoot = join(root, 'cases');
  await mkdir(raw); await mkdir(casesRoot);
  // Each timeout cold read observes its own entered original, never a Saved
  // success or a replacement request. Its state and profile stay in that case.
  const available = [['warm', 'cold'], ['missing-key', 'cold'], ['project-key', 'cold'], ['rate-limit', 'cold'],
    ['usage-reported', 'cold'], ['usage-zero'], ['usage-absent'],
    ['timeout-headers', 'cold'], ['timeout-body', 'cold'], ['timeout-call', 'cold']];
  const selections = cases === undefined ? available : [...available,
    ...[...registeredProviderCases, ...externalCases, ...registeredInterruptionCases].map(id => [id, 'cold']),
    ...Object.keys(registeredHttpFailures).filter(id => id !== 'rate-limit').map(id => [id, 'cold']),
    [registeredResponsesLimitCase, 'cold'],
    [registeredCapabilityCase, 'cold', 'changed-route', 'retained-unbound'],
    ...[...registeredCheckpointSuccesses, registeredReportedRecovery].map(id => [id, 'approve', 'cold']),
    ...checkpointRefusals.map(id =>
      id === missingCheckpointOriginal ? [id, 'approve', 'expire']
        : [rawCaptureDenied, changedCheckpointProvider, changedHttpsProvider, revokedChangedProvider, unavailableCheckpointProvider].includes(id)
          ? [id, 'approve', 'cold'] : [id, 'approve']),
    ...directProviderCases.map(id => [id, 'cold']),
    ...Object.keys(registeredTerminalFailures).map(id => [id, 'cold']),
    ...registeredRefusalCases.map(id => [id])].filter(([id]) => cases.includes(id));
  if (cases !== undefined) assert(cases.length > 0 && selections.length === cases.length,
    'Every selected provider case must match once');
  const hasDirect = selections.some(([id]) => directProviderCases.includes(id));
  assert(!hasDirect || releaseSelected === undefined,
    'Direct HTTP acceptance requires the standard retained Client cohort');
  const report: Report = {source: source.revision, preparations: [],
    phases: selections.flatMap(phases => phases.map(phase => ({case: phases[0], phase, status: 'unexecuted',
      reason: phase === 'cold' ? 'Requires the same original case and its confirmed first close' : 'Requires a fresh verified installation'}))),
    complete: false};
  const preparedCases: Prepared[] = [], failures: unknown[] = [], cleanup: unknown[] = [];
  const env = Object.fromEntries(['PATH', 'LANG', 'LC_ALL', 'LC_CTYPE', 'TZ', 'TMPDIR']
    .filter(key => typeof process.env[key] === 'string').map(key => [key, process.env[key]]));
  const runCase = async (phases: string[]) => {
    const id = phases[0], caseRoot = join(casesRoot, id), caseRaw = join(raw, id);
    const direct = directProviderCases.includes(id);
    await mkdir(caseRoot); await mkdir(caseRaw);
    // Every preparation retains its own exclusive install-node.* diagnostics.
    let externalArchive: string | undefined;
    const run: Command = (cmd, args, options) => command(cmd,
      externalArchive !== undefined && options?.name === 'install-node' ? [...args, externalArchive] : args,
      {...options, raw: caseRaw});
    try {
      const fixture = join(repository, 'scripts/fixtures/external-model-adapter');
      if (externalCases.includes(id)) {
        assert(releaseSelected === undefined, 'The fixture package uses the exact retained ordinary cohort');
        await run('npm', ['pack', '--pack-destination', caseRoot, '--ignore-scripts', '--json'],
          {cwd: fixture, name: 'pack-external-adapter', timeout: 60_000});
        externalArchive = join(caseRoot, 'actql-acceptance-external-openai-adapter-1.0.0.tgz');
      }
      const prepared: Prepared = releaseSelected === undefined ? await prepareHealthPackages({repository, root: caseRoot,
        source: {sha: source.revision, dirty: false}, retained: software,
        ...(direct ? {} : {optionalProvider: join(software, 'optional-provider')}),
        command: run, normalLifecycle: true})
        : await installRelease(caseRoot, software, releaseSelected.manifest, releaseSelected.manifestPath, run, publicRegistry);
      preparedCases.push(prepared);
      const external: ExternalPreparation | undefined = externalArchive === undefined ? undefined : {
        archive: externalArchive,
        sha256: createHash('sha256').update(await readFile(externalArchive)).digest('hex'),
        packageImages: registeredExternalPackageImages(prepared.consumer, externalAdapter),
      };
      if (external !== undefined) {
        assert.equal(external.packageImages[0].name, externalAdapter);
        for (const file of ['package.json', 'index.mjs', 'second-fetch.mjs', 'npm-shrinkwrap.json']) {
          const held: {sha256: string; bytes: number} | undefined =
            external.packageImages[0].images.find(image => image.path === file);
          const bytes = await readFile(join(fixture, file));
          assert.equal(held?.sha256, createHash('sha256').update(bytes).digest('hex'));
          assert.equal(held?.bytes, bytes.length);
        }
        await writeFile(join(prepared.consumer, 'external-package-images.fixture.json'),
          JSON.stringify(external.packageImages) + '\n', {flag: 'wx'});
      }
      report.preparations.push({case: id, consumer: prepared.consumer,
        manifestPath: prepared.manifestPath, manifest: prepared.manifest,
        ...(external === undefined ? {} : {external}),
        ...(publicRegistry && 'publicPayload' in prepared ? {publicPayload: prepared.publicPayload} : {})});
      const checkpoint = registeredCheckpointCases.includes(id);
      const adoptedDirect = isAdoptedDirectModelCase(id);
      const fixtureName = adoptedDirect ? 'adopted-direct-model.fixture.mjs'
        : checkpoint ? 'registered-model-checkpoint.fixture.mjs' : 'normal-openai-installed.fixture.mjs';
      await copyFile(join(repository, 'scripts/fixtures', fixtureName), join(prepared.consumer, 'fixture.mjs'));
      for (const helper of ['direct-model-physical.fixture.mjs',
        adoptedDirect ? 'adopted-direct-model-observation.fixture.mjs' : 'adopted-registered-model-evidence.fixture.mjs']) {
        await copyFile(join(repository, 'scripts/fixtures', helper), join(prepared.consumer, helper));
      }
      await copyFile(join(repository, 'scripts/fixtures/external-rest/conformance.mjs'),
        join(prepared.consumer, 'conformance.mjs'));
      await copyFile(join(repository, 'scripts/fixtures/normal-provider-diagnostics.fixture.mjs'),
        join(prepared.consumer, 'normal-provider-diagnostics.fixture.mjs'));
      await copyFile(join(repository, 'scripts/fixtures/model-resource-cut.fixture.mjs'),
        join(prepared.consumer, 'model-resource-cut.fixture.mjs'));
      await copyFile(join(repository, 'adapters/host-node/fixtures/work-observation.fixture.mjs'),
        join(prepared.consumer, 'work-observation.fixture.mjs'));
      let originalCapabilityJournal: unknown;
      let originalPid: number | undefined, originalRunDefinitionCid: unknown, deniedSubmission: unknown;
      let originalAuthorityScopeCid: unknown, originalDirectJournal: unknown, originalDirectDependencyClosure: unknown;
      let originalDirectRaw: unknown, originalDirectResult: unknown;
      let interruptionOriginal: Observation | undefined;
      let httpFailureOriginal: Observation | undefined;
      let checkpointOriginal: Observation | undefined;
      let firstWarmOriginals: unknown;
      let checkpointApproval: {pid: number; settlement: unknown; registeredEvidence: unknown; journal: unknown} | undefined;
      for (const phase of phases) {
        const record = report.phases.find(value => value.case === id && value.phase === phase);
        assert(record, 'Missing original phase');
        record.status = 'running'; delete record.reason;
        try {
          const args = checkpoint ? ['fixture.mjs', phase, id] : ['fixture.mjs', phase];
          if (adoptedDirect) {
            args.push(join(repository, 'scripts/fixtures/adopted-direct-model-project.mjs'), source.revision, id);
          } else {
            args.push(join(repository, 'scripts/fixtures/adopted-registered-model-project.mjs'), source.revision);
          }
          const phaseEnvironment = {...env, ACTQL_TEST_NATIVE_LOCAL_CLI: process.env.ACTQL_TEST_NATIVE_LOCAL_CLI};
          const actual = await run(process.execPath, args,
            {cwd: prepared.consumer, env: phaseEnvironment, name: phase, timeout: 120_000});
          const value = JSON.parse(actual.stdout.trim()) as Observation;
          Object.assign(record, {pid: actual.pid, actual: value, consumer: prepared.consumer});
          checkPackedProviderObservation({caseId: id, phase, pid: actual.pid, originalPid, observation: value});
          if (id === 'warm') {
            if (phase === id) firstWarmOriginals = value.warmOriginals;
            else assert.deepEqual(value.warmOriginals, firstWarmOriginals);
          }
          if (checkpoint) {
            if (phase === id) checkpointOriginal = value;
            else {
              assert(checkpointOriginal);
              checkPackedCheckpointReplay(checkpointOriginal, phase, value);
              if (phase === 'approve') checkpointApproval = {pid: actual.pid,
                settlement: value.settlement, registeredEvidence: value.registeredEvidence, journal: value.journal};
              if (phase === 'cold') {
                assert(checkpointApproval);
                assert.notEqual(actual.pid, checkpointApproval.pid);
                assert.deepEqual(value.settlement, checkpointApproval.settlement);
                assert.deepEqual(value.registeredEvidence, checkpointApproval.registeredEvidence);
                assert.deepEqual(value.journal, checkpointApproval.journal);
              }
            }
          }
          if (registeredInterruptionCases.includes(id) || id.startsWith('timeout-')) {
            if (phase === id) interruptionOriginal = value;
            else {
              assert(interruptionOriginal);
              for (const field of ['originalRunDefinitionCid', 'unknownJournal', 'unknownControl', 'cancellation']) {
                assert.deepEqual(value[field], interruptionOriginal[field]);
              }
            }
          }
          if (Object.hasOwn(registeredHttpFailures, id)) {
            if (phase === id) httpFailureOriginal = value;
            else {
              assert(httpFailureOriginal);
              for (const field of ['originalRunDefinitionCid', 'failureJournal']) {
                assert.deepEqual(value[field], httpFailureOriginal[field]);
              }
            }
          }
          if (externalCases.includes(id)) {
            const adapterPath = id === externalDuplicateCase ? 'second-fetch.mjs' : 'index.mjs';
            for (const [field, path] of [['externalAdapterCid', adapterPath], ['externalLockCid', 'npm-shrinkwrap.json']]) {
              assert.equal(value[field], 'sha256:' + external!.packageImages[0].images.find(image => image.path === path)?.sha256);
            }
          }
          if (direct) {
            if (phase === id) {
              originalAuthorityScopeCid = value.originalAuthorityScopeCid;
              originalDirectJournal = value.directJournal;
              originalDirectDependencyClosure = value.directDependencyClosure;
              originalDirectRaw = value.directRaw;
              originalDirectResult = value.directResult;
            } else {
              assert.equal(value.originalAuthorityScopeCid, originalAuthorityScopeCid);
              assert.deepEqual(value.directJournal, originalDirectJournal);
              assert.deepEqual(value.directDependencyClosure, originalDirectDependencyClosure);
              assert.deepEqual(value.directRaw, originalDirectRaw);
              assert.deepEqual(value.directResult, originalDirectResult);
            }
          }
          if (phase === id) originalRunDefinitionCid = value.originalRunDefinitionCid;
          else assert.equal(value.originalRunDefinitionCid, originalRunDefinitionCid);
          if (id === registeredCapabilityCase) {
            if (phase === id) originalCapabilityJournal = value.capabilityJournal;
            else assert.deepEqual(value.capabilityJournal, originalCapabilityJournal);
          }
          if (id === registeredCapabilityCase || id === registeredResponsesLimitCase) {
            if (phase === id) deniedSubmission = value.deniedSubmission;
            if (phase === 'cold') assert.deepEqual(value.deniedSubmission, deniedSubmission);
          }
          if (phase === id) originalPid = actual.pid;
          record.status = 'passed';
        } catch (failure) {
          record.status = 'failed'; record.failure = nodeBenchmarkFailure(failure); throw failure;
        }
      }
      if (external !== undefined) {
        assert.deepEqual(registeredExternalPackageImages(prepared.consumer, externalAdapter), external.packageImages);
        assert.equal(createHash('sha256').update(await readFile(external.archive)).digest('hex'), external.sha256);
      }
    } catch (failure) {failures.push(failure);}
  };
  // Direct cases have independent installed Projects, Stores, and loopback peers.
  // Keep each warm/cold pair sequential while sharing the fixed CI step budget.
  const concurrentCases = selections.every(([id]) => directProviderCases.includes(id)) ? 3 : 1;
  for (let index = 0; index < selections.length; index += concurrentCases) {
    await Promise.all(selections.slice(index, index + concurrentCases).map(runCase));
  }
  for (const prepared of preparedCases) {
    try {
      if (publicRegistry) {
        assert('publicPayload' in prepared);
        assert.deepEqual(await verifyPublicConsumer(prepared.consumer, prepared.manifest, 'provider-ai-sdk'),
          prepared.publicPayload, 'Public Provider installation changed during acceptance');
      } else await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
    }
    catch (failure) {cleanup.push(failure);}
  }
  try {assert.deepEqual(checkoutState(repository), source);}
  catch (failure) {cleanup.push(failure);}
  if (releaseSelected !== undefined) {
    try {
      assert.deepEqual(await readFile(releaseSelected.manifestPath), releaseSelected.manifestBytes);
      assert.deepEqual(await verifyPackageRelease(software), releaseSelected.manifest);
    } catch (failure) {cleanup.push(failure);}
  }
  report.complete = failures.length === 0 && cleanup.length === 0 && report.phases.every(value => value.status === 'passed');
  report.failures = failures.map(nodeBenchmarkFailure); report.cleanup = cleanup.map(nodeBenchmarkFailure);
  await writeFile(join(root, 'summary.json'), JSON.stringify(report, null, 2) + '\n');
  if (failures.length === 1 && cleanup.length === 0) throw failures[0];
  if (failures.length) throw new AggregateError([...failures, ...cleanup],
    'OptionalProviderAcceptanceFailed', {cause: failures[0]});
  if (cleanup.length) throw new AggregateError(cleanup, 'OptionalProviderSoftwareChanged');
  assert(report.complete, 'Every original phase must complete before normal acceptance');
  return report;
}

async function readSelectedRelease(directory: string) {
  const manifest = await verifyPackageRelease(directory);
  const manifestPath = join(directory, 'release.json');
  return {manifest, manifestPath, manifestBytes: await readFile(manifestPath)};
}

async function installRelease(root: string, release: string, manifest: ReleaseManifest, manifestPath: string,
  run: Command, publicRegistry: boolean) {
  const consumer = join(root, 'consumer');
  const env = publicConsumerEnvironment(process.env, root);
  await Promise.all([consumer, env.HOME, env.TMPDIR].map(path => mkdir(path)));
  await writeFile(join(consumer, 'package.json'), '{"private":true,"type":"module"}\n');
  if (publicRegistry) {
    await writeFile(env.npm_config_userconfig, '');
    await writeFile(env.npm_config_globalconfig, '');
    await run('npm', publicInstallCommand(manifest, 'provider-ai-sdk'), {cwd: consumer, env, name: 'install-release'});
    const publicPayload = await verifyPublicConsumer(consumer, manifest, 'provider-ai-sdk');
    return {manifest, manifestPath, consumer, publicPayload};
  }
  await run('npm', ['install', '--ignore-scripts=false', '--no-audit', '--no-fund', '--no-save', '--omit=optional',
    ...manifest.packages.map(row => join(release, row.file))], {cwd: consumer, env, name: 'install-release'});
  await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer);
  return {manifest, manifestPath, consumer};
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [root, selection, ...extra] = process.argv.slice(2);
  assert(root !== undefined && [undefined, '--registered-only', '--registered-safety-only', '--registered-external-only',
    '--registered-capabilities-only', '--registered-responses-only', '--registered-checkpoints-only',
    '--registered-interruptions-only', '--registered-http-failures-only', '--registered-authority-only', '--direct-only'].includes(selection)
    && extra.length === 0,
  'usage: test-packed-provider-ai-sdk.mjs ABSOLUTE_FRESH_OUTPUT [--registered-only | --registered-safety-only | --registered-external-only | --registered-capabilities-only | --registered-responses-only | --registered-checkpoints-only | --registered-interruptions-only | --registered-http-failures-only | --registered-authority-only | --direct-only]');
  const cases = selection === '--direct-only' ? directProviderCases
    : selection === '--registered-only' ? registeredProviderAcceptanceCases
    : selection === '--registered-safety-only' ? registeredSafetyAcceptanceCases
    : selection === '--registered-external-only' ? externalCases
    : selection === '--registered-responses-only' ? [registeredResponsesCase, registeredResponsesLimitCase]
    : selection === '--registered-capabilities-only' ? [registeredCapabilityCase]
    : selection === '--registered-checkpoints-only' ? registeredCheckpointCases
    : selection === '--registered-interruptions-only' ? registeredInterruptionCases
    : selection === '--registered-authority-only' ? registeredAuthorityAcceptanceCases
    : selection === '--registered-http-failures-only' ? Object.keys(registeredHttpFailures) : undefined;
  process.exitCode = await runLocalCheck({root: fileURLToPath(new URL('../', import.meta.url)),
    // Each direct case uses a fresh install and a separate cold process.
    heavy: false, timeoutSeconds: selection === '--direct-only' ? 420 : 300, graceSeconds: 5,
    steps: [{name: 'Original normal provider, usage and timeout consumers', command: process.execPath,
      args: ['--input-type=module', '-e',
        "import {runPackedProviderAI} from './scripts/test-packed-provider-ai-sdk.mjs'; await runPackedProviderAI(process.argv[1], JSON.parse(process.argv[2]));",
        root, JSON.stringify({cases})]}]});
}
