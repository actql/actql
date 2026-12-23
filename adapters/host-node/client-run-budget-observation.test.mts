import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdtemp, readFile, realpath, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {openLocalHost} from '@actql/local-node';
import {createHostObservationConnection, type ObservationRecord} from '@actql/local-node/observation';
import {connect} from '../../packages/sdk/index.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
import {writeFiniteValuesOperatorFixture} from '../../scripts/test-native-local-source-result.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';

const runtime = fileURLToPath(new URL('../../packages/local-node/_build/local-runtime', import.meta.url));
const retainedBytes = 192 * 1024 * 1024;
const number = {type: 'number', nullable: false};
const values = (as: string, field: string, count: number) => ({
  as, values: {schema: {[field]: number}, rows: Array.from({length: count}, () => ({[field]: 0}))},
});

// Grow small inputs with two cross joins before attempting a duplicate-key
// equality join whose actual intermediate exceeds the request's retained budget.
const program = JSON.stringify({version: 'actql/0.1', id: 'budget-observation', stages: [{
  id: 'input', inputs: {}, steps: [
    values('keys', 'a', 100), values('numbers', 'b', 10),
    {as: 'left_rows', from: 'keys', cross_join: {with: 'numbers', select: {a: 'left.a', b: 'right.b'}}},
    {as: 'right_rows', from: 'keys', cross_join: {with: 'numbers', select: {a: 'left.a', b: 'right.b'}}},
    {as: 'matched', from: 'left_rows', join: {with: 'right_rows', kind: 'inner',
      on: [{left: 'a', right: 'a'}, {left: 'b', right: 'b'}], select: {a: 'left.a', b: 'right.b'}}},
    {as: 'counted', from: 'matched', group: {by: [], aggregates: {n: {fn: 'count'}}}},
  ], results: {ordered: {from: 'counted', fields: ['n']}},
}], results: {answer: {from: {stage: 'input', result: 'ordered'}}}});

for (const transport of ['local', 'https'] as const) {
  test(`adopted ${transport} observes the original Run once and returns its observation connection`, async t => {
    const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-installed-observation-')));
    t.after(() => rm(root, {recursive: true, force: true}));
    const directory = join(root, 'host');
    const account = await readFile(await adoptValuesHost(directory,
      {configuredHttps: transport === 'https', resultNames: ['answer']}, runtime));
    const records: ObservationRecord[] = [];
    const observation = createHostObservationConnection({include: ['run'], correlation: {include: ['run']},
      deliver(record) { records.push(record); }});
    const source = JSON.stringify({version: 'actql/0.1', id: 'installed-observation', stages: [{
      id: 'input', inputs: {}, steps: [values('rows', 'n', 1)],
      results: {ordered: {from: 'rows', fields: ['n']}},
    }], results: {answer: {from: {stage: 'input', result: 'ordered'}}}});
    const tls = transport === 'https' ? await fixtureCertificates(root) : undefined;
    if (tls) {
      const trust = getCACertificates('default');
      t.after(() => setDefaultCACertificates(trust));
      setDefaultCACertificates([...trust, tls.ca.toString('utf8')]);
    }

    async function withClient<T>(use: (client: Awaited<ReturnType<typeof connect>>) => Promise<T>,
      selectedObservation = observation) {
      if (transport === 'local') {
        const host = await openLocalHost({mode: 'local', owner: 'local', durability: 'durable',
          installation: {directory, observation: selectedObservation}});
        try {
          const client = await host.connect();
          try { return await use(client); }
          finally { await client.close(); }
        } finally { await host.close(); }
      }
      assert.ok(tls);
      const host = await openInstalledRemoteHttpHost({directory, observation: selectedObservation,
        authenticate: header => header === 'Bearer observer' ? 'operator' : undefined,
        authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
          currentAccount: principal => principal === 'operator' ? account : undefined}});
      const server = createServer({key: tls.key, cert: tls.cert}, host.handler).listen(0, '127.0.0.1');
      try {
        await once(server, 'listening');
        const address = server.address();
        assert(address && typeof address === 'object');
        const client = await connect({mode: 'remote', durability: 'durable',
          endpoint: `https://127.0.0.1:${address.port}/`, token: 'observer'});
        try { return await use(client); }
        finally { await client.close(); }
      } finally {
        if (server.listening) {
          const closed = once(server, 'close');
          server.close();
          server.closeAllConnections();
          await closed;
        }
        assert.deepEqual(await host.close(), {pending: false});
      }
    }

    await assert.rejects(withClient(async () => {}, Object.freeze({...observation})), {
      code: transport === 'local' ? 'LocalHostOpeningUnavailable' : 'InstalledHostInitializationFailed',
    });
    const original = await withClient(async client => {
      const submissionRef = client.newSubmission({nonce: 'installed-observation'});
      const run = await client.startSource(source, {format: 'json', submissionRef});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), [{n: 0}]);
      return {ref: run.ref, submissionRef};
    });
    assert.equal(observation.status()?.cleanupPending, false);
    assert.equal(observation.status()?.budgetUnavailable, 0);
    const lifecycle = () => records.filter(record =>
      record.event === 'definition_admitted' || record.event === 'physical_start_reserved');
    assert.deepEqual(lifecycle().map(record => record.event), ['definition_admitted', 'physical_start_reserved']);
    for (const record of lifecycle()) {
      assert.equal(record.attributes['actql.run.definition_cid'], original.ref.runDefinitionCid);
    }
    await withClient(async client => {
      const replay = await client.startSource(source, {format: 'json', submissionRef: original.submissionRef});
      assert.deepEqual(replay.ref, original.ref);
      assert.equal((await replay.status()).status, 'succeeded');
      assert.deepEqual(await replay.result('answer').all(), [{n: 0}]);
    });
    assert.equal(lifecycle().length, 2);
    assert.equal(observation.status()?.cleanupPending, false);
  });
}

test('adopted HTTPS Run status preserves a real retained-budget failure and requires current Run access', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-budget-observation-')));
  t.after(() => rm(root, {recursive: true, force: true}));
  const directory = join(root, 'host');
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory, resultName: 'answer',
  });
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
  const account = await readFile(join(configurationDirectory, 'account.json'));
  const withoutRunRead = JSON.parse(account.toString('utf8'));
  withoutRunRead.entries = withoutRunRead.entries.filter((entry: {entry_id: string}) => entry.entry_id !== 'run-read');
  let currentAccount = account;
  let foreign = false;
  const fetch = globalThis.fetch;
  t.mock.method(globalThis, 'fetch', (input: Parameters<typeof fetch>[0], init?: RequestInit) => {
    if (!foreign) return fetch(input, init);
    const headers = new Headers(init?.headers);
    headers.set('authorization', 'Bearer other');
    return fetch(input, {...init, headers});
  });
  const host = await openInstalledRemoteHttpHost({directory, workspaceId: 'budget',
    authenticate: header => header === 'Bearer observer' ? 'operator'
      : header === 'Bearer other' ? 'other-principal' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: principal => principal === 'operator' ? currentAccount : undefined},
    requestMemory: {retainedBytes, executionBytes: 512 * 1024 * 1024},
  });
  let client: Awaited<ReturnType<typeof connect>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  const trust = getCACertificates('default');
  try {
    const {key, cert, ca} = await fixtureCertificates(root);
    setDefaultCACertificates([...trust, ca.toString('utf8')]);
    server = createServer({key, cert}, host.handler).listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert(address && typeof address === 'object');
    client = await connect(`actql://127.0.0.1:${address.port}/budget`, {token: 'observer'});
    const run = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'budget-observation'})});
    const failed = await run.wait({signal: AbortSignal.timeout(10_000)});
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.control?.physical_stop, 'confirmed');
    assert.equal(failed.result_available, false);
    assert.equal(failed.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
    const budget = /dimension=retained_bytes; requested_delta=(\d+); remaining=(\d+); policy=(\d+); unit=logical_bytes;/u
      .exec(failed.terminal_error?.message ?? '');
    assert.ok(budget, JSON.stringify(failed.terminal_error));
    assert.ok(Number(budget[1]) > Number(budget[2]));
    assert.equal(Number(budget[3]), retainedBytes);

    foreign = true;
    try {
      await assert.rejects(run.status(), {code: 'ClientConnectionDenied'});
    } finally {
      foreign = false;
    }
    currentAccount = Buffer.from(JSON.stringify(withoutRunRead));
    try {
      await assert.rejects(run.status(), {code: 'ClientConnectionDenied'});
    } finally {
      currentAccount = account;
    }
    const stable = await run.status();
    assert.equal(stable.run_id, failed.run_id);
    assert.equal(stable.status, 'failed');
    assert.equal(stable.result_available, false);
    assert.deepEqual(stable.terminal_error, failed.terminal_error);
  } finally {
    try {
      await client?.close();
    } finally {
      if (server?.listening) {
        const closed = once(server, 'close');
        server.close();
        server.closeAllConnections();
        await closed;
      }
      try {
        assert.deepEqual(await host.close(), {pending: false});
        assert.deepEqual(await host.close(), {pending: false});
      } finally {
        setDefaultCACertificates(trust);
      }
    }
  }
});
