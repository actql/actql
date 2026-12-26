import {hostBundleInput} from './fixtures/connector-bundle-inputs.mjs';
import {generatePhysicalEngines} from './connector-host-bundles.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {registerHooks} from 'node:module';
import {mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {checkHostBundle, generateInstallations, readHostBundles} from './connector-node-bundles.mjs';
import {localNodeAdapterSourceInputs} from './build-local-node-adapters.mjs';
import {adapterModuleGraph} from './adapter-module-graph.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';
import {typescriptInterfaceInputs} from './typescript-interface-inventory.mjs';
import {installedConnectors} from '../adapters/connectors-builtin/installations.generated.mjs';

import type {TestContext} from 'node:test';
import type {InstalledConnectorEntry} from '../packages/local-node/index.d.ts';

const repository = fileURLToPath(new URL('../', import.meta.url));
const put = (root: string, path: string, content: string) => {
  mkdirSync(dirname(join(root, path)), {recursive: true});
  writeFileSync(join(root, path), content);
};
function fixture(t: TestContext) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'local-package-inputs-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const manifest = {installation: {
    registration: 'example', revision: 'example/0.1',
    providerBundle: 'connectors/example/host_node' as string | undefined, responseHeaders: [],
    assets: ['src/connectors/example/views.json'] as string[] | null,
    source: {profileVersion: 'actql-installed-example-source/0.1',
      module: 'adapters/connectors/example/host/source.mjs',
      exports: {check: 'check', identityParts: 'identity', load: 'load'}},
    effect: {profileVersion: 'actql-installed-example-effect/0.1',
      module: 'adapters/connectors/example/host/effect.mjs',
      exports: {check: 'check', identityParts: 'identity', load: 'load'}},
  }};
  const path = join(root, 'src/connectors/example/connector-bundle.json');
  const write = () => put(root, 'src/connectors/example/connector-bundle.json', JSON.stringify(hostBundleInput(manifest.installation)));
  write();
  put(root, 'src/connectors/example/host_node/moon.pkg',
    'supported_targets = "js"\npkgtype(kind: "foreign_library")\n');
  put(root, 'src/connectors/example/views.json', '{"independent":"declaration"}\n');
  for (const role of ['source', 'effect']) put(root,
    `adapters/connectors/example/host/${role}.mjs`,
    'export function check() {}\nexport function identity() {}\nexport function load() {}\n');
  const table = join(root, 'adapters/connectors-builtin/installations.generated.mjs');
  const generate = () => {
    const entries = readHostBundles(root);
    const engines = 'adapters/connectors-builtin/physical-engines.generated.mjs';
    put(root, engines, generatePhysicalEngines(entries, join(root, engines), root));
    put(root, 'adapters/connectors-builtin/installations.generated.mjs', generateInstallations(entries, table, root));
  };
  generate();
  return {root, manifest, path, write, generate};
}

test('real declared providers supply runtime, adapter and static asset inventory', () => {
  const inputs = localNodePackageInputs(repository);
  assert.deepEqual(inputs.providerBundles.map(entry => entry.name),
    ['calendar', 'gcs', 'github', 'hubspot', 'notion', 'salesforce', 'sheets']);
  for (const provider of inputs.providerBundles) {
    assert.ok(inputs.runtimePackages.includes(provider.package!));
    assert.ok(inputs.runtimeFiles.includes(provider.file));
  }
  assert.ok(!inputs.adapterEntries.includes('adapters/connectors/github/host/installed-github-source.mjs'));
  assert.ok(inputs.adapterEntries.includes('adapters/host-node/installed-source-publication.mjs'));
  assert.ok(!inputs.adapterEntries.some(path => path.startsWith('adapters/connectors/gmail/')));
  assert.ok(!inputs.adapterEntries.includes('adapters/connectors/local/host/installed-local-table.mjs'));
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/sheets/host/installed-sheets.mjs'));
  assert.ok(!inputs.adapterEntries.some(path => path.startsWith('adapters/connectors/snowflake/')));
  assert.ok(!inputs.adapterEntries.some(path => path.startsWith('adapters/connectors/bigquery/')));
  assert.equal(inputs.providerBundles.some(entry => entry.name === 'bigquery'), false,
    'BigQuery uses its original integrated Common, without a fabricated provider bundle');
  // Root entries and their transitive implementation inputs are distinct.
  const implementationPaths = installedConnectors.flatMap(entry =>
    (entry.implementationFiles ?? []).map(file => file.path));
  assert.ok(!implementationPaths.includes('adapters/connectors/gcs/site/gcs-listing-port.mjs'));
  assert.ok(!implementationPaths.includes('adapters/connectors/gcs/site/gcs-content-port.mjs'));
  assert.ok(!implementationPaths.some(path => path.startsWith('adapters/connectors/snowflake/')));
  for (const path of ['adapters/connectors/gcs/host/installed-gcs-effect.mjs',
    'adapters/connectors/gcs/host/gcs-delete-driver.mjs']) {
    assert.ok(implementationPaths.includes(path), path);
  }
  assert.ok(!inputs.dataFiles.some(path => path.startsWith('adapters/connectors/local/iceberg/')));
  assert.ok(!inputs.dataFiles.includes('spec/contracts/actql-local-table-iceberg.json'));
  assert.ok(inputs.dataFiles.includes('src/connectors/github/source-views.json'));
  assert.ok(inputs.dataFiles.includes('src/connectors/github/writes.json'));
  assert.equal(new Set(inputs.runtimeFiles).size, inputs.runtimeFiles.length);
  const packageManifest = JSON.parse(readFileSync(join(repository, 'packages/local-node/package.json')) as unknown as string) as {peerDependencies?: Record<string, string>; dependencies: Record<string, unknown>};
  assert.equal(packageManifest.peerDependencies?.['@duckdb/node-api'], undefined);
  assert.equal(packageManifest.dependencies['@duckdb/node-api'], '2.0.1-r.1');
});

test('a physical Host installation needs no artificial MoonBit provider bundle', t => {
  const {root, manifest, write, generate} = fixture(t);
  delete manifest.installation.providerBundle;
  manifest.installation.assets!.push('adapters/connectors/example/io/worker.py');
  put(root, 'adapters/connectors/example/io/worker.py', '# independent physical worker\n');
  write(); generate();
  const inputs = localNodePackageInputs(root);
  assert.deepEqual(inputs.providerBundles, []);
  assert.ok(!(inputs.runtimePackages as readonly unknown[]).includes(undefined));
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/example/host/effect.mjs'));
  assert.ok(inputs.dataFiles.includes('adapters/connectors/example/io/worker.py'));
});

test('implementation inventory includes owned transitive imports and physical contracts', async t => {
  const {root, manifest, write, generate} = fixture(t);
  put(root, 'adapters/connectors/example/host/helper.mjs', 'export const helper = 1;\n');
  put(root, 'adapters/connectors/example/host/source.mjs',
    'import {helper} from "./helper.mjs";\n' +
    'export function check() {return helper;}\nexport function identity() {}\nexport function load() {}\n');
  const contract = 'spec/contracts/actql-example-storage.json';
  put(root, contract, '{"physical":"independent"}\n');
  manifest.installation.assets!.push(contract);
  write(); generate();
  assert.ok(localNodePackageInputs(root).dataFiles.includes(contract));
  const table = pathToFileURL(join(root, 'adapters/connectors-builtin/installations.generated.mjs'));
  const {installedConnectors} = await import(table.href) as {installedConnectors: InstalledConnectorEntry[]};
  const members = installedConnectors[0].implementationFiles!;
  for (const path of ['adapters/connectors/example/host/helper.mjs', contract]) {
    assert.deepEqual(members.find(file => file.path === path),
      {path, href: pathToFileURL(join(root, path)).href});
  }
  // The actual import graph, not an independently maintained module list,
  // refuses a missing transitive implementation before packaging.
  renameSync(join(root, 'adapters/connectors/example/host/helper.mjs'), join(root, 'helper-backup.mjs'));
  assert.throws(generate, /Could not resolve/);
});

test('physical assets refuse foreign paths, missing files, duplicates and symlink targets', t => {
  const {root, manifest, path, write} = fixture(t);
  const worker = 'adapters/connectors/example/io/worker.py';
  put(root, worker, '# independent physical worker\n');
  put(root, 'adapters/connectors/other/worker.py', '# foreign worker\n');
  put(root, 'outside.py', '# outside sentinel\n');
  symlinkSync(join(root, 'outside.py'), join(root, 'adapters/connectors/example/io/linked.py'));
  for (const assets of [[worker, worker], ['adapters/connectors/other/worker.py'],
    ['adapters/connectors/example/io/missing.py'],
    ['adapters/connectors/example/io/../worker.py'],
    ['adapters/connectors/example/io/linked.py'],
    ['adapters/connectors/example/host/effect.mjs']]) {
    manifest.installation.assets = assets;
    write();
    assert.throws(() => checkHostBundle(root, 'example', path), /manifest \(assets\)/);
  }
  assert.equal(readFileSync(join(root, 'outside.py'), 'utf8'), '# outside sentinel\n');
});

test('another checked Host manifest needs no handwritten provider list or Compute manifest', t => {
  const {root} = fixture(t);
  const inputs = localNodePackageInputs(root);
  assert.deepEqual(inputs.providerBundles, [{name: 'example',
    package: 'connectors/example/host_node', file: 'connectors/example/host_node/host_node.js'}]);
  assert.ok(inputs.runtimePackages.includes('connectors/example/host_node'));
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/example/host/source.mjs'));
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/example/host/effect.mjs'));
  assert.ok(inputs.dataFiles.includes('src/connectors/example/views.json'));
  assert.ok(Object.isFrozen(inputs.runtimePackages));
});

test('a changed declaration cannot pack with a stale installation table', t => {
  const {root, manifest, write, generate} = fixture(t);
  manifest.installation.revision = 'example/0.2';
  write();
  assert.throws(() => localNodePackageInputs(root), /StaleLocalNodeInstallationTable/);
  generate();
  assert.equal(localNodePackageInputs(root).providerBundles.length, 1);

});

test('static assets stay finite, existing and inside their connector package', t => {
  const {root, manifest, path, write} = fixture(t);
  for (const assets of [null, ['src/connectors/example/missing.json'],
    ['src/connectors/example/../outside.json'],
    ['src/connectors/example/views.json', 'src/connectors/example/views.json'],
    ['src/connectors/other/views.json'], ['src/connectors/example/source.mjs']]) {
    manifest.installation.assets = assets;
    write();
    assert.throws(() => checkHostBundle(root, 'example', path), /manifest \(assets\)/);
  }
  put(root, 'outside.json', '{}');
  symlinkSync(join(root, 'outside.json'), join(root, 'src/connectors/example/linked.json'));
  manifest.installation.assets = ['src/connectors/example/linked.json'];
  write();
  assert.throws(() => checkHostBundle(root, 'example', path), /manifest \(assets\)/);
});

test('a connector directory cannot redirect ownership through a symbolic link', t => {
  const {root, path} = fixture(t);
  renameSync(join(root, 'src/connectors/example'), join(root, 'elsewhere'));
  symlinkSync(join(root, 'elsewhere'), join(root, 'src/connectors/example'), 'dir');
  assert.throws(() => checkHostBundle(root, 'example', path), /manifest \(assets\)/);
});

test('published adapter closure retains the shared Host physical adapters', async () => {
  const inputs = localNodePackageInputs(repository);
  const graph = adapterModuleGraph(repository, inputs.adapterEntries);
  const copyInputs = await localNodeAdapterSourceInputs({root: repository, inputs});
  for (const path of ['adapters/host-node/compile-cache.mjs', 'adapters/host-node/configured-https-host.mjs',
    'adapters/host-node/installed-site-initialization.mjs', 'adapters/host-node/configured-https-site.mjs',
    'adapters/host-node/client-http.mjs',
    'adapters/host-node/outbound-site-gateway.mjs', 'adapters/host-node/remote-site-client.mjs',
    'adapters/host-node/installed-host-component.mjs', 'adapters/host-node/installed-project-directory.mjs',
    'adapters/host-node/ordinary-node-resource-runtime.cjs',
    'adapters/site-node/https-direct-transfer.mjs', 'adapters/site-node/https-listener.mjs',
    'adapters/connectors/duckdb/host/installed-source.mjs',
    'adapters/connectors/duckdb/node/native-runtime.mjs',
    'adapters/connectors/duckdb/node/cooperative-compute.mjs', 'adapters/connectors/duckdb/node/cooperative-source.mjs']) {
    assert.ok(graph.includes(path), path);
    assert.deepEqual(copyInputs.filter(entry => entry.path === path),
      [{path, source: join(repository, path)}]);
  }
  for (const name of ['request-preparation-adapter', 'installed-project-mock',
    'installed-project-mock-answers', 'installed-mock-row-effect', 'fixture-file-source',
    'declared-project-catalog', 'declared-file-installation',
    'client-effect-compiler', 'client-run-attach']) {
    assert.ok(!graph.some(path => path.endsWith(`/${name}.mjs`)), name);
  }
  for (const name of ['host', 'managed-strategy-compute', 'strategy-bundle', 'source-evidence-original']) {
    const path = `adapters/connectors/duckdb/node/${name}.mjs`;
    assert.ok(!graph.includes(path), path);
    assert.ok(!copyInputs.some(entry => entry.path === path), path);
  }
});

test('Host component observation hashes the module source returned by the actual loader', async t => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'local-host-component-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const loader = 'adapters/host-node/installed-host-component.mjs';
  put(root, 'package.json', '{"type":"module"}');
  for (const path of adapterModuleGraph(repository, [loader])) {
    put(root, path, readFileSync(join(repository, path), 'utf8'));
  }
  const installed: typeof import('../adapters/host-node/installed-host-component.mjs') =
    await import(pathToFileURL(join(root, loader)).href);
  const component = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
  const entry = pathToFileURL(join(root, component));
  const body = 'export const value = "actually loaded";';
  put(root, component, 'export const value = "selected file only";');
  const replacement = registerHooks({
    load(url, context, next) {
      return url === entry.href
        ? {format: 'module', shortCircuit: true, source: Buffer.from(body)}
        : next(url, context);
    },
  });
  try {
    const first = await installed.loadInstalledHostComponent<{value: string}>();
    assert.equal(first.module.value, 'actually loaded');
    assert.equal(first.componentCid, 'sha256:' + createHash('sha256').update(body).digest('hex'));
  } finally {
    replacement.deregister();
  }
  const cached = await installed.loadInstalledHostComponent<{value: string}>();
  assert.equal(cached.module.value, 'actually loaded');
  assert.equal(cached.componentCid, undefined);
});

test('copied Local model HTTP declarations resolve their original limits in an isolated package', async t => {
  const installed = mkdtempSync(join(tmpdir(), 'local-model-http-declarations-'));
  t.after(() => rmSync(installed, {recursive: true, force: true}));
  const directory = 'adapters/host-node/model-http/';
  const selected = (await localNodeAdapterSourceInputs({root: repository}))
    .filter(entry => entry.path.startsWith(directory) && /\.d\.m?ts$/u.test(entry.path));
  for (const {path, source} of selected) put(installed, path, readFileSync(source, 'utf8'));
  const declarations = selected.filter(entry => entry.path.endsWith('.d.mts')).map(entry => entry.path);
  const limits = directory + 'limits.d.ts';
  const inspect = () => typescriptInterfaceInputs(installed, declarations);
  assert.ok(inspect().modules.some(module => module.module === limits));
  rmSync(join(installed, limits));
  assert.throws(inspect, /Unresolved TypeScript interface dependency: .*:\.\/limits\.d\.ts/u);
});
