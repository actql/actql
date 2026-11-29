// Consumes authenticated staging paths supplied by the existing release
// runners. This fixture never builds, downloads or relabels release packages.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, realpath, unlink, writeFile} from 'node:fs/promises';
import {isAbsolute, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {inventory, verifyPackageRelease} from './package-release.mjs';
import {admitInstalledDevelopmentClosure, verifyPackedOrdinaryNodePackages} from './ordinary-packed-client.mjs';
import {verifyNativeCliRelease} from './native-cli-release.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {createOrdinaryParityState} from './ordinary-parity-state.mjs';
import {nativeFirstClosePid} from './native-cli-mock-scenario.mjs';
import {readOrdinaryParityCases} from './ordinary-parity-cases.mjs';
import {stageOrdinaryParityTransport, verifyInstalledOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import type {WireDeliveryAttemptLookup} from '@actql/client-wire';

type Stage = Readonly<{directory: string; manifestSha256: string}>;
type PythonStage = Stage & Readonly<{interpreter: string; consumer: string}>;
type NodeStage = Stage & Readonly<{kind?: 'release' | 'development'}>;
type StagedPackages = Readonly<{sourceSha: string; node: NodeStage; native: Stage; python?: PythonStage}>;
type Observation = Readonly<{stage: 'observed'; phase: 'run' | 'saved'; pid: number; fixtureSha256: string;
  caseId: string; ref: unknown; status: string; resultName: string; rows: readonly unknown[];
  readerComplete: boolean; submissionCalls: number; originalDeliveryRecovered: boolean;
  delivery: Extract<WireDeliveryAttemptLookup, {kind: 'found'}>}>;
type Command = Awaited<ReturnType<typeof runNativeInstallCommand>>;

const repository = fileURLToPath(new URL('../', import.meta.url));
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const [sourceSha, stagePath, destination, mode, caseId, ...extra] = process.argv.slice(2);
assert(sourceSha && /^[a-f0-9]{40}$/u.test(sourceSha) && stagePath && destination &&
  isAbsolute(stagePath) && isAbsolute(destination) && extra.length === 0 &&
  ((mode === undefined || mode === '--node-native') && caseId === undefined ||
    mode === '--corpus-case' && caseId !== undefined && /^compat-\d{2}$/u.test(caseId)),
  'Expected source, authenticated staging, fresh output, and optional corpus case');
assert(relative(repository, resolve(destination)).startsWith('../'), 'The consumer must be outside checkout');
const inputs = await readOrdinaryParityCases(caseId);
const supplemental = mode === '--corpus-case' ? inputs[0]?.original : undefined;

const stage = JSON.parse(await readFile(stagePath, 'utf8')) as StagedPackages;
assert.equal(stage.sourceSha, sourceSha);
const originalProductDelta = execFileSync('git', ['--no-replace-objects', 'diff', '--name-only',
  sourceSha, 'HEAD', '--', 'src', 'adapters', 'spec', 'packages', 'moon.mod', 'moon.lock',
  'toolchain.json', 'package.json', 'package-lock.json'], {cwd: repository, encoding: 'utf8'});
assert.equal(originalProductDelta, '', 'Staged packages differ from the consumer checkout product inputs');
if (mode !== '--node-native') assert(stage.python, 'Ordinary parity requires a same-source Python cohort');
async function manifestIdentity(value: Stage, name = 'release.json') {
  assert(isAbsolute(value.directory) && /^[a-f0-9]{64}$/u.test(value.manifestSha256));
  const path = join(value.directory, name);
  assert.equal(sha(await readFile(path)), value.manifestSha256, 'Authenticated manifest changed');
  return path;
}
const nodeKind = stage.node.kind ?? 'release';
assert(nodeKind === 'release' || nodeKind === 'development', 'Unsupported Node package cohort');
const nodeManifest = nodeKind === 'release' ? 'release.json' : 'packed-client-packages.json';
await manifestIdentity(stage.node, nodeManifest);
await manifestIdentity(stage.native);
const nativePackages = await verifyNativeCliRelease(stage.native.directory);
assert.equal(nativePackages.sourceSha, sourceSha);
const key = process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64'
  : process.platform === 'linux' && process.arch === 'x64' ? 'linux-x64-gnu' : undefined;
assert(key && nativePackages.platforms[key], 'No admitted Native package for this platform');
const platformPackage = nativePackages.packages.find(item => item.name === `@actql/cli-${key}`);
const launcherPackage = nativePackages.packages.find(item => item.name === 'actql');
assert(platformPackage && launcherPackage);

await mkdir(destination, {mode: 0o700});
const root = await realpath(destination);
assert(relative(repository, root).startsWith('../'), 'The consumer must be outside checkout');
const nodeRelease = nodeKind === 'release' ? await verifyPackageRelease(stage.node.directory) : undefined;
const nodeDevelopment = nodeRelease === undefined
  ? await verifyPackedOrdinaryNodePackages({packages: stage.node.directory, sourceSha, output: root}) : undefined;
const nodePackages = nodeRelease ?? nodeDevelopment!.manifest;
assert.equal(nodePackages.sourceSha, sourceSha);
const nodeVersion = nodeRelease?.cohort.packageVersion ?? '0.0.0-development';
const registryNodePackages = nodeRelease ?? {
  packages: nodePackages.packages.map(pkg => ({...pkg, version: nodeVersion})),
};
const nodeFixture = join(root, 'ordinary-parity-node.mjs');
await copyFile(join(repository, 'scripts/fixtures/ordinary-parity-node.mjs'), nodeFixture);
const pythonFixture = join(root, 'ordinary-parity-python.py');
await copyFile(join(repository, 'scripts/fixtures/ordinary-parity-python.py'), pythonFixture);
const localName = '@actql/local-node';
const localDependencies = nodeRelease === undefined ? nodeDevelopment!.archived.get(localName)?.dependencies
  : nodeRelease.packages.find(pkg => pkg.name === localName)?.dependencies;
const selectedTransport = localDependencies?.undici === undefined ? undefined
  : await stageOrdinaryParityTransport(root, localDependencies.undici, process.env.ACTQL_TEST_NPM_CACHE);
const registry = await openReleaseTestRegistry([
  {directory: stage.node.directory, manifest: registryNodePackages},
  {directory: stage.native.directory, manifest: nativePackages},
  ...(selectedTransport ? [{directory: selectedTransport.directory, manifest: {packages: [selectedTransport.transport]}}] : []),
]);
const commands: Command[] = [];
const cases: Record<string, unknown> = {};
let primary: unknown;
let registryCloseReturned = false;
let nodeTransport: Awaited<ReturnType<typeof verifyInstalledOrdinaryParityTransport>> | undefined;
try {
  const env: NodeJS.ProcessEnv = {...process.env};
  for (const variable of Object.keys(env)) {
    if (/^(?:npm_config_|NODE_PATH$|PYTHONPATH$|PYTHONHOME$|ACTQL_NATIVE_TIMINGS(?:_RAW)?$|ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS$)/iu.test(variable)) delete env[variable];
  }
  const npmrc = join(root, 'npmrc'), global = join(root, 'npmrc-global');
  await writeFile(npmrc, `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
  await writeFile(global, '');
  Object.assign(env, {npm_config_registry: registry.url, npm_config_userconfig: npmrc,
    npm_config_globalconfig: global, npm_config_cache: join(root, 'npm-cache'),
    npm_config_proxy: '', npm_config_https_proxy: '', NO_PROXY: '127.0.0.1,localhost', npm_config_update_notifier: 'false'});
  async function command(executable: string, args: string[], cwd = root, state?: string, childEnv = env) {
    try {
      const record = await runNativeInstallCommand(executable, args, {cwd, env: childEnv,
        ...(state === undefined ? {} : {state})});
      commands.push(record);
      return record;
    } catch (error) {
      const failed = (error as {commandRecord?: Command}).commandRecord;
      if (failed) commands.push(failed);
      throw error;
    }
  }
  await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
  await command('npm', ['install', '--ignore-scripts', '--no-audit', '--no-fund',
    `@actql/node@${nodeVersion}`, `actql@${nativePackages.cohort.packageVersion}`]);
  const launcherRoot = join(root, 'node_modules', 'actql');
  const possiblePlatformDirs = [join(root, 'node_modules', platformPackage.name),
    join(launcherRoot, 'node_modules', platformPackage.name)];
  const platformDir = await Promise.any(possiblePlatformDirs.map(path => realpath(path)));
  async function verifyInstalled() {
    if (selectedTransport) nodeTransport = await verifyInstalledOrdinaryParityTransport(root, registry, selectedTransport);
    const installedNodePackages = nodeDevelopment === undefined ? nodePackages.packages
      : await admitInstalledDevelopmentClosure(selectedTransport ? {
        ...nodeDevelopment,
        manifest: {...nodeDevelopment.manifest, packages: [...nodeDevelopment.manifest.packages, selectedTransport.evidence]},
        archived: new Map([...nodeDevelopment.archived, [selectedTransport.transport.name, selectedTransport.metadata]]),
      } : nodeDevelopment, root);
    for (const pkg of installedNodePackages) {
      assert.deepEqual(await inventory(join(root, 'node_modules', pkg.name)), pkg.files);
    }
    assert.deepEqual(await inventory(launcherRoot, '', {ignoreInstalledDependencies: true}), launcherPackage!.files);
    assert.deepEqual(await inventory(platformDir), platformPackage!.files);
  }
  await verifyInstalled();

  const python = mode === '--node-native' ? undefined : stage.python!;
  const verifyPython = async () => {
    if (!python) return;
    assert(isAbsolute(python.interpreter) && isAbsolute(python.consumer));
    const manifest = await manifestIdentity(python, 'cohort.json');
    const verifier = join(repository, 'scripts/benchmark-ordinary-processes.py');
    await command(python.interpreter, ['-I', '-B', '-c',
      'import importlib.util, pathlib, runpy, sys\n'
      + 'runner, manifest, consumer, source = sys.argv[1:]\n'
      + 'assert pathlib.Path(importlib.util.find_spec("actql").origin).parent.parent == pathlib.Path(consumer)\n'
      + 'runpy.run_path(runner)["verify_packages"]("python", pathlib.Path(manifest), pathlib.Path(consumer), source)',
      verifier, manifest, python.consumer, sourceSha]);
    await manifestIdentity(python, 'cohort.json');
  };
  await verifyPython();
  for (const {bytes, value: fixture, digest: fixtureSha256, original} of inputs) {
    const caseRoot = join(root, fixture.id);
    await mkdir(caseRoot, {mode: 0o700});
    const firstCommand = commands.length;
    const observed: Observation[] = [];
    const native: Record<string, unknown> = {};
    const fixturePath = join(caseRoot, 'case.json');
    await writeFile(fixturePath, bytes, {flag: 'wx', mode: 0o600});
    const expectedOutput = Buffer.from(fixture.expected.rows.map(row => JSON.stringify(row) + '\n').join(''));
    const expectedOutputSha256 = sha(expectedOutput);
    const sinkOutputs: Record<string, string> = {};
    async function retainSink(path: string) {
      const bytes = await readFile(path);
      assert.deepEqual(bytes, expectedOutput);
      sinkOutputs[relative(caseRoot, path)] = bytes.toString('base64');
    }

    async function phases(runtime: string, executable: string, prefixes: string[]) {
      const {state, originalFile} = await createOrdinaryParityState(caseRoot, runtime);
      const records: Observation[] = [];
      for (const phase of ['run', 'saved'] as const) {
        const record = await command(executable, [...prefixes, phase, state, fixturePath, originalFile], caseRoot, state);
        const rows = record.stdout.trim().split('\n').map(line => JSON.parse(line) as {stage?: string});
        const matches = rows.filter(line => line.stage === 'observed');
        assert.equal(matches.length, 1);
        const value = matches[0] as Observation;
        assert.equal(value.fixtureSha256, fixtureSha256);
        assert.equal(value.caseId, fixture.id);
        assert.equal(value.pid, record.pid);
        assert.equal(value.phase, phase);
        assert.equal(value.status, fixture.expected.status);
        assert.equal(value.resultName, fixture.expected.resultName);
        assert.deepEqual(value.rows, fixture.expected.rows);
        assert.equal(value.readerComplete, true);
        assert.equal(value.submissionCalls, phase === 'run' ? 1 : 0);
        assert.equal(value.originalDeliveryRecovered, phase === 'saved');
        await retainSink(originalFile + '.' + phase + '.jsonl');
        assert.equal(value.delivery.kind, 'found');
        assert.equal(value.delivery.attempt.result_name, fixture.expected.resultName);
        assert.equal(value.delivery.record?.state, 'succeeded');
        assert.equal(value.delivery.hostReleaseReceipt?.delivered_byte_count, expectedOutput.length);
        assert.equal(value.delivery.hostReleaseReceipt?.delivered_sha256, expectedOutputSha256);
        records.push(value);
        observed.push(value);
      }
      const [initial, saved] = records;
      assert(initial && saved, 'Both original parity processes must be observed');
      assert.notEqual(initial.pid, saved.pid);
      assert.deepEqual(initial.ref, saved.ref);
      assert.notEqual(initial.delivery.attempt.attempt_id, saved.delivery.attempt.attempt_id);
      assert.equal(initial.delivery.attempt.result_artifact_cid, saved.delivery.attempt.result_artifact_cid);
      assert.equal(initial.delivery.attempt.result_manifest_cid, saved.delivery.attempt.result_manifest_cid);
    }
    await phases('node', process.execPath, [nodeFixture]);

    const launcher = join(launcherRoot, 'bin', 'actql.mjs');
    await command(launcher, ['init', 'native-state'], caseRoot);
    const nativeState = join(caseRoot, 'native-state');
    const nativeProgram = join(nativeState, 'query.aql');
    await writeFile(nativeProgram, fixture.text, {flag: 'wx'});
    const observedNativeEnv = {...env, ACTQL_NATIVE_TIMINGS: '1'};
    const submitted = await command(launcher,
      ['run', 'query.aql', '--format', fixture.format, '--output', 'rows.jsonl', '--receipt', 'run.json', '--json'],
      nativeState, undefined, observedNativeEnv);
    const producerNativePid = nativeFirstClosePid(submitted.stderr);
    assert.notEqual(producerNativePid, submitted.pid, 'Expected the Native process below its launcher');
    type NativeReceipt = {result_name: string; result_artifact_cid: string; result_manifest_cid: string;
      run_definition_cid: string; delivered_byte_count: number; delivered_sha256: string;
      result_delivery_receipt_cid: string};
    type NativeDelivery = {run_id: string; status: string; receipt: NativeReceipt};
    const admission = JSON.parse(submitted.stdout) as {run: {run_id: string; status: string};
      delivery_status: string; deliveries: NativeDelivery[]};
    assert.equal(admission.run.status, fixture.expected.status);
    assert.equal(admission.delivery_status, 'delivered');
    assert.equal(admission.deliveries.length, 1);
    await unlink(nativeProgram);
    const saved = await command(launcher, ['result', admission.run.run_id, '--result', fixture.expected.resultName,
      '--format', 'jsonl', '--output', 'saved.jsonl', '--receipt', 'saved-delivery.json', '--json'],
      nativeState, undefined, observedNativeEnv);
    const savedNativePid = nativeFirstClosePid(saved.stderr);
    assert.notEqual(submitted.pid, saved.pid);
    assert.notEqual(savedNativePid, saved.pid, 'Expected the Native process below its launcher');
    assert.notEqual(producerNativePid, savedNativePid, 'Saved must use a distinct Native process');
    const savedResponse = JSON.parse(saved.stdout) as {delivery_status: string; deliveries: NativeDelivery[]};
    assert.equal(savedResponse.delivery_status, 'delivered');
    assert.equal(savedResponse.deliveries.length, 1);
    const originalDelivery = admission.deliveries[0], savedDelivery = savedResponse.deliveries[0];
    assert(originalDelivery && savedDelivery, 'Both original Native deliveries must be observed');
    for (const delivery of [originalDelivery, savedDelivery]) {
      assert.equal(delivery.run_id, admission.run.run_id);
      assert.equal(delivery.status, 'delivered');
      assert.equal(delivery.receipt.result_name, fixture.expected.resultName);
      assert.equal(delivery.receipt.delivered_byte_count, expectedOutput.length);
      assert.equal(delivery.receipt.delivered_sha256, expectedOutputSha256);
    }
    assert.equal(originalDelivery.receipt.run_definition_cid, savedDelivery.receipt.run_definition_cid);
    assert.equal(originalDelivery.receipt.result_artifact_cid, savedDelivery.receipt.result_artifact_cid);
    assert.equal(originalDelivery.receipt.result_manifest_cid, savedDelivery.receipt.result_manifest_cid);
    assert.notEqual(originalDelivery.receipt.result_delivery_receipt_cid, savedDelivery.receipt.result_delivery_receipt_cid);
    await retainSink(join(nativeState, 'rows.jsonl'));
    await retainSink(join(nativeState, 'saved.jsonl'));
    assert.deepEqual(JSON.parse(await readFile(join(nativeState, 'saved-delivery.json'), 'utf8')), savedDelivery.receipt);
    const verified = await command(launcher, ['verify', 'output', 'saved-delivery.json', 'saved.jsonl', '--json'], nativeState);
    const verification = JSON.parse(verified.stdout) as {verified: boolean; byte_count: number; sha256: string; receipt_cids: string[]};
    assert.equal(verification.verified, true);
    assert.equal(verification.byte_count, expectedOutput.length);
    assert.equal(verification.sha256, expectedOutputSha256);
    assert.deepEqual(verification.receipt_cids, [savedDelivery.receipt.result_delivery_receipt_cid]);
    Object.assign(native, {ref: admission.run.run_id, status: admission.run.status,
      resultName: fixture.expected.resultName, rows: fixture.expected.rows, deliveryStatus: admission.delivery_status,
      producerPid: submitted.pid, savedPid: saved.pid, producerNativePid, savedNativePid, scopedOwnerReopen: true,
      originalDelivery, savedDelivery, verification});

    if (python) {
      for (const facade of ['sync', 'async']) {
        await phases(`python-${facade}`, python.interpreter, ['-I', '-B', pythonFixture, facade]);
      }
    }
    cases[fixture.id] = {fixtureSha256, ...(original ? {originalCorpusCase: original} : {}),
      observed, native, sinkOutputs, commands: commands.slice(firstCommand)};
  }
  await verifyPython();
  await verifyInstalled();
  await manifestIdentity(stage.node, nodeManifest);
  await manifestIdentity(stage.native);
} catch (error) {primary = error;}
try {await registry.close(); registryCloseReturned = true;}
catch (error) {primary ??= error;}
await writeFile(join(root, 'receipt.json'), JSON.stringify({sourceSha,
  selection: mode === '--corpus-case' ? 'supplemental-corpus' : mode === undefined ? 'mandatory' : 'node-native-only',
  ...(supplemental ? {originalCorpusCase: supplemental} : {}), nodePackageKind: nodeKind,
  valid: primary === undefined, manifests: {node: stage.node.manifestSha256, native: stage.native.manifestSha256,
    ...(mode !== '--node-native' ? {python: stage.python?.manifestSha256} : {})},
  registryCloseReturned, ...(nodeTransport ? {nodeTransport} : {}), cases, commands}, null, 2) + '\n', {flag: 'wx', mode: 0o600});
if (primary !== undefined) throw primary;
