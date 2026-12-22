// The Local package stages its adapter graph after the TypeScript emit.
// Resolve the corresponding authored adapter types independently of that
// staging directory. The shipped entry points still load the staged JS.
declare module '*/adapters/host-node/model-http/normal-http-chat.mjs' {
  export const createHttpChatProvider: typeof import('../provider-http/_internal/normal-http-chat.mjs').createHttpChatProvider;
}

declare module '*/adapters/host-node/installed-connectors.mjs' {
  export const createInstalledConnectorTable: typeof import('../../adapters/host-node/installed-connectors.mjs').createInstalledConnectorTable;
}

declare module '*/adapters/host-node/installed-source.mjs' {
  export const publishInstalledSource: typeof import('../../adapters/host-node/installed-source.mjs').publishInstalledSource;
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
  export const retainInstalledRuntimeOpening: typeof import('../../adapters/host-node/installed-host-cleanup.mjs').retainInstalledRuntimeOpening;
}

declare module '*/adapters/host-common/runtime-result.mjs' {
  export const checked: typeof import('../../adapters/host-common/runtime-result.mjs').checked;
  export const requireInstalledHostOperation: typeof import('../../adapters/host-common/runtime-result.mjs').requireInstalledHostOperation;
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
  export const runtimeUnboxedReferenceOption: typeof import('../../adapters/host-common/compiler-binding.generated.mjs').runtimeUnboxedReferenceOption;
}

declare module '*/adapters/host-node/installed-effect.mjs' {
  export const publishInstalledEffect: typeof import('../../adapters/host-node/installed-effect.mjs').publishInstalledEffect;
}

declare module '*/adapters/host-node/configured-https-host.mjs' {
  export const bindConfiguredHttpsHost: typeof import('../../adapters/host-node/configured-https-host.mjs').bindConfiguredHttpsHost;
}

// Repository tests use the compiler's qualified output path before staging.
declare module '*_build/js/release/build/actql/actql/connectors_builtin_node/connectors_builtin_node.js' {
  export * from '*_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
}

declare module '*_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js' {
  export const duckdbNodeCapacityQuote: import('../../adapters/connectors/duckdb/node/physical-capacity.mjs').DuckDBCapacityRuntime['duckdbNodeCapacityQuote'];
  export function clientAdmitInstalledEffectRecipe(recipe: unknown, maximum: number, entryLimit: number,
    responseLimit: number, host: Readonly<{
      isProxy(value: unknown): boolean;
      isAsyncFunction(value: unknown): boolean;
      refuse(): never;
    }>): import('../../adapters/host-node/installed-effect-recipe.mjs').InstalledEffectRecipeAdmission | undefined;
  export function clientReopenNodeRootFile<File, Observation extends {
    metadata: Readonly<{dev: bigint; ino: bigint; size: bigint}>;
  }>(expected: Readonly<{device: bigint; inode: bigint; size: bigint}>,
    open: () => File, stat: (file: File) => Observation): Observation;
  export function clientReadNodeResultPayload(reader: unknown, size: bigint, digest: string,
    windowBytes: number, variableWindow: boolean): Promise<string>;
  export function clientMeasureNodeRootFile(reader: unknown, size: bigint, collect: boolean): Promise<string>;
  export function clientNodeRootFileMetadataVersion(size: bigint, modifiedSeconds: bigint, modifiedNanos: bigint): string;
  interface NodeProjectDirectoryCursor {
    next(): Uint8Array | undefined;
    kind(name: string): string;
    child(name: string): NodeProjectDirectoryCursor;
    file(name: string, path: string): Promise<void>;
    close(): void;
  }
  export function clientWalkNodeProjectDirectory(cursor: NodeProjectDirectoryCursor, limits: {
    depth: number; path_bytes: number; entries: number; files: number; examined_bytes: number;
  }, yieldEntry: () => Promise<void>): Promise<{$tag: 1} | {$tag: 0; _0: unknown}>;
  export function clientNodeValidResultPublicationExtent(resultCount: number, maxRows: number,
    maxContractBytes: number, minimumResults: number): boolean;

  export function clientProgramCheckInstalledDuckDBPlanning(value: unknown): unknown;
  // The clean TypeScript prepare runs before MoonBit emits this module. Use
  // the same narrow runtime ports as the installed adapters and their tests.
  type Representation = Parameters<typeof import('../../adapters/store-local/managed-physical-representation.mjs').managedPhysicalRepresentation>[5];
  type SnapshotFrames = Parameters<typeof import('../../adapters/local-node/carrier-snapshot.mjs').prepareLocalRelationSnapshot>[4];
  type FailureProgress = Parameters<typeof import('../../adapters/host-common/managed-failure.mjs').beginManagedFailureProgress>[0];
  type CheckEnvironment = Parameters<typeof import('../../adapters/host-node/installed-check-environment.mjs').composeInstalledCheckEnvironment>[0];
  type Initialization = Parameters<typeof import('../../adapters/local-node/request-preparation-adapter.mjs').openHostInitializationPreparation>[1];
  type Account = Parameters<typeof import('../../adapters/host-node/account-construction.mjs').createAccountConstruction>[0];

  export const physicalManifestAdmit: Representation['physicalManifestAdmit'];
  export const strategyPrepareDurableResultRowFrames: SnapshotFrames['strategyPrepareDurableResultRowFrames'];
  export const strategyFeedDurableResultRowFrames: SnapshotFrames['strategyFeedDurableResultRowFrames'];
  export const strategyFinishDurableResultRowFrames: SnapshotFrames['strategyFinishDurableResultRowFrames'];
  export const strategyCancelDurableResultRowFrames: SnapshotFrames['strategyCancelDurableResultRowFrames'];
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
  export function clientNodeAdmitsPhysicalHoldingNamespace(namespace: string): boolean;
  export function clientNodeOwnerObservationControl(): import('../../adapters/host-node/client-owner-observations.mjs').OwnerObservationControl;
  export const clientEffectMappedRowMatches: Parameters<typeof import('../../adapters/host-node/installed-row-effect-commit.mjs').createInstalledMappedRequestMatch>[0]['clientEffectMappedRowMatches'];
  export function clientEffectRequestFactsAdmit(kind: string, facts: unknown): boolean;
  export const clientCompleteEffectRunPublication: import('../../adapters/host-node/effect-run-completion.mjs').NodeEffectRunPublication;
  export const clientNodeInspectRun: import('../../adapters/host-node/client-run-inspect.mjs').NodeInspectRun;
  export const clientNodeReadRunPlan: import('../../adapters/host-common/runtime-run-plan-control.mjs').NodeRunPlan;
  export function clientNodeInspectProjection(): import('../../adapters/host-node/client-run-inspect.mjs').InspectProjection;
  export function clientNodeWaitRun<State extends import('@actql/client-wire').WireRunState>(
    request: Readonly<{until: unknown; since: unknown; signal?: AbortSignal}>,
    authorize: () => Promise<boolean>,
    notification: () => Promise<unknown> | undefined,
    cleanup: () => Promise<void>,
    observe: () => Promise<State>,
  ): Promise<Readonly<{state: State}> | Readonly<{failure: unknown}>>;
  export const clientProgramRunWaitDecision: Parameters<typeof import(
    '../../adapters/host-common/run-state-observation.mjs').installedRunWaitDecision>[0]['clientProgramRunWaitDecision'];

  export const clientLocalResourcePolicyOriginal: Initialization['clientLocalResourcePolicyOriginal'];
  export const clientLocalPreparationResourceLimits: Initialization['clientLocalPreparationResourceLimits'];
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


  type PayloadFileOperation = (loan: unknown) => string;

  export function clientWriteNodeRootFile(
    bytes: Uint8Array,
    quantum: number,
    beforeWrite: (length: number) => undefined,
    borrow: (offset: number, length: number, write: (loan: unknown) => undefined) => undefined,
  ): undefined;
  export function clientCloseNodeRootFile(
    borrow: (cleanup: (loan: unknown) => number) => number,
    close: () => unknown,
  ): unknown;
  export function clientPublishNodeRootFile(loan: unknown, overwrite: boolean): undefined;

  export const clientStageNodePayloadFile: PayloadFileOperation;
  export const clientStopNodePayloadFile: PayloadFileOperation;
  export const clientSealNodePayloadFile: PayloadFileOperation;
  export function clientRunNodePayloadFileOperation(
    operate: PayloadFileOperation,
    borrow: (run: PayloadFileOperation) => string,
  ): undefined;

  export function clientReclaimNodeRootFile(
    directory: unknown, name: string, device: bigint, inode: bigint, size: bigint,
  ): number;
  export function clientRemoveNodeRootDirectory(
    directory: unknown, name: string, device: bigint, inode: bigint,
  ): number;

  export function clientRenderStaticExplanationNarrative(wire: string, locale: string): unknown;

  type BigQuery = Parameters<typeof import('../../adapters/connectors/bigquery/site/bigquery-sql-read.mjs').readBigQuerySqlApi>[0]['moon'];
  type BigQueryInstallation = Parameters<typeof import('../../adapters/connectors/bigquery/host/installed-bigquery-source.mjs').loadInstalledBigQuerySource>[1]['moon'];

  export const clientProgramBigQueryRunHttp: BigQuery['clientProgramBigQueryRunHttp'];
  export const clientProgramBigQueryDescriptionLimits: BigQuery['clientProgramBigQueryDescriptionLimits'];
  export const clientProgramBigQueryQueryLimits: BigQuery['clientProgramBigQueryQueryLimits'];
  export const clientProgramBigQueryReadAcquisition: BigQuery['clientProgramBigQueryReadAcquisition'];
  export const clientProgramBigQueryBorrowRead: BigQuery['clientProgramBigQueryBorrowRead'];
  export const clientProgramBigQueryBindReadTransport: BigQuery['clientProgramBigQueryBindReadTransport'];
  export const clientProgramBigQueryPrepareJob: BigQuery['clientProgramBigQueryPrepareJob'];
  export const clientProgramBigQueryJobRecordLimits: BigQuery['clientProgramBigQueryJobRecordLimits'];
  export const clientProgramBigQueryJobOriginalRecord: BigQuery['clientProgramBigQueryJobOriginalRecord'];
  export const clientProgramBigQueryJobOriginalRecordWire: BigQuery['clientProgramBigQueryJobOriginalRecordWire'];
  export const clientProgramBigQueryRequestMaterial: BigQuery['clientProgramBigQueryRequestMaterial'];
  export const clientProgramBigQueryAttemptRequest: BigQuery['clientProgramBigQueryAttemptRequest'];
  export const clientProgramBigQueryRecordResponseLoss: BigQuery['clientProgramBigQueryRecordResponseLoss'];
  export const clientProgramBigQueryChargeResponse: BigQuery['clientProgramBigQueryChargeResponse'];
  export const clientProgramBigQueryRecordDecoderRefusal: BigQuery['clientProgramBigQueryRecordDecoderRefusal'];
  export const clientProgramBigQueryAcceptResponse: BigQuery['clientProgramBigQueryAcceptResponse'];
  export const clientProgramBigQueryNextRequest: BigQuery['clientProgramBigQueryNextRequest'];
  export const clientProgramBigQueryJobOriginalRecordMatchesRequest: BigQuery['clientProgramBigQueryJobOriginalRecordMatchesRequest'];
  export const clientProgramBigQueryJobComplete: BigQuery['clientProgramBigQueryJobComplete'];
  export const clientProgramBigQueryJobOriginal: BigQuery['clientProgramBigQueryJobOriginal'];
  export const clientProgramBigQueryReadUsage: BigQuery['clientProgramBigQueryReadUsage'];
  export const clientProgramBigQueryInterruptRead: BigQuery['clientProgramBigQueryInterruptRead'];
  export const clientProgramBigQueryRetireReadBorrow: BigQuery['clientProgramBigQueryRetireReadBorrow'];
  export const clientProgramBigQueryJobRemoteDone: BigQuery['clientProgramBigQueryJobRemoteDone'];
  export const clientProgramBigQueryOriginalJob: BigQueryInstallation['clientProgramBigQueryOriginalJob'];

  export function clientProgramBigQueryDeclarationLimits(bytes: number, nodes: number, depth: number,
    views: number, fields: number): unknown;
  export function clientProgramBigQueryDescribeTable(project: string, dataset: string, table: string,
    body: Uint8Array, limits: unknown): unknown;
  export function clientProgramBigQueryGenerateReadDeclaration(description: unknown, resource: string,
    connector: string, revision: string, descriptionLimits: unknown, declarationLimits: unknown): unknown;
  export function clientProgramBigQueryPrepareRead(description: unknown, declaration: unknown, requirement: unknown,
    queryContract: string, evidenceContract: string, descriptionLimits: unknown, declarationLimits: unknown): unknown;
  export function clientProgramBigQueryJobOriginalRecordMaterial(record: unknown):
    [string, string, string, string, string, string];
  export function clientProgramBigQueryJobReadMatchesRowRun(read: unknown, run: unknown, acquisition: unknown): boolean;
  export function clientProgramBigQueryReadJobOriginalRecord(bytes: Uint8Array, limits: unknown): unknown;

  export function clientPrepareInstalledSequenceContracts(registry: string, values: string,
    fragment: string | undefined, ordered: string | undefined): unknown;
  export function clientProgramPrepareSourceWithParameters(document: string, format: string, environment: unknown,
    publication: string, declarations: string | undefined, parameters: string | undefined): unknown;
  export function clientProgramPreparationReady(outcome: unknown): unknown;
  export function clientProgramPreparationIssueCode(outcome: unknown): string | undefined;
  export function clientProgramPrepareLocalQueryRequirement(prepared: unknown, stage: number, input: number,
    installedContracts: unknown, values: string, fragment: string | undefined, ordered: string | undefined): unknown;
  export function clientProgramAcquisitionLedger(attempts: number, holdings: number, transferredBytes: bigint,
    retainedBytes: bigint, executionBytes: bigint, planningWork: number | undefined): unknown;
  export function clientProgramMultiCapturedLedgerUsage(ledger: unknown): unknown;
  export function clientProgramRowSourceDeclarationJson(declaration: unknown): string;
  export function clientProgramRowSourceStartAccounted(acquisition: unknown, nonce: string,
    verify: (grant: unknown) => boolean, ledger: unknown, transferredBytes: bigint, executionBytes: bigint): unknown;
  export function clientProgramRowSourceBegin(run: unknown, maxPageBytes: number, maxPageRows: number,
    maxCaptureRows: number, referenceIssuer: unknown): unknown;
  export function clientProgramRowSourceBeginPhysicalAttempt(run: unknown): unknown;
  export function clientProgramRowSourceFinish(run: unknown): unknown;
  export function clientProgramRowSourceCaptureBegin(run: unknown): unknown;
  export function clientProgramRowSourceCaptureAdvance(run: unknown, quantum: number): unknown;
  export function clientProgramRowSourceCapture(run: unknown): unknown;
  export function clientProgramRowSourceCaptureSource(capture: unknown): unknown;
  export function clientProgramRowSourceCloseAccounted(run: unknown): unknown;
  export function clientProgramExportSourceCapture(source: unknown, requirement: unknown, binding: string): unknown;
  export function clientProgramSourceCaptureExportRows(value: unknown): string[];
  export function strategyPublicationAdmit(name: string, complete_wire: string, max_wire_bytes: number,
    max_nodes: number, max_depth: number): { $tag: 0 | 1; _0: unknown };
  export function clientProgramGcsSourceFactsConstructionCapacity(view_count: number, scope_cid: string,
    version_cid: string, listing_schema_cid: string, content_schema_cid: string, limits: unknown): unknown;
  export function clientProgramGcsCollectionMappingConstructionCapacity(declared_wire: string, project_units:
    number, bucket_units: number, prefix_units: number, target_ref_units: number, connector_units: number,
    max_bytes: number, max_nodes: number, max_depth: number): unknown;
  export function clientProgramGcsUploadCatalogConstructionCapacity(declared_wire: string, connector_units:
    number, max_bytes: number, max_nodes: number, max_depth: number): unknown;
  export function clientProgramHubSpotObjectConstructionCapacity(body_bytes: number, encoded_units: number,
    object_units: number, max_bytes: number, max_nodes: number, max_depth: number, max_properties: number,
    max_name_units: number, max_columns: number, max_name_bytes: number, max_schema_bytes: number,
    max_schema_nodes: number, max_schema_depth: number): unknown;
  export function clientProgramCleanupInferInput(active: unknown): unknown;
  export function clientProgramCancelInferInput(active: unknown): boolean;
  export function clientProgramInferInputRows(poll: unknown): unknown;
  export function clientProgramAdvanceInferInput(active: unknown, quantum: number): unknown;
  export function clientProgramStartInferInput(prepared: unknown, installed_contracts: unknown, values_body:
    string, step: number): unknown;
  export function clientProgramSelectedInferStep(prepared: unknown): number | undefined;
  export function clientProgramInstalledUpdateTextRequestBounds(identity_field: string, field: string,
    request_domain: string, boundary_cid: string, target_ascii_units: number, text_utf16_units: number):
    unknown;
  export function clientProgramConstructInstalledUpdateTextRecovery(boundary_cid: string, effect_id: string,
    member_index: number, mapping_cid: string, target: string, text: string, max_recovery_bytes: number,
    explicit_null: boolean): unknown;
  export function clientProgramConstructInstalledUpdateTextRequest(identity_field: string, field: string,
    target: string, text: string, request_domain: string, boundary_cid: string, max_body_bytes: number,
    max_request_bytes: number, max_request_cid_preimage_bytes: number, explicit_null: boolean): unknown;
  export function clientProgramInstalledEffectOperationStagedExtentPrepare(initial: unknown, maximum: unknown):
    unknown;
  type GcsDeleteRecipe = Parameters<typeof import('../../adapters/connectors/gcs/host/gcs-delete-recipe.mjs').gcsDeleteRecipe>[0]['moon'];
  export const clientProgramInstalledTargetOnlyRecipeCapacities: GcsDeleteRecipe['clientProgramInstalledTargetOnlyRecipeCapacities'];
  export const clientProgramInstalledEffectOperationExtentFromCapacityPrepare: GcsDeleteRecipe['clientProgramInstalledEffectOperationExtentFromCapacityPrepare'];
  export const clientProgramInstalledEffectHostInputCaptureRecipeExtentPrepare: GcsDeleteRecipe['clientProgramInstalledEffectHostInputCaptureRecipeExtentPrepare'];
  export function clientProgramInstalledEffectManagedHostOpen(owner: unknown, bound: unknown, sources: unknown):
    unknown;
  export function clientProgramInstalledSourceRetainedConstructionCapacity(original: unknown): unknown;
  export function clientProgramComposeInstalledSourceConstructionCapacity(original: unknown, providers:
    unknown): unknown;
  export function clientProgramInstalledSourceConstructionCapacity(retained_nodes: bigint, retained_text_bytes:
    bigint, retained_wire_bytes: bigint, workspace_nodes: bigint, workspace_text_bytes: bigint,
    workspace_wire_bytes: bigint): unknown;
  export function clientProgramInstalledSourceReaderPolicy(): number[];
  export function clientProgramKeyedDirectAcquisitionCoordinates(acquisition: unknown): [number, number, number]
    | undefined;
  export function clientProgramSelectSingleKeyedAcquisition(prepared: unknown): unknown;
  export function clientProgramKeyedLeftReadRows(left: unknown): number | undefined;
  export function clientProgramKeyedCaptureLeftRead(acquisition: unknown, source: unknown): unknown;
  export function clientProgramRowReferenceIssuer(validate_resource: (_arg0: string, _arg1: string) => boolean,
    validate_content: (_arg0: string | undefined, _arg1: string) => boolean, authorize: (_arg0: string) =>
    boolean): unknown;
  export function clientProgramKintoneDeletePreviewMatches(view: unknown, mapping: unknown, target: unknown):
    boolean;
  export function clientProgramKintoneDeletePreviewBefore(view: unknown): string;
  export function clientProgramKintoneDeletePreviewVersionCid(view: unknown): string;
  export function clientProgramKintoneDeletePreviewIdentity(view: unknown): string;
  export function clientProgramKintonePrepareDeletePreview(mapping: unknown, target: unknown, values: unknown,
    limits: unknown): unknown;
  export function clientProgramKintonePrepareDeleteMapping(original: unknown, resource: string, approval:
    string, limits: unknown): unknown;
  export function clientProgramKintoneOriginalRecordTarget(page: unknown, index: number, max_identity_bytes:
    number): unknown;
  export function clientProgramKintoneMutationLimits(max_records: number, max_identity_bytes: number,
    max_comparison_work: number, max_output_bytes: number, max_output_nodes: number, max_output_depth: number):
    unknown;
  export function clientProgramKintoneProjectRecordPage(bytes: Uint8Array, catalog: unknown, names: unknown,
    limits: unknown): unknown;
  export function clientProgramKintoneDeclareRecords(catalog: unknown, settings: unknown, names: unknown,
    connector: string, revision: string, resource: string, values: unknown, declaration: unknown): unknown;
  export function clientProgramKintoneProjectForm(body: Uint8Array, app: string, limits: unknown): unknown;
  export function clientProgramKintoneDeclarationLimits(max_bytes: number, max_nodes: number, max_depth: number,
    max_views: number, max_fields: number): unknown;
  export function clientProgramKintoneValueLimits(max_columns: number, max_name_bytes: number, max_nodes:
    number, max_depth: number, max_text_bytes: number): unknown;
  export function clientProgramKintonePageLimits(max_bytes: number, max_nodes: number, max_depth: number,
    max_rows: number, max_columns: number, max_cells: number, max_table_rows: number): unknown;
  export function clientProgramKintoneFormLimits(max_bytes: number, max_nodes: number, max_depth: number,
    max_fields: number, max_name_units: number): unknown;
  export function clientProgramCompleteInferOriginalJournalInvalidation(active: unknown, scope: unknown, port:
    unknown, receipt: unknown, reference: unknown, park: unknown, request: unknown): unknown;
  export function clientProgramInstalledPreparationPayloadSevered(value: unknown, request: unknown): boolean;
  export function clientProgramAbortRequestPreparation(parent: unknown): unknown;
  export function clientProgramReserveRequestSnapshot(parent: unknown, input: unknown, units: bigint, values:
    bigint): unknown;
  export function clientProgramBeginRequestPreparation(initial: unknown, input: unknown, policy: unknown):
    unknown;
  export function clientProgramAcquisitionCount(prepared: unknown): number;
  export function clientProgramResourceReferenceIssuer(validate: (_arg0: string, _arg1: string) => boolean,
    authorize: (_arg0: string) => boolean): unknown;
  export function clientProgramRowSourceRestoreRelationDeclaration(connector_id: string, connector_registration:
    string, connector_version: string, views_json: string, expected_catalog_cid: string | undefined): unknown;
  export function clientProgramEffectCompilationCompiledPlanWire(value: unknown): string;
  export function clientProgramEffectCompilationIssueCode(outcome: unknown): string | undefined;
  export function clientProgramCompileLocalEffects(prepared: unknown): unknown;
  export function clientProgramOpenSourceFreeLocalEffectHost(prepared: unknown, installed_contracts: unknown,
    values_body: string, fixed_ms: bigint, per_row_ms: bigint, per_wire_byte_ms: bigint, per_pair_ms: bigint,
    fragment_body: string | undefined, ordered_body: string | undefined): unknown;
  export function clientProgramEffectMemberDescriptor(value: unknown, stage_index: number, effect_id: string,
    max_work: number): unknown;
  export function clientProgramEffectRequestIdentity(prepared: unknown, authority_scope_cid: string,
    caller_request_id: string, caller_input_intent_cid: string): unknown;
  export function clientProgramEffectDefinitionCid(value: unknown): string;
  export function clientProgramEffectPreparationReady(outcome: unknown): unknown;
  export function clientProgramPrepareEffectComputationWithParameters(document: string, format: string,
    environment: unknown, parameters: string | undefined, evidence: unknown): unknown;
  export function clientProgramQueryRequirementOutputContractCid(requirement: unknown): string;
  export function clientProgramQueryRequirementInputContractCid(requirement: unknown): string;
  export function clientProgramQueryRequirementCid(requirement: unknown): string;
  export function clientProgramKeyedAcquisitionSourceEvidenceFacts(acquisition: unknown): unknown;
  export function clientProgramCompileLocalTasks(prepared: unknown): unknown;
  export function clientProgramCompileLocalValues(prepared: unknown): unknown;
  export function clientProgramSourceFreeInputIntentCid(): string;
  export function clientProgramRequestIdentity(prepared: unknown, authority_scope_cid: string,
    caller_request_id: string, caller_input_intent_cid: string): unknown;
  export function clientProgramTaskCount(compiled: unknown): number;
  export function clientProgramEffectPreparationIssueCode(outcome: unknown): string | undefined;
  export function clientProgramPreparationIssue(outcome: unknown): unknown;
  export function clientProgramPrepareEffectFreeWithParameters(document: string, format: string, environment:
    unknown, parameters: string | undefined): unknown;
  export function clientProgramCheckEnvironmentWithGraphProfile(body: string, evidence_bundle_cid: string,
    text_time: boolean, veca: boolean, rela: boolean, sga: boolean, tea: boolean, calendar: boolean, text_rank:
    boolean, numeric_profile_cid: string, graph_law_cid: string): unknown;
  export function clientProgramSerializationCapacityBytes(capacity: unknown): [bigint, bigint];
  export function clientProgramInstalledSerializationOutputCeilings(): Readonly<{_0: number; _1: number}>;
  type SerializationOccurrence = Readonly<{_0: number; _1: number}>;
  export function clientProgramSerializationOccurrences(owner: unknown): SerializationOccurrence[];
  export function clientProgramEffectSerializationOccurrences(owner: unknown): SerializationOccurrence[];
  export function clientProgramIdentifyQueryCapturedSourceRelation(source: unknown, requirement: unknown):
    unknown;
  export function clientProgramExportQuerySourceOriginalRead(read: unknown, requirement: unknown): unknown;
  export function clientProgramCloseSourceCapture(value: unknown, quantum: number | undefined): boolean;
  export function clientProgramSourceCaptureSource(value: unknown): unknown;
  export function clientProgramRestoreSourceCapture(requirement: unknown, saved_requirement_cid: string,
    expected_binding: string, saved_binding: string, descriptor: string, rows: unknown, ledger: unknown,
    capacity: unknown, custody_available: () => boolean, reference_issuer: unknown, original_input: [string,
    string, unknown] | undefined): unknown;
  export function clientProgramSourceCaptureExportDescriptor(value: unknown): string;
  export function clientProgramSourceCaptureExportBinding(value: unknown): string;
  export function clientProgramSourceCaptureExportRequirement(value: unknown): string;
  export function clientProgramSourceCaptureOriginalRead(value: unknown): unknown;

  type HubSpotInstallation = import('../../adapters/connectors/hubspot/host/installed-hubspot-source.mjs').HubSpotReadCapacityMethods;
  type TargetSelection = Required<import('../../adapters/host-node/update-target-original-shape.mjs').UpdateTargetRuntime>;
  type EffectRecovery = Required<Parameters<typeof import('../../adapters/host-node/effect-capture-resources.mjs').prepareEffectCaptureResources>[0]['moon']>;
  type PreparationIssue = Required<Parameters<typeof import('../../adapters/host-node/client-program-preparation.mjs').checkedRequestProgramPreparation>[0]>;

  export const clientProgramHubSpotMetadataIdentityCapacity: HubSpotInstallation['clientProgramHubSpotMetadataIdentityCapacity'];
  export const clientProgramHubSpotReadTargetCapacity: HubSpotInstallation['clientProgramHubSpotReadTargetCapacity'];
  export const clientProgramHubSpotReadSequenceBounds: HubSpotInstallation['clientProgramHubSpotReadSequenceBounds'];
  export const clientProgramPreparationBorrowRetirementStarted: EffectRecovery['clientProgramPreparationBorrowRetirementStarted'];
  export const clientProgramPreparationBorrowReturn: EffectRecovery['clientProgramPreparationBorrowReturn'];
  export const clientProgramRequestPreparationIssueCode: PreparationIssue['clientProgramRequestPreparationIssueCode'];
  export function clientProgramEffectCompilationPlanWire(compilation: unknown): string;
  type EffectMaterials = Required<Parameters<typeof import('../../adapters/host-node/installed-update-originals.mjs').installUpdateTargetOriginals>[0]['moon']>;
  export const clientProgramAdmitEffectPreparedOriginal: EffectMaterials['clientProgramAdmitEffectPreparedOriginal'];
  export const clientProgramAdmitEffectRunMaterials: EffectMaterials['clientProgramAdmitEffectRunMaterials'];
  export const clientProgramAdmitEffectRunMaterialsWithCompilation: EffectMaterials['clientProgramAdmitEffectRunMaterialsWithCompilation'];
  export const clientProgramEffectPreparedOriginalCompilation: EffectMaterials['clientProgramEffectPreparedOriginalCompilation'];
  export const clientProgramEffectPreparedOriginalPrepared: EffectMaterials['clientProgramEffectPreparedOriginalPrepared'];
  export const clientProgramEffectRunMaterialsAllowed: EffectMaterials['clientProgramEffectRunMaterialsAllowed'];
  export const clientProgramEffectRunMaterialsCompilation: EffectMaterials['clientProgramEffectRunMaterialsCompilation'];
  export const clientProgramEffectRunMaterialsDefinition: EffectMaterials['clientProgramEffectRunMaterialsDefinition'];
  export const clientProgramEffectRunMaterialsPrepared: EffectMaterials['clientProgramEffectRunMaterialsPrepared'];
  export const clientProgramEffectRunMaterialsTargetSelections: EffectMaterials['clientProgramEffectRunMaterialsTargetSelections'];
  export const clientProgramEffectTableWriteBinding: EffectMaterials['clientProgramEffectTableWriteBinding'];
  export const clientProgramEffectTargetInstallationsDataEqual: EffectMaterials['clientProgramEffectTargetInstallationsDataEqual'];
  export const clientProgramIssueEffectPreparedOriginal: EffectMaterials['clientProgramIssueEffectPreparedOriginal'];
  export const clientProgramIssuePreparedEffectRunMaterials: EffectMaterials['clientProgramIssuePreparedEffectRunMaterials'];
  export const clientProgramInstalledEffectCapturePreparedAvailable: EffectRecovery['clientProgramInstalledEffectCapturePreparedAvailable'];
  export const clientProgramPrepareInstalledEffectCaptureRecovery: EffectRecovery['clientProgramPrepareInstalledEffectCaptureRecovery'];
  export const clientProgramPrepareRequestHttpJson: EffectRecovery['clientProgramPrepareRequestHttpJson'];
  export const clientProgramRequestPreparationControl: EffectRecovery['clientProgramRequestPreparationControl'];
  export const clientProgramReserveInstalledEffectCaptureDecoded: EffectRecovery['clientProgramReserveInstalledEffectCaptureDecoded'];
  export const clientProgramReserveInstalledEffectCaptureEncrypted: EffectRecovery['clientProgramReserveInstalledEffectCaptureEncrypted'];
  export const clientProgramReserveInstalledEffectCaptureEnvelope: EffectRecovery['clientProgramReserveInstalledEffectCaptureEnvelope'];
  export const clientProgramReserveInstalledEffectCaptureRecovery: EffectRecovery['clientProgramReserveInstalledEffectCaptureRecovery'];
  export const clientProgramReserveRequestHttpInput: EffectRecovery['clientProgramReserveRequestHttpInput'];
  export const clientProgramRetireInstalledEffectCaptureRecovery: EffectRecovery['clientProgramRetireInstalledEffectCaptureRecovery'];
  export const clientProgramEffectTargetSelectionOriginal: TargetSelection['clientProgramEffectTargetSelectionOriginal'];
  export const clientProgramEffectTargetSelectionMatchesPrepared: TargetSelection['clientProgramEffectTargetSelectionMatchesPrepared'];
  export const clientProgramEffectTargetSelectionWire: TargetSelection['clientProgramEffectTargetSelectionWire'];
  export const clientProgramEffectTargetSelectionCurrent: TargetSelection['clientProgramEffectTargetSelectionCurrent'];
  export const clientProgramEffectTargetSelectionCurrentData: TargetSelection['clientProgramEffectTargetSelectionCurrentData'];
  export const clientProgramEffectTargetSelectionMatchesRun: TargetSelection['clientProgramEffectTargetSelectionMatchesRun'];
  export const clientProgramEffectTargetSelectionMembersCurrent: TargetSelection['clientProgramEffectTargetSelectionMembersCurrent'];
  export const clientProgramIssueEffectTargetInstallation: TargetSelection['clientProgramIssueEffectTargetInstallation'];
  export const clientProgramIssueEffectTargetInstallationData: TargetSelection['clientProgramIssueEffectTargetInstallationData'];
  export const clientProgramEffectTargetOriginalDataEqual: TargetSelection['clientProgramEffectTargetOriginalDataEqual'];
  export const clientProgramEffectTargetInstallationsShape: TargetSelection['clientProgramEffectTargetInstallationsShape'];
  export const clientProgramEffectTargetPreparedOriginalShape: TargetSelection['clientProgramEffectTargetPreparedOriginalShape'];
  export const clientProgramEffectTargetRunOriginalShape: TargetSelection['clientProgramEffectTargetRunOriginalShape'];
  export const clientProgramEffectTargetRunSelectionCid: TargetSelection['clientProgramEffectTargetRunSelectionCid'];
  export const clientProgramEffectTargetSelectionCid: TargetSelection['clientProgramEffectTargetSelectionCid'];
  export const clientProgramEffectTargetSelectionDataCid: TargetSelection['clientProgramEffectTargetSelectionDataCid'];

}

declare module '*_build/js/release/build/connectors/slack/host_node/host_node.js' {
  export function slackStartListRead(resource: string, maxPages: number, maxRows: number, pageSize: number): unknown;
  export const slackReadListPage: import('../../adapters/connectors/slack/site/slack-source-read.mjs').SlackListPageAdmission;
  export function slackListPageRowCount(page: unknown): number;
  export function slackListRowsWire(page: unknown, names: readonly string[], maxBytes: number,
    maxNodes: number, maxDepth: number): unknown;
  export function slackListColumnNames(resource: string): unknown;
  export function slackListRelationFactsWire(resource: string): unknown;
  export function slackListSchemaWire(resource: string, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
}

declare module '*_build/js/release/build/connectors/github/host_node/host_node.js' {
  export function githubRequestHeadersJson(): string;
  export function githubResponseHeadersJson(): string;
  export function githubClassifyFailureJson(status: number, names: string[], values: string[]): string;
  export function githubRateLimitBasisJson(names: string[], values: string[]): string;
  export function githubAddCommentRequestJson(subject: string, body: string): string;
  export function githubFinalizeCommentRequestJson(origin: string, subjectId: string,
    body: string, requestTag: string): string;
  export function githubCommentRequestCid(origin: string, body: string): string | undefined;
  export function githubCommentExchangeJson(origin: string, create: boolean): string;
  export function githubCommentSubjectRequestJson(subject: string): string;
  export function githubCommentSubjectExchangeJson(accepted: boolean, status: number, names: string[], values: string[],
    body: Uint8Array, maxBytes: number, maxNodes: number, maxDepth: number,
    subject: string, nodeId: string, databaseId: number, nameWithOwner: string): string;
  export function githubCommentEffectOutcomeJson(status: number, names: string[], values: string[], body: Uint8Array,
    maxBytes: number, maxNodes: number, maxDepth: number, subject: string, headersObserved: boolean): string;
}

declare module '*_build/js/release/build/connectors/gcs/host_node/host_node.js' {
  type EffectSite = import('../../adapters/connectors/gcs/host/installed-gcs-site.mjs').GcsInstalledSiteFieldValidator;
  type Installation = NonNullable<Parameters<typeof import('../../adapters/connectors/gcs/host/installed-gcs-source.mjs').loadInstalledGcsSource>[1]['providerMoon']>;
  type ObjectMutation = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').prepareOwnedGcsObjectDelete>[0]['moon'];
  type ObjectBinding = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').prepareGcsObjectBinding>[0];
  type ObjectMetadata = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').admitGcsObjectMetadata>[0];
  type Upload = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-upload-request.mjs').prepareOwnedGcsMultipartUpload>[0]['moon'];
  type UploadTarget = Required<Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-upload-request.mjs').admitGcsUploadTargetObservation>[0]>;
  type Compose = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-compose-request.mjs').prepareOwnedGcsComposition>[0]['moon'];
  type ComposeBinding = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-compose-request.mjs').prepareGcsComposeBinding>[0];
  type RawMetadata = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').projectGcsObjectMetadata>[0];
  type ReadUpload = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-upload-request.mjs').readGcsUploadTarget>[0]['moon'];

  export const gcsInstalledSiteTextFieldValid: EffectSite['gcsInstalledSiteTextFieldValid'];
  export const gcsCollectionCheckBinding: Installation['gcsCollectionCheckBinding'];
  export const gcsCollectionResourceJson: Installation['gcsCollectionResourceJson'];
  export const gcsCollectionIdentityCid: Installation['gcsCollectionIdentityCid'];
  export const gcsCollectionIdentityJson: Installation['gcsCollectionIdentityJson'];
  export const gcsCollectionBinding: Installation['gcsCollectionBinding'];
  export const gcsCollectionFailureCode: Installation['gcsCollectionFailureCode'];
  export const gcsComposeResponseProjection: Compose['gcsComposeResponseProjection'];
  export const gcsComposeResponseMatches: Compose['gcsComposeResponseMatches'];
  export const gcsComposeRecheck: Compose['gcsComposeRecheck'];
  export const gcsComposeBody: Compose['gcsComposeBody'];
  export const gcsComposeProjection: Compose['gcsComposeProjection'];
  export const gcsComposePrepare: Compose['gcsComposePrepare'];
  export const gcsComposeBinding: ComposeBinding['gcsComposeBinding'];
  export const gcsComposeFailureCode: Compose['gcsComposeFailureCode'];
  export const gcsContentMetadataFailureCode: Installation['gcsContentMetadataFailureCode'];
  export const gcsContentMetadataJson: Installation['gcsContentMetadataJson'];
  export const gcsObjectTimestamp: Installation['gcsObjectTimestamp'];
  export const gcsObjectRecheck: ObjectMutation['gcsObjectRecheck'];
  export const gcsObjectRequestChanges: ObjectMutation['gcsObjectRequestChanges'];
  export const gcsObjectDeleteEffectTarget: ObjectMutation['gcsObjectDeleteEffectTarget'];
  export const gcsObjectRequestBody: ObjectMutation['gcsObjectRequestBody'];
  export const gcsObjectPatchEffectTarget: ObjectMutation['gcsObjectPatchEffectTarget'];
  export const gcsObjectRequestProjection: ObjectMutation['gcsObjectRequestProjection'];
  export const gcsObjectPrepareDelete: ObjectMutation['gcsObjectPrepareDelete'];
  export const gcsObjectCheckPatchInput: ObjectMutation['gcsObjectCheckPatchInput'];
  export const gcsObjectPrepareEffectPatch: ObjectMutation['gcsObjectPrepareEffectPatch'];
  export const gcsObjectPreparePatch: ObjectMutation['gcsObjectPreparePatch'];
  export const gcsObjectMutationBinding: ObjectBinding['gcsObjectMutationBinding'];
  export const gcsObjectListingPrefix: Installation['gcsObjectListingPrefix'];
  export const gcsObjectMetadataPageRowJson: Installation['gcsObjectMetadataPageRowJson'];
  export const gcsObjectMetadataPageNextToken: Installation['gcsObjectMetadataPageNextToken'];
  export const gcsObjectMetadataPageCount: Installation['gcsObjectMetadataPageCount'];
  export const gcsObjectMetadataPage: Installation['gcsObjectMetadataPage'];
  export const gcsObjectMetadataJson: RawMetadata['gcsObjectMetadataJson'];
  export const gcsObjectMetadata: ObjectMetadata['gcsObjectMetadata'];
  export const gcsObjectTargetObservation: ObjectMutation['gcsObjectTargetObservation'];
  export const gcsObjectTargetVersionCid: Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').registeredGcsDeleteHttp>[0]['moon']['gcsObjectTargetVersionCid'];
  export const gcsObjectRestoreDeleteRecovery: Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-object-request.mjs').registeredGcsDeleteHttp>[0]['moon']['gcsObjectRestoreDeleteRecovery'];
  export const gcsDeleteConstructionCapacity: Parameters<typeof import('../../adapters/connectors/gcs/host/gcs-delete-recipe.mjs').gcsDeleteRecipe>[0]['providerMoon']['gcsDeleteConstructionCapacity'];
  export const gcsObjectMetadataMaxBytes: ObjectMutation['gcsObjectMetadataMaxBytes'];
  export const gcsObjectMetadataPath: ObjectMutation['gcsObjectMetadataPath'];
  export function gcsObjectMutationMappingJson(binding: unknown, declared_wire: string, connector_id: string,
    max_bytes: number, max_nodes: number, max_depth: number): unknown;
  export const gcsObjectMutationKind: ObjectMutation['gcsObjectMutationKind'];
  export const gcsObjectFailureCode: Installation['gcsObjectFailureCode'];
  export const gcsObjectResponseProjection: ObjectMutation['gcsObjectResponseProjection'];
  export const gcsObjectResponseMatches: ObjectMutation['gcsObjectResponseMatches'];
  export const gcsObjectRestoreMutationValue: ObjectMutation['gcsObjectRestoreMutationValue'];
  export const gcsCollectionIssueReference: Installation['gcsCollectionIssueReference'];
  export const gcsCollectionReferenceFailureCode: Installation['gcsCollectionReferenceFailureCode'];
  export const gcsUploadMappingJson: Installation['gcsUploadMappingJson'];
  export const gcsUploadCatalogJson: Installation['gcsUploadCatalogJson'];
  export const gcsUploadCommandJson: Installation['gcsUploadCommandJson'];
  export const gcsUploadDeclarationFailureCode: Installation['gcsUploadDeclarationFailureCode'];
  export const gcsUploadResponseProjection: Upload['gcsUploadResponseProjection'];
  export const gcsUploadResponseMatches: Upload['gcsUploadResponseMatches'];
  export const gcsUploadRecheck: Upload['gcsUploadRecheck'];
  export const gcsUploadProjection: Upload['gcsUploadProjection'];
  export const gcsUploadBody: Upload['gcsUploadBody'];
  export const gcsUploadPrepareMultipart: Upload['gcsUploadPrepareMultipart'];
  export const gcsUploadTargetObservation: UploadTarget['gcsUploadTargetObservation'];
  export const gcsUploadObservation: UploadTarget['gcsUploadObservation'];
  export const gcsUploadMetadataMaxBytes: ReadUpload['gcsUploadMetadataMaxBytes'];
  export const gcsUploadMetadataPath: ReadUpload['gcsUploadMetadataPath'];
  export const gcsUploadBinding: Installation['gcsUploadBinding'];
  export const gcsUploadFailureCode: Installation['gcsUploadFailureCode'];
}

declare module '*_build/js/release/build/connectors/hubspot/host_node/host_node.js' {
  type Installation = Parameters<typeof import('../../adapters/connectors/hubspot/host/installed-hubspot-source.mjs').loadInstalledHubSpotSource>[1]['providerMoon'];
  type TargetRead = Parameters<typeof import('../../adapters/connectors/hubspot/site/hubspot-target-read.mjs').readHubSpotRecordTargets>[0]['moon'];
  type RecordWrite = Parameters<typeof import('../../adapters/connectors/hubspot/site/hubspot-record-write.mjs').sendRawHubSpotRecordBatch>[0]['moon'];
  type WriteObservation = Parameters<typeof import('../../adapters/connectors/hubspot/site/hubspot-record-write.mjs').projectHubSpotRecordWriteObservation>[0]['moon'];

  type ObjectRead = Parameters<typeof import('../../adapters/connectors/hubspot/site/hubspot-object-read.mjs').readHubSpotObjects>[0]['moon'];
  type EffectHttp = import('../../adapters/connectors/hubspot/host/hubspot-update-observations.mjs').HubSpotEffectHttpRead;
  type Account = import('../../adapters/connectors/hubspot/site/hubspot-account-read.mjs').HubSpotAccountRuntime;

  export const hubspotProjectBoundAccountIdentity: Account['hubspotProjectBoundAccountIdentity'];
  export const hubspotValidateAccountObservation: Account['hubspotValidateAccountObservation'];
  export const hubspotRunAccountObservation: Account['hubspotRunAccountObservation'];
  export const hubspotRequireInstalledAccountIdentity: Installation['hubspotRequireInstalledAccountIdentity'];
  export function hubspotPrepareExecutionWriteBody(value: unknown, current: unknown, bytes: Uint8Array,
    max_properties: number, max_input_bytes: number, max_nodes: number, max_depth: number, max_fields: number,
    max_name_bytes: number, max_value_nodes: number, max_value_text_bytes: number, max_comparison_work: number,
    max_output_bytes: number, max_output_nodes: number, max_output_depth: number): unknown;
  export function hubspotRecheckExecutionMapping(value: unknown, current: unknown, max_properties: number):
    unknown;
  export function hubspotExecutionMappingFields(value: unknown): string[];
  export function hubspotExecutionMappingBody(value: unknown): string;
  export function hubspotExecutionMappingCid(value: unknown): string;
  export function hubspotExecutionMappingRef(value: unknown): string;
  export function hubspotPrepareExecutionMapping(catalog: unknown, connector_id: string, manifest_cid: string,
    resource: string, kind: number, key: string, fields: unknown, sources: unknown, max_properties: number,
    max_fields: number, max_name_bytes: number, max_bytes: number, max_nodes: number, max_depth: number):
    unknown;
  export function hubspotMappingSource(target: string, field: string, null_behavior: string): unknown;
  export const hubspotObjectPageProgress: ObjectRead['hubspotObjectPageProgress'];
  export const hubspotObjectPageRowsWire: ObjectRead['hubspotObjectPageRowsWire'];
  export const hubspotProjectObjectPage: ObjectRead['hubspotProjectObjectPage'];
  export const hubspotPropertyCatalogObjectType: ObjectRead['hubspotPropertyCatalogObjectType'];
  export const hubspotRecheckPropertyCatalog: ObjectRead['hubspotRecheckPropertyCatalog'];
  export const hubspotOpenManagedHttpRead: Installation['hubspotOpenManagedHttpRead'];
  export const hubspotManagedHttpReadCurrent: Installation['hubspotManagedHttpReadCurrent'];
  export const hubspotManagedHttpCapacity: Installation['hubspotManagedHttpCapacity'];
  export const hubspotProjectManagedHttpResponse: Installation['hubspotProjectManagedHttpResponse'];
  export const hubspotRequireHttpReadStatus: EffectHttp['hubspotRequireHttpReadStatus'];
  export const hubspotRunManagedHttpRead: Installation['hubspotRunManagedHttpRead'];
  export const hubspotRetireManagedHttpRead: Installation['hubspotRetireManagedHttpRead'];
  export const hubspotHttpAccountRequest: EffectHttp['hubspotHttpAccountRequest'];
  export const hubspotHttpPropertiesRequest: EffectHttp['hubspotHttpPropertiesRequest'];
  export const hubspotHttpTargetRequest: EffectHttp['hubspotHttpTargetRequest'];
  export const hubspotHttpEffectReadUsesTargetGate: EffectHttp['hubspotHttpEffectReadUsesTargetGate'];
  export const hubspotOpenPropertyHttpRead: EffectHttp['hubspotOpenPropertyHttpRead'];
  export const hubspotPreparePropertyHttpRead: EffectHttp['hubspotPreparePropertyHttpRead'];
  export const hubspotConsumePropertyHttpRead: EffectHttp['hubspotConsumePropertyHttpRead'];
  export const hubspotRetirePropertyHttpRead: EffectHttp['hubspotRetirePropertyHttpRead'];
  export const hubspotRunHttpDescription: EffectHttp['hubspotRunHttpDescription'];
  export const hubspotRunHttpTargets: EffectHttp['hubspotRunHttpTargets'];
  export const hubspotProjectProperties: Installation['hubspotProjectProperties'];
  export const hubspotObjectRelationFactsWire: Installation['hubspotObjectRelationFactsWire'];
  export const hubspotPropertyCatalogNames: Installation['hubspotPropertyCatalogNames'];
  export const hubspotObjectSchemaWire: Installation['hubspotObjectSchemaWire'];
  export function hubspotRecheckRecordRead(original: unknown, current: unknown, max_properties: number,
    max_comparison_work: number): unknown;
  export function hubspotRecordReadWire(observation: unknown): string;
  export const hubspotProjectRecordRead: TargetRead['hubspotProjectRecordRead'];
  export const hubspotRecheckRecordReadRequest: TargetRead['hubspotRecheckRecordReadRequest'];
  export const hubspotRecordReadObjectType: TargetRead['hubspotRecordReadObjectType'];
  export const hubspotRecordReadBody: TargetRead['hubspotRecordReadBody'];
  export function hubspotPrepareRecordRead(catalog: unknown, targets: unknown, names: unknown, max_rows: number,
    max_properties: number, max_columns: number, max_request_bytes: number, max_request_nodes: number,
    max_request_depth: number): unknown;
  export const hubspotRecheckRecordBatch: RecordWrite['hubspotRecheckRecordBatch'];
  export const hubspotRecordBatchCount: RecordWrite['hubspotRecordBatchCount'];
  export const hubspotRecordBatchEndpoint: RecordWrite['hubspotRecordBatchEndpoint'];
  export const hubspotRecordBatchObjectType: RecordWrite['hubspotRecordBatchObjectType'];
  export const hubspotRecordBatchBody: RecordWrite['hubspotRecordBatchBody'];
  export function hubspotPrepareRecordBatch(catalog: unknown, kind: number, key: string, inputs: unknown,
    max_rows: number, max_properties: number, max_trace_bytes: number, max_body_bytes: number, max_body_nodes:
    number, max_body_depth: number): unknown;
  export function hubspotTargetedRecordWriteInput(body: unknown, target: unknown, trace_id: string): unknown;
  export function hubspotCreateRecordWriteInput(body: unknown, trace_id: string): unknown;
  export function hubspotPrepareRecordTarget(catalog: unknown, key: string, bytes: Uint8Array, max_input_bytes:
    number, max_nodes: number, max_depth: number, max_fields: number, max_name_bytes: number, max_value_nodes:
    number, max_value_text_bytes: number, max_comparison_work: number, max_output_bytes: number,
    max_output_nodes: number, max_output_depth: number): unknown;
  export function hubspotRecordBatchInputTargetJson(request: unknown, index: number): string | undefined;
  export function hubspotRecordBatchInputValueJson(request: unknown, index: number): string | undefined;
  export function hubspotRecordBatchMarkerFields(request: unknown): unknown;
  export function hubspotPrepareMarkedRecordBatch(catalog: unknown, kind: number, key: string, inputs: unknown,
    marker: unknown, max_rows: number, max_properties: number, max_trace_bytes: number, max_body_bytes: number,
    max_body_nodes: number, max_body_depth: number): unknown;
  export function hubspotPrepareRecordRequestMarker(catalog: unknown, property: string, request_id: string,
    max_input_bytes: number, max_nodes: number, max_depth: number, max_fields: number, max_name_bytes: number,
    max_value_nodes: number, max_value_text_bytes: number, max_comparison_work: number, max_output_bytes:
    number, max_output_nodes: number, max_output_depth: number): unknown;
  export function hubspotRecordWriteResponseSha256(response: unknown): string;
  export function hubspotRecordWriteResponseRows(response: unknown): unknown;
  export const hubspotProjectRecordWriteSuccess: WriteObservation['hubspotProjectRecordWriteSuccess'];
  export function hubspotRecheckWriteBody(body: unknown, current: unknown, max_properties: number): unknown;
  export function hubspotWriteBodyPropertyNames(body: unknown): string[];
  export function hubspotWriteBodyValueJson(body: unknown): string;
  export function hubspotWriteBodyPropertiesJson(body: unknown): string;
  export function hubspotPrepareWriteBody(catalog: unknown, names: unknown, bytes: Uint8Array, max_input_bytes:
    number, max_nodes: number, max_depth: number, max_fields: number, max_name_bytes: number, max_value_nodes:
    number, max_value_text_bytes: number, max_comparison_work: number, max_output_bytes: number,
    max_output_nodes: number, max_output_depth: number): unknown;
}

declare module '*_build/js/release/build/connectors/duckdb/conformance/conformance.js' {
  export function strategyFixtureCapturedRetainedSubset(prepared: unknown, source: unknown, registry: string,
    values: string, fragment: string, work: number, workspace: number): object | undefined;
  export function strategyFixtureSourceFreeRetainedSubset(prepared: unknown, registry: string, values: string,
    fragment: string, work: number, workspace: number): object | undefined;
  export function strategyFixtureConfiguredTaskStepCount(setup: object, task: number): number | undefined;
  export function strategyFixtureManagedFilterArithmetic(issue: unknown, step: number): boolean;
  export function strategyFixtureRetainedCapturedFilterArithmetic(issue: unknown): boolean;
  export function strategyFixtureRetainedChainFilterArithmetic(issue: unknown): boolean;
  export function strategyFixtureRetainedInputLimit(issue: unknown): boolean;
  export function strategyFixtureRetainedRowLimit(issue: unknown): boolean;
}
