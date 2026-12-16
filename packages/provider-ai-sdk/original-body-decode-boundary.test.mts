import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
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
// Entry, saved receipt and Common projection below are explicit doubles.
// This verifies physical ordering, not numerical capacity or public adoption.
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
let port: typeof import('./_internal/model-port.mjs');
try {
  physical = await import('@actql/local-node/_internal/model-http-transport');
  sdk = await import('./_internal/intercepted-request.mjs');
  port = await import('./_internal/model-port.mjs');
} finally { undici.Client = OriginalClient; }

type Moon = Parameters<typeof port.createSdkStructuredModelPreflight>[0]['moon'];
type Raw = NonNullable<ReturnType<typeof sdk.sdkTransportRawObservation>>;
type Observation = {inner: {kind: string}; quiescent: boolean};
type Call = {poll(): Observation; cleanup(): boolean};
type Plan = {start(entry: unknown): Call | undefined};

async function until<T>(read: () => T, accepted: (value: T) => boolean) {
  for (let index = 0; index < 1000; index++) {
    const value = read();
    if (accepted(value)) return value;
    await turn();
  }
  assert.fail('Original finite body/Socket boundary did not settle');
}

test('normal saved Chat projection follows same body close but not delayed Socket close',
  {timeout: 10000}, async t => {
    const firstBody = bodies.length, firstSocket = sockets.length;
    const wire = '{"choices":[{"index":0,"message":{"content":"{}"},"finish_reason":"stop"}],"usage":null}';
    const limits = {maxBytes: 512, maxChunkBytes: 512, maxChunks: 8,
      maxHeaderBytes: 1024, observedHeaders: ['content-type']};
    let sends = 0, saves = 0, projections = 0, holdingReleased = false;
    let raw: Raw | undefined;
    let handle: ReturnType<typeof sdk.interceptSdkRequest> | undefined;
    let call: Call | undefined;
    const server = createServer((request, response) => {
      request.resume(); sends++;
      response.setHeader('content-type', 'application/json');
      response.setHeader('x-unselected', 'original-header');
      response.end(wire);
    });
    t.after(async () => {
      for (const item of bodies.slice(firstBody)) item.finish?.();
      for (const item of sockets.slice(firstSocket)) item.finish?.();
      holdingReleased = true;
      try {
        const originalCall = call;
        if (originalCall !== undefined) await until(() => originalCall.cleanup(), value => value === true);
        else if (handle !== undefined) await until(() => sdk.cleanupSdkPreparation(handle), value => value === true);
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
    const fetch = physical.createOriginalUndiciFetch({endpoint,
      requestLimits: {maxBytes: 256, maxHeaderBytes: 1024, maxHeaders: 8},
      responseLimits: limits, physicalAcquisitionLimits: {
        maxPlaintextBytes: 65536, maxBorrowedBackingBytes: 131072, maxReads: 64}});
    handle = sdk.interceptSdkRequest({endpoint, maxRequestBytes: 256,
      maxHeaderBytes: 1024, maxHeaders: 8, notify() {},
      async runSdk(intercepted, signal) {
        const response = await intercepted(endpoint, {method: 'POST', body: '{}', signal});
        return response.json();
      }});
    const request = Object.freeze({original: Symbol('request double')});
    const entry = Object.freeze({original: Symbol('Entry double')});
    const moon: Partial<Moon> = {
      clientProgramOwnNodeModelRawResponse,
      clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
      clientProgramModelStructuredRequestPlan: (...args) => ({start: args.at(-2)}),
      clientProgramModelPhysicalCallForRequest(actual, original, poll, cancel, cleanup) {
        assert.strictEqual(actual, entry); assert.strictEqual(original, request);
        return {poll, cancel, cleanup};
      },
      clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
      clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
      clientProgramModelPhysicalSavedStructured(original, receipt, bytes) {
        projections++;
        assert.equal(bodies[firstBody].closes, 1, 'actual same body must have closed');
        assert.equal(sockets[firstSocket].closes, 0, 'Socket ACK is still separate');
        assert.strictEqual(original, call);
        assert.ok(raw);
        assert.strictEqual(bytes, raw.body);
        return {kind: 'saved', receipt};
      },
      clientProgramModelPhysicalIoObservation: (original, quiescent, inner) =>
        ({original, quiescent, inner}),
    };
    const owner = port.createSdkStructuredModelPreflight({moon: moon as Moon, request, preparation: handle,
      profile: {}, installation: {}, quantities: {tokens: 1n, costUnits: 0n, durationMs: 1n},
      fetch, responseLimits: limits, checked: value => value, notify() {},
      observeAt: () => '2026-10-16T00:00:00.000Z',
      persistRaw(original, observed) {
        assert.strictEqual(original, call); saves++; raw = observed;
        return {receipt: {raw, original: Symbol('saved receipt double')}, bytes: raw.body};
      }, cleanupRaw: () => holdingReleased}, Object.freeze({}));
    const preflight = owner.preflight as {advance(): {_0: boolean; _1?: Plan}};
    const {_1: plan} = await until(() => preflight.advance(), value => value._0);
    assert.ok(plan);
    const selected = plan.start(entry);
    assert.ok(selected);
    call = selected;
    const body = await until(() => bodies[firstBody], value => value?.finish !== undefined);
    assert.equal(body.owner.readableEnded, true, 'HTTP EOF alone is not the close event');
    assert.equal(body.closes, 0);
    for (let index = 0; index < 4; index++) {
      assert.equal(selected.poll().inner.kind, 'pending');
      assert.equal(sdk.pollSdkTransport(handle).kind, 'pending');
      assert.equal(saves, 0); assert.equal(projections, 0);
      await turn();
    }
    assert.ok(body.finish);
    body.finish();
    const observed = await until(() => selected.poll(), value => value.inner?.kind === 'saved');
    assert.ok(raw);
    assert.equal(await raw.readerRetirement, true);
    assert.equal(raw.transportComplete, true);
    assert.equal(raw.issue, undefined);
    assert.equal(Buffer.from(raw.body).toString('utf8'), wire);
    assert.deepEqual(raw.headers, [['content-type', 'application/json']]);
    assert.equal(observed.quiescent, false);
    const originalView = observed.inner;
    assert.equal(call.cleanup(), false, 'Store/raw holding is still pending');
    const socket = await until(() => sockets[firstSocket], value => value?.finish !== undefined);
    assert.equal(socket.closes, 0);
    assert.ok(socket.finish);
    socket.finish();
    const closed = await until(() => selected.poll(), value => value.quiescent === true);
    assert.strictEqual(closed.inner, originalView);
    assert.equal(body.closes, 1); assert.equal(socket.closes, 1);
    assert.equal(call.cleanup(), false);
    holdingReleased = true;
    await until(() => selected.cleanup(), value => value === true);
    assert.equal(plan.start(entry), undefined);
    assert.equal(sends, 1); assert.equal(saves, 1); assert.equal(projections, 1);
    assert.equal(Buffer.from(raw.body).toString('utf8'), wire, 'escaped raw stays unchanged');
  });
