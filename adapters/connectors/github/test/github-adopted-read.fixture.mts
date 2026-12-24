import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createRequire} from 'node:module';
import {generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {RunReference, RunState} from '@actql/sdk';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {graphqlRoute} from './github-graphql.fixture.mjs';
import {githubSourceFixtureClose} from './github-standard-host-cleanup.fixture.mjs';

const consumer = process.env.ACTQL_TEST_GITHUB_CONSUMER;
assert(consumer, 'Select the installed Native and Node consumer');
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(binary, 'Select the installed Native client');
const runtime = dirname(dirname(binary));
const installed = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(installed('@actql/local-node')));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(installed('@actql/node')).href);
const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
const invoke = promisify(execFile);
const connectorId = 'fixture-repository';
const connection = `github:${connectorId}`;
const publicationFile = 'github-publication.json';
const fixtureSecret = 'fixture-only-token';
const siteFile = 'github-site.json';
const fields = ['node_id', 'title', 'labels'];
const rows = [
  {node_id: 'I_7', title: 'First', labels: ['red', 'blue']},
  {node_id: 'I_8', title: 'Second', labels: []},
];
const program = JSON.stringify({
  version: 'actql/0.1', id: 'adopted-github-issues', stages: [{
    id: 'scan', inputs: {issues: {connector: connectorId, resource: 'issues'}},
    steps: [{filter: "state = 'open'", as: 'open'}, {select: fields, as: 'selected'}],
    results: {issues: {from: 'selected', fields}},
  }], results: {main: {from: {stage: 'scan', result: 'issues'}}},
});

async function githubEnvironment() {
  const packageUrl = '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
  const common: Readonly<{
    clientProgramRowSourceRestoreRelationDeclaration(connectorId: string, registration: string,
      revision: string, views: string, expectedCatalogCid: undefined): unknown;
    clientProgramRowSourceDeclarationJson(declaration: unknown): string;
  }> = await import(new URL(packageUrl, local).href);
  const publication: typeof import('../../../host-node/installed-row-source-environment.mjs') =
    await import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href);
  const views = await readFile(new URL('src/connectors/github/source-views.json', local), 'utf8');
  const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
  const declaration = checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, 'github', 'github/0.1', views, undefined));
  const original = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration));
  assert.equal(typeof original.catalog_cid, 'string');
  return {environment: publication.rowSourceCheckEnvironment(base.trimEnd(), original).wire,
    catalogCid: original.catalog_cid};
}

const scenarios = ['success', 'quota-on-first-reply', 'quota-on-child', 'host-request-limit'] as const;
type Scenario = typeof scenarios[number];
const exhaustedQuota = {'x-ratelimit-remaining': '0', 'x-ratelimit-reset': '1790000000'};
async function adopt(t: TestContext, scenario: Scenario) {
  const repository = {databaseId: 1296269, nameWithOwner: 'octo/hello', issues: [
    {number: 7, title: 'First', labels: ['red', 'blue']},
    {number: 8, title: 'Second'},
  ]};
  const base = graphqlRoute(() => ({repositories: new Map([['R_original', repository]]),
    names: new Map([['octo/hello', 'R_original']]), pageSize: 1, fieldPageSize: 1}));
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: 'Bearer ' + fixtureSecret}, routes: [{
    ...base,
    async handle(exchange) {
      assert(exchange.authorized);
      const reply = await base.handle(exchange);
      const {query} = JSON.parse(exchange.body);
      if (scenario === 'quota-on-first-reply' && query.startsWith('query ActqlIssues(')) {
        return {status: 200, headers: exhaustedQuota, body: {data: null,
          errors: [{type: 'RATE_LIMITED', message: 'API rate limit exceeded'}]}};
      }
      if (scenario === 'quota-on-child' && query.startsWith('query ActqlIssueLabels(')) {
        return {...reply, headers: exhaustedQuota};
      }
      return reply;
    },
  }]});
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-adopted-github-read-',
    label: 'Adopted GitHub read'});
  t.after(() => scratch.close());
  const directory = join(scratch.path, 'host');
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'secret');
  const key = generateKeyPairSync('ed25519').privateKey;
  await writeFile(credentialPrivateKeyPath, key.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  await writeFile(credentialSecretPath, fixtureSecret, {mode: 0o600});
  const {environment, catalogCid} = await githubEnvironment();
  const site = {
    version: 'actql-installed-github-site/0.1', apiOrigin: provider.origin, owner: 'octo', repo: 'hello',
    namespaceId: 'github-fixture', environment: 'test', siteKey: 'github-read', siteGeneration: 1,
    credentialAuthorityId: 'github-fixture', credentialKeyId: 'issuer', credentialPrivateKeyPath,
    credentialSecretPath, caPath: provider.caPath, journalRoot: join(scratch.path, 'credential-journal'),
  };
  const profile = {
    version: 'actql-installed-github-source/0.1', connectorId,
    siteProfilePath: join(directory, 'source', siteFile),
    publicationPath: join(directory, 'source', publicationFile),
    accountConfigurationWire: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'github-source-fixture', entries: [{entry_id: 'read-issues', outcome: 'allow',
        principal: {any_of: ['operator']}, connection: {any_of: [connection]},
        resource: {any_of: ['issues']}, operation: {any_of: ['read']}, exclusions: []}]}),
    // Leave room for the second listing and for an additional physical request.
    // The negative cases must stop because of quota, not these capacities.
    limits: {maxResponseBytes: 65_536, maxTotalResponseBytes: 262_144,
      maxNodes: 4_096, maxDepth: 32, maxRows: 3, maxPages: 3,
      maxRequests: scenario === 'host-request-limit' ? 2 : 4,
      perPage: 1, maxRequestBytes: 16_384, maxSubjects: 3,
      maxCursorBytes: 3_072, maxIdentityBytes: 65_536, maxTargetBytes: 1_024,
      maxValueNodes: 4_096, maxValueTextBytes: 65_536,
      maxRowsWireBytes: 65_536, maxRowsWireNodes: 4_096, maxRowsWireDepth: 32,
      maxDeclarationBytes: 12_288, maxDeclarationNodes: 16_384, maxSecretBytes: 128, maxCaBytes: 16_384},
  };
  const publication = {version: 'actql-github-publication/0.1', connectorId, catalogCid, apiOrigin: provider.origin,
    owner: 'octo', repo: 'hello', repository: {id: repository.databaseId, node_id: 'R_original'}};
  const account = await adoptHttpsSiteForTest({directory, profile, site, siteFile, environment, artifactDirectory: runtime,
    sourceConnection: connection, resources: ['issues'], results: ['main'], sourceInOperatorConfig: true, realization: 'row-source-acquired',
    async prepareOperator(source) {
      await writeFile(join(source, publicationFile), canonicalJson(publication));
      const path = join(source, 'config.json');
      const config = JSON.parse(await readFile(path, 'utf8'));
      config.native.local.installation_files.push(publicationFile);
      config.native.local.installation_files.sort();
      await writeFile(path, canonicalJson(config));
    }});
  return {directory, configuration: join(directory, 'source'), provider, scratch, account};
}

const modes = ['local', 'https'] as const;

async function openClient(mode: typeof modes[number], directory: string, account: Uint8Array, root: string) {
  if (mode === 'local') {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    return {client, close: () => client.close()};
  }
  const tlsRoot = join(root, 'https-host');
  await mkdir(tlsRoot);
  const {key, cert, ca} = await fixtureCertificates(tlsRoot);
  const token = 'fixture-client-token';
  const before = getCACertificates('default');
  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(installed('@actql/local-node/http-host')).href);
  const host = await openInstalledRemoteHttpHost({directory, authenticate: header => header === `Bearer ${token}`
    ? 'operator' : undefined, authorization: {
    principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
    currentAccount: principal => principal === 'operator' ? account : undefined,
  }});
  const server = createServer({key, cert}, host.handler);
  const closeHost = githubSourceFixtureClose(server, host);
  try {
    const ready = once(server, 'listening');
    server.listen(0, '127.0.0.1');
    await ready;
    const address = server.address();
    assert(address !== null && typeof address !== 'string');
    setDefaultCACertificates([...before, ca.toString('utf8')]);
    const client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`, token, durability: 'durable'});
    return {client, close: async () => {
      try {await client.close();}
      finally {
        try {await closeHost();}
        finally {setDefaultCACertificates(before);}
      }
    }};
  } catch (error) {
    try {
      if (server.listening) await closeHost();
      else await host.close();
    } finally {setDefaultCACertificates(before);}
    throw error;
  }
}

for (const {mode, scenario} of modes.flatMap(mode => scenarios.map(scenario => ({mode, scenario})))) {
  test(`Adopted GitHub issues ${scenario} retains the original published repository (${mode})`, async t => {
    const [nativeArtifact, sdkArtifact] = await Promise.all([
      readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
      readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
    ]);
    assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
    assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
    const {directory, configuration, provider, scratch, account} = await adopt(t, scenario);
    const {client, close} = await openClient(mode, directory, account, scratch.path);
    const submissionRef = client.newSubmission({nonce: `github-${scenario}-${mode}`});
    let ref: RunReference;
    let state: RunState;
    try {
      assert.equal(provider.seen().length, 0);
      const run = await client.startSource(program, {format: 'json', submissionRef});
      ref = run.ref;
      state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assert.equal(state.control?.physical_stop, 'confirmed');
      if (scenario === 'success') {
        assert.equal(state.status, 'succeeded');
        assert.equal(state.result_available, true);
        assert.deepEqual(await run.result('main').all(), rows);
      } else {
        assert.equal(state.status, 'failed', JSON.stringify(state));
        if (scenario === 'host-request-limit') {
          assert.deepEqual(state.terminal_error, {
            code: 'ACTQL_E_EXECUTION_LIMIT', message: 'Source read exceeded its request limit',
          });
        } else {
          assert.deepEqual(state.terminal_error, {
            code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'Run ended before publication',
          });
        }
        assert.equal(state.result_available, false);
        await assert.rejects(run.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      }
    } finally {await close();}
    const expected = scenario === 'success' ? ['ActqlIssues', 'ActqlIssueLabels', 'ActqlIssues']
      : scenario === 'quota-on-first-reply' ? ['ActqlIssues'] : ['ActqlIssues', 'ActqlIssueLabels'];
    const readRequests = () => provider.seen().map(({body, method, path, authorized}) => {
      assert(authorized);
      assert.equal(method, 'POST');
      assert.equal(path, '/graphql');
      const {query, variables} = JSON.parse(body);
      assert.equal(variables.id, 'R_original');
      if (query.startsWith('query ActqlIssueLabels(')) assert.equal(variables.number, 7);
      return /^query (\w+)\(/u.exec(query)?.[1];
    });
    assert.deepEqual(readRequests(), expected);
    const submission = 'sdk-submission.json';
    const reference = 'sdk-run.json';
    await Promise.all([
      writeFile(join(configuration, submission), JSON.stringify(submissionRef), {flag: 'wx'}),
      writeFile(join(configuration, reference), JSON.stringify(ref), {flag: 'wx'}),
    ]);
    const native = (...args: string[]) => {
      const call = invoke(process.execPath, [cli, '--mode', 'local', '--config-root', configuration,
        '--config-file', 'config.json', ...args], {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});
      assert(call.child.pid !== undefined);
      assert.notEqual(call.child.pid, process.pid);
      return call;
    };
    const lookup = JSON.parse((await native('lookup-submission', '--submission-ref-file', submission)).stdout);
    assert.equal(lookup.phase, 'ready');
    assert.deepEqual(lookup.ref, ref);
    const input = ['--ref-file', reference, '--submission-ref-file', submission];
    const cold = JSON.parse((await native('status', ...input, '--json')).stdout);
    assert.deepEqual(cold.ref, ref);
    assert.equal(cold.state.run_id, state.run_id);
    assert.equal(cold.state.status, state.status);
    assert.equal(cold.state.control?.physical_stop, 'confirmed');
    assert.equal(cold.state.result_available, state.result_available);
    assert.deepEqual(cold.state.terminal_error, state.terminal_error);
    const delivery = native('read', ...input, '--result-name', 'main', '--attempt-id', 'github-sdk-cold-read',
      '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
    if (scenario === 'success') {
      assert.deepEqual((await delivery).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
    } else {
      await assert.rejects(delivery, {code: 1, stdout: ''});
    }
    assert.deepEqual(readRequests(), expected);
    t.diagnostic(JSON.stringify({mode, scenario, runId: state.run_id, terminalCode: state.terminal_error?.code,
      physicalStop: state.control?.physical_stop, sends: expected.length, coldSends: 0}));
    scratch.passed();
  });
}
