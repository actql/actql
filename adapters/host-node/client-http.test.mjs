import test from 'node:test';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {setTimeout as delay} from 'node:timers/promises';
import {createFixtureClientHttpHandler} from './fixtures/client-http-preparation.fixture.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {diagnosticObserver} from '../host-common/diagnostic-observer.mjs';
import './http-required-preparation.test.mjs';

const ref = {namespaceId: 'namespace-a',
  authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
function submissionRequest(connection, text = 'SELECT 1 AS n') {
  const intent = {kind: 'aql', input: {text, format: 'sql'}, parameters: null};
  return {connection, ...intent,
    submissionRef: {epoch: {version: 'actql-submission-epoch/0.1',
      authorityScopeCid: ref.authorityScopeCid, epochNonce: 'd'.repeat(64),
      notBefore: 0, expiresAt: 4102444800000, authenticator: 'e'.repeat(64)}, nonce: 'saved-id'},
    attemptRef: {operation: 'submit', attemptId: 'saved-attempt'},
    intentCid: 'sha256:' + createHash('sha256').update(canonicalJson({
      version: 'actql-submitted-intent/0.1', intent}, {dataKeys: true})).digest('hex')};
}

const state = {version: 'actql-run-state/0.1', run_id: 'run-a',
  status: 'succeeded', revision:0, updated_at: '2026-09-24T00:00:00.000Z',
  next_action: {kind: 'refresh_availability', results: ['answer']},
  result_available: false, result_availability: {answer: {
    state: 'unknown', observed_at: '2026-09-24T00:00:00.000Z',
    reason: 'verification_pending'}}};

// Transport outcome fixtures use the same installed Request owner as other
// HTTP callers. Missing preparation remains a separate installation refusal.


async function withServer(handler, run) {
  const server = createServer(handler);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  try {
    return await run(`http://127.0.0.1:${server.address().port}`);
  } finally {
    await new Promise(resolve => server.close(resolve));
  }
}

test('HTTP Check rejects unpaired source surrogates before authorization or dispatch', async () => {
  const handler = createFixtureClientHttpHandler({
    authenticate: () => 'principal',
    authorizeConnection() { assert.fail('Invalid source must not be authorized'); },
    prepareRequest() { assert.fail('Invalid source must not be prepared'); },
    check() { assert.fail('Invalid source must not be checked'); },
  });
  const connection = {mode: 'remote', owner: 'remote', consentRefs: [], runners: []};
  await withServer(handler, async base => {
    for (const text of ["SELECT '\ud800' AS label", "SELECT '\udfff' AS label", "SELECT '\ud800x\udfff' AS label"]) {
      const reply = await fetch(`${base}/actql/client/0.1/check`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection, kind: 'text', scope: 'bound_input',
          input: {text, format: 'sql'}, parameters: null}),
        signal: AbortSignal.timeout(2000),
      });
      assert.equal(reply.status, 400);
      assert.deepEqual(await reply.json(), {code: 'InvalidClientRequest'});
    }
  });
});





test('diagnostic delivery consumes throw and rejection without changing callers',
  async () => {
    for (const observe of [() => { throw new Error('SinkFailed'); },
      () => Promise.reject(new Error('SinkFailed'))]) {
      const sink = diagnosticObserver(observe);
      assert.equal(sink('event', {}), undefined);
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(sink.status().failures, 1);
      assert.equal(sink.status().active, 0);
      sink.close();
    }
  });

test('closing one diagnostic owner does not poison a later installation',
  async () => {
    let calls = 0;
    const observe = () => { calls++; };
    const first = diagnosticObserver(observe);
    first('before-close', {});
    for (let queued = 0; queued < 33; queued++) first('queued', {});
    assert.deepEqual(first.status(), {queued: 32, active: 1, dropped: 1, failures: 0, closed: false});
    first.close();
    assert.deepEqual(first.status(), {queued: 0, active: 1, dropped: 33, failures: 0, closed: true});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls, 0);
    const later = diagnosticObserver(observe);
    assert.notEqual(later, first);
    later('later-host', {});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls, 1);
    later.close();
  });





test('installed preparation cannot disappear before Run acceptance', async () => {
  let preparations = 0, admissions = 0;
  const handler = createFixtureClientHttpHandler({
    authenticate: () => 'principal-a', authorizeConnection: () => true,
    prepareRequest(operation) {
      assert.equal(operation, 'submit-intent');
      preparations++;
      return undefined;
    },
    submitIntent() { admissions++; return undefined; },
  });
  await withServer(handler, async base => {
    const connection = {mode: 'local', owner: 'local', runners: [], consentRefs: []};
    const response = await fetch(`${base}/actql/client/0.1/submit-intent`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify(submissionRequest(connection)),
    });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
  });
  assert.equal(preparations, 1);
  assert.equal(admissions, 0);
});




























test('HTTP Request preparation retains the original through aliases and finishes after dispatch', async () => {
  const events = [];
  let original, derived;
  const handler = createFixtureClientHttpHandler({
    authenticate() {events.push('authenticate'); return 'original-principal';},
    authorizeConnection() {events.push('authorize'); return true;},
    async prepareRequest(operation, request) {
      assert.equal(operation, 'status');
      assert.ok(Object.isFrozen(request));
      original = request;
      events.push('prepare');
      await Promise.resolve();
      return {body: request, beforeReply() {events.push('before-reply');},
        bindRequest(value) {derived = value; events.push('bind');},
        finish(terminal) {assert.equal(terminal, 'returned'); events.push('finish');}};
    },
    async observeRun(request) {
      assert.strictEqual(request, derived);
      assert.equal(request.principalId, original.principalId);
      assert.strictEqual(request.connection, original.connection);
      events.push('dispatch');
      await Promise.resolve();
      return state;
    },
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []}, ref}), signal: AbortSignal.timeout(2000),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), state);
  });
  assert.deepEqual(events, ['authenticate', 'authorize', 'prepare', 'bind', 'dispatch', 'before-reply', 'finish']);
});

test('HTTP Request preparation failure cannot dispatch or become a known refusal', async () => {
  let dispatches = 0;
  const handler = createFixtureClientHttpHandler({authenticate: () => 'principal',
    authorizeConnection: () => true,
    prepareRequest() {throw new TypeError('OriginalPreparationFailure');},
    observeRun() {dispatches++; return state;},
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []}, ref}), signal: AbortSignal.timeout(2000),
    });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
  });
  assert.equal(dispatches, 0);
});




test('selected HTTP Request preparation cannot fall back after an absent carrier', async () => {
  let dispatches = 0;
  const handler = createFixtureClientHttpHandler({authenticate: () => 'principal',
    authorizeConnection: () => true, prepareRequest() {},
    observeRun() {dispatches++; return state;},
  });
  await withServer(handler, async base => {
    const response = await fetch(`${base}/actql/client/0.1/status`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
        consentRefs: [], runners: []}, ref}), signal: AbortSignal.timeout(2000),
    });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
  });
  assert.equal(dispatches, 0);
});




test('HTTP read response close releases its original Request when end callback is absent',
  {timeout: 10000}, async () => {
    const events = [];
    const finishes = [];
    let handlerSettled = false, originalEndCallback;
    let responseClosed;
    const closed = new Promise(resolve => { responseClosed = resolve; });
    const handler = createFixtureClientHttpHandler({
      authenticate: () => 'principal', authorizeConnection: () => true,
      prepareRequest(operation, original) {
        assert.equal(operation, 'read');
        return {body: original, bindRequest() {}, beforeReply() {},
          finish(terminal) {finishes.push(terminal); events.push('request-finished');}};
      },
      async deliverResult(request, sink, signal) {
        assert.equal(request.resultName, 'answer');
        assert.equal(signal.aborted, false);
        await sink.write(Buffer.from('{"value":1}\n'));
        await sink.finish();
        events.push('delivery-port-returned');
      },
    });
    await withServer((request, response) => {
      const end = response.end;
      response.end = function(...args) {
        originalEndCallback = args.at(-1);
        assert.equal(typeof originalEndCallback, 'function');
        events.push('native-end-invoked');
        // Exercise callback loss at the existing physical edge. The original
        // native end still runs, and its real close event is observed. The
        // selected original callback is never invoked by this fixture.
        return Reflect.apply(end, this, args.slice(0, -1));
      };
      response.once('close', () => {
        events.push('native-response-close');
        assert.equal(response.writableEnded, true);
        responseClosed();
      });
      handler(request, response).then(() => {
        handlerSettled = true; events.push('handler-returned');
      });
    }, async base => {
      const response = await fetch(`${base}/actql/client/0.1/read`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref, resultName: 'answer',
          format: 'jsonl', attemptId: 'read-end-close'}),
        signal: AbortSignal.timeout(2000),
      });
      assert.equal(response.status, 200);
      assert.equal(await response.text(), '{"value":1}\n\x1e');
      await closed;
      await new Promise(resolve => setImmediate(resolve));
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(typeof originalEndCallback, 'function');
      assert.deepEqual(events.slice(0, 3), [
        'delivery-port-returned', 'native-end-invoked', 'native-response-close']);
      assert.equal(handlerSettled, true, 'Original HTTP handler must settle after physical response close without inventing an end callback ACK');
      assert.deepEqual(finishes, ['failed']);
    });
  });

// The same whole-handler component, with real ServerResponse callback/close
// events and explicit delivery/preparation ports; no Result authority is issued.
async function httpReadSettlement(mode, edge = 'end') {
  const primary = new Error('OriginalResponseFailure');
  const late = new Error('LateNativeCallbackFailure');
  const finishes = [], destroys = [], physicalErrors = [];
  let originalCallback, nativeCallbacks = 0, writes = 0, responseObject;
  const acknowledgements = [];
  let ended;
  const handlerEnded = new Promise(resolve => { ended = resolve; });
  const handler = createFixtureClientHttpHandler({
    authenticate: () => 'principal', authorizeConnection: () => true,
    prepareRequest(_operation, original) {
      return {body: original, bindRequest() {}, beforeReply() {},
        finish(terminal) {finishes.push(terminal);}};
    },
    async deliverResult(_request, sink) {
      await sink.write(Buffer.from('{"value":1}\n'));
      acknowledgements.push('body');
      await sink.finish();
      acknowledgements.push('finish');
    },
  });
  await withServer((request, response) => {
    responseObject = response;
    // Retain the physical error for identity assertions; this fixture owns it.
    response.on('error', error => { physicalErrors.push(error); });
    const end = response.end, destroy = response.destroy;
    response.destroy = function(error) {
      destroys.push(error);
      return Reflect.apply(destroy, this, [error]);
    };
    if (edge === 'end') response.end = function(...args) {
      originalCallback = args.at(-1);
      assert.equal(typeof originalCallback, 'function');
      if (mode === 'native-ack') {
        args[args.length - 1] = function(...callbackArgs) {
          nativeCallbacks++;
          return Reflect.apply(originalCallback, this, callbackArgs);
        };
        return Reflect.apply(end, this, args);
      }
      const answer = Reflect.apply(end, this, args.slice(0, -1));
      if (mode === 'error-first') response.emit('error', primary);
      return answer;
    };
    else {
      const write = response.write;
      response.write = function(...args) {
        writes++;
        if (writes !== (edge === 'body' ? 1 : 2)) return Reflect.apply(write, this, args);
        originalCallback = args.at(-1);
        assert.equal(typeof originalCallback, 'function');
        const answer = Reflect.apply(write, this, args.slice(0, -1));
        response.destroy();
        return answer;
      };
    }
    handler(request, response).then(ended);
  }, async base => {
    // Transport failure is not classified as a known refusal or successful
    // delivery here. The assertions concern the original handler's lifetime.
    try {
      const response = await fetch(`${base}/actql/client/0.1/read`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref, resultName: 'answer',
          format: 'jsonl', attemptId: 'read-end-settlement'}),
        signal: AbortSignal.timeout(2000),
      });
      await response.arrayBuffer();
    } catch {}
    const handlerDeadline = new AbortController();
    try {
      await Promise.race([handlerEnded, delay(2000, undefined, {signal: handlerDeadline.signal}).then(() => {
        assert.fail('The original Request did not return after the HTTP response closed');
      })]);
    } finally {handlerDeadline.abort();}
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(finishes, [mode === 'native-ack' ? 'returned' : 'failed']);
    assert.equal(nativeCallbacks, mode === 'native-ack' ? 1 : 0);
    assert.deepEqual(acknowledgements, edge === 'body' ? [] : edge === 'finish' ? ['body'] : ['body', 'finish']);
    assert.equal(responseObject.listenerCount('close'), 0);
    assert.equal(responseObject.listenerCount('error'), 1); // Only fixture owner.
    if (mode === 'error-first') assert.strictEqual(destroys[0], primary);
    if (mode !== 'native-ack') {
      const before = [...destroys];
      // Deliberately late/duplicate callbacks are fault DATA after physical
      // close and original lifetime settlement, never a synthetic native ACK.
      originalCallback();
      originalCallback(late);
      await new Promise(resolve => setImmediate(resolve));
      assert.deepEqual(finishes, ['failed']);
      assert.deepEqual(destroys, before);
    }
    return {finishes, physicalErrors};
  });
}

test('HTTP read native end callback ACK releases its Request and listeners',
  {timeout: 10000}, () => httpReadSettlement('native-ack'));

test('HTTP read close rejects once and ignores late duplicate end callbacks',
  {timeout: 10000}, () => httpReadSettlement('close-first'));

test('HTTP read response error retains its primary through close and late callbacks',
  {timeout: 10000}, () => httpReadSettlement('error-first'));

for (const edge of ['body', 'finish']) {
  test(`HTTP read closes with an unacknowledged ${edge} write and releases the Request`,
    {timeout: 10000}, () => httpReadSettlement('close-first', edge));
}


test('HTTP Result bind failure prevents service entry and finishes only its original Request',
  {timeout: 10000}, async () => {
    const primary = new Error('OriginalResultRequestBindFailure');
    const terminals = [];
    let services = 0, binds = 0;
    const handler = createFixtureClientHttpHandler({
      authenticate: () => 'original-principal', authorizeConnection: () => true,
      prepareRequest(_operation, body) {
        return {body, beforeReply() {assert.fail('Failed bind cannot publish');},
          bindRequest() {binds++; throw primary;},
          finish(terminal) {terminals.push(terminal);}};
      },
      deliverResult() {services++; assert.fail('UnboundResultService');},
    });
    await withServer(handler, async base => {
      const response = await fetch(`${base}/actql/client/0.1/read`, {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote',
          runners: [], consentRefs: []}, ref, resultName: 'answer',
          format: 'jsonl', attemptId: 'failed-original-bind'}),
        signal: AbortSignal.timeout(2000),
      });
      assert.equal(response.status, 500);
      assert.deepEqual(await response.json(), {code: 'ClientHostFailure'});
    });
    assert.equal(binds, 1);
    assert.equal(services, 0);
    assert.deepEqual(terminals, ['failed']);
  });
