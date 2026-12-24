import assert from 'node:assert/strict';
import {test} from 'node:test';
import {createHash} from 'node:crypto';
import {mkdtemp, mkdir, readFile, rm, symlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {admitCompletedNativeLocalProvider} from './native-cli-completed-provider.mjs';

import type {BinaryLike} from 'node:crypto';
import type {TestContext} from 'node:test';

type ProviderReceipt = Awaited<ReturnType<typeof admitCompletedNativeLocalProvider>>['receipt'];
type FixtureReceipt = Omit<ProviderReceipt, 'local_stock_file_control'> & {
  local_stock_file_control?: Omit<ProviderReceipt['local_stock_file_control'], 'selected'> &
    {selected: {kind: string; target: string; stockFileControlBytes: number}};
};

const sha = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const source = 'a'.repeat(40);

async function fixture(t: TestContext, inCheckoutToolchain = false, platform = 'darwin-arm64') {
  const root = await mkdtemp(join(tmpdir(), 'actql-completed-provider-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const repository = join(root, 'source'), moon = inCheckoutToolchain
    ? join(repository, '.toolchains/moonbit-pinned') : join(root, 'moon'), artifact = join(root, 'artifact');
  const provider = join(artifact, 'native-producer');
  await mkdir(provider, {recursive: true});
  const json = async (path: string, value: unknown) => {
    await mkdir(dirname(path), {recursive: true});
    await writeFile(path, JSON.stringify(value));
  };
  const original = async (path: string, text: string) => {
    await mkdir(dirname(path), {recursive: true});
    const bytes = Buffer.from(text); await writeFile(path, bytes);
    return {path, bytes: bytes.length, sha256: sha(bytes)};
  };
  // Synthetic build metadata only. No compiler, binary, Host or component is
  // executed, and this fixture cannot establish ordinary package qualification.
  const target = platform === 'darwin-arm64' ? platform : 'linux-x64';
  const receiptIdentity = ({bytes, sha256}: {bytes: number; sha256: string}) => ({bytes, sha256});
  const runtimeSource = await original(join(moon, 'lib/runtime/utf.c'), 'synthetic-runtime-C');
  const runtimeHeader = await original(join(moon, 'include/moonbit_runtime.h'), 'synthetic-runtime-header');
  const runtimeLibrary = await original(join(moon, 'lib/libmoonbitrun.o'), 'synthetic-runtime-library');
  const backtrace = await original(join(moon, 'lib/libbacktrace.a'), 'synthetic-backtrace-library');
  const binaries = {'lib/libmoonbitrun.o': receiptIdentity(runtimeLibrary),
    'lib/libbacktrace.a': receiptIdentity(backtrace)};
  const recipe = {
    inputs: {'lib/runtime/utf.c': receiptIdentity(runtimeSource),
      'include/moonbit_runtime.h': receiptIdentity(runtimeHeader)},
    targets: {[target]: binaries},
  };
  const recipePath = join(repository, 'scripts/native-command-runtime.json');
  const inputs = [];
  for (const path of [join(repository, 'toolchain.json'), join(repository, 'moon.mod'), join(repository, 'moon.work'),
    join(repository, 'scripts/produce-native-remote-scoped-runtime.py'),
    join(repository, 'src/platform_native/host_bootstrap/read_lifetime.h'),
    join(moon, 'bin/moon'), join(moon, 'bin/moonc'), join(moon, 'installed.json')]) {
    inputs.push(await original(path, 'synthetic-not-executable\n'));
  }
  inputs.push(await original(recipePath, JSON.stringify(recipe)));
  const contents = 'synthetic-component-header:owned_capacity.h';
  inputs.push(await original(join(repository, 'src/platform_native/host_bootstrap/owned_capacity.h'), contents),
    await original(join(provider, 'component-include', 'owned_capacity.h'), contents));
  inputs.push(runtimeSource, runtimeHeader, runtimeLibrary, backtrace);
  const build = join(provider, 'emission/native/release/build/actql/actql/cmd/native_client');
  const binary = await original(join(build, 'native_client.exe'), 'synthetic-not-a-binary');
  const generated = await original(join(build, 'native_client.c'), 'synthetic-generated-C');
  const runtimeObject = await original(join(build, 'runtime-utf.o'), 'synthetic-runtime-object');
  const command = ['selected-clang', '-o', binary.path, generated.path];
  const step = {original: command.slice(1), selected: command, receipt: join(provider, 'cc-0.json')};
  const runtimeArguments = ['-I' + join(moon, 'include'), '-o', runtimeObject.path, '-c', runtimeSource.path];
  const runtimeStep = {original: runtimeArguments, selected: ['selected-clang', ...runtimeArguments],
    receipt: join(provider, 'cc-runtime.json')};
  const receipt: FixtureReceipt = {source, entry: 'src/cmd/native_client', target,
    plan_only: false, moon_build_exit: 0, providers: 1, core_modules: 1,
    commands_completed: 2, completed_c_steps: 2, executable: binary, generated_c: generated,
    compiler_backend: 'pinned ordinary C (MOONBIT_NEW_NATIVE=0)',
    stock_runtime: {target, recipe_sha256: sha(Buffer.from(JSON.stringify(recipe))),
      inputs: {...recipe.inputs, ...binaries}}};
  if (platform === 'linux-x64-gnu') {
    const control = {kind: 'private-native-client-stock-file-control', target: 'linux-x64', stockFileControlBytes: 4096};
    const controlRecipe = await original(join(repository, 'src/cmd/native_client/stock_file_control.linux-x64.json'), JSON.stringify(control));
    const controlHeader = await original(join(provider, 'local-stock-file-control.h'),
      '/* Local command fixed File records; not arena capacity. */\n#define ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES 4096\n');
    inputs.push(controlRecipe, controlHeader);
    receipt.local_stock_file_control = {source, recipe: controlRecipe, header: controlHeader,
      selected: control, recipeSha256: controlRecipe.sha256, permission: false, physicalAcquired: false};
  }
  const generation = [join(moon, 'bin/moon'), 'build', '--target', 'native', '--release',
    '--target-dir', join(provider, 'emission'), '-j', '1', 'src/cmd/native_client', '--verbose'];
  await json(join(provider, 'build.json'), receipt);
  await json(join(provider, 'commands.json'), [command, runtimeStep.selected]);
  await json(join(provider, 'cc-plan.json'), {steps: [step, runtimeStep]});
  await json(step.receipt, {...step, exit: 0, output: binary});
  await json(runtimeStep.receipt, {...runtimeStep, exit: 0, output: runtimeObject});
  await json(join(provider, 'inputs.json'), inputs);
  await json(join(provider, 'moon-build-command.json'), generation);
  return {root, repository, moon, artifact, provider, receipt, generated, binary, inputs, step, runtimeStep, runtimeObject, generation, json,
    admit: () => admitCompletedNativeLocalProvider(artifact, source, repository, moon, {platform})};
}

test('completed Linux Local provider retains its exact stock runtime and finite File record inputs', async t => {
  const f = await fixture(t, false, 'linux-x64-gnu');
  assert.equal((await f.admit()).receipt.target, 'linux-x64');
  await assert.rejects(admitCompletedNativeLocalProvider(f.artifact, source, f.repository, f.moon), /target differs/u);
  for (const change of [
    (value: FixtureReceipt) => {value.target = 'darwin-arm64';},
    (value: FixtureReceipt) => {value.stock_runtime.target = 'darwin-arm64';},
    (value: FixtureReceipt) => {value.stock_runtime.inputs['lib/libmoonbitrun.o'].sha256 = '0'.repeat(64);},
    (value: FixtureReceipt) => {delete value.stock_runtime.inputs['include/moonbit_runtime.h'];},
    (value: FixtureReceipt) => {value.local_stock_file_control!.selected.stockFileControlBytes = 8192;},
    (value: FixtureReceipt) => {value.local_stock_file_control!.source = 'b'.repeat(40);},
  ]) {
    const receipt = structuredClone(f.receipt); change(receipt);
    await f.json(join(f.provider, 'build.json'), receipt);
    await assert.rejects(f.admit());
  }
});

test('completed Local provider keeps exact source, bytes and actual generation without executing tools', async t => {
  const f = await fixture(t);
  const result = await f.admit();
  assert.deepEqual(result, {receipt: f.receipt, binary: f.binary.path,
    generation: f.generation});
  await assert.rejects(readFile(join(f.artifact, 'artifact.json')), {code: 'ENOENT'});
});

test('completed direct Local provider binds the actual object and has no generated C step', async t => {
  const f = await fixture(t, false, 'linux-x64-gnu');
  const direct = () => admitCompletedNativeLocalProvider(f.artifact, source, f.repository, f.moon,
    {platform: 'linux-x64-gnu', compilerBackend: 'moonc-object'});
  await rm(f.generated.path);
  const objectPath = join(dirname(f.binary.path), '__moonbit_link_core__/native_client.o');
  const bytes = Buffer.from('synthetic direct object');
  await mkdir(dirname(objectPath));
  await writeFile(objectPath, bytes);
  const object = {path: objectPath, bytes: bytes.length, sha256: sha(bytes)};
  const original = ['link-core', '-target', 'native', '-o', f.generated.path];
  const selected = [join(f.moon, 'bin/moonc'), 'link-core', '-target', 'x86_64-unknown-linux-gnu', '-o', object.path];
  const core = {original, selected, omitted_c: ['-c', f.generated.path, '-o', object.path],
    receipt: join(f.provider, 'moonc-link-core.json')};
  const link = ['selected-clang', '-o', f.binary.path, object.path];
  const final = {...f.step, original: link.slice(1), selected: link};
  await f.json(join(f.provider, 'commands.json'), [selected, link, f.runtimeStep.selected]);
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [final, f.runtimeStep], direct_core: core});
  await f.json(final.receipt, {...final, exit: 0, output: f.binary});
  await f.json(core.receipt, {...core, exit: 0, output: object});
  const receipt = {...f.receipt, generated_c: undefined, generated_object: object, commands_completed: 3,
    compiler_backend: 'pinned moonc object (x86_64-unknown-linux-gnu)'};
  await f.json(join(f.provider, 'build.json'), receipt);
  assert.equal((await direct()).receipt.generated_object?.sha256, object.sha256);
  await assert.rejects(f.admit(), /pinned ordinary C/u);
  await writeFile(objectPath, Buffer.alloc(object.bytes, 88));
  await assert.rejects(direct(), /Completed provider member changed/u);
});

test('completed versioned Local provider retains the actual original version C step and cannot relabel an old provider', async t => {
  const f = await fixture(t), version = '0.0.7-rc.1';
  const admit = () => admitCompletedNativeLocalProvider(f.artifact, source, f.repository, f.moon, {packageVersion: version});
  await assert.rejects(admit(), /another or no explicit package version/u);
  f.receipt.package_version = version;
  await f.json(join(f.provider, 'build.json'), f.receipt);
  await assert.rejects(admit());
  const object = {path: join(f.provider, 'emission/version.o'), bytes: 1, sha256: sha(Buffer.from('v'))};
  await writeFile(object.path, 'v');
  const original = ['-c', './src/cmd/native_client/version_stub.c', '-o', object.path];
  const selected = ['selected-clang', ...original, `-DACTQL_NATIVE_CLIENT_PACKAGE_VERSION=${JSON.stringify(version)}`];
  const step = {original, selected, receipt: join(f.provider, 'cc-version.json')};
  await f.json(step.receipt, {...step, exit: 0, output: object});
  const commands = [f.step.selected, f.runtimeStep.selected, selected];
  await f.json(join(f.provider, 'commands.json'), commands);
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [f.step, f.runtimeStep, step]});
  Object.assign(f.receipt, {commands_completed: 3, completed_c_steps: 3});
  await f.json(join(f.provider, 'build.json'), f.receipt);
  for (const name of ['scripts/release-version.mjs', 'scripts/python_release_cohort.py', 'src/cmd/native_client/version_stub.c']) {
    const path = join(f.repository, name); await mkdir(dirname(path), {recursive: true}); await writeFile(path, 'inert original version helper');
    f.inputs.push({path, bytes: 29, sha256: sha(Buffer.from('inert original version helper'))});
  }
  await f.json(join(f.provider, 'inputs.json'), f.inputs);
  assert.equal((await admit()).receipt.package_version, version);
  selected[selected.length - 1] = '-DACTQL_NATIVE_CLIENT_PACKAGE_VERSION="0.0.7"';
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [f.step, f.runtimeStep, {...step, selected}]});
  await assert.rejects(admit());
});

test('foreign, planned, incomplete and wrong-entry providers cannot become fresh artifacts', async t => {
  const f = await fixture(t);
  for (const delta of [{source: 'd'.repeat(40)}, {plan_only: true}, {moon_build_exit: 1},
    {entry: 'src/cmd/native_remote'}, {providers: 2}, {commands_completed: 0}, {completed_c_steps: 0}]) {
    await f.json(join(f.provider, 'build.json'), {...f.receipt, ...delta});
    await assert.rejects(f.admit());
  }
});

test('completed Local provider requires the original runtime sources and header search', async t => {
  const f = await fixture(t);
  const copied = join(f.provider, 'other-runtime-directory');
  for (const selected of [
    f.runtimeStep.selected.map(value => value.endsWith('/utf.c') ? join(copied, 'utf.c') : value),
    [...f.runtimeStep.selected, '-I' + copied],
  ]) {
    await f.json(join(f.provider, 'commands.json'), [f.step.selected, selected]);
    await f.json(join(f.provider, 'cc-plan.json'), {steps: [f.step, {...f.runtimeStep, selected}]});
    await assert.rejects(f.admit(), /original MoonBit (?:C sources|header search)/u);
  }
  await f.json(join(f.provider, 'commands.json'), [f.step.selected]);
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [f.step]});
  await f.json(join(f.provider, 'build.json'), {...f.receipt, commands_completed: 1, completed_c_steps: 1});
  await assert.rejects(f.admit(), /compile every pinned MoonBit runtime source exactly once/u);
});

test('completed Local provider accepts the compiler path to the pinned SQLite stub', async t => {
  const f = await fixture(t);
  const relative = './.mooncakes/mizchi/sqlite/stub.c';
  const sourcePath = join(f.repository, relative);
  const stub = Buffer.from('synthetic-pinned-SQLite-stub');
  await mkdir(dirname(sourcePath), {recursive: true});
  await writeFile(sourcePath, stub);
  await f.json(join(f.provider, 'inputs.json'), [...f.inputs,
    {path: sourcePath, bytes: stub.length, sha256: sha(stub)}]);
  const outputPath = join(dirname(f.binary.path), 'sqlite-stub.o');
  const output = Buffer.from('synthetic-SQLite-object');
  await writeFile(outputPath, output);
  const stubStep = {
    original: ['-o', outputPath, '-c', relative],
    selected: ['selected-clang', '-o', outputPath, '-c', sourcePath],
    receipt: join(f.provider, 'cc-sqlite.json'),
  };
  await f.json(join(f.provider, 'commands.json'), [f.step.selected, f.runtimeStep.selected, stubStep.selected]);
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [f.step, f.runtimeStep, stubStep]});
  await f.json(join(f.provider, 'build.json'), {...f.receipt, commands_completed: 3, completed_c_steps: 3});
  const result = {...stubStep, exit: 0, output: {path: outputPath, bytes: output.length, sha256: sha(output)}};
  await f.json(stubStep.receipt, {...result, original: stubStep.original.map(value => value === relative ? sourcePath : value)});
  assert.equal((await f.admit()).binary, f.binary.path);

  await f.json(stubStep.receipt, {...result, original: ['-o', outputPath, '-c', join(f.repository, 'other/stub.c')]});
  await assert.rejects(f.admit());
});

test('changed input, executable and generated C each refuse completion', async t => {
  const f = await fixture(t);
  for (const item of [f.inputs[0], f.binary, f.generated]) {
    const bytes = await readFile(item.path);
    await writeFile(item.path, Buffer.alloc(bytes.length, 88));
    await assert.rejects(f.admit());
    await writeFile(item.path, bytes);
  }
  assert.equal((await f.admit()).binary, f.binary.path);
});

test('missing or replaced compiler results never trigger a replacement compilation', async t => {
  const f = await fixture(t);
  const actual = {...f.step, exit: 1, output: f.binary};
  await f.json(f.step.receipt, actual);
  await assert.rejects(f.admit());
  await f.json(f.step.receipt, {...actual, exit: 0, selected: ['other-clang']});
  await assert.rejects(f.admit());
  await rm(f.step.receipt);
  await assert.rejects(f.admit(), {code: 'ENOENT'});
});

test('a replaced input symlink and a different stock runtime recipe refuse', async t => {
  const f = await fixture(t), item = f.inputs[0];
  await writeFile(item.path + '.copy', await readFile(item.path));
  await rm(item.path); await symlink(item.path + '.copy', item.path);
  await assert.rejects(f.admit());
  await rm(item.path); await writeFile(item.path, await readFile(item.path + '.copy'));
  await f.json(join(f.provider, 'build.json'), {...f.receipt,
    stock_runtime: {...f.receipt.stock_runtime, recipe_sha256: '0'.repeat(64)}});
  await assert.rejects(f.admit());
});

test('completion refuses an already assembled or partially staged artifact without removing it', async t => {
  const f = await fixture(t);
  const marker = join(f.artifact, 'artifact.json');
  await writeFile(marker, 'retained original');
  await assert.rejects(f.admit());
  assert.equal(await readFile(marker, 'utf8'), 'retained original');
});

test('actual Moon source spelling matches only the same original C input, never different flags or outputs', async t => {
  const f = await fixture(t);
  const planned = {...f.step, original: ['-o', f.binary.path, '-O2', './src/platform_native/sqlite/sqlite_stub.c']};
  const original = ['-o', f.binary.path, '-O2', join(f.repository, 'src/platform_native/sqlite/sqlite_stub.c')];
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [planned, f.runtimeStep]});
  const actual = {...planned, original, exit: 0, output: f.binary};
  await f.json(f.step.receipt, actual);
  assert.equal((await f.admit()).binary, f.binary.path);
  for (const changed of [
    ['-o', f.binary.path, '-O0', original[3]],
    ['-o', f.binary.path + '.other', '-O2', original[3]],
    ['-o', f.binary.path, '-O2', join(f.root, 'foreign/src/platform_native/sqlite/sqlite_stub.c')],
  ]) {
    await f.json(f.step.receipt, {...actual, original: changed});
    await assert.rejects(f.admit());
  }
});

test('in-checkout toolchain C spelling preserves the same completed original and exact compiler arguments', async t => {
  const f = await fixture(t, true);
  const relative = './.toolchains/moonbit-pinned/lib/runtime/utf.c';
  const original = f.runtimeStep.original;
  const planned = {...f.runtimeStep, original: [...original.slice(0, -1), relative]};
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [f.step, planned]});
  const actual = {...planned, original, exit: 0, output: f.runtimeObject};
  await f.json(f.runtimeStep.receipt, actual);
  assert.equal((await f.admit()).binary, f.binary.path);
  for (const changed of [
    [...original, '-O0'],
    original.map(value => value === f.runtimeObject.path ? value + '.other' : value),
    [...original.slice(0, -1), join(f.repository, '.toolchains/foreign/lib/runtime/utf.c')],
  ]) {
    await f.json(f.runtimeStep.receipt, {...actual, original: changed});
    await assert.rejects(f.admit());
  }
});

test('actual in-checkout include spelling keeps the same completed header directory and order', async t => {
  const f = await fixture(t, true);
  const planned = {...f.step, original: ['-I./.toolchains/moonbit-pinned/include', '-o', f.binary.path, '-O2']};
  const actual = {...planned, original: [`-I${join(f.moon, 'include')}`, '-o', f.binary.path, '-O2'],
    exit: 0, output: f.binary};
  await f.json(join(f.provider, 'cc-plan.json'), {steps: [planned, f.runtimeStep]});
  await f.json(f.step.receipt, actual);
  assert.equal((await f.admit()).binary, f.binary.path);
  for (const original of [
    [`-I${join(f.repository, '.toolchains/foreign/include')}`, ...actual.original.slice(1)],
    [...actual.original.slice(1), actual.original[0]],
  ]) {
    await f.json(f.step.receipt, {...actual, original});
    await assert.rejects(f.admit());
  }
});
