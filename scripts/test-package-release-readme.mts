// Consumer-only release acceptance using the existing README workflow oracles and child watchdogs.
import assert from 'node:assert/strict';
import {mkdir, readFile, writeFile, readdir, lstat, realpath} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {dirname, isAbsolute, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {tmpdir} from 'node:os';
import {createOwnedScratch} from './owned-scratch.mjs';
import {verifyPackageRelease, inventory} from './package-release.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {auditPackedPackages} from './packed-package-boundaries.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {stageOrdinaryParityTransport, verifyInstalledOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import {releaseVersion} from './release-version.mjs';
import {releaseInstallSelection, publicConsumerEnvironment, publicInstallCommand,
  verifyPublicConsumer, verifyPublicNodeReleaseBinding, publicNpmRegistry} from './release-public-install.mjs';
import {observeNpmPackageRelease} from './release-registry-observation.mjs';
import {mockWorkflowMetrics, execute} from './health-monitor-adapters.mjs';
import {signedMockReadmeAdopter} from './fixtures/native-local-adoption.mjs';

type Args = Parameters<typeof releaseInstallSelection>[0];
type CommandOptions = NonNullable<Parameters<typeof execute>[2]>;
type CommandResult = Awaited<ReturnType<typeof execute>>;
type Failure = {name?: unknown; message?: unknown; commandResult?: Partial<CommandResult>};
type CommandRecord = Partial<CommandResult> & {command: string; args: readonly string[];
  cwd: string | undefined; name: string | undefined; error?: Failure};
type WorkflowRecord = {template: string; variant: 'readme'; completed: boolean; error?: Failure;
  metric?: Parameters<Parameters<typeof mockWorkflowMetrics>[0]['onMetric']>[0]};
type InstalledPackage = {version?: string; integrity?: string; link?: boolean; resolved: string;
  dependencies?: Record<string, string>};
const failureDetails = (error: unknown) => {
  const failure = error as Failure;
  return {name: failure.name, message: failure.message};
};
const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
export function releaseReadmeSelection(args: Args) {
  assert(Array.isArray(args) && args[0] !== undefined && args[1] !== undefined && isAbsolute(args[1]),
    'usage: test-package-release-readme.mjs <fixed-RC> <new-absolute-receipt.json> [--public-registry <release.json-SHA256> [--release-set <fixed-directory> <upper-SHA256> --target <target-id>]]');
  const selection = releaseInstallSelection([args[0], ...args.slice(2)]);
  const receiptPath = resolve(args[1]);
  assert(!receiptPath.startsWith(selection.directory + '/') && receiptPath !== selection.directory,
    'Keep the original release cohort unchanged');
  return {...selection, receiptPath};
}

export function releaseReadmeEnvironment(parent: NodeJS.ProcessEnv, root: string, node: string, registry: string) {
  const env = publicConsumerEnvironment(parent, root, node);
  env.PATH = [dirname(node), '/usr/bin', '/bin', '/usr/sbin', '/sbin'].join(':');
  env.npm_config_registry = registry;
  env.npm_config_prefix = join(root, 'npm-prefix');
  if (registry !== publicNpmRegistry) env.NO_PROXY = '127.0.0.1,localhost';
  return env;
}

export function releaseReadmePackageVersion(kind: ReturnType<typeof releaseReadmeSelection>['kind'],
    original: unknown, selected: string | undefined) {
  const version = releaseVersion(original).version;
  if (kind === 'private-loopback') {
    const expected = selected === undefined ? '0.0.2' : releaseVersion(selected).version;
    assert.equal(version, expected, 'Release README version differs from the admitted cohort');
  }
  return version;
}

export async function runReleaseReadmeAcceptance(args: Args) {
  const repository = fileURLToPath(new URL('../', import.meta.url));
  const selection = releaseReadmeSelection(args), directory = selection.directory;
  await assert.rejects(lstat(selection.receiptPath), {code: 'ENOENT'});
  assert(!process.env.NODE_OPTIONS && !process.env.NODE_PATH &&
    !process.env.ACTQL_LOCAL_SOURCE_PROFILE && !process.env.ACTQL_LOCAL_EFFECT_PROFILE,
  'Release consumer refuses ambient runtime overlays');
  const manifest = await verifyPackageRelease(directory);
  assert.deepEqual(manifest.cohort.packages, ['client-wire', 'sdk', 'local-node', 'node']);
  const version = releaseReadmePackageVersion(selection.kind, manifest.cohort.packageVersion, process.env.ACTQL_EXPECTED_RC_NODE_VERSION);
  const nativeCli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  const localRuntime = process.env.ACTQL_TEST_README_NATIVE_RUNTIME;
  assert.equal(nativeCli === undefined, localRuntime === undefined,
    'The README adopter and its original Local Runtime must be supplied together');
  const source = checkoutState(repository);
  assert(source.clean, 'Release README fixtures require clean committed source');
  assert.equal(source.revision, manifest.sourceSha, 'Use the exact release source for this consumer');
  const manifestBytes = await readFile(join(directory, 'release.json'));
  const isPublic = selection.kind === 'public-npm';
  if (isPublic) assert.equal(hash(manifestBytes), selection.manifestSha256);
  const releaseSetBinding = isPublic ? await verifyPublicNodeReleaseBinding(selection) : null;
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-release-readme-',
    label: 'Fixed public Node README consumer', preserve: true});
  const root = await realpath(scratch.path);
  const consumer = join(root, 'consumer'), raw = join(root, 'raw');
  const prepared = {consumer, manifest, manifestPath: join(directory, 'release.json')};
  const records: CommandRecord[] = [], workflows: WorkflowRecord[] = [], failures: unknown[] = [], cleanup: unknown[] = [];
  const publicObservations: Awaited<ReturnType<typeof observeNpmPackageRelease>>[] = [];
  const payloadObservations: Awaited<ReturnType<typeof verifyPreparedPackages>>[] = [];
  let registry: Awaited<ReturnType<typeof openReleaseTestRegistry>> | undefined;
  let transport: Awaited<ReturnType<typeof stageOrdinaryParityTransport>> | undefined;
  let primary: unknown, verifiedInstall = false;
  async function verifyPreparedPackages(value: typeof prepared) {
    assert.strictEqual(value, prepared);
    assert.deepEqual(await verifyPackageRelease(directory), manifest, 'Original release cohort changed');
    assert.deepEqual(await readFile(join(directory, 'release.json')), manifestBytes);
    assert.deepEqual(checkoutState(repository), source, 'Release fixture source changed');
    const scope = join(consumer, 'node_modules/@actql');
    for (const path of [consumer, join(consumer, 'node_modules'), scope]) {
      const stat = await lstat(path); assert(stat.isDirectory() && !stat.isSymbolicLink(), 'Release consumer cannot alias another installation');
    }
    assert.deepEqual((await readdir(scope)).sort(), [...manifest.cohort.packages].sort());
    for (const item of manifest.packages) {
      const target = join(consumer, 'node_modules', item.name), stat = await lstat(target);
      assert(stat.isDirectory() && !stat.isSymbolicLink(), 'Release consumer cannot use source links');
      assert.deepEqual(await inventory(target, '', {ignoreInstalledDependencies: true}), item.files,
        `Installed public payload changed: ${item.name}`);
    }
    if (isPublic) return verifyPublicConsumer(consumer, manifest, 'node');
    const lock = JSON.parse(await readFile(join(consumer, 'package-lock.json'), 'utf8')) as
      {packages: Record<string, InstalledPackage | undefined>};
    assert.deepEqual(lock.packages['']?.dependencies, {'@actql/node': version}, 'Install only the public Node entry');
    assert.deepEqual(Object.keys(lock.packages).filter(path => /(?:^|\/)node_modules\/@actql\//u.test(path)).sort(),
      manifest.packages.map(item => 'node_modules/' + item.name).sort(), 'No nested or extra ActQL package');
    assert(registry, 'Private acceptance requires the selected original loopback registry');
    for (const item of manifest.packages) {
      const actual = lock.packages['node_modules/' + item.name];
      assert(actual, `Missing locked original package: ${item.name}`);
      assert.equal(actual.version, item.version); assert.equal(actual.integrity, item.integrity);
      assert.notEqual(actual.link, true);
      const origin = new URL(actual.resolved);
      assert.equal(origin.origin, new URL(registry.url).origin);
      assert.equal(origin.pathname, '/archives/' + item.file);
      assert(!origin.username && !origin.password && !origin.search && !origin.hash);
    }
    const nodeTransport = transport && await verifyInstalledOrdinaryParityTransport(consumer, registry, transport);
    return {packages: manifest.packages.map(({name, version, sha256}) => ({name, version, sha256})),
      ...(nodeTransport ? {nodeTransport} : {})};
  }
  const observePublic = async (manifestSha256: string) => {
    const value = await observeNpmPackageRelease(directory, manifestSha256);
    publicObservations.push(value);
    assert(value.observations.every(item => item.state === 'present'), 'All exact original release bytes must be public');
  };
  try {
    if (isPublic) await observePublic(selection.manifestSha256);
    else {
      const pin = manifest.packages.find(item => item.name === '@actql/local-node')?.dependencies.undici;
      if (pin !== undefined) transport = await stageOrdinaryParityTransport(root, pin, process.env.ACTQL_TEST_NPM_CACHE, repository);
      registry = await openReleaseTestRegistry([{directory, manifest},
        ...(transport ? [{directory: transport.directory, manifest: {packages: [transport.transport, ...transport.duckdb]}}] : [])]);
    }
    const env = releaseReadmeEnvironment(process.env, root, process.execPath, registry?.url ?? publicNpmRegistry);
    assert(env.HOME && env.TMPDIR && env.npm_config_userconfig && env.npm_config_globalconfig);
    for (const path of [consumer, raw, env.HOME, env.TMPDIR]) await mkdir(path);
    await writeFile(join(consumer, 'package.json'), '{"private":true,"type":"module"}\n', {flag: 'wx'});
    await writeFile(env.npm_config_userconfig, `registry=${env.npm_config_registry}\n@actql:registry=${env.npm_config_registry}\n`, {flag: 'wx'});
    await writeFile(env.npm_config_globalconfig, '', {flag: 'wx'});
    const run = async (command: string, commandArgs: readonly string[], options: CommandOptions) => {
      const childEnv: NodeJS.ProcessEnv = {...env,
        ...(options.env?.HOME === undefined ? {} : {HOME: options.env.HOME})};
      if (options.env?.ACTQL_NATIVE_LOCAL_RUNTIME !== undefined) {
        assert.equal(command, nativeCli);
        childEnv.ACTQL_NATIVE_LOCAL_RUNTIME = options.env.ACTQL_NATIVE_LOCAL_RUNTIME;
      }
      const record: CommandRecord = {command, args: commandArgs, cwd: options.cwd, name: options.name};
      records.push(record);
      try {
        const observed = await execute(command, commandArgs, {...options, raw, env: childEnv});
        Object.assign(record, observed); return observed;
      } catch (error) {
        Object.assign(record, (error as Failure).commandResult ?? {}, {error: failureDetails(error)});
        throw error;
      }
    };
    await run('npm', isPublic ? publicInstallCommand(manifest, 'node') :
      ['install', '--save-exact', '--engine-strict', '--no-audit', '--no-fund', '@actql/node@' + version],
    {cwd: consumer, name: 'install-public-node', timeout: 180000});
    auditPackedPackages(consumer, manifest.cohort.packages);
    payloadObservations.push(await verifyPreparedPackages(prepared)); verifiedInstall = true;
    const command = async (executable: string, commandArgs: readonly string[], options: CommandOptions) => {
      await verifyPreparedPackages(prepared);
      let result;
      try {
        result = await run(executable, commandArgs, options);
      } catch (error) {
        try {await verifyPreparedPackages(prepared);} catch (verificationError) {cleanup.push(verificationError);}
        throw error;
      }
      await verifyPreparedPackages(prepared);
      return result;
    };
    for (const template of ['churn-risk-mock', 'deal-review-mock']) {
      const record: WorkflowRecord = {template, variant: 'readme', completed: false}; workflows.push(record);
      try {
        const adoptProject = template === 'churn-risk-mock' && localRuntime !== undefined
          ? signedMockReadmeAdopter(command, localRuntime) : undefined;
        await mockWorkflowMetrics({prepared, root, repository, command, counts: {coldSamples: 1}, template,
          adoptProject, onMetric: async metric => {record.metric = metric;}});
        record.completed = true;
      } catch (error) {record.error = failureDetails(error); failures.push(error);}
    }
    if (failures.length) throw new AggregateError(failures, 'ReleaseReadmeAcceptanceFailed');
  } catch (error) {primary = error;}
  finally {
    if (verifiedInstall) {try {payloadObservations.push(await verifyPreparedPackages(prepared));} catch (error) {primary ??= error;}}
    if (isPublic) {try {await observePublic(selection.manifestSha256); if (selection.releaseSet) await verifyPublicNodeReleaseBinding(selection);} catch (error) {primary ??= error;}}
    try {await registry?.close();} catch (error) {primary ??= error;}
    try {assert.deepEqual(await verifyPackageRelease(directory), manifest); assert.deepEqual(checkoutState(repository), source);} catch (error) {primary ??= error;}
    const recipePaths = ['scripts/test-package-release-readme.mts',
      'scripts/health-monitor-adapters.mjs',
      'scripts/fixtures/native-local-adoption.mjs',
      'adapters/host-node/fixtures/mock-project-effect-public.mjs',
      'adapters/host-node/fixtures/mock-project-effect-protocol.fixture.mjs'];
    const fixtureRecipes = await Promise.all(recipePaths.map(async path => ({path, sha256: hash(await readFile(join(repository, path)))})));
    const report = {version: 'actql-release-readme-acceptance/0.1', complete: primary === undefined,
      sourceSha: manifest.sourceSha, fixtureSourceSha: source.revision, node: process.version, platform: process.platform, arch: process.arch,
      manifestSha256: hash(manifestBytes), releaseSetBinding, consumer, retainedScratch: root,
      artifacts: manifest.packages.map(({name, version, file, bytes, sha256, integrity}) => ({name, version, file, bytes, sha256, integrity})),
      publicRegistryPublication: !isPublic ? 'not-tested' : publicObservations.length >= 2 &&
        publicObservations.every(value => value.observations.every(item => item.state === 'present'))
        ? 'exact-original-bytes-observed-anonymously' : 'not-confirmed',
      publicObservations, payloadObservations, registryRequests: registry?.requested ?? [],
      fixtureRecipes, workflows, records,
      cleanup: cleanup.map(failureDetails),
      primary: primary ? failureDetails(primary) : null,
      scope: 'Fixed-release churn-risk-mock and deal-review-mock README workflows through capture, approval and cold Saved reads',
      performanceAcceptance: false};
    await writeFile(selection.receiptPath, JSON.stringify(report, null, 2) + '\n', {flag: 'wx'});
    if (primary === undefined) scratch.passed();
  }
  if (primary !== undefined) throw primary;
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  await runReleaseReadmeAcceptance(process.argv.slice(2));
}
