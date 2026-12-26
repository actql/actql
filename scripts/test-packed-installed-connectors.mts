// A new producer starts with source inputs and proves its build outputs absent.
// Prepack receives the admitted Native Local payload and prepared Moon dependencies.
import {effectInventoryPrograms} from './fixtures/installed-effect-inventory-acceptance.mjs';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {existsSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {admitInstalledLocalRuntime} from '../packages/native-cli/lib/local-runtime.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {prepareCopiedTypeScript} from './copied-typescript-preparation.mjs';
import {auditPackedPackages} from './packed-package-boundaries.mjs';
import {acquireRunHostClientPackages, checkoutState, packedNpmCache, normalNpmPackJsonArgs, parseNpmPackJson, normalPackSourceInputs, initializeNormalPackSourceIndex} from './packed-client-packages.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {preparePackedClientInstallCache} from './prepare-packed-client-install-cache.mjs';
import {stagePreparedMoonCache} from './fixtures/prepared-moon-dependencies.mjs';
import {copyPreparedRuntimeLinks, runtimePackageInputs} from './runtime-package-inputs.mjs';

type PackEntry = {filename: string; files: {path: string; size: number}[]};

const repository = fileURLToPath(new URL('../', import.meta.url));
const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(cli, 'Stage the matching Native Local adopter for GitHub inventory');
const source = checkoutState(repository);
assert(source.clean, 'The packed connector fixture requires the clean Native producer source');

const nativePackageRuntime = '_build/local-runtime';
const stagedRuntime = join(repository, 'packages/local-node', nativePackageRuntime);
const artifactWire = await readFile(join(stagedRuntime, 'artifact.json'));
const artifact = JSON.parse(artifactWire.toString('utf8')) as {
  sourceSha: string; platform: string; binarySha256: string;
  localRuntime: Parameters<typeof admitInstalledLocalRuntime>[0]['metadata'];
};
assert.equal(artifact.sourceSha, source.revision, 'Packed connector Native runtime source differs');
const binarySha256 = createHash('sha256').update(await readFile(cli)).digest('hex');
assert.equal(binarySha256, artifact.binarySha256, 'Packed connector Native adopter differs');
const runtimeOptions = {expected: {sourceSha: source.revision, platform: artifact.platform,
  localRuntimeSha256: artifact.localRuntime.sha256}, metadata: artifact.localRuntime};
const runtime = admitInstalledLocalRuntime({root: stagedRuntime, ...runtimeOptions});
const nativeMembers = [artifact.localRuntime.path,
  ...[...runtime.libraries, ...runtime.assets, ...runtime.licenses].map(member => member.path)];
const nativePackageFiles = ['artifact.json', ...nativeMembers].map(member => join(nativePackageRuntime, member));

const names = ['client-wire', 'sdk', 'run-host-core', 'local-node', 'node'];
const scratch = await createOwnedScratch({parent: join(repository, '..', '.codex-scratch'),
  prefix: 'packed-installed-connectors-', label: 'fresh packed installed Connectors'});
const producer = join(scratch.path, 'producer'), application = join(scratch.path, 'application');
const artifacts = join(scratch.path, 'artifacts');
for (const path of [producer, application, artifacts]) await mkdir(path);
const environment: NodeJS.ProcessEnv & {npm_config_cache: string} = {...process.env, npm_config_cache: packedNpmCache(scratch.path)};
delete environment.NODE_PATH;
delete environment.ACTQL_PREPACK_LINK_DIGEST;
delete environment.ACTQL_PACKED_CLIENT_PACKAGES;
delete environment.ACTQL_LOCAL_SOURCE_PROFILE;
delete environment.ACTQL_LOCAL_EFFECT_PROFILE;
await preparePackedClientInstallCache(environment.npm_config_cache);
function run(command: string, args: readonly string[], cwd: string, timeout = 120000) {
  const result = spawnSync(command, args, {cwd, env: environment, encoding: 'utf8',
    timeout, maxBuffer: 32 * 1024 * 1024});
  if (result.error || result.status !== 0) throw new Error(
    `PackedConnectorCommandFailed:${command}:${basename(cwd)}\n${result.stdout}\n${result.stderr}`,
    {cause: result.error});
  return result.stdout;
}
const listed = run('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'],
  repository).split('\0').filter(Boolean);
const paths = await normalPackSourceInputs(repository, [...new Set(listed)]);
const sourceDigests: [path: string, sha256: string][] = [];
for (const path of paths) {
  // Sparse checkouts may omit unrelated tests/docs. Every byte actually used
  // by normal prepack must still exist and succeeds through that real build.
  if (!existsSync(join(repository, path))) continue;
  const bytes = await readFile(join(repository, path));
  const output = join(producer, path);
  await mkdir(dirname(output), {recursive: true});
  await writeFile(output, bytes);
  sourceDigests.push([path, createHash('sha256').update(bytes).digest('hex')]);
}
initializeNormalPackSourceIndex(producer, sourceDigests.map(([path]) => path));
assert.equal(existsSync(join(producer, '_build')), false);
for (const name of names) {
  assert.equal(existsSync(join(producer, 'packages', name, '_build')), false);
  assert.equal(existsSync(join(producer, 'packages', name, 'dist')), false);
}
stagePreparedMoonCache(repository, join(producer, '.mooncakes'));
await prepareCopiedTypeScript({source: repository, root: producer, environment,
  run: (command, args, cwd, _environment, timeout) => run(command, args, cwd, timeout)});
// The matching CI job linked these inputs before copying the clean source.
// Prepack still checks interfaces and builds and verifies the packaged assets.
if (process.env.GITHUB_SHA === source.revision) {
  const runtime = runtimePackageInputs(repository);
  const owners = [...runtime.sdk.sources, ...runtime['run-host-core'].sources, ...runtime['local-node'].sources];
  const digest = copyPreparedRuntimeLinks(repository, producer, owners);
  if (digest !== undefined) environment.ACTQL_PREPACK_LINK_DIGEST = digest;
}
// Keep the Native cohort separate from the source index and source digests.
const producerRuntime = join(producer, 'packages/local-node', nativePackageRuntime);
await mkdir(producerRuntime, {recursive: true});
await writeFile(join(producerRuntime, 'artifact.json'), artifactWire, {flag: 'wx'});
for (const member of nativeMembers) {
  const output = join(producerRuntime, member);
  await mkdir(dirname(output), {recursive: true});
  await copyFile(join(stagedRuntime, member), output);
}
admitInstalledLocalRuntime({root: producerRuntime, ...runtimeOptions});
const inputs = localNodePackageInputs(producer);
const packs = [];
// The dependency cohort already ran normal prepack on the same commit.
// The connector-bearing Local Node package still packs from the copied source.
await acquireRunHostClientPackages({repository, destination: artifacts, run:
  (command, args, cwd) => run(command, normalNpmPackJsonArgs(args),
    join(producer, 'packages', basename(cwd)), 180000)});
for (const name of ['client-wire', 'run-host-core']) {
  const path = join(artifacts, `actql-${name}-0.0.0-development.tgz`);
  packs.push({name, path, sha256: createHash('sha256').update(await readFile(path)).digest('hex')});
}
for (const name of ['sdk', 'local-node', 'node']) {
  const output = parseNpmPackJson(run('npm', normalNpmPackJsonArgs(['pack', '--json', '--pack-destination', artifacts]),
    join(producer, 'packages', name), 180000)) as Record<string, PackEntry>;
  const pack = output[0] ?? output[`@actql/${name}`];
  const path = join(artifacts, pack.filename);
  packs.push({name, path, sha256: createHash('sha256').update(await readFile(path)).digest('hex')});
  if (name === 'local-node') {
    for (const file of [...inputs.runtimeFiles.map(path => '_build/js/release/build/' + path),
      ...inputs.dataFiles, ...nativePackageFiles]) {
      assert.ok(pack.files.some(entry => entry.path === file && entry.size > 0),
        `Missing declared package payload: ${file}`);
    }
  }
}
for (const [path, digest] of sourceDigests) {
  assert.equal(createHash('sha256').update(await readFile(join(producer, path))).digest('hex'),
    digest, `Prepack changed copied source: ${path}`);
}
await writeFile(join(application, 'package.json'), '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--offline', '--no-audit', '--no-fund',
  '--no-save', ...packs.map(pack => pack.path)], application);
auditPackedPackages(application, names);
const installedRuntime = join(application, 'node_modules/@actql/local-node', nativePackageRuntime);
assert.deepEqual(await readFile(join(installedRuntime, 'artifact.json')), artifactWire);
admitInstalledLocalRuntime({root: installedRuntime, ...runtimeOptions});
const installationTypecheck = 'connector-table.typecheck.mts';
await copyFile(join(repository, 'packages/local-node', installationTypecheck), join(application, installationTypecheck));
run(process.execPath, [join(repository, 'node_modules/typescript/bin/tsc'),
  '--strict', '--target', 'ES2022', '--module', 'NodeNext',
  '--moduleResolution', 'NodeNext', '--noEmit', '--types', 'node',
  '--typeRoots', join(repository, 'node_modules/@types'), installationTypecheck], application);
await copyFile(join(repository, 'scripts/fixtures/packed-installed-connectors.mjs'),
  join(application, 'acceptance.mjs'));
for (const file of ['declared-source-environment.mjs', 'configuration-wire.mjs']) {
  await copyFile(join(repository, 'scripts/fixtures', file), join(application, file));
}
const declaration = 'github-read-declaration.fixture.json';
await copyFile(join(repository, 'adapters/connectors/github/test', declaration), join(application, declaration));
const setup = join(repository, 'scripts/fixtures/native-github-inventory-adoption.mjs');
const output = run(process.execPath, ['acceptance.mjs', setup, JSON.stringify(inputs.providerBundles)],
  application, 60000);
assert.match(output, /PACKED_INSTALLED_CONNECTORS/);
console.log(output.trim());
// Keep the source and packed campaigns on the exact same authored fixture.
// Copy only acceptance and HTTPS responder fixtures. Run signed adoption in the checkout child.
for (const path of [
  'scripts/fixtures/installed-effect-inventory-acceptance.mjs',
  'adapters/site-node/https-exchange-fixture.mjs',
  'adapters/connectors/github/test/github-graphql.fixture.mjs',
]) {
  const target = join(application, path);
  await mkdir(dirname(target), {recursive: true});
  await copyFile(join(repository, path), target);
  assert.deepEqual(await readFile(target), await readFile(join(repository, path)));
}
const effectEntry = 'scripts/fixtures/packed-effect-inventory.mjs';
await copyFile(join(repository, effectEntry), join(application, effectEntry));
const effectSetup = join(repository, 'scripts/fixtures/native-github-effect-inventory-adoption.mjs');
const effectOutput = run(process.execPath, [effectEntry, effectSetup, ...effectInventoryPrograms], application, 180000);
assert.equal([...effectOutput.matchAll(/^PACKED_EFFECT_INVENTORY /gmu)].length, effectInventoryPrograms.length);
console.log(effectOutput.trim());
console.log('FRESH_CONNECTOR_PACKS', JSON.stringify({
  sourceRevision: source.revision,
  nativeRuntime: {sourceSha: artifact.sourceSha, manifestSha256: artifact.localRuntime.sha256, binarySha256},
  copiedSourceFiles: sourceDigests.length, initiallyEmptyBuild: true,
  sourceInputSha256: createHash('sha256').update(JSON.stringify(sourceDigests)).digest('hex'),
  runtimes: await Promise.all(inputs.runtimeFiles.map(async path => ({path,
    sha256: createHash('sha256').update(await readFile(join(producer,
      'packages/local-node/_build/js/release/build', path))).digest('hex')}))),
  packages: packs.map(({name, sha256}) => ({name, sha256})),
}));
scratch.passed();
