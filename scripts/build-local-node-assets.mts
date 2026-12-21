import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {buildSync, transformSync} from 'esbuild';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {adaptSharedHostRuntime} from '../adapters/workers/moon-runtime.mjs';

import type {ExternalLocalNodePackageInputs} from './local-node-package-inputs.mjs';
type LocalInputs = ReturnType<typeof localNodePackageInputs> & Partial<ExternalLocalNodePackageInputs>;
type BuildOptions = {root?: string; inputs?: LocalInputs; destination?: string;
  compiledDirectory?: string; check?: boolean};

const repository = fileURLToPath(new URL('../', import.meta.url));

function linkComposedSourceProfiles(source: string, inputs: ExternalLocalNodePackageInputs['buildInputs']) {
  const slot = '/* actql: packaged Source profiles */ return builtin;';
  const offset = source.indexOf(slot);
  if (offset === -1 || source.indexOf(slot, offset + slot.length) !== -1) {
    throw new Error('InvalidComposedSourceProfileLink');
  }
  const cases = inputs.hostEntries.flatMap(({source: role, registration}) => role === undefined ? []
    : [`case ${JSON.stringify(role.profileVersion)}: return ${JSON.stringify(registration)};`]);
  const selector = `switch (version) { ${cases.join(' ')} default: return ""; }`;
  return source.slice(0, offset) + selector + source.slice(offset + slot.length);
}

export function buildLocalNodeAssets({root = repository, inputs = localNodePackageInputs(root),
  destination = join(root, 'packages/local-node'), compiledDirectory, check = false}: BuildOptions = {}) {
  const external = inputs.buildInputs;
  const files = external === undefined ? inputs.runtimeFiles.map(name => ({name,
    source: join(root, '_build/js/release/build/actql/actql', name)})) : inputs.runtimeInputs!.map(entry => ({
    name: entry.file, source: join(compiledDirectory!, 'js/release/build', entry.compiledFile)}))
    .filter(entry => inputs.runtimeFiles.includes(entry.name));
  const packageRoot = join(destination, '_build/js/release/build');
  if (external !== undefined) {
    for (const {name, source} of files) {
      external.outputPath(relative(external.host.root, source));
      external.outputPath(relative(external.host.root, join(packageRoot, name)));
    }
  }
  for (const {name, source} of files) {
    // Keep the shared ABI within the startup image bound without changing
    // diagnostic names or the exported ABI keys.
    const built = name === 'client_values_host_abi/client_values_host_abi.js'
      ? Buffer.from(transformSync(adaptSharedHostRuntime(external === undefined
        ? readFileSync(source, 'utf8')
        : linkComposedSourceProfiles(readFileSync(source, 'utf8'), external)), {
        loader: 'js', format: 'esm', target: 'node22', minifyWhitespace: true,
        minifyIdentifiers: true, keepNames: true, legalComments: 'inline',
      }).code)
      : buildSync({entryPoints: [source],
        bundle: true, minify: true, write: false, format: 'esm',
        platform: 'node', target: 'node22'}).outputFiles[0].contents;
    const destination = join(packageRoot, name);
    if (check) {
      if (!readFileSync(destination).equals(built)) {
        throw new Error(`StaleLocalNodeAsset:${name}`);
      }
    } else {
      mkdirSync(join(destination, '..'), {recursive: true});
      writeFileSync(destination, built);
    }
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  buildLocalNodeAssets({check: process.argv.includes('--check')});
}
