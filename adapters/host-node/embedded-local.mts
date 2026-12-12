import {composeInstalledSourceEnvironment, readInstalledSourceEnvironment,
  admitInstalledSourceFinalEnvironment, readInstalledHostEnvironment} from './installed-funded-environment.mjs';
import {bindNodeRequestRunStatus} from './client-run-state.mjs';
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
export {readSourceManagedOriginalInput} from './source-managed-original-input.mjs';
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
import type {HostJournalOriginals} from './ordinary-host-journal.mjs';
import type {createClientDispatchSourceAcquisition} from './client-dispatch-source-acquisition.mjs';
import type {CapturedTaskJournalVisit, prepareOrdinarySourceManagedInstallation} from './ordinary-source-managed.mjs';
import type {ClientHostOperation, WireClientBodyByOperation, WireConnection, WireResolveItem, WireResolveResult, WireRunRef, WireRunState} from '../../packages/client-wire/index.d.ts';
import {hostResultReadPolicy, hostResultStorePolicy, validOriginalResultPublicationExtent} from './host-result-service-recipe.cjs';
import {mkdir, readFile} from 'node:fs/promises';
import {homedir, userInfo} from 'node:os';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createRequire} from 'node:module';
import {existsSync} from 'node:fs';
import {isClientSubmitRejection, validClientConnection} from '../../packages/client-wire/index.mjs';
import {createEmbeddedHostRegistry, installedEffectSettlements, installedHostShutdown, managedPreparationRetirementContinuation,
  bindManagedComputeRunObservation, managedComputeUsageReader} from './embedded-local-lifecycle.mjs';
import {installHttpRequestPreparation} from './http-request-preparation.mjs';
import {openClientRequestJournal, observeOriginalClientRequestJournalCustody,
  assertOriginalClientRequestJournalFacilityCurrent}
  from './client-request-journal.mjs';
// The selected startup captures these exact existing Owner operations from
// this namespace. An export alone supplies neither admission nor authority.
export {openClientRequestJournal as openOriginalHostRequestJournal,
  observeOriginalClientRequestJournalCustody as observeOriginalHostRequestJournalCustody,
  assertOriginalClientRequestJournalFacilityCurrent as assertOriginalHostRequestJournalFacilityCurrent};
import {installNodeClientSubmission, issueNodeClientSubmissionEpoch, nodeSubmissionScopeCurrent} from './client-submission.mjs';
import type {NodeValuesSourceSubmissionOriginal, NodeValuesSubmissionOriginal} from './client-submission.mjs';
import {admitHostRootFormat, hasRetainedLegacyCheckpointJournal} from './host-root-format.mjs';
export {admitHostRootFormat as admitOriginalHostRootFormat};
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
import {physicalContentReadWindowBytes, observeOriginalLocalPublisherDatabase}
  from '../store-local/publication-store.mjs';
import {installNodeClientRunStart} from './client-run-start.mjs';
import {installNodeClientEffectRun, installNodeEffectCompiler} from './client-effect-run.mjs';
import {runCapturedEffectComputation} from './entry.mjs';
import {openAcquiredEffectComputation} from './acquired-effect-computation.mjs';
import {matchesAcquiredEffectRefusal, selectAcquiredEffectSources} from './acquired-effect-sources.mjs';
import {withLocalExecutionPauseHandler} from '../local-node/retained-store.mjs';
import {acquiredEffectContinuation} from './acquired-effect-continuation.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {sourcePreparationPort} from '../../packages/sdk/internal/private-source-preparation.mjs';
import {BOUND_SOURCE_INVENTORY, BOUND_SOURCE_SUBMISSION,
  ordinarySourceDescriptors} from './ordinary-source-binding.mjs';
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
type WholeSourcePlanArgs<Amount> = [prepared: object, request: unknown, capacities: unknown,
  transfer: Amount, execution: Amount, ...contracts: InstalledContractArgs, retainedOutput: boolean];
type OriginalQueryRuntime = Parameters<typeof import('./original-query-preparation.mjs').prepareOriginalSourceQuery>[0]['moon'];
type InstalledSequenceAdmission = Parameters<NonNullable<OriginalQueryRuntime['clientProgramPrepareLocalQueryRequirement']>>[3];
type ManagedRequirementsRuntime = PreparationRuntime & HostStartupRuntime & OriginalQueryRuntime & SourceEffectRuntime & Readonly<{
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
  clientProgramPrepareInstalledManagedWholeSourcePlan?(...args: WholeSourcePlanArgs<bigint>): unknown;
  clientProgramPrepareInstalledManagedWholeSourcesPlan?(...args: WholeSourcePlanArgs<readonly bigint[]>): unknown;
  clientProgramPrepareInstalledManagedWholeSourcePlanAtQueryTime?(...args: [...WholeSourcePlanArgs<bigint>, invocation: unknown]): unknown;
  clientProgramPrepareInstalledManagedWholeSourcesPlanAtQueryTime?(...args: [...WholeSourcePlanArgs<readonly bigint[]>, invocation: unknown]): unknown;
  clientProgramInstalledManagedCapturePlanPrepare?(prepared: object, request: unknown, capacities: readonly unknown[],
    transfers: readonly bigint[], executions: readonly bigint[],
    ...args: [...InstalledContractArgs, retainedOutput: boolean, queryTime: unknown]): unknown;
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
type ClientJournal = ReturnType<typeof openClientRequestJournal>;
type HostRequest<Operation extends keyof WireClientBodyByOperation> = WireClientBodyByOperation[Operation] &
  Readonly<{principalId: string; signal?: AbortSignal}>;
type RunObservationInput = Readonly<{ref: WireRunRef; principalId: string}>;
type JournalObservationFrame = Parameters<ClientJournal['lookupRunDefinition']>[3];
type CancellationDecision = ReturnType<ClientJournal['requestCancellation']>;
type AcceptedCancellationAttempt = Extract<ReturnType<ClientJournal['recordCancellationAttempt']>, {recorded: boolean}>;
type RunObservationProjection = Pick<WireRunState, 'status' | 'terminal_error'> & Readonly<{cleanupPending?: boolean}>;
type WaitWork = {pending: boolean; listeners: Set<() => void>};
type InstalledPublicationStore = Awaited<ReturnType<typeof openLocalPublicationStore>>;
type RunAcceptance = Awaited<ReturnType<typeof installHostRunAcceptance>>;
type CheckpointServices = NonNullable<RunAcceptance['checkpoints']>;
type CheckpointJournal = CheckpointServices['journal'];
type CheckpointHostPort = Parameters<CheckpointServices['start']>[0];
type CheckpointResumeResult = Awaited<ReturnType<CheckpointHostPort['resume']>>;
type SubmissionPort = Parameters<typeof installNodeClientSubmission>[0];
type EmbeddedSubmission = Parameters<SubmissionPort['submit']>[0] & Readonly<{
  preparedProgram: object; updateTargetPreparedOriginal?: Parameters<ReturnType<typeof installUpdateTargetOriginals>['restorePrepared']>[0]; executionProfile?: unknown;
}>;
type HeldCapturedRequest = Parameters<CheckpointHostPort['inspect']>[0] &
  Pick<EmbeddedSubmission, 'connection' | 'updateTargetPreparedOriginal'>;
type DispatchInstallation = Parameters<typeof installNodeClientDispatchOwner>[0];
type DispatchHeld = Parameters<ReturnType<typeof installNodeClientDispatchOwner>['start']>[3];
type AcquireSource = DispatchInstallation['prepareAcquisition'];
type AcquisitionOccurrence = NonNullable<Parameters<AcquireSource>[2]>;
type AcquisitionReceipt = Awaited<ReturnType<ReturnType<typeof createClientDispatchSourceAcquisition<WireRunRef>>>>;
type InferSource = Awaited<ReturnType<NonNullable<InferRunInstall['prepareAcquisition']>>>;
type PreparedAcquisition = Awaited<ReturnType<AcquireSource>> & InferSource & Readonly<{
  selection?: unknown;
  checkedSource: Readonly<{sourceRef: string}>;
}>;
type SourceAccess = Parameters<AcquireSource>[1];
type DispatchHeldSource = NonNullable<Parameters<ReturnType<typeof installNodeClientDispatchOwner>['start']>[3]>;
type DispatchSourceAdapter = NonNullable<DispatchHeldSource['preparedSources']>[number]['adapter'];
type BoundAcquisitionAdapter = Pick<DispatchSourceAdapter, 'admitsSource' | 'open'> & Readonly<{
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
type InferKeyedLedger = Parameters<ReturnType<typeof installNodeInferRun>['prepareKeyedLedger']>[0];
type PreparedKeyedSource = ContentKeyedSource & Readonly<{
  directOccurrence: AcquisitionOccurrence; occurrence: AcquisitionOccurrence;
  directAdapter: BoundAcquisitionAdapter & Readonly<{ledgerCapacity(prepared: PreparedAcquisition): InferKeyedLedger['direct']}>;
  adapter: BoundAcquisitionAdapter & ContentKeyedSource['adapter'];
  prepared: PreparedAcquisition; sourceAccess?: SourceAccess;
  requestIdentity: unknown; acquisition: unknown;
}>;
type SourceRefusal = Readonly<{code?: unknown; cause?: unknown; selection?: Readonly<{status?: string}>}>;
type EffectSelectionRefusal = Readonly<{
  error: unknown;
  selection: Parameters<NonNullable<Parameters<typeof selectAcquiredEffectSources>[0]['onUnsupportedSelection']>>[1];
}>;
type WholeSourceRefusal = Readonly<{cause: Error; sourceRef: string; adapter: unknown}>;
type HostConnectionInput = Readonly<{
  principalId: string; connection: unknown; ref?: Pick<WireRunRef, 'namespaceId' | 'authorityScopeCid'>;
}>;
type CheckpointClaim = Extract<ReturnType<CheckpointJournal['claimResume']>, {action: 'claimed'}>['claim'];
type ModelResumeCut = 'begin-model-journal-cut' | 'end-model-journal-cut';
type ModelResumeToken = Awaited<ReturnType<ConfiguredModelContinuation['prime']>>;
type ConfiguredModelContinuation = Awaited<ReturnType<typeof installNodeModelContinuation>>;
type RequestInputRetention = Readonly<{finish(terminal: 'failed' | 'returned'): void}>;
type SourceReadResume = {
  claim: CheckpointClaim;
  view: ReturnType<CheckpointJournal['listRunCheckpoints']>[number];
  continuation: Awaited<ReturnType<CheckpointServices['runUnitReadContinuation']>>;
  active: boolean;
  assertCurrent(): ReturnType<CheckpointJournal['admitResume']>;
  observedTerminalOutcome?: Parameters<typeof recordNodeRunPhysicalStop>[1];
};
type ContinuationFailure = Readonly<{
  code?: string; message?: string; url?: unknown;
  authorization?: Readonly<{detail?: string; error?: Readonly<{code?: string}>}>;
}> | null | undefined;
type DiagnosticDelivery = ReturnType<typeof createDiagnosticObserver>;
type DiagnosticCheckOutcome = Readonly<{report?: Readonly<{verdict?: string}>}>;
type HostInitialControl = Awaited<ReturnType<typeof beginInitialControlInstallation>>;
type SelectedHostJournal = Awaited<ReturnType<typeof prepareHostJournalInstallation>>;
type OpenCanonicalValuesInstallation = ReturnType<typeof ordinaryHostJournalInstallation>['openCanonicalValuesInstallation'];
type SelectedHostResult = Awaited<ReturnType<typeof prepareHostResultPublicationInstallation>> &
  Partial<Pick<ReturnType<typeof prepareOrdinaryHostResult>,
    'admitEffectRun' | 'assertContentCurrent' | 'modelPublicationCapacity'>>;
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
type OrdinaryEffectExplanationArgs = OrdinarySourceArgs<'captureEffectRunExplanation'>;
type OrdinaryEffectMaterialArgs = OrdinarySourceArgs<'admitEffectMaterials'>;
type OrdinaryModelMaterialArgs = OrdinarySourceArgs<'prepareModelMaterials'>;
type OrdinaryModelBindingArgs = OrdinarySourceArgs<'prepareModelBinding'>;
type EffectPlanOptions = Parameters<typeof prepareInstalledEffectManagedPlanRun<SourcePreparationInstallation, PreparationRuntime>>[0];
type UpdateOriginalInstallation = Parameters<typeof installUpdateTargetOriginals>[0];
type EffectRunInstallation = Parameters<typeof installNodeClientEffectRun>[0];
type EffectDefinitionPreparation = NonNullable<EffectRunInstallation['prepareDefinition']>;
type EffectDefinitionExplanation = NonNullable<EffectRunInstallation['captureDefinitionExplanation']>;
type FundedSubmitPreparation = NonNullable<Parameters<typeof installNodeClientProgramPreparation>[0]['getFundedPreparation']>;
type InstalledSubmitPreparation = ReturnType<typeof installNodeClientProgramPreparation<object, OrdinaryFundedArgs[2]>>;
type RestoreSubmitOriginals = Pick<Parameters<typeof installNodeClientProgramPreparation>[0],
  'restoreEffectOriginal' | 'restoreInferOriginal'>;
type EffectPlanRun = ReturnType<typeof readInstalledEffectManagedPlanRun<SourcePreparationInstallation, PreparationRuntime>>;
type EffectComputationInput = Parameters<typeof openAcquiredEffectComputation>[0];
type EffectRecoveryOptions = Parameters<typeof recoverAdmittedEffectRun>[0];
type RecoveredEffect = Awaited<ReturnType<typeof recoverAdmittedEffectRun>>;
type LocalCheckpointAnswer = ReturnType<typeof createLocalCheckpointAnswer>;
type EffectRunOwner = ReturnType<typeof installNodeClientEffectRun>;
type EffectExecute = EffectRunInstallation['execute'];
type EffectExecutionFacts = Parameters<EffectExecute>[0] &
  Readonly<{retained?: ReturnType<ClientJournal['lookupRunDefinition']>}>;
type TargetReadOptions = Parameters<typeof effectTargetReadContinuation>[0];
type TargetReadFacts = Pick<EffectExecutionFacts,
  'prepared' | 'compilation' | 'ref' | 'runDefinition' | 'updateTargetSelections' | 'assertUpdateSelectionCurrent'>;
type InstalledEffectSite = ReturnType<typeof createInstalledEffectSite>;
type ResumeEffectSite = Parameters<InstalledEffectSite['resume']>[0];
type EffectAuthorization = NonNullable<Parameters<InstalledEffectSite['execute']>[0]['effectAuthorization']>;
type CheckpointEffectAuthorization = Parameters<CheckpointServices['effectAuthorization']>[0];
type SavedReadContinuation = Readonly<{version: string; submission: Omit<EmbeddedSubmission, 'preparedProgram'>}>;
type SavedEffectContinuation = NonNullable<ResumeEffectSite['continuation']> & Readonly<{
  target_read_binding?: Readonly<{submission: Omit<EmbeddedSubmission, 'preparedProgram'>}>;
}>;
type DispatchResultStatus = Readonly<{status?: string}> | null | undefined;
type SourceContinuationOptions = Parameters<typeof acquiredEffectContinuation>[0];
type SourceContinuationResume = NonNullable<SourceContinuationOptions['resume']>;
type CheckpointPersist = Parameters<CheckpointJournal['persistCheckpoint']>[0];
type ModelEffectRestoration = Readonly<{
  record: ReturnType<ConfiguredModelContinuation['discover']>[number]; token: ModelResumeToken;
  view: SourceReadResume['view'] | NonNullable<SourceContinuationOptions['restore']>['view'] | undefined;
}>;
type ModelEffectResume = ModelEffectRestoration & {
  claim?: CheckpointClaim; active: boolean; parentResume?: Readonly<{claim?: CheckpointClaim; checkpointCid: string}>;
  assertCurrent(): void; observeStopped?(): void;
  observedTerminalOutcome?: SourceReadResume['observedTerminalOutcome'];
};
type EffectTargetReadOriginals = Pick<TargetReadOptions, 'signal' | 'allowDefer' | 'journalPort'> & Readonly<{
  resume?: SourceReadResume; activeResume?: Pick<SourceReadResume, 'assertCurrent'> | Pick<ModelEffectResume, 'assertCurrent'>;
  observeCancellation?: ReturnType<ClientJournal['observeRunCancellation']>;
}>;
type RestoredEffectOriginal = Awaited<ReturnType<EffectRunOwner['restoreRetainedPreparation']>>;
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
  kind: 'query' | 'whole-input'; selection: unknown; adapter: unknown; requirement: unknown;
  capacity: unknown; transferBytes: bigint; executionBytes: bigint;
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
  sourceCapacities?: readonly CaptureCapacity[];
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
type InitialClose = ReturnType<typeof originalInitialControlClose>;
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
type EmbeddedHostFault = NonNullable<Parameters<typeof installHostRunAcceptance>[0]['authorization']>['faultInjection'] &
  Readonly<{
    localSnapshotStoreFactory?(input: Readonly<{
      key: string; bytes: number; frame: number; parentDirectory: string; signal?: AbortSignal;
    }>): ReturnType<SnapshotLeaseFactory>;
    submissionEpochTtlMs?: NonNullable<Parameters<typeof openClientRequestJournal>[1]>['submissionEpochTtlMs'];
    submissionEpochNow?: NonNullable<Parameters<typeof openClientRequestJournal>[1]>['submissionEpochNow'];
  }>;
type EmbeddedHostAuthorization = Omit<NonNullable<Parameters<typeof installHostRunAcceptance>[0]['authorization']>, 'faultInjection'> &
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
  admitRootFormat: SelectedHostJournal['admitRootFormat'];
  openRequestJournal: SelectedHostJournal['openRequestJournal'];
  openCanonicalValuesInstallation: OpenCanonicalValuesInstallation;
  prepareResultPublication: () => Promise<SelectedHostResult>;
  resultReadWorkspace: (runtime: BootstrapRuntime) => ReturnType<typeof createLocalResultReadWorkspace>;
  assertResultPublicationCurrent: () => undefined;
  beforeResultPublicationOperation: (operation: string) => void;
  openResultPublicationStore: (root: string, authority: string,
    control: Parameters<SelectedHostResult['openStore']>[1]) => ReturnType<SelectedHostResult['openStore']>;
  admitResultPublicationRun: (prepared: object) => void;
  admitEffectResultPublicationRun: (prepared: object) => Readonly<{retainedBytes: bigint; workspaceBytes: bigint}> | void;
  assertContentRunCurrent: () => undefined;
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
  prepareManagedModelRecoveryPlan: (runtime: PreparationRuntime,
    prepared: object,
    request: object, plan: InstalledModelRecoveryArgs[2], selected: InstalledModelRecoveryArgs[3], model: InstalledModelRecoveryArgs[4]) => InstalledModelRecoveryView;
  retainEffectRequestInput: (runtime: PreparationRuntime,
    request: object,
    intent: RetainEffectInputArgs[1], captured: RetainEffectInputArgs[2], materialWire?: RetainEffectInputArgs[3]) => RequestInputRetention & Readonly<{body: unknown}>;
  retainedEffectManagedPlan: (runtime: PreparationRuntime, request: unknown, definition: EffectDefinition) => EffectPlanRun | undefined;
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
  captureEffectRunExplanation: (runtime: PreparationRuntime,
    facts: OrdinaryEffectExplanationArgs[2],
    readEvidence: Parameters<EffectDefinitionExplanation>[1], journal: OrdinaryEffectExplanationArgs[4], hasIntent: OrdinaryEffectExplanationArgs[5]) => ReturnType<EffectDefinitionExplanation>;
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
  prepareStandardAccount: (principal: string, operatorAuthorization: StandardAccountOptions['operatorAuthorization'],
    rootCreation: StandardAccountOptions['rootCreation']) => ReturnType<typeof prepareOrdinaryLocalAccount>;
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
type StandardAccountOptions = Parameters<typeof prepareOrdinaryLocalAccount>[0];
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
type RunDefinitionProjection = NonNullable<ReturnType<ClientJournal['lookupRunDefinition']>>['runDefinition'];
type RunAdmissionReference = Readonly<{ref: WireRunRef; runDefinition?: RunDefinitionProjection}>;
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
  hostJournal?: SelectedHostJournal; resultPublication?: SelectedHostResult;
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
  prepareEffectCaptureRecordHolding, releasePreparedResults, storeCompletedRunResultSet, suspendCompletedEffectfulComputation,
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
import {ordinaryHostJournalInstallation} from './ordinary-host-journal.mjs';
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
import {inspectNodeSourcePhysicalStart, installNodeValuesPublicationBinding} from './client-values-first-write.mjs';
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
import {createInstalledEffectSite, installedEffectRecovery, isEffectPreSendRefusal, runRecoveredJournalEffect,
  type JournalRecoveredStage} from './installed-effect-site.mjs';
import {bindDirectJournalEffectRowDispatch, bindRunJournalCatalogEffect, bindRunJournalEffectRecovery,
  type RunJournalRowDispatch} from './installed-row-effect-physical-route.mjs';
import {installedTableCatalogObservation} from './installed-table-effect.mjs';
import {checkpointView} from './checkpoint-runtime.mjs';
import {installedSourceIdentity, installedSourcePaths, loadInstalledSources,
  installedSourceFor, installedSourceReadAccesses, installedSourceReadBindings,
  prepareInstalledSourceCheckpointInventory, publishInstalledSourceProfile} from
  './installed-source.mjs';
import {installedEffectCapturePorts, type SourceEffectInstallation, type SourceEffectRuntime} from './installed-source-inventory.mjs';
import {createDiagnosticObserver} from
  '../host-common/diagnostic-observer.mjs';
import {createClientHttpHandler} from './client-http.mjs';
import {createNodeInProcessClientHost} from './in-process-client.mjs';
import {installHostObservation, observationTraceParent,
  captureManagedRunObservation, projectEffectPreflightFailure} from '../host-common/observation.mjs';
import {effectApplyPreflightFailureObservation, prepareAuthorizedDirectEffectSet} from './effect-run-apply.mjs';
import {installLocalHostStore, installNodeClientDispatchOwner, installNodeValuesClientDispatchOwner, installNodeRelationSampleStart, installNodeRelationSampleDebugEntry,
  observeNodeRunCancellation, cancelNodeRunContinuation,
  observeNodeRestoredModelStop, observeNodeRestoredLocalStop, recordNodeRunPhysicalStop} from './client-dispatch-owner.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {hasCanonicalHostDatabase, rejectCanonicalHostState} from './canonical-host-root.mjs';
import {prepareOrdinaryHostResult} from './ordinary-host-result.mjs';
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
import {openLocalPublicationStore} from '../store-local/publication-store.mjs';
export {
  openLocalPublicationStore as openOriginalHostPublicationStore,
  assertOriginalLocalPublicationStoreFacilityCurrent as assertOriginalHostPublicationStoreFacilityCurrent,
  prepareLocalPublicationStoreOwnership as prepareOriginalHostPublicationOwnership,
  assertOriginalPreparedLocalPublicationStoreOwnership as assertOriginalHostPublicationOwnershipCurrent,
  closePreparedLocalPublicationStoreOwnership as closeOriginalHostPublicationOwnership,
} from '../store-local/publication-store.mjs';
import {prepareHostJournalInstallation} from './node-host-journal-installation.mjs';
import {prepareHostResultPublicationInstallation} from './node-host-result-installation.mjs';
import {enableNodeCompileCache} from './compile-cache.mjs';
import * as publicationStoreModule from '../store-local/publication-store.mjs';
import type {installLocalSnapshotStore} from
  '../local-node/retained-store.mjs';
import {installCombinedCheckpointReads} from './client-checkpoint-review.mjs';
import {createAuthorizationDecisionBudget} from '../host-common/authorization-gate.mjs';
import {admitInstalledCheckpointSettings, checkpointSigner, hasInstalledCheckpointOptions, installedCheckpointServices,
  installHostRunAcceptance, openInstalledEffectCheckpointAuthorization,
  selectInstalledCheckpointRoute, installedCheckpointLimits, signedCheckpointProofs, withCombinedCheckpointDecision, withCombinedEffectDecision,
  hasInstalledHostDecider, installedHostDeciderOptions} from './client-checkpoints.mjs';
import type {EffectAuthorizationJournal} from './client-checkpoints.mjs';
import {ExecutionAuthorizationError, requireAuthorizedDispatch} from '../host-common/authorization-gate.mjs';
import {checkpointRoles, installedEffectApprovalClaims, trustedReviewers} from './client-checkpoint-admission-inputs.mjs';
import {createLocalCheckpointAnswer, createLocalSigningOriginalReader} from './local-checkpoint-answer.mjs';
import {installClientOwnerObservations} from './client-owner-observations.mjs';
import {installClientStaticEffectExplanation, installClientStaticPlan} from './client-interactive-plan.mjs';
import {installClientRunInspect} from './client-run-inspect.mjs';
import {createClientOwnerCursorCodec} from './client-owner-cursor.mjs';
import {bindSavedEffectObservations, installClientEffectObservations} from './client-effect-observations.mjs';
import {assertEffectTargetReadBinding, effectTargetReadContinuation} from
  './effect-target-read-continuation.mjs';
import {EFFECT_TARGET_CONTINUATION} from './effect-target-read-inventory.mjs';
import {canonicalJson, contentCid, createLocalAuthorizationGate,
  observeInstalledAccount} from './local-account-config.mjs';
import {createLocalReadAuthorizations, createLocalReadConnectionAuthorization} from './local-result-authorization.mjs';
import {prepareOrdinaryLocalAccount} from './ordinary-local-account.mjs';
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
async function refuseSubmissionWithoutReference(): Promise<never> {
  throw clientOperationError('ClientSubmissionReferenceRequired');
}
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

// Original Common/control and authority correspondence, not a factory for a
// resource service. The actual Root must already hold its separate purpose.
export function readHostResultPublicationPreparation(originals: HostJournalOriginals) {
  const journal = readHostJournalPreparation(originals);
  const installation = originals.installation as HostStartupInstallation;
  const runtime = installation.projectRuntime;
  const control = runtimeCore(runtime).publicationControl;
  return Object.freeze({runtime, control, root: journal.root, principalId: journal.principalId,
    privateEvidenceKey: installedResultEvidenceKey(installation),
    storeAuthorityCid: localPublicationStoreAuthorityCid(journal.root, journal.principalId)});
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
function retainedManagedCaptureInventory(originals: HostStartupOriginals, run: EmbeddedComputeRun, contracts: ManagedRunContracts,
    serialization?: unknown) {
  const moon = (originals as RequirementsOriginals).installation.projectRuntime, checkedPrepared = run.prepared!;
  if (run.runtime !== moon || run.closed || Object.hasOwn(run, 'failure') ||
      (originals as RequirementsOriginals).installation.computeRuns?.get(checkedPrepared) !== run ||
      run.sourceProfile !== (originals as RequirementsOriginals).installation.managedSourceProfile) {
    throw clientOperationError('ForeignInstalledComputeRun');
  }
  if (run.sourceCapacities === undefined) {
    const count = moon.clientProgramAcquisitionCount(checkedPrepared);
    if (!Number.isSafeInteger(count) || count < 1) {
      throw clientOperationError('InstalledSourcePreparationMismatch');
    }
    const inventory: CaptureCapacity[] = [];
    const installed = prepareInstalledSequenceContractOriginal(originals);
    const coordinates = installedDirectSourceCoordinates(moon, checkedPrepared);
    for (const [stage, input] of coordinates) {
      if (typeof moon.clientProgramSelectInstalledSourceInput !== 'function' ||
          typeof moon.clientProgramSelectedSourceInputKind !== 'function' ||
          typeof moon.clientProgramSelectedSourceInputRef !== 'function') {
        throw clientOperationError('NodeManagedRunRuntimeUnavailable');
      }
      const selection = checked(moon.clientProgramSelectInstalledSourceInput(
        checkedPrepared, run.request, stage, input));
      const kind = moon.clientProgramSelectedSourceInputKind(selection);
      if (kind !== 'query' && kind !== 'whole-input') {
        throw clientOperationError('InstalledSourcePreparationMismatch');
      }
      const sourceRef = moon.clientProgramSelectedSourceInputRef(selection)!;
      const adapter = installedSourceFor(run.sourceProfile as Parameters<typeof installedSourceFor<CaptureAdapter>>[0],
        sourceRef);
      let requirement, selected;
      if (kind === 'whole-input') {
        if (typeof adapter.managedWholeSourceCapacity !== 'function') {
          throw clientOperationError('InstalledSourceCapacityUnavailable');
        }
        selected = adapter.managedWholeSourceCapacity({preparedProgram: checkedPrepared,
          sourceSelection: selection, installedContracts: installed.admission,
          ...(serialization === undefined ? {} : {serialization})});
        if (selected?.wholeInput !== true) throw clientOperationError('InstalledSourceCapacityUnavailable');
      } else {
        const [nativeQuery] = installedEffectCapturePorts(moon, adapter);
        const duckdbSourceRef = nativeQuery ? sourceRef : undefined;
        requirement = checked(run.queryTimePreparation === undefined
          ? moon.clientProgramPrepareLocalQueryRequirement!(
            checkedPrepared, stage, input, installed.admission,
            contracts.values, contracts.expression, contracts.ordered, duckdbSourceRef)
          : moon.clientProgramPrepareLocalQueryRequirementAtQueryTime!(
            checkedPrepared, stage, input, run.queryTimePreparation, run.request,
            installed.admission, contracts.values, contracts.expression, contracts.ordered, duckdbSourceRef));
        selected = adapter.managedCaptureCapacity(requirement);
      }
      if (selected?.capacity === undefined || typeof selected.transferBytes !== 'bigint' ||
          typeof selected.executionBytes !== 'bigint' ||
          selected.transferBytes < 0n || selected.executionBytes < 0n) {
        throw clientOperationError('InstalledSourceCapacityUnavailable');
      }
      inventory.push(Object.freeze({kind, selection, adapter, requirement, capacity: selected.capacity,
        transferBytes: selected.transferBytes, executionBytes: selected.executionBytes}));
    }
    run.sourceCapacities = Object.freeze(inventory);
  }
  if (run.closed || Object.hasOwn(run, 'failure') ||
      (originals as RequirementsOriginals).installation.computeRuns?.get(checkedPrepared) !== run ||
      run.sourceProfile !== (originals as RequirementsOriginals).installation.managedSourceProfile) {
    throw clientOperationError('ForeignInstalledComputeRun');
  }
  return run.sourceCapacities!;
}

// The Request manager invokes this only while its original constructor input
// remains borrowed. Complete/adopt retains this exact Plan; no Run quote or
// sequence preparation is substituted after an original refusal.
function prepareManagedComputeCapturePlan(originals: HostStartupOriginals, run: EmbeddedComputeRun, invocationOriginal: unknown) {
  const {projectRuntime: moon, retainedRelationOutput} = (originals as RequirementsOriginals).installation;
  if (typeof retainedRelationOutput !== 'boolean') {
    throw clientOperationError('NodeManagedRunRuntimeUnavailable');
  }
  const contracts = installedManagedRunContracts(originals);
  const inventory = retainedManagedCaptureInventory(originals, run, contracts);
  const installed = prepareInstalledSequenceContractOriginal(originals);
  let plan;
  if (inventory[0].kind === 'whole-input') {
    const timed = run.queryTimePreparation !== undefined;
    const plural = inventory.length > 1;
    const construct = moon[timed
      ? plural ? 'clientProgramPrepareInstalledManagedWholeSourcesPlanAtQueryTime' : 'clientProgramPrepareInstalledManagedWholeSourcePlanAtQueryTime'
      : plural ? 'clientProgramPrepareInstalledManagedWholeSourcesPlan' : 'clientProgramPrepareInstalledManagedWholeSourcePlan'];
    if (inventory.some(value => value.kind !== 'whole-input') || typeof construct !== 'function') {
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    }
    const args = [
      run.prepared!, run.request,
      plural ? inventory.map(value => value.capacity) : inventory[0].capacity,
      plural ? inventory.map(value => value.transferBytes) : inventory[0].transferBytes,
      plural ? inventory.map(value => value.executionBytes) : inventory[0].executionBytes,
      installed.admission, contracts.values, contracts.expression, contracts.ordered, retainedRelationOutput];
    // Same temporary Core Option as ModuleBody. The typed constructor checks
    // it; no additional projection, retained carrier or legacy timed fallback.
    plan = checked(Reflect.apply(construct, moon, timed ? [...args, invocationOriginal] : args));
  } else {
    if (inventory.some(value => value.kind !== 'query') ||
        typeof moon.clientProgramInstalledManagedCapturePlanPrepare !== 'function') {
      throw clientOperationError('NodeManagedRunRuntimeUnavailable');
    }
    plan = checked(moon.clientProgramInstalledManagedCapturePlanPrepare(
      run.prepared!, run.request, inventory.map(value => value.capacity),
      inventory.map(value => value.transferBytes), inventory.map(value => value.executionBytes),
      installed.admission, contracts.values, contracts.expression, contracts.ordered,
      retainedRelationOutput, run.queryTimePreparation));
  }
  if (run.closed || Object.hasOwn(run, 'failure') ||
      (originals as RequirementsOriginals).installation.computeRuns?.get(run.prepared!) !== run) {
    throw clientOperationError('ForeignInstalledComputeRun');
  }
  return plan;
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
        native === undefined && original!.provider === undefined ||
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
    const inventory = whole ? retainedManagedCaptureInventory(originals!, run, contracts) : undefined;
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
    retainedManagedCaptureInventory(originals, run, contracts);
    if (run.sourceCapacities!.some(value => value.kind !== 'query')) {
      // Whole input must complete the original Request Plan constructor. The
      // legacy independent quote cannot cast its capacity into Query arrays.
      throw clientOperationError('InstalledWholeSourceRequestPreparationRequired');
    }
    limits = checked(moon.clientProgramInstalledManagedCaptureRunRequirements(
      checkedPrepared, run.sourceCapacities!.map(value => value.capacity),
      run.sourceCapacities!.map(value => value.transferBytes),
      run.sourceCapacities!.map(value => value.executionBytes),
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
  if ((originals as RequirementsOriginals).installation.projectSourcePreparation === undefined ||
      typeof moon?.clientProgramInstalledManagedKeyedContentCheckPreparation !== 'function' ||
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
  if (supplied !== undefined && !supplied) {
    throw new TypeError('InvalidLocalStateDirectory');
  }
  return resolve(supplied ?? join(homedir(), '.local', 'share', 'actql'));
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
  let standardAccountPreparation: Awaited<ReturnType<typeof prepareOrdinaryLocalAccount>> | undefined;
  let projectStandardAccountAdopted = false;
  let localCheckpointAnswer: LocalCheckpointAnswer | undefined;
  let localSigningMetadata: ReturnType<ReturnType<typeof runtimeCore>['localSigningMetadata']> | undefined;
  const localSigningRecoveries = new Set<RecoveredEffect>();
  let store: InstalledPublicationStore | undefined;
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
    const selectedStore = projectCanonicalPublisher?.view ?? store;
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
    localSigningMetadata?.retireMetadataView();
    localSigningMetadata = localCheckpointAnswer = undefined;
    mockAccount = undefined;
    standardAccountPreparation = undefined;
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
      return installedCheckpointServices(authorization);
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
  const selectedCheckpointRoute = checkpointAuthorization == null ? undefined :
    await selectInstalledCheckpointRoute(checkpointAuthorization, checkpointModel, {
      configuredSourceOnly, configuredEffectProfile: usesCombinedEffectSite, standardLocal,
      sourceFree: selectedSourcePaths.length === 0 && selectedEffectPaths.length === 0 &&
        originalSourcePreparation === undefined && effectInstallation === undefined && !configuredModel,
      async requiresOriginalPreparation(wire) {
        const runtime = await import(runtimeUrl.href);
        const account = wire === undefined ? observeInstalledAccount(runtime, checkpointAuthorization)
          : runtime.executionAuthorizationAdmit(wire);
        return runtime.clientNodeAccountRequiresOriginalPreparation(account,
          mode === 'local' ? principalId : undefined, checkpointAuthorization.siteKey ?? 'actql-remote-host', REALIZATION_KEY,
          hasInstalledHostDecider(checkpointAuthorization));
      },
    });
  const signedFileAccount = selectedCheckpointRoute === 'combined-file-signed';
  let checkpointRoute = signedFileAccount ? 'combined-signed' : selectedCheckpointRoute;
  // Stage 4b moves the pre-Run holds of an already installed legacy Host.
  if (!signedFileAccount && !standardLocal && checkpointRoute === 'combined-signed' &&
      await hasRetainedLegacyCheckpointJournal(root)) {
    rejectCanonicalHostState(root);
    checkpointRoute = 'legacy';
  }
  const ordinaryProjectSource = mode === 'local' && originalSourcePreparation !== undefined &&
    !mockSourceInstallation && checkpointModel === undefined && llm === undefined &&
    (checkpointRoute === undefined || checkpointRoute === 'combined' || checkpointRoute === 'combined-signed');
  const canonicalAccount = (standardLocal || configuredAccount !== undefined) &&
    checkpointRoute !== 'legacy';
  const projectSourceModel = mode === 'local' && originalSourcePreparation !== undefined &&
    !mockSourceInstallation && checkpointModel !== undefined &&
    selectedSourcePaths.length === 0 && !configuredEffectProfile && effectInstallation === undefined;
  const useCanonicalResult = retainedHttpsCheckpoints || mockSourceInstallation || canonicalAccount &&
    (usesCombinedEffectSite || (originalSourcePreparation === undefined || ordinaryProjectSource || projectSourceModel) &&
      (selectedSourcePaths.length === 0 || combinedSource) &&
      effectInstallation === undefined);
  async function admitExistingStoreLayout() {
    if (configuredSourceModel) rejectCanonicalHostState(root);
    const admission = await preparation.admitRootFormat(root);
    if (!mockSourceInstallation && mode === 'local') {
      // Save the actual first initialization before later Source/Model/Store
      // setup can fail. Only this same intent can resume it.
      standardAccountPreparation = await preparation.prepareStandardAccount(
        principalId, authorization as StandardAccountOptions['operatorAuthorization'], admission);
    }
    return admission;
  }
  const emptyMetadataOwner = emptyAccountlessHttps && 'prepareCanonicalRoot' in selectedJournalOwner
    ? selectedJournalOwner : undefined;
  if (emptyAccountlessHttps) {
    if (await emptyMetadataOwner?.prepareCanonicalRoot({kind: 'configured',
      files: [...selectedSourcePaths, ...selectedEffectPaths]}) !== 'fresh') {
      throw clientOperationError('UnknownHostRootFormat');
    }
  }
  const rootCreation = useCanonicalResult || emptyAccountlessHttps ? undefined : await admitExistingStoreLayout();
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
  if (rootCreation !== undefined) await selectedJournalOwner.preparePublicationEvidence?.(moon, storeAuthorityCid);
  type StandardSubjects = Parameters<NonNullable<typeof standardAccountPreparation>['adopt']>[1];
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
  async function adoptStandardAccount(realizationKey: string,
      projectSources?: ReturnType<typeof readInstalledProjectSourcePreparation>['sources']) {
    authorization = await withStandardAccountSubjects(realizationKey, projectSources,
      subjects => standardAccountPreparation!.adopt(moon, subjects, store!));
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
          ...(typeof account?.accountConfig === 'string' ? [account.accountConfig] : [])],
        ...(selectedSourcePaths.length > 0 || selectedEffectPaths.length > 0 || effectInstallation !== undefined
          ? {publicationAuthority: storeAuthorityCid} : {})}})};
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
  async function releaseLocalSigningRecovery(recovered: RecoveredEffect | undefined) {
    // Recovery acquired real prepared-schema owners. Signing only borrows the
    // authenticated metadata, so relinquish those temporary owners without
    // retiring the original durable capture or requiring current authority.
    const recoveryResources = recovered!.recoveryResources;
    await suspendCompletedEffectfulComputation({store: store!, control, ...recovered!.computation});
    localSigningRecoveries.delete(recovered!);
    recovered = undefined;
    if (recoveryResources !== undefined && await recoveryResources.close() !== true) {
      throw clientOperationError('EffectCaptureResourceCleanupPending');
    }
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
    checkpointRoute === 'combined-model', retainedEffectRoot, mockSourceInstallation, configuredSourceModel,
    sourceNamespace !== undefined || sourceSelectorNamespace !== undefined, modelProviders.size !== 0,
    () => [...modelProviders.values()].some(provider =>
      (provider.taskOriginals?.() ?? [provider]).some(original => !installedModelDispatchReady(original))));
  const installedDecider = useCanonicalResult && authorization != null && hasInstalledHostDecider(authorization)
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
  let checkpoints: CheckpointServices | undefined;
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
        if (useCanonicalResult) {
          // The scoped resume already admitted the original Run and bound its
          // restored compilation to the retained physical owner.
          return retainMockEffectRunOriginal({...recovered, identity: recovered.identity ?? recovered.requestIdentity});
        }
        // Recovery supplies newly validated local handles for the saved Run,
        // not an old process pointer or a fresh Source/Compute admission.
        const retained = journal!.lookupOwnedDefinition({namespaceId, authorityScopeCid,
          requestId: moon.clientRequestCallerId(recovered.requestIdentity),
          runDefinitionCid: recovered.runDefinition?.identity}, moon, control);
        if (retained === undefined || retained.runDefinition.identity !== recovered.runDefinition?.identity) {
          throw clientOperationError('ForeignInstalledMockEffectRun');
        }
        // restoreOriginal may already have bound the retained physical owner
        // to its request handle. A fresh Journal lookup admits another handle
        // for that same complete identity; it must not replace the original.
        const identity = recovered.identity ?? recovered.requestIdentity;
        if (moon.clientRequestRelation(identity, recovered.requestIdentity) !== 1 ||
            moon.clientRequestRelation(identity, retained.requestIdentity) !== 1) {
          throw clientOperationError('ForeignInstalledMockEffectRun');
        }
        const originalFacts = {...recovered, identity};
        if (!mockEffectRuns.has(originalFacts.prepared)) {
          return retainMockEffectRunOriginal(originalFacts);
        }
        // The winning definition may already have retained this physical Run
        // during cold setup. Reuse the same Journal-authenticated readmission
        // below for its newly validated local Allowed/Definition handles.
        facts = originalFacts;
      }
      const retained = mockEffectRuns.get(facts.prepared);
      if (retained === undefined || retained.compilation !== facts.compilation ||
          (retained.identity !== facts.identity && (recovered === undefined ||
            moon.clientRequestRelation(retained.identity, facts.identity) !== 1))) {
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
        // start() reconstructs validated local handles from the winning
        // Journal even in this process. Equal CIDs or copied DATA are not that
        // original: authenticate the same request/record, its exact saved
        // evidence and the new typed Common binding, without reissuing any
        // physical Run/Scope or replacing its retained file-owner original.
        const saved = journal!.resolveDefinition(retained.identity,
          {namespaceId}, moon, control);
        const evidence = saved?.runAdmissionEvidence;
        if (facts.allowed === undefined || saved?.runDefinition?.wire === undefined ||
            saved.runDefinition.wire !== moon.strategyPublicationContractJson(retained.definition) ||
            saved.runDefinition.wire !== moon.strategyPublicationContractJson(facts.definition) ||
            evidence?.prepared !== moon.strategyRunEvidenceJson(
              moon.clientProgramAllowedEffectRunPrepared(facts.allowed)) ||
            evidence?.authorization !== moon.strategyRunEvidenceJson(
              moon.clientProgramAllowedEffectRunAuthorization(facts.allowed))) {
          throw clientOperationError('ForeignInstalledMockEffectRun');
        }
        const checkedRun = checked(moon.clientProgramBindCompiledEffectRun(
          facts.prepared, facts.allowed, facts.definition));
        assertMockEffectRunOriginal(retained.original);
        retained.checkedRun = checkedRun;
        retained.readmittedAllowed = facts.allowed;
        retained.readmittedDefinition = facts.definition;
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
      const definitionCid = moon.strategyPublicationContractIdentity(definition);
      const definitionWire = moon.strategyPublicationContractJson(definition);
      if (moon.clientRequestAuthorityScopeCid(identity) !== authorityScopeCid) {
        throw clientOperationError('ForeignInstalledLocalFileEffectRun');
      }
      if (useCanonicalResult) {
        const retained = projectEffectJournalRuns.get(prepared as object);
        if (retained === undefined || retained.original.identity !== identity ||
            retained.original.allowed !== allowed || retained.original.definition !== definition) {
          throw clientOperationError('ForeignInstalledLocalFileEffectRun');
        }
        retained.assertCurrent();
      } else {
        const saved = journal!.lookupOwnedDefinition({namespaceId, authorityScopeCid,
          requestId, runDefinitionCid: definitionCid}, moon, control);
        const evidence = saved?.runAdmissionEvidence;
        if (saved?.runDefinition?.identity !== definitionCid || saved?.runDefinition?.wire !== definitionWire ||
            evidence?.prepared !== moon.strategyRunEvidenceJson(
              moon.clientProgramAllowedEffectRunPrepared(allowed)) ||
            evidence?.authorization !== moon.strategyRunEvidenceJson(
              moon.clientProgramAllowedEffectRunAuthorization(allowed))) {
          throw clientOperationError('ForeignInstalledLocalFileEffectRun');
        }
      }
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
    if (useCanonicalResult && mode === 'local' && retainedEffectRoot && configuredAccount !== undefined &&
        installationSourcePreparation === undefined) {
      // Adopt and compare the original Account before loading any provider
      // for a Local connection to an already published HTTPS installation.
      projectCanonicalHost = await openCanonicalHost(REALIZATION_KEY);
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
      if (useCanonicalResult || standardAccountPreparation !== undefined) {
        const bundle = preparation.originalProjectLocalFiles(moon);
        await loadProjectTasks();
        if (useCanonicalResult) {
          projectCanonicalHost = await openCanonicalHost(bundle.realizationKey, bundle.sources);
          authorization = projectCanonicalHost.currentAuthorization;
        } else {
          await preparation.prepareResultPublication();
          store = await preparation.openResultPublicationStore(root, storeAuthorityCid, control);
        }
        if (modelRuntimeView !== undefined) {
          const publisher = projectCanonicalHost === undefined ? store :
            (projectCanonicalPublisher = await projectCanonicalHost.openPublisher()).view;
          bindInferTrustedStore(modelRuntimeView, runtimeOriginals(), publisher, publicationStoreModule);
          assertModelRuntime();
        }
        if (!useCanonicalResult) {
          await adoptStandardAccount(bundle.realizationKey, bundle.sources);
          projectStandardAccountAdopted = true;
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
      if (authorization === undefined && standardAccountPreparation === undefined) {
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
    if (sourceProfile === undefined && installedEffect === undefined && store === undefined) {
      throw cause;
    }
    throw await retainInstalledHostInitializationFailure(cause,
      {sourceProfile, installedEffect, store});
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
      {sourceProfile, installedEffect, store});
  }
  if (environment === undefined) {
    throw await retainInstalledHostInitializationFailure(
      new Error('InvalidInstalledLocalEnvironment'),
      {sourceProfile, installedEffect, store});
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
        if (typeof sourceProfile?.prepareManagedContentRun !== 'function') {
          throw clientOperationError('InstalledContentRunPreparationUnavailable');
        }
        return sourceProfile.prepareManagedContentRun(prepared, request,
          recipe as Parameters<NonNullable<InstalledHostSourceProfile['prepareManagedContentRun']>>[2], graph,
          original as Parameters<NonNullable<InstalledHostSourceProfile['prepareManagedContentRun']>>[4]) as ContentManagedRun;
      },
      borrowKeyedManagedLedger: (prepared, request, recipe,
        direct, keyed, capacity) => {
        if (typeof sourceProfile?.managedContentLedger !== 'function') {
          throw clientOperationError('InstalledContentRunPreparationUnavailable');
        }
        return sourceProfile.managedContentLedger(prepared, request,
          recipe as Parameters<NonNullable<InstalledHostSourceProfile['managedContentLedger']>>[2], direct, keyed, capacity) as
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

  function installSubmissionPreparation(configured?: Readonly<{journal?: ClientJournal; restore: RestoreSubmitOriginals}>,
      allowEffects = configured !== undefined && effectInstallation !== undefined,
      explanationJournal: OrdinaryFundedArgs[4] = configured?.journal) {
    return installNodeClientProgramPreparation<object, OrdinaryFundedArgs[2]>({moon, environment, valuesMaxRows,
      allowEffects,
      getFundedPreparation: (request, selected, verifier, signal) =>
        preparation.fundedPreparation(request, selected, verifier, signal, explanationJournal) as ReturnType<FundedSubmitPreparation>,
      verifyRequestValuePolicy: verifyRequestValuePolicy as OrdinaryFundedArgs[2],
      restoreInferOriginal: restoreInstalledInferOriginal(false), ...configured?.restore});
  }
  function installStaticOperations(connection: (request: HostConnectionInput) => boolean,
      accountMetadata: (request: HostRequest<'plan' | 'static-explanation'>) => boolean | undefined,
      profile: Readonly<{kind: 'values'} | {kind: 'configured';
        authorizeDebugEntry?: (request: HostRequest<'plan' | 'static-explanation'>) => boolean}>) {
    const configured = profile.kind === 'configured';
    const authorizeDebugEntry = configured ? profile.authorizeDebugEntry : undefined;
    const plan = installClientStaticPlan<HostRequest<'plan'>>({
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
      const originalInferRun = retainInferMaterials && infer.serializationGraph === undefined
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
      sourceCoordinates?: ModelSourceCoordinates): EmbeddedInferMember | undefined {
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
        const durableModel = modelController !== undefined &&
          (projectCanonicalHost !== undefined || checkpoints?.configured === true);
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
        const serializationGraph = originalInfer !== undefined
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
          egressAdmission = checked(occurrence === undefined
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
      modelCoordinates?: ModelSourceCoordinates) {
    if (inferSelections.has(preparedProgram)) return;
    const components = Object.freeze(occurrences.map(occurrence =>
      prepareInferSelection(preparedProgram, occurrence, false)!)) as readonly EmbeddedInferGroupMember[];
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
    // The separate Result service needs the restored Program registered
    // before it can fund publication. The unified owner funds the same
    // restored Program directly through modelPublicationCapacity.
    if (projectCanonicalHost === undefined) preparation.admitResultPublicationRun(prepared);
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
  async function withRetainedEffectPreparation<Value>(
      requestId: string, signal: AbortSignal | undefined, intent: RetainEffectInputArgs[1],
      materialWire: RetainEffectInputArgs[3], restore: (prepared: object) => Value | Promise<Value>): Promise<Value> {
    signal?.throwIfAborted();
    const request = {requestId, signal};
    const input = preparation.retainEffectRequestInput(moon, request, intent, undefined, materialWire);
    let returned = false;
    try {
      const prepared = await prepareSubmit(request);
      preparation.bindSourceRequest(request, prepared);
      prepareSubmit.assertSubmittedIntent(prepared, intent);
      if (prepareSubmit.kindOf(prepared) !== 'effectful') throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
      prepareEffectInferSelection(prepared);
      const result = await restore(prepared);
      signal?.throwIfAborted();
      returned = true;
      return result;
    } finally {
      try {input.finish(returned ? 'returned' : 'failed');}
      catch (cause) {if (returned) throw cause;}
    }
  }
  const needsEffectResultPolicy = (prepared: unknown) =>
    moon.clientProgramEffectAcquisitionCount(prepared) === 0 &&
    (inferSelections.has(prepared as object) ||
      moon.clientProgramEffectSerializationOccurrences(prepared).length !== 0);
  const effectResultPolicy: NonNullable<EffectRunInstallation['resultPolicyOriginalFor']> = prepared => {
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
          selectors: effect.effectSelectors as NonNullable<Parameters<typeof installHostRunAcceptance>[0]['effectTargets']>[number]['selectors'], authorization: effect.targetReadAuthorization!}))}),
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
      const signing = authorization != null && installedCheckpointServices(authorization) !== 'none'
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
  if (useCanonicalResult) {
    const checkpointSigning = authorization != null &&
        (installedDecider !== undefined || checkpointRoute === 'combined-signed' || checkpointRoute === 'combined-model' ||
          authorization.hostKey !== undefined || authorization.reviewers !== undefined ||
          usesCombinedEffectSite && checkpointRoute === 'combined' && hasInstalledCheckpointOptions(authorization)) ? {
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
    const combinedDebugEnabled = !retainedHttpsReadOnly && checkpointRoute === 'combined-signed' &&
      checkpointSigning !== undefined &&
      (mode === 'local' || observationConnection !== undefined || signedFileAccount || inlineAccount);
    const authorizeCombinedDebugResume = (request: HostConnectionInput & Readonly<{ref: WireRunRef}>) =>
      hostConnection(request) && readAuthorization.resumeImmediate({
        principalId: request.principalId, indexKey: request.ref,
      }) === true && hostConnection(request);
    const authorizeReadConnection = createLocalReadConnectionAuthorization({
      profile: mode === 'remote' || checkpointRoute === 'combined-signed' || signedSource || retainedHttpsReadOnly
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
    const effectRetirementRuntime = moon as typeof moon & {
      clientReadNodeEffectSourceRetirementPage(journal: typeof canonicalJournal.scopedFacts, after: string): unknown;
      clientFundNodeEffectCaptureConstruction(plaintext: number, maximum: number, fund: (bytes: bigint) => boolean): boolean;
      clientMatchNodeEffectCaptureLocator(expected: EffectCaptureLocator, observed: EffectCaptureLocator): boolean;
      clientNodeEffectCaptureRetirementNeedsOriginal(selection: object, observed: EffectCaptureLocator | undefined): unknown;
      clientReadNodeEffectCaptureRetirementPage(journal: typeof canonicalJournal.scopedFacts, after: string): unknown;
      clientSelectNodeEffectCaptureRetirement(journal: typeof canonicalJournal.scopedFacts, key: string,
        scope: object, access: object, originals: object): unknown;
      clientBeginNodeEffectCaptureRetirement(journal: typeof canonicalJournal.scopedFacts, selection: object,
        sources: readonly unknown[], scope: object, access: object, originals: object): object;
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
      const page = checked(effectRetirementRuntime.clientReadNodeEffectSourceRetirementPage(
        canonicalJournal.scopedFacts, after)) as Readonly<{holdings: readonly string[]; next: unknown}>;
      return {holdings: page.holdings, next: runtimeUnboxedReferenceOption(page.next) as string | undefined};
    }
    function readEffectCaptureRetirementPage(after: string): EffectRetirementPage {
      selectedJournalOwner.assertCurrent();
      const page = checked(effectRetirementRuntime.clientReadNodeEffectCaptureRetirementPage(
        canonicalJournal.scopedFacts, after)) as Readonly<{holdings: readonly string[]; next: unknown}>;
      return {holdings: page.holdings, next: runtimeUnboxedReferenceOption(page.next) as string | undefined};
    }
    async function initializeCanonicalPublication(coldEffectPage?: EffectRetirementPage) {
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
        captureStorage.withKey, assertCurrent, claim, resumption), retireComputationSources: () => queueSourceCaptureRetirement(ref)};
    }
    const modelRawSelected = persistModelOriginals !== undefined ||
      [...modelProviders.values()].some(provider => provider.rawCaptureSelection !== undefined);
    const publicationEvidence = privateEvidenceKey !== undefined || modelRawSelected
      ? await withModelEvidenceKey(({key}) => local.publisher.bindPrivateEvidence(key)) : undefined;
    let effectPrivateEvidence = publicationEvidence === undefined ? undefined : Promise.resolve(publicationEvidence);
    const prepareEffectPrivateEvidence = () => effectPrivateEvidence ??= withCheckpointEvidenceKey(
      ({key}) => local.publisher.bindPrivateEvidence(key));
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
        retiring = false) {
      const definition = control.describeNodeAdmittedRunDefinition(selected.definition);
      const retain = (_view: EffectCaptureView) => {};
      const resources = retiring
        ? preparation.prepareEffectCaptureRetirement(moon, selected.request, definition, localContractLimits, assertCurrent, retain)
        : preparation.prepareEffectCaptureRecovery(moon, selected.request, definition, localContractLimits, undefined, assertCurrent, retain);
      let primary: unknown;
      try {
        return await consume(await recoverEffectCaptureOriginal(selected.locator, definition, resources, assertCurrent));
      } catch (cause) {
        primary = cause;
        throw cause;
      } finally {
        try {
          if (!await resources.close()) throw clientOperationError('EffectCaptureResourceCleanupPending');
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
      local.publisher.authorityInScope, combinedSource || checkpointRoute === 'combined-model' || checkpointRoute === 'combined-signed'
        ? policy => moon.clientRequireNodePublishedResult(policy) : undefined);
    const selectedAuthorization = publication.resultAuthorization(readAuthorization);
    const readRunState = bindNodeValuesRunState(moon, local.journal, checkpointRoute === 'combined-signed');
    type JournalRequest = HostRequest<'submit-intent' | 'submit-named-intent' | 'lookup-submission' | 'lookup-request'> |
      Readonly<{principalId: string; connection: WireConnection; ref: WireRunRef; signal?: AbortSignal}>;
    type SubmissionWork = {readonly request: JournalRequest; readonly returned: Promise<void>;
      readonly fund: ReturnType<typeof bindNodeJournalReadFunding>; readonly retainedRead: object;
      readonly releaseFunding: () => void; operation?: Promise<unknown>;
      decisionClosures: (() => unknown)[]; assertPreparationCurrent?(): void};
    const submissionWork = new WeakMap<object, SubmissionWork>();
    const requireSubmissionWork = (request: object) => {
      const original = submissionWork.get(request);
      if (original === undefined) throw clientOperationError('ClientNodeValuesSubmissionOriginalUnavailable');
      return original;
    };
    function bindSubmissionRequest(parent: object, derived: object): undefined {
      const original = requireSubmissionWork(parent);
      if ('attemptRef' in original.request) preparation.bindSourceRequest(parent, derived);
      const old = submissionWork.get(derived);
      if (old !== undefined && old !== original) throw clientOperationError('ForeignInstalledSourceProducer');
      submissionWork.set(derived, original);
    }
    async function withSubmissionWork<Request extends JournalRequest, Value>(request: Request,
        use: (request: Request) => PromiseLike<Value> | Value) {
      workspace.begin(request);
      let returned: (() => void) | undefined;
      let failure: unknown;
      let funded = true;
      const releaseFunding = () => {
        if (!funded) return;
        funded = false;
        try {for (const close of original?.decisionClosures ?? []) close();}
        finally {workspace.close(request, failure);}
      };
      let original: SubmissionWork | undefined;
      try {
        const fund = bindNodeJournalReadFunding(workspace, request);
        const retainedRead = moon.clientBindNodeValuesRetainedRead(local.policy.original, fund.nested, fund.construction);
        original = {request, fund, retainedRead, releaseFunding, decisionClosures: [],
          returned: new Promise<void>(resolve => {returned = resolve;})};
        submissionWork.set(request, original);
        return await use(request);
      }
      catch (cause) {failure = cause; throw cause;}
      finally {
        returned?.();
        if (original?.operation === undefined) releaseFunding();
        else {
          void original.operation.then(releaseFunding, releaseFunding).catch(() => {});
        }
      }
    }
    prepareSubmit = installSubmissionPreparation({restore: {restoreInferOriginal: restoreInstalledInferOriginal(textTimeEnabled)}},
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
      assertInstalledModelPreflight: prepared => assertInstalledModelPreflight(inferSelections.get(prepared as object)),
      runInfer: runValuesInfer,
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
      prepareOrdinaryAcquiredContentLedger: input => installedContent().prepareOrdinaryAcquiredLedger(
        input as Parameters<ReturnType<typeof installNodeContentRun>['prepareOrdinaryAcquiredLedger']>[0]),
      beforePublication: prepared => preparation.managedComputeReservePublication(moon, prepared as object)});
    const currentSubmission = (request: HostConnectionInput) => {
      if (!hostConnection(request)) return false;
      const work = requireSubmissionWork(request);
      if (work.assertPreparationCurrent !== undefined) {
        work.assertPreparationCurrent();
        return true;
      }
      const operation = work.request;
      if (!('attemptRef' in operation)) return true;
      return moon.clientAuthorizeNodeLocalSubmission(
        local.policy.original, currentAccount(), sourceProfile?.realizationKey ?? REALIZATION_KEY) === true;
    };
    function sourceDecisionAccess(request: HostConnectionInput, requested: unknown, occurrence: AcquisitionOccurrence,
        access: SourceAccess, sourceRef: string): SourceAccess {
      const original = access?.authorization as Awaited<ReturnType<typeof createLocalAuthorizationGate>> | undefined;
      if (original === undefined || typeof original.withDecisionContext !== 'function') {
        throw clientOperationError('InstalledSourceDecisionUnavailable');
      }
      const scope = original.withDecisionContext({principal: original.principal, contextCid: original.contextCid});
      const work = requireSubmissionWork(request);
      work.decisionClosures.push(scope.close);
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
    type LiveEffectMaterials = Readonly<{cid: string; materials: object;
      publicationCapacity: Awaited<ReturnType<typeof prepareOrdinaryEffect>>['publicationCapacity']}>;
    const liveEffectMaterials = new WeakMap<object, LiveEffectMaterials>();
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
    function selectModelReplayProgram(prepared: object) {
      const occurrences = checked(moon.clientProgramComposedInferOccurrences(prepared)) as readonly unknown[];
      const coordinates = moon.clientProgramAcquisitionCount(prepared) === 0 ? undefined
        : preparation.managedModelSourceCoordinates(moon, prepared);
      if (occurrences.length === 1) prepareInferSelection(prepared, occurrences[0], true, coordinates);
      else if (occurrences.length > 1) prepareComposedInferSelection(prepared, occurrences, coordinates);
    }
    function restoreModelPlan(submission: Pick<ModelRunSubmission, 'requestId'>, original: ModelResumePreparation,
        definition: RestoreInferArguments[1]) {
      const materials = {materialsWire: original.materials_wire,
        resultPolicyOriginal: {kind: 'data_policy', cid: original.policy_cid, wire: original.policy_wire}};
      const evidence = {prepared: original.prepared_wire, authorization: original.authorization_wire};
      const prepared = prepareSubmit.restoreInferOriginal(materials, definition, original.request, evidence, submission);
      const requested = retainRestoredSourceFreeRequest(prepared, submission.requestId, original.request);
      preparation.bindSourceRequest(submission, prepared);
      try {selectModelReplayProgram(prepared);}
      catch (cause) {
        if (unavailableRestoredModelProviders.has(cause as object)) return {kind: 'provider_unavailable'} as const;
        throw cause;
      }
      const restored = prepareSubmit.originalInferRun(prepared) as RestoredInferOriginal;
      const plan = restoreInferTaskRunAdmission({control, preparedProgram: prepared, restored, requestIdentity: requested});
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
    let effectContentStore: ReturnType<typeof borrowEffectContentStore> | undefined;
    const prepareEffectContentStore = () => effectContentStore ??= borrowEffectContentStore();
    async function prepareCombinedEffectDefinition(facts: Parameters<EffectDefinitionPreparation>[0]) {
      if (moon.clientProgramEffectSerializationOccurrences(facts.prepared).length === 0) {
        return prepareManagedEffectDefinition(facts);
      }
      const store = await prepareEffectContentStore();
      return prepareManagedEffectDefinition(facts, retainCleanup => installedContent().prepareEffectFamily({
        facts, store, principalId: local.principal, retainCleanup,
      }));
    }
    async function restoreApprovedEffect(original: EffectResumeOriginal, assertCurrent: () => undefined,
        signal: AbortSignal | undefined, modelResume?: 'restore-fixed-input') {
      const identity = original.request;
      const retainedDefinition = control.describeNodeAdmittedRunDefinition(original.definition);
      const runDefinition = retainedDefinition as typeof retainedDefinition &
        Parameters<EffectDefinitionPreparation>[0]['runDefinition'];
      const submitted = {intent: original.intent, referenceWire: original.materials.submission_reference, assertCurrent};
      const restore = (prepared: object, compilation: unknown) => updateTargetOriginals.restoreEffectMaterials(
        original.materials.materials_wire, runDefinition, identity, compilation, prepared);
      const retainedPolicy: NonNullable<EffectRunInstallation['resultPolicyOriginalFor']> = prepared => {
        if (!needsEffectResultPolicy(prepared)) return undefined;
        const policy = runtimeUnboxedReferenceOption(original.result_policy) as
          Readonly<{cid: string; wire: string}> | undefined;
        if (policy === undefined) throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
        return {kind: 'data_policy', cid: policy.cid, wire: policy.wire};
      };
      // A Model resume borrows the saved input through a fresh preparation.
      // The claimed dispatch retires the old one before running it.
      const live = preparation.retainedEffectManagedPlan(moon, identity, runDefinition);
      if (live !== undefined && modelResume === undefined) {
        const {allowed, definition, compilation} = live.definitionOriginal!;
        const originalMaterials = liveEffectMaterials.get(live.prepared);
        if (originalMaterials?.cid !== original.materials.materials_cid ||
            moon.strategyPublicationContractJson(definition) !== runDefinition.wire) {
          throw clientOperationError('ForeignInstalledEffectManagedRun');
        }
        const {queryTime, queryTimePreparation} = effectCompiler!.restoreQueryTime(effectCompiler!.queryTimeRequired(live.prepared),
          live.prepared, allowed, definition, identity);
        return {managed: live, identity: live.request, runDefinition, originalSubmittedIntent: submitted,
          resultPolicyOriginal: retainedPolicy(live.prepared), queryTime, queryTimePreparation,
          publicationCapacity: originalMaterials.publicationCapacity, retirePriorModelPreparation: undefined,
          materials: originalMaterials.materials, prepared: live.prepared, compilation, allowed, definition};
      }
      if (effectCompiler === undefined) throw clientOperationError('ClientProgramUnsupported');
      return withRetainedEffectPreparation(moon.clientRequestCallerId(identity), signal, original.intent,
        original.materials.materials_wire, async prepared => {
          const resultPolicyOriginal = retainedPolicy(prepared);
          const restored = restore(prepared, effectCompiler.compile(prepared, () => resultPolicyOriginal));
          const {allowed, compilation, definition} = restored;
          const {queryTime, queryTimePreparation} = effectCompiler.restoreQueryTime(effectCompiler.queryTimeRequired(prepared),
            prepared, allowed, definition, identity);
          const modelCompiled = inferSelections.has(prepared) ? control.adoptCheckedClientEffectInferRun(
            allowed, runDefinition, resultPolicyOriginal, localContractLimits) : undefined;
          assertCurrent();
          const {publicationCapacity} = await prepareCombinedEffectDefinition(Object.freeze({prepared, identity, compilation, allowed, definition, runDefinition,
            resultPolicyOriginal, modelCompiled, queryTime, queryTimePreparation}));
          if (publicationCapacity !== undefined) {
            liveEffectMaterials.set(prepared, {cid: original.materials.materials_cid,
              materials: restored.materials as object, publicationCapacity});
          }
          return {managed: preparation.effectManagedPlanRun(moon, prepared, identity as object),
            identity, runDefinition, originalSubmittedIntent: submitted, ...restored,
            queryTime, queryTimePreparation, resultPolicyOriginal, publicationCapacity,
            retirePriorModelPreparation: live === undefined ? undefined : () => {
              preparation.retireManagedComputeRun(live.prepared!)?.();
            }};
        });
    }
    async function prepareOrdinaryEffect(submission: NodeValuesSubmissionOriginal['request'],
        original: NodeValuesSubmissionOriginal, authorizationContextCid: string) {
      const prepared = submission.preparedProgram;
      if (effectCompiler === undefined || typeof prepared !== 'object' || prepared === null ||
          !currentSubmission(submission) || !moon.clientSubmittedIntentEffectCompatible(original.intent, prepared)) {
        throw clientOperationError('ClientProgramUnsupported');
      }
      prepareSubmit.assertOwned(prepared);
      prepareEffectInferSelection(prepared);
      const identity = moon.clientProgramEffectRequestIdentity(prepared,
        scope.authorityScopeCid, submission.requestId, moon.clientProgramSourceFreeInputIntentCid());
      if (identity === undefined) throw clientOperationError('ClientProgramNeedsInputs');
      const startedAt = Date.now();
      const createdAt = new Date(startedAt).toISOString();
      const issued = effectCompiler.issue(prepared, scope.namespaceId, identity, {
        createdAt, expiresAt: plus(createdAt, 24 * 60 * 60 * 1000),
        executionContextCid: authorizationContextCid,
        hostPolicyCid: authorizationContextCid,
      }, effectCompiler.queryTimeRequired(prepared), () => effectCompiler.compile(prepared));
      const {allowed, definition, runDefinition, resultPolicyOriginal, compilation} = issued;
      if (typeof definition !== 'object' || definition === null || typeof compilation !== 'object' || compilation === null) {
        throw clientOperationError('ClientProgramUnsupported');
      }
      const modelCompiled = inferSelections.has(prepared) ? control.adoptCheckedClientEffectInferRun(
        allowed, runDefinition, resultPolicyOriginal, localContractLimits) : undefined;
      const facts = Object.freeze({...issued, definition, compilation, prepared, identity, modelCompiled});
      const materials = preparation.issueManagedEffectJournalMaterials(moon, prepared, allowed, definition, identity);
      const {publicationCapacity} = await prepareCombinedEffectDefinition(facts);
      if (publicationCapacity === undefined) throw clientOperationError('HostEffectResultPublicationUnavailable');
      const managed = preparation.effectManagedPlanRun(moon, prepared, identity);
      const runtime = moon as typeof moon & {clientNodeEffectLiveMaterials(issued: unknown): Pick<LiveEffectMaterials, 'cid' | 'materials'>};
      liveEffectMaterials.set(prepared, {...runtime.clientNodeEffectLiveMaterials(materials), publicationCapacity});
      const {fund} = requireSubmissionWork(submission);
      return Object.freeze({requested: identity as object, definition, facts, managed, publicationCapacity, modelCompiled,
        startCurrent: (at: string) => moon.clientProgramEffectRunStartCurrent(allowed, definition, at),
        firstWrite: {
          managedRun: managed.value!, materials, startedAt, maxRecords: original.maxRecords,
          fundCandidate: (held: bigint, scratch: bigint) => fund.construction(held + scratch),
        }});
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
      if (selection === undefined || selection.serializationGraph !== undefined) {
        throw clientOperationError('InstalledModelOperationalAdmissionUnavailable');
      }
      if (selection.egressFailure !== undefined) {
        throw clientOperationError('ClientProgramUnsupported', selection.egressFailure);
      }
      return selection;
    }
    const submit = installOrdinaryValuesRunSubmission({journal: local.journal, moon, control,
      publisher: local.publisher.view, publicationOwner: local.publisher.owner, namespaceId: scope.namespaceId,
      allowPreworkCancellation: checkpointRoute === 'combined-signed' ? true : undefined,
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
        const acquisitionCount = moon.clientProgramAcquisitionCount(prepared);
        const requested = moon.clientProgramRequestIdentity(prepared, scope.authorityScopeCid, submission.requestId,
          acquisitionCount === 0 ? moon.clientProgramSourceFreeInputIntentCid() : moon.clientSubmittedIntentCid(original.intent));
        if (requested === undefined) throw clientOperationError('ClientProgramNeedsInputs');
        async function prepareInputSources(retainOriginals = originalSourceAdmission) {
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
          return prepareConfiguredSourceInputs(acquisitionCount, prepareSource,
            retainOriginals ? evidenceCid : undefined, diagnostic);
        }
        if (runValuesInfer !== undefined) {
          const selection = prepareCombinedModelSelection(prepared, acquisitionCount);
          if (selection !== undefined) {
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
              async prepareSources() {
                await prepareMockModelInputs(selection);
                return prepareInputSources();
              }};
          }
        }
        if (moon.clientProgramSerializationOccurrences(prepared).length !== 0) {
          const admitted = serializationTaskRunAdmission({moon, control, preparedProgram: prepared, requestIdentity: requested,
            ...scope, now, resultDataPolicy: installedResultDataPolicy,
            publicationOriginal: preparation.managedComputePublicationOriginal(moon, prepared),
            prepareSerializationGraph: (selected, component) =>
              preparation.prepareManagedContentGraph(moon, prepared, selected, component),
            compileSerialization: graph => preparation.prepareManagedContentCompilation(moon, prepared, graph),
          });
          const managed = installedContent().prepareRun({
            preparedProgram: prepared, plan: admitted as ContentPlan, request: requested,
            ordinarySource: acquisitionCount > 0,
            fundJournal: acquisitionCount === 0 ? undefined : (_purpose, bytes, nodes, depth) =>
              original.fundEncode(bytes, nodes, depth),
          });
          if (managed?.value == null) throw clientOperationError('InstalledContentRunPreparationUnavailable');
          return {plan: admitted, requested, managedRun: managed.value, terminal: true as const,
            journalMaterial: managed.journalMaterial,
            prepareSources: acquisitionCount === 0 ? undefined : prepareInputSources};
        }
        if (acquisitionCount > 0) {
          if (acquisitionCount > 2) throw clientOperationError('ClientProgramUnsupported');
          let retained: Parameters<typeof acquiredTaskRunAdmission>[0]['invocationOriginal'];
          let captured: Readonly<{plan: ReturnType<typeof acquiredTaskRunAdmission>;
            capturedTask: Readonly<{original: object; compilation: object}>}> | undefined;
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
              captured = {plan, capturedTask: {original: material, compilation: compilationOriginal}};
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
      stopFacts(_ref, failureObserved) {
        return {cancellationRequested: false, modelFenceRequired: false, modelFenced: false,
          unresolvedModelCalls: false, unresolvedEffects: false, reconciliationRequired: false, failureObserved};
      },
      failPreDispatch(submission, {ref, dispatch: reserved}, current, policy, at = now()) {
        const {principalId, connection} = requireSubmissionWork(submission).request;
        const work = Object.freeze({principalId, connection, ref});
        workspace.begin(work);
        let failure: unknown;
        try {
          const {body, run, submission: fundSubmission, construction, nested} = bindNodeJournalReadFunding(workspace, work);
          checked(moon.clientRecordNodeRunPreDispatchRefusal(local.journal.scopedFacts, reserved,
            ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, policy.original, at, current,
            body, fundSubmission, run, construction, nested));
        } catch (cause) {failure = cause; throw cause;}
        finally {workspace.close(work, failure);}
      },
      async settle(submission, stopped) {
        const original = requireSubmissionWork(submission);
        await original.returned;
        // Publication and outer Ready have finished using the submission workspace.
        // Cleanup may retry this observation after the submission has returned.
        original.releaseFunding();
        const {principalId, connection} = original.request;
        await observeRun(Object.freeze({principalId, connection, ref: stopped.ref}), stopped);
      },
      start(submission, requested, admission, held) {
        const original = requireSubmissionWork(submission!);
        if (held?.managedRun !== undefined && observation?.canMeasureResources()) {
          try {preparation.bindManagedComputeRunObservation(submission!.preparedProgram as object, admission!.ref);}
          catch {observation.noteLoss();}
        }
        const started = dispatch.start(submission, requested, admission, held);
        original.operation = dispatch.operation(admission!.ref);
        return started;
      },
      track(submission, ref, options) {
        const original = requireSubmissionWork(submission);
        original.operation = dispatch.track(ref, options);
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
      if (checkpointRoute !== 'combined-model' && checkpointRoute !== 'combined-signed') {
        return currentSubmission(request) ? scope : undefined;
      }
      if (!hostConnection(request)) return undefined;
      if (!('attemptRef' in requireSubmissionWork(request).request)) return scope;
      const projectPreparation = checkpointRoute === 'combined-model'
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
    const runResumeFlights = new Map<string, Promise<void>>();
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
        work.decisionClosures.push(gate.close);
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
        work.assertPreparationCurrent = () => {gate.assertAccountCurrent(decision);};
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
      preparationObservation: checkpointRoute === 'combined-signed' ? {
        kind: mode === 'local' && sourceSelectorNamespace !== undefined ? 'local-selector' : 'original',
        observe: observeOriginalPreparationFailure(hostConnection, combinedCheckSource),
      } : undefined,
      ...(originalSourceAdmission || modelPreparationBeforeWrite ? {
        checkSubmissionInput: combinedCheck as NonNullable<SubmissionPort['checkSubmissionInput']>,
        observeOriginalPreparationFailure: observeOriginalPreparationFailure(hostConnection, combinedCheckSource),
      } : {}),
      ...(retainsOrdinarySource || installedDecider !== undefined ? {async resumeRetainedRun(request, ref, prepare) {
          if (dispatch.live(ref)) return;
          const active = runResumeFlights.get(ref.runDefinitionCid);
          if (active !== undefined) return active;
          const {fund} = requireSubmissionWork(request);
          const replayCurrent = () => {
            current();
            local.publisher.authorityInScope();
            return hostConnection(request);
          };
          const selected = local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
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
          if (selected === undefined) return;
          const flight = Promise.resolve().then(async () => {
            // The exact saved Run selected above owns the accepted preparation.
            // Only explicit replay reaches this continuation.
            if (installedDecider !== undefined) {
              requireSubmissionWork(request).assertPreparationCurrent = () => {
                if (!replayCurrent()) throw clientOperationError('ClientConnectionDenied');
              };
            }
            const prepared = await prepare();
            if (!dispatch.live(ref)) await submit.resumeRetainedRun(prepared, ref, selected);
          });
          runResumeFlights.set(ref.runDefinitionCid, flight);
          try { await flight; }
          finally { runResumeFlights.delete(ref.runDefinitionCid); }
        },
      } : {}),
      ...(checkpointRoute !== 'combined-model' ? {} : {async verifyRetainedModelReplay(request, ref, prepare) {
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
          observeBeforeStart: () => undefined,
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
    type PreparedOrdinaryEffect = Awaited<ReturnType<typeof prepareOrdinaryEffect>>;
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
      const {ref, signal, persistCheckpoint, persistTargetCheckpoint, retainExecution, beginPhysicalWork,
        observePreEffectFailure, observeCommitTimeout, selectModelJournal} = flight;
      const {binding, configurationCid} = authority;
      let directHandoffCommitted = false;
      const assertDirectCurrent = (): undefined => {
        authority.assertCurrent();
        if (!original.current()) throw clientOperationError('ClientConnectionDenied');
      };
      const assertCurrent = (): undefined => {
        return directHandoffCommitted ? assertDirectCurrent() : assertOriginalCurrent();
      };
      const authorities = [...(checkpointSigning?.trusted.values() ?? [])].map(({keyId, reviewerId}) => ({keyId, reviewerId}));
      const effectCheckpointLimits = checkpointLimits ?? installedCheckpointLimits(config);
      const requestIdentity = {principalId: local.principal, connection};
      const {prepared, compilation, allowed, definition, identity, queryTimePreparation, queryTime} = facts;
      const owner = checked(moon.clientProgramBindCompiledEffectRun(prepared, allowed, definition));
      if (localFileEffectInstallation !== undefined) {
        if (typeof captureOriginal !== 'object' || captureOriginal === null) {
          throw clientOperationError('ForeignInstalledLocalFileEffectRun');
        }
        retainProjectEffectJournalRun(facts, assertCurrent);
      }
      const selection = inferSelections.get(prepared);
      const acquisitions = moon.clientProgramEffectAcquisitionCount(prepared);
      const acquiredComputation = selection !== undefined || acquisitions !== 0 ||
        moon.clientProgramEffectSerializationOccurrences(prepared).length !== 0;
      const {validUntil} = control.runDefinitionLifetime(facts.runDefinition, ref.runDefinitionCid);
      const resultDataPolicy = selection !== undefined && acquisitions === 0
        ? control.admitSourceFreeResultPolicy(facts.resultPolicyOriginal!, localContractLimits)
        : undefined;
      const publicationAdmission = {moon, control, prepared, compilation,
        allowed, definition, ...scope, storeAuthorityCid: authorityCid(), now, resultDataPolicy,
        acceptedPolicyCid: local.policy.dataPolicyCid, queryTimePreparation, queryTime, identity};
      const runStore = (managed.contentOriginal === undefined ? local.publisher.view
        : await prepareEffectContentStore()) as unknown as EffectComputationInput['store'] &
        Parameters<InstalledEffectSite['execute']>[0]['store'];
      type Capture = ReturnType<typeof publication.captureEffectResult>;
      type CapturePayload = Awaited<ReturnType<Capture['source']>>;
      type WaitingCapture = NonNullable<Parameters<typeof persistCheckpoint>[3]>;
      let captured: Capture | undefined;
      let waitingCapture: WaitingCapture | undefined;
      let waiting: Awaited<ReturnType<typeof persistCheckpoint>> | undefined;
      function readCheckpointPort() {
        let original: Readonly<{review: string; continuation: string}> | undefined;
        return {
          journal: {submitResolution: resolveCheckpoints,
            async persistCheckpoint(gate: Parameters<typeof persistTargetCheckpoint>[0]) {
              if (checkpointSigning === undefined || original === undefined) {
                throw clientOperationError('OriginalEffectReviewUnavailable');
              }
              const {review, continuation} = original;
              original = undefined;
              waiting = await persistTargetCheckpoint(gate, continuation, review);
              return waiting;
            }},
          async hold(_id: string, runDefinitionCid: string, review: string, continuation: string) {
            if (runDefinitionCid !== ref.runDefinitionCid) throw clientOperationError('EffectContinuationRunMismatch');
            original = {review, continuation};
            return [bytesCid(review), bytesCid(continuation)];
          },
        };
      }
      const sourcePayloads = new Map<object, Readonly<{payload: CapturePayload; source: object}>>();
      const originals: WaitingCapture['originals'][number][] = [];
      const sourceShares: WaitingCapture['source_shares'][number][] = [];
      const holdPayload = (payload: Pick<CapturePayload, 'row' | 'prepared'> &
          Readonly<{point: Readonly<{namespace: string; key: string}>}>) => {
        const {point, row} = payload;
        originals.push({namespace_name: point.namespace, row: {key: point.key, ...row}});
        return payload.prepared;
      };
      const bindStorage = local.publisher.bindPayloadStorage(moon, () => {
        if (!original.current()) throw clientOperationError('ClientNodeValuesSubmissionOriginalUnavailable');
        local.publisher.authorityInScope();
        return undefined;
      },
        bytes => original.fundBody(encodeJournalWord64(bytes, 'i64')));
      const retainEffectCapture = (wire: string, claims: WaitingCapture['claims'], capturedRunCid: string,
          checkpointCapture = true) => {
        waitingCapture = {originals, claims,
          async publish({reserve, fund}) {
            if (!effectRetirementRuntime.clientFundNodeEffectCaptureConstruction(Buffer.byteLength(wire, 'utf8'),
              hostResultStorePolicy.maxObjectBytes, fund)) {
              throw clientOperationError('ClientEffectCheckpointEvidenceUnavailable');
            }
            const store = await (await prepareEffectPrivateEvidence()).effectCapture();
            const owner = prepareEffectCaptureRecordHolding(store, control, control.describeNodeAdmittedRunDefinition(definition),
              {identity: capturedRunCid}, wire, holding => reserve(effectCaptureLocator(holding)));
            let confirmed: EffectCaptureLocator;
            try {confirmed = effectCaptureLocator(await owner.commit());}
            catch (cause) {
              await owner.abort().catch(reportEffectRetirementFailure);
              throw cause;
            }
            if (checkpointCapture && resumedModel !== undefined && typeof config.faultInjection === 'function') {
              await config.faultInjection('effect_checkpoint_capture_persisted', {ref});
            }
            return confirmed;
          },
          source_shares: sourceShares, source_record_bytes: localContractLimits.maxWireBytes};
      };
      const completeDirectEffect: Parameters<InstalledEffectSite['execute']>[0]['completeDirectEffect'] =
        direct === undefined ? undefined : async (stage, prepareDirectDispatch, admitted, continuationWire, retainPayloadReader) => {
          assertCurrent();
          let applyDirect: ReturnType<typeof prepareAuthorizedDirectEffectSet<RunJournalRowDispatch>>;
          try {
            applyDirect = prepareAuthorizedDirectEffectSet<RunJournalRowDispatch>(
              admitted, prepareDirectDispatch, stage.apply.maxFrontierWork, signal);
          } catch (error) {
            if (!isEffectPreparationRefusal(error)) throw error;
            observePreEffectFailure?.();
            return {status: 'failed_without_effect_dispatch'};
          }
          retainEffectCapture(stage.captureWire, admitted.ownedMembers.flatMap(member => member.claims),
            stage.computation.capturedRun.identity, false);
          if (waitingCapture === undefined) throw clientOperationError('OriginalEffectReviewUnavailable');
          const capture = waitingCapture;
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
            clientDirectEffectReceiptDisposition(receipts: object): number;
            clientPrepareNodeDirectEffectPublication(prepared: object, receipts: object, capture: object,
              preview: unknown, request: object, attempt: object, clock: bigint, limits: object,
              maxWorkspace: number, sources: readonly unknown[]): unknown;
          }>;
          const access = {fund_body: fund.body, fund_run: fund.run, fund_nested: fund.nested,
            fund_construction: fund.construction, current: () => {assertCurrent(); return true;}};
          // The response belongs to the acknowledged physical writer even
          // if the sending grant changes while the provider is responding.
          const record = {...access, with_dispatch_original: direct.withDispatchOriginal, current: () => {
            local.publisher.authorityInScope();
            return true;
          }};
          const {publish, ...parts} = capture;
          let reservation: object | undefined;
          const confirmed = await publish({fund: fund.construction, async reserve(locator) {
            reservation = await withCheckpointEvidenceKey(evidence => {
              const storage = {...evidence, fund: fund.construction};
              return checked('claim' in direct
                ? runtime.clientReserveNodeDirectEffectCapture(local.journal.scopedFacts,
                  direct.claim, stage.ledgerPreview, continuationWire, parts, storage, locator,
                  fund.run, fund.nested, assertCurrent)
                : runtime.clientReserveNodeDirectResumedEffectCapture(local.journal.scopedFacts,
                  direct.resumed(), stage.ledgerPreview, continuationWire, parts, storage, locator, access,
                  direct.clock)) as object;
            });
          }});
          if (reservation === undefined) throw clientOperationError('OriginalEffectReviewUnavailable');
          const reserved = reservation;
          const prepared = await withCheckpointEvidenceKey(evidence => checked(
            runtime.clientCommitNodeDirectEffectPrepared(reserved, confirmed,
              {...evidence, fund: fund.construction}, BigInt(localSqliteFormat.ordinaryReservationLimit))) as object);
          if ('resumed' in direct) {
            directHandoffCommitted = true;
            direct.committed();
          }
          const application = runtimeCore(moon).effectApplicationControl;
          const heads = new Map<string, unknown>();
          const physical = bindDirectJournalEffectRowDispatch(moon, prepared, access, record, mockSourceInstallation, entries => {
            for (const entry of entries) heads.set(application.ledgerEntryLocatorCid(entry), entry);
          });
          await applyDirect(physical,
            (members, work) => {
              const claims = members.map(member => member.claims);
              return application.setFrontierFromLedger(stage.ledgerPreview,
                claims.map(rows => rows.map(row => row.scope)),
                claims.map(rows => rows.map(row => row.locator)),
                claims.map(rows => rows.map(row => row.key)),
                claims.map(rows => rows.map(row => row.basis)),
                claims.map(rows => rows.map(row => heads.get(application.logicalItemLocatorCid(row.locator)))),
                claims.map(rows => rows.map(() => false)),
                members.length, claims.reduce((count, rows) => count + rows.length, 0), work);
            });
          const receipts = checked(runtime.clientReadNodeDirectEffectReceipts(prepared, stage.ledgerPreview,
            admitted.ownedMembers.map(member => member.claims), record)) as object;
          const disposition = runtime.clientDirectEffectReceiptDisposition(receipts);
          if (disposition === 1) return {status: 'needs_reconciliation'};
          if (disposition !== 0) {
            queueSourceCaptureRetirement(ref);
            return {status: 'failed_effect_set'};
          }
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
          queueSourceCaptureRetirement(ref);
          return {status: 'published'};
        };
      const execute = (targetReads?: Awaited<ReturnType<typeof effectTargetReadContinuation>>) =>
        effectInstallation!.execute({...facts, ref, signal, moon, control, store: runStore, targetReads,
        beginPhysicalWork, observePreEffectFailure, observeCommitTimeout, retainExecution, managedEffect: managed,
        originalSubmittedIntent: {intent: original.intent, referenceWire: original.referenceWire, assertCurrent},
        assertContinuationCurrent: assertCurrent,
        observeRun: () => observeRun(Object.freeze({...requestIdentity, ref})),
        effectAuthorization(input) {
          let held: Readonly<{review: unknown; continuation: string}> | undefined;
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
              if (runDefinitionCid !== ref.runDefinitionCid) throw clientOperationError('EffectContinuationRunMismatch');
              held = {review, continuation};
              return bytesCid(continuation);
            },
            journalPort: {submitResolution: resolveCheckpoints, async persistCheckpoint(request) {
              if (checkpointSigning === undefined || held === undefined || waitingCapture === undefined) {
                throw clientOperationError('OriginalEffectReviewUnavailable');
              }
              const {review, continuation} = held;
              held = undefined;
              waiting = await persistCheckpoint(request, continuation, review, waitingCapture);
              return waiting;
            }},
          }, input as CheckpointEffectAuthorization) as ReturnType<EffectAuthorization>;
        },
        recordReconciliation() {
          throw clientOperationError('ClientNodeValuesEffectSettlementUnavailable');
        },
        retainEffectCapture,
        completeDirectEffect,
        async readPreparedTableSource(loan, maxBytes, accept) {
          const retained = sourcePayloads.get(loan)?.payload;
          if (retained === undefined || retained.physical.size > BigInt(maxBytes)) {
            throw clientOperationError('HostEffectResultPublicationUnavailable');
          }
          retained.physical.assertCurrent();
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
        async retainEffectDependency({artifact, inputs, localResult, loan, maxBytes}) {
          if (captured === undefined) throw clientOperationError('HostEffectResultPublicationUnavailable');
          assertCurrent();
          const sealed = await captured.dependency({artifact, inputs, localResult,
            stream: loan.stream, receipt: loan.receipt, limits: loan.limits, maxBytes, bindStorage, signal});
          assertCurrent();
          return holdPayload(sealed);
        },
        async retainEffectSource({source, artifact, inputs, memberIndex, loan, maxBytes, shareFromHoldingCid}) {
          if (captured === undefined) throw clientOperationError('HostEffectResultPublicationUnavailable');
          assertCurrent();
          const raw = control.withNodeEffectSourcePayloadOriginals(source, artifact,
            original => original as object & Readonly<{then?: never}>);
          if (shareFromHoldingCid !== undefined) {
            const prior = sourcePayloads.get(loan);
            if (prior?.payload.material !== shareFromHoldingCid) {
              throw clientOperationError('HostEffectResultPublicationUnavailable');
            }
            prior.payload.physical.assertCurrent();
            sourceShares.push({original: prior.source, member_source: raw});
            return;
          }
          const sealed = await captured.source({source, artifact, inputs, memberIndex,
            stream: loan.stream, receipt: loan.receipt, limits: loan.limits,
            maxBytes, maxRecordBytes: localContractLimits.maxWireBytes,
            bindStorage, signal});
          assertCurrent();
          sourcePayloads.set(loan, {payload: sealed, source: raw});
          holdPayload(sealed);
        },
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
          captured = capture;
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
        async openComputation({retainComputationOwner}) {
          if (!acquiredComputation) {
            const setup = openSourceFreeEffectComputation({moon, facts: {prepared, identity, owner}, managedRun: managed.value});
            if (setup === undefined) throw clientOperationError('InstalledEffectProgramUnsupported');
            const plan = sourceFreeEffectPublicationPlanOriginal({...publicationAdmission,
              managedRun: managed.value, sourcePlan: managed.operationPlan, sourceHost: setup});
            return {execution: await runCapturedEffectComputation(setup, {}, signal), checkedHost: setup, publicationPlan: plan};
          }
          const acquired = acquiredEffectPublicationAdmission(publicationAdmission) as EffectComputationInput['acquired'];
          if (resumedModel === undefined) {
            await prepareMockModelInputs(managed.modelSelection as EmbeddedInferSelection | undefined);
          }
          assertCurrent();
          const sourceSelectionPlan = checked(moon.clientProgramInstalledEffectManagedOperationPlan(
            managed.value, prepared, identity));
          const keyedRawStore = privateEvidenceKey === undefined && managed.keyedPreparation === undefined
            ? undefined : await prepareEffectPrivateEvidence();
          const sourceContent = await keyedRawStore?.capturedContent();
          const fixed = resumedModel?.existingModel?.restored?.input;
          const saved = fixed?.snapshot?.sourceContinuation;
          const sourceContinuation = sourceCaptures === undefined ? undefined : acquiredEffectContinuation({
            sourceCaptures, moon, acquired, submission: originalSubmission,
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
          return openAcquiredEffectComputation({moon, owner, acquired, managedRun: managed.value, sourceContinuation,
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
          });
        },
      });
      const target = selectCombinedEffectTarget(facts);
      const targetReads = await combinedEffectTargetReads(target, facts, ref, originalSubmission, signal, assertCurrent,
        input => {
          const {journal, hold} = readCheckpointPort();
          return authority.openTargetRead(input, journal, hold, validUntil);
        }, true, retainedApprovals);
      const result = await execute(targetReads);
      if (result?.status === 'waiting_checkpoint') {
        if (waiting !== undefined) return {...result, checkpoint: waiting};
        if ('checkpoint' in result) return {...result, checkpoint: result.checkpoint as Readonly<{checkpointCid: string}>};
      }
      if (result?.status === 'failed_without_effect_dispatch' || result?.status === 'failed_effect_set' ||
          (resumedModel !== undefined || direct !== undefined) && result?.status === 'needs_reconciliation') return result;
      return undefined;
    }
    async function observeSelectedRun(ref: WireRunRef,
        request: HostRequest<'status' | 'wait'>, settled?: NodeValuesSettledStop, readOnly?: true,
        waiting?: true, effectStop?: OpenedEffect['input']) {
      const facts = Object.freeze({principalId: request.principalId, indexKey: ref, purpose: 'inspect'});
      // The shared status driver checks the internal dispatch receipt against
      // the original Run. The dispatch owner consumes the write without a public reply.
      const recordDispatchStop = (settled !== undefined || effectStop !== undefined) &&
        (mode === 'remote' || checkpointRoute === 'combined-signed');
      let settling = false;
      const checkCurrent = () => {
        if (!settling) request.signal?.throwIfAborted();
        const connected = (settled === undefined && effectStop === undefined
          ? readConnection : hostConnection)({...request, ref});
        return connected && (recordDispatchStop || readAuthorization.runCurrent(facts, facts) === true);
      };
      let admitted = false;
      // Status refreshes the live grant at its async and
      // external boundaries. Work inside that synchronous loan uses its grant.
      const authorized = () => {
        if (!settling) request.signal?.throwIfAborted();
        return admitted;
      };
      const authorize = async () => {
        const allowed = recordDispatchStop || await readAuthorization.run(facts, facts);
        return admitted = allowed === true && checkCurrent();
      };
      const construction = (peak: bigint): boolean => {
        if (peak < 0n || peak > 2147483647n) return false;
        workspace.construction(request, Number(peak));
        return true;
      };
      const constructionWords = (low: number, high: number) =>
        construction(journalNonnegativeI64([low, high]));
      const fund = bindNodeJournalReadFunding(workspace, request);
      const physicalReaders: ReturnType<typeof local.publisher.preparePayloadReader>[] = [];
      const physicalCurrent: (() => undefined)[] = [];
      const cleanup = Object.freeze({status: () => ({pending: physicalReaders.some(child => child.status().pending)}),
        async retry() {
          for (const child of physicalReaders.slice().reverse()) await child.close();
          return cleanup.status();
        }});
      let releaseStarted = false;
      let failure: unknown;
      const release = async () => {
        releaseStarted = true;
        try {await cleanup.retry();}
        finally {
          if (cleanup.status().pending) throw Object.assign(clientOperationError('ResultReadCleanupPending', failure),
            {cleanupPending: true, cleanupHandle: cleanup});
          physicalReaders.length = 0;
          physicalCurrent.length = 0;
          workspace.metadataFinish(request);
        }
      };
      try {
        return await readRunState({ref, current: authorized, fund, settled, effectStop, readOnly,
          observeSelectedRows: settled === undefined && observation?.canMeasureRows() ? returnedRows => {
            observation.diagnostic('selected_rows_observed', {
              ref, selection: 'run-definition', rowKind: 'run',
              returnedRows, coverage: 'selected-returned',
            });
          } : undefined,
          commonStatus: {signal: request.signal, release,
            fund: (_retained, working) => construction(working),
            settle(issued) {
              if (issued && !(admitted = checkCurrent())) throw new RunObservationRefusal('denied');
              settling = issued;
            }, confirm() {
              if (!(admitted = checkCurrent())) throw new RunObservationRefusal('denied');
            }},
          authorize,
          observe(savedOriginal, retainedState, sample, stopped) {
            releaseStarted = false;
            if (!(admitted = checkCurrent())) {
              throw new RunObservationRefusal('denied');
            }
            const at = settled === undefined ? new Date(Number(sample)).toISOString() : now();
            const observation = publication.withStoredPublicationObservation(ref, authorized, fund,
              (owner, view, _index, read, current, saved) => {
                const value = checked(moon.clientObserveNodeValuesRunAvailability(saved, owner, view,
                  at, maxResults, read,
                  (words: readonly number[]) => constructionWords(words[2], words[3]),
                  (directory: string, name: string, words: readonly number[]) => {
                    if (words.length !== 10 || current() !== true) return false;
                    const child = local.publisher.preparePayloadReader(() => {
                      if (authorized() !== true) throw new RunObservationRefusal('denied');
                      return undefined;
                    }, settled === undefined ? true : undefined);
                    physicalReaders.push(child);
                    const word = (index: number) => [words[index], words[index + 1]] as const;
                    try {
                      const opened = child.observeGeneration({
                        directory: {name: directory, device: decodeJournalWord64(...word(0), 'u64'),
                          inode: decodeJournalWord64(...word(2), 'u64')},
                        file: {name, device: decodeJournalWord64(...word(4), 'u64'),
                          inode: decodeJournalWord64(...word(6), 'u64'), bytes: journalNonnegativeI64(word(8))},
                      }, hostResultStorePolicy.maxObjectBytes, request.signal);
                      physicalCurrent.push(opened.assertCurrent);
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
            if (observation.stored.kind !== 'found') {
              if (settled?.publicationCommitted) throw new RunObservationRefusal('changed');
              if (retainedState?.kind === 'retained') {
                return Object.freeze({wire: retainedState.wire, withCurrent: observation.withCurrent});
              }
              if (retainedState !== undefined) {
                return Object.freeze({issue: retainedState.kind, withCurrent: observation.withCurrent});
              }
              if (waiting && scopeRuntime.clientNodeWaitSourceUnavailable(savedOriginal, local.policy.original,
                sourceProfile !== undefined, dispatch.live(ref) || pendingModelResumes.has(ref.runDefinitionCid))) {
                throw clientOperationError('ClientOperationUnavailable',
                  clientOperationError('RunStateObservationUnavailable'));
              }
              const stop = settled === undefined ? undefined : {
                failure_observed: settled.causes.failureObserved,
                unresolved_model_calls: settled.causes.unresolvedModelCalls,
                prework_cancellation: settled.preworkCancellation,
              };
              const wire = checked(moon.clientObserveNodeUnpublishedRunState(savedOriginal, at,
                dispatch.live(ref) || dispatch.credentialRefusalPending(ref), stopped, stop,
                stopped === undefined ? undefined : dispatch.failureMessage(ref),
                dispatch.acceptedForObservation(ref)));
              if (typeof wire !== 'string') throw clientOperationError('RunStateObservationUnavailable');
              return Object.freeze({wire, withCurrent: observation.withCurrent});
            }
            const found = observation.stored.value;
            return Object.freeze({...found,
              withCurrent: <Value extends SynchronousRuntimeData>(use: () => Value) =>
                observation.withCurrent(() => {
                  physicalCurrent.forEach(requireCurrent => requireCurrent());
                  return use();
                })});
          }});
      } catch (cause) {failure = cause; throw cause;}
      finally {
        if (!releaseStarted) await release();
      }
    }
    async function observeRun(request: HostRequest<'status' | 'wait'>, settled?: NodeValuesSettledStop, readOnly?: true,
        waiting?: true, effectStop?: OpenedEffect['input']) {
      request.signal?.throwIfAborted();
      workspace.begin(request);
      let failure: unknown;
      try {
        const result = await observeSelectedRun(request.ref, request, settled, readOnly, waiting, effectStop);
        if (observation !== undefined && result.control !== undefined) {
          observeInstalledRunFact(moon, observation, request.ref, {outcome: result.status,
            revision: result.control.revision, physicalCloseConfirmed: result.control.physical_stop === 'confirmed'});
        }
        return result;
      }
      catch (cause) {
        failure = cause;
        if (mode === 'local' && settled === undefined && cause instanceof Error &&
            'code' in cause && cause.code === 'RunStateAccessDenied') {
          throw clientOperationError('ClientConnectionDenied', cause);
        }
        throw cause;
      }
      finally {workspace.close(request, failure);}
    }
    const readSaved = bindJournalSavedRunRead(moon);
    const combinedHistory = {
      authorize(request) {
        const facts = Object.freeze({principalId: request.principalId, indexKey: request.ref, purpose: 'inspect'});
        return hostConnection(request) && readAuthorization.runImmediate(facts, undefined) === true &&
          hostConnection(request);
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
    const reopeningCombinedDebug = new Set<string>();
    type CombinedResume = Parameters<Parameters<typeof installClientRunResume>[0]['resumeOriginal']>;
    async function resumeCombinedDebug(ref: CombinedResume[0], actor: CombinedResume[1], wire: CombinedResume[2]) {
      const key = ref.runDefinitionCid;
      if (reopeningCombinedDebug.has(key)) throw clientOperationError('ClientRunDebugEntryRevisionConflict');
      if (dispatch.live(ref)) return dispatch.resumeDebugTask(ref, actor, wire);
      reopeningCombinedDebug.add(key);
      try {
        return await withSubmissionWork({
          principalId: actor.principalId, connection: actor.connection, ref, signal: actor.signal,
        }, async request => {
          const work = requireSubmissionWork(request);
          const journal = bindCombinedDebugJournal(moon, local.journal, readSaved, () => work.fund);
          const cold = journal.readColdEntry(ref, actor.authorize);
          const entryStep = cold.park.entryStep;
          if (entryStep === undefined) throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
          const intentWire = moon.clientSubmittedIntentWire(cold.intent);
          const metadataBytes = Buffer.byteLength(intentWire) + Buffer.byteLength(cold.referenceWire);
          workspace.metadata(request, metadataBytes);
          type Submission = NodeValuesSourceSubmissionOriginal['request'];
          const retainedInput = JSON.parse(intentWire) as Pick<Submission, 'kind' | 'input' | 'parameters' | 'executionProfile'>;
          const base = {...retainedInput, requestId: cold.requestId, principalId: actor.principalId, connection: actor.connection,
            submissionRef: JSON.parse(cold.referenceWire) as Submission['submissionRef'],
            intentCid: moon.clientSubmittedIntentCid(cold.intent), signal: actor.signal};
          let input: RequestInputRetention | undefined;
          const ownedCurrent = () => hostConnection({...base, ref}) &&
            readAuthorization.resumeImmediate({principalId: actor.principalId, indexKey: ref}) === true &&
            readAuthorization.runImmediate({principalId: actor.principalId, indexKey: ref, purpose: 'inspect'}) === true;
          const assertCurrent = (): true => {
            if (!actor.authorize() || !ownedCurrent()) throw clientOperationError('ClientRunDebugEntryDenied');
            return true;
          };
          try {
            input = preparation.retainEffectRequestInput(moon, base, cold.intent, undefined);
            const prepared = await prepareSubmit(base);
            assertCurrent();
            prepareSubmit.assertSubmittedIntent(prepared, cold.intent);
            if (!supportsDebugEntry(prepared)) {
              throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
            }
            retainRestoredSourceFreeRequest(prepared, cold.requestId, cold.identity);
            const custody = localPreparationCustody.attach(base, localPreparationCustody.adopt(prepared, base));
            if (custody.preparedProgram !== prepared) throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
            const owned = custody as typeof base & {preparedProgram: typeof prepared};
            preparation.bindSourceRequest(owned, prepared);
            bindSubmissionRequest(request, owned);
            const reached = Promise.withResolvers<void>();
            await submit.resumeRetainedRun({journal: local.journal, request: owned, intent: cold.intent,
              namespaceId: ref.namespaceId, authorityScopeCid: ref.authorityScopeCid,
              referenceWire: cold.referenceWire, observedAt: local.journal.observeSubmissionEpoch(),
              current: ownedCurrent, fundBody: bytes => work.fund.body(journalNonnegativeI64(bytes)),
              fundSubmission: work.fund.submission, fundRun: work.fund.run, fundEncode: work.fund.nested,
              retainedRead: work.retainedRead, maxRecords: local.journal.submissionLimits.maxRecords,
            }, ref, {saved: cold.saved, definitionWire: cold.definitionWire, valuesRetention: cold.valuesRetention,
              debug: {profile: sourceFreeDebugProfile, entry: {
                park: {...cold.park, entryStep}, assertCurrent, ready: reached.resolve,
              }}});
            await Promise.race([reached.promise, Promise.resolve(dispatch.operation(ref)).then(() => {
              throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
            })]);
            input.finish('returned');
            input = undefined;
            assertCurrent();
            return dispatch.resumeDebugTask(ref, actor, wire);
          } catch (cause) {
            const retainedInput = input;
            if (retainedInput === undefined) throw cause;
            throw retainInstalledHostRuntimeFailure(cause, () => retainedInput.finish('failed'));
          }
        });
      } finally {
        reopeningCombinedDebug.delete(key);
      }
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
      return withSubmissionWork(request, async owned => {
        const found = await submission.lookupRequest(owned);
        if (found.kind === 'not_found' || found.kind === 'held') return {state: 'not_started'};
        if (found.kind !== 'found') throw clientOperationError('AcquisitionInspectionDenied');
        const {ref} = found;
        const {fund} = requireSubmissionWork(owned);
        const checkCurrent = () => {
          current();
          local.publisher.authorityInScope();
          return hostConnection({...owned, ref});
        };
        const started = local.journal.scopedFacts.read(rows => local.journal.withPublisherInstallation(moon, (_, policy) => {
          if (policy === undefined) throw clientOperationError('AcquisitionInspectionDenied');
          const {original: saved} = readSaved(ref, rows, checkCurrent, fund, policy);
          return inspectNodeSourcePhysicalStart(moon, saved, rows, words => fund.body(journalNonnegativeI64(words)),
            fund.nested, checkCurrent);
        }));
        if (!started) return {state: 'not_started'};
        const state = await observeRun({...owned, ref});
        const availability = Object.values(state.result_availability);
        return state.status === 'succeeded' && availability.length !== 0 && availability.every(result => result.state === 'available')
          ? {state: 'completed_retained', ref, resultNames: Object.keys(state.result_availability)}
          : {state: 'started_unknown', ref};
      });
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
          const original = runtimeUnboxedReferenceOption(checked(moon.clientJournalSavedRunMetadata(saved, undefined)));
          if (original === undefined) return undefined;
          const definitionWire = runtimeField(original, 0) as string;
          const programDefinitionCid = runtimeField(original, 1) as string;
          const plan = runtimeUnboxedReferenceOption(runtimeField(original, 4));
          return {definitionWire, programDefinitionCid, ...(plan === undefined ? {} : {
            compiledPlanWire: runtimeField(plan, 0) as string, planViewWire: runtimeField(plan, 1) as string,
          })};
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
            bindNodeJournalReadFunding(workspace, request), policy, evidence, context);
          return original === undefined ? undefined : {original, evidence};
        }));
      return installClientRunExplanation({context, readWorkspace: workspace, authorize: readConnection,
        authorizeEgress: (_request, operation) => readAuthorization.run(operation, operation),
        authorizeCurrent: (_request, operation) => readAuthorization.runCurrent(operation, operation),
        probeOriginal(ref, request) {
          const selected = select(ref, request);
          if (selected === undefined) return undefined;
          const {definitionWire, compiledPlanWire = '', planViewWire = '', factsWire = '', contextWire = '',
            invocationTemplateWire = ''} = selected.original;
          const contextBytes = Buffer.byteLength(contextWire), invocationTemplateBytes = Buffer.byteLength(invocationTemplateWire);
          return {...selected, storedBytes: (contextBytes > 0 ? 206 : 142) + Buffer.byteLength(definitionWire) +
            Buffer.byteLength(compiledPlanWire) + Buffer.byteLength(planViewWire) + Buffer.byteLength(factsWire) +
            contextBytes + invocationTemplateBytes, contextBytes, invocationTemplateBytes};
        },
        lookupOriginal: (_ref, {original}) => original,
        recheckOriginal(ref, extent, request) {
          const same = local.journal.scopedFacts.read(rows => moon.clientNodeJournalPointsMatch(rows.recordLoan(), extent.evidence));
          return same ? extent.original : select(ref, request)?.original;
        },
      });
    }
    const savedEffectObservations = bindSavedEffectObservations(moon);
    const savedOwnerCursorCodec = selectOwnerCursorCodec();
    type MetadataRequest = HostRequest<'inspect-run' | 'owner-observations'>;
    async function withRunMetadata<Value>(request: MetadataRequest, use: (original: Readonly<{
      authorize(): Promise<boolean>;
      current(): boolean;
      read(selection?: 'plan'): Readonly<{definitionWire: string; programDefinitionCid: string; prepared: string; authorization: string;
        hasDebugPark: boolean;
        logicalPlanOriginal?: Readonly<{compiledPlanWire: string; planViewWire: string}>}>;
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
      const load = (selection?: 'plan') => loadSaved((saved, bindRecords) => {
        const raw = runtimeUnboxedReferenceOption(checked(moon.clientJournalSavedRunMetadata(
          saved.original, selection === 'plan' ? bindRecords() : undefined)));
        if (raw === undefined) throw clientOperationError('ClientOperationUnavailable');
        const definitionWire = runtimeField(raw, 0), programDefinitionCid = runtimeField(raw, 1);
        const prepared = runtimeField(raw, 2), authorization = runtimeField(raw, 3);
        const hasDebugPark = runtimeField(raw, 5);
        if (typeof definitionWire !== 'string' || typeof programDefinitionCid !== 'string' ||
            typeof prepared !== 'string' || typeof authorization !== 'string' || typeof hasDebugPark !== 'boolean') {
          throw clientOperationError('ClientOperationUnavailable');
        }
        const plan = runtimeUnboxedReferenceOption(runtimeField(raw, 4));
        const compiledPlanWire = plan === undefined ? undefined : runtimeField(plan, 0);
        const planViewWire = plan === undefined ? undefined : runtimeField(plan, 1);
        if (plan !== undefined && (typeof compiledPlanWire !== 'string' || typeof planViewWire !== 'string')) {
          throw clientOperationError('ClientOperationUnavailable');
        }
        return Object.freeze({definitionWire, programDefinitionCid, prepared, authorization, hasDebugPark,
          ...(typeof compiledPlanWire === 'string' && typeof planViewWire === 'string' ? {
            logicalPlanOriginal: Object.freeze({compiledPlanWire, planViewWire}),
          } : {})});
      });
      function authorizedCurrent() {
        signal?.throwIfAborted();
        return readConnection(request) && readAuthorization.runCurrent(facts, facts) === true;
      }
      function current() {
        return authorizedCurrent() && (original === undefined || local.journal.facts.read(rows =>
          moon.clientNodeJournalPointsMatch(rows.recordLoan(), evidence)));
      }
      const authorize = async () => readConnection(request) && await readAuthorization.run(facts, facts) === true && current();
      const effectSources = (maxWireBytes: number): ReturnType<typeof savedEffectObservations> => {
        if (installedEffect === undefined && injectedEffectRecovery === undefined) return [];
        try {
          return loadSaved(saved => savedEffectObservations(saved.original, maxWireBytes, authorize,
            savedOwnerCursorCodec !== undefined));
        } catch {
          signal?.throwIfAborted();
          return [{kind: 'problem', ownerKind: 'effect', problem: 'acquisition_failed', authorize}];
        }
      };
      const observe = installClientOwnerObservations({control: ownerObservationControl, authorizeRun: authorize,
        codec: savedOwnerCursorCodec,
        maxEntries: 1000, maxWireBytes: 65536,
        sourcesFor: ({maxWireBytes}) => [{owner: {kind: 'run', scopeCid: ref.authorityScopeCid, streamCid: ref.runDefinitionCid},
          history: 'not_provided', authorize,
          async readSnapshot() {
            const state = await observeRun(Object.freeze({principalId, connection, ref, signal}), undefined, true);
            return {value: state};
          }}, ...effectSources(maxWireBytes ?? 65536)]});
      let original: ReturnType<typeof load> | undefined;
      workspace.begin(request);
      let failure: unknown;
      try {
        return await use({authorize, current, observe,
          read(selection) {
            if (!current()) throw clientOperationError('RunObservationAccessDenied');
            return original ??= load(selection);
          },
          inspectPark() {
            if (!current()) throw clientOperationError('RunObservationAccessDenied');
            const canResume = combinedDebugEnabled && authorizeCombinedDebugResume(request);
            const liveTask = canResume && dispatch.live(ref) && dispatch.observeDebugInspect(ref,
              {...request, authorize: authorizedCurrent}, () => authorizeCombinedDebugResume(request))?.resumeAvailable === true;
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
                authorizedCurrent, fund.nested, canResume, liveTask);
              return runtimeUnboxedReferenceOption(checked(read)) as string | undefined;
            }));
          },
        });
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    }
    const catalogReconciliations = new Map<string, Promise<void>>();
    const catalogProviderInstalled = installedTableCatalogObservation(installedEffect) !== undefined ||
      installedEffect?.effects?.some(provider => installedTableCatalogObservation(provider) !== undefined) === true;
    const catalogSelection = moon as typeof moon & Readonly<{
      clientSelectNodeCatalogEffect(original: unknown): unknown;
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
          const catalog = catalogProviderInstalled && selected === 'recorded_effect'
            ? runtimeUnboxedReferenceOption(checked(catalogSelection.clientSelectNodeCatalogEffect(original))) as object | undefined : undefined;
          return {action: selected, original, catalog} as const;
        }));
        action = selected.action;
        if (selected.catalog !== undefined) {
          const key = request.ref.runDefinitionCid;
          const prior = catalogReconciliations.get(key);
          if (prior !== undefined) await prior;
          else {
            const reconcile = reconcileCatalogEffect(request, selected.catalog, fund, authorized);
            catalogReconciliations.set(key, reconcile);
            resumeOperations.retain(reconcile);
            try { await reconcile; }
            finally { catalogReconciliations.delete(key); }
          }
        } else if (observed.status === 'needs_reconciliation') {
          const runtime = moon as typeof moon & Readonly<{
            clientSelectNodeDirectEffectCapture(journal: typeof local.journal.scopedFacts,
              saved: object, access: object): unknown;
            clientObserveNodeDirectEffect(journal: typeof local.journal.scopedFacts,
              selected: object, storage: object, preview: unknown, access: object): unknown;
          }>;
          const currentAccess = {current: authorized, fund_body: fund.body, fund_run: fund.run,
            fund_nested: fund.nested, fund_construction: fund.construction};
          const direct = runtimeUnboxedReferenceOption(checked(runtime.clientSelectNodeDirectEffectCapture(
            local.journal.scopedFacts, selected.original, currentAccess))) as Readonly<{
              definition: unknown; request: unknown; locator: EffectCaptureLocator;
            }> | undefined;
          if (direct !== undefined) {
            const assertCurrent = (): undefined => {
              if (!authorized()) throw clientOperationError('RunStateAccessDenied');
              local.publisher.authorityInScope();
            };
            await withRetainedEffectCapture(direct, assertCurrent, ({admitted, sources}) =>
              withCheckpointEvidenceKey(evidence => control.withNodeEffectRecoveryOriginals(admitted,
                sources.map(source => source.source), preview => {
                  checked(runtime.clientObserveNodeDirectEffect(local.journal.scopedFacts, direct,
                    {...evidence, fund: fund.construction}, preview, currentAccess));
                  return undefined;
                })));
          }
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
      // Re-observe committed facts, including any recorded Effect outcome.
      // An unknown Effect has no continuation or send authority here.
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
    type TargetApproval = Readonly<{view: Readonly<{
      checkpoint_cid: string; scope_cid: string; unit_id: string; approved: boolean}>;
      continuation: string}>;
    const targetResumeRuntime = moon as typeof moon & Readonly<{
      clientReadNodeTargetApproval(journal: typeof local.journal.scopedFacts, scope: EffectResumeTarget['scope'],
        runId: string, runDefinitionCid: string, index: number,
        binding: TargetResumeBinding, at: string, access: TargetResumeAccess, evidence: object): unknown;
      clientNodeTargetApprovalCurrent(journal: typeof local.journal.scopedFacts, retained: TargetApproval,
        at: string, current: TargetResumeAccess['current']): unknown;
      clientOpenNodeTargetReadResume(journal: typeof local.journal.scopedFacts, target: EffectResumeTarget,
        claimant: string, leaseMs: bigint, binding: TargetResumeBinding, access: TargetResumeAccess,
        submission: ReturnType<typeof bindNodeJournalReadFunding>['submission'], evidence: object, clock: () => bigint): unknown;
      clientNodeTargetReadResumeCurrent(rows: ResumeLoan, opened: OpenedTarget,
        access: TargetResumeAccess, clock: () => bigint): unknown;
      clientRecordStoppedNodeTargetReadResume(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        access: TargetResumeAccess & Readonly<{fund_submission: ReturnType<typeof bindNodeJournalReadFunding>['submission']}>,
        clock: () => bigint): unknown;
      clientBindNodeTargetEffectCapture(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        restored: object, selected: ReturnType<typeof submit.selectPublicationBinding>, installed: object,
        access: TargetResumeAccess, clock: () => bigint): unknown;
      clientNodeTargetResumeSubmission(opened: OpenedTarget): unknown;
      clientNodeSourceReadApproval(opened: OpenedTarget): unknown;
      clientEnterNodeSourceRead(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        access: TargetResumeAccess, clock: () => bigint): unknown;
      clientRenewNodeSourceRead(journal: typeof local.journal.scopedFacts, opened: OpenedTarget,
        access: TargetResumeAccess, clock: () => bigint, leaseMs: bigint): unknown;
      clientSelectNodeSourceApproval(journal: typeof local.journal.scopedFacts, scope: EffectResumeTarget['scope'],
        runId: string, definitionCid: string, checkpointCid: string, scopeCid: string,
        binding: TargetResumeBinding, access: TargetResumeAccess, clock: () => bigint): object | undefined;
      clientNodeRetainedSourceApprovalCurrent(rows: ResumeLoan, selected: object,
        current: TargetResumeAccess['current'], clock: () => bigint): boolean;
      clientNodeActiveSourceApprovalCurrent(rows: ResumeLoan, opened: OpenedTarget,
        checkpointCid: string, scopeCid: string, access: TargetResumeAccess, clock: () => bigint): boolean;
      clientNodeCapturedTargetSubmission(opened: OpenedEffect, observed: string | undefined): unknown;
    }>;
    function retainedSourceApproval(runId: string, ref: WireRunRef, scope: EffectResumeTarget['scope'], binding: TargetResumeBinding,
        access: TargetResumeAccess, clock: () => bigint,
        active?: () => OpenedTarget): NonNullable<SourceContinuationOptions['sourceApprovalCurrent']> {
      const journal = local.journal.scopedFacts;
      const retained = new Map<string, Readonly<{scopeCid: string; original: object}>>();
      return (checkpointCid, scopeCid) => {
        const opened = active?.();
        if (opened !== undefined && withResumeRead(rows =>
          targetResumeRuntime.clientNodeActiveSourceApprovalCurrent(rows, opened,
            checkpointCid, scopeCid, access, clock))) return true;
        let selected = retained.get(checkpointCid);
        if (selected === undefined) {
          const original = targetResumeRuntime.clientSelectNodeSourceApproval(
            journal, scope, runId, ref.runDefinitionCid, checkpointCid, scopeCid, binding, access, clock);
          if (original === undefined) return false;
          retained.set(checkpointCid, selected = {scopeCid, original});
        }
        const {original, scopeCid: originalScope} = selected;
        return originalScope === scopeCid && withResumeRead(rows =>
          targetResumeRuntime.clientNodeRetainedSourceApprovalCurrent(rows, original, access.current, clock));
      };
    }
    function retainedTargetApprovals(target: EffectResumeTarget, binding: TargetResumeBinding,
        access: TargetResumeAccess): NonNullable<TargetReadOptions['retainedApprovals']> {
      const journal = local.journal.scopedFacts;
      const retained = new Map<string, TargetApproval>();
      return {
        records: (runId, indices) => withCheckpointEvidenceKey(evidence => {
          const records = [];
          for (const index of indices) {
            const approval = runtimeUnboxedReferenceOption(checked(targetResumeRuntime.clientReadNodeTargetApproval(
              journal, target.scope, runId, target.run_definition_cid, index,
              binding, now(), access, {...evidence, fund: access.fund_construction}))) as TargetApproval | undefined;
            if (approval === undefined) continue;
            retained.set(approval.view.checkpoint_cid, approval);
            records.push({view: approval.view, continuation: JSON.parse(approval.continuation)});
          }
          return records;
        }),
        current(checkpointCid) {
          const approval = retained.get(checkpointCid);
          if (approval === undefined) throw clientOperationError('EffectTargetBindingChanged');
          const issue = targetResumeRuntime.clientNodeTargetApprovalCurrent(journal, approval, now(), access.current);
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
    const pendingModelResumes = new Map<string, Promise<void>>();
    const effectClaimant = randomUUID();
    type ResumePhysical = Parameters<Parameters<typeof dispatch.track>[1]['run']>[0];
    async function resumeApprovedTargetRead(target: EffectResumeTarget, ref: WireRunRef, connection: WireConnection,
        physical: ResumePhysical) {
      if (authorization == null || checkpointSigning === undefined || checkpointLimits === undefined) return;
      const config = authorization, limits = checkpointLimits, {signal} = physical;
      const work: HostRequest<'wait'> = {ref, signal, connection, principalId: local.principal, until: null, since: null};
      workspace.begin(work);
      let failure: unknown, retained = false, released = false;
      let renewal: ReturnType<typeof setInterval> | undefined;
      const stopRenewing = () => clearInterval(renewal);
      const release = () => {
        if (released) return;
        released = true;
        workspace.close(work, failure);
      };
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
          let renewalFailure: unknown, captureCut = false;
          const assertCurrent = () => {
            if (renewalFailure !== undefined) throw renewalFailure;
            const issue = withResumeRead(rows =>
              targetResumeRuntime.clientNodeTargetReadResumeCurrent(rows, opened, access, clock));
            if (runtimeIsBoxedSome(issue)) throw runtimeField(issue, 0);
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
          if (opened.kind === 'source') {
            renewal = setInterval(() => {
              if (captureCut) return;
              try {renewSource();}
              catch (cause) {renewalFailure = cause; stopRenewing();}
            }, Math.max(1, Math.min(1000, Math.floor(limits.leaseMs / 3))));
            renewal.unref();
          }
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
              current: currentRun, fundBody: body, fundRun: run}, assertScope, undefined, {write: {current: () => opened, clock}});
            sourceCaptures = {...captures, async retainComputationSource(...args) {
              renewSource();
              captureCut = true;
              try {return await captures.retainComputationSource(...args);}
              finally {captureCut = false;}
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
          let commitTimedOut = false;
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
              observeCommitTimeout() {commitTimedOut = true;},
              retainExecution(owner) {
                const execution = {...owner, async cleanup() {
                  const result = await owner.cleanup();
                  if (owner.cleanupPending() === false) release();
                  return result;
                }};
                physical.retainExecution(execution, receipt => {
                  if (!matchesSettledDispatchExecution(receipt, execution)) {
                    throw clientOperationError('ClientRunStopCleanupOriginalUnavailable');
                  }
                  const stopped = {ref, principalId: local.principal, connection};
                  if (!commitTimedOut) return observeRun(stopped);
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
                    checked(targetResumeRuntime.clientRecordStoppedNodeTargetReadResume(journal, opened,
                      {current, fund_body: fund.body, fund_run: fund.run, fund_nested: fund.nested,
                        fund_construction: fund.construction, fund_submission: fund.submission}, clock));
                    return Promise.resolve();
                  } catch (cause) {failure = cause; throw cause;}
                  finally {workspace.close(stopped, failure);}
                });
                retained = true;
              }}});
        });
      } catch (cause) {failure = cause; throw cause;}
      finally {stopRenewing(); if (!retained) release();}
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
    async function reconcileCatalogEffect(request: HostRequest<'reconcile'>,
        selection: object, fund: ReturnType<typeof bindNodeJournalReadFunding>,
        authorized: () => boolean) {
      type Observe = NonNullable<ReturnType<typeof installedTableCatalogObservation>>;
      type Original = Readonly<{original: EffectResumeOriginal; continuation: string; capture: EffectCaptureLocator}>;
      type PublicationInputs = Readonly<{request: Parameters<typeof control.issuePublicationRequest>[2];
        attempt: Parameters<typeof control.issuePublicationAttempt>[2]}>;
      type CatalogRuntime = Readonly<{
        clientOpenNodeCatalogEffectOriginal(journal: typeof local.journal.scopedFacts, original: unknown,
          namespace: string, scope: string, authority: string, device: bigint, inode: bigint,
          services: typeof access, submission: typeof fund.submission, evidence: object): unknown;
        clientReadNodeCatalogEffectSourceGenerations(journal: typeof local.journal.scopedFacts, opened: object,
          sources: readonly unknown[], authority: string, maxBytes: number, services: typeof access): unknown;
        clientReadNodeCatalogEffectReceipts(journal: typeof local.journal.scopedFacts, opened: object,
          preview: unknown, members: readonly unknown[], services: typeof access): unknown;
        clientCloseNodeCatalogEffectUnpublished(journal: typeof local.journal.scopedFacts, opened: object,
          receipts: object, services: typeof access, clock: () => bigint): unknown;
        clientNodeCatalogEffectCanPublish(receipts: object): boolean;
        clientPrepareNodeCatalogEffectPublication(opened: object, receipts: object, capture: object,
          preview: unknown, request: object, attempt: object, clock: bigint, limits: object,
          maxWorkspace: number, sources: readonly unknown[]): unknown;
      }>;
      const runtime = moon as unknown as CatalogRuntime;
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
      const opened = await withCheckpointEvidenceKey(evidence => runtimeUnboxedReferenceOption(checked(
        runtime.clientOpenNodeCatalogEffectOriginal(journal, selection, ref.namespaceId, ref.authorityScopeCid,
          authorityCid, device, inode, access, fund.submission,
          {...evidence, fund: fund.construction}))) as Original | undefined);
      if (opened === undefined) return;
      const restored = await restoreApprovedEffect(opened.original, assertCurrent, signal);
      return withRetainedEffectCapture({
        definition: opened.original.definition, request: opened.original.request, locator: opened.capture,
      }, assertCurrent, async retained => {
        const {admitted, sources, connectorRecovery} = retained;
        const continuation = JSON.parse(opened.continuation) as SavedEffectContinuation &
          Readonly<{provider: PublicationInputs}>;
        const identity = opened.original.request;
        const recovered = {...restored, requestIdentity: identity, requestScope: moon.clientRequestLogicalScope(identity),
          computation: {preview: admitted.preview, invocation: admitted.invocation,
            computation: {capturedRun: admitted.capturedRun, manifest: admitted.manifest,
              computationReceipt: admitted.computationReceipt}, effectSources: sources, connectorRecovery}};
        const restoredSelection = {moon, control, store: local.publisher.view, continuation, recovered, signal};
        const provider = recoveredInstalledEffect(restoredSelection as unknown as Parameters<typeof recoveredInstalledEffect>[0]);
        const observeCatalog = installedTableCatalogObservation(provider);
        if (observeCatalog === undefined) throw clientOperationError('InstalledTableInstallationChanged');
        const catalogObservation = bindRunJournalCatalogEffect(moon, journal, opened, access);
        let reader: ReturnType<typeof local.publisher.preparePayloadReader> | undefined;
        const prepareReader = () => reader ??= local.publisher.preparePayloadReader(assertCurrent);
        const tableRecovery = restoreTableSources(retained, () =>
          control.withNodeEffectRecoveryOriginals(admitted, sources.map(({source}) => source),
            (_preview, _capture, originals) => checked(runtime.clientReadNodeCatalogEffectSourceGenerations(
              journal, opened, originals, authorityCid, localContractLimits.maxWireBytes, access)) as readonly EffectSourceGeneration[]),
          prepareReader, assertCurrent, signal);
        type Cleanup = Readonly<{release(): unknown; retry(): unknown; status(): Readonly<{pending: boolean}>}>;
        const cleanups: {prepared: Cleanup}[] = [];
        const tableSelection = restoredSelection as unknown as Omit<Parameters<Observe>[0],
          'catalogObservation' | 'tableRecovery' | 'retainRecoveryOwner'>;
        let failed = false, cause: unknown;
        try {
          const facts = await observeCatalog({...tableSelection, catalogObservation, tableRecovery,
            retainRecoveryOwner(owner) {
              cleanups.push({prepared: {release: owner.cleanup, retry: owner.cleanup,
                status: () => ({pending: owner.cleanupPending()})}});
            }});
          const current = catalogObservation.current();
          const receipts = checked(runtime.clientReadNodeCatalogEffectReceipts(journal, current, facts.preview,
            facts.members.map(member => member.claims), access)) as object;
          const status = runtimeUnboxedReferenceOption(checked(runtime.clientCloseNodeCatalogEffectUnpublished(
            journal, current, receipts, access, clock)));
          if (status !== undefined || !runtime.clientNodeCatalogEffectCanPublish(receipts)) return;
          const publicationRequest = control.issuePublicationRequest(restored.runDefinition, admitted.definitions,
            continuation.provider.request, localContractLimits);
          const attempt = control.issuePublicationAttempt(publicationRequest, restored.runDefinition,
            continuation.provider.attempt, localContractLimits);
          const draft = control.withNodeEffectRecoveryOriginals(admitted, sources.map(({source}) => source), (preview, capture, originals) =>
            control.withNodeValuesPublisherOriginals(publicationRequest, attempt, undefined, (request, attempt) =>
              checked(runtime.clientPrepareNodeCatalogEffectPublication(current, receipts, capture, preview, request,
                attempt, clock(), {wire_bytes: localContractLimits.maxWireBytes, nodes: localContractLimits.maxNodes,
                  depth: localContractLimits.maxDepth}, localContractLimits.maxNodes, originals)) as object & Readonly<{then?: never}>));
          publication.commitCatalogEffect(draft, current, receipts, retained.resultSchemas.map(value => value.wire),
            ({binding, row, physical: original}) => {
              const opened = prepareReader().observeGeneration({directory: {...original.directory, name: original.directory_name},
                file: {...original.file, name: original.file_name, bytes: original.file.size}},
              hostResultStorePolicy.maxObjectBytes, signal);
              return {binding, point: {namespace: 'publication_payload', key: row.key}, row,
                physical: {size: original.file.size, assertCurrent: opened.assertCurrent}};
            }, clock, localContractLimits, {journal: access, fund_construction: fund.construction,
              principal: local.principal, connection: local.connection});
        } catch (error) {
          failed = true;
          cause = error;
        } finally {
          const reading = reader;
          if (reading !== undefined) cleanups.push({prepared: {
            release: reading.close, retry: reading.close, status: reading.status,
          }});
          if (!failed) {
            try {
              for (const {prepared} of cleanups) {
                await prepared.release();
                if (prepared.status().pending) throw clientOperationError('PublicationStoreCleanupPending');
              }
            } catch (error) {
              failed = true;
              cause = error;
            }
          }
          if (failed) await releasePreparedResults(cleanups, cause, control);
        }
      });
    }
    async function resumeApprovedEffect(target: EffectResumeTarget, ref: WireRunRef, connection: WireConnection, physical: ResumePhysical) {
      const config = authorization!;
      if (checkpointLimits === undefined) throw clientOperationError('InstalledEffectAuthorizationRequired');
      const {signal} = physical;
      const work: HostRequest<'wait'> = {ref, signal, connection, principalId: local.principal, until: null, since: null};
      workspace.begin(work);
      let failure: unknown, owned = false;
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
        const runtime = moon as typeof moon & Readonly<{
          clientOpenNodeEffectResume(journal: typeof local.journal.scopedFacts, target: EffectResumeTarget,
            claimant: string, leaseMs: bigint, binding: object, services: typeof access, fund: typeof submission,
            evidence: object, clock: () => bigint): unknown;
          clientDescribeNodeEffectResume(opened: OpenedEffect): unknown;
          clientReadNodeEffectCaptureGenerations(journal: typeof local.journal.scopedFacts, opened: OpenedEffect,
            sources: readonly unknown[], capture: object,
            dependencies: readonly Readonly<{artifact_cid: string; physical_cid: string; byte_count: bigint}>[],
            authority: string, maxBytes: number, services: typeof access, includeSources: boolean): unknown;
          clientReadNodeEffectDispatchReceiptSet(journal: typeof local.journal.scopedFacts, resumeInput: object,
            preview: unknown, members: readonly unknown[], services: typeof access): unknown;
          clientCloseNodeEffectUnpublishedResume(journal: typeof local.journal.scopedFacts, resumeInput: object,
            receipts: object, services: typeof record, sampleTime: typeof clock): unknown;
          clientRefuseUnsentNodeEffectResume(journal: typeof local.journal.scopedFacts, resumeInput: object,
            definitionCid: string, services: typeof record,
            sampleTime: typeof clock): unknown;
          clientPrepareNodeResumedEffectPublication(opened: OpenedEffect, receipts: object, capture: object,
            preview: unknown, request: object, attempt: object, clock: bigint, limits: object, maxWorkspace: number,
            sources: readonly unknown[]): unknown;
        }>;
        return await withCombinedCheckpointDecision(checkpointInstallation(config), checkpointSigning!, local.principal, async authority => {
          const binding = {authorization_context_cid: authority.binding.authorizationContextCid,
            environment_binding_cid: authority.binding.environmentBindingCid};
          const opened = await withCheckpointEvidenceKey(evidence => checked(runtime.clientOpenNodeEffectResume(
            local.journal.scopedFacts, target, effectClaimant, BigInt(checkpointLimits.leaseMs), binding, access,
            submission, {...evidence, fund: construction}, clock)) as OpenedEffect | undefined);
          if (opened === undefined) return;
          const saved = checked(runtime.clientDescribeNodeEffectResume(opened)) as EffectResumeDescription;
          const view = checkpointView(saved.checkpoint_wire, {closure: 'resolved', resolution_cid: saved.resolution_cid,
            decision_subject_cid: saved.decision_subject_cid, requested_claims_json: JSON.stringify(saved.requested_claims)});
          const assertResumeCurrent = (): undefined => {grant(); authority.assertCurrent();};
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
            leaseExpiresMs: Number(saved.lease_expires_ms), approvalExpiresAt: saved.approval_expires_at ?? null,
            admittedAt: saved.admitted_at,
            decisionSubjectCid: saved.decision_subject_cid, requiredArtifactCid: view.requiredArtifact.cid,
            configurationCid: saved.configuration_cid ?? null, authority: saved.reviewer_id,
            requestedClaims: saved.requested_claims, observedClaims: saved.observed_claims};
          const admit = (presented: typeof claim) => {
            assertResumeCurrent();
            if (presented.intentId !== claim.intentId || presented.claimant !== claim.claimant ||
                presented.generation !== claim.generation) throw clientOperationError('ResumeClaimStale');
            return decision;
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
          type Unpublished = Readonly<{status: 'failed' | 'needs_reconciliation'}>;
          const settleUnpublished = (receipts: object): Unpublished | undefined => {
            const status = runtimeUnboxedReferenceOption(checked(runtime.clientCloseNodeEffectUnpublishedResume(
              local.journal.scopedFacts, opened.input, receipts, record, clock))) as Unpublished['status'] | undefined;
            if (status !== undefined) return {status};
          };
          return runRecoveredJournalEffect<Unpublished | Readonly<{status: 'published'}>>({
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
                await targetReads!.prepare();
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
              return {targetReads, stage: {...stage, apply: {...stage.apply,
                authorization: {scopes: stage.scopes, gate: stage.apply.authorization?.gate!,
                  resume: {claim: {action: 'claimed', claim, checkpointCid: view.checkpointCid}}}}}};
            },
            authorize: async (stage, targetReads) => {
              const gate = await openInstalledEffectCheckpointAuthorization({
                account: {...localAuthorization, principal: local.principal}, configurationCid: authority.configurationCid,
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
            interrupted(stage, cause) {
              projectEffectPreflightFailure(observation, ref, effectApplyPreflightFailureObservation(cause));
              const settled = settleUnpublished(readReceipts(stage));
              if (settled !== undefined || !isEffectPreSendRefusal(cause)) return settled;
              const status = checked(runtime.clientRefuseUnsentNodeEffectResume(local.journal.scopedFacts,
                opened.input, ref.runDefinitionCid, record, clock));
              return runtimeUnboxedReferenceOption(status) === 'failed' ? {status: 'failed'} : undefined;
            },
            async complete(stage, progress) {
              if ('status' in progress) return noSecondCheckpoint();
              const receipts = readReceipts(stage);
              const unpublished = settleUnpublished(receipts);
              if (unpublished !== undefined) return unpublished;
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
          });
        });
      } catch (cause) {failure = cause; throw cause;}
      finally {if (!owned) release();}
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
        let leaseFailure: unknown, originalCutHeld = false;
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
          if (cut === 'end-model-journal-cut') {originalCutHeld = false; return;}
          if (leaseFailure !== undefined) throw leaseFailure;
          assertConnectionCurrent();
          if (cut === 'begin-model-journal-cut') {
            if (lease === undefined) throw clientOperationError('ResumeClaimUnavailable');
            renew(lease);
            originalCutHeld = true;
          }
        };
        try {
          return await runWithRestoredModelInput(async retain => {
            const definition = control.describeNodeAdmittedRunDefinition(metadata.definition);
            const submission = JSON.parse(canonicalValueJson(material.input.snapshot!.submission));
            const effectOriginal = metadata.effect;
            if (effectOriginal === undefined) retain(preparation.retainModelRecoveryInput(moon, submission,
              approved.request as ModelRecoveryInputArgs[1], definition, assertCurrent, () => false));
            const effect = effectOriginal === undefined ? undefined
              : await restoreApprovedEffect(effectOriginal, assertCurrent, undefined, 'restore-fixed-input');
            const restored = effect === undefined ? restoreModelPlan(submission, metadata, definition)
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
            renewal = setInterval(() => {
              if (originalCutHeld) return;
              try {renew(heldLease);}
              catch (cause) {
                clearInterval(renewal);
                leaseFailure = cause;
                dispatch.cancel(ref);
              }
            }, Math.max(1, Math.min(1000, Math.floor(leaseMs / 3))));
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
                undefined, {read: {lease: heldLease, scope_cid: fixed.scopeCid, clock}});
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
            let stopped: AbortSignal | undefined;
            let unresolved = false;
            let effectHandoffCommitted = false;
            return dispatch.track(ref, {
              run: async physical => {
                stopped = physical.signal;
                if (effect !== undefined) {
                  effect.retirePriorModelPreparation?.();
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
                            effectHandoffCommitted = true;
                            clearInterval(renewal);
                          }},
                        sourceApprovalCurrent: retainedSourceApproval(receipt.run_id, ref, target.scope, resumeBinding, access, clock),
                        flight: {...physical, ref, async persistCheckpoint(...args) {
                          const checkpoint = await waiting.persist(...args);
                          clearInterval(renewal);
                          return checkpoint;
                        }, persistTargetCheckpoint: waiting.persistTarget, selectModelJournal},
                        resumedModel: {existingModel: fixed, modelClaim: {...resume.claim, runId: receipt.run_id}}});
                    });
                  unresolved = result?.status === 'needs_reconciliation';
                  return result;
                }
                const result = await runInfer({preparedProgram: prepared, plan: plan as InstalledInferPlan, store: local.publisher.view,
                  principalId: local.principal, signal: physical.signal, retainExecution: physical.retainExecution,
                  beginPhysicalWork: physical.beginPhysicalWork, submission, existingModel: fixed,
                  modelClaim: {...resume.claim, runId: receipt.run_id}, selectModelJournal, sourceCaptures,
                  acceptedRetention: {dataPolicyCid, forPublication: () => retention}, completeModelPublication, assertCurrent});
                unresolved = result?.status === 'needs_reconciliation';
                return result;
              },
              observeStopped: outcome => {
                if (!effectHandoffCommitted &&
                    (unresolved || outcome === 'cancelled' || stopped?.aborted)) {
                  checked(runtime.clientFinishNodeModelResumeStop(local.journal.scopedFacts,
                    target, heldLease, approved.grant, now(), access));
                }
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
      const key = ref.runDefinitionCid;
      const current = pendingModelResumes.get(key);
      if (current !== undefined) return current;
      const pending = Promise.resolve(dispatch.operation(ref)).then(begin, begin).then(() => undefined);
      pendingModelResumes.set(key, pending);
      const retire = () => {pendingModelResumes.delete(key);};
      void pending.then(retire, retire);
      return pending;
    }
    function launchApprovedModel(target: ModelResumeTarget, connection: WireConnection) {
      const ref = Object.freeze({...scope, runDefinitionCid: target.run_definition_cid});
      retainModelResume(ref, () => resumeApprovedModel(target, ref, connection).catch(cause => {
        diagnostic('model_resume_failed', {ref, cause});
        scheduleModelRecovery(Date.parse(now()) + checkpointLimits!.leaseMs + 100);
      }));
    }
    function launchApprovedEffect(target: EffectResumeTarget, connection: WireConnection,
        resume: typeof resumeApprovedEffect | typeof resumeApprovedTargetRead = resumeApprovedEffect) {
      const ref = Object.freeze({...scope, runDefinitionCid: target.run_definition_cid});
      const begin = () => dispatch.track(ref, {
        run: physical => resume(target, ref, connection, physical),
        observeStopped: () => observeRun({ref, principalId: local.principal, connection}),
      });
      const previous = dispatch.operation(ref);
      resumeOperations.retain(Promise.resolve(previous).then(begin, begin));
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
      const runtime = moon as typeof moon & Readonly<{
        clientListNodeDirectModelRecovery(journal: Scoped, namespaceId: string, authorityScopeCid: string,
          after: string, limit: number): unknown;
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
              const restored = restoreModelPlan(submission, recovery, definition);
              if (restored.kind !== 'ready') throw clientOperationError('ClientModelProviderSelectionUnavailable');
              const {prepared, plan} = restored;
              const binding = publisherBinding(recovery.definition);
              const [journalOriginal, accepted, retention, dataPolicyCid] =
                control.withNodeEffectCompiledRun(plan.compiled, compiled => {
                  const publication = checked(runtime.clientSelectNodeDirectModelPublication(original, policy, compiled, binding, nested));
                  return [runtimeField(publication, 0) as NodeModelJournalOriginal, runtimeField(publication, 1) as object,
                    control.describeNodeRetainedModelResultPolicy(runtimeField(publication, 2)),
                    runtimeField(publication, 3) as string] as const;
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
                      scope: boundScope, review: admitted as object, current: checkCurrent, fundBody: body, fundRun: run,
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
      async function scan() {
        let after = '';
        for (let remaining = localSqliteFormat.ordinaryReservationLimit; remaining > 0 && !modelRecoveryStopped;) {
          const pageSize = Math.min(16, remaining);
          const page = checked(runtime.clientListNodeDirectModelRecovery(local.journal.scopedFacts,
            scope.namespaceId, scope.authorityScopeCid, after, pageSize)) as Readonly<{definitions: readonly string[]; next?: string}>;
          await Promise.all(page.definitions.map(runDefinitionCid => {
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
          }));
          const next = runtimeUnboxedReferenceOption(page.next) as string | undefined;
          if (next === undefined) return;
          remaining -= pageSize;
          after = next;
        }
      }
      // The approved Effect scheduler enters its dispatch before direct discovery.
      resumeOperations.retain(Promise.resolve().then(scan)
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
    const sourceCaptureRetirements = new Map<string, Readonly<{
      ref: WireRunRef; completion: Promise<void>; retry(): Promise<void>;
    }>>();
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
      const key = ref.runDefinitionCid;
      const active = sourceCaptureRetirements.get(key);
      if (active !== undefined) return active.completion;
      // Keep only admitted physical retirement for the original close retry.
      // For example, a missing required roster leaves its reservation in
      // the Journal and supplies no physical cleanup custody.
      const retry = () => releaseSourceCapture(ref, cold);
      const completion = retry().then(() => {sourceCaptureRetirements.delete(key);}, cause => {
        if ((cause as ContinuationFailure)?.code !== 'PublicationStoreCleanupPending') sourceCaptureRetirements.delete(key);
        throw cause;
      });
      sourceCaptureRetirements.set(key, {ref, completion, retry});
      return completion;
    }
    function queueSourceCaptureRetirement(ref: WireRunRef) {
      if (captureFiles === undefined || captureStorage === undefined) return;
      const retire = () => retireSourceCapture(ref);
      resumeOperations.retain(Promise.resolve(dispatch.operation(ref)).then(retire, retire)
        .catch(cause => reportSourceCaptureRetirementFailure(ref, cause)));
    }
    let sourceCaptureRecoveryAfter: string | undefined = captureFiles === undefined ? undefined : '';
    let sourceCaptureRecoveryInFlight = false;
    function recoverSourceCapturePage() {
      if (sourceCaptureRecoveryAfter === undefined || sourceCaptureRecoveryInFlight || modelRecoveryStopped) return;
      const after = sourceCaptureRecoveryAfter;
      sourceCaptureRecoveryInFlight = true;
      const recover = async () => {
        const page = checked(modelRetirementRuntime.clientListNodeSourceCaptureRecovery(
          local.journal.scopedFacts, after)) as Readonly<{run_ids: readonly string[]; next: unknown}>;
        for (const runId of page.run_ids) {
          if (modelRecoveryStopped) return;
          try {
            const definition = withModelRetirementWork('', work => {
              const {body, submission} = bindNodeJournalReadFunding(workspace, work);
              return local.journal.scopedFacts.read(rows =>
                runtimeUnboxedReferenceOption(checked(modelRetirementRuntime.clientSelectNodeSourceCaptureRecovery(
                  rows.recordLoan(), scope.authorityScopeCid, runId, body, submission))) as string | undefined);
            });
            if (definition !== undefined) {
              const ref = {...scope, runDefinitionCid: definition};
              await retireSourceCapture(ref, true).catch(cause => reportSourceCaptureRetirementFailure(ref, cause));
            }
          } catch (cause) {diagnostic('model_original_retirement_failed', {runId, cause});}
        }
        sourceCaptureRecoveryAfter = runtimeUnboxedReferenceOption(page.next) as string | undefined;
      };
      resumeOperations.retain(recover().catch(cause => diagnostic('model_original_retirement_failed', {cause}))
        .finally(() => {sourceCaptureRecoveryInFlight = false;}));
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
    async function retireEffectSourcePage(after: string, drainedOwner?: EffectRetirementOwner,
        initialPage?: EffectRetirementPage) {
      effectRetirementCurrent();
      const {holdings, next} = initialPage ?? readEffectRetirementPage(after);
      if (holdings.length === 0) return next;
      const eligible: string[] = [];
      effectRetirementRuntime.clientRunNodeEffectSourceRetirementPage(holdings, (holding: string) => {
        eligible.push(holding);
      }, reportEffectRetirementFailure);
      for (const holding of eligible) {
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
      }
      return next;
    }
    async function retireEffectCapturePage(after: string, drainedOwner?: EffectRetirementOwner) {
      effectRetirementCurrent();
      const {holdings, next} = readEffectCaptureRetirementPage(after);
      for (const key of holdings) {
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
          if (selected === undefined) continue;
          const store = await (await prepareEffectPrivateEvidence()).effectCapture();
          const holding = (await store.inspectPhysicalHolding(selected.locator.holding_cid) ??
            await store.readPhysicalHoldingDeletion(selected.locator.holding_cid)) as EffectCaptureHolding | undefined;
          const needsOriginal = checked(effectRetirementRuntime.clientNodeEffectCaptureRetirementNeedsOriginal(
            selected, holding === undefined ? undefined : readEffectCaptureHolding(holding)));
          const begin = (sources: readonly unknown[]) =>
            local.journal.withPublisherInstallation(moon, (_, installed) => {
              if (installed === undefined) throw clientOperationError('ClientJournalSavedOriginalUnavailable');
              return effectRetirementRuntime.clientBeginNodeEffectCaptureRetirement(local.journal.scopedFacts,
                selected.original, sources, decisionScope(installed), access, originals);
            });
          const retiring = needsOriginal
            ? await withRetainedEffectCapture(selected, effectRetirementCurrent, capture =>
              control.withNodeEffectRecoveryOriginals(capture.admitted, capture.sources.map(({source}) => source),
                (_preview, _capture, originals) => begin(originals)), true)
            : begin([]);
          if ((await store.retirePhysicalHolding(selected.locator.holding_cid)).cleanup.status().pending) {
            throw clientOperationError('EffectCaptureCleanupPending');
          }
          effectRetirementRuntime.clientFinishNodeEffectCaptureRetirement(local.journal.scopedFacts, retiring, access, originals);
        } catch (cause) {
          failure = cause;
          reportEffectRetirementFailure(cause);
        } finally {workspace.close(work, failure);}
      }
      return next;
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
    let modelRecoveryTimer: ReturnType<typeof setTimeout> | undefined;
    let modelRecoveryAt = Infinity;
    let modelRetirementAt = Infinity;
    let modelRecoveryStopped = false;
    let effectRetirementTimer: ReturnType<typeof setTimeout> | undefined;
    let effectRetirementFlight: Promise<void> | undefined;
    let effectRetirementAfter: string | undefined;
    let effectCaptureRetirementAfter: string | undefined = '';
    function continueEffectRetirement() {
      if (modelRecoveryStopped ||
          (effectRetirementAfter === undefined && effectCaptureRetirementAfter === undefined)) return;
      effectRetirementTimer = setTimeout(() => {
        effectRetirementFlight = (async () => {
          if (effectRetirementAfter !== undefined) {
            effectRetirementAfter = await retireEffectSourcePage(effectRetirementAfter);
          } else if (effectCaptureRetirementAfter !== undefined) {
            effectCaptureRetirementAfter = await retireEffectCapturePage(effectCaptureRetirementAfter);
          }
          continueEffectRetirement();
        })().catch(reportEffectRetirementFailure).finally(() => {effectRetirementFlight = undefined;});
      }, 1);
      effectRetirementTimer.unref();
    }
    function armModelRecoveryTimer() {
      clearTimeout(modelRecoveryTimer);
      const delay = Math.min(modelRecoveryAt - Date.parse(now()), modelRetirementAt - performance.now());
      if (modelRecoveryStopped || !Number.isFinite(delay)) return;
      modelRecoveryTimer = setTimeout(() => {
        modelRecoveryTimer = undefined;
        const clock = now();
        const observedAt = Date.parse(clock);
        if (modelRecoveryAt <= observedAt) {
          modelRecoveryAt = Infinity;
          try {recoverApprovedContinuations(false);}
          catch (cause) {
            diagnostic('model_recovery_failed', {cause});
            modelRecoveryAt = observedAt + checkpointLimits!.leaseMs + 100;
          }
        }
        const maintenanceAt = performance.now();
        if (modelRetirementAt <= maintenanceAt) {
          modelRetirementAt = maintenanceAt + retireModelOriginalsPage(clock);
          recoverSourceCapturePage();
        }
        armModelRecoveryTimer();
      }, Math.max(1, Math.min(0x7fff_ffff, delay)));
      modelRecoveryTimer.unref();
    }
    function scheduleModelRecovery(at: number) {
      if (modelRecoveryStopped || at >= modelRecoveryAt) return;
      modelRecoveryAt = at;
      armModelRecoveryTimer();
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
      const observedAt = Date.parse(at);
      type Candidate = Readonly<{target: ModelResumeTarget; ready_at_ms: bigint}>;
      let after = '';
      do {
        const work: HostRequest<'checkpoints'> = {principalId: local.principal, connection, after, limit: 16};
        workspace.begin(work);
        let page: Readonly<{next: string; effects: readonly EffectResumeTarget[]; targets: readonly EffectResumeTarget[];
          models: readonly Candidate[]; waiting_reviews: readonly Candidate[]}>;
        try {
          const {body, run, nested, construction, submission} = bindNodeJournalReadFunding(workspace, work);
          const access = {current() {current(); return true;}, fund_body: body, fund_run: run, fund_nested: nested, fund_construction: construction, fund_submission: submission};
          page = checked(runtime.clientReadNodeCheckpointResumePage(local.journal.scopedFacts, scope.namespaceId,
            scope.authorityScopeCid, physical.authorityCid, physical.device, physical.inode, after, modelController !== undefined,
            access)) as typeof page;
          for (const {target, ready_at_ms} of page.waiting_reviews) {
            const expiry = Number(ready_at_ms);
            if (expiry > observedAt) scheduleModelRecovery(expiry);
            else {
              const ref = {...scope, runDefinitionCid: target.run_definition_cid};
              const exit = checked(runtime.clientCloseNodeWaitingCheckpoint(local.journal.scopedFacts, target, at,
                dispatch.operation(ref) === undefined, access));
              if (runtimeField(exit, 1) === true) queueSourceCaptureRetirement(ref);
            }
          }
        } finally {workspace.close(work, undefined);}
        if (recoverEffects) for (const target of page.effects) launchApprovedEffect(target, connection);
        if (recoverEffects) for (const target of page.targets) launchApprovedEffect(target, connection, resumeApprovedTargetRead);
        // The answer setting only controls launch by the request that resolves the Checkpoint.
        for (const {target, ready_at_ms} of page.models) {
          const leaseEnd = Number(ready_at_ms);
          if (leaseEnd <= observedAt) launchApprovedModel(target, connection);
          else scheduleModelRecovery(leaseEnd);
        }
        after = page.next;
      } while (after !== '');
    }
    async function resolveCheckpoints(request: HostRequest<'resolve'>) {
      const config = authorization;
      if (config == null || checkpointSigning === undefined || checkpointLimits === undefined ||
          !checkpointActors?.answerers.has(request.principalId)) {
        throw clientOperationError('CheckpointAnswerDenied');
      }
      request.signal?.throwIfAborted();
      workspace.begin(request);
      let failure: unknown;
      try {
        type AnswerBinding = Readonly<{authorization_context_cid: string; environment_binding_cid: string}>;
        function resolveSigned(authority: ReturnType<typeof signedCheckpointProofs>,
            binding?: AnswerBinding, assertAccountCurrent?: () => unknown) {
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
            actor_after_original: retainedHttpsCheckpoints || checkpointRoute === 'combined-signed',
          };
          type Storage = Parameters<Parameters<typeof withCheckpointEvidenceKey>[0]>[0] &
            Readonly<{fund: typeof construction}>;
          const runtime = moon as typeof moon & Readonly<{
            clientResolveNodeCheckpoint(journal: typeof local.journal.scopedFacts, namespaceId: string,
              authorityScopeCid: string, storeAuthorityCid: string, device: bigint, inode: bigint,
              resume: AnswerBinding | undefined, item: WireResolveItem, physical: typeof services,
              evidence: Storage | undefined, installedPolicy: object):
              Readonly<{wire: string; committed_run_definition_cid?: string;
                resume_target?: EffectResumeTarget; model_resume_target?: ModelResumeTarget; target_resume_target?: EffectResumeTarget}>;
          }>;
          const resolve = (storage?: Storage) => ({results: request.items.map(item => {
            const answered = runtime.clientResolveNodeCheckpoint(local.journal.scopedFacts, scope.namespaceId,
              scope.authorityScopeCid, original.authorityCid, original.device, original.inode, binding, item, services, storage,
              local.policy.original);
            const runDefinitionCid = answered.committed_run_definition_cid;
            if (observation !== undefined && runDefinitionCid !== undefined) {
              try {observation.emit('approval', 'checkpoint_resolved', {ref: {...scope, runDefinitionCid}, outcome: 'committed'});}
              catch {observation.noteLoss();}
            }
            if (!retainedHttpsCheckpoints && checkpointLimits!.resumeAfterAnswer) {
              if (answered.resume_target !== undefined) launchApprovedEffect(answered.resume_target, request.connection);
              if (answered.target_resume_target !== undefined) launchApprovedEffect(answered.target_resume_target, request.connection, resumeApprovedTargetRead);
              if (answered.model_resume_target !== undefined) launchApprovedModel(answered.model_resume_target, request.connection);
            }
            return JSON.parse(answered.wire) as WireResolveResult;
          })});
          return modelController === undefined && !retainedHttpsCheckpoints
            ? resolve() : withCheckpointEvidenceKey(evidence => resolve({...evidence, fund: construction}));
        }
        if (retainedHttpsCheckpoints) {
          return await resolveSigned(signedCheckpointProofs(checkpointSigning, request.principalId));
        }
        return await withCombinedCheckpointDecision(checkpointInstallation(config), checkpointSigning, request.principalId,
          authority => resolveSigned(authority, {authorization_context_cid: authority.binding.authorizationContextCid,
            environment_binding_cid: authority.binding.environmentBindingCid}, authority.assertCurrent));
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    }
    const answerScopedCheckpoint: LocalCheckpointAnswer | undefined = mode !== 'local' || mockAccount?.reviewer === undefined
      ? undefined : (summary, decision, signal) => {
        localSigningMetadata ??= runtimeCore(moon).localSigningMetadata();
        localCheckpointAnswer ??= createLocalCheckpointAnswer({
          moon, mockAccount: mockAccount!, store: local.publisher.view,
          authorityScopeCid: scope.authorityScopeCid, principalId: local.principal,
          metadata: localSigningMetadata, assertCurrent: current,
          async withSigningOriginal({principalId, summary, signingResource, signal}, consume) {
            const config = authorization;
            if (config == null || checkpointSigning === undefined || checkpointLimits === undefined ||
                principalId !== local.principal || signingResource === undefined ||
                !checkpointActors?.readers.has(principalId) || !checkpointActors.answerers.has(principalId)) {
              throw clientOperationError('CheckpointAnswerDenied');
            }
            const work: HostRequest<'checkpoint-review'> = Object.freeze({
              connection: {mode: 'local' as const, owner: 'local' as const, consentRefs: [], runners: [], workspaceId},
              principalId, checkpointCid: summary.checkpointCid,
              maxBytes: checkpointLimits.maxReviewBytes, signal,
            });
            workspace.begin(work);
            let failure: unknown;
            try {
              return await withCombinedCheckpointDecision(checkpointInstallation(config), checkpointSigning, principalId, async authority => {
                const policyCurrent = await authority.authorizeLocalSigning(signingResource, summary.checkpointCid, signal);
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
                if (canonicalValueJson(JSON.parse(selected.summary_wire), {dataKeys: true}) !==
                    canonicalValueJson(summary, {dataKeys: true})) throw clientOperationError('LocalSigningOriginalConflict');
                const original = selected.original;
                const definition = control.describeNodeAdmittedRunDefinition(original.definition);
                return withRetainedEffectCapture({definition: original.definition, request: original.request,
                  locator: selected.capture}, assertCurrent, capture => {
                  const {invocation, preview} = capture.admitted;
                  if (control.effectComputationPreviewSemanticCid(preview) !== summary.requiredArtifact.cid) {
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
        return localCheckpointAnswer(summary, decision, signal);
      };
    function withCancellation<Value>(request: CancellationRequest, current: () => boolean,
        use: (original: Readonly<{
      target: Readonly<WireRunRef & {cancelId: string; expectedRevision: number}>;
      fund: Parameters<typeof cancellation.lookup>[1];
      current(): boolean;
    }>) => Value) {
      if (!current()) throw clientOperationError('ClientCancellationDenied');
      const target = Object.freeze({...request.ref, cancelId: request.cancelId, expectedRevision: request.expectedRevision});
      workspace.begin(request);
      let failure: unknown;
      try {
        return use({target, current, fund: {...bindNodeJournalReadFunding(workspace, request),
          encode: (bytes, nodes, depth) => workspace.journalConstruction(request, bytes, nodes, depth)}});
      } catch (cause) {failure = cause; throw cause;}
      finally {workspace.close(request, failure);}
    }
    const resultObservation = bindInstalledResultObservation(preparation, observation);
    const hostOperations = {
      ...connectionPorts,
      captureResultObservation: resultObservation.captureResultObservation,
      check: combinedCheck, plan, staticEffectExplanation,
      submit: refuseSubmissionWithoutReference,
      discovery: sourceProfile?.discovery,
      submitIntent: request => withSubmissionWork(request, submission.submitAttempt),
      submitNamedIntent: request => withSubmissionWork(request, submission.submitNamedAttempt),
      lookupSubmission: request => withSubmissionWork(request, submission.lookupSubmission),
      lookupRequest: request => withSubmissionWork(request, submission.lookupRequest),
      cancel: request => {
        const authorized = cancellationCurrent(request);
        if (!authorized()) return Object.freeze({kind: 'refused', attemptRef: request.attemptRef,
          guarantee: 'attempt_uncommitted_unconsumed', reason: 'authorization'});
        return withCancellation(request, authorized, ({target, fund, current}) => {
          const observed = publication.withStoredPublicationObservation(request.ref, current, fund, () => true);
          const receipt = cancellation.cancel(target, request.attemptRef.attemptId, fund, current,
            {terminal: observed.stored.kind === 'found', withCurrent: observed.withCurrent}, now(),
            dispatch.operation(request.ref) === undefined,
            (closedWaitingCheckpoint, pendingEffect) => {
              dispatch.cancel(request.ref);
              if (closedWaitingCheckpoint) queueSourceCaptureRetirement(request.ref);
              if (pendingEffect !== undefined) launchApprovedEffect(pendingEffect, request.connection);
            });
          if (receipt.kind === 'accepted' || receipt.kind === 'already_satisfied') {
            const {ref, revision} = receipt.cancellation;
            observation?.emit('run', 'cancellation_requested', {ref, revision});
          }
          return receipt;
        });
      },
      cancelRequest: request => {
        const authorized = cancellationCurrent(request);
        if (!authorized()) throw clientOperationError('ClientRequestCancellationDenied');
        workspace.begin(request);
        let failure: unknown;
        try {
          const fund = {...bindNodeJournalReadFunding(workspace, request),
            encode: (bytes: number, nodes: number, depth: number) => workspace.journalConstruction(request, bytes, nodes, depth)};
          const retained = moon.clientBindNodeValuesRetainedRead(local.policy.original, fund.nested, fund.construction);
          return cancellation.cancelRequest(scope, request.requestId, fund, authorized, retained,
            (run, rows, live) => publication.observeRequestCancellationTerminal(run, rows, live, fund),
            ref => {dispatch.cancel(ref);});
        } catch (cause) {failure = cause; throw cause;}
        finally {workspace.close(request, failure);}
      },
      lookupCancellation: request => withCancellation(request, cancellationCurrent(request), ({target, fund, current}) =>
        cancellation.lookup(target, fund, current)),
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
        () => pendingModelResumes.get(request.ref.runDefinitionCid) ??
          (configuredSourceOnly ? dispatch.operation(request.ref) : dispatch.waitForPublication(request.ref)),
        async () => {
          await dispatch.settleCredentialRefusal(request.ref);
        },
        () => observeRun(request, undefined, undefined, true));
        if ('state' in outcome) return outcome.state;
        throw outcome.failure;
      },
      describeResult: installNodeValuesResultDescription({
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
      async prepareShutdown() {
        installedDecider?.decisionBudget.close();
        modelRecoveryStopped = true;
        clearTimeout(modelRecoveryTimer);
        clearTimeout(effectRetirementTimer);
        await dispatch.drain(observation?.waitForDeliveries);
        await resumeOperations.drain(pendingModelResumes);
        await Promise.allSettled([...sourceCaptureRetirements.values()].map(({completion}) => completion));
        for (const [key, {ref, retry}] of sourceCaptureRetirements) {
          try {
            await retry();
            sourceCaptureRetirements.delete(key);
          } catch (cause) {reportSourceCaptureRetirementFailure(ref, cause);}
        }
        if (sourceCaptureRetirements.size !== 0) throw clientOperationError('PublicationStoreCleanupPending');
        await effectRetirementFlight;
        if (!retainedHttpsCheckpoints && !retainedHttpsReadOnly) {
          try {
            const owner = publicationStoreModule.captureOriginalLocalExecutionOwner(local.publisher.owner);
            const drainedOwner = {token: owner.token, anchor_identity: owner.identity};
            // Retry the first page after draining local Runs, then spend one
            // more page at the live sweep's cursor (or at the next fresh page).
            const next = await retireEffectSourcePage('', drainedOwner);
            const after = effectRetirementAfter ?? next;
            if (after !== undefined) await retireEffectSourcePage(after, drainedOwner);
            const nextCapture = await retireEffectCapturePage('', drainedOwner);
            const captureAfter = effectCaptureRetirementAfter || nextCapture;
            if (captureAfter !== undefined) await retireEffectCapturePage(captureAfter, drainedOwner);
          } catch (cause) {reportEffectRetirementFailure(cause);}
        }
        modelRuntimeClosing = true;
        if (installedDecider?.decisionBudget.cleanupPending()) {
          throw clientOperationError('ExecutionAuthorizationCleanupPending');
        }
        if ((await workspace.closeAll()).pending) throw clientOperationError('ResultReadCleanupPending');
      },
      closeRequestJournal: closeValuesJournal,
      closePublicationStore: local.publisher.view.close,
    };
    if (!retainedHttpsCheckpoints && !retainedHttpsReadOnly) {
      try {
        effectRetirementAfter = await retireEffectSourcePage('', undefined, coldEffectPage);
        continueEffectRetirement();
      }
      catch (cause) {reportEffectRetirementFailure(cause);}
      recoverApprovedContinuations(true);
      recoverDirectModels();
      modelRetirementAt = performance.now();
      armModelRecoveryTimer();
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
    let coldEffectPage: EffectRetirementPage | undefined;
    try {coldEffectPage = readEffectRetirementPage('');}
    catch (cause) {diagnostic('effect_capture_retirement_failed', {cause});}
    function activatePublication() {
      current();
      return publicationFlight ??= initializeCanonicalPublication(coldEffectPage).then(result => {
        active = result;
        return result;
      });
    }
    if (coldEffectPage !== undefined) {
      const captures = readEffectCaptureRetirementPage('');
      if (coldEffectPage.holdings.length !== 0 || coldEffectPage.next !== undefined ||
          captures.holdings.length !== 0 || captures.next !== undefined) {
        await activatePublication();
      }
    }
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
  const controlHistoryLimits = control.controlHistoryLimits();
  authorityScopeCid = configuredHostScope();
  let journal: ClientJournal | undefined;
  let originalJournalClose: ClientJournal['close'] | undefined;
  function closeHostRequestJournal() {
    if (journal === undefined) return;
    originalJournalClose ??= journal.close;
    if (typeof originalJournalClose !== 'function') {
      throw clientOperationError('InstalledHostJournalCleanupPending');
    }
    Reflect.apply(originalJournalClose, journal, []);
    // Public Journal.close may acknowledge the primary while its optional
    // observation close is still pending. Keep this Host phase retryable
    // until both SAME native originals have actually closed.
    const current = observeOriginalClientRequestJournalCustody(journal);
    if (current.databaseClosed !== true || current.observationDatabaseClosed !== true) {
      throw clientOperationError('InstalledHostJournalCleanupPending');
    }
  }
  const effectEvidenceKey = mockAccount?.evidenceKey;
  let runAcceptance: RunAcceptance['runAcceptance'] | undefined;
  let dispatchOwner: ReturnType<typeof installNodeClientDispatchOwner> | undefined;
  let observation: ReturnType<typeof installHostObservation>;
  let localSnapshotConfiguration: ReturnType<typeof installLocalHostStore> | undefined;
  let ownerViews: ReturnType<typeof installClientEffectObservations> | undefined;
  let activationFlight: Promise<ActivatedEmbeddedHost> | undefined;
  let installedLocalIngress: InProcessInstall | undefined;
  let activationFailure: ActivationFailure | undefined;
  let publicationOpeningFailure: Readonly<{cause: unknown}> | undefined;
  try {
    const delivery = createDiagnosticObserver(authorization?.observe);
    diagnostic = Object.assign((event: unknown, detail: unknown) => {
      observation?.diagnostic(event as Parameters<NonNullable<ReturnType<typeof installHostObservation>>['diagnostic']>[0],
        detail as Parameters<NonNullable<ReturnType<typeof installHostObservation>>['diagnostic']>[1]);
      delivery(event, detail);
    }, {close: delivery.close, status: delivery.status});
    const sequenceContracts = preparation.readSequenceContracts();
    values = sequenceContracts.contracts.values;
    fragment = sequenceContracts.contracts.expression;
    ordered = sequenceContracts.contracts.ordered;
    registry = sequenceContracts.admission;
    localSnapshotConfiguration = installLocalHostStore(root, retainedRelationOutput,
      authorization?.faultInjection);
    const journalOptions = {
      updateOriginalControl: createUpdateTargetOriginalShapeControl(moon),
      debugEvidenceLimits: controlHistoryLimits,
      // Private fault hooks exercise the real installed admission clock;
      // Programs and public transport requests cannot select these values.
      submissionEpochTtlMs: authorization?.faultInjection?.submissionEpochTtlMs,
      submissionEpochNow: authorization?.faultInjection?.submissionEpochNow,
    };
    // The selected facility creates its own directory under the physical
    // Journal owner. This Host has only admitted the installation root.
    journal = await preparation.openRequestJournal(journalDirectory, journalOptions);
    // Retain the acquired Journal before capturing its possibly fallible close.
    originalJournalClose = journal.close;
    // The distinct selected Compute purpose needs this SAME opened Journal
    // before it covers SDK request/attempt control. It is not Source credit.
    if (preparation !== undefined) {
      // query.all() captures its caller input before awaiting submission.
      // Bind the separate Result control original before exposing the client;
      // The same initialization selects its private-evidence key here;
      // Store/payload construction itself remains lazy below.
      await preparation.prepareResultPublication();
      if (originalSourcePreparation === undefined) await preparation.prepareManagedCompute();
    }
    const originalRequestPreparation = preparation.requestPreparation();
    observation = installHostObservation(observationConnection, {journal,
      runId: ref => {
        const retained = journal!.lookupRunDefinition(ref, moon, control);
        return retained === undefined ? undefined :
          control.runDefinitionRunId(retained.runDefinition);
      }});
    if (observation !== undefined) journal!.installObservationProjection(observation);
    const hostConnection = bindInstalledHostConnection(moon, mode, principalId, {namespaceId, authorityScopeCid});
    const authorizedScope = ({principalId: actual}: Pick<HostConnectionInput, 'principalId'>) =>
      actual === principalId ? {namespaceId, authorityScopeCid} : undefined;
    // One installed read policy supplies negotiation and the authorized
    // delivery grant. Publication output bounds are a separate purpose.
    const {resultReadLimits, limits: resultDeliveryLimits, frameLimits} = resultReadSettings();
    const negotiate = bindNodeHostNegotiation(moon, authorityScopeCid, mode,
      typeof moon.clientSubmittedIntentRequestsDebug === 'function', resultReadLimits,
      request => missingRemoteSubmissionAccount === undefined && hostConnection(request) ? issueNodeClientSubmissionEpoch({
        journal: journal!, moon, authorizedScope: actor => hostConnection(actor) ? authorizedScope(actor) : undefined,
      }, request) : Promise.resolve(undefined));
    reportSubmissionEpochAvailability(diagnostic);
    const initializePublicationServices = async (): Promise<ActivatedEmbeddedHost> => {
    try {
    if (preparation !== undefined) {
      // This separate original precedes Store/key/payload work; neither the
      // Journal nor a source-free Compute quote can supply this purpose.
      await preparation.prepareResultPublication();
    }
    if (modelRuntimeView !== undefined) assertNewModelRuntime();
    try {
    if (store === undefined) {
      store = await preparation.openResultPublicationStore(root, storeAuthorityCid, control);
      if (modelRuntimeView !== undefined) {
        // Bind the actual returned Store before configured policy persistence
        // performs its original Provider/current checks.
        bindInferTrustedStore(modelRuntimeView, runtimeOriginals(), store, publicationStoreModule);
        assertModelRuntime();
      }
    }
    await persistModelOriginals?.(store!);
    if (standardAccountPreparation !== undefined && !projectStandardAccountAdopted) {
      await adoptStandardAccount(sourceProfile?.realizationKey ?? REALIZATION_KEY);
    }
    if (authorization != null && accountConstruction !== undefined) {
      authorization = {...authorization, accountConstruction};
    }
    } catch (cause) {
      // This same Store opener may retain a child whose release depends on
      // the already acquired Journal. Its initializer has not started any
      // dispatch/checkpoint service; preserve that original provenance so
      // cleanup can drain Journal independently, without releasing the token.
      publicationOpeningFailure = {cause};
      throw cause;
    }
    effectEvidenceKey?.key.fill(0);
  const lookupRequest = installNodeClientRequestLookup({journal: journal!,
    control: moon, authorizedScope});
  const startRun = installNodeClientRunStart({journal: journal!,
    requestControl: moon, publicationControl: control,
    authorizeRunStart: ({principalId: actual, connection, ref}) =>
      hostConnection({principalId: actual, connection, ref})});
  const {result: authorizeLocalResult, run: authorizeLocalRun, runImmediate: authorizeLocalRunImmediate,
    runCurrent: authorizeCurrentLocalRun, staticPlanImmediate: authorizeStaticPlan,
    sampleCaptureImmediate, sampleReadImmediate, resumeImmediate, debugEntryImmediate} = createLocalReadAuthorizations({
    moon, authorization, principalId, namespaceId, authorityScopeCid, observation});
  const resultAuthority = installResultAccessAuthority({
    authorizeResultReadRequest: authorizeLocalResult,
    admitResultRead: async (facts, operation) => {
      if (await authorizeLocalResult(facts, operation) !== true) {
        throw Object.assign(new Error('ResultAccessDenied'), {code: 'ResultAccessDenied'});
      }
      const {attemptId} = facts;
      const {expiresAt} = selectLocalNodeReadClock(moon, now());
      return {
      authorizationContextCid: cid({version: 'actql-local-read/0.1',
        attemptId}),
      dataCeilingCid: cid({version: 'actql-local-read-ceiling/0.1'}),
      egressAdmissionCid: cid({version: 'actql-local-egress/0.1'}),
      expiresAt,
      maxBytes: resultReadLimits.maxReadWireBytes, maxUses: 1,
      };
    },
    authorizeResultRead: authorizeLocalResult,
    authorizeDeliveryAttemptLookup: authorizeLocalResult,
    authorizeResultDescription: authorizeLocalResult,
    admitResultDescription: async (facts, operation) => {
      if (await authorizeLocalResult(facts, operation) !== true) {
        throw Object.assign(new Error('ResultAccessDenied'), {code: 'ResultAccessDenied'});
      }
      const {attemptId} = facts;
      return {
      authorizationContextCid: cid({version: 'actql-local-read/0.1',
        attemptId}),
      dataCeilingCid: cid({version: 'actql-local-read-ceiling/0.1'}),
      egressAdmissionCid: cid({version: 'actql-local-egress/0.1'}),
      expiresAt: plus(now(), 60 * 60 * 1000),
      maxBytes: localOutputLimits.maxWireBytes, maxUses: 1,
      };
    },
  });
  const readWorkspace = preparation.resultReadWorkspace(moon);
  const resultService = installNodeResultAccessService({store: store!, control,
    authority: resultAuthority, now, limits: resultDeliveryLimits,
    readWorkspace, frameLimits});
  const stateService = installRunStateService({store: store!, control,
    authority: installRunStateAuthority({
      authorizeRunState: ({principalId: actual}) => actual === principalId,
      resultPolicyAvailable: () => true,
    }), now, limits: localContractLimits});
  const attach = installNodeClientRunAttach({journal: journal!,
    requestControl: moon, publicationControl: control, authorizedScope,
    authorizeRun: ({ref, principalId: actual}) =>
      actual === principalId && ref.namespaceId === namespaceId &&
      ref.authorityScopeCid === authorityScopeCid});
  const {check, checkSource} = checkForConnection(hostConnection, authorization, observation);
  prepareSubmit = installSubmissionPreparation({journal: journal!, restore: {
    restoreEffectOriginal: updateTargetOriginals.restorePrepared as NonNullable<Parameters<typeof installNodeClientProgramPreparation>[0]['restoreEffectOriginal']>,
  }});
  // The same complete dispatch retirement predicate covers installed ordinary
  // Sources using this Host's managed parent. Other purposes keep their owner.
  const localPreparationCustody = installPreparationOwner(prepareSubmit, 'configured', prepared => {
    const serializations = moon.clientProgramSerializationOccurrences(prepared);
    const inventory = moon.clientProgramComposedInferOccurrences(prepared);
    if (!runtimeIsOk(inventory)) return false;
    const count = (runtimeField(inventory, 0) as readonly unknown[]).length;
    if (serializations.length !== 0) {
      const acquisitions = moon.clientProgramAcquisitionCount(prepared);
      return serializations.length === 1 && count === 0 &&
        (acquisitions === 0 || (acquisitions === 1 || acquisitions === 2) && preparation.managesInstalledSources?.() === true) &&
        typeof moon.clientProgramPreparationBorrowSibling === 'function';
    }
    // This selects custody only. The registry still requires the SAME
    // Request's actual Core borrower, not an INFER shape or a permission.
    if (count !== 0) return typeof moon.clientProgramPreparationBorrowSibling === 'function';
    return moon.clientProgramAcquisitionCount(prepared) === 0 ||
      preparation.managesInstalledSources?.() === true;
  });
  const prepareCapturedSubmission = async (submission: object & Pick<EmbeddedSubmission, 'updateTargetPreparedOriginal'>,
      ref?: WireRunRef) => {
    const retained = ref === undefined ? undefined : journal!.lookupRunDefinition(ref, moon, control);
    if (retained !== undefined &&
        runUpdateSelectionCid(retained.runDefinition, moon) !== undefined &&
        submission.updateTargetPreparedOriginal === undefined) {
      throw clientOperationError('InstalledEffectOriginalSelectionChanged');
    }
    return submission.updateTargetPreparedOriginal === undefined ? prepareSubmit(submission)
      : prepareSubmit.restoreOriginal(submission.updateTargetPreparedOriginal);
  };
  const capturedUpdateOriginal = (submission: Pick<EmbeddedSubmission, 'preparedProgram' | 'updateTargetPreparedOriginal'>) => {
    if (prepareSubmit.kindOf(submission.preparedProgram) !== 'effectful') return {};
    const original = effectRun!.capturePreparedOriginal(submission.preparedProgram,
      submission.updateTargetPreparedOriginal);
    return original === undefined ? {} : {updateTargetPreparedOriginal: original};
  };
  const authorizeStaticDebugEntry = (request: HostRequest<'plan' | 'static-explanation'>) =>
    prepareDebugEntryResume !== undefined && hostConnection(request) && authorizeStaticPlan(request) === true &&
    debugEntryImmediate(request, sourceProfile?.realizationKey ?? REALIZATION_KEY) && hostConnection(request);
  const {plan, staticEffectExplanation} = installStaticOperations(hostConnection,
    authorizeStaticPlan, {kind: 'configured', authorizeDebugEntry: authorizeStaticDebugEntry});
    if (modelInstallation !== undefined && authorization !== undefined) {
      modelController = await installNodeModelContinuation({moon, control,
        store: store!, storeAuthorityCid, authorityScopeCid, namespaceId, now, observe: diagnostic,
        observation, inferEvidence: evidenceConfiguration,
        getCheckpoints: () => checkpoints});
    }
    const hostAcceptance = await installHostRunAcceptance({root, namespaceId,
      authorityScopeCid, ownerPrincipal: principalId,
      siteKey: authorization?.siteKey ?? 'actql-remote-host',
      realizationKey: sourceProfile?.realizationKey ?? REALIZATION_KEY,
      environmentCid: evidenceCid,
      contentEvidence() {
        const assertCurrent = () => {
          selectedJournalOwner.assertCurrent();
          preparation.assertResultPublicationCurrent();
        };
        const supplied = installedResultEvidenceKey({effectInstallation, mockAccount});
        // A supplied Result key leaves Checkpoint key creation with the new Root.
        return {storeAuthorityCid, runtime: moon, assertCurrent,
          rootAdmission: rootCreation, hasSuppliedResultKey: supplied !== undefined};
      },
      contractControl: control,
      modelResumeVerifier: modelController?.verifier,
      ...checkpointSourceOptions(),
      authorization: authorization == null ? authorization :
        {...authorization, observe: diagnostic}});
    ({checkpoints, runAcceptance} = hostAcceptance);
  const projectRunObservation = (ref: WireRunRef, state: Readonly<{status: string; cleanupPending?: boolean}>,
      retained: NonNullable<JournalObservationFrame>) => {
    if (observation !== undefined) observeInstalledRunFact(moon, observation, ref,
      {outcome: state.status, revision: retained.revision, cleanupPending: state.cleanupPending,
        physicalCloseConfirmed: retained.physicalCloseConfirmed});
  };
  const readRequestRunStatus = bindNodeRequestRunStatus({
    journal: journal!, requestControl: moon, publicationControl: control,
  });
  const observeRun = ({ref, principalId: actual}: RunObservationInput,
      originalFrame?: JournalObservationFrame, retainFrame?: (frame: JournalObservationFrame) => void) => {
    const authorize = () => {
      if (actual !== principalId || ref.namespaceId !== namespaceId ||
          ref.authorityScopeCid !== authorityScopeCid) throw clientOperationError('RunStateAccessDenied');
      return authorizeRunStateRequest(stateService, {indexKey: ref, principalId: actual, purpose: 'inspect'});
    };
    return readRequestRunStatus({ref, original: originalFrame, retain: retainFrame, authorize,
      async observe(retained, at) {
        const observeControl = journal!.observeRunCancellation(ref, moon, control,
          retained);
        const runId = control.runDefinitionRunId(retained.runDefinition);
        let state: RunObservationProjection;
        let continuation: ReturnType<NonNullable<typeof checkpoints>['effectRunState']> | undefined;
        const committedState = await observeAuthorizedRunState(stateService, {
          indexKey: ref, principalId: actual, purpose: 'inspect',
        });
        if (committedState !== undefined) {
          state = committedState as RunObservationProjection;
        } else {
          if (!Array.isArray(retained.resultNames)) {
            throw new Error('RunStateInventoryUnknown');
          }
          continuation = checkpoints?.effectRunState(runId,
            ref.runDefinitionCid);
          if (continuation?.status === 'succeeded') {
            // A second journal cannot establish Publication Store success.
            // Reobserve the committed index instead of issuing success from
            // the Checkpoint lifecycle alone.
            throw clientOperationError('RunStateObservationChanged');
          }
          if (!dispatchOwner!.live(ref) && !modelResumeFlights.has(ref.runDefinitionCid) &&
              (checkpoints?.journal.hasUnresolvedModelCalls(runId) === true ||
              continuation?.status === 'resuming' &&
              (checkpoints!.hasUnresolvedSourceStart(runId, ref.runDefinitionCid) ||
               checkpoints!.hasUnresolvedEffectTargetStart(runId, ref.runDefinitionCid) ||
               checkpoints!.hasUnresolvedModelStart(runId, ref.runDefinitionCid)))) {
            state = issueInstalledUnpublishedRunState(moon, {runId,
              observedAt: at, resultNames: retained.resultNames,
              dispatchReserved: true, preDispatchFailureConfirmed: false,
              cancelledBeforeStart: false, observedTerminalOutcome: 'none',
              executionUnknown: true}) as RunObservationProjection;
          } else if (continuation !== undefined &&
              continuation.status !== 'running') {
            state = continuation.runState as RunObservationProjection;
          } else {
            const liveExecution = dispatchOwner!.live(ref);
            // A definite pre-Entry refusal can have a settled execution promise
            // while its original stop/cleanup is still being confirmed. Only
            // this exact retained failure uses the pending path. A durable
            // unresolved Entry or claim above still wins.
            const executionUnknown = retained.dispatchReserved &&
              !retained.preDispatchFailureConfirmed &&
              retained.physicalStartReserved !== false &&
              retained.observedTerminalOutcome === null && !liveExecution &&
              !dispatchOwner!.credentialRefusalPending(ref);
            state = issueInstalledUnpublishedRunState(moon, {
              runId, observedAt: at, resultNames: retained.resultNames,
              dispatchReserved: retained.dispatchReserved,
              preDispatchFailureConfirmed:
                retained.preDispatchFailureConfirmed,
              cancelledBeforeStart: retained.cancellationRequested &&
                retained.physicalStartReserved === false,
              observedTerminalOutcome:
                retained.observedTerminalOutcome ?? 'none',
              executionUnknown,
            }) as RunObservationProjection;
          }
        }
        // Only this revision-stable common Owner projection supplies status.
        // Failure DATA cannot select an outcome or confirm a physical stop.
        // Join the same live entry before retirement, or the original journal
        // observation key after it; neither race loses the original diagnosis.
        if (state.status === 'failed' && retained.physicalCloseConfirmed === true &&
            retained.observedTerminalOutcome === 'failed' &&
            state.terminal_error?.code === 'ACTQL_E_UNPUBLISHED_RUN') {
          const message = dispatchOwner!.failureMessage?.(ref);
          if (message !== undefined) state = {...state,
            terminal_error: {...state.terminal_error, message}};
        }
        let projected = false;
        const current = () => {
          if (observeControl()?.revision !== retained.revision) return false;
          if (continuation !== undefined &&
              checkpoints!.effectRunState(runId, ref.runDefinitionCid)?.version !== continuation.version) return false;
          if (state.status === 'running' && !dispatchOwner!.live(ref) &&
              retained.physicalStartReserved === true && !dispatchOwner!.credentialRefusalPending(ref)) return false;
          if (!projected) {
            projectRunObservation(ref, state, retained);
            projected = true;
          }
          return true;
        };
        return {state, current};
    }});
  };
  const cancelEffectContinuation = async (ref: WireRunRef) => {
    if (checkpoints === undefined) return false;
    const retained = journal!.lookupRunDefinition(ref, moon, control);
    if (retained === undefined || !retained.cancellationRequested) {
      return false;
    }
    return cancelNodeRunContinuation({ref, journal: journal!, store: store!, checkpoints, moon, control,
      currentDispatchIdle: () => dispatchOwner!.operation(ref) === undefined &&
        !effectResumeFlights.has(ref.runDefinitionCid) &&
        !modelResumeFlights.has(ref.runDefinitionCid)});
  };
  const continueAcceptedCancellation = async (ref: WireRunRef, accepted: CancellationDecision) => {
    if (accepted.kind === 'already_terminal') return;
    dispatchOwner!.cancel(ref);
    try { await cancelEffectContinuation(ref); }
    finally { void checkpoints?.sweep(); }
  };
  // Request-level cancellation already owns its own pre-Run receipt. Its
  // transfer to a defined Run remains separate from a Client cancel operation.
  const cancelRequestRun = async ({ref, principalId: actual, connection}: HostRequest<'status'>) => {
    if (!hostConnection({principalId: actual, connection, ref})) {
      throw clientOperationError('ClientRunCancellationDenied');
    }
    // Authorization precedes existence queries. A late publication remains a
    // successful Run even if cancellation was accepted while it committed.
    const publicationCommitted =
      await store!.confirmCommittedIndex(ref) !== undefined;
    const retained = journal!.lookupRunDefinition(ref, moon, control);
    if (retained === undefined) throw clientOperationError('ClientRunCancellationDenied');
    const originalRunWire = retained.runAdmissionEvidence?.modelOriginalRunWire;
    if (!publicationCommitted && originalRunWire !== undefined) {
      if (checkpoints === undefined) throw clientOperationError('ModelCancellationJournalUnavailable');
      // The per-call transaction domain wins before the request's independent
      // journal write. A failed second commit is retried without removing the
      // sticky fence; no acknowledgement precedes both durable writes.
      checkpoints.journal.fenceRunCancellation({originalRunWire});
    }
    const accepted = journal!.requestCancellation(ref, {
      currentAuthorization: true, publicationCommitted,
    }, moon, control);
    await continueAcceptedCancellation(ref, accepted);
    observation?.emit('run', 'cancellation_requested', {ref,
      revision: accepted.revision, outcome: (accepted as CancellationDecision & Readonly<{outcome?: string}>).outcome});
    return accepted;
  };
  const cancel = async ({ref, cancelId, expectedRevision, attemptRef, principalId: actual, connection}: HostRequest<'cancel'>) => {
    if (!hostConnection({principalId: actual, connection, ref})) {
      return journal!.recordCancellationAttempt(ref, {attemptRef, cancelId, expectedRevision,
        currentAuthorization: false, publicationCommitted: false}, moon, control);
    }
    const publicationCommitted = await store!.confirmCommittedIndex(ref) !== undefined;
    // Recheck current connection authority after the publication observation.
    // The journal then compares the original revision under its write lock.
    if (!hostConnection({principalId: actual, connection, ref})) {
      return journal!.recordCancellationAttempt(ref, {attemptRef, cancelId, expectedRevision,
        currentAuthorization: false, publicationCommitted: false}, moon, control);
    }
    let recorded;
    try {
      recorded = journal!.recordCancellationAttempt(ref, {
        attemptRef, cancelId, expectedRevision, currentAuthorization: true, publicationCommitted,
        modelCancellationOwner: checkpoints?.journal,
      }, moon, control);
    } catch (cause) {
      // A lost COMMIT acknowledgement can leave an accepted original operation.
      // Observe its exact durable identity before waking the existing stop and
      // continuation owners. Pending or unavailable custody grants no authority
      // to advance cancellation, and the lost reply remains unknown to the SDK.
      let retained;
      try {
        retained = journal!.lookupCancellationOperation({...ref, cancelId, expectedRevision},
          {currentAuthorization: hostConnection({principalId: actual, connection, ref})},
          moon, control);
      } catch { /* Recovery remains with the durable journal and its existing sweep. */ }
      if (retained?.kind === 'found') {
        try { await continueAcceptedCancellation(ref, retained.cancellation); }
        catch { /* Preserve the original unknown reply; cleanup remains owned. */ }
      }
      throw cause;
    }
    if (recorded.kind === 'refused' || recorded.kind === 'conflict') return recorded;
    const accepted = (recorded as AcceptedCancellationAttempt).cancellation;
    if ((recorded as AcceptedCancellationAttempt).recorded) await continueAcceptedCancellation(ref, accepted);
    observation?.emit('run', 'cancellation_requested', {ref,
      revision: accepted.revision, outcome: (accepted as typeof accepted & Readonly<{outcome?: string}>).outcome});
    const {recorded: _recorded, ...outcome} = recorded as AcceptedCancellationAttempt;
    return Object.freeze(outcome);
  };
  const lookupCancellation = ({ref, cancelId, expectedRevision, principalId: actual,
      connection}: HostRequest<'lookup-cancellation'>) => {
    if (!hostConnection({principalId: actual, connection, ref})) {
      throw clientOperationError('ClientCancellationDenied');
    }
    return journal!.lookupCancellationOperation({...ref, cancelId, expectedRevision},
      {currentAuthorization: true}, moon, control);
  };
  // Cancel a request by its ID. For a request this Host held, the
  // cancellation is first made durable on its prepare attempt, so a resume
  // (on this or a later start) cannot start it and hands it to the Run.
  // When the request has a Run (created before or concurrently), the same
  // cancellation is then applied to that Run through its own cancellation,
  // which the physical start reservation observes atomically.
  const cancelRequest = async ({principalId: actual, connection,
    requestId}: HostRequest<'cancel-request'>) => {
    if (!hostConnection({principalId: actual, connection})) {
      throw clientOperationError('ClientRequestCancellationDenied');
    }
    const held = checkpoints?.heldOrigin(requestId)
      ? checkpoints.cancelHeld(requestId) : undefined;
    const existing = journal!.lookupDefinition({namespaceId, authorityScopeCid,
      requestId}, moon, control);
    if (existing !== undefined) {
      const run = await cancelRequestRun({ref: existing.ref, principalId: actual,
        connection});
      void checkpoints?.sweep();
      return {requestId, ref: run.ref, revision: run.revision,
        kind: held?.outcome === 'accepted' && run.kind === 'already_requested'
          ? 'accepted' : run.kind};
    }
    if (held === undefined) {
      throw clientOperationError('ClientRequestNotFound');
    }
    void checkpoints!.sweep();
    return {requestId, kind: held.outcome};
  };
  // Share one settlement reaction per original work Promise. A timed-out
  // waiter removes its own listener without abandoning or retaining the
  // original physical operation. Settlement is only a hint to read again.
  const waitWork = new WeakMap<Promise<unknown>, WaitWork>();
  const subscribeWaitWork = (promise: Promise<unknown> | undefined, wake: () => void) => {
    if (promise === undefined) return () => {};
    let work = waitWork.get(promise);
    if (work === undefined) {
      work = {pending: true, listeners: new Set()};
      waitWork.set(promise, work);
      const settled = () => {
        work!.pending = false;
        for (const listener of work!.listeners) listener();
        work!.listeners.clear();
      };
      promise.then(settled, settled);
    }
    if (work.pending) work.listeners.add(wake);
    return () => work!.listeners.delete(wake);
  };
  const wait = async ({ref, principalId: actual, until, since, signal}: HostRequest<'wait'>) => {
    if (until !== null && until !== 'terminal') {
      throw clientOperationError('InvalidWaitCondition');
    }
    if (since !== null && (!Number.isSafeInteger(since) || since < 0)) {
      throw clientOperationError('InvalidWaitRevision');
    }
    const interruption = () => clientOperationError(
      signal?.reason?.name === 'TimeoutError' ? 'WaitTimeout' : 'WaitAborted');
    if (signal?.aborted) throw interruption();
    const observeStep = async <Value,>(promise: PromiseLike<Value>) => {
      let abort: (() => void) | undefined;
      const interrupted = new Promise<never>((_, reject) => {
        abort = () => reject(interruption());
        signal?.addEventListener('abort', abort, {once:true});
        if (signal?.aborted) abort();
      });
      try { return await Promise.race([promise, interrupted]); }
      finally { signal?.removeEventListener('abort', abort!); }
    };
    // Borrow only the last completed observation of this same wait. Journal
    // still reads current SQL and compares the complete original row on use.
    let originalFrame: JournalObservationFrame;
    const retainFrame = (frame: JournalObservationFrame) => { originalFrame = frame; };
    for (;;) {
      if (signal?.aborted) throw interruption();
      let wake: (() => void) | undefined;
      let timer: ReturnType<typeof setTimeout> | undefined;
      const changed = new Promise<void>(resolve => { wake = resolve; });
      const subscriptions = new Map<Promise<unknown>, () => void>();
      const captureWork = () => {
        for (const promise of [dispatchOwner!.credentialRefusalPending(ref) ? undefined : dispatchOwner!.operation(ref),
          effectResumeFlights.get(ref.runDefinitionCid),
          modelResumeFlights.get(ref.runDefinitionCid)]) {
          if (promise !== undefined && !subscriptions.has(promise)) {
            subscriptions.set(promise, subscribeWaitWork(promise, wake!));
          }
        }
      };
      try {
        // Register before observation so completion during its asynchronous
        // Store read remains latched even when that read still reports pending.
        captureWork();
        // Reuse the original read/authorization owner. A caller timeout does
        // not retire an unfinished Store read or the original physical work.
        const current = await observeStep(observeRun({ref, principalId:actual},
          originalFrame, retainFrame));
        if (signal?.aborted) throw interruption();
        const decision = installedRunWaitDecision(moon, current, since);
        if (decision === 'ready') return current;
        if (decision !== 'pending') throw clientOperationError(decision);
        // Only after the original authorized observation may this wait join
        // the same failed dispatch's cleanup. Abort only ends observation.
        const cleanup = dispatchOwner!.settleCredentialRefusal(ref);
        if (cleanup !== undefined) {
          await observeStep(cleanup as PromiseLike<unknown>);
          if (!dispatchOwner!.credentialRefusalPending(ref)) continue;
        }
        // Also retain work that started during observation. The unchanged
        // fallback observes other-process changes and later local work; neither
        // a notification nor a settled Promise is a completion/cleanup receipt.
        captureWork();
        await observeStep(Promise.race([changed,
          new Promise(resolve => { timer = setTimeout(resolve, 100); })]));
      } finally {
        clearTimeout(timer);
        for (const unsubscribe of subscriptions.values()) unsubscribe();
      }
    }
  };
  const originalSourceFreeRequest = (preparedProgram: object, requestId: string, effectful = false) => {
    let original = sourceFreeRequestIdentities.get(preparedProgram);
    if (original === undefined) {
      const requested = (effectful ? moon.clientProgramEffectRequestIdentity : moon.clientProgramRequestIdentity)(preparedProgram,
        authorityScopeCid, requestId, moon.clientProgramSourceFreeInputIntentCid());
      if (requested === undefined) throw clientOperationError('ClientProgramNeedsInputs');
      original = Object.freeze({requestId, requested: requested as object});
      sourceFreeRequestIdentities.set(preparedProgram, original);
    } else if (original.requestId !== requestId) {
      throw clientOperationError('ForeignInstalledComputeRun');
    }
    return original.requested;
  };
  const requestOf = ({preparedProgram, requestId}: Readonly<{preparedProgram: object; requestId: string}>,
      retainSourceRefusal?: (error: unknown, request: unknown, adapter: unknown, sourceRef: string, selection?: EffectSelectionRefusal['selection']) => void) => {
    prepareSubmit.assertOwned(preparedProgram);
    if (prepareSubmit.kindOf(preparedProgram) === 'effectful') {
      const count = moon.clientProgramEffectAcquisitionCount(preparedProgram);
      const acquired = count > 0;
      const requested = originalSourceFreeRequest(preparedProgram, requestId, true);
      if (count > 0) {
        if (sourceProfile === undefined) throw clientOperationError('ClientProgramNeedsInputs');
        let unsupportedSelection: EffectSelectionRefusal | undefined;
        try {
          selectAcquiredEffectSources({moon, preparedEffect: preparedProgram,
            requestIdentity: requested, sourceProfile,
            registry: registry as Parameters<typeof selectAcquiredEffectSources>[0]['registry'], values, fragment, ordered,
            onUnsupportedSelection(error, selection) {unsupportedSelection = {error, selection};}});
        } catch (cause) {
          const error = clientOperationError('ClientProgramUnsupported', cause);
          // Only the exact inert selector's observed implementation refusal
          // reaches this existing same-candidate receipt. A current/getter or
          // arbitrary provider throw cannot certify pre-I/O nonadmission.
          if ((unsupportedSelection as EffectSelectionRefusal | undefined)?.error === cause) retainSourceRefusal?.(error,
            requested, unsupportedSelection!.selection.adapter,
            unsupportedSelection!.selection.sourceRef!, unsupportedSelection!.selection);
          throw error;
        }
      }
      prepareEffectInferSelection(preparedProgram);
      const resultNames = [];
      for (let index = 0;
        index < moon.clientProgramEffectResultCount(preparedProgram);
        index++) {
        const name = moon.clientProgramEffectResultName(preparedProgram,
          index);
        if (name === undefined) {
          throw new Error('ClientProgramResultMissing');
        }
        resultNames.push(name);
      }
      return {requested, resultNames, acquired, acquisitionCount: count, effectful: true};
    }
    const acquisitionCount = moon.clientProgramAcquisitionCount(preparedProgram);
    // Reuse the actual checked selection retained before Content admission.
    // Selecting again constructs another handle, not the child original bound
    // into this Run's managed preparation.
    const keyedAcquisition = earlyContentPlans.get(preparedProgram)?.keyedAcquisition ??
      (typeof moon.clientProgramSelectSingleKeyedAcquisition === 'function'
        ? checked(moon.clientProgramSelectSingleKeyedAcquisition(preparedProgram)) : undefined);
    const acquired = acquisitionCount > 0;
    let modelCoordinates;
    if (acquired) {
      if (sourceProfile === undefined) throw clientOperationError('ClientProgramNeedsInputs');
      if (acquisitionCount > 2) {
        throw clientOperationError('ClientProgramUnsupported');
      }
      const requested = originalSourceFreeRequest(preparedProgram, requestId);
      modelCoordinates = preparation?.managedModelSourceCoordinates(moon, preparedProgram);
      if (modelCoordinates !== undefined && modelCoordinates.length !== acquisitionCount) {
        throw clientOperationError('InstalledSourcePreparationMismatch');
      }
      const directCoordinates = installedDirectSourceCoordinates(moon, preparedProgram);
      // Every occurrence is selected by its checked requirement before any I/O.
      for (let task = 0; task < acquisitionCount; task++) {
        let unsupportedWholeSource: WholeSourceRefusal | undefined;
        try {
          const coordinates = keyedAcquisition === undefined ? undefined
            : moon.clientProgramKeyedDirectAcquisitionCoordinates(keyedAcquisition);
          const stage = modelCoordinates?.[task][0] ?? runtimeOptionalField(coordinates, 0) ?? directCoordinates[task][0];
          const input = modelCoordinates?.[task][1] ?? runtimeOptionalField(coordinates, 1) ?? directCoordinates[task][1];
          const selectDomain = preparation?.selectManagedDomainSourceInput;
          if (preparation !== undefined && typeof selectDomain !== 'function') {
            throw clientOperationError('NodeManagedRunRuntimeUnavailable');
          }
          const domainSelection = preparation === undefined ? undefined
            : Reflect.apply(selectDomain, preparation, [moon, preparedProgram, requested, stage, input]);
          const selected = domainSelection === undefined
            ? checked(moon.clientProgramSelectInstalledSourceInput(preparedProgram, requested, stage, input))
            : domainSelection;
          const kind = moon.clientProgramSelectedSourceInputKind(selected);
          if (kind !== 'query' && kind !== 'whole-input' ||
              kind === 'whole-input' && keyedAcquisition !== undefined) {
            throw new Error('InstalledSourcePreparationMismatch');
          }
          const sourceRef = moon.clientProgramSelectedSourceInputRef(selected);
          if (kind === 'query' && domainSelection === undefined) {
            const requirement = checked(moon.clientProgramPrepareLocalQueryRequirement(
              preparedProgram, stage, input, registry, values, fragment, ordered));
            if (moon.clientProgramQueryRequirementSourceRef(requirement) !== sourceRef) {
              throw new Error('InstalledSourcePreparationMismatch');
            }
          }
          const adapter = installedSourceFor(sourceProfile, sourceRef);
          if (kind === 'whole-input' && typeof adapter.managedWholeSourceCapacity !== 'function') {
            const cause = new Error('InstalledSourceCapacityUnavailable');
            unsupportedWholeSource = {cause, adapter, sourceRef};
            throw cause;
          }
          if (acquisitionCount === 2 &&
              !installedSourceReadBindings(adapter).includes(sourceRef)) {
            throw new Error('InstalledMultiSourceUnsupported');
          }
        } catch (cause) {
          // Report only the boundary and typed discriminants: acquisition
          // bodies and authenticated source materials are not diagnostics.
          diagnostic('acquisition_preparation_rejected', {boundary: 'query_requirement',
            task, code: (cause as SourceRefusal).code, issueTag: runtimeTag((cause as SourceRefusal).cause),
            requirementTag: runtimeTag(runtimeOptionalField((cause as SourceRefusal).cause, 0))});
          const error = clientOperationError('ClientProgramUnsupported', cause);
          // Only this original static implementation selection can issue the
          // same-candidate refusal. No reader, Model/Content or Run has begun.
          if (unsupportedWholeSource?.cause === cause &&
              !inferSelections.has(preparedProgram) &&
              moon.clientProgramSerializationOccurrences(preparedProgram).length === 0) {
            retainSourceRefusal?.(error, requested,
              unsupportedWholeSource!.adapter, unsupportedWholeSource!.sourceRef);
          }
          throw error;
        }
      }
      if (keyedAcquisition !== undefined) {
        const facts = checked(moon.clientProgramKeyedAcquisitionSourceEvidenceFacts(keyedAcquisition)) as readonly [string, ...unknown[]];
        if (typeof installedSourceFor(sourceProfile, facts[0]).prepareKeyed !== 'function') {
          throw clientOperationError('ClientProgramUnsupported');
        }
      }
    }
    // Static ModelTask admission cannot authorize a model call. Until the
    // installed dependency/dispatch route is present, refuse before admitting
    // a Run rather than sending this acquisition into a Values fallback.
    // Bind this SAME nominal Request before the immutable Model inventory can
    // refuse. The failed path must not issue a replacement identity later.
    const requested = originalSourceFreeRequest(preparedProgram, requestId);
    const inventory = moon.clientProgramComposedInferOccurrences(preparedProgram);
    const occurrences = runtimeIsOkRequired(inventory) ? runtimeField(inventory, 0) as readonly unknown[] : [];
    if (occurrences.length > 1) {
      // Funded preparation already retained this SAME Program's ordered
      // components. Submit consumes them after adoption without re-reading
      // Model contracts or constructing another Graph under that old borrow.
      prepareComposedInferSelection(preparedProgram, occurrences, modelCoordinates);
    // The single occurrence can still belong to a multi-task/multi-Source
    // graph. Keep its compiler-owned identity instead of falling back to the
    // legacy single-task step lookup, which would miss that Model boundary.
    } else prepareInferSelection(preparedProgram, occurrences[0], true, modelCoordinates);
    const resultNames = [];
    for (let index = 0;
      index < moon.clientProgramResultCount(preparedProgram); index++) {
      const name = moon.clientProgramResultName(preparedProgram, index);
      if (name === undefined) throw new Error('ClientProgramResultMissing');
      resultNames.push(name);
    }
    return {requested, resultNames, acquired, acquisitionCount, keyedAcquisition, effectful: false};
  };
  const modelSourceOccurrence = (prepared: object, index: number) => {
    const coordinates = inferSelections.get(prepared)?.sourceCoordinates?.[index];
    return coordinates === undefined ? undefined
      : Object.freeze({stage: coordinates[0], input: coordinates[1], task: coordinates[2]});
  };
  const prepareAcquisition = async (preparedProgram: unknown, sourceAccess?: SourceAccess,
      occurrence?: AcquisitionOccurrence, preparedSource?: Parameters<AcquireSource>[3]): Promise<PreparedAcquisition> => {
    occurrence ??= modelSourceOccurrence(preparedProgram as object, 0) ?? directSourceOccurrence(preparedProgram as object, 0);
    const requestIdentity = sourceFreeRequestIdentities.get(preparedProgram as object)?.requested;
    if (requestIdentity === undefined) throw clientOperationError('ClientProgramNeedsInputs');
    const original = await prepareInstalledAcquisition({preparedProgram, registry, values, fragment, ordered,
      sourceAccess, occurrence, requestIdentity,
      ...(preparedSource === undefined ? {} : {preparedSource}),
      requireImmediateReadAuthorization: checkpoints === undefined}, diagnostic);
    return original.prepared;
  };
  const prepareAcquisitions = async (preparedProgram: object): Promise<readonly PreparedAcquisitionMember[]> => {
    const result = [];
    for (let task = 0; task < moon.clientProgramAcquisitionCount(preparedProgram); task++) {
      const occurrence = modelSourceOccurrence(preparedProgram, task) ?? directSourceOccurrence(preparedProgram, task);
      const prepared = await prepareAcquisition(preparedProgram, undefined, occurrence);
      // A held read has no selection before approval. Once authorized, keep
      // either typed acquisition owner; shared ledger admission happens before
      // dispatch and the provider rechecks this exact occurrence's read gate.
      if (prepared.selection !== undefined) {
        try { capturedDuckDBConfiguration(prepared); }
        catch (cause) { throw clientOperationError('ClientProgramUnsupported', cause); }
      }
      const adapter = installedSourceFor(sourceProfile, prepared.checkedSource.sourceRef);
      result.push(Object.freeze({occurrence, prepared, adapter, sourceAccess: adapter.sourceAccess}));
    }
    return Object.freeze(result);
  };
  const acquisitionDescriptor = (prepared: PreparedAcquisition) => ({checkedSource: prepared.checkedSource,
    readTuple: prepared.readTuple, physicalBinding: prepared.physicalBinding});
  const sourceDescriptors = ordinarySourceDescriptors<AcquisitionOccurrence, PreparedAcquisition>;
  const installationBinding = (adapter: BoundAcquisitionAdapter) => ({connectorId: adapter.connectorBindings[0].connectorId,
    connectorRegistration: adapter.connectorRegistration, connectorRevision: adapter.connectorRevision,
    bindingCid: adapter.connectorBindings[0].bindingCid});
  const keyedDescriptors = (preparedSource: PreparedAcquisition, keyedSource: PreparedKeyedSource) => [
    {...keyedSource.directOccurrence, ...acquisitionDescriptor(preparedSource),
      installationBinding: installationBinding(keyedSource.directAdapter)},
    {...keyedSource.occurrence, ...acquisitionDescriptor(keyedSource.prepared),
      installationBinding: installationBinding(keyedSource.adapter)},
  ];
  const prepareKeyedSources = async (preparedProgram: object, keyedAcquisition: unknown, requestIdentity: unknown):
      Promise<{preparedSource: PreparedAcquisition; keyedSource: PreparedKeyedSource}> => {
    const coordinates = moon.clientProgramKeyedDirectAcquisitionCoordinates(keyedAcquisition);
    if (coordinates === undefined) throw clientOperationError('ClientProgramUnsupported');
    const directOccurrence = Object.freeze({stage: runtimeField(coordinates, 0) as number, input: runtimeField(coordinates, 1) as number, task: runtimeField(coordinates, 2) as number});
    const preparedSource = await prepareAcquisition(preparedProgram, undefined, directOccurrence);
    const directAdapter = installedSourceFor(sourceProfile, preparedSource.checkedSource.sourceRef);
    const facts = checked(moon.clientProgramKeyedAcquisitionSourceEvidenceFacts(keyedAcquisition)) as readonly [string, ...unknown[]];
    const adapter = installedSourceFor(sourceProfile, facts[0]);
    const selected = await adapter.prepareKeyed!({preparedProgram, keyedAcquisition, requestIdentity}) as Awaited<
      ReturnType<NonNullable<InstalledHostSourceMember['prepareKeyed']>>> & Pick<PreparedKeyedSource, 'prepared' | 'occurrence'>;
    return {preparedSource, keyedSource: Object.freeze({...selected, adapter: adapter as InstalledHostSourceMember & ContentKeyedSource['adapter'],
      sourceAccess: adapter.sourceAccess, acquisition: keyedAcquisition, requestIdentity,
      directOccurrence, directAdapter: directAdapter as PreparedKeyedSource['directAdapter']})};
  };
  const sourceInventory = (sources: readonly PreparedAcquisitionMember[] | undefined,
      preparedSource: PreparedAcquisition | undefined, keyedSource: PreparedKeyedSource | undefined) => keyedSource !== undefined
    ? canonicalValueJson({version: 'actql-client-keyed-source-inventory/0.1', environmentCid: evidenceCid,
      acquisitions: keyedDescriptors(preparedSource!, keyedSource)}, {dataKeys: true})
    : sources?.length === 2 ? (() => {
      const acquisitions = sourceDescriptors(sources);
      const bound = acquisitions.every(item => item.installationBinding !== undefined);
      const value = {version: bound ? BOUND_SOURCE_INVENTORY
        : 'actql-client-source-inventory/0.1', environmentCid: evidenceCid, acquisitions};
      return bound ? canonicalValueJson(value, {dataKeys: true}) : canonicalJson(value);
    })() : undefined;
  const captureSubmission = (submission: EmbeddedSubmission, resultNames: readonly string[], preparedSource?: PreparedAcquisition,
      preparedSources?: readonly PreparedAcquisitionMember[], keyedSource?: PreparedKeyedSource) => ({
    version: keyedSource !== undefined ? 'actql-remote-keyed-source-submission/0.1'
      : preparedSources?.length === 2
      ? (sourceDescriptors(preparedSources).every(item => item.installationBinding !== undefined)
        ? BOUND_SOURCE_SUBMISSION : 'actql-remote-multi-source-submission/0.1')
      : 'actql-remote-captured-submission/0.1',
    requestId: submission.requestId, principalId: submission.principalId,
    connection: submission.connection, kind: submission.kind, input: submission.input,
    parameters: submission.parameters, resultNames,
    ...capturedUpdateOriginal(submission),
    ...(submission.submission === undefined ? {} : {submission: submission.submission}),
    ...(keyedSource !== undefined ? {acquisitions: keyedDescriptors(preparedSource!, keyedSource)}
      : preparedSources?.length === 2 ? {acquisitions: sourceDescriptors(preparedSources)}
      : preparedSource === undefined ? {} : {acquisition: acquisitionDescriptor(preparedSource)}),
  } as HeldCapturedRequest);
  const planFor = ({preparedProgram, requestId}: Readonly<{preparedProgram: object; requestId: string}>,
    retainedDefinitionWire?: string, requestIdentity?: unknown, keyedOriginal?: unknown, constructingModel?: EarlyModelOriginal,
    retainInferMaterials = false) => {
    prepareSubmit.assertOwned(preparedProgram);
    const earlyMock = earlyMockInferPlans.get(preparedProgram);
    if (constructingModel !== undefined && (earlyMock !== constructingModel ||
        !constructingModel.selecting || constructingModel.plan !== undefined)) {
      throw clientOperationError('ForeignInstalledModelPreparation');
    }
    if (earlyMock !== undefined && earlyMock !== constructingModel) {
      if (earlyMock.plan === undefined) throw clientOperationError('InstalledModelPlanSelectionPending');
      if (earlyMock.requestId !== requestId || retainedDefinitionWire !== undefined &&
          retainedDefinitionWire !== earlyMock.plan.runDefinition.wire) {
        throw clientOperationError('ForeignInstalledMockModelRun');
      }
      return earlyMock.plan;
    }
    const earlyContent = earlyContentPlans.get(preparedProgram);
    if (earlyContent !== undefined) {
      if (earlyContent.requestId !== requestId || retainedDefinitionWire !== undefined &&
          retainedDefinitionWire !== earlyContent.plan.runDefinition.wire) {
        throw clientOperationError('ForeignInstalledContentRun');
      }
      return earlyContent.plan;
    }
    const restored = prepareSubmit.originalInferRun(preparedProgram) as RestoredInferOriginal | undefined;
    if (restored !== undefined) {
      return restoreInferTaskRunAdmission({control, preparedProgram, restored, requestIdentity});
    }
    const common = {...installedRunAdmissionOriginals(preparedProgram, requestIdentity),
      requestId, storeAuthorityCid, retainedDefinitionWire};
    const infer = inferSelections.get(preparedProgram);
    if (infer !== undefined) return compileSelectedInfer(common, infer, retainInferMaterials);
    if (moon.clientProgramSerializationOccurrences(preparedProgram).length !== 0) {
      try {
        return serializationTaskRunAdmission({...common,
          resultDataPolicy: installedResultDataPolicy,
          prepareSerializationGraph: preparation === undefined ? undefined :
            (options, intermediate) => preparation.prepareManagedContentGraph(
              moon, preparedProgram, options, intermediate),
          compileSerialization: graph => keyedOriginal === undefined
            ? preparation?.prepareManagedContentCompilation?.(moon, preparedProgram, graph)
            : preparation === undefined ? undefined : runContent.prepareManagedKeyedCompilation({
              preparedProgram, request: requestIdentity,
              serializationGraph: graph as Parameters<ReturnType<typeof installNodeContentRun>['prepareManagedKeyedCompilation']>[0]['serializationGraph'],
              keyedAcquisition: keyedOriginal}),
        });
      } catch (cause) {
        diagnostic('content_preparation_rejected', {boundary: 'task_compilation',
          code: (cause as SourceRefusal).code, cause: (cause as SourceRefusal).cause ?? cause});
        throw clientOperationError('ClientProgramUnsupported', cause);
      }
    }
    return sourceProfile !== undefined &&
      moon.clientProgramAcquisitionCount(preparedProgram) > 0
      ? acquiredTaskRunAdmission(common)
      : moon.clientProgramRequiresTaskCompilation(preparedProgram)
        ? sourceFreeTaskPlan(common)
        : sourceFreeValuesPlan(common);
  };
  const modelPlanBindingsFor = (prepared: unknown, compiled: unknown, definition: {identity: string}): ModelPlanBindings | undefined => {
    const bindings = selectedModelPlanRows(moon, inferSelections.get(prepared as object));
    if (bindings === undefined) return undefined;
    const compiledPlanCid = (compiled as Readonly<{compiledPlan: Readonly<{identity: string}>}>).compiledPlan.identity;
    return Object.freeze({runDefinitionCid: definition.identity, compiledPlanCid, bindings});
  };
  // Admit (or look up) the request's Run Definition: the durable Run.
  type HeldAdmission = {plan?: ReturnType<typeof planFor>; preparedSource?: PreparedAcquisition;
    preparedSources?: readonly PreparedAcquisitionMember[]; keyedSource?: PreparedKeyedSource; sampleProfile?: string};
  type IssuedAdmission = Awaited<ReturnType<Parameters<ClientJournal['admitOrLookupDefinition']>[1]['issueDefinition']>>;
  type IssuedAdmissionDraft = {-readonly [Key in keyof IssuedAdmission]: IssuedAdmission[Key]};
  const admitDefinition = async (submission: EmbeddedSubmission, requested: unknown,
    resultNames: readonly string[], held: HeldAdmission) => {
    const accepted = await journal!.admitOrLookupDefinition(requested, {
      namespaceId, lookupExpiresAt: plus(now(), 7 * 24 * 60 * 60 * 1000),
      submission: submission.submission,
      resultNames, sourceInventory: sourceInventory(held.preparedSources, held.preparedSource, held.keyedSource),
      issueDefinition: () => {
        held.plan = planFor(submission, undefined, requested);
        if (held.plan.kind === 'infer') {
          // Retain the complete original compiler inventory at first admission.
          // Absence never authorizes a cold reconstruction or a new Source read.
          const originalInferRun = held.plan.serializationGraph !== undefined
            ? undefined : held.plan.originalInferRun;
          if (held.plan.serializationGraph === undefined && originalInferRun === undefined) {
            throw clientOperationError('InstalledModelOperationalAdmissionUnavailable');
          }
          const modelPlanBindings = modelPlanBindingsFor(submission.preparedProgram,
            held.plan.compiled, held.plan.runDefinition);
          return {
            runDefinition: held.plan.runDefinition,
            ...(originalInferRun === undefined ? {} : {originalInferRun}),
            runAdmissionEvidence: {
              ...control.captureCheckedClientRunObservation(held.plan.compiled, held.plan.runDefinition),
              modelOriginalRunWire: originalModelRunWire(held.plan.compiled,
                held.plan.runDefinition),
              ...(modelPlanBindings === undefined ? {} : {modelPlanBindings}),
              ...(held.preparedSources?.length === 2 || held.keyedSource !== undefined ? {
                sourceInventory: sourceInventory(held.preparedSources, held.preparedSource, held.keyedSource)} : {}),
            }};
        }
        if (held.plan.kind === 'serialization') return {
          runDefinition: held.plan.runDefinition,
          runAdmissionEvidence: {
            ...control.captureCheckedClientRunObservation(held.plan.compiled, held.plan.runDefinition),
            ...(held.preparedSources?.length === 2 || held.keyedSource !== undefined ? {
              sourceInventory: sourceInventory(held.preparedSources, held.preparedSource, held.keyedSource),
            } : {})}};
        if (held.preparedSources?.length === 2 || held.keyedSource !== undefined) {
          const compiled = sourceFreePlanExecutionOwner(held.plan)?.compiled;
          const issued: IssuedAdmissionDraft = {
            runDefinition: held.plan.runDefinition,
            runAdmissionEvidence: {
              ...control.captureCheckedClientRunObservation(compiled, held.plan.runDefinition),
              sourceInventory: sourceInventory(held.preparedSources, held.preparedSource, held.keyedSource)},
            originalPlan: sourceFreePlanOriginal(held.plan)};
          const explanation = sourceFreePlanExplanation(held.plan);
          if (explanation !== undefined) issued.originalExplanation = explanation;
          return issued;
        }
        if (sourceFreeValuesAdmissionEvidence(held.plan) !== undefined) {
          const compiled = sourceFreePlanExecutionOwner(held.plan)?.compiled;
          const observation = control.captureCheckedClientRunObservation(compiled, held.plan.runDefinition);
          const issued: IssuedAdmissionDraft = {
            runDefinition: held.plan.runDefinition,
            runAdmissionEvidence: held.sampleProfile === undefined ? observation :
              {...observation, debugEntryProfileWire: held.sampleProfile},
            originalPlan: sourceFreePlanOriginal(held.plan)};
          const explanation = sourceFreePlanExplanation(held.plan);
          if (explanation !== undefined) issued.originalExplanation = explanation;
          return issued;
        }
        return held.plan.runDefinition;
      },
    }, moon, control).catch(cause => {
      if (cause?.code === 'ClientRequestSourceInventoryMismatch') {
        // Caller input identity is unchanged. This Host cannot start the
        // retained Run against a different physical acquisition inventory.
        throw clientOperationError('ClientRunStartDenied', cause);
      }
      throw cause;
    });
    return accepted;
  };
  // Composition installs one owner for dispatch, cancellation, stop, and
  // cleanup. Checkpoint and HTTP paths share this owner.
  const observed = diagnostic;
  const runContent = installContentRunner({
    registry, values, fragment, ordered, namespaceId, authorityScopeCid, storeAuthorityCid,
    authorize: actual => hostConnection({principalId: actual, connection: {mode, owner: mode}}),
    assertRunCurrent: preparation.assertContentRunCurrent.bind(preparation),
  });
  function prepareInstalledRequestModelRun(submission: ModelRunSubmission, requested: unknown,
      selection: EmbeddedInferSelection) {
    return prepareInstalledModelRun(submission, requested, selection, original =>
      planFor(submission, undefined, requested, undefined, original, true) as InstalledInferPlan,
    runContent.prepareModelRun);
  }
  const runInfer = installNodeInferRun({moon, core: runtimeCore(moon), fragment, ordered,
    registry, values, selections: inferSelections, namespaceId, authorityScopeCid,
    storeAuthorityCid, now, modelController, inferEvidence: evidenceConfiguration,
    checkpoints, prepareAcquisition, prepareRetainedAcquisition, prepareRetainedCaptureAcquisition, runContent,
    prepareModelRecoveryPlan: prepareInstalledModelRecovery as NonNullable<InferRunInstall['prepareModelRecoveryPlan']>,
    prepareOriginalModelRun(prepared, plan, selection) {
      const early = earlyMockInferPlans.get(prepared as object);
      if (early === undefined || early.plan !== plan || early.model === undefined) {
        throw clientOperationError('InstalledModelOperationalAdmissionUnavailable');
      }
      return prepareInstalledRequestModelRun({preparedProgram: prepared as object, requestId: early.requestId!},
        early.requested, selection as EmbeddedInferSelection) as LocalModelPlan & ReturnType<NonNullable<InferRunInstall['prepareOriginalModelRun']>>;
    },
    prepareOriginalMockRun,
    prepareKeyedRecovery: async ({preparedProgram, plan, submission}) => {
      // Reuse the declared pre-acquisition Run envelope; reopening input does
      // not list files, obtain keyed rows, fabricate Source completion or create
      // a separate restoration Ledger. The original Model root and generated
      // Content prefix each derive their own checked finite envelope.
      const acquisition = checked(moon.clientProgramSelectSingleKeyedAcquisition(preparedProgram));
      const requestIdentity = moon.clientProgramRequestIdentity(preparedProgram,
        authorityScopeCid, (submission as EmbeddedSubmission).requestId, moon.clientProgramSourceFreeInputIntentCid());
      if (acquisition === undefined || requestIdentity === undefined) {
        throw new Error('InstalledCapturedContentSelectionUnavailable');
      }
      const {preparedSource, keyedSource} = await prepareKeyedSources(preparedProgram, acquisition, requestIdentity);
      const capacity = keyedSource.adapter.keyedLedgerCapacity(acquisition);
      const prepareLedger = plan.serializationGraph === undefined ? runInfer.prepareKeyedLedger
        : runContent.prepareKeyedLedger;
      const ledger = prepareLedger({preparedProgram, plan,
        direct: keyedSource.directAdapter.ledgerCapacity(preparedSource), acquisition,
        capacity, capturedContent: true});
      return {keyedSource, ledger};
    },
    sourceAccessFor: prepared => installedSourceFor(sourceProfile, (prepared as PreparedAcquisition).checkedSource.sourceRef).sourceAccess,
    sourceAdapterFor: prepared => installedSourceFor(sourceProfile, (prepared as PreparedAcquisition).checkedSource.sourceRef),
    faultInjection: authorization?.faultInjection,
    computeConfigurations: {local: localSnapshotConfiguration}});
  const prepareDebugEntryResume = installNodeRelationSampleDebugEntry(moon,
    () => observeInstalledAccount(moon, authorization, accountConstruction),
    hostConnection, authorization?.siteKey ?? 'actql-remote-host', {journal, control, now});
  dispatchOwner = installNodeClientDispatchOwner({moon, control: control as DispatchInstallation['control'],
    journal: journal!, store: store!, checkpoints, startRun, hostConnection, beforeDispatch,
    observed, prepareAcquisition, planFor: planFor as DispatchInstallation['planFor'],
    sourceProfile: sourceProfile as DispatchInstallation['sourceProfile'], registry, values,
    faultInjection: authorization?.faultInjection,
    fragment, ordered, namespaceId, authorityScopeCid, storeAuthorityCid, now,
    runInfer: runInfer as DispatchInstallation['runInfer'], runContent: runContent as DispatchInstallation['runContent'], retainedRelationOutput, observation,
    assertInstalledModelPreflight: prepared => assertInstalledModelPreflight(inferSelections.get(prepared as object)),
    preparationCustody: localPreparationCustody,
    beforePublication: prepared => preparation.managedComputeReservePublication(moon, prepared as object),
    authorizeLogicalObservation: bindInstalledLogicalObservationAuthorization(hostConnection, authorizeLocalRunImmediate),
    prepareSampleStart: installNodeRelationSampleStart(moon,
      () => observeInstalledAccount(moon, authorization, accountConstruction),
      hostConnection, authorization?.siteKey ?? 'actql-remote-host'),
    prepareDebugEntryResume,
    authorizeSampleCapture: ({principalId: actual, connection, ref}) => {
      const selected = {principalId: actual, connection, ref};
      const facts = {principalId: actual, indexKey: ref};
      return hostConnection(selected) &&
        authorizeLocalRunImmediate(facts, undefined) === true &&
        sampleCaptureImmediate(facts) === true;
    },
    managedComputeRequired: true,
    computeConfigurations: {local:localSnapshotConfiguration}});
  const startDispatch = dispatchOwner.start;
  const restoreEffectManagedPreparation = async (ref: WireRunRef, signal?: AbortSignal):
      Promise<Readonly<{managedEffect: EffectPlanRun; original?: RestoredEffectOriginal}>> => {
    const retained = journal!.lookupRunDefinition(ref, moon, control);
    if (retained === undefined || typeof retained.requestId !== 'string') {
      throw clientOperationError('EffectRecoveryRequestMismatch');
    }
    const owned = journal!.lookupOwnedDefinition({namespaceId, authorityScopeCid,
      requestId: retained.requestId, runDefinitionCid: ref.runDefinitionCid}, moon, control);
    if (owned?.runDefinition?.identity !== ref.runDefinitionCid) throw clientOperationError('EffectRecoveryRequestMismatch');
    const selected = preparation.retainedEffectManagedPlan(moon, owned.requestIdentity, owned.runDefinition);
    if (selected !== undefined) return Object.freeze({managedEffect: selected});
    if (owned.runAdmissionEvidence?.updateTargetRunOriginal === undefined &&
        typeof owned.runAdmissionEvidence?.effectOriginalRunWire !== 'string') {
      throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
    }
    const originalSubmittedIntent = journal!.originalSubmittedIntent(owned.requestIdentity,
      {namespaceId}, moon, control);
    if (originalSubmittedIntent === undefined) throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
    originalSubmittedIntent.assertCurrent();
    const materialWire = owned.runAdmissionEvidence.updateTargetRunOriginal?.materialsWire ??
      owned.runAdmissionEvidence.effectOriginalRunWire;
    return withRetainedEffectPreparation(retained.requestId, signal, originalSubmittedIntent.intent, materialWire,
      async prepared => {
        const original = await effectRun!.restoreRetainedPreparation({prepared, identity: owned.requestIdentity,
          namespaceId, ref, originalSubmittedIntent});
        return Object.freeze({managedEffect: preparation.effectManagedPlanRun(moon, prepared, owned.requestIdentity), original});
      });
  };
  const recoverEffectCapture = (ref: WireRunRef, signal: AbortSignal | undefined, managed?: EffectPlanRun,
      retainRecoveryResources?: EffectRecoveryOptions['retainRecoveryResources'], boundOriginal?: RestoredEffectOriginal,
      signing = false) => {
    // An existing live Request already owns this exact compiler. Its saved
    // material admission must bind that original instead of compiling again.
    // A wire-only cold restoration still needs its own funded continuation.
    const originalCompilation = managed?.definitionOriginal?.compilation;
    if (managed !== undefined && originalCompilation === undefined) {
      throw clientOperationError('ForeignInstalledEffectManagedRun');
    }
    const retained = journal!.lookupRunDefinition(ref, moon, control);
    if (retained === undefined || typeof retained.requestId !== 'string') {
      throw new Error('EffectRecoveryRequestMismatch');
    }
    const requestId = retained.requestId;
    return recoverAdmittedEffectRun({requests: journal!, store: store!,
      key: {namespaceId, authorityScopeCid, requestId,
        runDefinitionCid: ref.runDefinitionCid}, principalId,
      contractLimits: localContractLimits, signal,
      retainRecoveryResources,
      prepareRecoveryResources: options => {
        if (typeof preparation?.prepareEffectCaptureRecovery !== 'function') {
          throw clientOperationError('EffectRecoveryResourcesUnavailable');
        }
        return preparation.prepareEffectCaptureRecovery(moon, options.requestIdentity,
          options.runDefinition, options.contractLimits, managed,
          options.assertOriginalCurrent, options.retain);
      },
      restoreOriginal: (saved, requestIdentity) => {
        if (boundOriginal !== undefined) {
          // This operation just admitted the full materials while constructing
          // this SAME managed Plan. Keep its original outputs, not a second
          // parser/codec/compiler pass. Fresh Journal/current fences remain.
          if (managed === undefined || boundOriginal.prepared !== managed.prepared ||
              boundOriginal.compilation !== originalCompilation ||
              boundOriginal.allowed !== managed.definitionOriginal!.allowed ||
              boundOriginal.definition !== managed.definitionOriginal!.definition ||
              moon.clientRequestRelation(boundOriginal.identity, requestIdentity) !== 1 ||
              boundOriginal.runDefinition.identity !== saved.runDefinition.identity ||
              moon.strategyRunEvidenceJson(moon.clientProgramAllowedEffectRunPrepared(boundOriginal.allowed)) !== saved.runAdmissionEvidence!.prepared ||
              moon.strategyRunEvidenceJson(moon.clientProgramAllowedEffectRunAuthorization(boundOriginal.allowed)) !== saved.runAdmissionEvidence!.authorization) {
            throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
          }
          boundOriginal.originalSubmittedIntent.assertCurrent();
          return boundOriginal;
        }
        const original = saved.runAdmissionEvidence?.updateTargetRunOriginal;
        let restored: EffectRestoration = original === undefined ? {} : updateTargetOriginals!.restoreRun(
          original, saved.runDefinition, requestIdentity, originalCompilation, managed?.prepared);
        if (original === undefined && managed?.definitionOriginal !== undefined) {
          // The live Request already owns these admitted materials. Ordinary
          // STORE recovery needs the same allowed compilation too, even when
          // its submitted intent did not request commit-stop signing.
          const current = managed.definitionOriginal;
          if (current.prepared !== managed.prepared || current.compilation !== originalCompilation ||
              current.allowed === undefined || current.definition === undefined ||
              moon.clientRequestRelation(current.identity, requestIdentity) !== 1 ||
              moon.strategyPublicationContractIdentity(current.definition) !== saved.runDefinition.identity ||
              moon.strategyRunEvidenceJson(moon.clientProgramAllowedEffectRunPrepared(current.allowed)) !==
                saved.runAdmissionEvidence!.prepared ||
              moon.strategyRunEvidenceJson(moon.clientProgramAllowedEffectRunAuthorization(current.allowed)) !==
                saved.runAdmissionEvidence!.authorization) {
            throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
          }
          restored = current;
        }
        const originalSubmittedIntent = journal!.originalSubmittedIntent(requestIdentity,
          {namespaceId}, moon, control);
        const requestedStop = originalSubmittedIntent !== undefined &&
          moon.clientSubmittedIntentRequestsCommitStop(originalSubmittedIntent.intent);
        // The signer has already selected the exact open Effect Checkpoint.
        // Its typed original is needed for both ways that review can arise.
        if (originalSubmittedIntent !== undefined &&
            (signing || requestedStop)) {
          if (restored.materials === undefined) {
            const wire = saved.runAdmissionEvidence?.effectOriginalRunWire;
            if (typeof wire !== 'string' || updateTargetOriginals === undefined) {
              throw clientOperationError(requestedStop
                ? 'RequestedEffectStopOriginalUnavailable' : 'LocalSigningOriginalConflict');
            }
            restored = updateTargetOriginals.restoreEffectMaterials(wire,
              saved.runDefinition, requestIdentity, originalCompilation, managed?.prepared);
          }
          if (moon.strategyRunEvidenceJson(moon.clientProgramAllowedEffectRunPrepared(restored.allowed)) !==
                saved.runAdmissionEvidence!.prepared ||
              moon.strategyRunEvidenceJson(moon.clientProgramAllowedEffectRunAuthorization(restored.allowed)) !==
                saved.runAdmissionEvidence!.authorization) {
            throw new Error('EffectRecoveryOriginalSelectionUnavailable');
          }
        }
        originalSubmittedIntent?.assertCurrent();
        // A live Plan retains its own original Request. The independently
        // readmitted Journal Request confirms that identity; it cannot replace
        // the physical owner's nominal handle during same-Host recovery.
        if (managed !== undefined && (managed.closed ||
            managed.definitionOriginal?.identity !== managed.request ||
            restored.prepared !== managed.prepared ||
            restored.compilation !== originalCompilation ||
            moon.clientRequestRelation(managed.request, requestIdentity) !== 1)) {
          throw clientOperationError('EffectRecoveryOriginalSelectionUnavailable');
        }
        return Object.freeze({...restored,
          ...(managed === undefined ? {} : {identity: managed.request}), originalSubmittedIntent});
      },
      authorizeEvidenceRead: binding => hostConnection({principalId,
        connection: {mode, owner: mode}, ref}) &&
        binding.namespaceId === namespaceId &&
        binding.authorityScopeCid === authorityScopeCid &&
        binding.requestId === requestId &&
        binding.runDefinitionCid === ref.runDefinitionCid &&
        binding.storeAuthorityCid === storeAuthorityCid},
    async () => moon);
  };
  const answerLocalCheckpoint: LocalCheckpointAnswer = (summary, decision, signal) => {
    assertProjectRuntime();
    if (mode !== 'local' || mockAccount === undefined ||
        mockAccount.reviewer === undefined || checkpoints === undefined) {
      throw clientOperationError('CheckpointSignerUnavailable');
    }
    preparation.assertResultPublicationCurrent();
    if (localCheckpointAnswer === undefined) {
      localSigningMetadata ??= runtimeCore(moon).localSigningMetadata();
      localCheckpointAnswer = createLocalCheckpointAnswer({moon, checkpoints, mockAccount, store: store!,
        authorityScopeCid, principalId, metadata: localSigningMetadata,
        assertCurrent() {
          assertProjectRuntime(); preparation.assertResultPublicationCurrent();
        },
        loadRunOriginal: createLocalSigningOriginalReader<EffectPlanRun, RestoredEffectOriginal,
          Parameters<ClientJournal['lookupRunDefinition']>[1], typeof control,
          NonNullable<ReturnType<ClientJournal['lookupRunDefinition']>>, RecoveredEffect>({
          namespaceId, authorityScopeCid, moon, control, journal: journal!,
          restoreEffectManagedPreparation, recoverEffectCapture, localSigningRecoveries,
          assertCurrent() {assertProjectRuntime(); preparation.assertResultPublicationCurrent();},
          releaseLocalSigningRecovery, clientOperationError})});
    }
    return localCheckpointAnswer(summary, decision, signal);
  };
  const openEffectTargetReads = async (facts: TargetReadFacts, {signal, resume, activeResume, journalPort,
    allowDefer = true,
    observeCancellation = journal!.observeRunCancellation(facts.ref, moon, control)}: EffectTargetReadOriginals = {}) => {
    const selected = installedEffect === undefined ? effectInstallation : selectedInstalledEffect(facts);
    const assertCurrent = () => {
      facts.assertUpdateSelectionCurrent?.();
      if (observeCancellation()?.cancellationRequested !== false) {
        throw Object.assign(new Error('ClientRunCancellationRequested'),
          {code: 'ClientRunCancellationRequested'});
      }
      activeResume?.assertCurrent();
    };
    if (facts.updateTargetSelections !== undefined) assertCurrent();
    if (typeof selected.targetReadInventory !== 'function') return undefined;
    return effectTargetReadContinuation({checkpoints,
      ...(installedEffect?.effects === undefined ? {} : {
        effectTargetAuthority: selected.targetReadAuthorization}),
      runId: control.runDefinitionRunId(facts.runDefinition),
      runDefinitionCid: facts.ref.runDefinitionCid,
      unitId: moon.clientProgramEffectCompilationUnitId(facts.compilation),
      declaredResults: moon.clientProgramEffectCompilationResultNames(facts.compilation),
      submission: effectSubmissions.get(facts.prepared),
      inventory: selected.targetReadInventory({...facts, moon,
        ...(facts.updateTargetSelections === undefined ? {} : {assertUpdateSelectionCurrent: assertCurrent})}), principalId,
      signal, resume: resume as TargetReadOptions['resume'], allowDefer, journalPort,
      ...(facts.updateTargetSelections === undefined ? {} : {
        assertOriginalCurrent: assertCurrent,
      }),
      assertCurrent,
    });
  };
  const executeEffectComputation = (facts: EffectExecutionFacts, sourceResume?: SourceReadResume,
      targetResume?: SourceReadResume, modelResume?: ModelEffectResume): ReturnType<EffectExecute> => {
    const activeResume = sourceResume ?? targetResume ?? modelResume;
    // This original continuation shares only immutable row admission. Every
    // probe still selects current storage; target and resume gates stay live.
    const observeCancellation = journal!.observeRunCancellation(facts.ref, moon, control);
    const assertRunNotCancelled = () => {
      if (observeCancellation()?.cancellationRequested !== false) {
        throw clientOperationError('ClientRunCancellationRequested');
      }
    };
    let assertOriginalUpdateSelectionCurrent: (() => void) | undefined;
    if (facts.updateTargetSelections !== undefined) {
      const original = facts.assertUpdateSelectionCurrent;
      assertOriginalUpdateSelectionCurrent = () => {
        original!();
        assertRunNotCancelled();
      };
      facts = Object.freeze({...facts, assertUpdateSelectionCurrent() {
        assertOriginalUpdateSelectionCurrent!();
        activeResume?.assertCurrent();
      }});
    }
    // CREATE has no Mapping selection, but still consumes this SAME captured
    // Run/Journal continuation. A resumed original already checks cancellation
    // and its own claim; do not query the same state again at that boundary.
    const assertContinuationCurrent = () => {
      if (activeResume === undefined) assertRunNotCancelled();
      else activeResume.assertCurrent();
    };
    const readResume = sourceResume ?? targetResume;
    const parentResume = readResume?.active === true
      ? {claim: readResume.claim, checkpointCid: readResume.view.checkpointCid}
      : modelResume?.parentResume;
    const nextJournal = activeResume?.active !== true ? undefined : {
      ...checkpoints!.journal,
      persistCheckpoint: (checkpoint: CheckpointPersist) => checkpoints!.journal.completeResume(
        activeResume.claim!, {checkpoint}) as ReturnType<CheckpointJournal['persistCheckpoint']>,
      ...(parentResume === undefined ? {} : {
        modelParentResume: parentResume,
        attachModelCallSetCheckpoint: (checkpoint: CheckpointPersist) => checkpoints!.journal.completeResume(
          parentResume.claim!, {checkpoint, attachImmediateModelCallSet: true}) as ReturnType<CheckpointJournal['attachModelCallSetCheckpoint']>,
      }),
    };
    const sourceCheckpoints = targetResume === undefined && modelResume === undefined ? checkpoints : {
      ...checkpoints!,
      computationSourceAuthorization: (options: Parameters<CheckpointServices['computationSourceAuthorization']>[0]) => checkpoints!.computationSourceAuthorization({
        ...options, journalPort: nextJournal}),
    };
    return dispatchOwner!.track(facts.ref, {
        run: async ({signal, retainExecution, beginPhysicalWork,
          observePreEffectFailure}) => {
          const managedEffect: EffectPlanRun = preparation.effectManagedPlanRun(moon, facts.prepared, facts.identity);
          const managedRun = managedEffect.value;
          let targetReads;
          try {
            targetReads = await openEffectTargetReads(facts, {signal,
              resume: targetResume, activeResume, allowDefer: sourceResume === undefined,
              journalPort: modelResume === undefined ? undefined : nextJournal,
              observeCancellation});
          } catch (error) { observePreEffectFailure(); throw error; }
          return effectInstallation!.execute(
          Object.freeze({...facts, signal, retainExecution, targetReads, observation, managedEffect,
            beginPhysicalWork, observePreEffectFailure, moon, control,
            assertContinuationCurrent,
            publicationPlan: facts.preparedExecution,
            store: store!, storeAuthorityCid, authorityScopeCid,
            observeRun: ({ref}: Pick<RunObservationInput, 'ref'>) => observeRun({ref, principalId}),
            openComputation: async ({retainComputationOwner}: Partial<Pick<
              Parameters<typeof openAcquiredEffectComputation>[0], 'retainComputationOwner'>> = {}) => {
              facts.assertUpdateSelectionCurrent?.();
              if (inferSelections.has(facts.prepared) ||
                  moon.clientProgramEffectSerializationOccurrences(facts.prepared).length > 0 ||
                  moon.clientProgramEffectAcquisitionCount(facts.prepared) > 0) {
                let ownedModelToken;
                try {
                  let retainedModel: ModelEffectRestoration | undefined = modelResume;
                  if (retainedModel === undefined && targetResume !== undefined &&
                      inferSelections.has(facts.prepared) && modelController !== undefined) {
                    activeResume!.assertCurrent();
                    const graphs = inferSelections.get(facts.prepared)!.graph;
                    const taskIndices = (Array.isArray(graphs) ? graphs : [graphs]).map(graph =>
                      runtimeField(moon.clientProgramInferPlanBoundary(graph), 0));
                    const records = modelController.discover(
                      control.runDefinitionRunId(facts.runDefinition))
                      .filter(record => taskIndices.includes(record.inventory.taskIndex));
                    if (!Array.isArray(graphs) && records.length > 1) throw new Error('ModelResumeScopeAmbiguous');
                    if (records.length > 0) {
                      const record = records[0];
                      const token = ownedModelToken = await modelController.prime(record);
                      facts.assertUpdateSelectionCurrent?.();
                      modelController.state(record.inventory);
                      activeResume!.assertCurrent();
                      retainedModel = {record, token, view: targetResume.view};
                    }
                  }
                  const sourceSelectionPlan = checked(moon.clientProgramInstalledEffectManagedOperationPlan(
                    managedRun, facts.prepared, facts.identity)) as
                    Parameters<typeof selectAcquiredEffectSources>[0]['managedPlan'];
                  const selectedSources = selectAcquiredEffectSources({moon,
                    preparedEffect: facts.prepared, sourceProfile,
                    registry, values, fragment, ordered,
                    queryTimePreparation: facts.queryTimePreparation, requestIdentity: facts.identity,
                    managedPlan: sourceSelectionPlan});
                  const sourceContinuation = acquiredEffectContinuation({
                    checkpoints: (selectedSources.length === 0 ||
                      selectedSources.every(({adapter}) => typeof adapter.retainedCapture === 'function'))
                      ? sourceCheckpoints : undefined,
                    moon, acquired: facts.preparedExecution as Parameters<typeof acquiredEffectContinuation>[0]['acquired'],
                    submission: effectSubmissions.get(facts.prepared),
                    declaredResults: moon.clientProgramEffectCompilationResultNames(facts.compilation),
                    unitId: moon.clientProgramEffectCompilationUnitId(facts.compilation),
                    principalId, signal, resume: sourceResume as SourceContinuationResume | undefined,
                    assertUpdateSelectionCurrent: assertOriginalUpdateSelectionCurrent,
                    assertContinuationCurrent: activeResume?.assertCurrent,
                    ...(retainedModel?.token.snapshot!.sourceContinuation === undefined ? {} : {
                      restore: {view: retainedModel.view as NonNullable<SourceContinuationOptions['restore']>['view'],
                        continuation: retainedModel.token.snapshot!.sourceContinuation as
                          NonNullable<SourceContinuationOptions['restore']>['continuation']},
                    }),
                    currentRun: () => observeCancellation()
                      ?.cancellationRequested === false});
                  if (retainedModel !== undefined &&
                      moon.clientProgramEffectAcquisitionCount(facts.prepared) > 0 &&
                      retainedModel.token.snapshot!.sourceContinuation === undefined) {
                    throw new Error('ModelSourceClosureCustodyUnavailable');
                  }
                  if(retainedModel===undefined){
                    assertContinuationCurrent();
                    await prepareMockModelInputs(managedEffect.modelSelection as EmbeddedInferSelection | undefined);
                    assertContinuationCurrent();
                  }
                  return await openAcquiredEffectComputation({moon,
                    owner: facts.owner, acquired: facts.preparedExecution as Parameters<typeof openAcquiredEffectComputation>[0]['acquired'], managedRun,
                    sourceSelection: selectedSources, sourceSelectionPlan,
                    sourceKeyedPreparation: managedEffect.keyedPreparation as EffectComputationInput['sourceKeyedPreparation'],
                    requestJournal: journal, runRef: facts.ref,
                    originalContent: managedEffect.contentOriginal as EffectComputationInput['originalContent'],
                    originalModelComponent: managedEffect.modelComponent,
                    originalModelComponents: managedEffect.modelMembers === undefined ? undefined
                      : managedEffect.modelMembers.map(member => member.modelComponent!),
                    originalModelSelection: managedEffect.modelSelection as EffectComputationInput['originalModelSelection'],
                    sourceProfile: sourceProfile as EffectComputationInput['sourceProfile'], registry, values, fragment, ordered,
                    sourceAccess: sourceProfile?.sourceAccess, signal, now,
                    assertUpdateSelectionCurrent: assertOriginalUpdateSelectionCurrent,
                    assertContinuationCurrent: activeResume?.assertCurrent,
                    retainComputationOwner: retainComputationOwner!, infer: inferSelections.get(facts.prepared) as EffectComputationInput['infer'],
                    ...(managedEffect.model === undefined ? {} : {
                      originalModelPlan: {compiled: managedEffect.model.compiled,
                        runDefinition: managedEffect.modelRunDefinition as NonNullable<EffectComputationInput['originalModelPlan']>['runDefinition']},
                      originalPreparation: installedEffectModelPreparation(managedEffect,
                        () => preparation.modelPublicationCapacity(facts.prepared),
                        () => preparation.effectManagedPlanRun(moon, facts.prepared, facts.identity),
                        () => preparation.assertRetainedEffectManagedPlanRun(managedEffect, facts.prepared, facts.identity)) as (ReturnType<typeof installedEffectModelPreparation> & NonNullable<EffectComputationInput['originalPreparation']>),
                    }),
                    computeConfigurations: {local: localSnapshotConfiguration},
                    withComputePauseHandler: (configurations, handlePause, beforePrepare) => ({
                      ...configurations,
                      local: withLocalExecutionPauseHandler(configurations.local as object | undefined, handlePause, beforePrepare),
                    }),
                    store: store!, principalId, contentRun: runContent as EffectComputationInput['contentRun'], faultInjection: authorization?.faultInjection,
                    observe: (event: string, detail: Readonly<Record<string, unknown>>) => diagnostic(event,
                      {...detail, ref: facts.ref}), sourceContinuation,
                    modelController, inferEvidence: evidenceConfiguration,
                    submission: effectSubmissions.get(facts.prepared),
                    existingModel: retainedModel?.record,
                    modelClaim: modelResume?.parentResume === undefined ? modelResume?.claim : undefined,
                    parentResume, modelJournalPort: nextJournal});
                } finally { modelController?.release(ownedModelToken); }
              }
              const setup = openSourceFreeEffectComputation({moon, facts, managedRun});
              if (setup === undefined) {
                throw new Error('InstalledEffectProgramUnsupported');
              }
              return runCapturedEffectComputation(setup, {}, signal).then(
                execution => Object.freeze({execution, checkedHost: setup as object}));
            },
            recoverCapture: ({signal: recoverySignal, retainRecoveryResources}:
                Pick<EffectRecoveryOptions, 'signal' | 'retainRecoveryResources'> = {}) =>
              recoverEffectCapture(facts.ref, recoverySignal, managedEffect, retainRecoveryResources),
            effectAuthorization: checkpoints === undefined ? undefined :
              (options: Parameters<EffectAuthorization>[0]) =>
              checkpoints!.effectAuthorization({...options,
                runDefinition: facts.retained?.runDefinition ?? facts.runDefinition,
                ...(nextJournal === undefined ? {} : {journalPort: nextJournal})} as CheckpointEffectAuthorization) as
                ReturnType<EffectAuthorization>,
            recordReconciliation: (...args: Parameters<EffectRunOwner['recordReconciliation']>) =>
              effectRun!.recordReconciliation(...args)}));
        },
        observeStopped: terminalOutcome => {
          recordNodeRunPhysicalStop({ref: facts.ref, journal: journal!, moon, control},
            activeResume === undefined ? terminalOutcome : null);
          modelResume?.observeStopped?.();
          if (activeResume !== undefined) activeResume.observedTerminalOutcome = terminalOutcome;
        },
        barrierFailureOutcome: 'failed',
      });
  };
  const effectRun: EffectRunOwner | undefined = effectInstallation === undefined ? undefined :
    installNodeClientEffectRun({moon, publicationControl: control, journal: journal!,
      reserveOriginal: (prepared, material, installations) =>
        preparation.reserveManagedEffectOriginal(moon, prepared as object, material, installations),
      requestIdentityFor({prepared, authorityScopeCid: scope, requestId}) {
        if (scope !== authorityScopeCid) throw clientOperationError('ClientProgramNeedsInputs');
        return originalSourceFreeRequest(prepared as object, requestId, true);
      },
      assertRequestedStopAvailable() {
        if (checkpoints === undefined) {
          throw clientOperationError('ClientProgramUnsupported',
            clientOperationError('RequestedEffectStopUnavailable'));
        }
      },
      localPolicySigning: mode === 'local' && mockAccount?.reviewer !== undefined && checkpoints !== undefined,
      now, inferPlanFor: prepared => inferSelections.get(prepared as object)?.graph,
      modelPlanBindingsFor,
      captureDefinitionExplanation: function captureDefinitionExplanation(facts, readEvidence, hasIntent) {
        return preparation.captureEffectRunExplanation(moon, facts as OrdinaryEffectExplanationArgs[2], readEvidence, journal!, hasIntent);
      },
      prepareDefinition: facts => prepareManagedEffectDefinition(facts,
        moon.clientProgramEffectSerializationOccurrences(facts.prepared).length === 0 ? undefined
          : retainCleanup => runContent.prepareEffectFamily({facts, store: store!, principalId, retainCleanup})).original,
      updateTargetOriginals,
      validateInstallation(facts) {
        try { selectedInstalledEffect(facts); }
        catch (cause) { throw clientOperationError('ClientProgramUnsupported', cause); }
      },
      resultPolicyOriginalFor: effectResultPolicy,
      authorizeRequest: async ({principalId: actual, connection}) => {
        if (!hostConnection({principalId: actual, connection})) return null;
        const createdAt = now();
        return Object.freeze({
          executionContextCid: cid({version:
            'actql-installed-effect-execution-context/0.1',
          authorityScopeCid, evidenceCid, principalId: actual}),
          hostPolicyCid: checkpoints?.binding.authorizationContextCid ??
            cid({version: 'actql-installed-effect-missing-policy/0.1',
              authorityScopeCid}),
          createdAt, expiresAt: plus(createdAt, 24 * 60 * 60 * 1000),
        });
      },
      authorizeRunStart: ({principalId: actual, connection, ref}) =>
        hostConnection({principalId: actual, connection, ref}),
      prepareExecution: ({prepared, compilation, allowed, definition,
        resultPolicyOriginal, queryTimePreparation, queryTime, identity}) => {
        assertInstalledModelPreflight(inferSelections.get(prepared as object));
        const sourceFreeInfer = inferSelections.has(prepared as object) &&
          moon.clientProgramEffectAcquisitionCount(prepared) === 0;
        const retainedResultDataPolicy = sourceFreeInfer
          ? control.admitSourceFreeResultPolicy(
            resultPolicyOriginal!, localContractLimits)
          : undefined;
        const options = {moon, control, prepared,
          compilation: compilation as Parameters<typeof sourceFreeEffectPublicationPlanOriginal>[0]['compilation'],
          allowed, definition, authorityScopeCid, namespaceId,
          storeAuthorityCid, now, resultDataPolicy: retainedResultDataPolicy,
          queryTimePreparation, queryTime, identity};
        if (inferSelections.has(prepared as object) ||
          moon.clientProgramEffectSerializationOccurrences(prepared).length > 0 ||
          moon.clientProgramEffectAcquisitionCount(prepared) > 0) {
          return acquiredEffectPublicationAdmission(options);
        }
        const managed = preparation.effectManagedPlanRun(moon, prepared, identity);
        return sourceFreeEffectPublicationPlanOriginal({...options,
          managedRun: managed.value, sourcePlan: managed.operationPlan});
      },
      execute: executeEffectComputation,
    });
  const runIdOf = (accepted: RunAdmissionReference) => control.runDefinitionRunId(
    accepted.runDefinition?.wire === undefined
      ? journal!.lookupRunDefinition(accepted.ref, moon, control)!.runDefinition
      : accepted.runDefinition);
  const admitEffectDefinition = (submission: EmbeddedSubmission) => {
    const {requestId, principalId, connection, kind, input, parameters} = submission;
    effectSubmissions.set(submission.preparedProgram, JSON.parse(canonicalValueJson({
      requestId, principalId, connection, kind, input, parameters,
      ...capturedUpdateOriginal(submission),
      ...(submission.submission === undefined ? {} : {submission: submission.submission})}, {dataKeys: true})));
    return effectRun!.accept({
    prepared: submission.preparedProgram, authorityScopeCid,
    requestId: submission.requestId, namespaceId,
    principalId: submission.principalId, connection: submission.connection,
    submission: submission.submission,
    lookupExpiresAt: plus(now(), 7 * 24 * 60 * 60 * 1000),
    });
  };
  const effectSettlements = installedEffectSettlements(observation);
  const submitEffect = async (submission: EmbeddedSubmission, requested: unknown, resultNames: readonly string[]) => {
    const {requestId, principalId: actual, connection, kind, input,
      parameters, preparedProgram} = submission;
    // A deferred approval must be answerable by this installed profile.
    // Reject unsupported checked shapes before retaining a Checkpoint.
    effectRun!.checkSupported(preparedProgram);
    if (checkpoints?.heldOrigin(requestId)) {
      const existing = journal!.resolveDefinition(requested, {namespaceId}, moon,
        control);
      if (existing !== undefined) {
        void checkpoints.sweep();
        return {ref: existing.ref, durability: existing.durability,
          revision: existing.revision};
      }
    }
    if (checkpoints?.heldOrigin(requestId) ||
        journal!.lookup({namespaceId, authorityScopeCid, requestId}, moon) === undefined) {
      const requestedFacts = {
        logicalRequestScopeCid: moon.clientRequestScopeCid(requested),
        intentFingerprintCid: moon.clientRequestIntentCid(requested),
      };
      const captured = {version: 'actql-remote-captured-submission/0.1',
        requestId, principalId: actual, connection, kind, input,
        parameters, resultNames,
        ...capturedUpdateOriginal(submission),
        ...(submission.submission === undefined ? {} : {submission: submission.submission})};
      const decided = await hostAcceptance.runAcceptance.acceptRun({requested: requestedFacts,
        captured: captured as Parameters<NonNullable<RunAcceptance['runAcceptance']>['acceptRun']>[0]['captured']});
      if (decided.kind !== 'dispatch') {
        const existing = journal!.lookupDefinition({namespaceId,
          authorityScopeCid, requestId}, moon, control);
        void checkpoints!.sweep();
        if (existing !== undefined) {
          return {ref: existing.ref, durability: existing.durability,
            revision: existing.revision};
        }
        if (decided.held === undefined) {
          throw new Error('HeldRunDefinitionMissing');
        }
        return decided.held;
      }
    }
    const accepted = await admitEffectDefinition(submission);
    // The durable accepted Ref is returned before physical work settles.
    // Its start claim cannot be reset by a lost response or a second submit.
    return effectSettlements.start(accepted, {effectRun: effectRun!, diagnostic,
      settle: () => settleHeldRun(accepted, runIdOf(accepted))});
  };
  const prepareTimedRunInvocation: ManagedRunInvocation = (preparedProgram, requestIdentity, compilationOriginal, retainedInvocation) => {
    const retained = journal!.resolveDefinition(requestIdentity, {namespaceId}, moon, control);
    const kind = moon.clientProgramAcquisitionCount(preparedProgram) > 0 ||
      moon.clientProgramRequiresTaskCompilation(preparedProgram) ? 'tasks' : 'values';
    return prepareTimedClientInvocation({control, preparedProgram, requestIdentity,
      compilationOriginal, kind, authorityScopeCid, namespaceId, now, retainedInvocation,
      retainedDefinitionWire: retained?.runDefinition.wire});
  };
  const prepareOrdinaryManagedRun = captureInstalledManagedRunRoute({
    sourceProfile, preparation, moon, prepareInvocation: prepareTimedRunInvocation});
  const authorizeNewDebugEntry = (submission: Pick<EmbeddedSubmission, 'principalId' | 'connection'>) =>
    hostConnection(submission) && debugEntryImmediate(submission) === true && hostConnection(submission);
  const retainedModelReplay = (actor: Pick<EmbeddedSubmission, 'principalId' | 'connection'>, ref: WireRunRef) => {
    if (!hostConnection({principalId: actor.principalId, connection: actor.connection, ref})) {
      throw clientOperationError('RunStateAccessDenied');
    }
    const retained = journal!.lookupRunDefinition(ref, moon, control);
    if (retained === undefined) throw clientOperationError('ClientSubmissionUnresolvable');
    return retained.runAdmissionEvidence?.modelOriginalRunWire !== undefined;
  };
  const submit = async (submission: EmbeddedSubmission, replayRef?: WireRunRef, heldIntent?: unknown) => {
    const {requestId, principalId: actual, connection, kind, input,
      parameters} = submission;
    if (!hostConnection({principalId: actual, connection})) {
      throw clientOperationError('ClientConnectionDenied');
    }
    const hasExecutionProfile = Object.hasOwn(submission, 'executionProfile');
    let debug = false;
    if (Object.hasOwn(submission, 'readOnly') || hasExecutionProfile) {
      const intent = heldIntent ?? moon.clientSubmittedIntent(canonicalValueJson({kind, input,
        parameters,
        ...(Object.hasOwn(submission, 'readOnly') ? {readOnly: submission.readOnly} : {}),
        ...(hasExecutionProfile ? {executionProfile: submission.executionProfile} : {}),
        ...(Object.hasOwn(submission, 'stopBefore') ? {stopBefore: submission.stopBefore} : {})},
      {dataKeys: true}), 1048576, 65536, 64);
      if (intent === undefined) throw clientOperationError('ClientProgramInvalidInput');
      prepareSubmit.assertSubmittedIntent(submission.preparedProgram, intent);
      debug = hasExecutionProfile && moon.clientSubmittedIntentRequestsDebug(intent) === true;
    }
    let selection;
    try {
      selection = requestOf(submission);
    } catch (error) {
      // Only static selection ran. An unavailable current Task cannot reuse
      // a saved Model plan as the result of a new execution invocation.
      if (replayRef !== undefined && retainedModelReplay(submission, replayRef)) {
        rejectModelPlanReplay(replayRef, 'model_provider_selection_unavailable');
      }
      throw error;
    }
    const {requested, resultNames, acquired, acquisitionCount, keyedAcquisition, effectful} = selection;
    const selectedModel = inferSelections.get(submission.preparedProgram);
    if (debug && (acquired || effectful || selectedModel !== undefined)) {
      throw clientOperationError('ClientProgramUnsupported');
    }
    const retainedStart = journal!.resolveDefinition(requested, {namespaceId}, moon, control);
    if (replayRef !== undefined && retainedStart?.ref.runDefinitionCid !== replayRef.runDefinitionCid &&
        retainedModelReplay(submission, replayRef)) {
      rejectModelPlanReplay(replayRef, 'model_provider_selection_unavailable');
    }
    assertOriginalModelPlanReplay(moon, retainedStart, selectedModel);
    if (selectedModel?.egressFailure !== undefined &&
        retainedStart === undefined) {
      diagnostic('infer_preparation_rejected', {boundary: 'model_admission',
        code: (selectedModel.egressFailure as ModelFault).code, cause: (selectedModel.egressFailure as ModelFault).cause});
      throw clientOperationError('ClientProgramUnsupported', selectedModel.egressFailure);
    }
    if (effectful) {
      return submitEffect(submission, requested, resultNames);
    }
    const serializationCount = moon.clientProgramSerializationOccurrences(submission.preparedProgram).length;
    if (debug && serializationCount !== 0) throw clientOperationError('ClientProgramUnsupported');
    // A reserved physical start can only be reconciled from its original
    // durable Run. Do this before rebuilding physical source preparations.
    // INFER continues to its existing saved-capture replay owner below.
    // A duplicate Debug submission is an observation of the accepted
    // original. A new request preparation cannot replace its parked owner.
    if (debug && retainedStart !== undefined) {
      return {ref: retainedStart.ref, durability: retainedStart.durability, revision: retainedStart.revision};
    }
    if (debug && !authorizeNewDebugEntry(submission)) {
      throw clientOperationError('ClientConnectionDenied');
    }
    if (retainedStart?.physicalStartReserved === true &&
        retainedStart.runAdmissionEvidence?.modelOriginalRunWire !== undefined) {
      // The durable Model owner reopens its original fixed input. Missing
      // inventory after a crash is never permission to reacquire a Source or
      // recompute the prefix through the legacy completed-capture fallback.
      void checkpoints?.sweep();
      return {ref: retainedStart.ref, durability: retainedStart.durability,
        revision: retainedStart.revision};
    }
    if (retainedStart?.physicalStartReserved === true &&
        !inferSelections.has(submission.preparedProgram)) {
      return {ref: retainedStart.ref, durability: retainedStart.durability,
        revision: retainedStart.revision};
    }
    preparation?.admitResultPublicationRun(submission.preparedProgram);
    let managedSourceRun;
    if (selectedModel?.localMock) {
      if (earlyMockInferPlans.get(submission.preparedProgram)?.plan === undefined) {
        throw clientOperationError('InstalledMockModelOperationalAdmissionUnavailable');
      }
      managedSourceRun = prepareInstalledMockInferRun(submission, requested, selectedModel as EmbeddedInferMember);
    } else if (selectedModel !== undefined) {
      const model = prepareInstalledRequestModelRun(submission, requested, selectedModel);
      const managed = earlyMockInferPlans.get(submission.preparedProgram)!.managed!;
      if (managed.model !== model || managed.value === undefined || model!.managed !== managed) {
        throw clientOperationError('ForeignInstalledModelPreparation');
      }
      // Dispatch and the original Source wrapper consume the same nominal
      // Run, never the private JS record that retains it.
      managedSourceRun = managed.value;
    } else if (serializationCount !== 0) {
      if (acquisitionCount > 0) {
        const early = earlyContentPlans.get(submission.preparedProgram);
        if (early === undefined) throw clientOperationError('InstalledContentRunPreparationUnavailable');
        if (early.keyedAcquisition === undefined) {
          managedSourceRun = runContent.prepareRun({preparedProgram: submission.preparedProgram,
            plan: early.plan, request: requested, ordinarySource: true})?.value;
        } else {
          runContent.prepareManagedKeyedRun({preparedProgram: submission.preparedProgram,
            plan: early.plan, request: requested, keyedAcquisition: early.keyedAcquisition});
        }
      }
    } else {
      managedSourceRun = prepareOrdinaryManagedRun({preparedProgram: submission.preparedProgram,
        requestIdentity: requested as object, acquisitionCount, model: selectedModel, serializationCount});
    }
    await prepareMockModelInputs(selectedModel);
    const managedRun = managedSourceRun;
    const preparedSources = acquisitionCount === 2
      ? await prepareAcquisitions(submission.preparedProgram) : undefined;
    const keyedPrepared = keyedAcquisition === undefined ? undefined :
      await prepareKeyedSources(submission.preparedProgram, keyedAcquisition, requested);
    const keyedSource = keyedPrepared?.keyedSource;
    const preparedSource = keyedPrepared?.preparedSource ?? (acquired && acquisitionCount !== 2
      ? await prepareAcquisition(submission.preparedProgram) : undefined);
    // Run acceptance on the protected Site is decided before any Run
    // Definition exists. A request that was held is never started from here:
    // submitting it again returns its held state, or its existing Run, and
    // only wakes the durable resume owner, which starts it under the resumed
    // authorization. Other admitted requests are looked up, not decided
    // again.
    // A held request whose Run exists is compared with the request
    // journal's own identity (no side effect): another intent conflicts,
    // whatever the state of the held evidence.
    if (checkpoints?.heldOrigin(requestId)) {
      const existing = journal!.resolveDefinition(requested, {namespaceId}, moon,
        control);
      if (existing !== undefined) {
        if (existing.physicalStartReserved !== true &&
            existing.runAdmissionEvidence?.sourceInventory !== sourceInventory(preparedSources, preparedSource, keyedSource)) {
          throw clientOperationError('ClientRunStartDenied',
            clientOperationError('ClientRequestSourceInventoryMismatch'));
        }
        void checkpoints.sweep();
        return {ref: existing.ref, durability: existing.durability,
          revision: existing.revision};
      }
    }
    if (checkpoints?.heldOrigin(requestId) ||
        journal!.lookup({namespaceId, authorityScopeCid, requestId}, moon) === undefined) {
      const requestedFacts = {
        logicalRequestScopeCid: moon.clientRequestScopeCid(requested),
        intentFingerprintCid: moon.clientRequestIntentCid(requested),
      };
      const captured = captureSubmission(submission, resultNames, preparedSource, preparedSources, keyedSource);
      let decided = await hostAcceptance.runAcceptance.acceptRun({requested: requestedFacts,
        captured});
      // Run acceptance allowed or permitted: a Program that reads the
      // installed source has its read decided before any Run exists.
      if (decided.kind === 'dispatch' && checkpoints !== undefined) {
        decided = await checkpoints.acceptAcquisition({
          requested: requestedFacts, captured});
      }
      if (decided.kind !== 'dispatch') {
        const existing = journal!.lookupDefinition({namespaceId,
          authorityScopeCid, requestId}, moon, control);
        void checkpoints!.sweep();
        if (existing === undefined) {
          if (decided.held === undefined) {
            throw new Error('HeldRunDefinitionMissing');
          }
          return decided.held;
        }
        return {ref: existing.ref, durability: existing.durability,
          revision: existing.revision};
      }
    }
    const held: HeldAdmission & Pick<DispatchHeld, 'preparedSourceAccess' | 'managedRun' |
      'debugEntryExpiresAt' | 'sampleProfile'> = {preparedSource, preparedSources, keyedSource, managedRun,
      preparedSourceAccess: preparedSource === undefined ? undefined :
        installedSourceFor(sourceProfile, preparedSource.checkedSource.sourceRef).sourceAccess,
      ...(debug ? {sampleProfile: sourceFreeDebugProfile} : {})};
    if (debug && !authorizeNewDebugEntry(submission)) {
      throw clientOperationError('ClientConnectionDenied');
    }
    const accepted = await admitDefinition(submission, requested,
      resultNames, held);
    if (debug) {
      if (!accepted.inserted) {
        return {ref: accepted.ref, durability: accepted.durability, revision: accepted.revision};
      }
      // The Journal attests the same accepted Run/lookup lease when it
      // stores the initial park. Later pauses inherit that exact deadline.
      if (accepted.runDefinition === undefined) throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      held.debugEntryExpiresAt = Math.min(Date.parse(accepted.lookupExpiresAt),
        Date.parse(JSON.parse(accepted.runDefinition.wire).valid_until));
    }
    if (managedRun !== undefined && observation?.canMeasureResources()) {
      try {preparation.bindManagedComputeRunObservation(submission.preparedProgram, accepted.ref);}
      catch {observation.noteLoss();}
    }
    if (inferSelections.has(submission.preparedProgram) &&
        accepted.physicalStartReserved === true &&
        accepted.observedTerminalOutcome === null &&
        !accepted.cancellationRequested &&
        dispatchOwner!.operation(accepted.ref) === undefined &&
        await store!.confirmCommittedIndex(accepted.ref) === undefined) {
      // Re-submission of the exact accepted request may reopen its saved
      // evidence, never reserve another provider dispatch. Missing evidence
      // leaves the original unknown Run intact.
      const flight = dispatchOwner!.track(accepted.ref, {
        run: async ({signal, retainExecution, beginPhysicalWork, acquireSource}) => {
          const current = journal!.lookupRunDefinition(accepted.ref, moon, control);
          if (current === undefined || current.cancellationRequested ||
              current.observedTerminalOutcome !== null) return;
          const plan = planFor(submission, current.runDefinition.wire, requested);
          let acquiredInfer;
          if (acquired) {
            // Reacquisition uses the current installed read admission. It
            // grants no permission to dispatch the model again; saved slot
            // replay separately binds the original evidence and actual input.
            const sourceAccess = checkpoints?.acquisitionAccess(
              submission.requestId, sourceProfile!.sourceAccess!) ?? sourceProfile!.sourceAccess;
            const preparedSource = await prepareAcquisition(submission.preparedProgram,
              sourceAccess);
            const {captured, sourceEvidence, captureStartedAt, captureCompletedAt} =
              await acquireSource({preparedProgram: submission.preparedProgram,
                preparedSource, sourceAccess}) as AcquisitionReceipt;
            const input = control.admitInferCapturedInput(
              submission.preparedProgram, captured as AcquisitionReceipt['captured'] & Parameters<typeof control.admitInferCapturedInput>[1],
              sourceEvidence, authorityScopeCid,
              captured.checkedSource.sourceDataPolicyCid, captureStartedAt, captureCompletedAt);
            acquiredInfer = {input, sourceEvidence: sourceEvidence as
              NonNullable<Parameters<typeof runInfer>[0]['acquiredInfer']>['sourceEvidence']};
          }
          await runInfer({preparedProgram: submission.preparedProgram, plan,
            store: store!, principalId: actual, signal, retainExecution,
            beginPhysicalWork, acquiredInfer, replay: true});
        },
        observeStopped: async () => {
          // Only the existing publication owner can make recovery successful.
          // A reader refusal does not resolve the original physical outcome.
          if (await store!.confirmCommittedIndex(accepted.ref) !== undefined) {
            recordNodeRunPhysicalStop({ref: accepted.ref, journal: journal!, moon, control}, null);
          }
        },
      });
      void flight!.catch(error => diagnostic('infer_replay_failed', {
        ref: accepted.ref, code: error?.code ?? error?.message}));
      return {ref: accepted.ref, durability: accepted.durability,
        revision: accepted.revision};
    }
    // A resumed request's journal Run (if any) ends with its dispatch.
    startDispatch(submission, requested, accepted, held,
      checkpoints === undefined ? undefined : (status?: unknown) =>
        settleHeldRun(accepted, runIdOf(accepted)));
    return {ref: accepted.ref, durability: accepted.durability,
      revision: accepted.revision};
  };
  // Continue one approved held request (called by the Checkpoint sweep with
  // the captured submission and the claim's admission). The admission is
  // entered synchronously immediately before the Run Definition is
  // admitted; the resume intent completes with the created Run.
  const heldSubmission = async (captured: HeldCapturedRequest, purpose: 'resume' | 'abandon') => {
    const submission = {principalId: captured.principalId,
      connection: captured.connection, requestId: captured.requestId,
      kind: captured.kind, input: captured.input,
      parameters: captured.parameters,
      ...(captured.updateTargetPreparedOriginal === undefined ? {} :
        {updateTargetPreparedOriginal: captured.updateTargetPreparedOriginal}),
      ...(captured.submission === undefined ? {} : {submission: captured.submission})} as EmbeddedSubmission;
    // This is an actual pending Checkpoint restoration, not an SDK ingress or
    // authority inferred from equal DATA. Keep its original captured input and
    // Request parent through the existing Run admission/start handoff.
    const requestInput = preparation.retainEffectRequestInput(moon, submission, undefined, captured);
    try {
    localPreparationCustody.attach(submission,
      localPreparationCustody.adopt(await prepareCapturedSubmission(submission), submission));
    preparation.bindSourceRequest(submission, submission.preparedProgram);
    const {requested, resultNames, acquired, acquisitionCount, keyedAcquisition, effectful} = requestOf(submission);
    if (purpose === 'resume') {
      assertOriginalModelPlanReplay(moon, journal!.resolveDefinition(requested, {namespaceId}, moon, control),
        inferSelections.get(submission.preparedProgram));
    }
    const resolved = {submission, requested, resultNames, effectful, requestInput,
      managedRun: undefined};
    // A restored non-Effect request needs the SAME pre-admitted Plan as a
    // fresh submission before Source preparation or publication reads it.
    // Effect definitions retain their existing constructor below.
    if (!effectful) admitPreparedSubmission!(submission, resolved);
    const preparedSources = acquisitionCount === 2
      ? await prepareAcquisitions(submission.preparedProgram) : undefined;
    const keyedPrepared = keyedAcquisition === undefined ? undefined :
      await prepareKeyedSources(submission.preparedProgram, keyedAcquisition, requested);
    const keyedSource = keyedPrepared?.keyedSource;
    const preparedSource = keyedPrepared?.preparedSource ?? (acquired && acquisitionCount !== 2
      ? await prepareAcquisition(submission.preparedProgram) : undefined);
    const reproduced = captureSubmission(submission, resultNames, preparedSource, preparedSources, keyedSource);
    if (canonicalValueJson(reproduced, {dataKeys: true}) !==
        canonicalValueJson(captured, {dataKeys: true})) {
      throw new Error('HeldAcquisitionChanged');
    }
    if (JSON.stringify(resultNames) !==
        JSON.stringify(captured.resultNames)) {
      throw new Error('HeldRequestChanged');
    }
    return Object.assign(resolved, {preparedSource, preparedSources, keyedSource});
    } catch (cause) {
      // The original failed producer remains owned if retirement refuses.
      // Preserve the primary cause and the SAME retry; no reprepare or ACK.
      throw retainInstalledHostRuntimeFailure(cause, () => requestInput.finish('failed'));
    }
  };
  const definitionOf = (captured: Pick<HeldCapturedRequest, 'requestId'>) => journal!.lookupDefinition({namespaceId,
    authorityScopeCid, requestId: captured.requestId}, moon, control);
  const terminal = (status: string | undefined): status is 'succeeded' | 'failed' | 'cancelled' =>
    ['succeeded', 'failed', 'cancelled'].includes(status!);
  // Recover only from the accepted Run and the committed publication owner.
  // A reserved start without an available publication cannot be treated as
  // an unstarted read or reconstructed by fetching the source again.
  const inspectAcquisition = async ({requestId, principalId: actual,
    connection}: HostConnectionInput & Readonly<{requestId: string}>): Promise<AcquisitionInspection> => {
    if (sourceProfile === undefined ||
        !hostConnection({principalId: actual, connection})) {
      throw new Error('AcquisitionInspectionDenied');
    }
    const accepted = journal!.lookupDefinition({namespaceId,
      authorityScopeCid, requestId}, moon, control);
    if (accepted === undefined || accepted.physicalStartReserved !== true) {
      return {state: 'not_started'};
    }
    const current = await observeRun({ref: accepted.ref,
      principalId: actual});
    const availability = Object.values(current.result_availability);
    if (current.status === 'succeeded' && availability.length > 0 &&
        availability.every(result => result.state === 'available')) {
      return {state: 'completed_retained', ref: accepted.ref,
        resultNames: Object.keys(current.result_availability)};
    }
    return {state: 'started_unknown', ref: accepted.ref};
  };
  // The physical state of a held request's Run: `absent` (no Run
  // Definition yet), `unstarted` (no physical start reserved), `cancelled`
  // (cancelled before any physical start), `abandoned` (failed before
  // dispatch), `started` (reserved: running, or unknown after a crash) or
  // `terminal`.
  const inspectHeld: CheckpointHostPort['inspect'] = async captured => {
    const acquisition = captured.acquisition === undefined && captured.acquisitions === undefined ? undefined :
      await inspectAcquisition({requestId: captured.requestId,
        principalId: captured.principalId, connection: (captured as HeldCapturedRequest).connection});
    const accepted = definitionOf(captured);
    if (accepted === undefined) return {state: 'absent', acquisition};
    const runId = runIdOf(accepted);
    if (accepted.preDispatchFailureConfirmed) {
      return {state: 'abandoned', runId, acquisition};
    }
    if (accepted.physicalStartReserved !== true) {
      // A Run cancelled before any physical start is terminal, not
      // resumable: its public state is the Run's own projection.
      if (accepted.cancellationRequested) {
        const current = await observeRun({ref: accepted.ref, principalId});
        if (current.status === 'cancelled') {
          return {state: 'cancelled', runId, acquisition};
        }
      }
      return {state: 'unstarted', runId, acquisition};
    }
    const current = await observeRun({ref: accepted.ref, principalId});
    return terminal(current.status)
      ? {state: 'terminal', runId, status: current.status, acquisition}
      : {state: 'started', runId, status: current.status, acquisition};
  };
  // After a held request's dispatch ends, its journal Run ends only with the
  // Run's observed terminal state; a Run whose physical stop is unknown (for
  // example after a cancel) stays with its owners and is observed again by
  // the sweep. Nothing is inferred from how the dispatch returned.
  const settleHeldRun = async (accepted: Pick<RunAdmissionReference, 'ref'>, runId: string) => {
    // Account-only acceptance has no held Checkpoint Run to settle. The
    // original request Journal still owns its actual Run and physical stop.
    if (checkpoints === undefined) return;
    let status;
    try {
      status = (await observeRun({ref: accepted.ref, principalId})).status;
    } catch {}
    if (terminal(status)) checkpoints.runFinished(runId, status);
    else void checkpoints.sweep();
  };
  // Continue one approved held request whose physical start is not
  // reserved. The Run Definition is admitted (or looked up); the common
  // resumed admission is entered synchronously immediately before the
  // physical start reservation, and the resume intent completes with the
  // Run right after it. Resolves with 'started', {refused} or 'not_started'.
  // The Run cancellation of a held request's defined Run (the Host itself
  // applies a durable request cancellation to its Run).
  const cancelHeldRun: CheckpointHostPort['cancelRun'] = async captured => {
    const accepted = definitionOf(captured);
    if (accepted === undefined) return;
    const publicationCommitted =
      await store!.confirmCommittedIndex(accepted.ref) !== undefined;
    const result = journal!.requestCancellation(accepted.ref, {
      currentAuthorization: true, publicationCommitted}, moon, control);
    if (result.kind !== 'already_terminal') {
      dispatchOwner!.cancel(accepted.ref);
    }
  };
  const resumeHeld: CheckpointHostPort['resume'] = async ({captured, beforePhysicalStart, started,
    step, renew, preparationCancelled}) => {
    // A request whose physical target or result inventory differs from the
    // one held is refused before anything is admitted or read: the earlier
    // approval does not cover it.
    let resolved;
    try { resolved = await heldSubmission(captured as HeldCapturedRequest, 'resume'); }
    catch (error) {
      if (['HeldAcquisitionChanged', 'HeldRequestChanged']
        .includes((error as ContinuationFailure)?.message!)) {
        return {refused: Object.assign(error as Error, {code: (error as Error).message})};
      }
      throw error;
    }
    const {submission, requested, resultNames, preparedSource, preparedSources, keyedSource, managedRun,
      effectful, requestInput} = resolved;
    let failed = false;
    try {
    if (effectful) {
      effectRun!.checkSupported(submission.preparedProgram);
      const accepted = await admitEffectDefinition(submission);
      await step('definition_admitted', {ref: accepted.ref});
      try { renew(); }
      catch (error) { return {refused: error}; }
      if (preparationCancelled()) {
        await cancelHeldRun(captured);
        return 'not_started';
      }
      if (definitionOf(captured)?.cancellationRequested) {
        return 'not_started';
      }
      const runId = runIdOf(accepted);
      let settle: ((value: CheckpointResumeResult) => void) | undefined;
      const observedStart = new Promise<CheckpointResumeResult>(resolve => { settle = resolve; });
      let startObserved = false;
      const flight = effectRun!.start(accepted, {
        beforePhysicalStart,
        started() {
          startObserved = true;
          try { started(runId); }
          finally { settle!('started'); }
        },
      });
      const settlement = flight.then(result => {
        if (!startObserved) {
          settle!(result.kind === 'started' ? 'started' : 'not_started');
        }
      }, error => {
        if (!startObserved) settle!({refused: error});
        diagnostic('effect_start_failed', {ref: accepted.ref,
          code: error?.code ?? error?.message, cause: error?.cause});
      }).finally(() => settleHeldRun(accepted, runId))
        .catch(error => diagnostic('effect_settlement_failed', {
          ref: accepted.ref, code: error?.code ?? error?.message}));
      effectSettlements.retain(settlement);
      return await observedStart;
    }
    const held = {preparedSource, preparedSources, keyedSource, managedRun,
      preparedSourceAccess: preparedSource === undefined ? undefined :
        installedSourceFor(sourceProfile, preparedSource.checkedSource.sourceRef).sourceAccess};
    const accepted = await admitDefinition(submission, requested,
      resultNames, held);
    await step('definition_admitted', {ref: accepted.ref});
    try { renew(); }
    catch (error) { return {refused: error}; }
    // A request cancellation recorded meanwhile (even before this Run
    // existed) is applied to the Run now; a Run cancellation is read from
    // the journal, not from the admitted snapshot. Either way the Run is not
    // dispatched.
    if (preparationCancelled()) {
      await cancelHeldRun(captured);
      return 'not_started';
    }
    if (definitionOf(captured)?.cancellationRequested) return 'not_started';
    const runId = runIdOf(accepted);
    return await startDispatch(submission, requested, accepted, held,
      () => settleHeldRun(accepted, runId),
      {beforePhysicalStart, started: () => started(runId)});
    } catch (cause) {
      failed = true;
      throw retainInstalledHostRuntimeFailure(cause, () => requestInput.finish('failed'));
    } finally {
      if (!failed) {
        try {requestInput.finish('returned');}
        catch (cause) {
          // Start already returned. Retry only this SAME input retirement;
          // never replay the physical-start handoff or infer cleanup ACK.
          throw retainInstalledHostRuntimeFailure(cause, () => requestInput.finish('returned'));
        }
      }
    }
  };
  // A held request whose authorization no longer holds before any physical
  // start: its Run (if already defined) fails before dispatch; nothing runs.
  const abandonHeld: CheckpointHostPort['abandon'] = async captured => {
    const accepted = definitionOf(captured);
    if (accepted === undefined || accepted.physicalStartReserved === true ||
        accepted.preDispatchFailureConfirmed) return;
    if (accepted.dispatchReserved !== true) {
      const restored = await heldSubmission(captured as HeldCapturedRequest, 'abandon');
      let start;
      try {
        start = await startRun({identity: restored.requested,
          namespaceId, principalId: captured.principalId, connection: (captured as HeldCapturedRequest).connection});
      } catch (cause) {
        // A failed admission (even `throw undefined`) remains the primary.
        // Input cleanup belongs to its original retry, not another startRun.
        throw retainInstalledHostRuntimeFailure(cause, () => restored.requestInput.finish('failed'));
      }
      try {restored.requestInput.finish('returned');}
      catch (cause) {
        throw retainInstalledHostRuntimeFailure(cause, () => restored.requestInput.finish('returned'));
      }
      if (start.kind !== 'reserved' && start.kind !== 'reconcile') return;
    }
    journal!.markPreDispatchFailure(accepted.ref);
  };
  // A Run whose physical start is reserved is only observed: a terminal Run
  // ends its journal Run; an unknown one is never sent again.
  const observeHeldRun: CheckpointHostPort['observe'] = async ({captured}) => {
    const accepted = definitionOf(captured);
    if (accepted === undefined) throw new Error('HeldRunDefinitionMissing');
    return (await observeRun({ref: accepted.ref, principalId})).status;
  };
  // A held request is looked up through the Checkpoint journal until its Run
  // exists; then the request journal answers with its RunRef.
  const lookupHeld: SubmissionPort['lookupRequest'] = async value => {
    const found = await lookupRequest(value);
    if (checkpoints === undefined || found.kind !== 'not_found') return found;
    if (authorizedScope(value) === undefined) return found;
    return (checkpoints.heldLookup(value.requestId) ?? found) as Awaited<ReturnType<SubmissionPort['lookupRequest']>>;
  };
  const selectedRequestPreparation = preparation?.requestPreparation();
  // An unselected installed Host must supply no callback, not a no-op that
  // still selects the Source request/Promise retention path downstream.
  const bindOwnedRequest = selectedRequestPreparation === undefined ? undefined :
    preparation.bindSourceRequest;
  // The existing Host operation retains only a failed callback's original
  // requested identity until its paired reader consumes that same candidate.
  type SourceAdmissionRefusal = Readonly<{
    error: unknown; request: unknown; adapter: unknown; sourceRef: string;
    profile: unknown; requestId: string; selection?: EffectSelectionRefusal['selection'];
  }>;
  type PreparationAdmission = Pick<EmbeddedSubmission, 'preparedProgram' | 'requestId'>;
  type PreparedAdmissionFailure = Parameters<typeof retainPreparedSubmissionFailure<PreparationAdmission, unknown, SourceAdmissionRefusal | undefined>>[0];
  type PreparationFailure = Readonly<{cleanupPending?: unknown; cleanupHandle?: unknown}>;
  const admissionFailures = new WeakMap<PreparationAdmission, Parameters<PreparedAdmissionFailure['set']>[1]>();
  const unsupportedAcquiredContentRefusals = new WeakSet<object>();
  const holderRefusal = preparation === undefined ? undefined :
    Object.getOwnPropertyDescriptor(preparation, 'isOriginalManagedComputePreparationRefusal')?.value;
  const admitPreparedSubmission = preparation === undefined ? undefined : Object.freeze(Object.assign(
    function(submission: PreparationAdmission, held?: {managedRun?: unknown}) {
      let requested: unknown, sourceRefusal: SourceAdmissionRefusal | undefined;
      try {
        const selected = requestOf(submission, (error, request, adapter, sourceRef, selection) => {
          sourceRefusal = Object.freeze({error, request, adapter, sourceRef,
            profile: sourceProfile, requestId: submission.requestId, selection});
        });
        requested = selected.requested;
        const {acquisitionCount, keyedAcquisition, effectful} = selected;
        const selection = inferSelections.get(submission.preparedProgram);
        if (effectful) {
          if (installedEffect === undefined && effectInstallation === undefined ||
              typeof preparation.prepareManagedEffectPlanRun !== 'function') {
            throw clientOperationError('HostEffectRunPreparationUnavailable');
          }
          preparation.admitEffectResultPublicationRun(submission.preparedProgram);
          return;
        }
        if (selection !== undefined && !selection.localMock) {
          preparation.admitResultPublicationRun(submission.preparedProgram);
          const retained = journal!.resolveDefinition(requested, {namespaceId}, moon, control);
          // Saved physical work keeps its original recovery owner. Do not
          // allocate another Model Scope for a previously started Run.
          if (retained?.physicalStartReserved === true) return;
          const model = prepareInstalledRequestModelRun(submission, requested, selection);
          // A historical Source continuation dispatches this SAME adopted
          // Model Run and its input borrow, just as fresh admission does.
          if (held !== undefined) held.managedRun = model!.managed!.value;
          return;
        }
        const serializationCount = moon.clientProgramSerializationOccurrences(submission.preparedProgram).length;
        if (serializationCount !== 0) {
          // Content has its own pre-admitted prefix and real Store writers. A
          // Result service or Source/Model allowance cannot supply that work.
          if (selection !== undefined || acquisitionCount !== 0 &&
              (keyedAcquisition === undefined ? sourceProfile === undefined :
                typeof sourceProfile?.prepareManagedContentRun !== 'function')) {
            const error = clientOperationError('InstalledContentRunPreparationUnsupported');
            if (selection === undefined && acquisitionCount > 0) {
              unsupportedAcquiredContentRefusals.add(error);
            }
            throw error;
          }
          preparation.admitResultPublicationRun(submission.preparedProgram);
          const retained = journal!.resolveDefinition(requested, {namespaceId}, moon, control);
          // A prior physical start is observed through its saved Run. Resource
          // preparation cannot regenerate Content or replace an uncertain write.
          if (retained?.physicalStartReserved === true) return;
          let early = earlyContentPlans.get(submission.preparedProgram);
          if (early === undefined) {
            early = {requestId: submission.requestId,
              keyedAcquisition,
              plan: planFor(submission, retained?.runDefinition.wire, requested, keyedAcquisition)};
            earlyContentPlans.set(submission.preparedProgram, early);
          }
          if (keyedAcquisition === undefined) {
            const managed = runContent.prepareRun({preparedProgram: submission.preparedProgram, plan: early.plan, request: requested,
              ordinarySource: acquisitionCount > 0});
            if (held !== undefined && acquisitionCount > 0) held.managedRun = managed?.value;
          }
          else runContent.prepareManagedKeyedRun({preparedProgram: submission.preparedProgram,
            plan: early.plan, request: requested, keyedAcquisition: early.keyedAcquisition});
          return;
        }
        preparation.admitResultPublicationRun(submission.preparedProgram);
        if (selection?.localMock) {
          prepareInstalledMockInferRun(submission, requested, selection as EmbeddedInferMember);
        } else {
          const managedRun = prepareOrdinaryManagedRun({preparedProgram: submission.preparedProgram,
            requestIdentity: requested as object, acquisitionCount, model: selection, serializationCount});
          // Resume consumes the Run issued by this SAME admission. Its local
          // handoff is not the SDK callback's return value or another Plan.
          if (held !== undefined) held.managedRun = managedRun;
        }
      } catch (error) {
        if (missingModelExecutionRefusals.has(error as object)) {
          requested = sourceFreeRequestIdentities.get(submission.preparedProgram)?.requested;
        }
        retainPreparedSubmissionFailure(admissionFailures, submission, error,
          requested, sourceRefusal, diagnostic);
      }
    }, {isOriginalPreparationRefusal(error: unknown, submission: PreparationAdmission) {
      if (this !== admitPreparedSubmission) return false;
      const original = admissionFailures.get(submission);
      admissionFailures.delete(submission);
      if (original === undefined || original.error !== error ||
          original.prepared !== submission.preparedProgram) return false;
      if (unsupportedAcquiredContentRefusals.delete(error as object)) {
        // Only the exact, unstarted Content request can establish refusal.
        // A retained Run or pending cleanup is not evidence of nonacceptance.
        const input = sourceFreeRequestIdentities.get(original.prepared);
        if (original.requested === undefined || input?.requested !== original.requested ||
            input?.requestId !== submission.requestId || inferSelections.has(original.prepared) ||
            (error as PreparationFailure).cleanupPending === true ||
            (error as PreparationFailure).cleanupHandle !== undefined) return false;
        prepareSubmit.assertOwned(original.prepared);
        if (prepareSubmit.kindOf(original.prepared) !== 'effect_free' ||
            moon.clientProgramAcquisitionCount(original.prepared) === 0 ||
            moon.clientProgramSerializationOccurrences(original.prepared).length === 0) return false;
        preparation.assertUnadmittedSourceRequest(moon, original.prepared, original.requested);
        if (journal!.resolveDefinition(original.requested, {namespaceId}, moon, control) !== undefined) return false;
        preparation.assertUnadmittedSourceRequest(moon, original.prepared, original.requested);
        return true;
      }
      if (missingModelExecutionRefusals.has(error as object)) {
        missingModelExecutionRefusals.delete(error as object);
        const input = sourceFreeRequestIdentities.get(original.prepared);
        if (input?.requested !== original.requested || input?.requestId !== submission.requestId ||
            original.requested === undefined || inferSelections.has(original.prepared) ||
            (error as PreparationFailure).cleanupPending === true || (error as PreparationFailure).cleanupHandle !== undefined) return false;
        prepareSubmit.assertOwned(original.prepared);
        if (prepareSubmit.kindOf(original.prepared) !== 'effect_free' ||
            moon.clientProgramAcquisitionCount(original.prepared) !== 0 ||
            moon.clientProgramSerializationOccurrences(original.prepared).length !== 0) return false;
        preparation.assertUnadmittedSourceRequest(moon, original.prepared, original.requested as object);
        if (journal!.resolveDefinition(original.requested, {namespaceId}, moon, control) !== undefined) return false;
        preparation.assertUnadmittedSourceRequest(moon, original.prepared, original.requested as object);
        return true;
      }
      const source = original.sourceRefusal;
      if (source !== undefined) {
        if (source.error !== error || source.requestId !== submission.requestId ||
            source.profile !== sourceProfile || source.request === undefined ||
            (error as PreparationFailure).cleanupPending === true || (error as PreparationFailure).cleanupHandle !== undefined ||
            sourceFreeRequestIdentities.get(original.prepared)?.requested !== source.request ||
            sourceFreeRequestIdentities.get(original.prepared)?.requestId !== source.requestId) return false;
        preparation.assertUnadmittedSourceRequest(moon, original.prepared, source.request);
        prepareSubmit.assertOwned(original.prepared);
        if (source.selection !== undefined) {
          const selected = source.selection as Omit<EffectSelectionRefusal['selection'], 'reason'> & Readonly<{reason: string}>;
          if (prepareSubmit.kindOf(original.prepared) !== 'effectful' ||
              selected.count !== 2 || moon.clientProgramEffectAcquisitionCount(original.prepared) !== selected.count ||
              selected.adapter !== source.adapter ||
              selected.sourceRef !== source.sourceRef ||
              !matchesAcquiredEffectRefusal(moon, sourceProfile, selected) ||
              journal!.resolveDefinition(source.request, {namespaceId}, moon, control) !== undefined) return false;
          preparation.assertUnadmittedSourceRequest(moon, original.prepared, source.request);
          return true;
        }
        if (prepareSubmit.kindOf(original.prepared) !== 'effect_free' ||
            inferSelections.has(original.prepared) ||
            moon.clientProgramSerializationOccurrences(original.prepared).length !== 0 ||
            installedSourceFor(sourceProfile, source.sourceRef) !== source.adapter ||
            typeof (source.adapter as Pick<CaptureAdapter, 'managedWholeSourceCapacity'>).managedWholeSourceCapacity === 'function' ||
            journal!.resolveDefinition(source.request, {namespaceId}, moon, control) !== undefined) return false;
        preparation.assertUnadmittedSourceRequest(moon, original.prepared, source.request);
        return true;
      }
      if (typeof holderRefusal !== 'function') return false;
      return Reflect.apply(holderRefusal, preparation,
        [error, original.prepared, original.requested]);
    }}));
  const submissionService = installNodeClientSubmission({journal: journal!, moon,
    authorizedScope: value => hostConnection(value) ? authorizedScope(value) : undefined,
    prepareSubmit, submit: submit as SubmissionPort['submit'], lookupRequest: lookupHeld,
    retainedModelReplay,
    checkSubmissionInput: check as NonNullable<SubmissionPort['checkSubmissionInput']>,
    observeOriginalPreparationFailure: preparation === undefined ? undefined :
      observeOriginalPreparationFailure(hostConnection, checkSource),
    bindOwnedRequest,
    preparationCustody: localPreparationCustody,
    submittedIntentOriginal: value => preparation?.submittedIntentOriginal?.(value),
    admitPreparedSubmission: admitPreparedSubmission as SubmissionPort['admitPreparedSubmission']});
  const checkpointOperations = checkpoints === undefined ? {} : {
    checkpoints: (value: HostRequest<'checkpoints'>) => checkpoints!.listCheckpoints({principalId: value.principalId,
      after: value.after, limit: value.limit,
      ...(Object.hasOwn(value, 'checkpointId') ? {checkpointId: value.checkpointId} : {})}),
    checkpointReview: ({principalId: actual, checkpointCid, maxBytes,
      signal}: HostRequest<'checkpoint-review'>) => checkpoints!.reviewCheckpoint({principalId: actual,
      checkpointCid, maxBytes, signal}),
    async resolve({principalId: actual, items}: HostRequest<'resolve'>) {
      const result = await checkpoints!.resolve({principalId: actual, items});
      try { if (observation !== undefined) for (const item of result.results) {
        if (item.status !== 'committed') continue;
        const view = checkpoints!.journal.inspect(item.checkpointCid);
        if (view?.runDefinitionCid === undefined) continue;
        observation?.emit('approval', 'checkpoint_resolved', {ref: {
          namespaceId, authorityScopeCid, runDefinitionCid: view.runDefinitionCid!},
          outcome: 'committed'});
      } } catch { observation?.noteLoss(); }
      return result;
    },
  };
  const checkpointOperation = new Set(['checkpoints', 'checkpoint-review',
    'resolve']);
  // Reviewers and review readers may connect and use only the Checkpoint
  // operations; every Run operation still requires the owner.
  const checkpointConnection = bindInstalledCheckpointConnection(mode,
    principal => checkpoints?.admitsCheckpointPrincipal(principal) === true);
  const effectResumeFlights = new Map<string, Promise<unknown>>();
  const effectRetirementFlights = new Map<string, Promise<EffectRetirementResult | false>>();
  const retiredEffectCaptures = new Set<string>();
  const retireEffectCapture = (ref: WireRunRef) => {
    const key = ref.runDefinitionCid;
    if (retiredEffectCaptures.has(key)) return Promise.resolve(false);
    const existing = effectRetirementFlights.get(key);
    if (existing !== undefined) return existing;
    const flight = (async () => {
      if (dispatchOwner!.operation(ref) !== undefined) {
        throw new Error('EffectCaptureExecutionStillOwned');
      }
      if (await store!.confirmCommittedIndex(ref) !== undefined) {
        retiredEffectCaptures.add(key);
        return false;
      }
      const retained = journal!.lookupRunDefinition(ref, moon, control);
      if (retained?.runDefinition?.identity !== key) {
        throw new Error('EffectRetirementRunDefinitionMissing');
      }
      const owned = journal!.lookupOwnedDefinition({namespaceId, authorityScopeCid,
        requestId:retained.requestId, runDefinitionCid:key}, moon, control);
      if (owned?.runDefinition?.identity !== key ||
          typeof preparation?.prepareEffectCaptureRetirement !== 'function') {
        throw clientOperationError('EffectRetirementResourcesUnavailable');
      }
      let resources: EffectCaptureView | undefined, result: EffectRetirementResult;
      try {
        const selected = preparation.prepareEffectCaptureRetirement(moon, owned.requestIdentity,
          owned.runDefinition, localContractLimits,
          () => preparation.assertResultPublicationCurrent(), (original: EffectCaptureView) => {resources = original;});
        if (selected !== resources) throw clientOperationError('EffectRetirementResourcesUnavailable');
        result = await retireCompletedEffectfulCapture({store: store!, control,
          runDefinition: owned.runDefinition, contractLimits: localContractLimits}, resources);
      } catch (cause) {
        try {await resources?.close();} catch { /* Same Host bag retains original cleanup. */ }
        throw cause;
      }
      if (await resources!.close() !== true) throw clientOperationError('EffectCaptureResourceCleanupPending');
      retiredEffectCaptures.add(key);
      return result;
    })().finally(() => {
      if (effectRetirementFlights.get(key) === flight) {
        effectRetirementFlights.delete(key);
      }
    });
    effectRetirementFlights.set(key, flight);
    return flight;
  };
  const retireIncompleteEffects = async () => {
    const failures = [];
    let after = '';
    for (;;) {
      const page = await store!.listEffectCaptureCustodies({after, limit: 100});
      for (const run of page) {
        const ref = Object.freeze({namespaceId, authorityScopeCid,
          runDefinitionCid: run.identity});
        try {
          // Cleanup discovery is not a new start claim. A live invocation
          // still owns its preparation; only absent local owners are eligible.
          if (dispatchOwner!.operation(ref) !== undefined ||
              effectResumeFlights.has(run.identity)) continue;
          const retained = journal!.lookupRunDefinition(ref, moon, control);
          if (retained === undefined) continue; // Another authority scope.
          if (retained.runDefinition.wire !== run.wire) {
            throw new Error('EffectCaptureCustodyRunMismatch');
          }
          const runId = control.runDefinitionRunId(run);
          // Durable custody still exists only before transfer to a Checkpoint
          // or physical dispatch. A complete private record is not sufficient
          // to establish that transfer. The original unknown Run stays intact.
          if (checkpoints!.effectRunState(runId, ref.runDefinitionCid) !== undefined) {
            continue;
          }
          await retireEffectCapture(ref);
        } catch (error) { failures.push(error); }
      }
      if (page.length < 100) break;
      after = page.at(-1)!.identity;
    }
    if (failures.length > 0) {
      throw new AggregateError(failures, 'EffectCaptureCleanupPending');
    }
  };
  const retireTerminalEffects = async () => {
    if (effectRun === undefined || checkpoints === undefined) return;
    // Shutdown has already drained the admitted work. Leave durable
    // capture discovery to a later authorized opener if this Journal fenced.
    if (checkpoints.journal.connectionFenced) return;
    let after = '';
    const failures = [];
    try { await retireIncompleteEffects(); }
    catch (error) { failures.push(error); }
    for (;;) {
      const page = checkpoints.journal.listRunCheckpoints({after, limit: 100});
      for (const view of page) {
        if (!['effect_set', 'read_access'].includes(view.kind) || view.prepareAttemptId !== null ||
            !['failed', 'cancelled'].includes(
              checkpoints.journal.getRunState(view.runId!)?.status!)) continue;
        const ref = Object.freeze({namespaceId, authorityScopeCid,
          runDefinitionCid: view.runDefinitionCid!});
        try { await retireEffectCapture(ref); }
        catch (error) { failures.push(error); }
      }
      if (page.length < 100) break;
      after = page.at(-1)!.checkpointCid;
    }
    if (failures.length > 0) {
      throw new AggregateError(failures, 'EffectCaptureCleanupPending');
    }
  };
  const sweepEffectRuns = async ({reconcileRef}: Readonly<{reconcileRef?: WireRunRef}> = {}) => {
    if (effectRun === undefined || checkpoints === undefined) return false;
    let busy = false;
    // A requested observation owns only its original Run. Global capture
    // retirement belongs to ordinary sweeps and final Host shutdown.
    try { if (reconcileRef === undefined) await retireIncompleteEffects(); }
    catch (error) {
      busy = true;
      diagnostic('effect_capture_retirement_failed', {
        code: (error as ContinuationFailure)?.code ?? (error as ContinuationFailure)?.message});
    }
    let after = '';
    for (;;) {
      const page = checkpoints.journal.listRunCheckpoints({after, limit: 100});
      for (const view of page) {
        if (reconcileRef !== undefined &&
            (view.runDefinitionCid !== reconcileRef.runDefinitionCid ||
             view.kind !== 'effect_set')) continue;
        if (!['effect_set', 'read_access'].includes(view.kind) || view.prepareAttemptId !== null) {
          continue;
        }
        const key = view.runDefinitionCid!;
        const ref = Object.freeze({namespaceId, authorityScopeCid,
          runDefinitionCid: key});
        if (await cancelEffectContinuation(ref)) {
          busy = true;
        }
        const runStatus = checkpoints.journal.getRunState(view.runId!)?.status;
        if (runStatus === 'failed' || runStatus === 'cancelled') {
          try { await retireEffectCapture(ref); }
          catch (error) {
            busy = true;
            diagnostic('effect_capture_retirement_failed', {ref,
              code: (error as ContinuationFailure)?.code ?? (error as ContinuationFailure)?.message});
          }
          continue;
        }
        const observing = reconcileRef !== undefined && runStatus === 'needs_reconciliation';
        if (runStatus !== 'resuming' && !observing) continue;
        if (!observing && checkpoints.journal.currentResume(view.checkpointCid)?.state === 'completed') continue;
        if (effectResumeFlights.has(key) ||
            dispatchOwner!.operation(ref) !== undefined) {
          busy = true;
          if (observing && effectResumeFlights.has(key)) {
            await effectResumeFlights.get(key);
          }
          continue;
        }
        try {
          const retained = journal!.lookupRunDefinition(ref, moon, control);
          if (retained === undefined ||
              retained.runDefinition.identity !== key) {
            throw new Error('EffectResumeRunDefinitionMissing');
          }
          if (view.kind === 'read_access') {
            // Check before claiming: changed bindings must not turn an
            // earlier entered physical continuation into an unsent failure.
            // Retained inputs cannot prove that later work never started.
            if (checkpoints.journal.hasStartedResume(view.checkpointCid)) {
              // Another owner can publish after this observation. Keep the
              // existing sweep alive without authorizing another execution.
              busy = true;
              const reconciliation = effectRun.reconciliation(ref);
              if (reconciliation !== undefined) {
                checkpoints.journal.settleObservedEffectResume(view.checkpointCid,
                  ref.runDefinitionCid, JSON.stringify(reconciliation));
                continue;
              }
              if (await store!.confirmCommittedIndex(ref) !== undefined) {
                const published = await inspectAuthorizedRunState(stateService,
                  {indexKey: ref, principalId, purpose: 'inspect'});
                if (published.status === 'succeeded') {
                  checkpoints.journal.settleObservedEffectResume(view.checkpointCid,
                    ref.runDefinitionCid, JSON.stringify(published));
                  busy = true;
                }
              }
              continue;
            }
            const claimed = checkpoints.journal.claimResume(view.runId!, {
              claimant: `source-host-${process.pid}-${randomUUID()}`,
              leaseMs: authorization?.leaseMs ?? 60000,
              binding: checkpoints.binding, preserveStarted: true,
              expectedCheckpointCid: view.checkpointCid});
            if (claimed.action !== 'claimed') {
              if (claimed.action === 'admitted' || claimed.action === 'busy') busy = true;
              continue;
            }
            if (claimed.checkpointCid !== view.checkpointCid) continue;
            const flight = (async () => {
              const checkpointOwner = checkpoints;
              let sourceResume: SourceReadResume | undefined;
              let targetResumption = false;
              let leaseFailure: unknown;
              const leaseMs = authorization?.leaseMs ?? 60000;
              const renewal = setInterval(() => {
                try {
                  if (checkpointOwner.journal.currentResume(view.checkpointCid)?.state ===
                      'completed') return;
                  checkpointOwner.journal.renewResume(claimed.claim, leaseMs);
                }
                catch (error) { leaseFailure = error; }
              }, Math.max(1, Math.min(1000, Math.floor(leaseMs / 3))));
              renewal.unref?.();
              return runWithEffectReadInput(async retainInput => {
                try {
                  const continuation = await checkpointOwner.runUnitReadContinuation(view) as SavedReadContinuation;
                  targetResumption = continuation.version === EFFECT_TARGET_CONTINUATION;
                  const submission = {...continuation.submission} as EmbeddedSubmission;
                  // This is the independently admitted Checkpoint's pending
                  // restoration, not a new SDK request. Retain its same captured
                  // input before preparation, as on the existing held-request path.
                  await prepareOriginalEffectReadRequest(submission, moon, retained, {
                    retain: request => preparation.retainEffectRequestInput(moon, request, undefined, continuation.submission),
                    retainInput, prepare: request => prepareCapturedSubmission(request, ref),
                    attach: (request, prepared) => localPreparationCustody.attach(request,
                      localPreparationCustody.adopt(prepared, request)),
                    bind: request => preparation.bindSourceRequest(request, request.preparedProgram),
                    check: request => {
                      if (!requestOf(request).effectful || !targetResumption && inferSelections.has(request.preparedProgram)) {
                        throw new Error('UnsupportedAcquiredEffectContinuation');
                      }
                      return inferSelections.get(request.preparedProgram);
                    },
                  });
                  const accepted = await admitEffectDefinition(submission);
                  if (accepted.ref.runDefinitionCid !== ref.runDefinitionCid) {
                    throw new Error('EffectContinuationRunMismatch');
                  }
                  const facts = await effectRun.restoreComputation(accepted);
                  sourceResume = {claim: claimed.claim, view, continuation, active: true,
                    assertCurrent: prepareOriginalEffectReadCurrent(
                      () => journal!.observeRunCancellation(ref, moon, control, retained),
                      () => leaseFailure,
                      () => checkpointOwner.journal.admitResume(claimed.claim, {checkpointCid: view.checkpointCid}),
                    )};
                  const result = await executeEffectComputation(facts,
                    targetResumption ? undefined : sourceResume,
                    targetResumption ? sourceResume : undefined);
                  // Resume exits only through the existing terminal outcome
                  // or atomic next-Checkpoint transition, never a fabricated
                  // resuming-to-running intermediate public state.
                  if (checkpointOwner.journal.getRunState(view.runId!)?.status === 'resuming') {
                    const ended = effectRun.reconciliation(ref) ?? await observeRun({ref, principalId});
                    if (terminal(ended.status) || ended.status === 'needs_reconciliation') {
                      const {control: _control, ...state} = ended;
                      checkpointOwner.journal.completeResume(claimed.claim, {
                        runStateWire: JSON.stringify(state)});
                    } else if (['failed_without_effect_dispatch', 'failed_effect_set']
                      .includes((result as DispatchResultStatus)?.status!)) {
                      checkpointOwner.journal.completeResume(claimed.claim, {status: 'failed'});
                    }
                  }
                } catch (error) {
                  if (['ResumeClaimStale', 'PriorAdmissionUnresolved'].includes((error as ContinuationFailure)?.code!) ||
                      (error as ContinuationFailure)?.authorization?.detail === 'ResumeClaimStale') throw error;
                  const refusal = (targetResumption
                    ? checkpointOwner.journal.refuseUnsentReadResume
                    : checkpointOwner.journal.refuseUnsentSourceResume)(
                    view.checkpointCid, view.runDefinitionCid!, claimed.claim);
                  // A started source with an unresolved physical owner stays
                  // with its original claim and custody. Never reacquire it.
                  if (refusal.outcome === 'admitted' &&
                      ['failed', 'cancelled'].includes(sourceResume?.observedTerminalOutcome!)) {
                    checkpointOwner.journal.completeResume(claimed.claim, {
                      status: sourceResume!.observedTerminalOutcome as 'failed' | 'cancelled'});
                  }
                  throw error;
                }
              }, () => clearInterval(renewal));
            })();
            effectResumeFlights.set(key, flight);
            const settlement = flight.catch(error => diagnostic('source_resume_failed', {
              ref, code: (error as ContinuationFailure)?.code ?? (error as ContinuationFailure)?.message,
              detail: error?.authorization?.detail,
              cause: error?.authorization?.error?.code,
              missingModule: error?.code === 'ERR_MODULE_NOT_FOUND' ? error.url : undefined})).finally(() => {
              effectResumeFlights.delete(key);
              if (checkpoints!.journal.getRunState(view.runId!)?.status !== 'resuming') {
                void checkpoints!.sweep();
              }
            });
            try {observation?.retainOperation?.(settlement);} catch { /* Optional metadata. */ }
            busy = true;
            continue;
          }
          // The continuation borrows this Journal's already admitted Run.
          // Every probe still reads committed storage and compares the full
          // row, including cancellation; unchanged DATA needs no readmission.
          const observeContinuationCancellation = journal!.observeRunCancellation(
            ref, moon, control, retained);
          const continuation = await checkpoints.effectContinuation(view) as SavedEffectContinuation;
          const flight = dispatchOwner!.track(ref, {
            run: async ({signal, retainExecution, beginPhysicalWork}) => {
              let restored: Awaited<ReturnType<typeof restoreEffectManagedPreparation>> | undefined =
                await restoreEffectManagedPreparation(ref, signal);
              const managedEffect = restored.managedEffect;
              try {
              return await effectInstallation!.resume(Object.freeze({ref, view: view as ResumeEffectSite['view'], observation, managedEffect,
                reconciliationOnly: observing,
                assertContinuationCurrent() {
                  if (observeContinuationCancellation()?.cancellationRequested !== false) {
                    throw clientOperationError('ClientRunCancellationRequested');
                  }
                },
                continuation, retained, moon, control, store: store!, principalId, contentRun: runContent,
                storeAuthorityCid, authorityScopeCid, signal,
                retainExecution, beginPhysicalWork,
                observeRun: ({ref}: Pick<RunObservationInput, 'ref'>) => observeRun({ref, principalId}),
                recoverCapture: ({signal: recoverySignal, retainRecoveryResources}:
                    Pick<EffectRecoveryOptions, 'signal' | 'retainRecoveryResources'> = {}) =>
                  recoverEffectCapture(ref, recoverySignal, managedEffect, retainRecoveryResources, restored!.original),
                checkpointJournal: checkpoints!.journal,
                checkpointBinding: checkpoints!.binding,
                effectAuthorization: checkpoints!.effectAuthorization as EffectAuthorization,
                prepareTargetReads: async (claimed: Parameters<NonNullable<ResumeEffectSite['prepareTargetReads']>>[0]) => {
                  const records = await checkpoints!.inspectEffectTargetApprovals(
                    view.runId!, ref.runDefinitionCid);
                  const capturedTarget = continuation.target_read_binding;
                  if (records.length === 0 && capturedTarget === undefined) return undefined;
                  if (capturedTarget !== undefined) assertEffectTargetReadBinding(capturedTarget);
                  const submission = {...(capturedTarget?.submission ??
                    records[0].continuation.submission as Omit<EmbeddedSubmission, 'preparedProgram'>)};
                  if (submission.requestId !== retained.requestId) throw new Error('EffectContinuationRunMismatch');
                  const {prepared, compilation, identity} = managedEffect.definitionOriginal!;
                  if (submission.updateTargetPreparedOriginal !== undefined) {
                    updateTargetOriginals.validatePreparedOriginal(prepared, compilation, submission.updateTargetPreparedOriginal);
                  } else if (updateTargetOriginals.selectionsOf(prepared) !== undefined) {
                    throw new Error('EffectContinuationRunMismatch');
                  }
                  // Apply refresh is another consumer of this SAME original
                  // Plan, not a new submission or compiler/Execution Owner.
                  const facts = restored!.original ?? Object.freeze({ref,
                    ...managedEffect.definitionOriginal!, identity,
                    runDefinition: retained.runDefinition,
                    ...updateTargetOriginals.validateRun({prepared, compilation, identity,
                      evidence: retained.runAdmissionEvidence!, runDefinition: retained.runDefinition})});
                  effectSubmissions.set(prepared, submission);
                  const reads = await openEffectTargetReads(facts, {signal, allowDefer: false,
                    activeResume: {assertCurrent() {
                      return checkpoints!.journal.admitResume(claimed.claim,
                        {checkpointCid: view.checkpointCid});
                    }}});
                  try {
                    if (capturedTarget !== undefined) {
                      assertEffectTargetReadBinding(reads?.captureBinding(), capturedTarget);
                    }
                  } catch (error) { reads?.close(); throw error; }
                  return reads;
                },
                recordReconciliation: (...args: Parameters<EffectRunOwner['recordReconciliation']>) =>
                  effectRun.recordReconciliation(...args)}));
              } finally {
                // This operation's admitted-material alias is no longer a
                // caller root before the managed parent can retire on drain.
                restored = undefined;
              }
            },
            // The original Compute stopped before the Effect Checkpoint.
            // Its nonterminal stop observation is immutable. Effect failure
            // and reconciliation belong to the Checkpoint and Effect owners.
            observeStopped: () => recordNodeRunPhysicalStop({ref, journal: journal!, moon, control}, null),
          })!;
          effectResumeFlights.set(key, flight);
          const settlement = flight.catch(error => {
            diagnostic('effect_resume_failed', {ref,
              code: (error as ContinuationFailure)?.code ?? (error as ContinuationFailure)?.message, cause: error});
          }).finally(() => {
            effectResumeFlights.delete(key);
            if (checkpoints!.journal.getRunState(view.runId!)?.status !==
                'resuming') {
              void checkpoints!.sweep();
            }
          });
          try {observation?.retainOperation?.(settlement);} catch { /* Optional metadata. */ }
          if (observing) await flight;
        } catch (error) {
          diagnostic('effect_resume_failed', {ref,
            code: (error as ContinuationFailure)?.code ?? (error as ContinuationFailure)?.message, cause: error});
          if (reconcileRef !== undefined) throw error;
        }
        busy = true;
      }
      if (page.length < 100) break;
      after = page.at(-1)!.checkpointCid;
    }
    return busy;
  };
  const reconcile = async ({ref, principalId: actual, connection, signal}: HostRequest<'reconcile'>) => {
    if (!hostConnection({principalId: actual, connection, ref})) {
      throw clientOperationError('RunStateAccessDenied');
    }
    signal?.throwIfAborted();
    const state = await observeRun({ref, principalId: actual});
    // An explicit Effect observation never restarts Compute, reopens approval
    // or converts an execution-unknown Run into an invented Effect inventory.
    if (state.status === 'needs_reconciliation' && state.next_action?.kind === 'reconcile_run') {
      await observeNodeRestoredLocalStop({ref, journal: journal!, store: store!, checkpoints, moon, control});
    }
    if (state.status === 'needs_reconciliation' &&
        state.next_action?.kind === 'reconcile') {
      await sweepEffectRuns({reconcileRef: ref});
    }
    return observeRun({ref, principalId: actual});
  };
  const modelResumeFlights = new Map<string, Promise<void>>();
  const sweepModelRuns = async () => {
    if (modelController === undefined || checkpoints === undefined) return false;
    let busy = false;
    let after = '';
    for (;;) {
      const page = checkpoints.journal.discoverModelCallSets({after, limit: 100});
      for (const record of page) {
        let token: ModelResumeToken | undefined, transferred = false;
        try {
          const originalOwner = modelController.verifier.admitOriginalRun({
            originalRunWire: record.originals.originalRunWire});
          if (originalOwner.runId !== record.inventory.runId ||
              originalOwner.runDefinitionCid !== record.inventory.runDefinitionCid) {
            throw new Error('ModelResumeRunDefinitionMismatch');
          }
          const prior = checkpoints.journal.getRunState(originalOwner.runId);
          if (prior !== undefined && checkpoints.journal.isTerminalRunOutcome(prior.status) &&
              !checkpoints.journal.hasUnresolvedModelCalls(originalOwner.runId)) {
            // Terminal scopes with no unknown attempts may already have had
            // their private input retired. Discovery is not a new read grant.
            modelController.retire(record);
            continue;
          }
          // Discovery is routing only. Authenticate original Store custody,
          // re-admit the entire inventory, then repair saved response markers
          // before inspecting cancellation or current send permission.
          token = await modelController.prime(record);
          let calls = checkpoints.journal.readModelCalls(record.inventory);
          for (const slot of calls.slots) for (const entry of slot.attempts) {
            await modelController.observe(entry);
          }
          calls = checkpoints.journal.readModelCalls(record.inventory);
          const runId = calls.runId;
          const ref = Object.freeze({namespaceId, authorityScopeCid,
            runDefinitionCid: calls.runDefinitionCid});
          const retained = journal!.lookupRunDefinition(ref, moon, control);
          if (retained === undefined || retained.runDefinition.identity !== calls.runDefinitionCid ||
              retained.runAdmissionEvidence?.modelOriginalRunWire !== record.originals.originalRunWire) {
            throw new Error('ModelResumeRunDefinitionMissing');
          }
          if (modelResumeFlights.has(ref.runDefinitionCid) || dispatchOwner!.operation(ref) !== undefined) {
            busy = true;
            continue;
          }
          const unresolved = checkpoints.journal.hasUnresolvedModelCalls(runId);
          if (retained.cancellationRequested) {
            checkpoints.journal.fenceRunCancellation({originalRunWire: record.originals.originalRunWire});
            await cancelEffectContinuation(ref);
            if (unresolved) busy = true;
            continue;
          }
          const runState = checkpoints.journal.getRunState(runId);
          if (runState === undefined) throw new Error('ModelResumeRunStateMissing');
          if (checkpoints.journal.isTerminalRunOutcome(runState.status)) {
            if (unresolved) busy = true;
            continue;
          }
          const active = checkpoints.journal.activeRunCheckpoint(runId);
          const parentCheckpoint = record.checkpointCid === null && active?.kind === 'read_access'
            ? active : undefined;
          if (active !== undefined && parentCheckpoint === undefined && (active.kind !== 'model_invocation' ||
              active.checkpointCid !== record.checkpointCid)) {
            // A later Source/Effect continuation owns this same Run now.
            if (unresolved) busy = true;
            continue;
          }
          let claim: CheckpointClaim | undefined;
          const claimCheckpointCid = record.checkpointCid ?? parentCheckpoint?.checkpointCid;
          if (claimCheckpointCid !== undefined) {
            if (runState.status !== 'resuming' || active === undefined) {
              if (unresolved) busy = true;
              continue;
            }
            const claimed = checkpoints.journal.claimResume(runId, {
              claimant: `model-host-${process.pid}-${randomUUID()}`,
              leaseMs: authorization?.leaseMs ?? 60000, binding: checkpoints.binding,
              expectedCheckpointCid: claimCheckpointCid});
            if (claimed.action !== 'claimed') {
              if (['busy', 'admitted'].includes(claimed.action)) busy = true;
              continue;
            }
            claim = claimed.claim;
          } else if (runState.status !== 'running') {
            if (unresolved) busy = true;
            continue;
          }
          let leaseFailure: unknown, originalCutHeld = false;
          const leaseMs = authorization?.leaseMs ?? 60000;
          const renewal = claim === undefined ? undefined : setInterval(() => {
            // This claimant must not change its own exact Journal observation
            // while it is committing the same pre-entry resource cut.
            if (originalCutHeld) return;
            try { checkpoints!.journal.renewResume(claim, leaseMs); }
            catch (error) {
              leaseFailure = error;
              dispatchOwner!.cancel(ref);
            }
          }, Math.max(1, Math.min(1000, Math.floor(leaseMs / 3))));
          renewal?.unref?.();
          const observeRestoredRun = journal!.observeRunCancellation(ref, moon, control);
          const assertCurrent = (cut?: ModelResumeCut) => {
            if (cut === 'end-model-journal-cut') {
              originalCutHeld = false;
              return;
            }
            if (leaseFailure !== undefined) throw leaseFailure;
            if (observeRestoredRun()?.cancellationRequested !== false) {
              throw new Error('ClientRunCancellationRequested');
            }
            // This is the live claim fence. Model and Effect permission stay
            // with their existing authorization and durable Entry checks.
            if (claim !== undefined) {
              if (originalCutHeld) checkpoints!.journal.assertResumeClaimCurrent(claim);
              else checkpoints!.journal.renewResume(claim, leaseMs);
              if (cut === 'begin-model-journal-cut') originalCutHeld = true;
            }
          };
          let restorationDispatchEntered = false;
          let restorationStopConfirmed = false;
          // An older physical-close record cannot acknowledge a new
          // continuation's reclamation. Only its current owner can do that.
          const restorationReclaimed = () => !restorationDispatchEntered || restorationStopConfirmed;
          const retainStoppedModelReconciliation = () => {
            const stopped = journal!.lookupRunDefinition(ref, moon, control);
            if (!checkpoints!.journal.hasUnresolvedModelCalls(runId) ||
                effectRun?.reconciliation(ref) !== undefined ||
                !restorationReclaimed() || stopped?.physicalCloseConfirmed !== true ||
                dispatchOwner!.operation(ref) !== undefined) return false;
            const reconciliation = issueInstalledUnpublishedRunState(moon, {runId,
              observedAt: now(), resultNames: stopped.resultNames!,
              dispatchReserved: true, preDispatchFailureConfirmed: false,
              cancelledBeforeStart: false, observedTerminalOutcome: 'none',
              executionUnknown: true});
            if (journal!.lookupRunDefinition(ref, moon, control)?.revision !== stopped.revision) return false;
            const lifecycle = checkpoints!.journal.getRunState(runId);
            if (claim !== undefined && lifecycle?.status === 'resuming' && leaseFailure === undefined) {
              checkpoints!.journal.completeResume(claim, {runStateWire: JSON.stringify(reconciliation)});
            } else if (claim === undefined && lifecycle?.status === 'running') {
              checkpoints!.journal.finishRun(runId, {status: 'needs_reconciliation',
                runStateWire: JSON.stringify(reconciliation)});
            }
            return checkpoints!.journal.getRunState(runId)?.status === 'needs_reconciliation';
          };
          const runRestoredModel = () => runWithRestoredModelInput(async retainInput => {
            assertCurrent();
            const current = journal!.lookupOwnedDefinition({...ref, requestId: retained.requestId}, moon, control);
            if (current === undefined || current.ref.runDefinitionCid !== ref.runDefinitionCid) {
              throw new Error('ModelResumeRunDefinitionMissing');
            }
            const submission = JSON.parse(canonicalValueJson(token!.snapshot!.submission));
            if (submission.requestId !== current.requestId ||
                !hostConnection(submission)) throw new Error('ModelResumeSubmissionMismatch');
            const inferOriginal = current.runAdmissionEvidence?.inferRunOriginal;
            if (inferOriginal !== undefined) {
              retainInput(preparation.retainModelRecoveryInput(moon, submission,
                current.requestIdentity as ModelRecoveryInputArgs[1], current.runDefinition, assertCurrent,
                () => !restorationReclaimed()));
              submission.preparedProgram = prepareSubmit.restoreInferOriginal(
                inferOriginal, current.runDefinition, current.requestIdentity,
                current.runAdmissionEvidence, submission);
              // The Journal-selected identity is the actual original used by
              // this restored Prepared. Equal fresh issuance is not custody.
              retainRestoredSourceFreeRequest(submission.preparedProgram, submission.requestId,
                current.requestIdentity);
            } else {
              // Restore through the SAME funded Request entrance used by cold
              // Effect recovery. A saved Prepared projection cannot stand in
              // for this pending Request's actual compiler/borrower.
              const originalIntent = journal!.originalSubmittedIntent(current.requestIdentity,
                {namespaceId}, moon, control);
              const materialWire = current.runAdmissionEvidence?.updateTargetRunOriginal?.materialsWire ??
                current.runAdmissionEvidence?.effectOriginalRunWire;
              await prepareRestoredModelEffectRequest(submission, originalIntent, materialWire, {
                retain: (request, intent, wire) => preparation.retainEffectRequestInput(moon, request, intent, undefined, wire),
                retainInput, prepare: prepareSubmit, assertIntent: prepareSubmit.assertSubmittedIntent,
                attach: (request, prepared) => localPreparationCustody.attach(request,
                  localPreparationCustody.adopt(prepared, request)),
              });
            }
            preparation.bindSourceRequest(submission, submission.preparedProgram);
            const requested = requestOf(submission);
            const admitted = journal!.resolveDefinition(requested.requested,
              {namespaceId}, moon, control);
            // Original observations above may retire entered calls. Resuming
            // work requires the complete current selection from this Request.
            assertRestoredModelRunSelection(moon, ref, admitted, () => inferSelections.get(submission.preparedProgram));
            assertCurrent();
            if (requested.effectful) {
              if (effectRun === undefined) throw new Error('InstalledEffectContinuationUnavailable');
              const accepted = await admitEffectDefinition(submission);
              if (accepted.ref.runDefinitionCid !== ref.runDefinitionCid) {
                throw new Error('ModelResumeRunDefinitionMismatch');
              }
              const facts = await effectRun.restoreComputation(accepted);
              assertCurrent();
              const modelResume: ModelEffectResume = {record, token: token!, claim, active: claim !== undefined,
                view: record.checkpointCid === null ? Object.freeze({kind: 'model_invocation',
                  prepareAttemptId: null, runId, runDefinitionCid: ref.runDefinitionCid}) : active,
                ...(parentCheckpoint === undefined ? {} : {parentResume: {
                  claim, checkpointCid: parentCheckpoint.checkpointCid}}),
                assertCurrent, observeStopped: () => { restorationStopConfirmed = true; }};
              restorationDispatchEntered = true;
              return executeEffectComputation(facts, undefined, undefined, modelResume);
            }
            if (parentCheckpoint !== undefined) throw new Error('ModelReadParentRunMismatch');
            if (inferOriginal === undefined) throw new Error('ModelResumeOriginalMaterialsUnavailable');
            const plan = planFor(submission, current.runDefinition.wire, requested.requested);
            if (originalModelRunWire(plan.compiled, plan.runDefinition) !== record.originals.originalRunWire) {
              throw new Error('ModelResumeOriginalAdmissionChanged');
            }
            restorationDispatchEntered = true;
            return dispatchOwner!.track(ref, {
              run: async ({signal, retainExecution, beginPhysicalWork}) => {
                assertCurrent();
                signal.throwIfAborted();
                return runInfer({preparedProgram: submission.preparedProgram, plan,
                  store: store!, principalId, signal, retainExecution, beginPhysicalWork,
                  submission: token!.snapshot!.submission, existingModel: record, modelClaim: claim,
                  assertCurrent});
              },
              observeStopped: async () => {
                await observeNodeRestoredModelStop({ref,
                  journal: journal!, store: store!, checkpoints, moon, control, cleanupConfirmed: true,
                  physicalStopConfirmed: true});
                restorationStopConfirmed = true;
              },
            });
          });
          const flight = runRestoredModel().then(async result => {
            if (leaseFailure !== undefined) throw leaseFailure;
            if ((result as DispatchResultStatus)?.status === 'waiting_checkpoint') return;
            const lifecycle = checkpoints!.journal.getRunState(runId);
            if ((result as DispatchResultStatus)?.status === 'needs_reconciliation') {
              const unresolvedModel = checkpoints!.journal.hasUnresolvedModelCalls(runId);
              const effectReconciliation = effectRun?.reconciliation(ref);
              // This restoration returned only after its physical Owner's
              // stop and cleanup. Retain its unresolved outcome in the same
              // Run journal, so later sweeps do not reopen a Running frame.
              if (unresolvedModel) {
                retainStoppedModelReconciliation();
                return;
              }
              const reconciliation = effectReconciliation;
              if (reconciliation !== undefined) {
                if (claim !== undefined && lifecycle?.status === 'resuming') {
                  checkpoints!.journal.completeResume(claim,
                    {runStateWire: JSON.stringify(reconciliation)});
                } else if (claim === undefined && lifecycle?.status === 'running') {
                  checkpoints!.journal.finishRun(runId, {status: 'needs_reconciliation',
                    runStateWire: JSON.stringify(reconciliation)});
                }
              }
              return;
            }
            if (['failed_without_effect_dispatch', 'failed_effect_set'].includes((result as DispatchResultStatus)?.status!)) {
              if (!checkpoints!.journal.hasUnresolvedModelCalls(runId) &&
                  dispatchOwner!.operation(ref) === undefined) {
                if (claim !== undefined && lifecycle?.status === 'resuming') {
                  checkpoints!.journal.completeResume(claim, {status: 'failed'});
                } else if (claim === undefined && lifecycle?.status === 'running') {
                  checkpoints!.journal.finishRun(runId, {status: 'failed'});
                }
              }
              return;
            }
            if (await store!.confirmCommittedIndex(ref) === undefined) return;
            const published = await inspectAuthorizedRunState(stateService,
              {indexKey: ref, principalId, purpose: 'inspect'});
            if (published.status !== 'succeeded') return;
            const current = checkpoints!.journal.getRunState(runId);
            if (claim !== undefined && current?.status === 'resuming') {
              checkpoints!.journal.completeResume(claim, {runStateWire: JSON.stringify(published)});
            } else if (claim === undefined && current?.status === 'running') {
              checkpoints!.journal.finishRun(runId, {status: 'succeeded',
                runStateWire: JSON.stringify(published)});
            }
          }).catch(async error => {
            const code = error?.code ?? error?.message;
            // Cancellation can win before this restoration physically enters.
            // Its confirmed prior stop still retains unknown Model responsibility;
            // it must not leave a Running journal that only public lookup projects.
            if (retainStoppedModelReconciliation()) return;
            const stopped = journal!.lookupRunDefinition(ref, moon, control);
            const cancellation = stopped?.physicalCloseConfirmed === true
              ? await observeNodeRunCancellation({ref, journal: journal!, store: store!, checkpoints,
                  moon, control, cleanupConfirmed: restorationReclaimed(),
                  physicalStopConfirmed: stopped.physicalCloseConfirmed}, stopped)
              : {cancelled: false as const};
            if (cancellation.cancelled &&
                restorationReclaimed() &&
                journal!.lookupRunDefinition(ref, moon, control, cancellation.frame) === cancellation.frame) {
              const state = checkpoints!.journal.getRunState(runId);
              if (claim !== undefined && state?.status === 'resuming' && leaseFailure === undefined) {
                checkpoints!.journal.completeResume(claim, {status: 'cancelled'});
              } else if (claim === undefined && state?.status === 'running') {
                checkpoints!.journal.finishRun(runId, {status: 'cancelled'});
              }
              return;
            }
            if ((code === 'ModelSavedTerminalFailure' || isModelCredentialRefusal(error?.primaryFailure ?? error)) &&
                stopped?.physicalCloseConfirmed === true && restorationReclaimed() &&
                !checkpoints!.journal.hasUnresolvedModelCalls(runId)) {
              const state = checkpoints!.journal.getRunState(runId);
              if (claim !== undefined && state?.status === 'resuming' && leaseFailure === undefined) {
                checkpoints!.journal.completeResume(claim, {status: 'failed'});
              } else if (claim === undefined && state?.status === 'running') {
                checkpoints!.journal.finishRun(runId, {status: 'failed'});
              }
              return;
            }
            const detail = error?.authorization?.detail;
            const policyRefusal = error?.authorization?.action === 'deny' ||
              originalModelPlanReplayRefusal(error?.primaryFailure ?? error, ref) !== undefined ||
              ['ApprovalExpired', 'ModelRunExpired',
                'ModelCheckpointConfigurationChanged', 'InstalledInferAuthorityUnavailable',
                'InstalledModelEgressUnavailable'].includes(code) ||
              ['ApprovalExpired', 'ModelRunExpired'].includes(detail);
            if (claim !== undefined && parentCheckpoint === undefined && policyRefusal && leaseFailure === undefined &&
                dispatchOwner!.operation(ref) === undefined) {
              try {
                const current = checkpoints!.journal.readModelCalls(record.inventory);
                if (current.slots.every(slot => slot.attempts.length === 0)) {
                  checkpoints!.journal.refuseUnsentModelResume(record.checkpointCid!,
                    ref.runDefinitionCid, claim);
                }
              } catch (failure) {
                diagnostic('model_refusal_unresolved', {ref,
                  code: (failure as ContinuationFailure)?.code ?? (failure as ContinuationFailure)?.message});
              }
            }
            diagnostic('model_resume_failed', {ref, code});
          }).finally(() => {
            if (renewal !== undefined) clearInterval(renewal);
            modelResumeFlights.delete(ref.runDefinitionCid);
            modelController!.release(token);
          });
          transferred = true;
          modelResumeFlights.set(ref.runDefinitionCid, flight);
          try {observation?.retainOperation?.(flight);} catch { /* Optional metadata. */ }
          busy = true;
        } catch (error) {
          busy = true;
          diagnostic('model_recovery_failed', {scopeCid: record.scopeCid,
            code: (error as ContinuationFailure)?.code ?? (error as ContinuationFailure)?.message});
        } finally { if (!transferred) modelController.release(token); }
      }
      if (page.length < 100) break;
      after = page.at(-1)!.scopeCid;
    }
    return busy;
  };
  const ownerCursorCodec = selectOwnerCursorCodec();
  const authorizeObservation = (value: HostConnectionInput & RunObservationInput) => hostConnection(value) &&
    journal!.lookupRunDefinition(value.ref,moon,control) !== undefined;
  ownerViews=installedEffect === undefined ? undefined : installClientEffectObservations({moon, projection:ownerObservationControl,
    root:join(root,'state','effects','ledger'),authorize:authorizeObservation});
  const observeOwners = installClientOwnerObservations({
    control:ownerObservationControl, authorizeRun:authorizeObservation, codec:ownerCursorCodec,maxEntries:1000,maxWireBytes:65536,
    sourcesFor:(value): Awaited<ReturnType<Parameters<typeof installClientOwnerObservations>[0]['sourcesFor']>> => {
      const {ref,principalId:actual}=value;
      const retained=journal!.lookupRunDefinition(ref,moon,control);
      const owned=ownerViews === undefined ? undefined : journal!.lookupOwnedDefinition({
        ...ref,requestId:retained!.requestId},moon,control);
      return [{owner:{kind:'run',scopeCid:ref.authorityScopeCid,streamCid:ref.runDefinitionCid},
        history:'not_provided',authorize:authorizeObservation,
        readSnapshot:async () => ({value:await observeRun({ref,principalId:actual})})},
        ...(ownerViews?.sources(owned,value as Parameters<NonNullable<typeof ownerViews>['sources']>[1]) ?? [])];
    },
  });
  const runPlan = installClientRunPlan({authorize: authorizeObservation, control,
    lookupOriginal: ref => journal!.lookupRunPlanOriginal(ref, moon, control)});
  // Only the admitted installed Request owner and its actual compiled read
  // ports enable this operation. It never borrows Result permission or a
  // producing Run's reservation, including authorized old NotProjected reads.
  const runExplanation = preparation !== undefined &&
    ['clientProgramBeginRequestExplanationRead', 'clientProgramReserveRequestExplanationRead',
      'clientProgramReadRequestExplanation', 'clientProgramRequestExplanationReadIssueCode']
      .every(name => typeof moon[name] === 'function')
    ? installClientRunExplanation<Parameters<typeof authorizeLocalRun>[0],
      NonNullable<ReturnType<ClientJournal['probeRunExplanationOriginal']>>>({authorize: hostConnection,
      authorizeEgress: (_selected, operation) => authorizeLocalRun(operation, operation),
      probeOriginal: ref => journal!.probeRunExplanationOriginal(ref),
      lookupOriginal: (ref, extent) => journal!.readRunExplanationOriginal(ref, extent),
      readWorkspace}) : undefined;
  const runExplanationContext = preparation !== undefined &&
    ['clientProgramBeginRequestExplanationContextRead', 'clientProgramReserveRequestExplanationContextRead',
      'clientProgramReadRequestExplanationContext', 'clientProgramRequestExplanationReadIssueCode']
      .every(name => typeof Object.getOwnPropertyDescriptor(moon, name)?.value === 'function')
    ? installClientRunExplanation<Parameters<typeof authorizeLocalRun>[0],
      NonNullable<ReturnType<ClientJournal['probeRunExplanationContextOriginal']>>, true>({authorize: hostConnection, context: true,
      authorizeEgress: (_selected, operation) => authorizeLocalRun(operation, operation),
      authorizeCurrent: (_selected, operation) => authorizeCurrentLocalRun(operation, operation),
      probeOriginal: ref => journal!.probeRunExplanationContextOriginal(ref),
      lookupOriginal: (ref, extent) => journal!.readRunExplanationContextOriginal(ref, extent as Parameters<ClientJournal['readRunExplanationContextOriginal']>[1]),
      readWorkspace}) : undefined;
  const interactiveJournal = journal;
  const interactiveDispatch = dispatchOwner;
  const runSample = preparation !== undefined && interactiveJournal !== undefined && interactiveDispatch !== undefined
    ? installClientRunSample<ReturnType<typeof control.admit>,
      NonNullable<ReturnType<ClientJournal['probeRunExplanationOriginal']>>>({
      authorize: request => {
        const access = {principalId: request.principalId, indexKey: request.ref};
        return hostConnection(request) && authorizeLocalRunImmediate(access, undefined) === true &&
          sampleReadImmediate(access) === true;
      }, control,
      probeOriginal: ref => interactiveJournal.probeRunExplanationOriginal(ref),
      lookupOriginal: (ref, extent) => interactiveJournal.readRunExplanationOriginal(ref, extent),
      readRetained: (ref, selected, custody) => interactiveJournal.readRetainedRelationSample(ref, selected, custody, control),
      readNextRetained: (request, selected, authorize, reserve, bindProducer) => interactiveDispatch.readDebugNextSample(
        request.ref, {principalId: request.principalId, connection: request.connection, authorize},
        selected, reserve, bindProducer),
      observeNext: (request, authorize) => interactiveDispatch.observeDebugTask(
        request.ref, {principalId: request.principalId, connection: request.connection, authorize}),
      readWorkspace,
    }) : undefined;
  type ResumeInput = Parameters<NonNullable<Parameters<typeof installClientRunResume>[0]['resumeOriginal']>>;
  const authorizeDebugResume = (request: HostConnectionInput & Readonly<{ref: WireRunRef}>) =>
    hostConnection(request) && resumeImmediate({principalId: request.principalId, indexKey: request.ref}) === true &&
    hostConnection(request);
  const reopeningDebugEntries = new Set<string>();
  const reopenDebugEntry = async (ref: ResumeInput[0], actor: ResumeInput[1], wire: ResumeInput[2]) => {
    if (preparation === undefined || interactiveJournal === undefined || interactiveDispatch === undefined ||
        admitPreparedSubmission === undefined) throw clientOperationError('ClientOperationUnavailable');
    const key = ref.runDefinitionCid;
    reopeningDebugEntries.add(key);
    let input: RequestInputRetention | undefined, transferred = false;
    try {
      const original = interactiveJournal.restoreUnstartedDebugEntry(ref, wire,
        {current: actor.authorize, reserve: actor.reserveOriginal}, moon, control);
      const {accepted, park, profile, identity} = original;
      if (profile !== sourceFreeDebugProfile) throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      // The accepted intent supplies the funded input. The attached
      // connection supplies current authority and the request's abort.
      const request = {requestId: accepted.requestId, principalId: actor.principalId,
        connection: actor.connection, signal: actor.signal};
      input = preparation.retainEffectRequestInput(moon, request, original.intent, undefined);
      const prepared = await prepareSubmit(request);
      original.assertCurrent();
      prepareSubmit.assertSubmittedIntent(prepared, original.intent);
      if (prepareSubmit.kindOf(prepared) !== 'effect_free' ||
          moon.clientProgramAcquisitionCount(prepared) !== 0 ||
          moon.clientProgramSerializationOccurrences(prepared).length !== 0) {
        throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      }
      const infers = checked(moon.clientProgramComposedInferOccurrences(prepared));
      if (!Array.isArray(infers) || infers.length !== 0) {
        throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      }
      retainRestoredSourceFreeRequest(prepared, accepted.requestId, identity);
      const submission = localPreparationCustody.attach(request,
        localPreparationCustody.adopt(prepared, request));
      if (submission.preparedProgram !== prepared) {
        throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      }
      const preparedSubmission = submission as typeof request & {preparedProgram: typeof prepared};
      preparation.bindSourceRequest(preparedSubmission, prepared);
      const held: HeldAdmission & DispatchHeld = {sampleProfile: profile, debugEntryExpiresAt: park.expiresAt};
      admitPreparedSubmission(preparedSubmission, held);
      held.plan = planFor(preparedSubmission, accepted.runDefinition.wire, identity);
      const evidence = sourceFreeValuesAdmissionEvidence(held.plan);
      if (held.plan.runDefinition.identity !== ref.runDefinitionCid ||
          held.plan.runDefinition.wire !== accepted.runDefinition.wire ||
          evidence === undefined || accepted.runAdmissionEvidence === undefined ||
          evidence.prepared !== accepted.runAdmissionEvidence.prepared ||
          evidence.authorization !== accepted.runAdmissionEvidence.authorization) {
        throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      }
      original.assertCurrent();
      if (interactiveDispatch.live(ref)) throw clientOperationError('ClientRunDebugEntryRevisionConflict');
      const ready = Promise.withResolvers<void>();
      held.retainedDebugEntry = {park: {...park, entryStep: original.entryStep},
        assertCurrent: original.assertCurrent, ready: ready.resolve};
      const physical = interactiveDispatch.start(preparedSubmission, identity, accepted, held,
        checkpoints === undefined ? undefined : () => settleHeldRun(accepted, runIdOf(accepted)));
      transferred = true;
      await Promise.race([ready.promise, physical.then(() => {
        throw clientOperationError('ClientRunDebugEntryOriginalUnavailable');
      })]);
      input.finish('returned');
      input = undefined;
      actor.signal?.throwIfAborted();
      return interactiveDispatch.resumeDebugTask(ref, actor, wire);
    } catch (cause) {
      const retainedInput = input;
      if (retainedInput === undefined) throw cause;
      throw retainInstalledHostRuntimeFailure(cause, () => retainedInput.finish(transferred ? 'returned' : 'failed'));
    } finally {
      reopeningDebugEntries.delete(key);
    }
  };
  const controlOperations = preparation !== undefined && interactiveDispatch !== undefined && interactiveJournal !== undefined
    ? installConfiguredControlOperations(interactiveDispatch, interactiveJournal) : {};
  function installConfiguredControlOperations(dispatch: NonNullable<typeof interactiveDispatch>, original: ClientJournal) {
    const history = {
      authorize: request =>
        hostConnection(request) && authorizeLocalRunImmediate(
          {principalId: request.principalId, indexKey: request.ref}, undefined) === true && hostConnection(request),
      lookupHistory: (operation, request, actor) =>
        control.readConfiguredControlHistory(original, canonicalJson(operation), request,
          actor.authorize, actor.reserve, actor.reserveConstruction),
      readWorkspace,
    } satisfies ControlHistoryInstallation;
    return {
      lookupControlOperation: installClientControlHistoryLookup(history),
      resumeRun: installClientRunResume({...history, commandMaxWireBytes: controlHistoryLimits.maxWireBytes,
        authorizeResume: authorizeDebugResume,
        completeResume: moon.clientNodeProjectDebugResumeReply,
        resumeOriginal(ref, actor, wire) {
          if (reopeningDebugEntries.has(ref.runDefinitionCid)) throw clientOperationError('ClientRunDebugEntryRevisionConflict');
          return dispatch.live(ref) ? dispatch.resumeDebugTask(ref, actor, wire) : reopenDebugEntry(ref, actor, wire);
        },
      }),
    };
  }
  type RunInspectOriginal = NonNullable<ReturnType<ClientJournal['lookupRunDefinition']>>;
  const inspectRun = installClientRunInspect<RunDefinitionProjection, unknown, unknown, unknown, RunInspectOriginal>({
    projection: moon.clientNodeInspectProjection(),
    selectOriginal: moon.clientNodeInspectRun,
    authorize: (request, operation) => hostConnection(request) && authorizeLocalRun(operation, operation),
    authorizeCurrent: (request, operation) => hostConnection(request) &&
      authorizeCurrentLocalRun(operation, operation) === true && hostConnection(request),
    observeOwners, control,
    lookupOriginal: ref => journal!.lookupRunDefinition(ref, moon, control),
    ...(preparation === undefined || interactiveDispatch === undefined || interactiveJournal === undefined ? {} : {
      authorizeResume: authorizeDebugResume,
      observeDebugPause(request, authorize, resume, original, reserveOriginal) {
        const {ref, principalId, connection} = request;
        const live = interactiveDispatch.observeDebugInspect(ref, {principalId, connection, authorize}, resume);
        if (live !== undefined || interactiveDispatch.live(ref)) return live;
        const park = interactiveJournal.observeUnstartedDebugEntry(original, authorize);
        if (park === undefined || interactiveDispatch.live(ref)) return undefined;
        if (park.kind === 'unavailable') throw clientOperationError('ClientOperationUnavailable');
        const entry = park.entryStep;
        let resumeAvailable: boolean | undefined;
        if (resume !== undefined) {
          const admitted = entry !== undefined && reserveOriginal !== undefined &&
            original.runAdmissionEvidence?.debugEntryProfileWire === sourceFreeDebugProfile &&
            resume() === true && authorize() === true
            ? interactiveJournal.admitUnstartedDebugEntry(original, {current: authorize, reserve: reserveOriginal}) : undefined;
          resumeAvailable = entry !== undefined && admitted?.stepId === entry.stepId &&
            admitted.logicalMapCid === entry.logicalMapCid && resume() === true && authorize() === true;
        }
        if (interactiveDispatch.live(ref)) return undefined;
        return Object.freeze({revision: park.revision, pausedAt: park.pausedAt, expiresAt: park.expiresAt,
          logicalMapCid: entry?.logicalMapCid ?? null, runRef: ref, ttlPolicy: 'original_debug_entry_deadline',
          ...(entry === undefined ? {} : {nextStepId: entry.stepId}),
          ...(resumeAvailable === undefined ? {} : {resumeAvailable})});
      },
      readWorkspace,
    }),
  });
  const authorizeRetainedConnection = createLocalReadConnectionAuthorization({profile: 'retained', checkpointOperation,
    checkpointConnection, hostConnection, authorizeLocalRun, namespaceId, authorityScopeCid});
  const hostOperations = {
    observe: observed,
    // A service Workspace is an installed network target label. It does not
    // replace the Local namespace, root-derived authority scope or policy.
    workspaceForPrincipal: () => workspaceId,
    authorizeConnection: (request: Parameters<typeof authorizeRetainedConnection>[0]) =>
      authorizesSubmissionOperation(request.operation) && authorizeRetainedConnection(request),
    // Inspect and Explanation check the Account on their own selected reads,
    // before even the scalar Journal probe. Other read entry rules stay intact.
    negotiate, prepareSubmit, check, plan, staticEffectExplanation, inspectRun, runPlan, runExplanation,
    runExplanationContext, runSample, ...controlOperations, attach,
    // New execution requires the authenticated original intent. Historical
    // request/Run observation remains available without relabeling its identity.
    submit: refuseSubmissionWithoutReference,
    submitIntent: submissionService.submitAttempt,
    submitNamedIntent: submissionService.submitNamedAttempt,
    lookupSubmission: submissionService.lookupSubmission,
    lookupRequest: lookupHeld,
    stateService, ...bindNodeResultAccess(resultService),
    observeRun, observeOwners, wait, reconcile, cancel, lookupCancellation, cancelRequest,
    ...checkpointOperations,
    // Discovery of the installed source, when its adapter serves it.
    discovery: sourceProfile?.discovery,
  };
  if (checkpoints !== undefined) {
    await checkpoints.start({inspect: inspectHeld, resume: resumeHeld,
      abandon: abandonHeld, observe: observeHeldRun,
      cancelRun: cancelHeldRun,
      models: modelController === undefined ? undefined : {
        sweep: sweepModelRuns,
        drain: () => Promise.allSettled([...modelResumeFlights.values()]),
      },
      effects: effectRun === undefined ? undefined : {
        sweep: sweepEffectRuns,
        async drain() {
          await effectSettlements.drain(effectResumeFlights, effectRetirementFlights);
        },
      }});
  }
  const installation = Object.freeze<InProcessInstall>({
    authenticate: () => principalId,
    bindOwnedRequest,
    ...bindInstalledResultObservation(preparation, observation),
    ...hostOperations, maxRowBytes: resultReadLimits.maxRowWireBytes,
  });
  if (preparation.requestPreparation() !== selectedRequestPreparation) {
    throw clientOperationError('InstalledSourcePreparationChanged');
  }
  const answerCheckpoint = mockAccount === undefined ? undefined : answerLocalCheckpoint;
  const opened = Object.assign(host, {answerCheckpoint,
    store: store!, journal: journal!, hostOperations, checkpoints, runAcceptance, diagnostic,
    closeRequestJournal: closeHostRequestJournal,
    observation, ownerViews,
    ...(preparation === undefined ? {} : {initialControl: preparation.initialControl}),
    dispatchOwner, inspectAcquisition, sourceProfile, installedEffect,
    retireTerminalEffects,
    stopModelRuntime() { modelRuntimeClosing = true; }, retireModelRuntime});
  installedLocalIngress = installation;
  return opened;
  } catch (cause) {
    diagnostic?.close();
    effectEvidenceKey?.key.fill(0);
    throw await retainInstalledHostInitializationFailure(cause,
      {journal, closeJournal: closeHostRequestJournal, store, checkpoints: runAcceptance, dispatchOwner,
        sourceProfile, installedEffect, observation, ownerViews,
        closeInitializationJournal: publicationOpeningFailure !== undefined && publicationOpeningFailure.cause === cause
          ? closeHostRequestJournal : undefined});
  }
    };
    const activate = () => {
      if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
      if (activationFlight === undefined) {
        // One actual Host and one optional service construction. Publish the
        // flight before any fallible constructor; retain its original failure
        // and cleanup rather than trying another Store/key/Host on retry.
        activationFlight = Promise.resolve().then(initializePublicationServices)
          .catch(cause => {
            activationFailure = {cause,cleanupObserved:false,statusObserved:false,retryObserved:false};
            modelRuntimeClosing = true;
            // Retain successful observations as soon as the original failure
            // is owned, before another continuation or the first shutdown can
            // replace them. A failed getter has supplied no observation and
            // remains retryable under this same holding, never a new owner.
            try {
              activationFailure.cleanup = cause?.cleanupHandle;
              activationFailure.cleanupObserved = true;
            } catch { /* The same failed initializer still owns this duty. */ }
            if (activationFailure.cleanupObserved) {
              try {
                activationFailure.status = activationFailure.cleanup?.status;
                activationFailure.statusObserved = true;
              } catch { /* Retry only the still-unobserved getter at shutdown. */ }
              try {
                activationFailure.retry = activationFailure.cleanup?.retry;
                activationFailure.retryObserved = true;
              } catch { /* Status failure cannot discard another observed method. */ }
            }
            throw cause;
          });
      }
      return activationFlight;
    };
    // Local retains its deferred services. Remote preserves its existing
    // eager construction, now under the SAME selected preparation owner.
    if (mode === 'remote') return await activate();
    const runObserved = (operation: Parameters<BootstrapPort['perform']>[0], execute: () => Promise<unknown>) =>
      observation === undefined ? execute() : observation.run(operation, undefined, execute);
    const bootstrapPort = bindInstalledLocalPort(originalRequestPreparation, [{
      authenticate: () => principalId,
      authorizeConnection: hostConnection,
      workspaceForPrincipal: () => workspaceId,
      negotiate, maxRowBytes: resultReadLimits.maxRowWireBytes, observe: diagnostic,
      bindOwnedRequest: originalRequestPreparation === undefined ? undefined :
        (parent,derived) => preparation.bindSourceRequest(parent,derived),
    }, async (operation, execute) => {
      const opened = await activate();
      const installed = installedLocalIngress;
      if (opened !== host || installed === undefined) throw clientOperationError('InstalledHostPreparationChanged');
      if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
      preparation.beforeResultPublicationOperation(operation);
      const result = await runObserved(operation, () => execute(installed));
      preparation.assertResultPublicationCurrent();
      return result;
    }, () => installedLocalIngress], {
      answerCheckpoint: originalSourcePreparation === undefined ? undefined
        : async (summary, decision, signal) => {
          if (modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
          const opened = await activate();
          if (opened !== host || modelRuntimeClosing ||
              typeof opened.answerCheckpoint !== 'function') {
            throw clientOperationError('CheckpointSignerUnavailable');
          }
          return opened.answerCheckpoint(summary, decision, signal);
        },
      async withOperation(operation, perform) {
        if (installedLocalIngress === undefined && modelRuntimeClosing) throw clientOperationError('ClientHostClosing');
        return installedLocalIngress === undefined ? perform() : runObserved(operation, perform);
      },
    });
    return Object.assign(host, {port:bootstrapPort,journal,sourceProfile,installedEffect,
      closeRequestJournal: closeHostRequestJournal,
      diagnostic,observation,initialControl:preparation.initialControl,
      stopModelRuntime() { modelRuntimeClosing = true; },retireModelRuntime,
      async prepareShutdown() {
        // Stop new work, then observe the SAME already-started activation to
        // terminal. Never interrupt a child or treat its Promise as an ACK.
        modelRuntimeClosing = true;
        if (activationFlight !== undefined) {
          try { await activationFlight; }
          catch {
            const cause = activationFailure!.cause;
            // Retain each successfully observed callback and its receiver.
            // Only a getter that has not produced an observation may be
            // observed again; later replacement cannot ACK this failure.
            if (!activationFailure!.cleanupObserved) {
              activationFailure!.cleanup = (cause as {cleanupHandle?: ActivationFailure['cleanup']} | undefined)?.cleanupHandle;
              activationFailure!.cleanupObserved = true;
            }
            const cleanup = activationFailure!.cleanup;
            if (!activationFailure!.statusObserved) {
              activationFailure!.status = cleanup?.status;
              activationFailure!.statusObserved = true;
            }
            if (!activationFailure!.retryObserved) {
              activationFailure!.retry = cleanup?.retry;
              activationFailure!.retryObserved = true;
            }
            const status = activationFailure!.status, retry = activationFailure!.retry;
            if (typeof status !== 'function' || typeof retry !== 'function') throw cause;
            if (Reflect.apply(status,cleanup,[])?.pending !== false) {
              await Reflect.apply(retry,cleanup,[]);
            }
            if (Reflect.apply(status,cleanup,[])?.pending !== false) throw cause;
          }
        }
        for (const recovered of localSigningRecoveries) await releaseLocalSigningRecovery(recovered);
      },
      closePublicationStore() {
        // The acquired Store remains under the original publication owner,
        // including an early Project Account adoption before activation.
        if (store !== undefined) return store.close();
      },
    });
  } catch (cause) {
    // The optional initializer already retained/attempted these exact child
    // duties. Do not add another close of the same Journal/Store here.
    if (activationFlight !== undefined) throw cause;
    diagnostic?.close();
    effectEvidenceKey?.key.fill(0);
    throw await retainInstalledHostInitializationFailure(cause,
      {journal, closeJournal: closeHostRequestJournal, store, checkpoints: runAcceptance, dispatchOwner,
        sourceProfile, installedEffect, observation, ownerViews});
  }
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
    // Use the owned carrier through finalization, not the original exception's
    // potentially effectful cleanup getters. Only completed duties expose it.
    if (retained === failure && failure.cleanupHandle.status().pending === false) throw cause;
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
  let closing = false;
  return Object.freeze({
    handler(request: Parameters<HttpRequestHandler>[0], response: Parameters<HttpRequestHandler>[1]) {
      if (closing) {
        response.writeHead(503, {'content-type': 'application/json'});
        response.end(JSON.stringify({code: 'ClientHostClosing'}));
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
      closing = true;
      while (handling.size > 0) {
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

function localPublicationStoreOptions(root: string, storeAuthorityCid: string, privateEvidenceKey?: Uint8Array) {
  return {
    directory: join(root, 'publication'), storeAuthorityCid,
    ...hostResultStorePolicy, privateEvidenceKey,
  };
}

// Publishing is an explicit pre-start operation. Keep its actual first Root
// admission through key creation and Store adoption, instead of leaving a
// marker that makes the later Host look like an existing, keyless installation.
// These existing owners grant no Run, Site, request or provider operation.
async function preparePublicationRoot(root: string, principalId: string) {
  const host = {};
  const originals = {host, installation: {root}, generation: host,
    supplier: preparePublicationRoot, moduleLifetime: import.meta};
  const journal = prepareOrdinaryHostJournal(originals);
  const closeJournal = originalInitialControlClose(journal);
  let result: ReturnType<typeof prepareOrdinaryHostResult> | undefined;
  let closeResult: InitialClose | undefined;
  let accountConstruction: ReturnType<typeof createAccountConstruction> | undefined;
  let hostInitialization: Parameters<typeof openHostInitializationPreparation>[0] | undefined;
  async function closeServices() {
    if (accountConstruction !== undefined && await accountConstruction.close() !== true) {
      throw clientOperationError('AccountReadCleanupPending');
    }
    if (hostInitialization !== undefined) {
      closeHostInitializationPreparation(hostInitialization);
      hostInitialization = undefined;
    }
    if (closeResult !== undefined) await closeResult();
    await closeJournal();
  }
  try {
    const rootCreation = await journal.admitRootFormat(root);
    const moon = await import(runtimeUrl.href);
    hostInitialization = {};
    const parent = openHostInitializationPreparation(hostInitialization, moon, originals.installation,
      () => journal.assertInitializationCurrent(),
      () => accountConstruction?.pending() ?? false);
    accountConstruction = createAccountConstruction({moon, current: () => journal.assertInitializationCurrent(),
      prepareRead: () => moon.clientProgramPrepareHostAccountRead(parent)});
    if (rootCreation === 'new') {
      await prepareOrdinaryLocalAccount({root, principal: principalId,
        preparedOriginal: journal.privateEvidenceInitializationOwnership(), rootCreation, accountConstruction});
    }
    journal.assertInitializationCurrent();
    const control = runtimeCore(moon).publicationControl;
    const storeAuthorityCid = localPublicationStoreAuthorityCid(root, principalId);
    result = prepareOrdinaryHostResult(originals, Object.freeze({root, storeAuthorityCid, control}),
      readHostResultPublicationRunRequirements, readHostEffectResultPublicationRunRequirements);
    closeResult = originalInitialControlClose(result);
    await result.initialize();
    await result.openStore(localPublicationStoreOptions(root, storeAuthorityCid), control);
    await closeServices();
    return moon;
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {journal, closeJournal: closeServices});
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
  const moon = await preparePublicationRoot(root, principalId);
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
  if (!hasCanonicalHostDatabase(root)) return publish(await preparePublicationRoot(root, principalId));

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
  let resultPublication: SelectedHostResult | undefined;
  let resultPublicationClose: InitialClose | undefined;
  let resultPublicationFlight: Promise<SelectedHostResult> | undefined;
  let resultReadWorkspace: ReturnType<typeof createLocalResultReadWorkspace> | undefined;
  let hostJournal: SelectedHostJournal | undefined;
  let hostJournalClose: SelectedHostJournal['close'] | undefined;
  let hostJournalOpen: SelectedHostJournal['openRequestJournal'] | undefined;
  let hostJournalOpenValues: SelectedHostJournal['openCanonicalValuesInstallation'];
  let valuesInstallationFlight: ReturnType<OpenCanonicalValuesInstallation> | undefined;
  let valuesPublication: Awaited<ReturnType<Awaited<ReturnType<OpenCanonicalValuesInstallation>>['openPublisher']>> | undefined;
  let hostJournalCloseValues: SelectedHostJournal['closeValuesJournal'];
  let closeSelectedValuesJournal: (() => Promise<Readonly<{pending: boolean}>>) | undefined;
  let hostJournalOwnership: SelectedHostJournal['publicationOwnership'] | undefined;
  let hostJournalFlight: Promise<SelectedHostJournal> | undefined;
  let hostJournalAdmitRootFormat: SelectedHostJournal['admitRootFormat'] | undefined;
  let hostJournalOpenAttempted = false;
  function openSelectedHostJournal<Args extends unknown[], Journal>(
      open: ((...args: Args) => Journal) | undefined, args: Args): Journal {
    assertInitialControlHostPreparation(originals);
    if (hostJournalOpenAttempted || hostJournal === undefined || typeof open !== 'function') {
      throw clientOperationError('HostJournalPreparationUnavailable');
    }
    // Claim the original attempt before entering its factory. A partial open
    // stays with this owner and cannot try another Journal format.
    hostJournalOpenAttempted = true;
    return Reflect.apply(open, hostJournal, args);
  }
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
    if (resultPublication !== undefined) {
      resultPublicationClose ??= resultPublication.close;
      if (typeof resultPublicationClose !== 'function') {
        throw clientOperationError('HostResultPublicationCleanupPending');
      }
      const observation = await Reflect.apply(resultPublicationClose, resultPublication, []);
      const pending = observation !== null && typeof observation === 'object'
        ? Object.getOwnPropertyDescriptor(observation, 'pending') : undefined;
      if (pending === undefined || !Object.hasOwn(pending, 'value') || pending.value !== false) {
        throw clientOperationError('HostResultPublicationCleanupPending');
      }
      resultPublication = resultPublicationClose = resultPublicationFlight = undefined;
      record.resultPublication = undefined;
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
      hostJournal = hostJournalClose = hostJournalOpen = hostJournalOwnership = undefined;
      hostJournalAdmitRootFormat = hostJournalOpenValues = hostJournalCloseValues = undefined;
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
        hostJournalOpen = original.openRequestJournal;
        hostJournalOpenValues = original.openCanonicalValuesInstallation;
        hostJournalCloseValues = original.closeValuesJournal;
        hostJournalOwnership = original.publicationOwnership;
        hostJournalAdmitRootFormat = original.admitRootFormat;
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
    admitRootFormat(root: string) {
      assertInitialControlHostPreparation(originals);
      if (hostJournal === undefined || typeof hostJournalAdmitRootFormat !== 'function') {
        throw clientOperationError('HostJournalPreparationUnavailable');
      }
      return Reflect.apply(hostJournalAdmitRootFormat, hostJournal, [root]);
    },
    openRequestJournal(directory: string, options: Parameters<SelectedHostJournal['openRequestJournal']>[1]) {
      return openSelectedHostJournal(hostJournalOpen, [directory, options]);
    },
    openCanonicalValuesInstallation(...args: Parameters<OpenCanonicalValuesInstallation>) {
      assertInitialControlHostPreparation(originals);
      const owner = hostJournal, open = hostJournalOpenValues, close = hostJournalCloseValues;
      if (owner === undefined || typeof open !== 'function' || hostJournalOpenAttempted ||
          typeof close !== 'function' || !Object.is(args[1].moon, moon) || resultPublicationFlight !== undefined) {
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
    prepareResultPublication() {
      assertInitialControlHostPreparation(originals);
      if (valuesInstallationFlight !== undefined) throw clientOperationError('HostResultPublicationUnavailable');
      if (resultPublicationFlight !== undefined) return resultPublicationFlight;
      resultPublicationFlight = Promise.resolve().then(async () => {
        const original = await prepareHostResultPublicationInstallation(originals!);
        if (original === undefined || original === null) throw clientOperationError('HostResultPublicationUnavailable');
        resultPublication = original;
        record.resultPublication = original;
        resultPublicationClose = original.close;
        if (typeof resultPublicationClose !== 'function') throw clientOperationError('HostResultPublicationCleanupPending');
        original.assertCurrent();
        assertInitialControlHostPreparation(originals);
        return original;
      });
      return resultPublicationFlight;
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
      if (valuesPublication !== undefined) {
        valuesPublication.authorityInScope();
        return;
      }
      if (resultPublication === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      resultPublication.assertCurrent();
    },
    beforeResultPublicationOperation(operation: string) {
      if (resultPublication !== undefined) return resultPublication.beforeOperation(operation);
      return preparation.assertResultPublicationCurrent();
    },
    openResultPublicationStore(root: string, storeAuthorityCid: string,
        control: Parameters<SelectedHostResult['openStore']>[1]) {
      if (resultPublication === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      if (originals === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      const {privateEvidenceKey} = readHostResultPublicationPreparation(originals);
      return resultPublication.openStore(localPublicationStoreOptions(root, storeAuthorityCid,
        privateEvidenceKey), control);
    },
    admitResultPublicationRun(prepared: object) {
      if (resultPublication === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      resultPublication.admitRun(prepared);
    },
    admitEffectResultPublicationRun(prepared: object) {
      if (valuesPublication !== undefined) {
        valuesPublication.authorityInScope();
        const {resultCount, maxRows, maxContractBytes} = readHostEffectResultPublicationRunRequirements(originals, prepared);
        if (!validOriginalResultPublicationExtent(resultCount, maxRows, maxContractBytes, 0)) {
          throw clientOperationError('HostResultPublicationUnsupported');
        }
        const bytes = BigInt(maxContractBytes);
        return {retainedBytes: bytes, workspaceBytes: bytes};
      }
      if (resultPublication === undefined || typeof resultPublication.admitEffectRun !== 'function') {
        throw clientOperationError('HostEffectResultPublicationUnavailable');
      }
      resultPublication.admitEffectRun(prepared);
    },
    assertContentRunCurrent(): undefined {
      assertInitialControlHostPreparation(originals);
      // This is the existing ordinary factory's actual Journal/Store, not
      // initial/preload provenance or another purpose's resource credit.
      ordinaryHostJournalInstallation(originals).assertCurrent();
      if (resultPublication === undefined) throw clientOperationError('HostResultPublicationUnavailable');
      resultPublication.assertContentCurrent!();
    },
    modelPublicationCapacity(prepared: object) {
      if (valuesPublication !== undefined) {
        valuesPublication.authorityInScope();
        const {resultCount, maxRows, maxContractBytes} = readHostResultPublicationRunRequirements(originals, prepared);
        if (!validOriginalResultPublicationExtent(resultCount, maxRows, maxContractBytes, 1)) {
          throw clientOperationError('HostResultPublicationUnsupported');
        }
        const bytes = BigInt(maxContractBytes);
        return {retainedBytes: bytes, workspaceBytes: bytes};
      }
      if (resultPublication === undefined || typeof resultPublication.modelPublicationCapacity !== 'function') {
        throw clientOperationError('HostResultPublicationUnavailable');
      }
      return resultPublication.modelPublicationCapacity(prepared);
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
    retainedEffectManagedPlan(runtime: PreparationRuntime, request: unknown, definition: EffectDefinition) {
      if (runtime !== moon) throw clientOperationError('ForeignInstalledEffectManagedRun');
      let selected: EffectPlanRun | undefined;
      for (const run of record.computeLiveRuns ?? []) {
        if (run.preparationKind !== 'effect-plan' || run.closed || run.runtime !== runtime ||
            runtime.clientRequestRelation(run.request, request) !== 1) continue;
        if (Object.hasOwn(run, 'failure')) throw run.failure;
        if (run.definitionOriginal?.definition === undefined ||
            runtime.strategyPublicationContractIdentity(run.definitionOriginal.definition) !== definition.identity ||
            selected !== undefined) throw clientOperationError('ForeignInstalledEffectManagedRun');
        selected = run;
      }
      if (selected === undefined) return undefined;
      const current = preparation.effectManagedPlanRun(runtime, selected.prepared, selected.request as object);
      if (current !== selected || selected.closed || !record.computeLiveRuns?.has(selected)) {
        throw clientOperationError('ForeignInstalledEffectManagedRun');
      }
      return current;
    },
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
    captureEffectRunExplanation(runtime: PreparationRuntime, facts: OrdinaryEffectExplanationArgs[2],
        readEvidence: Parameters<EffectDefinitionExplanation>[1], journal: OrdinaryEffectExplanationArgs[4],
        hasIntent: OrdinaryEffectExplanationArgs[5]) {
      const manager = sourceManaged ?? computeManaged;
      if (runtime !== moon || manager === undefined) throw clientOperationError('ForeignInstalledComputePreparation');
      if (typeof manager.captureEffectRunExplanation !== 'function') return undefined;
      (sourceManaged === undefined ? assertManagedComputeInstallationCurrent :
        assertSourceManagedInstallationCurrent)(manager, originals);
      return manager.captureEffectRunExplanation(facts.prepared,
        originalSourceManagedHostRequest(originals, facts.prepared), facts, readEvidence, journal, hasIntent);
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
        constructPlan: OrdinarySourceArgs<'prepareKeyedContentRun'>[4], contentPreparation: ContentPreparation) {
      const manager = sourceManaged;
      if (runtime !== moon || manager === undefined || typeof manager.prepareKeyedContentRun !== 'function' ||
          record.managedSourceProfile === undefined || typeof constructPlan !== 'function') {
        throw clientOperationError('InstalledContentRunPreparationUnavailable');
      }
      assertSourceManagedInstallationCurrent(manager, originals);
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
      const run: LocalPlanRun & ComputeRunRetention = {runtime, prepared, request, manager, contentGraph: graph, contentRecipe: recipe,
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
        const adopted = manager.prepareKeyedContentRun(prepared,
          originalSourceManagedHostRequest(originals, prepared), request, graph,
          (parent, input) => {
            // Complete C backing must precede the actual selected constructor.
            run.selectedKeyed = Reflect.apply(constructPlan, undefined, [parent, input]);
            return run.selectedKeyed;
          }, (parent, input, selected, originalGraph) => {
            run.contentCompilation = control.prepareCheckedClientRequestKeyedSerializationCompilation(
              parent, input, selected, originalGraph);
            return run.contentCompilation;
          }, contentPreparation);
        run.original = adopted.original; run.value = adopted.value; run.preparationFunded = true;
        checked(Reflect.apply(run.check!, runtime, [run.value, prepared, request]));
        assertSourceManagedInstallationCurrent(manager, originals);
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
                  const inventory = retainedManagedCaptureInventory(originals!, run, installedManagedRunContracts(originals!), component);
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
        run.sourceCapacities = undefined;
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
            invocation => prepareManagedComputeCapturePlan(originals!, run, invocation), constructInvocation, captureJournal);
        if (funded !== undefined) {
          run.original = funded.original;run.value = funded.value;run.preparationFunded = true;
          // Core now retains the same inventory through its original Plan.
          // Do not leave a second strong preparation graph on the Host record.
          run.sourceCapacities = undefined;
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
          // The Scope's census has acknowledged physical retirement. Cut its
          // raw compiler/definition/graph aliases before returning the original
          // typed preparation borrower and completing that same parent debit.
          if (run.preparationKind === 'model-plan' && !run.modelAliasesReleased) {
            // The original receiver must survive its own alias release. Spend
            // that managed retirement before returning a consumed parent borrow.
            Reflect.apply(run.releaseModelAliases!, modelOriginal, []);
            run.releaseModelSelection!(prepared);
            run.modelAliasesReleased = true;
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
    async prepareStandardAccount(principal: string,
        operatorAuthorization: StandardAccountOptions['operatorAuthorization'], rootCreation: StandardAccountOptions['rootCreation']) {
      assertInitialControlHostPreparation(originals);
      const journal = ordinaryHostJournalInstallation(originals);
      const ownership = journal.privateEvidenceInitializationOwnership();
      const accountConstruction = installedAccountConstruction(
        preparation.sourceInitializationServices(moon!, originalInstallation!.root!, principal));
      const prepared = await prepareOrdinaryLocalAccount({root: originalInstallation!.root!,
        principal, preparedOriginal: ownership, rootCreation, operatorAuthorization, accountConstruction});
      assertInitialControlHostPreparation(originals);
      return prepared;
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
