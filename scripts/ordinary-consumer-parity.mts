// Consumes authenticated staging paths supplied by the existing release
// runners. This fixture never builds, downloads or relabels release packages.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, realpath, writeFile} from 'node:fs/promises';
import {isAbsolute, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {inventory, verifyPackageRelease} from './package-release.mjs';
import {verifyInstalledOrdinaryNodeClosure, verifyPackedOrdinaryNodePackages} from './ordinary-packed-client.mjs';
import {verifyNativeCliRelease} from './native-cli-release.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {stageOrdinaryParityTransport, verifyInstalledOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import {observeNativeOrdinaryWorkload} from './ordinary-parity-workload-native.mjs';
import {observeProcessOrdinaryWorkload, stageOrdinaryNodeObservations}
  from './ordinary-parity-workload-process.mjs';
import {currentnessSelectOne, observeOrdinaryWorkloads} from './ordinary-parity-workloads.mjs';
import {verifyOrdinaryReleaseSelectOne} from './ordinary-parity-release.mjs';

import {originalOrdinaryManifest, verifyOrdinaryInstalledEnvironment, verifyOrdinaryParityStage, type StagedPackages} from './ordinary-parity-stage.mjs';

type Command = Awaited<ReturnType<typeof runNativeInstallCommand>>;

const repository = fileURLToPath(new URL('../', import.meta.url));
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const [sourceSha, stagePath, custodySha256, destination, mode, caseId, ...extra] = process.argv.slice(2);
assert(sourceSha && /^[a-f0-9]{40}$/u.test(sourceSha) && stagePath && custodySha256 &&
  /^[a-f0-9]{64}$/u.test(custodySha256) && destination &&
  isAbsolute(stagePath) && isAbsolute(destination) && extra.length === 0 &&
  ((mode === '--currentness' || mode === '--release-parity') && caseId === undefined ||
    mode === '--w0' && (caseId === undefined || /^compat-(?:0[1-9]|[1-7][0-9]|8[0-8])$/u.test(caseId))),
  'Expected source, authenticated staging, custody SHA-256, fresh output and --currentness or --release-parity or --w0 [compat-NN]');
assert(relative(repository, resolve(destination)).startsWith('../'), 'The consumer must be outside checkout');

const stage = JSON.parse(await readFile(stagePath, 'utf8')) as StagedPackages;
assert.equal(stage.sourceSha, sourceSha);
const {originalPythonReport, ...artifactOrigin} = await verifyOrdinaryParityStage(stage, custodySha256);
const releaseParity = mode === '--release-parity';
if (releaseParity) {
  assert(artifactOrigin.kind === 'release-ordinary-parity-custody/1' && artifactOrigin.packageVersion === '0.0.3' &&
    stage.node.kind === 'release', 'Release parity requires the original approved RC custody');
}
// A retained cohort can be inspected with a newer tooling checkout. All
// product source checks still run against the original checked source.
assert(stage.sourceCheckout === undefined || isAbsolute(stage.sourceCheckout), 'Expected an absolute source checkout');
const sourceCheckout = await realpath(stage.sourceCheckout ?? repository);
assert(relative(sourceCheckout, resolve(destination)).startsWith('../'), 'The consumer must be outside source checkout');
const productInputs = ['src', 'adapters', 'spec', 'packages', 'moon.mod', 'moon.lock',
  'toolchain.json', 'package.json', 'package-lock.json'];
function assertOriginalCheckout() {
  const options = {cwd: sourceCheckout, encoding: 'utf8'} as const;
  const topLevel = execFileSync('git', ['--no-replace-objects', 'rev-parse', '--show-toplevel'], options).trim();
  assert.equal(topLevel, sourceCheckout, 'Expected the root of the original source checkout');
  for (const revisions of [[sourceSha!, 'HEAD'], ['HEAD']]) {
    const delta = execFileSync('git', ['--no-replace-objects', 'diff', '--name-only', ...revisions, '--', ...productInputs], options);
    assert.equal(delta, '', 'Staged packages differ from the consumer checkout product inputs');
  }
  const untracked = execFileSync('git', ['--no-replace-objects', 'ls-files', '--others', '--exclude-standard',
    '--', ...productInputs], options);
  assert.equal(untracked, '', 'Consumer checkout contains untracked product inputs');
}
assertOriginalCheckout();
const python = stage.python;
assert(python, 'Ordinary parity requires a same-source Python cohort');
const pythonVerifier = join(repository, 'scripts/benchmark-ordinary-processes.py');
const installedEnvironment = verifyOrdinaryInstalledEnvironment(python, originalPythonReport);
const nodeKind = stage.node.kind ?? 'release';
assert(nodeKind === 'release' || nodeKind === 'development', 'Unsupported Node package cohort');
const nodeManifest = nodeKind === 'release' ? 'release.json' : 'packed-client-packages.json';
await originalOrdinaryManifest(stage.node, nodeManifest);
await originalOrdinaryManifest(stage.native, 'release.json');
const nativePackages = await verifyNativeCliRelease(stage.native.directory, {sourceRepository: sourceCheckout});
assert.equal(nativePackages.sourceSha, sourceSha);
const key = process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64'
  : process.platform === 'linux' && process.arch === 'x64' ? 'linux-x64-gnu' : undefined;
assert(key && nativePackages.platforms[key], 'No admitted Native package for this platform');
const platformPackage = nativePackages.packages.find(item => item.name === `@actql/cli-${key}`);
const launcherPackage = nativePackages.packages.find(item => item.name === 'actql');
assert(platformPackage && launcherPackage);

await mkdir(destination, {mode: 0o700});
const root = await realpath(destination);
assert(relative(repository, root).startsWith('../') && relative(sourceCheckout, root).startsWith('../'),
  'The consumer must be outside both tool and source checkouts');
const nodeRelease = nodeKind === 'release' ? await verifyPackageRelease(stage.node.directory) : undefined;
const nodeDevelopment = nodeRelease === undefined
  ? await verifyPackedOrdinaryNodePackages({packages: stage.node.directory, sourceSha, output: root}) : undefined;
const nodePackages = nodeRelease ?? nodeDevelopment!.manifest;
assert.equal(nodePackages.sourceSha, sourceSha);
const nodeVersion = nodeRelease?.cohort.packageVersion ?? '0.0.0-development';
const registryNodePackages = nodeRelease ?? {
  packages: nodePackages.packages.map(pkg => ({...pkg, version: nodeVersion})),
};
const pythonFixture = join(root, 'ordinary-parity-python.py');
await copyFile(join(repository, 'scripts/fixtures/ordinary-parity-python.py'), pythonFixture);
const localName = '@actql/local-node';
const localDependencies = nodeRelease === undefined ? nodeDevelopment!.archived.get(localName)?.dependencies
  : nodeRelease.packages.find(pkg => pkg.name === localName)?.dependencies;
const selectedTransport = localDependencies?.undici === undefined ? undefined
  : await stageOrdinaryParityTransport(root, localDependencies.undici, process.env.ACTQL_TEST_NPM_CACHE, sourceCheckout);
const registry = await openReleaseTestRegistry([
  {directory: stage.node.directory, manifest: registryNodePackages},
  {directory: stage.native.directory, manifest: nativePackages},
  ...(selectedTransport ? [{directory: selectedTransport.directory, manifest: {packages: [selectedTransport.transport, ...selectedTransport.duckdb]}}] : []),
]);
const commands: Command[] = [];
let workloads: Awaited<ReturnType<typeof observeOrdinaryWorkloads>> | undefined;
let releaseSelectOne: Awaited<ReturnType<typeof verifyOrdinaryReleaseSelectOne>> | undefined;
let nodeObservation: Awaited<ReturnType<typeof stageOrdinaryNodeObservations>> | undefined;
let primary: unknown;
let registryCloseReturned = false;
let nodeTransport: Awaited<ReturnType<typeof verifyInstalledOrdinaryParityTransport>> | undefined;
try {
  const env: NodeJS.ProcessEnv = {...process.env};
  for (const variable of Object.keys(env)) {
    if (/^(?:npm_config_|NODE_PATH$|PYTHONPATH$|PYTHONHOME$|ACTQL_NATIVE_TIMINGS(?:_RAW)?$|ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS$|ACTQL_S0_NODE_)/iu.test(variable)) delete env[variable];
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
    if (nodeDevelopment) {
      const platformKey = relative(root, platformDir);
      assert([join('node_modules', platformPackage!.name), join('node_modules', 'actql', 'node_modules',
        platformPackage!.name)].includes(platformKey), 'Native platform package escaped its verified install directory');
      const installed = selectedTransport ? {
        manifest: {...nodeDevelopment.manifest, packages: [...nodeDevelopment.manifest.packages, selectedTransport.evidence]},
        archived: new Map([...nodeDevelopment.archived, [selectedTransport.transport.name, selectedTransport.metadata]]),
      } : nodeDevelopment;
      await verifyInstalledOrdinaryNodeClosure(installed, root, registry.url, ['node_modules/actql', platformKey]);
    } else {
      for (const pkg of nodePackages.packages)
        assert.deepEqual(await inventory(join(root, 'node_modules', pkg.name)), pkg.files);
    }
    assert.deepEqual(await inventory(launcherRoot, '', {ignoreInstalledDependencies: true}), launcherPackage!.files);
    assert.deepEqual(await inventory(platformDir), platformPackage!.files);
  }
  await verifyInstalled();

  const verifyPython = async () => {
    assert(isAbsolute(python.interpreter) && isAbsolute(python.consumer));
    const {path: manifest} = await originalOrdinaryManifest(python, 'cohort.json');
    await command(python.interpreter, ['-I', '-B', '-c',
      'import importlib.util, pathlib, runpy, sys\n'
      + 'runner, manifest, consumer, source = sys.argv[1:]\n'
      + 'assert pathlib.Path(importlib.util.find_spec("actql").origin).parent.parent == pathlib.Path(consumer)\n'
      + 'runpy.run_path(runner)["verify_packages"]("python", pathlib.Path(manifest), pathlib.Path(consumer), source)',
      pythonVerifier, manifest, python.consumer, sourceSha]);
    await originalOrdinaryManifest(python, 'cohort.json');
  };
  await verifyPython();
  await copyFile(join(repository, 'scripts/fixtures/ordinary-parity-python-observer.py'),
    join(root, 'ordinary-parity-python-observer.py'));
  if (stage.node.observationCatalog !== undefined) {
    const local = nodePackages.packages.find(pkg => pkg.name === localName);
    assert(local, 'Missing original Node observation package');
    nodeObservation = await stageOrdinaryNodeObservations(root, stage.node.observationCatalog, local);
  }
  const workloadNode = join(root, 'ordinary-node-parity-child.mjs');
  await copyFile(join(repository, 'scripts/fixtures/ordinary-node-parity-child.mjs'), workloadNode);
  await copyFile(join(repository, 'scripts/fixtures/observe-node-sqlite.mjs'), join(root, 'observe-node-sqlite.mjs'));
  const nativeLauncher = join(launcherRoot, 'bin', 'actql.mjs');
  const valuesHostAdopter = join(repository, 'adapters/host-node/fixtures/adopted-values-host.mjs');
  const pythonWorker = (facade: 'sync' | 'async') => ({executable: python.interpreter,
    arguments: ['-I', '-B', pythonFixture, releaseParity ? '--workload' : '--workload-observed', facade], env});
  workloads = await observeOrdinaryWorkloads(join(root, 'workloads'), sourceSha,
    {node: stage.node.manifestSha256, native: stage.native.manifestSha256, python: python.manifestSha256}, {
      node: point => observeProcessOrdinaryWorkload(point, {executable: process.execPath,
        arguments: [workloadNode, ...(point.request.profile === 'explicit_large'
          ? ['--adopt-values-host', valuesHostAdopter, platformDir] : [])],
        env: {...env, ...(!releaseParity ? {ACTQL_S0_NODE_OBSERVE: '1'} : {}), ACTQL_S0_OBSERVE_CLOSE: '1',
          ...(nodeObservation ? {ACTQL_S0_NODE_OBSERVER_CATALOG: nodeObservation.path,
            ACTQL_S0_NODE_OBSERVER_CATALOG_SHA256: nodeObservation.sha256} : {})}}),
      native: point => observeNativeOrdinaryWorkload(point, nativeLauncher, env),
      'python-sync': point => observeProcessOrdinaryWorkload(point, pythonWorker('sync')),
      'python-async': point => observeProcessOrdinaryWorkload(point, pythonWorker('async')),
    }, mode === '--currentness' || releaseParity ? currentnessSelectOne : caseId);
  await verifyPython();
  assert.deepEqual(verifyOrdinaryInstalledEnvironment(python, originalPythonReport), installedEnvironment,
    'Installed environment changed during ordinary parity');
  await verifyInstalled();
  await originalOrdinaryManifest(stage.node, nodeManifest);
  await originalOrdinaryManifest(stage.native, 'release.json');
  assertOriginalCheckout();
  assert(!workloads.records.some(record => record.kind === 'harness-failure'), 'Ordinary workload evidence contains a failed consumer');
  if (releaseParity) releaseSelectOne = await verifyOrdinaryReleaseSelectOne(join(root,'workloads'),workloads);
} catch (error) {primary = error;}
try {await registry.close(); registryCloseReturned = true;}
catch (error) {primary ??= error;}
await writeFile(join(root, 'receipt.json'), JSON.stringify({sourceSha, sourceCheckout, artifactOrigin, ...installedEnvironment,
  selection: releaseParity ? 'release-select-one' : mode === '--currentness' ? currentnessSelectOne : 'ordinary-w0-observation',
  nodePackageKind: nodeKind,
  valid: primary === undefined, manifests: {node: stage.node.manifestSha256, native: stage.native.manifestSha256,
    python: python.manifestSha256}, registryCloseReturned, registryRequests: registry.requested,
  ...(nodeTransport ? {nodeTransport} : {}), nodeObservation: nodeObservation ?? null,
  ...(workloads ? {workloads} : {}), acceptanceEligible: false, commands}, null, 2) + '\n', {flag: 'wx', mode: 0o600});
if (primary !== undefined) throw primary;
if (releaseParity) {
  assert(releaseSelectOne && registryCloseReturned, 'Missing original release SELECT 1 parity');
  await writeFile(join(root,'release-parity.json'), JSON.stringify({
    kind:'actql-ordinary-release-select-one/0.1',sourceSha,artifactOrigin,
    manifests:{node:stage.node.manifestSha256,native:stage.native.manifestSha256,python:python.manifestSha256},
    registryCloseReturned,pythonDependencies:installedEnvironment.pythonDependencies,...releaseSelectOne,
  },null,2) + '\n',{flag:'wx',mode:0o600});
}
