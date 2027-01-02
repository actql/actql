import assert from 'node:assert/strict';
import test from 'node:test';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {nativeCliPublicSelection, nativeCliPublicInstallCommand, admitPublicCliLock} from './test-native-cli-public-install.mjs';

test('public Native consumer binds one original digest and a separate new receipt without registry overrides', () => {
  const root = join(tmpdir(), 'public-cli-selection'), rc = join(root, 'rc'), receipt = join(root, 'receipt.json');
  const selected = {directory: rc, manifestSha256: 'a'.repeat(64), receiptPath: receipt};
  assert.deepEqual(nativeCliPublicSelection([rc, selected.manifestSha256, receipt]), selected);
  const fixtureSource = join(root, 'original-source');
  assert.deepEqual(nativeCliPublicSelection([rc, selected.manifestSha256, receipt, '--fixture-source', fixtureSource]),
    {...selected, sourceRepository: fixtureSource});
  assert.throws(() => nativeCliPublicSelection([rc, selected.manifestSha256, receipt, '--fixture-source', 'relative']));
  for (const args of [[rc, 'changed', receipt], [rc, 'a'.repeat(64), join(rc, 'receipt.json')],
    [rc, 'a'.repeat(64), receipt, '--registry', 'https://foreign.invalid/'], ['relative', 'a'.repeat(64), receipt]]) {
    assert.throws(() => nativeCliPublicSelection(args));
  }
  for (const version of ['0.0.2', '0.0.3']) {
    assert.deepEqual(nativeCliPublicInstallCommand(version), ['install', '--save-exact', '--ignore-scripts',
      '--engine-strict', '--no-audit', '--no-fund', '--registry', 'https://registry.npmjs.org/', `actql@${version}`]);
  }
  for (const version of ['latest', '^0.0.3', '0.0.3-rc.1', '1.0.0']) {
    assert.throws(() => nativeCliPublicInstallCommand(version));
  }
});

type TestLock = Parameters<typeof admitPublicCliLock>[0];

function fixture(version = '0.0.2') {
  const manifest = {cohort: {packageVersion: version},
    packages: ['@actql/cli-linux-x64-gnu', '@actql/cli-darwin-arm64', 'actql'].map(name =>
      ({name, version, integrity: 'sha512-' + name}))};
  const lock: TestLock = {lockfileVersion: 3, packages: {'': {dependencies: {actql: version}}, ...Object.fromEntries(manifest.packages.map(item =>
    ['node_modules/' + item.name, {version: item.version, integrity: item.integrity,
      resolved: `https://registry.npmjs.org/${item.name}/-/fixture-${version}.tgz`}]))}};
  return {manifest, lock};
}

test('public Native lock requires the real entry and selected OS, permits only original optional OS metadata', () => {
  const {manifest, lock} = fixture();
  assert.equal(admitPublicCliLock(lock, manifest, 'linux-x64-gnu').length, 3);
  delete lock.packages['node_modules/@actql/cli-darwin-arm64'];
  assert.equal(admitPublicCliLock(lock, manifest, 'linux-x64-gnu').length, 2);
  delete lock.packages['node_modules/@actql/cli-linux-x64-gnu'];
  assert.throws(() => admitPublicCliLock(lock, manifest, 'linux-x64-gnu'));
  const current = fixture('0.0.3');
  assert.equal(admitPublicCliLock(current.lock, current.manifest, 'darwin-arm64').length, 3);
  assert.throws(() => admitPublicCliLock(current.lock, manifest, 'darwin-arm64'));
  assert.throws(() => admitPublicCliLock(fixture().lock, current.manifest, 'darwin-arm64'));
});

test('public Native lock rejects foreign registry, changed SRI, links, extra dependencies and copied selection', () => {
  const mutations: ((lock: TestLock) => void)[] = [
    lock => {lock.packages['node_modules/actql'].resolved = 'https://foreign.invalid/actql.tgz';},
    lock => {lock.packages['node_modules/actql'].resolved += '?token=secret';},
    lock => {lock.packages['node_modules/actql'].integrity = 'sha512-other';},
    lock => {lock.packages['node_modules/actql'].link = true;},
    lock => {lock.packages['node_modules/extra'] = {};},
    lock => {lock.packages[''].dependencies = {actql: '^0.0.2'};},
    lock => {lock.packages['node_modules/actql/node_modules/@actql/cli-linux-x64-gnu'] = lock.packages['node_modules/@actql/cli-linux-x64-gnu'];},
  ];
  for (const mutate of mutations) {
    const {manifest, lock} = fixture(); mutate(lock);
    assert.throws(() => admitPublicCliLock(lock, manifest, 'linux-x64-gnu'));
  }
});
