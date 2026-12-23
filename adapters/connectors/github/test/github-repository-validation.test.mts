import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {loadInstalledGitHubSource, publishInstalledGitHubSource, readGitHubSite}
  from '../host/installed-github-source.mjs';
import {bindEffect} from '../host/github-effect-ports.mjs';

test('GitHub actual scalar repository rule gates Source Effect and publication before credentials', async t => {
  // Only this provider package is compiled. No Common/Host, Site, Account,
  // credential, network, request issuer or installed-runtime substitute runs.
  const native = await import(new URL('../../../../_build/js/release/build/connectors/github/host_node/host_node.js', import.meta.url).href) as
    Parameters<typeof readGitHubSite>[2] & Readonly<{githubRepositoryAccessValid(owner: string, repo: string): boolean}>;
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
  const admitted = await readGitHubSite(path, undefined, native);
  assert.deepEqual(admitted, {...site, ca: undefined});
  assert.equal(admitted.connection, 'github:github.invalid/octo/hello.js');
  const caPath = join(root, 'ca.pem');
  await writeFile(caPath, 'retained fixture CA');
  const ipv6Site = {...site, apiOrigin: 'https://[::1]:8443', caPath};
  await writeFile(path, JSON.stringify(ipv6Site));
  const withCa = await readGitHubSite(path, undefined, native);
  assert.deepEqual(withCa, {...ipv6Site, ca: Buffer.from('retained fixture CA')});
  assert.equal(withCa.connection, 'github:[::1]:8443/octo/hello.js');
  for (const invalid of [
    {...site, apiOrigin: 'https://github.invalid:443'},
    {...site, apiOrigin: 'https://github.invalid/'},
    {...site, tokenEnvironment: '1TOKEN'},
    {...site, caPath: './ca.pem'},
  ]) {
    await writeFile(path, JSON.stringify(invalid));
    await assert.rejects(readGitHubSite(path, undefined, native), {code: 'InvalidInstalledGitHubSite'});
  }
  const unreachable = () => assert.fail('Repository refusal must precede credentials/declaration/publication');
  const configurationReader = {readJson: async (selected: string) => {
    assert.equal(selected, path);return JSON.parse(await readFile(path, 'utf8'));
  }, readText: unreachable, readOriginalText: unreachable};
  const construction = {configurationReader, prepareDeclaration: unreachable,
    openRowSite: unreachable, createRowSource: unreachable,
    sourceReaderImplementation: unreachable, createSourceReader: unreachable};
  let nativeCalls = 0;
  const provider = Object.freeze({githubDecodeInstalledSite(wire: string, absolute: (path: string) => boolean) {
    nativeCalls++;return native.githubDecodeInstalledSite(wire, absolute);
  },
  // Explicit immutable fixture metadata for the unrelated CREATE preparer.
  // It issues no opaque value and must never open an actual Effect/Site here.
  installedStandardCreateHttpLimits: () => [1024, 1024, 64, 8]});
  const sourceProfile = {version: 'actql-installed-github-source/0.1', connectorId: 'github',
    siteProfilePath: path, publicationPath: join(root, 'MUST-NOT-READ-publication.json'),
    accountConfigurationWire: 'unused'};
  const publishEffect = bindEffect(native as unknown as Parameters<typeof bindEffect>[0],
    {registration: 'github', revision: 'github/0.1'}).publish;
  const effectProfile = {...sourceProfile, version: 'actql-installed-github-effect/0.1',
    writes: [{resource: 'issues', sources: [{field: 'body', target: 'body', null_behavior: 'refuse'}]}]};
  const options = {providerMoon: provider, configurationReader, construction,
    baseEnvironmentWire: 'unused', ledgerRoot: join(root, 'MUST-NOT-OPEN-ledger'), resolveSecret: unreachable};
  for (const caller of [
    () => loadInstalledGitHubSource(sourceProfile, options as unknown as Parameters<typeof loadInstalledGitHubSource>[1]),
    () => publishEffect(effectProfile as Parameters<typeof publishEffect>[0], options as unknown as Parameters<typeof publishEffect>[1]),
    () => publishInstalledGitHubSource(sourceProfile, options as unknown as Parameters<typeof publishInstalledGitHubSource>[1]),
  ]) {
    await writeFile(path, JSON.stringify({...site, repo: '..', caPath: join(root, 'MUST-NOT-READ-ca')}));
    const before = nativeCalls;
    await assert.rejects(caller(), {code: 'InvalidGitHubRepository'});
    assert.equal(nativeCalls, before + 1);
    // The same decoder rejects numeric and array repository names as data errors.
    for (const [index, repo] of [17, ['hello.js']].entries()) {
      await writeFile(path, JSON.stringify({...site, repo}));
      await assert.rejects(caller(), {code: 'InvalidGitHubRepository'});
      assert.equal(nativeCalls, before + 2 + index);
    }
  }
});
