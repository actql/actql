// Reuse the existing normal Client artifact. This consumer never packs,
// compiles, publishes or substitutes source packages for a missing artifact.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {arch, cpus, platform, release, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {checkoutState} from './packed-client-packages.mjs';
import {inventory} from './package-release.mjs';
import {verifyPackedOrdinaryNodePackages} from './ordinary-packed-client.mjs';
import {nodeOperationProtocol, nodePriorityProtocol, nodeWarmSmallQueryFixtures} from './node-benchmark-evidence.mjs';
import {calibrateSqliteComparisonProfile} from './operation-performance-sqlite-comparison.mjs';
import {inspectPerformancePackageProducer, inspectNativeApprovalDiagnosticProducer} from './ordinary-performance-producer.mjs';

import {extractNativeApprovalDiagnosticArtifact, hash,
  prepareOrdinaryNativePerformanceConsumer} from './ordinary-package-artifacts.mjs';

import type {SqliteBaseline, SqliteResultStorageControl} from './operation-performance-sqlite-comparison.mjs';

export {extractNativeApprovalDiagnosticArtifact, prepareOrdinaryNativePerformanceConsumer};
// Existing Native and performance callers retain the original tooling entry.
export {inspectNativeApprovalDiagnosticProducer, inspectPerformancePackageProducer,
  validateNativeApprovalDiagnosticProducer, validateNativeApprovalDiagnosticSource,
  validateNativeApprovalSource, validatePerformanceBuildSource, validatePerformancePackageProducer,
  validatePerformanceProcessPackageProducer} from './ordinary-performance-producer.mjs';

type Comparison = {baseline: SqliteBaseline; resultControl?: SqliteResultStorageControl;
  profile: ReturnType<typeof calibrateSqliteComparisonProfile>};
type PreparationOptions = {
  comparisonPath?: string;
  selection?: string;
  mode?: string;
  resourceObservations?: string;
  rowObservations?: string;
};
type Preparation = PreparationOptions & {packages: string; sourceSha: string; output: string;
  install?: (args: string[], cwd: string) => unknown};
type Inspection = Parameters<typeof inspectPerformancePackageProducer>[0];
type Binding = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type Controls = Omit<Binding, 'environmentSha256'> & {
  sourceSha: string; environment: unknown; load: string; comparison?: Comparison;
};
type FunctionalRow = {operation: string; expectedSha256?: string; actualSha256?: string; completed?: boolean};
type Functional = Binding & {rows: FunctionalRow[]};
type Cleanup = {closed?: boolean; failure?: unknown; allChildrenExited?: boolean; allOriginalClientsClosed?: boolean};
type Report = Binding & {sourceSha: string; mode: string; cleanup?: Cleanup; firstFailure?: unknown;
  packageFailure?: unknown; installedPayloadsUnchanged?: boolean};
type Series = {operation: string; query?: unknown; fixtureSha256?: string;
  samples: readonly ({fixtureSha256?: string} & Record<string, unknown>)[]};
type MeasurementReport = Report & {comparison?: Comparison; latency: Series[]; functional: Functional};
type Boundaries = Binding & {rows: {case: string; outcome: string}[]};
type BoundaryReport = Report & {boundaries: Boundaries; historyProtocol: unknown;
  latencyMeasured: boolean; fullAcceptance: boolean; observedBoundary: unknown; selectedBoundaryPassed: boolean};
type CombinedMeasurements = {sourceSha: string; qualification: string; latency: Series[];
  functional: Functional; comparison?: Comparison; boundaries?: Boundaries;
  collectors: {family: string; reportSha256: string; rawSha256?: string; cleanup: Cleanup;
    firstFailure: unknown; packageFailure?: unknown}[];
} & Binding;

export async function readFixedSQLiteComparison(path: string, environment: unknown, load: string) {
  const bytes = await readFile(path);
  assert(bytes.length <= 16 * 1024 ** 2, 'Comparison exceeds bounded input');
  const comparison: Comparison = JSON.parse(bytes.toString('utf8'));
  assert.deepEqual(comparison.profile, calibrateSqliteComparisonProfile(comparison.baseline, comparison.resultControl),
    'Comparison differs from the baseline-only fixed policy');
  assert.deepEqual(comparison.baseline.environment, environment, 'Comparator environment differs');
  assert.equal(comparison.baseline.load, load, 'Comparator load differs');
  return comparison;
}

export async function prepareOrdinaryPerformanceConsumer({packages, sourceSha, output, comparisonPath, selection, mode, resourceObservations, rowObservations,
  install = (args, cwd) => execFileSync('npm', args, {cwd, stdio: 'inherit', timeout: 120_000})}: Preparation) {
  let protocol;
  if (selection === undefined) {
    assert(mode === undefined || mode === 'record-only', 'Only record-only mode is allowed without a priority selection');
    assert.equal(resourceObservations, undefined, 'Resource observations require the explicit priority selection');
    assert.equal(rowObservations, undefined, 'Row observations require the explicit priority selection');
    protocol = nodeOperationProtocol(mode ?? 'final');
  } else {
    assert.equal(selection, 'priority-transition', 'Unknown performance selection');
    assert.equal(comparisonPath, undefined, 'Priority controls do not use the full-release comparator');
    protocol = nodePriorityProtocol(mode ?? 'diagnostic', resourceObservations, rowObservations);
  }
  packages = resolve(packages); output = resolve(output);
  await mkdir(output, {mode: 0o700}); // No old consumer or Run state is reused.
  const {manifest, tarballs} = await verifyPackedOrdinaryNodePackages({packages, sourceSha, output});
  // Keep the formal manifest beside its unchanged tarballs. The collector
  // reads those exact files; no source overlay or rebuilt package is allowed.
  const manifestPath = join(packages, 'ordinary-operation-packages.json');
  await writeFile(manifestPath, JSON.stringify(manifest, null, 2) + '\n', {flag: 'wx'});
  const consumer = join(output, 'consumer'); await mkdir(consumer);
  await writeFile(join(consumer, 'package.json'), '{"private":true,"type":"module"}\n');
  await install(['install', '--no-audit', '--no-fund', '--no-save', ...tarballs], consumer);
  for (const pkg of manifest.packages) {
    assert.deepEqual(await inventory(join(consumer, 'node_modules', pkg.name)), pkg.files,
      `Installed ${pkg.name} differs from its original tarball`);
  }
  const environment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0]!.model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  const controls: Controls = {sourceSha, cohortSha256: hash(await readFile(manifestPath)), environment, load: 'isolated',
    historyProtocolSha256: hash(JSON.stringify(protocol))};
  if (comparisonPath) controls.comparison = await readFixedSQLiteComparison(comparisonPath, environment, controls.load);
  await writeFile(join(output, 'controls.json'), JSON.stringify(controls, null, 2) + '\n', {flag: 'wx'});
  return {manifestPath, consumer, controlsPath: join(output, 'controls.json')};
}

// Join only these existing collectors' actual reports. Missing families stay
// absent for the full assessor; no counters, samples or successful rows are made up.
export async function combineOrdinaryPerformanceMeasurements(root: string) {
  root = resolve(root);
  const controls: Controls = JSON.parse(await readFile(join(root, 'prepared/controls.json'), 'utf8'));
  const manifest = await readFile(join(root, 'packages/ordinary-operation-packages.json'));
  assert.equal(controls.cohortSha256, hash(manifest));
  assert.equal(controls.sourceSha, JSON.parse(manifest.toString('utf8')).sourceSha);
  assert.equal(controls.historyProtocolSha256, hash(JSON.stringify(nodeOperationProtocol('final'))));
  const binding: Binding = {cohortSha256: controls.cohortSha256,
    environmentSha256: hash(JSON.stringify(controls.environment)),
    historyProtocolSha256: controls.historyProtocolSha256};
  const combined: CombinedMeasurements = {sourceSha: controls.sourceSha, ...binding, latency: [],
    functional: {...binding, rows: []}, collectors: [],
    qualification: 'Actual warm, process and selected boundary reports only; unmeasured release gates remain incomplete.'};
  if (controls.comparison) {
    assert.deepEqual(controls.comparison.profile, calibrateSqliteComparisonProfile(controls.comparison.baseline, controls.comparison.resultControl),
      'Comparison differs from the baseline-only fixed policy');
    assert.deepEqual(controls.comparison.baseline.environment, controls.environment, 'Comparator environment differs');
    assert.equal(controls.comparison.baseline.load, controls.load, 'Comparator load differs');
    combined.comparison = controls.comparison;
  }
  for (const [family, operations] of Object.entries({warm: ['warm-select', 'warm-result', 'warm-status',
    ...nodeWarmSmallQueryFixtures.map(fixture => fixture.operation)],
    'cold-existing': ['cold-existing'], 'first-init': ['first-init']})) {
    const directory = join(root, 'measurement', family);
    let bytes;
    try { bytes = await readFile(join(directory, 'measurements.json')); }
    catch (error) { if ((error as NodeJS.ErrnoException).code === 'ENOENT') continue; throw error; }
    assert(bytes.length <= 16 * 1024 ** 2, 'Collector report exceeds assessor input bound');
    const report: MeasurementReport = JSON.parse(bytes.toString('utf8'));
    assert.equal(report.sourceSha, combined.sourceSha, 'Collector source differs');
    for (const [key, value] of Object.entries(binding) as [keyof Binding, string][]) {
      assert.equal(report[key], value, `Collector ${key} differs`);
      assert.equal(report.functional[key], value, `Functional ${key} differs`);
    }
    assert.equal(report.mode, 'final');
    if (family === 'warm') assert.deepEqual(report.comparison, controls.comparison,
      'Collector comparison differs from the fixed pre-measurement profile');
    assert(report.firstFailure == null && report.packageFailure == null,
      'Collector recorded a public operation or package failure');
    assert.equal(report.installedPayloadsUnchanged, true, 'Collector package verification did not complete');
    assert(report.cleanup && report.cleanup.failure == null, 'Collector cleanup failed or is missing');
    if (family === 'warm') assert.equal(report.cleanup.closed, true, 'Original warm Client was not closed');
    else {
      assert.equal(report.cleanup.allChildrenExited, true, 'Original child processes did not exit');
      assert.equal(report.cleanup.allOriginalClientsClosed, true, 'Original child Clients were not closed');
    }
    const seen = new Set();
    for (const series of report.latency) {
      assert(operations.includes(series.operation) && !seen.has(series.operation), 'Foreign or duplicate operation');
      seen.add(series.operation);
      const fixture = nodeWarmSmallQueryFixtures.find(value => value.operation === series.operation);
      if (fixture) {
        assert.deepEqual(series.query, fixture, 'Collector query differs from the fixed protocol');
        const fixtureSha256 = hash(JSON.stringify(fixture));
        assert.equal(series.fixtureSha256, fixtureSha256, 'Collector query identity differs');
        assert(series.samples.every(sample => sample.fixtureSha256 === fixtureSha256),
          'Raw sample query identity differs');
      }
    }
    assert(report.functional.rows.every(row => seen.has(row.operation)));
    for (const row of report.functional.rows) {
      const fixture = nodeWarmSmallQueryFixtures.find(value => value.operation === row.operation);
      if (fixture) {
        const expectedSha256 = hash(JSON.stringify(fixture.expected));
        assert.equal(row.expectedSha256, expectedSha256, 'Functional query oracle differs');
        if (row.completed === true) assert.equal(row.actualSha256, expectedSha256,
          'Completed functional query result differs');
      }
    }
    const raw = await readFile(join(directory, 'samples.jsonl'), 'utf8');
    assert(Buffer.byteLength(raw) <= 16 * 1024 ** 2, 'Raw samples exceed assessor input bound');
    assert.deepEqual(raw.split('\n').filter(Boolean).map(line => JSON.parse(line)),
      report.latency.flatMap(series => series.samples.map(sample => ({operation: series.operation, ...sample}))),
      'Raw measurements differ from collector samples');
    combined.latency.push(...report.latency);
    combined.functional.rows.push(...report.functional.rows);
    combined.collectors.push({family, reportSha256: hash(bytes), rawSha256: hash(raw),
      cleanup: report.cleanup, firstFailure: report.firstFailure ?? null});
  }
  let boundaryBytes;
  try {boundaryBytes = await readFile(join(root, 'measurement/used-material/boundaries.json'));}
  catch (error) {if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;}
  if (boundaryBytes) {
    assert(boundaryBytes.length <= 16 * 1024 ** 2, 'Boundary report exceeds assessor input bound');
    const report: BoundaryReport = JSON.parse(boundaryBytes.toString('utf8'));
    assert.equal(report.sourceSha, combined.sourceSha, 'Boundary source differs');
    for (const [key, value] of Object.entries(binding) as [keyof Binding, string][]) {
      assert.equal(report[key], value, `Boundary ${key} differs`);
      assert.equal(report.boundaries[key], value, `Boundary section ${key} differs`);
    }
    assert.equal(hash(JSON.stringify(report.historyProtocol)), binding.historyProtocolSha256,
      'Boundary experiment protocol differs');
    assert.equal(report.mode, 'final');
    assert(report.firstFailure == null && report.packageFailure == null, 'Boundary operation or package failed');
    assert.equal(report.installedPayloadsUnchanged, true, 'Boundary package verification did not complete');
    assert(report.cleanup?.closed === true && report.cleanup.failure == null, 'Boundary original Client cleanup failed');
    assert.equal(report.latencyMeasured, false); assert.equal(report.fullAcceptance, false);
    assert.equal(report.boundaries.rows.length, 1, 'Exactly one selected boundary observation required');
    const row = report.boundaries.rows[0]!;
    assert.equal(row.case, 'used-row-tamper');
    assert(['rejected', 'succeeded'].includes(row.outcome), 'Selected boundary outcome is missing');
    assert.deepEqual(row, report.observedBoundary, 'Selected boundary observation differs');
    assert.equal(report.selectedBoundaryPassed, row.outcome === 'rejected');
    // A successful corrupt read is a failing observation, not missing coverage.
    combined.boundaries = report.boundaries;
    combined.collectors.push({family: 'used-material', reportSha256: hash(boundaryBytes),
      cleanup: report.cleanup, firstFailure: null, packageFailure: null});
  }
  const output = join(root, 'measurements.json');
  await writeFile(output, JSON.stringify(combined, null, 2) + '\n', {flag: 'wx'});
  return output;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const [command, ...args] = process.argv.slice(2);
    assert(command, 'Expected ordinary package command');
    if (['inspect-producer', 'inspect-process-producer', 'inspect-native-approval-producer',
      'inspect-native-approval-source', 'inspect-native-approval-cpu-producer',
      'inspect-native-approval-cpu-source', 'inspect-source'].includes(command)) {
      const nativeApproval = command.startsWith('inspect-native-approval-');
      const diagnostic = command.startsWith('inspect-native-approval-cpu-');
      assert.equal(args.length, command === 'inspect-native-approval-cpu-source' ? 2
        : ['inspect-native-approval-source', 'inspect-source'].includes(command) ? 1 : 0);
      if (command === 'inspect-source') assert(['node', 'native', 'python'].includes(process.env.PACKAGE_ADAPTER!));
      if (command === 'inspect-process-producer') {
        assert(['native', 'python'].includes(process.env.PACKAGE_ADAPTER!), 'Exact process adapter is required');
      }
      const inspect = diagnostic ? inspectNativeApprovalDiagnosticProducer : inspectPerformancePackageProducer;
      let originalWorkflow: Inspection['originalWorkflow'];
      if (command === 'inspect-native-approval-source' && process.env.GITHUB_EVENT_NAME === 'pull_request') {
        const bytes = await readFile(process.env.GITHUB_EVENT_PATH!);
        assert(bytes.length <= 8 * 1024 ** 2, 'Original workflow event exceeds bounded input');
        originalWorkflow = {runId: process.env.GITHUB_RUN_ID!, runAttempt: process.env.GITHUB_RUN_ATTEMPT!,
          sourceSha: process.env.GITHUB_SHA!, ref: process.env.GITHUB_REF!, event: JSON.parse(bytes.toString('utf8'))};
      }
      const job: Pick<Inspection, 'producerJob'> = process.env.PACKAGE_PRODUCER_JOB === undefined ? {} :
        {producerJob: process.env.PACKAGE_PRODUCER_JOB};
      console.log(JSON.stringify(await inspect({repository: process.env.GITHUB_REPOSITORY!,
        ...(originalWorkflow === undefined ? {} : {originalWorkflow}),
        sourceSha: process.env.PACKAGE_EVENT_HEAD_SHA ?? process.env.GITHUB_SHA!,
        runId: process.env.PACKAGE_RUN_ID!,
        artifactId: process.env.PACKAGE_ARTIFACT_ID!, token: process.env.GITHUB_TOKEN!,
        ...(nativeApproval ? {adapter: 'native', ...job,
          nativeApproval: true, ...(args.length ? {nativePackages: resolve(args[0]!)} : {}),
          ...(diagnostic && args.length ? {diagnosticArchive: resolve(args[1]!)} : {})} : {}),
        ...(command === 'inspect-source' ? {adapter: process.env.PACKAGE_ADAPTER as NonNullable<Inspection['adapter']>, packages: resolve(args[0]!),
          ...(process.env.PACKAGE_ADAPTER === 'node' ? {} : job)} : {}),
        ...(command === 'inspect-process-producer' ? {adapter: process.env.PACKAGE_ADAPTER as NonNullable<Inspection['adapter']>,
          ...job} : {})})));
    } else if (command === 'extract-native-approval-cpu-artifact') {
      assert.equal(args.length, 3);
      console.log(JSON.stringify(await extractNativeApprovalDiagnosticArtifact({archive: resolve(args[0]!),
        producer: JSON.parse(await readFile(resolve(args[1]!), 'utf8')), output: resolve(args[2]!)})));
    } else if (command === 'extract-python-process-artifact') {
      assert(args.length === 3 || (args.length === 5 && args[3] === '--expected-version'),
        'Select the exact Python producer archive, destination and optional RC version');
      const {extractPythonPerformanceArtifact} = await import('./python-performance-artifact.mjs');
      console.log(JSON.stringify(await extractPythonPerformanceArtifact({archive: resolve(args[0]!),
        producer: JSON.parse(await readFile(resolve(args[1]!), 'utf8')), output: resolve(args[2]!),
        ...(args[4] === undefined ? {} : {expectedVersion: args[4]})})));
    } else if (command === 'prepare-native') {
      assert.equal(args.length, 3);
      const before = checkoutState(process.cwd());
      assert(before.clean && before.revision === args[1]!, 'Performance checkout differs from the package source');
      console.log(JSON.stringify(await prepareOrdinaryNativePerformanceConsumer({packages: args[0]!,
        sourceSha: args[1]!, output: args[2]!})));
      assert.deepEqual(checkoutState(process.cwd()), before);
    } else if (command === 'combine') {
      assert.equal(args.length, 1);
      console.log(await combineOrdinaryPerformanceMeasurements(args[0]!));
    } else {
      assert.equal(command, 'prepare');
      assert(args.length >= 3 && (args.length - 3) % 2 === 0);
      const options: PreparationOptions = {};
      for (let i = 3; i < args.length; i += 2) {
        const key = ({'--comparison': 'comparisonPath', '--selection': 'selection', '--mode': 'mode',
          '--resource-observations': 'resourceObservations', '--row-observations': 'rowObservations'} as Record<string, keyof PreparationOptions>)[args[i]!];
        assert(key && !Object.hasOwn(options, key), 'Unknown or duplicate preparation option');
        options[key] = args[i + 1]!;
      }
      const before = checkoutState(process.cwd());
      assert(before.clean && before.revision === args[1]!, 'Performance checkout differs from the package source');
      const result = await prepareOrdinaryPerformanceConsumer({packages: args[0]!,
        sourceSha: args[1]!, output: args[2]!, ...options});
      assert.deepEqual(checkoutState(process.cwd()), before, 'Source changed during consumer preparation');
      console.log(JSON.stringify(result));
    }
  } catch (error) { console.error((error as Error).message); process.exitCode = 1; }
}
