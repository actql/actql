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

test('Workerd returns the original fetch reader on refusal, cancellation and EOF', async () => {
  const {build} = await import('esbuild');
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {prepareWorkerdFetch} from './host-http.mjs';
      export default {async fetch() {
        const open = (headers = []) => {
          const controller = new AbortController();
          const request = new Request('https://original.invalid/data', {
            signal: controller.signal, redirect: 'manual',
          });
          return prepareWorkerdFetch(request, controller, Date.now() + 10000, 3, headers);
        };
        const stopped = open();
        const before = await stopped.cleanup();
        let refused = false;
        try { await stopped.invoke(); } catch { refused = true; }
        const partial = open();
        const first = (await partial.invoke()).body.getReader();
        const length = (await first.read()).value.length;
        const cancelled = await partial.cleanup();
        const again = await partial.cleanup();
        const complete = open(['content-type']);
        const reply = await complete.invoke();
        const reader = reply.body.getReader();
        const chunks = [];
        for (;;) {
          const item = await reader.read();
          if (item.done) break;
          if (!item.value.length || item.value.length > 3) throw new Error('ReadOutsideWindow');
          chunks.push(...item.value);
        }
        reader.releaseLock();
        let duplicate = false;
        try { await complete.invoke(); } catch { duplicate = true; }
        return Response.json({before, refused, length, cancelled, again, duplicate,
          body: new TextDecoder().decode(new Uint8Array(chunks)),
          status: reply.status, returned: await complete.cleanup()});
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const runtime = createTestRuntime(outputFiles[0].text, {expectedOutbound: 2});
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    assert.deepEqual(await response.json(), {before: true, refused: true, length: 3,
      cancelled: true, again: true, duplicate: true, body: 'outbound network forbidden by conformance harness',
      status: 503, returned: true});
  } finally { await runtime.dispose(); }
});
