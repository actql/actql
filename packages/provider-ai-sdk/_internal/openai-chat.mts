import * as openai from '@ai-sdk/openai';
import * as providerUtils from '@ai-sdk/provider-utils';
import {isDeepStrictEqual} from 'node:util';
import type {RegisteredRequestOptions, RegisteredRequestRoute} from './intercepted-request.mjs';

const createOpenAI=openai.createOpenAI;
// The actual builder's module originals, never caller DATA, a source hash or
// a numerical/dispatch grant. Existing Host custody selects their fixed static
// graph responsibility. Per-call factories, lazy/mutable state and all inputs
// remain separately funded; forgetting this borrowed shell is not module GC.
export const openAIChatStaticOriginals=Object.freeze({openai,providerUtils,createOpenAI});

export const sdkProvider = 'openai.chat';
export const optionNamespace = 'openai';
export const optionSchema = Object.freeze({store: Object.freeze([false]), strictJsonSchema: Object.freeze([true])});
export const credentialBinding = Object.freeze({reference: 'OPENAI_API_KEY', header: 'authorization',
  endpoint: 'https://api.openai.com/v1/chat/completions', prefix: 'Bearer ', placeholder: 'actql-unbound-openai-credential'});

export function createLanguageModel(factory: typeof createOpenAI, modelId: string,
  fetch: typeof globalThis.fetch, route: RegisteredRequestRoute) {
  if (factory !== createOpenAI || route.endpoint !== credentialBinding.endpoint || route.apiMode !== 'chat_completions') {
    throw new TypeError('InvalidRegisteredOpenAIChat');
  }
  // Only the original transport binds the environment credential, after
  // approval and independently current configuration checks.
  return factory({baseURL: 'https://api.openai.com/v1', apiKey: credentialBinding.placeholder, fetch}).chat(modelId);
}

export function verifyRequest(body: string, options: RegisteredRequestOptions, route: RegisteredRequestRoute,
  providerOptions: Readonly<{openai: {store?: boolean}}>) {
  // This adapter selects the native Chat request format. Common still checks
  // the original Plan, Entry and response independently of this comparison.
  const {prompt, responseFormat, temperature, topP, maxOutputTokens, seed} = options;
  return isDeepStrictEqual(JSON.parse(body), {model: route.modelId, temperature, top_p: topP,
    max_tokens: maxOutputTokens, ...(seed === undefined ? {} : {seed}),
    ...(providerOptions.openai.store === undefined ? {} : {store: providerOptions.openai.store}),
    messages: [prompt[0], {role: 'user', content: prompt[1].content[0].text}],
    response_format: {type: 'json_schema', json_schema: {name: responseFormat.name,
      schema: responseFormat.schema, strict: true}}});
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
