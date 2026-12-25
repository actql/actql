import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {promisify} from 'node:util';
import type {RunReference, RunState, SubmissionReference} from '@actql/sdk';
import {testAdoptedHttpSourceContract, unorderedSourceTarget}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptGmail, assertTerminal, connect, consumer, continuation, list, metadata, resultName, rows,
  sdkSql, threadProgram} from './gmail-adopted-threads-support.mjs';

const invoke = promisify(execFile);

testAdoptedHttpSourceContract({
  connector: 'Gmail', connect, program: JSON.stringify(threadProgram('gmail-contract')),
  format: 'json', result: resultName, secret: 'gmail-fixture-secret', paths: [list, metadata, continuation], unorderedQuery: true,
  firstPage: 0, secondPage: 2, assertRows: actual => assert.deepEqual(actual, rows), adopt: adoptGmail,
});

test('Adopted Gmail dispatches list and dependent metadata reads once through each public launcher', async t => {
  const {nativeArtifact, scratch, provider, directory, configuration} = await adoptGmail(t);
  const requests = () => provider.seen().map(request => unorderedSourceTarget(request.path ?? ''));
  const oneScan = [list, metadata, continuation];
  assert.deepEqual(requests(), []);
  const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
  const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local',
    '--config-root', configuration, '--config-file', 'config.json', ...args],
  {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});

  const firstId = 'gmail-native';
  const reservation = await native('new-submission', '--request-id', firstId);
  await writeFile(join(configuration, 'native-submission.json'), reservation.stdout, {flag: 'wx'});
  await writeFile(join(configuration, 'threads.json'), JSON.stringify(threadProgram(firstId)), {flag: 'wx'});
  const checkedNative = await native('check', 'threads.json', '--format', 'aql-json', '--json');
  assert.equal(JSON.parse(checkedNative.stdout).report.verdict, 'verified');
  assert.deepEqual(requests(), []);
  const producer = native('run', '--program-file', 'threads.json', '--format', 'aql-json', '--json',
    '--submission-ref-file', 'native-submission.json', '--request-id', firstId, '--operation-attempt-id', 'gmail-native-read');
  assert.notEqual(producer.child.pid, process.pid);
  await producer;
  const first = await native('lookup-submission', '--submission-ref-file', 'native-submission.json');
  const {ref: nativeRef}: {ref: RunReference} = JSON.parse(first.stdout);
  assert.deepEqual(requests(), oneScan);

  let sdkRef: RunReference;
  let sdkSubmission: SubmissionReference;
  let sdkState: RunState;
  {
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
    const saved = await client.attach(nativeRef);
    assert.deepEqual(saved.ref, nativeRef);
    assertTerminal(await saved.status());
    assert.deepEqual(await saved.result(resultName).all(), rows);
    assert.deepEqual(requests(), oneScan);

    const check = await client.check(sdkSql, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.equal(check.outcome, 'completed');
    assert.equal(check.report.verdict, 'verified');
    assert.deepEqual(requests(), oneScan);
    sdkSubmission = client.newSubmission({nonce: 'gmail-sdk'});
    const execution = await client.startSource(sdkSql, {format: 'sql', submissionRef: sdkSubmission});
    sdkRef = execution.ref;
    assert.notDeepEqual(sdkRef, nativeRef);
    sdkState = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assertTerminal(sdkState);
    assert.deepEqual(await execution.result('main').all(), rows);
  }
  const bothScans = [...oneScan, ...oneScan];
  assert.deepEqual(requests(), bothScans);
  await writeFile(join(configuration, 'sdk-run.json'), JSON.stringify(sdkRef), {flag: 'wx'});
  await writeFile(join(configuration, 'sdk-submission.json'), JSON.stringify(sdkSubmission), {flag: 'wx'});
  const original = ['--ref-file', 'sdk-run.json', '--submission-ref-file', 'sdk-submission.json'];
  const cold = JSON.parse((await native('status', ...original, '--json')).stdout);
  assert.deepEqual(cold.ref, sdkRef);
  assert.deepEqual(cold.submissionRef, sdkSubmission);
  assert.equal(cold.state.run_id, sdkState.run_id);
  assertTerminal(cold.state);
  const delivery = await native('read', ...original, '--result-name', 'main', '--attempt-id', 'gmail-sdk-cold-read',
    '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
  assert.deepEqual(delivery.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(requests(), bothScans);
  t.diagnostic(JSON.stringify({requests: requests(), sources: nativeArtifact.sourceSha}));
  scratch.passed();
  scratch.close();
});
