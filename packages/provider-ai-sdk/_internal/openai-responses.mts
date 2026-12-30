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

export function readReportedUsage(body: unknown) {
  const usage = (body as {usage?: {input_tokens?: unknown; output_tokens?: unknown}} | null)?.usage;
  if (usage === null || typeof usage !== 'object') return undefined;
  const count = (value: unknown) => typeof value === 'number' && Number.isSafeInteger(value) && value >= 0
    ? BigInt(value) : undefined;
  return {inputTokens: count(usage.input_tokens), outputTokens: count(usage.output_tokens)};
}

export function readReportedResponse(body: unknown) {
  if (body === null || typeof body !== 'object') return undefined;
  const reported = body as {id?: unknown; model?: unknown; status?: unknown;
    incomplete_details?: {reason?: unknown};
    output?: readonly {type?: unknown; role?: unknown;
      content?: readonly {type?: unknown; refusal?: unknown; text?: unknown}[]}[]};
  const incomplete = reported.status === 'incomplete' ? reported.incomplete_details?.reason : undefined;
  const message = Array.isArray(reported.output) && reported.output.length === 1 ? reported.output[0] : undefined;
  const content = message?.type === 'message' && message.role === 'assistant' &&
    Array.isArray(message.content) && message.content.length === 1 ? message.content[0] : undefined;
  let outcome = 'other';
  if (incomplete === 'max_output_tokens') outcome = 'length';
  else if (incomplete === 'content_filter') outcome = 'content-filter';
  else if (reported.status === 'completed' && reported.incomplete_details == null) {
    if (content?.type === 'refusal' && typeof content.refusal === 'string' && content.refusal.length > 0) {
      outcome = 'refusal';
    } else if (content?.type === 'output_text' && typeof content.text === 'string') outcome = 'stop';
  }
  return {model: reported.model, requestId: reported.id, finishReason: incomplete ?? reported.status, outcome};
}
