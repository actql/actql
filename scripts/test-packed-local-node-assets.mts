import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFileSync, readdirSync, statSync, utimesSync} from 'node:fs';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {basename, join, relative, sep} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from './owned-scratch.mjs';
import {packedClientPackage, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {initialControlPackage, initialControlPolicyModules, linkInitialControlReceiver}
  from './client-bridge-mirrors.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
// The installation and states of this run; removed after it passed.
const scratch = await createOwnedScratch({parent: build,
  prefix: 'packed-local-assets-', label: 'packed Local Host assets',
  digests: () => readdirSync(root).filter(name => name.endsWith('.tgz'))
    .sort()});
const root: string = scratch.path;
const environment = {...process.env,
  npm_config_cache: join(build, 'npm-cache')};

function run(command: string, args: string[], cwd: string, env: NodeJS.ProcessEnv = environment) {
  const result = spawnSync(command, args, {cwd, env,
    encoding: 'utf8', timeout: command === 'npm' && args[0] === 'pack' ? 180000 : 30000});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

const artifacts = [];
for (const name of ['client-wire', 'sdk', 'local-node']) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
      join(repository, 'packages', name))});
  artifacts.push(join(root, `actql-${name}-0.0.0-development.tgz`));
}
await writeFile(join(root, 'package.json'),
  '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', ...artifacts,
  await pinnedDuckDBPackage(repository)], root);
const moduleRoot = join(root, 'node_modules/@actql/local-node');
// The hosted consumer may have the packed artifact without its producer's build tree.
run('moon', ['build', '--target', 'js', '--release', '--frozen', 'src/' + initialControlPackage], repository);
const startupSource = join(build, 'js/release/build/actql/actql',
  initialControlPackage, initialControlPackage + '.js');
for (const receiver of initialControlPolicyModules) {
  assert.deepEqual(await readFile(join(moduleRoot, receiver)),
    linkInitialControlReceiver(readFileSync(join(repository, receiver)), startupSource),
    `the installed receiver ${receiver} contains the exact linked MoonBit policy`);
}
const runtimeRoot = join(moduleRoot, '_build/js/release/build');
const runtimeFiles = localNodePackageInputs(repository).runtimeFiles;
const packedFiles = readdirSync(runtimeRoot, {recursive: true, withFileTypes: true})
  .filter(entry => !entry.isDirectory())
  .map(entry => relative(runtimeRoot, join(entry.parentPath, entry.name)).split(sep).join('/'));
assert.deepEqual(packedFiles.sort(), [...runtimeFiles].sort(),
  'the installed Local runtime contains exactly the selected Host, platform and provider modules');
for (const name of runtimeFiles) assert((await readFile(join(runtimeRoot, name))).byteLength > 0);
await copyFile(join(repository, 'packages/sdk/fixtures/values.json'), join(root, 'values.json'));
await writeFile(join(root, 'smoke.mjs'), `
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {connect} from '@actql/local-node';
globalThis.fetch = () => { throw new Error('NetworkOnPackedLocalRun'); };
for (const exportPath of ['effect-run', 'runtime']) {
  assert.throws(() => import.meta.resolve('@actql/local-node/' + exportPath),
    {code: 'ERR_PACKAGE_PATH_NOT_EXPORTED'});
}
for (const path of [
  'host-node/entry.mjs', 'host-node/in-process-client.mjs', 'host-node/installed-effect-site.mjs',
  'host-node/client-request-journal.mjs', 'host-node/client-request-journal-records.mjs',
  'host-node/client-request-journal-submission-originals.mjs', 'host-node/client-request-journal-attempts.mjs',
  'host-node/sqlite-checkpoint-journal.mjs', 'host-node/sqlite-checkpoint-journal-storage.mjs',
  'host-node/sqlite-checkpoint-journal-wire.mjs', 'host-node/sqlite-checkpoint-journal-close.mjs',
  'host-node/client-run-start.mjs',
  'host-node/sqlite-effect-ledger.mjs', 'host-node/sqlite-effect-ledger-reads.mjs',
  'host-node/sqlite-effect-ledger-storage.mjs', 'host-node/effect-ledger.mjs',
  'host-node/effect-ledger-evidence.mjs', 'host-node/effect-physical-dispatch.mjs',
  'store-local/publication-store.mjs',
  'store-local/delivery-attempt-index.mjs',
  'local-node/installed-project-mock.mjs', 'local-node/installed-mock-row-effect.mjs',
  'local-node/fixture-file-source.mjs',
]) {
  assert.equal(existsSync('./node_modules/@actql/local-node/adapters/' + path), false, path);
}
const client = await connect({mode: 'local', owner: 'local', installation: {directory: '.actql'}});
try {
  const run = await client.startSource(readFileSync('values.json', 'utf8'), {format: 'json'});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
} finally {await client.close();}
`);
const cacheRoot = join(root, 'compile-cache');
const cacheEnvironment = {...environment, NODE_COMPILE_CACHE: cacheRoot,
  NODE_DISABLE_COMPILE_CACHE: undefined};
run(process.execPath, ['smoke.mjs'], root, cacheEnvironment);
const hostComponent = join(runtimeRoot, 'client_values_host_abi/client_values_host_abi.js');
const hostSha = createHash('sha256').update(readFileSync(hostComponent)).digest('hex');
const cacheName = `actql-1-${process.version}-${process.arch}-${hostSha}`;
const [cacheFile, ...extra] = readdirSync(cacheRoot, {recursive: true, encoding: 'utf8'})
  .filter(path => basename(path) === cacheName);
assert.ok(cacheFile);
assert.deepEqual(extra, []);
const cachePath = join(cacheRoot, cacheFile);
utimesSync(cachePath, 1, 1);
const savedAt = statSync(cachePath).mtimeMs;
run(process.execPath, ['smoke.mjs'], root, cacheEnvironment);
assert.equal(statSync(cachePath).mtimeMs, savedAt);
console.log('Two packed Local SDK processes read the Named Result and reused the same Host cache');
// The smoke closed its Hosts and ran to completion through spawnSync.
scratch.passed();
