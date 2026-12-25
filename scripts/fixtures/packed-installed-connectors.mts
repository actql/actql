import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {mkdir, readFile, stat, writeFile} from 'node:fs/promises';
import {registerHooks, syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL, fileURLToPath} from 'node:url';
import http from 'node:http';
import https from 'node:https';
import net from 'node:net';
import tls from 'node:tls';
import type {AdoptedGitHubInventory, GitHubInventoryAdoption} from './native-github-inventory-adoption.mjs';

const duckdbLoads: string[] = [];
const duckdbHook = registerHooks({resolve(specifier, context, next) {
  if (specifier.startsWith('@duckdb/')) duckdbLoads.push(specifier);
  return next(specifier, context);
}});
const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
const {connect} = await import('@actql/node');

const root = fileURLToPath(new URL('./node_modules/@actql/local-node/', import.meta.url));
const {installedConnectors} = await import(pathToFileURL(join(root,
  'adapters/connectors-builtin/installations.generated.mjs')).href);
const {loadInstalledConnectorModule, loadInstalledEffectModule, providerBundleUrl} = await import(pathToFileURL(join(root,
  'adapters/host-node/installed-connectors.mjs')).href) as
  typeof import('../../adapters/host-node/installed-connectors.mjs');
const sourceRoles = JSON.parse(process.argv[3]!) as Record<string, 'publication' | 'runtime'>;
const installedSourceRoles = [];
const providers = [];
for (const entry of installedConnectors) {
  const url = providerBundleUrl(entry);
  if (entry.providerBundle === undefined) {
    assert.equal(url, undefined, entry.name);
  } else {
    assert.ok(url!.href.startsWith(pathToFileURL(root).href));
    const runtime = await import(url!.href);
    assert.ok(Object.keys(runtime).length > 0, entry.name);
  }
  if (entry.source) {
    const profile = entry.source.profileVersion;
    const role = sourceRoles[profile];
    assert.ok(role === 'publication' || role === 'runtime', profile);
    installedSourceRoles.push(profile);
    if (role === 'publication') {
      const publication = await loadInstalledConnectorModule(entry, 'publication');
      assert.equal(typeof publication.publish, 'function', entry.name);
    } else {
      await loadInstalledConnectorModule(entry);
    }
  }
  if (entry.effect) await loadInstalledEffectModule(entry, 'publication');
  providers.push(entry.name);
}
assert.deepEqual(installedSourceRoles.toSorted(), Object.keys(sourceRoles).toSorted());
assert.ok(providers.includes('github'));
const runtimeEntry = '@actql/local-node/runtime';
const moon = await import(runtimeEntry);
const {canonicalJson} = await import(pathToFileURL(join(root,
  'adapters/host-node/local-account-config.mjs')).href);
const {checked} = await import(pathToFileURL(join(root,
  'adapters/host-common/runtime-result.mjs')).href);
const {rowSourceCheckEnvironment} = await import(pathToFileURL(join(root,
  'adapters/host-node/installed-row-source-environment.mjs')).href) as
  typeof import('../../adapters/host-node/installed-row-source-environment.mjs');
const github = installedConnectors.find((entry: {name: string}) => entry.name === 'github');
const githubCodec = await import(providerBundleUrl(github)!.href);
const {views} = JSON.parse(githubCodec.installedHttpSourcePublicationDefinition()) as {views: string};
await readFile(join(root, 'src/connectors/github/writes.json'), 'utf8');
// The normal common owner issues the Catalog identity of these authored
// declarations. This fixture grants no real provider access or Run authority.
const declaration = checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
  'gh-fixture', 'github', 'github/0.1', views, undefined));
const declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration));
const baseEnvironment = await readFile(join(root, 'spec/local-check-environment.json'), 'utf8');
const environment = rowSourceCheckEnvironment(baseEnvironment.trimEnd(), declared).wire;
const directory = join(process.cwd(), 'installed-fixture');
await mkdir(directory, {mode: 0o700});
const keys = generateKeyPairSync('ed25519');
await writeFile(join(directory, 'fixture.key'), keys.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
const sitePath = join(directory, 'site.json'), publicationPath = join(directory, 'publication.json');
const apiOrigin = 'https://github.fixture.invalid';
await writeFile(sitePath, JSON.stringify({
  version: 'actql-installed-github-site/0.1', apiOrigin,
  owner: 'fixture', repo: 'repository', namespaceId: 'fixture-namespace',
  environment: 'test', siteKey: 'fixture-site', siteGeneration: 1,
  credentialAuthorityId: 'fixture-authority', credentialKeyId: 'fixture-key',
  credentialPrivateKeyPath: join(directory, 'fixture.key'),
  journalRoot: join(directory, 'credential-journal'),
  tokenEnvironment: 'ACTQL_TEST_UNUSED_PROVIDER_TOKEN',
}));
await writeFile(publicationPath, JSON.stringify({
  version: 'actql-github-publication/0.1', apiOrigin, owner: 'fixture', repo: 'repository',
  repository: {id: 1729, node_id: 'R_fixture'}, catalogCid: declared.catalog_cid,
  connectorId: 'gh-fixture',
}));
const accountConfigurationWire = canonicalJson({
  version: 'actql-execution-account-config/0.1', account_id: 'fixture-account',
  entries: [{entry_id: 'fixture-installation', outcome: 'allow', exclusions: [],
    principal: {all: true}, connection: {all: true}, resource: {all: true},
    operation: {any_of: ['effect', 'read', 'write']}}],
});
const common = {siteProfilePath: sitePath, publicationPath,
  connectorId: 'gh-fixture', accountConfigurationWire};
const sourcePath = join(directory, 'source.json'), effectPath = join(directory, 'effect.json');
await writeFile(sourcePath, JSON.stringify({version: 'actql-installed-github-source/0.1', ...common,
  limits: {maxResponseBytes: 65_536, maxTotalResponseBytes: 262_144, maxNodes: 4_096, maxDepth: 32,
    maxRows: 3, maxPages: 3, maxRequests: 4, perPage: 1, maxRequestBytes: 16_384,
    maxCursorBytes: 3_072, maxIdentityBytes: 65_536, maxTargetBytes: 1_024,
    maxValueNodes: 4_096, maxValueTextBytes: 65_536,
    maxRowsWireBytes: 65_536, maxRowsWireNodes: 4_096, maxRowsWireDepth: 32,
    maxDeclarationBytes: 12_288, maxDeclarationNodes: 16_384, maxSecretBytes: 128, maxCaBytes: 16_384},
}));
await writeFile(effectPath, JSON.stringify({version: 'actql-installed-github-effect/0.1', ...common,
  writes: [{resource: 'issue_comments', sources: [
    {target: 'subject_id', field: 'node_id', null_behavior: 'reject'},
    {target: 'body', field: 'comment', null_behavior: 'reject'},
  ]}],
}));
let networkCalls = 0, secretCalls = 0;
const denyNetwork = () => { networkCalls++; throw new Error('NoProviderIOAllowed'); };
globalThis.fetch = denyNetwork;
for (const module of [http, https]) { module.request = denyNetwork; module.get = denyNetwork; }
net.connect = denyNetwork; net.createConnection = denyNetwork; tls.connect = denyNetwork;
syncBuiltinESMExports();
const resolveSecret = () => { secretCalls++; throw new Error('NoProviderCredentialAllowed'); };
const setup = process.argv[2];
assert(setup, 'The packed inventory needs the checkout Native GitHub fixture setup');
const input: GitHubInventoryAdoption = {directory, packageDirectory: root,
  sourcePath, effectPath, sitePath, publicationPath, environment};
const adopted = JSON.parse(execFileSync(process.execPath, [setup, JSON.stringify(input)], {
  encoding: 'utf8', timeout: 30000,
})) as AdoptedGitHubInventory;
const {principal, connection} = adopted;
for (const [kind, directory, account] of [
  ['source', adopted.sourceDirectory, adopted.sourceAccount],
  ['effect', adopted.effectDirectory, adopted.effectAccount],
] as const) {
  const original = Buffer.from(account);
  const journalPath = join(directory, 'state', 'client.sqlite3');
  const journalOriginal = await stat(journalPath, {bigint: true});
  const host = await openInstalledRemoteHttpHost({directory, authenticate: () => principal,
    authorization: {principal, connection, realization: 'row-source-acquired',
      currentAccount: subject => subject === principal ? original : undefined},
    ...(kind === 'source' ? {resolveSourceSecret: resolveSecret} : {resolveEffectSecret: resolveSecret}),
  });
  try {
    assert.equal(typeof host.handler, 'function');
  } finally { await host.close(); }
  const journal = await stat(journalPath, {bigint: true});
  assert.deepEqual([journal.dev, journal.ino], [journalOriginal.dev, journalOriginal.ino]);
}
const local = await connect({mode: 'local', installation: {
  directory: adopted.effectDirectory, resolveEffectSecret: resolveSecret,
}});
await local.close();
await assert.rejects(stat(join(adopted.effectCredentials, 'credential-journal.sqlite3')),
  {code: 'ENOENT'});
assert.equal(networkCalls, 0);
assert.equal(secretCalls, 0);
duckdbHook.deregister();
assert.deepEqual(duckdbLoads, [], 'Opening the installed connectors leaves DuckDB unloaded');
console.log('PACKED_INSTALLED_CONNECTORS', JSON.stringify({
  providers, githubSourceOpened: true, githubEffectOpened: true,
  networkCalls, secretCalls, duckdbResolutions: duckdbLoads.length,
}));
