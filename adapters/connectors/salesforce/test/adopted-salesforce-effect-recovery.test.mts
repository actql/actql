import assert from 'node:assert/strict';
import {execFile, fork} from 'node:child_process';
import {once} from 'node:events';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {delimiter, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {connect} from '@actql/node';
import type {RunReference} from '@actql/node';
import {nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {holdAdoptedSalesforceUpdate, resource} from './adopted-salesforce-update.fixture.mjs';
import {salesforceLocalPackage} from './adopted-salesforce-source.fixture.mjs';
import {registerSalesforceRecoveryTests} from './adopted-salesforce-effect.fixture.mjs';

const invoke = promisify(execFile);
const resultReader = 'read-adopted-salesforce-result';

async function readSavedResult({directory, ref}: {directory: string; ref: RunReference}) {
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
  try {
    const run = await client.attach(ref);
    const result = run.result('answer');
    return {ref: run.ref, status: await run.status(), result: await result.describe(), rows: await result.all()};
  } finally {
    await client.close();
  }
}

if (process.argv[2] === resultReader) {
  const [input] = await once(process, 'message') as [Parameters<typeof readSavedResult>[0]];
  process.send?.({pid: process.pid, ...(await readSavedResult(input))});
  process.disconnect?.();
} else {
  registerSalesforceRecoveryTests();

  test('a Salesforce Update waits for CLI approval and a separate SDK process reads its saved Result', async t => {
    const runtime = fileURLToPath(new URL('./_build/local-runtime', salesforceLocalPackage));
    const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
    const nativeSource = process.env.ACTQL_TEST_NATIVE_LOCAL_SOURCE_SHA;
    const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(binary && nativeSource, 'The representative needs its verified Native CLI artifact');
    assert.equal(nativeSource, artifact.sourceSha);
    const id = 'a00000000000001AAA';
    const fixture = await holdAdoptedSalesforceUpdate(t, 'native-salesforce-approval', {
      valuesIds: [id], initialTransport: 'local',
      sourceProvider: {storedRecords: [{Id: id, Name: 'record-1', External_Key__c: 'key-1'}]},
    });
    const {configurationDirectory, directory, held, ids, org, run, writes} = fixture;
    assert.ok(held.checkpoint);
    assert.deepEqual(writes(), []);
    const site = JSON.parse(await readFile(org.profilePath, 'utf8'));
    const binaryDirectory = join(directory, 'fixture-bin');
    await mkdir(binaryDirectory);
    const describeArgs = ['org', 'display', '--target-org', site.cliAlias, '--json'];
    const tokenArgs = ['org', 'auth', 'show-access-token', '--target-org', site.cliUsername, '--json'];
    const connection = {alias: site.cliAlias, username: site.cliUsername, id: site.orgId, instanceUrl: site.apiOrigin};
    await writeFile(join(binaryDirectory, 'sf'), `#!/usr/bin/env node
const expected = ${JSON.stringify([describeArgs, tokenArgs])};
const index = expected.findIndex(args => JSON.stringify(args) === JSON.stringify(process.argv.slice(2)));
if (index < 0) process.exit(1);
const result = index === 0 ? ${JSON.stringify(connection)} : {accessToken: 'test-only-secret'};
console.log(JSON.stringify({status: 0, result}));
`, {mode: 0o700});
    const approval = await invoke(binary, ['--mode', 'local', '--config-root', configurationDirectory,
      '--config-file', 'config.json', 'approve', held.checkpoint.checkpoint_id, '--wait', '--json'], {
      cwd: directory, timeout: 30_000,
      env: {...process.env, PATH: [binaryDirectory, process.env.PATH].filter(Boolean).join(delimiter),
        ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)},
    });
    const completed = JSON.parse(approval.stdout);
    assert.equal(completed.run_id, held.run_id);
    assert.equal(completed.status, 'succeeded', approval.stdout);
    const path = `/services/data/${site.apiVersion}/sobjects/${resource}/${ids[0]}`;
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      [['PATCH', path, JSON.stringify({Name: ids[0]})]]);
    const requestCount = org.seen.length;
    const input = {directory, ref: run.ref};
    const saved = await readSavedResult(input);
    assert.equal(saved.status.run_id, held.run_id);
    assert.equal(saved.status.status, 'succeeded');
    assert.deepEqual(saved.rows, ids.map(id => ({id})));
    const child = fork(fileURLToPath(import.meta.url), [resultReader]);
    const exited = once(child, 'close');
    try {
      const answer = once(child, 'message', {signal: AbortSignal.timeout(20_000)});
      child.send(input);
      const [reported] = await answer as [{pid: number} & Awaited<ReturnType<typeof readSavedResult>>];
      const {pid, ...cold} = reported;
      assert.notEqual(pid, process.pid);
      // Status rechecks availability at the new observation time. The Run,
      // revision, Result identity and every other saved field stay unchanged.
      const availability = (at: string) => ({
        answer: {state: 'available', reason: 'confirmed_present', observed_at: at},
      });
      assert.deepEqual(saved.status.result_availability, availability(saved.status.updated_at));
      const at = cold.status.updated_at;
      assert.ok(Date.parse(at) >= Date.parse(saved.status.updated_at));
      assert.deepEqual(cold, {...saved, status: {...saved.status,
        updated_at: at, result_availability: availability(at)}});
      assert.deepEqual(await exited, [0, null]);
    } finally {
      if (child.exitCode === null && child.signalCode === null) child.kill('SIGTERM');
      await exited;
    }
    assert.equal(org.seen.length, requestCount);
  });
}
