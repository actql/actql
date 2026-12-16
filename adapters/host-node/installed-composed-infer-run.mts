// Assemble checked Model components into the existing Local task driver.
// Local owns scheduling; the original Model journal owns each physical send.
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {runCapturedInternalStrategy} from './entry.mjs';
import {withLocalExecutionPauseHandler} from '../local-node/retained-store.mjs';
import {openNodeComposedInferProvider, startCompleteInferObservation,
  fundedInferCaptureInventoryCount, originalInferEvidenceCopyFunding} from './infer-operation.mjs';
import {openNodeInferCaptureCustody} from './infer-capture-custody.mjs';
import type {ModelEvidenceLimit} from './infer-capture-custody.mjs';
import {inferTaskPublicationPlan} from './local-values-plan.mjs';
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';
import {publishCompletedEffectFreeRun} from '../host-common/completed-run-publication.mjs';
import type {CompleteNodeValuesPublication} from './client-values-publication-installation.mjs';
import {projectInferEvidence} from './infer-evaluation-evidence.mjs';
import {acquiredEffectContinuation} from './acquired-effect-continuation.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {ledgerUsageHasPendingResources} from '../host-common/runtime-core.mjs';

import type {installNodeModelContinuation} from './installed-model-continuation.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';

type Awaitable<Value> = Value | PromiseLike<Value>;
type ProviderInput = Parameters<typeof openNodeComposedInferProvider>[0];
type Component = ReturnType<typeof openNodeComposedInferProvider>;
type Operation = NonNullable<ReturnType<Component['operation']>>;
type CaptureOwner = ReturnType<typeof openNodeInferCaptureCustody>;
type CaptureOptions = Parameters<typeof openNodeInferCaptureCustody>[0];
type Projection = Parameters<typeof projectInferEvidence>[0];
type SourceOptions = Parameters<typeof acquiredEffectContinuation>[0];
type Continuation = NonNullable<Awaited<ReturnType<typeof acquiredEffectContinuation>>>;
type Source = Parameters<Continuation['beforeRead']>[0];
type RestoredOriginal = ReturnType<Continuation['restore']>['captured'];
type RestoredCapture = Omit<RestoredOriginal, 'close'> & Readonly<{close(): Awaitable<void | false>}>;
type SourceAccess = Parameters<Continuation['accessFor']>[0];
type SavedSource = NonNullable<SourceOptions['restore']>['continuation'];
type Evidence = NonNullable<CaptureOptions['sourceEvidence']>[number];
type CommonControl = ReturnType<typeof runtimeCore>['publicationControl'];
type OriginalIssuance = ReturnType<CommonControl['bindIssuedClientInferInvocation']>;
type Issued = OriginalIssuance & Readonly<{
  observation: Readonly<{name: 'observation_set'}>;
  invocation: Readonly<{name: 'run_invocation'}>;
}>;
type Completion = Parameters<typeof publishCompletedEffectFreeRun>[0];
type Retention = Completion['results'][number]['retention'];
type PublicationInputs = Parameters<typeof inferTaskPublicationPlan<Retention, Issued>>[0];
type Publication = ReturnType<typeof inferTaskPublicationPlan<Retention, Issued>>;
type AdmittedPublication = Publication & Readonly<{
  plan: Publication['plan'] & Omit<Completion, 'execution' | 'store' | 'control' | 'signal'>;
}>;
type Plan = PublicationInputs['admitted'] & Readonly<{requestIdentity: unknown}>;
type Store = Completion['store'] & Parameters<typeof preparePrivatePublicationHolding>[0] & ModelEvidenceLimit;
type Execution = Awaited<ReturnType<typeof runCapturedInternalStrategy>>;
type ExecutionOwner = Omit<Execution, 'close'> & Readonly<{close(): Awaitable<void | false> | undefined}>;
type PreflightCleanup = Parameters<NonNullable<NonNullable<
  Parameters<typeof runCapturedInternalStrategy>[4]>['retainPreflightCleanup']>>[0];
type ContinuationOpen = Parameters<Awaited<ReturnType<typeof installNodeModelContinuation>>['open']>[0];
type Selection = ProviderInput['selected'] & Projection['selected'] &
  Pick<ContinuationOpen['selected'], 'providerBinding'> & Readonly<{localMock?: boolean}>;
type Selected = Readonly<{components: readonly Selection[]; restoredRun?: unknown}>;
type Capture = Omit<Parameters<Continuation['captured']>[1], 'capture'> & Readonly<{
  capture: Readonly<{source(): unknown; retainTask(dag: unknown, task: number): unknown}>;
  occurrence?: Source['occurrence'];
}>;
type CapturedSource = Source & Readonly<{
  access?: SourceAccess; captured: Capture; sourceEvidence: Evidence; sourceEvidenceWire: string;
}>;
type Acquired = Partial<Omit<CapturedSource, 'sourceEvidence'>> & Readonly<{
  sources?: readonly CapturedSource[]; ledger?: unknown; sourceAccess?: SourceAccess;
  sourceEvidence?: Evidence | readonly Evidence[];
  captureStartedAt?: string; captureCompletedAt?: string;
}>;
type Coordinate = readonly [stage: number, input: number, task: number];
type PrepareRetainedCapture = (prepared: unknown, occurrence: Source['occurrence'],
  selectedSource: unknown) => unknown;
type Original = NonNullable<ProviderInput['originalPreparation']> & Readonly<{
  components?: readonly Original[]; selection?: Selection | Selected; component?: Component;
  scope?: unknown; preparationHolder?: unknown; sourceCoordinates?: readonly Coordinate[];
  retain(): void; retire(): Awaitable<boolean>;
  retainOperation?(operation: Operation): void; assertRuntimeCurrent?(): void;
  openCapturedHost?(captures: readonly Capture[], providers?: readonly unknown[]): object | undefined;
  openSourceFreeHost?(registry: unknown, values: string, fragment: string, ordered: string,
    providers: readonly unknown[]): object | undefined;
  prepareSource?(occurrence: Source['occurrence'], prepare: (selectedSource: unknown) => unknown):
    Source['preparedSource'];
  sourceLedger?(): unknown;
  setupUsageIsolated?(run: unknown): boolean;
}>;
type Address = Readonly<{scopeCid: string; taskIndex: number}>;
type RecordOriginal = ReturnType<Awaited<ReturnType<typeof installNodeModelContinuation>>['discover']>[number];
type RestoredInput = NonNullable<ProviderInput['restoredInput']>;
type SavedToken = Awaited<ReturnType<Awaited<ReturnType<typeof installNodeModelContinuation>>['prime']>>;
type ModelToken = SavedToken & RestoredInput['token'] & Readonly<{
  snapshot: RestoredInput['snapshot'] & Readonly<{sourceContinuation?: SavedSource}>;
}>;
type OpenModel = Pick<ContinuationOpen, 'selectModelJournal'> & Readonly<{
  operation: Operation; preparedCallSet: NonNullable<ReturnType<Operation['preparedCallSet']>>; plan: Plan;
  selected: Selection & Pick<ContinuationOpen['selected'], 'observeAccount'>; principalId: string;
  declaredResults: readonly string[]; submission: unknown; signal: AbortSignal;
  originalPreparation?: ContinuationOpen['originalPreparation']; retainEvidenceCopy: Projection['retainCopy'];
  existing?: RecordOriginal; inputToken?: ModelToken; claim?: ContinuationOpen['claim']; sourceContinuation?: SavedSource;
}>;
type Evaluation = NonNullable<Projection['continuation']>;
type CaptureJournal = Parameters<CaptureOwner['configureModelJournal']>[0];
type ModelEntry = NonNullable<ReturnType<Evaluation['entry']>> &
  NonNullable<ReturnType<CaptureJournal['entry']>>;
type ModelContinuation = Omit<Evaluation, 'entry'> & Omit<CaptureJournal, 'entry'> & Readonly<{
    entry(slot: number): ModelEntry | undefined; hasResponseReconciliation: boolean;
    authorize(): Awaitable<Readonly<{status: 'dispatch'} | {
      status: 'waiting_checkpoint'; checkpoint: Readonly<{checkpointCid: string}> | undefined;
    }>>;
    close(): Awaitable<boolean | void>; cleanup(): Awaitable<boolean | void>; cleanupPending(): boolean;
  }>;
type ModelController = Readonly<{
  discover(runId: string, selected?: ContinuationOpen['selectModelJournal'], resumed?: RecordOriginal): readonly RecordOriginal[];
  prime(record: RecordOriginal): Awaitable<SavedToken>; release(token: SavedToken): void;
  state(original: Address): Readonly<{slots: ReturnType<NonNullable<RestoredInput['sendSlots']>>}>;
  savedScope(plan: Plan, prepared: unknown, selected: Selection, token: ModelToken): unknown;
  open(input: OpenModel): Awaitable<ModelContinuation>;
  unresolved(runId: string, selected?: ContinuationOpen['selectModelJournal']): boolean;
}>;
type Child = {
  selection: Selection; originalPreparation: Original | undefined; record?: RecordOriginal;
  token?: ModelToken; restoredInput?: RestoredInput; component?: Component; operation?: Operation;
  capture?: CaptureOwner; completed?: boolean; copy?: Parameters<Projection['retainCopy']>[0];
  continuation?: ModelContinuation; captureReleased?: boolean; captureCloseAttempted?: boolean;
  continuationReleased?: boolean; continuationCloseAttempted?: boolean;
};
type Control = NonNullable<ProviderInput['control']> & CaptureOptions['control'] & Projection['control'] &
  SourceOptions['acquired']['control'] & PublicationInputs['control'] & Completion['control'] &
  Pick<CommonControl, 'checkedClientInferOriginalReadScopeLive' | 'modelPrivateHoldingCid' | 'admitRunEvidence'> &
  Readonly<{admitComposedInferSources(occurrence: unknown, captures: readonly Capture[],
    evidence: readonly unknown[], authorityScopeCid: string, started: string, completed: string): unknown}>;
type Moon = ProviderInput['moon'] & CaptureOptions['moon'] & Projection['moon'] & SourceOptions['moon'] &
  PublicationInputs['moon'] & Parameters<typeof startCompleteInferObservation>[0]['moon'] & Readonly<{
    clientProgramAcquisitionCount(prepared: unknown): number;
    clientProgramInferPlanBoundary(graph: unknown): unknown;
    clientProgramPrepareComposedInferSegments(prepared: unknown, occurrence: unknown, registry: unknown,
      values: string, fragment: string, ordered: string): unknown;
    clientProgramOpenMultiCapturedComposedInferHost(prepared: unknown, sources: readonly unknown[],
      ledger: unknown, registry: unknown, values: string, fragment: string, ordered: string,
      providers: readonly unknown[]): object | undefined;
    clientProgramOpenCapturedComposedInferHost(prepared: unknown, source: unknown, registry: unknown,
      values: string, fragment: string, ordered: string, providers: readonly unknown[]): object | undefined;
    clientProgramPreparationBorrowUsageIsolated?(holder: unknown, run: unknown): boolean;
    clientProgramResultName(prepared: unknown, index: number): string;
    clientProgramAdvanceInferObservationIssuance(issuance: unknown, slots: number): unknown;
    clientProgramCancelInferObservationIssuance(issuance: unknown): boolean;
    clientProgramCleanupInferObservationIssuance(issuance: unknown): unknown;
    strategyHostStop(setup: object): unknown; strategyHostCloseOutputs(setup: object): unknown;
    strategyHostRun(setup: object): unknown; strategyHostUsage(setup: object): object;
  }>;
type Options = Pick<ContinuationOpen, 'selectModelJournal'> & Readonly<{
  moon: Moon; control: Control; preparedProgram: unknown; plan: Plan; selected: Selected;
  store: Store | ModelEvidenceLimit; principalId: string; signal: AbortSignal; acquiredInfer?: Acquired; replay?: boolean;
  retainExecution(owner: Readonly<{close(): Promise<boolean>; cleanup(): Promise<boolean>; cleanupPending(): boolean}>): void;
  beginPhysicalWork(): void; submission?: unknown; existingModel?: RecordOriginal; modelClaim?: ContinuationOpen['claim'];
  assertCurrent?(): void; modelController?: ModelController; inferEvidence?: Projection['configuration'];
  checkpoints?: SourceOptions['checkpoints'];
  sourceCaptures?: SourceOptions['sourceCaptures'];
  prepareAcquisition?(prepared: unknown): Awaitable<Source['preparedSource']>;
  prepareRetainedCaptureAcquisition?: PrepareRetainedCapture;
  sourceAccessFor?(prepared: Source['preparedSource']): SourceAccess;
  sourceAdapterFor?(prepared: Source['preparedSource']): Source['adapter'] | undefined;
  namespaceId: string; authorityScopeCid: string; storeAuthorityCid: string; now(): string;
  faultInjection?: NonNullable<CaptureOptions['faultInjection']> &
    ((operation: 'infer_execution_advanced' | 'infer_capture_committed', input: Readonly<Record<string, never>>) => Awaitable<unknown>);
  registry: unknown; values: string; fragment: string; ordered: string;
  computeConfigurations: Readonly<Record<string, unknown>> & Readonly<{local?: object}>;
  originalPreparation?: Original; managedPublication?: PublicationInputs['managedPublication'];
  acceptedRetention?: PublicationInputs['acceptedRetention'];
  restoredRetention?: PublicationInputs['restoredRetention'];
  completeModelPublication?: CompleteNodeValuesPublication;
}>;

export async function runInstalledComposedInfers({moon, control, preparedProgram, plan, selected,
  store, principalId, signal, retainExecution, acquiredInfer, replay, beginPhysicalWork,
  submission, existingModel, modelClaim, selectModelJournal, assertCurrent = () => {},
  modelController, inferEvidence, checkpoints, sourceCaptures = checkpoints,
  prepareAcquisition, prepareRetainedCaptureAcquisition, sourceAccessFor, sourceAdapterFor, namespaceId, authorityScopeCid,
  storeAuthorityCid, now, faultInjection, registry, values, fragment, ordered, computeConfigurations,
  originalPreparation, managedPublication, acceptedRetention, restoredRetention, completeModelPublication}: Options) {
  if (modelController === undefined) {
    throw new Error('InstalledComposedInferInputUnavailable');
  }
  const runId = (JSON.parse(plan.runDefinition.wire) as {run_id: string}).run_id;
  const records = modelController.discover(runId, selectModelJournal, existingModel);
  if (replay && records.length === 0 || existingModel !== undefined &&
      !records.some(record => record.inventory.scopeCid === existingModel.inventory.scopeCid)) {
    throw new Error('InstalledComposedInferOriginalInventoryMissing');
  }
  const restoredSourceCount = selected.restoredRun === undefined ? undefined
    : moon.clientProgramAcquisitionCount(preparedProgram);
  const multiple = restoredSourceCount === undefined ? acquiredInfer?.sources?.length === 2
    : restoredSourceCount === 2;
  const originalComponents = originalPreparation?.components;
  const completeOriginal = Array.isArray(originalComponents) && originalComponents.length === selected.components.length &&
    originalComponents.every((original, index) => original.selection === selected.components[index]);
  const sourceFree = originalPreparation !== undefined && acquiredInfer === undefined &&
    (completeOriginal || selected.components.length === 1 &&
      (selected.components[0].localMock === true || originalPreparation.selection === selected.components[0])) &&
    typeof originalPreparation.openSourceFreeHost === 'function' &&
    moon.clientProgramAcquisitionCount(preparedProgram) === 0;
  if (records.length === 0 && acquiredInfer?.captured === undefined && !multiple && !sourceFree) {
    throw new Error('InstalledComposedInferInputUnavailable');
  }
  const children: Child[] = selected.components.map((selection, index) => ({selection,
    originalPreparation: completeOriginal ? originalComponents[index] : originalPreparation}));
  const installedCaptured = originalPreparation !== undefined &&
    typeof originalPreparation.openCapturedHost === 'function';
  const installedSourceFree = sourceFree && (completeOriginal || selected.components[0].localMock !== true);
  // A restored Scope has no fresh installed component module. Its original
  // cold read enters the same Local provider through restoreRead below.
  const installedComponent = (installedCaptured || installedSourceFree) && selected.restoredRun === undefined;
  if (installedComponent && (completeOriginal
      ? originalComponents.some(original => typeof original.component?.bindOriginal !== 'function')
      : children.length !== 1 || originalPreparation!.selection !== children[0].selection ||
        typeof originalPreparation!.component?.bindOriginal !== 'function')) {
    throw new TypeError('InvalidInstalledRequestModelPreparation');
  }
  let execution: ExecutionOwner | undefined;
  let pendingSetup: object | undefined;
  let issuance: ReturnType<typeof startCompleteInferObservation> | undefined;
  let publication: AdmittedPublication | undefined;
  let retainCompletionEvidence: (() => Promise<unknown>) | undefined;
  let sourceContinuation: Continuation | undefined;
  let restoredSource: RestoredCapture | RestoredCapture[] | undefined;
  let preflightCleanup: PreflightCleanup | undefined;
  let issuanceComplete = false, closeAttempted = false, released = false;
  let publicationOwner: Operation | undefined;
  function retainCompleted(child: Child) {
    if (originalPreparation === undefined) {
      throw new Error('InstalledComposedInferOriginalObservationUnavailable');
    }
    // The first actual completed original retains this Run's complete
    // publication envelope. Later captures reuse that same operation/borrow;
    // completion order never changes the compiler's ordered owner inventory.
    if (completeOriginal) publicationOwner ??= child.operation;
    if (!child.capture!.retainCompleted(completeOriginal ? publicationOwner : child.operation)) return false;
    if (issuanceComplete) return true;
    if (!children.includes(child)) {
      throw new Error('InstalledComposedInferOriginalObservationUnavailable');
    }
    child.completed = true;
    // Each earlier original capture/output and publication borrow stays live.
    // Seal the complete compiler inventory at the LAST original completion,
    // before Local can transfer that component's completed output ownership.
    if (children.some(original => original.completed !== true)) return true;
    let calls = 0;
    let allFunded = true;
    for (const original of children) {
      const count = original.capture!.completedCallCount()!;
      allFunded &&= fundedInferCaptureInventoryCount(original.capture!.completedInventoryReceipt?.(), original.operation) === count;
      if (!Number.isSafeInteger(count) || count < 0 || count > 2147483645 - calls ||
          (!allFunded && count > 128 - calls)) {
        throw new Error('InstalledComposedInferOriginalObservationUnavailable');
      }
      calls += count;
    }
    // Seal this Model's actual observation while its original input tokens
    // still precede Local's legitimate completed-output ownership transfer.
    // Store persistence and public Result publication still follow the DAG.
    issuance ??= startCompleteInferObservation({moon, operations: children.map(original => original.operation!),
      maxSlots: calls, maxWireBytes: 16384, maxWork: calls + 2});
    for (let step = 0; step < calls + 2 && !issuanceComplete; step++) {
      issuanceComplete = runtimeField(checked(moon.clientProgramAdvanceInferObservationIssuance(issuance, 1)), 0) as boolean;
    }
    if (!issuanceComplete) throw new Error('InstalledComposedInferOriginalObservationUnavailable');
    return true;
  }
  async function cleanup() {
    if (released) return true;
    if (preflightCleanup !== undefined) {
      if (preflightCleanup.status()?.pending === true) await preflightCleanup.retry();
      if (preflightCleanup.status()?.pending !== false) return false;
      preflightCleanup = undefined;
    }
    // Installation can fail before the asynchronous driver returns an owner.
    // Retain that exact setup until its stopped outputs and reservations close.
    if (pendingSetup !== undefined) {
      moon.strategyHostStop(pendingSetup);
      moon.strategyHostCloseOutputs(pendingSetup);
      // The same parent can still own the original Model Scope/bootstrap.
      // Drain its real children below before testing whole-parent quiescence;
      // otherwise this setup would wait on cleanup it itself prevents.
    }
    // Copies must finish their handoff before original capture custody ends.
    for (const child of children) {
      if (child.copy !== undefined) {
        if (!await child.copy.cleanup() || child.copy.cleanupPending()) return false;
        child.copy = undefined;
      }
    }
    if (retainCompletionEvidence !== undefined) {
      await retainCompletionEvidence(); retainCompletionEvidence = undefined;
    }
    if (publication !== undefined) {
      moon.clientProgramReleaseInferInvocationBinding(publication.binding);
      publication = undefined;
    }
    if (issuance !== undefined) {
      if (moon.clientProgramCancelInferObservationIssuance(issuance)) {
        checked(moon.clientProgramAdvanceInferObservationIssuance(issuance, 1));
      }
      if (!checked(moon.clientProgramCleanupInferObservationIssuance(issuance))) return false;
      issuance = undefined;
    }
    let pending = false;
    if (completeOriginal && publicationOwner !== undefined) {
      // Stop is only a request. Every actual capture must finish its accepted
      // Store work and sever publication aliases BEFORE this one borrow ends.
      // Otherwise retiring its owner first would unback a sibling's metadata.
      for (const child of children) {
        if (child.operation !== undefined && !child.operation.physicalStopped()) await child.operation.stop();
      }
      for (const child of children) {
        if (child.capture !== undefined && !await child.capture!.custody.retirePublication()) pending = true;
      }
      if (pending || !publicationOwner.releaseOriginalPublicationCapacity()) return false;
      publicationOwner = undefined;
    }
    for (const child of children) {
      const physical = child.capture?.custody ?? child.operation;
      if (physical !== undefined && !child.captureReleased) {
        if (child.operation?.publicationCapacityPending?.()) {
          // Real publication child/alias retirement precedes release of this
          // exact borrow. Parent Model cleanup is pinned until both settle.
          if (!await child.capture!.custody.retirePublication() ||
              !child.operation.releaseOriginalPublicationCapacity()) {
            pending = true;
            continue;
          }
        }
        const retry = child.captureCloseAttempted === true;
        child.captureCloseAttempted = true;
        const result = await (retry ? physical.cleanup() : physical.close());
        child.captureReleased = result !== false && !physical.cleanupPending();
        pending ||= !child.captureReleased;
      }
      if (child.continuation !== undefined && !child.continuationReleased) {
        const retry = child.continuationCloseAttempted === true;
        child.continuationCloseAttempted = true;
        const result = await (retry ? child.continuation.cleanup() : child.continuation.close());
        child.continuationReleased = result !== false && !child.continuation.cleanupPending();
        pending ||= !child.continuationReleased;
      }
      if (child.continuation === undefined && child.token !== undefined &&
          (child.operation === undefined || child.captureReleased)) {
        modelController!.release(child.token);
        child.token = undefined;
      }
    }
    if (pending) return false;
    if (execution !== undefined) {
      if (!closeAttempted) {
        // The driver may retain its first rejected close Promise. Recovery uses
        // its cleanup handle rather than calling that close a second time.
        closeAttempted = true;
        if (await execution.close() === false) return false;
      }
      if (await execution.cleanup() === false || execution.cleanupPending()) return false;
    }
    if (restoredSource !== undefined) {
      if (Array.isArray(restoredSource)) {
        // Each successful restoration is retained before the next Source can
        // fail. A pending/failed close keeps that same original for retry.
        while (restoredSource.length !== 0) {
          if (await restoredSource[0].close() === false) return false;
          restoredSource.shift();
        }
      } else if (await restoredSource.close() === false) return false;
      restoredSource = undefined;
    }
    if (sourceContinuation !== undefined) {await sourceContinuation.close(); sourceContinuation = undefined;}
    if (originalPreparation !== undefined && await originalPreparation.retire() !== true) return false;
    if (pendingSetup !== undefined) {
      if (ledgerUsageHasPendingResources(moon.strategyHostUsage(pendingSetup)) &&
          !(originalPreparation?.preparationHolder !== undefined &&
            typeof moon.clientProgramPreparationBorrowUsageIsolated === 'function' &&
            moon.clientProgramPreparationBorrowUsageIsolated(originalPreparation.preparationHolder,
              moon.strategyHostRun(pendingSetup)) === true) &&
          !(selected.restoredRun !== undefined && typeof originalPreparation?.setupUsageIsolated === 'function' &&
            originalPreparation.setupUsageIsolated(moon.strategyHostRun(pendingSetup)) === true)) return false;
      pendingSetup = undefined;
    }
    released = true;
    return true;
  }
  retainExecution(Object.freeze({close: cleanup, cleanup, cleanupPending: () => !released}));
  if (originalPreparation !== undefined) originalPreparation.retain();
  const declaredResults = Array.from({length: moon.clientProgramResultCount(preparedProgram)},
    (_, index) => moon.clientProgramResultName(preparedProgram, index));
  const matched = new Set();
  for (const child of children) {
    const task = runtimeField(moon.clientProgramInferPlanBoundary(child.selection.graph), 0);
    const candidates = records.filter(record => record.inventory.taskIndex === task);
    if (candidates.length > 1) throw new Error('ModelResumeScopeAmbiguous');
    if (candidates.length === 0) continue;
    child.record = candidates[0];
    matched.add(child.record.inventory.scopeCid);
    child.token = await modelController.prime(child.record) as ModelToken;
    assertCurrent();
    child.restoredInput = {token: child.token, snapshot: child.token.snapshot,
      ...(child.record.restored === undefined
        ? {sendSlots: () => modelController.state(child.record!.inventory).slots}
        : {sendMask: child.record.restored.sendMask}),
      savedScope: modelController.savedScope(plan, preparedProgram, child.selection, child.token)};
  }
  if (matched.size !== records.length) throw new Error('ModelResumeForeignInventory');
  let input = acquiredInfer;
  const historical = children.find(child => child.token !== undefined);
  if (restoredSourceCount !== undefined && !sourceFree) {
    const coordinates = originalPreparation?.sourceCoordinates;
    if ((restoredSourceCount !== 1 && restoredSourceCount !== 2) || acquiredInfer !== undefined ||
        !Array.isArray(coordinates) || coordinates.length !== restoredSourceCount ||
        coordinates.some(value => !Array.isArray(value) || value.length !== 3 ||
          value.some(part => !Number.isSafeInteger(part) || part < 0)) ||
        new Set(coordinates.map(value => value[2])).size !== restoredSourceCount ||
        historical === undefined || sourceCaptures === undefined ||
        typeof prepareRetainedCaptureAcquisition !== 'function' || typeof originalPreparation!.prepareSource !== 'function' ||
        typeof sourceAccessFor !== 'function' || typeof sourceAdapterFor !== 'function' ||
        typeof originalPreparation!.sourceLedger !== 'function') {
      throw new Error('ModelSourceClosureCustodyUnavailable');
    }
    const occurrences = coordinates.map(([stage, input, task]) => Object.freeze({stage, input, task}));
    const saved = historical.token!.snapshot.sourceContinuation;
    if (saved === undefined) throw new Error('ModelSourceClosureCustodyUnavailable');
    for (const child of children) {
      if (child.token !== undefined && canonicalJson(child.token.snapshot.sourceContinuation) !== canonicalJson(saved)) {
        throw new Error('ModelSourceClosureMismatch');
      }
    }
    sourceContinuation = await acquiredEffectContinuation({checkpoints, sourceCaptures, moon,
      acquired: {kind: 'infer', prepared: preparedProgram, requestIdentity: plan.requestIdentity, runDefinition: plan.runDefinition, control},
      submission, declaredResults, principalId, unitId: 'composed-source-input', signal,
      currentRun: () => {try {assertCurrent(); return !signal.aborted;} catch {return false;}},
      restore: {view: {kind: 'model_invocation', prepareAttemptId: null, runId,
        runDefinitionCid: plan.runDefinition.identity}, continuation: saved}});
    const originals: Source[] = [];
    for (const occurrence of occurrences) {
      // The same restored Request funds only metadata for its retained Source.
      // The ordinary preparation entry requires a fresh ManagedRun; it cannot
      // stand in for this recovery parent or authorize another acquisition.
      const preparedSource = originalPreparation!.prepareSource!(occurrence, selectedSource =>
        prepareRetainedCaptureAcquisition(preparedProgram, occurrence, selectedSource));
      assertCurrent();
      const adapter = sourceAdapterFor(preparedSource);
      if (adapter === undefined) throw new Error('InstalledComposedInferSourceOwnerUnavailable');
      sourceContinuation!.accessFor(sourceAccessFor!(preparedSource), occurrence);
      originals.push({occurrence, preparedSource, adapter});
    }
    await sourceContinuation!.prepared(originals);
    assertCurrent();
    // All captures borrow this SAME recovery parent, not one Ledger per
    // Source. The continuation checks every retained scope/binding first.
    const ledger = originalPreparation!.sourceLedger!();
    assertCurrent();
    const sources = [];
    restoredSource = [];
    for (const source of originals) {
      const retained = await sourceContinuation!.beforeRead(source);
      assertCurrent();
      if (retained.retained === undefined) throw new Error('ModelSourceClosureCustodyUnavailable');
      const restored = sourceContinuation!.restore(source, retained.retained, ledger);
      restoredSource.push(restored.captured);
      const sourceEvidence = control.admitRunEvidence('source_evidence', restored.sourceEvidenceWire,
        {maxWireBytes: 100000, maxNodes: 10000, maxDepth: 100});
      sources.push({...source, ...restored, sourceEvidence});
    }
    input = multiple ? {sources, ledger, sourceEvidence: sources.map(source => source.sourceEvidence),
      ...sourceContinuation!.times()} : {...sources[0], ledger, ...sourceContinuation!.times()};
  } else if (multiple && sourceCaptures !== undefined) {
    // Retain both original approved request/response prefixes. A last ticket,
    // matching array or a single Source's closure cannot stand in for them.
    if (historical !== undefined) throw new Error('ModelMultiSourceClosureCustodyUnavailable');
    sourceContinuation = await acquiredEffectContinuation({checkpoints, sourceCaptures, moon,
      acquired: {kind: 'infer', prepared: preparedProgram, requestIdentity: plan.requestIdentity, runDefinition: plan.runDefinition, control},
      submission, declaredResults, principalId, unitId: 'composed-source-input', signal,
      currentRun: () => {try {assertCurrent(); return !signal.aborted;} catch {return false;}}});
    const originals = input!.sources!.map(source => ({occurrence: source.occurrence,
      preparedSource: source.preparedSource, adapter: source.adapter}));
    for (const source of input!.sources!) sourceContinuation!.accessFor(source.access!, source.occurrence);
    await sourceContinuation!.prepared(originals);
    for (const [index, source] of input!.sources!.entries()) {
      await sourceContinuation!.captured(originals[index], source.captured, source.sourceEvidenceWire,
        input!.captureStartedAt!, input!.captureCompletedAt!);
    }
  } else if (!sourceFree && sourceCaptures !== undefined &&
      (input?.preparedSource !== undefined || prepareAcquisition !== undefined)) {
    const coordinates = originalPreparation?.sourceCoordinates?.[0];
    const occurrence = coordinates === undefined ? {stage: 0, input: 0, task: 0}
      : Object.freeze({stage: coordinates[0], input: coordinates[1], task: coordinates[2]});
    const preparedSource = input?.preparedSource ?? await prepareAcquisition!(preparedProgram);
    assertCurrent();
    const saved = historical?.token!.snapshot.sourceContinuation;
    if (historical !== undefined && saved === undefined) throw new Error('ModelSourceClosureCustodyUnavailable');
    for (const child of children) {
      if (child.token !== undefined && canonicalJson(child.token.snapshot.sourceContinuation) !== canonicalJson(saved)) {
        throw new Error('ModelSourceClosureMismatch');
      }
    }
    sourceContinuation = await acquiredEffectContinuation({checkpoints, sourceCaptures, moon,
      acquired: {kind: 'infer', prepared: preparedProgram, requestIdentity: plan.requestIdentity, runDefinition: plan.runDefinition, control},
      submission, declaredResults, principalId, unitId: 'composed-source-input', signal,
      currentRun: () => {try {assertCurrent(); return !signal.aborted;} catch {return false;}},
      ...(saved === undefined ? {} : {restore: {
        view: {kind: 'model_invocation', prepareAttemptId: null, runId,
          runDefinitionCid: plan.runDefinition.identity}, continuation: saved}})});
    // Preparation is an authorization check, never an upstream acquisition.
    // The selected adapter's access owner revalidates retained consumption.
    const access = input?.sourceAccess ?? sourceAccessFor!(preparedSource);
    sourceContinuation!.accessFor(access, occurrence);
    // Retain the actual installed owner with this original preparation. A
    // retained capture uses its captured adapter; restored preparation selects
    // the current installed owner, whose continuation binding is checked below.
    const adapter = input?.adapter ?? sourceAdapterFor?.(preparedSource);
    if (adapter === undefined) throw new Error('InstalledComposedInferSourceOwnerUnavailable');
    const source = {occurrence, preparedSource, adapter};
    await sourceContinuation!.prepared([source]);
    if (historical === undefined) {
      await sourceContinuation!.captured(source, input!.captured!, input!.sourceEvidenceWire!,
        input!.captureStartedAt!, input!.captureCompletedAt!);
    } else {
      const retained = await sourceContinuation!.beforeRead(source);
      assertCurrent();
      if (retained.retained === undefined) throw new Error('ModelSourceClosureCustodyUnavailable');
      const restored = sourceContinuation!.restore(source, retained.retained,
        originalPreparation === undefined ? undefined : originalPreparation.sourceLedger!());
      restoredSource = restored.captured;
      input = {...restored, ...sourceContinuation!.times(),
        sourceEvidence: control.admitRunEvidence('source_evidence', restored.sourceEvidenceWire,
          {maxWireBytes: 100000, maxNodes: 10000, maxDepth: 100})};
    }
  } else if (!sourceFree && historical !== undefined) throw new Error('ModelSourceClosureCustodyUnavailable');
  const {captured, captureStartedAt, captureCompletedAt} = input ?? {};
  const captures = sourceFree ? [] : multiple ? input!.sources!.map(source => source.captured) : [captured!];
  const sourceEvidence = (sourceFree ? [] : multiple ? input!.sourceEvidence : [input!.sourceEvidence]) as readonly Evidence[];
  for (const [index, child] of children.entries()) {
    const childOriginal = child.originalPreparation;
    const sources = child.restoredInput === undefined && !sourceFree ? control.admitComposedInferSources(
      child.selection.occurrence, captures, sourceEvidence, authorityScopeCid,
      captureStartedAt!, captureCompletedAt!) : undefined;
    const context: ProviderInput = {moon, selected: child.selection, sources,
      control, plan, principalId, now, signal, durableCalls: true, restoredInput: child.restoredInput,
      originalPreparation: childOriginal, assertRuntimeCurrent: childOriginal?.assertRuntimeCurrent,
      prepareInputSegments: selected.restoredRun === undefined || child.selection.computePrefix !== undefined
        ? undefined : () => {
          assertCurrent();
          childOriginal!.assertRuntimeCurrent!();
          const segments = checked(moon.clientProgramPrepareComposedInferSegments(
            preparedProgram, child.selection.occurrence, registry, values, fragment, ordered));
          childOriginal!.assertRuntimeCurrent!();
          assertCurrent();
          return segments;
        },
      retainOperation(operation) {
        child.operation = operation;
        childOriginal?.retainOperation?.(operation);
        child.capture = openNodeInferCaptureCustody({moon, control, operation, plan, store,
          storeAuthorityCid, sourceEvidence, faultInjection, durableCalls: true, captureOnly: true});
      }, retainCompleted: () => retainCompleted(child)};
    if (installedComponent) {
      child.component = childOriginal!.component!;
      child.component.bindOriginal!(context);
    } else child.component = openNodeComposedInferProvider(context);
  }
  const setup = installedCaptured ? originalPreparation!.openCapturedHost!(captures,
    selected.restoredRun === undefined ? undefined : children.map(child => child.component!.provider))
    : sourceFree ? originalPreparation!.openSourceFreeHost!(registry, values, fragment, ordered,
    children.map(child => child.component!.provider)) : multiple ? moon.clientProgramOpenMultiCapturedComposedInferHost(preparedProgram,
    captures.map(value => value.capture.source()), input!.ledger, registry, values, fragment, ordered,
    children.map(child => child.component!.provider)) : moon.clientProgramOpenCapturedComposedInferHost(preparedProgram,
    captured!.capture.source(), registry, values, fragment, ordered,
    children.map(child => child.component!.provider));
  if (setup === undefined) throw new Error('InstalledComposedInferHostUnavailable');
  pendingSetup = setup;
  if (multiple || installedCaptured) {
    const dag = moon.strategyHostRun(setup);
    for (const [task, original] of captures.entries()) {
      original.capture.retainTask(dag, restoredSourceCount === undefined ? task : original.occurrence!.task);
    }
  }
  // The existing single-Source dispatch owner retains this capture until
  // all Compute custody has settled. It is not a multi-capture ledger lease.
  const local = withLocalExecutionPauseHandler(computeConfigurations.local, async boundary => {
    const child = children.find(value => runtimeField(moon.clientProgramInferPlanBoundary(value.selection.graph), 0) === boundary.task);
    if (child?.operation === undefined || child.capture === undefined) throw new Error('ModelPauseOwnerMissing');
    if (boundary.status === 'await_io') {
      if (typeof child.operation.waitForIo !== 'function') throw new Error('InferIoNotificationUnavailable');
      await child.operation.waitForIo();
      assertCurrent();
      return {action: 'resume'};
    }
    if (boundary.status === 'settling') {
      const settlement = child.operation.pendingSettlement();
      const slot = child.operation.settlementSlot(settlement);
      const entry = child.continuation?.entry(slot!);
      if (entry === undefined || slot !== boundary.slot) throw new Error('ModelPauseSettlementMismatch');
      await child.capture.persistSettlement(settlement, entry);
      // This original async pause owns the durable response before Local can
      // resume it. Never await a Host callback inside synchronous completion.
      await faultInjection?.('infer_execution_advanced', {});
      assertCurrent();
      return {action: 'resume'};
    }
    if (boundary.status !== 'waiting') throw new Error('InvalidModelPause');
    if (child.continuation === undefined) {
      const preparedCallSet = child.operation.preparedCallSet();
      if (preparedCallSet === undefined) throw new Error('ModelPausePreparedOwnerMissing');
      child.continuation = await modelController.open({operation: child.operation, preparedCallSet,
        plan, selected: child.selection as Selection & Pick<ContinuationOpen['selected'], 'observeAccount'>, principalId, declaredResults, submission, signal,
        originalPreparation: child.originalPreparation as (Original & ContinuationOpen['originalPreparation']) | undefined,
        retainEvidenceCopy(copy) {
          if (child.copy?.cleanupPending()) throw new Error('InferEvidenceCopyAlreadyRetained');
          child.copy = copy;
        },
        existing: child.record, inputToken: child.token,
        ...(selectModelJournal === undefined ? {} : {selectModelJournal}),
        ...(child.record?.inventory.scopeCid === existingModel?.inventory.scopeCid ? {claim: modelClaim} : {}),
        ...(sourceContinuation === undefined ? {} : {sourceContinuation: await sourceContinuation.retainAll()})});
      child.capture.configureModelJournal({observe: child.continuation.observe, entry: child.continuation.entry,
        runEvidence: child.continuation.runEvidence,
        persistOriginalSettlement: child.continuation.persistOriginalSettlement,
        retainStoppedModelEvidence: child.continuation.retainStoppedModelEvidence, restored: child.continuation.restored});
      // Restore saved/unknown slots through Core before considering new send
      // permission. The Local component pauses again for any unsent work.
      if (child.record !== undefined && !child.continuation.hasResponseReconciliation) return {action: 'resume'};
    }
    const decision = await child.continuation.authorize();
    if (decision.status === 'dispatch') return {action: 'resume'};
    if (decision.status !== 'waiting_checkpoint') throw new Error('InvalidModelPauseDecision');
    // Local retains its task's physical cleanup handle. Feeding the parent
    // driver's cleanup back into that handle creates recursive reclamation.
    // The installed Run retains the separate capture/continuation custody.
    return {action: 'waiting_checkpoint', checkpoint: decision.checkpoint};
  });
  beginPhysicalWork();
  // This driver computes intermediate Model output. The SAME complete original
  // observation and invocation are published below by the final Run owner.
  execution = await runCapturedInternalStrategy(setup, {...computeConfigurations, local}, signal, undefined,
    installedCaptured ? {preparationHolder: originalPreparation!.preparationHolder,
      retainPreflightCleanup(owner) {
        if (preflightCleanup !== undefined || pendingSetup !== setup) {
          throw new TypeError('InstalledComposedInferPreflightCleanupUnavailable');
        }
        // Keep even a malformed original partial carrier before reporting a
        // protocol failure. That is pending custody, never a cleanup ACK.
        preflightCleanup = owner;
        if (typeof owner?.status !== 'function' || typeof owner?.retry !== 'function') {
          throw new TypeError('InstalledComposedInferPreflightCleanupUnavailable');
        }
        // Existing entry supplies this exact refused setup/partial Site owner
        // before stopping it. Transfer the slot, never wrap or replace it.
        pendingSetup = undefined;
      }} : undefined);
  pendingSetup = undefined;
  if (execution.status === 'host-tasks-waiting') {
    const checkpoint = execution.checkpoint as Readonly<{checkpointCid: string}> | undefined;
    return Object.freeze({status: 'waiting_checkpoint', checkpoint});
  }
  if (execution.status !== 'host-tasks-completed') {
    const failed = children.find(child => child.component!.hasFailure?.() === true ||
      child.component!.failure() !== undefined);
    const componentFailure = failed?.component!.failure();
    let retirementPending = false, retirementFailed = false, retirementFailure;
    for (const child of children) {
      try {
        if (child.operation !== undefined && !child.operation.physicalStopped()) await child.operation.stop();
        if (child.operation?.physicalStopped()) {
          await child.capture!.persistStoppedAttempts();
          // A stopped child's accepted response can still be in its SAME
          // retained Store writer after a write failure. Finish that original
          // custody before reading durable Saved/Unknown; never replay Compute.
          if (await child.capture!.custody.retirePublication() !== true) retirementPending = true;
        } else if (child.operation !== undefined) retirementPending = true;
      } catch (cause) {
        // Keep this operation and capture on the already retained cleanup
        // Owner. Its actual stop or Store failure is not a stop observation.
        if (!retirementFailed) retirementFailure = cause;
        retirementFailed = true;
      }
    }
    if (retirementFailed) {
      // The Local driver records its first thrown value before stopping. A
      // later component projection or cleanup refusal cannot replace it.
      if (Object.hasOwn(execution, 'failure')) throw execution.failure;
      if (failed !== undefined) throw componentFailure;
      throw retirementFailure;
    }
    if (retirementPending || modelController.unresolved(runId, selectModelJournal)) {
      // A partial Run has no complete ObservationSet or Named Result. Reuse
      // authenticated individual Store originals without inventing either.
      for (const child of children) {
        await projectInferEvidence({configuration: inferEvidence, moon, control, preparedProgram, plan,
          selected: child.selection, operation: child.operation!, captureOwner: child.capture!,
          continuation: child.continuation, authorityScopeCid, partial: true,
          retainCopy(copy) {if (child.copy?.cleanupPending()) throw new Error('InferEvidenceCopyAlreadyRetained'); child.copy = copy;}});
      }
      return Object.freeze({status: 'needs_reconciliation'});
    }
    if (failed !== undefined) throw componentFailure;
    if (Object.hasOwn(execution, 'failure')) throw execution.failure;
    throw new Error('InstalledComposedInferComputationFailed');
  }
  for (const child of children) await child.capture!.persist();
  // Completion seals the SAME Request-owned observation before Local hands
  // off output. Missing originals cannot allocate a replacement Ledger here.
  if (originalPreparation === undefined || issuance === undefined || !issuanceComplete) {
    throw new Error('InstalledComposedInferOriginalObservationUnavailable');
  }
  publication = inferTaskPublicationPlan<Retention, Issued>({moon, control, preparedProgram, admitted: plan,
    managedPublication, acceptedRetention, restoredRetention,
    assertCurrent() {
      assertCurrent();
      // Every actual component keeps its own Scope. Equal profile or Graph
      // CIDs do not coalesce the original per-Task lifetime checks.
      const count = originalComponents === undefined ? 1 : originalComponents.length;
      for (let index = 0; index < count; index++) {
        const original = originalComponents === undefined ? originalPreparation : originalComponents[index];
        if (typeof original?.assertRuntimeCurrent !== 'function') throw new TypeError('InferTrustedRuntimeScopeUnavailable');
        original.assertRuntimeCurrent();
        if (!control.checkedClientInferOriginalReadScopeLive(original.compiled, original.runDefinition,
            (original.selection as Selection).graph, original.scope)) throw new TypeError('InferTrustedRuntimeScopeUnavailable');
      }
    },
    // All operations forward the admitted issuance to this same Common
    // binder. Its opaque return becomes the paired Observation and Invocation.
    operation: children[0].operation! as unknown as PublicationInputs['operation'], issuance,
    modelEvidence: children.flatMap(child => child.capture!.modelEvidence()!), sourceEvidence,
    authorityScopeCid, namespaceId, storeAuthorityCid, now}) as AdmittedPublication;
  const modelRunEvidence = children[0].continuation?.runEvidence;
  if (modelRunEvidence !== undefined) {
    const {observation, invocation} = publication;
    retainCompletionEvidence = () => modelRunEvidence.retainCompletion(observation, invocation);
    await faultInjection?.('infer_private_holding_commit', {role: 'observation_set', slot: -1});
    assertCurrent();
    await retainCompletionEvidence(); retainCompletionEvidence = undefined;
  } else {
    if (!('putPublicationContract' in store)) throw new Error('ModelEvidenceHoldingUnavailable');
    for (const original of [publication.observation, publication.invocation]) {
      const holding = preparePrivatePublicationHolding(store, {name: original.name, wire: original.wire,
        semanticCid: original.identity,
        holdingCid: control.modelPrivateHoldingCid(plan.runDefinition, storeAuthorityCid, original.name, -1)});
      retainCompletionEvidence = holding.commit;
      await faultInjection?.('infer_private_holding_commit', {role: original.name, slot: -1});
      assertCurrent();
      await retainCompletionEvidence(); retainCompletionEvidence = undefined;
    }
  }
  // Match the existing single-Model durable capture boundary: every capture
  // and its Observation/Invocation holdings committed before publication.
  await faultInjection?.('infer_capture_committed', {});
  signal.throwIfAborted();
  // The completed strategy's checked publication inventory is required by
  // the existing publication admission (validateOptions).
  if (completeModelPublication === undefined) {
    if (!('putPublicationContract' in store)) throw new Error('ModelPublicationOriginalUnavailable');
    await publishCompletedEffectFreeRun({...publication.plan, execution: execution as Execution & Completion['execution'],
      store, control, signal});
  } else {
    const completed = execution;
    await completeModelPublication(publication.plan, {
      status: completed.status,
      resultInventory: completed.resultInventory,
      publicationInventory: completed.publicationInventory,
      retainPublicationResult(index, request, retain, signal, resource, stage) {
        return completed.retainPublicationResult(index, request,
          (host, ...args) => retain({host}, ...args), signal, resource,
          stage === undefined ? undefined : (host, ...args) => stage({host}, ...args));
      },
    }, signal);
  }
  for (const child of children) {
    await projectInferEvidence({configuration: inferEvidence, moon, control, preparedProgram, plan,
      selected: child.selection, operation: child.operation!, captureOwner: child.capture!,
      continuation: child.continuation, authorityScopeCid,
      copyFunding: originalInferEvidenceCopyFunding({moon, funding: publicationOwner ?? child.operation!,
        operation: child.operation!, legacy: false, current: () => {assertCurrent(); signal.throwIfAborted();}}),
      retainCopy(copy) {if (child.copy?.cleanupPending()) throw new Error('InferEvidenceCopyAlreadyRetained'); child.copy = copy;}});
  }
}
