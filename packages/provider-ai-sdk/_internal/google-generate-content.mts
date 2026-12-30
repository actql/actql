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

function reportedCount(value: unknown) {
  return Number.isSafeInteger(value) && (value as number) >= 0 ? BigInt(value as number) : undefined;
}

function reportedTotal(base: unknown, supplemental: unknown) {
  const count = reportedCount(base);
  const extra = supplemental === undefined ? 0n : reportedCount(supplemental);
  return count === undefined || extra === undefined ? undefined : count + extra;
}

export function readReportedUsage(body: unknown) {
  const usage = (body as {usageMetadata?: {promptTokenCount?: unknown; toolUsePromptTokenCount?: unknown;
    candidatesTokenCount?: unknown; thoughtsTokenCount?: unknown}} | undefined)?.usageMetadata;
  if (usage === null || typeof usage !== 'object') return undefined;
  return {inputTokens: reportedTotal(usage.promptTokenCount, usage.toolUsePromptTokenCount),
    outputTokens: reportedTotal(usage.candidatesTokenCount, usage.thoughtsTokenCount)};
}

export function readReportedResponse(body: unknown) {
  if (body === null || typeof body !== 'object') return undefined;
  const reported = body as {
    candidates?: {finishReason?: unknown}[]; promptFeedback?: {blockReason?: unknown};
    modelVersion?: unknown; responseId?: unknown;
  };
  const finish = Array.isArray(reported.candidates) && reported.candidates.length === 1
    ? reported.candidates[0]?.finishReason : undefined;
  const blocked = reported.promptFeedback?.blockReason;
  return {model: reported.modelVersion, requestId: reported.responseId, finishReason: finish ?? blocked};
}
