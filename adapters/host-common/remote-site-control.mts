import {checked} from './runtime-result.mjs';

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
type GatewayPort = unknown;
type GatewayReply =
  | {action: 'unmatched'}
  | {action: 'not_seen'; work: GatewayPort}
  | {action: 'replay'; receiver: GatewayPort}
  | {action: 'report'; work: GatewayPort; receiver: GatewayPort}
  | {action: 'observe'; work: GatewayPort; operation: unknown; response: unknown; statusReply: boolean; receiver: GatewayPort; original: boolean};
type GatewayReceiver = (work: GatewayPort) => void;
type CommonSiteBindings = {
  strategyRemoteGatewayRetainedReceipts(): (binding: string, reportCid: string) => (() => void) | undefined;
  strategyRemoteGatewayQueue(limit: number, absent: undefined, coordinator: GatewayPort): unknown;
  strategyRemoteGatewayOffer(queue: unknown, operation: string, dispatch: unknown, peer: unknown,
    work: GatewayPort, receive: unknown, direct: unknown, read: unknown, admit: unknown,
    input: string, wire: string, subject: string, transfer: string,
    chunks: number, manifest: number, referenced: bigint, observe: boolean,
    encode: () => string, accept: GatewayReceiver, cancel: GatewayReceiver): string;
  strategyRemoteGatewayAdmission(queue: unknown, peer: unknown, work: GatewayPort,
    cid: string, wire: string, absent: undefined): boolean;
  strategyRemoteGatewayGetAdmission(queue: unknown, peer: unknown, cid: string, absent: undefined): GatewayPort;
  strategyRemoteGatewayPoll(queue: unknown, peer: unknown): string | undefined;
  strategyRemoteGatewayReply(queue: unknown, peer: unknown, body: string, admit: (work: GatewayPort) => boolean,
    report: (work: GatewayPort, receiver: GatewayPort) => void, notSeen: GatewayReceiver,
    observe: (work: GatewayPort, operation: unknown, response: unknown, statusReply: boolean,
      receiver: GatewayPort, original: boolean) => void, replay: GatewayReceiver): void;
  strategyRemoteGatewayDelivery(queue: unknown, work: GatewayPort, operation: unknown, response: unknown,
    durable: boolean, current: (method: string) => boolean): 'await_execution' | 'retain' | 'complete';
  strategyRemoteGatewayDetach(queue: unknown, work: GatewayPort, lastWaiter: boolean): void;
  strategyRemoteGatewayWithdraw(queue: unknown, dispatch: unknown, reject: GatewayReceiver): boolean;
  strategyRemoteGatewayCurrent(queue: unknown, peer: unknown, cid: string,
    lend: (read: GatewayPort, current: () => boolean) => void): void;
  strategyRemoteGatewayReturn(queue: unknown, dispatch: unknown): void;
  strategyRemoteGatewayDirect(queue: unknown, peer: unknown,
    lend: (work: GatewayPort, transfer: string, observe: boolean, current: () => boolean) => boolean): number;
  strategyRemoteGatewaySize(queue: unknown): number;
  strategyRemoteGatewayClose(queue: unknown): void;
  strategyRemoteGatewayDrain(queue: unknown, reject: GatewayReceiver): void;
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
  strategyRemoteRecordMatchesDispatch(record: unknown, request: unknown): boolean;
  strategyRemoteDispatchJson(request: unknown): unknown;
  strategyRemoteInputBindingPrepare(body: string, maxBytes: number): unknown;
  strategyRemoteInputBindingIdentity(binding: unknown): string;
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
  strategyRemoteDispatchResponseAdmitJson(body: string, request: unknown, statusReply: boolean): unknown;
  strategyRemoteDispatchResponseProjection(response: unknown): readonly number[];
  strategyRemoteDispatchResponseCanRetireCancellationDelivery(response: unknown): boolean;
  strategyRemoteDispatchResponseEvidence(response: unknown): unknown;
  strategyRemoteDispatchResponseSubject(response: unknown): unknown;
  strategyRemoteDispatchResponseMeasurement(response: unknown): unknown;
  strategyRemoteDispatchJournalKey(request: unknown): readonly string[];
  strategyRemoteCoordinatorIntentIsNew(admission: unknown): boolean;
  strategyRemoteJournalCreate(site: unknown): unknown;
  strategyRemoteAdmissionPrepare(journal: unknown, request: unknown): unknown;
  strategyRemoteAdmissionCommit(admission: unknown, durable: boolean): unknown;
  strategyRemoteRegisterExecutionCapability(
    site: unknown, runtimeBundleCid: string, connectorRegistration: string, connectorRevision: string,
    strategyRevision: string, operationCapabilityCid: string,
  ): unknown;
  strategyRemotePrepareProvisioning(record: unknown, capability: unknown): unknown;
  strategyRemotePrepareExecution(record: unknown): unknown;
  strategyRemotePrepareSettled(record: unknown): unknown;
  strategyRemotePrepareCancelled(record: unknown): unknown;
  strategyRemotePrepareRetained(
    record: unknown, materialGeneration: string, holdingEvidenceCid: string,
  ): unknown;
  strategyRemoteRegisterEvidenceIssuer(
    site: unknown, runtimeBundleCid: string, connectorRegistration: string, connectorRevision: string,
    strategyRevision: string, evidenceKind: string, issuerCapabilityCid: string,
  ): unknown;
  strategyRemoteManagedOutputMeasurementPrepare(
    rowCount: number, admissionNodes: number, admissionTextBytes: number, admissionWork: number,
    columnRows: readonly number[], columnBytes: readonly number[], columnNodes: readonly number[],
    columnMaxValueBytes: readonly number[], columnNullRows: readonly number[],
    columnAdmittedDepths: readonly number[],
  ): unknown;
  strategyRemoteManagedOutputMeasurementIdentity(measurement: unknown): string;
  strategyRemoteManagedOutputMeasurementJson(measurement: unknown): unknown;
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
  strategyRemoteManagedOutputSubjectIdentity(subject: unknown): string;
  strategyRemoteManagedOutputSubjectJson(subject: unknown): unknown;
  strategyRemoteManagedOutputSubjectProjection(subject: unknown): unknown;
  strategyRemoteIssueManagedOutputEvidence(issuer: unknown, record: unknown, subject: unknown): unknown;
  strategyRemoteExecutionEvidenceIdentity(evidence: unknown): string;
  strategyRemoteExecutionEvidenceJson(evidence: unknown): unknown;
  strategyRemotePrepareEvidence(record: unknown, evidence: unknown): unknown;
  strategyRemoteRuntimeRestoreFailedPartialCustody(
    record: unknown, expectedRevision: number, sourceRequestCid: string, sourceWire: string,
    materialGeneration: string, sourceMeasurementCid: string, measurement: unknown, sourceOwner: string,
    sourceGeneration: string, processRequestCid: string, processMaterialGeneration: string,
    processOwner: string, processGeneration: string,
  ): unknown;
  strategyRemoteRuntimeRestoreCompletedCleanupCustody(
    record: unknown, evidence: unknown, subject: unknown, measurement: unknown,
  ): unknown;
  strategyRemoteRuntimeOwnedCleanupPlan(record: unknown, custody: unknown): unknown;
  strategyRemotePrepareRelease(record: unknown): unknown;
  strategyRemotePrepareReleased(record: unknown): unknown;
  strategyRemotePrepareLossRecovery(record: unknown): unknown;
  strategyRemotePrepareForceLoss(journal: unknown, record: unknown, authorized: boolean): unknown;
  strategyRemoteForceLossCommit(transition: unknown, durable: boolean): unknown;
  strategyRemoteTransitionProjection(transition: unknown): unknown;
  strategyRemoteTransitionCommit(transition: unknown, durable: boolean): unknown;
  strategyRemoteRecordStatus(record: unknown): unknown;
  strategyRemoteRecordRevision(record: unknown): number;
  strategyRemoteRecordRestore(
    record: unknown, revision: number, execution: number, evidence: number, cleanup: number,
    materialAvailable: boolean, quarantinedCapacity: boolean, materialGeneration: string,
    holdingEvidenceCid: string, executionEvidenceCid: string,
  ): unknown;
  strategyRemoteRecordDurableJson(record: unknown): unknown;
  strategyRemoteAdmissionDurableJson(admission: unknown): unknown;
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
    recordMatchesDispatch: moon.strategyRemoteRecordMatchesDispatch,
    requestJson: (value: unknown) => checked(moon.strategyRemoteDispatchJson(value)) as string,
    prepareInputBinding: (body: string, maxBytes: number = 1_048_576) => checked(
      moon.strategyRemoteInputBindingPrepare(body, maxBytes),
    ),
    inputBindingIdentity: moon.strategyRemoteInputBindingIdentity,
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
    admitResponseJson: (body: string, request: unknown, statusReply: boolean) => checked(
      moon.strategyRemoteDispatchResponseAdmitJson(
        body,
        request,
        statusReply,
      ),
    ),
    responseProjection: moon.strategyRemoteDispatchResponseProjection,
    gatewayQueue: moon.strategyRemoteGatewayQueue,
    gatewayOffer: moon.strategyRemoteGatewayOffer,
    gatewayAdmission: moon.strategyRemoteGatewayAdmission,
    gatewayGetAdmission: moon.strategyRemoteGatewayGetAdmission,
    gatewayPoll: moon.strategyRemoteGatewayPoll,
    gatewayReply(queue: unknown, peer: unknown, body: string, admit: (work: GatewayPort) => boolean): GatewayReply {
      let next: GatewayReply = {action: 'unmatched'};
      moon.strategyRemoteGatewayReply(queue, peer, body, admit,
        (work, receiver) => { next = {action: 'report', work, receiver}; },
        work => { next = {action: 'not_seen', work}; },
        (work, operation, response, statusReply, receiver, original) => {
          next = {action: 'observe', work, operation, response, statusReply, receiver, original};
        },
        receiver => { next = {action: 'replay', receiver}; });
      return next;
    },
    gatewayRetainedReceipts: moon.strategyRemoteGatewayRetainedReceipts,
    gatewayDelivery: moon.strategyRemoteGatewayDelivery,
    gatewayDetach: moon.strategyRemoteGatewayDetach,
    gatewayWithdraw: moon.strategyRemoteGatewayWithdraw,
    gatewayCurrent: moon.strategyRemoteGatewayCurrent,
    gatewayReturn: moon.strategyRemoteGatewayReturn,
    gatewayDirect: moon.strategyRemoteGatewayDirect,
    gatewaySize: moon.strategyRemoteGatewaySize,
    gatewayClose: moon.strategyRemoteGatewayClose,
    gatewayDrain: moon.strategyRemoteGatewayDrain,
    gatewayReplayAck(body: string, ack: unknown) {
      let version: unknown;
      try { version = JSON.parse(body)?.version; } catch {}
      return moon.strategyRemoteGatewayReplayAck(typeof version === 'string' ? version : '', typeof ack === 'string');
    },
    responseCanRetireCancellationDelivery:
      moon.strategyRemoteDispatchResponseCanRetireCancellationDelivery,
    responseEvidence: moon.strategyRemoteDispatchResponseEvidence,
    responseSubject: moon.strategyRemoteDispatchResponseSubject,
    responseMeasurement: moon.strategyRemoteDispatchResponseMeasurement,
    journalKey: moon.strategyRemoteDispatchJournalKey,
    coordinatorIntentIsNew: moon.strategyRemoteCoordinatorIntentIsNew,
    createJournal: (value: unknown) => checked(moon.strategyRemoteJournalCreate(value)),
    prepareAdmission: (journal: unknown, request: unknown) => checked(
      moon.strategyRemoteAdmissionPrepare(journal, request),
    ),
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
    prepareExecution: (value: unknown) => checked(
      moon.strategyRemotePrepareExecution(value),
    ),
    prepareSettled: (value: unknown) => checked(
      moon.strategyRemotePrepareSettled(value),
    ),
    prepareCancelled: (value: unknown) => checked(
      moon.strategyRemotePrepareCancelled(value),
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
    managedOutputSubjectIdentity:
      moon.strategyRemoteManagedOutputSubjectIdentity,
    managedOutputSubjectJson: (value: unknown) => checked(
      moon.strategyRemoteManagedOutputSubjectJson(value),
    ) as string,
    managedOutputSubjectProjection:
      moon.strategyRemoteManagedOutputSubjectProjection,
    issueManagedOutputEvidence: (issuer: unknown, record: unknown, subject: unknown) => checked(
      moon.strategyRemoteIssueManagedOutputEvidence(
        issuer,
        record,
        subject,
      ),
    ),
    evidenceIdentity: moon.strategyRemoteExecutionEvidenceIdentity,
    evidenceJson: (value: unknown) => checked(
      moon.strategyRemoteExecutionEvidenceJson(value),
    ) as string,
    prepareEvidence: (value: unknown, evidence: unknown) => checked(
      moon.strategyRemotePrepareEvidence(value, evidence),
    ),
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
    prepareOwnedRuntimeCleanup: (value: unknown, custody: unknown) => checked(
      moon.strategyRemoteRuntimeOwnedCleanupPlan(value, custody),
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
    commitForceLoss: (value: unknown, durable: boolean) => checked(
      moon.strategyRemoteForceLossCommit(value, durable),
    ) as undefined,
    transitionProjection: moon.strategyRemoteTransitionProjection,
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
    recordDurableJson: (record: unknown) => checked(moon.strategyRemoteRecordDurableJson(record)) as string,
    admissionDurableJson: (admission: unknown) => checked(moon.strategyRemoteAdmissionDurableJson(admission)) as string,
  });
  control = site;
  return site;
}
