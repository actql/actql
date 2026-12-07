// Standalone consumer admission. No Node launcher, compiler, credential,
// product implementation, source build or substitute Native executable.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstat, readFile, readdir} from 'node:fs/promises';
import {isAbsolute, join, resolve} from 'node:path';
import {inventory, unpack} from './package-release.mjs';
import {admitInstalledNativeArtifact, requireNativePackageVersion} from './native-cli-artifact-reader.mjs';
import {admitInstalledBinary} from '../packages/native-cli/bin/actql.mjs';
import {admitInstalledLocalRuntime} from '../packages/native-cli/lib/local-runtime.mjs';
import {maxSdkCandidateBytes, maxSdkWheelBytes, readSdkAcceptanceReceipt, sdkPlatforms} from './release-python-sdk-candidate.mjs';
import {releaseVersion} from './release-version.mjs';
import type {BinaryLike} from 'node:crypto';

type Artifact = Awaited<ReturnType<typeof admitInstalledNativeArtifact>>;
type Payload = {platform: Artifact['platform']; files: Awaited<ReturnType<typeof inventory>>};
type Archive = Payload & {bytes: number; sha256: string; archiveRoot: string};
type PlatformFacts = Pick<Parameters<typeof admitInstalledBinary>[0], 'glibc' | 'macOS'>;

const sha = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
export async function requireCrossClientManifest(directory: string, expected: string) {
  assert.equal(sha(await readFile(join(directory, 'release.json'))), expected,
    'Release manifest differs from the original candidate');
}

export function nativeCliReleaseInstallSelection(args: readonly string[]): {
  cliDirectory: string; sdkDirectory: string; sharedClients: boolean; verifiedRemoteHttp?: boolean;
  pythonSdk?: {directory: string; cliSha256: string; nodeSha256: string; remotePreparation: string; sourceVersion?: true};
} {
  assert(Array.isArray(args) &&
    args.every(value => typeof value === 'string' && value.length > 0) &&
    (args.length === 2 || args.length === 3 && ['--shared-clients', '--verified-remote-http'].includes(args[2]) ||
      args.length === 7 && ['--python-sdk', '--python-sdk-ci'].includes(args[2])),
  'usage: test-native-cli-release-install.mjs <CLI-RC> <Node-RC> [--shared-clients|--verified-remote-http|{--python-sdk|--python-sdk-ci} <SDK pair> <CLI manifest SHA-256> <Node manifest SHA-256> <Remote preparation>]');
  if (args.length === 7) {
    const [directory, cliSha256, nodeSha256, remotePreparation] = args.slice(3);
    for (const pin of [cliSha256, nodeSha256]) assert.match(pin, /^[a-f0-9]{64}$/u, 'Expected a fixed release manifest digest');
    return {cliDirectory: resolve(args[0]), sdkDirectory: resolve(args[1]), sharedClients: false,
      pythonSdk: {directory: resolve(directory), cliSha256, nodeSha256, remotePreparation: resolve(remotePreparation),
        ...(args[2] === '--python-sdk-ci' ? {sourceVersion: true} : {})}};
  }
  return {cliDirectory: resolve(args[0]), sdkDirectory: resolve(args[1]),
    sharedClients: args.length === 3,
    ...(args[2] === '--verified-remote-http' ? {verifiedRemoteHttp: true} : {})};
}

// Read both same-run downloads. The Release candidate workflow supplies the
// original artifact names for its source, run, attempt and platform.
export async function readInstalledPythonSdkPair(directory: string, source: string, version: string) {
  const pythonVersion = releaseVersion(version).pythonVersion;
  const file = `actql_sdk-${pythonVersion}-py3-none-any.whl`;
  assert.deepEqual((await readdir(directory)).sort(), [...sdkPlatforms].sort(), 'Both SDK artifact downloads are required');
  const read = async (path: string, limit: number) => {
    const file = await lstat(path);
    assert(file.isFile() && file.size > 0 && file.size <= limit, 'Invalid SDK artifact member');
    const bytes = await readFile(path);
    assert.equal(bytes.length, file.size, 'SDK artifact member changed during reading');
    return bytes;
  };
  const platforms = await Promise.all(sdkPlatforms.map(async platform => {
    const root = join(directory, platform);
    assert((await lstat(root)).isDirectory(), 'Expected the original SDK platform directory');
    assert.deepEqual((await readdir(root)).sort(), ['acceptance.json', file], 'Expected the original SDK receipt and wheel only');
    const receipt = await read(join(root, 'acceptance.json'), maxSdkCandidateBytes);
    const wheelSha256 = readSdkAcceptanceReceipt(JSON.parse(receipt.toString('utf8')), platform, source, pythonVersion, file);
    const path = join(root, file), bytes = await read(path, maxSdkWheelBytes);
    assert.equal(sha(bytes), wheelSha256, 'SDK wheel differs from the original receipt');
    return {path, bytes, wheelSha256, receiptSha256: sha(receipt)};
  }));
  const [linux, darwin] = platforms;
  assert(linux.wheelSha256 === darwin.wheelSha256 && linux.bytes.equals(darwin.bytes),
    'Both Release candidate jobs must accept identical SDK wheel bytes');
  return {path: linux.path, wheelSha256: linux.wheelSha256,
    receiptSha256: {linux: linux.receiptSha256, darwin: darwin.receiptSha256}, pythonVersion};
}

export function admitInstalledNativeRemoteHttp(directory: string,
  expected: Omit<Parameters<typeof admitInstalledLocalRuntime>[0]['expected'], 'platform'>,
  artifact: Pick<Artifact, 'platform' | 'localRuntime'>) {
  const runtime = admitInstalledLocalRuntime({
    root: directory, expected: {...expected, platform: artifact.platform}, metadata: artifact.localRuntime!,
  });
  const member = runtime.libraries.find(value => value.role === 'remote-http');
  assert(member, 'The selected Native Remote installation requires the verified HTTP member');
  return {member, libraryPath: join(directory, member.path)};
}

export function nativeStandaloneAcceptanceScope() {
  return {acceptedScope: 'only completed direct Native --version/help/refusal and original Remote Host fixture; Node-free Native child PATH; separate public Node Host installation',
    unverified: ['Local execution/bootstrap/approval', 'standard Project/README CLI', 'other platforms', 'npm Native launcher installation', 'full fault matrix', 'owner approval/publication authority']};
}

export function nativeReleaseInstallSelection(args: readonly string[]) {
  assert(Array.isArray(args) && args.length === 5,
    'usage: test-native-standalone-install.mjs <fixed-directory> <externally-retained-SHA256> <native-target-id> <host-node-target-id> <new-external-consumer-directory>');
  assert.match(args[1], /^[a-f0-9]{64}$/u); assert(args[2] && args[3] && args[2] !== args[3]);
  return {directory: resolve(args[0]), manifestSha256: args[1], targetId: args[2], hostTargetId: args[3],
    consumer: resolve(args[4]), kind: 'public-native-standalone'};
}

export function nativeStandaloneEnvironment(parent: NodeJS.ProcessEnv, root: string) {
  assert(isAbsolute(root));
  const env: NodeJS.ProcessEnv = {PATH: '', HOME: join(root, 'home'), TMPDIR: join(root, 'tmp')};
  for (const key of ['LANG', 'LC_ALL', 'LC_CTYPE', 'TZ'])
    if (typeof parent[key] === 'string') env[key] = parent[key];
  // Remote configuration/TLS is passed by the original explicit argv. There
  // are no inherited ActQL profiles, Node/loader injections or credentials.
  return env;
}

export async function verifyNativeStandaloneInstallation(directory: string, item: Payload, artifact: Artifact,
  source: string, version: string, platformFacts: PlatformFacts) {
  const stat = await lstat(directory); assert(stat.isDirectory() && !stat.isSymbolicLink());
  assert.equal(item.platform, artifact.platform);
  assert.deepEqual(await inventory(directory), item.files, 'Installed standalone payload differs from the original complete byte/mode inventory');
  assert.deepEqual(await admitInstalledNativeArtifact(directory, source), artifact);
  requireNativePackageVersion(artifact, version);
  const executable = join(directory, 'bin/actql-native-client'), file = await lstat(executable);
  assert(file.isFile() && !file.isSymbolicLink() && (file.mode & 0o111), 'Original standalone binary must remain executable');
  // Reuse the launcher's original platform/ABI admission, but execute Native
  // directly. No Node launcher becomes an archive runtime dependency.
  const bytes = await readFile(executable);
  admitInstalledBinary({key: artifact.platform, expected: artifact, metadata: artifact, binary: bytes, ...platformFacts});
  return {executable, binarySha256: sha(bytes), binaryBytes: bytes.length, payloadFiles: item.files.length};
}

export async function extractNativeStandaloneDownload(archive: string, destination: string, item: Archive, artifact: Artifact,
  source: string, version: string, platformFacts: PlatformFacts) {
  const stat = await lstat(archive); assert(stat.isFile() && !stat.isSymbolicLink());
  const original = await readFile(archive); assert.equal(original.length, item.bytes); assert.equal(sha(original), item.sha256);
  try {await lstat(destination); assert.fail('Standalone extraction destination already exists');}
  catch (failure) {if ((failure as NodeJS.ErrnoException).code !== 'ENOENT') throw failure;}
  const directory = await unpack(archive, destination, {rootName: item.archiveRoot});
  const admitted = await verifyNativeStandaloneInstallation(directory, item, artifact, source, version, platformFacts);
  assert.deepEqual(await readFile(archive), original, 'Original public archive changed during extraction');
  return {directory, ...admitted};
}
