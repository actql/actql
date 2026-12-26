import assert from 'node:assert/strict';
import test from 'node:test';

type Reply = Readonly<{$tag: 1; _0: object}> | Readonly<{$tag: 0; _0: string}>;
type PublicationRuntime = Readonly<{
  clientReadConnectorPublicationProfile(bytes: Uint8Array, effect: boolean): Reply;
  clientPrepareConnectorProfilePublication(profile: object, site: Uint8Array, principal: string): Reply;
}>;
const wire = (value: object) => Buffer.from(JSON.stringify(value));

test('GitHub repository and Site validation precede credential acquisition', async () => {
  const common: PublicationRuntime = await import(new URL(
    '../../../../_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js', import.meta.url).href);
  const native: Readonly<{githubRepositoryAccessValid(owner: string, repo: string): boolean}> =
    await import(new URL(
      '../../../../_build/js/release/build/actql/actql/connectors/github/host_node/host_node.js', import.meta.url).href);
  const boundary = 'a'.repeat(100);
  for (const [owner, repo] of [['octo', 'hello.js'], ['A_0-', '...'], [boundary, boundary]]) {
    assert.equal(native.githubRepositoryAccessValid(owner!, repo!), true);
  }
  for (const invalid of ['', '.', '..', 'o/x', 'r?x', 'r%2F', '東京', 'repo\n', boundary + 'x']) {
    assert.equal(native.githubRepositoryAccessValid(invalid, 'repo'), false);
    assert.equal(native.githubRepositoryAccessValid('owner', invalid), false);
  }

  const site = {version: 'actql-installed-github-site/0.1', apiOrigin: 'https://github.invalid',
    credentialAuthorityId: 'fixture-authority', credentialKeyId: 'fixture-key',
    credentialPrivateKeyPath: '/fixture/MUST-NOT-READ.key', environment: 'test',
    journalRoot: '/fixture/MUST-NOT-OPEN', namespaceId: 'fixture', owner: 'octo', repo: 'hello.js',
    siteGeneration: 0, siteKey: 'fixture', tokenEnvironment: 'MUST_NOT_RESOLVE'};
  const profile = {connectorId: 'github', siteProfilePath: '/fixture/site.json',
    publicationPath: '/fixture/publication.json',
    accountConfigurationWire: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'fixture-account', entries: []})};
  for (const effect of [false, true]) {
    const original = common.clientReadConnectorPublicationProfile(wire({...profile,
      version: effect ? 'actql-installed-github-effect/0.1' : 'actql-installed-github-source/0.1',
      ...(effect ? {writes: [{resource: 'issue_comments', sources: [
        {field: 'node_id', target: 'subject_id', null_behavior: 'reject'},
        {field: 'body', target: 'body', null_behavior: 'reject'},
      ]}]} : {}),
    }), effect);
    if (original.$tag === 0) assert.fail(original._0);
    const prepare = (current: object) => common.clientPrepareConnectorProfilePublication(original._0,
      wire(current), 'operator');
    const refusal = (candidate: object) => {
      const result = prepare(candidate);
      if (result.$tag === 1) assert.fail('Expected Site validation to refuse');
      return result._0;
    };
    assert.equal(prepare(site).$tag, 1);
    assert.equal(prepare({...site, apiOrigin: 'https://[::1]:8443', caPath: '/fixture/ca.pem'}).$tag, 1);
    for (const invalid of [
      {...site, apiOrigin: 'https://github.invalid:443'},
      {...site, apiOrigin: 'https://github.invalid/'},
      {...site, tokenEnvironment: '1TOKEN'},
      {...site, caPath: './ca.pem'},
    ]) {
      assert.equal(refusal(invalid), 'InvalidInstalledPublicationSite');
    }
    for (const repo of ['..', 17, ['hello.js']]) {
      assert.equal(refusal({...site, repo}), 'InvalidGitHubRepository');
    }
  }
});
