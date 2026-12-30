import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import type {Dirent} from 'node:fs';
import {lstat, readFile, readdir} from 'node:fs/promises';
import {relative, resolve} from 'node:path';

const isSdkDependency = (name: string) => name === 'ai' || name === '@actql/provider-ai-sdk' || name.startsWith('@ai-sdk/');

export const directModelMetadataPeer = 'direct-effect-reviewer';

export const adoptedDirectModelCases = [
  'direct-project', 'direct-project-https', 'direct-raw-denied', 'direct-response-loss', 'direct-partial-raw', 'direct-complete-refusal', 'direct-anthropic', 'direct-gemini',
  'direct-jev', 'direct-jev-response-loss', 'direct-jev-rate-limit', 'direct-jev-complete-refusal',
  'direct-responses', 'direct-responses-response-loss', 'direct-responses-rate-limit', 'direct-responses-complete-refusal',
  'direct-anthropic-response-loss', 'direct-anthropic-rate-limit', 'direct-anthropic-complete-refusal',
  'direct-gemini-response-loss', 'direct-gemini-rate-limit', 'direct-gemini-complete-refusal',
] as const;

export function isAdoptedDirectModelCase(value: unknown): value is typeof adoptedDirectModelCases[number] {
  return adoptedDirectModelCases.some(caseId => caseId === value);
}

export const adoptedDirectModelProgram = {version: 'actql/0.1', id: 'installed-text',
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {id: {type: 'string', nullable: false}, text: {type: 'string', nullable: false}},
      rows: [{id: 'original-text', text: 'first'}]}, as: 'input'},
    {assert_rows: {unique_by: ['id']}, as: 'unique'},
    {infer: {contract: 'model-task:first.v1', key: 'id', input: {text: {field: 'text'}}}, as: 'inferred'}],
  results: {answer: {from: 'inferred', fields: ['id', 'outcome', 'value']}}}],
  results: {answer: {from: {stage: 'main', result: 'answer'}}}};

export const directProviderRefusalBody = 'Controlled provider unavailable';
export const directPartialResponseBody = 'Controll';

const directChatRequestFor = (text: string) => JSON.stringify({max_tokens: 100, messages: [
  {content: 'Return the exact boolean.', role: 'system'},
  {content: JSON.stringify({text}), role: 'user'},
], model: 'fixture-chat', n: 1, response_format: {
  json_schema: {name: 'actql_output', schema: {additionalProperties: false, properties: {answer: {type: 'boolean'}},
    required: ['answer'], type: 'object'}, strict: true}, type: 'json_schema',
}, stream: false, temperature: 0, top_p: 1});

export const directChatRequest = directChatRequestFor('first');

export const directChatResponse = JSON.stringify({id: 'installed-1', object: 'chat.completion', created: 1,
  model: 'fixture-chat', choices: [{index: 0, message: {role: 'assistant', content: '{"answer":true}'},
    finish_reason: 'stop'}], usage: {prompt_tokens: 2, completion_tokens: 3, total_tokens: 5}});

// SHA-256 of the canonical Relation preimage for the authored Chat result row.
export const directChatLogicalResultCid = 'sha256:d01f80b789fd13925d0ef8eb238f64a13fdd14f2b293edb7aeaf903bfcf4d8c0';

export const adoptedDirectModelCredential = 'actql-synthetic-project-credential';

// The peer reports positional keys out of order. The expected public value
// uses the authored question and option names, including an exact zero.
export const decisionPeerAnswers = {
  q0000000002: {type: 'noul', noul: 0.25},
  q0000000001: {type: 'score', score: 0.75, probabilities: {'1': 0.75, '0': 0.25}},
  q0000000000: {type: 'choice', choice: 'o0000000001', probabilities: {o0000000001: 1, o0000000000: 0}},
};
export const expectedDecisionValue = {
  routing: {choice: 'hold', probabilities: [{option: 'send', probability: 0}, {option: 'hold', probability: 1}]},
  priority: {score: 0.75, probabilities: [{level: 0, probability: 0.25}, {level: 1, probability: 0.75}]},
  enabled: {probability: 0.25},
};

export function checkDecisionRequest(body: unknown, model: string, state: string) {
  assert.deepEqual(body, {model, state, questions: {
    q0000000000: {type: 'choice', instructions: 'Select a route.', criteria: {o0000000000: 'Send', o0000000001: 'Hold'}},
    q0000000001: {type: 'score', instructions: 'Score priority.', criteria: ['low', 'high']},
    q0000000002: {type: 'noul', instructions: 'Is this enabled?'},
  }});
}

const text = {type: 'string', nullable: false};
const number = {type: 'number', nullable: false};
const object = (fields: object) => ({type: 'object', nullable: false, additional_properties: false, fields});
const distribution = (field: object) => ({type: 'array', nullable: true, items: object({...field, probability: number})});
const decisionFields = {
  routing: object({choice: text, probabilities: distribution({option: text})}),
  priority: object({score: number, probabilities: distribution({level: number})}),
  enabled: object({probability: number}),
};

export function expectedDirectModelResult(caseId: typeof adoptedDirectModelCases[number]) {
  const decision = adoptedDirectModelProfile(caseId).apiMode === 'typesafe-decision';
  const rate = caseId.endsWith('-rate-limit'), refused = rate || caseId.endsWith('-complete-refusal');
  const fields = decision ? decisionFields : {answer: {type: 'boolean', nullable: false}};
  return {resultName: 'answer', columns: [{name: 'id', contract: text}, {name: 'outcome', contract: text},
    {name: 'value', contract: {...object(fields), nullable: true}}],
  rows: [refused ? {id: 'original-text', outcome: rate ? 'failed:rate_limit' : 'failed:provider_error', value: null}
    : {id: 'original-text', outcome: 'ok', value: decision ? expectedDecisionValue : {answer: true}}]};
}

const adoptedDirectModelProfiles = {
  jev: {apiMode: 'typesafe-decision', model: 'jev-latest', path: '/systemone',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ',
    response: JSON.stringify({id: 'installed-1', model: 'jev-latest', answers: decisionPeerAnswers,
      usage: {input_tokens: 2, output_tokens: 3}})},
  chat: {apiMode: 'chat-completions', model: 'fixture-chat', path: '/v1/chat/completions',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', response: directChatResponse},
  responses: {apiMode: 'responses', model: 'fixture-responses', path: '/v1/responses',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ',
    response: JSON.stringify({id: 'installed-1', model: 'fixture-responses', status: 'completed', incomplete_details: null,
      output: [{type: 'message', role: 'assistant', status: 'completed', content: [{type: 'output_text', text: '{"answer":true}'}]}],
      usage: {input_tokens: 2, output_tokens: 3}})},
  anthropic: {apiMode: 'anthropic-messages', model: 'claude-sonnet-4-6', path: '/v1/messages',
    credentialHeader: 'x-api-key', credentialPrefix: '',
    response: JSON.stringify({id: 'installed-1', type: 'message', role: 'assistant', model: 'claude-sonnet-4-6',
      content: [{type: 'text', text: '{"answer":true}'}], stop_reason: 'end_turn',
      usage: {input_tokens: 2, output_tokens: 3}})},
  gemini: {apiMode: 'gemini-generate-content', model: 'gemini-2.5-flash', path: '/v1beta/models/gemini-2.5-flash:generateContent',
    credentialHeader: 'x-goog-api-key', credentialPrefix: '',
    response: JSON.stringify({modelVersion: 'gemini-2.5-flash', responseId: 'installed-1',
      candidates: [{index: 0, finishReason: 'STOP', content: {role: 'model', parts: [{text: '{"answer":true}'}]}}],
      usageMetadata: {promptTokenCount: 2, candidatesTokenCount: 2, thoughtsTokenCount: 1, totalTokenCount: 5}})},
} as const;

export function adoptedDirectModelProfile(caseId: typeof adoptedDirectModelCases[number]) {
  if (caseId.startsWith('direct-jev')) return adoptedDirectModelProfiles.jev;
  if (caseId.startsWith('direct-responses')) return adoptedDirectModelProfiles.responses;
  if (caseId.startsWith('direct-anthropic')) return adoptedDirectModelProfiles.anthropic;
  if (caseId.startsWith('direct-gemini')) return adoptedDirectModelProfiles.gemini;
  return adoptedDirectModelProfiles.chat;
}

export function checkAdoptedDirectModelRequest(profile: ReturnType<typeof adoptedDirectModelProfile>,
  headers: Readonly<Record<string, readonly string[] | undefined>>, wire: string, expectedText = 'first') {
  for (const {credentialHeader} of Object.values(adoptedDirectModelProfiles)) {
    assert.deepEqual(headers[credentialHeader], credentialHeader === profile.credentialHeader
      ? [profile.credentialPrefix + adoptedDirectModelCredential] : undefined, credentialHeader);
  }
  assert.deepEqual(headers['anthropic-version'], profile.apiMode === 'anthropic-messages' ? ['2023-06-01'] : undefined);
  if (profile.apiMode === 'chat-completions') {
    assert.equal(wire, directChatRequestFor(expectedText));
    return;
  }

  const request = JSON.parse(wire);
  assert.equal(request.tools, undefined);
  assert.notEqual(request.stream, true);
  const system = 'Return the exact boolean.', input = JSON.stringify({text: expectedText});
  if (profile.apiMode === 'typesafe-decision') {
    checkDecisionRequest(request, profile.model, expectedText);
  } else if (profile.apiMode === 'responses') {
    assert.deepEqual(request, {model: profile.model,
      input: [{role: 'system', content: system}, {role: 'user', content: [{type: 'input_text', text: input}]}],
      temperature: 0, top_p: 1, max_output_tokens: 100, store: false,
      text: {format: {name: 'actql_output', type: 'json_schema', strict: true, schema: {
        type: 'object', additionalProperties: false, required: ['answer'], properties: {answer: {type: 'boolean'}},
      }}}});
  } else if (profile.apiMode === 'anthropic-messages') {
    assert.equal(request.model, profile.model);
    assert.equal(request.output_config.format.type, 'json_schema');
    assert.equal(request.output_config.format.schema.properties.answer.type, 'boolean');
    assert.deepEqual(request.system, [{type: 'text', text: system}]);
    assert.deepEqual(request.messages, [{role: 'user', content: [{type: 'text', text: input}]}]);
  } else {
    assert.equal(request.model, undefined);
    assert.equal(request.generationConfig.responseMimeType, 'application/json');
    assert.equal(request.generationConfig.responseJsonSchema.properties.answer.type, 'boolean');
    assert.deepEqual(request.systemInstruction, {parts: [{text: system}]});
    assert.deepEqual(request.contents, [{role: 'user', parts: [{text: input}]}]);
  }
}

export async function installedDirectDependencyClosure(modules: string) {
  const installed: string[] = [];
  const pending = [modules];
  async function inspect(entry: Dirent, directory: string, scope = '') {
    assert(entry.isDirectory(), 'Direct HTTP package ownership requires a real installed directory');
    const path = resolve(directory, entry.name);
    const manifest = JSON.parse(await readFile(resolve(path, 'package.json'), 'utf8'));
    assert.equal(typeof manifest.name, 'string');
    assert.equal(typeof manifest.version, 'string');
    const requested = scope + entry.name;
    assert(!isSdkDependency(requested) && !isSdkDependency(manifest.name),
      'SDK-free installation contains ' + relative(modules, path));
    const dependencies = ['dependencies', 'optionalDependencies', 'peerDependencies']
      .flatMap(field => Object.keys(manifest[field] ?? {})).sort();
    assert(!dependencies.some(isSdkDependency), 'SDK-free installation declares a dependency on AI SDK in ' + manifest.name);
    installed.push(JSON.stringify([relative(modules, path), manifest.name, manifest.version, dependencies]));
    pending.push(resolve(path, 'node_modules'));
  }
  for (const directory of pending) {
    const status = await lstat(directory).catch(error => {
      if ((error as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
      throw error;
    });
    if (status === undefined) continue;
    assert(status.isDirectory(), 'Direct HTTP dependency tree must be a real installed directory');
    const entries = await readdir(directory, {withFileTypes: true});
    for (const entry of entries) {
      if (entry.name.startsWith('.')) continue;
      if (entry.name.startsWith('@')) {
        assert(entry.isDirectory(), 'Direct HTTP package scope must be a real installed directory');
        const scope = resolve(directory, entry.name);
        for (const child of await readdir(scope, {withFileTypes: true})) {
          await inspect(child, scope, entry.name + '/');
        }
      } else await inspect(entry, directory);
    }
  }
  assert(installed.length > 0);
  return {packages: installed.length, sha256: createHash('sha256').update(installed.sort().join('\n')).digest('hex')};
}
