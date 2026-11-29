import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {mkdtemp, mkdir, rm, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {verifyPublicNativeReleaseBinding} from './release-public-install.mjs';
import {releaseVersion} from './release-version.mjs';
import {nativeCliPublicSelection, nativeCliPublicInstallCommand, admitPublicCliLock} from './test-native-cli-public-install.mjs';

test('public Native consumer binds one original digest and a separate new receipt without registry overrides', () => {
  const root = join(tmpdir(), 'public-cli-selection'), rc = join(root, 'rc'), receipt = join(root, 'receipt.json');
  assert.deepEqual(nativeCliPublicSelection([rc, 'a'.repeat(64), receipt]), {directory: rc, manifestSha256: 'a'.repeat(64), receiptPath: receipt});
  for (const args of [[rc, 'changed', receipt], [rc, 'a'.repeat(64), join(rc, 'receipt.json')],
    [rc, 'a'.repeat(64), receipt, '--registry', 'https://foreign.invalid/'], ['relative', 'a'.repeat(64), receipt]]) {
    assert.throws(() => nativeCliPublicSelection(args));
  }
  assert.deepEqual(nativeCliPublicInstallCommand('0.0.2'), ['install', '--save-exact', '--ignore-scripts', '--engine-strict',
    '--no-audit', '--no-fund', '--registry', 'https://registry.npmjs.org/', 'actql@0.0.2']);
  const upper = ['--release-set', root, 'b'.repeat(64), '--target', 'native'];
  assert.deepEqual(nativeCliPublicSelection([rc, 'a'.repeat(64), join(root, '..', 'external.json'), ...upper]).releaseSet,
    {directory: root, manifestSha256: 'b'.repeat(64), targetId: 'native'});
  assert.throws(() => nativeCliPublicSelection([rc, 'a'.repeat(64), receipt, ...upper]));
  assert.equal(nativeCliPublicInstallCommand('0.0.3').at(-1), 'actql@0.0.3');
  assert.throws(() => nativeCliPublicInstallCommand('latest'));
});

type TestLock = Parameters<typeof admitPublicCliLock>[0];

function fixture() {
  const manifest = {cohort: {packageVersion: '0.0.2'}, packages: ['@actql/cli-linux-x64-gnu', '@actql/cli-darwin-arm64', 'actql'].map(name =>
    ({name, version: '0.0.2', integrity: 'sha512-' + name}))};
  const lock: TestLock = {lockfileVersion: 3, packages: {'': {dependencies: {actql: '0.0.2'}}, ...Object.fromEntries(manifest.packages.map(item =>
    ['node_modules/' + item.name, {version: item.version, integrity: item.integrity,
      resolved: 'https://registry.npmjs.org/' + item.name + '/-/fixture-0.0.2.tgz'}]))}};
  return {manifest, lock};
}

test('public Native lock requires the real entry and selected OS, permits only original optional OS metadata', () => {
  const {manifest, lock} = fixture();
  assert.equal(admitPublicCliLock(lock, manifest, 'linux-x64-gnu').length, 3);
  delete lock.packages['node_modules/@actql/cli-darwin-arm64'];
  assert.equal(admitPublicCliLock(lock, manifest, 'linux-x64-gnu').length, 2);
  delete lock.packages['node_modules/@actql/cli-linux-x64-gnu'];
  assert.throws(() => admitPublicCliLock(lock, manifest, 'linux-x64-gnu'));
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

test('Native public 0.0.3 binds exact selected version, platform, upper digest and original child', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-native-fixed-binding-'));
  t.after(() => rm(directory, {recursive: true}));
  const id = 'native', root = join(directory, id), version = '0.0.3';
  const source = 'e'.repeat(40), registry = 'https://registry.npmjs.org/', tag = 'candidate-synthetic';
  await mkdir(root);
  const names = ['@actql/cli-linux-x64-gnu', '@actql/cli-darwin-arm64', 'actql'];
  const hash = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
  type Artifact = Parameters<typeof verifyPublicNativeReleaseBinding>[1]['packages'][number];
  const packages: Artifact[] = [];
  for (const [index, name] of names.entries()) {
    const data = Buffer.from('Inert archive bytes for ' + name), file = `piece-${index}.tgz`;
    await writeFile(join(root, file), data);
    packages.push({name, version, file, bytes: data.length, sha256: hash(data),
      integrity: 'sha512-' + createHash('sha512').update(data).digest('base64')});
  }
  const manifest = {version: 'actql-native-cli-release/0.1', sourceSha: source, cohort: {packageVersion: version, registry, tag}, packages};
  const child = Buffer.from(JSON.stringify(manifest)), childDigest = hash(child);
  await writeFile(join(root, 'release.json'), child);
  const request = {schemaVersion: 'actql-release-request/0.1', releaseId: 'inert-native-upper', version,
    source: {repository: 'https://github.com/actql/actql', commit: source, branch: 'main'},
    targets: [{id, ecosystem: 'npm', packages: names, platforms: ['linux-x64-gnu', 'darwin-arm64'],
      profiles: ['local'], destination: registry, channels: [tag]}],
    notes: {summary: 'Inert upper binding', breakingChanges: [], migration: [], knownLimitations: []}};
  const policy = {schemaVersion: 'actql-release-policy/0.1', allowedLines: ['0.0'], publicationAuthority: 'external-owner-approval-required'};
  const fixed = Buffer.from(JSON.stringify({schemaVersion: 'actql-release-set/0.1', release: releaseVersion(version), request,
    policy, acceptance: 'unaccepted', qualification: 'Inert data only',
    cohorts: [{targetId: id, kind: 'native-npm', path: 'native/release.json', bytes: child.length, sha256: childDigest, verification: 'Inert'}],
    artifacts: packages.map(item => ({targetId: id, ecosystem: 'npm', ...item, path: 'native/' + item.file}))}));
  const manifestSha256 = hash(fixed);
  await writeFile(join(directory, 'release-set.json'), fixed);
  await writeFile(join(directory, 'release-set.sha256'), manifestSha256 + '  release-set.json\n');
  const options = {manifestSha256: childDigest, releaseSet: {directory, manifestSha256, targetId: id}};
  for (const platform of request.targets[0].platforms) {
    const binding = await verifyPublicNativeReleaseBinding(options, manifest, platform);
    assert(binding);
    assert.equal(binding.manifestSha256, manifestSha256);
    assert.equal(binding.cohortManifestSha256, childDigest);
    assert.equal(binding.version, version);
    assert.deepEqual(binding.artifacts, packages);
  }
  await assert.rejects(verifyPublicNativeReleaseBinding({manifestSha256: childDigest}, manifest, 'linux-x64-gnu'), /requires the exact fixed release set/u);
  await assert.rejects(verifyPublicNativeReleaseBinding(options, manifest, 'linux-x64'), /platform or profile/u);
  await assert.rejects(verifyPublicNativeReleaseBinding({...options, manifestSha256: 'f'.repeat(64)}, manifest, 'linux-x64-gnu'), /child digest differs/u);
  await assert.rejects(verifyPublicNativeReleaseBinding(options, {...manifest, sourceSha: 'f'.repeat(40)}, 'linux-x64-gnu'));
  await assert.rejects(verifyPublicNativeReleaseBinding(options, {...manifest, packages: packages.toReversed()}, 'linux-x64-gnu'));
  const lock: TestLock = {lockfileVersion: 3, packages: {'': {dependencies: {actql: version}}, ...Object.fromEntries(packages.map(item =>
    ['node_modules/' + item.name, {version, integrity: item.integrity, resolved: registry + item.file}]))}};
  assert.equal(admitPublicCliLock(lock, manifest, 'linux-x64-gnu').length, 3);
  lock.packages[''].dependencies!.actql = '0.0.2';
  assert.throws(() => admitPublicCliLock(lock, manifest, 'linux-x64-gnu'), /exact public CLI entry/u);
});
