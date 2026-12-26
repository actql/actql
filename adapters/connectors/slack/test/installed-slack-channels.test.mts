import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {connect} from '@actql/node';
import {getSubmissionOutcome, type Client} from '@actql/sdk';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {slackListAdoptionFixture, type SlackListResource} from './adopted-slack-list.fixture.mjs';

async function adoptList(t: TestContext, resource: SlackListResource, deny = false) {
  const fixture = await slackListAdoptionFixture(t, resource);
  await adoptHttpsSiteForTest({directory: fixture.directory, profile: fixture.profile,
    environment: fixture.environment, site: fixture.site, siteFile: fixture.siteFile,
    realization: 'row-source-acquired', sourceConnection: 'slack:workspace',
    resources: [resource], results: ['rows'],
    ...(deny ? {prepareOperator: async directory => {
      const path = join(directory, 'account.json');
      const account = JSON.parse(await readFile(path, 'utf8'));
      const source = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'vendor-0-read');
      assert(source);
      source.outcome = 'deny';
      await writeFile(path, canonicalJson(account));
    }} : {}),
  });
  return fixture;
}

async function assertDenied(client: Client, source: string, code: string) {
  const submissionRef = client.newSubmission();
  let original;
  await assert.rejects(client.startSource(source, {format: 'sql', submissionRef}), error => {
    original = getSubmissionOutcome(error);
    assert.partialDeepStrictEqual(original, {kind: 'preparation_failed', problem: {code}, submissionRef});
    return true;
  });
  assert.deepEqual(await client.lookupSubmission(submissionRef), original);
}

test('adopted Slack channels publish exact typed rows under their separate resource', async t => {
  for (const format of ['sql', 'aql'] as const) {
    const f = await adoptList(t, 'channels');
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory: f.directory}});
    const selection = 'id, name, member_count, created';
    const source = format === 'sql'
      ? `SELECT ${selection} FROM slack.channels ORDER BY id |> RESULT rows`
      : `FROM slack.channels |> SELECT ${selection} |> ORDER BY id |> RESULT rows`;
    const run = await client.startSource(source, {format});
    const state = await run.wait({signal: AbortSignal.timeout(20_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await run.result('rows').all(), [
      {id: 'C1', name: 'one', member_count: '2', created: '1970-01-01T00:00:00.000Z'},
      {id: 'C2', name: 'two', member_count: '3', created: '1970-01-01T00:00:01.000Z'},
    ]);
    assert.deepEqual(f.state.requests.map(({method, path}) => [method, path]), [
      ['POST', '/api/auth.test'],
      ['GET', '/api/conversations.list?types=public_channel%2Cprivate_channel&exclude_archived=false&limit=10'],
      ['GET', '/api/conversations.list?types=public_channel%2Cprivate_channel&exclude_archived=false&limit=10&cursor=opaque%2B%2F%3D%20cursor'],
    ]);
  }
});

test('adopted Slack conversations publish DM rows under their own read access', async t => {
  const f = await adoptList(t, 'conversations');
  f.state.pages = [{ok: true, channels: [
    {id: 'D1', is_im: true, user: 'U1'},
    {id: 'G1', is_mpim: true},
  ], response_metadata: {next_cursor: ''}}];
  await using client = await connect({mode: 'local', owner: 'local', installation: {directory: f.directory}});
  await assertDenied(client, 'SELECT id FROM slack.channels |> RESULT rows', 'ACTQL_E_ACCOUNT_NO_MATCH');
  assert.deepEqual(f.state.requests, []);
  const run = await client.startSource(
    "SELECT id, kind, user FROM slack.conversations WHERE kind IN ('im', 'mpim') ORDER BY id |> RESULT rows",
    {format: 'sql'});
  const state = await run.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.deepEqual(await run.result('rows').all(), [
    {id: 'D1', kind: 'im', user: 'U1'}, {id: 'G1', kind: 'mpim', user: null},
  ]);
  assert.deepEqual(f.state.requests.map(({method, path}) => [method, path]), [
    ['POST', '/api/auth.test'],
    ['GET', '/api/conversations.list?types=public_channel%2Cprivate_channel%2Cmpim%2Cim&exclude_archived=false&limit=10'],
  ]);
});

test('adopted Slack channel Account denial refuses before the credential or physical send', async t => {
  const f = await adoptList(t, 'channels', true);
  await using client = await connect({mode: 'local', owner: 'local', installation: {
    directory: f.directory, resolveSourceSecret: async () => {f.state.resolutions++; return f.state.secret;},
  }});
  await assertDenied(client, 'SELECT id FROM slack.channels |> RESULT rows', 'ACTQL_E_ACCOUNT_DENIED');
  assert.deepEqual(f.state.requests, []);
  assert.equal(f.state.resolutions, 0);
});

test('adopted Slack channel and conversation scope refusals do not retry or publish', async t => {
  for (const resource of ['channels', 'conversations'] as const) {
    const f = await adoptList(t, resource);
    f.state.pages = [{ok: false, error: 'missing_scope'}];
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory: f.directory}});
    const run = await client.startSource(`SELECT id FROM slack.${resource} |> RESULT rows`, {format: 'sql'});
    const state = await run.wait({signal: AbortSignal.timeout(20_000)});
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    const types = resource === 'channels' ? 'public_channel,private_channel' : 'public_channel,private_channel,mpim,im';
    assert.deepEqual(f.state.requests.map(({method, path}) => [method, path]), [
      ['POST', '/api/auth.test'],
      ['GET', `/api/conversations.list?types=${encodeURIComponent(types)}&exclude_archived=false&limit=10`],
    ]);
  }
});
