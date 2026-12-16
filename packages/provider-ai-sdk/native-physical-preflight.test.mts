import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {setImmediate as turn} from 'node:timers/promises';
import {createProjectedTypeSafeDecisionPreflight} from './_internal/typesafe-decision.mjs';
import type {sdkTransportRawObservation} from './_internal/intercepted-request.mjs';

type Input = Parameters<typeof createProjectedTypeSafeDecisionPreflight>[0];
type Raw = NonNullable<ReturnType<typeof sdkTransportRawObservation>>;
type Call = {poll(): {kind: string; view?: unknown}; cleanup(): boolean};
type Plan = {start(entry: unknown): Call | undefined};
type Preflight = {advance(): {_0: boolean; _1?: Plan}; cleanup(): boolean};

function startFixture(config: Omit<Input, 'moon'> & {moon: Partial<Input['moon']>}) {
  // This fixture supplies only the Common callbacks used in these tests.
  const owner = createProjectedTypeSafeDecisionPreflight(config as Input);
  return owner as typeof owner & {preflight: Preflight};
}

const wire = '{"answers":{"q0000000000":{"type":"noul","noul":0.25}},"opaque":"é\\r\\n"}';
const expected = {model: 'jev-latest', state: 'é\r\n',
  questions: {q0000000000: {type: 'noul', instructions: ''}}};
async function until<T>(read: () => T, accept: (value: T) => boolean) {
  for (let i = 0; i < 100; i++) { const value = read(); if (accept(value)) return value; await turn(); }
  assert.fail('Finite native SDK preflight did not settle');
}

// Actual pinned SDK preparation/transport with synthetic fetch. Common's
// view/profile/Plan/Entry/save are explicit doubles, not installed execution,
// native raw validation, complete funding or nominal response evidence.
function fixture(change: {signal?: AbortSignal} = {}) {
  const projected = {}, provider = {}, request = {}, probability = {}, profile = {}, installation = {}, entry = {};
  let retired = false, plans = 0, starts = 0, saves = 0, wakes = 0, cleanupAllowed = false;
  let raw: Raw | undefined;
  const response = Object.freeze({originalSavedView: true});
  const moon: Partial<Input['moon']> = {
    clientProgramOwnNodeModelRawResponse,
    clientProgramModelResponseProfileTransportMatches:()=>true,
    clientProgramNativeDecisionRequestMatches: (view, p, r) => !retired && view === projected && p === provider && r === request,
    clientProgramNativeDecisionRequestBinding: () => ({_0: 'task', _1: 'prompt', _2: 'schema', _3: 'native'}),
    clientProgramNativeDecisionRequestWires: () => ({_0: '"é\\r\\n"',
      _1: '{"q0000000000":{"type":"boolean","instructions":""}}'}),
    clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
    clientProgramModelAsyncNativeDecisionRequestPlan(r, view, p, bytes, tokens, cost, duration, selected, installed, prob, start) {
      assert.equal(r, request); assert.equal(view, projected); assert.equal(p, provider);
      assert.equal(prob, probability); assert.equal(selected, profile); assert.equal(installed, installation);
      assert.equal(bytes, BigInt(Buffer.byteLength(JSON.stringify(expected))));
      assert.deepEqual([tokens, cost, duration], [128n, 0n, 1000n]);
      plans++; return {$tag: 1, _0: {start}};
    },
    clientProgramModelPhysicalCallForRequest(actual, r, poll, cancel, cleanup) {
      assert.equal(actual, entry); assert.equal(r, request); return {poll, cancel, cleanup};
    },
    clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
    clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
    ...{clientProgramModelPhysicalSavedChat: () => assert.fail('Native raw must not use generation decoder')},
    clientProgramModelPhysicalSavedNativeDecision(view, original, admitted, prob) {
      assert.equal(view, response); assert.equal(original, projected);
      assert.equal(admitted, provider); assert.equal(prob, probability);
      return {$tag: 1, _0: {kind: 'saved', view}};
    },
  };
  const config = {moon, projected, admittedProvider: provider, request, probability,
    taskCid: 'task', promptCid: 'prompt', outputSchemaCid: 'schema', modelSelector: 'native',
    modelId: 'jev-latest', baseURL: 'https://fixture.invalid/v1', apiKey: 'fixture-only',
    maxRequestBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16, profile, installation,
    quantities: {tokens: 128n, costUnits: 0n, durationMs: 1000n},
    responseLimits: {maxBytes: 512, maxChunkBytes: 512, maxChunks: 4, maxHeaderBytes: 64, observedHeaders: ['content-type']},
    notify() { wakes++; }, observeAt: () => '2026-10-13T00:00:00.000Z',
    checked(value) {
      if (value !== null && typeof value === 'object' && '$tag' in value && value.$tag === 1) {
        return Reflect.get(value, '_0');
      }
      throw Error('OriginalNativePlanRefused');
    },
    async fetch(url, init) {
      starts++; assert.equal(url, 'https://fixture.invalid/v1/systemone');
      const body = init?.body;
      assert.ok(typeof body === 'string');
      assert.deepEqual(JSON.parse(body), expected);
      for (const key of ['temperature', 'top_p', 'max_tokens', 'seed', 'tools']) {
        assert.equal(Object.hasOwn(JSON.parse(body), key), false);
      }
      return new Response(wire, {headers: {'content-type': 'application/json'}});
    },
    persistRaw(_call, original) { saves++; raw = original; return Promise.resolve({response}); },
    cleanupRaw: () => cleanupAllowed,
    ...change,
  } satisfies Omit<Input, 'moon'> & {moon: Partial<Input['moon']>; probability: unknown};
  return {config, projected, provider, request, entry, response, moon,
    counters: () => ({plans, starts, saves, wakes}), raw: () => { assert.ok(raw); return raw; },
    retire: () => { retired = true; },
    release: async (port: ReturnType<typeof startFixture>) => { cleanupAllowed = true; await until(() => port.preflight.cleanup(), Boolean); }};
}

test('native SDK preflight uses dedicated original plan without generation defaults or invented observations', async t => {
  const f = fixture(); const port = startFixture(f.config);
  t.after(() => f.release(port));
  assert.equal(f.counters().wakes, 0, 'lazy construction starts no SDK invocation');
  const plan = (await until(() => port.preflight.advance(), value => value._0 === true))._1;
  assert.notEqual(plan, undefined); assert.equal(f.counters().starts, 0);
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  assert.equal(plan.start(f.entry), undefined);
  const observed = await until(() => call.poll(), value => value.kind === 'saved');
  assert.equal(observed.view, f.response);
  assert.deepEqual(Buffer.from(f.raw().body), Buffer.from(wire));
  assert.equal(f.raw().transportComplete, true);
  assert.equal(Object.hasOwn(f.raw(), 'input_tokens'), false);
  assert.equal(Object.hasOwn(f.raw(), 'provider_request_id'), false);
  assert.equal(call.cleanup(), false, 'same raw custody has not acknowledged cleanup');
  await f.release(port);
  assert.equal(f.moon.clientProgramNativeDecisionRequestMatches?.(f.projected, f.provider, f.request), true,
    'SDK preparation cannot retire the caller-owned projection view');
  assert.deepEqual({...f.counters(), wakes: 0}, {plans: 1, starts: 1, saves: 1, wakes: 0});
});

test('native SDK preflight rejects missing runtime and foreign originals before SDK allocation', () => {
  const controls: ((f: ReturnType<typeof fixture>) => void)[] = [f => { delete f.moon.clientProgramModelAsyncNativeDecisionRequestPlan; },
    f => { delete f.moon.clientProgramModelPhysicalSavedNativeDecision; },
    f => { f.config.projected = {}; }, f => { f.config.admittedProvider = {}; },
    f => { f.config.request = {}; }, f => { Reflect.set(f.config, 'probability', undefined); }, f => { f.retire(); }];
  for (const mutate of controls) {
    const f = fixture(); mutate(f);
    assert.throws(() => startFixture(f.config), /Unavailable/);
    assert.deepEqual(f.counters(), {plans: 0, starts: 0, saves: 0, wakes: 0});
  }
});

test('native late saved-binding refusal keeps original Unknown raw custody without another transport', async t => {
  const f = fixture(); let checks = 0;
  f.moon.clientProgramModelPhysicalSavedNativeDecision = () => {
    checks++; return {$tag: 0, _0: 'ForeignOriginalNativeResponse'};
  };
  const port = startFixture(f.config);
  t.after(() => f.release(port));
  const plan = (await until(() => port.preflight.advance(), value => value._0))._1;
  assert.ok(plan);
  const call = plan.start(f.entry);
  assert.ok(call);
  await until(() => call.poll(), value => value.kind === 'unknown');
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(checks, 1);
  assert.equal(plan.start(f.entry), undefined);
  assert.deepEqual(Buffer.from(f.raw().body), Buffer.from(wire));
  assert.equal(call.cleanup(), false);
  assert.deepEqual({...f.counters(), wakes: 0}, {plans: 1, starts: 1, saves: 1, wakes: 0});
});

test('native SDK preflight checks original membership again before lazy preparation', async t => {
  const f = fixture(); const port = startFixture(f.config);
  t.after(() => f.release(port)); f.retire();
  assert.deepEqual(port.preflight.advance(), {_0: true, _1: undefined});
  assert.deepEqual(f.counters(), {plans: 0, starts: 0, saves: 0, wakes: 0});
});

test('native Common plan refusal retains SDK cleanup and sends zero without generation fallback', async t => {
  const f = fixture(); f.moon.clientProgramModelAsyncNativeDecisionRequestPlan = () => ({$tag: 0, _0: 'ProfileMismatch'});
  const port = startFixture(f.config);
  t.after(() => f.release(port));
  assert.deepEqual(await until(() => port.preflight.advance(), value => value._0), {_0: true, _1: undefined});
  assert.equal(f.counters().starts, 0); assert.equal(f.counters().saves, 0);
});

test('native cancellation after preparation retains original entered Unknown and cannot resend', async t => {
  const controller = new AbortController(); const f = fixture({signal: controller.signal});
  const port = startFixture(f.config);
  t.after(() => f.release(port));
  const plan = (await until(() => port.preflight.advance(), value => value._0))._1;
  assert.ok(plan);
  controller.abort(); const call = plan.start(f.entry);
  assert.ok(call);
  assert.equal(call.poll().kind, 'unknown');
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.counters().starts, 0); assert.equal(f.counters().saves, 0);
});

test('direct native physical preflight cannot bypass the original response-profile ceilings',()=>{
  for(const accepted of ['missing',false,undefined]){
    const f=fixture();let checks=0;
    if(accepted==='missing')delete f.moon.clientProgramModelResponseProfileTransportMatches;
    else f.moon.clientProgramModelResponseProfileTransportMatches=(profile,...limits)=>{
      checks++;assert.equal(profile,f.config.profile);
      assert.deepEqual(limits,[4096,512,512,4,64]);return accepted;
    };
    assert.throws(()=>startFixture(f.config),
      accepted==='missing'?{message:'TypeSafeOriginalTransportLimitsUnavailable'}:
        {message:'TypeSafeOriginalTransportLimitsMismatch'});
    assert.equal(checks,accepted==='missing'?0:1);
    assert.deepEqual(f.counters(),{plans:0,starts:0,saves:0,wakes:0});
  }
});

test('native physical preflight retains the same snapshotted reader limits checked before SDK preparation',async t=>{
  const f=fixture(),seen: unknown[][]=[];
  f.moon.clientProgramModelResponseProfileTransportMatches=(profile,...limits)=>{
    seen.push([profile,...limits]);return true;
  };
  const port=startFixture(f.config);
  t.after(()=>f.release(port));
  f.config.responseLimits.maxBytes=1;
  f.config.responseLimits.maxChunkBytes=1;
  f.config.responseLimits.observedHeaders.push('x-late');
  const plan=(await until(()=>port.preflight.advance(),value=>value._0===true))._1;
  assert.notEqual(plan,undefined);
  assert.ok(plan);
  const call=plan.start(f.entry);
  assert.ok(call);
  const saved=await until(()=>call.poll(),value=>value.kind==='saved');
  assert.equal(saved.view,f.response);
  assert.deepEqual(Buffer.from(f.raw().body),Buffer.from(wire));
  assert.deepEqual(seen,[[f.config.profile,4096,512,512,4,64]]);
  assert.equal(f.counters().starts,1);
});
