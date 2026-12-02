// Inert normal-format archive and installed-tree components. HTTP is injected;
// no real public install, product runtime, owner approval or supplier occurs.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {cp, mkdir, mkdtemp, readFile, writeFile, rm, rename, symlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {before, after, type TestContext} from 'node:test';
import {admitCohort, stagePackage, unpack, inventory} from './package-release.mjs';
import {observeNpmPackageRelease} from './release-registry.mjs';
import {freezeReleaseSet} from './release-set.mjs';
import {releaseInstallSelection, publicNpmRegistry, publicConsumerEnvironment,
  publicInstallCommand, verifyPublicConsumer, verifyPublicNodeReleaseBinding} from './release-public-install.mjs';

const sha = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
type NodeManifest = Parameters<typeof verifyPublicConsumer>[1];
type PublicSelection = Extract<ReturnType<typeof releaseInstallSelection>, {kind: 'public-npm'}>;
type NodeEntry = Parameters<typeof verifyPublicConsumer>[2];
type LockEntry = {dependencies?: Record<string, string>; version?: string; integrity?: string; resolved?: string; link?: boolean};
let root: string, directory: string, manifest: NodeManifest, original: Buffer,
  manifestSha256: string, fixedDirectory: string, fixedSet: Awaited<ReturnType<typeof freezeReleaseSet>>;

before(async () => {
  root = await mkdtemp(join(tmpdir(), 'actql-public-consumer-component-'));
  ({directory, manifest, original, manifestSha256, fixedDirectory, fixedSet} = await cohortFixture(root));
});
after(async () => {if (root) await rm(root, {recursive: true, force: true});});

async function cohortFixture(root: string, {provider = false, packageVersion = '0.0.7-rc.1'} = {}) {
  const directory = join(root, 'cohort');
  const development = join(directory, 'development'); await mkdir(development, {recursive: true});
  const packRoot = join(root, 'pack-environment'); await mkdir(packRoot);
  const packEnvironment = publicConsumerEnvironment(process.env, packRoot);
  for (const path of [packEnvironment.HOME, packEnvironment.TMPDIR]) await mkdir(path);
  await writeFile(packEnvironment.npm_config_userconfig, `registry=${publicNpmRegistry}\n`);
  await writeFile(packEnvironment.npm_config_globalconfig, '');
  const cohort = admitCohort({version: 'actql-package-release-cohort/0.1', packageVersion,
    registry: publicNpmRegistry, access: 'public', tag: 'candidate-synthetic',
    packages: ['client-wire', 'sdk', 'local-node', 'node', ...(provider ? ['provider-ai-sdk'] : [])]});
  const license = join(root, 'LICENSE'); await writeFile(license, 'Independent inert fixture license\n');
  const packages: NodeManifest['packages'] = [], tarballs: Record<string, string> = {};
  for (const [index, name] of cohort.packages.entries()) {
    const path = join(root, `original-${name}`); await mkdir(path);
    const dependencies = index && name !== 'provider-ai-sdk'
      ? {[`@actql/${cohort.packages[index - 1]}`]: '0.0.0-development'} : {};
    await writeFile(join(path, 'package.json'), JSON.stringify({name: `@actql/${name}`, version: '0.0.0-development',
      private: true, type: 'module', files: ['index.mjs', 'index.d.ts', ...(name === 'provider-ai-sdk' ? ['npm-shrinkwrap.json'] : [])],
      exports: {'.': {types: './index.d.ts', default: './index.mjs'}},
      dependencies}));
    if (name === 'provider-ai-sdk') await writeFile(join(path, 'npm-shrinkwrap.json'), JSON.stringify({
      name: '@actql/provider-ai-sdk', lockfileVersion: 3, packages: {'': {name: '@actql/provider-ai-sdk'}}}));
    await writeFile(join(path, 'index.mjs'), 'export const inert = 73;\n');
    await writeFile(join(path, 'index.d.ts'), 'export declare const inert: number;\n');
    execFileSync('npm', ['pack', '--ignore-scripts', '--json', '--pack-destination', development, '--cache', join(root, 'npm-cache')],
      {cwd: path, env: packEnvironment, encoding: 'utf8', stdio: 'pipe'});
    const item = await stagePackage({archive: join(development, `actql-${name}-0.0.0-development.tgz`),
      destination: directory, name, cohort, license});
    packages.push(item); tarballs[name] = item.originalSha256;
  }
  await writeFile(join(development, 'packed-client-packages.json'), JSON.stringify({revision: 'a'.repeat(40), tarballs}));
  const manifest: NodeManifest = {version: 'actql-package-release/0.1', sourceSha: 'a'.repeat(40), preparedAt: '2000-01-01T00:00:00Z',
    cohort, recipeSha256: 'b'.repeat(64), cohortSha256: 'c'.repeat(64), toolchain: {fixture: true} as unknown as NodeManifest['toolchain'],
    generation: 'normal-prepack-then-metadata-and-license-only', packages};
  const original = Buffer.from(JSON.stringify(manifest)), manifestSha256 = sha(original);
  await writeFile(join(directory, 'release.json'), original);
  const fixedDirectory = join(root, 'fixed');
  const fixedSet = await freezeReleaseSet({request: {schemaVersion: 'actql-release-request/0.1', releaseId: 'inert-node-install-binding',
    version: manifest.cohort.packageVersion, source: {repository: 'https://github.com/actql/actql', commit: manifest.sourceSha, branch: 'main'},
    targets: [{id: 'node', ecosystem: 'npm', packages: manifest.packages.map(value => value.name), platforms: ['darwin-arm64'],
      profiles: ['local', 'remote'], destination: publicNpmRegistry, channels: [manifest.cohort.tag]}],
    notes: {summary: 'Inert upper binding only', breakingChanges: [], migration: [], knownLimitations: ['No product/runtime/publication']}},
    policy: {schemaVersion: 'actql-release-policy/0.1', allowedLines: ['0.0'], publicationAuthority: 'external-owner-approval-required'},
    cohorts: [{targetId: 'node', kind: 'node-npm', directory}], destination: fixedDirectory});
  return {directory, manifest, original, manifestSha256, fixedDirectory, fixedSet};
}

async function transport() {
  const routes = new Map<string, () => Response>(), calls: string[] = [];
  for (const item of manifest.packages) {
    const metadata = `${publicNpmRegistry}${encodeURIComponent(item.name)}/${item.version}`;
    const url = `${publicNpmRegistry}${item.name}/-/${item.file}`, bytes = await readFile(join(directory, item.file));
    routes.set(metadata, () => Response.json({name: item.name, version: item.version, dist: {integrity: item.integrity, tarball: url}}));
    routes.set(url, () => new Response(bytes));
  }
  const fetchResponse = (async (url: string, options: RequestInit & {headers: HeadersInit}) => {
    calls.push(url); assert.equal(options.method, 'GET'); assert.equal(options.credentials, 'omit');
    assert.equal(options.redirect, 'error'); assert.equal((options.headers as Record<string, string>).authorization, undefined);
    assert.equal(Object.hasOwn(options, 'body'), false); assert(routes.has(url), `Unexpected request: ${url}`);
    return routes.get(url)!();
  }) as typeof fetch;
  return {routes, calls, fetchResponse, observe: () => observeNpmPackageRelease(directory, manifestSha256, {fetchResponse})};
}

async function consumer(t: TestContext, entry: NodeEntry = 'node', fixture = {directory, manifest}) {
  const {directory, manifest} = fixture;
  const path = await mkdtemp(join(root, 'installed-')); t.after(() => rm(path, {recursive: true, force: true}));
  const scope = join(path, 'node_modules/@actql'); await mkdir(scope, {recursive: true});
  const dependencies: Record<string, string> = {[`@actql/${entry}`]: manifest.cohort.packageVersion};
  if (entry === 'provider-ai-sdk') dependencies['@actql/node'] = manifest.cohort.packageVersion;
  const packages: Record<string, LockEntry> = {'': {dependencies}};
  const names = entry === 'provider-ai-sdk' ? manifest.cohort.packages
    : entry === 'node' ? ['client-wire', 'sdk', 'local-node', 'node'] : ['client-wire', 'sdk'];
  for (const name of names) {
    const item = manifest.packages.find(value => value.name === `@actql/${name}`)!, scratch = join(path, `extract-${name}`);
    const payload = await unpack(join(directory, item.file), scratch); await rename(payload, join(scope, name));
    await rm(scratch, {recursive: true});
    packages[`node_modules/${item.name}`] = {version: item.version, integrity: item.integrity,
      resolved: `${publicNpmRegistry}${item.name}/-/${item.file}`};
  }
  const lock = {name: 'independent-inert-consumer', lockfileVersion: 3, packages};
  const save = async () => writeFile(join(path, 'package-lock.json'), JSON.stringify(lock)); await save();
  return {path, lock, save};
}

test('public consumer: mode is explicit, digest-bound and never falls back to loopback or an arbitrary registry', () => {
  assert.equal(releaseInstallSelection(['relative-rc']).kind, 'private-loopback');
  assert.equal(releaseInstallSelection(['relative-rc', '--public-registry', 'a'.repeat(64)]).kind, 'public-npm');
  for (const args of [[], ['rc', '--public-registry'], ['rc', '--public-registry', 'HEAD'],
    ['rc', '--registry', 'http://127.0.0.1:9'], ['rc', '--public-registry', 'a'.repeat(64), '--fallback']])
    assert.throws(() => releaseInstallSelection(args));
});

test('optional public Provider binds its original fifth artifact and installs both exact entries', async t => {
  const providerRoot = await mkdtemp(join(root, 'provider-'));
  const f = await cohortFixture(providerRoot, {provider: true});
  const selection = releaseInstallSelection([f.directory, '--public-registry', f.manifestSha256,
    '--release-set', f.fixedDirectory, f.fixedSet.sha256, '--target', 'node']) as PublicSelection;
  const binding = await verifyPublicNodeReleaseBinding(selection);
  const provider = f.manifest.packages.at(-1)!;
  assert.equal(binding!.artifacts.length, 5);
  assert.equal(binding!.artifacts.at(-1)!.name, '@actql/provider-ai-sdk');
  assert.equal(binding!.artifacts.at(-1)!.sha256, provider.sha256);
  await assert.rejects(verifyPublicNodeReleaseBinding(upperSelection(f.directory)));
  assert.throws(() => publicInstallCommand(manifest, 'provider-ai-sdk'));
  assert.deepEqual(publicInstallCommand(f.manifest, 'provider-ai-sdk').slice(-2),
    ['@actql/node@0.0.7-rc.1', '@actql/provider-ai-sdk@0.0.7-rc.1']);
  const nodeOnly = await consumer(t, 'node', f);
  assert.equal((await verifyPublicConsumer(nodeOnly.path, f.manifest, 'node')).payloads.length, 4);
  const installed = await consumer(t, 'provider-ai-sdk', f);
  assert.deepEqual((await verifyPublicConsumer(installed.path, f.manifest, 'provider-ai-sdk')).payloads.map(row => row.name),
    ['@actql/client-wire', '@actql/sdk', '@actql/local-node', '@actql/node', '@actql/provider-ai-sdk']);
  installed.lock.packages[''].dependencies!['@actql/provider-ai-sdk'] = '0.0.7-rc.2';
  await installed.save();
  await assert.rejects(verifyPublicConsumer(installed.path, f.manifest, 'provider-ai-sdk'), /selected exact public entries/u);
  installed.lock.packages[''].dependencies!['@actql/provider-ai-sdk'] = '0.0.7-rc.1';
  await installed.save();
  await writeFile(join(installed.path, 'node_modules/@actql/provider-ai-sdk/npm-shrinkwrap.json'), '{}');
  await assert.rejects(verifyPublicConsumer(installed.path, f.manifest, 'provider-ai-sdk'), /payload differs/u);
});

const upperSelection = (originalDirectory = directory, fixed = fixedDirectory, digest = fixedSet.sha256) =>
  releaseInstallSelection([originalDirectory, '--public-registry', manifestSha256, '--release-set', fixed, digest, '--target', 'node']) as PublicSelection;

test('fixed Node public consumer: both exact digests and original target are explicit with no fallback', () => {
  const selected = upperSelection();
  assert.equal(selected.kind, 'public-npm'); assert.equal(selected.manifestSha256, manifestSha256);
  assert.deepEqual(selected.releaseSet, {directory: fixedDirectory, manifestSha256: fixedSet.sha256, targetId: 'node'});
  const args = [directory, '--public-registry', manifestSha256, '--release-set', fixedDirectory, fixedSet.sha256, '--target', 'node'];
  for (const [index, value] of [[3, '--fallback'], [5, 'HEAD'], [6, '--package'], [7, '../other']] as const) {
    const changed = [...args]; changed[index] = value; assert.throws(() => releaseInstallSelection(changed));
  }
  assert.throws(() => releaseInstallSelection([...args, '--approve']));
});

test('fixed Node public consumer: full original cohort binds the same fixed child and upper without copying or changing files', async () => {
  const before = [await readFile(join(directory, 'release.json')), await readFile(join(fixedDirectory, 'release-set.json'))];
  const value = await verifyPublicNodeReleaseBinding(upperSelection());
  assert.equal(value!.manifestSha256, fixedSet.sha256); assert.equal(value!.cohortManifestSha256, manifestSha256);
  assert.equal(value!.sourceSha, manifest.sourceSha); assert.equal(value!.targetId, 'node'); assert.equal(value!.artifacts.length, 4);
  assert(value!.qualification.includes('not runtime'));
  assert.deepEqual([await readFile(join(directory, 'release.json')), await readFile(join(fixedDirectory, 'release-set.json'))], before);
  assert.equal(await verifyPublicNodeReleaseBinding(releaseInstallSelection([directory, '--public-registry', manifestSha256]) as PublicSelection), null);
});

test('published v0.0.3 requires the exact upper set while 0.0.2 still admits its verified original child', async () => {
  for (const packageVersion of ['0.0.2', '0.0.3']) {
    const fixtureRoot = await mkdtemp(join(root, 'stable-'));
    const f = await cohortFixture(fixtureRoot, {packageVersion});
    const child = [f.directory, '--public-registry', f.manifestSha256];
    await assert.rejects(verifyPublicNodeReleaseBinding(releaseInstallSelection([f.directory, '--public-registry', 'f'.repeat(64)]) as PublicSelection),
      /Original Node child digest differs/u);
    if (packageVersion === '0.0.2') {
      assert.equal(await verifyPublicNodeReleaseBinding(releaseInstallSelection(child) as PublicSelection), null);
      continue;
    }
    await assert.rejects(verifyPublicNodeReleaseBinding(releaseInstallSelection(child) as PublicSelection), /requires the exact fixed release set and target/u);
    const upper = ['--release-set', f.fixedDirectory, f.fixedSet.sha256, '--target'];
    await assert.rejects(verifyPublicNodeReleaseBinding(releaseInstallSelection([...child, ...upper, 'foreign']) as PublicSelection),
      /Select the original Node npm target/u);
    const result = await verifyPublicNodeReleaseBinding(releaseInstallSelection([...child, ...upper, 'node']) as PublicSelection);
    assert.equal(result!.manifestSha256, f.fixedSet.sha256);
    assert.equal(result!.cohortManifestSha256, f.manifestSha256);
    assert.equal(result!.sourceSha, f.manifest.sourceSha);
    assert.equal(result!.version, packageVersion);
  }
});

test('fixed Node public consumer: flat final artifacts cannot replace missing original development lineage', async () => {
  await assert.rejects(verifyPublicNodeReleaseBinding(upperSelection(join(fixedDirectory, 'node'))), {code: 'ENOENT'});
});

test('fixed Node public consumer: wrong upper child digest or target refuses before consumer execution', async () => {
  await assert.rejects(verifyPublicNodeReleaseBinding(upperSelection(directory, fixedDirectory, 'f'.repeat(64))), /externally retained digest/u);
  const child = upperSelection(); child.manifestSha256 = 'f'.repeat(64);
  await assert.rejects(verifyPublicNodeReleaseBinding(child), /child digest differs/u);
  const target = upperSelection(); target.releaseSet!.targetId = 'other';
  await assert.rejects(verifyPublicNodeReleaseBinding(target), /original Node npm target/u);
});

test('fixed Node public consumer: unchanged final manifest cannot hide changed final or original supplier archive', async t => {
  for (const originalArchive of [false, true]) {
    const own = await mkdtemp(join(root, 'changed-lineage-')); t.after(() => rm(own, {recursive: true}));
    const copy = join(own, 'original'); await cp(directory, copy, {recursive: true});
    const item = manifest.packages[0], path = originalArchive ? join(copy, 'development', item.originalFile) : join(copy, item.file);
    const bytes = await readFile(path); await writeFile(path, Buffer.alloc(bytes.length, 65));
    await assert.rejects(verifyPublicNodeReleaseBinding(upperSelection(copy)));
  }
});

test('fixed Node public consumer: later original upper changes are reobserved rather than returning an earlier tuple', async t => {
  const own = await mkdtemp(join(root, 'changed-upper-')); t.after(() => rm(own, {recursive: true}));
  const copy = join(own, 'fixed'); await cp(fixedDirectory, copy, {recursive: true});
  const selected = upperSelection(directory, copy); await verifyPublicNodeReleaseBinding(selected);
  const path = join(copy, 'node', manifest.packages[0].file), bytes = await readFile(path);
  await writeFile(path, Buffer.alloc(bytes.length, 65));
  await assert.rejects(verifyPublicNodeReleaseBinding(selected));
});

test('public consumer: fresh configuration excludes publisher/source injection and requests only one exact entry without scripts', () => {
  const environment = publicConsumerEnvironment({PATH: '/usr/bin:/bin', HOME: '/old-home', NPM_TOKEN: 'not-forwarded',
    NODE_AUTH_TOKEN: 'not-forwarded', npm_config_userconfig: '/old-config', NODE_OPTIONS: '--require old-code',
    NODE_PATH: '/old-source', ACTQL_LOCAL_SOURCE_PROFILE: 'old-profile', HTTPS_PROXY: 'http://owner:secret@proxy', LANG: 'C'}, '/fresh-owned');
  for (const key of ['NPM_TOKEN', 'NODE_AUTH_TOKEN', 'NODE_OPTIONS', 'NODE_PATH', 'ACTQL_LOCAL_SOURCE_PROFILE', 'HTTPS_PROXY']) assert.equal(environment[key], undefined);
  assert.equal(environment.HOME, '/fresh-owned/home'); assert.equal(environment.npm_config_registry, publicNpmRegistry);
  assert.equal(environment.npm_config_userconfig, '/fresh-owned/npmrc');
  for (const entry of ['node', 'sdk'] as const) assert.deepEqual(publicInstallCommand(manifest, entry), ['install', '--save-exact', '--ignore-scripts',
    '--engine-strict', '--no-audit', '--no-fund', '--registry', publicNpmRegistry, `@actql/${entry}@0.0.7-rc.1`]);
  assert.throws(() => publicInstallCommand(manifest, 'internal' as NodeEntry)); assert.throws(() => publicInstallCommand({...manifest, cohort: {...manifest.cohort, registry: 'http://localhost'}}, 'node'));
});

test('public consumer: real original cohort verifier and existing npm identity/byte reader precede installation, without changing fixed bytes', async () => {
  const f = await transport(), result = await f.observe();
  assert.equal(result.manifestSha256, manifestSha256); assert.equal(result.sourceSha, manifest.sourceSha);
  assert(result.observations.every(item => item.state === 'present')); assert.deepEqual(result.issues, []);
  assert.equal(f.calls.length, 8); assert.equal(result.requests.filter(item => item.sha256 && item.integrity).length, 4);
  assert.deepEqual(await readFile(join(directory, 'release.json')), original);
  const before = f.calls.length;
  await assert.rejects(observeNpmPackageRelease(directory, 'f'.repeat(64), {fetchResponse: f.fetchResponse}), /externally retained manifest/u);
  assert.equal(f.calls.length, before);
});

test('public consumer: absent, unavailable and conflicting public bytes are distinct and cannot qualify an install', async () => {
  const f = await transport(), first = manifest.packages[0];
  const metadata = `${publicNpmRegistry}${encodeURIComponent(first.name)}/${first.version}`;
  for (const [status, expected] of [[404, 'absent'], [503, 'unknown']] as const) {
    f.routes.set(metadata, () => new Response('', {status})); assert.equal((await f.observe()).observations[0].state, expected);
  }
  const binary = `${publicNpmRegistry}${first.name}/-/${first.file}`;
  f.routes.set(metadata, () => Response.json({name: first.name, version: first.version, dist: {integrity: first.integrity, tarball: binary}}));
  f.routes.set(binary, () => new Response(Buffer.alloc(first.bytes, 65)));
  const result = await f.observe(); assert.equal(result.observations[0].state, 'conflict'); assert.match(result.issues[0].reason, /different sha256/u);
});

test('public consumer: actual lock and complete original Node/SDK payload audits remain separate from runtime acceptance', async t => {
  for (const entry of ['node', 'sdk'] as const) {
    const f = await consumer(t, entry), result = await verifyPublicConsumer(f.path, manifest, entry);
    assert.equal(result.entry, `@actql/${entry}`); assert.equal(result.payloads.length, entry === 'node' ? 4 : 2);
    assert.equal(result.version, '0.0.7-rc.1'); assert.match(result.qualification, /runtime\/close\/public source needs/u);
    const lock = await readFile(join(f.path, 'package-lock.json')); assert.equal(result.lockBytes, lock.length); assert.equal(result.lockSha256, sha(lock));
  }
});

test('public consumer: manual internal installs, workspace links, foreign resolutions, nested ActQL copies and changed SRI refuse', async t => {
  const f = await consumer(t), originalLock = structuredClone(f.lock);
  const variants: ((lock: typeof f.lock) => void)[] = [lock => {lock.packages[''].dependencies!['@actql/sdk'] = '0.0.7-rc.1';},
    lock => {lock.packages[''].dependencies!['@actql/node'] = '^0.0.7-rc.1';},
    lock => {lock.packages['node_modules/@actql/sdk'].link = true;},
    lock => {lock.packages['node_modules/@actql/sdk'].resolved = 'file:../old-source';},
    lock => {lock.packages['node_modules/@actql/sdk'].resolved = 'https://other.invalid/pkg.tgz';},
    lock => {lock.packages['node_modules/@actql/sdk'].integrity = 'sha512-other';},
    lock => {lock.packages['node_modules/@actql/node/node_modules/@actql/sdk'] = lock.packages['node_modules/@actql/sdk'];}];
  for (const change of variants) {f.lock = structuredClone(originalLock); change(f.lock); await writeFile(join(f.path, 'package-lock.json'), JSON.stringify(f.lock)); await assert.rejects(verifyPublicConsumer(f.path, manifest, 'node'));}
});

test('public consumer: payload tamper, extra files and symlink aliases refuse while unrelated npm dependency subtrees are not misidentified as payload', async t => {
  const f = await consumer(t), file = join(f.path, 'node_modules/@actql/sdk/index.mjs'), originalBytes = await readFile(file);
  await writeFile(file, Buffer.alloc(originalBytes.length, 65)); await assert.rejects(verifyPublicConsumer(f.path, manifest, 'node'));
  await writeFile(file, originalBytes);
  const extra = join(f.path, 'node_modules/@actql/sdk/undeclared.js'); await writeFile(extra, 'extra');
  await assert.rejects(verifyPublicConsumer(f.path, manifest, 'node')); await rm(extra);
  await rm(file); const keeper = join(f.path, 'same-bytes.mjs'); await writeFile(keeper, originalBytes); await symlink(keeper, file);
  await assert.rejects(verifyPublicConsumer(f.path, manifest, 'node'), /symlink/u); await rm(file); await writeFile(file, originalBytes);
  const dependencies = join(f.path, 'node_modules/@actql/sdk/node_modules/vendor'); await mkdir(dependencies, {recursive: true});
  await writeFile(join(dependencies, 'index.mjs'), 'Unrelated npm-owned dependency bytes');
  assert.equal((await verifyPublicConsumer(f.path, manifest, 'node')).payloads.length, 4);
});

test('public consumer: archive inventory default still includes dependency directories and refuses links, even when consumer audit has a narrow exclusion', async t => {
  const path = await mkdtemp(join(root, 'inventory-')); t.after(() => rm(path, {recursive: true, force: true}));
  await writeFile(join(path, 'payload.txt'), 'own'); await mkdir(join(path, 'node_modules/dep'), {recursive: true});
  await writeFile(join(path, 'node_modules/dep/index.js'), 'dependency');
  assert.equal((await inventory(path)).length, 2); assert.equal((await inventory(path, '', {ignoreInstalledDependencies: true})).length, 1);
  await symlink(join(path, 'payload.txt'), join(path, 'node_modules/dep/alias'));
  await assert.rejects(inventory(path), /symlink/u);
});
