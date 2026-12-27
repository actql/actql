// The ordinary runtime builder and interface inventory read the same inputs.
import {createHash} from 'node:crypto';
import {lstatSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {sdkRuntimePackage} from './build-sdk-package.mjs';

export function runtimePackageInputs(root: string) {
return {
  get 'local-node'() {
    const local = localNodePackageInputs(root);
    return {sources: local.runtimePackages, script: 'build-local-node-assets',
      files: local.runtimeFiles.map(path => `packages/local-node/_build/js/release/build/${path}`)};
  },
  sdk: sdkRuntimePackage,
};
}


export const preparedLinkManifest = '_build/prepack-linked-runtimes.json';
const digest = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

export function linkedRuntimeFile(owner: string) {
  return `_build/js/release/build/actql/actql/${owner}/${basename(owner)}.js`;
}

export function copyPreparedRuntimeLinks(source: string, producer: string, owners: readonly string[]) {
  const paths = [...new Set(owners.map(linkedRuntimeFile))];
  // A regular checkout without staged links continues through the compiler.
  if (paths.some(path => !lstatSync(join(source, path), {throwIfNoEntry: false})?.isFile())) return undefined;
  return copyPreparedRuntimeFiles(source, producer, paths);
}

export function copyPreparedRuntimeFiles(source: string, producer: string, paths: Iterable<string>) {
  mkdirSync(join(producer, dirname(preparedLinkManifest)), {recursive: true});
  const files = Object.fromEntries(Array.from(paths, path => {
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
  const files = readPreparedRuntimeManifest(root, expected);
  for (const owner of owners) checkRuntimeFile(root, files, linkedRuntimeFile(owner), owner);
}

export function checkPreparedRuntimeFiles(root: string, paths: ReadonlySet<string>, expected: string) {
  const files = readPreparedRuntimeManifest(root, expected);
  if (Object.keys(files).length !== paths.size || [...paths].some(path => !Object.hasOwn(files, path))) {
    throw new Error('ChangedPrepackRuntimeFileInventory');
  }
  for (const path of paths) checkRuntimeFile(root, files, path, path);
}

function readPreparedRuntimeManifest(root: string, expected: string) {
  const manifest = readFileSync(join(root, preparedLinkManifest));
  if (digest(manifest) !== expected) throw new Error('ChangedPrepackRuntimeLinkManifest');
  return JSON.parse(manifest.toString('utf8')) as Record<string, string>;
}

function checkRuntimeFile(root: string, files: Record<string, string>, path: string, label: string) {
  const file = join(root, path);
  if (!Object.hasOwn(files, path) || !lstatSync(file, {throwIfNoEntry: false})?.isFile() ||
      digest(readFileSync(file)) !== files[path]) {
    throw new Error(`ChangedPrepackRuntimeLink:${label}`);
  }
}
