import {composeInstalledSourceEnvironment, readInstalledSourceEnvironment,
  admitInstalledSourceFinalEnvironment, readInstalledHostEnvironment} from './installed-funded-environment.mjs';
import {captureSourceAliasConstruction} from './source-alias-construction.mjs';
import {localProjectFilesystem} from './local-files-native.mjs';
import {createInstalledHostServices, installedSourceConfigurationReader,
  completeInstalledSourceInitialization, borrowInstalledSourceInitialization,
  retireInstalledSourceInitialization, bindInstalledHostDecider, installedAccountConstruction,
  closeInstalledAccountConstruction} from './installed-host-services.mjs';
import {createAccountConstruction, readAccountOriginal} from './account-construction.mjs';
import {openHostInitializationPreparation, closeHostInitializationPreparation}
  from '../local-node/request-preparation-adapter.mjs';
import {installLocalPreparationRegistry} from './local-preparation-registry.mjs';
import {createLocalResultReadWorkspace} from './local-result-read-workspace.mjs';
import {runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {runtimeField, runtimeIsBoxedSome, runtimeIsError, runtimeIsOk, runtimeIsOkRequired,
  runtimeOptionalField, runtimeTag} from '../host-common/compiler-binding.generated.mjs';
// Private selected-namespace DATA reader. Exporting this pure operation does
// not expose the startup issuer or authenticate a caller-created packet.
export {snapshotInitialControlHostInput} from './initial-control-host-input.mjs';
export {snapshotInitialControlHostInput as readInitialControlHostInput}
  from './initial-control-host-input.mjs';
import {installClientControlHistoryLookup, installClientRunPlan, installClientRunResume,
  installClientRunSample, type ControlHistoryInstallation} from './client-run-plan.mjs';
import {installClientRunExplanation} from './client-run-explanation.mjs';
import {configureInferEvidence} from './infer-evaluation-evidence.mjs';
// One installed Local Host for the current OS user. The Client talks to the
// Host in process; the journal and publication Store own durable physical I/O.
import {snapshotHostCapacityPolicy, snapshotHostLookupExecutionPolicy, snapshotRequestMemory,
  selectInstalledHostEnvironment, selectInstalledLocalMaterializationEnvironment, localFilesLookupExecutionPolicy, localResourceLookupExecutionPolicy, localResourceResultReadLimits} from './installed-host-policy.mjs';
import {createHash, createPublicKey, randomBytes, randomUUID} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import type {InstalledRemoteHostOptions} from '../../packages/local-node/http-host.d.ts';
import type {HostInstallation} from '../../packages/local-node/index.d.ts';
import type {ValuesEpochOptions} from './ordinary-host-journal.mjs';
import type {createClientDispatchSourceAcquisition} from './client-dispatch-source-acquisition.mjs';
import type {CapturedTaskJournalVisit, prepareOrdinarySourceManagedInstallation} from './ordinary-source-managed.mjs';
import type {ClientHostOperation, WireClientBodyByOperation, WireConnection, WireResolveItem, WireResolveResult, WireRunRef, WireRunState} from '../../packages/client-wire/index.d.ts';
import {hostResultReadPolicy, hostResultStorePolicy} from './host-result-service-recipe.cjs';
import {mkdir, readFile} from 'node:fs/promises';
import {homedir, userInfo} from 'node:os';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createRequire} from 'node:module';
import {existsSync} from 'node:fs';
import {httpsListenerProgress, isClientSubmitRejection, nodeStartupStateRoot, validClientConnection} from '../../packages/client-wire/index.mjs';
import {createEmbeddedHostRegistry, installedEffectSettlements, installedHostShutdown, managedPreparationRetirementContinuation,
  bindManagedComputeRunObservation, managedComputeUsageReader} from './embedded-local-lifecycle.mjs';
import {installHttpRequestPreparation} from './http-request-preparation.mjs';
import {originalClientRequestJournalFacility} from './client-request-journal-facility.mjs';
// Keep the startup's correspondence check against the original native operations.
export const assertOriginalHostRequestJournalFacilityCurrent =
  originalClientRequestJournalFacility.assertOriginalClientRequestJournalFacilityCurrent;
import {installNodeClientSubmission, issueNodeClientSubmissionEpoch, nodeSubmissionScopeCurrent} from './client-submission.mjs';
import type {NodeValuesSourceSubmissionOriginal, NodeValuesSubmissionOriginal} from './client-submission.mjs';
import {rejectLegacyHostControlRoot} from './host-root-format.mjs';
import {installNodeClientRequestLookup} from './client-request-lookup.mjs';
import {installNodeClientRunAttach, installNodeValuesRunAttach} from './client-run-attach.mjs';
import {bindNodeValuesPublicationInstallation, RunObservationRefusal,
  type CompleteNodeValuesPublication} from './client-values-publication-installation.mjs';
import {prepareCompletedEffectFreeRunPublication} from '../host-common/run-publication-preflight.mjs';
import {bindNodeValuesRunState} from './client-values-run-state.mjs';
import {matchesSettledDispatchExecution} from './client-dispatch-cleanup.mjs';
import {bindJournalSavedRunExplanation, bindJournalSavedRunRead} from './client-saved-run-original.mjs';
import {installNodeValuesCancellation} from './client-values-cancellation.mjs';
import {installOrdinaryValuesRunSubmission, type EffectCaptureLocator} from './ordinary-values-run-submission.mjs';
import {bindCombinedDebugJournal} from './client-combined-debug-journal.mjs';
import {borrowNodeContentFirstWriteRetention} from './client-values-first-write.mjs';
import type {NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import {physicalContentReadWindowBytes} from '../store-local/publication-store-io.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {installNodeEffectCompiler} from './client-effect-compiler.mjs';
import type {EffectDefinitionPreparation, EffectExecutionFacts, EffectResultPolicy} from './client-effect-run.mjs';
import {runCapturedEffectComputation} from './entry.mjs';
import {openAcquiredEffectComputation} from './acquired-effect-computation.mjs';
import {matchesAcquiredEffectRefusal, selectAcquiredEffectSources} from './acquired-effect-sources.mjs';
import {withLocalExecutionPauseHandler} from '../local-node/retained-store.mjs';
import {acquiredEffectContinuation} from './acquired-effect-continuation.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {sourcePreparationPort} from '../../packages/sdk/internal/private-source-preparation.mjs';
import {BOUND_SOURCE_INVENTORY, BOUND_SOURCE_SUBMISSION,
  captureOrdinarySourceOriginals, ordinarySourceDescriptors} from './ordinary-source-binding.mjs';
import {capturedDuckDBConfiguration} from './captured-duckdb-source.mjs';
import {recoverAdmittedEffectRun} from './effect-run-recovery.mjs';
import {prepareEffectCaptureResources} from './effect-capture-resources.mjs';

type ManagedRunRouteInput = Readonly<{
  preparedProgram: object; requestIdentity: object;
  acquisitionCount: number; model?: unknown; serializationCount: number; captureJournal?: CapturedTaskJournalVisit;
}>;
type RetainedQueryInvocation = Parameters<typeof prepareTimedClientInvocation>[0]['retainedInvocation'];
type ManagedRunInvocation = (prepared: object, request: object, artifact: unknown,
  retained: RetainedQueryInvocation) => ReturnType<typeof prepareTimedClientInvocation>;
type ManagedRunProfile = Readonly<{prepareManagedRun?(originals: Readonly<{
  preparedProgram: object; requestIdentity: object; prepareInvocation: ManagedRunInvocation;
  captureJournal?: CapturedTaskJournalVisit;
}>): unknown}>;
type ManagedRunRouteOriginals = Readonly<{
  sourceProfile?: ManagedRunProfile;
  preparation?: Partial<Pick<EmbeddedHostPreparation, 'prepareManagedSourceRun' | 'prepareManagedComputeRun'>>;
  moon: unknown; prepareInvocation: ManagedRunInvocation;
}>;
type HostStartupRuntime = Readonly<{
  clientProgramResultCount(prepared: object): number;
  clientProgramValuesMaxRows(prepared: object): number;
  clientProgramEffectResultCount(prepared: object): number;
  clientPrepareInstalledCompilationManifests?(): unknown;
  clientPrepareInstalledSequenceContracts?(registry: string, values: string, fragment: string, ordered: string): unknown;
}>;
type EffectCaptureOptions = Parameters<typeof prepareEffectCaptureResources>[0];
type EffectCaptureView = Parameters<EffectCaptureOptions['retain']>[0];
type PreparedEffectCapture = EffectPlanRun;
type EffectDefinition = Readonly<{identity: string}>;
type EffectCaptureFrame = {preparationKind: 'effect-capture-recovery'; resources?: EffectCaptureView;
  selecting: boolean; closed: boolean};
type InferOriginalRuntime = Parameters<typeof import('./installed-infer-model-preparation.mjs').sourceFreeModelPreparation>[0];
type PreparationRuntime = Parameters<typeof prepareInstalledEffectManagedPlanRun>[0]['runtime'] &
  EffectCaptureOptions['moon'] & InferOriginalRuntime & Readonly<{
  clientProgramAcquisitionCount(prepared: object): number;
  clientProgramEffectAcquisitionCount(prepared: object): number;
  clientProgramInstalledManagedRunBegin(admission: unknown, prepared: object, request: object): unknown;
  clientProgramInstalledManagedRunCheck(run: unknown, prepared: object, request: object): unknown;
  clientProgramInstalledManagedRunAccounting?(run: unknown): unknown;
  clientProgramInstalledManagedRunRetire(run: unknown): unknown;
  clientProgramInstalledManagedSourceFreeBegin(admission: unknown, prepared: object, request: object, original: unknown): unknown;
  clientProgramInstalledPreparationPayloadSevered(run: unknown, request: unknown): boolean;
  clientProgramMatchesRequestIdentity(prepared: object, request: object): boolean;
  clientProgramNodeManagedRunCleanup(admission: unknown): unknown;
  clientProgramNodeManagedRunPrepare(original: unknown, prepared: object): unknown;
  clientRequestRelation(request: unknown, retained: unknown): number;
  strategyPublicationContractIdentity(contract: unknown): string;
}>;
type ManagedRunContracts = Readonly<{
  initialControl: unknown; values: string; expression: string; ordered: string;
}>;
type InstalledContractArgs = [admission: unknown, values: string, fragment: string | undefined, ordered: string | undefined];
type OriginalQueryRuntime = Parameters<typeof import('./original-query-preparation.mjs').prepareOriginalSourceQuery>[0]['moon'];
type InstalledSequenceAdmission = Parameters<NonNullable<OriginalQueryRuntime['clientProgramPrepareLocalQueryRequirement']>>[3];
type ManagedRequirementsRuntime = PreparationRuntime & HostStartupRuntime & OriginalQueryRuntime & SourceEffectRuntime & CaptureInventoryRuntime & Readonly<{
  clientProgramDirectSourceCoordinates?(prepared: object): unknown;
  clientProgramInstalledEffectManagedPlanRequirements?(plan: unknown): unknown;
  clientProgramInstalledManagedRunRequirements?(prepared: object, declarations: readonly unknown[],
    queryContract: string, evidenceContract: string, transfers: readonly bigint[], executions: readonly bigint[],
    ...contracts: InstalledContractArgs): unknown;
  clientProgramInstalledManagedCaptureRunRequirements?(prepared: object, capacities: readonly unknown[],
    transfers: readonly bigint[], executions: readonly bigint[], ...contracts: InstalledContractArgs): unknown;
  clientProgramPrepareInstalledManagedSourceFreeWithContracts?(prepared: object,
    ...args: [...InstalledContractArgs, retainedOutput: boolean]): unknown;
  clientProgramInstalledManagedRunIssueIsUnsupported?(issue: unknown): boolean;
  clientProgramPreparedInstalledManagedSourceFreeRequirements?(original: unknown): unknown;
  clientProgramInstalledManagedKeyedContentCheckPreparation?(value: unknown, prepared: object): unknown;
  clientProgramInstalledManagedKeyedContentRequirements?(value: unknown): unknown;
  clientSubmittedIntent(wire: string, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientSubmittedIntentCid(intent: unknown): string;
}>;
type SequenceContractOriginal = Readonly<{
  moon: HostStartupRuntime; control: unknown; registry: string; contracts: ManagedRunContracts; admission: InstalledSequenceAdmission;
}>;
type HostStartupInstallation = {
  projectRuntime: HostStartupRuntime; initialControl: unknown;
  managedRunContracts?: ManagedRunContracts; sequenceContractOriginal?: SequenceContractOriginal;
  effectInstallation?: Readonly<{privateEvidenceKey?: Buffer}>;
  mockAccount?: Readonly<{evidenceKey: Readonly<{key: Buffer}>}>;
};
type HostStartupOriginals = Readonly<{
  host: object; installation: object; generation: unknown; supplier: unknown; moduleLifetime: unknown;
}>;
// The retained Host originals are projected only after the existing current
// checks. Direct and query routes borrow the same installed Core namespace.
type RequirementsInstallation = EmbeddedInstallation & Readonly<{projectRuntime: ManagedRequirementsRuntime}>;
type RequirementsOriginals = HostStartupOriginals & Readonly<{installation: RequirementsInstallation}>;
type SourceCapacity = Readonly<{capacity?: unknown; transferBytes?: bigint; executionBytes?: bigint; wholeInput?: boolean}>;
type CaptureAdapter = SourceEffectInstallation & Readonly<{
  admitsSource(ref: string): boolean;
  managedCaptureCapacity(requirement: unknown): SourceCapacity | undefined;
  managedWholeSourceCapacity?(facts: Readonly<{preparedProgram: object; sourceSelection: unknown;
    installedContracts: unknown; serialization?: unknown}>): SourceCapacity | undefined;
}>;
type DirectSourceCoordinates = readonly [stage: number, input: number, task: number, computeTask: number];
type JournalPreparationOriginal = Readonly<{
  root: string; principalId: string; journalDirectory: string; assertCurrent(): void;
}>;
type HostRequest<Operation extends keyof WireClientBodyByOperation> = WireClientBodyByOperation[Operation] &
  Readonly<{principalId: string; signal?: AbortSignal}>;
type RunObservationProjection = Pick<WireRunState, 'status' | 'terminal_error'> & Readonly<{cleanupPending?: boolean}>;
type WaitWork = {pending: boolean; listeners: Set<() => void>};
type SubmissionPort = Parameters<typeof installNodeClientSubmission>[0];
type EmbeddedSubmission = Parameters<SubmissionPort['submit']>[0] & Readonly<{
  preparedProgram: object; updateTargetPreparedOriginal?: Parameters<ReturnType<typeof installUpdateTargetOriginals>['restorePrepared']>[0]; executionProfile?: unknown;
}>;
type DispatchInstallation = Parameters<typeof installNodeValuesClientDispatchOwner>[0];
type AcquireSource = PrepareDispatchAcquisition;
type AcquisitionOccurrence = NonNullable<Parameters<AcquireSource>[2]>;
type AcquisitionReceipt = Awaited<ReturnType<ReturnType<typeof createClientDispatchSourceAcquisition<WireRunRef>>>>;
type InferSource = Awaited<ReturnType<NonNullable<InferRunInstall['prepareAcquisition']>>>;
type PreparedAcquisition = Awaited<ReturnType<AcquireSource>> & InferSource & Readonly<{
  selection?: unknown;
  checkedSource: Readonly<{sourceRef: string}>;
}>;
type SourceAccess = Parameters<AcquireSource>[1];
type DispatchHeldSource = NonNullable<Parameters<ReturnType<typeof installNodeValuesClientDispatchOwner>['start']>[3]>;
type DispatchSourceAdapter = NonNullable<DispatchHeldSource['preparedSources']>[number]['adapter'];
type BoundAcquisitionAdapter = Pick<DispatchSourceAdapter, 'admitsSource' | 'open' | 'retirePreparedSource'> & Readonly<{
  connectorBindings: readonly Readonly<{connectorId: string; bindingCid: string}>[];
  connectorRegistration: string; connectorRevision: string;
  ordinaryRecoveryBinding?: (prepared: PreparedAcquisition) => unknown;
}>;
type SourceInventoryMember = import('./installed-source-inventory.mjs').InventoryMember;
type SourceCheckAccess = NonNullable<Parameters<typeof installNodeClientCheck>[0]['sourceAccesses']>[number];
type InstalledHostSourceAccess = NonNullable<SourceAccess> & SourceCheckAccess;
type InstalledHostSourceMember = SourceInventoryMember & Omit<DispatchSourceAdapter, 'prepareKeyed'> &
  Pick<NonNullable<EffectComputationInput['sourceSelection']>[number]['adapter'], 'open' | 'ledgerCapacity'> &
  Readonly<{
    sourceAccess: InstalledHostSourceAccess;
    sourceReadAccesses?: readonly InstalledHostSourceAccess[];
    prepareKeyed?(input: Omit<Parameters<NonNullable<DispatchSourceAdapter['prepareKeyed']>>[0], 'sourceAccess'> &
      Partial<Pick<Parameters<NonNullable<DispatchSourceAdapter['prepareKeyed']>>[0], 'sourceAccess'>>):
      ReturnType<NonNullable<DispatchSourceAdapter['prepareKeyed']>>;
    verifyKeyedRead?: ContentKeyedSource['adapter']['verifyKeyedRead'];
    retainedCapture: NonNullable<EffectComputationInput['sourceSelection']>[number]['adapter']['retainedCapture'];
    managedCaptureCapacity?: CaptureAdapter['managedCaptureCapacity'];
    prepare(inputs: object): PreparedAcquisition | PromiseLike<PreparedAcquisition>;
    prepareRetained?(inputs: object): unknown;
    prepareRetainedCapture?(inputs: object): unknown;
    managedWholeSourceCapacity?: CaptureAdapter['managedWholeSourceCapacity'];
  }>;
type ProjectContentSource = Awaited<ReturnType<typeof installPreparedProjectLocalFiles>>;
type InstalledHostSourceProfile = Readonly<{
  close(): unknown;
  realizationKey: string;
  environmentWire?: string;
  environmentOriginal?: SourceInventoryMember['environmentOriginal'];
  connectorBindings: NonNullable<SourceInventoryMember['connectorBindings']>;
  queryAliases: SourceInventoryMember['queryAliases'];
  discovery?: InProcessInstall['discovery'];
}> & ManagedRunProfile & Partial<Pick<InstalledMockSourceProfile, 'modelPreparation' | 'prepareManagedMockModelRun'>> &
  Partial<Pick<ProjectContentSource, 'prepareManagedContentRun' | 'managedContentLedger'>> &
  ((InstalledHostSourceMember & {sources?: undefined}) | Readonly<{
    sources: readonly InstalledHostSourceMember[];
    sourceAccess?: undefined;
    readAuthorization?: undefined;
  }>);
type PreparedAcquisitionMember = Readonly<{
  occurrence: AcquisitionOccurrence; prepared: PreparedAcquisition;
  adapter: BoundAcquisitionAdapter; sourceAccess?: SourceAccess;
}>;
type ContentKeyedSource = Parameters<ReturnType<typeof installNodeContentRun>['recoverKeyed']>[0]['keyedSource'];
type SourceRefusal = Readonly<{code?: unknown; cause?: unknown; selection?: Readonly<{status?: string}>}>;
type EffectSelectionRefusal = Readonly<{
  error: unknown;
  selection: Parameters<NonNullable<Parameters<typeof selectAcquiredEffectSources>[0]['onUnsupportedSelection']>>[1];
}>;
type WholeSourceRefusal = Readonly<{cause: Error; sourceRef: string; adapter: unknown}>;
type HostConnectionInput = Readonly<{
  principalId: string; connection: unknown; ref?: Pick<WireRunRef, 'namespaceId' | 'authorityScopeCid'>;
}>;
type ModelResumeCut = 'begin-model-journal-cut' | 'end-model-journal-cut';
type ConfiguredModelContinuation = Awaited<ReturnType<typeof installNodeModelContinuation>>;
type RequestInputRetention = Readonly<{finish(terminal: 'failed' | 'returned'): void}>;
type ContinuationFailure = Readonly<{
  code?: string; message?: string; url?: unknown;
  authorization?: Readonly<{detail?: string; error?: Readonly<{code?: string}>}>;
}> | null | undefined;
type DiagnosticDelivery = ReturnType<typeof createDiagnosticObserver>;
type DiagnosticCheckOutcome = Readonly<{report?: Readonly<{verdict?: string}>}>;
type HostInitialControl = Awaited<ReturnType<typeof beginInitialControlInstallation>>;
type SelectedHostJournal = Awaited<ReturnType<typeof prepareHostJournalInstallation>>;
type OpenCanonicalValuesInstallation = ReturnType<typeof ordinaryHostJournalInstallation>['openCanonicalValuesInstallation'];
type OrdinarySourceInstallation = Awaited<ReturnType<typeof prepareProjectSourceManagedInstallation>>;
type PreloadedSourceInstallation = Exclude<Awaited<ReturnType<typeof prepareSourceManagedInstallation>>,
  OrdinarySourceInstallation>;
// The fixed preload view omits the ordinary-only preparation operations.
// Existing capability tests narrow the same selected view before invocation.
type SourcePreparationInstallation = OrdinarySourceInstallation | (PreloadedSourceInstallation &
  Partial<Record<Exclude<keyof OrdinarySourceInstallation, keyof PreloadedSourceInstallation>, never>>);
type ManagedSourceInstallation = SourcePreparationInstallation;
type ManagedComputeInstallation = SourcePreparationInstallation;
type OrdinarySourceArgs<Method extends keyof OrdinarySourceInstallation> =
  Parameters<Extract<OrdinarySourceInstallation[Method], (...args: never[]) => unknown>>;
type OrdinaryFundedArgs = OrdinarySourceArgs<'fundedPreparation'>;
type OrdinaryStaticEffectArgs = OrdinarySourceArgs<'withOriginalStaticEffectExplanation'>;
type OrdinaryEffectMaterialArgs = OrdinarySourceArgs<'admitEffectMaterials'>;
type OrdinaryModelMaterialArgs = OrdinarySourceArgs<'prepareModelMaterials'>;
type OrdinaryModelBindingArgs = OrdinarySourceArgs<'prepareModelBinding'>;
type EffectPlanOptions = Parameters<typeof prepareInstalledEffectManagedPlanRun<SourcePreparationInstallation, PreparationRuntime>>[0];
type UpdateOriginalInstallation = Parameters<typeof installUpdateTargetOriginals>[0];
type FundedSubmitPreparation = NonNullable<Parameters<typeof installNodeClientProgramPreparation>[0]['getFundedPreparation']>;
type InstalledSubmitPreparation = ReturnType<typeof installNodeClientProgramPreparation<object, OrdinaryFundedArgs[2]>>;
type RestoreSubmitOriginals = Pick<Parameters<typeof installNodeClientProgramPreparation>[0],
  'restoreEffectOriginal' | 'restoreInferOriginal'>;
type EffectPlanRun = ReturnType<typeof readInstalledEffectManagedPlanRun<SourcePreparationInstallation, PreparationRuntime>>;
type EffectComputationInput = Parameters<typeof openAcquiredEffectComputation>[0];
type RecoveredEffect = Awaited<ReturnType<typeof recoverAdmittedEffectRun>>;
type LocalCheckpointAnswer = ReturnType<typeof createLocalCheckpointAnswer>;
type TargetReadOptions = Parameters<typeof effectTargetReadContinuation>[0];
type TargetReadFacts = Pick<EffectExecutionFacts,
  'prepared' | 'compilation' | 'ref' | 'runDefinition' | 'updateTargetSelections' | 'assertUpdateSelectionCurrent'>;
type InstalledEffectSite = ReturnType<typeof createInstalledEffectSite>;
type ResumeEffectSite = Parameters<InstalledEffectSite['resume']>[0];
type EffectAuthorization = NonNullable<Parameters<InstalledEffectSite['execute']>[0]['effectAuthorization']>;
type CheckpointEffectAuthorization = Parameters<typeof openInstalledEffectCheckpointAuthorization>[1];
type SavedReadContinuation = Readonly<{version: string; submission: Omit<EmbeddedSubmission, 'preparedProgram'>}>;
type SavedEffectContinuation = NonNullable<ResumeEffectSite['continuation']> & Readonly<{
  target_read_binding?: Readonly<{submission: Omit<EmbeddedSubmission, 'preparedProgram'>}>;
}>;
type DispatchResultStatus = Readonly<{status?: string}> | null | undefined;
type SourceContinuationOptions = Parameters<typeof acquiredEffectContinuation>[0];
type SourceContinuationResume = NonNullable<SourceContinuationOptions['resume']>;
type EffectRestoration = Partial<ReturnType<ReturnType<typeof installUpdateTargetOriginals>['restoreRun']>>;
type EffectRetirementResult = Awaited<ReturnType<typeof retireCompletedEffectfulCapture>>;
type LoadedEffect = NonNullable<Awaited<ReturnType<typeof loadInstalledEffects>> |
  Awaited<ReturnType<typeof installPreparedProjectLocalFileEffects>> |
  Awaited<ReturnType<typeof installPreparedProjectMockEffects>>>;
type EffectMember = (Exclude<LoadedEffect, Readonly<{effects: readonly object[]}>> |
  Extract<LoadedEffect, Readonly<{effects: readonly object[]}>>['effects'][number]) &
  Partial<Pick<ReturnType<typeof createInstalledEffectSite>, 'targetReadAuthorization'>>;
type EffectComposition = Awaited<ReturnType<typeof composeInstalledEffects<EffectMember,
  Parameters<typeof composeInstalledEffects>[1], EffectMember>>>;
type EffectInventory = (EffectMember & {effects?: undefined} | EffectComposition) &
  Partial<Pick<EffectComposition, 'queryTableBindings' | 'queryTableWriteAccesses'>> & Readonly<{
    environmentOriginal?: Parameters<typeof composeInstalledSourceEnvironment>[4];
    close(): unknown;
    queryUpdateTargets?: Parameters<typeof installedUpdateTargets>[1];
    queryStoreTargets?: readonly unknown[];
  }>;
type EffectRoute = Parameters<typeof createInstalledEffectSite>[0];
type RoutableEffect = Parameters<typeof installedEffectFor<EffectMember>>[0];
type OriginalEffectSelection = Parameters<ReturnType<typeof installUpdateTargetOriginals>['validateRecoveredSelectionMembers']>[0];
type ContentRunOptions = Parameters<typeof installNodeContentRun>[0];
type ContentManagedRun = NonNullable<ReturnType<NonNullable<ContentRunOptions['prepareModelManagedRun']>>>;
type KeyedContentArgs = Parameters<NonNullable<ContentRunOptions['prepareKeyedManagedRun']>>;
type SerializationArgs = Parameters<NonNullable<ContentRunOptions['prepareSerializationManagedRun']>>;
type OutputDemandArgs = Parameters<NonNullable<ContentRunOptions['prepareSerializationOutputDemand']>>;
type ModelRecoveryInputArgs = OrdinarySourceArgs<'retainModelRecovery'>;
type InstalledModelRestoreArgs = OrdinarySourceArgs<'restoreModelOriginal'>;
type RetainEffectInputArgs = OrdinarySourceArgs<'retainRequestInput'>;
type OriginalReadGroup = Parameters<typeof finishNodeInferOriginalReadScopes>[0];
type InferRunInstall = Parameters<typeof installNodeInferRun>[0];
type InstalledInferPlan = Parameters<NonNullable<InferRunInstall['prepareModelRecoveryPlan']>>[1] &
  Readonly<{originalInferRun?: unknown}>;
type InstalledInferSelection = NonNullable<ReturnType<InferRunInstall['selections']['get']>>;
type InstalledModelRecoveryArgs = OrdinarySourceArgs<'prepareModelRecoveryPlan'>;
type InstalledModelRecoveryView = ReturnType<OrdinarySourceInstallation['prepareModelRecoveryPlan']>;
type InstalledInferRecovery = ReturnType<NonNullable<InferRunInstall['prepareModelRecoveryPlan']>>;
type ModelBudgetCensus = Pick<NonNullable<InstalledModelRecoveryArgs[4]['budget']>,
  'maxReservations' | 'maxHoldings' | 'maxDelegations'>;
type ModelReadBudget = ModelBudgetCensus & Readonly<{
  bootstrapRetainedBytes: bigint; bootstrapExecutionBytes: bigint;
  readRetainedBytes: bigint; readExecutionBytes: bigint; modelRetainedBytes: bigint; modelExecutionBytes: bigint;
}>;
type EarlyModelOriginal = {
  recovery?: true; prepared?: object; requestId?: string; requested?: unknown;
  restored?: RestoredInferOriginal; plan?: InstalledInferPlan; model?: LocalModelPlan;
  view?: InstalledModelRecoveryView; managed?: EmbeddedComputeRun;
  selecting?: boolean; aliasesReleased?: boolean; failure?: unknown;
};
type ContentPlan = SerializationArgs[2];
type ContentControl = SerializationArgs[5]['contentControl'];
type ContentGraphArgs = Parameters<ReturnType<typeof runtimeCore>['publicationControl']['prepareCheckedClientRequestSerializationGraph']>;
type RetainedContentSelection = OrdinarySourceArgs<'retainContentPreparation'>[2] &
  Pick<Parameters<NonNullable<ContentRunOptions['retainPreparation']>>[1], 'releaseSelection'>;
type ContentPreparation = Omit<OrdinarySourceArgs<'retainContentPreparation'>[2], 'releaseAliases'> &
  Pick<Parameters<NonNullable<ContentRunOptions['retainPreparation']>>[1], 'prefixLimits' | 'workspace'> & {
  releaseAliases(managed: EmbeddedComputeRun | undefined, inputHolder?: unknown): undefined;
  managed?: EmbeddedComputeRun; localPreparation?: {hostRun?: EmbeddedComputeRun};
  contentControl?: ContentControl; plan?: ContentPlan;
  fundJournal?: Parameters<ReturnType<typeof installNodeContentRun>['prepareRun']>[0]['fundJournal'];
};
type LocalModelPlan = OrdinarySourceArgs<'prepareModelRun'>[3] & {
  control: ReturnType<typeof runtimeCore>['publicationControl'];
  compiled: unknown; runDefinition: unknown; queryTimePreparation?: unknown; occurrence?: unknown;
  prepared?: object; selection?: EmbeddedInferSelection;
  originalReadInstallation?: ModelReadInstallation; serializationGraph?: unknown; contentPreparation?: ContentPreparation;
  components?: readonly LocalModelPlan[]; group?: LocalModelPlan;
  component?: ReturnType<typeof openNodeComposedInferProvider>; runtimeBorrow?: unknown;
  managed?: EmbeddedComputeRun; read?: unknown; taken?: boolean; scopeFinished?: boolean;
  closed?: boolean; selectedBounds?: unknown; budget?: ModelBudgetCensus | ModelReadBudget;
  publicationCapacity?: () => unknown; releaseAliases?: () => void;
};
type CaptureCapacity = Readonly<{
  kind: 'query' | 'whole-input';
  capacity: unknown; transferBytes: bigint; executionBytes: bigint;
}>;
type CaptureInventoryRuntime = Readonly<{
  clientProgramCaptureInputInventory(): object;
  clientProgramReturnCaptureInputInventory(inventory: object): void;
  clientProgramReadCaptureInputInventory(inventory: object, prepared: object, request: unknown, queryTime: unknown,
    contracts: () => InstalledSequenceAdmission, run: object, profile: unknown, runtime: PreparationRuntime,
    observe: () => Readonly<{registered: unknown; profile: unknown; runtime: unknown; closed: boolean; failed: boolean}>,
    adapter: (ref: string) => CaptureAdapter, nativeQuery: (adapter: CaptureAdapter) => boolean,
    query: (adapter: CaptureAdapter, requirement: unknown) => SourceCapacity | undefined,
    whole: (adapter: CaptureAdapter, selection: unknown, installedContracts: InstalledSequenceAdmission) =>
      SourceCapacity | undefined): readonly CaptureCapacity[];
}>;
type MockModelSourceSelection = Readonly<{
  nativeSource?: Readonly<{
    sourceRef: string; schema: string; table: string; contracts: readonly [string, string, string];
  }>;
  declaration?: unknown; provider?: unknown; transferBytes: bigint; executionBytes: bigint;
}>;
type MockModelSourceAdapter = Readonly<{
  admitsSource(ref: string): boolean;
  managedEffectPlanSelection?(selection?: object, sourceRef?: string): MockModelSourceSelection | undefined;
}>;
type MockModelPlanRuntime = ManagedRequirementsRuntime &
  Parameters<typeof openNodeComposedInferProvider>[0]['moon'] & Readonly<{
  clientProgramRequestModelDirectSourceCoordinates?(parent: unknown, input: unknown): unknown;
  clientProgramSelectInstalledSourceInput(prepared: object, request: unknown, stage: number, input: number): unknown;
  clientProgramSelectedSourceInputKind(input: unknown): unknown;
  clientProgramSelectedSourceInputRef(input: unknown): string;
  clientProgramPreparedComposedInferBounds(occurrence: unknown, graph: unknown): unknown;
  clientProgramComposedInferRetainedLimits(bounds: unknown): readonly bigint[];
  clientProgramPrepareRequestModelsDuckDBComponentCaptureModule?: unknown;
  clientProgramPrepareRequestModelDuckDBComponentCaptureModule?: unknown;
  clientProgramPrepareRequestModelProviderComponentCaptureModule?: unknown;
  clientProgramPrepareRequestModelProviderCaptureModule?: unknown;
  clientProgramPrepareRequestModelSourceFreeModule?: unknown;
  clientProgramPrepareRequestModelSourceFreeComponentModule?: unknown;
  clientProgramPrepareRequestModelWholeInputsComponentCaptureModule?: unknown;
  clientProgramPrepareRequestModelComponentCaptureModule?: unknown;
}>;
type ModelComponentConstructor = Parameters<LocalModelPlan['control']['prepareCheckedClientRequestModelSourceFreeComponentModule']>[9];
type ModelGroupConstructor = Parameters<LocalModelPlan['control']['prepareCheckedClientRequestModelsSourceFreeComponentModule']>[9];
type LocalPlanRun = Partial<Omit<EffectPlanRun, 'preparationKind' | 'model' | 'sourceProfile' | 'runtime' | 'manager' | 'closed' | 'prepared' | 'request'>> & {
  preparationKind?: 'keyed-content-plan' | 'serialization-plan' | 'model-plan';
  runtime: PreparationRuntime; manager: SourcePreparationInstallation; sourceProfile?: ManagedProfile;
  prepared: object | undefined; request: unknown; model?: LocalModelPlan; closed: boolean;
};
type ComputeRunRetention = {
  prepared?: object;
  check?: PreparationRuntime['clientProgramInstalledManagedRunCheck'];
  cleanup?: PreparationRuntime['clientProgramNodeManagedRunCleanup'];
  prepare?: PreparationRuntime['clientProgramNodeManagedRunPrepare'];
  begin?: PreparationRuntime['clientProgramInstalledManagedSourceFreeBegin'];
  captureInputInventory?: object;
  preparedSequences?: unknown; queryInvocation?: RetainedQueryInvocation; queryTimePreparation?: unknown;
  content?: ContentControl; contentPreparation?: ContentPreparation; contentPlan?: ContentPlan; journalMaterial?: object;
  contentLimits?: SerializationArgs[3]; contentWorkspace?: SerializationArgs[4];
  contentGraph?: KeyedContentArgs[2]; contentRecipe?: KeyedContentArgs[3];
  selectedKeyed?: unknown; contentCompilation?: unknown; serialization?: ReturnType<ContentControl['prepareRequestPrefix']>;
  cleanupSerialization?: ContentControl['cleanupRequestPrefix']; serializationCleaned?: boolean;
  releaseContentAliases?: ContentPreparation['releaseAliases']; contentAliasesReleased?: boolean;
  modelPlan?: unknown; modelSourceSelection?: MockModelSourceSelection;
  modelSourceSelections?: readonly MockModelSourceSelection[];
  releaseModelAliases?: () => void; releaseModelSelection?: (prepared: object) => void; modelAliasesReleased?: boolean;
  retiringContent?: boolean; retiringModel?: boolean; retiringMockSources?: boolean; retiringEffect?: boolean;
  preAdmissionRefusal?: Readonly<{error: unknown; prepared: object; request: unknown; control: unknown}>;
  usage?: unknown; finalAccounting?: readonly bigint[]; finishRetirement?: () => void;
} & Pick<MockSourceRun, 'mockSourceReads' | 'mockKeyedReads' | 'releaseMockSourceAliases'>;
type EmbeddedComputeRun = (EffectPlanRun | LocalPlanRun) & ComputeRunRetention;
type LiveComputeRun = EmbeddedComputeRun | EffectCaptureFrame;
type HttpOperations = Parameters<typeof createClientHttpHandler>[0];
type HttpTransportOptions = Pick<HttpOperations, 'authenticate' | 'loopbackHttp' | 'maxRequestBytes'>;
type HttpRequestHandler = ReturnType<typeof createClientHttpHandler>;
type HttpHost = Readonly<{
  hostOperations: Omit<HttpOperations, keyof HttpTransportOptions | 'prepareRequest'>;
  assertRequestCurrent?: (operation: ClientHostOperation) => void;
  observation?: ReturnType<typeof installHostObservation>;
  inspectAcquisition: unknown; diagnostic: DiagnosticDelivery;
}>;
type ActivatedEmbeddedHost = HttpHost & Parameters<typeof installedHostShutdown>[0] & Readonly<{
  answerCheckpoint?: LocalCheckpointAnswer;
}>;
type InstalledLocalHost = Parameters<typeof installedHostShutdown>[0] & Readonly<{port: BootstrapPort}>;
type HostEntry = 'connect' | 'open' | 'remote';
type EmbeddedClient = import('@actql/sdk').Client;
type OpenedEmbeddedClient = EmbeddedClient & Readonly<{info: Readonly<{stateDir: string}>}>;
type InstalledRemoteHost = ReturnType<typeof installedRemoteHttpTransport>;
type PublishSourceOptions = NonNullable<Parameters<typeof import('../../packages/local-node/index.d.ts').publishSource>[0]>;
type PublishEffectOptions = NonNullable<Parameters<typeof import('../../packages/local-node/index.d.ts').publishEffect>[0]>;
type ProjectOriginal = Awaited<ReturnType<typeof loadInstalledProjectConfiguration>>;
type ProjectSourceOriginal = Awaited<ReturnType<typeof prepareInstalledProjectLocalFiles>>;
type ProjectMockOriginal = Awaited<ReturnType<typeof prepareInstalledProjectMock>>;
type ProjectMockRetention = {
  runtime: BootstrapRuntime; sourceInstallation: unknown; view?: ProjectMockOriginal; flight?: Promise<void>;
};
type OrdinaryPreparationContext = NonNullable<ReturnType<
  NonNullable<Parameters<typeof prepareOrdinarySourceManagedInstallation>[1]['preparationContext']>
>>;
type ClosedValuesPreparationContext = OrdinaryPreparationContext & Readonly<{control: unknown}>;
type SourceIdentityReader = NonNullable<Parameters<typeof installedSourceIdentity>[1]>['configurationReader'];
type InstalledKey = Parameters<typeof createPublicKey>[0];
type InstallationAuthorization = Readonly<{
  accountConfiguration?: string; accountConfig?: string;
  hostKey?: Readonly<{keyId: string; privateKey: InstalledKey}>;
  reviewers?: readonly Readonly<{keyId: string; reviewerId: string; principalId: string; publicKey: InstalledKey}>[];
  decide?: unknown; observe?: unknown; faultInjection?: unknown;
}>;
type InstallationIdentityInput = Omit<LocalInstallationSnapshot, 'calendarArtifact' | 'authorization'> &
  Readonly<{authorization?: InstallationAuthorization; calendarArtifact?: CalendarSnapshot}>;

function snapshotLlmInstallation(llm: LocalInstallationSnapshot['llm']) {
  if (llm === undefined) return undefined;
  const transport = llm?.transport;
  if (typeof transport !== 'function') throw new TypeError('InvalidInstalledModelProviderRegistration');
  return Object.freeze({transport});
}

type SourceInitializationSelection = {
  runtime: PreparationRuntime; root: string; principalId: string; projectOriginal: unknown;
  hostCurrent?: () => void;
};
type ManagedProfile = NonNullable<Parameters<typeof bindInstalledManagedSources>[0]> &
  Readonly<{fileReadDeclarations?: readonly unknown[]}>;
type ProjectSourceInstallation = Parameters<typeof installPreparedProjectLocalFiles>[0];
type ProjectEffectInstallation = Parameters<typeof installPreparedProjectLocalFileEffects>[0];
type MockSourceInstallation = Parameters<typeof installPreparedProjectMockSources>[0];
type MockEffectInstallation = Parameters<typeof installPreparedProjectMockEffects>[0];
type MockSourceRun = ReturnType<MockSourceInstallation['prepareManagedSourceRun']>;
type InstalledMockSourceProfile = Awaited<ReturnType<typeof installPreparedProjectMockSources>>;
type EmbeddedInstallation = Partial<HostStartupInstallation> & {
  projectRuntime?: BootstrapRuntime; retainedRelationOutput?: boolean;
  root?: string; requestMemory?: ReturnType<typeof snapshotRequestMemory>;
  valuesMaxRows?: number; sourceFreeMaxWork?: number;
  hostCapacityPolicy?: ReturnType<typeof snapshotHostCapacityPolicy>;
  hostLookupExecutionPolicy?: ReturnType<typeof snapshotHostLookupExecutionPolicy>;
  declaredFileInstallationInventory?: ReturnType<typeof createDeclaredFileInstallationInventory>;
  declaredFileBaseEnvironmentWire?: string;
  sourceCheckpointInventory?: ReturnType<typeof prepareInstalledSourceCheckpointInventory>;
  sourceProfilePath?: string; sourceProfilePaths?: readonly string[];
  projectSourcePreparation?: ProjectSourceOriginal;
  closedValuesPreparationContext?: ClosedValuesPreparationContext;
  managedSourceProfile?: ManagedProfile;
  computeRuns?: WeakMap<object, EmbeddedComputeRun>;
  retireInitialPreparation?: ReturnType<typeof installLocalPreparationRegistry>['retireRetiringOriginal'];
  releaseRequestDomainAliases?: (prepared: object) => void;
  borrowSourceInitializationMaterial?: () => ReturnType<typeof borrowInstalledSourceInitialization>;
};
type HostInitialization = Parameters<typeof openHostInitializationPreparation>[0];
type BootstrapRuntime = ManagedRequirementsRuntime & ClosedValuesPreparationContext['runtime'] &
  ProjectSourceInstallation['moon'] & ProjectEffectInstallation['moon'] &
  MockSourceInstallation['moon'] & MockEffectInstallation['moon'] &
  Parameters<typeof openHostInitializationPreparation>[1] &
  NonNullable<Parameters<typeof loadInstalledProjectConfiguration>[0]> &
  Parameters<typeof createInstalledHostServices>[0]['moon'] &
  Parameters<typeof createLocalResultReadWorkspace>[0]['runtime'] &
  Parameters<typeof selectInstalledLocalMaterializationEnvironment>[0] &
  MockAccountOptions['moon'] & Parameters<typeof loadInstalledProjectMockAnswers>[0] &
  NonNullable<Parameters<typeof selectInstalledProjectProfile>[0]> &
  NonNullable<Parameters<typeof prepareInstalledProjectLocalFiles>[0]> &
  Parameters<typeof createDeclaredFileInstallationInventory>[0]['moon'] & Readonly<{
    clientNodeValidResultPublicationExtent(resultCount: number, maxRows: number,
      maxContractBytes: number, minimumResults: number): boolean;
    clientNodeInstalledHostProfile(remote: boolean, scopeRef: string, workspace: string, debugOperations: boolean): string;
    clientNodeHostConnectionMatches(principal: string, mode: string, namespace: string, authorityScope: string,
      actor: string, connectionMode: string, connectionOwner: string, hasReference: boolean,
      requestedNamespace: string, requestedScope: string): boolean;
    clientProgramInstallMockProfile?(maxBytes: number, maxNodes: number, maxDepth: number,
      maxMembers: number, contractNodes: number, contractDepth: number, contractTextBytes: number,
      maxWork: number): unknown;
    clientProgramRetireMockProfile?(profile: unknown): boolean;
  }>;
type LocalConnectInput = Omit<Parameters<typeof import('../../packages/local-node/index.d.ts').connect>[0], 'installation'> &
  Readonly<{installation?: HostInstallation & Readonly<{valuesMaxRows?: number}>}>;
type CalendarSnapshot = ReturnType<typeof snapshotInstalledCalendar>;
type RemoteHostInput = Omit<InstalledRemoteHostOptions, 'calendarArtifact'> & Readonly<{
  valuesMaxRows?: number; calendarArtifact?: InstalledRemoteHostOptions['calendarArtifact'] | CalendarSnapshot;
}>;
type LocalInstallationInput = NonNullable<LocalConnectInput['installation']>;
type LocalInstallationSnapshot = Omit<LocalInstallationInput, 'calendarArtifact' | 'effectProfilePaths'> & {
  calendarArtifact?: LocalInstallationInput['calendarArtifact'] | CalendarSnapshot;
  effectProfilePaths?: LocalInstallationInput['effectProfilePaths'];
};
type SnapshotLeaseFactory = Parameters<typeof installLocalSnapshotStore>[0];
type EmbeddedHostFault = InstalledCheckpointAuthorization['faultInjection'] & ValuesEpochOptions &
  Readonly<{
    localSnapshotStoreFactory?(input: Readonly<{
      key: string; bytes: number; frame: number; parentDirectory: string; signal?: AbortSignal;
    }>): ReturnType<SnapshotLeaseFactory>;
  }>;
type EmbeddedHostAuthorization = Omit<InstalledCheckpointAuthorization, 'faultInjection'> &
  Readonly<{siteKey?: string; faultInjection?: EmbeddedHostFault}>;
type EmbeddedEffectSite = Omit<ReturnType<typeof createInstalledEffectSite>, 'queryTableBindings' | 'queryTableWriteAccesses'> &
  Readonly<{
    effects?: readonly EffectMember[];
    queryTableBindings?: Parameters<typeof sourceAliasPublication>[3];
    queryTableWriteAccesses?: Parameters<typeof installNodeClientCheck>[0]['tableWriteAccesses'];
  }>;
type ReadyEmbeddedInstallation = Omit<EmbeddedInstallation, 'root' | 'effectInstallation'> &
  Pick<LocalInstallationSnapshot, 'connectorTable' | 'sourceNamespace' | 'sourceSelectorNamespace' |
    'effectProfilePath' | 'effectProfilePaths' | 'resolveSourceSecret' | 'resolveEffectSecret' |
    'llm' |
    'inferEvidence' | 'verifyRequestValuePolicy' | 'observation'> &
  Readonly<{
    root: string; mode?: 'local' | 'remote'; workspaceId?: RemoteHostInput['workspaceId'];
    beforeDispatch?: DispatchInstallation['beforeDispatch'];
    authorization?: EmbeddedHostAuthorization | null;
    effectInstallation?: EmbeddedEffectSite;
    calendarArtifact?: CalendarSnapshot;
    modelInstallation?: Parameters<typeof installedModelEnvironment>[3];
    resultDataPolicy?: Parameters<ReturnType<typeof runtimeCore>['publicationControl']['admitSourceFreeResultPolicy']>[0];
    project?: ProjectOriginal;
    projectProfile?: ReturnType<typeof selectInstalledProjectProfile>;
  }>;
// The installed Host borrows these capabilities from its current preparation.
// The same preparation remains responsible for initialization and retirement.
type EmbeddedHostPreparation = Readonly<{
  host: object;
  initialControl: Readonly<{close(): Promise<Readonly<{pending: boolean}>>}>;
  modelSdkInstallation: () => Partial<Parameters<typeof installConfiguredModelProviders>[0]> | undefined;
  selectSourceProfilePaths: (options: Parameters<typeof installedSourcePaths>[0],
    fallback: Parameters<typeof installedSourcePaths>[1],
    root: string, principalId: string) => readonly string[];
  sourceInitializationServices: (runtime: BootstrapRuntime,
    root: string,
    principalId: string, hostCurrent?: () => void) => ReturnType<typeof createInstalledHostServices>;
  retainHostJournalPreparation: (root: string, principalId: string, journalDirectory: string) => void;
  prepareHostJournal: () => Promise<SelectedHostJournal>;
  openCanonicalValuesInstallation: OpenCanonicalValuesInstallation;
  resultReadWorkspace: (runtime: BootstrapRuntime) => ReturnType<typeof createLocalResultReadWorkspace>;
  assertResultPublicationCurrent: () => undefined;
  beforeResultPublicationOperation: (operation: string) => void;
  admitEffectResultPublicationRun: (prepared: object) => Readonly<{retainedBytes: bigint; workspaceBytes: bigint}> | void;
  modelPublicationCapacity: (prepared: object) => Readonly<{ retainedBytes: bigint; workspaceBytes: bigint; }>;
  bindSourceRequest: (parent: object, derived: object) => undefined;
  prepareManagedCompute: () => Promise<SourcePreparationInstallation>;
  requestPreparation: () => SourcePreparationInstallation;
  submittedIntentOriginal: (request: object) => unknown;
  retainModelRecoveryInput: (runtime: PreparationRuntime,
    request: object,
    identity: ModelRecoveryInputArgs[1], definition: ModelRecoveryInputArgs[2], assertCurrent: ModelRecoveryInputArgs[3], childrenPending: ModelRecoveryInputArgs[4]) => RequestInputRetention;
  restoreManagedModelOriginal: (runtime: PreparationRuntime, request: object, original: InstalledModelRestoreArgs[1],
    definition: InstalledModelRestoreArgs[2], identity: InstalledModelRestoreArgs[3],
    construct: InstalledModelRestoreArgs[4]) => ReturnType<OrdinarySourceInstallation['restoreModelOriginal']>;
  verifyManagedModelRecoveryPolicies: (runtime: PreparationRuntime, prepared: object, request: object,
    binding: string | undefined, verify: OrdinaryFundedArgs[2], signal: AbortSignal | undefined) => Promise<unknown>;
  prepareManagedModelRecoveryPlan: (runtime: PreparationRuntime,
    prepared: object,
    request: object, plan: InstalledModelRecoveryArgs[2], selected: InstalledModelRecoveryArgs[3], model: InstalledModelRecoveryArgs[4]) => InstalledModelRecoveryView;
  retainEffectRequestInput: (runtime: PreparationRuntime,
    request: object,
    intent: RetainEffectInputArgs[1], captured: RetainEffectInputArgs[2], materialWire?: RetainEffectInputArgs[3]) => RequestInputRetention & Readonly<{body: unknown}>;
  effectResumeLiveRuns: () => ReadonlySet<LiveComputeRun> | undefined;
  readStaticPlan: (request: Readonly<{original: NonNullable<OrdinaryFundedArgs[5]>;
    authorization: NonNullable<NonNullable<OrdinaryFundedArgs[5]>['acquiredPlanAuthorization']>}>, environment: OrdinaryFundedArgs[1],
    originalVerifier: OrdinaryFundedArgs[2], signal: AbortSignal | undefined, modelInstallation: OrdinaryFundedArgs[6], debugEntryInstalled: boolean) =>
    Promise<Awaited<ReturnType<OrdinarySourceInstallation['fundedPreparation']>>>;
  assertStaticEffectExplanationOriginal: (request: object) => void;
  readStaticEffectExplanation: <Value>(request: OrdinaryStaticEffectArgs[4],
    environment: OrdinaryStaticEffectArgs[1],
    originalVerifier: OrdinaryStaticEffectArgs[2], signal: AbortSignal | undefined,
    visit: (wires: Parameters<OrdinaryStaticEffectArgs[6]>[0], current: () => void) => Value,
    modelInstallation: OrdinaryStaticEffectArgs[7], debugEntryInstalled: boolean) => Promise<Awaited<Value>>;
  fundedPreparation: (request: object, environment: OrdinaryFundedArgs[1], originalVerifier: OrdinaryFundedArgs[2],
    signal: AbortSignal | undefined, journal: OrdinaryFundedArgs[4]) =>
    ReturnType<OrdinarySourceInstallation['fundedPreparation']> | undefined;
  observeOriginalCheckOutcome: <Value>(request: object,
    failure: unknown,
    visit: (read: (metadata: readonly unknown[]) => string | undefined) => Value) => Value | undefined;
  borrowManagedPreparation: (prepared: object, request: object) => unknown;
  bindManagedSources: (runtime: PreparationRuntime, profile: InstalledHostSourceProfile | undefined,
    diagnostic: DiagnosticDelivery) => InstalledHostSourceProfile | undefined;
  managesInstalledSources: () => boolean;
  prepareManagedSourceRun(runtime: PreparationRuntime, prepared: object, request: object,
    profile: ManagedProfile | undefined, prepareInvocation: ManagedRunInvocation | undefined,
    captureJournal?: CapturedTaskJournalVisit): unknown;
  prepareManagedComputeRun(runtime: PreparationRuntime, prepared: object, request: object,
    profile: ManagedProfile | undefined, prepareInvocation: ManagedRunInvocation | undefined,
    captureJournal?: CapturedTaskJournalVisit): unknown;
  managedModelSourceCoordinates: (runtime: PreparationRuntime,
    prepared: object) => readonly (readonly [stage: number,
    input: number, task: number])[] | undefined;
  selectManagedDomainSourceInput: (runtime: PreparationRuntime, prepared: object, identity: unknown, stage: number, sourceIndex: number) => unknown;
  prepareManagedEffectPlanRun: (runtime: PreparationRuntime,
    facts: EffectPlanOptions["facts"],
    selection: EffectPlanOptions['selection'], inputs: EffectPlanOptions['inputs'] & {sourceProfile?: EffectPlanOptions['sourceProfile']},
    modelSelection?: EffectPlanOptions['modelSelection'], prepareContent?: EffectPlanOptions['prepareContent']) => ReturnType<EffectDefinitionPreparation>;
  prepareEffectCaptureRecovery: (runtime: PreparationRuntime, request: EffectCaptureOptions['request'], definition: EffectDefinition,
    limits: EffectCaptureOptions['contractLimits'], managed: PreparedEffectCapture | undefined,
    current: EffectCaptureOptions['assertCurrent'], retain: EffectCaptureOptions['retain']) => EffectCaptureView;
  prepareEffectCaptureRetirement: (runtime: PreparationRuntime, request: EffectCaptureOptions['request'], definition: EffectDefinition,
    limits: EffectCaptureOptions['contractLimits'], current: EffectCaptureOptions['assertCurrent'],
    retain: EffectCaptureOptions['retain']) => EffectCaptureView;
  effectManagedPlanRun: (runtime: PreparationRuntime, prepared: object, request: unknown) => EffectPlanRun;
  assertRetainedEffectManagedPlanRun: (run: EffectPlanRun, prepared: object, request: unknown) => void;
  retainManagedContentPreparation: (runtime: PreparationRuntime, prepared: object, contentPreparation: RetainedContentSelection) => void;
  prepareManagedSerializationOutputDemand: (runtime: PreparationRuntime, prepared: object,
    compiled: OutputDemandArgs[1], selection: OutputDemandArgs[2], generation: OutputDemandArgs[3],
    reference: OutputDemandArgs[4], contract: OutputDemandArgs[5], output: OutputDemandArgs[6], identitySlots: OutputDemandArgs[7]) => ReturnType<NonNullable<ContentRunOptions['prepareSerializationOutputDemand']>>;
  prepareManagedKeyedContentRun: (runtime: PreparationRuntime, prepared: object, request: object,
    graph: KeyedContentArgs[2], recipe: KeyedContentArgs[3],
    constructPlan: OrdinarySourceArgs<'prepareKeyedContentRun'>[4] | undefined,
    contentPreparation: ContentPreparation) => LocalPlanRun;
  prepareManagedSerializationRun: (runtime: PreparationRuntime, prepared: object, request: object,
    plan: ContentPlan, limits: SerializationArgs[3], workspace: SerializationArgs[4],
    contentPreparation: ContentPreparation) => EmbeddedComputeRun;
  prepareManagedModelRun: (runtime: PreparationRuntime, prepared: object, request: object, model: LocalModelPlan) => EmbeddedComputeRun;
  canRetireManagedPreparation: () => boolean;
  retireManagedComputeRun: (prepared: object) => (() => void) | undefined;
  assertUnadmittedSourceRequest: (runtime: PreparationRuntime, prepared: object, request: object) => void;
  managedComputePublicationPreparation: (runtime: PreparationRuntime, prepared: object) => {} | null | undefined;
  managedComputeExplanationPreparation: (runtime: PreparationRuntime, prepared: object) => ReturnType<OrdinarySourceInstallation['originalExplanationPreparation']> | undefined;
  managedComputeReservePublication: (runtime: PreparationRuntime, prepared: object) =>
    ReturnType<NonNullable<DispatchInstallation['beforePublication']>>;
  managedComputeInvocationOriginal: (runtime: PreparationRuntime,
    prepared: object) => Parameters<typeof inferTaskRunAdmission>[0]['invocationOriginal'];
  prepareManagedContentGraph: (runtime: PreparationRuntime,
    prepared: object,
    options: ContentGraphArgs[4], intermediate: ContentGraphArgs[5], modelOccurrence?: ContentGraphArgs[6]) => unknown;
  prepareManagedContentCompilation: (runtime: PreparationRuntime, prepared: object, graph: unknown) => unknown;
  issueManagedEffectMaterials: (runtime: PreparationRuntime,
    prepared: object,
    allowed: unknown, definition: unknown, identity: unknown, compilation: unknown) => ReturnType<NonNullable<UpdateOriginalInstallation['issueMaterials']>>;
  issueManagedEffectJournalMaterials: (runtime: PreparationRuntime, prepared: object,
    allowed: unknown, definition: unknown, identity: unknown) => object;
  admitManagedEffectMaterials: (runtime: PreparationRuntime,
    prepared: object,
    wire: string, runDefinitionCid: string, compilation: OrdinaryEffectMaterialArgs[4], identity: OrdinaryEffectMaterialArgs[5], features: OrdinaryEffectMaterialArgs[6]) => ReturnType<NonNullable<UpdateOriginalInstallation['admitMaterials']>>;
  reserveManagedEffectOriginal: (runtime: PreparationRuntime,
    prepared: object,
    material: string, installations: OrdinarySourceArgs<"reserveEffectOriginal">[3]) => void;
  captureManagedModelOriginal: <Value>(runtime: PreparationRuntime, prepared: object, construct: (parent: unknown, receipt: object) => Value) => Value;
  prepareManagedModelMaterials: (runtime: PreparationRuntime,
    prepared: object,
    count: OrdinaryModelMaterialArgs[2], wireAt: OrdinaryModelMaterialArgs[3], containers: OrdinaryModelMaterialArgs[4]) => void;
  prepareManagedModelBinding: (runtime: PreparationRuntime,
    prepared: object,
    providerId: string, installation: OrdinaryModelBindingArgs[3], contract: OrdinaryModelBindingArgs[4], configuration: OrdinaryModelBindingArgs[5]) => unknown;
  prepareManagedModelGraph: (runtime: PreparationRuntime,
    prepared: object,
    occurrence: unknown, execution: unknown, serializationGraph: unknown, admittedProvider?: unknown) => unknown;
  prepareManagedModelCompilation: (runtime: PreparationRuntime, prepared: object, graph: unknown) => unknown;
  managedComputeCompilationOriginal: (runtime: PreparationRuntime, prepared: object) => {} | null | undefined;
  managedComputePublicationOriginal: (runtime: PreparationRuntime, prepared: object) => Readonly<{authoringContext: unknown}> | undefined;
  bindManagedComputeRunObservation: (prepared: object, ref: WireRunRef) => void;
  managedComputeUsageReader: (ref: WireRunRef) => (() => readonly bigint[] | undefined) | undefined;
  sourcePreparation: () => SourcePreparationInstallation | undefined;
  localFilesLookupExecutionPolicy: (runtime: PreparationRuntime) => Readonly<{ version: "actql-lookup-execution-policy/0.1"; max_network_attempts_per_request: number; max_request_bytes_per_attempt: number; max_total_request_bytes: number; max_total_response_bytes: number; max_total_decoded_response_bytes: number; max_total_duration_ms: number; }> | undefined;
  originalProjectLocalFiles: (runtime: PreparationRuntime) => ReturnType<typeof readInstalledProjectSourcePreparation>;
  installProjectSources: (runtime: PreparationRuntime, baseEnvironmentWire: string,
    authorizationFor: ProjectSourceInstallation['authorizationFor']) => ReturnType<typeof installPreparedProjectLocalFiles>;
  localFilesEffectLimits: (runtime: PreparationRuntime) => Readonly<{
    maxFileBytes: number; maxRows: number; maxRequestBytes: number; maxResponseBytes: number; maxEffects: number;
  }>;
  installProjectEffects: (runtime: PreparationRuntime, baseEnvironmentWire: string,
    authorizationFor: ProjectEffectInstallation['authorizationFor'], principalId: string,
    effectResources: ProjectEffectInstallation['effectResources'], sourceBindings: ProjectEffectInstallation['sourceBindings'],
    installationServices: ProjectEffectInstallation['installationServices'],
    sourceProfile: ProjectEffectInstallation['sourceProfile']) => ReturnType<typeof installPreparedProjectLocalFileEffects>;
  installMockSources: (runtime: PreparationRuntime, baseEnvironmentWire: string,
    authorizationFor: MockSourceInstallation['authorizationFor'],
    installationServices: MockSourceInstallation['installationServices'],
    seedStoreFor: MockSourceInstallation['seedStoreFor']) => Promise<InstalledMockSourceProfile>;
  installMockEffects: (runtime: PreparationRuntime, baseEnvironmentWire: string,
    authorizationFor: MockEffectInstallation['authorizationFor'], principalId: string,
    effectResources: MockEffectInstallation['effectResources'], sourceProfile: InstalledMockSourceProfile | undefined,
    observeWrite: MockEffectInstallation['observeWrite'],
    installationServices: MockEffectInstallation['installationServices']) => Promise<Awaited<ReturnType<typeof installPreparedProjectMockEffects>> | undefined>;
  initializeMockAccount: (runtime: PreparationRuntime, principal: string,
    operatorAuthorization: MockAccountOptions['operatorAuthorization'], models: InstalledMockModels,
    storeDirectory: NonNullable<MockAccountOptions['storeDirectory']>) => Promise<MockAccountBinding>;
  installMockModels: (runtime: PreparationRuntime) => Promise<InstalledMockModels>;
  readEnvironmentSource: () => string;
  readSequenceContracts: () => SequenceContractOriginal;
  readAsset: (path: string) => string;
  retainUndispatchedRetirement: (original: ReturnType<typeof installLocalPreparationRegistry>["retireQuiescentUndispatched"],
    initial: ReturnType<typeof installLocalPreparationRegistry>["retireRetiringOriginal"],
    releaseModelSelection: NonNullable<EmbeddedInstallation["releaseRequestDomainAliases"]>) => void;
  retainReferenceRetirement: (original: () => void) => void;
}>;
type InstalledMockAnswers = Awaited<ReturnType<typeof loadInstalledProjectMockAnswers>>;
type InstalledMockModels = ReturnType<InstalledMockAnswers['bindModelsForRuntime']>;
type ConfiguredModelProviders = Awaited<ReturnType<typeof installConfiguredModelProviders>>;
type InstalledModelProvider = NonNullable<ReturnType<ConfiguredModelProviders['providers']['get']>>;
type RestoredInferOriginal = Parameters<typeof selectRestoredInferOccurrence>[0]['restored'];
type ModelSourceCoordinates = NonNullable<ReturnType<OrdinarySourceInstallation['modelSourceCoordinates']>>;
type ModelFault = Readonly<{code?: string; cause?: unknown}>;
type ModelProviderSelection = Parameters<typeof openNodeComposedInferProvider>[0]['selected'];
type ModelPreflight = NonNullable<ModelProviderSelection['physicalPreflight']>;
type ModelReadInstallation = ReturnType<typeof bindInferOriginalReadRecipe> | InstalledModelProvider['originalReadInstallation'];
type ModelRuntimeBorrow = ReturnType<typeof issueInferTrustedRuntimeView>;
type ModelRuntimeScope = Readonly<{
  view: ModelRuntimeBorrow; compiled: unknown; definition: unknown; graph: unknown; physical: InstalledModelProvider;
}>;
type EmbeddedInferMember = Omit<ModelProviderSelection, 'originalReadInstallation'> & Readonly<{
  components?: never;
  step: number; sourceCoordinates?: ModelSourceCoordinates; restoredRun?: RestoredInferOriginal;
  localMock?: boolean; originalMockInstallation?: unknown; deferredRestoredSegments?: boolean;
  serializationGraph?: unknown; selectedBounds?: unknown; egressFailure?: unknown;
  structuredPreflightRefusal?: Error;
  physicalOriginal?: InstalledModelProvider;
  providerBinding?: ReturnType<typeof admitInstalledModelProviderBinding>;
  originalReadInstallation?: ModelReadInstallation;
  requireEagerSdkStartup?: InstalledModelProvider['requireEagerSdkStartup'];
  rawCaptureSelection?: InstalledModelProvider['rawCaptureSelection'];
  reconcileResponse?: InstalledModelProvider['reconcileResponse'];
  currentProvider(): boolean;
  assertTrustedRuntime?: InstalledModelProvider['assertTrustedRuntime'];
  assertNewTrustedRuntime?(): void;
  bindTrustedRuntimeScope?(scope: unknown, compiled: unknown, definition: unknown, graph: unknown): ModelRuntimeBorrow;
  assertTrustedRuntimeScope?(scope: unknown, view: unknown, compiled: unknown, definition: unknown, graph: unknown): void;
  finishTrustedRuntimeScope?(scope: unknown, view: unknown, compiled: unknown, definition: unknown, graph: unknown): boolean;
}>;
type EmbeddedInferGroupMember = EmbeddedInferMember & Required<Pick<EmbeddedInferMember, 'finishTrustedRuntimeScope'>>;
type EmbeddedInferSelection = EmbeddedInferMember | (Partial<Omit<EmbeddedInferMember, 'components' | 'graph'>> &
  Readonly<{components: readonly EmbeddedInferGroupMember[]; graph: readonly unknown[]}>);
type MockAccountBinding = Awaited<ReturnType<typeof initializeOrdinaryMockAccount>>;
// The standard Account is selected only outside the Mock installation branch.
type ModelAccountTask = ReturnType<Awaited<ReturnType<typeof loadInstalledProjectModelTasks>>['originalsForRuntime']>[number];
type MockAccountOptions = Parameters<typeof initializeOrdinaryMockAccount>[0];
type MockEffectObservation = ReturnType<typeof observeInstalledMockEffectResources>;
type EffectResourceOriginal = Readonly<{
  prepared?: unknown; compilation?: unknown; allowed?: unknown; definition?: unknown; identity?: unknown;
  requestIdentity?: unknown; runDefinition?: Readonly<{identity: string}>;
}>;
type EffectResourceInput = EffectResourceOriginal & Readonly<{
  recovered?: EffectResourceOriginal; managedEffect?: EffectPlanRun;
}>;
type MockEffectRun = EffectResourceOriginal & {
  original: object; checkedRun: unknown; limits?: ReturnType<MockEffectObservation['limits']>;
  failure?: unknown; readmittedAllowed?: unknown; readmittedDefinition?: unknown;
};
type LocalFileEffectRun = Readonly<{
  prepared: unknown; requestId: string; definitionWire: string; original: object;
  limits: Readonly<Record<string, number>>;
}> & {checkedRun: unknown};
type BootstrapPort = ReturnType<typeof createNodeInProcessClientHost> &
  Readonly<{answerCheckpoint?: LocalCheckpointAnswer}>;
type InProcessInstall = Parameters<typeof createNodeInProcessClientHost>[0];
type RestoreInferArguments = Parameters<ReturnType<typeof runtimeCore>['publicationControl']['admitStoredClientInferRunOriginal']>;
type AcquisitionInspection = Readonly<{state: 'not_started'} |
  {state: 'completed_retained'; ref: WireRunRef; resultNames: readonly string[]} |
  {state: 'started_unknown'; ref: WireRunRef}>;
type EmbeddedPreparationRecord = {
  runtime?: PreparationRuntime; installation?: EmbeddedInstallation;
  input?: unknown; openOptions?: unknown; connectOptions?: unknown;
  openPathFailure?: Readonly<{cause: unknown}>; openWorkingDirectory?: string; openStateDirectory?: string;
  explicitMockSelection?: boolean; retireUndispatched?: () => void;
  project?: ProjectOriginal; projectProfile?: ReturnType<typeof selectInstalledProjectProfile>;
  mockPreparation?: Awaited<ReturnType<typeof prepareInstalledProjectMock>>;
  mockAnswers?: InstalledMockAnswers; mockModelProfile?: unknown; mockModels?: InstalledMockModels;
  projectSourcePreparation?: ProjectSourceOriginal;
  sourceManaged?: ManagedSourceInstallation; computeManaged?: ManagedComputeInstallation;
  hostJournal?: SelectedHostJournal;
  hostInitialization?: HostInitialization;
  sourceInitializationServices?: ReturnType<typeof createInstalledHostServices>;
  mockAccount?: MockAccountBinding;
  sourceInitializationSelection?: SourceInitializationSelection;
  declaredFileInstallationInventory?: ReturnType<typeof createDeclaredFileInstallationInventory>;
  managedSourceProfile?: ManagedProfile; mockSourceProfile?: InstalledMockSourceProfile;
  computeRuns?: WeakMap<object, EmbeddedComputeRun>;
  computeLiveRuns?: Set<LiveComputeRun>;
  computeRunObservations?: Map<string, EmbeddedComputeRun>;
};
type ActivationFailure = {
  cause: unknown; cleanupObserved: boolean; statusObserved: boolean; retryObserved: boolean;
  cleanup?: Readonly<{status?: unknown; retry?: unknown}>; status?: unknown; retry?: unknown;
};

// Keep this retirement callback outside the construction/current closure.
// Its binding retains only the existing Host bag and fixed frame; it must
// not prolong captured Request/Definition or restored material aliases across
// a consuming resource return after the current callback has been severed.
function retireEffectCaptureResourceFrame(record: EmbeddedPreparationRecord,
    liveRuns: Set<LiveComputeRun>, entry: EffectCaptureFrame, view: EffectCaptureView) {
  if (record.computeLiveRuns !== liveRuns || !liveRuns.has(entry) ||
      entry.resources !== view || entry.closed) {
    throw clientOperationError('ForeignEffectCaptureResources');
  }
  entry.resources = undefined; entry.closed = true;
  liveRuns.delete(entry);
}
import {admitCompletedEffectfulRecoveryRecord, retireCompletedEffectfulCapture,
  prepareEffectCaptureRecordHolding, releasePreparedResults, storeCompletedRunResultSet,
  withCaptureRecoveryResources} from
  '../host-common/completed-run-publication.mjs';
import {installNodeClientProgramPreparation, retainPreparedSubmissionFailure} from
  './client-program-preparation.mjs';
import {sourceAliasPublication, sourceAliasPublicationOriginal,
  retireSourceAliasPublicationOriginal} from './source-alias-publication.mjs';
import {installedModelEnvironment, readInstalledModelExecution, consumeInstalledModelPreparationRefusal,
  readInstalledModelDependencies, admitInstalledModelProviderBinding, installedModelDispatchReady} from
  './installed-model.mjs';
import {loadInstalledProjectConfiguration, installedProjectOriginalsForRuntime,
  retireInstalledProjectConfiguration}
  from './installed-project-configuration.mjs';
import {beginInitialControlInstallation, assertInitialControlInstallationCurrent,
  readInitialControlInstallationAsset, readInitialControlInstallationInput, readInitialControlInstallationModelSdk}
  from './node-initial-control-installation.mjs';
import {loadInstalledProjectModelTasks} from './installed-project-model-tasks.mjs';
import {installConfiguredModelProviders} from './installed-model-configuration.mjs';
import {loadInstalledProjectMockAnswers} from '../local-node/installed-project-mock-answers.mjs';
import {selectInstalledProjectProfile} from './installed-project-profile.mjs';
import {prepareInstalledProjectMock, installPreparedProjectMockSources, installedMockRequestRealization}
  from '../local-node/installed-project-mock.mjs';
import {createDeclaredFileInstallationInventory} from '../local-node/declared-file-installation.mjs';
import {prepareInstalledProjectLocalFiles, installPreparedProjectLocalFiles, LOCAL_FILES_DEFAULT_LIMITS}
  from '../connectors/local/host/installed-project-files.mjs';
import {installPreparedProjectLocalFileEffects}
  from '../connectors/local/host/installed-project-file-effects.mjs';
import {installPreparedProjectMockEffects, observeInstalledMockEffectResources}
  from '../local-node/installed-mock-row-effect.mjs';
import {installedRuntimeBundleCid} from './source-profile-json.mjs';
import {initializeOrdinaryMockAccount, mockAccountDirectory, prepareOrdinaryMockAccountSubjects}
  from './ordinary-mock-account.mjs';
import {isCanonicalJournalOpenFailure, ordinaryHostJournalInstallation} from './ordinary-host-journal.mjs';
import {bindInstalledManagedSources, prepareConfiguredSourceInputs, prepareConfiguredSourceMember}
  from './installed-managed-source.mjs';
import {prepareInstalledEffectManagedPlanRun, readInstalledEffectManagedPlanRun, finishInstalledEffectModelScope,
  installedEffectModelPreparation}
  from './installed-effect-managed-run.mjs';
import {prepareSourceManagedInstallation, assertSourceManagedInstallationCurrent,
  assertSourceManagedPreparationCurrent, prepareManagedComputeInstallation,
  assertManagedComputeInstallationCurrent, assertManagedComputePreparationCurrent,
  prepareProjectSourceManagedInstallation}
  from './node-source-managed-installation.mjs';
import {installNodeInferRun} from './installed-infer-run.mjs';
import {openNodeComposedInferProvider, finishNodeInferOriginalReadScopes,
  isModelCredentialRefusal} from './infer-operation.mjs';
import {bindInferOriginalReadRecipe} from './infer-original-installation.mjs';
import {installNodeModelContinuation} from './installed-model-continuation.mjs';
import {installedModelCheckpointDeferral, openInstalledModelAuthorization} from './client-checkpoint-model-authorization.mjs';
import {bindNodeModelCapturedInput, bindNodeModelContinuationCalls, bindNodeModelResumeAuthorization, bindNodeModelRunEvidence,
  bindNodeSourceCaptureFiles, nodeEffectCaptureModelJournalOriginal, nodeResumedModelJournalOriginal, readNodeModelCapturedInput, readNodeModelScopes,
  retireNodeModelSourceCaptureFiles, type NodeModelJournalOriginal} from './model-entry-journal.mjs';
import {openSourceCaptureFiles} from './local-continuation-evidence.mjs';
import {checkNodeSavedModelSourceAcquisition, inspectNodeSourcePhysicalStart, installNodeValuesPublicationBinding} from './client-values-first-write.mjs';
import {bindNodeModelWaitingCheckpoint} from './model-checkpoint-waiting-journal.mjs';
import {MAX_MODEL_INPUT_BYTES} from './installed-model-input-custody.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {assertInstalledModelPreflight, assertOriginalModelPlanReplay, assertRestoredModelRunSelection,
  originalModelPlanReplayRefusal, originalModelRunWire, prepareOriginalEffectReadCurrent, prepareOriginalEffectReadRequest,
  prepareRestoredModelEffectRequest, rejectModelPlanReplay, retainOriginalEffectInput,
  runWithEffectReadInput, runWithRestoredModelInput, selectedModelPlanRows, type ModelPlanBindings} from './installed-model-originals.mjs';
import {installNodeClientCheck} from './client-check.mjs';
import {snapshotInstalledCalendar, installedCalendarIdentityCid,
  installedCalendarSelection} from './installed-calendar.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {NodeSqliteRecordLoan} from '../host-common/sqlite-transaction.mjs';
import {installedRunWaitDecision, issueInstalledRunObservationKey,
  issueInstalledUnpublishedRunState} from
  '../host-common/run-state-observation.mjs';
import {installedEffectIdentity, installedEffectPaths, loadInstalledEffects,
  publishInstalledEffectProfile} from
  './installed-effect.mjs';
import {composeInstalledEffects, installedEffectFor, installedUpdateTargets,
  installedUpdateTargetDisclosure} from './installed-effect-inventory.mjs';
import {installedRowEffectDescriptors, validateInstalledUpdateOwnerSelections}
  from './installed-row-effect.mjs';
import {installUpdateTargetOriginals} from './installed-update-originals.mjs';
import {runUpdateSelectionCid, createUpdateTargetOriginalShapeControl}
  from './update-target-original-shape.mjs';
import {assertInstalledConnectorTable} from './installed-connectors.mjs';
import {isEffectPreparationRefusal, refusedEffectPreparation} from '../host-common/effect-preparation-result.mjs';
import {createInstalledEffectSite, installedEffectRecovery, installedEffectResumeLeaseMs, interruptedCompletionFailure,
  isEffectPreSendRefusal, runRecoveredJournalEffect,
  type JournalRecoveredStage} from './installed-effect-site.mjs';
import {bindDirectJournalEffectRowDispatch, bindRunJournalRecordedEffect, bindRunJournalEffectRecovery,
  isEffectJournalEvidenceAccessDenied, isEffectJournalResumeClaimStale, type RunJournalRowDispatch} from './installed-row-effect-physical-route.mjs';
import {installedTableCatalogObservation} from './installed-table-effect.mjs';
import {checkpointView} from './checkpoint-runtime.mjs';
import {installedSourceIdentity, installedSourcePaths, loadInstalledSources,
  installedSourceFor, installedSourceReadAccesses, installedSourceReadBindings,
  prepareInstalledSourceCheckpointInventory, publishInstalledSourceProfile} from
  './installed-source.mjs';
import {installedEffectCapturePorts, type SourceEffectInstallation, type SourceEffectRuntime} from './installed-source-inventory.mjs';
import {createDiagnosticObserver} from
  '../host-common/diagnostic-observer.mjs';
import {createClientHttpHandler, EffectResumeAuthorizationDenied} from './client-http.mjs';
import {finishResponse, startResponse} from '../host-common/http-server-operations.mjs';
import {createNodeInProcessClientHost} from './in-process-client.mjs';
import {installHostObservation, observationTraceParent,
  captureManagedRunObservation, projectEffectPreflightFailure} from '../host-common/observation.mjs';
import {effectApplyPreflightFailureObservation, prepareAuthorizedDirectEffectSet} from './effect-run-apply.mjs';
import {installLocalHostStore, installNodeValuesClientDispatchOwner, type PrepareDispatchAcquisition,
  installNodeRelationSampleStart, installNodeRelationSampleDebugEntry} from './client-dispatch-owner.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {hasCanonicalHostDatabase, rejectCanonicalHostState} from './canonical-host-root.mjs';
import {originalInitialControlClose, retainInstalledHostInitializationFailure, retainInstalledHostRuntimeFailure} from
  './installed-host-cleanup.mjs';
import {issueInferTrustedRuntimeView, checkInferTrustedRuntimeView,
  forgetInferTrustedRuntimeView, associateInferTrustedStartupView,
  requireInferTrustedStartupView, borrowInferTrustedStartupView,
  forgetInferTrustedStartupView, bindInferTrustedStore,
  checkInferTrustedStore, bindInferTrustedSdkStaticModules,
  checkInferTrustedSdkStaticModules, checkInferTrustedSdkEagerModules} from './infer-trusted-runtime-view.mjs';
import {verifyInstalledConnectorBindings} from
  './installed-check-environment.mjs';
import {bindNodeResultAccess, installNodeResultAccessService, bindNodeJournalReadFunding,
  installNodeValuesDeliveryAttempt, installNodeValuesResultDescription, installNodeValuesResultDelivery,
  installResultAccessAuthority} from './result-access.mjs';
import {installRunStateAuthority, installRunStateService,
  authorizeRunStateRequest, inspectAuthorizedRunState, observeAuthorizedRunState} from '../host-common/run-state-access.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {decodeJournalWord64, encodeJournalWord64, journalNonnegativeI64, selectLocalNodeReadClock} from '../host-common/runtime-result-delivery-control.mjs';
import {prepareHostJournalInstallation} from './node-host-journal-installation.mjs';
import {enableNodeCompileCache} from './compile-cache.mjs';
import * as publicationStoreModule from '../store-local/prepared-publication-store-ownership.mjs';
import type {installLocalSnapshotStore} from
  '../local-node/retained-store.mjs';
import {installCombinedCheckpointReads} from './client-checkpoint-review.mjs';
import {createAuthorizationDecisionBudget} from '../host-common/authorization-gate.mjs';
import {admitInstalledCheckpointSettings, checkpointSigner, hasInstalledCheckpointOptions, hasInstalledCheckpointSettings,
  openInstalledEffectCheckpointAuthorization, type InstalledCheckpointAuthorization,
  selectInstalledCheckpointProfile, installedCheckpointLimits, signedCheckpointProofs, withCombinedCheckpointDecision,
  withCombinedEffectDecision,
  hasInstalledHostDecider, installedHostDeciderOptions} from './client-checkpoints.mjs';
import type {EffectAuthorizationJournal} from './client-checkpoints.mjs';
import {ExecutionAuthorizationError, requireAuthorizedDispatch} from '../host-common/authorization-gate.mjs';
import {checkpointRoles, installedEffectApprovalClaims, trustedReviewers, type EffectTarget} from './client-checkpoint-admission-inputs.mjs';
import {createLocalCheckpointAnswer, createLocalSigningOriginalReader} from './local-checkpoint-answer.mjs';
import {installClientOwnerObservations} from './client-owner-observations.mjs';
import {installClientStaticEffectExplanation, installClientStaticPlan, type ReadStaticPlan} from './client-interactive-plan.mjs';
import type {ReadStaticExplanation} from './client-interactive-plan.mjs';
import {installClientRunInspect} from './client-run-inspect.mjs';
import {createClientOwnerCursorCodec} from './client-owner-cursor.mjs';
import {bindSavedEffectObservations} from './client-effect-observations.mjs';
import {assertEffectTargetReadBinding, effectTargetReadContinuation, isEffectTargetReadRefusal} from
  './effect-target-read-continuation.mjs';
import {EFFECT_TARGET_CONTINUATION} from './effect-target-read-inventory.mjs';
import {canonicalJson, contentCid, createLocalAuthorizationGate,
  observeInstalledAccount} from './local-account-config.mjs';
import {createLocalReadAuthorizations, createLocalReadConnectionAuthorization} from './local-result-authorization.mjs';
import type {prepareCanonicalStandardAccount} from './ordinary-local-account.mjs';
import {localContractLimits, localOutputLimits,
  sourceFreeValuesPlan, sourceFreeValuesAdmissionEvidence, sourceFreePlanOriginal, sourceFreePlanExplanation,
  sourceFreePlanExecutionOwner, sourceFreeTaskPlan, prepareTimedClientInvocation,
  sourceFreeEffectPublicationPlanOriginal, acquiredEffectPublicationAdmission,
  openSourceFreeEffectComputation,
  acquiredTaskRunAdmission, inferTaskRunAdmission, restoreInferTaskRunAdmission, selectRestoredInferOccurrence, serializationTaskRunAdmission,
  selectInstalledSerializationGraph} from
  './local-values-plan.mjs';
import {installNodeContentRun} from './installed-content-run.mjs';

const packageRoot = fileURLToPath(new URL('../../', import.meta.url));
const require = createRequire(import.meta.url);

const runtimeUrl = new URL('../../_build/js/release/build/' +
  'connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const now = () => new Date().toISOString();
const cid = (value: unknown) => `sha256:${createHash('sha256')
  .update(JSON.stringify(value)).digest('hex')}`;
const plus = (date: string, milliseconds: number) => new Date(Date.parse(date) +
  milliseconds).toISOString();
const clientOperationError = (code: string, cause?: unknown) => Object.assign(
  new Error(code, cause === undefined ? undefined : {cause}), {code});
// The installed source-free Debug policy is canonical configuration. Common
// admits it again alongside the original Run's compiled map and intent.
const sourceFreeDebugProfile = '{"execution":{"breakpoints":[],"default_until":"terminal","guards":null,' +
  '"stop_on_entry":true},"retain":{"samples":{"capture_scope":"all_outputs","graph":{"max_edges":0,' +
  '"max_nodes":0},"max_artifacts":128,"max_bytes":"4096","max_items":50,"required":false,' +
  '"strategy":"execution_prefix","targets":[],"ttl_seconds":3600,"vectors":{"max_components_per_item":1}}},' +
  '"self_cid":"sha256:f8cdf1df2fd3f2565070da9f518f15a1dbb7fa58df602c2bdfcfd3638e119438",' +
  '"version":"actql-control-profile/0.1"}';
const profiles = createEmbeddedHostRegistry(sameEmbeddedInstallation);

// Only the actual selected startup may retain this original module operation.
// It checks the existing registry's original candidate/Host, not a caller
// callback, DATA/CID, eight-reference view or capacity/authority declaration.
export function assertInitialControlHostPreparation(originals: unknown): asserts originals is HostStartupOriginals {
  if ((originals as HostStartupOriginals | undefined)?.supplier !== openPreparedInstalledHost ||
      (originals as HostStartupOriginals | undefined)?.moduleLifetime !== import.meta) {
    throw clientOperationError('InstalledHostPreparationChanged');
  }
  profiles.assertPreparation((originals as HostStartupOriginals).host, (originals as HostStartupOriginals).installation,
    (originals as HostStartupOriginals).generation);
}

// Retained Run Resource currentness is distinct from new preparation. The
// manager must establish its exact adopted Run before using this identity
// projection; closing ingress does not retire that original Host generation.
export function assertRetainedSourceManagedHost(originals: unknown): undefined {
  if ((originals as HostStartupOriginals | undefined)?.supplier !== openPreparedInstalledHost ||
      (originals as HostStartupOriginals | undefined)?.moduleLifetime !== import.meta) {
    throw clientOperationError('InstalledHostPreparationChanged');
  }
  profiles.assertRetainedPreparation((originals as HostStartupOriginals).host,
    (originals as HostStartupOriginals).installation, (originals as HostStartupOriginals).generation);
}

// The actual selected startup captures this fixed operation, not a caller
// predicate. Its installation phase may check the original Host before a
// request exists. A request phase additionally requires that SAME pending
// in-process request; neither check issues Source capacity or authority.
export function assertSourceManagedHostPreparation(originals: unknown,
    originalOwnedRequest?: object) {
  assertInitialControlHostPreparation(originals);
  if (originalOwnedRequest !== undefined) {
    profiles.assertSourceRequest(originals.host, originals.installation,
      originals.generation, originalOwnedRequest);
  }
}

// Fixed namespace projection for the actual selected Host/Journal supplier.
// The same registry entry retained these originals before root-format I/O;
// copied paths, matching CIDs or this record alone cannot issue a facility.
export function readHostJournalPreparation(originals: unknown) {
  assertInitialControlHostPreparation(originals);
  return profiles.hostJournalPreparation(originals.host, originals.installation,
    originals.generation) as JournalPreparationOriginal;
}

// Captured only by the selected startup owner after the original Host is known.
export function prepareSelectedHostJournal(originals: unknown, assertStartupCurrent: () => void) {
  assertInitialControlHostPreparation(originals);
  readHostJournalPreparation(originals).assertCurrent();
  return prepareOrdinaryHostJournal(originals, assertStartupCurrent);
}

function installedResultEvidenceKey({effectInstallation, mockAccount}:
    Pick<HostStartupInstallation, 'mockAccount'> &
    Readonly<{effectInstallation?: Readonly<{privateEvidenceKey?: Uint8Array}>}>) {
  return effectInstallation?.privateEvidenceKey ?? mockAccount?.evidenceKey.key;
}

// Only the fixed startup calls this after the same pending SDK request has
// produced its opaque checked Program. Bounds DATA cannot issue its service.
export function readHostResultPublicationRunRequirements(originals: unknown, prepared: object) {
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  const moon = ((originals as HostStartupOriginals).installation as HostStartupInstallation).projectRuntime;
  const resultCount = moon.clientProgramResultCount(prepared);
  const maxRows = moon.clientProgramValuesMaxRows(prepared);
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  return Object.freeze({resultCount, maxRows, maxContractBytes: localContractLimits.maxWireBytes});
}

export function readHostEffectResultPublicationRunRequirements(originals: unknown, prepared: object) {
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  const moon = ((originals as HostStartupOriginals).installation as HostStartupInstallation).projectRuntime;
  const resultCount = moon.clientProgramEffectResultCount(prepared);
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  return Object.freeze({resultCount, maxRows: localOutputLimits.maxRows,
    maxContractBytes: localContractLimits.maxWireBytes});
}

// Same live ingress lineage only. Copies, CIDs and retained cold DATA cannot
// recreate a pending request or issue its Source installation/child.
export function originalSourceManagedHostRequest(originals: unknown, derivedRequest: object) {
  assertSourceManagedHostPreparation(originals);
  return profiles.originalSourceRequest((originals as HostStartupOriginals).host,
    (originals as HostStartupOriginals).installation, (originals as HostStartupOriginals).generation, derivedRequest);
}

// The selected Source Root captures this fixed original projection. A copied
// packet, equal configuration or public view cannot reconstruct the private
// registry's same Host/installation/generation association.
export function readInstalledMockPreparation(originals: HostStartupOriginals) {
  assertSourceManagedHostPreparation(originals);
  const retained = profiles.mockPreparation(originals.host, originals.installation,
    originals.generation) as ProjectMockRetention;
  if (retained.view === undefined) throw clientOperationError('InstalledMockPreparationUnavailable');
  return retained.view.originalsForRuntime(retained.runtime);
}

// This exact Connector factory result is retained by the existing Host before
// preparing its service. Equal connection text or a caller's view cannot
// replace the same issued Project/runtime association.
export function readInstalledProjectSourcePreparation(originals: HostStartupOriginals) {
  assertSourceManagedHostPreparation(originals);
  const {projectSourcePreparation, projectRuntime, project} = originals.installation as EmbeddedInstallation &
    {project?: ProjectOriginal; projectRuntime: BootstrapRuntime};
  if (projectSourcePreparation === undefined || project === undefined) {
    throw clientOperationError('InstalledProjectSourcePreparationUnavailable');
  }
  const bundle = projectSourcePreparation.originalsForRuntime(projectRuntime);
  if (bundle.project !== installedProjectOriginalsForRuntime(project, projectRuntime)) {
    throw clientOperationError('ForeignInstalledProjectSourcePreparation');
  }
  return bundle;
}

// Static contract strings belong to the same installed Host, not each Run.
// The private installation bag is cut only after successful final retirement.
function installedManagedRunContracts(originals: HostStartupOriginals) {
  const installation = originals.installation as HostStartupInstallation;
  const retained = installation.managedRunContracts;
  if (retained !== undefined) {
    if (retained.initialControl !== installation.initialControl) {
      throw clientOperationError('ForeignInstalledManagedRunContracts');
    }
    return retained;
  }
  const aoa = JSON.parse(readInitialControlInstallationAsset(
    installation.initialControl, originals, 'spec/contracts/actql-aoa.json'));
  const contracts = Object.freeze({initialControl: installation.initialControl,
    values: JSON.stringify(aoa.execution_contracts['REL.values']),
    expression: JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
    ordered: JSON.stringify(aoa.execution_contracts['REL.derive.ordered'])});
  installation.managedRunContracts = contracts;
  return contracts;
}

// Installed Root owns the exact interpreted sequence contracts. The funded
// preparation route requires this retained nominal admission, not a mutable
// process cache hit or re-interpretation under a per-request borrowed quote.
export function prepareInstalledSequenceContractOriginal(originals: unknown) {
  assertSourceManagedHostPreparation(originals);
  const installation = (originals as HostStartupOriginals).installation as HostStartupInstallation;
  const moon = installation.projectRuntime;
  const old = installation.sequenceContractOriginal;
  if (old !== undefined) {
    if (old.moon !== moon || old.control !== installation.initialControl) {
      throw clientOperationError('ForeignInstalledManagedRunContracts');
    }
    return old;
  }
  if (typeof moon?.clientPrepareInstalledSequenceContracts !== 'function' ||
      typeof moon?.clientPrepareInstalledCompilationManifests !== 'function') {
    throw clientOperationError('NodeManagedRunRuntimeUnavailable');
  }
  // Shared compiler manifests are admitted during fixed installation, not
  // lazily constructed under a later request's preparation reservation.
  checked(moon.clientPrepareInstalledCompilationManifests());
  const registry = readInitialControlInstallationAsset(installation.initialControl,
    originals, 'spec/dependencies/aoa-pipeline-registry.json');
  const contracts = installedManagedRunContracts(originals as HostStartupOriginals);
  const admission = checked(moon.clientPrepareInstalledSequenceContracts(registry,
    contracts.values, contracts.expression, contracts.ordered)) as InstalledSequenceAdmission;
  const original = Object.freeze({moon, control: installation.initialControl,
    registry, contracts, admission});
  installation.sequenceContractOriginal = original;
  return original;
}

// The real Root already retained the separate managed-Compute premise before
// the packet snapshot. This exact checked original supplies only the existing
// Core inventory for its bounds check, never a replacement issuer or Ledger.
export function readSourceManagedRunRequirements(originals: HostStartupOriginals, checkedPrepared: object) {
  return readSourceManagedRunRequirementsOwned(originals, checkedPrepared);
}

// Project the SAME plan retained before the Node supplier acquires its parent.
// A six-number match cannot upgrade the former Compute-only Effect route.
export function readSourceManagedEffectRunRequirements(originals: HostStartupOriginals, checkedPrepared: object, operationPlan: unknown) {
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, checkedPrepared);
  const installation = (originals as RequirementsOriginals).installation, moon = installation.projectRuntime;
  const run = installation.computeRuns?.get(checkedPrepared);
  if (run === undefined || run.runtime !== moon || run.prepared !== checkedPrepared || run.closed ||
      run.preparationKind !== 'effect-plan' || run.operationPlan !== operationPlan ||
      typeof moon?.clientProgramInstalledEffectManagedPlanRequirements !== 'function') {
    throw clientOperationError('NodeManagedRunAdmissionUnavailable');
  }
  const limits = moon.clientProgramInstalledEffectManagedPlanRequirements(operationPlan);
  if (!Array.isArray(limits) || limits.length !== 6 ||
      limits.some(value => typeof value !== 'bigint' || value < 0n) ||
      limits.slice(0, 3).some(value => value > 2147483647n)) throw clientOperationError('InvalidHostRuntimeResult');
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, checkedPrepared);
  if (installation.computeRuns?.get(checkedPrepared) !== run || run.closed || run.operationPlan !== operationPlan) {
    throw clientOperationError('ForeignInstalledEffectManagedRun');
  }
  return Object.freeze({planningWork: Number(limits[0]), attempts: Number(limits[1]),
    holdings: Number(limits[2]), transferBytes: limits[3], retainedBytes: limits[4], executionBytes: limits[5]});
}

function readSourceManagedRunRequirementsOwned(originals: HostStartupOriginals, checkedPrepared: object) {
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, checkedPrepared);
  const {initialControl, projectRuntime: moon} = (originals as RequirementsOriginals).installation;
  if (moon.clientProgramAcquisitionCount(checkedPrepared) === 0) {
    // A Source installation also owns its joint Compute purpose. The exact
    // checked zero-capture graph, not the configured Source count, selects
    // empty acquisition inputs on that same original parent.
    return readManagedComputeRunRequirements(originals, checkedPrepared);
  }
  const projectSources = (originals as RequirementsOriginals).installation.projectSourcePreparation === undefined ? undefined :
    readInstalledProjectSourcePreparation(originals);
  const retained = projectSources === undefined ? profiles.mockPreparation(originals.host,
    (originals as RequirementsOriginals).installation, originals.generation) as ProjectMockRetention | undefined : undefined;
  const requirements = moon.clientProgramInstalledManagedRunRequirements;
  if ((projectSources === undefined && retained!.runtime !== moon) || initialControl === undefined ||
      typeof requirements !== 'function') {
    throw clientOperationError('NodeManagedRunAdmissionUnavailable');
  }
  const bundle = projectSources ?? retained!.view!.originalsForRuntime(moon);
  const asset = (path: string) => readInitialControlInstallationAsset(initialControl, originals, path);
  const contracts = installedManagedRunContracts(originals);
  // Each selected physical child reads its original complete bounded file
  // once. Its original raw bytes remain charged alongside decoded/captured
  // rows; this is not a byte total sampled from the successful template.
  const documentBytes = 1048576n;
  const declarations = [], transferBytes = [], executionBytes = [];
  const count = moon.clientProgramAcquisitionCount(checkedPrepared);
  if (!Number.isSafeInteger(count) || count < 1 || count > 32) {
    throw clientOperationError('InstalledSourcePreparationMismatch');
  }
  const prepareRequirement = moon.clientProgramPrepareLocalQueryRequirement;
  const registry = prepareInstalledSequenceContractOriginal(originals).admission;
  for (let stage = 0; stage < count; stage++) {
    // Both Mock and configured Sources follow the checked capture inventory,
    // not installation order. Repeated views retain separate occurrence slots.
    const requirement = checked(Reflect.apply(prepareRequirement!, moon,
      [checkedPrepared, stage, 0, registry, contracts.values, contracts.expression, contracts.ordered]));
    const sourceRef = moon.clientProgramQueryRequirementSourceRef(requirement);
    const matches = bundle.sources.filter(source =>
      JSON.parse(source.wire).views.some((view: {source_ref?: unknown}) => view.source_ref === sourceRef));
    if (matches.length !== 1) throw clientOperationError('InstalledSourcePreparationMismatch');
    const source = matches[0];
    declarations.push(source.declaration);
    const installed = projectSources === undefined ? undefined
      : source as NonNullable<typeof projectSources>['sources'][number];
    if (installed === undefined) {
      transferBytes.push(documentBytes);
      executionBytes.push(documentBytes);
    } else {
      const transport = typeof sourceRef === 'string' ? installed.csvTransports[sourceRef] : undefined;
      transferBytes.push(transport?.transferBytes ?? BigInt(installed.limits.maxPages) * BigInt(installed.limits.maxPageBytes));
      executionBytes.push(transport?.executionBytes ?? BigInt(installed.limits.maxPageBytes));
    }
  }
  const limits = checked(Reflect.apply(requirements, moon, [
    checkedPrepared, declarations,
    asset('spec/contracts/actql-query-acquisition.json'),
    asset('spec/contracts/actql-query-process-evidence.json'),
    transferBytes, executionBytes,
    prepareInstalledSequenceContractOriginal(originals).admission,
    contracts.values, contracts.expression, contracts.ordered]));
  if (!Array.isArray(limits) || limits.length !== 6 ||
      limits.some(value => typeof value !== 'bigint' || value < 0n) ||
      limits.slice(0, 3).some(value => value > 2147483647n)) {
    throw clientOperationError('InvalidHostRuntimeResult');
  }
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, checkedPrepared);
  if (projectSources === undefined) retained!.view!.originalsForRuntime(moon);
  else if (readInstalledProjectSourcePreparation(originals) !== projectSources) {
    throw clientOperationError('ForeignInstalledProjectSourcePreparation');
  }
  return Object.freeze({planningWork: Number(limits[0]), attempts: Number(limits[1]),
    holdings: Number(limits[2]), transferBytes: limits[3],
    retainedBytes: limits[4], executionBytes: limits[5]});
}

// Original immutable installed context for the funded ordinary preparation
// driver. Shared catalog/contracts remain this installation's dependencies.
export function retireSourceManagedInitialPreparation(originals: unknown, prepared: unknown): undefined {
  assertSourceManagedHostPreparation(originals);
  const retire = ((originals as HostStartupOriginals).installation as
    Readonly<{retireInitialPreparation?: (value: unknown) => void}>).retireInitialPreparation;
  if (typeof retire !== 'function') throw clientOperationError('InstalledSourcePreparationCleanupPending');
  retire(prepared);
}

export function readLocalPreparationContext(originals: HostStartupOriginals) {
  assertSourceManagedHostPreparation(originals);
  const installation = originals.installation as EmbeddedInstallation;
  const context = installation.closedValuesPreparationContext;
  if (context === undefined || context.runtime !== installation.projectRuntime ||
      context.control !== installation.initialControl ||
      installation.sequenceContractOriginal === undefined) return undefined;
  const rows = Object.getOwnPropertyDescriptor(context, 'valuesMaxRows');
  if ((rows !== undefined && !Object.hasOwn(rows, 'value')) ||
      rows?.value !== installation.valuesMaxRows) {
    throw clientOperationError('NodeLocalPreparationAdmissionUnavailable');
  }
  const work = Object.getOwnPropertyDescriptor(context, 'sourceFreeMaxWork');
  if ((work !== undefined && !Object.hasOwn(work, 'value')) ||
      work?.value !== installation.sourceFreeMaxWork) {
    throw clientOperationError('NodeLocalPreparationAdmissionUnavailable');
  }
  const memory = Object.getOwnPropertyDescriptor(context, 'requestMemory');
  if ((memory !== undefined && !Object.hasOwn(memory, 'value')) ||
      memory?.value !== installation.requestMemory) {
    throw clientOperationError('NodeLocalPreparationAdmissionUnavailable');
  }
  const mode = Object.getOwnPropertyDescriptor(context, 'retainedRelationOutput');
  if (mode === undefined || !Object.hasOwn(mode, 'value') || typeof mode.value !== 'boolean' ||
      mode.value !== installation.retainedRelationOutput) {
    throw clientOperationError('NodeLocalPreparationAdmissionUnavailable');
  }
  return context;
}

// Checked Source-slot coordinates are DATA from the original Core inventory.
// A slot indexes Source custody; its Compute task remains a separate field.
function installedDirectSourceCoordinates(moon: Pick<ManagedRequirementsRuntime,
    'clientProgramDirectSourceCoordinates' | 'clientProgramAcquisitionCount'>, prepared: object) {
  if (typeof moon.clientProgramDirectSourceCoordinates !== 'function') {
    throw clientOperationError('NodeManagedRunRuntimeUnavailable');
  }
  const coordinates = checked(moon.clientProgramDirectSourceCoordinates(prepared));
  if (!Array.isArray(coordinates) || coordinates.length !== moon.clientProgramAcquisitionCount(prepared) ||
      coordinates.some((value, slot) => !Array.isArray(value) || value.length !== 4 || value[2] !== slot ||
        value.some(item => !Number.isSafeInteger(item) || item < 0))) {
    throw clientOperationError('InstalledSourcePreparationMismatch');
  }
  return coordinates as readonly DirectSourceCoordinates[];
}

// Same original Source inventory serves its retained Plan and legacy purpose
// quote. A Source capacity is immutable DATA; it grants neither a read nor a
// second Resource Run. Actual source readers retain their existing authority.
function retainedManagedCaptureInventory(originals: HostStartupOriginals, run: EmbeddedComputeRun,
    serialization?: unknown) {
  const installation = (originals as RequirementsOriginals).installation;
  const moon = installation.projectRuntime;
  const prepared = run.prepared!;
  const inventory = run.captureInputInventory ??= moon.clientProgramCaptureInputInventory();
  return moon.clientProgramReadCaptureInputInventory(inventory, prepared, run.request, run.queryTimePreparation,
    () => prepareInstalledSequenceContractOriginal(originals).admission, run, run.sourceProfile, run.runtime,
    () => ({registered: installation.computeRuns?.get(prepared), profile: installation.managedSourceProfile,
      runtime: installation.projectRuntime, closed: run.closed, failed: Object.hasOwn(run, 'failure')}),
    ref => installedSourceFor(run.sourceProfile as Parameters<typeof installedSourceFor<CaptureAdapter>>[0], ref),
    adapter => installedEffectCapturePorts(moon, adapter)[0],
    (adapter, requirement) => adapter.managedCaptureCapacity(requirement),
    (adapter, sourceSelection, installedContracts) => adapter.managedWholeSourceCapacity?.({
      preparedProgram: prepared, sourceSelection, installedContracts, serialization}));
}

export function returnManagedCaptureInventory(run: EmbeddedComputeRun) {
  const original = run.captureInputInventory;
  if (original !== undefined) {
    (run.runtime as PreparationRuntime & CaptureInventoryRuntime).clientProgramReturnCaptureInputInventory(original);
  }
}

// Reuse the same checked per-graph projection for fresh and restored inputs.
// These quantities do not issue a reservation, current authority or a Run.
function retainRequestModelBoundsAndBudget(moon: Readonly<{
  clientProgramPreparedComposedInferBounds(occurrence: unknown, graph: unknown): unknown;
  clientProgramComposedInferRetainedLimits(bounds: unknown): unknown;
}>, count: number, model: LocalModelPlan) {
  // Retain the actual selected opaque Limits before the module/Plan frame.
  // The nine fixed DATA fields are the existing consumer suffix, not the
  // Model Ledger totals and not a repeat of the old fifteen-number quote.
  model.selectedBounds = model.selection?.selectedBounds ??
    checked(moon.clientProgramPreparedComposedInferBounds(model.occurrence, model.graph));
  const limits = moon.clientProgramComposedInferRetainedLimits(model.selectedBounds);
  if (!Array.isArray(limits) || limits.length !== 9 ||
      limits.some(value => typeof value !== 'bigint' || value < 0n || value > 9223372036854775807n) ||
      limits.slice(6).some(value => value > 2147483647n)) throw clientOperationError('InvalidHostRuntimeResult');
  const physical = model.originalReadInstallation;
  if (physical !== undefined && (count === 2 ||
      typeof model.control[count === 1 ? 'prepareCheckedClientRequestNodeModelCapturePlan'
        : 'prepareCheckedClientRequestNodeModelSourceFreePlan'] !== 'function')) {
    throw clientOperationError('NodeManagedRunRuntimeUnavailable');
  }
  // The installed Node read's declared complete envelope stays beside its
  // actual Graph/Request originals. Native Plan validation preserves the
  // checked non-byte dimensions and refuses insufficient physical extents.
  model.budget = Object.freeze({bootstrapRetainedBytes: limits[0], bootstrapExecutionBytes: limits[1],
    readRetainedBytes: physical === undefined ? limits[2] : physical.nodeInstallation.layout.retained_bytes,
    readExecutionBytes: physical === undefined ? limits[3] : physical.nodeInstallation.layout.execution_bytes,
    modelRetainedBytes: physical === undefined ? limits[4] : physical.modelRetainedBytes,
    modelExecutionBytes: physical === undefined ? limits[5] : physical.modelExecutionBytes,
    maxReservations: physical === undefined ? Number(limits[6]) : Math.max(Number(limits[6]), physical.bootstrap.maxReservations),
    maxHoldings: physical === undefined ? Number(limits[7]) : Math.max(Number(limits[7]), physical.bootstrap.maxHoldings),
    maxDelegations: physical === undefined ? Number(limits[8]) : Math.max(Number(limits[8]), physical.bootstrap.maxDelegations)});
}

// The same Request invokes this while its Model construction input is live.
// Complete physical backing belongs before this call; the retained Bounds,
// capacities and module below are originals, not an allocation permission.
function prepareRequestMockModelPlan(originals: HostStartupOriginals | undefined, run: EmbeddedComputeRun,
    model: LocalModelPlan, compilation: unknown, parent: unknown, input: unknown) {
  const {projectRuntime: moon, initialControl, retainedRelationOutput} = originals!.installation as
    RequirementsInstallation & Readonly<{projectRuntime: MockModelPlanRuntime}>;
  const current = () => {
    assertSourceManagedHostPreparation(originals);
    if (parent === undefined || input === undefined || run.runtime !== moon || run.closed ||
        Object.hasOwn(run, 'failure') || run.model !== model ||
        (originals!.installation as EmbeddedInstallation).computeRuns?.get(run.prepared!) !== run) {
      throw clientOperationError('ForeignInstalledModelPreparation');
    }
    originalSourceManagedHostRequest(originals!, run.prepared!);
  };
  current();
  const installed = prepareInstalledSequenceContractOriginal(originals!), contracts = installed.contracts;
  if (installed.moon !== moon || installed.control !== initialControl ||
      typeof retainedRelationOutput !== 'boolean' || model.control !== runtimeCore(moon).publicationControl ||
      typeof moon.clientProgramPreparedComposedInferBounds !== 'function' ||
      typeof moon.clientProgramComposedInferRetainedLimits !== 'function') {
    throw clientOperationError('NodeManagedRunRuntimeUnavailable');
  }
  const count = moon.clientProgramAcquisitionCount(run.prepared!);
  if (count !== 0 && count !== 1 && count !== 2) throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
  if (model.components !== undefined) {
    const members = model.components, selected = model.selection?.components;
    let moduleName: 'prepareCheckedClientRequestModelsSourceFreeComponentModule' |
      'prepareCheckedClientRequestModelsProviderComponentCaptureModule' |
      'prepareCheckedClientRequestModelsDuckDBComponentCaptureModule' = count === 0 ? 'prepareCheckedClientRequestModelsSourceFreeComponentModule'
      : 'prepareCheckedClientRequestModelsProviderComponentCaptureModule';
    if (!Array.isArray(members) || !Object.isFrozen(members) || members.length < 2 ||
        !Array.isArray(selected) || selected.length !== members.length || !Array.isArray(model.graph) ||
        model.graph.length !== members.length || members.some((member, index) =>
          member.group !== model || member.selection !== selected[index] || member.graph !== (model.graph as readonly unknown[])[index] ||
          member.occurrence !== selected[index].occurrence || member.serializationGraph !== undefined ||
          member.originalReadInstallation !== selected[index].originalReadInstallation || member.component !== undefined) ||
        count === 0 && typeof model.control[moduleName] !== 'function') {
      throw clientOperationError('InstalledModelGroupPreparationUnavailable');
    }
    const nodePhysicalGroup = members.some(member => member.originalReadInstallation !== undefined);
    if (nodePhysicalGroup && (count !== 0 ||
        members.some(member => member.originalReadInstallation === undefined))) {
      throw clientOperationError('InstalledModelGroupPreparationUnavailable');
    }
    const planName = nodePhysicalGroup ? 'prepareCheckedClientRequestNodeModelsSourceFreePlan'
      : count === 0 ? 'prepareCheckedClientRequestModelsSourceFreePlan' : 'prepareCheckedClientRequestModelsCapturePlan';
    if (typeof model.control[planName] !== 'function') {
      throw clientOperationError('InstalledModelGroupPreparationUnavailable');
    }
    for (const member of members) retainRequestModelBoundsAndBudget(moon, count, member);
    current();
    let sourceArguments: unknown[] = [];
    if (count > 0) {
      if (run.sourceProfile !== (originals!.installation as EmbeddedInstallation).managedSourceProfile ||
          typeof moon.clientProgramRequestModelDirectSourceCoordinates !== 'function') {
        throw clientOperationError('InstalledModelSourcePreparationUnavailable');
      }
      const coordinates = checked(moon.clientProgramRequestModelDirectSourceCoordinates(parent, input));
      if (!Array.isArray(coordinates) || coordinates.length !== count) throw clientOperationError('InstalledSourcePreparationMismatch');
      const sources: MockModelSourceSelection[] = [];
      for (const coordinate of coordinates) {
        const selected = checked(moon.clientProgramSelectInstalledSourceInput(run.prepared!, run.request, coordinate[0], coordinate[1]));
        if (moon.clientProgramSelectedSourceInputKind(selected) !== 'query') throw clientOperationError('InstalledModelSourcePreparationUnavailable');
        const sourceRef = moon.clientProgramSelectedSourceInputRef(selected);
        const adapter = installedSourceFor(run.sourceProfile as Parameters<typeof installedSourceFor<MockModelSourceAdapter>>[0], sourceRef!);
        if (typeof adapter?.managedEffectPlanSelection !== 'function') throw clientOperationError('InstalledModelSourcePreparationUnavailable');
        const source = adapter.managedEffectPlanSelection(undefined, sourceRef); current();
        const native = source?.nativeSource;
        if ((source?.declaration === undefined) === (native === undefined) ||
            native === undefined && source!.provider === undefined ||
            typeof source!.transferBytes !== 'bigint' || source!.transferBytes < 0n ||
            typeof source!.executionBytes !== 'bigint' || source!.executionBytes < 0n ||
            native !== undefined && (count !== 1 || native === null || !Object.isFrozen(native) ||
              native.sourceRef !== sourceRef || source!.provider !== undefined ||
              ![native.sourceRef, native.schema, native.table].every(value => typeof value === 'string' && value.length > 0) ||
              !Array.isArray(native.contracts) || !Object.isFrozen(native.contracts) || native.contracts.length !== 3 ||
              native.contracts.some(value => typeof value !== 'string' || value.length === 0))) {
          throw clientOperationError('InstalledModelSourcePreparationUnavailable');
        }
        sources.push(source!);
      }
      const native = sources[0].nativeSource;
      if (native !== undefined) {
        moduleName = 'prepareCheckedClientRequestModelsDuckDBComponentCaptureModule';
        if (typeof moon.clientProgramPrepareRequestModelsDuckDBComponentCaptureModule !== 'function' ||
            typeof model.control[moduleName] !== 'function') {
          throw clientOperationError('InstalledModelSourcePreparationUnavailable');
        }
        sourceArguments = [native.sourceRef, native.schema, native.table, ...native.contracts,
          sources[0].transferBytes, sources[0].executionBytes];
      } else {
        if (typeof model.control[moduleName] !== 'function') {
          throw clientOperationError('InstalledModelGroupPreparationUnavailable');
        }
        sourceArguments = [sources.map(source => source.declaration), sources.map(source => source.provider),
          readInitialControlInstallationAsset(initialControl, originals, 'spec/contracts/actql-query-acquisition.json'),
          readInitialControlInstallationAsset(initialControl, originals, 'spec/contracts/actql-query-process-evidence.json'),
          sources.map(source => source!.transferBytes), sources.map(source => source!.executionBytes)];
      }
      run.modelSourceSelections = Object.freeze(sources);
    }
    run.preparedSequences = Reflect.apply(model.control[moduleName], model.control, [
      parent, input, run.request, model.compiled, model.runDefinition, compilation,
      ...sourceArguments, installed.admission, true, run.queryTimePreparation, (index: Parameters<ModelGroupConstructor>[0], _capacity: Parameters<ModelGroupConstructor>[1],
          prefix: Parameters<ModelGroupConstructor>[2], bindSuffix: Parameters<ModelGroupConstructor>[3]) => {
        current();
        const member = members[index];
        if (member === undefined || member.component !== undefined || typeof bindSuffix !== 'function') {
          throw clientOperationError('ForeignInstalledModelPreparation');
        }
        const component = openNodeComposedInferProvider({moon, selected: member.selection as EmbeddedInferMember,
          inputPrefix: prefix, bindComputeSuffix: bindSuffix, deferred: true, managedIo: nodePhysicalGroup});
        if (run.closed || Object.hasOwn(run, 'failure') || run.model !== model ||
            (originals!.installation as EmbeddedInstallation).computeRuns?.get(run.prepared!) !== run) {
          throw clientOperationError('ForeignInstalledModelPreparation');
        }
        member.component = component;
        current();
        return component.provider;
      }]);
    current();
    const planArguments = [parent, input, run.preparedSequences, run.request, model.compiled, model.runDefinition,
      Object.freeze(members.map(member => member.occurrence)), model.graph,
      Object.freeze(members.map(member => member.selectedBounds))];
    if (nodePhysicalGroup) planArguments.push((index: number) => {
      current();
      const member = members[index], installation = member?.originalReadInstallation;
      if (installation === undefined || member.selection !== selected[index] ||
          member.graph !== (model.graph as readonly unknown[])[index] || (member.selection as EmbeddedInferMember).originalReadInstallation !== installation ||
          (member.selection as EmbeddedInferMember).quantityCapacity?.limits === undefined || (member.selection as EmbeddedInferMember).currentProvider() !== true) {
        throw clientOperationError('ForeignInstalledModelPreparation');
      }
      (member.selection as EmbeddedInferMember).assertNewTrustedRuntime?.();
      current();
      if (member.originalReadInstallation !== installation || member.selection !== selected[index] ||
          (member.selection as EmbeddedInferMember).currentProvider() !== true) {
        throw clientOperationError('ForeignInstalledModelPreparation');
      }
      return member;
    });
    run.modelPlan = Reflect.apply(model.control[planName], model.control, planArguments);
    current();
    return run.modelPlan;
  }
  retainRequestModelBoundsAndBudget(moon, count, model);
  const physical = model.originalReadInstallation;
  current();
  if (count === 1) {
    const plain = model.serializationGraph === undefined;
    const construct = plain ? moon.clientProgramPrepareRequestModelProviderComponentCaptureModule
      : moon.clientProgramPrepareRequestModelProviderCaptureModule;
    if (physical === undefined && (!plain ||
          typeof model.control.prepareCheckedClientRequestModelCapturePlan !== 'function') ||
        plain && (model.selection?.graph !== model.graph || model.selection?.occurrence !== model.occurrence ||
          Object.getOwnPropertyDescriptor(model, 'component')?.value !== undefined ||
          Object.getOwnPropertyDescriptor(model, 'component')?.writable !== true) ||
        run.sourceProfile !== (originals!.installation as EmbeddedInstallation).managedSourceProfile || typeof construct !== 'function' ||
        typeof model.control[plain ? 'prepareCheckedClientRequestModelProviderComponentCaptureModule'
          : 'prepareCheckedClientRequestModelProviderCaptureModule'] !== 'function') {
      throw clientOperationError('InstalledModelSourcePreparationUnavailable');
    }
    if (typeof moon.clientProgramSelectInstalledSourceInput !== 'function' ||
        typeof moon.clientProgramSelectedSourceInputKind !== 'function' ||
        typeof moon.clientProgramSelectedSourceInputRef !== 'function') {
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    }
    const selected = checked(moon.clientProgramSelectInstalledSourceInput(run.prepared!, run.request, 0, 0));
    if (moon.clientProgramSelectedSourceInputKind(selected) !== 'query') {
      throw clientOperationError('InstalledModelSourcePreparationUnavailable');
    }
    const sourceRef = moon.clientProgramSelectedSourceInputRef(selected);
    if (typeof sourceRef !== 'string' || sourceRef.length === 0) {
      throw clientOperationError('InstalledModelSourcePreparationUnavailable');
    }
    const adapter = installedSourceFor(run.sourceProfile as Parameters<typeof installedSourceFor<MockModelSourceAdapter>>[0], sourceRef!);
    if (typeof adapter?.managedEffectPlanSelection !== 'function') {
      throw clientOperationError('InstalledModelSourcePreparationUnavailable');
    }
    // A pure selection has no child to recover. Do not attach returned DATA
    // to a bag retired by its current callback; retain only the live original.
    const original = adapter.managedEffectPlanSelection(undefined, sourceRef);
    current();
    const native = original?.nativeSource;
    if ((original?.declaration === undefined) === (native === undefined) ||
        !plain && native === undefined && original!.provider === undefined ||
        typeof original!.transferBytes !== 'bigint' || original!.transferBytes < 0n ||
        typeof original!.executionBytes !== 'bigint' || original!.executionBytes < 0n ||
        native !== undefined && (!plain || native === null || !Object.isFrozen(native) ||
          native.sourceRef !== sourceRef || original!.provider !== undefined ||
          ![native.sourceRef, native.schema, native.table].every(value => typeof value === 'string' && value.length > 0) ||
          !Array.isArray(native.contracts) || !Object.isFrozen(native.contracts) || native.contracts.length !== 3 ||
          native.contracts.some(value => typeof value !== 'string' || value.length === 0) ||
          typeof moon.clientProgramPrepareRequestModelDuckDBComponentCaptureModule !== 'function' ||
          typeof model.control.prepareCheckedClientRequestModelDuckDBComponentCaptureModule !== 'function')) {
      throw clientOperationError('InstalledModelSourcePreparationUnavailable');
    }
    run.modelSourceSelection = original;
  }
  if (count === 0 && (typeof moon.clientProgramPrepareRequestModelSourceFreeModule !== 'function' ||
      typeof model.control.prepareCheckedClientRequestModelSourceFreeModule !== 'function')) {
    throw clientOperationError('NodeManagedRunRuntimeUnavailable');
  }
  if (model.serializationGraph !== undefined) {
    const content = run.contentPreparation;
    if (content === undefined || content.prepared !== run.prepared || content.managed !== run ||
        content.plan!.compiled !== model.compiled || content.plan!.runDefinition !== model.runDefinition ||
        content.plan!.serializationGraph !== model.serializationGraph ||
        typeof content.contentControl?.prepareModelRequestPrefix !== 'function') {
      throw clientOperationError('InstalledContentRunPreparationUnavailable');
    }
    // Retain the prefix before module/Scope/adoption or another current
    // callback. This is the same Request compiler and original workspace.
    run.serialization = content.contentControl.prepareModelRequestPrefix(parent, input,
      run.request, model.compiled, model.runDefinition, content.prefixLimits!,
      content.workspace, run.queryTimePreparation);
    current();
  }
  if (count === 0) {
    // This configured source-free consumer opens the existing retained-output
    // Host. Quote that same choice before module/Model Scope construction,
    // rather than the installation's unrelated optional output hint.
    const configuredSourceFree = (physical === undefined ||
      typeof model.selection?.physicalOriginal?.selectTaskOriginals === 'function') &&
      model.selection?.localMock !== true &&
      model.serializationGraph === undefined;
    const retainedModelOutput = configuredSourceFree ? true : retainedRelationOutput;
    if (configuredSourceFree) {
      if (typeof moon.clientProgramPrepareRequestModelSourceFreeComponentModule !== 'function' ||
          typeof model.control.prepareCheckedClientRequestModelSourceFreeComponentModule !== 'function') {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      run.preparedSequences = model.control.prepareCheckedClientRequestModelSourceFreeComponentModule(
        parent, input, run.request, model.compiled, model.runDefinition, compilation,
        installed.admission, retainedModelOutput, run.queryTimePreparation, (_capacity: Parameters<ModelComponentConstructor>[0], prefix: Parameters<ModelComponentConstructor>[1],
          bindSuffix: Parameters<ModelComponentConstructor>[2]) => {
          current();
          if (model.component !== undefined || typeof bindSuffix !== 'function') {
            throw clientOperationError('ForeignInstalledModelPreparation');
          }
          const component = openNodeComposedInferProvider({moon, selected: model.selection as EmbeddedInferMember,
            inputPrefix: prefix, bindComputeSuffix: bindSuffix, deferred: true});
          if (run.closed || Object.hasOwn(run, 'failure') || run.model !== model ||
              (originals!.installation as EmbeddedInstallation).computeRuns?.get(run.prepared!) !== run) {
            throw clientOperationError('ForeignInstalledModelPreparation');
          }
          model.component = component;
          current();
          return component.provider;
        });
    } else {
      run.preparedSequences = model.control.prepareCheckedClientRequestModelSourceFreeModule(
        parent, input, run.request, model.compiled, model.runDefinition, compilation,
        installed.admission, retainedModelOutput, run.queryTimePreparation);
    }
    current();
    run.modelPlan = physical === undefined
      ? model.control.prepareCheckedClientRequestModelSourceFreePlan(parent, input,
        run.preparedSequences, run.request, model.compiled, model.runDefinition,
        model.occurrence, model.graph, model.selectedBounds)
      : model.control.prepareCheckedClientRequestNodeModelSourceFreePlan(parent, input,
        run.preparedSequences, run.request, model.compiled, model.runDefinition,
        model.occurrence, model.graph, model.selectedBounds, physical);
  } else if (count === 1) {
    const original = run.modelSourceSelection!;
    const native = original.nativeSource;
    const query = native === undefined ? readInitialControlInstallationAsset(initialControl, originals,
      'spec/contracts/actql-query-acquisition.json') : native.contracts[0];
    const evidence = native === undefined ? readInitialControlInstallationAsset(initialControl, originals,
      'spec/contracts/actql-query-process-evidence.json') : native.contracts[1];
    const plain = model.serializationGraph === undefined;
    const construct = native !== undefined ? model.control.prepareCheckedClientRequestModelDuckDBComponentCaptureModule
      : plain ? model.control.prepareCheckedClientRequestModelProviderComponentCaptureModule
        : model.control.prepareCheckedClientRequestModelProviderCaptureModule;
    const args = [parent, input, run.request, model.compiled, model.runDefinition, compilation,
      ...(native === undefined ? [original.declaration, original.provider, query, evidence]
        : [native.sourceRef, native.schema, native.table, query, evidence, native.contracts[2]]),
      original.transferBytes, original.executionBytes, installed.admission,
      retainedRelationOutput, run.queryTimePreparation];
    if (plain) args.push((_capacity: Parameters<ModelComponentConstructor>[0], prefix: Parameters<ModelComponentConstructor>[1],
          bindSuffix: Parameters<ModelComponentConstructor>[2]) => {
      current();
      if (model.component !== undefined || typeof bindSuffix !== 'function') {
        throw clientOperationError('ForeignInstalledModelPreparation');
      }
      const component = openNodeComposedInferProvider({moon, selected: model.selection as EmbeddedInferMember,
        inputPrefix: prefix, bindComputeSuffix: bindSuffix, deferred: true});
      // The deferred constructor has entered no physical read. Fence the
      // original bag without a callback before retaining this same output;
      // then keep it through any fallible current observation or Plan step.
      if (run.closed || Object.hasOwn(run, 'failure') || run.model !== model ||
          (originals!.installation as EmbeddedInstallation).computeRuns?.get(run.prepared!) !== run) {
        throw clientOperationError('ForeignInstalledModelPreparation');
      }
      model.component = component;
      current();
      return component.provider;
    });
    run.preparedSequences = Reflect.apply(construct, model.control, args);
    current();
    run.modelPlan = physical === undefined
      ? model.control.prepareCheckedClientRequestModelCapturePlan(parent, input,
        run.preparedSequences, run.request, model.compiled, model.runDefinition,
        model.occurrence, model.graph, model.selectedBounds)
      : model.control.prepareCheckedClientRequestNodeModelCapturePlan(parent, input,
        run.preparedSequences, run.request, model.compiled, model.runDefinition,
        model.occurrence, model.graph, model.selectedBounds, physical);
  } else {
    if (run.sourceProfile !== (originals!.installation as EmbeddedInstallation).managedSourceProfile ||
        typeof moon.clientProgramRequestModelDirectSourceCoordinates !== 'function' ||
        typeof moon.clientProgramSelectInstalledSourceInput !== 'function' ||
        typeof moon.clientProgramSelectedSourceInputKind !== 'function') {
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    }
    // Classify only checked Source-kind DATA from this SAME Request input.
    // Query construction belongs inside its backed module below; a generic
    // capacity inventory would construct those acquisitions before admission.
    const coordinates = checked(moon.clientProgramRequestModelDirectSourceCoordinates(parent, input));
    if (!Array.isArray(coordinates) || coordinates.length !== count) {
      throw clientOperationError('InstalledSourcePreparationMismatch');
    }
    const kinds = coordinates.map(coordinate => {
      const selected = checked(moon.clientProgramSelectInstalledSourceInput(
        run.prepared!, run.request, coordinate[0], coordinate[1]));
      const kind = moon.clientProgramSelectedSourceInputKind(selected);
      current();
      return kind;
    });
    const whole = kinds.every(kind => kind === 'whole-input');
    if (!whole && kinds.some(kind => kind !== 'query')) {
      throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
    }
    const inventory = whole ? retainedManagedCaptureInventory(originals!, run) : undefined;
    if (whole && (!Array.isArray(inventory) || inventory.length !== count ||
        inventory.some(value => value.kind !== 'whole-input'))) {
      throw clientOperationError('InstalledSourcePreparationMismatch');
    }
    const sources = whole ? inventory! : readInstalledMockPreparation(originals!).sources;
    const construct = whole ? model.control.prepareCheckedClientRequestModelWholeInputsComponentCaptureModule
      : model.control.prepareCheckedClientRequestModelComponentCaptureModule;
    if (sources.length !== 2 || model.selection?.graph !== model.graph || model.component !== undefined ||
        typeof moon[whole ? 'clientProgramPrepareRequestModelWholeInputsComponentCaptureModule'
          : 'clientProgramPrepareRequestModelComponentCaptureModule'] !== 'function' ||
        typeof construct !== 'function') {
      throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
    }
    const query = readInitialControlInstallationAsset(initialControl, originals,
      'spec/contracts/actql-query-acquisition.json');
    const evidence = readInitialControlInstallationAsset(initialControl, originals,
      'spec/contracts/actql-query-process-evidence.json');
    // Same fixed Mock document limits as its real original reader. These
    // supply demand to Core; no row, Source observation or ACK is fabricated.
    const documentBytes = Object.freeze([1048576n, 1048576n]);
    run.preparedSequences = Reflect.apply(construct, model.control, [
      parent, input, run.request, model.compiled, model.runDefinition, compilation,
      sources.map(value => whole ? (value as CaptureCapacity).capacity
        : (value as ReturnType<typeof readInstalledMockPreparation>['sources'][number]).declaration), query, evidence,
      whole ? inventory!.map(value => value.transferBytes) : documentBytes,
      whole ? inventory!.map(value => value.executionBytes) : documentBytes, installed.admission, retainedRelationOutput, run.queryTimePreparation,
      (_capacity: Parameters<ModelComponentConstructor>[0], prefix: Parameters<ModelComponentConstructor>[1],
          bindSuffix: Parameters<ModelComponentConstructor>[2]) => {
        current();
        if (model.component !== undefined || typeof bindSuffix !== 'function') {
          throw clientOperationError('ForeignInstalledModelPreparation');
        }
        const component = openNodeComposedInferProvider({moon, selected: model.selection as EmbeddedInferMember,
          inputPrefix: prefix, bindComputeSuffix: bindSuffix, deferred: true});
        if (run.closed || Object.hasOwn(run, 'failure') || run.model !== model ||
            (originals!.installation as EmbeddedInstallation).computeRuns?.get(run.prepared!) !== run) {
          throw clientOperationError('ForeignInstalledModelPreparation');
        }
        model.component = component;
        current();
        return component.provider;
      }]);
    current();
    run.modelPlan = model.control.bindCheckedClientMockModelCapturePlan(run.preparedSequences,
      model.compiled, model.runDefinition, model.occurrence, model.graph, model.selectedBounds);
  }
  current();
  return run.modelPlan;
}

// The separate selected Compute original covers this projection. An empty
// declaration inventory is not a Source installation or a scalar admission:
// Common still checks the same nominal preparation and its complete graph.
export function readManagedComputeRunRequirements(originals: HostStartupOriginals, checkedPrepared: object) {
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, checkedPrepared);
  const {initialControl, projectRuntime: moon} = (originals as RequirementsOriginals).installation;
  if (initialControl === undefined || moon === undefined ||
      typeof moon.clientProgramInstalledManagedRunRequirements !== 'function') {
    throw clientOperationError('NodeManagedRunAdmissionUnavailable');
  }
  const asset = (path: string) => readInitialControlInstallationAsset(initialControl, originals, path);
  const contracts = installedManagedRunContracts(originals);
  const run = (originals as RequirementsOriginals).installation.computeRuns?.get(checkedPrepared);
  let limits;
  if (run?.sourceProfile !== undefined) {
    if (run.runtime !== moon || run.prepared !== checkedPrepared || run.closed ||
        run.sourceProfile !== (originals as RequirementsOriginals).installation.managedSourceProfile ||
        typeof moon.clientProgramInstalledManagedCaptureRunRequirements !== 'function') {
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    }
    const inputs = retainedManagedCaptureInventory(originals, run);
    if (inputs.some(value => value.kind !== 'query')) {
      // Whole input must complete the original Request Plan constructor. The
      // legacy independent quote cannot cast its capacity into Query arrays.
      throw clientOperationError('InstalledWholeSourceRequestPreparationRequired');
    }
    limits = checked(moon.clientProgramInstalledManagedCaptureRunRequirements(
      checkedPrepared, inputs.map(value => value.capacity),
      inputs.map(value => value.transferBytes),
      inputs.map(value => value.executionBytes),
      prepareInstalledSequenceContractOriginal(originals).admission,
      contracts.values, contracts.expression, contracts.ordered));
  } else if (run !== undefined) {
    const retainedRelationOutput = (originals as RequirementsOriginals).installation.retainedRelationOutput;
    if (typeof retainedRelationOutput !== 'boolean' ||
        run.runtime !== moon || run.prepared !== checkedPrepared || run.closed ||
        typeof moon.clientProgramPrepareInstalledManagedSourceFreeWithContracts !== 'function' ||
        typeof moon.clientProgramInstalledManagedRunIssueIsUnsupported !== 'function' ||
        typeof moon.clientProgramPreparedInstalledManagedSourceFreeRequirements !== 'function') {
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    }
    // The existing per-Host Run record retains this same immutable preparation
    // before limits projection or actual Resource admission can fail.
    if (run.preparedSequences === undefined) {
      const originalContracts = prepareInstalledSequenceContractOriginal(originals);
      if (originalContracts.moon !== moon || originalContracts.control !== initialControl ||
          originalContracts.contracts !== contracts) {
        throw clientOperationError('ForeignInstalledManagedRunContracts');
      }
      const result = moon.clientProgramPrepareInstalledManagedSourceFreeWithContracts(
        checkedPrepared, originalContracts.admission,
        contracts.values, contracts.expression, contracts.ordered, retainedRelationOutput);
      // This exact pure Core preparation precedes Resource and business Run
      // admission. Only its typed Unsupported variant proves a refusal; no
      // arbitrary Host exception or missing journal record does so.
      if (runtimeIsError(result) && moon.clientProgramInstalledManagedRunIssueIsUnsupported(
        runtimeField(result, 0)) && run.request !== undefined && run.failure === undefined &&
          run.original === undefined &&
          run.admission === undefined && run.value === undefined) {
        const error = clientOperationError('ClientProgramUnsupported', runtimeField(result, 0));
        run.preAdmissionRefusal = Object.freeze({error, prepared: checkedPrepared,
          request: run.request, control: initialControl});
        throw error;
      }
      run.preparedSequences = checked(result);
    }
    limits = moon.clientProgramPreparedInstalledManagedSourceFreeRequirements(run.preparedSequences);
  } else {
  limits = checked(moon.clientProgramInstalledManagedRunRequirements(
    checkedPrepared, [],
    asset('spec/contracts/actql-query-acquisition.json'),
    asset('spec/contracts/actql-query-process-evidence.json'), [], [],
    prepareInstalledSequenceContractOriginal(originals).admission,
    contracts.values, contracts.expression, contracts.ordered));
  }
  if (!Array.isArray(limits) || limits.length !== 6 ||
      limits.some(value => typeof value !== 'bigint' || value < 0n) ||
      limits.slice(0, 3).some(value => value > 2147483647n)) {
    throw clientOperationError('InvalidHostRuntimeResult');
  }
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, checkedPrepared);
  return Object.freeze({planningWork: Number(limits[0]), attempts: Number(limits[1]),
    holdings: Number(limits[2]), transferBytes: limits[3],
    retainedBytes: limits[4], executionBytes: limits[5]});
}

// Only the same Host's nominal checked Content preparation can project these
// managed limits. This DATA does not issue its separate Resource original.
export function readLocalContentRunRequirements(originals: HostStartupOriginals, prepared: object, selected: unknown) {
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  const moon = (originals as RequirementsOriginals).installation.projectRuntime;
  if (typeof moon?.clientProgramInstalledManagedKeyedContentCheckPreparation !== 'function' ||
      typeof moon?.clientProgramInstalledManagedKeyedContentRequirements !== 'function') {
    throw clientOperationError('InstalledContentRunPreparationUnavailable');
  }
  checked(moon.clientProgramInstalledManagedKeyedContentCheckPreparation(selected, prepared));
  const limits = moon.clientProgramInstalledManagedKeyedContentRequirements(selected);
  if (!Array.isArray(limits) || limits.length !== 6 ||
      limits.some(value => typeof value !== 'bigint' || value < 0n) ||
      limits.slice(0, 3).some(value => value > 2147483647n)) {
    throw clientOperationError('InvalidHostRuntimeResult');
  }
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  return Object.freeze({planningWork: Number(limits[0]), attempts: Number(limits[1]),
    holdings: Number(limits[2]), transferBytes: limits[3], retainedBytes: limits[4], executionBytes: limits[5]});
}

// Mock preparation remains a distinct operational purpose on the same Host.
export function readLocalMockModelRunRequirements(originals: HostStartupOriginals, prepared: object,
    model: LocalModelPlan & Readonly<{compilation?: unknown}>) {
  if (model?.compilation !== undefined) throw clientOperationError('InstalledEffectPlanUnavailable');
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  const {initialControl, projectRuntime: moon} = (originals as RequirementsOriginals).installation;
  const asset = (path: string) => readInitialControlInstallationAsset(initialControl, originals, path);
  const contracts = installedManagedRunContracts(originals);
  const declarations = moon.clientProgramAcquisitionCount(prepared) === 0 ? []
    : readInstalledMockPreparation(originals).sources.map(source => source.declaration);
  const documentBytes = declarations.map(() => 1048576n);
  const control = runtimeCore(moon).publicationControl;
  // Preserve the original extracted method's undefined receiver.
  const limits = (0, control.checkedClientMockModelRunRequirements)(
    prepared, model.compiled,
    model.runDefinition, model.occurrence, model.graph,
    declarations, asset('spec/contracts/actql-query-acquisition.json'),
    asset('spec/contracts/actql-query-process-evidence.json'), documentBytes, documentBytes,
    prepareInstalledSequenceContractOriginal(originals).admission,
    contracts.values, contracts.expression, contracts.ordered);
  if (!Array.isArray(limits) || limits.length !== 15 ||
      limits.some(value => typeof value !== 'bigint' || value < 0n) ||
      [...limits.slice(0, 3), ...limits.slice(12)].some(value => value > 2147483647n)) {
    throw clientOperationError('InvalidHostRuntimeResult');
  }
  assertSourceManagedHostPreparation(originals);
  originalSourceManagedHostRequest(originals, prepared);
  // The same retained record is populated before the Resource original is
  // issued; a second quote cannot substitute another compiled preparation.
  model.budget = Object.freeze({bootstrapRetainedBytes: limits[6], bootstrapExecutionBytes: limits[7],
    readRetainedBytes: limits[8], readExecutionBytes: limits[9],
    modelRetainedBytes: limits[10], modelExecutionBytes: limits[11],
    maxReservations: Number(limits[12]), maxHoldings: Number(limits[13]), maxDelegations: Number(limits[14])});
  return Object.freeze({planningWork: Number(limits[0]), attempts: Number(limits[1]),
    holdings: Number(limits[2]), transferBytes: limits[3], retainedBytes: limits[4], executionBytes: limits[5]});
}

// Called only by the selected Source Root's captured namespace operation,
// after its original managed preparation holding exists, but before that Root
// acquires the fixture FD and completes the same Source installation. The
// opaque original is checked by the fixed Root receiver, never by its shape.
export function prepareInstalledMockSourcePreparation(originals: HostStartupOriginals, originalSourceInstallation: object) {
  assertSourceManagedHostPreparation(originals);
  assertSourceManagedPreparationCurrent(originalSourceInstallation, originals);
  const previous = profiles.mockPreparation(originals.host, originals.installation,
    originals.generation, true) as ProjectMockRetention | undefined;
  if (previous !== undefined) {
    if (previous.sourceInstallation !== originalSourceInstallation) {
      throw clientOperationError('ForeignInstalledMockPreparation');
    }
    return previous.flight;
  }
  const {project, projectProfile, projectRuntime, declaredFileInstallationInventory: installationInventory} =
    originals.installation as EmbeddedInstallation & Readonly<{
      project: NonNullable<ProjectOriginal>; projectProfile: ReturnType<typeof selectInstalledProjectProfile>;
      projectRuntime: BootstrapRuntime;
    }>;
  if (installationInventory === undefined) throw clientOperationError('DeclaredFileInstallationUnavailable');
  const retained: ProjectMockRetention = {runtime: projectRuntime, sourceInstallation: originalSourceInstallation,
    view: undefined, flight: undefined};
  profiles.retainMockPreparation(originals.host, originals.installation,
    originals.generation, retained);
  const assertCurrent = () => {
    assertSourceManagedHostPreparation(originals);
    assertSourceManagedPreparationCurrent(originalSourceInstallation, originals);
  };
  retained.flight = (async () => {
    const view = await prepareInstalledProjectMock(projectRuntime, project, projectProfile,
      {assertCurrent, installationInventory});
    // Retain the acquired original before the fallible final current check.
    // Failure keeps this same view and flight; it never prepares another pair.
    retained.view = view;
    assertCurrent();
    view.originalsForRuntime(projectRuntime);
  })().catch(async cause => {
    await installationInventory.fail(cause);
    throw cause;
  });
  return retained.flight;
}

// Same existing Common intent admission/identity as the receiving Host. This
// selected Source path avoids creating a separate native WebCrypto operation;
// its Root checks the original receipt and registered frozen body first.
export function sourceManagedSubmittedIntentCid(originals: HostStartupOriginals, originalSourceInstallation: unknown,
    body: WireClientBodyByOperation['submit'] & Readonly<{stopBefore?: unknown; readOnly?: unknown}>) {
  assertSourceManagedHostPreparation(originals);
  assertSourceManagedPreparationCurrent(originalSourceInstallation, originals);
  const moon = (originals as RequirementsOriginals).installation.projectRuntime;
  const wire = canonicalValueJson({kind: body.kind, input: body.input,
    parameters: body.parameters,
    ...(Object.hasOwn(body, 'stopBefore') ? {stopBefore: body.stopBefore} : {}),
    ...(Object.hasOwn(body, 'readOnly') ? {readOnly: body.readOnly} : {}),
      ...(Object.hasOwn(body, 'executionProfile') ? {executionProfile: body.executionProfile} : {})}, {dataKeys: true});
  const intent = moon.clientSubmittedIntent(wire, 1048576, 65536, 64);
  if (intent === undefined) throw clientOperationError('NodeSourceManagedIntentUnavailable');
  const cid = moon.clientSubmittedIntentCid(intent);
  assertSourceManagedHostPreparation(originals);
  assertSourceManagedPreparationCurrent(originalSourceInstallation, originals);
  if (typeof cid !== 'string' || !/^sha256:[0-9a-f]{64}$/u.test(cid)) {
    throw clientOperationError('InvalidHostRuntimeResult');
  }
  return cid;
}

// Same existing submitted-intent Owner, under the distinct actual Compute
// installation. No Source original, copied packet or equal CID can replace it.
export function managedComputeSubmittedIntentCid(originals: HostStartupOriginals, originalComputeInstallation: unknown,
    body: WireClientBodyByOperation['submit'] & Readonly<{stopBefore?: unknown; readOnly?: unknown}>) {
  assertSourceManagedHostPreparation(originals);
  assertManagedComputePreparationCurrent(originalComputeInstallation, originals);
  const moon = (originals as RequirementsOriginals).installation.projectRuntime;
  const wire = canonicalValueJson({kind: body.kind, input: body.input,
    parameters: body.parameters,
    ...(Object.hasOwn(body, 'stopBefore') ? {stopBefore: body.stopBefore} : {}),
    ...(Object.hasOwn(body, 'readOnly') ? {readOnly: body.readOnly} : {}),
      ...(Object.hasOwn(body, 'executionProfile') ? {executionProfile: body.executionProfile} : {})}, {dataKeys: true});
  const intent = moon.clientSubmittedIntent(wire, 1048576, 65536, 64);
  if (intent === undefined) throw clientOperationError('NodeManagedComputeIntentUnavailable');
  const cid = moon.clientSubmittedIntentCid(intent);
  assertSourceManagedHostPreparation(originals);
  assertManagedComputePreparationCurrent(originalComputeInstallation, originals);
  if (typeof cid !== 'string' || !/^sha256:[0-9a-f]{64}$/u.test(cid)) {
    throw clientOperationError('InvalidHostRuntimeResult');
  }
  return cid;
}

const bytesCid = (bytes: BinaryLike) => `sha256:${createHash('sha256')
  .update(bytes).digest('hex')}`;
const publicKeyCid = (value: Parameters<typeof createPublicKey>[0]) => bytesCid(createPublicKey(value).export({
  type: 'spki', format: 'der'}));

async function embeddedInstallationIdentity(root: string, installation: InstallationIdentityInput | undefined,
    project: ProjectOriginal, moon: Parameters<typeof installedProjectOriginalsForRuntime>[1],
    projectSources: ProjectSourceOriginal | undefined, configurationReader: SourceIdentityReader,
    accountConstruction: ReturnType<typeof createAccountConstruction> | undefined) {
  validateSourceNamespace(installation?.sourceNamespace);
  validateSourceNamespace(installation?.sourceSelectorNamespace);
  const connectorTable = installation?.connectorTable;
  if (connectorTable !== undefined) assertInstalledConnectorTable(connectorTable);
  const sourcePaths = installedSourcePaths(installation, process.env.ACTQL_LOCAL_SOURCE_PROFILE,
    captureSourceAliasConstruction(configurationReader!, moon));
  const effectPaths = installedEffectPaths(installation);
  const identities = await Promise.all(sourcePaths.map(path =>
    installedSourceIdentity(path, {connectorTable, configurationReader, moon})));
  const source = identities.length === 0 ? null : identities.length === 1
    ? identities[0] : {version: 'actql-installed-source-inventory/0.1', identities};
  const effectIdentities = [];
  for (const path of effectPaths) {
    effectIdentities.push(await installedEffectIdentity(path, {connectorTable}));
  }
  const effect = effectIdentities.length === 0 ? null : effectIdentities.length === 1
    ? effectIdentities[0] : {version: 'actql-installed-effect-inventory/0.1',
      identities: effectIdentities};
  const authorization = installation?.authorization;
  let accountIdentity = null;
  if (authorization?.accountConfiguration !== undefined || authorization?.accountConfig !== undefined) {
    const frame = accountConstruction!.begin();
    try {
      const wire = authorization.accountConfiguration ?? await readAccountOriginal(authorization.accountConfig!, frame);
      frame.nativeJson(wire);
      accountIdentity = bytesCid(canonicalJson(JSON.parse(wire)));
      frame.finish(false);
    } catch (cause) {frame.failure(cause); frame.finish(false); throw cause;}
  }
  const ordinary = Object.fromEntries(Object.entries(authorization ?? {})
    .filter(([key, value]) => !['accountConfiguration', 'accountConfig',
      'hostKey', 'reviewers'].includes(key) &&
      typeof value !== 'function'));
  const identity = bytesCid(canonicalJson({
    version: 'actql-embedded-installation/0.1', root,
    ...(project === undefined ? {} : {project: {
      directory: project.directory,
      configuration: bytesCid(Buffer.from(installedProjectOriginalsForRuntime(project, moon).configurationWire!, 'utf8')),
      registry: installedProjectOriginalsForRuntime(project, moon).modelRegistryWire === undefined ? null :
        bytesCid(Buffer.from(installedProjectOriginalsForRuntime(project, moon).modelRegistryWire!, 'utf8')),
      ...(projectSources === undefined ? {} : {connections:
        bytesCid(Buffer.from(projectSources.originalsForRuntime(moon).connections.wire!, 'utf8'))}),
    }}),
    source, effect, accountIdentity, ordinary,
    ...(installation?.sourceSelectorNamespace === undefined ? {} : {
      sourceSelectorNamespace: installation.sourceSelectorNamespace}),
    ...(installation?.sourceNamespace === undefined ? {} : {
      sourceNamespace: bytesCid(Buffer.from(installation!.sourceNamespace!, 'utf8'))}),
    ...(installation?.hostCapacityPolicy === undefined ? {} : {
      hostCapacityPolicy: installation.hostCapacityPolicy}),
    ...(installation?.hostLookupExecutionPolicy === undefined ? {} : {
      hostLookupExecutionPolicy: installation.hostLookupExecutionPolicy}),
    ...(installation?.modelInstallation === undefined ? {} : {
      modelEnvironment: installation.modelInstallation}),
    ...(installation?.calendarArtifact === undefined ? {} : {
      calendarArtifact: installedCalendarIdentityCid(installation.calendarArtifact)}),
    ...(installation?.resultDataPolicy === undefined ? {} : {
      resultDataPolicy: installation.resultDataPolicy}),
    ...(installation?.retainedRelationOutput === true ? {
      retainedRelationOutput: true} : {}),
    ...(installation?.valuesMaxRows === undefined ? {} : {
      valuesMaxRows: installation.valuesMaxRows}),
    ...(installation?.sourceFreeMaxWork === undefined ? {} : {
      sourceFreeMaxWork: installation.sourceFreeMaxWork}),
    ...(installation?.requestMemory === undefined ? {} : {requestMemory: installation.requestMemory}),
    hostKey: authorization?.hostKey === undefined ? null : {
      keyId: authorization.hostKey.keyId,
      publicKeyCid: publicKeyCid(authorization.hostKey.privateKey)},
    reviewers: authorization?.reviewers?.map(reviewer => ({
      keyId: reviewer.keyId, reviewerId: reviewer.reviewerId,
      principalId: reviewer.principalId,
      publicKeyCid: publicKeyCid(reviewer.publicKey)})) ?? null}));
  return Object.freeze({identity, connectorTable, callbacks: Object.freeze({
    resolveSourceSecret: installation?.resolveSourceSecret,
    resolveEffectSecret: installation?.resolveEffectSecret,
    llmTransport: installation?.llm?.transport,
    verifyRequestValuePolicy: installation?.verifyRequestValuePolicy,
    inferEvidence: installation?.inferEvidence,
    observation: installation?.observation,
    decide: authorization?.decide, observe: authorization?.observe,
    faultInjection: authorization?.faultInjection})});
}

type EmbeddedInstallationIdentity = Awaited<ReturnType<typeof embeddedInstallationIdentity>>;
function sameEmbeddedInstallation(left: unknown, right: unknown) {
  return (left as EmbeddedInstallationIdentity).identity === (right as EmbeddedInstallationIdentity).identity &&
    (left as EmbeddedInstallationIdentity).connectorTable === (right as EmbeddedInstallationIdentity).connectorTable &&
    Object.keys((left as EmbeddedInstallationIdentity).callbacks).every(key =>
      (left as EmbeddedInstallationIdentity).callbacks[key as keyof EmbeddedInstallationIdentity['callbacks']] ===
        (right as EmbeddedInstallationIdentity).callbacks[key as keyof EmbeddedInstallationIdentity['callbacks']]);
}

function localStateRoot() {
  const supplied = process.env.ACTQL_LOCAL_STATE_DIR;
  const root = nodeStartupStateRoot(supplied !== undefined, supplied ?? '',
    path => resolve(path), relative => resolve(join(homedir(), relative)));
  if (root === null) throw new TypeError('InvalidLocalStateDirectory');
  return root;
}

// The realization this installed Host runs: source-free values Programs on
// its in-process Site. With Run-acceptance protection installed, the account
// decides the tuple (Site key, this realization, write) for each request.
const REALIZATION_KEY = 'source-free-values';

function validateValuesMaxRows(value: unknown) {
  if (value !== undefined && (!Number.isSafeInteger(value) || (value as number) < 1 || (value as number) > 2147483647)) {
    throw new TypeError('InvalidLocalValuesRowLimit');
  }
}

// Only the JS/Int representation boundary lives here. Core selects its
// unchanged default and enforces the actual cumulative fragment counters.
function validateSourceFreeMaxWork(value: unknown) {
  if (value !== undefined && (!Number.isSafeInteger(value) || (value as number) < 1 || (value as number) > 2147483647)) {
    throw new TypeError('InvalidLocalSourceFreeWorkLimit');
  }
}

function validateSourceNamespace(value: unknown) {
  if (value !== undefined && (typeof value !== 'string' || !value || !value.isWellFormed() || Buffer.byteLength(value) > 256)) {
    throw new TypeError('InvalidSourceNamespaceDeclaration');
  }
}

// Capture implementation methods and their original receivers once. Both
// admission and dispatch use this same ordinary route; Model and Content keep
// their existing typed constructors, never the ordinary Pure fallback.
function captureInstalledManagedRunRoute({sourceProfile, preparation, moon, prepareInvocation}: ManagedRunRouteOriginals) {
  const profilePrepare = sourceProfile?.prepareManagedRun;
  const sourcePrepare = preparation?.prepareManagedSourceRun;
  const computePrepare = preparation?.prepareManagedComputeRun;
  if (profilePrepare !== undefined && typeof profilePrepare !== 'function') {
    throw clientOperationError('InstalledManagedSourceUnavailable');
  }
  return ({preparedProgram, requestIdentity, acquisitionCount, model, serializationCount, captureJournal}: ManagedRunRouteInput) => {
    if (model !== undefined || serializationCount !== 0) {
      throw clientOperationError('InstalledManagedDomainPreparationRequired');
    }
    if (acquisitionCount > 0) {
      if (profilePrepare !== undefined) {
        const value = Reflect.apply(profilePrepare, sourceProfile,
          [Object.freeze({preparedProgram, requestIdentity, prepareInvocation,
            ...(captureJournal === undefined ? {} : {captureJournal})})]);
        if (value === undefined) throw clientOperationError('NodeManagedRunAdmissionUnavailable');
        return value;
      }
      if (typeof sourcePrepare === 'function') return Reflect.apply(sourcePrepare, preparation,
        [moon, preparedProgram, requestIdentity, sourceProfile, prepareInvocation, captureJournal]);
    } else if (typeof computePrepare === 'function') {
      return Reflect.apply(computePrepare, preparation,
        [moon, preparedProgram, requestIdentity, undefined, prepareInvocation]);
    }
    if (preparation !== undefined) throw clientOperationError('NodeManagedRunAdmissionUnavailable');
    return undefined;
  };
}

function bindNodeHostNegotiation(moon: BootstrapRuntime, scopeRef: string, mode: 'local' | 'remote',
    debugOperations: boolean, limits: ReturnType<typeof localResourceResultReadLimits>,
    issueEpoch: (request: Parameters<InProcessInstall['negotiate']>[0]) =>
      Promise<Awaited<ReturnType<typeof issueNodeClientSubmissionEpoch>> | undefined>): InProcessInstall['negotiate'] {
  return async request => {
    const submissionEpoch = await issueEpoch(request);
    const wire = moon.clientNodeInstalledHostProfile(mode === 'remote', scopeRef, request.connection.workspaceId ?? '', debugOperations);
    return {...(JSON.parse(wire) as object), limits, ...(submissionEpoch === undefined ? {} : {submissionEpoch})};
  };
}

function bindInstalledHostConnection(moon: Pick<BootstrapRuntime, 'clientNodeHostConnectionMatches'>,
    mode: 'local' | 'remote', principalId: string,
    scope: NonNullable<HostConnectionInput['ref']>, assertCurrent?: () => undefined) {
  return ({principalId: actual, connection, ref}: HostConnectionInput) => {
    assertCurrent?.();
    const {mode: connectionMode, owner} = connection as WireConnection;
    return moon.clientNodeHostConnectionMatches(principalId, mode, scope.namespaceId, scope.authorityScopeCid,
      actual, connectionMode, owner, ref !== undefined, ref?.namespaceId ?? '', ref?.authorityScopeCid ?? '');
  };
}

function bindInstalledCheckpointConnection(mode: 'local' | 'remote', admits: (principalId: string) => boolean) {
  return ({principalId, connection, ref}: HostConnectionInput) => ref === undefined &&
    (connection as WireConnection).mode === mode && (connection as WireConnection).owner === mode &&
    admits(principalId);
}

type InstalledObservation = ReturnType<typeof installHostObservation>;

function bindInstalledResultObservation(preparation: EmbeddedHostPreparation, observation: InstalledObservation):
    Pick<InProcessInstall, 'captureResultObservation' | 'captureResultOperation'> {
  if (observation === undefined) return {};
  return {
    captureResultObservation(ref) {
      if (!observation.canMeasureResources()) return undefined;
      const readUsage = preparation.managedComputeUsageReader(ref);
      if (readUsage === undefined) return undefined;
      return captureManagedRunObservation(observation, ref, readUsage);
    },
    captureResultOperation: () => observation.captureCurrentOperation(),
  };
}

function observeInstalledRunFact(moon: Parameters<typeof issueInstalledRunObservationKey>[0],
    observation: NonNullable<InstalledObservation>, ref: WireRunRef,
    facts: Parameters<typeof issueInstalledRunObservationKey>[1]) {
  try {
    const ownerFactKey = issueInstalledRunObservationKey(moon, facts);
    if (ownerFactKey === undefined) { observation.noteLoss(); return; }
    const {outcome, revision, physicalCloseConfirmed, cleanupPending} = facts;
    observation.emit('run', 'owner_observed', {ref, outcome, revision,
      physicalStop: physicalCloseConfirmed === true ? 'confirmed' : undefined, cleanupPending}, {ownerFactKey});
  } catch { observation.noteLoss(); }
}

function bindInstalledLogicalObservationAuthorization(hostConnection: ReturnType<typeof bindInstalledHostConnection>,
    authorizeRun: ReturnType<typeof createLocalReadAuthorizations>['runImmediate']):
    NonNullable<DispatchInstallation['authorizeLogicalObservation']> {
  return (operation, connection) => {
    const selected = {principalId: operation.principalId!, connection, ref: operation.indexKey};
    return hostConnection(selected) && authorizeRun(operation as Parameters<typeof authorizeRun>[0],
      operation as Parameters<typeof authorizeRun>[1]) === true && hostConnection(selected);
  };
}

function bindInstalledLocalPort(sourcePreparation: ReturnType<EmbeddedHostPreparation['requestPreparation']>,
    ingress: Parameters<typeof createNodeInProcessClientHost>, options?: Readonly<{
      answerCheckpoint?: LocalCheckpointAnswer;
      withOperation?(operation: Parameters<BootstrapPort['perform']>[0], perform: () => Promise<unknown>): Promise<unknown>;
    }>): BootstrapPort {
  const {perform} = createNodeInProcessClientHost(...ingress);
  return Object.freeze({
    ...(sourcePreparation === undefined ? {} : {[sourcePreparationPort]: sourcePreparation}),
    ...(options?.answerCheckpoint === undefined ? {} : {answerCheckpoint: options.answerCheckpoint}),
    perform: options?.withOperation === undefined ? perform
      : (operation, request, signal) => options.withOperation!(operation, () => perform(operation, request, signal)),
  });
}

function openInstalledHost(originalInstallation: ReadyEmbeddedInstallation & {mode: 'remote'},
    preparation: EmbeddedHostPreparation): Promise<ActivatedEmbeddedHost>;
function openInstalledHost(originalInstallation: ReadyEmbeddedInstallation & {mode?: 'local'},
    preparation: EmbeddedHostPreparation): Promise<InstalledLocalHost>;
async function openInstalledHost(originalInstallation: ReadyEmbeddedInstallation | undefined,
    preparation: EmbeddedHostPreparation): Promise<InstalledLocalHost | ActivatedEmbeddedHost> {
  // Both installed Local and HTTP entrances supply this same fixed owner.
  // Standalone compiler callers use their separate adapter, never this Host.
  if (preparation === undefined || typeof preparation.fundedPreparation !== 'function' ||
      typeof preparation.requestPreparation !== 'function') {
    throw new TypeError('InstalledRequestPreparationUnavailable');
  }
  let {root, mode = 'local', beforeDispatch, workspaceId,
  authorization, connectorTable, sourceProfilePath, sourceProfilePaths, sourceNamespace, sourceSelectorNamespace, resolveSourceSecret,
  effectProfilePath, effectProfilePaths, resolveEffectSecret, effectInstallation,
  modelInstallation, llm, project, projectProfile, projectRuntime,
  calendarArtifact, resultDataPolicy, inferEvidence, hostCapacityPolicy,
  hostLookupExecutionPolicy, verifyRequestValuePolicy,
  retainedRelationOutput = false, valuesMaxRows, sourceFreeMaxWork, requestMemory, observation: observationConnection} = originalInstallation!;
  // This is the actual returned Host generation, not a CID/configuration
  // stand-in or another resource Owner. The installer covers native/process
  // domains as trusted implementation responsibility, NOT zero bytes or RSS.
  const host = preparation?.host ?? {};
  let modelRuntimeClosing = false;
  let openingRetainedLocalEffectJournal = false;
  let preparedSourceEnvironment: Readonly<{
    moon: Parameters<typeof retireSourceAliasPublicationOriginal>[0];
    environment: Parameters<typeof retireSourceAliasPublicationOriginal>[1];
    publication: Parameters<typeof retireSourceAliasPublicationOriginal>[2];
  }> | undefined;
  let clientProgramPreparationReferences: Readonly<{
    owner: object; retire: ReturnType<typeof installNodeClientProgramPreparation>['retireReferences'];
  }> | undefined;
  let modelRuntimeView: ReturnType<typeof issueInferTrustedRuntimeView> | undefined;
  let modelRuntimeStartupView: ReturnType<typeof associateInferTrustedStartupView>;
  let modelSdkStaticOriginals: Parameters<typeof bindInferTrustedSdkStaticModules>[2];
  let modelProviders: ConfiguredModelProviders['providers'];
  let projectTasks: ConfiguredModelProviders['projectTasks'] | InstalledMockModels |
    Awaited<ReturnType<typeof loadInstalledProjectModelTasks>>;
  let persistModelOriginals: ConfiguredModelProviders['persistOriginals'];
  let configuredModelInstallation: ConfiguredModelProviders['modelInstallationForRuntime'];
  let mockModels: InstalledMockModels | undefined;
  let mockAccount: MockAccountBinding | undefined;
  let retireLocalCheckpointAnswer: (() => void) | undefined;
  let projectCanonicalHost: Awaited<ReturnType<OpenCanonicalValuesInstallation>> | undefined;
  let projectCanonicalPublisher: Awaited<ReturnType<NonNullable<typeof projectCanonicalHost>['openPublisher']>> | undefined;
  let mockEffectObservation: MockEffectObservation | undefined;
  let mockEffectObservationMethods: Pick<MockEffectObservation, 'limits' | 'statusFor' | 'closeFor'> | undefined;
  let localFileEffectInstallation: Awaited<ReturnType<EmbeddedHostPreparation['installProjectEffects']>> | undefined;
  const mockEffectRuns = new Map<unknown, MockEffectRun>();
  let mockEffectOriginals = new WeakMap<object, MockEffectRun>();
  const localFileEffectRuns = new Map<unknown, LocalFileEffectRun>();
  let localFileEffectOriginals = new WeakMap<object, LocalFileEffectRun>();
  // Nominal association in this SAME Host, not a capacity pool or Run Owner.
  // A key is an actual Common-issued Scope; its value is retired only after
  // that Scope's original Common cleanup succeeds.
  const modelRuntimeScopes = new WeakMap<object, ModelRuntimeScope>();
  const runtimeTarget = () => `${process.version}/${process.platform}/${process.arch}` +
    `/openssl:${process.versions.openssl}/v8:${process.versions.v8}`;
  const runtimeOriginals = () => ({host, supplier: openInstalledHost,
    installation: originalInstallation!, generation: host, runtime: process,
    moduleLifetime: import.meta, transport: llm?.transport, target: runtimeTarget()});
  function assertModelRuntime() {
    checkInferTrustedRuntimeView(modelRuntimeView, runtimeOriginals());
    if (modelRuntimeStartupView !== undefined) {
      requireInferTrustedStartupView(modelRuntimeStartupView, runtimeOriginals());
    }
    const selectedStore = projectCanonicalPublisher?.view;
    if (selectedStore !== undefined) {
      checkInferTrustedStore(modelRuntimeView, runtimeOriginals(), selectedStore, publicationStoreModule);
      if (selectedStore.status().closed) throw clientOperationError('InferTrustedStoreClosed');
    }
  }
  function assertNewModelRuntime() {
    if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
    assertModelRuntime();
  }
  function bindModelSdkStaticOriginals(originals: Parameters<typeof bindInferTrustedSdkStaticModules>[2]) {
    // Existing borrow/current rechecks remain legal while cleanup is pending;
    // this check is not new-allocation or send admission during Host closing.
    assertModelRuntime();
    // The ordinary trusted Host borrows the loaded SDK originals through the
    // installed Provider's retained closure. It does not need an early/eager
    // import history and must not manufacture that distinct recipe's proof.
    // Its same-Host/current Provider checks and actual I/O admission remain.
    if (modelRuntimeStartupView === undefined) return undefined;
    bindInferTrustedSdkStaticModules(modelRuntimeView, runtimeOriginals(), originals);
    checkInferTrustedSdkStaticModules(modelRuntimeView, runtimeOriginals(), originals);
    modelSdkStaticOriginals ??= originals;
    // One private same-Host function, not a new closure at every current check.
    // Old static-only selections remain legal until a supplier explicitly
    // requires the distinct exact eager startup responsibility.
    return requireModelSdkEagerStartup;
  }
  function requireModelSdkEagerStartup() {
    assertModelRuntime();
    checkInferTrustedSdkEagerModules(modelRuntimeView, runtimeOriginals(),
      modelSdkStaticOriginals);
  }
  function retireModelPreparationReferences() {
    const consumer = clientProgramPreparationReferences;
    if (consumer !== undefined) {
      Reflect.apply(consumer.retire, consumer.owner, []);
      clientProgramPreparationReferences = undefined;
    }
    const original = preparedSourceEnvironment;
    if (original !== undefined) {
      // Cut this Host's association only after its existing shutdown duties.
      // Other holders may retain the pure immutable Environment; no physical
      // ACK or global invalidation is implied by releasing these aliases.
      retireSourceAliasPublicationOriginal(original.moon, original.environment, original.publication);
      preparedSourceEnvironment = undefined;
    }
    modelSdkStaticOriginals = undefined;
    // Drop the installer's borrowed configuration/callback and table links
    // only at the same final cleanup boundary. This is NOT process/native ACK.
    originalInstallation = undefined;
    llm = undefined;
    modelProviders?.clear();
    // This drops DATA/backreferences only after the same Host shutdown duties
    // retire. It is not physical read/Provider/Store or numerical release ACK.
    projectTasks = undefined;
    persistModelOriginals = undefined;
    configuredModelInstallation = undefined;
    projectProfile?.retire(projectRuntime);
    if (project !== undefined) retireInstalledProjectConfiguration(project, projectRuntime);
    projectProfile = undefined;
    projectRuntime = undefined;
    project = undefined;
    // Actual FileTarget children close through installedEffect before this
    // final Host boundary. These remaining Run/limit links are copied managed
    // references, not another physical ACK or a Source/Model capacity credit.
    mockEffectRuns.clear();
    mockEffectOriginals = new WeakMap();
    // The installed Effect has already closed its actual read/write children.
    // These remaining original Run associations are managed references only.
    localFileEffectRuns.clear();
    localFileEffectOriginals = new WeakMap();
    localFileEffectInstallation = undefined;
    mockEffectObservation = mockEffectObservationMethods = undefined;
    retireLocalCheckpointAnswer?.();
    retireLocalCheckpointAnswer = undefined;
    mockAccount = undefined;
  }
  function retireModelRuntime() {
    if (modelRuntimeView !== undefined) {
      if (modelRuntimeStartupView !== undefined) {
        forgetInferTrustedStartupView(modelRuntimeStartupView, host, host);
        modelRuntimeStartupView = undefined;
      }
      forgetInferTrustedRuntimeView(modelRuntimeView, host, host);
      modelRuntimeView = undefined;
    }
    retireModelPreparationReferences();
  }
  preparation?.retainReferenceRetirement(retireModelPreparationReferences);
  try {
  hostCapacityPolicy = snapshotHostCapacityPolicy(hostCapacityPolicy);
  hostLookupExecutionPolicy = snapshotHostLookupExecutionPolicy(hostLookupExecutionPolicy);
  if (connectorTable !== undefined) assertInstalledConnectorTable(connectorTable);
  validateValuesMaxRows(valuesMaxRows);
  validateSourceFreeMaxWork(sourceFreeMaxWork);
  requestMemory = snapshotRequestMemory(requestMemory);
  validateSourceNamespace(sourceNamespace);
  validateSourceNamespace(sourceSelectorNamespace);
  if (workspaceId !== undefined && !validClientConnection({mode, owner: mode,
    consentRefs: [], runners: [], workspaceId})) {
    throw new TypeError('InvalidInstalledWorkspaceBinding');
  }
  if (typeof retainedRelationOutput !== 'boolean') {
    throw new TypeError('InvalidLocalRetainedOutputConfiguration');
  }
  const principalId = userInfo().username;
  const selectedSourcePaths = preparation === undefined
    ? installedSourcePaths({sourceProfilePath, sourceProfilePaths})
    : preparation.selectSourceProfilePaths({sourceProfilePath, sourceProfilePaths},
      process.env.ACTQL_LOCAL_SOURCE_PROFILE, root, principalId);
  const selectedEffectPaths = installedEffectPaths({effectProfilePath, effectProfilePaths});
  if (valuesMaxRows !== undefined &&
      (effectInstallation !== undefined || selectedEffectPaths.length > 0)) {
    throw new TypeError('InvalidLocalValuesRowLimit');
  }
  if (effectInstallation !== undefined && selectedEffectPaths.length > 0) {
    throw new TypeError('InvalidInstalledEffectSite');
  }
  const journalDirectory = join(root, 'requests');
  // Root-format admission can create and fsync the first marker. Retain the
  // actual Host subject before that operation, not only before SQLite open.
  preparation?.retainHostJournalPreparation(root, principalId, journalDirectory);
  // The actual Journal facility precedes even root-format creation/fsync.
  // Initial control and Source/Compute admissions cannot cover this write.
  const selectedJournalOwner = await preparation.prepareHostJournal();
  const originalSourcePreparation = preparation.sourcePreparation();
  const mockSourceInstallation = originalSourcePreparation !== undefined &&
    projectProfile?.originalsForRuntime(projectRuntime).selected === 'mock';
  const configuredAccount = authorization?.accountConfig !== undefined || authorization?.accountConfiguration !== undefined
    ? authorization : undefined;
  const standardLocal = mode === 'local' && configuredAccount === undefined &&
    (authorization === undefined || authorization !== null && typeof authorization === 'object' && !Array.isArray(authorization));
  const checkpointAuthorization = configuredAccount ?? (standardLocal ? authorization : undefined);
  const missingRemoteSubmissionAccount = mode === 'remote' && configuredAccount === undefined
    ? authorization === undefined ? 'authorization_omitted' : 'account_missing'
    : undefined;
  let accountlessMetadata: 'none' | 'empty' | 'retained' = 'none';
  if (missingRemoteSubmissionAccount !== undefined) {
    const runtime: Readonly<{
      clientNodeAccountlessHttpsMetadata(database: boolean, hasHostSigning: () => boolean,
        settings: () => string, hasOldMarker: () => boolean): 'none' | 'empty' | 'retained';
    }> = await import(runtimeUrl.href);
    function checkpointSettings() {
      if (authorization === undefined) return 'none';
      if (authorization === null || typeof authorization !== 'object' || Array.isArray(authorization)) return 'invalid';
      return hasInstalledCheckpointSettings(authorization) ? 'signed' : 'none';
    }
    accountlessMetadata = runtime.clientNodeAccountlessHttpsMetadata(hasCanonicalHostDatabase(root),
      () => authorization?.hostKey !== undefined, checkpointSettings,
      () => existsSync(join(root, 'host-format.json')));
  }
  const retainedHttpsCheckpoints = accountlessMetadata === 'retained';
  const emptyAccountlessHttps = accountlessMetadata === 'empty';
  const reportSubmissionEpochAvailability = (report: DiagnosticDelivery) => {
    if (missingRemoteSubmissionAccount !== undefined) {
      if (authorization?.observe === undefined) {
        process.emitWarning(missingRemoteSubmissionAccount, 'SubmissionEpochUnavailable');
      } else {
        report('submission_epoch_unavailable', {reason: missingRemoteSubmissionAccount});
      }
    }
  };
  const authorizesSubmissionOperation = (operation: string) =>
    missingRemoteSubmissionAccount === undefined ||
    operation !== 'submit-intent' && operation !== 'submit-named-intent' && operation !== 'restart-intent';
  const modelSdkInstallation = llm === undefined ? undefined : preparation.modelSdkInstallation();
  const checkpointModel = modelInstallation ?? modelSdkInstallation?.verifiedSdkInstallations ??
    (llm !== undefined && project !== undefined &&
      installedProjectOriginalsForRuntime(project, projectRuntime).modelRegistry !== undefined ? project : undefined);
  const configuredSources = selectedSourcePaths.length > 0 && selectedEffectPaths.length === 0 &&
    originalSourcePreparation === undefined && effectInstallation === undefined;
  const configuredModel = llm !== undefined || modelInstallation !== undefined;
  const configuredSourceOnly = configuredSources && !configuredModel;
  const configuredSourceModel = configuredSources && configuredModel && !existsSync(join(root, 'host-format.json'));
  const combinedSource = configuredSourceOnly || configuredSourceModel;
  const injectedEffectRecovery = installedEffectRecovery(effectInstallation);
  const configuredEffectProfile = selectedEffectPaths.length !== 0;
  const retainedEffectRoot = configuredEffectProfile && hasCanonicalHostDatabase(root);
  // A later Source or Model can require approval after an earlier Source
  // has been read. Keep the capture owner until the combined Effect claim
  // can retain and restore those inputs without opening the providers again.
  const requiresSourceCapture = selectedSourcePaths.length > 1 ||
    (selectedSourcePaths.length === 1 && configuredModel);
  const usesCombinedEffectSite = configuredEffectProfile || injectedEffectRecovery !== undefined;
  const selectedCheckpointProfile = checkpointAuthorization == null ? undefined :
    selectInstalledCheckpointProfile(checkpointAuthorization, checkpointModel, {
      configuredSourceOnly, configuredEffectProfile: usesCombinedEffectSite, standardLocal,
      rejectCanonicalLegacyRoot: () => rejectCanonicalHostState(root),
      sourceFree: selectedSourcePaths.length === 0 && selectedEffectPaths.length === 0 &&
        originalSourcePreparation === undefined && effectInstallation === undefined && !configuredModel,
    });
  const signedFileAccount = selectedCheckpointProfile === 'combined-file-signed';
  const checkpointProfile = signedFileAccount ? 'combined-signed' : selectedCheckpointProfile;
  const ordinaryProjectSource = mode === 'local' && originalSourcePreparation !== undefined &&
    !mockSourceInstallation && checkpointModel === undefined && llm === undefined &&
    (checkpointProfile === undefined || checkpointProfile === 'combined' || checkpointProfile === 'combined-signed');
  const projectSourceModel = mode === 'local' && originalSourcePreparation !== undefined &&
    !mockSourceInstallation && checkpointModel !== undefined &&
    selectedSourcePaths.length === 0 && !configuredEffectProfile && effectInstallation === undefined;
  const admitsCombinedHost = retainedHttpsCheckpoints || mockSourceInstallation ||
    (standardLocal || configuredAccount !== undefined) &&
    (usesCombinedEffectSite || (originalSourcePreparation === undefined || ordinaryProjectSource || projectSourceModel) &&
      (selectedSourcePaths.length === 0 || combinedSource) &&
      effectInstallation === undefined);
  if (!admitsCombinedHost && !emptyAccountlessHttps) {
    await rejectLegacyHostControlRoot(root);
    throw clientOperationError('ClientExecutionProfileUnsupported', new Error(
      missingRemoteSubmissionAccount !== undefined ? 'accountless root or installation' :
      originalSourcePreparation !== undefined ? 'Project Source with additional execution' :
      configuredEffectProfile ? 'Source preparation before Effect' :
      effectInstallation !== undefined ? 'injected Effect lacks combined recovery' :
      'Host deployment has no combined owner'));
  }
  const emptyMetadataOwner = emptyAccountlessHttps && 'prepareCanonicalRoot' in selectedJournalOwner
    ? selectedJournalOwner : undefined;
  if (emptyAccountlessHttps) {
    if (await emptyMetadataOwner?.prepareCanonicalRoot({kind: 'configured',
      files: [...selectedSourcePaths, ...selectedEffectPaths]}) !== 'fresh') {
      throw clientOperationError('UnknownHostRootFormat');
    }
  }
  if (!mockSourceInstallation && llm !== undefined) {
    // The normal Host trusts its supported platform and embedding application.
    // Retain the actual installation/currentness identity, not an exact patch,
    // preload ancestry, process-once lifetime or whole-runtime allocation proof.
    // This reference view supplies no Run limit, Model I/O or send authority.
    modelRuntimeView = issueInferTrustedRuntimeView(runtimeOriginals());
    // Preserve the optional explicit diagnostic recipe when actually present;
    // an ordinary Host does not reconstruct or require its missing history.
    modelRuntimeStartupView = associateInferTrustedStartupView(modelRuntimeView, runtimeOriginals());
    assertNewModelRuntime();
  }
  const moon = await import(runtimeUrl.href);
  const projectOriginal = project === undefined ? undefined :
    installedProjectOriginalsForRuntime(project, moon);
  if (projectProfile !== undefined && (projectRuntime !== moon ||
      projectProfile.originalsForRuntime(moon).configuration !== projectOriginal?.configuration)) {
    throw clientOperationError('ForeignInstalledProjectProfile');
  }
  function assertProjectRuntime() {
    if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
    if (project !== undefined &&
        installedProjectOriginalsForRuntime(project, moon) !== projectOriginal) {
      throw clientOperationError('ForeignInstalledProjectOriginal');
    }
    if (modelRuntimeView !== undefined) assertNewModelRuntime();
  }
  if (modelRuntimeView !== undefined) assertModelRuntime();
  // Open the original initial Resource before any configured Source load.
  // This owner survives Requests; Environment/sequence views are constructed
  // later and cannot stand in for this actual original carrier.
  const installationServices = preparation === undefined
    ? createInstalledHostServices({root, principalId, moon, assertCurrent: assertProjectRuntime})
    : preparation.sourceInitializationServices(moon, root, principalId, assertProjectRuntime);
  const accountConstruction = preparation === undefined ? undefined
    : installedAccountConstruction(installationServices);
  const control = runtimeCore(moon).publicationControl;
  const storeAuthorityCid = localPublicationStoreAuthorityCid(root, principalId);
  type StandardSubjects = Parameters<typeof prepareCanonicalStandardAccount>[2];
  async function withStandardAccountSubjects<T>(realizationKey: string,
      projectSources: ReturnType<typeof readInstalledProjectSourcePreparation>['sources'] | undefined,
      use: (subjects: StandardSubjects) => Promise<T>): Promise<T> {
    const subjectFrame = accountConstruction?.begin();
    try {
      const inventory = projectSources === undefined ? sourceCheckpointInventory?.connections : undefined;
      const visitConnections = (visit: (connection: string) => void, validate = false) => {
        if (projectSources !== undefined) {
          for (const source of projectSources) visit(source.connection);
        } else if (inventory !== undefined) {
          for (const connection of inventory) visit(connection!);
        } else {
          const add = (source: Parameters<typeof installedSourceReadAccesses>[0]) => {
            if (validate) {
              for (const access of installedSourceReadAccesses(source)) visit(access.connection!);
            } else if (source.sourceReadAccesses === undefined) visit(source.sourceAccess.connection!);
            else for (const access of source.sourceReadAccesses) visit(access.connection!);
          };
          if (sourceProfile?.sources !== undefined) {
            for (const source of sourceProfile.sources) add(source);
          } else if (sourceProfile !== undefined) add(sourceProfile);
        }
      };
      const originalModelTasks = (projectTasks?.originalsForRuntime(moon) ?? []) as readonly ModelAccountTask[];
      if (subjectFrame !== undefined) {
        let units = 0n, count = 0n;
        visitConnections(connection => {units += BigInt(connection.length); count++;});
        for (const task of originalModelTasks) units += BigInt(task.providerId.length + task.taskCid.length);
        subjectFrame.record(units + 512n, 64n + 16n * (count + BigInt(originalModelTasks.length)), 4n);
      }
      let configuredConnections = inventory;
      if (configuredConnections === undefined) {
        const distinct = new Set<string>();
        visitConnections(connection => distinct.add(connection), true);
        configuredConnections = [...distinct].sort();
      }
      const modelTasks = originalModelTasks.map(entry => [entry.providerId, entry.taskCid] as const)
        .sort((left, right) => left[0] < right[0] ? -1 : left[0] > right[0] ? 1
          : left[1] < right[1] ? -1 : left[1] > right[1] ? 1 : 0);
      const controlConnection = authorization?.siteKey ?? 'actql-remote-host';
      const selected = Object.freeze<StandardSubjects>({
        controlConnection, configuredConnections: configuredConnections as readonly string[], modelTasks,
        requestTarget: [controlConnection, realizationKey],
      });
      const result = await use(selected);
      subjectFrame?.hold(); subjectFrame?.finish(true);
      return result;
    } catch (cause) {subjectFrame?.failure(cause); subjectFrame?.finish(false); throw cause;}
  }
  function configuredHostScope() {
    return cid({version: 'actql-local-owner-scope/0.1', root, principalId,
      ...(hostCapacityPolicy === undefined ? {} : {hostCapacityPolicyCid: effectiveHostCapacityPolicyCid}),
      ...(hostLookupExecutionPolicy === undefined ? {} :
        {hostLookupExecutionPolicyCid: contentCid(hostLookupExecutionPolicy)})});
  }
  function openCanonicalHost(standardRealization: string,
      projectSources?: ReturnType<typeof readInstalledProjectSourcePreparation>['sources']) {
    const options = {directory: join(root, 'publication'), ...hostResultStorePolicy};
    const account = mockAccount?.authorization ?? configuredAccount;
    const configuredScope = configuredHostScope();
    const source = {moon, principal: principalId, observedAt: now(),
      localSource: {scope: configuredScope, sourceSubmission: combinedSource},
      ...(mockSourceInstallation ? {} : {rootRoster: {kind: 'configured' as const,
        files: [...selectedSourcePaths, ...selectedEffectPaths,
          ...(typeof account?.accountConfig === 'string' ? [account.accountConfig] : [])]}})};
    const epoch = {submissionEpochNow: authorization?.faultInjection?.submissionEpochNow,
      submissionEpochTtlMs: authorization?.faultInjection?.submissionEpochTtlMs};
    if (retainedHttpsCheckpoints) {
      return preparation.openCanonicalValuesInstallation(options, {...source, profile: 'retained-checkpoints',
        connection: authorization?.siteKey ?? 'actql-remote-host', httpsScope: configuredScope}, epoch, accountConstruction);
    }
    return account === undefined
      ? withStandardAccountSubjects(standardRealization, projectSources, subjects =>
        preparation.openCanonicalValuesInstallation(options, {...source, profile: 'standard', subjects},
          epoch, accountConstruction))
      : preparation.openCanonicalValuesInstallation(options, {...source, profile: 'configured',
        httpsScope: mode === 'remote' ? configuredScope : undefined,
        ...(retainedEffectRoot ? {retainedOtherTransportScope: configuredScope} : {}),
        ...(mode === 'local' && retainedEffectRoot && selectedSourcePaths.length !== 0
          ? {retainedSourceAdoption: {authorityScopeCid: configuredScope}} : {}),
        currentAuthorization: {...account, siteKey: account.siteKey ?? 'actql-remote-host'}}, epoch, accountConstruction);
  }
  const installedResultDataPolicy = resultDataPolicy === undefined ? undefined :
    control.admitSourceFreeResultPolicy(resultDataPolicy, localContractLimits);
  const evidenceConfiguration = configureInferEvidence(inferEvidence);
  // The explicit Mock profile never registers a configured physical Provider.
  // Its portable Model owner retains the original fixture Task and answers;
  // neither that DATA installation nor this empty physical table grants send.
  const modelTaskLimits = Object.freeze({maxBytes: 65536, maxNodes: 4096, maxDepth: 64,
    maxMembers: 256, contractNodes: 4096, contractDepth: 64,
    contractTextBytes: 65536, maxWork: 2097152});
  if (!mockSourceInstallation && llm !== undefined) {
    const configured = await installConfiguredModelProviders({moon,
      register: llm.transport, project, taskLimits: modelTaskLimits, runtimeUrl: runtimeUrl.href,
      installationServices, assertCurrent: assertProjectRuntime,
      assertHostRuntime: assertModelRuntime, assertNewHostRuntime: assertNewModelRuntime,
      bindSdkStaticOriginals: bindModelSdkStaticOriginals,
      ...modelSdkInstallation});
    modelProviders = configured.providers;
    projectTasks = configured.projectTasks;
    persistModelOriginals = configured.persistOriginals;
    configuredModelInstallation = configured.modelInstallationForRuntime;
  } else modelProviders = new Map();
  const modelAdmission = moon as typeof moon & Readonly<{
    clientNodeModelPreparesBeforeWrite(combinedModel: boolean, retainedEffectRoot: boolean, mockInstallation: boolean,
      configuredSourceModel: boolean, explicitSourceNamespace: boolean, providersExist: boolean,
      hasValidationOnlyProvider: () => boolean): boolean;
    clientValuesFirstModelRefusalIsDefinite(acquisitions: number, hasSerialization: () => boolean,
      hasInstalledSelection: () => boolean, consumeOriginalRefusal: () => boolean): boolean;
  }>;
  const modelPreparationBeforeWrite = modelAdmission.clientNodeModelPreparesBeforeWrite(
    checkpointProfile === 'combined-model', retainedEffectRoot, mockSourceInstallation, configuredSourceModel,
    sourceNamespace !== undefined || sourceSelectorNamespace !== undefined, modelProviders.size !== 0,
    () => [...modelProviders.values()].some(provider =>
      (provider.taskOriginals?.() ?? [provider]).some(original => !installedModelDispatchReady(original))));
  const installedDecider = admitsCombinedHost && authorization != null && hasInstalledHostDecider(authorization)
    ? installedHostDeciderOptions(authorization,
      [...trustedReviewers(authorization.reviewers).values()].map(reviewer => reviewer.reviewerId)) : undefined;
  if (installedDecider !== undefined) bindInstalledHostDecider(installationServices, installedDecider);
  const sourceDecider = installedDecider === undefined ? undefined : {...installedDecider, decideInChildScope: true};
  async function loadProjectTasks() {
    if (mockModels === undefined && projectTasks === undefined && project !== undefined &&
        installedProjectOriginalsForRuntime(project, moon).modelRegistry !== undefined) {
      // Installation-time reader ceilings, independent of Model execution.
      projectTasks = await loadInstalledProjectModelTasks(moon, project, modelProviders, {
        limits: modelTaskLimits, assertCurrent: assertProjectRuntime, installationServices,
      });
    }
  }
  const inferSelections = new WeakMap<object, EmbeddedInferSelection>();
  const earlyMockInferPlans = new WeakMap<object, EarlyModelOriginal>();
  const earlyContentPlans = new WeakMap();
  function releaseRequestModelAliases(prepared: object) {
    // The existing registry/Run retirement calls this fixed Host alias cut.
    // A retained Prepared key must not retain its Model graph/provider/Plan.
    // Physical Model and Effect selections keep their separate owners.
    if (inferSelections.get(prepared)?.localMock !== true &&
        earlyMockInferPlans.get(prepared)?.model === undefined) return;
    inferSelections.delete(prepared);
    earlyMockInferPlans.delete(prepared);
  }
  function releaseRequestDomainAliases(prepared: object | undefined) {
    releaseRequestModelAliases(prepared as object);
    // Content calls this only from its same-record alias retirement, after
    // checked Run retirement or the original Request's abort/holder fence.
    earlyContentPlans.delete(prepared as object);
  }
  const effectSubmissions = new WeakMap();
  const effectSelections = new WeakMap();
  // Both installed entrances borrow the same startup's original fixed image.
  // The required preparation owner leaves no unprepared pathname fallback.
  const environmentSource = preparation.readEnvironmentSource();
  const selectedLookupPolicy = hostLookupExecutionPolicy ??
    preparation?.localFilesLookupExecutionPolicy?.(moon);
  // Profile-loaded Sources and independently supplied Remote Effects carry
  // their published generic policy identity. Loading that publication must
  // not replace its policy with the ordinary Local row profile.
  // Ordinary Local materialization, including Remote Values/Source callers,
  // continues to consume the same installed Local Resource row selector.
  const selectBaseEnvironment = (mode === 'remote' && effectInstallation !== undefined) ||
      selectedSourcePaths.length !== 0 || selectedEffectPaths.length !== 0
    ? selectInstalledHostEnvironment : selectInstalledLocalMaterializationEnvironment;
  const baseEnvironmentWire = originalInstallation!.declaredFileBaseEnvironmentWire ?? selectBaseEnvironment(
    moon, environmentSource.trimEnd(), hostCapacityPolicy, selectedLookupPolicy, requestMemory,
    selectBaseEnvironment === selectInstalledLocalMaterializationEnvironment &&
      calendarArtifact === undefined && modelInstallation === undefined && mockModels === undefined &&
      (project === undefined || installedProjectOriginalsForRuntime(project, moon).modelRegistry === undefined));
  // Both adapters restore published declarations without provider I/O. The
  // combined environment is admitted before either can dispatch work.
  let sourceProfile: InstalledHostSourceProfile | undefined;
  let sourcePublicationSources: readonly SourceInventoryMember[] | undefined;
  let sourceCheckpointInventory: EmbeddedInstallation['sourceCheckpointInventory'];
  let installedEffect: EffectInventory | undefined;
  const namespaceId = 'local';
  let authorityScopeCid: string;
  let diagnostic!: DiagnosticDelivery;
  let registry: DispatchInstallation['registry'];
  let values: string;
  let fragment: string;
  let ordered: string;
  let modelController: ConfiguredModelContinuation | undefined;
  const missingModelExecutionRefusals = new WeakSet();
  const unavailableRestoredModelProviders = new WeakSet<object>();
  let prepareSubmit: InstalledSubmitPreparation;
  let environmentWire: string, effectiveHostCapacityPolicyCid: string | undefined;
  let environmentBody, environmentEvidenceCid, composedEnvironment, finalEnvironmentOriginal;
  let updateTargetOriginals: ReturnType<typeof installUpdateTargetOriginals>;
  function assertMockEffectRunOriginal(original: object) {
    assertProjectRuntime();
    preparation.assertResultPublicationCurrent();
    const retained = mockEffectOriginals.get(original);
    if (retained === undefined || retained.original !== original ||
        mockEffectRuns.get(retained.prepared) !== retained) {
      throw clientOperationError('ForeignInstalledMockEffectRun');
    }
    if (retained.failure !== undefined) throw retained.failure;
    // A retired Source/Compute Scope does not retire this business Run's file
    // requests. Its authorization/claims remain the existing Effect owners'.
    return retained;
  }
  function retainMockEffectRunOriginal(facts: EffectResourceOriginal) {
    assertProjectRuntime();
    if (mockEffectObservationMethods === undefined || facts.prepared === undefined ||
        facts.compilation === undefined || facts.allowed === undefined ||
        facts.definition === undefined || facts.identity === undefined) {
      throw clientOperationError('InstalledMockEffectResourcesUnavailable');
    }
    let retained = mockEffectRuns.get(facts.prepared);
    if (retained !== undefined) {
      assertMockEffectRunOriginal(retained.original);
      if (retained.compilation !== facts.compilation || retained.allowed !== facts.allowed ||
          retained.definition !== facts.definition || retained.identity !== facts.identity) {
        throw clientOperationError('ForeignInstalledMockEffectRun');
      }
      return retained.original;
    }
    if (mockEffectRuns.size === 4096) throw clientOperationError('InstalledMockEffectRunLimit');
    retained = {prepared: facts.prepared, compilation: facts.compilation, allowed: facts.allowed,
      definition: facts.definition, identity: facts.identity, original: Object.freeze({}),
      checkedRun: undefined, limits: undefined, failure: undefined,
      readmittedAllowed: undefined, readmittedDefinition: undefined};
    mockEffectRuns.set(facts.prepared, retained);
    mockEffectOriginals.set(retained.original, retained);
    try {
      // Validate the same actual Common prepared/allowed/definition original.
      // This creates no Run, Ledger, Allow, physical reservation or replacement.
      retained.checkedRun = checked(moon.clientProgramBindCompiledEffectRun(
        facts.prepared, facts.allowed, facts.definition));
      retained.limits = Reflect.apply(mockEffectObservationMethods.limits,
        mockEffectObservation, [retained.original]);
      assertMockEffectRunOriginal(retained.original);
      return retained.original;
    } catch (cause) {retained.failure = cause; throw cause;}
  }
  const mockEffectResources = Object.freeze({
    bindRunOriginal(facts: EffectResourceInput) {
      const recovered = facts.recovered;
      if (recovered !== undefined) {
        // The scoped resume already admitted the original Run and bound its
        // restored compilation to the retained physical owner.
        return retainMockEffectRunOriginal({...recovered, identity: recovered.identity ?? recovered.requestIdentity});
      }
      const retained = mockEffectRuns.get(facts.prepared);
      if (retained === undefined || retained.compilation !== facts.compilation ||
          retained.identity !== facts.identity) {
        throw clientOperationError('ForeignInstalledMockEffectRun');
      }
      assertMockEffectRunOriginal(retained.original);
      // A cold readmission can own another typed handle for this complete
      // request. It still must authenticate the winning saved definition and
      // evidence below; it never replaces the physical owner's original.
      const initial = retained.identity === facts.identity &&
        retained.definition === facts.definition &&
        (facts.allowed === undefined || retained.allowed === facts.allowed);
      const readmitted = retained.identity === facts.identity &&
        retained.readmittedDefinition !== undefined &&
        retained.readmittedDefinition === facts.definition &&
        retained.readmittedAllowed === facts.allowed;
      if (!initial && !readmitted) {
        // Rehearsal: refusal preserves the original-handle requirement.
        // This caller still needs a combined readmission proof.
        throw clientOperationError('ForeignInstalledMockEffectRun', new Error('combined Mock effect readmission proof'));
      }
      return retained.original;
    },
    assertCurrent(original: object) {assertMockEffectRunOriginal(original);},
    limits(original: object) {
      const retained = assertMockEffectRunOriginal(original);
      if (retained.limits === undefined) throw clientOperationError('InstalledMockEffectResourcesUnavailable');
      return retained.limits;
    },
  });
  function assertLocalFileEffectRunOriginal(original: object) {
    assertProjectRuntime();
    preparation.assertResultPublicationCurrent();
    const retained = localFileEffectOriginals.get(original);
    if (retained === undefined || localFileEffectRuns.get(retained.prepared) !== retained) {
      throw clientOperationError('ForeignInstalledLocalFileEffectRun');
    }
    return retained;
  }
  const projectEffectJournalRuns = new WeakMap<object,
    Readonly<{original: EffectResourceOriginal; assertCurrent(): undefined}>>();
  function retainProjectEffectJournalRun(original: EffectResourceOriginal, assertCurrent: () => undefined) {
    if (localFileEffectInstallation === undefined) return;
    const {prepared} = original;
    if (typeof prepared !== 'object' || prepared === null) {
      throw clientOperationError('ForeignInstalledLocalFileEffectRun');
    }
    projectEffectJournalRuns.set(prepared, {original, assertCurrent});
  }
  const localFileEffectResources = Object.freeze({
    bindRunOriginal(facts: EffectResourceInput) {
      assertProjectRuntime();
      preparation.assertResultPublicationCurrent();
      const actual = facts.recovered ?? facts;
      const prepared = actual.prepared, allowed = actual.allowed, definition = actual.definition;
      // restoreOriginal already authenticated this physical owner's Request
      // against the independently readmitted Journal Request. Preserve that
      // original; equal admitted handles are not interchangeable pointers.
      const identity = actual.identity ?? actual.requestIdentity;
      if (prepared === undefined || allowed === undefined || definition === undefined || identity === undefined) {
        throw clientOperationError('InstalledLocalFileEffectResourcesUnavailable');
      }
      const requestId = moon.clientRequestCallerId(identity);
      const definitionWire = moon.strategyPublicationContractJson(definition);
      if (moon.clientRequestAuthorityScopeCid(identity) !== authorityScopeCid) {
        throw clientOperationError('ForeignInstalledLocalFileEffectRun');
      }
      const retainedOriginal = projectEffectJournalRuns.get(prepared as object);
      if (retainedOriginal === undefined || retainedOriginal.original.identity !== identity ||
          retainedOriginal.original.allowed !== allowed || retainedOriginal.original.definition !== definition) {
        throw clientOperationError('ForeignInstalledLocalFileEffectRun');
      }
      retainedOriginal.assertCurrent();
      // A validated saved Run may have new local handles after reopen. Common
      // checks their nominal prepared/allowed/definition relationship; matching
      // strings alone cannot bind a copied handle or issue another Run/Ledger.
      const checkedRun = checked(moon.clientProgramBindCompiledEffectRun(prepared, allowed, definition));
      const baseLimits = preparation.localFilesEffectLimits(moon);
      const managed = facts.managedEffect;
      let limits: LocalFileEffectRun['limits'] = baseLimits;
      if (managed !== undefined) {
        if (managed.runtime !== moon || managed.prepared !== prepared || managed.request !== identity ||
            managed.closed || typeof managed.controlConstruction !== 'function' ||
            typeof moon.clientProgramInstalledEffectManagedPlanShape !== 'function') {
          throw clientOperationError('ForeignInstalledLocalFileEffectRun');
        }
        // The exact adopted Plan supplies only a refusal ceiling. Capture and
        // recovery still fund actual rows on this Run's existing controls.
        const shape = managed.controlConstruction(moon,
          moon.clientProgramInstalledEffectManagedPlanShape, [managed.operationPlan]);
        const rows = runtimeField(shape, 0) as number | undefined, members = runtimeField(shape, 1) as number;
        if ((rows !== undefined && (!Number.isSafeInteger(rows) || rows < 0 || rows > 2147483647)) ||
            !Number.isSafeInteger(members) || members < 1 || members > 2147483647) {
          throw clientOperationError('InstalledLocalFileEffectResourcesUnavailable');
        }
        limits = Object.freeze({...baseLimits, maxRows: rows === undefined ? 2147483647 : Math.min(2147483647, rows * members),
          maxEffects: members});
      }
      let retained = localFileEffectRuns.get(prepared);
      if (retained === undefined) {
        if (localFileEffectRuns.size === 4096) throw clientOperationError('InstalledLocalFileEffectRunLimit');
        retained = {prepared, checkedRun, requestId, definitionWire,
          original: Object.freeze({}), limits};
        localFileEffectRuns.set(prepared, retained);
        localFileEffectOriginals.set(retained.original, retained);
      } else if (retained.requestId !== requestId || retained.definitionWire !== definitionWire) {
        throw clientOperationError('ForeignInstalledLocalFileEffectRun');
      } else {
        if (Object.keys(limits).some(key => limits[key] !== retained!.limits[key])) {
          throw clientOperationError('ForeignInstalledLocalFileEffectRun');
        }
        retained.checkedRun = checkedRun;
      }
      assertLocalFileEffectRunOriginal(retained.original);
      return retained.original;
    },
    assertCurrent(original: object) {assertLocalFileEffectRunOriginal(original);},
    limits(original: object) {return assertLocalFileEffectRunOriginal(original).limits;},
  });
  function selectedInstalledEffect({prepared, compilation, updateTargetSelections}:
    Partial<Pick<EffectExecutionFacts, 'compilation' | 'updateTargetSelections'>> & Readonly<{prepared?: unknown}>) {
    const selections = updateTargetSelections ?? updateTargetOriginals?.selectionsOf(prepared);
    const implementation = installedEffect ?? effectInstallation;
    if (implementation?.effects === undefined) {
      validateInstalledUpdateOwnerSelections(implementation, selections, prepared);
      return implementation;
    }
    let selected = effectSelections.get(prepared as object);
    if (selected === undefined) {
      selected = installedEffectFor<EffectMember>(installedEffect as RoutableEffect,
        installedRowEffectDescriptors(moon, prepared, compilation));
      selected.assertPrepared?.({moon, prepared, compilation});
      effectSelections.set(prepared as object, selected);
    }
    validateInstalledUpdateOwnerSelections(selected, selections, prepared);
    return selected;
  }
  function recoveredInstalledEffect(facts: Parameters<NonNullable<Parameters<typeof createInstalledEffectSite>[0]['validateRecoveredInstallation']>>[0]) {
    // This selection is supplied by recoverEffectCapture's restoreOriginal
    // callback and checked again below against the retained Preview.
    const selections = facts.recovered.updateTargetSelections as OriginalEffectSelection['selections'];
    facts.recovered.assertUpdateSelectionCurrent?.();
    const provider = (facts.continuation as (NonNullable<typeof facts.continuation> &
      Readonly<{provider?: Readonly<{stage_index?: number}>; stage_index?: number}>) | undefined)?.provider ??
      (facts.continuation as Readonly<{stage_index?: number}> | undefined);
    if (selections !== undefined || Object.hasOwn(provider ?? {}, 'stage_index')) {
      const preview = JSON.parse(facts.control.effectComputationPreviewWire(
        facts.recovered.computation.preview));
      try {
        updateTargetOriginals.validateRecoveredSelectionMembers({
          selections, prepared: (facts.recovered as RecoveredEffect & Partial<OriginalEffectSelection>).prepared,
          compilation: (facts.recovered as RecoveredEffect & Partial<OriginalEffectSelection>).compilation, preview, stageIndex: provider?.stage_index!});
      } catch {
        throw refusedEffectPreparation(clientOperationError('InstalledEffectOriginalSelectionChanged'));
      }
    }
    if (installedEffect?.effects === undefined) {
      validateInstalledUpdateOwnerSelections(installedEffect, selections);
      return installedEffect;
    }
    // The capture owner has already authenticated and admitted this Preview.
    // Select its original contract inventory; never infer a new Program or Run.
    const preview = facts.recovered.computation.preview;
    const body = JSON.parse(facts.control.effectComputationPreviewWire(preview)) as Readonly<{
      effects: readonly (Parameters<typeof updateTargetOriginals.validateRecoveredSelectionMembers>[0]['preview']['effects'][number] &
        Readonly<{source_table_input?: unknown; capability_evidence_cid?: string}>)[];
    }>;
    const descriptors = body.effects.map(member => member.effect_kind === 'command'
      ? {effectId: member.effect_id, kind: 'command', target: member.target,
        commandRef: member.contract, commandCid: member.resolved_command_contract_cid}
      : ({effectId: member.effect_id,
      kind: member.effect_kind, target: member.target, mappingRef: member.mapping,
      mappingCid: member.resolved_mapping_contract_cid,
      ...(member.source_table_input === undefined ? {} : {capabilityCid: member.capability_evidence_cid})}));
    try {
      const selected = installedEffectFor<EffectMember>(installedEffect as RoutableEffect, descriptors);
      validateInstalledUpdateOwnerSelections(selected, selections);
      return selected;
    }
    catch (cause) {
      // This observes only installation metadata before any new provider work.
      // The existing resume owner still preserves attempted unknown outcomes.
      throw refusedEffectPreparation(clientOperationError('InstalledEffectInstallationChanged', cause));
    }
  }
  try {
    const installationSourcePreparation = preparation?.sourcePreparation();
    if (admitsCombinedHost && mode === 'local' && retainedEffectRoot && configuredAccount !== undefined &&
        installationSourcePreparation === undefined) {
      // Adopt and compare the original Account before loading any provider
      // for a Local connection to an already published HTTPS installation.
      openingRetainedLocalEffectJournal = true;
      projectCanonicalHost = await openCanonicalHost(REALIZATION_KEY);
      openingRetainedLocalEffectJournal = false;
    }
    if (mockSourceInstallation) {
      // Consume the SAME selected physical Source preparation. An explicit
      // Mock installation must not load configured live Source profiles, and
      // its actual Account gate still defaults to Missing, never to Allow.
      if (!('prepareCanonicalRoot' in selectedJournalOwner)) {
        throw clientOperationError('HostJournalPreparationUnavailable');
      }
      await selectedJournalOwner.prepareCanonicalRoot({accountDirectory: mockAccountDirectory});
      mockModels = await preparation.installMockModels(moon);
      mockAccount = await preparation.initializeMockAccount(moon, principalId, authorization, mockModels, 'source');
      if (mockAccount !== undefined) authorization = mockAccount.authorization;
      sourceProfile = await preparation.installMockSources(moon, baseEnvironmentWire,
        () => createLocalAuthorizationGate({...authorization, ...sourceDecider,
          principal: principalId, accountConstruction}) as ReturnType<MockSourceInstallation['authorizationFor']>,
        installationServices, (connection, resource, bodyBytes) => {
          selectedJournalOwner.assertCurrent();
          const installed = projectCanonicalHost;
          if (installed === undefined) throw clientOperationError('InstalledMockSeedStoreUnavailable');
          return installed.journal.bindMockSeedStore({installationCid: installed.authorityScopeCid, connection, resource}, bodyBytes);
        }) as InstalledMockSourceProfile & InstalledHostSourceProfile;
      if (preparation.sourcePreparation() !== installationSourcePreparation) {
        throw clientOperationError('InstalledSourcePreparationChanged');
      }
      projectTasks = mockModels;
    } else if (installationSourcePreparation !== undefined) {
      if (selectedSourcePaths.length !== 0) {
        throw clientOperationError('InstalledProjectSourceCompositionUnavailable');
      }
      if (admitsCombinedHost) {
        const bundle = preparation.originalProjectLocalFiles(moon);
        await loadProjectTasks();
        projectCanonicalHost = await openCanonicalHost(bundle.realizationKey, bundle.sources);
        authorization = projectCanonicalHost.currentAuthorization;
        if (modelRuntimeView !== undefined) {
          projectCanonicalPublisher = await projectCanonicalHost.openPublisher();
          bindInferTrustedStore(modelRuntimeView, runtimeOriginals(),
            projectCanonicalPublisher.view, publicationStoreModule);
          assertModelRuntime();
        }
        if (preparation.originalProjectLocalFiles(moon) !== bundle) {
          throw clientOperationError('InstalledSourcePreparationChanged');
        }
      }
      sourceProfile = await preparation.installProjectSources(moon, baseEnvironmentWire,
        () => createLocalAuthorizationGate({...authorization, ...sourceDecider,
          principal: principalId, accountConstruction}) as ReturnType<ProjectSourceInstallation['authorizationFor']>) as ProjectContentSource & InstalledHostSourceProfile;
      if (preparation.sourcePreparation() !== installationSourcePreparation) {
        throw clientOperationError('InstalledSourcePreparationChanged');
      }
    } else if (projectCanonicalHost?.policy.retainedHttpsReadOnly !== true) {
      sourceProfile = await loadInstalledSources(selectedSourcePaths,
        {root, principalId, moon, runtimeUrl, baseEnvironmentWire,
          resolveSecret: resolveSourceSecret, connectorTable, installationServices}) as InstalledHostSourceProfile | undefined;
      // Namespace closure belongs to these loader originals. Managed views
      // retain execution custody but do not carry the loader's metadata proof.
      sourcePublicationSources = sourceProfile?.sources ??
        (sourceProfile === undefined ? [] : [sourceProfile]);
      if (preparation !== undefined) sourceProfile = preparation.bindManagedSources(moon, sourceProfile, diagnostic);
    }
    if (!mockSourceInstallation && projectCanonicalHost?.policy.retainedHttpsReadOnly !== true) {
      installedEffect = await loadInstalledEffects(selectedEffectPaths, {root, principalId, moon,
        runtimeUrl, baseEnvironmentWire, resolveSecret: resolveEffectSecret, connectorTable, installationServices});
      if (installationSourcePreparation !== undefined) {
        const projectEffects = await preparation.installProjectEffects(moon, baseEnvironmentWire,
          () => createLocalAuthorizationGate({...authorization, principal: principalId, accountConstruction}) as ReturnType<ProjectEffectInstallation['authorizationFor']>,
          principalId, localFileEffectResources, sourceProfile!.connectorBindings, installationServices, sourceProfile as ProjectEffectInstallation['sourceProfile']);
        localFileEffectInstallation = projectEffects;
        if (installedEffect === undefined) installedEffect = projectEffects as typeof projectEffects & EffectInventory;
        else {
          // Both returned inventories own their original installations. Reuse
          // the existing composition/cleanup path without loading profiles or
          // reconstructing another Site from matching selector DATA.
          const inventories = [installedEffect, projectEffects];
          const combined = await composeInstalledEffects<EffectMember, Parameters<typeof composeInstalledEffects>[1], EffectMember>(
            inventories.flatMap<EffectMember>(effect => effect.effects ?? [effect]),
            {moon, baseEnvironmentWire, installationServices}, async (effect, _options, retain) => {
              retain(effect as EffectMember & Readonly<{close(): unknown}>); return effect;
            });
          installedEffect = Object.freeze({...combined, queryStoreTargets: Object.freeze(
            inventories.flatMap(effect => effect.queryStoreTargets ?? []))});
        }
      }
    } else if (mockSourceInstallation) {
      if (selectedEffectPaths.length !== 0 || effectInstallation !== undefined) {
        throw clientOperationError('InstalledMockEffectProfileConflict');
      }
      const observeMockEffectWrite = (original: unknown) => {
          const retained = mockEffectOriginals.get(original as object);
          let ref;
          if (retained?.original === original) try {
            ref = {namespaceId, authorityScopeCid,
              runDefinitionCid: moon.strategyPublicationContractIdentity(retained!.definition)};
          } catch { /* The returned write stays observable but unbound. */ }
          // An unreadable physical original must not borrow an ambient
          // caller's Run correlation as a substitute identity.
          diagnostic?.('effect_write_observed', {ref: ref ?? {}});
      };
      installedEffect = await preparation.installMockEffects(moon, baseEnvironmentWire,
        () => createLocalAuthorizationGate({...authorization, principal: principalId, accountConstruction}) as ReturnType<MockEffectInstallation['authorizationFor']>,
        principalId, mockEffectResources, sourceProfile as InstalledMockSourceProfile & InstalledHostSourceProfile,
        observeMockEffectWrite, installationServices) as (Awaited<ReturnType<typeof installPreparedProjectMockEffects>> & EffectInventory) | undefined;
      if (installedEffect !== undefined) {
        // Retain the actual factory result before a fallible observation/current
        // read, so the existing initialization carrier still owns its file child.
        mockEffectObservation = observeInstalledMockEffectResources(installedEffect);
        mockEffectObservationMethods = Object.freeze({limits: mockEffectObservation.limits,
          statusFor: mockEffectObservation.statusFor, closeFor: mockEffectObservation.closeFor});
        if (!Object.values(mockEffectObservationMethods).every(value => typeof value === 'function')) {
          throw clientOperationError('InstalledMockEffectResourcesUnavailable');
        }
      }
      assertProjectRuntime();
    }
    if (installedEffect !== undefined) {
      if (authorization === undefined && !standardLocal) {
        throw new TypeError('InstalledEffectAuthorizationRequired');
      }
      // This constructs inert installed metadata only. Standard bootstrap is
      // still pending; no protected dispatch precedes its actual adoption.
      effectInstallation = createInstalledEffectSite({
        ...(installedEffect.effects === undefined ? installedEffect : {}),
        environmentWire: installedEffect.environmentWire!,
        prepareCaptured: facts => selectedInstalledEffect(facts).prepareCaptured(facts),
        validateRecoveredInstallation: facts => recoveredInstalledEffect(facts),
        prepareRecovered: facts => (recoveredInstalledEffect(facts) as Pick<EffectRoute, 'prepareRecovered'>).prepareRecovered({...facts,
          updateTargetSelections: facts.recovered.updateTargetSelections,
          assertUpdateSelectionCurrent: facts.recovered.assertUpdateSelectionCurrent} as Parameters<EffectRoute['prepareRecovered']>[0]),
      }) as EmbeddedEffectSite;
    }
    if (effectInstallation !== undefined &&
        (typeof effectInstallation.environmentWire !== 'string' ||
          typeof effectInstallation.execute !== 'function' ||
          typeof effectInstallation.resume !== 'function' ||
          effectInstallation.privateEvidenceKey !== undefined &&
            (!(effectInstallation.privateEvidenceKey instanceof Uint8Array) ||
              effectInstallation.privateEvidenceKey.byteLength !== 32))) {
      throw new TypeError('InvalidInstalledEffectSite');
    }
    composedEnvironment = composeInstalledSourceEnvironment(installationServices, moon,
      baseEnvironmentWire, sourceProfile?.environmentOriginal ?? sourceProfile?.environmentWire,
      installedEffect?.environmentOriginal ?? effectInstallation?.environmentWire);
    environmentWire = composedEnvironment.wire;
    if (mockModels === undefined) {
      environmentWire = installedModelEnvironment(moon, baseEnvironmentWire,
        environmentWire, modelInstallation);
    }
    await loadProjectTasks();
    let body;
    if (environmentWire === composedEnvironment.wire) {
      body = {...composedEnvironment.body};
    } else {
      // A changed Model input is a new document, not the composer's original.
      const {evidence_bundle_cid: ignored, ...selectedBody} = JSON.parse(environmentWire);
      void ignored;
      body = selectedBody;
    }
    const capacity = body.host_policy_profile.capacity;
    const policyChanged = calendarArtifact !== undefined ||
      !Object.hasOwn(capacity, 'max_graph_construction_edges') ||
      !Object.hasOwn(capacity, 'max_graph_construction_input_rows') ||
      !Object.hasOwn(capacity, 'max_graph_construction_nodes');
    if (policyChanged) {
      body.host_policy_profile = {...body.host_policy_profile,
        capacity: {max_graph_construction_edges: 1000,
          max_graph_construction_input_rows: 1000,
          max_graph_construction_nodes: 1000, ...capacity}};
      if (calendarArtifact !== undefined) {
        body.host_policy_profile.calendar = installedCalendarSelection(calendarArtifact);
      }
    }
    if (hostCapacityPolicy !== undefined) {
      effectiveHostCapacityPolicyCid = contentCid(body.host_policy_profile.capacity);
    }
    // Semantic artifact metadata is exact value data, not NFC configuration
    // text. Keep the original serialization path when no Calendar is selected.
    if (!policyChanged && environmentWire === composedEnvironment.wire) {
      environmentEvidenceCid = composedEnvironment.evidenceCid;
    } else {
      environmentEvidenceCid = calendarArtifact === undefined ? contentCid(body)
        : bytesCid(Buffer.from(canonicalValueJson(body), 'utf8'));
      environmentWire = calendarArtifact === undefined
        ? canonicalJson({...body, evidence_bundle_cid: environmentEvidenceCid})
        : canonicalValueJson({...body, evidence_bundle_cid: environmentEvidenceCid});
    }
    environmentBody = body;
    if (projectTasks !== undefined) {
      // Extend AFTER Host-local policy encoding. Do not NFC-normalize the
      // original public Task identifier or rebuild its preimage in JS.
      if (mockModels === undefined) {
        const projection = projectTasks.projectEnvironmentForRuntime(moon, environmentWire,
          environmentEvidenceCid, body);
        environmentWire = projection.environmentWire;
        environmentEvidenceCid = projection.evidenceCid;
        if (configuredModelInstallation !== undefined) {
          if (modelInstallation !== undefined) throw new TypeError('ConflictingInstalledModelConfiguration');
          modelInstallation = configuredModelInstallation(moon, environmentWire);
          configuredModelInstallation = undefined;
        }
        // Host policy is unchanged by the original Task-only projection. Borrow
        // that already funded body for flag selection; the new final wire is
        // parsed/admitted only inside its same-owner constructor below.
        environmentBody = body;
      } else {
        // All Task/prompt/execution/retry/backoff bodies came from this same
        // Common profile/normalization. Do not rewrite the original model or
        // choose a different Task/provider from current registry defaults.
        modelInstallation = mockModels.modelInstallationForRuntime(moon, environmentWire,
          environmentEvidenceCid);
        environmentWire = modelInstallation.environmentWire;
        environmentBody = environmentEvidenceCid = undefined;
      }
    }
    verifyInstalledConnectorBindings(sourceProfile as Parameters<typeof verifyInstalledConnectorBindings>[0],
      (installedEffect ?? effectInstallation) as Parameters<typeof verifyInstalledConnectorBindings>[1]);
  } catch (cause) {
    // An adapter that failed before returning its owner must clean up its
    // own partial acquisition. Preserve its original public failure when the
    // Host has acquired nothing else.
    if (sourceProfile === undefined && installedEffect === undefined) {
      throw cause;
    }
    throw await retainInstalledHostInitializationFailure(cause,
      {sourceProfile, installedEffect});
  }
  let environment: ReturnType<typeof readInstalledHostEnvironment>['admitted'];
  let evidenceCid: string;
  let sourcePublication: ReturnType<typeof sourceAliasPublication> | undefined;
  let textTimeEnabled: boolean;
  try {
    if (environmentBody === undefined) {
      const {evidence_bundle_cid: selectedEvidenceCid, ...selectedBody} = JSON.parse(environmentWire);
      environmentEvidenceCid = selectedEvidenceCid;
      environmentBody = selectedBody;
    }
    evidenceCid = environmentEvidenceCid;
    const numericProfile = JSON.parse(preparation === undefined
      ? await readFile(join(packageRoot,
        'spec/contracts/actql-numeric-reduction.json'), 'utf8')
      : preparation.readAsset('spec/contracts/actql-numeric-reduction.json'));
    const numericProfileCid = `sha256:${createHash('sha256')
      .update(canonicalJson(numericProfile)).digest('hex')}`;
    const graphLaw = JSON.parse(preparation === undefined
      ? await readFile(join(packageRoot,
        'spec/dependencies/actql-graph-laws.json'), 'utf8')
      : preparation.readAsset('spec/dependencies/actql-graph-laws.json'));
    // These declarations admit checking for the installed family providers.
    // The exact task offer and execution obligations still select capability.
    textTimeEnabled = environmentBody.host_policy_profile?.text_time_evaluation !== undefined;
    environmentBody = undefined;
    if (projectTasks !== undefined && mockModels === undefined) {
      finalEnvironmentOriginal = readInstalledHostEnvironment(installationServices, moon, environmentWire,
        {textTime: textTimeEnabled, calendar: calendarArtifact !== undefined, calendarArtifact,
          numericProfileCid, graphLawCid: contentCid(graphLaw)});
      environment = finalEnvironmentOriginal.admitted;
    } else if (calendarArtifact === undefined && environmentWire === composedEnvironment.wire) {
      finalEnvironmentOriginal = admitInstalledSourceFinalEnvironment(installationServices, moon,
        composedEnvironment, {textTime:textTimeEnabled,numericProfileCid,graphLawCid:contentCid(graphLaw)});
      environment = finalEnvironmentOriginal.admitted;
    } else {
      // A changed final policy still belongs to this SAME Source parent. Keep
      // its measured, funded raw/checker original through completion instead
      // of admitting an unowned compatibility body and estimating it again.
      finalEnvironmentOriginal = readInstalledHostEnvironment(installationServices, moon, environmentWire,
        {textTime: textTimeEnabled, calendar: calendarArtifact !== undefined, calendarArtifact,
          numericProfileCid, graphLawCid: contentCid(graphLaw)});
      environment = finalEnvironmentOriginal.admitted;
    }
    if (environment !== undefined) {
      sourcePublication = sourceAliasPublication(moon, environment,
        sourceProfile?.queryAliases ?? [],
        (installedEffect?.queryTableBindings ?? effectInstallation?.queryTableBindings ?? []) as Parameters<typeof sourceAliasPublication>[3],
        {construct: captureSourceAliasConstruction(installedSourceConfigurationReader(installationServices), moon),
          readEnvironment: wire => readInstalledSourceEnvironment(installationServices, moon,
            wire as Parameters<typeof readInstalledSourceEnvironment>[2]),
          updateTargets: installedEffect === undefined ? [] :
          installedUpdateTargets(installedEffect as Parameters<typeof installedUpdateTargets>[0],
            installedEffect.queryUpdateTargets ?? [], environmentWire),
          storeTargets: (installedEffect?.queryStoreTargets ?? []) as NonNullable<Parameters<typeof sourceAliasPublication>[4]>['storeTargets'],
          namespace: sourceNamespace === undefined ? undefined : {
          name: sourceNamespace, profilePaths: selectedSourcePaths},
          selectorNamespace: sourceSelectorNamespace === undefined ? undefined : {
            name: sourceSelectorNamespace, profilePaths: selectedSourcePaths},
          installedSources: sourcePublicationSources ?? sourceProfile?.sources ??
            (sourceProfile === undefined ? [] : [sourceProfile])});
      const sourceEnvironmentOriginal = sourceAliasPublicationOriginal(moon, environment, sourcePublication);
      if (sourceEnvironmentOriginal !== undefined) {
        sourceCheckpointInventory = prepareInstalledSourceCheckpointInventory(sourceProfile,
          captureSourceAliasConstruction(installedSourceConfigurationReader(installationServices), moon));
        // Retain before completing or borrowing: a later constructor failure
        // still belongs to this same initial Host's cleanup continuation.
        if (preparation !== undefined) originalInstallation!.sourceCheckpointInventory = sourceCheckpointInventory;
        completeInstalledSourceInitialization(installationServices, originalInstallation,
          sourceEnvironmentOriginal.preparedEnvironment, environmentWire,
          finalEnvironmentOriginal ?? (environment === composedEnvironment.admitted ? composedEnvironment : undefined));
        if (sourceCheckpointInventory !== undefined) {
          sourceCheckpointInventory.custody.holder = borrowInstalledSourceInitialization(installationServices,
            originalInstallation, sourceEnvironmentOriginal.preparedEnvironment);
        }
        preparedSourceEnvironment = Object.freeze({host, moon, environment, publication:sourcePublication,
          preparedEnvironment:sourceEnvironmentOriginal.preparedEnvironment});
        if (preparation !== undefined) {
          originalInstallation!.closedValuesPreparationContext = Object.freeze({runtime: moon,
            control: originalInstallation!.initialControl, environment,
            preparedEnvironment: sourceEnvironmentOriginal.preparedEnvironment, retainedRelationOutput,
            valuesMaxRows: originalInstallation!.valuesMaxRows,
            sourceFreeMaxWork: originalInstallation!.sourceFreeMaxWork,
            requestMemory: originalInstallation!.requestMemory});
        }
      }
    }
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause,
      {sourceProfile, installedEffect});
  }
  if (environment === undefined) {
    throw await retainInstalledHostInitializationFailure(
      new Error('InvalidInstalledLocalEnvironment'),
      {sourceProfile, installedEffect});
  }
  const checkForConnection = (hostConnection: (request: HostConnectionInput) => boolean,
      checkingAuthorization: typeof authorization, checkObservation?: ReturnType<typeof installHostObservation>) => {
    const checkingPublicationOriginal = sourceAliasPublicationOriginal(moon, environment, sourcePublication!);
    const checkSource = installNodeClientCheck({moon, environment,
      publication: sourcePublication,
      updateTargetDisclosure: installedUpdateTargetDisclosure(
        installedEffect as Parameters<typeof installedUpdateTargetDisclosure>[0],
        sourcePublication?.updateTargets ?? [], principalId, () => {
          if (checkingPublicationOriginal === undefined ||
              sourceAliasPublicationOriginal(moon, environment, sourcePublication!) !== checkingPublicationOriginal) {
            throw clientOperationError('ForeignInstalledCheckPublication');
          }
        }),
      ...(sourceNamespace === undefined && sourceSelectorNamespace === undefined ? {} : {
        // Re-read current account configuration for every metadata inspection.
        // This gate cannot defer or persist diagnostic approval.
        namespaceAuthorizationFor: ({principalId: actual}) => createLocalAuthorizationGate({
          ...checkingAuthorization, principal: actual, deferral: undefined, accountConstruction,
        }),
      }),
      tableWriteAccesses: (installedEffect?.queryTableWriteAccesses ??
        effectInstallation?.queryTableWriteAccesses ?? []) as Parameters<typeof installNodeClientCheck>[0]['tableWriteAccesses'],
      sourceAccesses: (sourceCheckpointInventory?.accesses ?? (sourceProfile?.sources ??
        (sourceProfile === undefined ? [] : [sourceProfile]))
        .flatMap(installedSourceReadAccesses)) as Parameters<typeof installNodeClientCheck>[0]['sourceAccesses']});
    // Checking dispatches nothing and reads no source rows; the audience is
    // the authenticated caller this connection admits.
    const check = async ({principalId: actual, connection, ...request}:
        Parameters<typeof checkSource>[0] & HostConnectionInput) => {
      if (!hostConnection({principalId: actual, connection})) {
        throw clientOperationError('ClientConnectionDenied');
      }
      // Preserve the selected scope and the absence of template bindings across
      // this installed-Host authorization boundary.
      const result = await checkSource({principalId: actual, ...request});
      // The verdict belongs to the common checker. No diagnostic text, source
      // location, authored name, source bytes or hypothetical Run is projected.
      checkObservation?.emit('check', 'check_completed', {checkVerdict: (result as DiagnosticCheckOutcome).report?.verdict,
        outcome: (result as DiagnosticCheckOutcome).report?.verdict === 'invalid' || result.outcome === 'failed'
          ? 'failed' : (result as DiagnosticCheckOutcome).report?.verdict === 'verified' ? 'succeeded' : 'unknown'});
      return result;
    };
    Object.defineProperty(check, 'unavailable', {value: checkSource.unavailable});
    return Object.freeze({check: Object.freeze(check), checkSource});
  };
  function observeOriginalPreparationFailure(
      hostConnection: (request: HostConnectionInput) => boolean,
      checkSource: ReturnType<typeof checkForConnection>['checkSource'],
  ): NonNullable<SubmissionPort['observeOriginalPreparationFailure']> {
    return async (failure, value) => {
      if (!hostConnection(value)) throw clientOperationError('ClientConnectionDenied');
      const outcome = await preparation.observeOriginalCheckOutcome(value, failure, (project: Parameters<typeof checkSource.projectOriginal>[1]) =>
        checkSource.projectOriginal({principalId: value.principalId,
          connection: value.connection, kind: value.kind === 'program' ? 'program' : 'text',
          scope: 'bound_input', input: value.input, parameters: value.parameters,
          signal: (value as typeof value & Readonly<{signal?: AbortSignal}>).signal} as
          Parameters<typeof checkSource.projectOriginal>[0], project));
      if (!hostConnection(value)) throw clientOperationError('ClientConnectionDenied');
      return outcome;
    };
  }
  function installContentRunner(scope: Pick<ContentRunOptions, 'registry' | 'values' | 'fragment' | 'ordered' |
    'namespaceId' | 'authorityScopeCid' | 'storeAuthorityCid' | 'authorize' | 'assertRunCurrent'>) {
    return installNodeContentRun({...scope, moon, core: runtimeCore(moon),
      ownerPrincipal: principalId, now, preparedRunRequired: true,
      retainPreparation: (prepared, original) => preparation.retainManagedContentPreparation(moon, prepared, original),
      prepareModelManagedRun: (prepared, request, model) => preparation.prepareManagedModelRun(
        moon, prepared, request as object, model as LocalModelPlan) as ContentManagedRun,
      prepareSerializationOutputDemand: (prepared, compiled, selection, generation, reference, contract, output, identitySlots) =>
        preparation.prepareManagedSerializationOutputDemand(moon, prepared, compiled, selection,
          generation, reference, contract, output, identitySlots),
      prepareSerializationManagedRun: (prepared, request, plan, limits, workspace, original) => preparation.prepareManagedSerializationRun(
        moon, prepared, request as object, plan, limits, workspace, original as ContentPreparation) as ContentManagedRun,
      prepareKeyedManagedRun: (prepared, request, graph, recipe, original) => {
        if (typeof sourceProfile?.prepareManagedContentRun === 'function') {
          return sourceProfile.prepareManagedContentRun(prepared, request,
            recipe as Parameters<NonNullable<InstalledHostSourceProfile['prepareManagedContentRun']>>[2], graph,
            original as Parameters<NonNullable<InstalledHostSourceProfile['prepareManagedContentRun']>>[4]) as ContentManagedRun;
        }
        if (typeof preparation.prepareManagedKeyedContentRun !== 'function') {
          throw clientOperationError('InstalledContentRunPreparationUnavailable');
        }
        return preparation.prepareManagedKeyedContentRun(moon, prepared, request as object, graph, recipe,
          undefined, original as ContentPreparation) as ContentManagedRun;
      },
      borrowKeyedManagedLedger: (prepared, request, recipe, direct, keyed, capacity, managed) => {
        if (typeof sourceProfile?.managedContentLedger === 'function') {
          return sourceProfile.managedContentLedger(prepared, request,
            recipe as Parameters<NonNullable<InstalledHostSourceProfile['managedContentLedger']>>[2], direct, keyed, capacity) as
            ReturnType<NonNullable<ContentRunOptions['borrowKeyedManagedLedger']>>;
        }
        const borrow = moon.clientProgramInstalledManagedRunPrepareLedger;
        if (typeof borrow !== 'function') throw clientOperationError('InstalledContentRunPreparationUnavailable');
        return checked(Reflect.apply(borrow, moon, [managed.value, prepared, request, [direct.capacity],
          [direct.transferBytes], [direct.executionBytes], scope.registry, scope.values, scope.fragment, scope.ordered])) as
          ReturnType<NonNullable<ContentRunOptions['borrowKeyedManagedLedger']>>;
      },
      faultInjection: authorization?.faultInjection});
  }
  // Preadmission and submission revisit the same Prepared through different
  // packet wrappers. Retain its original Request identity, not an equivalent
  // reconstruction that the live Run's exact-original fence must refuse.
  // Weak ownership neither keeps the Prepared alive nor grants another Run.
  const sourceFreeRequestIdentities = new WeakMap<object, Readonly<{requestId: string; requested: object}>>();
  const retainRestoredSourceFreeRequest = (preparedProgram: object, requestId: string, requested: unknown) => {
    const original = sourceFreeRequestIdentities.get(preparedProgram);
    if (requested === undefined || !moon.clientProgramMatchesRequestIdentity(preparedProgram, requested) ||
        original !== undefined && (original.requestId !== requestId || original.requested !== requested)) {
      throw clientOperationError('ForeignInstalledComputeRun');
    }
    if (original === undefined) sourceFreeRequestIdentities.set(preparedProgram,
      Object.freeze({requestId, requested: requested as object}));
    return requested as object;
  };
  const restoreInstalledInferOriginal = (textTime: boolean): NonNullable<RestoreSubmitOriginals['restoreInferOriginal']> =>
    (original, definition, request, evidence, restorationRequest) =>
      preparation.restoreManagedModelOriginal(moon, restorationRequest as object, original as InstalledModelRestoreArgs[1],
        definition as InstalledModelRestoreArgs[2], request as InstalledModelRestoreArgs[3],
        (parent: unknown, input: object) => control.admitStoredClientInferRunOriginal(
          original as RestoreInferArguments[0], definition as RestoreInferArguments[1], request, evidence as RestoreInferArguments[3],
          [textTime, true, true, true, true, calendarArtifact !== undefined, false], localContractLimits,
          {parent, input}) as ReturnType<InstalledModelRestoreArgs[4]> & ReturnType<typeof control.admitStoredClientInferRunOriginal>);

  function installSubmissionPreparation(restore: RestoreSubmitOriginals, allowEffects: boolean,
      explanationJournal: OrdinaryFundedArgs[4]) {
    return installNodeClientProgramPreparation<object, OrdinaryFundedArgs[2]>({moon, environment, valuesMaxRows,
      allowEffects,
      getFundedPreparation: (request, selected, verifier, signal) =>
        preparation.fundedPreparation(request, selected, verifier, signal, explanationJournal) as ReturnType<FundedSubmitPreparation>,
      verifyRequestValuePolicy: verifyRequestValuePolicy as OrdinaryFundedArgs[2],
      ...restore});
  }
  function installStaticOperations(connection: (request: HostConnectionInput) => boolean,
      accountMetadata: (request: HostRequest<'plan' | 'static-explanation'>) => boolean | undefined,
      profile: Readonly<{kind: 'values'} | {kind: 'configured';
        authorizeDebugEntry?: (request: HostRequest<'plan' | 'static-explanation'>) => boolean}>) {
    const configured = profile.kind === 'configured';
    const authorizeDebugEntry = configured ? profile.authorizeDebugEntry : undefined;
    const plan = installClientStaticPlan<HostRequest<'plan'>>({
      read: moon.clientNodeReadStaticPlan as ReadStaticPlan,
      authorize: connection, authorizeDebugEntry,
      readOriginal: (request, retainEgress) => preparation.readStaticPlan({original: request, authorization: {
        connection: () => connection(request), accountMetadata: () => accountMetadata(request), retainEgress,
      }}, environment, verifyRequestValuePolicy as OrdinaryFundedArgs[2], request.signal, modelInstallation,
      authorizeDebugEntry?.(request) === true),
    });
    const canExplain = !configured ||
      ['clientProgramReadRequestCheckedStaticEffectExplanation',
        'clientProgramStaticEffectExplanationPlanWire', 'clientProgramStaticEffectExplanationFactsWire',
        'clientProgramStaticEffectExplanationContextWire'].every(name =>
        typeof Object.getOwnPropertyDescriptor(moon, name)?.value === 'function');
    const staticEffectExplanation = canExplain ? installClientStaticEffectExplanation<HostRequest<'static-explanation'>>({
      read: moon.clientNodeReadStaticExplanation as ReadStaticExplanation,
      authorize: connection, authorizeDebugEntry,
      authorizeEgress(request) {
        if (configured && !connection(request)) return false;
        preparation.assertStaticEffectExplanationOriginal(request);
        return accountMetadata(request);
      },
      withOriginal(request, visit) {
        return preparation.readStaticEffectExplanation(request, environment,
        verifyRequestValuePolicy as OrdinaryStaticEffectArgs[2], request.signal, visit, modelInstallation,
          authorizeDebugEntry?.(request) === true);
      },
    }) : undefined;
    return {plan, staticEffectExplanation};
  }
  function installPreparationOwner(prepare: InstalledSubmitPreparation, profile: 'values' | 'configured',
      select: (prepared: object) => boolean) {
    const configured = profile === 'configured';
    const canBorrow = !configured || typeof moon.clientProgramPreparationBorrowSibling === 'function';
    const retireAliases = configured ? releaseRequestDomainAliases : undefined;
    const owner = installLocalPreparationRegistry(prepared =>
      preparation.canRetireManagedPreparation() && prepare.kindOf(prepared) === 'effect_free' && select(prepared),
    prepared => {
      const finish = preparation.retireManagedComputeRun(prepared!);
      if (configured) releaseRequestModelAliases(prepared!);
      prepare.retireOriginal(prepared!);
      return finish;
    }, canBorrow ? {runtime: moon, borrow: (prepared, request) => preparation.borrowManagedPreparation(prepared, request!) as
      ReturnType<NonNullable<Parameters<typeof installLocalPreparationRegistry>[2]>['borrow']>} : undefined, retireAliases);
    preparation.retainUndispatchedRetirement(owner.retireQuiescentUndispatched,
      owner.retireRetiringOriginal, retireAliases ?? (() => {}));
    clientProgramPreparationReferences = {owner: prepare, retire: prepare.retireReferences};
    return owner;
  }
  function resultReadSettings() {
    const resultReadLimits = localResourceResultReadLimits(moon, requestMemory);
    // The installed read policy also bounds the serializer. Core reserves the
    // actual schema, row and output constructors on the original Read Request.
    const limits = Object.freeze({
      maxWireBytes: Math.min(2147483647, resultReadLimits.maxReadWireBytes),
      maxNodes: resultReadLimits.maxRowWireBytes,
      maxDepth: localContractLimits.maxDepth,
    });
    const frameLimits = {maxRowBytes: resultReadLimits.maxRowWireBytes, maxDepth: 64, maxFrameBytes: 1024 * 1024};
    return {resultReadLimits, limits, frameLimits};
  }
  function directSourceOccurrence(prepared: object, index: number): AcquisitionOccurrence {
    const value = installedDirectSourceCoordinates(moon, prepared)[index];
    if (value === undefined) throw clientOperationError('InstalledSourcePreparationMismatch');
    const [stage, input, task, computeTask] = value;
    return Object.freeze({stage, input, task, ...(computeTask === task ? {} : {computeTask})});
  }
  async function prepareInstalledAcquisition(input: Pick<DispatchInstallation, 'registry' | 'values' | 'fragment' | 'ordered'> &
      Readonly<{preparedProgram: unknown; requestIdentity: unknown; occurrence: AcquisitionOccurrence;
      sourceAccess?: SourceAccess; preparedSource?: Parameters<AcquireSource>[3]; requireImmediateReadAuthorization: boolean;
      decisionAccess?(access: SourceAccess, sourceRef: string): SourceAccess;
      requireSourceReadBeforeAdmission?: boolean}>,
      diagnostic: ReturnType<typeof createDiagnosticObserver>) {
    const {preparedProgram, requestIdentity, occurrence} = input;
    const selected = checked(moon.clientProgramSelectInstalledSourceInput(
      preparedProgram, requestIdentity, occurrence.stage, occurrence.input));
    const kind = moon.clientProgramSelectedSourceInputKind(selected);
    if (kind !== 'query' && kind !== 'whole-input') throw clientOperationError('InstalledSourcePreparationMismatch');
    const sourceRef = moon.clientProgramSelectedSourceInputRef(selected);
    const adapter = installedSourceFor(sourceProfile, sourceRef);
    return prepareConfiguredSourceMember(adapter, {...input,
      sourceAccess: input.decisionAccess?.(adapter.sourceAccess, sourceRef) ?? input.sourceAccess},
    diagnostic, clientOperationError);
  }
  const installedEffectFeatures = [textTimeEnabled, true, true, true, true, calendarArtifact !== undefined, false] as const;
  updateTargetOriginals = installUpdateTargetOriginals({moon, control, installedEffect,
    // Preserve the exact same feature selection used for this installed
    // Environment; a generic inverse default cannot replace its profiles.
    features: installedEffectFeatures,
    limits: localContractLimits,
    issueMaterials: facts => preparation.issueManagedEffectMaterials(moon, facts.prepared as object,
      facts.allowed, facts.definition, facts.identity, facts.compilation),
    admitMaterials: facts => preparation.admitManagedEffectMaterials(moon, facts.prepared as object,
      facts.wire, facts.runDefinitionCid, facts.compilation, facts.identity, facts.features)});
  function installedRunAdmissionOriginals(preparedProgram: object, requestIdentity?: unknown) {
    return {
      moon, control, preparedProgram, requestIdentity, authorityScopeCid, namespaceId, now,
      publicationOriginal: preparation?.managedComputePublicationOriginal?.(moon, preparedProgram),
      compilationOriginal: preparation?.managedComputeCompilationOriginal?.(moon, preparedProgram),
      publicationPreparation: preparation?.managedComputePublicationPreparation?.(moon, preparedProgram),
      invocationOriginal: preparation?.managedComputeInvocationOriginal?.(moon, preparedProgram),
      originalExplanationPreparation: preparation?.managedComputeExplanationPreparation?.(moon, preparedProgram),
    };
  }
  function compileSelectedInfer(
    common: Parameters<typeof inferTaskRunAdmission>[0] & Readonly<{preparedProgram: object}>,
    infer: EmbeddedInferSelection,
    retainInferMaterials: boolean,
  ) {
    const {preparedProgram, requestIdentity} = common;
    // The retained occurrence uses the composed compiler even for one Task.
    // Keep its same component as the Run/Scope original; the bounded array
    // selects the existing compiler, not a replacement graph or admission.
    const compilationGraphs = infer.occurrence === undefined || Array.isArray(infer.graph)
      ? infer.graph : [infer.graph];
    const compilationOriginal = preparation?.prepareManagedModelCompilation?.(
      moon, preparedProgram, infer.graph);
    try {
      const admitted = inferTaskRunAdmission({...common,
        compilationOriginal, inferGraph: compilationGraphs});
      // The SAME Request still owns its compiler and working capacity here.
      // Scope/Complete/Adopt below consumes those transient aliases. A later
      // journal callback may only borrow this pre-funded original ticket.
      const originalInferRun = retainInferMaterials
        ? preparation.captureManagedModelOriginal(moon, preparedProgram,
          (parent: unknown, input: object) => control.captureOriginalClientInferRun(admitted.compiled,
            preparedProgram, admitted.runDefinition, requestIdentity,
            undefined, undefined, {parent, input}))
        : undefined;
      return Object.freeze({...admitted, inferGraph: infer.graph,
        ...(originalInferRun === undefined ? {} : {originalInferRun}),
        ...(infer.serializationGraph === undefined ? {} : {serializationGraph: infer.serializationGraph})});
    }
    catch (cause) {
      diagnostic('infer_preparation_rejected', {boundary: 'task_compilation',
        code: (cause as SourceRefusal).code, cause: (cause as SourceRefusal).cause ?? cause});
      throw cause;
    }
  }
  function prepareInferSelection(preparedProgram: object, occurrence?: unknown, retain = true,
      sourceCoordinates?: ModelSourceCoordinates, restoredPolicies?: unknown): EmbeddedInferMember | undefined {
    // The Effect compiler retains this exact graph for the saved admission.
    // Current account/egress callbacks are checked again by physical dispatch.
    if (retain && occurrence !== undefined && inferSelections.has(preparedProgram)) {
      if (sourceCoordinates !== undefined && inferSelections.get(preparedProgram)!.sourceCoordinates !== sourceCoordinates) {
        throw clientOperationError('ForeignInstalledModelSourceCoordinates');
      }
      return;
    }
    const restoredRun = prepareSubmit.originalInferRun(preparedProgram) as RestoredInferOriginal | undefined;
    const restoredInfer = restoredRun === undefined ? undefined
      : selectRestoredInferOccurrence({moon, control, preparedProgram, restored: restoredRun, occurrence});
    const originalCompilation = updateTargetOriginals?.compilationFor(preparedProgram);
    let originalInfer: unknown;
    if (originalCompilation !== undefined) {
      try {
        if (typeof moon.clientProgramEffectCompilationInferOriginals === 'function') {
          const originals = moon.clientProgramEffectCompilationInferOriginals(originalCompilation);
          const coordinates = moon.clientProgramInferOccurrenceCoordinates(occurrence);
          originalInfer = Array.isArray(originals) ? originals.find(original => {
            const actual = moon.clientProgramInferOccurrenceCoordinates(runtimeField(original, 1));
            return [0, 1, 2].every(index => runtimeField(actual, index) === runtimeField(coordinates, index));
          }) : undefined;
        } else originalInfer = typeof moon.clientProgramEffectCompilationInferOriginal === 'function'
          ? moon.clientProgramEffectCompilationInferOriginal(originalCompilation) : undefined;
        if (typeof (originalInfer as {then?: unknown} | undefined)?.then === 'function') {
          void Promise.resolve(originalInfer).catch(() => {});
          throw new Error('InstalledInferOriginalCompilationUnavailable');
        }
        if (originalInfer === null || typeof originalInfer !== 'object' ||
            [runtimeField(originalInfer, 0), runtimeField(originalInfer, 1), runtimeField(originalInfer, 2)]
              .some(value => value === undefined || value === null)) {
          throw new Error('InstalledInferOriginalCompilationUnavailable');
        }
        // The reconstructed compilation owns this exact graph, occurrence and
        // execution. Current installation checks below cannot replace them.
        occurrence = runtimeField(originalInfer, 1);
      } catch (cause) {
        diagnostic('infer_preparation_rejected', {boundary: 'original_model_compilation',
          code: (cause as ModelFault).code, cause});
        throw clientOperationError('ClientProgramUnsupported', cause);
      }
    }
    const selectedStep = occurrence === undefined
      ? moon.clientProgramSelectedInferStep(preparedProgram)
      : runtimeField(moon.clientProgramInferOccurrenceCoordinates(occurrence), 2);
    if (selectedStep !== undefined) {
      if (preparation === undefined) throw clientOperationError('NodeManagedRunCompilationUnavailable');
      const requestModelMaterials: Parameters<typeof readInstalledModelExecution>[4] = (count, wireAt, containers) =>
        preparation.prepareManagedModelMaterials(moon, preparedProgram, count, wireAt, containers);
      let execution;
      try {
        if (restoredInfer !== undefined) execution = restoredInfer.execution;
        else if (originalInfer === undefined) {
          ({execution} = readInstalledModelExecution(moon, preparedProgram,
            modelInstallation!, occurrence, requestModelMaterials)!);
        } else execution = runtimeField(originalInfer, 2);
      } catch (cause) {
        const absent = consumeInstalledModelPreparationRefusal(cause,
          preparedProgram, modelInstallation, occurrence, requestModelMaterials);
        diagnostic('infer_preparation_rejected', {boundary: 'model_execution',
          code: (cause as ModelFault).code, cause: (cause as ModelFault).cause ?? cause,
          typedCause: (cause as ModelFault).code === 'MoonBitHostFailure' ?
            moon.clientProgramInferModelExecutionIssueKind((cause as ModelFault).cause) :
            undefined});
        const error = clientOperationError('ClientProgramUnsupported', cause);
        if (absent) missingModelExecutionRefusals.add(error);
        throw error;
      }
      let dependencies, originalMockInstallation;
      try {
        if (mockModels !== undefined) {
          const taskCid = occurrence === undefined
            ? moon.clientProgramInferModelTaskCid(preparedProgram, selectedStep)
            : moon.clientProgramInferOccurrenceModelTaskCid(occurrence);
          const original = mockModels.forTaskCid(moon, taskCid);
          if (original === undefined ||
              typeof moon.clientProgramReadOriginalMockModelDependencies !== 'function' ||
              typeof moon.clientProgramAdmitOriginalMockProvider !== 'function') {
            throw clientOperationError('InstalledMockModelOriginalUnavailable');
          }
          originalMockInstallation = original.installation;
        }
        dependencies = readInstalledModelDependencies(moon, execution,
          modelInstallation!, requestModelMaterials, preparedProgram, occurrence, originalMockInstallation);
      } catch (cause) {
        const original = consumeInstalledModelPreparationRefusal(cause,
          preparedProgram, modelInstallation, occurrence, requestModelMaterials, execution);
        diagnostic('infer_preparation_rejected', {boundary: 'model_dependencies',
          code: (cause as ModelFault).code, cause: (cause as ModelFault).cause ?? cause,
          typedCause: (cause as ModelFault).code === 'MoonBitHostFailure' ?
            moon.clientProgramInferModelDependencyIssueKind((cause as ModelFault).cause) :
            undefined});
        const error = clientOperationError('ClientProgramUnsupported', cause);
        if (original) missingModelExecutionRefusals.add(error);
        throw error;
      }
      let admittedProvider, physicalBase: ReturnType<typeof modelProviders.get>;
      try {
        if (mockModels === undefined) {
          physicalBase = modelProviders.get(moon.clientProgramInferProviderId(execution));
          if (physicalBase === undefined) throw clientOperationError('InstalledInferModelProviderUnavailable');
          admittedProvider = checked(moon.clientProgramAdmitModelProvider(physicalBase.provider,
            execution, dependencies, physicalBase.validatePrompt));
        } else {
          // The existing Model owner validates its own original Task, prompt,
          // execution and dependencies. No JS validator, always-true callback
          // or configured physical Provider can stand in for that admission.
          admittedProvider = checked(moon.clientProgramAdmitOriginalMockProvider(
            originalMockInstallation, execution, dependencies));
          mockModels.originalsForRuntime(moon);
        }
      } catch (cause) {
        const code = (cause as ModelFault).code;
        const typedCause = code === 'MoonBitHostFailure' ?
          moon.clientProgramModelProviderAdmissionIssueKind((cause as ModelFault).cause) : undefined;
        diagnostic('infer_preparation_rejected', {boundary: 'model_provider', code,
          cause: (cause as ModelFault).cause ?? cause, typedCause});
        const error = clientOperationError('ClientProgramUnsupported', cause);
        // On resume the Prompt is the immutable admitted original. A missing
        // Provider or removal of its Prompt route leaves no current selection.
        if (restoredInfer !== undefined &&
            (code === 'InstalledInferModelProviderUnavailable' || typedCause === 'unsupported_prompt')) {
          unavailableRestoredModelProviders.add(error);
        }
        throw error;
      }
      if (mockModels !== undefined) {
        // Original Mock is a separate no-I/O purpose. Select only its checked
        // component here; the same Host admits the early Run/Scope below,
        // before preparing either Source. There is no fake SDK preflight,
        // egress observation, quantity grant or replacement Model Ledger.
        const effectful = prepareSubmit.kindOf(preparedProgram) === 'effectful';
        if (occurrence === undefined || restoredInfer !== undefined || originalInfer !== undefined) {
          throw clientOperationError('InstalledMockModelOriginalCompositionUnavailable');
        }
        const hasSerialization = (effectful ? moon.clientProgramEffectSerializationOccurrences
          : moon.clientProgramSerializationOccurrences)(preparedProgram).length !== 0;
        if (hasSerialization && preparation === undefined) {
          throw clientOperationError('InstalledMockModelOriginalCompositionUnavailable');
        }
        const serializationGraph = !hasSerialization ? undefined
          : selectInstalledSerializationGraph({moon, control, preparedProgram, effectful,
            resultDataPolicy: installedResultDataPolicy,
            prepareSerializationGraph: preparation === undefined ? undefined :
              (options, intermediate) => preparation.prepareManagedContentGraph(
                moon, preparedProgram, options, intermediate, effectful ? occurrence : undefined)}, true);
        const deferredGroup = !effectful && preparation !== undefined && !retain;
        const segments = serializationGraph !== undefined || deferredGroup ? undefined : checked(
          (effectful ? moon.clientProgramPrepareEffectInferSegments
            : moon.clientProgramPrepareComposedInferSegments)(preparedProgram,
          occurrence, registry, values, fragment, ordered));
        const graph = preparation !== undefined
          ? preparation.prepareManagedModelGraph(moon, preparedProgram, occurrence, execution, serializationGraph)
          : checked(moon.clientProgramInstalledComposedInferPlanGraph(occurrence, execution));
        const observeAccount = () => observeInstalledAccount(moon, authorization, accountConstruction);
        const account = observeAccount();
        const providerBinding = admitInstalledModelProviderBinding(moon, 'mock', {
          bindingOriginals: mockModels.providerBindingOriginalsForRuntime(moon)},
        preparation !== undefined
          ? (providerId, installation, contract, configuration) => preparation.prepareManagedModelBinding(
            moon, preparedProgram, providerId, installation, contract, configuration) : undefined);
        const selection: EmbeddedInferMember = Object.freeze({localMock: true, originalMockInstallation, step: selectedStep as number, sourceCoordinates,
          occurrence, graph, computePrefix: segments === undefined ? undefined
            : effectful ? runtimeField(segments, 0) : runtimeOptionalField(segments, 0),
          computeSuffix: segments === undefined ? undefined
            : effectful ? runtimeOptionalField(segments, 1) : runtimeField(segments, 1),
          provider: moon.clientProgramAdmittedModelProvider(admittedProvider, execution),
          account, observeAccount, providerBinding,
          currentProvider() {mockModels!.originalsForRuntime(moon); return true;}});
        if (retain) inferSelections.set(preparedProgram, selection);
        return selection;
      }
      const physicalTaskCid = occurrence === undefined
        ? moon.clientProgramInferModelTaskCid(preparedProgram, selectedStep)
        : moon.clientProgramInferOccurrenceModelTaskCid(occurrence);
      const physical = physicalBase?.selectTaskOriginals === undefined ? physicalBase
        : physicalBase.selectTaskOriginals(physicalTaskCid);
      // Legacy registrations only validate payloads. They cannot implicitly
      // opt into physical preparation or invent an egress observation.
      if (!installedModelDispatchReady(physical)) {
        diagnostic('infer_preparation_rejected', {boundary: 'model_dispatch',
          code: 'InstalledInferDispatchNotConnected'});
        throw clientOperationError('ClientProgramUnsupported',
          new Error('InstalledInferDispatchNotConnected'));
      }
      let admissionBoundary = 'compute_suffix';
      try {
        // Actual Host/Provider currentness precedes new preparation. The
        // optional explicit startup recipe keeps its own history check; the
        // ordinary trusted Host is not required to supply that recipe.
        if (physical.originalReadInstallation !== undefined || physical.originalReadRecipe !== undefined) {
          admissionBoundary = 'original_startup';
          if (typeof physical.assertNewTrustedRuntime !== 'function') {
            throw clientOperationError('InferTrustedRuntimeViewUnavailable');
          }
          physical.assertNewTrustedRuntime();
          if (modelRuntimeStartupView !== undefined) {
            requireInferTrustedStartupView(modelRuntimeStartupView, runtimeOriginals());
          }
        }
        admissionBoundary = 'structured_capability';
        const structuredPreflight = physical.selectStructuredPreflight?.(admittedProvider);
        const physicalPreflight = structuredPreflight === undefined ? physical.physicalPreflight
          : structuredPreflight.kind === 'ready' ? structuredPreflight.prepare : undefined;
        admissionBoundary = 'compute_suffix';
        const durableModel = modelController !== undefined && projectCanonicalHost !== undefined;
        const step = selectedStep as number;
        // Intermediate Content owns its physical prefix separately from the
        // ordinary pure-Compute prefix. Select the common checked component
        // before admission, without inventing public Result roots.
        const effectful = prepareSubmit.kindOf(preparedProgram) === 'effectful';
        const effectGraph = preparation === undefined && effectful &&
          moon.clientProgramEffectSerializationOccurrences(preparedProgram).length !== 0
          ? runtimeOptionalField(originalInfer, 0) ?? checked(
            moon.clientProgramInstalledComposedInferPlanGraph(occurrence, execution))
          : undefined;
        const serializationGraph = restoredInfer !== undefined
          ? control.inferSerializationGraph(restoredInfer.graph) : originalInfer !== undefined
          ? control.inferSerializationGraph(runtimeField(originalInfer, 0)) : effectGraph !== undefined
          ? control.inferSerializationGraph(effectGraph)
          : (effectful ? moon.clientProgramEffectSerializationOccurrences
            : moon.clientProgramSerializationOccurrences)(preparedProgram).length !== 0
          ? selectInstalledSerializationGraph({moon, control, preparedProgram, effectful,
            resultDataPolicy: installedResultDataPolicy,
            prepareSerializationGraph: preparation === undefined ? undefined :
              (options, intermediate) => preparation.prepareManagedContentGraph(
                moon, preparedProgram, options, intermediate, effectful ? occurrence : undefined)}, true) : undefined;
        // This original installed Model's module now owns its actual input
        // lowering after the same Request debit. Do not allocate an early
        // standalone prefix/suffix before that backed constructor.
        const acquisitionCount = (effectful ? moon.clientProgramEffectAcquisitionCount
          : moon.clientProgramAcquisitionCount)(preparedProgram);
        const deferredModelInput = restoredInfer === undefined && preparation !== undefined &&
          occurrence !== undefined && serializationGraph === undefined &&
          prepareSubmit.kindOf(preparedProgram) === 'effect_free' &&
          (!retain || acquisitionCount === 1 ||
            acquisitionCount === 0 && physical.originalReadInstallation === undefined &&
              physical.originalReadRecipe === undefined);
        // The one-Unit recovery consumer lowers its checked segments only
        // after retaining its same funded Read. Saved rows do not contain a
        // GeneratedSequence, so they cannot substitute for that prefix.
        const deferredRestoredSegments = restoredInfer !== undefined && !effectful &&
          serializationGraph === undefined && moon.clientProgramTaskCount(preparedProgram) === 1;
        const segments = deferredModelInput || restoredInfer !== undefined ||
          occurrence === undefined || serializationGraph !== undefined ? undefined : checked(
          (prepareSubmit.kindOf(preparedProgram) === 'effectful'
            ? moon.clientProgramPrepareEffectInferSegments : moon.clientProgramPrepareComposedInferSegments)(preparedProgram, occurrence,
            registry, values, fragment, ordered));
        const computeSuffix = deferredModelInput || deferredRestoredSegments || effectGraph !== undefined ||
          effectful && serializationGraph !== undefined ? undefined : serializationGraph !== undefined
          ? checked(moon.clientProgramPrepareComposedInferComputeSuffix(preparedProgram,
            occurrence, registry, values, fragment, ordered))
          : occurrence === undefined
          ? checked(moon.clientProgramPrepareInferComputeSuffix(preparedProgram,
            step, registry, values, fragment, ordered))
          : restoredInfer !== undefined
          ? checked(moon.clientProgramPrepareComposedInferComputeSuffix(preparedProgram,
            occurrence, registry, values, fragment, ordered)) : runtimeField(segments, 1);
        admissionBoundary = 'egress';
        let egressAdmission;
        let egressFailure;
        try {
          const recoveryRuntime = moon as typeof moon & Readonly<{
            clientProgramAdmitRestoredComposedInferEgress(occurrence: unknown, execution: unknown,
              observe: InstalledModelProvider['observeEgress'], policies: unknown): unknown;
          }>;
          egressAdmission = checked(restoredPolicies !== undefined
            ? recoveryRuntime.clientProgramAdmitRestoredComposedInferEgress(occurrence, execution,
              physical.observeEgress, restoredPolicies)
            : occurrence === undefined
            ? moon.clientProgramAdmitInferEgress(preparedProgram, step, execution,
              physical.observeEgress)
            : moon.clientProgramAdmitComposedInferEgress(occurrence, execution,
              physical.observeEgress));
        } catch (error) {
          if (!durableModel) throw error;
          // Historical fixed inputs and saved responses remain readable.
          // Every fresh send must separately require a current egress owner.
          egressFailure = error;
        }
        admissionBoundary = 'account';
        const observeAccount = () => observeInstalledAccount(moon,
          projectCanonicalHost?.currentAuthorization ?? authorization, accountConstruction);
        const account = observeAccount();
        if (!durableModel) {
          const decision = moon.executionAuthorizationEvaluate(account, principalId,
            moon.clientProgramInferProviderId(execution),
            occurrence === undefined
              ? moon.clientProgramInferModelTaskCid(preparedProgram, step)
              : moon.clientProgramInferOccurrenceModelTaskCid(occurrence), 'infer');
          const outcome = JSON.parse(moon.executionAuthorizationEvaluationJson(decision));
          if (outcome.outcome !== 'allow') {
            throw Object.assign(new Error('InstalledInferAuthorityUnavailable'),
              {code: 'InstalledInferAuthorityUnavailable', cause: outcome});
          }
        }
        admissionBoundary = 'plan_graph';
        const graph = restoredInfer !== undefined ? restoredInfer.graph
          : originalInfer !== undefined ? runtimeField(originalInfer, 0)
          : effectGraph !== undefined ? effectGraph : preparation !== undefined && occurrence !== undefined
          ? preparation.prepareManagedModelGraph(moon, preparedProgram, occurrence, execution, serializationGraph,
            admittedProvider)
          : serializationGraph !== undefined
          ? control.prepareCheckedClientSerializedInferGraph(occurrence, serializationGraph, execution)
          : checked(occurrence === undefined
          ? moon.clientProgramInstalledInferPlanGraph(preparedProgram, step, execution)
          : moon.clientProgramInstalledComposedInferPlanGraph(occurrence, execution));
        // This installed immutable recipe binds only DATA from the actual
        // already-backed Graph. It cannot prepare another Program/Request or
        // replace the native Plan's original/profile/whole-read checks.
        const selectedBounds = physical.originalReadRecipe === undefined ? undefined
          : checked(moon.clientProgramPreparedComposedInferBounds(occurrence, graph));
        let originalReadInstallation = physical.originalReadInstallation;
        if (physical.originalReadRecipe !== undefined) {
          const projectModelLedger = moon.clientProgramComposedInferModelLedgerBytes;
          if (typeof projectModelLedger !== 'function') {
            throw clientOperationError('NodeManagedRunRuntimeUnavailable');
          }
          const modelLedgerBytes = Reflect.apply(projectModelLedger, moon, [selectedBounds]);
          originalReadInstallation = bindInferOriginalReadRecipe(moon, physical.originalReadRecipe, graph,
            moon.clientProgramComposedInferRetainedLimits(selectedBounds) as readonly bigint[], modelLedgerBytes as readonly bigint[]);
        }
        admissionBoundary = 'provider_binding';
        const providerId = moon.clientProgramInferProviderId(execution);
        const providerBinding = durableModel
          ? admitInstalledModelProviderBinding(moon, providerId, physical,
            preparation !== undefined
              ? (id, installation, contract, configuration) => preparation.prepareManagedModelBinding(
                moon, preparedProgram, id, installation, contract, configuration) : undefined) : undefined;
        const selection: EmbeddedInferMember = Object.freeze({step, graph, computeSuffix, serializationGraph, selectedBounds, sourceCoordinates,
          physicalOriginal: physical,
          deferredRestoredSegments,
          ...(restoredRun === undefined ? {} : {restoredRun}),
          occurrence, computePrefix: runtimeOptionalField(segments, 0),
          ...(structuredPreflight?.kind === 'refused' ? {structuredPreflightRefusal: structuredPreflight.cause} : {}),
          provider: moon.clientProgramAdmittedModelProvider(admittedProvider, execution),
          egressAdmission, egressFailure, account, observeAccount, providerBinding,
          currentProvider: () => modelProviders.get(providerId) === physicalBase &&
            (physicalBase!.selectTaskOriginals === undefined ? physicalBase === physical
              : physicalBase!.selectTaskOriginals(physicalTaskCid) === physical),
          assertTrustedRuntime: physical.assertTrustedRuntime,
          assertNewTrustedRuntime() {
            physical.assertNewTrustedRuntime?.();
            if (modelRuntimeStartupView !== undefined) {
              requireInferTrustedStartupView(modelRuntimeView, runtimeOriginals());
            }
          },
          bindTrustedRuntimeScope(scope: unknown, compiled: unknown, definition: unknown, graph: unknown) {
            physical.assertTrustedRuntime?.();
            if (modelRuntimeView === undefined || modelRuntimeScopes.has(scope as object) ||
                typeof control.checkedClientInferOriginalReadScopeLive !== 'function' ||
                !control.checkedClientInferOriginalReadScopeLive(compiled, definition, graph, scope)) {
              throw clientOperationError('InferTrustedRuntimeScopeUnavailable');
            }
            // The caller records the actual issuer's Scope in its existing
            // cleanup custody BEFORE this fallible private association.
            const originals = {...runtimeOriginals(), installation: scope as object,
              transport: physical.provider};
            const view = issueInferTrustedRuntimeView(originals);
            if (modelRuntimeStartupView !== undefined) {
              borrowInferTrustedStartupView(modelRuntimeView, view, runtimeOriginals() as Parameters<typeof borrowInferTrustedStartupView>[2], originals as Parameters<typeof borrowInferTrustedStartupView>[3]);
            }
            modelRuntimeScopes.set(scope as object, {view, compiled, definition, graph, physical});
            return view;
          },
          assertTrustedRuntimeScope(scope: unknown, view: unknown, compiled: unknown, definition: unknown, graph: unknown) {
            const borrowed = modelRuntimeScopes.get(scope as object);
            if (borrowed === undefined || borrowed.view !== view || borrowed.compiled !== compiled ||
                borrowed.definition !== definition || borrowed.graph !== graph ||
                borrowed.physical !== physical) {
              throw clientOperationError('InferTrustedRuntimeScopeUnavailable');
            }
            // Graceful Host closing forbids NEW Scopes, not this original
            // live/parked Run's existing borrow. Authority stays in Core.
            physical.assertTrustedRuntime!();
            checkInferTrustedRuntimeView(view, {...runtimeOriginals(),
              installation: scope, transport: physical.provider});
            if (modelRuntimeStartupView !== undefined) {
              requireInferTrustedStartupView(view, {...runtimeOriginals(),
                installation: scope, transport: physical.provider});
            }
            if (!control.checkedClientInferOriginalReadScopeLive(compiled, definition, graph, scope)) {
              throw clientOperationError('InferTrustedRuntimeScopeUnavailable');
            }
          },
          finishTrustedRuntimeScope(scope: unknown, view: unknown, compiled: unknown, definition: unknown, graph: unknown) {
            const borrowed = modelRuntimeScopes.get(scope as object);
            if (borrowed === undefined || borrowed.view !== view || borrowed.compiled !== compiled ||
                borrowed.definition !== definition || borrowed.graph !== graph ||
                borrowed.physical !== physical) {
              throw clientOperationError('InferTrustedRuntimeScopeUnavailable');
            }
            // Ask the SAME Common cleanup Owner directly. Non-live/current
            // refusal is not final cleanup, and a caller Bool supplies no fact.
            // This installed caller reaches here only after its actual children
            // retire; Common's live-child census also prevents early release.
            const finished = control.finishCheckedClientInferOriginalReadScope(
              compiled, definition, graph, scope, true);
            if (finished !== true) return false;
            if (modelRuntimeStartupView !== undefined) forgetInferTrustedStartupView(view, host, host);
            forgetInferTrustedRuntimeView(view as ModelRuntimeBorrow, host, host);
            modelRuntimeScopes.delete(scope as object);
            return true;
          },
          physicalPreflight: physicalPreflight === undefined ? undefined
            : (request: unknown, ioNotification?: unknown, rawCaptureBinder?: Parameters<ModelPreflight>[2]) => {
              physical.assertTrustedRuntime?.();
              // Never throw a post-factory current refusal before Common has
              // registered this returned cursor's cleanup responsibility.
              return physicalPreflight(request, ioNotification, rawCaptureBinder, admittedProvider);
            },
          originalReadInstallation,
          // Private actual installation predicate for the closed role supplier.
          // Neither registration DATA nor an eager flag can provide it.
          requireEagerSdkStartup: physical.requireEagerSdkStartup,
          rawCaptureSelection: physical.rawCaptureSelection,
          entryPersistence: physical.entryPersistence,
          reconcileResponse: physical.reconcileResponse,
          quantityCapacity: physical.quantityCapacity});
        if (retain) inferSelections.set(preparedProgram, selection);
        return selection;
      } catch (cause) {
        diagnostic('infer_preparation_rejected', {boundary: `model_admission.${admissionBoundary}`,
          code: (cause as ModelFault).code, cause: (cause as ModelFault).cause ?? cause});
        throw clientOperationError('ClientProgramUnsupported', cause);
      }
    }
  }
  // LIVE Model preparation only, after its original managed Run is retained.
  // Stored outcome/review/approval paths never call this physical input hook.
  async function prepareMockModelInputs(selection: EmbeddedInferSelection | undefined) {
    for(const member of selection?.components??(selection===undefined?[]:[selection])){
      if(member.localMock!==true)continue;
      await mockModels!.prepareAnswersForRuntime(moon,member.originalMockInstallation);
      member.currentProvider!();
    }
  }
  // Both entry families retain the same complete ordered Model inventory.
  // The existing selection map owns it; quantities alone grant no execution.
  function prepareComposedInferSelection(preparedProgram: object, occurrences: readonly unknown[],
      modelCoordinates?: ModelSourceCoordinates, restoredPolicies?: unknown) {
    if (inferSelections.has(preparedProgram)) return;
    const components = Object.freeze(occurrences.map(occurrence =>
      prepareInferSelection(preparedProgram, occurrence, false, undefined, restoredPolicies)!)) as readonly EmbeddedInferGroupMember[];
    // Retain only one SAME installed declaration. Equal amounts from
    // different registrations do not establish one original quantity scope.
    let quantityCapacity = components[0].quantityCapacity;
    for (const component of components) {
      if (component.quantityCapacity !== quantityCapacity) {
        quantityCapacity = undefined;
        break;
      }
    }
    const restoredRun = prepareSubmit.originalInferRun(preparedProgram) as RestoredInferOriginal | undefined;
    const graph = restoredRun?.graph ?? Object.freeze(components.map(component => component.graph));
    if (!Array.isArray(graph) || graph.length !== components.length ||
        components.some((component, index) => component.graph !== graph[index] ||
          component.restoredRun !== restoredRun)) {
      throw new TypeError('ForeignInstalledInferOriginalGraph');
    }
    inferSelections.set(preparedProgram, Object.freeze({components, quantityCapacity, sourceCoordinates: modelCoordinates,
      ...(restoredRun === undefined ? {} : {restoredRun}), graph,
      egressFailure: components.find(component => component.egressFailure !== undefined)?.egressFailure}));
  }
  function prepareInstalledMockInferRun(submission: Readonly<{preparedProgram: object; requestId: string}>,
      requested: unknown, selection: EmbeddedInferMember,
      publicationCapacity = () => preparation.modelPublicationCapacity(submission.preparedProgram)) {
    const prepared = submission.preparedProgram;
    const acquisitions = moon.clientProgramAcquisitionCount(prepared);
    if ((acquisitions !== 0 && acquisitions !== 2) || typeof sourceProfile?.prepareManagedMockModelRun !== 'function') {
      throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
    }
    let early = earlyMockInferPlans.get(prepared);
    if (early === undefined) {
      const plan = compileSelectedInfer(installedRunAdmissionOriginals(prepared, requested), selection, true) as InstalledInferPlan;
      early = {requestId: submission.requestId, requested, plan};
      earlyMockInferPlans.set(prepared, early);
    }
    if (early.requestId !== submission.requestId || early.requested !== requested || early.plan === undefined) {
      throw clientOperationError('ForeignInstalledModelPreparation');
    }
    return sourceProfile.prepareManagedMockModelRun(prepared, requested, control, early.plan,
      selection as Parameters<NonNullable<InstalledHostSourceProfile['prepareManagedMockModelRun']>>[4],
      publicationCapacity);
  }
  type ModelRunSubmission = Readonly<{preparedProgram: object; requestId: string}>;
  type PrepareModelContent = ReturnType<typeof installContentRunner>['prepareModelRun'];
  function prepareInstalledModelRun(submission: ModelRunSubmission, requested: unknown,
      selection: EmbeddedInferSelection, compile: (original: EarlyModelOriginal) => InstalledInferPlan,
      prepareContent: PrepareModelContent, publicationCapacity?: LocalModelPlan['publicationCapacity']) {
    const prepared = submission.preparedProgram;
    const acquisitionCount = moon.clientProgramAcquisitionCount(prepared);
    const group = selection.components !== undefined;
    if (preparation === undefined || typeof preparation.prepareManagedModelRun !== 'function' ||
        inferSelections.get(prepared) !== selection || selection.localMock ||
        !group && selection.originalReadInstallation === undefined &&
          (acquisitionCount > 1 || selection.serializationGraph !== undefined) ||
        (!group && selection.occurrence === undefined) ||
        (group && (!Array.isArray(selection.components) || !Object.isFrozen(selection.components) ||
          selection.components.length < 2 || !Array.isArray(selection.graph) ||
          selection.graph.length !== selection.components.length ||
          selection.components!.some((member, index) => member.occurrence === undefined || member.graph !== (selection.graph as readonly unknown[])[index]))) ||
        acquisitionCount > (group ? 2 : 1)) {
      throw clientOperationError('HostResultPublicationPurposeUnavailable');
    }
    let early = earlyMockInferPlans.get(prepared);
    if (early !== undefined) {
      if (Object.hasOwn(early, 'failure')) throw early.failure;
      if (early.selecting) throw clientOperationError('InstalledModelPlanSelectionPending');
      if (early.requestId !== submission.requestId || early.requested !== requested ||
          early.model?.graph !== selection.graph || early.model?.originalReadInstallation !== selection.originalReadInstallation ||
          early.model?.closed || early.managed === undefined) throw clientOperationError('ForeignInstalledModelPreparation');
      if (preparation.prepareManagedModelRun(moon, prepared, requested as object, early.model!) !== early.managed) {
        throw clientOperationError('ForeignInstalledModelPreparation');
      }
      return early.model!;
    }
    early = {prepared, requestId: submission.requestId, requested, plan: undefined, model: undefined,
      managed: undefined, selecting: true, aliasesReleased: false};
    const model: LocalModelPlan = {prepared, control, compiled: undefined, runDefinition: undefined,
      graph: selection.graph, occurrence: selection.occurrence, serializationGraph: selection.serializationGraph,
      originalReadInstallation: selection.originalReadInstallation, selection, component: undefined,
      scope: undefined, read: undefined,
      publicationCapacity: publicationCapacity ?? (() => preparation.modelPublicationCapacity(prepared)),
      releaseAliases() {
        if (this !== model) throw clientOperationError('ForeignInstalledModelPreparation');
        if (early.aliasesReleased) return;
        if (earlyMockInferPlans.get(early.prepared!) !== early || early.model !== model ||
            model.scope !== undefined && model.scopeFinished !== true || model.read !== undefined) {
          throw clientOperationError('InstalledModelCleanupPending');
        }
        if (group && (model.components!.some(member => member.read !== undefined ||
            member.scope !== undefined && member.scopeFinished !== true) ||
            model.scopes !== undefined && model.scopeFinished !== true)) {
          throw clientOperationError('InstalledModelCleanupPending');
        }
        if (group) for (const member of model.components!) {
          for (const key of Object.keys(member)) (member as Record<string, unknown>)[key] = undefined;
          member.closed = true;
        }
        // Called only after checked same-Run retirement, or original failed
        // Request cleanup. No physical child or Scope is released by this cut.
        for (const key of Object.keys(model)) (model as Record<string, unknown>)[key] = undefined;
        model.closed = true;
        early.prepared = early.requestId = early.requested = early.plan = early.managed = early.failure = undefined;
        early.aliasesReleased = true;
      }};
    if (group) {
      model.scopes = undefined;
      model.components = Object.freeze(selection.components!.map(member => ({prepared, control,
        compiled: undefined, runDefinition: undefined, graph: member.graph, occurrence: member.occurrence,
        serializationGraph: member.serializationGraph, originalReadInstallation: member.originalReadInstallation,
        selection: member, group: model, scope: undefined, read: undefined, component: undefined,
        runtimeBorrow: undefined,
        publicationCapacity: model.publicationCapacity})));
    }
    early.model = model;
    earlyMockInferPlans.set(prepared, early); // Retain before compiler/Definition/Plan can fail.
    try {
      early.plan = compile(early);
      model.compiled = early.plan.compiled; model.runDefinition = early.plan.runDefinition;
      model.queryTimePreparation = early.plan.queryTimePreparation;
      if (group) for (const member of model.components!) {
        member.compiled = model.compiled; member.runDefinition = model.runDefinition;
      }
      if (model.serializationGraph !== undefined) {
        prepareContent({preparedProgram: prepared, plan: early.plan, request: requested,
          model: model as Parameters<PrepareModelContent>[0]['model']});
        early.managed = model.contentPreparation?.managed;
      } else early.managed = preparation.prepareManagedModelRun(moon, prepared, requested as object, model);
      if (early.managed === undefined) throw clientOperationError('NodeManagedRunAdmissionUnavailable');
      model.managed = early.managed;
      if (group) for (const member of model.components!) member.managed = early.managed;
      return model;
    } catch (cause) {early.failure = cause; throw cause;}
    finally {early.selecting = false;}
  }
  function prepareInstalledModelRecovery(prepared: object, plan: InstalledInferPlan, selection: EmbeddedInferSelection) {
    const restored = prepareSubmit.originalInferRun(prepared) as RestoredInferOriginal | undefined;
    const requested = sourceFreeRequestIdentities.get(prepared)?.requested;
    if (restored === undefined || selection.restoredRun !== restored ||
        selection.graph !== restored.graph || plan.inferGraph !== restored.graph ||
        plan.compiled !== restored.compiled || plan.runDefinition !== restored.runDefinition ||
        inferSelections.get(prepared) !== selection || requested === undefined ||
        typeof preparation.prepareManagedModelRecoveryPlan !== 'function') {
      throw clientOperationError('ForeignInstalledModelRecovery');
    }
    control.checkRestoredClientInferRunOwner(restored, prepared);
    let early = earlyMockInferPlans.get(prepared);
    if (early !== undefined) {
      if (Object.hasOwn(early, 'failure')) throw early.failure;
      if (!early.recovery || early.selecting || early.plan !== plan || early.restored !== restored ||
          early.requested !== requested || early.model?.selection !== selection || early.model!.closed ||
          early.view === undefined) throw clientOperationError('ForeignInstalledModelRecovery');
      early.view.assertRuntimeCurrent();
      return early.view as InstalledModelRecoveryView & InstalledInferRecovery;
    }
    early = {recovery: true, prepared, requested, restored, plan,
      model: undefined, view: undefined, selecting: true, aliasesReleased: false};
    const model: LocalModelPlan & Pick<InstalledModelRecoveryArgs[4], 'prepared'> = {prepared, control, compiled: plan.compiled, runDefinition: plan.runDefinition,
      graph: selection.graph, occurrence: selection.occurrence, selection,
      scope: undefined, read: undefined,
      publicationCapacity: () => preparation.modelPublicationCapacity(prepared),
      releaseAliases() {
        if (this !== model) throw clientOperationError('ForeignInstalledModelRecovery');
        if (early.aliasesReleased) return;
        if (earlyMockInferPlans.get(prepared) !== early || early.model !== model ||
            model.read !== undefined || model.scope !== undefined && model.scopeFinished !== true ||
            model.components?.some(member => member.read !== undefined ||
              member.scope !== undefined && member.scopeFinished !== true)) {
          throw clientOperationError('InstalledModelCleanupPending');
        }
        if (model.components !== undefined) for (const member of model.components!) {
          for (const key of Object.keys(member)) (member as Record<string, unknown>)[key] = undefined;
          member.closed = true;
        }
        for (const key of Object.keys(model)) (model as Record<string, unknown>)[key] = undefined;
        model.closed = true;
        early.prepared = early.requested = early.restored = early.plan = early.view = undefined;
        early.aliasesReleased = true;
      }};
    if (selection.components !== undefined) {
      model.scopes = undefined;
      model.components = Object.freeze(selection.components!.map(member => ({prepared, control,
        compiled: plan.compiled, runDefinition: plan.runDefinition, graph: member.graph,
        occurrence: member.occurrence, selection: member, group: model, scope: undefined, read: undefined,
        originalReadInstallation: member.originalReadInstallation,
        publicationCapacity: model.publicationCapacity})));
    } else model.originalReadInstallation = selection.originalReadInstallation;
    early.model = model;
    earlyMockInferPlans.set(prepared, early); // Retain partial inputs before a projection or Scope can fail.
    try {
      const count = moon.clientProgramAcquisitionCount(prepared);
      if (model.components === undefined) retainRequestModelBoundsAndBudget(moon, count, model);
      else {
        const census = {maxReservations: 0, maxHoldings: 0, maxDelegations: 0};
        for (const member of model.components!) {
          retainRequestModelBoundsAndBudget(moon, count, member);
          // Same whole-group census fold as the existing native Model Plan.
          // These are coexisting original members, not future row estimates.
          for (const name of Object.keys(census) as (keyof ModelBudgetCensus)[]) {
            const next = census[name] + member.budget![name];
            if (!Number.isSafeInteger(next) || next > 2147483647) {
              throw clientOperationError('InstalledModelRecoveryCapacityUnavailable');
            }
            census[name] = next;
          }
        }
        model.budget = Object.freeze(census);
      }
      early.view = preparation.prepareManagedModelRecoveryPlan(moon, prepared, requested, plan, selection as InstalledModelRecoveryArgs[3], model as InstalledModelRecoveryArgs[4]);
      return early.view as InstalledModelRecoveryView & InstalledInferRecovery;
    } catch (cause) {early.failure = cause; throw cause;}
    finally {early.selecting = false;}
  }
  function prepareRetainedAcquisition(preparedProgram: unknown, occurrence: AcquisitionOccurrence, selectedSource: unknown) {
    const requestIdentity = sourceFreeRequestIdentities.get(preparedProgram as object)?.requested;
    if (requestIdentity === undefined || moon.clientProgramSelectedSourceInputKind(selectedSource) !== 'query') {
      throw clientOperationError('InstalledSourcePreparationMismatch');
    }
    const adapter = installedSourceFor(sourceProfile, moon.clientProgramSelectedSourceInputRef(selectedSource));
    const construct = adapter.prepareRetained;
    if (typeof construct !== 'function') throw clientOperationError('InstalledSourceRecoveryPreparationUnavailable');
    return Reflect.apply(construct, adapter, [{preparedProgram, requestIdentity, occurrence,
      registry, values, fragment, ordered, sourceAccess: adapter.sourceAccess}]);
  }
  function prepareRetainedCaptureAcquisition(preparedProgram: unknown, occurrence: AcquisitionOccurrence, selectedSource: unknown) {
    const requestIdentity = sourceFreeRequestIdentities.get(preparedProgram as object)?.requested;
    if (requestIdentity === undefined || moon.clientProgramSelectedSourceInputKind(selectedSource) !== 'query') {
      throw clientOperationError('InstalledSourcePreparationMismatch');
    }
    const adapter = installedSourceFor(sourceProfile, moon.clientProgramSelectedSourceInputRef(selectedSource));
    const construct = adapter.prepareRetainedCapture;
    if (typeof construct !== 'function') throw clientOperationError('InstalledSourceRecoveryPreparationUnavailable');
    return Reflect.apply(construct, adapter, [{preparedProgram, requestIdentity, occurrence,
      registry, values, fragment, ordered, sourceAccess: adapter.sourceAccess}]);
  }
  function prepareOriginalMockRun(...[prepared, plan]: Parameters<NonNullable<InferRunInstall['prepareOriginalMockRun']>>) {
    const early = earlyMockInferPlans.get(prepared as object);
    if (early === undefined || early.plan !== plan ||
        typeof sourceProfile?.modelPreparation !== 'function') {
      throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
    }
    return sourceProfile.modelPreparation(prepared as object, plan as Parameters<NonNullable<InstalledHostSourceProfile['modelPreparation']>>[1]) as
      ReturnType<NonNullable<InferRunInstall['prepareOriginalMockRun']>> & ReturnType<NonNullable<InstalledHostSourceProfile['modelPreparation']>>;
  }
  const prepareEffectInferSelection = (prepared: object) => {
    const occurrences = typeof moon.clientProgramEffectInferOccurrences === 'function'
      ? checked(moon.clientProgramEffectInferOccurrences(prepared)) as readonly unknown[]
      : [moon.clientProgramEffectInferOccurrence(prepared)].filter(value => value !== undefined);
    if (occurrences.length > 1) prepareComposedInferSelection(prepared, occurrences);
    else if (occurrences.length === 1) prepareInferSelection(prepared, occurrences[0]);
  };
  const needsEffectResultPolicy = (prepared: unknown) =>
    moon.clientProgramEffectAcquisitionCount(prepared) === 0 &&
    (inferSelections.has(prepared as object) ||
      moon.clientProgramEffectSerializationOccurrences(prepared).length !== 0);
  const effectResultPolicy: EffectResultPolicy = prepared => {
    if (!needsEffectResultPolicy(prepared)) return undefined;
    if (installedResultDataPolicy === undefined) throw new TypeError('MissingHostResultDataPolicyOriginal');
    return installedResultDataPolicy;
  };
  function prepareManagedEffectDefinition(facts: Parameters<EffectDefinitionPreparation>[0],
      prepareContent?: EffectPlanOptions['prepareContent']) {
    const publicationCapacity = preparation.admitEffectResultPublicationRun(facts.prepared as object);
    const selected = selectedInstalledEffect(facts);
    selected.assertPrepared?.({moon, prepared: facts.prepared, compilation: facts.compilation});
    const original = preparation.prepareManagedEffectPlanRun(moon, facts as EffectPlanOptions['facts'], selected,
      {registry, values, fragment, ordered, sourceProfile},
      inferSelections.get(facts.prepared as object) as EffectPlanOptions['modelSelection'], prepareContent);
    if (mockEffectObservation !== undefined) retainMockEffectRunOriginal(facts);
    return {original, publicationCapacity};
  }
  const ownerObservationControl = moon.clientNodeOwnerObservationControl();
  const selectOwnerCursorCodec = () => authorization?.hostKey === undefined ? undefined :
    createClientOwnerCursorCodec({control: ownerObservationControl, privateKey: authorization.hostKey.privateKey,
      publicKey: createPublicKey(authorization.hostKey.privateKey as Parameters<typeof createPublicKey>[0])});
  function checkpointSourceOptions() {
    return {
      ...(installedEffect?.effects === undefined
        ? {effectTarget: effectInstallation?.targetReadAuthorization}
        : {effectTargets: installedEffect.effects.filter(effect =>
          effect.targetReadAuthorization !== undefined).map(effect => ({
          selectors: effect.effectSelectors as EffectTarget['selectors'], authorization: effect.targetReadAuthorization!}))}),
      ...(sourceCheckpointInventory !== undefined
        ? {sources: sourceCheckpointInventory.sources, sourceInventory: sourceCheckpointInventory}
        : sourceProfile?.sources === undefined &&
          (sourceProfile === undefined ||
            installedSourceReadAccesses(sourceProfile).length === 1)
        ? {source: sourceProfile === undefined ? undefined : {
          ...sourceProfile.readAuthorization,
          sourceRef: installedSourceReadAccesses(sourceProfile)[0].sourceRef}}
        : {sources: (sourceProfile?.sources ?? [sourceProfile]).flatMap((source: Parameters<typeof installedSourceReadAccesses>[0]) =>
          installedSourceReadAccesses(source).map(access => ({
            sourceRef: access.sourceRef, ...source.readAuthorization})))}),
    };
  }
  if (emptyMetadataOwner !== undefined) {
    const delivery = createDiagnosticObserver(authorization?.observe);
    let observation: InstalledObservation;
    try {
      if (originalSourcePreparation === undefined) await preparation.prepareManagedCompute();
      observation = installHostObservation(observationConnection);
      reportSubmissionEpochAvailability(delivery);
      const scope = Object.freeze({namespaceId, authorityScopeCid: configuredHostScope()});
      const runtime = moon as typeof moon & Readonly<{
        clientNodeAccountlessHttpsOperation(operation: string): boolean;
        clientResolveNodeCheckpointWithoutOriginal(item: WireResolveItem, at: string,
          current: () => boolean, fund: ReturnType<typeof bindNodeJournalReadFunding>['nested'],
          reviewer: ReturnType<typeof signedCheckpointProofs>['selectReviewer']): string;
      }>;
      const current = () => {
        if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
        assertProjectRuntime();
        return emptyMetadataOwner.assertCurrent();
      };
      const hostConnection = bindInstalledHostConnection(moon, 'remote', principalId, scope, current);
      const readAuthorization = createLocalReadAuthorizations({moon, authorization, principalId, ...scope, observation});
      const {check} = checkForConnection(hostConnection, authorization, observation);
      const {plan, staticEffectExplanation} = installStaticOperations(hostConnection,
        readAuthorization.staticPlanImmediate, {kind: 'configured'});
      const {resultReadLimits} = resultReadSettings();
      const signing = authorization != null && hasInstalledCheckpointSettings(authorization)
        ? admitInstalledCheckpointSettings(authorization, principalId) : undefined;
      const actors = signing?.roles;
      if (signing !== undefined) createAuthorizationDecisionBudget(authorization!).close();
      const checkpointOperation = new Set(['checkpoints', 'checkpoint-review', 'resolve']);
      const checkpointConnection = bindInstalledCheckpointConnection('remote',
        principal => actors?.canList(principal) === true);
      const authorize = createLocalReadConnectionAuthorization({profile: 'retained', ...scope,
        hostConnection, checkpointOperation, checkpointConnection, authorizeLocalRun: readAuthorization.run});
      const workspace = preparation.resultReadWorkspace(moon);
      const hostOperations = {
        workspaceForPrincipal: () => workspaceId,
        authorizeConnection: request => runtime.clientNodeAccountlessHttpsOperation(request.operation) && authorize(request),
        negotiate: bindNodeHostNegotiation(moon, scope.authorityScopeCid, 'remote',
          typeof moon.clientSubmittedIntentRequestsDebug === 'function', resultReadLimits, async () => undefined),
        check, plan, staticEffectExplanation, discovery: sourceProfile?.discovery,
        checkpoints: () => Object.freeze({items: []}),
        checkpointReview() {throw clientOperationError('CheckpointReviewDenied');},
        async resolve(request) {
          if (signing === undefined || actors?.answerers.has(request.principalId) !== true) {
            throw clientOperationError('CheckpointAnswerDenied');
          }
          request.signal?.throwIfAborted();
          workspace.begin(request);
          let failure: unknown;
          try {
            const {nested} = bindNodeJournalReadFunding(workspace, request);
            const {selectReviewer} = signedCheckpointProofs(signing, request.principalId);
            const at = now();
            return {results: request.items.map(item => JSON.parse(runtime.clientResolveNodeCheckpointWithoutOriginal(
              item, at, () => {request.signal?.throwIfAborted(); current(); return true;},
              nested, selectReviewer)) as WireResolveResult)};
          } catch (cause) {failure = cause; throw cause;}
          finally {workspace.close(request, failure);}
        },
        observe: delivery,
      } satisfies HttpHost['hostOperations'];
      return Object.assign(host, {initialControl: preparation.initialControl, retireModelRuntime, diagnostic: delivery,
        sourceProfile, installedEffect, hostOperations, observation,
        assertRequestCurrent(operation: string) {
          if (!runtime.clientNodeAccountlessHttpsOperation(operation)) throw clientOperationError('ClientConnectionDenied');
          current();
          emptyMetadataOwner.assertInitializationCurrent();
        },
        async prepareShutdown() {
          modelRuntimeClosing = true;
          if ((await workspace.closeAll()).pending) throw clientOperationError('ResultReadCleanupPending');
        },
        closeRequestJournal: () => undefined,
        closePublicationStore: () => undefined,
        async inspectAcquisition() {throw clientOperationError('AcquisitionInspectionDenied');}});
    } catch (cause) {
      delivery.close();
      throw await retainInstalledHostInitializationFailure(cause,
        {sourceProfile, installedEffect, observation, initialControl: preparation.initialControl});
    }
  }
  if (admitsCombinedHost) {
    const checkpointSigning = authorization != null &&
        (installedDecider !== undefined || checkpointProfile === 'combined-signed' || checkpointProfile === 'combined-model' ||
          authorization.hostKey !== undefined || authorization.reviewers !== undefined ||
          usesCombinedEffectSite && checkpointProfile === 'combined' && hasInstalledCheckpointOptions(authorization)) ? {
        trusted: trustedReviewers(authorization.reviewers),
        effectClaims: installedEffectApprovalClaims(authorization.effectRequiredClaims),
        attest: checkpointSigner(authorization.hostKey),
      } : undefined;
    const signedSource = combinedSource && checkpointSigning !== undefined;
    let delivery: DiagnosticDelivery;
    let checkpointLimits: ReturnType<typeof installedCheckpointLimits> | undefined;
    try {
      delivery = createDiagnosticObserver(authorization?.observe);
      checkpointLimits = checkpointSigning === undefined ? undefined : installedCheckpointLimits(authorization!);
    } catch (cause) {
      throw await retainInstalledHostInitializationFailure(cause, {sourceProfile, installedEffect});
    }
    const installation = projectCanonicalHost ??= await openCanonicalHost(sourceProfile?.realizationKey ?? REALIZATION_KEY);
    const {principal, journal: canonicalJournal} = installation;
    const {retainedHttpsReadOnly} = installation.policy;
    authorityScopeCid = installation.authorityScopeCid;
    const scope = Object.freeze({namespaceId, authorityScopeCid});
    const current = () => {
      if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
      assertProjectRuntime();
      selectedJournalOwner.assertCurrent();
      return undefined;
    };
    const hostConnection = bindInstalledHostConnection(moon, mode, principal, scope, current);
    const scopeRuntime = moon as typeof moon & {
      clientNodeValuesPolicyAllowsOperation(policy: object, operation: string): boolean;
      clientNodeValuesMatchesReferenceReadScope(policy: object, requested: string): boolean;
      clientNodeValuesReferenceReadAction(policy: object, requested: string, operation: string):
        'installed' | 'run' | 'result' | 'denied';
      clientNodeValuesReferenceSubmissionAction(policy: object, requested: string, local: boolean):
        'current' | 'retained' | 'denied';
      clientNodeValuesSubmissionCurrent(retained: boolean, readCurrent: () => boolean,
        admissionCurrent: () => boolean): () => boolean;
      clientNodeWaitSourceUnavailable(saved: object, policy: object, sourceInstalled: boolean, live: boolean): boolean;
    };
    const matchesReadScope = (requested: string) =>
      scopeRuntime.clientNodeValuesMatchesReferenceReadScope(installation.policy.original, requested);
    const readScope = ({principalId, connection, ref}: HostConnectionInput) => {
      if (!hostConnection({principalId, connection})) return undefined;
      if (ref === undefined) return scope;
      return ref.namespaceId === namespaceId && matchesReadScope(ref.authorityScopeCid) ? ref : undefined;
    };
    const readConnection = (request: HostConnectionInput) => readScope(request) !== undefined;
    const checkpointActors = checkpointSigning === undefined ? undefined
      : checkpointRoles(principal, checkpointSigning.trusted, authorization?.reviewReaders);
    const checkpointConnection = bindInstalledCheckpointConnection(mode,
      actor => checkpointActors?.canList(actor) ?? actor === principal);
    const checkpointInstallation = (config: NonNullable<typeof authorization>) => ({
      ...scope, ...checkpointSourceOptions(), authorization: standardLocal ? {...config, ...localAuthorization} : config,
      decider: installedDecider,
      ownerPrincipal: principal,
      siteKey: config.siteKey ?? 'actql-remote-host',
      realizationKey: sourceProfile?.realizationKey ?? REALIZATION_KEY, environmentCid: evidenceCid,
    });
    const authorizedScope = (request: HostConnectionInput) => hostConnection(request) ? scope : undefined;
    const {resultReadLimits, limits, frameLimits} = resultReadSettings();
    async function openCanonicalPublisher() {
      if (projectCanonicalPublisher !== undefined) return projectCanonicalPublisher;
      const opened = await installation.openPublisher();
      if (modelRuntimeView !== undefined) {
        bindInferTrustedStore(modelRuntimeView, runtimeOriginals(), opened.view, publicationStoreModule);
      }
      return projectCanonicalPublisher = opened;
    }
    const deferPublication = mode === 'local' && mockSourceInstallation;
    const publisher = deferPublication ? undefined : await openCanonicalPublisher();
    if (originalSourcePreparation === undefined) await preparation.prepareManagedCompute();
    const localAuthorization = accountConstruction === undefined ? installation.currentAuthorization
      : Object.freeze({...installation.currentAuthorization, accountConstruction});
    const requestPreparation = preparation.requestPreparation();
    const sequenceContracts = preparation.readSequenceContracts();
    const observation = installHostObservation(observationConnection, {journal: canonicalJournal,
      runId: ref => ref.namespaceId === scope.namespaceId && matchesReadScope(ref.authorityScopeCid)
        ? canonicalJournal.observationStorage().runId?.(ref) : undefined});
    const readAuthorization = createLocalReadAuthorizations({moon, authorization: localAuthorization,
      principalId: principal, ...scope, observation, matchesReadScope});
    const inlineAccount = configuredAccount?.accountConfig === undefined &&
      typeof configuredAccount?.accountConfiguration === 'string';
    const combinedDebugEnabled = !retainedHttpsReadOnly && checkpointProfile === 'combined-signed' &&
      checkpointSigning !== undefined &&
      (mode === 'local' || observationConnection !== undefined || signedFileAccount || inlineAccount);
    const authorizeCombinedDebugResume = (request: HostConnectionInput & Readonly<{ref: WireRunRef}>) =>
      hostConnection(request) && readAuthorization.resumeImmediate({
        principalId: request.principalId, indexKey: request.ref,
      }) === true && hostConnection(request);
    const authorizeReadConnection = createLocalReadConnectionAuthorization({
      profile: mode === 'remote' || checkpointProfile === 'combined-signed' || signedSource || retainedHttpsReadOnly
        ? 'protected-values' : 'values',
      hostConnection,
      authorizeLocalRun: readAuthorization.run, ...scope});
    diagnostic = Object.assign((event: unknown, detail: unknown) => {
      observation?.diagnostic(event as Parameters<NonNullable<typeof observation>['diagnostic']>[0],
        detail as Parameters<NonNullable<typeof observation>['diagnostic']>[1]);
      delivery(event, detail);
    }, {close: delivery.close, status: delivery.status});
    reportSubmissionEpochAvailability(diagnostic);
    const withOperation = observation === undefined ? undefined :
      (operation: Parameters<BootstrapPort['perform']>[0], run: () => Promise<unknown>) =>
        observation.run(operation, undefined, run);
    const connectionPorts = {
      workspaceForPrincipal: () => workspaceId,
      async authorizeConnection(request: Parameters<InProcessInstall['authorizeConnection']>[0]) {
        if (retainedHttpsCheckpoints &&
            !scopeRuntime.clientNodeValuesPolicyAllowsOperation(installation.policy.original, request.operation)) return false;
        if (retainedHttpsReadOnly) {
          return scopeRuntime.clientNodeValuesPolicyAllowsOperation(installation.policy.original, request.operation) === true &&
            await authorizeReadConnection(request);
        }
        if (!authorizesSubmissionOperation(request.operation)) return false;
        if (request.operation === 'checkpoints' || request.operation === 'checkpoint-review' || request.operation === 'resolve') {
          return checkpointConnection(request);
        }
        const {ref} = request;
        if (ref !== undefined) {
          switch (scopeRuntime.clientNodeValuesReferenceReadAction(
            installation.policy.original, ref.authorityScopeCid, request.operation)) {
            case 'run':
              return readConnection(request) && await readAuthorization.run({
                principalId: request.principalId, indexKey: ref, purpose: 'inspect'});
            case 'result': return readConnection(request);
            case 'denied': return false;
            case 'installed': break;
          }
        }
        return await authorizeReadConnection(request) || request.operation === 'connect' && checkpointConnection(request);
      },
      negotiate: bindNodeHostNegotiation(moon, scope.authorityScopeCid, mode, combinedDebugEnabled, resultReadLimits,
        request => !retainedHttpsReadOnly && missingRemoteSubmissionAccount === undefined && request.principalId === principal
          ? issueNodeClientSubmissionEpoch({journal: canonicalJournal, moon, authorizedScope}, request)
          : Promise.resolve(undefined)),
    };
    const localConnectionPorts = {...connectionPorts,
      authenticate: () => { current(); return principal; },
      bindOwnedRequest: preparation.bindSourceRequest,
      maxRowBytes: resultReadLimits.maxRowWireBytes,
    };
    const closeCanonicalJournal = selectedJournalOwner.closeValuesJournal?.bind(selectedJournalOwner);
    if (closeCanonicalJournal === undefined) throw clientOperationError('HostJournalPreparationUnavailable');
    async function closeValuesJournal() {
      if ((await closeCanonicalJournal!()).pending) {
        throw clientOperationError('InstalledHostJournalCleanupPending');
      }
      mockAccount?.evidenceKey.key.fill(0);
    }
    type EffectRetirementPage = Readonly<{holdings: readonly string[]; next: string | undefined}>;
    type EffectRetirementOwner = Readonly<{token: string; anchor_identity: string}>;
    type RetireEffectPage = (holdings: readonly string[], drainedOwner?: EffectRetirementOwner) => Promise<void>;
    type EffectRetirementPorts = Readonly<{
      current(): void;
      retire_source: RetireEffectPage;
      retire_capture: RetireEffectPage;
      timer(delayMs: number, fire: () => void): () => void;
    }>;
    type EffectRetirement = {readonly effectRetirement: unique symbol};
    const effectRetirementRuntime = moon as typeof moon & {
      clientNewNodeEffectRetirement(enabled: boolean, readSource: (after: string) => EffectRetirementPage,
        readCapture: (after: string) => EffectRetirementPage, report: (cause: unknown) => void): EffectRetirement;
      clientProbeNodeEffectRetirement(original: EffectRetirement): boolean;
      clientStartNodeEffectRetirement(original: EffectRetirement, ports: EffectRetirementPorts): Promise<void> | undefined;
      clientStopNodeEffectRetirement(original: EffectRetirement): void;
      clientDrainNodeEffectRetirement(original: EffectRetirement, ports: EffectRetirementPorts,
        stoppedOwner: () => EffectRetirementOwner): Promise<void>;
      clientReadNodeEffectSourceRetirementPage(journal: typeof canonicalJournal.scopedFacts, after: string): unknown;
      clientFundNodeEffectCaptureConstruction(plaintext: number, maximum: number, fund: (bytes: bigint) => boolean): boolean;
      clientMatchNodeEffectCaptureLocator(expected: EffectCaptureLocator, observed: EffectCaptureLocator): boolean;
      clientNodeEffectCaptureRetirementNeedsOriginal(selection: object, observed: EffectCaptureLocator | undefined): unknown;
      clientReadNodeEffectCaptureRetirementPage(journal: typeof canonicalJournal.scopedFacts, after: string): unknown;
      clientSelectNodeEffectCaptureRetirement(journal: typeof canonicalJournal.scopedFacts, key: string,
        scope: object, access: object, originals: object): unknown;
      clientBeginNodeEffectCaptureRetirement(journal: typeof canonicalJournal.scopedFacts, selection: object,
        sources: readonly unknown[], capture: object | undefined, dependencies: readonly unknown[], scope: object,
        access: object, originals: object,
        reclaim: (use: (files: object, root: unknown) => void) => void): object;
      clientFinishNodeEffectCaptureRetirement(journal: typeof canonicalJournal.scopedFacts, selection: object,
        access: object, originals: object): void;
      clientRunNodeEffectSourceRetirementPage(holdings: readonly string[],
        retire: (holding: string) => void, report: (cause: unknown) => void): void;
      clientReadNodeEffectRetirementCapture(journal: typeof canonicalJournal.scopedFacts, holding: string,
        scope: object, access: object, originals: object): unknown;
      clientRetireNodeEffectSourceHolding(journal: typeof canonicalJournal.scopedFacts, holding: string,
        scope: object, access: object, originals: object, files: object, fileRoot: unknown): unknown;

    };
    function readEffectRetirementPage(after: string): EffectRetirementPage {
      selectedJournalOwner.assertCurrent();
      return checked(effectRetirementRuntime.clientReadNodeEffectSourceRetirementPage(
        canonicalJournal.scopedFacts, after)) as EffectRetirementPage;
    }
    function readEffectCaptureRetirementPage(after: string): EffectRetirementPage {
      selectedJournalOwner.assertCurrent();
      return checked(effectRetirementRuntime.clientReadNodeEffectCaptureRetirementPage(
        canonicalJournal.scopedFacts, after)) as EffectRetirementPage;
    }
    const effectRetirement = effectRetirementRuntime.clientNewNodeEffectRetirement(
      !retainedHttpsCheckpoints && !retainedHttpsReadOnly, readEffectRetirementPage, readEffectCaptureRetirementPage,
      (cause: unknown) => diagnostic('effect_capture_retirement_failed', {cause}));
    async function initializeCanonicalPublication() {
    const local = {...installation, publisher: publisher ?? await openCanonicalPublisher()};
    if (mockAccount !== undefined) await mockAccount.adoptStore(local.publisher.view);
    const privateEvidenceKey = installedResultEvidenceKey({effectInstallation, mockAccount});
    const withModelEvidenceKey = local.publisher.bindModelEvidenceKey(privateEvidenceKey);
    const withModelResourceCutEvidence = local.publisher.bindModelResourceCutEvidenceKey(privateEvidenceKey);
    const {withCheckpointEvidenceKey} = local.publisher;
    const captureSources = configuredSourceModel || usesCombinedEffectSite && requiresSourceCapture;
    const captureStorage = captureSources ? local.publisher.sourceCaptureStorage : undefined;
    const captureFiles = captureStorage === undefined ? undefined : openSourceCaptureFiles(captureStorage.directory, control);
    if (captureSources && captureFiles === undefined) {
      throw await retainInstalledHostInitializationFailure(clientOperationError('SourceCaptureCustodyUnavailable'),
        {sourceProfile, installedEffect, store: local.publisher.view});
    }
    function bindSourceCapturesForRun(ref: WireRunRef,
        run: Parameters<typeof bindNodeSourceCaptureFiles>[2],
        assertCurrent: () => void, claim?: object,
        resumption?: Parameters<typeof bindNodeSourceCaptureFiles>[7]): NonNullable<SourceContinuationOptions['sourceCaptures']> {
      if (captureFiles === undefined || captureStorage === undefined) {
        throw clientOperationError('SourceCaptureCustodyUnavailable');
      }
      return {...bindNodeSourceCaptureFiles(moon, local.journal, run, captureFiles,
        captureStorage.withKey, assertCurrent, claim, resumption),
        retireComputationSources: () => queueSourceCaptureRetirement(ref)};
    }
    const modelRawSelected = persistModelOriginals !== undefined ||
      [...modelProviders.values()].some(provider => provider.rawCaptureSelection !== undefined);
    const publicationEvidence = privateEvidenceKey !== undefined || modelRawSelected
      ? await withModelEvidenceKey(({key}) => local.publisher.bindPrivateEvidence(key)) : undefined;
    let effectPrivateEvidence = publicationEvidence === undefined ? undefined : Promise.resolve(publicationEvidence);
    const prepareEffectPrivateEvidence = () => effectPrivateEvidence ??= withCheckpointEvidenceKey(
      ({key}) => local.publisher.bindPrivateEvidence(key));
    const borrowCapturedContentStore = async () => {
      const raw = await prepareEffectPrivateEvidence();
      return {...local.publisher.view, ...await raw.capturedContent()};
    };
    type EffectCaptureHolding = Awaited<ReturnType<ReturnType<typeof prepareEffectCaptureRecordHolding>['commit']>>;
    function effectCaptureLocator(holding: EffectCaptureHolding): EffectCaptureLocator {
      const [object] = holding.objects;
      return {holding_cid: holding.holding_cid, ciphertext_cid: object.cid,
        byte_count: BigInt(object.byte_count)};
    }
    function readEffectCaptureHolding(holding: EffectCaptureHolding): EffectCaptureLocator {
      if (holding.namespace !== 'publication-private' || holding.objects.length !== 1) {
        throw clientOperationError('ClientEffectCheckpointEvidenceUnavailable');
      }
      return effectCaptureLocator(holding);
    }
    type EffectCaptureReadFunding = ((bytes: number) => undefined) & Readonly<{
      reserveEnvelope?: (wire: string) => undefined;
    }>;
    async function withEffectCapture<Value>(locator: EffectCaptureLocator,
        definition: Parameters<typeof control.effectComputationRecordHoldingCid>[0],
        assertCurrent: () => void, beforeRead: EffectCaptureReadFunding,
        consume: (wire: string, manifestCid: string) => Value) {
      assertCurrent();
      const store = await (await prepareEffectPrivateEvidence()).effectCapture();
      const holdingCid = control.effectComputationRecordHoldingCid(definition, store.storeAuthorityCid);
      const holding = await store.inspectPhysicalHolding(holdingCid) as EffectCaptureHolding | undefined;
      assertCurrent();
      if (holding === undefined) {
        throw clientOperationError('ClientEffectCheckpointEvidenceUnavailable');
      }
      return store.readPrivateEvidence('effect_capture', holding.manifest_cid, holdingCid,
        (_plaintext, read) => {
          const consumed = read.observedHolding() as EffectCaptureHolding;
          assertCurrent();
          if (!effectRetirementRuntime.clientMatchNodeEffectCaptureLocator(locator, effectCaptureLocator(consumed))) {
            throw clientOperationError('ClientEffectCheckpointEvidenceUnavailable');
          }
          return consume(read.releaseBytes(), consumed.manifest_cid);
        }, beforeRead);
    }
    function recoverEffectCaptureOriginal(locator: EffectCaptureLocator,
        definition: ReturnType<typeof control.describeNodeAdmittedRunDefinition>,
        resources: EffectCaptureView, assertCurrent: () => void) {
      return withCaptureRecoveryResources(resources, (beforeRead, extent) =>
        withEffectCapture(locator, definition, assertCurrent, beforeRead!, (wire, manifestCid) => {
          resources.reserveDecoded(wire);
          const bytes = Buffer.byteLength(wire, 'utf8');
          if (extent?.bytes === undefined || bytes > extent.bytes) {
            throw clientOperationError('ClientEffectCheckpointEvidenceUnavailable');
          }
          return admitCompletedEffectfulRecoveryRecord(wire, local.publisher.authorityInScope(),
            definition, control, {...localContractLimits, maxWireBytes: Math.min(localContractLimits.maxWireBytes, bytes)},
            {manifestCid, resources});
        }));
    }
    async function withRetainedEffectCapture<Value>(
        selected: Readonly<{definition: unknown; request: unknown; locator: EffectCaptureLocator}>,
        assertCurrent: () => undefined, consume: (capture: Awaited<ReturnType<typeof recoverEffectCaptureOriginal>>) => Value,
        retiring = false, retainCleanup?: (close: () => Promise<void>) => void) {
      const definition = control.describeNodeAdmittedRunDefinition(selected.definition);
      const retain = (_view: EffectCaptureView) => {};
      const resources = retiring
        ? preparation.prepareEffectCaptureRetirement(moon, selected.request, definition, localContractLimits, assertCurrent, retain)
        : preparation.prepareEffectCaptureRecovery(moon, selected.request, definition, localContractLimits, undefined, assertCurrent, retain);
      const close = async () => {
        if (!await resources.close()) throw clientOperationError('EffectCaptureResourceCleanupPending');
      };
      if (retainCleanup !== undefined) {
        retainCleanup(close);
        return await consume(await recoverEffectCaptureOriginal(selected.locator, definition, resources, assertCurrent));
      }
      let primary: unknown;
      try {
        return await consume(await recoverEffectCaptureOriginal(selected.locator, definition, resources, assertCurrent));
      } catch (cause) {
        primary = cause;
        throw cause;
      } finally {
        try {
          await close();
        } catch (cleanup) {
          if (primary === undefined) throw cleanup;
          throw new AggregateError([primary, cleanup], 'EffectCaptureResourceCleanupPending', {cause: primary});
        }
      }
    }
    if (publicationEvidence !== undefined && local.publisher.privateEvidenceRecoveryRequired()) {
      await publicationEvidence.initialize();
    }
    if (persistModelOriginals !== undefined) await persistModelOriginals(publicationEvidence!);
    const keyedJournal = local.journal.bindKeyedSourceJournal(BigInt(resultReadLimits.maxReadWireBytes));
    const workspace = preparation.resultReadWorkspace(moon);
    const authorityCid = () => observeOriginalLocalPublisherDatabase(local.publisher.view).authorityCid;
    const currentAccount = () => observeInstalledAccount(moon, localAuthorization);
    const originalSourceAdmission = combinedSource || ordinaryProjectSource || projectSourceModel;
    const retainsOrdinarySource = originalSourceAdmission || local.retainedStandardSourceAdopted;
    const {maxResults} = hostResultReadPolicy;
    const publication = bindNodeValuesPublicationInstallation(moon, local.journal, local.publisher.database,
      scope.namespaceId, authorityCid(), authorityCid, maxResults, resultReadLimits.maxReadWireBytes,
      {adopted: () => local.retainedStandardSourceAdopted
        ? observeInstalledAccount(moon, local.adoptedAuthorization, accountConstruction)
        : currentAccount(), current: currentAccount},
      local.publisher.authorityInScope, combinedSource || checkpointProfile === 'combined-model' || checkpointProfile === 'combined-signed'
        ? policy => moon.clientRequireNodePublishedResult(policy) : undefined);
    const selectedAuthorization = publication.resultAuthorization(readAuthorization);
    const readRunState = bindNodeValuesRunState(moon, local.journal, checkpointProfile === 'combined-signed');
    type JournalRequest = HostRequest<'submit-intent' | 'submit-named-intent' | 'lookup-submission' | 'lookup-request'> |
      Readonly<{principalId: string; connection: WireConnection; ref: WireRunRef; signal?: AbortSignal}>;
    type SubmissionWork = Readonly<{request: JournalRequest; returned: Promise<void>;
      fund: ReturnType<typeof bindNodeJournalReadFunding>; retainedRead: object}>;
    type CloseSubmissionFunding = (closeDecisions: () => void, closeWorkspace: () => void) => void;
    const submissionRuntime = moon as typeof moon & Readonly<{
      clientNodeSubmissionWorkIndexOpen(): object;
      clientNodeSubmissionFundingOpen(close: () => void): object;
      clientNodeSubmissionWorkRegister(index: object, request: object, ports: SubmissionWork, funding: object): void;
      clientNodeSubmissionWorkLookup(index: object, request: object): unknown;
      clientNodeSubmissionWorkPorts(work: object): SubmissionWork;
      clientNodeSubmissionWorkBind(index: object, work: object, derived: object, bindSource: () => void): boolean;
      clientNodeSubmissionWorkCurrent(work: object, checkAccount: () => boolean): boolean;
      clientNodeSubmissionWorkSelectValuesAdmission(work: object, policy: object, prepared: object,
        intent: object, retained: boolean, observedAccount: boolean): void;
      clientNodeSubmissionWorkValuesAdmitted(work: object): boolean;
      clientNodeSubmissionWorkPublicationAccountCurrent(work: object, checkAccount: () => boolean): boolean;
      clientNodeSubmissionWorkPublicationRefused(work: object): boolean;
      clientNodeSubmissionWorkRetainDecision(work: object, close: () => void): void;
      clientNodeSubmissionWorkPreparationCurrent(work: object, check: () => void): void;
      clientNodeSubmissionWorkTrack(work: object, operation: Promise<unknown> | undefined): void;
      clientNodeSubmissionWorkRelease(work: object, close: CloseSubmissionFunding): void;
      clientNodeSubmissionFundingReturn(work: object, close: CloseSubmissionFunding): void;
    }>;
    const submissionWork = submissionRuntime.clientNodeSubmissionWorkIndexOpen();
    const closeSubmissionFunding: CloseSubmissionFunding = (decisions, workspace) => {
      try {decisions();}
      finally {workspace();}
    };
    const requireSubmissionProgress = (request: object) => {
      const original = runtimeUnboxedReferenceOption(submissionRuntime.clientNodeSubmissionWorkLookup(submissionWork, request));
      if (original === undefined) throw clientOperationError('ClientNodeValuesSubmissionOriginalUnavailable');
      return original as object;
    };
    const requireSubmissionWork = (request: object) =>
      submissionRuntime.clientNodeSubmissionWorkPorts(requireSubmissionProgress(request));
    function bindSubmissionRequest(parent: object, derived: object): undefined {
      if (!submissionRuntime.clientNodeSubmissionWorkBind(submissionWork, requireSubmissionProgress(parent), derived,
        () => {preparation.bindSourceRequest(parent, derived);})) {
        throw clientOperationError('ForeignInstalledSourceProducer');
      }
    }
    async function withSubmissionWork<Request extends JournalRequest, Value>(request: Request,
        use: (request: Request) => PromiseLike<Value> | Value) {
      workspace.begin(request);
      let returned: (() => void) | undefined;
      let failure: unknown;
      const funding = submissionRuntime.clientNodeSubmissionFundingOpen(() => workspace.close(request, failure));
      try {
        const fund = bindNodeJournalReadFunding(workspace, request);
        const retainedRead = moon.clientBindNodeValuesRetainedRead(local.policy.original, fund.nested, fund.construction);
        submissionRuntime.clientNodeSubmissionWorkRegister(submissionWork, request, {
          request, fund, retainedRead, returned: new Promise<void>(resolve => {returned = resolve;}),
        }, funding);
        return await use(request);
      }
      catch (cause) {failure = cause; throw cause;}
      finally {
        returned?.();
        submissionRuntime.clientNodeSubmissionFundingReturn(funding, closeSubmissionFunding);
      }
    }
    prepareSubmit = installSubmissionPreparation({restoreInferOriginal: restoreInstalledInferOriginal(textTimeEnabled)},
      effectInstallation !== undefined, local.journal);
    const authorizeStaticPlan = (request: HostConnectionInput) =>
      hostConnection(request) && readAuthorization.staticPlanImmediate(request) === true;
    const debugEntryRealization = sourceProfile?.realizationKey ?? REALIZATION_KEY;
    const supportsDebugEntry = (prepared: object) =>
      prepareSubmit.kindOf(prepared) === 'effect_free' && moon.clientProgramSupportsDebugEntry(prepared);
    const {plan, staticEffectExplanation} = installStaticOperations(hostConnection,
      authorizeStaticPlan, {kind: 'configured', authorizeDebugEntry: request =>
        combinedDebugEnabled && authorizeStaticPlan(request) && readAuthorization.debugEntryImmediate(request, debugEntryRealization) === true &&
          hostConnection(request)});
    const localPreparationCustody = installPreparationOwner(prepareSubmit,
      modelInstallation === undefined ? 'values' : 'configured', prepared =>
      moon.clientProgramAcquisitionCount(prepared) === 0 || preparation.managesInstalledSources());
    let contentRunner: ReturnType<typeof installNodeContentRun> | undefined;
    const installedContent = () => contentRunner ??= installContentRunner({
      registry: sequenceContracts.admission, values: sequenceContracts.contracts.values,
      fragment: sequenceContracts.contracts.expression, ordered: sequenceContracts.contracts.ordered,
      ...scope, storeAuthorityCid: authorityCid(),
      authorize: actual => hostConnection({principalId: actual, connection: {mode, owner: mode}}),
      assertRunCurrent() {
        current();
        local.publisher.authorityInScope();
        return undefined;
      },
    });
    registry = sequenceContracts.admission;
    values = sequenceContracts.contracts.values;
    fragment = sequenceContracts.contracts.expression;
    ordered = sequenceContracts.contracts.ordered;
    const sequences = {registry, values, fragment, ordered};
    const prepareModel = (input: ModelRunSubmission, requested: unknown, selection: EmbeddedInferSelection,
        publicationCapacity?: LocalModelPlan['publicationCapacity']) =>
      prepareInstalledModelRun(input, requested, selection, () =>
        compileSelectedInfer(installedRunAdmissionOriginals(input.preparedProgram, requested), selection, true) as InstalledInferPlan,
      value => installedContent().prepareModelRun(value), publicationCapacity);
    let runValuesInfer: Parameters<typeof installNodeValuesClientDispatchOwner>[0]['runInfer'];
    let runModel: ReturnType<typeof installNodeInferRun> | undefined;
    if (modelInstallation !== undefined) {
      const gate = await createLocalAuthorizationGate({...localAuthorization, decide: undefined, principal: local.principal});
      const modelContext = {accountId: gate.accountId, configurationCid: gate.configurationCid, contextCid: gate.contextCid};
      gate.close();
      const originalStoreAuthorityCid = authorityCid();
      const models = await installNodeModelContinuation({moon, control,
        storeAuthorityCid: originalStoreAuthorityCid, ...scope, now, observe: diagnostic,
        observation, inferEvidence: evidenceConfiguration, modelActivation: {
          modelContext, rawStore: modelRawSelected ? publicationEvidence : undefined,
          assertCurrent() {
            current();
            local.publisher.authorityInScope();
          },
          async modelAuthorization(inputs) {
            const {modelWaitingCheckpoint} = inputs;
            const configuration = authorization;
            const gate = {account: localAuthorization, gate: modelContext, principal: local.principal};
            if (checkpointSigning === undefined || checkpointLimits === undefined || configuration == null) {
              return openInstalledModelAuthorization(gate, inputs);
            }
            const authorities = [...checkpointSigning.trusted.values()].map(({keyId, reviewerId}) => ({keyId, reviewerId}));
            const configuredGate = {...gate, account: {...localAuthorization,
              answeringAuthorities: configuration.answeringAuthorities ?? authorities.map(item => item.reviewerId),
              ...installedDecider}};
            if (modelWaitingCheckpoint === undefined) return openInstalledModelAuthorization(configuredGate, inputs);
            const {binding} = await withCombinedCheckpointDecision(checkpointInstallation(configuration),
              checkpointSigning, local.principal, ({binding}) => ({binding}));
            let continuation: string | undefined;
            const nowMs = Date.now;
            const deferral = installedModelCheckpointDeferral({contractControl: control, authorities, binding,
              maxReviewBytes: checkpointLimits.maxReviewBytes, checkpointTtlMs: checkpointLimits.checkpointTtlMs, now: nowMs,
              evidence: {
                reference: (_id, _name, wire) => ({semantic_cid: bytesCid(wire)}),
                async hold(_id, _definition, items) {
                  continuation = items[1].wire;
                  return items.map(item => bytesCid(item.wire));
                },
              },
            }, inputs, {
              submitResolution: resolveCheckpoints,
              persistCheckpoint({body, decisionSubjectCid, configurationCid}) {
                if (continuation === undefined) throw clientOperationError('ModelWaitingCheckpointOriginalUnavailable');
                return modelWaitingCheckpoint({bodyWire: JSON.stringify(body), continuation, at: now(),
                  binding: {authorization_context_cid: binding.authorizationContextCid,
                    environment_binding_cid: binding.environmentBindingCid},
                  authorities: authorities.map(({keyId, reviewerId}) => ({key_id: keyId, reviewer_id: reviewerId})),
                  decisionSubjectCid, configurationCid});
              },
            });
            return openInstalledModelAuthorization(configuredGate, inputs, deferral);
          },
        }});
      modelController = models;
      const run = installNodeInferRun({moon, core: runtimeCore(moon), ...sequences,
        selections: inferSelections, ...scope, storeAuthorityCid: originalStoreAuthorityCid,
        now, modelController: models, inferEvidence: evidenceConfiguration, prepareOriginalMockRun,
        runContent: installedContent(),
        borrowModelContentStore: borrowCapturedContentStore,
        prepareRetainedAcquisition, prepareRetainedCaptureAcquisition,
        sourceAccessFor: prepared => installedSourceFor(sourceProfile, (prepared as PreparedAcquisition).checkedSource.sourceRef).sourceAccess,
        sourceAdapterFor: prepared => installedSourceFor(sourceProfile, (prepared as PreparedAcquisition).checkedSource.sourceRef),
        faultInjection: authorization?.faultInjection,
        prepareModelRecoveryPlan: prepareInstalledModelRecovery as NonNullable<InferRunInstall['prepareModelRecoveryPlan']>,
        prepareOriginalModelRun(prepared, plan, selection) {
          const original = earlyMockInferPlans.get(prepared as object);
          if (original === undefined || original.plan !== plan || original.model === undefined) {
            throw clientOperationError('InstalledModelOperationalAdmissionUnavailable');
          }
          return prepareModel({preparedProgram: prepared as object, requestId: original.requestId!},
            original.requested, selection as EmbeddedInferSelection) as ReturnType<NonNullable<InferRunInstall['prepareOriginalModelRun']>>;
        }});
      runModel = run;
      runValuesInfer = Object.assign((facts: Omit<Parameters<typeof run>[0], 'store'>) =>
        run({...facts, store: local.publisher.view}), {prepareAcquiredLedger: run.prepareAcquiredLedger}) as
        typeof runValuesInfer;
    }
    const dispatch = installNodeValuesClientDispatchOwner({moon, control: control as DispatchInstallation['control'],
      store: local.publisher.view, storeAuthorityCid: authorityCid(), ...scope, now, hostConnection, beforeDispatch,
      observed: diagnostic, observation, faultInjection: authorization?.faultInjection, ...sequences,
      authorizeLogicalObservation: observation === undefined ? undefined
        : bindInstalledLogicalObservationAuthorization(hostConnection, readAuthorization.runImmediate),
      sourceProfile: sourceProfile as DispatchInstallation['sourceProfile'],
      preparationCustody: localPreparationCustody, retainedRelationOutput,
      bindExecutionDecisions(run, ref, owner, assertCurrent) {
        const runtime = moon as typeof moon & Readonly<{
          clientInstallNodeExecutionDecisionRecorder(run: object, journal: typeof local.journal.scopedFacts,
            namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, policy: unknown,
            body: ReturnType<typeof owner.debugFunding>['body'], submission: ReturnType<typeof owner.debugFunding>['submission'],
            runBody: ReturnType<typeof owner.debugFunding>['run'], construction: ReturnType<typeof owner.debugFunding>['construction'],
            nested: ReturnType<typeof owner.debugFunding>['nested'], current: () => void,
            maxBytes: number, maxNodes: number, maxDepth: number): boolean;
        }>;
        const fund = owner.debugFunding();
        local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined || runtime.clientInstallNodeExecutionDecisionRecorder(
            run, local.journal.scopedFacts, ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid,
            policy.original, fund.body, fund.submission, fund.run, fund.construction, fund.nested, assertCurrent,
            localContractLimits.maxWireBytes, localContractLimits.maxNodes, localContractLimits.maxDepth) !== true) {
            throw clientOperationError('RunExecutionDecisionUnavailable');
          }
        });
      },
      assertInstalledModelPreflight: prepared => assertInstalledModelPreflight(inferSelections.get(prepared as object)),
      runInfer: runValuesInfer,
      capturedContentStore: borrowCapturedContentStore,
      runKeyedContent: {
        captureKeyed: input => installedContent().captureKeyed(
          input as Parameters<ReturnType<typeof installNodeContentRun>['captureKeyed']>[0]),
      },
      prepareModelContentLedger: facts => installedContent().prepareAcquiredLedger(
        facts as Parameters<ReturnType<typeof installNodeContentRun>['prepareAcquiredLedger']>[0]),
      ...(combinedDebugEnabled ? {combinedDebug: {
        prepare(values, ...args) {
          const site = localAuthorization.siteKey ?? 'actql-remote-host';
          const journal = bindCombinedDebugJournal(moon, local.journal, readSaved, values.debugFunding, args[5],
            values.recordDebugBoundary).debug;
          return installNodeRelationSampleDebugEntry(moon, currentAccount, hostConnection, site, {
            journal, control, now,
          })?.(...args);
        },
        authorizeSampleCapture(authority) {
          const access = {principalId: authority.principalId, indexKey: authority.ref};
          return hostConnection(authority) && readAuthorization.runImmediate(access, undefined) === true &&
            readAuthorization.sampleCaptureImmediate(access) === true && hostConnection(authority);
        },
        bindSampleWriter(values, ref, revision, profile) {
          const {controlAdmissionCid, resolvedProfileCid, matchesAdoption, visitAdoption} = profile;
          if (typeof controlAdmissionCid !== 'string' || typeof resolvedProfileCid !== 'string' ||
              typeof visitAdoption !== 'function') {
            throw clientOperationError('ClientRunSampleStartOriginalUnavailable');
          }
          return bindCombinedDebugJournal(moon, local.journal, readSaved, values.debugFunding)
            .bindSampleWriter(ref, {revision, controlAdmissionCid, resolvedProfileCid, matchesAdoption, visitAdoption},
              control);
        },
      }} : {}),
      prepareKeyedContentLedger: input => installedContent().prepareKeyedLedger(
        input as Parameters<ReturnType<typeof installNodeContentRun>['prepareKeyedLedger']>[0]),
      prepareOrdinaryAcquiredContentLedger: input => installedContent().prepareOrdinaryAcquiredLedger(
        input as Parameters<ReturnType<typeof installNodeContentRun>['prepareOrdinaryAcquiredLedger']>[0]),
      beforePublication: prepared => preparation.managedComputeReservePublication(moon, prepared as object)});
    const observeSubmitAccount = () => moon.clientAuthorizeNodeLocalSubmission(
      local.policy.original, currentAccount(), sourceProfile?.realizationKey ?? REALIZATION_KEY) === true;
    const currentSubmission = (request: HostConnectionInput) => {
      if (!hostConnection(request)) return false;
      return submissionRuntime.clientNodeSubmissionWorkCurrent(requireSubmissionProgress(request), observeSubmitAccount);
    };
    function sourceDecisionAccess(request: HostConnectionInput, requested: unknown, occurrence: AcquisitionOccurrence,
        access: SourceAccess, sourceRef: string): SourceAccess {
      const original = access?.authorization as Awaited<ReturnType<typeof createLocalAuthorizationGate>> | undefined;
      if (original === undefined || typeof original.withDecisionContext !== 'function') {
        throw clientOperationError('InstalledSourceDecisionUnavailable');
      }
      const scope = original.withDecisionContext({principal: original.principal, contextCid: original.contextCid});
      const work = requireSubmissionWork(request);
      submissionRuntime.clientNodeSubmissionWorkRetainDecision(requireSubmissionProgress(request), scope.close);
      // The prepared Source occurrence owns its exact read decision. Return
      // the callback's cache slot while retaining the live Account check.
      let preparedDecision: Awaited<ReturnType<typeof scope.authorize>> | undefined;
      return Object.freeze({...access, authorization: {...scope,
        async authorize(boundary: Parameters<typeof scope.authorize>[0], tuple: Parameters<typeof scope.authorize>[1],
            options?: Parameters<typeof scope.authorize>[2]) {
          const subjectCid = checked(moon.clientNodeSourceDeciderSubject(requested, occurrence.stage, occurrence.input,
            occurrence.task, sourceRef, options?.subjectCid ?? '')) as string;
          const signal = options?.signal ?? work.request.signal;
          signal?.throwIfAborted();
          if (preparedDecision?.boundary === boundary && preparedDecision.subjectCid === subjectCid &&
              preparedDecision.tuple.connection === tuple.connection && preparedDecision.tuple.resource === tuple.resource &&
              preparedDecision.tuple.operation === tuple.operation) {
            scope.assertAccountCurrent(preparedDecision);
            return preparedDecision;
          }
          try {
            preparedDecision = await requireAuthorizedDispatch(scope, boundary, tuple, {...options, subjectCid,
              signal, allowDeferral: false});
            return preparedDecision;
          } finally {
            scope.releaseSettledDecisions();
          }
        },
      }}) as SourceAccess;
    }
    const effectCompiler = effectInstallation === undefined ? undefined : installNodeEffectCompiler({
      moon, control, updateTargetOriginals, now,
      validateInstallation: facts => {selectedInstalledEffect(facts);},
      inferPlanFor: prepared => inferSelections.get(prepared as object)?.graph,
      resultPolicyOriginalFor: effectResultPolicy,
    });
    type IssuedEffect = ReturnType<NonNullable<typeof effectCompiler>['issue']> &
      Readonly<{definition: object; compilation: object}>;
    type PreparedEffectFacts = IssuedEffect & Readonly<{prepared: object; identity: object;
      modelCompiled: ReturnType<typeof control.adoptCheckedClientEffectInferRun> | undefined}>;
    type EffectPublicationCapacity = NonNullable<Awaited<ReturnType<typeof prepareManagedEffectDefinition>>['publicationCapacity']>;
    type LiveEffectMaterials = Readonly<{cid: string; materials: object; publicationCapacity: EffectPublicationCapacity}>;
    type PreparedOrdinaryEffect = Readonly<{
      requested: object; definition: object; facts: PreparedEffectFacts; managed: EffectPlanRun;
      publicationCapacity: EffectPublicationCapacity; modelCompiled: PreparedEffectFacts['modelCompiled'];
      startCurrent(at: string): boolean;
      firstWrite: Readonly<{managedRun: NonNullable<EffectPlanRun['value']>;
        materials: ReturnType<typeof preparation.issueManagedEffectJournalMaterials>;
        startedAt: number; maxRecords: number; fundCandidate(held: bigint, scratch: bigint): boolean}>;
    }>;
    type OrdinaryEffectPorts = Readonly<{
      compiler_available: boolean; current(): boolean; compatible(prepared: object): boolean;
      assert_owned(prepared: object): void; prepare_model(prepared: object): void;
      request_identity(prepared: object): unknown; clock(): number;
      issue(prepared: object, identity: object, createdAt: string, expiresAt: string): unknown;
      has_model(prepared: object): boolean; adopt_model(issued: IssuedEffect): PreparedEffectFacts['modelCompiled'];
      issue_materials(facts: PreparedEffectFacts): PreparedOrdinaryEffect['firstWrite']['materials'];
      has_content(prepared: object): boolean;
      prepare_definition(facts: PreparedEffectFacts): Promise<ReturnType<typeof prepareManagedEffectDefinition>>;
      prepare_content_definition(facts: PreparedEffectFacts): ReturnType<typeof prepareCombinedEffectContentDefinition>;
      read_managed(prepared: object, identity: object): EffectPlanRun;
      fund_candidate(): PreparedOrdinaryEffect['firstWrite']['fundCandidate'];
      start_current(issued: IssuedEffect, at: string): boolean;
    }>;
    const effectExecutionRuntime = moon as unknown as Readonly<{
      clientOwnNodeEffectExecution?(): object;
      clientReadNodeEffectLiveMaterial(owner: object, prepared: object): LiveEffectMaterials | undefined;
      clientRetainNodeEffectLiveMaterial(owner: object, prepared: object, cid: string, materials: object,
        publicationCapacity: EffectPublicationCapacity): void;
      clientBorrowNodeEffectContentStore(owner: object, open: typeof borrowEffectContentStore):
        ReturnType<typeof borrowEffectContentStore>;
      clientPrepareOrdinaryNodeEffect(owner: object, prepared: unknown, maxRecords: number,
        ports: OrdinaryEffectPorts): Promise<PreparedOrdinaryEffect>;
    }>;
    const effectExecution = effectCompiler === undefined ? undefined : effectExecutionRuntime.clientOwnNodeEffectExecution?.();
    type ModelResumePreparation = Readonly<{
      definition: object; request: object;
      materials_wire: string; policy_cid: string; policy_wire: string;
      prepared_wire: string; authorization_wire: string; effect?: EffectResumeOriginal;
    }>;
    type ModelProviderSelectionRow = Readonly<{task_index: bigint; provider_cid: string}>;
    function modelProviderSelections(prepared: object): readonly ModelProviderSelectionRow[] {
      return selectedModelPlanRows(moon, inferSelections.get(prepared))?.map(binding => ({
        task_index: BigInt(binding.task), provider_cid: binding.providerBindingCid,
      })) ?? [];
    }
    function selectModelReplayProgram(prepared: object, restoredPolicies?: unknown) {
      const occurrences = checked(moon.clientProgramComposedInferOccurrences(prepared)) as readonly unknown[];
      const coordinates = moon.clientProgramAcquisitionCount(prepared) === 0 ? undefined
        : preparation.managedModelSourceCoordinates(moon, prepared);
      if (occurrences.length === 1) prepareInferSelection(prepared, occurrences[0], true, coordinates, restoredPolicies);
      else if (occurrences.length > 1) prepareComposedInferSelection(prepared, occurrences, coordinates, restoredPolicies);
    }
    async function restoreModelPlan(submission: Pick<ModelRunSubmission, 'requestId'>, original: ModelResumePreparation,
        definition: RestoreInferArguments[1], requestValuePolicyBinding: string | undefined, signal?: AbortSignal) {
      const materials = {materialsWire: original.materials_wire,
        resultPolicyOriginal: {kind: 'data_policy', cid: original.policy_cid, wire: original.policy_wire}};
      const evidence = {prepared: original.prepared_wire, authorization: original.authorization_wire};
      const prepared = prepareSubmit.restoreInferOriginal(materials, definition, original.request, evidence, submission);
      const requested = retainRestoredSourceFreeRequest(prepared, submission.requestId, original.request);
      preparation.bindSourceRequest(submission, prepared);
      const restoredPolicies = await preparation.verifyManagedModelRecoveryPolicies(
        moon, prepared, submission, requestValuePolicyBinding,
        verifyRequestValuePolicy as OrdinaryFundedArgs[2], signal);
      try {selectModelReplayProgram(prepared, restoredPolicies);}
      catch (cause) {
        if (unavailableRestoredModelProviders.has(cause as object)) return {kind: 'provider_unavailable'} as const;
        throw cause;
      }
      const restored = prepareSubmit.originalInferRun(prepared) as RestoredInferOriginal;
      const plan = restoreInferTaskRunAdmission({control, preparedProgram: prepared, restored, requestIdentity: requested,
        serializationGraph: inferSelections.get(prepared)?.serializationGraph});
      return {kind: 'ready', prepared, plan} as const;
    }
    type EffectResumeOriginal = Readonly<{
      request: unknown; definition: unknown; intent: RetainEffectInputArgs[1];
      materials: Readonly<{materials_cid: string; materials_wire: string; submission_reference: string}>;
      result_policy: unknown;
    }>;
    function selectCombinedEffectTarget(facts: Pick<TargetReadFacts, 'prepared' | 'compilation'>) {
      const updateTargetSelections = updateTargetOriginals?.selectionsOf(facts.prepared);
      const selected = selectedInstalledEffect({...facts, updateTargetSelections});
      return {selected, updateTargetSelections};
    }
    function combinedEffectTargetReads(target: ReturnType<typeof selectCombinedEffectTarget>,
        facts: Pick<TargetReadFacts, 'prepared' | 'compilation' | 'runDefinition'>,
        ref: WireRunRef, submission: unknown, signal: AbortSignal | undefined, assertCurrent: () => undefined,
        firstTargetAuthorization: NonNullable<TargetReadOptions['firstTargetAuthorization']>, allowDefer: boolean,
        retainedApprovals?: TargetReadOptions['retainedApprovals']) {
      const {selected, updateTargetSelections} = target;
      if (selected?.targetReadInventory === undefined) return undefined;
      const targetCurrent = () => {
        signal?.throwIfAborted();
        assertCurrent();
        if (updateTargetSelections !== undefined) selectedInstalledEffect({...facts, updateTargetSelections});
        return undefined;
      };
      targetCurrent();
      return effectTargetReadContinuation({
        runId: control.runDefinitionRunId(facts.runDefinition), runDefinitionCid: ref.runDefinitionCid,
        unitId: moon.clientProgramEffectCompilationUnitId(facts.compilation),
        declaredResults: moon.clientProgramEffectCompilationResultNames(facts.compilation),
        submission, principalId: local.principal, signal,
        inventory: selected.targetReadInventory({...facts, ref, moon, updateTargetSelections,
          ...(updateTargetSelections === undefined ? {} : {assertUpdateSelectionCurrent: targetCurrent})}),
        effectTargetAuthority: installedEffect?.effects === undefined ? undefined : selected.targetReadAuthorization,
        assertCurrent: targetCurrent, assertOriginalCurrent: targetCurrent, firstTargetAuthorization, allowDefer, retainedApprovals,
      });
    }
    const borrowEffectContentStore = async () => {
      const store = await prepareEffectPrivateEvidence();
      return {...local.publisher.view, ...await store.capturedContent(), ...await store.effectCapture()};
    };
    const prepareEffectContentStore = () =>
      effectExecutionRuntime.clientBorrowNodeEffectContentStore(effectExecution!, borrowEffectContentStore);
    async function prepareCombinedEffectContentDefinition(facts: Parameters<EffectDefinitionPreparation>[0]) {
      const store = await prepareEffectContentStore();
      return prepareManagedEffectDefinition(facts, retainCleanup => installedContent().prepareEffectFamily({
        facts, store, principalId: local.principal, retainCleanup,
      }));
    }
    type RestoreDefinition = ReturnType<typeof control.describeNodeAdmittedRunDefinition> &
      Parameters<EffectDefinitionPreparation>[0]['runDefinition'];
    type RestoredApprovedEffect = ReturnType<typeof updateTargetOriginals.restoreEffectMaterials> &
      ReturnType<NonNullable<typeof effectCompiler>['restoreQueryTime']> & Readonly<{
        managed: EffectPlanRun; identity: unknown; runDefinition: RestoreDefinition;
        originalSubmittedIntent: Readonly<{intent: EffectResumeOriginal['intent']; referenceWire: string; assertCurrent(): undefined}>;
        resultPolicyOriginal: ReturnType<EffectResultPolicy>; publicationCapacity: LiveEffectMaterials['publicationCapacity'];
        priorModelPreparation?: object;
      }>;
    type EffectResumePreparationPorts = Readonly<{
      live_runs(): IterableIterator<LiveComputeRun> | undefined;
      runtime: object;
      check_live(run: EffectPlanRun): EffectPlanRun;
      has_live(run: EffectPlanRun): boolean;
      read_live_material(prepared: object): LiveEffectMaterials | undefined;
      describe_definition(definition: unknown): RestoreDefinition;
      assert_current(): void;
      assert_not_aborted(): void;
      compiler_available: boolean;
      retain_input(request: object): RequestInputRetention;
      prepare(request: object): Promise<object>;
      bind_source_request(request: object, prepared: object): void;
      assert_submitted_intent(prepared: object): void;
      prepared_kind(prepared: object): string;
      infer_occurrences(prepared: object): readonly unknown[];
      prepare_one_infer(prepared: object, occurrence: unknown): void;
      prepare_multiple_infers(prepared: object, occurrences: readonly unknown[]): void;
      acquisition_count(prepared: object): number;
      has_model_selection(prepared: object): boolean;
      serialization_count(prepared: object): number;
      compile(prepared: object, policy: ReturnType<EffectResultPolicy>): unknown;
      restore_materials(prepared: object, compilation: unknown, definition: RestoreDefinition):
        ReturnType<typeof updateTargetOriginals.restoreEffectMaterials>;
      query_time_required(prepared: object): boolean;
      restore_query_time(prepared: object, allowed: unknown, definition: unknown, identity: unknown):
        ReturnType<NonNullable<typeof effectCompiler>['restoreQueryTime']>;
      adopt_model_compilation(allowed: unknown, definition: RestoreDefinition, policy: ReturnType<EffectResultPolicy>): unknown;
      prepare_definition(facts: Parameters<EffectDefinitionPreparation>[0]): Promise<ReturnType<typeof prepareManagedEffectDefinition>>;
      prepare_content_definition(facts: Parameters<EffectDefinitionPreparation>[0]): ReturnType<typeof prepareCombinedEffectContentDefinition>;
      retain_material(prepared: object, cid: string, materials: object, capacity: LiveEffectMaterials['publicationCapacity']): void;
      read_prepared(prepared: object, identity: object): EffectPlanRun;
    }>;
    const effectRestoreRuntime = moon as {
      clientOwnNodeEffectRestoration(): object;
      clientRetireNodeEffectPreparation(custody: object | undefined, begin: (prepared: object) => () => void): void;
      clientRestoreNodeApprovedEffect(original: EffectResumeOriginal, mode: 'approved' | 'fixed-model-input' | 'recorded',
        catalog: boolean, signal: AbortSignal | undefined, custody: object | undefined,
        ports: EffectResumePreparationPorts): Promise<RestoredApprovedEffect>;
    };
    const beginEffectPreparationRetirement = (prepared: object) =>
      preparation.retireManagedComputeRun(prepared) ?? (() => {});
    async function restoreApprovedEffect(original: EffectResumeOriginal, assertCurrent: () => undefined,
        signal: AbortSignal | undefined, mode: 'approved' | 'fixed-model-input' | 'recorded' = 'approved',
        catalog = false, custody?: object): Promise<RestoredApprovedEffect> {
      return effectRestoreRuntime.clientRestoreNodeApprovedEffect(original, mode, catalog, signal, custody, {
        live_runs: () => preparation.effectResumeLiveRuns()?.values(),
        runtime: moon,
        check_live: run => preparation.effectManagedPlanRun(moon, run.prepared!, run.request as object),
        has_live: run => preparation.effectResumeLiveRuns()?.has(run) === true,
        read_live_material: prepared => effectExecutionRuntime.clientReadNodeEffectLiveMaterial(effectExecution!, prepared),
        describe_definition: definition => control.describeNodeAdmittedRunDefinition(definition) as RestoreDefinition,
        assert_current: assertCurrent,
        assert_not_aborted: () => signal?.throwIfAborted(),
        compiler_available: effectCompiler !== undefined,
        retain_input: request => preparation.retainEffectRequestInput(moon, request, original.intent,
          undefined, original.materials.materials_wire),
        prepare: request => prepareSubmit(request as Parameters<typeof prepareSubmit>[0]) as Promise<object>,
        bind_source_request: (request, prepared) => preparation.bindSourceRequest(request, prepared),
        assert_submitted_intent: prepared => prepareSubmit.assertSubmittedIntent(prepared, original.intent),
        prepared_kind: prepared => prepareSubmit.kindOf(prepared),
        infer_occurrences: prepared => checked(moon.clientProgramEffectInferOccurrences(prepared)) as readonly unknown[],
        prepare_one_infer: (prepared, occurrence) => {prepareInferSelection(prepared, occurrence);},
        prepare_multiple_infers: (prepared, occurrences) => {prepareComposedInferSelection(prepared, occurrences);},
        acquisition_count: prepared => moon.clientProgramEffectAcquisitionCount(prepared),
        has_model_selection: prepared => inferSelections.has(prepared),
        serialization_count: prepared => moon.clientProgramEffectSerializationOccurrences(prepared).length,
        compile: (prepared, policy) => effectCompiler!.compile(prepared, () => policy),
        restore_materials: (prepared, compilation, definition) => updateTargetOriginals.restoreEffectMaterials(
          original.materials.materials_wire, definition, original.request, compilation, prepared),
        query_time_required: prepared => effectCompiler!.queryTimeRequired(prepared),
        restore_query_time: (prepared, allowed, definition, identity) =>
          effectCompiler!.restoreQueryTime(true, prepared, allowed, definition, identity),
        adopt_model_compilation: (allowed, definition, policy) =>
          control.adoptCheckedClientEffectInferRun(allowed, definition, policy, localContractLimits),
        prepare_definition: async facts => prepareManagedEffectDefinition(facts),
        prepare_content_definition: prepareCombinedEffectContentDefinition,
        retain_material: (prepared, cid, materials, publicationCapacity) =>
          effectExecutionRuntime.clientRetainNodeEffectLiveMaterial(effectExecution!, prepared, cid, materials, publicationCapacity),
        read_prepared: (prepared, identity) => preparation.effectManagedPlanRun(moon, prepared, identity),
      });
    }
    function prepareOrdinaryEffect(submission: NodeValuesSubmissionOriginal['request'],
        original: NodeValuesSubmissionOriginal, authorizationContextCid: string) {
      return effectExecutionRuntime.clientPrepareOrdinaryNodeEffect(effectExecution!, submission.preparedProgram, original.maxRecords, {
        compiler_available: effectCompiler !== undefined,
        current: () => currentSubmission(submission),
        compatible: prepared => moon.clientSubmittedIntentEffectCompatible(original.intent, prepared),
        assert_owned: prepared => prepareSubmit.assertOwned(prepared),
        prepare_model: prepareEffectInferSelection,
        request_identity: prepared => moon.clientProgramEffectRequestIdentity(prepared,
          scope.authorityScopeCid, submission.requestId, moon.clientProgramSourceFreeInputIntentCid()),
        clock: Date.now,
        issue: (prepared, identity, createdAt, expiresAt) => effectCompiler!.issue(prepared, scope.namespaceId, identity, {
          createdAt, expiresAt, executionContextCid: authorizationContextCid, hostPolicyCid: authorizationContextCid,
        }, effectCompiler!.queryTimeRequired(prepared), () => effectCompiler!.compile(prepared)),
        has_model: prepared => inferSelections.has(prepared),
        adopt_model: ({allowed, runDefinition, resultPolicyOriginal}) =>
          control.adoptCheckedClientEffectInferRun(allowed, runDefinition, resultPolicyOriginal, localContractLimits),
        issue_materials: ({prepared, allowed, definition, identity}) =>
          preparation.issueManagedEffectJournalMaterials(moon, prepared, allowed, definition, identity),
        has_content: prepared => moon.clientProgramEffectSerializationOccurrences(prepared).length !== 0,
        prepare_definition: async facts => prepareManagedEffectDefinition(facts),
        prepare_content_definition: prepareCombinedEffectContentDefinition,
        read_managed: (prepared, identity) => preparation.effectManagedPlanRun(moon, prepared, identity),
        fund_candidate: () => {
          const {fund} = requireSubmissionWork(submission);
          return (held, scratch) => fund.construction(held + scratch);
        },
        start_current: ({allowed, definition}, at) => moon.clientProgramEffectRunStartCurrent(allowed, definition, at),
      });
    }
    function prepareCombinedModelSelection(prepared: object, acquisitionCount: number) {
      const occurrences = checked(moon.clientProgramComposedInferOccurrences(prepared)) as readonly unknown[];
      if (occurrences.length === 0) return undefined;
      const coordinates = preparation.managedModelSourceCoordinates(moon, prepared);
      if (coordinates !== undefined && coordinates.length !== acquisitionCount) {
        throw clientOperationError('InstalledSourcePreparationMismatch');
      }
      if (occurrences.length === 1) prepareInferSelection(prepared, occurrences[0], true, coordinates);
      else prepareComposedInferSelection(prepared, occurrences, coordinates);
      const selection = inferSelections.get(prepared);
      if (selection === undefined) {
        throw clientOperationError('InstalledModelOperationalAdmissionUnavailable');
      }
      if (selection.egressFailure !== undefined) {
        throw clientOperationError('ClientProgramUnsupported', selection.egressFailure);
      }
      return selection;
    }
    function recordUnstartedRunRefusal(submission: object,
        ref: WireRunRef, record: (fund: ReturnType<typeof bindNodeJournalReadFunding>) => unknown) {
      const {principalId, connection} = requireSubmissionWork(submission).request;
      const work = Object.freeze({principalId, connection, ref});
      workspace.begin(work);
      let failure: unknown;
      try {checked(record(bindNodeJournalReadFunding(workspace, work)));}
      catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(work, failure);}
    }
    const submit = installOrdinaryValuesRunSubmission({journal: local.journal, moon, control,
      publisher: local.publisher.view, publicationOwner: local.publisher.owner, namespaceId: scope.namespaceId,
      allowPreworkCancellation: checkpointProfile === 'combined-signed' ? true : undefined,
      debugProfile(submission, intent) {
        if (moon.clientSubmittedIntentRequestsDebug(intent) !== true) return undefined;
        if (!combinedDebugEnabled) throw clientOperationError('ClientExecutionProfileUnsupported');
        const account = currentAccount();
        const current = () => hostConnection(submission) && currentAccount() === account;
        if (!current() || readAuthorization.debugEntryImmediate(submission, debugEntryRealization) !== true || !current()) {
          throw clientOperationError('ClientConnectionDenied');
        }
        return {profile: sourceFreeDebugProfile, current};
      },
      observeAdmission: observation === undefined ? undefined : (ref, requestId) => {
        observation.accepted({ref, inserted: true}, requestId);
        observation.emit('run', 'definition_admitted', {ref, revision: 0});
      },
      withModelEvidenceKey, withCheckpointEvidenceKey,
      fundModelEvidence: (prepared, bytes) => requireSubmissionWork(prepared.request).fund.construction(bytes),
      withCapturedInputScratch: (prepared, use) => workspace.withCaptureScratch(
        requireSubmissionWork(prepared.request).request,
        reserve => use(bytes => bytes > 0n && bytes <= 2147483647n && reserve(Number(bytes)))),
      ...(captureFiles === undefined || captureStorage === undefined ? {} : {
        bindSourceCaptures(prepared, original, ref, claim, assertSameOwner) {
          return bindSourceCapturesForRun(ref, {...original, current: prepared.current,
            fundBody: bytes => prepared.fundBody(encodeJournalWord64(bytes, 'i64')),
            fundRun: prepared.fundRun}, assertSameOwner, claim);
        },
      }),
      bindModelJournal(prepared, {compiled, request, definition, publication},
          {preparedCallSet, boundScope, scope: modelScope, review}) {
        const fundBody = (bytes: bigint) => prepared.fundBody(encodeJournalWord64(bytes, 'i64'));
        const fundEvidence = (bytes: bigint) => requireSubmissionWork(prepared.request).fund.construction(bytes);
        const ports = bindNodeModelContinuationCalls(moon, local.journal, {compiled, request, definition,
          current: prepared.current, fundBody,
          fundRun: prepared.fundRun, fundEntry: bytes => prepared.fundEncode(bytes, 12, 2),
          maxScopeBytes: BigInt(MAX_MODEL_INPUT_BYTES),
        }, preparedCallSet, publication, modelScope.identity, withModelEvidenceKey,
        fundEvidence,
        bytes => prepared.fundEncode(bytes, 48, 4), undefined, undefined,
        withModelResourceCutEvidence, publicationEvidence, true);
        if (checkpointSigning === undefined) return ports;
        return control.withCheckpointReview(review, admitted => ({...ports,
          modelWaitingCheckpoint: bindNodeModelWaitingCheckpoint(moon, local.journal,
            {compiled, request, definition, scope: boundScope, review: admitted as object,
              current: prepared.current, fundBody, fundRun: prepared.fundRun, fundNested: prepared.fundEncode,
              fundEvidence}, withCheckpointEvidenceKey, now, () => scheduleModelRecovery(Date.parse(now())))}));
      },
      now, observePublication() {
        throw clientOperationError('ClientNodeValuesPublicationOriginalUnavailable');
      },
      prepare(submission, installedValuesPolicy, original, retained) {
        const retainedDefinitionWire = retained?.definitionWire;
        if (typeof submission.preparedProgram !== 'object' || submission.preparedProgram === null ||
            !(originalSourceAdmission ? hostConnection(submission) : currentSubmission(submission))) {
          throw clientOperationError('ClientNodeValuesSubmissionOriginalUnavailable');
        }
        const prepared = submission.preparedProgram;
        prepareSubmit.assertOwned(prepared);
        submissionRuntime.clientNodeSubmissionWorkSelectValuesAdmission(requireSubmissionProgress(submission),
          local.policy.original, prepared, original.intent, retained !== undefined, !originalSourceAdmission);
        const acquisitionCount = moon.clientProgramAcquisitionCount(prepared);
        const requested = moon.clientProgramRequestIdentity(prepared, scope.authorityScopeCid, submission.requestId,
          acquisitionCount === 0 ? moon.clientProgramSourceFreeInputIntentCid() : moon.clientSubmittedIntentCid(original.intent));
        if (requested === undefined) throw clientOperationError('ClientProgramNeedsInputs');
        async function prepareInputSources(retainOriginals = originalSourceAdmission, keyedAcquisition?: unknown) {
          if (acquisitionCount !== 0 && acquisitionCount !== 1 && acquisitionCount !== 2) {
            throw clientOperationError('InstalledSourcePreparationMismatch');
          }
          const coordinates = inferSelections.get(prepared)?.sourceCoordinates;
          const prepareSource = (index: number) => {
            const position = coordinates?.[index];
            const occurrence = position === undefined ? directSourceOccurrence(prepared, index)
              : {stage: position[0], input: position[1], task: position[2]};
            return prepareInstalledAcquisition({
              preparedProgram: prepared, requestIdentity: requested,
              occurrence,
              // Replay already owns an immutable admission. Execution still
              // checks the current Source read grant before acquisition.
              ...sequences, requireImmediateReadAuthorization: retained === undefined,
              requireSourceReadBeforeAdmission: signedSource && retained === undefined,
              decisionAccess: installedDecider === undefined || retained !== undefined ? undefined
                : (access, sourceRef) => sourceDecisionAccess(submission, requested, occurrence, access, sourceRef),
            }, diagnostic);
          };
          if (keyedAcquisition !== undefined && retainOriginals) {
            const coordinates = runtimeUnboxedReferenceOption(moon.clientProgramKeyedAcquisitionInputCoordinates(keyedAcquisition));
            const facts = checked(moon.clientProgramKeyedAcquisitionSourceEvidenceFacts(keyedAcquisition));
            if (!Array.isArray(coordinates) || !Array.isArray(facts)) {
              throw clientOperationError('InstalledKeyedSourceAdmissionInventoryUnavailable');
            }
            const adapter = installedSourceFor(sourceProfile, facts[0]);
            const binding = adapter.connectorBindings[0];
            if (adapter.prepareKeyed === undefined || binding === undefined) {
              throw clientOperationError('InstalledKeyedSourceAdmissionInventoryUnavailable');
            }
            const direct = await prepareSource(0);
            const occurrence = {stage: coordinates[0], input: coordinates[1], task: direct.occurrence.task};
            try {
              const {prepared: lookup} = await adapter.prepareKeyed({preparedProgram: prepared,
                keyedAcquisition, requestIdentity: requested, sourceAccess: adapter.sourceAccess});
              if (lookup === undefined) throw clientOperationError('InstalledKeyedSourceAdmissionInventoryUnavailable');
              const installationBinding = {connectorId: binding.connectorId, bindingCid: binding.bindingCid,
                connectorRegistration: adapter.connectorRegistration, connectorRevision: adapter.connectorRevision};
              return {preparedSource: direct.prepared, preparedSourceAccess: direct.sourceAccess,
                keyedSource: {acquisition: keyedAcquisition, prepared: lookup, occurrence, requestIdentity: requested},
                sourceOriginals: () => captureOrdinarySourceOriginals([direct], evidenceCid,
                  {occurrence, prepared: lookup, installationBinding})};
            } catch (cause) {
              try { direct.adapter.retirePreparedSource?.(direct.prepared); }
              catch (retirementFailure) {
                diagnostic('source_preparation_retirement_failed', {stage: 'member_preparation', cause: retirementFailure});
              }
              throw cause;
            }
          }
          return prepareConfiguredSourceInputs(acquisitionCount, prepareSource,
            retainOriginals ? evidenceCid : undefined, diagnostic);
        }
        if (runValuesInfer !== undefined) {
          const selection = prepareCombinedModelSelection(prepared, acquisitionCount);
          if (selection !== undefined) {
            const keyedAcquisition = checked(moon.clientProgramSelectSingleKeyedAcquisition(prepared));
            const input = {preparedProgram: prepared, requestId: submission.requestId};
            // The pending admission still owns this prepared Program. The
            // running Model reserves these immutable bounds on its Run Ledger.
            const capacity = preparation.modelPublicationCapacity(prepared);
            const managedRun = selection.localMock === true && selection.components === undefined
              ? prepareInstalledMockInferRun(input, requested, selection, () => capacity)
              : prepareModel(input, requested, selection, () => capacity).managed?.value;
            const plan = earlyMockInferPlans.get(prepared)?.plan;
            if (plan === undefined || typeof plan.originalInferRun !== 'object' || plan.originalInferRun === null ||
                typeof managedRun !== 'object' || managedRun === null) {
              throw clientOperationError('InstalledModelOperationalAdmissionUnavailable');
            }
            return {plan: plan as typeof plan & {originalInferRun: object}, requested, managedRun, model: true,
              keyedContentAcquisition: keyedAcquisition,
              async prepareSources() {
                await prepareMockModelInputs(selection);
                return prepareInputSources(originalSourceAdmission, keyedAcquisition);
              }};
          }
        }
        if (moon.clientProgramSerializationOccurrences(prepared).length !== 0) {
          const keyedAcquisition = checked(moon.clientProgramSelectSingleKeyedAcquisition(prepared));
          const admitted = serializationTaskRunAdmission({moon, control, preparedProgram: prepared, requestIdentity: requested,
            ...scope, now, resultDataPolicy: installedResultDataPolicy,
            publicationOriginal: preparation.managedComputePublicationOriginal(moon, prepared),
            prepareSerializationGraph: (selected, component) =>
              preparation.prepareManagedContentGraph(moon, prepared, selected, component),
            compileSerialization: graph => keyedAcquisition === undefined
              ? preparation.prepareManagedContentCompilation(moon, prepared, graph)
              : installedContent().prepareManagedKeyedCompilation({preparedProgram: prepared, request: requested,
                serializationGraph: graph as KeyedContentArgs[2], keyedAcquisition}),
          });
          const managed = keyedAcquisition !== undefined
            ? installedContent().prepareManagedKeyedRun({preparedProgram: prepared, plan: admitted as ContentPlan,
              request: requested, keyedAcquisition})
            : installedContent().prepareRun({
            preparedProgram: prepared, plan: admitted as ContentPlan, request: requested,
            ordinarySource: acquisitionCount > 0,
            fundJournal: acquisitionCount === 0 ? undefined : (_purpose, bytes, nodes, depth) =>
              original.fundEncode(bytes, nodes, depth),
          });
          if (managed?.value == null) throw clientOperationError('InstalledContentRunPreparationUnavailable');
          const journalMaterial = keyedAcquisition === undefined ? managed.journalMaterial :
            control.withNodeCapturedTaskJournalOriginals(admitted.compiled, admitted.runDefinition,
              (compiled, definition) => checked(moon.clientProgramIssueInstalledKeyedSerializationJournalMaterials(
                managed.value, prepared, requested, compiled, definition, original.current,
                (_purpose: string, bytes: number, nodes: number, depth: number) =>
                  original.fundEncode(bytes, nodes, depth))) as object, 'serialization');
          return {plan: admitted, requested, managedRun: managed.value, terminal: true as const,
            journalMaterial, keyedContentAcquisition: keyedAcquisition,
            prepareSources: acquisitionCount === 0 ? undefined : () => prepareInputSources(originalSourceAdmission, keyedAcquisition)};
        }
        if (acquisitionCount > 0) {
          if (acquisitionCount > 2) throw clientOperationError('ClientProgramUnsupported');
          let retained: Parameters<typeof acquiredTaskRunAdmission>[0]['invocationOriginal'];
          let captured: Readonly<{plan: ReturnType<typeof acquiredTaskRunAdmission>;
            capturedTask: Readonly<{original: object; compilation: object; logicalPlanOriginal?: object}>}> | undefined;
          const prepareSourceRun = captureInstalledManagedRunRoute({sourceProfile, preparation, moon,
            prepareInvocation: (preparedProgram, requestIdentity, compilationOriginal, retainedInvocation) => {
              const invocation = prepareTimedClientInvocation({control, preparedProgram, requestIdentity, compilationOriginal,
                kind: 'tasks', ...scope, now, retainedInvocation, retainedDefinitionWire});
              retained = invocation.retained as NonNullable<typeof retained>;
              return invocation;
            }});
          const managedRun = prepareSourceRun({preparedProgram: prepared, requestIdentity: requested,
            acquisitionCount, serializationCount: 0, captureJournal(compilationOriginal, issue) {
              const plan = acquiredTaskRunAdmission({control, preparedProgram: prepared,
                requestIdentity: requested, ...scope, now, compilationOriginal, invocationOriginal: retained, retainedDefinitionWire});
              const material = control.withNodeCapturedTaskJournalOriginals(plan.compiled, plan.runDefinition, (compiled, definition) => {
                const selected = checked(issue(compiled, definition,
                  (_purpose, bytes, nodes, depth) => original.fundEncode(bytes, nodes, depth)));
                return typeof selected === 'object' && selected !== null ? selected : undefined;
              });
              if (material === undefined) return false;
              captured = {plan, capturedTask: {original: material, compilation: compilationOriginal,
                logicalPlanOriginal: sourceFreePlanOriginal(plan)}};
              return true;
            }});
          if (typeof managedRun !== 'object' || managedRun === null || captured === undefined) {
            throw clientOperationError('NodeManagedRunAdmissionUnavailable');
          }
          const plan = Object.freeze({...captured.plan,
            publicationPreparation: preparation.managedComputePublicationPreparation(moon, prepared),
            authoringContextOriginal: preparation.managedComputePublicationOriginal(moon, prepared)?.authoringContext,
          });
          return {...captured, plan, requested, managedRun,
            prepareSources: () => prepareInputSources(retainsOrdinarySource)};
        }
        const kind = moon.clientProgramRequiresTaskCompilation(prepared) ? 'tasks' : 'values';
        const managedRun = preparation.prepareManagedComputeRun(moon, prepared, requested, undefined,
          (preparedProgram, requestIdentity, compilationOriginal, retainedInvocation) =>
            prepareTimedClientInvocation({control, preparedProgram, requestIdentity, compilationOriginal,
              kind, ...scope, now, retainedInvocation, retainedDefinitionWire}));
        const compilation = preparation.managedComputeCompilationOriginal(moon, prepared);
        if (managedRun == null || compilation == null) throw clientOperationError('NodeManagedRunAdmissionUnavailable');
        const planForCompilation = kind === 'tasks' ? sourceFreeTaskPlan : sourceFreeValuesPlan;
        const retainedOriginalRetention = retained?.valuesRetention === undefined ? undefined :
          control.describeNodeSavedValuesRetention(retained.valuesRetention);
        const plan = planForCompilation({moon, control, preparedProgram: prepared, installedValuesPolicy,
          retainedDefinitionWire, retainedOriginalRetention,
          requestIdentity: requested, ...scope, storeAuthorityCid: authorityCid(), now, compilationOriginal: compilation,
          publicationOriginal: preparation.managedComputePublicationOriginal(moon, prepared),
          publicationPreparation: preparation.managedComputePublicationPreparation(moon, prepared),
          invocationOriginal: preparation.managedComputeInvocationOriginal(moon, prepared),
          originalExplanationPreparation: preparation.managedComputeExplanationPreparation(moon, prepared)});
        return {plan, requested, managedRun, compilation};
      },
      ...(originalSourceAdmission ? {authorizeAdmission(submission) {
        if (!currentSubmission(submission)) throw clientOperationError('ACTQL_E_ACCOUNT_DENIED');
      }} : {}),
      authorizeStart(submission) {return currentSubmission(submission);},
      stopFacts(_ref, failureObserved, submission) {
        return {cancellationRequested: false, modelFenceRequired: false, modelFenced: false,
          unresolvedModelCalls: false, unresolvedEffects: false, failureObserved,
          reconciliationRequired: submissionRuntime.clientNodeSubmissionWorkPublicationRefused(
            requireSubmissionProgress(submission))};
      },
      failPreDispatch(submission, {ref, dispatch: reserved}, current, policy, at = now()) {
        recordUnstartedRunRefusal(submission, ref, fund =>
          moon.clientRecordNodeRunPreDispatchRefusal(local.journal.scopedFacts, reserved,
            ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, policy.original, at, current,
            fund.body, fund.submission, fund.run, fund.construction, fund.nested));
      },
      async failEffectDispatchBarrier(submission, {ref, pending}, current, policy) {
        const progress = requireSubmissionProgress(submission);
        const original = submissionRuntime.clientNodeSubmissionWorkPorts(progress);
        await original.returned;
        submissionRuntime.clientNodeSubmissionWorkRelease(progress, closeSubmissionFunding);
        recordUnstartedRunRefusal(submission, ref, fund =>
          moon.clientRecordNodeEffectDispatchBarrierRefusal(local.journal.scopedFacts, pending,
            ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, policy.original, now(), current,
            fund.body, fund.submission, fund.run, fund.construction, fund.nested));
      },
      async settle(submission, stopped) {
        const progress = requireSubmissionProgress(submission);
        const original = submissionRuntime.clientNodeSubmissionWorkPorts(progress);
        await original.returned;
        // Publication and outer Ready have finished using the submission workspace.
        // Cleanup may retry this observation after the submission has returned.
        submissionRuntime.clientNodeSubmissionWorkRelease(progress, closeSubmissionFunding);
        const {principalId, connection} = original.request;
        await observeRun(Object.freeze({principalId, connection, ref: stopped.ref}), stopped);
      },
      start(submission, requested, admission, held) {
        const progress = requireSubmissionProgress(submission!);
        if (held?.managedRun !== undefined && observation?.canMeasureResources()) {
          try {preparation.bindManagedComputeRunObservation(submission!.preparedProgram as object, admission!.ref);}
          catch {observation.noteLoss();}
        }
        const started = dispatch.start(submission, requested, admission, held);
        submissionRuntime.clientNodeSubmissionWorkTrack(progress, dispatch.operation(admission!.ref));
        return started;
      },
      track(submission, ref, options) {
        const progress = requireSubmissionProgress(submission);
        submissionRuntime.clientNodeSubmissionWorkTrack(progress, dispatch.track(ref, options));
      },
      completePublication(submission, accepted, funds, retainedPublication) {
        let publisher: Readonly<{confirmCommittedOriginal(ref: WireRunRef): string | undefined}> | undefined;
        const requireCurrent = () => {
          if (funds.current() !== true) throw clientOperationError('ClientNodeValuesPublicationOriginalUnavailable');
          return undefined;
        };
        const acceptedPublication = retainedPublication ?? (accepted === undefined ? undefined : publication.accepted(accepted));
        if (acceptedPublication === undefined) throw clientOperationError('ClientNodeValuesPublicationOriginalUnavailable');
        const publisherOptions = {
          accepted: acceptedPublication, control, now,
          principal: local.principal, connection: local.connection,
          current: funds.current,
          publicationAccount: {
            check: () => submissionRuntime.clientNodeSubmissionWorkPublicationAccountCurrent(
              requireSubmissionProgress(submission), observeSubmitAccount),
            refusedBeforeCommit: () => submissionRuntime.clientNodeSubmissionWorkPublicationRefused(
              requireSubmissionProgress(submission)),
          },
          authorize: (facts: Readonly<{namespaceId: string; authorityScopeCid: string}>) =>
            facts.namespaceId === scope.namespaceId && facts.authorityScopeCid === scope.authorityScopeCid,
          retainPublisher(original: NonNullable<typeof publisher>) {publisher = original;},
        };
        const bindStorage = () => local.publisher.bindPayloadStorage(moon, requireCurrent,
          bytes => funds.fundBody(encodeJournalWord64(bytes, 'i64')));
        const completePlanned: CompleteNodeValuesPublication = async (plan, execution, signal) => {
          const publicationPreflight = prepareCompletedEffectFreeRunPublication({
            store: local.publisher.view, control, plan,
            publicationInventory: {...execution.publicationInventory,
              programDefinitionCid: moon.clientProgramDefinitionCid(submission.preparedProgram)},
          });
          return publication.publishCompleted({
            ...publisherOptions, execution: {...execution, publicationPreflight},
            resource: undefined, signal, resultSource: original => original, bindStorage: bindStorage(),
          });
        };
        return {
          complete: (execution, resource, signal) => publication.publishCompleted({
            ...publisherOptions, execution, resource, signal, bindStorage: bindStorage(),
            resultSource: host => ({host}),
          }),
          completeModelPublication: completePlanned,
          runTerminalContent: accepted === undefined ? undefined : ({preparedProgram, plan, acquiredContent, ...dispatch}) => installedContent()({
            ...dispatch, preparedProgram: preparedProgram as Parameters<ReturnType<typeof installNodeContentRun>>[0]['preparedProgram'],
            plan: plan as ContentPlan,
            acquiredContent: acquiredContent as Parameters<ReturnType<typeof installNodeContentRun>>[0]['acquiredContent'],
            canonical: {
              retention: borrowNodeContentFirstWriteRetention(accepted, plan),
              view: local.publisher.view,
              storage: local.publisher.generatedContentStorage,
              complete: completePlanned,
              confirm: ref => publisher?.confirmCommittedOriginal(ref),
            },
          }),
          observe: ref => publisher?.confirmCommittedOriginal(ref) !== undefined,
        };
      },
    });
    function submissionScope(request: HostConnectionInput) {
      if (installedDecider !== undefined || modelPreparationBeforeWrite) return authorizedScope(request);
      // Source diagnostics use the original authenticated preparation scope.
      // The Account write still runs before Run admission and physical start.
      if (configuredSourceOnly || ordinaryProjectSource) return authorizedScope(request);
      if (checkpointProfile !== 'combined-model' && checkpointProfile !== 'combined-signed') {
        return currentSubmission(request) ? scope : undefined;
      }
      if (!hostConnection(request)) return undefined;
      if (!('attemptRef' in requireSubmissionWork(request).request)) return scope;
      if (submissionRuntime.clientNodeSubmissionWorkValuesAdmitted(requireSubmissionProgress(request))) return scope;
      const projectPreparation = checkpointProfile === 'combined-model'
        ? moon.clientProjectNodeLocalModelPreparation : moon.clientProjectNodeLocalSignedPreparation;
      const access = projectPreparation(
        local.policy.original, currentAccount(), sourceProfile?.realizationKey ?? REALIZATION_KEY);
      if (runtimeIsError(access)) {
        const code = runtimeField(access, 0);
        if (typeof code === 'string') {
          return {...scope, preparationProblem: {code, classification: 'operation_failed'} as const};
        }
        return undefined;
      }
      return runtimeField(access, 0) === true ? scope : undefined;
    }
    const {check: combinedCheck, checkSource: combinedCheckSource} = checkForConnection(hostConnection, localAuthorization, observation);
    const runRequestRuntime = moon as unknown as Readonly<{
      clientNodeRunRequestFlightsOpen(): object;
      clientNodeReplayRetainedRun<Original, Prepared>(flights: object, key: string, live: () => boolean,
        select: () => Original | undefined, prepare: () => Promise<Prepared>,
        start: (prepared: Prepared, original: Original) => Promise<void>): Promise<void>;
      clientNodeReconcileRecordedEffect(flights: object, key: string, reconcile: () => Promise<void>,
        register: (work: Promise<void>) => void): Promise<void>;
    }>;
    const runResumeFlights = runRequestRuntime.clientNodeRunRequestFlightsOpen();
    const submission = installNodeClientSubmission({moon, authorizedScope: submissionScope,
      validateBeforeFirstAdmission: !modelPreparationBeforeWrite ? undefined : prepared => {
        prepareSubmit.assertOwned(prepared);
        if (prepareSubmit.kindOf(prepared) !== 'effect_free') return undefined;
        const acquisitions = moon.clientProgramAcquisitionCount(prepared);
        try {
          prepareCombinedModelSelection(prepared, acquisitions);
        } catch (error) {
          if (!modelAdmission.clientValuesFirstModelRefusalIsDefinite(acquisitions,
            () => moon.clientProgramSerializationOccurrences(prepared).length !== 0,
            () => inferSelections.has(prepared), () => missingModelExecutionRefusals.delete(error as object))) throw error;
          return {code: 'ClientProgramUnsupported', classification: 'implementation_limit'};
        }
        return undefined;
      },
      async authorizePreparedSubmission(request, requestId, prepared, intent) {
        if (moon.clientSubmittedIntentRequestsDebug(intent) === true) {
          if (!combinedDebugEnabled) {
            return {code: 'ClientExecutionProfileUnsupported', classification: 'operation_failed'};
          }
          if (!supportsDebugEntry(prepared as object)) {
            return {code: 'ClientProgramUnsupported', classification: 'operation_failed'};
          }
        }
        if (installedDecider === undefined && !modelPreparationBeforeWrite) return;
        const work = requireSubmissionWork(request);
        const realization = sourceProfile?.realizationKey ?? REALIZATION_KEY;
        const siteKey = authorization?.siteKey ?? 'actql-remote-host';
        const original = prepareSubmit.kindOf(prepared as object) === 'effectful'
          ? moon.clientProgramEffectRequestIdentity(prepared, scope.authorityScopeCid, requestId,
            moon.clientProgramSourceFreeInputIntentCid())
          : moon.clientNodeDeciderRequest(prepared, scope.authorityScopeCid, requestId, intent);
        if (original === undefined) throw clientOperationError('ClientProgramNeedsInputs');
        const gate = await createLocalAuthorizationGate({...localAuthorization, ...installedDecider, principal});
        submissionRuntime.clientNodeSubmissionWorkRetainDecision(requireSubmissionProgress(request), gate.close);
        const subjectCid = checked(moon.clientNodeRunDeciderSubject(original, namespaceId, siteKey, realization)) as string;
        let decision: Awaited<ReturnType<typeof gate.authorize>>;
        try {
          decision = await gate.authorize('preparation', {connection: siteKey, resource: realization, operation: 'write'},
            {subjectCid, signal: work.request.signal, allowDeferral: false});
        } finally {
          // This scope decides once. Retain the original decision for live
          // Account checks without charging its completed cache for the Run.
          gate.releaseSettledDecisions();
        }
        if (decision.action !== 'dispatch') {
          const refusal = new ExecutionAuthorizationError(decision);
          return {code: refusal.runtimeCode ?? 'ACTQL_E_DELEGATION_UNAVAILABLE', classification: 'operation_failed'};
        }
        submissionRuntime.clientNodeSubmissionWorkPreparationCurrent(requireSubmissionProgress(request),
          () => {gate.assertAccountCurrent(decision);});
      },
      async authorizeReferencedScope(request) {
        const authorityScopeCid = request.submissionRef.epoch.authorityScopeCid;
        switch (scopeRuntime.clientNodeValuesReferenceSubmissionAction(
          installation.policy.original, authorityScopeCid, mode === 'local')) {
          case 'current': return undefined;
          case 'denied': return null;
          case 'retained': break;
        }
        const ref = Object.freeze({namespaceId, authorityScopeCid});
        return readConnection({...request, ref}) && await readAuthorization.run({
          principalId: request.principalId, indexKey: ref, purpose: 'inspect'}) === true ? ref : null;
      },
      authorizeRetainedRun: input => {
        const facts = Object.freeze({principalId: input.principalId, indexKey: input.ref});
        return readAuthorization.run(facts, facts);
      },
      prepareSubmit, bindOwnedRequest: bindSubmissionRequest, preparationCustody: localPreparationCustody,
      // A signed Host can disclose the original preparation failure before
      // the denied admission is recorded. The selector projection is Local.
      preparationObservation: checkpointProfile === 'combined-signed' ? {
        kind: mode === 'local' && sourceSelectorNamespace !== undefined ? 'local-selector' : 'original',
        observe: observeOriginalPreparationFailure(hostConnection, combinedCheckSource),
      } : undefined,
      ...(originalSourceAdmission || modelPreparationBeforeWrite ? {
        checkSubmissionInput: combinedCheck as NonNullable<SubmissionPort['checkSubmissionInput']>,
        observeOriginalPreparationFailure: observeOriginalPreparationFailure(hostConnection, combinedCheckSource),
      } : {}),
      ...(retainsOrdinarySource || installedDecider !== undefined ? {resumeRetainedRun(request, ref, prepare) {
          const replayCurrent = () => {
            current();
            local.publisher.authorityInScope();
            return hostConnection(request);
          };
          const select = () => {
            const {fund} = requireSubmissionWork(request);
            return local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
              if (policy === undefined) throw clientOperationError('ClientSubmissionUnresolvable');
              const {original: saved} = readSaved(ref, rows, replayCurrent, fund, policy);
              const runtime = moon as typeof moon & Readonly<{clientLocalSavedValuesResume(saved: object): object | undefined}>;
              const resume = runtime.clientLocalSavedValuesResume(saved);
              if (resume === undefined) return undefined;
              const definitionWire = runtimeField(resume, 0), valuesRetention = runtimeField(resume, 1);
              if (typeof definitionWire !== 'string' || (valuesRetention != null && typeof valuesRetention !== 'object')) {
                throw clientOperationError('ClientSubmissionUnresolvable');
              }
              return {saved, definitionWire, valuesRetention: valuesRetention ?? undefined};
            }));
          };
          return runRequestRuntime.clientNodeReplayRetainedRun(runResumeFlights, ref.runDefinitionCid,
            () => dispatch.live(ref), select, () => {
              // The exact saved Run selected above owns the accepted preparation.
              // Only explicit replay reaches this continuation.
              if (installedDecider !== undefined) {
                submissionRuntime.clientNodeSubmissionWorkPreparationCurrent(requireSubmissionProgress(request), () => {
                  if (!replayCurrent()) throw clientOperationError('ClientConnectionDenied');
                });
              }
              return prepare();
            }, (prepared, selected) => submit.resumeRetainedRun(prepared, ref, selected));
        },
      } : {}),
      ...(checkpointProfile !== 'combined-model' ? {} : {async verifyRetainedModelReplay(request, ref, prepare) {
        const {fund} = requireSubmissionWork(request);
        const runtime = moon as typeof moon & Readonly<{
          clientReadNodeModelReplayOriginal(rows: unknown, saved: object, storage: object, unavailable: () => never): unknown;
          clientCheckNodeModelReplayProviders(original: object, selected: readonly ModelProviderSelectionRow[],
            changed: () => never, unavailable: () => never): void;
        }>;
        const replayCurrent = () => {
          current();
          local.publisher.authorityInScope();
          return hostConnection(request);
        };
        const original = await withCheckpointEvidenceKey(evidence =>
          local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
            if (policy === undefined) throw clientOperationError('ClientSubmissionUnresolvable');
            const {original: saved} = readSaved(ref, rows, replayCurrent, fund, policy);
            const value = checked(runtime.clientReadNodeModelReplayOriginal(rows, saved,
              {...evidence, fund: fund.construction},
              () => rejectModelPlanReplay(ref, 'model_provider_selection_unavailable')));
            return runtimeUnboxedReferenceOption(value) as object | undefined;
          })));
        if (original === undefined) return;
        let prepared: object;
        try {
          prepared = await prepare();
          if (prepareSubmit.kindOf(prepared) === 'effectful') prepareEffectInferSelection(prepared);
          else selectModelReplayProgram(prepared);
        } catch (cause) {
          if (!isClientSubmitRejection((cause as ModelFault)?.code)) throw cause;
          rejectModelPlanReplay(ref, 'model_provider_selection_unavailable');
        }
        runtime.clientCheckNodeModelReplayProviders(original, modelProviderSelections(prepared),
          () => rejectModelPlanReplay(ref, 'model_provider_selection'),
          () => rejectModelPlanReplay(ref, 'model_provider_selection_unavailable'));
      }}),
      finishNamedPreparation: request => workspace.metadataFinish(requireSubmissionWork(request).request),
      submittedIntentOriginal: request => preparation.submittedIntentOriginal(request),
      async submit(request, original) {
        if (typeof request.preparedProgram !== 'object' || request.preparedProgram === null ||
            prepareSubmit.kindOf(request.preparedProgram) !== 'effectful') return submit(request, original);
        if (effectInstallation === undefined) throw clientOperationError('ClientProgramUnsupported');
        const config = authorization;
        if (config == null) {
          if (request.stopBefore === 'commit' && original.observeUnadmittedPreparationFailure !== undefined) {
            return original.observeUnadmittedPreparationFailure(clientOperationError('ClientProgramUnsupported'));
          }
          throw clientOperationError('InstalledEffectAuthorizationRequired');
        }
        const binding = await withCombinedEffectDecision(checkpointInstallation(config),
          checkpointSigning?.trusted, authority => authority.binding);
        let offered;
        try {
          offered = await prepareOrdinaryEffect(request, original, binding.authorizationContextCid);
          if (!offered.startCurrent(now())) throw clientOperationError('ClientEffectRunExpired');
        } catch (cause) {
          const refusal = (cause as ModelFault | undefined)?.code === 'InstalledEffectSetOwnerMismatch'
            ? clientOperationError('ClientProgramUnsupported', cause)
            : cause;
          if (original.observeUnadmittedPreparationFailure !== undefined) {
            return original.observeUnadmittedPreparationFailure(refusal);
          }
          throw refusal;
        }
        const requestIdentity = {principalId: request.principalId, connection: request.connection};
        const {requestId, kind, input, parameters} = request;
        const originalSubmission = JSON.parse(canonicalValueJson({requestId, ...requestIdentity, kind, input, parameters,
          ...(request.submission === undefined ? {} : {submission: request.submission})}, {dataKeys: true}));
        const assertCurrent = () => {
          if (!original.current()) throw clientOperationError('ClientNodeValuesSubmissionOriginalUnavailable');
          local.publisher.authorityInScope();
          return undefined;
        };
        return submit.effect(request, original, () => ({...offered,
          observePublication(ref) {
            // Dispatch cleanup may retry after the submission's workspace has closed.
            const work = Object.freeze({...requestIdentity, ref});
            workspace.begin(work);
            let failure: unknown;
            try {
              const fund = bindNodeJournalReadFunding(workspace, work);
              return publication.withStoredPublicationObservation(ref, original.current, fund,
                () => true, local.publisher.authorityInScope).stored.kind === 'found';
            } catch (cause) {failure = cause; throw cause;}
            finally {workspace.close(work, failure);}
          },
          run: flight => withCombinedEffectDecision(checkpointInstallation(config), checkpointSigning?.trusted,
            authority => {
              if (authority.binding.authorizationContextCid !== binding.authorizationContextCid ||
                  authority.binding.environmentBindingCid !== binding.environmentBindingCid) {
                throw clientOperationError('EffectTargetCheckpointConfigurationChanged');
              }
              const runtime = moon as typeof moon & {clientNodeEffectCaptureOriginal(claim: object): unknown};
              const captureOriginal = runtimeUnboxedReferenceOption(runtime.clientNodeEffectCaptureOriginal(flight.claim)) as object;
              const sourceCaptures = captureSources && moon.clientProgramEffectAcquisitionCount(offered.facts.prepared) > 0
                ? bindSourceCapturesForRun(flight.ref, {request: offered.requested, definition: offered.definition,
                  current: original.current, fundBody: bytes => original.fundBody(encodeJournalWord64(bytes, 'i64')),
                  fundRun: original.fundRun}, assertCurrent, flight.claim)
                : undefined;
              const work = requireSubmissionWork(request);
              return executeCombinedEffect({...offered, original, originalSubmission, captureOriginal, authority,
                config, connection: request.connection, assertCurrent, flight, sourceCaptures,
                direct: {claim: flight.claim, fund: work.fund,
                  withDispatchOriginal: write => workspace.withEffectDispatchOriginal(work.request, write)}});
            }),
        }));
      },
      values: {journal: local.journal, operation(request, selected) {
        const {fund, retainedRead} = requireSubmissionWork(request);
        return {namespaceId: selected.namespaceId, authorityScopeCid: selected.authorityScopeCid,
          ...local.journal.submissionLimits, observedAt: local.journal.observeSubmissionEpoch(),
          current: scopeRuntime.clientNodeValuesSubmissionCurrent(selected.retainedReference === true,
            () => readConnection({...request, ref: selected}),
            () => nodeSubmissionScopeCurrent(selected, submissionScope(request))),
          fundBody: words => fund.body(journalNonnegativeI64(words)), fundSubmission: fund.submission, fundRun: fund.run,
          fundEncode: fund.nested, retainedRead};
      }},
    });
    type EffectRunFlight = Parameters<ReturnType<Parameters<typeof submit.effect>[2]>['run']>[0] &
      Readonly<{observeCommitTimeout?(): void}>;
    type EffectRunFacts = Pick<PreparedOrdinaryEffect['facts'],
      'prepared' | 'compilation' | 'allowed' | 'definition' | 'identity' | 'runDefinition' |
      'queryTimePreparation' | 'queryTime' | 'resultPolicyOriginal'>;
    type ResumedEffectCheckpoint = Parameters<typeof submit.bindResumedEffectCheckpoint>[1];
    type DirectEffectStart = Readonly<{fund: ReturnType<typeof bindNodeJournalReadFunding>;
      withDispatchOriginal(write: Parameters<typeof workspace.withEffectDispatchOriginal>[1]): void}> &
      (Readonly<{claim: EffectRunFlight['claim']}> |
        Readonly<{resumed(): ResumedEffectCheckpoint; clock(): bigint; committed(): void}>);
    async function executeCombinedEffect({facts, managed, publicationCapacity, original, originalSubmission,
        captureOriginal, authority, config, connection, retainedApprovals, assertCurrent: assertOriginalCurrent, flight, resumedModel, direct, sourceCaptures,
        resumedSource, sourceReadJournal, sourceApprovalCurrent}: Readonly<{
      facts: EffectRunFacts; managed: PreparedOrdinaryEffect['managed'];
      publicationCapacity: PreparedOrdinaryEffect['publicationCapacity'];
      original: Pick<NodeValuesSubmissionOriginal, 'intent' | 'referenceWire' | 'current' | 'fundBody'>;
      originalSubmission: EffectComputationInput['submission']; captureOriginal: object;
      authority: Parameters<Parameters<typeof withCombinedEffectDecision>[2]>[0];
      config: NonNullable<typeof authorization>; connection: WireConnection;
      retainedApprovals?: TargetReadOptions['retainedApprovals']; assertCurrent(): undefined;
      flight: Omit<EffectRunFlight, 'claim'>;
      direct?: DirectEffectStart;
      resumedModel?: Pick<EffectComputationInput, 'existingModel' | 'modelClaim'>;
      sourceCaptures?: SourceContinuationOptions['sourceCaptures'];
      resumedSource?: SourceContinuationResume;
      sourceReadJournal?: Pick<EffectAuthorizationJournal, 'admitResume' | 'enterResumedDispatch'>;
      sourceApprovalCurrent?: SourceContinuationOptions['sourceApprovalCurrent'];
    }>) {
      const {ref, signal, cancellationRequested, persistCheckpoint, persistTargetCheckpoint, retainExecution,
        beginPhysicalWork, observePreEffectFailure, observeCommitTimeout, observeUncertainCancellation, selectModelJournal} = flight;
      const {binding, configurationCid} = authority;
      const assertDirectCurrent = (): undefined => {
        authority.assertCurrent();
        if (!original.current()) throw clientOperationError('ClientConnectionDenied');
      };
      type Capture = ReturnType<typeof publication.captureEffectResult>;
      type CapturePayload = Awaited<ReturnType<Capture['source']>>;
      type WaitingCapture = NonNullable<Parameters<typeof persistCheckpoint>[3]>;
      type PayloadRecord = Pick<CapturePayload, 'row' | 'prepared'> &
        Readonly<{point: Readonly<{namespace: string; key: string}>}>;
      const executionRuntime = moon as unknown as Readonly<{
        clientOwnNodeEffectRun(cid: string, original: () => void, direct: () => void): object;
        clientAssertNodeEffectRunCurrent(run: object): undefined;
        clientNodeEffectComputationRequirements(model: boolean, acquisitions: number, serialization: number):
          Readonly<{acquired: boolean; source_free_result_policy: boolean}>;
        clientNodeEffectRunStore(hasContent: boolean, open: typeof prepareEffectContentStore, base: object): Promise<object>;
        clientKeepNodeEffectResultCapture(run: object, capture: Capture): void;
        clientKeepNodeEffectPayload(run: object, payload: PayloadRecord):
          CapturePayload['prepared'];
        clientReadNodeEffectSourcePayload(run: object, loan: object, maxBytes: bigint): CapturePayload;
        clientRetainNodeEffectSourcePayload(run: object, loan: object, shared: string | undefined,
          original: () => object, seal: (capture: Capture) => Promise<CapturePayload>): Promise<void>;
        clientRetainNodeEffectDependency(run: object, seal: (capture: Capture) => Promise<CapturePayload>):
          Promise<CapturePayload['prepared']>;
        clientKeepNodeEffectWaitingCapture(run: object, claims: WaitingCapture['claims'],
          publish: WaitingCapture['publish'], maxBytes: number): void;
        clientOwnNodeEffectReview(): object;
        clientHoldNodeEffectReview(run: object, owner: object, cid: string, review: unknown, continuation: string): void;
        clientPersistNodeEffectReview<Review, Result>(run: object, owner: object, signed: boolean, withCapture: boolean,
          write: (continuation: string, review: Review, capture: WaitingCapture | undefined) => Promise<Result>): Promise<Result>;
        clientRetainNodeLocalFileEffectRun(installed: boolean, capture: object, retain: () => void): void;
        clientPublishNodeEffectCapture<Owner>(checkpoint: boolean, resumed: boolean, ports: Readonly<{
          fund(): boolean; prepare(): Promise<Owner>; commit(owner: Owner): Promise<EffectCaptureLocator>;
          abort(owner: Owner): Promise<unknown>; report_abort_failure(cause: unknown): void;
          observed_checkpoint: (() => Promise<unknown>) | undefined;
        }>): Promise<EffectCaptureLocator>;
        clientRunNodeEffectWithTarget<Target>(run: object, keepReconciliation: boolean,
          target: () => Promise<Target>, execute: (target: Target) => Promise<object | undefined>):
          Promise<Readonly<{checkpoint?: Readonly<{checkpointCid: string}>; status?: string}> | undefined>;
      }>;
      const effectRun = executionRuntime.clientOwnNodeEffectRun(ref.runDefinitionCid, assertOriginalCurrent, assertDirectCurrent);
      const assertCurrent = () => executionRuntime.clientAssertNodeEffectRunCurrent(effectRun);
      const authorities = [...(checkpointSigning?.trusted.values() ?? [])].map(({keyId, reviewerId}) => ({keyId, reviewerId}));
      const effectCheckpointLimits = checkpointLimits ?? installedCheckpointLimits(config);
      const requestIdentity = {principalId: local.principal, connection};
      const {prepared, compilation, allowed, definition, identity, queryTimePreparation, queryTime} = facts;
      const owner = checked(moon.clientProgramBindCompiledEffectRun(prepared, allowed, definition));
      executionRuntime.clientRetainNodeLocalFileEffectRun(localFileEffectInstallation !== undefined, captureOriginal,
        () => retainProjectEffectJournalRun(facts, assertCurrent));
      const selection = inferSelections.get(prepared);
      const acquisitions = moon.clientProgramEffectAcquisitionCount(prepared);
      const computation = executionRuntime.clientNodeEffectComputationRequirements(selection !== undefined,
        acquisitions, moon.clientProgramEffectSerializationOccurrences(prepared).length);
      const {validUntil} = control.runDefinitionLifetime(facts.runDefinition, ref.runDefinitionCid);
      const resultDataPolicy = computation.source_free_result_policy
        ? control.admitSourceFreeResultPolicy(facts.resultPolicyOriginal!, localContractLimits)
        : undefined;
      const publicationAdmission = {moon, control, prepared, compilation,
        allowed, definition, ...scope, storeAuthorityCid: authorityCid(), now, resultDataPolicy,
        acceptedPolicyCid: local.policy.dataPolicyCid, queryTimePreparation, queryTime, identity};
      const runStore = await executionRuntime.clientNodeEffectRunStore(
        managed.contentOriginal !== undefined, prepareEffectContentStore, local.publisher.view) as
        EffectComputationInput['store'] & Parameters<InstalledEffectSite['execute']>[0]['store'];
      function readCheckpointPort() {
        const review = executionRuntime.clientOwnNodeEffectReview();
        return {
          journal: {submitResolution: resolveCheckpoints,
            persistCheckpoint: (gate: Parameters<typeof persistTargetCheckpoint>[0]) =>
              executionRuntime.clientPersistNodeEffectReview(effectRun, review, checkpointSigning !== undefined, false,
                (continuation, original: string) => persistTargetCheckpoint(gate, continuation, original))},
          async hold(_id: string, runDefinitionCid: string, original: string, continuation: string) {
            executionRuntime.clientHoldNodeEffectReview(effectRun, review, runDefinitionCid, original, continuation);
            return [bytesCid(original), bytesCid(continuation)];
          },
        };
      }
      const holdPayload = (payload: PayloadRecord) =>
        executionRuntime.clientKeepNodeEffectPayload(effectRun, payload);
      const bindStorage = local.publisher.bindPayloadStorage(moon, () => {
        if (!original.current()) throw clientOperationError('ClientNodeValuesSubmissionOriginalUnavailable');
        local.publisher.authorityInScope();
        return undefined;
      },
        bytes => original.fundBody(encodeJournalWord64(bytes, 'i64')));
      const retainEffectCapture = (wire: string, claims: WaitingCapture['claims'], capturedRunCid: string,
          checkpointCapture = true) => {
        const observeCheckpoint = config.faultInjection;
        executionRuntime.clientKeepNodeEffectWaitingCapture(effectRun, claims, ({reserve, fund}) =>
          executionRuntime.clientPublishNodeEffectCapture(checkpointCapture, resumedModel !== undefined || resumedSource !== undefined, {
            fund: () => effectRetirementRuntime.clientFundNodeEffectCaptureConstruction(Buffer.byteLength(wire, 'utf8'),
              hostResultStorePolicy.maxObjectBytes, fund),
            async prepare() {
              const store = await (await prepareEffectPrivateEvidence()).effectCapture();
              return prepareEffectCaptureRecordHolding(store, control, control.describeNodeAdmittedRunDefinition(definition),
                {identity: capturedRunCid}, wire, holding => reserve(effectCaptureLocator(holding)));
            },
            async commit(owner) {return effectCaptureLocator(await owner.commit());},
            abort: owner => owner.abort(),
            report_abort_failure: reportEffectRetirementFailure,
            observed_checkpoint: typeof observeCheckpoint === 'function'
              ? async () => Reflect.apply(observeCheckpoint, config, ['effect_checkpoint_capture_persisted', {ref}]) : undefined,
          }), localContractLimits.maxWireBytes);
      };
      const completeDirectEffect: Parameters<InstalledEffectSite['execute']>[0]['completeDirectEffect'] =
        direct === undefined ? undefined : async (stage, prepareDirectDispatch, admitted, continuationWire, retainPayloadReader) => {
          const fund = direct.fund;
          const runtime = moon as typeof moon & Readonly<{
            clientReserveNodeDirectEffectCapture(journal: typeof local.journal.scopedFacts,
              claim: EffectRunFlight['claim'], preview: unknown, continuation: string,
              capture: Omit<WaitingCapture, 'publish'>, storage: object, locator: EffectCaptureLocator,
              fundRun: typeof fund.run, fundEncode: typeof fund.nested, current: () => void): unknown;
            clientReserveNodeDirectResumedEffectCapture(journal: typeof local.journal.scopedFacts,
              resumed: ResumedEffectCheckpoint, preview: unknown, continuation: string,
              capture: Omit<WaitingCapture, 'publish'>, storage: object, locator: EffectCaptureLocator,
              access: object, clock: () => bigint): unknown;
            clientCommitNodeDirectEffectPrepared(reserved: object, locator: EffectCaptureLocator,
              storage: object, maxReservations: bigint): unknown;
            clientReadNodeDirectEffectReceipts(prepared: object, preview: unknown,
              members: readonly (readonly unknown[])[], access: object): unknown;
            clientPrepareNodeDirectEffectPublication(prepared: object, receipts: object, capture: object,
              preview: unknown, request: object, attempt: object, clock: bigint, limits: object,
              maxWorkspace: number, sources: readonly unknown[]): unknown;
          }>;
          const access = {fund_body: fund.body, fund_run: fund.run, fund_nested: fund.nested,
            fund_submission: fund.submission, fund_construction: fund.construction,
            current: () => {assertCurrent(); return true;}};
          // The response belongs to the acknowledged physical writer even
          // if the sending grant changes while the provider is responding.
          const record = {...access, with_dispatch_original: direct.withDispatchOriginal, current: () => {
            local.publisher.authorityInScope();
            return true;
          }};
          type DirectApply = ReturnType<typeof prepareAuthorizedDirectEffectSet<RunJournalRowDispatch>>;
          type DirectCompletion = Awaited<ReturnType<NonNullable<Parameters<InstalledEffectSite['execute']>[0]['completeDirectEffect']>>>;
          const coordinator = executionRuntime as typeof executionRuntime & Readonly<{
            clientRunNodeDirectEffect(run: object, ports: Readonly<{
              prepare(): DirectApply; preparation_refusal(error: unknown): boolean; observe_pre_effect_failure(): void;
              retain_capture(): void;
              publish_capture(capture: WaitingCapture, reserve: (locator: EffectCaptureLocator) => Promise<void>):
                Promise<EffectCaptureLocator>;
              reserve(capture: WaitingCapture, locator: EffectCaptureLocator): Promise<object>;
              commit_prepared(reserved: object, confirmed: EffectCaptureLocator): Promise<object>;
              acknowledge_resume: (() => void) | undefined;
              apply(apply: DirectApply, prepared: object, heads: object): Promise<unknown>;
              read_receipts(prepared: object): object;
              publish_result(prepared: object, receipts: object): void;
              queue_source_retirement(): void;
            }>): Promise<DirectCompletion>;
            clientKeepNodeEffectReceiptHeads(heads: object, entries: readonly unknown[], locator: (entry: unknown) => string): void;
            clientReadNodeEffectReceiptHead(heads: object, cid: string): unknown;
          }>;
          return coordinator.clientRunNodeDirectEffect(effectRun, {
            prepare: () => prepareAuthorizedDirectEffectSet<RunJournalRowDispatch>(
              admitted, prepareDirectDispatch, stage.apply.maxFrontierWork, signal),
            preparation_refusal: isEffectPreparationRefusal,
            observe_pre_effect_failure: () => {observePreEffectFailure?.();},
            retain_capture: () => retainEffectCapture(stage.captureWire, admitted.ownedMembers.flatMap(member => member.claims),
              stage.computation.capturedRun.identity, false),
            publish_capture: (capture, reserve) => capture.publish({fund: fund.construction, reserve}),
            async reserve({publish, ...parts}, locator) {
              void publish;
              return withCheckpointEvidenceKey(evidence => {
                const storage = {...evidence, fund: fund.construction};
                return checked('claim' in direct
                  ? runtime.clientReserveNodeDirectEffectCapture(local.journal.scopedFacts,
                    direct.claim, stage.ledgerPreview, continuationWire, parts, storage, locator,
                    fund.run, fund.nested, assertCurrent)
                  : runtime.clientReserveNodeDirectResumedEffectCapture(local.journal.scopedFacts,
                    direct.resumed(), stage.ledgerPreview, continuationWire, parts, storage, locator, access,
                    direct.clock)) as object;
              });
            },
            async commit_prepared(reserved, confirmed) {
              return withCheckpointEvidenceKey(evidence => checked(
                runtime.clientCommitNodeDirectEffectPrepared(reserved, confirmed,
                  {...evidence, fund: fund.construction}, BigInt(localSqliteFormat.ordinaryReservationLimit))) as object);
            },
            acknowledge_resume: 'resumed' in direct ? () => direct.committed() : undefined,
            async apply(applyDirect, prepared, heads) {
              const application = runtimeCore(moon).effectApplicationControl;
              const physical = bindDirectJournalEffectRowDispatch(moon, prepared, access, record, mockSourceInstallation,
                cancellationRequested, () => {observeUncertainCancellation?.();}, entries =>
                  coordinator.clientKeepNodeEffectReceiptHeads(heads, entries, entry => application.ledgerEntryLocatorCid(entry)));
              await applyDirect(physical,
                (members, work) => {
                  const claims = members.map(member => member.claims);
                  return application.setFrontierFromLedger(stage.ledgerPreview,
                    claims.map(rows => rows.map(row => row.scope)),
                    claims.map(rows => rows.map(row => row.locator)),
                    claims.map(rows => rows.map(row => row.key)),
                    claims.map(rows => rows.map(row => row.basis)),
                    claims.map(rows => rows.map(row => coordinator.clientReadNodeEffectReceiptHead(heads,
                      application.logicalItemLocatorCid(row.locator)))),
                    claims.map(rows => rows.map(() => false)),
                    members.length, claims.reduce((count, rows) => count + rows.length, 0), work);
                });
            },
            read_receipts: prepared => checked(runtime.clientReadNodeDirectEffectReceipts(prepared, stage.ledgerPreview,
              admitted.ownedMembers.map(member => member.claims), record)) as object,
            publish_result(prepared, receipts) {
              const definition = control.describeNodeAdmittedRunDefinition(facts.definition);
              const retained = admitCompletedEffectfulRecoveryRecord(stage.captureWire, authorityCid(),
                definition, control, localContractLimits);
              type PublicationInputs = Readonly<{request: Parameters<typeof control.issuePublicationRequest>[2];
                attempt: Parameters<typeof control.issuePublicationAttempt>[2]}>;
              const continuation = JSON.parse(continuationWire) as SavedEffectContinuation &
                Readonly<{provider: PublicationInputs}>;
              const {admitted: originals, sources} = retained;
              const request = control.issuePublicationRequest(definition, originals.definitions,
                continuation.provider.request, localContractLimits);
              const attempt = control.issuePublicationAttempt(request, definition,
                continuation.provider.attempt, localContractLimits);
              const clock = () => BigInt(Date.now());
              const draft = control.withNodeEffectRecoveryOriginals(originals, sources.map(({source}) => source),
                (preview, capture, sources) => control.withNodeValuesPublisherOriginals(request, attempt, undefined,
                  (request, attempt) => checked(runtime.clientPrepareNodeDirectEffectPublication(prepared, receipts, capture,
                    preview, request, attempt, clock(), {wire_bytes: localContractLimits.maxWireBytes,
                      nodes: localContractLimits.maxNodes, depth: localContractLimits.maxDepth},
                    localContractLimits.maxNodes, sources)) as object & Readonly<{then?: never}>));
              publication.commitDirectEffect(draft, prepared, receipts, retained.resultSchemas.map(schema => schema.wire),
                ({binding, row, physical: original}) => {
                  const reader = local.publisher.preparePayloadReader(assertCurrent);
                  retainPayloadReader({close: reader.close, cleanupPending: () => reader.status().pending});
                  const opened = reader.observeGeneration({directory: {...original.directory, name: original.directory_name},
                    file: {...original.file, name: original.file_name, bytes: original.file.size}},
                    hostResultStorePolicy.maxObjectBytes, signal);
                  return {binding, point: {namespace: 'publication_payload', key: row.key}, row,
                    physical: {size: original.file.size, assertCurrent: opened.assertCurrent}};
                }, localContractLimits, {journal: access, fund_construction: fund.construction,
                  principal: local.principal, connection: local.connection});
            },
            queue_source_retirement: () => queueSourceCaptureRetirement(ref),
          });
        };
      const execute = (targetReads?: Awaited<ReturnType<typeof effectTargetReadContinuation>>) =>
        effectInstallation!.execute({...facts, ref, signal, moon, control, store: runStore, targetReads,
        beginPhysicalWork, observePreEffectFailure, observeCommitTimeout, retainExecution, managedEffect: managed,
        originalSubmittedIntent: {intent: original.intent, referenceWire: original.referenceWire, assertCurrent},
        assertContinuationCurrent: assertCurrent,
        observeRun: () => observeRun(Object.freeze({...requestIdentity, ref})),
        effectAuthorization(input) {
          const held = executionRuntime.clientOwnNodeEffectReview();
          return openInstalledEffectCheckpointAuthorization({
            account: {...localAuthorization, principal: local.principal,
              answeringAuthorities: config.answeringAuthorities ?? authorities.map(authority => authority.reviewerId),
              ...installedDecider},
            configurationCid, authorityScopeCid: scope.authorityScopeCid, contractControl: control,
            binding, authorities, effectClaims: checkpointSigning?.effectClaims ?? [],
            checkpointTtlMs: effectCheckpointLimits.checkpointTtlMs,
            maxReviewBytes: effectCheckpointLimits.maxReviewBytes,
            now: Date.now,
            async holdEffectEvidence(_attemptId, runDefinitionCid, review, continuation) {
              executionRuntime.clientHoldNodeEffectReview(effectRun, held, runDefinitionCid, review, continuation);
              return bytesCid(continuation);
            },
            journalPort: {submitResolution: resolveCheckpoints, persistCheckpoint: request =>
              executionRuntime.clientPersistNodeEffectReview(effectRun, held, checkpointSigning !== undefined, true,
                (continuation, review: unknown, capture) => persistCheckpoint(request, continuation, review, capture!))},
          }, input as CheckpointEffectAuthorization) as ReturnType<EffectAuthorization>;
        },
        recordReconciliation() {
          throw clientOperationError('ClientNodeValuesEffectSettlementUnavailable');
        },
        retainEffectCapture,
        completeDirectEffect,
        async readPreparedTableSource(loan, maxBytes, accept) {
          const retained = executionRuntime.clientReadNodeEffectSourcePayload(effectRun, loan, BigInt(maxBytes));
          const reader = local.publisher.preparePayloadReader(assertCurrent);
          try {
            const {device, inode, size, digest} = retained.physical;
            const read = await reader.start({device, inode, name: retained.name, bytes: size, sha256: digest.slice(7)},
              {maxFileBytes: Number(size), maxReadBytes: 2 * Number(size), windowBytes: 16384}, accept, signal);
            retained.physical.assertCurrent();
            return {cid: read.digest, bytes: Number(read.size)};
          } finally {
            if (!await reader.close()) throw clientOperationError('ClientCleanupPending');
          }
        },
        retainEffectDependency: ({artifact, inputs, localResult, loan, maxBytes}) =>
          executionRuntime.clientRetainNodeEffectDependency(effectRun, capture =>
            capture.dependency({artifact, inputs, localResult,
              stream: loan.stream, receipt: loan.receipt, limits: loan.limits, maxBytes, bindStorage, signal})),
        retainEffectSource: ({source, artifact, inputs, memberIndex, loan, maxBytes, shareFromHoldingCid}) =>
          executionRuntime.clientRetainNodeEffectSourcePayload(effectRun, loan, shareFromHoldingCid,
            () => control.withNodeEffectSourcePayloadOriginals(source, artifact,
              original => original as object & Readonly<{then?: never}>),
            capture => capture.source({source, artifact, inputs, memberIndex,
              stream: loan.stream, receipt: loan.receipt, limits: loan.limits,
              maxBytes, maxRecordBytes: localContractLimits.maxWireBytes, bindStorage, signal})),
        retainEffectResults(results, rawPlan) {
          const plan = rawPlan as Parameters<Capture['resultAt']>[0] & Readonly<{
            request: Parameters<typeof control.issuePublicationRequest>[2];
            attempt: Parameters<typeof control.issuePublicationAttempt>[2];
          }>;
          const {execution} = results;
          const occurrences = execution.publicationInventory.occurrences;
          const definitions = occurrences.map(occurrence => occurrence.definitionContract);
          const request = control.issuePublicationRequest(plan.runDefinition, definitions,
            plan.request, plan.contractLimits);
          const attempt = control.issuePublicationAttempt(request, plan.runDefinition, plan.attempt, plan.contractLimits);
          const capture = publication.captureEffectResult({captureOriginal, control, request, attempt,
            principal: local.principal, connection: local.connection,
            current: original.current,
            authorize: facts => facts.stage === 'request' && facts.namespaceId === scope.namespaceId &&
              facts.authorityScopeCid === scope.authorityScopeCid});
          executionRuntime.clientKeepNodeEffectResultCapture(effectRun, capture);
          return storeCompletedRunResultSet(results, async (index, _, signal, resource) => {
            assertCurrent();
            const {retained, orderedRows, publication} = await capture.resultAt(plan, index, {
              execution: execution as unknown as Parameters<Capture['resultAt']>[2]['execution'],
              resultSource: host => ({host}), bindStorage, signal, resource,
            });
            assertCurrent();
            const {name, task, definitionContract} = occurrences[index];
            return Object.freeze({occurrence: {name, task, definition: definitionContract},
              publication, orderedRows, schema: {semanticCid: orderedRows.resultSchemaCid},
              physical: {cid: retained.physical.digest, bytes: Number(retained.physical.size)},
              physicalPrepared: holdPayload(retained), prepared: retained.prepared});
          });
        },
        openComputation({retainComputationOwner}) {
          type KeyedStore = Awaited<ReturnType<typeof prepareEffectPrivateEvidence>>;
          type SourceContent = Awaited<ReturnType<KeyedStore['capturedContent']>>;
          type EffectSourcePlan = ReturnType<typeof moon.clientProgramInstalledEffectManagedOperationPlan>;
          type SourceContinuation = Awaited<ReturnType<typeof acquiredEffectContinuation>>;
          type Acquisition = EffectComputationInput['acquired'];
          type Computation = Awaited<ReturnType<Parameters<InstalledEffectSite['execute']>[0]['openComputation']>>;
          const coordinator = executionRuntime as typeof executionRuntime & Readonly<{
            clientOpenNodeEffectComputation(run: object, acquired: boolean, resumed: boolean,
              needsKeyedStore: boolean, capturesSource: boolean, ports: Readonly<{
                open_source_free(): Promise<Computation>;
                acquisition(): Acquisition;
                prepare_model_inputs(): Promise<void>;
                source_selection(): EffectSourcePlan;
                borrow_keyed_store(): Promise<KeyedStore>;
                borrow_source_content(store?: KeyedStore): Promise<SourceContent | undefined>;
                prepare_source_continuation(acquired: Acquisition): Promise<SourceContinuation>;
                open_acquired(acquired: Acquisition, plan: EffectSourcePlan, store: KeyedStore | undefined, content: SourceContent | undefined,
                  continuation: SourceContinuation | undefined): Promise<Computation>;
              }>): Promise<Computation>;
          }>;
          return coordinator.clientOpenNodeEffectComputation(effectRun, computation.acquired, resumedModel !== undefined,
            privateEvidenceKey !== undefined || managed.keyedPreparation !== undefined, sourceCaptures !== undefined, {
              async open_source_free() {
                const setup = openSourceFreeEffectComputation({moon, facts: {prepared, identity, owner}, managedRun: managed.value});
                if (setup === undefined) throw clientOperationError('InstalledEffectProgramUnsupported');
                const plan = sourceFreeEffectPublicationPlanOriginal({...publicationAdmission,
                  managedRun: managed.value, sourcePlan: managed.operationPlan, sourceHost: setup});
                return {execution: await runCapturedEffectComputation(setup, {}, signal), checkedHost: setup, publicationPlan: plan};
              },
              acquisition: () => acquiredEffectPublicationAdmission(publicationAdmission) as Acquisition,
              prepare_model_inputs: () => prepareMockModelInputs(managed.modelSelection as EmbeddedInferSelection | undefined),
              source_selection: () => checked(moon.clientProgramInstalledEffectManagedOperationPlan(managed.value, prepared, identity)),
              borrow_keyed_store: prepareEffectPrivateEvidence,
              async borrow_source_content(store) {return store?.capturedContent();},
              async prepare_source_continuation(acquired) {
                const fixed = resumedModel?.existingModel?.restored?.input;
                const saved = fixed?.snapshot?.sourceContinuation;
                return acquiredEffectContinuation({
                  sourceCaptures: sourceCaptures!, moon, acquired, submission: originalSubmission,
                  declaredResults: moon.clientProgramEffectCompilationResultNames(compilation),
                  unitId: moon.clientProgramEffectCompilationUnitId(compilation),
                  principalId: local.principal, signal, assertContinuationCurrent: assertCurrent,
                  resume: resumedSource, sourceApprovalCurrent,
                  authorizeSource(input) {
                    const {journal, hold} = readCheckpointPort();
                    return authority.openSourceRead(input, {...journal, ...sourceReadJournal}, hold, validUntil);
                  },
                  ...(fixed === undefined || saved === undefined ? {} : {restore: {
                    view: {kind: 'model_invocation', prepareAttemptId: null,
                      runId: fixed.receipt.runId, runDefinitionCid: fixed.receipt.runDefinitionCid},
                    continuation: saved as NonNullable<SourceContinuationOptions['restore']>['continuation'],
                  }}),
                });
              },
              open_acquired: (acquired, sourceSelectionPlan, keyedRawStore, sourceContent, sourceContinuation) =>
                openAcquiredEffectComputation({moon, owner, acquired, managedRun: managed.value, sourceContinuation,
                  sourceProfile: sourceProfile as EffectComputationInput['sourceProfile'], sourceSelectionPlan,
                  ...sequences, sourceAccess: sourceProfile?.sourceAccess,
                  sourceKeyedPreparation: managed.keyedPreparation as EffectComputationInput['sourceKeyedPreparation'],
                  runRef: ref, signal, now, principalId: local.principal, retainComputationOwner,
                  requestJournal: keyedJournal,
                  keyedRawStore,
                  store: sourceContent === undefined ? runStore : {...runStore, ...sourceContent},
                  contentRun: installedContent() as EffectComputationInput['contentRun'],
                  faultInjection: authorization?.faultInjection,
                  modelController, selectModelJournal, infer: selection as EffectComputationInput['infer'],
                  inferEvidence: evidenceConfiguration,
                  modelClaim: undefined, parentResume: undefined, modelJournalPort: undefined,
                  ...resumedModel, assertContinuationCurrent: assertCurrent,
                  submission: originalSubmission, originalContent: managed.contentOriginal as EffectComputationInput['originalContent'],
                  originalModelComponent: managed.modelComponent,
                  originalModelComponents: managed.modelMembers?.map(member => member.modelComponent!),
                  originalModelSelection: managed.modelSelection as EffectComputationInput['originalModelSelection'],
                  ...(managed.model === undefined ? {} : {
                    originalModelPlan: {compiled: managed.model.compiled,
                      runDefinition: managed.modelRunDefinition as NonNullable<EffectComputationInput['originalModelPlan']>['runDefinition']},
                    originalPreparation: installedEffectModelPreparation(managed, () => publicationCapacity,
                      () => preparation.effectManagedPlanRun(moon, prepared, identity),
                      () => preparation.assertRetainedEffectManagedPlanRun(managed, prepared, identity)) as
                        ReturnType<typeof installedEffectModelPreparation> & NonNullable<EffectComputationInput['originalPreparation']>,
                  }),
                  withComputePauseHandler: (configurations, pause, beforePrepare) => ({...configurations,
                    local: withLocalExecutionPauseHandler(configurations.local as object | undefined, pause, beforePrepare)}),
                  observe: (event: string, detail: Readonly<Record<string, unknown>>) => diagnostic(event, {...detail, ref}),
                }),
            });
        },
      });
      return executionRuntime.clientRunNodeEffectWithTarget(effectRun, resumedModel !== undefined || direct !== undefined,
        async () => combinedEffectTargetReads(selectCombinedEffectTarget(facts), facts,
          ref, originalSubmission, signal, assertCurrent, input => {
            const {journal, hold} = readCheckpointPort();
            return authority.openTargetRead(input, journal, hold, validUntil);
          }, true, retainedApprovals),
        async target => execute(target));
    }
    type QueryStatusRead<Value> = Readonly<{
      read(): Promise<Value>;
      finish(): void;
      pending(cause: unknown): never;
    }>;
    type QueryRunMetadata = Readonly<{definitionWire: string; programDefinitionCid: string; prepared: string; authorization: string;
      hasDebugPark: boolean; logicalPlanOriginal?: Readonly<{compiledPlanWire: string; planViewWire: string}>}>;
    const queryRuntime = moon as unknown as Readonly<{
      clientRunNodeQueryWorkspace<Value>(ports: Readonly<{begin(): void; close(cause: unknown): void;
        work(): Promise<Value>; refused(cause: unknown): unknown}>): Promise<Value>;
      clientOwnNodeQueryStatus(ports: Readonly<{check_abort(): void; read_connection(): boolean; write_connection(): boolean;
        authorize(): Promise<boolean>; authorize_current(): boolean; denied(): never}>, dispatch: boolean, signed: boolean): object;
      clientNodeQueryStatusAuthorized(state: object): boolean;
      clientAuthorizeNodeQueryStatus(state: object): Promise<boolean>;
      clientConfirmNodeQueryStatus(state: object): void;
      clientSettleNodeQueryStatus(state: object, issued: boolean): void;
      clientBeginNodeQueryStatusObservation(state: object): void;
      clientKeepNodeQueryReader(state: object, reader: Readonly<{close(): Promise<unknown>; pending(): boolean}>): void;
      clientKeepNodeQueryGeneration(state: object, current: () => void): void;
      clientCheckNodeQueryGenerations(state: object): void;
      clientNodeQueryReaderPending(state: object): boolean;
      clientRetryNodeQueryReaders(state: object): Promise<boolean>;
      clientReleaseNodeQueryStatus(state: object, ports: QueryStatusRead<unknown>): Promise<void>;
      clientReadNodeQueryStatus<Value>(state: object, ports: QueryStatusRead<Value>): Promise<Value>;
      clientFundNodeQueryConstruction(bytes: bigint, fund: (bytes: number) => void): boolean;
      clientSelectNodeQueryStatusEvidence(published: boolean, committed: boolean, retained?: string): 0 | 1 | 2 | 3 | 4;
      clientOwnNodeQueryDebug(): object;
      clientRequireNodeQueryDebugEntry<Entry>(entry: Entry | undefined): Entry;
      clientAssertNodeQueryDebugCurrent(actor: () => boolean, current: () => boolean): true;
      clientResumeNodeQueryDebug<Value>(owner: object, key: string, live: () => boolean,
        resume: () => PromiseLike<Value>, reopen: () => Promise<Value>): Promise<Value>;
      clientOpenNodeQueryDebugEntry<Prepared, Request, Value>(ports: Readonly<{
        retain_input(): RequestInputRetention; prepare(): Promise<Prepared>; current(): void; assert_intent(prepared: Prepared): void;
        supports_entry(prepared: Prepared): boolean; retain_request(prepared: Prepared): void; attach_request(prepared: Prepared): Request;
        matches_request(request: Request, prepared: Prepared): boolean; bind_request(request: Request, prepared: Prepared): void;
        open_entry(request: Request, ready: () => void): Promise<unknown>; finished(): unknown;
        finish_input(input: RequestInputRetention): void; retain_failure(input: RequestInputRetention, cause: unknown): unknown;
        resume_live(): PromiseLike<Value>;
      }>): Promise<Value>;
      clientInspectNodeQueryAcquisition<Found>(lookup: () => Promise<Found>, physicalStart: (ref: WireRunRef) => boolean,
        observe: (ref: WireRunRef) => Promise<WireRunState>): Promise<AcquisitionInspection>;
      clientOwnNodeQueryMetadata(): object;
      clientAuthorizeNodeQueryRead(connected: () => boolean, allowed: () => Promise<boolean>, current: () => boolean): Promise<boolean>;
      clientAuthorizeNodeQueryHistory(connected: () => boolean, allowed: () => boolean): boolean;
      clientRecheckNodeQueryOriginal<Value>(matches: () => boolean, original: Value, reread: () => Value | undefined): Value | undefined;
      clientNodeQueryDebugInspection(enabled: boolean, authorize: () => boolean, live: () => boolean, ready: () => boolean):
        Readonly<{can_resume: boolean; live_task: boolean}>;
      clientReadNodeQueryEffectSources<Value>(installed: boolean, read: () => readonly Value[], checkAbort: () => void,
        refusal: () => Value): Value[];
      clientNodeQueryMetadataCurrent(owner: object, current: () => boolean, matches: () => boolean): boolean;
      clientReadNodeQueryMetadata(owner: object, current: () => boolean, load: () => QueryRunMetadata): QueryRunMetadata;
      clientProjectNodeQueryMetadata(saved: object, records: () => unknown, selectPlan: boolean, sample: false): QueryRunMetadata;
      clientProjectNodeQueryMetadata(saved: object, records: () => unknown, selectPlan: false, sample: true):
        Readonly<{definitionWire: string; programDefinitionCid: string; compiledPlanWire?: string; planViewWire?: string}> | undefined;
      clientNodeQueryExplanationExtent(definition: string, compiled?: string, plan?: string, facts?: string, context?: string,
        template?: string, attempts?: string): Readonly<{storedBytes: number; contextBytes: number; invocationTemplateBytes: number}>;
    }>;
    function observeSelectedRun(ref: WireRunRef,
        request: HostRequest<'status' | 'wait'>, settled?: NodeValuesSettledStop, readOnly?: true,
        waiting?: true, effectStop?: OpenedEffect['input']) {
      const facts = Object.freeze({principalId: request.principalId, indexKey: ref, purpose: 'inspect'});
      const state = queryRuntime.clientOwnNodeQueryStatus({
        check_abort: () => request.signal?.throwIfAborted(),
        read_connection: () => readConnection({...request, ref}),
        write_connection: () => hostConnection({...request, ref}),
        authorize: async () => await readAuthorization.run(facts, facts) === true,
        authorize_current: () => readAuthorization.runCurrent(facts, facts) === true,
        denied() {throw new RunObservationRefusal('denied');},
      }, settled !== undefined || effectStop !== undefined, mode === 'remote' || checkpointProfile === 'combined-signed');
      const authorized = () => queryRuntime.clientNodeQueryStatusAuthorized(state);
      const construction = (peak: bigint) =>
        queryRuntime.clientFundNodeQueryConstruction(peak, bytes => workspace.construction(request, bytes));
      const constructionWords = (low: number, high: number) => construction(journalNonnegativeI64([low, high]));
      const fund = bindNodeJournalReadFunding(workspace, request);
      const cleanup = Object.freeze({
        status: () => ({pending: queryRuntime.clientNodeQueryReaderPending(state)}),
        async retry() {return {pending: await queryRuntime.clientRetryNodeQueryReaders(state)};},
      });
      const ports: QueryStatusRead<Awaited<ReturnType<typeof readRunState>>> = {
        finish: () => workspace.metadataFinish(request),
        pending(cause) {
          throw Object.assign(clientOperationError('ResultReadCleanupPending', cause),
            {cleanupPending: true, cleanupHandle: cleanup});
        },
        read: () => readRunState({ref, current: authorized, fund, settled, effectStop, readOnly,
          observeSelectedRows: settled === undefined && observation?.canMeasureRows() ? returnedRows => {
            observation.diagnostic('selected_rows_observed', {
              ref, selection: 'run-definition', rowKind: 'run',
              returnedRows, coverage: 'selected-returned',
            });
          } : undefined,
          commonStatus: {signal: request.signal, release: () => queryRuntime.clientReleaseNodeQueryStatus(state, ports),
            fund: (_retained, working) => construction(working),
            settle: issued => queryRuntime.clientSettleNodeQueryStatus(state, issued),
            confirm: () => queryRuntime.clientConfirmNodeQueryStatus(state)},
          authorize: () => queryRuntime.clientAuthorizeNodeQueryStatus(state),
          observe(savedOriginal, retainedState, sample, stopped) {
            queryRuntime.clientBeginNodeQueryStatusObservation(state);
            const at = settled === undefined ? new Date(Number(sample)).toISOString() : now();
            const observation = publication.withStoredPublicationObservation(ref, authorized, fund,
              (owner, view, _index, read, current, saved, store) => {
                const value = checked(moon.clientObserveNodeValuesRunAvailability(saved, store, owner, view,
                  at, maxResults, read,
                  (words: readonly number[]) => constructionWords(words[2], words[3]),
                  (directory: string, name: string, words: readonly number[]) => {
                    if (words.length !== 10 || current() !== true) return false;
                    const child = local.publisher.preparePayloadReader(() => {
                      if (authorized() !== true) throw new RunObservationRefusal('denied');
                      return undefined;
                    }, settled === undefined ? true : undefined);
                    queryRuntime.clientKeepNodeQueryReader(state, {close: () => child.close(), pending: () => child.status().pending});
                    const word = (index: number) => [words[index], words[index + 1]] as const;
                    try {
                      const opened = child.observeGeneration({
                        directory: {name: directory, device: decodeJournalWord64(...word(0), 'u64'),
                          inode: decodeJournalWord64(...word(2), 'u64')},
                        file: {name, device: decodeJournalWord64(...word(4), 'u64'),
                          inode: decodeJournalWord64(...word(6), 'u64'), bytes: journalNonnegativeI64(word(8))},
                      }, hostResultStorePolicy.maxObjectBytes, request.signal);
                      queryRuntime.clientKeepNodeQueryGeneration(state, opened.assertCurrent);
                      return true;
                    } catch (cause) {
                      if (cause instanceof RunObservationRefusal) throw cause;
                      return false;
                    }
                  }, current));
                const wire = runtimeField(value, 0), manifest = runtimeField(value, 1);
                if (typeof wire !== 'string' || manifest === null || typeof manifest !== 'object') {
                  throw clientOperationError('RunStateObservationUnavailable');
                }
                return Object.freeze({wire, manifest});
              }, settled === undefined ? local.publisher.authorityInScope : undefined);
            const selection = queryRuntime.clientSelectNodeQueryStatusEvidence(
              observation.stored.kind === 'found', settled?.publicationCommitted === true, retainedState?.kind);
            if (selection === 1) throw new RunObservationRefusal('changed');
            if (selection === 2) return Object.freeze({
              wire: (retainedState as Readonly<{wire: string}>).wire, withCurrent: observation.withCurrent,
            });
            if (selection === 3) return Object.freeze({
              issue: retainedState!.kind as 'invalid' | 'unavailable', withCurrent: observation.withCurrent,
            });
            if (selection === 4) {
              if (waiting && scopeRuntime.clientNodeWaitSourceUnavailable(savedOriginal, local.policy.original,
                sourceProfile !== undefined, dispatch.live(ref) || approvedModelResume(ref) !== undefined)) {
                throw clientOperationError('ClientOperationUnavailable',
                  clientOperationError('RunStateObservationUnavailable'));
              }
              const stop = settled === undefined ? undefined : {
                failure_observed: settled.causes.failureObserved,
                unresolved_model_calls: settled.causes.unresolvedModelCalls,
                unresolved_effects: settled.causes.unresolvedEffects,
                reconciliation_required: settled.causes.reconciliationRequired,
                prework_cancellation: settled.preworkCancellation,
              };
              const wire = checked(moon.clientObserveNodeUnpublishedRunState(savedOriginal, at,
                dispatch.live(ref) || dispatch.credentialRefusalPending(ref), stopped, stop,
                stopped === undefined ? undefined : dispatch.failureMessage(ref),
                dispatch.acceptedForObservation(ref),
                stopped === undefined ? undefined : dispatch.publicationCapacityFailure(ref)));
              if (typeof wire !== 'string') throw clientOperationError('RunStateObservationUnavailable');
              return Object.freeze({wire, withCurrent: observation.withCurrent});
            }
            const found = (observation.stored as Extract<typeof observation.stored, {kind: 'found'}>).value;
            return Object.freeze({...found,
              withCurrent: <Value extends SynchronousRuntimeData>(use: () => Value) =>
                observation.withCurrent(() => {
                  queryRuntime.clientCheckNodeQueryGenerations(state);
                  return use();
                })});
          }}),
      };
      return queryRuntime.clientReadNodeQueryStatus(state, ports);
    }
    function observeRun(request: HostRequest<'status' | 'wait'>, settled?: NodeValuesSettledStop, readOnly?: true,
        waiting?: true, effectStop?: OpenedEffect['input']) {
      return queryRuntime.clientRunNodeQueryWorkspace({
        begin() {
          request.signal?.throwIfAborted();
          workspace.begin(request);
        },
        close: cause => workspace.close(request, cause),
        refused: cause => mode === 'local' && settled === undefined && cause instanceof Error &&
          'code' in cause && cause.code === 'RunStateAccessDenied'
            ? clientOperationError('ClientConnectionDenied', cause) : cause,
        async work() {
          const result = await observeSelectedRun(request.ref, request, settled, readOnly, waiting, effectStop);
          if (observation !== undefined && result.control !== undefined) {
            observeInstalledRunFact(moon, observation, request.ref, {outcome: result.status,
              revision: result.control.revision, physicalCloseConfirmed: result.control.physical_stop === 'confirmed'});
          }
          return result;
        },
      });
    }
    const readSaved = bindJournalSavedRunRead(moon);
    const combinedHistory = {
      authorize(request) {
        const facts = Object.freeze({principalId: request.principalId, indexKey: request.ref, purpose: 'inspect'});
        return queryRuntime.clientAuthorizeNodeQueryHistory(() => hostConnection(request),
          () => readAuthorization.runImmediate(facts, undefined) === true);
      },
      lookupHistory(operation, request, actor) {
        if (!actor.authorize()) throw clientOperationError('RunObservationAccessDenied');
        const fund = bindNodeJournalReadFunding(workspace, request);
        return local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined || !actor.authorize()) throw clientOperationError('RunObservationAccessDenied');
          const {original} = readSaved(request.ref, rows, actor.authorize, fund, policy);
          const result = moon.clientReadNodeCombinedControlHistory(original, request.ref.authorityScopeCid,
            canonicalJson(operation), actor.authorize,
            moon.clientBindNodePublicationRead(rows.recordLoan(), fund.body, undefined), fund.construction,
            request.maxWireBytes, request.maxNodes, request.maxDepth);
          if (runtimeIsError(result)) throw clientOperationError(runtimeField(result, 0) as string);
          return JSON.parse(checked(result) as string);
        }));
      },
      readWorkspace: workspace,
    } satisfies ControlHistoryInstallation;
    const combinedControlHistory = installClientControlHistoryLookup(combinedHistory);
    const queryDebug = queryRuntime.clientOwnNodeQueryDebug();
    type CombinedResume = Parameters<Parameters<typeof installClientRunResume>[0]['resumeOriginal']>;
    function resumeCombinedDebug(ref: CombinedResume[0], actor: CombinedResume[1], wire: CombinedResume[2]) {
      const resume = async () => dispatch.resumeDebugTask(ref, actor, wire);
      return queryRuntime.clientResumeNodeQueryDebug(queryDebug, ref.runDefinitionCid, () => dispatch.live(ref), resume,
        () => withSubmissionWork({
          principalId: actor.principalId, connection: actor.connection, ref, signal: actor.signal,
        }, async request => {
          const work = requireSubmissionWork(request);
          const journal = bindCombinedDebugJournal(moon, local.journal, readSaved, () => work.fund);
          const cold = journal.readColdEntry(ref, actor.authorize);
          const entryStep = queryRuntime.clientRequireNodeQueryDebugEntry(cold.park.entryStep);
          const intentWire = moon.clientSubmittedIntentWire(cold.intent);
          workspace.metadata(request, Buffer.byteLength(intentWire) + Buffer.byteLength(cold.referenceWire));
          type Submission = NodeValuesSourceSubmissionOriginal['request'];
          const retainedInput = JSON.parse(intentWire) as Pick<Submission, 'kind' | 'input' | 'parameters' | 'executionProfile'>;
          const base = {...retainedInput, requestId: cold.requestId, principalId: actor.principalId, connection: actor.connection,
            submissionRef: JSON.parse(cold.referenceWire) as Submission['submissionRef'],
            intentCid: moon.clientSubmittedIntentCid(cold.intent), signal: actor.signal};
          const ownedCurrent = () => hostConnection({...base, ref}) &&
            readAuthorization.resumeImmediate({principalId: actor.principalId, indexKey: ref}) === true &&
            readAuthorization.runImmediate({principalId: actor.principalId, indexKey: ref, purpose: 'inspect'}) === true;
          const assertCurrent = () => queryRuntime.clientAssertNodeQueryDebugCurrent(actor.authorize, ownedCurrent);
          type Prepared = Awaited<ReturnType<typeof prepareSubmit>>;
          type Owned = typeof base & {preparedProgram: Prepared};
          return queryRuntime.clientOpenNodeQueryDebugEntry<Prepared, Owned, Awaited<ReturnType<typeof resume>>>({
            retain_input: () => preparation.retainEffectRequestInput(moon, base, cold.intent, undefined),
            prepare: () => prepareSubmit(base),
            current: assertCurrent,
            assert_intent: prepared => prepareSubmit.assertSubmittedIntent(prepared, cold.intent),
            supports_entry: supportsDebugEntry,
            retain_request: prepared => retainRestoredSourceFreeRequest(prepared, cold.requestId, cold.identity),
            attach_request: prepared => localPreparationCustody.attach(base, localPreparationCustody.adopt(prepared, base)) as Owned,
            matches_request: (owned, prepared) => owned.preparedProgram === prepared,
            bind_request(owned, prepared) {
              preparation.bindSourceRequest(owned, prepared);
              bindSubmissionRequest(request, owned);
            },
            open_entry: (owned, ready) => submit.resumeRetainedRun({journal: local.journal, request: owned, intent: cold.intent,
              namespaceId: ref.namespaceId, authorityScopeCid: ref.authorityScopeCid,
              referenceWire: cold.referenceWire, observedAt: local.journal.observeSubmissionEpoch(),
              current: ownedCurrent, fundBody: bytes => work.fund.body(journalNonnegativeI64(bytes)),
              fundSubmission: work.fund.submission, fundRun: work.fund.run, fundEncode: work.fund.nested,
              retainedRead: work.retainedRead, maxRecords: local.journal.submissionLimits.maxRecords,
            }, ref, {saved: cold.saved, definitionWire: cold.definitionWire, valuesRetention: cold.valuesRetention,
              debug: {profile: sourceFreeDebugProfile, entry: {
                park: {...cold.park, entryStep}, assertCurrent, ready,
              }}}),
            finished: () => dispatch.operation(ref),
            finish_input: input => input.finish('returned'),
            retain_failure: (input, cause) => retainInstalledHostRuntimeFailure(cause, () => input.finish('failed')),
            resume_live: resume,
          });
        }));
    }
    const combinedResumeRun = combinedDebugEnabled ? installClientRunResume({
      ...combinedHistory,
      authorizeResume: authorizeCombinedDebugResume,
      commandMaxWireBytes: control.controlHistoryLimits().maxWireBytes,
      completeResume: moon.clientNodeProjectDebugResumeReply,
      resumeOriginal: resumeCombinedDebug,
    }) : undefined;
    async function inspectAcquisition(input: HostConnectionInput & Readonly<{requestId: string}>): Promise<AcquisitionInspection> {
      if (sourceProfile === undefined || !hostConnection(input)) throw clientOperationError('AcquisitionInspectionDenied');
      const request = input as HostRequest<'lookup-request'>;
      return withSubmissionWork(request, owned => queryRuntime.clientInspectNodeQueryAcquisition(
        async () => submission.lookupRequest(owned), ref => {
          const {fund} = requireSubmissionWork(owned);
          const checkCurrent = () => {
            current();
            local.publisher.authorityInScope();
            return hostConnection({...owned, ref});
          };
          return local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
            if (policy === undefined) throw clientOperationError('AcquisitionInspectionDenied');
            const {original: saved} = readSaved(ref, rows, checkCurrent, fund, policy);
            return inspectNodeSourcePhysicalStart(moon, saved, rows, words => fund.body(journalNonnegativeI64(words)),
              fund.nested, checkCurrent);
          }));
        }, ref => observeRun({...owned, ref})));
    }
    const combinedRunSample = installClientRunSample({
      control, readWorkspace: workspace,
      authorize(request) {
        const access = {principalId: request.principalId, indexKey: request.ref};
        return hostConnection(request) && readAuthorization.runImmediate(access, undefined) === true &&
          readAuthorization.sampleReadImmediate(access) === true;
      },
      selectOriginal(request, current) {
        const fund = bindNodeJournalReadFunding(workspace, request);
        return () => local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined || !current()) throw clientOperationError('ClientRelationSampleDenied');
          const {original: saved} = readSaved(request.ref, rows, current, fund, policy);
          return queryRuntime.clientProjectNodeQueryMetadata(saved, () => undefined, false, true);
        }));
      },
      readRetained(ref, selected, custody, request) {
        const fund = bindNodeJournalReadFunding(workspace, request);
        return bindCombinedDebugJournal(moon, local.journal, readSaved, () => fund)
          .debug.readRetainedRelationSample(ref, selected, custody, control);
      },
      readNextRetained: (request, selected, authorize, reserve, bindProducer) => dispatch.readDebugNextSample(
        request.ref, {principalId: request.principalId, connection: request.connection, authorize},
        selected, reserve, bindProducer),
      observeNext: (request, authorize) => dispatch.observeDebugTask(
        request.ref, {principalId: request.principalId, connection: request.connection, authorize}),
    });
    const readExplanation = bindJournalSavedRunExplanation(moon);
    type ExplanationRequest = Parameters<typeof workspace.beginExplanation>[0];
    function valuesExplanation<Context extends boolean>(context: Context) {
      const select = (ref: WireRunRef, request: ExplanationRequest) =>
        local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined) throw clientOperationError('RunObservationAccessDenied');
          const evidence = moon.clientNewNodeJournalPointSelection();
          const original = readExplanation(ref, rows, () => true,
            bindNodeJournalReadFunding(workspace, request), policy, evidence, context,
            request.maxWireBytes, request.maxNodes, request.maxDepth);
          return original === undefined ? undefined : {original, evidence};
        }));
      return installClientRunExplanation({context, readWorkspace: workspace, authorize: readConnection,
        authorizeEgress: (_request, operation) => readAuthorization.run(operation, operation),
        authorizeCurrent: (_request, operation) => readAuthorization.runCurrent(operation, operation),
        probeOriginal(ref, request) {
          const selected = select(ref, request);
          if (selected === undefined) return undefined;
          const {definitionWire, compiledPlanWire, planViewWire, factsWire, contextWire,
            invocationTemplateWire, executionAttemptsWire} = selected.original;
          return {...selected, ...queryRuntime.clientNodeQueryExplanationExtent(definitionWire, compiledPlanWire,
            planViewWire, factsWire, contextWire, invocationTemplateWire, executionAttemptsWire)};
        },
        lookupOriginal: (_ref, {original}) => original,
        recheckOriginal(ref, extent, request) {
          return queryRuntime.clientRecheckNodeQueryOriginal(
            () => local.journal.scopedFacts.read(rows => moon.clientNodeJournalPointsMatch(rows.recordLoan(), extent.evidence)),
            extent.original, () => select(ref, request)?.original);
        },
      });
    }
    const savedEffectObservations = bindSavedEffectObservations(moon);
    const savedOwnerCursorCodec = selectOwnerCursorCodec();
    type MetadataRequest = HostRequest<'inspect-run' | 'owner-observations'>;
    async function withRunMetadata<Value>(request: MetadataRequest, use: (original: Readonly<{
      authorize(): Promise<boolean>;
      current(): boolean;
      read(selection?: 'plan'): QueryRunMetadata;
      inspectPark(): string | undefined;
      observe: ReturnType<typeof installClientOwnerObservations>;
    }>) => PromiseLike<Value>): Promise<Value> {
      const {ref, principalId, connection, signal} = request;
      const facts = Object.freeze({principalId, indexKey: ref, purpose: 'inspect'});
      const evidence = moon.clientNewNodeJournalPointSelection();
      const loadSaved = <Value extends SynchronousRuntimeData>(project: (saved: ReturnType<typeof readSaved>,
          bindRecords: () => unknown) => Value) =>
        local.journal.facts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined || !authorizedCurrent()) throw clientOperationError('RunObservationAccessDenied');
          const fund = bindNodeJournalReadFunding(workspace, request);
          return project(readSaved(ref, rows, authorizedCurrent, fund, policy, evidence),
            () => moon.clientBindNodePublicationRead(rows.recordLoan(), fund.body, evidence));
        }));
      const owner = queryRuntime.clientOwnNodeQueryMetadata();
      const load = (selection?: 'plan') => loadSaved((saved, bindRecords) =>
        queryRuntime.clientProjectNodeQueryMetadata(saved.original, bindRecords, selection === 'plan', false));
      function authorizedCurrent() {
        signal?.throwIfAborted();
        return readConnection(request) && readAuthorization.runCurrent(facts, facts) === true;
      }
      const matches = () => local.journal.facts.read(rows => moon.clientNodeJournalPointsMatch(rows.recordLoan(), evidence));
      const current = () => queryRuntime.clientNodeQueryMetadataCurrent(owner, authorizedCurrent, matches);
      const authorize = () => queryRuntime.clientAuthorizeNodeQueryRead(() => readConnection(request),
        async () => await readAuthorization.run(facts, facts) === true, current);
      const effectSources = (maxWireBytes: number): ReturnType<typeof savedEffectObservations> =>
        queryRuntime.clientReadNodeQueryEffectSources(installedEffect !== undefined || injectedEffectRecovery !== undefined,
          () => loadSaved(saved => savedEffectObservations(saved.original, maxWireBytes, authorize,
            savedOwnerCursorCodec !== undefined)), () => signal?.throwIfAborted(),
          () => ({kind: 'problem', ownerKind: 'effect', problem: 'acquisition_failed', authorize}));
      const observe = installClientOwnerObservations({control: ownerObservationControl, authorizeRun: authorize,
        codec: savedOwnerCursorCodec,
        maxEntries: 1000, maxWireBytes: 65536,
        sourcesFor: ({maxWireBytes}) => [{owner: {kind: 'run', scopeCid: ref.authorityScopeCid, streamCid: ref.runDefinitionCid},
          history: 'not_provided', authorize,
          async readSnapshot() {
            const state = await observeRun(Object.freeze({principalId, connection, ref, signal}), undefined, true);
            return {value: state};
          }}, ...effectSources(maxWireBytes ?? 65536)]});
      return queryRuntime.clientRunNodeQueryWorkspace({
        begin: () => workspace.begin(request),
        close: cause => workspace.close(request, cause),
        refused: cause => cause,
        work: async () => use({authorize, current, observe,
          read: selection => queryRuntime.clientReadNodeQueryMetadata(owner, current, () => load(selection)),
          inspectPark() {
            if (!current()) throw clientOperationError('RunObservationAccessDenied');
            const {can_resume, live_task} = queryRuntime.clientNodeQueryDebugInspection(combinedDebugEnabled,
              () => authorizeCombinedDebugResume(request), () => dispatch.live(ref),
              () => dispatch.observeDebugInspect(ref,
                {...request, authorize: authorizedCurrent}, () => authorizeCombinedDebugResume(request))?.resumeAvailable === true);
            return local.journal.facts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
              if (policy === undefined || !authorizedCurrent() ||
                  !moon.clientNodeJournalPointsMatch(rows.recordLoan(), evidence)) {
                throw clientOperationError('RunObservationAccessDenied');
              }
              const fund = bindNodeJournalReadFunding(workspace, request);
              const {original: saved} = readSaved(ref, rows, authorizedCurrent, fund, policy);
              const read = moon.clientInspectNodeCombinedDebugPark(saved, local.journal.observeSubmissionEpoch,
                () => local.journal.epoch.withOriginal(rows, words => fund.body(journalNonnegativeI64(words)),
                  clock => clock.observedAt),
                authorizedCurrent, fund.nested, can_resume, live_task);
              return runtimeUnboxedReferenceOption(checked(read)) as string | undefined;
            }));
          },
        }),
      });
    }
    const effectReconciliations = runRequestRuntime.clientNodeRunRequestFlightsOpen();
    const catalogProviderInstalled = installedTableCatalogObservation(installedEffect) !== undefined ||
      installedEffect?.effects?.some(provider => installedTableCatalogObservation(provider) !== undefined) === true;
    const rowRecoveryInstalled = installedEffect !== undefined || injectedEffectRecovery !== undefined;
    type DirectEffectCapture = Readonly<{definition: unknown; request: unknown; locator: EffectCaptureLocator}>;
    type RecordedEffectSelection = Readonly<{checkpoint: object}> | Readonly<{direct: DirectEffectCapture}>;
    const effectSelection = moon as typeof moon & Readonly<{
      clientSelectNodeCatalogEffect(original: unknown): unknown;
      clientSelectNodeDirectEffectCapture(journal: typeof local.journal.scopedFacts,
        saved: object, access: object): unknown;
    }>;
    async function reconcileCombinedRun(request: HostRequest<'reconcile'>) {
      if (retainedHttpsReadOnly) return observeRun(request, undefined, true);
      const observed = await observeRun(request);
      const facts = Object.freeze({principalId: request.principalId, indexKey: request.ref, purpose: 'inspect'});
      const authorized = () => {
        request.signal?.throwIfAborted();
        return hostConnection(request) && readAuthorization.runCurrent(facts, facts) === true;
      };
      if (await readAuthorization.run(facts, facts) !== true || !authorized()) {
        throw clientOperationError('RunStateAccessDenied');
      }
      workspace.begin(request);
      let failure: unknown;
      let action: 'none' | 'physical_stop' | 'recorded_effect';
      try {
        const fund = bindNodeJournalReadFunding(workspace, request);
        const selected = local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined || !authorized()) throw clientOperationError('RunStateAccessDenied');
          const {original} = readSaved(request.ref, rows, authorized, fund, policy);
          const result = moon.clientSelectNodeCombinedReconciliation(original, canonicalJson(observed),
            authorized, fund.construction);
          if (runtimeIsError(result)) throw clientOperationError(runtimeField(result, 0) as string);
          const selected = checked(result);
          if (selected !== 'none' && selected !== 'physical_stop' && selected !== 'recorded_effect') {
            throw clientOperationError('RunStateObservationUnavailable');
          }
          const checkpoint = rowRecoveryInstalled && selected === 'recorded_effect'
            ? runtimeUnboxedReferenceOption(checked(effectSelection.clientSelectNodeCatalogEffect(original))) as object | undefined : undefined;
          return {action: selected, original, checkpoint} as const;
        }));
        action = selected.action;
        let effect: RecordedEffectSelection | undefined;
        if (selected.checkpoint !== undefined) effect = {checkpoint: selected.checkpoint};
        else if (rowRecoveryInstalled && observed.status === 'needs_reconciliation') {
          const access = {current: authorized, fund_body: fund.body, fund_run: fund.run,
            fund_nested: fund.nested, fund_construction: fund.construction};
          const direct = runtimeUnboxedReferenceOption(checked(effectSelection.clientSelectNodeDirectEffectCapture(
            local.journal.scopedFacts, selected.original, access))) as DirectEffectCapture | undefined;
          if (direct !== undefined) effect = {direct};
        }
        if (effect !== undefined) {
          action = 'recorded_effect';
          const selectedEffect = effect;
          await runRequestRuntime.clientNodeReconcileRecordedEffect(effectReconciliations,
            request.ref.runDefinitionCid, () => reconcileRecordedEffect(request, selectedEffect, fund, authorized),
            work => {resumeOperations.retain(work);});
        }
        if (action === 'physical_stop' && dispatch.operation(request.ref) === undefined) {
          const originalPublication = publication.withStoredPublicationObservation(request.ref, authorized, fund,
            () => true, local.publisher.authorityInScope);
          if (originalPublication.stored.kind === 'not_found') {
            const result = moon.clientReconcileNodeStoppedValues(local.journal.scopedFacts, selected.original,
              Object.keys(observed.result_availability ?? {}), now(), fund.body, () => {
                if (!authorized()) throw clientOperationError('RunStateAccessDenied');
                local.publisher.authorityInScope();
              }, (token: string, identity: string) =>
                publicationStoreModule.originalLocalExecutionOwnerStopped(local.publisher.owner, {token, identity}),
              (retained: bigint, working: bigint) => retained <= working && fund.construction(working));
            if (runtimeIsError(result)) throw runtimeField(result, 0);
            checked(result);
          }
        }
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
      if (action === 'none') return observed;
      if (action === 'physical_stop') await dispatch.observeRetainedStop(request.ref, authorized);
      // Re-observe committed facts after any saved response was projected.
      // Reconciliation carries no dispatch authority.
      return observeRun(request);
    }
    const cancellation = installNodeValuesCancellation(moon, local.journal);
    type CancellationRequest = HostRequest<'cancel' | 'lookup-cancellation'>;
    const cancellationCurrent = (request: CancellationRequest | HostRequest<'cancel-request'>) =>
      moon.clientNodeValuesCancellationAuthority(() => {
        request.signal?.throwIfAborted();
        return hostConnection(request);
      }, () => {
        request.signal?.throwIfAborted();
        current();
      });
    const {checkpoints, checkpointReview} = installCombinedCheckpointReads({
      moon, journal: local.journal.scopedFacts, publisher: local.publisher, workspace,
      scope, now, current, checkpointConnection, readers: checkpointActors?.readers,
      maxReviewBytes: checkpointLimits?.maxReviewBytes,
    });
    type EffectResumeTarget = Readonly<{run_definition_cid: string; checkpoint_id: string; checkpoint_cid: string;
      scope: Readonly<{namespace_id: string; authority_scope_cid: string; store_binding: string}>}>;
    type TargetResumeAccess = Readonly<{current(): boolean;
      fund_body: ReturnType<typeof bindNodeJournalReadFunding>['body'];
      fund_run: ReturnType<typeof bindNodeJournalReadFunding>['run'];
      fund_nested: ReturnType<typeof bindNodeJournalReadFunding>['nested'];
      fund_submission?: ReturnType<typeof bindNodeJournalReadFunding>['submission'];
      fund_construction: ReturnType<typeof bindNodeJournalReadFunding>['construction']}>;
    type TargetResumeStopAccess = TargetResumeAccess &
      Readonly<{fund_submission: ReturnType<typeof bindNodeJournalReadFunding>['submission']}>;
    type TargetResumeBinding = Readonly<{authorization_context_cid: string; environment_binding_cid: string}>;
    type ResumeRows = Parameters<Parameters<typeof local.journal.store.readCurrent>[0]>[0];
    type ResumeLoan = ReturnType<ResumeRows['recordLoan']>;
    const withResumeRead = <Value extends SynchronousRuntimeData>(use: (rows: ResumeLoan) => Value) =>
      local.journal.store.withTransactionCurrent(() => local.journal.store.readCurrent(rows => use(rows.recordLoan())));
    type OpenedTarget = Readonly<{
      original: EffectResumeOriginal & Readonly<{request: object; definition: object}>;
      continuation: string; kind: 'source' | 'target';
    }>;
    type SourceReadApproval = Readonly<{
      intent_id: string; claimant: string; generation: bigint; checkpoint_cid: string;
      resolution_cid: string; verified_resolution_cid: string; scope_cid: string; decision_subject_cid: string;
      configuration_cid?: string; reviewer_id: string; requested_claims: readonly string[];
      observed_claims: readonly string[]; lease_expires_ms: bigint; approval_expires_at?: string; admitted_at: string;
    }>;
    const targetResumeRuntime = moon as typeof moon & Readonly<{
      clientCreateNodeRetainedTargetApprovals(): object;
      clientReadNodeRetainedTargetApprovals(approvals: object, journal: typeof local.journal.scopedFacts,
        scope: EffectResumeTarget['scope'], runId: string, definition: string, indices: readonly number[],
        binding: TargetResumeBinding, now: () => string, access: TargetResumeAccess, evidence: object): unknown;
      clientCheckNodeRetainedTargetApproval(approvals: object, journal: typeof local.journal.scopedFacts,
        checkpointCid: string, now: () => string, current: TargetResumeAccess['current']): unknown;
      clientOpenNodeTargetReadResume(journal: typeof local.journal.scopedFacts, target: EffectResumeTarget,
        claimant: string, leaseMs: bigint, binding: TargetResumeBinding, access: TargetResumeAccess,
        submission: ReturnType<typeof bindNodeJournalReadFunding>['submission'], evidence: object, clock: () => bigint): unknown;
      clientNodeTargetReadResumeCurrent(rows: ResumeLoan, opened: OpenedTarget,
        access: TargetResumeAccess, clock: () => bigint): unknown;
      clientRecordStoppedNodeTargetReadResume(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        withWorkspace: (use: (access: TargetResumeStopAccess) => unknown) => unknown,
        clock: () => bigint, commitTimedOut: boolean, interrupted: boolean): unknown;
      clientBindNodeTargetEffectCapture(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        restored: object, selected: ReturnType<typeof submit.selectPublicationBinding>, installed: object,
        access: TargetResumeAccess, clock: () => bigint): unknown;
      clientNodeTargetResumeSubmission(opened: OpenedTarget): unknown;
      clientNodeSourceReadApproval(opened: OpenedTarget): unknown;
      clientEnterNodeSourceRead(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        access: TargetResumeAccess, clock: () => bigint): unknown;
      clientRenewNodeSourceRead(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        access: TargetResumeAccess, clock: () => bigint, leaseMs: bigint): unknown;
      clientCreateNodeRetainedSourceApprovalCheck(journal: typeof local.journal.scopedFacts, scope: EffectResumeTarget['scope'],
        runId: string, definition: string, binding: TargetResumeBinding, access: TargetResumeAccess, clock: () => bigint,
        activeCurrent: (checkpointCid: string, scopeCid: string) => boolean, withRead: (use: (rows: ResumeLoan) => boolean) => boolean):
        NonNullable<SourceContinuationOptions['sourceApprovalCurrent']>;
      clientNodeActiveSourceApprovalCurrent(rows: ResumeLoan, opened: OpenedTarget,
        checkpointCid: string, scopeCid: string, access: TargetResumeAccess, clock: () => bigint): boolean;
      clientNodeCapturedTargetSubmission(opened: OpenedEffect, observed: string | undefined): unknown;
    }>;
    function retainedSourceApproval(runId: string, ref: WireRunRef, scope: EffectResumeTarget['scope'], binding: TargetResumeBinding,
        access: TargetResumeAccess, clock: () => bigint,
        active?: () => OpenedTarget): NonNullable<SourceContinuationOptions['sourceApprovalCurrent']> {
      return targetResumeRuntime.clientCreateNodeRetainedSourceApprovalCheck(local.journal.scopedFacts,
        scope, runId, ref.runDefinitionCid, binding, access, clock, (checkpointCid: string, scopeCid: string) => {
          const opened = active?.();
          return opened !== undefined && withResumeRead(rows =>
            targetResumeRuntime.clientNodeActiveSourceApprovalCurrent(rows, opened, checkpointCid, scopeCid, access, clock));
        }, withResumeRead);
    }
    function retainedTargetApprovals(target: EffectResumeTarget, binding: TargetResumeBinding,
        access: TargetResumeAccess): NonNullable<TargetReadOptions['retainedApprovals']> {
      const journal = local.journal.scopedFacts;
      const retained = targetResumeRuntime.clientCreateNodeRetainedTargetApprovals();
      type Records = Awaited<ReturnType<NonNullable<TargetReadOptions['retainedApprovals']>['records']>>;
      return {
        records: (runId, indices) => withCheckpointEvidenceKey(evidence =>
          checked(targetResumeRuntime.clientReadNodeRetainedTargetApprovals(retained, journal, target.scope,
            runId, target.run_definition_cid, indices, binding, now, access,
            {...evidence, fund: access.fund_construction})) as Records),
        current(checkpointCid) {
          const issue = targetResumeRuntime.clientCheckNodeRetainedTargetApproval(retained, journal,
            checkpointCid, now, access.current);
          if (runtimeIsBoxedSome(issue)) throw runtimeField(issue, 0);
          return true;
        },
      };
    }
    type OpenedEffect = Readonly<{
      input: Readonly<{scope: object; checkpoint_id: string; checkpoint_cid: string}>;
      material: Readonly<{original: EffectResumeOriginal}>;
    }>;
    type EffectResumeDescription = Readonly<{
      checkpoint_wire: string; continuation: string; capture: EffectCaptureLocator; intent_id: string; claimant: string;
      generation: bigint; resolution_cid: string; verified_resolution_cid: string; reviewer_id: string; decision_subject_cid: string;
      configuration_cid?: string; requested_claims: readonly string[]; observed_claims: readonly string[];
      approval_expires_at?: string; lease_expires_ms: bigint; admitted_at: string;
    }>;
    type EffectGeneration = Readonly<{
      directory_name: string; directory: Readonly<{device: bigint; inode: bigint}>;
      file_name: string; file: Readonly<{device: bigint; inode: bigint; size: bigint}>; digest: string;
    }>;
    const resumeOperations = installedEffectSettlements();
    const approvedResumeRuntime = moon as typeof moon & Readonly<{
      clientCreateNodeApprovedResumes(): object;
      clientNodeApprovedModelResume(owner: object, definition: string): Promise<void> | undefined;
      clientNodeApprovedModelResumeCompletions(owner: object): readonly Promise<void>[];
      clientRetainNodeModelResume(owner: object, definition: string, previous: () => Promise<unknown> | undefined,
        begin: () => Promise<unknown>): Promise<void>;
      clientLaunchNodeApprovedModel(owner: object, definition: string, previous: () => Promise<unknown> | undefined,
        begin: () => Promise<unknown>, report: (cause: unknown) => void, scheduleRetry: () => void): void;
      clientLaunchNodeApprovedEffect(previous: Promise<unknown> | undefined, begin: () => Promise<unknown>): Promise<unknown>;
      clientCreateNodeApprovedEffectLease(): object;
      clientStartNodeApprovedEffectLease(owner: object, expiry: bigint, lease: bigint, arm: (delay: number) => void): void;
      clientRenewNodeApprovedEffectLease(owner: object, renew: () => bigint, stop: () => void,
        report: (cause: unknown) => void): void;
      clientNodeApprovedEffectLeaseExpiry(owner: object): number;
      clientFinishNodeApprovedEffectPreparation(owner: object): void;
      clientScheduleNodeApprovedEffectRetry(owner: object, stopped: boolean, preSendRefusal: () => boolean,
        schedule: (leaseEnd: number) => void): void;
      clientCreateNodeApprovedModelFlight(): object;
      clientAssertNodeApprovedModelCurrent(renewal: object, cut: ModelResumeCut | undefined,
        assertConnection: () => void, renew: () => void, refused: (cause: unknown) => never): void;
      clientTickNodeApprovedModelRenewal(flight: object, renew: () => void, stopTimer: () => void, cancel: () => void): void;
      clientNodeApprovedModelRenewalInterval(leaseMs: bigint): number;
      clientBeginNodeApprovedModelDispatch(flight: object, aborted: () => boolean): void;
      clientRecordNodeApprovedModelDispatch(flight: object, status: string | undefined): void;
      clientCommitNodeApprovedModelEffectHandoff(flight: object, stopTimer: () => void): void;
      clientObserveNodeApprovedModelStop(flight: object, outcome: string | undefined, finish: () => void): void;
      clientCreateNodeApprovedReadFlight(): object;
      clientStartNodeApprovedReadRenewal(kind: string, leaseMs: bigint, arm: (delay: number) => void): void;
      clientTickNodeApprovedReadRenewal(flight: object, renew: () => void, stop: () => void): void;
      clientAssertNodeApprovedReadCurrent(flight: object, check: () => void, refused: (cause: unknown) => never): void;
      clientWithNodeApprovedReadCapture<Value>(flight: object, renew: () => void, capture: () => Value | PromiseLike<Value>): Promise<Value>;
      clientRetainNodeApprovedReadWorkspace(flight: object): void;
      clientReleaseNodeApprovedReadAfterCleanup(flight: object, complete: boolean, release: () => void): void;
      clientFinishNodeApprovedRead(flight: object, stop: () => void, release: () => void): void;
      clientMarkNodeApprovedReadCommitTimeout(flight: object): void;
      clientNodeApprovedReadCommitTimedOut(flight: object): boolean;
    }>;
    const approvedResumes = approvedResumeRuntime.clientCreateNodeApprovedResumes();
    const approvedModelResume = (ref: WireRunRef) =>
      approvedResumeRuntime.clientNodeApprovedModelResume(approvedResumes, ref.runDefinitionCid);
    const approvedModelResumeCompletions = () =>
      approvedResumeRuntime.clientNodeApprovedModelResumeCompletions(approvedResumes);
    const effectClaimant = randomUUID();
    type ResumePhysical = Parameters<Parameters<typeof dispatch.track>[1]['run']>[0];
    async function resumeApprovedTargetRead(target: EffectResumeTarget, ref: WireRunRef, connection: WireConnection,
        physical: ResumePhysical) {
      if (authorization == null || checkpointSigning === undefined || checkpointLimits === undefined) return;
      const config = authorization, limits = checkpointLimits, {signal} = physical;
      const work: HostRequest<'wait'> = {ref, signal, connection, principalId: local.principal, until: null, since: null};
      workspace.begin(work);
      let failure: unknown;
      let renewal: ReturnType<typeof setInterval> | undefined;
      const readFlight = approvedResumeRuntime.clientCreateNodeApprovedReadFlight();
      const stopRenewing = () => clearInterval(renewal);
      const release = () => workspace.close(work, failure);
      try {
        const directFund = bindNodeJournalReadFunding(workspace, work);
        const {body, run, nested, submission, construction} = directFund;
        const clock = () => BigInt(Date.now());
        const journal = local.journal.scopedFacts;
        return await withCombinedCheckpointDecision(checkpointInstallation(config), checkpointSigning, local.principal, async authority => {
          const currentRun = () => {
            assertProjectRuntime();
            selectedJournalOwner.assertCurrent();
            local.publisher.authorityInScope();
            return moon.clientAuthorizeNodeLocalSubmission(local.policy.original, currentAccount(),
              sourceProfile?.realizationKey ?? REALIZATION_KEY) === true;
          };
          const current = () => {
            signal.throwIfAborted();
            authority.assertCurrent();
            return currentRun();
          };
          const access = {current, fund_body: body, fund_run: run, fund_nested: nested, fund_construction: construction, fund_submission: submission};
          const binding = {authorization_context_cid: authority.binding.authorizationContextCid,
            environment_binding_cid: authority.binding.environmentBindingCid};
          const selected = await withCheckpointEvidenceKey(evidence => runtimeUnboxedReferenceOption(checked(
            targetResumeRuntime.clientOpenNodeTargetReadResume(journal, target, effectClaimant,
              BigInt(limits.leaseMs), binding, access, submission, {...evidence, fund: construction}, clock))) as OpenedTarget | undefined);
          if (selected === undefined) return;
          let opened = selected;
          const assertCurrent = () => {
            approvedResumeRuntime.clientAssertNodeApprovedReadCurrent(readFlight, () => {
              const issue = withResumeRead(rows =>
                targetResumeRuntime.clientNodeTargetReadResumeCurrent(rows, opened, access, clock));
              if (runtimeIsBoxedSome(issue)) throw runtimeField(issue, 0);
            }, (cause: unknown) => {throw cause;});
            return undefined;
          };
          const renewSource = () => {
            const request = {...work};
            workspace.begin(request);
            let failure: unknown;
            try {
              const funding = bindNodeJournalReadFunding(workspace, request);
              opened = checked(targetResumeRuntime.clientRenewNodeSourceRead(journal, opened,
                {current, fund_body: funding.body, fund_run: funding.run, fund_nested: funding.nested,
                  fund_construction: funding.construction, fund_submission: funding.submission},
                clock, BigInt(limits.leaseMs))) as OpenedTarget;
            } catch (cause) {failure = cause; throw cause;}
            finally {workspace.close(request, failure);}
          };
          approvedResumeRuntime.clientStartNodeApprovedReadRenewal(opened.kind, BigInt(limits.leaseMs), (delay: number) => {
            renewal = setInterval(() =>
              approvedResumeRuntime.clientTickNodeApprovedReadRenewal(readFlight, renewSource, stopRenewing), delay);
            renewal.unref();
          });
          const restored = await restoreApprovedEffect(opened.original, assertCurrent, signal);
          const {definition, managed, publicationCapacity, materials} = restored;
          const runId = control.runDefinitionRunId(restored.runDefinition);
          if (publicationCapacity === undefined || typeof materials !== 'object' || materials === null) {
            throw clientOperationError('HostEffectResultPublicationUnavailable');
          }
          const captureOriginal = checked(targetResumeRuntime.clientBindNodeTargetEffectCapture(journal, opened,
            materials, submit.selectPublicationBinding(definition as object), local.policy.original, access, clock)) as object;
          const {intent, referenceWire} = restored.originalSubmittedIntent;
          const funding = {current, fundBody: (words: Parameters<NodeValuesSubmissionOriginal['fundBody']>[0]) =>
            body(journalNonnegativeI64(words)), fundRun: run, fundEncode: nested};
          const originalSubmission = JSON.parse(checked(targetResumeRuntime.clientNodeTargetResumeSubmission(opened)) as string);
          let sourceReadJournal: Pick<EffectAuthorizationJournal, 'admitResume' | 'enterResumedDispatch'> | undefined;
          let resumedSource: SourceContinuationResume | undefined;
          let sourceCaptures: SourceContinuationOptions['sourceCaptures'];
          let selectModelJournal: EffectRunFlight['selectModelJournal'];
          if (opened.kind === 'source') {
            const approval = checked(targetResumeRuntime.clientNodeSourceReadApproval(opened)) as SourceReadApproval;
            const claim = {intentId: approval.intent_id, claimant: approval.claimant, generation: Number(approval.generation)};
            const view = {kind: 'read_access', prepareAttemptId: null, runId,
              checkpointCid: approval.checkpoint_cid, runDefinitionCid: ref.runDefinitionCid};
            const decision = {...claim, kind: 'read_access' as const, checkpointCid: approval.checkpoint_cid,
              resolutionCid: approval.resolution_cid, decisionSubjectCid: approval.decision_subject_cid,
              runId, prepareAttemptId: null, verifiedResolutionCid: approval.verified_resolution_cid,
              leaseExpiresMs: Number(approval.lease_expires_ms), approvalExpiresAt: approval.approval_expires_at ?? null,
              admittedAt: approval.admitted_at,
              requiredArtifactCid: approval.scope_cid, configurationCid: approval.configuration_cid ?? null,
              authority: approval.reviewer_id, requestedClaims: approval.requested_claims, observedClaims: approval.observed_claims};
            const admit = (presented: typeof claim, options?: Readonly<{checkpointCid?: string}>) => {
              assertCurrent();
              if (presented.intentId !== claim.intentId || presented.claimant !== claim.claimant ||
                  presented.generation !== claim.generation || options?.checkpointCid !== approval.checkpoint_cid) {
                throw clientOperationError('ResumeClaimStale');
              }
              return decision;
            };
            sourceReadJournal = {admitResume: admit,
              enterResumedDispatch(presented, options) {
                const entry = admit(presented, options);
                if (options?.resolutionCid !== approval.resolution_cid) throw clientOperationError('ResumeClaimStale');
                opened = checked(targetResumeRuntime.clientEnterNodeSourceRead(journal, opened, access, clock)) as OpenedTarget;
                return {...entry, mode: 'start', dispatchIdentity: null};
              }};
            resumedSource = {claim: {...claim, runId}, view, active: true, assertCurrent,
              continuation: JSON.parse(opened.continuation)};
            const assertScope = () => {if (!currentRun()) throw clientOperationError('ClientConnectionDenied');};
            const captures = bindSourceCapturesForRun(ref, {request: opened.original.request, definition: opened.original.definition,
              current: currentRun, fundBody: body, fundRun: run}, assertScope, undefined, {
                read: {source: {opened: () => opened, clock},
                  afterAdmission: typeof config.faultInjection === 'function'
                    ? () => config.faultInjection?.('source_capture_read_admitted', {ref}) : undefined},
                write: {current: () => opened, clock},
              });
            sourceCaptures = {...captures, retainComputationSource(...args) {
              return approvedResumeRuntime.clientWithNodeApprovedReadCapture(readFlight, renewSource,
                () => captures.retainComputationSource(...args));
            }};
            if (managed.model !== undefined) {
              const model = nodeEffectCaptureModelJournalOriginal(moon, control, captureOriginal, managed.model.compiled);
              const inputRun = {current: currentRun, fundBody: body, fundRun: run};
              const runEvidence = bindNodeModelRunEvidence(moon, local.journal, model, inputRun,
                control, withModelEvidenceKey, construction);
              type SelectModelJournal = NonNullable<EffectRunFlight['selectModelJournal']>;
              const ports: ReturnType<SelectModelJournal>[] = [];
              selectModelJournal = Object.assign((input: Parameters<SelectModelJournal>[0]) => {
                const {preparedCallSet, boundScope, scope: selectedScope, review, coversCapturedInputWorkspace} = input;
                const calls = bindNodeModelContinuationCalls(moon, local.journal, {...inputRun, ...model,
                  fundEntry: bytes => nested(bytes, 12, 2), maxScopeBytes: BigInt(MAX_MODEL_INPUT_BYTES)},
                preparedCallSet, model.publication, selectedScope.identity, withModelEvidenceKey,
                construction, bytes => nested(bytes, 48, 4), undefined, undefined,
                withModelResourceCutEvidence, publicationEvidence, true);
                const captured = bindNodeModelCapturedInput(moon, local.journal, model, preparedCallSet,
                  inputRun, withCheckpointEvidenceKey, construction, use => {
                    if (!coversCapturedInputWorkspace(0n)) throw clientOperationError('InvalidModelInputCustody');
                    return workspace.withCaptureScratch(work, reserve =>
                      use(bytes => bytes > 0n && bytes <= 2147483647n && reserve(Number(bytes))));
                  });
                const port = control.withCheckpointReview(review, admitted => ({...calls, runEvidence,
                  retainModelInput: captured.retainModelInput,
                  modelWaitingCheckpoint: bindNodeModelWaitingCheckpoint(moon, local.journal,
                    {...model, current, fundBody: body, fundRun: run, fundNested: nested, fundEvidence: construction,
                      scope: boundScope, review: admitted as object}, withCheckpointEvidenceKey, now,
                    () => {stopRenewing(); scheduleModelRecovery(Date.parse(now()));},
                    {previous_id: target.checkpoint_id, store_binding: target.scope.store_binding, source_read: () => opened, clock}),
                }));
                ports.push(port);
                return port;
              }, {
                runEvidence,
                readRunScopes: () => readNodeModelScopes(moon, local.journal, ref.runDefinitionCid, body),
                unresolved: () => ports.some(port => port.unresolved()),
              });
            }
          }
          const resumed = () => ({opened, capture: captureOriginal});
          const waiting = () => submit.bindResumedEffectCheckpoint(funding, resumed(), construction, clock);
          return executeCombinedEffect({facts: restored as EffectRunFacts, managed, publicationCapacity,
            original: {...funding, intent: intent as NodeValuesSubmissionOriginal['intent'], referenceWire},
            originalSubmission, captureOriginal, authority, config, connection,
            retainedApprovals: retainedTargetApprovals(target, binding, access), assertCurrent,
            sourceCaptures, resumedSource, sourceReadJournal,
            sourceApprovalCurrent: retainedSourceApproval(runId, ref, target.scope, binding, access, clock, () => opened),
            direct: {resumed, fund: directFund, clock, committed: stopRenewing,
              withDispatchOriginal: write => workspace.withEffectDispatchOriginal(work, write)},
            flight: {...physical, ref, async persistCheckpoint(...args) {
                const next = await waiting().persist(...args);
                stopRenewing();
                return next;
              }, async persistTargetCheckpoint(...args) {
                const next = await waiting().persistTarget(...args);
                stopRenewing();
                return next;
              },
              selectModelJournal,
              observeCommitTimeout() {approvedResumeRuntime.clientMarkNodeApprovedReadCommitTimeout(readFlight);},
              retainExecution(owner) {
                const execution = {...owner, async cleanup() {
                  const result = await owner.cleanup();
                  approvedResumeRuntime.clientReleaseNodeApprovedReadAfterCleanup(
                    readFlight, owner.cleanupPending() === false, release);
                  return result;
                }};
                physical.retainExecution(execution, receipt => {
                  if (!matchesSettledDispatchExecution(receipt, execution)) {
                    throw clientOperationError('ClientRunStopCleanupOriginalUnavailable');
                  }
                  const stopped = {ref, principalId: local.principal, connection};
                  const observe = checked(targetResumeRuntime.clientRecordStoppedNodeTargetReadResume(journal, opened,
                    (use: (access: TargetResumeStopAccess) => unknown) => {
                      workspace.begin(stopped);
                      let failure: unknown;
                      try {
                        const fund = bindNodeJournalReadFunding(workspace, stopped);
                        const current = () => {
                          assertProjectRuntime();
                          selectedJournalOwner.assertCurrent();
                          local.publisher.authorityInScope();
                          return hostConnection(stopped);
                        };
                        return use({current, fund_body: fund.body, fund_run: fund.run, fund_nested: fund.nested,
                          fund_construction: fund.construction, fund_submission: fund.submission});
                      } catch (cause) {failure = cause; throw cause;}
                      finally {workspace.close(stopped, failure);}
                    }, clock, approvedResumeRuntime.clientNodeApprovedReadCommitTimedOut(readFlight), signal.aborted));
                  return observe ? observeRun(stopped) : Promise.resolve();
                });
                approvedResumeRuntime.clientRetainNodeApprovedReadWorkspace(readFlight);
              }}});
        });
      } catch (cause) {failure = cause; throw cause;}
      finally {approvedResumeRuntime.clientFinishNodeApprovedRead(readFlight, stopRenewing, release);}
    }
    type EffectSourceGeneration = Readonly<{holding_cid: string; generation: EffectGeneration}>;
    function restoreTableSources(
        retained: ReturnType<typeof admitCompletedEffectfulRecoveryRecord>,
        readGenerations: () => readonly EffectSourceGeneration[],
        openReader: () => ReturnType<typeof local.publisher.preparePayloadReader>,
        assertCurrent: () => undefined, signal?: AbortSignal,
    ): import('./table-capture-recovery.mjs').JournalTableRecovery {
      const {admitted, sources} = retained;
      const sourceHoldings = new Map(sources.map(({source, artifact}) =>
        [source, {artifact, holdingCid: control.capturedEffectSourceHoldingCid(source)}]));
      let generations: ReadonlyMap<string, EffectGeneration> | undefined;
      return {
        admitted, sources, current: assertCurrent,
        async readSavedSource(source, artifact, maxBytes, accept) {
          assertCurrent();
          const selected = sourceHoldings.get(source);
          if (selected === undefined || selected.artifact !== artifact) {
            throw clientOperationError('HostEffectResultPublicationUnavailable');
          }
          generations ??= new Map(readGenerations().map(({holding_cid, generation}) => [holding_cid, generation]));
          const original = generations.get(selected.holdingCid);
          if (original === undefined || original.file.size > BigInt(maxBytes)) {
            throw clientOperationError('HostEffectResultPublicationUnavailable');
          }
          const size = Number(original.file.size);
          const result = await openReader().start({...original.file, name: original.file_name,
            bytes: original.file.size, sha256: original.digest.slice(7)},
            {maxFileBytes: size, maxReadBytes: 2 * size, windowBytes: 16384}, accept, signal);
          assertCurrent();
          return {cid: result.digest, bytes: Number(result.size)};
        },
      };
    }
    async function reconcileRecordedEffect(request: HostRequest<'reconcile'>,
        selection: RecordedEffectSelection, fund: ReturnType<typeof bindNodeJournalReadFunding>,
        authorized: () => boolean) {
      type Observe = NonNullable<ReturnType<typeof installedTableCatalogObservation>>;
      type Original = Readonly<{original: EffectResumeOriginal; continuation: string; capture: EffectCaptureLocator;
        table_catalog: boolean}>;
      type PublicationInputs = Readonly<{request: Parameters<typeof control.issuePublicationRequest>[2];
        attempt: Parameters<typeof control.issuePublicationAttempt>[2]}>;
      type RecordedEffectRuntime = Readonly<{
        clientOpenNodeCatalogEffectOriginal(journal: typeof local.journal.scopedFacts, original: unknown,
          namespace: string, scope: string, authority: string, device: bigint, inode: bigint,
          services: typeof access, submission: typeof fund.submission, evidence: object,
          tableInstalled: boolean, rowInstalled: boolean): unknown;
        clientOpenNodeRecordedDirectEffect(journal: typeof local.journal.scopedFacts, original: DirectEffectCapture,
          evidence: object, preview: unknown, services: typeof access, submission: typeof fund.submission): unknown;
        clientReadNodeCatalogEffectSourceGenerations(journal: typeof local.journal.scopedFacts, opened: object,
          sources: readonly unknown[], authority: string, maxBytes: number, services: typeof access): unknown;
        clientReadNodeRecordedEffectReceipts(journal: typeof local.journal.scopedFacts, opened: object,
          preview: unknown, members: readonly unknown[], services: typeof access): unknown;
        clientCloseNodeRecordedEffectUnpublished(journal: typeof local.journal.scopedFacts, opened: object,
          receipts: object, services: typeof access, clock: () => bigint): unknown;
        clientNodeRecordedEffectCanPublish(receipts: object): boolean;
        clientReconcileRecordedEffectExecution<Recorded>(ports: Readonly<{
          observe(): Promise<Recorded>;
          settleUnpublished(recorded: Recorded): unknown;
          canPublish(recorded: Recorded): boolean;
          publish(recorded: Recorded): void;
        }>): Promise<unknown>;
        clientPrepareNodeRecordedEffectPublication(opened: object, receipts: object, capture: object,
          preview: unknown, request: object, attempt: object, clock: bigint, limits: object,
          maxWorkspace: number, sources: readonly unknown[]): unknown;
      }>;
      const runtime = moon as unknown as RecordedEffectRuntime;
      const {signal, ref} = request;
      const journal = local.journal.scopedFacts;
      const access = {current: authorized, fund_body: fund.body, fund_run: fund.run,
        fund_nested: fund.nested, fund_construction: fund.construction, fund_submission: fund.submission};
      const assertCurrent = (): undefined => {
        if (!authorized()) throw clientOperationError('RunStateAccessDenied');
        local.publisher.authorityInScope();
      };
      const {authorityCid, device, inode} = observeOriginalLocalPublisherDatabase(local.publisher.view);
      const clock = () => BigInt(Date.now());
      type Cleanup = Readonly<{release(): unknown; status(): Readonly<{pending: boolean}>}>;
      const cleanups: Cleanup[] = [];
      const restoredPreparation = effectRestoreRuntime.clientOwnNodeEffectRestoration();
      let closed = false;
      const close = async () => {
        while (cleanups.length !== 0) {
          const child = cleanups[cleanups.length - 1];
          await child.release();
          if (child.status().pending) throw clientOperationError('PublicationStoreCleanupPending');
          cleanups.pop();
        }
        effectRestoreRuntime.clientRetireNodeEffectPreparation(restoredPreparation,
          beginEffectPreparationRetirement);
        closed = true;
      };
      const cleanupOwner = {release: close, retry: close, status: () => ({pending: !closed})};
      const retainCaptureCleanup = (closeCapture: () => Promise<void>) => {
        let captureClosed = false;
        cleanups.push({async release() {
          await closeCapture();
          captureClosed = true;
        }, status: () => ({pending: !captureClosed})});
      };
      const restore = (opened: Original) => restoreApprovedEffect(opened.original, assertCurrent, signal,
        'recorded', opened.table_catalog, restoredPreparation);
      const project = async (opened: Original, restored: Awaited<ReturnType<typeof restore>>,
          retained: Awaited<ReturnType<typeof recoverEffectCaptureOriginal>>) => {
        const {admitted, sources, connectorRecovery} = retained;
        const continuation = JSON.parse(opened.continuation) as SavedEffectContinuation &
          Readonly<{provider: PublicationInputs}>;
        const identity = opened.original.request;
        const recovered = {...restored, requestIdentity: identity, requestScope: moon.clientRequestLogicalScope(identity),
          computation: {preview: admitted.preview, invocation: admitted.invocation,
            computation: {capturedRun: admitted.capturedRun, manifest: admitted.manifest,
              computationReceipt: admitted.computationReceipt}, effectSources: sources, connectorRecovery}};
        const restoredSelection = {moon, control, store: local.publisher.view, continuation, recovered, signal};
        const selection = restoredSelection as unknown as Parameters<typeof recoveredInstalledEffect>[0];
        const journalRecovery = bindRunJournalRecordedEffect(moon, journal, opened, access);
        let reader: ReturnType<typeof local.publisher.preparePayloadReader> | undefined;
        const prepareReader = () => {
          if (reader === undefined) {
            const reading = local.publisher.preparePayloadReader(assertCurrent);
            cleanups.push({release: reading.close, status: reading.status});
            reader = reading;
          }
          return reader;
        };
        const retainRecoveryOwner: Parameters<Observe>[0]['retainRecoveryOwner'] = owner => {
          cleanups.push({release: owner.cleanup,
            status: () => ({pending: owner.cleanupPending()})});
        };
        const projectRecordedResponse = async () => {
          if (opened.table_catalog) {
            const observeCatalog = installedTableCatalogObservation(recoveredInstalledEffect(selection));
            if (observeCatalog === undefined) throw clientOperationError('InstalledTableInstallationChanged');
            const tableRecovery = restoreTableSources(retained, () =>
              control.withNodeEffectRecoveryOriginals(admitted, sources.map(({source}) => source),
                (_preview, _capture, originals) => checked(runtime.clientReadNodeCatalogEffectSourceGenerations(
                  journal, opened, originals, authorityCid, localContractLimits.maxWireBytes, access)) as readonly EffectSourceGeneration[]),
              prepareReader, assertCurrent, signal);
            return observeCatalog({...restoredSelection as unknown as Omit<Parameters<Observe>[0],
              'catalogObservation' | 'tableRecovery' | 'retainRecoveryOwner'>,
              catalogObservation: journalRecovery, tableRecovery, retainRecoveryOwner});
          }
          retainProjectEffectJournalRun(restored, assertCurrent);
          const injected = installedEffect === undefined ? injectedEffectRecovery : undefined;
          const updateTargetSelections = updateTargetOriginals.selectionsOf(restored.prepared);
          const assertUpdateSelectionCurrent = updateTargetSelections === undefined ? undefined : () => {
            assertCurrent();
            updateTargetOriginals.validatePrepared(restored.prepared);
          };
          const rowSelection = {...selection, recovered: {...selection.recovered,
            updateTargetSelections, assertUpdateSelectionCurrent}};
          const row = {...rowSelection, ref, managedEffect: restored.managed, assertContinuationCurrent: assertCurrent,
            updateTargetSelections, assertUpdateSelectionCurrent, retainRecoveryOwner,
            retainConstructionOwner(owner: Parameters<Parameters<EffectRoute['prepareRecovered']>[0]['retainConstructionOwner']>[0]) {
              cleanups.push({release: owner.close, status: owner.status});
            },
            journalRecovery};
          injected?.validate(rowSelection);
          const stage = (injected === undefined
            ? await (recoveredInstalledEffect(rowSelection) as Pick<EffectRoute, 'prepareRecovered'>).prepareRecovered(
              row as unknown as Parameters<EffectRoute['prepareRecovered']>[0])
            : await injected.prepare(row as unknown as Parameters<typeof injected.prepare>[0])) as unknown as JournalRecoveredStage;
          const {apply} = stage;
          const preview = control.effectComputationPreviewLedgerIdentity(apply.preview);
          const {members} = apply.ledger.recoverClaimFacts({preview, scope: apply.requestScope,
            programId: apply.programId, nodeId: apply.nodeId, maxRows: apply.maxRows, maxWork: apply.maxRecoveryWork});
          await apply.reconcileStoredResponses?.({members, preview, signal});
          return {preview, members};
        };
        await runtime.clientReconcileRecordedEffectExecution({
          async observe() {
            const facts = await projectRecordedResponse();
            const current = journalRecovery.current();
            const receipts = checked(runtime.clientReadNodeRecordedEffectReceipts(journal, current,
              facts.preview, facts.members.map(member => member.claims), access)) as object;
            return {current, receipts};
          },
          settleUnpublished: ({current, receipts}) => runtimeUnboxedReferenceOption(checked(
            runtime.clientCloseNodeRecordedEffectUnpublished(journal, current, receipts, access, clock))),
          canPublish: ({receipts}) => runtime.clientNodeRecordedEffectCanPublish(receipts),
          publish({current, receipts}) {
            const publicationRequest = control.issuePublicationRequest(restored.runDefinition, admitted.definitions,
              continuation.provider.request, localContractLimits);
            const attempt = control.issuePublicationAttempt(publicationRequest, restored.runDefinition,
              continuation.provider.attempt, localContractLimits);
            const draft = control.withNodeEffectRecoveryOriginals(admitted, sources.map(({source}) => source), (preview, capture, originals) =>
              control.withNodeValuesPublisherOriginals(publicationRequest, attempt, undefined, (request, attempt) =>
                checked(runtime.clientPrepareNodeRecordedEffectPublication(current, receipts, capture, preview, request,
                  attempt, clock(), {wire_bytes: localContractLimits.maxWireBytes, nodes: localContractLimits.maxNodes,
                    depth: localContractLimits.maxDepth}, localContractLimits.maxNodes, originals)) as object & Readonly<{then?: never}>));
            publication.commitRecordedEffect(draft, current, receipts, retained.resultSchemas.map(value => value.wire),
              ({binding, row, physical: original}) => {
                const opened = prepareReader().observeGeneration({directory: {...original.directory, name: original.directory_name},
                  file: {...original.file, name: original.file_name, bytes: original.file.size}},
                hostResultStorePolicy.maxObjectBytes, signal);
                return {binding, point: {namespace: 'publication_payload', key: row.key}, row,
                  physical: {size: original.file.size, assertCurrent: opened.assertCurrent}};
              }, clock, localContractLimits, {journal: access, fund_construction: fund.construction,
                principal: local.principal, connection: local.connection});
          },
        });
      };
      try {
        if ('direct' in selection) {
          const {direct} = selection;
          await withRetainedEffectCapture(direct, assertCurrent, async retained => {
            const {admitted, sources} = retained;
            const opened = await withCheckpointEvidenceKey(evidence =>
              control.withNodeEffectRecoveryOriginals(admitted, sources.map(({source}) => source), preview =>
                runtimeUnboxedReferenceOption(checked(runtime.clientOpenNodeRecordedDirectEffect(
                  journal, direct, {...evidence, fund: fund.construction}, preview, access, fund.submission))) as
                  Original | undefined));
            if (opened !== undefined) await project(opened, await restore(opened), retained);
          }, false, retainCaptureCleanup);
        } else {
          const opened = await withCheckpointEvidenceKey(evidence => runtimeUnboxedReferenceOption(checked(
            runtime.clientOpenNodeCatalogEffectOriginal(journal, selection.checkpoint, ref.namespaceId, ref.authorityScopeCid,
              authorityCid, device, inode, access, fund.submission,
              {...evidence, fund: fund.construction}, catalogProviderInstalled, rowRecoveryInstalled))) as Original | undefined);
          if (opened !== undefined) {
            const restored = await restore(opened);
            const locator = {definition: opened.original.definition, request: opened.original.request, locator: opened.capture};
            await withRetainedEffectCapture(locator, assertCurrent, retained => project(opened, restored, retained),
              false, retainCaptureCleanup);
          }
        }
        await close();
      } catch (error) {
        await releasePreparedResults([{prepared: cleanupOwner}], error, control);
      }
    }

    async function resumeApprovedEffect(target: EffectResumeTarget, ref: WireRunRef, connection: WireConnection, physical: ResumePhysical) {
      const config = authorization!;
      if (checkpointLimits === undefined) throw clientOperationError('InstalledEffectAuthorizationRequired');
      const {signal} = physical;
      const work: HostRequest<'wait'> = {ref, signal, connection, principalId: local.principal, until: null, since: null};
      workspace.begin(work);
      let failure: unknown, owned = false;
      let renewal: ReturnType<typeof setInterval> | undefined;
      const leaseState = approvedResumeRuntime.clientCreateNodeApprovedEffectLease();
      const leaseMs = installedEffectResumeLeaseMs(effectInstallation);
      const release = () => workspace.close(work, failure);
      try {
        const grant = () => {
          signal.throwIfAborted();
          current();
          local.publisher.authorityInScope();
          return true;
        };
        const {body, run, nested, submission, construction} = bindNodeJournalReadFunding(workspace, work);
        const access = {current: grant, fund_body: body, fund_run: run, fund_nested: nested,
          fund_construction: construction, fund_submission: submission,
          with_dispatch_original: (write: Parameters<typeof workspace.withEffectDispatchOriginal>[1]) =>
            workspace.withEffectDispatchOriginal(work, write)};
        const record = {...access, current: () => {
          assertProjectRuntime();
          selectedJournalOwner.assertCurrent();
          local.publisher.authorityInScope();
          return true;
        }};
        const clock = () => BigInt(Date.now());
        const storeAuthority = local.publisher.authorityInScope();
        type EffectRevalidation = Readonly<{definition: unknown; request: unknown; locator: EffectCaptureLocator;
          stop_input?: OpenedEffect['input']}>;
        const runtime = moon as typeof moon & Readonly<{
          clientOpenNodeEffectResume(journal: typeof local.journal.scopedFacts, target: EffectResumeTarget,
            claimant: string, leaseMs: bigint, binding: object, services: typeof access, fund: typeof submission,
            evidence: object, clock: () => bigint): unknown;
          clientNodeEffectResumeAuthorizationDenied(issue: unknown): boolean;
          clientDescribeNodeEffectResume(opened: OpenedEffect): unknown;
          clientRenewNodeEffectResume(journal: typeof local.journal.scopedFacts, input: OpenedEffect['input'],
            clock: () => bigint, leaseMs: bigint, services: typeof access): unknown;
          clientReadNodeEffectCaptureGenerations(journal: typeof local.journal.scopedFacts, opened: OpenedEffect,
            sources: readonly unknown[], capture: object,
            dependencies: readonly Readonly<{artifact_cid: string; physical_cid: string; byte_count: bigint}>[],
            authority: string, maxBytes: number, services: typeof access, includeSources: boolean): unknown;
          clientRunApprovedEffectExecution<Receipts, Progress>(ports: Readonly<{
            dispatch(): Promise<Progress>;
            readReceipts(): Receipts;
            settleUnpublished(receipts: Receipts): unknown;
            publish(receipts: Receipts): Readonly<{status: 'published'}>;
            isStaleClaim(cause: unknown): boolean;
            isEvidenceDenied(cause: unknown): boolean;
            observeFailure(cause: unknown): void;
            isPreSendRefusal(cause: unknown): boolean;
            refuseUnsent(): unknown;
            combineFailures(primary: unknown, secondary: unknown): unknown;
            repeatDeferral(): never;
          }>): Promise<Readonly<{status: 'failed' | 'needs_reconciliation' | 'published'}>>;
          clientReadNodeEffectDispatchReceiptSet(journal: typeof local.journal.scopedFacts, resumeInput: object,
            preview: unknown, members: readonly unknown[], services: typeof access): unknown;
          clientCloseNodeEffectUnpublishedResume(journal: typeof local.journal.scopedFacts, resumeInput: object,
            receipts: object, services: typeof record, sampleTime: typeof clock): unknown;
          clientRefuseUnsentNodeEffectResume(journal: typeof local.journal.scopedFacts, resumeInput: object,
            definitionCid: string, services: typeof record,
            sampleTime: typeof clock,
            targetReadFailure: Readonly<{decision_action: string; refusal_code: string; assert_current(): undefined}> | undefined): unknown;
          clientCloseNodeEffectRevalidation(journal: typeof local.journal.scopedFacts,
            selected: EffectRevalidation, preview: unknown, definitionCid: string,
            services: typeof record, sampleTime: typeof clock): unknown;
          clientPrepareNodeResumedEffectPublication(opened: OpenedEffect, receipts: object, capture: object,
            preview: unknown, request: object, attempt: object, clock: bigint, limits: object, maxWorkspace: number,
            sources: readonly unknown[]): unknown;
        }>;
        return await withCombinedCheckpointDecision(checkpointInstallation(config), checkpointSigning!, local.principal, async authority => {
          const binding = {authorization_context_cid: authority.binding.authorizationContextCid,
            environment_binding_cid: authority.binding.environmentBindingCid};
          const selection = await withCheckpointEvidenceKey(evidence => {
            const result = runtime.clientOpenNodeEffectResume(local.journal.scopedFacts,
              target, effectClaimant, BigInt(leaseMs), binding, access,
              submission, {...evidence, fund: construction}, clock);
            if (runtimeIsError(result) && runtime.clientNodeEffectResumeAuthorizationDenied(runtimeField(result, 0))) {
              throw new EffectResumeAuthorizationDenied();
            }
            return checked(result) as Readonly<{
              opened?: OpenedEffect; revoked?: EffectRevalidation;
            }> | undefined;
          });
          const assertResumeCurrent = (): undefined => {grant(); authority.assertCurrent();};
          if (selection?.revoked !== undefined) {
            const selected = selection.revoked;
            const receipt = await withRetainedEffectCapture(selected, assertResumeCurrent, ({admitted}) => {
              const preview = control.effectComputationPreviewLedgerIdentity(admitted.preview);
              const receipt = checked(runtime.clientCloseNodeEffectRevalidation(
                local.journal.scopedFacts, selected, preview, ref.runDefinitionCid, record, clock));
              if (receipt === undefined) throw clientOperationError('CheckpointResumeOriginalUnavailable');
              return receipt;
            });
            if (selected.stop_input !== undefined) {
              await observeRun({ref, principalId: local.principal, connection},
                undefined, undefined, undefined, selected.stop_input);
            }
            return {status: 'failed', receipt};
          }
          const opened = selection?.opened;
          if (opened === undefined) return;
          const saved = checked(runtime.clientDescribeNodeEffectResume(opened)) as EffectResumeDescription;
          const view = checkpointView(saved.checkpoint_wire, {closure: 'resolved', resolution_cid: saved.resolution_cid,
            decision_subject_cid: saved.decision_subject_cid, requested_claims_json: JSON.stringify(saved.requested_claims)});
          const renewalInput = opened.input;
          function renew(): bigint {
            const renewalWork = {...work};
            assertResumeCurrent();
            workspace.begin(renewalWork);
            let cause: unknown;
            try {
              const funding = bindNodeJournalReadFunding(workspace, renewalWork);
              return checked(runtime.clientRenewNodeEffectResume(
                local.journal.scopedFacts, renewalInput, clock, BigInt(leaseMs),
                {...access, fund_body: funding.body, fund_run: funding.run, fund_nested: funding.nested,
                  fund_construction: funding.construction, fund_submission: funding.submission,
                  with_dispatch_original: (write: Parameters<typeof workspace.withEffectDispatchOriginal>[1]) =>
                    workspace.withEffectDispatchOriginal(renewalWork, write)})) as bigint;
            } catch (error) {cause = error; throw error;}
            finally {workspace.close(renewalWork, cause);}
          }
          approvedResumeRuntime.clientStartNodeApprovedEffectLease(leaseState, saved.lease_expires_ms, BigInt(leaseMs),
            (delay: number) => {
              renewal = setInterval(() => approvedResumeRuntime.clientRenewNodeApprovedEffectLease(
                leaseState, renew, () => clearInterval(renewal),
                (cause: unknown) => {diagnostic('effect_resume_renewal_failed', {ref, cause});}), delay);
              renewal.unref();
            });
          const restored = await restoreApprovedEffect(opened.material.original, assertResumeCurrent, signal);
          retainProjectEffectJournalRun(restored, assertResumeCurrent);
          const identity = opened.material.original.request;
          let retained: Awaited<ReturnType<typeof recoverEffectCaptureOriginal>>;
          type PublicationInputs = Readonly<{request: Parameters<typeof control.issuePublicationRequest>[2];
            attempt: Parameters<typeof control.issuePublicationAttempt>[2]}>;
          const continuation = JSON.parse(saved.continuation) as SavedEffectContinuation &
            Readonly<{provider: PublicationInputs}>;
          // Project File STORE can consume a retained Source Content handle
          // without a generated Content unit in its checked Program.
          const contentRun = localFileEffectInstallation === undefined && restored.managed.contentOriginal === undefined
            ? undefined : installedContent();
          const selected = {...restored, ref, moon, control, signal, continuation,
            store: contentRun === undefined ? local.publisher.view : await prepareEffectContentStore(),
            contentRun,
            managedEffect: restored.managed, principalId: local.principal,
            assertContinuationCurrent: assertResumeCurrent};
          const claim = {intentId: saved.intent_id, claimant: saved.claimant, generation: Number(saved.generation)};
          const decision = {...claim, kind: view.kind, checkpointCid: view.checkpointCid, resolutionCid: saved.resolution_cid,
            runId: view.runId, prepareAttemptId: view.prepareAttemptId, verifiedResolutionCid: saved.verified_resolution_cid,
            approvalExpiresAt: saved.approval_expires_at ?? null,
            admittedAt: saved.admitted_at,
            decisionSubjectCid: saved.decision_subject_cid, requiredArtifactCid: view.requiredArtifact.cid,
            configurationCid: saved.configuration_cid ?? null, authority: saved.reviewer_id,
            requestedClaims: saved.requested_claims, observedClaims: saved.observed_claims};
          const admit = (presented: typeof claim) => {
            assertResumeCurrent();
            if (presented.intentId !== claim.intentId || presented.claimant !== claim.claimant ||
                presented.generation !== claim.generation) throw clientOperationError('ResumeClaimStale');
            return {...decision, leaseExpiresMs: approvedResumeRuntime.clientNodeApprovedEffectLeaseExpiry(leaseState)};
          };
          const noSecondCheckpoint = (): never => {throw clientOperationError('InstalledEffectRepeatDeferralUnsupported');};
          let openReader: (() => ReturnType<typeof local.publisher.preparePayloadReader>) | undefined;
          const facts = {...selected, view, observation};
          const readReceipts = ({apply}: JournalRecoveredStage) => {
            const {preview, requestScope, programId, nodeId, maxRows, maxRecoveryWork, ledger} = apply;
            const original = control.effectComputationPreviewLedgerIdentity(preview);
            const {members} = ledger.recoverClaimFacts({preview: original, scope: requestScope, programId, nodeId,
              maxRows, maxWork: maxRecoveryWork});
            return checked(runtime.clientReadNodeEffectDispatchReceiptSet(local.journal.scopedFacts, opened.input,
              original, members.map(value => value.claims), record)) as object;
          };
          return await runRecoveredJournalEffect({
            facts: facts as unknown as Parameters<typeof runRecoveredJournalEffect>[0]['facts'],
            release,
            retainExecution(owner) {
              physical.retainExecution(owner, async receipt => {
                if (!matchesSettledDispatchExecution(receipt, owner)) {
                  throw clientOperationError('ClientRunStopCleanupOriginalUnavailable');
                }
                const stopped = await observeRun({ref, principalId: local.principal, connection},
                  undefined, undefined, undefined, opened.input);
                queueSourceCaptureRetirement(ref);
                return stopped;
              });
              owned = true;
            },
            beginPhysicalWork: physical.beginPhysicalWork,
            async prepare(ports) {
              const resources = preparation.prepareEffectCaptureRecovery(moon, identity, restored.runDefinition,
                localContractLimits, restored.managed, assertResumeCurrent, ports.retainRecoveryResources);
              retained = await recoverEffectCaptureOriginal(saved.capture, restored.runDefinition, resources, assertResumeCurrent);
              const {admitted, sources, connectorRecovery, dependencyPayloads} = retained;
              const recovered = {...restored, requestIdentity: identity, requestScope: moon.clientRequestLogicalScope(identity),
                recoveryResources: resources,
                computation: {preview: admitted.preview, invocation: admitted.invocation,
                  computation: {capturedRun: admitted.capturedRun, manifest: admitted.manifest, computationReceipt: admitted.computationReceipt},
                  effectSources: sources, connectorRecovery}};
              const selection = {...facts, recovered};
              const injected = installedEffect === undefined ? injectedEffectRecovery : undefined;
              const recoverySelection = selection as unknown as Parameters<NonNullable<typeof injected>['validate']>[0];
              injected?.validate(recoverySelection);
              const capturedSubmission = runtimeUnboxedReferenceOption(checked(
                targetResumeRuntime.clientNodeCapturedTargetSubmission(opened, undefined))) as string | undefined;
              let targetReads: Awaited<ReturnType<typeof combinedEffectTargetReads>>;
              if (capturedSubmission !== undefined) {
                const {validUntil} = control.runDefinitionLifetime(restored.runDefinition, ref.runDefinitionCid);
                targetReads = await combinedEffectTargetReads(selectCombinedEffectTarget(restored), restored, ref, JSON.parse(capturedSubmission), signal,
                  assertResumeCurrent, input => authority.openTargetRead(input,
                    {submitResolution: resolveCheckpoints, persistCheckpoint: noSecondCheckpoint},
                    noSecondCheckpoint, validUntil), false,
                  retainedTargetApprovals(target, binding, {...access, fund_construction: construction}));
                if (targetReads !== undefined) ports.retainAuthorization(targetReads);
                checked(targetResumeRuntime.clientNodeCapturedTargetSubmission(opened,
                  canonicalValueJson(targetReads?.captureBinding() ?? null, {dataKeys: true})));
                try {await targetReads!.prepare();}
                catch (cause) {
                  const targetReadFailure = {
                    decision_action: cause instanceof ExecutionAuthorizationError ? cause.authorization?.action ?? '' : '',
                    refusal_code: isEffectTargetReadRefusal(cause) ? (cause as {code: string}).code : '',
                    assert_current: assertResumeCurrent,
                  };
                  let status;
                  try {
                    status = checked(runtime.clientRefuseUnsentNodeEffectResume(local.journal.scopedFacts,
                      opened.input, ref.runDefinitionCid, record, clock, targetReadFailure));
                  } catch (completion) {throw interruptedCompletionFailure(cause, completion);}
                  if (runtimeUnboxedReferenceOption(status) !== 'failed') throw cause;
                  return {terminal: {status: 'failed'}};
                }
              }
              openReader = () => {
                const reader = local.publisher.preparePayloadReader(assertResumeCurrent);
                ports.retainAuthorization({close: reader.close, cleanupPending: () => reader.status().pending});
                return reader;
              };
              const provider = injected === undefined ? recoveredInstalledEffect(recoverySelection) : undefined;
              const table = installedTableCatalogObservation(provider) !== undefined;
              type Generations = Readonly<{files: readonly EffectGeneration[]; sources: readonly EffectSourceGeneration[]}>;
              let generations: Generations | undefined;
              const readGenerations = () => generations ??= control.withNodeEffectRecoveryOriginals(admitted,
                sources.map(value => value.source), (_preview, capture, sourceOriginals) => {
                  const dependencies = control.capturedEffectDependencyPayloadBindings(admitted.capturedRun, dependencyPayloads)
                    .map(value => ({...value, byte_count: BigInt(value.byte_count)}));
                  return checked(runtime.clientReadNodeEffectCaptureGenerations(local.journal.scopedFacts, opened, sourceOriginals,
                    capture, dependencies, storeAuthority, localContractLimits.maxWireBytes, access, table)) as Generations;
                });
              const journalRecovery = bindRunJournalEffectRecovery(moon, local.journal.scopedFacts, opened, access, record, clock, mockSourceInstallation,
                async () => {
                  for (const original of readGenerations().files) {
                    const reader = openReader!();
                    const size = hostResultStorePolicy.maxObjectBytes;
                    try {
                      await reader.start({...original.file, name: original.file_name, bytes: original.file.size,
                        sha256: original.digest.slice(7)},
                      {maxFileBytes: size, maxReadBytes: size, windowBytes: 16384}, undefined, signal);
                    } catch (cause) {
                      // The resume owner can settle a changed original only if the Journal still proves no send.
                      if ((cause as ModelFault | undefined)?.code === 'LocalFileOriginalChanged') {
                        throw refusedEffectPreparation(cause);
                      }
                      throw cause;
                    }
                  }
                });
              const tableRecovery = table
                ? restoreTableSources(retained, () => readGenerations().sources, openReader!, assertResumeCurrent, signal)
                : undefined;
              const recoveryFacts = {...recoverySelection, ...ports, journalRecovery, tableRecovery, targetReads};
              const stage = injected === undefined
                ? await (provider as Pick<EffectRoute, 'prepareRecovered'>)
                  .prepareRecovered(recoveryFacts)
                : await injected.prepare(recoveryFacts);
              approvedResumeRuntime.clientFinishNodeApprovedEffectPreparation(leaseState);
              return {targetReads, stage: {...stage, apply: {...stage.apply,
                authorization: {scopes: stage.scopes, gate: stage.apply.authorization?.gate!,
                  resume: {claim: {action: 'claimed', claim, checkpointCid: view.checkpointCid}}}}}};
            },
            authorize: async (stage, targetReads) => {
              const gate = await openInstalledEffectCheckpointAuthorization({
                account: {...localAuthorization, principal: local.principal, ...installedDecider},
                configurationCid: authority.configurationCid,
                authorityScopeCid: scope.authorityScopeCid, contractControl: control, binding: authority.binding,
                authorities: [...checkpointSigning!.trusted.values()].map(({keyId, reviewerId}) => ({keyId, reviewerId})),
                effectClaims: checkpointSigning!.effectClaims, checkpointTtlMs: checkpointLimits.checkpointTtlMs,
                maxReviewBytes: checkpointLimits.maxReviewBytes, now: Date.now,
                holdEffectEvidence: noSecondCheckpoint,
                journalPort: {submitResolution: resolveCheckpoints, persistCheckpoint: noSecondCheckpoint,
                  inspect: cid => cid === view.checkpointCid ? view : undefined,
                  admitResume: admit,
                  // The acknowledged claim is this continuation's entry.
                  // The same Journal stages every physical dispatch before I/O.
                  enterResumedDispatch: present => ({...admit(present), mode: 'start', dispatchIdentity: null}),
                },
              }, {
                runId: view.runId!, runDefinitionCid: ref.runDefinitionCid, runDefinition: restored.runDefinition,
                unitId: moon.clientProgramEffectCompilationUnitId(restored.compilation),
                declaredResults: moon.clientProgramEffectCompilationResultNames(restored.compilation),
                reviewWire: saved.checkpoint_wire, continuationWire: saved.continuation, beforeDefer: noSecondCheckpoint,
                targetReads,
                requestedStop: stage.requestedStop, assertRequestedStopCurrent: stage.assertRequestedStopCurrent,
              });
              // Recovered apply authorizes acquisition here and uses resume
              // for commit, so it does not have the stop-before-commit reply.
              return gate as unknown as Awaited<ReturnType<Parameters<typeof runRecoveredJournalEffect>[0]['authorize']>>;
            },
            execute: (stage, dispatch) => runtime.clientRunApprovedEffectExecution({
              dispatch,
              readReceipts: () => readReceipts(stage),
              settleUnpublished: (receipts: object) => runtimeUnboxedReferenceOption(checked(
                runtime.clientCloseNodeEffectUnpublishedResume(local.journal.scopedFacts,
                  opened.input, receipts, record, clock))),
              isStaleClaim: isEffectJournalResumeClaimStale,
              isEvidenceDenied: isEffectJournalEvidenceAccessDenied,
              observeFailure: (cause: unknown) => {
                projectEffectPreflightFailure(observation, ref, effectApplyPreflightFailureObservation(cause));
              },
              isPreSendRefusal: isEffectPreSendRefusal,
              refuseUnsent: () => runtimeUnboxedReferenceOption(checked(
                runtime.clientRefuseUnsentNodeEffectResume(local.journal.scopedFacts,
                  opened.input, ref.runDefinitionCid, record, clock, undefined))),
              combineFailures: interruptedCompletionFailure,
              repeatDeferral: noSecondCheckpoint,
              publish(receipts: object) {
                const provider = continuation.provider;
                const {admitted, sources} = retained;
                const request = control.issuePublicationRequest(restored.runDefinition, admitted.definitions, provider.request, localContractLimits);
                const attempt = control.issuePublicationAttempt(request, restored.runDefinition, provider.attempt, localContractLimits);
                assertResumeCurrent();
                const draft = control.withNodeEffectRecoveryOriginals(admitted, sources.map(({source}) => source), (preview, capture, originals) =>
                  control.withNodeValuesPublisherOriginals(request, attempt, undefined, (request, attempt) =>
                    checked(runtime.clientPrepareNodeResumedEffectPublication(opened, receipts, capture, preview, request,
                      attempt, clock(), {wire_bytes: localContractLimits.maxWireBytes, nodes: localContractLimits.maxNodes,
                        depth: localContractLimits.maxDepth}, localContractLimits.maxNodes, originals)) as object & Readonly<{then?: never}>));
                publication.commitResumedEffect(draft, opened, receipts, retained.resultSchemas.map(value => value.wire),
                  ({binding, row, physical: original}) => {
                    const opened = openReader!().observeGeneration({directory: {...original.directory, name: original.directory_name},
                      file: {...original.file, name: original.file_name, bytes: original.file.size}},
                    hostResultStorePolicy.maxObjectBytes, signal);
                    return {binding, point: {namespace: 'publication_payload', key: row.key}, row,
                      physical: {size: original.file.size, assertCurrent: opened.assertCurrent}};
                  }, clock, localContractLimits, {journal: {...access, current: () => grant() &&
                      moon.clientAuthorizeNodeLocalSubmission(local.policy.original, currentAccount(),
                        sourceProfile?.realizationKey ?? REALIZATION_KEY) === true},
                      fund_construction: construction, principal: local.principal,
                      connection: local.connection});
                return {status: 'published'};
              },
            }),
          });
        });
      } catch (cause) {
        failure = cause;
        approvedResumeRuntime.clientScheduleNodeApprovedEffectRetry(leaseState, signal.aborted,
          () => isEffectPreSendRefusal(cause), (leaseEnd: number) => scheduleCheckpointRecovery(ref.runDefinitionCid,
            checkpointRecoveryRetryAt(Date.parse(now()), leaseEnd),
            () => launchApprovedEffect(target, connection)));
        throw cause;
      }
      finally {
        clearInterval(renewal);
        if (!owned) release();
      }
    }
    function confirmSerializedModelSource(ref: WireRunRef, checkedOwner: object, requestIdentity: unknown,
        current: () => boolean, funding: ReturnType<typeof bindNodeJournalReadFunding>
    ): NonNullable<Parameters<NonNullable<typeof runModel>>[0]['confirmSerializedSource']> {
      return ({occurrence, preparedSource, adapter}) => {
        const originalAdapter = {ordinaryRecoveryBinding: adapter.ordinaryRecoveryBinding === undefined ? undefined
          : (source: typeof preparedSource) => adapter.ordinaryRecoveryBinding!(source, {checkedOwner, requestIdentity, occurrence})};
        const {originals} = captureOrdinarySourceOriginals([{occurrence, prepared: preparedSource, adapter: originalAdapter}], evidenceCid);
        local.journal.scopedFacts.read(rows =>
          local.journal.withPublisherInstallation(moon, (_, policy) => {
            if (policy === undefined) throw clientOperationError('ClientModelRecoveryOriginalUnavailable');
            const {original} = readSaved(ref, rows, current, funding, policy);
            checkNodeSavedModelSourceAcquisition(moon, original, rows, originals,
              words => funding.body(journalNonnegativeI64(words)), funding.nested, current);
          }));
      };
    }
    type ModelResumeTarget = EffectResumeTarget & Readonly<{
      scope: Readonly<{store_binding: string}>;
      checkpoint_id: string;
      checkpoint_cid: string;
    }>;
    async function resumeApprovedModel(target: ModelResumeTarget, ref: WireRunRef, connection: WireConnection) {
      if (checkpointLimits === undefined || modelController === undefined || runModel === undefined) return;
      const {leaseMs} = checkpointLimits;
      const models = modelController;
      const runInfer = runModel;
      const work: HostRequest<'wait'> = {ref, connection, principalId: local.principal, until: null, since: null};
      workspace.begin(work);
      let failure: unknown;
      try {
        const currentRun = () => {
          const connected = hostConnection(work);
          local.publisher.authorityInScope();
          return connected;
        };
        const assertConnectionCurrent = (): undefined => {
          if (!currentRun()) throw clientOperationError('ClientConnectionDenied');
        };
        const directFund = bindNodeJournalReadFunding(workspace, work);
        const {body, run, nested, construction, submission} = directFund;
        const access = {current: currentRun, fund_body: body, fund_run: run, fund_nested: nested, fund_construction: construction, fund_submission: submission};
        const clock = () => BigInt(Date.parse(now()));
        type ResumeLease = Parameters<typeof bindNodeModelResumeAuthorization>[3];
        type InputReceipt = Readonly<{owner_id: string; cid: string; run_id: string; run_definition_cid: string}>;
        type Approved = Readonly<{grant: object; request: object; body: Uint8Array; receipt: InputReceipt}>;
        type OtherInput = Readonly<{scope_cid: string; receipt: InputReceipt; body: Uint8Array; send_mask: readonly boolean[]}>;
        const runtime = moon as typeof moon & Readonly<{
          clientReadNodeApprovedModelInput(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
            access: object, storage: object, at: string): unknown;
          clientDescribeNodeApprovedModelPreparation(approved: Approved): ModelResumePreparation &
            Readonly<{checkpoint_wire: string; review_wire: string; inventory_wire: string}>;
          clientClaimNodeModelResume(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
            approved: Approved, binding: object, claimant: string, leaseMs: bigint, now: () => string,
            providers: readonly ModelProviderSelectionRow[], providerInvalidated: () => void,
            providerUnavailable: () => void, access: object): unknown;
          clientNodeModelResumeLease(claimed: unknown): ResumeLease | undefined;
          clientRenewNodeModelResume(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
            lease: ResumeLease, clock: () => bigint, leaseMs: bigint, access: object): unknown;
          clientReadNodeModelResumeInputs(journal: typeof local.journal.scopedFacts, approved: Approved,
            access: object, storage: object): unknown;
          clientFinishNodeModelResumeStop(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
            lease: ResumeLease, grant: object, at: string, access: object): unknown;
          clientBindNodeModelEffectCapture(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
            lease: ResumeLease, approved: Approved, materials: unknown, selected: ReturnType<typeof submit.selectPublicationBinding>,
            policy: object, access: object, clock: () => bigint): unknown;
          clientSelectNodeModelResumePublication(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
            lease: ResumeLease, policy: object, compiled: object, definition: object, clock: () => bigint, access: object): unknown;
        }>;
        const {approved, binding: resumeBinding} = await withCombinedCheckpointDecision(
          checkpointInstallation(authorization!), checkpointSigning!, local.principal, authority =>
          withCheckpointEvidenceKey(evidence => ({
            binding: {authorization_context_cid: authority.binding.authorizationContextCid,
              environment_binding_cid: authority.binding.environmentBindingCid},
            approved: checked(runtime.clientReadNodeApprovedModelInput(local.journal.scopedFacts, target, access,
              {...evidence, fund: construction}, now())) as Approved,
          })));
        const metadata = runtime.clientDescribeNodeApprovedModelPreparation(approved);
        const receipt = approved.receipt;
        const material = models.retainApprovedInput({body: approved.body,
          receipt: {ownerId: receipt.owner_id, cid: receipt.cid, runId: receipt.run_id, runDefinitionCid: receipt.run_definition_cid},
          checkpointWire: metadata.checkpoint_wire, reviewWire: metadata.review_wire, inventoryWire: metadata.inventory_wire});
        const otherInputs: ReturnType<typeof models.retainDirectInput>[] = [];
        const flightState = approvedResumeRuntime.clientCreateNodeApprovedModelFlight();
        let lease: ResumeLease | undefined;
        let renewal: ReturnType<typeof setInterval> | undefined;
        function renew(held: ResumeLease) {
          const request = {...work};
          workspace.begin(request);
          let renewalFailure: unknown;
          try {
            const {body, run, nested, construction, submission} = bindNodeJournalReadFunding(workspace, request);
            checked(runtime.clientRenewNodeModelResume(local.journal.scopedFacts, target, held, clock, BigInt(leaseMs),
              {current: currentRun, fund_body: body, fund_run: run, fund_nested: nested, fund_construction: construction, fund_submission: submission}));
          } catch (cause) {renewalFailure = cause; throw cause;}
          finally {workspace.close(request, renewalFailure);}
        }
        const assertCurrent = (cut?: ModelResumeCut): undefined => {
          approvedResumeRuntime.clientAssertNodeApprovedModelCurrent(flightState, cut, assertConnectionCurrent,
            () => {
              if (lease === undefined) throw clientOperationError('ResumeClaimUnavailable');
              renew(lease);
            }, (cause: unknown) => {throw cause;});
        };
        try {
          return await runWithRestoredModelInput(async retain => {
            const definition = control.describeNodeAdmittedRunDefinition(metadata.definition);
            const submission = JSON.parse(canonicalValueJson(material.input.snapshot!.submission));
            const effectOriginal = metadata.effect;
            if (effectOriginal === undefined) retain(preparation.retainModelRecoveryInput(moon, submission,
              approved.request as ModelRecoveryInputArgs[1], definition, assertCurrent, () => false));
            const effect = effectOriginal === undefined ? undefined
              : await restoreApprovedEffect(effectOriginal, assertCurrent, undefined, 'fixed-model-input');
            const restored = effect === undefined ? await restoreModelPlan(submission, metadata, definition, material.input.snapshot!.request_value_policy_binding_sha256)
              : {kind: 'ready', prepared: effect.prepared, plan: undefined} as const;
            // Restoring the immutable Program has no send authority. The
            // same claim revalidates the approved original even if its
            // installed Provider is unavailable.
            const providers = restored.kind === 'ready' ? modelProviderSelections(restored.prepared) : [];
            const claim = checked(runtime.clientClaimNodeModelResume(local.journal.scopedFacts, target,
              approved, resumeBinding, effectClaimant, BigInt(leaseMs), now, providers,
              () => diagnostic('model_resume_failed', {ref, code: 'ClientModelProviderSelectionChanged'}),
              () => diagnostic('model_resume_failed', {ref, code: 'ClientModelProviderSelectionUnavailable'}), access));
            const heldLease = runtime.clientNodeModelResumeLease(claim);
            if (heldLease === undefined || restored.kind !== 'ready') return;
            const {prepared, plan} = restored;
            lease = heldLease;
            renewal = setInterval(() =>
              approvedResumeRuntime.clientTickNodeApprovedModelRenewal(flightState, () => renew(heldLease),
                () => clearInterval(renewal), () => dispatch.cancel(ref)),
            approvedResumeRuntime.clientNodeApprovedModelRenewalInterval(BigInt(leaseMs)));
            renewal.unref();
            const {active_send_mask: sendMask, others} = await withCheckpointEvidenceKey(evidence =>
              checked(runtime.clientReadNodeModelResumeInputs(local.journal.scopedFacts, approved,
                access, {...evidence, fund: construction})) as Readonly<{
                active_send_mask: readonly boolean[]; others: readonly OtherInput[];
              }>);
            const fixed = material.restore(sendMask);
            for (const {scope_cid: scopeCid, receipt: original, body, send_mask: sendMask} of others) {
              otherInputs.push(models.retainDirectInput(scopeCid,
                {ownerId: original.owner_id, cid: original.cid, runId: original.run_id,
                  runDefinitionCid: original.run_definition_cid}, body, () => sendMask));
            }
            const compiledPlan = effect?.managed.model?.compiled ?? plan?.compiled;
            if (compiledPlan === undefined) throw clientOperationError('ClientModelWaitingCheckpointUnavailable');
            const selectedPublication = control.withNodeEffectCompiledRun(compiledPlan, compiled =>
              checked(runtime.clientSelectNodeModelResumePublication(local.journal.scopedFacts, target,
                heldLease, local.policy.original, compiled, metadata.definition, clock, access)) as object);
            const accepted = runtimeField(selectedPublication, 0) as object;
            const retention = control.describeNodeRetainedModelResultPolicy(runtimeField(selectedPublication, 1));
            const dataPolicyCid = runtimeField(selectedPublication, 2) as string;
            const binding = installNodeValuesPublicationBinding(moon, local.publisher.view, namespaceId)(metadata.definition);
            const original = nodeResumedModelJournalOriginal(moon, accepted, binding);
            const acquisitionCount = effect === undefined ? moon.clientProgramAcquisitionCount(prepared)
              : moon.clientProgramEffectAcquisitionCount(effect.prepared);
            const sourceCaptures = acquisitionCount === 0 ? undefined
              : bindSourceCapturesForRun(ref, {...original, current: currentRun, fundBody: body, fundRun: run}, assertCurrent,
                undefined, {read: {model: {lease: heldLease, scope_cid: fixed.scopeCid, clock}}});
            const resume = bindNodeModelResumeAuthorization(moon, local.journal, target, heldLease, fixed.scopeCid, clock, access);
            const runEvidence = bindNodeModelRunEvidence(moon, local.journal, original, {current: currentRun, fundBody: body, fundRun: run},
              control, withModelEvidenceKey, construction);
            const selectedPorts: ReturnType<NonNullable<Parameters<typeof runInfer>[0]['selectModelJournal']>>[] = [];
            const selectModelJournal: NonNullable<Parameters<typeof runInfer>[0]['selectModelJournal']> = Object.assign(
              ({preparedCallSet, boundScope, scope: selectedScope, review, coversCapturedInputWorkspace}:
                  Parameters<NonNullable<Parameters<typeof runInfer>[0]['selectModelJournal']>>[0]) => {
                const ports = bindNodeModelContinuationCalls(moon, local.journal, {
                  compiled: original.compiled, request: original.request, definition: original.definition,
                  current: currentRun, fundBody: body, fundRun: run, fundEntry: bytes => nested(bytes, 12, 2),
                  maxScopeBytes: BigInt(MAX_MODEL_INPUT_BYTES),
                }, preparedCallSet, original.publication, selectedScope.identity, withModelEvidenceKey,
                construction, bytes => nested(bytes, 48, 4),
                selectedScope.identity === fixed.scopeCid ? {lease: heldLease, clock, journal: resume.journal} : undefined,
                undefined, withModelResourceCutEvidence, publicationEvidence);
                const captured = bindNodeModelCapturedInput(moon, local.journal, original, preparedCallSet,
                  {current: currentRun, fundBody: body, fundRun: run}, withCheckpointEvidenceKey, construction, use => {
                    if (!coversCapturedInputWorkspace(0n)) throw clientOperationError('InvalidModelInputCustody');
                    return workspace.withCaptureScratch(work, reserve =>
                      use(bytes => bytes > 0n && bytes <= 2147483647n && reserve(Number(bytes))));
                  });
                const port = control.withCheckpointReview(review, admitted => ({...ports, runEvidence,
                  retainModelInput: captured.retainModelInput,
                  modelWaitingCheckpoint: bindNodeModelWaitingCheckpoint(moon, local.journal,
                    {compiled: original.compiled, request: original.request, definition: original.definition,
                      scope: boundScope, review: admitted as object, current: currentRun, fundBody: body,
                      fundRun: run, fundNested: nested, fundEvidence: construction}, withCheckpointEvidenceKey, now,
                    () => {clearInterval(renewal); scheduleModelRecovery(Date.parse(now()));},
                    {previous_id: target.checkpoint_id, store_binding: target.scope.store_binding, lease: heldLease, clock}),
                }));
                selectedPorts.push(port);
                return port;
              }, {
                runEvidence,
                readRunScopes: () => readNodeModelScopes(moon, local.journal, ref.runDefinitionCid, body),
                restoredRunScopes: () => [fixed, ...otherInputs],
                unresolved: () => selectedPorts.some(port => port.unresolved()),
              });
            const publicationCurrent = () => currentRun() &&
              moon.clientAuthorizeNodeLocalSubmission(local.policy.original, currentAccount(),
                sourceProfile?.realizationKey ?? REALIZATION_KEY) === true;
            const completeModelPublication: CompleteNodeValuesPublication = async (plan, execution, signal) => {
              const publicationPreflight = prepareCompletedEffectFreeRunPublication({
                store: local.publisher.view, control, plan, publicationInventory: {...execution.publicationInventory,
                  programDefinitionCid: moon.clientProgramDefinitionCid(prepared)},
              });
              const published = await publication.publishCompleted({accepted, control, now, signal,
                principal: local.principal, connection: local.connection,
                current: publicationCurrent, authorize: () => publicationCurrent(), retainPublisher() {},
                execution: {...execution, publicationPreflight}, resource: undefined, resultSource: value => value,
                bindStorage: local.publisher.bindPayloadStorage(moon, () => {
                  if (!publicationCurrent()) throw clientOperationError('ClientConnectionDenied');
                }, body),
              });
              // Publication has acknowledged the Run before the Evidence copy.
              clearInterval(renewal);
              return published;
            };
            return dispatch.track(ref, {
              run: async physical => {
                approvedResumeRuntime.clientBeginNodeApprovedModelDispatch(flightState, () => physical.signal.aborted);
                if (effect !== undefined) {
                  effectRestoreRuntime.clientRetireNodeEffectPreparation(effect.priorModelPreparation,
                    beginEffectPreparationRetirement);
                  const result = await withCombinedCheckpointDecision(checkpointInstallation(authorization!), checkpointSigning!,
                    local.principal, authority => {
                      if (authority.binding.authorizationContextCid !== resumeBinding.authorization_context_cid ||
                          authority.binding.environmentBindingCid !== resumeBinding.environment_binding_cid) {
                        throw clientOperationError('EffectTargetCheckpointConfigurationChanged');
                      }
                      const selected = submit.selectPublicationBinding(effect.definition as object);
                      const bound = checked(runtime.clientBindNodeModelEffectCapture(local.journal.scopedFacts, target,
                        heldLease, approved, effect.materials, selected, local.policy.original, access, clock));
                      const capture = runtimeField(bound, 0) as object;
                      const replacement = runtimeField(bound, 1) as object;
                      const funding = {current: publicationCurrent,
                        fundBody: (words: Parameters<NodeValuesSubmissionOriginal['fundBody']>[0]) =>
                          body(journalNonnegativeI64(words)), fundRun: run, fundEncode: nested};
                      const resumed = {capture, model: replacement};
                      const waiting = submit.bindResumedEffectCheckpoint(funding, resumed, construction, clock);
                      const {intent, referenceWire} = effect.originalSubmittedIntent;
                      if (effect.publicationCapacity === undefined) throw clientOperationError('HostEffectResultPublicationUnavailable');
                      return executeCombinedEffect({facts: effect as EffectRunFacts,
                        managed: effect.managed, publicationCapacity: effect.publicationCapacity,
                        original: {...funding, intent: intent as NodeValuesSubmissionOriginal['intent'], referenceWire},
                        originalSubmission: submission,
                        captureOriginal: capture, authority, config: authorization!, connection, assertCurrent, sourceCaptures,
                        direct: {resumed: () => resumed, fund: directFund, clock,
                          withDispatchOriginal: write => workspace.withEffectDispatchOriginal(work, write),
                          committed() {
                            approvedResumeRuntime.clientCommitNodeApprovedModelEffectHandoff(flightState,
                              () => clearInterval(renewal));
                          }},
                        sourceApprovalCurrent: retainedSourceApproval(receipt.run_id, ref, target.scope, resumeBinding, access, clock),
                        flight: {...physical, ref, async persistCheckpoint(...args) {
                          const checkpoint = await waiting.persist(...args);
                          clearInterval(renewal);
                          return checkpoint;
                        }, persistTargetCheckpoint: waiting.persistTarget, selectModelJournal},
                        resumedModel: {existingModel: fixed, modelClaim: {...resume.claim, runId: receipt.run_id}}});
                    });
                  approvedResumeRuntime.clientRecordNodeApprovedModelDispatch(flightState, result?.status);
                  return result;
                }
                const result = await runInfer({preparedProgram: prepared, plan: plan as InstalledInferPlan, store: local.publisher.view,
                  principalId: local.principal, signal: physical.signal, retainExecution: physical.retainExecution,
                  beginPhysicalWork: physical.beginPhysicalWork, submission, existingModel: fixed,
                  modelClaim: {...resume.claim, runId: receipt.run_id}, selectModelJournal, sourceCaptures,
                  async prepareKeyedRecovery() {
                    const acquisition = checked(moon.clientProgramSelectSingleKeyedAcquisition(prepared));
                    if (acquisition === undefined) throw clientOperationError('InstalledCapturedContentRecoveryUnavailable');
                    const facts = checked(moon.clientProgramKeyedAcquisitionSourceEvidenceFacts(acquisition)) as readonly [string];
                    const adapter = installedSourceFor(sourceProfile, facts[0]);
                    const {sourceAccess} = adapter;
                    if (adapter.prepareKeyed === undefined || adapter.verifyKeyedRead === undefined ||
                        adapter.keyedRecoveryBinding === undefined || adapter.keyedLedgerCapacity === undefined) {
                      throw clientOperationError('InstalledCapturedContentRecoveryUnavailable');
                    }
                    const {prepared: lookup} = await adapter.prepareKeyed({preparedProgram: prepared,
                      keyedAcquisition: acquisition, requestIdentity: plan!.requestIdentity, sourceAccess});
                    return {adapter: adapter as ContentKeyedSource['adapter'], acquisition, prepared: lookup as
                      ContentKeyedSource['prepared'], sourceAccess};
                  },
                  confirmSerializedSource: confirmSerializedModelSource(ref, prepared, plan!.requestIdentity, currentRun, directFund),
                  acceptedRetention: {dataPolicyCid, forPublication: () => retention}, completeModelPublication, assertCurrent});
                approvedResumeRuntime.clientRecordNodeApprovedModelDispatch(flightState, result?.status);
                return result;
              },
              observeStopped: outcome => {
                approvedResumeRuntime.clientObserveNodeApprovedModelStop(flightState, outcome ?? undefined, () => {
                  checked(runtime.clientFinishNodeModelResumeStop(local.journal.scopedFacts,
                    target, heldLease, approved.grant, now(), access));
                });
                return observeRun({ref, principalId: local.principal, connection});
              },
            });
          });
        } finally {
          clearInterval(renewal);
          models.release(material.input);
          for (const input of otherInputs) models.release(input.restored?.input);
        }
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(work, failure);}
    }
    function retainModelResume(ref: WireRunRef, begin: () => Promise<unknown>) {
      return approvedResumeRuntime.clientRetainNodeModelResume(approvedResumes, ref.runDefinitionCid,
        () => dispatch.operation(ref), begin);
    }
    function launchApprovedModel(target: ModelResumeTarget, connection: WireConnection) {
      const ref = Object.freeze({...scope, runDefinitionCid: target.run_definition_cid});
      approvedResumeRuntime.clientLaunchNodeApprovedModel(approvedResumes, ref.runDefinitionCid,
        () => dispatch.operation(ref), () => resumeApprovedModel(target, ref, connection),
        (cause: unknown) => {diagnostic('model_resume_failed', {ref, cause});},
        () => scheduleModelRecovery(checkpointRecoveryRetryAt(Date.parse(now()))));
    }
    function launchApprovedEffect(target: EffectResumeTarget, connection: WireConnection,
        resume: typeof resumeApprovedEffect | typeof resumeApprovedTargetRead = resumeApprovedEffect) {
      const ref = Object.freeze({...scope, runDefinitionCid: target.run_definition_cid});
      const begin = () => dispatch.track(ref, {
        run: physical => resume(target, ref, connection, physical),
        observeStopped: () => observeRun({ref, principalId: local.principal, connection}),
      });
      resumeOperations.retain(approvedResumeRuntime.clientLaunchNodeApprovedEffect(dispatch.operation(ref), begin));
    }
    const recoveryConnection = {mode, owner: mode, consentRefs: [], runners: [], workspaceId} as
      Extract<WireConnection, {mode: 'local' | 'remote'}>;
    function recoverDirectModels() {
      const models = modelController;
      const execute = runModel;
      if (models === undefined || execute === undefined) return;
      type Scoped = typeof local.journal.scopedFacts;
      type RecoveredScope = Readonly<{scope_cid: string; slots: number}>;
      type Recovery = Readonly<{
        request: object; definition: object; run_id: string; source_backed: boolean;
        prepared_wire: string; authorization_wire: string; materials_wire: string;
        policy_wire: string; policy_cid: string;
        locations: readonly Readonly<{scope_cid: string; input_cid: string}>[];
      }>;
      const runtime = moon as Readonly<{
        clientListNodeDirectModelRecovery(journal: Scoped, namespaceId: string, authorityScopeCid: string,
          after: string, limit: number): unknown;
        clientDriveNodeDirectModelRecovery(clock: object, limit: number,
          readPage: (after: string, limit: number) => unknown,
          launch: (runDefinitionCid: string) => Promise<void>): Promise<void>;
        clientReadNodeDirectModelRecovery(saved: object, records: unknown, fund: (bytes: bigint) => boolean,
          fundSource: (bytes: number, nodes: number, depth: number) => boolean): unknown;
        clientReadNodeDirectModelSendMask(journal: Scoped, scope: string, count: number): unknown;
        clientCommitRecoveredNodeDirectModelStop(journal: Scoped, saved: object, stopped: object | undefined,
          recovery: NodeModelJournalOriginal,
          scopes: readonly RecoveredScope[], at: string,
          fundBody: (bytes: bigint) => boolean, assertCurrent: () => void,
          priorStopped: (token: string, identity: string) => boolean,
          fundState: (retained: bigint, working: bigint) => boolean): unknown;
        clientSelectNodeDirectModelPublication(saved: object, policy: object, compiled: object, binding: object,
          fund: (bytes: number, nodes: number, depth: number) => boolean): unknown;
      }>;
      const connect = recoveryConnection;
      const publisherBinding = installNodeValuesPublicationBinding(moon, local.publisher.view, namespaceId);
      async function open(ref: WireRunRef) {
        const work: HostRequest<'wait'> = {ref, principalId: local.principal, connection: connect,
          since: null, until: null};
        workspace.begin(work);
        let failure: unknown;
        const held: ReturnType<NonNullable<typeof models>['retainDirectInput']>[] = [];
        try {
          let signal: AbortSignal | undefined;
          const checkCurrent = () => {
            signal?.throwIfAborted();
            current();
            local.publisher.authorityInScope();
            return hostConnection(work);
          };
          const assertCurrent = (): undefined => {
            if (!checkCurrent()) throw clientOperationError('ClientConnectionDenied');
          };
          const fund = bindNodeJournalReadFunding(workspace, work);
          const {body, run, nested, construction} = fund;
          const selected = local.journal.scopedFacts.read(rows =>
            local.journal.withPublisherInstallation(moon, (_, policy) => {
              if (policy === undefined) throw clientOperationError('ClientModelRecoveryOriginalUnavailable');
              const {original} = readSaved(ref, rows, checkCurrent, fund, policy);
              const records = moon.clientBindNodePublicationRead(rows.recordLoan(), body, undefined);
              const recovery = runtimeUnboxedReferenceOption(checked(runtime.clientReadNodeDirectModelRecovery(original,
                records, construction, nested))) as Recovery | undefined;
              return recovery === undefined ? undefined : {original, recovery, policy: policy.original};
            }));
          if (selected === undefined) return;
          const {original, recovery, policy} = selected;
          class SavedModelStop extends Error {
            readonly #proof: object;
            constructor(proof: object) {
              super('ModelSavedTerminalFailure');
              this.#proof = proof;
            }
            proof() {return this.#proof;}
          }
          let stoppedFailure: SavedModelStop | undefined;
          let wrappedStop: unknown;
          let stopped: object | undefined;
          let originalForStop: NodeModelJournalOriginal | undefined;
          let stoppedWriteAbsent = false;
          let unresolved = false;
          // Authenticate retained input before registering active dispatch.
          // A refused file read leaves the saved Run available for observation.
          try {
            for (const {scope_cid: scopeCid, input_cid: cid} of recovery.locations) {
              const receipt = {ownerId: 'model-' + recovery.run_id, cid, runId: recovery.run_id,
                runDefinitionCid: ref.runDefinitionCid};
              const bytes = await readNodeModelCapturedInput(moon, local.journal, receipt,
                withCheckpointEvidenceKey, construction);
              try {
                held.push(models!.retainDirectInput(scopeCid, receipt, bytes, count => checked(
                  runtime.clientReadNodeDirectModelSendMask(local.journal.scopedFacts, scopeCid, count)) as readonly boolean[]));
              } finally {bytes.fill(0);}
            }
          } catch (cause) {
            failure = cause;
            diagnostic('model_recovery_failed', {ref, code: (cause as ContinuationFailure)?.code ??
              (cause as ContinuationFailure)?.message});
            return;
          }
          return await runWithRestoredModelInput(async retain => dispatch.track(ref, {
            returnsAfterConfirmedStop: cause => stopped !== undefined && cause === wrappedStop,
            retryStopAfterCancellation: () => stoppedWriteAbsent,
            async run(physical) {
              signal = physical.signal;
              const first = held[0]!;
              const submission = JSON.parse(canonicalValueJson(first.restored.input.snapshot!.submission));
              const definition = control.describeNodeAdmittedRunDefinition(recovery.definition);
              retain(preparation.retainModelRecoveryInput(moon, submission,
                recovery.request as ModelRecoveryInputArgs[1], definition, assertCurrent, () => false));
              const restored = await restoreModelPlan(submission, recovery, definition,
                first.restored.input.snapshot!.request_value_policy_binding_sha256, signal);
              if (restored.kind !== 'ready') throw clientOperationError('ClientModelProviderSelectionUnavailable');
              const {prepared, plan} = restored;
              const binding = publisherBinding(recovery.definition);
              const [journalOriginal, accepted, retention, dataPolicyCid, waitingDefinition] =
                control.withNodeEffectCompiledRun(plan.compiled, compiled => {
                  const publication = checked(runtime.clientSelectNodeDirectModelPublication(original, policy, compiled, binding, nested));
                  return [runtimeField(publication, 0) as NodeModelJournalOriginal, runtimeField(publication, 1) as object,
                    control.describeNodeRetainedModelResultPolicy(runtimeField(publication, 2)),
                    runtimeField(publication, 3) as string,
                    runtimeUnboxedReferenceOption(runtimeField(publication, 4)) as object | undefined] as const;
                });
              originalForStop = journalOriginal;
              const sourceCaptures = recovery.source_backed
                ? bindSourceCapturesForRun(ref, {...journalOriginal, current: checkCurrent, fundBody: body, fundRun: run}, assertCurrent)
                : undefined;
              const runEvidence = bindNodeModelRunEvidence(moon, local.journal, journalOriginal,
                {current: checkCurrent, fundBody: body, fundRun: run}, control, withModelEvidenceKey, construction);
              type SelectModel = NonNullable<Parameters<NonNullable<typeof execute>>[0]['selectModelJournal']>;
              const ports: ReturnType<SelectModel>[] = [];
              const selectModelJournal: SelectModel = Object.assign(({preparedCallSet, boundScope, scope: selectedScope,
                review, coversCapturedInputWorkspace}: Parameters<SelectModel>[0]) => {
                const calls = bindNodeModelContinuationCalls(moon, local.journal, {...journalOriginal, current: checkCurrent,
                  fundBody: body, fundRun: run, fundEntry: bytes => nested(bytes, 12, 2), maxScopeBytes: BigInt(MAX_MODEL_INPUT_BYTES)},
                preparedCallSet, journalOriginal.publication, selectedScope.identity, withModelEvidenceKey,
                construction, bytes => nested(bytes, 48, 4), undefined, proof => {
                  stoppedFailure = new SavedModelStop(proof);
                  throw stoppedFailure;
                }, withModelResourceCutEvidence, publicationEvidence);
                const input = bindNodeModelCapturedInput(moon, local.journal, journalOriginal, preparedCallSet,
                  {current: checkCurrent, fundBody: body, fundRun: run}, withCheckpointEvidenceKey, construction, use => {
                    if (!coversCapturedInputWorkspace(0n)) throw clientOperationError('InvalidModelInputCustody');
                    return workspace.withCaptureScratch(work, reserve =>
                      use(bytes => bytes > 0n && bytes <= 2147483647n && reserve(Number(bytes))));
                  });
                const port = {...calls, runEvidence, retainModelInput: input.retainModelInput};
                const selected = checkpointSigning === undefined ? port : control.withCheckpointReview(review, admitted => ({...port,
                  modelWaitingCheckpoint: bindNodeModelWaitingCheckpoint(moon, local.journal,
                    {compiled: journalOriginal.compiled, request: journalOriginal.request, definition: journalOriginal.definition,
                      waitingDefinition, scope: boundScope, review: admitted as object,
                      current: checkCurrent, fundBody: body, fundRun: run,
                      fundNested: nested, fundEvidence: construction}, withCheckpointEvidenceKey, now,
                    () => scheduleModelRecovery(Date.parse(now())))}));
                ports.push(selected);
                return selected;
              }, {readRunScopes: () => recovery.locations, restoredRunScopes: () => held,
                unresolved: () => ports.some(port => port.unresolved())});
              const publicationCurrent = () => checkCurrent() && moon.clientAuthorizeNodeLocalSubmission(local.policy.original,
                currentAccount(), sourceProfile?.realizationKey ?? REALIZATION_KEY) === true;
              const completeModelPublication: CompleteNodeValuesPublication = async (plan, execution, signal) => {
                const publicationPreflight = prepareCompletedEffectFreeRunPublication({store: local.publisher.view, control,
                  plan, publicationInventory: {...execution.publicationInventory,
                    programDefinitionCid: moon.clientProgramDefinitionCid(prepared)}});
                return publication.publishCompleted({accepted, control, now, signal,
                  principal: local.principal, connection: local.connection,
                  current: publicationCurrent, authorize: () => publicationCurrent(), retainPublisher() {},
                  execution: {...execution, publicationPreflight}, resource: undefined, resultSource: value => value,
                  bindStorage: local.publisher.bindPayloadStorage(moon, () => {
                    if (!publicationCurrent()) throw clientOperationError('ClientConnectionDenied');
                  }, body),
                });
              };
              try {
                const result = await execute!({store: local.publisher.view, preparedProgram: prepared, plan: plan as InstalledInferPlan, principalId: local.principal,
                  signal: physical.signal, retainExecution: physical.retainExecution, beginPhysicalWork: physical.beginPhysicalWork,
                  submission, existingModel: first, selectModelJournal, sourceCaptures, assertCurrent, completeModelPublication,
                  confirmSerializedSource: confirmSerializedModelSource(ref, prepared, plan.requestIdentity, checkCurrent, fund),
                  acceptedRetention: {dataPolicyCid, forPublication: () => retention}});
                stopped = undefined;
                return result;
              } catch (cause) {
                if (stoppedFailure === undefined) throw cause;
                let primary: unknown = cause;
                const wrappers = new Set<Error>();
                while (primary instanceof Error && !(primary instanceof SavedModelStop) && !wrappers.has(primary)) {
                  wrappers.add(primary);
                  primary = Object.getOwnPropertyDescriptor(primary, 'primaryFailure')?.value;
                }
                if (!(primary instanceof SavedModelStop) || primary !== stoppedFailure) throw cause;
                stopped = primary.proof();
                // Pending cleanup still belongs to the original failure handle.
                if (Object.getOwnPropertyDescriptor(cause as Error, 'cleanupPending')?.value === true) {
                  wrappedStop = cause;
                  throw cause;
                }
              } finally {
                unresolved = selectModelJournal.unresolved();
              }
            },
            async observeStopped() {
              if (stopped === undefined && !unresolved) {
                await observeRun({ref, principalId: local.principal, connection: connect});
                return;
              }
              if (originalForStop === undefined) throw clientOperationError('ClientModelRecoveryOriginalUnavailable');
              const stopWork = {...work};
              const stopCurrent = () => {
                current();
                local.publisher.authorityInScope();
                return hostConnection(stopWork);
              };
              workspace.begin(stopWork);
              let failure: unknown;
              try {
                const originalFund = bindNodeJournalReadFunding(workspace, stopWork);
                const saved = local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
                  if (policy === undefined) throw clientOperationError('ClientModelRecoveryOriginalUnavailable');
                  return readSaved(ref, rows, stopCurrent, originalFund, policy).original;
                }));
                const scopes = held.map(original => ({
                  scope_cid: original.scopeCid, slots: original.inventory.slots.length,
                }));
                const committed = checked(runtime.clientCommitRecoveredNodeDirectModelStop(local.journal.scopedFacts,
                  saved, stopped, originalForStop, scopes, now(), originalFund.body, () => {
                    if (!stopCurrent()) throw clientOperationError('ClientConnectionDenied');
                  }, (token: string, identity: string) =>
                    publicationStoreModule.originalLocalExecutionOwnerStopped(local.publisher.owner,
                      {token, identity}),
                  (retained: bigint, working: bigint) =>
                    retained <= working && originalFund.construction(working)));
                stoppedWriteAbsent = committed === false;
                if (committed !== true) throw clientOperationError('ModelStopWriteNotCommitted');
              } catch (cause) {failure = cause; throw cause;}
              finally {workspace.close(stopWork, failure);}
            },
          }));
        } catch (cause) {failure = cause; throw cause;}
        finally {
          for (const original of held) models!.release(original.restored.input);
          workspace.close(work, failure);
        }
      }
      function launch(runDefinitionCid: string) {
        const ref = {...scope, runDefinitionCid};
        const report = (cause: unknown) => {
          const failure = cause as ContinuationFailure;
          diagnostic('model_resume_failed', {ref, cause, code: failure?.code ?? failure?.message});
        };
        return retainModelResume(ref, () => open(ref).catch(cause => {
          // A malformed Entry still rejects the public wait. Other
          // recovery refusals leave the previously saved Run observable.
          if ((cause as ContinuationFailure)?.code === 'ModelCallEntryJournalOriginalUnavailable') throw cause;
          report(cause);
        })).catch(report);
      }
      // The approved Effect scheduler enters its dispatch before direct discovery.
      resumeOperations.retain(Promise.resolve().then(() => runtime.clientDriveNodeDirectModelRecovery(
        checkpointClock, localSqliteFormat.ordinaryReservationLimit,
        (after, limit) => checked(runtime.clientListNodeDirectModelRecovery(local.journal.scopedFacts,
          scope.namespaceId, scope.authorityScopeCid, after, limit)), launch))
        .catch(cause => diagnostic('model_resume_failed', {cause})));
    }
    const modelRetirementRuntime = moon as typeof moon & Readonly<{
      clientStartNodeOriginalModelRetirement(): object;
      clientListNodeSourceCaptureRecovery(journal: typeof local.journal.scopedFacts, after: string): unknown;
      clientSelectNodeSourceCaptureRecovery(loan: NodeSqliteRecordLoan, authorityScopeCid: string, runId: string,
        fund: ReturnType<typeof bindNodeJournalReadFunding>['body'],
        fundSubmission: ReturnType<typeof bindNodeJournalReadFunding>['submission']): unknown;
      clientAdvanceNodeOriginalModelRetirement(sweep: object, journal: typeof local.journal.scopedFacts,
        current: () => void, prepare: () => object,
        retire: (definition: string, after: string | undefined) => string | undefined,
        report: (definition: string | undefined, cause: unknown) => void): number;
    }>;
    const modelRetirement = modelRetirementRuntime.clientStartNodeOriginalModelRetirement();
    function withModelRetirementWork<Value>(runDefinitionCid: string,
      action: (work: HostRequest<'wait'>) => Value) {
      const work: HostRequest<'wait'> = {ref: {...scope, runDefinitionCid},
        principalId: local.principal, connection: recoveryConnection,
        since: null, until: null};
      workspace.begin(work);
      let failure: unknown;
      try {return action(work);}
      catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(work, failure);}
    }
    function withModelRetirementFunding<Value extends SynchronousRuntimeData>(work: HostRequest<'wait'>,
      action: (fund: (bytes: bigint) => boolean) => Value) {
      return workspace.withCaptureScratch(work, reserve => action(
        bytes => bytes > 0n && bytes <= 2147483647n && reserve(Number(bytes))));
    }
    const sourceRetirementRuntime = moon as Readonly<{
      clientNewNodeSourceCaptureRetirements(enabled: boolean): object;
      clientRetireNodeSourceCapture(owner: object, key: string, release: () => Promise<void>,
        report: (cause: unknown) => void): Promise<void>;
      clientRecoverNodeSourceCapturePage(owner: object, clock: object, ports: Readonly<{
        read_page: (after: string) => unknown; resolve_run: (runId: string) => unknown;
        retire_run: (definition: string) => Promise<void>;
        report_page: (cause: unknown) => void; report_run: (runId: string, cause: unknown) => void;
        report_retirement: (definition: string, cause: unknown) => void;
        retain: (operation: Promise<void>) => void;
      }>): void;
    }>;
    const sourceCaptureRetirements = sourceRetirementRuntime.clientNewNodeSourceCaptureRetirements(captureFiles !== undefined);
    async function releaseSourceCapture(ref: WireRunRef, cold: boolean) {
      if (captureFiles === undefined || captureStorage === undefined) return;
      if (dispatch.live(ref)) return;
      const work: HostRequest<'wait'> = {ref, principalId: local.principal, connection: recoveryConnection,
        since: null, until: null};
      const current = () => {captureStorage.assertCurrent(); return !dispatch.live(ref);};
      workspace.begin(work);
      let failure: unknown;
      try {
        const funding = bindNodeJournalReadFunding(workspace, work);
        const saved = local.journal.scopedFacts.read(rows =>
          local.journal.withPublisherInstallation(moon, (_, policy) => {
            if (policy === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
            return readSaved(ref, rows, current, funding, policy).original;
          }));
        const owner = cold ? undefined : publicationStoreModule.captureOriginalLocalExecutionOwner(local.publisher.owner);
        await retireNodeModelSourceCaptureFiles(moon, local.journal, saved, captureFiles,
          captureStorage.withKey, funding.construction, current, ref.namespaceId, cold,
          (token, identity) => publicationStoreModule.originalLocalExecutionOwnerStopped(local.publisher.owner, {token, identity}),
          owner === undefined ? undefined : {token: owner.token, anchor_identity: owner.identity});
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(work, failure);}
    }
    function reportSourceCaptureRetirementFailure(ref: WireRunRef,
        cause: unknown) {
      diagnostic('model_original_retirement_failed', {ref, cause:
        cause instanceof Error && 'code' in cause && cause.code === 'PublicationStoreCleanupPending'
          ? cause.cause : cause});
    }
    function retireSourceCapture(ref: WireRunRef, cold = false) {
      return sourceRetirementRuntime.clientRetireNodeSourceCapture(sourceCaptureRetirements, ref.runDefinitionCid,
        () => releaseSourceCapture(ref, cold), cause => reportSourceCaptureRetirementFailure(ref, cause));
    }
    function queueSourceCaptureRetirement(ref: WireRunRef) {
      if (captureFiles === undefined || captureStorage === undefined) return;
      const retire = () => retireSourceCapture(ref);
      resumeOperations.retain(Promise.resolve(dispatch.operation(ref)).then(retire, retire)
        .catch(cause => reportSourceCaptureRetirementFailure(ref, cause)));
    }
    function recoverSourceCapturePage() {
      sourceRetirementRuntime.clientRecoverNodeSourceCapturePage(sourceCaptureRetirements, checkpointClock, {
        read_page: after => checked(modelRetirementRuntime.clientListNodeSourceCaptureRecovery(local.journal.scopedFacts, after)),
        resolve_run: runId => withModelRetirementWork('', work => {
          const {body, submission} = bindNodeJournalReadFunding(workspace, work);
          return local.journal.scopedFacts.read(rows => checked(modelRetirementRuntime.clientSelectNodeSourceCaptureRecovery(
            rows.recordLoan(), scope.authorityScopeCid, runId, body, submission)) as SynchronousRuntimeData);
        }),
        retire_run: definition => retireSourceCapture({...scope, runDefinitionCid: definition}, true),
        report_page: cause => {diagnostic('model_original_retirement_failed', {cause});},
        report_run: (runId, cause) => {diagnostic('model_original_retirement_failed', {runId, cause});},
        report_retirement: (definition, cause) => reportSourceCaptureRetirementFailure({...scope, runDefinitionCid: definition}, cause),
        retain: resumeOperations.retain,
      });
    }
    const effectRetirementCurrent = (): undefined => {
      selectedJournalOwner.assertCurrent();
      local.publisher.authorityInScope();
      return undefined;
    };
    function reportEffectRetirementFailure(cause: unknown) {
      try {diagnostic('effect_capture_retirement_failed', {cause});}
      catch { /* Diagnostic delivery cannot prevent reclamation or closing the Store. */ }
    }
    const retirementPageRuntime = moon as Readonly<{
      clientDriveNodeEffectRetirementHoldings(holdings: readonly string[], validateSource: boolean,
        retire: (holding: string) => Promise<void>, report: (cause: unknown) => void): Promise<void>;
    }>;
    function retireEffectSourcePage(holdings: readonly string[], drainedOwner?: EffectRetirementOwner) {
      return retirementPageRuntime.clientDriveNodeEffectRetirementHoldings(holdings, true, async holding => {
        const work: HostRequest<'wait'> = {ref: {...scope, runDefinitionCid: ''},
          principalId: local.principal, connection: recoveryConnection,
          since: null, until: null};
        workspace.begin(work);
        let failure: unknown;
        try {
          const funding = bindNodeJournalReadFunding(workspace, work);
          const access = {current: () => {effectRetirementCurrent(); return true;},
            fund_body: funding.body, fund_run: funding.run, fund_nested: funding.nested,
            fund_construction: funding.construction, fund_submission: funding.submission};
          const storeAuthority = local.publisher.authorityInScope();
          const decisionScope = (installed: {original: object}) => ({
            namespace_id: scope.namespaceId, authority_scope_cid: scope.authorityScopeCid,
            store_authority_cid: storeAuthority, installed: installed.original,
            max_record_bytes: localContractLimits.maxWireBytes,
          });
          let selected: Readonly<{definition: object; request: object; locator: EffectCaptureLocator}> | undefined;
          let capture: Awaited<ReturnType<typeof recoverEffectCaptureOriginal>> | undefined;
          const originals = {
            features: installedEffectFeatures,
            fund_submission: funding.submission,
            with_captured_sources(locator: EffectCaptureLocator, original: unknown,
              apply: (sources: readonly unknown[]) => void) {
              if (capture === undefined || selected === undefined ||
                  !effectRetirementRuntime.clientMatchNodeEffectCaptureLocator(selected.locator, locator)) {
                throw clientOperationError('EffectCaptureCleanupPending');
              }
              const definition = control.describeNodeAdmittedRunDefinition(original);
              if (capture.admitted.chain.runDefinition.wire !== definition.wire) {
                throw clientOperationError('EffectCaptureCleanupPending');
              }
              return control.withNodeEffectRecoveryOriginals(capture.admitted, capture.sources.map(({source}) => source),
                (_preview, _capture, sourceOriginals) => apply(sourceOriginals));
            },
            fund_capture: funding.construction,
            live: (runDefinitionCid: string) => dispatch.operation({...scope, runDefinitionCid}) !== undefined,
            stopped: ({token, anchor_identity}: EffectRetirementOwner) =>
              publicationStoreModule.originalLocalExecutionOwnerStopped(local.publisher.owner,
                {token, identity: anchor_identity}),
            drained_owner: drainedOwner,
          };
          selected = local.journal.withPublisherInstallation(moon, (_, installed) => {
            if (installed === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
            return runtimeUnboxedReferenceOption(checked(effectRetirementRuntime.clientReadNodeEffectRetirementCapture(
              local.journal.scopedFacts, holding, decisionScope(installed), access, originals))) as typeof selected;
          });
          const reclaim = async () => {
            // Each reclamation uses a single-use physical reader.
            const reader = local.publisher.preparePayloadReader(effectRetirementCurrent);
            try {
              reader.withReclamation((files, fileRoot) =>
                local.journal.withPublisherInstallation(moon, (_, installed) => {
                  if (installed === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
                  checked(effectRetirementRuntime.clientRetireNodeEffectSourceHolding(local.journal.scopedFacts,
                    holding, decisionScope(installed), access, originals, files, fileRoot));
                }));
            } finally {
              if (!await reader.close()) throw clientOperationError('EffectCaptureCleanupPending');
            }
          };
          if (selected === undefined) await reclaim();
          else await withRetainedEffectCapture(selected, effectRetirementCurrent, original => {
            capture = original;
            return reclaim();
          }, true);
        } catch (cause) {
          failure = cause;
          reportEffectRetirementFailure(cause);
        } finally {workspace.close(work, failure);}
      }, reportEffectRetirementFailure);
    }
    function retireEffectCapturePage(holdings: readonly string[], drainedOwner?: EffectRetirementOwner) {
      return retirementPageRuntime.clientDriveNodeEffectRetirementHoldings(holdings, false, async key => {
        const work: HostRequest<'wait'> = {ref: {...scope, runDefinitionCid: ''},
          principalId: local.principal, connection: recoveryConnection, since: null, until: null};
        workspace.begin(work);
        let failure: unknown;
        try {
          const funding = bindNodeJournalReadFunding(workspace, work);
          const access = {current: () => {effectRetirementCurrent(); return true;},
            fund_body: funding.body, fund_run: funding.run, fund_nested: funding.nested,
            fund_construction: funding.construction, fund_submission: funding.submission};
          const storeAuthority = local.publisher.authorityInScope();
          const decisionScope = (installed: {original: object}) => ({
            namespace_id: scope.namespaceId, authority_scope_cid: scope.authorityScopeCid,
            store_authority_cid: storeAuthority, installed: installed.original,
            max_record_bytes: localContractLimits.maxWireBytes,
          });
          const originals = {
            features: installedEffectFeatures,
            fund_submission: funding.submission,
            fund_capture: funding.construction,
            live: (runDefinitionCid: string) => dispatch.operation({...scope, runDefinitionCid}) !== undefined,
            stopped: ({token, anchor_identity}: EffectRetirementOwner) =>
              publicationStoreModule.originalLocalExecutionOwnerStopped(local.publisher.owner,
                {token, identity: anchor_identity}),
            drained_owner: drainedOwner,
          };
          const selected = local.journal.withPublisherInstallation(moon, (_, installed) => {
            if (installed === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
            return runtimeUnboxedReferenceOption(checked(effectRetirementRuntime.clientSelectNodeEffectCaptureRetirement(
              local.journal.scopedFacts, key, decisionScope(installed), access, originals))) as Readonly<{
                original: object; definition: object; request: object; locator: EffectCaptureLocator;
              }> | undefined;
          });
          if (selected === undefined) return;
          const store = await (await prepareEffectPrivateEvidence()).effectCapture();
          const holding = (await store.inspectPhysicalHolding(selected.locator.holding_cid) ??
            await store.readPhysicalHoldingDeletion(selected.locator.holding_cid)) as EffectCaptureHolding | undefined;
          const needsOriginal = checked(effectRetirementRuntime.clientNodeEffectCaptureRetirementNeedsOriginal(
            selected, holding === undefined ? undefined : readEffectCaptureHolding(holding)));
          let reader: ReturnType<typeof local.publisher.preparePayloadReader> | undefined;
          const begin = (sources: readonly unknown[], capture?: object, dependencies: readonly unknown[] = []) =>
            local.journal.withPublisherInstallation(moon, (_, installed) => {
              if (installed === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
              return effectRetirementRuntime.clientBeginNodeEffectCaptureRetirement(local.journal.scopedFacts,
                selected.original, sources, capture, dependencies, decisionScope(installed), access, originals,
                (reclaim: (files: object, root: unknown) => void) => {
                  reader = local.publisher.preparePayloadReader(effectRetirementCurrent);
                  reader.withReclamation(reclaim);
                });
            });
          let retiring: object;
          try {
            retiring = needsOriginal
              ? await withRetainedEffectCapture(selected, effectRetirementCurrent, capture =>
                control.withNodeEffectRecoveryOriginals(capture.admitted, capture.sources.map(({source}) => source),
                  (_preview, original, sources) => {
                    const dependencies = control.capturedEffectDependencyPayloadBindings(
                      capture.admitted.capturedRun, capture.dependencyPayloads)
                      .map(value => ({...value, byte_count: BigInt(value.byte_count)}));
                    return begin(sources, original, dependencies);
                  }), true)
              : begin([]);
          } finally {
            if (reader !== undefined && !await reader.close()) throw clientOperationError('EffectCaptureCleanupPending');
          }
          if ((await store.retirePhysicalHolding(selected.locator.holding_cid)).cleanup.status().pending) {
            throw clientOperationError('EffectCaptureCleanupPending');
          }
          effectRetirementRuntime.clientFinishNodeEffectCaptureRetirement(local.journal.scopedFacts, retiring, access, originals);
        } catch (cause) {
          failure = cause;
          reportEffectRetirementFailure(cause);
        } finally {workspace.close(work, failure);}
      }, reportEffectRetirementFailure);
    }
    function retireModelOriginalsPage(at: string) {
      return modelRetirementRuntime.clientAdvanceNodeOriginalModelRetirement(
        modelRetirement, local.journal.scopedFacts,
        () => {local.publisher.authorityInScope();},
        () => withModelRetirementWork('', work =>
          withModelRetirementFunding(work, local.publisher.prepareOriginalModelRetirement)),
        (definition: string, after: string | undefined) => withModelRetirementWork(definition, work => {
          const funding = bindNodeJournalReadFunding(workspace, work);
          const saved = local.journal.scopedFacts.read(rows =>
            local.journal.withPublisherInstallation(moon, (_, policy) => {
              if (policy === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
              return readSaved(work.ref, rows, () => {
                local.publisher.authorityInScope();
                return true;
              }, funding, policy).original;
            }));
          return withModelRetirementFunding(work, fund =>
            local.publisher.retireOriginalModelStatePage(saved, at, after, fund));
        }),
        (definition: string | undefined, cause: unknown) => diagnostic('model_original_retirement_failed',
          definition === undefined ? {cause} : {ref: {...scope, runDefinitionCid: definition}, cause}));
    }
    const effectRetirementPorts: EffectRetirementPorts = {
      current: effectRetirementCurrent,
      retire_source: retireEffectSourcePage,
      retire_capture: retireEffectCapturePage,
      timer(delayMs, fire) {
        const timer = setTimeout(fire, delayMs);
        timer.unref();
        return () => clearTimeout(timer);
      },
    };
    type RecoveryWake = (observedAt: number) => void;
    type CheckpointRecoveryCandidate = Readonly<{target: ModelResumeTarget; ready_at_ms: bigint}>;
    type CheckpointRecoveryPage = Readonly<{next: string; effects: readonly CheckpointRecoveryCandidate[];
      targets: readonly CheckpointRecoveryCandidate[]; models: readonly CheckpointRecoveryCandidate[];
      waiting_reviews: readonly CheckpointRecoveryCandidate[]}>;
    const clockRuntime = moon as Readonly<{
      clientNewNodeCheckpointClock(ports: Readonly<{
        utc_now: () => string; monotonic_ms: () => number; timer: EffectRetirementPorts['timer'];
        retire_models: (utc: string) => number; recover_sources: () => void;
        recover_models: () => void; model_lease_ms: () => number; report_model_failure: (cause: unknown) => void;
      }>): object;
      clientStartNodeCheckpointClock(clock: object): void;
      clientScheduleNodeRunRecovery(clock: object, runDefinitionCid: string, at: number, resume: RecoveryWake): void;
      clientScheduleNodeModelRecovery(clock: object, at: number): void;
      clientNodeCheckpointRetryAt(at: number, leaseMs: number, leaseExpiresAt: number): number;
      clientRecoverNodeApprovedContinuations(clock: object, utc: string, recoverEffects: boolean, ports: Readonly<{
        read_page(after: string, waiting: (candidates: readonly CheckpointRecoveryCandidate[],
          close: (target: ModelResumeTarget) => void) => void): CheckpointRecoveryPage;
        schedule_model: (at: number) => void;
        launch_model: (target: ModelResumeTarget) => void;
        launch_effect: (target: ModelResumeTarget) => void;
        launch_target_read: (target: ModelResumeTarget) => void;
      }>): void;
      clientPrepareNodePublicationShutdown(clock: object, sources: object, ports: Readonly<{
        stop_decisions: () => void; stop_effect_retirement: () => void;
        drain_dispatch: () => Promise<void>; drain_resumes: () => Promise<void>;
        drain_effect_retirement: () => Promise<void>; stop_model_runtime: () => void;
        authorization_cleanup_pending: () => boolean; close_reads_pending: () => Promise<boolean>;
      }>): Promise<void>;
    }>;
    const checkpointClock = clockRuntime.clientNewNodeCheckpointClock({
      utc_now: now,
      monotonic_ms: () => performance.now(),
      timer: effectRetirementPorts.timer,
      retire_models: retireModelOriginalsPage,
      recover_sources: recoverSourceCapturePage,
      recover_models: () => recoverApprovedContinuations(false),
      model_lease_ms: () => checkpointLimits!.leaseMs,
      report_model_failure: cause => {diagnostic('model_recovery_failed', {cause});},
    });
    function scheduleCheckpointRecovery(key: string, at: number, resume: RecoveryWake) {
      clockRuntime.clientScheduleNodeRunRecovery(checkpointClock, key, at, resume);
    }
    function checkpointRecoveryRetryAt(at: number, leaseExpiresAt = at) {
      return clockRuntime.clientNodeCheckpointRetryAt(at, checkpointLimits!.leaseMs, leaseExpiresAt);
    }
    function scheduleModelRecovery(at: number) {
      clockRuntime.clientScheduleNodeModelRecovery(checkpointClock, at);
    }
    function recoverApprovedContinuations(recoverEffects: boolean) {
      if (authorization == null || checkpointSigning === undefined) return;
      const physical = observeOriginalLocalPublisherDatabase(local.publisher.view);
      const connection = recoveryConnection;
      const runtime = moon as typeof moon & Readonly<{
        clientCloseNodeWaitingCheckpoint(journal: typeof local.journal.scopedFacts, target: ModelResumeTarget,
          at: string, physicalStopConfirmed: boolean, access: object): unknown;
        clientReadNodeCheckpointResumePage(journal: typeof local.journal.scopedFacts, namespaceId: string,
          authorityScopeCid: string, storeAuthorityCid: string, device: bigint, inode: bigint, after: string,
          includeModel: boolean, access: object): unknown;
      }>;
      const at = now();
      clockRuntime.clientRecoverNodeApprovedContinuations(checkpointClock, at, recoverEffects, {
        read_page(after, waiting) {
          const work: HostRequest<'checkpoints'> = {principalId: local.principal, connection, after, limit: 16};
          workspace.begin(work);
          try {
            const {body, run, nested, construction, submission} = bindNodeJournalReadFunding(workspace, work);
            const access = {current() {current(); return true;}, fund_body: body, fund_run: run, fund_nested: nested, fund_construction: construction, fund_submission: submission};
            const page = checked(runtime.clientReadNodeCheckpointResumePage(local.journal.scopedFacts, scope.namespaceId,
              scope.authorityScopeCid, physical.authorityCid, physical.device, physical.inode, after, modelController !== undefined,
              access)) as CheckpointRecoveryPage;
            waiting(page.waiting_reviews, target => {
              const ref = {...scope, runDefinitionCid: target.run_definition_cid};
              const exit = checked(runtime.clientCloseNodeWaitingCheckpoint(local.journal.scopedFacts, target, at,
                dispatch.operation(ref) === undefined, access));
              if (runtimeField(exit, 1) === true) queueSourceCaptureRetirement(ref);
            });
            return page;
          } finally {workspace.close(work, undefined);}
        },
        schedule_model: scheduleModelRecovery,
        launch_model: target => {launchApprovedModel(target, connection);},
        launch_effect: target => {launchApprovedEffect(target, connection, resumeApprovedEffect);},
        launch_target_read: target => {launchApprovedEffect(target, connection, resumeApprovedTargetRead);},
      });
    }
    type CheckpointApproval = Readonly<{
      direct_original: boolean; actor_after_original: boolean; launch_after_answer: boolean;
    }>;
    type AnsweredCheckpoint = Readonly<{wire: string; committed_run_definition_cid?: string;
      resume_target?: EffectResumeTarget; model_resume_target?: ModelResumeTarget; target_resume_target?: EffectResumeTarget}>;
    const checkpointApproval: Readonly<{
      clientAdmitNodeCheckpointApproval(configured: boolean, hasSigning: boolean, hasLimits: boolean,
        answerer: () => boolean, retainedHttps: boolean, signedProfile: boolean, resumeAfterAnswer: boolean):
        CheckpointApproval | undefined;
      clientNodeCheckpointApprovalUsesEvidence(plan: CheckpointApproval, hasModel: boolean): boolean;
      clientRunNodeCheckpointApprovalBatch(plan: CheckpointApproval, items: readonly WireResolveItem[],
        resolve: (item: WireResolveItem) => AnsweredCheckpoint, observe: (cid: string) => void,
        launchEffect: (target: EffectResumeTarget) => void, launchTarget: (target: EffectResumeTarget) => void,
        launchModel: (target: ModelResumeTarget) => void, decode: (wire: string) => WireResolveResult): WireResolveResult[];
      clientOffersNodeLocalCheckpointAnswer(local: boolean, reviewer: boolean): boolean;
      clientAdmitsNodeLocalCheckpointSigning(configured: boolean, hasSigning: boolean, hasLimits: boolean,
        localPrincipal: boolean, hasResource: boolean, reader: () => boolean, answerer: () => boolean): boolean;
      clientNewNodeLocalCheckpointAnswer(): object;
      clientPrepareNodeLocalCheckpointAnswer(owner: object, prepareMetadata: () => void, prepareAnswer: () => void): void;
      clientRetireNodeLocalCheckpointAnswer(owner: object, release: () => void): void;
      clientMatchesNodeCheckpointSigningOriginal(stored: string, requested: string): boolean;
    }> = moon;
    async function resolveCheckpoints(request: HostRequest<'resolve'>) {
      const config = authorization;
      const plan = checkpointApproval.clientAdmitNodeCheckpointApproval(config != null,
        checkpointSigning !== undefined, checkpointLimits !== undefined,
        () => checkpointActors?.answerers.has(request.principalId) === true,
        retainedHttpsCheckpoints, checkpointProfile === 'combined-signed', checkpointLimits?.resumeAfterAnswer === true);
      if (plan === undefined) throw clientOperationError('CheckpointAnswerDenied');
      request.signal?.throwIfAborted();
      workspace.begin(request);
      let failure: unknown;
      try {
        type AnswerBinding = Readonly<{authorization_context_cid: string; environment_binding_cid: string}>;
        const resolveSigned = (authority: ReturnType<typeof signedCheckpointProofs>,
            binding?: AnswerBinding, assertAccountCurrent?: () => unknown) => {
          const {body, run, nested, construction, submission} = bindNodeJournalReadFunding(workspace, request);
          const original = observeOriginalLocalPublisherDatabase(local.publisher.view);
          const services = {
            access: {current() {
              request.signal?.throwIfAborted();
              current();
              assertAccountCurrent?.();
              return true;
            }, fund_body: body, fund_run: run, fund_nested: nested, fund_construction: construction, fund_submission: submission},
            select_reviewer: authority.selectReviewer, verify: authority.verify, attest: authority.attest, clock: now,
            actor_after_original: plan.actor_after_original,
          };
          type Storage = Parameters<Parameters<typeof withCheckpointEvidenceKey>[0]>[0] &
            Readonly<{fund: typeof construction}>;
          const runtime = moon as typeof moon & Readonly<{
            clientResolveNodeCheckpoint(journal: typeof local.journal.scopedFacts, namespaceId: string,
              authorityScopeCid: string, storeAuthorityCid: string, device: bigint, inode: bigint,
              resume: AnswerBinding | undefined, item: WireResolveItem, physical: typeof services,
              evidence: Storage | undefined, installedPolicy: object):
              AnsweredCheckpoint;
          }>;
          const resolve = (storage?: Storage) => ({results: checkpointApproval.clientRunNodeCheckpointApprovalBatch(
            plan, request.items, item => runtime.clientResolveNodeCheckpoint(local.journal.scopedFacts, scope.namespaceId,
              scope.authorityScopeCid, original.authorityCid, original.device, original.inode, binding, item, services, storage,
              local.policy.original),
            runDefinitionCid => {
              if (observation === undefined) return;
              try {observation.emit('approval', 'checkpoint_resolved', {ref: {...scope, runDefinitionCid}, outcome: 'committed'});}
              catch {observation.noteLoss();}
            },
            target => launchApprovedEffect(target, request.connection),
            target => launchApprovedEffect(target, request.connection, resumeApprovedTargetRead),
            target => launchApprovedModel(target, request.connection),
            wire => JSON.parse(wire) as WireResolveResult)});
          return checkpointApproval.clientNodeCheckpointApprovalUsesEvidence(plan, modelController !== undefined)
            ? withCheckpointEvidenceKey(evidence => resolve({...evidence, fund: construction})) : resolve();
        };
        if (plan.direct_original) {
          return await resolveSigned(signedCheckpointProofs(checkpointSigning!, request.principalId));
        }
        return await withCombinedCheckpointDecision(checkpointInstallation(config!), checkpointSigning!, request.principalId,
          authority => resolveSigned(authority, {authorization_context_cid: authority.binding.authorizationContextCid,
            environment_binding_cid: authority.binding.environmentBindingCid}, authority.assertCurrent));
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    }
    function installScopedCheckpointAnswer(): LocalCheckpointAnswer | undefined {
      if (!checkpointApproval.clientOffersNodeLocalCheckpointAnswer(mode === 'local', mockAccount?.reviewer !== undefined)) {
        return undefined;
      }
      const owner = checkpointApproval.clientNewNodeLocalCheckpointAnswer();
      let metadata: ReturnType<ReturnType<typeof runtimeCore>['localSigningMetadata']> | undefined;
      let answer: LocalCheckpointAnswer | undefined;
      retireLocalCheckpointAnswer = () => checkpointApproval.clientRetireNodeLocalCheckpointAnswer(owner, () => {
        metadata!.retireMetadataView();
        metadata = answer = undefined;
      });
      function prepareMetadata() {
        metadata = runtimeCore(moon).localSigningMetadata();
      }
      function prepareAnswer() {
        answer = createLocalCheckpointAnswer({
          moon, mockAccount: mockAccount!, store: local.publisher.view,
          authorityScopeCid: scope.authorityScopeCid, principalId: local.principal,
          metadata: metadata!, assertCurrent: current,
          async withSigningOriginal({principalId, summary, signingResource, signal}, consume) {
            const config = authorization;
            if (!checkpointApproval.clientAdmitsNodeLocalCheckpointSigning(config != null,
                checkpointSigning !== undefined, checkpointLimits !== undefined,
                principalId === local.principal, signingResource !== undefined,
                () => checkpointActors?.readers.has(principalId) === true,
                () => checkpointActors?.answerers.has(principalId) === true)) {
              throw clientOperationError('CheckpointAnswerDenied');
            }
            const work: HostRequest<'checkpoint-review'> = Object.freeze({
              connection: {mode: 'local' as const, owner: 'local' as const, consentRefs: [], runners: [], workspaceId},
              principalId, checkpointCid: summary.checkpointCid,
              maxBytes: checkpointLimits!.maxReviewBytes, signal,
            });
            workspace.begin(work);
            let failure: unknown;
            try {
              return await withCombinedCheckpointDecision(checkpointInstallation(config!), checkpointSigning!, principalId, async authority => {
                const policyCurrent = await authority.authorizeLocalSigning(signingResource!, summary.checkpointCid, signal);
                const assertCurrent = () => {
                  signal?.throwIfAborted();
                  current();
                  local.publisher.authorityInScope();
                  policyCurrent();
                  return undefined;
                };
                const {body, run, nested, construction, submission} = bindNodeJournalReadFunding(workspace, work);
                const access = {current() {assertCurrent(); return true;},
                  fund_body: body, fund_run: run, fund_nested: nested,
                  fund_construction: construction, fund_submission: submission};
                const physical = observeOriginalLocalPublisherDatabase(local.publisher.view);
                const binding = {authorization_context_cid: authority.binding.authorizationContextCid,
                  environment_binding_cid: authority.binding.environmentBindingCid};
                type SigningOriginal = Readonly<{original: Readonly<{
                  request: unknown; definition: unknown; checkpoint: Readonly<{wire: string}>;
                  materials: Readonly<{submission_reference: string}>;
                }>; summary_wire: string; capture: EffectCaptureLocator}>;
                const selected = await withCheckpointEvidenceKey(evidence => {
                  const storage = {...evidence, fund: construction};
                  const runtime = moon as typeof moon & Readonly<{
                    clientReadNodeEffectSigningOriginal(journal: typeof local.journal.scopedFacts,
                      namespaceId: string, authorityScopeCid: string, storeAuthorityCid: string, device: bigint, inode: bigint,
                      checkpointId: string, checkpointCid: string, original: typeof binding,
                      services: typeof access, evidence: typeof storage, clock: typeof now): unknown;
                  }>;
                  return checked(runtime.clientReadNodeEffectSigningOriginal(local.journal.scopedFacts, scope.namespaceId,
                    scope.authorityScopeCid, physical.authorityCid, physical.device, physical.inode,
                    summary.checkpointId, summary.checkpointCid, binding, access, storage, now)) as SigningOriginal;
                });
                if (!checkpointApproval.clientMatchesNodeCheckpointSigningOriginal(
                    canonicalValueJson(JSON.parse(selected.summary_wire), {dataKeys: true}),
                    canonicalValueJson(summary, {dataKeys: true}))) throw clientOperationError('LocalSigningOriginalConflict');
                const original = selected.original;
                const definition = control.describeNodeAdmittedRunDefinition(original.definition);
                return withRetainedEffectCapture({definition: original.definition, request: original.request,
                  locator: selected.capture}, assertCurrent, capture => {
                  const {invocation, preview} = capture.admitted;
                  if (!checkpointApproval.clientMatchesNodeCheckpointSigningOriginal(
                      control.effectComputationPreviewSemanticCid(preview), summary.requiredArtifact.cid)) {
                    throw clientOperationError('LocalSigningOriginalConflict');
                  }
                  const runtime = moon as typeof moon & Readonly<{
                    clientAdmitNodeEffectSigningMaterials(selected: SigningOriginal, ...features: typeof installedEffectFeatures): unknown;
                    clientBindNodeEffectSigningRecords(journal: typeof local.journal.scopedFacts,
                      selected: SigningOriginal, services: typeof access): Readonly<{
                      read(): string | undefined;
                      replace(previous: string | undefined, next: string): string;
                    }>;
                  }>;
                  const materials = checked(runtime.clientAdmitNodeEffectSigningMaterials(selected, ...installedEffectFeatures));
                  const records = runtime.clientBindNodeEffectSigningRecords(local.journal.scopedFacts, selected, access);
                  return consume({view: {runDefinitionCid: definition.identity, requiredArtifact: summary.requiredArtifact},
                    wire: original.checkpoint.wire, configurationCid: authority.configurationCid, assertCurrent}, {
                    localSigningRecord: () => records.read(),
                    transitionLocalSigningRecord: (_, previous, next) => records.replace(previous, next),
                  }, {materials, referenceWire: original.materials.submission_reference,
                    requestIdentity: original.request, invocation, assertCurrent});
                });
              });
            } catch (cause) {failure = cause; throw cause;}
            finally {workspace.close(work, failure);}
          },
        });
      }
      return (summary, decision, signal) => {
        checkpointApproval.clientPrepareNodeLocalCheckpointAnswer(owner, prepareMetadata, prepareAnswer);
        return answer!(summary, decision, signal);
      };
    }
    const answerScopedCheckpoint = installScopedCheckpointAnswer();
    type CancellationAttempt = ReturnType<typeof cancellation.cancel>;
    type CancellationLookup = ReturnType<typeof cancellation.lookup>;
    type RequestCancellation = ReturnType<typeof cancellation.cancelRequest>;
    const cancellationOperations: Readonly<{
      clientRunNodeHostCancellation(current: () => boolean, attempt: HostRequest<'cancel'>['attemptRef'],
        denied: () => never, write: () => CancellationAttempt,
        observe: (accepted: Extract<CancellationAttempt, {kind: 'accepted' | 'already_satisfied'}>) => void): CancellationAttempt;
      clientLookupNodeHostCancellation(current: () => boolean, denied: () => never,
        read: () => CancellationLookup): CancellationLookup;
      clientRunNodeHostRequestCancellation(current: () => boolean, denied: () => never,
        write: () => RequestCancellation): RequestCancellation;
      clientFinishNodeHostCancellation(closedWaitingCheckpoint: boolean, pendingEffect: EffectResumeTarget | undefined,
        stop: () => void, retire: () => void, launch: (pending: EffectResumeTarget) => void): void;
    }> = moon;
    function withCancellation<Value>(request: CancellationRequest, current: () => boolean,
        use: (original: Readonly<{
      target: Readonly<WireRunRef & {cancelId: string; expectedRevision: number}>;
      fund: Parameters<typeof cancellation.lookup>[1];
      current(): boolean;
    }>) => Value) {
      const target = Object.freeze({...request.ref, cancelId: request.cancelId, expectedRevision: request.expectedRevision});
      workspace.begin(request);
      let failure: unknown;
      try {
        return use({target, current, fund: {...bindNodeJournalReadFunding(workspace, request),
          encode: (bytes, nodes, depth) => workspace.journalConstruction(request, bytes, nodes, depth)}});
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    }
    function finishCancellation(connection: WireConnection, ref: WireRunRef,
      closedWaitingCheckpoint: boolean, pendingEffect?: EffectResumeTarget) {
      cancellationOperations.clientFinishNodeHostCancellation(closedWaitingCheckpoint, pendingEffect,
        () => dispatch.cancel(ref), () => queueSourceCaptureRetirement(ref),
        pending => launchApprovedEffect(pending, connection));
    }
    const resultObservation = bindInstalledResultObservation(preparation, observation);
    const hostOperations = {
      ...connectionPorts,
      captureResultObservation: resultObservation.captureResultObservation,
      check: combinedCheck, plan, staticEffectExplanation,
      discovery: sourceProfile?.discovery,
      submitIntent: request => withSubmissionWork(request, submission.submitAttempt),
      submitNamedIntent: request => withSubmissionWork(request, submission.submitNamedAttempt),
      lookupSubmission: request => withSubmissionWork(request, submission.lookupSubmission),
      lookupRequest: request => withSubmissionWork(request, submission.lookupRequest),
      cancel: request => {
        const authorized = cancellationCurrent(request);
        return cancellationOperations.clientRunNodeHostCancellation(authorized, request.attemptRef,
          () => {throw clientOperationError('ClientCancellationDenied');},
          () => withCancellation(request, authorized, ({target, fund, current}) => {
            const observed = publication.withStoredPublicationObservation(request.ref, current, fund, () => true);
            return cancellation.cancel(target, request.attemptRef.attemptId, fund, current,
              {terminal: observed.stored.kind === 'found', withCurrent: observed.withCurrent}, now(),
              dispatch.operation(request.ref) === undefined,
              (closed, pending) => finishCancellation(request.connection, request.ref, closed, pending));
          }),
          ({cancellation: {ref, revision}}) => observation?.emit('run', 'cancellation_requested', {ref, revision}));
      },
      cancelRequest: request => {
        const authorized = cancellationCurrent(request);
        return cancellationOperations.clientRunNodeHostRequestCancellation(authorized,
          () => {throw clientOperationError('ClientRequestCancellationDenied');}, () => {
            workspace.begin(request);
            let failure: unknown;
            try {
              const fund = {...bindNodeJournalReadFunding(workspace, request),
                encode: (bytes: number, nodes: number, depth: number) => workspace.journalConstruction(request, bytes, nodes, depth)};
              const retained = moon.clientBindNodeValuesRetainedRead(local.policy.original, fund.nested, fund.construction);
              return cancellation.cancelRequest(scope, request.requestId, fund, authorized, retained,
                (run, rows, live) => publication.observeRequestCancellationTerminal(run, rows, live, fund),
                now(), ref => dispatch.operation(ref) === undefined,
                (ref, closed, pending) => finishCancellation(request.connection, ref, closed, pending));
            } catch (cause) {failure = cause; throw cause;}
            finally {workspace.close(request, failure);}
          });
      },
      lookupCancellation: request => {
        const authorized = cancellationCurrent(request);
        return cancellationOperations.clientLookupNodeHostCancellation(authorized,
          () => {throw clientOperationError('ClientCancellationDenied');},
          () => withCancellation(request, authorized, ({target, fund, current}) => cancellation.lookup(target, fund, current)));
      },
      async attach(request) {
        request.signal?.throwIfAborted();
        const operation = Object.freeze({principalId: request.principalId, indexKey: request.ref, purpose: 'inspect'});
        const originalOperation = installation.retainedStandardSourceAdopted ? operation : undefined;
        if (originalOperation !== undefined && await readAuthorization.run(operation, originalOperation) !== true) {
          throw clientOperationError('ClientConnectionDenied');
        }
        workspace.begin(request);
        let failure;
        try {
          const attach = installNodeValuesRunAttach<WireConnection>({
            moon, journal: local.journal, fund: bindNodeJournalReadFunding(workspace, request),
            authorizedScope: readScope,
            current(input) {
              request.signal?.throwIfAborted();
              return readConnection(input) && readAuthorization.runCurrent(operation, originalOperation) === true;
            },
            authorizeRun: () => readAuthorization.run(operation, originalOperation),
          });
          return await attach(request);
        } catch (cause) { failure = cause; throw cause; }
        finally { workspace.close(request, failure); }
      },
      observeRun: request => observeRun(request, undefined, retainedHttpsReadOnly ? true : undefined),
      reconcile: reconcileCombinedRun,
      checkpoints,
      checkpointReview,
      resolve: resolveCheckpoints,
      observeOwners: request => withRunMetadata(request, owner => owner.observe(request)),
      runExplanation: valuesExplanation(false),
      runExplanationContext: valuesExplanation(true),
      lookupControlOperation: combinedControlHistory,
      ...(combinedResumeRun === undefined ? {} : {resumeRun: combinedResumeRun, runSample: combinedRunSample}),
      runPlan: request => withRunMetadata(request, owner => installClientRunPlan({control,
        authorize: owner.authorize, lookupOriginal() {
          const evidence = owner.read('plan');
          return {runDefinition: control.admit('run_definition', evidence.definitionWire, request),
            programDefinitionCid: evidence.programDefinitionCid, runAdmissionEvidence: evidence};
        }})(request)),
      inspectRun: (request, consume) => withRunMetadata(request, owner => installClientRunInspect({control,
        projection: moon.clientNodeInspectProjection(),
        selectOriginal: moon.clientNodeInspectRun,
        authorize: owner.authorize, authorizeCurrent: owner.current, observeOwners: owner.observe,
        lookupOriginal() {
          const evidence = owner.read();
          return {runDefinition: control.admit('run_definition', evidence.definitionWire, request), runAdmissionEvidence: evidence,
            ...(evidence.hasDebugPark ? {inspectPark: owner.inspectPark} : {})};
        }})(request, consume)),
      async wait(request) {
        if (retainedHttpsReadOnly) return observeRun(request, undefined, true);
        const facts = Object.freeze({principalId: request.principalId, indexKey: request.ref, purpose: 'inspect'});
        const outcome = await moon.clientNodeWaitRun(request, async () =>
          readConnection(request) && await readAuthorization.run(facts, facts) === true,
        // A configured Source wait also observes the provider's physical stop.
        () => approvedModelResume(request.ref) ??
          (configuredSourceOnly ? dispatch.operation(request.ref) : dispatch.waitForPublication(request.ref)),
        async () => {
          await dispatch.settleCredentialRefusal(request.ref);
        },
        () => observeRun(request, undefined, undefined, true));
        if ('state' in outcome) return outcome.state;
        throw outcome.failure;
      },
      describeResult: installNodeValuesResultDescription({
        describe: moon.clientNodeDescribeResult,
        read: publication.describeResultWire, authorization: selectedAuthorization, now, limits,
        maximumBytes: localOutputLimits.maxWireBytes, workspace,
      }),
      deliveryAttempt: installNodeValuesDeliveryAttempt({
        read: publication.readDeliveryAttemptWire, authorization: selectedAuthorization, now, workspace,
      }),
      deliverResult: installNodeValuesResultDelivery({
        publication, authorization: selectedAuthorization, now,
        prepareReader: local.publisher.preparePayloadReader, workspace, limits, frameLimits,
        payloadLimits: {maxFileBytes: hostResultStorePolicy.maxObjectBytes, maxReadBytes: hostResultStorePolicy.maxObjectBytes,
          windowBytes: Math.min(physicalContentReadWindowBytes, limits.maxWireBytes)},
      }),
      observe: diagnostic,
    } satisfies HttpHost['hostOperations'];
    const lifespan = {
      diagnostic, observation,
      sourceProfile, installedEffect,
      initialControl: preparation.initialControl, retireModelRuntime,
      prepareShutdown() {
        return clockRuntime.clientPrepareNodePublicationShutdown(checkpointClock, sourceCaptureRetirements, {
          stop_decisions: () => {installedDecider?.decisionBudget.close();},
          stop_effect_retirement: () => effectRetirementRuntime.clientStopNodeEffectRetirement(effectRetirement),
          drain_dispatch: () => dispatch.drain(observation?.waitForDeliveries),
          drain_resumes: () => resumeOperations.drain(approvedModelResumeCompletions()),
          drain_effect_retirement: () => effectRetirementRuntime.clientDrainNodeEffectRetirement(
            effectRetirement, effectRetirementPorts, () => {
              const owner = publicationStoreModule.captureOriginalLocalExecutionOwner(local.publisher.owner);
              return {token: owner.token, anchor_identity: owner.identity};
            }),
          stop_model_runtime: () => {modelRuntimeClosing = true;},
          authorization_cleanup_pending: () => installedDecider?.decisionBudget.cleanupPending() ?? false,
          close_reads_pending: async () => (await workspace.closeAll()).pending,
        });
      },
      closeRequestJournal: closeValuesJournal,
      closePublicationStore: local.publisher.view.close,
    };
    if (!retainedHttpsCheckpoints && !retainedHttpsReadOnly) {
      await effectRetirementRuntime.clientStartNodeEffectRetirement(effectRetirement, effectRetirementPorts);
      recoverApprovedContinuations(true);
      recoverDirectModels();
      clockRuntime.clientStartNodeCheckpointClock(checkpointClock);
    }
    return {hostOperations, lifespan, answerScopedCheckpoint, inspectAcquisition,
      ingress: {...localConnectionPorts, ...hostOperations, ...resultObservation}};
    }
    if (!deferPublication) {
      const {hostOperations, lifespan, answerScopedCheckpoint, inspectAcquisition, ingress} = await initializeCanonicalPublication();
      if (mode === 'remote') return Object.assign(host, lifespan, {
        hostOperations,
        inspectAcquisition: configuredSourceOnly ? inspectAcquisition : async () => {
          throw new Error('AcquisitionInspectionDenied');
        },
      });
      const port = bindInstalledLocalPort(requestPreparation, [ingress],
        {answerCheckpoint: retainedHttpsReadOnly ? undefined : answerScopedCheckpoint, withOperation});
      return Object.assign(host, lifespan, {port});
    }
    let publicationFlight: ReturnType<typeof initializeCanonicalPublication> | undefined;
    let active: Awaited<ReturnType<typeof initializeCanonicalPublication>> | undefined;
    function activatePublication() {
      current();
      return publicationFlight ??= initializeCanonicalPublication().then(result => {
        active = result;
        return result;
      });
    }
    if (effectRetirementRuntime.clientProbeNodeEffectRetirement(effectRetirement)) await activatePublication();
    const port = bindInstalledLocalPort(requestPreparation, [localConnectionPorts,
      async (_, perform) => perform((await activatePublication()).ingress), () => active?.ingress], {
      withOperation,
      answerCheckpoint: checkpointSigning === undefined ? undefined : async (...args) => {
        const answer = (await activatePublication()).answerScopedCheckpoint;
        if (answer === undefined) throw clientOperationError('CheckpointSignerUnavailable');
        return answer(...args);
      },
    });
    return Object.assign(host, {port, sourceProfile, installedEffect, observation,
      initialControl: preparation.initialControl, retireModelRuntime,
      async prepareShutdown() {
        modelRuntimeClosing = true;
        if (publicationFlight !== undefined) {
          // Activation returns its rejection to the requester. Shutdown waits for custody transfer, then the original Journal closes any Publisher already opened.
          await Promise.allSettled([publicationFlight]);
        }
        await active?.lifespan.prepareShutdown();
      },
      closeRequestJournal: closeValuesJournal,
      closePublicationStore: () => active?.lifespan.closePublicationStore(),
      diagnostic,
    });
  }
  throw clientOperationError('ClientExecutionProfileUnsupported');
  } catch (cause) {
    modelRuntimeClosing = true;
    // Retain the same original failure/child and Host reference finalizer,
    // including readonly exceptions and partial nominal retirement.
    // The original initializer (including its pending physical child) closes
    // first, then the same installation control, then runtime references.
    if (preparation === undefined) {
      throw retainInstalledHostRuntimeFailure(cause, retireModelRuntime);
    }
    const failure = await retainInstalledHostInitializationFailure(cause,
      {initialControl: preparation.initialControl});
    const retained = retainInstalledHostRuntimeFailure(failure, retireModelRuntime);
    // The retained Local reader exposes its original Journal refusal once
    // cleanup completes. Other Journal acquisition failures keep the Host wrapper.
    if (retained === failure && failure.cleanupHandle.status().pending === false) {
      throw !openingRetainedLocalEffectJournal && isCanonicalJournalOpenFailure(cause) ? failure : cause;
    }
    throw retained;
  }
}

// This HTTP ingress uses the installed Host's common owner and physical
// services. Embedded Local continues to use the in-process port above.
//
// `authorization` installs Run-acceptance protection for the Host's Site:
// {accountConfig | accountConfiguration, reviewers: [{keyId, reviewerId,
// principalId, publicKey}], reviewReaders: [principal], hostKey: {keyId,
// privateKey}, siteKey?, decide?, answeringAuthorities?, checkpointTtlMs?,
// leaseMs?, maxReviewBytes?, resumeAfterAnswer?, sweepPage?, observe?,
// faultInjection?}.
// Approved requests are resumed at Host start and, unless
// `resumeAfterAnswer` is false, after an answer is stored; each sweep step
// handles at most `sweepPage` items and continues until none remain.
// `observe(step, detail)` is bounded best-effort diagnostics and cannot stop
// execution. `faultInjection(step, detail)` is an explicit awaited test hook;
// `beforeDispatch` remains a required execution barrier. A Host without an
// Account publishes no submission epoch. Static operations and registered
// Checkpoint readers keep their existing entry authorization.
export function openInstalledRemoteHttpHost(options: InstalledRemoteHostOptions) {
  return openPreparedInstalledHost(options, 'remote');
}

function installedRemoteHttpTransport(host: HttpHost, {authenticate, loopbackHttp, maxRequestBytes}: HttpTransportOptions,
    shutdown: ReturnType<typeof installedHostShutdown>, prepareRequest: HttpOperations['prepareRequest']) {
  const handle = createClientHttpHandler({
    ...host.hostOperations, authenticate, maxRequestBytes, loopbackHttp, prepareRequest,
  });
  // A request's handling can outlive its response: a Result read records
  // its delivery attempt after the last bytes are sent. Close waits for
  // every request still being handled; once closing, new requests are
  // refused before they touch the Store.
  const handling = new Set<Promise<unknown>>();
  const progress = httpsListenerProgress();
  return Object.freeze({
    handler(request: Parameters<HttpRequestHandler>[0], response: Parameters<HttpRequestHandler>[1]) {
      if (!progress.accepting()) {
        startResponse(response, 503, {'content-type': 'application/json'});
        finishResponse(response, JSON.stringify({code: 'ClientHostClosing'}));
        return Promise.resolve();
      }
      const handled = Promise.resolve(host.observation === undefined
        ? handle(request, response) : host.observation.run('http',
          observationTraceParent(request.headers as Parameters<typeof observationTraceParent>[0]), () => handle(request, response),
          {http: {method: request.method, response}}));
      handling.add(handled);
      handled.finally(() => handling.delete(handled)).catch(() => {});
      return handled;
    },
    inspectAcquisition: host.inspectAcquisition,
    observationStatus: () => host.observation?.status(),
    // Stop accepting requests and wait for those being handled, stop
    // starting resumes, let running dispatches finish and record their
    // ends, settle retention, then release the journals and the Store
    // owner. Returns what remains for the next owner instead of hiding it.
    async close() {
      progress.stopAdmission();
      while (progress.draining(handling.size)) {
        await Promise.allSettled([...handling]);
      }
      const result = await shutdown.close();
      // Failed shutdown still owns retryable physical cleanup. Keep its
      // bounded observation alive until those owners confirm final release.
      return Object.freeze({...result,
        diagnosticDeliveryPending: host.diagnostic.status().active !== 0});
    },
  });
}

function localPublicationStoreAuthorityCid(root: string, principalId: string) {
  return cid({version: 'actql-local-store-owner/0.1', root, principalId});
}

// Connector publication prepares the canonical root. Host startup adopts the
// Account and private evidence key when it opens the Run Journal.
async function preparePublicationRoot(root: string, profilePath: unknown) {
  const host = {};
  const journal = prepareOrdinaryHostJournal({host, installation: {root}, generation: host});
  const closeJournal = originalInitialControlClose(journal);
  try {
    const files = typeof profilePath === 'string' ? [profilePath] : [];
    if (await journal.prepareCanonicalRoot({kind: 'configured', files}) !== 'fresh') {
      throw clientOperationError('UnknownHostRootFormat');
    }
    journal.assertInitializationCurrent();
    await closeJournal();
    return await import(runtimeUrl.href);
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {journal, closeJournal});
  }
}

// Publish the installed source's declaration for a Host state directory
// (the embedded Local Host's by default) from its source profile
// (`ACTQL_LOCAL_SOURCE_PROFILE` by default). This is the explicit step a Host
// start restores without provider I/O.
export async function publishInstalledSource({sourceProfilePath, directory,
  resolveSourceSecret, signal, connectorTable}: PublishSourceOptions = {}) {
  if (connectorTable !== undefined) assertInstalledConnectorTable(connectorTable);
  const root = directory === undefined ? localStateRoot() : resolve(directory);
  const principalId = userInfo().username;
  const profilePath = sourceProfilePath ?? process.env.ACTQL_LOCAL_SOURCE_PROFILE;
  const moon = await preparePublicationRoot(root, profilePath);
  return publishInstalledSourceProfile(
    profilePath, {root,
      principalId, moon, runtimeUrl,
      resolveSecret: resolveSourceSecret, signal, connectorTable});
}

// Publish the installed Effect's generation (its declaration, execution
// Mappings and Check Environment) for a Host state directory (the embedded
// Local Host's by default) from its Effect profile
// (`ACTQL_LOCAL_EFFECT_PROFILE` by default). This is the explicit step a Host
// start restores without provider I/O.
export async function publishInstalledEffect({effectProfilePath, directory,
  resolveEffectSecret, signal, hostCapacityPolicy, hostLookupExecutionPolicy, connectorTable}: PublishEffectOptions = {}) {
  if (connectorTable !== undefined) assertInstalledConnectorTable(connectorTable);
  hostCapacityPolicy = snapshotHostCapacityPolicy(hostCapacityPolicy);
  hostLookupExecutionPolicy = snapshotHostLookupExecutionPolicy(hostLookupExecutionPolicy);
  const root = directory === undefined ? localStateRoot() : resolve(directory);
  const principalId = userInfo().username;
  const profilePath = effectProfilePath ?? process.env.ACTQL_LOCAL_EFFECT_PROFILE;
  async function publish(moon: Awaited<ReturnType<typeof preparePublicationRoot>>) {
    const baseEnvironmentWire = selectInstalledHostEnvironment(moon, (await readFile(join(packageRoot,
      'spec/local-check-environment.json'), 'utf8')).trimEnd(), hostCapacityPolicy,
      hostLookupExecutionPolicy);
    return publishInstalledEffectProfile(
      profilePath, {root,
        principalId, moon, runtimeUrl,
        baseEnvironmentWire, resolveSecret: resolveEffectSecret, signal, connectorTable});
  }
  if (!hasCanonicalHostDatabase(root)) return publish(await preparePublicationRoot(root, profilePath));

  const host = {};
  const journal = prepareOrdinaryHostJournal({host, installation: {root}, generation: host});
  const closeJournal = originalInitialControlClose(journal);
  try {
    const moon = await import(runtimeUrl.href);
    await journal.openRetainedPublicationJournal(moon, principalId);
    const published = await publish(moon);
    journal.assertInitializationCurrent();
    await closeJournal();
    return published;
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {journal, closeJournal});
  }
}

// Only the actual early startup captures this operation. It admits the selected
// raw Local connect/open input before invoking this receiver. This operation
// alone cannot manufacture that admission or inspect the caller's packet.
export function connectInitialControlHostPreparation(kind: unknown, rawInput: unknown) {
  if (kind === 'connect') return connectEmbeddedLocal(rawInput, 'connect');
  if (kind !== 'open') {
    throw clientOperationError('NodeInitialControlInputUnavailable');
  }
  return connectEmbeddedLocal(rawInput, 'open');
}

export function connectEmbeddedLocal(options: unknown, initialEntry?: 'connect'): Promise<EmbeddedClient>;
export function connectEmbeddedLocal(options: unknown, initialEntry: 'open'): Promise<OpenedEmbeddedClient>;
export function connectEmbeddedLocal(options: unknown, initialEntry: 'remote'): Promise<InstalledRemoteHost>;
export function connectEmbeddedLocal(options: unknown, initialEntry?: HostEntry) {
  return openPreparedInstalledHost(options, initialEntry);
}

// The same original Host, prior control and preparation bundle serve Local and
// Remote entry. Only Local discovers a Project or leases an in-process Client.
function openPreparedInstalledHost(options: unknown, initialEntry: 'remote'): Promise<InstalledRemoteHost>;
function openPreparedInstalledHost(options: unknown, initialEntry?: HostEntry):
  Promise<EmbeddedClient | OpenedEmbeddedClient | InstalledRemoteHost>;
async function openPreparedInstalledHost(options: unknown, initialEntry?: HostEntry) {
  // The actual Host generation and original installation are allocated here,
  // not reconstructed from a later view, Project DATA or current config. Their
  // minimal candidate record belongs to the selected prior startup envelope.
  const host = {};
  let originalInstallation: EmbeddedInstallation | undefined = {};
  let originals: HostStartupOriginals | undefined = Object.freeze({host, installation: originalInstallation,
    generation: host, supplier: openPreparedInstalledHost, moduleLifetime: import.meta});
  profiles.registerPreparation(host, originalInstallation, host);
  let control: HostInitialControl | undefined;
  let controlClose: HostInitialControl['close'] | undefined;
  let duty: ReturnType<HostInitialControl['retainPreparation']> | undefined;
  let observedClose: Readonly<{pending: boolean}> | undefined;
  let referenceRetirement: (() => void) | undefined;
  let moon: BootstrapRuntime | undefined;
  let project: Awaited<ReturnType<typeof loadInstalledProjectConfiguration>> | undefined;
  let projectProfile: ReturnType<typeof selectInstalledProjectProfile> | undefined;
  let mockPreparation: Awaited<ReturnType<typeof prepareInstalledProjectMock>> | undefined;
  let projectSourcePreparation: Awaited<ReturnType<typeof prepareInstalledProjectLocalFiles>> | undefined;
  let sourceManaged: ManagedSourceInstallation | undefined;
  let sourceManagedClose: ManagedSourceInstallation['close'] | undefined;
  let computeManaged: ManagedComputeInstallation | undefined;
  let computeManagedClose: ManagedComputeInstallation['close'] | undefined;
  let computeManagedFlight: Promise<ManagedComputeInstallation> | undefined;
  let resultReadWorkspace: ReturnType<typeof createLocalResultReadWorkspace> | undefined;
  let hostJournal: SelectedHostJournal | undefined;
  let hostJournalClose: SelectedHostJournal['close'] | undefined;
  let hostJournalOpenValues: SelectedHostJournal['openCanonicalValuesInstallation'] | undefined;
  let valuesInstallationFlight: ReturnType<OpenCanonicalValuesInstallation> | undefined;
  let valuesPublication: Awaited<ReturnType<Awaited<ReturnType<OpenCanonicalValuesInstallation>>['openPublisher']>> | undefined;
  let hostJournalCloseValues: SelectedHostJournal['closeValuesJournal'] | undefined;
  let closeSelectedValuesJournal: (() => Promise<Readonly<{pending: boolean}>>) | undefined;
  let hostJournalOwnership: SelectedHostJournal['publicationOwnership'] | undefined;
  let hostJournalFlight: Promise<SelectedHostJournal> | undefined;
  let hostJournalOpenAttempted = false;
  let mockAnswers: InstalledMockAnswers | undefined;
  let mockModelProfile: unknown;
  let mockModelProfileRetire: BootstrapRuntime['clientProgramRetireMockProfile'];
  let mockModelFlight: Promise<InstalledMockModels> | undefined;
  let adopted = false, referencesRetired = false;
  let hostInitialization: HostInitialization | undefined;
  let sourceInitializationServices: ReturnType<typeof createInstalledHostServices> | undefined;
  let sourceInitializationSelection: SourceInitializationSelection | undefined;
  const record: EmbeddedPreparationRecord = {};
  function assertSourceInitializationIdentity() {
    const selection = sourceInitializationSelection;
    if (selection === undefined) return;
    if (selection.runtime !== moon || selection.root !== originalInstallation!.root ||
        project !== undefined &&
          installedProjectOriginalsForRuntime(project, moon) !== selection.projectOriginal) {
      throw clientOperationError('ForeignInstalledSourceInitialization');
    }

  }
  function assertSourceInitializationSelection() {
    assertSourceInitializationIdentity();
    const selection = sourceInitializationSelection;
    if (selection?.hostCurrent !== undefined) selection.hostCurrent();
  }
  function retirePreparationReferences() {
    if (referencesRetired) return;
    // The Root can fail after its fixed callback retained a view but before
    // returning the Source installation to this caller. That same candidate
    // still owns its semantic references; do not abandon it on this path.
    const retainedMock = profiles.retainedMockPreparation(host, originalInstallation, host) as
      Readonly<{view: ProjectMockOriginal}> | undefined;
    (mockPreparation ?? retainedMock?.view)?.retire(moon);
    projectSourcePreparation?.retire(moon);
    // The Model owner can decline retirement while the original execution
    // still uses these answers. Keep every original and callback on failure;
    // Source, Journal, Promise settlement and process exit cannot ACK it.
    mockAnswers?.retire(moon);
    if (mockModelProfile !== undefined) {
      if (Reflect.apply(mockModelProfileRetire!, moon, [mockModelProfile]) !== true) {
        throw clientOperationError('InstalledMockModelCleanupPending');
      }
      mockModelProfile = mockModelProfileRetire = undefined;
    }
    mockAnswers = mockModelFlight = undefined;
    if (referenceRetirement !== undefined) referenceRetirement();
    else {
      projectProfile?.retire(moon);
      if (project !== undefined) retireInstalledProjectConfiguration(project, moon);
    }
    mockPreparation = projectSourcePreparation = projectProfile = project = moon = referenceRetirement = undefined;
    for (const key of Object.keys(record)) (record as Record<string, unknown>)[key] = undefined;
    // This private installation bag holds backreferences, not canonical DATA.
    // Its opaque identity remains the same for the original cleanup pair.
    for (const key of Object.keys(originalInstallation!)) (originalInstallation as Record<string, unknown>)[key] = undefined;
    duty?.releaseReferences(record);
    referencesRetired = true;
  }
  const initialControl = Object.freeze({async close() {
    if (observedClose !== undefined) return observedClose;
    if (valuesInstallationFlight !== undefined) {try {await valuesInstallationFlight;} catch {}}
    record.retireUndispatched?.();
    // Dispatch has stopped its actual computation/Effect children. Capture
    // decode custody still needs the original Store open for failed schemas
    // and retained result owners, and SAME live Run capacity before its parent
    // can retire. Never close Store/Journal first to manufacture their ACK.
    for (const run of record.computeLiveRuns ?? []) {
      if (run.preparationKind !== 'effect-capture-recovery' || run.closed) continue;
      if (run.selecting || run.resources === undefined || await run.resources.close() !== true) {
        throw clientOperationError('EffectCaptureResourceCleanupPending');
      }
    }
    for (const run of record.computeLiveRuns ?? []) {
      if (run.preparationKind === 'effect-capture-recovery') continue;
      if (run.contentCleanup !== undefined) {
        if (await run.contentCleanup.close() !== true || run.contentCleanup.cleanupPending()) {
          throw clientOperationError('InstalledContentPhysicalCleanupPending');
        }
      }
      if (run.finishRetirement !== undefined) {run.finishRetirement(); continue;}
      if (run.closed) continue;
      if (run.preparationKind === 'model-plan' || run.preparationKind === 'serialization-plan' ||
          run.preparationKind === 'keyed-content-plan' ||
          run.preparationKind === 'effect-plan' && (run.preparationFunded || run.requestInput !== undefined)) {
        const finish = preparation.retireManagedComputeRun(run.prepared!);
        finish?.();
        continue;
      }
      // Dispatch has closed its actual children before this initial duty.
      // Source-free Runs on either joint Source/Compute or Compute-only
      // installations retire before their same parent service can close.
      finishInstalledEffectModelScope(run, true, checked);
      if (run.value !== undefined) checked(Reflect.apply(run.retire!, run.runtime, [run.value]));
      else if (run.admission !== undefined) checked(Reflect.apply(run.cleanup!, run.runtime, [run.admission]));
      run.closed = true;
      run.preAdmissionRefusal = undefined;
    }
    if (sourceManaged !== undefined) {
      const observation = await Reflect.apply(sourceManagedClose!, sourceManaged, []);
      const pending = observation !== null && typeof observation === 'object'
        ? Object.getOwnPropertyDescriptor(observation, 'pending') : undefined;
      if (pending === undefined || !Object.hasOwn(pending, 'value') || pending.value !== false) {
        throw clientOperationError('InstalledSourcePreparationCleanupPending');
      }
      sourceManaged = sourceManagedClose = undefined;
    }
    if (computeManaged !== undefined) {
      // The acquired original survives a failed first callback observation.
      // An observed close is captured once and cannot be replaced during
      // another child's await. Closing the Journal is not this child's ACK.
      computeManagedClose ??= computeManaged.close;
      if (typeof computeManagedClose !== 'function') {
        throw clientOperationError('InstalledComputePreparationCleanupPending');
      }
      const observation = await Reflect.apply(computeManagedClose, computeManaged, []);
      const pending = observation !== null && typeof observation === 'object'
        ? Object.getOwnPropertyDescriptor(observation, 'pending') : undefined;
      if (pending === undefined || !Object.hasOwn(pending, 'value') || pending.value !== false) {
        throw clientOperationError('InstalledComputePreparationCleanupPending');
      }
      computeManaged = computeManagedClose = computeManagedFlight = undefined;
      record.computeManaged = undefined;
    }
    if (sourceInitializationServices !== undefined &&
        await closeInstalledAccountConstruction(sourceInitializationServices) !== true) {
      throw clientOperationError('AccountReadCleanupPending');
    }
    if (resultReadWorkspace !== undefined) {
      if ((await resultReadWorkspace.closeAll()).pending !== false) {
        throw clientOperationError('ResultReadCleanupPending');
      }
      resultReadWorkspace = undefined;
    }
    if (closeSelectedValuesJournal !== undefined) {
      if ((await closeSelectedValuesJournal()).pending !== false) {
        throw clientOperationError('InstalledHostJournalCleanupPending');
      }
      closeSelectedValuesJournal = undefined;
      valuesPublication = undefined;
    }
    if (hostJournal !== undefined) {
      // Capture a successfully observed callback/receiver once, before the
      // first invocation. An unobserved getter failure retains the original
      // holding and may be observed again by this same cleanup duty.
      hostJournalClose ??= hostJournal.close;
      if (typeof hostJournalClose !== 'function') {
        throw clientOperationError('HostJournalInstallationCleanupPending');
      }
      const observation = await Reflect.apply(hostJournalClose, hostJournal, []);
      const pending = observation !== null && typeof observation === 'object'
        ? Object.getOwnPropertyDescriptor(observation, 'pending') : undefined;
      if (pending === undefined || !Object.hasOwn(pending, 'value') || pending.value !== false) {
        throw clientOperationError('HostJournalInstallationCleanupPending');
      }
      hostJournal = hostJournalClose = hostJournalOwnership = undefined;
      hostJournalOpenValues = hostJournalCloseValues = undefined;
      valuesInstallationFlight = undefined;
      hostJournalFlight = undefined;
      record.hostJournal = undefined;
    }
    // Unconstructed declaration/Mapping contexts still belong to this SAME
    // initial Source material. Failure retirement ends their constructor duty,
    // never reports a metadata holder as a successfully installed adapter.
    await originalInstallation!.declaredFileInstallationInventory?.fail(
      clientOperationError('DeclaredFileInstallationClosed'));
    if (originalInstallation!.sourceCheckpointInventory !== undefined &&
        originalInstallation!.sourceCheckpointInventory.custody.retire() !== true) {
      throw clientOperationError('InstalledSourceCheckpointCleanupPending');
    }
    if (hostInitialization !== undefined) {
      if (sourceInitializationServices !== undefined &&
          retireInstalledSourceInitialization(sourceInitializationServices) !== true) {
        throw clientOperationError('InstalledSourceInitializationCleanupPending');
      }
      sourceInitializationServices = record.sourceInitializationServices = undefined;
      // Source close above must settle the SAME domain/borrow inventory. The
      // Core carrier refuses a still-live selected token, including zero bytes.
      closeHostInitializationPreparation(hostInitialization);
      hostInitialization = record.hostInitialization = undefined;
      sourceInitializationSelection = record.sourceInitializationSelection = undefined;
    }
    retirePreparationReferences();
    const observed = await Reflect.apply(controlClose! as () => Promise<Awaited<ReturnType<NonNullable<typeof controlClose>>>>, control, []);
    if (observed?.pending === false) {
      if (observedClose !== undefined) return observedClose;
      if (!adopted) profiles.retirePreparation(host, originalInstallation, host);
      // Retain the actual original observation, not a newly authored ACK.
      observedClose = observed;
      control = controlClose = originals = duty = undefined;
      originalInstallation = undefined;
    }
    return observed;
  }});
  function prepareEffectCaptureFrame(runtime: PreparationRuntime, request: EffectCaptureOptions['request'], definition: EffectDefinition,
      limits: EffectCaptureOptions['contractLimits'], managed: PreparedEffectCapture | undefined,
      originalCurrent: EffectCaptureOptions['assertCurrent'], retain: EffectCaptureOptions['retain'],
      assertHost: (originals: unknown) => void) {
    assertHost(originals);
    if (runtime !== moon || typeof originalCurrent !== 'function' || typeof retain !== 'function') {
      throw clientOperationError('EffectRecoveryResourcesUnavailable');
    }
    const liveRuns = record.computeLiveRuns ??= new Set();
    if (liveRuns.size >= 4096) throw clientOperationError('InstalledComputeRunLimit');
    if (managed !== undefined && (record.computeRuns?.get(managed.prepared as object) !== managed ||
        !liveRuns.has(managed) || managed.runtime !== runtime || managed.closed ||
        runtime.clientRequestRelation(request, managed.request) !== 1 ||
        runtime.strategyPublicationContractIdentity(managed.definitionOriginal?.definition) !== definition.identity)) {
      throw clientOperationError('ForeignInstalledEffectManagedRun');
    }
    const managedParent = managed?.value, managedPrepared = managed?.prepared;
    const managedRequest = managed?.request, managedDefinition = managed?.definitionOriginal?.definition;
    const entry: EffectCaptureFrame = {preparationKind:'effect-capture-recovery', resources:undefined,
      selecting:true, closed:false};
    liveRuns.add(entry);
    const current = (): undefined => {
      assertHost(originals);
      originalCurrent();
      if (record.computeLiveRuns !== liveRuns || !liveRuns.has(entry) || entry.closed) {
        throw clientOperationError('ForeignEffectCaptureResources');
      }
      if (managed !== undefined && (preparation.effectManagedPlanRun(runtime,
          managedPrepared as object, managedRequest as object) !== managed || managed.value !== managedParent ||
          managed.prepared !== managedPrepared || managed.request !== managedRequest ||
          managed.definitionOriginal?.definition !== managedDefinition)) {
        throw clientOperationError('ForeignInstalledEffectManagedRun');
      }
    };
    try {
      return prepareEffectCaptureResources({moon:runtime,
        control:runtimeCore(runtime).publicationControl, request, runDefinition:definition,
        contractLimits:limits, managed: managed as EffectCaptureOptions['managed'], assertCurrent:current,
        retain(view) {entry.resources = view; retain(view);},
        retired:retireEffectCaptureResourceFrame.bind(undefined, record, liveRuns, entry)});
    } finally {entry.selecting = false;}
  }
  const preparation = Object.freeze({host, initialControl,
    modelSdkInstallation() {
      return readInitialControlInstallationModelSdk(control, originals) as ReturnType<EmbeddedHostPreparation['modelSdkInstallation']>;
    },
    selectSourceProfilePaths(options: Parameters<typeof installedSourcePaths>[0],
        fallback: Parameters<typeof installedSourcePaths>[1], root: string, principalId: string) {
      assertInitialControlHostPreparation(originals);
      // This same Host already selected its runtime and detached options.
      // Open no file: the original Source material owns only the pure path
      // snapshot here and retains failed construction through initial close.
      const services = preparation.sourceInitializationServices(moon!, root, principalId);
      const construct = captureSourceAliasConstruction(installedSourceConfigurationReader(services), moon);
      return installedSourcePaths(options, fallback, construct);
    },
    sourceInitializationServices(runtime: BootstrapRuntime, root: string, principalId: string, hostCurrent?: () => void) {
      assertInitialControlHostPreparation(originals);
      if (runtime !== moon || record.runtime !== runtime || root !== originalInstallation!.root ||
          typeof principalId !== 'string' || !principalId ||
          hostCurrent !== undefined && typeof hostCurrent !== 'function') {
        throw clientOperationError('ForeignInstalledSourceInitialization');
      }
      if (sourceInitializationSelection === undefined) {
        // Retain the actual tuple before parent/current callbacks. The first
        // identity read and later Source loaders borrow this SAME service.
        sourceInitializationSelection = {runtime, root, principalId,
          projectOriginal: project === undefined ? undefined :
            installedProjectOriginalsForRuntime(project, runtime), hostCurrent};
        record.sourceInitializationSelection = sourceInitializationSelection;
        const initialPreparation = preparation.hostInitializationPreparation(runtime);
        sourceInitializationServices = createInstalledHostServices({root, principalId,
          moon: runtime, initialPreparation, accountCurrent() {
            assertInitialControlInstallationCurrent(control, originals);
            assertSourceInitializationIdentity();
          }, assertCurrent() {
            assertInitialControlInstallationCurrent(control, originals);
            assertSourceInitializationSelection();
          }});
        record.sourceInitializationServices = sourceInitializationServices;
      } else {
        const selection = sourceInitializationSelection;
        if (selection.principalId !== principalId || selection.root !== root ||
            selection.runtime !== runtime || sourceInitializationServices === undefined ||
            hostCurrent !== undefined && selection.hostCurrent !== undefined &&
              selection.hostCurrent !== hostCurrent) {
          throw clientOperationError('ForeignInstalledSourceInitialization');
        }
        if (hostCurrent !== undefined) selection.hostCurrent = hostCurrent;
        assertInitialControlInstallationCurrent(control, originals);
        assertSourceInitializationSelection();
      }
      return sourceInitializationServices;
    },
    borrowSourceInitializationMaterial() {
      assertInitialControlHostPreparation(originals);
      if (sourceInitializationServices === undefined) return undefined;
      const context = originalInstallation!.closedValuesPreparationContext;
      if (context === undefined) throw clientOperationError('InstalledSourceInitializationPending');
      return borrowInstalledSourceInitialization(sourceInitializationServices,
        originalInstallation, context.preparedEnvironment);
    },
    hostInitializationPreparation(runtime: BootstrapRuntime) {
      assertInitialControlHostPreparation(originals);
      if (runtime !== moon || record.runtime !== runtime) {
        throw clientOperationError('ForeignInstalledHostPreparation');
      }
      if (hostInitialization !== undefined) {
        if (hostInitialization.parent === undefined) {
          throw clientOperationError('InstalledHostPreparationChanged');
        }
        return hostInitialization.parent;
      }
      // Retain before the actual Resource/start/reservation constructors.
      // Failure keeps this original state for the same initial close duty.
      hostInitialization = {};
      record.hostInitialization = hostInitialization;
      return openHostInitializationPreparation(hostInitialization, runtime,
        originalInstallation!,
        () => {
          assertInitialControlInstallationCurrent(control, originals);
          assertSourceInitializationIdentity();
        },
        () => sourceManaged !== undefined);
    },
    retainHostJournalPreparation(root: string, principalId: string, journalDirectory: string) {
      assertInitialControlHostPreparation(originals);
      if (root !== originalInstallation!.root || typeof principalId !== 'string' ||
          !principalId || journalDirectory !== join(root, 'requests')) {
        throw clientOperationError('InstalledHostPreparationChanged');
      }
      const view = Object.freeze({root, principalId, journalDirectory,
        assertCurrent() {
          assertInitialControlHostPreparation(originals);
          if (this !== view || originalInstallation!.root !== root ||
              profiles.hostJournalPreparation(host, originalInstallation, host) !== view) {
            throw clientOperationError('InstalledHostPreparationChanged');
          }
        }});
      profiles.retainHostJournalPreparation(host, originalInstallation, host, view);
      view.assertCurrent();
    },
    prepareHostJournal() {
      assertInitialControlHostPreparation(originals);
      if (hostJournalFlight !== undefined) return hostJournalFlight;
      // Install the single flight before invoking the fallible supplier. A
      // partial failure remains the same owned carrier, never a replacement
      // facility or another initialization attempt.
      hostJournalFlight = Promise.resolve().then(async () => {
        const original = await prepareHostJournalInstallation(originals!);
        if (original === undefined || original === null) {
          throw clientOperationError('HostJournalInstallationUnavailable');
        }
        hostJournal = original;
        record.hostJournal = original;
        hostJournalClose = original.close;
        if (typeof hostJournalClose !== 'function') {
          throw clientOperationError('HostJournalInstallationCleanupPending');
        }
        hostJournalOpenValues = original.openCanonicalValuesInstallation;
        hostJournalCloseValues = original.closeValuesJournal;
        hostJournalOwnership = original.publicationOwnership;
        const current = original.assertCurrent;
        if (typeof current !== 'function') {
          throw clientOperationError('HostJournalPreparationUnavailable');
        }
        Reflect.apply(current, original, []);
        assertInitialControlHostPreparation(originals);
        return original;
      });
      return hostJournalFlight;
    },
    openCanonicalValuesInstallation(...args: Parameters<OpenCanonicalValuesInstallation>) {
      assertInitialControlHostPreparation(originals);
      const owner = hostJournal, open = hostJournalOpenValues, close = hostJournalCloseValues;
      if (owner === undefined || typeof open !== 'function' || hostJournalOpenAttempted ||
          typeof close !== 'function' || !Object.is(args[1].moon, moon)) {
        throw clientOperationError('HostResultPublicationUnavailable');
      }
      // Claim both canonical children before a constructor or Account
      // adoption can yield. Cleanup retains the same original receiver.
      hostJournalOpenAttempted = true;
      closeSelectedValuesJournal = () => Reflect.apply(close, owner, []);
      valuesInstallationFlight = Promise.resolve().then(async () => {
        assertInitialControlHostPreparation(originals);
        const original = await Reflect.apply(open, owner, args);
        assertInitialControlHostPreparation(originals);
        return Object.freeze({...original, async openPublisher() {
          assertInitialControlHostPreparation(originals);
          valuesPublication = await original.openPublisher();
          return valuesPublication;
        }});
      });
      return valuesInstallationFlight;
    },
    publicationOwnership() {
      assertInitialControlHostPreparation(originals);
      if (hostJournal === undefined || typeof hostJournalOwnership !== 'function') {
        throw clientOperationError('HostJournalPreparationUnavailable');
      }
      return Reflect.apply(hostJournalOwnership, hostJournal, []);
    },
    resultReadWorkspace(runtime: BootstrapRuntime) {
      assertInitialControlHostPreparation(originals);
      if (runtime !== moon) throw clientOperationError('ForeignInstalledHostPreparation');
      resultReadWorkspace ??= createLocalResultReadWorkspace({runtime,
        requestMemory: originalInstallation!.requestMemory,
        // The same original remains recognizable during cleanup. New READs
        // are fenced by the workspace owner before it retires its children.
        assertCurrent: () => assertRetainedSourceManagedHost(originals)});
      return resultReadWorkspace;
    },
    assertResultPublicationCurrent(): undefined {
      if (valuesPublication === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      valuesPublication.authorityInScope();
    },
    beforeResultPublicationOperation() {
      return preparation.assertResultPublicationCurrent();
    },
    admitEffectResultPublicationRun(prepared: object) {
      if (valuesPublication === undefined) throw clientOperationError('HostEffectResultPublicationUnavailable');
      valuesPublication.authorityInScope();
      const {resultCount, maxRows, maxContractBytes} = readHostEffectResultPublicationRunRequirements(originals, prepared);
      if (!moon!.clientNodeValidResultPublicationExtent(resultCount, maxRows, maxContractBytes, 0)) {
        throw clientOperationError('HostResultPublicationUnsupported');
      }
      const bytes = BigInt(maxContractBytes);
      return {retainedBytes: bytes, workspaceBytes: bytes};
    },
    modelPublicationCapacity(prepared: object) {
      if (valuesPublication === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      valuesPublication.authorityInScope();
      const {resultCount, maxRows, maxContractBytes} = readHostResultPublicationRunRequirements(originals, prepared);
      if (!moon!.clientNodeValidResultPublicationExtent(resultCount, maxRows, maxContractBytes, 1)) {
        throw clientOperationError('HostResultPublicationUnsupported');
      }
      const bytes = BigInt(maxContractBytes);
      return {retainedBytes: bytes, workspaceBytes: bytes};
    },
    bindSourceRequest(parent: object, derived: object): undefined {
      if (sourceManaged !== undefined) {
        assertSourceManagedInstallationCurrent(sourceManaged, originals);
      } else if (computeManaged !== undefined) {
        assertManagedComputeInstallationCurrent(computeManaged, originals);
      } else return;
      profiles.bindSourceRequest(host, originalInstallation, host, parent, derived);
    },
    prepareManagedCompute() {
      assertInitialControlHostPreparation(originals);
      if (mockPreparation !== undefined || projectSourcePreparation !== undefined) {
        throw clientOperationError('ForeignInstalledComputePreparation');
      }
      if (computeManagedFlight !== undefined) return computeManagedFlight;
      // A failed factory or partial carrier stays on the same flight. Static
      // HTTPS preparation can use the managed owner before a Run Journal exists.
      computeManagedFlight = Promise.resolve().then(async () => {
        const original = await prepareManagedComputeInstallation(originals);
        if (original === undefined || original === null) {
          throw clientOperationError('NodeManagedRunAdmissionUnavailable');
        }
        computeManaged = original;
        record.computeManaged = original;
        computeManagedClose = original.close;
        if (typeof computeManagedClose !== 'function') {
          throw clientOperationError('InstalledComputePreparationCleanupPending');
        }
        assertManagedComputeInstallationCurrent(original, originals);
        assertInitialControlHostPreparation(originals);
        return original;
      });
      return computeManagedFlight;
    },
    requestPreparation() {
      // Reuse the one private SDK lineage protocol, not Source authority.
      // Source installation/model selection below remains a separate entry.
      if (sourceManaged !== undefined) {
        assertSourceManagedInstallationCurrent(sourceManaged, originals);
        return sourceManaged;
      }
      if (computeManaged === undefined) throw clientOperationError('NodeManagedRunAdmissionUnavailable');
      assertManagedComputeInstallationCurrent(computeManaged, originals);
      return computeManaged;
    },
    submittedIntentOriginal(request: object) {
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined) return undefined;
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.submittedIntentOriginal?.(originalSourceManagedHostRequest(originals, request));
    },
    retainModelRecoveryInput(runtime: PreparationRuntime, request: object, identity: ModelRecoveryInputArgs[1],
        definition: ModelRecoveryInputArgs[2], assertCurrent: ModelRecoveryInputArgs[3], childrenPending: ModelRecoveryInputArgs[4]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.retainModelRecovery !== 'function') {
        throw clientOperationError('InstalledModelRecoveryPreparationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      let settled!: () => void;
      const pending = new Promise<void>(resolve => {settled = resolve;});
      profiles.retainRequest(host, originalInstallation, host, request, pending);
      let original, finished = false;
      const finishProducer = manager.finishSourceProducer;
      try {original = manager.retainModelRecovery(request, identity, definition, assertCurrent, childrenPending);}
      catch (cause) {settled(); throw cause;}
      return Object.freeze({finish(terminal: Parameters<RequestInputRetention['finish']>[0]) {
        if (finished) return;
        try {
          Reflect.apply(finishProducer, manager, [original.receipt, terminal]);
          finished = true;
        } finally {settled();}
      }});
    },
    restoreManagedModelOriginal(runtime: PreparationRuntime, request: object, original: InstalledModelRestoreArgs[1],
        definition: InstalledModelRestoreArgs[2], identity: InstalledModelRestoreArgs[3], construct: InstalledModelRestoreArgs[4]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.restoreModelOriginal !== 'function') {
        throw clientOperationError('InstalledModelRecoveryPreparationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.restoreModelOriginal(originalSourceManagedHostRequest(originals, request),
        original, definition, identity, construct);
    },
    verifyManagedModelRecoveryPolicies(runtime: PreparationRuntime, prepared: object, request: object,
        binding: string | undefined, verify: OrdinaryFundedArgs[2], signal: AbortSignal | undefined) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.verifyModelRecoveryPolicies !== 'function') {
        throw clientOperationError('InstalledModelRecoveryPreparationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.verifyModelRecoveryPolicies(prepared, originalSourceManagedHostRequest(originals, request),
        binding, verify, signal);
    },
    prepareManagedModelRecoveryPlan(runtime: PreparationRuntime, prepared: object, request: object,
        plan: OrdinarySourceArgs<'prepareModelRecoveryPlan'>[2], selected: OrdinarySourceArgs<'prepareModelRecoveryPlan'>[3],
        model: OrdinarySourceArgs<'prepareModelRecoveryPlan'>[4]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareModelRecoveryPlan !== 'function' ||
          model.control !== runtimeCore(runtime).publicationControl ||
          !runtime.clientProgramMatchesRequestIdentity(prepared, request)) {
        throw clientOperationError('InstalledModelRecoveryPreparationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.prepareModelRecoveryPlan(prepared,
        originalSourceManagedHostRequest(originals, prepared), plan, selected, model);
    },
    retainEffectRequestInput(runtime: PreparationRuntime, request: object, intent: RetainEffectInputArgs[1],
        captured: RetainEffectInputArgs[2], materialWire?: RetainEffectInputArgs[3]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.retainRequestInput !== 'function') {
        throw clientOperationError('InstalledEffectRequestPreparationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      let finishProducer: typeof manager.finishSourceProducer;
      return retainOriginalEffectInput(
        pending => profiles.retainRequest(host, originalInstallation, host, request, pending),
        () => {
          finishProducer = manager.finishSourceProducer;
          return captured === undefined ? manager.retainRequestInput(request, intent, undefined, materialWire)
            : manager.retainRequestInput(request, undefined, captured);
        },
        (receipt, terminal) => Reflect.apply(finishProducer, manager, [receipt, terminal]));
    },
    effectResumeLiveRuns: () => record.computeLiveRuns,
    readStaticPlan(request: Parameters<EmbeddedHostPreparation['readStaticPlan']>[0], environment: OrdinaryFundedArgs[1],
        originalVerifier: OrdinaryFundedArgs[2], signal: AbortSignal | undefined, modelInstallation: OrdinaryFundedArgs[6], debugEntryInstalled: boolean) {
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined) throw clientOperationError('ClientOperationUnavailable');
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const {original, authorization: acquiredPlanAuthorization} = request;
      return manager.fundedPreparation!(originalSourceManagedHostRequest(originals, original),
        environment, originalVerifier, signal, undefined, {
          maxWireBytes: original.maxWireBytes, maxNodes: original.maxNodes, maxDepth: original.maxDepth,
          acquiredPlanAuthorization,
        }, modelInstallation, record.managedSourceProfile?.fileReadDeclarations, undefined, undefined, debugEntryInstalled);
    },
    assertStaticEffectExplanationOriginal(request: object) {
      // Only the same mapped, live ingress Request may touch metadata policy.
      originalSourceManagedHostRequest(originals, request);
    },
    readStaticEffectExplanation<Value>(request: OrdinaryStaticEffectArgs[4], environment: OrdinaryStaticEffectArgs[1],
        originalVerifier: OrdinaryStaticEffectArgs[2], signal: AbortSignal | undefined,
        visit: (wires: Parameters<OrdinaryStaticEffectArgs[6]>[0], current: () => void) => Value,
        modelInstallation: OrdinaryStaticEffectArgs[7], debugEntryInstalled: boolean) {
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined || typeof manager.withOriginalStaticEffectExplanation !== 'function') {
        throw clientOperationError('ClientOperationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const original = originalSourceManagedHostRequest(originals, request);
      // Use the installed policy's finite planning ceiling as the numeric
      // traversal bound. The compiled Request still owns the actual backing.
      const planning = ((moon! as Parameters<typeof localResourceLookupExecutionPolicy>[0])
        .clientLocalPreparationResourceLimits(moon!.clientLocalResourcePolicyOriginal() as Parameters<typeof localResourceLookupExecutionPolicy>[1]) as readonly unknown[])[0];
      if (typeof planning !== 'bigint' || planning < 1n || planning > 2147483647n) {
        throw clientOperationError('ClientOperationUnavailable');
      }
      return manager.withOriginalStaticEffectExplanation(original, environment, originalVerifier, signal,
        request, Number(planning), visit, modelInstallation, record.managedSourceProfile?.fileReadDeclarations, debugEntryInstalled);
    },
    fundedPreparation(request: object, environment: OrdinaryFundedArgs[1], originalVerifier: OrdinaryFundedArgs[2],
        signal: AbortSignal | undefined, journal: OrdinaryFundedArgs[4]) {
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined) return undefined;
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.fundedPreparation!(originalSourceManagedHostRequest(originals, request), environment,
        originalVerifier, signal, journal);
    },
    observeOriginalCheckOutcome<Value>(request: object, failure: unknown,
        visit: (read: (metadata: readonly unknown[]) => string | undefined) => Value) {
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined) return undefined;
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.observeOriginalCheckOutcome?.(
        originalSourceManagedHostRequest(originals, request), failure, visit);
    },
    borrowManagedPreparation(prepared: object, request: object) {
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined) return undefined;
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.borrowPreparation?.(prepared, originalSourceManagedHostRequest(originals, request));
    },
    bindManagedSources(runtime: PreparationRuntime, profile: InstalledHostSourceProfile | undefined,
        diagnostic: DiagnosticDelivery): InstalledHostSourceProfile | undefined {
      if (runtime !== moon || record.managedSourceProfile !== undefined) {
        throw clientOperationError('ForeignInstalledSourcePreparation');
      }
      const sources = profile?.sources ?? (profile === undefined ? [] : [profile]);
      if (sources.length === 0 || typeof profile!.prepareManagedRun === 'function' ||
          !sources.every(source => typeof source.managedCaptureCapacity === 'function')) return profile;
      const selected: InstalledHostSourceProfile | undefined = bindInstalledManagedSources(profile, prepared => {
        const run = record.computeRuns?.get(prepared as object);
        if (run === undefined || run.closed || run.runtime !== runtime ||
            run.prepared !== prepared || run.sourceProfile !== selected) {
          throw clientOperationError('ForeignInstalledSourcePreparation');
        }
        if (Object.hasOwn(run, 'failure')) throw run.failure;
        if (run.value === undefined) throw clientOperationError('NodeManagedRunAdmissionUnavailable');
        const parent = run.value, request = run.request, kind = run.preparationKind;
        // The original Effect record carries a bound Plan getter, not a Pure
        // check. One current operation reads that SAME original tuple; no
        // independent check or Plan reconstruction precedes Source work.
        const effect = kind === 'effect-plan';
        const observe = effect ? run.readPlan : run.check;
        const plan = effect ? run.operationPlan : undefined;
        if (typeof observe !== 'function' || effect && plan === undefined) {
          throw clientOperationError('ForeignInstalledSourcePreparation');
        }
        const observed = checked(Reflect.apply(observe, runtime, [parent, prepared, request]));
        // The current callback can retire or replace this original Run.
        // Recheck before the Source can prepare or expose its capacity.
        if (record.computeRuns?.get(prepared as object) !== run || run.closed ||
            run.runtime !== runtime || run.prepared !== prepared || run.request !== request ||
            run.preparationKind !== kind || run.sourceProfile !== selected || run.value !== parent ||
            (effect ? observed !== plan || run.operationPlan !== plan || run.readPlan !== observe
              : run.check !== observe)) {
          throw clientOperationError('ForeignInstalledSourcePreparation');
        }
        if (Object.hasOwn(run, 'failure')) throw run.failure;
        return parent as ReturnType<Parameters<typeof bindInstalledManagedSources>[1]>;
      }, diagnostic) as InstalledHostSourceProfile | undefined;
      record.managedSourceProfile = originalInstallation!.managedSourceProfile = selected;
      return selected;
    },
    managesInstalledSources() {return record.managedSourceProfile !== undefined;},
    managedModelSourceCoordinates(runtime: PreparationRuntime, prepared: object) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.modelSourceCoordinates !== 'function') {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      return manager.modelSourceCoordinates(prepared, originalSourceManagedHostRequest(originals, prepared));
    },
    selectManagedDomainSourceInput(runtime: PreparationRuntime, prepared: object, identity: unknown, stage: number, sourceIndex: number) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.selectDomainSourceInput !== 'function') {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      return manager.selectDomainSourceInput(prepared,
        originalSourceManagedHostRequest(originals, prepared), identity, stage, sourceIndex);
    },
    prepareManagedSourceRun(runtime: PreparationRuntime, prepared: object, request: object,
        sourceProfile: ManagedProfile | undefined, prepareInvocation: ManagedRunInvocation | undefined,
        captureJournal?: CapturedTaskJournalVisit) {
      if (sourceProfile === undefined || sourceProfile !== record.managedSourceProfile) {
        throw clientOperationError('ForeignInstalledSourcePreparation');
      }
      return preparation.prepareManagedComputeRun(runtime, prepared, request, sourceProfile, prepareInvocation, captureJournal);
    },
    prepareManagedEffectPlanRun(runtime: PreparationRuntime, facts: EffectPlanOptions['facts'],
        selection: EffectPlanOptions['selection'],
        inputs: EffectPlanOptions['inputs'] & {sourceProfile?: EffectPlanOptions['sourceProfile']},
        modelSelection?: EffectPlanOptions['modelSelection'], prepareContent?: EffectPlanOptions['prepareContent']) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined) throw clientOperationError('ForeignInstalledComputePreparation');
      const current = () => (sourceManaged === undefined
        ? assertManagedComputeInstallationCurrent : assertSourceManagedInstallationCurrent)(manager, originals);
      current();
      const runs = record.computeRuns ??= new WeakMap(), liveRuns = record.computeLiveRuns ??= new Set();
      originalInstallation!.computeRuns = runs;
      const modelFor = (selected: NonNullable<EffectPlanOptions['modelSelection']>) => Object.freeze({kind: selected.localMock === true ? 'local-mock' : 'installed-model',
        compiled: facts.modelCompiled, definition: facts.definition,
        occurrence: selected.occurrence, graph: selected.graph});
      const model = modelSelection === undefined ? undefined : runs.get(facts.prepared)?.model ??
        (modelSelection.components === undefined ? modelFor(modelSelection) : Object.freeze({
          compiled: facts.modelCompiled, definition: facts.definition, graph: modelSelection.graph,
          components: Object.freeze(modelSelection.components.map(modelFor))}));
      const hasSources = runtime.clientProgramEffectAcquisitionCount(facts.prepared) !== 0;
      const parent = prepareInstalledEffectManagedPlanRun({runs, liveRuns, runtime, manager,
        prepared: facts.prepared, request: facts.identity,
        requestInput: originalSourceManagedHostRequest(originals, facts.prepared),
        selection, facts, inputs: Object.freeze({...inputs,
          queryContract: hasSources ? readInitialControlInstallationAsset(control, originals, 'spec/contracts/actql-query-acquisition.json') : undefined,
          evidenceContract: hasSources ? readInitialControlInstallationAsset(control, originals, 'spec/contracts/actql-query-process-evidence.json') : undefined,
          installedContracts: prepareInstalledSequenceContractOriginal(originals).admission}),
        sourceProfile: inputs.sourceProfile, model: model as EffectPlanOptions['model'], modelSelection,
        publicationControl: runtimeCore(runtime).publicationControl, prepareContent, assertCurrent: current, checked});
      const original = record.computeRuns.get(facts.prepared);
      if (original?.value !== parent) throw clientOperationError('ForeignInstalledEffectManagedRun');
      // Return only an already-owned checked tuple for the selected keyed
      // path. Other preparations retain their former opaque parent result.
      return (original!.keyedPreparation === undefined ? parent : original!.definitionOriginal) as ReturnType<EffectDefinitionPreparation>;
    },
    prepareEffectCaptureRecovery(runtime: PreparationRuntime, request: EffectCaptureOptions['request'], definition: EffectDefinition,
        limits: EffectCaptureOptions['contractLimits'], managed: PreparedEffectCapture | undefined,
        originalCurrent: EffectCaptureOptions['assertCurrent'], retain: EffectCaptureOptions['retain']) {
      return prepareEffectCaptureFrame(runtime, request, definition, limits, managed,
        originalCurrent, retain, assertInitialControlHostPreparation);
    },
    prepareEffectCaptureRetirement(runtime: PreparationRuntime, request: EffectCaptureOptions['request'], definition: EffectDefinition,
        limits: EffectCaptureOptions['contractLimits'], originalCurrent: EffectCaptureOptions['assertCurrent'],
        retain: EffectCaptureOptions['retain']) {
      // Only the terminal cleanup caller selects this path for its existing
      // journal-owned Request/Definition. Closed ingress is not retirement of
      // that same Host generation; normal recovery still requires open ingress.
      return prepareEffectCaptureFrame(runtime, request, definition, limits, undefined,
        originalCurrent, retain, assertRetainedSourceManagedHost);
    },
    effectManagedRun(runtime: PreparationRuntime, prepared: object, request: object) {
      return preparation.effectManagedPlanRun(runtime, prepared, request).value;
    },
    effectManagedPlanRun(runtime: PreparationRuntime, prepared: object, request: unknown) {
      if (runtime !== moon) throw clientOperationError('ForeignInstalledEffectManagedRun');
      const manager = sourceManaged ?? computeManaged;
      if (manager === undefined) throw clientOperationError('InstalledEffectPlanUnavailable');
      const current = () => (sourceManaged === undefined
        ? assertManagedComputeInstallationCurrent : assertSourceManagedInstallationCurrent)(manager, originals);
      return readInstalledEffectManagedPlanRun({runs: record.computeRuns, liveRuns: record.computeLiveRuns,
        runtime, prepared, request, assertCurrent: current, checked});
    },
    assertRetainedEffectManagedPlanRun(run: EffectPlanRun, prepared: object, request: unknown) {
      // The original Model Read stops during drain, after ingress is sealed.
      // Assert only retained ownership here. Work still uses effectManagedPlanRun.
      assertRetainedSourceManagedHost(originals);
      if (record.computeRuns?.get(prepared) !== run || !record.computeLiveRuns?.has(run) ||
          run.closed || run.runtime !== moon || run.prepared !== prepared || run.request !== request ||
          run.manager !== (sourceManaged ?? computeManaged)) {
        throw clientOperationError('ForeignInstalledEffectManagedRun');
      }
    },
    retainManagedContentPreparation(runtime: PreparationRuntime, prepared: object,
        contentPreparation: RetainedContentSelection) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || typeof manager?.retainContentPreparation !== 'function') {
        throw clientOperationError('InstalledContentRunPreparationUnavailable');
      }
      const releaseSelection = Object.getOwnPropertyDescriptor(originalInstallation,
        'releaseRequestDomainAliases')?.value;
      const field = Object.getOwnPropertyDescriptor(contentPreparation, 'releaseSelection');
      if (typeof releaseSelection !== 'function' || field?.writable !== true ||
          !Object.hasOwn(field, 'value') || field.value !== undefined) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      contentPreparation.releaseSelection = releaseSelection;
      return manager.retainContentPreparation(prepared,
        originalSourceManagedHostRequest(originals, prepared), contentPreparation);
    },
    prepareManagedKeyedContentRun(runtime: PreparationRuntime, prepared: object, request: object,
        graph: KeyedContentArgs[2], recipe: KeyedContentArgs[3],
        constructPlan: OrdinarySourceArgs<'prepareKeyedContentRun'>[4] | undefined, contentPreparation: ContentPreparation) {
      const manager = sourceManaged ?? computeManaged;
      const profile = record.managedSourceProfile;
      if (runtime !== moon || manager === undefined || typeof manager.prepareKeyedContentRun !== 'function' ||
          profile === undefined) {
        throw clientOperationError('InstalledContentRunPreparationUnavailable');
      }
      const assertCurrent = sourceManaged === undefined
        ? assertManagedComputeInstallationCurrent : assertSourceManagedInstallationCurrent;
      assertCurrent(manager, originals);
      const runs = record.computeRuns ??= new WeakMap(), liveRuns = record.computeLiveRuns ??= new Set();
      originalInstallation!.computeRuns = runs;
      const prior = runs.get(prepared);
      if (prior !== undefined) {
        if (Object.hasOwn(prior, 'failure')) throw prior.failure;
        if (prior.closed || prior.preparationKind !== 'keyed-content-plan' || prior.runtime !== runtime ||
            prior.request !== request || prior.manager !== manager || prior.contentGraph !== graph ||
            prior.contentRecipe !== recipe) throw clientOperationError('ForeignInstalledContentRun');
        checked(Reflect.apply(prior.check!, runtime, [prior.value, prepared, request])); return prior;
      }
      if (liveRuns.size === 4096) throw clientOperationError('InstalledComputeRunLimit');
      const run: LocalPlanRun & ComputeRunRetention = {runtime, prepared, request, manager, sourceProfile: profile,
        contentGraph: graph, contentRecipe: recipe,
        preparationKind: 'keyed-content-plan', original: undefined, value: undefined,
        selectedKeyed: undefined, contentCompilation: undefined, closed: false, selecting: true};
      if (contentPreparation?.prepared !== prepared || contentPreparation.inputHolder === undefined ||
          typeof Object.getOwnPropertyDescriptor(contentPreparation, 'releaseAliases')?.value !== 'function') {
        throw clientOperationError('InstalledContentRunPreparationUnavailable');
      }
      run.contentPreparation = contentPreparation;
      run.releaseContentAliases = contentPreparation.releaseAliases;
      contentPreparation.managed = run;
      if (contentPreparation.localPreparation !== undefined) contentPreparation.localPreparation.hostRun = run;
      runs.set(prepared, run); liveRuns.add(run);
      try {
        run.retire = runtime.clientProgramInstalledManagedRunRetire;
        run.check = runtime.clientProgramInstalledManagedRunCheck;
        if (![run.retire, run.check].every(method => typeof method === 'function')) {
          throw clientOperationError('NodeManagedRunRuntimeUnavailable');
        }
        const control = runtimeCore(runtime).publicationControl;
        const contentPlan = constructPlan ?? ((parent, input) => {
          const keyedRuntime = runtime as PreparationRuntime & Pick<DispatchInstallation['moon'],
            'clientProgramKeyedDirectAcquisitionCoordinates' | 'clientProgramKeyedAcquisitionSourceEvidenceFacts'> &
            Pick<MockModelPlanRuntime, 'clientProgramSelectInstalledSourceInput' | 'clientProgramSelectedSourceInputRef'>;
          const source = profile as unknown as Parameters<typeof installedSourceFor<InstalledHostSourceMember &
            MockModelSourceAdapter>>[0];
          const acquisition = recipe.keyedAcquisition;
          const coordinates = keyedRuntime.clientProgramKeyedDirectAcquisitionCoordinates(acquisition);
          const direct = checked(keyedRuntime.clientProgramSelectInstalledSourceInput(prepared, request,
            runtimeField(coordinates, 0) as number, runtimeField(coordinates, 1) as number));
          const directRef = keyedRuntime.clientProgramSelectedSourceInputRef(direct);
          if (directRef === undefined) throw clientOperationError('InstalledContentRunPreparationUnavailable');
          const facts = checked(keyedRuntime.clientProgramKeyedAcquisitionSourceEvidenceFacts(acquisition)) as readonly [string];
          const directAdapter = installedSourceFor(source, directRef);
          const keyedAdapter = installedSourceFor(source, facts[0]);
          const directRead = directAdapter.managedEffectPlanSelection?.(undefined, directRef);
          const keyedRead = keyedAdapter.managedEffectPlanSelection?.(undefined, facts[0]);
          const keyed = keyedAdapter.keyedLedgerCapacity?.(acquisition);
          const assets = prepareInstalledSequenceContractOriginal(originals!);
          if (directRead?.declaration === undefined || keyedRead?.declaration === undefined ||
              keyed === undefined || contentPreparation.contentControl === undefined) {
            throw clientOperationError('InstalledContentRunPreparationUnavailable');
          }
          return contentPreparation.contentControl.prepareRequestKeyedPlan(parent, input, request, acquisition,
            directRead.declaration, keyedRead.declaration, keyed.maxBytes, keyed.maxWork,
            readInitialControlInstallationAsset(assets.control, originals, 'spec/contracts/actql-query-acquisition.json'),
            readInitialControlInstallationAsset(assets.control, originals, 'spec/contracts/actql-query-process-evidence.json'),
            [directRead.transferBytes, keyed.transferBytes], [directRead.executionBytes, keyed.executionBytes],
            recipe.registry, recipe.task, recipe.step, recipe.prefixLimits, recipe.workspace);
        });
        const adopted = manager.prepareKeyedContentRun(prepared,
          originalSourceManagedHostRequest(originals, prepared), request, graph,
          (parent, input) => {
            // Complete C backing must precede the actual selected constructor.
            run.selectedKeyed = Reflect.apply(contentPlan, undefined, [parent, input]);
            return run.selectedKeyed;
          }, (parent, input, selected, originalGraph) => {
            run.contentCompilation = control.prepareCheckedClientRequestKeyedSerializationCompilation(
              parent, input, selected, originalGraph);
            return run.contentCompilation;
          }, contentPreparation);
        run.original = adopted.original; run.value = adopted.value; run.preparationFunded = true;
        checked(Reflect.apply(run.check!, runtime, [run.value, prepared, request]));
        assertCurrent(manager, originals);
        return run;
      } catch (cause) {run.failure = cause; throw cause;}
      finally {run.selecting = false;}
    },
    prepareManagedSerializationOutputDemand(runtime: PreparationRuntime, prepared: object, compiled: OutputDemandArgs[1],
        selection: OutputDemandArgs[2], generation: OutputDemandArgs[3], reference: OutputDemandArgs[4],
        contract: OutputDemandArgs[5], output: OutputDemandArgs[6], identitySlots: OutputDemandArgs[7]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || typeof manager?.prepareSerializationOutputDemand !== 'function') {
        throw clientOperationError('InstalledContentRunPreparationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.prepareSerializationOutputDemand(prepared,
        originalSourceManagedHostRequest(originals, prepared), (parent, input, content) =>
          (content as ContentControl).prepareRequestOutputDemand(
            parent, input, compiled, selection, generation, reference, contract, output, identitySlots));
    },
    prepareManagedSerializationRun(runtime: PreparationRuntime, prepared: object, request: object,
        plan: ContentPlan, limits: SerializationArgs[3], workspace: SerializationArgs[4], contentPreparation: ContentPreparation) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareSerializationRun !== 'function' ||
          plan.kind !== 'serialization') throw clientOperationError('InstalledContentRunPreparationUnavailable');
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const runs = record.computeRuns ??= new WeakMap(), liveRuns = record.computeLiveRuns ??= new Set();
      originalInstallation!.computeRuns = runs;
      const prior = runs.get(prepared);
      if (prior !== undefined) {
        if (Object.hasOwn(prior, 'failure')) throw prior.failure;
        if (prior.closed || prior.preparationKind !== 'serialization-plan' || prior.runtime !== runtime ||
            prior.request !== request || prior.manager !== manager || prior.contentPlan !== plan ||
            prior.contentLimits !== limits || prior.contentWorkspace !== workspace) {
          throw clientOperationError('ForeignInstalledContentRun');
        }
        checked(Reflect.apply(prior.check!, runtime, [prior.value, prepared, request])); return prior;
      }
      if (liveRuns.size === 4096) throw clientOperationError('InstalledComputeRunLimit');
      // The actual Content record retains the facade that issued this
      // workspace. A new facade has a different private original registry.
      const content = Object.getOwnPropertyDescriptor(contentPreparation, 'contentControl')?.value as ContentControl | undefined;
      if (content === undefined) throw clientOperationError('InstalledContentRunPreparationUnavailable');
      const sourcePlanNeedsReaders = runtime.clientProgramAcquisitionCount(prepared) > 0;
      const run: LocalPlanRun & ComputeRunRetention = {runtime, prepared, request, manager, content, contentPlan: plan,
        contentLimits: limits, contentWorkspace: workspace, preparationKind: 'serialization-plan',
        sourceProfile: record.managedSourceProfile,
        original: undefined, value: undefined, serialization: undefined, serializationCleaned: false,
        closed: false, selecting: true};
      if (contentPreparation?.prepared !== prepared || contentPreparation.inputHolder === undefined ||
          typeof Object.getOwnPropertyDescriptor(contentPreparation, 'releaseAliases')?.value !== 'function') {
        throw clientOperationError('InstalledContentRunPreparationUnavailable');
      }
      run.contentPreparation = contentPreparation;
      run.releaseContentAliases = contentPreparation.releaseAliases;
      contentPreparation.managed = run;
      if (contentPreparation.localPreparation !== undefined) contentPreparation.localPreparation.hostRun = run;
      runs.set(prepared, run); liveRuns.add(run);
      try {
        run.retire = runtime.clientProgramInstalledManagedRunRetire;
        run.check = runtime.clientProgramInstalledManagedRunCheck;
        run.cleanupSerialization = content.cleanupRequestPrefix;
        if (![run.retire, run.check, run.cleanupSerialization, content.prepareRequestPrefix]
          .every(method => typeof method === 'function')) throw clientOperationError('NodeManagedRunRuntimeUnavailable');
        const adopted = manager.prepareSerializationRun(prepared,
          originalSourceManagedHostRequest(originals, prepared), request, (parent, input) => {
            // C's full same-parent construction/output/failed-child backing
            // belongs before this exact constructor, not in these DATA limits.
            const sourcePlan = !sourcePlanNeedsReaders ? undefined :
              runtimeCore(runtime).publicationControl.withCheckedClientSerializationGraph(
                plan.compiled, plan.serializationGraph, component => {
                  const inventory = retainedManagedCaptureInventory(originals!, run, component);
                  const constructors = runtime as PreparationRuntime & {
                    clientProgramPrepareInstalledManagedWholeSerializationSourcesPlan?(prepared: object,
                      request: object, graph: unknown, capacities: readonly unknown[],
                      transfers: readonly bigint[], execution: readonly bigint[], contracts: unknown): unknown;
                    clientProgramPrepareInstalledManagedQuerySerializationSourcePlan?(prepared: object,
                      request: object, graph: unknown, capacity: unknown,
                      transfer: bigint, execution: bigint, contracts: unknown): unknown;
                  };
                  const contracts = prepareInstalledSequenceContractOriginal(originals);
                  if (inventory.length === 1 && inventory[0].kind === 'query') {
                    const item = inventory[0], construct = constructors.clientProgramPrepareInstalledManagedQuerySerializationSourcePlan;
                    if (typeof construct !== 'function') throw clientOperationError('InstalledContentRunPreparationUnavailable');
                    return checked(Reflect.apply(construct, runtime, [prepared, request, component,
                      item.capacity, item.transferBytes, item.executionBytes, contracts.admission]));
                  }
                  const construct = constructors.clientProgramPrepareInstalledManagedWholeSerializationSourcesPlan;
                  if (typeof construct !== 'function' || inventory.some(item => item.kind !== 'whole-input')) {
                    throw clientOperationError('InstalledContentRunPreparationUnavailable');
                  }
                  return checked(Reflect.apply(construct, runtime, [prepared, request, component,
                    inventory.map(value => value.capacity), inventory.map(value => value.transferBytes),
                    inventory.map(value => value.executionBytes), contracts.admission]));
                });
            run.serialization = content.prepareRequestPrefix(parent, input, request,
              plan.compiled, plan.runDefinition, limits, workspace, sourcePlan);
            if (contentPreparation.fundJournal !== undefined) {
              const journal = runtime as PreparationRuntime & Readonly<{
                clientProgramIssueRequestSerializationJournalMaterials(parent: unknown, input: object, selected: unknown,
                  fund: NonNullable<ContentPreparation['fundJournal']>): unknown;
              }>;
              run.journalMaterial = checked(journal.clientProgramIssueRequestSerializationJournalMaterials(
                parent, input, run.serialization, contentPreparation.fundJournal)) as object;
            }
            return run.serialization;
          }, contentPreparation);
        run.original = adopted.original; run.value = adopted.value; run.preparationFunded = true;
        returnManagedCaptureInventory(run);
        checked(Reflect.apply(run.check!, runtime, [run.value, prepared, request]));
        if (sourcePlanNeedsReaders) {
          const profile = run.sourceProfile as typeof run.sourceProfile & {
            bindManagedSerializationReadRun?(run: EmbeddedComputeRun): void;
          };
          const bind = profile?.bindManagedSerializationReadRun;
          if (bind !== undefined) Reflect.apply(bind, profile, [run]);
        }
        return run;
      } catch (cause) {run.failure = cause; throw cause;}
      finally {run.selecting = false;}
    },
    prepareManagedModelRun(runtime: PreparationRuntime, prepared: object, request: object, model: LocalModelPlan) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareModelRun !== 'function' ||
          model.control !== runtimeCore(runtime).publicationControl) {
        throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
      }
      const releaseModelSelection = Object.getOwnPropertyDescriptor(originalInstallation,
        'releaseRequestDomainAliases')?.value;
      if (typeof releaseModelSelection !== 'function') {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const runs = record.computeRuns ??= new WeakMap(), liveRuns = record.computeLiveRuns ??= new Set();
      originalInstallation!.computeRuns = runs;
      const sourceProfile = model.components !== undefined
        ? record.managedSourceProfile ?? record.mockSourceProfile
        : model.originalReadInstallation === undefined && runtime.clientProgramAcquisitionCount(prepared) === 0
          ? record.mockSourceProfile : record.managedSourceProfile;
      const prior = runs.get(prepared);
      if (prior !== undefined) {
        if (Object.hasOwn(prior, 'failure')) throw prior.failure;
        if (prior.closed || prior.runtime !== runtime || prior.model !== model || prior.request !== request ||
            prior.manager !== manager || prior.sourceProfile !== sourceProfile) {
          throw clientOperationError('ForeignInstalledModelPreparation');
        }
        checked(Reflect.apply(prior.check!, runtime, [prior.value, prepared, request]));
        return prior;
      }
      if (liveRuns.size === 4096) throw clientOperationError('InstalledComputeRunLimit');
      const run: LocalPlanRun & ComputeRunRetention = {runtime, prepared, request, model, manager, sourceProfile,
        preparationKind: 'model-plan', original: undefined, value: undefined, closed: false, selecting: true,
        queryTimePreparation: model.queryTimePreparation};
      runs.set(prepared, run); liveRuns.add(run);
      try {
        run.retire = runtime.clientProgramInstalledManagedRunRetire;
        run.check = runtime.clientProgramInstalledManagedRunCheck;
        run.releaseModelAliases = model.releaseAliases;
        run.releaseModelSelection = releaseModelSelection;
        if (model.serializationGraph !== undefined) {
          const content = model.contentPreparation;
          if (content?.prepared !== prepared || content.inputHolder === undefined ||
              content.plan!.compiled !== model.compiled || content.plan!.runDefinition !== model.runDefinition ||
              content.plan!.serializationGraph !== model.serializationGraph ||
              typeof Object.getOwnPropertyDescriptor(content, 'releaseAliases')?.value !== 'function' ||
              typeof content.contentControl?.cleanupRequestPrefix !== 'function') {
            throw clientOperationError('InstalledContentRunPreparationUnavailable');
          }
          run.contentPreparation = content;
          run.releaseContentAliases = content.releaseAliases;
          run.content = content.contentControl;
          run.cleanupSerialization = content.contentControl.cleanupRequestPrefix;
          run.serializationCleaned = false;
          content.managed = run;
        }
        if (![run.retire, run.check, run.releaseModelAliases, run.releaseModelSelection]
          .every(method => typeof method === 'function')) {
          throw clientOperationError('NodeManagedRunRuntimeUnavailable');
        }
        const original = originalSourceManagedHostRequest(originals, prepared);
        const adopted = manager.prepareModelRun(prepared, original, request, model,
          (parent, input, compilation) => prepareRequestMockModelPlan(originals,
            run!, model, compilation, parent, input));
        run.original = adopted.original; run.value = adopted.value; run.preparationFunded = true;
        run.preparedSequences = run.modelPlan = run.modelSourceSelection = run.modelSourceSelections = undefined;
        checked(Reflect.apply(run.check!, runtime, [run.value, prepared, request]));
        (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
        return run;
      } catch (cause) {run.failure = cause; throw cause;}
      finally {run.selecting = false;}
    },
    prepareManagedComputeRun(runtime: PreparationRuntime, prepared: object, request: object,
        sourceProfile?: ManagedProfile, prepareInvocation?: ManagedRunInvocation, captureJournal?: CapturedTaskJournalVisit) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined) {
        throw clientOperationError('ForeignInstalledComputePreparation');
      }
      const assertCurrent = sourceManaged === undefined
        ? assertManagedComputeInstallationCurrent : assertSourceManagedInstallationCurrent;
      assertCurrent(manager, originals);
      const runs = record.computeRuns ??= new WeakMap();
      // Exact Prepared lookup is not a second strong payload owner. The live
      // record inventory, including uncertain setup, owns actual cleanup.
      const liveRuns = record.computeLiveRuns ??= new Set();
      // Same existing Run inventory, shared only with this installation's
      // fixed requirements reader. Retirement cuts the bag's backreference.
      originalInstallation!.computeRuns = runs;
      let run = runs.get(prepared);
      if (run !== undefined) {
        if (Object.hasOwn(run, 'failure')) throw run.failure;
        if (run.closed || run.runtime !== runtime || run.prepared !== prepared ||
            run.request !== request || run.manager !== manager || run.sourceProfile !== sourceProfile) {
          throw clientOperationError('ForeignInstalledComputeRun');
        }
        const value = run.value;
        checked(Reflect.apply(run.check!, runtime, [value, prepared, request]));
        if (Object.hasOwn(run, 'failure')) throw run.failure;
        assertCurrent(manager, originals);
        if (Object.hasOwn(run, 'failure')) throw run.failure;
        if (record.computeRuns !== runs || runs.get(prepared) !== run ||
            record.computeLiveRuns !== liveRuns || !liveRuns.has(run) ||
            run.closed || run.runtime !== runtime || run.prepared !== prepared ||
            run.request !== request || run.manager !== manager ||
            run.sourceProfile !== sourceProfile || run.value !== value) {
          throw clientOperationError('ForeignInstalledComputeRun');
        }
        return value;
      }
      run = {runtime, prepared, request, manager, sourceProfile, original: undefined, admission: undefined,
        value: undefined, closed: false};
      if (liveRuns.size === 4096) throw clientOperationError('InstalledComputeRunLimit');
      runs.set(prepared, run);
      liveRuns.add(run);
      try {
        // Capture cleanup before acquiring the original. Failure after start
        // cannot be repaired by issuing another admission or a zero report.
        run.retire = runtime.clientProgramInstalledManagedRunRetire;
        run.cleanup = runtime.clientProgramNodeManagedRunCleanup;
        run.check = runtime.clientProgramInstalledManagedRunCheck;
        if (![run.retire, run.check].every(value => typeof value === 'function')) {
          throw clientOperationError('NodeManagedRunRuntimeUnavailable');
        }
        const originalRequest = originalSourceManagedHostRequest(originals, prepared);
        const constructInvocation = typeof prepareInvocation !== 'function' ? undefined : (artifact: unknown) => {
          if (run.queryInvocation !== undefined) throw clientOperationError('ForeignInstalledComputeRun');
          // The same Request backed this complete invocation group before the
          // callback. Retain partial originals on the existing Host record,
          // before the next issuer/current/Module step can fail.
          const retainedInvocation: RetainedQueryInvocation = {preparedProgram: prepared, requestIdentity: request,
            compiled: undefined, runDefinition: undefined, createdAt: undefined,
            validUntil: undefined, queryTimePreparation: undefined, queryTime: undefined};
          run.queryInvocation = retainedInvocation;
          const invocation = Reflect.apply(prepareInvocation, undefined,
            [prepared, request, artifact, retainedInvocation]);
          if (invocation.retained !== retainedInvocation) throw clientOperationError('ForeignInstalledComputeRun');
          // Only the necessary immutable view survives ModuleBody. Its
          // temporary opaque Option carrier is not another retained root.
          run.queryInvocation = invocation.retained;
          run.queryTimePreparation = invocation.retained.queryTimePreparation;
          return invocation.original;
        };
        const funded = sourceProfile === undefined
          ? manager.adoptPreparation?.(prepared, originalRequest, request, constructInvocation)
          : manager.adoptCapturePreparation?.(prepared, originalRequest, request,
            () => retainedManagedCaptureInventory(originals!, run),
            constructInvocation, captureJournal);
        if (funded !== undefined) {
          run.original = funded.original;run.value = funded.value;run.preparationFunded = true;
          // Core now retains the same inventory through its original Plan.
          // Do not leave a second strong preparation graph on the Host record.
          returnManagedCaptureInventory(run);
        } else {
          // An explicitly separate, not Request-owned purpose keeps its
          // original admission. A failed Request constructor never lands here.
          run.prepare = runtime.clientProgramNodeManagedRunPrepare;
          run.begin = sourceProfile === undefined ? runtime.clientProgramInstalledManagedSourceFreeBegin
            : runtime.clientProgramInstalledManagedRunBegin;
          if (![run.cleanup, run.prepare, run.begin].every(value => typeof value === 'function')) {
            throw clientOperationError('NodeManagedRunRuntimeUnavailable');
          }
          run.original = manager.prepareRun!(prepared);
          assertCurrent(manager, originals);
          run.admission = checked(Reflect.apply(run.prepare, runtime, [run.original, prepared]));
          run.value = checked(Reflect.apply(run.begin, runtime,
            [run.admission, prepared, request, run.preparedSequences]));
        }
        run.preparedSequences = undefined;
        assertCurrent(manager, originals);
        checked(Reflect.apply(run.check!, runtime, [run.value, prepared, request]));
        return run.value;
      } catch (error) {run.failure = error; throw error;}
    },
    canRetireManagedPreparation() {
      return typeof (sourceManaged ?? computeManaged)?.retireRun === 'function';
    },
    retireManagedComputeRun(prepared: object) {
      const runs = record.computeRuns, liveRuns = record.computeLiveRuns;
      const run = runs?.get(prepared);
      if (run === undefined) return;
      if (run.prepared !== prepared || run.runtime !== moon) {
        throw clientOperationError('ForeignInstalledComputeRun');
      }
      // This private operation is called by the complete dispatch retirement
      // predicate, not by a terminal result projection or handler completion.
      const contentRetirement = run.preparationKind === 'serialization-plan' || run.preparationKind === 'keyed-content-plan' ||
        run.preparationKind === 'model-plan' && run.contentPreparation !== undefined;
      const modelRetirement = run.preparationKind === 'model-plan';
      const modelOriginal = run.model as LocalModelPlan | undefined;
      const mockSourceRetirement = run.mockSourceReads !== undefined;
      const effectRetirement = run.preparationKind === 'effect-plan';
      const effectValue = run.value, effectRequest = run.request, effectOriginal = run.original,
        effectPlan = run.operationPlan;
      if (modelRetirement && run.retiringModel) throw clientOperationError('InstalledModelCleanupPending');
      if (contentRetirement && run.retiringContent) throw clientOperationError('InstalledContentRunCleanupPending');
      if (mockSourceRetirement && run.retiringMockSources) throw clientOperationError('InstalledMockSourceCleanupPending');
      if (effectRetirement && run.retiringEffect) throw clientOperationError('InstalledEffectRunCleanupPending');
      if (modelRetirement) run.retiringModel = true;
      if (contentRetirement) run.retiringContent = true;
      if (mockSourceRetirement) run.retiringMockSources = true;
      if (effectRetirement) run.retiringEffect = true;
      try {
        if (run.selecting) throw clientOperationError('InstalledEffectPlanSelectionPending');
        returnManagedCaptureInventory(run);
        if (['serialization-plan', 'keyed-content-plan'].includes(run.preparationKind!) && run.value === undefined) {
          // No prefix start can precede an adopted Run. The original Request
          // still owns its partial constructor and aborts it on existing cleanup.
          record.computeRuns!.delete(prepared); record.computeLiveRuns!.delete(run);
          for (const key of Object.keys(run)) (run as Record<string, unknown>)[key] = undefined;
          run.closed = true; return;
        }
        if (run.preparationKind === 'model-plan' && run.value === undefined) {
          // Construction unwound; a Scope can predate a refused completion.
          // This failed preparation has entered neither dispatch nor a read.
          const model = modelOriginal;
          if (model === undefined) throw clientOperationError('ForeignInstalledModelPreparation');
          const scope = model.scope, compiled = model.compiled,
            definition = model.runDefinition, graph = model.graph;
          const releaseAliases = run.releaseModelAliases, releaseSelection = run.releaseModelSelection;
          if (model.taken || model.read !== undefined || model.components?.some(member => member.taken || member.read !== undefined)) {
            throw clientOperationError('InstalledMockModelCleanupPending');
          }
          if (scope !== undefined && model.scopeFinished !== true) {
            const finished = model.components === undefined
              ? model.control.finishCheckedClientInferOriginalReadScope(compiled, definition, graph, scope, true)
              : finishNodeInferOriginalReadScopes(model as unknown as OriginalReadGroup);
            if (finished !== true) {
              throw clientOperationError('InstalledMockModelCleanupPending');
            }
            if (model.scope !== scope || model.compiled !== compiled ||
                model.runDefinition !== definition || model.graph !== graph) {
              throw clientOperationError('ForeignInstalledModelPreparation');
            }
            model.scopeFinished = true;
          }
          // Scope finish crosses its original reservation/current callback.
          // A successful old Scope finish cannot retire a replaced Host bag,
          // Model carrier, request or cleanup method from that callback.
          if (record.computeRuns !== runs || record.computeLiveRuns !== liveRuns ||
              runs!.get(prepared) !== run || liveRuns?.has(run) !== true ||
              run.prepared !== prepared || run.runtime !== moon || run.closed ||
              run.model !== model || run.preparationKind !== 'model-plan' ||
              run.value !== effectValue || run.request !== effectRequest || run.original !== effectOriginal ||
              run.releaseModelAliases !== releaseAliases || run.releaseModelSelection !== releaseSelection) {
            throw clientOperationError('ForeignInstalledModelPreparation');
          }
          Reflect.apply(releaseAliases!, model, []);
          Reflect.apply(releaseSelection!, run, [prepared]);
          runs!.delete(prepared); liveRuns!.delete(run);
          for (const key of Object.keys(run)) (run as Record<string, unknown>)[key] = undefined;
          run.closed = true;
          return;
        }
        if (modelRetirement && modelOriginal?.selection !== undefined &&
            !modelOriginal.taken && modelOriginal.read === undefined &&
            modelOriginal.scope !== undefined && modelOriginal.scopeFinished !== true) {
          const finished = modelOriginal.components === undefined
            ? modelOriginal.control.finishCheckedClientInferOriginalReadScope(modelOriginal.compiled,
              modelOriginal.runDefinition, modelOriginal.graph, modelOriginal.scope, true)
            : finishNodeInferOriginalReadScopes(modelOriginal as unknown as OriginalReadGroup);
          if (finished !== true) {
            throw clientOperationError('InstalledModelCleanupPending');
          }
          modelOriginal.scopeFinished = true;
          if (record.computeRuns!.get(prepared) !== run || !record.computeLiveRuns!.has(run) ||
              run.prepared !== prepared || run.runtime !== moon || run.closed || run.model !== modelOriginal ||
              run.preparationKind !== 'model-plan' || run.value !== effectValue ||
              run.request !== effectRequest || run.original !== effectOriginal) {
            throw clientOperationError('ForeignInstalledModelPreparation');
          }
        }
        if (run.contentCleanup?.cleanupPending()) throw clientOperationError('InstalledContentPhysicalCleanupPending');
        finishInstalledEffectModelScope(run, true, checked);
        if (effectRetirement && (record.computeRuns!.get(prepared) !== run || !record.computeLiveRuns!.has(run) ||
            run.prepared !== prepared || run.runtime !== moon || run.closed ||
            run.preparationKind !== 'effect-plan' || run.value !== effectValue || run.request !== effectRequest ||
            run.original !== effectOriginal || run.operationPlan !== effectPlan)) {
          throw clientOperationError('ForeignInstalledEffectManagedRun');
        }
        if (run.preparationKind === 'effect-plan' && run.controlConstruction !== undefined) {
          if (typeof run.retireControlConstruction !== 'function' ||
              Reflect.apply(run.retireControlConstruction, run.controlConstruction, []) !== true) {
            throw clientOperationError('InstalledEffectControlConstructionCleanupPending');
          }
        }
        if (effectRetirement && (record.computeRuns!.get(prepared) !== run || !record.computeLiveRuns!.has(run) ||
            run.prepared !== prepared || run.runtime !== moon || run.closed ||
            run.preparationKind !== 'effect-plan' || run.value !== effectValue || run.request !== effectRequest ||
            run.original !== effectOriginal || run.operationPlan !== effectPlan)) {
          throw clientOperationError('ForeignInstalledEffectManagedRun');
        }
        if (run.preparationFunded) {
          // Metadata owns its actual first-admission loan, independently of
          // semantic handler completion. Unknown COMMIT keeps that loan until
          // the same native Journal closes; normal ACK has already returned it.
          run.manager.retireOriginalExplanation?.(prepared, run.original);
          if ((run.preparationKind === 'serialization-plan' || run.preparationKind === 'model-plan' &&
              run.serialization !== undefined) && !run.serializationCleaned) {
            if (Reflect.apply(run.cleanupSerialization!, run.content, [run.value, run.serialization]) !== true) {
              throw clientOperationError('InstalledContentRunCleanupPending');
            }
            // Spend only this original prefix's ACK before parent retirement
            // can sever its payload or a consumed borrow return can throw.
            run.serializationCleaned = true;
          }
          const sameValue = run.value, sameRequest = run.request, sameOriginal = run.original;
          const sameSourceReads = run.mockSourceReads, releaseSourceAliases = run.releaseMockSourceAliases;
          try {checked(Reflect.apply(run.retire!,run.runtime,[run.value]));}
          catch (cause) {
            const severed = effectRetirement
              ? moon.clientProgramInstalledPreparationPayloadSevered(effectValue,effectRequest)
              : run.runtime.clientProgramInstalledPreparationPayloadSevered(run.value,run.request);
            if (severed!==true) throw cause;
          }
          // Both the original retire and its one existing fallback observation
          // can call current. Neither may replace the same Effect record before
          // its aliases are cut and its original Request borrower is consumed.
          if (effectRetirement && (record.computeRuns!.get(prepared) !== run || !record.computeLiveRuns!.has(run) ||
              run.prepared !== prepared || run.runtime !== moon || run.closed ||
              run.preparationKind !== 'effect-plan' || run.value !== effectValue || run.request !== effectRequest ||
              run.original !== effectOriginal || run.operationPlan !== effectPlan)) {
            throw clientOperationError('ForeignInstalledEffectManagedRun');
          }
          if (modelRetirement && (record.computeRuns!.get(prepared) !== run ||
              !record.computeLiveRuns!.has(run) || run.prepared !== prepared || run.runtime !== moon ||
              run.closed || run.model !== modelOriginal || run.preparationKind !== 'model-plan' ||
              run.value !== sameValue || run.request !== sameRequest || run.original !== sameOriginal)) {
            throw clientOperationError('ForeignInstalledModelPreparation');
          }
          if (mockSourceRetirement) {
            // Native retirement and physical close are separate duties. Cut
            // only this installation's SAME acknowledged read records before
            // returning the parent borrower, including a consumed-return error.
            if (record.computeRuns!.get(prepared) !== run || run.prepared !== prepared || run.closed ||
                run.runtime !== moon || run.value !== sameValue || run.request !== sameRequest ||
                run.original !== sameOriginal || run.mockSourceReads !== sameSourceReads ||
                run.releaseMockSourceAliases !== releaseSourceAliases || typeof releaseSourceAliases !== 'function') {
              throw clientOperationError('InstalledSourcePreparationMismatch');
            }
            Reflect.apply(releaseSourceAliases, run, [prepared, sameRequest]);
          }
          // Content's alias release also removes the shared selection. Release
          // the Model's aliases while that selection can still prove its owner.
          if (run.preparationKind === 'model-plan' && !run.modelAliasesReleased) {
            Reflect.apply(run.releaseModelAliases!, modelOriginal, []);
            run.releaseModelSelection!(prepared);
            run.modelAliasesReleased = true;
          }
          if (contentRetirement) {
            if (record.computeRuns!.get(prepared) !== run || run.prepared !== prepared || run.closed ||
                run.value !== sameValue || run.request !== sameRequest || run.original !== sameOriginal) {
              throw clientOperationError('ForeignInstalledContentRun');
            }
            if (!run.contentAliasesReleased) {
              if (run.contentPreparation?.managed !== run || typeof run.releaseContentAliases !== 'function') {
                throw clientOperationError('ForeignInstalledContentRun');
              }
              Reflect.apply(run.releaseContentAliases, run.contentPreparation, [run]);
              run.contentAliasesReleased = true;
              run.releaseContentAliases = run.contentPreparation = undefined;
            }
          }
          if (run.modelMembers !== undefined) for (const member of run.modelMembers) {
            member.model = member.modelSelection = member.modelDemand = member.modelScope = undefined;
            member.modelComponent = member.modelPreparation = member.modelRead = member.modelRuntimeView = undefined;
          }
          run.modelScopes=run.modelMembers=run.modelScope=run.model=run.modelDemand=run.definitionOriginal=run.operationPlan=undefined;
          run.contentOriginal=run.contentCleanup=undefined;
          run.modelSelection=run.modelComponent=run.modelComponents=run.sourceInputs=undefined;
          run.publicationControl=run.modelRunDefinition=run.modelPreparation=run.modelRead=undefined;
          run.mockSourceReads=undefined;
          run.requestInput=run.selection=run.selectionResult=run.selectionFailure=undefined;
          run.contentGraph = run.contentRecipe = run.selectedKeyed = run.contentCompilation = undefined;
          run.contentPlan = run.contentLimits = run.contentWorkspace = run.serialization = undefined;
          // Retire all immutable invocation aliases before consuming the
          // original input borrower, whose parent settlement can still fail.
          run.queryInvocation=run.queryTimePreparation=undefined;
          run.manager.severPreparation!(prepared,run.original);
          (run as ComputeRunRetention).prepared=undefined;run.closed=true;
          // Keep a weak-key tombstone but no Prepared in this continuation.
          // Returning registry/handler holders may now complete the same debit.
          run.finishRetirement = managedPreparationRetirementContinuation(run,record);
          return run.finishRetirement;
        }
        finishInstalledEffectModelScope(run, true, checked);
        if (run.value !== undefined) checked(Reflect.apply(run.retire!, run.runtime, [run.value]));
        else if (run.admission !== undefined) checked(Reflect.apply(run.cleanup!, run.runtime, [run.admission]));
        // A failed same-Request Model constructor has no adopted manager Run.
        // Its existing producer/input cleanup owns that original initial parent.
        if (run.original !== undefined && !(run.preparationKind === 'effect-plan' &&
            run.requestInput !== undefined && run.value === undefined)) run.manager.retireRun!(prepared, run.original as object);
        run.closed = true;
        record.computeRuns!.delete(prepared);
        record.computeLiveRuns!.delete(run);
        for (const key of Object.keys(run)) (run as Record<string, unknown>)[key] = undefined;
      } finally {
        if (modelRetirement) run.retiringModel = false;
        if (contentRetirement) run.retiringContent = false;
        if (mockSourceRetirement) run.retiringMockSources = false;
        if (effectRetirement) run.retiringEffect = false;
      }
    },
    assertUnadmittedSourceRequest(runtime: PreparationRuntime, prepared: object, request: object) {
      if (runtime !== moon || request === undefined || record.computeRuns?.has(prepared)) {
        throw clientOperationError('ForeignInstalledComputeRun');
      }
      assertInitialControlHostPreparation(originals);
      if (sourceManaged !== undefined) assertSourceManagedInstallationCurrent(sourceManaged, originals);
      else if (computeManaged !== undefined) assertManagedComputeInstallationCurrent(computeManaged, originals);
      else throw clientOperationError('NodeManagedRunAdmissionUnavailable');
      originalSourceManagedHostRequest(originals, prepared);
    },
    isOriginalManagedComputePreparationRefusal(error: unknown, prepared: object, request: object) {
      const run = record.computeRuns?.get(prepared)!, original = run?.preAdmissionRefusal;
      if (original === undefined || request === undefined || original.error !== error || run.failure !== error ||
          run.prepared !== prepared || original.prepared !== prepared || run.request !== request ||
          original.request !== request || run.runtime !== moon || run.closed ||
          run.original !== undefined || run.admission !== undefined || run.value !== undefined ||
          original.control !== originalInstallation!.initialControl ||
          (error as {cleanupPending?: unknown}).cleanupPending === true ||
          (error as {cleanupHandle?: unknown}).cleanupHandle !== undefined) return false;
      assertInitialControlHostPreparation(originals);
      if (computeManaged !== undefined) assertManagedComputeInstallationCurrent(computeManaged, originals);
      else if (sourceManaged !== undefined) assertSourceManagedInstallationCurrent(sourceManaged, originals);
      else return false;
      return true;
    },
    managedComputePublicationPreparation(runtime: PreparationRuntime, prepared: object) {
      const run = record.computeRuns?.get(prepared);
      if (run === undefined || !run.preparationFunded) return undefined;
      if (run.runtime !== runtime || run.prepared !== prepared || run.closed || Object.hasOwn(run, 'failure')) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      return run.manager.publicationPreparation!(prepared);
    },
    managedComputeExplanationPreparation(runtime: PreparationRuntime, prepared: object) {
      const run = record.computeRuns?.get(prepared);
      if (run === undefined || !run.preparationFunded ||
          typeof run.manager.originalExplanationPreparation !== 'function') return undefined;
      if (runtime !== moon || run.prepared !== prepared || run.runtime !== runtime || run.closed || Object.hasOwn(run, 'failure')) {
        throw clientOperationError('ForeignInstalledComputeRun');
      }
      const original = run.manager.originalExplanationPreparation(prepared);
      // The original manager's current check can synchronously retire this
      // Host bag while its lower cleanup still owns the context. Do not hand
      // that context to a new publication after the original Host loses it.
      if (record.computeRuns?.get(prepared) !== run || !run.preparationFunded ||
          runtime !== moon || run.prepared !== prepared || run.runtime !== runtime ||
          run.closed || Object.hasOwn(run, 'failure')) {
        throw clientOperationError('ForeignInstalledComputeRun');
      }
      return original;
    },
    managedComputeReservePublication(runtime: PreparationRuntime, prepared: object) {
      const run = record.computeRuns?.get(prepared);
      if (run === undefined || !run.preparationFunded || run.runtime !== runtime ||
          run.prepared !== prepared || run.closed || Object.hasOwn(run, 'failure')) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      return run.manager.reservePublication!(prepared) as ReturnType<NonNullable<DispatchInstallation['beforePublication']>>;
    },
    managedComputeInvocationOriginal(runtime: PreparationRuntime, prepared: object) {
      const run = record.computeRuns?.get(prepared);
      if (run === undefined) return undefined;
      if (run.runtime !== runtime || run.prepared !== prepared || run.closed || Object.hasOwn(run, 'failure')) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      if (!run.preparationFunded) return undefined;
      if (run.queryInvocation === undefined) return undefined; // Existing untimed module.
      return runtimeCore(runtime).publicationControl.checkedClientManagedQueryInvocationOriginal(
        run.value, prepared, run.queryInvocation) as Parameters<typeof inferTaskRunAdmission>[0]['invocationOriginal'];
    },
    prepareManagedContentGraph(runtime: PreparationRuntime, prepared: object, options: ContentGraphArgs[4],
        intermediate: ContentGraphArgs[5], modelOccurrence?: ContentGraphArgs[6]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareContentGraph !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const control = runtimeCore(runtime).publicationControl;
      return manager.prepareContentGraph(prepared, originalSourceManagedHostRequest(originals, prepared),
        (parent, input, contracts, effectful: boolean = false) => {
          if (effectful ? !intermediate || modelOccurrence === undefined : modelOccurrence !== undefined) {
            throw clientOperationError('ForeignInstalledSourceProducer');
          }
          const acquisitions = effectful ? runtime.clientProgramEffectAcquisitionCount
            : runtime.clientProgramAcquisitionCount;
          return Reflect.apply(acquisitions, runtime, [prepared]) === 0
            ? control.prepareCheckedClientRequestSerializationGraph(
              parent, input, contracts, prepared, options, intermediate, modelOccurrence)
            : control.prepareCheckedClientRequestAcquiredSerializationGraph(
              parent, input, contracts, prepared, options, intermediate, modelOccurrence);
        });
    },
    prepareManagedContentCompilation(runtime: PreparationRuntime, prepared: object, graph: unknown) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareContentCompilation !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const control = runtimeCore(runtime).publicationControl;
      return manager.prepareContentCompilation(prepared, originalSourceManagedHostRequest(originals, prepared), graph,
        (parent, input, originalGraph, contracts) => control.prepareCheckedClientRequestSerializationCompilation(
          parent, input, originalGraph, contracts));
    },
    issueManagedEffectMaterials(runtime: PreparationRuntime, prepared: object, allowed: unknown,
        definition: unknown, identity: unknown, compilation: unknown) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.issueEffectMaterials !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.issueEffectMaterials(prepared,
        originalSourceManagedHostRequest(originals, prepared), allowed, definition, identity, compilation);
    },
    issueManagedEffectJournalMaterials(runtime: PreparationRuntime, prepared: object, allowed: unknown,
        definition: unknown, identity: unknown) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.issueEffectJournalMaterials !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.issueEffectJournalMaterials(prepared,
        originalSourceManagedHostRequest(originals, prepared), allowed, definition, identity);
    },
    admitManagedEffectMaterials(runtime: PreparationRuntime, prepared: object, wire: string, runDefinitionCid: string,
        compilation: OrdinaryEffectMaterialArgs[4], identity: OrdinaryEffectMaterialArgs[5],
        features: OrdinaryEffectMaterialArgs[6]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.admitEffectMaterials !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const run = record.computeRuns?.get(prepared);
      if (run !== undefined && Object.hasOwn(run, 'failure')) throw run.failure;
      let requestInput: RetainEffectInputArgs[0], requestIdentity = identity;
      if (run === undefined) {
        requestInput = originalSourceManagedHostRequest(originals, prepared);
      } else {
        // Signing's pending call may have ended while its SAME adopted Run
        // still owns these immutable materials. Borrow that retained input;
        // the manager keeps its exact original/current and complete bindings.
        if (run.preparationKind !== 'effect-plan' || run.runtime !== runtime ||
            run.manager !== manager || run.prepared !== prepared || run.closed ||
            !record.computeLiveRuns?.has(run) || run.requestInput === undefined) {
          throw clientOperationError('ForeignInstalledEffectManagedRun');
        }
        // Journal re-admission creates logical identity DATA, not another
        // Request owner. Compare every original intent field, then keep the
        // adopted Run's exact identity for the retained material binding.
        requestInput = run.requestInput as RetainEffectInputArgs[0];
        requestIdentity = run.request;
        if (runtime.clientRequestRelation(identity, requestIdentity) !== 1) {
          throw clientOperationError('ForeignInstalledEffectManagedRun');
        }
      }
      const materials = manager.admitEffectMaterials(prepared,
        requestInput, wire, runDefinitionCid, compilation, requestIdentity, features);
      if (run !== undefined && Object.hasOwn(run, 'failure')) throw run.failure;
      if (run !== undefined && (record.computeRuns?.get(prepared) !== run ||
          !record.computeLiveRuns?.has(run) || run.closed || run.runtime !== runtime ||
          run.preparationKind !== 'effect-plan' || run.manager !== manager ||
          run.prepared !== prepared || run.requestInput !== requestInput || run.request !== requestIdentity)) {
        throw clientOperationError('ForeignInstalledEffectManagedRun');
      }
      return materials;
    },
    reserveManagedEffectOriginal(runtime: PreparationRuntime, prepared: object, material: string,
        installations: OrdinarySourceArgs<'reserveEffectOriginal'>[3]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.reserveEffectOriginal !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.reserveEffectOriginal(prepared,
        originalSourceManagedHostRequest(originals, prepared), material, installations);
    },
    captureManagedModelOriginal<Value>(runtime: PreparationRuntime, prepared: object,
        construct: (parent: unknown, receipt: object) => Value) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.captureModelOriginal !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.captureModelOriginal(prepared,
        originalSourceManagedHostRequest(originals, prepared), construct);
    },
    prepareManagedModelMaterials(runtime: PreparationRuntime, prepared: object, count: OrdinaryModelMaterialArgs[2],
        wireAt: OrdinaryModelMaterialArgs[3], containers: OrdinaryModelMaterialArgs[4]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareModelMaterials !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.prepareModelMaterials(prepared,
        originalSourceManagedHostRequest(originals, prepared), count, wireAt, containers);
    },
    prepareManagedModelBinding(runtime: PreparationRuntime, prepared: object, providerId: string,
        installation: OrdinaryModelBindingArgs[3], contract: OrdinaryModelBindingArgs[4], configuration: OrdinaryModelBindingArgs[5]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareModelBinding !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.prepareModelBinding(prepared,
        originalSourceManagedHostRequest(originals, prepared), providerId, installation, contract, configuration);
    },
    prepareManagedModelGraph(runtime: PreparationRuntime, prepared: object, occurrence: unknown,
        execution: unknown, serializationGraph: unknown, admittedProvider?: unknown) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareModelGraph !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      const control = runtimeCore(runtime).publicationControl;
      return manager.prepareModelGraph(prepared,
        originalSourceManagedHostRequest(originals, prepared), occurrence, execution, serializationGraph,
        serializationGraph === undefined ? undefined :
          (parent, input, originalOccurrence, selected, originalExecution, contracts) =>
            control.prepareClientRequestSerializedInferGraph(parent, input, originalOccurrence,
              selected, originalExecution, contracts),
        record.managedSourceProfile?.fileReadDeclarations, admittedProvider);
    },
    prepareManagedModelCompilation(runtime: PreparationRuntime, prepared: object, graph: unknown) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareModelCompilation !== 'function') {
        throw clientOperationError('NodeManagedRunCompilationUnavailable');
      }
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent
        : assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.prepareModelCompilation(prepared,
        originalSourceManagedHostRequest(originals, prepared), graph);
    },
    managedComputeCompilationOriginal(runtime: PreparationRuntime, prepared: object) {
      const run = record.computeRuns?.get(prepared);
      if (run === undefined || !run.preparationFunded) return undefined;
      if (run.runtime !== runtime || run.prepared !== prepared || run.closed || Object.hasOwn(run, 'failure')) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      // The driver owns the staged compilation under this Run's existing
      // preparation borrow. No cache, recompile or copied wire creates it.
      const original = run.manager.compilationOriginal!(prepared);
      if (original === undefined) throw clientOperationError('NodeManagedRunCompilationUnavailable');
      return original;
    },
    managedComputePublicationOriginal(runtime: PreparationRuntime, prepared: object) {
      const run = record.computeRuns?.get(prepared);
      const manager = sourceManaged ?? computeManaged;
      if (run === undefined && manager === undefined) return undefined; // Explicit non-managed path.
      if (runtime !== moon || run !== undefined &&
          (run.runtime !== runtime || run.prepared !== prepared || run.closed || Object.hasOwn(run, 'failure'))) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      // Before admission, borrow the staged pure preparation. After begin, its
      // canonical owner has moved into the live Core Run. Neither path creates
      // a Run, reruns proof, nor retains a second strong plan cache.
      const authoringContext = (run?.manager ?? manager)!.authoringContextOriginal!(prepared,
        originalSourceManagedHostRequest(originals, prepared));
      if (record.computeRuns?.get(prepared) !== run || runtime !== moon ||
          run !== undefined && (run.runtime !== runtime || run.prepared !== prepared ||
            run.closed || Object.hasOwn(run, 'failure'))) {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      // Model/Content admission can precede its Host Run record. Borrow only
      // the existing Request proof; no unissued module/Run is manufactured.
      if (run === undefined) return Object.freeze({authoringContext});
      if (run.value !== undefined) return Object.freeze({kind: 'installed_run', value: run.value, authoringContext});
      if (run.preparedSequences !== undefined) return Object.freeze({kind: 'preparation', value: run.preparedSequences, authoringContext});
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    },
    bindManagedComputeRunObservation(prepared: object, ref: WireRunRef) {
      return bindManagedComputeRunObservation(record, prepared, ref, clientOperationError);
    },
    managedComputeUsageReader(ref: WireRunRef) {
      return managedComputeUsageReader(record, ref);
    },
    sourcePreparation() {
      if (sourceManaged === undefined) return undefined;
      // Missing or retired selected coverage cannot become an unselected SDK
      // connection. Check the exact wrapper in its private original inventory.
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      return sourceManaged;
    },
    localFilesLookupExecutionPolicy(runtime: PreparationRuntime) {
      if (runtime !== moon) throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      if ((projectSourcePreparation === undefined) === (mockPreparation === undefined)) return undefined;
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      let selected;
      if (projectSourcePreparation !== undefined) {
        const bundle = projectSourcePreparation.originalsForRuntime(moon);
        selected = localFilesLookupExecutionPolicy(bundle.sources.map(source => source.limits));
      } else {
        const bundle = mockPreparation!.originalsForRuntime(moon);
        if (bundle.physicalKind !== 'declared-json-document') return undefined;
        // The selected Local installation supplies its existing service policy,
        // not a file-count assertion about this declaration or sample data.
        selected = localFilesLookupExecutionPolicy([LOCAL_FILES_DEFAULT_LIMITS]);
      }
      return localResourceLookupExecutionPolicy(moon, moon.clientLocalResourcePolicyOriginal() as Parameters<typeof localResourceLookupExecutionPolicy>[1], selected);
    },
    originalProjectLocalFiles(runtime: PreparationRuntime) {
      if (runtime !== moon || originals === undefined) throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      return readInstalledProjectSourcePreparation(originals);
    },
    installProjectSources(runtime: PreparationRuntime, baseEnvironmentWire: string,
        authorizationFor: ProjectSourceInstallation['authorizationFor']) {
      if (runtime !== moon || projectSourcePreparation === undefined || mockPreparation !== undefined) {
        throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      }
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      const prepare = preparation.prepareManagedSourceRun;
      // Forward the existing SAME Host service, not a Connector-owned Root or
      // an independently selected manager. The actual returned profile below
      // is the same one required by that service's original identity fence.
      const acquired = installPreparedProjectLocalFiles({moon, preparation: projectSourcePreparation,
        sourceManaged: sourceManaged! as ProjectSourceInstallation['sourceManaged'],
        baseEnvironmentWire, authorizationFor, nativeFilesystem: localProjectFilesystem(),
        construction: installedSourceConfigurationReader(preparation.sourceInitializationServices(
          moon, originalInstallation!.root!, userInfo().username)),
        prepareManagedContentRun(prepared, request, graph, recipe, constructPlan, contentPreparation) {
          return preparation.prepareManagedKeyedContentRun(moon!, prepared as object, request as object,
            graph as KeyedContentArgs[2], recipe as KeyedContentArgs[3], constructPlan, contentPreparation as ContentPreparation);
        },
        prepareManagedRun({preparedProgram, requestIdentity, sourceProfile, prepareInvocation, captureJournal}) {
          return Reflect.apply(prepare, preparation,
            [moon, preparedProgram, requestIdentity, sourceProfile, prepareInvocation, captureJournal]);
        }});
      return acquired.then(async profile => {
        if (record.managedSourceProfile !== undefined) {
          throw await retainInstalledHostInitializationFailure(
            clientOperationError('InstalledSourcePreparationChanged'), {sourceProfile: profile});
        }
        record.managedSourceProfile = originalInstallation!.managedSourceProfile = profile;
        return profile;
      });
    },
    localFilesEffectLimits(runtime: PreparationRuntime) {
      if (runtime !== moon || projectSourcePreparation === undefined || mockPreparation !== undefined) {
        throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      }
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      const bundle = projectSourcePreparation.originalsForRuntime(moon);
      // These supported request ceilings are derived from the retained Local
      // installation and existing Effect limits, not physical backing or Allow.
      // Each connector still enforces its own original entry's file ceiling.
      let maxFileBytes = 0;
      for (const entry of bundle.sources) maxFileBytes = Math.max(maxFileBytes, entry.limits.maxFileBytes);
      return Object.freeze({maxFileBytes,
        maxRows: 100, maxRequestBytes: 100000, maxResponseBytes: 65536, maxEffects: 16});
    },
    async installProjectEffects(runtime: PreparationRuntime, baseEnvironmentWire: string,
        authorizationFor: ProjectEffectInstallation['authorizationFor'], principalId: string,
        effectResources: ProjectEffectInstallation['effectResources'], sourceBindings: ProjectEffectInstallation['sourceBindings'],
        installationServices: ProjectEffectInstallation['installationServices'], sourceProfile: ProjectEffectInstallation['sourceProfile']) {
      if (runtime !== moon || projectSourcePreparation === undefined || mockPreparation !== undefined) {
        throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      }
      if (sourceProfile === undefined || sourceProfile !== record.managedSourceProfile ||
          sourceProfile !== originalInstallation!.managedSourceProfile) {
        throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      }
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      const nativeFilesystem = localProjectFilesystem();
      const runtimeBundleCid = await installedRuntimeBundleCid(runtimeUrl);
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      if (sourceProfile !== record.managedSourceProfile ||
          sourceProfile !== originalInstallation!.managedSourceProfile) {
        throw clientOperationError('ForeignInstalledProjectSourcePreparation');
      }
      return installPreparedProjectLocalFileEffects({moon, preparation: projectSourcePreparation,
        sourceManaged: sourceManaged!, baseEnvironmentWire, authorizationFor, principalId, sourceBindings, installationServices, sourceProfile,
        runtimeBundleCid, ledgerRoot: join(originalInstallation!.root!, 'state', 'effects', 'ledger'),
        nativeFilesystem, effectResources,
        assertCurrent: () => assertSourceManagedInstallationCurrent(sourceManaged, originals)} as
        ProjectEffectInstallation & Readonly<{assertCurrent(): void}>);
    },
    async installMockSources(runtime: PreparationRuntime, baseEnvironmentWire: string,
        authorizationFor: MockSourceInstallation['authorizationFor'], installationServices: MockSourceInstallation['installationServices'],
        seedStoreFor: MockSourceInstallation['seedStoreFor']) {
      if (runtime !== moon || mockPreparation === undefined) {
        throw clientOperationError('ForeignInstalledMockPreparation');
      }
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      const prepareSource = preparation.prepareManagedSourceRun;
      if (typeof prepareSource !== 'function') throw clientOperationError('NodeManagedRunAdmissionUnavailable');
      const profile = await installPreparedProjectMockSources({moon, mockPreparation,
        sourceManaged: sourceManaged! as MockSourceInstallation['sourceManaged'], installationServices,
        baseEnvironmentWire, authorizationFor, seedStoreFor,
        readAsset: path => readInitialControlInstallationAsset(control, originals, path),
        effectManagedRun: (prepared, request) => preparation.effectManagedPlanRun(moon!, prepared as object, request as object),
        prepareManagedSourceRun({preparedProgram, requestIdentity, prepareInvocation, captureJournal}) {
          const value = Reflect.apply(prepareSource, preparation,
            [moon, preparedProgram, requestIdentity, record.managedSourceProfile, prepareInvocation, captureJournal]);
          const run = record.computeRuns?.get(preparedProgram);
          if (run?.value !== value || run!.runtime !== moon || run!.prepared !== preparedProgram ||
              run!.request !== requestIdentity || run!.sourceProfile !== record.managedSourceProfile || run!.closed) {
            throw clientOperationError('ForeignInstalledSourcePreparation');
          }
          return run!;
        },
        prepareManagedModelRun: (prepared, request, model) => preparation.prepareManagedModelRun(moon!,
          prepared, request as object, model as LocalModelPlan)});
      if (record.managedSourceProfile !== undefined) {
        throw await retainInstalledHostInitializationFailure(
          clientOperationError('InstalledSourcePreparationChanged'), {sourceProfile: profile});
      }
      record.managedSourceProfile = originalInstallation!.managedSourceProfile = profile;
      record.mockSourceProfile = profile;
      return profile;
    },
    async installMockEffects(runtime: PreparationRuntime, baseEnvironmentWire: string,
        authorizationFor: MockEffectInstallation['authorizationFor'], principalId: string,
        effectResources: MockEffectInstallation['effectResources'], sourceProfile: InstalledMockSourceProfile | undefined,
        observeWrite: MockEffectInstallation['observeWrite'], installationServices: MockEffectInstallation['installationServices']) {
      if (runtime !== moon || mockPreparation === undefined) {
        throw clientOperationError('ForeignInstalledMockPreparation');
      }
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      const bundle = mockPreparation!.originalsForRuntime(moon);
      if (sourceProfile !== record.mockSourceProfile || !Array.isArray(sourceProfile?.sources) ||
          sourceProfile.sources.length !== bundle.sources.length) {
        throw clientOperationError('ForeignInstalledMockSourceBinding');
      }
      if (bundle.writables.length === 0) {
        if (bundle.sources.every(source => source.seedRows === true)) return undefined;
        throw clientOperationError('ForeignInstalledMockSourceBinding');
      }
      return installPreparedProjectMockEffects({moon, mockPreparation, baseEnvironmentWire,
        authorizationFor, principalId, effectResources, observeWrite, installationServices,
        runtimeBundleCid: await installedRuntimeBundleCid(runtimeUrl),
        bindingFor(source) {
          const index = bundle.sources.indexOf(source);
          if (index < 0 || sourceProfile !== record.mockSourceProfile) {
            throw clientOperationError('ForeignInstalledMockSourceBinding');
          }
          const bindings = sourceProfile.sources[index].connectorBindings as readonly Readonly<{
            connectorId: string; bindingCid?: unknown;
          }>[];
          let binding;
          for (const candidate of bindings) {
            if (candidate.connectorId !== source.catalogue.connectorId) continue;
            if (binding !== undefined) throw clientOperationError('ForeignInstalledMockSourceBinding');
            binding = candidate;
          }
          if (binding === undefined ||
              typeof binding.bindingCid !== 'string' || !/^sha256:[0-9a-f]{64}$/u.test(binding.bindingCid)) {
            throw clientOperationError('ForeignInstalledMockSourceBinding');
          }
          return binding.bindingCid;
        },
        ledgerRoot: join(originalInstallation!.root!, 'state', 'effects', 'ledger'),
        assertCurrent: () => assertSourceManagedInstallationCurrent(sourceManaged, originals)});
    },
    async initializeMockAccount(runtime: PreparationRuntime, principal: string,
        operatorAuthorization: MockAccountOptions['operatorAuthorization'], models: InstalledMockModels,
        storeDirectory: NonNullable<MockAccountOptions['storeDirectory']>) {
      if (runtime !== moon || mockPreparation === undefined || project === undefined) {
        throw clientOperationError('ForeignInstalledMockPreparation');
      }
      assertInitialControlHostPreparation(originals);
      const journal = ordinaryHostJournalInstallation(originals);
      const bundle = mockPreparation!.originalsForRuntime(moon);
      const accountConstruction = installedAccountConstruction(
        preparation.sourceInitializationServices(moon!, originalInstallation!.root!, principal));
      const binding = await initializeOrdinaryMockAccount({moon, root: originalInstallation!.root!, principal,
        accountConstruction: accountConstruction!,
        prepareSubjects(frame) {
          if (mockPreparation!.originalsForRuntime(moon) !== bundle) {
            throw clientOperationError('ForeignInstalledMockPreparation');
          }
          const originalTasks = models.originalsForRuntime(moon);
          const configurationWire = installedProjectOriginalsForRuntime(project, moon).configurationWire;
          const requestRealization = installedMockRequestRealization(mockPreparation!, moon);
          return prepareOrdinaryMockAccountSubjects(frame, bundle as Parameters<typeof prepareOrdinaryMockAccountSubjects>[1], originalTasks,
            project!.directory, configurationWire, requestRealization);
        },
        explicitSelection: record.explicitMockSelection!,
        assertExclusiveCurrent: () => {assertInitialControlHostPreparation(originals); journal.assertInitializationCurrent();},
        operatorAuthorization, storeDirectory});
      // Retain the actual initialized keys/configuration before the following
      // current fence. A failed caller still owns this same preparation.
      record.mockAccount = originalInstallation!.mockAccount = binding;
      assertInitialControlHostPreparation(originals);
      return binding;
    },
    installMockModels(runtime: PreparationRuntime) {
      if (runtime !== moon || mockPreparation === undefined) {
        throw clientOperationError('ForeignInstalledMockPreparation');
      }
      assertInitialControlInstallationCurrent(control, originals);
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
      if (mockModelFlight !== undefined) return mockModelFlight;
      mockModelFlight = Promise.resolve().then(async () => {
        const install = moon!.clientProgramInstallMockProfile;
        mockModelProfileRetire = moon!.clientProgramRetireMockProfile;
        if (typeof install !== 'function' || typeof mockModelProfileRetire !== 'function') {
          throw clientOperationError('InstalledMockModelRuntimeUnavailable');
        }
        const limits = Object.freeze({maxTasks:128,maxBytes:65536,maxNodes:4096,
          maxDepth:64,maxMembers:256,contractNodes:4096,contractDepth:64,
          contractTextBytes:65536,maxWork:2097152,valueNodes:4096,valueDepth:64,
          valueTextBytes:65536,maxEntries:128});
        const assertCurrent = () => {
          assertInitialControlInstallationCurrent(control, originals);
          assertSourceManagedInstallationCurrent(sourceManaged, originals);
          mockPreparation!.originalsForRuntime(moon);
        };
        assertCurrent();
        mockModelProfile = checked(Reflect.apply(install, moon, [limits.maxBytes,
          limits.maxNodes,limits.maxDepth,limits.maxMembers,limits.contractNodes,
          limits.contractDepth,limits.contractTextBytes,limits.maxWork]));
        record.mockModelProfile = mockModelProfile;
        assertCurrent();
        mockAnswers = await loadInstalledProjectMockAnswers(moon!, project, projectProfile,
          {limits,assertCurrent,deferAnswers:true,
            installationInventory:originalInstallation!.declaredFileInstallationInventory});
        record.mockAnswers = mockAnswers;
        const models = mockAnswers.bindModelsForRuntime(moon, mockModelProfile, now);
        record.mockModels = models;
        assertCurrent();
        return models;
      });
      return mockModelFlight;
    },
    readEnvironmentSource() {
      return readInitialControlInstallationAsset(control, originals,
        'spec/local-check-environment.json');
    },
    // Fixed checking artifacts borrow their original captured image through
    // this SAME preparation. Missing/current-refused images never fall back
    // to a pathname or acquire another installation's source bytes.
    readSequenceContracts() {
      return prepareInstalledSequenceContractOriginal(originals);
    },
    readAsset(path: string) {
      return readInitialControlInstallationAsset(control, originals, path);
    },
    retainUndispatchedRetirement(
        original: ReturnType<typeof installLocalPreparationRegistry>['retireQuiescentUndispatched'],
        initial: ReturnType<typeof installLocalPreparationRegistry>['retireRetiringOriginal'],
        releaseModelSelection: NonNullable<EmbeddedInstallation['releaseRequestDomainAliases']>) {
      if (record.retireUndispatched !== undefined || typeof original !== 'function' ||
          typeof initial !== 'function' || typeof releaseModelSelection !== 'function') {
        throw clientOperationError('InstalledHostPreparationChanged');
      }
      record.retireUndispatched = original;
      originalInstallation!.retireInitialPreparation = initial;
      originalInstallation!.releaseRequestDomainAliases = releaseModelSelection;
    },
    retainReferenceRetirement(original: () => void) {
      if (referenceRetirement !== undefined || typeof original !== 'function') {
        throw clientOperationError('InstalledHostPreparationChanged');
      }
      referenceRetirement = original;
    }});
  // Fixed private callback supply for the same Source producer owner. Capture
  // the existing method/receiver; no later caller envelope selects a parent.
  const sourceInitializationBorrow = preparation.borrowSourceInitializationMaterial;
  originalInstallation.borrowSourceInitializationMaterial = () =>
    Reflect.apply(sourceInitializationBorrow,preparation,[]);
  async function releaseUnadopted() {
    const failure = await retainInstalledHostInitializationFailure(
      new Error('InstalledHostPreparationCleanupPending'), {initialControl});
    if (failure.cleanupHandle.status().pending) throw failure;
  }
  try {
  // Before options snapshot, Common import, Project read, normalization or
  // Provider installation. Missing actual startup coverage remains unavailable.
  const omittedOpenInput = initialEntry === 'open' && options === undefined;
  const begun = beginInitialControlInstallation(originals, options);
  // Begin synchronously captures the admitted original packet. Keep only
  // that supplier-owned snapshot across its initialization await, not a raw
  // caller object whose backing can grow while the call is pending.
  options = undefined;
  // The actual prior startup envelope must already cover this same candidate
  // and primitive path observation. Preserve open's call-time directory before
  // initialization awaits; do not resolve it again from a later process cwd.
  // A path failure still awaits and retains the original scope for cleanup.
  if (initialEntry === 'open') {
    try { record.openWorkingDirectory = resolve('.'); }
    catch (cause) { record.openPathFailure = {cause}; }
  }
  control = await begun;
  controlClose = control.close;
  assertInitialControlInstallationCurrent(control, originals);
  duty = control.retainPreparation(record);
  // Only the actual startup may snapshot raw options, synchronously before
  // begin's first await and after covering their original acquisition. Read
  // that SAME nominal snapshot, never the caller again after initialization.
  // Its supplier retains opaque/callback backing and partial-failure custody;
  // this record owns only the Host's additional managed packet reference.
  options = readInitialControlInstallationInput(control, originals);
  record.input = options;
  if (record.openPathFailure !== undefined) throw record.openPathFailure.cause;
  if (initialEntry === 'remote') {
    let {directory, authenticate, beforeDispatch, authorization, workspaceId, connectorTable,
      sourceProfilePath, sourceProfilePaths, sourceNamespace, sourceSelectorNamespace,
      loopbackHttp = false, maxRequestBytes = 65536, resolveSourceSecret, effectProfilePath, effectProfilePaths,
      resolveEffectSecret, effectInstallation, modelInstallation, llm,
      calendarArtifact, resultDataPolicy, inferEvidence, retainedRelationOutput,
      hostCapacityPolicy, hostLookupExecutionPolicy, verifyRequestValuePolicy,
      valuesMaxRows, sourceFreeMaxWork, requestMemory, observation} = options as RemoteHostInput;
    calendarArtifact = snapshotInstalledCalendar(calendarArtifact);
    hostCapacityPolicy = snapshotHostCapacityPolicy(hostCapacityPolicy);
    hostLookupExecutionPolicy = snapshotHostLookupExecutionPolicy(hostLookupExecutionPolicy);
    if (typeof directory !== 'string' || !directory ||
        typeof authenticate !== 'function' || typeof loopbackHttp !== 'boolean' ||
        !Number.isSafeInteger(maxRequestBytes) || maxRequestBytes <= 0 || maxRequestBytes >= 2147483519 ||
        beforeDispatch !== undefined && typeof beforeDispatch !== 'function') {
      throw new TypeError('InvalidInstalledRemoteHost');
    }
    if (authorization !== undefined &&
        (authorization === null || typeof authorization !== 'object' || Array.isArray(authorization))) {
      throw await retainInstalledHostInitializationFailure(clientOperationError('InvalidRemoteHostAuthorization'), {});
    }
    Object.assign(originalInstallation, {root: resolve(directory), mode: 'remote',
      initialControl: control, workspaceId, beforeDispatch, authorization, connectorTable,
      sourceProfilePath, sourceProfilePaths, sourceNamespace, sourceSelectorNamespace,
      resolveSourceSecret, effectProfilePath, effectProfilePaths, resolveEffectSecret,
      effectInstallation, modelInstallation, llm: snapshotLlmInstallation(llm), calendarArtifact,
      resultDataPolicy, inferEvidence,
      retainedRelationOutput: retainedRelationOutput === undefined ? false : retainedRelationOutput,
      hostCapacityPolicy, hostLookupExecutionPolicy, verifyRequestValuePolicy, valuesMaxRows, sourceFreeMaxWork,
      requestMemory: snapshotRequestMemory(requestMemory), observation});
    record.installation = originalInstallation;
    moon = await import(runtimeUrl.href);
    record.runtime = moon;
    originalInstallation.projectRuntime = moon;
    assertInitialControlInstallationCurrent(control, originals);
    // No cwd, Project read, Local profile selection or in-process SDK Client.
    const opened = await openInstalledHost(originalInstallation as ReadyEmbeddedInstallation & {mode: 'remote'}, preparation);
    const shutdown = installedHostShutdown(opened);
    try {
      return installedRemoteHttpTransport(opened, {authenticate, loopbackHttp, maxRequestBytes}, shutdown,
        // Raw HTTP checks every required body method on this same manager.
        installHttpRequestPreparation(preparation as Parameters<typeof installHttpRequestPreparation>[0],
          profiles, originals, {rawInput: true, assertRequestCurrent: opened.assertRequestCurrent}));
    } catch (cause) {
      // No transport was returned. The SAME Host shutdown owns all acquired
      // children, including a failed close; initial control is its last duty.
      throw await retainInstalledHostInitializationFailure(cause, {initialControl: shutdown});
    }
  }

  if (initialEntry === 'open') {
    // Omission still corresponds to the same original empty packet. An
    // explicit open packet uses that supplier's immutable snapshot, never a
    // later caller read or another installation's admitted connect options.
    if (omittedOpenInput && Reflect.ownKeys(options as object).length !== 0) {
      throw clientOperationError('NodeInitialControlOriginalChanged');
    }
    if (options === null || typeof options !== 'object' || Array.isArray(options)) {
      throw clientOperationError('InvalidOpenOptions');
    }
    for (const key of Object.keys(options)) {
      if (!['stateDir', 'installation', 'durability', 'consentRefs', 'profile'].includes(key)) {
        throw clientOperationError('InvalidOpenOptions');
      }
    }
    // Freeze preserves the captured object's prototype, not its later state.
    // Read only original own DATA after the await; an inherited option added
    // meanwhile is unsupported backing, never a getter this Host may invoke.
    const openFields = Object.create(null);
    for (const name of ['stateDir', 'installation', 'durability', 'consentRefs', 'profile']) {
      const field = Object.getOwnPropertyDescriptor(options, name);
      if (field === undefined) {
        if (name in options) throw clientOperationError('NodeInitialControlInputUnavailable');
      } else {
        if (!Object.hasOwn(field, 'value')) throw clientOperationError('NodeInitialControlOriginalChanged');
        openFields[name] = field.value;
      }
    }
    if (openFields.stateDir !== undefined &&
          (typeof openFields.stateDir !== 'string' || !openFields.stateDir) ||
        openFields.installation !== undefined &&
          (openFields.installation === null || typeof openFields.installation !== 'object' ||
          Array.isArray(openFields.installation) || Object.hasOwn(openFields.installation, 'directory'))) {
      throw clientOperationError('InvalidOpenOptions');
    }
    // Resolve against the original call-time working directory after reading
    // the captured stateDir. Initialization awaits cannot redirect this Host.
    record.openStateDirectory = resolve(record.openWorkingDirectory!, openFields.stateDir ?? '.actql');
    options = Object.assign(Object.create(null), {mode: 'local', owner: 'local',
      ...(openFields.durability === undefined ? {} : {durability: openFields.durability}),
      ...(openFields.consentRefs === undefined ? {} : {consentRefs: openFields.consentRefs}),
      ...(openFields.profile === undefined ? {} : {profile: openFields.profile}),
      installation: Object.assign(Object.create(null), openFields.installation,
        openFields.stateDir === undefined ? {} : {directory: record.openStateDirectory})});
    record.openOptions = options;
  }
  if (initialEntry === 'connect' && (options as LocalConnectInput).mode === 'local' &&
      (options as LocalConnectInput).owner === undefined) {
    // The same original supplier has already captured every descriptor. Match
    // the Local provider's explicit default without dropping hidden/unknown
    // fields or observing caller-owned options after the initialization await.
    options = Object.create(Object.getPrototypeOf(options), {
      ...Object.getOwnPropertyDescriptors(options as LocalConnectInput),
      owner: {value: 'local', enumerable: true},
    });
    record.connectOptions = options;
  }
  // Host-owned values never enter the SDK's transport-options packet. Snapshot
  // both once before awaits; selecting a profile is not silently ignoring it.
  const {installation: suppliedInstallation, profile: requestedProfile,
    ...clientOptions} = options as LocalConnectInput;
  // Only an explicit trusted caller selection consents to initial limited
  // Mock setup. A profile discovered later in Project data is not consent.
  record.explicitMockSelection = Object.hasOwn(options as object, 'profile') && requestedProfile === 'mock';
  let installation: LocalInstallationSnapshot | undefined = suppliedInstallation;
  if (requestedProfile !== undefined && (typeof requestedProfile !== 'string' ||
      !requestedProfile || !requestedProfile.isWellFormed() ||
      requestedProfile.length > 65536)) {
    throw new TypeError('InvalidInstalledProjectProfile');
  }
  if (installation !== undefined && (installation === null ||
      typeof installation !== 'object' || Array.isArray(installation))) {
    throw new TypeError('InvalidInstalledHostOptions');
  }
  if (installation?.retainedRelationOutput !== undefined &&
      typeof installation.retainedRelationOutput !== 'boolean') {
    throw new TypeError('InvalidLocalRetainedOutputConfiguration');
  }
  if (installation !== undefined) {
    const {hostCapacityPolicy: selected, hostLookupExecutionPolicy: lookupSelected,
      calendarArtifact: suppliedCalendar, valuesMaxRows, sourceFreeMaxWork, llm, requestMemory: suppliedMemory, ...rest} = installation;
    validateValuesMaxRows(valuesMaxRows);
    validateSourceFreeMaxWork(sourceFreeMaxWork);
    const hostCapacityPolicy = snapshotHostCapacityPolicy(selected);
    const hostLookupExecutionPolicy = snapshotHostLookupExecutionPolicy(lookupSelected);
    const calendarArtifact = snapshotInstalledCalendar(suppliedCalendar);
    installation = {...rest, hostCapacityPolicy, hostLookupExecutionPolicy, calendarArtifact, valuesMaxRows, sourceFreeMaxWork,
      llm: snapshotLlmInstallation(llm),
      requestMemory: snapshotRequestMemory(suppliedMemory)};
    if (installation.effectProfilePaths !== undefined) {
      installation.effectProfilePaths = installedEffectPaths(installation) as
        NonNullable<LocalInstallationSnapshot['effectProfilePaths']>;
    }
  }
  // Discover only on the Local installation side. The same module instance
  // admits and later consumes these originals; Remote clients do no such I/O.
  const projectDirectory = record.openWorkingDirectory ?? process.cwd();
  enableNodeCompileCache();
  moon = await import(runtimeUrl.href);
  assertInitialControlInstallationCurrent(control, originals);
  record.runtime = moon;
  project = await loadInstalledProjectConfiguration(moon, {directory: projectDirectory,
    initialControl: control, initialControlOriginals: originals});
  assertInitialControlInstallationCurrent(control, originals);
  record.project = project;
  projectProfile = selectInstalledProjectProfile(moon!, project, requestedProfile, 65536);
  record.projectProfile = projectProfile;
  const selectedProfile = projectProfile.originalsForRuntime(moon);
  originalInstallation.initialControl = control;
  const root = installation?.directory === undefined
    ? project?.stateDirectory ?? record.openStateDirectory ?? localStateRoot()
    : resolve(installation.directory);
  Object.assign(originalInstallation, {root, project, projectProfile, projectRuntime: moon,
    authorization: installation?.authorization,
    connectorTable: installation?.connectorTable,
    sourceProfilePath: installation?.sourceProfilePath,
    sourceProfilePaths: installation?.sourceProfilePaths,
    sourceSelectorNamespace: installation?.sourceSelectorNamespace,
    sourceNamespace: installation?.sourceNamespace,
    resolveSourceSecret: installation?.resolveSourceSecret,
    effectProfilePath: installation?.effectProfilePath,
    effectProfilePaths: installation?.effectProfilePaths,
    resolveEffectSecret: installation?.resolveEffectSecret,
    modelInstallation: installation?.modelInstallation,
    calendarArtifact: installation?.calendarArtifact,
    llm: installation?.llm,
    verifyRequestValuePolicy: installation?.verifyRequestValuePolicy,
    resultDataPolicy: installation?.resultDataPolicy,
    inferEvidence: installation?.inferEvidence,
    hostCapacityPolicy: installation?.hostCapacityPolicy,
    hostLookupExecutionPolicy: installation?.hostLookupExecutionPolicy,
    retainedRelationOutput: installation?.retainedRelationOutput === undefined
      ? false : installation.retainedRelationOutput,
    observation: installation?.observation,
    valuesMaxRows: installation?.valuesMaxRows,
    sourceFreeMaxWork: installation?.sourceFreeMaxWork, requestMemory: installation?.requestMemory});
  record.installation = originalInstallation;
  if (selectedProfile.selected === 'mock') {
    const services = preparation.sourceInitializationServices(moon!, root, userInfo().username);
    const baseEnvironmentWire = selectInstalledLocalMaterializationEnvironment(moon!,
      preparation.readEnvironmentSource().trimEnd(), originalInstallation.hostCapacityPolicy,
      originalInstallation.hostLookupExecutionPolicy ?? localResourceLookupExecutionPolicy(moon!,
        moon!.clientLocalResourcePolicyOriginal() as Parameters<typeof localResourceLookupExecutionPolicy>[1], localFilesLookupExecutionPolicy([LOCAL_FILES_DEFAULT_LIMITS])),
      originalInstallation.requestMemory);
    originalInstallation.declaredFileBaseEnvironmentWire = baseEnvironmentWire;
    // Retain before module/runtime selection and before the first dynamic
    // declaration. Later Host installation borrows this same service/parent.
    record.declaredFileInstallationInventory = originalInstallation.declaredFileInstallationInventory =
      createDeclaredFileInstallationInventory({moon: moon!, project, services, baseEnvironmentWire, runtimeUrl,
        assertCurrent: () => assertInitialControlInstallationCurrent(control, originals)});
    // The actual Source admission precedes its connection/catalogue/control
    // preparation. Initial control cannot fund those allocations or file I/O.
    // A missing original refuses here, with no legacy snapshot/read fallback.
    sourceManaged = await prepareSourceManagedInstallation(originals);
    sourceManagedClose = sourceManaged.close;
    record.sourceManaged = sourceManaged;
    // The same actual Root called the fixed operation above under its own
    // prior managed holding, then acquired the original file/child backing.
    // Do not reconstruct missing metadata after its returned admission.
    const retained = profiles.mockPreparation(host, originalInstallation, host) as
      Readonly<{view: ProjectMockOriginal; runtime: unknown}>;
    mockPreparation = retained.view;
    if (mockPreparation === undefined || retained.runtime !== moon) {
      throw clientOperationError('InstalledMockPreparationUnavailable');
    }
    record.mockPreparation = mockPreparation;
    mockPreparation.originalsForRuntime(moon);
    sourceManaged.assertCurrent();
  } else if (selectedProfile.selected === undefined && project !== undefined) {
    // This existing Connector prepares declaration DATA without business
    // discovery. Retain its actual factory result before post-await current;
    // the later Host installs real Root/readers on the same joint service.
    projectSourcePreparation = await prepareInstalledProjectLocalFiles(moon!, project, {
      limits: LOCAL_FILES_DEFAULT_LIMITS,
      assertCurrent: () => assertInitialControlInstallationCurrent(control, originals),
    });
    record.projectSourcePreparation = projectSourcePreparation;
    originalInstallation.projectSourcePreparation = projectSourcePreparation;
    assertInitialControlInstallationCurrent(control, originals);
    if (projectSourcePreparation !== undefined) {
      sourceManaged = await prepareProjectSourceManagedInstallation(originals);
      record.sourceManaged = sourceManaged;
      sourceManagedClose = sourceManaged.close;
      assertSourceManagedInstallationCurrent(sourceManaged, originals);
    }
  }
  if (selectedProfile.selected !== undefined && selectedProfile.selected !== 'mock') {
    // No other named physical-profile supplier exists here. Keep its original
    // admitted choice unavailable instead of falling back to live profiles.
    throw clientOperationError('InstalledProjectProfileUnavailable');
  }
  const configurationReader = originalInstallation.sourceProfilePath === undefined &&
    originalInstallation.sourceProfilePaths === undefined && process.env.ACTQL_LOCAL_SOURCE_PROFILE === undefined ? undefined :
    installedSourceConfigurationReader(preparation.sourceInitializationServices(moon!, root, userInfo().username));
  const accountConstruction = installedAccountConstruction(
    preparation.sourceInitializationServices(moon!, root, userInfo().username));
  const identity = await embeddedInstallationIdentity(root, installation as InstallationIdentityInput | undefined, project, moon,
    projectSourcePreparation, configurationReader, accountConstruction);
  assertInitialControlInstallationCurrent(control, originals);
  const client = await profiles.connect(root, identity,
    () => {
      // This same registry entry now owns even a refused opening/current gate.
      adopted = true;
      assertInitialControlInstallationCurrent(control, originals);
      return openInstalledHost(originalInstallation as ReadyEmbeddedInstallation & {mode?: 'local'}, preparation);
    }, clientOptions, host, releaseUnadopted, initialControl);
  return initialEntry === 'open'
    ? Object.freeze({...client, info: Object.freeze({stateDir: root})}) : client;
  } catch (cause) {
    // An unadopted preparation is released here. An opened or failed
    // Host, however, keeps this same view until its existing shutdown finishes.
    if (adopted) throw cause; // The original opened/failed Host owns cleanup.
    if (observedClose !== undefined) throw cause;
    if (control === undefined) {
      throw retainInstalledHostRuntimeFailure(cause,
        () => {
          retirePreparationReferences();
          profiles.retirePreparation(host, originalInstallation, host);
        });
    }
    const retained = await retainInstalledHostInitializationFailure(cause, {initialControl});
    if (retained.cleanupHandle.status().pending === false) throw cause;
    throw retained;
  }
}
