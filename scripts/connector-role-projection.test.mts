import {hostBundleInput} from './fixtures/connector-bundle-inputs.mjs';
import {generatePhysicalEngines} from './connector-host-bundles.mjs';
import assert from 'node:assert/strict';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import test, {type TestContext} from 'node:test';
import {checkNodeAssembly, checkHostBundle, readHostBundles, generateInstallations} from './connector-node-bundles.mjs';
import {checkComputeAssembly} from './connector-compute-bundles.mjs';
import {connectorManifestSelection} from './connector-manifest-selection.mjs';
import {installedSourceProfiles} from './connector-host-bundle-contract.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {renderHttpEffectRegistry} from './connector-http-effect-operations.mjs';

const put = (root: string, path: string, bytes: string | Uint8Array) => {
  mkdirSync(dirname(join(root, path)), {recursive: true});
  writeFileSync(join(root, path), bytes);
};
function fixture(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'connector-role-projection-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  mkdirSync(join(root, 'src/connectors'), {recursive: true});
  put(root, 'scripts/templates/strategy-node.mbt', readFileSync(
    new URL('./templates/strategy-node.mbt', import.meta.url)));
  put(root, 'src/physical_resources/ledger.mbt', readFileSync(
    new URL('../src/physical_resources/ledger.mbt', import.meta.url)));
  return root;
}
type Role = 'source' | 'effect';
type RoleDeclaration = {module: string; profileVersion: string;
  exports: {check: string; identityParts: string; load: string}};

function host(root: string, name: string, roles: readonly Role[]) {
  const installation: {registration: string; revision: string; providerBundle: string;
    responseHeaders: string[]} & Partial<Record<Role, RoleDeclaration>> = {registration: name, revision: `${name}/0.1`,
    providerBundle: `connectors/${name}/host_node`, responseHeaders: []};
  put(root, `src/connectors/${name}/host_node/moon.pkg`,
    'supported_targets = "js"\npkgtype(kind: "foreign_library")\n');
  for (const role of roles) {
    const module = `adapters/connectors/${name}/host/${role}.mjs`;
    installation[role] = {profileVersion: `actql-installed-${name}-${role}/0.1`, module,
      exports: {check: 'check', identityParts: 'identity', load: 'load'}};
    put(root, module, 'export function check(value) { return value; }\n' +
      'export function identity(value) { return [value]; }\n' +
      `export function load() { return ${JSON.stringify(`${name}:${role}`)}; }\n`);
  }
  put(root, `src/connectors/${name}/connector-bundle.json`, JSON.stringify(hostBundleInput(installation)));
  return installation;
}
const options = (names: readonly string[]) => ({names, assembly: 'selected_compute', bridge: 'selected_node',
  adapter: 'selected-node', installations: true, nativeRemoteStandard: false});

test('a managed Compute selects only its declared fixed Compute role', t => {
  const root = fixture(t);
  put(root, 'src/connectors/llm/connector-bundle.json', JSON.stringify({compute: {managed: true}}));
  const directory = 'selected_compute';
  const output = join(root, 'src', directory, 'compute.generated.mbt');
  assert.equal(checkComputeAssembly(root, true, {names: ['llm'], directory}), 1);
  const installed = readFileSync(output, 'utf8');
  assert.match(installed, /name: "llm",\s*acquisition: None,\s*fixed_compute: Some\(install\),\s*effect: None/);
  assert.equal(checkComputeAssembly(root, true, {names: [], directory}), 0);
  assert.doesNotMatch(readFileSync(output, 'utf8'), /"llm"/);
});

test('Read-only and Effect-only selection generates no dummy Compute or opposite Host role', async t => {
  const root = fixture(t);
  host(root, 'reader', ['source']);
  host(root, 'writer', ['effect']);
  put(root, 'src/connectors/unselected/connector-bundle.json', 'invalid unselected declaration');
  assert.equal(checkNodeAssembly(root, true, options(['reader', 'writer'])), 0);
  assert.equal(checkNodeAssembly(root, false, options(['reader', 'writer'])), 0);
  const tablePath = join(root, 'adapters/selected-node/installations.generated.mjs');
  const {installedConnectors}: {installedConnectors: Array<{
    name: string; source?: unknown; effect?: unknown;
  }>} = await import(pathToFileURL(tablePath).href);
  assert.deepEqual(installedConnectors.map(entry => entry.name), ['reader', 'writer']);
  assert.doesNotMatch(readFileSync(join(root, 'src/selected_compute/compute.generated.mbt'), 'utf8'), /with_reader|with_writer/);
  const [reader, writer] = readHostBundles(root, {names: ['reader', 'writer']});
  assert.equal(reader?.source?.profileVersion, 'actql-installed-reader-source/0.1');
  assert.equal(reader?.effect, undefined);
  assert.equal(writer?.effect?.profileVersion, 'actql-installed-writer-effect/0.1');
  assert.equal(writer?.source, undefined);
});

test('named HTTP Effect operations preserve the installed profile and reject ambiguous declarations', t => {
  const root = fixture(t);
  const manifest = hostBundleInput(host(root, 'writer', ['effect']));
  const path = 'src/connectors/writer/connector-bundle.json';
  put(root, 'src/connectors/writer/catalog/moon.pkg', 'supported_targets = "+js+wasm+native"\n');
  const update = {
    mappingKind: 'update', resource: 'records', mode: 'SavedMutation', package: 'catalog',
    bindings: {admit: 'admit_saved', profile_fields: 'saved_profile_fields',
      declaration: 'declare_saved', delivery: 'deliver_saved'},
  };
  const operations = {
    'record.update': update,
    'record.delete': {mappingKind: 'delete', resource: 'records', implementation: 'record.update'},
  };
  const wire = JSON.stringify({...manifest, effect: {...manifest.effect, operations}});
  put(root, path, wire);
  const [selected] = connectorManifestSelection(root, {names: ['writer']});
  assert.deepEqual(selected?.httpEffectOperations?.map(({name, mappingKind, resource, implementation}) =>
    ({name, mappingKind, resource, implementation})), [
    {name: 'record.delete', mappingKind: 'delete', resource: 'records', implementation: 'record.update'},
    {name: 'record.update', mappingKind: 'update', resource: 'records', implementation: 'record.update'},
  ]);
  assert.equal(readHostBundles(root, {names: ['writer']})[0]?.effect?.profileVersion,
    'actql-installed-writer-effect/0.1');

  const remove = {...update, mappingKind: 'delete',
    bindings: {...update.bindings, delivery: 'deliver_delete'}};
  const distinct = {...operations, 'record.delete': remove};
  put(root, path, JSON.stringify({...manifest, effect: {...manifest.effect, operations: distinct}}));
  const [writer] = connectorManifestSelection(root, {names: ['writer']});
  assert.deepEqual(writer?.httpEffectOperations?.map(op => [op.implementation, op.handler?.bindings.delivery]),
    [['record.delete', 'deliver_delete'], ['record.update', 'deliver_saved']]);
  const invalid = [
    {...distinct, 'record.delete': {...remove, bindings: {...remove.bindings, admit: 'other_profile'}}},
    {...operations, 'another.update': {...update, resource: undefined}},
    {...operations, 'record.delete': {...operations['record.delete'], implementation: 'foreign.delete'}},
    {...operations, 'record.update': {...update, mode: 'Unknown'}},
    {...operations, 'record.update': {...update, package: '../other'}},
  ];
  for (const declarations of invalid) {
    put(root, path, JSON.stringify({...manifest, effect: {...manifest.effect, operations: declarations}}));
    assert.throws(() => readHostBundles(root, {names: ['writer']}), /Invalid shared HTTP Effect operations/);
  }
  put(root, path, wire.replace('"record.update":', '"record.update":{},"record.update":'));
  assert.throws(() => readHostBundles(root, {names: ['writer']}), /Invalid shared HTTP Effect operations/);
});

test('two published Effect connectors generate their own target and observation bindings without a shared Catalog import', t => {
  const root = fixture(t);
  const names = ['first', 'second'];
  for (const name of names) {
    const manifest = hostBundleInput(host(root, name, ['effect']));
    for (const module of ['write', 'target']) {
      put(root, `src/connectors/${name}/${module}/moon.pkg`, 'supported_targets = "+js+wasm+native"\n');
    }
    const operation = {
      mappingKind: 'update', mode: 'PublishedMutation', package: 'write',
      bindings: {admits_writes: 'admit_writes', declaration: 'declare_write',
        delivery: 'deliver_write', admit_target: 'target.admit_target',
        ...(name === 'first' ? {preparation_observation: 'target.observe_record'} : {})},
    };
    put(root, `src/connectors/${name}/connector-bundle.json`,
      JSON.stringify({...manifest, effect: {...manifest.effect, operations: {'record.update': operation}}}));
  }
  const selection = connectorManifestSelection(root, {names});
  const {registry, manifest} = renderHttpEffectRegistry(selection);
  const declarations = [...registry.matchAll(/declaration: (@\w+\.declare_write),/g)].map(entry => entry[1]);
  const references = [...registry.matchAll(/admit_target: Some\((@\w+\.admit_target)\)/g)].map(entry => entry[1]);
  const writeAliases = names.map(name => manifest.match(new RegExp(`"actql/actql/connectors/${name}/write" @(\\w+),`))?.[1]);
  const targetAliases = names.map(name => manifest.match(new RegExp(`"actql/actql/connectors/${name}/target" @(\\w+),`))?.[1]);
  assert.ok([...writeAliases, ...targetAliases].every(Boolean));
  assert.equal(new Set([...writeAliases, ...targetAliases]).size, 4);
  assert.deepEqual(declarations, writeAliases.map(alias => `@${alias}.declare_write`));
  assert.deepEqual(references, targetAliases.map(alias => `@${alias}.admit_target`));
  const observations = [...registry.matchAll(/preparation_observation: (None|Some\(@\w+\.observe_record\)),/g)];
  assert.deepEqual(observations.map(entry => entry[1]), [`Some(@${targetAliases[0]}.observe_record)`, 'None']);
  assert.doesNotMatch(manifest, /\/catalog"/u);
});

test('published Effect bindings keep distinct packages whose paths differ only at the slash', t => {
  const root = fixture(t);
  const connectors = [
    {name: 'crm', packageName: 'sales_target', resource: 'sales_records', delivery: 'deliver_sales'},
    {name: 'crm_sales', packageName: 'target', resource: 'sales_contacts', delivery: 'deliver_contact'},
  ];
  for (const {name, packageName, resource, delivery} of connectors) {
    const manifest = hostBundleInput(host(root, name, ['effect']));
    put(root, `src/connectors/${name}/${packageName}/moon.pkg`, 'supported_targets = "+js+wasm+native"\n');
    const operation = {
      mappingKind: 'update', resource, mode: 'PublishedMutation', package: packageName,
      bindings: {admits_writes: 'admit_writes', declaration: 'declare_write',
        delivery, admit_target: `${packageName}.admit_target`},
    };
    put(root, `src/connectors/${name}/connector-bundle.json`,
      JSON.stringify({...manifest, effect: {...manifest.effect, operations: {
        'record.delete': {mappingKind: 'delete', resource, implementation: 'record.update'},
        'record.update': operation,
      }}}));
  }
  const selection = connectorManifestSelection(root, {names: connectors.map(({name}) => name)});
  const {registry, manifest} = renderHttpEffectRegistry(selection);
  const imports = [...manifest.matchAll(/"actql\/actql\/connectors\/([^"\n]+)" @(\w+),/g)];
  assert.deepEqual(imports.map(([, path]) => path), ['crm/sales_target', 'crm_sales/target']);
  assert.equal(new Set(imports.map(([, , alias]) => alias)).size, 2);
  for (const [index, {name, resource, delivery}] of connectors.entries()) {
    const alias = imports[index]?.[2];
    const [registration] = registry.matchAll(new RegExp(`let ${name}_effect_1 [^]*?^\\}\\)`, 'gm'));
    assert.ok(registration);
    assert.ok(registration[0].includes(`source_profile: @http_sources.installed_http_source_profile_version("${name}"),`));
    assert.ok(registration[0].includes(`admits_writes: @${alias}.admit_writes,`));
    assert.ok(registration[0].includes(`delivery: @${alias}.${delivery},`));
    assert.ok(registration[0].includes(`admit_target: Some(@${alias}.admit_target),`));
    assert.ok(registry.includes([
      `  ("${name}", [`, '    {', '      name: "record.delete",',
      '      mapping_kind: "delete",', `      resource: Some("${resource}"),`,
      `      handler: ${name}_effect_1,`, '    },', '    {', '      name: "record.update",',
      '      mapping_kind: "update",', `      resource: Some("${resource}"),`,
      `      handler: ${name}_effect_1,`, '    },', '  ]),',
    ].join('\n')));
  }
});

test('a portable Source projects the same installation identity as the Node role', t => {
  const root = fixture(t);
  const installation = host(root, 'reader', ['source']);
  const manifestPath = 'src/connectors/reader/connector-bundle.json';
  const manifest = hostBundleInput(installation);
  const withPortable = {...manifest, acquisition: {...manifest.acquisition, moonbitPackage: 'read'}};
  put(root, manifestPath, JSON.stringify(withPortable));
  put(root, 'src/connectors/reader/read/moon.pkg', 'supported_targets = "+js+wasm+native"\n');
  assert.equal(checkNodeAssembly(root, true, options(['reader'])), 0);
  const path = join(root, 'src/connectors/reader/read/acquisition.generated.mbt');
  const generated = readFileSync(path, 'utf8');
  assert.match(generated, /ACQUISITION_PROFILE : String = "actql-installed-reader-source\/0\.1"/);
  assert.match(generated, /ACQUISITION_REVISION : String = "reader\/0\.1"/);
  assert.match(generated, /name: "reader"/);
  assert.equal(checkNodeAssembly(root, false, options(['reader'])), 0);
  put(root, manifestPath, JSON.stringify({...withPortable, acquisition: {
    ...withPortable.acquisition, moonbitPackage: '../writer',
  }}));
  assert.throws(() => checkNodeAssembly(root, true, options(['reader'])), /Invalid portable Source package/);
  assert.equal(readFileSync(path, 'utf8'), generated);
});

test('a shared Source keeps explicit publication without a Node execution loader', t => {
  const root = fixture(t);
  const installation = host(root, 'reader', ['source']);
  const manifestPath = 'src/connectors/reader/connector-bundle.json';
  const manifest = hostBundleInput(installation);
  const legacy = installation.source!;
  const shared = {package: 'read', kind: 'read', factory: 'admit_reader'};
  const acquisition = {
    moonbitPackage: 'read',
    moonbit: shared,
    node: {...legacy, exports: {check: 'check', identityParts: 'identity', publish: 'publish'}},
  };
  put(root, 'src/connectors/reader/read/moon.pkg', 'supported_targets = "+js+wasm+native"\n');
  put(root, legacy.module, 'export function check(value) { return value; }\n' +
    'export function identity(value) { return [value]; }\n' +
    'export function publish(value) { return value; }\n' +
    'export function load() { throw new Error("retired read"); }\n');
  put(root, manifestPath, JSON.stringify({...manifest, acquisition}));
  assert.equal(checkNodeAssembly(root, true, options(['reader'])), 0);
  assert.equal(checkNodeAssembly(root, false, options(['reader'])), 0);
  const [entry] = readHostBundles(root, {names: ['reader']});
  assert.equal(entry?.source?.profileVersion, legacy.profileVersion);
  assert.deepEqual(entry?.source?.exports, {check: 'check', identityParts: 'identity', publish: 'publish'});

  for (const invalid of [
    {...legacy, exports: {...acquisition.node.exports, load: 'load'}},
    {...acquisition.node, profileVersion: 'actql-installed-foreign-source/0.1'},
  ]) {
    put(root, manifestPath, JSON.stringify({...manifest, acquisition: {...acquisition, node: invalid}}));
    assert.throws(() => checkNodeAssembly(root, true, options(['reader'])), /shared source publication exports/);
  }
});

test('separate shared and Node Source profiles keep both registrations', async t => {
  const root = fixture(t);
  const installation = host(root, 'reader', ['source']);
  const legacy = {...installation.source!, profileVersion: 'actql-installed-reader-keyed-source/0.1'};
  const shared = {package: 'read', kind: 'read', factory: 'admit_reader'};
  put(root, 'src/connectors/reader/read/moon.pkg', 'supported_targets = "+js+wasm+native"\n');
  put(root, 'src/connectors/reader/connector-bundle.json', JSON.stringify({
    ...hostBundleInput(installation), acquisition: {moonbit: shared, node: legacy},
  }));
  assert.equal(checkNodeAssembly(root, true, options(['reader'])), 0);
  assert.equal(checkNodeAssembly(root, false, options(['reader'])), 0);
  const [entry] = readHostBundles(root, {names: ['reader']});
  assert(entry);
  assert.deepEqual(installedSourceProfiles(entry), [legacy.profileVersion, 'actql-installed-reader-source/0.1']);
  assert.equal(entry.source?.profileVersion, legacy.profileVersion);
});

test('explicit empty selection generates empty role projections without reading other manifests', async t => {
  const root = fixture(t);
  put(root, 'src/connectors/broken/connector-bundle.json', 'invalid unselected declaration');
  assert.equal(checkNodeAssembly(root, true, options([])), 0);
  assert.equal(checkNodeAssembly(root, false, options([])), 0);
  assert.deepEqual(readHostBundles(root, {names: []}), []);
  assert.doesNotMatch(readFileSync(join(root, 'src/selected_compute/compute.generated.mbt'), 'utf8'), /let mut count/);
  assert.equal(checkComputeAssembly(root, false, {names: [], directory: 'selected_compute'}), 0);
  const tablePath = 'adapters/selected-node/installations.generated.mjs';
  const {installedConnectors} = await import(pathToFileURL(join(root, tablePath)).href);
  assert.deepEqual(installedConnectors, []);

  const strategy = join(root, 'adapters/selected-node/strategy.generated.mjs');
  const declarations = join(root, 'adapters/selected-node/strategy.generated.d.mts');
  const runtime = readFileSync(strategy, 'utf8');
  const generated = readFileSync(declarations, 'utf8');
  assert.match(generated, /^type Contribution = never;$/m);
  assert.doesNotMatch(generated, /strategy-bundle/);
  const stale = generated + '\n// deliberately stale declaration\n';
  writeFileSync(declarations, stale);
  assert.throws(() => checkNodeAssembly(root, false, options([])), /stale: .*strategy\.generated\.d\.mts/u);
  assert.equal(readFileSync(declarations, 'utf8'), stale);
  assert.equal(readFileSync(strategy, 'utf8'), runtime);
});

test('mixed selection projects a genuine Compute-only member independently', async t => {
  const root = fixture(t);
  host(root, 'writer', ['effect']);
  const {compute: {moonbit}} = JSON.parse(readFileSync(
    new URL('../src/connectors/local/connector-bundle.json', import.meta.url), 'utf8'));
  put(root, 'src/connectors/local/connector-bundle.json', JSON.stringify({compute: {moonbit}}));
  put(root, 'src/connectors/local/driver/moon.pkg', '');
  assert.equal(checkNodeAssembly(root, true, options(['writer', 'local'])), 0);
  assert.match(readFileSync(join(root, 'src/selected_compute/compute.generated.mbt'), 'utf8'), /with_local/);
  put(root, 'adapters/host-node/installation.mjs', readFileSync(
    new URL('../adapters/host-node/installation.mjs', import.meta.url)));
  const strategyPath = 'adapters/selected-node/strategy.generated.mjs';
  const {installStrategyContributions} = await import(pathToFileURL(join(root, strategyPath)).href);
  assert.deepEqual(await installStrategyContributions({strategyHostModules: () => []}, {}, () => {}), []);
  for (const name of ['local', 'writer']) {
    await assert.rejects(installStrategyContributions({strategyHostModules: () => [name]}, {}, () => {}),
      {message: 'Configured module has no unique Node implementation'});
  }
});

test('Local distribution inventory includes each declared Host role only', t => {
  const root = fixture(t);
  host(root, 'writer', ['effect']);
  const table = join(root, 'adapters/connectors-builtin/installations.generated.mjs');
  put(root, 'adapters/connectors-builtin/installations.generated.mjs',
    generateInstallations(readHostBundles(root), table, root));
  const engines = 'adapters/connectors-builtin/physical-engines.generated.mjs';
  put(root, engines, generatePhysicalEngines(readHostBundles(root), join(root, engines), root));
  const inputs = localNodePackageInputs(root);
  assert.ok(inputs.runtimePackages.includes('connectors/writer/host_node'));
  assert.ok(!inputs.adapterEntries.some(path => path.startsWith('adapters/connectors/writer/host/')));
});

test('unknown names, duplicates and Node strategies without Compute refuse before writing', t => {
  const root = fixture(t);
  host(root, 'reader', ['source']);
  mkdirSync(join(root, 'src/connectors/undeclared'));
  assert.deepEqual(connectorManifestSelection(root).map(entry => entry.name), ['reader']);
  for (const names of [['missing'], ['undeclared'], ['reader', 'reader'], ['../reader'], null]) {
    // Null deliberately crosses the manifest admission boundary.
    assert.throws(() => checkNodeAssembly(root, true, options(names as string[])), /Invalid explicit|Missing selected/);
    assert.equal(existsSync(join(root, 'src/selected_compute')), false);
  }
  const path = join(root, 'src/connectors/reader/connector-bundle.json');
  const bundle = JSON.parse(readFileSync(path, 'utf8'));
  put(root, 'src/connectors/reader/connector-bundle.json', JSON.stringify({...bundle,
    compute: {node: {module: 'adapters/reader/strategy-bundle.mjs', export: 'strategy'}}}));
  assert.throws(() => checkNodeAssembly(root, true, options(['reader'])),
    /Node strategy requires its Compute manifest: reader/);
  assert.equal(existsSync(join(root, 'src/selected_compute')), false);
});

test('Host declarations require a real role and validate every present role', t => {
  const root = fixture(t);
  const valid = host(root, 'example', ['source', 'effect']);
  const path = join(root, 'src/connectors/example/connector-bundle.json');
  const {source, effect, ...shared} = valid;
  for (const installation of [shared, {...shared, source: null}, {...shared, effect: null},
    {...shared, source, effect: {}}, {...shared, effect, source: {}},
    {...valid, effect: {...effect, profileVersion: source!.profileVersion}}]) {
    writeFileSync(path, JSON.stringify(hostBundleInput(installation)));
    assert.throws(() => checkHostBundle(root, 'example', path), /Invalid Host bundle manifest/);
  }
});
