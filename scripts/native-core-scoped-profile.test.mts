import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {nativeCoreScopedCArguments, nativeCoreScopedInputs,
  prepareNativeCoreScopedProfile, nativeCoreComponentProviderOwner,
  parseNativeCoreComponentProviderExports, type ScopedCPlan, type ScopedProfileOptions} from './native-core-scoped-profile.mjs';

type ScopedExecute = NonNullable<ScopedProfileOptions['execute']>;

const runtimeRecipe = readFileSync(new URL('../packages/python-local-runtime/native/pre-root/scoped-read-source.json', import.meta.url));
const runtimeInputs = (JSON.parse(runtimeRecipe.toString('utf8')).inputs as
  Array<{root:string; path:string; output:string; bytes:number; sha256:string}>).filter(
  value => value.root === 'moonbit' && value.path.startsWith('lib/runtime/'));
const preparedRuntime = {recipe_sha256: createHash('sha256').update(runtimeRecipe).digest('hex'),
  outputs: Object.fromEntries(runtimeInputs.map(({output,bytes,sha256}) => [output,{bytes,sha256}]))};

function fixture(t: TestContext) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-scoped-profile-test-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const repository = join(root, 'repository'), scratch = join(repository, '_build/scoped-scratch'), moonHome = join(root, 'moon');
  for (const path of [repository, scratch, moonHome, join(root, 'tools')]) mkdirSync(path, {recursive:true});
  return {root, repository, scratch, moonHome};
}
function plan(root: string, moon: string, target: string, driver = '/original/cc') {
  return runtimeInputs.map(({output}) =>
    `${driver} -o ${target}/${output.slice(0, -2)}.o -c -O2 -DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC '${moon}/lib/runtime/${output}'`).concat([
    `${driver} -o ${target}/bootstrap.o -c -D_GNU_SOURCE ${root}/src/platform_native/host_bootstrap/bootstrap_stub.c`,
    `${driver} -o ${target}/native/release/test/pkg/pkg.whitebox_test.exe -O2 ${target}/native/release/test/pkg/pkg.whitebox_test.c original.a -lm`,
  ]).join('\n');
}
function config(): ScopedCPlan {
  const repository = '/original', moonHome = '/pinned/moon', sourceDirectory = '/owned/read';
  const target = '/original/_build/scoped-owned';
  return {repository, moonHome, sourceDirectory, profile: 'runtime-values', target: 'aarch64-apple-darwin',
    componentProviderOwner: nativeCoreComponentProviderOwner(),
    inputs: nativeCoreScopedInputs(repository, plan(repository, moonHome, target), moonHome)};
}

test('the original transitive SQLite stub selects the pinned archive only for consuming links', t => {
  const f = fixture(t);
  const target = join(f.repository, '_build/scoped', 'native/release/test/pkg');
  const stubSource = join(f.repository, '.mooncakes/mizchi/sqlite/stub.c');
  const stubObject = join(target, 'sqlite/stub.o');
  const stubLibrary = join(target, 'sqlite/libsqlite.a');
  const runtime = join(f.moonHome, 'lib/libmoonbitrun.o');
  const generated = join(target, 'pkg.whitebox_test.c');
  const generatedObject = join(target, '__moonbit_link_core__/pkg.whitebox_test.o');
  const unlinked = join(target, 'pkg.internal_test.c');
  const unlinkedObject = join(target, '__moonbit_link_core__/pkg.internal_test.o');
  const link = ['-o', generated.slice(0, -2) + '.exe', generatedObject, stubLibrary, runtime, '-lsqlite3'];
  const otherLink = ['-o', unlinked.slice(0, -2) + '.exe', unlinkedObject, runtime];
  const original = plan(f.repository, f.moonHome, join(f.repository, '_build/scoped')).split('\n').slice(0, -1);
  original.push(
    `cc -o ${stubObject} -c ${stubSource}`,
    `ar rcs ${stubLibrary} ${stubObject}`,
    `cc -o ${generatedObject} -c ${generated}`,
    `cc -o ${unlinkedObject} -c ${unlinked}`,
    'cc ' + link.join(' '),
    'cc ' + otherLink.join(' '),
  );
  const inputs = nativeCoreScopedInputs(f.repository, original.join('\n'), f.moonHome);
  const originalFile = (name: string, bytes: string) => {
    const path = join(f.scratch, name);
    writeFileSync(path, bytes);
    return {path, bytes: Buffer.byteLength(bytes), sha256: createHash('sha256').update(bytes).digest('hex')};
  };
  const pinnedSqlite = {gitlink: 'a'.repeat(40), library: originalFile('libsqlite3.a', 'archive'),
    header: originalFile('sqlite3.h', 'header')};
  const selected: ScopedCPlan = {...config(), repository: f.repository, moonHome: f.moonHome, inputs, pinnedSqlite};
  assert.deepEqual(nativeCoreScopedCArguments(selected, link), [...link.slice(0, -1), pinnedSqlite.library.path]);
  assert.deepEqual(nativeCoreScopedCArguments(selected, otherLink), otherLink);
  assert(nativeCoreScopedCArguments(selected, ['-o', stubObject, '-c', stubSource])
    .includes('-I' + f.scratch));
  assert.throws(() => nativeCoreScopedCArguments({...selected, pinnedSqlite: undefined}, link),
    /original pinned SQLite static build/u);
  writeFileSync(pinnedSqlite.library.path, 'changed');
  assert.throws(() => nativeCoreScopedCArguments(selected, link), /Original native SQLite input changed/u);
});

test('closed selected C profile preserves original FFI/link flags and changes only recognized test optimization', () => {
  const c = config(), input = c.inputs.at(-1)!;
  const args = ['-x', 'c++', '-x', 'none', '-o', input.output, '-O2',
    '-fwrapv', '-DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC',
    '-x', 'c', input.source, '-x', 'none', '-Wl,--start-group', 'original.a',
    '-Wl,--end-group', '-lm', c.inputs.find(value => value.source.endsWith('/bootstrap_stub.c'))!.output];
  assert.deepEqual(nativeCoreScopedCArguments(c, args), [
    '-I/owned/read', '-DACTQL_SCOPED_READ_ALLOCATOR', '-DACTQL_RUNTIME_MANAGED_VALUES=1',
    ...args.map(value => value === '-O2' ? '-O0' : value),
    ...c.componentProviderOwner.symbols.map(symbol => '-Wl,-exported_symbol,_' + symbol),
  ]);
  const provider = c.inputs.find(value => value.source.endsWith('/bootstrap_stub.c'))!;
  const original = ['-o', provider.output, '-c', '-O2', '-D_GNU_SOURCE', provider.source];
  assert.deepEqual(nativeCoreScopedCArguments(c, original), [
    '-I/owned/read', '-DACTQL_SCOPED_READ_ALLOCATOR', '-DACTQL_RUNTIME_MANAGED_VALUES=1',
    '-DACTQL_SCOPED_READ_PROVIDER="/owned/read/owned_capacity.c"', ...original,
  ]);
  for (const input of c.inputs.filter(value => value.source.includes('/lib/runtime/'))) {
    const original = ['-o', input.output, '-c', '-O2', input.source];
    const selected = nativeCoreScopedCArguments(c, original);
    assert.deepEqual(selected.slice(3), [...original.slice(0, -1), '/owned/read/' + input.source.split('/').at(-1)]);
    assert(!selected.some(value => value.startsWith('-DACTQL_SCOPED_READ_PROVIDER=')));
  }
});

test('RC1 object-only links use their exact generated compile and selected provider archive', () => {
  const c = config();
  const target = '/original/_build/scoped-owned';
  const provider = c.inputs.find(input => input.source.endsWith('/bootstrap_stub.c'))!;
  const archive = join(target, 'libhost_bootstrap.a');
  const original = plan(c.repository, c.moonHome, target).split('\n').slice(0, -1);
  const directory = join(target, 'native/release/test/pkg');
  const source = join(directory, 'pkg.whitebox_test.c');
  const object = join(directory, '__moonbit_link_core__/pkg.whitebox_test.o');
  const output = source.slice(0, -2) + '.exe';
  const archiveCommand = `/usr/bin/libtool -static -o ${archive} ${provider.output}`;
  const compile = `/original/cc -o ${object} -c ${source}`;
  const link = ['-o', output, '-O2', join(c.moonHome, 'lib/libmoonbitrun.o'), object, archive, '-lm'];
  const inputsFor = (args: readonly string[], producer = archiveCommand) => nativeCoreScopedInputs(
    c.repository, [...original, producer, compile, '/original/cc ' + args.join(' ')].join('\n'), c.moonHome);
  const selected = {...c, inputs: inputsFor(link)};
  assert.deepEqual(nativeCoreScopedInputs(c.repository, [
    ...original, archiveCommand, compile,
    '/original/cc ' + link.join(' '),
    `/usr/bin/dsymutil ${output}`,
  ].join('\n'), c.moonHome), selected.inputs);
  assert.deepEqual(nativeCoreScopedCArguments(selected, link),
    [...link, ...c.componentProviderOwner.symbols.map(symbol => '-Wl,-exported_symbol,_' + symbol)]);
  const empty = link.filter(value => value !== archive);
  assert.deepEqual(nativeCoreScopedCArguments({...c, inputs: inputsFor(empty)}, empty), empty);
  assert.deepEqual(inputsFor(link, `moon tool archive --output ${archive} -- /usr/bin/ar -r -c -s ${archive} ${provider.output}`),
    selected.inputs);
  for (const changed of [[...link, object], [...link, '-Wl,--export-dynamic'], empty]) {
    assert.throws(() => nativeCoreScopedCArguments(selected, changed), /arguments changed/u);
  }
  assert.throws(() => inputsFor(link.map(value => value === object ? join(directory, 'foreign.o') : value)),
    /original generated test object/u);
  assert.throws(() => inputsFor(link, ''), /original archives/u);
  const foreignArchive = join(target, 'foreign.a');
  assert.throws(() => inputsFor(link.map(value => value === archive ? foreignArchive : value),
    archiveCommand.replace(archive, foreignArchive)), /own original archive/u);
});

test('explicit scoped review changes only the copied-value allocation selector for every original C input', () => {
  const c = config();
  for (const input of c.inputs) {
    const args = ['-o', input.output, ...(input.mode === 'compile' ? ['-c'] : []),
      '-O2', '-fwrapv', input.source, 'original.a', '-lm'];
    const runtime = nativeCoreScopedCArguments(c, args);
    const scoped = nativeCoreScopedCArguments({...c, profile:'scoped-review-values'}, args);
    assert(runtime.includes('-DACTQL_RUNTIME_MANAGED_VALUES=1'));
    assert.deepEqual(scoped, runtime.filter(value => value !== '-DACTQL_RUNTIME_MANAGED_VALUES=1'));
  }
  const input = c.inputs[0];
  for (const profile of [undefined, '', 'foreign']) assert.throws(() =>
    nativeCoreScopedCArguments({...c, profile}, ['-o',input.output,input.source]), /Unknown Native Core allocation profile/u);
});

test('closed C plan refuses missing/duplicate provider or runtime and foreign invocations', () => {
  const c = config(), input = c.inputs.at(-1)!;
  const original = plan(c.repository, c.moonHome, '/original/_build/scoped-owned');
  for (const changed of [original.replace(/^.*bootstrap_stub.*\n/mu, ''),
    original.replace(/^.*\/utf\.c'.*\n/mu, ''), original.replace('/utf.c', '/foreign.c'),
    original.replace('/utf.c', '/subdirectory/utf.c'), original + '\n' + original.split('\n')[0],
    original + '\n' + original.split('\n')[0].replace('/backtrace.o', '/duplicate-backtrace.o')]) {
    assert.throws(() => nativeCoreScopedInputs(c.repository, changed, c.moonHome));
  }
  for (const args of [
    ['-o', '/foreign/output', input.source],
    ['-o', input.output, '/foreign/source.c'],
    ['-o', input.output, input.source, '/foreign/another.c'],
    ['-o', input.output, input.source, '-DMOONBIT_ALLOCATOR=FOREIGN'],
    ['-o', input.output, input.source, '-DACTQL_SCOPED_READ_PROVIDER="foreign.c"'],
    ['-o', input.output, input.source, '-DACTQL_BOOTSTRAP_IMPORT_PROVIDER'],
    ['-o', input.output, input.source, '-UACTQL_SCOPED_READ_ALLOCATOR'],
  ]) assert.throws(() => nativeCoreScopedCArguments(c, args));
});

test('preparation uses the normal verified source copier and preserves compiler/archiver routing without running tests', t => {
  const f = fixture(t), tools = join(f.root, 'tools');
  const compiler = join(tools, 'cc'), cxx = join(tools, 'c++'), ar = join(tools, 'ar');
  const packageCC = join(tools, 'package-original-cc'), packageCXX = join(tools, 'package-original-cxx');
  for (const file of [compiler, cxx, packageCC, packageCXX]) writeFileSync(file, '#!' + process.execPath +
    '\nconsole.log(JSON.stringify({args:process.argv.slice(2),original:process.env.ORIGINAL_ENV,role:' +
    JSON.stringify(file) + '}));process.exit(7);\n', {mode: 0o700});
  writeFileSync(ar, '#!/bin/sh\nexit 0\n', {mode: 0o700});
  const calls: {command: string; args: readonly string[]; options: Parameters<ScopedExecute>[2]}[] = [];
  const execute: ScopedExecute = (command, args, options) => {
    calls.push({command, args, options});
    if (command === 'python3') {
      assert(args[0].endsWith('/prepare_scoped_read.py'));
      assert.deepEqual(args.slice(1, 3), ['--moonbit', f.moonHome]);
      mkdirSync(args.at(-1)!);
      return JSON.stringify({status: 'review-source-only', target: 'aarch64-apple-darwin',
        installed_supplier: false, required_defines: ['MOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC',
          'ACTQL_SCOPED_READ_ALLOCATOR'], ...preparedRuntime, patch_sha256: 'original-patch'});
    }
    if (command === '/bin/sh') return args.at(-1)!.startsWith('/') ? args.at(-1)!
      : args.at(-1) === 'cc' ? compiler : cxx;
    assert.equal(command, join(f.moonHome, 'bin/moon'));
    assert.equal(args[0], 'test');assert.equal(args.at(-1), '--dry-run');
    assert.equal(options.env!.MOONBIT_NEW_NATIVE, '0');
    return plan(f.repository, f.moonHome, args[args.indexOf('--target-dir') + 1]);
  };
  const args = ['--target', 'native', '--release', '--strip', '-j', '2', 'original_wbtest.mbt'];
  const env: NodeJS.ProcessEnv = {...process.env, MOON_HOME: f.moonHome, MOONBIT_NEW_NATIVE: '1', ORIGINAL_ENV: 'same-original', CC: packageCC, CXX: packageCXX};
  delete env.MOON_CC;delete env.MOONBIT_ALLOCATOR;
  const mismatchedScratch = join(f.repository, '_build/mismatched-runtime');
  mkdirSync(mismatchedScratch);
  const mismatched: ScopedExecute = (command, argv, options) => {
    const result = execute(command, argv, options);
    if (command !== 'python3') return result;
    const record = JSON.parse(result);
    record.outputs['runtime.c'].bytes++;
    return JSON.stringify(record);
  };
  assert.throws(() => prepareNativeCoreScopedProfile(f.repository, mismatchedScratch, args,
    {env, platform: 'darwin', arch: 'arm64', execute: mismatched}), /Prepared original runtime source changed: runtime\.c/u);
  const prepared = prepareNativeCoreScopedProfile(f.repository, f.scratch, args,
    {env, platform: 'darwin', arch: 'arm64', execute});
  assert.equal(prepared.targetDirectory, join(f.scratch, 'native-core-scoped-profile/target'));
  assert.equal(prepared.compilerInputs.inputs.length, runtimeInputs.length + 2);
  assert.equal(prepared.compilerInputs.profile, 'runtime-values');
  assert.equal(JSON.parse(readFileSync(prepared.compilerInputs.configPath, 'utf8')).profile, 'runtime-values');
  assert.equal(prepared.environment.MOON_HOME, f.moonHome);
  assert.equal(prepared.environment.MOONBIT_NEW_NATIVE, '0');
  assert.equal(realpathSync(join(prepared.environment.PATH.split(':')[0], 'ar')), ar);
  assert.equal(calls.filter(value => value.command === join(f.moonHome, 'bin/moon')).length, 1);
  assert(calls.every(value => value.command !== 'moon' && !value.args.includes('--build-only')));
  const input = prepared.compilerInputs.inputs.at(-1)!;
  for (const [selectedCompiler, expected] of [[prepared.environment.CC, packageCC],
    [prepared.environment.CXX, packageCXX],
    [join(prepared.environment.PATH.split(':')[0], 'cc'), compiler],
    [join(prepared.environment.PATH.split(':')[0], 'c++'), cxx]]) {
    const result = spawnSync(selectedCompiler, ['-o', input.output, '-O2', input.source],
      {cwd: f.repository, env: prepared.environment, encoding: 'utf8', timeout: 5000});
    assert.equal(result.status, 7, result.stderr);
    const timing = JSON.parse(result.stderr.split('\n').find(line => line.startsWith('ACTQL_NATIVE_CI_PHASE '))!
      .slice('ACTQL_NATIVE_CI_PHASE '.length));
    assert.deepEqual({...timing, milliseconds: 0}, {phase: 'scoped-c-compiler', profile: 'runtime-values',
      operation: 'link', milliseconds: 0, succeeded: false});
    assert(Number.isSafeInteger(timing.milliseconds) && timing.milliseconds >= 0);
    const observed = JSON.parse(result.stdout);
    assert.equal(observed.original, 'same-original');
    assert.equal(observed.role, expected, 'explicit package compilers do not replace Moon PATH compilers');
    assert(observed.args.includes('-O0'));
    assert(!(observed.args as string[]).some(value => value.includes('main-interposer')));
  }
  assert.deepEqual(JSON.parse(readFileSync(prepared.compilerInputs.configPath, 'utf8')).compilers,
    {'cc':compiler,'c++':cxx,'package-cc':packageCC,'package-c++':packageCXX});
  const reviewScratch = join(f.repository, '_build/scoped-review');mkdirSync(reviewScratch);
  const review = prepareNativeCoreScopedProfile(f.repository, reviewScratch, args,
    {env, platform:'darwin', arch:'arm64', execute, profile:'scoped-review-values'});
  assert.equal(review.compilerInputs.profile, 'scoped-review-values');
  assert.equal(JSON.parse(readFileSync(review.compilerInputs.configPath, 'utf8')).profile, 'scoped-review-values');
  assert.notEqual(review.targetDirectory, prepared.targetDirectory);
  const reviewInput = review.compilerInputs.inputs.at(-1)!;
  const reviewResult = spawnSync(review.environment.CC, ['-o',reviewInput.output,'-O2',reviewInput.source],
    {cwd:f.repository,env:review.environment,encoding:'utf8',timeout:5000});
  assert.equal(reviewResult.status, 7, reviewResult.stderr);
  assert(reviewResult.stderr.includes('"profile":"scoped-review-values"'));
  const reviewArgs = JSON.parse(reviewResult.stdout).args;
  assert(reviewArgs.includes('-DACTQL_SCOPED_READ_ALLOCATOR'));
  assert(!reviewArgs.includes('-DACTQL_RUNTIME_MANAGED_VALUES=1'));
  assert(reviewArgs.includes('-O0'));
});

test('unsupported host or an explicit foreign compiler/allocator refuses instead of skipping', t => {
  const f = fixture(t);
  const base: ScopedProfileOptions = {env: {MOON_HOME: f.moonHome}, platform: 'darwin', arch: 'arm64', execute() {assert.fail('no execution');}};
  for (const changed of [{profile:'foreign'}, {platform: 'win32'}, {arch: 'x64'}, {platform: 'linux'}, {env: {...base.env, MOON_CC: '/original/owner'}},
    {env: {...base.env, MOONBIT_ALLOCATOR: 'foreign'}}] as const) {
    assert.throws(() => prepareNativeCoreScopedProfile(f.repository, f.scratch, ['--target', 'native'], {...base, ...changed}));
  }
});

for (const [arch, target] of [['x64', 'x86_64-unknown-linux-gnu'],
  ['arm64', 'aarch64-unknown-linux-gnu']] as const) test(`Linux ${arch} diagnostics use the exact source recipe and explicit test-owned control`, t => {
  const f = fixture(t), tools = join(f.root, 'tools');
  const compiler = join(tools, 'cc'), cxx = join(tools, 'c++');
  for (const file of [compiler, cxx, join(tools, 'ar')]) writeFileSync(file,
    '#!/bin/sh\nexit 0\n', {mode: 0o700});
  const calls: {command: string; args: readonly string[]}[] = [], definitions = ['_GNU_SOURCE', 'ACTQL_NATIVE_OWNED_LINUX_PROCESS_DOMAIN',
    ...(arch === 'x64' ? ['ACTQL_NATIVE_LINUX_X64_BUNDLE_ENTRY'] : [])];
  const execute: ScopedExecute = (command, args) => {
    calls.push({command, args});
    if (command === 'python3') {
      assert.deepEqual(args.slice(-2), ['--target', target]);
      mkdirSync(args[args.indexOf('--destination') + 1]);
      return JSON.stringify({status:'review-source-only', target, installed_supplier:false,
        required_defines:['MOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC', 'ACTQL_SCOPED_READ_ALLOCATOR', ...definitions],
        required_source_parameters:['ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS'],
        ...preparedRuntime, patch_sha256: 'original-patch'});
    }
    if (command === '/bin/sh') return args.at(-1) === 'cc' ? compiler : cxx;
    assert.equal(command, join(f.moonHome, 'bin/moon'));
    return plan(f.repository, f.moonHome, args[args.indexOf('--target-dir') + 1]);
  };
  const env = {MOON_HOME:f.moonHome, PATH:process.env.PATH};
  const prepared = prepareNativeCoreScopedProfile(f.repository, f.scratch,
    ['--target','native','--release','original_wbtest.mbt'],
    {env, platform:'linux', arch, execute, profile:'scoped-review-values', linuxStockFileSlots:64});
  const c: ScopedCPlan & {stockFileControl: NonNullable<ScopedCPlan['stockFileControl']>} = JSON.parse(readFileSync(prepared.compilerInputs.configPath, 'utf8'));
  assert.equal(c.target, target);
  assert.equal(c.stockFileControl.slots, 64);
  assert.deepEqual(prepared.compilerInputs.stockFileControl, c.stockFileControl);
  assert.deepEqual(JSON.parse(readFileSync(c.stockFileControl.recipe.path, 'utf8')),
    {kind:'private-native-core-stock-file-control', target, slots:64,
      ...(arch === 'x64' ? {stockFileControlBytes:1544} : {})});
  assert.equal(readFileSync(c.stockFileControl.header.path, 'utf8'),
    '#define ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS 64\n' +
    (arch === 'x64' ? '#define ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES 1544\n' : ''));
  assert.equal(c.stockFileControl.stockFileControlBytes, arch === 'x64' ? 64 * 24 + 8 : undefined);
  assert(!calls.some(value => value.args.includes('--build-only')));
  for (const input of c.inputs) {
    const original = ['-o',input.output,...(input.mode === 'compile' ? ['-c'] : []),'-O2',input.source,
      ...(input.mode === 'link' ? [c.inputs.find(value => value.source.endsWith('/bootstrap_stub.c'))!.output] : [])];
    const selected = nativeCoreScopedCArguments(c, original);
    for (const define of definitions) assert(selected.includes('-D' + define));
    assert(!selected.includes('-DACTQL_RUNTIME_MANAGED_VALUES=1'));
    assert.equal(selected[selected.indexOf('-include') + 1], c.stockFileControl.header.path);
    assert.deepEqual(selected.filter(value => value.startsWith('-Wl,--export-dynamic-symbol=')),
      input.mode === 'link' ? c.componentProviderOwner.symbols.map(symbol => '-Wl,--export-dynamic-symbol=' + symbol) : []);
    assert(!selected.some(value => value.includes('-exported_symbol')));
    assert(!selected.some(value => /stock_file_control\.linux-x64|local-stock-file-control/u.test(value)));
    for (const flag of ['-DACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS=999',
      '-DACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES=4096', '-UACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES',
      '-DACTQL_NATIVE_OWNED_LINUX_X64_PROCESS_DOMAIN', '-UACTQL_NATIVE_LINUX_X64_BUNDLE_ENTRY']) {
      assert.throws(() => nativeCoreScopedCArguments(c, [...original, flag]), /preselected provider/u);
    }
  }
  const input = c.inputs[0], args = ['-o',input.output,'-c',input.source];
  for (const target of [undefined, 'foreign']) assert.throws(() =>
    nativeCoreScopedCArguments({...c, target}, args), /Unknown original scoped target/u);
  for (const member of [c.stockFileControl.recipe, c.stockFileControl.header]) {
    const original = readFileSync(member.path);
    writeFileSync(member.path, 'changed original');
    assert.throws(() => nativeCoreScopedCArguments(c, args), /control changed/u);
    writeFileSync(member.path, original);
  }
});

test('Linux has no implicit stock-File extent and cannot substitute another source target', t => {
  const f = fixture(t);
  const options: ScopedProfileOptions = {env:{MOON_HOME:f.moonHome}, platform:'linux', arch:'x64',
    execute() {assert.fail('invalid diagnostic must not copy or compile');}};
  for (const linuxStockFileSlots of [undefined, 0, -1, 0.5, '64', 65537]) {
    assert.throws(() => prepareNativeCoreScopedProfile(f.repository, f.scratch,
      ['--target','native'], {...options, linuxStockFileSlots: linuxStockFileSlots as number | undefined}), /explicit finite/u);
  }
  assert.throws(() => prepareNativeCoreScopedProfile(f.repository, f.scratch,
    ['--target','native'], {...options, platform:'darwin', arch:'arm64', linuxStockFileSlots:64}),
    /cannot select another target/u);
});

test('component exports come only from the existing pinned literal producer owner', () => {
  const owner = nativeCoreComponentProviderOwner();
  assert.deepEqual(owner.symbols, [
    'actql_native_owned_current', 'actql_native_owned_allocate', 'actql_native_owned_retire',
    'actql_read_context_retain', 'actql_read_context_release_after_owner_ack',
    'actql_bootstrap_current_read_context', 'actql_native_file_scoped_allocate',
    'actql_native_file_scoped_free',
  ]);
  const body = readFileSync(owner.path, 'utf8');
  assert.equal(Buffer.byteLength(body), owner.bytes);
  assert.match(owner.sha256, /^[0-9a-f]{64}$/u);
  assert.deepEqual(parseNativeCoreComponentProviderExports(body), owner.symbols);
  for (const changed of [
    body.replace("    'actql_native_owned_current',", "    'actql_native_owned_current',\n    'actql_native_owned_current',"),
    body.replace("    'actql_native_owned_current',", "    'actql_native_owned_current*',"),
    body.replace("    'actql_native_owned_current',", "    lookup('actql_native_owned_current'),"),
    body.replace('LOCAL_COMPONENT_PROVIDER_EXPORTS = (', 'LOCAL_COMPONENT_PROVIDER_EXPORTS = tuple(('),
    body + '\nLOCAL_COMPONENT_PROVIDER_EXPORTS = ()\n',
  ]) assert.throws(() => parseNativeCoreComponentProviderExports(changed));
  const c = config(), input = c.inputs.at(-1)!, args = ['-o', input.output, input.source];
  for (const edit of [(value: ScopedCPlan['componentProviderOwner']) => {value.bytes++;}, (value: ScopedCPlan['componentProviderOwner']) => {value.sha256 = '0'.repeat(64);},
    (value: ScopedCPlan['componentProviderOwner']) => {value.path = '/foreign/owner.py';}, (value: ScopedCPlan['componentProviderOwner']) => {value.symbols.pop();},
    (value: ScopedCPlan['componentProviderOwner']) => {value.symbols.push('foreign_port');}, (value: ScopedCPlan['componentProviderOwner']) => {value.symbols.push(value.symbols[0]);}]) {
    const changed = structuredClone(c); edit(changed.componentProviderOwner);
    assert.throws(() => nativeCoreScopedCArguments(changed, args), /export owner changed/u);
  }
});

test('only exact planned final test links receive original provider exports', () => {
  const c = config();
  for (const input of c.inputs) {
    const compile = input.mode === 'compile';
    const args = ['-o', input.output, ...(compile ? ['-c'] : []), '-O2', input.source,
      ...(compile ? [] : [c.inputs.find(value => value.source.endsWith('/bootstrap_stub.c'))!.output])];
    const selected = nativeCoreScopedCArguments(c, args);
    const exports = selected.filter(value => value.includes('-exported_symbol'));
    assert.deepEqual(exports, compile ? [] : c.componentProviderOwner.symbols.map(symbol => '-Wl,-exported_symbol,_' + symbol));
    assert.throws(() => nativeCoreScopedCArguments(c, compile
      ? args.filter(value => value !== '-c') : [...args, '-c']), /compile\/link mode changed/u);
  }
  const input = c.inputs.at(-1)!, args = ['-o', input.output, input.source];
  for (const flags of [['-rdynamic'], ['-Wl,--export-dynamic'], ['-Wl,-E'], ['-Xlinker', '-export-dynamic'],
    ['-Wl,--export-dynamic-symbol=foreign'], ['-Wl,--export-dynamic-symbol=*'],
    ['-Wl,-exported_symbol,_foreign'], ['-Wl,--dynamic-list=/foreign'],
    ['-Wl,-exported_symbols_list,/foreign'], ['-Wl,-exported_symbol,_' + c.componentProviderOwner.symbols[0]]])
    assert.throws(() => nativeCoreScopedCArguments(c, [...args, ...flags]), /original component-provider exports/u);
  const original = plan(c.repository, c.moonHome, '/original/_build/scoped-owned');
  assert.throws(() => nativeCoreScopedInputs(c.repository,
    original.replace(' -c -D_GNU_SOURCE ', ' -D_GNU_SOURCE '), c.moonHome), /generated test executable/u);
  assert.throws(() => nativeCoreScopedInputs(c.repository,
    original.replaceAll('pkg.whitebox_test', 'foreign'), c.moonHome), /generated test executable/u);
});

test('empty generated harnesses do not export an unlinked component provider', () => {
  const c = config(), input = c.inputs.at(-1)!;
  const args = ['-o', input.output, input.source, 'original.a', '-lm'];
  const selected = nativeCoreScopedCArguments(c, args);
  assert(!selected.some(value => value.includes('exported_symbol')));
  assert(selected.includes('-DACTQL_RUNTIME_MANAGED_VALUES=1'));
  const provider = c.inputs.find(value => value.source.endsWith('/bootstrap_stub.c'))!;
  assert.deepEqual(nativeCoreScopedCArguments(c, [...args, provider.output])
    .filter(value => value.includes('exported_symbol')),
    c.componentProviderOwner.symbols.map(symbol => '-Wl,-exported_symbol,_' + symbol));
});

test('Scoped cache decomposition follows original admission and preserves pthread and exact owned exports', async () => {
  const {nativeCoreScopedCObjectCommands:decompose}=await import('./native-core-scoped-profile.mjs');
  assert.equal(typeof decompose,'function');
  const c=config(),input=c.inputs.at(-1)!,provider=c.inputs.find(x=>x.source.endsWith('/bootstrap_stub.c'))!;
  const args=['-o',input.output,'-O2','-fwrapv',input.source,provider.output,'-lm','-pthread'];
  const result=decompose(c,'/usr/bin/cc',args,'/owned/original.o')!;
  assert(result.compile.includes('-pthread')&&result.link.includes('-pthread'));
  assert.deepEqual(result.compile.slice(0,3),['-I/owned/read','-DACTQL_SCOPED_READ_ALLOCATOR','-DACTQL_RUNTIME_MANAGED_VALUES=1']);
  assert(result.compile.includes('-O0')&&!result.compile.includes('-O2'));
  assert.deepEqual(result.link.slice(-c.componentProviderOwner.symbols.length),c.componentProviderOwner.symbols.map(x=>'-Wl,-exported_symbol,_'+x));
  assert.equal(decompose(c,'/usr/bin/cc',[...args,'-flto']),undefined);
  assert.throws(()=>decompose(c,'/usr/bin/cc',[...args,'-DACTQL_SCOPED_READ_ALLOCATOR']));
  assert.throws(()=>decompose({...c,componentProviderOwner:{...c.componentProviderOwner,sha256:'foreign'}},'/usr/bin/cc',args));
});

function softwareFixture(t: TestContext) {
  const f=fixture(t),tools=join(f.root,'tools');
  for(const name of ['cc','c++','ar'])writeFileSync(join(tools,name),'#!/bin/sh\nexit 0\n',{mode:0o700});
  const execute: ScopedExecute = (command,args)=>{
    if(command==='python3'){
      mkdirSync(args.at(-1)!);
      return JSON.stringify({status:'review-source-only',target:'aarch64-apple-darwin',installed_supplier:false,
        required_defines:['MOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC','ACTQL_SCOPED_READ_ALLOCATOR'],...preparedRuntime, patch_sha256: 'original-patch'});
    }
    if(command==='/bin/sh')return join(tools,args.at(-1)!);
    return plan(f.repository,f.moonHome,args[args.indexOf('--target-dir')+1]);
  };
  const env: NodeJS.ProcessEnv={...process.env,MOON_HOME:f.moonHome};delete env.MOON_CC;delete env.CC;delete env.CXX;
  const softwareDirectory=join(f.repository,'_build/native-core-scoped/compiler-software/runtime-values');
  return {...f,softwareDirectory,options:{env,platform:'darwin',arch:'arm64',execute,softwareDirectory} satisfies ScopedProfileOptions};
}

test('Scoped software-only directory is exclusive and retires into its original fresh configuration owner', t => {
  const f=softwareFixture(t),args=['--target','native','--release','--strip'];
  const result=prepareNativeCoreScopedProfile(f.repository,f.scratch,args,f.options);
  assert.equal(result.compilerInputs.sourceDirectory,join(f.softwareDirectory,'derived-read-source'));
  assert.equal(result.targetDirectory,join(f.softwareDirectory,'target'));
  assert(result.compilerInputs.configPath.startsWith(f.scratch+'/'));
  const second=join(f.repository,'_build/second');mkdirSync(second);
  assert.throws(()=>prepareNativeCoreScopedProfile(f.repository,second,args,f.options),{code:'EEXIST'});
  assert.equal(typeof result.retireSoftware,'function');result.retireSoftware!();result.retireSoftware!();
  assert(!existsSync(f.softwareDirectory));
  assert(existsSync(join(f.scratch,'native-core-scoped-profile/retired-software/target')));
});

test('Scoped software preparation failure and replaced-path retirement preserve original failure and foreign owner', t => {
  const f=softwareFixture(t),failure=new Error('original recipe failure');
  assert.throws(()=>prepareNativeCoreScopedProfile(f.repository,f.scratch,['--target','native'],{
    ...f.options,execute(){throw failure;}}),error=>error===failure);
  assert(!existsSync(f.softwareDirectory));
  assert(existsSync(join(f.scratch,'native-core-scoped-profile/retired-software')));
  const next=join(f.repository,'_build/next');mkdirSync(next);
  const result=prepareNativeCoreScopedProfile(f.repository,next,['--target','native'],f.options);
  renameSync(f.softwareDirectory,f.softwareDirectory+'-original');mkdirSync(f.softwareDirectory);
  const foreign=lstatSync(f.softwareDirectory).ino;
  assert.throws(()=>result.retireSoftware!(),/original software directory/u);
  assert.equal(lstatSync(f.softwareDirectory).ino,foreign);
  const invalid=join(f.repository,'_build/invalid');mkdirSync(invalid);
  assert.throws(()=>prepareNativeCoreScopedProfile(f.repository,invalid,['--target','native'],{
    ...f.options,softwareDirectory:join(f.repository,'_build/foreign')}),/profile software directory/u);
});

test('Scoped software parent alias refuses before creating any foreign child', t => {
  const f=softwareFixture(t),foreign=join(f.root,'foreign-software');mkdirSync(foreign);
  mkdirSync(join(f.repository,'_build/native-core-scoped'),{recursive:true});
  symlinkSync(foreign,join(f.repository,'_build/native-core-scoped/compiler-software'),'dir');
  assert.throws(()=>prepareNativeCoreScopedProfile(f.repository,f.scratch,['--target','native'],f.options),/never a path alias/u);
  assert(!existsSync(join(foreign,'runtime-values')));
});
