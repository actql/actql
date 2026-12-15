import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

const clockSource = String.raw`
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>
#ifndef __APPLE__
#include <dlfcn.h>
#endif

static int review_clock(struct timeval *value, void *zone) {
  const char *selected = getenv("ACTQL_TEST_EFFECT_REVIEW_CLOCK_MS");
  if (!selected) {
#ifdef __APPLE__
    return gettimeofday(value, zone);
#else
    int (*original)(struct timeval *, void *) = dlsym(RTLD_NEXT, "gettimeofday");
    return original ? original(value, zone) : -1;
#endif
  }
  char *end;
  int64_t ms = strtoimax(selected, &end, 10);
  if (ms <= 0 || *end) return -1;
  value->tv_sec = ms / 1000;
  value->tv_usec = (ms % 1000) * 1000;
  static int seen;
  if (!seen) {
    seen = 1;
    fprintf(stderr, "ACTQL_TEST_EFFECT_REVIEW_CLOCK_APPLIED %" PRId64 "\n", ms);
  }
  return 0;
}

#ifdef __APPLE__
__attribute__((used, section("__DATA,__interpose")))
static const struct {
  int (*replacement)(struct timeval *, void *);
  int (*original)(struct timeval *, void *);
} review_clock_interpose = {review_clock, gettimeofday};
#else
int gettimeofday(struct timeval *value, void *zone) {
  return review_clock(value, zone);
}
#endif
`;

type NativeCommandResult = {code: number | string | null; signal: string | null; stdout: string; stderr: string};
type ReviewExpiryOptions = {
  root: string;
  binary: string;
  environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<NativeCommandResult>;
};

function compileReviewClock(root: string) {
  const apple = process.platform === 'darwin';
  const library = join(root, apple ? 'effect-review-clock.dylib' : 'effect-review-clock.so');
  const compiled = spawnSync('cc', ['-Wall', '-Wextra', '-Werror', ...(apple ? ['-dynamiclib'] : ['-shared', '-fPIC']),
    '-x', 'c', '-', '-o', library, ...(apple ? [] : ['-ldl'])], {input: clockSource, encoding: 'utf8', timeout: 20_000});
  assert.equal(compiled.error, undefined);
  assert.equal(compiled.status, 0, compiled.stderr);
  return {[apple ? 'DYLD_INSERT_LIBRARIES' : 'LD_PRELOAD']: library};
}

export async function runNativeEffectReviewExpiryScenario({root, binary, environment, run}: ReviewExpiryOptions) {
  const project = join(root, 'native-expired-effect-review');
  async function command(args: readonly string[], cwd = project) {
    const output = await run(args, cwd);
    assert.equal(output.signal, null);
    assert.equal(output.code, 0, output.stderr);
    return output.stdout;
  }
  const clock = compileReviewClock(root);
  await command(['init', '--template', 'deal-review-mock', project], root);
  const target = join(project, 'mock/data.json');
  const originalTarget = await readFile(target);
  const started = JSON.parse(await command(['run', 'deal-review.aql', '--stop-before', 'commit', '--json']));
  assert.equal(started.status, 'waiting_checkpoint');
  assert.match(await command(['status', started.run_id]), /Stored Effect Preview/u);

  function durable() {
    const db = new DatabaseSync(join(project, '.actql/state/client.sqlite3'), {readOnly: true});
    try {
      const runs = db.prepare("SELECT body FROM actql_records WHERE namespace='client_runs'").all();
      assert.equal(runs.length, 1);
      assert(runs[0].body instanceof Uint8Array);
      const row = JSON.parse(Buffer.from(runs[0].body).toString('utf8'));
      const checkpoint = JSON.parse(row.checkpoint);
      const wire = JSON.parse(checkpoint.checkpoint);
      const preview = db.prepare("SELECT length(body) AS bytes FROM actql_records WHERE namespace='effect_preview_custody'").all();
      const marker = db.prepare("SELECT record_key AS cid, CAST(body AS TEXT) AS tag FROM actql_records WHERE namespace='expired_checkpoint_review'").all();
      const reservations = db.prepare("SELECT reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity WHERE namespace='publication_payload' AND reservation_key LIKE 'effect-preview:%'").all();
      return {runId: wire.run_id, cid: wire.checkpoint_cid, id: wire.checkpoint_id,
        expiry: Date.parse(wire.expires_at), state: JSON.parse(checkpoint.state).status,
        effects: checkpoint.effect_ledger, preview, marker, reservations};
    } finally {
      db.close();
    }
  }
  const before = durable();
  assert.equal(before.runId, started.run_id);
  assert.equal(before.state, 'waiting_checkpoint');
  assert.equal(before.preview.length, 1);
  const ciphertextBytes = Number(before.preview[0].bytes);
  assert(ciphertextBytes > 0);
  assert.deepEqual(before.reservations.map(row => ({...row})), [{bytes: ciphertextBytes, objects: 1}]);
  assert.deepEqual(before.marker, []);
  assert.deepEqual(before.effects, []);
  assert(Number.isSafeInteger(before.expiry));
  const expiredAt = String(before.expiry + 1);
  // Only the separate installed Native child sees the fixture wall clock. It
  // must still regain the original Host, authority and Store in the normal way.
  const expired = spawnSync(binary, ['status', before.runId], {cwd: project, timeout: 60_000, encoding: 'utf8',
    env: {...environment, ...clock,
      ACTQL_TEST_EFFECT_REVIEW_CLOCK_MS: expiredAt}});
  assert.equal(expired.error, undefined);
  assert.equal(expired.signal, null);
  assert.equal(expired.status, 1, expired.stderr);
  assert(expired.stderr.split('\n').includes(`ACTQL_TEST_EFFECT_REVIEW_CLOCK_APPLIED ${expiredAt}`), expired.stderr);
  assert.match(expired.stderr, /CheckpointExpired/u);
  assert.doesNotMatch(expired.stdout, /Stored Effect Preview/u);
  const after = durable();
  assert.equal(after.runId, before.runId);
  assert.equal(after.state, 'cancelled');
  assert.deepEqual(after.preview, []);
  assert.deepEqual(after.reservations, []);
  assert.deepEqual(after.marker.map(row => ({...row})), [{cid: before.cid, tag: 'expired\n' + before.id}]);
  assert.deepEqual(after.effects, []);
  assert.deepEqual(await readFile(target), originalTarget);
  return {ciphertextBytesBefore: ciphertextBytes, ciphertextBytesAfter: 0, reservedBytesAfter: 0, additionalEffectWrites: 0};
}

export async function runNativeUnselectedEffectReviewExpiryScenario({root, binary, environment, run}: ReviewExpiryOptions) {
  const clock = compileReviewClock(root);
  const pageSize = 16;
  const fixtureKey = (index: number, fill: '0' | 'f' = '0') => index.toString(16).padStart(64, fill);
  const damaged = Buffer.from('{invalid checkpoint locator');
  async function exercise(tail: number) {
    const project = join(root, `native-unselected-expired-review-${tail}`);
    async function command(args: readonly string[], cwd = project) {
      const output = await run(args, cwd);
      assert.equal(output.signal, null);
      assert.equal(output.code, 0, output.stderr);
      return output.stdout;
    }
    await command(['init', '--template', 'deal-review-mock', project], root);
    const target = join(project, 'mock/data.json');
    const originalTarget = await readFile(target);
    const waiting = JSON.parse(await command(['run', 'deal-review.aql', '--stop-before', 'commit', '--json']));
    assert.equal(waiting.status, 'waiting_checkpoint');
    await writeFile(join(project, 'values.aql'), 'SELECT 17 AS id |> RESULT answer;\n', {flag: 'wx'});
    const values = JSON.parse(await command(['run', 'values.aql', '--format', 'aql', '--json']));
    assert.equal(values.status, 'succeeded');

    const dbPath = join(project, '.actql/state/client.sqlite3');
    const journal = new DatabaseSync(dbPath, {readOnly: true});
    let submissions;
    let expiresAt: number;
    let healthyCid: string;
    try {
      submissions = journal.prepare("SELECT body FROM actql_records WHERE namespace='client_run_id_index'").all();
      assert.equal(submissions.length, 2);
      const runs = journal.prepare("SELECT body FROM actql_records WHERE namespace='client_runs'").all();
      const row = runs.map(value => {
        assert(value.body instanceof Uint8Array);
        return JSON.parse(Buffer.from(value.body).toString('utf8'));
      }).find(value => JSON.parse(value.run_definition).run_id === waiting.run_id);
      const checkpoint = JSON.parse(JSON.parse(row.checkpoint).checkpoint);
      expiresAt = Date.parse(checkpoint.expires_at);
      assert(Number.isSafeInteger(expiresAt));
      assert(typeof checkpoint.checkpoint_cid === 'string');
      healthyCid = checkpoint.checkpoint_cid;
      const [locator] = journal.prepare("SELECT record_key FROM actql_records WHERE namespace='client_checkpoint_id_index'").all();
      assert(typeof locator?.record_key === 'string');
      assert(locator.record_key > fixtureKey(pageSize + 1));
      assert(locator.record_key < fixtureKey(1, 'f'));
    } finally {journal.close();}

    const submissionFile = 'values-submission.json', runFile = 'values-run.json';
    let found = false;
    for (const {body} of submissions) {
      assert(body instanceof Uint8Array);
      await writeFile(join(project, submissionFile), body);
      const original = JSON.parse(await command(['lookup-submission', '--submission-ref-file', submissionFile]));
      if (original.requestId !== values.run_id) continue;
      await writeFile(join(project, runFile), JSON.stringify(original.ref), {flag: 'wx'});
      found = true;
      break;
    }
    assert.equal(found, true);
    const fixture = new DatabaseSync(dbPath);
    try {
      const insert = fixture.prepare("INSERT INTO actql_records VALUES ('client_checkpoint_id_index', ?, 0, ?)");
      for (let index = 1; index <= pageSize + 1; index++) insert.run(fixtureKey(index), damaged);
      for (let index = 1; index <= tail; index++) insert.run(fixtureKey(index, 'f'), damaged);
    } finally {fixture.close();}

    function observe() {
      const database = new DatabaseSync(dbPath, {readOnly: true});
      try {
        const cursor = database.prepare("SELECT CAST(body AS TEXT) AS key FROM actql_records WHERE namespace='native_expired_review_cursor'").all();
        const preview = database.prepare("SELECT coalesce(sum(length(body)),0) AS bytes FROM actql_records WHERE namespace='effect_preview_custody'").get()?.bytes;
        const reserved = database.prepare("SELECT coalesce(sum(reserved_bytes),0) AS bytes FROM actql_capacity WHERE namespace='publication_payload' AND reservation_key LIKE 'effect-preview:%'").get()?.bytes;
        const marker = database.prepare("SELECT record_key AS cid FROM actql_records WHERE namespace='expired_checkpoint_review'").all();
        const broken = database.prepare("SELECT body FROM actql_records WHERE namespace='client_checkpoint_id_index' AND record_key=?").get(fixtureKey(pageSize + 1))?.body;
        assert(broken instanceof Uint8Array && Buffer.from(broken).equals(damaged));
        return {cursor: cursor.map(row => row.key), preview, reserved, markers: marker.map(row => row.cid)};
      } finally {database.close();}
    }
    function inspect() {
      const at = String(expiresAt + 1);
      const result = spawnSync(binary, ['--mode', 'local', 'delivery-attempt', '--submission-ref-file', submissionFile,
        '--ref-file', runFile, '--result-name', 'answer', '--purpose', 'cli-read', '--attempt-id', 'review-recovery-probe'],
      {cwd: project, timeout: 60_000, encoding: 'utf8', env: {...environment, ...clock,
        ACTQL_TEST_EFFECT_REVIEW_CLOCK_MS: at, ACTQL_NATIVE_TIMINGS: '1'}});
      assert.ifError(result.error);
      assert.equal(result.signal, null);
      assert.equal(result.status, 0, result.stderr);
      assert(result.stderr.split('\n').includes(`ACTQL_TEST_EFFECT_REVIEW_CLOCK_APPLIED ${at}`), result.stderr);
      const prefix = 'ACTQL_NATIVE_COUNTER ';
      const counts = result.stderr.split('\n').filter(line => line.startsWith(prefix))
        .map(line => JSON.parse(line.slice(prefix.length))).filter(counter => counter.name === 'sqlite_step_calls');
      assert.equal(counts.length, 1);
      assert(Number.isSafeInteger(counts[0].count) && counts[0].count > 0);
      return {reply: JSON.parse(result.stdout), sqliteSteps: counts[0].count};
    }
    const before = observe();
    assert(typeof before.preview === 'number' && before.preview > 0);
    assert.deepEqual(before, {cursor: [], preview: before.preview, reserved: before.preview, markers: []});
    const first = inspect();
    assert.equal(first.reply.history, 'unresolved');
    assert.deepEqual(observe(), {...before, cursor: [fixtureKey(pageSize)]});
    const second = inspect();
    assert.deepEqual(second.reply, first.reply);
    const recovered = observe();
    assert.equal(recovered.preview, 0);
    assert.equal(recovered.reserved, 0);
    assert.deepEqual(recovered.markers, [healthyCid]);
    assert.equal(recovered.cursor.length, tail === 0 ? 0 : 1);
    if (tail !== 0) {
      assert.deepEqual(inspect().reply, first.reply);
      assert.deepEqual(observe(), {...recovered, cursor: []});
    }
    assert.deepEqual(await readFile(target), originalTarget);
    return {firstPageSteps: first.sqliteSteps, secondPageSteps: second.sqliteSteps};
  }
  const short = await exercise(0);
  const long = await exercise(64);
  assert.equal(long.firstPageSteps, short.firstPageSteps);
  return {pageSize, extraLocators: 64, short, long};
}
