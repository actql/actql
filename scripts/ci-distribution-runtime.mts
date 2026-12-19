// Share the pristine distribution runtime, without distributing compiler state
// or TypeScript emit. Each consumer gets writable copies in its own checkout.
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFileSync, lstatSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {productionRuntimeModules} from '../adapters/workers/moon-runtime.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {runtimePackageInputs} from './runtime-package-inputs.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const packages = ['local-node', 'run-host-core', 'sdk'] as const;
const receiptFile = 'distribution-runtime.json';

function linkedFile(owner: string) {
  return `_build/js/release/build/actql/actql/${owner}/${basename(owner)}.js`;
}

function build() {
  execFileSync(process.execPath, ['scripts/build-runtime-packages.mjs', ...packages],
    {cwd: repository, stdio: 'inherit'});
}

function currentRun() {
  const {GITHUB_RUN_ID: runId, GITHUB_SHA: sourceSha} = process.env;
  const {revision, clean} = checkoutState(repository);
  if (!runId || !/^[1-9][0-9]*$/u.test(runId) || sourceSha !== revision || !clean) {
    throw new Error('Distribution runtime requires a clean same-source CI checkout');
  }
  return {runId, sourceSha};
}

function runtimeFiles() {
  const inputs = runtimePackageInputs(repository);
  return [...new Set([
    ...packages.flatMap(name => inputs[name].files),
    ...packages.flatMap(name => inputs[name].sources.map(linkedFile)),
    ...productionRuntimeModules.map(([name]) => `_build/workers/modules/${name}.mjs`),
    '_build/workers/finite-runtime.mjs',
    '_build/workers/finite-runtime.metafile.json',
  ])].sort();
}

function digest(path: string) {
  if (!lstatSync(path).isFile()) throw new Error(`Invalid distribution runtime file: ${path}`);
  return createHash('sha256').update(readFileSync(path)).digest('hex');
}

function copy(path: string, from: string, to: string) {
  const destination = join(to, path);
  mkdirSync(dirname(destination), {recursive: true});
  copyFileSync(join(from, path), destination);
}

function prepare(directory: string) {
  const run = currentRun();
  build();
  const after = currentRun();
  if (run.sourceSha !== after.sourceSha) throw new Error('Distribution runtime source changed during preparation');
  mkdirSync(directory);
  const files = Object.fromEntries(runtimeFiles().map(path => {
    copy(path, repository, directory);
    return [path, digest(join(directory, path))];
  }));
  writeFileSync(join(directory, receiptFile), JSON.stringify({...run, files}) + '\n');
  console.log(`Prepared ${Object.keys(files).length} distribution runtime files for ${run.sourceSha}`);
}

function restore(directory: string) {
  const {runId, sourceSha} = currentRun();
  const receipt = JSON.parse(readFileSync(join(directory, receiptFile), 'utf8')) as {
    runId?: string; sourceSha?: string; files?: Record<string, string>;
  };
  // The exact artifact ID is supplied by the producer job. An unchanged
  // producer can supply that same ID when only failed consumers are rerun.
  if (receipt.runId !== runId || receipt.sourceSha !== sourceSha) {
    throw new Error('Distribution runtime belongs to a different run or source');
  }
  const files = runtimeFiles();
  if (!receipt.files || Object.keys(receipt.files).length !== files.length) {
    throw new Error('Unexpected distribution runtime file inventory');
  }
  for (const path of files) {
    if (receipt.files[path] !== digest(join(directory, path))) {
      throw new Error(`Distribution runtime file changed: ${path}`);
    }
  }
  for (const path of files) copy(path, directory, repository);
  for (const owner of runtimePackageInputs(repository)['local-node'].sources) {
    stageNodeRuntime(owner, linkedFile(owner), repository);
  }
  console.log(`Restored ${files.length} distribution runtime files for ${sourceSha}`);
}

const args = process.argv.slice(2);
const [action, destination] = args;
if (!destination || args.length !== 2 || (action !== 'prepare' && action !== 'restore')) {
  throw new Error('Usage: ci-distribution-runtime.mjs <prepare|restore> <directory>');
}
if (action === 'prepare') prepare(destination);
else restore(destination);
