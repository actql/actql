import {createOpenAI} from '@ai-sdk/openai';
import {verifyOriginalSdkFactoryRoute, verifyOriginalSdkRequest} from './local-model-http-transport.mjs';
import type {RegisteredRequestOptions, RegisteredRequestRoute} from './intercepted-request.mjs';

export const sdkProvider = 'openai.chat';
export const optionNamespace = 'openai';
export const optionSchema = Object.freeze({store: Object.freeze([false]), strictJsonSchema: Object.freeze([true])});
export const credentialBinding = Object.freeze({reference: 'OPENAI_API_KEY', header: 'authorization',
  endpoint: 'https://api.openai.com/v1/chat/completions', prefix: 'Bearer ', placeholder: 'actql-unbound-openai-credential'});

export function createLanguageModel(factory: typeof createOpenAI, modelId: string,
  fetch: typeof globalThis.fetch, route: RegisteredRequestRoute) {
  if (factory !== createOpenAI || !verifyOriginalSdkFactoryRoute(sdkProvider, modelId, route)) {
    throw new TypeError('InvalidRegisteredOpenAIChat');
  }
  // Only the original transport binds the environment credential, after
  // approval and independently current configuration checks.
  return factory({baseURL: 'https://api.openai.com/v1', apiKey: credentialBinding.placeholder, fetch}).chat(modelId);
}

export function verifyRequest(body: string, options: RegisteredRequestOptions, route: RegisteredRequestRoute,
  providerOptions: Readonly<{openai: {store?: boolean}}>) {
  return verifyOriginalSdkRequest(sdkProvider, body, options, route, providerOptions);
}
