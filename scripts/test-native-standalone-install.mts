// Actual public Native bytes and direct Node-free child, with the existing
// separately installed Remote Host fixture. No product fallback or publisher.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {verifyReleaseSet} from './release-set.mjs';
import {downloadNativeReleaseTarget, observeNpmReleaseTarget} from './release-registry.mjs';
import {publicConsumerEnvironment, publicInstallCommand, releaseConsumerDestination, verifyPublicConsumer} from './release-public-install.mjs';
import {nativeReleaseInstallSelection, nativeStandaloneEnvironment, extractNativeStandaloneDownload,
  verifyNativeStandaloneInstallation, nativeStandaloneAcceptanceScope} from './release-native-install.mjs';
import {platformKey, macOSProductVersion, admitInstalledBinary} from '../packages/native-cli/bin/actql.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {admitInstalledLocalRuntime, installedLocalRuntimeEnvironment} from '../packages/native-cli/lib/local-runtime.mjs';
import {writeFiniteValuesOperatorFixture} from './test-native-local-source-result.mjs';

type NativeCommand = Awaited<ReturnType<typeof runNativeInstallCommand>>;
type CommandArguments = Parameters<typeof runNativeInstallCommand>;
type NativeOrigin = Awaited<ReturnType<typeof import('./native-cli-release.mjs').verifyNativeCliRelease>>;
type HostManifest = Parameters<typeof publicInstallCommand>[0];

const repository = fileURLToPath(new URL('../', import.meta.url));
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');

export async function runNativeStandaloneInstall(args: readonly string[]) {
  const selection = nativeReleaseInstallSelection(args), fixed = await verifyReleaseSet(selection.directory,
    {expectedSha256: selection.manifestSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === selection.targetId);
  const hostTarget = fixed.manifest.request.targets.find(value => value.id === selection.hostTargetId);
  assert.equal(target?.ecosystem, 'native'); assert(target.profiles.includes('remote'));
  assert.equal(hostTarget?.ecosystem, 'npm'); assert.equal(hostTarget.destination, 'https://registry.npmjs.org/');
  const hostCohort = fixed.manifest.cohorts.find(value => value.targetId === hostTarget.id);
  assert.equal(hostCohort!.kind, 'node-npm');
  const hostManifest: HostManifest = JSON.parse(await readFile(join(selection.directory, hostCohort!.path), 'utf8'));
  publicInstallCommand(hostManifest, 'node');
  const glibc = process.platform === 'linux'
    ? (process.report.getReport() as {header: {glibcVersionRuntime?: string}}).header.glibcVersionRuntime : undefined;
  const platform = platformKey({platform: process.platform, arch: process.arch, glibc}); assert(target.platforms.includes(platform));
  const facts = {glibc, macOS: process.platform === 'darwin' ? macOSProductVersion() : undefined};
  const root = await releaseConsumerDestination(selection.consumer, [repository, selection.directory]);
  await mkdir(root, {mode: 0o700});
  const records: NativeCommand[] = [], save = (name: string, body: unknown) => writeFile(join(root, name), `${JSON.stringify(body, null, 2)}\n`, {flag: 'wx', mode: 0o600});
  const run = async (command: CommandArguments[0], argv: CommandArguments[1], options: CommandArguments[2]) => {
    try {
      const record = await runNativeInstallCommand(command, argv, options);
      records.push(record);
      await save(`command-${records.length}.json`, record);
      return record;
    } catch (failure) {
      if ((failure as {commandRecord?: NativeCommand}).commandRecord) {
        records.push((failure as {commandRecord: NativeCommand}).commandRecord);
        await save(`command-${records.length}.json`, (failure as {commandRecord: NativeCommand}).commandRecord);
      }
      throw failure;
    }
  };
  try {
    const {download, standalone} = await downloadNativeReleaseTarget(selection.directory, fixed.sha256, target.id, join(root, 'downloads'));
    const archive = standalone.archives.find(value => value.platform === platform);
    const artifact = (JSON.parse(standalone.origin.manifest) as NativeOrigin).artifacts.find(value => value.platform === platform);
    const installed = await extractNativeStandaloneDownload(join(root, 'downloads', archive!.file), join(root, 'installed'),
      archive!, artifact!, standalone.sourceSha, standalone.packageVersion, facts);
    const env = nativeStandaloneEnvironment(process.env, root);
    await mkdir(env.HOME!); await mkdir(env.TMPDIR!);
    const version = await run(installed.executable, ['--version'], {cwd: root, env});
    assert.equal(version.stdout, `${standalone.packageVersion}\n`); assert.equal(version.stderr, '');
    const help = await run(installed.executable, ['--help'], {cwd: root, env});
    assert.match(help.stdout, /Usage: actql-native-client/u); assert.equal(help.stderr, '');
    await run(installed.executable, ['--actql-invalid-release-option'], {cwd: root, env, expectedCode: 2});
    await run(join(root, 'missing-native-binary'), ['--version'], {cwd: root, env, expectedError: 'ENOENT'});
    const originalBinary = await readFile(installed.executable), corrupted = Buffer.from(originalBinary); corrupted[0] ^= 1;
    assert.throws(() => admitInstalledBinary({key: platform, expected: artifact!, metadata: artifact!, binary: corrupted, ...facts}), /identity mismatch/u);
    const audit = () => verifyNativeStandaloneInstallation(installed.directory, archive!, artifact!, standalone.sourceSha, standalone.packageVersion, facts);
    await audit();
    const host = join(root, 'remote-host'); await mkdir(host);
    const hostEnv = publicConsumerEnvironment(process.env, host);
    for (const path of [hostEnv.HOME, hostEnv.TMPDIR]) await mkdir(path);
    await writeFile(hostEnv.npm_config_userconfig, 'registry=https://registry.npmjs.org/\n'); await writeFile(hostEnv.npm_config_globalconfig, '');
    await writeFile(join(host, 'package.json'), '{"private":true,"type":"module"}\n');
    const observeHost = async (label: 'before' | 'after') => {
      const observation = await observeNpmReleaseTarget(selection.directory, fixed.sha256, hostTarget.id);
      await save(`host-public-${label}.json`, observation); assert(observation.observations.every(value => value.state === 'present'));
    };
    await observeHost('before');
    await run('npm', ['--version'], {cwd: host, env: hostEnv});
    await run('npm', publicInstallCommand(hostManifest, 'node'), {cwd: host, env: hostEnv});
    const hostAudit = await verifyPublicConsumer(host, hostManifest, 'node');
    const fixture = join(repository, 'scripts/fixtures/release-native-host.mjs'); await copyFile(fixture, join(host, 'host-acceptance.mjs'));
    await run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'remote.key', '-out', 'remote.crt',
      '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1',
      '-addext', 'extendedKeyUsage=serverAuth,clientAuth'], {cwd: host, env: hostEnv});
    const nativeHome = join(root, 'native-remote-home'); await mkdir(nativeHome); await mkdir(join(nativeHome, 'tmp'));
    hostEnv.ACTQL_TEST_NATIVE_STANDALONE_HOME = nativeHome;
    hostEnv.NODE_EXTRA_CA_CERTS = join(host, 'remote.crt');
    const state = join(host, 'host-state');
    const runtime = join(host, 'node_modules/@actql/local-node/_build/local-runtime');
    const hostArtifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
    assert.equal(hostArtifact.sourceSha, hostManifest.sourceSha);
    const localRuntime = artifact!.localRuntime;
    if (localRuntime !== undefined) {
      const runtimeSelection = {root: installed.directory,
        expected: {sourceSha: standalone.sourceSha, platform, localRuntimeSha256: localRuntime.sha256},
        metadata: localRuntime};
      const nativeEnvironment = installedLocalRuntimeEnvironment({...runtimeSelection,
        platformFacts: facts, environment: env});
      assert(nativeEnvironment.ACTQL_NATIVE_LOCAL_RUNTIME);
      hostEnv.ACTQL_TEST_NATIVE_STANDALONE_RUNTIME = nativeEnvironment.ACTQL_NATIVE_LOCAL_RUNTIME;
      const remoteHttp = admitInstalledLocalRuntime(runtimeSelection).libraries.find(member => member.role === 'remote-http');
      if (remoteHttp !== undefined) hostEnv.ACTQL_TEST_NATIVE_HTTP_LIBRARY = join(installed.directory, remoteHttp.path);
      if (standalone.sourceSha === hostManifest.sourceSha) {
        const configurationDirectory = await writeFiniteValuesOperatorFixture({
          artifactDirectory: installed.directory, artifact: artifact!, directory: state, cancellation: true});
        await run(installed.executable, ['--mode', 'local', '--config-root', configurationDirectory,
          '--config-file', 'config.json', 'adopt', '--json'], {cwd: host, env: nativeEnvironment});
      }
    }
    // Remote-only releases use the installed SDK's configured genesis. The
    // selected standalone executable still owns every Native Remote command.
    await run(process.execPath, ['host-acceptance.mjs', installed.executable], {cwd: host, env: hostEnv, state});
    await verifyPublicConsumer(host, hostManifest, 'node'); await observeHost('after'); await audit();
    await verifyReleaseSet(selection.directory, {expectedSha256: fixed.sha256});
    const result = {schemaVersion: 'actql-native-public-install/0.1', manifestSha256: fixed.sha256,
      targetId: target.id, hostTargetId: hostTarget.id, platform, facts, download,
      installed, hostAudit, nodeSupervisor: process.version, nativeEnvironment: env,
      fixtureSha256: sha(await readFile(fixture)), records,
      ...nativeStandaloneAcceptanceScope()};
    await save('result.json', result); return result;
  } catch (failure) {
    await save('failure.json', {status: 'incomplete', message: (failure as Error).message, records});
    throw failure;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url))
  console.log(JSON.stringify(await runNativeStandaloneInstall(process.argv.slice(2)), null, 2));
