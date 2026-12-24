// Complete the same Local artifact after its selected libraries have consumed
// the original completed provider. This reads build evidence; it never builds,
// executes a binary, changes a source identity or admits a runtime permission.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {lstat, open, readFile, readdir} from 'node:fs/promises';
import {isAbsolute, join, resolve} from 'node:path';
import {releaseVersion} from './release-version.mjs';

import type {BinaryLike} from 'node:crypto';

// Unchecked producer DATA. The same-source, file and command checks below
// establish the usable original rather than these structural views.
type Member = {path: string; bytes: number; sha256: string};
type Identity = Omit<Member, 'path'>;
type StockRuntime = {target: string; recipe_sha256: string; inputs: Record<string, Identity>};
type StockRuntimeRecipe = {inputs: Record<string, Identity>; targets: Record<string, Record<string, Identity>>};
type LocalStockFileControl = {source: unknown; recipe: Member; header: Member; selected: unknown;
  recipeSha256: unknown; permission: unknown; physicalAcquired: unknown};
type Receipt = {source: string; entry: string; target: string; plan_only: boolean; moon_build_exit: number;
  providers: number; core_modules: number; commands_completed: number; completed_c_steps: number;
  package_version?: string; executable: Member; compiler_backend: string;
  generated_c?: Member; generated_object?: Member;
  stock_runtime: StockRuntime;
  local_stock_file_control: LocalStockFileControl};
type CPlan = {steps: {original: string[]; selected: string[]; receipt: string}[];
  direct_core?: {original: string[]; selected: string[]; receipt: string; omitted_c: string[]}};
type CResult = {exit: unknown; original: string[]; selected: unknown; output: Member};
export const directNativeBackend = 'moonc-object';
export const directNativeTarget = 'x86_64-unknown-linux-gnu';
export const nativeCompilerBackend = (value: unknown = 'c') => {
  assert(value === 'c' || value === directNativeBackend, 'Unknown Native compiler backend');
  return value;
};
export const nativeExecutableMaximum = 64 * 1024 * 1024;

type ProviderOptions = {packageVersion?: string; platform?: string; compilerBackend?: string};

const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
// Match the pinned compiler driver's checkout-source/runtime spelling adjustment.
// Include order/options, outputs and all other arguments remain unchanged.
const canonicalCArguments = (arguments_: readonly string[], repository: string) => arguments_.map(value =>
  value.startsWith('-I./.toolchains/') ? `-I${resolve(repository, value.slice(2))}`
    : (value === './.mooncakes/mizchi/sqlite/stub.c' ||
      (value.startsWith('./src/') && value.endsWith('.c')) || value.startsWith('./.toolchains/'))
    ? resolve(repository, value) : value);

async function observedFile(path: string, expected: Member, maximum = 512 * 1024 * 1024) {
  assert.equal(expected.path, path);
  assert(Number.isSafeInteger(expected.bytes) && expected.bytes >= 0 && expected.bytes <= maximum);
  assert.match(expected.sha256, /^[a-f0-9]{64}$/u);
  const fd = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const before = await fd.stat();
    assert(before.isFile() && before.size === expected.bytes);
    const hash = createHash('sha256'), buffer = Buffer.alloc(1024 * 1024);
    let offset = 0;
    for (;;) {
      const {bytesRead} = await fd.read(buffer, 0, buffer.length, null);
      if (!bytesRead) break;
      offset += bytesRead;
      assert(offset <= expected.bytes);
      hash.update(buffer.subarray(0, bytesRead));
    }
    const after = await fd.stat(), named = await lstat(path);
    assert(offset === before.size && after.size === before.size &&
      after.dev === before.dev && after.ino === before.ino &&
      after.mtimeMs === before.mtimeMs && after.ctimeMs === before.ctimeMs);
    assert(named.isFile() && !named.isSymbolicLink() && named.dev === before.dev && named.ino === before.ino);
    assert.equal(hash.digest('hex'), expected.sha256, 'Completed provider member changed');
  } finally {await fd.close();}
}

async function jsonMember<T>(path: string, maximum: number): Promise<T> {
  const fd = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const before = await fd.stat();
    assert(before.isFile() && before.size > 0 && before.size <= maximum);
    const bytes = await fd.readFile(), after = await fd.stat(), named = await lstat(path);
    assert(bytes.length === before.size && after.size === before.size &&
      after.mtimeMs === before.mtimeMs && after.ctimeMs === before.ctimeMs);
    assert(named.isFile() && !named.isSymbolicLink() && named.dev === before.dev && named.ino === before.ino);
    return JSON.parse(bytes.toString('utf8')) as T;
  } finally {await fd.close();}
}

export async function admitCompletedNativeLocalProvider(destination: string, source: string, repository: string, moonHome: string,
  {packageVersion, platform = 'darwin-arm64', compilerBackend}: ProviderOptions = {}) {
  const direct = nativeCompilerBackend(compilerBackend) === directNativeBackend;
  const selectedVersion = packageVersion === undefined ? undefined : releaseVersion(packageVersion).version;
  assert(['darwin-arm64', 'linux-x64-gnu'].includes(platform), 'No selected Local provider platform');
  const target = platform === 'darwin-arm64' ? platform : 'linux-x64';
  assert.match(source, /^[a-f0-9]{40}$/u);
  destination = resolve(destination);
  const directory = await lstat(destination);
  assert(directory.isDirectory() && !directory.isSymbolicLink());
  // A completed artifact or partially assembled sidecar is not another fresh
  // finalization attempt. Preserve it for its own original failure handling.
  assert.deepEqual(await readdir(destination), ['native-producer']);
  const provider = join(destination, 'native-producer');
  const original = await lstat(provider);
  assert(original.isDirectory() && !original.isSymbolicLink());
  const receipt = await jsonMember<Receipt>(join(provider, 'build.json'), 65536);
  assert.equal(receipt.source, source, 'Completed provider must have the exact current source');
  assert.equal(receipt.entry, 'src/cmd/native_client');
  assert.equal(receipt.target, target, 'Completed provider target differs from the actual producer');
  assert.equal(receipt.plan_only, false);
  assert.equal(receipt.moon_build_exit, 0);
  assert.equal(receipt.providers, 1);
  assert.equal(receipt.compiler_backend, direct ? `pinned moonc object (${directNativeTarget})`
    : 'pinned ordinary C (MOONBIT_NEW_NATIVE=0)');
  assert(!direct || target === 'linux-x64');
  assert.equal(Object.hasOwn(receipt, 'generated_object'), direct);
  assert.equal(Object.hasOwn(receipt, 'generated_c'), !direct);
  assert.equal(receipt.core_modules, 1);
  const commands = await jsonMember<string[][]>(join(provider, 'commands.json'), 16 * 1024 * 1024);
  assert(Array.isArray(commands) && commands.length > 0 && commands.length <= 10000);
  assert(commands.every(command => Array.isArray(command) && command.every(part => typeof part === 'string')));
  const commandSignatures = new Set(commands.map(command => JSON.stringify(command)));
  assert.equal(receipt.commands_completed, commands.length);
  const plan = await jsonMember<CPlan>(join(provider, 'cc-plan.json'), 4 * 1024 * 1024);
  assert(Array.isArray(plan.steps) && plan.steps.length > 0 && plan.steps.length <= 256);
  assert.equal(receipt.completed_c_steps, plan.steps.length);
  if (selectedVersion !== undefined) {
    assert.equal(receipt.package_version, selectedVersion, 'Completed provider has another or no explicit package version');
    const steps = plan.steps.filter(step => step.original.some(value =>
      value.endsWith('src/cmd/native_client/version_stub.c')));
    assert.equal(steps.length, 1);
    assert.deepEqual(steps[0].selected.filter(value => value.startsWith('-DACTQL_NATIVE_CLIENT_PACKAGE_VERSION')),
      [`-DACTQL_NATIVE_CLIENT_PACKAGE_VERSION=${JSON.stringify(selectedVersion)}`]);
  }
  const executed = new Set();
  const compiledRuntime: string[] = [];
  const runtimeDirectory = join(moonHome, 'lib/runtime') + '/';
  for (const step of plan.steps) {
    assert(Array.isArray(step.selected) && commandSignatures.has(JSON.stringify(step.selected)));
    const originalArguments = canonicalCArguments(step.original, repository);
    const originalSources = originalArguments.filter(value => value.endsWith('.c'));
    const runtimeSources = originalSources.filter(value => value.startsWith(runtimeDirectory));
    if (runtimeSources.length > 0 || originalSources.includes(receipt.generated_c?.path ?? '')) {
      assert.deepEqual(step.selected.filter(value => value.endsWith('.c')), originalSources,
        'Completed Local CLI must compile the original MoonBit C sources');
      assert.deepEqual(step.selected.filter(value => value.startsWith('-I')),
        originalArguments.filter(value => value.startsWith('-I')),
        'Completed Local CLI must preserve the original MoonBit header search');
    }
    compiledRuntime.push(...runtimeSources);
    assert(isAbsolute(step.receipt) && resolve(step.receipt).startsWith(provider + '/'));
    assert(!executed.has(step.receipt)); executed.add(step.receipt);
    const actual = await jsonMember<CResult>(step.receipt, 1024 * 1024);
    assert.equal(actual.exit, 0);
    assert.deepEqual(canonicalCArguments(actual.original, repository), originalArguments);
    assert.deepEqual(actual.selected, step.selected);
    assert(actual.output && isAbsolute(actual.output.path));
    assert(resolve(actual.output.path).startsWith(join(provider, 'emission') + '/'));
    const output = step.selected.indexOf('-o');
    assert(output >= 0 && actual.output.path === step.selected[output + 1]);
    await observedFile(actual.output.path, actual.output);
  }
  const inputs = await jsonMember<Member[]>(join(provider, 'inputs.json'), 16 * 1024 * 1024);
  assert(Array.isArray(inputs) && inputs.length > 0 && inputs.length <= 20000);
  const paths = new Map<string, Member>();
  for (const input of inputs) {
    assert(isAbsolute(input.path) && !paths.has(input.path)); paths.set(input.path, input);
    await observedFile(input.path, input);
  }
  for (const path of [join(repository, 'toolchain.json'), join(repository, 'moon.mod'), join(repository, 'moon.work'),
    join(repository, 'scripts/produce-native-remote-scoped-runtime.py'),
    join(repository, 'scripts/native-command-runtime.json'),
    join(repository, 'src/platform_native/host_bootstrap/read_lifetime.h'),
    join(moonHome, 'bin/moon'), join(moonHome, 'bin/moonc'), join(moonHome, 'installed.json'),
    join(moonHome, 'include/moonbit_runtime.h')]) {
    assert(paths.has(path), 'Completed provider is missing a required original input');
  }
  if (selectedVersion !== undefined) for (const path of ['scripts/release-version.mjs', 'scripts/python_release_cohort.py',
    'src/cmd/native_client/version_stub.c'])
    assert(paths.has(join(repository, path)), 'Completed versioned provider lacks its original version projection');
  const recipe = await readFile(join(repository, 'scripts/native-command-runtime.json'));
  const parsed = JSON.parse(recipe.toString('utf8')) as StockRuntimeRecipe;
  const pins = {...parsed.inputs, ...parsed.targets[target]};
  assert.deepEqual(receipt.stock_runtime, {target, recipe_sha256: digest(recipe), inputs: pins});
  assert(Object.hasOwn(pins, 'lib/libmoonbitrun.o') && Object.hasOwn(pins, 'lib/libbacktrace.a'));
  for (const [relative, identity] of Object.entries(pins)) {
    const path = join(moonHome, relative);
    assert.deepEqual(paths.get(path), {path, ...identity}, 'Completed Local CLI is missing its pinned stock runtime input');
  }
  const originalRuntime = Object.keys(parsed.inputs).filter(path => /^lib\/runtime\/[^/]+\.c$/u.test(path))
    .map(path => join(moonHome, path));
  assert(originalRuntime.length > 0, 'Completed Local CLI is missing original runtime sources');
  assert.deepEqual(compiledRuntime.sort(), originalRuntime.sort(),
    'Completed Local CLI must compile every pinned MoonBit runtime source exactly once');
  const input = paths.get(join(repository, 'src/platform_native/host_bootstrap/owned_capacity.h'));
  const path = join(provider, 'component-include', 'owned_capacity.h');
  assert(input, 'Completed Local CLI is missing its original component header');
  assert.deepEqual(paths.get(path), {...input, path}, 'Completed Local CLI component header differs from its original');
  if (target === 'linux-x64') {
    const control = receipt.local_stock_file_control;
    assert.equal(control.source, source);
    assert.equal(control.recipe.path, join(repository, 'src/cmd/native_client/stock_file_control.linux-x64.json'));
    assert.equal(control.header.path, join(provider, 'local-stock-file-control.h'));
    assert(paths.has(control.recipe.path) && paths.has(control.header.path),
      'Completed Linux Local provider lacks its original stock-File control inputs');
    await observedFile(control.recipe.path, control.recipe);
    await observedFile(control.header.path, control.header);
    assert.deepEqual(control.selected, {kind: 'private-native-client-stock-file-control',
      target, stockFileControlBytes: 4096});
    assert.deepEqual(JSON.parse(await readFile(control.recipe.path, 'utf8')), control.selected);
    assert.equal(await readFile(control.header.path, 'utf8'),
      '/* Local command fixed File records; not arena capacity. */\n' +
      '#define ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES 4096\n');
    assert.equal(control.recipeSha256, control.recipe.sha256);
    assert.equal(control.permission, false);
    assert.equal(control.physicalAcquired, false);
  }
  const build = join(provider, 'emission/native/release/build/actql/actql/cmd/native_client');
  const binary = join(build, 'native_client.exe'), generatedC = join(build, 'native_client.c');
  await observedFile(binary, receipt.executable, nativeExecutableMaximum);
  if (direct) {
    const object = join(build, '__moonbit_link_core__/native_client.o');
    const step = plan.direct_core;
    assert(step && step.receipt === join(provider, 'moonc-link-core.json'));
    assert.deepEqual(step.selected.slice(0, 2), [join(moonHome, 'bin/moonc'), 'link-core']);
    assert.equal(step.selected[step.selected.indexOf('-target') + 1], directNativeTarget);
    assert.equal(step.selected[step.selected.indexOf('-o') + 1], object);
    assert(commandSignatures.has(JSON.stringify(step.selected)));
    assert.equal(commands.filter(command => command[1] === 'link-core').length, 1);
    assert(!commands.some(command => command.includes(generatedC)));
    assert(plan.steps.some(item => item.selected.includes(object) && item.selected.includes(binary) &&
      !item.selected.includes('-c')));
    const link = await jsonMember<CResult>(step.receipt, 4 * 1024 * 1024);
    assert.equal(link.exit, 0);
    assert.deepEqual(link.selected, step.selected);
    assert.deepEqual(link.output, receipt.generated_object);
    await observedFile(object, link.output);
  } else {
    assert.equal(plan.direct_core, undefined);
    await observedFile(generatedC, receipt.generated_c!);
  }
  const generation = await jsonMember<[string, ...string[]]>(join(provider, 'moon-build-command.json'), 65536);
  assert.deepEqual(generation, [join(moonHome, 'bin/moon'), 'build', '--target', 'native', '--release',
    '--target-dir', join(provider, 'emission'), '-j', '1', 'src/cmd/native_client', '--verbose']);
  return {receipt, binary, generation};
}
