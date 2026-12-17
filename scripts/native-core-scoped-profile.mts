// Explicit selected-provider test tooling. Preparation is neither a physical
// acquisition, a test result nor a Native artifact/installation authority.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFileSync, spawnSync, type ExecFileSyncOptionsWithStringEncoding} from 'node:child_process';
import {accessSync, constants, existsSync, lstatSync, mkdirSync, readFileSync, realpathSync,
  renameSync, symlinkSync, writeFileSync} from 'node:fs';
import {basename, delimiter, dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {nativeCoreCArguments, nativeCoreCObjectCommands, runNativeCoreCCommands} from './native-core-c-compiler.mjs';
import {parseCommands} from './verification-actions.mjs';

type ScopedCInput = ({source: string; output: string; mode: 'compile' | 'link'}
  | {source: string; output: string; mode: 'object-link'; args: readonly string[]; linksProvider: boolean})
  & {linksPinnedSqlite?: true};
type ControlMember = {path: string; bytes: number; sha256: string};
type PinnedSqlite = {gitlink: string; library: ControlMember; header: ControlMember};
type StockFileControl = {slots: number; stockFileControlBytes?: number; recipe: ControlMember; header: ControlMember};
export type ScopedCPlan = {
  repository: string; moonHome: string; sourceDirectory: string; profile: string | undefined;
  target: string | undefined; inputs: readonly ScopedCInput[];
  componentProviderOwner: ReturnType<typeof nativeCoreComponentProviderOwner>;
  stockFileControl?: StockFileControl;
  pinnedSqlite?: PinnedSqlite;
};
type OriginalIdentity = {bytes: number; sha256: string};
type ScopedRuntimeRecipe = {inputs: Array<OriginalIdentity & {root: string; path: string; output: string}>};
type PreparationRecord = {
  target: string; status: string; installed_supplier: boolean; required_defines: string[];
  required_source_parameters?: string[]; recipe_sha256: string; patch_sha256: string;
  outputs: Record<string, OriginalIdentity>;
};
export type ScopedProfileOptions = {
  env?: NodeJS.ProcessEnv; platform?: NodeJS.Platform; arch?: NodeJS.Architecture;
  execute?: (command: string, args: readonly string[], options: ExecFileSyncOptionsWithStringEncoding) => string;
  profile?: string; linuxStockFileSlots?: number; softwareDirectory?: string;
  sqliteArchive?: string;
};

const scopedRuntimeRecipe = new URL('../packages/python-local-runtime/native/pre-root/scoped-read-source.json', import.meta.url);

function nativeCoreScopedRuntimeOriginals(raw: Buffer) {
  const manifest = JSON.parse(raw.toString('utf8')) as ScopedRuntimeRecipe;
  const selected = new Map<string, OriginalIdentity>();
  for (const input of manifest.inputs) {
    if (input.root !== 'moonbit' || !input.path.startsWith('lib/runtime/')) continue;
    const name = basename(input.path);
    assert(/^lib\/runtime\/[a-zA-Z0-9_-]+\.c$/u.test(input.path) && input.output === name &&
      !selected.has(name) && Number.isSafeInteger(input.bytes) && input.bytes > 0 && input.bytes <= 2 * 1024 * 1024 &&
      /^[0-9a-f]{64}$/u.test(input.sha256), 'Invalid or duplicate MoonBit runtime original');
    selected.set(name, {bytes: input.bytes, sha256: input.sha256});
  }
  assert(selected.size > 0, 'No MoonBit runtime originals');
  return selected;
}
const cSource = (value: string) => /\.(?:c|cc|cpp|cxx)$/u.test(value);
const allocator = '-DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC';
const profiles = new Set(['runtime-values', 'scoped-review-values']);
const targets = new Map([['darwin-arm64', 'aarch64-apple-darwin'],
  ['linux-arm64', 'aarch64-unknown-linux-gnu'], ['linux-x64', 'x86_64-unknown-linux-gnu']]);
const linuxDefinitions = (target: string) => ['_GNU_SOURCE', 'ACTQL_NATIVE_OWNED_LINUX_PROCESS_DOMAIN',
  ...(target === 'x86_64-unknown-linux-gnu' ? ['ACTQL_NATIVE_LINUX_X64_BUNDLE_ENTRY'] : [])];
const identity = (bytes: Uint8Array) => ({bytes: bytes.length,
  sha256: createHash('sha256').update(bytes).digest('hex')});
const canonicalSource = (root: string, value: string) => resolve(root, value);
const providerOwner = new URL('./produce-native-remote-scoped-runtime.py', import.meta.url);
const pinnedSqliteStub = '.mooncakes/mizchi/sqlite/stub.c';

// The existing producer owns this closed import surface. Read only its literal
// tuple, never evaluate Python or maintain a second driftable list of ports.
export function parseNativeCoreComponentProviderExports(source: string) {
  assert.equal([...source.matchAll(/^LOCAL_COMPONENT_PROVIDER_EXPORTS\b/gmu)].length, 1,
    'One literal component-provider export owner required');
  const tuple = /^LOCAL_COMPONENT_PROVIDER_EXPORTS = \(\n((?:    '[A-Za-z_][A-Za-z0-9_]*',\n)+)\)$/mu.exec(source);
  assert(tuple, 'Component-provider exports must be an identifier-only literal tuple');
  const symbols = [...tuple[1].matchAll(/'([A-Za-z_][A-Za-z0-9_]*)'/gu)].map(match => match[1]);
  assert.equal(new Set(symbols).size, symbols.length, 'Duplicate component-provider export');
  return symbols;
}

export function nativeCoreComponentProviderOwner() {
  const bytes = readFileSync(providerOwner);
  return {path: fileURLToPath(providerOwner), ...identity(bytes),
    symbols: parseNativeCoreComponentProviderExports(bytes.toString('utf8'))};
}

function componentProviderLinkArguments(target: string, symbols: readonly string[]) {
  const prefix = target === 'aarch64-apple-darwin'
    ? '-Wl,-exported_symbol,_' : '-Wl,--export-dynamic-symbol=';
  return symbols.map(symbol => prefix + symbol);
}

function requireOriginalProviderExports(args: readonly string[]) {
  assert(!args.some(value => /(?:rdynamic|export[-_]dynamic|exported[-_]symbols?|dynamic[-_]list)/u.test(value) ||
    /(?:^|,)(?:-E|--export-all-symbols)(?:,|$)/u.test(value)),
    'Do not replace original component-provider exports');
}

function generatedTestLink(root: string, source: string, output: string) {
  const path = relative(root, source).split('\\').join('/');
  return /^_build\/(?:[^/]+\/)*native\/(?:debug|release)\/test\/.+\.(?:internal|whitebox|blackbox)_test\.c$/u.test(path) &&
    output === source.slice(0, -2) + '.exe';
}

const splitTestObject = (source: string) =>
  join(dirname(source), '__moonbit_link_core__', basename(source, '.c') + '.o');

function scopedArchiveOperands(command: string, args: readonly string[]): readonly string[] | undefined {
  if (basename(command) === 'libtool' && args.includes('-static')) {
    const output = args.indexOf('-o');
    return output >= 0 ? args.slice(output + 1) : undefined;
  }
  if (basename(command) === 'moon' && args[0] === 'tool' && args[1] === 'archive' && args[2] === '--output') {
    assert(args[4] === '--' && args[5] !== undefined && basename(args[5]) === 'ar',
      'Invalid original Moon archive operation');
    const operands = scopedArchiveOperands(args[5], args.slice(6));
    assert(operands && args[3] === operands[0], 'Original Moon archive outputs must agree');
    return operands;
  }
  if (basename(command) === 'ar') {
    if (args.slice(0, 3).join(' ') === '-r -c -s') return args.slice(3);
    if (/^(?:rcs|crs|cq|qc)$/u.test(args[0] ?? '')) return args.slice(1);
  }
  return undefined;
}

const scopedLinkArguments = (root: string, args: readonly string[]) =>
  args.map(value => !value.startsWith('-') && /\.(?:a|o|exe)$/u.test(value)
    ? resolve(root, value) : value);

export function nativeCoreScopedInputs(root: string, plan: string, moonHome: string,
  runtimeOriginals = nativeCoreScopedRuntimeOriginals(readFileSync(scopedRuntimeRecipe))) {
  const inputs: ScopedCInput[] = [];
  const archives = new Map<string, readonly string[]>();
  const objectLinks: {source: string; output: string; args: readonly string[]}[] = [];
  const directLinks = new Map<string, readonly string[]>();
  for (const line of plan.split('\n')) {
    const parsed = parseCommands(line);
    if (parsed.reason !== null) {
      assert(!(line.includes(' -o ') && /\.(?:c|cc|cpp|cxx)(?:\s|['"]|$)/u.test(line)),
        'Unparsed scoped C command');
      continue;
    }
    for (const {argv} of parsed.commands) {
      if (basename(argv[0]) === 'moonc') continue;
      const args = argv.slice(1).map(value => value.replaceAll('${MOON_HOME}', moonHome)
        .replaceAll('$MOON_HOME', moonHome));
      const archive = scopedArchiveOperands(argv[0], args);
      if (archive) {
        const [output, ...members] = archive.map(value => resolve(root, value));
        assert(output && members.length > 0 && !archives.has(output) &&
          new Set(members).size === members.length, 'Invalid or duplicate original scoped archive');
        archives.set(output, members);
        continue;
      }
      if (!args.some(cSource)) {
        const output = resolve(root, args[args.indexOf('-o') + 1] ?? '.');
        const source = output.slice(0, -4) + '.c';
        if (!generatedTestLink(root, source, output)) continue;
        assert.equal(args.filter(value => value === '-o').length, 1, 'One original scoped object-link output');
        assert(!args.includes('-c'), 'Original scoped object-link cannot compile');
        objectLinks.push({source, output, args: scopedLinkArguments(root, args)});
        continue;
      }
      const sources = args.filter(cSource);
      assert.equal(sources.length, 1, 'One original scoped C source per command');
      assert.equal(args.filter(value => value === '-o').length, 1, 'One scoped output');
      const output = args[args.indexOf('-o') + 1];
      assert(output, 'Missing scoped C output');
      assert(args.filter(value => value === '-c').length <= 1, 'One original compile-only selection');
      const mode = args.includes('-c') ? 'compile' : 'link';
      const input: ScopedCInput = {source: canonicalSource(root, sources[0]), output: resolve(root, output), mode};
      assert(mode !== 'link' || generatedTestLink(root, input.source, input.output),
        'Only original generated test executable links may select component exports');
      if (mode === 'link') directLinks.set(input.output, scopedLinkArguments(root, args));
      inputs.push(input);
    }
  }
  assert(inputs.length > 0, 'No scoped C inputs');
  const providers = inputs.filter(value => value.source === join(root,
    'src/platform_native/host_bootstrap/bootstrap_stub.c'));
  assert.equal(providers.length, 1, 'Exactly one original scoped provider');
  const sqlite = inputs.find(input => input.mode === 'compile' && input.source === join(root, pinnedSqliteStub));
  // Moon carries the external stub archive into the link but omits its
  // package-level linker flags. Use the actual archive membership.
  const linksPinnedSqlite = (args: readonly string[]) =>
    sqlite !== undefined && args.some(value => value === sqlite.output || archives.get(value)?.includes(sqlite.output));
  for (const input of inputs) {
    if (linksPinnedSqlite(directLinks.get(input.output) ?? [])) input.linksPinnedSqlite = true;
  }
  for (const link of objectLinks) {
    const object = splitTestObject(link.source);
    const objects = link.args.filter(value => value.endsWith('.o'));
    const libraries = link.args.filter(value => value.endsWith('.a'));
    assert(objects.length === 2 && objects.includes(object) &&
      objects.includes(join(moonHome, 'lib/libmoonbitrun.o')) &&
      inputs.some(input => input.mode === 'compile' && input.source === link.source && input.output === object),
    'Scoped object-link requires its original generated test object and allocator');
    assert(new Set(libraries).size === libraries.length &&
      libraries.every(library => library === join(moonHome, 'lib/libbacktrace.a') || archives.has(library)),
    'Scoped object-link requires its original archives');
    const provider = providers[0].output;
    const boundArchives = libraries.filter(library => archives.get(library)?.includes(provider));
    assert(boundArchives.length <= 1 && boundArchives.every(library =>
      library === join(dirname(provider), 'libhost_bootstrap.a')),
      'Scoped provider is in its own original archive');
    inputs.push({...link, mode: 'object-link', linksProvider: boundArchives.length === 1,
      ...(linksPinnedSqlite(link.args) ? {linksPinnedSqlite: true} : {})});
  }
  assert.equal(new Set(inputs.map(value => value.output)).size, inputs.length,
    'Duplicate scoped C or object-link output');
  for (const input of inputs) {
    const executable = input.source.slice(0, -2) + '.exe';
    if (input.mode === 'compile' && input.output === splitTestObject(input.source) &&
        generatedTestLink(root, input.source, executable)) {
      assert(objectLinks.some(link => link.output === executable),
        'Missing original scoped object-link for its generated test object');
    }
  }
  const runtimeRoot = join(moonHome, 'lib/runtime');
  const runtimes = inputs.filter(value => value.source.startsWith(runtimeRoot + '/'));
  assert.equal(runtimes.length, runtimeOriginals.size, 'One compile per original runtime source');
  assert(runtimes.every(value => value.mode === 'compile' && dirname(value.source) === runtimeRoot),
    'Only direct original runtime source compiles are admitted');
  assert.deepEqual(new Set(runtimes.map(value => basename(value.source))), new Set(runtimeOriginals.keys()),
    'Keep the complete original runtime compilation inputs');
  return inputs;
}

function pinnedSqliteMember(config: ScopedCPlan, name: 'library' | 'header') {
  const member = config.pinnedSqlite?.[name];
  assert(member, 'Scoped pinned SQLite requires the original static archive preparation');
  assert.deepEqual(identity(readFileSync(member.path)), {bytes: member.bytes, sha256: member.sha256},
    'Original scoped SQLite input changed');
  return member.path;
}

const withoutSystemSqlite = (args: readonly string[]) => args.filter(value => value !== '-lsqlite3');

function selectPinnedSqliteLink(config: ScopedCPlan, input: ScopedCInput, args: readonly string[]) {
  return input.linksPinnedSqlite
    ? [...withoutSystemSqlite(args), pinnedSqliteMember(config, 'library')] : args;
}

export function nativeCoreScopedCArguments(config: ScopedCPlan, args: readonly string[]) {
  assert(profiles.has(config.profile!), 'Unknown Native Core allocation profile');
  assert([...targets.values()].includes(config.target!), 'Unknown original scoped target');
  const sources = args.filter(cSource);
  if (sources.length === 0) {
    const output = resolve(config.repository, args[args.indexOf('-o') + 1] ?? '.');
    const input = config.inputs.find(value => value.output === output);
    assert(input?.mode === 'object-link' && generatedTestLink(config.repository, input.source, output),
      'Scoped object-link output is outside the original Moon plan');
    assert.deepEqual(scopedLinkArguments(config.repository, args), input.args,
      'Scoped object-link arguments changed from the original Moon plan');
    assert.deepEqual(config.componentProviderOwner, nativeCoreComponentProviderOwner(),
      'Original component-provider export owner changed');
    requireOriginalProviderExports(args);
    return [...selectPinnedSqliteLink(config, input, args), ...(input.linksProvider
      ? componentProviderLinkArguments(config.target!, config.componentProviderOwner.symbols) : [])];
  }
  assert.equal(sources.length, 1, 'One original scoped C source per invocation');
  assert.equal(args.filter(value => value === '-o').length, 1, 'One scoped C output');
  const source = canonicalSource(config.repository, sources[0]);
  const output = resolve(config.repository, args[args.indexOf('-o') + 1]);
  const input = config.inputs.find(value => value.source === source && value.output === output);
  assert(input, 'C input/output is outside the original scoped Moon plan');
  assert(args.filter(value => value === '-c').length <= 1, 'Duplicate compile-only selection');
  assert.equal(input.mode, args.includes('-c') ? 'compile' : 'link',
    'Original scoped compile/link mode changed');
  assert.deepEqual(config.componentProviderOwner, nativeCoreComponentProviderOwner(),
    'Original component-provider export owner changed');
  // These are selected only by this same closed owner, never from a caller's
  // broad, duplicate, replacement or target-incompatible export option.
  requireOriginalProviderExports(args);
  if (input.mode === 'link') assert(generatedTestLink(config.repository, source, output),
    'Only original generated test executable links may select component exports');
  assert(args.filter(value => value.startsWith('-DMOONBIT_ALLOCATOR=')).every(value => value === allocator),
    'Scoped tests retain the original mimalloc selection');
  assert(!args.some(value => /^-[DU]ACTQL_(?:SCOPED_READ_|RUNTIME_MANAGED_VALUES|BOOTSTRAP_IMPORT_PROVIDER|NATIVE_LINUX_|NATIVE_OWNED_LINUX_|BUNDLE_STOCK_FILE_CONTROL_BYTES)/u.test(value)),
    'Do not replace a preselected provider profile');
  const selected = nativeCoreCArguments(config.repository, args).map(value =>
    value === sources[0] && dirname(source) === join(config.moonHome, 'lib/runtime')
      ? join(config.sourceDirectory, basename(source)) : value);
  const prefix = ['-I' + config.sourceDirectory, '-DACTQL_SCOPED_READ_ALLOCATOR',
    ...(config.profile === 'runtime-values' ? ['-DACTQL_RUNTIME_MANAGED_VALUES=1'] : [])];
  if (source === join(config.repository, pinnedSqliteStub)) {
    prefix.push('-I' + dirname(pinnedSqliteMember(config, 'header')));
  }
  if (config.target !== 'aarch64-apple-darwin') {
    assert([...targets.values()].includes(config.target!), 'Unknown original scoped target');
    const control = config.stockFileControl;
    assert(control && control.slots > 0 && Number.isSafeInteger(control.slots),
      'Original Linux test control required');
    for (const member of [control.recipe, control.header]) {
      assert.deepEqual(identity(readFileSync(member.path)), {bytes: member.bytes, sha256: member.sha256},
        'Original Linux test control changed');
    }
    prefix.push(...linuxDefinitions(config.target!).map(value => '-D' + value),
      '-include', control.header.path);
  }
  if (source === join(config.repository, 'src/platform_native/host_bootstrap/bootstrap_stub.c')) {
    prefix.push('-DACTQL_SCOPED_READ_PROVIDER=' + JSON.stringify(join(config.sourceDirectory, 'owned_capacity.c')));
  }
  // Empty internal/blackbox harnesses may not link the provider at all.
  // Export only the original provider that this exact executable consumes;
  // Darwin otherwise treats each absent export as an undefined symbol.
  const provider = config.inputs.find(value => value.source === join(config.repository,
    'src/platform_native/host_bootstrap/bootstrap_stub.c'));
  const linksProvider = input.mode === 'link' && provider &&
    args.some(value => resolve(config.repository, value) === provider.output);
  return [...prefix, ...selectPinnedSqliteLink(config, input, selected), ...(linksProvider
    ? componentProviderLinkArguments(config.target!, config.componentProviderOwner.symbols) : [])];
}

// Decompose only after the existing full Scoped command admission. All original
// profile definitions/headers compile into the object; owned exports stay on its
// fresh link. Unknown generated-C flags keep the original combined compiler call.
export function nativeCoreScopedCObjectCommands(config: ScopedCPlan, compiler: string, args: readonly string[], object?: string) {
  const selected = nativeCoreScopedCArguments(config, args);
  if (config.target !== 'aarch64-apple-darwin' || !args.some(cSource)) return;
  const plan = nativeCoreCObjectCommands(config.repository, compiler, args, object);
  if (!plan) return;
  const output = resolve(config.repository, args[args.indexOf('-o') + 1]);
  const pinnedLink = config.inputs.find(input => input.output === output)?.linksPinnedSqlite;
  const originalBase = nativeCoreCArguments(config.repository, args);
  const base = pinnedLink ? withoutSystemSqlite(originalBase) : originalBase;
  const offset = selected.findIndex((_, index) => base.every((value, item) => selected[index + item] === value));
  assert(offset >= 0, 'Original generated Scoped command required');
  return {...plan, compile: [...selected.slice(0, offset), ...plan.compile],
    link: [...(pinnedLink ? withoutSystemSqlite(plan.link) : plan.link), ...selected.slice(offset + base.length)]};
}

// Only compiler-information queries may bypass the closed source/output plan.
export function runNativeCoreScopedCompiler(configPath: string, kind: string, args: readonly string[]) {
  const config: ScopedCPlan & {compilers: Record<string, string>} = JSON.parse(readFileSync(configPath, 'utf8'));
  assert(Object.hasOwn(config.compilers, kind), 'Unknown scoped compiler role');
  const information = args.length > 0 && args.every(value =>
    ['--version', '-v', '-dumpmachine', '-dumpversion', '-print-search-dirs'].includes(value));
  const selected = information ? args : nativeCoreScopedCArguments(config, args);
  const started = performance.now();
  const result = information ? spawnSync(config.compilers[kind], selected, {stdio: 'inherit'})
    : runNativeCoreCCommands(config.repository, config.compilers[kind], selected,
      object => nativeCoreScopedCObjectCommands(config, config.compilers[kind], args, object));
  try {
    console.error('ACTQL_NATIVE_CI_PHASE ' + JSON.stringify({phase: 'scoped-c-compiler',
      profile: config.profile, operation: information ? 'information' : args.includes('-c') ? 'compile' : 'link',
      milliseconds: Math.round(performance.now() - started),
      succeeded: !result.error && !result.signal && result.status === 0}));
  } catch { /* Timing diagnostics never replace the original compiler result. */ }
  if (result.error) throw result.error;
  if (result.signal) process.kill(process.pid, result.signal);
  process.exitCode = result.status ?? 1;
}

export function prepareNativeCoreScopedProfile(repository: string, scratch: string, args: readonly string[], {
  env = process.env, platform = process.platform, arch = process.arch,
  execute = execFileSync, profile = 'runtime-values', linuxStockFileSlots, softwareDirectory, sqliteArchive,
}: ScopedProfileOptions = {}) {
  assert(profiles.has(profile), 'Unknown Native Core allocation profile');
  const target = targets.get(`${platform}-${arch}`);
  assert(target, 'Unsupported scoped Core test target');
  if (platform === 'linux') {
    assert(Number.isSafeInteger(linuxStockFileSlots) && linuxStockFileSlots! > 0 && linuxStockFileSlots! <= 65536,
      'An explicit finite diagnostic Linux stock-File control is required');
  } else assert.equal(linuxStockFileSlots, undefined, 'Linux control cannot select another target');
  assert.equal(env.MOON_CC, undefined, 'Keep an explicit Moon compiler profile authoritative');
  assert(env.MOON_HOME, 'Explicit pinned Moon toolchain required');
  assert(env.MOONBIT_ALLOCATOR === undefined || env.MOONBIT_ALLOCATOR === 'mimalloc',
    'Scoped tests require the original mimalloc profile');
  assert(!args.some(value => value === '--target-dir' || value.startsWith('--target-dir=') ||
    ['--dry-run', '--outline', '--build-only'].includes(value)), 'Scoped preparation owns its distinct target directory');
  assert.equal(args.filter(value => value === '--target').length, 1, 'One explicit Native target required');
  assert.equal(args[args.indexOf('--target') + 1], 'native', 'Original Native test target required');
  repository = realpathSync(repository); scratch = realpathSync(scratch);
  assert(relative(repository, scratch).startsWith('_build/'), 'Scoped scratch must be owned under repository/_build');
  const moonHome = realpathSync(env.MOON_HOME);
  const directory = join(scratch, 'native-core-scoped-profile');
  mkdirSync(directory, {mode: 0o700});
  let retireSoftware: (() => void) | undefined;
  if (softwareDirectory !== undefined) {
    assert.equal(softwareDirectory, join(repository, '_build/native-core-scoped/compiler-software', profile),
      'Only the original profile software directory may be selected');
    let existingParent = dirname(softwareDirectory);
    while (!existsSync(existingParent)) existingParent = dirname(existingParent);
    assert.equal(realpathSync(existingParent), existingParent,
      'Actual software directory required, never a path alias');
    mkdirSync(dirname(softwareDirectory), {recursive: true, mode: 0o700});
    assert.equal(realpathSync(dirname(softwareDirectory)), dirname(softwareDirectory),
      'Actual software directory required, never a path alias');
    mkdirSync(softwareDirectory, {mode: 0o700});
    const original = lstatSync(softwareDirectory);
    let retired = false;
    retireSoftware = () => {
      if (retired) return;
      const current = lstatSync(softwareDirectory);
      assert(current.isDirectory() && !current.isSymbolicLink() &&
        current.dev === original.dev && current.ino === original.ino,
      'Keep the original software directory owner; never retire its replacement');
      renameSync(softwareDirectory, join(directory, 'retired-software'));
      retired = true;
    };
  }
  try {
  const sourceDirectory = join(softwareDirectory ?? directory, 'derived-read-source');
  const prepare = join(repository, 'packages/python-local-runtime/native/pre-root/prepare_scoped_read.py');
  const record: PreparationRecord = JSON.parse(execute('python3', [prepare, '--moonbit', moonHome,
    '--destination', sourceDirectory, ...(platform === 'linux' ? ['--target', target] : [])], {cwd: repository, env, encoding: 'utf8',
    timeout: 60000, maxBuffer: 2 * 1024 ** 2}));
  assert.equal(record.target, target);
  assert.equal(record.status, 'review-source-only');
  assert.equal(record.installed_supplier, false);
  const runtimeRecipe = readFileSync(scopedRuntimeRecipe);
  assert.equal(record.recipe_sha256, identity(runtimeRecipe).sha256, 'Prepared runtime recipe changed');
  const runtimeOriginals = nativeCoreScopedRuntimeOriginals(runtimeRecipe);
  for (const [name, original] of runtimeOriginals) {
    assert.deepEqual(record.outputs[name], original, 'Prepared original runtime source changed: ' + name);
  }
  assert.deepEqual(record.required_defines,
    ['MOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_MIMALLOC', 'ACTQL_SCOPED_READ_ALLOCATOR',
      ...(platform === 'linux' ? linuxDefinitions(target) : [])]);
  let stockFileControl: StockFileControl | undefined;
  if (platform === 'linux') {
    assert.deepEqual(record.required_source_parameters, ['ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS']);
    // This test-owned finite table is explicit diagnostic input, never the
    // Local command's initial-control envelope or an installed capacity claim.
    // The x64 provider already checks its actual 24-byte record and 8-byte
    // entry with C static assertions. Retain that check against this test's
    // exact finite extent; do not borrow the Local command's 4096-byte page.
    const extent = target === 'x86_64-unknown-linux-gnu'
      ? {stockFileControlBytes: linuxStockFileSlots! * 24 + 8} : {};
    const recipe = Buffer.from(JSON.stringify({kind: 'private-native-core-stock-file-control',
      target, slots: linuxStockFileSlots, ...extent}) + '\n');
    const header = Buffer.from('#define ACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS ' + linuxStockFileSlots + '\n' +
      (extent.stockFileControlBytes === undefined ? ''
        : '#define ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES ' + extent.stockFileControlBytes + '\n'));
    const member = (name: string, bytes: Uint8Array) => {
      const path = join(directory, name); writeFileSync(path, bytes, {flag: 'wx'});
      return {path, ...identity(bytes)};
    };
    stockFileControl = {slots: linuxStockFileSlots!, ...extent,
      recipe: member('stock-file-control.json', recipe), header: member('stock-file-control.h', header)};
  } else assert.equal(record.required_source_parameters, undefined);
  // Keep test-only O0 recognition in the existing owner: its pattern is rooted
  // under _build, while this fresh target remains separate from default Core.
  const targetDirectory = join(softwareDirectory ?? directory, 'target');
  mkdirSync(targetDirectory);
  const selectedEnv = {...env, MOON_HOME: moonHome, MOONBIT_NEW_NATIVE: '0'};
  const locate = (name: string) => execute('/bin/sh', ['-c', 'command -v "$1"', 'scoped-compiler', name],
    {env, encoding: 'utf8', timeout: 5000}).trim();
  const cc = locate('cc'), cxx = locate('c++');
  const compilers: Record<string, string> = {'cc': cc, 'c++': cxx};
  if (env.CC !== undefined) compilers['package-cc'] = locate(env.CC);
  if (env.CXX !== undefined) compilers['package-c++'] = locate(env.CXX);
  for (const compiler of Object.values(compilers)) {
    assert(compiler && !/[\n\r]/u.test(compiler), 'One selected original compiler path');
    accessSync(compiler, constants.X_OK);
  }
  const companion = join(dirname(cc), 'ar'); accessSync(companion, constants.X_OK);
  const plan = execute(join(moonHome, 'bin/moon'), ['test', ...args,
    '--target-dir', targetDirectory, '--dry-run'], {cwd: repository, env: selectedEnv,
    encoding: 'utf8', timeout: 60000, maxBuffer: 16 * 1024 ** 2});
  const inputs = nativeCoreScopedInputs(repository, plan, moonHome, runtimeOriginals);
  let pinnedSqlite: PinnedSqlite | undefined;
  if (inputs.some(input => input.source === join(repository, pinnedSqliteStub))) {
    assert(sqliteArchive, 'The original SQLite source archive is required by the Scoped Moon plan');
    const sdk = platform === 'darwin' ? realpathSync(execute('xcrun', ['--sdk', 'macosx', '--show-sdk-path'],
      {cwd: repository, env, encoding: 'utf8', timeout: 5000}).trim()) : undefined;
    const prepared = execute('python3', [join(repository, 'scripts/pinned_sqlite_dependency.py'),
      'native-archive', '--archive', realpathSync(sqliteArchive), '--destination', directory,
      '--clang', realpathSync(cc), '--archiver', realpathSync(companion),
      ...(sdk ? ['--sdk', sdk] : [])],
    {cwd: repository, env: selectedEnv, encoding: 'utf8', timeout: 120000});
    pinnedSqlite = JSON.parse(prepared) as PinnedSqlite;
    const expectedGitlink = execute('git',
      ['rev-parse', 'HEAD:packages/sqlite-binding/vendor/sqlite'],
      {cwd: repository, env, encoding: 'utf8', timeout: 5000}).trim();
    assert.equal(pinnedSqlite.gitlink, expectedGitlink, 'Scoped binding requires the original Git link');
  }
  const configPath = join(directory, 'compiler-inputs.json');
  const componentProviderOwner = nativeCoreComponentProviderOwner();
  const config = {repository, moonHome, sourceDirectory, targetDirectory, inputs,
    compilers, profile, target, componentProviderOwner, ...(stockFileControl ? {stockFileControl} : {}),
    ...(pinnedSqlite ? {pinnedSqlite} : {})};
  writeFileSync(configPath, JSON.stringify(config, null, 2) + '\n', {flag: 'wx'});
  const bin = join(directory, 'bin'); mkdirSync(bin);
  for (const kind of Object.keys(compilers)) writeFileSync(join(bin, kind),
    '#!' + process.execPath + '\nimport(' + JSON.stringify(import.meta.url) +
    ').then(m=>m.runNativeCoreScopedCompiler(' + JSON.stringify(configPath) + ',' +
    JSON.stringify(kind) + ',process.argv.slice(2)));\n', {mode: 0o700, flag: 'wx'});
  symlinkSync(realpathSync(companion), join(bin, 'ar'));
  const environment = {...selectedEnv, PATH: bin + delimiter + env.PATH,
    CC: join(bin, env.CC === undefined ? 'cc' : 'package-cc'),
    CXX: join(bin, env.CXX === undefined ? 'c++' : 'package-c++')};
  return {environment, targetDirectory, ...(retireSoftware ? {retireSoftware} : {}), compilerInputs: {
    qualification: 'selected-provider compiler inputs only; no test execution or artifact authority',
    configPath, sourceDirectory, inputs, profile, componentProviderOwner, recipeSha256: record.recipe_sha256,
    patchSha256: record.patch_sha256, target: record.target,
    ...(pinnedSqlite ? {pinnedSqlite} : {}),
    ...(softwareDirectory ? {softwareDirectory, retiredSoftwareDirectory: join(directory, 'retired-software')} : {}),
    ...(stockFileControl ? {stockFileControl} : {}),
  }};
  } catch (error) {
    try { retireSoftware?.(); }
    catch (retirement) {
      throw new AggregateError([error, retirement], 'Scoped preparation failed with software retirement pending', {cause: error});
    }
    throw error;
  }
}
