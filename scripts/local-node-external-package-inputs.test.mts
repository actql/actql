import assert from 'node:assert/strict';
import {cpSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import test, {type TestContext} from 'node:test';
import './local-node-declared-exports.test.mjs';
import {resolveConnectorBuildInputs} from './connector-build-inputs.mjs';
import {stagePreparedMoonDependencies} from './fixtures/prepared-moon-dependencies.mjs';
import {checkNodeAssembly} from './connector-node-bundles.mjs';
import {localNodePackageInputs,
  type ExternalLocalNodePackageInputs} from './local-node-package-inputs.mjs';
import {buildLocalNodeAdapters, inspectExternalLocalNodeAdapterGraph} from './build-local-node-adapters.mjs';
import {buildExternalLocalNodeRuntime} from './build-runtime-packages.mjs';
type FixtureProvider = {role: string; root: string; name: string};
type AdapterImport = (input: {providers: FixtureProvider[]; helper: string}) => string;
type FixtureOptions = {collision?: boolean; adapterImport?: AdapterImport; deferAdapterImport?: boolean};
type ReviewedContract = {path: string; token: string};
const repository = fileURLToPath(new URL('../', import.meta.url));
function fixture(t: TestContext, {collision = false, adapterImport, deferAdapterImport = false}: FixtureOptions = {}) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-external-inventory-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const host = join(root, 'host'); mkdirSync(join(host, 'src'), {recursive: true});
  writeFileSync(join(host, 'moon.mod'), 'name = "fixture/installed_host"\nversion = "0.0.1"\n' +
    'source = "src"\nimport { "actql/actql@0.0.1", "fixture/external_read@0.0.1", "fixture/external_effect@0.0.1", }\n');
  const providers = ['read', 'effect'].map(role => {
    const source = join(root, role);
    const name = 'external_' + role;
    cpSync(join(repository, 'scripts/fixtures/external-installed', `external-${role}`), source, {recursive: true});
    const engine = `adapters/connectors/${name}/node/engine.mjs`;
    mkdirSync(dirname(join(source, engine)), {recursive: true});
    writeFileSync(join(source, engine), `export function loadInstalledEngine() { return '${name}'; }\n`);
    return {role, root: source, name: `external_${role}`};
  });
  if (collision) {
    const reader = providers[0];
    for (const prefix of ['src/connectors', 'adapters/connectors']) {
      renameSync(join(reader.root, prefix, reader.name), join(reader.root, prefix, 'duckdb'));
    }
    const path = join(reader.root, 'src/connectors/duckdb/connector-bundle.json');
    writeFileSync(path, readFileSync(path, 'utf8').replaceAll('external_read', 'duckdb'));
    reader.name = 'duckdb';
  }
  const applyAdapterImport = () => {
    if (adapterImport !== undefined) {
      const adapter = join(providers[0].root, 'adapters/connectors/external_read/node/engine.mjs');
      const helper = join(dirname(adapter), 'helper.mjs');
      writeFileSync(helper, 'export const independent = 17;\n');
      const target = adapterImport({providers, helper});
      const specifier = isAbsolute(target) ? relative(dirname(adapter), target).split(sep).join('/') : target;
      const prefix = specifier.startsWith('.') || !isAbsolute(target) ? '' : './';
      writeFileSync(adapter, `import ${JSON.stringify(prefix + specifier)};\n` + readFileSync(adapter, 'utf8'));
    }
  };
  if (!deferAdapterImport) applyAdapterImport();
  const inputs = resolveConnectorBuildInputs({target: 'js',
    modules: [{namespace: 'actql/actql', version: '0.0.1', root: repository},
      {namespace: 'fixture/installed_host', version: '0.0.1', root: host},
      ...stagePreparedMoonDependencies(repository, root),
      ...providers.map(entry => ({namespace: `fixture/external_${entry.role}`, version: '0.0.1', root: entry.root}))],
    host: 'fixture/installed_host', connectors: providers.map(entry => ({name: entry.name,
      module: `fixture/external_${entry.role}`, directory: `src/connectors/${entry.name}`}))});
  checkNodeAssembly(host, true, {buildInputs: inputs, installations: true});
  return {host, inputs, providers, applyAdapterImport};
}

test('external inventory separates exact provider build owners from stable distribution keys', async t => {
  const f = fixture(t), inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
  assert.deepEqual(inputs.providerBundles.map(entry => entry.name), ['external_read', 'external_effect']);
  for (const entry of f.providers) {
    const name = `connectors/${entry.name}/host_node`;
    const runtime = inputs.runtimeInputs.find(value => value.package === name)!;
    assert.equal(runtime.moduleRoot, entry.root);
    assert.equal(runtime.target, `src/${name}`);
    assert.equal(runtime.qualifiedPackage, `fixture/external_${entry.role}/${name}`);
    assert.equal(runtime.compiledFile, `fixture/external_${entry.role}/${name}/host_node.js`);
    assert.equal(runtime.file, `${name}/host_node.js`);
    assert.ok(inputs.adapterInputs.some(value => value.ownerRoot === entry.root &&
      value.source.startsWith(entry.root) && value.destination.startsWith(`adapters/connectors/${entry.name}/`)));
    assert.ok(inputs.dataInputs.some(value => value.ownerRoot === entry.root &&
      value.destination.startsWith(`src/connectors/${entry.name}/`)));
  }
  const core = inputs.runtimeInputs.find(entry => entry.package === 'connectors_builtin_node')!;
  assert.equal(core.namespace, 'actql/actql');
  assert.ok(Object.isFrozen(inputs.runtimeInputs));
  const stage = join(f.host, 'package');
  const packaged = inputs.physicalEngines.render(stage);
  assert.ok(!packaged.includes(f.host));
  for (const name of ['external_read', 'external_effect']) {
    const module = join(stage, 'adapters/connectors', name, 'node/engine.mjs');
    mkdirSync(dirname(module), {recursive: true});
    writeFileSync(module, `export function loadInstalledEngine() { return '${name}'; }\n`);
  }
  const table = join(stage, inputs.physicalEngines.destination);
  mkdirSync(dirname(table), {recursive: true});
  writeFileSync(table, packaged);
  const {loadPhysicalEngine} = await import(pathToFileURL(table).href);
  assert.equal(await loadPhysicalEngine('external_read'), 'external_read');
  assert.equal(await loadPhysicalEngine('external_effect'), 'external_effect');
  assert.throws(() => inputs.destinationForAdapter(join(f.providers[0].root, 'unlisted.mjs')),
    /UndeclaredLocalNodeAdapterInput/);
});

test('external production cannot reuse a reviewed Core legacy context before compilation', async t => {
  const f = fixture(t), inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
  const inventory = JSON.parse(readFileSync(join(repository, 'scripts/owned-contract-version-legacy.json'), 'utf8')) as {entries: ReviewedContract[]};
  const reviewed = inventory.entries.find(entry => entry.path.startsWith('src/') &&
    entry.path.endsWith('.mbt') && !/_(?:wb)?test\.mbt$/u.test(entry.path));
  assert(reviewed);
  // Identical bytes/context have a different production owner. They cannot
  // inherit Core's reviewed source admission through a compiled token match.
  writeFileSync(join(f.providers[0].root, 'src/connectors/external_read/host_node/copied.mbt'),
    readFileSync(join(repository, reviewed.path)));
  await assert.rejects(buildExternalLocalNodeRuntime({inputs,
    destination: join(f.host, 'distribution'), compiledDirectory: join(f.host, 'compiled')}),
  /Unadmitted external source contract contexts/u);
});

test('external contract checks follow owned adapter helpers without traversing unrelated package caches', async t => {
  const f = fixture(t, {adapterImport: ({helper}) => helper});
  const provider = f.providers[0].root;
  const metadata = join(provider, 'moon.mod');
  writeFileSync(metadata, readFileSync(metadata, 'utf8').replace('source = "src"', 'source = "."'));
  cpSync(join(provider, 'src/connectors'), join(provider, 'connectors'), {recursive: true});
  const packagePath = join(provider, 'connectors/external_read/host_node/moon.pkg');
  writeFileSync(packagePath, readFileSync(packagePath, 'utf8') +
    '\nimport { "fixture/external_read/unavailable_test", } for "test"\n');
  // A source='.' package can coexist with cache/dependency trees and unrelated
  // links. Only the compiler's declared package closure is production input.
  for (const name of ['_build', '.mooncakes', 'node_modules']) symlinkSync('/unselected-cache', join(provider, name));
  const inventory = JSON.parse(readFileSync(join(repository, 'scripts/owned-contract-version-legacy.json'), 'utf8')) as {entries: ReviewedContract[]};
  const token = inventory.entries.find(entry => entry.path.startsWith('src/') &&
    entry.path.endsWith('.mbt') && !/_(?:wb)?test\.mbt$/u.test(entry.path))!.token;
  writeFileSync(join(provider, 'adapters/connectors/external_read/node/helper.mjs'),
    `export const originalVersion = ${JSON.stringify(token)};\n`);
  const inputs = localNodePackageInputs(f.host, {buildInputs: resolveConnectorBuildInputs({
    target: 'js', modules: f.inputs.modules.map(({namespace, version, root}) => ({namespace, version, root})),
    host: f.inputs.host.namespace,
    connectors: f.providers.map(entry => ({name: entry.name, module: `fixture/external_${entry.role}`,
      directory: `src/connectors/${entry.name}`})),
  })}) as ExternalLocalNodePackageInputs;
  await assert.rejects(buildExternalLocalNodeRuntime({inputs,
    destination: join(f.host, 'distribution'), compiledDirectory: join(f.host, 'compiled')}),
  /Unadmitted external source contract contexts/u);
});

test('external provider cannot replace an existing common Host runtime destination', t => {
  const f = fixture(t, {collision: true});
  assert.throws(() => localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs,
    /ConflictingLocalNodeRuntime:connectors\/duckdb\/host_node/);
});

test('external distribution refuses a stale table and another composition root', t => {
  const f = fixture(t);
  assert.throws(() => localNodePackageInputs(repository, {buildInputs: f.inputs}), /InvalidLocalNodeBuildRoot/);
  writeFileSync(join(f.host, 'adapters/connectors-builtin/physical-engines.generated.mjs'), 'export function loadPhysicalEngine() {}\n');
  assert.throws(() => localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs, /StaleLocalNodePhysicalEngineTable/);
});

test('external adapter graph preserves own helpers and generated physical-engine edges', async t => {
  const f = fixture(t, {adapterImport: ({helper}) => helper});
  const inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
  const graph = await inspectExternalLocalNodeAdapterGraph(inputs);
  assert.ok(Object.keys(graph.metafile.inputs).some(path => path.endsWith('/external_read/node/helper.mjs')));
  assert.ok(Object.keys(graph.metafile.inputs).some(path => path.endsWith('/external_effect/node/engine.mjs')));
  assert.ok(!Object.keys(graph.metafile.inputs).some(path => path.endsWith('/duckdb/host/installed-source.mjs')),
    'external composition does not install an unselected DuckDB Source');

});

test('cross-owner adapter and runtime imports refuse before a producer-relative path can be copied', async t => {
  for (const target of [
    () => join(repository, 'adapters/host-common/runtime-result.mjs'),
    () => join(repository, '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
    ({providers}: Parameters<AdapterImport>[0]) => join(providers[1].root, 'adapters/connectors/external_effect/node/engine.mjs'),
  ]) {
    // Admit the ordinary fixture inventory first. The tested inspector must
    // reject the later foreign edge even when no compiled Core runtime exists;
    // setup graph discovery must not turn this into a missing-file assertion.
    const f = fixture(t, {adapterImport: target, deferAdapterImport: true});
    const inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
    f.applyAdapterImport();
    await assert.rejects(inspectExternalLocalNodeAdapterGraph(inputs), /CrossOwnerLocalNodeAdapterImport/);
  }
});

test('external adapter cannot import a public package absent from the distribution dependency set', async t => {
  const f = fixture(t, {adapterImport: () => '@actql/run-host-core'});
  const inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
  await assert.rejects(inspectExternalLocalNodeAdapterGraph(inputs), /UndeclaredLocalNodeDependency/);
});

test('copying preserves an external author own packages/sdk helper path', async t => {
  const f = fixture(t, {adapterImport: ({providers}) => {
    const helper = join(providers[0].root, 'adapters/connectors/external_read/packages/sdk/index.mjs');
    mkdirSync(dirname(helper), {recursive: true});
    writeFileSync(helper, 'export const independentlyOwned = 19;\n');
    return helper;
  }});
  const inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
  const destination = join(f.host, 'package');
  await buildLocalNodeAdapters({root: f.host, inputs, destination});
  await buildLocalNodeAdapters({root: f.host, inputs, destination, check: true});
  const copied = readFileSync(join(destination,
    'adapters/connectors/external_read/node/engine.mjs'), 'utf8');
  assert.ok(copied.startsWith('import "../packages/sdk/index.mjs";\n'));
  assert.equal(readFileSync(join(destination,
    'adapters/connectors/external_read/packages/sdk/index.mjs'), 'utf8'),
  'export const independentlyOwned = 19;\n');
});


test('external providers cannot import the Core-only source preparation export', async t => {
  const manifest = JSON.parse(readFileSync(join(repository, 'packages/sdk/package.json'), 'utf8'));
  assert.equal(manifest.exports['./_internal/source-preparation'], './internal/private-source-preparation.mjs');
  for (const name of ['@actql/sdk/_internal/source-preparation', '@actql/sdk/_internal/source-preparation/extra']) {
    const f = fixture(t, {adapterImport: () => name});
    const inputs = localNodePackageInputs(f.host, {buildInputs: f.inputs}) as ExternalLocalNodePackageInputs;
    await assert.rejects(inspectExternalLocalNodeAdapterGraph(inputs), /UndeclaredLocalNodeDependency/);
  }
});
