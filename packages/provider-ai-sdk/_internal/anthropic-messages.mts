import {createAnthropic} from '@ai-sdk/anthropic';
import {verifyOriginalSdkFactoryRoute, verifyOriginalSdkRequest} from './local-model-http-transport.mjs';
import type {RegisteredRequestOptions, RegisteredRequestRoute, SdkLanguageModel} from './intercepted-request.mjs';

export const sdkProvider = 'anthropic.messages';
export const optionNamespace = 'anthropic';
export const optionSchema = Object.freeze({structuredOutputMode: Object.freeze(['outputFormat'])});
export const credentialBinding = Object.freeze({reference: 'ANTHROPIC_API_KEY', header: 'x-api-key',
  endpoint: 'https://api.anthropic.com/v1/messages', prefix: '', placeholder: 'actql-unbound-anthropic-key'});

export function createLanguageModel(factory: typeof createAnthropic, modelId: string,
  fetch: typeof globalThis.fetch, route: RegisteredRequestRoute): SdkLanguageModel {
  if (factory !== createAnthropic || !verifyOriginalSdkFactoryRoute(sdkProvider, modelId, route)) {
    throw new TypeError('InvalidRegisteredAnthropicMessages');
  }
  return factory({apiKey: credentialBinding.placeholder, fetch})(modelId);
}

export function verifyRequest(body: string, options: RegisteredRequestOptions, route: RegisteredRequestRoute,
  providerOptions: Readonly<{anthropic: {structuredOutputMode: string}}>) {
  return verifyOriginalSdkRequest(sdkProvider, body, options, route, providerOptions);
}

export function readReportedUsage(body: unknown) {
  const usage = (body as {usage?: {input_tokens?: unknown; output_tokens?: unknown}} | undefined)?.usage;
  if (usage === null || typeof usage !== 'object') return undefined;
  const tokenCount = (value: unknown) => Number.isSafeInteger(value) && (value as number) >= 0 ? BigInt(value as number) : undefined;
  return {inputTokens: tokenCount(usage.input_tokens), outputTokens: tokenCount(usage.output_tokens)};
}

export function readReportedResponse(body: unknown) {
  if (body === null || typeof body !== 'object') return undefined;
  const reported = body as {
    model?: unknown; id?: unknown; stop_reason?: unknown;
  };
  return {model: reported.model, requestId: reported.id, finishReason: reported.stop_reason,
    outcome: reported.stop_reason === 'refusal' ? 'refusal' : undefined};
}
