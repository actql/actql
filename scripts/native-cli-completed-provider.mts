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
type AllocatorSelection = {required_defines: unknown; required_source_parameters: unknown};
type LocalStockFileControl = {source: unknown; recipe: Member; header: Member; selected: unknown;
  recipeSha256: unknown; permission: unknown; physicalAcquired: unknown};
type Receipt = {source: string; entry: string; target: string; plan_only: boolean; moon_build_exit: number;
  providers: number; core_modules: number; commands_completed: number; completed_c_steps: number;
  package_version?: string; executable: Member; generated_c: Member;
  allocator: AllocatorSelection & {recipe_sha256: unknown; patch_sha256: unknown; target: unknown; outputs: unknown};
  local_stock_file_control: LocalStockFileControl};
type CPlan = {steps: {original: string[]; selected: string[]; receipt: string}[]};
type CResult = {exit: unknown; original: string[]; selected: unknown; output: Member};
type SourceRecipe = {patch: {path: string}; target: unknown; required_defines: unknown;
  outputs: string[]; inputs: {root: string; path: string; output: string; bytes?: unknown; sha256?: unknown}[];
  source_targets: Record<string, AllocatorSelection & {binary_inputs: Record<string, unknown>}>};
type ProviderOptions = {packageVersion?: string; platform?: string};

const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
// Match the pinned compiler driver's checkout-source/runtime spelling adjustment.
// Include order/options, outputs and all other arguments remain unchanged.
const canonicalCArguments = (arguments_: readonly string[], repository: string) => arguments_.map(value =>
  value.startsWith('-I./.toolchains/') ? `-I${resolve(repository, value.slice(2))}`
    : ((value.startsWith('./src/') && value.endsWith('.c')) || value.startsWith('./.toolchains/'))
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
  {packageVersion, platform = 'darwin-arm64'}: ProviderOptions = {}) {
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
    if (runtimeSources.length > 0 || originalSources.includes(receipt.generated_c.path)) {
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
  const paths = new Set();
  for (const input of inputs) {
    assert(isAbsolute(input.path) && !paths.has(input.path)); paths.add(input.path);
    await observedFile(input.path, input);
  }
  for (const path of [join(repository, 'toolchain.json'), join(repository, 'moon.mod'),
    join(repository, 'scripts/produce-native-remote-scoped-runtime.py'),
    join(repository, 'packages/python-local-runtime/native/pre-root/scoped-read-source.json'),
    join(moonHome, 'bin/moon'), join(moonHome, 'bin/moonc'), join(moonHome, 'installed.json'),
    join(moonHome, 'include/moonbit_runtime.h')]) {
    assert(paths.has(path), 'Completed provider is missing a required original input');
  }
  if (selectedVersion !== undefined) for (const path of ['scripts/release-version.mjs', 'scripts/python_release_cohort.py',
    'src/cmd/native_client/version_stub.c'])
    assert(paths.has(join(repository, path)), 'Completed versioned provider lacks its original version projection');
  const allocatorSource = join(repository, 'packages/python-local-runtime/native/pre-root');
  const recipe = await readFile(join(allocatorSource, 'scoped-read-source.json'));
  assert.equal(receipt.allocator.recipe_sha256, digest(recipe));
  const parsed = JSON.parse(recipe.toString('utf8')) as SourceRecipe;
  const originalRuntime = parsed.inputs
    .filter(input => input.root === 'moonbit' && /^lib\/runtime\/[^/]+\.c$/u.test(input.path))
    .map(input => join(moonHome, input.path));
  assert(originalRuntime.length > 0 && originalRuntime.every(path => paths.has(path)),
    'Completed Local CLI is missing original runtime inputs');
  assert.deepEqual(compiledRuntime.sort(), originalRuntime.sort(),
    'Completed Local CLI must compile every pinned MoonBit runtime source exactly once');
  // The patch and provider sources are repository files of the same source;
  // compare the receipt with the actual patch, not with a committed digest.
  assert(typeof parsed.patch.path === 'string' && /^[A-Za-z0-9][A-Za-z0-9._-]*$/u.test(parsed.patch.path));
  assert.equal(receipt.allocator.patch_sha256, digest(await readFile(join(allocatorSource, parsed.patch.path))));
  const staged = receipt.allocator.outputs as Record<string, unknown>;
  assert(staged && typeof staged === 'object' && Array.isArray(parsed.outputs));
  assert.deepEqual(Object.keys(staged).sort(), [...parsed.outputs].sort());
  // Toolchain binaries are staged unpatched and keep their pinned identity.
  const toolchainBinaries = (pins: Record<string, unknown>) => {
    const replaced = new Set();
    for (const input of parsed.inputs) if (input.root === 'moonbit' && Object.hasOwn(pins, input.path)) {
      assert.deepEqual(staged[input.output], pins[input.path]); replaced.add(input.path);
    }
    assert.deepEqual([...replaced].sort(), Object.keys(pins).sort());
  };
  if (target === 'darwin-arm64') {
    assert.equal(receipt.allocator.target, parsed.target);
    assert.deepEqual(receipt.allocator.required_defines, parsed.required_defines);
    toolchainBinaries(Object.fromEntries(parsed.inputs
      .filter(input => input.root === 'moonbit' && input.path.startsWith('lib/') && !input.path.startsWith('lib/runtime/'))
      .map(input => [input.path, {bytes: input.bytes, sha256: input.sha256}])));
  } else {
    const triple = 'x86_64-unknown-linux-gnu', selected = parsed.source_targets[triple];
    assert.equal(receipt.allocator.target, triple);
    assert.deepEqual(receipt.allocator.required_defines, selected.required_defines);
    assert.deepEqual(receipt.allocator.required_source_parameters, selected.required_source_parameters);
    toolchainBinaries(selected.binary_inputs);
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
  const build = join(provider, 'emission/native/release/build/cmd/native_client');
  const binary = join(build, 'native_client.exe'), generatedC = join(build, 'native_client.c');
  await observedFile(binary, receipt.executable, 64 * 1024 * 1024);
  await observedFile(generatedC, receipt.generated_c);
  const generation = await jsonMember<[string, ...string[]]>(join(provider, 'moon-build-command.json'), 65536);
  assert.deepEqual(generation, [join(moonHome, 'bin/moon'), 'build', '--target', 'native', '--release',
    '--target-dir', join(provider, 'emission'), '-j', '1', 'src/cmd/native_client', '--verbose']);
  return {receipt, binary, generatedC, generation};
}
