import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFile, mkdir, mkdtemp, readFile, rename, rm, writeFile} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {admitInstalledLocalRuntime} from '../packages/native-cli/lib/local-runtime.mjs';
import {admitNativeArtifact} from './native-cli-artifact-reader.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {checkoutState, packClientPackages, packedClientPackage, packedNpmCache,
  packClientTarball} from './packed-client-packages.mjs';

assert.equal(process.platform, 'darwin');
assert.equal(process.arch, 'arm64');

const repository = fileURLToPath(new URL('../', import.meta.url));
const platform = 'darwin-arm64';
const {revision, clean} = checkoutState(repository);
assert(clean, 'Packed selected startup requires an exact source checkout');
assert(process.argv.length <= 3, 'Supply the original Darwin Local artifact directory');
const nativeArtifact = process.argv[2];
if (nativeArtifact !== undefined) {
  // Pack the same verified production members that the ordinary Host will open.
  // This does not package or install the Native CLI.
  const original = resolve(nativeArtifact);
  const artifact = await admitNativeArtifact(original, revision);
  assert.equal(artifact.platform, platform);
  const metadata = artifact.localRuntime;
  assert(metadata, 'Native producer did not supply the Darwin Local runtime');
  const expected = {sourceSha: revision, platform, localRuntimeSha256: metadata.sha256};
  const runtime = admitInstalledLocalRuntime({root: original, expected, metadata});
  const destination = join(repository, 'packages/local-node/_build/local-runtime');
  await mkdir(dirname(destination), {recursive: true});
  const staging = await mkdtemp(join(dirname(destination), '.selected-runtime-'));
  try {
    for (const member of ['artifact.json', metadata.path,
      ...[...runtime.libraries, ...runtime.assets, ...runtime.licenses].map(item => item.path)]) {
      const output = join(staging, member);
      await mkdir(dirname(output), {recursive: true});
      await copyFile(join(original, member), output);
    }
    admitInstalledLocalRuntime({root: staging, expected, metadata});
    await rename(staging, destination);
  } finally {
    await rm(staging, {recursive: true, force: true});
  }
}

const names = ['client-wire', 'sdk', 'provider-ai-sdk', 'node', 'local-node'];
const tarballs = names.map(name => `actql-${name}-0.0.0-development.tgz`);
const scratch = await createOwnedScratch({parent: join(repository, '..', '.codex-scratch'),
  prefix: 'packed-selected-startup-', label: 'packed selected startup',
  digests: () => tarballs});
const {path: root} = scratch;
const source = await packClientPackages({repository, destination: root, names,
  pack: name => packedClientPackage({repository, name, destination: root,
    pack: () => packClientTarball(repository, root, name)})});
console.log(`Packed selected startup from ${source}`);

const env = {...process.env, NODE_OPTIONS: undefined, npm_config_cache: packedNpmCache(root)};
function run(command: string, args: string[], timeout: number, cwd = root) {
  const result = spawnSync(command, args, {cwd, encoding: 'utf8', timeout, env});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed\n${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}
await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', ...tarballs.map(path => join(root, path))], 120_000);
const runtimeRoot = join(root, 'node_modules/@actql/local-node/_build/local-runtime');
const artifact = JSON.parse(await readFile(join(runtimeRoot, 'artifact.json'), 'utf8'));
assert.equal(artifact.sourceSha, source, 'Packed Local runtime must match the package source');
assert.equal(artifact.platform, platform);
admitInstalledLocalRuntime({root: runtimeRoot, metadata: artifact.localRuntime,
  expected: {sourceSha: source, platform, localRuntimeSha256: artifact.localRuntime.sha256}});
const startup = join(root, 'startup.mjs');
await copyFile(join(repository, 'scripts/fixtures/packed-selected-infer-startup.mjs'), startup);

function checkPhase(label: string, phase: string, cwd: string, preload: string[] = []) {
  const output = run(process.execPath, [...preload, startup, phase], 60_000, cwd);
  const report = JSON.parse(output.trim()) as {phase: string; oldDatabaseOpens: number};
  assert.equal(report.phase, phase);
  assert.equal(report.oldDatabaseOpens, 0);
  console.log(JSON.stringify({case: label, ...report}));
}
for (const [pkg, phase] of [['node', 'submit'], ['local-node', 'read']]) {
  checkPhase(`selected-${phase}`, phase, root, ['--no-lazy', '--require', `@actql/${pkg}/selected-infer-startup`]);
}
checkPhase('stock-reads-selected', 'read', root);
const stock = join(root, 'stock');
await mkdir(stock, {mode: 0o700});
checkPhase('stock-submit', 'submit', stock);
checkPhase('stock-cold-read', 'read', stock);
scratch.passed();
