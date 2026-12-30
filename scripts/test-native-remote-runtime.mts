import {copyNativePreparationTools} from './native-preparation-lanes.mjs';
import {nativeResidentPortableCoreBuildArgs, prepareNativeResidentPortableCore} from './native-resident-portable-preparation.mjs';
import {runNativeQueryTests} from './native-query-coverage.mjs';
import {timedRemoteAsyncPhase, timedRemotePhase} from './fixtures/native-remote-phase-timing.mjs';
import {testBundleReports} from './fixtures/native-bundle-report.mjs';
import {execFileSync, spawn} from 'node:child_process';
import {createHash, generateKeyPairSync, sign, X509Certificate, type BinaryLike} from 'node:crypto';
import {existsSync} from 'node:fs';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {delimiter, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {checked} from '../adapters/host-common/runtime-result.mjs';


const repositoryRoot = fileURLToPath(new URL('../', import.meta.url));
const evidenceCid = (value: BinaryLike) =>
  `sha256:${createHash('sha256').update(value).digest('hex')}`;
const scratchParent = process.env.ACTQL_TEST_SCRATCH_ROOT;
if (typeof scratchParent !== 'string' || scratchParent.length === 0) {
  throw new Error('ACTQL_TEST_SCRATCH_ROOT is required');
}
await mkdir(scratchParent, {recursive: true});
const root = await mkdtemp(join(scratchParent, 'native-remote-runtime-'));
const storeRoot = join(root, 'store');
const agentRoot = join(root, 'agent');
const standardRoot = join(root, 'standard');
const valuesRoot = join(root, 'values');
await mkdir(storeRoot, {recursive: true});
await mkdir(agentRoot, {recursive: true});
await mkdir(standardRoot, {recursive: true});
await mkdir(valuesRoot, {recursive: true});

const openssl = (...args: string[]) => execFileSync('openssl', args,
  {cwd: root, stdio: 'ignore'});

async function issueTestCertificates() {
  openssl('genrsa', '-out', 'ca.key', '2048');
  openssl('req', '-x509', '-new', '-key', 'ca.key', '-out',
    'ca.crt', '-subj', '/CN=ActQL Values Test CA', '-days', '1');
  await writeFile(join(root, 'server.ext'),
    'subjectAltName=DNS:localhost,IP:127.0.0.1\n' +
      'extendedKeyUsage=serverAuth\n');
  await writeFile(join(root, 'client.ext'),
    'extendedKeyUsage=clientAuth\n');
  for (const name of ['server', 'coordinator']) {
    openssl('genrsa', '-out', `${name}.key`, '2048');
    openssl('req', '-new', '-key', `${name}.key`, '-out',
      `${name}.csr`, '-subj', `/CN=${name}`);
    openssl('x509', '-req', '-in', `${name}.csr`, '-CA', 'ca.crt',
      '-CAkey', 'ca.key', '-CAcreateserial', '-out', `${name}.crt`,
      '-days', '1', '-extfile', name === 'server'
        ? 'server.ext' : 'client.ext');
  }
  const certificate = await readFile(join(root, 'coordinator.crt'));
  return {
    ca: await readFile(join(root, 'ca.crt')),
    peer: new X509Certificate(certificate).fingerprint256,
  };
}

const portableMoon = join(process.env.MOON_HOME ?? '', 'bin', 'moon');
const nativeMoonHome = join(root, 'compiler-tool');
const moon = join(nativeMoonHome, 'bin', 'moon');
// Preserve stripped and default Query profiles in separate generated roots.
const nativeTargetArguments = ['--target-dir', join(root, 'native-strip-build')];
const nativeEnvironment = (environment: NodeJS.ProcessEnv) => ({...environment, MOON_HOME: nativeMoonHome,
  PATH: join(nativeMoonHome, 'bin') + delimiter + (environment.PATH ?? '')});
const cryptoLibrary = process.env.ACTQL_TEST_NATIVE_CRYPTO_LIBRARY ??
  (process.platform === 'darwin'
    ? [
        '/opt/homebrew/opt/openssl@3/lib/libcrypto.3.dylib',
        '/usr/local/opt/openssl@3/lib/libcrypto.3.dylib',
      ].find(existsSync) ?? 'libcrypto.3.dylib'
    : 'libcrypto.so.3');
const sqliteLibrary = process.env.ACTQL_TEST_NATIVE_SQLITE_LIBRARY ??
  (process.platform === 'darwin'
    ? '/usr/lib/libsqlite3.dylib'
    : 'libsqlite3.so.0');
const duckdbLibraryName = process.platform === 'darwin'
  ? 'libduckdb.dylib'
  : 'libduckdb.so';
const duckdbLibrary = process.env.ACTQL_TEST_DUCKDB_LIBRARY ?? join(
  repositoryRoot,
  'adapters',
  'connectors',
  'duckdb',
  'node',
  'node_modules',
  '@duckdb',
  `node-bindings-${process.platform}-${process.arch}`,
  duckdbLibraryName,
);
if (!existsSync(duckdbLibrary)) {
  throw new Error(`native DuckDB library is required: ${duckdbLibrary}`);
}
const targetTriple = process.platform === 'darwin' && process.arch === 'arm64'
  ? 'aarch64-apple-darwin'
  : process.platform === 'linux' && process.arch === 'x64'
    ? 'x86_64-unknown-linux-gnu'
    : undefined;
if (targetTriple === undefined) {
  throw new Error(
    `unsupported native runtime test target ${process.platform}/${process.arch}`,
  );
}

let verificationSucceeded = false;
try {
  // One verified private compiler/Core installation per original invocation.
  // No Node-wide environment or installed preparation bytes are changed.
  const nativeToolMarker = JSON.stringify({pin: JSON.parse(await readFile(join(repositoryRoot, 'toolchain.json'), 'utf8')),
    platform: process.platform + '-' + process.arch});
  timedRemotePhase('compiler-copy', () => copyNativePreparationTools(process.env.MOON_HOME!, nativeMoonHome,
    nativeToolMarker));
  timedRemotePhase('portable-core', () => prepareNativeResidentPortableCore(repositoryRoot, {
    coordinator: true,
    prepare: () => execFileSync(portableMoon, [...nativeResidentPortableCoreBuildArgs],
      {cwd: repositoryRoot, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']})
  }));
  const {coordinatorBundleFixturePrepare} = await import(new URL(
    '../_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js', import.meta.url,
  ).href);
  const keys = generateKeyPairSync('ed25519');
  const component = Buffer.from('native-runtime');
  const bundle = checked(coordinatorBundleFixturePrepare(
    'bundle-authority-a', 'native-runtime', 'native/1', targetTriple,
    [{role: 'runtime_executable', cid: evidenceCid(component), bytes: BigInt(component.byteLength)}],
    'local', 'local/1', 'strategy/1',
  )) as {cid: string; body: string; preimage: Uint8Array};
  const signature = sign(null, bundle.preimage, keys.privateKey).toString('base64url');
  // Real processes hold and hand over the Site executor slot lock.
  const slotRoot = join(root, 'executor-slot');
  await mkdir(slotRoot, {recursive: true, mode: 0o700});
  timedRemotePhase('executor', () => execFileSync(moon, [
    'test', 'src/platform_native/executor_slot', '--target', 'native', '--strip', ...nativeTargetArguments,
  ], {
    cwd: repositoryRoot,
    env: nativeEnvironment({...process.env, ACTQL_TEST_NATIVE_EXECUTOR_SLOT_ROOT: slotRoot}),
    stdio: 'inherit',
  }));
  timedRemotePhase('runtime', () => execFileSync(moon, [
    'test', 'src/platform_native/remote_runtime/native_test',
    '--target', 'native', '--strip', ...nativeTargetArguments,
  ], {
    cwd: repositoryRoot,
    env: nativeEnvironment({
      ...process.env,
      ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
      ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_ROOT: storeRoot,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
        keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: bundle.body,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: bundle.cid,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: signature,
    }),
    stdio: 'inherit',
  }));
  await timedRemoteAsyncPhase('query', () => runNativeQueryTests(moon, 'remote-runtime', {
    targetDirectory: join(root, 'native-query-build'),
    cwd: repositoryRoot,
    env: nativeEnvironment({
      ...process.env,
      ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
      ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
      ACTQL_TEST_DUCKDB_LIBRARY: duckdbLibrary,
      ACTQL_TEST_NATIVE_REMOTE_STANDARD_ROOT: standardRoot,
      ACTQL_TEST_NATIVE_REMOTE_VALUES_ROOT: valuesRoot,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
        keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: bundle.body,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: bundle.cid,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: signature,
    }),
  }));
  const agentTls = await issueTestCertificates();
  await timedRemoteAsyncPhase('agent', () => testBundleReports(
    root, agentRoot, agentTls,
    origin => spawn(moon, [
      'test', 'src/platform_native/remote_agent/native_test',
      '--target', 'native', '--strip', ...nativeTargetArguments,
    ], {
      cwd: repositoryRoot,
      env: nativeEnvironment({
        ...process.env,
        ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
        ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
        ACTQL_TEST_NATIVE_REMOTE_AGENT_ROOT: agentRoot,
        ACTQL_TEST_NATIVE_BUNDLE_REPORT_URL: origin,
        ACTQL_TEST_NATIVE_HTTP_CA: join(root, 'ca.crt'),
        ACTQL_TEST_NATIVE_HTTP_CERT: join(root, 'coordinator.crt'),
        ACTQL_TEST_NATIVE_HTTP_KEY: join(root, 'coordinator.key'),
        ACTQL_TEST_NATIVE_HTTP_LIBRARY: process.env.ACTQL_TEST_NATIVE_HTTP_LIBRARY ??
          (process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4'),
        ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT: agentRoot,
        ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
        ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
          keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
        ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: bundle.body,
        ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: bundle.cid,
        ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: signature,
      }),
      stdio: 'inherit',
    }),
  ));
  verificationSucceeded = true;
} finally {
  if (verificationSucceeded && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
    await rm(root, {recursive: true, force: true});
  } else {
    console.log(`Native remote runtime scratch kept: ${root}`);
  }
}
