import {tuplePair} from './runtime-tuple.mjs';
import type {SynchronousRuntimeData} from './runtime-result.mjs';

declare const coreBrand: unique symbol;
type CoreHandle<Kind extends string> = Extract<SynchronousRuntimeData, object> &
  Readonly<{[coreBrand]: Kind}>;
type SiteHandle = CoreHandle<'Site'>;
type OperationHandle = CoreHandle<'SiteOperation'>;
type TransferHandle = CoreHandle<'SiteTransfer'>;
type HoldingHandle = CoreHandle<'SiteHolding'>;
export type SiteHoldingRestoration = CoreHandle<'SiteHoldingRestoration'>;
type CleanupHandle = CoreHandle<'SiteCleanup'>;
type FailureProgress = CoreHandle<'SiteFailureProgress'>;
type RetainedCloseProgress = CoreHandle<'RetainedCloseProgress'>;
type RetainedHoldingProgress = CoreHandle<'RetainedHoldingProgress'>;
type HostSuccessProgress = CoreHandle<'HostSuccessProgress'>;
type Optional<Value> = Value | null | undefined;

type Capacity = Readonly<{retainedBytes: bigint; executionBytes: bigint}>;
type SiteConfiguration = Readonly<{
  key: string;
  generation: number;
  runtimeRevision: string;
  maxConcurrentOperations: number;
  maxConcurrentTransfers: number;
  maxRetainedBytes: bigint;
  maxExecutionBytes: bigint;
}>;
type SiteTiming = Readonly<{
  startupMilliseconds: bigint | null;
  transferMilliseconds: bigint | null;
}>;
type SitePlanningFacts = SiteTiming & Readonly<{
  durationMilliseconds: bigint | null;
  site: SiteHandle;
  capacity: Capacity;
  acceptsSiteTransfer: boolean;
  transferProviderAvailable: boolean;
  transferRequired: readonly boolean[];
  sharedTransfer: readonly boolean[];
  sourceRevoked: readonly boolean[];
  estimateAvailable: readonly boolean[];
  transferBytes: readonly bigint[];
  retainedBytes: readonly bigint[];
  executionBytes: readonly bigint[];
}>;

export type ExecutionSiteHostCleanup = Readonly<{
  rememberRecovery(handle: object): void;
  rememberUnconfirmed(owner: object): void;
  rememberClose(close: Promise<unknown>): void;
  forgetClose(close: Promise<unknown>): void;
  closes(): readonly Promise<unknown>[];
  pending(): boolean;
  beginClose(): boolean;
  closed(): boolean;
  reclaim(): Promise<boolean>;
  failed(): boolean;
  failure(): unknown;
  drive<Contribution>(begin: () => Promise<readonly [number, number]>,
    advance: (first: boolean) => Promise<boolean>, checkpoint: () => boolean,
    confirmCompletion: () => void, stop: () => void,
    contributions: readonly Contribution[], finish: (entry: Contribution) => Promise<void>,
    runFault: (reason: unknown) => void, stopFault: (reason: unknown) => void,
    finishFault: (entry: Contribution, reason: unknown) => void): Promise<void>;
}>;

export type SiteControl = Readonly<{
  create(configuration: SiteConfiguration): Optional<SiteHandle>;
  available(site: SiteHandle): boolean;
  revoked(site: SiteHandle): boolean;
  capacitySupports(site: SiteHandle, retained: bigint, execution: bigint): boolean;
  bindingCurrent(site: SiteHandle, generation: number, revision: string): boolean;
  startOperation(site: SiteHandle, retained: bigint, execution: bigint): Optional<OperationHandle>;
  operationAvailable(operation: OperationHandle): boolean;
  settleOperation(operation: OperationHandle): boolean;
  retainOperationHolding(operation: OperationHandle, bytes: bigint): Optional<HoldingHandle>;
  startTransfer(source: SiteHandle, destination: SiteHandle, retained: bigint, execution: bigint): Optional<TransferHandle>;
  transferAvailable(transfer: TransferHandle): boolean;
  settleTransferSource(transfer: TransferHandle): boolean;
  settleTransferDestination(transfer: TransferHandle): boolean;
  retainTransferHolding(transfer: TransferHandle, bytes: bigint): Optional<HoldingHandle>;
  retainHolding(site: SiteHandle, bytes: bigint): Optional<HoldingHandle>;
  releaseHolding(holding: HoldingHandle): boolean;
  retainCleanup(site: SiteHandle): Optional<CleanupHandle>;
  releaseCleanup(cleanup: CleanupHandle): boolean;
  beginTeardown(site: SiteHandle): undefined;
  revoke(site: SiteHandle): undefined;
  status(site: SiteHandle): readonly bigint[];
  selectCandidate(durations: readonly bigint[], keys: readonly string[]): number;
  planCandidate(facts: SitePlanningFacts): readonly [number, bigint] | undefined;
  managedCandidateFallback(retainedInputCount: number, exclusionCodes: readonly number[]): number;
  beginFailedOperation(cleanupRequired: boolean, alreadySettled: boolean): FailureProgress;
  recordFailedOperationStop(progress: FailureProgress): boolean;
  recordFailedOperationSettlement(progress: FailureProgress): boolean;
  failedOperationAction(progress: FailureProgress): number;
  beginRetainedClose(): RetainedCloseProgress;
  beginRetainedHolding(progress: RetainedCloseProgress): Optional<RetainedHoldingProgress>;
  recordRetainedCloseStarted(progress: RetainedCloseProgress): boolean;
  recordRetainedCloseSucceeded(progress: RetainedCloseProgress): boolean;
  recordRetainedCloseFailed(progress: RetainedCloseProgress): boolean;
  recordRetainedCleanupAuthority(progress: RetainedCloseProgress): boolean;
  recordRetainedCleanupStopped(progress: RetainedCloseProgress): boolean;
  recordRetainedHoldingReleased(progress: RetainedHoldingProgress): boolean;
  retainedCloseAction(progress: RetainedCloseProgress): number;
  retainedHoldingAction(progress: RetainedHoldingProgress): number;
  openHostCleanup?(): ExecutionSiteHostCleanup;
  hostTaskRunOutcome(failed: boolean, runFinished: boolean): number;
  beginHostTaskSuccess(connectorOwnedOutput: boolean, managedBindingClaimed: boolean): HostSuccessProgress;
  recordHostTaskSiteCompletion(progress: HostSuccessProgress, ready: boolean): boolean;
  recordHostTaskCommonCompletion(progress: HostSuccessProgress, completed: boolean): boolean;
  recordHostTaskOutputRetained(progress: HostSuccessProgress): boolean;
  recordHostTaskSiteOperationSettled(progress: HostSuccessProgress): boolean;
  recordHostTaskManagedBinding(progress: HostSuccessProgress, valid: boolean): boolean;
  hostTaskSiteOperationSettled(progress: HostSuccessProgress): boolean;
  hostTaskSuccessAction(progress: HostSuccessProgress): number;
}>;

type Facts = Parameters<SiteControl['planCandidate']>[0];

// Directly exported Common functions keep their existing callable view.
// Only the configuration, candidate selection, and tuple projection have
// an adapter call. These types do not issue or unwrap Site custody values.
type CommonSiteBindings = {
  strategySiteCreate(
    key: string, generation: number, runtimeRevision: string, maxConcurrentOperations: number,
    maxConcurrentTransfers: number, maxRetainedBytes: bigint, maxExecutionBytes: bigint,
  ): ReturnType<SiteControl['create']>;
  strategySitePrepareHoldingRestoration(
    site: Parameters<SiteControl['retainHolding']>[0], bytes: bigint,
  ): SiteHoldingRestoration | undefined;
  strategySiteAcquireRestoredHolding(
    restoration: SiteHoldingRestoration,
  ): ReturnType<SiteControl['retainHolding']>;
  strategySiteSelectCandidate(durations: readonly bigint[], keys: readonly string[]): number;
  strategySitePlanCandidate(
    durationMilliseconds: bigint | undefined, startupMilliseconds: Facts['startupMilliseconds'],
    site: Facts['site'], taskRetained: bigint, taskExecution: bigint,
    acceptsSiteTransfer: boolean, transferProviderAvailable: boolean,
    transferMilliseconds: Facts['transferMilliseconds'], transferRequired: Facts['transferRequired'],
    sharedTransfer: Facts['sharedTransfer'], sourceRevoked: Facts['sourceRevoked'],
    estimateAvailable: Facts['estimateAvailable'], transferBytes: Facts['transferBytes'],
    retainedBytes: Facts['retainedBytes'], executionBytes: Facts['executionBytes'],
  ): unknown;
  strategySiteAvailable: SiteControl['available'];
  strategySiteRevoked: SiteControl['revoked'];
  strategySiteCapacitySupports: SiteControl['capacitySupports'];
  strategySiteBindingCurrent: SiteControl['bindingCurrent'];
  strategySiteStartOperation: SiteControl['startOperation'];
  strategySiteOperationAvailable: SiteControl['operationAvailable'];
  strategySiteSettleOperation: SiteControl['settleOperation'];
  strategySiteRetainOperationHolding: SiteControl['retainOperationHolding'];
  strategySiteStartTransfer: SiteControl['startTransfer'];
  strategySiteTransferAvailable: SiteControl['transferAvailable'];
  strategySiteSettleTransferSource: SiteControl['settleTransferSource'];
  strategySiteSettleTransferDestination: SiteControl['settleTransferDestination'];
  strategySiteRetainTransferHolding: SiteControl['retainTransferHolding'];
  strategySiteRetainHolding: SiteControl['retainHolding'];
  strategySiteReleaseHolding: SiteControl['releaseHolding'];
  strategySiteRetainCleanup: SiteControl['retainCleanup'];
  strategySiteReleaseCleanup: SiteControl['releaseCleanup'];
  strategySiteBeginTeardown: SiteControl['beginTeardown'];
  strategySiteRevoke: SiteControl['revoke'];
  strategySiteStatus: SiteControl['status'];
  strategySiteManagedCandidateFallback: SiteControl['managedCandidateFallback'];
  strategySiteBeginFailedOperationProgress: SiteControl['beginFailedOperation'];
  strategySiteRecordFailedOperationStop: SiteControl['recordFailedOperationStop'];
  strategySiteRecordFailedOperationSettlement: SiteControl['recordFailedOperationSettlement'];
  strategySiteFailedOperationAction: SiteControl['failedOperationAction'];
  strategySiteBeginRetainedCloseProgress: SiteControl['beginRetainedClose'];
  strategySiteBeginRetainedHoldingProgress: SiteControl['beginRetainedHolding'];
  strategySiteRecordRetainedCloseStarted: SiteControl['recordRetainedCloseStarted'];
  strategySiteRecordRetainedCloseSucceeded: SiteControl['recordRetainedCloseSucceeded'];
  strategySiteRecordRetainedCloseFailed: SiteControl['recordRetainedCloseFailed'];
  strategySiteRecordRetainedCleanupAuthority: SiteControl['recordRetainedCleanupAuthority'];
  strategySiteRecordRetainedCleanupStopped: SiteControl['recordRetainedCleanupStopped'];
  strategySiteRecordRetainedHoldingReleased: SiteControl['recordRetainedHoldingReleased'];
  strategySiteRetainedCloseAction: SiteControl['retainedCloseAction'];
  strategySiteRetainedHoldingAction: SiteControl['retainedHoldingAction'];
  strategyHostOpenCleanup: NonNullable<SiteControl['openHostCleanup']>;
  strategyHostTaskRunOutcome: SiteControl['hostTaskRunOutcome'];
  strategyHostBeginTaskSuccessProgress: SiteControl['beginHostTaskSuccess'];
  strategyHostRecordTaskSiteCompletion: SiteControl['recordHostTaskSiteCompletion'];
  strategyHostRecordTaskCommonCompletion: SiteControl['recordHostTaskCommonCompletion'];
  strategyHostRecordTaskOutputRetained: SiteControl['recordHostTaskOutputRetained'];
  strategyHostRecordTaskSiteOperationSettled: SiteControl['recordHostTaskSiteOperationSettled'];
  strategyHostRecordTaskManagedBinding: SiteControl['recordHostTaskManagedBinding'];
  strategyHostTaskSiteOperationSettled: SiteControl['hostTaskSiteOperationSettled'];
  strategyHostTaskSuccessAction: SiteControl['hostTaskSuccessAction'];
};

type RuntimeSiteControl = SiteControl & Readonly<{
  prepareHoldingRestoration: CommonSiteBindings['strategySitePrepareHoldingRestoration'];
  acquireRestoredHolding: CommonSiteBindings['strategySiteAcquireRestoredHolding'];
}>;

const siteControls = new WeakMap<object, RuntimeSiteControl>();

export function siteControl(moon: CommonSiteBindings): RuntimeSiteControl {
  let control = siteControls.get(moon);
  if (control !== undefined) return control;
  control = createSiteControl(moon);
  siteControls.set(moon, control);
  return control;
}

function createSiteControl(moon: CommonSiteBindings): RuntimeSiteControl {
  return Object.freeze({
    create: (configuration: Parameters<SiteControl['create']>[0]) => moon.strategySiteCreate(
      configuration.key,
      configuration.generation,
      configuration.runtimeRevision,
      configuration.maxConcurrentOperations,
      configuration.maxConcurrentTransfers,
      configuration.maxRetainedBytes,
      configuration.maxExecutionBytes,
    ),
    available: moon.strategySiteAvailable,
    revoked: moon.strategySiteRevoked,
    capacitySupports: moon.strategySiteCapacitySupports,
    bindingCurrent: moon.strategySiteBindingCurrent,
    startOperation: moon.strategySiteStartOperation,
    operationAvailable: moon.strategySiteOperationAvailable,
    settleOperation: moon.strategySiteSettleOperation,
    retainOperationHolding: moon.strategySiteRetainOperationHolding,
    startTransfer: moon.strategySiteStartTransfer,
    transferAvailable: moon.strategySiteTransferAvailable,
    settleTransferSource: moon.strategySiteSettleTransferSource,
    settleTransferDestination: moon.strategySiteSettleTransferDestination,
    retainTransferHolding: moon.strategySiteRetainTransferHolding,
    retainHolding: moon.strategySiteRetainHolding,
    prepareHoldingRestoration: moon.strategySitePrepareHoldingRestoration,
    acquireRestoredHolding: moon.strategySiteAcquireRestoredHolding,
    releaseHolding: moon.strategySiteReleaseHolding,
    retainCleanup: moon.strategySiteRetainCleanup,
    releaseCleanup: moon.strategySiteReleaseCleanup,
    beginTeardown: moon.strategySiteBeginTeardown,
    revoke: moon.strategySiteRevoke,
    status: moon.strategySiteStatus,
    selectCandidate: (
      durations: Parameters<SiteControl['selectCandidate']>[0],
      keys: Parameters<SiteControl['selectCandidate']>[1],
    ) =>
      moon.strategySiteSelectCandidate(
        durations.map(value => value ?? undefined), keys),
    planCandidate: (value: Facts) => tuplePair(
      moon.strategySitePlanCandidate(
        value.durationMilliseconds ?? undefined,
        value.startupMilliseconds,
        value.site,
        value.capacity.retainedBytes,
        value.capacity.executionBytes,
        value.acceptsSiteTransfer,
        value.transferProviderAvailable,
        value.transferMilliseconds,
        value.transferRequired,
        value.sharedTransfer,
        value.sourceRevoked,
        value.estimateAvailable,
        value.transferBytes,
        value.retainedBytes,
        value.executionBytes,
      ),
    ) as ReturnType<SiteControl['planCandidate']>,
    managedCandidateFallback: moon.strategySiteManagedCandidateFallback,
    beginFailedOperation: moon.strategySiteBeginFailedOperationProgress,
    recordFailedOperationStop: moon.strategySiteRecordFailedOperationStop,
    recordFailedOperationSettlement:
      moon.strategySiteRecordFailedOperationSettlement,
    failedOperationAction: moon.strategySiteFailedOperationAction,
    beginRetainedClose: moon.strategySiteBeginRetainedCloseProgress,
    beginRetainedHolding: moon.strategySiteBeginRetainedHoldingProgress,
    recordRetainedCloseStarted:
      moon.strategySiteRecordRetainedCloseStarted,
    recordRetainedCloseSucceeded:
      moon.strategySiteRecordRetainedCloseSucceeded,
    recordRetainedCloseFailed:
      moon.strategySiteRecordRetainedCloseFailed,
    recordRetainedCleanupAuthority:
      moon.strategySiteRecordRetainedCleanupAuthority,
    recordRetainedCleanupStopped:
      moon.strategySiteRecordRetainedCleanupStopped,
    recordRetainedHoldingReleased:
      moon.strategySiteRecordRetainedHoldingReleased,
    retainedCloseAction: moon.strategySiteRetainedCloseAction,
    retainedHoldingAction: moon.strategySiteRetainedHoldingAction,
    openHostCleanup: moon.strategyHostOpenCleanup,
    hostTaskRunOutcome: moon.strategyHostTaskRunOutcome,
    beginHostTaskSuccess: moon.strategyHostBeginTaskSuccessProgress,
    recordHostTaskSiteCompletion:
      moon.strategyHostRecordTaskSiteCompletion,
    recordHostTaskCommonCompletion:
      moon.strategyHostRecordTaskCommonCompletion,
    recordHostTaskOutputRetained:
      moon.strategyHostRecordTaskOutputRetained,
    recordHostTaskSiteOperationSettled:
      moon.strategyHostRecordTaskSiteOperationSettled,
    recordHostTaskManagedBinding:
      moon.strategyHostRecordTaskManagedBinding,
    hostTaskSiteOperationSettled:
      moon.strategyHostTaskSiteOperationSettled,
    hostTaskSuccessAction: moon.strategyHostTaskSuccessAction,
  });
}
