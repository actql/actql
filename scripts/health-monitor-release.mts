// Explicit Release selection reuses the existing collectors and their formal
// final mode. Unsupported CLI retained-Host routes remain incomplete.
import assert from 'node:assert/strict';
import type {HealthOptions, HealthCommand, ListedArtifact, CollectedMetric} from './health-monitor.mjs';
import type {HealthReport} from './health-monitor-report.mjs';
import type {prepareHealthPackages} from './health-monitor-adapters.mjs';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {cpus, platform, arch, release, totalmem} from 'node:os';
import {runNodeWarmBenchmark} from './benchmark-node-operations.mjs';
import {runNodeProcessBenchmark} from './benchmark-node-process-operations.mjs';
import {readFixedSQLiteComparison} from './ordinary-operation-packages.mjs';
import {verifyNativeCliRelease} from './native-cli-release.mjs';
import {jsonDigest, digest} from './health-monitor-report.mjs';
import {assessLatency, assessNativeOperations} from './operation-performance.mjs';

type Series = Parameters<typeof assessLatency>[0];
type CollectorVerdict = {firstFailure?: unknown; packageFailure?: unknown;
  cleanup?: {failure?: unknown; closed?: boolean; allChildrenExited?: boolean}; stoppedAt?: string;
  latency?: readonly {samples: readonly {verified?: boolean; completed?: boolean}[]}[];
  assessments?: readonly {status: string}[]};
type NativeCollector = Omit<CollectorVerdict, 'latency'> & {
  sourceSha: string; cohortSha256: string; mode: string; historyProtocolSha256: string;
  latency: Series[]; initialization?: {wallNs: number}; firstQuery?: {wallNs: number};
};
type CollectedSource = {sha: string};
type ReleaseCommand = (command: string, args: readonly string[], settings?: Parameters<HealthCommand>[2]) =>
  {stdout: string} | Promise<{stdout: string}>;
type ReceiveMetric = (metric: CollectedMetric) => unknown;
type ReleaseOptions = {options: HealthOptions; repository: string; source: CollectedSource;
  command: ReleaseCommand; onMetric: ReceiveMetric};
type ArchiveManifest = {platforms?: Record<string, unknown>};
type NativeInventory = NonNullable<HealthReport['nativeInstalledInventoryAfter']>;

export function formalCollectorVerdict(result: CollectorVerdict) {
  if (result.firstFailure || result.packageFailure || result.cleanup?.failure ||
      result.latency?.some(series => series.samples.some(row => !row.verified || !row.completed))) {
    return {status: 'error', reason: JSON.stringify(result.firstFailure ?? result.packageFailure ?? result.cleanup?.failure ?? 'Original failed public sample')};
  }
  if (result.assessments?.some(row => row.status === 'failed')) return {status: 'regression', reason: 'Existing formal assessment failed; original evidence retained'};
  if (!result.latency?.length || result.assessments?.length !== result.latency.length ||
      result.assessments?.some(row => row.status !== 'passed')) return {status: 'incomplete', reason: result.stoppedAt ?? 'Existing formal assessment incomplete'};
  return {};
}

export async function releaseNativeOperations({options, repository, root, source, command, onMetric}: ReleaseOptions & {root: string}) {
  const output = join(root, 'formal-native-operations'), path = join(output, 'measurements.json');
  let commandFailure: unknown;
  try {
    await command(options.python ?? 'python3', ['-I', '-B', join(repository, 'scripts/benchmark-ordinary-processes.py'),
      '--adapter', 'native', '--selection', 'native-operations', '--manifest', options.nativeManifest!,
      '--consumer', options.nativeConsumer!, '--source', source.sha, '--output', output, '--mode', 'final',
      '--load', options.load ?? 'concurrent'], {cwd: repository, name: 'formal-native-operations', timeout: 0});
  } catch (error) {commandFailure = error;}
  let raw: NativeCollector, rawBytes: Buffer, assessment: ReturnType<typeof assessNativeOperations>;
  try {
    rawBytes = await readFile(path); raw = JSON.parse(rawBytes as unknown as string);
    assert.equal(raw.sourceSha, source.sha, 'Native operation source differs');
    assert.equal(raw.cohortSha256, digest(await readFile(options.nativeManifest!)), 'Native operation cohort differs');
    assert.equal(raw.mode, 'final', 'Native Release requires the existing final selection');
    assessment = assessNativeOperations(raw);
  } catch (error) {throw commandFailure ?? error;}
  const assessmentPath = join(output, 'health-assessments.json');
  await writeFile(assessmentPath, JSON.stringify({sourceSha: source.sha, cohortSha256: raw.cohortSha256,
    rawSha256: digest(rawBytes), assessment}, null, 2) + '\n', {flag: 'wx'});
  const routes = raw.latency ?? [];
  const failedPublic = commandFailure || raw.firstFailure || raw.packageFailure || raw.cleanup?.closed === false ||
    routes.some(series => series.samples.some(row => !row.verified || !row.completed));
  const originalCause = raw.firstFailure ?? raw.packageFailure ?? raw.cleanup?.failure ?? (commandFailure as Error | undefined)?.message ??
    'Original Native process cleanup or public sample did not complete';
  const verdict = failedPublic ? {status: 'error', reason: 'Original Native command/public/package failure: ' + JSON.stringify(originalCause)}
    : assessment.status === 'failed' ? {status: 'regression', reason: 'Existing Native CLI latency/functional assessment failed'}
      : assessment.status === 'incomplete' ? {status: 'incomplete', reason: 'Existing Native CLI latency/functional assessment incomplete'}
        : {status: 'pass', reason: 'Native CLI latency/functional selection only; retained-Host warm, SQLite and release acceptance remain unproved'};
  const evidence = {evidence: path, formalAssessment: assessmentPath, purpose: assessment.purpose,
    fullPerformanceAccepted: false, releaseAccepted: false};
  for (const [id, observation] of [['init-separate', raw.initialization], ['first-query-separate', raw.firstQuery]] as const) {
    await onMetric({id, target: 'native', kind: 'reference', unit: 'ms', required: true,
      ...(Number.isSafeInteger(observation?.wallNs) ? {value: observation!.wallNs / 1e6} : {}),
      observedCount: observation ? 1 : 0, fixtureSha256: raw.historyProtocolSha256,
      scope: id === 'init-separate' ? 'Single original initialization CLI child; reference only, no SDK close ACK'
        : 'Single separate first query/rows observation; parent includes child exit, response/file oracle; raw child duration retained',
      ...evidence, ...verdict});
  }
  for (const operation of ['cold-new-run', 'cold-result']) {
    const series = routes.find(row => row.operation === operation);
    await onMetric({id: operation, target: 'native', kind: 'latency', temperature: 'cold', unit: 'ms', required: true,
      requiredSamples: 100, ...(series ? {samples: series.samples, fixtureSha256: series.fixtureSha256} : {}),
      scope: 'Distinct CLI child per durable NEW/file rows or original saved Result; launch through exit, response and row oracle; raw child duration retained',
      ...evidence, ...verdict});
  }
  if (commandFailure) throw commandFailure; // No retry, failure replacement or later collector after the original failed child.
  return assessment;
}

export async function releaseArtifacts({options, repository, source, command, onArtifact, onMetric}: ReleaseOptions & {onArtifact: (artifact: ListedArtifact) => unknown}) {
  const path = options.nativeManifest;
  if (!path || !options.nativeConsumer) {
    await onMetric({id: 'native-artifacts', target: 'native', kind: 'size', required: true,
      status: 'incomplete', reason: 'Required ordinary native manifest/consumer not supplied'});
    return false;
  }
  const nativePlatform = ({'darwin-arm64': 'darwin-arm64', 'linux-x64': 'linux-x64-gnu'} as Record<string, string>)[`${platform()}-${arch()}`];
  const selected: ArchiveManifest = JSON.parse(await readFile(path, 'utf8'));
  if (!nativePlatform || !selected.platforms?.[nativePlatform]) {
    await onMetric({id: 'native-platform-artifacts', target: 'native', kind: 'size', required: true,
      status: 'incomplete', reason: 'Required ordinary artifacts absent for the actual selected OS/architecture'});
    return false;
  }
  const manifest = await verifyNativeCliRelease(join(path, '..'));
  assert.equal(manifest.sourceSha, source.sha);
  assert.equal(jsonDigest(manifest), jsonDigest(selected), 'Selected Native manifest differs from the verified canonical release');
  const result = await command(options.python ?? 'python3', ['-I', '-B', join(repository, 'scripts/health-release-artifacts.py'),
    '--native-installed', path, options.nativeConsumer, source.sha], {cwd: repository, name: 'inspect-native'});
  const installed: NativeInventory = JSON.parse(result.stdout);
  assert.equal(installed.sourceSha, source.sha);
  assert.equal(installed.cohortSha256, digest(await readFile(path)));
  assert.equal(installed.platform, nativePlatform);
  assert.deepEqual(Object.keys(installed.packages).sort(), ['actql', '@actql/cli-' + nativePlatform].sort());
  for (const row of Object.values(installed.packages)) {
    assert(Number.isSafeInteger(row.installedBytes) && row.installedBytes > 0);
    assert(Number.isSafeInteger(row.payloads) && row.payloads > 0);
    assert.match(row.inventorySha256, /^[a-f0-9]{64}$/u);
  }
  await onArtifact({name: 'native-products-installed', artifactKind: 'installed', sourceSha: source.sha,
    version: manifest.packages.find(row => row.name === 'actql')!.version,
    sha256: jsonDigest(installed), installedInventory: installed,
    installedBytes: Object.values(installed.packages).reduce((sum, row) => sum + row.installedBytes, 0)});
  const artifacts: ListedArtifact[] = manifest.packages.map(pkg => ({name: pkg.name, version: pkg.version, sourceSha: source.sha,
    artifactKind: 'npm', sha256: pkg.sha256, acquisitionBytes: pkg.bytes, file: pkg.file,
    ...(installed.packages[pkg.name] ? {...installed.packages[pkg.name],
      installedScope: 'Verified selected Native product payload bytes; npm metadata and unrelated dependencies excluded'}
      : {installedStatus: 'unmeasured', installedReason: 'Package is not installed for the actual selected platform'}),
    bundled: pkg.files.filter(row => /duckdb|wasmtime|\.wasm$|actql-native-client$/u.test(row.path))}));
  for (const pkg of manifest.packages) for (const file of pkg.files.filter(row => /actql-native-client$/u.test(row.path))) {
    artifacts.push({name: pkg.name + ':' + file.path, version: pkg.version, sourceSha: source.sha,
      artifactKind: 'native', sha256: file.sha256, acquisitionBytes: file.bytes});
  }
  for (const artifact of artifacts) {
    await onArtifact(artifact);
    await onMetric({id: artifact.name, target: 'native', kind: 'size', artifactKind: artifact.artifactKind,
      value: artifact.acquisitionBytes, unit: 'bytes', required: true,
      fixtureSha256: jsonDigest({kind: artifact.artifactKind, name: artifact.name}), evidence: path});
    if (artifact.installedBytes !== undefined) {
      await onMetric({id: 'installed:' + artifact.name, target: 'native', kind: 'size', artifactKind: 'installed',
        value: artifact.installedBytes, unit: 'bytes', required: true, scope: artifact.installedScope,
        fixtureSha256: jsonDigest({kind: 'installed', name: artifact.name}), evidence: path});
    } else if (artifact.installedStatus === 'unmeasured') {
      await onMetric({id: 'installed:' + artifact.name, target: 'native', kind: 'size', artifactKind: 'installed',
        unit: 'bytes', required: false, status: 'incomplete', reason: artifact.installedReason,
        fixtureSha256: jsonDigest({kind: 'installed', name: artifact.name}), evidence: path});
    }
    for (const member of artifact.bundled ?? []) if (member.path.endsWith('.wasm')) {
      await onArtifact({name: artifact.name + ':' + member.path, artifactKind: 'wasm', version: artifact.version,
        sourceSha: source.sha, sha256: member.sha256, acquisitionBytes: member.bytes});
      await onMetric({id: artifact.name + ':' + member.path, target: 'native', kind: 'size', artifactKind: 'wasm',
        value: member.bytes, unit: 'bytes', required: true, fixtureSha256: jsonDigest(member.path), evidence: path});
    }
  }
  return true;
}

export async function releaseMeasurements({options, prepared, repository, root, source, command, onMetric}:
  ReleaseOptions & {root: string; prepared: Awaited<ReturnType<typeof prepareHealthPackages>>}) {
  const env = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0]!.model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  if (!options.nodeControls) {
    await onMetric({id: 'formal-node-collector', kind: 'latency', target: 'node-local', required: true,
      status: 'incomplete', reason: 'Existing final Node collector requires a fixed matched SQLite comparison'});
  }
  // Native CLI evidence is independent of the Node SQLite comparison.
  for (const id of ['warm-select', 'warm-result', 'warm-status', 'warm-join', 'warm-union', 'warm-decimal-sum', 'warm-parameters', 'warm-unicode']) {
    await onMetric({id, target: 'native', kind: 'latency', temperature: 'warm', unit: 'ms',
      requiredSamples: 100, required: true, status: 'incomplete',
      reason: 'Existing ordinary Native CLI collector has no retained-Host warm entry; new CLI processes cannot substitute'});
  }
  await releaseNativeOperations({options, repository, root, source, command, onMetric});
  if (!options.nodeControls) return;
  const controlsPath = options.nodeControls, controls = JSON.parse(await readFile(controlsPath) as unknown as string);
  assert.equal(controls.sourceSha, source.sha);
  assert.equal(controls.cohortSha256, digest(await readFile(prepared.manifestPath)));
  assert.deepEqual(controls.environment, env);
  assert.equal(controls.load, options.load ?? 'concurrent');
  if (options.comparison) assert.deepEqual(controls.comparison,
    await readFixedSQLiteComparison(options.comparison, env, options.load ?? 'concurrent'));
  const common = {manifestPath: prepared.manifestPath, consumer: prepared.consumer, controlsPath, mode: 'final' as const};
  for (const id of ['warm-select', 'warm-result', 'warm-status', 'warm-join', 'warm-union', 'warm-decimal-sum', 'warm-parameters', 'warm-unicode', 'first-init', 'cold-existing']) {
    await onMetric({id, kind: 'latency', target: 'node-local', required: true, status: 'incomplete', reason: 'Required final collector family not yet observed'});
  }
  for (const operation of ['warm', 'first-init', 'cold-existing'] as const) {
    const output = join(root, 'formal-node-' + operation);
    const result = operation === 'warm' ? await runNodeWarmBenchmark({...common, output})
      : await runNodeProcessBenchmark({...common, output, operation});
    const verdict = formalCollectorVerdict(result);
    if (!result.latency.length) await onMetric({id: 'formal-node-' + operation, kind: 'latency', target: 'node-local', required: true, ...verdict});
    for (const series of result.latency) await onMetric({id: series.operation, kind: 'latency', target: 'node-local',
      temperature: series.operation.startsWith('warm-') ? 'warm' : 'cold', required: true,
      samples: series.samples, requiredSamples: series.operation.startsWith('warm-') ? 100 : 30,
      fixtureSha256: series.fixtureSha256, evidence: join(output, 'measurements.json'), unit: 'ms',
      ...verdict});
  }
  await onMetric({id: 'peak-rss', kind: 'rss', target: 'node-local', unit: 'bytes', required: true,
    value: process.resourceUsage().maxRSS * 1024, fixtureSha256: jsonDigest('Release Node collector including verification and public Host'),
    scope: 'actual Release Node collector process high-water RSS, including verification/reporting; child processes excluded; Node KiB converted to bytes', evidence: root});
}
