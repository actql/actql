import {isDeepStrictEqual} from 'node:util';
import type {createOpenAI} from '@ai-sdk/openai';
import type {RegisteredRequestOptions, RegisteredRequestRoute}
  from '../../../packages/provider-ai-sdk/_internal/intercepted-request.mjs';

const baseURL = 'https://api.openai.com/v1';
export const sdkProvider = 'openai.chat';
export const optionNamespace = 'openai';
export const optionSchema = Object.freeze({store: Object.freeze([false]),
  strictJsonSchema: Object.freeze([true])});
export const credentialBinding = Object.freeze({reference: 'OPENAI_API_KEY',
  header: 'authorization', endpoint: baseURL + '/chat/completions',
  prefix: 'Bearer ', placeholder: 'actql-external-adapter-unbound'});

export function createLanguageModel(factory: typeof createOpenAI, modelId: string,
  fetch: typeof globalThis.fetch, route: RegisteredRequestRoute) {
  if (route.endpoint !== credentialBinding.endpoint || route.apiMode !== 'chat_completions' ||
      route.modelId !== modelId) throw new TypeError('ExternalAdapterRouteChanged');
  return factory({baseURL, apiKey: credentialBinding.placeholder, fetch}).chat(modelId);
}

export function verifyRequest(wire: string, options: RegisteredRequestOptions, route: RegisteredRequestRoute,
  providerOptions: Readonly<{openai: Readonly<{store?: boolean}>}>) {
  const {prompt, responseFormat} = options;
  const value = JSON.parse(wire);
  const system = {role: 'system', content: prompt[0].content};
  const user = {role: 'user', content: prompt[1].content[0].text};
  const schema = {name: responseFormat.name, strict: true, schema: responseFormat.schema};
  return isDeepStrictEqual(value, {
    model: route.modelId,
    messages: [system, user],
    response_format: {type: 'json_schema', json_schema: schema},
    temperature: options.temperature,
    top_p: options.topP,
    max_tokens: options.maxOutputTokens,
    ...(options.seed === undefined ? {} : {seed: options.seed}),
    ...(providerOptions.openai.store === undefined ? {} : {store: providerOptions.openai.store}),
  });
}

export function readReportedUsage(body: Readonly<{usage?: Readonly<{
  prompt_tokens?: unknown; completion_tokens?: unknown;
}>}> | null | undefined) {
  const tokenCount = (value: unknown) =>
    Number.isSafeInteger(value) && (value as number) >= 0 ? BigInt(value as number) : undefined;
  if (body?.usage === null || typeof body?.usage !== 'object') return undefined;
  return {inputTokens: tokenCount(body.usage.prompt_tokens),
    outputTokens: tokenCount(body.usage.completion_tokens)};
}

export function readReportedResponse(body: Readonly<{model?: unknown; id?: unknown;
  choices?: readonly Readonly<{finish_reason?: unknown}>[]}> | null | undefined) {
  if (!Array.isArray(body?.choices) || body.choices.length !== 1) return undefined;
  return {model: body.model, requestId: body.id, finishReason: body.choices[0].finish_reason};
}
