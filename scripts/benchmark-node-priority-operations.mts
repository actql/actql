import assert from 'node:assert/strict';
import {randomBytes, randomUUID} from 'node:crypto';
import {appendFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {arch, platform, release, cpus, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {assessPriorityTransition} from './operation-performance-priority.mjs';
import {collectOperationSamples} from './operation-performance-latency.mjs';
import {priorityTransitionTarget} from './operation-performance-sample-summary.mjs';
import {hash, nodeBenchmarkFailure, nodeBenchmarkInstrumentation, verifyNodeBenchmarkPackages,
  nodePriorityProtocol} from './node-benchmark-evidence.mjs';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';
import {collectManagedRunObservations, collectSelectedRowObservations, nodeManagedRunObservation, nodeSelectedRowObservation}
  from './benchmark-node-priority-observation.mjs';
import type {Execution, LocalSession, ResultReference, RunReference, open as openLocal} from '../packages/node/index.js';
import type {HostObservationConnection, ObservationContext,
  createHostObservationConnection as createObserver} from '../packages/local-node/observation.js';

type PriorityOptions = {
  manifestPath: string;
  consumer: string;
  output: string;
  controlsPath: string;
  mode?: 'diagnostic' | 'final';
  resourceObservations?: string;
  rowObservations?: string;
};
type Conditions = {noCompetingLargeBuild?: boolean; guaranteesUnchanged?: boolean; startedHost?: boolean};
type PriorityControls = {
  sourceSha: string;
  cohortSha256: string;
  environment: unknown;
  load: string;
  historyProtocolSha256: string;
  priorityConditions?: Conditions;
};
type Protocol = ReturnType<typeof nodePriorityProtocol>;
type Query = Protocol['firstQuery'];
type QueryIdentity = {
  publicOperationId?: string;
  querySha256?: string;
  expectedSha256?: string;
  actualSha256?: string;
  runRefSha256?: string;
  resultRefSha256?: string;
};
type SavedOriginal = {
  execution: Execution;
  runRef: RunReference;
  resultRef: ResultReference;
  expected: Query['expected'];
  expectedSha256: string;
  runRefSha256: string;
  resultRefSha256: string;
};
type Binding = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type SampleIdentity = QueryIdentity & Binding & {hostId: string; fixtureSha256: string};
type FirstQuery = QueryIdentity & Binding & {
  pid: number; hostId: string; stateId: string; completed: boolean; verified: boolean; cpuScope: string;
  wallNs?: number; cpuUserUs?: number; cpuSystemUs?: number;
  publicTiming?: {kind: string; startNs: number; observedNs: number; endNs: number};
};
type NewRuns = {kind: string; fixtures: {querySha256: string; expectedSha256: string}[]};
type SavedResults = {kind: string; originals: Pick<SavedOriginal, 'runRefSha256' | 'resultRefSha256' | 'expectedSha256'>[]};
type PrioritySeries = Awaited<ReturnType<typeof collectOperationSamples<SampleIdentity>>> & Binding & {
  operation: string; mode: string; hostId: string; fixtureSha256: string; load: string; profiled: boolean;
  firstQuery?: FirstQuery; publicWorkload: NewRuns | SavedResults;
};
type FunctionalRow = {operation: string; fixtureSha256: string; completed: boolean; expectedSha256: string; actualSha256?: string};
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type ObservationStatus = ReturnType<HostObservationConnection['status']>;
type OperationObservation = Parameters<typeof collectManagedRunObservations>[0]['observedOperations'][number];
type Outcome = {
  firstQuery?: FirstQuery;
  firstQueryEvidenceFailure?: Failure;
  priorityTiming?: {openStartNs: number; openedNs: number; closeStartNs?: number; closedNs?: number};
  moduleImportAndOpen?: NodeJS.CpuUsage & {wallNs: number; cpuScope: string};
  firstFailure?: Failure & {operation: string};
  stoppedAt?: string;
  cleanup: {closed: boolean; failure?: Failure; wallNs?: number};
  installedPayloadsUnchanged?: boolean;
  packageFailure?: string;
  savedOriginals?: Pick<SavedOriginal, 'runRef' | 'resultRef' | 'expected'>[];
  managedRunObservations?: ReturnType<typeof collectManagedRunObservations>;
  selectedRowObservations?: ReturnType<typeof collectSelectedRowObservations>;
  priorityAssessment?: ReturnType<typeof assessPriorityTransition>;
  fullAcceptance?: boolean;
};

// This is a smaller selection of the same ordinary public route, not a
// replacement for full performance acceptance or its SQLite comparison.
export async function runNodePriorityBenchmark({manifestPath, consumer, output, controlsPath,
  mode = 'diagnostic', resourceObservations, rowObservations}: PriorityOptions) {
  const protocol = nodePriorityProtocol(mode, resourceObservations, rowObservations);
  consumer = resolve(consumer); output = resolve(output);
  const identify = (value: unknown) => hash(Buffer.from(JSON.stringify(value)));
  const bytes = await readFile(manifestPath), manifest: BenchmarkPackageManifest & {sourceSha: string} = JSON.parse(bytes.toString('utf8'));
  const controls: PriorityControls = JSON.parse(await readFile(controlsPath, 'utf8'));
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
  const retained = {sourceSha: manifest.sourceSha, ...binding, executionPath: 'node-sdk',
    selection: 'priority-transition', mode, historyProtocol: protocol, observedEnvironment: environment,
    ordinaryPackageManifest: resolve(manifestPath), load: controls.load, latency: [] as PrioritySeries[],
    functional: {...binding, rows: [] as FunctionalRow[]}, cleanup: {closed: false}, publicCallAttempts: {sql: 0, savedResultAll: 0},
    priorityConditions: {} as Conditions,
    qualification: 'Raw Node checkpoint selection only. Missing actual population/safety observations remain incomplete; no full acceptance or comparator claim.'};
  const report: typeof retained & Outcome = retained;
  // Explicit experiment facts stay explicit. A successful package check cannot
  // invent quiet-machine, unchanged-guarantee or managed-resource observations.
  for (const key of ['noCompetingLargeBuild', 'guaranteesUnchanged'] as const) {
    if (typeof controls.priorityConditions?.[key] === 'boolean') report.priorityConditions[key] = controls.priorityConditions[key];
  }
  const save = () => writeFile(join(output, 'measurements.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  const originals: SavedOriginal[] = [], newRuns = new Set<string>(), newResults = new Set<string>();
  let client: LocalSession | undefined, observation: HostObservationConnection | undefined, active = 'ordinary public open',
    observedFailure: unknown, context: ObservationContext | undefined;
  const observedOperations: OperationObservation[] = [], resourceRecords: ReturnType<typeof nodeManagedRunObservation>[] = [],
    rowRecords: ReturnType<typeof nodeSelectedRowObservation>[] = [], resourceFailures: Failure[] = [];
  const resourceLimit = 1 + 2 * protocol.samplesPerOperation;
  const capture = <Value extends {runRef: RunReference} | void>(row: QueryIdentity, runRef: RunReference | undefined,
    action: () => Promise<Value>) => {
    if (!resourceObservations && !rowObservations) return action();
    const selected: OperationObservation = {publicOperationId: row.publicOperationId!,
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
  const attemptIdentity = (fixture: Query) => ({publicOperationId: randomUUID(),
    querySha256: identify(fixture.text), expectedSha256: identify(fixture.expected)});
  const query = (fixture: Query, row: QueryIdentity) => capture(row, undefined, async () => {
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
      const {createHostObservationConnection}: {
        createHostObservationConnection: typeof createObserver;
      } = await import(pathToFileURL(
        join(consumer, 'node_modules/@actql/local-node', file)).href);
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
    const {open}: {open: typeof openLocal} = await import(pathToFileURL(join(consumer, 'node_modules/@actql/node/index.mjs')).href);
    client = await open({stateDir: stateId, ...(observation ? {installation: {observation}} : {})});
    const opened = process.hrtime.bigint();
    report.priorityTiming = {openStartNs: Number(openStart), openedNs: Number(opened)};
    report.moduleImportAndOpen = {wallNs: Number(opened - openStart),
      ...process.cpuUsage(openCpu), cpuScope: 'collector-process-only'};
    assert.equal(client.info.stateDir, stateId);
    report.priorityConditions.startedHost = true;
    active = 'first-query-separate';
    const first: FirstQuery = {...binding, ...attemptIdentity(protocol.firstQuery), pid: process.pid, hostId, stateId,
      completed: false, verified: false, cpuScope: 'collector-process-only'};
    const start = process.hrtime.bigint(), cpu = process.cpuUsage();
    try { await query(protocol.firstQuery, first); first.completed = first.verified = true; }
    finally {
      const used = process.cpuUsage(cpu);
      const end = process.hrtime.bigint();
      Object.assign(first, {wallNs: Number(end - start), cpuUserUs: used.user, cpuSystemUs: used.system,
        publicTiming: {kind: 'public-result', startNs: Number(start), observedNs: Number(end), endNs: Number(end)}});
      report.firstQuery = first;
      // Keep the first completed timing observation before any warm work.
      try {
        await writeFile(join(output, 'first-query.json'), JSON.stringify(first) + '\n', {flag: 'wx', mode: 0o600});
      } catch (error) {
        report.firstQueryEvidenceFailure = nodeBenchmarkFailure(error);
        if (first.completed) throw error;
      }
    }
    for (const operation of ['warm-select', 'warm-result']) {
      active = operation;
      const fresh = operation === 'warm-select';
      const publicWorkload = fresh ? {kind: 'new-durable-run-result-rows', fixtures: protocol.queries.map(fixture =>
        ({querySha256: identify(fixture.text), expectedSha256: identify(fixture.expected)}))}
        : {kind: 'saved-original-result-rows', originals: originals.map(({runRefSha256, resultRefSha256, expectedSha256}) =>
          ({runRefSha256, resultRefSha256, expectedSha256}))};
      const identity: SampleIdentity = {...binding, hostId, fixtureSha256: identify(publicWorkload)};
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
    let beforeClose: ObservationStatus, afterClose: ObservationStatus;
    if (client && observation) try {
      for (let turn = 0; turn < 32 && (observation.status()!.queued || observation.status()!.active); turn++) {
        await new Promise(resolve => setImmediate(resolve));
      }
      beforeClose = observation.status();
    } catch (error) {resourceFailures.push(nodeBenchmarkFailure(error));}
    if (client) {
      const closeStart = process.hrtime.bigint();
      try {await client.close(); report.cleanup.closed = true;}
      catch (error) {report.cleanup.failure = nodeBenchmarkFailure(error);}
      finally {
        const end = process.hrtime.bigint();
        report.cleanup.wallNs = Number(end - closeStart);
        if (report.cleanup.closed && report.priorityTiming) {
          Object.assign(report.priorityTiming, {closeStartNs: Number(closeStart), closedNs: Number(end)});
        }
      }
    }
    if (observation) try {
      // A connection token only exposes status. If open failed, it may never
      // have been adopted; any adopted projection remains the Host's duty.
      afterClose = observation.status();
    } catch (error) {resourceFailures.push(nodeBenchmarkFailure(error));}
    try {assert.deepEqual(await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer), before); report.installedPayloadsUnchanged = true;}
    catch (error) {report.packageFailure = (error as {message: string}).message;}
    if (!report.cleanup.closed || report.packageFailure) for (const row of report.functional.rows) {
      row.completed = false; delete row.actualSha256;
    }
    report.savedOriginals = originals.map(({runRef, resultRef, expected}) => ({runRef, resultRef, expected}));
    if (resourceObservations) {
      report.managedRunObservations = collectManagedRunObservations({binding, scope: resourceObservations,
        rowObservations, observedOperations, resourceRecords, resourceFailures, beforeClose, afterClose,
        packageFailure: report.packageFailure, installedPayloadsUnchanged: report.installedPayloadsUnchanged});
    }
    if (rowObservations) {
      report.selectedRowObservations = collectSelectedRowObservations({binding, scope: rowObservations,
        observedOperations, rowRecords, resourceFailures, beforeClose, afterClose,
        packageFailure: report.packageFailure, installedPayloadsUnchanged: report.installedPayloadsUnchanged});
    }
    report.priorityAssessment = assessPriorityTransition({sourceSha: report.sourceSha, platforms: {node: [report]}});
    report.fullAcceptance = false;
    await save();
  }
  return report;
}
