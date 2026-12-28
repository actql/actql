import {clientProgramOwnNodeModelRawResponse} from '../../scripts/fixtures/node-model-raw-response-port.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {setImmediate as turn} from 'node:timers/promises';
import {createInstalledHttpChatRegistration} from './index.mjs';
import {modelIoWakeup} from '../../scripts/fixtures/model-io-wakeup.fixture.mjs';
import {providerBindingOriginals} from '../../scripts/fixtures/model-provider-binding-fixture.mjs';

import type {createHttpChatPreflight} from './_internal/model-port.mjs';

type Registration = ReturnType<typeof createInstalledHttpChatRegistration>;
type Runtime = Parameters<Registration>[0] & {
  clientProgramInstallAsyncModelProvider(providerId: string): unknown;
};
type Inputs = Parameters<typeof createHttpChatPreflight>[0];
type Persist = NonNullable<Inputs['persistRaw']>;
type Raw = Parameters<Persist>[1];
type Bind = Parameters<NonNullable<Inputs['rawCaptureBinder']>>[0];
type Poll = {kind: 'pending' | 'unknown'} | {kind: 'saved'; response: {raw: Raw}};
type FixturePreflight = {advance(): {_1: {start(entry: unknown): {poll(): Poll} | undefined}}; cleanup(): boolean};
type Configuration = ReturnType<typeof configuration>;
type Declaration = Readonly<{
  providerId: string;
  entryPersistence: string;
  rawCaptureSelection: Configuration['rawCaptureSelection'];
  originalReadInstallation?: Configuration['originalReadInstallation'];
  validatePrompt(task: unknown, selector: unknown, payload: unknown): boolean;
  physicalPreflight(...args: unknown[]): unknown;
}>;

function declarationFor(register: Registration, moon: Runtime, providerId: string): Declaration {
  const declarations = register(moon);
  assert.deepEqual(declarations.map(declaration => declaration.providerId), [providerId]);
  assert.equal(typeof declarations[0].physicalPreflight, 'function');
  return declarations[0] as Declaration;
}

const cid = (x: string) => `sha256:${x.repeat(64)}`;
function configuration() {
  // Explicit original-selection/installation doubles, not adopted numerical
  // values or a grant. Common checks these originals in an actual Run.
  const profile = {} as object | null | undefined;
  const installation = Object.freeze({sdk: undefined as unknown,
    endpoint: 'https://fixture.invalid/chat', http_method: 'POST',
    streaming: false, completion_basis: 'generation_finish'});
  const rawCaptureSelection = Object.freeze({profile, installation, probability: undefined,
    retention: {}, metadata: {}, clock: {}, data: {}, selectedAt: 'selected',
    availableUntil: 'available', deleteBy: 'delete', extensionCeilingAt: 'ceiling',
    metadataDeleteBy: 'metadata', selectionAvailable: () => true});
  const nodeInstallation = Object.freeze({installation, probability: undefined,
    runtimeArtifactCid: cid('a'), layoutArtifactCid: cid('b'), layout: Object.freeze({
      response_profile: profile, runtime_artifact_cid: cid('a'), layout_artifact_cid: cid('b'),
      program_definition_cid: cid('c'), parameter_values_cid: cid('d'), barrier_cid: cid('e'),
      prepared_rows: 1n, retained_bytes: 7000n, execution_bytes: 3000n})});
  return {providerId: 'models/http-fixture', modelSelector: 'http-fixture', modelId: 'fixture',
    endpoint: installation.endpoint, headers: [['authorization', 'Bearer fixture-only']],
    taskCid: cid('1'), promptCid: cid('2'), outputSchemaCid: cid('3'),
    promptPayloadWire: '{"instructions":"é\\r\\n"}', rawCaptureSelection,
    originalReadInstallation: Object.freeze({nodeInstallation,
      bootstrap: Object.freeze({bootstrapRetainedBytes: 20n, bootstrapExecutionBytes: 10n,
        maxReservations: 8, maxHoldings: 8, maxDelegations: 8}),
      modelRetainedBytes: 100n, modelExecutionBytes: 10n}),
    bindingOriginals: Object.freeze(Object.fromEntries(Object.entries(
      providerBindingOriginals('models/http-fixture')).map(([name, value]) => [name, Object.freeze(value)]))),
    quantityCapacity: Object.freeze({limits: Object.freeze({tokens: 16n, costUnits: 0n, durationMs: 500n}),
      perAttempt: Object.freeze({tokens: 16n, costUnits: 0n, durationMs: 500n})}),
    projectionLimits: {maxBytes: 4096, maxDepth: 16, maxFrames: 32, maxNodes: 256, maxWork: 4096},
    requestLimits: {maxBytes: 4096, maxHeaderBytes: 128, maxHeaders: 4},
    responseLimits: {maxBytes: 512, maxChunkBytes: 512, maxChunks: 2, maxHeaderBytes: 64,
      observedHeaders: ['content-type']},
    fetch: (() => assert.fail('No uninstalled send')) as NonNullable<Inputs['fetch']>, observeAt: () => '2026-10-14T00:00:00Z',
    observeEgress: () => ({}),
  };
}
function runtime(config: Configuration) {
  const counts = {installs: 0, projections: 0, sends: 0};
  const request = {}, provider = {}, entry = {};
  const originalHeaders = config.headers.map(pair => [...pair]);
  const body = '{"model":"fixture","n":1,"stream":false,"messages":[{"role":"user","content":"é\\r\\n"}]}';
  const moon: Partial<Runtime> = {
    clientProgramModelResponseProfileTransportMatches(profile, ...limits) {
      assert.strictEqual(profile, config.rawCaptureSelection.profile);
      assert.deepEqual(limits, [4096, 512, 512, 2, 64]);
      return true;
    },
    clientProgramInstallAsyncModelProvider(id) { assert.equal(id, config.providerId); counts.installs++; return {}; },
    clientProgramProjectHTTPChatRequest(p, r, model, ...limits) {
      assert.equal(p, provider); assert.equal(r, request); assert.equal(model, 'fixture');
      assert.deepEqual(limits, [4096, 256, 16, 32, 4096, config.rawCaptureSelection.profile]); counts.projections++;
      return {$tag: 1, _0: {_0: body, _1: cid('1'), _2: cid('2'), _3: cid('3'), _4: 'http-fixture'}};
    },
    clientProgramOwnNodeModelRawResponse,
    clientProgramModelRequestPreflight: (advance, cleanup) => ({advance, cleanup}),
    clientProgramModelAsyncPhysicalRequestPlan(r, bytes, tokens, cost, duration, profile, installation, start) {
      assert.equal(r, request); assert.equal(bytes, BigInt(Buffer.byteLength(body)));
      assert.deepEqual([tokens, cost, duration], [16n, 0n, 500n]);
      assert.equal(profile, config.rawCaptureSelection.profile);
      assert.equal(installation, config.rawCaptureSelection.installation);
      return {$tag: 1, _0: {start}};
    },
    clientProgramModelPhysicalCallForRequest(e, r, poll, cancel, cleanup) {
      assert.equal(e, entry); assert.equal(r, request); return {poll, cancel, cleanup};
    },
    clientProgramModelPhysicalPending: () => ({kind: 'pending'}),
    clientProgramModelPhysicalUnknown: () => ({kind: 'unknown'}),
    clientProgramModelPhysicalSavedChat: response => ({kind: 'saved', response}),
  };
  config.fetch = (url, init) => {
    counts.sends++; assert.equal(url, 'https://fixture.invalid/chat');
    assert.equal((init as RequestInit).body, body); assert.equal((init as RequestInit).redirect, 'error');
    assert.deepEqual((init as RequestInit).headers, originalHeaders);
    return new Response('{}', {headers: {'content-type': 'application/json'}});
  };
  return {moon: moon as Runtime, counts, request, provider, entry};
}
async function until<Value>(read: () => Value, accept: (value: Value) => unknown): Promise<Value> {
  for (let i = 0; i < 40; i++) { const value = read(); if (accept(value)) return value; await turn(); }
  assert.fail('Finite independent installed HTTP observation unavailable');
}

test('SDK-free facade declares one async provider without installation or I/O', () => {
  const config = configuration(), f = runtime(config);
  const register = createInstalledHttpChatRegistration(config);
  const declaration = declarationFor(register, f.moon, config.providerId);
  assert.equal(Object.hasOwn(declaration, 'invoke'), false);
  assert.equal(declaration.entryPersistence, 'async');
  assert.equal(declaration.rawCaptureSelection, config.rawCaptureSelection);
  assert.equal(declaration.rawCaptureSelection.installation.sdk, undefined);
  assert.equal(declaration.validatePrompt(cid('1'), 'http-fixture', config.promptPayloadWire), true);
  assert.equal(declaration.validatePrompt(cid('1'), 'http-fixture', config.promptPayloadWire + ' '), false);
  assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
});

test('installed HTTP preflight keeps original endpoint headers selectors and raw binder across mutation', async t => {
  const config = configuration();
  config.requestLimits = {...config.requestLimits, maxHeaders: 64, maxHeaderBytes: 4096};
  config.headers.push(...Array.from({length: 63}, (_, index) => [`x-fixture-${index}`, 'value']));
  const f = runtime(config);
  const register = createInstalledHttpChatRegistration(config);
  config.endpoint = 'https://other.invalid/chat'; config.headers[0][1] = 'replacement';
  config.modelId = 'replacement'; config.requestLimits.maxBytes = 1; config.requestLimits.maxHeaders = 1;
  config.projectionLimits.maxWork = 0;
  const installed = declarationFor(register, f.moon, config.providerId);
  let bind!: Bind;
  const preflight = installed.physicalPreflight(f.request, modelIoWakeup(),
    (callback: Bind) => { bind = callback; }, f.provider) as FixturePreflight;
  t.after(() => until(() => preflight.cleanup(), x => x));
  const plan = preflight.advance()._1;
  assert.equal(f.counts.sends, 0);
  let raw: Raw | undefined;
  const persistence = async (call: unknown, originalRaw: Raw) => { raw = originalRaw; return {response: {call, raw}}; };
  persistence.cleanup = () => true;
  bind({}, persistence);
  const call = plan.start(f.entry)!;
  const saved = await until(() => call.poll(), x => x.kind === 'saved');
  assert.equal((saved as Extract<Poll,{kind:'saved'}>).response.raw, raw);
  assert.equal(raw!.transportComplete, true);
  assert.equal(plan.start(f.entry), undefined);
  assert.equal(f.counts.sends, 1);
  assert.equal(f.counts.projections, 1);
});

test('public opaque registration refuses prepared transport and credential fields before sending', () => {
  const config = configuration(), f = runtime(config);
  for (const extra of [{originalReadRecipe: config.originalReadInstallation}, {needsCredential: true},
    {prepareTransport: () => assert.fail('No physical preparation')}]) {
    assert.throws(() => createInstalledHttpChatRegistration({...config, ...extra}),
      {message: 'InvalidInstalledHTTPChatConfiguration'});
  }
  assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
});

test('missing originals foreign profile or an external SDK refuse before provider installation', () => {
  for (const change of [(config: Configuration) => { config.originalReadInstallation = undefined as unknown as Configuration['originalReadInstallation']; },
    (config: Configuration) => { config.rawCaptureSelection = undefined as unknown as Configuration['rawCaptureSelection']; },
    ...[undefined, null].map(profile => (config: Configuration) => {
      config.rawCaptureSelection = Object.freeze({...config.rawCaptureSelection, profile});
      const original = config.originalReadInstallation;
      config.originalReadInstallation = Object.freeze({...original,
        nodeInstallation: Object.freeze({...original.nodeInstallation,
          layout: Object.freeze({...original.nodeInstallation.layout, response_profile: profile})})});
    }),
    (config: Configuration) => { config.rawCaptureSelection = Object.freeze({...config.rawCaptureSelection, profile: {}}); },
    (config: Configuration) => { config.rawCaptureSelection = Object.freeze({...config.rawCaptureSelection,
      installation: Object.freeze({...config.rawCaptureSelection.installation, sdk: {package_name: 'foreign'}})}); }]) {
    const config = configuration(), f = runtime(config); change(config);
    assert.throws(() => createInstalledHttpChatRegistration(config), /HTTPChatOriginalInstallation/u);
    assert.equal(f.counts.installs, 0); assert.equal(f.counts.projections, 0); assert.equal(f.counts.sends, 0);
  }
});

test('HTTP facade admits only SDK-free nonstreaming generation completion at registration', () => {
  for (const [streaming, completion_basis, sdk, admitted] of [
    [false, 'generation_finish', undefined, true],
    [false, 'generation_finish', null, true],
    [true, 'generation_finish', null, false],
    [0, 'generation_finish', null, false],
    [undefined, 'generation_finish', null, false],
    [false, 'stream_end', null, false],
    [false, new String('generation_finish'), null, false],
    [false, 'generation_finish', false, false],
  ] as const) {
    const original = configuration();
    const config = {...original, rawCaptureSelection: Object.freeze({...original.rawCaptureSelection,
      installation: Object.freeze({...original.rawCaptureSelection.installation, streaming, completion_basis, sdk})})};
    if (admitted) assert.equal(typeof createInstalledHttpChatRegistration(config), 'function');
    else assert.throws(() => createInstalledHttpChatRegistration(config), {message: 'HTTPChatOriginalInstallationMismatch'});
  }
  for (const [first, second, admitted] of [
    [{package_name: 'foreign'}, null, false],
    [null, {package_name: 'foreign'}, true],
  ] as const) {
    const original = configuration();
    let sdkReads = 0;
    const config = {...original, rawCaptureSelection: Object.freeze({...original.rawCaptureSelection,
      installation: Object.freeze({...original.rawCaptureSelection.installation,
        get sdk() { return ++sdkReads === 1 ? first : second; },
      }),
    })};
    if (admitted) assert.equal(typeof createInstalledHttpChatRegistration(config), 'function');
    else assert.throws(() => createInstalledHttpChatRegistration(config), {message: 'HTTPChatOriginalInstallationMismatch'});
    assert.equal(sdkReads, 1);
  }
});

test('HTTP facade refuses mismatched admitted transport bounds before provider or projection', () => {
  for (const outcome of [false, undefined]) {
    const config = configuration(), f = runtime(config);
    let matches = 0;
    f.moon.clientProgramModelResponseProfileTransportMatches = (profile, ...limits) => {
      matches++;
      assert.strictEqual(profile, config.rawCaptureSelection.profile);
      assert.deepEqual(limits, [4096, 512, 512, 2, 64]);
      return outcome;
    };
    const register = createInstalledHttpChatRegistration(config);
    assert.throws(() => register(f.moon), {message: 'HTTPChatOriginalTransportLimitsMismatch'});
    assert.equal(matches, 1);
    assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
  }
});

test('missing Common runtime or original physical context refuses without projection or sending', () => {
  const config = configuration(), f = runtime(config);
  const register = createInstalledHttpChatRegistration(config);
  for (const name of ['clientProgramProjectHTTPChatRequest', 'clientProgramModelResponseProfileTransportMatches']) {
    assert.throws(() => register({...f.moon, [name]: undefined}), /HTTPChatOriginalRuntimeUnavailable/u);
  }
  const installed = declarationFor(register, f.moon, config.providerId);
  for (const args of [[f.request, {}, () => {}, f.provider],
    [f.request, modelIoWakeup(), undefined, f.provider],
    [f.request, modelIoWakeup(), () => {}, undefined]]) {
    assert.throws(() => installed.physicalPreflight(...args), /HTTPChatOriginalPhysicalContextUnavailable/u);
  }
  assert.equal(f.counts.projections, 0); assert.equal(f.counts.sends, 0);
});

test('closed DATA configuration snapshots descriptor values without property callbacks', () => {
  const config = configuration(), f = runtime(config);
  let gets = 0;
  const proxy = new Proxy(config, {get() { gets++; return undefined; }});
  const register = createInstalledHttpChatRegistration(proxy);
  assert.equal(register(f.moon)[0].providerId, 'models/http-fixture');
  assert.equal(gets, 0);
  for (const extra of [Symbol('hidden'), 'hidden']) {
    const invalid = configuration();
    Object.defineProperty(invalid, extra, {value: 1});
    assert.throws(() => createInstalledHttpChatRegistration(invalid), /InvalidInstalledHTTPChatConfiguration/u);
  }
});

test('HTTP facade preserves explicit SDK null without treating absence as a completion capability', () => {
  const config = configuration(), f = runtime(config);
  config.rawCaptureSelection = Object.freeze({...config.rawCaptureSelection,
    installation: Object.freeze({...config.rawCaptureSelection.installation, sdk: null})});
  const installed = declarationFor(createInstalledHttpChatRegistration(config), f.moon, config.providerId);
  assert.equal(installed.rawCaptureSelection.installation.sdk, null);
  assert.equal(f.counts.projections, 0); assert.equal(f.counts.sends, 0);
});

test('header array and pair keep the inspected DATA without Proxy property callbacks', () => {
  const config = configuration(), f = runtime(config);
  let gets = 0;
  const pair = new Proxy(config.headers[0], {get() { gets++; return 'replacement'; }});
  config.headers = new Proxy([pair], {get() { gets++; return undefined; }});
  const register = createInstalledHttpChatRegistration(config);
  assert.equal(register(f.moon)[0].providerId, config.providerId);
  assert.equal(gets, 0);
  assert.equal(f.counts.sends, 0);
  const sparse = configuration(); sparse.headers = Array(1);
  assert.throws(() => createInstalledHttpChatRegistration(sparse), /InvalidInstalledHTTPChatHeaders/u);
  const accessor = configuration();
  Object.defineProperty(accessor.headers[0], '1', {get() { assert.fail('No header getter'); }});
  assert.throws(() => createInstalledHttpChatRegistration(accessor), /InvalidInstalledHTTPChatHeaders/u);
});


test('HTTP facade refuses a combined projection key before registration', () => {
  const config = configuration(), f = runtime(config);
  config.projectionLimits = {'maxBytes,maxDepth': 4096, maxFrames: 32, maxNodes: 256, maxWork: 4096} as unknown as Configuration['projectionLimits'];
  assert.throws(() => createInstalledHttpChatRegistration(config), /InvalidInstalledHTTPChatProjection/u);
  assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
});

test('HTTP facade refuses malformed request limits and excess headers before registration', () => {
  const config = configuration(), f = runtime(config);
  for (const maxHeaders of [65, 63.5, 0, '64']) {
    config.requestLimits = {...config.requestLimits, maxHeaders: maxHeaders as number};
    assert.throws(() => createInstalledHttpChatRegistration(config), {message: 'InvalidInstalledHTTPChatRequestLimits'});
  }
  config.requestLimits = {...config.requestLimits, maxHeaders: 64, maxHeaderBytes: 4096};
  config.headers = Array.from({length: 65}, (_, index) => [`x-fixture-${index}`, 'value']);
  assert.throws(() => createInstalledHttpChatRegistration(config), {message: 'InvalidInstalledHTTPChatHeaders'});
  config.requestLimits = {'maxBytes,maxHeaderBytes': 4096, maxHeaders: 4} as unknown as Configuration['requestLimits'];
  assert.throws(() => createInstalledHttpChatRegistration(config), /InvalidInstalledHTTPChatRequestLimits/u);
  assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
});


test('HTTP facade refuses mismatched outer array keys before indexed descriptor reads', () => {
  const config = configuration(), f = runtime(config);
  let indexedReads = 0;
  config.headers = new Proxy(config.headers, {
    ownKeys() { return ['length', 'extra']; },
    getOwnPropertyDescriptor(target, name) {
      if (name !== 'length') indexedReads++;
      return Reflect.getOwnPropertyDescriptor(target, name);
    },
  });
  assert.throws(() => createInstalledHttpChatRegistration(config), /InvalidInstalledHTTPChatHeaders/u);
  assert.equal(indexedReads, 0);
  assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
});

test('HTTP facade refuses mismatched pair array keys before indexed descriptor reads', () => {
  const config = configuration(), f = runtime(config);
  let indexedReads = 0;
  config.headers = [new Proxy(config.headers[0], {
    ownKeys() { return ['length', '0', 'extra']; },
    getOwnPropertyDescriptor(target, name) {
      if (name !== 'length') indexedReads++;
      return Reflect.getOwnPropertyDescriptor(target, name);
    },
  })];
  assert.throws(() => createInstalledHttpChatRegistration(config), /InvalidInstalledHTTPChatHeaders/u);
  assert.equal(indexedReads, 0);
  assert.deepEqual(f.counts, {installs: 0, projections: 0, sends: 0});
});
