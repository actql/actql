import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {chmod, copyFile, mkdir, mkdtemp, readFile, rename, rm} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {admitInstalledNativeArtifactMaterial} from './native-cli-artifact-reader.mjs';
import {admitNativeReleaseManifest} from './native-cli-release.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {unpack} from './package-release.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const sha256 = (body: Buffer) => createHash('sha256').update(body).digest('hex');

async function stageNodeLocalRuntime(release: string, manifestSha256: string, platform: string, destination: string) {
  const manifestBytes = await readFile(join(release, 'release.json'));
  assert.equal(sha256(manifestBytes), manifestSha256, 'Native Local producer manifest differs');
  const manifest = admitNativeReleaseManifest(JSON.parse(manifestBytes.toString('utf8')));
  const source = checkoutState(repository);
  assert(source.clean, 'Native Local staging requires clean source');
  assert.equal(manifest.sourceSha, source.revision, 'Native Local producer source differs');
  const record = manifest.artifacts.find(artifact => artifact.platform === platform);
  const archive = manifest.packages.find(item => item.name === `@actql/cli-${platform}`);
  assert(record?.localRuntime && archive, 'Native Local producer did not supply the selected platform');
  const archivePath = join(release, archive.file);
  assert.equal(sha256(await readFile(archivePath)), archive.sha256, 'Native Local platform archive differs');

  await mkdir(dirname(destination), {recursive: true});
  const scratch = await mkdtemp(join(dirname(destination), '.stage-local-runtime-'));
  try {
    const original = await unpack(archivePath, join(scratch, 'archive'));
    const {artifact, localRuntime: runtime} = await admitInstalledNativeArtifactMaterial(original, source.revision);
    assert.deepEqual(artifact, record, 'Native Local archive differs from the original producer');
    assert(runtime);
    const staged = join(scratch, 'runtime');
    await mkdir(staged);
    for (const member of ['artifact.json', record.localRuntime.path,
      ...[...runtime.libraries, ...runtime.assets, ...runtime.licenses].map(item => item.path)]) {
      const output = join(staged, member);
      await mkdir(dirname(output), {recursive: true});
      await copyFile(join(original, member), output);
    }
    await rename(staged, destination);
    const testCli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    if (testCli) {
      await copyFile(join(original, 'bin/actql-native-client'), testCli);
      await chmod(testCli, 0o755);
    }
  } finally {
    await rm(scratch, {recursive: true, force: true});
  }
}

const [release, manifestSha256, platform, destination] = process.argv.slice(2);
assert(process.argv.length === 6, 'usage: stage-node-local-runtime.mjs <Native release> <manifest SHA-256> <platform> <destination>');
await stageNodeLocalRuntime(resolve(release), manifestSha256, platform, resolve(destination));
