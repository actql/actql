// Rebuild-time assembly only. Concrete module references come from manifests
// owned by connector packages; the common Host has no provider imports.
import {readFileSync, existsSync, writeFileSync, mkdirSync, lstatSync} from 'node:fs';
import {dirname, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import {stop} from 'esbuild';
import {checkComputeAssembly} from './connector-compute-bundles.mjs';
import {checkRelaClientBridges} from './client-bridge-mirrors.mjs';
export {checkRelaClientBridges} from './client-bridge-mirrors.mjs';
import {connectorManifestSelection, type ConnectorManifestEntry} from './connector-manifest-selection.mjs';
import {readHostBundles, generateInstallations, generateInstallationTypes, generatePhysicalEngines,
  moduleSpecifier} from './connector-host-bundles.mjs';
import {projectCoreLedger} from './generate-ledger-transport-contract.mjs';
import {checkDeclaredList, checkDeclaredReadRequests} from './connector-declared-list.mjs';
import {installedEffectProfile, installedSourceProfiles} from './connector-host-bundle-contract.mjs';
import {renderHttpEffectRegistry} from './connector-http-effect-operations.mjs';
export {checkHostBundle, readHostBundles, generateInstallations, generateInstallationTypes} from './connector-host-bundles.mjs';

import type {resolveConnectorBuildInputs} from './connector-build-inputs.mjs';
import type {UncheckedComputeManifest, ComputeTypeReference} from './connector-compute-bundles.mjs';

type NodeAssemblyOptions = {buildInputs?: ReturnType<typeof resolveConnectorBuildInputs>;
  names?: readonly string[]; assembly?: string; bridge?: string; adapter?: string;
  loading?: string; nativeRemoteStandard?: boolean; selectedFamilies?: boolean; installations?: boolean;
  credentialHttp?: boolean; reuseComputeAssembly?: boolean; bridgeImportAliases?: Readonly<Record<string, string>>};
type NodeEntry = {name: string; module: string; symbol: string; compute: UncheckedComputeManifest};
type UncheckedDependencies = {imports: {path?: unknown; alias?: unknown}[]};

// The Core record owns both field order and primitive width. This is only
// its generated Int64 bridge projection, not another usage schema.
function renderStrategyLedgerUsage(source: string) {
  return projectCoreLedger(source).usage.map(({name, bits}) =>
    `    usage.${name}${bits === 32 ? '.to_int64()' : ''},`).join('\n');
}

function originalMoonData(source: string, indent = '  ') {
  return source.split('\n').map(line => indent + '#|' + line).join('\n');
}

function renderHttpSourceRegistry(selection: readonly ConnectorManifestEntry[]) {
  const imports = ['  "actql/actql/client_local_host" @local,',
    '  "actql/actql/connector_io" @http,',
    '  "actql/actql/connector_sdk/read_sequence/declared_list" @list,'];
  if (selection.some(entry => entry.restDefinition !== undefined)) {
    imports.push('  "moonbitlang/core/encoding/utf8",');
  }
  const literal = JSON.stringify;
  const definitions: string[] = [];
  const entries = selection.flatMap(({name, moonHttpSource: source, restDefinition}) => {
    if (restDefinition !== undefined) {
      const symbol = name + '_rest_definition';
      definitions.push('///|\nlet ' + symbol + ' : String =\n' +
        originalMoonData(readFileSync(restDefinition, 'utf8')));
      return [`  (installed_http_source_profile_version(${literal(name)}),`,
        `    declared_rest_source_registration(${literal(name)}, () =>`,
        `      @list.admit_rest_list_definition(@utf8.encode(${symbol})).map_err(_ => @local.Profile))),`];
    }
    if (source === undefined) return [];
    const ref = (member: string) => `@${name}.${member}`;
    imports.push(`  "actql/actql/connectors/${name}/${source.package}" @${name},`);
    if (source.kind === 'rest') {
      return [`  (installed_http_source_profile_version(${literal(name)}),`,
        `    declared_rest_source_registration(${literal(name)}, () => Ok(${ref(source.factory)}()))),`];
    }
    const role = source.connection;
    const connection = role === undefined ? 'ConnectorId'
      : role.kind === 'site' ? `SiteField(${literal(role.fields[0])})`
      : role.kind === 'profilePair' ? `ProfilePair(${role.fields.map(field => literal(field)).join(', ')})`
      : `HttpsAuthorityAndSiteFields(${literal(role.fields)})`;
    const admit = source.kind === 'read' ? ref(source.factory)
      : source.kind === 'pages'
        ? `(adoption, _) => ${ref(source.factory)}(adoption).map(@local.installed_http_source_admission)`
        : `(adoption, _) => @local.admit_installed_declared_http_list(adoption, ${ref(source.factory)}(), ()).map(@local.installed_http_source_admission)`;
    const origin = source.origin === undefined ? 'Configured'
      : `${source.origin.kind === 'fixed' ? 'Fixed' : 'Default'}(${ref(source.origin.member)})`;
    return [`  (installed_http_source_profile_version(${literal(name)}), {`,
      `    name: ${literal(name)},`,
      `    site_version: ${literal(`actql-installed-${name.replaceAll('_', '-')}-site/0.1`)},`,
      `    site_fields: ${literal(source.siteFields)},`,
      `    connection: ${connection},`,
      `    keyless_resource: ${source.keylessResource === undefined ? 'None' : `Some(${literal(source.keylessResource)})`},`,
      `    selected_files: ${source.selectedFiles === undefined ? 'None' : `Some(${ref(source.selectedFiles)})`},`,
      `    project_profile_parameters: ${source.projectProfileParameters === undefined ? '[]' : ref(source.projectProfileParameters)},`,
      `    reader: Custom(${origin}, ${admit}),`,
      `    publication_profile_fields: ${literal(source.publicationProfileFields ?? [])},`,
      `    publication: ${source.profilePublication !== undefined ? `Some(@local.Observed(${ref(source.profilePublication)}))`
        : source.publication !== undefined ? `Some(@local.Static(${ref(source.publication)}))` : 'None'},`,
      '  }),'];
  });
  const registry = ['// Generated from HTTP Source declarations.', '', '///|',
    'let installed_http_sources : Map[String, InstalledHttpSourceRegistration] = Map([', ...entries, '])',
    ...definitions.flatMap(definition => ['', definition]), ''].join('\n');
  const manifest = ['// Generated from HTTP Source declarations.',
    'supported_targets = "+js+wasm+native"', '', 'import {', ...imports, '}', '',
    'import {',
    '  "actql/actql/decode_core" @decode,',
    '  "actql/actql/source_value" @source,',
    '} for "wbtest"', ''].join('\n');
  return {registry, manifest};
}

export function checkNodeAssembly(root: string, write = false, options: NodeAssemblyOptions = {}) {
const buildInputs = options.buildInputs;
if (buildInputs !== undefined && (options.names !== undefined ||
    resolve(root) !== buildInputs.host.root)) {
  throw new Error('InvalidResolvedNodeBuildSelection');
}
const sourceRoot = buildInputs?.host.sourceRoot ?? join(root, 'src');
const coreRoot = buildInputs?.coreRoot ?? root;
const assembly = options.assembly ?? 'connectors_builtin';
const bridgePackage = options.bridge ?? 'connectors_builtin_node';
const adapter = options.adapter ?? 'connectors-builtin';
const loading = options.loading ?? (buildInputs === undefined ? 'selected' : 'static');
const nativeRemoteStandard = options.nativeRemoteStandard ?? (buildInputs === undefined);
const credentialHttp = options.credentialHttp ?? true;
const selectedFamilies = options.selectedFamilies ??
  (buildInputs === undefined && bridgePackage === 'connectors_builtin_node');
if (!['selected', 'static'].includes(loading)) throw new Error('Invalid module loading profile');
if (![assembly, bridgePackage].every(value => /^[a-z][a-z0-9_]*$/.test(value)) ||
    !/^[a-z][a-z0-9_-]*$/.test(adapter)) throw new Error('Invalid bridge output');
const withInstallations = options.installations ??
  (buildInputs === undefined && adapter === 'connectors-builtin');
const withNodeTable = withInstallations && (buildInputs !== undefined || adapter !== 'connectors-builtin');
const profilesOutput = withInstallations && buildInputs === undefined
  ? join(sourceRoot, assembly, 'installed_profiles.generated.mbt') : undefined;
if (buildInputs !== undefined && loading !== 'static') {
  throw new Error('UnsupportedExternalNodeBuildProfile');
}
if (buildInputs !== undefined) {
  // External compositions use a generated bridge. Product Client extensions
  // have their own inputs and are not inferred from files.
  for (const name of ['local_carrier_bridge.mbt', 'client_program_bridge.mbt',
    'client_infer_bridge.mbt', 'authorization_bridge.mbt', 'client_check.mbt',
    'client_update_target_bridge.mbt', 'client_effect_content_bridge.mbt',
    'client_recovered_content_bridge.mbt',
    'client-program-dependencies.json', 'client-execution-dependencies.json']) {
    const path = join(sourceRoot, bridgePackage, name);
    try { lstatSync(path); }
    catch (error) { if ((error as NodeJS.ErrnoException).code === 'ENOENT') continue; throw error; }
    throw new Error('UnsupportedExternalNodeBridgeExtension');
  }
}
const selection = buildInputs === undefined ? connectorManifestSelection(root, {names: options.names}) : undefined;
const selected = buildInputs?.entries ?? selection!;
for (const entry of selected) {
  if (entry.node !== undefined && entry.compute === undefined) {
    throw new Error(`Node strategy requires its Compute manifest: ${entry.name}`);
  }
}
const output = join(root, 'adapters', adapter, 'strategy.generated.mjs');
const strategyTypesOutput = loading === 'selected'
  ? join(root, 'adapters', adapter, 'strategy.generated.d.mts') : undefined;
const installationOutput = join(root, 'adapters', adapter, 'installations.generated.mjs');
const installationTypesOutput = join(root, 'adapters', adapter, 'installations.generated.d.mts');
const engineOutput = join(root, 'adapters', adapter, 'physical-engines.generated.mjs');
const engineTypesOutput = join(root, 'adapters', adapter, 'physical-engines.generated.d.mts');
const physicalEngines = withInstallations && adapter === 'connectors-builtin';
const registryDirectory = profilesOutput !== undefined && adapter === 'connectors-builtin' && options.names === undefined
  ? join(sourceRoot, assembly, 'http_sources') : undefined;
const registryOutputs = registryDirectory === undefined ? []
  : [join(registryDirectory, 'registry.generated.mbt'), join(registryDirectory, 'moon.pkg')];
const effectRegistryDirectory = profilesOutput !== undefined && adapter === 'connectors-builtin' && options.names === undefined
  ? join(sourceRoot, assembly, 'http_effects') : undefined;
const effectRegistryOutputs = effectRegistryDirectory === undefined ? []
  : [join(effectRegistryDirectory, 'registry.generated.mbt'), join(effectRegistryDirectory, 'moon.pkg')];
const declaredLists = withInstallations ? (selection ?? []).flatMap(({name: connector, moonHttpSource, host, path}) =>
  (moonHttpSource?.listAssets ?? []).map(({input, name, output}) => {
    const relativeAsset = `src/connectors/${connector}/${input}`;
    const installed = host?.installation;
    if (!Array.isArray(installed?.assets) || !installed.assets.includes(relativeAsset)) {
      throw new Error(`Missing declared list asset ${relativeAsset}: ${path}`);
    }
    return {name, input: join(root, relativeAsset),
      output: join(sourceRoot, 'connectors', connector, 'catalog', output + '.generated.mbt')};
  })) : [];
const portableSources = !withInstallations ? [] : (selection ?? []).flatMap(entry => {
  if (entry.portableAcquisitionPackage === undefined) return [];
  const directory = join(sourceRoot, 'connectors', entry.name, entry.portableAcquisitionPackage);
  const packageFile = join(directory, 'moon.pkg');
  if (!existsSync(packageFile) || !lstatSync(packageFile).isFile()) {
    throw new Error(`Invalid portable Source package: ${entry.path}`);
  }
  return [{name: entry.name, output: join(directory, 'acquisition.generated.mbt')}];
});
const installations = withInstallations
  ? readHostBundles(root, {selection, buildInputs}) : [];
const portableData = !withInstallations ? [] : (selection ?? []).flatMap(entry => {
  const data = entry.moonbitData;
  if (data === undefined) return [];
  const packagePath = join(sourceRoot, 'connectors', entry.name, data.package);
  if (!existsSync(join(packagePath, 'moon.pkg'))) throw new Error("Missing portable data package: " + entry.path);
  const host = installations.find(installed => installed.name === entry.name);
  const declarations = Object.entries(data.declarations).map(([name, file]) => {
    const asset = "src/connectors/" + entry.name + "/" + file;
    if (host?.assets.includes(asset) !== true) throw new Error("Missing portable data asset: " + asset);
    const original = readFileSync(join(root, asset), 'utf8');
    const body = data.original.includes(name)
      ? originalMoonData(original)
      : '  #|' + JSON.stringify(JSON.parse(original) as unknown);
    return '///|\nlet ' + name + ' : String =\n' + body + '\n';
  });
  const output = join(packagePath, 'installed_data.generated.mbt');
  return [{output, text: '// Generated by scripts/connector-node-bundles.mjs. Edit the declared JSON assets.\n\n' +
    declarations.join('\n')}];
});
const declaredReads = buildInputs === undefined ? installations.flatMap(entry => {
  const input = `src/connectors/${entry.name}/read-requests.json`;
  if (!entry.assets.includes(input)) return [];
  const portablePackage = selection?.find(selected => selected.name === entry.name)?.portableReadRequestsPackage;
  const portable = portablePackage !== undefined;
  const requestPackage = portable ? join('connectors', entry.name, portablePackage) : entry.providerBundle;
  if (requestPackage === undefined || !lstatSync(join(sourceRoot, requestPackage, 'moon.pkg'),
      {throwIfNoEntry: false})?.isFile()) {
    throw new Error(`Missing read request package: ${input}`);
  }
  return [{input: join(root, input), portable,
    output: join(sourceRoot, requestPackage, 'read_requests.generated.mbt')}];
}) : [];
const outputs = [output, ...registryOutputs, ...effectRegistryOutputs, ...portableSources.map(entry => entry.output),
  ...declaredLists.map(list => list.output),
  ...declaredReads.map(entry => entry.output),
  ...portableData.map(entry => entry.output),
  ...(strategyTypesOutput === undefined ? [] : [strategyTypesOutput]),
  ...(withNodeTable ? [installationOutput, installationTypesOutput] : []),
  ...(physicalEngines ? [engineOutput, engineTypesOutput] : []),
  ...(profilesOutput === undefined ? [] : [profilesOutput]),
  ...(options.reuseComputeAssembly ? [] : [join(sourceRoot, assembly, 'moon.pkg'),
    join(sourceRoot, assembly, 'compute.generated.mbt')]),
  join(sourceRoot, bridgePackage, 'bridge.generated.mbt'),
  ...(options.bridgeImportAliases ? [] : [join(sourceRoot, bridgePackage, 'moon.pkg')])].map(path => resolve(path));
// Check the complete write set before the Compute generator can write anything.
for (let index = 0; index < outputs.length; index++) {
  const path = outputs[index];
  if (outputs.some((other, otherIndex) => otherIndex !== index &&
      (other === path || other.startsWith(path + sep)))) {
    throw new Error('CollidingConnectorAssemblyOutput');
  }
  if (buildInputs !== undefined) buildInputs.outputPath(relative(buildInputs.host.root, path));
  else {
    let current = resolve(root);
    const parts = relative(current, path).split(sep);
    for (let index = 0; index <= parts.length; index++) {
      if (index) current = join(current, parts[index - 1]);
      let info;
      try { info = lstatSync(current); }
      catch (error) { if ((error as NodeJS.ErrnoException).code === 'ENOENT') break; throw error; }
      if (info.isSymbolicLink() ||
          !(index === parts.length ? info.isFile() : info.isDirectory())) {
        throw new Error(`Aliased or invalid Host output: ${current}`);
      }
    }
  }
}
const formatter = process.env.MOON_HOME ? join(process.env.MOON_HOME, 'bin/moonfmt') : 'moonfmt';
for (const {input, output, name} of declaredLists) {
  checkDeclaredList(input, output, name, write, source =>
    execFileSync(formatter, ['-'], {input: source, encoding: 'utf8'}));
}
for (const entry of declaredReads) checkDeclaredReadRequests(entry.input, entry.output, write, entry.portable);
const installationSource = withNodeTable
  ? generateInstallations(installations, installationOutput, root) : undefined;
const installationTypes = withNodeTable
  ? generateInstallationTypes(installations, installationTypesOutput, coreRoot) : undefined;
const profiles = profilesOutput === undefined ? undefined : [
  '// Generated by scripts/connector-node-bundles.mjs; edit connector host manifests.',
  ...(['source', 'effect'] as const).flatMap(role => [
    '',
    '///|',
    `pub fn installed_${role}_registration(version : String) -> String? {`,
    '  match version {',
    ...installations.flatMap(entry => {
      const effectProfile = installedEffectProfile(entry);
      const versions = role === 'source' ? installedSourceProfiles(entry) :
        effectProfile === undefined ? [] : [effectProfile];
      return versions.map(profile =>
        `    ${JSON.stringify(profile)} => Some(${JSON.stringify(entry.registration)})`);
    }),
    '    _ => None',
    '  }',
    '}',
  ]),
  '',
].join('\n');
const externalModuleSpecifier = (path: string) => moduleSpecifier(output, path);
const entries: NodeEntry[] = buildInputs === undefined ? [] : buildInputs.nodeEntries.map(entry => ({
  name: entry.name, module: externalModuleSpecifier(entry.modulePath),
  symbol: entry.symbol, compute: entry.compute,
}));
for (const {name, path, node: entry, compute} of selection ?? []) {
  if (entry === undefined) continue;
  const connectorOwnedModule = `adapters/connectors/${name}/node/strategy-bundle.mjs`;
  const standaloneModule = /^adapters\/[a-z0-9_-]+\/strategy-bundle\.mjs$/.test(entry.module);
  if (!(entry.module === connectorOwnedModule || standaloneModule) ||
      !existsSync(join(root, entry.module))) {
    throw new Error(`Invalid strategy contribution: ${path}`);
  }
  entries.push({name, module: relative(dirname(output), join(root, entry.module)), symbol: entry.export, compute: compute!});
}
const moduleLiteral = (entry: NodeEntry) => buildInputs === undefined ? `'${entry.module}'` : JSON.stringify(entry.module);
const source = `// Generated by scripts/connector-node-bundles.mjs; edit connector manifests.\n` + (loading === 'static' ?
  entries.map((entry, index) => `import {${entry.symbol} as contribution${index}} from ${moduleLiteral(entry)};\n`).join('') +
  `\nexport function installStrategyContributions(moon, setup, checked, options) {\n` +
  `  const factories = new Map([\n` +
  entries.map((entry, index) => `    ['${entry.name}', contribution${index}],\n`).join('') +
  `  ]);\n` +
  `  const keys = moon.strategyHostModules(setup);\n` +
  `  if (!Array.isArray(keys) || new Set(keys).size !== keys.length ||\n` +
  `      keys.some(key => !factories.has(key))) {\n` +
  `    throw new Error('Configured module has no unique Node implementation');\n` +
  `  }\n` +
  `  return Object.freeze(keys.map(key => factories.get(key)(moon, setup, checked, options?.[key])));\n}\n` :
  `import {installSelectedContributions} from '../host-node/installation.mjs';\n\n` +
  `const loaders = new Map([\n` +
  entries.map(entry => `  ['${entry.name}', () => import(${moduleLiteral(entry)}).then(module => module.${entry.symbol})],\n`).join('') +
  `]);\n\nexport async function installStrategyContributions(moon, setup, checked, options, signal) {\n` +
  `  return installSelectedContributions(loaders, moon, setup, checked, options, signal);\n}\n`);
// The same selected factories supply the static input and output types. The
// external static profile has its own copied assembly, without this loader.
const factoryTypes = entries.map((entry, index) =>
  `type Factory${index} = typeof import(${moduleLiteral(entry)}).${entry.symbol};`);
const factoryNames = entries.map((_, index) => `Factory${index}`);
const strategyTypes = strategyTypesOutput === undefined ? undefined : [
  '// Generated by scripts/connector-node-bundles.mjs; edit connector manifests.',
  ...factoryTypes,
  '',
  "type Runtime = Parameters<typeof import('../host-node/installation.mjs').installSelectedContributions>[1]" +
    factoryNames.map(name => ` & Parameters<${name}>[0]`).join('') + ';',
  `type Check = ${factoryNames.map(name => `Parameters<${name}>[2]`).join(' & ') || '(result: unknown) => unknown'};`,
  `type Contribution = ${factoryNames.map(name => `ReturnType<${name}>`).join(' | ') || 'never'};`,
  '',
  'export declare function installStrategyContributions(',
  '  moon: Runtime, setup: unknown, checked: Check, options?: unknown,',
  "  signal?: Pick<AbortSignal, 'throwIfAborted'>,",
  '): Promise<readonly Contribution[]>;',
  '',
].join('\n');
const dependencies = new Map<string, string>([
  [`${buildInputs?.host.namespace ?? 'actql/actql'}/${assembly}`, 'builtin'],
  ['actql/actql/physical_host_dispatch', 'host_driver'],
  ['actql/actql/physical_strategy_host', 'strategy'],
  ['actql/actql/physical_resources', 'resources'],
  ['actql/actql/execution_relation', 'execution'],
  ['actql/actql/connector_sdk', 'connector'],
  ['actql/actql/encode_core', 'encode'],
  ['actql/actql/run_publication', 'publication'],
  ['actql/actql/run_publication_host', 'publication_host'],
  ['actql/actql/publication_payload', 'payload'],
  ['actql/actql/execution_site', 'site'],
  ['actql/actql/remote_site_protocol', 'remote'],
  ['actql/actql/remote_credential', 'credential'],
  ['actql/actql/remote_bundle', 'bundle'],
  ['actql/actql/physical_manifest', 'manifest'],
  ...(nativeRemoteStandard ? [
    ['actql/actql/execution_query', 'query'],
    ['actql/actql/pipeline_check_context', 'context'],
    [
    'actql/actql/platform_native/remote_standard_host',
    'remote_standard',
    ],
  ] : []) as [string, string][],
]);
const hasLocalCarrierBridge = existsSync(
  join(sourceRoot, bridgePackage, 'local_carrier_bridge.mbt'),
);
const hasClientProgramBridge = existsSync(
  join(sourceRoot, bridgePackage, 'client_program_bridge.mbt'),
);
if (hasLocalCarrierBridge || hasClientProgramBridge) {
  dependencies.set('actql/actql/connectors/local/driver', 'local_driver');
}
const type = (value: ComputeTypeReference) => {
  if (!dependencies.has(value.package)) dependencies.set(value.package, `binding${dependencies.size}`);
  return `@${dependencies.get(value.package)}.${value.type}`;
};
const host = '@builtin.ConfiguredComputeHost[@strategy.RunIssue]';
let template = readFileSync(buildInputs === undefined
  ? join(coreRoot, 'scripts/templates/strategy-node.mbt')
  : buildInputs.resolveFile('actql/actql', 'scripts/templates/strategy-node.mbt'), 'utf8');
const usageMarker = '    // CORE_LEDGER_USAGE_VALUES';
if (template.split(usageMarker).length !== 2) throw Error('Invalid Core ledger usage projection marker');
template = template.replace(usageMarker, renderStrategyLedgerUsage(readFileSync(
  buildInputs === undefined ? join(coreRoot, 'src/physical_resources/ledger.mbt')
    : buildInputs.resolveFile('actql/actql', 'src/physical_resources/ledger.mbt'), 'utf8')));
// Only a selected Local module can project its sealed producer metadata.
// Keep unrelated backend assemblies independent and explicitly legacy.
const publicationPolicyBlock = /  \/\/ LOCAL_PUBLICATION_BRIDGE_POLICY_BEGIN[\s\S]*?  \/\/ LOCAL_PUBLICATION_BRIDGE_POLICY_END\n/;
if (entries.some(({name}) => name === 'local')) {
  const path = 'actql/actql/connectors/local/driver';
  if (!dependencies.has(path)) dependencies.set(path, `binding${dependencies.size}`);
  template = template.replaceAll('@publication_local_driver', `@${dependencies.get(path)}`)
    .replace('  // LOCAL_PUBLICATION_BRIDGE_POLICY_BEGIN\n', '')
    .replace('  // LOCAL_PUBLICATION_BRIDGE_POLICY_END\n', '');
} else {
  template = template.replace(publicationPolicyBlock,
    '  let bridge_limits : @execution.ManagedPublicationBridgeLimits? = None\n');
}
if (!nativeRemoteStandard) {
  template = template.replace(
    /\/\/ NATIVE_REMOTE_STANDARD_BEGIN[\s\S]*?\/\/ NATIVE_REMOTE_STANDARD_END\n?/,
    '',
  );
} else {
  template = template
    .replace('// NATIVE_REMOTE_STANDARD_BEGIN\n', '')
    .replace('// NATIVE_REMOTE_STANDARD_END\n', '');
}
template = credentialHttp
  ? template.replace('// NODE_CREDENTIAL_HTTP_BEGIN\n', '').replace('// NODE_CREDENTIAL_HTTP_END\n', '')
  : template.replace(/\/\/ NODE_CREDENTIAL_HTTP_BEGIN[\s\S]*?\/\/ NODE_CREDENTIAL_HTTP_END\n\n/, '');
let bridge = '// Generated by scripts/connector-node-bundles.mjs; edit the common template or manifests.\n' +
  template;
const managedStartIssues = [];
for (const {name, compute: c} of entries) {
  // These fields are validated by the Compute assembly generator. No code,
  // module names or payload rules are inferred from runtime connector IDs.
  if (!/^[a-z][a-z0-9_]*$/.test(name) || !/^[a-z][a-z0-9_]*$/.test(c.registration)) throw new Error('Invalid bridge declaration');
  const moduleType = type({package:c.package, type:c.module});
  const pkg = moduleType.slice(0, moduleType.lastIndexOf('.'));
  const result = c.dispatch_result === 'Unit' ? 'Unit' : Array.isArray(c.dispatch_result)
    ? `(${c.dispatch_result.map(type).join(', ')})` : type(c.dispatch_result);
  const projection = c.js_dispatch_projection;
  const jsResult = projection === undefined ? result : `${pkg}.${projection.type}`;
  const projectDispatch = projection === undefined ? 'value' : `${pkg}.${projection.project}(value)`;
  bridge += `
///|
#export_name("strategyModule_${name}_Registration")
pub fn ${name}_registration(setup : ${host}) -> @connector.CapabilityRegistration {
  ${pkg}.${c.registration}(@builtin.configured_${name}_module(@builtin.configured_host_modules(setup)).unwrap())
}

///|
#export_name("strategyModule_${name}_Dispatch")
pub fn ${name}_dispatch(
  setup : ${host},
  task : @host_driver.PreparedTaskDispatch,${c.completion_dispatch ? '\n  completion_ready : () -> Bool,' : ''}
) -> ${jsResult} raise NodeHostFailure {
  match @builtin.dispatch_${name}${c.completion_dispatch ? '_with_completion_admission' : ''}(@builtin.configured_host_modules(setup),
    @host_driver.compute_host_dispatch(@builtin.configured_host_runtime(setup)), task${c.completion_dispatch ? ', completion_ready' : ''}) {
    Ok(value) => ${projectDispatch}
    Err(MissingImplementation) => raise InvalidCommand
    Err(Implementation(issue)) => raise Execution(issue)
  }
}
`;
  if (c.managed_dispatch) {
    const managedResult = `${type(c.managed_dispatch_result!)}[Int]${c.managed_dispatch_optional === true ? '?' : ''}`;
    const borrowOutputs = c.managed_dispatch_output_view === true;
    const exportName = `#export_name("strategyModule_${name}_ManagedDispatch")\n`;
    bridge += `
///|
${borrowOutputs ? exportName : ''}pub fn ${name}_managed_dispatch(
  setup : ${host},
  completed : ${borrowOutputs ? 'FixedArray' : 'Array'}[@execution.ManagedCompletedOutput[Int]],
  output_file_bytes : Int64,
) -> ${managedResult} raise NodeHostFailure {
  let obligations = match @strategy.captured_next_managed_obligations(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
    @host_driver.compute_host_max_entries(
      @builtin.configured_host_runtime(setup),
    ),
  ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
  match @builtin.dispatch_managed_${name}(
    @builtin.configured_host_modules(setup), ${borrowOutputs ? 'completed.exact_view()' : 'completed'}, obligations,
    output_file_bytes,
  ) {
    Ok(value) => value
    Err(MissingImplementation) => raise InvalidCommand
    Err(Implementation(issue)) => raise Execution(issue)
  }
}
`;
    if (!borrowOutputs) {
      bridge += `
///|
${exportName}pub fn ${name}_managed_dispatch__js(
  setup : ${host},
  completed : FixedArray[@execution.ManagedCompletedOutput[Int]],
  output_file_bytes : Int64,
) -> ${managedResult} raise NodeHostFailure {
  ${name}_managed_dispatch(setup, Array::from_fixed_array(completed), output_file_bytes)
}
`;
    }
    if (c.managed_duration) {
      bridge += `
///|
#export_name("strategyModule_${name}_ManagedDuration")
pub fn ${name}_managed_duration(
  setup : ${type(c.managed_dispatch_result!)}[Int],
) -> Int64? {
  ${pkg}.${c.managed_duration}(setup)
}
`;
    }
    if (c.managed_capacity) {
      bridge += `
///|
#export_name("strategyModule_${name}_ManagedCapacity")
pub fn ${name}_managed_capacity(
  setup : ${type(c.managed_dispatch_result!)}[Int],
) -> (Int64, Int64)? {
  ${pkg}.${c.managed_capacity}(setup)
}
`;
    }
    if (c.managed_start) {
      const managedStart = `${type(c.managed_start_result!)}[Int]`;
      const managedIssue = name.split('_').map(part =>
        part[0].toUpperCase() + part.slice(1)).join('') + 'ManagedStart';
      managedStartIssues.push(`  ${managedIssue}(${type(c.managed_start_error!)})`);
      bridge += `
///|
#export_name("strategyModule_${name}_ManagedStart")
pub fn ${name}_managed_start(
  setup : ${type(c.managed_dispatch_result!)}[Int],
) -> ${managedStart} raise NodeHostFailure {
  match ${pkg}.${c.managed_start}(setup) {
    Ok(value) => value
    Err(issue) => raise ${managedIssue}(issue)
  }
}
`;
    }
  }
}
bridge = bridge.replace('  // MANAGED_START_ISSUES', managedStartIssues.join('\n'));
dependencies.set('actql/actql/effect_application', 'effect');
dependencies.set('actql/actql/remote_transfer', 'transfer');
// The common output receipt bridge projects canonical UTF-8 payload bytes.
dependencies.set('moonbitlang/core/encoding/utf8', 'utf8');
if (existsSync(join(sourceRoot, bridgePackage, 'client_sdk_delivery_storage_bridge.mbt'))) {
  dependencies.set('actql/actql/client_local_run', 'client_local_run');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_infer_bridge.mbt'))) {
  dependencies.set('actql/actql/model_execution', 'model');
  dependencies.set('actql/actql/client_infer_host', 'infer_host');
  dependencies.set('actql/actql/value_admission', 'admitted');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_node_canonical_root.mbt')) ||
    (bridgePackage === 'connectors_builtin_node' || bridgePackage === 'connectors_builtin_node_rela') &&
    existsSync(join(sourceRoot, 'connectors_builtin_node', 'client_node_ordinary_asset_bridge.mbt'))) {
  dependencies.set('actql/actql/initial_control_bootstrap', 'startup');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_model_mock_answers_bridge.mbt'))) {
  dependencies.set('actql/actql/connectors/mock/model', 'mock_model');
}
// The Request Graph bridge reads the actual admitted Provider role even in
// RelA's assembly, which has no direct Infer runtime bridge.
if (existsSync(join(sourceRoot, bridgePackage, 'client_preparation_root_bridge.mbt'))) {
  dependencies.set('actql/actql/model_execution', 'model');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_broad_residual.mbt'))) {
  dependencies.set('actql/actql/connectors_builtin/broad_source', 'broad_source');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_duckdb_ordered_source_bridge.mbt'))) {
  dependencies.set('actql/actql/connectors_builtin/native_engine', 'native_engine');
}
if (existsSync(join(sourceRoot, bridgePackage,
  'client_program_bridge.mbt'))) {
  dependencies.set('actql/actql/client_local_host', 'client_local_host');
  dependencies.set('actql/actql/canonical_json', 'identity');
  dependencies.set('actql/actql/physical_cost', 'cost');
  dependencies.set('moonbitlang/core/json', 'json');
  dependencies.set('actql/actql/connectors/local', 'local');
  dependencies.set('actql/actql/lowering_relation', 'lower');
  dependencies.set('actql/actql/check_environment', 'check_environment');
  dependencies.set('actql/actql/value_admission', 'admitted');
  dependencies.set('actql/actql/program_check', 'program_check');
  dependencies.set('actql/actql/effect_program_binding', 'effect_binding');
  dependencies.set('actql/actql/stage_syntax', 'stage_syntax');
  dependencies.set('actql/actql/source_value', 'source');
  dependencies.set('actql/actql/decode_core', 'decode');
  dependencies.set('moonbitlang/core/encoding/utf8', 'utf8');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_node_effect_source_retirement_files.mbt'))) {
  dependencies.set('moonbitlang/core/string', 'string');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_effect_declaration_publication.mbt'))) {
  dependencies.set('actql/actql/connectors_builtin/http_effects', 'http_effects');
}
// Request construction and its shared typed-failure projection borrow the
// existing Source DATA. Other bridge packages do not gain an unused import.
if (existsSync(join(sourceRoot, bridgePackage,
  'client_preparation_root_bridge.mbt')) || existsSync(join(sourceRoot,
  bridgePackage, 'client_program_bridge.mbt'))) {
  dependencies.set('actql/actql/stage_parameters', 'stage_parameters');
  dependencies.set('actql/actql/client_infer_host', 'infer_host');
}
// A bridge package may also contain the handwritten Carrier adapter. Keep its
// runtime dependency after generated connector aliases so their stable names
// continue to match that adapter. Other generated bridge packages do not gain
// the dependency.
if (existsSync(join(sourceRoot, bridgePackage,
  'client_program_bridge.mbt'))) {
  dependencies.set('actql/actql/sourceview_resolution', 'acquisition');
  dependencies.set('actql/actql/query_planning', 'planning');
  const manifestPath = join(sourceRoot,
    bridgePackage === 'connectors_builtin_node_rela'
      ? 'connectors_builtin_node' : bridgePackage,
    'client-program-dependencies.json');
  if (existsSync(manifestPath)) {
    const manifest = JSON.parse(readFileSync(manifestPath, 'utf8')) as UncheckedDependencies;
    if (Object.keys(manifest).join() !== 'imports' ||
        !Array.isArray(manifest.imports)) {
      throw new Error(`Invalid Client bridge dependencies: ${manifestPath}`);
    }
    for (const entry of manifest.imports) {
      if (entry === null || typeof entry !== 'object' ||
          Object.keys(entry).sort().join() !== 'alias,path' ||
          typeof entry.path !== 'string' ||
          !/^actql\/actql\/[a-z0-9_/]+$/.test(entry.path) ||
          typeof entry.alias !== 'string' ||
          !/^[a-z][a-z0-9_]*$/.test(entry.alias) ||
          dependencies.has(entry.path) ||
          [...dependencies.values()].includes(entry.alias)) {
        throw new Error(`Invalid Client bridge dependency: ${manifestPath}`);
      }
      dependencies.set(entry.path, entry.alias);
    }
  }
  if (selectedFamilies) {
    dependencies.set('actql/actql/client_local_host/installed_families', 'installed_families');
  }
}
if (hasLocalCarrierBridge) {
  dependencies.set(
    'actql/actql/managed_carrier_runtime',
    'carrier_runtime',
  );
}
const executionDependencies = join(sourceRoot, bridgePackage,
  'client-execution-dependencies.json');
if (existsSync(executionDependencies)) {
  const manifest = JSON.parse(readFileSync(executionDependencies, 'utf8')) as UncheckedDependencies;
  if (Object.keys(manifest).join() !== 'imports' ||
      !Array.isArray(manifest.imports)) {
    throw new Error(`Invalid Client execution dependencies: ${executionDependencies}`);
  }
  for (const entry of manifest.imports) {
    if (entry === null || typeof entry !== 'object' ||
        Object.keys(entry).sort().join() !== 'alias,path' ||
        typeof entry.path !== 'string' ||
        !/^actql\/actql\/[a-z0-9_/]+$/.test(entry.path) ||
        typeof entry.alias !== 'string' ||
        !/^[a-z][a-z0-9_]*$/.test(entry.alias) ||
        dependencies.has(entry.path) ||
        [...dependencies.values()].includes(entry.alias)) {
      throw new Error(`Invalid Client execution dependency: ${executionDependencies}`);
    }
    dependencies.set(entry.path, entry.alias);
  }
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_node_values_read_material.mbt'))) {
  dependencies.set('moonbitlang/core/async', 'async');
}
// The handwritten execution-authorization adapter lets the Host gate and the
// activation grant share one runtime, so an evaluated dispatch action reaches
// the captured Run without a second evaluation.
if (existsSync(join(sourceRoot, bridgePackage, 'authorization_bridge.mbt'))) {
  dependencies.set('actql/actql/execution_authorization', 'authorization');
  dependencies.set('moonbitlang/core/debug', 'debug');
}
if (hasClientProgramBridge) {
  dependencies.set('actql/actql/stage_results', 'effect_results');
  dependencies.set('actql/actql/source_frontend', 'source_frontend');
  dependencies.set('actql/actql/query_program', 'query_program');
  dependencies.set('actql/actql/query_syntax', 'query_syntax');
}
// Keep numbered connector aliases stable when adding a shared bridge import.
dependencies.set('actql/actql/run_publication_js', 'publication_js');
if (hasClientProgramBridge || existsSync(join(sourceRoot, bridgePackage, 'client_node_result_payload_read.mbt'))) {
  dependencies.set('actql/actql/platform_node/unkeyed_crypto', 'node_crypto');
}
if (credentialHttp) dependencies.set('actql/actql/connector_io', 'credential_io');
if (existsSync(join(sourceRoot, bridgePackage, 'client_node_generated_content_store.mbt'))) {
  dependencies.set('actql/actql/physical_operations', 'physical');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_node_effect_recipe_admission.mbt'))) {
  dependencies.set('actql/actql/platform_node/effect_recipe', 'effect_recipe');
}
if (existsSync(join(sourceRoot, bridgePackage, 'client_node_effect_source_retirement_files.mbt'))) {
  dependencies.set('actql/actql/physical_operations/file_reclamation', 'file_reclamation');
  dependencies.set('actql/actql/physical_operations/directory_removal', 'directory_removal');
  dependencies.set('actql/actql/physical_operations/file_replacement', 'file_replacement');
  dependencies.set('actql/actql/physical_operations/file_seal', 'file_seal');
}
if (hasClientProgramBridge) {
  dependencies.set('moonbitlang/core/async/js_async', 'js_async');
}
if (buildInputs !== undefined) {
  for (const path of dependencies.keys()) {
    if (path === `${buildInputs.host.namespace}/${assembly}`) continue;
    // As in resolvePackage's import walk, the pinned compiler supplies its
    // standard library; it is not another external module to acquire.
    if (path.startsWith('moonbitlang/core/')) continue;
    buildInputs.packagePath(path);
  }
}
const manifest = '// Generated by scripts/connector-node-bundles.mjs.\n' +
  'supported_targets = "js"\n\npkgtype(kind: "foreign_library")\n\nimport {\n' +
  [...dependencies].map(([path, name]) => `  "${path}" @${name},\n`).join('') + '}\n' +
  (bridgePackage === 'connectors_builtin_node' && hasClientProgramBridge
    ? '\nimport {\n  "actql/actql/relation_schema" @schema,\n  "actql/actql/frontend_source_map" @source_origin,\n} for "wbtest"\n'
    : '');
if (options.bridgeImportAliases) {
  for (const [alias, authoredAlias] of Object.entries(options.bridgeImportAliases)) {
    bridge = bridge.replace(new RegExp(`@${alias}\\b`, 'g'), `@${authoredAlias}`);
  }
}
bridge = execFileSync(formatter, ['-'], {input: bridge, encoding: 'utf8'});
const formattedManifest = execFileSync(formatter, ['-', '-file-type', 'pkg'], {input:manifest, encoding:'utf8'});
const httpSource = registryDirectory === undefined ? undefined : renderHttpSourceRegistry(selection!);
const httpSourceOutputs = httpSource === undefined ? [] : [
  [registryOutputs[0]!, execFileSync(formatter, ['-'], {input: httpSource.registry, encoding: 'utf8'})],
  [registryOutputs[1]!, execFileSync(formatter, ['-', '-file-type', 'pkg'],
    {input: httpSource.manifest, encoding: 'utf8'})],
];
const httpEffects = effectRegistryDirectory === undefined ? undefined : renderHttpEffectRegistry(selection!);
const httpEffectOutputs = httpEffects === undefined ? [] : [
  [effectRegistryOutputs[0]!, execFileSync(formatter, ['-'], {input: httpEffects.registry, encoding: 'utf8'})],
  [effectRegistryOutputs[1]!, execFileSync(formatter, ['-', '-file-type', 'pkg'],
    {input: httpEffects.manifest, encoding: 'utf8'})],
];
const portableSourceOutputs = portableSources.map(({name, output}) => {
  const declared = installations.find(entry => entry.name === name);
  const profile = declared?.commonSourceProfile ?? declared?.source?.profileVersion;
  if (declared === undefined || profile === undefined) throw new Error(`Missing portable Source declaration: ${name}`);
  const literal = JSON.stringify;
  const generated = `// Generated from the connector-bundle.json Source declaration.

  ///|
  pub const ACQUISITION_PROFILE : String = ${literal(profile)}
  ///|
  pub const ACQUISITION_REVISION : String = ${literal(declared.revision)}
  ///|
  pub let acquisition_response_headers : Array[String] = ${literal(declared.responseHeaders)}
  ///|
  pub fn[A] acquisition_bundle(
    prepare : (@connector.CapabilityRegistry, @connector.CapabilityRegistration) -> A,
  ) -> @connector.ProfileBundle[A, Unit, Unit] {
    {
      bundle: {
        name: ${literal(declared.registration)},
        acquisition: Some(prepare),
        fixed_compute: None,
        effect: None,
      },
      acquisition_profile: Some(ACQUISITION_PROFILE),
      effect_profile: None,
    }
  }
  `;
  return [output, execFileSync(formatter, ['-'], {input: generated, encoding: 'utf8'})];
});
if (!options.reuseComputeAssembly) {
  checkComputeAssembly(root, write, {selection, directory:assembly, buildInputs});
}
for (const [path, text] of [[output, source], ...httpSourceOutputs, ...httpEffectOutputs, ...portableSourceOutputs, ...portableData.map(({output, text}) => [output, text]),
  ...(strategyTypesOutput === undefined ? [] : [[strategyTypesOutput, strategyTypes!]]),
  ...(installationSource === undefined ? [] : [[installationOutput, installationSource],
    [installationTypesOutput, installationTypes!]]),
  ...(physicalEngines ? [[engineOutput, generatePhysicalEngines(installations, engineOutput, root)],
    [engineTypesOutput, '// Generated from connector-owned physical engine declarations.\n' +
      'export declare function loadPhysicalEngine(registration: string, signal?: AbortSignal): Promise<unknown>;\n']] : []),
  ...(profilesOutput === undefined ? [] : [[profilesOutput, profiles!]]),
  [join(sourceRoot, bridgePackage, 'bridge.generated.mbt'), bridge],
  ...(options.bridgeImportAliases ? [] : [[join(sourceRoot, bridgePackage, 'moon.pkg'), formattedManifest]])]) {
  if (write) { mkdirSync(dirname(path), {recursive:true}); writeFileSync(path, text); }
  else if (!existsSync(path) || readFileSync(path, 'utf8') !== text) throw new Error(`Node connector assembly is stale: ${path}`);
}
return entries.length;
}


export function checkRelaNodeAssembly(root: string, write = false) {
  checkRelaClientBridges(root, write);
  return checkNodeAssembly(root, write, {
    bridge: 'connectors_builtin_node_rela',
    adapter: 'connectors-builtin-rela',
  });
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  const write = process.argv.includes('--write');
  try {
    console.log(`${checkNodeAssembly(root, write)} selected Node strategy contributions verified.`);
    console.log(`${checkRelaNodeAssembly(root, write)} RelA-only Node strategy contributions verified.`);
  } finally {
    await stop();
  }
}
