import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {connect} from '@actql/node';
import type {Client} from '@actql/sdk';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {slackListAdoptionFixture} from './adopted-slack-list.fixture.mjs';

const parameterDeclarations = {count: {type: 'int64'}, skip: {type: 'int64', nullable: true}};
const text = (format: 'sql' | 'aql') => format === 'sql'
  ? 'SELECT id, name FROM slack.channels WHERE TRUE ORDER BY member_count DESC LIMIT @count OFFSET @skip |> RESULT rows'
  : 'FROM slack.channels |> WHERE TRUE |> ORDER BY member_count DESC |> LIMIT @count OFFSET @skip |> SELECT id, name |> RESULT rows';

async function adoptChannels(t: TestContext) {
  const fixture = await slackListAdoptionFixture(t, 'channels');
  await adoptHttpsSiteForTest({directory: fixture.directory, profile: fixture.profile,
    environment: fixture.environment, site: fixture.site, siteFile: fixture.siteFile,
    realization: 'row-source-acquired', sourceConnection: 'slack:workspace',
    resources: ['channels'], results: ['rows']});
  return fixture;
}

async function assertLimitedRows(client: Client, format: 'sql' | 'aql',
  parameters: NonNullable<Parameters<Client['startSource']>[1]>['parameters'],
  declarations: Record<string, unknown>) {
  const run = await client.startSource(text(format), {
    format, parameters, parameterDeclarations: declarations,
  });
  const state = await run.wait({signal: AbortSignal.timeout(20_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.deepEqual(await run.result('rows').all(), [{id: 'C2', name: 'two'}]);
}

function assertOriginalScan(fixture: Awaited<ReturnType<typeof adoptChannels>>) {
  assert.deepEqual(fixture.state.requests.map(({method, path}) => [method, path]), [
    ['POST', '/api/auth.test'],
    ['GET', '/api/conversations.list?types=public_channel%2Cprivate_channel&exclude_archived=false&limit=10'],
    ['GET', '/api/conversations.list?types=public_channel%2Cprivate_channel&exclude_archived=false&limit=10&cursor=opaque%2B%2F%3D%20cursor'],
  ]);
}

test('public Slack SQL and Pipe retain int64 LIMIT and OFFSET Parameters through original Source acquisition', async t => {
  for (const format of ['sql', 'aql'] as const) {
    const fixture = await adoptChannels(t);
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory: fixture.directory}});
    await assertLimitedRows(client, format, {count: '1', skip: '0'}, parameterDeclarations);
    // A Result LIMIT follows the complete original Source acquisition.
    assertOriginalScan(fixture);
  }
});

test('public Slack LIMIT int64 domains refuse zero overflow and nullable values before provider I/O', async t => {
  const fixture = await adoptChannels(t);
  await using client = await connect({mode: 'local', owner: 'local', installation: {directory: fixture.directory}});
  const invalidBindings = [
    ['0', '0'], ['-1', '0'], ['9007199254740992', '0'], ['1', '-1'], ['1', null],
  ];
  for (const [count, skip] of invalidBindings) {
    await assert.rejects(client.plan(text('sql'), {
      kind: 'aql', format: 'sql', parameterDeclarations, parameters: {count, skip},
    }), {code: 'ClientProgramInvalidInput'});
    assert.deepEqual(fixture.state.requests, []);
    assert.equal(fixture.state.resolutions, 0);
  }
});

test('public Slack LIMIT retains the existing Number Parameter form', async t => {
  const fixture = await adoptChannels(t);
  await using client = await connect({mode: 'local', owner: 'local', installation: {directory: fixture.directory}});
  await assertLimitedRows(client, 'sql', {count: 1, skip: 0},
    {count: {type: 'number'}, skip: {type: 'number'}});
  assertOriginalScan(fixture);
});
