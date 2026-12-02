import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {existsSync} from 'node:fs';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {performance} from 'node:perf_hooks';
import {promisify} from 'node:util';
import {managedCaseConfiguration, nativeRegisteredResidentOffer} from
  './managed-configuration.mjs';
import {nativeOwnerObservations, admitNativeOwnerObservations} from './native-owner-observations.mjs';
import type {NativeUsage} from './native-owner-observations.mjs';
import {admitNativePhysicalPhases, nativePreparationObservations} from './native-physical-phases.mjs';
import {nativeResidentEstimateArguments} from './native-resident-estimates.mjs';
import {registeredLocalEligibility} from './candidate-eligibility.mjs';
import {workloads} from './fixtures.mjs';
import type {retainedCase} from './fixtures.mjs';
import {admitNativeDiagnosticLedgerUsage} from './native-ledger-usage.mjs';
import {productAcquisitionMetadata} from
  '../../adapters/connectors/duckdb/node/bench/equivalent-acquisition-metadata.mjs';
import type {AcquisitionEvidence} from '../../adapters/connectors/duckdb/node/bench/equivalent-acquisition-metadata.mjs';

type Fixture = ReturnType<typeof retainedCase>;
type ProductInput = {root: string; fixture: Fixture; database: string; directory: string;
  nativeMs?: string; localRates?: readonly string[]; nativeRates?: readonly string[];
  residentPolicy?: boolean; stopAfterTask?: number; phaseObserver?: boolean; sourceReadOnly?: boolean;
  residentEstimates?: unknown; attemptCap?: number};
type Invocation = Awaited<ReturnType<typeof prepareNativeDirectProduct>> & {environment?: NodeJS.ProcessEnv};
type PhaseEvent = NonNullable<Parameters<typeof admitNativePhysicalPhases>[0]['events']>[number];
type NativeAcquisition = Record<'guard_work' | 'guard_bytes' | 'guard_nodes' | 'comparison_work' |
  'comparison_bytes' | 'comparison_nodes' | 'comparison_rows', number>;
type NativeTerminal = {rows_cid: string; task_count: number; execution_us: number; cleanup_us: number;
  acquisition: NativeAcquisition; acquisition_evidence: AcquisitionEvidence; usage: NativeUsage & Record<string, number>};
type Execution = ReturnType<typeof readNativeDirectProductExecution>;

// The caller prepares a registered source before the process-cold interval.
// The binary performs application admission, planning, execution, retention,
// downstream reads, and confirmed release inside that interval.
// The resident DuckDB profile is offered from the same product selection as
// the Node managed product leg, for every case alike; the portable strategy
// still selects where it is used. An explicit residentPolicy is a diagnostic
// override only.
export async function prepareNativeDirectProduct({root, fixture, database,
  directory, nativeMs = '1000', localRates, nativeRates,
  residentPolicy = nativeRegisteredResidentOffer, stopAfterTask, phaseObserver = false,
  sourceReadOnly = true,
  residentEstimates,
  attemptCap = 12}: ProductInput) {
  assert(existsSync(database), 'NativeProductSourceUnavailable');
  assert(typeof residentPolicy === 'boolean', 'InvalidNativeResidentPolicy');
  assert(typeof phaseObserver === 'boolean', 'InvalidNativePhaseObserver');
  assert(typeof sourceReadOnly === 'boolean', 'InvalidNativeSourceReadOnly');
  assert(residentEstimates === undefined || residentPolicy,
    'NativeResidentEstimatesWithoutOffers');
  const residentArguments = nativeResidentEstimateArguments(residentEstimates,
    fixture.workload === workloads[1] ? 4 : 3);
  assert(Number.isSafeInteger(attemptCap) && attemptCap > 0 && attemptCap <= 12,
    'InvalidNativeDiagnosticAttemptCap');
  const text = (path: string) => readFile(join(root, path), 'utf8');
  const contracts = {
    adoptedText: await text('adapters/connectors/duckdb/node/contracts/adopted-relation.json'),
    query: await text('spec/contracts/actql-query-acquisition.json'),
    evidence: await text('spec/contracts/actql-query-process-evidence.json'),
    receipts: await text('spec/contracts/actql-query-two-receipt.json'),
  };
  const {input, limits, finalTask} = managedCaseConfiguration(
    fixture, contracts, database, directory,
  );
  const adopted: {registry: unknown; values: unknown; fragment: unknown} = JSON.parse(input.adoptedText);
  const files = {
    'program.json': input.programText,
    'environment.json': input.environmentText,
    'environment.cid': input.environmentCid,
    'parameters.json': input.parameterText,
    'registry.json': JSON.stringify(adopted.registry),
    'values.json': JSON.stringify(adopted.values),
    'fragment.json': JSON.stringify(adopted.fragment),
    'query.json': input.query,
    'evidence.json': input.evidence,
    'two-receipt.json': input.receipts,
  };
  for (const [name, content] of Object.entries(files)) {
    await writeFile(join(directory, name), content);
  }
  const retainedTaskRoot = join(directory, 'retained-task');
  await mkdir(retainedTaskRoot, {mode: 0o700});
  const library = join(root, 'adapters/connectors/duckdb/node/node_modules/@duckdb',
    `node-bindings-${process.platform}-${process.arch}`,
    process.platform === 'darwin' ? 'libduckdb.dylib' : 'libduckdb.so');
  assert(existsSync(library), `NativeProductDuckDBUnavailable:${library}`);
  const buildProfile = process.env.ACTQL_NATIVE_PROBE_PROFILE === 'debug'
    ? 'debug' : 'release';
  const binary = join(root, `_build/native/${buildProfile}/build/cmd/native_retained_case_probe`,
    'native_retained_case_probe.exe');
  assert(existsSync(binary), 'NativeProductReleaseArtifactUnavailable');
  const data = input.dataProfile;
  const localEligible = registeredLocalEligibility(fixture).eligible;
  const expected = fixture.identity();
  return Object.freeze({binary, expected, finalTask, localEligible,
    executionCap: limits.execution_bytes, retainedCap: limits.retained_bytes,
    attemptCap, phaseObserver, sourceReadOnly,
    arguments: Object.freeze([
      '--application-root', directory,
      '--database', database,
      '--duckdb-library', library,
      '--retained-task-root', retainedTaskRoot,
      '--expected-cid', expected.rowsCid,
      '--expected-tasks', String(finalTask),
      '--native-ms', nativeMs,
      '--attempt-cap', String(attemptCap),
      '--stop-after-task', stopAfterTask === undefined ? '-' : String(stopAfterTask),
      '--local-eligible', String(localEligible),
      '--resident-policy', String(residentPolicy),
      '--source-read-only', String(sourceReadOnly),
      ...(phaseObserver ? ['--phase-observer', 'true'] : []),
      ...residentArguments,
      '--local-task-ms', localRates?.join(',') ?? '-',
      '--native-task-ms', nativeRates?.join(',') ?? '-',
      '--source-rows', String(data.source_rows),
      '--task-rows', String(data.task_rows),
      '--columns', String(data.columns),
      '--value-bytes', String(data.value_bytes),
      '--wire-bytes', String(data.wire_bytes),
      '--value-nodes', String(data.value_nodes),
      '--text-bytes', String(data.text_bytes),
      '--work', String(data.work),
      '--entries', String(data.entries),
      '--batch-bytes', String(data.batch_bytes),
      '--planning-work', String(limits.planning_work),
      '--transfer-cap', String(limits.transfer_bytes),
      '--retained-cap', String(limits.retained_bytes),
      '--execution-cap', String(limits.execution_bytes),
    ])});
}

export async function executeNativeDirectProduct(invocation: Invocation, {root, timeoutMs}: {root: string; timeoutMs: number}) {
  const started = performance.now();
  const {stdout, stderr} = await promisify(execFile)(invocation.binary,
    invocation.arguments, {cwd: root, timeout: timeoutMs, maxBuffer: 1024 * 1024, env: {...process.env, ACTQL_NATIVE_HOST_PROFILE_SETTINGS: undefined, ...invocation.environment}});
  const processCycleMs = performance.now() - started;
  return readNativeDirectProductExecution(invocation, {stdout, stderr, processCycleMs});
}

// Independent consumers reconstruct the same admitted observations from the
// immutable raw stream. This entry point never executes a binary or a Source.
export function readNativeDirectProductExecution(invocation: Invocation,
  {stdout, stderr, processCycleMs}: {stdout: string; stderr: string; processCycleMs: number}) {
  const record: NativeTerminal = JSON.parse(stdout.trim().split('\n').at(-1)!);
  assert.equal(record.rows_cid, invocation.expected.rowsCid,
    'NativeProductResultMismatch');
  assert.equal(record.task_count, invocation.finalTask,
    'NativeProductTaskCountMismatch');
  const taskIntervals = stdout.split('\n')
    .filter(line => line.startsWith('task-elapsed-us:'))
    .map(line => {
      const match = /^task-elapsed-us:([1-9][0-9]*):(0|[1-9][0-9]*)$/.exec(line);
      assert(match, 'InvalidNativeProductTaskInterval');
      return {task: Number(match[1]), elapsedMicroseconds: Number(match[2]),
        elapsedMilliseconds: Number(match[2]) / 1000};
    });
  assert.deepEqual(taskIntervals.map(value => value.task),
    Array.from({length: invocation.finalTask}, (_, index) => index + 1));
  const schemaLine=stdout.split('\n').find(line=>line.startsWith('result-schema-fields:'));
  const resultSchemaFields: string[] | null=schemaLine?JSON.parse(schemaLine.slice('result-schema-fields:'.length)):null;
  return Object.freeze({record, taskIntervals, stdout, resultSchemaFields,
    preparation: nativePreparationObservations(stdout, invocation.sourceReadOnly),
    ownerObservations: nativeOwnerObservations(stdout),
    selections: stdout.split('\n').filter(line => line.startsWith('selection:')),
    taskUsages: stdout.split('\n').filter(line => line.startsWith('task-usage:')),
    taskMeasurementScopes: stdout.split('\n')
      .filter(line => line.startsWith('task-measurement-scope:')),
    taskHoldings: stdout.split('\n').filter(line => line.startsWith('task-holding:')),
    taskResidents: stdout.split('\n').filter(line => line.startsWith('task-resident:')),
    physicalPhaseEvents: stdout.split('\n').filter(line => line.startsWith('physical-phase-event:'))
      .map<PhaseEvent>(line => JSON.parse(line.slice('physical-phase-event:'.length))),
    processCycleMs, stderr});
}

export function admitNativeDirectProduct(fixture: Fixture, invocation: Invocation, execution: Execution,
  {cleanupRetry = false} = {}) {
  const {record, taskIntervals, selections} = execution;
  const expectedTasks = fixture.workload === workloads[1] ? 4 : 3;
  assert.equal(invocation.finalTask, expectedTasks);
  assert.equal(record.rows_cid, fixture.identity().rowsCid);
  assert.equal(record.task_count, expectedTasks);
  for (const key of ['execution_us', 'cleanup_us'] as const) {
    assert(Number.isSafeInteger(record[key]) && record[key] >= 0,
      `InvalidNativeProductInterval:${key}`);
  }
  admitNativeDiagnosticLedgerUsage(record.usage);
  for (const key of ['guard_work', 'guard_bytes', 'guard_nodes',
    'comparison_work', 'comparison_bytes', 'comparison_nodes',
    'comparison_rows'] as const) {
    assert(Number.isSafeInteger(record.acquisition?.[key]) &&
      record.acquisition[key] >= 0, `InvalidNativeProductAcquisition:${key}`);
  }
  assert.equal(record.acquisition.comparison_rows, fixture.rows);
  // Each usage states its scope: DuckDB attempts measure input and output
  // values; the bounded Local provider reports only its own work, with zero
  // bytes and nodes. The two are never compared as the same quantity.
  const scopes = new Map(execution.taskMeasurementScopes.map(line => {
    const match = /^task-measurement-scope:([1-9][0-9]*):(input-output-values|provider-work)$/.exec(line);
    assert(match, 'InvalidNativeProductMeasurementScope');
    return [Number(match[1]), match[2]];
  }));
  assert.equal(scopes.size, execution.taskMeasurementScopes.length,
    'InvalidNativeProductMeasurementScope');
  const taskUsages = execution.taskUsages.map(line => {
    const match = /^task-usage:([1-9][0-9]*):((?:0|[1-9][0-9]*):){5}(?:0|[1-9][0-9]*)$/.exec(line);
    assert(match, 'InvalidNativeProductTaskUsage');
    const [task, measurementWork, measurementBytes, measurementNodes,
      comparisonWork, comparisonBytes, comparisonNodes] =
      line.slice('task-usage:'.length).split(':').map(Number);
    assert([task, measurementWork, measurementBytes, measurementNodes,
      comparisonWork, comparisonBytes, comparisonNodes].every(value =>
      Number.isSafeInteger(value) && value >= 0), 'InvalidNativeProductTaskUsage');
    const measurementScope = scopes.get(task);
    assert(measurementScope, 'InvalidNativeProductMeasurementScope');
    if (measurementScope === 'provider-work') {
      assert(measurementWork > 0 && measurementBytes === 0 &&
        measurementNodes === 0 && comparisonWork === 0 &&
        comparisonBytes === 0 && comparisonNodes === 0,
      'InvalidNativeProductProviderWork');
    }
    return {task, measurementScope, measurementWork, measurementBytes,
      measurementNodes, comparisonWork, comparisonBytes, comparisonNodes};
  });
  const taskHoldings = execution.taskHoldings.map(line => {
    const match = /^task-holding:([1-9][0-9]*):(0|[1-9][0-9]*):(sha256:[0-9a-f]{64}):(0|[1-9][0-9]*)$/.exec(line);
    assert(match, 'InvalidNativeProductTaskHolding');
    return {task: Number(match[1]), rows: Number(match[2]),
      rowsCid: match[3], bytes: Number(match[4])};
  });
  const ids = Array.from({length: expectedTasks}, (_, index) => index + 1);
  assert.deepEqual(taskIntervals.map(value => value.task), ids);
  assert.deepEqual(taskUsages.map(value => value.task), ids);
  assert.deepEqual(taskHoldings.map(value => value.task), ids);
  const cardinalities: {a: number; b: number; join?: number; count?: number; c?: number} = fixture.cardinalities;
  assert.deepEqual(taskHoldings.map(value => value.rows),
    fixture.workload === workloads[1]
      ? [cardinalities.a, cardinalities.b,
        cardinalities.join, cardinalities.count]
      : [cardinalities.a, cardinalities.b,
        cardinalities.c]);
  assert.equal(taskHoldings.at(-1)!.rowsCid, fixture.identity().rowsCid);
  const acquisitionEvidenceMetadata = productAcquisitionMetadata(
    fixture, record.acquisition_evidence);
  const selected = new Map(selections.map(line => {
    const match = /^selection:([1-9][0-9]*):(local|duckdb)$/.exec(line);
    assert(match, 'InvalidNativeProductSelection');
    return [Number(match[1]), match[2]];
  }));
  assert.equal(selected.size, expectedTasks);
  const acquisitionChoices = execution.ownerObservations.acquisitionChoices;
  assert.equal(acquisitionChoices.length, 1, 'MissingNativeAcquisitionChoice');
  const acquisitionChoice = acquisitionChoices[0];
  assert.equal(acquisitionChoice.host, 'native');
  assert.deepEqual(acquisitionChoice.provided, ['native']);
  assert.equal(acquisitionChoice.registration, 'duckdb');
  assert(['HostPreferred', 'EstimatedFastest'].includes(acquisitionChoice.reason),
    'NativeAcquisitionChoiceWithoutProposal');
  assert.equal(acquisitionChoice.capacityScope, 'declared receiver, not physical heap');
  const ownerCorrespondence = admitNativeOwnerObservations(
    execution.ownerObservations, taskHoldings, ids.map(task => selected.get(task)),
    record.usage, invocation.retainedCap);
  assert(ownerCorrespondence.observations.owners.every(owner =>
    BigInt(owner.reservedExecutionBytes) <= invocation.executionCap &&
    owner.attempts <= invocation.attemptCap),
  'NativeOwnerExceedsDeclaredExecutionCap');
  const physicalPhases = invocation.phaseObserver
    ? admitNativePhysicalPhases({events: execution.physicalPhaseEvents,
      ownerCorrespondence, taskIntervals, cleanupMicroseconds: record.cleanup_us,cleanupRetry}) : undefined;
  assert(invocation.phaseObserver || execution.physicalPhaseEvents.length === 0,
    'UnexpectedNativePhysicalPhaseObserver');
  return Object.freeze({record, taskIntervals, taskUsages, taskHoldings,
    acquisitionChoice, ownerCorrespondence, physicalPhases, preparation: execution.preparation,
    selections, selected: ids.map(task => selected.get(task)),
    acquisitionEvidenceMetadata,
    executionMs: record.execution_us / 1000,
    cleanupMs: record.cleanup_us / 1000,
    warmMs: taskIntervals.reduce((sum, value) =>
      sum + value.elapsedMilliseconds, 0),
    processCycleMs: execution.processCycleMs});
}
