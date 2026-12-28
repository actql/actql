import assert from 'node:assert/strict';
import test from 'node:test';
import {build} from 'esbuild';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import {runtimeProfile} from './runtime.mjs';

test('installed Workerd Source attributes only the timer that stopped the original transport', async () => {
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {workerdHttp} from './host-http.mjs';
      const nativeFetch = globalThis.fetch;

      async function trial(mode) {
        const peer = new DOMException('PeerDisconnected', 'AbortError');
        let fetches = 0, pulls = 0, cancelCalls = 0, releases = 0;
        let returnedResponse, signalReason, failure, elapsed;
        globalThis.fetch = async request => {
          fetches++;
          if (mode === 'native') return nativeFetch(request);
          let source;
          const body = new ReadableStream({
            type: 'bytes',
            start(controller) {source = controller;},
            pull(controller) {
              pulls++;
              if (pulls === 1) controller.enqueue(new Uint8Array([7, 8]));
              else if (mode === 'peer') controller.error(peer);
            },
          });
          request.signal.addEventListener('abort', () => {
            signalReason = request.signal.reason;
            source.error(signalReason);
          }, {once: true});
          const response = new Response(body);
          const borrow = response.body.getReader.bind(response.body);
          response.body.getReader = options => {
            const original = borrow(options);
            const cancel = original.cancel.bind(original);
            const read = original.read.bind(original);
          original.read = buffer => {
            if (buffer.byteLength !== 2) throw new Error('Source did not borrow the original read width');
            return read(buffer);
          };
          const release = original.releaseLock.bind(original);
            original.cancel = () => {cancelCalls++; return cancel();};
            original.releaseLock = () => {releases++; release();};
            return original;
          };
          returnedResponse = response;
          return response;
        };

        const host = workerdHttp({clientWorkerdHttp: () => ({$tag: 1, _0: 16})});
        const compared = mode === 'ordinary' || mode === 'keyed-after-prepare';
        const lifetime = compared || mode === 'held' ? 520 : mode === 'native' ? 400 : 240;
        const ordinary = compared ? 240 : 680;
        const expiresAt = Date.now() + lifetime;
        if (mode === 'keyed') {
          let refused = false;
          try {
            await host.prepareSource(undefined, 16, 17, 0, 'https://original.invalid',
              'https://original.invalid/body', new TextEncoder().encode('token'),
              {name: 'authorization', prefix: 'Bearer '}, expiresAt, ordinary, 'GET', [], [], [], '', true);
          } catch (error) {
            if (error.message !== 'InvalidInstalledSourceHttp') throw error;
            refused = true;
          }
          if (!refused || fetches !== 0) throw new Error('Oversized Source read width was admitted');
        }
        const port = await host.prepareSource(undefined, 16, 2, 0, 'https://original.invalid',
          'https://original.invalid/body', new TextEncoder().encode('token'),
          {name: 'authorization', prefix: 'Bearer '}, expiresAt, ordinary, 'GET', [], [], [], '', mode !== 'credential');
        const waitUntil = target => new Promise(resolve => setTimeout(resolve, Math.max(1, target - Date.now())));
        if (mode === 'held' || mode === 'keyed-after-prepare') await waitUntil(expiresAt - 120);
        if (mode === 'expired') await waitUntil(expiresAt + 20);

        const invokedAt = Date.now();
        let reader, first;
        try {
          reader = (await port.invoke()).body.getReader();
          first = Array.from((await reader.read()).value);
          await reader.read();
        } catch (error) {
          failure = error;
          elapsed = Date.now() - invokedAt;
        } finally {
          reader?.releaseLock();
        }
        const returns = await Promise.all([port.cleanup(), port.cleanup()]);
        return {first, fetches, pulls, cancelCalls, releases, returns,
          locked: returnedResponse?.body.locked ?? false,
          reason: failure?.code === 'OriginalKeyedSourceDeadline' ? failure.code : failure?.name,
          message: mode === 'peer' || mode === 'expired' ? failure?.message : undefined,
          heldOriginalDeadline: mode === 'held' ? elapsed < lifetime : undefined,
          originalFailure: mode === 'native' ? undefined : mode === 'peer' ? failure === peer : failure === signalReason};
      }

      export default {async fetch() {
        const results = {};
        for (const mode of ['keyed', 'held', 'ordinary', 'keyed-after-prepare', 'credential', 'peer', 'native', 'expired']) {
          try {
            results[mode] = await trial(mode);
          } catch (error) {
            return new Response(mode + ': ' + error.stack, {status: 500});
          }
        }
        return Response.json(results);
      }};
    `},
    bundle: true, write: false, platform: 'browser', format: 'esm',
  });
  const visits: {url: string; authentication: string | null}[] = [];
  const runtime = new Miniflare(convertV4MiniflareOptions({
    modules: true, script: outputFiles[0].text, ...runtimeProfile,
    outboundService(request) {
      visits.push({url: request.url, authentication: request.headers.get('authorization')});
      return new Response(new ReadableStream<Uint8Array>({
        start(controller) { controller.enqueue(Uint8Array.of(7, 8)); },
        async pull(controller) {
          await new Promise(resolve => setTimeout(resolve, 1000));
          controller.close();
        },
      }));
    },
  }));
  try {
    const response = await runtime.dispatchFetch('http://worker.test/');
    if (!response.ok) assert.fail(await response.text());
    const observed = await response.json();
    const body = {first: [7, 8], fetches: 1, pulls: 2, cancelCalls: 1, releases: 1,
      returns: [true, true], locked: false, originalFailure: true};
    assert.deepEqual(observed, {
      keyed: {...body, reason: 'OriginalKeyedSourceDeadline'},
      held: {...body, reason: 'OriginalKeyedSourceDeadline', heldOriginalDeadline: true},
      ordinary: {...body, reason: 'AbortError'},
      'keyed-after-prepare': {...body, reason: 'OriginalKeyedSourceDeadline'},
      credential: {...body, reason: 'AbortError'},
      peer: {...body, reason: 'AbortError', message: 'PeerDisconnected'},
      native: {first: [7, 8], fetches: 1, pulls: 0, cancelCalls: 0, releases: 0, returns: [true, true],
        locked: false, reason: 'OriginalKeyedSourceDeadline'},
      expired: {fetches: 0, pulls: 0, cancelCalls: 0, releases: 0, returns: [true, true],
        locked: false, reason: 'Error', message: 'OriginalHttpExpired', originalFailure: false},
    });
    assert.deepEqual(visits, [{url: 'https://original.invalid/body', authentication: 'Bearer token'}]);
  } finally {await runtime.dispose();}
});
