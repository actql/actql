import test from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createServer, type ServerResponse} from 'node:http';
import type {Socket} from 'node:net';
import type {Dispatcher} from 'undici';
import {once} from 'node:events';
import {setImmediate as turn} from 'node:timers/promises';
import {channel} from 'node:diagnostics_channel';

// Delegating observers only: the same pinned Client, BodyReadable and real
// original _destroy drive closure. No fixture callback manufactures an ACK.
const require = createRequire(import.meta.resolve('@actql/local-node/_internal/model-http-transport'));
const undici: typeof import('undici') = require('undici');
const OriginalClient = undici.Client;
type Body = Dispatcher.ResponseData['body'];
const bodies: {body: Body; iterators: number; closes: number; finish?: () => void}[] = [];
const sockets: {socket: Socket; closes: number}[] = [];
const connected = channel('undici:client:connected');
const observeSocket: Parameters<typeof connected.subscribe>[0] = message => {
  // The pinned Undici client emits this diagnostic event.
  const {socket} = message as {socket: Socket};
  const record = {socket, closes: 0};
  socket.once('close', () => { record.closes++; });
  sockets.push(record);
};
connected.subscribe(observeSocket);
undici.Client = new Proxy(OriginalClient, {construct(target, args) {
  const client = Reflect.construct(target, args, target) as InstanceType<typeof OriginalClient>;
  const request = client.request;
  const observeRequest = function(this: typeof client, options: Dispatcher.RequestOptions) {
    const pending = Reflect.apply(request, this, [options]) as Promise<Dispatcher.ResponseData>;
    return pending.then(response => {
      const body = response.body;
      const record: typeof bodies[number] = {body, iterators: 0, closes: 0};
      const iterator = body[Symbol.asyncIterator];
      body[Symbol.asyncIterator] = function(...args: Parameters<typeof iterator>) {
        record.iterators++;
        return Reflect.apply(iterator, this, args);
      };
      body.once('close', () => { record.closes++; });
      if (response.headers['content-type'] === 'é'.repeat(700)) {
        const destroy = body._destroy;
        body._destroy = function(error, callback) {
          const owner = this;
          record.finish = () => {
            record.finish = undefined;
            Reflect.apply(destroy, owner, [error, callback]);
          };
        };
      }
      bodies.push(record);
      return response;
    });
  };
  // This fixture observes the Promise overload used by the original transport.
  client.request = observeRequest as typeof request;
  return client;
}});
let physical: typeof import('@actql/local-node/_internal/model-http-transport');
let sdk: typeof import('./_internal/intercepted-request.mjs');
let chat: typeof import('./selected-chat.fixture.mjs');
try {
  physical = await import('@actql/local-node/_internal/model-http-transport');
  sdk = await import('./_internal/intercepted-request.mjs');
  chat = await import('./selected-chat.fixture.mjs');
} finally { undici.Client = OriginalClient; }

const requestLimits = {maxBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16};
const responseLimits = {maxBytes: 4096, maxChunkBytes: 512, maxChunks: 16,
  maxHeaderBytes: 1024, observedHeaders: ['content-type']};
const physicalAcquisitionLimits = {maxPlaintextBytes: 65536,
  maxBorrowedBackingBytes: 131072, maxReads: 64};
async function until<T>(read: () => T, accepted: (value: T) => boolean) {
  for (let index = 0; index < 1000; index++) {
    const value = read();
    if (accepted(value)) return value;
    await turn();
  }
  assert.fail('Finite original cleanup observation not reached');
}

test('actual SDK header refusal before getReader keeps unread body close pending and another Call alive',
  {timeout: 5000}, async t => {
    const handles: ReturnType<typeof chat.prepareSelectedChat>[] = [];
    let requests = 0;
    let secondResponse: ServerResponse | undefined;
    const server = createServer((request, response) => {
      request.resume();
      requests++;
      // Latin-1 HTTP bytes fit the parser ceiling, but the observed UTF-8
      // header requires 1400 bytes: the bounded reader refuses before read.
      response.setHeader('content-type', requests === 1 ? 'é'.repeat(700) : 'application/json');
      response.write('{');
      if (requests === 2) secondResponse = response;
    });
    try {
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
      const address = server.address();
      assert.ok(address && typeof address !== 'string');
      const endpoint = `http://127.0.0.1:${address.port}/chat/completions`;
      const fetch = physical.createOriginalUndiciFetch({endpoint,
        requestLimits, responseLimits, physicalAcquisitionLimits});
      async function start() {
        const handle = chat.prepareSelectedChat({selector: 'fixture-task', modelId: 'synthetic-model',
          baseURL: endpoint.slice(0, -'/chat/completions'.length), apiKey: 'synthetic-only',
          maxRequestBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16,
          notify() {}, options: chat.fixtureStructuredChatOptions('original', 16)});
        handles.push(handle);
        await until(() => sdk.pollSdkPreparation(handle), value => value.kind === 'ready');
        sdk.prepareSdkTransport(handle, {fetch, responseLimits, responseMode: 'saved-sdk'});
        sdk.startSdkTransport(handle); // No Common Entry/authority admission.
        return handle;
      }
      const first = await start();
      await until(() => sdk.pollSdkTransport(first), value => value.kind === 'unknown');
      assert.equal(bodies.length, 1);
      assert.equal(bodies[0].iterators, 0, 'observed-header refusal precedes getReader');
      assert.equal(sdk.sdkTransportRawObservation(first), undefined, 'no invented empty raw body');
      const second = await start();
      await until(() => bodies.length, value => value === 2);
      assert.equal(sdk.cleanupSdkPreparation(first), false);
      await until(() => sockets[0].closes, value => value === 1);
      assert.equal(bodies[0].body.destroyed, true);
      assert.equal(bodies[0].closes, 0, 'socket close is not the unread body close');
      assert.equal(typeof bodies[0].finish, 'function');
      for (let index = 0; index < 4; index++) {
        assert.equal(sdk.cleanupSdkPreparation(first), false);
        assert.equal(sdk.pollSdkTransport(first).kind, 'unknown');
        assert.equal(sdk.pollSdkTransport(second).kind, 'pending');
        assert.equal(sockets[1].closes, 0, 'another Call is not cancelled');
        await turn();
      }
      assert.throws(() => sdk.startSdkTransport(first), {code: 'SdkTransportStartRefused'});
      const finish = bodies[0].finish;
      assert.ok(finish);
      finish();
      await until(() => sdk.cleanupSdkPreparation(first), value => value === true);
      assert.equal(bodies[0].closes, 1);
      assert.equal(sdk.cleanupSdkPreparation(first), true);
      assert.throws(() => sdk.startSdkTransport(first), {code: 'ForeignSdkPreparation'});
      assert.ok(secondResponse);
      secondResponse.end('}');
      await until(() => sdk.pollSdkTransport(second), value => value.kind === 'response');
      const observation = sdk.sdkTransportRawObservation(second);
      assert.ok(observation);
      assert.equal(Buffer.from(observation.body).toString(), '{}');
      await until(() => sdk.cleanupSdkPreparation(second), value => value === true);
      assert.equal(requests, 2, 'one send per original Call, no retry');
      assert.equal(bodies[1].closes, 1);
    } catch (error) {
      t.diagnostic(JSON.stringify({primary: error instanceof Error ? error.message : String(error),
        stack: error instanceof Error ? error.stack : undefined,
        requests, bodies: bodies.map(record => ({iterators: record.iterators,
          closes: record.closes, delayed: typeof record.finish === 'function'})),
        socketCloses: sockets.map(record => record.closes)}));
      throw error;
    } finally {
      for (const record of bodies) record.finish?.();
      try {
        for (const handle of handles) {
          await until(() => {
            for (const record of bodies) record.finish?.();
            return sdk.cleanupSdkPreparation(handle);
          }, value => value === true);
        }
      } finally {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
        connected.unsubscribe(observeSocket);
      }
    }
  });
