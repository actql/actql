import {runtimeField} from './compiler-binding.generated.mjs';
import {checked} from './runtime-result.mjs';
import {tuplePair} from './runtime-tuple.mjs';

type Quantity = number | bigint;
type DispatchDeclaration = Readonly<{
  coordinatorAuthority: string;
  runDefinitionCid: string;
  taskKey: string;
  taskAttempt: number;
  dispatchId: string;
  siteKey: string;
  siteGeneration: number;
  runtimeBundleCid: string;
  connectorRegistration: string;
  connectorRevision: string;
  strategyRevision: string;
  inputBindingCid: string;
  obligationsCid: string;
  budgetCid: string;
  evidenceIssuerCapabilityCid: string;
  grantCid: string;
}>;
type DispatchAdmission = DispatchDeclaration & Readonly<{dispatchRequestCid: string}>;
type Budget = Readonly<{retainedBytes: bigint; executionBytes: bigint}>;
type OutputIntentDeclaration = Readonly<{
  storeAuthorityCid: string;
  publicationAttemptCid: string;
  resultDefinitionCid: string;
  orderingEvidenceCid: string;
  coordinatorAuthority: string;
  transferAttemptId: string;
  transferRoute: string;
  destinationSite: string;
  destinationSiteGeneration: number;
  transferMaxBytes: Quantity;
  transferExpiresAtMilliseconds: Quantity;
  sourceGrantCid: string;
  destinationGrantCid: string;
  routeCapabilityCid: string;
  transferOrigin: string;
}>;
type OutputIntentProjection = Readonly<{
  store_authority_cid: string;
  publication_attempt_cid: string;
  result_definition_cid: string;
  ordering_evidence_cid: string;
  coordinator_authority: string;
  transfer_attempt: string;
  destination_site_key: string;
  destination_site_generation: number;
  transfer_max_bytes: bigint;
  transfer_expires_unix_ms: bigint;
  source_grant_cid: string;
  destination_grant_cid: string;
  route_capability_cid: string;
  transfer_origin: string;
}>;
type PublicationPayload = Readonly<{
  storeAuthorityCid: string;
  publicationAttemptCid: string;
  materialGenerationCid: string;
  resultDefinitionCid: string;
  logicalRelationCid: string;
  resultSchemaCid: string;
  orderingEvidenceCid: string;
  durableCodecCid: string;
  maxBytes: Quantity;
  rowCount: Quantity;
}>;
type DeliveryContext = Readonly<{
  coordinatorAuthority: string;
  siteKey: string;
  siteGeneration: number;
  authorizationCurrent: boolean;
  cancellationRequested: boolean;
}>;
type RuntimeRegistration = Readonly<{
  site: unknown;
  runtimeBundleCid: string;
  connectorRegistration: string;
  connectorRevision: string;
  strategyRevision: string;
}>;
type ExecutionRegistration = RuntimeRegistration & Readonly<{operationCapabilityCid: string}>;
type EvidenceRegistration = RuntimeRegistration & Readonly<{evidenceKind: string; issuerCapabilityCid: string}>;
type OutputMeasurement = Readonly<{
  rowCount: number;
  admissionNodes: number;
  admissionTextBytes: number;
  admissionWork: number;
  columnRows: readonly number[];
  columnBytes: readonly number[];
  columnNodes: readonly number[];
  columnMaxValueBytes: readonly number[];
  columnNullRows: readonly number[];
  columnAdmittedDepths: readonly number[];
}>;
type ManagedOutput = Readonly<{
  materialGeneration: string;
  managedProfileCid: string;
  resultSchemaCid: string;
  logicalViewCid: string;
  representationCodecCid: string;
  physicalManifestCid: string;
  rowCount: number;
  retainedBytes: bigint;
}>;

// The compiled Common bindings own opaque values and Result admission.
type GatewayReply =
  | {action: 'unmatched'}
  | {action: 'not_seen'; index: number}
  | {action: 'observe'; index: number; operation: unknown; response: unknown; statusReply: boolean};
type GatewayCandidate = Readonly<{operation: string; dispatch: unknown; acceptanceObserved: boolean}>;
type GatewayPollCandidate = Readonly<{
  operation: string; dispatch?: unknown; acceptanceObserved?: boolean;
  binding: unknown; receiveOriginalObservation?: unknown; receiveOriginalOutput?: unknown;
  observationOnly?: boolean; offered: boolean;
}>;

type CommonSiteBindings = {
  strategyRemoteGatewayRetainedReceipts(): (binding: string, reportCid: string) => (() => void) | undefined;
  strategyRemoteGatewayPoll(count: number, operation: (i: number) => string, request: (i: number) => unknown,
    accepted: (i: number) => boolean, ownedDispatch: (i: number) => boolean, ownedOutput: (i: number) => boolean,
    peerMatches: (i: number) => boolean, observationOnly: (i: number) => boolean, offered: (i: number) => boolean,
    offer: (index: number, spend: boolean) => void): void;
  strategyRemoteGatewayReply(body: string, count: number, operation: (i: number) => string,
    request: (i: number) => unknown, accepted: (i: number) => boolean,
    observe: (index: number, operation: unknown, response: unknown, statusReply: boolean) => void,
    notSeen: (index: number) => void): void;
  strategyRemoteGatewayDelivery(operation: unknown, response: unknown, durable: boolean,
    current: (method: string) => boolean): 'await_execution' | 'retain' | 'complete';
  strategyRemoteGatewayReplayAck(version: string, hasAck: boolean): 'output' | 'reject' | 'confirm';
  strategyRemoteDispatchPrepare(
    coordinatorAuthority: string, runDefinitionCid: string, taskKey: string, taskAttempt: number,
    dispatchId: string, siteKey: string, siteGeneration: number, runtimeBundleCid: string,
    connectorRegistration: string, connectorRevision: string, strategyRevision: string,
    inputBindingCid: string, obligationsCid: string, budgetCid: string,
    evidenceIssuerCapabilityCid: string, grantCid: string,
  ): unknown;
  strategyRemoteDispatchAdmit(
    coordinatorAuthority: string, runDefinitionCid: string, taskKey: string, taskAttempt: number,
    dispatchId: string, claimedRequestCid: string, siteKey: string, siteGeneration: number,
    runtimeBundleCid: string, connectorRegistration: string, connectorRevision: string,
    strategyRevision: string, inputBindingCid: string, obligationsCid: string, budgetCid: string,
    evidenceIssuerCapabilityCid: string, grantCid: string,
  ): unknown;
  strategyRemoteDispatchIdentity(request: unknown): string;
  strategyRemoteBudgetPrepare(retainedBytes: bigint, executionBytes: bigint): unknown;
  strategyRemoteBudgetIdentity(budget: unknown): string;
  strategyRemoteBudgetCapacity(budget: unknown): readonly [bigint, bigint];
  strategyRemoteDispatchBudgetIdentity(request: unknown): string;
  strategyRemoteRecordMatchesDispatch(record: unknown, request: unknown): boolean;
  strategyRemoteDispatchJson(request: unknown): unknown;
  strategyRemoteInputBindingPrepare(body: string, maxBytes: number): unknown;
  strategyRemoteInputBindingIdentity(binding: unknown): string;
  strategyRemoteInputBindingMatchesDispatch(binding: unknown, request: unknown): boolean;
  strategyRemotePollDispatchJson(request: unknown, binding: unknown): unknown;
  strategyRemoteOutputIntentPrepare(
    request: unknown, storeAuthorityCid: string, publicationAttemptCid: string,
    resultDefinitionCid: string, orderingEvidenceCid: string, coordinatorAuthority: string,
    transferAttempt: string, transferRoute: number, destinationSiteKey: string,
    destinationSiteGeneration: number, transferMaxBytes: bigint, transferExpiresUnixMs: bigint,
    sourceGrantCid: string, destinationGrantCid: string, routeCapabilityCid: string,
    transferOrigin: string,
  ): unknown;
  strategyRemotePollOutputRequest(output: unknown): unknown;
  strategyRemotePollOutputIntent(output: unknown): unknown;
  strategyRemoteOutputIntentProjection(intent: unknown): readonly [OutputIntentProjection, string];
  strategyRemotePublicationPayloadPrepare(
    storeAuthorityCid: string, publicationAttemptCid: string, materialGenerationCid: string,
    resultDefinitionCid: string, logicalRelationCid: string, resultSchemaCid: string,
    orderingEvidenceCid: string, durableCodecCid: string, maxBytes: bigint, rowCount: bigint,
  ): unknown;
  strategyRemotePollOutputJson(request: unknown, intent: unknown): unknown;
  strategyRemotePollOutputPlanJson(request: unknown, intent: unknown): unknown;
  strategyRemotePollOutputAdmit(body: string): unknown;
  strategyRemotePollOutputPlanAdmit(body: string): unknown;
  strategyRemoteOutputPlanAdmit(
    body: string, output: unknown, subject: unknown, maxChunks: number, maxManifestBytes: number,
    maxReferencedBytes: bigint,
  ): unknown;
  strategyRemoteOutputPlanPrepare(
    output: unknown, subject: unknown, payloadRequest: unknown, transferRequest: unknown,
  ): unknown;
  strategyRemoteOutputPlanJson(plan: unknown): unknown;
  strategyRemoteOutputPlanPayloadRequest(plan: unknown): unknown;
  strategyRemoteOutputPlanTransferRequest(plan: unknown): unknown;
  strategyRemoteOutputResultAdmit(
    body: string, output: unknown, payloadRequest: unknown, transferRequest: unknown,
  ): unknown;
  strategyRemoteOutputResultJson(result: unknown): unknown;
  strategyRemoteCoordinatorOutputReportAckJson(record: unknown, body: string): unknown;
  strategyRemoteOutputReportReplyAdmit(body: string, result: unknown): unknown;
  strategyRemoteOutputResultProjection(result: unknown, transferRequest: unknown): unknown;
  strategyRemoteOutputExpectedIdentity(payloadRequest: unknown, transferRequest: unknown): unknown;
  strategyRemotePollDispatchAdmit(body: string): unknown;
  strategyRemotePollDispatchRequest(dispatch: unknown): unknown;
  strategyRemotePollDispatchBindingBody(dispatch: unknown): string;
  strategyRemotePollQueryJson(request: unknown): unknown;
  strategyRemotePollCancelJson(request: unknown): unknown;
  strategyRemotePollReleaseJson(request: unknown): unknown;
  strategyRemotePollNotSeenJson(request: unknown): unknown;
  strategyRemotePollNotSeenAdmit(body: string, request: unknown): unknown;
  strategyRemoteDispatchReplyJson(record: unknown): unknown;
  strategyRemoteDispatchStatusJson(
    record: unknown, evidence: unknown, subject: unknown, measurement: unknown,
  ): unknown;
  strategyRemoteDispatchAdmitJson(body: string, claimedRequestCid: string): unknown;
  strategyRemoteResponseLimitIssue(received: bigint, limit: bigint): string;
  strategyRemoteHttpReply(status: number, body: () => Uint8Array): Readonly<{
    body: string; code: string; status: number;
  }>;
  strategyRemoteDispatchResponseAdmitJson(body: string, request: unknown, statusReply: boolean): unknown;
  strategyRemoteDispatchResponseProjection(response: unknown): readonly number[];
  strategyRemoteDispatchResponseCanRetireCancellationDelivery(response: unknown): boolean;
  strategyRemoteCoordinatorCanRetireCancellationDelivery(record: unknown): boolean;
  strategyRemoteDispatchResponseEvidence(response: unknown): unknown;
  strategyRemoteDispatchResponseSubject(response: unknown): unknown;
  strategyRemoteDispatchResponseMeasurement(response: unknown): unknown;
  strategyRemoteDispatchJournalKey(request: unknown): readonly string[];
  strategyRemoteDispatchExecutionScope(request: unknown): unknown;
  strategyRemoteManagedRuntimeRegistrationScope(capability: unknown, issuer: unknown): unknown;
  strategyRemoteCoordinatorIntentIsNew(admission: unknown): boolean;
  strategyRemoteCoordinatorDeliveryEnvelopeJson(request: unknown, body: string): unknown;
  strategyRemoteCoordinatorRedeliveryEligible(
    record: unknown, request: unknown, notSeenBody: string, expectedAuthority: string,
    expectedSite: string, expectedGeneration: number, authorizationCurrent: boolean,
    cancellationRequested: boolean,
  ): unknown;
  strategyRemoteCoordinatorTransitionIsReplay(transition: unknown): boolean;
  strategyRemoteCoordinatorOutputRecordStatus(record: unknown): unknown;
  strategyRemoteJournalCreate(site: unknown): unknown;
  strategyRemoteAdmissionPrepare(journal: unknown, request: unknown): unknown;
  strategyRemoteAdmissionIsNew(admission: unknown): boolean;
  strategyRemoteAdmissionJson(admission: unknown): unknown;
  strategyRemoteAdmissionCommit(admission: unknown, durable: boolean): unknown;
  strategyRemoteRegisterExecutionCapability(
    site: unknown, runtimeBundleCid: string, connectorRegistration: string, connectorRevision: string,
    strategyRevision: string, operationCapabilityCid: string,
  ): unknown;
  strategyRemotePrepareProvisioning(record: unknown, capability: unknown): unknown;
  strategyRemotePrepareManagedProvisioning(record: unknown, capability: unknown, issuer: unknown): unknown;
  strategyRemotePrepareExecution(record: unknown): unknown;
  strategyRemotePrepareSettled(record: unknown): unknown;
  strategyRemotePrepareCancelled(record: unknown): unknown;
  strategyRemotePrepareReconciledFailure(record: unknown): unknown;
  strategyRemotePrepareRetained(
    record: unknown, materialGeneration: string, holdingEvidenceCid: string,
  ): unknown;
  strategyRemoteRegisterEvidenceIssuer(
    site: unknown, runtimeBundleCid: string, connectorRegistration: string, connectorRevision: string,
    strategyRevision: string, evidenceKind: string, issuerCapabilityCid: string,
  ): unknown;
  strategyRemoteIssueExecutionEvidence(
    issuer: unknown, record: unknown, evidenceSubjectCid: string,
  ): unknown;
  strategyRemoteManagedOutputMeasurementPrepare(
    rowCount: number, admissionNodes: number, admissionTextBytes: number, admissionWork: number,
    columnRows: readonly number[], columnBytes: readonly number[], columnNodes: readonly number[],
    columnMaxValueBytes: readonly number[], columnNullRows: readonly number[],
    columnAdmittedDepths: readonly number[],
  ): unknown;
  strategyRemoteManagedOutputMeasurementIdentity(measurement: unknown): string;
  strategyRemoteManagedOutputMeasurementJson(measurement: unknown): unknown;
  strategyRemoteManagedOutputMeasurementAdmitJson(body: string, claimedMeasurementCid: string): unknown;
  strategyRemoteOutputHoldingEvidenceIdentity(
    request: unknown, materialGeneration: string, retainedBytes: bigint,
  ): unknown;
  strategyRemoteManagedOutputSubjectPrepare(
    dispatchRequestCid: string, materialGeneration: string, holdingEvidenceCid: string,
    managedProfileCid: string, resultSchemaCid: string, logicalViewCid: string,
    representationCodecCid: string, physicalManifestCid: string, measurementEvidenceCid: string,
    rowCount: number, retainedBytes: bigint,
  ): unknown;
  strategyRemoteManagedOutputEvidenceKind(): string;
  strategyRemoteManagedOutputSubjectAdmitJson(
    body: string, claimedSubjectCid: string, request: unknown,
  ): unknown;
  strategyRemoteManagedOutputSubjectIdentity(subject: unknown): string;
  strategyRemoteManagedOutputSubjectJson(subject: unknown): unknown;
  strategyRemoteManagedOutputSubjectProjection(subject: unknown): unknown;
  strategyRemoteManagedOutputSubjectMatchesMeasurement(subject: unknown, measurement: unknown): boolean;
  strategyRemoteIssueManagedOutputEvidence(issuer: unknown, record: unknown, subject: unknown): unknown;
  strategyRemoteManagedOutputSubjectMatchesEvidence(
    subject: unknown, evidence: unknown, request: unknown,
  ): boolean;
  strategyRemoteExecutionEvidenceAdmitJson(
    body: string, claimedEvidenceCid: string, request: unknown,
  ): unknown;
  strategyRemoteExecutionEvidenceIdentity(evidence: unknown): string;
  strategyRemoteExecutionEvidenceJson(evidence: unknown): unknown;
  strategyRemotePrepareEvidence(record: unknown, evidence: unknown): unknown;
  strategyRemoteRuntimeAdmission(
    runtimeClosed: boolean, recordMatches: boolean, registrationAvailable: boolean,
    budgetAvailable: boolean, activeDispatch: boolean, siteAvailable: boolean,
    capacitySupported: boolean, recordStartable: boolean,
  ): number;
  strategyRemoteRuntimeStartable(record: unknown): boolean;
  strategyRemoteRuntimeCustodyCreate(): unknown;
  strategyRemoteRuntimeRestoreFailedPartialCustody(
    record: unknown, expectedRevision: number, sourceRequestCid: string, sourceWire: string,
    materialGeneration: string, sourceMeasurementCid: string, measurement: unknown, sourceOwner: string,
    sourceGeneration: string, processRequestCid: string, processMaterialGeneration: string,
    processOwner: string, processGeneration: string,
  ): unknown;
  strategyRemoteRuntimeRestoreCompletedCleanupCustody(
    record: unknown, evidence: unknown, subject: unknown, measurement: unknown,
  ): unknown;
  strategyRemoteRuntimeCustodyAcquireOperation(custody: unknown): boolean;
  strategyRemoteRuntimeCustodySettleOperation(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyOperationSettled(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyAcquireOutput(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyReleaseOutput(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyOutputReleased(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyOutputAcquired(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyAcquireHolding(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyReleaseHolding(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyHoldingReleased(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyAcquireBundle(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyReleaseBundle(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyBundleReleased(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyRecordFailure(
    custody: unknown, cancelled: boolean, stopRequired: boolean, stopConfirmed: boolean,
  ): boolean;
  strategyRemoteRuntimeCustodyConfirmStop(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyStopPending(custody: unknown): boolean;
  strategyRemoteRuntimeCustodyResourcesReclaimed(custody: unknown): boolean;
  strategyRemoteRuntimeSuccessAction(record: unknown, custody: unknown): unknown;
  strategyRemoteRuntimeOwnedFailurePlan(record: unknown, custody: unknown): unknown;
  strategyRemoteRuntimeOwnedCleanupPlan(record: unknown, custody: unknown): unknown;
  strategyRemoteRuntimeReclaimUnknownPlan(record: unknown): unknown;
  strategyRemoteRuntimeStepAction(step: unknown): number;
  strategyRemoteRuntimeStepTransition(step: unknown): unknown;
  strategyRemotePrepareUnknown(record: unknown): unknown;
  strategyRemotePrepareRelease(record: unknown): unknown;
  strategyRemotePrepareReleased(record: unknown): unknown;
  strategyRemotePrepareLossRecovery(record: unknown): unknown;
  strategyRemotePrepareForceLoss(journal: unknown, record: unknown, authorized: boolean): unknown;
  strategyRemoteForceLossProjection(transition: unknown): unknown;
  strategyRemoteForceLossKey(transition: unknown): unknown;
  strategyRemoteForceLossCommit(transition: unknown, durable: boolean): unknown;
  strategyRemotePrepareRestart(journal: unknown, replacement: unknown): unknown;
  strategyRemoteRestartCount(restart: unknown): number;
  strategyRemoteRestartAt(restart: unknown, index: number): unknown;
  strategyRemoteRestartMetadata(restart: unknown): unknown;
  strategyRemoteRestartCommit(restart: unknown, durable: boolean): unknown;
  strategyRemoteTransitionProjection(transition: unknown): unknown;
  strategyRemoteTransitionKey(transition: unknown): unknown;
  strategyRemoteTransitionCommit(transition: unknown, durable: boolean): unknown;
  strategyRemoteRecordStatus(record: unknown): unknown;
  strategyRemoteRecordRevision(record: unknown): number;
  strategyRemoteRecordRestore(
    record: unknown, revision: number, execution: number, evidence: number, cleanup: number,
    materialAvailable: boolean, quarantinedCapacity: boolean, materialGeneration: string,
    holdingEvidenceCid: string, executionEvidenceCid: string,
  ): unknown;
  strategyRemoteDurableRecordAdmitJson(body: string): unknown;
  strategyRemoteDurableRecordRestore(journal: unknown, durable: unknown): unknown;
  strategyRemoteRecordDurableJson(record: unknown): unknown;
  strategyRemoteAdmissionDurableJson(admission: unknown): unknown;
  strategyRemoteTransitionDurableJson(transition: unknown): unknown;
  strategyRemoteTransitionExpectedRevision(transition: unknown): number;
  strategyRemoteDurableRecordJson(record: unknown): string;
  strategyRemoteDurableRecordRevision(record: unknown): number;
  strategyRemoteDurableRecordKey(record: unknown): unknown;
  strategyRemoteDurableRecordIdentity(record: unknown): string;
  strategyRemoteHistoricalRestore(journal: unknown, request: unknown): unknown;
};

type Tail<Values extends readonly unknown[]> = Values extends readonly [unknown, ...infer Rest] ? Rest : never;
type SubjectControl = Readonly<{
  identity: CommonSiteBindings['strategyRemoteDispatchIdentity'];
  managedOutputMeasurementIdentity: CommonSiteBindings['strategyRemoteManagedOutputMeasurementIdentity'];
}>;

const remoteSiteControls = new WeakMap<object, ReturnType<typeof createRemoteSiteControl>>();

export function remoteSiteControl(moon: CommonSiteBindings) {
  let control = remoteSiteControls.get(moon);
  if (control !== undefined) return control;
  control = createRemoteSiteControl(moon);
  remoteSiteControls.set(moon, control);
  return control;
}

function createRemoteSiteControl(moon: CommonSiteBindings) {
  let control: SubjectControl | undefined;
  const fields = (request: DispatchDeclaration): Parameters<CommonSiteBindings['strategyRemoteDispatchPrepare']> => [
    request.coordinatorAuthority,
    request.runDefinitionCid,
    request.taskKey,
    request.taskAttempt,
    request.dispatchId,
    request.siteKey,
    request.siteGeneration,
    request.runtimeBundleCid,
    request.connectorRegistration,
    request.connectorRevision,
    request.strategyRevision,
    request.inputBindingCid,
    request.obligationsCid,
    request.budgetCid,
    request.evidenceIssuerCapabilityCid,
    request.grantCid,
  ];
  const int64 = (value: Quantity, label: string) => {
    if (typeof value === 'bigint' && value >= 0n) return value;
    if (Number.isSafeInteger(value) && value >= 0) return BigInt(value);
    throw new TypeError(`Invalid remote output ${label}`);
  };
  const site = Object.freeze({
    prepare(request: DispatchDeclaration) {
      if (request === null || typeof request !== 'object') {
        throw new TypeError('Invalid remote dispatch request');
      }
      return checked(moon.strategyRemoteDispatchPrepare(...fields(request)));
    },
    admit(request: DispatchAdmission) {
      if (request === null || typeof request !== 'object') {
        throw new TypeError('Invalid remote dispatch request');
      }
      const values: Array<Parameters<CommonSiteBindings['strategyRemoteDispatchPrepare']>[number]> = fields(request);
      values.splice(5, 0, request.dispatchRequestCid);
      return checked(moon.strategyRemoteDispatchAdmit(...values as Parameters<CommonSiteBindings['strategyRemoteDispatchAdmit']>));
    },
    identity: moon.strategyRemoteDispatchIdentity,
    prepareBudget: (configuration: Budget) => checked(
      moon.strategyRemoteBudgetPrepare(
        configuration.retainedBytes,
        configuration.executionBytes,
      ),
    ),
    budgetIdentity: moon.strategyRemoteBudgetIdentity,
    budgetCapacity: (value: unknown) => tuplePair(
      moon.strategyRemoteBudgetCapacity(value),
    ) as ReturnType<CommonSiteBindings['strategyRemoteBudgetCapacity']> | undefined,
    dispatchBudgetIdentity: moon.strategyRemoteDispatchBudgetIdentity,
    recordMatchesDispatch: moon.strategyRemoteRecordMatchesDispatch,
    requestJson: (value: unknown) => checked(moon.strategyRemoteDispatchJson(value)) as string,
    prepareInputBinding: (body: string, maxBytes: number = 1_048_576) => checked(
      moon.strategyRemoteInputBindingPrepare(body, maxBytes),
    ),
    inputBindingIdentity: moon.strategyRemoteInputBindingIdentity,
    inputBindingMatchesDispatch:
      moon.strategyRemoteInputBindingMatchesDispatch,
    pollJson: (value: unknown, binding: unknown) => checked(
      moon.strategyRemotePollDispatchJson(value, binding),
    ) as string,
    prepareOutputIntent(request: unknown, configuration: OutputIntentDeclaration) {
      if (configuration === null || typeof configuration !== 'object' ||
          !Number.isSafeInteger(configuration.destinationSiteGeneration) ||
          configuration.destinationSiteGeneration < 0) {
        throw new TypeError('Invalid remote output intent');
      }
      const route = configuration.transferRoute === 'direct' ? 0
        : configuration.transferRoute === 'store' ? 1 : -1;
      return checked(moon.strategyRemoteOutputIntentPrepare(
        request,
        configuration.storeAuthorityCid,
        configuration.publicationAttemptCid,
        configuration.resultDefinitionCid,
        configuration.orderingEvidenceCid,
        configuration.coordinatorAuthority,
        configuration.transferAttemptId,
        route,
        configuration.destinationSite,
        configuration.destinationSiteGeneration,
        int64(configuration.transferMaxBytes, 'capacity'),
        int64(configuration.transferExpiresAtMilliseconds, 'expiry'),
        configuration.sourceGrantCid,
        configuration.destinationGrantCid,
        configuration.routeCapabilityCid,
        configuration.transferOrigin,
      ));
    },
    pollOutputRequest: moon.strategyRemotePollOutputRequest,
    pollOutputIntent: moon.strategyRemotePollOutputIntent,
    outputIntentProjection(intent: unknown) {
      const projected = moon.strategyRemoteOutputIntentProjection(intent);
      const value = runtimeField(projected, 0) as OutputIntentProjection;
      return Object.freeze({storeAuthorityCid: value.store_authority_cid,
        publicationAttemptCid: value.publication_attempt_cid,
        resultDefinitionCid: value.result_definition_cid,
        orderingEvidenceCid: value.ordering_evidence_cid,
        coordinatorAuthority: value.coordinator_authority,
        transferAttemptId: value.transfer_attempt,
        transferRoute: runtimeField(projected, 1) as string,
        destinationSite: value.destination_site_key,
        destinationSiteGeneration: value.destination_site_generation,
        transferMaxBytes: value.transfer_max_bytes,
        transferExpiresAtMilliseconds: value.transfer_expires_unix_ms,
        sourceGrantCid: value.source_grant_cid,
        destinationGrantCid: value.destination_grant_cid,
        routeCapabilityCid: value.route_capability_cid,
        transferOrigin: value.transfer_origin});
    },
    preparePublicationPayload(configuration: PublicationPayload) {
      if (configuration === null || typeof configuration !== 'object') {
        throw new TypeError('Invalid remote publication payload');
      }
      return checked(moon.strategyRemotePublicationPayloadPrepare(
        configuration.storeAuthorityCid,
        configuration.publicationAttemptCid,
        configuration.materialGenerationCid,
        configuration.resultDefinitionCid,
        configuration.logicalRelationCid,
        configuration.resultSchemaCid,
        configuration.orderingEvidenceCid,
        configuration.durableCodecCid,
        int64(configuration.maxBytes, 'publication capacity'),
        int64(configuration.rowCount, 'row count'),
      ));
    },
    pollOutputJson: (request: unknown, intent: unknown) => checked(
      moon.strategyRemotePollOutputJson(request, intent),
    ) as string,
    pollOutputPlanJson: (request: unknown, intent: unknown) => checked(
      moon.strategyRemotePollOutputPlanJson(request, intent),
    ) as string,
    admitPollOutput: (body: string) => checked(
      moon.strategyRemotePollOutputAdmit(body),
    ),
    admitPollOutputPlan: (body: string) => checked(
      moon.strategyRemotePollOutputPlanAdmit(body),
    ),
    admitOutputPlan: (
      body: string,
      output: unknown,
      subject: unknown,
      maxChunks: number,
      maxManifestBytes: number,
      maxReferencedBytes: Quantity,
    ) => checked(moon.strategyRemoteOutputPlanAdmit(
      body,
      output,
      subject,
      maxChunks,
      maxManifestBytes,
      int64(maxReferencedBytes, 'remote output plan capacity'),
    )),
    prepareOutputPlan: (
      output: unknown,
      subject: unknown,
      payloadRequest: unknown,
      transferRequest: unknown,
    ) => checked(moon.strategyRemoteOutputPlanPrepare(
      output,
      subject,
      payloadRequest,
      transferRequest,
    )),
    outputPlanJson: (plan: unknown) => checked(
      moon.strategyRemoteOutputPlanJson(plan),
    ) as string,
    outputPlanPayloadRequest: moon.strategyRemoteOutputPlanPayloadRequest,
    outputPlanTransferRequest: moon.strategyRemoteOutputPlanTransferRequest,
    admitOutputResult: (body: string, output: unknown, payloadRequest: unknown, transferRequest: unknown) => checked(moon.strategyRemoteOutputResultAdmit(
      body,
      output,
      payloadRequest,
      transferRequest,
    )),
    outputResultJson: (result: unknown) => checked(
      moon.strategyRemoteOutputResultJson(result),
    ) as string,
    coordinatorOutputReportAckJson: (record: unknown, body: string) => checked(
      moon.strategyRemoteCoordinatorOutputReportAckJson(record, body)) as string,
    admitOutputReportReply: (body: string, result: unknown) => checked(
      moon.strategyRemoteOutputReportReplyAdmit(body, result)) as boolean,
    outputResultProjection: (result: unknown, transferRequest: unknown) => checked(
      moon.strategyRemoteOutputResultProjection(result, transferRequest),
    ),
    outputExpectedIdentity: (payloadRequest: unknown, transferRequest: unknown) => moon.strategyRemoteOutputExpectedIdentity(
        payloadRequest,
        transferRequest,
      ),
    admitPollDispatch: (body: string) => checked(
      moon.strategyRemotePollDispatchAdmit(body),
    ),
    pollDispatchRequest: moon.strategyRemotePollDispatchRequest,
    pollDispatchBindingBody: moon.strategyRemotePollDispatchBindingBody,
    pollQueryJson: (value: unknown) => checked(moon.strategyRemotePollQueryJson(value)) as string,
    pollCancelJson: (value: unknown) => checked(moon.strategyRemotePollCancelJson(value)) as string,
    pollReleaseJson: (value: unknown) => checked(
      moon.strategyRemotePollReleaseJson(value),
    ) as string,
    pollNotSeenJson: (value: unknown) => checked(
      moon.strategyRemotePollNotSeenJson(value),
    ) as string,
    admitPollNotSeen: (body: string, request: unknown) => checked(
      moon.strategyRemotePollNotSeenAdmit(body, request),
    ) as boolean,
    replyJson: (value: unknown) => checked(moon.strategyRemoteDispatchReplyJson(value)) as string,
    statusJson: (record: unknown, evidence: unknown, subject: unknown, measurement: unknown) => checked(
      moon.strategyRemoteDispatchStatusJson(
        record,
        evidence,
        subject,
        measurement,
      ),
    ) as string,
    admitJson: (body: string, claimedRequestCid: string) => checked(
      moon.strategyRemoteDispatchAdmitJson(body, claimedRequestCid),
    ),
    responseLimitIssue: moon.strategyRemoteResponseLimitIssue,
    decodeHttpReply: moon.strategyRemoteHttpReply,
    admitResponseJson: (body: string, request: unknown, statusReply: boolean) => checked(
      moon.strategyRemoteDispatchResponseAdmitJson(
        body,
        request,
        statusReply,
      ),
    ),
    responseProjection: moon.strategyRemoteDispatchResponseProjection,
    gatewayPoll(candidates: readonly GatewayPollCandidate[], peer: unknown): {index: number; spend: boolean} | undefined {
      let next: {index: number; spend: boolean} | undefined;
      moon.strategyRemoteGatewayPoll(candidates.length, i => candidates[i].operation,
        i => candidates[i].dispatch, i => candidates[i].acceptanceObserved === true,
        i => candidates[i].receiveOriginalObservation !== undefined,
        i => candidates[i].receiveOriginalOutput !== undefined,
        i => candidates[i].binding === peer, i => candidates[i].observationOnly === true,
        i => candidates[i].offered, (index, spend) => { next = {index, spend}; });
      return next;
    },
    gatewayReply(body: string, candidates: readonly GatewayCandidate[]): GatewayReply {
      let next: GatewayReply = {action: 'unmatched'};
      moon.strategyRemoteGatewayReply(body, candidates.length,
        i => candidates[i].operation, i => candidates[i].dispatch, i => candidates[i].acceptanceObserved,
        (index, operation, response, statusReply) => {
          next = {action: 'observe', index, operation, response, statusReply};
        },
        index => { next = {action: 'not_seen', index}; });
      return next;
    },
    gatewayRetainedReceipts: moon.strategyRemoteGatewayRetainedReceipts,
    gatewayDelivery: moon.strategyRemoteGatewayDelivery,
    gatewayReplayAck(body: string, ack: unknown) {
      let version: unknown;
      try { version = JSON.parse(body)?.version; } catch {}
      return moon.strategyRemoteGatewayReplayAck(typeof version === 'string' ? version : '', typeof ack === 'string');
    },
    responseCanRetireCancellationDelivery:
      moon.strategyRemoteDispatchResponseCanRetireCancellationDelivery,
    coordinatorCanRetireCancellationDelivery:
      moon.strategyRemoteCoordinatorCanRetireCancellationDelivery,
    responseEvidence: moon.strategyRemoteDispatchResponseEvidence,
    responseSubject: moon.strategyRemoteDispatchResponseSubject,
    responseMeasurement: moon.strategyRemoteDispatchResponseMeasurement,
    journalKey: moon.strategyRemoteDispatchJournalKey,
    executionScope: moon.strategyRemoteDispatchExecutionScope,
    managedRuntimeRegistrationScope: (capability: unknown, issuer: unknown) => checked(
      moon.strategyRemoteManagedRuntimeRegistrationScope(capability, issuer),
    ),
    coordinatorIntentIsNew: moon.strategyRemoteCoordinatorIntentIsNew,
    coordinatorDeliveryEnvelopeJson: (request: unknown, body: string) => checked(
      moon.strategyRemoteCoordinatorDeliveryEnvelopeJson(request, body),
    ) as string,
    coordinatorRedeliveryEligible: (
      record: unknown,
      request: unknown,
      notSeenBody: string,
      context: DeliveryContext,
    ) => checked(
      moon.strategyRemoteCoordinatorRedeliveryEligible(record, request,
        notSeenBody, context.coordinatorAuthority, context.siteKey,
        context.siteGeneration, context.authorizationCurrent,
        context.cancellationRequested),
    ) as boolean,
    coordinatorTransitionIsReplay: moon.strategyRemoteCoordinatorTransitionIsReplay,
    coordinatorOutputRecordStatus:
      moon.strategyRemoteCoordinatorOutputRecordStatus,
    createJournal: (value: unknown) => checked(moon.strategyRemoteJournalCreate(value)),
    prepareAdmission: (journal: unknown, request: unknown) => checked(
      moon.strategyRemoteAdmissionPrepare(journal, request),
    ),
    admissionIsNew: moon.strategyRemoteAdmissionIsNew,
    admissionJson: (value: unknown) => checked(
      moon.strategyRemoteAdmissionJson(value),
    ) as string,
    commitAdmission: (value: unknown, durable: boolean) => checked(
      moon.strategyRemoteAdmissionCommit(value, durable),
    ),
    registerExecutionCapability: (configuration: ExecutionRegistration) => checked(
      moon.strategyRemoteRegisterExecutionCapability(
        configuration.site,
        configuration.runtimeBundleCid,
        configuration.connectorRegistration,
        configuration.connectorRevision,
        configuration.strategyRevision,
        configuration.operationCapabilityCid,
      ),
    ),
    prepareProvisioning: (value: unknown, capability: unknown) => checked(
      moon.strategyRemotePrepareProvisioning(value, capability),
    ),
    prepareManagedProvisioning: (value: unknown, capability: unknown, issuer: unknown) => checked(
      moon.strategyRemotePrepareManagedProvisioning(value, capability, issuer),
    ),
    prepareExecution: (value: unknown) => checked(
      moon.strategyRemotePrepareExecution(value),
    ),
    prepareSettled: (value: unknown) => checked(
      moon.strategyRemotePrepareSettled(value),
    ),
    prepareCancelled: (value: unknown) => checked(
      moon.strategyRemotePrepareCancelled(value),
    ),
    prepareReconciledFailure: (value: unknown) => checked(
      moon.strategyRemotePrepareReconciledFailure(value),
    ),
    prepareRetained: (value: unknown, material: string, holding: string) => checked(
      moon.strategyRemotePrepareRetained(value, material, holding),
    ),
    registerEvidenceIssuer: (configuration: EvidenceRegistration) => checked(
      moon.strategyRemoteRegisterEvidenceIssuer(
        configuration.site,
        configuration.runtimeBundleCid,
        configuration.connectorRegistration,
        configuration.connectorRevision,
        configuration.strategyRevision,
        configuration.evidenceKind,
        configuration.issuerCapabilityCid,
      ),
    ),
    issueExecutionEvidence: (issuer: unknown, record: unknown, evidenceSubjectCid: string) => checked(
      moon.strategyRemoteIssueExecutionEvidence(
        issuer,
        record,
        evidenceSubjectCid,
      ),
    ),
    prepareManagedOutputMeasurement: (measurement: OutputMeasurement) => checked(
      moon.strategyRemoteManagedOutputMeasurementPrepare(
        measurement.rowCount,
        measurement.admissionNodes,
        measurement.admissionTextBytes,
        measurement.admissionWork,
        measurement.columnRows,
        measurement.columnBytes,
        measurement.columnNodes,
        measurement.columnMaxValueBytes,
        measurement.columnNullRows,
        measurement.columnAdmittedDepths,
      ),
    ),
    managedOutputMeasurementIdentity:
      moon.strategyRemoteManagedOutputMeasurementIdentity,
    managedOutputMeasurementJson: (value: unknown) => checked(
      moon.strategyRemoteManagedOutputMeasurementJson(value),
    ) as string,
    admitManagedOutputMeasurementJson: (body: string, claimedMeasurementCid: string) => checked(
      moon.strategyRemoteManagedOutputMeasurementAdmitJson(
        body,
        claimedMeasurementCid,
      ),
    ),
    outputHoldingEvidenceIdentity: (dispatch: unknown, materialGeneration: string, retainedBytes: bigint) => checked(
      moon.strategyRemoteOutputHoldingEvidenceIdentity(
        dispatch,
        materialGeneration,
        retainedBytes,
      ),
    ) as string,
    prepareManagedOutputSubject: (
      dispatch: unknown,
      output: ManagedOutput,
      measurement: unknown,
      holdingEvidenceCid: string,
    ) => checked(
      moon.strategyRemoteManagedOutputSubjectPrepare(
        control!.identity(dispatch),
        output.materialGeneration,
        holdingEvidenceCid,
        output.managedProfileCid,
        output.resultSchemaCid,
        output.logicalViewCid,
        output.representationCodecCid,
        output.physicalManifestCid,
        control!.managedOutputMeasurementIdentity(measurement),
        output.rowCount,
        output.retainedBytes,
      ),
    ),
    managedOutputEvidenceKind:
      moon.strategyRemoteManagedOutputEvidenceKind(),
    admitManagedOutputSubjectJson: (body: string, claimedSubjectCid: string, dispatch: unknown) => checked(
      moon.strategyRemoteManagedOutputSubjectAdmitJson(
        body,
        claimedSubjectCid,
        dispatch,
      ),
    ),
    managedOutputSubjectIdentity:
      moon.strategyRemoteManagedOutputSubjectIdentity,
    managedOutputSubjectJson: (value: unknown) => checked(
      moon.strategyRemoteManagedOutputSubjectJson(value),
    ) as string,
    managedOutputSubjectProjection:
      moon.strategyRemoteManagedOutputSubjectProjection,
    managedOutputSubjectMatchesMeasurement:
      moon.strategyRemoteManagedOutputSubjectMatchesMeasurement,
    issueManagedOutputEvidence: (issuer: unknown, record: unknown, subject: unknown) => checked(
      moon.strategyRemoteIssueManagedOutputEvidence(
        issuer,
        record,
        subject,
      ),
    ),
    managedOutputSubjectMatchesEvidence:
      moon.strategyRemoteManagedOutputSubjectMatchesEvidence,
    admitExecutionEvidenceJson: (body: string, claimedEvidenceCid: string, dispatch: unknown) => checked(
      moon.strategyRemoteExecutionEvidenceAdmitJson(
        body,
        claimedEvidenceCid,
        dispatch,
      ),
    ),
    evidenceIdentity: moon.strategyRemoteExecutionEvidenceIdentity,
    evidenceJson: (value: unknown) => checked(
      moon.strategyRemoteExecutionEvidenceJson(value),
    ) as string,
    prepareEvidence: (value: unknown, evidence: unknown) => checked(
      moon.strategyRemotePrepareEvidence(value, evidence),
    ),
    runtimeAdmission: moon.strategyRemoteRuntimeAdmission,
    runtimeStartable: moon.strategyRemoteRuntimeStartable,
    createRuntimeCustody: moon.strategyRemoteRuntimeCustodyCreate,
    restoreFailedPartialRuntimeCustody(
      record: unknown,
      expectedRevision: number,
      sourceRequestCid: string,
      sourceWire: string,
      materialGeneration: string,
      sourceMeasurementCid: string,
      measurement: unknown,
      sourceOwner: string,
      sourceGeneration: string,
      processRequestCid: string,
      processMaterialGeneration: string,
      processOwner: string,
      processGeneration: string,
    ) {
      return checked(moon.strategyRemoteRuntimeRestoreFailedPartialCustody(record,
        expectedRevision, sourceRequestCid, sourceWire, materialGeneration,
        sourceMeasurementCid, measurement, sourceOwner, sourceGeneration,
        processRequestCid, processMaterialGeneration, processOwner, processGeneration));
    },
    restoreCompletedCleanupRuntimeCustody(
      record: unknown,
      evidence: unknown,
      subject: unknown,
      measurement: unknown,
    ) {
      return checked(moon.strategyRemoteRuntimeRestoreCompletedCleanupCustody(
        record, evidence, subject, measurement));
    },
    runtimeCustodyAcquireOperation:
      moon.strategyRemoteRuntimeCustodyAcquireOperation,
    runtimeCustodySettleOperation:
      moon.strategyRemoteRuntimeCustodySettleOperation,
    runtimeCustodyOperationSettled:
      moon.strategyRemoteRuntimeCustodyOperationSettled,
    runtimeCustodyAcquireOutput:
      moon.strategyRemoteRuntimeCustodyAcquireOutput,
    runtimeCustodyReleaseOutput:
      moon.strategyRemoteRuntimeCustodyReleaseOutput,
    runtimeCustodyOutputReleased:
      moon.strategyRemoteRuntimeCustodyOutputReleased,
    runtimeCustodyOutputAcquired:
      moon.strategyRemoteRuntimeCustodyOutputAcquired,
    runtimeCustodyAcquireHolding:
      moon.strategyRemoteRuntimeCustodyAcquireHolding,
    runtimeCustodyReleaseHolding:
      moon.strategyRemoteRuntimeCustodyReleaseHolding,
    runtimeCustodyHoldingReleased:
      moon.strategyRemoteRuntimeCustodyHoldingReleased,
    runtimeCustodyAcquireBundle:
      moon.strategyRemoteRuntimeCustodyAcquireBundle,
    runtimeCustodyReleaseBundle:
      moon.strategyRemoteRuntimeCustodyReleaseBundle,
    runtimeCustodyBundleReleased:
      moon.strategyRemoteRuntimeCustodyBundleReleased,
    runtimeCustodyRecordFailure:
      moon.strategyRemoteRuntimeCustodyRecordFailure,
    runtimeCustodyConfirmStop:
      moon.strategyRemoteRuntimeCustodyConfirmStop,
    runtimeCustodyStopPending:
      moon.strategyRemoteRuntimeCustodyStopPending,
    runtimeCustodyResourcesReclaimed:
      moon.strategyRemoteRuntimeCustodyResourcesReclaimed,
    runtimeSuccessAction: (record: unknown, custody: unknown) => checked(
      moon.strategyRemoteRuntimeSuccessAction(record, custody),
    ) as number,
    prepareOwnedRuntimeFailure: (value: unknown, custody: unknown) => checked(
      moon.strategyRemoteRuntimeOwnedFailurePlan(value, custody),
    ),
    prepareOwnedRuntimeCleanup: (value: unknown, custody: unknown) => checked(
      moon.strategyRemoteRuntimeOwnedCleanupPlan(value, custody),
    ),
    prepareRuntimeReclaimUnknown: (value: unknown) => checked(
      moon.strategyRemoteRuntimeReclaimUnknownPlan(value),
    ),
    runtimeStepAction: moon.strategyRemoteRuntimeStepAction,
    runtimeStepTransition: (value: unknown) => checked(
      moon.strategyRemoteRuntimeStepTransition(value),
    ),
    prepareUnknown: (value: unknown) => checked(
      moon.strategyRemotePrepareUnknown(value),
    ),
    prepareRelease: (value: unknown) => checked(
      moon.strategyRemotePrepareRelease(value),
    ),
    prepareReleased: (value: unknown) => checked(
      moon.strategyRemotePrepareReleased(value),
    ),
    prepareLossRecovery: (value: unknown) => checked(
      moon.strategyRemotePrepareLossRecovery(value),
    ),
    prepareForceLoss: (journal: unknown, value: unknown, authorized: boolean) => checked(
      moon.strategyRemotePrepareForceLoss(journal, value, authorized),
    ),
    forceLossProjection: moon.strategyRemoteForceLossProjection,
    forceLossKey: moon.strategyRemoteForceLossKey,
    commitForceLoss: (value: unknown, durable: boolean) => checked(
      moon.strategyRemoteForceLossCommit(value, durable),
    ) as undefined,
    prepareRestart: (journal: unknown, replacement: unknown) => checked(
      moon.strategyRemotePrepareRestart(journal, replacement),
    ),
    restartCount: moon.strategyRemoteRestartCount,
    restartAt: (restart: unknown, index: number) => checked(
      moon.strategyRemoteRestartAt(restart, index),
    ),
    restartMetadata: moon.strategyRemoteRestartMetadata,
    commitRestart: (restart: unknown, durable: boolean) => checked(
      moon.strategyRemoteRestartCommit(restart, durable),
    ) as number,
    transitionProjection: moon.strategyRemoteTransitionProjection,
    transitionKey: moon.strategyRemoteTransitionKey,
    commitTransition: (value: unknown, durable: boolean) => checked(
      moon.strategyRemoteTransitionCommit(value, durable),
    ) as undefined,
    status: moon.strategyRemoteRecordStatus,
    revision: moon.strategyRemoteRecordRevision,
    restore(record: unknown, state: unknown) {
      if (!Array.isArray(state) || state.length !== 9) {
        throw new TypeError('Invalid remote dispatch state');
      }
      return checked(moon.strategyRemoteRecordRestore(record, ...state as Tail<Parameters<CommonSiteBindings['strategyRemoteRecordRestore']>>));
    },
    admitDurableRecordJson: (body: string) => checked(moon.strategyRemoteDurableRecordAdmitJson(body)),
    restoreDurableRecord: (journal: unknown, durable: unknown) => checked(
      moon.strategyRemoteDurableRecordRestore(journal, durable)),
    recordDurableJson: (record: unknown) => checked(moon.strategyRemoteRecordDurableJson(record)) as string,
    admissionDurableJson: (admission: unknown) => checked(moon.strategyRemoteAdmissionDurableJson(admission)) as string,
    transitionDurableJson: (transition: unknown) => checked(moon.strategyRemoteTransitionDurableJson(transition)) as string,
    transitionExpectedRevision: moon.strategyRemoteTransitionExpectedRevision,
    durableRecordJson: moon.strategyRemoteDurableRecordJson,
    durableRecordRevision: moon.strategyRemoteDurableRecordRevision,
    durableRecordKey: moon.strategyRemoteDurableRecordKey,
    durableRecordIdentity: moon.strategyRemoteDurableRecordIdentity,
    restoreHistorical: (journal: unknown, request: unknown) => checked(
      moon.strategyRemoteHistoricalRestore(journal, request),
    ),
  });
  control = site;
  return site;
}
