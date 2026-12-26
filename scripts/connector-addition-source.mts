// Source preparation for the existing two/three-implementation check only.
// This copies no runtime, chooses no compiler targets and supplies no ports.
import assert from 'node:assert/strict';
import {copyFileSync, lstatSync, mkdirSync, readFileSync, readdirSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import {productionPackageImports} from './source-dependency-closure.mjs';

// Repository-local includes of the SQLite and Host bootstrap stubs, including
// the platform arms of the allocator source that bootstrap includes directly.
export const connectorAdditionNativeSourcePaths = Object.freeze([
  'packages/python-local-runtime/native/pre-root/owned_capacity.c',
  'src/platform_native/host_bootstrap/owned_capacity.h',
  'packages/python-local-runtime/native/pre-root/owned_domain_borrow.h',
  'packages/python-local-runtime/native/pre-root/owned_domain_borrow.inc',
  'packages/python-local-runtime/native/pre-root/owned_inventory.inc',
  'packages/python-local-runtime/native/pre-root/owned_linux_x64_bundle_profile.h',
  'packages/python-local-runtime/native/pre-root/owned_linux_x64_process_profile.h',
  'src/platform_native/host_bootstrap/owned_region.h',
  'packages/python-local-runtime/native/pre-root/owned_region.inc',
  'packages/python-local-runtime/native/sqlite-component/api.h',
  'packages/python-local-runtime/native/sqlite-component/component.h',
]);

type OriginalInput = Readonly<{path: string; mode: number; digest: string}>;
const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');

function productionMoonSources(root: string, packagePath: string) {
  return readdirSync(join(root,packagePath))
    .filter(name => name.endsWith('.mbt') && !/_(?:wb)?test\.mbt$/u.test(name))
    .sort().map(name => packagePath+'/'+name);
}

export function copyConnectorAdditionHostSource(root: string, destination: string) {
  // The isolate already contains the shared Host. Copy only the retained
  // Carrier dispatch and the registration packages used by the selected Hosts.
  const hostManifests = ['src/platform_native/client_host/moon.pkg',
    'src/platform_native/remote_resident_host/moon.pkg', 'src/client_values_host_abi/moon.pkg'];
  const registrySources = hostManifests
    .flatMap(path => productionPackageImports(readFileSync(join(root, path), 'utf8')))
    .filter(name => name.startsWith('connectors_builtin/'))
    .flatMap(name => {
      const packagePath = 'src/'+name;
      return [packagePath+'/moon.pkg', ...productionMoonSources(root,packagePath)];
    });
  const paths = [...new Set(['src/connectors_builtin/local_carrier_dispatch.mbt',
    ...connectorAdditionNativeSourcePaths, ...registrySources])];
  const inputs = paths.map(path => {
    const source = join(root,path), state = lstatSync(source);
    assert(state.isFile() && !state.isSymbolicLink(),'Nonregular common Host source');
    const bytes = readFileSync(source);
    const target = join(destination,path);
    mkdirSync(dirname(target),{recursive:true});
    copyFileSync(source,target);
    return Object.freeze({path,mode:state.mode & 0o777,digest:digest(bytes)});
  });
  assertConnectorAdditionHostSource(destination,inputs);
  return Object.freeze(inputs);
}

export function assertConnectorAdditionHostSource(root: string, inputs: readonly OriginalInput[]) {
  for (const {path,mode,digest:expected} of inputs) {
    const source = join(root,path), state = lstatSync(source);
    assert(state.isFile() && !state.isSymbolicLink(),'Nonregular retained common Host source');
    assert.equal(state.mode & 0o777,mode,'Changed retained common Host source mode');
    assert.equal(digest(readFileSync(source)),expected,'Changed retained common Host source bytes');
  }
}
