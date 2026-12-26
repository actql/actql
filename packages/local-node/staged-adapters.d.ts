// The Local package stages its adapter graph after the TypeScript emit.
// Resolve the corresponding authored adapter types independently of that
// staging directory. The shipped entry points still load the staged JS.
declare module '*/adapters/host-node/model-http/normal-http-chat.mjs' {
  export const createHttpChatProvider: typeof import('../provider-http/_internal/normal-http-chat.mjs').createHttpChatProvider;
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

declare module '*/adapters/host-node/configured-https-host.mjs' {
  export const bindConfiguredHttpsHost: typeof import('../../adapters/host-node/configured-https-host.mjs').bindConfiguredHttpsHost;
}

// Repository tests use the compiler's qualified output path before staging.
declare module '*_build/js/release/build/client_values_host_abi/client_values_host_abi.js' {
  // Checkout tests use the linked module directly before component staging.
  type Representation = Parameters<typeof import('../../adapters/store-local/managed-physical-representation.mjs').managedPhysicalRepresentation>[5];
  type SnapshotFrames = Parameters<typeof import('../../adapters/local-node/carrier-snapshot.mjs').prepareLocalRelationSnapshot>[4];
  type FailureProgress = Parameters<typeof import('../../adapters/host-common/managed-failure.mjs').beginManagedFailureProgress>[0];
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

  export function instantiate(inputs: Readonly<{hashSeed: number}>): Readonly<{
    clientValuesHostRenderStaticExplanation(wire: string, locale: string): unknown;
    clientValuesHostWatchExplorerSignals(register: (signal: 'SIGINT' | 'SIGTERM', received: () => void) => void,
      close: () => Promise<void>, failed: () => void): void;
  }>;
}

declare module '*_build/js/release/build/connectors/github/host_node/host_node.js' {
  export function githubRequestHeadersJson(): string;
  export function githubResponseHeadersJson(): string;
  export function githubClassifyFailureJson(status: number, names: string[], values: string[]): string;
  export function githubRateLimitBasisJson(names: string[], values: string[]): string;
}

declare module '*_build/js/release/build/connectors/gcs/host_node/host_node.js' {
  type Upload = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-upload-request.mjs').prepareOwnedGcsMultipartUpload>[0]['moon'];
  type UploadTarget = Required<Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-upload-request.mjs').admitGcsUploadTargetObservation>[0]>;
  type Compose = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-compose-request.mjs').prepareOwnedGcsComposition>[0]['moon'];
  type ComposeBinding = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-compose-request.mjs').prepareGcsComposeBinding>[0];
  type ReadUpload = Parameters<typeof import('../../adapters/connectors/gcs/site/gcs-owned-upload-request.mjs').readGcsUploadTarget>[0]['moon'];

  export function gcsCollectionBinding(project: string, bucket: string, prefix: string, targetRef: string,
    resourceKind: string, catalogCid: string, installationCid: string, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  export function gcsUploadBinding(collection: unknown, commandCid: string, permissions: readonly string[],
    maxBytes: number, maxNodes: number, maxDepth: number, maxEntries: number, maxContentBytes: number,
    maxBodyBytes: number, maxPathBytes: number, maxIdentityBytes: number): unknown;
  export const gcsComposeResponseProjection: Compose['gcsComposeResponseProjection'];
  export const gcsComposeResponseMatches: Compose['gcsComposeResponseMatches'];
  export const gcsComposeRecheck: Compose['gcsComposeRecheck'];
  export const gcsComposeBody: Compose['gcsComposeBody'];
  export const gcsComposeProjection: Compose['gcsComposeProjection'];
  export const gcsComposePrepare: Compose['gcsComposePrepare'];
  export const gcsComposeBinding: ComposeBinding['gcsComposeBinding'];
  export const gcsComposeFailureCode: Compose['gcsComposeFailureCode'];
  export function gcsObjectMutationMappingJson(binding: unknown, declared_wire: string, connector_id: string,
    max_bytes: number, max_nodes: number, max_depth: number): unknown;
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
  export const gcsUploadFailureCode: Upload['gcsUploadFailureCode'];
}

declare module '*_build/js/release/build/connectors/hubspot/host_node/host_node.js' {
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
  export function hubspotProjectProperties(body: Uint8Array, objectType: string, maxBytes: number,
    maxNodes: number, maxDepth: number, maxProperties: number, maxNameUnits: number): unknown;
  export function hubspotObjectRelationFactsWire(): string;
  export function hubspotPropertyCatalogNames(catalog: unknown): readonly string[];
  export function hubspotObjectSchemaWire(catalog: unknown, names: readonly string[], maxColumns: number,
    maxNameUnits: number, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  export function hubspotRecheckRecordRead(original: unknown, current: unknown, max_properties: number,
    max_comparison_work: number): unknown;
  export function hubspotRecordReadWire(observation: unknown): string;
  export function hubspotPrepareRecordRead(catalog: unknown, targets: unknown, names: unknown, max_rows: number,
    max_properties: number, max_columns: number, max_request_bytes: number, max_request_nodes: number,
    max_request_depth: number): unknown;
  export function hubspotRecheckRecordBatch(request: unknown, current: unknown, maxProperties: number): unknown;
  export function hubspotRecordBatchCount(request: unknown): number;
  export function hubspotRecordBatchEndpoint(request: unknown): string;
  export function hubspotRecordBatchObjectType(request: unknown): string;
  export function hubspotRecordBatchBody(request: unknown): string;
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

declare module '*_build/js/release/build/platform_node/local_filesystem/local_filesystem.js' {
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
}
