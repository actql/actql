import {createGoogle} from '@ai-sdk/google';
import {verifyOriginalSdkFactoryRoute, verifyOriginalSdkRequest} from './local-model-http-transport.mjs';
import type {RegisteredRequestOptions, RegisteredRequestRoute, SdkLanguageModel} from './intercepted-request.mjs';

export const sdkProvider = 'google.generative-ai';
export const optionNamespace = 'google';
export const optionSchema = Object.freeze({structuredOutputs: Object.freeze([true])});
export const credentialBinding = Object.freeze({reference: 'GOOGLE_GENERATIVE_AI_API_KEY', header: 'x-goog-api-key',
  endpoint: 'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent',
  prefix: '', placeholder: 'actql-unbound-google-key'});

export function createLanguageModel(factory: typeof createGoogle, modelId: string,
  fetch: typeof globalThis.fetch, route: RegisteredRequestRoute): SdkLanguageModel {
  if (factory !== createGoogle || !verifyOriginalSdkFactoryRoute(sdkProvider, modelId, route)) {
    throw new TypeError('InvalidRegisteredGoogleGenerateContent');
  }
  return factory({apiKey: credentialBinding.placeholder, fetch})(modelId);
}

export function verifyRequest(body: string, options: RegisteredRequestOptions, route: RegisteredRequestRoute,
  providerOptions: Readonly<{google: {structuredOutputs: boolean}}>) {
  return verifyOriginalSdkRequest(sdkProvider, body, options, route, providerOptions);
}
