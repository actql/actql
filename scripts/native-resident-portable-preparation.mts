// Reuse generated software only inside the original Native job. Every consumer
// rechecks the actual source, tools, dependencies and outputs before import.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {existsSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';
import {originalDescriptor, verifyOriginal} from './native-preparation-originals.mjs';
import {runtimePackageInputs} from './runtime-package-inputs.mjs';
import {installationFiles} from './moonbit-installation.mjs';
import {verifyWorkspacePackageLinks} from './verify-local-source-runtime.mjs';
import {excludeGitlinks} from './gitlink-paths.mjs';
import {linkedMoonJsSource, stageCoreJsFixtures} from './build-sdk-package.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';

import type {SpawnSyncOptions} from 'node:child_process';

type FileIdentity = ReturnType<typeof originalDescriptor>;
type PortableFile = Omit<FileIdentity, 'sha256'> & {selectedPath: string; sha256?: string};
type PortableSelection = ReturnType<typeof selection>;
type PortableReceipt = {
  identity: ReturnType<typeof identity>; coreArtifact: string; inputs: PortableFile[]; artifacts: PortableFile[];
};
type PortableOptions = {
  env?: NodeJS.ProcessEnv; jobs?: number;
  execute?: (file: string, args: readonly string[], options: SpawnSyncOptions) => unknown;
};

// Effect computation uses the retained transfer owner on both Native platforms.
const names = ['coordinator-core', 'run-host-core', 'transfer-core'] as const;
const coreOwner = 'client_values_host_abi';
const sqliteOwner = 'platform_node/sqlite_scope';
const coreSources = [coreOwner, sqliteOwner] as const;
export const nativeResidentPortableCoreBuildArgs = ['build', '--target', 'js', '--release',
  ...coreSources.map(source => `src/${source}`), '--output-json'] as const;
const ownerArgs = ['scripts/build-runtime-packages.mjs', ...names];

function files(directory: string, excluded: ReadonlySet<string> = new Set()): string[] {
  return readdirSync(directory, {withFileTypes: true}).sort((a, b) => a.name.localeCompare(b.name))
    .flatMap(item => {
      if (excluded.has(item.name)) return [];
      const path = join(directory, item.name);
      return statSync(path).isDirectory() ? files(path, excluded) : [path];
    });
}
function selection(repository: string, env: NodeJS.ProcessEnv, jobs?: number) {
  assert(jobs === undefined || jobs === 1, 'Portable construction requires its one selected build slot');
  const buildJobs = jobs === undefined ? [] : ['-j', String(jobs)];
  const ownerJobs = jobs === undefined ? [] : ['--moon-jobs', String(jobs)];
  repository = verifyWorkspacePackageLinks(repository);
  const git = (args: readonly string[]) => execFileSync('git', args, {cwd: repository, encoding: 'utf8'}).trim();
  assert.equal(git(['status', '--porcelain']), '', 'Portable preparation requires unchanged clean source');
  const source = git(['rev-parse', 'HEAD']);
  const moonHome = realpathSync(env.MOON_HOME!);
  const paths = execFileSync('git', ['ls-files', '-z', '--', 'src', 'adapters', 'packages', 'scripts',
    'spec', 'vendor', 'toolchain.json', 'package.json', 'package-lock.json', 'moon.mod', 'moon.mod.json',
    'moon.work', 'moon.work.json', 'moon.lock', '.npmrc'],
  {cwd: repository, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024})
    .split('\0').filter(Boolean);
  const tracked = excludeGitlinks(repository, paths).flatMap(path => {
    path = join(repository, path);
    return statSync(path).isDirectory() ? files(path) : [path];
  });
  const inputs = [...tracked, process.execPath,
    ...installationFiles.map(path => join(moonHome, path)), join(moonHome, 'installed.json'),
    ...files(join(moonHome, 'lib/core'), new Set(['_build', '.git'])),
    ...files(join(moonHome, 'lib/core/_build/js/release/bundle'))
      .filter(path => /\.(?:mi|core)$/u.test(path)),
    ...files(join(repository, 'node_modules'), new Set(['@actql', '.cache']))];
  const packages = runtimePackageInputs(repository);
  const sources = [...new Set([...coreSources, ...names.flatMap(name => packages[name].sources)])];
  const packageArtifacts = names.flatMap(name => packages[name].files).map(path => join(repository, path));
  return {repository, source, moonHome, nodeVersion: process.version,
    environment: Object.fromEntries(Object.entries(env).filter(([key]) =>
      /^MOON_/u.test(key) || ['NODE_OPTIONS', 'NODE_PATH', 'CC', 'CXX'].includes(key)).sort()),
    commands: [[join(moonHome, 'bin/moon'), [...nativeResidentPortableCoreBuildArgs, ...buildJobs]],
      [process.execPath, [ownerArgs[0], ...ownerJobs, ...ownerArgs.slice(1)]]] as const,
    inputs: [...new Set(inputs)].sort(), packageArtifacts, sources};
}

function originalCoreArtifact(repository: string, path: string) {
  const artifact = resolve(repository, path);
  assert(artifact.startsWith(join(repository, '_build/js/release/build') + sep) &&
    artifact.endsWith(sep + join(coreOwner, coreOwner + '.js')) &&
    realpathSync(artifact) === artifact, 'Portable core artifact must belong to the selected checkout and package');
  return artifact;
}

function stagePortableCore(repository: string, output: string, sqlite: boolean) {
  const artifact = originalCoreArtifact(repository, linkedMoonJsSource(output, coreOwner));
  stageCoreJsFixtures(repository, artifact);
  if (sqlite) stageNodeRuntime(sqliteOwner, linkedMoonJsSource(output, sqliteOwner), repository);
  return artifact;
}

function artifacts(selected: PortableSelection, coreArtifact: string) {
  // All selected generated modules belong to the same MoonBit module.
  const moduleBuild = dirname(dirname(coreArtifact));
  const sqliteStage = join(selected.repository, '_build/js/release/build', sqliteOwner, 'sqlite_scope.js');
  return [...new Set([sqliteStage, ...selected.packageArtifacts, ...selected.sources.map(path =>
    path === coreOwner ? coreArtifact : join(moduleBuild, path, path.split('/').at(-1) + '.js'))])].sort();
}
function describe(paths: readonly string[]): PortableFile[] {
  return paths.map(path => {
    const original = realpathSync(path);
    return {selectedPath: path, ...(statSync(original).size === 0
      ? {path: original, bytes: 0} : originalDescriptor(original))};
  });
}
function verify(paths: readonly string[], records: readonly PortableFile[]) {
  assert.deepEqual(records.map(item => item.selectedPath), paths, 'Portable input inventory changed');
  for (const item of records) {
    assert.equal(realpathSync(item.selectedPath), item.path, 'Portable input target changed');
    if (item.bytes === 0) assert.equal(statSync(item.path).size, 0, 'Empty input changed');
    else verifyOriginal(item as PortableFile & FileIdentity);
  }
}
function identity(selected: PortableSelection) {
  const {inputs, packageArtifacts, sources, ...value} = selected;
  return value;
}

function verifySelectedPreparation(selected: PortableSelection, receiptPath: string) {
  const receipt = JSON.parse(readFileSync(receiptPath, 'utf8')) as PortableReceipt;
  assert.deepEqual(receipt.identity, identity(selected), 'Foreign portable preparation');
  verify(selected.inputs, receipt.inputs);
  const coreArtifact = originalCoreArtifact(selected.repository, receipt.coreArtifact);
  verify(artifacts(selected, coreArtifact), receipt.artifacts);
  return coreArtifact;
}

function verifiedPortableCore(repository: string, receiptPath: string, env: NodeJS.ProcessEnv) {
  const mode = env.ACTQL_TEST_NATIVE_PORTABLE_PREPARATION_JOBS;
  assert(mode === undefined || mode === '1', 'Invalid portable preparation construction mode');
  return verifySelectedPreparation(selection(repository, env, mode === undefined ? undefined : 1), receiptPath);
}

export function verifyNativeResidentPortablePreparation(repository: string, receiptPath: string,
  {env = process.env}: Pick<PortableOptions, 'env'> = {}) {
  verifiedPortableCore(repository, receiptPath, env);
}

// Reuse the original immutable same-job module before importing its URL. A
// refusal keeps the original error; only an absent preparation builds locally.
export function prepareNativeResidentPortableCore(repository: string, {
  env = process.env, preparation = env.ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION,
  prepare, sqlite = false,
}: {env?: NodeJS.ProcessEnv; preparation?: string | null; prepare?: () => string; sqlite?: boolean} = {}) {
  repository = realpathSync(repository);
  if (preparation !== undefined && preparation !== null) {
    assert(typeof preparation === 'string' && preparation.length > 0);
    return verifiedPortableCore(repository, preparation, env);
  }
  assert(typeof prepare === 'function');
  return stagePortableCore(repository, prepare(), sqlite);
}

export function prepareNativeResidentPortableRuntime(repository: string, receiptPath: string,
  {env = process.env, execute = execFileSync, jobs}: PortableOptions = {}) {
  const selected = selection(repository, env, jobs);
  if (existsSync(receiptPath)) {
    verifySelectedPreparation(selected, receiptPath);
    return;
  }
  const inputs = describe(selected.inputs);
  const [[coreCommand, coreArgs], [ownerCommand, ownerBuildArgs]] = selected.commands;
  const output = execute(coreCommand, coreArgs, {cwd: selected.repository, env,
    encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']});
  assert(typeof output === 'string');
  const coreArtifact = stagePortableCore(selected.repository, output, true);
  execute(ownerCommand, ownerBuildArgs, {cwd: selected.repository, env, stdio: 'inherit'});
  const after = selection(repository, env, jobs);
  assert.deepEqual(after, selected, 'Portable build inputs changed during preparation');
  verify(selected.inputs, inputs);
  writeFileSync(receiptPath, JSON.stringify({identity: identity(selected), coreArtifact, inputs,
    artifacts: describe(artifacts(selected, coreArtifact))}) + '\n', {flag: 'wx', mode: 0o600});
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  assert.equal(process.argv.length, 4);
  assert.equal(process.argv[2], 'verify');
  verifyNativeResidentPortablePreparation(fileURLToPath(new URL('../', import.meta.url)), process.argv[3]);
}
