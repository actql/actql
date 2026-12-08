import assert from 'node:assert/strict';
import {test, type TestContext} from 'node:test';
import {mkdtempSync, mkdirSync, writeFileSync, readFileSync, realpathSync, rmSync, symlinkSync, existsSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {assembleNativeLinuxLocalRecipe} from './native-cli-linux-local-recipe.mjs';
import {assembleNativeLocalRecipe} from './native-cli-local-recipe.mjs';
import {prepareNativeLocalRuntime} from './native-cli-local-runtime.mjs';

type FileIdentity = {bytes: number; sha256: string};
type FixtureInputs = Record<string, FileIdentity>;
type ComponentReceipt = {target: string; initialized: boolean; loaded: boolean; inputs: FixtureInputs;
  library: FileIdentity; links?: string};
type SqliteReceipt = ComponentReceipt & {source_sha: string; link: number; recipe_sha256: string;
  notice?: FileIdentity; stage?: {provider_inputs?: FixtureInputs; outputs: FixtureInputs;
    original_recipe_sha256: string; [field: string]: unknown}; [field: string]: unknown};
type CryptoReceipt = ComponentReceipt & {source: string; license: FileIdentity;
  static_source?: {source: string; target: string; profile: {minimum_macos: string}; [field: string]: unknown};
  compiled_inputs?: FixtureInputs; [field: string]: unknown};
type RuntimeProjection = {libraries: {abi: unknown; dependencies: string[]}[]};

const sourceSha = 'a'.repeat(40), target = 'x86_64-unknown-linux-gnu';
const darwinCryptoHeader = 'src/platform_native/host_bootstrap/read_lifetime.h';
const hash = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const identity = (bytes: Uint8Array) => ({bytes: bytes.length, sha256: hash(bytes)});
const wire = (value: unknown) => Buffer.from(JSON.stringify(value) + '\n');
const canonical = (value: unknown): unknown => value && typeof value === 'object' && !Array.isArray(value)
  ? Object.fromEntries(Object.keys(value).sort().map(key => [key, canonical((value as Record<string, unknown>)[key])])) : value;
// Synthetic receipts, headers and inspector responses test DATA assembly only.
// They are deliberately not compiled components or installed runtime evidence.
function fixture(t: TestContext, platform = 'linux-x64-gnu') {
  const linux = platform === 'linux-x64-gnu', target = linux ? 'x86_64-unknown-linux-gnu' : 'aarch64-apple-darwin';
  const root = mkdtempSync(join(realpathSync(tmpdir()), 'actql-linux-recipe-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const sourceRoot = join(root, 'source'), sqliteDirectory = join(root, 'sqlite'), cryptoDirectory = join(root, 'crypto');
  const put = (path: string, bytes: Uint8Array) => { mkdirSync(join(path, '..'), {recursive: true}); writeFileSync(path, bytes); return identity(bytes); };
  mkdirSync(sourceRoot); mkdirSync(sqliteDirectory); mkdirSync(cryptoDirectory);
  const notice = Buffer.from('Synthetic SQLite original notice\r\n');
  const cryptoNotice = Buffer.from('Synthetic Crypto original notice\r\n');
  const copyright = Buffer.from('Synthetic OpenSSL original copyright\n');
  const capacityPath = 'packages/python-local-runtime/native/pre-root/owned_capacity.h';
  const providerPath = 'src/platform_native/host_bootstrap/bootstrap_stub.c';
  const providerInputs = {
    [capacityPath]: put(join(sourceRoot, capacityPath), Buffer.from('synthetic capacity header\n')),
    [providerPath]: put(join(sourceRoot, providerPath), Buffer.from('synthetic bootstrap source\n')),
  };
  const sqliteRecipe = {provider_inputs: Object.keys(providerInputs), target: 'aarch64-apple-darwin', deployment_target: '11.0', local: ['NOTICE']};
  const cryptoRecipe = {local: ['NOTICE'], license_sha256: hash(copyright), source_targets: {[target]: {license: identity(copyright)}},
    source_builds: {'darwin-arm64-macos11': {minimum_macos: '11.0', target: 'aarch64-apple-darwin'}}};
  const sqlitePath = join(sourceRoot, 'packages/python-local-runtime/native/sqlite-component/source.json');
  const cryptoPath = join(sourceRoot, 'packages/python-local-runtime/native/crypto-component/source.json');
  const sr = put(sqlitePath, wire(sqliteRecipe)), cr = put(cryptoPath, wire(cryptoRecipe));
  put(join(sqlitePath, '../NOTICE'), notice); put(join(cryptoPath, '../NOTICE'), cryptoNotice);
  const selected = {...sqliteRecipe, target, deployment_target: null, original_recipe_sha256: sr.sha256,
    process_format: 'ELF64-little-x86-64-shared', provider_binding: 'same original process namespace',
    automatic_initializers: false, component_tls: false};
  const recipeHash = linux ? hash(wire(canonical(selected))) : sr.sha256;
  const library = Buffer.alloc(64); library.write('ELF', 1); library[0] = 0x7f; library[4] = 2; library[5] = 1;
  library.writeUInt16LE(3, 16); library.writeUInt16LE(62, 18);
  if (!linux) {library.writeUInt32LE(0xfeedfacf, 0); library.writeUInt32LE(0x0100000c, 4); library.writeUInt32LE(6, 12);}
  const sqlite: SqliteReceipt = {source_sha: sourceSha, target, compiler_target: 'x86_64-linux-gnu', loaded: false, initialized: false,
    compile: 1, link: 1, elf_machine: 62, automatic_initializers: false, component_tls: false,
    minimum_macos: '11.0', recipe_sha256: recipeHash, stage: {outputs: {NOTICE: identity(notice)}, provider_inputs: providerInputs, selected_process_recipe: selected, original_recipe_sha256: sr.sha256, recipe_sha256: recipeHash, target},
    inputs: {[sqlitePath]: sr}, library: identity(library), notice: identity(notice), system_dependencies: ['libc.so.6']};
  const crypto: CryptoReceipt = {source: sourceSha, target, compiler_target: 'x86_64-linux-gnu', loaded: false, initialized: false,
    providers: 0, inputs: {[cryptoPath]: cr}, recipe: cr, library: identity(library), dependencies: ['libc.so.6'],
    minimum_macos: '11.0', license: identity(copyright),
    static_source: {source: sourceSha, target, loaded: false, providers: 0, profile: cryptoRecipe.source_builds['darwin-arm64-macos11']}};
  for (const [receipt, names] of [
    [sqlite, ['scripts/produce-python-sqlite-component.py', 'packages/python-local-runtime/native/sqlite-component/prepare.py']],
    [crypto, ['scripts/produce-native-crypto-component.py']],
  ] as const) {
    for (const name of [...names, 'scripts/linux_component_headers.py']) receipt.inputs[join(sourceRoot, name)] =
      put(join(sourceRoot, name), Buffer.from(`synthetic source: ${name}\n`));
    receipt.inputs[join(sourceRoot, capacityPath)] = providerInputs[capacityPath];
  }
  if (!linux) {
    const path = join(sourceRoot, darwinCryptoHeader);
    const selectedHeader = put(path, Buffer.from('synthetic command read lifetime header\n'));
    delete crypto.inputs[join(sourceRoot, capacityPath)];
    crypto.inputs[path] = selectedHeader;
    crypto.compiled_inputs = {[path]: selectedHeader};
  }
  for (const [role, receipt] of [['sqlite', sqlite], ['crypto', crypto]] as const) receipt.links =
    `synthetic:\n\t@rpath/libactql_${role}_component.dylib (compatibility version 0.0.0, current version 0.0.0)\n\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1.0.0)\n`;
  crypto.inputs[join(cryptoPath, '../NOTICE')] = identity(cryptoNotice);
  const sqliteReceipt = join(sqliteDirectory, 'process-producer.json'), cryptoReceipt = join(cryptoDirectory, 'producer.json');
  put(sqliteReceipt, wire(sqlite)); put(cryptoReceipt, wire(crypto));
  const extension = linux ? 'so' : 'dylib';
  put(join(sqliteDirectory, `libactql_sqlite_component.${extension}`), library);
  put(join(cryptoDirectory, `libactql_crypto_component.${extension}`), library);
  put(join(sqliteDirectory, 'SQLITE-NOTICE'), notice);
  put(join(cryptoDirectory, 'CRYPTO-NOTICE'), cryptoNotice); put(join(cryptoDirectory, linux ? 'OPENSSL-COPYRIGHT' : 'OPENSSL-LICENSE.txt'), copyright);
  put(join(sourceRoot, 'spec/contracts/actql-aoa.json'), wire({pipeline_registry_file: 'spec/registry.json',
    execution_contracts: {'REL.values': {}, 'ACTQL.expression_fragment/0.1': {}, 'REL.derive.ordered': {}}}));
  put(join(sourceRoot, 'spec/registry.json'), wire({})); put(join(sourceRoot, 'spec/local-check-environment.json'), wire({}));
  for (const name of ['actql-query-acquisition.json', 'actql-query-process-evidence.json']) {
    put(join(sourceRoot, 'spec/contracts', name), readFileSync(new URL(`../spec/contracts/${name}`, import.meta.url)));
  }
  const execute: (tool: string, args: readonly string[], options?: unknown) => string = (tool, args) => {
    if (tool === 'git') return args[0] === 'rev-parse' ? sourceSha + '\n' : '';
    if (!linux) {
      assert.equal(tool, 'otool');
      const name = args.at(-1)!.split('/').at(-1);
      if (args[0] === '-D') return `${args.at(-1)}:\n@rpath/${name}\n`;
      if (args[0] === '-l') return 'cmd LC_BUILD_VERSION\n cmdsize 32\n platform 1\n minos 11.0\n';
      return `${args.at(-1)}:\n\t@rpath/${name} (compatibility version 0.0.0, current version 0.0.0)\n\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1.0.0)\n`;
    }
    assert.equal(tool, 'readelf');
    return args[0] === '-d' ? '(NEEDED) Shared library: [libc.so.6]\n' : 'GLIBC_2.2.5 GLIBC_2.34';
  };
  return {root, options: {sourceSha, sourceRoot, sqliteDirectory, cryptoDirectory, outputDirectory: join(root, 'recipe')},
    execute, put, sqlite, crypto, sqliteReceipt, cryptoReceipt, sqlitePath, cryptoPath, notice, cryptoNotice, copyright};
}

test('Linux recipe preserves originals, both Crypto notices and current default assets', async t => {
  const f = fixture(t), {recipe, path} = assembleNativeLinuxLocalRecipe(f.options, f.execute);
  assert.deepEqual(JSON.parse(readFileSync(path) as unknown as string), recipe);
  assert.equal(recipe.platform, 'linux-x64-gnu'); assert.equal(recipe.sourceSha, sourceSha);
  assert.deepEqual(recipe.assets.map(item => item.role), ['environment', 'registry', 'values', 'fragment', 'ordered', 'result-policy',
    'query', 'query-evidence']);
  assert.deepEqual(readFileSync(recipe.licenses[0].original.path), f.notice);
  assert.deepEqual(readFileSync(recipe.licenses[1].original.path), Buffer.concat([f.copyright, Buffer.from('\n\n'), f.cryptoNotice]));
  assert.deepEqual(readFileSync(join(f.options.outputDirectory, 'sqlite-process-producer.json')), readFileSync(f.sqliteReceipt));
  assert.deepEqual(readFileSync(join(f.options.outputDirectory, 'crypto-producer.json')), readFileSync(f.cryptoReceipt));
  const output = join(f.root, 'runtime'); mkdirSync(output);
  const result = await prepareNativeLocalRuntime(output, recipe, f.execute);
  assert.equal(result.path, 'local-runtime.json');
  assert.deepEqual(JSON.parse(readFileSync(join(f.options.outputDirectory, 'originals.json')) as unknown as string).observations[0].abi, {minimumGlibc: '2.34'});
});

test('the optional Remote HTTP preparation must match the recipe platform before output is created', t => {
  const f = fixture(t);
  const remoteHttpPreparation = join(f.root, 'remote-http/preparation.json');
  f.put(remoteHttpPreparation, wire({source: sourceSha, target: 'darwin-arm64'}));
  assert.throws(() => assembleNativeLinuxLocalRecipe({...f.options, remoteHttpPreparation}, f.execute),
    /HTTP preparation target differs from the selected original/u);
  assert(!existsSync(f.options.outputDirectory));
});

test('wrong source, target, dirty source and incomplete receipts are refused before output', t => {
  const mutations = [
    f => { f.sqlite.source_sha = 'b'.repeat(40); },
    f => { f.crypto.source = 'b'.repeat(40); },
    f => { f.sqlite.target = 'aarch64-unknown-linux-gnu'; },
    f => { f.crypto.target = 'aarch64-apple-darwin'; },
    f => { f.sqlite.link = 0; },
    f => { delete f.sqlite.stage; },
    f => { delete f.sqlite.notice; },
    f => { f.sqlite.notice!.sha256 = 'b'.repeat(64); },
    f => { f.crypto.initialized = true; },
    f => { f.options.sourceSha = 'b'.repeat(40); },
  ] satisfies ((f: ReturnType<typeof fixture>) => void)[];
  for (const mutate of mutations) {
    const f = fixture(t); mutate(f); f.put(f.sqliteReceipt, wire(f.sqlite)); f.put(f.cryptoReceipt, wire(f.crypto));
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute)); assert(!existsSync(f.options.outputDirectory));
  }
  const f = fixture(t);
  assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, (tool, args, options) =>
    tool === 'git' && args[0] === 'status' ? ' M dirty\n' : f.execute(tool, args, options)));
});

test('changed recipes, libraries, notices and missing outputs fail closed', t => {
  for (const filename of ['sqlite/libactql_sqlite_component.so', 'crypto/libactql_crypto_component.so',
    'sqlite/SQLITE-NOTICE', 'crypto/CRYPTO-NOTICE', 'crypto/OPENSSL-COPYRIGHT',
    'source/packages/python-local-runtime/native/sqlite-component/source.json',
    'source/packages/python-local-runtime/native/crypto-component/NOTICE']) {
    const f = fixture(t); f.put(join(f.root, filename), Buffer.from('changed'));
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute)); assert(!existsSync(f.options.outputDirectory));
  }
  for (const filename of ['sqlite/process-producer.json', 'crypto/producer.json', 'crypto/OPENSSL-COPYRIGHT']) {
    const f = fixture(t); rmSync(join(f.root, filename));
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute));
  }
});

test('file, component directory and parent directory symlinks are refused', t => {
  for (const filename of ['sqlite/process-producer.json', 'sqlite/libactql_sqlite_component.so', 'crypto/CRYPTO-NOTICE']) {
    const f = fixture(t), path = join(f.root, filename), saved = join(f.root, 'saved');
    f.put(saved, readFileSync(path)); rmSync(path); symlinkSync(saved, path);
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute));
  }
  const f = fixture(t), alias = join(f.root, 'alias'); symlinkSync(f.options.sqliteDirectory, alias);
  assert.throws(() => assembleNativeLinuxLocalRecipe({...f.options, sqliteDirectory: alias}, f.execute));
  const parent = join(f.root, 'parent'); symlinkSync(f.root, parent);
  assert.throws(() => assembleNativeLinuxLocalRecipe({...f.options, cryptoDirectory: join(parent, 'crypto')}, f.execute));
});

test('actual inspector dependency or ABI disagreement and mutation during observation are refused', t => {
  for (const dynamic of ['(NEEDED) Shared library: [libother.so]\n', '(RUNPATH) Library runpath: [/tmp]\n']) {
    const f = fixture(t);
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, (tool, args, options) =>
      tool === 'readelf' && args[0] === '-d' ? dynamic : f.execute(tool, args, options)));
  }
  const f = fixture(t);
  assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, (tool, args, options) => {
    if (tool === 'readelf') f.put(f.cryptoReceipt, Buffer.from('{}'));
    return f.execute(tool, args, options);
  }));
  assert(!existsSync(f.options.outputDirectory));
});

test('existing output, checkout output and oversized receipt are refused', t => {
  const f = fixture(t); mkdirSync(f.options.outputDirectory);
  assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute));
  assert.throws(() => assembleNativeLinuxLocalRecipe({...f.options, outputDirectory: join(f.options.sourceRoot, 'new')}, f.execute));
  const g = fixture(t); g.put(g.sqliteReceipt, Buffer.alloc(8 * 1024 * 1024 + 1));
  assert.throws(() => assembleNativeLinuxLocalRecipe(g.options, g.execute));
});


test('missing and contradictory guaranteed producer source inputs are refused', t => {
  for (const [role, relative] of [
    ['sqlite', 'packages/python-local-runtime/native/sqlite-component/source.json'],
    ['sqlite', 'scripts/produce-python-sqlite-component.py'],
    ['sqlite', 'packages/python-local-runtime/native/sqlite-component/prepare.py'],
    ['sqlite', 'packages/python-local-runtime/native/pre-root/owned_capacity.h'],
    ['crypto', 'packages/python-local-runtime/native/crypto-component/source.json'],
    ['crypto', 'scripts/produce-native-crypto-component.py'],
    ['crypto', 'packages/python-local-runtime/native/pre-root/owned_capacity.h'],
    ['crypto', 'packages/python-local-runtime/native/crypto-component/NOTICE'],
  ] as const) for (const missing of [true, false]) {
    const f = fixture(t), path = join(f.options.sourceRoot, relative);
    if (missing) delete f[role].inputs[path];
    else f[role].inputs[path] = {...f[role].inputs[path], sha256: 'b'.repeat(64)};
    f.put(f[`${role}Receipt`], wire(f[role]));
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute));
    assert(!existsSync(f.options.outputDirectory));
  }
});

test('SQLite staged source and provider pins must match current original inputs', t => {
  for (const mutate of [
    f => { delete f.sqlite.stage!.outputs.NOTICE; },
    f => { f.sqlite.stage!.outputs.NOTICE.sha256 = 'b'.repeat(64); },
    f => { delete f.sqlite.stage!.provider_inputs; },
    f => { delete f.sqlite.stage!.provider_inputs!['src/platform_native/host_bootstrap/bootstrap_stub.c']; },
    f => { f.sqlite.stage!.provider_inputs!['src/platform_native/host_bootstrap/bootstrap_stub.c'].sha256 = 'b'.repeat(64); },
    f => { f.put(join(f.options.sourceRoot, 'src/platform_native/host_bootstrap/bootstrap_stub.c'), Buffer.from('changed provider source')); },
    f => { f.sqlite.recipe_sha256 = 'b'.repeat(64); },
    f => { f.sqlite.stage!.original_recipe_sha256 = 'b'.repeat(64); },
  ] satisfies ((f: ReturnType<typeof fixture>) => void)[]) {
    const f = fixture(t); mutate(f); f.put(f.sqliteReceipt, wire(f.sqlite));
    assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, f.execute));
    assert(!existsSync(f.options.outputDirectory));
  }
});


test('missing physical glibc ABI and wrong ELF architecture are refused', t => {
  const f = fixture(t);
  assert.throws(() => assembleNativeLinuxLocalRecipe(f.options, (tool, args, options) =>
    tool === 'readelf' && args[0] === '--version-info' ? 'No version information' : f.execute(tool, args, options)));
  const g = fixture(t), path = join(g.options.sqliteDirectory, 'libactql_sqlite_component.so');
  const bytes = readFileSync(path); bytes.writeUInt16LE(183, 18);
  g.sqlite.library = g.put(path, bytes); g.put(g.sqliteReceipt, wire(g.sqlite));
  assert.throws(() => assembleNativeLinuxLocalRecipe(g.options, g.execute));
  assert(!existsSync(g.options.outputDirectory));
});

test('Darwin recipe binds source-built components, actual Mach-O ABI and both original licenses', async t => {
  const f = fixture(t, 'darwin-arm64');
  const {recipe} = assembleNativeLocalRecipe({...f.options, platform: 'darwin-arm64'}, f.execute);
  assert.equal(recipe.sourceSha, sourceSha); assert.equal(recipe.platform, 'darwin-arm64');
  assert.deepEqual(recipe.libraries.map(v => v.name), ['libactql_sqlite_component.dylib', 'libactql_crypto_component.dylib']);
  assert.deepEqual(readFileSync(recipe.licenses[0].original.path), f.notice);
  assert.deepEqual(readFileSync(recipe.licenses[1].original.path), Buffer.concat([f.copyright, Buffer.from('\n\n'), f.cryptoNotice]));
  const output = join(f.root, 'runtime'); mkdirSync(output);
  const metadata = await prepareNativeLocalRuntime(output, recipe, f.execute);
  const runtime: RuntimeProjection = JSON.parse(readFileSync(join(output, metadata.path)) as unknown as string);
  assert.deepEqual(runtime.libraries.map(v => v.abi), [{minimumMacOS: '11.0'}, {minimumMacOS: '11.0'}]);
  assert.deepEqual(runtime.libraries.map(v => v.dependencies), [['/usr/lib/libSystem.B.dylib'], ['/usr/lib/libSystem.B.dylib']]);
});

test('Darwin recipe requires the exact compiled command lifetime header path, size and digest', t => {
  const f = fixture(t, 'darwin-arm64');
  const path = join(f.options.sourceRoot, darwinCryptoHeader);
  const header = f.crypto.compiled_inputs![path];
  const previousPath = join(f.options.sourceRoot, 'packages/python-local-runtime/native/pre-root/owned_capacity.h');
  for (const compiled of [
    undefined,
    {[previousPath]: f.sqlite.inputs[previousPath]},
    {[join(f.root, darwinCryptoHeader)]: header},
    {[path]: {...header, bytes: header.bytes + 1}},
    {[path]: {...header, sha256: 'b'.repeat(64)}},
  ]) {
    f.crypto.compiled_inputs = compiled;
    f.put(f.cryptoReceipt, wire(f.crypto));
    assert.throws(() => assembleNativeLocalRecipe({...f.options, platform: 'darwin-arm64'}, f.execute),
      /Contradictory compiled Crypto input/u);
    assert(!existsSync(f.options.outputDirectory));
  }
});

test('Darwin recipe refuses foreign source/profile, changed license, wrong image and ambient library search', t => {
  for (const mutate of [
    f => {f.crypto.static_source!.source = 'b'.repeat(40);},
    f => {f.crypto.static_source!.target = 'x86_64-unknown-linux-gnu';},
    f => {f.crypto.static_source!.profile.minimum_macos = '26.0';},
    f => {delete f.crypto.static_source;},
    f => {f.sqlite.initialized = true;},
    f => {f.crypto.license.sha256 = 'b'.repeat(64);},
    f => {f.put(join(f.options.cryptoDirectory, 'libactql_crypto_component.dylib'), Buffer.from('not a Mach-O image'));},
  ] satisfies ((f: ReturnType<typeof fixture>) => void)[]) {
    const f = fixture(t, 'darwin-arm64'); mutate(f);
    f.put(f.sqliteReceipt, wire(f.sqlite)); f.put(f.cryptoReceipt, wire(f.crypto));
    assert.throws(() => assembleNativeLocalRecipe({...f.options, platform: 'darwin-arm64'}, f.execute));
    assert(!existsSync(f.options.outputDirectory));
  }
  const f = fixture(t, 'darwin-arm64');
  assert.throws(() => assembleNativeLocalRecipe({...f.options, platform: 'darwin-arm64'}, (tool, args) =>
    tool === 'otool' && args[0] === '-l' ? f.execute(tool, args) + 'cmd LC_RPATH\n' : f.execute(tool, args)));
  assert(!existsSync(f.options.outputDirectory));
});

test('the optional Model HTTP preparation must match the recipe platform before output is created', t => {
  const f = fixture(t);
  const modelHttpPreparation = join(f.root, 'model-http/preparation.json');
  f.put(modelHttpPreparation, wire({source: sourceSha, target: 'darwin-arm64'}));
  assert.throws(() => assembleNativeLinuxLocalRecipe({...f.options, modelHttpPreparation}, f.execute),
    /HTTP preparation target differs from the selected original/u);
  assert(!existsSync(f.options.outputDirectory));
});
