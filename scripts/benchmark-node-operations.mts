// Run only against a separately prepared, source-qualified ordinary installation.
// No preload, package preparation, product overlay, internal Host port or resend.
import assert from 'node:assert/strict';
import {randomBytes, randomUUID} from 'node:crypto';
import {appendFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {arch, platform, release, cpus, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {assessLatency, recordOperationMeasurements, calibratedLatencyTarget, collectOperationSamples,
  assessPriorityTransition, priorityTransitionTarget} from './operation-performance.mjs';

import {hash, nodeBenchmarkFailure, nodeBenchmarkInstrumentation, verifyNodeBenchmarkPackages,
  nodeOperationProtocol, nodePriorityProtocol, nodeWarmProtocol, nodeWarmSmallQueryFixtures, type BenchmarkPackageManifest}
  from './node-benchmark-evidence.mjs';
export {nodeBenchmarkFailure, verifyNodeBenchmarkPackages, nodeWarmSmallQueryFixtures,
  nodeOperationProtocol, nodePriorityProtocol, nodeUsedMaterialProtocol, nodeWarmProtocol}
  from './node-benchmark-evidence.mjs';

import type {Execution, LocalSession, ResultReference, RunReference} from '@actql/node';
import type {HostObservationConnection, ObservationContext, ObservationRecord,
  createHostObservationConnection as createPublicObservationConnection} from '@actql/local-node/observation';

type WarmMode = 'diagnostic' | 'final' | 'record-only';
type BenchmarkOptions = {manifestPath: string; consumer: string; output: string; controlsPath: string};
type WarmOptions = BenchmarkOptions & {mode?: WarmMode};
type PriorityOptions = BenchmarkOptions & {mode?: 'diagnostic' | 'final'; resourceObservations?: string; rowObservations?: string};
type CliOptions = WarmOptions & Partial<PriorityOptions> & {selection?: 'priority-transition'};
type BenchmarkControls = {sourceSha: string; cohortSha256: string; environment: Record<string, unknown>;
  historyProtocolSha256: string; load: string; comparison?: unknown; comparisonMatches?: Record<string, unknown>;
  comparisonSettings?: unknown; resultStorageMatches?: Record<string, unknown>;
  priorityConditions?: Partial<Record<'noCompetingLargeBuild' | 'guaranteesUnchanged', boolean>>};
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type BenchmarkSource = BenchmarkPackageManifest & {sourceSha: string};
type FunctionalRow = {operation: string; completed: boolean; expectedSha256: string; actualSha256?: string; fixtureSha256?: string};
type ReportIdentity = {sourceSha: string; cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type LatencyCase = Parameters<typeof assessLatency>[0];
type ExchangeReport<Series extends LatencyCase> = ReportIdentity & {
  mode: WarmMode; ordinaryPackageManifest: string; observedEnvironment: unknown; load: string; qualification: string;
  latency: Series[]; functional: Omit<ReportIdentity, 'sourceSha'> & {rows: FunctionalRow[]};
  cleanup: {closed: boolean; failure?: Failure; wallNs?: number};
  firstFailure?: {operation: string} & Failure;
  installedPayloadsUnchanged?: boolean; packageFailure?: string; stoppedAt?: string; fullAcceptance?: false;
};
type WarmQuery = (typeof nodeWarmSmallQueryFixtures)[number];
type WarmSeries = LatencyCase & {
  query?: WarmQuery;
  hostId: string;
  executableSha256: string;
  expectedSha256?: string;
  comparisonMatch?: unknown;
  comparisonSettings?: unknown;
  resultStorageMatch?: unknown;
};
type WarmReport = ExchangeReport<WarmSeries> & {
  historyProtocol: ReturnType<typeof nodeWarmProtocol> | ReturnType<typeof nodeOperationProtocol>;
  diagnosticFindings: string[]; comparison?: unknown; originalRun?: RunReference;
  initialOpenAndResultNs?: number; initialLatencyExceeded?: boolean;
  assessments?: ReturnType<typeof assessLatency>[]; measurements?: ReturnType<typeof recordOperationMeasurements>[];
};
type QueryFixture = {text: string; expected: readonly unknown[]};
type QueryIdentity = {publicOperationId?: string; querySha256?: string; expectedSha256?: string; actualSha256?: string;
  runRefSha256?: string; resultRefSha256?: string};
type OriginalQuery = {execution: Execution; runRef: RunReference; resultRef: ResultReference; expected: readonly unknown[];
  expectedSha256: string; runRefSha256: string; resultRefSha256: string};
type SelectedOperation = {publicOperationId?: string; traceId: string; spanId: string; runDefinitionCid?: string;
  runRefSha256?: string; completed?: boolean; observationSequence?: number};
type Observer = HostObservationConnection & {close(): unknown};
type ObserverStatus = ReturnType<Observer['status']>;
type ObservationReport<Operation, Row> = Omit<ReportIdentity, 'sourceSha'> & {
  scope: string;
  status: 'failed' | 'incomplete' | 'passed';
  operations: Operation[];
  records: Row[];
  beforeClose: ObserverStatus;
  afterClose: ObserverStatus;
  failures: {message: string}[];
  missing: string[];
  qualification: string;
};
type PrioritySeries = Omit<LatencyCase, 'samples'> & {
  hostId: string;
  publicWorkload: {kind: string} & (
    {fixtures: {querySha256: string; expectedSha256: string}[]} |
    {originals: {runRefSha256: string; resultRefSha256: string; expectedSha256: string}[]}
  );
  samples: readonly (LatencyCase['samples'][number] & QueryIdentity)[];
};
type InitialQuery = QueryIdentity & {
  pid: number;
  hostId: string;
  stateId: string;
  completed: boolean;
  verified: boolean;
};
type PriorityReport = ExchangeReport<PrioritySeries> & {
  executionPath: string; selection: string; historyProtocol: ReturnType<typeof nodePriorityProtocol>;
  priorityConditions: Partial<Record<'noCompetingLargeBuild' | 'guaranteesUnchanged' | 'startedHost', boolean>>;
  publicCallAttempts: {sql: number; savedResultAll: number};
  moduleImportAndOpen?: NodeJS.CpuUsage & {wallNs: number; cpuScope: string};
  firstQuery?: InitialQuery; savedOriginals?: Pick<OriginalQuery, 'runRef' | 'resultRef' | 'expected'>[];
  managedRunObservations?: ObservationReport<SelectedOperation, ReturnType<typeof nodeManagedRunObservation>>;
  selectedRowObservations?: ObservationReport<SelectedOperation & {rowObservationSequences: number[]},
    ReturnType<typeof nodeSelectedRowObservation>>;
  priorityAssessment?: ReturnType<typeof assessPriorityTransition>;
};

export async function runNodeWarmBenchmark({manifestPath, consumer, output, controlsPath, mode = 'diagnostic'}: WarmOptions) {
  assert(['diagnostic', 'final', 'record-only'].includes(mode));
  consumer = resolve(consumer); output = resolve(output);
  const manifestBytes = await readFile(manifestPath), manifest: BenchmarkSource = JSON.parse(manifestBytes as unknown as string);
  const controls: BenchmarkControls = JSON.parse((await readFile(controlsPath)) as unknown as string);
  assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
  assert.equal(controls.sourceSha, manifest.sourceSha);
  assert.equal(controls.cohortSha256, hash(manifestBytes));
  const actualEnvironment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0].model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  for (const [key, value] of Object.entries(actualEnvironment)) assert.equal(controls.environment[key], value, key);
  const combined = nodeOperationProtocol(mode);
  const protocol = controls.historyProtocolSha256 === hash(Buffer.from(JSON.stringify(combined)))
    ? combined : nodeWarmProtocol(mode);
  assert.equal(controls.historyProtocolSha256, hash(Buffer.from(JSON.stringify(protocol))));
  assert(['isolated', 'concurrent'].includes(controls.load));
  const executableSha256 = hash(await readFile(process.execPath));
  const comparisonSeries = (operation: string, expected: unknown) => {
    const query = nodeWarmSmallQueryFixtures.find(row => row.operation === operation);
    return {operation, environmentSha256: hash(Buffer.from(JSON.stringify(actualEnvironment))),
      executableSha256, load: controls.load,
      fixtureSha256: query ? hash(Buffer.from(JSON.stringify(query))) : hash(Buffer.from('SELECT 1 AS id\n[{"id":1}]\n')),
      ...(expected === undefined ? {} : {expectedSha256: hash(Buffer.from(JSON.stringify(expected)))}),
      // These are independently stated workload/settings facts from the fixed
      // experiment, never copied from the profile's expected conditions.
      comparisonMatch: controls.comparisonMatches?.[operation], comparisonSettings: controls.comparisonSettings,
      resultStorageMatch: controls.resultStorageMatches?.[operation]};
  };
  if (mode === 'final') {
    const missing = nodeWarmProtocol(mode).operationOrder.flatMap(operation => {
      const query = nodeWarmSmallQueryFixtures.find(row => row.operation === operation);
      const expected = query?.expected ?? (operation === 'warm-status' ? undefined : [{id: 1}]);
      return calibratedLatencyTarget(comparisonSeries(operation, expected), controls.comparison)
        .missing.map(reason => `${operation}: ${reason}`);
    });
    assert.equal(missing.length, 0, `Final comparison profile incomplete before public open: ${missing.join('; ')}`);
  }
  const before = await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer);
  await mkdir(output, {mode: 0o700}); // An existing benchmark directory is never reused.
  const stateId = join(output, 'new-state'), hostId = randomUUID();
  const identity = {cohortSha256: hash(manifestBytes),
    fixtureSha256: hash(Buffer.from('SELECT 1 AS id\n[{"id":1}]\n')), hostId};
  const environmentSha256 = hash(Buffer.from(JSON.stringify(controls.environment)));
  const report: WarmReport = {sourceSha: manifest.sourceSha, cohortSha256: identity.cohortSha256, environmentSha256,
    historyProtocolSha256: controls.historyProtocolSha256, mode, ordinaryPackageManifest: manifestPath,
    observedEnvironment: actualEnvironment,
    ...(controls.comparison ? {comparison: controls.comparison} : {}),
    historyProtocol: protocol,
    load: controls.load, latency: [], diagnosticFindings: [], functional: {cohortSha256: identity.cohortSha256,
      environmentSha256, historyProtocolSha256: controls.historyProtocolSha256, rows: []}, cleanup: {closed: false},
    qualification: 'Selected warm public operations only. Other latency, structural, history, chunk and fault gates remain unmeasured.'};
  const save = () => writeFile(join(output, 'measurements.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  let client: LocalSession | undefined, original: Execution | undefined, primary: unknown, hasPrimary = false, active = 'ordinary public open and initial Result';
  const initial = process.hrtime.bigint();
  try {
    const {open} = await import(pathToFileURL(join(consumer, 'node_modules/@actql/node/index.mjs')).href) as typeof import('@actql/node');
    client = await open({stateDir: stateId});
    original = await client.startSource('SELECT 1 AS id', {format: 'sql', requestId: 'benchmark-original'});
    assert.equal((await original.wait()).status, 'succeeded');
    assert.deepEqual(await original.result('main').all(), [{id: 1}]);
    report.originalRun = original.ref;
    report.initialOpenAndResultNs = Number(process.hrtime.bigint() - initial);
    // This observation lacks close, so it is not a first-init percentile.
    // Diagnostic mode may still locate the separate saved-Result/status cost
    // after a slow SUCCESS. It never repeats an unknown or failed submission.
    report.initialLatencyExceeded = report.initialOpenAndResultNs > 200e6;
    if (report.initialLatencyExceeded) report.diagnosticFindings.push('initial operation exceeded 200ms; separate close/process evidence still required');
    if (report.initialLatencyExceeded && mode === 'final') report.stoppedAt = 'initial operation exceeded 200ms; final sampling not started';
    else {
      const baseline = await original.status();
      for (const operation of nodeWarmProtocol(mode).operationOrder) {
        active = operation;
        const query = nodeWarmSmallQueryFixtures.find(row => row.operation === operation);
        const expected = query?.expected ?? (operation === 'warm-status'
          ? {status: 'succeeded', revision: baseline.revision} : [{id: 1}]);
        const sampleIdentity = query ? {...identity,
          fixtureSha256: hash(Buffer.from(JSON.stringify(query)))} : identity;
        const comparison = comparisonSeries(operation, expected);
        const calibration = calibratedLatencyTarget(comparison, controls.comparison);
        let observed: unknown, observedFailure: unknown;
        const execute = async () => {
          try {
            if (query || operation === 'warm-select') {
              observed = await client!.sql(query?.text ?? 'SELECT 1 AS id',
                query?.parameters, query?.options).all();
              assert.deepEqual(observed, expected);
            } else if (operation === 'warm-result') {
              observed = await original!.result('main').all(); assert.deepEqual(observed, expected);
            } else {
              const state = await original!.status();
              observed = {status: state.status, revision: state.revision}; assert.deepEqual(observed, expected);
            }
          } catch (error) { observedFailure = error; throw error; }
        };
        const collected = await collectOperationSamples({operation, mode, identity: sampleIdentity, stateId, execute,
          ...(calibration.missing.length ? {} : {targetP95Ms: calibration.target.p95Ms}),
          emit: row => appendFile(join(output, 'samples.jsonl'), JSON.stringify({operation, ...row}) + '\n', {mode: 0o600})});
        const series = {...comparison, operation, mode, ...sampleIdentity, ...(query ? {query} : {}), environmentSha256,
          historyProtocolSha256: controls.historyProtocolSha256, ...nodeBenchmarkInstrumentation(), load: controls.load, ...collected};
        report.latency.push(series);
        report.functional.rows.push({operation, completed: collected.samples.every(row => row.verified),
          expectedSha256: hash(Buffer.from(JSON.stringify(expected))),
          ...(observed === undefined ? {} : {actualSha256: hash(Buffer.from(JSON.stringify(observed)))})});
        await save();
        if (collected.stoppedEarly) {
          const failed = collected.samples.find(row => row.verified !== true);
          if (failed) {
            report.firstFailure = {operation, ...nodeBenchmarkFailure(observedFailure)}; report.stoppedAt = operation; break;
          }
          report.diagnosticFindings.push(`${operation}: ${collected.stopReason}`);
          if (mode !== 'diagnostic') { report.stoppedAt = operation; break; }
        }
      }
    }
  } catch (error) {
    hasPrimary = true;
    primary = error;
    report.firstFailure = {operation: active, ...nodeBenchmarkFailure(error)};
  } finally {
    if (client) {
      const closeStart = process.hrtime.bigint();
      try { await client.close(); report.cleanup.closed = true; }
      catch (error) {
        if (!hasPrimary) {hasPrimary = true; primary = error;}
        report.cleanup.failure = nodeBenchmarkFailure(error);
      }
      report.cleanup.wallNs = Number(process.hrtime.bigint() - closeStart);
    }
    try { assert.deepEqual(await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer), before); report.installedPayloadsUnchanged = true; }
    catch (error) {
      if (!hasPrimary) {hasPrimary = true; primary = error;}
      report.packageFailure = nodeBenchmarkFailure(error).message;
    }
    report.assessments = mode === 'record-only' ? [] : report.latency.map(row => assessLatency(row, controls.comparison));
    if (mode === 'record-only' && !report.firstFailure && !hasPrimary && report.cleanup.closed === true) {
      report.measurements = report.latency.map(recordOperationMeasurements);
    }
    report.fullAcceptance = false;
    await save();
  }
  if (hasPrimary) throw primary;
  return report as WarmReport & Required<Pick<WarmReport, 'assessments' | 'fullAcceptance'>>;
}

// This is a smaller selection of the same ordinary public route, not a
// replacement for full performance acceptance or its SQLite comparison.
const managedRunScalarFields = Object.freeze([
  ...['planning_work', 'attempts', 'holdings', 'transfer_bytes', 'retained_bytes', 'execution_bytes']
    .map(key => `actql.resource.limit.${key}`),
  ...['planning', 'attempts', 'holdings', 'transferred', 'uncertain', 'reserved_transfer',
    'held_bytes', 'reserved_retention', 'reserved_execution', 'peak_retention']
    .map(key => `actql.resource.usage.${key}`),
]);
export function nodeManagedRunObservation(record: ObservationRecord) {
  assert.equal(record.version, 'actql-observation/0.1');
  assert.equal(record.operation, 'compute');
  assert.equal(record.event, 'resources_observed');
  assert.equal(record.attributes?.['actql.resource.scope'], 'managed-run-ledger');
  assert(Number.isSafeInteger(record.sequence) && record.sequence >= 0);
  assert.match(record.parent?.traceId ?? '', /^[a-f0-9]{32}$/u);
  assert.match(record.parent?.spanId ?? '', /^[a-f0-9]{16}$/u);
  const runDefinitionCid = record.attributes['actql.run.definition_cid'];
  assert.match(runDefinitionCid as string ?? '', /^sha256:[a-f0-9]{64}$/u);
  const scalars = Object.fromEntries(Object.entries(record.attributes)
    .filter(([key]) => /^actql\.resource\.(?:limit|usage)\./u.test(key)));
  assert.deepEqual(Object.keys(scalars).sort(), [...managedRunScalarFields].sort());
  for (const value of Object.values(scalars)) {
    assert.equal(typeof value, 'string'); assert.match(value as string, /^(?:0|[1-9][0-9]*)$/u);
    assert(BigInt(value as string) <= 9223372036854775807n);
  }
  return {version: record.version, operation: record.operation, event: record.event,
    sequence: record.sequence, traceId: record.parent!.traceId,
    spanId: record.parent!.spanId, runDefinitionCid, scalars};
}
export function nodeSelectedRowObservation(record: ObservationRecord) {
  assert.equal(record.version, 'actql-observation/0.1');
  assert.equal(record.operation, 'run');
  assert.equal(record.event, 'selected_rows_observed');
  assert(Number.isSafeInteger(record.sequence) && record.sequence >= 0);
  assert.match(record.parent?.traceId ?? '', /^[a-f0-9]{32}$/u);
  assert.match(record.parent?.spanId ?? '', /^[a-f0-9]{16}$/u);
  const a = record.attributes;
  assert.equal(a?.['actql.rows.owner'], 'request-journal');
  assert(['run-definition', 'request', 'mixed-selected'].includes(a['actql.rows.selection'] as string));
  assert.equal(a['actql.rows.kind'], 'run');
  assert.equal(a['actql.rows.coverage'], 'selected-returned');
  const returned = a['actql.rows.returned'] as number, unrelated = a['actql.rows.unrelated'] as number | undefined;
  assert(Number.isSafeInteger(returned) && returned >= 0);
  if (unrelated !== undefined) assert(Number.isSafeInteger(unrelated) && unrelated >= 0 && unrelated <= returned);
  const runDefinitionCid = a['actql.run.definition_cid'];
  if (runDefinitionCid !== undefined) assert.match(runDefinitionCid as string, /^sha256:[a-f0-9]{64}$/u);
  return {version: record.version, operation: record.operation, event: record.event,
    sequence: record.sequence, traceId: record.parent!.traceId, spanId: record.parent!.spanId,
    owner: a['actql.rows.owner'], selection: a['actql.rows.selection'], kind: 'run',
    coverage: 'selected-returned', returned,
    ...(unrelated === undefined ? {} : {unrelated}),
    ...(runDefinitionCid === undefined ? {} : {runDefinitionCid})};
}
export async function runNodePriorityBenchmark({manifestPath, consumer, output, controlsPath,
  mode = 'diagnostic', resourceObservations, rowObservations}: PriorityOptions) {
  const protocol = nodePriorityProtocol(mode, resourceObservations, rowObservations);
  consumer = resolve(consumer); output = resolve(output);
  const identify = (value: unknown) => hash(Buffer.from(JSON.stringify(value)));
  const bytes = await readFile(manifestPath), manifest: BenchmarkSource = JSON.parse(bytes as unknown as string);
  const controls: BenchmarkControls = JSON.parse((await readFile(controlsPath)) as unknown as string);
  assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
  assert.equal(controls.sourceSha, manifest.sourceSha);
  assert.equal(controls.cohortSha256, hash(bytes));
  const environment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0].model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  assert.deepEqual(controls.environment, environment);
  assert(['isolated', 'concurrent'].includes(controls.load));
  assert.equal(controls.historyProtocolSha256, identify(protocol));
  const before = await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer);
  await mkdir(output, {mode: 0o700});
  const stateId = join(output, 'new-state'), hostId = randomUUID();
  const binding = {cohortSha256: hash(bytes), environmentSha256: identify(environment),
    historyProtocolSha256: controls.historyProtocolSha256};
  const report: PriorityReport = {sourceSha: manifest.sourceSha, ...binding, executionPath: 'node-sdk',
    selection: 'priority-transition', mode, historyProtocol: protocol, observedEnvironment: environment,
    ordinaryPackageManifest: resolve(manifestPath), load: controls.load, latency: [],
    functional: {...binding, rows: []}, cleanup: {closed: false}, publicCallAttempts: {sql: 0, savedResultAll: 0},
    priorityConditions: {},
    qualification: 'Raw Node checkpoint selection only. Missing actual population/safety observations remain incomplete; no full acceptance or comparator claim.'};
  // Explicit experiment facts stay explicit. A successful package check cannot
  // invent quiet-machine, unchanged-guarantee or managed-resource observations.
  for (const key of ['noCompetingLargeBuild', 'guaranteesUnchanged'] as const) {
    if (typeof controls.priorityConditions?.[key] === 'boolean') report.priorityConditions[key] = controls.priorityConditions[key];
  }
  const save = () => writeFile(join(output, 'measurements.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  const originals: OriginalQuery[] = [], newRuns = new Set<string>(), newResults = new Set<string>();
  let client: LocalSession | undefined, observation: Observer | undefined, active = 'ordinary public open',
    observedFailure: unknown, context: ObservationContext | undefined;
  const observedOperations: SelectedOperation[] = [], resourceRecords: ReturnType<typeof nodeManagedRunObservation>[] = [],
    rowRecords: ReturnType<typeof nodeSelectedRowObservation>[] = [], resourceFailures: Failure[] = [];
  const resourceLimit = 1 + 2 * protocol.samplesPerOperation;
  const capture = <Result,>(row: QueryIdentity, runRef: RunReference | undefined, action: () => Promise<Result>) => {
    if (!resourceObservations && !rowObservations) return action();
    const selected: SelectedOperation = {publicOperationId: row.publicOperationId,
      traceId: randomBytes(16).toString('hex'), spanId: randomBytes(8).toString('hex')};
    observedOperations.push(selected); context = {traceId: selected.traceId, spanId: selected.spanId, traceFlags: 1};
    return (async () => {
      try {
        const result = await action();
        const ref = runRef ?? (result as {runRef: RunReference}).runRef;
        selected.runDefinitionCid = ref.runDefinitionCid; selected.runRefSha256 = identify(ref);
        selected.completed = true; return result;
      } finally {context = undefined;}
    })();
  };
  const attemptIdentity = (fixture: QueryFixture) => ({publicOperationId: randomUUID(),
    querySha256: identify(fixture.text), expectedSha256: identify(fixture.expected)});
  const query = (fixture: QueryFixture, row: QueryIdentity) => capture(row, undefined, async () => {
    report.publicCallAttempts.sql++;
    const pending = client!.sql(fixture.text), rows = await pending.all();
    row.actualSha256 = identify(rows);
    // Await the same ResultPromise for its public original; never submit again.
    const selected = await pending;
    assert.equal(selected.ref.resultName, 'main');
    assert.deepEqual(selected.ref.run, selected.execution.ref);
    row.runRefSha256 = identify(selected.execution.ref); row.resultRefSha256 = identify(selected.ref);
    assert.deepEqual(rows, fixture.expected);
    assert(!newRuns.has(row.runRefSha256) && !newResults.has(row.resultRefSha256),
      'New query reused an original Run or Result');
    newRuns.add(row.runRefSha256); newResults.add(row.resultRefSha256);
    return {execution: selected.execution, runRef: selected.execution.ref,
      resultRef: selected.ref, expected: fixture.expected, expectedSha256: row.expectedSha256!,
      runRefSha256: row.runRefSha256, resultRefSha256: row.resultRefSha256};
  });
  try {
    const openStart = process.hrtime.bigint(), openCpu = process.cpuUsage();
    if (resourceObservations || rowObservations) {
      const file = 'adapters/host-common/observation.mjs';
      assert(manifest.packages.some(pkg => pkg.name === '@actql/local-node' &&
        pkg.files.some(row => row.path === file)), 'Verified installed observation module required');
      const {createHostObservationConnection} = await import(pathToFileURL(
        join(consumer, 'node_modules/@actql/local-node', file)).href) as {
          createHostObservationConnection(options: Parameters<typeof createPublicObservationConnection>[0]): Observer;
        };
      observation = createHostObservationConnection({
        include: [...(resourceObservations ? ['compute'] as const : []), ...(rowObservations ? ['run'] as const : [])],
        measurements: {include: [...(resourceObservations ? ['resources'] as const : []), ...(rowObservations ? ['rows'] as const : [])]},
        ...(rowObservations ? {events: {level: 'diagnostic'}} : {}),
        currentContext: () => context, deliver: record => {
          try {
            if (resourceObservations && record.event === 'resources_observed') {
              assert(resourceRecords.length < resourceLimit, 'Resource observation buffer overflow');
              resourceRecords.push(nodeManagedRunObservation(record));
            }
            if (rowObservations && record.event === 'selected_rows_observed') {
              assert(rowRecords.length < 4096, 'Selected row observation buffer overflow');
              rowRecords.push(nodeSelectedRowObservation(record));
            }
          } catch (error) {
            if (resourceFailures.length < 16) resourceFailures.push(nodeBenchmarkFailure(error));
          }
        }});
    }
    const {open} = await import(pathToFileURL(join(consumer, 'node_modules/@actql/node/index.mjs')).href) as typeof import('@actql/node');
    client = await open({stateDir: stateId, ...(observation ? {installation: {observation}} : {})});
    report.moduleImportAndOpen = {wallNs: Number(process.hrtime.bigint() - openStart),
      ...process.cpuUsage(openCpu), cpuScope: 'collector-process-only'};
    assert.equal(client.info.stateDir, stateId);
    report.priorityConditions.startedHost = true;
    active = 'first-query-separate';
    const first = {...binding, ...attemptIdentity(protocol.firstQuery), pid: process.pid, hostId, stateId,
      completed: false, verified: false, cpuScope: 'collector-process-only'};
    const start = process.hrtime.bigint(), cpu = process.cpuUsage();
    try { await query(protocol.firstQuery, first); first.completed = first.verified = true; }
    finally {
      const used = process.cpuUsage(cpu);
      Object.assign(first, {wallNs: Number(process.hrtime.bigint() - start), cpuUserUs: used.user, cpuSystemUs: used.system});
      report.firstQuery = first;
    }
    for (const operation of ['warm-select', 'warm-result']) {
      active = operation;
      const fresh = operation === 'warm-select';
      const publicWorkload = fresh ? {kind: 'new-durable-run-result-rows', fixtures: protocol.queries.map(fixture =>
        ({querySha256: identify(fixture.text), expectedSha256: identify(fixture.expected)}))}
        : {kind: 'saved-original-result-rows', originals: originals.map(({runRefSha256, resultRefSha256, expectedSha256}) =>
          ({runRefSha256, resultRefSha256, expectedSha256}))};
      const identity: typeof binding & QueryIdentity & {hostId: string; fixtureSha256: string} = {...binding, hostId, fixtureSha256: identify(publicWorkload)};
      const execute = async (iteration: number) => {
        // A failed new attempt must not inherit the previous successful Run's
        // identities merely because the sampler uses the same private object.
        for (const key of ['runRefSha256', 'resultRefSha256', 'actualSha256'] as const) delete identity[key];
        if (!fresh) identity.publicOperationId = randomUUID();
        try {
          if (fresh) {
            const fixture = protocol.queries[iteration]; Object.assign(identity, attemptIdentity(fixture));
            const original = await query(fixture, identity);
            if (originals.length < 3) originals.push(original);
          } else {
            assert(originals.length > 0, 'No successful original Result to read');
            const original = originals[iteration % originals.length];
            Object.assign(identity, {runRefSha256: original.runRefSha256,
              resultRefSha256: original.resultRefSha256, expectedSha256: original.expectedSha256});
            report.publicCallAttempts.savedResultAll++;
            await capture(identity, original.runRef, async () => {
              const rows = await original.execution.result('main').all(); identity.actualSha256 = identify(rows);
              assert.deepEqual(rows, original.expected);
            });
          }
        } catch (error) {observedFailure = error; throw error;}
      };
      const collected = await collectOperationSamples({operation, mode, identity, stateId, execute,
        targetP95Ms: priorityTransitionTarget.p95Ms,
        emit: row => appendFile(join(output, 'samples.jsonl'), JSON.stringify({operation, ...row}) + '\n', {mode: 0o600})});
      const series = {...binding, operation, mode, hostId, fixtureSha256: identify(publicWorkload), publicWorkload,
        firstQuery: report.firstQuery, load: controls.load, ...nodeBenchmarkInstrumentation(), ...collected};
      report.latency.push(series);
      report.functional.rows.push({operation, fixtureSha256: series.fixtureSha256,
        completed: collected.samples.every(row => row.verified),
        expectedSha256: identify(collected.samples.map(row => row.expectedSha256)),
        actualSha256: identify(collected.samples.map(row => row.actualSha256))});
      await save();
      if (observedFailure) throw observedFailure;
      if (collected.stoppedEarly) {report.stoppedAt = operation; break;}
    }
  } catch (error) {
    report.firstFailure = {operation: active, ...nodeBenchmarkFailure(error)};
  } finally {
    let beforeClose: ObserverStatus, afterClose: ObserverStatus;
    if (observation) try {
      for (let turn = 0; turn < 32 && (observation.status()!.queued || observation.status()!.active); turn++) {
        await new Promise(resolve => setImmediate(resolve));
      }
      beforeClose = observation.status();
    } catch (error) {resourceFailures.push(nodeBenchmarkFailure(error));}
    if (client) {
      const closeStart = process.hrtime.bigint();
      try {await client.close(); report.cleanup.closed = true;}
      catch (error) {report.cleanup.failure = nodeBenchmarkFailure(error);}
      finally {report.cleanup.wallNs = Number(process.hrtime.bigint() - closeStart);}
    }
    if (observation) try {
      if (!client) await observation.close(); // Only the unadopted observer belongs to this collector.
      afterClose = observation.status();
    } catch (error) {resourceFailures.push(nodeBenchmarkFailure(error));}
    try {assert.deepEqual(await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer), before); report.installedPayloadsUnchanged = true;}
    catch (error) {report.packageFailure = (error as Error).message;}
    if (!report.cleanup.closed || report.packageFailure) for (const row of report.functional.rows) {
      row.completed = false; delete row.actualSha256;
    }
    report.savedOriginals = originals.map(({runRef, resultRef, expected}) => ({runRef, resultRef, expected}));
    if (resourceObservations) {
      const missing: string[] = [], failures: {message: string}[] = [...resourceFailures];
      if (report.packageFailure || report.installedPayloadsUnchanged !== true) {
        failures.push({message: 'Installed-package correspondence failed'});
      }
      for (const op of observedOperations) {
        const rows = resourceRecords.filter(row => row.traceId === op.traceId && row.spanId === op.spanId);
        if (!op.completed || rows.length === 0) missing.push(`${op.publicOperationId}: completed same-Run observation`);
        else if (rows.length !== 1 || rows[0].runDefinitionCid !== op.runDefinitionCid) {
          failures.push({message: `${op.publicOperationId}: duplicate or foreign Run observation`});
        } else op.observationSequence = rows[0].sequence;
      }
      if (resourceRecords.some(row => !observedOperations.some(op =>
        op.traceId === row.traceId && op.spanId === row.spanId))) failures.push({message: 'Unmatched resource context'});
      for (const [label, status] of [['beforeClose', beforeClose], ['afterClose', afterClose]] as const) {
        if (!status) {missing.push(`${label}: actual observer status`); continue;}
        for (const key of ['dropped', 'deliveryFailed', 'budgetUnavailable', 'queueOverflow', 'limited',
          ...(!rowObservations ? ['repeated'] : []), 'queued', 'queuedBytes', 'active', 'activeSegments']) {
          if (status[key as keyof NonNullable<ObserverStatus>] !== 0) missing.push(`${label}: ${key} must be observed zero`);
        }
        if (!status.loss || Object.keys(status.loss).length) missing.push(`${label}: complete loss observation`);
      }
      if (afterClose?.closed !== true || afterClose?.cleanupPending !== false) missing.push('observer close completion');
      report.managedRunObservations = {...binding, scope: resourceObservations,
        status: failures.length ? 'failed' : missing.length ? 'incomplete' : 'passed',
        operations: observedOperations, records: resourceRecords, beforeClose, afterClose, failures, missing,
        qualification: 'Same managed Run Ledger after successful row-consumption cleanup only. '
          + 'No earlier/global peak, whole-Host temporary holdings, physical ACK or unrelated-row inference.'};
    }
    if (rowObservations) {
      const missing: string[] = [], failures: {message: string}[] = [...resourceFailures];
      if (report.packageFailure || report.installedPayloadsUnchanged !== true) failures.push({message: 'Installed-package correspondence failed'});
      const operations = observedOperations.map(op => {
        const rows = rowRecords.filter(row => row.traceId === op.traceId && row.spanId === op.spanId);
        if (!op.completed || rows.length === 0) missing.push(`${op.publicOperationId}: selected row observations`);
        for (const row of rows) {
          if (row.runDefinitionCid === undefined) missing.push(`${op.publicOperationId}: original Run correspondence`);
          else if (row.runDefinitionCid !== op.runDefinitionCid) failures.push({message: `${op.publicOperationId}: foreign row Run`});
        }
        return {...op, rowObservationSequences: rows.map(row => row.sequence)};
      });
      if (new Set(rowRecords.map(row => row.sequence)).size !== rowRecords.length) failures.push({message: 'Duplicate row observation sequence'});
      if (rowRecords.some(row => !operations.some(op => op.traceId === row.traceId && op.spanId === row.spanId))) {
        failures.push({message: 'Unmatched row observation context'});
      }
      for (const [label, status] of [['beforeClose', beforeClose], ['afterClose', afterClose]] as const) {
        if (!status) {missing.push(`${label}: actual observer status`); continue;}
        for (const key of ['dropped', 'deliveryFailed', 'budgetUnavailable', 'queueOverflow', 'limited',
          'queued', 'queuedBytes', 'active', 'activeSegments']) {
          if (status[key as keyof NonNullable<ObserverStatus>] !== 0) missing.push(`${label}: ${key} must be observed zero`);
        }
        if (!Number.isSafeInteger(status.repeated) || status.repeated < 0) missing.push(`${label}: actual deduplicated event count`);
        if (!status.loss || Object.keys(status.loss).length) missing.push(`${label}: complete selected loss observation`);
      }
      if (afterClose?.closed !== true || afterClose?.cleanupPending !== false) missing.push('observer close completion');
      report.selectedRowObservations = {...binding, scope: rowObservations,
        status: failures.length ? 'failed' : missing.length ? 'incomplete' : 'passed',
        operations, records: rowRecords, beforeClose, afterClose, failures, missing,
        qualification: 'Partial logical selected returned Run rows only. Missing Run or unrelated-row classification '
          + 'stays absent. No all-reads/history, physical DB reads, temporary population, cleanup ACK or zero-work inference.'};
    }
    report.priorityAssessment = assessPriorityTransition({sourceSha: report.sourceSha, platforms: {node: [report]}});
    report.fullAcceptance = false;
    await save();
  }
  return report as PriorityReport & Required<Pick<PriorityReport, 'priorityAssessment' | 'savedOriginals' | 'fullAcceptance'>>;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const args = process.argv.slice(2), options: Partial<Record<keyof CliOptions, string>> = {};
    assert(args.length % 2 === 0);
    for (let n = 0; n < args.length; n += 2) {
      const key = ({'--manifest': 'manifestPath', '--consumer': 'consumer', '--output': 'output',
        '--controls': 'controlsPath', '--mode': 'mode', '--selection': 'selection',
        '--resource-observations': 'resourceObservations', '--row-observations': 'rowObservations'} as Partial<Record<string, keyof CliOptions>>)[args[n]];
      assert(key && !Object.hasOwn(options, key)); options[key] = args[n + 1];
    }
    for (const key of ['manifestPath', 'consumer', 'output', 'controlsPath'] as const) assert(options[key]);
    assert(options.selection === undefined || options.selection === 'priority-transition');
    assert(options.resourceObservations === undefined || options.selection === 'priority-transition');
    assert(options.rowObservations === undefined || options.selection === 'priority-transition');
    if (options.selection === 'priority-transition') {
      const report = await runNodePriorityBenchmark(options as PriorityOptions);
      console.log(JSON.stringify({sourceSha: report.sourceSha, selection: report.selection,
        assessment: report.priorityAssessment!.gates.node, fullAcceptance: false}));
      process.exitCode = report.priorityAssessment!.gates.node?.status === 'passed' ? 0 : 1;
    } else {
      const report = await runNodeWarmBenchmark(options as WarmOptions);
      console.log(JSON.stringify({sourceSha: report.sourceSha, stoppedAt: report.stoppedAt ?? null,
        assessments: report.assessments, fullAcceptance: false}));
      process.exitCode = report.firstFailure || report.stoppedAt || report.cleanup.closed !== true || (options.mode !== 'record-only' &&
        (report.initialLatencyExceeded || report.assessments!.some(row => row.status !== 'passed'))) ? 1 : 0;
    }
  } catch (error) { console.error(nodeBenchmarkFailure(error).message); process.exitCode = 2; }
}
