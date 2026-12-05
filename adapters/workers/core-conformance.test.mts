import assert from 'node:assert/strict';
import test from 'node:test';
import {buildConformance} from './build.mjs';
import {createTestRuntime} from './runtime.mjs';

type StatusObservation = Readonly<{
  status: Readonly<{
    run_id: string;
    status: string;
    revision: number;
    control: Readonly<{revision: number; cancellation_requested: boolean}>;
    result_available: boolean;
  }> | null;
  cause: string | null;
  trace: readonly string[];
  savedRevision: number;
}>;

test('shared Run status confirms a lost COMMIT reply inside the original Journal read on workerd', async t => {
  const {source} = await buildConformance();
  const runtime = createTestRuntime(source);
  try {
    for (const [mode, match, savedRevision, confirmed] of [
      ['lost-committed', 'matched', 7, true],
      ['lost-uncommitted', 'mismatched', 6, false],
      ['lost-read-interrupted', 'matched', 7, false],
      ['lost-cancelled', 'matched', 7, true],
    ] as const) {
      await t.test(mode, async () => {
        const response = await runtime.dispatchFetch('http://worker.test/core/status', {method: 'POST', body: mode});
        assert.equal(response.status, 200, await response.clone().text());
        assert.ok(Number(response.headers.get('x-test-scheduler-turns')) > 0);
        const actual = await response.json() as StatusObservation;
        const cancellation = mode === 'lost-cancelled' ? ['cancel'] : [];
        assert.deepEqual(actual.trace, ['read', 'read', 'cas', ...cancellation, 'read-attempt', match, 'release']);
        assert.equal(actual.savedRevision, savedRevision);
        if (confirmed) {
          assert.equal(actual.cause, null);
          assert.ok(actual.status);
          assert.equal(actual.status.run_id, 'saved-manifest-fixture');
          assert.equal(actual.status.status, 'succeeded');
          assert.equal(actual.status.revision, 8);
          assert.equal(actual.status.result_available, true);
          assert.equal(actual.status.control.revision, 3);
          assert.equal(actual.status.control.cancellation_requested, false);
        } else {
          assert.equal(actual.status, null);
          assert.equal(actual.cause, 'COMMIT reply lost');
        }
      });
    }
  } finally {
    await runtime.dispose();
  }
});
