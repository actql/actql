import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {connect} from '@actql/node';
import {checked} from '../../../host-common/runtime-result.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {slackListTransportFixture, userListReadLimits} from './user-list-read.fixture.mjs';

const local = new URL('.', import.meta.resolve('@actql/local-node'));
const packageRuntime = new URL('_build/local-runtime/', local);
const connectorId = 'workspace';
const resources = ['users', 'channels', 'conversations'] as const;
const digest = (text: string) => 'sha256:' + createHash('sha256').update(text).digest('hex');
const opaque = 'opaque+/= e\u0301';

function program(resource: typeof resources[number], id = `read-${resource}`) {
  return JSON.stringify({version: 'actql/0.1', id, stages: [{id: 'read',
    inputs: {entries: {connector: connectorId, resource}},
    steps: [{select: ['id', 'name'], as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['id', 'name']}}}],
  results: {rows: {from: {stage: 'read', result: 'rows'}}}});
}

async function environmentWire() {
  const [common, slack, publication, base] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('_build/js/release/build/connectors/slack/host_node/host_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
  ]);
  const views = (slack.slackListDeclarations() as readonly (readonly [string, string])[])
    .map(([resource, resource_kind]) => {
      const schema_wire = checked(slack.slackListSchemaWire(resource, 4096, 1000, 16)) as string;
      return {resource, resource_kind, schema_wire, schema_cid: digest(schema_wire),
        facts_wire: checked(slack.slackListRelationFactsWire(resource)) as string};
    });
  assert.deepEqual(views.map(view => view.resource), resources);
  const declaration = checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, 'slack', 'slack/0.1', JSON.stringify({views}), undefined));
  return publication.rowSourceCheckEnvironment(base.trimEnd(),
    JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration))).wire as string;
}

test('adopted Slack lists share workspace observation and refuse a foreign workspace with zero list sends', async t => {
  const environment = await environmentWire();
  const fixture = await slackListTransportFixture(t, 'channel', []);
  fixture.state.beforeResponse = (request, response) => {
    assert.equal(request.headers.authorization, 'Bearer ' + fixture.state.secret);
    const target = new URL(request.url!, fixture.scope.resourceOrigin);
    if (target.pathname === '/api/auth.test') return;
    let page;
    if (target.pathname === '/api/users.list') {
      const cursor = target.searchParams.get('cursor');
      assert(cursor === null || cursor === opaque);
      page = {members: cursor === null ? [] : [{id: 'U1', name: 'member'}],
        response_metadata: {next_cursor: cursor === null ? opaque : ''}};
    } else {
      assert.equal(target.pathname, '/api/conversations.list');
      const types = target.searchParams.get('types');
      assert(types === 'public_channel,private_channel' || types === 'public_channel,private_channel,mpim,im');
      assert.equal(target.searchParams.get('exclude_archived'), 'false');
      page = {channels: types.endsWith(',im') ?
        [{id: 'D1', is_im: true, user: 'U1'}] : [{id: 'C1', name: 'channel'}],
      response_metadata: {next_cursor: null}};
    }
    response.writeHead(200, {'content-type': 'application/json'});
    response.end(JSON.stringify({ok: true, ...page}));
  };
  const directory = join(fixture.root, 'adopted');
  const siteFile = 'slack-site.json';
  const credentialSecretPath = join(fixture.root, 'provider-secret');
  await writeFile(credentialSecretPath, fixture.state.secret, {mode: 0o600, flag: 'wx'});
  const {maxRows, maxTotalRows, pageSize, ...limits} = userListReadLimits;
  await adoptHttpsSiteForTest({directory, artifactDirectory: fileURLToPath(packageRuntime), environment,
    realization: 'row-source-acquired', sourceConnection: 'slack:workspace',
    resources, results: ['rows'], siteFile,
    profile: {version: 'actql-installed-slack-list-source/0.1', connectorId,
      workspaceId: fixture.workspaceId, siteProfilePath: join(directory, 'source', siteFile),
      accountConfigurationWire: JSON.stringify({version: 'actql-execution-account-config/0.1',
        account_id: 'installed', entries: [{entry_id: 'regular-lists', outcome: 'allow',
          principal: {any_of: ['operator']}, connection: {any_of: ['slack:workspace']},
          resource: {any_of: resources.toSorted()}, operation: {any_of: ['read']}, exclusions: []}]}),
      limits: {...limits, maxRows: maxTotalRows,
        perPage: Math.min(maxRows, pageSize), maxRequests: limits.maxPages + 1, maxRequestBytes: 2,
        maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128, maxCaBytes: 16384}},
    site: {version: 'actql-installed-slack-site/0.1', apiOrigin: fixture.scope.resourceOrigin,
      credentialAuthorityId: 'installed-slack', credentialKeyId: 'key', credentialSecretPath,
      credentialPrivateKeyPath: join(fixture.root, 'credential-authority.key'), environment: 'test',
      journalRoot: join(fixture.root, 'credential-journal'), namespaceId: 'installed-slack',
      siteGeneration: 1, siteKey: 'installed-slack', caPath: join(fixture.root, 'server.crt')}});
  await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
  const expected = {users: [{id: 'U1', name: 'member'}],
    channels: [{id: 'C1', name: 'channel'}], conversations: [{id: 'D1', name: null}]};
  for (const resource of resources) {
    const start = fixture.state.requests.length;
    const run = await client.startSource(program(resource), {format: 'json'});
    const terminal = await run.wait({signal: AbortSignal.timeout(20_000)});
    assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
    assert.deepEqual(await run.result('rows').all(), expected[resource]);
    const [observation, ...pages] = fixture.state.requests.slice(start);
    assert.equal(observation?.method, 'POST');
    assert.equal(observation.path, '/api/auth.test');
    assert.equal(observation.body.toString(), '{}');
    assert.equal(pages.length, resource === 'users' ? 2 : 1);
    assert(pages.every(request => request.method === 'GET'));
  }

  fixture.state.identity = {ok: true, team_id: 'T-foreign', user_id: 'U-bot'};
  const start = fixture.state.requests.length;
  const submissionRef = client.newSubmission();
  const input = program('users', 'foreign-workspace');
  const run = await client.startSource(input, {format: 'json', submissionRef});
  const terminal = await run.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(terminal.status, 'failed', JSON.stringify(terminal));
  assert.deepEqual(terminal.terminal_error,
    {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'Run ended before publication'});
  assert.equal(terminal.control?.physical_stop, 'confirmed');
  assert.equal(terminal.result_available, false);
  assert.deepEqual(fixture.state.requests.slice(start).map(({method, path}) => [method, path]),
    [['POST', '/api/auth.test']]);
  const replay = await client.startSource(input, {format: 'json', submissionRef});
  assert.deepEqual(replay.ref, run.ref);
  assert.deepEqual((await replay.status()).terminal_error, terminal.terminal_error);
  assert.equal(fixture.state.requests.length, start + 1);
});
