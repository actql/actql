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

export function readReportedUsage(body: unknown): {inputTokens?: bigint; outputTokens?: bigint} | undefined {
  if (body === null || typeof body !== 'object' || !('usage' in body)) return undefined;
  const usage = body.usage;
  if (usage === null || typeof usage !== 'object') return undefined;
  const tokenCount = (value: unknown) =>
    typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? BigInt(value) : undefined;
  return {
    inputTokens: tokenCount('prompt_tokens' in usage ? usage.prompt_tokens : undefined),
    outputTokens: tokenCount('completion_tokens' in usage ? usage.completion_tokens : undefined),
  };
}

export function readReportedResponse(body: unknown) {
  if (body === null || typeof body !== 'object') return undefined;
  const choices = 'choices' in body && Array.isArray(body.choices) ? body.choices : undefined;
  const choice: unknown = choices?.length === 1 ? choices[0] : undefined;
  const finish = choice !== null && typeof choice === 'object' && 'finish_reason' in choice
    ? choice.finish_reason : undefined;
  return {model: 'model' in body ? body.model : undefined,
    requestId: 'id' in body ? body.id : undefined, finishReason: finish,
    outcome: finish === 'content_filter' ? 'refusal' : undefined};
}
