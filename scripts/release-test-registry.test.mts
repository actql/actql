import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {test} from 'node:test';
import {lockedClientDuckDB, lockedClientTransport, verifyLockedClientTransportArchive} from './prepare-packed-client-install-cache.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';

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
