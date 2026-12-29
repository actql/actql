import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {promisify} from 'node:util';
import {connect} from '@actql/node';
import type {RunReference, RunState} from '@actql/sdk';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {inspectNativeLocalJournal} from '../../../../scripts/native-local-journal-observation.mjs';
import {slackListTransportFixture} from './user-list-read.fixture.mjs';
import {slackListAdoption, slackListResources as resources} from './adopted-slack-list.fixture.mjs';

const invoke = promisify(execFile);
const connectorId = 'workspace';
const opaque = 'opaque+/= e\u0301';

function program(resource: typeof resources[number], id = `read-${resource}`) {
  return JSON.stringify({version: 'actql/0.1', id, stages: [{id: 'read',
    inputs: {entries: {connector: connectorId, resource}},
    steps: [{select: ['id', 'name'], as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['id', 'name']}}}],
  results: {rows: {from: {stage: 'read', result: 'rows'}}}});
}

test('adopted Slack lists share workspace observation and refuse a foreign workspace with zero list sends', async t => {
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
  const adoption = await slackListAdoption(fixture, {directory});
  // Each successful Run retains one payload and one evidence object per delivery.
  const storeObjects = resources.length * (1 + 2);
  function checkReservations(deliveries: number) {
    const {capacity} = inspectNativeLocalJournal(join(directory, 'state', 'client.sqlite3'));
    for (const [namespace, objects] of [['publication_payload', 1],
      ['client_local_read_evidence', deliveries]] as const) {
      assert.deepEqual(capacity.filter(row => row.namespace === namespace).map(row => row.reserved_objects),
        resources.map(() => objects), namespace);
    }
  }
  await adoptHttpsSiteForTest({directory, environment: adoption.environment,
    profile: adoption.profile, site: adoption.site, siteFile: adoption.siteFile,
    realization: 'row-source-acquired', sourceConnection: 'slack:workspace',
    resources, results: ['rows'], storeObjects});
  const originals: {ref: RunReference; readRows: boolean; state: RunState; rows?: unknown}[] = [];
  const expected = {users: [{id: 'U1', name: 'member'}],
    channels: [{id: 'C1', name: 'channel'}], conversations: [{id: 'D1', name: null}]};
  {
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
    for (const resource of resources) {
      const start = fixture.state.requests.length;
      const run = await client.startSource(program(resource), {format: 'json'});
      const terminal = await run.wait({signal: AbortSignal.timeout(20_000)});
      assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
      assert.equal(terminal.control?.physical_stop, 'confirmed');
      const rows = await run.result('rows').all();
      assert.deepEqual(rows, expected[resource]);
      originals.push({ref: run.ref, readRows: true, state: terminal, rows});
      const [observation, ...pages] = fixture.state.requests.slice(start);
      assert.equal(observation?.method, 'POST');
      assert.equal(observation.path, '/api/auth.test');
      assert.equal(observation.body.toString(), '{}');
      assert.equal(pages.length, resource === 'users' ? 2 : 1);
      assert(pages.every(request => request.method === 'GET'));
      if (resource === 'users') {
        assert.deepEqual(pages.map(request =>
          new URL(request.path!, fixture.scope.resourceOrigin).searchParams.get('cursor')), [null, opaque]);
      }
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
    originals.push({ref: run.ref, readRows: false, state: terminal});
    assert.deepEqual(fixture.state.requests.slice(start).map(({method, path}) => [method, path]),
      [['POST', '/api/auth.test']]);
    const replay = await client.startSource(input, {format: 'json', submissionRef});
    assert.deepEqual(replay.ref, run.ref);
    assert.deepEqual((await replay.status()).terminal_error, terminal.terminal_error);
    assert.equal(fixture.state.requests.length, start + 1);
  }

  checkReservations(1);
  const observedSends = fixture.state.requests.length;
  const observations = join(fixture.root, 'original-runs.json');
  await writeFile(observations, JSON.stringify(originals.map(({ref, readRows}) => ({ref, readRows}))), {flag: 'wx'});
  const {stdout} = await invoke(process.execPath,
    [fileURLToPath(new URL('./adopted-slack-list-cold.fixture.mjs', import.meta.url)), directory, observations],
    {timeout: 30_000, maxBuffer: 64 * 1024});
  const cold = JSON.parse(stdout) as {pid: number; runs: {ref: RunReference; state: RunState; rows?: unknown}[]};
  assert.notEqual(cold.pid, process.pid);
  assert.equal(cold.runs.length, originals.length);
  for (const [index, original] of originals.entries()) {
    const retained = cold.runs[index];
    assert.deepEqual(retained.ref, original.ref);
    assert.equal(retained.state.run_id, original.state.run_id);
    assert.equal(retained.state.status, original.state.status);
    assert.equal(retained.state.control?.physical_stop, 'confirmed');
    assert.equal(retained.state.result_available, original.readRows);
    assert.deepEqual(retained.state.terminal_error, original.state.terminal_error);
    assert.deepEqual(retained.rows, original.rows);
  }
  assert.equal(fixture.state.requests.length, observedSends);
  checkReservations(2);
});
