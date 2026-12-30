import {createMistral, type MistralProviderSettings} from '@ai-sdk/mistral';
import {verifyOriginalSdkFactoryRoute, verifyOriginalSdkRequest} from './local-model-http-transport.mjs';

type Route = Readonly<{modelId: string; apiMode: string; endpoint: string}>;
type Model = ReturnType<ReturnType<typeof createMistral>['chat']>;
type CallOptions = Parameters<Model['doGenerate']>[0];

export const sdkProvider = 'mistral.chat';
export const optionNamespace = 'mistral';
export const optionSchema = Object.freeze({strictJsonSchema: Object.freeze([true])});
export const supportedModel = 'mistral-small-2603';
const baseURL = 'https://api.mistral.ai/v1';
export const credentialBinding = Object.freeze({
  reference: 'MISTRAL_API_KEY',
  header: 'authorization',
  endpoint: baseURL + '/chat/completions',
  prefix: 'Bearer ',
  placeholder: 'actql-unbound-mistral-key',
});

export function createLanguageModel(factory: typeof createMistral, modelId: string,
  fetch: NonNullable<MistralProviderSettings['fetch']>, route: Route): Model {
  if (factory !== createMistral || !verifyOriginalSdkFactoryRoute(sdkProvider, modelId, route)) {
    throw new TypeError('InvalidRegisteredMistralChat');
  }
  return factory({baseURL, apiKey: credentialBinding.placeholder, fetch}).chat(modelId);
}

export function verifyRequest(wire: string, options: CallOptions, route: Route,
  providerOptions: CallOptions['providerOptions']): boolean {
  return verifyOriginalSdkRequest(sdkProvider, wire, options, route, providerOptions);
}
