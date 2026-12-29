import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {setImmediate as turn} from 'node:timers/promises';
import {createOpenAI} from '@ai-sdk/openai';
import {readReportedUsage, readReportedResponse, sdkProvider, verifyRequest} from './_internal/openai-chat.mjs';
import {prepareRegisteredSdkLanguageModel} from './_internal/intercepted-request.mjs';
import {createSdkStructuredModelPreflight} from './_internal/model-port.mjs';

type Input = Parameters<typeof createSdkStructuredModelPreflight>[0];
type Persist = NonNullable<Input['persistRaw']>;
type Raw = Parameters<Persist>[1];
type Saved = Awaited<ReturnType<Persist>>;
type Decode = NonNullable<Parameters<Input['moon']['clientProgramModelStructuredRequestPlan']>[9]>;
type SdkOptions = Parameters<typeof prepareRegisteredSdkLanguageModel>[0]['options'];
type FixtureReader = {read(): Promise<IteratorResult<Uint8Array>>; cancel(): Promise<void>; releaseLock(): void};
type FixtureResponse = {status: number; headers: Headers; body: {getReader(): FixtureReader}};
type Observation = {kind: string; value?: {originalRaw: Raw}};
type Call = {poll(): Observation; cleanup(): boolean; cancel(): void};
type Plan = {start(entry: unknown): Call | undefined};
type Options = {persistRaw?: Persist; response?: () => Response | FixtureResponse | Promise<Response | FixtureResponse>;
  rejectPlan?: boolean; rejectCall?: boolean; transportThrow?: boolean; cleanupRaw?: Input['cleanupRaw'];
  savedRefusal?: Error; signal?: AbortSignal};

const originalWire = '{"id":"actual-1","model":"reported-model",' +
  '"choices":[{"index":0,"message":{"role":"assistant",' +
  '"content":"{\\"answer\\":\\"é\\r\\n\\"}"},"finish_reason":"stop"}],' +
  '"usage":{"prompt_tokens":0,"completion_tokens":4}}';
const originalBytes = Buffer.from(originalWire);
const limits = {maxBytes: 4096, maxChunkBytes: 4096, maxChunks: 8,
  maxHeaderBytes: 128, observedHeaders: ['content-type']};

function fixture({persistRaw, response, rejectPlan = false, rejectCall = false,
  transportThrow = false, cleanupRaw = () => true, savedRefusal, signal}: Options = {}) {
  const request = Object.freeze({original: Symbol('request owner double')});
  const entry = Object.freeze({original: Symbol('consumed Entry double')});
  const admission = Object.freeze({original: Symbol('registered admission double')});
  const state = {calls: 0, saves: 0, plans: 0, wakes: 0, rawCleanups: 0, projected: 0, raw: undefined as Raw | undefined};
  const selector = 'selected-chat', modelId = 'gpt-4.1-nano', apiMode = 'chat_completions';
  const baseURL = 'https://fixture.invalid/v1', endpoint = baseURL + '/chat/completions';
  const options = {
    prompt: [{role: 'system', content: 'Original é\r\n'},
      {role: 'user', content: [{type: 'text', text: '{"arg":"one"}'}]}],
    maxOutputTokens: 16, temperature: 0, topP: 1,
    responseFormat: {type: 'json', name: 'actql_output', schema: {
      type: 'object', properties: {answer: {type: 'string'}},
      required: ['answer'], additionalProperties: false,
    }},
  } satisfies SdkOptions & Parameters<typeof verifyRequest>[1];
  const handle = prepareRegisteredSdkLanguageModel({
    moon: {clientProgramAdmittedStructuredSdkRouteMatches(...actual) {
      assert.deepEqual(actual, [admission, selector, modelId, apiMode, endpoint]);
      return true;
    }},
    admission, selector, modelId, apiMode, endpoint, sdkProvider, options,
    createLanguageModel: fetch => createOpenAI({baseURL, apiKey: 'credential-sentinel', fetch}).chat(modelId),
    verifyRequest: body => verifyRequest(body, options, {modelId, apiMode, endpoint}, {openai: {}}),
    maxRequestBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16, signal,
    notify() { state.wakes++; },
  });
  let decode: Decode | undefined;
  // Real pinned SDK/request/fixed transport and raw backing, Core owners and
  // persistence/receipt doubles. Not public admission or same-Ledger funding.
  const moon: Partial<Input['moon']> = {
    clientProgramOwnNodeModelRawResponse,
    clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
    clientProgramModelStructuredRequestPlan(selected, actual, bytes, tokens, cost,
      duration, profile, installation, start, decodeSaved) {
      assert.strictEqual(selected, admission);
      assert.equal(actual, request);
      decode = decodeSaved;
      assert.ok(bytes > 0n);
      assert.equal(tokens, 16n);
      assert.equal(cost, 0n);
      assert.equal(duration, 500n);
      state.plans++;
      if (rejectPlan) throw new Error('ProfileRefused');
      return {start};
    },
    clientProgramModelPhysicalCallForRequest(actual, original, poll, cancel, cleanup) {
      assert.equal(actual, entry);
      assert.equal(original, request);
      if (rejectCall) return undefined;
      return {poll, cancel, cleanup};
    },
    clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
    clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
    clientProgramModelPhysicalSavedStructured(call, receipt, bytes) {
      state.projected++;
      assert.deepEqual(bytes, new Uint8Array(originalBytes));
      if (savedRefusal !== undefined) throw savedRefusal;
      assert.ok(decode && bytes instanceof Uint8Array);
      const observation = decode(call, receipt, bytes) as Record<string, unknown>;
      assert.equal(observation._0, JSON.parse(originalWire).choices[0].message.content);
      assert.equal(observation._1, 'stop');
      assert.equal(observation._2, 0n);
      assert.equal(observation._3, 4n);
      assert.equal(observation._4, 'reported-model');
      assert.equal(observation._5, 'actual-1');
      return {kind: 'structured', value: receipt};
    },
  };
  const fixtureFetch = (url: RequestInfo | URL, init?: RequestInit) => {
    state.calls++;
    assert.equal(url, endpoint);
    assert.equal(init?.method, 'POST');
    assert.equal(init?.redirect, 'error');
    assert.ok(typeof init?.body === 'string');
    assert.equal(JSON.parse(init.body).messages[0].content, 'Original é\r\n');
    if (transportThrow) throw new Error('lost-response-secret');
    return response?.() ?? new Response(originalBytes, {headers: {'content-type': 'application/json'}});
  };
  // This fixture supplies selected Common ports and controlled reader doubles.
  const owner = createSdkStructuredModelPreflight({moon: moon as Input['moon'], request, preparation: handle,
    profile: {}, installation: {}, quantities: {tokens: 16n, costUnits: 0n,
      durationMs: 500n}, responseLimits: limits, checked: value => value,
    observeAt: () => '2026-10-12T00:00:00.000Z',
    cleanupRaw(call) { state.rawCleanups++; return cleanupRaw(call); },
    notify() { state.wakes++; }, fetch: fixtureFetch as unknown as Input['fetch'], async persistRaw(call, raw, structured) {
      state.saves++;
      assert.ok(call);
      assert.equal(structured, true);
      state.raw = raw;
      return persistRaw ? persistRaw(call, raw) : {
        receipt: {originalRaw: raw, nominal: Symbol('receipt double')}, bytes: raw.body,
      };
    }}, admission, readReportedUsage, readReportedResponse);
  const port = owner as typeof owner & {preflight: {advance(): {_0: boolean; _1?: Plan}; cleanup(): boolean}};
  return {port, entry, state};
}

async function until<T>(read: () => T, predicate: (value: T) => boolean) {
  for (let i = 0; i < 50; i++) {
    const value = read();
    if (predicate(value)) return value;
    await turn();
  }
  assert.fail('Finite private physical caller did not reach its observation');
}
const planOf = (f: ReturnType<typeof fixture>) => until(() => f.port.preflight.advance(), value => value._0);
const release = (f: ReturnType<typeof fixture>) => until(() => f.port.preflight.cleanup(), value => value);

test('abort-ignoring unresolved transport keeps original custody while local polling and cleanup return', async () => {
  const physical = new Promise<Response>(() => {});
  const f = fixture({response: () => physical});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  assert.equal(f.state.calls, 1);
  call.cancel();
  // This primitive never settles in this test. A local cancellation or a
  // responsive synchronous poll cannot become a physical-stop/retirement ACK.
  // The process-local original handle remains held; no public Run close or
  // memory/GC bound is inferred from this finite mechanism observation.
  for (let i = 0; i < 16; i++) {
    assert.deepEqual(call.poll(), {kind: 'pending'});
    assert.equal(f.port.preflight.cleanup(), false);
    assert.equal(plan.start(f.entry), undefined);
    await turn();
  }
  assert.equal(f.state.plans, 1);
  assert.equal(f.state.calls, 1);
  assert.equal(f.state.saves, 0);
  assert.equal(f.state.rawCleanups, 0);
  await assert.rejects(f.port.reconcileRaw(call),
    {message: 'OriginalRawReconciliationUnavailable'});
});

test('unresolved original raw save keeps its backing and one call without blocking local cleanup polling', async () => {
  let heldRaw: Raw | undefined;
  let heldCall: unknown;
  const f = fixture({persistRaw(call, raw) {
    heldCall = call;
    heldRaw = raw;
    return new Promise(() => {});
  }});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  // The existing Common caller polls the physical port to start raw saving;
  // observing the fixture variable alone must not replace that transition.
  const original = await until(() => { call.poll(); return heldRaw; }, value => value !== undefined);
  assert.ok(original);
  assert.strictEqual(heldCall, call);
  assert.deepEqual(original.body, new Uint8Array(originalBytes));
  const backing = original.body.buffer;
  call.cancel();
  for (let i = 0; i < 16; i++) {
    assert.deepEqual(call.poll(), {kind: 'pending'});
    assert.equal(f.port.preflight.cleanup(), false);
    assert.strictEqual(original.body.buffer, backing);
    assert.equal(plan.start(f.entry), undefined);
    await turn();
  }
  assert.equal(f.state.calls, 1);
  assert.equal(f.state.saves, 1);
  assert.equal(f.state.rawCleanups, 0);
  await assert.rejects(f.port.reconcileRaw(call),
    {message: 'OriginalRawReconciliationUnavailable'});
  // A complete physical body awaiting save is not a nominal persisted
  // response, Model success, released backing or an automatic retry license.
});

test('unresolved read and cancel preserve incomplete raw view and original reader after abort', async () => {
  let reads = 0;
  let cancellations = 0;
  let releases = 0;
  const f = fixture({response: () => ({status: 200,
    headers: new Headers({'content-type': 'application/json'}),
    body: {getReader: () => ({
      read() {
        reads++;
        return reads === 1
          ? Promise.resolve({done: false, value: new Uint8Array([123])})
          : new Promise<IteratorResult<Uint8Array>>(() => {});
      },
      cancel() { cancellations++; return new Promise<void>(() => {}); },
      releaseLock() { releases++; },
    })}})});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => reads, value => value === 2);
  call.cancel();
  await until(() => call.poll(), value => value.kind === 'unknown');
  const raw = f.state.raw;
  assert.ok(raw);
  assert.equal(f.state.projected, 0);
  const backing = raw.body.buffer;
  assert.equal(raw.issue, 'InferResponseReadCancelled');
  assert.equal(raw.transportComplete, false);
  assert.equal(raw.observedBytes, 1);
  assert.deepEqual(raw.body, new Uint8Array([123]));
  const retirement = raw.retryReaderRetirement();
  for (let i = 0; i < 16; i++) {
    assert.equal(call.poll().kind, 'unknown');
    assert.strictEqual(f.state.raw, raw);
    assert.equal(f.port.preflight.cleanup(), false);
    assert.strictEqual(raw.retryReaderRetirement(), retirement);
    assert.strictEqual(raw.body.buffer, backing);
    assert.equal(plan.start(f.entry), undefined);
    await turn();
  }
  assert.equal(f.state.calls, 1);
  assert.equal(f.state.saves, 1);
  assert.equal(reads, 2);
  assert.equal(cancellations, 1);
  assert.equal(releases, 0);
});

test('real SDK preflight retains one plan and starts only its original consumed call', async () => {
  const f = fixture();
  const {_1: plan} = await planOf(f);
  assert.equal(f.port.preflight.advance()._1, plan);
  assert.equal(f.state.plans, 1);
  assert.equal(f.state.calls, 0);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  assert.equal(f.state.calls, 1);
  assert.equal(plan.start(f.entry), undefined);
  const observed = await until(() => call.poll(), value => value.kind === 'structured');
  assert.ok(observed.value);
  assert.deepEqual(observed.value.originalRaw.body, new Uint8Array(originalBytes));
  assert.equal(observed.value.originalRaw.transportComplete, true);
  assert.equal(observed.value.originalRaw.observedAt, '2026-10-12T00:00:00.000Z');
  assert.equal(f.state.saves, 1);
  assert.equal(call.poll().value, observed.value);
  await release(f);
  assert.equal(f.state.rawCleanups, 1);
  assert.equal(f.state.calls, 1);
});

test('rejected plan or foreign call cannot enter physical fetch', async () => {
  for (const options of [{rejectPlan: true}, {rejectCall: true}]) {
    const f = fixture(options);
    const {_1: plan} = await planOf(f);
    assert.equal(plan?.start(f.entry), undefined);
    assert.equal(f.state.calls, 0);
    assert.equal(f.state.plans, 1);
    await release(f);
  }
});

test('late saved binding refusal retains the original raw custody without another transport', async t => {
  const savedRefusal = new Error('ForeignOriginalSavedResponse');
  let cleanupAllowed = false;
  const f = fixture({savedRefusal, cleanupRaw: () => cleanupAllowed});
  t.after(async () => { cleanupAllowed = true; await release(f); });
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(f.port.rawFailure(), savedRefusal);
  assert.deepEqual(f.state.raw?.body, new Uint8Array(originalBytes));
  assert.equal(call.cleanup(), false);
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.projected, 1);
  assert.equal(f.state.saves, 1);
  assert.equal(f.state.calls, 1);
});

test('cancellation after preparation returns the entered call as unknown without starting transport', async t => {
  const abort = new AbortController();
  const f = fixture({signal: abort.signal});
  t.after(() => release(f));
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  abort.abort();
  const call = plan.start(f.entry);
  assert.ok(call);
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.calls, 0);
  assert.equal(f.state.saves, 0);
});

test('save await keeps cleanup pending and a saved original response is transferred once', async () => {
  let finish!: (value: Saved) => void;
  const saved = new Promise<Saved>(resolve => { finish = resolve; });
  const f = fixture({persistRaw: () => saved});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), () => f.state.saves === 1);
  assert.equal(f.port.preflight.cleanup(), false);
  const response = {nominal: Symbol('saved original response double')};
  assert.ok(f.state.raw);
  finish({receipt: response, bytes: f.state.raw.body});
  assert.equal((await until(() => call.poll(), value => value.kind === 'structured')).value,
    response);
  assert.equal(f.state.saves, 1);
  await release(f);
});

test('raw persistence failure preserves the original cleanup responsibility without resend', async () => {
  const failure = Object.assign(new Error('Store ACK unknown'), {rawCustodyRetained: true});
  const f = fixture({persistRaw: () => { throw failure; }, cleanupRaw: () => false});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.calls, 1);
  assert.equal(f.state.saves, 1);
  // The original Core/Store parent retains this pending owner; no claim of
  // cleanup completion or public Run release is made by this private fixture.
});

test('same original raw cleanup completion retires the SDK without adopting an unknown response', async () => {
  const failure = Object.assign(new Error('original raw save failed'),
    {cleanupHandle: Object.freeze({original: Symbol('holding double')})});
  let rawReleased = false;
  let seenCall: unknown;
  const f = fixture({persistRaw: call => { seenCall = call; throw failure; },
    cleanupRaw(call) {
      assert.equal(call, seenCall);
      return rawReleased;
    }});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(f.port.rawFailure(), failure);
  rawReleased = true;
  await release(f);
  assert.equal(f.port.preflight.cleanup(), true);
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.calls, 1);
  assert.equal(f.state.saves, 1);
});

test('saved raw cleanup remains pending until the original successful save port retires', async () => {
  let savedCall: unknown;
  let released = false;
  let cleanupCalls = 0;
  const f = fixture({persistRaw: (call, raw) => {
    savedCall = call;
    return {receipt: {nominal: Symbol('saved original response double')}, bytes: raw.body};
  }, cleanupRaw(call) {
    assert.equal(call, savedCall);
    cleanupCalls++;
    if (cleanupCalls === 1) throw new Error('OriginalRawCleanupUnavailable');
    return released;
  }});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'structured');
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(cleanupCalls, 2);
  released = true;
  await release(f);
  assert.equal(cleanupCalls, 3);
  assert.equal(f.port.preflight.cleanup(), true);
  assert.equal(cleanupCalls, 3);
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.saves, 1);
  assert.equal(f.state.calls, 1);
});

test('lost response has no invented raw body, no saved response and no second request', async () => {
  const f = fixture({transportThrow: true});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.equal(f.state.saves, 0);
  await assert.rejects(f.port.reconcileRaw(call),
    {message: 'OriginalRawReconciliationUnavailable'});
  assert.equal(plan.start(f.entry), undefined);
  await release(f);
  assert.equal(f.state.rawCleanups, 0);
  assert.equal(f.state.calls, 1);
});

test('explicit raw reconciliation reuses the original call without rewriting Unknown or retrying transport', async () => {
  const failure = new Error('Original ACK response lost');
  let originalCall: unknown;
  let originalRaw: Raw | undefined;
  let finish!: (value: Saved) => void;
  const receipt = {nominal: Symbol('reconfirmed original raw double')};
  const f = fixture({persistRaw(call, raw) {
    if (originalCall === undefined) {
      originalCall = call;
      originalRaw = raw;
      throw failure;
    }
    assert.equal(call, originalCall);
    assert.equal(raw, originalRaw);
    return new Promise(resolve => { finish = resolve; });
  }});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  await assert.rejects(f.port.reconcileRaw({}),
    {message: 'OriginalRawReconciliationUnavailable'});
  const first = f.port.reconcileRaw(call);
  assert.equal(f.port.reconcileRaw(call), first);
  await until(() => finish, value => typeof value === 'function');
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(call.poll().kind, 'unknown');
  assert.ok(originalRaw);
  const saved = {receipt, bytes: originalRaw.body};
  finish(saved);
  assert.equal(await first, saved);
  assert.equal(f.port.reconcileRaw(call), first);
  assert.strictEqual((await f.port.reconcileRaw(call)).receipt, receipt);
  assert.strictEqual((await f.port.reconcileRaw(call)).bytes, originalRaw.body);
  assert.equal(f.state.projected, 0);
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.calls, 1);
  assert.equal(f.state.saves, 2);
  await release(f);
  await assert.rejects(f.port.reconcileRaw(call),
    {message: 'OriginalRawReconciliationUnavailable'});
});

test('registered SDK save rejection without a reason becomes Unknown and can be reconciled without resending', async () => {
  const receipt = {nominal: Symbol('reconfirmed original raw double')};
  let originalCall: unknown;
  let originalRaw: Raw | undefined;
  const f = fixture({persistRaw(call, raw) {
    if (originalCall === undefined) {
      originalCall = call;
      originalRaw = raw;
      return Promise.reject();
    }
    assert.strictEqual(call, originalCall);
    assert.strictEqual(raw, originalRaw);
    return Promise.resolve({receipt, bytes: raw.body});
  }});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.equal(f.port.rawFailure(), undefined);
  assert.equal(f.state.saves, 1);
  const reconciliation = f.port.reconcileRaw(call);
  assert.strictEqual(f.port.reconcileRaw(call), reconciliation);
  assert.strictEqual((await reconciliation).receipt, receipt);
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.state.saves, 2);
  assert.equal(f.state.calls, 1);
  await release(f);
});

test('failed explicit raw reconciliation retains Unknown and cleanup responsibility without automatic retry', async () => {
  const first = new Error('Original save unknown');
  const next = new Error('Same original receipt unavailable');
  const f = fixture({persistRaw() { throw f.state.saves === 1 ? first : next; },
    cleanupRaw: () => false});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  const reconfirmation = f.port.reconcileRaw(call);
  await assert.rejects(reconfirmation, error => error === next);
  assert.equal(f.port.reconcileRaw(call), reconfirmation);
  await assert.rejects(f.port.reconcileRaw(call), error => error === next);
  for (let i = 0; i < 5; i++) assert.equal(call.poll().kind, 'unknown');
  assert.equal(f.port.rawFailure(), first);
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(f.state.saves, 2);
  assert.equal(f.state.calls, 1);
});

test('cancel during original reconfirmation preserves its single view and pending cleanup', async () => {
  const failure = new Error('Original save unknown');
  let finish!: (value: Saved) => void;
  let released = false;
  const receipt = {nominal: Symbol('original stopped raw observation')};
  const f = fixture({persistRaw() {
    if (f.state.saves === 1) throw failure;
    return new Promise(resolve => { finish = resolve; });
  }, cleanupRaw: () => released});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  const original = f.port.reconcileRaw(call);
  await until(() => finish, value => typeof value === 'function');
  call.cancel();
  assert.equal(f.port.preflight.cleanup(), false);
  assert.ok(f.state.raw);
  const saved = {receipt, bytes: f.state.raw.body};
  finish(saved);
  assert.equal(await original, saved);
  assert.equal(f.port.reconcileRaw(call), original);
  assert.equal(f.port.rawFailure(), failure);
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(f.port.preflight.cleanup(), false);
  assert.equal(f.state.saves, 2);
  assert.equal(f.state.calls, 1);
  released = true;
  await release(f);
  assert.equal(f.port.preflight.cleanup(), true);
  assert.equal(f.state.calls, 1);
});

test('incomplete transport preserves exact observed prefix for raw persistence, not success', async () => {
  const prefix = Uint8Array.of(0x7b, 0xc3);
  let reads = 0;
  const f = fixture({response: () => ({status: 503, headers: new Headers(), body: {
    getReader() { return {async read() {
      if (reads++ === 0) return {done: false, value: prefix};
      throw new Error('physical lost body');
    }, async cancel() {}, releaseLock() {}}; },
  }})});
  const {_1: plan} = await planOf(f);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.ok(f.state.raw);
  assert.deepEqual(f.state.raw.body, prefix);
  assert.equal(f.state.raw.status, 503);
  assert.equal(f.state.raw.transportComplete, false);
  assert.equal(f.state.projected, 0);
  assert.equal(f.state.saves, 1);
  await release(f);
  assert.equal(f.state.calls, 1);
});

test('SDK keeps the acquired reader until cancellation after a throwing chunk accessor', async () => {
  let acknowledge!: () => void;
  const pending = new Promise<void>(resolve => { acknowledge = resolve; });
  let cancels = 0;
  const stream = new ReadableStream<Uint8Array>({
    start(controller) { controller.enqueue(Uint8Array.of(123)); controller.enqueue(Uint8Array.of(125)); },
    cancel() { cancels++; return pending; },
  });
  const reader = stream.getReader();
  let first = true;
  const f = fixture({response: () => ({status: 200, headers: new Headers(),
    body: {getReader: () => ({
      async read() {
        const result = await reader.read();
        if (first) { first = false; return result; }
        return {done: false as const, get value(): never { throw Error('ChunkUnavailable'); }};
      },
      cancel: () => reader.cancel(), releaseLock: () => reader.releaseLock(),
    })}})});
  const plan = (await planOf(f))._1!;
  const call = plan.start(f.entry)!;
  try {
    await until(() => call.poll(), value => value.kind === 'unknown');
    assert.equal(cancels, 1);
    assert.equal(stream.locked, true);
    assert.equal(f.port.preflight.cleanup(), false);
    assert.equal(f.state.raw?.transportComplete, false);
    assert.equal(f.state.raw?.issue, 'InferResponseReadFailed');
    assert.deepEqual(f.state.raw?.body, Uint8Array.of(123));
    assert.equal(f.state.projected, 0);
    assert.equal(plan.start(f.entry), undefined);
  } finally {
    acknowledge();
  }
  await release(f);
  assert.equal(stream.locked, false);
  assert.deepEqual([cancels, f.state.calls, f.state.saves], [1, 1, 1]);
  const cleanups = f.state.rawCleanups;
  assert.ok(cleanups > 0);
  assert.equal(f.port.preflight.cleanup(), true);
  assert.equal(f.state.rawCleanups, cleanups);
});
