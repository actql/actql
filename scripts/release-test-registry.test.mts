import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {test} from 'node:test';
import {promisify} from 'node:util';
import {verifyInstalledOrdinaryParityTransport} from './ordinary-parity-transport.mjs';
import {inventory} from './package-inventory.mjs';
import {lockedClientDuckDB, lockedClientTransport, verifyLockedClientTransportArchive} from './prepare-packed-client-install-cache.mjs';
import {archiveSupportsLinuxLibc, openReleaseTestRegistry} from './release-test-registry.mjs';

test('ordinary Local release admits the same pinned DuckDB closure on each supported producer', async () => {
  const original = async (path: string) => JSON.parse(await readFile(new URL('../' + path, import.meta.url), 'utf8'));
  const [local, adapter, lock] = await Promise.all([
    original('packages/local-node/package.json'),
    original('adapters/connectors/duckdb/node/package.json'),
    original('package-lock.json'),
  ]);
  const version = local.dependencies['@duckdb/node-api'];
  assert.equal(version, adapter.dependencies['@duckdb/node-api']);
  assert.equal(local.peerDependencies?.['@duckdb/node-api'], undefined);
  assert.deepEqual(lockedClientDuckDB(local, lock, 'darwin', 'arm64').map(({name}) => name), [
    '@duckdb/node-api', '@duckdb/node-bindings', 'detect-libc', '@duckdb/node-bindings-darwin-arm64',
  ]);
  assert.deepEqual(lockedClientDuckDB(local, lock, 'linux', 'x64').map(({name}) => name), [
    '@duckdb/node-api', '@duckdb/node-bindings', 'detect-libc', '@duckdb/node-bindings-linux-x64',
    '@duckdb/node-bindings-linux-x64-musl',
  ]);
  assert.throws(() => lockedClientDuckDB({dependencies: {'@duckdb/node-api': '^' + version}}, lock),
    /exact Local DuckDB dependency/u);
});

test('release test registry closes its listening server successfully', async () => {
  const registry = await openReleaseTestRegistry([]);
  assert.equal(await registry.close(), undefined);
});

test('release test registry propagates the real server close callback error', async () => {
  const registry = await openReleaseTestRegistry([]);
  await registry.close();
  await assert.rejects(registry.close(), {code: 'ERR_SERVER_NOT_RUNNING'});
});

test('release test registry resolves only admitted names and versions', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-release-registry-test-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const name = 'fixture-transport', version = '1.2.3', file = `${name}-${version}.tgz`;
  await mkdir(join(directory, 'package'));
  await writeFile(join(directory, 'package/package.json'), JSON.stringify({name, version}));
  const archivePath = join(directory, file);
  execFileSync('tar', ['-czf', archivePath, '-C', directory, 'package']);
  const bytes = await readFile(archivePath);
  const integrity = 'sha512-' + createHash('sha512').update(bytes).digest('base64');
  const registry = await openReleaseTestRegistry([{directory, manifest: {packages: [{name, version, file, integrity}]}}]);
  try {
    const archive = new URL(`archives/${file}`, registry.url);
    const selected = await fetch(new URL(`${name}/${version}`, registry.url));
    assert.equal(selected.status, 200);
    assert.deepEqual((await selected.json()).dist, {integrity, tarball: archive.href});
    assert.deepEqual(Buffer.from(await (await fetch(archive)).arrayBuffer()), bytes);
    for (const path of ['unlisted-transport', `${name}/0.0.0`, 'archives/unlisted.tgz']) {
      assert.equal((await fetch(new URL(path, registry.url))).status, 404);
    }
  } finally {
    await registry.close();
  }
});

test('release transport refuses bytes that differ from the root npm lock', async t => {
  const [manifest, lock] = await Promise.all([
    readFile(new URL('../packages/local-node/package.json', import.meta.url), 'utf8'),
    readFile(new URL('../package-lock.json', import.meta.url), 'utf8'),
  ]);
  const {file} = lockedClientTransport(JSON.parse(manifest), JSON.parse(lock));
  const directory = await mkdtemp(join(tmpdir(), 'actql-locked-transport-test-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const archive = join(directory, file);
  await writeFile(archive, 'Replacement bytes under the locked tarball name');
  await assert.rejects(verifyLockedClientTransportArchive(archive), /does not match the root npm lock/u);
});

for (const libc of ['glibc', 'musl'] as const) {
  test(`ordinary Linux parity retains both lock entries and requires the ${libc} DuckDB archive`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-release-registry-libc-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const transportName = 'undici', bindings = '@duckdb/node-bindings', version = '1.0.0';
    const gnuName = `${bindings}-linux-x64`, muslName = `${gnuName}-musl`;
    const packages = [];
    for (const [name, metadata] of [
      [transportName, {}],
      [bindings, {optionalDependencies: {[gnuName]: version, [muslName]: version}}],
      [gnuName, {os: ['linux'], cpu: ['x64'], libc: ['glibc']}],
      [muslName, {os: ['linux'], cpu: ['x64'], libc: ['musl']}],
    ] as const) {
      const label = name.replace(/^@/u, '').replace('/', '-');
      const source = join(directory, label), file = `${label}.tgz`;
      await mkdir(join(source, 'package'), {recursive: true});
      await writeFile(join(source, 'package/package.json'), JSON.stringify({name, version, ...metadata}));
      const archive = join(directory, file);
      execFileSync('tar', ['-czf', archive, '-C', source, 'package'], {env: {...process.env, COPYFILE_DISABLE: '1'}});
      const body = await readFile(archive);
      packages.push({name, version, file, integrity: 'sha512-' + createHash('sha512').update(body).digest('base64')});
    }
    const registry = await openReleaseTestRegistry([{directory, manifest: {packages}}]);
    try {
      const root = join(directory, 'consumer');
      await mkdir(root);
      await writeFile(join(root, 'package.json'), JSON.stringify({name: 'parity-fixture', version,
        dependencies: {[transportName]: version, [bindings]: version}}));
      await promisify(execFile)('npm', ['install', '--os=linux', '--cpu=x64', `--libc=${libc}`, '--ignore-scripts',
        '--no-fund', '--no-audit', '--cache', join(directory, 'cache'), '--registry', registry.url], {cwd: root});
      const [transport, ...duckdb] = packages;
      const bytes = await readFile(join(directory, transport.file));
      const selected = {transport, duckdb, directory, metadata: {name: transportName, version},
        evidence: {...transport, bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex'),
          files: await inventory(join(directory, transportName, 'package'))}};
      const active = packages.find(item => item.name === (libc === 'glibc' ? gnuName : muslName))!;
      const inactive = packages.find(item => item.name === (libc === 'glibc' ? muslName : gnuName))!;
      const archives = packages.map(item => join(directory, item.file))
        .filter(path => archiveSupportsLinuxLibc(path, libc));
      assert.deepEqual(archives, [transport, duckdb[0], active].map(item => join(directory, item.file)));
      assert.throws(() => archiveSupportsLinuxLibc(join(directory, active.file), undefined),
        /without the current libc/u);

      assert.ok(registry.requested.includes(`archives/${active.file}`));
      assert.ok(!registry.requested.includes(`archives/${inactive.file}`));
      await verifyInstalledOrdinaryParityTransport(root, registry, selected, libc);
      await assert.rejects(verifyInstalledOrdinaryParityTransport(root, {
        ...registry, requested: registry.requested.filter(path => path !== `archives/${active.file}`),
      }, selected, libc), /Missing original ordinary parity dependency request/u);

      const lockPath = join(root, 'package-lock.json');
      const lock = JSON.parse(await readFile(lockPath, 'utf8'));
      lock.packages[`node_modules/${inactive.name}`].integrity = 'foreign';
      await writeFile(lockPath, JSON.stringify(lock));
      await assert.rejects(verifyInstalledOrdinaryParityTransport(root, registry, selected, libc),
        /Installed ordinary parity dependency differs from the original registry archive/u);
    } finally {await registry.close();}
  });
}
