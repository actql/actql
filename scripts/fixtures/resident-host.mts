import {checked} from '../../adapters/host-common/runtime-result.mjs';
import type {Definition, EffectAdmission} from './resident-program-issuer.mjs';

// The test receiver runs the common Coordinator in its own link unit.
// Only exact dispatch, observation and acknowledgement wires cross to the
// gateway. Opaque requests, journals and records stay with this instance.
export type Result<T> = {readonly $tag: 1; readonly _0: T} | {readonly $tag: 0; readonly _0: unknown};
type Receiver = {
  residentFixtureIssuePreparedEffectRunMaterials(allowed: EffectAdmission, definition: Definition): Result<string>;
  coordinatorCommitOutputTransition(transition: unknown): Result<unknown>;
  coordinatorExactRetransmissionEligible(record: unknown, request: unknown): boolean;
  coordinatorOutputReportRefusalJson(record: unknown, body: string, reason: string): Result<string>;
  coordinatorAcceptedSiteOutput(durable: unknown): Result<string[]>;
  coordinatorAdmissionDurableJson(admission: unknown): Result<string>;
  coordinatorAdmitCheckedOutputPlan(
    durable: unknown,
    pollBody: string,
    planBody: string,
    expectedResultDefinitionCid: string,
    maxChunks: number,
    maxManifestBytes: number,
    maxReferencedBytes: bigint): Result<unknown>;
  coordinatorAdmitDispatchJson(body: string, claimedCid: string): Result<unknown>;
  coordinatorAdmitDurableJson(body: string): Result<unknown>;
  coordinatorAdmitDurableOutputJson(
    body: string,
    dispatch: unknown,
    expectedResultDefinitionCid: string,
    maxChunks: number,
    maxManifestBytes: number,
    maxReferencedBytes: bigint): Result<unknown>;
  coordinatorAdmitPollNotSeen(body: string, request: unknown): Result<true>;
  coordinatorAdmitResponseJson(body: string, request: unknown, statusReply: boolean): Result<unknown>;
  coordinatorCanRetireCancellationDelivery(record: unknown): boolean;
  coordinatorCanRetireReleaseDelivery(record: unknown): boolean;
  coordinatorCheckedOutputIntentCid(checked: unknown): string;
  coordinatorCommitIntent(admission: unknown): Result<unknown>;
  coordinatorCommitTransition(transition: unknown): Result<void>;
  coordinatorCreateJournal(authority: string): Result<unknown>;
  coordinatorDeliveryEnvelopeJson(request: unknown, body: string): Result<string>;
  coordinatorDispatchCid(request: unknown): string;
  coordinatorDispatchJson(request: unknown): Result<string>;
  coordinatorDispatchRoute(request: unknown): string[];
  coordinatorDurableDispatchCid(durable: unknown): string;
  coordinatorDurableOutputPollJson(durable: unknown): Result<string>;
  coordinatorDurableOutputRequestJson(durable: unknown): Result<string>;
  coordinatorDurableRequest(durable: unknown): unknown;
  coordinatorDurableRevision(durable: unknown): number;
  coordinatorInitialDeliveryEligible(
    record: unknown,
    request: unknown,
    expectedAuthority: string,
    expectedSite: string,
    expectedGeneration: number,
    authorizationCurrent: boolean,
    cancellationRequested: boolean,
    outcomePersistedBeforeEverySend: boolean): Result<boolean>;
  coordinatorIntentIsNew(admission: unknown): boolean;
  coordinatorIssueOutputPlanPollJson(
    durable: unknown,
    storeAuthorityCid: string,
    publicationAttemptCid: string,
    resultDefinitionCid: string,
    orderingEvidenceCid: string,
    coordinatorAuthority: string,
    transferAttempt: string,
    transferRoute: string,
    destinationSiteKey: string,
    destinationSiteGeneration: number,
    transferMaxBytes: bigint,
    transferExpiresUnixMs: bigint,
    sourceGrantCid: string,
    destinationGrantCid: string,
    routeCapabilityCid: string,
    transferOrigin: string): Result<string>;
  coordinatorOutputAdmissionDurableJson(checked: unknown): Result<string>;
  coordinatorOutputRecordStatus(record: unknown): string[];
  coordinatorOutputReportAckJson(record: unknown, body: string): Result<string>;
  coordinatorOutputTransferRequestCid(durable: unknown): string;
  coordinatorOutputTransitionDurableJson(durable: unknown, transition: unknown): Result<string>;
  coordinatorPayloadAdmitDurableJson(body: string): Result<unknown>;
  coordinatorPayloadAdmitRequestJson(body: string, claimedCid: string): Result<unknown>;
  coordinatorPayloadCommitTransition(transition: unknown): Result<unknown>;
  coordinatorPayloadDurableRequestCid(durable: unknown): string;
  coordinatorPayloadDurableRevision(durable: unknown): number;
  coordinatorPayloadDurableState(durable: unknown): string;
  coordinatorPayloadPrepareOpaqueOwned(record: unknown, custodyCid: string): Result<unknown>;
  coordinatorPayloadPrepareOpaqueReclaiming(record: unknown, custodyCid: string): Result<unknown>;
  coordinatorPayloadPrepareOpaqueSealed(
    record: unknown,
    custodyCid: string,
    actualBytes: bigint,
    physicalDigest: string): Result<unknown>;
  coordinatorPayloadPrepareReclaimed(record: unknown): Result<unknown>;
  coordinatorPayloadPrepareRecord(request: unknown): unknown;
  coordinatorPayloadPrepareReserved(record: unknown): Result<unknown>;
  coordinatorPayloadPrepareWriting(record: unknown): Result<unknown>;
  coordinatorPayloadRecordActualBytes(record: unknown): bigint;
  coordinatorPayloadRecordDigest(record: unknown): string;
  coordinatorPayloadRecordDurableJson(record: unknown): Result<string>;
  coordinatorPayloadRecordOpaqueGeneration(record: unknown): string | undefined;
  coordinatorPayloadRecordOpaqueOwnership(record: unknown): string | undefined;
  coordinatorPayloadRequestCid(request: unknown): string;
  coordinatorPayloadRequestFacts(request: unknown): string[];
  coordinatorPayloadRequestFromDurable(durable: unknown): unknown;
  coordinatorPayloadRequestFromOutput(durable: unknown): unknown;
  coordinatorPayloadRequestMaxBytes(request: unknown): bigint;
  coordinatorPayloadRestoreDurable(durable: unknown): Result<unknown>;
  coordinatorPayloadTransitionDurableJson(transition: unknown): Result<string>;
  coordinatorPayloadTransitionExpectedRevision(transition: unknown): number;
  coordinatorPollCancelJson(request: unknown): Result<string>;
  coordinatorPollDispatchJson(request: unknown, inputBindingBody: string, maxBindingBytes: number): Result<string>;
  coordinatorPollDispatchMaterialsJson(
    request: unknown,
    inputBindingBody: string,
    maxBindingBytes: number,
    runMaterials: string): Result<string>;
  coordinatorPollQueryJson(request: unknown): Result<string>;
  coordinatorPollReleaseJson(request: unknown): Result<string>;
  coordinatorPrepareDispatch(
    coordinatorAuthority: string,
    runDefinitionCid: string,
    taskKey: string,
    taskAttempt: number,
    dispatchId: string,
    siteKey: string,
    siteGeneration: number,
    runtimeBundleCid: string,
    connectorRegistration: string,
    connectorRevision: string,
    strategyRevision: string,
    inputBindingCid: string,
    obligationsCid: string,
    budgetCid: string,
    evidenceIssuerCapabilityCid: string,
    grantCid: string): Result<unknown>;
  coordinatorPrepareIntent(journal: unknown, request: unknown): Result<unknown>;
  coordinatorPrepareOutputResultJson(durable: unknown, reply: string, payloadPhysicalDigest: string): Result<string>;
  coordinatorPrepareOutputSuccessJson(record: unknown, body: string): Result<unknown>;
  coordinatorPrepareResponseObservation(record: unknown, response: unknown): Result<unknown>;
  coordinatorPrepareUnknown(record: unknown): Result<unknown>;
  coordinatorRecordStateCodes(record: unknown): string[];
  coordinatorRedeliveryEligible(
    record: unknown,
    request: unknown,
    notSeenBody: string,
    expectedAuthority: string,
    expectedSite: string,
    expectedGeneration: number,
    authorizationCurrent: boolean,
    cancellationRequested: boolean): Result<boolean>;
  coordinatorResponseDurableJson(durable: unknown, transition: unknown, response: unknown): Result<string>;
  coordinatorRestoreDurable(journal: unknown, durable: unknown): Result<unknown>;
  coordinatorRestoreDurableOutput(journal: unknown, durable: unknown): Result<unknown>;
  coordinatorTransitionDurableJson(durable: unknown, transition: unknown): Result<string>;
  coordinatorTransitionExpectedRevision(transition: unknown): number;
  coordinatorTransitionIsReplay(transition: unknown): boolean;
  coordinatorTransferCustodyFacts(body: string, maxChunks: number,
    maxManifestBytes: number, maxReferencedBytes: bigint): Result<string[]>;
};

export const receiver: Receiver = await import(new URL(
  '../../_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js', import.meta.url,
).href);

export function call<Args extends unknown[], Value>(operation: (...args: Args) => Result<Value>) {
  return (...args: Args): Value => checked(operation(...args)) as Value;
}

type Bounds = {maxChunks: number; maxManifestBytes: number; maxReferencedBytes: bigint};
type Current = {coordinatorAuthority: string; siteKey: string; siteGeneration: number;
  authorizationCurrent: boolean; cancellationRequested: boolean};

export const residentHost = Object.freeze({
  admissionDurableJson: call(receiver.coordinatorAdmissionDurableJson),
  admitDispatchJson: call(receiver.coordinatorAdmitDispatchJson),
  admitDurableJson: call(receiver.coordinatorAdmitDurableJson),
  admitPollNotSeen: call(receiver.coordinatorAdmitPollNotSeen),
  admitResponseJson: call(receiver.coordinatorAdmitResponseJson),
  canRetireCancellationDelivery: receiver.coordinatorCanRetireCancellationDelivery,
  canRetireReleaseDelivery: receiver.coordinatorCanRetireReleaseDelivery,
  checkedOutputIntentCid: receiver.coordinatorCheckedOutputIntentCid,
  commitIntent: call(receiver.coordinatorCommitIntent),
  commitOutputTransition: call(receiver.coordinatorCommitOutputTransition),
  exactRetransmissionEligible: receiver.coordinatorExactRetransmissionEligible,
  outputReportRefusalJson: call(receiver.coordinatorOutputReportRefusalJson),
  commitTransition: call(receiver.coordinatorCommitTransition),
  createJournal: call(receiver.coordinatorCreateJournal),
  deliveryEnvelopeJson: call(receiver.coordinatorDeliveryEnvelopeJson),
  dispatchCid: receiver.coordinatorDispatchCid,
  dispatchJson: call(receiver.coordinatorDispatchJson),
  dispatchRoute: receiver.coordinatorDispatchRoute,
  durableDispatchCid: receiver.coordinatorDurableDispatchCid,
  durableOutputPollJson: call(receiver.coordinatorDurableOutputPollJson),
  durableOutputRequestJson: call(receiver.coordinatorDurableOutputRequestJson),
  durableRequest: receiver.coordinatorDurableRequest,
  durableRevision: receiver.coordinatorDurableRevision,
  issueOutputPlanPollJson: call(receiver.coordinatorIssueOutputPlanPollJson),
  outputAdmissionDurableJson: call(receiver.coordinatorOutputAdmissionDurableJson),
  outputRecordStatus: receiver.coordinatorOutputRecordStatus,
  outputReportAckJson: call(receiver.coordinatorOutputReportAckJson),
  outputTransferRequestCid: receiver.coordinatorOutputTransferRequestCid,
  outputTransitionDurableJson: call(receiver.coordinatorOutputTransitionDurableJson),
  payloadRequestCid: receiver.coordinatorPayloadRequestCid,
  payloadRequestFromOutput: receiver.coordinatorPayloadRequestFromOutput,
  pollCancelJson: call(receiver.coordinatorPollCancelJson),
  pollDispatchJson: call(receiver.coordinatorPollDispatchJson),
  pollDispatchMaterialsJson: call(receiver.coordinatorPollDispatchMaterialsJson),
  pollQueryJson: call(receiver.coordinatorPollQueryJson),
  pollReleaseJson: call(receiver.coordinatorPollReleaseJson),
  prepareDispatch: call(receiver.coordinatorPrepareDispatch),
  prepareIntent: call(receiver.coordinatorPrepareIntent),
  prepareOutputResultJson: call(receiver.coordinatorPrepareOutputResultJson),
  prepareOutputSuccessJson: call(receiver.coordinatorPrepareOutputSuccessJson),
  prepareResponseObservation: call(receiver.coordinatorPrepareResponseObservation),
  prepareUnknown: call(receiver.coordinatorPrepareUnknown),
  recordStateCodes: receiver.coordinatorRecordStateCodes,
  responseDurableJson: call(receiver.coordinatorResponseDurableJson),
  restoreDurable: call(receiver.coordinatorRestoreDurable),
  restoreDurableOutput: call(receiver.coordinatorRestoreDurableOutput),
  transitionDurableJson: call(receiver.coordinatorTransitionDurableJson),
  transitionIsReplay: receiver.coordinatorTransitionIsReplay,
  transferCustodyFacts: (wire: string, bounds: Bounds) => {
    const [requestCid, copying, committed, chunks] = call(receiver.coordinatorTransferCustodyFacts)(
      wire, bounds.maxChunks, bounds.maxManifestBytes, bounds.maxReferencedBytes);
    return {requestCid, copying: copying === 'true', committed: committed === 'true', chunks: Number(chunks)};
  },
  admitCheckedOutputPlan: (durable: unknown, poll: string, plan: string, result: string, bounds: Bounds) =>
    call(receiver.coordinatorAdmitCheckedOutputPlan)(durable, poll, plan, result,
      bounds.maxChunks, bounds.maxManifestBytes, bounds.maxReferencedBytes),
  admitDurableOutputJson: (wire: string, durable: unknown, result: string, bounds: Bounds) =>
    call(receiver.coordinatorAdmitDurableOutputJson)(wire, durable, result,
      bounds.maxChunks, bounds.maxManifestBytes, bounds.maxReferencedBytes),
  initialDeliveryEligible: (record: unknown, request: unknown,
    current: Current & {outcomePersistedBeforeEverySend: boolean}) =>
    call(receiver.coordinatorInitialDeliveryEligible)(record, request, current.coordinatorAuthority,
      current.siteKey, current.siteGeneration, current.authorizationCurrent, current.cancellationRequested,
      current.outcomePersistedBeforeEverySend),
  redeliveryEligible: (record: unknown, request: unknown, body: string, current: Current) =>
    call(receiver.coordinatorRedeliveryEligible)(record, request, body, current.coordinatorAuthority,
      current.siteKey, current.siteGeneration, current.authorizationCurrent, current.cancellationRequested),
  acceptedSiteOutput: (durable: unknown) => {
    const fields = checked(receiver.coordinatorAcceptedSiteOutput(durable));
    if (Array.isArray(fields) && fields.length === 0) return undefined;
    if (!Array.isArray(fields) || fields.length !== 14 || !fields.every(value => typeof value === 'string')) {
      throw new Error('InvalidCoordinatorOutputProjection');
    }
    return {evidenceCid: fields[0] as string};
  },
});
