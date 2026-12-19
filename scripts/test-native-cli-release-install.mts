// Actual global npm installation, installed Native/mTLS Host and wire failures.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, realpath, writeFile, rename} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {verifyNativeCliRelease, sharedRuntimeSourceDelta} from './native-cli-release.mjs';
import {verifyPackageRelease} from './package-release.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';
import {admitInstalledNativeRemoteHttp, nativeCliReleaseInstallSelection, readInstalledPythonSdkPair, requireCrossClientManifest} from './release-native-install.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {preparePackedClientInstallCache} from './prepare-packed-client-install-cache.mjs';
import {stageOrdinaryParityTransport, verifyInstalledOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import {originalDescriptor, verifiedNativeRemoteHttpPackage} from './native-preparation-originals.mjs';
import {admitInstalledNativeArtifact} from './native-cli-artifact-reader.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {inspectNativeLocalSourceFixture, residentSourceFixturePermission, writeFiniteSourcePolicyFixture}
  from './test-native-local-source-result.mjs';

type SharedCommand = Awaited<ReturnType<typeof runNativeInstallCommand>>;
type CommandRecord = {command: string; args: readonly string[]; code: number | null;
  signal: NodeJS.Signals | null; terminationReason: 'timeout' | 'output-limit' | null;
  timeoutMs: number; stdout: string; stderr: string; elapsedMs: number};

const repository = fileURLToPath(new URL('../', import.meta.url));
const {cliDirectory, sdkDirectory, sharedClients, verifiedRemoteHttp, pythonSdk} = nativeCliReleaseInstallSelection(process.argv.slice(2));
if (pythonSdk) {
  await requireCrossClientManifest(cliDirectory, pythonSdk.cliSha256);
  await requireCrossClientManifest(sdkDirectory, pythonSdk.nodeSha256);
}
const cli = await verifyNativeCliRelease(cliDirectory), sdk = await verifyPackageRelease(sdkDirectory);
const runtimeSourceDelta = sharedRuntimeSourceDelta(repository, sdk.sourceSha, cli.sourceSha);
assert.equal(runtimeSourceDelta, '', 'This combined acceptance requires unchanged Host/protocol runtime inputs between its distinct fixed sources');
if (sharedClients || pythonSdk) {
  const selected = checkoutState(repository);
  assert(selected.clean && cli.sourceSha === selected.revision && sdk.sourceSha === selected.revision,
    'Shared Host acceptance requires both fixed packages and the fixture from the same clean Source');
}
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
async function verifyPythonInputs() {
  assert(pythonSdk);
  for (const [directory, expected, packages] of [[cliDirectory, pythonSdk.cliSha256, cli.packages],
    [sdkDirectory, pythonSdk.nodeSha256, sdk.packages]] as const) {
    await requireCrossClientManifest(directory, expected);
    for (const item of packages) {
      const bytes = await readFile(join(directory, item.file));
      assert.equal(bytes.length, item.bytes, `Original archive size differs: ${item.file}`);
      assert.equal(sha(bytes), item.sha256, `Original archive SHA-256 differs: ${item.file}`);
    }
  }
  assert.equal(cli.cohort.packageVersion, sdk.cohort.packageVersion, 'Cross-client acceptance requires one candidate version');
  const version = pythonSdk.sourceVersion
    ? JSON.parse(await readFile(join(repository, 'package.json'), 'utf8')).version
    : cli.cohort.packageVersion;
  const wheel = await readInstalledPythonSdkPair(pythonSdk.directory, cli.sourceSha, version);
  const target = process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64' : 'linux-x64';
  const preparation = originalDescriptor(pythonSdk.remotePreparation);
  const {library} = verifiedNativeRemoteHttpPackage({...preparation, source: cli.sourceSha}, {source: cli.sourceSha, target});
  return {...wheel, transport: {preparation, library}};
}
const sdkWheel = pythonSdk && await verifyPythonInputs();
const key = process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64' : 'linux-x64-gnu';
assert(cli.platforms[key], 'No fixed artifact for this actual platform');
const scratch = await createOwnedScratch({parent: await realpath(tmpdir()), prefix: 'actql-cli-install-',
  label: 'Native CLI fixed release installation'});
const root = scratch.path;
const transportVersion = pythonSdk ? sdk.packages.find(item => item.name === '@actql/local-node')?.dependencies.undici : undefined;
let transport: Awaited<ReturnType<typeof stageOrdinaryParityTransport>> | undefined;
if (transportVersion !== undefined) {
  const cache = join(root, 'transport-cache');
  await preparePackedClientInstallCache(cache);
  transport = await stageOrdinaryParityTransport(root, transportVersion, cache, repository);
}
const registry = await openReleaseTestRegistry([{directory: cliDirectory, manifest: cli}, {directory: sdkDirectory, manifest: sdk},
  ...(transport ? [{directory: transport.directory, manifest: {packages: [transport.transport]}}] : [])]);
const prefix = join(root, 'global'), consumer = join(root, 'host'), records: (CommandRecord | SharedCommand)[] = [];
await mkdir(consumer); await mkdir(prefix);
await writeFile(join(root, 'npmrc'), `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
await writeFile(join(root, 'npmrc-global'), '');
const env = {...process.env, npm_config_registry: registry.url, npm_config_userconfig: join(root, 'npmrc'),
  npm_config_globalconfig: join(root, 'npmrc-global'), npm_config_cache: join(root, 'cache'),
  npm_config_proxy: '', npm_config_https_proxy: '', NO_PROXY: '127.0.0.1,localhost', npm_config_update_notifier: 'false'} as NodeJS.ProcessEnv;
delete env.NODE_PATH;
delete env.ACTQL_TEST_NATIVE_HTTP_LIBRARY;
const useRemoteHttp = sharedClients &&
  (verifiedRemoteHttp || cli.platforms[key].localRuntimeSha256 !== undefined);
  if (useRemoteHttp || pythonSdk) {
  for (const key of Object.keys(env)) {
    if (key.startsWith('DYLD_') || key.startsWith('LD_')) delete env[key];
  }
}
async function run(command: string, args: readonly string[], cwd = root, expectedCode = 0, timeoutMs = 180_000) {
  const started = Date.now();
  const record = await new Promise<CommandRecord>((resolve, reject) => {
    const child = spawn(command, args, {cwd, env, stdio: ['ignore', 'pipe', 'pipe']});
    let stdout = '', stderr = '', length = 0, terminationReason: CommandRecord['terminationReason'] = null;
    const timer = setTimeout(() => {terminationReason = 'timeout'; child.kill('SIGTERM');}, timeoutMs);
    for (const [stream, append] of [[child.stdout, (v: string) => {stdout += v;}], [child.stderr, (v: string) => {stderr += v;}]] as const) {
      stream.on('data', chunk => {length += chunk.length; if (length > 8 * 1024 * 1024) {terminationReason = 'output-limit'; child.kill('SIGTERM');} else append(chunk.toString());});
    }
    child.once('error', error => {clearTimeout(timer); reject(error);});
    child.once('close', (code, signal) => {clearTimeout(timer); resolve({command, args, code, signal, terminationReason, timeoutMs, stdout, stderr, elapsedMs: Date.now() - started});});
  });
  records.push(record); assert.equal(record.code, expectedCode, `${command}: code=${record.code} signal=${record.signal} reason=${record.terminationReason}\n${record.stdout}\n${record.stderr}`);
  console.log(record.stdout.trimEnd()); return record;
}

async function adoptPythonRemoteFixture(executable: string, artifactDirectory: string) {
  const state = join(consumer, 'host-state');
  const sourceDirectory = join(state, 'source');
  await mkdir(state, {mode: 0o700});
  await mkdir(sourceDirectory, {mode: 0o700});
  const artifact = await admitInstalledNativeArtifact(artifactDirectory, cli.sourceSha);
  const {runOriginal, readOriginal} = await inspectNativeLocalSourceFixture();
  const policy = await writeFiniteSourcePolicyFixture({artifactDirectory, artifact, root: state, sourceDirectory,
    run: runOriginal, read: readOriginal, environmentName: 'environment.json'});
  const runPolicy = runOriginal.native.run;
  assert(runPolicy.source_free);
  readOriginal.native.result_read.result_names = ['main'];
  readOriginal.native.result_read.data_policy_cids = [runPolicy.source_free.result_policy_cid];
  await mkdir(join(state, runPolicy.store_name), {mode: 0o700});
  const permission = residentSourceFixturePermission;
  const entries = [permission('compute-write', 'source-free-values', 'write'),
    permission('publish', 'run', ['publish', 'submit']),
    permission('result-main-read', 'result/main', 'read'), permission('run-read', 'run', 'read')];
  const documents = {
    'account.json': {version: 'actql-execution-account-config/0.1', account_id: 'operator', entries},
    'config.json': {version: 'actql-config/0.1', account_config: 'account.json', native: {
      check_environment: {file: 'environment.json', evidence_bundle_cid: policy.environmentCid},
      local: {account_id: 'operator', principal: 'operator', connection: 'cli', state_parent: state, state_name: 'state',
        managed_root: state, sqlite_library: policy.sqlite, signature_library: policy.crypto,
        submission_ttl_ms: 60000, journal_record_limit: 32, journal_snapshot_bytes: 8388608,
        installation_files: [...policy.files, 'read-installation.json', 'run-installation.json'].sort(),
        run_policy_profile_file: 'profile.json', read_file: 'read-installation.json', run_file: 'run-installation.json'},
    }},
    'read-installation.json': readOriginal,
    'run-installation.json': runOriginal,
  };
  await Promise.all(Object.entries(documents).map(([name, document]) =>
    writeFile(join(sourceDirectory, name), canonicalText(document), {flag: 'wx'})));
  await run(executable, ['--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
    'adopt', '--json'], state);
}

try {
  await run('npm', ['install', '-g', '--prefix', prefix, '--no-audit', '--no-fund', `actql@${cli.cohort.packageVersion}`]);
  const installed = join(prefix, 'lib/node_modules'), executable = join(prefix, 'bin/actql');
  const {readdir} = await import('node:fs/promises');
  assert.deepEqual((await readdir(join(installed, 'actql/node_modules/@actql'))).sort(), [`cli-${key}`]);
  const installedPlatform = join(installed, 'actql/node_modules/@actql', `cli-${key}`);
  const installedBinary = join(installedPlatform, 'bin/actql-native-client');
  const artifact = JSON.parse(await readFile(join(installedPlatform, 'artifact.json'), 'utf8'));
  assert.equal(artifact.binarySha256, cli.platforms[key].binarySha256);
  const readRemoteHttp = () => admitInstalledNativeRemoteHttp(installedPlatform,
    {...cli.platforms[key], sourceSha: cli.sourceSha} as Parameters<typeof admitInstalledNativeRemoteHttp>[1], artifact);
  const remoteHttp = useRemoteHttp ? readRemoteHttp() : undefined;
  if (remoteHttp !== undefined) env.ACTQL_TEST_NATIVE_HTTP_LIBRARY = remoteHttp.libraryPath;
  if (!sharedClients && !pythonSdk) {
    await run(executable, ['--help']); await run(executable, ['--version']);
    // Prove that the installed wrapper detects missing and corrupted binaries.
    await rename(installedPlatform, `${installedPlatform}.held`);
    try {assert.match((await run(executable, ['--help'], root, 69)).stderr, /Missing @actql\/cli-/u);}
    finally {await rename(`${installedPlatform}.held`, installedPlatform);}
    const original = await readFile(installedBinary);
    try {await writeFile(installedBinary, Buffer.from('wrong artifact'));
      assert.match((await run(executable, ['--help'], root, 65)).stderr, /identity mismatch/u);
    } finally {await writeFile(installedBinary, original);}
  }
  await writeFile(join(consumer, 'package.json'), '{"private":true,"type":"module"}\n');
  await run('npm', ['install', '--no-audit', '--no-fund', `@actql/node@${sdk.cohort.packageVersion}`], consumer);
  if (transport) await verifyInstalledOrdinaryParityTransport(consumer, registry, transport);
  if (sdkWheel) {
    await copyFile(join(repository, 'scripts/fixtures/native-local-evidence-binding.mjs'),
      join(consumer, 'native-local-evidence-binding.mjs'));
    await copyFile(join(repository, 'packages/sdk/fixtures/values.json'), join(consumer, 'evidence-values.json'));
    await run(process.execPath, ['native-local-evidence-binding.mjs', executable,
      join(installed, 'actql/lib/project-scaffold.mjs')], consumer);
  }
  await copyFile(join(repository, 'scripts/fixtures/release-native-host.mjs'), join(consumer, 'host-acceptance.mjs'));
  await run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', 'remote.key', '-out', 'remote.crt',
    '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1',
    '-addext', 'extendedKeyUsage=serverAuth,clientAuth'], consumer);
  env.ACTQL_TEST_NATIVE_CLIENT_LAUNCHER = executable;
  env.ACTQL_TEST_NATIVE_CLIENT_BINARY = installedBinary;
  env.NODE_EXTRA_CA_CERTS = join(consumer, 'remote.crt');
  let sharedHost: {original: unknown; reopened: unknown} | undefined, sourceControl: unknown[] | undefined;
  if (sdkWheel) {
    env.ACTQL_TEST_NATIVE_HTTP_LIBRARY = sdkWheel.transport.library.path;
    await adoptPythonRemoteFixture(executable, installedPlatform);
    await copyFile(join(repository, 'scripts/fixtures/python-sdk-native-acceptance.py'), join(consumer, 'python-sdk-native-acceptance.py'));
    const venv = join(root, 'python');
    await run('python3', ['-I', '-B', '-m', 'venv', venv]);
    const python = join(venv, 'bin/python');
    await run(python, ['-I', '-B', '-m', 'pip', '--disable-pip-version-check', 'install', sdkWheel.path]);
    await run(python, ['-I', '-B', '-m', 'pip', 'check']);
    await run(process.execPath, ['host-acceptance.mjs', executable, '--python-sdk', python, sdkWheel.pythonVersion], consumer);
    assert.deepEqual(await verifyPythonInputs(), sdkWheel, 'Original SDK package or Remote transport changed after cross-client acceptance');
    console.log(`Accepted original wheel SHA-256 ${sdkWheel.wheelSha256}`);
  } else if (sharedClients) {
    // Both processes use the same state directory. The observer requires
    // the first successful close, live FD observation, ACK and process exit
    // before this test opens a second explicit owner.
    const state = join(consumer, 'host-state');
    async function runSharedOwner(selector: string, stem: string) {
      let record: SharedCommand;
      try {
        record = await runNativeInstallCommand(process.execPath,
          ['host-acceptance.mjs', executable, selector], {cwd: consumer, env, state});
      } catch (failure) {
        if ((failure as {commandRecord?: SharedCommand}).commandRecord) await writeFile(join(root, stem + '-command.json'),
          JSON.stringify((failure as {commandRecord?: SharedCommand}).commandRecord, null, 2) + '\n', {flag: 'wx'});
        throw failure;
      }
      records.push(record);
      await writeFile(join(root, stem + '-command.json'), JSON.stringify(record, null, 2) + '\n', {flag: 'wx'});
      console.log(record.stdout.trimEnd());
      const evidence = JSON.parse(await readFile(join(consumer, 'native-' + stem + '-acceptance.json'), 'utf8'));
      assert.equal(evidence.ownerPid, record.pid);
      return evidence;
    }
    const original = await runSharedOwner('--shared-clients', 'shared-host');
    const reopened = await runSharedOwner('--shared-saved-restart', 'shared-host-restart');
    assert.equal(reopened.originalOwnerPid, original.ownerPid);
    assert.notEqual(reopened.ownerPid, original.ownerPid);
    sharedHost = {original, reopened};
    const {fixedSharedHostSourceScenarios, runSharedHostSourceAcceptance} =
      await import('./fixtures/shared-host-source-acceptance.mjs');
    sourceControl = [];
    for (const scenario of fixedSharedHostSourceScenarios) {
      const outputRoot = join(root, `shared-source-${scenario}`);
      sourceControl.push(await runSharedHostSourceAcceptance({
        outputRoot, nativeDirectory: cliDirectory, sdkDirectory, scenario,
      }));
    }
  } else {
    await run(process.execPath, ['host-acceptance.mjs', executable], consumer);
    // The same installed launcher/executable must preserve all existing mTLS
    // auth, response-loss, identity and no-resend regressions. Mock Host evidence
    // is separate from the actual Host acceptance above.
    // Hundreds of independently checked wire cases also run under x64 emulation.
    // Keep a finite budget without truncating that required refusal coverage.
    await run(process.execPath, [join(repository, 'scripts/test-native-client.mjs')], root, 0, 420_000);
  }
  if (remoteHttp !== undefined) assert.deepEqual(readRemoteHttp(), remoteHttp);
  if (!sdkWheel) {
    const receipt = {version: 'actql-native-cli-install-acceptance/0.1', cliSourceSha: cli.sourceSha, hostSourceSha: sdk.sourceSha,
      runtimeSourceDelta: [],
      ...(remoteHttp ? {remoteHttp: remoteHttp.member} : {}),
      platform: key, node: process.version, glibc: process.platform === 'linux'
        ? (process.report.getReport() as {header: {glibcVersionRuntime?: string}}).header.glibcVersionRuntime : null,
      artifact, cliPackages: cli.packages.map(({name, version, sha256}) => ({name, version, sha256})),
      hostPackages: sdk.packages.map(({name, version, sha256}) => ({name, version, sha256})),
      registry: 'private-loopback-fixed-RC', publicRegistryPublication: 'not-tested',
      ...(sharedClients ? {acceptedScope: 'parallel named queries, original Saved and separate Source cancellation and crash cases',
        ...(remoteHttp ? {transport: 'verified-packaged-synchronous-https'} : {}),
        sharedHost, sourceControl, unexecuted: ['wire-fault-matrix']} : {}), records};
    await writeFile(join(cliDirectory, `install-${key}-${Date.now()}.json`), `${JSON.stringify(receipt, null, 2)}\n`, {flag: 'wx'});
  }
  scratch.passed(); console.log(`Native Remote CLI ${sdkWheel ? 'Python SDK cross-client' : sharedClients ? 'parallel shared-Host' : 'global installation'} passed: ${key}`);
} finally {await registry.close();}
