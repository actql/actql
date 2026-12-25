// Public Client acceptance of the GitHub Issue source on the standard
// installed HTTPS Host, against an independent HTTPS fixture that answers
// as the GitHub REST API (2026-03-10). Expected rows are written by hand
// from the fixture's stored Issues; nothing is derived from product output.
import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {copyFile, mkdir, mkdtemp, readFile, readdir, rename, rm, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {after, type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {AddressInfo} from 'node:net';
import {connect as connectNode} from '@actql/node';
import {ClientError, connect, getSubmissionOutcome, type RunReference} from '../../../../packages/sdk/index.mjs';
import {openInstalledRemoteHttpHost, type InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest} from
  '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {writeNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from
  '../../../../scripts/fixtures/native-local-adoption.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {publishInstalledSourceProfile} from
  '../../../host-node/installed-source.mjs';
import {canonicalJson, contentCid} from '../../../host-node/local-account-config.mjs';
import {composeInstalledCheckEnvironment} from '../../../host-node/installed-check-environment.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source-environment.mjs';
import {selectInstalledHostEnvironment} from
  '../../../host-node/installed-host-policy.mjs';
import {openHttpsExchangeFixture} from
  '../../../site-node/https-exchange-fixture.mjs';
import {graphqlIssue, graphqlRoute, issueReads} from './github-graphql.fixture.mjs';
import {cleanUpGitHubSourceFixture, githubSourceFixtureClose} from './github-standard-host-cleanup.fixture.mjs';
import {installedDuckDbFixtureProvider, observeTwoSourceProvider} from
  '../../../../scripts/fixtures/public-query-input.mjs';
import {INSTALLED_GITHUB_SITE_VERSION, INSTALLED_GITHUB_SOURCE_VERSION,
  restoreGitHubDeclaration, type GitHubPublication as Publication} from './github-publication.fixture.mjs';
import type {HttpPublicationRuntime} from '../../../host-node/installed-source-publication.mjs';

type Api = Awaited<ReturnType<typeof openHttpsExchangeFixture>>;
type HostSources = Parameters<typeof publishInstalledSourceProfile>[1];
type World = ReturnType<Parameters<typeof graphqlRoute>[0]>;
type ProviderRepository = World['repositories'] extends ReadonlyMap<string, infer Value>
  ? {-readonly [K in keyof Value]: Value[K]} : never;
type Issue = ProviderRepository['issues'][number];
type MutableRepository = Omit<ProviderRepository, 'issues'> & {issues: Issue[]};
type FixtureWorld = Omit<World, 'repositories' | 'names'> & {
  repositories: Map<string, MutableRepository>; names: Map<string, string>;
};
const adoptedModes = ['https', 'local'] as const;
type AdoptedMode = typeof adoptedModes[number];
type ParametersAtInstall = {
  secondSource?: boolean; mixedSource?: boolean;
  issueComments?: boolean;
  adoptedReadResource?: 'issues' | 'issue_comments';
  beforeIssueReply?: () => Promise<void>;
  requestMemory?: InstalledRemoteHostOptions['requestMemory'];
};
type PublicHost = Awaited<ReturnType<typeof import('@actql/local-node/http-host').openInstalledRemoteHttpHost>>;
type TestHost = Pick<PublicHost, 'handler'> & {close(): Promise<unknown>};
type HostFailure = Error & {code?: string; primaryFailure?: Error & {code?: string}; cause?: Error;
  cleanupHandle: {status(): {pending: boolean}};
};
type DuckDB = Parameters<typeof observeTwoSourceProvider>[0];
type Step = {
  as?: string; from?: string; select?: string[]; filter?: string;
  derive?: Record<string, unknown>; join?: {with: string; kind: string; max_output_rows: number;
    on: {left: string; right: string}[]; select: Record<string, string>};
  sort?: Record<string, string>[]; to_events?: {id: string; time: string};
  window_events?: {kind: string; size: number}; events?: boolean;
};
type Program = {version: string; id: string; stages: {
  id: string; inputs: Record<string, {connector: string; resource: string} | {result: {stage: string; result: string}}>;
  steps: Step[]; results: Record<string, {from: string; fields: string[]}>;
}[]; results: Record<string, {from: {stage: string; result: string}}>};
type Setup = Awaited<ReturnType<typeof installation>>;
type GraphQLReply = {body: {data: {node: {issues: {nodes: {body?: unknown}[]}}}}};

const generatedCommon = await import(new URL(
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
const commonMoon = generatedCommon as typeof generatedCommon & HostSources['moon'];
const githubPublicationCodec = await import(new URL(
  '../../../../_build/js/release/build/connectors/github/host_node/host_node.js', import.meta.url).href);
const repository = fileURLToPath(new URL('../../../../', import.meta.url));
const scratch = join(repository, '_build', 'github-standard-host');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
  '-subj', '/CN=github-standard-host-fixture',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'host.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'host.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
after(() => rm(tlsRoot, {recursive: true, force: true}));

const owner = userInfo().username;
const runtimeUrl = new URL('../../../../_build/js/release/build/' +
  'connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const fixtureToken = 'test-only-token';
const tokenEnvironment = 'ACTQL_TEST_GITHUB_TOKEN';
const previousToken = process.env[tokenEnvironment];
process.env[tokenEnvironment] = fixtureToken;
after(() => {
  if (previousToken === undefined) delete process.env[tokenEnvironment];
  else process.env[tokenEnvironment] = previousToken;
});
const secret = async () => fixtureToken;
const tokens = new Map([['owner-token', owner]]);
const authenticate: InstalledRemoteHostOptions['authenticate'] = header =>
  header === undefined ? undefined : tokens.get(header.replace(/^Bearer /u, ''));
const repositoryId = 1296269;
// Repository A's Issues as GitHub's GraphQL `Repository.issues` states them
// (pull requests are a separate connection and never appear here).
const storedA = [{number: 1, comments: 1},
  {number: 3, state: 'CLOSED', closedAt: '2026-10-03T00:00:00Z'},
  {number: 4, body: 'text'}, {number: 5}];
// Repository B, which may take A's name.
const storedB = [{number: 1, title: 'B-1'}, {number: 2, title: 'B-2'}];

const accountConfiguration = (connection: string, issueComments = false) => canonicalJson({
  version: 'actql-execution-account-config/0.1',
  account_id: 'github-source-account',
  entries: [{entry_id: 'issues-read', outcome: 'allow', exclusions: [],
    principal: {all: true}, connection: {any_of: [connection]},
    resource: {any_of: issueComments ? ['issue_comments', 'issues'] : ['issues']}, operation: {any_of: ['read']}}]});

const program = JSON.stringify({version: 'actql/0.1', id: 'github-read',
  stages: [{id: 'acquire',
    inputs: {remote: {connector: 'gh-hello', resource: 'issues'}},
    steps: [{filter: "state = 'open'", as: 'open'},
      {select: ['number', 'title', 'author'], as: 'captured'}],
    results: {r: {from: 'captured', fields: ['number', 'title', 'author']}}},
  {id: 'compute',
    inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
    steps: [{select: ['number', 'title', 'author'], as: 'out'}],
    results: {r: {from: 'out', fields: ['number', 'title', 'author']}}}],
  results: {issues: {from: {stage: 'compute', result: 'r'}}}});

async function installation(t: TestContext, {secondSource = false, mixedSource = false, issueComments = false,
  beforeIssueReply, requestMemory, adoptedReadResource = 'issues'}: ParametersAtInstall = {}) {
  // The provider's current state; tests change it after publication while
  // the local Site profile stays fixed.
  const state: FixtureWorld = {
    repositories: new Map([['R_hello', {databaseId: repositoryId,
      nameWithOwner: 'octocat/hello', issues: storedA}]]),
    names: new Map([['octocat/hello', 'R_hello']]), pageSize: 2};
  if (secondSource) {
    state.repositories.set('R_copy', {databaseId: 1296270,
      nameWithOwner: 'octocat/copy', issues: [
        {number: 1, title: 'Copy 1'}, {number: 5, title: 'Copy 5'}]});
    state.names.set('octocat/copy', 'R_copy');
  }
  const issues = graphqlRoute(() => state);
  const api = await openHttpsExchangeFixture(t, {routes: beforeIssueReply === undefined ? [issues] : [
    {...issues, bodyIncludes: 'query ActqlIssues(', async handle(exchange) {
      await beforeIssueReply();
      return issues.handle(exchange);
    }},
    issues,
  ]});
  const root = await mkdtemp(join(scratch, 'host-'));
  const closers: Array<() => unknown> = [];
  t.after(() => cleanUpGitHubSourceFixture(closers, root));
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  const site = {version: INSTALLED_GITHUB_SITE_VERSION, apiOrigin: api.origin,
    owner: 'octocat', repo: 'hello', namespaceId: 'namespace-a',
    environment: 'test', siteKey: 'github-site', siteGeneration: 1,
    credentialAuthorityId: 'host-credential-authority',
    credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    journalRoot: join(root, 'credential-journal'),
    tokenEnvironment, caPath: api.caPath};
  const sitePath = join(root, 'github-site.json');
  await writeFile(sitePath, JSON.stringify(site));
  const connection = 'github:gh-hello';
  const publicationConnection = `github:${new URL(api.origin).host}/octocat/hello`;
  const profile = {version: INSTALLED_GITHUB_SOURCE_VERSION,
    siteProfilePath: sitePath,
    publicationPath: join(root, 'github-publication.json'),
    connectorId: 'gh-hello',
    accountConfigurationWire: accountConfiguration(publicationConnection, issueComments)};
  const profilePath = join(root, 'source-profile.json');
  await writeFile(profilePath, JSON.stringify(profile));
  const secondProfilePath = join(root, 'source-profile-copy.json');
  const secondConnection = 'github:gh-copy';
  const secondPublicationConnection = `github:${new URL(api.origin).host}/octocat/copy`;
  const secondSite = {...site, repo: 'copy', siteKey: 'github-site-copy',
    journalRoot: join(root, 'credential-journal-copy')};
  const secondProfile = {...profile, siteProfilePath: join(root, 'github-site-copy.json'),
    publicationPath: join(root, 'github-publication-copy.json'), connectorId: 'gh-copy',
    accountConfigurationWire: accountConfiguration(secondPublicationConnection)};
  if (secondSource) {
    await writeFile(secondProfile.siteProfilePath, JSON.stringify(secondSite));
    await writeFile(secondProfilePath, JSON.stringify(secondProfile));
  }
  const mixedProfilePath = join(root, 'duckdb-source-profile.json');
  let duckdb: DuckDB | undefined;
  if (mixedSource) {
    duckdb = createRequire(join(repository,
      'adapters/connectors/duckdb/node/package.json'))('@duckdb/node-api') as DuckDB;
    const database = join(root, 'mixed-source.duckdb');
    const instance = await duckdb.DuckDBInstance.create(database);
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
      await connection.run('INSERT INTO records VALUES (1, 100), (5, 500)');
    } finally { connection.closeSync(); instance.closeSync(); }
    const environment = JSON.parse(await readFile(join(repository,
      'adapters/host-node/fixtures/two-source/left.environment.json'), 'utf8'));
    // Publish Source facts under the SAME selected Host policy. The standalone
    // two-source checker fixture has its own policy and cannot replace it.
    const baseEnvironment = selectInstalledHostEnvironment(commonMoon,
      (await readFile(join(repository, 'spec/local-check-environment.json'), 'utf8')).trimEnd());
    environment.host_policy_profile = JSON.parse(baseEnvironment).host_policy_profile;
    delete environment.evidence_bundle_cid;
    environment.evidence_bundle_cid = contentCid(environment);
    const view = environment.source_views[0];
    await writeFile(mixedProfilePath, canonicalJson({
      version: 'actql-installed-duckdb-source/0.1', database,
      schema: 'main', table: 'records',
      acquisitionPlanning: {policy: 'priority',
        priority: ['nativeQuery', 'broadQuery']},
      sourceRef: environment.schema_snapshots[0].source_ref,
      queryAliases: [{name: 'mixed_records',
        sourceRef: environment.schema_snapshots[0].source_ref,
        sourceViewContractCid: view.contract_cid,
        schemaContractCid: view.output.schema.cid}],
      checkEnvironmentWire: canonicalJson(environment),
      accountConfigurationWire: canonicalJson({
        version: 'actql-execution-account-config/0.1',
        account_id: 'mixed-source', entries: [{entry_id: 'read-database',
          outcome: 'allow', principal: {all: true},
          connection: {any_of: ['local-database']},
          resource: {any_of: [database]}, operation: {any_of: ['read']},
          exclusions: []}]}),
    }));
  }
  const hostRoot = join(root, 'state');
  const sourceRoot = join(hostRoot, 'source');
  const adoptedProfile = (input: typeof profile, directory: string, sourceConnection: string,
    resource = adoptedReadResource) => ({...input,
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: 'github-source-account', entries: [{
        entry_id: 'read-original', outcome: 'allow', exclusions: [],
        principal: {any_of: [owner]}, connection: {any_of: [sourceConnection]},
        resource: {any_of: [resource]}, operation: {any_of: ['read']},
      }]}),
    siteProfilePath: join(directory, basename(input.siteProfilePath)),
    publicationPath: join(directory, basename(input.publicationPath)),
    limits: {maxResponseBytes: 4_000_000, maxTotalResponseBytes: 40_000_000, maxNodes: 400_000,
      maxDepth: 32, maxRows: 100, maxPages: 10, maxRequests: 10, perPage: 100, maxRequestBytes: 16_384,
      maxCursorBytes: 3_072, maxIdentityBytes: 4_000_000, maxTargetBytes: 2_048,
      maxValueNodes: 400_000, maxValueTextBytes: 4_000_000,
      maxRowsWireBytes: 4_000_000, maxRowsWireNodes: 400_000, maxRowsWireDepth: 32,
      maxDeclarationBytes: 1_048_576, maxDeclarationNodes: 131_072, maxSecretBytes: 128, maxCaBytes: 16_384}});
  const sourceEnvironment = async (input: typeof profile, base: string) => {
    const original = JSON.parse(await readFile(input.publicationPath, 'utf8')) as Publication;
    const {declared} = restoreGitHubDeclaration(commonMoon as HttpPublicationRuntime,
      githubPublicationCodec, input.connectorId, original.catalogCid);
    return rowSourceCheckEnvironment(base, declared).wire;
  };
  const adoptPublications = async (directory: string, inputs: readonly (typeof profile)[]) => {
    const path = join(directory, 'config.json');
    const config = JSON.parse(await readFile(path, 'utf8'));
    for (const input of inputs) {
      const name = basename(input.publicationPath);
      await copyFile(input.publicationPath, join(directory, name));
      config.native.local.installation_files.push(name);
    }
    config.native.local.installation_files.sort();
    await writeFile(path, canonicalJson(config));
  };
  const publish = async () => {
    const first = await publishInstalledSourceProfile(profilePath, {
      root: hostRoot, principalId: owner, moon: commonMoon, runtimeUrl,
      resolveSecret: secret}) as Publication;
    if (secondSource) await publishInstalledSourceProfile(secondProfilePath, {
      root: hostRoot, principalId: owner, moon: commonMoon, runtimeUrl,
      resolveSecret: secret});
    return first;
  };
  const adopt = async ({selectedSite = site, results = ['issues'], cancellation = false, observe, githubPair = false}: {
    selectedSite?: typeof site; results?: readonly string[]; cancellation?: boolean;
    observe?: InstalledRemoteHostOptions['authorization']['observe']; githubPair?: boolean;
  } = {}) => {
    const packageDirectory = fileURLToPath(new URL('.', import.meta.resolve('@actql/local-node')));
    const base = (await readFile(join(packageDirectory, 'spec/local-check-environment.json'), 'utf8')).trimEnd();
    const primary = await sourceEnvironment(profile, base);
    const environment = githubPair
      ? composeInstalledCheckEnvironment(commonMoon, base, primary, await sourceEnvironment(secondProfile, base))
      : primary;
    const account = await adoptHttpsSiteForTest({directory: hostRoot, profile: adoptedProfile(profile, sourceRoot, connection),
      site: selectedSite, environment, sourceInOperatorConfig: true,
      realization: 'row-source-acquired', sourceConnection: connection,
      resources: issueComments ? ['issues', 'issue_comments'] : ['issues'], results,
      siteFile: basename(sitePath), principal: owner, cancellation,
      prepareOperator: directory => adoptPublications(directory, githubPair ? [profile, secondProfile] : [profile]),
      ...(githubPair ? {
        additionalSources: [{profile: adoptedProfile(secondProfile, sourceRoot, secondConnection, 'issues'), site: secondSite,
        siteFile: basename(secondProfile.siteProfilePath), sourceConnection: secondConnection,
        resources: ['issues']}]} : {}),
    });
    return openSigned(account, observe);
  };
  const openSigned = (account: Uint8Array, observe?: InstalledRemoteHostOptions['authorization']['observe']) =>
    async (mode: AdoptedMode = 'https') => {
      if (mode === 'local') {
        const client = await connectNode({mode: 'local', owner: 'local', durability: 'durable',
          installation: {directory: hostRoot,
            ...(requestMemory === undefined ? {} : {requestMemory}),
            ...(observe === undefined ? {} : {authorization: {observe}}),
          }});
        const close = () => client.close();
        closers.push(close);
        return {client, close};
      }
      return openClient(await openInstalledRemoteHttpHost({directory: hostRoot,
        ...(requestMemory === undefined ? {} : {requestMemory}),
        authenticate, resolveSourceSecret: secret, authorization: {
          principal: owner, connection: 'cli', realization: 'row-source-acquired',
          currentAccount: principal => principal === owner ? account : undefined,
          observe,
        }}));
    };
  const adoptMixed = async (results: string[], {deny, observe}: {
    deny?: 'github' | 'duckdb'; observe?: InstalledRemoteHostOptions['authorization']['observe'];
  } = {}) => {
    const packageDirectory = fileURLToPath(new URL('.', import.meta.resolve('@actql/local-node')));
    const original = JSON.parse(await readFile(mixedProfilePath, 'utf8'));
    const {runtime, configurationDirectory} = await writeNativeDuckDbSources({
      directory: hostRoot,
      sources: [{database: original.database, schema: original.schema, table: original.table,
        sourceRef: original.sourceRef, acquisitionPlanning: original.acquisitionPlanning}],
      checkedEnvironment: JSON.parse(original.checkEnvironmentWire),
      configuredHttps: true, resultNames: results,
      sourceRead: deny === 'duckdb' ? 'deny' : 'allow',
    }, packageDirectory, join(repository, 'adapters/connectors/duckdb/node/package.json'));
    const read = async (name: string) => JSON.parse(await readFile(join(configurationDirectory, name), 'utf8'));
    const write = (name: string, value: object) => writeFile(join(configurationDirectory, name), canonicalJson(value));
    const residentEnvironment = await readFile(join(configurationDirectory, 'environment.json'), 'utf8');
    const baseEnvironment = (await readFile(join(packageDirectory, 'spec/local-check-environment.json'), 'utf8')).trimEnd();
    const siteEnvironment = await sourceEnvironment(profile, baseEnvironment);
    const environment = composeInstalledCheckEnvironment(commonMoon, baseEnvironment, residentEnvironment, siteEnvironment);
    const config = await read('config.json');
    config.native.check_environment.evidence_bundle_cid = JSON.parse(environment).evidence_bundle_cid;
    config.native.local.principal = owner;
    const siteFile = basename(sitePath);
    config.native.local.installation_files.push(siteFile);
    config.native.local.installation_files.sort();
    assert.equal(config.native.local.installation_files.length, 8);
    config.native.source = {kind: 'https_site',
      profile_wire: JSON.stringify(adoptedProfile(profile, configurationDirectory, connection)), site_file: siteFile};
    const retained = await read('read-installation.json');
    retained.native.result_read.principal = owner;
    const account = await read('account.json');
    const gitHubRead = {...residentSourceFixturePermission('github-issues-read', 'issues', 'read'),
      outcome: deny === 'github' ? 'deny' : 'allow',
      connection: {any_of: [connection]}};
    account.entries = [...account.entries.map((entry: typeof gitHubRead) => entry.entry_id !== 'write-source'
      ? entry : {...entry, resource: {any_of: ['row-source-acquired']}}), gitHubRead]
      .map(entry => ({...entry, principal: {any_of: [owner]}}))
      .toSorted((left, right) => left.entry_id.localeCompare(right.entry_id));
    await Promise.all([
      write('config.json', config), write(siteFile, site), write('account.json', account),
      write('read-installation.json', retained),
      writeFile(join(configurationDirectory, 'environment.json'), environment),
    ]);
    await adoptPublications(configurationDirectory, [profile]);
    await adoptNativeLocalForTest({directory: hostRoot, configurationDirectory, runtime});
    return openSigned(await readFile(join(configurationDirectory, 'account.json')), observe);
  };
  const openAdopted = async (mode?: AdoptedMode) => {
    const open = await adopt();
    return open(mode);
  };
  const openClient = async <Host extends TestHost>(host: Host) => {
    const server = createServer({key: tlsKey, cert: tlsCertificate},
      host.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    const close = githubSourceFixtureClose(server, host);
    closers.push(close);
    const client = await connect({mode: 'remote',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'owner-token', durability: 'durable'});
    closers.push(() => client.close());
    return {client, close, host};
  };
  return {api, state, root, site, profile, publish, adopt, adoptMixed, openAdopted, duckdb,
    connection, adoptedPublicationPath: join(sourceRoot, basename(profile.publicationPath))};
}

const listings = (api: Api) => issueReads(api);

function testAdopted(name: string, run: (t: TestContext, mode: AdoptedMode) => Promise<void>) {
  for (const mode of adoptedModes) test(`${name} (${mode})`, t => run(t, mode));
}

for (const withComment of [false, true]) {
  test(`GitHub comment Source reads nine issues with ${withComment ? 'one comment in three requests' : 'no comments in two requests'}`, async t => {
    const setup = await installation(t, {issueComments: true, adoptedReadResource: 'issue_comments'});
    const repository = setup.state.repositories.get('R_hello');
    assert.ok(repository);
    repository.issues = Array.from({length: 9}, (_, index) => ({number: index + 1,
      ...(withComment && index === 4 && {commentRows: [{id: '9007199254740993', nodeId: 'IC_original',
        author: null, body: 'One original comment', createdAt: '2026-10-01T00:00:00Z',
        updatedAt: '2026-10-02T00:00:00Z'}]})}));
    setup.state.pageSize = 100;
    await setup.publish();
    const {client, close} = await setup.openAdopted();
    const before = setup.api.seen().length;
    const fields = ['id', 'subject_number', 'body'];
    const source = JSON.stringify({version: 'actql/0.1', id: 'github-issue-comments',
      stages: [{id: 'acquire', inputs: {remote: {connector: 'gh-hello', resource: 'issue_comments'}},
        steps: [{select: fields, as: 'comments'}],
        results: {r: {from: 'comments', fields}}}],
      results: {issues: {from: {stage: 'acquire', result: 'r'}}}});
    const submissionRef = client.newSubmission({nonce: 'github-comment-subjects'});
    const run = await client.startSource(source, {format: 'json', submissionRef});
    const state = await run.wait();
    const requests = setup.api.seen().slice(before);
    assert.equal(state.status, 'succeeded', `${state.status} after ${requests.length} provider requests: ${JSON.stringify(state)}`);
    const expectedRows = withComment ? [
      {id: '9007199254740993', subject_number: '5', body: 'One original comment'},
    ] : [];
    assert.deepEqual(await run.result('issues').all(), expectedRows);
    assert.deepEqual(requests.map(entry => {
      const {query, variables} = JSON.parse(entry.body);
      if (query.startsWith('query ActqlCommentSubjects(')) {
        return [query.includes('pullRequests(first:') ? 'pullRequests' : 'issues', variables.id];
      }
      assert.match(query, /^query ActqlIssueComments\(/u);
      return ['comments', variables.id];
    }), withComment ? [['issues', 'R_hello'], ['comments', 'I_5'], ['pullRequests', 'R_hello']]
      : [['issues', 'R_hello'], ['pullRequests', 'R_hello']]);

    assert.equal(before, 1);
    assert.equal(state.result_available, true);
    assert.equal(state.control?.physical_stop, 'confirmed');
    await client.close();
    await close();

    const configuration = join(setup.root, 'state', 'source');
    const submission = 'sdk-submission.json';
    const reference = 'sdk-run.json';
    await Promise.all([
      writeFile(join(configuration, submission), JSON.stringify(submissionRef), {flag: 'wx'}),
      writeFile(join(configuration, reference), JSON.stringify(run.ref), {flag: 'wx'}),
    ]);
    const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(cli);
    const runtime = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')));
    const env = {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
    const invoke = promisify(execFile);
    const native = async (...args: string[]) => (await invoke(cli, ['--mode', 'local',
      '--config-root', configuration, '--config-file', 'config.json', ...args],
    {cwd: configuration, env, timeout: 30_000, encoding: 'utf8'})).stdout;
    const lookup = JSON.parse(await native('lookup-submission', '--submission-ref-file', submission));
    assert.equal(lookup.phase, 'ready');
    assert.deepEqual(lookup.ref, run.ref);
    const input = ['--ref-file', reference, '--submission-ref-file', submission];
    const cold = JSON.parse(await native('status', ...input, '--json'));
    assert.deepEqual(cold.ref, run.ref);
    assert.equal(cold.state.run_id, state.run_id);
    assert.equal(cold.state.status, 'succeeded');
    assert.equal(cold.state.control?.physical_stop, 'confirmed');
    const delivered = await native('read', ...input, '--result-name', 'issues', '--attempt-id', 'github-sdk-cold-read',
      '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
    const rows = delivered === '' ? [] : delivered.trimEnd().split('\n').map(line => JSON.parse(line));
    assert.deepEqual(rows, expectedRows);
    const coldSends = setup.api.seen().length - before - requests.length;
    assert.equal(coldSends, 0);
    t.diagnostic(JSON.stringify({runId: state.run_id, physicalStop: cold.state.control.physical_stop,
      sends: requests.length, coldSends}));
  });
}

async function startUnevenIssueRead(t: TestContext, executionBytes: number) {
  const setup = await installation(t, {
    requestMemory: {retainedBytes: 100_000_000, executionBytes},
  });
  const published = await setup.publish();
  const sizes = [32768, 2048, 4096] as const;
  setup.state.answer = ({after}) => {
    const index = after === null ? 0 :
      Number(Buffer.from(after, 'base64').toString('utf8').split(':')[1]) + 1;
    assert.ok(index >= 0 && index < sizes.length);
    const response = {data: {node: {__typename: 'Repository',
      id: published.repository.node_id, databaseId: published.repository.id, nameWithOwner: 'octocat/hello',
      issues: {nodes: [graphqlIssue({number: index + 1})], pageInfo: {
        hasNextPage: index + 1 < sizes.length, endCursor: Buffer.from('capacity:' + index).toString('base64')}}}},
      extensions: {padding: ''}};
    const expectedBytes = sizes[index];
    response.extensions.padding = 'x'.repeat(expectedBytes - Buffer.byteLength(JSON.stringify(response)));
    const body = JSON.stringify(response);
    assert.equal(Buffer.byteLength(body), expectedBytes);
    return {body};
  };
  const {client} = await setup.openAdopted();
  const submissionRef = client.newSubmission({nonce: 'github-uneven-budget-' + executionBytes});
  const run = await client.startSource(program, {format: 'json', submissionRef});
  return {run, client, setup, submissionRef};
}

test('uneven GitHub pages fit a finite installed execution reservation', async t => {
  const {run, setup} = await startUnevenIssueRead(t, 240_000_000);
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const rows = await run.result('issues').all();
  assert.deepEqual(rows.map(row => row.number), ['1', '2', '3']);
  assert.equal(listings(setup.api).length, 3);
  assert.equal(state.terminal_error, undefined);
});

test('uneven GitHub pages stop at a refused execution reservation without another request', async t => {
  const {run, setup, client, submissionRef} = await startUnevenIssueRead(t, 210_000_000);
  const state = await run.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  assert.equal(state.result_availability.issues.state, 'unavailable');
  assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
  assert.equal(state.control?.physical_stop, 'confirmed');
  await assert.rejects(run.result('issues').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  assert.equal(listings(setup.api).length, 1);
  const requests = setup.api.seen().length;
  const attaching = await client.startSource(program, {format: 'json', submissionRef});
  assert.deepEqual(attaching.ref, run.ref);
  assert.equal(setup.api.seen().length, requests);
});

const carrierSnapshots = async (root: string) => {
  try {return await readdir(join(root, 'state', 'carrier-snapshots'));}
  catch (error) {
    // A failure before the first retained output creates no directory. Other
    // filesystem failures remain failures; an absent directory is not a stop ACK.
    if ((error as NodeJS.ErrnoException).code === 'ENOENT') return [];
    throw error;
  }
};
function assertRunResourcesReleased(usage: Readonly<Record<string, string>>) {
  for (const key of ['reservedTransferBytes', 'heldBytes',
    'reservedRetentionBytes', 'reservedExecutionBytes',
    'uncertainTransferBytes']) assert.equal(usage[key], '0', key);
}
function captureDispatchCleanup() {
  type Observe = NonNullable<InstalledRemoteHostOptions['authorization']['observe']>;
  const cleanups: Parameters<Observe>[1][] = [];
  const observe: Observe = (event, detail) => {
    if (event === 'dispatch_cleanup_completed') cleanups.push(detail);
  };
  return {observe, assertSettled(refs: readonly RunReference[]) {
    assert.deepEqual(cleanups.map(detail => detail.ref), refs);
    for (const {resourceUsage} of cleanups) {
      assert.ok(resourceUsage);
      assertRunResourcesReleased(resourceUsage);
    }
  }};
}
// Every provider request is the GraphQL endpoint: no name-addressed REST.
const onlyGraphql = (api: Api) => api.seen().every(entry =>
  entry.method === 'POST' && entry.pathname === '/graphql');

testAdopted('GitHub Issues refuses an unpublished repository binding before provider I/O',
  async (t, mode) => {
    const setup = await installation(t);
    await setup.publish();
    const open = await setup.adopt();
    await (await open(mode)).close();
    const requests = setup.api.seen().length;
    const journal = join(setup.root, 'state', 'state', 'client.sqlite3');
    const originalJournal = await stat(journal);
    const assertUnstarted = async () => {
      assert.equal(setup.api.seen().length, requests);
      const currentJournal = await stat(journal);
      assert.deepEqual([currentJournal.dev, currentJournal.ino], [originalJournal.dev, originalJournal.ino]);
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        assert.equal(database.prepare(`SELECT COUNT(*) AS count FROM actql_records
          WHERE namespace IN ('client_submitted_intents', 'client_runs', 'public_index')`).get()?.count, 0);
      } finally {
        database.close();
      }
    };
    await assertUnstarted();

    const publication = setup.adoptedPublicationPath;
    const retained = publication + '.retained';
    await rename(publication, retained);
    try {
      await assert.rejects(open(mode), {code: 'LocalHostOpeningUnavailable'});
      await assertUnstarted();
    } finally {
      await rename(retained, publication);
    }
    await (await open(mode)).close();
    await assertUnstarted();
  });

testAdopted('public Client reads published GitHub Issues to a Named Result', async (t, mode) => {
  const setup = await installation(t);
  const published = await setup.publish();
  // The publication stores the node ID in the form the reads compare.
  assert.deepEqual(published.repository, {id: repositoryId,
    node_id: 'R_hello'});
  assert.equal(setup.api.seen().length, 1);
  const open = await setup.adopt();
  const {client, close} = await open(mode);
  // The Host start restored the publication without provider I/O.
  assert.equal(setup.api.seen().length, 1);
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-read-1'})});
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const rows = await execution.result('issues').all();
  // A's open Issues; the declared int64 retains its decimal-String value wire.
  assert.deepEqual(rows.map(row => [row.number, row.title, row.author])
    .sort((a, b) => (a[0] as number) - (b[0] as number)),
  [['1', 'Issue 1', 'octocat'], ['4', 'Issue 4', 'octocat'],
    ['5', 'Issue 5', 'octocat']]);
  // Two pages of A (page size 2 of 4 Issues), each by A's node ID.
  const reads = listings(setup.api);
  assert.deepEqual(reads.map(request => request.variables.id),
    ['R_hello', 'R_hello']);
  assert.equal(reads[0].variables.after, null);
  assert.equal(typeof reads[1].variables.after, 'string');
  assert.ok(onlyGraphql(setup.api));
  for (const entry of setup.api.seen()) {
    assert.equal(entry.headers['x-github-api-version'], '2026-03-10');
    assert.equal(entry.authorized, true);
  }
  const requests = setup.api.seen().length;
  await client.close();
  await close();
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  const saved = await reopened.client.attach(execution.ref);
  assert.deepEqual(saved.ref, execution.ref);
  assert.deepEqual(await saved.result('issues').all(), rows);
  assert.equal(setup.api.seen().length, requests);
});

async function verifyGitHubPeerCancellation(t: TestContext, mode: AdoptedMode, secondSource: boolean) {
  const held = Promise.withResolvers<void>();
  const release = Promise.withResolvers<void>();
  const started = Promise.withResolvers<RunReference>();
  const cleaned: RunReference[] = [];
  const requestsBeforeStop = secondSource ? 2 : 1;
  let pages = 0;
  const setup = await installation(t, {secondSource, async beforeIssueReply() {
    if (++pages === requestsBeforeStop) {
      held.resolve();
      await release.promise;
    }
  }});
  await setup.publish();
  const results = secondSource ? ['joined', 'consumed_a', 'consumed_b'] : ['issues'];
  const authored = secondSource ? JSON.stringify(twoRowSourceProgram()) : program;
  const nonce = secondSource ? 'github-two-source-cancel' : 'github-peer-stop';
  const open = await setup.adopt({cancellation: true, githubPair: secondSource,
    results, observe(name, {ref}) {
    if (name === 'physical_start_reserved') started.resolve(ref);
    if (name === 'dispatch_cleanup_completed') cleaned.push(ref);
  }});
  const original = await open(mode);
  const peer = await open('https');
  const signal = AbortSignal.timeout(15_000);
  const submissionRef = original.client.newSubmission({nonce});
  const submission = original.client.startSource(authored, {format: 'json', signal, submissionRef});
  void submission.catch(() => {});
  try {
    const [ref] = await Promise.race([
      Promise.all([started.promise, held.promise]),
      delay(10_000, undefined, {signal, ref: false}).then(() => assert.fail('GitHub Source did not reach the peer')),
    ]);
    const run = await peer.client.attach(ref, {signal});
    const before = await run.status({signal});
    assert.equal(before.status, 'running');
    assert.equal(before.control?.physical_stop, 'unknown');
    assert(before.control);

    const cancelRef = {...ref, cancelId: 'github-peer-stop', expectedRevision: before.control.revision};
    const accepted = await run.cancel({...cancelRef, attemptId: 'github-peer-stop', signal});
    assert.equal(accepted.kind, 'accepted');
    assert(accepted.cancellation);
    const found = {kind: 'found', cancellation: accepted.cancellation};
    assert.deepEqual(await run.lookupCancellation(cancelRef, {signal}), found);
    const pending = await run.status({signal});
    assert.equal(pending.status, 'running');
    assert.deepEqual(pending.control, {revision: accepted.cancellation.revision,
      cancellation_requested: true, physical_stop: 'unknown'});
    assert.equal(pending.result_available, false);
    assert.deepEqual(listings(setup.api).map(read => read.variables.id),
      Array.from({length: requestsBeforeStop}, () => 'R_hello'));
    assert.deepEqual(cleaned, []);

    release.resolve();
    assert.deepEqual((await submission).ref, ref);
    const stopped = await run.wait({signal});
    assert.equal(stopped.status, 'cancelled');
    assert.deepEqual(stopped.control, {revision: accepted.cancellation.revision + 1,
      cancellation_requested: true, physical_stop: 'confirmed'});
    assert.equal(stopped.result_available, false);
    assert.deepEqual(cleaned, [ref]);
    assert.deepEqual(await run.lookupCancellation(cancelRef, {signal}), found);
    if (secondSource) {
      for (const name of results) {
        assert.equal(stopped.result_availability[name].state, 'unavailable');
        await assert.rejects(run.result(name).all(), {code: 'ResultUnavailable', rowsYielded: 0});
      }
      assert.deepEqual(await carrierSnapshots(setup.root), []);
    }
    await original.close();
    await peer.close();

    const reopened = await open(secondSource && mode === 'https' ? 'local' : 'https');
    const cold = await reopened.client.attach(ref, {signal});
    assert.deepEqual(await cold.lookupCancellation(cancelRef, {signal}), found);
    assert.deepEqual(await cold.status({signal}), stopped);
    if (secondSource) {
      for (const name of results) {
        await assert.rejects(cold.result(name).all(), {code: 'ResultUnavailable', rowsYielded: 0});
      }
      assert.deepEqual((await reopened.client.startSource(authored, {format: 'json',
        signal, submissionRef})).ref, ref);
    }
    assert.equal(listings(setup.api).length, requestsBeforeStop);
  } finally {
    release.resolve();
    await Promise.allSettled([submission]);
  }
}

test('GitHub Source confirms a peer cancellation only after the original Work closes', t =>
  verifyGitHubPeerCancellation(t, 'https', false));

// The Common test “a first Query Source cancellation prevents the second
// physical acquisition” pauses after the first capture and checks its held
// bytes and exact retirement. “Local same-stage full join cancels without
// reclaiming its branches” covers the later stop after charged Compute work.
testAdopted('two-source cancellation retains the first row capture until stop and cleanup',
  (t, mode) => verifyGitHubPeerCancellation(t, mode, true));

function githubAuditProgram() {
  const document = JSON.parse(program);
  document.id = 'github-retained-two-consumers';
  document.stages.push({id: 'audit',
    inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
    steps: [{select: ['number', 'title'], as: 'out'}],
    results: {r: {from: 'out', fields: ['number', 'title']}}});
  document.results.audit = {from: {stage: 'audit', result: 'r'}};
  return JSON.stringify(document);
}

testAdopted('installed row source retains public output across Host reopen',
  async (t, mode) => {
    const setup = await installation(t);
    await setup.publish();
    const document = githubAuditProgram();
    const open = await setup.adopt({results: ['issues', 'audit']});
    const {client, close} = await open(mode);
    const submissionRef = client.newSubmission({nonce: 'github-retained-read'});
    const run = await client.startSource(document, {format: 'json', submissionRef});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const expected = [{number: '1', title: 'Issue 1', author: 'octocat'},
      {number: '4', title: 'Issue 4', author: 'octocat'},
      {number: '5', title: 'Issue 5', author: 'octocat'}];
    assert.deepEqual(await run.result('issues').all(), expected);
    const audit = expected.map(({number, title}) => ({number, title}));
    assert.deepEqual(await run.result('audit').all(), audit);
    const reads = listings(setup.api).length;
    assert.equal(reads, 2);
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const resent = await client.startSource(document, {format: 'json', submissionRef});
    assert.deepEqual(resent.ref, run.ref);
    assert.equal(listings(setup.api).length, reads);
    await client.close();
    await close();
    const resumed = await open(mode === 'https' ? 'local' : 'https');
    const attached = await resumed.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    assert.deepEqual(await attached.result('issues').all(), expected);
    assert.deepEqual(await attached.result('audit').all(), audit);
    assert.equal(listings(setup.api).length, reads);
  });

// GitHub's numeric identities are int64, not Number measurements or clocks.
// These authored fixture titles independently contain decimal Number data.
const issueTitleNumber = (field: string) => ({cast: {value: {substring: {
  value: {field}, start: {literal: 7}}}, target: {type: 'number'}}});

testAdopted('retained acquired rows feed numeric group slots and two consumers',
  async (t, mode) => {
    const setup = await installation(t);
    const repository = setup.state.repositories.get('R_hello')!;
    repository.issues = repository.issues.map((issue, index) => index === 2
      ? {...issue, author: {login: 'zed'}} : issue);
    await setup.publish();
    const document = JSON.parse(program);
    document.id = 'github-retained-group';
    document.stages[1].steps = [
      {from: 'x', derive: {metric: issueTitleNumber('title')}, as: 'numeric'},
      {from: 'numeric', group: {by: ['author'], aggregates: {
        n: {fn: 'count'}, total: {fn: 'sum', field: 'metric'},
        mean: {fn: 'avg', field: 'metric'}}}, as: 'grouped'},
      {from: 'grouped', filter: 'n > 0', as: 'nonempty'},
      {from: 'nonempty', sort: [{author: 'asc'}], as: 'out'},
    ];
    document.stages[1].results.r.fields = ['author', 'n', 'total', 'mean'];
    document.stages.push({id: 'consumer_a',
      inputs: {x: {result: {stage: 'compute', result: 'r'}}},
      steps: [{select: ['author'], as: 'out'}],
      results: {r: {from: 'out', fields: ['author']}}},
    {id: 'consumer_b',
      inputs: {x: {result: {stage: 'compute', result: 'r'}}},
      steps: [{select: ['n', 'total', 'mean'], as: 'out'}],
      results: {r: {from: 'out', fields: ['n', 'total', 'mean']}}});
    document.results = {
      grouped: {from: {stage: 'compute', result: 'r'}},
      consumed_a: {from: {stage: 'consumer_a', result: 'r'}},
      consumed_b: {from: {stage: 'consumer_b', result: 'r'}},
    };
    const open = await setup.adopt({results: ['grouped', 'consumed_a', 'consumed_b']});
    const {client, close} = await open(mode);
    const run = await client.startSource(JSON.stringify(document), {format: 'json',
      submissionRef: client.newSubmission({nonce: 'github-retained-group'})});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.deepEqual(await run.result('grouped').all(), [
      {author: 'octocat', n: 2, total: 6, mean: 3},
      {author: 'zed', n: 1, total: 4, mean: 4},
    ]);
    assert.deepEqual(await run.result('consumed_a').all(), [
      {author: 'octocat'}, {author: 'zed'},
    ]);
    assert.deepEqual(await run.result('consumed_b').all(), [
      {n: 2, total: 6, mean: 3}, {n: 1, total: 4, mean: 4},
    ]);
    const empty = structuredClone(document);
    empty.id = 'github-retained-empty-numeric-group';
    empty.stages[1].steps = [
      {from: 'x', filter: 'number < 0', as: 'empty'},
      {from: 'empty', derive: {metric: issueTitleNumber('title')}, as: 'numeric'},
      {from: 'numeric', group: {by: [], aggregates: {
        n: {fn: 'count'}, total: {fn: 'sum', field: 'metric'},
        mean: {fn: 'avg', field: 'metric'}}}, as: 'out'},
    ];
    empty.stages[1].results.r.fields = ['n', 'total', 'mean'];
    empty.stages[2].steps = [{select: ['n'], as: 'out'}];
    empty.stages[2].results.r.fields = ['n'];
    empty.stages[3].steps = [{select: ['total', 'mean'], as: 'out'}];
    empty.stages[3].results.r.fields = ['total', 'mean'];
    const emptyRun = await client.startSource(JSON.stringify(empty), {format: 'json',
      submissionRef: client.newSubmission({nonce: 'github-retained-empty-numeric-group'})});
    const emptyState = await emptyRun.wait();
    assert.equal(emptyState.status, 'succeeded', JSON.stringify(emptyState));
    assert.deepEqual(await emptyRun.result('grouped').all(),
      [{n: 0, total: null, mean: null}]);
    assert.deepEqual(await emptyRun.result('consumed_a').all(), [{n: 0}]);
    assert.deepEqual(await emptyRun.result('consumed_b').all(),
      [{total: null, mean: null}]);
    const reads = listings(setup.api).length;
    await close();
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const reopened = await open(mode === 'https' ? 'local' : 'https');
    const attached = await reopened.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    assert.deepEqual(await attached.result('grouped').all(), [
      {author: 'octocat', n: 2, total: 6, mean: 3},
      {author: 'zed', n: 1, total: 4, mean: 4},
    ]);
    const emptyAttached = await reopened.client.attach(emptyRun.ref);
    assert.deepEqual(emptyAttached.ref, emptyRun.ref);
    assert.deepEqual(await emptyAttached.result('grouped').all(),
      [{n: 0, total: null, mean: null}]);
    assert.equal(listings(setup.api).length, reads);
  });

testAdopted('retained GitHub rows keep Event times through a fixed window', async (t, mode) => {
  const setup = await installation(t);
  await setup.publish();
  const document = JSON.parse(program);
  document.id = 'github-retained-fixed-events';
  document.stages[1] = {id: 'events',
    inputs: {rows: {result: {stage: 'acquire', result: 'r'}}},
    steps: [
      {from: 'rows', derive: {clock_ms: issueTitleNumber('title')}, as: 'clocked'},
      {from: 'clocked', to_events: {id: 'number', time: 'clock_ms'}, as: 'source'},
      {from: 'source', window_events: {kind: 'fixed', size: 2},
        as: 'windowed'},
      {from: 'windowed', events: true, as: 'bridged'},
      {from: 'bridged', select: ['number', 'title', 'author',
        'window_start_ms', 'window_end_ms'], as: 'out'},
    ], results: {r: {from: 'out', fields: ['number', 'title', 'author',
      'window_start_ms', 'window_end_ms']}}};
  document.stages.push({id: 'consumer',
    inputs: {x: {result: {stage: 'events', result: 'r'}}},
    steps: [{select: ['number', 'window_start_ms'], as: 'out'}],
    results: {r: {from: 'out', fields: ['number', 'window_start_ms']}}});
  document.results = {windowed: {from: {stage: 'events', result: 'r'}},
    consumed: {from: {stage: 'consumer', result: 'r'}}};
  const open = await setup.adopt({results: ['windowed', 'consumed']});
  const {client, close} = await open(mode);
  const run = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-retained-fixed-events'})});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const expected = [
    {number: '1', title: 'Issue 1', author: 'octocat',
      window_start_ms: 0, window_end_ms: 2},
    {number: '4', title: 'Issue 4', author: 'octocat',
      window_start_ms: 4, window_end_ms: 6},
    {number: '5', title: 'Issue 5', author: 'octocat',
      window_start_ms: 4, window_end_ms: 6},
  ];
  assert.deepEqual(await run.result('windowed').all(), expected);
  assert.deepEqual(await run.result('consumed').all(), [
    {number: '1', window_start_ms: 0},
    {number: '4', window_start_ms: 4},
    {number: '5', window_start_ms: 4},
  ]);
  const reads = listings(setup.api).length;
  assert.equal(reads, 2);
  await client.close();
  await close();
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  const attached = await reopened.client.attach(run.ref);
  assert.deepEqual(await attached.result('windowed').all(), expected);
  assert.equal(listings(setup.api).length, reads);
});

test('retained row source admits its exact row ceiling and refuses one more',
  async t => {
    const setup = await installation(t);
    const repository = setup.state.repositories.get('R_hello')!;
    repository.issues = Array.from({length: 100}, (_, index) =>
      ({number: index + 1}));
    setup.state.pageSize = 100;
    await setup.publish();
    const open = await setup.adopt();
    const {client, close} = await open();
    const exact = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'github-retained-exact-row-ceiling'})});
    const exactState = await exact.wait();
    assert.equal(exactState.status, 'succeeded', JSON.stringify(exactState));
    const expected = Array.from({length: 100}, (_, index) => ({number: String(index + 1),
      title: `Issue ${index + 1}`, author: 'octocat'}));
    assert.deepEqual(await exact.result('issues').all(), expected);
    const beforeExtra = listings(setup.api).length;
    assert.equal(beforeExtra, 1);
    repository.issues.push({number: 101});
    const submissionRef = client.newSubmission({nonce: 'github-retained-one-over-row-ceiling'});
    const excess = await client.startSource(program, {format: 'json',
      submissionRef});
    const excessState = await excess.wait();
    assert.equal(excessState.status, 'failed', JSON.stringify(excessState));
    assert.equal(excessState.terminal_error?.code, 'ACTQL_E_SOURCE_ROW_LIMIT');
    assert.equal(excessState.control?.physical_stop, 'confirmed');
    assert.equal(excessState.result_available, false);
    assert.equal(excessState.result_availability.issues.state, 'unavailable');
    await assert.rejects(excess.result('issues').all(),
      {code: 'ResultUnavailable', rowsYielded: 0});
    // Both submissions request the first page. Seeing a continuation at
    // the row ceiling rejects the excess Run before another physical request.
    assert.deepEqual(listings(setup.api).map(({variables}) =>
      ({first: variables.first, after: variables.after ?? null})),
    [{first: 100, after: null}, {first: 100, after: null}]);
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const requests = setup.api.seen().length;
    const resent = await client.startSource(program, {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, excess.ref);
    assert.equal(setup.api.seen().length, requests);
    await client.close();
    await close();
    const reopened = await open();
    const cold = await reopened.client.startSource(program, {format: 'json',
      submissionRef});
    assert.deepEqual(cold.ref, excess.ref);
    const coldState = await cold.status();
    assert.equal(coldState.status, 'failed');
    assert.deepEqual(coldState.terminal_error, excessState.terminal_error);
    assert.equal(coldState.control?.physical_stop, 'confirmed');
    assert.equal(coldState.result_available, false);
    assert.equal(coldState.result_availability.issues.state, 'unavailable');
    assert.deepEqual(await (await reopened.client.attach(exact.ref)).result('issues').all(), expected);
    assert.equal(setup.api.seen().length, requests);
  });

const twoRowSourceProgram = (): Program =>
  ({version: 'actql/0.1', id: 'github-two-source-join',
      stages: [
        {id: 'left', inputs: {remote: {connector: 'gh-hello', resource: 'issues'}},
          steps: [{filter: "state = 'open'", as: 'open'},
            {select: ['number', 'title'], as: 'rows'}],
          results: {r: {from: 'rows', fields: ['number', 'title']}}},
        {id: 'right', inputs: {remote: {connector: 'gh-copy', resource: 'issues'}},
          steps: [{filter: "state = 'open'", as: 'open'},
            {select: ['number', 'title'], as: 'rows'}],
          results: {r: {from: 'rows', fields: ['number', 'title']}}},
        {id: 'join', inputs: {
          l: {result: {stage: 'left', result: 'r'}},
          r: {result: {stage: 'right', result: 'r'}}},
        steps: [{from: 'l', join: {with: 'r', kind: 'inner',
          on: [{left: 'number', right: 'number'}], max_output_rows: 100,
          select: {number: 'left.number', left_title: 'left.title',
            right_title: 'right.title'}}},
        {sort: [{number: 'asc'}], as: 'ordered'}],
        results: {r: {from: 'ordered', fields: ['number', 'left_title',
          'right_title']}}},
        {id: 'consumer_a', inputs: {x: {result: {stage: 'join', result: 'r'}}},
          steps: [{select: ['number', 'left_title'], as: 'rows'}],
          results: {r: {from: 'rows', fields: ['number', 'left_title']}}},
        {id: 'consumer_b', inputs: {x: {result: {stage: 'join', result: 'r'}}},
          steps: [{select: ['number', 'right_title'], as: 'rows'}],
          results: {r: {from: 'rows', fields: ['number', 'right_title']}}}],
      results: {joined: {from: {stage: 'join', result: 'r'}},
        consumed_a: {from: {stage: 'consumer_a', result: 'r'}},
        consumed_b: {from: {stage: 'consumer_b', result: 'r'}}}});

const twoSourceEventsWindowProgram = () => {
  const document = twoRowSourceProgram();
  document.id = 'github-two-source-events-window';
  document.stages.length = 3;
  document.stages.push({id: 'events',
    inputs: {rows: {result: {stage: 'join', result: 'r'}}},
    steps: [
      {from: 'rows', derive: {clock_ms: issueTitleNumber('left_title')}, as: 'clocked'},
      {from: 'clocked', to_events: {id: 'number', time: 'clock_ms'}, as: 'source'},
      {from: 'source', window_events: {kind: 'fixed', size: 2},
        as: 'windowed'},
      {from: 'windowed', events: true, as: 'bridged'},
      {from: 'bridged', filter: 'number > 0', as: 'out'},
      {from: 'out', select: ['number', 'left_title', 'right_title',
        'window_start_ms', 'window_end_ms'], as: 'projected'},
    ], results: {r: {from: 'projected', fields: ['number', 'left_title',
      'right_title', 'window_start_ms', 'window_end_ms']}}},
  {id: 'consumer', inputs: {x: {result: {stage: 'events', result: 'r'}}},
    steps: [{select: ['number', 'window_start_ms'], as: 'out'}],
    results: {r: {from: 'out', fields: ['number', 'window_start_ms']}}});
  document.results = {windowed: {from: {stage: 'events', result: 'r'}},
    consumed: {from: {stage: 'consumer', result: 'r'}}};
  return document;
};

const useDuckDBAsSecondSource = (document: Program) => {
  // The declared DuckDB fixture key is DOUBLE. Preserve the original GitHub
  // int64 identity and author a separate Number key from its fixture title.
  document.stages[1].inputs.remote = {connector: 'crm/main', resource: 'r'};
  document.stages[1].steps = [
    {filter: 'id >= 0', as: 'open'},
    {select: ['id', 'amount'], as: 'rows'},
  ];
  document.stages[1].results.r.fields = ['id', 'amount'];
  const joinStep = document.stages[2].steps[0];
  joinStep.from = 'left_numeric';
  joinStep.join!.on = [{left: 'join_number', right: 'id'}];
  joinStep.join!.select = {
    number: 'left.number', left_title: 'left.title',
    amount: 'right.amount',
  };
  document.stages[2].steps.unshift({from: 'l',
    derive: {join_number: issueTitleNumber('title')}, as: 'left_numeric'});
  document.stages[2].results.r.fields = ['number', 'left_title', 'amount'];
  if (document.stages[3]?.id === 'events') {
    for (const step of document.stages[3].steps) {
      if (Array.isArray(step.select)) {
        step.select = step.select.map(field => field === 'right_title' ? 'amount' : field);
      }
    }
  }
  return document;
};

function githubJoinedResults() {
  const joined = [
    {number: '1', left_title: 'Issue 1', right_title: 'Copy 1'},
    {number: '5', left_title: 'Issue 5', right_title: 'Copy 5'},
  ];
  const consumedA = joined.map(({number, left_title}) =>
    ({number, left_title}));
  const consumedB = joined.map(({number, right_title}) =>
    ({number, right_title}));
  return {joined, consumedA, consumedB};
}

testAdopted('adopted GitHub Sites retain the original joined Named Results', async (t, mode) => {
  const setup = await installation(t, {secondSource: true});
  await setup.publish();
  const beforeOpen = setup.api.seen().length;
  const events: string[] = [];
  const cleanups = captureDispatchCleanup();
  const open = await setup.adopt({githubPair: true, results: ['joined', 'consumed_a', 'consumed_b'],
    observe(event, detail, connection) {
      events.push(event);
      cleanups.observe(event, detail, connection);
    }});
  const {client, close} = await open(mode);
  assert.equal(setup.api.seen().length, beforeOpen);
  const document = JSON.stringify(twoRowSourceProgram());
  const submissionRef = client.newSubmission({nonce: 'github-adopted-two-source-join'});
  const run = await client.startSource(document, {format: 'json', submissionRef});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const {joined, consumedA, consumedB} = githubJoinedResults();
  assert.deepEqual(await run.result('joined').all(), joined);
  assert.deepEqual(await run.result('consumed_a').all(), consumedA);
  assert.deepEqual(await run.result('consumed_b').all(), consumedB);
  assert.deepEqual(listings(setup.api).map(request => request.variables.id), ['R_hello', 'R_hello', 'R_copy']);
  assert.deepEqual(await carrierSnapshots(setup.root), []);
  const resent = await client.startSource(document, {format: 'json', submissionRef});
  assert.deepEqual(resent.ref, run.ref);
  assert.equal(listings(setup.api).length, 3);
  await client.close();
  await close();
  assert.deepEqual(events, ['physical_start_reserved', 'dispatch_cleanup_completed']);

  for (const readMode of [mode, mode === 'https' ? 'local' : 'https'] as const) {
    const reopened = await open(readMode);
    const attached = await reopened.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    assert.deepEqual(await attached.result('joined').all(), joined);
    assert.deepEqual(await attached.result('consumed_a').all(), consumedA);
    assert.deepEqual(await attached.result('consumed_b').all(), consumedB);
    await reopened.client.close();
    await reopened.close();
  }
  assert.equal(listings(setup.api).length, 3);
  assert.equal(setup.api.seen().length, beforeOpen + 3);
  assert.deepEqual(events, ['physical_start_reserved', 'dispatch_cleanup_completed']);
  cleanups.assertSettled([run.ref]);
});

testAdopted('retained two-source Join feeds an Events window and consumer', async (t, mode) => {
  const setup = await installation(t, {secondSource: true});
  await setup.publish();
  const document = twoSourceEventsWindowProgram();
  const cleanups = captureDispatchCleanup();
  const open = await setup.adopt({githubPair: true, results: ['windowed', 'consumed'],
    observe: cleanups.observe});
  const {client, close} = await open(mode);
  const run = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-two-source-events-window'})});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const expected = [
    {number: '1', left_title: 'Issue 1', right_title: 'Copy 1',
      window_start_ms: 0, window_end_ms: 2},
    {number: '5', left_title: 'Issue 5', right_title: 'Copy 5',
      window_start_ms: 4, window_end_ms: 6},
  ];
  assert.deepEqual(await run.result('windowed').all(), expected);
  assert.deepEqual(await run.result('consumed').all(), [
    {number: '1', window_start_ms: 0},
    {number: '5', window_start_ms: 4},
  ]);
  const reads = listings(setup.api).length;
  assert.equal(reads, 3);
  assert.deepEqual(listings(setup.api).map(request => request.variables.id),
    ['R_hello', 'R_hello', 'R_copy']);
  await close();
  cleanups.assertSettled([run.ref]);
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  const attached = await reopened.client.attach(run.ref);
  assert.deepEqual(attached.ref, run.ref);
  assert.deepEqual(await attached.result('windowed').all(), expected);
  assert.equal(listings(setup.api).length, reads);
});

testAdopted('mixed GitHub and DuckDB captures feed a retained Events window', async (t, mode) => {
  const setup = await installation(t, {mixedSource: true});
  await setup.publish();
  const cleanups = captureDispatchCleanup();
  const open = await setup.adoptMixed(['windowed', 'consumed'], {observe: cleanups.observe});
  assert.ok(setup.duckdb);
  const database = join(setup.root, 'state', 'mixed-source.duckdb');
  const {duckdb} = installedDuckDbFixtureProvider();
  const provider = observeTwoSourceProvider(duckdb, {mixed: database});
  t.after(() => provider.restore());
  const document = useDuckDBAsSecondSource(twoSourceEventsWindowProgram());
  document.id = 'github-duckdb-retained-events-window';
  document.stages[3].results.r.fields = ['number', 'left_title',
    'amount', 'window_start_ms', 'window_end_ms'];
  const wire = JSON.stringify(document);
  const {client, close} = await open(mode);
  const submissionRef = client.newSubmission({nonce: 'github-duckdb-retained-events-window'});
  const run = await client.startSource(wire, {format: 'json', submissionRef});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const expected = [
    {number: '1', left_title: 'Issue 1', amount: 100,
      window_start_ms: 0, window_end_ms: 2},
    {number: '5', left_title: 'Issue 5', amount: 500,
      window_start_ms: 4, window_end_ms: 6},
  ];
  assert.deepEqual(await run.result('windowed').all(), expected);
  assert.deepEqual(await run.result('consumed').all(), [
    {number: '1', window_start_ms: 0},
    {number: '5', window_start_ms: 4},
  ]);
  const providerAfterRun = provider.snapshot();
  assert.deepEqual(providerAfterRun.sourceProviderOpens, [database]);
  assert.ok(providerAfterRun.sourceReads > 0);
  const githubReads = listings(setup.api).length;
  assert.equal(githubReads, 2);
  await client.close();
  await close();
  cleanups.assertSettled([run.ref]);
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  try {
    const lookup = await reopened.client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, run.ref);
    const attached = await reopened.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    assert.deepEqual(await attached.result('windowed').all(), expected);
  } finally {
    await reopened.close();
  }
  assert.equal(listings(setup.api).length, githubReads);
  assert.deepEqual(provider.snapshot(), providerAfterRun);
});

function failingTwoSourceEventsWindowProgram() {
  const document = twoSourceEventsWindowProgram();
  document.id = 'github-two-source-events-failure';
  document.stages[3].steps.find(step => Object.hasOwn(step, 'filter'))!.filter =
    'clock_ms / (clock_ms - clock_ms) > 0';
  return JSON.stringify(document);
}

testAdopted('two-source Events filter failure retains the original unpublished Run', async (t, mode) => {
  const setup = await installation(t, {secondSource: true});
  await setup.publish();
  type Observe = NonNullable<InstalledRemoteHostOptions['authorization']['observe']>;
  const cleanups: Parameters<Observe>[1][] = [];
  const open = await setup.adopt({githubPair: true, results: ['windowed', 'consumed'],
    observe(event, detail) {
      if (event === 'dispatch_cleanup_completed') cleanups.push(detail);
    }});
  const {client, close} = await open(mode);
  const document = failingTwoSourceEventsWindowProgram();
  const submissionRef = client.newSubmission({nonce: 'github-two-source-events-failure'});
  const signal = AbortSignal.timeout(15_000);
  const run = await client.startSource(document, {format: 'json', submissionRef, signal});
  const state = await run.wait({signal});
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  for (const name of ['windowed', 'consumed']) {
    assert.equal(state.result_availability[name].state, 'unavailable');
    await assert.rejects(run.result(name).all(), {code: 'ResultUnavailable', rowsYielded: 0});
  }
  assert.deepEqual(listings(setup.api).map(read => read.variables.id), ['R_hello', 'R_hello', 'R_copy']);
  const requests = setup.api.seen().length;
  assert.deepEqual((await client.startSource(document, {format: 'json', submissionRef, signal})).ref, run.ref);
  await close();
  assert.deepEqual(cleanups.map(detail => detail.ref), [run.ref]);
  const usage = cleanups[0].resourceUsage;
  assert.ok(usage);
  assertRunResourcesReleased(usage);
  assert.deepEqual(await carrierSnapshots(setup.root), []);

  const cold = await open(mode === 'https' ? 'local' : 'https');
  const saved = await cold.client.attach(run.ref, {signal});
  assert.deepEqual(saved.ref, run.ref);
  assert.deepEqual(await saved.status({signal}), state);
  for (const name of ['windowed', 'consumed']) {
    await assert.rejects(saved.result(name).all(), {code: 'ResultUnavailable', rowsYielded: 0});
  }
  assert.equal(setup.api.seen().length, requests);
});

function mixedAdoptedQueryPrograms() {
  const document = twoRowSourceProgram();
  document.id = 'github-duckdb-adopted-join';
  useDuckDBAsSecondSource(document);
  document.stages[4].steps[0].select = ['number', 'amount'];
  document.stages[4].results.r.fields = ['number', 'amount'];
  const reversed = structuredClone(document);
  reversed.id = 'duckdb-github-adopted-join';
  [reversed.stages[0], reversed.stages[1]] = [reversed.stages[1], reversed.stages[0]];
  return [document, reversed];
}

// “cooperative Source waits return both captures to their checked JOIN slots”
// checks the two physical capture owners and their shared ledger retirement.
testAdopted('adopted GitHub and DuckDB join their original inputs and reopen cold', async (t, mode) => {
  const setup = await installation(t, {mixedSource: true});
  await setup.publish();
  const results = ['joined', 'consumed_a', 'consumed_b'];
  type Observe = NonNullable<InstalledRemoteHostOptions['authorization']['observe']>;
  const cleanups: Parameters<Observe>[1][] = [];
  const open = await setup.adoptMixed(results, {observe(event, detail) {
    if (event === 'dispatch_cleanup_completed') cleanups.push(detail);
  }});
  assert.ok(setup.duckdb);
  const provider = observeTwoSourceProvider(setup.duckdb, {mixed:
    join(setup.root, 'state', 'mixed-source.duckdb')});
  t.after(() => provider.restore());
  const duckDbReads = () => {
    const {sourceReads, sourceProviderOpens} = provider.snapshot();
    return {sourceReads, sourceOpens: sourceProviderOpens.length};
  };
  const {client, close} = await open(mode);
  const expected = {
    joined: [{number: '1', left_title: 'Issue 1', amount: 100},
      {number: '5', left_title: 'Issue 5', amount: 500}],
    consumed_a: [{number: '1', left_title: 'Issue 1'}, {number: '5', left_title: 'Issue 5'}],
    consumed_b: [{number: '1', amount: 100}, {number: '5', amount: 500}],
  };
  const refs: RunReference[] = [];
  for (const program of mixedAdoptedQueryPrograms()) {
    const beforeGitHub = listings(setup.api).length;
    const beforeDuckDB = duckDbReads();
    const wire = JSON.stringify(program);
    const submissionRef = client.newSubmission({nonce: program.id});
    const run = await client.startSource(wire, {format: 'json', submissionRef});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(await run.result(name).all(), rows);
    }
    assert.equal(listings(setup.api).length - beforeGitHub, 2);
    const completedDuckDB = duckDbReads();
    assert.ok(completedDuckDB.sourceReads > beforeDuckDB.sourceReads);
    assert.ok(completedDuckDB.sourceOpens > beforeDuckDB.sourceOpens);
    const replay = await client.startSource(wire, {format: 'json', submissionRef});
    assert.deepEqual(replay.ref, run.ref);
    assert.equal(listings(setup.api).length - beforeGitHub, 2);
    assert.deepEqual(duckDbReads(), completedDuckDB);
    refs.push(run.ref);
  }
  const requests = setup.api.seen().length;
  const reads = duckDbReads();
  await client.close();
  await close();
  assert.deepEqual(cleanups.map(detail => detail.ref), refs);
  for (const {resourceUsage} of cleanups) {
    assert.ok(resourceUsage);
    assertRunResourcesReleased(resourceUsage);
  }
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  for (const ref of refs) {
    const attached = await reopened.client.attach(ref);
    assert.deepEqual(attached.ref, ref);
    for (const [name, rows] of Object.entries(expected)) {
      assert.deepEqual(await attached.result(name).all(), rows);
    }
  }
  assert.equal(setup.api.seen().length, requests);
  assert.deepEqual(duckDbReads(), reads);
  assert.equal(cleanups.length, refs.length);
});

for (const source of ['github', 'duckdb'] as const) {
  testAdopted(`adopted mixed Query refuses ${source} before either Source opens`, async (t, mode) => {
    const setup = await installation(t, {mixedSource: true});
    await setup.publish();
    const open = await setup.adoptMixed(['joined', 'consumed_a', 'consumed_b'], {deny: source});
    assert.ok(setup.duckdb);
    const provider = observeTwoSourceProvider(setup.duckdb, {mixed:
      join(setup.root, 'state', 'mixed-source.duckdb')});
    t.after(() => provider.restore());
    const requests = setup.api.seen().length;
    const {client} = await open(mode);
    for (const document of mixedAdoptedQueryPrograms()) {
      const submissionRef = client.newSubmission({nonce: document.id});
      const problem = {code: 'ACTQL_E_ACCOUNT_DENIED', classification: 'operation_failed'};
      let refused: unknown;
      await assert.rejects(client.startSource(JSON.stringify(document), {format: 'json', submissionRef}), error => {
        assert.ok(error instanceof ClientError);
        assert.equal(error.code, 'SubmissionPreparationFailed');
        refused = getSubmissionOutcome(error);
        assert.partialDeepStrictEqual(refused, {kind: 'preparation_failed', problem, submissionRef});
        return true;
      });
      assert.deepEqual(await client.lookupSubmission(submissionRef), refused);
      assert.equal(setup.api.seen().length, requests);
      assert.equal(provider.snapshot().sourceReads, 0);
      assert.deepEqual(provider.snapshot().sourceProviderOpens, []);
    }
  });
}

testAdopted('a failed second row source preserves first-input cleanup without publication',
  async (t, mode) => {
    const setup = await installation(t, {secondSource: true});
    await setup.publish();
    const normal = graphqlRoute(() => ({...setup.state, answer: undefined}));
    let page = 0;
    const responseBytes: number[] = [];
    setup.state.answer = variables => {
      const response = ++page <= 2
        ? normal.handle({body: JSON.stringify({query: 'query ActqlIssues(', variables})}) as GraphQLReply
        : {headers: {'x-ratelimit-remaining': '0', 'x-ratelimit-reset': '1790000000'},
          body: {data: null, errors: [{type: 'RATE_LIMITED', message: 'API rate limit exceeded'}]}};
      const body = JSON.stringify(response.body);
      responseBytes.push(Buffer.byteLength(body));
      return {...response, body};
    };
    type Observe = NonNullable<InstalledRemoteHostOptions['authorization']['observe']>;
    const cleanups: Parameters<Observe>[1][] = [];
    const open = await setup.adopt({githubPair: true, results: ['joined', 'consumed_a', 'consumed_b'],
      observe(name, detail) {
        if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
      }});
    const beforeOpen = setup.api.seen().length;
    const {client, close} = await open(mode);
    assert.equal(setup.api.seen().length, beforeOpen);
    const document = JSON.stringify(twoRowSourceProgram());
    const submissionRef = client.newSubmission({nonce: 'github-two-source-second-fails'});
    const run = await client.startSource(document, {format: 'json',
      submissionRef});
    const state = await run.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(state.result_availability.joined.state, 'unavailable');
    await assert.rejects(run.result('joined').all(), {code: 'ResultUnavailable'});
    assert.deepEqual(listings(setup.api).map(request => request.variables.id),
      ['R_hello', 'R_hello', 'R_copy']);
    const requests = setup.api.seen().length;
    const resent = await client.startSource(document, {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, run.ref);
    assert.equal(setup.api.seen().length, requests);
    await client.close();
    await close();

    // The Common retry test retains the first Query capture and the charged
    // rejected reply until the original Source owner acknowledges cleanup.
    assert.equal(cleanups.length, 1);
    assert.deepEqual(cleanups[0].ref, run.ref);
    const usage = cleanups[0].resourceUsage;
    assert.ok(usage);
    assertRunResourcesReleased(usage);
    assert.equal(responseBytes.length, 3);
    assert.equal(BigInt(usage.transferredBytes), responseBytes.reduce((sum, bytes) => sum + BigInt(bytes), 0n));
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const stored = await readdir(join(setup.root, 'state', 'results'));
    assert.deepEqual(stored.filter(name => name !== '.actql-publication.lock'), []);

    const reopened = await open(mode === 'https' ? 'local' : 'https');
    const saved = await reopened.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    assert.deepEqual(await saved.status(), state);
    await assert.rejects(saved.result('joined').all(), {code: 'ResultUnavailable'});
    assert.equal(setup.api.seen().length, requests);
  });

testAdopted('retained row source does not publish after a later page fails',
  async (t, mode) => {
    const setup = await installation(t);
    await setup.publish();
    const normal = graphqlRoute(() => ({...setup.state, answer: undefined}));
    setup.state.answer = variables => variables.after === null
      ? normal.handle({body: JSON.stringify({query: 'query ActqlIssues(',
        variables})})
      : {headers: {'x-ratelimit-remaining': '0',
        'x-ratelimit-reset': '1790000000'},
        body: {data: null, errors: [{type: 'RATE_LIMITED',
          message: 'API rate limit exceeded'}]}};
    const open = await setup.adopt();
    const {client, close} = await open(mode);
    const submissionRef = client.newSubmission({nonce: 'github-retained-later-page-failure'});
    const run = await client.startSource(program, {format: 'json',
      submissionRef});
    const state = await run.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(state.result_availability.issues.state, 'unavailable');
    assert.equal(listings(setup.api).length, 2);
    // The adopted Store owns both Result payloads and temporary allocations.
    const stored = await readdir(join(setup.root, 'state', 'results'));
    assert.deepEqual(stored.filter(name => name !== '.actql-publication.lock'), []);
    const resent = await client.startSource(program, {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, run.ref);
    assert.equal(listings(setup.api).length, 2);
    const requests = setup.api.seen().length;
    await client.close();
    await close();
    const reopened = await open(mode === 'https' ? 'local' : 'https');
    const saved = await reopened.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    assert.deepEqual(await saved.status(), state);
    await assert.rejects(saved.result('issues').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    assert.equal(setup.api.seen().length, requests);
  });

testAdopted('a renamed repository binding is refused until it is published again',
  async (t, mode) => {
    const setup = await installation(t);
    const published = await setup.publish();
    assert.equal(published.repo, setup.site.repo);
    assert.equal(published.connectorId, setup.profile.connectorId);
    const seen = setup.api.seen().length;
    const open = await setup.adopt({selectedSite: {...setup.site, repo: 'hello-renamed'}});
    const invalidProfile = 'InvalidInstalledSourceProfile';
    await assert.rejects(open(mode), (error: unknown) => {
      const failure = error as HostFailure;
      if (mode === 'local') {
        assert.equal(failure.code, invalidProfile);
      } else {
        assert.equal(failure.code, 'InstalledHostInitializationFailed');
        assert.equal(failure.primaryFailure?.code, invalidProfile);
        assert.strictEqual(failure.cause, failure.primaryFailure);
        assert.equal(failure.cleanupHandle.status().pending, false);
      }
      return true;
    });
    assert.equal(setup.api.seen().length, seen);
  });

testAdopted('a rate limit stated in an HTTP 200 stops the Run without a Result',
  async (t, mode) => {
    const setup = await installation(t);
    await setup.publish();
    setup.state.answer = () => ({
      headers: {'x-ratelimit-remaining': '0', 'x-ratelimit-reset': '1790000000'},
      body: {data: null, errors: [{type: 'RATE_LIMITED',
        message: 'API rate limit exceeded'}]}});
    const {client} = await setup.openAdopted(mode);
    const execution = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'github-read-limited'})});
    const state = await execution.wait();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(listings(setup.api).length, 1);
  });

// The local Site profile stays fixed in every case below; only the
// provider's state changes after publication.
const failsWithoutResult = async (setup: Setup, requestId: string, mode: AdoptedMode) => {
  const {client} = await setup.openAdopted(mode);
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: requestId})});
  const state = await execution.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  assert.equal(state.result_availability.issues.state, 'unavailable');
};

testAdopted('A, then a same-name B, then A again: every request stays on A', async (t, mode) => {
  const setup = await installation(t);
  await setup.publish();
  // B takes the name while the read runs; A keeps its node ID.
  let pages = 0;
  const original = setup.state;
  setup.state.repositories.set('R_other', {databaseId: 424242,
    nameWithOwner: 'octocat/hello', issues: storedB});
  const route = graphqlRoute(() => original);
  setup.state.answer = variables => {
    pages += 1;
    original.names.set('octocat/hello', pages === 1 ? 'R_other' : 'R_hello');
    const {answer} = original;
    original.answer = undefined;
    try { return route.handle({body: JSON.stringify({
      query: 'query ActqlIssues(', variables})}) as GraphQLReply; }
    finally { original.answer = answer; }
  };
  const {client} = await setup.openAdopted(mode);
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-read-aba'})});
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const rows = await execution.result('issues').all();
  // Only A's rows; none of B's titles.
  assert.deepEqual(rows.map(row => row.title).sort(),
    ['Issue 1', 'Issue 4', 'Issue 5']);
  assert.ok(listings(setup.api).every(request =>
    request.variables.id === 'R_hello'));
  assert.ok(onlyGraphql(setup.api));
});

testAdopted('a node answer for repository B is refused without a Result', async (t, mode) => {
  const setup = await installation(t);
  await setup.publish();
  const a = setup.state.repositories.get('R_hello')!;
  setup.state.repositories.set('R_hello', {...a, databaseId: 424242,
    issues: storedB});
  await failsWithoutResult(setup, 'github-read-foreign', mode);
  assert.equal(listings(setup.api).length, 1);
});

testAdopted('a vanished or unreadable A is never replaced by a name lookup', async (t, mode) => {
  const setup = await installation(t);
  await setup.publish();
  setup.state.repositories.delete('R_hello');
  setup.state.repositories.set('R_other', {databaseId: 424242,
    nameWithOwner: 'octocat/hello', issues: storedB});
  setup.state.names.set('octocat/hello', 'R_other');
  await failsWithoutResult(setup, 'github-read-vanished', mode);
  assert.ok(listings(setup.api).every(request =>
    request.variables.id === 'R_hello'));
  // Only the publication used a name.
  assert.equal(setup.api.seen().filter(entry => JSON.parse(entry.body).query
    .startsWith('query ActqlRepository(')).length, 1);
});

testAdopted('a changed node ID representation needs an explicit re-publication',
  async (t, mode) => {
    const setup = await installation(t);
    await setup.publish();
    setup.state.repositories.get('R_hello')!.answerId = 'R_hello_next';
    await failsWithoutResult(setup, 'github-read-id-spelling', mode);
    // A new explicit publication would record the current spelling; a read
    // never rewrites the binding.
    const publication = JSON.parse(await readFile(
      setup.profile.publicationPath, 'utf8'));
    assert.equal(publication.repository.node_id, 'R_hello');
  });

// The body column is published exactly as GitHub stated it.
const bodyProgram = JSON.stringify({version: 'actql/0.1', id: 'github-body',
  stages: [{id: 'acquire',
    inputs: {remote: {connector: 'gh-hello', resource: 'issues'}},
    steps: [{filter: "state = 'open'", as: 'open'},
      {select: ['number', 'body'], as: 'captured'}],
    results: {r: {from: 'captured', fields: ['number', 'body']}}},
  {id: 'compute',
    inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
    steps: [{select: ['number', 'body'], as: 'out'}],
    results: {r: {from: 'out', fields: ['number', 'body']}}}],
  results: {issues: {from: {stage: 'compute', result: 'r'}}}});

test('an empty body is published as an empty string, not NULL', async t => {
  const setup = await installation(t);
  setup.state.repositories.get('R_hello')!.issues = [
    {number: 1, body: ''}, {number: 2, body: 'text'}];
  await setup.publish();
  const {client} = await setup.openAdopted();
  const execution = await client.startSource(bodyProgram, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-body-1'})});
  const state = await execution.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const rows = await execution.result('issues').all();
  assert.deepEqual(rows.map(row => [row.number, row.body])
    .sort((a, b) => (a[0] as number) - (b[0] as number)), [['1', ''], ['2', 'text']]);
});

testAdopted('a missing, null or invalid body fails the Run without a Result', async (t, mode) => {
  for (const [requestId, mutate] of [
    ['github-body-missing', (node: {body?: unknown}) => { delete node.body; }],
    ['github-body-null', (node: {body?: unknown}) => { node.body = null; }],
    ['github-body-number', (node: {body?: unknown}) => { node.body = 7; }],
  ] as const) {
    const setup = await installation(t);
    await setup.publish();
    const route = graphqlRoute(() => ({...setup.state, answer: undefined}));
    setup.state.answer = variables => {
      const reply = route.handle({body: JSON.stringify({
        query: 'query ActqlIssues(', variables})}) as GraphQLReply;
      for (const node of reply.body.data.node.issues.nodes) mutate(node);
      return reply;
    };
    await failsWithoutResult(setup, requestId, mode);
  }
});

testAdopted('accounted GitHub pages charge complete raw responses exactly once', async (t, mode) => {
  const setup = await installation(t, {secondSource: true});
  await setup.publish();
  const normal = graphqlRoute(() => ({...setup.state, answer: undefined}));
  const completed: {ref: RunReference; resourceUsage?: Readonly<Record<string, string>>}[] = [];
  const open = await setup.adopt({githubPair: true, results: ['joined', 'consumed_a', 'consumed_b'],
    observe(name, {ref, resourceUsage}) {
      if (name === 'dispatch_cleanup_completed') {
        completed.push({ref, resourceUsage});
      }
    }});
  const {client, close} = await open(mode);
  const originals: {ref: RunReference; bodies: number[]}[] = [];
  const {joined, consumedA, consumedB} = githubJoinedResults();
  for (const padding of [0, 257]) {
    const bodies: number[] = [];
    setup.state.answer = async variables => {
      const response = await normal.handle({body: JSON.stringify({
        query: 'query ActqlIssues(', variables})});
      const body = JSON.stringify(response.body) + ' '.repeat(padding);
      bodies.push(Buffer.byteLength(body));
      return {...response, body};
    };
    const document = twoRowSourceProgram();
    document.id = `github-raw-body-${padding}`;
    const run = await client.startSource(JSON.stringify(document), {format: 'json',
      submissionRef: client.newSubmission({nonce: `github-raw-body-${padding}`})});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.deepEqual(await run.result('joined').all(), joined);
    assert.equal(bodies.length, 3);
    originals.push({ref: run.ref, bodies});
  }
  await client.close();
  await close();
  assert.deepEqual(completed.map(({ref}) => ref), originals.map(({ref}) => ref));
  // The public cleanup event reports the entire Run, including local task
  // transfers. The GitHub RowRun test checks the exact acquisition ledger.
  const charged = originals.map(({bodies}, index) => {
    const usage = completed[index]?.resourceUsage;
    assert.ok(usage);
    assertRunResourcesReleased(usage);
    const bytes = BigInt(usage.transferredBytes);
    assert.ok(bytes >= BigInt(bodies.reduce((sum, size) => sum + size, 0)));
    return bytes;
  });
  assert.equal(charged[1]! - charged[0]!, 3n * 257n);
  assert.deepEqual(listings(setup.api).map(request => request.variables.id),
    ['R_hello', 'R_hello', 'R_copy', 'R_hello', 'R_hello', 'R_copy']);
  const before = setup.api.seen().length;
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  for (const {ref} of originals) {
    const saved = await reopened.client.attach(ref);
    assert.deepEqual(saved.ref, ref);
    assert.deepEqual(await saved.result('joined').all(), joined);
    assert.deepEqual(await saved.result('consumed_a').all(), consumedA);
    assert.deepEqual(await saved.result('consumed_b').all(), consumedB);
  }
  await reopened.client.close();
  await reopened.close();
  assert.equal(setup.api.seen().length, before);
  assert.equal(completed.length, 2);
});

testAdopted('a parser-refused GitHub raw response remains charged without a Result', async (t, mode) => {
  const setup = await installation(t, {secondSource: true});
  await setup.publish();
  const body = '{"data":' + ' '.repeat(513);
  setup.state.answer = () => ({body});
  type Observe = NonNullable<InstalledRemoteHostOptions['authorization']['observe']>;
  const cleanups: Parameters<Observe>[1][] = [];
  const open = await setup.adopt({githubPair: true, results: ['joined', 'consumed_a', 'consumed_b'],
    observe(name, detail) {
      if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    }});
  const {client, close} = await open(mode);
  const document = JSON.stringify(twoRowSourceProgram());
  const run = await client.startSource(document, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-raw-parser-refusal'})});
  const state = await run.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
    await assert.rejects(run.result('joined').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  await client.close();
  await close();
  // The RowRun whitebox verifies parser refusal cannot complete a capture.
  assert.equal(cleanups.length, 1);
  assert.deepEqual(cleanups[0].ref, run.ref);
  const usage = cleanups[0].resourceUsage;
  assert.ok(usage);
  assert.equal(BigInt(usage.transferredBytes), BigInt(Buffer.byteLength(body)));
  assertRunResourcesReleased(usage);
  assert.deepEqual(listings(setup.api).map(request => request.variables.id), ['R_hello']);
});

testAdopted('an adopted Run charges a malformed GitHub response and publishes no Result', async (t, mode) => {
  const setup = await installation(t);
  await setup.publish();
  const body = '{"data":' + ' '.repeat(513);
  setup.state.answer = () => ({body});
  type Observe = NonNullable<InstalledRemoteHostOptions['authorization']['observe']>;
  const observations: Parameters<Observe>[1][] = [];
  const open = await setup.adopt({observe(name, detail) {
    if (name === 'dispatch_cleanup_completed') observations.push(detail);
  }});
  const {client, close} = await open(mode);
  const run = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-raw-parser-refusal'})});
  const state = await run.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
    await assert.rejects(run.result('issues').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  await client.close();
  await close();
  assert.equal(observations.length, 1);
  assert.deepEqual(observations[0].ref, run.ref);
  const usage = observations[0].resourceUsage;
  assert.ok(usage);
  assert.equal(BigInt(usage.transferredBytes), BigInt(Buffer.byteLength(body)));
  assertRunResourcesReleased(usage);
  assert.deepEqual(listings(setup.api).map(request => request.variables.id), ['R_hello']);
});

testAdopted('GitHub acquisition-only Named Result publishes through its original whole-input Plan', async (t, mode) => {
  const setup = await installation(t);
  await setup.publish();
  const starts: RunReference[] = [];
  const open = await setup.adopt({observe(event, {ref}) {
    if (event === 'physical_start_reserved') starts.push(ref);
  }});
  const {client, close} = await open(mode);
  const before = setup.api.seen().length;
  const input = JSON.parse(program);
  input.id = 'github-acquisition-result';
  input.stages = [input.stages[0]];
  input.results.issues.from.stage = 'acquire';
  const execution = await client.startSource(JSON.stringify(input), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-acquisition-result'})});
  const state = await execution.wait();
  // The original Result-placement selector chooses whole input before Query
  // lowering (source-input-acquisition.md); the authored Filter remains local.
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const expected = [{number: '1', title: 'Issue 1', author: 'octocat'},
    {number: '4', title: 'Issue 4', author: 'octocat'},
    {number: '5', title: 'Issue 5', author: 'octocat'}];
  assert.deepEqual(await execution.result('issues').all(), expected);
  assert.equal(setup.api.seen().length, before + 2);
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.deepEqual(starts, [execution.ref]);
  // The common Whole Source result tests in installed_whole_source_result_js_wbtest
  // exercise the individual acquisition and Compute steps on this original Plan.
  const plan = await execution.plan();
  await client.close();
  await close();
  const reopened = await open(mode === 'https' ? 'local' : 'https');
  const saved = await reopened.client.attach(execution.ref);
  assert.deepEqual(saved.ref, execution.ref);
  assert.deepEqual(await saved.plan(), plan);
  assert.deepEqual(await saved.result('issues').all(), expected);
  assert.deepEqual(starts, [execution.ref]);
  assert.equal(setup.api.seen().length, before + 2);
});
