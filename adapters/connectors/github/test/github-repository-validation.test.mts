import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {prepareHttpSourcePublicationSite, publishHttpSourceDeclaration, registeredHttpPublicationDefinition,
  type HttpPublicationProvider, type PublicationSiteRuntime} from '../../../host-node/installed-source-publication.mjs';
import {githubRegistration} from './github-publication.fixture.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {installedEffectTable, loadInstalledEffectModule} from '../../../host-node/installed-connectors.mjs';

test('GitHub actual scalar repository rule gates Effect and publication before credentials', async t => {
  const moon = await import(new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url).href) as PublicationSiteRuntime;
  const native = await import(new URL('../../../../_build/js/release/build/connectors/github/host_node/host_node.js',
    import.meta.url).href) as HttpPublicationProvider & {githubRepositoryAccessValid(owner: string, repo: string): boolean};
  const definition = registeredHttpPublicationDefinition(native);
  const readSite = () => prepareHttpSourcePublicationSite(moon, path, 'github', definition, native);
  const boundary = 'a'.repeat(100);
  for (const [owner, repo] of [['octo', 'hello.js'], ['A_0-', '...'], [boundary, boundary]]) {
    assert.equal(native.githubRepositoryAccessValid(owner, repo), true);
  }
  for (const invalid of ['', '.', '..', 'o/x', 'r?x', 'r%2F', '東京', 'repo\n', boundary + 'x']) {
    assert.equal(native.githubRepositoryAccessValid(invalid, 'repo'), false);
    assert.equal(native.githubRepositoryAccessValid('owner', invalid), false);
  }
  const root = await mkdtemp(join(tmpdir(), 'actql-github-name-rule-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = join(root, 'site.json');
  const site = {version: 'actql-installed-github-site/0.1', apiOrigin: 'https://github.invalid',
    credentialAuthorityId: 'unused-authority', credentialKeyId: 'unused-key',
    credentialPrivateKeyPath: join(root, 'MUST-NOT-READ.key'), environment: 'test',
    journalRoot: join(root, 'MUST-NOT-OPEN'), namespaceId: 'fixture', owner: 'octo', repo: 'hello.js',
    siteGeneration: 0, siteKey: 'fixture', tokenEnvironment: 'MUST_NOT_RESOLVE'};
  await writeFile(path, JSON.stringify(site));
  const admitted = await readSite();
  const {owner, repo, ...physicalSite} = site;
  assert.deepEqual(admitted.document, physicalSite);
  assert.deepEqual(admitted.target.fields, [owner, repo]);
  assert.equal(admitted.ca, undefined);
  assert.equal(admitted.target.connection, 'github:github.invalid/octo/hello.js');
  const caPath = join(root, 'ca.pem');
  await writeFile(caPath, 'retained fixture CA');
  const ipv6Site = {...site, apiOrigin: 'https://[::1]:8443', caPath};
  await writeFile(path, JSON.stringify(ipv6Site));
  const withCa = await readSite();
  assert.deepEqual(withCa.document, {...physicalSite, apiOrigin: ipv6Site.apiOrigin, caPath});
  assert.deepEqual(withCa.ca, Buffer.from('retained fixture CA'));
  assert.equal(withCa.target.connection, 'github:[::1]:8443/octo/hello.js');
  for (const invalid of [
    {...site, apiOrigin: 'https://github.invalid:443'},
    {...site, apiOrigin: 'https://github.invalid/'},
    {...site, tokenEnvironment: '1TOKEN'},
    {...site, caPath: './ca.pem'},
  ]) {
    await writeFile(path, JSON.stringify(invalid));
    await assert.rejects(readSite(), {code: 'InvalidInstalledGitHubSite'});
  }
  const unreachable = () => assert.fail('Repository refusal must precede credentials/declaration/publication');
  let nativeCalls = 0;
  const provider = Object.freeze({...native, installedHttpSourcePublicationRequest(fields: readonly string[]) {
    nativeCalls++;
    return native.installedHttpSourcePublicationRequest(fields);
  }});
  const sourceProfile = {version: 'actql-installed-github-source/0.1', connectorId: 'github',
    siteProfilePath: path, publicationPath: join(root, 'MUST-NOT-READ-publication.json'),
    accountConfigurationWire: 'unused'};
  const effectProfile = {...sourceProfile, version: 'actql-installed-github-effect/0.1',
    writes: [{resource: 'issues', sources: [{field: 'body', target: 'body', null_behavior: 'refuse'}]}]};
  const effectEntry = installedEffectTable(installedConnectors).get(effectProfile.version);
  assert.ok(effectEntry);
  const {publish: publishEffect} = await loadInstalledEffectModule(effectEntry, 'publication');
  assert.ok(publishEffect);
  const options = {root, principalId: 'fixture', moon, providerMoon: provider,
    installation: githubRegistration, runtimeBundleCid: 'unused', resolveSecret: unreachable};
  for (const caller of [
    async () => publishEffect(effectProfile, options),
    async () => publishHttpSourceDeclaration(sourceProfile, options),
  ]) {
    await writeFile(path, JSON.stringify({...site, repo: '..', caPath: join(root, 'MUST-NOT-READ-ca')}));
    const before = nativeCalls;
    await assert.rejects(caller(), {code: 'InvalidGitHubRepository'});
    assert.equal(nativeCalls, before + 1);
    // Each malformed binding is refused before opening the credential Site.
    for (const [index, repo] of [17, ['hello.js']].entries()) {
      await writeFile(path, JSON.stringify({...site, repo}));
      await assert.rejects(caller(), {code: 'InvalidGitHubRepository'});
      assert.equal(nativeCalls, before + 2 + index);
    }
  }
});
