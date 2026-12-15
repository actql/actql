// Installed retained leg. Source creation and builds happen before this call.
// This alone is not a paired four-comparator experiment or a warm latency sample.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {managedCaseConfiguration} from '../../../../../benchmarks/retained-results/managed-configuration.mjs';
import {sampleControllerMemory} from '../../../../../benchmarks/retained-results/controller-memory.mjs';
import type {PlannerObservation} from '../../../../../benchmarks/retained-results/node-owner-observations.mjs';
import {createManagedExampleHost} from '../examples/managed-host.mjs';
import {productAcquisitionMetadata, type AcquisitionEvidence} from
  './equivalent-acquisition-metadata.mjs';

type Fixture = Parameters<typeof managedCaseConfiguration>[0];
type ExampleHost = Awaited<ReturnType<typeof createManagedExampleHost>>;
type ExampleRun = Awaited<ReturnType<ExampleHost['run']>>;
type CloseSample = {
  close(): unknown; cleanupHandle: {status(): {pending: boolean}};
  completion(task: number): {retained: boolean} | undefined;
};
type Options = {
  resident?: boolean; nativeMilliseconds?: string;
  localTaskMilliseconds?: readonly string[]; nativeTaskMilliseconds?: readonly string[];
  localEligible?: boolean; estimateSource?: string; observePlanner?: boolean;
};
const semanticKeys = ['nativeSemanticRows', 'nativeSemanticCells',
  'nativeSemanticBytes', 'jsMaterializedCells'] as const;
const guardKeys = ['measuredGuardWork', 'measuredGuardBytes',
  'measuredGuardNodes', 'reusedGuardWork', 'reusedGuardBytes', 'reusedGuardNodes'] as const;
const comparisonKeys = ['comparisonWork', 'comparisonBytes', 'comparisonNodes'] as const;
type AcquisitionDomain = typeof semanticKeys[number] | typeof guardKeys[number];
type ComparisonDomain = typeof comparisonKeys[number];
type Domain = AcquisitionDomain | ComparisonDomain;
type InputPhase = {
  kind?: string; rows: number; fields?: readonly string[]; mode?: string; representation?: string;
  milliseconds: number; columns: number; fileBytes: number; parameterInsertRows?: number;
  batchRows?: number; insertMilliseconds?: number;
  validationRows?: number; validationCells?: number; storedRowJsonDecodes?: number;
  nativeFileReads?: number; logicalCidPasses?: number; physicalIntegrityPasses?: number; identityReused?: boolean;
};
type TaskPhases = Record<Domain, number> & {
  workMilliseconds?: number; queryAndReceiveMilliseconds?: number;
  directInputScans?: number; reusedInputValues?: number; inputs?: readonly InputPhase[];
};
type CompletedTask = {task: number; taskElapsedMilliseconds?: number; outputRepresentation: string; realization: string;
  phases: TaskPhases; plannerObserverMilliseconds?: number;
  preparation: {imports: readonly unknown[]; environmentCreated?: boolean}};
export type WorkerReport = {
  status: string; completed: readonly CompletedTask[]; acquisition_diagnostics?: Record<AcquisitionDomain, number>;
  acquisition_evidence: AcquisitionEvidence;
  preparation_diagnostics?: {applicationPrepareCalls?: number};
  explanation?: unknown; planner_observations?: readonly PlannerObservation[];
};

const hash = (value: string) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
const usage = (value: ReturnType<ExampleHost['usage']>) => Object.fromEntries(Object.entries(value).map(([key, v]) =>
  [key, typeof v === 'bigint' ? v.toString() : v]));

function warmTaskMilliseconds(task: CompletedTask) {
  const taskElapsed = task.taskElapsedMilliseconds;
  if (typeof taskElapsed === 'number' && Number.isFinite(taskElapsed) && taskElapsed >= 0) return taskElapsed;
  const resident = task.phases?.workMilliseconds;
  if (typeof resident === 'number' && Number.isFinite(resident) && resident >= 0) return resident;
  const inputs = task.phases?.inputs;
  const query = task.phases?.queryAndReceiveMilliseconds;
  assert(Array.isArray(inputs) && inputs.every(input =>
    Number.isFinite(input.milliseconds) && input.milliseconds >= 0));
  assert(typeof query === 'number' && Number.isFinite(query) && query >= 0);
  return inputs.reduce((sum, input) => sum + input.milliseconds, 0) + query;
}

// Exported for failure-path tests; never creates a successful timing sample.
export async function closeRetainedSample(result: CloseSample, finalTask: number) {
  const started = performance.now();
  await result.close();
  assert.equal(result.cleanupHandle.status().pending, false);
  // Failed runs may not have published this task at all.
  const completion = result.completion(finalTask);
  if (completion) assert.equal(completion.retained, false);
  return performance.now() - started;
}

export async function runRetainedComparator(fixture: Fixture, contracts: Parameters<typeof managedCaseConfiguration>[1],
  database: string, directory: string, options: Options = {}) {
  assert(options && typeof options === 'object' && !Array.isArray(options), 'InvalidComparatorOptions');
  assert(Object.keys(options).every(key => ['resident', 'nativeMilliseconds',
    'localTaskMilliseconds', 'nativeTaskMilliseconds', 'localEligible',
    'estimateSource', 'observePlanner'].includes(key)),
    'UnknownComparatorOption');
  assert(options.localTaskMilliseconds === undefined ||
    Array.isArray(options.localTaskMilliseconds), 'InvalidTaskEstimates');
  assert(options.nativeTaskMilliseconds === undefined ||
    Array.isArray(options.nativeTaskMilliseconds), 'InvalidTaskEstimates');
  // Snapshot selection inputs before any await. These are estimates, never
  // measurements or permission to override a reservation/capacity refusal.
  const selection = Object.freeze({resident: options.resident ?? false,
    nativeMilliseconds: options.nativeMilliseconds ?? '1',
    ...(options.localTaskMilliseconds === undefined ? {} : {
      localTaskMilliseconds: Object.freeze([...options.localTaskMilliseconds])}),
    ...(options.nativeTaskMilliseconds === undefined ? {} : {
      nativeTaskMilliseconds: Object.freeze([...options.nativeTaskMilliseconds])}),
    ...(options.localEligible === undefined ? {} : {
      localEligible: options.localEligible}),
    ...(options.estimateSource === undefined ? {} : {estimateSource: options.estimateSource})});
  assert.equal(typeof selection.resident, 'boolean', 'InvalidResidentSelection');
  assert(options.observePlanner === undefined || typeof options.observePlanner === 'boolean',
    'InvalidPlannerObservation');
  assert(typeof selection.nativeMilliseconds === 'string' &&
    /^(0|[1-9][0-9]*)$/.test(selection.nativeMilliseconds) &&
    BigInt(selection.nativeMilliseconds) <= 2147483647n, 'InvalidNativeEstimate');
  const config = managedCaseConfiguration(fixture, contracts, database, directory);
  const taskRates = [selection.localTaskMilliseconds, selection.nativeTaskMilliseconds];
  assert(selection.localEligible === undefined ||
    typeof selection.localEligible === 'boolean', 'InvalidLocalEligibility');
  assert(selection.localEligible !== false || taskRates[0] === undefined,
    'IneligibleLocalCannotHaveMeasuredRates');
  assert(taskRates.every(value => value === undefined) ||
    (selection.localEligible === false ? taskRates[0] === undefined &&
      taskRates[1] !== undefined : taskRates.every(value => value !== undefined)) &&
    taskRates.filter(value => value !== undefined).every(value =>
      Array.isArray(value) && value.length === config.finalTask &&
      value.every(item => typeof item === 'string' && /^(0|[1-9][0-9]*)$/.test(item) &&
        BigInt(item) <= 2147483647n)), 'InvalidTaskEstimates');
  assert(taskRates[0] === undefined ||
    typeof selection.estimateSource === 'string' &&
      /^sha256:[0-9a-f]{64}$/.test(selection.estimateSource),
  'MissingEstimateEvidence');
  assert(taskRates[0] !== undefined || selection.localEligible === false ||
    selection.estimateSource === undefined,
    'UnusedEstimateEvidence');
  assert(selection.localEligible !== false ||
    typeof selection.estimateSource === 'string' &&
      /^sha256:[0-9a-f]{64}$/.test(selection.estimateSource),
  'MissingEligibilityEvidence');
  const input = Object.freeze({...config.input, resident: selection.resident,
    nativeMilliseconds: selection.nativeMilliseconds,
    ...(options.observePlanner === undefined ? {} : {observePlanner: options.observePlanner}),
    ...(taskRates[1] === undefined ? {} : {
      ...(taskRates[0] === undefined ? {} : {localTaskMilliseconds: taskRates[0]}),
      nativeTaskMilliseconds: taskRates[1]}),
    ...(selection.localEligible === undefined ? {} : {
      localEligible: selection.localEligible})});
  const expected = fixture.identity(); // Independent oracle, not timed product work.
  const memory = sampleControllerMemory();
  let result: ExampleRun | undefined, cleanupMs: number | undefined;
  let report;
  try {
    const started = performance.now();
    const host = await createManagedExampleHost(config.limits);
    let memoryReport: ReturnType<typeof memory.stop>, elapsed: number;
    try {
      result = await host.run(input, {run: fixture.id, childLimits: config.childLimits},
        AbortSignal.timeout(config.timeoutMs));
      elapsed = performance.now() - started;
    } finally { memoryReport = memory.stop(); }
    assert.equal(memoryReport.status, 'observed');
    // The fixed worker serializes its example report through the generic process-frame port.
    const child = result.report as unknown as WorkerReport;
    assert.equal(child.status, 'host-tasks-completed', JSON.stringify(child));
    assert.equal(result.process().exited, true);
    const completion = result.completion(config.finalTask);
    assert.equal(completion?.retained, true);
    assert(completion);
    const descriptor = completion.descriptor;
    assert.equal(descriptor.rows_cid, expected.rowsCid);
    assert.equal(descriptor.rows, expected.rows);
    assert.equal(child.completed.length, config.finalTask);
    assert(child.completed.every(task => task.outputRepresentation === 'retained-file'));
    const completedRun = result;
    const descriptors = child.completed.map(({task}) => {
      const value = completedRun.completion(task)?.descriptor;
      assert(value, 'MissingComparatorCompletionDescriptor');
      return value;
    });
    const warmMs = child.completed.reduce((sum, task) =>
      sum + warmTaskMilliseconds(task), 0);
    const acquisition = child.acquisition_diagnostics;
    assert(acquisition && [...semanticKeys, ...guardKeys].every(key =>
      Number.isSafeInteger(acquisition[key]) && acquisition[key] >= 0));
    const compute = child.completed.map(task => task.phases);
    assert(compute.every(value => value && [...semanticKeys, ...guardKeys, ...comparisonKeys].every(key =>
      Number.isSafeInteger(value[key]) && value[key] >= 0)),
    JSON.stringify(compute));
    const computeTotal = (key: Domain) => compute.reduce((total, value) => total + value[key], 0);
    const sum = (key: AcquisitionDomain) => acquisition[key] + computeTotal(key);
    const receiptBytes = child.acquisition_evidence.observation.actual_access.received_bytes;
    const outputBytes = descriptors.reduce((total, value) =>
      total + value.bytes, 0);
    const inputs = child.completed.flatMap(task =>
      task.phases.inputs ?? []);
    const observedInputWork = Object.freeze({
      parentPreparationCalls: result.phases.parentPreparationCalls,
      parentTaskManifestCalls: result.phases.parentTaskManifestCalls,
      workerPreparationCalls:
        child.preparation_diagnostics?.applicationPrepareCalls,
      reportedDirectInputScans: compute.reduce((total, phase) =>
        total + (phase.directInputScans ?? 0), 0),
      directScanReportingTasks: compute.filter(phase =>
        Number.isSafeInteger(phase.directInputScans)).length,
      reportedReusedInputValues: compute.reduce((total, phase) =>
        total + (phase.reusedInputValues ?? 0), 0),
      verifiedFileReads: inputs.reduce((total, input) =>
        total + (input.nativeFileReads ?? 0), 0),
      verifiedFileReadBytes: inputs.reduce((total, input) =>
        total + (input.fileBytes ?? 0), 0),
      logicalInputCidPasses: inputs.reduce((total, input) =>
        total + (input.logicalCidPasses ?? 0), 0),
      physicalIntegrityPasses: inputs.reduce((total, input) =>
        total + (input.physicalIntegrityPasses ?? 0), 0),
      completedOutputBytes: outputBytes,
    });
    const measuredGuardWork = sum('measuredGuardWork');
    const measuredGuardBytes = sum('measuredGuardBytes');
    const measuredGuardNodes = sum('measuredGuardNodes');
    const reusedGuardWork = sum('reusedGuardWork');
    const reusedGuardBytes = sum('reusedGuardBytes');
    const reusedGuardNodes = sum('reusedGuardNodes');
    const accounting = Object.freeze({
      nativeSemanticRows: sum('nativeSemanticRows'),
      nativeSemanticCells: sum('nativeSemanticCells'),
      nativeSemanticBytes: sum('nativeSemanticBytes'),
      jsMaterializedCells: sum('jsMaterializedCells'),
      identityPasses: 1 + descriptors.length,
      identityPreimageBytes: receiptBytes + outputBytes,
      retainedStoreBytes: receiptBytes + outputBytes,
      measuredGuardWork,
      measuredGuardBytes,
      measuredGuardNodes,
      reusedGuardWork,
      reusedGuardBytes,
      reusedGuardNodes,
      logicalGuardWork: measuredGuardWork + reusedGuardWork,
      logicalGuardBytes: measuredGuardBytes + reusedGuardBytes,
      logicalGuardNodes: measuredGuardNodes + reusedGuardNodes,
      comparisonWork: computeTotal('comparisonWork'),
      comparisonBytes: computeTotal('comparisonBytes'),
      comparisonNodes: computeTotal('comparisonNodes'),
      logicalCidPasses: inputs.reduce((total, value) =>
        total + (value.logicalCidPasses ?? 0), 0),
      physicalIntegrityPasses: inputs.reduce((total, value) =>
        total + (value.physicalIntegrityPasses ?? 0), 0),
      nativeFileReads: inputs.reduce((total, value) =>
        total + (value.nativeFileReads ?? 0), 0),
      domains: Object.freeze({
        nativeSemanticBytes:
          'JSON transport actually supplied to bounded semantic admission',
        retainedStoreBytes:
          'canonical row-array bytes written to retained holdings',
        identity:
          'canonical row-array preimages actually hashed',
        logicalGuard:
          'measured values plus charged reuse for each consumer',
        comparison:
          'predicate measurement for exact input and consumer occurrence',
      }),
    });
    report = {comparator: 'retained-actql', scope: 'managed-host-cycle-diagnostic',
      caseId: fixture.id, executionMs: elapsed, expectedRowsCid: expected.rowsCid,
      warmMs,
      selection, selectionHash: hash(JSON.stringify(selection)),
      plannerObservationEnabled: options.observePlanner === true,
      rows: expected.rows, programHash: hash(config.input.programText),
      parameterHash: hash(config.input.parameterText), environmentCid: config.input.environmentCid,
      sourceDefinitionHash: hash(fixture.createSourceSql),
      acquisitionEvidence: child.acquisition_evidence,
      acquisitionEvidenceMetadata: productAcquisitionMetadata(
        fixture,
        child.acquisition_evidence,
      ),
      accounting,
      observedInputWork,
      hostPhases: result.phases,
      workerPreparationDetails: child.preparation_diagnostics,
      completionDescriptors: descriptors,
      controlMemory: memoryReport, controlTransport: result.process().transport,
      usage: usage(host.usage()), storage: result.storageUsage(), tasks: child.completed,
      explanation: child.explanation,
      plannerObservations: child.planner_observations,
      includes: ['Host-preparation', 'child-start', 'acquisition', 'Compute',
        'required-identities', 'independent-holding', 'child-exit'],
      excludes: ['build', 'source-setup', 'independent-oracle', 'fresh-reader'],
    };
  } finally {
    memory.stop();
    if (result) {
      cleanupMs = await closeRetainedSample(result, config.finalTask);
    }
  }
  assert(report && cleanupMs !== undefined, 'MissingRetainedComparatorCompletion');
  return Object.freeze({...report, cleanupMs, status: 'completed' as const});
}
