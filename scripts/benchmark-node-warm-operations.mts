// Run the original warm public route against an independently prepared installation.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {appendFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {arch, platform, release, cpus, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {assessLatency, recordOperationMeasurements, calibratedLatencyTarget, collectOperationSamples}
  from './operation-performance-latency.mjs';
import {genericColdLatencyTargets} from './operation-performance-sample-summary.mjs';
import {hash, nodeBenchmarkFailure, nodeBenchmarkInstrumentation, verifyNodeBenchmarkPackages,
  nodeOperationProtocol, nodeWarmProtocol, nodeWarmSmallQueryFixtures} from './node-benchmark-evidence.mjs';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';
import type {Execution, LocalSession, open as openLocal} from '../packages/node/index.js';

type WarmOptions = {
  manifestPath: string;
  consumer: string;
  output: string;
  controlsPath: string;
  mode?: 'diagnostic' | 'final' | 'record-only';
};
type CalibrationInput = Parameters<typeof calibratedLatencyTarget>[0];
type WarmControls = {
  sourceSha: string;
  cohortSha256: string;
  environment: Record<string, unknown>;
  historyProtocolSha256: string;
  load: string;
  comparison?: Parameters<typeof calibratedLatencyTarget>[1];
  comparisonMatches?: Readonly<Record<string, unknown>>;
  comparisonSettings?: CalibrationInput['comparisonSettings'];
  resultStorageMatches?: Readonly<Record<string, CalibrationInput['resultStorageMatch']>>;
};
type WarmSeries = Parameters<typeof assessLatency>[0] & {
  query?: typeof nodeWarmSmallQueryFixtures[number];
  historyProtocolSha256: string;
  hostId: string;
  stopReason: string | null;
};
type FunctionalRow = {operation: string; completed: boolean; expectedSha256: string; actualSha256?: string};
type BenchmarkFailure = ReturnType<typeof nodeBenchmarkFailure>;
type WarmOutcome = {
  originalRun?: Execution['ref'];
  initialOpenAndResultNs?: number;
  initialLatencyExceeded?: boolean;
  stoppedAt?: string;
  firstFailure?: BenchmarkFailure & {operation: string};
  cleanup: {closed: boolean; failure?: BenchmarkFailure; wallNs?: number};
  installedPayloadsUnchanged?: boolean;
  packageFailure?: string;
  assessments?: ReturnType<typeof assessLatency>[];
  measurements?: ReturnType<typeof recordOperationMeasurements>[];
  fullAcceptance?: boolean;
};

export async function runNodeWarmBenchmark({manifestPath, consumer, output, controlsPath, mode = 'diagnostic'}: WarmOptions) {
  assert(['diagnostic', 'final', 'record-only'].includes(mode));
  consumer = resolve(consumer); output = resolve(output);
  const manifestBytes = await readFile(manifestPath), manifest: BenchmarkPackageManifest & {sourceSha: string} = JSON.parse(manifestBytes.toString('utf8'));
  const controls: WarmControls = JSON.parse(await readFile(controlsPath, 'utf8'));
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
  const retained = {sourceSha: manifest.sourceSha, cohortSha256: identity.cohortSha256, environmentSha256,
    historyProtocolSha256: controls.historyProtocolSha256, mode, ordinaryPackageManifest: manifestPath,
    observedEnvironment: actualEnvironment,
    ...(controls.comparison ? {comparison: controls.comparison} : {}),
    historyProtocol: protocol,
    load: controls.load, latency: [] as WarmSeries[], diagnosticFindings: [] as string[], functional: {cohortSha256: identity.cohortSha256,
      environmentSha256, historyProtocolSha256: controls.historyProtocolSha256, rows: [] as FunctionalRow[]}, cleanup: {closed: false},
    qualification: 'Selected warm public operations only. Other latency, structural, history, chunk and fault gates remain unmeasured.'};
  const report: typeof retained & WarmOutcome = retained;
  const save = () => writeFile(join(output, 'measurements.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  let client: LocalSession | undefined, original: Execution, primary: unknown, hasPrimary = false, active = 'ordinary public open and initial Result';
  const initial = process.hrtime.bigint();
  try {
    const {open}: {open: typeof openLocal} = await import(pathToFileURL(join(consumer, 'node_modules/@actql/node/index.mjs')).href);
    client = await open({stateDir: stateId});
    original = await client.startSource('SELECT 1 AS id', {format: 'sql', requestId: 'benchmark-original'});
    assert.equal((await original.wait()).status, 'succeeded');
    assert.deepEqual(await original.result('main').all(), [{id: 1}]);
    report.originalRun = original.ref;
    report.initialOpenAndResultNs = Number(process.hrtime.bigint() - initial);
    // The seed is required to start the warm operation populations. Its open
    // through all-rows span omits close and is not a first-init sample.
    const initialGuideMs = genericColdLatencyTargets['first-init'].maxMs;
    report.initialLatencyExceeded = report.initialOpenAndResultNs > initialGuideMs * 1e6;
    if (report.initialLatencyExceeded) {
      report.diagnosticFindings.push('initial open and Result exceeded the fresh-process guide; separate close/process evidence still required');
    }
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
            observed = await original.result('main').all(); assert.deepEqual(observed, expected);
          } else {
            const state = await original.status();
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
  return report;
}
