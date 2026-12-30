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

export function readReportedUsage(body: unknown) {
  const reported = (body as {usage?: {prompt_tokens?: unknown; completion_tokens?: unknown}} | undefined)?.usage;
  if (reported === null || typeof reported !== 'object') return undefined;
  const tokenCount = (value: unknown) => Number.isSafeInteger(value) && (value as number) >= 0 ? BigInt(value as number) : undefined;
  return {inputTokens: tokenCount(reported.prompt_tokens), outputTokens: tokenCount(reported.completion_tokens)};
}

export function readReportedResponse(body: unknown) {
  if (body === null || typeof body !== 'object') return undefined;
  const reported = body as {
    choices?: {message?: {refusal?: unknown}; finish_reason?: unknown}[];
    model?: unknown; id?: unknown; system_fingerprint?: unknown;
  };
  const choice = Array.isArray(reported.choices) && reported.choices.length === 1 ? reported.choices[0] : undefined;
  const refusal = choice?.message?.refusal;
  return {model: reported.model, requestId: reported.id, finishReason: choice?.finish_reason,
    metadataName: 'system_fingerprint', metadataValue: reported.system_fingerprint,
    outcome: typeof refusal === 'string' && refusal.length > 0 ? 'refusal' : undefined};
}
