import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {promisify} from 'node:util';
import {adoptGmail, assertTerminal, connect, consumer} from './gmail-adopted-threads-support.mjs';

test('adopted Gmail labels retain the original rows for a cold CLI read', async t => {
  const path = '/gmail/v1/users/support%2Bbox%40example.test/labels?fields=labels%28id%2Cname%2Ctype%29';
  const rows = [
    {id: 'INBOX', name: 'Inbox', type: 'system'},
    {id: 'Label_1', name: '顧客 / e\u0301 📩', type: 'user'},
  ];
  const {scratch, provider, directory, configuration} = await adoptGmail(t, undefined, undefined, undefined, {
    path, body: {labels: [{...rows[0], messageListVisibility: 'show'}, rows[1]]},
  });
  const requests = () => provider.seen().map(request => [request.method, request.path]);
  const query = 'SELECT id, name, `type` FROM gmail.labels ORDER BY id';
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
