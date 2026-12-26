import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../adapters/site-node/https-exchange-fixture.mjs';
import {INSTALLED_GITHUB_SITE_VERSION, INSTALLED_GITHUB_SOURCE_VERSION,
  restoreGitHubDeclaration, type GitHubDeclarationRuntime, type GitHubPublication} from '../../adapters/connectors/github/test/github-publication.fixture.mjs';
import {graphqlRoute, issueReads} from '../../adapters/connectors/github/test/github-graphql.fixture.mjs';
import {declaredSourceFixtureEnvironment} from './declared-source-environment.mjs';
import {adoptHttpsSiteForTest} from './native-https-site-adoption.mjs';

export async function openExplorerStopProvider(root: string, packageDirectory: string) {
  // Product modules come from the consumer. The checkout supplies the peer
  // and the same Native Site adopter used by the installed connector tests.
  const at = (name: string) => pathToFileURL(join(packageDirectory, name)).href;
  const runtime = '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
  const localRuntime = join(packageDirectory, '_build/local-runtime');
  const moon: GitHubDeclarationRuntime = await import(at(runtime));
  const provider = await import(at('_build/js/release/build/connectors/github/host_node/host_node.js'));
  const baseEnvironment = await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8');

  const tls = await fixtureCertificates(root);
  const held = Promise.withResolvers<void>();
  const release = Promise.withResolvers<void>();
  const route = graphqlRoute(() => ({
    repositories: new Map([['R_hello', {databaseId: 1296269, nameWithOwner: 'octocat/hello', issues: [{number: 1}]}]]),
    names: new Map([['octocat/hello', 'R_hello']]),
  }));
  const api = await openHttpsExchangeFixture(undefined, {routes: [
    {...route, bodyIncludes: 'query ActqlIssues(', async handle(exchange) {
      held.resolve();
      await release.promise;
      return route.handle(exchange);
    }},
    route,
  ]});
  try {
    const principal = 'operator';
    const resolveSecret = async () => 'test-only-token';
    const directory = join(root, 'adopted');
    const siteProfilePath = join(root, 'github-site.json');
    const profilePath = join(root, 'github-source.json');
    const key = generateKeyPairSync('ed25519').privateKey;
    const credentialPrivateKeyPath = join(root, 'credential.key');
    await writeFile(credentialPrivateKeyPath, key.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
    const site = {version: INSTALLED_GITHUB_SITE_VERSION, apiOrigin: api.origin, owner: 'octocat', repo: 'hello',
      namespaceId: 'namespace-a', environment: 'test', siteKey: 'github-site', siteGeneration: 1,
      credentialAuthorityId: 'host-credential-authority', credentialKeyId: 'host-credential-key',
      credentialPrivateKeyPath, journalRoot: join(root, 'credential-journal'),
      tokenEnvironment: 'ACTQL_TEST_GITHUB_TOKEN', caPath: api.caPath};
    const sourceConnection = 'github:' + new URL(api.origin).host + '/octocat/hello';
    const profile = {version: INSTALLED_GITHUB_SOURCE_VERSION, siteProfilePath,
      publicationPath: join(root, 'github-publication.json'), connectorId: 'gh-hello',
      accountConfigurationWire: JSON.stringify({
        version: 'actql-execution-account-config/0.1', account_id: 'github-source-account',
        entries: [{connection: {any_of: [sourceConnection]}, entry_id: 'issues-read', exclusions: [],
          operation: {any_of: ['read']}, outcome: 'allow', principal: {all: true}, resource: {any_of: ['issues']}}],
      })};
    const {declared} = restoreGitHubDeclaration(moon, provider, profile.connectorId);
    const publication: GitHubPublication = {
      version: 'actql-github-publication/0.1', apiOrigin: api.origin, owner: site.owner, repo: site.repo,
      repository: {id: 1296269, node_id: 'R_hello'}, connectorId: profile.connectorId, catalogCid: declared.catalog_cid,
    };
    await writeFile(profile.publicationPath, JSON.stringify(publication));
    const environment = declaredSourceFixtureEnvironment(baseEnvironment.trimEnd(), declared).wire;
    const account = await adoptHttpsSiteForTest({directory, profile, site, environment, realization: 'row-source-acquired',
      sourceConnection, resources: ['issues'], results: ['main'], cancellation: true, siteFile: 'github-site.json',
      principal, artifactDirectory: localRuntime});
    return {directory, account, principal, resolveSecret, tls, held: held.promise, release: release.resolve,
      reads: () => issueReads(api), close: api.close};
  } catch (error) {
    release.resolve();
    await api.close();
    throw error;
  }
}
