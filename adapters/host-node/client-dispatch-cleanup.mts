import {ledgerUsageHasPendingResources} from '../host-common/ledger-usage.mjs';
import {issueInstalledUnpublishedRunState} from '../host-common/run-state-observation.mjs';
import {publicBudgetFailureMessage} from './client-dispatch-diagnostic.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type PreparationHostReturn = (holder: unknown) => unknown;
type PreparationHostRuntime = Readonly<{
  clientProgramInstalledManagedPreparationBorrow?: (managedRun: unknown, prepared: unknown, request: unknown) => unknown;
  clientProgramPreparationBorrowRead?: (holder: unknown) => unknown;
  clientProgramPreparationBorrowReturn?: PreparationHostReturn;
}>;
type DispatchPreparationCustody = {
  preparationHostBorrow?: unknown;
  preparationHostReturn?: PreparationHostReturn;
  preparationHostRuntime?: PreparationHostRuntime;
};

type CleanupExecution = Readonly<{
  close: () => unknown;
  cleanup: () => unknown;
  cleanupPending: () => unknown;
}>;
type CleanupHandle = Readonly<{
  status: () => Readonly<{pending: boolean}> | undefined;
  retry: () => unknown;
}>;
type DebugCleanup = {debugControl?: Readonly<{close?(): void}>};
type SampleCleanup = {sampleAdoption?: Readonly<{close(): void}>};

export function closeDebugControl(entry: DebugCleanup) {
  entry.debugControl?.close?.();
  entry.debugControl = undefined;
}

export function closeSampleAdoption(entry: SampleCleanup) {
  entry.sampleAdoption?.close();
  entry.sampleAdoption = undefined;
}

export function returnSampleProfileObservation(entry: {sampleProfileObservation?: unknown},
  moon: {clientProgramReturnLogicalObservation?: (observation: unknown) => unknown}) {
  if (entry.sampleProfileObservation === undefined) return;
  if (typeof moon.clientProgramReturnLogicalObservation !== 'function') {
    throw new TypeError('ClientDispatchSampleProfileCleanupUnavailable');
  }
  checked(moon.clientProgramReturnLogicalObservation(entry.sampleProfileObservation));
  entry.sampleProfileObservation = undefined;
}

type CleanupEntry<Ref> = DispatchPreparationCustody & DebugCleanup & SampleCleanup & {
  ref: Ref;
  settled?: boolean;
  cleanupOwner?: CleanupExecution;
  cleanupHandle?: CleanupHandle;
  unresolvedCleanup?: boolean;
  sourceCapture?: Pick<CleanupExecution, 'close'>;
  sourcePreparations?: readonly Readonly<{
    source: unknown;
    prepared: unknown;
    retire: (prepared: unknown) => SynchronousRuntimeData;
  }>[];
  pendingSetup?: unknown;
  sampleProfileObservation?: unknown;
  stopObservationPending?: boolean;
  observeSettledExecution?: (receipt: object) => Promise<unknown>;
  observeStoppedBeforeWork?: () => Promise<unknown>;
  observeSourceStop?: (confirmed: () => boolean) => Promise<unknown>;
  settledExecutionReceipt?: object;
  failureObservationPending?: boolean;
  recordPreDispatchFailure?: () => void;
  finishPending?: boolean;
  releasePending?: boolean;
  physicalStarted?: boolean;
  stopObserved?: boolean;
  physicalWorkMayHaveStarted?: boolean;
  publishingBudgetDiagnostic?: boolean;
  budgetDiagnosticAttempted?: boolean;
  primaryFailure?: unknown;
  retirePreparation?: () => SynchronousRuntimeData;
  preparationRetirementFailure?: unknown;
  acquisitionLedger?: unknown;
  borrowedSources?: boolean;
  closeFailure?: unknown;
  computeStartAttempted?: boolean;
  finished?: () => unknown;
  requestId?: string;
  retainedCleanup?: Promise<void>;
  cleanupFailure?: unknown;
};

type UnpublishedStateInput = Parameters<typeof issueInstalledUnpublishedRunState>[1];
type BudgetFrame = Pick<UnpublishedStateInput, 'dispatchReserved' | 'preDispatchFailureConfirmed'> & Readonly<{
  physicalCloseConfirmed: boolean;
  observedTerminalOutcome: string | null;
  runDefinition: unknown;
  resultNames: UnpublishedStateInput['resultNames'] | undefined;
}>;
type PublishedState = {
  status?: unknown;
  terminal_error?: Readonly<{code?: unknown; message?: unknown}> | null;
};
type BudgetControl = Readonly<{
  runDefinitionRunId: (definition: unknown) => string;
  executionFailureExplanation?: Parameters<typeof publicBudgetFailureMessage>[1];
}>;
type CleanupJournal = ReturnType<typeof import('./client-request-journal.mjs').openClientRequestJournal>;
type CleanupMoon = Parameters<typeof issueInstalledUnpublishedRunState>[0] &
  Parameters<CleanupJournal['publishRunState']>[2] &
  Parameters<ReturnType<typeof import('./client-request-journal.mjs').openClientRequestJournal>['lookupRunDefinition']>[1] &
  Readonly<{
  strategyHostStop: (setup: unknown) => void;
  strategyHostCloseOutputs: (setup: unknown) => void;
  strategyHostUsage: (setup: unknown) => unknown;
  strategyHostRun: (setup: unknown) => unknown;
  clientProgramPreparationBorrowUsageIsolated?: (holder: unknown, run: unknown) => boolean;
  clientProgramReturnLogicalObservation?: (observation: unknown) => unknown;
}>;
type CleanupJournalControl = BudgetControl & Parameters<CleanupJournal['publishRunState']>[3] &
  Parameters<ReturnType<typeof import('./client-request-journal.mjs').openClientRequestJournal>['lookupRunDefinition']>[2];
type CleanupPorts<Ref, Frame extends BudgetFrame> = Readonly<{
  entries: Map<string, CleanupEntry<Ref>>;
  keyOf: (ref: Ref) => string;
  moon: CleanupMoon;
  journal?: Readonly<{
    markPreDispatchFailure: (ref: Ref) => void;
    lookupRunDefinition: (ref: Ref, moon: CleanupMoon, control: CleanupJournalControl) => Frame | undefined;
    publishRunState: (frame: Frame, state: PublishedState, moon: CleanupMoon, control: CleanupJournalControl) => void;
  }>;
  control: CleanupJournalControl;
  now: () => string;
  checkpoints?: Readonly<{releaseAcquisition: (requestId: string) => void}>;
  observation?: Readonly<{emit: (phase: 'cleanup', kind: 'cleanup_completed', detail: Readonly<{
    ref: Ref; physicalStop: 'confirmed' | undefined;
  }>) => void}>;
  observeStop: (entry: CleanupEntry<Ref>) => Promise<void>;
  resourceUsage: (ledger: unknown) => unknown;
  diagnostic: (name: 'dispatch_cleanup_completed', detail: Readonly<{ref: Ref; resourceUsage: unknown}>) => void;
}>;

// One original Core holder covers the ordinary configured Host and its
// transitive outputs through confirmed cleanup. This is not a numeric grant.
export function releaseDispatchPreparationHost(entry: DispatchPreparationCustody) {
  const holder = entry.preparationHostBorrow;
  if (holder === undefined) return;
  const release = entry.preparationHostReturn, runtime = entry.preparationHostRuntime;
  entry.preparationHostBorrow = entry.preparationHostReturn = entry.preparationHostRuntime = undefined;
  // A valid Core return consumes its token before any settlement failure;
  // the original retirement receipt retains a failed debit for cleanup retry.
  checked(Reflect.apply(release!, runtime, [holder]));
}
export function retainDispatchPreparationHost(entry: DispatchPreparationCustody,
  moon: PreparationHostRuntime, managedRun: unknown, prepared: unknown, request: unknown,
  hasCustody: boolean) {
  const acquire = moon.clientProgramInstalledManagedPreparationBorrow;
  if (typeof acquire !== 'function') throw new Error('PreparationHostCustodyUnavailable');
  if (entry.preparationHostBorrow !== undefined) throw new Error('DuplicatePreparationHostBorrow');
  const release = moon.clientProgramPreparationBorrowReturn, read = moon.clientProgramPreparationBorrowRead;
  if (typeof release !== 'function' || typeof read !== 'function') throw new Error('PreparationHostCustodyUnavailable');
  const holder = checked(Reflect.apply(acquire, moon, [managedRun, prepared, request]));
  if (holder === undefined) throw new Error('PreparationHostCustodyUnavailable');
  entry.preparationHostBorrow = holder;
  entry.preparationHostReturn = release;
  entry.preparationHostRuntime = moon;
  try {
    if (!hasCustody || Reflect.apply(read, moon, [holder]) !== prepared) {
      throw new Error('ForeignPreparationHostCustody');
    }
  } catch (error) {
    releaseDispatchPreparationHost(entry);
    throw error;
  }
}

const settledOriginalExecutions = new WeakMap<object, CleanupExecution>();

// Only the exact execution receiver that passed physical reclamation can
// match this receipt, and a copied receipt has no corresponding observation.
export function matchesSettledDispatchExecution(receipt: object, execution: CleanupExecution): boolean {
  return settledOriginalExecutions.get(receipt) === execution;
}

// The existing execution receiver owns its physical stop and output return.
export async function settleOriginalDispatchExecution(
  entry: Pick<CleanupEntry<unknown>, 'cleanupOwner' | 'closeFailure' | 'stopObservationPending'>,
  execution: CleanupExecution, settleConsumers?: () => Promise<void>,
): Promise<object> {
  if (entry.cleanupOwner !== execution) throw new Error('ClientDispatchCleanupOwnerInvalid');
  if (typeof execution.close !== 'function' ||
      typeof execution.cleanup !== 'function' ||
      typeof execution.cleanupPending !== 'function') {
    throw new Error('ClientDispatchCleanupOwnerInvalid');
  }
  // close may permanently retain its first rejected Promise. Recovery is
  // owned by cleanup, not by invoking close again or repeating Compute.
  try { await execution.close(); }
  catch (failure) { entry.closeFailure ??= failure; }
  // A failed Store consumer can still pin the completed output. Ask the
  // retained Store owner to settle before retrying the execution's
  // reclamation; cancellation alone still grants neither release.
  await settleConsumers?.();
  const recovered = await execution.cleanup();
  if (recovered === false || execution.cleanupPending() !== false) {
    throw new Error('ClientDispatchCleanupPending');
  }
  if (entry.cleanupOwner !== execution) throw new Error('ClientDispatchCleanupOwnerInvalid');
  entry.cleanupOwner = undefined;
  entry.stopObservationPending = true;
  const receipt = Object.freeze({});
  settledOriginalExecutions.set(receipt, execution);
  return receipt;
}

// This supervisor settles the resources retained by the original dispatch.
// The supplied stop observer and Journal still own terminal observations.
export function createClientDispatchCleanup<Ref, Frame extends BudgetFrame>({entries, keyOf, moon,
  journal, control, now, checkpoints, observation, observeStop, resourceUsage,
  diagnostic}: CleanupPorts<Ref, Frame>) {
  function retirementReady(entry: CleanupEntry<Ref>) {
    return entry.settled && entry.cleanupOwner === undefined &&
        entry.cleanupHandle === undefined && !entry.unresolvedCleanup &&
        entry.sourceCapture === undefined && entry.sourcePreparations === undefined &&
        entry.pendingSetup === undefined && entry.sampleProfileObservation === undefined &&
        entry.sampleAdoption === undefined && entry.debugControl === undefined &&
        !entry.stopObservationPending &&
        !entry.failureObservationPending && !entry.finishPending &&
        !entry.releasePending &&
        (!entry.physicalStarted || entry.stopObserved ||
          !entry.physicalWorkMayHaveStarted);
  }

  function retainBudgetFailureObservation(entry: CleanupEntry<Ref>) {
    const message = publicBudgetFailureMessage(entry.primaryFailure,
      control?.executionFailureExplanation);
    if (journal === undefined || message === undefined || !entry.stopObserved) return;
    const frame = journal.lookupRunDefinition(entry.ref, moon, control);
    if (frame?.physicalCloseConfirmed !== true || frame.observedTerminalOutcome !== 'failed') return;
    const state = issueInstalledUnpublishedRunState(moon, {
      runId: control.runDefinitionRunId(frame.runDefinition),
      observedAt: now(), resultNames: frame.resultNames!,
      dispatchReserved: frame.dispatchReserved,
      preDispatchFailureConfirmed: frame.preDispatchFailureConfirmed,
      cancelledBeforeStart: false, observedTerminalOutcome: 'failed',
      executionUnknown: false,
    }) as PublishedState;
    if (state.status !== 'failed' || state.terminal_error?.code !== 'ACTQL_E_UNPUBLISHED_RUN') return;
    state.terminal_error = {...state.terminal_error, message};
    // The original journal's exact frame and CAS still own this observation.
    // No successful/pending/Unknown state or cleanup fact is issued here.
    journal.publishRunState(frame, state, moon, control);
  }

  function retire(entry: CleanupEntry<Ref>) {
    if (retirementReady(entry) && !entry.publishingBudgetDiagnostic) {
      if (!entry.budgetDiagnosticAttempted && entry.primaryFailure !== undefined) {
        entry.budgetDiagnosticAttempted = true;
        entry.publishingBudgetDiagnostic = true;
        try { retainBudgetFailureObservation(entry); }
        catch { /* Optional diagnosis cannot mask the primary or block cleanup. */ }
        finally { entry.publishingBudgetDiagnostic = false; }
        if (!retirementReady(entry) || entries.get(keyOf(entry.ref)) !== entry) return;
      }
      try {
        entry.retirePreparation?.();
      } catch (failure) {
        // Keep the original retirement capability and identity for drain.
        // A settled operation alone does not release preparation custody.
        entry.preparationRetirementFailure = failure;
        return;
      }
      entry.retirePreparation = undefined;
      entry.preparationRetirementFailure = undefined;
      const removed = entries.delete(keyOf(entry.ref));
      // This diagnostic describes the complete original owner, not just its
      // physical children. Preparation/finished and acquisition release have
      // now completed under the unchanged retirement predicate above.
      if (removed && entry.acquisitionLedger !== undefined) {
        try {diagnostic('dispatch_cleanup_completed', {ref: entry.ref,
          resourceUsage: resourceUsage(entry.acquisitionLedger)});}
        catch { /* Optional observation cannot restore or prevent retirement. */ }
      }
    }
  }

  async function settleCleanupHandle(entry: CleanupEntry<Ref>) {
    if (entry.cleanupHandle === undefined) return;
    const handle = entry.cleanupHandle;
    if (handle.status()?.pending === true) await handle.retry();
    if (handle.status()?.pending !== false) {
      throw new Error('ClientDispatchCleanupPending');
    }
    entry.cleanupHandle = undefined;
  }

  async function settleCleanup(entry: CleanupEntry<Ref>) {
    closeDebugControl(entry);
    closeSampleAdoption(entry);
    returnSampleProfileObservation(entry, moon);
    const execution = entry.cleanupOwner;
    if (entry.borrowedSources && entry.sourceCapture !== undefined) {
      // Stop Compute before closing any borrowed native input. The same
      // NativePhysical issuer must confirm close before the DAG can release
      // its transferred holding. A failed close retains these exact owners.
      if (execution !== undefined) {
        try { await execution.close(); } catch (failure) { entry.closeFailure ??= failure; }
      }
      if (entry.pendingSetup !== undefined) moon.strategyHostStop(entry.pendingSetup);
      await entry.sourceCapture.close();
      entry.sourceCapture = undefined;
      if (!entry.computeStartAttempted && !entry.unresolvedCleanup) entry.stopObservationPending = true;
    }
    if (entry.pendingSetup !== undefined) {
      moon.strategyHostStop(entry.pendingSetup);
      moon.strategyHostCloseOutputs(entry.pendingSetup);
      if (ledgerUsageHasPendingResources(moon.strategyHostUsage(entry.pendingSetup)) &&
          !(entry.preparationHostBorrow !== undefined &&
            typeof moon.clientProgramPreparationBorrowUsageIsolated === 'function' &&
            moon.clientProgramPreparationBorrowUsageIsolated(entry.preparationHostBorrow, moon.strategyHostRun(entry.pendingSetup)) === true)) {
        throw new Error('ClientDispatchCleanupPending');
      }
      entry.pendingSetup = undefined;
      // This exact setup has stopped and returned its temporary resources.
      // An unentered Compute needs no execution-owner handoff; the existing
      // Run owner still decides the outcome from current durable facts.
      if (entry.physicalStarted && !entry.computeStartAttempted) {
        entry.stopObservationPending = true;
      }
    }
    if (execution !== undefined) {
      const receipt = await settleOriginalDispatchExecution(entry, execution, () => settleCleanupHandle(entry));
      if (entry.observeSettledExecution !== undefined) entry.settledExecutionReceipt = receipt;
    }
    if (entry.sourceCapture !== undefined) {
      await entry.sourceCapture.close();
      entry.sourceCapture = undefined;
      // Acquisition returned successfully, but evidence/plan preparation can
      // fail before Compute has an owner. Closing that exact capture confirms
      // this physical end; it does not confirm an unowned Compute attempt.
      if (!entry.computeStartAttempted) entry.stopObservationPending = true;
    }
    await settleCleanupHandle(entry);
    if (entry.unresolvedCleanup) {
      throw new Error('ClientDispatchCleanupOwnerMissing');
    }
    if (entry.sourcePreparations !== undefined) {
      for (const {source, prepared, retire} of entry.sourcePreparations) {
        Reflect.apply(retire, source, [prepared]);
      }
      entry.sourcePreparations = undefined;
    }
    if (entry.stopObservationPending) {
      if (entry.observeSettledExecution === undefined) await observeStop(entry);
      else {
        const receipt = entry.settledExecutionReceipt;
        if (receipt !== undefined) {
          // Keep the exact acknowledged receipt if the durable observation
          // fails. A retry must not close the execution a second time.
          await entry.observeSettledExecution(receipt);
        } else {
          // The original claim may cover a Source read before any Compute
          // entered. Only the same dispatch's confirmed cleanup can settle it.
          const confirmed = () => entries.get(keyOf(entry.ref)) === entry &&
            entry.stopObservationPending === true && entry.computeStartAttempted !== true &&
            entry.sourceCapture === undefined && entry.sourcePreparations === undefined &&
            entry.pendingSetup === undefined && entry.cleanupOwner === undefined &&
            entry.cleanupHandle === undefined && !entry.unresolvedCleanup;
          if (entry.observeSourceStop !== undefined) {
            if (!confirmed()) throw new Error('ClientRunStopCleanupOriginalUnavailable');
            await entry.observeSourceStop(confirmed);
            entry.observeSourceStop = undefined;
          } else if (entry.observeStoppedBeforeWork !== undefined) await entry.observeStoppedBeforeWork();
          else throw new Error('ClientRunStopCleanupOriginalUnavailable');
        }
        entry.settledExecutionReceipt = undefined;
        entry.observeSettledExecution = undefined;
        entry.observeStoppedBeforeWork = undefined;
        entry.stopObservationPending = false;
        entry.stopObserved = true;
      }
    }
    if (entry.failureObservationPending) {
      if (entry.recordPreDispatchFailure !== undefined) {
        entry.recordPreDispatchFailure();
        entry.recordPreDispatchFailure = undefined;
      } else {
        if (journal === undefined) throw new Error('ClientDispatchFailureObservationUnavailable');
        journal.markPreDispatchFailure(entry.ref);
      }
      entry.failureObservationPending = false;
    }
    if (entry.physicalStarted && !entry.stopObserved &&
        entry.physicalWorkMayHaveStarted) {
      throw new Error('ClientDispatchStopUnknown');
    }
    observation?.emit('cleanup', 'cleanup_completed', {ref: entry.ref,
      physicalStop: entry.stopObserved ? 'confirmed' : undefined});
  }

  async function finishRun(entry: CleanupEntry<Ref>) {
    if (!entry.finishPending) return;
    await entry.finished?.();
    entry.finishPending = false;
  }

  function releaseAcquisition(entry: CleanupEntry<Ref>) {
    if (!entry.releasePending) return;
    checkpoints!.releaseAcquisition(entry.requestId!);
    entry.releasePending = false;
  }

  function settleRetainedEntry(entry: CleanupEntry<Ref>) {
    if (entry.retainedCleanup !== undefined) return entry.retainedCleanup;
    entry.retainedCleanup = Promise.resolve().then(async () => {
      try {
        await settleCleanup(entry);
        await finishRun(entry);
        releaseAcquisition(entry);
      } catch (failure) { entry.cleanupFailure = failure; }
      retire(entry);
    }).finally(() => {entry.retainedCleanup = undefined;});
    return entry.retainedCleanup;
  }
  return {retire, settleCleanup, finishRun, releaseAcquisition, settleRetainedEntry};
}
