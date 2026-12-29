import test from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createServer} from 'node:http';
import type {Socket} from 'node:net';
import type {Dispatcher} from 'undici';
import {once} from 'node:events';
import {channel} from 'node:diagnostics_channel';
import {setImmediate as turn} from 'node:timers/promises';

// Delay each SAME original _destroy, not a synthetic close callback/event.
// The physical SDK send and reader are real. The saved receipt belongs to
// this fixture; Common separately checks the nominal Store receipt.
const require = createRequire(import.meta.resolve('@actql/local-node/_internal/model-http-transport'));
const undici: typeof import('undici') = require('undici');
const OriginalClient = undici.Client;
type Body = Dispatcher.ResponseData['body'];
type ObservedClose<Owner> = {owner: Owner; finish?: () => void; closes: number};
const bodies: ObservedClose<Body>[] = [];
const sockets: ObservedClose<Socket>[] = [];
function delayOriginalClose<Owner extends Body | Socket>(owner: Owner): ObservedClose<Owner> {
  const destroy = owner._destroy;
  const record: ObservedClose<Owner> = {owner, closes: 0};
  owner.once('close', () => { record.closes++; });
  owner._destroy = function(error, callback) {
    assert.strictEqual(this, owner);
    assert.equal(record.finish, undefined, 'one original destruction');
    record.finish = () => {
      record.finish = undefined;
      Reflect.apply(destroy, owner, [error, callback]);
    };
  };
  return record;
}
const connected = channel('undici:client:connected');
const onConnected: Parameters<typeof connected.subscribe>[0] = message => {
  const {socket} = message as {socket: Socket};
  sockets.push(delayOriginalClose(socket));
};
connected.subscribe(onConnected);
undici.Client = new Proxy(OriginalClient, {construct(target, args) {
  const client = Reflect.construct(target, args, target) as InstanceType<typeof OriginalClient>;
  const request = client.request;
  const observeRequest = function(this: typeof client, options: Dispatcher.RequestOptions) {
    const pending = Reflect.apply(request, this, [options]) as Promise<Dispatcher.ResponseData>;
    return pending.then(response => {
      bodies.push(delayOriginalClose(response.body));
      return response;
    });
  };
  client.request = observeRequest as typeof request;
  return client;
}});
let physical: typeof import('@actql/local-node/_internal/model-http-transport');
let sdk: typeof import('./_internal/intercepted-request.mjs');
try {
  physical = await import('@actql/local-node/_internal/model-http-transport');
  sdk = await import('./_internal/intercepted-request.mjs');
} finally { undici.Client = OriginalClient; }

async function until<T>(read: () => T, accepted: (value: T) => boolean) {
  for (let index = 0; index < 1000; index++) {
    const value = read();
    if (accepted(value)) return value;
    await turn();
  }
  assert.fail('Original finite body/Socket boundary did not settle');
}

test('saved SDK decode waits for the original body close while the same socket close is pending',
  {timeout: 10000}, async t => {
    const firstBody = bodies.length, firstSocket = sockets.length;
    const wire = '{"choices":[{"index":0,"message":{"content":"{}"},"finish_reason":"stop"}],"usage":null}';
    const limits = {maxBytes: 512, maxChunkBytes: 512, maxChunks: 8,
      maxHeaderBytes: 1024, observedHeaders: ['content-type']};
    let sends = 0;
    let handle: ReturnType<typeof sdk.interceptSdkRequest> | undefined;
    const server = createServer((request, response) => {
      request.resume();
      sends++;
      response.setHeader('content-type', 'application/json');
      response.setHeader('x-unselected', 'original-header');
      response.end(wire);
    });
    t.after(async () => {
      for (const item of bodies.slice(firstBody)) item.finish?.();
      for (const item of sockets.slice(firstSocket)) item.finish?.();
      try {
        if (handle !== undefined) await until(() => sdk.cleanupSdkPreparation(handle), value => value === true);
      } finally {
        connected.unsubscribe(onConnected);
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
    });
    server.listen(0, '127.0.0.1'); await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const endpoint = `http://127.0.0.1:${address.port}/chat/completions`;
    const requestLimits = {maxBytes: 256, maxHeaderBytes: 1024, maxHeaders: 8};
    const fetch = physical.createOriginalUndiciFetch({endpoint, requestLimits,
      responseLimits: limits, physicalAcquisitionLimits: {
        maxPlaintextBytes: 65536, maxBorrowedBackingBytes: 131072, maxReads: 64}});
    handle = sdk.interceptSdkRequest({endpoint, maxRequestBytes: requestLimits.maxBytes,
      maxHeaderBytes: requestLimits.maxHeaderBytes, maxHeaders: requestLimits.maxHeaders, notify() {},
      async runSdk(intercepted, signal) {
        const response = await intercepted(endpoint, {method: 'POST', body: '{}', signal});
        return response.json();
      }});
    const original = handle;
    await until(() => sdk.pollSdkPreparation(original), value => value.kind === 'ready');
    sdk.prepareSdkTransport(original, {fetch, responseLimits: limits});
    assert.equal(sends, 0);
    sdk.startSdkTransport(original);
    const body = await until(() => bodies[firstBody], value => value?.finish !== undefined);
    assert.equal(body.owner.readableEnded, true, 'HTTP EOF alone is not the close event');
    assert.equal(body.closes, 0);
    for (let index = 0; index < 4; index++) {
      assert.equal(sdk.pollSdkTransport(original).kind, 'pending');
      assert.equal(sdk.sdkTransportRawObservation(original), undefined);
      assert.equal(sdk.pollSdkDecode(original).kind, 'pending');
      assert.equal(sdk.progressSdkOriginalIoCleanup(original), false);
      await turn();
    }
    assert.ok(body.finish);
    body.finish();
    await until(() => sdk.pollSdkTransport(original), value => value.kind === 'response');
    const raw = sdk.sdkTransportRawObservation(original);
    assert.ok(raw);
    assert.equal(await raw.readerRetirement, true);
    assert.equal(raw.transportComplete, true);
    assert.equal(raw.issue, undefined);
    assert.equal(Buffer.from(raw.body).toString('utf8'), wire);
    assert.deepEqual(raw.headers, [['content-type', 'application/json']]);
    assert.equal(sdk.pollSdkDecode(original).kind, 'pending');

    assert.equal(sdk.progressSdkOriginalIoCleanup(original), false);
    const socket = await until(() => sockets[firstSocket], value => value?.finish !== undefined);
    const backing = raw.body.buffer;
    const receipt = Object.freeze({});
    sdk.confirmSavedSdkTransportResponse(original, raw, {receipt, bytes: raw.body});
    await until(() => sdk.pollSdkDecode(original), value => value.kind === 'ready');
    const decoded = sdk.takeSavedSdkDecodedResult(original, receipt, raw.body);
    assert.deepEqual(decoded, JSON.parse(wire));
    assert.equal(body.closes, 1);
    assert.equal(socket.closes, 0);
    assert.strictEqual(sdk.sdkTransportRawObservation(original), raw);
    assert.strictEqual(raw.body.buffer, backing);
    assert.equal(sdk.cleanupSdkPreparation(original), false);
    assert.throws(() => sdk.startSdkTransport(original), {code: 'SdkTransportStartRefused'});

    assert.ok(socket.finish);
    socket.finish();
    await until(() => sdk.progressSdkOriginalIoCleanup(original), value => value === true);
    assert.equal(socket.closes, 1);
    assert.strictEqual(sdk.sdkTransportRawObservation(original), raw);
    await until(() => sdk.cleanupSdkPreparation(original), value => value === true);
    assert.equal(sends, 1);
    assert.deepEqual(decoded, JSON.parse(wire));
    assert.strictEqual(raw.body.buffer, backing);
    assert.equal(Buffer.from(raw.body).toString('utf8'), wire);
  });
