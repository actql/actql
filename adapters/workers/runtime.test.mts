import {build} from 'esbuild';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import assert from 'node:assert/strict';
import {createTestRuntime, runtimeProfile} from './runtime.mjs';

test('local harness explicitly disables optional external Request.cf metadata', () => {
  assert.equal(runtimeProfile.cf, false);
  assert.ok(Object.isFrozen(runtimeProfile));
});

test('real workerd has Node compatibility disabled and rejects outbound traffic', async () => {
  let attempts = 0;
  const runtime = createTestRuntime(`
    export default {async fetch() {
      const denied = await fetch('https://must-not-resolve.invalid/');
      return Response.json({process:typeof process, Buffer:typeof Buffer, status:denied.status});
    }};
  `, {onOutbound: () => attempts++, expectedOutbound: 1});
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    assert.deepEqual(await response.json(), {process:'undefined', Buffer:'undefined', status:503});
    assert.equal(attempts, 1);
  } finally { await runtime.dispose(); }
});

test('Node builtin module import is rejected by the runtime, not polyfilled', async () => {
  const runtime = createTestRuntime(`import fs from 'node:fs'; export default {
    fetch() { return new Response(String(fs)); }
  };`);
  let startup: unknown;
  try {
    await assert.rejects(runtime.ready, error => {
      startup = error;
      return (error as NodeJS.ErrnoException).code === 'ERR_RUNTIME_FAILURE' && /node:fs/.test((error as Error).message);
    });
  } finally {
    // This pinned harness also propagates its failed startup through dispose.
    // Only that same startup error is acceptable; other cleanup failures fail.
    try { await runtime.dispose(); }
    catch (error) { assert.equal(error, startup); }
  }
});

test('injected module-initialization I/O fails before a Worker can serve a request', async () => {
  let outgoing = 0;
  const runtime = createTestRuntime(`
    const initialized = await fetch('https://must-not-resolve.invalid/');
    export default { fetch() { return new Response(String(initialized.status)); } };
  `, {onOutbound: () => outgoing++});
  let startup: unknown;
  try {
    await assert.rejects(runtime.ready, error => {
      startup = error;
      return (error as NodeJS.ErrnoException).code === 'ERR_RUNTIME_FAILURE' && /global scope/.test((error as Error).message);
    });
    assert.equal(outgoing,0);
  } finally {
    try { await runtime.dispose(); }
    catch (error) { assert.equal(error,startup); }
  }
});

test('the common SDK port uses one lease on workerd without Node compatibility', async () => {
  const {outputFiles} = await build({
    entryPoints: [fileURLToPath(new URL('./sdk-port.fixture.mjs', import.meta.url))],
    bundle: true, platform: 'browser', format: 'esm', write: false, minify: true,
  });
  const runtime = createTestRuntime(outputFiles[0].text);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    if (!response.ok) assert.fail(await response.text());
    assert.deepEqual(await response.json(), {
      status: 'succeeded', waited: 'succeeded', rows: [{label: '日本'}], cancellation: 'already_satisfied',
      events: ['connect', 'submit', 'status', 'wait', 'read', 'cancel', 'seal', 'release', 'close'],
    });
  } finally { await runtime.dispose(); }
});
