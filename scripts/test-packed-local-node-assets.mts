import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFileSync, readdirSync} from 'node:fs';
import {copyFile, mkdir, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join, relative} from 'node:path';
import {fileURLToPath} from 'node:url';
import {sdkRuntimePackage} from './build-sdk-package.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {packedClientPackage, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {initialControlPackage, initialControlPolicyModules, linkInitialControlReceiver}
  from './client-bridge-mirrors.mjs';
import {runFocusedTests} from './test-execution.mjs';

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

function run(command: string, args: string[], cwd: string) {
  const result = spawnSync(command, args, {cwd, env: environment,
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
for (const name of localNodePackageInputs(repository).runtimeFiles) {
  assert((await readFile(join(moduleRoot, '_build/js/release/build',
    name))).byteLength > 0);
}
await copyFile(join(repository, 'packages/sdk/fixtures/values.json'), join(root, 'values.json'));
await writeFile(join(root, 'smoke.mjs'), `
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {connect} from '@actql/local-node';
globalThis.fetch = () => { throw new Error('NetworkOnPackedLocalRun'); };
assert.throws(() => import.meta.resolve('@actql/local-node/effect-run'),
  {code: 'ERR_PACKAGE_PATH_NOT_EXPORTED'});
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
run(process.execPath, ['smoke.mjs'], root);
console.log('packed Local SDK opened the Common Host and read the Named Result');
const project = join(root, 'retired-local-format');
await mkdir(project);
await writeFile(join(project, 'actql.config.json'),
  JSON.stringify({version: 'actql-config/0.1', connectors: 'connectors.json'}));
await writeFile(join(project, 'connectors.json'),
  JSON.stringify({version: 'actql-connectors/0.1', connections: {local: {
    connector: 'local', root: './data', tables: {events: {path: 'events', format: 'iceberg'}},
  }}}));
run(process.execPath, ['--input-type=module', '--eval', [
  "import assert from 'node:assert/strict';",
  "import {connect} from '@actql/local-node';",
  "await assert.rejects(connect({mode: 'local', owner: 'local', installation: {directory: '.actql'}}),",
  "  {code: 'LocalIcebergUnsupported'});",
].join('\n')], project);
console.log('packed Local project rejects Iceberg during connect');
// Use the normal installation's public runtime entry and its original assets.
// The declaration tests pass this one namespace to every nominal consumer.
// These tests also import SDK source. Lend it the runtime from this same pack.
for (const file of sdkRuntimePackage.files) {
  await copyFile(join(root, 'node_modules/@actql/sdk', relative('packages/sdk', file)),
    join(repository, file));
}
const installedCommon = createRequire(join(root, 'package.json'))
  .resolve('@actql/local-node/runtime');
assert.equal(runFocusedTests('node', [
  'adapters/host-node/installed-project-mock.actual.test.mjs',
], {cwd: repository, env: {...environment,
  ACTQL_TEST_PROJECT_COMMON_RUNTIME: installedCommon},
  timeout: 30000, requireAllPassed: true}), 0,
  'packed installed Mock declaration tests failed');
// The smoke closed its Hosts and ran to completion through spawnSync.
scratch.passed();
