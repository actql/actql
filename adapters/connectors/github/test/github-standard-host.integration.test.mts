// Public Client acceptance of the GitHub Issue source on the standard
// installed HTTPS Host, against an independent HTTPS fixture that answers
// as the GitHub REST API (2026-03-10). Expected rows are written by hand
// from the fixture's stored Issues; nothing is derived from product output.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, readdir, rm, unlink, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {basename, join} from 'node:path';
import test, {after, type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import type {AddressInfo} from 'node:net';
import * as generatedCommon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {connect as connectNode} from '@actql/node';
import {ClientError, connect, getSubmissionOutcome, type RunReference} from '../../../../packages/sdk/index.mjs';
import {openInstalledRemoteHttpHost, type InstalledRemoteHostOptions} from '@actql/local-node/http-host';
import {adoptHttpsSiteForTest, withHttpsSiteSourceFixture, withHttpsSiteSourceInventoryFixture} from
  '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {writeNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeLocalForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {publishInstalledSourceProfile} from
  '../../../host-node/installed-source.mjs';
import {canonicalJson, contentCid} from '../../../host-node/local-account-config.mjs';
import {composeInstalledCheckEnvironment} from '../../../host-node/installed-check-environment.mjs';
import {selectInstalledHostEnvironment} from
  '../../../host-node/installed-host-policy.mjs';
import {openHttpsExchangeFixture} from
  '../../../site-node/https-exchange-fixture.mjs';
import {graphqlIssue, graphqlRoute, issueReads} from './github-graphql.fixture.mjs';
import {cleanUpGitHubSourceFixture, githubSourceFixtureClose} from './github-standard-host-cleanup.fixture.mjs';
import {observeTwoSourceProvider} from
  '../../../../scripts/fixtures/two-source-public-query.mjs';
import {INSTALLED_GITHUB_SITE_VERSION, INSTALLED_GITHUB_SOURCE_VERSION} from
  '../host/installed-github-source.mjs';

type Api = Awaited<ReturnType<typeof openHttpsExchangeFixture>>;
type Faults = NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>['faults'];
type HostSources = Parameters<typeof publishInstalledSourceProfile>[1];
type Publication = Awaited<ReturnType<typeof import('../host/installed-github-source.mjs').publishInstalledGitHubSource>>;
type World = ReturnType<Parameters<typeof graphqlRoute>[0]>;
type ProviderRepository = World['repositories'] extends ReadonlyMap<string, infer Value>
  ? {-readonly [K in keyof Value]: Value[K]} : never;
type Issue = ProviderRepository['issues'][number];
type MutableRepository = Omit<ProviderRepository, 'issues'> & {issues: Issue[]};
type FixtureWorld = Omit<World, 'repositories' | 'names'> & {
  repositories: Map<string, MutableRepository>; names: Map<string, string>;
};
type Detail = {
  task: number; ref: unknown; work: string; progress: string; joinInputRows: number;
  resourceUsage: Readonly<Record<string, string>>;
  outputRepresentations: {task: number; representation: string}[];
  admittedWriteBytes?: number; sealedBytes: number; reservedBytes: number;
  phase: string; status: string; [key: string]: unknown;
};
type Observation = readonly [name: string, detail: Detail];
type Diagnostic = (name: string, detail: Detail) => unknown;
const adoptedModes = ['https', 'local'] as const;
type AdoptedMode = typeof adoptedModes[number];
type ParametersAtInstall = {
  faults?: Faults; retainedRelationOutput?: boolean;
  observe?: Diagnostic; faultInjection?: Diagnostic;
  secondSource?: boolean; mixedSource?: boolean;
  issueComments?: boolean;
  beforeIssueReply?: () => Promise<void>;
  requestMemory?: InstalledRemoteHostOptions['requestMemory'];
};
type PublicHost = Awaited<ReturnType<typeof import('@actql/local-node/http-host').openInstalledRemoteHttpHost>>;
type TestHost = Pick<PublicHost, 'handler'> & {close(): Promise<unknown>};
type HostFailure = Error & {code?: string; primaryFailure?: Error & {code?: string}; cause?: Error;
  cleanupHandle: {status(): {pending: boolean}};
  failures: {owner: string; cleanup?: {message: string; errors?: unknown}; error?: unknown}[];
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

const commonMoon = generatedCommon as typeof generatedCommon & HostSources['moon'];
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

// The Source Account above still authorizes provider reads only. Host Run
// creation and public Run/Result observations have independent finite grants.
const hostReadEntry = {entry_id:'host-original-observations',outcome:'allow',exclusions:[],
  principal:{all:true},connection:{any_of:['actql-remote-host']},
  resource:{any_of:['run',...['issues','audit','grouped','windowed','consumed','consumed_a','consumed_b','joined']
    .map(name=>'result/'+name)].sort()},operation:{any_of:['read']}};
const hostRunEntry = {entry_id:'host-run-acceptance',outcome:'allow',exclusions:[],
  principal:{all:true},connection:{any_of:['actql-remote-host']},
  resource:{any_of:['installed-multi-acquired','row-source-acquired']},
  operation:{any_of:['write']}};
const sourceHostAuthorization = {accountConfiguration:canonicalJson({
  version:'actql-execution-account-config/0.1',account_id:'github-source-host',
  entries:[hostReadEntry,hostRunEntry]})};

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

async function installation(t: TestContext, {faults = [], retainedRelationOutput = false,
  observe, faultInjection, secondSource = false, mixedSource = false, issueComments = false,
  beforeIssueReply, requestMemory}: ParametersAtInstall = {}) {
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
  const api = await openHttpsExchangeFixture(t, {faults, routes: beforeIssueReply === undefined ? [issues] : [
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
    type: 'pkcs8', format: 'pem'}));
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
  const connection = `github:${new URL(api.origin).host}/octocat/hello`;
  const profile = {version: INSTALLED_GITHUB_SOURCE_VERSION,
    siteProfilePath: sitePath,
    publicationPath: join(root, 'github-publication.json'),
    connectorId: 'gh-hello',
    accountConfigurationWire: accountConfiguration(connection, issueComments)};
  const profilePath = join(root, 'source-profile.json');
  await writeFile(profilePath, JSON.stringify(profile));
  const secondProfilePath = join(root, 'source-profile-copy.json');
  const secondConnection = `github:${new URL(api.origin).host}/octocat/copy`;
  const secondSite = {...site, repo: 'copy', siteKey: 'github-site-copy',
    journalRoot: join(root, 'credential-journal-copy')};
  const secondProfile = {...profile, siteProfilePath: join(root, 'github-site-copy.json'),
    publicationPath: join(root, 'github-publication-copy.json'), connectorId: 'gh-copy',
    accountConfigurationWire: accountConfiguration(secondConnection)};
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
  const hostKeys = observe === undefined ? undefined :
    generateKeyPairSync('ed25519');
  const hostAuthorization = hostKeys === undefined ? undefined : {
    accountConfiguration: canonicalJson({
      version: 'actql-execution-account-config/0.1',
      account_id: 'github-retained-host', entries: [hostReadEntry, hostRunEntry]}),
    hostKey: {keyId: 'host', privateKey: hostKeys.privateKey.export({
      type: 'pkcs8', format: 'pem'})},
    reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer',
      principalId: owner, publicKey: hostKeys.publicKey.export({
        type: 'spki', format: 'pem'})}],
    observe, faultInjection,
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
  const open = async () => {
    const {openInstalledRemoteHttpHost} = await import('../../../host-node/embedded-local.mjs');
    const host = await openInstalledRemoteHttpHost({directory: hostRoot,
      authenticate,
      ...(secondSource || mixedSource ? {sourceProfilePaths: [profilePath,
        secondSource ? secondProfilePath : mixedProfilePath]}
        : {sourceProfilePath: profilePath}),
      resolveSourceSecret: secret,
      retainedRelationOutput, authorization: hostAuthorization ?? sourceHostAuthorization});
    return openClient(host);
  };
  const adopt = async ({selectedSite = site, results = ['issues'], cancellation = false, observe, githubPair = false}: {
    selectedSite?: typeof site; results?: readonly string[]; cancellation?: boolean;
    observe?: InstalledRemoteHostOptions['authorization']['observe']; githubPair?: boolean;
  } = {}) => {
    const packageDirectory = fileURLToPath(new URL('.', import.meta.resolve('@actql/local-node')));
    const input = {profilePath, packageDirectory, principalId: owner, resolveSecret: secret};
    const environment = githubPair
      ? await withHttpsSiteSourceInventoryFixture(input, [secondProfilePath], source => source.environmentWire)
      : await withHttpsSiteSourceFixture(input, source => source.environmentWire);
    const account = await adoptHttpsSiteForTest({directory: hostRoot, profile, site: selectedSite, environment,
      realization: 'row-source-acquired', sourceConnection: connection,
      resources: issueComments ? ['issues', 'issue_comments'] : ['issues'], results,
      siteFile: basename(sitePath), principal: owner, cancellation,
      ...(githubPair ? {sourceInOperatorConfig: true,
        additionalSources: [{profile: secondProfile, site: secondSite,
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
  const adoptMixed = async (results: string[], deny?: 'github' | 'duckdb') => {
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
    const siteEnvironment = await withHttpsSiteSourceFixture({
      profilePath, packageDirectory, principalId: owner, resolveSecret: secret,
    }, installed => installed.environmentWire);
    const environment = composeInstalledCheckEnvironment(commonMoon, baseEnvironment, residentEnvironment, siteEnvironment);
    const config = await read('config.json');
    config.native.check_environment.evidence_bundle_cid = JSON.parse(environment).evidence_bundle_cid;
    config.native.local.principal = owner;
    const siteFile = basename(sitePath);
    config.native.local.installation_files.push(siteFile);
    config.native.local.installation_files.sort();
    assert.equal(config.native.local.installation_files.length, 8);
    config.native.source = {kind: 'https_site', profile_wire: JSON.stringify(profile), site_file: siteFile};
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
    await adoptNativeLocalForTest({directory: hostRoot, configurationDirectory, runtime});
    return openSigned(await readFile(join(configurationDirectory, 'account.json')));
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
  return {api, state, root, site, profile, publish, open, adopt, adoptMixed, openAdopted, duckdb,
    connection};
}

const listings = (api: Api) => issueReads(api);

function testAdopted(name: string, run: (t: TestContext, mode: AdoptedMode) => Promise<void>) {
  for (const mode of adoptedModes) test(`${name} (${mode})`, t => run(t, mode));
}

function testAdoptedWithRetainedFileCheck(name: string,
  run: (t: TestContext, mode?: AdoptedMode) => Promise<void>) {
  testAdopted(name, run);
  test(`${name} (retained-file representations)`, t => run(t));
}

for (const withComment of [false, true]) {
  test(`GitHub comment Source reads nine issues with ${withComment ? 'one comment in three requests' : 'no comments in two requests'}`, async t => {
    const setup = await installation(t, {issueComments: true});
    const repository = setup.state.repositories.get('R_hello');
    assert.ok(repository);
    repository.issues = Array.from({length: 9}, (_, index) => ({number: index + 1,
      ...(withComment && index === 4 && {commentRows: [{id: '9007199254740993', nodeId: 'IC_original',
        author: null, body: 'One original comment', createdAt: '2026-10-01T00:00:00Z',
        updatedAt: '2026-10-02T00:00:00Z'}]})}));
    setup.state.pageSize = 100;
    await setup.publish();
    const {client} = await setup.openAdopted();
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
    assert.deepEqual(await run.result('issues').all(), withComment ? [
      {id: '9007199254740993', subject_number: '5', body: 'One original comment'},
    ] : []);
    assert.deepEqual(requests.map(entry => {
      const {query, variables} = JSON.parse(entry.body);
      if (query.startsWith('query ActqlCommentSubjects(')) {
        return [query.includes('pullRequests(first:') ? 'pullRequests' : 'issues', variables.id];
      }
      assert.match(query, /^query ActqlIssueComments\(/u);
      return ['comments', variables.id];
    }), withComment ? [['issues', 'R_hello'], ['comments', 'I_5'], ['pullRequests', 'R_hello']]
      : [['issues', 'R_hello'], ['pullRequests', 'R_hello']]);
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
  // The common RowRun test checks the execution refusal independently of
  // retained capacity. The public receipt confirms the stopped, unpublished Run.
  assert.equal(state.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
  assert.equal(state.control?.physical_stop, 'confirmed');
  await assert.rejects(run.result('issues').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  assert.equal(listings(setup.api).length, 1);
  const attaching = await client.startSource(program, {format: 'json', submissionRef});
  assert.deepEqual(attaching.ref, run.ref);
  assert.equal(listings(setup.api).length, 1);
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
const assertAcquisitionReleased = (observations: readonly Observation[]) => {
  const finished = observations.filter(([name]) =>
    name === 'dispatch_cleanup_completed');
  assert.ok(finished.length > 0, 'the shared acquisition owner completed cleanup');
  assertRunResourcesReleased(finished.at(-1)![1].resourceUsage);
};
function assertRunResourcesReleased(usage: Readonly<Record<string, string>>) {
  for (const key of ['reservedTransferBytes', 'heldBytes',
    'reservedRetentionBytes', 'reservedExecutionBytes',
    'uncertainTransferBytes']) assert.equal(usage[key], '0', key);
}
// Every provider request is the GraphQL endpoint: no name-addressed REST.
const onlyGraphql = (api: Api) => api.seen().every(entry =>
  entry.method === 'POST' && entry.pathname === '/graphql');

function githubStartupRefusal(code: string) {
  return (error: unknown) => {
    const failure = error as HostFailure;
    assert.equal(failure.code, 'InstalledHostInitializationFailed');
    assert.equal(failure.primaryFailure?.code, code);
    assert.strictEqual(failure.cause, failure.primaryFailure);
    assert.equal(failure.cleanupHandle.status().pending, false);
    return true;
  };
}

testAdopted('GitHub Issues refuses an unpublished repository binding before provider I/O',
  async (t, mode) => {
    const setup = await installation(t);
    await setup.publish();
    const before = setup.api.seen().length;
    const open = await setup.adopt();
    // Install the checked declaration before testing startup with its publication missing.
    await unlink(setup.profile.publicationPath);
    await assert.rejects(open(mode), githubStartupRefusal('GitHubPublicationMissing'));
    assert.equal(setup.api.seen().length, before);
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

test('GitHub Source confirms a peer cancellation only after the original Work closes', async t => {
  const held = Promise.withResolvers<void>();
  const release = Promise.withResolvers<void>();
  const started = Promise.withResolvers<RunReference>();
  const cleaned: RunReference[] = [];
  const setup = await installation(t, {beforeIssueReply() {
    held.resolve();
    return release.promise;
  }});
  await setup.publish();
  const open = await setup.adopt({cancellation: true, observe(name, {ref}) {
    if (name === 'physical_start_reserved') started.resolve(ref);
    if (name === 'dispatch_cleanup_completed') cleaned.push(ref);
  }});
  const original = await open();
  const peer = await open();
  const signal = AbortSignal.timeout(15_000);
  const submission = original.client.startSource(program, {format: 'json', signal,
    submissionRef: original.client.newSubmission({nonce: 'github-peer-stop'})});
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
    assert.equal(listings(setup.api).length, 1);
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
    await original.close();
    await peer.close();

    const reopened = await open();
    const cold = await reopened.client.attach(ref, {signal});
    assert.deepEqual(await cold.lookupCancellation(cancelRef, {signal}), found);
    assert.deepEqual(await cold.status({signal}), stopped);
    assert.equal(listings(setup.api).length, 1);
  } finally {
    release.resolve();
    await Promise.allSettled([submission]);
  }
});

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

test('installed row source uses the retained-file representation for both tasks', async t => {
  let outputRepresentations;
  const setup = await installation(t, {retainedRelationOutput: true,
    observe(name, detail) {
      if (name === 'computed') outputRepresentations = detail.outputRepresentations;
    }});
  await setup.publish();
  const {client} = await setup.open().catch(error => {
    assert.fail((error as HostFailure).primaryFailure?.stack ?? error.stack);
  });
  const run = await client.startSource(githubAuditProgram(), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-retained-read'})});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.deepEqual(outputRepresentations,
    [{task: 1, representation: 'retained-file'},
      {task: 2, representation: 'retained-file'}]);
});

// GitHub's numeric identities are int64, not Number measurements or clocks.
// These authored fixture titles independently contain decimal Number data.
const issueTitleNumber = (field: string) => ({cast: {value: {substring: {
  value: {field}, start: {literal: 7}}}, target: {type: 'number'}}});

testAdoptedWithRetainedFileCheck('retained acquired rows feed numeric group slots and two consumers',
  async (t, mode) => {
    const observations: Observation[] = [];
    const setup = await installation(t, mode === undefined ? {retainedRelationOutput: true,
      observe(name, detail) { observations.push([name, detail]); }} : {});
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
    const open = mode === undefined ? setup.open
      : await setup.adopt({results: ['grouped', 'consumed_a', 'consumed_b']});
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
    if (mode === undefined) {
      assert.deepEqual(observations.filter(([name]) => name === 'computed')
        .at(-1)?.[1].outputRepresentations,
      [{task: 1, representation: 'retained-file'},
        {task: 2, representation: 'retained-file'},
        {task: 3, representation: 'retained-file'}]);
    }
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
    const reopened = await open(mode === undefined ? undefined : mode === 'https' ? 'local' : 'https');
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
    const rowLimit = {code: 'ACTQL_E_SOURCE_ROW_LIMIT', message: 'GitHubReadRowLimit'};
    assert.deepEqual(excessState.terminal_error, rowLimit);
    assert.equal(excessState.control?.physical_stop, 'confirmed');
    assert.equal(excessState.result_available, false);
    assert.equal(excessState.result_availability.issues.state, 'unavailable');
    await assert.rejects(excess.result('issues').all(),
      {code: 'ResultUnavailable', rowsYielded: 0});
    assert.equal(listings(setup.api).length, beforeExtra + 2);
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const requests = setup.api.seen().length;
    const resent = await client.startSource(program, {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, excess.ref);
    assert.equal(listings(setup.api).length, beforeExtra + 2);
    await client.close();
    await close();
    const reopened = await open();
    const cold = await reopened.client.startSource(program, {format: 'json',
      submissionRef});
    assert.deepEqual(cold.ref, excess.ref);
    const coldState = await cold.status();
    assert.equal(coldState.status, 'failed');
    assert.deepEqual(coldState.terminal_error, rowLimit);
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
  const open = await setup.adopt({githubPair: true, results: ['joined', 'consumed_a', 'consumed_b'],
    observe(event) {events.push(event);}});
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
});

test('two installed row sources retain a joined public Named Result',
  async t => {
    let outputRepresentations;
    const observations: Observation[] = [];
    const setup = await installation(t, {retainedRelationOutput: true,
      secondSource: true,
      observe(name, detail) {
        observations.push([name, detail]);
        if (name === 'computed') outputRepresentations = detail.outputRepresentations;
      }});
    await setup.publish();
    const document = twoRowSourceProgram();
    const {client, close} = await setup.open();
    const submissionRef = client.newSubmission({nonce: 'github-two-source-join'});
    const run = await client.startSource(JSON.stringify(document), {format: 'json',
      submissionRef}).catch(error => {
        assert.fail(`${error.stack}\n${(error as HostFailure).cause?.stack ?? ''}\n${JSON.stringify(observations)}`);
      });
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const {joined, consumedA, consumedB} = githubJoinedResults();
    assert.deepEqual(await run.result('joined').all(), joined);
    assert.deepEqual(await run.result('consumed_a').all(), consumedA);
    assert.deepEqual(await run.result('consumed_b').all(), consumedB);
    assert.deepEqual(outputRepresentations,
      [{task: 2, representation: 'retained-file'},
        {task: 3, representation: 'retained-file'},
        {task: 4, representation: 'retained-file'}]);
    assert.equal(observations.filter(([name]) => name === 'acquisition_completed').length, 2);
    assert.equal(observations.filter(([name]) => name === 'acquisition_cleanup_completed').length, 2);
    const capturedUsage = observations.filter(([name]) =>
      name === 'acquisition_completed').map(([, detail]) => detail.resourceUsage);
    assert.ok(capturedUsage.every(usage => BigInt(usage.transferredBytes) > 0n));
    assert.equal(capturedUsage.at(-1)!.holdings, '2');
    assertAcquisitionReleased(observations);
    assert.deepEqual(listings(setup.api).map(request => request.variables.id),
      ['R_hello', 'R_hello', 'R_copy']);
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const resent = await client.startSource(JSON.stringify(document), {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, run.ref);
    assert.equal(listings(setup.api).length, 3);
    await client.close();
    await close();
    const reopened = await setup.open();
    const attached = await reopened.client.attach(run.ref);
    assert.deepEqual(await attached.result('joined').all(), joined);
    assert.deepEqual(await attached.result('consumed_a').all(), consumedA);
    assert.deepEqual(await attached.result('consumed_b').all(), consumedB);
    assert.equal(listings(setup.api).length, 3);
  });

testAdoptedWithRetainedFileCheck('retained two-source Join feeds an Events window and consumer', async (t, mode) => {
  const observations: Observation[] = [];
  const setup = await installation(t, {secondSource: true,
    ...(mode === undefined ? {retainedRelationOutput: true,
      observe(name, detail) { observations.push([name, detail]); }} : {}),
  });
  await setup.publish();
  const document = twoSourceEventsWindowProgram();
  const open = mode === undefined ? setup.open
    : await setup.adopt({githubPair: true, results: ['windowed', 'consumed']});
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
  if (mode === undefined) {
    assert.equal(observations.filter(([name]) =>
      name === 'acquisition_completed').length, 2);
    assertAcquisitionReleased(observations);
    const representations = observations.filter(([name]) =>
      name === 'computed').at(-1)?.[1].outputRepresentations;
    assert.ok(representations?.some(item => item.task === 2 &&
      item.representation === 'retained-file'));
    assert.ok(representations!.some(item =>
      item.representation === 'managed-local-memory'));
  }
  const reads = listings(setup.api).length;
  assert.equal(reads, 3);
  assert.deepEqual(listings(setup.api).map(request => request.variables.id),
    ['R_hello', 'R_hello', 'R_copy']);
  await close();
  const reopened = await open(mode === undefined ? undefined : mode === 'https' ? 'local' : 'https');
  const attached = await reopened.client.attach(run.ref);
  assert.deepEqual(attached.ref, run.ref);
  assert.deepEqual(await attached.result('windowed').all(), expected);
  assert.equal(listings(setup.api).length, reads);
});

testAdoptedWithRetainedFileCheck('mixed GitHub and DuckDB captures feed a retained Events window', async (t, mode) => {
  const observations: Observation[] = [];
  const setup = await installation(t, {mixedSource: true,
    ...(mode === undefined ? {retainedRelationOutput: true,
      observe(name, detail) { observations.push([name, detail]); }} : {}),
  });
  await setup.publish();
  const open = mode === undefined ? setup.open : await setup.adoptMixed(['windowed', 'consumed']);
  assert.ok(setup.duckdb);
  const provider = observeTwoSourceProvider(setup.duckdb, {mixed: mode === undefined
    ? join(setup.root, 'mixed-source.duckdb')
    : join(setup.root, 'state', 'mixed-source.duckdb')});
  t.after(() => provider.restore());
  const document = useDuckDBAsSecondSource(twoSourceEventsWindowProgram());
  document.id = 'github-duckdb-retained-events-window';
  document.stages[3].results.r.fields = ['number', 'left_title',
    'amount', 'window_start_ms', 'window_end_ms'];
  const wire = JSON.stringify(document);
  const {client, close} = await open(mode);
  const run = await client.startSource(wire, {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-duckdb-retained-events-window'})});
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
  if (mode === undefined) {
    assert.equal(observations.filter(([name]) =>
      name === 'acquisition_completed').length, 2);
    assertAcquisitionReleased(observations);
    const representations = observations.filter(([name]) =>
      name === 'computed').at(-1)?.[1].outputRepresentations;
    assert.ok(representations?.some(item => item.task === 2 &&
      item.representation === 'retained-file'));
    assert.ok(representations!.some(item =>
      item.representation === 'managed-local-memory'));
  }
  const providerReads = provider.snapshot().sourceReads;
  assert.ok(providerReads > 0);
  const githubReads = listings(setup.api).length;
  assert.equal(githubReads, 2);
  await client.close();
  await close();
  const reopened = await open(mode === undefined ? undefined : mode === 'https' ? 'local' : 'https');
  const attached = await reopened.client.attach(run.ref);
  assert.deepEqual(attached.ref, run.ref);
  assert.deepEqual(await attached.result('windowed').all(), expected);
  assert.equal(listings(setup.api).length, githubReads);
  assert.equal(provider.snapshot().sourceReads, providerReads);
});

test('retained two-source Events failure keeps cleanup for retry', async t => {
  let failClose = true;
  let failedCloseAttempts = 0;
  const closeFailure = new Error('FixtureEventsInputCloseFailed');
  let reachedClose: () => void;
  const firstClose = new Promise<void>(resolve => { reachedClose = resolve; });
  const observations: Observation[] = [];
  const setup = await installation(t, {retainedRelationOutput: true,
    secondSource: true,
    observe(name, detail) { observations.push([name, detail]); },
    faultInjection(name, detail) {
      if (name === 'acquisition_cleanup_started' && detail.task === 0) {
        reachedClose!();
        if (failClose) { failedCloseAttempts++; throw closeFailure; }
      }
    }});
  await setup.publish();
  const document = twoSourceEventsWindowProgram();
  document.id = 'github-two-source-events-failure';
  document.stages[3].steps.find(step => Object.hasOwn(step, 'filter'))!.filter =
    'clock_ms / (clock_ms - clock_ms) > 0';
  const {client, host} = await setup.open();
  const run = await client.startSource(JSON.stringify(document), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'github-two-source-events-failure'})});
  await firstClose;
  // The demanded arithmetic fails in the selected execution task before
  // publication. Its original Source holders still own cleanup and retry.
  assert.ok(observations.some(([name, detail]) =>
    name === 'dispatch_failed' && detail.code === 'CapturedRunExecutionFailed'),
  JSON.stringify(observations));
  const reads = listings(setup.api).length;
  await assert.rejects(host.close(), error => {
    assert.equal((error as HostFailure).code, 'ClientDispatchCleanupPending');
    assert.ok((error as HostFailure).failures?.some(failure =>
      failure.cleanup?.message === 'ClientSourceCleanupPending'));
    assert.ok((error as HostFailure).failures.every(failure => failure.cleanup?.errors === undefined));
    return true;
  });
  assert.ok(failedCloseAttempts >= 2);
  const pending = observations.filter(([name, detail]) =>
    name === 'acquisition_cleanup_started' && detail.task === 0);
  assert.ok(pending.length >= 2);
  assert.ok(pending.every(([, detail]) =>
    BigInt(detail.resourceUsage.heldBytes) > 0n));
  failClose = false;
  await host.close();
  assert.equal(listings(setup.api).length, reads);
  assert.equal(observations.filter(([name]) =>
    name === 'acquisition_started').length, 2);
  assertAcquisitionReleased(observations);
  assert.deepEqual(await carrierSnapshots(setup.root), []);
  const reopened = await setup.open();
  const attached = await reopened.client.attach(run.ref);
  const state = await attached.status();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  await assert.rejects(attached.result('windowed').all(),
    {code: 'ResultAccessDenied'});
  assert.equal(listings(setup.api).length, reads);
});

test('GitHub and DuckDB captures share one retained two-source owner',
  async t => {
    const observations: Observation[] = [];
    const setup = await installation(t, {retainedRelationOutput: true,
      mixedSource: true,
      observe(name, detail) { observations.push([name, detail]); }});
    await setup.publish();
    const provider = observeTwoSourceProvider(setup.duckdb!, {mixed:
      join(setup.root, 'mixed-source.duckdb')});
    t.after(() => provider.restore());
    const document = twoRowSourceProgram();
    document.id = 'github-duckdb-retained-join';
    useDuckDBAsSecondSource(document);
    document.stages[4].steps[0].select = ['number', 'amount'];
    document.stages[4].results.r.fields = ['number', 'amount'];
    const wire = JSON.stringify(document);
    const {client, close} = await setup.open();
    const submissionRef = client.newSubmission({nonce: 'github-duckdb-retained-join'});
    const run = await client.startSource(wire, {format: 'json',
      submissionRef});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    const joined = [{number: '1', left_title: 'Issue 1', amount: 100},
      {number: '5', left_title: 'Issue 5', amount: 500}];
    assert.deepEqual(await run.result('joined').all(), joined);
    assert.deepEqual(await run.result('consumed_a').all(),
      [{number: '1', left_title: 'Issue 1'},
        {number: '5', left_title: 'Issue 5'}]);
    assert.deepEqual(await run.result('consumed_b').all(),
      [{number: '1', amount: 100}, {number: '5', amount: 500}]);
    assert.equal(observations.filter(([name]) =>
      name === 'acquisition_completed').length, 2);
    assertAcquisitionReleased(observations);
    const providerReads = provider.snapshot().sourceReads;
    assert.ok(providerReads > 0, 'the selected DuckDB source performed physical I/O');
    const reads = listings(setup.api).length;
    assert.equal(reads, 2);
    const resent = await client.startSource(wire, {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, run.ref);
    assert.equal(listings(setup.api).length, reads);
    assert.equal(provider.snapshot().sourceReads, providerReads);
    const reversed = structuredClone(document);
    reversed.id = 'duckdb-github-retained-join';
    [reversed.stages[0], reversed.stages[1]] =
      [reversed.stages[1], reversed.stages[0]];
    const reverseRun = await client.startSource(JSON.stringify(reversed),
      {format: 'json', submissionRef: client.newSubmission({nonce: 'duckdb-github-retained-join'})});
    const reverseState = await reverseRun.wait();
    assert.equal(reverseState.status, 'succeeded', JSON.stringify(reverseState));
    assert.deepEqual(await reverseRun.result('joined').all(), joined);
    const reverseReads = provider.snapshot().sourceReads;
    assert.ok(reverseReads > providerReads);
    assert.equal(listings(setup.api).length, reads + 2);
    await client.close();
    await close();
    const reopened = await setup.open();
    const attached = await reopened.client.attach(run.ref);
    assert.deepEqual(await attached.result('joined').all(), joined);
    const reverseAttached = await reopened.client.attach(reverseRun.ref);
    assert.deepEqual(await reverseAttached.result('joined').all(), joined);
    assert.equal(listings(setup.api).length, reads + 2);
    assert.equal(provider.snapshot().sourceReads, reverseReads);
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

testAdopted('adopted GitHub and DuckDB join their original inputs and reopen cold', async (t, mode) => {
  const setup = await installation(t, {mixedSource: true});
  await setup.publish();
  const results = ['joined', 'consumed_a', 'consumed_b'];
  const open = await setup.adoptMixed(results);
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
});

for (const source of ['github', 'duckdb'] as const) {
  testAdopted(`adopted mixed Query refuses ${source} before either Source opens`, async (t, mode) => {
    const setup = await installation(t, {mixedSource: true});
    await setup.publish();
    const open = await setup.adoptMixed(['joined', 'consumed_a', 'consumed_b'], source);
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
    setup.state.answer = variables => ++page <= 2
      ? normal.handle({body: JSON.stringify({query: 'query ActqlIssues(',
        variables})})
      : {headers: {'x-ratelimit-remaining': '0',
        'x-ratelimit-reset': '1790000000'},
        body: {data: null, errors: [{type: 'RATE_LIMITED',
          message: 'API rate limit exceeded'}]}};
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

    // The Host's refused cooperative Source test observes the original first
    // capture and the refused second slot before and after their cleanup.
    assert.equal(cleanups.length, 1);
    assert.deepEqual(cleanups[0].ref, run.ref);
    const usage = cleanups[0].resourceUsage;
    assert.ok(usage);
    assertRunResourcesReleased(usage);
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

test('two-source row cleanup retries without reacquisition after a later failure',
  async t => {
    let failClose = true;
    let failedCloseAttempts = 0;
    const closeFailure = new Error('FixtureRowCaptureCloseFailed');
    let reachedClose: () => void;
    const firstClose = new Promise<void>(resolve => { reachedClose = resolve; });
    const observations: Observation[] = [];
    const setup = await installation(t, {retainedRelationOutput: true,
      secondSource: true,
      observe(name, detail) { observations.push([name, detail]); },
      faultInjection(name, detail) {
        if (name === 'acquisition_cleanup_started' && detail.task === 0) {
          reachedClose!();
          if (failClose) { failedCloseAttempts++; throw closeFailure; }
        }
      }});
    await setup.publish();
    const normal = graphqlRoute(() => ({...setup.state, answer: undefined}));
    let page = 0;
    const responseBytes: number[] = [];
    setup.state.answer = variables => {
      const response = ++page <= 2
        ? normal.handle({body: JSON.stringify({query: 'query ActqlIssues(',
          variables})}) as GraphQLReply
        : {headers: {'x-ratelimit-remaining': '0',
          'x-ratelimit-reset': '1790000000'},
          body: {data: null, errors: [{type: 'RATE_LIMITED',
            message: 'API rate limit exceeded'}]}};
      const body = JSON.stringify(response.body);
      responseBytes.push(Buffer.byteLength(body));
      return {...response, body};
    };
    const {client, host} = await setup.open();
    const run = await client.startSource(JSON.stringify(twoRowSourceProgram()),
      {format: 'json', submissionRef: client.newSubmission({nonce: 'github-two-source-cleanup-retry'})});
    await firstClose;
    const beforeRetry = listings(setup.api).length;
    await assert.rejects(host.close(), error => {
      assert.equal((error as HostFailure).code, 'ClientDispatchCleanupPending');
      assert.ok((error as HostFailure).failures?.some(failure =>
        failure.cleanup?.message === 'ClientSourceCleanupPending'));
      // Public diagnostics retain inert text, never nested original failures.
      assert.ok((error as HostFailure).failures.every(failure => failure.cleanup?.errors === undefined));
      return true;
    });
    assert.ok(failedCloseAttempts >= 2);
    const pending = observations.filter(([name, detail]) =>
      name === 'acquisition_cleanup_started' && detail.task === 0);
    assert.ok(pending.length >= 2);
    assert.ok(pending.every(([, detail]) => BigInt(detail.resourceUsage.heldBytes) > 0n));
    const transferred = responseBytes.reduce((sum, bytes) => sum + BigInt(bytes), 0n);
    assert.ok(pending.every(([, detail]) =>
      BigInt(detail.resourceUsage.transferredBytes) === transferred));
    failClose = false;
    await host.close();
    assert.equal(listings(setup.api).length, beforeRetry);
    const completed = observations.filter(([name, detail]) =>
      name === 'acquisition_cleanup_completed' && detail.task === 0);
    assert.equal(completed.length, 1);
    assert.equal(BigInt(completed[0][1].resourceUsage.transferredBytes), transferred);
    assert.equal(responseBytes.length, 3);
    // This event retires task zero only. Its sibling and the same Request's
    // preparation can still own reservations until dispatch cleanup below.
    for (const key of ['reservedTransferBytes', 'heldBytes']) {
      assert.equal(completed[0][1].resourceUsage[key], '0', key);
    }
    assert.equal(observations.filter(([name]) => name === 'acquisition_started').length, 2);
    assertAcquisitionReleased(observations);
    const reopened = await setup.open();
    const state = await (await reopened.client.attach(run.ref)).status();
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
  });

test('two-source cancellation retains the first row capture until stop and cleanup',
  async t => {
    let reachedFirst: (detail: Detail) => void;
    const firstCompleted = new Promise<Detail>(resolve => { reachedFirst = resolve; });
    let releaseFirst: () => void;
    const pause = new Promise<void>(resolve => { releaseFirst = resolve; });
    const observations: Observation[] = [];
    // Register the pause release before installation cleanup, including on assertion failure.
    t.after(() => releaseFirst!());
    const setup = await installation(t, {retainedRelationOutput: true,
      secondSource: true,
      observe(name, detail) { observations.push([name, detail]); },
      faultInjection(name, detail) {
        if (name === 'acquisition_completed' && detail.task === 0) {
          reachedFirst!(detail);
          return pause;
        }
      }});
    await setup.publish();
    const {client, host} = await setup.open();
    const document = JSON.stringify(twoRowSourceProgram());
    const run = await client.startSource(document, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'github-two-source-cancel'})});
    // The awaited fault boundary owns the pause. Best-effort diagnostics may
    // be delivered later and are not a synchronization barrier.
    const firstUsage = (await firstCompleted).resourceUsage;
    assert.equal(firstUsage?.holdings, '1');
    assert.notEqual(firstUsage?.heldBytes, '0');
    await run.cancel();
    releaseFirst!();
    const state = await run.wait();
    assert.equal(state.status, 'cancelled', JSON.stringify(state));
    assert.equal(state.result_available, false);
    await assert.rejects(run.result('joined').all(), {code: 'ResultAccessDenied'});
    // A terminal Run observation can precede owner retirement. Await the
    // original Host close before asserting physical capture cleanup.
    await host.close();
    assert.equal(observations.filter(([name]) => name === 'acquisition_started').length, 1);
    assert.equal(observations.filter(([name]) => name === 'acquisition_cleanup_completed').length, 1);
    assertAcquisitionReleased(observations);
    assert.equal(listings(setup.api).length, 2);
  });

test('two-source Join cancellation waits for Compute stop before input cleanup',
  {timeout: 30000}, async t => {
    let reachedAdvance: (detail: Detail) => void;
    const advanced = new Promise<Detail>(resolve => { reachedAdvance = resolve; });
    let releaseAdvance: () => void;
    const pause = new Promise<void>(resolve => { releaseAdvance = resolve; });
    let paused = false;
    const observations: Observation[] = [];
    const setup = await installation(t, {retainedRelationOutput: true,
      secondSource: true,
      observe(name, detail) { observations.push([name, detail]); },
      faultInjection(name, detail) {
        if (name === 'local_compute_advanced' && detail.task === 2 &&
            BigInt(detail.progress) > 0n && !paused) {
          paused = true;
          reachedAdvance!(detail);
          return pause;
        }
      }});
    t.after(() => releaseAdvance!());
    const rows = Array.from({length: 100}, (_, index) =>
      ({number: index + 1}));
    setup.state.repositories.get('R_hello')!.issues = rows;
    setup.state.repositories.get('R_copy')!.issues = rows.map(({number}) =>
      ({number, title: `Copy ${number}`}));
    setup.state.pageSize = 100;
    await setup.publish();
    const {client} = await setup.open();
    const document = JSON.stringify(twoRowSourceProgram());
    const submissionRef = client.newSubmission({nonce: 'github-two-source-join-in-flight-cancel'});
    const run = await client.startSource(document, {format: 'json',
      submissionRef});
    const first = await Promise.race([
      advanced.then(detail => ({kind: 'advance' as const, detail})),
      run.wait().then(state => ({kind: 'terminal' as const, state})),
    ]);
    assert.equal(first.kind, 'advance', JSON.stringify({first,
      observationNames: observations.map(([name]) => name)}));
    const advance = first.detail;
    assert.ok(BigInt(advance.work) > 0n);
    assert.equal(observations.filter(([name]) =>
      name === 'acquisition_completed').length, 2);
    const reads = listings(setup.api).length;
    await run.cancel();
    assert.equal(observations.filter(([name]) =>
      name === 'acquisition_cleanup_started').length, 0);
    releaseAdvance!();
    const state = await run.wait();
    assert.equal(state.status, 'cancelled', JSON.stringify(state));
    assert.equal(state.control!.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    for (const name of ['joined', 'consumed_a', 'consumed_b']) {
      assert.equal(state.result_availability[name].state, 'unavailable');
      await assert.rejects(run.result(name).all(),
        {code: 'ResultAccessDenied'});
    }
    assert.equal(observations.filter(([name]) =>
      name === 'acquisition_cleanup_completed').length, 2);
    assertAcquisitionReleased(observations);
    assert.deepEqual(await carrierSnapshots(setup.root), []);
    const resent = await client.startSource(document, {format: 'json',
      submissionRef});
    assert.deepEqual(resent.ref, run.ref);
    assert.equal(listings(setup.api).length, reads);
  });

async function verifyLostRetainedStoreAcknowledgement(t: TestContext, phase: string, event: string) {
  const observations: Observation[] = [];
  let accepted;
  let faultCalls = 0;
  const setup = await installation(t, {retainedRelationOutput: true,
    secondSource: true,
    observe(name, detail) { observations.push([name, detail]); },
    faultInjection(name, detail) {
      if (name === event) {
        faultCalls++;
        accepted = detail;
        throw new Error(`FixtureRetained${phase}AcknowledgementLost`);
      }
    }});
  await setup.publish();
  const {client} = await setup.open();
  const document = JSON.stringify(twoRowSourceProgram());
  const submissionRef = client.newSubmission({nonce: `github-two-source-store-${phase}-failure`});
  const run = await client.startSource(document, {format: 'json',
    submissionRef});
  const state = await run.wait();
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  assert.equal(faultCalls, 1);
  assert.ok((accepted!.admittedWriteBytes ?? accepted!.sealedBytes) > 0);
  assert.ok(accepted!.reservedBytes > 0);
  for (const name of ['joined', 'consumed_a', 'consumed_b']) {
    assert.equal(state.result_availability[name].state, 'unavailable');
    await assert.rejects(run.result(name).all(),
      {code: 'ResultAccessDenied'});
  }
  assert.equal(observations.filter(([name]) =>
    name === 'acquisition_completed').length, 2);
  assert.equal(observations.filter(([name]) =>
    name === 'acquisition_cleanup_completed').length, 2);
  assertAcquisitionReleased(observations);
  assert.deepEqual(await carrierSnapshots(setup.root), []);
  const reads = listings(setup.api).length;
  const resent = await client.startSource(document, {format: 'json',
    submissionRef});
  assert.deepEqual(resent.ref, run.ref);
  assert.equal(listings(setup.api).length, reads);
  assert.equal(faultCalls, 1);
}

for (const [phase, event] of [
  ['append', 'local_retained_output_appended'],
  ['finalize', 'local_retained_output_sealed'],
]) {
  test(`two-source retained Join reclaims a lost Store ${phase} acknowledgement`,
    t => verifyLostRetainedStoreAcknowledgement(t, phase, event));
}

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
    await setup.publish();
    const seen = setup.api.seen().length;
    const open = await setup.adopt({selectedSite: {...setup.site, repo: 'hello-renamed'}});
    await assert.rejects(open(mode), githubStartupRefusal('GitHubRepositoryBindingChanged'));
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
