// Adapters for existing normal packages, literal collector fixtures and public
// workflow consumer. No alternate Executor or performance acceptance policy.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {mkdir, readFile, writeFile, readdir, lstat, symlink, readlink, unlink, copyFile} from 'node:fs/promises';
import {dirname, join, resolve, relative} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {gzipSync} from 'node:zlib';
import {createHash} from 'node:crypto';
import {packDistributionPackages} from './measure-distribution-artifacts.mjs';
import {inventory, unpack} from './package-release.mjs';
import {installedModulesPayloadInventory} from './package-inventory.mjs';
import {inspectInstalledConnectorBins} from './installed-connector-bin.mjs';
import {CLIENT_PACKAGES, packedClientPackage, packedNpmCache} from './packed-client-packages.mjs';
import {verifyNodeBenchmarkPackages, nodeWarmSmallQueryFixtures, nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
import {projectTemplateFiles} from '../packages/native-cli/lib/project-template.mjs';
import {signedMixedDealReviewFiles, signedTwoModelDealReviewFiles, twoModelDealReviewFiles, twoModelWholeDealReviewFiles,
  twoModelJoinedWholeDealReviewFiles, twoModelJoinedInputsDealReviewFiles} from './fixtures/deal-review-two-models.mjs';
import {multipleTargetMockProjectFiles} from '../adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs';
import {terminalMockScenario, assertTerminalMockObservation}
  from '../adapters/host-node/fixtures/mock-project-terminal-public.mjs';
import {digest, jsonDigest, nodeColdStateKinds, nodeColdPublicPhases} from './health-monitor-report.mjs';

import type {Metafile} from 'esbuild';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';
import type {HealthMetric} from './health-monitor-report.mjs';
import type {PublicLatencySample} from './operation-performance-sample-summary.mjs';
import type {LocalSession} from '../packages/node/index.d.ts';
import type {runTerminalMockWorkflow} from '../adapters/host-node/fixtures/mock-project-terminal-public.mjs';

type Source = {sha: string; dirty: boolean};
type CommandOptions = {cwd?: string; raw?: string; name?: string; timeout?: number;
  env?: NodeJS.ProcessEnv; observeFirstResult?: boolean};
type ChildExit = {code: number | null; signal: NodeJS.Signals | null};
type CommandResult = ChildExit & {
  pid?: number;
  wallNs: number;
  firstResultNs?: number | null;
  firstResultNotifications?: number;
  timedOut: boolean;
  overflow: boolean;
  stdout: string;
  stderr: string;
};
type Command = (command: string, args: readonly string[], options: CommandOptions) => Promise<CommandResult>;
type CommandError = {commandResult?: CommandResult} | null | undefined;

type PackageFact = BenchmarkPackageManifest['packages'][number] & {version: string; path?: string};
type Manifest = {sourceSha: string; packages: PackageFact[]; source?: Source;
  originalManifestSha256?: string; optionalManifestSha256?: string};
type RetainedSource = {revision: string; tarballs: Record<string, string>};
type PackOptions = {repository: string; root: string; source: Source; retained?: string;
  command: (command: string, args: readonly string[], options: CommandOptions) =>
    Pick<CommandResult, 'stdout'> | Promise<Pick<CommandResult, 'stdout'>>;
  normalLifecycle?: boolean; optionalProvider?: string; includeOptional?: boolean};
type Prepared = Awaited<ReturnType<typeof prepareHealthPackages>>;
type InstalledRow = Awaited<ReturnType<typeof installedModulesPayloadInventory>>[number];
type PackagingMetadata = {name: string; version: string; dependencies?: Record<string, string>};
type ProviderShrinkwrap = {name: string; lockfileVersion: number;
  packages: Record<string, unknown> & {'': PackagingMetadata}};

type SampleKind = 'warm' | 'prepare-existing-state' | 'cold-existing-state' | 'cold-new-state';
type SampleConfig = {kind: SampleKind; stateDir: string; output: string; consumer: string;
  iteration?: number; seedRunSha256?: string; count?: number; notifyFirstResult?: boolean};
type ClockSpan = {name: string; clock: string; parent: string; startNs: number;
  endNs: number | null; completed: boolean};
type Failure = ReturnType<typeof nodeBenchmarkFailure>;
type ObservedSample = PublicLatencySample & Record<string, unknown>;
type WarmMetric = {id: string; samples: ObservedSample[]};
type SampleReport = {pid: number; kind: SampleKind; stateDir: string; metrics: WarmMetric[];
  cleanup: {closed: boolean; failure?: Failure}; phaseSpans: ClockSpan[]; unobservedHostPhases: string[];
  phaseScope: string; importAndOpenNs?: number; originalRunSha256?: string;
  publicTiming?: PublicLatencySample['publicTiming']; firstQueryNs?: number;
  firstQueryTiming?: {clock: string; parent: string; startNs: number; endNs?: number};
  closeNs?: number; failure?: Failure};
type SavedSample = SampleReport & ReturnType<typeof usage> & {processCpu: NodeJS.CpuUsage};
type Metric = HealthMetric & Record<string, unknown>;
type WorkflowOptions = {prepared: Pick<Prepared, 'consumer'>; root: string; repository: string;
  command: Command; counts: {warmSamples: number; coldSamples: number};
  onMetric: (metric: Metric) => unknown};
type ColdWorkflowOptions = Omit<WorkflowOptions, 'counts'> & {
  counts: Pick<WorkflowOptions['counts'], 'coldSamples'>;
};
type TerminalVariant = Parameters<typeof terminalMockScenario>[0];
type TerminalPhase = Parameters<typeof assertTerminalMockObservation>[1]['phase'];
type AccountScenario = 'default' | 'explicit-operator-content';
type MockOptions = {template?: string; variant?: string; accountScenario?: AccountScenario;
  adoptProject?: (directory: string, environment: NodeJS.ProcessEnv) => Promise<void>};
type TerminalOptions = ColdWorkflowOptions & {
  template: string; variant: TerminalVariant; accountScenario: AccountScenario;
};
type PhaseReport<T> = {phase: string; command: string; args: readonly string[]; cwd: string;
  completed: boolean; summary?: T; pid?: number | null; endedAt?: string;
  operations?: OperationRow[]; inputRemoval?: {completed: boolean; paths: string[]};
  [key: string]: unknown};
type OperationRow = {step?: string; status?: string; timing?: {wallNs: number; cpuUserUs: number;
  cpuSystemUs: number; startedAt: string; endedAt: string}};
type WorkflowSummary = {status: string; firstFailedStep: unknown; firstClose: unknown;
  workObservation?: {complete: boolean; sourceAcquisitionStarts: number; modelCallStarts: number;
    effectReplacementReturns: number}; modelInputObservation?: unknown};
type TerminalSummary = Awaited<ReturnType<typeof runTerminalMockWorkflow>> & {
  accountScenario?: AccountScenario;
};

const self = fileURLToPath(import.meta.url);
export const healthFixtures = Object.freeze({
  select: {text: 'SELECT 1 AS id', expected: [{id: 1}]},
  join: nodeWarmSmallQueryFixtures.find(row => row.operation === 'warm-join'),
  aggregate: nodeWarmSmallQueryFixtures.find(row => row.operation === 'warm-decimal-sum'),
  status: {status: 'succeeded', revision: 'same original observed revision'},
  workflow: 'adapters/host-node/fixtures/mock-project-effect-public.mjs',
  workObservation: 'adapters/host-node/fixtures/work-observation.fixture.mjs',
  workflowProtocol: 'adapters/host-node/fixtures/mock-project-effect-protocol.fixture.mjs',
});

export async function execute(command: string, args: readonly string[],
  {cwd, raw, name, timeout = 600_000, env = process.env, observeFirstResult = false}: CommandOptions = {}): Promise<CommandResult & {pid: number}> {
  const start = process.hrtime.bigint();
  let stdout = '', stderr = '', overflow = false;
  const child = spawn(command, args, {cwd, env, stdio: ['ignore', 'pipe', 'pipe',...(observeFirstResult?['ipc' as const]:[])]});
  const firstResults:number[]=[];
  if(observeFirstResult)child.on('message',(value: {event?: string; pid?: number} | null)=>{
    if(value?.event==='first-result'&&value.pid===child.pid)firstResults.push(Number(process.hrtime.bigint()-start));
  });
  const collect = (key: 'stdout' | 'stderr') => (chunk: Buffer) => {
    if (Buffer.byteLength(stdout) + Buffer.byteLength(stderr) + chunk.length > 8 * 1024 ** 2) overflow = true;
    else if (key === 'stdout') stdout += chunk.toString(); else stderr += chunk.toString();
  };
  child.stdout!.on('data', collect('stdout')); child.stderr!.on('data', collect('stderr'));
  // The existing outer supervisor owns process-tree cancellation and deadlines.
  // A selected workflow phase keeps its existing 30s whole-child timer below.
  let timedOut = false;
  const timer = timeout ? setTimeout(() => {timedOut = true; child.kill('SIGTERM');}, timeout) : null;
  let terminal;
  try {
    terminal = await new Promise<ChildExit>((accept, reject) => {
      child.once('error', reject); child.once('close', (code, signal) => accept({code, signal}));
    });
  } finally {if (timer) clearTimeout(timer);}
  const result = {...terminal, pid: child.pid, timedOut, overflow,
    wallNs: Number(process.hrtime.bigint() - start),
    ...(observeFirstResult?{firstResultNs:firstResults.length===1?firstResults[0]:null,firstResultNotifications:firstResults.length}:{}),
    stdout, stderr};
  if (raw) {
    await writeFile(join(raw, name + '.stdout'), stdout, {flag: 'wx', mode: 0o600});
    await writeFile(join(raw, name + '.stderr'), stderr, {flag: 'wx', mode: 0o600});
    await writeFile(join(raw, name + '.command.json'), JSON.stringify({command, args, cwd, ...result}, null, 2) + '\n', {flag: 'wx', mode: 0o600});
  }
  if (terminal.code !== 0 || terminal.signal || timedOut || overflow) {
    throw Object.assign(new Error(`${name ?? command}: ${timedOut ? 'whole-child timeout' : overflow ? 'output limit' : `exit ${terminal.code}/${terminal.signal}`}\n${stderr.slice(-4096)}`), {commandResult: result});
  }
  return result as CommandResult & {pid: number};
}

export async function prepareHealthPackages({repository, root, source, retained, command, normalLifecycle = false,
  optionalProvider, includeOptional = false}: PackOptions) {
  assert.equal(typeof normalLifecycle, 'boolean');
  const destination = join(root, 'packages'); await mkdir(destination);
  let manifest: Manifest & Partial<RetainedSource>;
  if (retained) {
    // The ordinary collector's manifest contains actual filenames and complete
    // installed inventories. A retained source mismatch never triggers rebuild.
    if ((await lstat(retained)).isDirectory()) retained = join(retained, 'packed-client-packages.json');
    manifest = JSON.parse(await readFile(retained) as unknown as string);
    if (manifest.revision) {
      assert.equal(manifest.revision, source.sha, 'Original normal package source differs');
      assert.deepEqual(Object.keys(manifest.tarballs!).sort(), [...CLIENT_PACKAGES].sort());
      const original = manifest, directory = dirname(retained), entries = await readdir(directory);
      manifest = {sourceSha: original.revision!, originalManifestSha256: digest(await readFile(retained)), packages: []};
      for (const name of CLIENT_PACKAGES) {
        const matching = [];
        for (const file of entries.filter(file => file.endsWith('.tgz'))) {
          if (digest(await readFile(join(directory, file))) === original.tarballs![name]) matching.push(file);
        }
        assert.equal(matching.length, 1, `Exactly one original ${name} tarball required`);
        const file = matching[0], bytes = await readFile(join(directory, file));
        await copyFile(join(directory, file), join(destination, file));
        const unpacked = await unpack(join(destination, file), join(root, 'unpacked-' + name));
        const metadata = JSON.parse(await readFile(join(unpacked, 'package.json')) as unknown as string) as PackagingMetadata;
        assert.equal(metadata.name, '@actql/' + name);
        manifest.packages.push({name: metadata.name, version: metadata.version, file, bytes: bytes.length,
          sha256: digest(bytes), integrity: 'sha512-' + createHash('sha512').update(bytes).digest('base64'), files: await inventory(unpacked)});
      }
      retained = join(destination, 'ordinary-operation-packages.json');
      await writeFile(retained, JSON.stringify(manifest, null, 2) + '\n', {flag: 'wx'});
    }
    assert.equal(manifest.sourceSha, source.sha, 'Retained packages must match selected source SHA');
    assert.equal(source.dirty, false, 'Retained packages require clean matching source');
  } else {
    const packages = await packDistributionPackages({repository, destination,
      run: (cmd, args, cwd) => command(cmd, args, {cwd, name: `pack-${packagesCounter++}`})});
    manifest = {sourceSha: source.sha, source, packages: []};
    for (const pkg of packages) {
      const directory = await unpack(pkg.path, join(root, 'unpacked-' + pkg.name.slice(7)));
      manifest.packages.push({...pkg, path: undefined, integrity: 'sha512-' + createHash('sha512').update(await readFile(pkg.path)).digest('base64'), files: await inventory(directory)});
    }
    retained = join(destination, 'ordinary-operation-packages.json');
    await writeFile(retained, JSON.stringify(manifest, null, 2) + '\n', {flag: 'wx'});
  }
  assert.deepEqual(manifest.packages.map(row => row.name).sort(), CLIENT_PACKAGES.map(name => '@actql/' + name).sort());
  let providerShrinkwrap: ProviderShrinkwrap | undefined;
  if (optionalProvider !== undefined) {
    assert(retained && normalLifecycle, 'Optional provider requires original normal packages and lifecycle');
    const originalBytes = await readFile(join(optionalProvider, 'packed-client-packages.json'));
    const original = JSON.parse(originalBytes as unknown as string) as RetainedSource;
    assert.deepEqual(Object.keys(original).sort(), ['revision', 'tarballs']);
    assert.equal(original.revision, source.sha, 'Optional provider source differs');
    assert.deepEqual(Object.keys(original.tarballs), ['provider-ai-sdk']);
    assert.match(original.tarballs['provider-ai-sdk'], /^[a-f0-9]{64}$/u);
    await packedClientPackage({repository, name: 'provider-ai-sdk', destination,
      shared: optionalProvider, pack: () => {throw new Error('No optional provider packing fallback');}});
    const file = 'actql-provider-ai-sdk-0.0.0-development.tgz';
    const bytes = await readFile(join(destination, file));
    const unpacked = await unpack(join(destination, file), join(root, 'unpacked-provider-ai-sdk'));
    const metadata = JSON.parse(await readFile(join(unpacked, 'package.json')) as unknown as string) as PackagingMetadata;
    assert.equal(metadata.name, '@actql/provider-ai-sdk');
    assert.equal(metadata.version, '0.0.0-development');
    const shrinkwrap = JSON.parse(await readFile(join(unpacked, 'npm-shrinkwrap.json'), 'utf8')) as ProviderShrinkwrap;
    assert.equal(shrinkwrap.lockfileVersion, 3);
    assert.equal(shrinkwrap.name, metadata.name);
    assert.equal(shrinkwrap.packages['']?.name, metadata.name);
    assert.equal(shrinkwrap.packages[''].version, metadata.version);
    assert.deepEqual(shrinkwrap.packages[''].dependencies ?? {}, metadata.dependencies ?? {});
    providerShrinkwrap = shrinkwrap;
    manifest = {...manifest, optionalManifestSha256: digest(originalBytes), packages: [...manifest.packages,
      {name: metadata.name, version: metadata.version, file, bytes: bytes.length, sha256: digest(bytes),
        integrity: 'sha512-' + createHash('sha512').update(bytes).digest('base64'), files: await inventory(unpacked)}]};
    // The original required-five descriptor remains unchanged beside this selected installation.
    retained = join(destination, 'optional-provider-packages.json');
    await writeFile(retained, JSON.stringify(manifest, null, 2) + '\n', {flag: 'wx'});
  }
  const consumer = join(root, 'consumer'); await mkdir(consumer);
  const archives = manifest.packages.map(row => {
    assert.equal(row.file, row.file.split('/').at(-1));
    return resolve(dirname(retained!), row.file);
  });
  const dependencies = providerShrinkwrap === undefined ? undefined : Object.fromEntries(
    manifest.packages.map((row, index) => [row.name, 'file:' + relative(consumer, archives[index])]));
  await writeFile(join(consumer, 'package.json'), JSON.stringify({private: true, type: 'module', dependencies}) + '\n');
  if (providerShrinkwrap !== undefined) {
    // npm can resolve a local tarball's transitive dependencies afresh. Give
    // the consumer the producer's lock entries before the normal install.
    const {lockfileVersion, packages} = providerShrinkwrap;
    await writeFile(join(consumer, 'package-lock.json'), JSON.stringify({lockfileVersion,
      requires: true, packages: {...packages, '': {dependencies}}}) + '\n', {flag: 'wx'});
  }
  // The monitor supplies a private npm_config_cache to every subprocess.
  // npm's explicit option selects the already-prefetched cache for this install.
  await command('npm', ['install', ...(optionalProvider === undefined ? ['--offline'] : []),
    ...(process.env.ACTQL_TEST_NPM_CACHE ? ['--cache', packedNpmCache(root)] : []),
    normalLifecycle ? '--ignore-scripts=false' : '--ignore-scripts',
    '--no-audit', '--no-fund', '--no-save', includeOptional ? '--include=optional' : '--omit=optional',
    ...archives], {cwd: consumer, name: 'install-node'});
  await verifyNodeBenchmarkPackages(manifest, retained, consumer);
  return {manifest, manifestPath: retained, consumer};
}
let packagesCounter = 0;

export async function observeInstalledHealthNodeModules(consumer: string) {
  const modules = join(consumer, 'node_modules');
  const files = await installedModulesPayloadInventory(modules);
  const localManifest = '@actql/local-node/package.json';
  const manifest = files.some(file => file.path === localManifest)
    ? JSON.parse(await readFile(join(modules, localManifest), 'utf8')) : undefined;
  const binLinks = await inspectInstalledConnectorBins(modules, manifest);
  return {files, binLinks};
}

export async function distributionMetrics({repository, prepared, root, command, source, installedInventory}: {
  repository: string; prepared: Prepared; root: string; command: Command; source: Pick<Source, 'sha'>;
  installedInventory?: readonly InstalledRow[];
}) {
  const artifacts: {
    name: string; artifactKind: string; version: string; sourceSha: string;
    sha256: string; acquisitionBytes: number; file?: string;
    installedBytes?: number; bundled?: PackageFact['files']; gzipBytes?: number;
  }[] = [], metrics: HealthMetric[] = [];
  for (const pkg of prepared.manifest.packages) {
    const installed = pkg.files.reduce((sum, row) => sum + row.bytes, 0);
    artifacts.push({name: pkg.name, version: pkg.version, artifactKind: 'npm', sourceSha: source.sha,
      sha256: pkg.sha256, acquisitionBytes: pkg.bytes, installedBytes: installed, file: pkg.file,
      bundled: pkg.files.filter(row => /duckdb|wasmtime|\.wasm$|\.dylib$|\.so$/u.test(row.path))});
    metrics.push({id: 'tarball:' + pkg.name, kind: 'size', artifactKind: 'npm', target: pkg.name,
      value: pkg.bytes, unit: 'bytes', required: true, fixtureSha256: jsonDigest({kind: 'npm', name: pkg.name}), evidence: prepared.manifestPath});
  }
  const installed = installedInventory ?? (await observeInstalledHealthNodeModules(prepared.consumer)).files;
  for (const [target, names] of [['node-local', CLIENT_PACKAGES], ['remote-sdk', ['sdk', 'client-wire']]] as const) {
    const value = target === 'node-local' ? installed.reduce((sum, row) => sum + row.bytes, 0)
      : prepared.manifest.packages.filter(row => (names as readonly string[]).includes(row.name.slice(7))).flatMap(row => row.files).reduce((sum, row) => sum + row.bytes, 0);
    metrics.push({id: 'installed:' + target, kind: 'size', artifactKind: 'installed', target, value,
      required: true, unit: 'bytes', fixtureSha256: jsonDigest(names), evidence: prepared.manifestPath});
  }
  const browser = join(root, 'browser.mjs'), meta = join(root, 'browser-meta.json');
  await command(join(repository, 'node_modules/esbuild/bin/esbuild'), [
    join(prepared.consumer, 'node_modules/@actql/sdk/index.mjs'), '--bundle', '--platform=browser',
    '--format=esm', '--target=es2022', '--outfile=' + browser, '--metafile=' + meta], {cwd: repository, name: 'browser-bundle'});
  const metadata = JSON.parse(await readFile(meta) as unknown as string) as Metafile;
  assert(Object.keys(metadata.inputs).every(path => /node_modules\/@actql\/(?:sdk|client-wire)\//u.test(path)));
  assert(Object.values(metadata.outputs).every(row => row.imports.length === 0));
  const bytes = await readFile(browser);
  artifacts.push({name: 'remote-browser', artifactKind: 'browser', version: 'consumer-esm', sourceSha: source.sha,
    sha256: digest(bytes), acquisitionBytes: bytes.length, gzipBytes: gzipSync(bytes).length});
  for (const [id, kind, value] of [['browser-raw', 'browser', bytes.length], ['browser-gzip', 'browser-gzip', gzipSync(bytes).length]] as const) {
    metrics.push({id, kind: 'size', artifactKind: kind, target: 'remote-sdk', value, unit: 'bytes', required: true,
      fixtureSha256: jsonDigest({bundle: 'browser-esm-es2022', entry: '@actql/sdk'}), evidence: meta});
  }
  return {artifacts, metrics, installedInventory: installed};
}

const usage = () => ({peakRssBytes: process.resourceUsage().maxRSS * 1024,
  rssScope: 'Node resourceUsage.maxRSS high-water mark of this actual Node process; KiB converted to bytes; children excluded'});
export async function publicNodeSample(config: SampleConfig) {
  let client: LocalSession | undefined, primary: unknown;
  assert(['warm','prepare-existing-state',...nodeColdStateKinds].includes(config.kind));
  const report: SampleReport = {pid: process.pid, kind: config.kind, stateDir:config.stateDir, metrics: [], cleanup: {closed: false},
    phaseSpans:[],unobservedHostPhases:['initial activation','Request prepare/check/compile/Plan','execution','durable publication'],
    phaseScope:'Public boundaries; activation/preparation inside submission, execution/publication inside wait/all-rows are unresolved, never exclusive sums'};
  const begin=(name:string)=>{const span:ClockSpan={name,clock:'child-monotonic',parent:['product-import','public-open','first-close'].includes(name)?'public-lifecycle':'first-new-query',startNs:Number(process.hrtime.bigint()),endNs:null,completed:false};report.phaseSpans.push(span);return span;};
  const end=(span:ClockSpan)=>{span.endNs=Number(process.hrtime.bigint());span.completed=true;};
  const save = () => writeFile(config.output, JSON.stringify({...report, ...usage(),
    processCpu: process.cpuUsage()}, null, 2) + '\n', {mode: 0o600});
  // Every state is created by the actual public Host, never seeded from an old Run.
  globalThis.fetch = async () => {throw new Error('UnexpectedNetworkInHealthFixture');};
  const started = process.hrtime.bigint();
  try {
    const importing=begin('product-import');
    const {open} = await import(pathToFileURL(join(config.consumer, 'node_modules/@actql/node/index.mjs')).href) as
      Pick<typeof import('../packages/node/index.mjs'), 'open'>;end(importing);
    const opening=begin('public-open');client = await open({stateDir: config.stateDir});end(opening);
    report.importAndOpenNs = Number(process.hrtime.bigint() - started);
    const first = process.hrtime.bigint(),submitting=begin('new-run-submission');
    const original = await client.startSource(healthFixtures.select.text, {format: 'sql',
      requestId:`health-${config.kind}-${config.iteration??0}`});end(submitting);
    report.originalRunSha256 = jsonDigest(original.ref); // Actual original before wait.
    if(config.kind==='cold-existing-state') {
      assert.match(config.seedRunSha256!,/^[0-9a-f]{64}$/u);
      assert.notEqual(report.originalRunSha256,config.seedRunSha256,'Cold-existing must submit a NEW query');
    }
    const waiting=begin('wait-execution-publication');
    assert.equal((await original.wait()).status, 'succeeded');end(waiting);
    const materializing=begin('all-result-rows');
    assert.deepEqual(await original.result('main').all(), healthFixtures.select.expected);end(materializing);
    report.publicTiming = {kind: 'process-result-close', startNs: Number(started),
      observedNs: Number(process.hrtime.bigint())};
    report.firstQueryNs = Number(process.hrtime.bigint() - first);
    report.firstQueryTiming={clock:'child-monotonic',parent:'public-lifecycle',startNs:Number(first),endNs:report.publicTiming.observedNs};
    if(config.notifyFirstResult===true) {
      assert(process.send,'Selected child must retain the original parent IPC');
      process.send({event:'first-result',pid:process.pid});
    }
    if (config.kind === 'warm') {
      const state = await original.status();
      for (const [id, fixture] of [['warm-select', healthFixtures.select], ['warm-join', healthFixtures.join],
        ['warm-aggregate', healthFixtures.aggregate], ['warm-saved', healthFixtures.select], ['warm-status', healthFixtures.status]] as const) {
        const metric: WarmMetric = {id, samples: []}; report.metrics.push(metric);
        for (let iteration = 0; iteration < config.count!; iteration++) {
          const cpu = process.cpuUsage(), start = process.hrtime.bigint();
          let error;
          try {
            if (id === 'warm-status') {
              const observed = await original.status();
              assert.deepEqual({status: observed.status, revision: observed.revision}, {status: 'succeeded', revision: state.revision});
            } else if (id === 'warm-saved') assert.deepEqual(await original.result('main').all(), fixture.expected);
            else {
              const text = id === 'warm-select' ? `SELECT ${iteration + 2} AS id` : fixture!.text;
              assert.deepEqual(await client.sql(text).all(), id === 'warm-select' ? [{id: iteration + 2}] : fixture!.expected);
            }
          } catch (cause) {error = cause;}
          const used = process.cpuUsage(cpu);
          const end = process.hrtime.bigint();
          metric.samples.push({iteration, pid: process.pid, wallNs: Number(end - start),
            cpuUserUs: used.user, cpuSystemUs: used.system, cpuScope: 'actual Node collector process',
            ...usage(),
            ...(!error ? {publicTiming: {kind: id === 'warm-status' ? 'public-status' : 'public-result',
              startNs: Number(start), observedNs: Number(end), endNs: Number(end)}} : {}),
            completed: !error, verified: !error, ...(error ? {error: nodeBenchmarkFailure(error)} : {})});
          await save();
          if (error) throw error; // No retry, replay or sampling until green.
        }
      }
    }
  } catch (error) {primary = error; report.failure = nodeBenchmarkFailure(error);}
  finally {
    if (client) {
      const closing=begin('first-close');
      const close = process.hrtime.bigint();
      if (report.publicTiming) report.publicTiming.closeStartNs = Number(close);
      try {await client.close(); report.cleanup.closed = true;end(closing);}
      catch (error) {primary ??= error; report.cleanup.failure = nodeBenchmarkFailure(error);}
      report.closeNs = Number(process.hrtime.bigint() - close);
      if (report.publicTiming) report.publicTiming.closeEndNs = Number(process.hrtime.bigint());
    }
    if (report.publicTiming) report.publicTiming.endNs = Number(process.hrtime.bigint());
    await save();
  }
  if (primary) throw primary;
  return report;
}

export async function quickNodeMetrics({prepared, root, repository, command, counts, onMetric}: WorkflowOptions) {
  const warmOutput = join(root, 'warm-observation.json');
  let originalFailure: unknown;
  try {
    await command(process.execPath, [self, '--sample', JSON.stringify({kind: 'warm', count: counts.warmSamples,
      consumer: prepared.consumer, stateDir: join(root, 'warm-state'), output: warmOutput})], {cwd: root, name: 'node-warm'});
  } catch (error) {originalFailure = error;}
  // The child saves its original partial/failed samples before exiting. Publish
  // those observations too; never discard them behind the command exit error.
  let warm: SavedSample;
  try {warm = JSON.parse(await readFile(warmOutput) as unknown as string);}
  catch (error) {throw originalFailure ?? error;}
  for (const metric of warm.metrics) {
    const fixture = healthFixtures[metric.id.slice(5) as keyof typeof healthFixtures] ?? healthFixtures.select;
    await onMetric({...metric, kind: 'latency', target: 'node-local', temperature: 'warm', required: true, unit: 'ms',
      requiredSamples: counts.warmSamples, fixtureSha256: jsonDigest({fixture, count: counts.warmSamples}), evidence: warmOutput});
  }
  if (originalFailure) throw originalFailure;
  assert(warm.cleanup.closed);
  const peaks = [warm.peakRssBytes];
  // Preparation is an untimed setup for existing-state samples, by the SAME
  // installed candidate and its public open/query/all-rows/first-close path.
  // Cold-new below independently retains normal first initialization cost.
  const existingState=join(root,'cold-existing-state'),seedOutput=join(root,'cold-existing-preparation.json');
  let seedFailure: unknown,seedCommand: CommandResult | undefined;
  try {seedCommand=await command(process.execPath,[self,'--sample',JSON.stringify({kind:'prepare-existing-state',
    consumer:prepared.consumer,stateDir:existingState,output:seedOutput})],{cwd:root,name:'node-cold-existing-preparation'});}
  catch(error) {seedFailure=error;seedCommand=(error as CommandError)!.commandResult;}
  let seed:SavedSample;try {seed=JSON.parse(await readFile(seedOutput) as unknown as string);}catch(error) {throw seedFailure??error;}
  await onMetric({id:'cold-existing-state-preparation',kind:'reference',target:'node-local',required:false,
    value:seedCommand?.wallNs===undefined?null:seedCommand.wallNs/1e6,unit:'ms',fixtureSha256:jsonDigest(healthFixtures.select),evidence:seedOutput,
    scope:'Same-candidate public preparation/close; excluded only from existing-state population, not from cold-new',
    ...((seedFailure||!seed.cleanup.closed)?{status:'error',reason:'Existing-state preparation or first close failed'}:{})});
  if(seedFailure)throw seedFailure;
  assert(seed.cleanup.closed&&seed.originalRunSha256&&seed.stateDir===existingState);
  peaks.push(seed.peakRssBytes);
  const pids=new Set([warm.pid,seed.pid]);
  for(const kind of nodeColdStateKinds) {
    const base={kind:'latency',target:'node-local',temperature:'cold',stateKind:kind,required:true,unit:'ms',
      requiredSamples:counts.coldSamples,fixtureSha256:jsonDigest({fixture:healthFixtures.select,stateKind:kind}),evidence:root};
    const cold: Metric & {samples: ObservedSample[]}={...base,id:`${kind}-process-first-result-close`,samples:[],
      scope:'Parent launch -> natural child exit, including public all rows and first close; collector setup/IPC/report overhead retained'};
    const firstResult: Metric & {samples: ObservedSample[]}={...base,id:`${kind}-process-first-result`,samples:[],
      scope:'Parent launch -> received actual all-rows notification; IPC delivery is included, not subtracted'};
    const phases=nodeColdPublicPhases.map((phase): Metric & {samples: ObservedSample[]}=>({...base,id:`${kind}-${phase}`,samples:[],
      scope:`Child public ${phase}; nested in parent whole-process time, not an exclusive CPU/work partition`}));
    for(let iteration=0;iteration<counts.coldSamples;iteration++) {
      const output=join(root,`${kind}-${iteration}.json`);
      let commandFailure: unknown,observation: CommandResult | undefined;
      try {observation=await command(process.execPath,[self,'--sample',JSON.stringify({kind,iteration,
        consumer:prepared.consumer,stateDir:kind==='cold-existing-state'?existingState:join(root,`cold-new-state-${iteration}`),
        ...(kind==='cold-existing-state'?{seedRunSha256:seed.originalRunSha256}:{}),notifyFirstResult:true,output})],
        {cwd:root,name:`node-${kind}-${iteration}`,observeFirstResult:true});}
      catch(error) {commandFailure=error;observation=(error as CommandError)!.commandResult;}
      let child:SavedSample;try {child=JSON.parse(await readFile(output) as unknown as string);}catch(error) {throw commandFailure??error;}
      const valid=!commandFailure&&child.cleanup.closed&&child.pid===observation?.pid&&!pids.has(child.pid)&&
        child.kind===kind&&Number.isSafeInteger(observation!.firstResultNs)&&observation!.firstResultNs!>=0&&
        observation!.firstResultNs!<=observation!.wallNs&&observation!.firstResultNotifications===1;
      pids.add(child.pid);
      assert(Number.isSafeInteger(observation?.wallNs),'Original parent process clock unavailable; raw child report retained');
      const sample={iteration,pid:child.pid,wallNs:observation!.wallNs,
        cpuUserUs:child.processCpu.user,cpuSystemUs:child.processCpu.system,
        cpuScope:'Actual Node child through public close; final report write/exit excluded',
        peakRssBytes:child.peakRssBytes,rssScope:child.rssScope,publicTiming:child.publicTiming,
        completed:valid,verified:valid,firstResultNs:observation?.firstResultNs??null,
        stateKind:kind,stateDir:child.stateDir,preparation:kind==='cold-existing-state'?seedOutput:null,
        originalRunSha256:child.originalRunSha256,observation:output,
        phaseSpans:child.phaseSpans,firstQueryTiming:child.firstQueryTiming,unobservedHostPhases:child.unobservedHostPhases,
        ...(!valid?{error:child.failure??nodeBenchmarkFailure(commandFailure??new Error('Incomplete original child observation'))}:{})};
      cold.samples.push(sample);await onMetric(cold);peaks.push(child.peakRssBytes);
      if(Number.isSafeInteger(observation?.firstResultNs)) {
        firstResult.samples.push({...sample,wallNs:observation!.firstResultNs!,
          publicTiming:valid?{kind:'process-first-result',startNs:0,observedNs:observation!.firstResultNs!,endNs:observation!.firstResultNs!}:undefined});
      }else {firstResult.status='incomplete';firstResult.reason='No original all-rows notification; first Result unobserved';}
      await onMetric(firstResult);
      for(const [index,name] of nodeColdPublicPhases.entries()) {
        const span=child.phaseSpans?.find(span=>span.name===name);
        if(span?.completed===true)phases[index].samples.push({iteration,pid:child.pid,
          wallNs:span.endNs!-span.startNs,completed:true,verified:true,cpuAvailable:false,observation:output});
        else {phases[index].status=span?'error':'incomplete';
          phases[index].reason=span?'Original phase did not complete':'Phase unexecuted after earlier original failure';}
        await onMetric(phases[index]);
      }
      if(!valid)throw commandFailure??new Error('Incomplete original cold observation');
    }
  }
  await onMetric({id: 'peak-rss', kind: 'rss', target: 'node-local', value: Math.max(...peaks), unit: 'bytes',
    required: true, fixtureSha256: jsonDigest({fixtures: healthFixtures, counts}), evidence: warmOutput,
    scope: warm.rssScope, observationsBytes: peaks});
  return warm;
}

export async function mockWorkflowMetrics({prepared, root, repository, command, counts, onMetric,
  template = 'churn-risk-mock', variant = 'readme', accountScenario = 'default', adoptProject}: ColdWorkflowOptions & MockOptions) {
  assert(['default', 'explicit-operator-content'].includes(accountScenario));
  if (accountScenario !== 'default') assert.equal(variant, 'terminal-content');
  if (['terminal-infer', 'terminal-content'].includes(variant)) {
    assert.equal(template, 'churn-risk-mock');
    return terminalMockWorkflowMetrics({prepared, root, repository, command, counts, onMetric, template, variant: variant as TerminalVariant, accountScenario});
  }
  const multipleTargets = variant === 'multiple-targets';
  if (variant === 'two-models-mixed') assert(adoptProject, 'Mixed Apply requires the signed project');
  assert.ok(variant === 'readme' || multipleTargets && template === 'churn-risk-mock' ||
    ['two-models', 'two-models-whole', 'two-models-mixed', 'two-models-joined-inputs', 'two-models-joined-whole'].includes(variant) && template === 'deal-review-mock');
  const fixture = await readFile(join(repository, healthFixtures.workflow));
  const workFixture = await readFile(join(repository, healthFixtures.workObservation));
  const protocolFixture = await readFile(join(repository, healthFixtures.workflowProtocol));
  const multipleTargetFixture = multipleTargets ? await readFile(join(repository,
    'adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs')) : undefined;
  const files: Readonly<Record<string, string>> = multipleTargets ? multipleTargetMockProjectFiles()
    : variant === 'two-models-mixed' && adoptProject ? signedMixedDealReviewFiles()
    : variant !== 'readme' && adoptProject ? signedTwoModelDealReviewFiles(variant)
    : variant === 'two-models-joined-inputs' ? twoModelJoinedInputsDealReviewFiles()
    : variant === 'two-models-joined-whole' ? twoModelJoinedWholeDealReviewFiles()
    : variant === 'two-models-whole' ? twoModelWholeDealReviewFiles()
    : variant === 'two-models' ? twoModelDealReviewFiles() : projectTemplateFiles(template);
  const program = multipleTargets ? 'multiple-targets.program.json' : variant !== 'readme' ? 'deal-review.program.json'
    : template === 'deal-review-mock' ? 'deal-review.aql' : 'churn-risk.aql';
  const answers = Object.values((JSON.parse(files['actql.config.json']) as {mock: {answers: Record<string, string>}}).mock.answers)
    .map(path => path.replace(/^\.\//u, ''));
  const recoveryInputs = [program, ...answers];
  assert.equal(new Set(recoveryInputs).size, recoveryInputs.length);
  assert(recoveryInputs.every(path => Object.hasOwn(files, path)));
  assert.ok(['churn-risk-mock', 'deal-review-mock'].includes(template));
  const metric: Metric & {samples: ObservedSample[]} = {id: 'mock-workflow', kind: 'latency', target: 'node-local', temperature: 'cold', required: true,
    unit: 'ms', requiredSamples: counts.coldSamples, fixtureSha256: jsonDigest({fixture: digest(fixture), workObservation: digest(workFixture), workflowProtocol: digest(protocolFixture),
      ...(multipleTargetFixture === undefined ? {} : {multipleTargetFixture: digest(multipleTargetFixture)}), files}),
    template, variant, samples: [], evidence: root};
  for (let iteration = 0; iteration < counts.coldSamples; iteration++) {
    const project = join(root, `mock-project-${template}-${variant}-${iteration}`); await mkdir(project);
    for (const [name, bytes] of Object.entries(files)) {
      await mkdir(dirname(join(project, name)), {recursive: true}); await writeFile(join(project, name), bytes, {flag: 'wx'});
    }
    const originals = new Map(await Promise.all(recoveryInputs.map(async path => {
      const info = await lstat(join(project, path));
      assert(info.isFile() && info.nlink === 1);
      return [path, {dev: info.dev, ino: info.ino}] as const;
    })));
    await writeFile(join(project, 'workflow.mjs'), fixture, {flag: 'wx'});
    await writeFile(join(project, 'work-observation.fixture.mjs'), workFixture, {flag: 'wx'});
    await writeFile(join(project, 'mock-project-effect-protocol.fixture.mjs'), protocolFixture, {flag: 'wx'});
    if (multipleTargetFixture !== undefined) {
      await writeFile(join(project, 'mock-multiple-targets.fixture.mjs'), multipleTargetFixture, {flag: 'wx'});
    }
    await symlink(join(prepared.consumer, 'node_modules'), join(project, 'node_modules'), 'dir');
    const started = process.hrtime.bigint(), cpu = process.cpuUsage(), phases: PhaseReport<WorkflowSummary>[] = [];
    try {
      let environment: NodeJS.ProcessEnv | undefined;
      if (adoptProject !== undefined) {
        const home = join(project, 'operator-home');
        await mkdir(home, {mode: 0o700});
        environment = {...process.env, HOME: home};
        await adoptProject(project, environment);
      }
      for (const [phase, expected] of [['capture', variant === 'two-models-mixed' ? 11 : 10], ['approve', 11], ['recover', 7]] as const) {
        const args = [join(project, 'workflow.mjs'), phase, join(project, 'handoff.json'),
          ...(template === 'churn-risk-mock' && variant === 'readme' ? [] : [template]),
          ...(variant === 'readme' ? [] : [variant])];
        const record: PhaseReport<WorkflowSummary> = {phase, command: process.execPath, args, cwd: project,
          expectedAssertions: expected, completed: false, startedAt: new Date().toISOString()};
        phases.push(record);
        const path = join(project, `${phase}.observation.json`);
        await writeFile(path, JSON.stringify(record, null, 2) + '\n', {mode: 0o600, flag: 'wx'});
        let observation: CommandResult | undefined, phaseFailed = false, primary: unknown;
        try {
          if (phase !== 'capture') {
            for (const input of recoveryInputs) {
              await assert.rejects(lstat(join(project, input)), {code: 'ENOENT'});
            }
            record[phase === 'approve' ? 'originalInputsAbsentBeforeApproval' : 'originalInputsAbsentBeforeSaved'] = true;
          }
          observation = await command(process.execPath, args, {
            cwd: project, name: `workflow-${template}-${variant}-${iteration}-${phase}`, timeout: 30_000,
            ...(environment === undefined ? {} : {env: environment}),
          });
          Object.assign(record, {pid: observation.pid, wallNs: observation.wallNs,
            exitCode: observation.code, signal: observation.signal ?? null});
          const rows = observation!.stdout.trim().split('\n').map(line => JSON.parse(line) as OperationRow & WorkflowSummary);
          record.summary = rows.at(-1);
          record.operations = rows.filter(row => typeof row.step === 'string');
          // The command and its original outcome exist before fixture assertions.
          await writeFile(path, JSON.stringify(record, null, 2) + '\n');
          assert.equal(rows.filter(row => row.step && row.status === 'passed').length, expected);
          for (const row of record.operations) {
            const timing = row.timing;
            assert(timing && (['wallNs', 'cpuUserUs', 'cpuSystemUs'] as const).every(name =>
              Number.isSafeInteger(timing[name]) && timing[name] >= 0));
            assert(timing.wallNs > 0 && Date.parse(timing.endedAt) >= Date.parse(timing.startedAt));
          }
          assert.equal(record.summary!.status, 'passed'); assert.equal(record.summary!.firstFailedStep, null);
          assert.deepEqual(record.summary!.firstClose, {attempted: true, returned: true});
          const work = record.summary!.workObservation;
          assert.equal(work?.complete, true, 'Require actual lossless Source/Model/write observation');
          if (phase === 'capture') {
            assert.equal(work.sourceAcquisitionStarts, 2);
            assert.equal(work.modelCallStarts, multipleTargets ? 0 : variant === 'readme' ? 2 : 4);
            assert.equal(work.effectReplacementReturns, 0);
            if (['two-models-joined-inputs', 'two-models-joined-whole'].includes(variant)) {
              assert.deepEqual(record.summary!.modelInputObservation,
                {complete: true, modelCalls: 4, joinedInputs: 2, confirmationInputs: 2});
            }
          } else {
            assert.equal(work.sourceAcquisitionStarts, 0); assert.equal(work.modelCallStarts, 0);
            assert.equal(work.effectReplacementReturns, phase === 'approve' ? 2 : 0);
          }
          if (phase === 'capture') {
            // Only the authored inputs in this fresh private fixture may go.
            // The child has exited and its FIRST public close returned. Keep
            // config, captured state, target data and every original reference.
            // Approval must consume the completed capture, not reacquire its
            // Source or rerun Models from the removed Program/answer inputs.
            record.inputRemoval = {completed: false, paths: []};
            for (const input of recoveryInputs) {
              const selected = join(project, input), info = await lstat(selected);
              const original = originals.get(input);
              assert(info.isFile() && info.nlink === 1);
              assert.equal(info.dev, original!.dev); assert.equal(info.ino, original!.ino);
              assert.equal(await readFile(selected, 'utf8'), files[input]);
            }
            for (const input of recoveryInputs) {
              await unlink(join(project, input)); record.inputRemoval!.paths.push(input);
            }
            record.inputRemoval.completed = true;
          }
          if (phase === 'recover') {
            for (const input of recoveryInputs) {
              await assert.rejects(lstat(join(project, input)), {code: 'ENOENT'});
            }
            record.originalInputsAbsentAfterSaved = true;
          }
          record.assertions = expected; record.completed = true;
        } catch (error) {
          phaseFailed = true; primary = error;
          observation ??= (error as CommandError)?.commandResult;
          // A nonzero child can still have reported its original primary and
          // first-close outcome. Preserve those DATA without replacing it.
          try {
            const rows = observation!.stdout.trim().split('\n').map(line => JSON.parse(line) as OperationRow & WorkflowSummary);
            record.operations = rows.filter(row => typeof row.step === 'string');
            if (Object.hasOwn(rows.at(-1)!, 'firstClose')) record.summary = rows.at(-1);
          } catch {}
          try {
            const partial = JSON.parse(await readFile(join(project, `${phase}.pending.json`), 'utf8'));
            assert.equal(partial.phase, phase);
            assert(Number.isSafeInteger(observation?.pid) && observation!.pid! > 0);
            assert.equal(partial.pid, observation!.pid);
            record.partialObservation = partial;
          } catch (diagnosticError) {
            record.partialObservationUnavailable = nodeBenchmarkFailure(diagnosticError);
          }
          Object.assign(record, {pid: observation?.pid ?? null, wallNs: observation?.wallNs ?? null,
            exitCode: observation?.code ?? null, signal: observation?.signal ?? null,
            error: nodeBenchmarkFailure(error)});
          throw error;
        } finally {
          record.endedAt = new Date().toISOString();
          try {await writeFile(path, JSON.stringify(record, null, 2) + '\n');}
          catch (error) {if (phaseFailed) throw primary; throw error;}
        }
      }
      const used = process.cpuUsage(cpu);
      metric.samples.push({iteration, pid: process.pid, stateId: project, wallNs: Number(process.hrtime.bigint() - started),
        cpuUserUs: used.user, cpuSystemUs: used.system,
        cpuScope: 'actual workflow coordinator process only; separately recorded phase child CPU excluded',
        completed: true, verified: true, phases});
    } catch (error) {
      const used = process.cpuUsage(cpu);
      metric.samples.push({iteration, pid: process.pid, stateId: project, wallNs: Number(process.hrtime.bigint() - started),
        cpuUserUs: used.user, cpuSystemUs: used.system,
        cpuScope: 'actual workflow coordinator process only; separately recorded phase child CPU excluded',
        completed: false, verified: false, phases, error: nodeBenchmarkFailure(error)});
      await onMetric(metric); throw error;
    } finally {await unlink(join(project, 'node_modules'));}
    await onMetric(metric);
  }
  return metric;
}

// Same normal installation, command supervisor and functional report as the
// existing workflow. These terminal Programs have no approval phase; they do
// not weaken any Effect fixture's original phase/count/cleanup assertions.
async function terminalMockWorkflowMetrics({prepared, root, repository, command, counts, onMetric, template, variant, accountScenario}: TerminalOptions) {
  const selected = terminalMockScenario(variant), files = {...projectTemplateFiles(template), [selected.path]: selected.source};
  const members = ['adapters/host-node/fixtures/mock-project-terminal-public.mjs',
    'adapters/host-node/fixtures/work-observation.fixture.mjs',
    'adapters/host-node/fixtures/installed-family-content.fixture.mjs',
    'scripts/fixtures/record-approval/scoped-fds.fixture.mjs',
    'scripts/fixtures/external-rest/timed-installed-context.fixture.mjs'];
  const fixtures = new Map(await Promise.all(members.map(async path => [path, await readFile(join(repository, path))] as const)));
  const metric: Metric & {samples: ObservedSample[]} = {id: 'mock-workflow', kind: 'latency', target: 'node-local', temperature: 'cold', required: true,
    unit: 'ms', requiredSamples: counts.coldSamples, template, variant, samples: [], evidence: root,
    performanceAcceptance: false,
    qualification: 'Functional terminal public Result/Saved only; Content byte-derived envelope, not Store payload read',
    fixtureSha256: jsonDigest({files, fixtures: [...fixtures].map(([path, bytes]) => [path, digest(bytes)]),
      ...(accountScenario === 'default' ? {} : {accountScenario})})};
  if (accountScenario !== 'default') metric.accountScenario = accountScenario;
  for (let iteration = 0; iteration < counts.coldSamples; iteration++) {
    const project = join(root, `mock-project-${template}-${variant}-${iteration}`);await mkdir(project);
    for (const [path, bytes] of [...Object.entries(files), ...fixtures]) {
      await mkdir(dirname(join(project, path)), {recursive: true});
      await writeFile(join(project, path), bytes, {flag: 'wx', mode: 0o600});
    }
    const inputs = [selected.path, 'mock/churn-risk.v1.answers.yaml'];
    const originals = new Map(await Promise.all(inputs.map(async path => {
      const info = await lstat(join(project, path));assert(info.isFile() && info.nlink === 1);
      return [path, {dev: info.dev, ino: info.ino}] as const;
    })));
    await symlink(join(prepared.consumer, 'node_modules'), join(project, 'node_modules'), 'dir');
    const started = process.hrtime.bigint(), phases: PhaseReport<TerminalSummary>[] = [];
    let capturedPid: number | undefined, failed = false, primary: unknown;
    try {
      for (const phase of ['capture', 'recover'] as const satisfies readonly TerminalPhase[]) {
        const args = [join(project, members[0]), phase, variant, join(project, 'handoff.json')];
        if (accountScenario !== 'default') args.push(accountScenario);
        const record: PhaseReport<TerminalSummary> = {phase, command: process.execPath, args, cwd: project, status: 'running', completed: false};
        phases.push(record);
        const path = join(project, `${phase}.observation.json`);
        await writeFile(path, JSON.stringify(record, null, 2) + '\n', {flag: 'wx', mode: 0o600});
        let observed: CommandResult | undefined, failed = false;
        try {
          assert.equal(await readlink(join(project, 'node_modules')), join(prepared.consumer, 'node_modules'));
          if (phase === 'recover') for (const input of inputs) {
            await assert.rejects(lstat(join(project, input)), {code: 'ENOENT'});
          }
          observed = await command(process.execPath, args,
            {cwd: project, name: `workflow-${template}-${variant}-${iteration}-${phase}`, timeout: 30_000});
          record.pid = observed.pid;record.summary = JSON.parse(observed!.stdout.trim()) as TerminalSummary;
          assertTerminalMockObservation(record.summary, {variant, phase, pid: observed.pid!, capturedPid});
          if (accountScenario === 'default') assert.equal(Object.hasOwn(record.summary!, 'accountScenario'), false);
          else {
            assert.equal(Object.hasOwn(record.summary!, 'accountScenario'), true);
            assert.equal(record.summary!.accountScenario, accountScenario);
          }
          if (phase === 'capture') {
            capturedPid = observed.pid;
            assert.equal(await readlink(join(project, 'node_modules')), join(prepared.consumer, 'node_modules'));
            // Only these fresh authored inputs, after actual FIRST close/FD
            // checks. Their original Run/DB/key/Store and fixture config stay.
            for (const input of inputs) {
              const info = await lstat(join(project, input));assert(info.isFile() && info.nlink === 1);
              assert.equal(info.dev, originals.get(input)!.dev);assert.equal(info.ino, originals.get(input)!.ino);
              assert.equal(await readFile(join(project, input), 'utf8'), files[input]);
            }
            for (const input of inputs) await unlink(join(project, input));
            record.originalInputsRemovedAfterFirstClose = [...inputs];
          }
          record.status = 'passed';record.completed = true;
        } catch (cause) {
          failed = true;record.status = 'failed';record.error = nodeBenchmarkFailure(cause);
          observed ??= (cause as CommandError)?.commandResult;
          try {record.summary = JSON.parse(observed!.stdout.trim()) as TerminalSummary;} catch {}
          try {record.partialObservation = JSON.parse(await readFile(join(project, `${phase}.pending.json`), 'utf8'));}
          catch (error) {record.partialObservationUnavailable = nodeBenchmarkFailure(error);}
          throw cause;
        } finally {
          Object.assign(record, {pid: observed?.pid ?? null, exitCode: observed?.code ?? null,
            signal: observed?.signal ?? null, wallNs: observed?.wallNs ?? null});
          try {await writeFile(path, JSON.stringify(record, null, 2) + '\n');}
          catch (cause) {if (!failed) throw cause;}
        }
      }
      metric.samples.push({iteration, stateId: project, completed: true, verified: true, phases,
        wallNs: Number(process.hrtime.bigint() - started)});
    } catch (cause) {
      failed = true;primary = cause;
      metric.samples.push({iteration, stateId: project, completed: false, verified: false, phases,
        wallNs: Number(process.hrtime.bigint() - started), error: nodeBenchmarkFailure(cause)});
      try {await onMetric(metric);} catch { /* Preserve the original consumer failure. */ }
      throw cause;
    } finally {
      try {
        assert.equal(await readlink(join(project, 'node_modules')), join(prepared.consumer, 'node_modules'));
        await unlink(join(project, 'node_modules'));
      }
      catch (cause) {
        if (failed) throw new AggregateError([primary, cause], 'TerminalMockAliasCleanupFailed', {cause: primary});
        throw cause;
      }
    }
    await onMetric(metric);
  }
  return metric;
}

if (process.argv[1] && resolve(process.argv[1]) === self) {
  assert.equal(process.argv[2], '--sample');
  try {await publicNodeSample(JSON.parse(process.argv[3]));}
  catch (error) {console.error(JSON.stringify(nodeBenchmarkFailure(error))); process.exitCode = 1;}
  finally {if(process.connected)process.disconnect();}
}
