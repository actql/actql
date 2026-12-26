// Named arguments at the installed Host's Run-state JS bridge. The common MoonBit
// issuer remains the only owner of the state and physical-stop rules.
import {checked} from './runtime-result.mjs';
import type {SynchronousRuntimeData} from './runtime-result.mjs';

// Opaque observations cross the JS target from checked to the same Common
// reader. Public JSON remains DATA until its existing consuming boundary.
type UnpublishedStateInput = Readonly<{
  runId: string; observedAt: string; resultNames: readonly string[]; dispatchReserved: boolean;
  preDispatchFailureConfirmed: boolean; cancelledBeforeStart: boolean;
  observedTerminalOutcome: string; executionUnknown: boolean;
}>;
type UnpublishedStateRuntime = {
  clientProgramIssueControlledUnpublishedRunState(runId: string, observedAt: string,
    resultNames: readonly string[], dispatchReserved: boolean, preDispatchFailureConfirmed: boolean,
    cancelledBeforeStart: boolean, observedTerminalOutcome: string, executionUnknown: boolean): SynchronousRuntimeData;
};
type ControlInput = Readonly<{
  revision: number; cancellationRequested: boolean; physicallyUnstarted: boolean;
  preDispatchFailureConfirmed: boolean; physicalCloseConfirmed: boolean;
}>;
type ControlRuntime = {
  clientRunControlObservation(revision: number, cancellationRequested: boolean, physicallyUnstarted: boolean,
    preDispatchFailureConfirmed: boolean, physicalCloseConfirmed: boolean): SynchronousRuntimeData;
};

export function issueInstalledUnpublishedRunState(moon: UnpublishedStateRuntime, {
  runId, observedAt, resultNames, dispatchReserved,
  preDispatchFailureConfirmed, cancelledBeforeStart,
  observedTerminalOutcome, executionUnknown,
}: UnpublishedStateInput): unknown {
  return JSON.parse(checked(
    moon.clientProgramIssueControlledUnpublishedRunState(
      runId, observedAt, resultNames, dispatchReserved,
      preDispatchFailureConfirmed, cancelledBeforeStart,
      observedTerminalOutcome, executionUnknown)) as string);
}

export function issueInstalledRunControlObservation(moon: ControlRuntime, {
  revision, cancellationRequested, physicallyUnstarted,
  preDispatchFailureConfirmed, physicalCloseConfirmed,
}: ControlInput): unknown {
  try {
    return JSON.parse(checked(moon.clientRunControlObservation(
      revision, cancellationRequested, physicallyUnstarted,
      preDispatchFailureConfirmed, physicalCloseConfirmed)) as string);
  } catch (cause) {
    // Keep the installed Host's existing failure identity while exposing the
    // common issuer's typed reason to internal cleanup and diagnostics.
    const failure = new Error('InvalidRunControl', {cause}) as Error & {
      operation: 'issue_run_control_observation'; primaryFailure: unknown;
    };
    failure.operation = 'issue_run_control_observation';
    failure.primaryFailure = (cause as {cause?: unknown} | undefined)?.cause ?? cause;
    throw failure;
  }
}
