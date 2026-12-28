import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {mkdir, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {join} from 'node:path';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {adopt, collection, consumer, expected, path, resolveInstalled, sql} from './adopted-snowflake-a9-source.fixture.mjs';

const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const invoke = promisify(execFile);

for (const scenario of ['post-refused', 'observe-refused', 'observe-lost', 'observe-disconnected', 'empty-partition',
  'preissued-keypair', 'signed-empty-partition', 'row-limit-first', 'row-limit-split',
  'row-limit-second', 'foreign-completion', 'foreign-partition', 'response-limit', 'response-disconnected'] as const) {
  test(`adopted Snowflake ${scenario} preserves its original statement across processes`, async t => {
    const fixture = await adopt(t, scenario);
    for (const {name, value} of fixture.environment) {
      const originalValue = process.env[name];
      process.env[name] = value;
      t.after(() => {
        if (originalValue === undefined) delete process.env[name];
        else process.env[name] = originalValue;
      });
    }
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: fixture.directory}});
    const submission = client.newSubmission({nonce: 'snowflake-a9-' + scenario});
    const record = join(fixture.scratch.path, 'submission.json');
    const signal = AbortSignal.timeout(30_000);
    const unresolved = scenario === 'observe-refused' || scenario === 'observe-lost' ||
      scenario === 'observe-disconnected' || scenario === 'foreign-completion' || scenario === 'foreign-partition';
    const rowRefusal = scenario.startsWith('row-limit-');
    const completedRefusal = rowRefusal || scenario === 'response-limit' || scenario === 'response-disconnected';
    const outcome = unresolved ? 'unknown' : scenario === 'post-refused' ? 'refused'
      : completedRefusal ? 'completed-refusal' : 'success';
    let reference;
    let state;
    try {
      await writeFile(record, JSON.stringify(submission), {flag: 'wx', mode: 0o600});
      try {
        reference = (await client.startSource(sql, {format: 'sql', submissionRef: submission, signal})).ref;
      } catch (issue) {
        t.diagnostic(JSON.stringify({stage: "initial-start", physicalRequests: fixture.requests().length}));
        if (!unresolved) throw issue;
        assert.equal((issue as {code?: string}).code, 'SubmissionUnknown');
        const original = await client.lookupSubmission(submission, {signal});
        assert.equal(original.kind, 'ready');
        reference = original.admission.ref;
      }
      const run = await client.attach(reference);
      state = unresolved ? await run.status({signal}) : await run.wait({until: 'terminal', signal});
      assert.equal(state.status, unresolved ? 'needs_reconciliation' : outcome === 'success' ? 'succeeded' : 'failed');
      assert.equal(state.control?.physical_stop, unresolved ? 'unknown' : 'confirmed');
      assert.equal(state.result_available, outcome === 'success');
      if (unresolved) {
        const reconciled = await run.reconcile({signal});
        assert.equal(reconciled.status, 'needs_reconciliation');
        assert.equal(reconciled.run_id, state.run_id);
        assert.equal(reconciled.control?.physical_stop, 'unknown');
        assert.equal(reconciled.result_available, false);
      }
      if (outcome === 'refused') assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_HTTP_REJECTED');
      if (rowRefusal) {
        assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_ROW_LIMIT');
        assert.equal(state.terminal_error?.message, 'Source read exceeded its row limit');
      }
      if (scenario === 'response-limit') {
        assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
        assert.equal(state.terminal_error?.message, 'Source read exceeded its response capacity');
      }
      if (scenario === 'response-disconnected') {
        assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_READ_UNAVAILABLE', JSON.stringify(state));
      }
      if (outcome === 'success') assert.deepEqual(await run.result('records').all({signal}), expected);
      else await assert.rejects(run.result('records').all({signal}), {code: 'ResultUnavailable'});
    } finally {
      await client.close();
    }
    const sends = fixture.requests();
    assert(sends[0]);
    assert.equal(sends[0][0], 'POST');
    assert.equal(sends[0][1], collection);
    assert.deepEqual(sends.slice(1), scenario === 'post-refused' || scenario === 'row-limit-first' ? []
      : outcome === 'success' || scenario === 'row-limit-second' || scenario === 'foreign-partition' ||
          scenario.startsWith('response-')
        ? [['GET', path, {}], ['GET', path, {partition: '1'}]]
      : [['GET', path, {}]]);
    const {stdout} = await invoke(process.execPath, [
      fileURLToPath(new URL('./adopted-snowflake-a9.child.mjs', import.meta.url)),
      fixture.directory, consumer, record, sql, outcome,
    ], {timeout: 30_000});
    const cold = JSON.parse(stdout);
    assert.notEqual(cold.pid, process.pid);
    assert.deepEqual(cold.ref, reference);
    assert.equal(cold.runId, state.run_id);
    if (completedRefusal) {
      assert.equal(cold.revision, state.revision);
      assert.deepEqual(cold.terminalError, state.terminal_error);
    }
    if (outcome === 'success') assert.deepEqual(cold.rows, expected);
    const afterRead = fixture.requests();
    assert.deepEqual(afterRead, sends);
    t.diagnostic(JSON.stringify({outcome, methods: sends.map(send => send[0]), parentPid: process.pid,
      coldPid: cold.pid, runId: cold.runId, revision: cold.revision, terminalCode: cold.terminalError?.code,
      firstStatus: cold.firstStatus, physicalStop: state.control?.physical_stop, resultAvailable: state.result_available,
      coldAdditionalRequests: afterRead.length - sends.length}));
    fixture.scratch.passed();
  });
}

for (const entrance of ['Local', 'HTTPS', 'filtered Local'] as const) {
  test(`adopted Snowflake ${entrance} preserves the original named result and replay`, async t => {
    const filtered = entrance === 'filtered Local';
    const fixture = await adopt(t, 'empty-partition', {resultName: 'usage', filtered});
    const [credential] = fixture.environment;
    const resolveSourceSecret = () => credential.value;
    const open = async () => {
      if (entrance !== 'HTTPS') return connect({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory: fixture.directory, resolveSourceSecret}});
      const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
        await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
      const token = 'snowflake-public-test';
      const tls = join(fixture.scratch.path, 'host-tls');
      await mkdir(tls);
      const {ca, cert, key} = await fixtureCertificates(tls);
      const prior = getCACertificates('default');
      setDefaultCACertificates([...prior, ca.toString('utf8')]);
      t.after(() => setDefaultCACertificates(prior));
      const host = await openInstalledRemoteHttpHost({directory: fixture.directory, resolveSourceSecret,
        authenticate: header => header === 'Bearer ' + token ? 'operator' : undefined,
        authorization: {principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
          currentAccount: (principal: string) => principal === 'operator' ? fixture.account : undefined}});
      const server = createServer({cert, key}, host.handler);
      t.after(async () => {
        try {
          if (server.listening) {
            server.closeAllConnections();
            await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
          }
        } finally {
          await host.close();
        }
      });
      await new Promise<void>((resolve, reject) => {
        server.once('error', reject);
        server.listen(0, '127.0.0.1', resolve);
      });
      return connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
        token, durability: 'durable'});
    };
    const client = await open();
    const query = 'SELECT ACCOUNT_ID AS account_id, ACTIVE_USERS AS active_users, TREND AS trend ' +
      'FROM snowflake.usage_30d' + (filtered ? " WHERE ACCOUNT_ID = 'a1'" : '') + ' |> RESULT usage';
    const rows = (filtered ? expected.slice(0, 1) : expected).map(({ACCOUNT_ID, ACTIVE_USERS, TREND}) =>
      ({account_id: ACCOUNT_ID, active_users: ACTIVE_USERS, trend: TREND}));
    try {
      const checked = await client.check(query, {kind: 'text', scope: 'bound_input', format: 'sql'});
      assert.equal(checked.outcome, 'completed');
      assert.equal(checked.report?.verdict, 'verified');
      assert.deepEqual(checked.report?.runnable, {verdict: 'yes', reasons: []});
      assert.deepEqual(fixture.requests(), []);
      const submissionRef = client.newSubmission({nonce: `snowflake-named-${entrance.replace(' ', '-').toLowerCase()}`});
      const run = await client.startSource(query, {format: 'sql', submissionRef});
      assert.equal((await run.wait({signal: AbortSignal.timeout(20_000)})).status, 'succeeded');
      const result = run.result('usage');
      assert.deepEqual((await result.describe()).columns, [
        {name: 'account_id', contract: {type: 'string', nullable: false}},
        {name: 'active_users', contract: {type: 'decimal', nullable: false, precision: 38, scale: 0}},
        {name: 'trend', contract: {type: 'string', nullable: true}},
      ]);
      assert.deepEqual(await result.all(), rows);
      assert.deepEqual(await result.all(), rows);
      assert.deepEqual(await (await client.attach(run.ref)).result('usage').all(), rows);
      const repeated = await client.startSource(query, {format: 'sql', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      assert.deepEqual(await repeated.result('usage').all(), rows);
      const sends = fixture.requests();
      assert.equal(sends[0][0], 'POST');
      assert.deepEqual(sends.slice(1), [['GET', path, {}], ['GET', path, {partition: '1'}]]);
    } finally {
      await client.close();
    }
    fixture.scratch.passed();
  });
}
