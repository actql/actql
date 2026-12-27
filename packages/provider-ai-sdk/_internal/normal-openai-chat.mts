import {types} from 'node:util';
import {originalLocalModelHttpTransport} from './local-model-http-transport.mjs';
import {prepareSharedRegisteredSdkCall} from './shared-registered-call.mjs';
import type {RegisteredSdkModelGeneration, RegisteredSdkProviderOptions} from '../index.d.ts';

const registrationIssues = {
  invalid_configuration: 'InvalidOpenAIProviderConfiguration',
  missing_call_timeout: 'InvalidRegisteredSdkTransportTimeouts',
  timeout_budget_exceeded: 'OpenAIProviderTimeoutBudgetExceeded',
} as const;

interface ConfigurationContext {
  validateSharedRegisteredSdkBatch(count: number, read: (index: number) => string): boolean;
  validateSharedRegisteredSdkOptions(options: {
    providerId: string; dataHandlingContractWire: string; maxSecretBytes: number | undefined;
    generation: RegisteredSdkProviderOptions['generation'];
    budget: RegisteredSdkProviderOptions['budget'];
    transportTimeouts: ReturnType<ReturnType<typeof originalLocalModelHttpTransport>['fixedOriginalTransportTimeouts']>;
  }, acceptSecretLimit: (limit: number) => void): '' | keyof typeof registrationIssues;
  validateSharedRegisteredSdkGeneration(count: number, maxTokens: bigint,
    read: (index: number) => RegisteredSdkModelGeneration): boolean;
  installSharedRegisteredSdk(entries: readonly SharedProviderOptions[],
    prepare: typeof prepareSharedRegisteredSdkCall): void;
}

const refuse: (code: string) => never = code => {throw Object.assign(new TypeError(code), {code});};
function ownFields(source: unknown): PropertyDescriptorMap {
  if (source === null || typeof source !== 'object' || Array.isArray(source) || types.isProxy(source)) {
    refuse('InvalidOpenAIProviderConfiguration');
  }
  return Object.getOwnPropertyDescriptors(source as object);
}

function data(fields: PropertyDescriptorMap, required: readonly string[], optional: readonly string[] = []) {
  if (required.some(key => !Object.hasOwn(fields, key)) || Reflect.ownKeys(fields).some(key =>
    !required.includes(key as string) && !optional.includes(key as string) || !fields[key as string].enumerable ||
      !Object.hasOwn(fields[key as string], 'value'))) refuse('InvalidOpenAIProviderConfiguration');
  return Object.fromEntries(Object.entries(fields).map(([key, field]) => [key, field.value as unknown]));
}
// The shared validator accepts Int64. Preserve the authored BigInt across that boundary.
function representsInt64(value: unknown): value is bigint {
  return typeof value === 'bigint' && BigInt.asIntN(64, value) === value;
}

function typedGeneration(value: RegisteredSdkProviderOptions['generation']): boolean {
  return typeof value.temperature === 'number' && typeof value.topP === 'number' &&
    typeof value.maxOutputTokens === 'number' && (value.seed === undefined || typeof value.seed === 'number');
}

function readRegisteredModelGeneration(raw: unknown, maxTokens: bigint, context: ConfigurationContext) {
  if (raw === undefined) return undefined;
  if (!Array.isArray(raw) || types.isProxy(raw) || !Object.isFrozen(raw)) {
    refuse('InvalidInstalledModelGenerationProfile');
  }
  const profiles: RegisteredSdkModelGeneration[] = [];
  const accepted = context.validateSharedRegisteredSdkGeneration(raw.length, maxTokens, index => {
    const field = Object.getOwnPropertyDescriptor(raw, String(index));
    if (!field?.enumerable || !Object.hasOwn(field, 'value')) refuse('InvalidInstalledModelGenerationProfile');
    const entry = data(ownFields(field.value), ['selector', 'temperature', 'topP', 'maxOutputTokens', 'taskMaxOutputTokens'],
      ['seed']) as unknown as RegisteredSdkModelGeneration;
    if (typeof entry.selector !== 'string' || typeof entry.taskMaxOutputTokens !== 'number' || !typedGeneration(entry)) {
      refuse('InvalidInstalledModelGenerationProfile');
    }
    const snapshot = Object.freeze(entry);
    profiles.push(snapshot);
    return snapshot;
  });
  if (!accepted) refuse('InvalidInstalledModelGenerationProfile');
  return Object.freeze(profiles);
}

type SharedProviderOptions = ReturnType<typeof sharedProviderOptions>;

function sharedProviderOptions(fields: PropertyDescriptorMap, context: ConfigurationContext) {
  const value = data(fields, ['providerId', 'dataHandlingContractWire', 'generation', 'budget', 'transportTimeouts'],
    ['maxSecretBytes', 'modelGeneration']) as unknown as RegisteredSdkProviderOptions;
  const generation = Object.freeze(data(ownFields(value.generation),
    ['temperature', 'topP', 'maxOutputTokens'], ['seed'])) as RegisteredSdkProviderOptions['generation'];
  const budget = Object.freeze(data(ownFields(value.budget),
    ['maxCalls', 'maxRows', 'maxTokens', 'maxCostUnits', 'maxDurationMs'])) as RegisteredSdkProviderOptions['budget'];
  const {providerId, dataHandlingContractWire, maxSecretBytes: requested} = value;
  const transportTimeouts = originalLocalModelHttpTransport().fixedOriginalTransportTimeouts(value.transportTimeouts);
  if (typeof providerId !== 'string' || typeof dataHandlingContractWire !== 'string' ||
      requested != null && typeof requested !== 'number' || !typedGeneration(generation) || typeof budget.maxRows !== 'number' ||
      ![budget.maxCalls, budget.maxTokens, budget.maxCostUnits, budget.maxDurationMs].every(representsInt64)) {
    refuse('InvalidOpenAIProviderConfiguration');
  }
  let maxSecretBytes: number | undefined;
  const issue = context.validateSharedRegisteredSdkOptions({
    providerId, dataHandlingContractWire, maxSecretBytes: requested, generation, budget, transportTimeouts,
  }, limit => { maxSecretBytes = limit; });
  if (issue !== '') refuse(registrationIssues[issue]);
  if (maxSecretBytes === undefined) refuse(registrationIssues.invalid_configuration);
  const modelGeneration = readRegisteredModelGeneration(value.modelGeneration, budget.maxTokens, context);
  return Object.freeze({providerId, dataHandlingContractWire,
    generation, budget, maxSecretBytes, modelGeneration,
    transportTimeouts: transportTimeouts as RegisteredSdkProviderOptions['transportTimeouts']});
}

function registeredProviderBatch(options: unknown, context: ConfigurationContext) {
  if (!Array.isArray(options) || types.isProxy(options) || !Object.isFrozen(options)) {
    refuse('InvalidRegisteredSdkProviderConfigurations');
  }
  const configurations: PropertyDescriptorMap[] = [];
  const accepted = context.validateSharedRegisteredSdkBatch(options.length, index => {
    const field = Object.getOwnPropertyDescriptor(options, index);
    if (!field?.enumerable || !Object.hasOwn(field, 'value')) refuse('InvalidRegisteredSdkProviderConfigurations');
    const option = field.value;
    if (option === null || typeof option !== 'object' || types.isProxy(option) || !Object.isFrozen(option)) {
      refuse('InvalidRegisteredSdkProviderConfigurations');
    }
    const fields = Object.getOwnPropertyDescriptors(option);
    const id = Object.hasOwn(fields, 'providerId') ? fields.providerId : undefined;
    if (!id?.enumerable || !Object.hasOwn(id, 'value') || typeof id.value !== 'string') {
      refuse('InvalidRegisteredSdkProviderConfigurations');
    }
    configurations.push(fields);
    return id.value;
  });
  if (!accepted || Reflect.ownKeys(options).length !== options.length + 1) {
    refuse('InvalidRegisteredSdkProviderConfigurations');
  }
  return configurations;
}

type Registration = (_runtime: unknown, context: ConfigurationContext) => Promise<readonly Readonly<Record<string, unknown>>[]>;

function registerSharedProvider(readOptions: (context: ConfigurationContext) => readonly SharedProviderOptions[]): Registration {
  let used = false;
  return async (_runtime, context) => {
    if (used) refuse('OpenAIProviderConfigurationReused');
    used = true;
    if (typeof context?.installSharedRegisteredSdk !== 'function' ||
        typeof context.validateSharedRegisteredSdkBatch !== 'function' ||
        typeof context.validateSharedRegisteredSdkOptions !== 'function' ||
        typeof context.validateSharedRegisteredSdkGeneration !== 'function') {
      refuse('OpenAIProviderConfigurationContextUnavailable');
    }
    context.installSharedRegisteredSdk(Object.freeze(readOptions(context)), prepareSharedRegisteredSdkCall);
    return [];
  };
}

export function createRegisteredSdkProvider(options: unknown): Registration {
  return registerSharedProvider(context => [sharedProviderOptions(ownFields(options), context)]);
}

export function createRegisteredSdkProviders(options: unknown): Registration {
  return registerSharedProvider(context => registeredProviderBatch(options, context).map(fields => sharedProviderOptions(fields, context)));
}
