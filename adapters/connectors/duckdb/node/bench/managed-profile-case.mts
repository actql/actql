import {performance} from 'node:perf_hooks';
import {prepareExampleText} from '../examples/physical-strategy.mjs';
import {runCapturedStrategy} from '../../../../host-node/entry.mjs';
import {managedCaseConfiguration} from
  '../../../../../benchmarks/retained-results/managed-configuration.mjs';
import {sampleControllerMemory} from
  '../../../../../benchmarks/retained-results/controller-memory.mjs';

type Case = Parameters<typeof managedCaseConfiguration>[0];
type PreparationInput = Parameters<typeof prepareExampleText>[0];
type Contracts = Pick<PreparationInput, 'adoptedText' | 'query' | 'evidence' | 'receipts'>;
type Configuration = ReturnType<typeof managedCaseConfiguration>;
type Execution = Awaited<ReturnType<typeof runCapturedStrategy>>;
type PreparedExample = Awaited<ReturnType<typeof prepareExampleText>>;
type Memory = ReturnType<ReturnType<typeof sampleControllerMemory>['stop']>;
type Report = {
  caseId: string;
  status: 'completed';
  milliseconds: number;
  tasks: Execution['completed'];
  usageBeforeClose: ReturnType<Execution['usage']>;
};
type DiagnosticFailure = {
  managedProfileDiagnostic?: Readonly<{
    completed: Execution['completed'];
    explanation: ReturnType<Execution['explain']>;
  }>;
  cleanupErrors?: readonly unknown[];
};

// New-profile diagnostic. It uses the same checked Program, source and limits
// as the registered old-contract case, but selects managed completion through
// explicit Host policy. It does not manufacture a portable Result artifact.
export function managedProfileInput<Configured extends Configuration>(configured: Configured) {
  const {
    retainedOutput,
    localImportWorkMilliseconds: _localImportWorkMilliseconds,
    localExportWorkMilliseconds: _localExportWorkMilliseconds,
    ...common
  } = configured.input as Configured['input'];
  return Object.freeze({
    ...common,
    // Acquisition retains the existing CID-bearing observation contract. The
    // separate managed profile applies only to Compute in this experiment.
    acquisitionRetainedOutput: retainedOutput,
    managedOutput: retainedOutput,
  });
}

// Execute one registered case through the managed Compute profile while its
// Acquisition observation remains on the existing CID-bearing contract.
export async function runManagedProfileCase(
  fixture: Case,
  contracts: Contracts,
  database: string,
  directory: string,
) {
  const configured = managedCaseConfiguration(
    fixture,
    contracts,
    database,
    directory,
  );
  const input = managedProfileInput(configured);
  const started = performance.now();
  const memory = sampleControllerMemory();
  let plan: PreparedExample | undefined;
  let opened: Awaited<ReturnType<PreparedExample['open']>> | undefined;
  let execution: Execution | undefined;
  let failure: unknown;
  let report: Report | undefined;
  let controllerMemory: Memory;
  try {
    plan = await prepareExampleText(input, configured.limits);
    opened = await plan.open(AbortSignal.timeout(configured.timeoutMs));
    execution = await runCapturedStrategy(
      opened.setup,
      opened.configurations,
      AbortSignal.timeout(configured.timeoutMs),
    );
    if (execution.status !== 'host-tasks-completed') {
      failure = execution.failure ?? new Error('ManagedProfileCaseFailed');
      (failure as DiagnosticFailure).managedProfileDiagnostic = Object.freeze({
        completed: execution.completed,
        explanation: execution.explain(),
      });
      throw failure;
    }
    report = {
      caseId: fixture.id,
      status: 'completed',
      milliseconds: performance.now() - started,
      tasks: execution.completed,
      usageBeforeClose: execution.usage(),
    };
  } catch (error) {
    failure = error;
  } finally {
    controllerMemory = memory.stop();
    const cleanupErrors = [];
    try { await execution?.close(); }
    catch (error) { cleanupErrors.push(error); }
    try {
      if (execution?.cleanupPending()) await execution.cleanup();
    } catch (error) { cleanupErrors.push(error); }
    try { await opened?.close(); }
    catch (error) { cleanupErrors.push(error); }
    if (cleanupErrors.length && failure) {
      (failure as DiagnosticFailure).cleanupErrors = Object.freeze(cleanupErrors);
    } else if (cleanupErrors.length) {
      failure = new AggregateError(
        cleanupErrors,
        'ManagedProfileCaseCleanupFailed',
      );
    }
  }
  if (failure) throw failure;
  if (plan === undefined || report === undefined) {
    throw new Error('ManagedProfileIncompleteEvidence');
  }
  const usageAfterClose = plan.usage();
  for (const field of [
    'reserved_transfer_bytes',
    'held_bytes',
    'reserved_retention_bytes',
    'reserved_execution_bytes',
  ] as const) {
    if (usageAfterClose[field] !== 0n) {
      throw Object.assign(new Error('ManagedProfileCleanupAccounting'), {
        field,
        usageAfterClose,
      });
    }
  }
  if (controllerMemory.status !== 'observed' ||
      report.tasks.length !== configured.finalTask) {
    throw Object.assign(new Error('ManagedProfileIncompleteEvidence'), {
      controllerMemory,
      completedTasks: report.tasks.length,
      expectedTasks: configured.finalTask,
    });
  }
  return Object.freeze({...report, controllerMemory, usageAfterClose});
}
