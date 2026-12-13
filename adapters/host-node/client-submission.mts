// Public submission facts live in the existing request journal. This adapter
// neither dispatches tasks nor infers nonexecution from a missing Run record.
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {requestProgramPreparationProblemCode, requestProgramPreparationRefusalCode} from './client-program-preparation.mjs';
import {validSubmissionRef, validSubmissionOutcome,
  isClientSubmitRejection, validCheckOutcome, validOperationAttemptRef,
  validSubmissionName, validNamedSubmissionAttempt, validSubmissionAttempt} from '../../packages/client-wire/index.mjs';
import {installNodeValuesPreparing, installNodeValuesSubmission} from './client-values-submission.mjs';
import {installAuthorizedClientRequestLookup} from './client-request-lookup.mjs';

import type {WireCheckOutcome, WireClientBodyByOperation, WireConnection, WireNamedSubmissionAttempt, WireOperationAttemptRef,
  WireRequestLookup, WireRunRef, WireSubmissionAttempt, WireSubmissionLookup, WireSubmissionOutcome, WireSubmissionRef,
  WireSubmissionRestart, WireSubmitReply} from '../../packages/client-wire/index.js';
import {originalModelPlanReplayRefusal} from './installed-model-originals.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {installLocalPreparationRegistry} from './local-preparation-registry.mjs';

export type Scope = Readonly<{authorityScopeCid: string; namespaceId: string; currentAuthorization: true;
  preparationProblem?: ProblemOutcome['problem']; retainedReference?: true}>;
type ScopeCandidate = Readonly<{authorityScopeCid?: unknown; namespaceId?: unknown;
  preparationProblem?: ProblemOutcome['problem']}> | undefined;
export type Actor = Readonly<{principalId: string; connection: WireConnection}>;
export type LookupRequest = Readonly<Actor & WireClientBodyByOperation['lookup-submission']>;
export type Intent = WireClientBodyByOperation['submit-intent'];
export type SubmitRequest = Readonly<Actor & Intent & Partial<Pick<WireClientBodyByOperation['submit-named-intent'],
  'stopBefore' | 'readOnly'>> & Partial<Pick<WireClientBodyByOperation['restart-intent'], 'unresolvedHistory'>>>;
export type AttemptRequest = SubmitRequest & Readonly<{attemptRef: WireOperationAttemptRef}>;
export type NamedRequest = Readonly<Actor & WireClientBodyByOperation['submit-named-intent']>;
type PrepareRequest = SubmitRequest & Readonly<{requestId: string}>;
export type Submission = PrepareRequest & Readonly<{preparedProgram: unknown;
  submission?: WireSubmissionRef & Readonly<{intentCid: string; currentAuthorization: boolean}>}>;
export type MaybePromise<Result> = Result | PromiseLike<Result>;
type SelectedScope = (request: Actor) => MaybePromise<ScopeCandidate>;
type EpochJournal = Pick<ReturnType<typeof openNodeValuesJournal>, 'issueSubmissionEpoch'>;
type EpochOptions = Readonly<{journal: EpochJournal;
  moon: Parameters<EpochJournal['issueSubmissionEpoch']>[1]; authorizedScope: SelectedScope}>;
type Custody = Pick<ReturnType<typeof installLocalPreparationRegistry>,
  'copy' | 'read' | 'attach' | 'capture' | 'adopt' | 'finishHandler'>;
type Prepare = ((request: PrepareRequest) => MaybePromise<object>) &
  Readonly<{assertSubmittedIntent?(prepared: unknown, intent: unknown): unknown}>;
type PreparationCheck = Readonly<Actor & {kind: 'program' | 'text'; scope: 'bound_input';
  input: SubmitRequest['input']; parameters: unknown}>;
export type SubmissionInstallation = Readonly<{authorizedScope: SelectedScope; prepareSubmit: Prepare;
  lookupRequest(request: Actor & Readonly<{requestId: string}>): MaybePromise<WireRequestLookup>;
  checkSubmissionInput?(request: PreparationCheck): MaybePromise<WireCheckOutcome | undefined>;
  observeOriginalPreparationFailure?(failure: unknown, request: SubmitRequest): MaybePromise<unknown>;
  bindOwnedRequest?(parent: object, derived: object): unknown;
  admitPreparedSubmission?(request: Submission | undefined): unknown;
  preparationCustody?: Custody;
  submittedIntentOriginal?(request: Actor): unknown;
}>;
export type RejectedAttempt = Extract<WireSubmissionAttempt, {kind: 'refused' | 'conflict'}>;
export type Ready = Extract<WireSubmissionOutcome, {kind: 'ready'}>;
export type Disclosed = WireSubmissionLookup & Readonly<{checkObservation?: WireCheckOutcome}>;
export type ProblemOutcome = Extract<WireSubmissionOutcome, {kind: 'not_accepted' | 'preparation_failed'}>;
export type Failure = Readonly<{code?: string; cleanupPending?: unknown; cleanupHandle?: unknown}> | null | undefined;
type Report = Extract<WireCheckOutcome, {outcome: 'completed'}>['report'];
type ReportFields = Readonly<{report?: Report; partial_report?: Report}>;
type OwnedPreparation = Pick<SubmissionInstallation, 'bindOwnedRequest' | 'preparationCustody' | 'prepareSubmit'>;
type ValuesPreparing = Parameters<ReturnType<typeof installNodeValuesPreparing>>[0];
type ValuesObservation = Parameters<ReturnType<typeof installNodeValuesSubmission>['observe']>[0] &
  Pick<ValuesPreparing, 'fundEncode' | 'maxRecords'>;
type ValuesRetained = NonNullable<ReturnType<ReturnType<typeof installNodeValuesSubmission>['observe']>>;
type ValuesEffectWrite = ReturnType<typeof installNodeValuesSubmission>['effectFirstWrite'];
type ValuesEffectAdmission = Omit<Parameters<ValuesEffectWrite>[0], keyof ValuesObservation | 'intent' | 'requestObservedAt'>;
export type NodeValuesSourceSubmissionOriginal = ValuesObservation & Readonly<{
  journal: ReturnType<typeof openNodeValuesJournal>;
  request: Submission;
  intent: ValuesPreparing['intent'];
  observeUnadmittedPreparationFailure?(error: unknown): never;
}>;
export type NodeValuesSubmissionOriginal = NodeValuesSourceSubmissionOriginal & Readonly<{
  effectFirstWrite(input: ValuesEffectAdmission): ReturnType<ValuesEffectWrite>['pending'];
}>;
type ValuesLookupInstallation = Pick<SubmissionInstallation, 'authorizedScope' | 'preparationCustody' | 'bindOwnedRequest' | 'checkSubmissionInput'> & Readonly<{
  moon: unknown;
  authorizeRetainedRun(input: Actor & Readonly<{ref: WireRunRef}>): MaybePromise<boolean>;
  authorizeReferencedScope?(input: LookupRequest): MaybePromise<ScopeCandidate | null>;
  values: Readonly<{
    journal: ReturnType<typeof openNodeValuesJournal>;
    operation(request: Actor, scope: Scope): Omit<ValuesPreparing, 'reference' | 'intent' | 'reauthorize'>;
  }>;
}>;
type ValuesInstallation = ValuesLookupInstallation &
  Pick<SubmissionInstallation, 'admitPreparedSubmission' | 'observeOriginalPreparationFailure'> & Readonly<{
  moon: ValuesSubmitObservationPort & Readonly<{
    clientSubmittedIntentCid(intent: unknown): string;
    clientSubmittedIntentWire(intent: unknown): string;
  }>;
  prepareSubmit: Prepare & Readonly<{
    checkSubmissionJournalCapacity(prepared: object, reference: string, intent: unknown, restart: boolean): boolean;
  }>;
  submittedIntentOriginal(request: Actor): unknown;
  finishNamedPreparation?(request: NamedRequest): void;
  preparationObservation?: Readonly<{kind: 'original' | 'local-selector';
    observe: NonNullable<SubmissionInstallation['observeOriginalPreparationFailure']>}>;
  validateBeforeFirstAdmission?(prepared: object): ProblemOutcome['problem'] | undefined;
  authorizePreparedSubmission?(request: AttemptRequest, requestId: string,
    prepared: unknown, intent: ValuesPreparing['intent']): Promise<ProblemOutcome['problem'] | undefined>;
  verifyRetainedModelReplay?(request: AttemptRequest, ref: WireRunRef, prepare: () => Promise<object>): Promise<void>;
  resumeRetainedRun?(request: AttemptRequest, ref: WireRunRef,
    prepare: () => Promise<NodeValuesSourceSubmissionOriginal>): Promise<void>;
  submit(request: Submission, original: NodeValuesSubmissionOriginal): MaybePromise<WireSubmitReply>;
}>;
type ValuesSubmissionService = Readonly<{
  lookupSubmission(request: LookupRequest): Promise<WireSubmissionLookup>;
  submitNamedAttempt(request: NamedRequest): Promise<WireNamedSubmissionAttempt>;
  lookupRequest: SubmissionInstallation['lookupRequest'];
  submitAttempt(request: AttemptRequest): Promise<WireSubmissionAttempt>;
}>;

export const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};

export function projectModelReplayRejection(value: AttemptRequest,
    issue: NonNullable<ReturnType<typeof originalModelPlanReplayRefusal>>): RejectedAttempt {
  const attemptRef = {operation: 'submit' as const, attemptId: value.attemptRef.attemptId};
  const input = {attemptRef, submissionRef: value.submissionRef, intentCid: value.intentCid};
  return issue === 'model_provider_selection'
    ? {...input, kind: 'conflict', reason: issue}
    : {...input, kind: 'refused', reason: issue, guarantee: 'attempt_uncommitted_unconsumed'};
}

export const classification = (code?: string): ProblemOutcome['problem']['classification'] => ({
  ClientProgramInvalidInput: 'invalid_input', ClientParametersInvalid: 'invalid_input',
  ClientProgramNeedsInputs: 'requirements', ClientProgramUnsupported: 'implementation_limit',
  ClientParametersTooLarge: 'implementation_limit', ClientProgramAnalysisLimit: 'implementation_limit',
  ClientProgramImplementationLimit: 'implementation_limit', ClientProgramRejected: 'operation_failed',
} as Readonly<Partial<Record<string, ProblemOutcome['problem']['classification']>>>)[code!] ?? 'operation_failed';
export const immutable = <Value,>(value: Value): Value => {
  if (value && typeof value === 'object') {
    for (const child of Object.values(value)) immutable(child);
    Object.freeze(value);
  }
  return value;
};
export type SubmissionLookupPort = Readonly<{
  clientProjectSubmissionLookupMiss(ref: WireSubmissionRef): WireSubmissionLookup;
  clientProjectSubmissionLookupMiss(ref: WireSubmissionRef, readError: string): WireSubmissionLookup | undefined;
}>;
export const scopeFields = (selected: ScopeCandidate): Scope => {
  const authorityScopeCid = selected?.authorityScopeCid;
  const namespaceId = selected?.namespaceId;
  if (typeof authorityScopeCid !== 'string' || !/^sha256:[0-9a-f]{64}$/u.test(authorityScopeCid) ||
      typeof namespaceId !== 'string' || !namespaceId) fail('ClientRequestLookupDenied');
  const preparationProblem = selected?.preparationProblem;
  return {authorityScopeCid, namespaceId, currentAuthorization: true,
    ...(preparationProblem === undefined ? {} : {preparationProblem})};
};
export function nodeSubmissionScopeCurrent(scope: Scope, selected: ScopeCandidate) {
  return selected !== undefined && scope.namespaceId === selected.namespaceId &&
    scope.authorityScopeCid === selected.authorityScopeCid &&
    (selected.preparationProblem === undefined || scope.preparationProblem !== undefined);
}
const snapshot = <Value extends Actor>(value: Value): Value => immutable(JSON.parse(canonicalJson(value, {dataKeys: true})) as Value);

// Match the existing SDK observation input contract. Other Source formats
// retain their actual preparation outcome without an unsupported report.
const supportsCheckObservation = (intent: Pick<SubmitRequest, 'kind' | 'input'>) => intent.kind === 'program' ||
  intent.kind === 'aql' && ['sql', 'aql', 'aql-text'].includes((intent.input as Extract<WireClientBodyByOperation['submit'], {kind: 'aql'}>['input']).format);

export async function observeSubmittedCheck(observe: SubmissionInstallation['observeOriginalPreparationFailure'],
    error: unknown, value: SubmitRequest): Promise<WireCheckOutcome | null> {
  try {
    const report = await observe?.(error, value);
    if (validCheckOutcome(report) && supportsCheckObservation(value)) return report;
  } catch {
    // Reporting cannot replace the primary failure or acknowledge its cleanup.
  }
  return null;
}

export function submissionPreparationProblem(error: unknown, value: SubmitRequest,
    checkObservation: WireCheckOutcome | null, issuedCode?: string) {
  const originalCode = requestProgramPreparationProblemCode(error);
  const originalRefusalCode = requestProgramPreparationRefusalCode(error) ?? (error as Failure)?.code;
  const code = issuedCode ?? originalRefusalCode;
  const problemCode = issuedCode === undefined && code === 'ClientProgramRejected' &&
      value.kind === 'aql' && checkObservation?.outcome === 'completed' &&
      checkObservation.report.scope.kind === 'bound_input' && checkObservation.report.verdict === 'invalid'
    ? 'ClientProgramInvalidInput' : code;
  return {code: (originalCode ?? problemCode)! as ProblemOutcome['problem']['code'],
    classification: classification(originalCode === undefined ? problemCode : originalRefusalCode)};
}

export function createSubmissionDisclosure(checkSubmissionInput: SubmissionInstallation['checkSubmissionInput'],
    assertScope: (value: Actor, scope: Scope) => Promise<void>) {
  return async (value: Actor, outcome: Disclosed & {problem?: Readonly<{code: string}>},
    fields: Scope, retained: Readonly<{intentWire: string}>, originalObservation?: WireCheckOutcome | null): Promise<Disclosed> => {
    if (!['not_accepted', 'preparation_failed'].includes(outcome.kind)) return outcome;
    const projectsProblem = outcome.problem!.code === 'ClientProgramInvalidInput' ||
      outcome.problem!.code === 'ClientProgramParameterUndeclared' ||
      outcome.problem!.code === 'ClientProgramTimestampPatternInvalid' ||
      outcome.problem!.code === 'ClientProgramAggregateOrderRequired' ||
      outcome.problem!.code === 'ClientProgramOrderUnresolved' ||
      outcome.problem!.code === 'ClientSuppliedParameterUndeclared' ||
      outcome.problem!.code === 'ClientProgramAnalysisLimit' ||
      outcome.problem!.code === 'ClientProgramImplementationLimit';
    if (!projectsProblem && originalObservation === undefined) return outcome;
    // The durable problem describes the original preparation, not a new check.
    // Reuse original journal custody and the installed disclosure-aware checker
    // before showing a Source-dependent input classification to this audience.
    const intent = immutable(JSON.parse(retained.intentWire) as Intent);
    if (!supportsCheckObservation(intent)) {
      if (originalObservation !== undefined) {
        await assertScope(value, fields);
      }
      return outcome;
    }
    let disclosable = !projectsProblem;
    try {
      // A fresh failed Request still owns its original checked result. Null
      // means its projection is unavailable, never permission to check again.
      // Only a later retained lookup has no such original and uses the existing
      // current-audience check-only boundary; it never prepares or starts a Run.
      const report = originalObservation !== undefined ? originalObservation :
        !projectsProblem ? undefined : await checkSubmissionInput?.({principalId: value.principalId,
        connection: value.connection, kind: intent.kind === 'program' ? 'program' : 'text',
        scope: 'bound_input', input: intent.input, parameters: intent.parameters});
      const observed = (report as ReportFields | null | undefined)?.report ?? (report as ReportFields | null | undefined)?.partial_report;
      disclosable = !projectsProblem || validCheckOutcome(report) && (
        outcome.problem!.code === 'ClientProgramInvalidInput' ||
        outcome.problem!.code === 'ClientProgramParameterUndeclared' ||
        outcome.problem!.code === 'ClientProgramTimestampPatternInvalid' ||
        outcome.problem!.code === 'ClientProgramAggregateOrderRequired' ||
        outcome.problem!.code === 'ClientProgramOrderUnresolved' ||
        outcome.problem!.code === 'ClientSuppliedParameterUndeclared'
        ? observed?.scope.kind === 'bound_input' && observed.verdict === 'invalid'
        : observed?.scope.kind === 'bound_input' && observed.coverage.limits.some(
          limit => limit.code === (outcome.problem!.code === 'ClientProgramAnalysisLimit'
            ? 'analysis_budget_exhausted' : 'implementation_limit')));
      // A protected Program dependency can change preparation's coarse cause.
      // Keep the original operation terminal, but do not reveal that private
      // distinction through its Problem even when independent input facts exist.
      if (projectsProblem && intent.kind === 'program' && observed?.coverage.unresolved.length! > 0) disclosable = false;
    } catch {
      // A failed reporting attempt neither changes acceptance nor establishes
      // disclosure. No error text or HTTP status supplies a check verdict.
    }
    await assertScope(value, fields);
    const projected = disclosable ? outcome : {...outcome,
      problem: {code: 'ClientProgramRejected' as const, classification: 'operation_failed' as const}};
    // This separate current disclosure check can gate the stored Problem,
    // but is never the original preparation's transient CheckOutcome.
    return immutable(projected) as Disclosed;
  };
}

export function installOwnedSubmissionRequests({bindOwnedRequest, preparationCustody, prepareSubmit}: OwnedPreparation) {
  const copyRequest = <Value extends Actor, Changes extends Readonly<Record<string, unknown>>>(value: Value, changes: Changes): Value & Changes => preparationCustody === undefined
    ? {...value, ...changes} : preparationCustody.copy(value, changes) as Value & Changes;
  const preparedValue = (value: unknown) => preparationCustody === undefined ? value : preparationCustody.read(value);
  const preparedSubmission = (value: PrepareRequest, prepared: unknown): Submission => preparationCustody === undefined
    ? {...value, preparedProgram: prepared} : preparationCustody.attach(value, prepared);
  const ownedSnapshots = new WeakSet<object>();
  const own = <Value extends object>(parent: object, derived: Value): Value => {
    if (bindOwnedRequest !== undefined && bindOwnedRequest(parent, derived) !== undefined) {
      fail('SourceManagedPreparationUnavailable');
    }
    return derived;
  };
  const captureSnapshot = <Value extends Actor>(value: Value, bind = true): Value => {
    const raw = snapshot(value);
    const selected = preparationCustody === undefined ? raw : preparationCustody.capture(raw);
    const captured = bind ? own(value, selected) : selected;
    ownedSnapshots.add(captured);
    return captured as Value;
  };
  const ownedSnapshot = <Value extends Actor>(value: Value): Value => ownedSnapshots.has(value) ? value : captureSnapshot(value);
  const prepareOwned = (value: SubmitRequest, requestId: string) => {
    const request = own(value, copyRequest(value, {requestId}));
    const prepared = prepareSubmit(request);
    return bindOwnedRequest === undefined ? (preparationCustody === undefined ? prepared :
      Promise.resolve(prepared).then(original => preparationCustody.adopt(original, request))) :
      Promise.resolve(prepared).then(original => {
        own(request, original);
        return preparationCustody === undefined ? original : preparationCustody.adopt(original, request);
      });
  };
  return {copyRequest, preparedValue, preparedSubmission, ownedSnapshots, own, captureSnapshot, ownedSnapshot, prepareOwned};
}

// The same Journal-owned epoch operation is available before optional Result
// and Model services are constructed. This issues no Run, Account or Store
// permission and keeps the original authenticated scope and packet snapshot.
export async function issueNodeClientSubmissionEpoch({journal, moon, authorizedScope}: EpochOptions, request: Actor) {
  return journal.issueSubmissionEpoch(scopeFields(await authorizedScope(snapshot(request))), moon);
}

export function installNodeClientSubmission(options: ValuesInstallation): ValuesSubmissionService {
  return installValuesSubmission(options);
}

function installValuesSubmissionObservation({values, moon, authorizedScope, authorizeRetainedRun,
  authorizeReferencedScope, preparationCustody, bindOwnedRequest, checkSubmissionInput}: ValuesLookupInstallation) {
  const {clientProjectSubmissionLookupMiss: unresolved} = moon as SubmissionLookupPort;
  const submission = installNodeValuesSubmission(moon, values.journal);
  const pendingRequestTimes = new Map<string, string>();
  const referenceKey = (reference: WireSubmissionRef) => canonicalJson(reference, {dataKeys: true});
  const retainRequestTime = (reference: WireSubmissionRef) => {
    const key = referenceKey(reference);
    const observedAt = new Date().toISOString();
    pendingRequestTimes.set(key, observedAt);
    return {observedAt, release: () => {pendingRequestTimes.delete(key);}};
  };
  const reauthorize = async (value: Actor, scope: Scope) =>
    nodeSubmissionScopeCurrent(scope, await authorizedScope(value));
  const assertScope = async (value: Actor, scope: Scope) => {
    if (!await reauthorize(value, scope)) fail('ClientRequestLookupDenied');
  };
  const discloseOutcome = createSubmissionDisclosure(checkSubmissionInput, assertScope);
  const operation = (value: Actor, scope: Scope) => {
    const physical = values.operation(value, scope);
    if (physical.namespaceId !== scope.namespaceId || physical.authorityScopeCid !== scope.authorityScopeCid) {
      fail('ClientRequestLookupDenied');
    }
    return physical;
  };
  const observation = (value: LookupRequest, scope: Scope): ValuesObservation =>
    ({...operation(value, scope), referenceWire: JSON.stringify(value.submissionRef)});
  async function referencedScope(value: LookupRequest): Promise<Scope | undefined> {
    const selected = await authorizeReferencedScope?.(value);
    if (selected === null) fail('ClientConnectionDenied');
    return selected === undefined ? undefined : {...scopeFields(selected), retainedReference: true};
  }
  const sameRun = (left: WireRunRef, right: WireRunRef) =>
    left.namespaceId === right.namespaceId && left.authorityScopeCid === right.authorityScopeCid &&
    left.runDefinitionCid === right.runDefinitionCid;
  const ready = (value: LookupRequest, intentCid: string, wire: string, unresolvedHistory?: WireSubmissionRestart): Ready => {
    const outcome = immutable({kind: 'ready' as const, submissionRef: value.submissionRef,
      intentCid, admission: JSON.parse(wire) as Ready['admission'],
      ...(unresolvedHistory === undefined ? {} : {unresolvedHistory})});
    if (!validSubmissionOutcome(outcome, value.connection, value.submissionRef, intentCid)) {
      fail('InvalidClientHostSubmissionOutcome');
    }
    return outcome;
  };
  async function observeOutcome(value: LookupRequest, scope: Scope, retained: ValuesRetained,
      checkObservation?: WireCheckOutcome | null):
      Promise<WireSubmissionLookup> {
    if (retained.phase === 'not_accepted' || retained.phase === 'preparation_failed') {
      const outcome = {kind: retained.phase, submissionRef: value.submissionRef,
        intentCid: retained.intentCid, problem: retained.problem,
        ...(retained.unresolvedHistory === undefined ? {} : {unresolvedHistory: retained.unresolvedHistory})};
      if (!validSubmissionOutcome(outcome, value.connection, value.submissionRef, retained.intentCid)) {
        fail('InvalidClientHostSubmissionOutcome');
      }
      if (checkSubmissionInput === undefined) return immutable(outcome);
      const {intentWire} = retained;
      if (intentWire === undefined) fail('InvalidClientNodeValuesSubmissionOriginal');
      const disclosed = await discloseOutcome(value, outcome, scope, {intentWire}, checkObservation);
      return checkObservation == null ? disclosed : immutable({...disclosed, checkObservation});
    }
    const original = retained.internallyAccepted;
    if (retained.phase === 'preparing' && original === undefined) {
      return immutable({kind: 'preparing', submissionRef: value.submissionRef, intentCid: retained.intentCid,
        ...(retained.unresolvedHistory === undefined ? {} : {unresolvedHistory: retained.unresolvedHistory})});
    }
    if (original === undefined) return unresolved(value.submissionRef);
    const ref = Object.freeze({namespaceId: scope.namespaceId, authorityScopeCid: scope.authorityScopeCid,
      runDefinitionCid: original.definitionCid});
    if (await authorizeRetainedRun({principalId: value.principalId, connection: value.connection, ref}) !== true) {
      return unresolved(value.submissionRef);
    }
    await assertScope(value, scope);
    const current = submission.observe(observation(value, scope));
    if (current === undefined || current.intentCid !== retained.intentCid ||
        current.internallyAccepted?.definitionCid !== ref.runDefinitionCid) return unresolved(value.submissionRef);
    if (current.admissionWire !== undefined) {
      const outcome = ready(value, current.intentCid, current.admissionWire, current.unresolvedHistory);
      return sameRun(outcome.admission.ref, ref) ? outcome : unresolved(value.submissionRef);
    }
    if (current.phase !== 'preparing' || retained.phase !== 'preparing') return unresolved(value.submissionRef);
    // A live attempt retains its acceptance clock through an overlapping
    // lookup or response loss. Cold recovery has no sample to transfer.
    const requestObservedAt = pendingRequestTimes.get(referenceKey(value.submissionRef));
    const completed = submission.ready({...observation(value, scope), expectedPreparing: retained.snapshot,
      intentCid: retained.intentCid, definitionCid: ref.runDefinitionCid, admissionRevision: original.revision,
      requestObservedAt});
    return ready(value, retained.intentCid, completed.admissionWire, retained.unresolvedHistory);
  }
  function observeRetainedReady(value: LookupRequest, scope: Scope): Ready | undefined {
    const retained = submission.observeRetainedReplay(observation(value, scope));
    return retained === undefined ? undefined
      : ready(value, retained.intentCid, retained.admissionWire, retained.unresolvedHistory);
  }
  async function lookupSubmission(request: LookupRequest): Promise<WireSubmissionLookup> {
    const raw = snapshot(request);
    const value = preparationCustody === undefined ? raw : preparationCustody.capture(raw) as LookupRequest;
    try {
      if (bindOwnedRequest?.(request, value) !== undefined) fail('SourceManagedPreparationUnavailable');
      if (!validSubmissionRef(value.submissionRef)) fail('InvalidClientRequest');
      const referenced = await referencedScope(value);
      if (referenced !== undefined) return observeRetainedReady(value, referenced) ?? unresolved(value.submissionRef);
      const scope = scopeFields(await authorizedScope(value));
      const retained = submission.lookup(observation(value, scope));
      if (retained === undefined) return unresolved(value.submissionRef);
      return await observeOutcome(value, scope, retained);
    } finally {preparationCustody?.finishHandler(value);}
  }
  const lookupRequest = installAuthorizedClientRequestLookup<WireConnection>({moon, authorizedScope, bindOwnedRequest, lookup(key, actor) {
    const scope = scopeFields(key);
    return submission.lookupRequest({...operation(actor, scope), requestId: key.requestId});
  }});
  return {submission, observation, reauthorize, assertScope, ready, observeOutcome, lookupSubmission, lookupRequest,
    operation, retainRequestTime, discloseOutcome, referencedScope, observeRetainedReady};
}

type ValuesSubmitObservationPort = Readonly<{
  clientNodeRetainedSubmissionAttemptAction(observed: boolean, matches: () => boolean):
    'denied' | 'conflict' | 'already_satisfied';
  clientValuesSubmitAfterUnusedFlight(retained: boolean, outcome: WireSubmissionAttempt, requested: string): boolean;
  clientValuesSubmitObserved(point: 'joined' | 'dispatch', kind: WireSubmissionLookup['kind']): 'recorded' | 'already_satisfied';
  clientValuesSubmitObserved(point: 'retained' | 'lost_reply', kind: WireSubmissionLookup['kind']): 'recorded' | 'already_satisfied' | undefined;
  clientValuesSubmitNeedsFirstPreparation(retained: boolean, refused: boolean): boolean;
  clientValuesSubmitDispatchOriginal(original: ValuesRetained | undefined, intentCid: string):
    Readonly<{retained: ValuesRetained; observe: boolean}>;
  clientValuesSubmitAdmission(reply: WireSubmitReply, namespaceId: string, authorityScopeCid: string):
    Extract<WireSubmitReply, {ref: WireRunRef}>;
}>;

function installValuesSubmission({values, moon, authorizedScope, prepareSubmit, submit, authorizeRetainedRun,
  authorizeReferencedScope,
  bindOwnedRequest, admitPreparedSubmission, preparationCustody, submittedIntentOriginal,
  finishNamedPreparation, verifyRetainedModelReplay, resumeRetainedRun, checkSubmissionInput,
  observeOriginalPreparationFailure, preparationObservation, validateBeforeFirstAdmission,
  authorizePreparedSubmission}: ValuesInstallation): ValuesSubmissionService {
  if (typeof prepareSubmit.checkSubmissionJournalCapacity !== 'function') {
    fail('ClientSubmissionJournalCapacityUnavailable');
  }
  const {copyRequest, preparedValue, preparedSubmission, own, captureSnapshot, prepareOwned} =
    installOwnedSubmissionRequests({bindOwnedRequest, preparationCustody, prepareSubmit});
  const record = installNodeValuesPreparing(moon, values.journal);
  const {submission, observation, reauthorize, assertScope, ready, observeOutcome, lookupSubmission, lookupRequest,
    operation, retainRequestTime, discloseOutcome, referencedScope, observeRetainedReady} =
    installValuesSubmissionObservation({values, moon, authorizedScope, authorizeRetainedRun, preparationCustody,
      authorizeReferencedScope, bindOwnedRequest, checkSubmissionInput});
  const decisions = moon;
  const flights = new Map<string, Promise<WireSubmissionAttempt>>();
  const projectAttempt = (value: AttemptRequest, kind: 'recorded' | 'already_satisfied', outcome: Disclosed) => {
    const result = immutable({kind, attemptRef: value.attemptRef, outcome});
    if (!validSubmissionAttempt(result, value.connection, value.submissionRef, value.intentCid, value.attemptRef, value.unresolvedHistory)) {
      fail('InvalidClientHostSubmissionOutcome');
    }
    return result;
  };
  const capacityRefusal = (value: AttemptRequest) => immutable({kind: 'refused' as const,
    reason: 'admission_capacity' as const, guarantee: 'attempt_uncommitted_unconsumed' as const,
    attemptRef: {operation: 'submit' as const, attemptId: value.attemptRef.attemptId},
    submissionRef: value.submissionRef, intentCid: value.intentCid});
  type Prepared = Readonly<{kind: 'prepared'; value: object}> | Readonly<{kind: 'failed'; error: unknown}>;
  const prepareOriginal = async (value: AttemptRequest, scope: Scope, requestId: string,
    intent: unknown, fresh: boolean): Promise<Prepared | undefined> => {
    let prepared: object, original: unknown;
    try {
      prepared = await prepareOwned(value, requestId);
      original = preparedValue(prepared);
      prepareSubmit.assertSubmittedIntent?.(original, intent);
    } catch (error) {return {kind: 'failed', error};}
    await assertScope(value, scope);
    if (typeof original !== 'object' || original === null) fail('ClientPreparedSubmissionUnavailable');
    if (fresh && !prepareSubmit.checkSubmissionJournalCapacity(original, JSON.stringify(value.submissionRef),
      intent, value.unresolvedHistory !== undefined)) return undefined;
    return {kind: 'prepared', value: prepared};
  };
  const projectRetained = async (value: AttemptRequest, scope: Scope, requestId: string, intent: unknown,
      kind: 'recorded' | 'already_satisfied', outcome: WireSubmissionLookup) => {
    if (outcome.kind === 'ready' && resumeRetainedRun !== undefined) {
      await resumeRetainedRun(value, outcome.admission.ref, async () => {
        const prepared = await prepareOriginal(value, scope, requestId, intent, false);
        if (prepared === undefined) fail('ClientPreparedSubmissionUnavailable');
        if (prepared.kind === 'failed') throw prepared.error;
        await assertScope(value, scope);
        const request = own(value, preparedSubmission(copyRequest(value, {requestId,
          submission: {...value.submissionRef, intentCid: value.intentCid, currentAuthorization: true}}), prepared.value));
        return Object.freeze({...observation(value, scope), request, journal: values.journal,
          intent: intent as ValuesPreparing['intent']});
      });
      await assertScope(value, scope);
    }
    if (outcome.kind === 'ready' && verifyRetainedModelReplay !== undefined) {
      const {ref} = outcome.admission;
      try {
        await verifyRetainedModelReplay(value, ref, async () => {
          const prepared = await prepareOriginal(value, scope, requestId, intent, false);
          if (prepared === undefined) fail('ClientPreparedSubmissionUnavailable');
          if (prepared.kind === 'failed') throw prepared.error;
          return preparedValue(prepared.value) as object;
        });
        await assertScope(value, scope);
      } catch (error) {
        const issue = originalModelPlanReplayRefusal(error, ref);
        if (issue === undefined) throw error;
        await assertScope(value, scope);
        return immutable(projectModelReplayRejection(value, issue));
      }
    }
    return projectAttempt(value, kind, outcome);
  };
  const runAttempt = async (value: AttemptRequest, originalNameReturned?: true,
    selectedPreparation?: Prepared): Promise<WireSubmissionAttempt> => {
    if (!validSubmissionRef(value.submissionRef) || !validOperationAttemptRef(value.attemptRef) ||
        value.attemptRef.operation !== 'submit') {
      fail('InvalidClientSubmissionAttempt');
    }
    const referenced = await referencedScope(value);
    const authorized = referenced ?? await authorizedScope(value);
    if (authorized === undefined) return immutable({kind: 'refused', reason: 'authorization',
      attemptRef: {operation: 'submit', attemptId: value.attemptRef.attemptId}, guarantee: 'attempt_uncommitted_unconsumed'});
    const intent = submittedIntentOriginal(value);
    if (typeof intent !== 'object' || intent === null || Reflect.has(intent, 'then') ||
        moon.clientSubmittedIntentCid(intent) !== value.intentCid) fail('InvalidClientSubmittedIntent');
    if (referenced !== undefined) {
      // Only a complete admission can be replayed across Local Scopes.
      // Do not open the preparing or dispatch paths for a retained reference.
      const outcome = observeRetainedReady(value, referenced);
      const action = decisions.clientNodeRetainedSubmissionAttemptAction(outcome !== undefined, () =>
        validSubmissionOutcome(outcome!, value.connection, value.submissionRef, value.intentCid, value.unresolvedHistory));
      switch (action) {
        case 'denied': fail('ClientConnectionDenied');
        case 'conflict':
          return immutable({kind: 'conflict', reason: 'intent',
            attemptRef: {operation: 'submit', attemptId: value.attemptRef.attemptId},
            submissionRef: value.submissionRef, intentCid: value.intentCid});
        case 'already_satisfied': return projectAttempt(value, action, outcome!);
      }
    }
    const scope = scopeFields(authorized);
    const preparationProblem = authorized.preparationProblem;
    const originalIntent = intent as ValuesPreparing['intent'];
    const restart = {actorId: value.principalId, unresolvedHistory: value.unresolvedHistory};
    const check = () => submission.checkAttempt({...observation(value, scope), reference: value.submissionRef,
      intent: originalIntent, ...restart}, value.attemptRef, value.intentCid);
    const selected = check();
    if (selected.kind !== 'checked') return selected;
    const {requestId, retained} = selected;
    for (let active = flights.get(requestId); active !== undefined; active = flights.get(requestId)) {
      const outcome = await active;
      await assertScope(value, scope);
      const current = check();
      if (current.kind !== 'checked') return current;
      if (current.retained !== undefined) {
        const original = await observeOutcome(value, scope, current.retained);
        return projectRetained(value, scope, requestId, originalIntent,
          decisions.clientValuesSubmitObserved('joined', original.kind), original);
      }
      if (decisions.clientValuesSubmitAfterUnusedFlight(retained !== undefined, outcome, value.intentCid)) return capacityRefusal(value);
      // The preceding flight left the reference unused. This caller can enter
      // its first admission once any flight installed in the meantime settles.
    }
    let releaseRequestTime: (() => void) | undefined;
    const flight = Promise.resolve().then(async () => {
      if (retained !== undefined) {
        if (retained.problem !== undefined) await assertScope(value, scope);
        const observed = await observeOutcome(value, scope, retained);
        const kind = decisions.clientValuesSubmitObserved('retained', observed.kind);
        if (kind !== undefined) return projectRetained(value, scope, requestId, originalIntent, kind, observed);
      }
      const preparation = preparationProblem === undefined || preparationObservation?.kind === 'local-selector' ? selectedPreparation ??
        await prepareOriginal(value, scope, requestId, originalIntent, retained === undefined) : undefined;
      if (preparationProblem === undefined && preparation === undefined) return capacityRefusal(value);
      let problem = preparationProblem;
      let firstPreparationProblem: ProblemOutcome['problem'] | undefined;
      if (validateBeforeFirstAdmission !== undefined && preparation?.kind === 'prepared' &&
          decisions.clientValuesSubmitNeedsFirstPreparation(retained !== undefined, problem !== undefined)) {
        firstPreparationProblem = validateBeforeFirstAdmission(preparedValue(preparation.value) as object);
        problem = firstPreparationProblem;
      }
      if (problem === undefined && preparation?.kind === 'prepared' && authorizePreparedSubmission !== undefined) {
        try {
          problem = await authorizePreparedSubmission(value, requestId, preparedValue(preparation.value), originalIntent);
        } catch (error) {
          const code = (error as Failure)?.code;
          if (code === undefined || !isClientSubmitRejection(code) ||
              (error as Failure)?.cleanupPending === true || (error as Failure)?.cleanupHandle !== undefined) throw error;
          problem = {code, classification: classification(code)};
        }
      }
      let originalObservation: WireCheckOutcome | null = null;
      let observeCheck: (() => Promise<WireCheckOutcome | null>) | undefined;
      if (preparation?.kind === 'failed') {
        const {error} = preparation;
        if (preparationObservation !== undefined || observeOriginalPreparationFailure === undefined) {
          originalObservation = await observeSubmittedCheck(preparationObservation?.observe, error, value);
          if (preparationProblem === undefined || originalObservation !== null) {
            const refusal = requestProgramPreparationRefusalCode(error);
            if (refusal === undefined || !isClientSubmitRejection(refusal) ||
                (error as Failure)?.cleanupPending === true || (error as Failure)?.cleanupHandle !== undefined) throw error;
            firstPreparationProblem = {code: requestProgramPreparationProblemCode(error) ?? refusal,
              classification: classification(refusal)};
            problem = firstPreparationProblem;
          } else if ((error as Failure)?.cleanupPending === true || (error as Failure)?.cleanupHandle !== undefined) {
            throw error;
          }
        } else {
          const refusal = requestProgramPreparationRefusalCode(error) ?? (error as Failure)?.code;
          if (refusal === undefined || !isClientSubmitRejection(refusal) ||
              (error as Failure)?.cleanupPending === true || (error as Failure)?.cleanupHandle !== undefined) throw error;
          observeCheck = () => observeSubmittedCheck(observeOriginalPreparationFailure, error, value);
          const checkObservation = await observeCheck();
          const candidate: ProblemOutcome = {kind: retained === undefined ? 'not_accepted' : 'preparation_failed',
            submissionRef: value.submissionRef, intentCid: value.intentCid,
            problem: submissionPreparationProblem(error, value, checkObservation)};
          const disclosed = await discloseOutcome(value, candidate, scope,
            {intentWire: moon.clientSubmittedIntentWire(originalIntent)}, checkObservation);
          if (disclosed.kind !== 'not_accepted' && disclosed.kind !== 'preparation_failed') fail('InvalidClientHostSubmissionOutcome');
          problem = disclosed.problem;
          if (preparationProblem === undefined) firstPreparationProblem = problem;
        }
      }
      if (problem !== undefined) {
        await assertScope(value, scope);
        const original = observation(value, scope);
        let acceptedOriginal = retained;
        if (acceptedOriginal === undefined) {
          const physical = operation(value, scope);
          const accepted = await record.recordAttempt({...physical, reference: value.submissionRef,
            intent: originalIntent, ...restart, reauthorize: () => reauthorize(value, scope),
            initialProblem: firstPreparationProblem},
          value.attemptRef, value.intentCid);
          if (accepted.kind !== 'prepared') return accepted;
          // Delegation is a refusal of an accepted preparation. Preserve its
          // original attempt and the later-failure projection on lookup.
          if (firstPreparationProblem === undefined) acceptedOriginal = submission.observe(original);
        }
        if (acceptedOriginal?.phase === 'preparing') {
          submission.preparationFailed({...original, intent: originalIntent},
            acceptedOriginal.outerRevision, problem);
        }
        await assertScope(value, scope);
        const finished = submission.observe(original);
        if (finished === undefined) fail('ClientSubmittedIntentCustodyLost');
        const outcome = await observeOutcome(value, scope, finished, await observeCheck?.());
        if (originalObservation !== null && preparation?.kind === 'failed') {
          const checkObservation = await observeSubmittedCheck(preparationObservation?.observe, preparation.error, value);
          await assertScope(value, scope);
          if (checkObservation !== null) return projectAttempt(value, 'recorded', {...outcome, checkObservation});
        }
        return projectAttempt(value, 'recorded', outcome);
      }
      if (preparation?.kind !== 'prepared') fail('ClientPreparedSubmissionUnavailable');
      const prepared = preparation.value;
      if (selectedPreparation !== undefined) await assertScope(value, scope);
      const candidate = Object.freeze(own(value, preparedSubmission(copyRequest(value, {requestId}), prepared)));
      if (admitPreparedSubmission !== undefined && admitPreparedSubmission(candidate) !== undefined) {
        fail('ClientPreparedSubmissionUnavailable');
      }
      if (originalNameReturned !== true) {
        const physical = operation(value, scope);
        const accepted = await record.recordAttempt({...physical, reference: value.submissionRef,
          intent: originalIntent, ...restart, reauthorize: () => reauthorize(value, scope)}, value.attemptRef, value.intentCid);
        if (accepted.kind !== 'prepared') return accepted;
      }
      await assertScope(value, scope);
      const original = observation(value, scope);
      const {retained: expected, observe} = decisions.clientValuesSubmitDispatchOriginal(submission.observe(original), value.intentCid);
      if (observe) {
        const observed = await observeOutcome(value, scope, expected);
        return projectAttempt(value, decisions.clientValuesSubmitObserved('dispatch', observed.kind), observed);
      }
      const submitted = own(value, preparedSubmission(copyRequest(value, {requestId,
        submission: {...value.submissionRef, intentCid: value.intentCid, currentAuthorization: true}}), prepared));
      const clock = retainRequestTime(value.submissionRef);
      releaseRequestTime = clock.release;
      let effectAdmission: string | undefined;
      let unadmittedFailure: {error: unknown} | undefined;
      let reply;
      try {
        reply = await submit(submitted, Object.freeze({...original, journal: values.journal,
          request: submitted, intent: originalIntent,
          observeUnadmittedPreparationFailure(error: unknown): never {
            unadmittedFailure = {error};
            throw error;
          },
          effectFirstWrite(input: ValuesEffectAdmission) {
            const committed = submission.effectFirstWrite({...input, ...original,
              intent: originalIntent, requestObservedAt: clock.observedAt});
            effectAdmission = committed.admissionWire;
            return committed.pending;
          }}));
      } catch (primary) {
        try {
          await assertScope(value, scope);
          const current = submission.observe(observation(value, scope));
          if (current !== undefined) {
            const outcome = await observeOutcome(value, scope, current);
            const kind = decisions.clientValuesSubmitObserved('lost_reply', outcome.kind);
            if (kind !== undefined) return projectAttempt(value, kind, outcome);
            // Only a refusal from the original preparation before the first Run
            // write is conclusive. A storage exception still requires lookup.
            const code = requestProgramPreparationRefusalCode(primary) ?? (primary as Failure)?.code;
            if (current.phase === 'preparing' && current.internallyAccepted === undefined &&
                current.outerRevision === expected.outerRevision && current.intentCid === expected.intentCid &&
                unadmittedFailure !== undefined && Object.is(unadmittedFailure.error, primary) &&
                isClientSubmitRejection(code) && (primary as Failure)?.cleanupPending !== true &&
                (primary as Failure)?.cleanupHandle === undefined) {
              submission.preparationFailed({...observation(value, scope), intent: originalIntent},
                expected.outerRevision, submissionPreparationProblem(primary, value, null));
              const failed = submission.observe(observation(value, scope));
              if (failed !== undefined) return projectAttempt(value, 'recorded', await observeOutcome(value, scope, failed));
            }
          }
        } catch { /* Preserve original submit failure if there is no exact outcome. */ }
        throw primary;
      }
      await assertScope(value, scope);
      const admission = decisions.clientValuesSubmitAdmission(reply, scope.namespaceId, scope.authorityScopeCid);
      if (effectAdmission !== undefined) {
        const outcome = ready(value, expected.intentCid, effectAdmission, expected.unresolvedHistory);
        if (outcome.admission.ref.runDefinitionCid !== admission.ref.runDefinitionCid ||
            outcome.admission.revision !== admission.revision) fail('InvalidClientHostSubmissionOutcome');
        return projectAttempt(value, 'recorded', outcome);
      }
      const completed = submission.ready({...observation(value, scope), expectedPreparing: expected.snapshot,
        intentCid: expected.intentCid, definitionCid: admission.ref.runDefinitionCid,
        admissionRevision: BigInt(admission.revision), requestObservedAt: clock.observedAt});
      return projectAttempt(value, 'recorded', ready(value, expected.intentCid, completed.admissionWire, expected.unresolvedHistory));
    });
    flights.set(requestId, flight);
    try {return await flight;}
    finally {
      releaseRequestTime?.();
      if (flights.get(requestId) === flight) flights.delete(requestId);
    }
  };
  const submitAttempt = async (request: AttemptRequest): Promise<WireSubmissionAttempt> => {
    const value = captureSnapshot(request);
    try {return await runAttempt(value);}
    finally {preparationCustody?.finishHandler(value);}
  };
  const submitNamedAttempt = async (request: NamedRequest): Promise<WireNamedSubmissionAttempt> => {
    const value = captureSnapshot(request);
    const {attemptRef, requestName, intentCid, submissionRef, principalId, connection} = value;
    const original = {attemptRef, requestName, intentCid};
    const project = (answer: unknown) => {
      if (!validNamedSubmissionAttempt(answer, connection, requestName, submissionRef, intentCid, attemptRef)) {
        fail('InvalidClientHostSubmissionOutcome');
      }
      return immutable(answer as WireNamedSubmissionAttempt);
    };
    const refuse = (reason: Extract<WireNamedSubmissionAttempt, {kind: 'refused'}>['reason']) =>
      project({...original, kind: 'refused', reason, guarantee: 'attempt_uncommitted_unconsumed'});
    try {
      if (!validSubmissionName(requestName) || !validSubmissionRef(submissionRef) ||
          !validOperationAttemptRef(attemptRef) || attemptRef.operation !== 'submit') {
        fail('InvalidClientSubmissionAttempt');
      }
      const authorized = await authorizedScope(value);
      if (authorized === undefined) return refuse('authorization');
      const scope = scopeFields(authorized);
      const intent = submittedIntentOriginal(value);
      if (typeof intent !== 'object' || intent === null || Reflect.has(intent, 'then') ||
          moon.clientSubmittedIntentCid(intent) !== intentCid) fail('InvalidClientSubmittedIntent');
      const originalIntent = intent as ValuesPreparing['intent'];
      const physical = {...operation(value, scope), reference: submissionRef,
        intent: originalIntent, reauthorize: () => reauthorize(value, scope)};
      const name = {principal: principalId, name: requestName};
      const current = submission.observeName({...physical, ...name});
      if (current.kind === 'retained') {
        const outcome = await lookupSubmission(own(value, {principalId, connection, submissionRef: current.reference}));
        await assertScope(value, scope);
        return project({...original, kind: 'observed', outcome});
      }
      if (current.kind === 'conflict') return project({...original, kind: 'conflict', reason: 'intent'});
      if (current.kind === 'full') return refuse('admission_capacity');
      if (current.kind !== 'missing') fail('ClientSubmissionNameUnresolvable');
      const checked = submission.checkAttempt(physical, attemptRef, intentCid);
      if (checked.kind === 'refused') return refuse(checked.reason);
      if (checked.kind !== 'checked' || checked.retained !== undefined) fail('ClientSubmissionNameReferenceUsed');
      const prepared = await prepareOriginal(value, scope, checked.requestId, originalIntent, true);
      if (prepared === undefined) return refuse('admission_capacity');
      if (prepared.kind === 'failed') await assertScope(value, scope);
      const accepted = await record.recordNamedAttempt(physical, attemptRef, intentCid, name);
      if (accepted.kind === 'conflict') {
        return project({...original, kind: accepted.kind, reason: accepted.reason});
      }
      if (accepted.kind === 'refused') return refuse(accepted.reason);
      const selected = accepted.preparation;
      let outcome: WireSubmissionLookup;
      if (selected.kind === 'retained-name') {
        outcome = await lookupSubmission(own(value, {principalId, connection, submissionRef: selected.reference}));
      } else if (selected.kind === 'inserted') {
        // The name Write returned a disposition. Run admission rereads the
        // durable Preparing and holds its own decoded and encoded rows.
        finishNamedPreparation?.(value);
        const result = await runAttempt(value, true, prepared);
        if (result.kind !== 'recorded' && result.kind !== 'already_satisfied') {
          // The name and original intent were already committed together.
          // An execution-stage refusal cannot certify the named attempt unconsumed.
          fail('ClientSubmissionOutcomeUnavailable');
        }
        outcome = result.outcome;
      } else if (selected.kind === 'observed') {
        // A fresh exact Read recovered Preparing after a missing return.
        // The recovery path has no permission to start an execution.
        outcome = {kind: 'preparing', intentCid, submissionRef};
      } else {
        fail('ClientSubmissionNameCustodyLost');
      }
      await assertScope(value, scope);
      return project({...original, kind: 'observed', outcome});
    } finally {preparationCustody?.finishHandler(value);}
  };
  return Object.freeze({
    submitAttempt,
    submitNamedAttempt,
    lookupSubmission,
    lookupRequest,
  });
}
