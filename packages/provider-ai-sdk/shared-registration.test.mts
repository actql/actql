import assert from 'node:assert/strict';
import test from 'node:test';
import {createRegisteredSdkProvider, createRegisteredSdkProviders} from './index.mjs';

type Context = Parameters<ReturnType<typeof createRegisteredSdkProvider>>[1];

const common = await import(new URL(
  '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js', import.meta.url,
).href) as {
  clientValidateInstalledRegisteredSdkBatch: Context['validateSharedRegisteredSdkBatch'];
  clientValidateInstalledRegisteredSdkOptions: Context['validateSharedRegisteredSdkOptions'];
  clientValidateInstalledRegisteredSdkGeneration: Context['validateSharedRegisteredSdkGeneration'];
};
const validators = {
  validateSharedRegisteredSdkBatch: common.clientValidateInstalledRegisteredSdkBatch,
  validateSharedRegisteredSdkOptions: common.clientValidateInstalledRegisteredSdkOptions,
  validateSharedRegisteredSdkGeneration: common.clientValidateInstalledRegisteredSdkGeneration,
};
const invalidConfiguration = 'InvalidOpenAIProviderConfiguration';

const original = () => ({
  providerId: 'models/first',
  dataHandlingContractWire: '{}',
  generation: {temperature: 0, topP: 1, maxOutputTokens: 4},
  transportTimeouts: {connectMs: 100, headersMs: 200, bodyMs: 300, callMs: 400},
  budget: {maxCalls: 1n, maxRows: 1, maxTokens: 8n, maxCostUnits: 1n, maxDurationMs: 400n},
});

test('the public registration lends one immutable batch of provider options to the installed Host', async () => {
  const options = original();
  const route = {selector: 'alias', temperature: 0.25, topP: 0.5, maxOutputTokens: 2, taskMaxOutputTokens: 6, seed: 19};
  const register = createRegisteredSdkProviders(Object.freeze([
    Object.freeze({...options, modelGeneration: Object.freeze([route])}),
    Object.freeze({...options, providerId: 'models/second', maxSecretBytes: 64,
      budget: {...options.budget, maxRows: Number.MAX_SAFE_INTEGER}}),
  ]));
  const captures: Parameters<Context['installSharedRegisteredSdk']>[0][] = [];
  const context: Context = {
    ...validators,
    installSharedRegisteredSdk(configurations) {
      captures.push(configurations);
    },
  };
  assert.deepEqual(await register(Object.freeze({}), context), []);
  await assert.rejects(register(Object.freeze({}), context), {code: 'OpenAIProviderConfigurationReused'});
  assert.equal(captures.length, 1);
  const configurations = captures[0]!;
  options.generation.maxOutputTokens = 7;
  options.budget.maxDurationMs = 900n;
  route.taskMaxOutputTokens = 7;
  assert(Object.isFrozen(configurations));
  assert.deepEqual(configurations.map(({providerId, maxSecretBytes}) => [providerId, maxSecretBytes]),
    [['models/first', 4096], ['models/second', 64]]);
  assert.deepEqual(configurations[0]!.generation, {temperature: 0, topP: 1, maxOutputTokens: 4});
  assert.deepEqual(configurations[0]!.budget, {
    maxCalls: 1n, maxRows: 1, maxTokens: 8n, maxCostUnits: 1n, maxDurationMs: 400n,
  });
  assert.deepEqual(configurations[0]!.transportTimeouts, {connectMs: 100, headersMs: 200, bodyMs: 300, callMs: 400});
  assert.deepEqual(configurations[0]!.modelGeneration, [
    {selector: 'alias', temperature: 0.25, topP: 0.5, maxOutputTokens: 2, taskMaxOutputTokens: 6, seed: 19},
  ]);
  assert.equal(configurations[1]!.budget.maxRows, Number.MAX_SAFE_INTEGER);
  assert.equal(configurations[1]!.modelGeneration, undefined);
});

test('invalid generation, budget, deadline or route options refuse before handing the Host a registration', async () => {
  const options = original();
  const context: Context = {...validators, installSharedRegisteredSdk() {assert.fail('Unexpected registration');}};
  const route = {selector: 'alias', temperature: 0.25, topP: 0.5, maxOutputTokens: 2, taskMaxOutputTokens: 6};
  const expectRefusal = (override: object, code: string) =>
    assert.rejects(createRegisteredSdkProvider({...options, ...override})({}, context), {code});
  for (const override of [
    {providerId: ''}, {providerId: 'p'.repeat(257)}, {dataHandlingContractWire: 'x'.repeat(4097)},
    {maxSecretBytes: 4097}, {maxSecretBytes: 0}, {maxSecretBytes: 1.5}, {maxSecretBytes: '64'},
    {modelId: 'foreign'}, {baseURL: 'https://foreign.invalid'}, {apiKeyFile: 'unread'},
    {budget: {...options.budget, maxCalls: 0n}},
    ...[0, -1, 64.5, Number.NaN, Number.POSITIVE_INFINITY, Number.MAX_SAFE_INTEGER + 1]
      .map(maxRows => ({budget: {...options.budget, maxRows}})),
    {budget: {...options.budget, maxTokens: 9007199254740992n}},
    {budget: {...options.budget, maxCostUnits: 18446744073709551617n}},
    {generation: {...options.generation, seed: Number.NaN}},
    {generation: {...options.generation, topP: null}},
  ]) {
    await expectRefusal(override, invalidConfiguration);
  }
  await expectRefusal({transportTimeouts: {connectMs: 100, headersMs: 200, bodyMs: 300}},
    'InvalidRegisteredSdkTransportTimeouts');
  await expectRefusal({transportTimeouts: {...options.transportTimeouts, callMs: 401}},
    'OpenAIProviderTimeoutBudgetExceeded');
  for (const invalid of [{taskMaxOutputTokens: 9}, {topP: 0}, {temperature: 2.1}, {temperature: -0}]) {
    await expectRefusal({modelGeneration: Object.freeze([{...route, ...invalid}])},
      'InvalidInstalledModelGenerationProfile');
  }
  await expectRefusal({modelGeneration: Object.freeze([route, route])}, 'InvalidInstalledModelGenerationProfile');
  let getters = 0;
  await expectRefusal({generation: {...options.generation, get seed() {getters++; return 5;}}},
    invalidConfiguration);
  assert.equal(getters, 0);
  const provider = Object.freeze(options);
  await assert.rejects(createRegisteredSdkProviders(Object.freeze([provider, provider]))({}, context),
    {code: 'InvalidRegisteredSdkProviderConfigurations'});
});

test('a registration without the installed Host context refuses without invoking former preparation ports', async () => {
  const legacy = {prepareConfiguration() {assert.fail('Unexpected preparation');}};
  await assert.rejects(Reflect.apply(createRegisteredSdkProvider(original()), undefined, [{}, legacy]),
    {code: 'OpenAIProviderConfigurationContextUnavailable'});
});

test('default and route generation accept the exact token budget and refuse one token more', async () => {
  const options = original();
  const generation = {...options.generation, maxOutputTokens: 8};
  const route = {...generation, selector: 'budgeted', taskMaxOutputTokens: 8};
  const admitted: Parameters<Context['installSharedRegisteredSdk']>[0][] = [];
  const context: Context = {...validators, installSharedRegisteredSdk(entries) { admitted.push(entries); }};

  await createRegisteredSdkProvider({...options, generation})({}, context);
  await assert.rejects(createRegisteredSdkProvider({...options,
    generation: {...generation, maxOutputTokens: 9},
  })({}, context), {code: invalidConfiguration});
  await createRegisteredSdkProvider({...options, modelGeneration: Object.freeze([route])})({}, context);
  await assert.rejects(createRegisteredSdkProvider({...options,
    modelGeneration: Object.freeze([{...route, maxOutputTokens: 9, taskMaxOutputTokens: 9}]),
  })({}, context), {code: 'InvalidInstalledModelGenerationProfile'});

  assert.equal(admitted.length, 2);
  assert.equal(admitted[0]?.[0]?.generation.maxOutputTokens, 8);
  assert.equal(admitted[1]?.[0]?.modelGeneration?.[0]?.maxOutputTokens, 8);
});

test('the shared registration bounds the frozen batch before handing any member to the Host', async () => {
  const counts: number[] = [];
  const context: Context = {...validators, installSharedRegisteredSdk(entries) {
    counts.push(entries.length);
    assert.equal(entries[0]?.maxSecretBytes, 4096);
  }};
  const entries = Array.from({length: 65}, (_, i) => Object.freeze({
    ...original(), providerId: String(i).padStart(256, 'p'),
    dataHandlingContractWire: 'x'.repeat(4096), maxSecretBytes: 4096,
  }));
  await createRegisteredSdkProviders(Object.freeze(entries.slice(0, 64)))({}, context);
  for (const batch of [[], entries, [entries[0], entries[0]]]) {
    await assert.rejects(createRegisteredSdkProviders(Object.freeze(batch))({}, context),
      {code: 'InvalidRegisteredSdkProviderConfigurations'});
  }
  assert.deepEqual(counts, [64]);
});
