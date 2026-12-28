import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, readdir, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {sourceReadAccountConfiguration} from '../../scripts/fixtures/configuration-wire.mjs';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {createInstalledHttpChatRegistration} from './index.mjs';
import {httpMaterialsConfiguration as configuration} from './original-materials.fixture.mjs';

type Configuration = ReturnType<typeof configuration>;
type Register = ReturnType<typeof createInstalledHttpChatRegistration>;
type Runtime = Parameters<Register>[0];
type ProviderLayout = Readonly<{nodeInstallation: {layout: {response_profile: unknown}}}>;
type RawSelection = Readonly<{profile: unknown; installation: {sdk: unknown}}>;
function runtime(config: Configuration) {
  const calls: unknown[][] = [];
  const profile = Object.freeze({runtimeOwnedDouble:{}});
  const moon = Object.fromEntries(['clientProgramProjectHTTPChatRequest',
    'clientProgramModelRequestPreflight','clientProgramModelAsyncPhysicalRequestPlan',
    'clientProgramModelPhysicalCallForRequest','clientProgramModelPhysicalPending',
    'clientProgramModelPhysicalUnknown','clientProgramModelPhysicalSavedChat']
    .map(name => [name, () => assert.fail('No Model, physical selector or Entry')])) as Record<string,(...args: unknown[]) => unknown>;
  moon.clientProgramInstallAsyncModelProvider = () => ({});
  moon.clientProgramReadModelResponseProfile = (...args) => {
    calls.push(['profile', ...args]); return {$tag:1,_0:profile};
  };
  moon.clientProgramAdmitEffectDependencyBody = (...args) => {
    calls.push(['policy', ...args]); return {$tag:1,_0:Object.freeze({kind:args[0],wire:args[2]})};
  };
  moon.clientProgramModelResponseProfileTransportMatches = (original, ...bounds) => {
    assert.strictEqual(original, profile);
    assert.deepEqual(bounds, [config.requestLimits.maxBytes, config.responseLimits.maxBytes,
      config.responseLimits.maxChunkBytes, config.responseLimits.maxChunks, config.responseLimits.maxHeaderBytes]);
    return true;
  };
  return {moon: moon as Runtime, calls, profile};
}

test('HTTP materials snapshot original DATA once and use only the Host callback runtime', () => {
  const config = configuration(), f = runtime(config);
  for (const maxHeaders of [65, 63.5]) {
    config.requestLimits = {...config.requestLimits, maxHeaders};
    assert.throws(() => createInstalledHttpChatRegistration(config), {message: 'InvalidInstalledHTTPChatRequestLimits'});
  }
  config.requestLimits = {...config.requestLimits, maxHeaders: 64, maxHeaderBytes: 4096};
  config.headers.push(...Array.from({length: 63}, (_, index) => [`x-fixture-${index}`, 'value']));
  const wire = config.originalMaterials.responseProfile.wire;
  let gets = 0;
  const supplied = config.originalMaterials;
  config.originalMaterials = new Proxy(supplied, {get() {gets++; assert.fail('No getter reread');}});
  const register = createInstalledHttpChatRegistration(config);
  assert.equal(f.calls.length, 0);
  supplied.responseProfile.wire = '{}';
  config.headers[0][1] = 'replacement';
  config.projectionLimits.maxWork = 0;
  const [declared] = register(f.moon);
  assert.equal(declared.providerId, config.providerId);
  const raw = declared.rawCaptureSelection as RawSelection;
  assert.equal(gets, 0);
  assert.equal(f.calls.length, 5);
  assert.equal(f.calls[0][1], wire);
  assert.strictEqual(raw.profile, f.profile);
  assert.strictEqual((declared.originalReadInstallation as ProviderLayout).nodeInstallation.layout.response_profile, f.profile);
  assert.equal(raw.installation.sdk, null);
  assert.throws(() => register(f.moon), /HTTPOriginalInstallationReused/u);
  assert.throws(() => register({...f.moon}), /HTTPOriginalInstallationReused/u);
});

test('HTTP missing runtime does not spend the callback or start partial admission', () => {
  const config = configuration(), f = runtime(config);
  const register = createInstalledHttpChatRegistration(config);
  for (const missing of [null, undefined, {}]) {
    assert.throws(() => register(missing as Runtime), /HTTPChatOriginalRuntimeUnavailable/u);
  }
  assert.equal(f.calls.length, 0);
  assert.ok(register(f.moon)[0]);
});

test('HTTP closed materials reject missing policies opaque mixtures accessors and fake SDKs', () => {
  for (const change of [(c: Configuration) => delete c.originalMaterials.policyOriginals.clock,
    (c: Configuration) => {(c as Configuration & {rawCaptureSelection: object}).rawCaptureSelection = {};}, (c: Configuration) => {(c as Configuration & {originalReadInstallation: object}).originalReadInstallation = {};},
    (c: Configuration) => {(c.originalMaterials.rawCaptureSelection as {profile?: object}).profile = {};},
    (c: Configuration) => {(c.originalMaterials.installation as {sdk: unknown}).sdk = {};},
    (c: Configuration) => {(c.originalMaterials.installation as {sdk: unknown}).sdk = undefined;},
    (c: Configuration) => {Object.defineProperty(c.originalMaterials.responseProfile, 'wire',
      {get() {assert.fail('Do not invoke body accessors');}, enumerable:true});},
    (c: Configuration) => {(c.originalMaterials as Record<symbol, unknown>)[Symbol('extra')] = 1;}]) {
    const config = configuration(); change(config);
    assert.throws(() => createInstalledHttpChatRegistration(config), TypeError);
  }
});

test('HTTP material refusal spends only the original callback and never falls back', () => {
  for (const refusal of ['profile', 'policy', 'missing']) {
    const config = configuration(), f = runtime(config);
    if (refusal === 'profile') f.moon.clientProgramReadModelResponseProfile = () => ({$tag:0,_0:{}});
    if (refusal === 'policy') f.moon.clientProgramAdmitEffectDependencyBody = () => ({$tag:0,_0:{}});
    if (refusal === 'missing') f.moon.clientProgramReadModelResponseProfile = () => ({$tag:1});
    const register = createInstalledHttpChatRegistration(config);
    assert.throws(() => register(f.moon), {code:'HTTPOriginalMaterialsRefused'});
    const before = f.calls.length;
    assert.throws(() => register(f.moon), /HTTPOriginalInstallationReused/u);
    assert.equal(f.calls.length, before);
  }
});

test('HTTP material quantities and parser bounds preserve their finite domains', () => {
  for (const value of [-1n, 9223372036854775808n, 1, '1']) {
    const config = configuration();
    (config.originalMaterials.originalReadInstallation.nodeInstallation.layout as {prepared_rows: unknown}).prepared_rows = value;
    assert.throws(() => createInstalledHttpChatRegistration(config), {code:'InvalidHTTPOriginalMaterials'});
  }
  const config = configuration(); config.originalMaterials.readerLimits.maxNodes = 2147483648;
  assert.throws(() => createInstalledHttpChatRegistration(config), {code:'InvalidHTTPOriginalMaterials'});
});

test('HTTP registration is single-use and the adopted Host refuses the obsolete transport option', async t => {
  let providerCalls = 0;
  const config = configuration();
  const {moon} = runtime(config);
  const register = createInstalledHttpChatRegistration({
    ...config,
    async fetch() {
      providerCalls++;
      throw new Error('Registration must not send a provider request');
    },
  });
  const directory = await mkdtemp(join(tmpdir(), 'actql-http-materials-host-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  let hostCallbacks = 0;
  const originalTransportOption = 'llm';
  const transport = (runtime: Parameters<typeof register>[0]) => {
    hostCallbacks++;
    return register(runtime);
  };
  const obsolete = {directory, authenticate: () => 'operator',
    authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: () => undefined},
    [originalTransportOption]: {transport}};
  await assert.rejects(openInstalledRemoteHttpHost(obsolete),
    {name: 'TypeError', message: 'InvalidRemoteHostAuthorization'});
  const account = Buffer.from(sourceReadAccountConfiguration({connection: 'cli', resource: 'run'}));
  const authorized = {...obsolete, authorization: {...obsolete.authorization, currentAccount: () => account}};
  // A registered transport requires its installation evidence even with a current Account.
  await assert.rejects(openInstalledRemoteHttpHost(authorized),
    {code: 'ClientExecutionProfileUnsupported', cause: `installation.${originalTransportOption}`});
  const withUnknownField = {...authorized, transport};
  await assert.rejects(openInstalledRemoteHttpHost(withUnknownField),
    {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
  assert.equal(hostCallbacks, 0);
  assert.deepEqual(await readdir(directory), []);

  const registrations = register(moon);
  assert.deepEqual(registrations.map(provider => provider.providerId), ['models/http-materials']);
  assert.throws(() => register(moon), /HTTPOriginalInstallationReused/u);
  assert.equal(providerCalls, 0);
});
