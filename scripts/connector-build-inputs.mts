// Build-time references to explicitly supplied, already verified packages.
// The caller owns package acquisition, integrity and stable input placement.
// These snapshots are not a new manifest, identity or runtime authority.
import {lstatSync, readFileSync, realpathSync} from 'node:fs';
import {dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {tokens, reviewedEsmModuleOptionEnd, readPackageCompilerInputOptions} from './portable-core.mjs';
import {checkHostBundle, checkHostProfiles} from './connector-host-bundles.mjs';

import type {UncheckedComputeManifest} from './connector-compute-bundles.mjs';

type ModulePin = {namespace: string; version: string; root: string};
type NpmPin = {name: string; version: string; root: string};
type SelectedConnector = {name: string; package?: string; module?: string; directory: string; revision?: string};
type UncheckedConfiguration = {target: unknown; modules: ModulePin[]; packages?: NpmPin[];
  host: string; connectors: SelectedConnector[]};
type ModuleOwner = ModulePin & {source: string; sourceRoot: string;
  dependencies: Record<string, string>; kind?: string};
type ModuleMetadata = {name?: string; version?: string; source?: string; supported_targets?: string;
  dependencies: Record<string, string>; [key: string]: unknown};
type ManifestInputs = {compute?: UncheckedComputeManifest;
  node?: {strategy: {module: string; export: string}};
  host?: {installation?: {providerBundle?: unknown}}};
type ConnectorEntry = {name: string; namespace: string; root: string; sourceRoot: string;
  directory: string; manifests: ManifestInputs; compute?: string; node?: string; host?: string; revision?: string};
type HostEntry = ReturnType<typeof checkHostBundle> & {namespace: string; sourceRoot: string;
  providerPackage?: string; providerPackagePath?: string};

const coreNamespace = 'actql/actql';
const identifier = (value: unknown) => typeof value === 'string' && /^[a-z][a-z0-9_]*$/.test(value);
const namespace = (value: unknown) => typeof value === 'string' &&
  /^[a-z][a-z0-9_-]*(?:\/[a-z][a-z0-9_-]*)+$/.test(value);
const version = (value: unknown) => typeof value === 'string' &&
  /^(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.test(value);
const contains = (parent: string, child: string) => {
  const path = relative(parent, child);
  return path === '' || !isAbsolute(path) && path !== '..' && !path.startsWith('..' + sep);
};
const record = (value: unknown) => value !== null && typeof value === 'object' && !Array.isArray(value);
const shape = (value: unknown, required: readonly string[], optional: readonly string[] = []) => record(value) &&
  required.every(key => Object.hasOwn(value as object, key)) &&
  Object.keys(value as object).every(key => required.includes(key) || optional.includes(key));
const freeze = <T,>(value: T): T => {
  if (record(value) || Array.isArray(value)) {
    for (const child of Object.values(value as object)) freeze(child);
    Object.freeze(value);
  }
  return value;
};

function relativePath(value: unknown, allowRoot = false) {
  if (allowRoot && value === '.') return value;
  if (typeof value !== 'string' ||
      !/^[A-Za-z0-9_.-]+(?:\/[A-Za-z0-9_.-]+)*$/.test(value) ||
      value.split('/').some(part => part === '.' || part === '..')) {
    throw new Error('Invalid build input relative path');
  }
  return value;
}

function stat(path: string) {
  try { return lstatSync(path); }
  catch (error) {
    if ((error as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
    throw error;
  }
}

function ownedPath(root: string, path: string, kind: 'file' | 'directory', optional?: false): string;
function ownedPath(root: string, path: string, kind: 'file' | 'directory', optional: true): string | undefined;
function ownedPath(root: string, path: string, kind: 'file' | 'directory', optional = false) {
  relativePath(path, kind === 'directory');
  let current = root;
  const parts = path === '.' ? [] : path.split('/');
  for (let index = 0; index <= parts.length; index++) {
    if (index) current = join(current, parts[index - 1]);
    const info = stat(current);
    if (info === undefined && optional && index === parts.length) return undefined;
    const directory = index < parts.length || kind === 'directory';
    if (!info || info.isSymbolicLink() ||
        !(directory ? info.isDirectory() : info.isFile()) || realpathSync(current) !== current) {
      throw new Error(`Missing, aliased or nonregular build input: ${current}`);
    }
  }
  return current;
}

function supportsJS(value: string | undefined, label: string) {
  if (value === undefined) return;
  const targets = /^(?:js|wasm|wasm-gc|native)$/.test(value) ? [value]
    : /^(?:\+(?:js|wasm|wasm-gc|native))+$/.test(value) ? value.slice(1).split('+') : [];
  if (!targets.length || new Set(targets).size !== targets.length) {
    throw new Error(`Unsupported target metadata: ${label}`);
  }
  if (!targets.includes('js')) throw new Error(`Incompatible JS target: ${label}`);
}

function reader(source: string, label: string) {
  const list = tokens(source);
  let index = 0;
  return {
    done: () => index === list.length,
    peek: (value: string) => list[index]?.value === value,
    takeReviewedModuleOption() {
      const end = reviewedEsmModuleOptionEnd(list, index);
      if (end === undefined) return false;
      index = end;
      return true;
    },
    take(kind: ReturnType<typeof tokens>[number]['kind'], value?: string) {
      const token = list[index++];
      if (!token || token.kind !== kind || (value !== undefined && token.value !== value)) {
        throw new Error(`Unsupported build metadata syntax: ${label}`);
      }
      return token.value;
    },
  };
}

function moduleMetadata(root: string) {
  if (stat(join(root, 'moon.mod.json'))) throw new Error('Unsupported or ambiguous module metadata');
  const path = ownedPath(root, 'moon.mod', 'file');
  const input = reader(readFileSync(path, 'utf8'), path);
  const result: ModuleMetadata = {dependencies: {}};
  const fields = new Set(['name', 'version', 'source', 'supported_targets',
    'preferred_target', 'license', 'readme', 'repository', 'description']);
  let reviewedEsm = false;
  while (!input.done()) {
    if (input.peek('options')) {
      if (reviewedEsm || !input.takeReviewedModuleOption()) {
        throw new Error('Unsupported or duplicate module metadata: options');
      }
      reviewedEsm = true;
      continue;
    }
    const key = input.take('word');
    if (key === 'import') {
      input.take('symbol', '{');
      while (!input.peek('}')) {
        const pin = input.take('string');
        const at = pin.lastIndexOf('@');
        const name = pin.slice(0, at), pinnedVersion = pin.slice(at + 1);
        if (at < 0 || !namespace(name) || !version(pinnedVersion) ||
            Object.hasOwn(result.dependencies, name)) throw new Error('Invalid or duplicate module dependency pin');
        result.dependencies[name] = pinnedVersion;
        if (!input.peek('}')) input.take('symbol', ',');
      }
      input.take('symbol', '}');
    } else if (fields.has(key) && !Object.hasOwn(result, key)) {
      input.take('symbol', '=');
      result[key] = input.take('string');
    } else throw new Error(`Unsupported or duplicate module metadata: ${key}`);
  }
  return result;
}

// Inspect only the selected package's metadata. The compiler still owns
// parsing and type checking; no transitive source discovery happens here.
export function packageMetadata(path: string) {
  const input = reader(readFileSync(path, 'utf8'), path);
  const imports = [], productionImports = [];
  let target;
  let targets: ReturnType<typeof readPackageCompilerInputOptions>['targets'] = null, nativeStubs: string[] | null = null, optionsSeen = false;
  while (!input.done()) {
    const jsWhitebox = input.peek('#');
    if (jsWhitebox) {
      input.take('symbol', '#');
      input.take('word', 'cfg');
      input.take('symbol', '(');
      input.take('word', 'target');
      input.take('symbol', '=');
      input.take('string', 'js');
      input.take('symbol', ')');
    }
    const directive = input.take('word', jsWhitebox ? 'import' : undefined);
    if (directive === 'supported_targets') {
      if (target !== undefined) throw new Error('Duplicate package target metadata');
      input.take('symbol', '=');
      target = input.take('string');
    } else if (directive === 'import') {
      const first = imports.length;
      input.take('symbol', '{');
      while (!input.peek('}')) {
        imports.push(input.take('string'));
        if (input.peek('@')) { input.take('symbol', '@'); input.take('word'); }
        if (!input.peek('}')) input.take('symbol', ',');
      }
      input.take('symbol', '}');
      if (jsWhitebox || input.peek('for')) {
        input.take('word', 'for');
        const scope = input.take('string');
        if (scope !== 'wbtest' && (jsWhitebox || scope !== 'test')) throw new Error('Unsupported package import scope');
      } else productionImports.push(...imports.slice(first));
    } else if (directive === 'options') {
      if (optionsSeen) throw new Error('UnknownManifestOptions: duplicate options');
      optionsSeen = true;
      ({targets, nativeStubs} = readPackageCompilerInputOptions(input));
    } else if (directive === 'pkgtype') {
      input.take('symbol', '('); input.take('word', 'kind'); input.take('symbol', ':');
      if (!['executable', 'foreign_library', 'library'].includes(input.take('string'))) {
        throw new Error('Unsupported package kind');
      }
      if (input.peek(',')) input.take('symbol', ',');
      input.take('symbol', ')');
    } else if (directive === 'formatter') {
      input.take('symbol', '('); input.take('word', 'ignore'); input.take('symbol', ':');
      input.take('symbol', '[');
      while (!input.peek(']')) {
        input.take('string');
        if (!input.peek(']')) input.take('symbol', ',');
      }
      input.take('symbol', ']');
      if (input.peek(',')) input.take('symbol', ',');
      input.take('symbol', ')');
    } else throw new Error(`Unsupported package metadata: ${directive}`);
  }
  supportsJS(target, path);
  // Inspect the actual files under this same package owner, never an absolute,
  // parent-traversing, symlinked or unowned build input. No C is compiled here.
  for (const file of nativeStubs ?? []) ownedPath(dirname(path), file, 'file');
  return {imports, productionImports, targets,
    ...(nativeStubs === null ? {} : {nativeStubs})};
}

export function resolveConnectorBuildInputs(configuration: UncheckedConfiguration) {
  if (!shape(configuration, ['target', 'modules', 'host', 'connectors'], ['packages']) ||
      configuration.target !== 'js' || !Array.isArray(configuration.modules) ||
      !Array.isArray(configuration.connectors)) throw new Error('Invalid Connector build inputs');
  const modules = new Map<string, ModuleOwner>();
  for (const pin of configuration.modules) {
    if (!shape(pin, ['namespace', 'version', 'root']) || !namespace(pin.namespace) ||
        !version(pin.version) || typeof pin.root !== 'string' || !isAbsolute(pin.root)) {
      throw new Error('Invalid explicit module pin');
    }
    if (pin.namespace === 'moonbitlang/core' || pin.namespace.startsWith('moonbitlang/core/')) {
      throw new Error('Compiler standard library cannot be supplied or shadowed');
    }
    const root = resolve(pin.root);
    if (modules.has(pin.namespace) || [...modules.values()].some(module =>
      contains(module.root, root) || contains(root, module.root) ||
      module.namespace.startsWith(pin.namespace + '/') ||
      pin.namespace.startsWith(module.namespace + '/'))) throw new Error('Duplicate or overlapping module ownership');
    ownedPath(root, '.', 'directory');
    const metadata = moduleMetadata(root);
    if (metadata.name !== pin.namespace || metadata.version !== pin.version) {
      throw new Error(`Module identity mismatch: ${pin.namespace}`);
    }
    supportsJS(metadata.supported_targets, pin.namespace);
    const source = metadata.source ?? '.';
    const sourceRoot = ownedPath(root, source, 'directory');
    modules.set(pin.namespace, freeze({...pin, root, source, sourceRoot,
      dependencies: metadata.dependencies}));
  }
  // A Source-only JS package contributes the same checked Host manifest and
  // adapter graph. It has no MoonBit namespace, package or compiler imports.
  // Keep explicit pinned package ownership in this original resolver.
  const npmOwners = new Set();
  if (configuration.packages !== undefined && !Array.isArray(configuration.packages)) {
    throw new Error('Invalid explicit npm Connector packages');
  }
  for (const pin of configuration.packages ?? []) {
    if (!shape(pin, ['name', 'version', 'root']) ||
        typeof pin.name !== 'string' || !/^@[a-z0-9_-]+\/[a-z0-9_-]+$/u.test(pin.name) ||
        !version(pin.version) || typeof pin.root !== 'string' || !isAbsolute(pin.root)) {
      throw new Error('Invalid explicit npm Connector pin');
    }
    const root = resolve(pin.root);
    if (modules.has(pin.name) || [...modules.values()].some(owner =>
      contains(owner.root, root) || contains(root, owner.root))) {
      throw new Error('Duplicate or overlapping npm Connector ownership');
    }
    const metadata = JSON.parse(readFileSync(ownedPath(root, 'package.json', 'file'), 'utf8'));
    const core = modules.get(coreNamespace);
    if (!core) throw new Error('An explicit Core is required');
    const hostPackage = JSON.parse(readFileSync(ownedPath(core.root,
      'packages/local-node/package.json', 'file'), 'utf8'));
    if (metadata.name !== pin.name || metadata.version !== pin.version || metadata.type !== 'module' ||
        !shape(metadata.peerDependencies, [hostPackage.name]) ||
        metadata.peerDependencies[hostPackage.name] !== hostPackage.version ||
        metadata.dependencies !== undefined || metadata.scripts !== undefined) {
      throw new Error('npm Connector identity or Host dependency mismatch');
    }
    if (stat(join(root, 'moon.mod')) || stat(join(root, 'moon.mod.json'))) {
      throw new Error('Ambiguous npm and MoonBit Connector ownership');
    }
    npmOwners.add(pin.name);
    modules.set(pin.name, freeze({namespace: pin.name, version: pin.version, root,
      source: '.', sourceRoot: root, dependencies: {}, kind: 'npm'}));
  }
  const host = modules.get(configuration.host), core = modules.get(coreNamespace);
  if (!host || !core || host === core || npmOwners.has(host.namespace)) throw new Error('A separate explicit Host module and Core are required');
  for (const module of modules.values()) {
    for (const [name, pinnedVersion] of Object.entries(module.dependencies)) {
      if (!modules.has(name) || modules.get(name)!.version !== pinnedVersion) {
        throw new Error(`Missing or mismatched declared module dependency: ${module.namespace} -> ${name}`);
      }
    }
  }
  const checked = new Set(), checking = new Set();
  const checkGraph = (name: string): void => {
    if (checking.has(name)) throw new Error('Cyclic module dependency graph');
    if (checked.has(name)) return;
    checking.add(name);
    for (const dependency of Object.keys(modules.get(name)!.dependencies)) checkGraph(dependency);
    checking.delete(name); checked.add(name);
  };
  for (const name of modules.keys()) checkGraph(name);
  const canImport = (from: string, to: string) => {
    if (!modules.has(from) || (from !== to && !Object.hasOwn(modules.get(from)!.dependencies, to))) {
      throw new Error(`Undeclared module dependency: ${from} -> ${to}`);
    }
  };
  canImport(host.namespace, coreNamespace);
  const ownerOf = (name: string) => {
    if (!namespace(name)) throw new Error('Invalid package identifier');
    const owner = [...modules.values()].find(module =>
      name === module.namespace || name.startsWith(module.namespace + '/'));
    if (!owner) throw new Error(`Unavailable package namespace: ${name}`);
    return owner;
  };
  const resolvePackage = (name: string, fromNamespace = host.namespace) => {
    const owner = ownerOf(name);
    canImport(fromNamespace, owner.namespace);
    const suffix = name.slice(owner.namespace.length + 1);
    const directory = ownedPath(owner.sourceRoot, suffix || '.', 'directory');
    if (stat(join(directory, 'moon.pkg.json'))) throw new Error('Unsupported or ambiguous package metadata');
    const path = ownedPath(directory, 'moon.pkg', 'file');
    const metadata = packageMetadata(path);
    for (const imported of metadata.imports) {
      if (!namespace(imported)) throw new Error('Invalid package dependency identifier');
      // The standard library is supplied by the pinned compiler toolchain.
      if (imported.startsWith('moonbitlang/core/')) continue;
      canImport(owner.namespace, ownerOf(imported).namespace);
    }
    // Pass the original manifest, including targets/nativeStubs, to the compiler.
    // No target expression selects files here or rewrites its import closure.
    return path;
  };
  const resolveFile = (name: string, path: string) => {
    const module = modules.get(name);
    if (!module) throw new Error(`Unavailable module namespace: ${name}`);
    return ownedPath(module.root, path, 'file');
  };
  const outputPath = (path: string) => {
    relativePath(path);
    ownedPath(host.root, '.', 'directory');
    const parts = path.split('/');
    let current = host.root;
    for (let index = 0; index < parts.length; index++) {
      current = join(current, parts[index]);
      const info = stat(current);
      if (info === undefined) break;
      if (info.isSymbolicLink() || realpathSync(current) !== current ||
          !(index === parts.length - 1 ? info.isFile() : info.isDirectory())) {
        throw new Error(`Aliased or invalid Host output: ${current}`);
      }
    }
    return join(host.root, path);
  };
  const entries: ConnectorEntry[] = [], computeEntries: {name: string; manifest: UncheckedComputeManifest; packagePrefix: string}[] = [],
    nodeEntries: {name: string; modulePath: string; symbol: string; compute: UncheckedComputeManifest}[] = [],
    hostEntries: HostEntry[] = [], names = new Set<string>();
  for (const selected of configuration.connectors) {
    const npm = Object.hasOwn(selected ?? {}, 'package');
    const ownerName = (npm ? selected.package : selected.module)!;
    if (!shape(selected, ['name', npm ? 'package' : 'module', 'directory'], ['revision']) ||
        !identifier(selected.name) || names.has(selected.name) || !modules.has(ownerName) ||
        npm !== npmOwners.has(ownerName)) {
      throw new Error('Invalid or duplicate Connector selection');
    }
    names.add(selected.name);
    const module = modules.get(ownerName)!;
    if (!npm) canImport(host.namespace, module.namespace);
    if (module === host) throw new Error('Connector implementation must be separate from Host composition');
    const pending = Object.keys(core.dependencies), visited = new Set();
    while (pending.length) {
      const name = pending.pop()!;
      if (name === module.namespace) throw new Error('Core cannot depend on a selected external Connector');
      if (visited.has(name)) continue;
      visited.add(name);
      pending.push(...Object.keys(modules.get(name)!.dependencies));
    }
    const directory = ownedPath(module.root, selected.directory, 'directory');
    const entry: ConnectorEntry = {name: selected.name, namespace: module.namespace,
      root: module.root, sourceRoot: module.sourceRoot, directory, manifests: {}};
    for (const role of ['compute', 'node', 'host'] as const) {
      const path = ownedPath(directory, `${role}-bundle.json`, 'file', true);
      if (path === undefined) continue;
      entry[role] = path;
      entry.manifests[role] = JSON.parse(readFileSync(path, 'utf8'));
      if (!record(entry.manifests[role])) throw new Error(`Invalid ${role} bundle manifest`);
    }
    if (!Object.keys(entry.manifests).length) throw new Error('Missing selected Connector manifest');
    if (npm && (entry.compute !== undefined || entry.node !== undefined ||
        entry.manifests.host?.installation?.providerBundle !== undefined)) {
      throw new Error('npm-only Connector cannot select a MoonBit contribution');
    }
    if (entry.manifests.host !== undefined) {
      let providerPackagePath;
      const checkedHost = checkHostBundle(module.root, selected.name, entry.host!, {
        manifest: entry.manifests.host,
        resolveProviderPackage: bundle => {
          providerPackagePath = resolvePackage(`${module.namespace}/${bundle}`);
          return providerPackagePath;
        },
        resolveFile: path => resolveFile(module.namespace, path),
      });
      if (selected.revision !== undefined && selected.revision !== checkedHost.revision) {
        throw new Error('Host Connector identity mismatch');
      }
      hostEntries.push({...checkedHost, namespace: module.namespace, root: module.root,
        sourceRoot: module.sourceRoot,
        ...(checkedHost.providerBundle === undefined ? {} : {
          providerPackage: `${module.namespace}/${checkedHost.providerBundle}`, providerPackagePath})});
      entry.revision = checkedHost.revision;
    } else if (selected.revision !== undefined) {
      throw new Error('Connector revision requires an existing Host declaration');
    }
    const compute = entry.manifests.compute;
    if (compute !== undefined) {
      const packagePrefix = module === core ? `${coreNamespace}/connectors/${selected.name}` : module.namespace;
      if (typeof compute.package !== 'string' ||
          !(compute.package === packagePrefix || compute.package.startsWith(packagePrefix + '/'))) {
        throw new Error('Compute package does not belong to its Connector');
      }
      const results = compute.dispatch_result === 'Unit' ? []
        : Array.isArray(compute.dispatch_result) ? compute.dispatch_result : [compute.dispatch_result];
      const references = [compute.package, ...[
        compute.dispatch_error, compute.estimate_error, ...results,
        compute.managed_dispatch_result, compute.managed_start_result, compute.managed_start_error,
      ].filter(value => value !== undefined).map(value => value?.package)];
      for (const name of references) {
        resolvePackage(name, module.namespace);
        canImport(host.namespace, ownerOf(name).namespace);
      }
      computeEntries.push({name: selected.name, manifest: compute, packagePrefix});
    }
    if (entry.manifests.node !== undefined) {
      const node = entry.manifests.node;
      if (!compute || !shape(node, ['strategy']) ||
          !shape(node.strategy, ['module', 'export']) ||
          typeof node.strategy.module !== 'string' || !node.strategy.module.endsWith('.mjs') ||
          typeof node.strategy.export !== 'string' || !/^[A-Za-z_]\w*$/.test(node.strategy.export)) {
        throw new Error('Invalid Node strategy contribution');
      }
      if (module === core &&
          node.strategy.module !== `adapters/connectors/${selected.name}/node/strategy-bundle.mjs` &&
          !/^adapters\/[a-z0-9_-]+\/strategy-bundle\.mjs$/.test(node.strategy.module)) {
        throw new Error('Node strategy does not belong to its Connector');
      }
      nodeEntries.push({name: selected.name,
        modulePath: resolveFile(module.namespace, node.strategy.module),
        symbol: node.strategy.export, compute});
    }
    entries.push(entry);
  }
  checkHostProfiles(hostEntries);
  return freeze({target: 'js', host, coreRoot: core.root,
    modules: [...modules.values()], entries, computeEntries, nodeEntries, hostEntries,
    resolvePackage, packagePath: resolvePackage, resolveFile, outputPath});
}
