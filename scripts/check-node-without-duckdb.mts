import {execFileSync} from 'node:child_process';
import {cpSync, mkdirSync, readFileSync, symlinkSync, writeFileSync} from 'node:fs';
import {join, basename, dirname, relative, resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {buildNodeDirectoryNative} from './build-node-directory-native.mjs';
import {linkedMoonJsSource} from './build-sdk-package.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {adaptSharedHostRuntime} from '../adapters/workers/moon-runtime.mjs';

const root = fileURLToPath(new URL('../',import.meta.url));
const packages = ['node_host_conformance', 'connectors_builtin_node', 'platform_node/sqlite_scope'];
const bridge = 'client_values_host_abi';
execFileSync(process.execPath,['scripts/node-host-fixtures.mjs'],{cwd:root,stdio:'inherit'});
const output = execFileSync('moon', ['build', '--target', 'js', '--release', '--frozen',
  '-j', '2', '--output-json', ...[...packages, bridge].map(pkg => `src/${pkg}`)], {
  cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'],
});
const scratch = await createOwnedScratch({parent: tmpdir(),
  prefix: 'actql-node-no-duckdb-', label: 'Node dependency isolation'});
const isolated = scratch.path;
buildNodeDirectoryNative({root, destination: isolated});
for (const path of [
  'adapters',
  'scripts',
  'packages/client-wire',
  'package.json',
  'src/connectors/slack/conversations-list.json',
]) {
  const destination = join(isolated,path);
  mkdirSync(dirname(destination),{recursive:true});
  cpSync(join(root,path),destination,{recursive:true,
    filter: path => basename(path) !== 'node_modules'});
}
// Connector manifest tests use the checkout's YAML parser in this isolated tree.
const isolatedModules = join(isolated, 'node_modules');
mkdirSync(isolatedModules, {recursive: true});
cpSync(dirname(fileURLToPath(import.meta.resolve('yaml/package.json'))),
  join(isolatedModules, 'yaml'), {recursive: true});
for (const pkg of packages) {
  const source = resolve(root, linkedMoonJsSource(output, pkg));
  const build = join(isolated, '_build/js/release/build');
  const canonical = join(build, 'actql/actql', pkg, basename(source));
  const flat = join(build, pkg, basename(source));
  mkdirSync(dirname(canonical), {recursive: true});
  mkdirSync(dirname(flat), {recursive: true});
  cpSync(source, canonical);
  symlinkSync(relative(dirname(flat), canonical), flat);
}
// The compiler-linked Node modules resolve their CJS suppliers from the backend directory.
symlinkSync('../../adapters', join(isolated, '_build/js/adapters'), 'dir');
const workerBridge = join(isolated, '_build/workers/modules/bridge.mjs');
mkdirSync(dirname(workerBridge), {recursive: true});
writeFileSync(workerBridge, adaptSharedHostRuntime(
  readFileSync(resolve(root, linkedMoonJsSource(output, bridge)), 'utf8')));
execFileSync(process.execPath,['--input-type=module','-e',`
  import {createRequire} from 'node:module';
  import assert from 'node:assert/strict';
  const require = createRequire(new URL('./adapters/connectors/duckdb/node/session.mjs',import.meta.url));
  assert.throws(() => require.resolve('@duckdb/node-api'),{code:'MODULE_NOT_FOUND'});
  await import('./scripts/node-host-subset-fixture.mjs');
`],{cwd:isolated,stdio:'inherit'});
execFileSync(process.execPath,[
  '--test',
  'scripts/connector-node-bundles.test.mjs',
  'adapters/host-node/strategy.test.mjs',
  'adapters/host-common/managed-failure.test.mjs',
],
  {cwd:isolated,stdio:'inherit'});
console.log('Dependency-free standard-entry checks passed.');
scratch.passed();
