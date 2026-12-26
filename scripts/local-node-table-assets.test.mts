import test from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, readFileSync, existsSync, renameSync, rmSync,
  symlinkSync, unlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {lockedClientTransport} from './prepare-packed-client-install-cache.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const installedAdapter = 'adapters/host-node/installed-source-http-transport.mjs';
test('Local package has no retired Table worker and retains its transport dependencies', () => {
  // Exercise the actual adapter graph copier, not an independently implemented
  // packer. This prepares JS/assets only and does not pack or compile MoonBit.
  for (const args of [[], ['--check']]) {
    const result = spawnSync(process.execPath, ['scripts/build-local-node-adapters.mjs', ...args],
      {cwd: root, encoding: 'utf8', timeout: 30000});
    assert.ifError(result.error);
    assert.equal(result.status, 0, result.stderr);
  }
  assert.equal(existsSync(join(root, 'packages/local-node/adapters/connectors/local/iceberg')), false);
  assert.equal(existsSync(join(root, 'packages/local-node/adapters/host-node/ordinary-source-binding.mjs')), false);
  assert.equal(existsSync(join(root, 'packages/local-node/spec/contracts/actql-local-table-iceberg.json')), false);
  const manifest = JSON.parse(readFileSync(join(root, 'packages/local-node/package.json'), 'utf8')) as {
    dependencies: Readonly<Record<string, string>>;
  };
  assert.deepEqual(Object.keys(manifest.dependencies).sort(), ['@actql/client-wire', '@actql/sdk', '@duckdb/node-api', 'undici']);
  lockedClientTransport(manifest, JSON.parse(readFileSync(join(root, 'package-lock.json'), 'utf8')));
  const installed = readFileSync(join(root, 'packages/local-node/adapters/host-common/installed-sdk-port.mjs'), 'utf8');
  assert.match(installed, /from '@actql\/sdk\/host-port'/u);
  assert.doesNotMatch(installed, /packages\/sdk/u);
});

test('Local packing refuses a removed or undeclared Connector asset', () => {
  const stale = join(root, 'packages/local-node/src/connectors/github/undeclared-fixture.json');
  writeFileSync(stale, '{"fixture":"no-longer-declared"}\n', {flag: 'wx'});
  try {
    for (const args of [[], ['--check']]) {
      const result = spawnSync(process.execPath, ['scripts/build-local-node-adapters.mjs', ...args],
        {cwd: root, encoding: 'utf8', timeout: 30000});
      assert.ifError(result.error);
      assert.notEqual(result.status, 0);
      assert.match(result.stderr, /StaleLocalNodeConnectorData:src\/connectors\/github\/undeclared-fixture.json/);
    }
  } finally {
    unlinkSync(stale);
  }
});

test('Local packing refuses an adapter link before changing its target', () => {
  const outside = mkdtempSync(join(tmpdir(), 'local-adapter-target-'));
  const sentinel = join(outside, 'outside.mjs');
  writeFileSync(sentinel, '# independent outside worker\n');
  const destination = join(root, 'packages/local-node', installedAdapter);
  const backup = `${destination}.fixture-backup`;
  renameSync(destination, backup);
  try {
    symlinkSync(sentinel, destination);
    for (const args of [[], ['--check']]) {
      const result = spawnSync(process.execPath, ['scripts/build-local-node-adapters.mjs', ...args],
        {cwd: root, encoding: 'utf8', timeout: 30000});
      assert.ifError(result.error);
      assert.notEqual(result.status, 0);
      assert.ok(result.stderr.includes(`StaleLocalNodeAdapter:${installedAdapter}`), result.stderr);
      assert.equal(readFileSync(sentinel, 'utf8'), '# independent outside worker\n');
    }
  } finally {
    unlinkSync(destination);
    renameSync(backup, destination);
    rmSync(outside, {recursive: true});
  }
});

test('Local packing refuses destination links before changing any target', () => {
  const outside = mkdtempSync(join(tmpdir(), 'connector-data-target-'));
  const sentinel = join(outside, 'source-views.json');
  writeFileSync(sentinel, 'independent outside bytes\n');
  for (const directory of ['github', 'connectors/github']) {
    mkdirSync(join(outside, directory), {recursive: true});
    writeFileSync(join(outside, directory, 'source-views.json'), 'independent outside bytes\n');
  }
  try {
    for (const path of ['src/connectors/github/source-views.json', 'src/connectors', 'src']) {
      const destination = join(root, 'packages/local-node', path);
      const backup = `${destination}.fixture-backup`;
      renameSync(destination, backup);
      try {
        symlinkSync(path.endsWith('.json') ? sentinel : outside, destination);
        for (const args of [[], ['--check']]) {
          const result = spawnSync(process.execPath, ['scripts/build-local-node-adapters.mjs', ...args],
            {cwd: root, encoding: 'utf8', timeout: 30000});
          assert.ifError(result.error);
          assert.notEqual(result.status, 0);
          assert.match(result.stderr, /StaleLocalNodeConnectorData:/);
          for (const file of ['source-views.json', 'github/source-views.json',
            'connectors/github/source-views.json']) {
            assert.equal(readFileSync(join(outside, file), 'utf8'), 'independent outside bytes\n');
          }
        }
      } finally {
        unlinkSync(destination);
        renameSync(backup, destination);
      }
    }
  } finally {
    rmSync(outside, {recursive: true});
  }
});
