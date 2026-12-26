import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {promisify} from 'node:util';
import {nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {adopt, binary, collection, expected, filteredSql, path, runtime, sql} from './adopted-snowflake-a9-source.fixture.mjs';

const invoke = promisify(execFile);

for (const [scenario, credential] of [
  ['signed-empty-partition', 'encrypted key pair'],
  ['preissued-keypair', 'pre-issued key-pair token'],
  ['empty-partition', 'OAuth token with a checked WHERE'],
] as const) {
  test(`adopted Snowflake Native CLI supplies its original ${credential} and reads the retained rows`, async t => {
    const filtered = scenario === 'empty-partition';
    const fixture = await adopt(t, scenario, {filtered});
    const environment = {...process.env, ...Object.fromEntries(
      fixture.environment.map(({name, value}) => [name, value])),
    ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
    const configuration = join(fixture.directory, 'source');
    const program = 'snowflake.sql';
    const submission = 'submission.json';
    const reference = 'run-reference.json';
    await writeFile(join(configuration, program), filtered ? filteredSql : sql, {flag: 'wx'});
    const cli = async (...args: string[]) => {
      const pending = invoke(binary, ['--mode', 'local', '--config-root', configuration,
        '--config-file', 'config.json', ...args], {cwd: fixture.scratch.path, env: environment, timeout: 30_000});
      const pid = pending.child.pid;
      assert(pid);
      return {stdout: (await pending).stdout, pid};
    };
    const selected = await cli('new-submission', '--request-id', 'snowflake-native-keypair');
    await writeFile(join(configuration, submission), selected.stdout, {flag: 'wx', mode: 0o600});
    const runArguments = ['run', '--format', 'sql', '--json', '--program-file', program,
      '--submission-ref-file', submission, '--operation-attempt-id', 'snowflake-a9'];
    const started = await cli(...runArguments).catch(async issue => {
      t.diagnostic(JSON.stringify({physicalMethods: fixture.requests().map(request => request[0])}));
      const recovered = await cli('lookup-submission', '--submission-ref-file', submission).catch(() => undefined);
      if (recovered !== undefined) {
        const lookup = JSON.parse(recovered.stdout);
        t.diagnostic(JSON.stringify({admission: lookup.kind, retainedRun: lookup.ref !== undefined}));
      }
      throw issue;
    });
    const state = JSON.parse(started.stdout);
    assert.equal(state.status, 'succeeded');
    assert.equal(typeof state.run_id, 'string');
    const sends = fixture.requests();
    assert.equal(sends.length, 3);
    assert.equal(sends[0][0], 'POST');
    assert.equal(sends[0][1], collection);
    assert.deepEqual(sends.slice(1), [['GET', path, {}], ['GET', path, {partition: '1'}]]);
    const lookedUp = await cli('lookup-submission', '--submission-ref-file', submission);
    assert.notEqual(lookedUp.pid, started.pid);
    const original = JSON.parse(lookedUp.stdout).ref;
    assert(original);
    await writeFile(join(configuration, reference), JSON.stringify(original), {flag: 'wx', mode: 0o600});
    const cold = await cli('read', '--ref-file', reference, '--submission-ref-file', submission,
      '--result-name', 'records', '--purpose', 'inspection', '--format', 'jsonl',
      '--attempt-id', 'read-snowflake-a9', '--max-output-bytes', '65536');
    assert.notEqual(cold.pid, started.pid);
    assert.deepEqual(cold.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), filtered ? expected.slice(0, 1) : expected);
    const replayed = await cli(...runArguments);
    const replay = JSON.parse(replayed.stdout);
    assert.notEqual(replayed.pid, started.pid);
    assert.equal(replay.run_id, state.run_id);
    assert.equal(replay.status, 'succeeded');
    assert.deepEqual(fixture.requests(), sends);
    t.diagnostic(JSON.stringify({methods: sends.map(send => send[0]), coldAdditionalRequests: 0}));
    fixture.scratch.passed();
  });
}
