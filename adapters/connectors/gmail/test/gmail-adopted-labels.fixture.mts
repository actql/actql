import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptGmail, assertTerminal, connect, consumer, gmailFixtureSecret, resolveInstalled}
  from './gmail-adopted-threads-support.mjs';

const path = '/gmail/v1/users/support%2Bbox%40example.test/labels?fields=labels%28id%2Cname%2Ctype%29';
const query = 'SELECT id, name, `type` FROM gmail.labels ORDER BY id';

test('adopted Gmail labels retain the original rows for a cold CLI read', async t => {
  const rows = [
    {id: 'INBOX', name: 'Inbox', type: 'system'},
    {id: 'Label_1', name: '顧客 / e\u0301 📩', type: 'user'},
  ];
  const {scratch, provider, directory, configuration} = await adoptGmail(t, undefined, undefined, undefined, {
    path, body: {labels: [{...rows[0], messageListVisibility: 'show'}, rows[1]]},
  });
  const requests = () => provider.seen().map(request => [request.method, request.path]);
  const authority = {mode: 'local', owner: 'local', installation: {directory}} as const;
  const saved = await (async () => {
    await using client = await connect(authority);
    const check = await client.check(query, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.equal(check.outcome, 'completed');
    assert.equal(check.report.verdict, 'verified');
    assert.deepEqual(requests(), []);
    const submission = client.newSubmission({nonce: 'gmail-labels'});
    const run = await client.startSource(query, {format: 'sql', submissionRef: submission});
    const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
    assertTerminal(state);
    assert.deepEqual(await run.result('main').all(), rows);
    return {submission, ref: run.ref, runId: state.run_id};
  })();
  assert.deepEqual(requests(), [['GET', path]]);

  const runFile = 'labels-saved-run.json', submissionFile = 'labels-saved-submission.json';
  await writeFile(join(configuration, runFile), JSON.stringify(saved.ref), {flag: 'wx'});
  await writeFile(join(configuration, submissionFile), JSON.stringify(saved.submission), {flag: 'wx'});
  const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
  const runCli = (...args: string[]) => promisify(execFile)(process.execPath,
    [cli, '--mode', 'local', '--config-root', configuration, '--config-file', 'config.json', ...args],
    {cwd: configuration, timeout: 15_000, maxBuffer: 64 * 1024});
  const original = ['--ref-file', runFile, '--submission-ref-file', submissionFile];
  const status = JSON.parse((await runCli('status', ...original, '--json')).stdout);
  assert.deepEqual(status.ref, saved.ref);
  assert.deepEqual(status.submissionRef, saved.submission);
  assert.equal(status.state.run_id, saved.runId);
  assertTerminal(status.state);
  const delivery = await runCli('read', ...original, '--result-name', 'main', '--attempt-id', 'gmail-labels-cold-read',
    '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
  assert.deepEqual(delivery.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(requests(), [['GET', path]]);
  scratch.passed();
  scratch.close();
});

test('adopted Gmail labels recheck the Account after resolving the bearer and before GET', async t => {
  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
  const rows = [{id: 'INBOX', name: 'Inbox', type: 'system'}];
  const {scratch, provider, directory, configuration} = await adoptGmail(t, undefined, undefined, undefined, {
    path, body: {labels: rows}, credentialEnvironment: 'ACTQL_GMAIL_TEST_LABEL_BEARER',
  });
  const account = await readFile(join(configuration, 'account.json'));
  const document = JSON.parse(account.toString('utf8')) as
    {entries: ReadonlyArray<{entry_id: string; outcome: string}>};
  const selected = document.entries.find(entry => entry.entry_id === 'vendor-0-read');
  assert.equal(selected?.outcome, 'allow');
  const denied = Buffer.from(canonicalJson({...document, entries: document.entries.map(entry =>
    entry === selected ? {...entry, outcome: 'deny'} : entry)}));
  const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  let passed = false;
  t.after(() => {
    journal.close();
    if (passed) scratch.close();
  });
  const uses = journal.prepare(`SELECT record_key FROM actql_records
    WHERE namespace LIKE 'native-credential-use:%' ORDER BY record_key`);
  const token = 'gmail-adopted-test-reader', principal = 'operator';
  const tls = await fixtureCertificates(scratch.path);
  let current = denied, withdrawOnResolve = false, resolutions = 0;
  const host = await openInstalledRemoteHttpHost({directory,
    authenticate: header => header === `Bearer ${token}` ? principal : undefined,
    authorization: {principal, connection: 'cli', realization: 'row-source-acquired',
      currentAccount: name => name === principal ? current : undefined},
    resolveSourceSecret() {
      resolutions++;
      if (withdrawOnResolve) {
        assert.deepEqual(uses.all().map(row => row.record_key), ['source-read-0']);
        current = denied;
      }
      return gmailFixtureSecret;
    }});
  const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
  const priorCa = getCACertificates('default');
  try {
    setDefaultCACertificates([...priorCa, tls.ca.toString('utf8')]);
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    const open = () => connect({mode: 'remote', endpoint, token, durability: 'durable'});
    const signal = AbortSignal.timeout(20_000);
    const saved = await (async () => {
      await using client = await open();
      const start = (nonce: string) => client.startSource(query,
        {format: 'sql', submissionRef: client.newSubmission({nonce}), signal});
      await assert.rejects(start('labels-initial-denial'), error => {
        const refusal = error as {code?: string; outcome?: {problem?: {code?: string}}};
        assert.equal(refusal.code, 'SubmissionPreparationFailed');
        assert.equal(refusal.outcome?.problem?.code, 'ACTQL_E_ACCOUNT_DENIED');
        return true;
      });
      assert.equal(resolutions, 0);
      assert.deepEqual(provider.seen(), []);

      current = account;
      withdrawOnResolve = true;
      const original = await start('labels-withdrawn-after-bearer');
      const state = await original.wait({until: 'terminal', signal});
      assert.equal(resolutions, 1);
      assert.equal(state.status, 'failed');
      assert.equal(state.terminal_error?.code, 'ACTQL_E_ACCOUNT_DENIED');
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      assert.deepEqual(provider.seen(), []);

      current = account;
      withdrawOnResolve = false;
      const fresh = await start('labels-allowed');
      assert.notDeepEqual(fresh.ref, original.ref);
      assertTerminal(await fresh.wait({until: 'terminal', signal}));
      assert.deepEqual(await fresh.result('main').all({signal}), rows);
      return {ref: original.ref, runId: state.run_id, control: state.control};
    })();
    await using observer = await open();
    const state = await (await observer.attach(saved.ref, {signal})).wait({until: 'terminal', signal});
    assert.equal(state.run_id, saved.runId);
    assert.equal(state.status, 'failed');
    assert.equal(state.terminal_error?.code, 'ACTQL_E_ACCOUNT_DENIED');
    assert.deepEqual(state.control, saved.control);
    assert.equal(state.result_available, false);
    assert.equal(resolutions, 2);
    assert.deepEqual(provider.seen().map(request => [request.method, request.path]), [['GET', path]]);
  } finally {
    setDefaultCACertificates(priorCa);
    try {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
    } finally {
      await host.close();
    }
  }
  scratch.passed();
  passed = true;
});
