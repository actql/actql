import {execFileSync} from 'node:child_process';
import {cpSync, mkdirSync} from 'node:fs';
import {join, basename, dirname} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {buildNodeDirectoryNative} from './build-node-directory-native.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';

const root = fileURLToPath(new URL('../',import.meta.url));
const packages = ['node_host_conformance', 'connectors_builtin_node', 'platform_node/sqlite_scope'];
execFileSync(process.execPath,['scripts/node-host-fixtures.mjs'],{cwd:root,stdio:'inherit'});
for (const pkg of packages) {
  execFileSync('moon',['build','--target','js','--release',`src/${pkg}`],{cwd:root,stdio:'inherit'});
}
const scratch = await createOwnedScratch({parent: tmpdir(),
  prefix: 'actql-node-no-duckdb-', label: 'Node dependency isolation'});
const isolated = scratch.path;
buildNodeDirectoryNative({root, destination: isolated});
for (const path of [
  'adapters',
  'scripts',
  'packages/client-wire',
  'package.json',
  'src/connectors/notion/user-list-request.json',
  'src/connectors/slack/conversations-list.json',
]) {
  const destination = join(isolated,path);
  mkdirSync(dirname(destination),{recursive:true});
  cpSync(join(root,path),destination,{recursive:true,
    filter: path => basename(path) !== 'node_modules'});
}
for (const pkg of packages) {
  const directory = `_build/js/release/build/${pkg}`;
  const artifact = `${basename(pkg)}.js`;
  mkdirSync(join(isolated,directory),{recursive:true});
  cpSync(join(root,directory,artifact),join(isolated,directory,artifact));
}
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
