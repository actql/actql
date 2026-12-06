// Reuse generated software only inside the original Native job. Every consumer
// rechecks the actual source, tools, dependencies and outputs before import.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {existsSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {originalDescriptor, verifyOriginal} from './native-preparation-originals.mjs';
import {runtimePackageInputs} from './runtime-package-inputs.mjs';
import {installationFiles} from './moonbit-installation.mjs';
import {verifyWorkspacePackageLinks} from './verify-local-source-runtime.mjs';
import {excludeGitlinks} from './gitlink-paths.mjs';

import type {SpawnSyncOptions} from 'node:child_process';

type FileIdentity = ReturnType<typeof originalDescriptor>;
type PortableFile = Omit<FileIdentity, 'sha256'> & {selectedPath: string; sha256?: string};
type PortableSelection = ReturnType<typeof selection>;
type PortableReceipt = {
  identity: ReturnType<typeof identity>; inputs: PortableFile[]; artifacts: PortableFile[];
};
type PortableOptions = {
  env?: NodeJS.ProcessEnv; jobs?: number;
  execute?: (file: string, args: readonly string[], options: SpawnSyncOptions) => unknown;
};

// Effect computation uses the retained transfer owner on both Native platforms.
const names = ['coordinator-core', 'run-host-core', 'transfer-core'] as const;
const coreSources = ['connectors_builtin_node', 'platform_node/sqlite_scope'] as const;
export const nativeResidentPortableCoreBuildArgs = ['build', '--target', 'js', '--release',
  ...coreSources.map(source => `src/${source}`)] as const;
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
  const sources = [...coreSources, ...new Set(names.flatMap(name => packages[name].sources))];
  const artifacts = [...names.flatMap(name => packages[name].files).map(path => join(repository, path)),
    ...sources.map(path => join(repository, '_build/js/release/build', path, path.split('/').at(-1) + '.js'))];
  return {repository, source, moonHome, nodeVersion: process.version,
    environment: Object.fromEntries(Object.entries(env).filter(([key]) =>
      /^MOON_/u.test(key) || ['NODE_OPTIONS', 'NODE_PATH', 'CC', 'CXX'].includes(key)).sort()),
    commands: [[join(moonHome, 'bin/moon'), [...nativeResidentPortableCoreBuildArgs, ...buildJobs]],
      [process.execPath, [ownerArgs[0], ...ownerJobs, ...ownerArgs.slice(1)]]] as [string, string[]][],
    inputs: [...new Set(inputs)].sort(), artifacts: [...new Set(artifacts)].sort()};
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
  const {inputs, artifacts, ...value} = selected;
  return value;
}

function verifySelectedPreparation(selected: PortableSelection, receiptPath: string) {
  const receipt = JSON.parse(readFileSync(receiptPath, 'utf8')) as PortableReceipt;
  assert.deepEqual(receipt.identity, identity(selected), 'Foreign portable preparation');
  verify(selected.inputs, receipt.inputs);
  verify(selected.artifacts, receipt.artifacts);
}

export function verifyNativeResidentPortablePreparation(repository: string, receiptPath: string,
  {env = process.env}: Pick<PortableOptions, 'env'> = {}) {
  const mode = env.ACTQL_TEST_NATIVE_PORTABLE_PREPARATION_JOBS;
  assert(mode === undefined || mode === '1', 'Invalid portable preparation construction mode');
  verifySelectedPreparation(selection(repository, env, mode === undefined ? undefined : 1), receiptPath);
}

// Reuse the original immutable same-job module before importing its URL. A
// refusal keeps the original error; only an absent preparation builds locally.
export function prepareNativeResidentPortableCore(repository: string, {
  env = process.env, preparation = env.ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION,
  prepare,
}: {env?: NodeJS.ProcessEnv; preparation?: string | null; prepare?: () => unknown} = {}) {
  repository = realpathSync(repository);
  if (preparation !== undefined && preparation !== null) {
    assert(typeof preparation === 'string' && preparation.length > 0);
    verifyNativeResidentPortablePreparation(repository, preparation, {env});
  } else {
    assert.equal(typeof prepare, 'function');
    prepare!();
  }
  return join(repository, '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
}

export function prepareNativeResidentPortableRuntime(repository: string, receiptPath: string,
  {env = process.env, execute = execFileSync, jobs}: PortableOptions = {}) {
  const selected = selection(repository, env, jobs);
  if (existsSync(receiptPath)) {
    verifySelectedPreparation(selected, receiptPath);
    return;
  }
  const inputs = describe(selected.inputs);
  for (const [command, args] of selected.commands) {
    execute(command, args, {cwd: selected.repository, env, stdio: 'inherit'});
  }
  const after = selection(repository, env, jobs);
  assert.deepEqual(after, selected, 'Portable build inputs changed during preparation');
  verify(selected.inputs, inputs);
  writeFileSync(receiptPath, JSON.stringify({identity: identity(selected), inputs,
    artifacts: describe(selected.artifacts)}) + '\n', {flag: 'wx', mode: 0o600});
  verifySelectedPreparation(selection(repository, env, jobs), receiptPath);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  assert.equal(process.argv.length, 4);
  assert.equal(process.argv[2], 'verify');
  verifyNativeResidentPortablePreparation(fileURLToPath(new URL('../', import.meta.url)), process.argv[3]);
}
