// Share the distribution runtime without distributing compiler state or TypeScript emit.
import {execFileSync} from 'node:child_process';
import {copyFileSync, mkdirSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {productionRuntimeModules} from '../adapters/workers/moon-runtime.mjs';
import {runtimePackageInputs} from './runtime-package-inputs.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const packages = ['local-node', 'run-host-core', 'sdk'] as const;

function linkedFile(owner: string) {
  return `_build/js/release/build/actql/actql/${owner}/${basename(owner)}.js`;
}

function distributionInputs() {
  const inventory = runtimePackageInputs(repository);
  const inputs = packages.map(name => inventory[name]);
  const files = new Set([
    ...inputs.flatMap(input => input.files),
    ...inputs.flatMap(input => input.sources.map(linkedFile)),
    ...productionRuntimeModules.map(([name]) => `_build/workers/modules/${name}.mjs`),
    '_build/workers/finite-runtime.mjs',
    '_build/workers/finite-runtime.metafile.json',
  ]);
  return {files, localOwners: inputs[0].sources};
}

function copy(path: string, from: string, to: string) {
  const destination = join(to, path);
  mkdirSync(dirname(destination), {recursive: true});
  copyFileSync(join(from, path), destination);
}

function prepare(directory: string) {
  execFileSync(process.execPath, ['scripts/build-runtime-packages.mjs', ...packages],
    {cwd: repository, stdio: 'inherit'});
  for (const path of distributionInputs().files) copy(path, repository, directory);
}

function restore(directory: string) {
  const {files, localOwners} = distributionInputs();
  for (const path of files) copy(path, directory, repository);
  for (const owner of localOwners) {
    stageNodeRuntime(owner, linkedFile(owner), repository);
  }
}

const args = process.argv.slice(2);
const [action, destination] = args;
if (!destination || args.length !== 2 || (action !== 'prepare' && action !== 'restore')) {
  throw new Error('Usage: ci-distribution-runtime.mjs <prepare|restore> <directory>');
}
if (action === 'prepare') prepare(destination);
else restore(destination);
