// Compose the existing member, source and Owner readers. The caller obtains
// copy bindings from the ordinary builder and validates the normal artifacts;
// syntax/reference consistency alone never admits a release or runtime result.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {dirname, isAbsolute, relative, resolve, sep} from 'node:path';
import {existsSync, readFileSync, realpathSync} from 'node:fs';
import ts from 'typescript';
import {build} from 'esbuild';
import {isConnectorTestFixture} from './check-connector-dispatch-boundary.mjs';
import {installedInterfaceInventory} from './installed-interface-inventory.mjs';
import {javascriptInterface} from './interface-inventory.mjs';
import {ownerSourcePath, projectOwnerSources} from './interface-owner-source-projection.mjs';
import {rewriteLocalNodePackageImports} from './local-node-package-imports.mjs';
import {initialControlBuiltPolicy, initialControlPolicyModules, linkInitialControlReceiver}
  from './client-bridge-mirrors.mjs';
import {checkedOriginalInterface} from './check-interface-owners.mjs';

import type {BinaryLike} from 'node:crypto';
import type {BuildResult, Metafile, PluginBuild} from 'esbuild';

type Inventory = ReturnType<typeof installedInterfaceInventory>;
type Artifacts = Inventory['artifacts'];
type Binding = {member: string; source: string;
  transform?: 'local-node-public-imports' | 'local-node-initial-control'};
type CorrespondenceOptions = {repository: string; directory: string; source: string;
  bindings: readonly Binding[]; artifacts?: readonly Artifacts[number][]; checkedSource?: object};
type DependencyOptions = {directory: string; modules: readonly {module: string}[];
  artifacts?: readonly Artifacts[number][]; runtimeBindings?: readonly {module: string; targets: readonly string[]}[]};

const inside = (path: string) => typeof path === 'string' && path.length && !isAbsolute(path) &&
  !path.split(/[\\/]/u).includes('..');
const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');

function originalGitInputs(repository: string, source: string) {
  assert.match(source, /^[0-9a-f]{40}$/u);
  const git = (args: readonly string[]) => execFileSync('git', args,
    {cwd: repository, maxBuffer: 16 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe']});
  return {git, blob: (path: string) => git(['show', `${source}:${path}`])};
}

function originalTypeScriptPreparation(repository: string, blob: (path: string) => Buffer) {
  const preparation = new Map<string, string>();
  for (const file of ['tsconfig.base.json', 'tsconfig.tooling.json', 'package-lock.json']) {
    const path = resolve(repository, file), original = blob(file);
    assert(readFileSync(path).equals(original), `Changed TypeScript preparation input: ${file}`);
    preparation.set(path, original.toString('utf8'));
  }
  const lock = JSON.parse(preparation.get(resolve(repository, 'package-lock.json'))!) as
    {packages: Record<string, {version: string}>};
  assert.equal(ts.version, lock.packages['node_modules/typescript'].version,
    'TypeScript emitter differs from the original package lock');
  const readFile = (path: string) => preparation.get(path);
  const file = resolve(repository, 'tsconfig.tooling.json');
  const read = ts.readConfigFile(file, readFile);
  assert(!read.error, 'Invalid original TypeScript preparation config');
  const config = ts.parseJsonConfigFileContent(read.config, {...ts.sys, readFile},
    repository, undefined, file);
  assert(!config.errors.length && config.options.noEmitOnError && !config.options.noEmit &&
    !config.options.emitDeclarationOnly && !config.options.outDir && !config.options.outFile,
  'Expected the canonical in-place TypeScript preparation');
  return config;
}

// Compiled declarations use the same semantic emitter as preparation. Their
// inferred types can depend on imported members, so they cannot be derived by
// independently erasing or transpiling each author.
export function installedDeclarationEmits(repository: string, source: string, members: ReadonlyMap<string, string>) {
  const result = new Map<string, {author: string; sha256: string}>();
  const paths = [...members].filter(([member]) => member.endsWith('.d.mts'));
  if (!paths.length) return result;
  repository = realpathSync(repository);
  const {git, blob} = originalGitInputs(repository, source);
  const tracked = new Map<string, string>();
  for (const entry of git(['ls-tree', '-r', '-z', source]).toString('utf8').split('\0')) {
    const match = /^100(?:644|755) blob ([0-9a-f]{40})\t([\s\S]+)$/u.exec(entry);
    if (match) tracked.set(match[2], match[1]);
  }
  const inputs = new Map<string, string>();
  for (const [member, path] of paths) {
    assert(inside(member) && inside(path) && path.endsWith('.d.mts'), `Invalid installed declaration: ${member}`);
    const stem = path.slice(0, -'.d.mts'.length), author = stem + '.mts';
    if (member !== path || !tracked.has(path)) {
      const runtimeMember = member.slice(0, -'.d.mts'.length) + '.mjs';
      assert.equal(members.get(runtimeMember), stem + '.mjs',
        `Missing original paired runtime: ${member}`);
    }
    if (tracked.has(path)) continue;
    assert(tracked.has(author) && !tracked.has(stem + '.mjs'),
      `Missing original TypeScript author: ${member}`);
    inputs.set(path, author);
  }
  if (!inputs.size) return result;
  const config = originalTypeScriptPreparation(repository, blob);
  assert(config.options.declaration, 'Original TypeScript preparation does not emit declarations');
  const included = new Set(config.fileNames);
  const authors = new Set([...inputs.values()].map(path => resolve(repository, path)));
  for (const author of authors) assert(included.has(author), `Unselected TypeScript package source: ${author}`);
  const host = ts.createCompilerHost(config.options);
  host.getCurrentDirectory = () => repository;
  const dependencyPrefix = 'node_modules' + sep;
  // Resolve and read from the same original inputs. An ignored output must
  // not take precedence over a tracked source in TypeScript path resolution.
  const resolveInput = (filename: string) => {
    if (!ts.sys.fileExists(filename)) return undefined;
    const path = realpathSync(filename), key = relative(repository, path);
    return key.startsWith(dependencyPrefix) || tracked.has(key) ? {path, key} : undefined;
  };
  host.fileExists = filename => resolveInput(filename) !== undefined;
  host.readFile = filename => {
    const input = resolveInput(filename);
    if (!input) return undefined;
    const {path, key} = input;
    const expected = tracked.get(key);
    if (!expected) return ts.sys.readFile(path);
    const bytes = readFileSync(path);
    const actual = createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex');
    assert.equal(actual, expected, `Changed original TypeScript dependency: ${key}`);
    return bytes.toString('utf8').replace(/^\uFEFF/u, '');
  };
  // Keep the configured root order for the declaration authors and tracked
  // declaration inputs. TypeScript loads the authors' transitive imports.
  const roots = config.fileNames.filter(filename => authors.has(filename) ||
    /\.d\.[cm]?ts$/u.test(filename) && tracked.has(relative(repository, filename)));
  const program = ts.createProgram(roots, config.options, host);
  const emitted = program.emit(undefined, (filename, output, bom, _error, files) => {
    const module = relative(repository, filename), author = inputs.get(module);
    if (author === undefined) return;
    assert(files?.some(file => file.fileName === resolve(repository, author)),
      `Foreign emitted declaration author: ${module}`);
    assert(!result.has(module), `Duplicate emitted declaration: ${module}`);
    result.set(module, {author, sha256: digest((bom ? '\uFEFF' : '') + output)});
  }, undefined, true);
  assert(!emitted.emitSkipped, `Cannot derive installed TypeScript declarations:\n${emitted.diagnostics
    .map(item => ts.flattenDiagnosticMessageText(item.messageText, '\n')).join('\n')}`);
  assert.equal(result.size, inputs.size, 'Incomplete installed TypeScript declaration emit');
  return result;
}

// Runtime paths remain package identities. For emitted members, derive the
// expected bytes from the selected Git source and the same compiler options
// as preparation. The working .mjs or .cjs is never an input to this derivation.
export function installedOriginalInputs(repository: string, source: string, selected: readonly string[]) {
  const {git, blob} = originalGitInputs(repository, source);
  const inputs = new Set(selected);
  const runtimeEmit = /\.[cm]js$/u;
  const runtimePaths = [...inputs].filter(path => runtimeEmit.test(path));
  const authoredPath = (path: string) => path.slice(0, -2) + 'ts';
  let tracked: Set<string> | undefined, config: ts.ParsedCommandLine | undefined, included: Set<string> | undefined;
  return (path: string) => {
    assert(inputs.has(path) && inside(path), 'Unselected installed original input');
    try { return {author: path, bytes: blob(path)}; }
    catch (error) {
      if (!runtimeEmit.test(path) || (error as {status?: number}).status !== 128) throw error;
      tracked ??= new Set(git(['--literal-pathspecs', 'ls-tree', '-r', '--name-only', '-z',
        source, '--', ...runtimePaths, ...runtimePaths.map(authoredPath)]).toString('utf8').split('\0'));
      if (tracked.has(path) || !tracked.has(authoredPath(path))) throw error;
    }
    if (!config) {
      config = originalTypeScriptPreparation(repository, blob);
      included = new Set(config.fileNames);
    }
    const authored = authoredPath(path), fileName = resolve(repository, authored);
    assert(included!.has(fileName), `Unselected TypeScript package source: ${authored}`);
    const emitted = ts.transpileModule(blob(authored).toString('utf8'), {
      fileName, compilerOptions: config.options, reportDiagnostics: true,
    });
    assert(!emitted.diagnostics?.some(item => item.category === ts.DiagnosticCategory.Error),
      `Cannot derive installed TypeScript runtime bytes: ${authored}`);
    return {author: authored, bytes: Buffer.from(emitted.outputText)};
  };
}

export function installedInterfaceCorrespondence({repository, directory, source,
  bindings, artifacts = [], checkedSource}: CorrespondenceOptions) {
  assert.match(source, /^[a-f0-9]{40}$/u);
  const byMember = new Map<string, Binding>();
  for (const binding of bindings) {
    assert(inside(binding.member) && inside(binding.source), 'Escaped installed interface binding');
    assert(!byMember.has(binding.member), `Duplicate installed interface binding: ${binding.member}`);
    assert(binding.transform === undefined || binding.transform === 'local-node-public-imports' ||
      binding.transform === 'local-node-initial-control', 'Unknown installed interface transformation');
    if (binding.transform === 'local-node-initial-control') {
      assert(binding.source === binding.member && initialControlPolicyModules.some(path => path === binding.source),
        'Unregistered installed initial control receiver');
    }
    byMember.set(binding.member, binding);
  }
  for (const artifact of artifacts) assert.equal(artifact.sourceSha, source,
    `Foreign installed interface artifact source: ${artifact.module}`);
  const installed = installedInterfaceInventory(directory, {artifacts});
  const selected = installed.modules.map(module => {
    const binding = byMember.get(module.module);
    assert(binding, `Unbound installed authored interface: ${module.module}`);
    return binding.source;
  });
  const commands = selected.filter(path => !/\.[^/]+$/u.test(path));
  // The same checker already retains the original parsed model. Keep the
  // existing source eligibility and compare its hash with actual Git bytes
  // below before using it for installed correspondence.
  const original = checkedSource ? selected.filter(path => ownerSourcePath(path, commands))
    .map(path => checkedOriginalInterface(repository, path, checkedSource)) : selected.length ? projectOwnerSources(repository,
    {source, base: source, paths: selected, all: true,
      commands}).modules : [];
  const bySource = new Map(original.map(module => [module.module, module]));
  const originalInput = installedOriginalInputs(repository, source, selected);
  const actual = installed.modules.map(module => {
    const binding = byMember.get(module.module)!, input = bySource.get(binding.source);
    assert(input, `Missing original authored interface: ${binding.source}`);
    const {bytes} = originalInput(binding.source);
    if (checkedSource) assert.equal(input.sha256, digest(bytes),
      `Changed checked original source interface: ${binding.source}`);
    let expected: Buffer = bytes;
    if (binding.transform === 'local-node-public-imports') {
      expected = Buffer.from(rewriteLocalNodePackageImports(bytes.toString('utf8'), binding.source));
    } else if (binding.transform === 'local-node-initial-control') {
      expected = linkInitialControlReceiver(bytes, initialControlBuiltPolicy(repository));
    }
    assert.equal(module.sha256, digest(expected), `Changed installed interface bytes: ${module.module}`);
    // The linked policy adds private operations. Check the complete linked
    // interface while preserving the independently checked authored wrapper.
    const expectedInterface = binding.transform === 'local-node-initial-control'
      ? javascriptInterface(expected.toString('utf8')) : input;
    assert.deepEqual(module.exports, input.exports, `Changed installed interface exports: ${module.module}`);
    assert.deepEqual(module.operations, expectedInterface.operations, `Changed installed interface operations: ${module.module}`);
    assert.deepEqual((module as {compilerFields?: readonly string[]}).compilerFields ?? [],
      expectedInterface.compilerFields ?? [], `Changed installed compiler representation: ${module.module}`);
    assert(!(input as {unresolvedSyntax?: readonly string[]}).unresolvedSyntax?.length,
      `Unresolved interface syntax: ${input.module}`);
    return input;
  });
  return {qualification: 'installed/source correspondence only; not release or runtime admission',
    source, package: installed.name, modules: actual.length, artifacts: installed.artifacts};
}


// Resolve real installed files with the existing packaging resolver. Compiled
// members are exact, already admitted artifact references, never parsed helpers.
export async function assertInstalledDependencyClosure({directory, modules, artifacts = [], runtimeBindings = []}: DependencyOptions) {
  const root = realpathSync(directory), compiled = new Set(artifacts.map(value => resolve(root, value.module)));
  const inside = (path: string) => !isAbsolute(relative(root, path)) && !relative(root, path).startsWith('..');
  // Declaration files retain their full syntax/source/Owner correspondence,
  // but do not emit runtime code. Actual value imports still use the resolver
  // below, so this cannot exempt a runtime dependency on a declaration file.
  const entries = modules.filter(value => !/(?:\.pyi?|\.d\.[cm]?ts)$/u.test(value.module))
    .map(value => resolve(root, value.module));
  for (const binding of runtimeBindings) for (const specifier of binding.targets) {
    if (!specifier.startsWith('.')) continue;
    const path = resolve(dirname(resolve(root, binding.module)), specifier);
    assert(inside(path) && existsSync(path), `Missing installed runtime dependency: ${binding.module}`);
    if (!compiled.has(path) && !entries.includes(path)) entries.push(path);
  }
  if (!entries.length) return {modules: 0, qualification: 'no-JavaScript-installed-members'};
  let graph: BuildResult<{metafile: true}>;
  try {
    graph = await build({absWorkingDir: root, entryPoints: entries, bundle: true, packages: 'external',
      platform: 'node', format: 'esm', target: 'node22', write: false, metafile: true,
      outdir: resolve(root, '.unused-interface-dependency-graph'), logLevel: 'silent',
      plugins: [{name: 'original-installed-compiled-members', setup(builder: PluginBuild) {
        builder.onResolve({filter: /^\./}, argument => {
          const path = resolve(dirname(argument.importer), argument.path);
          if (compiled.has(path)) return {path, external: true};
        });
      }}]});
  } catch (failure) {
    if ((failure as {errors?: {text: string}[]}).errors?.length && (failure as {errors: {text: string}[]}).errors.every(value => /^Could not resolve /u.test(value.text))) {
      assert.fail('Unresolved installed interface dependency');
    }
    throw failure;
  }
  for (const path of Object.keys(graph.metafile.inputs)) {
    const actual = realpathSync(resolve(root, path)), module = relative(root, actual);
    assert(inside(actual), `Escaped installed interface dependency: ${module}`);
    assert(!isConnectorTestFixture(module) && !/(?:\.test|_test|_wbtest)\./u.test(module),
      `Test authority in installed interface dependency: ${module}`);
  }
  return {modules: Object.keys(graph.metafile.inputs).length,
    qualification: 'actual installed dependency closure; not product execution'};
}

// Validate the actual bundled graph, not the SDK's private module inventory.
// Generated pure codecs may grow inside these two lightweight packages.
export function assertRemoteBrowserDependencyBoundary(metadata: Pick<Metafile, 'inputs' | 'outputs'>) {
  const inputs = Object.entries(metadata.inputs), outputs = Object.values(metadata.outputs);
  assert(inputs.length && outputs.length, 'Remote browser bundle graph must be nonempty');
  assert(inputs.some(([path]) => path.replaceAll('\\', '/') ===
    'node_modules/@actql/sdk/index.mjs'), 'Remote browser SDK entry is missing');
  for (const [path, input] of inputs) {
    const normalized = path.replaceAll('\\', '/');
    const match = /^node_modules\/@actql\/(?:sdk|client-wire)\/(.+)$/u.exec(normalized);
    assert(match, `Remote browser dependency outside SDK/client-wire: ${path}`);
    const parts = match[1].split('/');
    assert(parts.every(part => part && !['.', '..', 'node_modules', '_build', 'native'].includes(part)) &&
      !/(?:^|\/)Core\.[cm]?js$|\.(?:node|wasm|core|mi|rsp|dylib|so|dll)$/iu.test(match[1]),
    `Remote browser compiled/runtime dependency: ${path}`);
    assert(Array.isArray(input.imports) && input.imports.every(value => !value.external),
      `Remote browser external input import: ${path}`);
  }
  assert(outputs.every(output => Array.isArray(output.imports) && output.imports.length === 0),
    'Remote browser bundle must have no remaining imports');
}
