import assert from 'node:assert/strict';
import {createHook} from 'node:async_hooks';
import dns from 'node:dns';
import {once} from 'node:events';
import {closeSync, open, openSync, readFileSync} from 'node:fs';
import {createServer as createHttpServer} from 'node:http';
import {createServer as createHttpsServer} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import net from 'node:net';
import {setImmediate as turn, setTimeout as wait} from 'node:timers/promises';

type Transport = typeof import('@actql/local-node/_internal/model-http-transport');
type Limits = Pick<Parameters<Transport['createOriginalUndiciFetch']>[0],
  'requestLimits' | 'responseLimits' | 'physicalAcquisitionLimits'>;

async function credential({requestLimits, responseLimits, physicalAcquisitionLimits}: Limits) {
  const {createOriginalUndiciFetch} = await import('@actql/local-node/_internal/model-http-transport');
  const {interceptSdkRequest, prepareSdkTransport, bindSdkTransportCredential,
    startSdkTransport, pollSdkTransport, cleanupSdkPreparation} = await import('./_internal/intercepted-request.mjs');
  const endpoint = 'https://api.openai.com/v1/chat/completions';
  const placeholder = 'fixture-marker';
  const bounds = requestLimits;
  const fetch = createOriginalUndiciFetch({endpoint, requestLimits: bounds, responseLimits,
    physicalAcquisitionLimits: physicalAcquisitionLimits, registeredCredential: {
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
  async function retire(handle: unknown) {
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
}

async function queuedLookup({requestLimits, responseLimits, physicalAcquisitionLimits}: Limits, mode: 'cancel' | 'deadline', fifo: string) {
  const {createOriginalUndiciFetch, prepareOriginalUndiciFetch} = await import('@actql/local-node/_internal/model-http-transport');
  const peer = createHttpServer();
  let tcp = 0, posts = 0;
  peer.on('connection', () => { tcp++; });
  peer.on('request', (_, response) => { posts++; response.end('{}'); });
  peer.listen(0, '127.0.0.1');
  await once(peer, 'listening');

  const requests = new Set<number>();
  let returns = 0;
  const observer = createHook({
    init(id, type) { if (type === 'GETADDRINFOREQWRAP') requests.add(id); },
    before(id) { if (requests.has(id)) returns++; },
  }).enable();
  // The real Node getaddrinfo request queues behind a single uv worker
  // held in the OS, even though socket destruction can already settle.
  const worker = new Promise<number>((resolve, reject) =>
    open(fifo, 'r', (error, fd) => error ? reject(error) : resolve(fd)));
  let released = false;
  function release() {
    if (!released) {
      closeSync(openSync(fifo, 'w'));
      released = true;
    }
  }
  try {
      const address = peer.address();
      assert.ok(address && typeof address !== 'string');
      const endpoint = 'http://localhost:' + address.port + '/chat/completions';
    const controller = new AbortController();
    const limits = responseLimits;
    const fetch = createOriginalUndiciFetch({
      endpoint, requestLimits: requestLimits, responseLimits: limits,
      physicalAcquisitionLimits: physicalAcquisitionLimits,
      transportTimeouts: {connectMs: 3000, headersMs: 3000, bodyMs: 3000,
        ...(mode === 'deadline' ? {callMs: 150} : {})},
    });
    const physical = prepareOriginalUndiciFetch(fetch, endpoint,
      {method: 'POST', body: '{}', headers: [], redirect: 'error', signal: controller.signal},
      limits, controller);
      assert.ok(physical);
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
  } finally {
    release();
    closeSync(await worker);
    observer.disable();
    await new Promise<void>(resolve => peer.close(() => resolve()));
  }
}

async function lookupCandidates({requestLimits, responseLimits, physicalAcquisitionLimits}: Limits, keyPath: string, certPath: string) {
  let tcp = 0, posts = 0;
  let host: string | undefined;
  const names: (string | false | null | undefined)[] = [];
  const peer = createHttpsServer({key: readFileSync(keyPath), cert: readFileSync(certPath)}, (request, response) => {
    assert.equal(request.method, 'POST');
    posts++;
    host = request.headers.host;
    response.end('{}');
  });
  peer.on('connection', () => { tcp++; });
  peer.on('secureConnection', socket => { names.push(socket.servername); });
  peer.listen(0, '127.0.0.1');
  await once(peer, 'listening');
  const address = peer.address();
  assert.ok(address && typeof address !== 'string');
  const port = address.port;
  net.setDefaultAutoSelectFamily(true);
  let candidates: {address: string; family: number}[] = [];
  const lookups: boolean[] = [];
  const attempts: {address: string; family: number; outcome: string; sameSocket: boolean}[] = [];
  let firstAttemptSocket: net.Socket | undefined;
  const socketConnect = net.Socket.prototype.connect;
  net.Socket.prototype.connect = function (this: net.Socket, ...args: unknown[]) {
    const observe = (outcome: string) => (address: string, targetPort: number, family: number) => {
      if (targetPort !== port) return;
      if (attempts.length === 0) firstAttemptSocket = this;
      attempts.push({address, family, outcome, sameSocket: this === firstAttemptSocket});
    };
    this.on('connectionAttempt', observe('attempt'));
    // Some loopback stacks refuse an unbound address immediately. Others
    // time out that candidate before letting the same socket try the peer.
    this.on('connectionAttemptFailed', observe('unusable'));
    this.on('connectionAttemptTimeout', observe('unusable'));
    return Reflect.apply(socketConnect, this, args) as net.Socket;
  } as typeof socketConnect;
  const originalLookup = dns.lookup;
  const lookup = (hostname: string, options: {all?: boolean}, callback: (error: null, address: typeof candidates | string, family?: number) => void) => {
    lookups.push(options.all === true);
    assert.equal(hostname, 'localhost');
    if (options.all) process.nextTick(callback, null, candidates);
    else process.nextTick(callback, null, candidates[0].address, candidates[0].family);
  };
  dns.lookup = lookup as typeof originalLookup;
  syncBuiltinESMExports();
  try {
    const {createOriginalUndiciFetch, prepareOriginalUndiciFetch} = await import('@actql/local-node/_internal/model-http-transport');
    // This temporary replacement always throws, including Node's overloaded signatures.
    dns.lookup = (() => assert.fail('Late lookup replacement reached the original transport')) as unknown as typeof originalLookup;
    syncBuiltinESMExports();
    const endpoint = 'https://localhost:' + port + '/chat/completions';
    const limits = responseLimits;
    const selected = createOriginalUndiciFetch({endpoint, requestLimits: requestLimits,
      responseLimits: limits, physicalAcquisitionLimits: physicalAcquisitionLimits});
    function prepare(count: number) {
      candidates = Array.from({length: count}, (_, index) => ({address: '127.0.0.' + (index + 1), family: 4}));
      // Bind the peer only on .1. At the admitted ceiling, the first
      // candidate must fail physically before the original tries .1.
      if (count > 1) [candidates[0], candidates[1]] = [candidates[1], candidates[0]];
      return prepareOriginalUndiciFetch(selected, endpoint,
        {method: 'POST', body: '{}', headers: [], redirect: 'error', signal: new AbortController().signal},
        limits);
    }
    async function complete(physical: ReturnType<Transport['prepareOriginalUndiciFetch']>) {
      assert.ok(physical);
      const response = await physical.invoke();
      assert.equal(response.status, 200);
      const reader = response.body.getReader();
      const {value} = await reader.read();
      assert.ok(value instanceof Uint8Array);
      assert.equal(Buffer.from(value).toString(), '{}');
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
    assert.ok(excess);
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
    await new Promise<void>(resolve => peer.close(() => resolve()));
  }
}

const [selection, wire, first, second] = process.argv.slice(2);
assert.ok(wire);
const limits: Limits = JSON.parse(wire);
switch (selection) {
case 'credential':
  await credential(limits);
  break;
case 'queued-lookup':
  assert.ok((first === 'cancel' || first === 'deadline') && second);
  await queuedLookup(limits, first, second);
  break;
case 'lookup-candidates':
  assert.ok(first && second);
  await lookupCandidates(limits, first, second);
  break;
default:
  assert.fail('Unknown original transport fixture selection');
}
