// Actual child-process adapters for separately prepared ordinary packages.
// Never replay failed state or substitute the parent PID for a cold sample.
import assert from 'node:assert/strict';
import {appendFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {arch, cpus, platform, release, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {assessLatency, recordOperationMeasurements, operationTargets} from './operation-performance-latency.mjs';
import {hash, nodeBenchmarkFailure, nodeBenchmarkInstrumentation, nodeOperationProtocol,
  verifyNodeBenchmarkPackages} from './node-benchmark-evidence.mjs';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';
import {expected, runChild, sample} from './benchmark-node-process-child.mjs';
import type {RunReference} from '../packages/sdk/index.mjs';

type Operation = 'cold-existing' | 'first-init';
type ProcessOptions = {
  manifestPath: string;
  consumer: string;
  output: string;
  controlsPath: string;
  operation: Operation;
  mode?: 'diagnostic' | 'final' | 'record-only';
};
type BenchmarkControls = {
  sourceSha: string;
  cohortSha256: string;
  environment: unknown;
  load: string;
  historyProtocolSha256: string;
};
type ProcessObservation = Awaited<ReturnType<typeof runChild>>;
type ProcessSample = ProcessObservation & {iteration: number; cohortSha256: string; fixtureSha256: string};
type FunctionalRow = {operation: Operation; completed: boolean; expectedSha256: string; actualSha256?: string};
type FirstFailure = {operation: Operation | 'seed'; message?: string};
type ReportOutcome = {
  seed?: ProcessObservation;
  firstFailure?: FirstFailure;
  installedPayloadsUnchanged?: boolean;
  packageFailure?: string;
  assessments?: ReturnType<typeof assessLatency>[];
  measurements?: ReturnType<typeof recordOperationMeasurements>[];
};

export async function runNodeProcessBenchmark({manifestPath, consumer, output, controlsPath,
  operation, mode = 'diagnostic'}: ProcessOptions) {
  assert(['cold-existing', 'first-init'].includes(operation));
  assert(['diagnostic', 'final', 'record-only'].includes(mode));
  consumer = resolve(consumer); output = resolve(output);
  const manifestBytes = await readFile(manifestPath), manifest: BenchmarkPackageManifest & {sourceSha: string} = JSON.parse(manifestBytes.toString('utf8'));
  const controls: BenchmarkControls = JSON.parse(await readFile(controlsPath, 'utf8'));
  assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
  assert.equal(controls.sourceSha, manifest.sourceSha);
  assert.equal(controls.cohortSha256, hash(manifestBytes));
  const environment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0].model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  assert.deepEqual(controls.environment, environment);
  assert(['isolated', 'concurrent'].includes(controls.load));
  const protocol = nodeOperationProtocol(mode);
  assert.equal(controls.historyProtocolSha256, hash(Buffer.from(JSON.stringify(protocol))));
  const before = await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer);
  await mkdir(output, {mode: 0o700}); // No existing benchmark/state is accepted.
  const identity = {cohortSha256: hash(manifestBytes),
    fixtureSha256: hash(Buffer.from('SELECT 1 AS id\n[{"id":1}]\n'))};
  const binding = {cohortSha256: identity.cohortSha256,
    environmentSha256: hash(Buffer.from(JSON.stringify(environment))),
    historyProtocolSha256: controls.historyProtocolSha256};
  const series = {operation, mode, ...identity, ...binding, ...nodeBenchmarkInstrumentation(), load: controls.load,
    samples: [] as ProcessSample[], stoppedEarly: false, stopReason: null as string | null};
  const retained = {sourceSha: manifest.sourceSha, ...binding, mode, observedEnvironment: environment,
    historyProtocol: protocol, latency: [series], functional: {...binding, rows: [] as FunctionalRow[]},
    cleanup: {allChildrenExited: false, allOriginalClientsClosed: false}, fullAcceptance: false,
    phaseQualification:'Public boundary clocks; internal activation/prepare/compile/execution/commit remain unresolved and must not be inferred from enclosing spans',
    qualification: 'Selected process operation only; no OS page-cache eviction or other release gate is inferred.'};
  const report: typeof retained & ReportOutcome = retained;
  const save = () => writeFile(join(output, 'measurements.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  let originalRun: RunReference | undefined, seed: ProcessObservation | undefined, primary: unknown, hasPrimary = false;
  const state = join(output, 'existing-state'), pids = new Set();
  try {
    if (operation === 'cold-existing') {
      seed = await runChild({operation: 'seed', consumer, stateId: state}, output, 'seed', fileURLToPath(import.meta.url));
      report.seed = seed;
      if (!seed.verified) {
        report.firstFailure = {operation: 'seed', message: seed.error};
        series.stoppedEarly = true; series.stopReason = 'Seed failed; no cold samples or resend';
      } else { originalRun = seed.childObservation!.originalRun; pids.add(seed.pid); }
    }
    const count = mode === 'final' ? operationTargets[operation].samples : 3;
    if (!seed || seed.verified) for (let iteration = 0; iteration < count; iteration++) {
      const stateId = operation === 'cold-existing' ? state : join(output, `new-state-${iteration}`);
      const result = await runChild({operation, consumer, stateId, iteration, ...(originalRun ? {originalRun} : {})},
        output, `sample-${iteration}`, fileURLToPath(import.meta.url));
      assert(!pids.has(result.pid), 'A process sample reused another sample/seed PID'); pids.add(result.pid);
      const row = {...identity, iteration, ...result};
      series.samples.push(row);
      await appendFile(join(output, 'samples.jsonl'), JSON.stringify({operation, ...row}) + '\n', {mode: 0o600});
      await save();
      if (!result.verified || (mode === 'diagnostic' && result.wallNs > 2_000_000_000)) {
        series.stoppedEarly = true;
        series.stopReason = result.verified ? 'Slow diagnostic; final distribution not measured' : 'Public functional failure';
        if (!result.verified) report.firstFailure = {operation, message: result.error};
        break;
      }
    }
    report.functional.rows.push({operation,
      completed: series.samples.length > 0 && series.samples.every(row => row.verified),
      expectedSha256: hash(Buffer.from(JSON.stringify(expected))),
      ...(series.samples.length && series.samples.every(row => row.verified)
        ? {actualSha256: hash(Buffer.from(JSON.stringify(expected)))} : {})});
  } catch (error) {
    hasPrimary = true; primary = error;
    report.firstFailure = {operation, ...nodeBenchmarkFailure(error)};
  }
  finally {
    report.cleanup.allChildrenExited = true; // runChild resolves only after actual close/exit.
    report.cleanup.allOriginalClientsClosed = (!seed || seed.childObservation?.cleanup?.closed === true) &&
      series.samples.every(row => row.childObservation?.cleanup?.closed === true);
    try { assert.deepEqual(await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer), before); report.installedPayloadsUnchanged = true; }
    catch (error) {
      if (!hasPrimary) {hasPrimary = true; primary = error;}
      report.packageFailure = nodeBenchmarkFailure(error).message;
    }
    report.assessments = mode === 'record-only' ? [] : [assessLatency(series)];
    if (mode === 'record-only' && !report.firstFailure && !hasPrimary &&
        report.cleanup.allChildrenExited && report.cleanup.allOriginalClientsClosed) {
      report.measurements = [recordOperationMeasurements(series)];
    }
    await save();
  }
  if (hasPrimary) throw primary;
  return report;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    if (process.argv[2] === '--sample') {
      assert.equal(process.argv.length, 4);
      process.exitCode = await sample(JSON.parse(process.argv[3]));
    } else {
      const args = process.argv.slice(2), options: Partial<Record<keyof ProcessOptions, string>> = {};
      assert.equal(args.length % 2, 0);
      for (let n = 0; n < args.length; n += 2) {
        const key = ({'--manifest': 'manifestPath', '--consumer': 'consumer', '--output': 'output',
          '--controls': 'controlsPath', '--mode': 'mode', '--operation': 'operation'} as Partial<Record<string, keyof ProcessOptions>>)[args[n]];
        assert(key && !Object.hasOwn(options, key)); options[key] = args[n + 1];
      }
      for (const key of ['manifestPath', 'consumer', 'output', 'controlsPath', 'operation'] as const) assert(options[key]);
      const report = await runNodeProcessBenchmark(options as ProcessOptions);
      console.log(JSON.stringify({sourceSha: report.sourceSha, operation: options.operation,
        assessments: report.assessments, fullAcceptance: false}));
      process.exitCode = report.firstFailure || !report.cleanup.allChildrenExited ||
        !report.cleanup.allOriginalClientsClosed || report.assessments!.some(row => row.status !== 'passed') ? 1 : 0;
    }
  } catch (error) { console.error(nodeBenchmarkFailure(error).message); process.exitCode = 2; }
}
