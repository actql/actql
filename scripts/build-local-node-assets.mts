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

// Let V8 include the outer factory in Node's normal module code cache.
// Each call still creates independent state with the caller's physical seed.
function eager(source: string) {
  const start = 'export function instantiate(';
  if (!source.includes(start) || !source.endsWith('}\n')) throw new Error('UnexpectedSharedHostFactory');
  return source.trimEnd().replace(start, 'export const instantiate = (function(') + ');\n';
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
    // Minify the shared Host to fit the startup image bound while preserving
    // its exported ABI keys.
    const built = name === 'client_values_host_abi/client_values_host_abi.js'
      ? Buffer.from(transformSync(eager(adaptSharedHostRuntime(readFileSync(source, 'utf8'))), {
        loader: 'js', format: 'esm', target: 'node22', minifyWhitespace: true,
        minifyIdentifiers: true, legalComments: 'inline',
      }).code)
      : buildSync({entryPoints: [source],
        bundle: true, minify: true, write: false, format: 'esm',
        platform: 'node', target: 'node22'}).outputFiles[0].contents;
    if (name === 'client_values_host_abi/client_values_host_abi.js' &&
        !/;export\{([\w$]+) as instantiate\};\s*$/.test(Buffer.from(built).toString('utf8'))) {
      throw new Error('UnexpectedSharedHostExport');
    }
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
