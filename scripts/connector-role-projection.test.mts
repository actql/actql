import {hostBundleInput} from './fixtures/connector-bundle-inputs.mjs';
import assert from 'node:assert/strict';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {compileFunction} from 'node:vm';
import test, {type TestContext} from 'node:test';
import ts from 'typescript';
import {checkNodeAssembly, checkHostBundle, readHostBundles, generateInstallations} from './connector-node-bundles.mjs';
import {checkComputeAssembly} from './connector-compute-bundles.mjs';
import {connectorManifestSelection} from './connector-manifest-selection.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {installedConnectorTable, installedEffectTable, installedConnectorFor,
  loadInstalledConnectorModule, loadInstalledEffectModule} from '../adapters/host-node/installed-connectors.mjs';
import {INSTALLED_DUCKDB_SOURCE_VERSION} from '../adapters/host-node/installed-duckdb-profile.mjs';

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
  assert.equal(installedConnectors[0].effect, undefined);
  assert.equal(installedConnectors[1].source, undefined);
  assert.doesNotMatch(readFileSync(join(root, 'src/selected_compute/compute.generated.mbt'), 'utf8'), /with_reader|with_writer/);
  const sources = installedConnectorTable(installedConnectors);
  const effects = installedEffectTable(installedConnectors);
  assert.deepEqual([...sources.keys()], ['actql-installed-reader-source/0.1']);
  assert.deepEqual([...effects.keys()], ['actql-installed-writer-effect/0.1']);
  assert.equal((await loadInstalledConnectorModule(sources.values().next().value!)).load(), 'reader:source');
  assert.equal((await loadInstalledEffectModule(effects.values().next().value!)).load(), 'writer:effect');
  assert.throws(() => installedConnectorFor(sources,
    {version: 'actql-installed-writer-effect/0.1'}), {code: 'InvalidInstalledSourceProfile'});
});

test('the generated built-in Source matches the handwritten Host installation without adding a table entry', async t => {
  const root = fixture(t);
  const {acquisition} = JSON.parse(readFileSync(
    new URL('../src/connectors/duckdb/connector-bundle.json', import.meta.url), 'utf8'));
  // Test the independent Acquisition role without pulling in the Compute dependency graph.
  put(root, 'src/connectors/duckdb/connector-bundle.json', JSON.stringify({acquisition}));
  assert.equal(checkNodeAssembly(root, true, options(['duckdb'])), 0);
  assert.equal(checkNodeAssembly(root, false, options(['duckdb'])), 0);
  const {bindBuiltinSourceInstallations} = await import(pathToFileURL(
    join(root, 'adapters/selected-node/builtin-source-installations.generated.mjs')).href);
  const {installedConnectors} = await import(pathToFileURL(
    join(root, 'adapters/selected-node/installations.generated.mjs')).href);
  // Evaluate the actual Host initializer in isolation. Its lazy binding only
  // needs a module reference, so this test can run before the SDK build.
  const hostPath = new URL('../adapters/host-node/installed-source.mts', import.meta.url);
  const source = ts.createSourceFile(hostPath.pathname, readFileSync(hostPath, 'utf8'), ts.ScriptTarget.ES2022);
  const declaration = source.statements.filter(ts.isVariableStatement)
    .flatMap(statement => [...statement.declarationList.declarations])
    .find(({name}) => ts.isIdentifier(name) && name.text === 'duckdbInstallation');
  assert.ok(declaration?.initializer, 'the handwritten DuckDB installation is present until A1b');
  const createHandwrittenInstallation = compileFunction(`return (${declaration.initializer.getText(source)});`,
    ['INSTALLED_DUCKDB_SOURCE_VERSION', 'duckdbSourceModule']);
  const duckdbSourceModule = Object.freeze({});
  const handwritten = createHandwrittenInstallation(INSTALLED_DUCKDB_SOURCE_VERSION, duckdbSourceModule);
  const generated = bindBuiltinSourceInstallations({duckdbSourceModule});
  assert.deepEqual(installedConnectors, []);
  assert.equal(generated.length, 1);
  const {source: {load: generatedLoad, ...generatedSource}, ...generatedIdentity} = generated[0];
  const {source: {load: handwrittenLoad, ...handwrittenSource}, ...handwrittenIdentity} = handwritten;
  assert.deepEqual(generatedIdentity, handwrittenIdentity);
  assert.deepEqual(generatedSource, handwrittenSource);
  assert.strictEqual(await generatedLoad(), await handwrittenLoad());
});

test('explicit empty selection generates empty role projections without reading other manifests', t => {
  const root = fixture(t);
  put(root, 'src/connectors/broken/connector-bundle.json', 'invalid unselected declaration');
  assert.equal(checkNodeAssembly(root, true, options([])), 0);
  assert.equal(checkNodeAssembly(root, false, options([])), 0);
  assert.deepEqual(readHostBundles(root, {names: []}), []);
  assert.doesNotMatch(readFileSync(join(root, 'src/selected_compute/compute.generated.mbt'), 'utf8'), /let mut count/);
  assert.equal(checkComputeAssembly(root, false, {names: [], directory: 'selected_compute'}), 0);
  assert.equal(installedConnectorTable([]).size, 0);
  assert.equal(installedEffectTable([]).size, 0);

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

test('mixed selection projects a genuine Compute-only member independently', t => {
  const root = fixture(t);
  host(root, 'writer', ['effect']);
  const {compute: {moonbit}} = JSON.parse(readFileSync(
    new URL('../src/connectors/local/connector-bundle.json', import.meta.url), 'utf8'));
  put(root, 'src/connectors/local/connector-bundle.json', JSON.stringify({compute: {moonbit}}));
  put(root, 'src/connectors/local/driver/moon.pkg', '');
  assert.equal(checkNodeAssembly(root, true, options(['writer', 'local'])), 0);
  assert.match(readFileSync(join(root, 'src/selected_compute/compute.generated.mbt'), 'utf8'), /with_local/);
  assert.doesNotMatch(readFileSync(join(root, 'adapters/selected-node/strategy.generated.mjs'), 'utf8'), /strategy-bundle/);
});

test('Local distribution inventory includes each declared Host role only', t => {
  const root = fixture(t);
  host(root, 'writer', ['effect']);
  const table = join(root, 'adapters/connectors-builtin/installations.generated.mjs');
  put(root, 'adapters/connectors-builtin/installations.generated.mjs',
    generateInstallations(readHostBundles(root), table, root));
  const inputs = localNodePackageInputs(root);
  assert.ok(inputs.runtimePackages.includes('connectors/writer/host_node'));
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/writer/host/effect.mjs'));
  assert.ok(!inputs.adapterEntries.some(path => path.includes('/writer/host/source')));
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

test('runtime role projections validate opposite declarations without loading them', async () => {
  let sourceLoads = 0, effectLoads = 0;
  const source = {profileVersion: 'actql-installed-example-source/0.1', load: async () => {
    sourceLoads++; return {check() {}, identityParts() {}, load() {}};
  }};
  const effect = {profileVersion: 'actql-installed-example-effect/0.1', load: async () => {
    effectLoads++; return {check() {}, identityParts() {}, load() {}};
  }};
  for (const entry of [{name: 'example'}, {name: 'example', source, effect: null},
    {name: 'example', source: null, effect}, {name: 'example', source: {}, effect}]) {
    for (const project of [installedConnectorTable, installedEffectTable]) {
      assert.throws(() => project([entry]), {code: 'InvalidInstalledConnectorEntry'});
    }
  }
  const entries = [{name: 'reader', source}, {name: 'writer', effect}];
  const sources = installedConnectorTable(entries), effects = installedEffectTable(entries);
  assert.equal(sourceLoads, 0); assert.equal(effectLoads, 0);
  await loadInstalledEffectModule(effects.values().next().value!);
  assert.equal(effectLoads, 1); assert.equal(sourceLoads, 0);
  await loadInstalledConnectorModule(sources.values().next().value!);
  assert.equal(sourceLoads, 1);
  for (const project of [installedConnectorTable, installedEffectTable]) {
    assert.throws(() => project([...entries, ...entries]), {code: 'InstalledConnectorVersionAmbiguous'});
  }
});
