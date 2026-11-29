// The Local package stages its adapter graph after the TypeScript emit.
// Resolve the corresponding authored adapter types independently of that
// staging directory. The shipped entry points still load the staged JS.
declare module '*/adapters/host-node/installed-connectors.mjs' {
  export const createInstalledConnectorTable: typeof import('../../adapters/host-node/installed-connectors.mjs').createInstalledConnectorTable;
}

declare module '*/adapters/host-node/installed-row-source.mjs' {
  export const createInstalledRowSource: typeof import('../../adapters/host-node/installed-row-source.mjs').createInstalledRowSource;
  export const rowSourceCheckEnvironment: typeof import('../../adapters/host-node/installed-row-source.mjs').rowSourceCheckEnvironment;
  export const rowSourceMapping: typeof import('../../adapters/host-node/installed-row-source.mjs').rowSourceMapping;
  export const installRowSourceAuthorization: typeof import('../../adapters/host-node/installed-row-source.mjs').installRowSourceAuthorization;
  export const openRowSourceCredentialSite: typeof import('../../adapters/host-node/installed-row-source.mjs').openRowSourceCredentialSite;
}

declare module '*/adapters/host-node/installed-row-effect.mjs' {
  export const createInstalledRowEffect: typeof import('../../adapters/host-node/installed-row-effect.mjs').createInstalledRowEffect;
}

declare module '*/adapters/host-node/installed-rest-source.mjs' {
  export const createInstalledRestSource: typeof import('../../adapters/host-node/installed-rest-source.mjs').createInstalledRestSource;
}

declare module '*/adapters/host-node/installed-host-cleanup.mjs' {
  export const retainInstalledHostInitializationFailure: typeof import('../../adapters/host-node/installed-host-cleanup.mjs').retainInstalledHostInitializationFailure;
}

declare module '*/adapters/host-common/runtime-result.mjs' {
  export const checked: typeof import('../../adapters/host-common/runtime-result.mjs').checked;
}

declare module '*/adapters/host-common/owned-invocation-context.mjs' {
  export const invokeScopedCredentialOperation: typeof import('../../adapters/host-common/owned-invocation-context.mjs').invokeScopedCredentialOperation;
}

declare module '*/adapters/host-common/observation.mjs' {
  export const createHostObservationConnection: typeof import('../../adapters/host-common/observation.mjs').createHostObservationConnection;
  export const observationLimits: typeof import('../../adapters/host-common/observation.mjs').observationLimits;
  export const installHostObservation: typeof import('../../adapters/host-common/observation.mjs').installHostObservation;
}

declare module '*/adapters/host-common/http-exchange.mjs' {
  export const exchangeLimits: typeof import('../../adapters/host-common/http-exchange.mjs').exchangeLimits;
}

declare module '*/adapters/host-common/compiler-binding.generated.mjs' {
  export const runtimeField: typeof import('../../adapters/host-common/compiler-binding.generated.mjs').runtimeField;
  export const runtimeIsError: typeof import('../../adapters/host-common/compiler-binding.generated.mjs').runtimeIsError;
  export const runtimeIsOk: typeof import('../../adapters/host-common/compiler-binding.generated.mjs').runtimeIsOk;
  export const runtimeIsBoxedSome: typeof import('../../adapters/host-common/compiler-binding.generated.mjs').runtimeIsBoxedSome;
}

// The staged runtime path resolves to the authoritative Embedded Local
// producer's types during compile, before the copied runtime graph exists.
declare module '*/adapters/host-node/embedded-local.mjs' {
  export const connectEmbeddedLocal: typeof import('../../adapters/host-node/embedded-local.mjs').connectEmbeddedLocal;
  export const publishInstalledSource: typeof import('../../adapters/host-node/embedded-local.mjs').publishInstalledSource;
  export const publishInstalledEffect: typeof import('../../adapters/host-node/embedded-local.mjs').publishInstalledEffect;
  export const openInstalledRemoteHttpHost: typeof import('../../adapters/host-node/embedded-local.mjs').openInstalledRemoteHttpHost;
}

declare module '*_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js' {
  // The clean TypeScript prepare runs before MoonBit emits this module. Use
  // the same narrow runtime ports as the installed adapters and their tests.
  type Representation = Parameters<typeof import('../../adapters/store-local/managed-physical-representation.mjs').managedPhysicalRepresentation>[5];
  type FailureProgress = Parameters<typeof import('../../adapters/host-common/managed-failure.mjs').beginManagedFailureProgress>[0];
  type CheckEnvironment = Parameters<typeof import('../../adapters/host-node/installed-check-environment.mjs').composeInstalledCheckEnvironment>[0];
  type Initialization = Parameters<typeof import('../../adapters/local-node/request-preparation-adapter.mjs').openHostInitializationPreparation>[1];
  type Request = import('../../adapters/local-node/request-preparation-adapter.mjs').RequestPreparationState['context']['runtime'];
  type PreparationIssue = NonNullable<Parameters<typeof import('../../adapters/host-node/client-program-preparation.mjs').checkedRequestProgramPreparation>[2]>;
  type Account = Parameters<typeof import('../../adapters/host-node/account-construction.mjs').createAccountConstruction>[0];

  export const physicalManifestAdmit: Representation['physicalManifestAdmit'];
  export const physicalRepresentationContracts: Representation['physicalRepresentationContracts'];
  export const strategyHostBeginManagedFailureProgress: FailureProgress['strategyHostBeginManagedFailureProgress'];
  export const strategyHostManagedFailureAction: FailureProgress['strategyHostManagedFailureAction'];
  export const strategyHostRecordManagedFailureAdditionalClosed: FailureProgress['strategyHostRecordManagedFailureAdditionalClosed'];
  export const strategyHostRecordManagedFailureOperationsCloseAttempted: FailureProgress['strategyHostRecordManagedFailureOperationsCloseAttempted'];
  export const strategyHostRecordManagedFailureOperationsClosed: FailureProgress['strategyHostRecordManagedFailureOperationsClosed'];
  export const strategyHostRecordManagedFailureCleanupStopped: FailureProgress['strategyHostRecordManagedFailureCleanupStopped'];
  export const strategyHostRecordManagedFailureExecutionSettled: FailureProgress['strategyHostRecordManagedFailureExecutionSettled'];
  export const strategyHostRecordManagedFailureCleanupRefreshed: FailureProgress['strategyHostRecordManagedFailureCleanupRefreshed'];
  export const clientProgramCheckEnvironment: CheckEnvironment['clientProgramCheckEnvironment'];

  // The Request/Run state fixture uses the same original opaque Common handles.
  type RunStateResult = import('../../adapters/host-common/runtime-result.mjs').SynchronousRuntimeData;
  type RequestIdentityField = (identity: unknown) => string;
  export function clientRequestAdmitRecord(authorityScopeCid: string, requestId: string, programDefinitionCid: string,
    parameterValuesCid: string, callerInputIntentCid: string, logicalRequestScopeCid: string,
    intentFingerprintCid: string): unknown;
  export const clientRequestAuthorityScopeCid: RequestIdentityField;
  export const clientRequestCallerId: RequestIdentityField;
  export const clientRequestScopeCid: RequestIdentityField;
  export const clientRequestIntentCid: RequestIdentityField;
  export const clientRequestProgramCid: RequestIdentityField;
  export const clientRequestParametersCid: RequestIdentityField;
  export const clientRequestInputCid: RequestIdentityField;
  export function clientRequestRelation(requested: unknown, retained: unknown): number;
  export function clientProgramPrepareRunStateObservation(wire: string, runId: string, revision: bigint): RunStateResult;
  export function clientProgramRunStateObservationKey(observation: unknown): string;
  export function clientProgramRunStateObservationRevision(observation: unknown, hasPrior: boolean,
    prior: string, revision: bigint): RunStateResult;
  export function clientProgramRunStateObservationWire(observation: unknown, revision: bigint): RunStateResult;
  export function clientRunControlObservation(revision: number, cancellationRequested: boolean, physicallyUnstarted: boolean,
    preDispatchFailureConfirmed: boolean, physicalCloseConfirmed: boolean): RunStateResult;


  export const clientLocalResourcePolicyOriginal: Initialization['clientLocalResourcePolicyOriginal'];
  export function clientLocalPreparationResourceLimits(
    ...args: Parameters<Initialization['clientLocalPreparationResourceLimits']>
  ): readonly [] | readonly [planning: bigint, attempts: bigint, holdings: bigint, transfer: bigint, retained: bigint, execution: bigint];
  export const clientProgramBeginRequestPreparation: Request['clientProgramBeginRequestPreparation'];
  export const clientProgramAbortRequestPreparation: Request['clientProgramAbortRequestPreparation'];
  export const clientProgramRequestPreparationIssueCode: PreparationIssue;
  export function clientProgramReserveRequestSnapshot(parent: unknown, input: object, units: bigint, values: bigint): unknown;
  export const clientProgramPrepareLocalPreparationAdmission: Initialization['clientProgramPrepareLocalPreparationAdmission'];
  export const clientProgramCleanupLocalPreparationAdmission: Initialization['clientProgramCleanupLocalPreparationAdmission'];
  export const clientProgramBeginHostInitializationPreparation: Initialization['clientProgramBeginHostInitializationPreparation'];
  export const clientProgramCloseHostInitializationPreparation: Initialization['clientProgramCloseHostInitializationPreparation'];
  export const clientProgramAccountReadControlBytes: Account['moon']['clientProgramAccountReadControlBytes'];
  export const clientProgramCloseAccountRead: Account['moon']['clientProgramCloseAccountRead'];
  export const clientProgramPrepareAccountReadConstruction: Account['moon']['clientProgramPrepareAccountReadConstruction'];
  export const clientProgramCompleteAccountReadConstruction: Account['moon']['clientProgramCompleteAccountReadConstruction'];
  export const executionAuthorizationAdmitPrepared: Account['moon']['executionAuthorizationAdmitPrepared'];
  export function clientProgramPrepareHostAccountRead(parent: unknown): ReturnType<Account['prepareRead']>;

  type BigQueryRead = Parameters<typeof import('../../adapters/connectors/bigquery/site/bigquery-sql-read.mjs').readBigQuerySqlApi>[0]['moon'];
  type BigQuerySource = Parameters<typeof import('../../adapters/connectors/bigquery/host/installed-bigquery-source.mjs').loadInstalledBigQuerySource>[1]['moon'];

  export const clientProgramBigQueryDescriptionLimits: BigQueryRead['clientProgramBigQueryDescriptionLimits'];
  export const clientProgramBigQueryQueryLimits: BigQueryRead['clientProgramBigQueryQueryLimits'];
  export const clientProgramBigQueryReadAcquisition: BigQueryRead['clientProgramBigQueryReadAcquisition'];
  export const clientProgramBigQueryBorrowRead: BigQueryRead['clientProgramBigQueryBorrowRead'];
  export const clientProgramBigQueryBindReadTransport: BigQueryRead['clientProgramBigQueryBindReadTransport'];
  export const clientProgramBigQueryPrepareJob: BigQueryRead['clientProgramBigQueryPrepareJob'];
  export const clientProgramBigQueryJobRecordLimits: BigQueryRead['clientProgramBigQueryJobRecordLimits'];
  export const clientProgramBigQueryJobOriginalRecord: BigQueryRead['clientProgramBigQueryJobOriginalRecord'];
  export const clientProgramBigQueryJobOriginalRecordWire: BigQueryRead['clientProgramBigQueryJobOriginalRecordWire'];
  export const clientProgramBigQueryRequestMaterial: BigQueryRead['clientProgramBigQueryRequestMaterial'];
  export const clientProgramBigQueryAttemptRequest: BigQueryRead['clientProgramBigQueryAttemptRequest'];
  export const clientProgramBigQueryRecordResponseLoss: BigQueryRead['clientProgramBigQueryRecordResponseLoss'];
  export const clientProgramBigQueryChargeResponse: BigQueryRead['clientProgramBigQueryChargeResponse'];
  export const clientProgramBigQueryRecordDecoderRefusal: BigQueryRead['clientProgramBigQueryRecordDecoderRefusal'];
  export const clientProgramBigQueryAcceptResponse: BigQueryRead['clientProgramBigQueryAcceptResponse'];
  export const clientProgramBigQueryNextRequest: BigQueryRead['clientProgramBigQueryNextRequest'];
  export const clientProgramBigQueryJobOriginalRecordMatchesRequest: BigQueryRead['clientProgramBigQueryJobOriginalRecordMatchesRequest'];
  export const clientProgramBigQueryJobComplete: BigQueryRead['clientProgramBigQueryJobComplete'];
  export const clientProgramBigQueryJobOriginal: BigQueryRead['clientProgramBigQueryJobOriginal'];
  export const clientProgramBigQueryReadUsage: BigQueryRead['clientProgramBigQueryReadUsage'];
  export const clientProgramBigQueryInterruptRead: BigQueryRead['clientProgramBigQueryInterruptRead'];
  export const clientProgramBigQueryRetireReadBorrow: BigQueryRead['clientProgramBigQueryRetireReadBorrow'];
  export const clientProgramBigQueryJobRemoteDone: BigQueryRead['clientProgramBigQueryJobRemoteDone'];
  export const clientProgramBigQueryOriginalJob: BigQuerySource['clientProgramBigQueryOriginalJob'];
  export function clientProgramBigQueryDeclarationLimits(bytes: number, nodes: number, depth: number,
    views: number, fields: number): unknown;
  export function clientProgramBigQueryDescribeTable(project: string, dataset: string, table: string,
    body: Uint8Array, limits: unknown): unknown;
  export function clientProgramBigQueryGenerateReadDeclaration(description: unknown, resource: string,
    connector: string, revision: string, descriptionLimits: unknown, declarationLimits: unknown): unknown;
  export function clientProgramBigQueryPrepareRead(description: unknown, declaration: unknown, requirement: unknown,
    queryContract: string, evidenceContract: string, descriptionLimits: unknown, declarationLimits: unknown): unknown;
  export function clientProgramBigQueryReadJobOriginalRecord(bytes: Uint8Array, limits: unknown): unknown;
  export function clientProgramBigQueryJobOriginalRecordMaterial(record: unknown): unknown;
  export function clientProgramBigQueryJobReadMatchesRowRun(read: unknown, run: unknown, acquisition: unknown): boolean;

  export function clientProgramPrepareSourceWithParameters(document: string, format: string, environment: unknown,
    publication: string, declarations: string | undefined, parameters: string | undefined): unknown;
  export function clientProgramPreparationReady(outcome: unknown): unknown;
  export function clientProgramPreparationIssueCode(outcome: unknown): string | undefined;
  export function clientPrepareInstalledSequenceContracts(registry: string, values: string,
    fragment: string | undefined, ordered: string | undefined): unknown;
  export function clientProgramPrepareLocalQueryRequirement(program: unknown, stage: number, sourceIndex: number,
    contracts: unknown, values: string, fragment: string | undefined, ordered: string | undefined): unknown;
  export function clientProgramAcquisitionLedger(attempts: number, holdings: number, transferBytes: bigint,
    retainedBytes: bigint, executionBytes: bigint, planningWork: number | undefined): unknown;
  type GcsDeclaration = Parameters<typeof import('../../adapters/connectors/gcs/host/gcs-source-declaration.mjs').restoreGcsSourceDeclaration>[0];
  export const clientProgramRowSourceRestoreRelationDeclaration: GcsDeclaration['clientProgramRowSourceRestoreRelationDeclaration'];
  export function clientProgramRowSourceDeclarationJson(declaration: unknown): string;
  export function clientProgramRowSourceStartAccounted(acquisition: unknown, id: string, verify: (attempt: unknown) => boolean,
    ledger: unknown, transferBytes: bigint, executionBytes: bigint): unknown;
  export function clientProgramRowSourceBegin(run: unknown, pageBytes: number, pageRows: number, rows: number,
    referenceIssuer: unknown): unknown;
  export function clientProgramRowSourceFinish(run: unknown): unknown;
  export function clientProgramRowSourceCaptureBegin(run: unknown): unknown;
  export function clientProgramRowSourceCaptureAdvance(run: unknown, work: number): unknown;
  export function clientProgramRowSourceCapture(run: unknown): unknown;
  export function clientProgramRowSourceCaptureSource(capture: unknown): unknown;
  export function clientProgramExportSourceCapture(source: unknown, requirement: unknown, binding: string): unknown;
  export function clientProgramSourceCaptureExportRows(value: unknown): readonly string[];
  export function clientProgramMultiCapturedLedgerUsage(ledger: unknown): readonly bigint[];
  export function clientProgramRowSourceCloseAccounted(run: unknown): unknown;

  type KintoneSource = Parameters<typeof import('../../adapters/connectors/kintone/host/installed-kintone-source.mjs').prepareInstalledKintoneMaterials>[1]['moon'];
  type KintoneDelete = Parameters<typeof import('../../adapters/connectors/kintone/site/kintone-delete-execution.mjs').projectMappedKintoneDeleteOutcome>[0]['moon'];
  type Infer = Parameters<typeof import('../../adapters/host-node/infer-operation.mjs').openNodeInferOperation>[0]['moon'];

  export const clientProgramKintoneValueLimits: KintoneSource['clientProgramKintoneValueLimits'];
  export const clientProgramKintoneMutationLimits: KintoneDelete['clientProgramKintoneMutationLimits'];
  export const clientProgramKintoneProjectForm: KintoneSource['clientProgramKintoneProjectForm'];
  export const clientProgramKintoneFormLimits: KintoneSource['clientProgramKintoneFormLimits'];
  export const clientProgramKintoneDeclarationLimits: KintoneSource['clientProgramKintoneDeclarationLimits'];
  export const clientProgramKintoneDeclareRecords: KintoneSource['clientProgramKintoneDeclareRecords'];
  export const clientProgramKintonePageLimits: KintoneSource['clientProgramKintonePageLimits'];
  export function clientProgramKintonePrepareDeleteMapping(declaration: unknown, resource: string,
    approval: string, limits: unknown): unknown;
  export function clientProgramKintoneProjectRecordPage(bytes: Uint8Array, catalog: unknown,
    names: readonly string[], limits: unknown): unknown;
  export function clientProgramKintoneOriginalRecordTarget(page: unknown, index: number,
    maxIdentityBytes: number): unknown;
  export function clientProgramKintonePrepareDeletePreview(mapping: unknown, target: unknown,
    values: unknown, limits: unknown): unknown;
  export function clientProgramKintoneDeletePreviewBefore(view: unknown): string;
  export function clientProgramKintoneDeletePreviewIdentity(view: unknown): string;
  export function clientProgramKintoneDeletePreviewVersionCid(view: unknown): string;
  export function clientProgramKintoneDeletePreviewMatches(view: unknown, mapping: unknown, target: unknown): boolean;

  export function clientProgramCheckEnvironmentWithGraphProfile(body: string, evidenceCid: string,
    textTime: boolean, vector: boolean, relation: boolean, graph: boolean, temporal: boolean,
    calendar: boolean, textRank: boolean, numericProfileCid: string, graphLawCid: string): unknown;
  export function clientProgramPrepareEffectFreeWithParameters(document: string, format: string,
    environment: unknown, parameters: string | undefined): unknown;
  export function clientProgramPreparationIssue(outcome: unknown): unknown;
  export function clientProgramCompileLocalTasks(prepared: unknown): unknown;
  export function clientProgramCompileLocalValues(prepared: unknown): unknown;
  export function clientProgramSelectedInferStep(prepared: unknown): number | undefined;
  export function clientProgramStartInferInput(prepared: unknown, contracts: unknown,
    values: string, step: number): unknown;
  export function clientProgramAdvanceInferInput(active: unknown, quantum: number): unknown;
  export function clientProgramInferInputRows(poll: unknown): unknown;
  export function clientProgramCancelInferInput(active: unknown): boolean;
  export function clientProgramCleanupInferInput(active: unknown): unknown;
  export const clientProgramCompleteInferOriginalJournalInvalidation: Infer['clientProgramCompleteInferOriginalJournalInvalidation'];

  // The Common result stays opaque until the installed adapter calls checked().
  export function clientProgramInstalledUpdateTextRequestBounds(
    identityField: string,
    field: string,
    requestDomain: string,
    boundaryCid: string,
    targetAsciiUnits: number,
    textUtf16Units: number,
  ): unknown;
  export function clientProgramConstructInstalledUpdateTextRequest(
    identityField: string,
    field: string,
    target: string,
    text: string,
    requestDomain: string,
    boundaryCid: string,
    maxBodyBytes: number,
    maxRequestBytes: number,
    maxRequestCidPreimageBytes: number,
    explicitNull: boolean,
  ): unknown;
  export function clientProgramConstructInstalledUpdateTextRecovery(
    boundaryCid: string,
    effectId: string,
    memberIndex: number,
    mappingCid: string,
    target: string,
    text: string,
    maxRecoveryBytes: number,
    explicitNull: boolean,
  ): unknown;

  export function clientRenderStaticExplanationNarrative(wire: string, locale: string): unknown;
}

declare module '*_build/js/release/build/connectors/gcs/host_node/host_node.js' {
  type ObjectRuntime = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').prepareOwnedGcsEffectMetadataPatch>[0]['moon'];
  type BindingRuntime = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').prepareGcsObjectBinding>[0];
  type MetadataRuntime = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').admitGcsObjectMetadata>[0];

  export const gcsObjectMetadataPath: ObjectRuntime['gcsObjectMetadataPath'];
  export const gcsObjectMetadataMaxBytes: ObjectRuntime['gcsObjectMetadataMaxBytes'];
  export const gcsObjectTargetObservation: ObjectRuntime['gcsObjectTargetObservation'];
  export const gcsObjectMutationKind: ObjectRuntime['gcsObjectMutationKind'];
  export const gcsObjectRequestProjection: ObjectRuntime['gcsObjectRequestProjection'];
  export const gcsObjectRequestBody: ObjectRuntime['gcsObjectRequestBody'];
  export const gcsObjectRequestChanges: ObjectRuntime['gcsObjectRequestChanges'];
  export const gcsObjectPreparePatch: ObjectRuntime['gcsObjectPreparePatch'];
  export const gcsObjectPrepareEffectPatch: ObjectRuntime['gcsObjectPrepareEffectPatch'];
  export const gcsObjectPrepareDelete: ObjectRuntime['gcsObjectPrepareDelete'];
  export const gcsObjectRestoreMutationValue: ObjectRuntime['gcsObjectRestoreMutationValue'];
  export const gcsObjectCheckPatchInput: ObjectRuntime['gcsObjectCheckPatchInput'];
  export const gcsObjectPatchEffectTarget: ObjectRuntime['gcsObjectPatchEffectTarget'];
  export const gcsObjectDeleteEffectTarget: ObjectRuntime['gcsObjectDeleteEffectTarget'];
  export const gcsObjectRecheck: ObjectRuntime['gcsObjectRecheck'];
  export const gcsObjectResponseMatches: ObjectRuntime['gcsObjectResponseMatches'];
  export const gcsObjectResponseProjection: ObjectRuntime['gcsObjectResponseProjection'];
  export const gcsObjectFailureCode: ObjectRuntime['gcsObjectFailureCode'];
  export const gcsObjectMutationBinding: BindingRuntime['gcsObjectMutationBinding'];
  export const gcsObjectMetadata: MetadataRuntime['gcsObjectMetadata'];
}

declare module '*_build/js/release/build/connectors/hubspot/host_node/host_node.js' {
  export function hubspotProjectProperties(bytes: Uint8Array, objectType: string, maxBytes: number,
    maxNodes: number, maxDepth: number, maxProperties: number, maxNameUnits: number): unknown;
  export function hubspotPrepareExecutionMapping(catalog: unknown, connectorId: string, manifestCid: string,
    resource: string, kind: number, key: string, fields: readonly string[], sources: readonly unknown[],
    maxProperties: number, maxFields: number, maxNameBytes: number, maxBytes: number,
    maxNodes: number, maxDepth: number): unknown;
  export function hubspotExecutionMappingCid(mapping: unknown): string;
  export function hubspotExecutionMappingRef(mapping: unknown): string;
  export function hubspotPrepareRecordRead(catalog: unknown, targets: readonly unknown[], names: readonly string[],
    maxRows: number, maxProperties: number, maxColumns: number, maxRequestBytes: number,
    maxRequestNodes: number, maxRequestDepth: number): unknown;
  export function hubspotRecordReadBody(request: unknown): string;
  export function hubspotRecordBatchBody(request: unknown): string;
  export function hubspotPrepareWriteBody(catalog: unknown, names: readonly string[], bytes: Uint8Array,
    maxInputBytes: number, maxNodes: number, maxDepth: number, maxFields: number, maxNameBytes: number,
    maxValueNodes: number, maxValueTextBytes: number, maxComparisonWork: number, maxOutputBytes: number,
    maxOutputNodes: number, maxOutputDepth: number): unknown;
  export function hubspotWriteBodyPropertiesJson(body: unknown): string;
  export function hubspotWriteBodyValueJson(body: unknown): string;
  export function hubspotWriteBodyPropertyNames(body: unknown): string[];
  export function hubspotRecheckWriteBody(body: unknown, catalog: unknown, maxProperties: number): unknown;
}

declare module '*_build/js/release/build/connectors/slack/host_node/host_node.js' {
  type UserList = Parameters<typeof import('../../adapters/connectors/slack/site/user-list-read.mjs').createSlackUserListReader>[0]['moon'];

  export const slackProjectUserList: UserList['slackProjectUserList'];
  export const slackUserListIds: UserList['slackUserListIds'];
  export const slackUserListRowsWire: UserList['slackUserListRowsWire'];
  export const slackUserListMetadataJson: UserList['slackUserListMetadataJson'];
  export const slackUserListColumnNames: UserList['slackUserListColumnNames'];
  export function slackUserListSchemaWire(maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  export function slackUserListRelationFactsWire(): string;
}
