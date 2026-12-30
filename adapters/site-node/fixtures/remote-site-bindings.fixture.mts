import {checked} from '../../host-common/runtime-result.mjs';
import {remoteSiteControl} from '../../host-common/remote-site-control.mjs';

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

type FixtureBindings = {
  coordinatorPrepareDispatch(
    coordinatorAuthority: string, runDefinitionCid: string, taskKey: string, taskAttempt: number,
    dispatchId: string, siteKey: string, siteGeneration: number, runtimeBundleCid: string,
    connectorRegistration: string, connectorRevision: string, strategyRevision: string,
    inputBindingCid: string, obligationsCid: string, budgetCid: string,
    evidenceIssuerCapabilityCid: string, grantCid: string,
  ): unknown;
  strategyRemoteBudgetPrepare(retainedBytes: bigint, executionBytes: bigint): unknown;
  strategyRemoteBudgetIdentity(budget: unknown): string;
  strategyRemoteRecordMatchesDispatch(record: unknown, request: unknown): boolean;
  coordinatorDispatchJson(request: unknown): unknown;
  strategyRemoteInputBindingIdentity(binding: unknown): string;
  strategyRemoteOutputIntentPrepare(
    request: unknown, storeAuthorityCid: string, publicationAttemptCid: string,
    resultDefinitionCid: string, orderingEvidenceCid: string, coordinatorAuthority: string,
    transferAttempt: string, transferRoute: number, destinationSiteKey: string,
    destinationSiteGeneration: number, transferMaxBytes: bigint, transferExpiresUnixMs: bigint,
    sourceGrantCid: string, destinationGrantCid: string, routeCapabilityCid: string,
    transferOrigin: string,
  ): unknown;
  strategyRemotePublicationPayloadPrepare(
    storeAuthorityCid: string, publicationAttemptCid: string, materialGenerationCid: string,
    resultDefinitionCid: string, logicalRelationCid: string, resultSchemaCid: string,
    orderingEvidenceCid: string, durableCodecCid: string, maxBytes: bigint, rowCount: bigint,
  ): unknown;
  strategyRemoteOutputPlanPrepare(
    output: unknown, subject: unknown, payloadRequest: unknown, transferRequest: unknown,
  ): unknown;
  strategyRemoteOutputPlanJson(plan: unknown): unknown;
  strategyRemotePollNotSeenJson(request: unknown): unknown;
  coordinatorAdmitPollNotSeen(body: string, request: unknown): unknown;
  strategyRemoteDispatchReplyJson(record: unknown): unknown;
  strategyRemoteDispatchStatusJson(
    record: unknown, evidence: unknown, subject: unknown, measurement: unknown,
  ): unknown;
  coordinatorAdmitDispatchJson(body: string, claimedRequestCid: string): unknown;
  strategyRemoteDispatchResponseCanRetireCancellationDelivery(response: unknown): boolean;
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
  strategyRemoteManagedOutputSubjectProjection(subject: unknown): unknown;
  strategyRemoteIssueManagedOutputEvidence(issuer: unknown, record: unknown, subject: unknown): unknown;
  strategyRemotePrepareEvidence(record: unknown, evidence: unknown): unknown;
  strategyRemotePrepareRelease(record: unknown): unknown;
  strategyRemotePrepareReleased(record: unknown): unknown;
  strategyRemotePrepareLossRecovery(record: unknown): unknown;
  strategyRemotePrepareForceLoss(journal: unknown, record: unknown, authorized: boolean): unknown;
  strategyRemoteForceLossCommit(transition: unknown, durable: boolean): unknown;
  strategyRemoteTransitionCommit(transition: unknown, durable: boolean): unknown;
  strategyRemoteRecordStatus(record: unknown): unknown;
  strategyRemoteRecordRevision(record: unknown): number;
  strategyRemoteRecordDurableJson(record: unknown): unknown;
  strategyRemoteAdmissionDurableJson(admission: unknown): unknown;
};

export async function bindRemoteSiteFixture(host: Parameters<typeof remoteSiteControl>[0]) {
  const moon: FixtureBindings = await import(new URL(
    '../../../_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js',
    import.meta.url,
  ).href);
  const site = remoteSiteControl(host);
  const fields = (request: DispatchDeclaration): Parameters<FixtureBindings['coordinatorPrepareDispatch']> => [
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
  return Object.freeze({
    ...site,
    prepare(request: DispatchDeclaration) {
      if (request === null || typeof request !== 'object') {
        throw new TypeError('Invalid remote dispatch request');
      }
      return checked(moon.coordinatorPrepareDispatch(...fields(request)));
    },
    prepareBudget: (configuration: Budget) => checked(
      moon.strategyRemoteBudgetPrepare(
        configuration.retainedBytes,
        configuration.executionBytes,
      ),
    ),
    budgetIdentity: moon.strategyRemoteBudgetIdentity,
    recordMatchesDispatch: moon.strategyRemoteRecordMatchesDispatch,
    requestJson: (value: unknown) => checked(moon.coordinatorDispatchJson(value)) as string,
    inputBindingIdentity: moon.strategyRemoteInputBindingIdentity,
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
    pollNotSeenJson: (value: unknown) => checked(
      moon.strategyRemotePollNotSeenJson(value),
    ) as string,
    admitPollNotSeen: (body: string, request: unknown) => checked(
      moon.coordinatorAdmitPollNotSeen(body, request),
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
      moon.coordinatorAdmitDispatchJson(body, claimedRequestCid),
    ),
    responseCanRetireCancellationDelivery:
      moon.strategyRemoteDispatchResponseCanRetireCancellationDelivery,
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
        site.identity(dispatch),
        output.materialGeneration,
        holdingEvidenceCid,
        output.managedProfileCid,
        output.resultSchemaCid,
        output.logicalViewCid,
        output.representationCodecCid,
        output.physicalManifestCid,
        site.managedOutputMeasurementIdentity(measurement),
        output.rowCount,
        output.retainedBytes,
      ),
    ),
    managedOutputEvidenceKind:
      moon.strategyRemoteManagedOutputEvidenceKind(),
    managedOutputSubjectProjection:
      moon.strategyRemoteManagedOutputSubjectProjection,
    issueManagedOutputEvidence: (issuer: unknown, record: unknown, subject: unknown) => checked(
      moon.strategyRemoteIssueManagedOutputEvidence(
        issuer,
        record,
        subject,
      ),
    ),
    prepareEvidence: (value: unknown, evidence: unknown) => checked(
      moon.strategyRemotePrepareEvidence(value, evidence),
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
    commitTransition: (value: unknown, durable: boolean) => checked(
      moon.strategyRemoteTransitionCommit(value, durable),
    ) as undefined,
    status: moon.strategyRemoteRecordStatus,
    revision: moon.strategyRemoteRecordRevision,
    recordDurableJson: (record: unknown) => checked(moon.strategyRemoteRecordDurableJson(record)) as string,
    admissionDurableJson: (admission: unknown) => checked(moon.strategyRemoteAdmissionDurableJson(admission)) as string,
  });
}
