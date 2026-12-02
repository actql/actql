import test from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createServer} from 'node:http';
import {once} from 'node:events';
import type * as Undici from 'undici';

// Actual pinned Client/HTTP with a delegating response-access observer. This
// counts the original headers borrow, not heap bytes/GC, a Model ACK or grant.
const require = createRequire(import.meta.resolve('@actql/local-node/_internal/model-http-transport'));
const undici: typeof Undici = require('undici');
const OriginalClient = undici.Client;
let headersReads = 0;
let originalHeaders: Undici.Dispatcher.ResponseData['headers'] | undefined;
undici.Client = new Proxy(OriginalClient, {construct(target, args) {
  const client = Reflect.construct(target, args, target) as Undici.Client;
  const request = client.request;
  client.request = function(this: Undici.Client, options: Undici.Dispatcher.RequestOptions) {
    const requested = Reflect.apply(request, this, [options]) as Promise<Undici.Dispatcher.ResponseData>;
    return requested.then(response => new Proxy(response, {
      get(original, name, receiver) {
        if (name === 'headers') {headersReads++; originalHeaders = original.headers;}
        return Reflect.get(original, name, receiver);
      },
    }));
  } as typeof request;
  return client;
}});
let physical: typeof import('@actql/local-node/_internal/model-http-transport');
try { physical = await import('@actql/local-node/_internal/model-http-transport'); }
finally { undici.Client = OriginalClient; }

test('original headers are borrowed once without retaining the full response through every getter', async () => {
  const server = createServer((request, response) => {
    request.resume();
    response.setHeader('content-type', 'application/json');
    response.setHeader('x-many', ['a', 'b']);
    response.end('{}');
  });
  let call: ReturnType<typeof physical.prepareOriginalUndiciFetch>;
  try {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const endpoint = `http://127.0.0.1:${address.port}/chat/completions`;
    const limits = {maxBytes: 256, maxChunkBytes: 256, maxChunks: 8,
      maxHeaderBytes: 1024, observedHeaders: ['content-type']};
    const fetch = physical.createOriginalUndiciFetch({endpoint,
      requestLimits: {maxBytes: 256, maxHeaderBytes: 1024, maxHeaders: 8}, responseLimits: limits,
      physicalAcquisitionLimits: {maxPlaintextBytes: 65536, maxBorrowedBackingBytes: 131072, maxReads: 64}});
    call = physical.prepareOriginalUndiciFetch(fetch, endpoint, {method: 'POST', body: '{}', headers: [],
      redirect: 'error', signal: new AbortController().signal}, limits);
    assert.ok(call);
    const view = await call.invoke();
    // This counter did not acquire a reader. Settle its own original body
    // before assertion/cleanup, rather than waiting on unread EOF forever.
    await view.body.cancel();
    assert.equal(view.headers.get('CONTENT-TYPE'), 'application/json');
    assert.equal(view.headers.get('x-many'), 'a, b');
    assert.equal(view.headers.get('x-absent'), null);
    assert.equal(headersReads, 1, 'the response box is inspected once, not captured by every query');
    // The SAME original header map/duplicate array remains borrowed. Do not
    // silently copy or freeze it, manufacture defaults, or retire its alias.
    const duplicates = originalHeaders?.['x-many'];
    assert.ok(Array.isArray(duplicates));
    duplicates.push('c');
    assert.equal(view.headers.get('x-many'), 'a, b, c');
    assert.equal(headersReads, 1);
    assert.equal(await call.cleanup(), true);
    assert.equal(await call.cleanup(), true);
    assert.equal(view.headers.get('x-many'), 'a, b, c', 'escaped original header view is unchanged');
  } finally {
    if (call !== undefined) await call.cleanup();
    server.closeAllConnections();
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
});
