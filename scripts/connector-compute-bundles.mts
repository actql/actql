// Rebuild-time typed composition. Concrete imports are generated exclusively
// from connector-owned declarations, never interpreted by a runtime planner.
import {readFileSync, existsSync, mkdirSync, writeFileSync} from 'node:fs';
import {join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import {connectorManifestSelection} from './connector-manifest-selection.mjs';
import type {ConnectorManifestEntry} from './connector-manifest-selection.mjs';

import type {resolveConnectorBuildInputs} from './connector-build-inputs.mjs';

// Unchecked declaration views. The existing shape, identifier, ownership and
// result guards below remain the admission boundary for these JSON inputs.
export type ComputeTypeReference = {package: string; type: string};
type ComputePolicy = {configuration: string; prepare: string; install: string; work_slots: string};
export type UncheckedComputeManifest = {
  package: string; module: string; configuration: string; configure: string;
  registration: string; validate_binding: string; contribution: string; dispatch: string;
  dispatch_result: 'Unit' | ComputeTypeReference | ComputeTypeReference[];
  js_dispatch_projection?: {project: string; type: string};
  dispatch_error: ComputeTypeReference; estimate_error: ComputeTypeReference;
  estimate_policy: ComputePolicy | null; resource_policy: ComputePolicy | null;
  synchronous_dispatch?: string; completion_dispatch?: string;
  managed_dispatch?: string; managed_dispatch_result?: ComputeTypeReference;
  managed_dispatch_optional?: boolean; managed_dispatch_output_view?: true; managed_start?: string;
  managed_start_result?: ComputeTypeReference; managed_start_error?: ComputeTypeReference;
  managed_duration?: string; managed_capacity?: string;
};
type ComputeEntry = {name: string; manifest: UncheckedComputeManifest; hasSource?: boolean};
type BuildInputs = ReturnType<typeof resolveConnectorBuildInputs>;
type ComputeOptions = {buildInputs?: BuildInputs; names?: readonly string[]; directory?: string;
  selection?: readonly ConnectorManifestEntry[]};
type Alias = (path: string) => string;

const keys = (value: unknown, expected: readonly string[]) => value && typeof value === 'object' && !Array.isArray(value)
  && Object.keys(value).sort().join() === [...expected].sort().join();
const identifier = (value: unknown) => typeof value === 'string' && /^[a-z][a-z0-9_]*$/.test(value);
const typeName = (value: unknown) => typeof value === 'string' && /^[A-Z][A-Za-z0-9]*$/.test(value);
const builtinPackageName = (value: unknown) => typeof value === 'string' && /^actql\/actql\/[a-z][a-z0-9_]*(?:\/[a-z][a-z0-9_]*)*$/.test(value);

export function generateComputeAssembly(entries: readonly ComputeEntry[], {buildInputs}: Pick<ComputeOptions, 'buildInputs'> = {}) {
  const names = new Set();
  const dependencies = new Map([
    ['actql/actql/connector_sdk', 'connector'],
    ['actql/actql/physical_host_dispatch', 'host'],
    ['actql/actql/execution_relation', 'execution'],
  ]);
  const alias: Alias = path => {
    if (!dependencies.has(path)) dependencies.set(path, `binding${dependencies.size}`);
    return dependencies.get(path)!;
  };
  const typed = (value: ComputeTypeReference) => `@${alias(value.package)}.${value.type}`;
  const resultType = (value: UncheckedComputeManifest['dispatch_result']) => value === 'Unit' ? 'Unit'
    : Array.isArray(value) ? `(${value.map(typed).join(', ')})` : typed(value);
  for (const {name, manifest: m} of entries) {
    const resolved = buildInputs?.computeEntries.find(entry =>
      entry.name === name && entry.manifest === m);
    if (buildInputs !== undefined && resolved === undefined) {
      throw new Error('UnresolvedComputeBuildEntry');
    }
    const packagePrefix = resolved?.packagePrefix ?? `actql/actql/connectors/${name}`;
    const namespace = buildInputs?.entries.find(entry => entry.name === name)?.namespace;
    const packageName = (value: unknown) => {
      if (buildInputs === undefined) return builtinPackageName(value);
      if (typeof value !== 'string') return false;
      buildInputs.resolvePackage(value, namespace);
      return true;
    };
    const managed = Object.hasOwn(m, 'managed_dispatch') ||
      Object.hasOwn(m, 'managed_dispatch_result');
    const managedStart = Object.hasOwn(m, 'managed_start') ||
      Object.hasOwn(m, 'managed_start_result') || Object.hasOwn(m, 'managed_start_error');
    const managedDuration = Object.hasOwn(m, 'managed_duration');
    const managedCapacity = Object.hasOwn(m, 'managed_capacity');
    const managedOptional = m.managed_dispatch_optional === true;
    const managedOutputView = Object.hasOwn(m, 'managed_dispatch_output_view');
    const jsProjection = Object.hasOwn(m, 'js_dispatch_projection');
    if (!identifier(name) || names.has(name) ||
        !keys(m, ['package', 'module', 'configuration', 'configure', 'registration', 'validate_binding', 'contribution', 'dispatch', 'dispatch_result', 'dispatch_error', 'estimate_error', 'estimate_policy', 'resource_policy', ...(jsProjection ? ['js_dispatch_projection'] : []), ...(Object.hasOwn(m, 'synchronous_dispatch') ? ['synchronous_dispatch'] : []), ...(Object.hasOwn(m, 'completion_dispatch') ? ['completion_dispatch'] : []), ...(managed ? ['managed_dispatch', 'managed_dispatch_result'] : []), ...(managedOptional ? ['managed_dispatch_optional'] : []), ...(managedOutputView ? ['managed_dispatch_output_view'] : []), ...(managedStart ? ['managed_start', 'managed_start_result', 'managed_start_error'] : []), ...(managedDuration ? ['managed_duration'] : []), ...(managedCapacity ? ['managed_capacity'] : [])]) ||
        (jsProjection && (!keys(m.js_dispatch_projection, ['project', 'type']) ||
          !identifier(m.js_dispatch_projection!.project) || !typeName(m.js_dispatch_projection!.type))) ||
        (Object.hasOwn(m, 'synchronous_dispatch') && !identifier(m.synchronous_dispatch)) ||
        (Object.hasOwn(m, 'completion_dispatch') &&
          (m.dispatch_result !== 'Unit' || !identifier(m.completion_dispatch))) ||
        (Object.hasOwn(m, 'managed_dispatch_optional') &&
          (!managed || typeof m.managed_dispatch_optional !== 'boolean')) ||
        (managedOutputView && (!managed || m.managed_dispatch_output_view !== true)) ||
        (managed && (!identifier(m.managed_dispatch) ||
          !keys(m.managed_dispatch_result, ['package', 'type']) ||
          !packageName(m.managed_dispatch_result!.package) ||
          !typeName(m.managed_dispatch_result!.type))) ||
        (managedStart && (!managed || !identifier(m.managed_start) ||
          !keys(m.managed_start_result, ['package', 'type']) ||
          !packageName(m.managed_start_result!.package) ||
          !typeName(m.managed_start_result!.type) ||
          !keys(m.managed_start_error, ['package', 'type']) ||
          !packageName(m.managed_start_error!.package) ||
          !typeName(m.managed_start_error!.type))) ||
        (managedDuration && (!managed || !identifier(m.managed_duration))) ||
        (managedCapacity && (!managed || !identifier(m.managed_capacity))) ||
        !packageName(m.package) || !(m.package === packagePrefix || m.package.startsWith(`${packagePrefix}/`)) ||
        !typeName(m.module) || !typeName(m.configuration) || !identifier(m.configure) ||
        !identifier(m.registration) || !identifier(m.validate_binding) || !identifier(m.contribution) || !identifier(m.dispatch)) {
      throw new Error('Invalid Compute bundle declaration');
    }
    names.add(name);
    for (const policy of [m.estimate_policy, m.resource_policy]) {
      if (policy !== null &&
          (!keys(policy, ['configuration', 'prepare', 'install', 'work_slots']) ||
           !typeName(policy.configuration) ||
           !identifier(policy.prepare) || !identifier(policy.install) ||
           !identifier(policy.work_slots))) {
        throw new Error('Invalid Compute estimate policy');
      }
    }
    alias(m.package);
    const results = m.dispatch_result === 'Unit' ? []
      : Array.isArray(m.dispatch_result) ? m.dispatch_result : [m.dispatch_result];
    if (Array.isArray(m.dispatch_result) && (results.length < 2 || results.length > 8)) {
      throw new Error('Invalid Compute result tuple');
    }
    for (const result of results) {
      if (!keys(result, ['package', 'type']) || !packageName(result.package) || !typeName(result.type)) {
        throw new Error('Invalid Compute result type');
      }
      alias(result.package);
    }
    if (managed) alias(m.managed_dispatch_result!.package);
    if (managedStart) alias(m.managed_start_result!.package);
    for (const error of [m.dispatch_error, m.estimate_error]) {
      if (!keys(error, ['package', 'type']) || !packageName(error.package) || !typeName(error.type)) {
        throw new Error('Invalid Compute error projection');
      }
      alias(error.package);
    }
  }
  const parameters = entries.map(({name, manifest: m}) =>
    `  with_${name}? : (@${alias(m.package)}.${m.module}, (${typed(m.dispatch_error)}) -> E, (${typed(m.estimate_error)}) -> E)? = None,\n`).join('');
  const count = entries.map(({name}) => `  if with_${name} is Some(_) { count += 1 }\n`).join('');
  const collect = entries.map(({name, manifest: m}) =>
    `  if with_${name} is Some((installed, dispatch_issue, estimate_issue)) {\n` +
    `    entries.push((@${alias(m.package)}.${m.registration}(installed),\n` +
    `      @${alias(m.package)}.${m.contribution}(installed, dispatch_issue, estimate_issue)))\n` +
    `  }\n`).join('');
  const capabilities = entries.map(({name}) =>
    `///|\npub let ${name}_compute_capability : @connector.CapabilityDescription = {\n` +
    `  name: ${JSON.stringify(name)}, acquisition: false, fixed_compute: true, effect: false,\n}\n\n`).join('');
  const sourceComputeCapabilities = entries.filter(({name, hasSource}) =>
    hasSource ?? buildInputs?.hostEntries.some(entry => entry.name === name && entry.source !== undefined))
    .map(({name}) => `///|\npub let ${name}_source_compute_capability : @connector.CapabilityDescription = {\n` +
      `  ..${name}_compute_capability, acquisition: true,\n}\n\n`).join('');
  const banner = '// Generated by scripts/connector-compute-bundles.mjs; edit connector manifests.\n';
  return {
    manifest: banner + 'supported_targets = "+js+wasm+native"\n\nimport {\n' +
      [...dependencies].map(([path, name]) => `  "${path}" @${name},\n`).join('') + '}\n',
    source: banner + capabilities + sourceComputeCapabilities + '///|\n' +
      '/// Pure assembly of an explicit Host implementation subset. Omitted modules\n' +
      '/// remain absent; registration/ownership checks use the shared SDK.\n' +
      'pub fn[E] assemble_compute_contributions(\n' +
      '  registry : @connector.CapabilityRegistry,\n  max_entries : Int,\n' + parameters +
      ') -> Result[@connector.CapabilityImplementations[@host.ComputeContribution[Unit, E]], @connector.CapabilityInstallationIssue] {\n' +
      '  if max_entries < 0 { return Err(InvalidLimits) }\n' +
      `  let ${entries.length ? 'mut ' : ''}count = 0\n` + count +
      '  if count > max_entries { return Err(EntryLimit) }\n' +
      '  let entries : Array[(@connector.CapabilityRegistration, @host.ComputeContribution[Unit, E])] = []\n' + collect +
      '  @connector.install_capability_implementations(registry, entries, max_entries, registry_order=true)\n}\n' + configurationAssembly(entries, alias, typed, resultType),
  };
}

function configurationAssembly(entries: readonly ComputeEntry[], alias: Alias, typed: (value: ComputeTypeReference) => string, resultType: (value: UncheckedComputeManifest['dispatch_result']) => string) {
  const fields = entries.map(({name, manifest: m}) =>
    `  installed_${name} : (@${alias(m.package)}.${m.module}, (${typed(m.dispatch_error)}) -> E, (${typed(m.estimate_error)}) -> E)?\n`).join('');
  const parameters = entries.map(({name, manifest: m}) =>
    `  with_${name}? : (@connector.CapabilityRegistration, @${alias(m.package)}.${m.configuration}, (${typed(m.dispatch_error)}) -> E, (${typed(m.estimate_error)}) -> E)? = None,\n`).join('');
  const registrations = entries.map(({name}) =>
    `  if with_${name} is Some((registration, _, _, _)) { registrations.push((registration, ())) }\n`).join('');
  const prepare = entries.map(({name, manifest: m}) =>
    `  let installed_${name} = match with_${name} {\n` +
    `    None => None\n` +
    `    Some((registration, configuration, dispatch_issue, estimate_issue)) => {\n` +
    `      match @${alias(m.package)}.${m.configure}(driver, registry, registration, configuration) {\n` +
    `        Ok(installed) => Some((installed, dispatch_issue, estimate_issue))\n` +
    `        Err(issue) => return Err(dispatch_issue(issue))\n` +
    `      }\n    }\n  }\n`).join('');
  const passed = entries.map(({name}) => `    with_${name}=installed_${name},\n`).join('');
  const preparedParameters = entries.map(({name, manifest: m}) =>
    `  with_${name}? : (@${alias(m.package)}.${m.module}, (${typed(m.dispatch_error)}) -> E, (${typed(m.estimate_error)}) -> E)? = None,\n`).join('');
  const bindingChecks = entries.map(({name, manifest: m}) =>
    `  if with_${name} is Some((installed, dispatch_issue, _)) {\n` +
    `    match @${alias(m.package)}.${m.validate_binding}(installed, driver, registry) {\n` +
    `      Ok(_) => ()\n      Err(issue) => return Err(dispatch_issue(issue))\n    }\n  }\n`).join('');
  const preparedPassed = entries.map(({name}) => `    with_${name}=with_${name},\n`).join('');
  const preparedStored = entries.map(({name}) => `    installed_${name}: with_${name},\n`).join('');
  const getters = entries.map(({name, manifest: m}) =>
    `\n///|\npub fn[E] configured_${name}_module(value : ConfiguredComputeModules[E]) -> @${alias(m.package)}.${m.module}? {\n  value.installed_${name}.map(value => value.0)\n}\n`).join('');
  const installedKeys = '\n///|\n/// Composition keys only; not capability IDs, resource bindings or dispatch authority.\n' +
    'pub fn[E] configured_compute_module_keys(value : ConfiguredComputeModules[E]) -> Array[String] {\n  let keys = []\n' +
    entries.map(({name}) => `  if value.installed_${name} is Some(_) { keys.push("${name}") }\n`).join('') +
    '  keys\n}\n';
  const dispatches = entries.map(({name, manifest: m}) =>
    `\n///|\n/// Invoke the configured implementation; the connector verifies the exact dispatch ownership.\n` +
    `pub fn[C, E] dispatch_${name}(value : ConfiguredComputeModules[E], host : @host.DispatchHost[C, E], task : @host.PreparedTaskDispatch) -> Result[${resultType(m.dispatch_result)}, ConfiguredDispatchIssue[E]] {\n` +
    `  match value.installed_${name} {\n` +
    `    None => Err(MissingImplementation)\n` +
    `    Some((installed, project, _)) => @${alias(m.package)}.${m.dispatch}(installed, host, task).map_err(issue => Implementation(project(issue)))\n` +
    `  }\n}\n` + (m.completion_dispatch ?
      `\n///|\n/// Invoke an installed implementation with a Host-owned final completion admission.\n` +
      `pub fn[C, E] dispatch_${name}_with_completion_admission(value : ConfiguredComputeModules[E], host : @host.DispatchHost[C, E], task : @host.PreparedTaskDispatch, completion_ready : () -> Bool) -> Result[${resultType(m.dispatch_result)}, ConfiguredDispatchIssue[E]] {\n` +
      `  match value.installed_${name} {\n` +
      `    None => Err(MissingImplementation)\n` +
      `    Some((installed, project, _)) => @${alias(m.package)}.${m.completion_dispatch}(installed, host, task, completion_ready).map_err(issue => Implementation(project(issue)))\n` +
      `  }\n}\n` : '')).join('');
  const managedDispatches = entries.filter(({manifest:m}) => m.managed_dispatch)
    .map(({name, manifest:m}) =>
      `\n///|\n/// Prepare one managed task through the configured implementation.\n` +
    `pub fn[E] dispatch_managed_${name}(value : ConfiguredComputeModules[E], completed : ${m.managed_dispatch_output_view ? 'ArrayView' : 'Array'}[@execution.ManagedCompletedOutput[Int]], obligations : @execution.ManagedObligations, output_file_bytes : Int64) -> Result[${typed(m.managed_dispatch_result!)}[Int]${m.managed_dispatch_optional === true ? '?' : ''}, ConfiguredDispatchIssue[E]] {\n` +
    `  match value.installed_${name} {\n` +
    `    None => Err(MissingImplementation)\n` +
    `    Some((installed, project, _)) => @${alias(m.package)}.${m.managed_dispatch}(installed, completed, obligations, output_file_bytes).map_err(issue => Implementation(project(issue)))\n` +
    `  }\n}\n`).join('');
  return '\n///|\nstruct ConfiguredComputeModules[E] {\n  driver : @host.DispatchDriver\n' + fields +
    '  contributions : @connector.CapabilityImplementations[@host.ComputeContribution[Unit, E]]\n}\n' +
    '\n///|\n/// Assemble the same already-bound modules without configuring them again.\n' +
    '/// Original driver, Run and registry bindings are checked before exposure.\n' +
    'pub fn[E] assemble_configured_compute_modules(\n' +
    '  driver : @host.DispatchDriver,\n  registry : @connector.CapabilityRegistry,\n' +
    '  max_entries : Int,\n  installation_issue : (@connector.CapabilityInstallationIssue) -> E,\n' +
    preparedParameters + ') -> Result[ConfiguredComputeModules[E], E] {\n' +
    bindingChecks +
    '  let contributions = match assemble_compute_contributions(registry, max_entries,\n' + preparedPassed +
    '  ) {\n    Ok(value) => value\n    Err(issue) => return Err(installation_issue(issue))\n  }\n' +
    '  Ok({\n    driver,\n' + preparedStored + '    contributions,\n  })\n}\n' +
    '\n///|\n/// Validate the complete registration subset before invoking any connector factory.\n' +
    '/// Configuration is synchronous and cannot authorize provider I/O or task start.\n' +
    'pub fn[E] configure_compute_modules(\n' +
    '  driver : @host.DispatchDriver,\n  registry : @connector.CapabilityRegistry,\n' +
    '  max_entries : Int,\n  installation_issue : (@connector.CapabilityInstallationIssue) -> E,\n' +
    parameters + ') -> Result[ConfiguredComputeModules[E], E] {\n' +
    '  let registrations : Array[(@connector.CapabilityRegistration, Unit)] = []\n' + registrations +
    '  match @connector.install_capability_implementations(registry, registrations, max_entries) {\n' +
    '    Err(issue) => return Err(installation_issue(issue))\n    Ok(_) => ()\n  }\n' +
    prepare +
    '  assemble_configured_compute_modules(driver, registry, max_entries, installation_issue,\n' + passed +
    '  )\n}\n' +
    '\n///|\npub fn[E] configured_compute_contributions(value : ConfiguredComputeModules[E]) -> @connector.CapabilityImplementations[@host.ComputeContribution[Unit, E]] {\n  value.contributions\n}\n' +
    getters + installedKeys + '\n///|\npub(all) enum ConfiguredDispatchIssue[E] {\n  MissingImplementation\n  Implementation(E)\n}\n' + dispatches + managedDispatches + estimateAssembly(entries, alias) + hostAssembly() + synchronousAssembly(entries, alias);
}

function synchronousAssembly(entries: readonly ComputeEntry[], alias: Alias) {
  return `
///|
/// Invoke an installed in-process implementation by exact registration. External
/// transport modules are not coerced into this synchronous execution contract.
pub fn[E] execute_configured_in_process(value : ConfiguredComputeHost[E], task : @host.PreparedTaskDispatch) -> Result[Unit, ConfiguredDispatchIssue[E]] {
  let selected = @host.prepared_task_registration(task)
` + entries.filter(({manifest:m})=>m.dispatch_result === 'Unit' || m.synchronous_dispatch).map(({name, manifest:m})=>`
  if value.modules.installed_${name} is Some((installed, project, _)) &&
    physical_equal(selected, @${alias(m.package)}.${m.registration}(installed)) {
    return @${alias(m.package)}.${m.synchronous_dispatch ?? m.dispatch}(installed, @host.compute_host_dispatch(value.runtime), task).map_err(issue => Implementation(project(issue)))
  }
`).join('') + '  Err(MissingImplementation)\n}\n';
}

function hostAssembly() {
  return `
///|
/// Standard composition: only an already configured installation and common
/// limits. Connector configuration and typed execution remain in the modules.
struct ConfiguredComputeHost[E] {
  modules : ConfiguredComputeModules[E]
  runtime : @host.ComputeHost[Unit, E]
}

///|
pub fn[E] open_configured_compute_host(
  modules : ConfiguredComputeModules[E],
  registry : @connector.CapabilityRegistry,
  capacity : @connector.FixedComputeCapacity,
  max_entries : Int,
  max_name_bytes : Int,
  max_implementations : Int,
) -> Result[ConfiguredComputeHost[E], @host.ComputeHostIssue[E]] {
  @host.open_compute_host(modules.driver, registry, modules.contributions,
    capacity, max_entries, max_name_bytes, max_implementations).map(runtime => { modules, runtime, })
}

///|
pub fn[E] configured_host_runtime(value : ConfiguredComputeHost[E]) -> @host.ComputeHost[Unit, E] { value.runtime }

///|
pub fn[E] configured_host_modules(value : ConfiguredComputeHost[E]) -> ConfiguredComputeModules[E] { value.modules }

///|
pub fn[E] configured_host_driver(value : ConfiguredComputeHost[E]) -> @host.DispatchDriver { value.modules.driver }
`;
}

function estimateAssembly(entries: readonly ComputeEntry[], alias: Alias) {
  if (!entries.some(({manifest}) => manifest.estimate_policy || manifest.resource_policy)) return '';
  return '\n///|\nstruct ConfiguredEstimatePolicy[E] {\n  install : () -> Result[Unit, E]\n}\n' +
    '\n///|\npub fn[E] install_configured_estimate_policy(policy : ConfiguredEstimatePolicy[E]) -> Result[Unit, E] {\n  (policy.install)()\n}\n' +
    entries.flatMap(({name, manifest: m}) => (['estimate', 'resource'] as const).flatMap(kind => {
      const p = m[`${kind}_policy`];
      if (p === null) return [];
      const pkg = `@${alias(m.package)}`;
      return `\n///|\npub fn ${name}_${kind}_work_slots() -> Int {\n  ${pkg}.${p.work_slots}()\n}\n` +
        `\n///|\n/// Prepare without installing; installation retains the exact module and policy.\n` +
        `pub fn[E] prepare_${name}_${kind}_policy(value : ConfiguredComputeModules[E], settings : ${pkg}.${p.configuration}) -> Result[ConfiguredEstimatePolicy[E], ConfiguredDispatchIssue[E]] {\n` +
        `  guard value.installed_${name} is Some((installed, _, project)) else { return Err(MissingImplementation) }\n` +
        `  match ${pkg}.${p.prepare}(installed, settings) {\n` +
        `    Err(issue) => Err(Implementation(project(issue)))\n` +
        `    Ok(policy) => Ok({ install: () => ${pkg}.${p.install}(installed, policy).map_err(project) })\n` +
        `  }\n}\n`;
    })).join('');
}

export function checkComputeAssembly(root: string, write = false, options: ComputeOptions = {}) {
  const buildInputs = options.buildInputs;
  if (buildInputs !== undefined && (options.names !== undefined || options.selection !== undefined ||
      resolve(root) !== buildInputs.host.root)) {
    throw new Error('InvalidResolvedComputeBuildSelection');
  }
  const selection = buildInputs?.entries ?? options.selection ?? connectorManifestSelection(root, {names: options.names});
  const entries = buildInputs?.computeEntries ?? selection
    .flatMap(entry => entry.compute === undefined ? [] : [{name: entry.name, manifest: entry.compute,
      hasSource: entry.host?.installation.source !== undefined}]);
  const generated = generateComputeAssembly(entries, {buildInputs});
  const managed = selection.filter(entry => entry.managedCompute).map(entry => entry.name);
  if (managed.some(name => !identifier(name)) || new Set(managed).size !== managed.length) {
    throw new Error('Invalid managed Compute bundle declaration');
  }
  generated.source += `\n///|\npub fn[C] managed_compute_bundles(\n` +
    `  ${managed.length === 0 ? '_factory' : 'factory'} : (String) -> ((@connector.CapabilityRegistry, @connector.CapabilityRegistration) -> C)?,\n` +
    ') -> Array[@connector.CapabilityBundle[Unit, C, Unit]] {\n' +
    '  let bundles : Array[@connector.CapabilityBundle[Unit, C, Unit]] = []\n' +
    managed.map(name => `  if factory("${name}") is Some(install) {\n` +
      `    bundles.push({ name: "${name}", acquisition: None, fixed_compute: Some(install), effect: None })\n` +
      '  }\n').join('') + '  bundles\n}\n';
  // Use the pinned formatter as a pure stdin/stdout transformation. Check mode
  // never edits the source tree or invokes contribution factories.
  const formatter = process.env.MOON_HOME ? join(process.env.MOON_HOME, 'bin/moonfmt') : 'moonfmt';
  generated.source = execFileSync(formatter, ['-'], {input: generated.source, encoding: 'utf8'});
  generated.manifest = execFileSync(formatter, ['-', '-file-type', 'pkg'], {input: generated.manifest, encoding: 'utf8'});
  for (const {name, manifest} of entries) {
    const results = manifest.dispatch_result === 'Unit' ? []
      : Array.isArray(manifest.dispatch_result) ? manifest.dispatch_result : [manifest.dispatch_result];
    for (const pkg of [manifest.package, manifest.dispatch_error.package, manifest.estimate_error.package, ...results.map(value => value.package)]) {
      if (buildInputs !== undefined) {
        buildInputs.resolvePackage(pkg, buildInputs.entries.find(entry => entry.name === name)!.namespace);
      } else if (!existsSync(join(root, 'src', pkg.slice('actql/actql/'.length), 'moon.pkg'))) {
        throw new Error(`Missing declared Compute dependency: ${pkg}`);
      }
    }
  }
  const output = options.directory ?? 'connectors_builtin';
  if (!identifier(output)) throw new Error('Invalid Compute composition output');
  const directory = join(buildInputs?.host.sourceRoot ?? join(root, 'src'), output);
  if (buildInputs !== undefined) {
    for (const file of ['moon.pkg', 'compute.generated.mbt']) {
      buildInputs.outputPath(relative(buildInputs.host.root, join(directory, file)));
    }
  }
  if (write) mkdirSync(directory, {recursive: true});
  for (const [file, source] of [['moon.pkg', generated.manifest], ['compute.generated.mbt', generated.source]]) {
    const path = join(directory, file);
    if (write) writeFileSync(path, source);
    else if (!existsSync(path) || readFileSync(path, 'utf8') !== source) {
      throw new Error(`Typed Compute bundle assembly is stale: ${file}`);
    }
  }
  return entries.length + managed.length;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  console.log(`${checkComputeAssembly(root, process.argv.includes('--write'))} rebuild-time Compute contributions verified.`);
}
