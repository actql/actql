import assert from 'node:assert/strict';
import {createOpenAI} from '@ai-sdk/openai';
import {sdkProvider, verifyRequest} from './_internal/openai-chat.mjs';
import {prepareRegisteredSdkLanguageModel} from './_internal/intercepted-request.mjs';

// The real SDK and selected request verifier use a fixture admission at this
// boundary. Actual Common capability tests install a separate nominal original.
type Preparation = Parameters<typeof prepareRegisteredSdkLanguageModel>[0];
type VerifiedChatOptions = Parameters<typeof verifyRequest>[1];
type ChatFixture = Pick<Preparation, 'maxRequestBytes' | 'maxHeaderBytes' | 'maxHeaders' | 'signal' | 'notify' | 'options'> & {
  baseURL: string;
  apiKey: string;
  modelId: string;
  selector: string;
  verify?: Preparation['verifyRequest'];
};

function assertChatOptions(options: Preparation['options']):
  asserts options is Preparation['options'] & VerifiedChatOptions {
  const [system, user] = options.prompt;
  assert(options.prompt.length === 2 && system?.role === 'system' && user?.role === 'user' &&
    user.content.length === 1 && user.content[0].type === 'text' && options.responseFormat?.type === 'json');
}

export function prepareSelectedChat({baseURL, apiKey, modelId, selector, options, verify, ...limits}: ChatFixture) {
  const admission = Object.freeze({});
  const route = {selector, modelId, apiMode: 'chat_completions', endpoint: baseURL + '/chat/completions'};
  const providerOptions = options.providerOptions ?? {openai: {}};
  return prepareRegisteredSdkLanguageModel({
    ...limits, ...route, admission, sdkProvider, options,
    moon: {clientProgramAdmittedStructuredSdkRouteMatches(...actual) {
      assert.deepEqual(actual, [admission, selector, modelId, route.apiMode, route.endpoint]);
      return true;
    }},
    createLanguageModel: fetch => createOpenAI({baseURL, apiKey, fetch}).chat(modelId),
    verifyRequest(body) {
      if (verify !== undefined) return verify(body);
      assertChatOptions(options);
      return verifyRequest(body, options, route, providerOptions as Parameters<typeof verifyRequest>[3]);
    },
  });
}

export function fixtureStructuredChatOptions(text: string, maxOutputTokens: number): Preparation['options'] {
  return {
    prompt: [{role: 'system', content: 'Return the fixture object.'},
      {role: 'user', content: [{type: 'text', text}]}],
    temperature: 0, topP: 1, maxOutputTokens,
    responseFormat: {type: 'json', name: 'fixture', schema: {
      type: 'object', properties: {}, additionalProperties: false,
    }},
  };
}
