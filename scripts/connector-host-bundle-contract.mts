// Shared build-time Host declarations; no runtime discovery or provider imports.
import {readFileSync, existsSync, lstatSync, realpathSync} from 'node:fs';
import {basename, dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {validInstalledEffectIdentityProfile, validInstalledResponseHeaders}
  from '../adapters/host-common/installed-connector-declaration.mjs';
import {readConnectorBundle} from './connector-manifest-selection.mjs';
import type {BuiltinSourceDeclaration} from './connector-manifest-selection.mjs';

// Unchecked manifest and resolved-input views; the original semantic/file
// ownership guards below, not these types, admit each declaration.
type EntryDeclaration = import('../packages/local-node/index.d.ts').InstalledConnectorEntry;
type IdentityProfile = NonNullable<NonNullable<EntryDeclaration['effect']>['identityProfile']>;
type SectionInput = {profileVersion?: unknown; module?: unknown; exports?: unknown; identityProfile?: unknown; compiled?: unknown};
type ManifestInput = {installation?: {registration?: unknown; revision?: unknown;
  providerBundle?: unknown; responseHeaders?: unknown; source?: SectionInput | null;
  effect?: SectionInput | null; assets?: unknown} | null};
export type HostSection = {profileVersion: string; module: string; exports: Record<string, string>;
  modulePath?: string; identityProfile?: IdentityProfile; compiled?: true};
export type HostEntry = {name: string; registration: string; revision: string; providerBundle?: string;
  responseHeaders: string[]; assets: string[]; root?: string; source?: HostSection; effect?: HostSection;
  assetSources?: {path: string; sourcePath: string}[]};
type HostOptions = {manifest?: unknown; resolveProviderPackage?: (path: string) => string;
  resolveFile?: (path: string) => string};

// Installed Host bindings. A connector that the standard Host can install
// for Source and/or Effect declares, in its own `connector-bundle.json`, the Host profile
// version it answers to, the module exporting its installation entries, its
// registration/revision, its compiled provider bundle and the response
// header names its drivers read. The common Host selects one entry by the
// installed profile's version; it never branches on a provider name.
const hostBundleKeys = ['installation'];
const installationKeys = ['registration', 'responseHeaders', 'revision'];
const optionalInstallationKeys = ['assets', 'effect', 'providerBundle', 'source'];
const sourceKeys = ['exports', 'module', 'profileVersion'];
const sourceExports = ['check', 'identityParts', 'load', 'publish'];
const requiredSourceExports = ['check', 'identityParts', 'load'];

const sameKeys = (value: unknown, keys: readonly string[]) => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join() === keys.join();

const safeRelativePath = (value: unknown): value is string => typeof value === 'string' &&
  /^[A-Za-z0-9_.-]+(?:\/[A-Za-z0-9_.-]+)*$/.test(value) &&
  value.split('/').every(part => part !== '.' && part !== '..');

function ownedFile(root: string, path: unknown, invalid: () => unknown) {
  if (!safeRelativePath(path)) throw invalid();
  let current = resolve(root);
  const parts = path.split('/');
  for (let index = 0; index < parts.length; index++) {
    current = join(current, parts[index]);
    if (!existsSync(current)) throw invalid();
    const info = lstatSync(current);
    if (info.isSymbolicLink() ||
        !(index === parts.length - 1 ? info.isFile() : info.isDirectory())) throw invalid();
  }
  return current;
}

export function moduleSpecifier(output: string, path: string) {
  const value = relative(dirname(output), path);
  if (isAbsolute(value)) throw new Error('UnsupportedExternalModuleVolume');
  const encoded = value.split(sep).map(part =>
    encodeURIComponent(part).replaceAll('%40', '@')).join('/');
  return encoded.startsWith('./') || encoded.startsWith('../') ? encoded : './' + encoded;
}

// An explicit resolver passes its already-read declaration and owned path
// resolvers. Both layouts use these same semantic checks.
export function checkHostBundle(root: string, name: string, path: string, options: HostOptions = {}): HostEntry {
  const manifest = (Object.hasOwn(options, 'manifest')
    ? options.manifest : readConnectorBundle(path).host) as ManifestInput | null | undefined;
  const invalid = (reason: string) => new Error(`Invalid Host bundle manifest (${reason}): ${path}`);
  const declaredKeys = manifest?.installation !== null && typeof manifest?.installation === 'object'
    ? Object.keys(manifest!.installation!) : [];
  if (!sameKeys(manifest, hostBundleKeys) ||
      !sameKeys(Object.fromEntries(declaredKeys.filter(key => !optionalInstallationKeys.includes(key))
        .map(key => [key, true])), installationKeys) ||
      declaredKeys.some(key => !installationKeys.includes(key) && !optionalInstallationKeys.includes(key))) {
    throw invalid('keys');
  }
  const {registration, revision, providerBundle, responseHeaders, source, effect, assets = []} = manifest!.installation!;
  if (source === undefined && effect === undefined) throw invalid('Host roles');
  if (registration !== name || !/^[a-z][a-z0-9_]*$/.test(name)) throw invalid('registration');
  if (typeof revision !== 'string' || !new RegExp(`^${name}/\\d+\\.\\d+$`).test(revision)) throw invalid('revision');
  if (providerBundle !== undefined) {
    if (typeof providerBundle !== 'string' ||
        !new RegExp(`^connectors/${name}/[a-z][a-z0-9_]*$`).test(providerBundle)) throw invalid('providerBundle');
    const bundlePackage = options.resolveProviderPackage === undefined
      ? join(root, 'src', providerBundle, 'moon.pkg')
      : options.resolveProviderPackage(providerBundle);
    if (!existsSync(bundlePackage)) throw invalid('providerBundle package');
    const bundleManifest = readFileSync(bundlePackage, 'utf8');
    if (!/^supported_targets = "js"$/m.test(bundleManifest) ||
        !/pkgtype\(kind: "foreign_library"\)/.test(bundleManifest)) throw invalid('providerBundle kind');
  }
  if (!validInstalledResponseHeaders(responseHeaders)) throw invalid('responseHeaders');
  const checkSection = (section: SectionInput | null | undefined, label: 'source' | 'effect'): HostSection => {
    const prefix = label === 'source' ? '' : `${label} `;
    const {identityProfile, ...rest} = section ?? {};
    if (label === 'effect' && identityProfile !== undefined) {
      if (!validInstalledEffectIdentityProfile(identityProfile)) {
        throw invalid('effect identityProfile');
      }
      section = rest;
    }
    const compiled = label === 'effect' && Object.hasOwn(section ?? {}, 'compiled');
    if (!sameKeys(section, compiled ? ['compiled'] : sourceKeys)) throw invalid(`${label} keys`);
    const declared = (compiled ? section!.compiled : section) as SectionInput;
    if (compiled && (providerBundle === undefined || !sameKeys(declared, ['ports', 'profileVersion']))) {
      throw invalid('effect compiled provider bundle');
    }
    if (typeof declared.profileVersion !== 'string' ||
        !/^actql-installed-[a-z0-9-]+\/0\.1$/.test(declared.profileVersion)) throw invalid(`${prefix}profileVersion`);
    const module = compiled ? (declared as {ports?: unknown}).ports : declared.module;
    if (typeof module !== 'string' ||
        !module.startsWith(`adapters/connectors/${name}/host/`) ||
        !/\.mjs$/.test(module) || !safeRelativePath(module) ||
        !existsSync(join(root, module))) throw invalid(`${prefix}module`);
    const modulePath = options.resolveFile === undefined
      ? ownedFile(root, module, () => invalid(`${prefix}module`))
      : options.resolveFile(module);
    const moduleText = readFileSync(modulePath, 'utf8');
    const location = options.resolveFile === undefined ? {} : {modulePath};
    if (compiled) {
      if (!/^export function bindEffect\b/m.test(moduleText)) throw invalid('effect bindEffect export');
      return {profileVersion: declared.profileVersion, module, exports: {}, compiled: true, ...location};
    }
    if (section!.exports === null || typeof section!.exports !== 'object' || Array.isArray(section!.exports) ||
        Object.keys(section!.exports).some(key => !sourceExports.includes(key)) ||
        requiredSourceExports.some(key => !(key in (section!.exports as object)))) throw invalid(`${prefix}exports keys`);
    for (const [key, symbol] of Object.entries(section!.exports as Record<string, unknown>)) {
      if (typeof symbol !== 'string' || !/^[A-Za-z_]\w*$/.test(symbol) ||
          !new RegExp(`^export (?:async )?function ${symbol}\\b|^export const ${symbol}\\b`, 'm').test(moduleText)) {
        throw invalid(`${prefix}export ${key}`);
      }
    }
    return {profileVersion: declared.profileVersion, module, exports: {...section!.exports as Record<string, string>},
      ...location,
      ...(identityProfile === undefined || label !== 'effect' ? {} : {identityProfile: {...identityProfile as IdentityProfile}})};
  };
  // Connector-owned declarations and explicitly listed physical I/O assets
  // share one finite inventory. A JS/Python installation needs no dummy Moon
  // provider bundle. Resolve actual ownership before packaging any asset.
  const prefix = `src/connectors/${name}/`;
  const connectorDirectory = join(root, prefix);
  const adapterPrefix = `adapters/connectors/${name}/`;
  const ownedAsset = (asset: string) => {
    const source = asset.startsWith(prefix) && asset.endsWith('.json');
    const physical = asset.startsWith(adapterPrefix) && /\.(?:py|in|lock|md)$/.test(asset);
    const contract = new RegExp(`^spec/contracts/actql-${name}-[a-z0-9-]+\\.json$`).test(asset);
    const owner = source ? connectorDirectory : physical ? join(root, adapterPrefix) :
      contract ? join(root, 'spec/contracts') : undefined;
    return owner !== undefined && existsSync(owner) && lstatSync(owner).isDirectory() &&
      realpathSync(owner) === resolve(realpathSync(root), source ? prefix :
        physical ? adapterPrefix : 'spec/contracts') &&
      realpathSync(join(root, asset)).startsWith(realpathSync(owner) + '/');
  };
  if (!existsSync(connectorDirectory) || !lstatSync(connectorDirectory).isDirectory() ||
      realpathSync(connectorDirectory) !== resolve(realpathSync(root), prefix) ||
      !Array.isArray(assets) || new Set(assets).size !== assets.length ||
      assets.some(asset => typeof asset !== 'string' || !safeRelativePath(asset) ||
        !existsSync(join(root, asset)) || !lstatSync(join(root, asset)).isFile() ||
        !ownedAsset(asset))) {
    throw invalid('assets');
  }
  const assetSources = (assets as string[]).map(asset => ({path: asset, sourcePath:
    options.resolveFile === undefined
      ? ownedFile(root, asset, () => invalid('assets')) : options.resolveFile(asset)}));
  const checkedSource = source === undefined ? undefined : checkSection(source, 'source');
  const checkedEffect = effect === undefined ? undefined : checkSection(effect, 'effect');
  if (checkedEffect !== undefined && checkedEffect.profileVersion === checkedSource?.profileVersion) throw invalid('effect profileVersion');
  return {name, registration, revision, providerBundle, responseHeaders: [...responseHeaders as string[]], assets: [...assets as string[]],
    ...(options.resolveFile === undefined ? {} : {assetSources}),
    ...(checkedSource === undefined ? {} : {source: checkedSource}),
    ...(checkedEffect === undefined ? {} : {effect: checkedEffect})};
}

export function checkHostProfiles(installations: readonly HostEntry[]) {
  const versions = installations.filter(entry => entry.source !== undefined)
    .map(entry => entry.source!.profileVersion);
  if (new Set(versions).size !== versions.length) throw new Error('Duplicate installed source profile version');
  const effectVersions = installations.filter(entry => entry.effect !== undefined)
    .map(entry => entry.effect!.profileVersion);
  if (new Set(effectVersions).size !== effectVersions.length) throw new Error('Duplicate installed Effect profile version');
}

// Resolve concrete module paths at generation time. A distribution can map
// each checked entry into its packaged owner without changing declarations.
type RenderOptions = Readonly<{
  implementationModules(entry: HostEntry, ownerRoot: string): readonly string[];
  resolveModule?(entry: HostEntry, section: HostSection, label: 'source' | 'effect'): string;
  resolveImplementationFile?(entry: HostEntry, path: string): string;
}>;

function compiledEffectLoader(entry: HostEntry, ports: string, output: string, root: string) {
  const bundle = entry.providerBundle!;
  const path = moduleSpecifier(output, join(root, '_build/js/release/build', bundle, `${basename(bundle)}.js`));
  return `      load: async () => {\n` +
    `        const [{bindEffect}, provider] = await Promise.all([import(${JSON.stringify(ports)}),\n` +
    `          import(new URL(${JSON.stringify(path)}, import.meta.url).href)]);\n` +
    `        return bindEffect(provider, Object.freeze(${JSON.stringify({registration: entry.registration, revision: entry.revision})}));\n` +
    `      },\n`;
}

export function renderHostInstallations(installations: readonly HostEntry[], output: string, root: string,
  {implementationModules, resolveModule, resolveImplementationFile}: RenderOptions) {
  checkHostProfiles(installations);
  const section = (entry: HostEntry, section: HostSection, label: 'source' | 'effect') => {
    const path = resolveModule === undefined
      ? section.modulePath ?? join(root, section.module) : resolveModule(entry, section, label);
    const module = moduleSpecifier(output, path);
    const exports = Object.entries(section.exports)
      .map(([key, symbol]) => `${key}: module.${symbol}`).join(', ');
    const load = section.compiled === true
      ? compiledEffectLoader(entry, module, output, root)
      : `      load: () => import(${JSON.stringify(module)})\n` +
        `        .then(module => Object.freeze({${exports}})),\n`;
    return `    ${label}: Object.freeze({\n` +
      `      profileVersion: ${JSON.stringify(section.profileVersion)},\n` +
      (section.identityProfile === undefined ? '' :
        `      identityProfile: Object.freeze(${JSON.stringify(section.identityProfile)}),\n`) +
      load +
      `    }),\n`;
  };
  const literal = (value: unknown) => JSON.stringify(value);
  const implementation = (entry: HostEntry) => {
    const ownerRoot = entry.root ?? root;
    const files = [...new Set([...entry.assets, ...implementationModules(entry, ownerRoot)])].sort();
    if (files.length < 1 || files.length > 128) throw new Error('InvalidConnectorImplementationInventory');
    return `    implementationFiles: Object.freeze([\n` + files.map(path => {
      const source = resolveImplementationFile === undefined ? join(ownerRoot, path)
        : resolveImplementationFile(entry, path);
      return `      Object.freeze({path: ${literal(path)}, href: new URL(${literal(moduleSpecifier(output, source))}, import.meta.url).href}),\n`;
    }).join('') + `    ]),\n`;
  };
  return '// Generated by scripts/connector-node-bundles.mjs; edit connector host manifests.\n' +
    '// Installed Host bindings declared by connector-owned `connector-bundle.json`\n' +
    '// manifests. The common Host selects one entry by the installed profile\'s\n' +
    '// version and loads only that connector\'s module and provider bundle.\n' +
    'export const installedConnectors = Object.freeze([\n' +
    installations.map(entry => `  Object.freeze({\n` +
        `    name: ${literal(entry.name)}, registration: ${literal(entry.registration)},\n` +
        `    revision: ${literal(entry.revision)},\n` +
        implementation(entry) +
        (entry.providerBundle === undefined ? '' :
          `    providerBundle: ${literal(entry.providerBundle)},\n`) +
        `    responseHeaders: Object.freeze(${literal(entry.responseHeaders)}),\n` +
        (entry.source === undefined ? '' : section(entry, entry.source, 'source')) +
        (entry.effect === undefined ? '' : section(entry, entry.effect, 'effect')) +
        `  }),\n`).join('') +
    ']);\n';
}


// Bind in-process Sources to the Host's implementations without provider imports.
export function renderBuiltinSourceInstallations(declarations: readonly BuiltinSourceDeclaration[],
  installations: readonly HostEntry[]) {
  const names = new Set(installations.map(entry => entry.registration));
  const profiles = new Set(installations.flatMap(entry => entry.source === undefined ? [] : [entry.source.profileVersion]));
  const rows = declarations.map(({name, registration, revision, profileVersion, binding}) => {
    if (names.has(registration) || profiles.has(profileVersion)) {
      throw new Error('Duplicate built-in Source registration or profile version');
    }
    names.add(registration);
    profiles.add(profileVersion);
    return `    Object.freeze({name: ${JSON.stringify(name)}, registration: ${JSON.stringify(registration)},\n` +
      `      revision: ${JSON.stringify(revision)}, source: Object.freeze({\n` +
      `        profileVersion: ${JSON.stringify(profileVersion)}, load: async () => implementations[${JSON.stringify(binding)}],\n` +
      '      }),\n' +
      '    }),\n';
  });
  return '// Generated by scripts/connector-node-bundles.mjs from connector declarations.\n' +
    'export function bindBuiltinSourceInstallations(implementations) {\n' +
    '  return Object.freeze([\n' + rows.join('') + '  ]);\n}\n';
}

export function renderBuiltinSourceInstallationTypes(declarations: readonly BuiltinSourceDeclaration[],
  output: string, coreRoot: string) {
  const owner = moduleSpecifier(output, join(coreRoot, 'packages/local-node/index.d.ts'));
  const bindings = [...new Set(declarations.map(entry => JSON.stringify(entry.binding)))].join(' | ');
  return '// Generated by scripts/connector-node-bundles.mjs from connector declarations.\n' +
    `export declare function bindBuiltinSourceInstallations(implementations: Readonly<Record<${bindings}, object>>): readonly import(${JSON.stringify(owner)}).InstalledConnectorEntry[];\n`;
}
