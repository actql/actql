import {validWireRunPlanViewShape, validWireRunExplanationViewShape, validWireRunExplanationContextViewShape,
  validWireRunSampleShape, validWireStaticExplanationViewShape, validWireRunViewShape, validWireSampleSelectorShape, validWireControlCommandShape, validWireControlOperationRefShape,
  validWireControlOperationLookupShape} from './interactive-control.generated.js';
import type {WireControlCommand, WireControlOperationLookup, WireControlOperationRef} from './interactive-control.generated.js';
import type * as Public from './index.js';
import {admitAttachReference as admitWireAttachReference, admitAttachedRun as admitWireAttachedRun,
  wireCancellationAttempt, wireCancellationLookup, wireCancellationOutcome, wireCancellationTarget,
  wireResultDescription, wireExplanationBinding, wireExplanationPlanBinding, wireControlLookup, wireCheckpointPage,
  wireResolveResults, wireDeliveryLookup, wireRequestCancellation,
  wireResourceListing, wireResourceInspection, wireResourcePeek, wireEpochOrder, wireSameSubmission,
  wireSubmissionRestart, wireSubmitReply, wireSubmissionOutcome, wireSubmissionLookup, wireSubmissionAttempt, wireNamedSubmissionAttempt,
  ownerWireLimits, clientHttpViewIssue, validRunInspectView as validInspectReply, validRunSampleReferenceView,
  validOwnerWireReply, admitClientRequest,
  clientRequestLimits, clientWorkspaceAssertion, validClientSubmissionLabel} from './client-host.generated.js';
export {validInspectHostInput, readBoundedInspectWire, validInspectLegacyState, inspectHasPark, ownerSnapshotChecks, ownerSnapshotMatches}
  from './client-host.generated.js';
export {ownerHostKey, validOwnerPosition, validOwnerHostCursors, prepareOwnerSources, projectOwnerSnapshot,
  planOwnerHistory, projectOwnerHistory, ownerDisclosure, defaultOwnerWireRequest, projectObservedOwner,
  setUnmatchedOwnerCursors, fitOwnerProjection,
  validOwnerCursorClock, ownerCursorExpiry, ownerCursorTime} from './client-host.generated.js';

// Unchecked private field views derive from the existing public DTO union.
// The original runtime validators below remain the sole structural admission.
type UnionKeys<T> = T extends unknown ? keyof T : never;
type Field<T, K extends PropertyKey> = T extends unknown ? K extends keyof T ? T[K] : never : never;
type Fields<T> = {[K in UnionKeys<T>]: Field<T, K>};
type RequestFields = Fields<Public.WireClientBody>;
type SnapshotObserver = Parameters<typeof Public.snapshotClientRequest>[1];
export {acceptedCredentialHttpStatus} from './client-host.generated.js';
export {hostObservationProfile} from './client-host.generated.js';
export {credentialHttpAuthorizationHeaders, credentialHttpBearerPrefix, credentialHttpRequestHeaderLimit,
  credentialTokenFits, validCredentialGrantCid, effectHttpOriginal, effectHttpReadLimits, modelHttpCredentialEnvironmentValid,
  modelHttpChatAcceptsCompletion, registeredSdkCredentialWirePositionValid,
  registeredSdkRequestHeaderCountValid} from './client-host.generated.js';
export {checkReasonSchemaCid, checkOutcomeSchemaCid, checkOutcomeProtocol, runStateProtocol} from './client-host.generated.js';
export * from './interactive-control.generated.js';
// Structural Client–Host wire admission only. The Host's MoonBit owners decide
// identities, authorization, state transitions, publication and retry.
import {validDeliveryAttempt, validDeliveryRecord,
  validHostReleaseReceipt} from './publication.generated.js';
import {clientHostRequestKeys, validClientRequestOptionalFields,
  validProfileContract, validAdmissionContract, validCancellationShape,
  validCancellationRefShape, validCancellationLookupShape,
  validCheckpointSummaryShape, validConnectionShape, validHeldContract,
  validRequestLookupContract,
  validRequestCancellationShape, validResultDescriptionShape, validResolveItemShape,
  validResolveResultShape, validResourceInspectionShape,
  validResourceListingShape, validResourcePeekShape,
  validRunRefShape, validCheckOutcomeContract} from './client-host.generated.js';
import {validSubmissionEpochShape, validSubmissionRefShape,
  validSubmissionOutcomeShape, validSubmissionLookupShape, validSubmissionRestartShape} from './client-host.generated.js';
import {validOperationAttemptRefShape, validCancellationAttemptShape, validSubmissionAttemptShape} from './client-host.generated.js';
import {validSubmissionNameShape, validNamedSubmissionAttemptShape} from './client-host.generated.js';
import {validOwnerCursorShape, validOwnerObservationsShape} from './client-host.generated.js';
export {clientHostOperations} from './client-host.generated.js';
export {originalHttpDeadline} from './client-host.generated.js';
export {ownCredentialResponseHeaderNames} from './client-host.generated.js';
export {waitAfterHttpReadFollowUp, waitAfterHttpReadResponse} from './client-host.generated.js';
export {clientErrorHttpStatus, clientPublicHttpError, httpsRequestBodyBudget, httpsDeclaredBodyFits, httpsExactRoute, httpsRoutePrefix, httpsExactRequestBody, httpsListenerPort,
  installedHttpHostFields, installedHttpAuthorizationFields, defaultHttpRequestBytes, acceptsInstalledHttpRequest,
  httpsListenerProgress, httpsResponseProgress} from './client-host.generated.js';
// Legacy JSON/YAML spellings remain accepted by the transport Client. The
// named spellings select the corresponding installed source frontend.
const requestLimits = clientRequestLimits();
export const clientSourceFormats: typeof Public.clientSourceFormats = Object.freeze([...requestLimits.formats]);
export const checkpointLimits: typeof Public.checkpointLimits = Object.freeze({...requestLimits.checkpoints});
export const resourceLimits: typeof Public.resourceLimits = Object.freeze({...requestLimits.resources});
export const checkpointCandidateLimits: typeof Public.checkpointCandidateLimits =
  Object.freeze({...requestLimits.checkpointCandidate});
// Whole response limits, including the envelope and nested type descriptors.
// These are UTF-8 JSON wire bytes and structural budgets, not payload limits.
export const resultDescriptionLimits: typeof Public.resultDescriptionLimits = Object.freeze({...requestLimits.description});
export function withinResultDescriptionLimits(value: unknown,
  limits: typeof resultDescriptionLimits = resultDescriptionLimits): boolean {
  if (!(Object.keys(resultDescriptionLimits) as (keyof typeof resultDescriptionLimits)[]).every(key =>
    Number.isSafeInteger(limits?.[key]) && limits[key] > 0 &&
    limits[key] <= resultDescriptionLimits[key])) return false;
  let nodes = 0;
  const seen = new Set();
  const work: [unknown, number][] = [[value, 1]];
  while (work.length) {
    const [item, depth] = work.pop()!;
    if (++nodes > limits.maxNodes || depth > limits.maxDepth) return false;
    if (item !== null && typeof item === 'object') {
      if (seen.has(item)) return false;
      seen.add(item);
      const entries = Object.entries(item);
      // Object keys also occupy nodes in the canonical wire budget.
      if (!Array.isArray(item)) nodes += entries.length;
      if (nodes + work.length + entries.length > limits.maxNodes) return false;
      for (const [, child] of entries) work.push([child, depth + 1]);
    }
  }
  try {
    return new TextEncoder().encode(JSON.stringify(value)).byteLength <=
      limits.maxWireBytes;
  } catch { return false; }
}
export function validResultDescription(value: unknown, expected: Readonly<{ref: Public.WireRunRef; resultName: string;
    format: 'json' | 'jsonl' | 'csv'}>,
  limits: typeof resultDescriptionLimits = resultDescriptionLimits): value is Public.WireResultDescription {
  return withinResultDescriptionLimits(value, limits) && validResultDescriptionShape(value) &&
    validRunRef(expected?.ref) && wireResultDescription(value, expected);
}

export function validRunRef(value: unknown): value is Public.WireRunRef {
  return validRunRefShape(value);
}

export function validSubmissionEpoch(value: unknown): value is Public.WireSubmissionEpoch {
  return validSubmissionEpochShape(value) && wireEpochOrder(value);
}

function submissionLabel(value: string) {
  return value.isWellFormed() && value.normalize('NFC') === value &&
    validClientSubmissionLabel(value, new TextEncoder().encode(value).byteLength);
}

export function validSubmissionRef(value: unknown): value is Public.WireSubmissionRef {
  return validSubmissionRefShape(value) && validSubmissionEpoch(value.epoch) && submissionLabel(value.nonce);
}

export function validSubmissionName(value: unknown): value is Public.WireSubmissionName {
  return validSubmissionNameShape(value) && submissionLabel(value);
}

export function sameSubmissionRef(left: unknown, right: unknown): boolean {
  return validSubmissionRef(left) && validSubmissionRef(right) && wireSameSubmission(left, right);
}

export function validSubmissionRestart(value: unknown, fresh: Public.WireSubmissionRef): value is Public.WireSubmissionRestart {
  return validSubmissionRestartShape(value) && validSubmissionRef(value.submissionRef) &&
    validSubmissionRef(fresh) && wireSubmissionRestart(value.submissionRef, fresh);
}

export function validSubmissionOutcome(value: unknown, selected: Public.WireConnection, expected: Public.WireSubmissionRef, intentCid?: string, unresolvedHistory?: Public.WireSubmissionRestart): value is Public.WireSubmissionOutcome {
  return wireSubmissionOutcome(submissionShapes, value, selected, expected, intentCid, unresolvedHistory, arguments.length >= 5);
}

export function validSubmissionLookup(value: unknown, selected: Public.WireConnection, expected: Public.WireSubmissionRef): value is Public.WireSubmissionLookup {
  return wireSubmissionLookup(submissionShapes, value, selected, expected);
}

export function validSubmissionAttempt(value: unknown, selected: Public.WireConnection, expected: Public.WireSubmissionRef, intentCid: string, attemptRef: Public.WireOperationAttemptRef, unresolvedHistory?: Public.WireSubmissionRestart): value is Public.WireSubmissionAttempt {
  return validSubmissionAttemptShape(value) &&
    wireSubmissionAttempt(submissionShapes, value, selected, expected, intentCid, attemptRef, unresolvedHistory);
}

// A scoped name can resolve a reference issued under an earlier connection's
// epoch. This separate envelope never relaxes explicit-epoch correlation.
export function validNamedSubmissionAttempt(value: unknown, selected: Public.WireConnection, name: Public.WireSubmissionName, candidate: Public.WireSubmissionRef, intentCid: string, attemptRef: Public.WireOperationAttemptRef): value is Public.WireNamedSubmissionAttempt {
  return validNamedSubmissionAttemptShape(value) &&
    wireNamedSubmissionAttempt(submissionShapes, value, selected, name, candidate, intentCid, attemptRef);
}

// This is one existing Engine-owned Run-state component. The public Client
// snapshot must also carry publication, cancellation and physical stop facts.
export const ownerObservationLimits: typeof Public.ownerObservationLimits = ownerWireLimits();
export const validOwnerObservations: typeof Public.validOwnerObservations = (value, ref, limits = ownerObservationLimits) =>
  validOwnerWireReply(value, ref, limits, validRunRef,
    (data, maxWireBytes) => withinResultDescriptionLimits(data, {...resultDescriptionLimits, maxWireBytes}),
    validOwnerObservationsShape);

// The registered contract and generated validator enforce verdict/coverage
// consistency as well as shape, without enumerating reason codes.
export function validCheckOutcome(value: unknown): value is Public.WireCheckOutcome {
  return validCheckOutcomeContract(value);
}

export const validClientConnection: typeof Public.validClientConnection = validConnectionShape as typeof Public.validClientConnection;

// A target assertion is separate from authorization. The second argument must
// come from the Host's authenticated/installed Workspace binding, never from
// a caller's connection or Run reference. No assertion preserves the existing
// endpoint contract; a Host with no binding cannot accept an asserted target.
export const clientWorkspaceMatches: typeof Public.clientWorkspaceMatches = (connection, authenticatedWorkspaceId) =>
  clientWorkspaceAssertion(connection.workspaceId, authenticatedWorkspaceId);

// Native brands are captured once; inspecting a caller's prototype or
// Symbol.toStringTag would add observable getters/Proxy traps to the snapshot.
const snapshotStringValueOf = String.prototype.valueOf;
const snapshotRawJSONBrand = (JSON as typeof JSON & {isRawJSON?: (value: unknown) => boolean}).isRawJSON;

// Client requests observe the JSON value actually submitted at this boundary.
// Preserve ordinary JSON serialization, but never replace source numbers.
function snapshotRequest(value: unknown, numberError: string, observe?: SnapshotObserver): unknown {
  let units = 0, reserved = 0, values = 0, reservedValues = 0;
  const document = JSON.stringify(value, (key, item: unknown) => {
    let number = item, boxed = false;
    if (item !== null && typeof item === 'object') {
      // Brand-check without invoking user coercion, including across realms.
      try { Number.prototype.valueOf.call(item); boxed = true; }
      catch { /* Ordinary objects retain their JSON serialization. */ }
    }
    // JSON unwraps Number objects with ToNumber, including custom coercion.
    // Return that primitive so serialization cannot coerce it again unchecked.
    if (boxed) number = +(item as number);
    if (typeof number === 'number' &&
        (!Number.isFinite(number) || Object.is(number, -0))) {
      throw new TypeError(numberError);
    }
    let selected = boxed ? number : item;
    let rawUnits = 0;
    if (observe !== undefined && !boxed && item !== null && typeof item === 'object') {
      let stringObject = false;
      try {snapshotStringValueOf.call(item);stringObject = true;}
      catch { /* Ordinary objects retain their native serialization. */ }
      // JSON performs ToString with the string hint for actual String boxes.
      // Return that primitive so native serialization cannot coerce it again.
      if (stringObject) selected = `${item}`;
      else if (typeof snapshotRawJSONBrand === 'function' && snapshotRawJSONBrand(item)) {
        // The native brand excludes copied objects and Proxies. Its original
        // frozen rawJSON field is DATA, not another caller property getter.
        rawUnits = (item as {rawJSON: string}).rawJSON.length;
      }
    }
    if (observe !== undefined) {
      // Observe the SAME native traversal after its existing numeric rule.
      // Reading primitive String lengths does not repeat a getter/toJSON,
      // enumerate a Proxy or coerce a boxed Number again. Geometric growth
      // avoids a Resource/current callback for every field or array item.
      units += 1 + key.length + rawUnits + (typeof selected === 'string' ? selected.length : 0);
      values++;
      if (!Number.isSafeInteger(units) || !Number.isSafeInteger(values)) {
        throw new RangeError('ClientSnapshotSizeOverflow');
      }
      if (units > reserved || values > reservedValues) {
        const nextValues = values > reservedValues ? Math.max(values, reservedValues * 2) : reservedValues;
        const next = Math.max(nextValues, units > reserved ? Math.max(units, reserved * 2) : reserved);
        if (!Number.isSafeInteger(next) || !Number.isSafeInteger(nextValues)) {
          throw new RangeError('ClientSnapshotSizeOverflow');
        }
        observe(next, undefined, nextValues);
        reserved = next;reservedValues = nextValues;
      }
    }
    return selected;
  });
  if (observe !== undefined) observe(reserved, document, reservedValues);
  return JSON.parse(document as string) as unknown;
}

// One serialization owner for check and submit. Preserve the existing check
// helper's error spelling for direct consumers. SDK callers map local refusal.
export const snapshotClientRequest: typeof Public.snapshotClientRequest = (value, observe) =>
  snapshotRequest(value, 'UnrepresentableClientNumber', observe);
export const snapshotCheckRequest: typeof Public.snapshotCheckRequest = value =>
  snapshotRequest(value, 'UnrepresentableCheckNumber');

// Synchronous Host ingress preparation. Capture the original Workspace target
// before serialization or an awaited authentication/authorization boundary.
// Authentication, authorization and transport-specific reading stay outside.
function freezeCapturedRequest<T>(value: T): T {
  if (value !== null && typeof value === 'object') {
    for (const child of Object.values(value)) freezeCapturedRequest(child);
    Object.freeze(value);
  }
  return value;
}

export function prepareClientHostRequest(operation: Public.ClientHostOperation, original: unknown, retainSnapshot: boolean = false): Readonly<{body: unknown; connection: Public.WireConnection}> | undefined {
  if (!validClientBody(operation, original)) return undefined;
  const suppliedConnection = (original as RequestFields).connection;
  const connection = Object.freeze({...suppliedConnection,
    consentRefs: Object.freeze([...suppliedConnection.consentRefs]),
    runners: Object.freeze([...suppliedConnection.runners])});
  if (!validClientConnection(connection)) return undefined;
  let body = original as RequestFields, snapshotted = false;
  if (operation === 'check') {
    // Observe the original serializer once, before spreading can erase it.
    try { body = snapshotCheckRequest(body) as RequestFields; }
    catch { return undefined; }
    if (!validClientBody(operation, body)) return undefined;
    snapshotted = true;
  }
  // A serializer cannot remove or replace the captured Workspace assertion.
  body = {...body, connection};
  if (['submit-intent', 'submit-named-intent', 'restart-intent', 'lookup-submission', 'owner-observations',
    'plan', 'static-explanation', 'inspect-run', 'run-plan', 'run-explanation',
    'run-explanation-context', 'run-sample', 'lookup-control-operation', 'resume-run'].includes(operation)) {
    try { body = snapshotClientRequest(body) as RequestFields; }
    catch { return undefined; }
    if (!validClientBody(operation, body)) return undefined;
    snapshotted = true;
  }
  // The structural read's original ref cannot change during awaited Host
  // authentication/authorization. This is its already-captured private copy.
  if (operation === 'run-explanation' || operation === 'run-explanation-context') Object.freeze(body.ref);
  if (operation === 'run-sample' || operation === 'lookup-control-operation' || operation === 'resume-run') {
    Object.freeze(body.ref);
    freezeCapturedRequest(operation === 'run-sample' ? body.selector :
      operation === 'resume-run' ? body.command : body.operationRef);
  }
  if (retainSnapshot === true) {
    if (!snapshotted) {
      try { body = snapshotClientRequest(body) as RequestFields; }
      catch { return undefined; }
      if (!validClientBody(operation, body)) return undefined;
    }
    // Both are Owner-captured values. Retain the original Workspace target,
    // not a second representation of its identical immutable connection.
    body.connection = connection;
    freezeCapturedRequest(body);
  }
  return Object.freeze({body, connection});
}

// Borrow the generated guards and original DTOs. The common admission policy
// selects operations and budgets without serializing the Program or invoking
// a second submit path for an intent.
const requestShapes: Parameters<typeof admitClientRequest>[1] = {
  keys: clientHostRequestKeys, optional: validClientRequestOptionalFields,
  connection: validClientConnection, run: validRunRefShape, submission: validSubmissionRef,
  restart: (value, fresh) => validSubmissionRestart(value, fresh as Public.WireSubmissionRef),
  submissionName: validSubmissionName, attempt: value => validOperationAttemptRef(value),
  sample: validWireSampleSelectorShape, control: validWireControlOperationRefShape,
  command: validWireControlCommandShape, resolve: validResolveItemShape,
  cursor: validOwnerCursorShape, cancellation: value => validCancellationRef(value),
};

const submissionShapes: Parameters<typeof wireSubmissionOutcome>[0] = {
  request: requestShapes, admission: validAdmissionContract, held: validHeldContract,
  check: validCheckOutcomeContract, outcome: validSubmissionOutcomeShape, lookup: validSubmissionLookupShape,
};

export function validClientBody<O extends Public.ClientHostOperation>(operation: O, body: unknown): body is Public.WireClientBodyByOperation[O] {
  return admitClientRequest(requestLimits, requestShapes, operation, body);
}

// The caller admits the closed static response before checking its original bindings.
export function validStaticExplanationBinding(view: Public.WireStaticExplanationView): boolean {
  return wireExplanationBinding(view);
}

export const validExplanationPlanBinding: typeof Public.validExplanationPlanBinding = wireExplanationPlanBinding;

export const validRunReferenceView: typeof Public.validRunReferenceView =
  <View extends {run_ref: Public.WireRunRef}>(view: unknown, expected: Public.WireRunRef,
    shape: (value: unknown) => value is View): view is View => validInspectReply(view, expected, shape);

export const validRunSampleReference: typeof Public.validRunSampleReference =
  (view, expected): view is Public.WireRunSample => validRunSampleReferenceView(view, expected, validWireRunSampleShape);


// Structural Host replies bind connection and request identity without
// deciding Run admission, authorization, retry or state transitions.
export const validClientProfile: typeof Public.validClientProfile = (value: unknown, selected: Public.WireConnection): value is Public.WireClientProfile => validProfileContract(value, selected) &&
  (value.submissionEpoch === undefined || validSubmissionEpoch(value.submissionEpoch));
export const validClientAdmission: typeof Public.validClientAdmission = validAdmissionContract;
export const admitAttachReference: typeof Public.admitAttachReference =
  value => admitWireAttachReference(value, validRunRefShape);
export const admitAttachedRun: typeof Public.admitAttachedRun =
  (value, selected, requested) => admitWireAttachedRun(value, selected, requested, validAdmissionContract);
export const validRunInspectView: typeof Public.validRunInspectView =
  (view, expected) => validInspectReply(view, expected, validWireRunViewShape);

// A request the Host holds before any Run exists: waiting on a
// `prepare_attempt` Checkpoint, resuming after an approval, or ended without
// a Run. Once the Run exists the lookup is `found` with its RunRef.
export const validHeldRequest: typeof Public.validHeldRequest = validHeldContract;
export const validRequestLookup: typeof Public.validRequestLookup = validRequestLookupContract;

// A submit reply: the admitted Run, or the held request (no Run yet).
export function validSubmitReply(value: unknown, selected: Public.WireConnection, expectedRequestId: string): value is Public.WireSubmitReply {
  return wireSubmitReply(submissionShapes, value, selected, expectedRequestId);
}

// One authorized page of waiting Checkpoints (safe metadata only).
export function validCheckpointPage(value: unknown, limit: number): value is Public.WireCheckpointPage {
  return wireCheckpointPage(value, limit, undefined, validCheckpointSummaryShape);
}

// Exact pending-ID metadata only; it issues no approval or completion fact.
export function validCheckpointLookup(value: unknown, checkpointId: string): value is Public.WireCheckpointPage {
  return clientHostRequestKeys('checkpoints', {checkpointId})!.includes('checkpointId') &&
    validClientRequestOptionalFields('checkpoints', {checkpointId}) &&
    wireCheckpointPage(value, 1, checkpointId, validCheckpointSummaryShape);
}

export function validResolveItem(value: unknown): value is Public.WireResolveItem {
  return validResolveItemShape(value);
}

// Per-item answers, in request order, one per submitted Checkpoint.
export function validResolveResults(value: unknown, items: readonly Readonly<{checkpointCid: string}>[]): value is Readonly<{results: readonly Public.WireResolveResult[]}> {
  return wireResolveResults(value, items, validResolveResultShape);
}

// Generated guards validate the published shapes. These checks bind the
// requested identity and related owner-issued evidence across those shapes.
const shape = (value: unknown, required: readonly string[], optional: readonly string[] = []): value is Record<string, unknown> => value !== null &&
  typeof value === 'object' && !Array.isArray(value) &&
  required.every(key => Object.hasOwn(value, key)) &&
  Object.keys(value).every(key => required.includes(key) ||
    optional.includes(key));

export function validDeliveryAttemptLookup(value: unknown, expected: Readonly<{attemptId: string; runDefinitionCid: string;
    resultName: string}>): value is Public.WireDeliveryAttemptLookup {
  return wireDeliveryLookup(value, expected, validDeliveryAttempt, validDeliveryRecord, validHostReleaseReceipt);
}

export const validCancellationRef: typeof Public.validCancellationRef = (value: unknown): value is Public.WireCancellationRef => validCancellationRefShape(value) &&
  value.namespaceId.isWellFormed() && value.cancelId.isWellFormed();
export const resumeControlOperationRef = (command: WireControlCommand): WireControlOperationRef => ({
  run_ref: command.run_ref, operation_id: command.operation_id, command_cid: command.self_cid,
  accepted_from_revision: command.expected_control_revision,
});

export function validControlOperationLookup(value: unknown, operationRef: WireControlOperationRef): value is WireControlOperationLookup {
  return validWireControlOperationRefShape(operationRef) && validWireControlOperationLookupShape(value) &&
    wireControlLookup(value, operationRef);
}

const httpReadShapes: Parameters<typeof clientHttpViewIssue>[4] = {
  plan: validWireRunPlanViewShape, inspect: validWireRunViewShape,
  explanation: validWireRunExplanationViewShape, context: validWireRunExplanationContextViewShape,
  staticExplanation: validWireStaticExplanationViewShape, sample: validWireRunSampleShape,
  withinLimits: withinResultDescriptionLimits, control: validControlOperationLookup,
  resumeRef: resumeControlOperationRef,
};

// The HTTP writer owns the Read through completion. Lend it the exact JSON
// measured by policy, keeping ordinary Plan serialization lazy.
export const prepareHttpReadView: typeof Public.prepareHttpReadView =
  (operation, body, expected, view, measure, invalid) => {
    let wire: string | undefined;
    const encode = () => wire ??= JSON.stringify(view);
    const issue = clientHttpViewIssue(operation, body, expected, view, httpReadShapes, () => measure(encode()));
    if (issue !== undefined) invalid(issue);
    return encode;
  };

export const validCancellation: typeof Public.validCancellation = (value: unknown, expected?: Public.WireCancellationRef): value is Public.WireCancellation =>
  wireCancellationOutcome(value, expected, validCancellationRef, validCancellationShape);
export const sameRunTarget: typeof Public.sameRunTarget = (value, expected) =>
  wireCancellationTarget(value, expected, validCancellationRef, validCancellationShape);
export function validCancellationLookup(value: unknown, expected: Public.WireCancellationRef): value is Public.WireCancellationLookup {
  return validCancellationLookupShape(value) &&
    wireCancellationLookup(value, expected, validCancellationRef, validCancellationShape);
}

export const validOperationAttemptRef: typeof Public.validOperationAttemptRef = (value: unknown): value is Public.WireOperationAttemptRef => validOperationAttemptRefShape(value) &&
  value.attemptId.isWellFormed();
export function validCancellationAttempt(value: unknown, expected: Public.WireCancellationRef, attemptRef: Public.WireOperationAttemptRef): value is Public.WireCancellationAttempt {
  return validOperationAttemptRef(attemptRef) && validCancellationAttemptShape(value) &&
    validOperationAttemptRef(value.attemptRef) &&
    wireCancellationAttempt(value, expected, attemptRef, validCancellationRef, validCancellationShape);
}

// The reply to a request cancellation. `accepted` means the cancellation is
// durable, not that anything stopped or was cleaned up. A reply for a
// request whose Run exists names that Run.
export function validRequestCancellation(value: unknown, expectedRequestId: string): value is Public.WireRequestCancellation {
  return validRequestCancellationShape(value) && wireRequestCancellation(value, expectedRequestId);
}

const utf8Bytes = (text: string) => new TextEncoder().encode(text).length;
const parseWireJson = (text: string): unknown => {
  try { return JSON.parse(text); } catch { return undefined; }
};

// One page of Resource names answering the exact request. Names are unique.
export function validResourceListing(value: unknown, expected: Readonly<{resourceConnection: string; limit: number}>): value is Public.WireResourceListing {
  return shape(expected, ['resourceConnection', 'limit']) && validResourceListingShape(value) &&
    wireResourceListing(value, expected);
}

// A ready inspection carries only its bounded summary object; a Resource
// that needs Catalog evidence carries only the reason.
export function validResourceInspection(value: unknown, expected: Readonly<{resourceConnection: string; resource: string;
    maxBytes: number}>): value is Public.WireResourceInspection {
  return shape(expected, ['resourceConnection', 'resource', 'maxBytes']) && validResourceInspectionShape(value) &&
    wireResourceInspection(value, expected, utf8Bytes, parseWireJson);
}

// A bounded preview: at most the requested rows, each with exactly the
// requested fields and scalar JSON values. `limited` marks a prefix.
export function validResourcePeek(value: unknown, expected: Readonly<{resourceConnection: string; resource: string;
    fields: readonly string[]; maxRows: number; maxBytes: number}>): value is Public.WireResourcePeek {
  return shape(expected, ['resourceConnection', 'resource', 'fields', 'maxRows', 'maxBytes']) &&
    validResourcePeekShape(value) && wireResourcePeek(value, expected, utf8Bytes, parseWireJson);
}

export {nodeStartupFilePlatform, nodeStartupStateRoot} from './client-host.generated.js';
