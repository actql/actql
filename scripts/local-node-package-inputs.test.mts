import {hostBundleInput} from './fixtures/connector-bundle-inputs.mjs';
import {generatePhysicalEngines} from './connector-host-bundles.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, readdirSync, readFileSync, statSync, utimesSync, realpathSync, renameSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {checkHostBundle, readHostBundles} from './connector-node-bundles.mjs';
import {localNodeAdapterSourceInputs} from './build-local-node-adapters.mjs';
import {adapterModuleGraph} from './adapter-module-graph.mjs';
import {localNodePackageInputs} from './local-node-package-inputs.mjs';

import type {TestContext} from 'node:test';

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
    engineModule: 'adapters/connectors/example/node/engine.mjs',
  }};
  const path = join(root, 'src/connectors/example/connector-bundle.json');
  const write = () => put(root, 'src/connectors/example/connector-bundle.json', JSON.stringify(hostBundleInput(manifest.installation)));
  write();
  put(root, 'src/connectors/example/host_node/moon.pkg',
    'supported_targets = "js"\npkgtype(kind: "foreign_library")\n');
  put(root, 'src/connectors/example/views.json', '{"independent":"declaration"}\n');
  put(root, manifest.installation.engineModule, 'export function loadInstalledEngine(signal) { return signal; }\n');
  const generate = () => {
    const entries = readHostBundles(root);
    const engines = 'adapters/connectors-builtin/physical-engines.generated.mjs';
    put(root, engines, generatePhysicalEngines(entries, join(root, engines), root));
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
  assert.ok(inputs.adapterEntries.includes('adapters/connectors-builtin/physical-engines.generated.mjs'));
  assert.deepEqual(inputs.adapterEntries.filter(path => path.startsWith('adapters/connectors/')),
    ['adapters/connectors/duckdb/node/native-runtime.mjs']);
  assert.ok(!inputs.adapterEntries.includes('adapters/connectors-builtin/installations.generated.mjs'));
  assert.equal(inputs.providerBundles.some(entry => entry.name === 'bigquery'), false,
    'BigQuery uses its original integrated Common, without a fabricated provider bundle');
  assert.ok(!inputs.dataFiles.some(path => path.startsWith('adapters/connectors/local/iceberg/')));
  assert.ok(!inputs.dataFiles.includes('spec/contracts/actql-local-table-iceberg.json'));
  assert.ok(inputs.dataFiles.includes('src/connectors/github/source-views.json'));
  assert.ok(inputs.dataFiles.includes('src/connectors/github/writes.json'));
  assert.equal(new Set(inputs.runtimeFiles).size, inputs.runtimeFiles.length);
  const packageManifest = JSON.parse(readFileSync(join(repository, 'packages/local-node/package.json')) as unknown as string) as {peerDependencies?: Record<string, string>; dependencies: Record<string, unknown>};
  assert.equal(packageManifest.peerDependencies?.['@duckdb/node-api'], undefined);
  assert.equal(packageManifest.dependencies['@duckdb/node-api'], '2.0.1-r.1');
});

test('npm includes Local filesystem runtime and excludes stale SQLite scope output', t => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'local-node-platform-pack-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  put(root, 'package.json', readFileSync(join(repository, 'packages/local-node/package.json'), 'utf8'));
  const directory = '_build/js/release/build/platform_node';
  const filesystem = `${directory}/local_filesystem/local_filesystem.js`;
  const stale = `${directory}/sqlite_scope/sqlite_scope.js`;
  put(root, filesystem, 'export const mounted = true;\n');
  put(root, stale, 'export const retired = true;\n');

  const packed = execFileSync('npm', ['pack', '--dry-run', '--json', '--ignore-scripts'],
    {cwd: root, encoding: 'utf8', timeout: 20_000, env: {...process.env,
      npm_config_cache: join(root, 'cache'), npm_config_update_notifier: 'false'}});
  const [receipt] = JSON.parse(packed) as [{files: {path: string}[]}];
  assert.ok(receipt.files.some(({path}) => path === filesystem));
  assert.ok(!receipt.files.some(({path}) => path === stale));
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
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/example/node/engine.mjs'));
  assert.ok(inputs.dataFiles.includes('adapters/connectors/example/io/worker.py'));
});

test('physical engine inventory resolves owned transitive imports', async t => {
  const {root, manifest, write, generate} = fixture(t);
  const helper = 'adapters/connectors/example/node/helper.mjs';
  put(root, helper, 'export const result = 1;\n');
  put(root, manifest.installation.engineModule,
    'import {result} from "./helper.mjs";\nexport function loadInstalledEngine() { return result; }\n');
  const contract = 'spec/contracts/actql-example-storage.json';
  put(root, contract, '{"physical":"independent"}\n');
  manifest.installation.assets!.push(contract);
  write(); generate();
  assert.ok(localNodePackageInputs(root).dataFiles.includes(contract));
  const tablePath = 'adapters/connectors-builtin/physical-engines.generated.mjs';
  const graph = adapterModuleGraph(root, [tablePath]);
  assert.ok(graph.includes(helper));
  const {loadPhysicalEngine} = await import(pathToFileURL(join(root, tablePath)).href);
  assert.equal(await loadPhysicalEngine('example'), 1);
  assert.throws(() => loadPhysicalEngine('absent'), /InstalledEngineUnavailable/);
  renameSync(join(root, helper), join(root, 'helper-backup.mjs'));
  assert.throws(() => adapterModuleGraph(root, [tablePath]), /Could not resolve/);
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
    ['adapters/connectors/example/node/engine.mjs']]) {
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
  assert.ok(inputs.adapterEntries.includes('adapters/connectors/example/node/engine.mjs'));
  assert.ok(inputs.dataFiles.includes('src/connectors/example/views.json'));
  assert.ok(Object.isFrozen(inputs.runtimePackages));
});

test('a changed physical engine role cannot pack with a stale engine table', t => {
  const {root, manifest, write, generate} = fixture(t);
  manifest.installation.engineModule = 'adapters/connectors/example/node/alternate.mjs';
  put(root, manifest.installation.engineModule, 'export function loadInstalledEngine() {}\n');
  write();
  assert.throws(() => localNodePackageInputs(root), /StaleLocalNodePhysicalEngineTable/);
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
  assert.ok(!inputs.runtimePackages.includes('platform_node/sqlite_scope'));
  assert.ok(!graph.includes('adapters/host-common/sqlite-transaction.mjs'));
  assert.ok(!copyInputs.some(entry => entry.path.startsWith('adapters/host-node/model-http/')));
  assert.ok(copyInputs.some(entry => entry.path === 'adapters/host-node/original-model-http-transport.mjs'));
  for (const path of ['adapters/host-node/compile-cache.mjs', 'adapters/host-node/configured-https-host.mjs',
    'adapters/host-node/installed-site-initialization.mjs',
    'adapters/host-node/client-http.mjs',
    'adapters/host-node/outbound-site-gateway.mjs', 'adapters/host-node/remote-site-client.mjs',
    'adapters/host-node/installed-host-component.mjs', 'adapters/host-node/installed-project-directory.mjs',
    'adapters/site-node/https-direct-transfer.mjs',
    'adapters/connectors/duckdb/node/native-runtime.mjs',
    'adapters/connectors/duckdb/node/cooperative-compute.mjs', 'adapters/connectors/duckdb/node/cooperative-source.mjs']) {
    assert.ok(graph.includes(path), path);
    assert.deepEqual(copyInputs.filter(entry => entry.path === path),
      [{path, source: join(repository, path)}]);
  }
  const checkoutSupplier = 'adapters/host-node/ordinary-node-resource-runtime.cjs';
  assert.ok(!graph.includes(checkoutSupplier));
  assert.ok(!copyInputs.some(entry => entry.path === checkoutSupplier));
  for (const name of ['request-preparation-adapter', 'installed-project-mock',
    'installed-project-mock-answers', 'installed-mock-row-effect', 'fixture-file-source',
    'declared-project-catalog', 'declared-file-installation',
    'client-effect-compiler', 'client-run-attach', 'installed-row-source', 'installed-row-effect',
    'run-state-access']) {
    assert.ok(!graph.some(path => path.endsWith(`/${name}.mjs`)), name);
    assert.ok(!copyInputs.some(entry => entry.path.endsWith(`/${name}.mjs`)), name);
  }
  for (const name of ['host', 'managed-strategy-compute', 'strategy-bundle', 'source-evidence-original', 'retained-configuration']) {
    const path = `adapters/connectors/duckdb/node/${name}.mjs`;
    assert.ok(!graph.includes(path), path);
    assert.ok(!copyInputs.some(entry => entry.path === path), path);
  }
  for (const siteFixture of ['https-listener', 'https-direct-transfer.fixture',
    'fixtures/inbound-remote-dispatch.fixture']) {
    const path = `adapters/site-node/${siteFixture}.mjs`;
    assert.ok(!graph.includes(path), path);
    assert.ok(!copyInputs.some(entry => entry.path === path), path);
  }
  for (const name of ['authorization-gate', 'http-exchange']) {
    const path = `adapters/host-common/${name}.mjs`;
    assert.ok(!graph.includes(path), path);
    assert.ok(!copyInputs.some(entry => entry.path === path), path);
  }
});

test('Host execution and component CID use the same bytes across processes and cache failures', t => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'local-host-component-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const loader = 'adapters/host-node/installed-host-component.mjs';
  put(root, 'package.json', '{"type":"module"}');
  for (const path of adapterModuleGraph(repository, [loader])) {
    put(root, path, readFileSync(join(repository, path), 'utf8'));
  }
  const component = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
  const cache = join(root, 'code-cache');
  const source = (v: string) => '/*' + '日本語'.repeat(90) + '*/const f=()=>' +
    JSON.stringify(v) + ';export{f as instantiate};';
  const run = (v: string, {disabled = false, interruptWrite = false, coverage = false} = {}) => {
    const body = source(v);
    put(root, component, body);
    const output = execFileSync(process.execPath, ['--input-type=module', '-e', `
      import {loadInstalledHostComponent} from './${loader}';
      import {createRequire, syncBuiltinESMExports} from 'node:module';
      import assert from 'node:assert/strict';
      let cacheLookups = 0;
      if (${JSON.stringify(coverage)}) {
        const module = createRequire(import.meta.url)('node:module');
        const getCompileCacheDir = module.getCompileCacheDir;
        module.getCompileCacheDir = () => {
          cacheLookups++;
          return getCompileCacheDir();
        };
        syncBuiltinESMExports();
      }
      const {module, componentCid, saveCache} = await loadInstalledHostComponent();
      const value = module.instantiate();
      if (${JSON.stringify(interruptWrite)}) {
        const fs = createRequire(import.meta.url)('node:fs');
        fs.writeFileSync = fd => {
          fs.writeSync(fd, 'partial', null, 'utf8');
          throw new Error('interrupted cache write');
        };
        syncBuiltinESMExports();
      }
      saveCache?.();
      if (${JSON.stringify(coverage)}) assert.equal(cacheLookups, 0);
      console.log(JSON.stringify({value, componentCid}));
    `], {cwd: root, encoding: 'utf8', env: {...process.env, NODE_COMPILE_CACHE: cache,
      NODE_DISABLE_COMPILE_CACHE: disabled ? '1' : undefined,
      NODE_V8_COVERAGE: coverage ? join(root, 'coverage') : undefined}});
    assert.deepEqual(JSON.parse(output), {value: v,
      componentCid: 'sha256:' + createHash('sha256').update(body).digest('hex')});
  };
  const files = () => readdirSync(cache, {recursive: true, encoding: 'utf8'})
    .filter(name => basename(name).startsWith('actql-1-')).map(name => join(cache, name));
  run('first');
  const [entry] = files();
  assert.ok(entry);
  const saved = readFileSync(entry);
  const stamp = () => statSync(entry).mtimeMs;
  utimesSync(entry, 1, 1);
  const sentinel = stamp();
  run('first');
  assert.equal(stamp(), sentinel);
  const damaged = Buffer.from(saved);
  damaged[damaged.length - 1] ^= 1;
  writeFileSync(entry, damaged);
  run('first', {coverage: true});
  assert.deepEqual(readFileSync(entry), damaged);
  run('coverage', {coverage: true});
  assert.equal(files().length, 1);
  run('first');
  assert.notDeepEqual(readFileSync(entry), damaged);
  run('second');
  const other = files().find(name => name !== entry);
  assert.ok(other);
  writeFileSync(other, saved);
  run('second');
  assert.notDeepEqual(readFileSync(other), saved);
  run('interrupted', {interruptWrite: true});
  assert.equal(files().length, 2);
  run('disabled', {disabled: true});
  assert.equal(files().length, 2);
  // A regular file at the cache root cannot contain a version directory, even as root.
  rmSync(cache, {recursive: true});
  writeFileSync(cache, 'blocked');
  run('readonly');
  assert.equal(readFileSync(cache, 'utf8'), 'blocked');
});
