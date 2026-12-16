import test from 'node:test';
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {setImmediate as turn} from 'node:timers/promises';
import {open, readFile, readdir} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {join} from 'node:path';
import {createOpenAI} from '@ai-sdk/openai';
import {readReportedResponse, readReportedUsage, sdkProvider, verifyRequest} from
  '../../packages/provider-ai-sdk/_internal/openai-chat.mjs';
import {createAdmittedRegisteredSdkPreflight} from
  '../../packages/provider-ai-sdk/_internal/model-port.mjs';
import {cleanupSdkPreparation, confirmSavedSdkTransportResponse, pollSdkDecode, prepareRegisteredSdkLanguageModel,
  pollSdkPreparation, pollSdkTransport, prepareSdkTransport, sdkTransportRawObservation,
  startSdkTransport, takeSavedSdkDecodedResult, takeSdkDecodedResult}
  from '../../packages/provider-ai-sdk/_internal/intercepted-request.mjs';
import {openNodeInferOperation} from './infer-operation.mjs';
import {createModelRawCaptureStorePort, createModelRawTransportPersistence,
  createModelRawTransportPersistenceFactory}
  from './infer-raw-capture.mjs';
import {rawCaptureStoreFixture} from './infer-raw-capture.fixture.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';
import {createInferIoNotification, claimInferIoNotification} from './infer-io-notification.mjs';

const wire = '{"id":"original-response","model":"reported-model","choices":' +
  '[{"index":0,"message":{"role":"assistant","content":"{\\"risk\\":\\"low\\"}"},' +
  '"finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":2},' +
  '"opaque":"é\\r\\n"}\r\n';
const input = 'Original é\r\n';
const observedAt = '2026-10-12T00:00:00.000Z';
const responseLimits = {maxBytes: 4096, maxChunkBytes: 4096, maxChunks: 8,
  maxHeaderBytes: 128, observedHeaders: ['content-type']};

async function until(read, predicate, io) {
  for (let i = 0; i < 300; i++) {
    const ticket = io.arm();
    try {
      const value = read();
      if (predicate(value)) return value;
      assert.notEqual(value?.kind, 'unknown', 'Unexpected original physical Unknown');
      await ticket.promise;
    } finally {
      ticket.dispose();
    }
  }
  assert.fail('Joined private SDK/Store did not reach its finite observation');
}

async function joinedFixture(t, {bytes = Buffer.from(wire), storeFault = {},
  physicalFor = f => f.physical, beforeStart = async () => {}, deferredRaw = false} = {}) {
  const f = await rawCaptureStoreFixture(t, {bytes, ...storeFault});
  const notification = createInferIoNotification();
  const io = claimInferIoNotification(notification);
  t.after(() => io.close());
  const wait = (read, predicate) => until(read, predicate, io);
  t.diagnostic('joined boundary: original Store fixture opened');
  const serverState = {requests: 0, requestBody: undefined};
  const server = createServer((request, response) => {
    serverState.requests++;
    const chunks = [];
    let used = 0;
    request.on('data', chunk => {
      used += chunk.length;
      if (used > 4096) { request.destroy(); return; }
      chunks.push(chunk);
    });
    request.on('end', () => {
      serverState.requestBody = Buffer.concat(chunks).toString('utf8');
      assert.equal(request.method, 'POST');
      assert.equal(request.url, '/v1/chat/completions');
      assert.equal(JSON.parse(serverState.requestBody).messages[0].content, input);
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(bytes);
    });
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.diagnostic('joined boundary: loopback fixture listening');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  });
  const request = Object.freeze({original: Symbol('semantic request double')});
  const entry = Object.freeze({original: Symbol('consumed original Entry double')});
  const admission = Object.freeze({original: Symbol('selected SDK admission double')});
  const profile = Object.freeze({});
  const baseURL = `http://127.0.0.1:${server.address().port}/v1`;
  const route = Object.freeze({selector:'fixture-chat',modelId:'gpt-4.1-nano',
    apiMode:'chat_completions',endpoint:baseURL+'/chat/completions'});
  const providerOptions = Object.freeze({openai:Object.freeze({})});
  const createLanguageModel = fetch => createOpenAI({baseURL,
    apiKey:'fixture-only-not-a-service-secret',fetch}).chat(route.modelId);
  const registeredSdk = {route,sdkProvider,createLanguageModel,providerOptions,readReportedResponse,readReportedUsage,
    verifyRequest:(body,options)=>verifyRequest(body,options,route,providerOptions),
    sdkPackage:'@ai-sdk/openai',sdkVersion:'4.0.91',lockArtifactCid:'original-lock',adapterArtifactCid:'original-adapter'};
  const installation = Object.freeze({endpoint:route.endpoint,build_artifact_cid:registeredSdk.adapterArtifactCid,
    sdk:{package_name:registeredSdk.sdkPackage,version:registeredSdk.sdkVersion,
      interface:'v4',lock_artifact_cid:registeredSdk.lockArtifactCid}});
  const registration = Object.freeze({original: Symbol('raw grant double')});
  let originalCall;
  let observes = 0;
  let physicalStarts = 0;
  let bindRaw;
  const originalOperation = deferredRaw ? openNodeInferOperation({provider:{},
    rawCaptureBinder:(registration,persistence)=>bindRaw(registration,persistence),
    moon:{clientProgramStartScopedInferExecution:()=>({$tag:1,_0:{}}),
      clientProgramCancelInferExecution:()=>{},clientProgramInferExecutionStopped:()=>true,
      clientProgramCleanupInferExecution:()=>({$tag:1,_0:true})}}) : undefined;
  if (originalOperation !== undefined) t.after(()=>originalOperation.close());
  const retained = [];
  // Real pinned SDK, final loopback fetch and encrypted Store/holding. The
  // Common grant/Entry/nominal receipt below are explicitly doubles; this is
  // neither a public Run nor original Ledger/complete-answer acceptance.
  let decodeSaved;
  const moon = {...f.moon,
    clientProgramOwnNodeModelRawResponse,
    clientProgramAdmittedStructuredSdkRouteMatches(...actual) {
      assert.deepEqual(actual,[admission,route.selector,route.modelId,route.apiMode,route.endpoint]);
      return true;
    },
    clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
    clientProgramModelStructuredRequestPlan(selected, actual, count, tokens, cost, duration,
      originalProfile, originalInstallation, start, read) {
      assert.strictEqual(selected, admission);
      assert.strictEqual(originalProfile, profile);
      assert.strictEqual(originalInstallation, installation);
      assert.equal(actual, request);
      decodeSaved=read;
      assert.ok(count > 0n && count <= 4096n);
      assert.equal(tokens, 16n);
      assert.equal(cost, 0n);
      assert.equal(duration, 500n);
      return {$tag: 1, _0: {start}};
    },
    clientProgramModelPhysicalCallForRequest(actual, original, poll, cancel, cleanup) {
      assert.equal(actual, entry);
      assert.equal(original, request);
      assert.equal(originalCall, undefined);
      originalCall = Object.freeze({poll, cancel, cleanup});
      return originalCall;
    },
    clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
    clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
    clientProgramModelPhysicalSavedStructured(call, receipt, confirmedBytes) {
      assert.strictEqual(call, originalCall);
      assert.strictEqual(receipt, f.receipt);
      assert.deepEqual(Buffer.from(confirmedBytes), Buffer.from(bytes));
      const observation = decodeSaved(call, receipt, confirmedBytes);
      f.state.structuredObservation = observation;
      if (observation === undefined) return {$tag:0,_0:{kind:'FixtureNoDecodedAnswer'}};
      return {$tag:1,_0:{kind:'saved',receipt,bytes:confirmedBytes,observation}};
    },
    clientProgramObserveInferRawCapture(call, grant, body, status, eof, at) {
      assert.equal(call, originalCall);
      assert.equal(grant, registration);
      assert.deepEqual(Buffer.from(body), Buffer.from(bytes));
      assert.equal(status, 200);
      assert.equal(eof, true);
      assert.equal(at, observedAt);
      observes++;
      return {$tag: 1, _0: f.view};
    },
  };
  const persistence = (deferredRaw ? createModelRawTransportPersistenceFactory
    : createModelRawTransportPersistence)({store: physicalFor(f),
    moon, registration, operation:originalOperation,
    retainHolding: value => retained.push(value), notify: io.notify});
  const projectedInput='{"text":"Original é\\r\\n"}';
  const schema={type:'object',properties:{risk:{type:'string'}},required:['risk'],additionalProperties:false};
  const cursor = Object.freeze({});
  const projected = {_0: input, _1: projectedInput, _2: JSON.stringify(schema),
    _3: 'task', _4: 'prompt', _5: 'schema', _6: route.selector};
  let projectionSteps=0;
  moon.clientProgramStartAdmittedStructuredSdkProjection=(selected, actual, originalProfile, originalInstallation)=>{
    assert.strictEqual(selected, admission);assert.strictEqual(actual, request);
    assert.strictEqual(originalProfile, profile);assert.strictEqual(originalInstallation, installation);
    return {$tag:1,_0:cursor};
  };
  moon.clientProgramAdvanceOpenAIChatProjection=actual=>{
    assert.equal(actual, cursor);
    return {$tag:1,_0:++projectionSteps===2 ? projected : undefined};
  };
  moon.clientProgramRetireOpenAIChatProjection=actual=>assert.equal(actual, cursor);
  moon.clientProgramModelRequestGeneration=()=>({_0:route.selector,_1:0.25,_2:0.875,_3:16n,_4:undefined});
  const port = createAdmittedRegisteredSdkPreflight({moon, request, admission, registeredSdk,
    profile, installation, quantities:{tokens:16n,costUnits:0n,durationMs:500n},
    fetch(...args) { physicalStarts++; return fetch(...args); },
    responseLimits, notify:io.notify, checked, observeAt:()=>observedAt,
    taskCid:'task',promptCid:'prompt',outputSchemaCid:'schema',modelSelector:route.selector,
    projectionLimits:{maxBytes:4096,maxNodes:1000,maxDepth:30,maxFrames:100,maxWork:10000},
    maxRequestBytes:4096,maxHeaderBytes:4096,maxHeaders:16,
    ...(deferredRaw
      ? {rawCaptureBinder(callback){assert.equal(bindRaw,undefined);bindRaw=callback;}}
      : {persistRaw:persistence,cleanupRaw:persistence.cleanup}),
  });
  // Core schedules the original cursor transitions before waiting on SDK I/O.
  for (let step=0;step<3;step++) {
    assert.deepEqual(port.preflight.advance(),{_0:false,_1:undefined});
  }
  assert.equal(projectionSteps,2);
  const {_1: plan} = await wait(() => port.preflight.advance(), value => value._0);
  t.diagnostic('joined boundary: fixed SDK preflight prepared');
  assert.equal(serverState.requests, 0);
  assert.equal(physicalStarts, 0);
  if (deferredRaw) originalOperation.bindModelRawCapture(registration,persistence);
  await beforeStart(f);
  const call = plan.start(entry);
  t.diagnostic('joined boundary: fixed transport started');
  assert.equal(physicalStarts, 1);
  assert.equal(plan.start(entry), undefined);
  return {...f, port, call, plan, entry, retained, serverState, wait, originalOperation,
    counters: () => ({physicalStarts, observes})};
}

test('joined fixed SDK and original encrypted Store preserve exact raw bytes across Store reopen', async t => {
  let reopened;
  // Register before the parent fixture so this same reopened Owner confirms
  // close before the shared directory can be removed.
  t.after(async () => {
    if (reopened !== undefined) assert.equal(await reopened.close(), true);
  });
  const f = await joinedFixture(t);
  const observed = await f.wait(() => f.call.poll(), value => value.kind === 'saved');
  t.diagnostic('joined boundary: selected SDK decoded the same confirmed Raw');
  assert.strictEqual(observed.receipt,f.receipt);
  assert.deepEqual(Buffer.from(observed.bytes),Buffer.from(wire));
  assert.equal(observed.observation._0,'{"risk":"low"}');
  assert.deepEqual([observed.observation._2,observed.observation._3],[3n,2n]);
  assert.equal(f.state.writes, 1);
  assert.equal(f.state.commits, 1);
  assert.equal(f.retained.length, 1);
  await f.wait(() => f.port.preflight.cleanup(), Boolean);
  t.diagnostic('joined boundary: original SDK/raw cleanup finished');
  // SDK cleanup drops local aliases, not the parent's durable raw custody.
  assert.equal(f.retained[0].holding.status().committed, true);
  await f.store.close();
  t.diagnostic('joined boundary: original Store closed');
  reopened = await f.openStore();
  const saved = await reopened.confirmModelRawEvidence(f.binding);
  t.diagnostic('joined boundary: reopened Store raw bytes reconfirmed');
  assert.deepEqual(saved.bytes, Buffer.from(wire));
  assert.equal(f.serverState.requests, 1);
  assert.deepEqual(f.counters(), {physicalStarts: 1, observes: 1});
  await reopened.retirePhysicalHolding(f.binding.holdingCid);
});

test('joined actual raw reader close failure blocks SDK cleanup until the same FD closes', {timeout: 5000}, async t => {
  let original, prototype, read;
  let originalCleanup;
  let closeAttempts = 0, captures = 0;
  const failure = Object.assign(new Error('OriginalRawReaderClosePending'), {code: 'EIO'});
  const restore = () => {
    if (prototype !== undefined) prototype.read = read;
  };
  const f = await joinedFixture(t, {physicalFor: fixture => ({...fixture.physical,
    async confirmModelRawEvidence(...args) {
      try { return await fixture.store.confirmModelRawEvidence(...args); }
      catch (error) {
        originalCleanup ??= error.cleanupHandle;
        throw error;
      }
    },
  }), beforeStart: async fixture => {
    const {objects} = fixture;
    const [name] = await readdir(objects);
    const probe = await open(join(objects, name), 'r');
    prototype = Object.getPrototypeOf(probe);
    read = prototype.read;
    await probe.close();
    // Fault only the actual consumeObject FD. Verification/metadata readers
    // retain their own scope; no fake cleanup handle is supplied to the port.
    prototype.read = function(...args) {
      if (captures === 0 && new Error().stack.includes('at consumeObject ')) {
        captures++;
        original = this;
        const close = this.close;
        restore();
        this.close = function() {
          closeAttempts++;
          if (closeAttempts <= 2) return Promise.reject(failure);
          return Reflect.apply(close, this, []);
        };
      }
      return Reflect.apply(read, this, args);
    };
  }});
  t.after(async () => {
    restore();
    // Preserve test failure evidence without leaking this test's original FD.
    if (original?.fd >= 0) {
      closeAttempts = Math.max(closeAttempts, 2);
      await originalCleanup.retry();
    }
  });
  await f.wait(() => f.call.poll(), value => value.kind === 'unknown');
  t.diagnostic('joined failed original FD: terminal Unknown observed');
  restore();
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(captures, 1);
  assert.equal(closeAttempts, 1);
  assert.ok(original.fd >= 0);
  assert.equal(f.state.commits, 1);
  assert.equal(f.retained[0].holding.status().committed, false,
    'durable Store commit is not the failed holding confirmation');
  assert.equal(f.state.acknowledgements, 0);
  const stored = f.store.status().storedBytes;
  await assert.rejects(f.store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  assert.equal((await f.store.retirePhysicalHolding(f.binding.holdingCid)).deleted, false);
  assert.equal(f.port.preflight.cleanup(), false);
  await f.wait(() => closeAttempts, attempts => attempts >= 2);
  t.diagnostic('joined failed original FD: first cleanup retry failed');
  assert.ok(original.fd >= 0, 'failed retry retains the original FD');
  assert.equal(f.store.status().storedBytes, stored);
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(f.call.poll().kind, 'unknown');
  assert.deepEqual(f.counters(), {physicalStarts: 1, observes: 1});
  await f.wait(() => f.port.preflight.cleanup(), Boolean);
  t.diagnostic('joined failed original FD: original SDK cleanup completed');
  assert.equal(original.fd, -1);
  const completed = closeAttempts;
  assert.equal(f.port.preflight.cleanup(), true);
  assert.equal(closeAttempts, completed, 'settled cleanup does not close twice');
  assert.equal(f.serverState.requests, 1);
  assert.equal((await f.store.retirePhysicalHolding(f.binding.holdingCid)).deleted, true);
  assert.equal(f.store.status().storedBytes, f.originalObjectBytes);
});

test('joined commit reply loss reconfirms one durable cell with one stable Promise and no second fetch', async t => {
  const lostReply = new Error('Original raw commit reply lost');
  let replyLost = false;
  const f = await joinedFixture(t, {physicalFor: fixture => ({...fixture.physical,
    async commitPhysicalHolding(...args) {
      await fixture.physical.commitPhysicalHolding(...args);
      replyLost = true;
      throw lostReply;
    },
    async confirmModelRawEvidence(...args) {
      if (replyLost) { replyLost = false; throw new Error('Immediate raw confirmation unavailable'); }
      return fixture.store.confirmModelRawEvidence(...args);
    },
  })});
  await f.wait(() => f.call.poll(), value => value.kind === 'unknown');
  const failure = f.port.rawFailure();
  assert.equal(failure, lostReply);
  assert.equal(failure.rawCustodyRetained, true);
  assert.equal(failure.cleanupHandle, f.retained[0].holding);
  assert.equal(f.retained[0].holding.status().committed, false);
  const original = f.port.reconcileRaw(f.call);
  assert.equal(f.port.reconcileRaw(f.call), original);
  const saved = await original;
  assert.deepEqual(Buffer.from(saved.bytes),Buffer.from(wire));
  assert.strictEqual(saved.receipt,f.receipt);
  assert.equal(f.port.reconcileRaw(f.call), original);
  assert.strictEqual((await f.port.reconcileRaw(f.call)).receipt,saved.receipt);
  assert.strictEqual((await f.port.reconcileRaw(f.call)).bytes,saved.bytes);
  assert.equal(f.call.poll().kind, 'unknown');
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(f.state.writes, 1);
  assert.equal(f.state.commits, 1);
  assert.equal(f.retained.length, 1);
  assert.equal(f.retained[0].holding.status().committed, true);
  assert.deepEqual(f.counters(), {physicalStarts: 1, observes: 1});
  await f.wait(() => f.port.preflight.cleanup(), Boolean);
  assert.equal(f.serverState.requests, 1);
  await f.store.retirePhysicalHolding(f.binding.holdingCid);
});

test('joined raw cleanup retries the same failed writer without another SDK request', async t => {
  const f = await joinedFixture(t, {storeFault: {refuseCommit: true, releaseFailure: true}});
  await f.wait(() => f.call.poll(), value => value.kind === 'unknown');
  assert.equal(f.retained[0].holding.status().preparedPending, true);
  assert.equal(f.state.writes, 1);
  assert.equal(f.port.preflight.cleanup(), false);
  await f.wait(() => f.state.releases, value => value > 0);
  assert.equal(f.state.releases, 1);
  assert.equal(f.retained[0].holding.status().preparedPending, true);
  await f.wait(() => f.port.preflight.cleanup(), Boolean);
  assert.equal(f.retained[0].holding.status().abandoned, true);
  assert.equal(f.retained[0].holding.status().preparedPending, false);
  assert.equal(f.store.status().storedBytes, f.originalObjectBytes);
  assert.equal(f.state.acknowledgements, 0);
  assert.equal(f.state.writes, 1);
  assert.equal(f.state.commits, 1);
  assert.equal(f.serverState.requests, 1);
  assert.deepEqual(f.counters(), {physicalStarts: 1, observes: 1});
});

test('joined invalid UTF8 retains the exact confirmed Raw without exposing a decoded answer', async t => {
  let reopened;
  t.after(async () => {
    if (reopened !== undefined) assert.equal(await reopened.close(), true);
  });
  const bytes = Uint8Array.of(0x7b, 0xc3, 0x28, 0x7d);
  const f = await joinedFixture(t, {bytes});
  await f.wait(() => f.call.poll(), value => value.kind === 'unknown');
  assert.equal(f.state.structuredObservation,undefined);
  assert.equal(f.state.acknowledgements,1);
  assert.equal(f.state.decoded.length,0,'the superseded Chat envelope reader never runs');
  const saved = await f.store.confirmModelRawEvidence(f.binding);
  assert.deepEqual(saved.bytes, Buffer.from(bytes));
  assert.equal(f.state.writes, 1);
  assert.equal(f.state.commits, 1);
  const holding = await f.store.inspectPhysicalHolding(f.binding.holdingCid);
  assert.equal(holding.objects.length, 2);
  for (const object of holding.objects) {
    const ciphertext = await readFile(join(f.objects, object.cid.slice(7)));
    assert.equal(ciphertext.includes(Buffer.from(bytes)), false);
  }
  await f.wait(() => f.port.preflight.cleanup(), Boolean);
  assert.equal(await f.store.close(), true);
  reopened = await f.openStore();
  assert.deepEqual((await reopened.confirmModelRawEvidence(f.binding))?.bytes, Buffer.from(bytes));
  for (const changes of [
    {semanticCid: 'sha256:' + '2'.repeat(64)},
    {wire: '{"independent":"changed"}'},
    {contentCid: 'sha256:' + '3'.repeat(64)},
    {byteCount: bytes.byteLength - 1},
  ]) {
    await assert.rejects(reopened.confirmModelRawEvidence({...f.binding, ...changes}));
  }
  assert.deepEqual(await reopened.inspectPhysicalHolding(f.binding.holdingCid), holding);
  const restored = preparePrivatePublicationHolding(reopened,
    {name: 'model_raw_response', ...f.binding}, bytes);
  assert.deepEqual(await restored.commit(), holding);
  assert.equal(await restored.abort(), false);
  assert.equal(f.serverState.requests, 1);
  assert.deepEqual(f.counters(), {physicalStarts: 1, observes: 1});
  assert.equal((await reopened.retirePhysicalHolding(f.binding.holdingCid)).deleted, true);
});

test('combined Model Raw requires the exact set of available policy originals', async t => {
  const {store} = await rawCaptureStoreFixture(t);
  const authority = store.storeAuthorityCid;
  const originals = ['retention_contract', 'metadata_retention_policy', 'clock_contract', 'data_policy']
    .map(kind => {
      const wire = JSON.stringify({kind, text: 'e\u0301\r\n'});
      return {kind, wire, cid: 'sha256:' + createHash('sha256').update(wire).digest('hex')};
    });
  await assert.rejects(store.confirmModelRawCaptureOriginals(originals, authority),
    {code: 'PublicationContractMissing'});
  for (const {wire, cid} of originals) await store.putSemantic(wire, cid);
  assert.equal(await store.confirmModelRawCaptureOriginals(originals, authority), true);
  for (const selected of originals) {
    const changed = originals.map(original => original === selected
      ? {...original, wire: original.wire.replace('e\u0301', '\u00e9')} : original);
    await assert.rejects(store.confirmModelRawCaptureOriginals(changed, authority),
      {code: 'PublicationModelRawOriginalMismatch'});
  }
  for (const changed of [
    originals.slice(0, 3),
    [...originals, originals[0]],
    [...originals].reverse(),
    originals.map(original => ({...original, extra: true})),
  ]) {
    await assert.rejects(store.confirmModelRawCaptureOriginals(changed, authority),
      {code: 'InvalidPublicationModelRawOriginals'});
  }
  await assert.rejects(store.confirmModelRawCaptureOriginals(originals, 'sha256:' + '4'.repeat(64)),
    {code: 'InvalidPublicationModelRawOriginals'});
});

for (const action of ['retry', 'abort']) {
  test(`combined Model Raw ${action} keeps partial cleanup after finding the committed holding`, async t => {
    const f = await rawCaptureStoreFixture(t);
    const {store} = f;
    const binding = {name: 'model_raw_response', ...f.binding};
    const [descriptor, orphan] = await store.prepareModelRawEvidence(f.binding, f.bytes);
    await descriptor.prepared.release();
    assert.equal(descriptor.prepared.status().pending, false);
    assert.equal(store.status().storedBytes, f.originalObjectBytes + orphan.bytes);

    let releases = 0;
    let preparations = 0;
    const cleanupFailure = new Error('PartialRawCleanupUnavailable');
    const constructionFailure = Object.assign(new Error('PartialRawConstructionFailed'), {
      cleanupPending: true,
      cleanupHandle: {
        status: () => orphan.prepared.status(),
        async release() {
          if (++releases === 1) throw cleanupFailure;
          return orphan.prepared.release();
        },
      },
    });
    const owner = preparePrivatePublicationHolding({...store, async prepareModelRawEvidence() {
      preparations++;
      throw constructionFailure;
    }}, binding, f.bytes);
    await assert.rejects(owner.commit(), error => error === constructionFailure);
    assert.equal(owner.status().preparedPending, true);

    const committed = await preparePrivatePublicationHolding(store, binding, f.bytes).commit();
    const stored = store.status().storedBytes;
    await assert.rejects(owner[action](), error => error === cleanupFailure);
    assert.equal(owner.status().preparedPending, true);
    assert.equal(owner.status().committed, false);
    assert.equal(orphan.prepared.status().pending, true);
    assert.equal(store.status().storedBytes, stored);

    const result = await owner[action]();
    assert.deepEqual(result, action === 'abort' ? false : committed);
    assert.equal(owner.status().committed, true);
    assert.equal(owner.status().preparedPending, false);
    assert.equal(orphan.prepared.status().pending, false);
    assert.equal(preparations, 1);
    assert.equal(releases, 2);
    assert.equal(store.status().storedBytes, stored - orphan.bytes);
    assert.deepEqual(await store.inspectPhysicalHolding(f.binding.holdingCid), committed);
    assert.deepEqual((await store.confirmModelRawEvidence(f.binding))?.bytes, Buffer.from(f.bytes));
    assert.equal((await store.retirePhysicalHolding(f.binding.holdingCid)).deleted, true);
    assert.equal(store.status().storedBytes, f.originalObjectBytes);
  });
}

test('deferred original-operation binding joins admitted SDK preparation and actual Store without another send',async t=>{
  const f=await joinedFixture(t,{deferredRaw:true});
  const observed=await f.wait(()=>f.call.poll(),value=>value.kind==='saved');
  assert.strictEqual(observed.receipt,f.receipt);
  assert.deepEqual(Buffer.from(observed.bytes),Buffer.from(wire));
  assert.equal(observed.observation._0,'{"risk":"low"}');
  assert.equal(f.state.writes,1);assert.equal(f.state.acknowledgements,1);
  assert.equal(JSON.parse(f.serverState.requestBody).messages[1].content,'{"text":"Original é\\r\\n"}');
  await f.wait(()=>f.port.preflight.cleanup(),Boolean);
  assert.equal(f.retained[0].holding.status().committed,true);
  const saved=await f.store.confirmModelRawEvidence(f.binding);
  assert.deepEqual(saved.bytes,Buffer.from(wire));
  assert.equal(f.plan.start(f.entry),undefined);
  assert.equal(f.serverState.requests,1);
  await f.store.retirePhysicalHolding(f.binding.holdingCid);
});

test('deferred original-operation Store refusal keeps Unknown and the same holding until cleanup',async t=>{
  const f=await joinedFixture(t,{deferredRaw:true,storeFault:{refuseCommit:true}});
  await f.wait(()=>f.call.poll(),value=>value.kind==='unknown');
  const failure=f.port.rawFailure();
  assert.equal(failure.rawCustodyRetained,true);
  assert.equal(failure.cleanupHandle,f.retained[0].holding);
  assert.equal(f.state.acknowledgements,0);
  assert.equal(f.state.writes,1);assert.equal(f.state.commits,1);
  assert.equal(f.plan.start(f.entry),undefined);
  await f.wait(()=>f.port.preflight.cleanup(),Boolean);
  assert.equal(f.retained[0].holding.status().abandoned,true);
  assert.equal(f.retained[0].holding.status().preparedPending,false);
  assert.equal(f.serverState.requests,1);
});


test('selected SDK decodes the original Store-confirmed fetch response once', async t => {
  const bytes = Buffer.from(wire);
  const f = await rawCaptureStoreFixture(t, {bytes});
  const notification = createInferIoNotification();
  const io = claimInferIoNotification(notification);
  t.after(() => io.close());
  let requests = 0;
  const server = createServer((request, response) => {
    requests++;
    assert.equal(request.url, '/v1/chat/completions');
    request.resume();
    request.once('end', () => {
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(bytes);
    });
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  });

  const admission = Object.freeze({});
  const baseURL = 'http://127.0.0.1:' + server.address().port + '/v1';
  const route = {selector:'fixture-chat',modelId:'gpt-4.1-nano',apiMode:'chat_completions',
    endpoint:baseURL+'/chat/completions'};
  const options = {prompt:[{role:'system',content:input},
    {role:'user',content:[{type:'text',text:'{"text":"source"}'}]}],
    temperature:0,topP:1,maxOutputTokens:16,
    responseFormat:{type:'json',name:'actql_output',schema:{type:'object',properties:{risk:{type:'string'}},
      required:['risk'],additionalProperties:false}}};
  const preparation = prepareRegisteredSdkLanguageModel({
    moon:{clientProgramAdmittedStructuredSdkRouteMatches(...actual) {
      assert.deepEqual(actual,[admission,route.selector,route.modelId,route.apiMode,route.endpoint]);
      return true;
    }},admission,...route,sdkProvider,options,
    createLanguageModel: fetch => createOpenAI({baseURL,apiKey:'fixture-only-not-a-service-secret',fetch}).chat(route.modelId),
    verifyRequest:body=>verifyRequest(body,options,route,{openai:{}}),
    maxRequestBytes:4096,maxHeaderBytes:4096,maxHeaders:16,notify:io.notify,
  });
  t.after(async () => {
    for (let step = 0; step < 40; step++) {
      if (cleanupSdkPreparation(preparation)) return;
      await turn();
    }
    assert.fail('Same SDK/reader cleanup did not retire');
  });
  const wait = (read, kind) => until(read, actual => actual.kind === kind, io);
  await wait(() => pollSdkPreparation(preparation), 'ready');
  prepareSdkTransport(preparation, {responseMode: 'saved-sdk', responseLimits,
    fetch, observeAt: () => observedAt});
  startSdkTransport(preparation);
  await wait(() => pollSdkTransport(preparation), 'response');
  const original = sdkTransportRawObservation(preparation);
  assert.deepEqual(Buffer.from(original.body), bytes);
  assert.equal(pollSdkDecode(preparation).kind, 'pending');
  assert.equal(f.state.acknowledgements, 0);

  // Real encrypted Store bytes/durability. This test doubles the Common
  // receipt issuer; the Common caller tests cover nominal original ownership.
  const port = createModelRawCaptureStorePort(f.physical, f.moon, f.view, original.body);
  const saved = await port.persist();
  assert.equal(f.state.acknowledgements, 1);
  const substituted = Buffer.from(saved.bytes);
  substituted[0] = 0x20;
  assert.throws(() => confirmSavedSdkTransportResponse(preparation, {...original}, saved),
    {code: 'SdkSavedResponseBindingRefused'});
  assert.throws(() => confirmSavedSdkTransportResponse(preparation, original,
    {receipt: saved.receipt, bytes: substituted}), {code: 'SdkSavedResponseBindingRefused'});
  // An identity check alone would accept a copy of already mutated backing.
  const firstByte = original.body[0];
  try {
    original.body[0] = substituted[0];
    assert.throws(() => confirmSavedSdkTransportResponse(preparation, original,
      {receipt: saved.receipt, bytes: substituted}), {code: 'SdkSavedResponseBindingRefused'});
  } finally {
    original.body[0] = firstByte;
  }
  assert.equal(pollSdkDecode(preparation).kind, 'pending');

  confirmSavedSdkTransportResponse(preparation, original, saved);
  await wait(() => pollSdkDecode(preparation), 'ready');
  assert.throws(() => takeSdkDecodedResult(preparation), {code: 'SdkDecodedResultUnavailable'});
  assert.throws(() => takeSavedSdkDecodedResult(preparation, {...saved.receipt}, saved.bytes),
    {code: 'SdkSavedResponseBindingRefused'});
  assert.throws(() => takeSavedSdkDecodedResult(preparation, saved.receipt, Buffer.from(saved.bytes)),
    {code: 'SdkSavedResponseBindingRefused'});
  const decoded = takeSavedSdkDecodedResult(preparation, saved.receipt, saved.bytes);
  assert.equal(decoded.content.find(part => part.type === 'text')?.text, '{"risk":"low"}');
  assert.equal(decoded.usage.inputTokens.total, 3);
  assert.equal(decoded.usage.outputTokens.total, 2);
  assert.throws(() => takeSavedSdkDecodedResult(preparation, saved.receipt, saved.bytes),
    {code: 'SdkDecodedResultUnavailable'});
  assert.throws(() => confirmSavedSdkTransportResponse(preparation, original, saved),
    {code: 'SdkSavedResponseBindingRefused'});
  assert.equal(requests, 1);
  assert.equal(port.holding.status().committed, true);
});
