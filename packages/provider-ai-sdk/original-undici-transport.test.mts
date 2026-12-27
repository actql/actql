import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createServer, type IncomingHttpHeaders, type IncomingMessage, type Server as HttpServer, type ServerResponse} from 'node:http';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {once} from 'node:events';
import {channel} from 'node:diagnostics_channel';
import {createRequire} from 'node:module';
import net from 'node:net';
import {setImmediate as turn} from 'node:timers/promises';
import {gzipSync} from 'node:zlib';
import type {Client} from 'undici';
import {fixtureStructuredChatOptions, prepareSelectedChat} from './selected-chat.fixture.mjs';
import {createOriginalUndiciFetch, fixedOriginalTransportTimeouts} from '@actql/local-node/_internal/model-http-transport';
import {createSdkStructuredModelPreflight as createModelPort} from './_internal/model-port.mjs';
import {interceptSdkRequest, pollSdkPreparation, prepareSdkTransport as prepareTransport,
  startSdkTransport, pollSdkTransport, sdkTransportRawObservation,
  pollSdkDecode, confirmSavedSdkTransportResponse, takeSavedSdkDecodedResult, cleanupSdkPreparation, cancelSdkPreparation,
  awaitSdkOriginalIoCleanup, progressSdkOriginalIoCleanup} from './_internal/intercepted-request.mjs';

type TransportInput = Parameters<typeof createOriginalUndiciFetch>[0];
type Save = NonNullable<Parameters<typeof createModelPort>[0]['persistRaw']>;
type Saved = Awaited<ReturnType<Save>>;
type Model = Parameters<typeof createModelPort>[0];
type Raw = NonNullable<ReturnType<typeof sdkTransportRawObservation>>;
type Call = {poll(): {kind?: string; call?: unknown; quiescent?: boolean; inner?: {kind: string}}; cleanup(): boolean; cancel(): void};
type Plan = {start(entry: unknown): Call | undefined};
type State = {kind: string; issue?: string};
type Preparation = ReturnType<typeof interceptSdkRequest>;
type TransportState = ReturnType<typeof pollSdkTransport>;
type UndiciEvent = {request: {origin: string | URL}; error?: NodeJS.ErrnoException};
type TransportOptions = Parameters<typeof prepareTransport>[1];
type RequestObservation = {method: string | undefined; path: string | undefined; body: string;
  headers: IncomingHttpHeaders; socket: net.Socket};

const prepareSdkTransport = prepareTransport as (handle: unknown, options: Omit<TransportOptions, 'fetch'> & {
  fetch?: TransportOptions['fetch'] | ((input: RequestInfo | URL, init: RequestInit) => unknown);
}) => ReturnType<typeof prepareTransport>;
function originalRaw(handle: unknown) {
  const raw = sdkTransportRawObservation(handle);
  assert.ok(raw);
  return raw;
}
// The tests supply only the selected Common callbacks around actual HTTP I/O.
const createSdkStructuredModelPreflight = createModelPort as (
  options: Omit<Model, 'moon'> & {moon: Partial<Model['moon']>},
  admission: unknown,
) => ReturnType<typeof createModelPort> & {preflight: {advance(): {_0: boolean; _1?: Plan}; cleanup(): boolean}};

const requestLimits = {maxBytes: 256, maxHeaderBytes: 1024, maxHeaders: 8};
// Explicit private fixture clamps, not an adopted numerical profile.
const physicalAcquisitionLimits = {maxPlaintextBytes: 65536,
  maxBorrowedBackingBytes: 131072, maxReads: 64};
const responseLimits = {maxBytes: 256, maxChunkBytes: 256, maxChunks: 8,
  maxHeaderBytes: 1024, observedHeaders: ['content-type', 'content-encoding']};
const originalBody = '{"model":"synthetic","messages":[{"role":"user","content":"é\\n雪"}]}';

test('registered credential binding is one-shot on the same prepared transport', () => {
  const transport = new URL(import.meta.resolve('@actql/local-node/_internal/model-http-transport')).href;
  const sdk = new URL('./_internal/intercepted-request.mjs', import.meta.url).href;
  execFileSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import {setImmediate as turn} from 'node:timers/promises';
    import {createOriginalUndiciFetch} from ${JSON.stringify(transport)};
    import {interceptSdkRequest, prepareSdkTransport, bindSdkTransportCredential,
      startSdkTransport, pollSdkTransport, cleanupSdkPreparation} from ${JSON.stringify(sdk)};
    const endpoint = 'https://api.openai.com/v1/chat/completions';
    const placeholder = 'fixture-marker';
    const bounds = ${JSON.stringify(requestLimits)}, responseLimits = ${JSON.stringify(responseLimits)};
    const fetch = createOriginalUndiciFetch({endpoint, requestLimits: bounds, responseLimits,
      physicalAcquisitionLimits: ${JSON.stringify(physicalAcquisitionLimits)}, registeredCredential: {
        endpoint, reference: 'FIXTURE_API_KEY', header: 'authorization', prefix: 'Bearer ', placeholder, maxBytes: 20},
      transportTimeouts: {connectMs: 100, headersMs: 100, bodyMs: 100, callMs: 100}});
    function prepare() {
      const handle = interceptSdkRequest({endpoint, maxRequestBytes: bounds.maxBytes,
        maxHeaderBytes: bounds.maxHeaderBytes, maxHeaders: bounds.maxHeaders, notify() {},
        runSdk: intercept => intercept(endpoint, {method: 'POST', body: '{}',
          headers: {authorization: 'Bearer ' + placeholder}})});
      prepareSdkTransport(handle, {fetch, responseLimits, responseMode: 'saved-sdk'});
      return handle;
    }
    async function retire(handle) {
      for (let index = 0; index < 500; index++) {
        if (cleanupSdkPreparation(handle)) return;
        await turn();
      }
      assert.fail('Original credential preparation did not retire');
    }
    const missing = prepare();
    assert.throws(() => startSdkTransport(missing), {code: 'SdkTransportStartRefused'});
    assert.throws(() => bindSdkTransportCredential(missing), {code: 'ModelProjectCredentialUnavailable'});
    process.env.FIXTURE_API_KEY = 'synthetic-key';
    assert.throws(() => bindSdkTransportCredential(missing), {code: 'ModelProjectCredentialPreparationUnavailable'});
    assert.throws(() => startSdkTransport(missing), {code: 'SdkTransportStartRefused'});
    await retire(missing);
    const original = prepare();
    bindSdkTransportCredential(original);
    assert.throws(() => bindSdkTransportCredential(original), {code: 'ModelProjectCredentialPreparationUnavailable'});
    assert.equal(pollSdkTransport(original).kind, 'not-started');
    await retire(original);
  `], {env: {}, timeout: 5000, stdio: 'pipe'});
});

test('registered credential transport refuses a different endpoint', () => {
  const registeredCredential = {endpoint: 'https://api.openai.com/v1/chat/completions',
    reference: 'OPENAI_API_KEY', header: 'authorization', prefix: 'Bearer ',
    placeholder: 'fixture-marker', maxBytes: 20};
  for (const endpoint of ['https://127.0.0.1:1234/v1/chat/completions',
    'https://foreign.invalid/v1/chat/completions', 'https://api.openai.com/v1/responses']) {
    assert.throws(() => createOriginalUndiciFetch({endpoint, requestLimits, responseLimits,
      physicalAcquisitionLimits, registeredCredential}), {code: 'RegisteredSdkCredentialUnavailable'});
  }
});

async function until<T>(read: () => T, accepted: (value: T) => boolean) {
  for (let index = 0; index < 500; index++) {
    const value = read();
    if (accepted(value)) return value;
    await turn();
  }
  assert.fail('Finite original transport observation not reached');
}
async function fixture(t: test.TestContext, respond: (request: IncomingMessage, response: ServerResponse, count: number) => void,
  {transportTimeouts, stalledTls = false}: {transportTimeouts?: TransportInput['transportTimeouts']; stalledTls?: boolean} = {}) {
  const calls: RequestObservation[] = [];
  const signals: AbortSignal[] = [];
  const sockets = new Set<net.Socket>();
  let connections = 0;
  const server = stalledTls ? net.createServer(socket => socket.resume()) : createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    calls.push({method: request.method, path: request.url,
      body: Buffer.concat(chunks).toString('utf8'), headers: request.headers,
      socket: request.socket});
    respond(request, response, calls.length);
  });
  server.on('connection', socket => {
    connections++;
    sockets.add(socket);
    socket.once('close', () => sockets.delete(socket));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address !== 'string');
  const endpoint = `${stalledTls ? 'https' : 'http'}://127.0.0.1:${address.port}/chat/completions`;
  const fetch = createOriginalUndiciFetch({endpoint, requestLimits, responseLimits, physicalAcquisitionLimits, transportTimeouts});
  const preparations: ReturnType<typeof interceptSdkRequest>[] = [];
  t.after(async () => {
    try {
      for (const handle of preparations) {
        await until(() => cleanupSdkPreparation(handle), value => value === true);
      }
    } finally {
      // Fixture shutdown only; never product retirement evidence.
      if (stalledTls) for (const socket of sockets) socket.destroy();
      else (server as HttpServer).closeAllConnections();
      await new Promise<void>(resolve => server.close(() => resolve()));
    }
  });
  function prepare({transport = true, notify = () => {}} = {}) {
    const handle = interceptSdkRequest({endpoint, maxRequestBytes: requestLimits.maxBytes,
      maxHeaderBytes: requestLimits.maxHeaderBytes, maxHeaders: requestLimits.maxHeaders,
      notify, async runSdk(intercepted, signal) {
        signals.push(signal);
        const response = await intercepted(endpoint, {method: 'POST', body: originalBody,
          headers: {'content-type': 'application/json'}, signal});
        return response.text();
      }});
    assert.equal(pollSdkPreparation(handle).kind, 'ready');
    if (transport) prepareSdkTransport(handle, {fetch, responseLimits, responseMode: 'saved-sdk'});
    preparations.push(handle);
    return handle;
  }
  return {endpoint, fetch, prepare, calls, signals, sockets, connections: () => connections};
}

test('original IO retirement keeps raw backing and SDK holding until independent cleanup', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('content-type', 'application/json');
    response.end('{"answer":"é\\n雪","usage":null}');
  });
  const handle = f.prepare();
  assert.equal(progressSdkOriginalIoCleanup(handle), false, 'no original started Call');
  assert.equal(f.calls.length, 0);
  startSdkTransport(handle); // Common Entry is a fixture double, not admission.
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  const raw = originalRaw(handle);
  const backing = raw.body.buffer;
  await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
  assert.strictEqual(sdkTransportRawObservation(handle), raw);
  assert.strictEqual(raw.body.buffer, backing);
  assert.equal(raw.transportComplete, true);
  assert.equal(pollSdkTransport(handle).kind, 'response', 'IO ACK does not retire SDK/raw view');
  assert.equal(f.calls.length, 1);
  assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(Buffer.from(raw.body).toString(), '{"answer":"é\\n雪","usage":null}');
});

test('original IO observation never stops an unfinished normal read', {timeout: 5000}, async t => {
  let output: ServerResponse | undefined;
  const f = await fixture(t, (request, response) => { output = response; });
  const handle = f.prepare();
  startSdkTransport(handle);
  await until(() => f.calls.length, value => value === 1);
  assert.equal(await awaitSdkOriginalIoCleanup(handle), false);
  for (let index = 0; index < 4; index++) {
    assert.equal(progressSdkOriginalIoCleanup(handle), false);
    assert.equal(pollSdkTransport(handle).kind, 'pending');
    assert.equal(f.sockets.size, 1);
    await turn();
  }
  assert.ok(output);
  output.setHeader('content-type', 'application/json');
  output.end('{}');
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
  assert.equal(f.calls.length, 1);
  assert.equal(originalRaw(handle).transportComplete, true);
});

test('generic fetch default retirement is not an original physical IO observation', {timeout: 5000}, async () => {
  const endpoint = 'https://fixture.invalid/chat/completions';
  const handle = interceptSdkRequest({endpoint, maxRequestBytes: 256,
    maxHeaderBytes: 1024, maxHeaders: 8, notify() {},
    async runSdk(fetch, signal) {
      await fetch(endpoint, {method: 'POST', body: originalBody, signal});
      assert.fail('No Store receipt has been supplied');
    }});
  prepareSdkTransport(handle, {fetch: () => new Response('{}',
    {headers: {'content-type': 'application/json'}}), responseLimits, responseMode: 'saved-sdk'});
  assert.equal(progressSdkOriginalIoCleanup(handle), undefined);
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  assert.equal(progressSdkOriginalIoCleanup(handle), undefined);
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(progressSdkOriginalIoCleanup(handle), undefined);
});

test('original IO observation rejects copied or foreign SDK preparations', () => {
  for (const value of [{}, Object.freeze({}), undefined, null]) {
    assert.throws(() => progressSdkOriginalIoCleanup(value), {code: 'ForeignSdkPreparation'});
  }
});

test('original Model port drives IO close while the same raw Store save stays pending', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('content-type', 'application/json');
    response.end('{"answer":"original"}');
  });
  const handle = f.prepare({transport: false});
  const request = Object.freeze({original: Symbol('request double')});
  const entry = Object.freeze({original: Symbol('Entry double')});
  let heldRaw: Raw | undefined;
  let completeSave: ((saved: Saved) => void) | undefined;
  let rawReleased = false;
  let saves = 0;
  const moon: Partial<Model['moon']> = {
    clientProgramOwnNodeModelRawResponse,
    clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
    clientProgramModelStructuredRequestPlan(_admission, actual, bytes, tokens, cost, duration,
      profile, installation, start) {
      assert.strictEqual(actual, request);
      return {start};
    },
    clientProgramModelPhysicalCallForRequest(actual, original, poll, cancel, cleanup) {
      assert.strictEqual(actual, entry);
      assert.strictEqual(original, request);
      return {poll, cancel, cleanup};
    },
    clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
    clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
    clientProgramModelPhysicalSavedStructured: (_call, receipt) => ({kind: 'saved', response: receipt}),
    clientProgramModelPhysicalIoObservation: (call, quiescent, inner) =>
      ({kind: 'io', call, quiescent, inner}),
  };
  const port = createSdkStructuredModelPreflight({moon, request, preparation: handle,
    profile: {}, installation: {}, quantities: {tokens: 16n, costUnits: 0n, durationMs: 500n},
    fetch: f.fetch, responseLimits, checked: value => value, notify() {},
    observeAt: () => '2026-10-14T00:00:00.000Z',
    persistRaw(call, raw) {
      saves++;
      heldRaw = raw;
      return new Promise(resolve => { completeSave = resolve; });
    }, cleanupRaw: () => rawReleased}, Object.freeze({}));
  const {_1: plan} = await until(() => port.preflight.advance(), value => value._0);
  assert.ok(plan);
  const call = plan.start(entry);
  assert.ok(call);
  const original = await until(() => { call.poll(); return heldRaw; }, value => value !== undefined);
  assert.ok(original);
  const backing = original.body.buffer;
  // Real original Client/socket cleanup is driven by this existing port;
  // Common Entry/receipt and Store persistence remain explicit doubles.
  await until(() => { call.poll(); return progressSdkOriginalIoCleanup(handle); }, value => value === true);
  const io = call.poll();
  assert.strictEqual(io.call, call);
  assert.equal(io.quiescent, true);
  assert.deepEqual(io.inner, {kind: 'pending'});
  assert.equal(call.cleanup(), false);
  assert.strictEqual(original.body.buffer, backing);
  assert.equal(Buffer.from(original.body).toString(), '{"answer":"original"}');
  assert.equal(saves, 1);
  assert.equal(f.calls.length, 1);
  assert.equal(plan.start(entry), undefined);
  assert.ok(completeSave);
  completeSave({receipt: {original, nominal: Symbol('saved double')}, bytes: original.body});
  await until(() => call.poll(), value => value.inner?.kind === 'saved');
  assert.equal(call.cleanup(), false, 'actual raw alias cleanup remains independent');
  rawReleased = true;
  await until(() => call.cleanup(), value => value === true);
  assert.equal(saves, 1);
  assert.equal(f.calls.length, 1);
  assert.strictEqual(original.body.buffer, backing, 'escaped immutable raw view not mutated');
});

test('Model port retains its response before same Socket late close and independent holding cleanup',
  {timeout: 5000}, async t => {
    const originalConnect = net.connect;
    let socket: net.Socket | undefined;
    let finishClose: (() => void) | undefined;
    let closes = 0;
    net.connect = (...args) => {
      const owner: net.Socket = Reflect.apply(originalConnect, net, args);
      socket = owner;
      const destroy = owner._destroy;
      owner._destroy = (error, callback) => {
        finishClose = () => {
          finishClose = undefined;
          Reflect.apply(destroy, owner, [error, callback]);
        };
      };
      owner.once('close', () => { closes++; });
      return owner;
    };
    t.after(() => { net.connect = originalConnect; finishClose?.(); });
    const f = await fixture(t, (request, response) => {
      response.setHeader('content-type', 'application/json');
      response.end('{"answer":"original"}');
    });
    const handle = f.prepare({transport: false});
    let raw: Raw | undefined;
    let released = false, saves = 0;
    const moon: Partial<Model['moon']> = {
      clientProgramOwnNodeModelRawResponse,
      clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
      clientProgramModelStructuredRequestPlan: (...args) => ({start: args.at(-2)}),
      clientProgramModelPhysicalCallForRequest: (entry, request, poll, cancel, cleanup) =>
        ({poll, cancel, cleanup}),
      clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
      clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
      clientProgramModelPhysicalSavedStructured: (_call, receipt) => ({kind: 'saved', response: receipt}),
      clientProgramModelPhysicalIoObservation: (call, quiescent, inner) =>
        ({kind: 'io', call, quiescent, inner}),
    };
    const port = createSdkStructuredModelPreflight({moon, request: {}, preparation: handle,
      profile: {}, installation: {}, quantities: {tokens: 1n, costUnits: 0n, durationMs: 1n},
      fetch: f.fetch, responseLimits, checked: value => value, notify() {},
      observeAt: () => '2026-10-15T00:00:00.000Z',
      persistRaw(call, observed) { raw = observed; saves++; return {receipt: {raw}, bytes: raw.body}; },
      cleanupRaw: () => released}, Object.freeze({}));
    const {_1: plan} = await until(() => port.preflight.advance(), value => value._0);
    assert.ok(plan);
    const call = plan.start({});
    assert.ok(call);
    const first = await until(() => call.poll(), value => value.inner?.kind === 'saved');
    assert.strictEqual(first.call, call);
    assert.equal(first.quiescent, false);
    assert.equal(closes, 0);
    assert.equal(call.cleanup(), false);
    const closeSocket = await until(() => finishClose, value => typeof value === 'function');
    assert.ok(closeSocket);
    assert.ok(raw);
    const saved = first.inner;
    const backing = raw.body.buffer;
    closeSocket();
    const late = await until(() => call.poll(), value => value.quiescent === true);
    assert.strictEqual(late.call, call);
    assert.strictEqual(late.inner, saved, 'no new saved projection while waiting for original close');
    assert.equal(closes, 1);
    assert.equal(call.cleanup(), false, 'physical close is not raw/Store holding retirement');
    assert.strictEqual(raw.body.buffer, backing);
    assert.equal(plan.start({}), undefined);
    released = true;
    await until(() => call.cleanup(), value => value === true);
    assert.equal(f.calls.length, 1);
    assert.equal(saves, 1);
    assert.ok(socket);
    assert.equal(socket.destroyed, true);
    t.diagnostic('Actual selected Undici/Socket/reader; Common Entry/ACK and Store are doubles, numeric/public0');
  });

test('missing Common I/O carrier refuses the original physical plan before Entry or send',
  {timeout: 5000}, async t => {
    const f = await fixture(t, (request, response) => response.end('{}'));
    const handle = f.prepare({transport: false});
    let plans = 0, entries = 0;
    const moon: Partial<Model['moon']> = {
      clientProgramOwnNodeModelRawResponse,
      clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
      clientProgramModelStructuredRequestPlan() { plans++; assert.fail('No physical plan'); },
      clientProgramModelPhysicalSavedStructured() { assert.fail('No saved response'); },
      clientProgramModelPhysicalCallForRequest() { entries++; assert.fail('No Entry'); },
    };
    const port = createSdkStructuredModelPreflight({moon, request: {}, preparation: handle,
      profile: {}, installation: {}, quantities: {tokens: 1n, costUnits: 0n, durationMs: 1n},
      fetch: f.fetch, responseLimits, checked: value => value, notify() {},
      observeAt: () => '2026-10-15T00:00:00.000Z', persistRaw() { assert.fail('No raw save'); },
      cleanupRaw: () => true}, Object.freeze({}));
    assert.deepEqual(await until(() => port.preflight.advance(), value => value._0),
      {_0: true, _1: undefined});
    assert.equal(plans, 0);
    assert.equal(entries, 0);
    assert.equal(f.calls.length, 0);
    await until(() => port.preflight.cleanup(), value => value === true);
  });

test('per-call Client is prepared without IO and raw response/Unicode stay original', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('content-type', 'application/json');
    response.end('{"answer":"é\\n雪","usage":null}');
  });
  const handle = f.prepare();
  await turn();
  assert.equal(f.calls.length, 0);
  assert.equal(f.sockets.size, 0);
  // Exercise the same unprepared call with JavaScript arguments outside its typed signature.
  assert.throws(() => Reflect.apply(f.fetch, f, [f.endpoint, {}]), {code: 'UndiciOriginalRequestNotPrepared'});
  startSdkTransport(handle); // Existing Core gate is a test double here.
  assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  const raw = originalRaw(handle);
  assert.equal(raw.transportComplete, true);
  assert.equal(raw.status, 200);
  assert.equal(Buffer.from(raw.body).toString(), '{"answer":"é\\n雪","usage":null}');
  assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].body, originalBody);
  assert.equal(f.calls[0].path, '/chat/completions');
  assert.equal(pollSdkDecode(handle).kind, 'pending');
  assert.equal(cleanupSdkPreparation(handle), false, 'Client retirement has its own ACK');
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(f.sockets.size, 0);
  assert.equal(Buffer.from(raw.body).toString(), '{"answer":"é\\n雪","usage":null}');
});

test('four original SDK calls have separate Clients rather than one serial queue', {timeout: 5000}, async t => {
  const responses: ServerResponse[] = [];
  const f = await fixture(t, (request, response) => {
    responses.push(response);
    if (responses.length === 4) for (const pending of responses) pending.end('{}');
  });
  const handles = Array.from({length: 4}, () => f.prepare());
  assert.equal(f.calls.length, 0);
  for (const handle of handles) startSdkTransport(handle);
  await until(() => f.calls.length, value => value === 4);
  assert.equal(new Set(f.calls.map(call => call.socket)).size, 4);
  for (const handle of handles) await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  t.diagnostic('Physical per-call fixture only; not Core four-Slot/funded concurrency acceptance');
});

test('redirect is an original response without follow-up request', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.writeHead(307, {location: '/redirect-target'});
    response.end('{}');
  });
  const handle = f.prepare();
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  assert.equal(originalRaw(handle).status, 307);
  assert.equal(f.calls.length, 1);
});

test('compressed bytes are retained without automatic content decoding', {timeout: 5000}, async t => {
  const compressed = gzipSync('{"answer":7}');
  const f = await fixture(t, (request, response) => {
    response.writeHead(200, {'content-encoding': 'gzip'});
    response.end(compressed);
  });
  const handle = f.prepare();
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  assert.deepEqual(Buffer.from(originalRaw(handle).body), compressed);
  assert.equal(f.calls.length, 1);
});

test('cancel before transport start closes the prepared Client and sends zero', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => response.end('{}'));
  const handle = f.prepare();
  cancelSdkPreparation(handle);
  assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
  assert.equal(cleanupSdkPreparation(handle), false);
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(f.calls.length, 0);
  assert.equal(f.sockets.size, 0);
});

test('pending body abort retains incomplete raw and awaits original physical cleanup', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.writeHead(200, {'content-type': 'application/json'});
    response.write('{');
  });
  const handle = f.prepare();
  let incomingChunks = 0;
  const received = channel('undici:request:bodyChunkReceived');
  const count = (event: unknown) => {
    const {request} = event as UndiciEvent;
    if (String(request.origin) === new URL(f.endpoint).origin) incomingChunks++;
  };
  received.subscribe(count);
  t.after(() => received.unsubscribe(count));
  startSdkTransport(handle);
  await until(() => incomingChunks, value => value === 1);
  await turn();
  // Original request is entered; cancellation never returns it to unsent.
  cancelSdkPreparation(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  assert.equal(originalRaw(handle).transportComplete, false);
  assert.equal(originalRaw(handle).status, 200);
  assert.equal(cleanupSdkPreparation(handle), false);
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(f.calls.length, 1);
  assert.throws(() => startSdkTransport(handle), {code: 'ForeignSdkPreparation'});
});

test('response loss after original request is Unknown and not retried', {timeout: 5000}, async t => {
  const f = await fixture(t, request => request.socket.destroy());
  const handle = f.prepare();
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'unknown');
  assert.equal(sdkTransportRawObservation(handle), undefined);
  assert.equal(f.calls.length, 1);
  assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
});

test('actual all-header parser ceiling rejects overflow, distinct from observed-header subset', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('x-unobserved', 'x'.repeat(2048));
    response.end('{}');
  });
  const handle = f.prepare();
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'unknown');
  assert.equal(f.calls.length, 1);
});

test('physical body byte ceiling refuses excess without a second request', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => response.end('x'.repeat(257)));
  const handle = f.prepare();
  startSdkTransport(handle);
  const terminal = await until(() => pollSdkTransport(handle), value => value.kind === 'unknown' || value.kind === 'response');
  if (terminal.kind === 'response') assert.equal(originalRaw(handle).transportComplete, false);
  assert.equal(f.calls.length, 1);
});

test('physical body byte exact-fit succeeds at the original declaration', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => response.end('x'.repeat(256)));
  const handle = f.prepare();
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  const raw = originalRaw(handle);
  assert.equal(raw.transportComplete, true);
  assert.equal(raw.body.byteLength, 256);
  assert.equal(Buffer.from(raw.body).toString(), 'x'.repeat(256));
  assert.equal(f.calls.length, 1);
});

test('actual header field/value sum below ceiling succeeds while exact ceiling refuses', {timeout: 5000}, async t => {
  // No automatic Date. Names+values: x-fill(6)+fill + content-length(14)+2(1)
  // + connection(10)+close(5) = fill+36. Separators/status are another domain.
  for (const fill of [987, 988]) {
    const f = await fixture(t, (request, response) => {
      response.sendDate = false;
      response.setHeader('x-fill', 'x'.repeat(fill));
      response.setHeader('connection', 'close');
      response.end('{}');
    });
    const handle = f.prepare();
    startSdkTransport(handle);
    const terminal = await until(() => pollSdkTransport(handle),
      value => value.kind === 'response' || value.kind === 'unknown');
    assert.equal(terminal.kind, fill === 987 ? 'response' : 'unknown');
    if (terminal.kind === 'response') assert.equal(originalRaw(handle).transportComplete, true);
    assert.equal(f.calls.length, 1);
  }
});

test('actual pinned OpenAI SDK decodes only after original loopback Raw confirmation', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('content-type', 'application/json');
    response.end('{"id":"original","model":"synthetic-model","choices":[{"index":0,"message":{"role":"assistant","content":"{}"},"finish_reason":"stop"}],"usage":null}');
  });
  const localRequest = {maxBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16};
  const localResponse = {...responseLimits, maxBytes: 4096, maxChunkBytes: 512};
  const fetch = createOriginalUndiciFetch({endpoint: f.endpoint,
    requestLimits: localRequest, responseLimits: localResponse, physicalAcquisitionLimits});
  const handle = prepareSelectedChat({selector: 'fixture-task', modelId: 'synthetic-model',
    baseURL: f.endpoint.slice(0, -'/chat/completions'.length), apiKey: 'synthetic-only',
    maxRequestBytes: localRequest.maxBytes, maxHeaderBytes: localRequest.maxHeaderBytes,
    maxHeaders: localRequest.maxHeaders, notify() {},
    options: fixtureStructuredChatOptions('Original é\r\n', 16)});
  t.after(async () => { await until(() => cleanupSdkPreparation(handle), value => value === true); });
  await until(() => pollSdkPreparation(handle), value => value.kind === 'ready');
  prepareSdkTransport(handle, {fetch, responseLimits: localResponse, responseMode: 'saved-sdk'});
  assert.equal(f.calls.length, 0);
  startSdkTransport(handle);
  await until(() => pollSdkTransport(handle), value => value.kind === 'response');
  const raw = originalRaw(handle);
  assert.equal(raw.transportComplete, true);
  assert.equal(Buffer.from(raw.body).toString(),
    '{"id":"original","model":"synthetic-model","choices":[{"index":0,"message":{"role":"assistant","content":"{}"},"finish_reason":"stop"}],"usage":null}');
  assert.equal(pollSdkDecode(handle).kind, 'pending');
  const receipt = Object.freeze({original: Symbol('Store receipt double')});
  confirmSavedSdkTransportResponse(handle, raw, {receipt, bytes: raw.body});
  await until(() => pollSdkDecode(handle), value => value.kind === 'ready');
  const decoded = takeSavedSdkDecodedResult(handle, receipt, raw.body);
  assert.ok(decoded && typeof decoded === 'object' && 'content' in decoded);
  assert.deepEqual(decoded.content, [{type:'text',text:'{}'}]);
  assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].headers.authorization, 'Bearer synthetic-only');
  const request = JSON.parse(f.calls[0].body);
  assert.equal(request.model, 'synthetic-model');
  assert.deepEqual(request.messages, [{role: 'system', content: 'Return the fixture object.'},
    {role: 'user', content: 'Original é\r\n'}]);
  t.diagnostic('Actual pinned SDK/loopback; no Common Entry/Store/funding/public acceptance');
});

test('connecting Client destroy cannot retire the original socket before its real close', {timeout: 5000}, async t => {
  // Controlled acquisition only: real selected Undici and real Node Socket,
  // no TCP connection. Hold _destroy's callback to witness the late close.
  const originalConnect = net.connect;
  const socket = new net.Socket();
  const originalDestroy = socket._destroy;
  let finishClose: (() => void) | undefined;
  let socketCloses = 0, connects = 0;
  // Socket disables generic stream emitClose. Only its original _destroy
  // closes/emits the actual Socket event; calling callback alone is not that
  // operation. Delay, then invoke that same original with exact arguments.
  socket._destroy = (error, callback) => {
    finishClose = () => {
      finishClose = undefined;
      Reflect.apply(originalDestroy, socket, [error, callback]);
    };
  };
  socket.on('error', () => {});
  socket.once('close', () => { socketCloses++; });
  net.connect = () => { connects++; return socket; };
  let handle: Preparation | undefined;
  t.after(async () => {
    net.connect = originalConnect;
    finishClose?.();
    if (handle !== undefined) await until(() => cleanupSdkPreparation(handle), value => value === true);
  });
  const endpoint = 'http://127.0.0.1:1/chat/completions';
  const fetch = createOriginalUndiciFetch({endpoint, requestLimits, responseLimits, physicalAcquisitionLimits});
  handle = interceptSdkRequest({endpoint, maxRequestBytes: 256,
    maxHeaderBytes: 1024, maxHeaders: 8, notify() {}, async runSdk(intercepted, signal) {
      await intercepted(endpoint, {method: 'POST', body: '{}', signal});
    }});
  prepareSdkTransport(handle, {fetch, responseLimits, responseMode: 'saved-sdk'});
  startSdkTransport(handle);
  assert.equal(connects, 1);
  assert.equal(cleanupSdkPreparation(handle), false);
  await until(() => pollSdkTransport(handle), value => value.kind === 'unknown');
  assert.equal(socket.destroyed, true, 'Destroy request is not a close acknowledgement');
  assert.equal(socketCloses, 0);
  for (let index = 0; index < 4; index++) {
    assert.equal(cleanupSdkPreparation(handle), false);
    await turn();
  }
  assert.ok(finishClose);
  finishClose();
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(socketCloses, 1);
  assert.equal(connects, 1);
  assert.throws(() => startSdkTransport(handle), {code: 'ForeignSdkPreparation'});
  t.diagnostic('Controlled pending connector/socket; TCP/TLS0, grant0/public0');
});


for (const [mode, title] of [
  ['cancel', 'original Undici cancel waits for the queued OS lookup after socket retirement'],
  ['deadline', 'original Undici deadline waits for the queued OS lookup after socket retirement'],
  ['sdk-short', 'registered SDK joins the queued OS lookup return after call timeout'],
  ['sdk-overdue', 'registered SDK keeps the same OS lookup pending past the cleanup window'],
]) {
  test(title, t => {
    const root = mkdtempSync(join(tmpdir(), 'actql-undici-lookup-'));
    t.after(() => rmSync(root, {recursive: true, force: true}));
    const fifo = join(root, 'sole-libuv-worker');
    execFileSync('mkfifo', [fifo]);
    const transport = new URL(import.meta.resolve('@actql/local-node/_internal/model-http-transport')).href;
    const sdk = new URL('./_internal/intercepted-request.mjs', import.meta.url).href;
    execFileSync(process.execPath, ['--input-type=module', '-e', `
      import assert from 'node:assert/strict';
      import {createHook} from 'node:async_hooks';
      import {closeSync, open, openSync} from 'node:fs';
      import {once} from 'node:events';
      import {createServer} from 'node:http';
      import {setImmediate as turn, setTimeout as wait} from 'node:timers/promises';
      import {createOriginalUndiciFetch, prepareOriginalUndiciFetch} from ${JSON.stringify(transport)};
      import {awaitSdkOriginalIoCleanup, progressSdkOriginalIoCleanup, cleanupSdkPreparation,
        interceptSdkRequest, prepareSdkTransport, startSdkTransport,
        pollSdkTransport} from ${JSON.stringify(sdk)};

      const [mode, fifo] = process.argv.slice(1);
      const peer = createServer();
      let tcp = 0, posts = 0;
      peer.on('connection', () => { tcp++; });
      peer.on('request', (_, response) => { posts++; response.end('{}'); });
      peer.listen(0, '127.0.0.1');
      await once(peer, 'listening');

      const requests = new Set();
      let returns = 0;
      const observer = createHook({
        init(id, type) { if (type === 'GETADDRINFOREQWRAP') requests.add(id); },
        before(id) { if (requests.has(id)) returns++; },
      }).enable();
      // The real Node getaddrinfo request queues behind a single uv worker
      // held in the OS, even though socket destruction can already settle.
      const worker = new Promise((resolve, reject) =>
        open(fifo, 'r', (error, fd) => error ? reject(error) : resolve(fd)));
      let released = false;
      function release() {
        if (!released) {
          closeSync(openSync(fifo, 'w'));
          released = true;
        }
      }
      try {
        const endpoint = 'http://localhost:' + peer.address().port + '/chat/completions';
        const sdkCall = mode === 'sdk-short' || mode === 'sdk-overdue';
        const requestLimits = ${JSON.stringify(requestLimits)};
        const limits = ${JSON.stringify(responseLimits)};
        const fetch = createOriginalUndiciFetch({
          endpoint, requestLimits, responseLimits: limits,
          physicalAcquisitionLimits: ${JSON.stringify(physicalAcquisitionLimits)},
          transportTimeouts: {connectMs: 3000, headersMs: 3000, bodyMs: 3000,
            ...(sdkCall ? {callMs: 500} : mode === 'deadline' ? {callMs: 150} : {})},
        });
        if (sdkCall) {
          const handle = interceptSdkRequest({endpoint, maxRequestBytes: requestLimits.maxBytes,
            maxHeaderBytes: requestLimits.maxHeaderBytes, maxHeaders: requestLimits.maxHeaders,
            notify() {}, runSdk: intercept => intercept(endpoint, {method: 'POST', body: '{}'})});
          prepareSdkTransport(handle, {fetch, responseLimits: limits, responseMode: 'saved-sdk'});
          startSdkTransport(handle);
          assert.deepEqual([requests.size, returns, tcp, posts], [1, 0, 0, 0]);
          while (pollSdkTransport(handle).kind === 'pending') await turn();
          assert.equal(pollSdkTransport(handle).kind, 'unknown');
          const stopPending = () => progressSdkOriginalIoCleanup(handle) === true;
          const joined = awaitSdkOriginalIoCleanup(handle);
          assert.equal(stopPending(), false);
          if (mode === 'sdk-short') {
            release();
            assert.equal(await joined, true);
          } else {
            assert.equal(await joined, false);
            assert.equal(await awaitSdkOriginalIoCleanup(handle), false, 'The same deadline stays expired');
            assert.equal(stopPending(), false);
            assert.deepEqual([requests.size, returns, tcp, posts], [1, 0, 0, 0]);
            release();
            while (!stopPending()) await turn();
          }
          assert.equal(stopPending(), true);
          assert.equal(cleanupSdkPreparation(handle), true);
          assert.deepEqual([requests.size, returns, tcp, posts], [1, 1, 0, 0]);
        } else {
          const controller = new AbortController();
          const physical = prepareOriginalUndiciFetch(fetch, endpoint,
            {method: 'POST', body: '{}', headers: [], redirect: 'error', signal: controller.signal},
            limits, controller);
          const outcome = physical.invoke().then(() => 'response', () => 'rejected');
          assert.equal(requests.size, 1, 'Expected exactly one real queued OS lookup');
          assert.equal(returns, 0);
          if (mode === 'cancel') controller.abort();
          else await once(controller.signal, 'abort');
          const close = physical.cleanup();
          assert.strictEqual(physical.cleanup(), close, 'Repeated cleanup must borrow the same pending outcome');
          assert.equal(await outcome, 'rejected');
          assert.equal(await Promise.race([close, wait(30, 'still-held')]), 'still-held');
          assert.deepEqual([requests.size, returns, tcp, posts], [1, 0, 0, 0]);
          release();
          assert.equal(await close, true);
          assert.deepEqual([requests.size, returns, tcp, posts], [1, 1, 0, 0]);
          assert.equal(await physical.cleanup(), true);
        }
      } finally {
        release();
        closeSync(await worker);
        observer.disable();
        await new Promise(resolve => peer.close(resolve));
      }
    `, mode, fifo], {env: {...process.env, UV_THREADPOOL_SIZE: '1'}, timeout: 5000, stdio: 'pipe'});
  });
}

for (const failure of ['false', 'reject']) {
  test(`registered SDK retries a completed ${failure} physical cleanup on explicit close`, {timeout: 5000}, async t => {
    const connect = net.connect;
    let socket: net.Socket | undefined;
    t.mock.method(net, 'connect', (...args: unknown[]) => {
      socket = Reflect.apply(connect, net, args);
      return socket;
    });
    const f = await fixture(t, (_, response) => response.end('{}'), {
      transportTimeouts: {connectMs: 1000, headersMs: 1000, bodyMs: 1000, callMs: 1000},
    });
    const handle = f.prepare();
    startSdkTransport(handle);
    await until(() => pollSdkTransport(handle), value => value.kind === 'response');
    assert.ok(socket);
    const originalSocket = socket;
    // Local Node can own a separate installation of the same Undici version.
    // Observe the Client that actually owns this request.
    const transportRequire = createRequire(import.meta.resolve('@actql/local-node/_internal/model-http-transport'));
    const {Client} = transportRequire('undici') as typeof import('undici');
    const destroy = Client.prototype.destroy;
    const refused = new Error('fixture original cleanup refusal');
    let attempts = 0;
    let bindingRetirementRefused = false;
    t.mock.method(Client.prototype, 'destroy', function(this: Client, ...args: unknown[]) {
      if (args.length !== 0) return Reflect.apply(destroy, this, args);
      if (++attempts !== 1) return Reflect.apply(destroy, this, []);
      // A refused Client return becomes false in the physical adapter.
      if (failure === 'false') return Promise.reject(refused);
      const destroyed: Promise<void> = Reflect.apply(destroy, this, []);
      return destroyed.then(() => {
        // A failure while retiring the original read binding rejects the
        // same cleanup after Client destruction. Restore it for retry.
        const descriptor = Object.getOwnPropertyDescriptor(originalSocket, 'read');
        assert.ok(descriptor);
        Object.defineProperty(originalSocket, 'read', {
          configurable: true,
          get() {
            bindingRetirementRefused = true;
            Object.defineProperty(originalSocket, 'read', descriptor);
            throw refused;
          },
        });
      });
    });

    const first = awaitSdkOriginalIoCleanup(handle);
    assert.equal(progressSdkOriginalIoCleanup(handle), false);
    assert.equal(attempts, 1);
    assert.equal(await first, false);
    assert.equal(bindingRetirementRefused, failure === 'reject');
    assert.equal(attempts, 1);
    assert.equal(cleanupSdkPreparation(handle), false);
    assert.equal(attempts, 2);
    await until(() => cleanupSdkPreparation(handle), value => value === true);
    assert.equal(attempts, 2);
    assert.equal(f.calls.length, 1);
  });
}

test('original Undici bounds DNS candidates and uses the same authority for one TLS POST', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-undici-lookup-tls-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const key = join(root, 'peer-key.pem'), cert = join(root, 'peer-cert.pem');
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2',
    '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost', '-keyout', key, '-out', cert],
  {timeout: 10_000, stdio: 'ignore'});
  const transport = new URL(import.meta.resolve('@actql/local-node/_internal/model-http-transport')).href;
  execFileSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import dns from 'node:dns';
    import net from 'node:net';
    import {once} from 'node:events';
    import {readFileSync} from 'node:fs';
    import {createServer} from 'node:https';
    import {syncBuiltinESMExports} from 'node:module';

    const [keyPath, certPath] = process.argv.slice(1);
    let tcp = 0, posts = 0, host;
    const names = [];
    const peer = createServer({key: readFileSync(keyPath), cert: readFileSync(certPath)}, (request, response) => {
      assert.equal(request.method, 'POST');
      posts++;
      host = request.headers.host;
      response.end('{}');
    });
    peer.on('connection', () => { tcp++; });
    peer.on('secureConnection', socket => { names.push(socket.servername); });
    peer.listen(0, '127.0.0.1');
    await once(peer, 'listening');
    const port = peer.address().port;
    net.setDefaultAutoSelectFamily(true);
    let candidates;
    const lookups = [];
    const attempts = [];
    let firstAttemptSocket;
    const socketConnect = net.Socket.prototype.connect;
    net.Socket.prototype.connect = function (...args) {
      const observe = outcome => (address, targetPort, family) => {
        if (targetPort !== port) return;
        if (attempts.length === 0) firstAttemptSocket = this;
        attempts.push({address, family, outcome, sameSocket: this === firstAttemptSocket});
      };
      this.on('connectionAttempt', observe('attempt'));
      // Some loopback stacks refuse an unbound address immediately. Others
      // time out that candidate before letting the same socket try the peer.
      this.on('connectionAttemptFailed', observe('unusable'));
      this.on('connectionAttemptTimeout', observe('unusable'));
      return Reflect.apply(socketConnect, this, args);
    };
    const originalLookup = dns.lookup;
    dns.lookup = (hostname, options, callback) => {
      lookups.push(options.all === true);
      assert.equal(hostname, 'localhost');
      if (options.all) process.nextTick(callback, null, candidates);
      else process.nextTick(callback, null, candidates[0].address, candidates[0].family);
    };
    syncBuiltinESMExports();
    try {
      const {createOriginalUndiciFetch, prepareOriginalUndiciFetch} = await import(${JSON.stringify(transport)});
      dns.lookup = () => { assert.fail('Late lookup replacement reached the original transport'); };
      syncBuiltinESMExports();
      const endpoint = 'https://localhost:' + port + '/chat/completions';
      const limits = ${JSON.stringify(responseLimits)};
      const selected = createOriginalUndiciFetch({endpoint, requestLimits: ${JSON.stringify(requestLimits)},
        responseLimits: limits, physicalAcquisitionLimits: ${JSON.stringify(physicalAcquisitionLimits)}});
      function prepare(count) {
        candidates = Array.from({length: count}, (_, index) => ({address: '127.0.0.' + (index + 1), family: 4}));
        // Bind the peer only on .1. At the admitted ceiling, the first
        // candidate must fail physically before the original tries .1.
        if (count > 1) [candidates[0], candidates[1]] = [candidates[1], candidates[0]];
        return prepareOriginalUndiciFetch(selected, endpoint,
          {method: 'POST', body: '{}', headers: [], redirect: 'error', signal: new AbortController().signal},
          limits);
      }
      async function complete(physical) {
        const response = await physical.invoke();
        assert.equal(response.status, 200);
        const reader = response.body.getReader();
        assert.equal(Buffer.from((await reader.read()).value).toString(), '{}');
        assert.equal((await reader.read()).done, true);
        reader.releaseLock();
        assert.equal(await physical.cleanup(), true);
      }
      await complete(prepare(16));
      const expectedAttempts = [
        {address: '127.0.0.2', family: 4, outcome: 'attempt', sameSocket: true},
        {address: '127.0.0.2', family: 4, outcome: 'unusable', sameSocket: true},
        {address: '127.0.0.1', family: 4, outcome: 'attempt', sameSocket: true},
      ];
      assert.deepEqual(attempts, expectedAttempts);
      assert.deepEqual([lookups, tcp, names, posts, host], [[true], 1, ['localhost'], 1, 'localhost:' + port]);

      const excess = prepare(17);
      await assert.rejects(excess.invoke(), {code: 'UndiciOriginalLookupCandidatesExceeded'});
      assert.equal(await excess.cleanup(), true);
      assert.deepEqual(attempts, expectedAttempts);
      assert.deepEqual([lookups, tcp, names, posts], [[true,true], 1, ['localhost'], 1]);

      net.setDefaultAutoSelectFamily(false);
      await complete(prepare(1));
      assert.deepEqual([lookups, tcp, names, posts], [[true,true,false], 2, ['localhost','localhost'], 2]);
    } finally {
      net.Socket.prototype.connect = socketConnect;
      dns.lookup = originalLookup;
      syncBuiltinESMExports();
      await new Promise(resolve => peer.close(resolve));
    }
  `, key, cert], {env: {...process.env, NODE_EXTRA_CA_CERTS: cert, NODE_TLS_REJECT_UNAUTHORIZED: '1'},
    timeout: 5000, stdio: 'pipe'});
});

test('explicit physical timeouts require closed positive DATA and retain a private immutable selection', () => {
  assert.equal(fixedOriginalTransportTimeouts(undefined), undefined);
  const source = {connectMs: 100, headersMs: 200, bodyMs: 300};
  const selected = fixedOriginalTransportTimeouts(source);
  source.headersMs = 999;
  assert.deepEqual(selected, {connectMs: 100, headersMs: 200, bodyMs: 300});
  assert(Object.isFrozen(selected));
  let gets = 0;
  for (const value of [null, {}, {connectMs: 1, headersMs: 0, bodyMs: 1},
    {connectMs: 1, headersMs: 1, bodyMs: 1.5}, {connectMs: 2147483648, headersMs: 1, bodyMs: 1},
    {connectMs: 1, headersMs: 1, bodyMs: 1, totalMs: 3},
    {connectMs: 1, get headersMs() {gets++; return 1;}, bodyMs: 1},
    new Proxy({}, {ownKeys() {throw Error('DoNotInspectProxy');}})]) {
    assert.throws(() => fixedOriginalTransportTimeouts(value), {code: 'UndiciOriginalTimeoutsUnavailable'});
  }
  assert.equal(gets, 0);
});

for (const phase of ['headers', 'body']) {
  test(`explicit physical ${phase} timeout retains entered original and cleanup without retry`, {timeout: 5000}, async t => {
    const settings = {connectMs: 1000, headersMs: phase === 'headers' ? 30 : 1000,
      bodyMs: phase === 'body' ? 30 : 1000};
    const f = await fixture(t, (request, response) => {
      if (phase === 'body') {
        response.setHeader('content-type', 'application/json');
        response.write('{'); // Exact partial original; never manufacture EOF.
      }
      // Headers case sends no response. Only Undici's selected physical timer
      // ends this original; there is no fixture abort or response-loss trigger.
    }, {transportTimeouts: settings});
    settings.headersMs = settings.bodyMs = 100000; // Cannot retarget the snapshot.
    const nativeErrors: (string | undefined)[] = [];
    const errors = channel('undici:request:error');
    const onError = (event: unknown) => {
      const {request, error} = event as UndiciEvent;
      if (String(request.origin) === new URL(f.endpoint).origin) nativeErrors.push(error?.code);
    };
    errors.subscribe(onError); t.after(() => errors.unsubscribe(onError));
    let handle: Preparation | undefined;
    let observed!: (state: TransportState) => void;
    const terminal = new Promise<TransportState>(resolve => {observed = resolve;});
    handle = f.prepare({notify() {
      if (handle === undefined) return;
      const state = pollSdkTransport(handle);
      if (state.kind !== 'not-started' && state.kind !== 'pending') observed(state);
    }});
    startSdkTransport(handle);
    const outcome = await terminal;
    assert.equal(f.calls.length, 1);
    assert(nativeErrors.includes(phase === 'headers' ? 'UND_ERR_HEADERS_TIMEOUT' : 'UND_ERR_BODY_TIMEOUT'));
    assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
    if (phase === 'headers') {
      assert.equal(outcome.kind, 'unknown');
      assert.equal(sdkTransportRawObservation(handle), undefined);
    } else {
      assert.equal(outcome.kind, 'response');
      const raw = originalRaw(handle);
      assert.equal(raw.status, 200); assert.equal(raw.transportComplete, false);
      assert.equal(Buffer.from(raw.body).toString(), '{');
    }
    // IO retirement and SDK/raw holding cleanup are separately observed on
    // this SAME preparation. Neither timeout nor process exit is an ACK.
    await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
    await until(() => cleanupSdkPreparation(handle), value => value === true);
    assert.equal(f.calls.length, 1);
  });
}


test('explicit physical connect timeout settles the same stalled TLS connector without reconnect', {timeout: 5000}, async t => {
  const f = await fixture(t, () => assert.fail('TLS never completes into HTTP'), {
    stalledTls: true, transportTimeouts: {connectMs: 30, headersMs: 1000, bodyMs: 1000},
  });
  const codes: (string | undefined)[] = [];
  const errors = channel('undici:request:error');
  const onError = (event: unknown) => {
    const {request, error} = event as UndiciEvent;
    if (String(request.origin) === new URL(f.endpoint).origin) codes.push(error?.code);
  };
  errors.subscribe(onError); t.after(() => errors.unsubscribe(onError));
  let handle: Preparation | undefined;
  let observed!: (state: TransportState) => void;
  const terminal = new Promise<TransportState>(resolve => {observed = resolve;});
  handle = f.prepare({notify() {
    if (handle === undefined) return;
    const state = pollSdkTransport(handle);
    if (state.kind === 'unknown' || state.kind === 'response') observed(state);
  }});
  startSdkTransport(handle);
  assert.equal((await terminal).kind, 'unknown');
  assert(codes.includes('UND_ERR_CONNECT_TIMEOUT'));
  assert.equal(f.connections(), 1); assert.equal(f.calls.length, 0);
  assert.equal(sdkTransportRawObservation(handle), undefined);
  assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
  await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(f.connections(), 1);
  await until(() => f.sockets.size, count => count === 0);
});

for (const flowing of [false, true]) {
  test(`whole physical call clock stops ${flowing ? 'continuous body data' : 'missing headers'} on the same SDK controller`, {timeout: 5000}, async t => {
    let pulse: ReturnType<typeof setInterval> | undefined;
    t.after(() => clearInterval(pulse));
    const f = await fixture(t, (request, response) => {
      if (flowing) {
        response.setHeader('content-type', 'application/json');
        response.write('{');
        // At 10ms the unchanged eight-chunk reader cap wins before the
        // 100ms total clock. Keep that cap intact and deliver continuous
        // data at 25ms so this case observes the actual deadline instead.
        pulse = setInterval(() => response.write(' '), 25);
        response.once('close', () => clearInterval(pulse));
      }
    }, {transportTimeouts: {connectMs: 1000, headersMs: 1000, bodyMs: 1000, callMs: 100}});
    let handle: Preparation | undefined;
    let observed!: (state: TransportState) => void;
    const terminal = new Promise<TransportState>(resolve => {observed = resolve;});
    handle = f.prepare({notify() {
      if (handle === undefined) return;
      const state = pollSdkTransport(handle);
      if (state.kind === 'unknown' || state.kind === 'response') observed(state);
    }});
    assert.equal(f.signals[0].aborted, false);
    startSdkTransport(handle);
    const outcome = await terminal;
    assert.equal(f.calls.length, 1);
    assert.equal(f.signals[0].aborted, true, JSON.stringify({kind: outcome.kind,
      rawIssue: sdkTransportRawObservation(handle)?.issue,
      observedBytes: sdkTransportRawObservation(handle)?.observedBytes}));
    assert.equal(f.signals[0].reason.code, 'UndiciOriginalCallTimeout');
    assert.throws(() => startSdkTransport(handle), {code: 'SdkTransportStartRefused'});
    if (flowing) {
      assert.equal(outcome.kind, 'response');
      const raw = originalRaw(handle);
      assert.equal(raw.status, 200); assert.equal(raw.transportComplete, false);
      assert.equal(raw.issue, 'InferResponseReadCancelled');
      assert(Buffer.from(raw.body).toString().startsWith('{ '), 'Continuous original data precedes total expiry');
    } else {
      assert.equal(outcome.kind, 'unknown');
      assert.equal(sdkTransportRawObservation(handle), undefined);
    }
    await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
    await until(() => cleanupSdkPreparation(handle), value => value === true);
    assert.equal(f.calls.length, 1);
  });
}

test('whole physical call clock retires at original response settlement without late cancellation', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('content-type', 'application/json'); response.end('{}');
  }, {transportTimeouts: {connectMs: 1000, headersMs: 1000, bodyMs: 1000, callMs: 100}});
  let handle: Preparation | undefined;
  let observed!: () => void;
  const terminal = new Promise<void>(resolve => {observed = resolve;});
  handle = f.prepare({notify() {
    if (handle !== undefined && pollSdkTransport(handle).kind === 'response') observed();
  }});
  startSdkTransport(handle); await terminal;
  assert.equal(originalRaw(handle).transportComplete, true);
  await new Promise(resolve => setTimeout(resolve, 150));
  assert.equal(f.signals[0].aborted, false, 'Settled physical read must not become a later Run cancel');
  assert.equal(f.calls.length, 1);
  await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
  await until(() => cleanupSdkPreparation(handle), value => value === true);
});

test('physical timeout snapshots preserve canonical three and four key order for every permutation', () => {
  const permute = (keys: string[]): string[][] => keys.length === 0 ? [[]] : keys.flatMap((key, index) =>
    permute(keys.filter((_, position) => position !== index)).map(rest => [key, ...rest]));
  const cases: [Record<string, number>, string][] = [
    [{bodyMs: 300, connectMs: 100, headersMs: 200}, '{"bodyMs":300,"connectMs":100,"headersMs":200}'],
    [{bodyMs: 300, callMs: 400, connectMs: 100, headersMs: 200}, '{"bodyMs":300,"callMs":400,"connectMs":100,"headersMs":200}'],
  ];
  for (const [values, expected] of cases) for (const keys of permute(Object.keys(values))) {
    const selected = fixedOriginalTransportTimeouts(Object.fromEntries(keys.map(key => [key, values[key]])));
    assert.equal(JSON.stringify(selected), expected);
    assert(Object.isFrozen(selected));
  }
});

test('deadline cleanup aborts the original controller before stopping a pending physical body', {timeout: 5000}, async t => {
  const f = await fixture(t, (request, response) => {
    response.setHeader('content-type', 'application/json'); response.write('{');
  }, {transportTimeouts: {connectMs: 1000, headersMs: 1000, bodyMs: 1000, callMs: 1000}});
  let received = false;
  const errors: boolean[] = [];
  const incoming = channel('undici:request:bodyChunkReceived');
  const failures = channel('undici:request:error');
  const same = (event: unknown) => String((event as UndiciEvent).request.origin) === new URL(f.endpoint).origin;
  const onChunk = (event: unknown) => {if (same(event)) received = true;};
  const onFailure = (event: unknown) => {if (same(event)) errors.push(f.signals[0].aborted);};
  incoming.subscribe(onChunk); failures.subscribe(onFailure);
  t.after(() => {incoming.unsubscribe(onChunk); failures.unsubscribe(onFailure);});
  const handle = f.prepare(); startSdkTransport(handle);
  await until(() => received, value => value === true); await turn();
  assert.equal(f.signals[0].aborted, false);
  assert.equal(pollSdkTransport(handle).kind, 'pending');
  assert.equal(progressSdkOriginalIoCleanup(handle), false, 'Normal progress cannot abandon an active reader');
  assert.equal(cleanupSdkPreparation(handle), false, 'A stop request is not a physical acknowledgement');
  await until(() => errors.length, count => count > 0);
  assert(errors.every(value => value === true), 'Original controller stop must precede physical request failure');
  await until(() => progressSdkOriginalIoCleanup(handle), value => value === true);
  await until(() => cleanupSdkPreparation(handle), value => value === true);
  assert.equal(f.calls.length, 1);
});
