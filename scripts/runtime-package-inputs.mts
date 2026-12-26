// The ordinary runtime builder and interface inventory read the same inputs.
import {createHash} from 'node:crypto';
import {lstatSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {finiteRuntimeEntry} from '../adapters/workers/artifact.mjs';
import {sdkRuntimePackage} from './build-sdk-package.mjs';

export function runtimePackageInputs(root: string) {
return {
  'run-host-core': {sources: ['client_values_host_abi', 'checkpoint_runtime_node'],
    embeddedSources: [finiteRuntimeEntry],
    script: 'build-run-host-core-package', args: ['--runtime-only'],
    files: ['packages/run-host-core/dist/client_values_host_abi.js',
      'packages/run-host-core/dist/checkpoint_runtime_node.js',
      'packages/run-host-core/dist/workers_finite.js',
      'packages/run-host-core/dist/workers_finite_payload.js']},
  'coordinator-core': {sources: ['remote_coordinator_abi'],
    script: 'build-remote-coordinator-package',
    files: ['packages/coordinator-core/dist/remote_coordinator_abi.js']},
  'transfer-core': {sources: ['remote_transfer_abi'],
    script: 'build-remote-transfer-package',
    files: ['packages/transfer-core/dist/remote_transfer_abi.js']},
  get 'local-node'() {
    const local = localNodePackageInputs(root);
    return {sources: local.runtimePackages, script: 'build-local-node-assets',
      files: local.runtimeFiles.map(path => `packages/local-node/_build/js/release/build/${path}`)};
  },
  sdk: sdkRuntimePackage,
};
}


const preparedLinkManifest = '_build/prepack-linked-runtimes.json';
const digest = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

export function linkedRuntimeFile(owner: string) {
  return `_build/js/release/build/actql/actql/${owner}/${basename(owner)}.js`;
}

export function copyPreparedRuntimeLinks(source: string, producer: string, owners: readonly string[]) {
  const paths = [...new Set(owners.map(linkedRuntimeFile))];
  // A regular checkout without staged links continues through the compiler.
  if (paths.some(path => !lstatSync(join(source, path), {throwIfNoEntry: false})?.isFile())) return undefined;
  const files = Object.fromEntries(paths.map(path => {
    const bytes = readFileSync(join(source, path));
    const destination = join(producer, path);
    mkdirSync(dirname(destination), {recursive: true});
    writeFileSync(destination, bytes, {flag: 'wx'});
    return [path, digest(bytes)];
  }));
  const manifest = Buffer.from(JSON.stringify(files));
  writeFileSync(join(producer, preparedLinkManifest), manifest, {flag: 'wx'});
  return digest(manifest);
}

export function checkPreparedRuntimeLinks(root: string, owners: readonly string[], expected: string) {
  const manifest = readFileSync(join(root, preparedLinkManifest));
  if (digest(manifest) !== expected) throw new Error('ChangedPrepackRuntimeLinkManifest');
  const files = JSON.parse(manifest.toString('utf8')) as Record<string, string>;
  for (const owner of owners) {
    const path = linkedRuntimeFile(owner);
    if (!Object.hasOwn(files, path) || digest(readFileSync(join(root, path))) !== files[path]) {
      throw new Error(`ChangedPrepackRuntimeLink:${owner}`);
    }
  }
}
