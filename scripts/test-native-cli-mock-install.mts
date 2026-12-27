// Positive installed acceptance, never an expected refusal or a skip. CI runs
// this independently of source-free acceptance on the same prepared Native
// release. Missing suppliers or approval continuation are failures.
import assert from 'node:assert/strict';
import {execFile, spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {lstat, mkdir, readFile, readdir, realpath, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import {basename, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {macOSProductVersion, platformKey} from '../packages/native-cli/bin/actql.mjs';
import {installedLocalRuntimeEnvironment} from '../packages/native-cli/lib/local-runtime.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {verifyNativeCliRelease, withNativeMockReleaseAdmission, originalNativeMockReleaseAdmission} from './native-cli-release.mjs';
import {serveNativeMockCampaign} from './native-mock-campaign.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {preparePackedClientInstallCache} from './prepare-packed-client-install-cache.mjs';
import {stageOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import {approvalCallCounts, assertApprovalCallCounts, approvalResources, approvalPhases, publishNativeApprovalReceipt, nativeApprovalObservationOptions,
  nativeApprovalObservedCommand, retainNativeApprovalObservation, observeNativeMockHarnessPhase} from './native-approval-performance.mjs';
import {captureNativeMockCommand, mockTemplates, observeDefaultNativeMockProject, runNativeCliMockScenario, runNativeNullableMockScenarios,
  runNativeFileCreateMockScenarios, runNativeFileNamedResults, runNativeMixedFileMockScenarios, runNativeOrderedFileMockScenarios,
  runNativeMixedDealReview, runNativeModelDeleteMockScenarios, runNativeSameResourceMockScenarios, runNativeSharedFileMockScenario} from './native-cli-mock-scenario.mjs';
import {expectedChanges, nativeLauncherEnvelope, nativeProjectAcceptanceObservations,
  requireNativeMockWork} from './native-cli-mock-scenario.mjs';
import {inventory, verifyPackageRelease} from './package-release.mjs';
import {assertReleaseProjectCohort, prepareReleaseProjectNode, retainReleaseProjectArchives, runReleaseProjectCli} from './release-project-sequence-install.mjs';
import {runReleaseProjectSequences, projectTargetSnapshot, requiredProjectReplacements, projectCliExpectedExit} from './release-project-sequences.mjs';
import {runNativeFileCurrentnessScenarios, runNativeSaveBeforeAllocationCancellationScenario,
  runNativeSaveCancellationScenario, runNativeSaveAfterSealCancellationScenario,
  runNativeAtomicPublicationCrashScenario} from './native-save-cancellation-scenario.mjs';
import {runNativeEffectReviewExpiryScenario, runNativeUnselectedEffectReviewExpiryScenario}
  from './native-effect-review-expiry-scenario.mjs';
import {runOriginalMockRegressions} from './native-cli-mock-regressions.mjs';
import type {NativeMockHarnessRecord} from './native-approval-performance.mjs';

type InstallOptions = ReturnType<typeof nativeApprovalObservationOptions> & {
  projectSequenceNodeRelease?: string; originalMockRegressions?: boolean;
};
type SharedFileOptions = {sharedFileMock: true} & Partial<Record<keyof InstallOptions, never>>;
type RunOptions = Partial<InstallOptions> & {sharedFileMock?: boolean;
  releaseAdmission?: ReturnType<typeof originalNativeMockReleaseAdmission>};
type NativeManifest = Awaited<ReturnType<typeof verifyNativeCliRelease>>;
type NodeManifest = Awaited<ReturnType<typeof verifyPackageRelease>>;
type StandardScenario = Awaited<ReturnType<typeof runNativeCliMockScenario<CommandRecord>>>;
type SharedScenario = Awaited<ReturnType<typeof runNativeSharedFileMockScenario<CommandRecord>>>;
type StagePorts = Parameters<typeof runReleaseProjectSequences>[0];
type RegressionPorts = Parameters<typeof runOriginalMockRegressions>[0];
type StageLabel = Parameters<RegressionPorts['cli']>[2];
type StageCli = Awaited<ReturnType<RegressionPorts['cli']>>;
type StageCase = (Parameters<StagePorts['persist']>[0] | Parameters<RegressionPorts['persist']>[0]) & {name?: string};
type Receipt = Parameters<typeof publishNativeApprovalReceipt>[0]['receipt'] & Record<string, unknown>;
type Work = ReturnType<typeof requireNativeMockWork>;
type ResourceFile = Awaited<ReturnType<typeof retainNativeApprovalObservation>>;
type ChildResult = {
  code: string | number | null; signal: NodeJS.Signals | null; pid?: number | null;
  killed?: boolean; stdout: string; stderr: string; childExitCode?: number | null;
};
type ChildFailure = Omit<Partial<ChildResult>, 'childExitCode'> & {exitCode?: number | null};
type CommandRecord = ChildResult & {
  command: string; args: readonly string[]; cwd: string; timeoutMs: number; elapsedMs: number; wallNs: number;
  observationFiles?: ResourceFile[]; resourceObservationIssue?: string;
  resources?: ReturnType<typeof approvalResources>; acceptance?: Work;
  measurement?: {sampler: string; wallIncludesSampler: boolean; diagnosticOnly?: boolean;
    acceptanceEligible?: boolean; instrumentation?: string};
};
type ObservedApproval = (StandardScenario | SharedScenario)['commands'][number] & {
  validationCalls?: ReturnType<typeof approvalCallCounts>; phases?: ReturnType<typeof approvalPhases>;
};

// The ordinary scenario already owns a durable waiting Run. Signals go to
// the verified installed Native executable after it prints the first revision.
async function observeInstalledStatusEntry({binary, launcher, cwd, runId, environment, launchEnvironment}: {
  binary: string; launcher: string; cwd: string; runId: string;
  environment: NodeJS.ProcessEnv; launchEnvironment: NodeJS.ProcessEnv;
}) {
  const execute = promisify(execFile);
  const status = ['status', runId, '--json'];
  const options = {cwd, env: environment, timeout: 15_000, maxBuffer: 65536};
  for (const signal of ['SIGINT', 'SIGTERM'] as const) {
    const watch = execute(binary, [...status, '--watch', '--until', 'final', '--timeout', '30s'], options);
    let stderr = '', progress: string | undefined, signalled = false;
    watch.child.stderr!.on('data', (chunk: Buffer | string) => {
      if (signalled) return;
      stderr += chunk.toString();
      const first = stderr.slice(0, stderr.indexOf('\n'));
      if (stderr.includes('\n') && /"status"\s*:\s*"waiting_checkpoint"/u.test(first)) {
        progress = first;
        signalled = watch.child.kill(signal);
      }
    });
    await assert.rejects(watch, (error: ChildFailure) => {
      assert.equal(signalled, true, error.stderr);
      assert.equal(JSON.parse(progress!).run_id, runId);
      assert.equal(error.code, 1, error.stderr);
      assert.equal(error.signal, null, error.stderr);
      assert.equal(error.stdout, '');
      assert.match(error.stderr!, /WaitAborted/u);
      assert.doesNotMatch(error.stderr!, /CleanupPending/u);
      return true;
    });
  }

  // Close the downstream reader before releasing the process to execute.
  async function observeBrokenOutput(launch: readonly string[], inheritedIgnore: boolean) {
    const setup = inheritedIgnore ? 'trap "" PIPE; ' : '';
    const broken = execute('/bin/sh', ['-c', setup + 'read -r ready && exec "$@"', 'actql-status-test',
      ...launch], {...options, env: inheritedIgnore ? environment : launchEnvironment});
    const rejected = assert.rejects(broken, (error: ChildFailure) => {
      assert.equal(error.code, inheritedIgnore ? 1 : 141, error.stderr);
      assert.equal(error.signal, null, error.stderr);
      if (inheritedIgnore) assert.match(error.stderr!, /stdout write failed/u);
      return true;
    });
    const closed = once(broken.child.stdout!, 'close');
    broken.child.stdout!.destroy();
    await closed;
    broken.child.stdin!.end('ready\n');
    await rejected;
  }
  await observeBrokenOutput([process.execPath, launcher, ...status], false);
  await observeBrokenOutput([binary, ...status], true);
}

// Hold the actual flock in a second process. A successful cancel and read
// while that process still owns it prove the ordinary entry uses the Journal.
async function observeInstalledCancellationWhileStoreLocked(
  root: string,
  run: (args: readonly string[], cwd: string) => Promise<CommandRecord>,
) {
  const project = join(root, 'native-cancel-while-store-locked');
  const command = async (args: readonly string[], cwd = project) => {
    const outcome = await run(args, cwd);
    assert.equal(outcome.code, 0, outcome.stderr);
    assert.equal(outcome.signal, null);
    return outcome.stdout;
  };
  await command(['init', '--template', 'deal-review-mock', project], root);
  const started = JSON.parse(await command(
    ['run', 'deal-review.aql', '--stop-before', 'commit', '--json']));
  assert.equal(started.status, 'waiting_checkpoint');
  const state = join(project, '.actql');
  const journal = new DatabaseSync(join(state, 'state/client.sqlite3'), {readOnly: true});
  const submissionFile = 'original-submission.json', referenceFile = 'original-run.json';
  try {
    const rows = journal.prepare(
      "SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
    assert.equal(rows.length, 1);
    const original = rows[0]!.body;
    assert(original instanceof Uint8Array);
    await writeFile(join(project, submissionFile), original, {mode: 0o600, flag: 'wx'});
  } finally {
    journal.close();
  }
  const original = JSON.parse(await command(['--mode', 'local', 'lookup-submission',
    '--submission-ref-file', submissionFile]));
  assert.equal(original.requestId, started.run_id);
  await writeFile(join(project, referenceFile), JSON.stringify(original.ref), {mode: 0o600, flag: 'wx'});
  const selector = ['--submission-ref-file', submissionFile, '--ref-file', referenceFile];
  const status = () => command(['--mode', 'local', 'status', ...selector, '--json']).then(value => JSON.parse(value));
  const before = await status();
  assert.equal(before.state.run_id, started.run_id);
  assert.equal(before.state.status, 'waiting_checkpoint');
  assert.equal(before.state.control.physical_stop, 'confirmed');
  assert.equal(before.cancellation_requested, undefined);
  assert.match(before.controlRevision, /^[0-9]+$/u);
  const locks = (await readdir(state, {withFileTypes: true, recursive: true}))
    .filter(entry => entry.isFile() && entry.name === '.actql-publication.lock');
  assert.equal(locks.length, 1, 'the installed original owns one Publication Store lock');
  const lockPath = join(locks[0]!.parentPath, locks[0]!.name);
  const holder = spawn('python3', ['-c',
    'import fcntl, sys; lock = open(sys.argv[1]); fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); print("held", flush=True); sys.stdin.buffer.read(1)',
    lockPath], {stdio: ['pipe', 'pipe', 'inherit']});
  const closed = once(holder, 'close');
  const args = [...selector, '--expected-revision', before.controlRevision,
    '--cancel-id', 'cancel-while-locked'];
  try {
    const [held] = await Promise.race([once(holder.stdout, 'data'), closed]);
    assert.equal(String(held).trim(), 'held');
    const reply = JSON.parse(await command(['--mode', 'local', 'cancel', ...args,
      '--operation-attempt-id', 'cancel-while-locked-attempt']));
    assert.equal(reply.action, 'accepted');
    assert.deepEqual(reply.ref, original.ref);
    const pending = await status();
    assert.equal(pending.state.run_id, started.run_id);
    assert.equal(pending.state.status, 'cancelled');
    assert.equal(pending.state.result_available, false);
    assert.equal(pending.state.control.physical_stop, 'confirmed');
    assert.equal(BigInt(pending.controlRevision), BigInt(before.controlRevision) + 1n);
    assert.equal(pending.cancellation_requested, true);
    const lookup = JSON.parse(await command(['--mode', 'local', 'lookup-cancellation', ...args]));
    assert.deepEqual(lookup.cancelRef, reply.cancelRef);
    assert.equal(lookup.action, 'accepted');
    assert.equal(holder.exitCode, null);
  } finally {
    holder.stdin.end();
    const [code, signal] = await closed;
    assert.equal(signal, null);
    assert.equal(code, 0);
  }
  return {held: true, accepted: true, status: 'cancelled', original: started.run_id};
}

const repository = fileURLToPath(new URL('../', import.meta.url));
export function nativeMockInstallOptions(extra: readonly string[], platform: string): InstallOptions | SharedFileOptions {
  if (extra.includes('--shared-file-mock')) {
    assert.deepEqual(extra, ['--shared-file-mock'], 'Shared-file Mock requires a separate acceptance invocation');
    return {sharedFileMock: true};
  }
  const selected = extra.findIndex(value => ['--release-project-sequences', '--original-mock-regressions'].includes(value));
  assert(selected < 0 || selected === extra.length - 2 && typeof extra[selected + 1] === 'string' && extra[selected + 1].length,
    'RC sequence selection requires exactly its Node RC directory');
  const options: InstallOptions = nativeApprovalObservationOptions(selected < 0 ? extra : extra.slice(0, selected), platform);
  if (selected >= 0) {
    assert.equal(platform, 'darwin', 'The additional RC profile is the reported Mac consumer');
    options.projectSequenceNodeRelease = extra[selected + 1];
    if (extra[selected] === '--original-mock-regressions') options.originalMockRegressions = true;
  }
  return options;
}

export async function openNativeMockInstallRegistry(root: string,
  native: {directory: string; manifest: NativeManifest},
  node?: {directory: string; manifest: NodeManifest}) {
  const cohorts = node ? [native, node] : [native];
  const transportVersion = node?.manifest.packages.find(item => item.name === '@actql/local-node')?.dependencies.undici;
  if (transportVersion === undefined) return openReleaseTestRegistry(cohorts);

  const cache = join(root, 'transport-cache');
  await preparePackedClientInstallCache(cache);
  const {directory, transport, duckdb} = await stageOrdinaryParityTransport(root, transportVersion, cache, repository);
  return openReleaseTestRegistry([...cohorts, {directory, manifest: {packages: [transport, ...duckdb]}}]);
}

export async function runNativeCliMockInstall(input: string, options: RunOptions = {}) {
  return runInstalledMock(input, options);
}

async function runInstalledMock(input: string, {measureResources = false, diagnoseSyscalls = false,
  releaseAdmission, projectSequenceNodeRelease, originalMockRegressions = false, sharedFileMock = false}: RunOptions,
  campaignIteration?: number) {
  assert(input, 'Native mock acceptance requires its fixed release directory');
  assert(!originalMockRegressions || projectSequenceNodeRelease !== undefined,
    'Original Mock regressions require the exact Node companion');
  assert(!sharedFileMock || (!measureResources && !diagnoseSyscalls && !releaseAdmission && !projectSequenceNodeRelease && !originalMockRegressions),
    'Shared-file Mock requires its own fixed release admission');
  const syscallTool = diagnoseSyscalls ? {
    path: '/usr/bin/strace',
    sha256: createHash('sha256').update(await readFile('/usr/bin/strace')).digest('hex'),
    version: (await promisify(execFile)('/usr/bin/strace', ['--version'], {encoding: 'utf8', timeout: 5000})).stdout.trim(),
  } : undefined;
  const harnessPhases: NativeMockHarnessRecord[] = [];
  const observe = <Value,>(phase: NativeMockHarnessRecord['phase'], action: () => Value,
    template?: typeof mockTemplates[number]) => observeNativeMockHarnessPhase(harnessPhases, phase, action, template);
  const directory = resolve(input);
  if (releaseAdmission !== undefined) releaseAdmission = originalNativeMockReleaseAdmission(releaseAdmission, directory);
  // Only the original ordered campaign worker can select approval-only iterations.
  const runControls = !sharedFileMock && (campaignIteration === undefined || campaignIteration === 0);
  const nativeManifestBytes = projectSequenceNodeRelease === undefined ? undefined
    : await readFile(join(directory, 'release.json'));
  const manifest = await observe('release-verification', async () => await (releaseAdmission ? releaseAdmission.verify() : verifyNativeCliRelease(directory)));
  const {source, glibc, platform, expectedArtifact} = await observe('source-platform-admission', () => {
    const source = checkoutState(repository);
    assert(source.clean, 'Installed mock acceptance requires clean source');
    assert.equal(source.revision, manifest.sourceSha, 'Fixtures and Native artifact must share the fixed source');
    const glibc = process.platform === 'linux'
      ? (process.report.getReport() as {header: {glibcVersionRuntime?: string}}).header.glibcVersionRuntime : undefined;
    const platform = platformKey({platform: process.platform, arch: process.arch, glibc});
    assert(manifest.platforms[platform], 'No fixed Native artifact for this platform');
    const expectedArtifact = manifest.artifacts.find(value => value.platform === platform);
    assert(expectedArtifact?.localRuntime, 'Mock acceptance requires the packaged Local runtime');
    return {source, glibc, platform, expectedArtifact};
  });
  let nodeDirectory: string | undefined, nodeManifest: NodeManifest | undefined,
    nodeManifestBytes: Buffer | undefined, nodeDevelopmentManifestBytes: Buffer | undefined;
  if (projectSequenceNodeRelease !== undefined) {
    assert.equal(typeof projectSequenceNodeRelease, 'string'); assert(projectSequenceNodeRelease.length);
    assert.equal(platform, 'darwin-arm64', 'The additional RC cases select the reported Mac platform');
    assert.equal(Number(process.versions.node.split('.')[0]), 24, 'Use actual Node24, not a relabelled Node22 receipt');
    assert(!diagnoseSyscalls && releaseAdmission === undefined, 'RC sequences are separate from formal/diagnostic campaigns');
    nodeDirectory = resolve(projectSequenceNodeRelease);
    nodeManifestBytes = await readFile(join(nodeDirectory, 'release.json'));
    nodeDevelopmentManifestBytes = await readFile(join(nodeDirectory, 'development/packed-client-packages.json'));
    nodeManifest = await verifyPackageRelease(nodeDirectory);
    assert.deepEqual(JSON.parse(nodeManifestBytes as unknown as string), nodeManifest);
    assertReleaseProjectCohort(manifest, nodeManifest);
  }
  const scratch = await observe('scratch-creation', () => createOwnedScratch({parent: tmpdir(), prefix: 'actql-native-mock-install-',
    label: 'Native mock public workflow external installation'}));
  const registry = await observe('registry-open', () => openNativeMockInstallRegistry(scratch.path, {directory, manifest},
    nodeManifest ? {directory: nodeDirectory!, manifest: nodeManifest} : undefined));
  const root = scratch.path, prefix = join(root, 'global'), records: CommandRecord[] = [],
    scenarios: (StandardScenario | SharedScenario)[] = [];
  // No inherited account, provider key, Host selection, library override, SDK or
  // private runtime path may rescue a missing installed Native implementation.
  const env = {PATH: process.env.PATH, HOME: join(root, 'home'), TMPDIR: join(root, 'tmp'), LANG: 'C.UTF-8',
    npm_config_registry: registry.url, npm_config_userconfig: join(root, 'npmrc'),
    npm_config_globalconfig: join(root, 'npmrc-global'), npm_config_cache: join(root, 'cache'),
    npm_config_proxy: '', npm_config_https_proxy: '', npm_config_update_notifier: 'false',
    NO_PROXY: '127.0.0.1,localhost'} as NodeJS.ProcessEnv & {HOME: string; TMPDIR: string};
  const execute = promisify(execFile);
  let receipt: Receipt | undefined, primary: unknown, failed = false;
  async function run(command: string, args: readonly string[], cwd = root, timeoutMs = 120_000,
    acceptance?: 'model-confirmations') {
    const started = process.hrtime.bigint();
    const resources = measureResources && command === process.execPath && args[1] === 'approve'
      ? join(root, `approval-resources-${records.length}.txt`) : undefined;
    const syscalls = resources && diagnoseSyscalls ? join(root, `approval-syscalls-${records.length}.txt`) : undefined;
    const observed = nativeApprovalObservedCommand(command, args, {platform: process.platform, resources, syscalls});
    let result: ChildResult;
    try {
      const childEnvironment = acceptance === undefined ? env
        : {...env, ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: acceptance};
      const options = {cwd, env: childEnvironment, timeout: timeoutMs, killSignal: 'SIGKILL' as const, maxBuffer: 8 * 1024 * 1024};
      const captured = command === process.execPath
        ? await captureNativeMockCommand(observed.command, observed.args,
          {...options, stderrPath: join(root, `command-${records.length}.stderr`)})
        : await execute(observed.command, observed.args, options);
      result = {...captured, code: 0, signal: null};
    } catch (error) {
      result = {code: (error as ChildFailure).code ?? null, signal: (error as ChildFailure).signal ?? null,
        pid: (error as ChildFailure).pid ?? null,
        killed: (error as ChildFailure).killed ?? false, stdout: (error as ChildFailure).stdout ?? '', stderr: (error as ChildFailure).stderr ?? '',
        ...((error as ChildFailure).exitCode !== undefined ? {childExitCode: (error as ChildFailure).exitCode} : {})};
    }
    const wallNs = Number(process.hrtime.bigint() - started);
    assert(Number.isSafeInteger(wallNs) && wallNs >= 0);
    const record: CommandRecord = {command, args, cwd, timeoutMs, elapsedMs: wallNs / 1e6, wallNs, ...result};
    if (resources) {
      record.observationFiles = [];
      for (const [kind, file] of [['resources', resources], ['syscalls', syscalls]] as const) {
        if (!file) continue;
        try {
          record.observationFiles.push(await retainNativeApprovalObservation(file,
            join(directory, `approval-${kind}-${basename(root)}-${records.length}.txt`), kind));
        } catch (error) { record.resourceObservationIssue ??= (error as Error).message; }
      }
      if (result.code === 0 && result.signal === null) {
        try { record.resources = approvalResources(await readFile(resources, 'utf8'), process.platform); }
        catch (error) { record.resourceObservationIssue ??= (error as Error).message; }
      }
      record.measurement = {sampler: '/usr/bin/time', wallIncludesSampler: true,
        ...(diagnoseSyscalls ? {diagnosticOnly: true, acceptanceEligible: false,
          instrumentation: 'strace -f -c; Node launcher and waited Native child'} : {})};
    }
    records.push(record);
    // Persist before any assertion, including the first unsupported binding.
    await writeFile(join(root, 'commands.json'), `${JSON.stringify(records, null, 2)}\n`);
    return record;
  }

  try {
    await observe('installation', async () => {
      await mkdir(prefix);
      await mkdir(env.HOME);
      await mkdir(env.TMPDIR);
      await mkdir(join(root, 'empty-path'));
      await writeFile(join(root, 'npmrc'), `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
      await writeFile(join(root, 'npmrc-global'), '');
      const installed = await run('npm', ['install', '-g', '--prefix', prefix, '--ignore-scripts',
        '--no-audit', '--no-fund', `actql@${manifest.cohort.packageVersion}`]);
      assert.equal(installed.code, 0, installed.stderr);
      assert.equal(installed.signal, null);
    });
    const packageRoot = join(prefix, 'lib/node_modules/actql');
    const launcher = join(prefix, 'bin/actql');
    const {platformRoot, artifact, binary} = await observe('installed-package-admission', async () => {
      assert.deepEqual((await readdir(join(packageRoot, 'node_modules/@actql'))).sort(), [`cli-${platform}`]);
      const platformRoot = join(packageRoot, 'node_modules/@actql', `cli-${platform}`);
      const artifact = JSON.parse(await readFile(join(platformRoot, 'artifact.json'), 'utf8')) as NativeManifest['artifacts'][number];
      assert.deepEqual(artifact, expectedArtifact);
      const binary = await readFile(join(platformRoot, 'bin/actql-native-client'));
      assert.equal(binary.length, manifest.platforms[platform].binaryBytes);
      assert.equal(createHash('sha256').update(binary).digest('hex'), manifest.platforms[platform].binarySha256);
      return {platformRoot, artifact, binary};
    });
    const verifyNativeArchives = nativeManifestBytes === undefined ? undefined
      : await retainReleaseProjectArchives(directory, manifest, nativeManifestBytes);
    const verifyNativeInputs = async () => {
      assert.deepEqual(checkoutState(repository), source);
      await verifyNativeArchives!();
      for (const path of [prefix, packageRoot, platformRoot]) {
        const info = await lstat(path);
        assert(info.isDirectory() && !info.isSymbolicLink());
      }
      assert.equal(await realpath(launcher), await realpath(join(packageRoot, 'bin/actql.mjs')));
      assert.deepEqual((await readdir(join(packageRoot, 'node_modules/@actql'))).sort(), [`cli-${platform}`]);
      for (const [name, path] of [['actql', packageRoot], [`@actql/cli-${platform}`, platformRoot]]) {
        const item = manifest.packages.find(value => value.name === name);
        assert(item);
        assert.deepEqual(await inventory(path, '', {ignoreInstalledDependencies: true}), item.files);
      }
    };
    const preparedNode = nodeManifest ? await prepareReleaseProjectNode({directory: nodeDirectory!,
      nativeManifest: manifest, originalNodeManifest: nodeManifest, originalNodeManifestBytes: nodeManifestBytes!,
      originalNodeDevelopmentManifestBytes: nodeDevelopmentManifestBytes!,
      root, repository, registry, run, verifySource: verifyNativeInputs}) : undefined;
    env.PATH = join(root, 'empty-path');
    env.ACTQL_NATIVE_TIMINGS = '1';
    env.ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS = '1';
    const runScenarioCommand = (args: readonly string[], cwd: string) => run(process.execPath, [launcher, ...args], cwd);
    const installedNative = join(platformRoot, 'bin/actql-native-client');
    const launchEnvironment = {PATH: env.PATH, HOME: env.HOME, TMPDIR: env.TMPDIR, LANG: env.LANG};
    const metadata = artifact.localRuntime!;
    const nativeEnvironment = installedLocalRuntimeEnvironment({root: platformRoot,
      expected: {sourceSha: artifact.sourceSha, platform, localRuntimeSha256: metadata.sha256},
      metadata, environment: launchEnvironment,
      platformFacts: {glibc, macOS: process.platform === 'darwin' ? macOSProductVersion() : undefined}});
    const saveCancellation = runControls ? await observe('save-time-cancellation', async () => {
      const locked = await observeInstalledCancellationWhileStoreLocked(root, (args, cwd) =>
        run(process.execPath, [launcher, ...args], cwd, undefined,
          diagnoseSyscalls && args[0] === 'run' ? 'model-confirmations' : undefined));
      const live = await runNativeSaveCancellationScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand, crash: false});
      await runNativeAtomicPublicationCrashScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand});
      const afterSeal = await runNativeSaveAfterSealCancellationScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand});
      const reopened = await runNativeSaveCancellationScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand, crash: true});
      const beforeAllocation = await runNativeSaveBeforeAllocationCancellationScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand});
      const headerRace = await runNativeSaveBeforeAllocationCancellationScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand, headerRace: true});
      const ordinaryHeaderRace = await runNativeSaveBeforeAllocationCancellationScenario({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand, headerRace: true, ordinaryProject: true});
      console.log('Native released CLI cancelled during a live save and recovered after process loss:',
        live, afterSeal, reopened, beforeAllocation, headerRace, ordinaryHeaderRace);
      const fileCurrentness = await runNativeFileCurrentnessScenarios({root, binary: installedNative,
        environment: nativeEnvironment, run: runScenarioCommand});
      return {locked, live, afterSeal, reopened, beforeAllocation, headerRace, ordinaryHeaderRace, fileCurrentness};
    }) : undefined;
    const reviewExpiry = runControls ? await observe('effect-review-expiry', async () => {
      const options = {root, binary: installedNative, environment: nativeEnvironment, run: runScenarioCommand};
      const selected = await runNativeEffectReviewExpiryScenario(options);
      console.log('Native released CLI reclaims an expired Effect Review:', selected);
      const recovery = await runNativeUnselectedEffectReviewExpiryScenario(options);
      console.log('Native released CLI resumes bounded recovery of expired Effect Reviews:', recovery);
      return {selected, recovery};
    }) : undefined;
    async function observeWaiting(cwd: string, runId: string) {
      const malformed = await runScenarioCommand(['status', '--unknown-status-option', '--json'], cwd);
      assert.equal(malformed.code, 2, malformed.stderr);
      assert.equal(malformed.signal, null);
      assert.equal(malformed.stdout, '');
      assert.match(malformed.stderr, /ACTQL_E_ARGUMENT_INVALID/u);
      await observeInstalledStatusEntry({binary: installedNative, launcher,
        cwd, runId, environment: nativeEnvironment, launchEnvironment});
    }
    let nullableUpdate: {
      caseSha256: string; decisions: Awaited<ReturnType<typeof runNativeNullableMockScenarios<CommandRecord>>>;
    } | undefined, mixedFileMutations: {
      caseSha256: string; decisions: Awaited<ReturnType<typeof runNativeMixedFileMockScenarios<CommandRecord>>>;
    } | undefined;
    let sameResourceMock: {
      caseSha256: string; decisions: Awaited<ReturnType<typeof runNativeSameResourceMockScenarios<CommandRecord>>>;
    } | undefined;
    let fileCreate: {caseSha256: string} &
      Awaited<ReturnType<typeof runNativeFileCreateMockScenarios<CommandRecord>>> | undefined;
    let fileNamedResults: Awaited<ReturnType<typeof runNativeFileNamedResults<CommandRecord>>> | undefined;
    let orderedFileMock: {
      caseSha256: string; cases: Awaited<ReturnType<typeof runNativeOrderedFileMockScenarios<CommandRecord>>>;
    } | undefined;
    let mixedApply: Awaited<ReturnType<typeof runNativeMixedDealReview<CommandRecord>>> | undefined;
    let modelBackedDelete: Awaited<ReturnType<typeof runNativeModelDeleteMockScenarios<CommandRecord>>> | undefined;
    if (sharedFileMock) {
      scenarios.push(await observe('shared-file-scenario', () => runNativeSharedFileMockScenario({root,
        launcherTimings: 'required', run: runScenarioCommand})));
      nullableUpdate = await observe('nullable-update-scenarios', async () => ({
        caseSha256: createHash('sha256').update(await readFile(new URL(
          '../adapters/host-node/fixtures/mock-nullable-update.fixture.mjs', import.meta.url))).digest('hex'),
        decisions: await runNativeNullableMockScenarios({root, launcherTimings: 'required', run: runScenarioCommand}),
      }));
      mixedFileMutations = await observe('mixed-file-mutation-scenarios', async () => ({
        caseSha256: createHash('sha256').update(await readFile(new URL(
          '../adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs', import.meta.url))).digest('hex'),
        decisions: await runNativeMixedFileMockScenarios({root, launcherTimings: 'required', run: runScenarioCommand}),
      }));
      sameResourceMock = await observe('same-resource-mutation-scenarios', async () => ({
        caseSha256: createHash('sha256').update(await readFile(new URL(
          '../adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs', import.meta.url))).digest('hex'),
        decisions: await runNativeSameResourceMockScenarios({root, launcherTimings: 'required', run: runScenarioCommand}),
      }));
      fileCreate = await observe('file-create-scenarios', async () => ({
        caseSha256: createHash('sha256').update(await readFile(new URL(
          '../adapters/connectors/salesforce/test/mock-file-create.fixture.mjs', import.meta.url))).digest('hex'),
        ...await runNativeFileCreateMockScenarios({root, launcherTimings: 'required', run: runScenarioCommand}),
      }));
      fileNamedResults = await observe('file-named-results', () => runNativeFileNamedResults({
        root, launcherTimings: 'required', run: runScenarioCommand, pairedRead: true,
      }));
      orderedFileMock = await observe('ordered-file-mutation-scenarios', async () => ({
        caseSha256: createHash('sha256').update(await readFile(new URL(
          '../adapters/host-node/fixtures/mock-ordered-file.fixture.mjs', import.meta.url))).digest('hex'),
        cases: await runNativeOrderedFileMockScenarios({root, launcherTimings: 'required', run: runScenarioCommand}),
      }));
      mixedApply = await observe('mixed-model-source-apply', () => runNativeMixedDealReview({
        root, launcherTimings: 'required',
        run: (args, cwd) => run(process.execPath, [launcher, ...args], cwd, 30_000),
      }));
      modelBackedDelete = await observe('model-backed-delete-scenarios', () => runNativeModelDeleteMockScenarios({
        root, launcherTimings: 'required', run: runScenarioCommand,
      }));
    } else {
      if (runControls) await observe('default-mock-project', () => observeDefaultNativeMockProject(root, runScenarioCommand));
      for (const template of mockTemplates) scenarios.push(await observe('scenario', () => runNativeCliMockScenario({
        root, template, launcherTimings: 'required', run: runScenarioCommand,
        observeWaiting: runControls && template === 'deal-review-mock'
          ? async (cwd, runId) => await observe('waiting-status-entry', () => observeWaiting(cwd, runId)) : undefined}), template));
      assert.equal(scenarios.length, 2, 'Both README and Quickstart must finish without skips');
    }
    for (const scenario of scenarios) {
      if (!sharedFileMock) {
        for (const phase of ['waiting-status', 'completed-status', 'saved-status']) {
          const status = scenario.commands.find(record => record.workflowPhase === phase);
          assert(status, phase);
          const evaluations = status.stderr.split('\n')
            .filter(line => line.startsWith('ACTQL_NATIVE_COUNTER '))
            .map(line => JSON.parse(line.slice('ACTQL_NATIVE_COUNTER '.length)) as {tag: number; count: number})
            .filter(counter => counter.tag === 35).map(counter => counter.count);
          assert.deepEqual(evaluations, [1], `${phase} must derive the same original RunRead authority once`);
        }
      }
      const approvals = scenario.commands.filter(record => record.args.includes('approve'));
      assert.equal(approvals.length, 1);
      const approval: ObservedApproval = approvals[0];
      approval.validationCalls = approvalCallCounts(approval);
      approval.phases = approvalPhases(approval, {requireCompleted: false});
      const scenarioName = 'template' in scenario ? scenario.template : 'shared-file-mock';
      console.log(`Native ${scenarioName} approval Current calls: ${approval.validationCalls.currentCalls}`);
      assertApprovalCallCounts(approval.validationCalls, approval.acceptance!.writes.length);
    }
    let projectSequences: StageCase[] | undefined;
    if (preparedNode) {
      const verify = preparedNode.verify;
      const verifyRelease = async () => {
        await verify();
        await observe('release-verification', async () => {
          assert.deepEqual(await verifyNativeCliRelease(directory), manifest);
          await preparedNode.verifyRelease();
        });
        await verify();
      };
      const cli = async (args: readonly string[], cwd: string, label: StageLabel): Promise<StageCli> => {
        await verify();
        const change = expectedChanges[label.template];
        let minimumWrites = change.rows.length;
        if (args[0] === 'approve') {
          minimumWrites = requiredProjectReplacements(label.template, (await projectTargetSnapshot(cwd)).bytes);
        }
        let value: CommandRecord | undefined, primary: unknown, failed = false;
        try {value = await runReleaseProjectCli(run, launcher, args, cwd);
          assert.equal(value.code, projectCliExpectedExit(args, label), value.stderr); assert.equal(value.signal, null);
          const groups = nativeProjectAcceptanceObservations(nativeLauncherEnvelope(value.stderr, 'required').native);
          assert(groups.length > 0, 'Missing original Native work observation');
          value.acceptance = requireNativeMockWork(args, groups, label.readonly ? 0 : change.rows.length,
            {minimumWrites: label.readonly ? 0 : minimumWrites});
        } catch (cause) {primary = cause; failed = true;}
        try {await verify();} catch (cause) {if (!failed) {primary = cause; failed = true;}}
        if (failed) throw primary;
        return value as StageCli;
      };
      let sequenceFailure: unknown, sequenceFailed = false;
      try {
        projectSequences = await observe(originalMockRegressions ? 'original-mock-regressions' : 'release-project-sequences',
          () => (originalMockRegressions ? runOriginalMockRegressions : runReleaseProjectSequences)({
          root: preparedNode.projects, cli, node: preparedNode.node,
          persist: (value: StageCase) => writeFile(join(preparedNode.cases, `${value.template}-${value.family}${value.name ? '-' + value.name : ''}.json`),
            JSON.stringify(value) + '\n', {flag: 'wx', mode: 0o600}),
        }));
        assert(projectSequences.length && projectSequences.every(value => value.complete));
      } catch (error) {sequenceFailure = error; sequenceFailed = true;}
      try {await verifyRelease();}
      catch (error) {if (!sequenceFailed) {sequenceFailure = error; sequenceFailed = true;}}
      if (sequenceFailed) throw sequenceFailure;
    }
    await observe('installed-integrity', async () => {
      assert.deepEqual(await readFile(join(platformRoot, 'bin/actql-native-client')), binary);
      assert.deepEqual(checkoutState(repository), source);
    });
    receipt = {version: 'actql-native-cli-install-acceptance/0.1',
      scope: sharedFileMock ? 'local-shared-file-mock-approval-recovery' : 'local-mock-approval-recovery',
      cliSourceSha: manifest.sourceSha, platform, node: process.version, glibc: glibc ?? null, artifact,
      scriptSha256: createHash('sha256').update(await readFile(fileURLToPath(import.meta.url))).digest('hex'),
      scenarioSha256: createHash('sha256').update(await readFile(new URL('./native-cli-mock-scenario.mjs', import.meta.url))).digest('hex'),
      cliPackages: manifest.packages.map(({name, version, sha256}) => ({name, version, sha256})),
      registry: 'private-loopback-fixed-RC', registryRequests: registry.requested,
      publicRegistryPublication: 'not-tested', harnessPhases, scenarios, records, saveCancellation, reviewExpiry,
      ...(nullableUpdate === undefined ? {} : {nullableUpdate}),
      ...(mixedFileMutations === undefined ? {} : {mixedFileMutations}),
      ...(fileCreate === undefined ? {} : {fileCreate}),
      ...(orderedFileMock === undefined ? {} : {orderedFileMock}),
      ...(sameResourceMock === undefined ? {} : {sameResourceMock}),
      ...(fileNamedResults === undefined ? {} : {fileNamedResults}),
      ...(mixedApply === undefined ? {} : {mixedApply}),
      ...(modelBackedDelete === undefined ? {} : {modelBackedDelete}),
      ...(projectSequences ? {projectSequences, originalMockRegressions, nodeSourceSha: nodeManifest!.sourceSha,
        nodePackages: nodeManifest!.packages.map(({name, version, sha256, integrity}) => ({name, version, sha256, integrity}))} : {}),
      ...(diagnoseSyscalls ? {diagnosticOnly: true, acceptanceEligible: false,
        diagnostic: {purpose: 'native-approval-syscall-summary', tool: syscallTool,
          qualification: 'one instrumented workflow; not formal latency or a replacement for failed samples'}} : {}),
      unverified: ['live providers', 'crash or power-loss fault injection', 'other platforms',
        ...(projectSequences ? ['whole OS FD census and physical-stop ACK for additional sequence cases',
          'CLI static provider_io is its public projection; independent no-I/O component evidence remains separate'] : [])]};

  } catch (error) {primary = error; failed = true;}
  finally {
    try {await observe('registry-close', async () => { await registry.close(); });}
    catch (error) {
      if (!failed) throw error;
      console.error('Native Mock registry cleanup did not confirm after the original failure');
    }
  }
  if (failed) throw primary;
  releaseAdmission?.assertCurrent();
  // Successful evidence is published only after every child has exited and the
  // private registry has confirmed closure. Cleanup failure is not acceptance.
  const receiptFile = join(directory, `${diagnoseSyscalls ? 'mock-syscalls' : 'mock-install'}-${platform}-${Date.now()}.json`);
  await publishNativeApprovalReceipt({receipt: receipt!, receiptFile, measureResources, sharedFileMock, scratch});

  return receiptFile;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [input, ...extra] = process.argv.slice(2);
  if (extra[0] === '--campaign-worker') {
    assert.equal(extra.length, 2);
    const count = Number(extra[1]);
    assert([3, 30].includes(count), 'Unknown Native Mock campaign population');
    await serveNativeMockCampaign(count, consume => withNativeMockReleaseAdmission(input, async admission => {
      for (let iteration = 0; iteration < count; iteration++) await consume(iteration,
        () => runInstalledMock(input, {measureResources: true, releaseAdmission: admission}, iteration));
    }));
  } else {
    const options = nativeMockInstallOptions(extra, process.platform);
    assert(input, 'usage: test-native-cli-mock-install.mjs <fixed-CLI-RC> ' +
      '[--measure-approval-resources] [--diagnose-approval-syscalls] ' +
      '[--release-project-sequences <Node-RC> | --original-mock-regressions <Node-RC>] ' +
      'or <fixed-CLI-RC> --shared-file-mock');
    await runNativeCliMockInstall(input, options);
  }
}
