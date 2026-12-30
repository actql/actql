import {createOpenAI} from '@ai-sdk/openai';
import {verifyOriginalSdkFactoryRoute, verifyOriginalSdkRequest} from './local-model-http-transport.mjs';
import type {RegisteredRequestOptions, RegisteredRequestRoute} from './intercepted-request.mjs';

export const sdkProvider = 'openai.responses';
export const optionNamespace = 'openai';
export const optionSchema = Object.freeze({store: Object.freeze([false]), strictJsonSchema: Object.freeze([true])});
const endpoint = 'https://api.openai.com/v1/responses';

export const credentialBinding = Object.freeze({reference: 'OPENAI_API_KEY', header: 'authorization',
  endpoint, prefix: 'Bearer ', placeholder: 'actql-unbound-openai-credential'});

export function createLanguageModel(factory: typeof createOpenAI, modelId: string,
  fetch: typeof globalThis.fetch, route: RegisteredRequestRoute) {
  if (factory !== createOpenAI || !verifyOriginalSdkFactoryRoute(sdkProvider, modelId, route)) {
    throw new TypeError('InvalidRegisteredOpenAIResponses');
  }
  return factory({baseURL: 'https://api.openai.com/v1', apiKey: credentialBinding.placeholder, fetch}).responses(modelId);
}

export function verifyRequest(wire: string, options: RegisteredRequestOptions, route: RegisteredRequestRoute,
  providerOptions: Readonly<{openai?: {store?: boolean; strictJsonSchema?: boolean}}>) {
  return verifyOriginalSdkRequest(sdkProvider, wire, options, route, providerOptions);
}
