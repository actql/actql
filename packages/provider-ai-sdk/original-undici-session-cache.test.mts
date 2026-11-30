import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import {createRequire} from 'node:module';
import test from 'node:test';
import type * as Undici from 'undici';
import type {ConnectionOptions} from 'node:tls';

// Separate Node test-file process. Retain the actual pinned CJS implementation
// while observing the selected options before its ESM consumer is loaded.
const require = createRequire(import.meta.resolve('@actql/local-node/_internal/model-http-transport'));
const undici: typeof Undici = require('undici');
const originalBuilder = undici.buildConnector;
type Connector = ReturnType<typeof originalBuilder>;
type ConnectorOptions = Parameters<typeof originalBuilder>[0];
type FixtureSocket = EventEmitter & {setKeepAlive: () => FixtureSocket; setNoDelay: () => FixtureSocket};
const selections: {options: ConnectorOptions; connector: Connector}[] = [];
undici.buildConnector = options => {
  const connector = Reflect.apply(originalBuilder, undici, [options]) as Connector;
  selections.push({options, connector});
  return connector;
};
let physical: typeof import('@actql/local-node/_internal/model-http-transport');
try {
  physical = await import('@actql/local-node/_internal/model-http-transport');
} finally {
  undici.buildConnector = originalBuilder;
}

function prepared() {
  const responseLimits = {maxBytes: 2048, maxChunkBytes: 512, maxChunks: 16,
    maxHeaderBytes: 1024, observedHeaders: []};
  const endpoint = 'https://fixture.invalid/v1/chat/completions';
  const fetch = physical.createOriginalUndiciFetch({endpoint,
    requestLimits: {maxBytes: 1000, maxHeaderBytes: 1024, maxHeaders: 8},
    responseLimits, physicalAcquisitionLimits: {
      maxPlaintextBytes: 65536, maxBorrowedBackingBytes: 131072, maxReads: 64}});
  const call = physical.prepareOriginalUndiciFetch(fetch, endpoint,
    {method: 'POST', body: '{}', headers: [], redirect: 'error',
      signal: new AbortController().signal}, responseLimits);
  assert.ok(call);
  return call;
}

test('selected original preparation disables unused TLS session caching before any invoke', async () => {
  const before = selections.length;
  const call = prepared();
  try {
    assert.equal(selections.length, before + 1);
    const originalOptions = selections[before]?.options;
    assert.ok(originalOptions && 'lookup' in originalOptions && 'onread' in originalOptions);
    const {lookup, onread, ...options} = originalOptions;
    assert.equal(typeof lookup, 'function');
    assert.deepEqual(options, {allowH2: false, maxCachedSessions: 0});
    assert.ok(onread && typeof onread === 'object' &&
      'buffer' in onread && ArrayBuffer.isView(onread.buffer) && 'callback' in onread);
    assert.equal(onread.buffer.byteLength, 512);
    assert.equal(onread.buffer.buffer.byteLength, 512);
    assert.equal(typeof onread.callback, 'function');
  } finally {
    // Actual unstarted Client cleanup; not a Model/Store or TLS close witness.
    assert.equal(await call.cleanup(), true);
  }
});

test('actual pinned connector registers default tickets but no selected cache tickets', async t => {
  const call = prepared();
  const selection = selections.at(-1);
  assert.ok(selection);
  const selected = selection.connector;
  // Only the already-selected connector invokes this synthetic TLS port.
  const tls: {connect: (options: ConnectionOptions) => FixtureSocket} = require('node:tls');
  const originalConnect = tls.connect;
  const originalRegister = FinalizationRegistry.prototype.register;
  let registers = 0;
  let socket: FixtureSocket | undefined;
  let callbackCount = 0;
  FinalizationRegistry.prototype.register = function(...args) {
    registers++;
    return Reflect.apply(originalRegister, this, args);
  };
  // Synthetic Socket events only: no TCP, handshake, credential or Provider.
  // This exercises the unmodified selected connector/session-cache logic;
  // it proves no TLS/native size or physical termination bound.
  tls.connect = options => {
    assert.equal(options.session, null);
    const original = Object.assign(new EventEmitter(), {
      setKeepAlive: (): FixtureSocket => original,
      setNoDelay: (): FixtureSocket => original,
    });
    socket = original;
    return original;
  };
  try {
    const exercise = async (connector: Connector) => {
      const connected: Parameters<Connector>[1] = (error, current) => {
        assert.equal(error, null);
        assert.equal(current, socket);
        callbackCount++;
      };
      // Retain the original diagnostic's numeric port at the JS port boundary.
      const returned = Reflect.apply(connector, undefined, [{hostname: 'fixture.invalid',
        host: 'fixture.invalid', protocol: 'https:', port: 443,
        servername: 'fixture.invalid'}, connected]) as ReturnType<Connector>;
      assert.ok(socket);
      assert.equal(returned, socket);
      socket.emit('secureConnect');
      // Complete the same connector's scheduled timeout retirement.
      await Promise.resolve();
      for (let index = 0; index < 17; index++) {
        socket.emit('session', Buffer.from([index]));
      }
    };
    await exercise(Reflect.apply(originalBuilder, undici, [{allowH2: false}]) as Connector);
    assert.equal(registers, 17, 'actual default same-key registration control');
    const baseline = registers;
    await exercise(selected);
    assert.equal(registers - baseline, 0, 'same selected connector, no resumption registrations');
    assert.equal(callbackCount, 2);
    t.diagnostic('Actual pinned cache logic/synthetic socket; TLS/native/Model grant/public0');
  } finally {
    tls.connect = originalConnect;
    FinalizationRegistry.prototype.register = originalRegister;
    assert.equal(await call.cleanup(), true);
  }
});
