import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import test from 'node:test';
import {mkdtemp, readFile, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {installedLocalRuntimeEnvironment} from '../../packages/native-cli/lib/local-runtime.mjs';
const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
import {open} from '../../packages/node/index.mjs';

test('public cancellation status retains the same original Run and accepted revision', async t => {
  const {fixture} = await import('./client-cancel-response-loss.fixture.mjs');
  const f = await fixture(t, 'in-process', undefined, {physicalStart: true});
  const before = await f.execution.status();
  const accepted = await f.execution.cancel(f.cancelOptions());
  assert.equal(accepted.kind, 'accepted');
  const current = await f.execution.status();
  assert.equal(current.run_id, before.run_id);
  assert.deepEqual(current.control, {
    revision: f.before[0].revision + 1,
    cancellation_requested: true,
    physical_stop: 'unknown',
  });
  assert.equal(current.control.revision, accepted.cancellation.revision);
  assert.deepEqual((await f.execution.status()).control, current.control);
  assert.deepEqual(f.stored(), [{...f.before[0], revision: current.control.revision,
    cancellation_requested: 1}]);
});

test('public status preserves the same original on cold rereads and refuses a changed Run at the same revision', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-combined-state-revision-')));
  const directory = join(root, 'installation');
  const path = join(directory, 'state/client.sqlite3');
  let host;
  t.after(async () => {
    try { await host?.close(); } finally { await rm(root, {recursive: true, force: true}); }
  });
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli, 'The Host test requires its staged Native Local executable');
  const artifact = fileURLToPath(new URL('../../packages/local-node/_build/local-runtime/artifact.json', import.meta.url));
  const {sourceSha, platform, localRuntime} = JSON.parse(await readFile(artifact, 'utf8'));
  const env = installedLocalRuntimeEnvironment({root: dirname(artifact),
    expected: {sourceSha, platform, localRuntimeSha256: localRuntime.sha256},
    metadata: localRuntime, platformFacts: {glibc: process.report.getReport().header.glibcVersionRuntime},
    environment: process.env});
  execFileSync(cli, ['--mode', 'local', '--state-dir', directory, 'adopt', '--json'],
    {cwd: root, env, timeout: 10000});
  const exec = DatabaseSync.prototype.exec;
  let readOnly = false, reads = 0, writes = 0;
  t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
    if (readOnly && this.location('main') === path) {
      if (sql === 'BEGIN') reads++;
      if (sql === 'BEGIN IMMEDIATE') writes++;
    }
    return exec.call(this, sql);
  });
  host = await open({stateDir: directory});
  const submitted = await host.startSource('SELECT 19 AS id', {format: 'sql'});
  assert.equal((await submitted.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  await host.close();
  host = await open({stateDir: directory});
  const retained = await host.attach(submitted.ref);
  const retainedState = ({updated_at, result_availability, ...state}) => ({
    ...state,
    result_availability: Object.fromEntries(Object.entries(result_availability).map(
      ([name, {observed_at, ...availability}]) => [name, availability])),
  });
  const original = retainedState(await retained.status());
  const db = new DatabaseSync(path);
  try {
    const read = db.prepare("SELECT record_key AS key, revision, body FROM actql_records WHERE namespace = 'client_runs'");
    const records = read.all();
    assert.equal(records.length, 1);
    const [record] = records;
    const document = JSON.parse(Buffer.from(record.body).toString('utf8'));
    const definition = JSON.parse(document.run_definition);
    const previousId = definition.run_id;
    const foreignId = (previousId.startsWith('x') ? 'y' : 'x') + previousId.slice(1);
    const replacement = Buffer.from(JSON.stringify({...document,
      run_definition: document.run_definition.replace(JSON.stringify(previousId), JSON.stringify(foreignId))}));
    assert.notEqual(JSON.parse(JSON.parse(replacement.toString('utf8')).run_definition).run_id, previousId);
    assert.equal(replacement.length, record.body.byteLength);
    const replace = db.prepare("UPDATE actql_records SET body=? WHERE namespace='client_runs' AND record_key=?");
    readOnly = true;
    try {
      for (let i = 0; i < 3; i++) assert.deepEqual(retainedState(await retained.status()), original);
      assert.deepEqual(read.all(), records);
      assert.equal(replace.run(replacement, record.key).changes, 1);
      await assert.rejects(retained.status(), {code: 'RunStateObservationUnavailable'});
      assert.equal(read.get().revision, record.revision);
      assert.deepEqual(Buffer.from(read.get().body), replacement);
      assert.equal(replace.run(record.body, record.key).changes, 1);
      assert.deepEqual(retainedState(await retained.status()), original);
      assert(reads >= 3);
      assert.equal(writes, 0);
    } finally {
      readOnly = false;
      replace.run(record.body, record.key);
    }
  } finally {db.close();}
});

const savedWaitState = {version:'actql-run-state/0.1', run_id:'original', status:'needs_reconciliation',
    revision:7, updated_at:'2026-10-16T00:00:00.000Z', result_available:false,
    result_availability:{}, next_action:{kind:'reconcile_run', reason:'execution_unknown'},
    control:{revision:99, cancellation_requested:true, physical_stop:'unknown'}};

test('configured Local wait checks the request and authority before reading the saved status', async () => {
  const request = {until: null, since: null};
  const state = savedWaitState;
  const unexpected = () => assert.fail('Unauthorized wait must not read work or status');
  const failure = (code) => ({failure: Object.assign(new Error(code), {code})});
  assert.deepEqual(await moon.clientNodeWaitRun({...request, until: 'other', since: -1},
    unexpected, unexpected, unexpected, unexpected), failure('InvalidWaitCondition'));
  assert.deepEqual(await moon.clientNodeWaitRun({...request, since: -1},
    unexpected, unexpected, unexpected, unexpected), failure('InvalidWaitRevision'));
  assert.deepEqual(await moon.clientNodeWaitRun(request, async () => false, unexpected, unexpected, unexpected),
    failure('RunStateAccessDenied'));
  assert.deepEqual(await moon.clientNodeWaitRun({...request, since: 8}, async () => true,
    () => undefined, async () => {}, async () => state), failure('InvalidWaitRevision'));
  const returned = await moon.clientNodeWaitRun({...request, until: 'terminal'}, async () => true, () => undefined, async () => {}, async () => state);
  assert('state' in returned);
  assert.strictEqual(returned.state, state);
});

for (const [reason, code] of [['TimeoutError', 'WaitTimeout'], ['AbortError', 'WaitAborted']]) {
  test(`configured Local wait reobserves the same revision before ${code}`, {timeout: 5000}, async t => {
    const controller = new AbortController();
    const guard = setTimeout(() => controller.abort(new DOMException('Test deadline', 'TimeoutError')), 2000);
    t.after(() => clearTimeout(guard));
    const delays = [];
    const timer = globalThis.setTimeout;
    t.mock.method(globalThis, 'setTimeout', (callback, delay, ...args) => {
      delays.push(delay);
      return timer(callback, delay, ...args);
    });

    let reads = 0;
    const result = await moon.clientNodeWaitRun({until: null, since: savedWaitState.revision, signal: controller.signal},
      async () => true, () => undefined, async () => {}, async () => {
        reads++;
        if (reads === 2) controller.abort(new DOMException('Stop waiting', reason));
        return savedWaitState;
      });
    assert('failure' in result);
    assert.equal(result.failure.code, code);
    assert.equal(reads, 2);
    assert.deepEqual(delays, [100]);
  });
}

test('configured Local wait can stop during publication without consuming work or observing status', async () => {
  const entered = Promise.withResolvers();
  const work = Promise.withResolvers();
  const controller = new AbortController();
  const pending = moon.clientNodeWaitRun({until: null, since: null, signal: controller.signal},
    async () => true, () => {entered.resolve(); return work.promise;}, async () => {},
    () => assert.fail('Interrupted wait must not observe status'));
  await entered.promise;
  controller.abort(new DOMException('Deadline', 'TimeoutError'));
  const result = await pending;
  assert('failure' in result);
  assert.equal(result.failure.code, 'WaitTimeout');
  work.resolve();
  await work.promise;

  const original = new Error('Credential cleanup failure');
  const rejected = await moon.clientNodeWaitRun({until: null, since: null},
    async () => true, async () => {}, () => Promise.reject(original),
    () => assert.fail('Failed credential cleanup must not observe status'));
  assert('failure' in rejected);
  assert.strictEqual(rejected.failure, original);
});
