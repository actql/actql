import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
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

export async function runNativeEffectReviewExpiryScenario({root, binary, environment, run}: ReviewExpiryOptions) {
  const project = join(root, 'native-expired-effect-review');
  async function command(args: readonly string[], cwd = project) {
    const output = await run(args, cwd);
    assert.equal(output.signal, null);
    assert.equal(output.code, 0, output.stderr);
    return output.stdout;
  }
  const apple = process.platform === 'darwin';
  const library = join(root, apple ? 'effect-review-clock.dylib' : 'effect-review-clock.so');
  const compiled = spawnSync('cc', ['-Wall', '-Wextra', '-Werror', ...(apple ? ['-dynamiclib'] : ['-shared', '-fPIC']),
    '-x', 'c', '-', '-o', library, ...(apple ? [] : ['-ldl'])], {input: clockSource, encoding: 'utf8', timeout: 20_000});
  assert.equal(compiled.error, undefined);
  assert.equal(compiled.status, 0, compiled.stderr);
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
    env: {...environment, [apple ? 'DYLD_INSERT_LIBRARIES' : 'LD_PRELOAD']: library,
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
