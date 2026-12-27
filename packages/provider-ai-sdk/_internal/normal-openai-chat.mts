import {types} from 'node:util';
import {originalLocalModelHttpTransport} from './local-model-http-transport.mjs';
import {prepareSharedRegisteredSdkCall} from './shared-registered-call.mjs';
import type {RegisteredSdkModelGeneration, RegisteredSdkProviderOptions} from '../index.d.ts';

interface ConfigurationContext {
  installSharedRegisteredSdk(entries: readonly SharedProviderOptions[],
    prepare: typeof prepareSharedRegisteredSdkCall): void;
}

const refuse: (code: string) => never = code => {throw Object.assign(new TypeError(code), {code});};
const maxInt = 2147483647;
const maxSafe = 9007199254740991n;
const data = (source: unknown, required: readonly string[], optional: readonly string[] = []): Readonly<Record<string, unknown>> => {
  if (source === null || typeof source !== 'object' || Array.isArray(source) || types.isProxy(source)) {
    refuse('InvalidOpenAIProviderConfiguration');
  }
  const fields = Object.getOwnPropertyDescriptors(source as object);
  if (required.some(key => !Object.hasOwn(fields, key)) || Reflect.ownKeys(fields).some(key =>
    !required.includes(key as string) && !optional.includes(key as string) || !fields[key as string].enumerable ||
      !Object.hasOwn(fields[key as string], 'value'))) refuse('InvalidOpenAIProviderConfiguration');
  return Object.fromEntries(Object.entries(fields).map(([key, field]) => [key, field.value as unknown]));
};
const text = (value: unknown, length: number) => typeof value === 'string' && value.length > 0 && value.length <= length;
const integer = (value: unknown, min: number, max = maxInt) => Number.isSafeInteger(value) && (value as number) >= min && (value as number) <= max;
const amount = (value: unknown): value is bigint => typeof value === 'bigint' && value > 0n && value <= maxSafe;
function readRegisteredModelGeneration(raw: unknown, maxTokens: bigint) {
  if (raw === undefined) return undefined;
  if (!Array.isArray(raw) || types.isProxy(raw) || !Object.isFrozen(raw) || raw.length < 1 || raw.length > 64) {
    refuse('InvalidInstalledModelGenerationProfile');
  }
  const profiles = new Map<string, RegisteredSdkModelGeneration>();
  // The existing initial configuration owns this snapshot before it enters
  // the bounded binding writer. Leave space for other configuration strings.
  let selectorBytes = 8192;
  for (let index = 0; index < raw.length; index++) {
    const field = Object.getOwnPropertyDescriptor(raw, String(index));
    if (!field?.enumerable || !Object.hasOwn(field, 'value')) refuse('InvalidInstalledModelGenerationProfile');
    const entry = data(field.value, ['selector', 'temperature', 'topP', 'maxOutputTokens', 'taskMaxOutputTokens'],
      ['seed']) as unknown as RegisteredSdkModelGeneration;
    const {selector, temperature, topP, maxOutputTokens, taskMaxOutputTokens, seed} = entry;
    if (!text(selector, 256) || profiles.has(selector) || !Number.isFinite(temperature) || Object.is(temperature, -0) ||
        temperature < 0 || temperature > 2 || !Number.isFinite(topP) || topP <= 0 || topP > 1 ||
        !integer(maxOutputTokens, 1) || !integer(taskMaxOutputTokens, maxOutputTokens) ||
        BigInt(taskMaxOutputTokens) > maxTokens || seed !== undefined && !Number.isSafeInteger(seed)) {
      refuse('InvalidInstalledModelGenerationProfile');
    }
    selectorBytes -= Buffer.byteLength(selector);
    if (selectorBytes < 0) refuse('InvalidInstalledModelGenerationProfile');
    profiles.set(selector, Object.freeze(entry));
  }
  return profiles;
}

function configuration(options: unknown) {
  const value = data(options, ['providerId', 'dataHandlingContractWire', 'generation', 'budget', 'observeEgress',
    'transportTimeouts'], ['maxSecretBytes', 'modelGeneration']) as unknown as RegisteredSdkProviderOptions;
  const generation = data(value.generation, ['temperature', 'topP', 'maxOutputTokens'], ['seed']) as unknown as RegisteredSdkProviderOptions['generation'];
  const budget = data(value.budget, ['maxCalls', 'maxRows', 'maxTokens', 'maxCostUnits', 'maxDurationMs']) as unknown as RegisteredSdkProviderOptions['budget'];
  const maxSecretBytes = value.maxSecretBytes ?? 4096;
  const transportTimeouts = originalLocalModelHttpTransport().fixedOriginalTransportTimeouts(value.transportTimeouts);
  if (!text(value.providerId, 256) || !text(value.dataHandlingContractWire, 4096) ||
      !integer(maxSecretBytes, 1, 4096) || typeof value.observeEgress !== 'function' ||
      !Number.isFinite(generation.temperature) || !Number.isFinite(generation.topP) ||
      !integer(generation.maxOutputTokens, 1) ||
      generation.seed !== undefined && !Number.isSafeInteger(generation.seed) ||
      !integer(budget.maxRows, 1, 64) ||
      ![budget.maxCalls, budget.maxTokens, budget.maxCostUnits, budget.maxDurationMs].every(amount)) {
    refuse('InvalidOpenAIProviderConfiguration');
  }
  if (transportTimeouts?.callMs === undefined) refuse('InvalidRegisteredSdkTransportTimeouts');
  if (Object.values(transportTimeouts).some(ms => BigInt(ms) > budget.maxDurationMs)) {
    refuse('OpenAIProviderTimeoutBudgetExceeded');
  }
  return Object.freeze({...value, maxSecretBytes, generation: Object.freeze(generation),
    budget: Object.freeze(budget), transportTimeouts,
    modelGeneration: readRegisteredModelGeneration(value.modelGeneration, budget.maxTokens)});
}

type SharedProviderOptions = ReturnType<typeof sharedProviderOptions>;

function sharedProviderOptions(options: unknown) {
  const {providerId, dataHandlingContractWire, generation, budget,
    maxSecretBytes, modelGeneration, transportTimeouts} = configuration(options);
  return Object.freeze({providerId, dataHandlingContractWire, generation, budget,
    maxSecretBytes, modelGeneration: modelGeneration === undefined
      ? undefined : Object.freeze([...modelGeneration.values()]), transportTimeouts});
}

function registeredProviderBatch(options: unknown) {
  if (!Array.isArray(options) || types.isProxy(options) || !Object.isFrozen(options) ||
      !integer(options.length, 1, 64) || Reflect.ownKeys(options).length !== options.length + 1) {
    refuse('InvalidRegisteredSdkProviderConfigurations');
  }
  const configurations: object[] = [];
  const ids = new Set<string>();
  for (let index = 0; index < options.length; index++) {
    const field = Object.getOwnPropertyDescriptor(options, index);
    if (!field?.enumerable || !Object.hasOwn(field, 'value')) refuse('InvalidRegisteredSdkProviderConfigurations');
    const option = field.value;
    if (option === null || typeof option !== 'object' || types.isProxy(option) || !Object.isFrozen(option)) {
      refuse('InvalidRegisteredSdkProviderConfigurations');
    }
    const id = Object.getOwnPropertyDescriptor(option, 'providerId');
    if (!id?.enumerable || !Object.hasOwn(id, 'value') || !text(id.value, 256) || ids.has(id.value)) {
      refuse('InvalidRegisteredSdkProviderConfigurations');
    }
    ids.add(id.value);
    configurations.push(option);
  }
  return configurations;
}

type Registration = (_runtime: unknown, context: ConfigurationContext) => Promise<readonly Readonly<Record<string, unknown>>[]>;

function registerSharedProvider(readOptions: () => readonly SharedProviderOptions[]): Registration {
  let used = false;
  return async (_runtime, context) => {
    if (used) refuse('OpenAIProviderConfigurationReused');
    used = true;
    if (typeof context?.installSharedRegisteredSdk !== 'function') {
      refuse('OpenAIProviderConfigurationContextUnavailable');
    }
    context.installSharedRegisteredSdk(Object.freeze(readOptions()), prepareSharedRegisteredSdkCall);
    return [];
  };
}

export function createRegisteredSdkProvider(options: unknown): Registration {
  return registerSharedProvider(() => [sharedProviderOptions(options)]);
}

export function createRegisteredSdkProviders(options: unknown): Registration {
  return registerSharedProvider(() => registeredProviderBatch(options).map(sharedProviderOptions));
}
