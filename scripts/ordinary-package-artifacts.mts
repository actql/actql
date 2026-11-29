import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash, type BinaryLike, type BinaryToTextEncoding} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {basename, join, resolve} from 'node:path';
import {promisify} from 'node:util';
import {openArtifactZip} from './ci-artifact-reader.mjs';

type VerifyNativeRelease = typeof import('./native-cli-release.mjs').verifyNativeCliRelease;
type OpenRegistry = typeof import('./release-test-registry.mjs').openReleaseTestRegistry;
type Registry = Awaited<ReturnType<OpenRegistry>>;

interface NativePerformanceConsumerInputs {
  packages: string;
  sourceSha: string;
  output: string;
  verify?: VerifyNativeRelease;
  openRegistry?: (cohorts: Parameters<OpenRegistry>[0]) => Promise<Pick<Registry, 'url' | 'close'>>;
  install?: (args: string[], options: {cwd: string; env: NodeJS.ProcessEnv}) => unknown;
}

interface DiagnosticArtifactInputs {
  archive: string;
  output: string;
  producer: {
    purpose: unknown;
    diagnosticOnly: unknown;
    acceptanceEligible: unknown;
    artifactDigest: string;
  };
}

export const nativeCpuPurpose = 'native-approval-cpu-diagnostic';

export const hash = (value: BinaryLike, algorithm = 'sha256', encoding: BinaryToTextEncoding = 'hex') =>
  createHash(algorithm).update(value).digest(encoding);

// Only the verified release manifest and its original npm archives are needed.
// The bounded reader rejects unsafe ZIP names and verifies the complete archive
// digest before any bytes are written or any archived code can run.
export async function extractNativeApprovalDiagnosticArtifact({archive, producer, output}: DiagnosticArtifactInputs) {
  assert.equal(producer.purpose, nativeCpuPurpose);
  assert.equal(producer.diagnosticOnly, true); assert.equal(producer.acceptanceEligible, false);
  const zip = await openArtifactZip(archive, {expectedSha256: producer.artifactDigest});
  try {
    const bytes = await zip.read('release/release.json');
    assert(bytes.length <= 8 * 1024 ** 2, 'Package manifest exceeds bounded input');
    const {admitNativeReleaseManifest} = await import('./native-cli-release.mjs');
    const manifest = admitNativeReleaseManifest(JSON.parse(bytes.toString('utf8')));
    for (const item of manifest.packages) {
      assert.equal(item.file, `${item.name.replace('@', '').replace('/', '-')}-${manifest.cohort.packageVersion}.tgz`);
      assert.equal(basename(item.file), item.file);
    }
    await mkdir(output);
    await writeFile(join(output, 'release.json'), bytes, {flag: 'wx'});
    for (const item of manifest.packages) {
      const body = await zip.read(`release/${item.file}`);
      assert.equal(body.length, item.bytes); assert.equal(hash(body), item.sha256);
      await writeFile(join(output, item.file), body, {flag: 'wx'});
    }
    return {purpose: nativeCpuPurpose, acceptanceEligible: false, archiveSha256: zip.sha256,
      manifestSha256: hash(bytes)};
  } finally {await zip.close();}
}

export async function prepareOrdinaryNativePerformanceConsumer({packages, sourceSha, output,
  verify, openRegistry, install}: NativePerformanceConsumerInputs) {
  packages = resolve(packages); output = resolve(output);
  verify ??= (await import('./native-cli-release.mjs')).verifyNativeCliRelease;
  openRegistry ??= (await import('./release-test-registry.mjs')).openReleaseTestRegistry;
  const manifest = await verify(packages);
  assert.equal(manifest.sourceSha, sourceSha, 'Native packages differ from the checked source');
  await mkdir(output);
  const registry = await openRegistry([{directory: packages, manifest}]);
  try {
    const env = {...process.env};
    for (const key of Object.keys(env)) if (/^npm_config_/iu.test(key)) delete env[key];
    const configuration = Object.assign(env, {npm_config_registry: registry.url,
      npm_config_cache: join(output, 'npm-cache'), npm_config_userconfig: join(output, 'npmrc'),
      npm_config_globalconfig: join(output, 'npmrc-global'), npm_config_update_notifier: 'false',
      npm_config_proxy: '', npm_config_https_proxy: '', NO_PROXY: '127.0.0.1,localhost'});
    delete env.NODE_PATH;
    await writeFile(configuration.npm_config_userconfig, `registry=${registry.url}\n@actql:registry=${registry.url}\n`);
    await writeFile(configuration.npm_config_globalconfig, '');
    install ??= async (args, options) => promisify(execFile)('npm', args,
      {...options, timeout: 120_000, maxBuffer: 8 * 1024 ** 2});
    await install(['install', '-g', '--prefix', output, '--ignore-scripts', '--no-audit', '--no-fund',
      `actql@${manifest.cohort.packageVersion}`], {cwd: output, env});
    return {consumer: join(output, 'lib/node_modules/actql'), sourceSha};
  } finally { await registry.close(); }
}
