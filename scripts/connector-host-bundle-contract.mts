// Shared build-time Host declarations; no runtime discovery or provider imports.
import {readFileSync, existsSync, lstatSync, realpathSync} from 'node:fs';
import {basename, dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {reservedCredentialHeaders} from '../adapters/host-common/credential-http-reserved.generated.mjs';
import {readConnectorBundle} from './connector-manifest-selection.mjs';

// Unchecked manifest and resolved-input views; the original semantic/file
// ownership guards below, not these types, admit each declaration.
type EntryDeclaration = import('../packages/local-node/index.d.ts').InstalledConnectorEntry;
type IdentityProfile = NonNullable<NonNullable<EntryDeclaration['effect']>['identityProfile']>;
type EffectCapture = NonNullable<NonNullable<EntryDeclaration['source']>['effectCapture']>;
type SectionInput = {profileVersion?: unknown; module?: unknown; exports?: unknown; identityProfile?: unknown;
  compiled?: unknown; effectCapture?: unknown};
type ManifestInput = {installation?: {registration?: unknown; revision?: unknown;
  providerBundle?: unknown; responseHeaders?: unknown; source?: SectionInput | null;
  effect?: SectionInput | null; commonSourceProfile?: unknown; commonEffectProfile?: unknown; engineModule?: unknown; assets?: unknown} | null};
export type HostSection = {profileVersion: string; module: string; exports: Record<string, string>;
  modulePath?: string; identityProfile?: IdentityProfile; compiled?: true; effectCapture?: EffectCapture};
export type HostEntry = {name: string; registration: string; revision: string; providerBundle?: string;
  responseHeaders: string[]; assets: string[]; root?: string; source?: HostSection; effect?: HostSection;
  commonSourceProfile?: string;
  commonEffectProfile?: string;
  engine?: {module: string; modulePath?: string};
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
const optionalInstallationKeys = ['assets', 'commonEffectProfile', 'commonSourceProfile', 'effect', 'engineModule', 'providerBundle', 'source'];
const sourceKeys = ['exports', 'module', 'profileVersion'];
const sourceExports = ['check', 'identityParts', 'load', 'publish'];
const requiredSourceExports = ['check', 'identityParts', 'load'];
export const httpCreatePublicationModule = 'adapters/host-node/installed-source-publication.mjs';

const sameKeys = (value: unknown, keys: readonly string[]) => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join() === keys.join();

const identityProfileKeys = ['continuation', 'continuationBinding', 'dispatch',
  'recovery', 'source', 'targetCheck', 'unit'] as const;
const identityVersion = /^actql-[a-z0-9-]+\/0\.1$/u;

function validInstalledEffectIdentityProfile(value: unknown): value is IdentityProfile {
  if (!sameKeys(value, identityProfileKeys)) return false;
  const profile = value as Record<string, unknown>;
  return identityProfileKeys.every(key => {
    const field = profile[key];
    return key === 'continuationBinding'
      ? field === 'binding_cid' || field === 'publication_generation_cid'
      : typeof field === 'string' && identityVersion.test(field);
  });
}

function validInstalledResponseHeaders(value: unknown): value is string[] {
  return Array.isArray(value) && value.length <= 16 && new Set(value).size === value.length &&
    value.every(header => typeof header === 'string' && /^[a-z0-9][a-z0-9-]*$/u.test(header) &&
      !reservedCredentialHeaders.includes(header));
}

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
  const {registration, revision, providerBundle, responseHeaders, source, effect, commonSourceProfile, commonEffectProfile, engineModule, assets = []} = manifest!.installation!;
  if (source === undefined && effect === undefined && commonSourceProfile === undefined && commonEffectProfile === undefined &&
      engineModule === undefined) throw invalid('Host roles');
  if (commonSourceProfile !== undefined &&
      (typeof commonSourceProfile !== 'string' ||
        !/^actql-installed-[a-z0-9-]+\/0\.1$/.test(commonSourceProfile))) {
    throw invalid('shared source profileVersion');
  }
  if (commonEffectProfile !== undefined &&
      (typeof commonEffectProfile !== 'string' ||
        !/^actql-installed-[a-z0-9-]+\/0\.1$/.test(commonEffectProfile) ||
        effect !== undefined || commonEffectProfile === commonSourceProfile)) {
    throw invalid('shared Effect profileVersion');
  }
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
    const {identityProfile, effectCapture, ...rest} = section ?? {};
    if (label === 'effect' && identityProfile !== undefined) {
      if (!validInstalledEffectIdentityProfile(identityProfile)) {
        throw invalid('effect identityProfile');
      }
      section = rest;
    }
    if (label === 'source' && effectCapture !== undefined) {
      if (effectCapture !== 'native_query' && effectCapture !== 'row_query' && effectCapture !== 'row') {
        throw invalid('source effectCapture');
      }
      section = rest;
    }
    const compiled = label === 'effect' && Object.hasOwn(section ?? {}, 'compiled');
    if (!sameKeys(section, compiled ? ['compiled'] : sourceKeys)) throw invalid(`${label} keys`);
    const declared = (compiled ? section!.compiled : section) as SectionInput;
    if (compiled && (providerBundle === undefined ||
        !sameKeys(declared, ['profileVersion', 'publication']) ||
        (declared as {publication?: unknown}).publication !== 'httpCreate')) {
      throw invalid('effect compiled provider bundle');
    }
    if (typeof declared.profileVersion !== 'string' ||
        !/^actql-installed-[a-z0-9-]+\/0\.1$/.test(declared.profileVersion)) throw invalid(`${prefix}profileVersion`);
    if (compiled) {
      return {profileVersion: declared.profileVersion, module: httpCreatePublicationModule, exports: {}, compiled: true};
    }
    const module = declared.module;
    if (typeof module !== 'string' ||
        !module.startsWith(`adapters/connectors/${name}/host/`) ||
        !/\.mjs$/.test(module) || !safeRelativePath(module) ||
        !existsSync(join(root, module))) throw invalid(`${prefix}module`);
    const modulePath = options.resolveFile === undefined
      ? ownedFile(root, module, () => invalid(`${prefix}module`))
      : options.resolveFile(module);
    const moduleText = readFileSync(modulePath, 'utf8');
    const location = options.resolveFile === undefined ? {} : {modulePath};
    const sharedPublication = label === 'source' && commonSourceProfile !== undefined &&
      (declared.profileVersion === commonSourceProfile ||
        (section!.exports !== null && typeof section!.exports === 'object' &&
          Object.hasOwn(section!.exports, 'publish')));
    if (sharedPublication) {
      if (declared.profileVersion !== commonSourceProfile || effectCapture !== undefined ||
          !sameKeys(section!.exports, ['check', 'identityParts', 'publish'])) {
        throw invalid('shared source publication exports');
      }
    } else if (section!.exports === null || typeof section!.exports !== 'object' || Array.isArray(section!.exports) ||
        Object.keys(section!.exports).some(key => !sourceExports.includes(key) && !(label === 'source' && key === 'publishedEnvironment')) ||
        requiredSourceExports.some(key => !(key in (section!.exports as object)))) throw invalid(`${prefix}exports keys`);
    for (const [key, symbol] of Object.entries(section!.exports as Record<string, unknown>)) {
      if (typeof symbol !== 'string' || !/^[A-Za-z_]\w*$/.test(symbol) ||
          !new RegExp(`^export (?:async )?function ${symbol}\\b|^export const ${symbol}\\b`, 'm').test(moduleText)) {
        throw invalid(`${prefix}export ${key}`);
      }
    }
    return {profileVersion: declared.profileVersion, module, exports: {...section!.exports as Record<string, string>},
      ...location,
      ...(effectCapture === undefined ? {} : {effectCapture: effectCapture as EffectCapture}),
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
  let engine: HostEntry['engine'];
  if (engineModule !== undefined) {
    if (typeof engineModule !== 'string' || !safeRelativePath(engineModule) ||
        !engineModule.startsWith(`adapters/connectors/${name}/node/`) ||
        !engineModule.endsWith('.mjs')) throw invalid('engine module');
    const modulePath = options.resolveFile === undefined
      ? ownedFile(root, engineModule, () => invalid('engine module'))
      : options.resolveFile(engineModule);
    if (!/^export (?:async )?function loadInstalledEngine\b/m.test(readFileSync(modulePath, 'utf8'))) {
      throw invalid('engine export');
    }
    engine = {module: engineModule, modulePath};
  }
  const checkedSource = source === undefined ? undefined : checkSection(source, 'source');
  const checkedEffect = effect === undefined ? undefined : checkSection(effect, 'effect');
  if (checkedEffect !== undefined &&
      [checkedSource?.profileVersion, commonSourceProfile].includes(checkedEffect.profileVersion)) {
    throw invalid('effect profileVersion');
  }
  return {name, registration, revision, providerBundle, responseHeaders: [...responseHeaders], assets: [...assets as string[]],
    ...(options.resolveFile === undefined ? {} : {assetSources}),
    ...(checkedSource === undefined ? {} : {source: checkedSource}),
    ...(engine === undefined ? {} : {engine}),
    ...(commonSourceProfile === undefined ? {} : {commonSourceProfile}),
    ...(commonEffectProfile === undefined ? {} : {commonEffectProfile}),
    ...(checkedEffect === undefined ? {} : {effect: checkedEffect})};
}

export function checkHostProfiles(installations: readonly HostEntry[]) {
  const versions = installations.flatMap(entry => installedSourceProfiles(entry));
  if (new Set(versions).size !== versions.length) throw new Error('Duplicate installed source profile version');
  const effectVersions = installations.flatMap(entry => {
    const profile = installedEffectProfile(entry);
    return profile === undefined ? [] : [profile];
  });
  if (new Set(effectVersions).size !== effectVersions.length) throw new Error('Duplicate installed Effect profile version');
}

export function installedSourceProfiles(entry: HostEntry): string[] {
  return [...new Set([entry.source?.profileVersion, entry.commonSourceProfile])]
    .filter((profile): profile is string => profile !== undefined)
    .sort();
}

export function installedEffectProfile(entry: HostEntry): string | undefined {
  return entry.commonEffectProfile ?? entry.effect?.profileVersion;
}

// Resolve concrete module paths at generation time. A distribution can map
// each checked entry into its packaged owner without changing declarations.
type RenderOptions = Readonly<{
  implementationModules(entry: HostEntry, ownerRoot: string): readonly string[];
  resolveModule?(entry: HostEntry, role: Pick<HostSection, 'module' | 'modulePath'>, label: 'source' | 'effect' | 'engine'): string;
  resolveImplementationFile?(entry: HostEntry, path: string): string;
}>;

function compiledEffectLoader(entry: HostEntry, publication: string, output: string, root: string) {
  const bundle = entry.providerBundle!;
  const path = moduleSpecifier(output, join(root, '_build/js/release/build', bundle, `${basename(bundle)}.js`));
  return `      load: async () => {\n` +
    `        const [{publishHttpSourceDeclaration}, {isAbsolute}, provider] = await Promise.all([\n` +
    `          import(${JSON.stringify(publication)}), import('node:path'),\n` +
    `          import(new URL(${JSON.stringify(path)}, import.meta.url).href)]);\n` +
    `        const check = profile => provider.installedHttpEffectCheckProfile(profile, isAbsolute);\n` +
    `        return Object.freeze({check,\n` +
    `          identityParts: (profile, read) => provider.installedHttpEffectIdentityParts(check(profile), read),\n` +
    `          async publish(profile, options) {\n` +
    `            const checked = check(profile);\n` +
    `            const {publication, declaration} = await publishHttpSourceDeclaration(checked, options);\n` +
    `            return options.moon.clientInstalledHttpCreatePublication(\n` +
    `              ${JSON.stringify(entry.registration)}, JSON.stringify(checked), declaration, publication);\n` +
    `          },\n` +
    `        });\n` +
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
      (section.effectCapture === undefined ? '' :
        `      effectCapture: ${JSON.stringify(section.effectCapture)},\n`) +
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
    installations.filter(entry => entry.source !== undefined || entry.effect !== undefined)
      .map(entry => `  Object.freeze({\n` +
        `    name: ${literal(entry.name)}, registration: ${literal(entry.registration)},\n` +
        `    revision: ${literal(entry.revision)},\n` +
        (entry.source === undefined && entry.effect === undefined ? '' : implementation(entry)) +
        (entry.providerBundle === undefined ? '' :
          `    providerBundle: ${literal(entry.providerBundle)},\n`) +
        `    responseHeaders: Object.freeze(${literal(entry.responseHeaders)}),\n` +
        (entry.source === undefined ? '' : section(entry, entry.source, 'source')) +
        (entry.effect === undefined ? '' : section(entry, entry.effect, 'effect')) +
        `  }),\n`).join('') +
    ']);\n';
}
